[CmdletBinding()]
param(
  [string]$ResourceRoot = $PSScriptRoot
)

$ErrorActionPreference = 'SilentlyContinue'
$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\ClaudeUsageAutoTriggerMonitor', [ref]$createdNew)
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

function Should-RefreshTrigger([string]$StatePath) {
  if (-not (Test-Path -LiteralPath $StatePath)) { return $true }
  try {
    $state = Get-Content -LiteralPath $StatePath -Raw | ConvertFrom-Json
    if (-not $state.armed_reset_at) { return $true }
    $armedAt = [DateTimeOffset]::Parse([string]$state.armed_reset_at).ToUniversalTime()
    return [DateTimeOffset]::UtcNow -ge $armedAt
  } catch {
    return $true
  }
}

try {
  $settingsPath = Join-Path $ResourceRoot 'settings.inc'
  $exporterPath = Join-Path $ResourceRoot 'Export-RainmeterUsage.ps1'
  $sourcePath = Join-Path $ResourceRoot 'claude-usage.ps1'
  $outputPath = Join-Path $ResourceRoot 'usage.inc'
  $stateDir = if ($env:CLAUDE_USAGE_STATE_DIR) { $env:CLAUDE_USAGE_STATE_DIR } else { Join-Path $HOME '.claude-usage' }
  $statePath = Join-Path $stateDir 'widget-auto-start.json'

  while ((Get-Setting $settingsPath 'AutoStartSession') -eq '1') {
    if ((Test-Path -LiteralPath $exporterPath) -and (Test-Path -LiteralPath $sourcePath) -and (Should-RefreshTrigger $statePath)) {
      & $exporterPath -SourceScript $sourcePath -OutputPath $outputPath -AutoStartSession 1 | Out-Null
    }
    Start-Sleep -Seconds 60
  }
} finally {
  try { $mutex.ReleaseMutex() } catch {}
  $mutex.Dispose()
}
