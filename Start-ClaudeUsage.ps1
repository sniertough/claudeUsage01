<# Starts a dependency-free local dashboard. Stop it with Ctrl+C. #>
[CmdletBinding()]
param(
  [ValidateRange(1024, 65535)][int]$Port = 8765,
  [switch]$NoBrowser
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$listener = New-Object System.Net.HttpListener

try {
  $listener.Prefixes.Add("http://127.0.0.1:$Port/")
  $listener.Start()
} catch {
  throw "Port $Port is unavailable. Run again with -Port 8766 (or another free local port)."
}

function Write-Response($Context, [int]$StatusCode, [string]$ContentType, [string]$Body) {
  $bytes = [Text.Encoding]::UTF8.GetBytes($Body)
  $Context.Response.StatusCode = $StatusCode
  $Context.Response.ContentType = "$ContentType; charset=utf-8"
  $Context.Response.ContentLength64 = $bytes.Length
  $Context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
  $Context.Response.Close()
}

function Get-UsageJson([bool]$Force) {
  $ps = (Get-Command powershell.exe -ErrorAction SilentlyContinue).Source
  if (-not $ps) { $ps = (Get-Command pwsh -ErrorAction Stop).Source }
  $scriptPath = Join-Path $root 'claude-usage.ps1'
  $start = New-Object System.Diagnostics.ProcessStartInfo
  $start.FileName = $ps
  $start.UseShellExecute = $false
  $start.RedirectStandardOutput = $true
  $start.RedirectStandardError = $true
  # Use the Arguments string instead of ProcessStartInfo.ArgumentList so this works in
  # Windows PowerShell 5.1 as well as PowerShell 7.
  $start.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`" -Json" + $(if ($Force) { ' -Force' } else { '' })
  $process = New-Object System.Diagnostics.Process
  $process.StartInfo = $start
  [void]$process.Start()
  $stdout = $process.StandardOutput.ReadToEnd()
  $stderr = $process.StandardError.ReadToEnd()
  $process.WaitForExit()
  if ($process.ExitCode -ne 0 -or -not $stdout) { throw "Usage script failed: $stderr" }
  return $stdout.Trim()
}

Write-Host "Claude Usage dashboard: http://127.0.0.1:$Port/" -ForegroundColor Cyan
Write-Host 'Keep this window open while using the dashboard. Press Ctrl+C to stop.' -ForegroundColor DarkGray
if (-not $NoBrowser) { Start-Process "http://127.0.0.1:$Port/" }

try {
  while ($listener.IsListening) {
    $context = $listener.GetContext()
    $path = $context.Request.Url.AbsolutePath
    try {
      if ($path -eq '/api/usage') {
        $force = $context.Request.QueryString['force'] -eq '1'
        Write-Response $context 200 'application/json' (Get-UsageJson $force)
      } elseif ($path -eq '/' -or $path -eq '/index.html' -or $path -eq '/app.js' -or $path -eq '/styles.css') {
        $relative = if ($path -eq '/' -or $path -eq '/index.html') { 'index.html' } else { $path.TrimStart('/') }
        $file = Join-Path $root $relative
        $type = if ($relative.EndsWith('.css')) { 'text/css' } elseif ($relative.EndsWith('.js')) { 'application/javascript' } else { 'text/html' }
        Write-Response $context 200 $type (Get-Content -LiteralPath $file -Raw)
      } else {
        Write-Response $context 404 'text/plain' 'Not found'
      }
    } catch {
      $body = @{ _status = 'error'; _error = 'server'; detail = $_.Exception.Message; _rows = @() } | ConvertTo-Json -Compress
      Write-Response $context 500 'application/json' $body
    }
  }
} finally {
  if ($listener.IsListening) { $listener.Stop() }
  $listener.Close()
}
