. (Join-Path $PSScriptRoot 'logging.ps1')

function Test-BuddyDpapi {
    return -not ($IsLinux -or $IsMacOS -or $env:BUDDY_TEST_LINUX -eq '1' -or $env:BUDDY_TEST_MACOS -eq '1')
}

function Initialize-BuddyCredentialType {
    if ('BuddyCred' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;

public static class BuddyCred
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct CREDENTIAL
    {
        public int Flags;
        public int Type;
        public string TargetName;
        public string Comment;
        public System.Runtime.InteropServices.ComTypes.FILETIME LastWritten;
        public int CredentialBlobSize;
        public IntPtr CredentialBlob;
        public int Persist;
        public int AttributeCount;
        public IntPtr Attributes;
        public string TargetAlias;
        public string UserName;
    }

    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CredWrite(ref CREDENTIAL credential, int flags);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CredRead(string target, int type, int flags, out IntPtr credential);
    [DllImport("advapi32.dll", EntryPoint = "CredFree")]
    static extern void CredFree(IntPtr credential);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CredDelete(string target, int type, int flags);

    public static void Write(string target, string secret)
    {
        byte[] bytes = Encoding.Unicode.GetBytes(secret);
        IntPtr blob = Marshal.AllocHGlobal(bytes.Length);
        try
        {
            Marshal.Copy(bytes, 0, blob, bytes.Length);
            var c = new CREDENTIAL();
            c.Type = 1;
            c.TargetName = target;
            c.Comment = "buddy";
            c.CredentialBlob = blob;
            c.CredentialBlobSize = bytes.Length;
            c.Persist = 2;
            c.UserName = Environment.UserName;
            if (!CredWrite(ref c, 0)) throw new Win32Exception(Marshal.GetLastWin32Error());
        }
        finally { Marshal.FreeHGlobal(blob); }
    }

    public static string Read(string target)
    {
        IntPtr p;
        if (!CredRead(target, 1, 0, out p))
        {
            int err = Marshal.GetLastWin32Error();
            if (err == 1168) return null;
            throw new Win32Exception(err);
        }
        try
        {
            CREDENTIAL c = (CREDENTIAL)Marshal.PtrToStructure(p, typeof(CREDENTIAL));
            byte[] bytes = new byte[c.CredentialBlobSize];
            Marshal.Copy(c.CredentialBlob, bytes, 0, c.CredentialBlobSize);
            return Encoding.Unicode.GetString(bytes);
        }
        finally { CredFree(p); }
    }

    public static void Delete(string target)
    {
        if (!CredDelete(target, 1, 0))
        {
            int err = Marshal.GetLastWin32Error();
            if (err != 1168) throw new Win32Exception(err);
        }
    }
}
'@
}

function Get-BuddyCredentialTarget([string]$ConfigDir, [string]$Kind) {
    # ConfigDir is <root>/home/config/opencode; key credentials are scoped to the install root.
    $homeDir = [IO.Path]::GetDirectoryName([IO.Path]::GetDirectoryName($ConfigDir))
    $rootDir = [IO.Path]::GetDirectoryName($homeDir)
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $hashBytes = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($rootDir.ToLowerInvariant()))
    } finally { $sha.Dispose() }
    $hash = ([BitConverter]::ToString($hashBytes).Replace('-', '').Substring(0, 16)).ToLowerInvariant()
    return "buddy:$hash`:$Kind"
}

function Read-BuddyCredential([string]$ConfigDir, [string]$Kind) {
    if (-not (Test-BuddyDpapi)) { return '' }
    Initialize-BuddyCredentialType
    $target = Get-BuddyCredentialTarget $ConfigDir $Kind
    try {
        $value = [BuddyCred]::Read($target)
        if ($null -eq $value) { return '' }
        return $value
    } catch {
        Write-BuddyCatch -Context 'reading a Windows Credential Manager key' -ErrorRecord $_
        return ''
    }
}

function Set-BuddyCredential([string]$ConfigDir, [string]$Kind, [string]$Value) {
    if (-not (Test-BuddyDpapi)) { return }
    Initialize-BuddyCredentialType
    $target = Get-BuddyCredentialTarget $ConfigDir $Kind
    if ([string]::IsNullOrEmpty($Value)) { [BuddyCred]::Delete($target); return }
    [BuddyCred]::Write($target, $Value)
}

function Remove-BuddyCredential([string]$ConfigDir, [string]$Kind) {
    Set-BuddyCredential $ConfigDir $Kind ''
}

function Remove-BuddyCredentials([string]$Root) {
    if (-not (Test-BuddyDpapi)) { return }
    $configDir = [IO.Path]::Combine($Root, 'home', 'config', 'opencode')
    Remove-BuddyCredential $configDir 'provider'
    Remove-BuddyCredential $configDir 'keenable'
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

function Read-BuddyLegacyDpapi([string]$Path) {
    if (-not (Test-BuddyDpapi)) { return '' }
    if (-not [IO.File]::Exists($Path)) { return '' }
    try {
        $bytes = [IO.File]::ReadAllBytes($Path)
        if ($bytes.Length -eq 0) { return '' }
        return Unprotect-BuddySecret $bytes
    } catch {
        Write-BuddyCatch -Context "reading legacy key file $Path" -ErrorRecord $_
        return ''
    }
}

function Read-BuddyStoredKey([string]$ConfigDir, [string]$Kind) {
    if (-not (Test-BuddyDpapi)) { return '' }
    $value = Read-BuddyCredential $ConfigDir $Kind
    if ($value) { return $value }
    # Migrate older installs from the DPAPI file or plaintext file on first use.
    $legacyDpapi = if ($Kind -eq 'provider') { 'key.dpapi' } else { 'keenable-key.dpapi' }
    $legacyPlain = if ($Kind -eq 'provider') { 'key.txt' } else { 'keenable-key.txt' }
    $dpapiPath = [IO.Path]::Combine($ConfigDir, $legacyDpapi)
    $plainPath = [IO.Path]::Combine($ConfigDir, $legacyPlain)
    if ([IO.File]::Exists($dpapiPath)) {
        $value = Read-BuddyLegacyDpapi $dpapiPath
        if ($value) {
            Set-BuddyCredential $ConfigDir $Kind $value
            try { [IO.File]::Delete($dpapiPath) } catch { Write-BuddyCatch -Context "deleting migrated key file $dpapiPath" -ErrorRecord $_ }
            return $value
        }
    }
    if ([IO.File]::Exists($plainPath)) {
        $value = ([IO.File]::ReadAllText($plainPath)).TrimEnd("`r", "`n")
        if ($value) {
            Set-BuddyCredential $ConfigDir $Kind $value
            try { [IO.File]::Delete($plainPath) } catch { Write-BuddyCatch -Context "deleting migrated key file $plainPath" -ErrorRecord $_ }
            return $value
        }
    }
    return ''
}

function Import-BuddySecretsEnv([string]$ConfigDir) {
    Remove-Item Env:BUDDY_API_KEY -ErrorAction SilentlyContinue
    Remove-Item Env:BUDDY_KEENABLE_KEY -ErrorAction SilentlyContinue
    if (-not (Test-BuddyDpapi)) { return }
    $env:BUDDY_API_KEY = Read-BuddyStoredKey $ConfigDir 'provider'
    $env:BUDDY_KEENABLE_KEY = Read-BuddyStoredKey $ConfigDir 'keenable'
}
