function Test-BuddyDpapi {
    return -not ($IsLinux -or $env:BUDDY_TEST_LINUX -eq '1')
}

function Protect-BuddySecret([string]$Value) {
    Add-Type -AssemblyName System.Security
    $bytes = [Text.Encoding]::UTF8.GetBytes($Value)
    return [Security.Cryptography.ProtectedData]::Protect($bytes, $null, [Security.Cryptography.DataProtectionScope]::CurrentUser)
}

function Unprotect-BuddySecret([byte[]]$Bytes) {
    Add-Type -AssemblyName System.Security
    $plain = [Security.Cryptography.ProtectedData]::Unprotect($Bytes, $null, [Security.Cryptography.DataProtectionScope]::CurrentUser)
    return [Text.Encoding]::UTF8.GetString($plain)
}

function Read-BuddySecret([string]$Path) {
    if (-not [IO.File]::Exists($Path)) { return '' }
    $bytes = [IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -eq 0) { return '' }
    return Unprotect-BuddySecret $bytes
}

function Write-BuddySecret([string]$Path, [string]$Value) {
    if (-not $Value) {
        if ([IO.File]::Exists($Path)) { [IO.File]::Delete($Path) }
        return
    }
    $bytes = Protect-BuddySecret $Value
    $temp = "$Path.tmp"
    [IO.File]::WriteAllBytes($temp, $bytes)
    if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temp, $Path, [NullString]::Value) }
    else { [IO.File]::Move($temp, $Path) }
}

function Import-BuddySecretsEnv([string]$ConfigDir) {
    Remove-Item Env:BUDDY_API_KEY -ErrorAction SilentlyContinue
    Remove-Item Env:BUDDY_KEENABLE_KEY -ErrorAction SilentlyContinue
    if (-not (Test-BuddyDpapi)) { return }
    $env:BUDDY_API_KEY = Read-BuddySecret ([IO.Path]::Combine($ConfigDir, 'key.dpapi'))
    $env:BUDDY_KEENABLE_KEY = Read-BuddySecret ([IO.Path]::Combine($ConfigDir, 'keenable-key.dpapi'))
}
