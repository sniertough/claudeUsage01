[CmdletBinding()]
param(
  [string]$OutputPath = (Join-Path $HOME '.claude-usage\statusline-usage.json')
)

$ErrorActionPreference = 'Stop'

function Reset-Iso($Epoch) {
  if ($null -eq $Epoch) { return $null }
  try { return [DateTimeOffset]::FromUnixTimeSeconds([long]$Epoch).ToString('o') } catch { return $null }
}

function Window($Value) {
  if ($null -eq $Value -or $null -eq $Value.used_percentage) { return $null }
  return [ordered]@{
    utilization = [double]$Value.used_percentage
    resets_at = Reset-Iso $Value.resets_at
  }
}

try {
  $raw = [Console]::In.ReadToEnd()
  if (-not $raw) { exit 0 }
  $inputData = $raw | ConvertFrom-Json -ErrorAction Stop
  if (-not $inputData.rate_limits) { exit 0 }

  $fiveHour = Window $inputData.rate_limits.five_hour
  $sevenDay = Window $inputData.rate_limits.seven_day
  if (-not $fiveHour -and -not $sevenDay) { exit 0 }

  $payload = [ordered]@{ captured_at = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }
  if ($fiveHour) { $payload.five_hour = $fiveHour }
  if ($sevenDay) { $payload.seven_day = $sevenDay }

  $directory = Split-Path -Parent $OutputPath
  if ($directory) { New-Item -ItemType Directory -Path $directory -Force | Out-Null }
  $temporary = "$OutputPath.$([Guid]::NewGuid().ToString('N')).tmp"
  try {
    [IO.File]::WriteAllText($temporary, ($payload | ConvertTo-Json -Depth 10 -Compress), (New-Object Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $temporary -Destination $OutputPath -Force
  } finally {
    if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue }
  }
} catch {
  exit 0
}

