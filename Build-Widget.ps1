[CmdletBinding()]
param(
  [string]$OutputPath,
  [string]$SourceRoot
)

$ErrorActionPreference = 'Stop'
if (-not $SourceRoot) { $SourceRoot = $PSScriptRoot }
$root = [IO.Path]::GetFullPath($SourceRoot)
if (-not $OutputPath) { $OutputPath = Join-Path $root 'ClaudeUsageWidget.exe' }
$OutputPath = [IO.Path]::GetFullPath($OutputPath)

$compiler = @(
  'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe',
  'C:\Windows\Microsoft.NET\Framework\v4.0.30319\csc.exe'
) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $compiler) { throw 'The .NET Framework C# compiler was not found.' }

$sources = @(
  (Join-Path $root 'WidgetManager.cs'),
  (Join-Path $root 'WidgetSettings.cs')
  (Join-Path $root 'KeyboardIntegration.cs')
)
$resourceFiles = @(
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\smart_layout.exe'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\ClaudeUsage.ini'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\Export-RainmeterUsage.ps1'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\AutoTriggerMonitor.ps1'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\Capture-ClaudeUsageStatus.ps1'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\Ensure-ClaudeStatusLineBridge.ps1'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\codex-usage.ps1'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\animation.lua'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\reminder-engine.lua'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\usage.inc'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\settings.inc'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\reminder-state.inc'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\Fonts\NotoSansThai-Variable.ttf'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\Fonts\OFL-NotoSansThai.txt'),
  (Join-Path $root 'claude-usage.ps1'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\Images\capy-sprite.png')
)
$storyImages = @(
  '01-capy-music.png',
  '02-capy-coffee.png',
  '03-capy-meets-duck.png',
  '04-capy-duck-dance.png',
  '05-kitten-bunny-meet.png',
  '06-kitten-bunny-mix.png',
  '07-kitten-bunny-shape.png',
  '08-kitten-bunny-cookies.png',
  '09-penguin-otter-rain.png',
  '10-penguin-otter-fold.png',
  '11-penguin-otter-boat.png',
  '12-penguin-otter-rainbow.png',
  '13-dragon-fox-meet.png',
  '14-dragon-fox-fireflies.png',
  '15-dragon-fox-stars.png',
  '16-dragon-fox-sleep.png'
)
$storyRoot = Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\Images\Story'
$resourceFiles += $storyImages | ForEach-Object { Join-Path $storyRoot $_ }

foreach ($path in $sources + $resourceFiles) {
  if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Required build input is missing: $path" }
}

$outputDirectory = Split-Path -Parent $OutputPath
if ($outputDirectory -and -not (Test-Path -LiteralPath $outputDirectory)) {
  New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
}

$arguments = @(
  '/nologo',
  '/target:winexe',
  '/optimize+',
  '/reference:System.Windows.Forms.dll',
  '/reference:System.Drawing.dll',
  "/out:$OutputPath"
)
$arguments += $sources
foreach ($path in $resourceFiles) {
  $resourceName = 'ClaudeUsageWidget.Resources.' + [IO.Path]::GetFileName($path)
  $arguments += "/resource:$path,$resourceName"
}

& $compiler @arguments
if ($LASTEXITCODE -ne 0) { throw "Widget compilation failed with exit code $LASTEXITCODE." }

$result = Get-Item -LiteralPath $OutputPath
Write-Host ("Built {0} ({1:N0} bytes)" -f $result.FullName, $result.Length) -ForegroundColor Green
