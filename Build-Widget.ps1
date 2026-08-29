[CmdletBinding()]
param(
  [string]$OutputPath
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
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
)
$resourceFiles = @(
  (Join-Path $root 'Rainmeter\ClaudeUsage\ClaudeUsage.ini'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\Export-RainmeterUsage.ps1'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\AutoTriggerMonitor.ps1'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\codex-usage.ps1'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\animation.lua'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\reminder-engine.lua'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\usage.inc'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\settings.inc'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\reminder-state.inc'),
  (Join-Path $root 'claude-usage.ps1'),
  (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\Images\capy-sprite.png')
)
$resourceFiles += Get-ChildItem -LiteralPath (Join-Path $root 'Rainmeter\ClaudeUsage\@Resources\Images\Story') -Filter '*.png' -File | Sort-Object Name | Select-Object -ExpandProperty FullName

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
