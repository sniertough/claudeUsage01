<#
  Reads the Claude Code OAuth credential already stored on this Windows account and
  returns plan-usage data. No token is written to this repository or its logs.
#>
[CmdletBinding()]
param(
  [switch]$Json,
  [switch]$Force
)

$ErrorActionPreference = 'Stop'

function Get-EnvInt([string]$Name, [int]$Fallback) {
  $raw = [Environment]::GetEnvironmentVariable($Name)
  $value = 0
  if ($raw -and [int]::TryParse($raw, [ref]$value) -and $value -ge 0) { return $value }
  return $Fallback
}

function Get-ClaudeCodeVersion {
  if ($env:CLAUDE_USAGE_CLAUDE_VERSION -match '^\d+\.\d+\.\d+') { return $Matches[0] }

  $versions = @()
  $extensionRoot = Join-Path $HOME '.vscode\extensions'
  if (Test-Path -LiteralPath $extensionRoot) {
    foreach ($directory in @(Get-ChildItem -LiteralPath $extensionRoot -Directory -Filter 'anthropic.claude-code-*' -ErrorAction SilentlyContinue)) {
      if ($directory.Name -match '^anthropic\.claude-code-(\d+\.\d+\.\d+)') { $versions += $Matches[1] }
    }
  }

  try {
    $command = Get-Command claude -ErrorAction Stop
    $reported = [string](& $command.Source --version 2>$null)
    if ($reported -match '(\d+\.\d+\.\d+)') { $versions += $Matches[1] }
  } catch {}

  if ($versions.Count -gt 0) {
    return ($versions | Sort-Object { [version]$_ } -Descending | Select-Object -First 1)
  }
  return '2.1.204'
}

function Get-HttpStatusCode($ErrorRecord) {
  try { return [int]$ErrorRecord.Exception.Response.StatusCode } catch { return 0 }
}

function Get-RetryAfterSeconds($ErrorRecord) {
  try {
    $response = $ErrorRecord.Exception.Response
    $raw = [string]$response.Headers['Retry-After']
    $seconds = 0
    if ($raw -and [int]::TryParse($raw, [ref]$seconds)) { return [Math]::Max(0, $seconds) }
  } catch {}
  return 0
}

function Write-AtomicUtf8([string]$Path, [string]$Content) {
  $temporary = "$Path.$([Guid]::NewGuid().ToString('N')).tmp"
  try {
    [System.IO.File]::WriteAllText($temporary, $Content, (New-Object System.Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $temporary -Destination $Path -Force
  } finally {
    if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue }
  }
}

function Read-JsonFile([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) { return $null }
  try { return (Get-Content -LiteralPath $Path -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop) } catch { return $null }
}

function ConvertTo-Hashtable($Value) {
  if ($null -eq $Value) { return $null }
  if ($Value -is [System.Collections.IDictionary]) {
    $copy = [ordered]@{}
    foreach ($key in $Value.Keys) { $copy[$key] = ConvertTo-Hashtable $Value[$key] }
    return $copy
  }
  if ($Value -is [System.Collections.IEnumerable] -and -not ($Value -is [string])) {
    return @($Value | ForEach-Object { ConvertTo-Hashtable $_ })
  }
  if ($Value -is [pscustomobject]) {
    $copy = [ordered]@{}
    foreach ($property in $Value.PSObject.Properties) { $copy[$property.Name] = ConvertTo-Hashtable $property.Value }
    return $copy
  }
  return $Value
}

function Get-CredentialLocation {
  if ($env:CLAUDE_USAGE_CREDENTIAL_FILE) {
    return $env:CLAUDE_USAGE_CREDENTIAL_FILE
  }
  $configDir = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }
  $candidates = @(
    (Join-Path $configDir '.credentials.json'),
    (Join-Path $configDir 'credentials.json')
  )
  foreach ($candidate in $candidates) {
    if (Test-Path -LiteralPath $candidate) { return $candidate }
  }
  return $null
}

function Get-UsageRows($Data) {
  $rows = @()
  if ($Data.limits) {
    foreach ($limit in $Data.limits) {
      $kind = [string]$limit.kind
      $label = switch ($kind) {
        'session' { 'Current session' }
        'weekly_all' { 'Current week' }
        'weekly_scoped' {
          $model = $limit.scope.model.display_name
          if ($model) { "Weekly - $model" } else { 'Weekly - model' }
        }
        default { if ($limit.name) { [string]$limit.name } else { $kind } }
      }
      if ($label) {
        $rows += [ordered]@{ label = $label; percent = [Math]::Round([double]$limit.percent, 1); resets_at = $limit.resets_at; kind = $kind }
      }
    }
  }
  if ($rows.Count -eq 0) {
    if ($Data.five_hour) { $rows += [ordered]@{ label = 'Current session'; percent = [Math]::Round([double]$Data.five_hour.utilization, 1); resets_at = $Data.five_hour.resets_at; kind = 'session' } }
    if ($Data.seven_day) { $rows += [ordered]@{ label = 'Current week'; percent = [Math]::Round([double]$Data.seven_day.utilization, 1); resets_at = $Data.seven_day.resets_at; kind = 'weekly_all' } }
  }
  return $rows
}

function Read-StatusLineUsage([string]$Path, [int]$MaxAgeSeconds) {
  if (-not (Test-Path -LiteralPath $Path)) { return $null }
  try {
    $age = ((Get-Date) - (Get-Item -LiteralPath $Path).LastWriteTime).TotalSeconds
    if ($age -lt 0 -or $age -gt $MaxAgeSeconds) { return $null }
    $source = Read-JsonFile $Path
    if (-not $source -or (-not $source.five_hour -and -not $source.seven_day)) { return $null }
    return $source
  } catch { return $null }
}

function Get-PlanLabel($Credential) {
  $tier = [string]$Credential.rateLimitTier
  $subscription = [string]$Credential.subscriptionType
  switch -Regex ($tier.ToLowerInvariant()) {
    'default_claude_max_20x' { return 'Max (20x)' }
    'default_claude_max_5x' { return 'Max (5x)' }
    'pro' { return 'Pro' }
    'max' { return 'Max' }
  }
  if ($subscription) { return ($subscription.Substring(0, 1).ToUpperInvariant() + $subscription.Substring(1)) }
  return 'Claude'
}

function Add-Metadata($Data, [string]$Status, [string]$Error, [string]$Plan) {
  $result = ConvertTo-Hashtable $Data
  if (-not $result) { $result = [ordered]@{} }
  $result['_status'] = $Status
  if ($Error) { $result['_error'] = $Error } else { $result.Remove('_error') }
  if ($Plan) { $result['_plan'] = $Plan }
  $result['_fetched_at'] = (Get-Date).ToString('o')
  $result['_rows'] = @(Get-UsageRows $result)
  return $result
}

function Emit($Payload) {
  if ($Json) { $Payload | ConvertTo-Json -Depth 100 -Compress; return }
  $status = [string]$Payload['_status']
  if ($status -eq 'error') {
    Write-Host "Claude Usage: $($Payload['_error'])" -ForegroundColor Red
    return
  }
  Write-Host "`n  Claude Usage  -  $($Payload['_plan'])" -ForegroundColor Cyan
  Write-Host ('  ' + ('-' * 48))
  foreach ($row in $Payload['_rows']) {
    $percent = [Math]::Min(100, [Math]::Max(0, [int][Math]::Round([double]$row.percent)))
    $fill = [int][Math]::Round($percent * 24 / 100)
    $bar = ('#' * $fill) + ('.' * (24 - $fill))
    Write-Host ('  {0,-24} {1,3}%  {2}' -f $row.label, $percent, $bar)
    if ($row.resets_at) { Write-Host "                           resets $($row.resets_at)" -ForegroundColor DarkGray }
  }
  if ($status -eq 'stale') { Write-Host "  Showing cached data ($($Payload['_error']))." -ForegroundColor Yellow }
  Write-Host ''
}

$ttl = Get-EnvInt 'CU_TTL' 300
$backoffSeconds = Get-EnvInt 'CU_BACKOFF' 600
$stateDir = if ($env:CLAUDE_USAGE_STATE_DIR) { $env:CLAUDE_USAGE_STATE_DIR } else { Join-Path $HOME '.claude-usage' }
$cacheFile = Join-Path $stateDir 'usage-cache.json'
$backoffFile = Join-Path $stateDir 'usage-backoff-until.txt'
$statusLineFile = Join-Path $stateDir 'statusline-usage.json'
New-Item -ItemType Directory -Path $stateDir -Force | Out-Null

$cache = Read-JsonFile $cacheFile
$credentialPath = Get-CredentialLocation
$credentialJson = if ($credentialPath) { Read-JsonFile $credentialPath } else { $null }
$credential = if ($credentialJson -and $credentialJson.claudeAiOauth) { $credentialJson.claudeAiOauth } else { $credentialJson }
$token = if ($env:CLAUDE_USAGE_TOKEN) { $env:CLAUDE_USAGE_TOKEN } elseif ($credential) { [string]$credential.accessToken } else { '' }
$plan = if ($credential) { Get-PlanLabel $credential } elseif ($cache._plan) { [string]$cache._plan } else { 'Claude' }

# Scope cached usage and retry state to the signed-in credential. Store only a
# one-way fingerprint, never the credential itself. Refresh-token rotation also
# invalidates the cache conservatively.
$identityFile = Join-Path $stateDir 'credential-fingerprint.txt'
if ($token) {
  $identityValue = if ($credential.refreshToken -and -not $env:CLAUDE_USAGE_TOKEN) { [string]$credential.refreshToken } else { $token }
  $sha = [Security.Cryptography.SHA256]::Create()
  try { $fingerprint = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($identityValue))).Replace('-', '') } finally { $sha.Dispose() }
  $previous = if (Test-Path -LiteralPath $identityFile) { (Get-Content -LiteralPath $identityFile -Raw).Trim() } else { '' }
  if ($previous -ne $fingerprint) {
    $cache = $null
    foreach ($oldFile in @($cacheFile, $backoffFile, $statusLineFile)) {
      Remove-Item -LiteralPath $oldFile -Force -ErrorAction SilentlyContinue
    }
    Write-AtomicUtf8 $identityFile $fingerprint
  }
}

$statusLineUsage = Read-StatusLineUsage $statusLineFile (Get-EnvInt 'CU_STATUS_TTL' 900)
if ($statusLineUsage -and $credentialPath -and (Get-Item -LiteralPath $statusLineFile).LastWriteTimeUtc -lt (Get-Item -LiteralPath $credentialPath).LastWriteTimeUtc) { $statusLineUsage = $null }
if ($statusLineUsage) {
  $live = Add-Metadata $statusLineUsage 'live' $null $plan
  Write-AtomicUtf8 $cacheFile ($live | ConvertTo-Json -Depth 100)
  Remove-Item -LiteralPath $backoffFile -Force -ErrorAction SilentlyContinue
  Emit $live
  exit 0
}

if (-not $Force -and $cache -and (Test-Path -LiteralPath $cacheFile)) {
  $age = ((Get-Date) - (Get-Item -LiteralPath $cacheFile).LastWriteTime).TotalSeconds
  if ($age -ge 0 -and $age -lt $ttl) { Emit $cache; exit 0 }
}

if (Test-Path -LiteralPath $backoffFile) {
  $until = 0L
  [long]::TryParse((Get-Content -LiteralPath $backoffFile -Raw).Trim(), [ref]$until) | Out-Null
  if ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() -lt $until) {
    if ($cache) { Emit (Add-Metadata $cache 'stale' 'rate_limit' $cache._plan) } else { Emit ([ordered]@{ _status = 'error'; _error = 'rate_limit'; _rows = @() }) }
    exit 0
  }
}

if (-not $token) {
  if ($cache) { Emit (Add-Metadata $cache 'stale' 'no_token' $cache._plan) } else { Emit ([ordered]@{ _status = 'error'; _error = 'no_token'; _rows = @() }) }
  exit 0
}

# Refresh only when the credential is close to expiry. This mirrors Claude Code's own OAuth flow,
# and avoids a race when the CLI is already running and maintaining its session.
if ($credential -and $credential.refreshToken -and -not $env:CLAUDE_USAGE_TOKEN) {
  $expiresAt = 0L
  [long]::TryParse([string]$credential.expiresAt, [ref]$expiresAt) | Out-Null
  $secondsLeft = if ($expiresAt -gt 0) { [Math]::Floor(($expiresAt / 1000) - [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) } else { 999999 }
  $claudeRunning = @(Get-Process -Name 'claude' -ErrorAction SilentlyContinue).Count -gt 0
  if ($secondsLeft -lt 900 -and -not $claudeRunning) {
    try {
      $refreshBody = @{ grant_type = 'refresh_token'; refresh_token = [string]$credential.refreshToken; client_id = '9d1c250a-e61b-44d9-88ed-5944d1962f5e' } | ConvertTo-Json -Compress
      $refreshed = Invoke-RestMethod -Method Post -Uri 'https://platform.claude.com/v1/oauth/token' -ContentType 'application/json' -Headers @{ Accept = 'application/json'; 'User-Agent' = 'claude-usage-dashboard/1.0' } -Body $refreshBody -TimeoutSec 15
      if ($refreshed.access_token) {
        $credential.accessToken = [string]$refreshed.access_token
        if ($refreshed.refresh_token) { $credential.refreshToken = [string]$refreshed.refresh_token }
        if ($refreshed.expires_in) { $credential.expiresAt = ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() + [long]$refreshed.expires_in) * 1000 }
        if ($credentialJson.claudeAiOauth) { $credentialJson.claudeAiOauth = $credential } else { $credentialJson = $credential }
        Write-AtomicUtf8 $credentialPath ($credentialJson | ConvertTo-Json -Depth 100)
        $token = [string]$credential.accessToken
      }
    } catch {
      if ($secondsLeft -le 0) {
        if ($cache) { Emit (Add-Metadata $cache 'stale' 'auth' $plan) } else { Emit ([ordered]@{ _status = 'error'; _error = 'auth'; _rows = @() }) }
        exit 0
      }
    }
  }
}

$apiUrl = if ($env:CLAUDE_USAGE_API_URL) { $env:CLAUDE_USAGE_API_URL } else { 'https://api.anthropic.com/api/oauth/usage?at_wall=1&skip_spend=1' }
$claudeUserAgent = 'claude-code/' + (Get-ClaudeCodeVersion)
$apiHeaders = @{
  Authorization = "Bearer $token"
  Accept = 'application/json'
  'Content-Type' = 'application/json'
  'User-Agent' = $claudeUserAgent
  'anthropic-beta' = 'oauth-2025-04-20'
}
try {
  $response = Invoke-RestMethod -Method Get -Uri $apiUrl -Headers $apiHeaders -TimeoutSec 15
  if (-not $response -or (-not $response.limits -and -not $response.five_hour)) { throw 'The usage endpoint returned an unexpected response.' }
  Remove-Item -LiteralPath $backoffFile -Force -ErrorAction SilentlyContinue
  $live = Add-Metadata $response 'live' $null $plan
  Write-AtomicUtf8 $cacheFile ($live | ConvertTo-Json -Depth 100)
  Emit $live
} catch {
  $statusCode = Get-HttpStatusCode $_
  $message = "$statusCode $([string]$_.Exception.Message)"
  $reason = if ($message -match '(429|Too Many Requests)') { 'rate_limit' } elseif ($message -match '(401|403|Unauthorized|Forbidden)') { 'auth' } else { 'network' }
  if ($reason -eq 'rate_limit') {
    $retryAfter = Get-RetryAfterSeconds $_
    $delay = if ($retryAfter -gt 0) { [Math]::Min(3600, [Math]::Max(60, $retryAfter)) } else { $backoffSeconds }
    Write-AtomicUtf8 $backoffFile ([string]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() + $delay))
  }
  if ($cache) { Emit (Add-Metadata $cache 'stale' $reason $cache._plan) } else { Emit ([ordered]@{ _status = 'error'; _error = $reason; _rows = @() }) }
}
