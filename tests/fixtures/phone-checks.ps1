# The ed25519 public point is from RFC 8032, section 7.1, test 1.
$phoneKey = 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINdamAGCsQq31Uv+08lkBzoO4XLz2qYjJa8CGmj3B1Ea'
$phoneIntro = 'Use buddy from your phone too? With the free Termius app you can talk to buddy from your phone on your home Wi-Fi. It works only while this PC is on and awake, and only on the same Wi-Fi. For any time, anywhere, buddy needs a machine that stays on. Windows will ask for permission once.'

# Load the actual administrative functions without running the elevated entry point.
function Get-PhoneAdminFunctions {
    $tree = (Get-Command (Join-Path $app 'phone.ps1')).ScriptBlock.Ast
    foreach ($definition in $tree.EndBlock.Statements) {
        if ($definition -is [Management.Automation.Language.FunctionDefinitionAst]) {
            [scriptblock]::Create($definition.Extent.Text)
        }
    }
}

function Check-PhoneFirewall {
    foreach ($definition in Get-PhoneAdminFunctions) { . $definition }
    $ruleName = 'buddy-phone-ssh'
    $path = Join-Path $env:SystemRoot 'System32\OpenSSH\sshd.exe'
    $game = 'C:\Games\game.exe'
    $program = $game
    $service = 'Any'
    function Get-NetFirewallRule { [pscustomobject]@{Name = 'fixture inbound allow'} }
    function Get-NetFirewallPortFilter { @{Protocol = 'TCP'; LocalPort = 'Any'} }
    function Get-NetFirewallAddressFilter { @{RemoteAddress = 'Any'} }
    function Get-NetFirewallApplicationFilter { @{Program = $program} }
    function Get-NetFirewallServiceFilter { @{Service = $service} }
    Assert (-not (Test-BroaderPhoneRule)) 'game firewall rule cannot open SSH'
    $program = '%SystemRoot%\System32\OpenSSH\SSHD.EXE'
    Assert (Test-BroaderPhoneRule) 'active rule for expanded sshd path'
    $service = 'Spooler'
    Assert (-not (Test-BroaderPhoneRule)) 'active rule for another service'

    foreach ($case in @(
        @('TCP', 'Any', 'Any', $game, 'Any', $false),
        @('TCP', '22', 'Any', 'Any', 'Any', $true),
        @('6', @('80', '20-22'), @('LocalSubnet', '10.0.0.3'), $program, 'SSHD', $true),
        @('TCP', '22', 'LocalSubnet', 'Any', 'Any', $false),
        @('TCP', '22', 'Any', 'Any', 'Spooler', $false),
        @('UDP', 'Any', 'Any', 'Any', 'Any', $false),
        @('TCP', @('20-21', '23-80'), 'Any', 'Any', 'Any', $false)
    )) {
        $actual = Test-PhoneBroaderRule -Protocol $case[0] -LocalPorts $case[1] -RemoteAddresses $case[2] -Program $case[3] -Service $case[4] -SshdPath $path
        Assert ($actual -is [bool] -and $actual -eq $case[5]) "firewall decision for $case"
    }
    Write-Output 'PASS phone firewall decisions use protocol, ports, addresses, application and service.'
}

function Check-PhoneWindowsErrors {
    foreach ($hex in '80072EE6', '80070002') {
        $exception = [Runtime.InteropServices.COMException]::new('fixture', [Convert]::ToInt32($hex, 16))
        $message = "Windows couldn't add its SSH server, which comes from Windows Update. Check this PC is online and that Windows Update isn't blocked by a work or school policy, then try again. (Windows error 0x$hex)"
        Assert ((Format-PhoneWindowsError $exception) -ceq $message) "Windows Update guidance with 0x$hex"
    }
    Write-Output 'PASS both Windows Update failures show the guidance and original eight-digit HRESULT.'
}

function Check-PhoneVanishedProcess {
    foreach ($definition in Get-PhoneAdminFunctions) { . $definition }
    $failures = [Collections.Generic.List[string]]::new()
    $errorData = [Microsoft.Management.Infrastructure.CimInstance]::new('CIM_Error')
    $errorData.CimInstanceProperties.Add([Microsoft.Management.Infrastructure.CimProperty]::Create('CIMStatusCode', [uint32]6, 'UInt32', 'None'))
    $statusError = [Microsoft.Management.Infrastructure.CimException]::new($errorData)
    $nativeError = [Microsoft.Management.Infrastructure.CimException]::new('Fixture process vanished.')
    # The CIM provider normally sets this read-only public property.
    $nativeError.GetType().GetProperty('NativeErrorCode').SetValue($nativeError, [Microsoft.Management.Infrastructure.NativeErrorCode]::NotFound, $null)
    function Get-CimInstance($ClassName) {
        Assert ($ClassName -eq 'Win32_Process') 'take the process snapshot'
        [pscustomobject]@{ProcessId = 123; ParentProcessId = 0; Name = 'cmd.exe'}
    }
    function Invoke-CimMethod($InputObject, $MethodName) {
        Assert ($InputObject.ProcessId -eq 123 -and $MethodName -eq 'GetOwnerSid') 'vanished during owner lookup'
        throw $vanished
    }
    try {
        foreach ($vanished in $nativeError, $statusError) {
            Stop-PhoneProcesses 'S-1-5-21-1-2-3-1001'
            Assert ($failures.Count -eq 0) "vanished process recorded $($failures.Count) failures"
        }
    } finally {
        $nativeError.Dispose()
        $statusError.Dispose()
        $errorData.Dispose()
    }
    Write-Output 'PASS a process that vanishes during GetOwnerSid adds no failure.'
}

function Check-PhoneSessionProcesses {
    foreach ($definition in Get-PhoneAdminFunctions) { . $definition }
    $phoneSid = 'S-1-5-21-1-2-3-1001'
    $otherSid = 'S-1-5-21-1-2-3-1002'
    $systemSid = 'S-1-5-18'
    $failures = [Collections.Generic.List[string]]::new()
    $table = @{}
    # Give disposable cmd processes the image name that Windows reports for sshd.
    $fakeSshd = Join-Path $temp 'sshd.exe'
    [IO.File]::Copy($env:ComSpec, $fakeSshd)
    function Start-FixtureProcess($ImagePath, $OwnerSid, $Parent) {
        $start = [Diagnostics.ProcessStartInfo]::new($ImagePath, '/d /q /k')
        $start.UseShellExecute = $false
        $start.CreateNoWindow = $true
        $start.RedirectStandardInput = $true
        $start.RedirectStandardOutput = $true
        $child = [Diagnostics.Process]::Start($start)
        $table[$child.Id] = [pscustomobject]@{
            ProcessId = $child.Id
            ParentProcessId = [int]$Parent.Id
            Name = [IO.Path]::GetFileName($ImagePath)
            Sid = $OwnerSid
            Process = $child
        }
        return $child
    }
    function Get-CimInstance($ClassName, $Filter) {
        if ($ClassName -eq 'Win32_Service') {
            Assert ($Filter -eq "Name='sshd'") 'look up the sshd service PID'
            return [pscustomobject]@{ProcessId = $listener.Id}
        }
        Assert ($ClassName -eq 'Win32_Process') 'only fixture processes are visible'
        foreach ($row in $table.Values) {
            if (-not $row.Process.HasExited -and (-not $Filter -or $Filter -eq "ProcessId=$($row.ProcessId)")) { $row }
        }
    }
    function Invoke-CimMethod($InputObject, $MethodName) {
        Assert ($MethodName -eq 'GetOwnerSid') 'look up the process owner SID'
        [pscustomobject]@{ReturnValue = 0; Sid = $InputObject.Sid}
    }
    try {
        $listener = Start-FixtureProcess $fakeSshd $systemSid
        # Existing sessions can outlive the listener that launched them during the config reload.
        $phoneParent = Start-FixtureProcess $fakeSshd $systemSid
        $otherParent = Start-FixtureProcess $fakeSshd $systemSid
        $phoneChild = Start-FixtureProcess $fakeSshd $phoneSid $phoneParent
        $otherChild = Start-FixtureProcess $fakeSshd $otherSid $otherParent
        # A phone-owned direct child also exercises the explicit listener exclusion.
        $directChild = Start-FixtureProcess $env:ComSpec $phoneSid $listener
        Stop-PhoneProcesses $phoneSid
        Assert (-not $failures.Count) "session cleanup returned $failures"
        Assert ($phoneChild.HasExited -and $directChild.HasExited -and $phoneParent.HasExited) 'stop phone children and their session sshd parent'
        Assert (-not $listener.HasExited -and -not $otherParent.HasExited -and -not $otherChild.HasExited) 'preserve listener and other SSH session'
    } finally {
        foreach ($row in $table.Values) {
            if (-not $row.Process.HasExited) { $row.Process.Kill(); $row.Process.WaitForExit() }
            $row.Process.Dispose()
        }
    }
    Write-Output 'PASS phone processes and their session sshd exit while the listener and the other SSH session keep running.'
}

function Check-PhoneRestore([switch]$LockProfile, [switch]$StayLoaded, [switch]$UnloadHives) {
    foreach ($definition in Get-PhoneAdminFunctions) { . $definition }
    $owner = Join-Path $temp 'restore fixture'
    $homeDir = Join-Path $owner 'home'
    $folder = Join-Path $owner 'buddy-phone'
    $journal = Join-Path $folder 'restore.json'
    $commandFile = Join-Path $folder 'buddy-phone.cmd'
    $marker = Join-Path $homeDir 'phone.json'
    $keyFile = Join-Path $owner 'authorized_keys'
    $configFile = Join-Path $owner 'sshd_config'
    $ruleName = 'buddy-phone-ssh'
    $specialAccounts = Join-Path $owner 'registry'
    $regExe = 'reg.exe'
    $userList = Join-Path $specialAccounts 'UserList'
    $record = New-PhoneRecord $false Manual Stopped ''
    $record.sid = 'S-1-5-21-1-2-3-1001'
    $record.createdWork = $true
    $record.complete = $true
    $state = @{Rule = $true; Profile = $true; ProfileReads = 0; ReadsAfterUnload = 0; Account = $true; Locked = [bool]$LockProfile; Task = 'previous task'}
    $unloads = [Collections.Generic.List[string]]::new()
    $profileClock = [Diagnostics.Stopwatch]::new()
    $afterUnload = [Diagnostics.Stopwatch]::new()
    $grants = [Collections.Generic.List[string]]::new()
    foreach ($entry in Get-PhoneAclPlan $owner) { $grants.Add($entry.Path) }
    $serviceState = [pscustomobject]@{Name = 'sshd'; Status = 'Running'; StartType = 'Automatic'}
    foreach ($dir in $homeDir, $folder, (Join-Path $owner 'work')) { $null = [IO.Directory]::CreateDirectory($dir) }
    foreach ($file in $keyFile, $commandFile, $journal, $marker) { [IO.File]::WriteAllText($file, 'fixture') }
    $original = "Port 22`n"
    [IO.File]::WriteAllText($configFile, (Add-PhoneBlock $original $commandFile), $utf8)

    # Run the production dispatch, error handling and exit statements with fixture paths and an unnamed mutex.
    $entry = Join-Path $owner 'phone-entry.ps1'
    $statements = (Get-Command (Join-Path $app 'phone.ps1')).ScriptBlock.Ast.EndBlock.Statements
    [IO.File]::WriteAllText($entry, ($statements[-2].Extent.Text + "`r`n" + $statements[-1].Extent.Text))
    function Invoke-FixturePhone([switch]$Off, [switch]$On) {
        $mutex = [Threading.Mutex]::new($false)
        $locked = $rollback = $false
        $markerStream = $null
        & $entry 6>&1
    }
    function Read-PhoneJournal { if ([IO.File]::Exists($journal)) { $record } }
    function Get-PhoneNetwork { @{Address = '192.0.2.17'; InterfaceIndex = 1} }
    function Get-NetConnectionProfile { @{NetworkCategory = 'Private'} }
    function Get-LocalGroup { @{Name = 'Users'} }
    function Set-PhoneKey($Line) { [IO.File]::WriteAllText($keyFile, $Line) }
    function reg.exe($Verb, $Hive) {
        Assert ($Verb -ceq 'unload' -and $profileClock.ElapsedMilliseconds -ge 15000) 'wait 15 seconds before unloading hives'
        $unloads.Add($Hive)
        if ($unloads.Count -eq 2) { $afterUnload.Start() }
        # Windows can refuse an unload. The next profile lookup decides what to do.
        $global:LASTEXITCODE = 1
    }
    function New-ScheduledTaskAction($Execute, $Argument) { @{Execute = $Execute; Argument = $Argument} }
    function New-ScheduledTaskTrigger([switch]$AtStartup) { return [bool]$AtStartup }
    function New-ScheduledTaskSettingsSet([switch]$AllowStartIfOnBatteries, [switch]$DontStopIfGoingOnBatteries) { @{} }
    function Register-ScheduledTask($TaskName, $Action, $Trigger, $User, $RunLevel, $Settings, [switch]$Force) {
        Assert ($TaskName -ceq 'buddy phone cleanup' -and $User -eq 'SYSTEM' -and $RunLevel -eq 'Highest' -and $Trigger) 'SYSTEM startup task with highest privileges'
        Assert ($Force -and $afterUnload.ElapsedMilliseconds -ge 5000) 'replace previous task after five more seconds of polling'
        $state.Task = $Action
    }
    function Unregister-ScheduledTask($TaskName, [switch]$Confirm) {
        Assert ($TaskName -ceq 'buddy phone cleanup' -and $PSBoundParameters.ContainsKey('Confirm') -and -not $Confirm) 'unregister only the cleanup task without prompting'
        Assert (-not $state.Profile) 'profile gone before unregistering the task'
        $state.Task = $null
    }

    function Get-NetFirewallRule { if ($state.Rule) { [pscustomobject]@{Name = $ruleName} } }
    function Remove-NetFirewallRule { process { if ($_.Name -eq $ruleName) { $state.Rule = $false } } }
    function Get-Service { $serviceState }
    function Stop-Service { $serviceState.Status = 'Stopped' }
    function Set-Service($Name, $StartupType) { $serviceState.StartType = $StartupType }
    function Get-LocalUser {
        if ($state.Account) { [pscustomobject]@{Name = 'buddyphone'; SID = [Security.Principal.SecurityIdentifier]::new($record.sid)} }
    }
    function Remove-LocalUser($SID) {
        Assert ($SID.Value -eq $record.sid) 'remove only the recorded account'
        $state.Account = $false
    }
    function Set-PhoneOwnerAcl($Sid, $Entry, [switch]$Remove) {
        Assert ($Remove -and $Sid.Value -eq $record.sid) 'remove only the recorded ACLs'
        if ($state.Locked -and $Entry.Path -eq $homeDir) { throw 'Fixture home ACL is busy.' }
        $null = $grants.Remove($Entry.Path)
    }
    function Get-CimInstance($ClassName, $Filter) {
        if ($ClassName -eq 'Win32_UserProfile') {
            Assert ($Filter -ceq "SID='$($record.sid)'") 'look up the recorded profile'
            Assert ($children[0].HasExited -and $children[1].HasExited) 'owned processes exited before profile lookup'
            if ($state.Profile) {
                $state.ProfileReads++
                if ($afterUnload.IsRunning) { $state.ReadsAfterUnload++ }
                $loaded = if ($state.AtStartup) { $false }
                    elseif ($StayLoaded) { $true }
                    elseif ($UnloadHives) { $state.ReadsAfterUnload -lt 2 }
                    else { -not $LockProfile -and $state.ProfileReads -le 2 }
                [pscustomobject]@{SID = $record.sid; Loaded = $loaded}
            }
        } elseif ($ClassName -eq 'Win32_Process') {
            Assert (-not $state.Rule -and -not [IO.File]::Exists($keyFile) -and (Get-PhoneConfig) -ceq $original -and
                $serviceState.Status -eq 'Stopped' -and $serviceState.StartType -eq 'Manual') 'close SSH before stopping processes'
            foreach ($child in $children) {
                if (-not $child.HasExited -and (-not $Filter -or $Filter -eq "ProcessId=$($child.Id)")) {
                    [pscustomobject]@{ProcessId = $child.Id; ParentProcessId = 0; Name = 'cmd.exe'}
                }
            }
        } else { throw "Unexpected CIM class $ClassName" }
    }
    function Invoke-CimMethod($InputObject, $MethodName) {
        Assert ($MethodName -eq 'GetOwnerSid') 'look up the process owner SID'
        $sid = if ($InputObject.ProcessId -eq $children[2].Id) { 'S-1-5-18' } else { $record.sid }
        [pscustomobject]@{ReturnValue = 0; Sid = $sid}
    }
    function Remove-CimInstance {
        process {
            Assert ($children[0].HasExited -and $children[1].HasExited) 'owned processes exited before profile removal'
            Assert ($_.SID -eq $record.sid -and -not $_.Loaded) 'wait until the recorded profile unloads before removal'
            if ($state.Locked) { throw 'Fixture profile is busy.' }
            $state.Profile = $false
        }
    }

    # Only the three disposable child processes are visible to the CIM fixture.
    $children = [Collections.Generic.List[Diagnostics.Process]]::new()
    try {
        $start = [Diagnostics.ProcessStartInfo]::new($env:ComSpec, '/d /q /k')
        $start.UseShellExecute = $false
        $start.CreateNoWindow = $true
        $start.RedirectStandardInput = $true
        $start.RedirectStandardOutput = $true
        foreach ($index in 1..3) { $children.Add([Diagnostics.Process]::Start($start)) }
        if (-not ($LockProfile -or $StayLoaded -or $UnloadHives)) {
            $PublicKeyFile = Join-Path $owner 'phone.pub'
            [IO.File]::WriteAllText($PublicKeyFile, $phoneKey)
            $ResultFile = Join-Path $owner 'result.json'
            $out = Invoke-FixturePhone -On
            Assert-Exit $LASTEXITCODE 0 $out 'turn on with an existing cleanup task'
            Assert ($state.Task -ceq 'previous task' -and [IO.File]::ReadAllText($keyFile) -ceq $phoneKey -and
                (ConvertFrom-Json ([IO.File]::ReadAllText($ResultFile))).user -ceq 'buddyphone') 'activation leaves the previous task in place'
        }
        if ($StayLoaded) {
            $MessageFile = Join-Path $owner 'phone messages.txt'
            [IO.File]::WriteAllText($MessageFile, "earlier line`r`n", $utf8)
        }
        $profileClock.Start()
        $out = Invoke-FixturePhone -Off
        if ($LockProfile) {
            Assert-Exit $LASTEXITCODE 1 $out 'turn off with a busy profile and ACL'
            Assert ("$out" -ceq 'Phone access is only partly off: Fixture profile is busy. Run turn-off again.') "partial cleanup message ($out)"
            Assert (-not $state.Account -and $grants.Count -eq 1 -and $grants.Contains($homeDir) -and
                -not [IO.Directory]::Exists((Join-Path $owner 'work')) -and -not [IO.File]::Exists($commandFile) -and
                [IO.File]::Exists($journal) -and [IO.File]::Exists($marker)) 'finish later steps and keep retry records'
            $state.Locked = $false
            $out = Invoke-FixturePhone -Off
        }
        Assert-Exit $LASTEXITCODE 0 $out 'turn off'
        if ($StayLoaded -or $UnloadHives) {
            Assert (($unloads -join ',') -ceq "HKU\$($record.sid)_Classes,HKU\$($record.sid)") 'try both recorded hives in order'
            Assert ($state.ReadsAfterUnload -ge 2) 'continue polling after the hive unloads'
        } else {
            Assert (-not $unloads.Count) 'skip hive unloads for a released profile'
        }
        if ($StayLoaded) {
            Assert ("$out" -ceq "Phone access is off. Windows will remove the phone account's leftover folder the next time this PC restarts.") 'explain deferred cleanup'
            Assert ([IO.File]::ReadAllText($MessageFile, $utf8) -ceq "earlier line`r`n$out`r`n") 'append the same restart note to the message file'
            Assert ($state.Profile -and -not [IO.File]::Exists($journal) -and -not [IO.File]::Exists($marker)) 'only the profile is deferred'
            $action = $state.Task
            Assert ([IO.Path]::GetFileName($action.Execute) -ieq 'powershell.exe' -and $action.Argument -match '^-NoProfile -Command "([^"]+)"$') 'PowerShell startup command'
            $cleanup = [scriptblock]::Create($Matches[1])
            $state.AtStartup = $true
            & $cleanup
            Assert (-not $state.Task -and -not $state.Profile) 'startup removes the exact SID and unregisters the task'
            $state.Task = $action
            & $cleanup
            Assert (-not $state.Task) 'missing profile still unregisters the task'
        } else {
            Assert ($null -eq $out -and $state.Task -ceq 'previous task') 'ordinary turn-off leaves the previous task in place'
        }
        if (-not ($LockProfile -or $StayLoaded -or $UnloadHives)) {
            Assert ($state.ProfileReads -eq 3) 'loaded twice then unloaded and removed in one run'
        }
        Assert ($children[0].HasExited -and $children[1].HasExited -and -not $children[2].HasExited) 'stop both phone processes and preserve the other owner'
        Assert (-not $state.Profile -and -not $state.Account -and -not $grants.Count -and
            -not [IO.Directory]::Exists((Join-Path $owner 'work')) -and -not [IO.Directory]::Exists($folder) -and
            -not [IO.File]::Exists($marker)) 'turn-off completes cleanup'
    } finally {
        foreach ($child in $children) {
            if (-not $child.HasExited) { $child.Kill(); $child.WaitForExit() }
            $child.Dispose()
        }
    }
}

function Check-PhoneLibrary {
    . (Join-Path $app 'phone-lib.ps1')
    Check-PhoneFirewall
    Check-PhoneWindowsErrors
    Check-PhoneVanishedProcess
    Check-PhoneSessionProcesses
    Check-PhoneRestore
    Check-PhoneRestore -LockProfile
    Check-PhoneRestore -StayLoaded
    Check-PhoneRestore -UnloadHives
    Write-Output 'PASS a held profile defers to a one-shot SYSTEM startup task for its SID and turn-off exits 0 with no journal.'
    Write-Output 'PASS profiles released during either wait are removed immediately, and existing cleanup tasks survive activation and ordinary turn-off.'
    Write-Output 'PASS phone turn-off closes SSH, waits for owned processes, finishes later steps after errors and succeeds on retry.'
    Assert ((Test-PhonePublicKey $phoneKey) -ceq $phoneKey) 'ed25519 key without comment'
    Assert ((Test-PhonePublicKey "  $phoneKey   my phone  ") -ceq "$phoneKey my phone") 'normalized key and comment'
    foreach ($bad in '', '-----BEGIN OPENSSH PRIVATE KEY-----', "$phoneKey`n$phoneKey", ($phoneKey.Replace('ssh-ed25519 ', 'ssh-rsa ')), 'ssh-ed25519 %%%', 'ssh-ed25519 /////w==') {
        Assert ($null -eq (Test-PhonePublicKey $bad)) 'invalid public key rejected'
    }

    $target = 'C:\ProgramData\buddy-phone\buddy-phone.cmd'
    $original = "Port 22`r`nMatch Group administrators`r`n    AuthorizedKeysFile __PROGRAMDATA__/ssh/administrators_authorized_keys"
    $lfConfig = $original.Replace("`r`n", "`n") + "`n`n"
    $block = @('', '# buddy phone access (begin)', 'Match User buddyphone',
        '    AuthorizedKeysFile __PROGRAMDATA__/ssh/buddy_phone_authorized_keys', '    AuthenticationMethods publickey',
        '    PubkeyAuthentication yes', '    PasswordAuthentication no', '    KbdInteractiveAuthentication no',
        ('    ForceCommand "' + $target + '"'), '    AllowTcpForwarding no', '    AllowAgentForwarding no',
        '    X11Forwarding no', '    PermitTunnel no', '    PermitTTY yes', '    ClientAliveInterval 30',
        '    ClientAliveCountMax 4', '# buddy phone access (end)', '')
    foreach ($config in '', $original, ($original + "`r`n"), $lfConfig) {
        $added = Add-PhoneBlock $config $target
        $newline = if ($config -ceq $lfConfig) { "`n" } else { "`r`n" }
        Assert ([StringComparer]::Ordinal.Equals($added, $config + ($block -join $newline))) 'exact SSH Match block and original text'
        Assert ($added.StartsWith($config) -and (Add-PhoneBlock $added $target) -ceq $added) 'append and replace block'
        Assert ((Remove-PhoneBlock $added) -ceq $config) 'remove restores original text'
        Assert (-not (Test-PhoneMatchConflict $added)) 'own block and Administrators do not conflict'
    }
    foreach ($criteria in 'All', 'User other,buddyphone', 'Group Users', 'User "buddy*"', "User 'buddyphone'", 'User other,*', 'Address 192.0.2.* User buddyphon?') {
        Assert (Test-PhoneMatchConflict "Match $criteria`n  PermitTTY no") "conflicting Match $criteria"
    }
    Assert (-not (Test-PhoneMatchConflict 'Match User *,!buddyphone')) 'explicitly excluded user'
    Assert (Test-PhoneMatchConflict ([string][char]0xfeff + 'Match All')) 'first Match following a UTF-8 BOM'
    Assert (Test-PhoneMatchConflict 'Match User *,!unrelated,!Users') 'negating another name does not exclude buddyphone'
    Write-Output 'PASS phone public keys and sshd_config directives, Match checks, idempotency and byte-for-byte removal.'

    $ownerPath = 'C:\Users\fixture\buddy'
    $entries = @(Get-PhoneAclPlan $ownerPath)
    Assert ($entries.Count -eq 3) 'exactly three ACL grants'
    foreach ($suffix in '', '\home', '\work') {
        $entry = @($entries | Where-Object Path -CEQ ($ownerPath + $suffix))
        $expected = if ($suffix) { 'Modify' } else { 'ReadAndExecute' }
        Assert ($entry.Count -eq 1 -and $entry[0].Rights -ceq $expected -and
            [Security.AccessControl.InheritanceFlags]$entry[0].Inheritance -eq 'ContainerInherit, ObjectInherit') "ACL for $ownerPath$suffix"
    }
    Write-Output 'PASS phone ACL plan grants inherited RX on Owner and Modify only on home and work.'

    foreach ($installed in $false, $true) {
        $record = New-PhoneRecord $installed Manual Stopped 'Wi-Fi'
        $copy = ConvertFrom-Json (ConvertTo-Json $record)
        Assert ($copy.installedSshd -eq $installed -and $copy.previousStartType -ceq 'Manual' -and
            $copy.previousStatus -ceq 'Stopped' -and $copy.changedInterface -ceq 'Wi-Fi') 'phone.json record'
        $plan = Get-PhoneRestorePlan $copy
        $expected = if ($installed) { 'Disabled' } else { 'Manual' }
        Assert ($plan.StartType -ceq $expected -and $plan.Status -ceq 'Stopped' -and
            $plan.EnableOpenSshRule -eq $installed -and $plan.InterfaceAlias -ceq 'Wi-Fi' -and
            $plan.NetworkCategory -ceq 'Public') 'restore plan'
    }
    $plan = Get-PhoneRestorePlan (New-PhoneRecord $false Automatic Running '')
    Assert ($plan.StartType -ceq 'Automatic' -and $plan.Status -ceq 'Running' -and -not $plan.InterfaceAlias) 'running service and unchanged profile'
    Write-Output 'PASS phone restore plans recover preinstalled sshd and Wi-Fi, or disable buddy-installed sshd and re-enable its Windows rule.'

    $routes = @(
        @{InterfaceIndex = 2; DestinationPrefix = '0.0.0.0/0'; RouteMetric = 1}
        @{InterfaceIndex = 8; DestinationPrefix = '0.0.0.0/0'; RouteMetric = 5}
        @{InterfaceIndex = 6; DestinationPrefix = '0.0.0.0/0'; RouteMetric = 3}
        @{InterfaceIndex = 4; DestinationPrefix = '10.0.0.0/8'; RouteMetric = 0}
    )
    $interfaces = @(
        @{InterfaceIndex = 2; InterfaceMetric = 100}, @{InterfaceIndex = 8; InterfaceMetric = 5},
        @{InterfaceIndex = 6; InterfaceMetric = 7}, @{InterfaceIndex = 4; InterfaceMetric = 1}
    )
    Assert ((Select-PhoneRoute $routes $interfaces).InterfaceIndex -eq 6) 'combined metric, default route and tie-break'
    Assert ($null -eq (Select-PhoneRoute @() $interfaces)) 'no route'
    $manual = @(
        [pscustomobject]@{IPAddress = '10.0.0.2'; PrefixOrigin = 'Manual'}
        [pscustomobject]@{IPAddress = '10.0.0.10'; PrefixOrigin = 'Manual'}
        [pscustomobject]@{IPAddress = '169.254.0.1'; PrefixOrigin = 'Dhcp'}
        [pscustomobject]@{IPAddress = '10.0.0.1'; PrefixOrigin = 'Dhcp'; SkipAsSource = $true}
    )
    Assert ((Select-PhoneAddress $manual) -ceq '10.0.0.10') 'ordinal fallback excludes link-local and skipped addresses'
    $dhcp = [pscustomobject]@{IPAddress = '10.0.0.20'; PrefixOrigin = 'Dhcp'}
    Assert ((Select-PhoneAddress ($manual + $dhcp)) -ceq $dhcp.IPAddress) 'DHCP preference'
    Write-Output 'PASS phone route metrics, interface tie-break and IPv4 address selection.'

    $literalOwner = Join-Path $temp 'buddy at 100% of %TEMP%'
    $installedApp = [IO.Directory]::CreateDirectory((Join-Path $literalOwner 'app'))
    [IO.File]::WriteAllLines((Join-Path $installedApp.FullName 'buddy.cmd'), [string[]]@('@echo off', 'set BUDDY_HOME'))
    $wrapper = Join-Path $temp 'phone-command.cmd'
    [IO.File]::WriteAllText($wrapper, (Get-PhoneCommandText $literalOwner), $utf8)
    $output = & $wrapper
    Assert ($LASTEXITCODE -eq 0 -and $output -ccontains "BUDDY_HOME=$literalOwner") 'forced command passes the literal install path to the launcher'
    Write-Output 'PASS phone command launches the installed buddy with spaces and literal percent signs in its path.'
}

function Check-PhoneSetupMessages {
    $install = Install-App 'phone messages'
    $owner = $env:BUDDY_HOME
    $installNote = "Installing Windows' SSH server, this can take a few minutes..."
    $reason = "Windows couldn't add its SSH server, which comes from Windows Update."
    [IO.File]::WriteAllLines("$owner.messages", [string[]]@($installNote, $reason), $utf8)
    [IO.File]::WriteAllText("$owner.fail", '')
    $failedOutput = Invoke-Prompts @('2', '1', $phoneKey) -PhoneOnly
    Assert-Exit $LASTEXITCODE 0 $failedOutput 'activation failure in setup'
    $failed = Read-Json "$owner.calls"

    [IO.File]::Delete("$owner.fail")
    [IO.File]::WriteAllText((Join-Path $owner 'home\phone.json'), '{}')
    $restart = "Phone access is off. Windows will remove the phone account's leftover folder the next time this PC restarts."
    [IO.File]::WriteAllLines("$owner.messages", [string[]]@($restart), $utf8)
    $offOutput = Invoke-Prompts @('3') -PhoneOnly
    Assert-Exit $LASTEXITCODE 0 $offOutput 'deferred cleanup in setup'
    $off = ConvertFrom-Json ([IO.File]::ReadAllLines("$owner.calls")[-1])

    $expected = @($installNote, $reason, "Phone access wasn't switched on.", 'All set.')
    Assert (($failedOutput[-4..-1] -join "`n") -ceq ($expected -join "`n")) 'show both phone messages in order before the failure summary'
    Assert (@($offOutput -clike 'Phone access is off.*').Count -eq 1 -and $offOutput[-2] -ceq $restart -and
        $offOutput[-1] -ceq 'All set.') 'show the restart note once without a second off confirmation'
    Assert ($failed.messageFile -and $off.messageFile -and $failed.messageFile -ine $off.messageFile -and
        -not [IO.File]::Exists($failed.messageFile) -and -not [IO.File]::Exists($off.messageFile)) 'remove the fresh message file after both failure and success'
    Write-Output 'PASS setup shows phone errors before its summary, shows the restart note once and removes each message file.'
}

function Check-PhonePrompts {
    $install = Install-App 'phone choices'
    $log = "$env:BUDDY_HOME.calls"
    $out = Invoke-Prompts @('1') -PhoneOnly
    Assert-Exit $LASTEXITCODE 0 $out 'decline phone'
    Assert ($out -ccontains $phoneIntro -and $out[-1] -ceq 'All set.' -and -not [IO.File]::Exists($log)) 'declining never elevates'
    $out = Invoke-Prompts @('2', '2') -PhoneOnly
    Assert ($out -ccontains 'Phone access only works on your home Wi-Fi. Run setup again from home.' -and
        -not [IO.File]::Exists($log)) 'away from home never elevates'

    # Use full interactive setup for activation and --phone's entry point for key management.
    $out = Invoke-Prompts @('1', $key, '', '', '', '2', '1', 'invalid', "   $phoneKey   my phone   ")
    Assert-Exit $LASTEXITCODE 0 $out 'activate phone after saving setup'
    $retry = "That isn't a public key. It starts with ssh-ed25519 or ssh-rsa; paste the whole line."
    Assert (@($out -ceq $retry).Count -eq 1 -and $out -contains 'In Termius on your phone: open Keychain, tap +, choose Generate Key, give it any name and save it. Open the key, copy its public key, and send it to this PC (for example, email it to yourself).') 'public-key prompt and one retry'
    $expected = @('On your phone, in Termius, add a new host and fill in:', '  Address: 192.0.2.17', '  Port: 22',
        '  Username: buddyphone', '  Key: the key you just made (no password)', "Tap the host to open buddy. If the PC's address changes, run buddy --phone again.")
    Assert (($out -join "`n").Contains(($expected -join "`n")) -and $out[-1] -ceq 'All set.' -and
        -not ($out -match 'Password:')) 'exact Termius lines, final status and no password'
    $on = Read-Json $log
    Assert ($on.action -ceq 'On' -and $on.owner -ceq $env:BUDDY_HOME -and $on.key -ceq "$phoneKey my phone") 'activation arguments and normalized key'
    foreach ($path in $on.keyFile, $on.resultFile) {
        Assert ([IO.Path]::GetDirectoryName($path) -ieq (Join-Path $env:BUDDY_HOME 'home\tmp') -and -not [IO.File]::Exists($path)) 'temporary file deleted after activation'
    }
    Write-Output 'PASS phone activation records -On and the normalized public key, retries invalid input, prints the Termius host and removes both temporary files.'

    $menu = 'Phone access is on. 1 keep it, 2 use a new phone key, 3 turn it off'
    $out = Invoke-Prompts @('') -PhoneOnly
    Assert ($out -ccontains $menu -and $out -ccontains '  Address: 192.0.2.18' -and [IO.File]::ReadAllLines($log).Length -eq 1) 'keep shows the current address without elevation'
    $out = Invoke-Prompts @('2', $phoneKey) -PhoneOnly
    Assert-Exit $LASTEXITCODE 0 $out 'replace phone key'
    $replace = ConvertFrom-Json ([IO.File]::ReadAllLines($log)[-1])
    Assert ($out -ccontains $menu -and -not ($out -match 'Password:') -and $replace.action -ceq 'NewKey' -and
        $replace.key -ceq $phoneKey -and -not [IO.File]::Exists($replace.keyFile) -and -not [IO.File]::Exists($replace.resultFile)) 'key replacement'
    Assert ($on.messageFile -and $replace.messageFile -and $on.messageFile -ine $replace.messageFile -and
        -not [IO.File]::Exists($on.messageFile) -and -not [IO.File]::Exists($replace.messageFile)) 'activation and key replacement remove their message files'
    $out = Invoke-Prompts @('3') -PhoneOnly
    Assert-Exit $LASTEXITCODE 0 $out 'turn phone off'
    $off = ConvertFrom-Json ([IO.File]::ReadAllLines($log)[-1])
    Assert ($out -ccontains $menu -and -not ($out -match 'Password:') -and $off.action -ceq 'Off' -and -not $off.keyFile) 'deactivation'
    Assert (@($out -ceq 'Phone access is off.').Count -eq 1) 'confirm turn-off when the phone script has no message'
    [IO.File]::WriteAllText("$env:BUDDY_HOME.fail", '')
    $out = Invoke-Prompts @('2', '1', $phoneKey) -PhoneOnly
    Assert-Exit $LASTEXITCODE 0 $out 'activation failure'
    $failed = ConvertFrom-Json ([IO.File]::ReadAllLines($log)[-1])
    Assert ($out -ccontains "Phone access wasn't switched on." -and $out[-1] -ceq 'All set.' -and
        -not [IO.File]::Exists($failed.keyFile) -and -not [IO.File]::Exists($failed.resultFile)) 'failed run cleans up'
    $out = & powershell.exe @psArgs (Join-Path $install 'setup.ps1') -BaseUrl $url -Model fixture-chat -KeyFile $keyFile -Level ask -NonInteractive
    Assert-Exit $LASTEXITCODE 0 $out 'noninteractive setup'
    Assert ($out -cnotcontains $phoneIntro -and [IO.File]::ReadAllLines($log).Length -eq 4) 'noninteractive setup skips phone'
    Write-Output 'PASS phone choices keep, replace and remove access, skip elevation on decline or noninteractive setup and clean up on failure.'
}

function Check-PhoneUninstall {
    $install = Install-App 'phone uninstall'
    $shortcuts = Join-Path $temp 'phone shortcuts'
    $null = [IO.Directory]::CreateDirectory($shortcuts)
    foreach ($name in 'DesktopDirectory', 'Programs') { [IO.File]::WriteAllText((Join-Path $shortcuts "$name.lnk"), 'shortcut') }
    foreach ($dir in 'runtime', 'home', 'work') {
        $null = [IO.Directory]::CreateDirectory((Join-Path $env:BUDDY_HOME $dir))
        [IO.File]::WriteAllText((Join-Path $env:BUDDY_HOME "$dir\sentinel"), 'keep')
    }
    [IO.File]::WriteAllText((Join-Path $env:BUDDY_HOME 'home\phone.json'), '{}')
    [IO.File]::WriteAllText("$env:BUDDY_HOME.fail", '')
    function Get-TestContents {
        Get-ChildItem -LiteralPath $env:BUDDY_HOME,$shortcuts -Recurse -Force | Sort-Object FullName | ForEach-Object {
            if ($_.PSIsContainer) { $_.FullName } else { $_.FullName + (Get-FileHash -LiteralPath $_.FullName).Hash }
        }
    }
    $before = Get-TestContents
    $out = & powershell.exe @psArgs (Join-Path $fixtures 'uninstall-driver.ps1') (Join-Path $install 'uninstall.ps1') EraseChats $shortcuts
    Assert-Exit $LASTEXITCODE 1 $out 'failed phone cleanup aborts uninstall'
    $call = Read-Json "$env:BUDDY_HOME.calls"
    Assert ($call.action -ceq 'Off' -and $call.owner -ceq $env:BUDDY_HOME -and
        $out -ccontains 'Phone access is still on: run the uninstall again and allow the Windows prompt.' -and
        -not (Compare-Object $before (Get-TestContents))) 'failed uninstall preserves every path and file byte'
    Write-Output 'PASS uninstall with phone access calls -Off first and preserves the installation and shortcuts when it fails.'
}
