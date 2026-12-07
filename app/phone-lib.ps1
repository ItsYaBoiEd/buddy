function Test-PhonePublicKey([string]$Line) {
    if ($Line -cnotmatch '\A[ \t]*(ssh-ed25519|ecdsa-sha2-nistp(?:256|384|521)|ssh-rsa)[ \t]+([A-Za-z0-9+/]+=*)(?:[ \t]+([^\x00-\x1f\x7f]*))?[ \t]*\z') { return }
    $type, $encoded, $comment = $Matches[1], $Matches[2], ([string]$Matches[3]).Trim()
    try { $bytes = [Convert]::FromBase64String($encoded) } catch [FormatException] { return }
    if ($bytes.Length -lt 4 + $type.Length -or $bytes[0] -or $bytes[1] -or $bytes[2] -or $bytes[3] -ne $type.Length) { return }
    if ([Text.Encoding]::ASCII.GetString($bytes, 4, $type.Length) -cne $type) { return }
    return "$type $encoded $comment".TrimEnd()
}

function Remove-PhoneBlock([string]$Config) {
    # The leading line break belongs to the appended block, including when
    # the original already ended in a newline. Preserve all surrounding text.
    $begin = '(?m)^# buddy phone access \(begin\)\r?$'
    $end = '(?m)^# buddy phone access \(end\)\r?$'
    $pattern = '(?ms)(?:\r?\n|\A)^# buddy phone access \(begin\)\r?\n.*?^# buddy phone access \(end\)(?:\r?\n|\z)'
    $starts = [regex]::Matches($Config, $begin).Count
    $ends = [regex]::Matches($Config, $end).Count
    if ($starts -ne $ends -or [regex]::Matches($Config, $pattern).Count -ne $starts) {
        throw "The buddy markers in sshd_config are incomplete."
    }
    return [regex]::Replace($Config, $pattern, '')
}

function Add-PhoneBlock([string]$Config, [string]$CommandPath) {
    $original = Remove-PhoneBlock $Config
    $newline = if ($original.Contains("`n") -and -not $original.Contains("`r`n")) { "`n" } else { "`r`n" }
    $lines = @('', '# buddy phone access (begin)', 'Match User buddyphone',
        '    AuthorizedKeysFile __PROGRAMDATA__/ssh/buddy_phone_authorized_keys',
        '    AuthenticationMethods publickey', '    PubkeyAuthentication yes',
        '    PasswordAuthentication no', '    KbdInteractiveAuthentication no',
        ('    ForceCommand "' + $CommandPath + '"'), '    AllowTcpForwarding no',
        '    AllowAgentForwarding no', '    X11Forwarding no', '    PermitTunnel no',
        '    PermitTTY yes', '    ClientAliveInterval 30', '    ClientAliveCountMax 4',
        '# buddy phone access (end)', '')
    return $original + ($lines -join $newline)
}

function Test-PhoneBroaderRule([string]$Protocol, [string[]]$LocalPorts, [string[]]$RemoteAddresses,
        [string]$Program, [string]$Service, [string]$SshdPath) {
    if ($Protocol -notin 'TCP', '6' -or $Service -notin 'Any', 'sshd') { return $false }
    if ($Program -ne 'Any') {
        if (-not $Program -or -not $SshdPath) { return $false }
        if ([Environment]::ExpandEnvironmentVariables($Program) -ine [Environment]::ExpandEnvironmentVariables($SshdPath)) { return $false }
    }
    if (-not ($RemoteAddresses | Where-Object { $_ -and $_ -ne 'LocalSubnet' })) { return $false }
    foreach ($port in $LocalPorts) {
        if ($port -in 'Any', '22') { return $true }
        if ($port -match '^(\d{1,5})-(\d{1,5})$' -and [int]$Matches[1] -le 22 -and [int]$Matches[2] -ge 22) { return $true }
    }
    return $false
}

function Format-PhoneWindowsError([Exception]$Exception) {
    $hex = $Exception.HResult.ToString('X8')
    return "Windows couldn't add its SSH server, which comes from Windows Update. Check this PC is online and that Windows Update isn't blocked by a work or school policy, then try again. (Windows error 0x$hex)"
}

function Test-PhoneMatchConflict([string]$Config, [string]$UsersGroup = 'Users') {
    foreach ($line in ((Remove-PhoneBlock $Config).TrimStart([char]0xfeff) -split '\r?\n')) {
        if ($line -notmatch '^\s*Match(?:\s*=\s*|\s+)(.+)') { continue }
        $tokens = @(foreach ($token in [regex]::Matches($Matches[1], '"[^"]*"|''[^'']*''|[^\s=]+')) {
            if ($token.Value.StartsWith('#')) { break }
            $token.Value.Trim([char[]]@('"', "'"))
        })
        $possible = $true
        for ($i = 0; $i -lt $tokens.Count; $i += 2) {
            if ($tokens[$i] -notin 'User', 'Group') { continue }
            $names = if ($tokens[$i] -eq 'Group') { @('buddyphone', 'Users', $UsersGroup) } else { @('buddyphone') }
            $matchesList = $false
            foreach ($name in $names) {
                $included = $excluded = $false
                foreach ($pattern in ($tokens[$i + 1] -split ',')) {
                    $negative = $pattern.StartsWith('!')
                    $glob = [regex]::Escape($pattern.TrimStart('!')).Replace('\*', '.*').Replace('\?', '.')
                    if ($name -match "^$glob`$" -or $pattern -eq 'Users') {
                        if ($negative) { $excluded = $true } else { $included = $true }
                    }
                }
                if ($included -and -not $excluded) { $matchesList = $true }
            }
            if (-not $matchesList) { $possible = $false }
        }
        if ($possible) { return $true }
    }
    return $false
}

function Get-PhoneAclPlan([string]$Owner) {
    foreach ($subdir in '', 'home', 'work') {
        [pscustomobject]@{
            Path = if ($subdir) { [IO.Path]::Combine($Owner, $subdir) } else { $Owner }
            Rights = if ($subdir) { 'Modify' } else { 'ReadAndExecute' }
            Inheritance = 'ContainerInherit, ObjectInherit'
        }
    }
}

function Get-PhoneCommandText([string]$Owner) {
    # SET expands a batch line once and CALL expands its argument twice.
    $setPath = $Owner.Replace('%', '%%')
    $callPath = $setPath.Replace('%', '%%')
    return "@echo off`r`nset `"BUDDY_HOME=$setPath`"`r`ncall `"$callPath\app\buddy.cmd`"`r`n"
}

function New-PhoneRecord([bool]$InstalledSshd, [string]$PreviousStartType, [string]$PreviousStatus, [string]$ChangedInterface) {
    [ordered]@{
        installedSshd = $InstalledSshd
        previousStartType = $PreviousStartType
        previousStatus = $PreviousStatus
        changedInterface = $ChangedInterface
    }
}

function Get-PhoneRestorePlan($Record) {
    [pscustomobject]@{
        StartType = if ($Record.installedSshd) { 'Disabled' } else { $Record.previousStartType }
        Status = if ($Record.installedSshd) { 'Stopped' } else { $Record.previousStatus }
        EnableOpenSshRule = $Record.installedSshd
        InterfaceAlias = $Record.changedInterface
        NetworkCategory = if ($Record.changedInterface) { 'Public' }
    }
}

function Get-PhoneTermiusText($Result) {
    'On your phone, in Termius, add a new host and fill in:'
    "  Address: $($Result.address)"
    "  Port: $($Result.port)"
    "  Username: $($Result.user)"
    '  Key: the key you just made (no password)'
    "Tap the host to open buddy. If the PC's address changes, run buddy --phone again."
}

function Select-PhoneRoute($Routes, $Interfaces) {
    $metric = @{}
    foreach ($nic in $Interfaces) { $metric[[int]$nic.InterfaceIndex] = $nic.InterfaceMetric }
    $Routes | Where-Object { $_.DestinationPrefix -eq '0.0.0.0/0' -and $metric.ContainsKey([int]$_.InterfaceIndex) } |
        Sort-Object @{Expression = { [long]$_.RouteMetric + $metric[[int]$_.InterfaceIndex] }}, @{Expression = { [int]$_.InterfaceIndex }} |
        Select-Object -First 1
}

function Select-PhoneAddress($Addresses) {
    $eligible = @($Addresses | Where-Object { $_.IPAddress -and $_.IPAddress -notlike '169.254.*' -and -not $_.SkipAsSource })
    $dhcp = @($eligible | Where-Object PrefixOrigin -EQ Dhcp)
    if ($dhcp.Count) { $eligible = $dhcp }
    [string[]]$ips = @($eligible | ForEach-Object { $_.IPAddress })
    [array]::Sort($ips, [StringComparer]::Ordinal)
    if ($ips.Count) { return $ips[0] }
}

function Get-PhoneNetwork {
    $defaults = @(Get-NetRoute | Where-Object DestinationPrefix -EQ '0.0.0.0/0')
    if (-not $defaults.Count) { return }
    $route = Select-PhoneRoute $defaults (Get-NetIPInterface -AddressFamily IPv4)
    if (-not $route) { return }
    $ips = Get-NetIPAddress -InterfaceIndex $route.InterfaceIndex | Where-Object AddressFamily -EQ IPv4
    $address = Select-PhoneAddress $ips
    if ($address) { return [pscustomobject]@{InterfaceIndex = $route.InterfaceIndex; Address = $address} }
}

function Invoke-PhoneAdmin([string]$Action, [string]$Owner, [string]$PublicKeyFile, [string]$ResultFile, [string]$MessageFile) {
    $script = Join-Path $PSScriptRoot 'phone.ps1'
    $arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$script`" -$Action -Owner `"$Owner`""
    if ($Action -ne 'Off') {
        $arguments += " -PublicKeyFile `"$PublicKeyFile`" -ResultFile `"$ResultFile`""
    }
    if ($MessageFile) { $arguments += " -MessageFile `"$MessageFile`"" }
    $process = Start-Process powershell.exe -ArgumentList $arguments -Verb RunAs -Wait -PassThru -ErrorAction Stop
    return $process.ExitCode
}
