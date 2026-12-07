[CmdletBinding(DefaultParameterSetName = 'On')]
param(
    [Parameter(Mandatory, ParameterSetName = 'On')][switch]$On,
    [Parameter(Mandatory, ParameterSetName = 'NewKey')][switch]$NewKey,
    [Parameter(Mandatory, ParameterSetName = 'Off')][switch]$Off,
    [Parameter(Mandatory)][string]$Owner,
    [Parameter(Mandatory, ParameterSetName = 'On')]
    [Parameter(Mandatory, ParameterSetName = 'NewKey')][string]$PublicKeyFile,
    [Parameter(Mandatory, ParameterSetName = 'On')]
    [Parameter(Mandatory, ParameterSetName = 'NewKey')][string]$ResultFile,
    [string]$MessageFile
)

$ErrorActionPreference = 'Stop'
function Write-PhoneMessage([string]$Message) {
    Write-Host $Message
    if ($MessageFile) {
        # A logging error must not interrupt phone cleanup or change the exit code.
        Add-Content -LiteralPath $MessageFile -Value $Message -Encoding UTF8 -ErrorAction Continue
    }
}

$principal = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-PhoneMessage 'phone.ps1 needs administrator rights'
    exit 2
}
. (Join-Path $PSScriptRoot 'phone-lib.ps1')
$Owner = [IO.Path]::GetFullPath($Owner).TrimEnd('\')
$homeDir = Join-Path $Owner 'home'
$marker = Join-Path $homeDir 'phone.json'
$data = [Environment]::GetFolderPath('CommonApplicationData')
$folder = Join-Path $data 'buddy-phone'
$commandFile = Join-Path $folder 'buddy-phone.cmd'
# home is shared and writable. Keep the privileged restore values and account
# SID in the protected command directory as well, including during rollback.
$journal = Join-Path $folder 'restore.json'
$configFile = Join-Path $data 'ssh\sshd_config'
$keyFile = Join-Path $data 'ssh\buddy_phone_authorized_keys'
$ruleName = 'buddy-phone-ssh'
$windowsRule = 'OpenSSH-Server-In-TCP'
$regExe = Join-Path ([Environment]::SystemDirectory) 'reg.exe'
$specialAccounts = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon\SpecialAccounts'
$userList = Join-Path $specialAccounts 'UserList'
$admins = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
$system = [Security.Principal.SecurityIdentifier]::new('S-1-5-18')
$users = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-545')
$utf8 = [Text.UTF8Encoding]::new($false, $true)

function New-PhoneSecurity([switch]$Directory, [switch]$RecordFile) {
    if ($Directory) {
        $acl = [Security.AccessControl.DirectorySecurity]::new()
        $inherit = 'ContainerInherit, ObjectInherit'
    } else {
        $acl = [Security.AccessControl.FileSecurity]::new()
        $inherit = 'None'
    }
    $acl.SetOwner($admins)
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($sid in $system, $admins) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid, 'FullControl', $inherit, 'None', 'Allow'))
    }
    if ($Directory) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($users, 'ReadAndExecute', $inherit, 'None', 'Allow'))
    } elseif ($RecordFile) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($users, 'Read', 'Allow'))
    }
    return $acl
}

function Assert-PlainPath([string]$Path) {
    for ($item = [IO.DirectoryInfo]::new($Path); $item; $item = $item.Parent) {
        if ((Test-Path -LiteralPath $item.FullName) -and ([IO.File]::GetAttributes($item.FullName) -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Phone setup cannot use a redirected path: $($item.FullName)"
        }
    }
}

function Write-PhoneResult {
    # Replace the directory entry, never write through an existing link.
    $parent = [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($ResultFile))
    Assert-PlainPath $parent
    Assert-PlainPath $ResultFile
    $temp = Join-Path $parent ([guid]::NewGuid().ToString('N') + '.tmp')
    $stream = [IO.File]::Open($temp, 'CreateNew', 'Write', 'None')
    try {
        try {
            $bytes = $utf8.GetBytes($result)
            $stream.Write($bytes, 0, $bytes.Length)
        } finally { $stream.Dispose() }
        if ([IO.File]::Exists($ResultFile)) { [IO.File]::Replace($temp, $ResultFile, [NullString]::Value) }
        else { [IO.File]::Move($temp, $ResultFile) }
    } finally { [IO.File]::Delete($temp) }
}

function Write-ProtectedPhoneJournal([string]$Json) {
    $temp = Join-Path $folder 'restore.tmp'
    [IO.File]::WriteAllText($temp, $Json, $utf8)
    if ([IO.File]::Exists($journal)) { [IO.File]::Replace($temp, $journal, [NullString]::Value) }
    else { [IO.File]::Move($temp, $journal) }
}

function Save-PhoneJournal {
    $json = ConvertTo-Json $record
    Write-ProtectedPhoneJournal $json
    $bytes = $utf8.GetBytes($json)
    $markerStream.Position = 0
    $markerStream.Write($bytes, 0, $bytes.Length)
    $markerStream.SetLength($bytes.Length)
    $markerStream.Flush($true)
}

function Assert-PhoneSecurity($Actual, $Expected) {
    $rules = $Actual.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])
    $expectedRules = $Expected.GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier])
    if (-not $Actual.AreAccessRulesProtected -or $Actual.GetOwner([Security.Principal.SecurityIdentifier]) -ne $admins -or
        $rules.Count -ne $expectedRules.Count -or (Compare-Object @($expectedRules) @($rules) -Property IdentityReference, FileSystemRights, AccessControlType, InheritanceFlags, PropagationFlags, IsInherited)) {
        throw 'Phone setup found unexpected permissions on its saved state.'
    }
}

function Read-PhoneJournal {
    if ([IO.Directory]::Exists($folder)) {
        Assert-PhoneSecurity ([IO.Directory]::GetAccessControl($folder)) (New-PhoneSecurity -Directory)
    }
    if ([IO.File]::Exists($journal)) {
        Assert-PlainPath $journal
        $saved = ConvertFrom-Json ([IO.File]::ReadAllText($journal))
    } elseif ([IO.File]::Exists($marker)) {
        # If the command folder was already removed, verify and read the
        # home record through the same handle. Its parent is user-writable.
        Assert-PlainPath $marker
        $stream = [IO.File]::Open($marker, 'Open', 'Read', 'Read')
        try {
            Assert-PhoneSecurity ($stream.GetAccessControl()) (New-PhoneSecurity -RecordFile)
            $reader = [IO.StreamReader]::new($stream)
            try { $saved = ConvertFrom-Json ($reader.ReadToEnd()) } finally { $reader.Dispose() }
        } finally { $stream.Dispose() }
    } elseif ([IO.Directory]::Exists($folder)) { throw 'The phone command folder is already in use.' }
    else { return }
    if ($saved.owner -ine $Owner) { throw 'Phone access belongs to another buddy installation.' }
    return $saved
}

function Set-PhoneKey([string]$Line) {
    # Create the replacement with its final DACL before it has any contents.
    $path = Join-Path ([IO.Path]::GetDirectoryName($keyFile)) ([guid]::NewGuid().ToString('N') + '.tmp')
    $stream = [IO.FileStream]::new($path, [IO.FileMode]::CreateNew, [Security.AccessControl.FileSystemRights]::Write,
        [IO.FileShare]::None, 4096, [IO.FileOptions]::None, (New-PhoneSecurity))
    try {
        try {
            $bytes = $utf8.GetBytes($Line + "`r`n")
            $stream.Write($bytes, 0, $bytes.Length)
        } finally { $stream.Dispose() }
        if ([IO.File]::Exists($keyFile)) { [IO.File]::Replace($path, $keyFile, [NullString]::Value) }
        else { [IO.File]::Move($path, $keyFile) }
    } finally { [IO.File]::Delete($path) }
}

function Get-PhoneConfig {
    if ([IO.File]::Exists($configFile)) {
        # Decode raw bytes so that a BOM, mixed newlines and a missing final
        # newline all survive appending and removing the marked block.
        return $utf8.GetString([IO.File]::ReadAllBytes($configFile))
    }
    return ''
}

function Set-PhoneConfig([string]$Text) {
    $path = Join-Path ([IO.Path]::GetDirectoryName($configFile)) ([guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::WriteAllBytes($path, $utf8.GetBytes($Text))
        [IO.File]::Replace($path, $configFile, [NullString]::Value)
    } finally { [IO.File]::Delete($path) }
}

function New-PhoneUser {
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789!@'
    $secret = [Security.SecureString]::new()
    $bytes = [byte[]]::new(32)
    try {
        # Guarantee the local password complexity classes without emitting a
        # plaintext password string. Each of the 32 characters is random.
        $rng.GetBytes($bytes)
        $classes = @('ABCDEFGHIJKLMNOP', 'abcdefghijklmnop', '23456789', '!@#$%&*+')
        for ($i = 0; $i -lt $bytes.Length; $i++) {
            $chars = if ($i -lt $classes.Count) { $classes[$i] } else { $alphabet }
            $secret.AppendChar($chars[$bytes[$i] % $chars.Length])
        }
        $secret.MakeReadOnly()
        New-LocalUser -Name buddyphone -Password $secret -PasswordNeverExpires -UserMayNotChangePassword -Description 'buddy phone access'
    } finally {
        [array]::Clear($bytes, 0, $bytes.Length)
        $secret.Dispose()
        $rng.Dispose()
    }
}

function Set-PhoneOwnerAcl($Sid, $Entry, [switch]$Remove) {
    if (-not [IO.Directory]::Exists($Entry.Path)) { return }
    Assert-PlainPath $Entry.Path
    $acl = [IO.Directory]::GetAccessControl($Entry.Path)
    if ($Remove) { $acl.PurgeAccessRules($Sid) }
    else {
        $grant = [Security.AccessControl.FileSystemAccessRule]::new($Sid, $Entry.Rights, $Entry.Inheritance, 'None', 'Allow')
        $acl.AddAccessRule($grant)
    }
    [IO.Directory]::SetAccessControl($Entry.Path, $acl)
}

function Test-BroaderPhoneRule {
    $sshdPath = Join-Path $env:SystemRoot 'System32\OpenSSH\sshd.exe'
    $rules = Get-NetFirewallRule -PolicyStore ActiveStore -Direction Inbound -Action Allow -Enabled True
    foreach ($rule in $rules) {
        if ($rule.Name -eq $ruleName) { continue }
        $ports = $rule | Get-NetFirewallPortFilter
        $addresses = $rule | Get-NetFirewallAddressFilter
        $application = $rule | Get-NetFirewallApplicationFilter
        $service = $rule | Get-NetFirewallServiceFilter
        if (Test-PhoneBroaderRule -Protocol $ports.Protocol -LocalPorts $ports.LocalPort -RemoteAddresses $addresses.RemoteAddress `
                -Program $application.Program -Service $service.Service -SshdPath $sshdPath) { return $true }
    }
    return $false
}

function Invoke-PhoneRestoreStep([scriptblock]$Step) {
    try { & $Step } catch { $failures.Add($_.Exception.Message) }
}

function Stop-PhoneSessionParent($ParentId, [datetime]$ChildStart, $Stopping) {
    $parent = Get-Process -Id $ParentId -ErrorAction SilentlyContinue
    if (-not $parent) { return }
    try {
        # A recycled parent PID can now name a different SSH session.
        $null = $parent.Handle
        if ($parent.HasExited -or $parent.StartTime -gt $ChildStart -or $parent.ProcessName -ne 'sshd') { return }
        $service = Get-CimInstance Win32_Service -Filter "Name='sshd'"
        if ($parent.Id -eq $service.ProcessId) { return }
        $parent.Kill()
        $Stopping.Add($parent)
        $parent = $null
    } catch {
        if (-not $parent.HasExited) { throw }
    } finally {
        if ($parent) { $parent.Dispose() }
    }
}

function Stop-PhoneProcesses([string]$Sid) {
    $clock = $null
    do {
        $stopping = [Collections.Generic.List[Diagnostics.Process]]::new()
        try {
            $instances = Get-CimInstance Win32_Process
            # Keep candidate sshd PIDs with the start time of a confirmed phone child.
            $sshdParents = @{}
            foreach ($instance in $instances) {
                if ($instance.Name -eq 'sshd.exe') { $sshdParents[$instance.ProcessId] = $null }
            }
            foreach ($instance in $instances) {
                $process = $null
                try {
                    $ownerInfo = Invoke-CimMethod -InputObject $instance -MethodName GetOwnerSid
                    if ($ownerInfo.Sid -ne $Sid) {
                        $sshdParents.Remove($instance.ParentProcessId)
                        continue
                    }
                    $process = Get-Process -Id $instance.ProcessId -ErrorAction SilentlyContinue
                    if (-not $process) { continue }
                    # Pin the child before confirming its current parent and owner.
                    $null = $process.Handle
                    $current = Get-CimInstance Win32_Process -Filter "ProcessId=$($process.Id)"
                    if (-not $current) { continue }
                    $ownerInfo = Invoke-CimMethod -InputObject $current -MethodName GetOwnerSid
                    if ($ownerInfo.ReturnValue -ne 0 -and -not $process.HasExited) { throw 'Could not confirm the owner of a phone process.' }
                    if ($ownerInfo.Sid -ne $Sid) { continue }
                    if (-not $process.HasExited) {
                        if ($sshdParents.ContainsKey($current.ParentProcessId)) {
                            $sshdParents[$current.ParentProcessId] = $process.StartTime
                        }
                        $process.Kill()
                    }
                    $stopping.Add($process)
                    $process = $null
                } catch [Microsoft.Management.Infrastructure.CimException] {
                    # Protected system processes and processes that just exited have no readable SID.
                    if ($_.Exception.NativeErrorCode -eq 'NotFound' -or $_.Exception.StatusCode -eq 6) { continue }
                    if (-not $process -and ($_.Exception.NativeErrorCode -eq 'AccessDenied' -or $_.Exception.StatusCode -eq 2)) { continue }
                    $failures.Add($_.Exception.Message)
                } catch {
                    if (Get-Process -Id $instance.ProcessId -ErrorAction SilentlyContinue) { $failures.Add($_.Exception.Message) }
                } finally {
                    if ($process) { $process.Dispose() }
                }
            }
            foreach ($entry in $sshdParents.GetEnumerator()) {
                if ($entry.Value) { Invoke-PhoneRestoreStep { Stop-PhoneSessionParent $entry.Key $entry.Value $stopping } }
            }
            if (-not $stopping.Count) { return }
            if (-not $clock) { $clock = [Diagnostics.Stopwatch]::StartNew() }
            foreach ($process in $stopping) {
                $remaining = [Math]::Max(0, 15000 - [int]$clock.ElapsedMilliseconds)
                if (-not $process.WaitForExit($remaining)) { throw 'Timed out waiting for phone processes to exit.' }
            }
            # A process may have started a child after the CIM snapshot.
        } finally {
            foreach ($process in $stopping) { $process.Dispose() }
        }
    } while ($clock.ElapsedMilliseconds -lt 15000)
    throw 'Timed out waiting for phone processes to exit.'
}

function Restore-PhoneService($Plan, [bool]$ReloadConfig) {
    $service = Get-Service | Where-Object Name -EQ sshd
    if (-not $service) { return }
    Invoke-PhoneRestoreStep {
        if ($plan.Status -eq 'Stopped') {
            if ($service.Status -ne 'Stopped') { Stop-Service sshd }
        } else {
            if ($service.StartType -eq 'Disabled') { Set-Service sshd -StartupType Manual }
            if ($service.Status -eq 'Stopped') { Start-Service sshd }
            elseif ($ReloadConfig) { Restart-Service sshd }
            elseif ($service.Status -eq 'Paused' -and $plan.Status -eq 'Running') { Resume-Service sshd }
            if ($plan.Status -eq 'Paused' -and (Get-Service sshd).Status -ne 'Paused') { Suspend-Service sshd }
        }
    }
    Invoke-PhoneRestoreStep {
        if ((Get-Service sshd).StartType -ne $Plan.StartType) { Set-Service sshd -StartupType $Plan.StartType }
    }
    if ($record.delayedAutoStart) {
        Invoke-PhoneRestoreStep {
            & sc.exe config sshd 'start=' 'delayed-auto' | Out-Null
            if ($LASTEXITCODE) { throw 'Could not restore delayed automatic start for sshd.' }
        }
    }
}

function Wait-PhoneProfile($Sid, [int]$TimeoutMs) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        $profile = Get-CimInstance Win32_UserProfile -Filter "SID='$Sid'"
        $remaining = $TimeoutMs - [int]$clock.ElapsedMilliseconds
        if (-not $profile -or -not $profile.Loaded -or $remaining -le 0) { return $profile }
        Start-Sleep -Milliseconds ([Math]::Min(250, $remaining))
    }
}

function Dismount-PhoneHives($Sid) {
    # Either hive may already be gone or still in use. Recheck the profile after both attempts.
    $ErrorActionPreference = 'Continue'
    foreach ($hive in "HKU\${Sid}_Classes", "HKU\$Sid") {
        & $regExe unload $hive 2>$null | Out-Null
    }
}

function Register-PhoneCleanup([Security.Principal.SecurityIdentifier]$Sid) {
    $taskName = 'buddy phone cleanup'
    $command = "try { Get-CimInstance Win32_UserProfile -Filter 'SID=''$Sid''' -ErrorAction Stop | Remove-CimInstance -ErrorAction Stop }"
    $command += " finally { Unregister-ScheduledTask -TaskName '$taskName' -Confirm:`$false }"
    $action = New-ScheduledTaskAction -Execute (Join-Path $PSHOME 'powershell.exe') -Argument "-NoProfile -Command `"$command`""
    $trigger = New-ScheduledTaskTrigger -AtStartup
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    $null = Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -User SYSTEM -RunLevel Highest -Force
}

function Restore-PhoneAccess {
    $plan = Get-PhoneRestorePlan $record
    $account = Get-LocalUser | Where-Object Name -EQ buddyphone
    if ($account -and $account.SID.Value -ne $record.sid) { throw 'The buddyphone account has changed ownership.' }
    $failures = [Collections.Generic.List[string]]::new()
    Invoke-PhoneRestoreStep {
        Get-NetFirewallRule | Where-Object Name -EQ $ruleName | Remove-NetFirewallRule
    }
    Invoke-PhoneRestoreStep { if ([IO.File]::Exists($keyFile)) { [IO.File]::Delete($keyFile) } }
    $reloadConfig = Invoke-PhoneRestoreStep {
        $config = Get-PhoneConfig
        $clean = Remove-PhoneBlock $config
        # A previous -Off can have removed the block but failed to reload sshd.
        if ($config -ceq $clean) { return [bool]$Off }
        Set-PhoneConfig $clean
        return $true
    }
    Invoke-PhoneRestoreStep { Restore-PhoneService $plan ([bool]$reloadConfig) }
    if ($record.sid) {
        $sid = [Security.Principal.SecurityIdentifier]::new($record.sid)
        Invoke-PhoneRestoreStep { Stop-PhoneProcesses $sid }
        $profileDeferred = Invoke-PhoneRestoreStep {
            $profile = Wait-PhoneProfile $sid 15000
            if ($profile.Loaded) {
                if (-not $Off) { throw 'Timed out waiting for the phone profile to unload.' }
                Dismount-PhoneHives $sid
                $profile = Wait-PhoneProfile $sid 5000
            }
            if ($profile.Loaded) {
                Register-PhoneCleanup $sid
                return $true
            }
            if ($profile) { $profile | Remove-CimInstance }
        }
        if ($account) { Invoke-PhoneRestoreStep { Remove-LocalUser -SID $account.SID } }
        foreach ($entry in (Get-PhoneAclPlan $Owner)) {
            Invoke-PhoneRestoreStep { Set-PhoneOwnerAcl $sid $entry -Remove }
        }
    }
    Invoke-PhoneRestoreStep {
        if (Test-Path -LiteralPath $userList) {
            $values = Get-Item -LiteralPath $userList
            if ($values.GetValueNames() -contains 'buddyphone') { Remove-ItemProperty -LiteralPath $userList -Name buddyphone }
        }
    }
    foreach ($path in $userList, $specialAccounts) {
        Invoke-PhoneRestoreStep {
            if ($path -in $record.createdRegistryKeys -and (Test-Path -LiteralPath $path)) {
                $item = Get-Item -LiteralPath $path
                if (-not $item.SubKeyCount -and -not $item.ValueCount) { Remove-Item -LiteralPath $path }
            }
        }
    }
    if ($plan.EnableOpenSshRule) {
        Invoke-PhoneRestoreStep { Get-NetFirewallRule | Where-Object Name -EQ $windowsRule | Enable-NetFirewallRule }
    }
    if ($plan.InterfaceAlias) {
        Invoke-PhoneRestoreStep {
            Get-NetConnectionProfile | Where-Object { $_.InterfaceAlias -eq $plan.InterfaceAlias -and
                ($_.IPv4Connectivity -ne 'Disconnected' -or $_.IPv6Connectivity -ne 'Disconnected') -and $_.NetworkCategory -ne 'Public' } |
                Set-NetConnectionProfile -NetworkCategory Public
        }
    }
    $work = Join-Path $Owner 'work'
    Invoke-PhoneRestoreStep {
        if ($record.createdWork -and [IO.Directory]::Exists($work) -and -not [IO.Directory]::GetFileSystemEntries($work).Length) {
            [IO.Directory]::Delete($work)
        }
    }
    if ([IO.Directory]::Exists($folder)) {
        Invoke-PhoneRestoreStep { [IO.File]::Delete($commandFile) }
        Invoke-PhoneRestoreStep { [IO.File]::Delete((Join-Path $folder 'restore.tmp')) }
    }
    if (-not $failures.Count) {
        Invoke-PhoneRestoreStep {
            if ([IO.Directory]::Exists($folder)) {
                [IO.File]::Delete($journal)
                [IO.Directory]::Delete($folder)
            }
            if ([IO.Directory]::Exists($homeDir)) { [IO.File]::Delete($marker) }
        }
        # A locked directory or home marker can outlive the protected record.
        if ($failures.Count -and -not [IO.File]::Exists($journal)) {
            Invoke-PhoneRestoreStep {
                Assert-PlainPath $folder
                $null = [IO.Directory]::CreateDirectory($folder, (New-PhoneSecurity -Directory))
                Assert-PhoneSecurity ([IO.Directory]::GetAccessControl($folder)) (New-PhoneSecurity -Directory)
                Write-ProtectedPhoneJournal (ConvertTo-Json $record)
            }
        }
    }
    if ($failures.Count) {
        $first = $failures[0].TrimEnd().TrimEnd('.')
        throw "Phone access is only partly off: $first. Run turn-off again."
    }
    if ($profileDeferred) {
        Write-PhoneMessage "Phone access is off. Windows will remove the phone account's leftover folder the next time this PC restarts."
    }
}

$mutex = [Threading.Mutex]::new($false, 'Global\buddy-phone-setup')
$locked = $false
$rollback = $false
$markerStream = $null
try {
    try { $locked = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $locked = $true }
    if (-not $locked) { throw 'Phone setup is already running.' }
    if (-not $Off) {
        $route = Get-PhoneNetwork
        if (-not $route) {
            Write-PhoneMessage "This PC isn't connected to a network."
            exit 3
        }
    }
    Assert-PlainPath $homeDir
    Assert-PlainPath (Join-Path $Owner 'work')
    Assert-PlainPath $folder
    Assert-PlainPath $configFile
    Assert-PlainPath $keyFile
    $record = Read-PhoneJournal
    if ($Off) {
        if ($record) { Restore-PhoneAccess }
        exit 0
    }

    $network = Get-NetConnectionProfile -InterfaceIndex $route.InterfaceIndex
    $line = [IO.File]::ReadAllText($PublicKeyFile) -replace '\r?\n\z', ''
    $key = Test-PhonePublicKey $line
    if (-not $key) { throw 'The supplied file must contain one SSH public key.' }
    $result = ConvertTo-Json ([ordered]@{address = $route.Address; port = 22; user = 'buddyphone'})
    $usersGroup = Get-LocalGroup -SID $users
    $initialConfig = Get-PhoneConfig
    $template = Join-Path $env:SystemRoot 'System32\OpenSSH\sshd_config_default'
    if (-not [IO.File]::Exists($configFile) -and [IO.File]::Exists($template)) {
        $initialConfig = [IO.File]::ReadAllText($template)
    }
    if (Test-PhoneMatchConflict $initialConfig $usersGroup.Name) {
        Write-PhoneMessage "This PC's SSH settings already have rules that could apply to buddy's phone account; buddy didn't change anything."
        exit 4
    }
    if ($record -or $NewKey) {
        if (-not $record -or -not $record.complete -or -not [IO.File]::Exists($commandFile)) { throw 'Phone setup is incomplete. Turn it off before trying again.' }
        if ($On -and (Test-BroaderPhoneRule)) { Write-PhoneMessage "Note: this PC already allows SSH from other networks; buddy didn't change that." }
        # A repeated -On must retain the original restoration information.
        $previousKey = if ([IO.File]::Exists($keyFile)) { [IO.File]::ReadAllText($keyFile).TrimEnd([char[]]"`r`n") }
        Set-PhoneKey $key
        try { Write-PhoneResult } catch {
            if ($previousKey) { Set-PhoneKey $previousKey } else { [IO.File]::Delete($keyFile) }
            throw
        }
        exit 0
    }

    $existingUser = Get-LocalUser | Where-Object Name -EQ buddyphone
    if ($existingUser -or (Test-Path -LiteralPath $keyFile) -or (Test-Path -LiteralPath $marker) -or
        (Get-NetFirewallRule -Name $ruleName -ErrorAction SilentlyContinue) -or
        ((Test-Path -LiteralPath $userList) -and (Get-Item -LiteralPath $userList).GetValueNames() -contains 'buddyphone')) {
        throw 'A phone setup name is already in use on this PC.'
    }
    if (-not [IO.File]::Exists((Join-Path $Owner 'app\buddy.cmd')) -or -not [IO.Directory]::Exists($homeDir)) {
        throw 'Choose the folder containing your installed buddy.'
    }
    $batch = Get-PhoneCommandText $Owner
    $oem = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage,
        [Text.EncoderFallback]::ExceptionFallback, [Text.DecoderFallback]::ExceptionFallback)
    $batchBytes = $oem.GetBytes($batch)
    try { $capability = Get-WindowsCapability -Online -Name 'OpenSSH.Server*' }
    catch { throw (Format-PhoneWindowsError $_.Exception) }
    if ($capability.State -notin 'Installed', 'NotPresent') { throw 'Windows SSH Server is not ready to configure.' }
    $installSsh = $capability.State -eq 'NotPresent'
    $service = Get-Service -Name sshd -ErrorAction SilentlyContinue
    if ($installSsh -and $service) { throw 'An existing SSH service already uses the Windows service name.' }
    if (-not $installSsh -and -not $service) { throw 'The installed Windows SSH Server service could not be found.' }
    if ($service -and $service.Status -notin 'Stopped', 'Running', 'Paused') { throw 'Wait for the SSH service to finish changing state.' }
    $changedAlias = if ($network.NetworkCategory -eq 'Public') { $network.InterfaceAlias }
    $record = New-PhoneRecord $installSsh $service.StartType $service.Status $changedAlias
    $record.owner = $Owner
    $record.createdWork = -not [IO.Directory]::Exists((Join-Path $Owner 'work'))
    $record.createdRegistryKeys = @($specialAccounts, $userList | Where-Object { -not (Test-Path -LiteralPath $_) })
    $record.delayedAutoStart = $service -and $service.StartType -eq 'Automatic' -and
        (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\sshd').DelayedAutoStart -eq 1
    $record.complete = $false
    $null = [IO.Directory]::CreateDirectory($folder, (New-PhoneSecurity -Directory))
    Assert-PhoneSecurity ([IO.Directory]::GetAccessControl($folder)) (New-PhoneSecurity -Directory)
    try {
        $markerStream = [IO.FileStream]::new($marker, [IO.FileMode]::CreateNew, [Security.AccessControl.FileSystemRights]::Write,
            [IO.FileShare]::Read, 4096, [IO.FileOptions]::None, (New-PhoneSecurity -RecordFile))
    } catch {
        [IO.Directory]::Delete($folder)
        throw
    }
    $rollback = $true
    # Publish the restore record before system changes so an interrupted
    # activation can be turned off from the normal menu or uninstaller.
    Save-PhoneJournal
    if ($installSsh) {
        Write-PhoneMessage "Installing Windows' SSH server, this can take a few minutes..."
        try { $null = Add-WindowsCapability -Online -Name $capability.Name }
        catch { throw (Format-PhoneWindowsError $_.Exception) }
        Get-NetFirewallRule -Name $windowsRule -ErrorAction SilentlyContinue | Disable-NetFirewallRule
    }
    if (Test-BroaderPhoneRule) { Write-PhoneMessage "Note: this PC already allows SSH from other networks; buddy didn't change that." }
    $service = Get-Service sshd
    if ($installSsh) {
        $record.previousStartType = [string]$service.StartType
        $record.previousStatus = [string]$service.Status
        Save-PhoneJournal
    }
    if ($service.StartType -ne 'Automatic') { Set-Service sshd -StartupType Automatic }
    if (-not [IO.File]::Exists($configFile)) {
        # Windows generates its default configuration and host keys on first start.
        Start-Service sshd
    }
    $config = Get-PhoneConfig
    if (Test-PhoneMatchConflict $config $usersGroup.Name) { throw 'The generated SSH configuration conflicts with buddyphone.' }
    [IO.File]::WriteAllBytes($commandFile, $batchBytes)
    Set-PhoneKey $key
    Set-PhoneConfig (Add-PhoneBlock $config $commandFile)
    if ((Get-Service sshd).Status -eq 'Stopped') { Start-Service sshd } else { Restart-Service sshd }
    # The key-only Match is active before the account exists.
    $account = New-PhoneUser
    $record.sid = $account.SID.Value
    Save-PhoneJournal
    if (-not (Get-LocalGroupMember -SID $users | Where-Object { $_.SID -eq $account.SID })) {
        Add-LocalGroupMember -SID $users -Member $account
    }
    foreach ($path in $record.createdRegistryKeys) {
        if (-not (Test-Path -LiteralPath $path)) { $null = New-Item -Path $path }
    }
    $null = New-ItemProperty -LiteralPath $userList -Name buddyphone -PropertyType DWord -Value 0
    $null = [IO.Directory]::CreateDirectory((Join-Path $Owner 'work'))
    foreach ($entry in (Get-PhoneAclPlan $Owner)) { Set-PhoneOwnerAcl $account.SID $entry }
    $null = New-NetFirewallRule -Name $ruleName -DisplayName 'buddy phone access (home Wi-Fi)' -Direction Inbound -Action Allow -Protocol TCP -LocalPort 22 -Program (Join-Path $env:SystemRoot 'System32\OpenSSH\sshd.exe') -RemoteAddress LocalSubnet -Profile Private
    if ($changedAlias) { Set-NetConnectionProfile -InterfaceIndex $route.InterfaceIndex -NetworkCategory Private }
    $record.complete = $true
    Save-PhoneJournal
    Write-PhoneResult
    $rollback = $false
} catch {
    Write-PhoneMessage $_.Exception.Message
    if ($markerStream) { $markerStream.Dispose() }
    if ($rollback) {
        try { Restore-PhoneAccess } catch { Write-PhoneMessage "Phone cleanup needs another -Off: $($_.Exception.Message)" }
    }
    exit 1
} finally {
    if ($markerStream) { $markerStream.Dispose() }
    if ($locked) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
exit 0
