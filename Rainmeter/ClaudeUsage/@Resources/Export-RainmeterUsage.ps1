[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$SourceScript,
  [Parameter(Mandatory = $true)][string]$OutputPath,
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

function Start-SessionAfterReset($Session, [string]$Status) {
  $stateDir = if ($env:CLAUDE_USAGE_STATE_DIR) { $env:CLAUDE_USAGE_STATE_DIR } else { Join-Path $HOME '.claude-usage' }
  $statePath = Join-Path $stateDir 'widget-auto-start.json'
  if ($AutoStartSession -ne 1) {
    Remove-Item -LiteralPath $statePath -Force -ErrorAction SilentlyContinue
    return $null
  }
  if ($Status -ne 'live' -or -not $Session) { return $null }
  New-Item -ItemType Directory -Path $stateDir -Force | Out-Null
  $state = Read-LocalJson $statePath
  $now = [DateTimeOffset]::UtcNow
  $armedAt = $null
  if ($state -and $state.armed_reset_at) {
    try { $armedAt = [DateTimeOffset]::Parse([string]$state.armed_reset_at).ToUniversalTime() } catch { $armedAt = $null }
  }

  # Only start a fresh session after a reset we observed beforehand. If the user has
  # already used the new session, leave it alone instead of adding another request.
  if ($armedAt -and $now -ge $armedAt -and [string]$state.triggered_reset_at -ne $armedAt.ToString('o')) {
    $percent = 100
    try { $percent = [double]$Session.percent } catch {}
    if ($percent -le 0.1) {
      $claude = Get-Command claude -ErrorAction SilentlyContinue | Select-Object -First 1
      $claudePath = if ($claude) { if ($claude.Path) { $claude.Path } else { $claude.Source } } else { $null }
      if (-not $claudePath) {
        $npmClaudePs1 = Join-Path $env:APPDATA 'npm\claude.ps1'
        $npmClaudeCmd = Join-Path $env:APPDATA 'npm\claude.cmd'
        if (Test-Path -LiteralPath $npmClaudePs1) { $claudePath = $npmClaudePs1 }
        elseif (Test-Path -LiteralPath $npmClaudeCmd) { $claudePath = $npmClaudeCmd }
      }
      if ($claudePath) {
        $arguments = '-p --max-turns 1 "Reply with exactly: READY"'
        if ([IO.Path]::GetExtension($claudePath) -ieq '.ps1') {
          $launcher = (Get-Command powershell.exe -ErrorAction Stop).Source
          Start-Process -FilePath $launcher -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "' + $claudePath + '" ' + $arguments) -WindowStyle Hidden
        } else {
          Start-Process -FilePath $claudePath -ArgumentList $arguments -WindowStyle Hidden
        }
        Write-LocalJson $statePath ([ordered]@{ armed_reset_at = $armedAt.ToString('o'); triggered_reset_at = $armedAt.ToString('o'); triggered_at = $now.ToString('o') })
        return 'Session starter sent'
      }
      return 'Auto-start needs Claude Code on PATH'
    }
    Write-LocalJson $statePath ([ordered]@{ armed_reset_at = $armedAt.ToString('o'); triggered_reset_at = $armedAt.ToString('o'); skipped_at = $now.ToString('o') })
    return 'New session already used'
  }

  if (-not $Session.resets_at) { return $null }
  try { $resetAt = [DateTimeOffset]::Parse([string]$Session.resets_at).ToUniversalTime() } catch { return $null }
  if ($resetAt -gt $now -and (-not $armedAt -or $armedAt.ToString('o') -ne $resetAt.ToString('o'))) {
    Write-LocalJson $statePath ([ordered]@{ armed_reset_at = $resetAt.ToString('o') })
  }
  return $null
}

try {
  $raw = & $SourceScript -Json -Force
  $data = $raw | ConvertFrom-Json -ErrorAction Stop
  $rows = @($data._rows)
  $session = @($rows | Where-Object { $_.kind -eq 'session' }) | Select-Object -First 1
  $week = @($rows | Where-Object { $_.kind -eq 'weekly_all' }) | Select-Object -First 1
  $model = @($rows | Where-Object { $_.kind -eq 'weekly_scoped' }) | Select-Object -First 1
  $status = [string]$data._status
  $autoStartResult = Start-SessionAfterReset $session $status
  $statusLabel = if ($status -eq 'live') { 'LIVE' } elseif ($status -eq 'stale') { 'CACHED' } else { 'ACTION NEEDED' }
  $statusText = if ($autoStartResult) { $autoStartResult } elseif ($status -eq 'live') { "Updated $((Get-Date).ToString('h:mm tt'))" } elseif ($data._error -eq 'no_token') { 'Sign in with Claude Code, then refresh' } elseif ($data._error -eq 'auth') { 'Open Claude Code to refresh your session' } elseif ($data._error -eq 'rate_limit') { 'Rate limited; showing cached data' } else { 'Could not refresh; showing cached data' }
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
