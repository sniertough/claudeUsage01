[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$SourceScript,
  [Parameter(Mandatory = $true)][string]$OutputPath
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

function Write-Include([hashtable]$Values) {
  $dir = Split-Path -Parent $OutputPath
  New-Item -ItemType Directory -Path $dir -Force | Out-Null
  $lines = @('[Variables]')
  foreach ($key in $Values.Keys) { $lines += ('{0}={1}' -f $key, (Safe-Ini ([string]$Values[$key]))) }
  $temp = "$OutputPath.$([Guid]::NewGuid().ToString('N')).tmp"
  [IO.File]::WriteAllLines($temp, $lines, (New-Object Text.UTF8Encoding($false)))
  Move-Item -LiteralPath $temp -Destination $OutputPath -Force
}

try {
  $raw = & $SourceScript -Json -Force
  $data = $raw | ConvertFrom-Json -ErrorAction Stop
  $rows = @($data._rows)
  $session = @($rows | Where-Object { $_.kind -eq 'session' }) | Select-Object -First 1
  $week = @($rows | Where-Object { $_.kind -eq 'weekly_all' }) | Select-Object -First 1
  $model = @($rows | Where-Object { $_.kind -eq 'weekly_scoped' }) | Select-Object -First 1
  $status = [string]$data._status
  $statusLabel = if ($status -eq 'live') { 'LIVE' } elseif ($status -eq 'stale') { 'CACHED' } else { 'ACTION NEEDED' }
  $statusText = if ($status -eq 'live') { "Updated $((Get-Date).ToString('h:mm tt'))" } elseif ($data._error -eq 'no_token') { 'Sign in with Claude Code, then refresh' } elseif ($data._error -eq 'auth') { 'Open Claude Code to refresh your session' } elseif ($data._error -eq 'rate_limit') { 'Rate limited; showing cached data' } else { 'Could not refresh; showing cached data' }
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
  }
} catch {
  Write-Include @{
    Plan = 'Claude'; Status = 'ACTION NEEDED'; StatusText = 'Could not start the Claude usage reader'
    SessionPercent = 0; SessionReset = 'No data'; WeekPercent = 0; WeekReset = 'No data'
    ModelLabel = 'Weekly model'; ModelPercent = 0
  }
}
