$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$serverSetup = $IsLinux -or $env:BUDDY_TEST_LINUX -eq '1'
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
    try { $hasKey = [bool](Read-BuddySecret ([IO.Path]::Combine($configDir, 'key.dpapi'))) } catch { $hasKey = $false }
    if (-not $hasKey -and [IO.File]::Exists([IO.Path]::Combine($configDir, 'key.txt'))) {
        $hasKey = -not [string]::IsNullOrWhiteSpace([IO.File]::ReadAllText([IO.Path]::Combine($configDir, 'key.txt')))
    }
} else {
    $keyFile = [IO.Path]::Combine($configDir, 'key.txt')
    if ([IO.File]::Exists($keyFile)) { $hasKey = -not [string]::IsNullOrWhiteSpace([IO.File]::ReadAllText($keyFile)) }
}
Report-Check 'AI provider key is saved' $hasKey 'Run buddy --setup to add your key.'
Report-Check "buddy folder exists" ([IO.Directory]::Exists($root)) 'Run the install line again.'
try {
    $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($root))
    $freeGb = [Math]::Round($drive.AvailableFreeSpace / 1GB, 1)
    Report-Check "Disk space free: $freeGb GB" ($freeGb -gt 1) 'Free up some disk space.'
} catch {}
$phoneOn = [IO.File]::Exists([IO.Path]::Combine($root, 'home', 'phone.json'))
Write-Host "Phone buddy: $(if ($phoneOn) { 'on (buddy --phone off turns it off)' } else { 'off (buddy --phone pairs it)' })"
Write-Host 'Having trouble? Ask in the DevHub Discord (a direct line to buddy): https://discord.gg/3uSVKsGfNF'
exit $(if ($ok) { 0 } else { 1 })
