$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$serverSetup = $IsLinux -or $env:BUDDY_TEST_LINUX -eq '1'
if ([Net.ServicePointManager]::SecurityProtocol -ne [Net.SecurityProtocolType]::SystemDefault) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
}
. (Join-Path $PSScriptRoot 'secrets.ps1')
. (Join-Path $PSScriptRoot 'chatstore.ps1')
$root = Get-BuddyRoot
$configDir = Initialize-BuddyRuntimeEnv $root
Import-BuddySecretsEnv $configDir
$ok = $true
function Report-Check([string]$Label, [bool]$Good, [string]$Fix) {
    if ($Good) { Write-Host "OK   $Label" }
    else { Write-Host "FAIL $Label - $Fix"; $script:ok = $false }
}

$exe = Get-BuddyRuntimeExe $root
Report-Check 'buddy runtime is installed' ([IO.File]::Exists($exe)) 'Run the install line again.'
Report-Check 'buddy setup is saved' ([IO.File]::Exists([IO.Path]::Combine($configDir, 'opencode.json'))) 'Run buddy --setup.'
$hasKey = $false
if (Test-BuddyDpapi) {
    try { $hasKey = [bool](Read-BuddyStoredKey $configDir 'provider') } catch { $hasKey = $false }
} else {
    $keyFile = [IO.Path]::Combine($configDir, 'key.txt')
    if ([IO.File]::Exists($keyFile)) { $hasKey = -not [string]::IsNullOrWhiteSpace([IO.File]::ReadAllText($keyFile)) }
}
Report-Check 'AI provider key is saved' $hasKey 'Run buddy --setup to add your key.'
Report-Check "buddy folder exists" ([IO.Directory]::Exists($root)) 'Run the install line again.'
$settings = Read-BuddySettings $root
$provider = if ($settings.Contains('provider')) { [string]$settings.provider } else { '' }
$model = if ($settings.Contains('model')) { [string]$settings.model } else { '' }
$baseUrl = if ($settings.Contains('baseURL')) { [string]$settings.baseURL } else { '' }
if ($provider -or $model) { Write-Host "Model: $provider$(if ($model) { " - $model" })" }
if ($hasKey -and $baseUrl -and -not ($env:BUDDY_TEST_CAPTURE -or $env:BUDDY_DISABLE_STATUS_CHECK -or $env:BUDDY_NONINTERACTIVE)) {
    $liveKey = $env:BUDDY_API_KEY
    if (-not $liveKey) {
        $keyFile = [IO.Path]::Combine($configDir, 'key.txt')
        if ([IO.File]::Exists($keyFile)) { $liveKey = ([IO.File]::ReadAllText($keyFile)).Trim() }
    }
    if ($liveKey) {
        try {
            $response = Invoke-WebRequest -UseBasicParsing -Uri ($baseUrl.TrimEnd('/') + '/models') -Headers @{Authorization = "Bearer $liveKey"} -TimeoutSec 8 -MaximumRedirection 0
            Write-Host 'OK   AI service is reachable and the key works'
        } catch {
            $status = 0
            try { if ($_.Exception.Response) { $status = [int]$_.Exception.Response.StatusCode } } catch {}
            if ($status -in 401, 403) {
                Report-Check 'AI service accepts the key' $false 'Your key was rejected. Run buddy --setup to check or replace it.'
            } elseif ($status -eq 404) {
                Report-Check 'AI service address works' $false 'The service address was not found. Run buddy --setup to check the provider address.'
            } elseif ($status -eq 429) {
                Write-Host 'OK   AI service is reachable (free limit hit right now - run buddy --models to switch, or buddy --status).'
            } else {
                Report-Check 'AI service is reachable' $false 'Could not reach the AI service. Check your internet connection, then try again. If it keeps failing, run buddy --status.'
            }
        }
    }
}
try {
    $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($root))
    $freeGb = [Math]::Round($drive.AvailableFreeSpace / 1GB, 1)
    Report-Check "Disk space free: $freeGb GB" ($freeGb -gt 1) 'Free up some disk space.'
} catch {}
$usage = Get-BuddyUsageCache $root
if ($usage) {
    if ($usage.ContainsKey('status') -and [int]$usage.status -eq 429) {
        Write-Host 'INFO Free limit was hit on your last request - run buddy --models to switch free provider, or buddy --status.'
    } elseif ($usage.ContainsKey('remainingRequests') -and $null -ne $usage.remainingRequests -and [double]$usage.remainingRequests -le 5) {
        Write-Host "INFO Free requests low: about $([Math]::Floor([double]$usage.remainingRequests)) left on this model - run buddy --models to switch."
    }
}
$phoneOn = [IO.File]::Exists([IO.Path]::Combine($root, 'home', 'phone.json'))
if ($phoneOn) {
    $phone = Get-BuddyPhoneStatus $root
    if ($phone.Listening) {
        Write-Host "OK   Phone buddy service is answering on port $($phone.Port) (turn off with buddy --phone off)"
    } else {
        Write-Host 'FAIL Phone buddy is on but not answering - keep this PC on and awake. Run buddy --phone start, or double-click the Phone buddy icon on your desktop for a fresh link.'
        $ok = $false
    }
} else {
    Write-Host 'Phone buddy: off (buddy --phone pairs it)'
}
Write-Host 'Having trouble? Ask in the DevHub Discord (a direct line to buddy): https://discord.gg/3uSVKsGfNF'
exit $(if ($ok) { 0 } else { 1 })
