[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$CaptureScript,
  [string]$SettingsPath = (Join-Path $HOME '.claude\settings.json')
)

$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $CaptureScript -PathType Leaf)) { exit 0 }
$settingsDirectory = Split-Path -Parent $SettingsPath
if ($settingsDirectory) { New-Item -ItemType Directory -Path $settingsDirectory -Force | Out-Null }

if (Test-Path -LiteralPath $SettingsPath) {
  try { $settings = Get-Content -LiteralPath $SettingsPath -Raw | ConvertFrom-Json -ErrorAction Stop } catch { exit 0 }
} else {
  $settings = [pscustomobject]@{}
}

$escapedCapture = $CaptureScript.Replace('"', '\"')
$command = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' + $escapedCapture + '"'
$changed = $false

if (-not $settings.statusLine) {
  $bridge = [pscustomobject]@{ type = 'command'; command = $command; refreshInterval = 30 }
  $settings | Add-Member -NotePropertyName statusLine -NotePropertyValue $bridge
  $changed = $true
} elseif ([string]$settings.statusLine.command -match 'Capture-ClaudeUsageStatus\.ps1') {
  $settings.statusLine.type = 'command'
  $settings.statusLine.command = $command
  if ($null -eq $settings.statusLine.refreshInterval) {
    $settings.statusLine | Add-Member -NotePropertyName refreshInterval -NotePropertyValue 30
  } else {
    $settings.statusLine.refreshInterval = 30
  }
  $changed = $true
}

if (-not $changed) { exit 0 }
$temporary = "$SettingsPath.$([Guid]::NewGuid().ToString('N')).tmp"
try {
  [IO.File]::WriteAllText($temporary, ($settings | ConvertTo-Json -Depth 100), (New-Object Text.UTF8Encoding($false)))
  Move-Item -LiteralPath $temporary -Destination $SettingsPath -Force
} finally {
  if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue }
}

