[CmdletBinding()]
param(
  [switch]$Force
)

$ErrorActionPreference = 'Stop'
$stateDir = if ($env:CLAUDE_USAGE_STATE_DIR) { $env:CLAUDE_USAGE_STATE_DIR } else { Join-Path $HOME '.claude-usage' }
$cachePath = Join-Path $stateDir 'codex-cache.json'
$cacheSeconds = 300

function Read-Json([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) { return $null }
  try { return Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json } catch { return $null }
}

function Write-Json([string]$Path, $Value) {
  New-Item -ItemType Directory -Path (Split-Path -Parent $Path) -Force | Out-Null
  $temp = "$Path.$([Guid]::NewGuid().ToString('N')).tmp"
  try {
    [IO.File]::WriteAllText($temp, ($Value | ConvertTo-Json -Depth 20 -Compress), (New-Object Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $temp -Destination $Path -Force
  } finally {
    Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue
  }
}

function Find-Codex {
  $command = Get-Command codex.exe -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($command -and $command.Path) { return $command.Path }
  $extensions = Join-Path $HOME '.vscode\extensions'
  if (Test-Path -LiteralPath $extensions) {
    $bundled = Get-ChildItem -LiteralPath $extensions -Directory -Filter 'openai.chatgpt-*' -ErrorAction SilentlyContinue |
      Sort-Object Name -Descending |
      ForEach-Object { Join-Path $_.FullName 'bin\windows-x86_64\codex.exe' } |
      Where-Object { Test-Path -LiteralPath $_ } |
      Select-Object -First 1
    if ($bundled) { return $bundled }
  }
  return $null
}

function Read-RpcResponse($Process, [int]$Id, [int]$TimeoutMs) {
  $deadline = [DateTime]::UtcNow.AddMilliseconds($TimeoutMs)
  while ([DateTime]::UtcNow -lt $deadline) {
    $remaining = [Math]::Max(1, [int]($deadline - [DateTime]::UtcNow).TotalMilliseconds)
    $task = $Process.StandardOutput.ReadLineAsync()
    if (-not $task.Wait($remaining)) { throw "Codex app-server timed out waiting for response $Id." }
    $line = $task.Result
    if ($null -eq $line) { throw 'Codex app-server closed its output.' }
    try { $message = $line | ConvertFrom-Json } catch { continue }
    if ($message.id -eq $Id) {
      if ($message.error) { throw ([string]$message.error.message) }
      return $message.result
    }
  }
  throw "Codex app-server timed out waiting for response $Id."
}

$cache = Read-Json $cachePath
if (-not $Force -and $cache -and (Test-Path -LiteralPath $cachePath)) {
  $age = ((Get-Date) - (Get-Item -LiteralPath $cachePath).LastWriteTime).TotalSeconds
  if ($age -ge 0 -and $age -lt $cacheSeconds) { $cache | ConvertTo-Json -Depth 20 -Compress; exit 0 }
}

$codexPath = Find-Codex
if (-not $codexPath) {
  if ($cache) { $cache | Add-Member NoteProperty _status 'stale' -Force; $cache | Add-Member NoteProperty _error 'missing_cli' -Force; $cache | ConvertTo-Json -Depth 20 -Compress }
  else { @{ _status = 'error'; _error = 'missing_cli' } | ConvertTo-Json -Compress }
  exit 0
}

$process = $null
try {
  $start = New-Object Diagnostics.ProcessStartInfo
  $start.FileName = $codexPath
  $start.Arguments = 'app-server --stdio'
  $start.UseShellExecute = $false
  $start.CreateNoWindow = $true
  $start.RedirectStandardInput = $true
  $start.RedirectStandardOutput = $true
  $start.RedirectStandardError = $true
  $process = New-Object Diagnostics.Process
  $process.StartInfo = $start
  if (-not $process.Start()) { throw 'Could not start Codex app-server.' }

  $initialize = @{ method = 'initialize'; id = 1; params = @{ clientInfo = @{ name = 'claude_usage_widget'; title = 'Claude Usage Widget'; version = '1.0.0' } } } | ConvertTo-Json -Depth 10 -Compress
  $process.StandardInput.WriteLine($initialize)
  $process.StandardInput.Flush()
  $null = Read-RpcResponse $process 1 15000

  $process.StandardInput.WriteLine((@{ method = 'initialized'; params = @{} } | ConvertTo-Json -Compress))
  $process.StandardInput.WriteLine((@{ method = 'account/read'; id = 2; params = @{ refreshToken = $false } } | ConvertTo-Json -Compress))
  $process.StandardInput.Flush()
  $account = Read-RpcResponse $process 2 10000

  $process.StandardInput.WriteLine((@{ method = 'account/rateLimits/read'; id = 3 } | ConvertTo-Json -Compress))
  $process.StandardInput.Flush()
  $limits = Read-RpcResponse $process 3 15000

  $payload = [ordered]@{
    _status = 'live'
    _fetched_at = [DateTimeOffset]::Now.ToString('o')
    plan = if ($account.account.planType) { [string]$account.account.planType } elseif ($limits.rateLimits.planType) { [string]$limits.rateLimits.planType } else { 'Codex' }
    primary = $limits.rateLimits.primary
    secondary = $limits.rateLimits.secondary
  }
  Write-Json $cachePath $payload
  $payload | ConvertTo-Json -Depth 20 -Compress
} catch {
  if ($cache) {
    $cache | Add-Member NoteProperty _status 'stale' -Force
    $cache | Add-Member NoteProperty _error 'rpc' -Force
    $cache | ConvertTo-Json -Depth 20 -Compress
  } else {
    @{ _status = 'error'; _error = 'rpc'; message = [string]$_.Exception.Message } | ConvertTo-Json -Compress
  }
} finally {
  if ($process -and -not $process.HasExited) {
    try { $process.Kill() } catch {}
  }
  if ($process) { $process.Dispose() }
}
