[CmdletBinding()]
param(
  [string]$RainmeterSkinsPath = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Rainmeter\Skins'),
  [switch]$SkipRainmeterRefresh
)

$ErrorActionPreference = 'Stop'
$source = Join-Path $PSScriptRoot 'Rainmeter\ClaudeUsage'
$destination = Join-Path $RainmeterSkinsPath 'ClaudeUsage'

if (-not (Test-Path -LiteralPath $RainmeterSkinsPath)) {
  throw "Rainmeter skins folder was not found at '$RainmeterSkinsPath'. Install Rainmeter first, open it once, then run this command again."
}

New-Item -ItemType Directory -Path $destination -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $source 'ClaudeUsage.ini') -Destination (Join-Path $destination 'ClaudeUsage.ini') -Force
$sourceResources = Join-Path $source '@Resources'
$destinationResources = Join-Path $destination '@Resources'
New-Item -ItemType Directory -Path $destinationResources -Force | Out-Null
$mutableFiles = @('settings.inc', 'reminder-state.inc', 'usage.inc')
Get-ChildItem -LiteralPath $sourceResources -Recurse -File | ForEach-Object {
  $relative = $_.FullName.Substring($sourceResources.Length).TrimStart('\')
  $target = Join-Path $destinationResources $relative
  $targetDirectory = Split-Path -Parent $target
  if (-not (Test-Path -LiteralPath $targetDirectory)) {
    New-Item -ItemType Directory -Path $targetDirectory -Force | Out-Null
  }
  $isMutableRootFile = -not $relative.Contains('\') -and $mutableFiles -contains $relative
  if (-not $isMutableRootFile -or -not (Test-Path -LiteralPath $target)) {
    Copy-Item -LiteralPath $_.FullName -Destination $target -Force
  }
}
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'claude-usage.ps1') -Destination (Join-Path $destination '@Resources\claude-usage.ps1') -Force
if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'ClaudeUsageWidget.exe')) {
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'ClaudeUsageWidget.exe') -Destination (Join-Path $destination '@Resources\ClaudeUsageWidget.exe') -Force
}

$settingsPath = Join-Path $destinationResources 'settings.inc'
$settingDefaults = [ordered]@{
  AnimationDelay = '500'
  UsageRefreshSeconds = '30'
  WindowZPosition = '0'
  AutoStartSession = '0'
  BreakRemindersEnabled = '1'
  EyeIntervalMinutes = '20'
  EyeBreakSeconds = '20'
  StretchIntervalMinutes = '60'
  IdleResetMinutes = '10'
  ReminderLanguage = 'th'
  FocusDurationMinutes = '60'
}
$settingsText = if (Test-Path -LiteralPath $settingsPath) { [IO.File]::ReadAllText($settingsPath) } else { "[Variables]$([Environment]::NewLine)" }
foreach ($entry in $settingDefaults.GetEnumerator()) {
  if ($settingsText -notmatch "(?m)^$([Regex]::Escape($entry.Key))=") {
    if ($settingsText.Length -gt 0 -and -not $settingsText.EndsWith("`n")) { $settingsText += [Environment]::NewLine }
    $settingsText += "$($entry.Key)=$($entry.Value)$([Environment]::NewLine)"
  }
}
[IO.File]::WriteAllText($settingsPath, $settingsText, (New-Object Text.UTF8Encoding($false)))

$rainmeterExe = @(
  (Join-Path $env:ProgramFiles 'Rainmeter\Rainmeter.exe'),
  (Join-Path ${env:ProgramFiles(x86)} 'Rainmeter\Rainmeter.exe')
) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1

if ($rainmeterExe -and -not $SkipRainmeterRefresh) {
  Start-Process -FilePath $rainmeterExe -ArgumentList '!RefreshApp'
  Start-Sleep -Milliseconds 750
  Start-Process -FilePath $rainmeterExe -ArgumentList '!ActivateConfig', 'ClaudeUsage', 'ClaudeUsage.ini'
}

Write-Host 'Installed ClaudeUsage Rainmeter skin.' -ForegroundColor Green
Write-Host 'If it did not open automatically: right-click the Rainmeter tray icon, Manage, then load ClaudeUsage.ini.'
