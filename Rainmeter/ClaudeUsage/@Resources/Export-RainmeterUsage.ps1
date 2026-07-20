[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$SourceScript,
  [Parameter(Mandatory = $true)][string]$OutputPath,
  [string]$CodexScript,
  [int]$AutoStartSession = 0
)

$ErrorActionPreference = 'Stop'

function Safe-Ini([string]$Value) {
  if ($null -eq $Value) { return '' }
  return (($Value -replace '[\r\n\[\]#;]', ' ').Trim())
}

function Number([object]$Value) {
  try { return [Math]::Round([Math]::Min(100, [Math]::Max(0, [double]$Value))) } catch { return 0 }
}

function ResetText([string]$Value, [string]$Fallback) {
  if (-not $Value) { return $Fallback }
  try {
    $date = [DateTimeOffset]::Parse($Value).ToLocalTime()
    $remaining = [Math]::Max(0, ($date - [DateTimeOffset]::Now).TotalSeconds)
    if ($remaining -lt 86400) { return ('Resets in {0}h {1}m' -f [Math]::Floor($remaining / 3600), [Math]::Floor(($remaining % 3600) / 60)) }
    return ('Resets {0}' -f $date.ToString('ddd, MMM d h:mm tt'))
  } catch { return $Fallback }
}

function ResetEpochText($Value, [string]$Fallback) {
  if (-not $Value) { return $Fallback }
  try { return ResetText ([DateTimeOffset]::FromUnixTimeSeconds([long]$Value).ToString('o')) $Fallback } catch { return $Fallback }
}

function WindowLabel($Window, [string]$Fallback) {
  if (-not $Window) { return $Fallback }
  $minutes = 0
  try { $minutes = [int]$Window.windowDurationMins } catch {}
  if ($minutes -eq 300) { return '5-hour' }
  if ($minutes -eq 10080) { return 'Weekly' }
  if ($minutes -gt 0 -and $minutes % 1440 -eq 0) { return ('{0}-day' -f ($minutes / 1440)) }
  if ($minutes -gt 0 -and $minutes % 60 -eq 0) { return ('{0}-hour' -f ($minutes / 60)) }
  return $Fallback
}

function Write-Include([hashtable]$Values) {
  $dir = Split-Path -Parent $OutputPath
  New-Item -ItemType Directory -Path $dir -Force | Out-Null
  $lines = @('[Variables]')
  foreach ($key in $Values.Keys) { $lines += ('{0}={1}' -f $key, (Safe-Ini ([string]$Values[$key]))) }
  $temp = "$OutputPath.$([Guid]::NewGuid().ToString('N')).tmp"
  [IO.File]::WriteAllLines($temp, $lines, (New-Object Text.UTF8Encoding($false)))
  Move-Item -LiteralPath $temp -Destination $OutputPath -Force
}

function Read-LocalJson([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) { return $null }
  try { return Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop } catch { return $null }
}

function Write-LocalJson([string]$Path, $Value) {
  $temp = "$Path.$([Guid]::NewGuid().ToString('N')).tmp"
  try {
    $Value | ConvertTo-Json -Compress | Set-Content -LiteralPath $temp -Encoding UTF8
    Move-Item -LiteralPath $temp -Destination $Path -Force
  } finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue }
  }
}

function Update-AutoStartMarker($Session, [string]$Status) {
  $stateDir = if ($env:CLAUDE_USAGE_STATE_DIR) { $env:CLAUDE_USAGE_STATE_DIR } else { Join-Path $HOME '.claude-usage' }
  $statePath = Join-Path $stateDir 'widget-auto-start.json'
  if ($AutoStartSession -ne 1) {
    Remove-Item -LiteralPath $statePath -Force -ErrorAction SilentlyContinue
    return $null
  }
  if ($Status -ne 'live' -or -not $Session) { return $null }
  if (-not $Session.resets_at) { return $null }
  try { $resetAt = [DateTimeOffset]::Parse([string]$Session.resets_at).ToUniversalTime() } catch { return $null }
  if ($resetAt -gt [DateTimeOffset]::UtcNow) {
    New-Item -ItemType Directory -Path $stateDir -Force | Out-Null
    Write-LocalJson $statePath ([ordered]@{ armed_reset_at = $resetAt.ToString('o') })
  }
  return $null
}

try {
  $raw = & $SourceScript -Json
  $data = $raw | ConvertFrom-Json -ErrorAction Stop
  $rows = @($data._rows)
  $session = @($rows | Where-Object { $_.kind -eq 'session' }) | Select-Object -First 1
  $week = @($rows | Where-Object { $_.kind -eq 'weekly_all' }) | Select-Object -First 1
  $model = @($rows | Where-Object { $_.kind -eq 'weekly_scoped' }) | Select-Object -First 1
  $status = [string]$data._status
  Update-AutoStartMarker $session $status | Out-Null
  $codex = $null
  if ($CodexScript -and (Test-Path -LiteralPath $CodexScript)) {
    try { $codex = (& $CodexScript | ConvertFrom-Json -ErrorAction Stop) } catch { $codex = $null }
  }
  $codexPrimary = if ($codex) { $codex.primary } else { $null }
  $codexSecondary = if ($codex) { $codex.secondary } else { $null }
  $codexStatus = if ($codex._status -eq 'live') { 'LIVE' } elseif ($codex._status -eq 'stale') { 'CACHED' } elseif ($codex._error -eq 'missing_cli') { 'NOT INSTALLED' } else { 'UNAVAILABLE' }
  $statusLabel = if ($status -eq 'live') { 'LIVE' } elseif ($status -eq 'stale') { 'CACHED' } else { 'ACTION NEEDED' }
  $statusText = if ($status -eq 'live') { "Updated $((Get-Date).ToString('h:mm tt'))" } elseif ($data._error -eq 'no_token') { 'Sign in with Claude Code, then refresh' } elseif ($data._error -eq 'auth') { 'Open Claude Code to refresh your session' } elseif ($data._error -eq 'rate_limit') { 'Rate limited; waiting before retry' } else { 'Could not refresh; showing cached data' }
  Write-Include @{
    Plan = if ($data._plan) { [string]$data._plan } else { 'Claude' }
    Status = $statusLabel
    StatusText = $statusText
    SessionPercent = Number $session.percent
    SessionReset = ResetText ([string]$session.resets_at) 'Session reset unavailable'
    WeekPercent = Number $week.percent
    WeekReset = ResetText ([string]$week.resets_at) 'Week reset unavailable'
    ModelLabel = if ($model.label) { [string]$model.label } else { 'Weekly model' }
    ModelPercent = Number $model.percent
    CodexPlan = if ($codex.plan) { (Get-Culture).TextInfo.ToTitleCase([string]$codex.plan) } else { 'Codex' }
    CodexStatus = $codexStatus
    CodexPrimaryLabel = WindowLabel $codexPrimary 'Usage'
    CodexPrimaryPercent = Number $codexPrimary.usedPercent
    CodexPrimaryReset = ResetEpochText $codexPrimary.resetsAt 'Reset unavailable'
    CodexSecondaryLabel = WindowLabel $codexSecondary 'Additional limit'
    CodexSecondaryPercent = Number $codexSecondary.usedPercent
    CodexSecondaryReset = ResetEpochText $codexSecondary.resetsAt 'Not reported'
    CodexSecondaryHidden = if ($codexSecondary) { 0 } else { 1 }
  }
} catch {
  Write-Include @{
    Plan = 'Claude'; Status = 'ACTION NEEDED'; StatusText = 'Could not start the Claude usage reader'
    SessionPercent = 0; SessionReset = 'No data'; WeekPercent = 0; WeekReset = 'No data'
    ModelLabel = 'Weekly model'; ModelPercent = 0
    CodexPlan = 'Codex'; CodexStatus = 'UNAVAILABLE'; CodexPrimaryLabel = 'Usage'; CodexPrimaryPercent = 0
    CodexPrimaryReset = 'No data'; CodexSecondaryLabel = 'Additional limit'; CodexSecondaryPercent = 0
    CodexSecondaryReset = 'No data'; CodexSecondaryHidden = 1
  }
}
