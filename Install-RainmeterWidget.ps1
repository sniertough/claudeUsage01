[CmdletBinding()]
param(
  [string]$RainmeterSkinsPath = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Rainmeter\Skins')
)

$ErrorActionPreference = 'Stop'
$source = Join-Path $PSScriptRoot 'Rainmeter\ClaudeUsage'
$destination = Join-Path $RainmeterSkinsPath 'ClaudeUsage'

if (-not (Test-Path -LiteralPath $RainmeterSkinsPath)) {
  throw "Rainmeter skins folder was not found at '$RainmeterSkinsPath'. Install Rainmeter first, open it once, then run this command again."
}

New-Item -ItemType Directory -Path $destination -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $source 'ClaudeUsage.ini') -Destination (Join-Path $destination 'ClaudeUsage.ini') -Force
Copy-Item -LiteralPath (Join-Path $source '@Resources') -Destination (Join-Path $destination '@Resources') -Recurse -Force
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'claude-usage.ps1') -Destination (Join-Path $destination '@Resources\claude-usage.ps1') -Force
if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'ClaudeUsageWidget.exe')) {
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'ClaudeUsageWidget.exe') -Destination (Join-Path $destination '@Resources\ClaudeUsageWidget.exe') -Force
}

$rainmeterExe = @(
  (Join-Path $env:ProgramFiles 'Rainmeter\Rainmeter.exe'),
  (Join-Path ${env:ProgramFiles(x86)} 'Rainmeter\Rainmeter.exe')
) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1

if ($rainmeterExe) {
  Start-Process -FilePath $rainmeterExe -ArgumentList '!RefreshApp'
  Start-Sleep -Milliseconds 750
  Start-Process -FilePath $rainmeterExe -ArgumentList '!ActivateConfig', 'ClaudeUsage', 'ClaudeUsage.ini'
}

Write-Host 'Installed ClaudeUsage Rainmeter skin.' -ForegroundColor Green
Write-Host 'If it did not open automatically: right-click the Rainmeter tray icon, Manage, then load ClaudeUsage.ini.'
