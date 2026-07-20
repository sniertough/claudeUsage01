[CmdletBinding()]
param(
  [string]$ResourceRoot = $PSScriptRoot,
  [string]$StateDir,
  [int]$PollSeconds = 60,
  [switch]$Once
)

$ErrorActionPreference = 'SilentlyContinue'
$mutexBytes = [Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes([IO.Path]::GetFullPath($ResourceRoot).ToLowerInvariant()))
$mutexSuffix = ([BitConverter]::ToString($mutexBytes, 0, 8) -replace '-', '')
$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, ('Local\ClaudeUsageAutoTriggerMonitor-' + $mutexSuffix), [ref]$createdNew)
if (-not $createdNew) {
  $mutex.Dispose()
  exit 0
}

function Get-Setting([string]$Path, [string]$Name) {
  if (-not (Test-Path -LiteralPath $Path)) { return $null }
  $line = Get-Content -LiteralPath $Path | Where-Object { $_ -match ('^' + [Regex]::Escape($Name) + '=') } | Select-Object -First 1
  if (-not $line) { return $null }
  return $line.Substring($Name.Length + 1).Trim()
}

function Read-State([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) { return $null }
  try { return Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json } catch { return $null }
}

function Write-State([string]$Path, $Value) {
  New-Item -ItemType Directory -Path (Split-Path -Parent $Path) -Force | Out-Null
  $temp = "$Path.$([Guid]::NewGuid().ToString('N')).tmp"
  try {
    [IO.File]::WriteAllText($temp, ($Value | ConvertTo-Json -Compress), (New-Object Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $temp -Destination $Path -Force
  } finally {
    Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue
  }
}

function Write-MonitorLog([string]$Message) {
  try { Add-Content -LiteralPath $logPath -Value ((Get-Date).ToString('o') + ' ' + $Message) -Encoding UTF8 } catch {}
}

function Find-Claude {
  if ($env:CLAUDE_USAGE_CLAUDE_PATH -and (Test-Path -LiteralPath $env:CLAUDE_USAGE_CLAUDE_PATH)) { return $env:CLAUDE_USAGE_CLAUDE_PATH }
  $command = Get-Command claude -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($command) {
    if ($command.Path) { return $command.Path }
    if ($command.Source) { return $command.Source }
  }
  $npmPs1 = Join-Path $env:APPDATA 'npm\claude.ps1'
  $npmCmd = Join-Path $env:APPDATA 'npm\claude.cmd'
  if (Test-Path -LiteralPath $npmPs1) { return $npmPs1 }
  if (Test-Path -LiteralPath $npmCmd) { return $npmCmd }
  return $null
}

function Invoke-ClaudePing {
  $claudePath = Find-Claude
  if (-not $claudePath) { Write-MonitorLog 'trigger failed: Claude CLI not found'; return $false }

  $process = $null
  try {
    $start = New-Object Diagnostics.ProcessStartInfo
    if ([IO.Path]::GetExtension($claudePath) -ieq '.ps1') {
      $start.FileName = (Get-Command powershell.exe -ErrorAction Stop).Source
      $start.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $claudePath + '" -p "ok" --tools "" --no-session-persistence --system-prompt "Reply with only: ok" --output-format text'
    } elseif ([IO.Path]::GetExtension($claudePath) -ieq '.cmd') {
      $start.FileName = $env:ComSpec
      $start.Arguments = '/d /c ""' + $claudePath + '" -p "ok" --tools "" --no-session-persistence --system-prompt "Reply with only: ok" --output-format text"'
    } else {
      $start.FileName = $claudePath
      $start.Arguments = '-p "ok" --tools "" --no-session-persistence --system-prompt "Reply with only: ok" --output-format text'
    }
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.WindowStyle = [Diagnostics.ProcessWindowStyle]::Hidden
    $process = New-Object Diagnostics.Process
    $process.StartInfo = $start
    if (-not $process.Start()) { throw 'process did not start' }
    if (-not $process.WaitForExit(120000)) {
      try { $process.Kill() } catch {}
      throw 'timed out after 120 seconds'
    }
    if ($process.ExitCode -ne 0) { throw ('Claude CLI exited with code ' + $process.ExitCode) }
    Write-MonitorLog 'trigger succeeded'
    return $true
  } catch {
    Write-MonitorLog ('trigger failed: ' + $_.Exception.Message)
    return $false
  } finally {
    if ($process) { $process.Dispose() }
  }
}

try {
  $settingsPath = Join-Path $ResourceRoot 'settings.inc'
  $exporterPath = Join-Path $ResourceRoot 'Export-RainmeterUsage.ps1'
  $sourcePath = Join-Path $ResourceRoot 'claude-usage.ps1'
  $codexPath = Join-Path $ResourceRoot 'codex-usage.ps1'
  $outputPath = Join-Path $ResourceRoot 'usage.inc'
  $stateDir = if ($StateDir) { $StateDir } elseif ($env:CLAUDE_USAGE_STATE_DIR) { $env:CLAUDE_USAGE_STATE_DIR } else { Join-Path $HOME '.claude-usage' }
  $statePath = Join-Path $stateDir 'widget-auto-start.json'
  $logPath = Join-Path $stateDir 'auto-trigger.log'
  New-Item -ItemType Directory -Path $stateDir -Force | Out-Null
  Write-MonitorLog 'monitor started'

  while ((Get-Setting $settingsPath 'AutoStartSession') -eq '1') {
    $state = Read-State $statePath
    $armedAt = $null
    if ($state -and $state.armed_reset_at) {
      try { $armedAt = [DateTimeOffset]::Parse([string]$state.armed_reset_at).ToUniversalTime() } catch { $armedAt = $null }
    }

    if ($armedAt -and [DateTimeOffset]::UtcNow -ge $armedAt -and [string]$state.triggered_reset_at -ne $armedAt.ToString('o')) {
      $lastAttempt = $null
      if ($state.last_attempt_at) { try { $lastAttempt = [DateTimeOffset]::Parse([string]$state.last_attempt_at) } catch {} }
      if (-not $lastAttempt -or ([DateTimeOffset]::UtcNow - $lastAttempt).TotalSeconds -ge 300) {
        $attemptedAt = [DateTimeOffset]::UtcNow
        Write-State $statePath ([ordered]@{ armed_reset_at = $armedAt.ToString('o'); last_attempt_at = $attemptedAt.ToString('o') })
        Write-MonitorLog ('trigger due for ' + $armedAt.ToString('o'))
        if (Invoke-ClaudePing) {
          Write-State $statePath ([ordered]@{ armed_reset_at = $armedAt.ToString('o'); triggered_reset_at = $armedAt.ToString('o'); triggered_at = [DateTimeOffset]::UtcNow.ToString('o') })
        }
      }
    }

    # Bootstrap a missing marker, or refresh the next reset after a due marker was
    # triggered. Normal future markers require no network call here.
    $state = Read-State $statePath
    $needsRefresh = -not $state -or -not $state.armed_reset_at
    if (-not $needsRefresh) {
      try { $needsRefresh = [DateTimeOffset]::UtcNow -ge [DateTimeOffset]::Parse([string]$state.armed_reset_at).ToUniversalTime() } catch { $needsRefresh = $true }
    }
    if ($needsRefresh -and (Test-Path -LiteralPath $exporterPath) -and (Test-Path -LiteralPath $sourcePath)) {
      & $exporterPath -SourceScript $sourcePath -CodexScript $codexPath -OutputPath $outputPath -AutoStartSession 1 | Out-Null

      # A brand-new/inactive account has no reset timestamp to arm. After one
      # successful live read, start its first window immediately.
      $stateAfterRefresh = Read-State $statePath
      if (-not $stateAfterRefresh -and (Get-Setting $outputPath 'Status') -eq 'LIVE' -and (Get-Setting $outputPath 'SessionReset') -eq 'Session reset unavailable') {
        $inactiveAt = [DateTimeOffset]::UtcNow
        Write-MonitorLog 'no active five-hour window; starting one now'
        if (Invoke-ClaudePing) {
          Write-State $statePath ([ordered]@{ armed_reset_at = $inactiveAt.ToString('o'); triggered_reset_at = $inactiveAt.ToString('o'); triggered_at = [DateTimeOffset]::UtcNow.ToString('o') })
        }
      }
    }
    if ($Once) { break }
    Start-Sleep -Seconds ([Math]::Max(10, $PollSeconds))
  }
  Write-MonitorLog $(if ($Once) { 'one-shot monitor cycle completed' } else { 'monitor stopped: auto-start disabled' })
} finally {
  try { $mutex.ReleaseMutex() } catch {}
  $mutex.Dispose()
}
