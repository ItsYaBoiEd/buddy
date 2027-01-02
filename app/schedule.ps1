# Scheduled check-ins powered by OpenCode automations.

function Format-BuddyApiArgument([string]$Value) {
    if ($Value -eq '' -or $Value -match '[\s"]') { return '"' + ($Value -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"' }
    return $Value
}

function Invoke-BuddyOpenCodeApi([string]$Root, [string]$Method, [string]$Path, $Body = $null) {
    $exe = Get-BuddyRuntimeExe $Root
    if (-not [IO.File]::Exists($exe)) { throw 'buddy runtime is missing. Run the install line again.' }
    $jsonBody = if ($null -ne $Body) { $Body | ConvertTo-Json -Depth 10 -Compress } else { $null }
    if ($env:OS -eq 'Windows_NT' -and $PSVersionTable.PSVersion.Major -lt 6) {
        # Windows PowerShell 5.1 strips quotes from JSON passed to native commands; start it with a quoted command line.
        $parts = @('api', $Method, $Path)
        if ($null -ne $jsonBody) { $parts += @('-d', $jsonBody) }
        $argLine = @($parts | ForEach-Object { Format-BuddyApiArgument ([string]$_) }) -join ' '
        $tempDir = [IO.Path]::Combine($Root, 'home', 'tmp')
        New-BuddyPrivateDirectory $tempDir
        $id = [guid]::NewGuid().ToString('N')
        $outFile = [IO.Path]::Combine($tempDir, "api-$id.out")
        $errFile = [IO.Path]::Combine($tempDir, "api-$id.err")
        try {
            $process = Start-Process -FilePath $exe -ArgumentList $argLine -NoNewWindow -Wait -PassThru -RedirectStandardOutput $outFile -RedirectStandardError $errFile
            $code = $process.ExitCode
            $output = @()
            if ([IO.File]::Exists($outFile)) { $output += [IO.File]::ReadAllLines($outFile) }
            if ([IO.File]::Exists($errFile)) { $output += [IO.File]::ReadAllLines($errFile) }
        } finally {
            foreach ($tempFile in $outFile, $errFile) {
                if ([IO.File]::Exists($tempFile)) {
                    try { [IO.File]::Delete($tempFile) } catch {
                        Write-BuddyCatch -Context "deleting API temp file $tempFile" -ErrorRecord $_ -Root $Root -Level 'DEBUG'
                    }
                }
            }
        }
    } else {
        $arguments = @('api', $Method, $Path)
        if ($null -ne $jsonBody) { $arguments += @('-d', $jsonBody) }
        $output = & $exe @arguments 2>&1
        $code = $LASTEXITCODE
    }
    $text = (($output | ForEach-Object { [string]$_ }) -join [Environment]::NewLine).Trim()
    if ($code -ne 0) {
        $detail = $text
        try {
            $parsedError = ConvertFrom-Json -InputObject ($text -split "`n" | Select-Object -First 1)
            if ($parsedError.message) { $detail = [string]$parsedError.message }
            elseif ($parsedError._tag) { $detail = [string]$parsedError.message }
        } catch { Write-BuddyCatch -Context 'parsing an automation API error' -ErrorRecord $_ -Level 'DEBUG' }
        throw $detail
    }
    return $text
}

function Start-BuddyAutomationService([string]$Root) {
    $exe = Get-BuddyRuntimeExe $Root
    if (-not [IO.File]::Exists($exe)) { throw 'buddy runtime is missing.' }
    Set-BuddyOpenCodeEnvironment $Root
    # Redirect to a file so a detached service never keeps a caller's output pipe open.
    $logDir = [IO.Path]::Combine($Root, 'home', 'logs')
    New-BuddyPrivateDirectory $logDir
    $logFile = [IO.Path]::Combine($logDir, 'schedule-service.log')
    if ($env:OS -eq 'Windows_NT') {
        # A hidden process gets its own console, so the detached service never holds the caller's output pipe.
        $process = Start-Process -FilePath $exe -ArgumentList 'service start' -WindowStyle Hidden -PassThru
        $process.WaitForExit()
        $code = $process.ExitCode
    } else {
        & $exe service start *> $logFile
        $code = $LASTEXITCODE
    }
    if ($code -ne 0) { throw 'Could not start the buddy background service.' }
    Write-BuddyLog -Message 'background service ready for scheduled check-ins' -Level 'INFO' -Root $Root
}

function ConvertTo-BuddyClockTime([string]$Text) {
    $match = [regex]::Match(([string]$Text).Trim(), '^([0-9]{1,2}):([0-9]{2})$')
    if (-not $match.Success) { throw 'Use a 24-hour time like 08:00 or 18:30.' }
    $hour = [int]$match.Groups[1].Value
    $minute = [int]$match.Groups[2].Value
    if ($hour -lt 0 -or $hour -gt 23 -or $minute -lt 0 -or $minute -gt 59) { throw 'Use a time between 00:00 and 23:59.' }
    return @{ Hour = $hour; Minute = $minute }
}

function ConvertTo-BuddyScheduleTrigger([int]$Choice, [string]$Detail = '') {
    switch ($Choice) {
        1 { return @{ type = 'cron'; cron = '0 8 * * *' } }
        2 { $t = ConvertTo-BuddyClockTime $Detail; return @{ type = 'cron'; cron = "$($t.Minute) $($t.Hour) * * *" } }
        3 { $t = ConvertTo-BuddyClockTime $Detail; return @{ type = 'cron'; cron = "$($t.Minute) $($t.Hour) * * 1-5" } }
        4 {
            $duration = ([string]$Detail).Trim() -replace '^(?i)every\s+', ''
            if (-not $duration) { throw 'Enter a duration such as 2 hours.' }
            return @{ type = 'every'; every = $duration }
        }
        5 {
            $when = ([string]$Detail).Trim()
            if ($when -notmatch '^(?i)in\s') { $when = "in $when" }
            return @{ type = 'at'; at = $when }
        }
        6 {
            $cron = ([string]$Detail).Trim()
            if ($cron -notmatch '^\S+\s+\S+\s+\S+\s+\S+\s+\S+$') { throw 'Enter a 5-part cron such as 0 9 * * 1-5.' }
            return @{ type = 'cron'; cron = $cron }
        }
        default { throw 'Unknown schedule choice.' }
    }
}

function Test-BuddyPrivateIPv4Bytes([byte[]]$Bytes) {
    $a = [int]$Bytes[0]; $b = [int]$Bytes[1]; $c = [int]$Bytes[2]
    if ($a -eq 0 -or $a -eq 10 -or $a -eq 127) { return $true }
    if ($a -eq 100 -and $b -ge 64 -and $b -le 127) { return $true }
    if ($a -eq 169 -and $b -eq 254) { return $true }
    if ($a -eq 172 -and $b -ge 16 -and $b -le 31) { return $true }
    if ($a -eq 192 -and $b -eq 0 -and ($c -eq 0 -or $c -eq 2)) { return $true }
    if ($a -eq 192 -and $b -eq 168) { return $true }
    if ($a -eq 198 -and ($b -eq 18 -or $b -eq 19)) { return $true }
    if ($a -eq 198 -and $b -eq 51 -and $c -eq 100) { return $true }
    if ($a -eq 203 -and $b -eq 0 -and $c -eq 113) { return $true }
    if ($a -ge 224) { return $true }
    return $false
}

function Test-BuddyPrivateAddress([Net.IPAddress]$Address) {
    $bytes = $Address.GetAddressBytes()
    if ($Address.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetwork) {
        return Test-BuddyPrivateIPv4Bytes $bytes
    }
    if ($Address.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetworkV6) { return $true }
    if ($Address.IsIPv6Loopback -or $Address.IsIPv6SiteLocal -or $Address.IsIPv6LinkLocal -or $Address.IsIPv6Multicast) { return $true }
    $h = @()
    for ($i = 0; $i -lt 16; $i += 2) { $h += ([int]$bytes[$i] * 256 + [int]$bytes[$i + 1]) }
    if (@($h | Where-Object { $_ -ne 0 }).Count -eq 0) { return $true }
    if ($h[0] -eq 0 -and $h[1] -eq 0 -and $h[2] -eq 0 -and $h[3] -eq 0 -and $h[4] -eq 0 -and $h[5] -eq 0 -and $h[6] -eq 0 -and $h[7] -eq 1) { return $true }
    if (($h[0] -band 0xfe00) -eq 0xfc00) { return $true }
    if (($h[0] -band 0xffc0) -eq 0xfec0) { return $true }
    if ($h[0] -eq 0 -and $h[1] -eq 0 -and $h[2] -eq 0 -and $h[3] -eq 0) {
        $embedded = $null
        if ($h[5] -eq 0xffff -and $h[4] -eq 0) { $embedded = @($h[6], $h[7]) }
        elseif ($h[4] -eq 0xffff -and $h[5] -eq 0) { $embedded = @($h[6], $h[7]) }
        elseif ($h[4] -eq 0 -and $h[5] -eq 0 -and ($h[6] -ne 0 -or $h[7] -gt 1)) { $embedded = @($h[6], $h[7]) }
        if ($embedded) {
            $v4 = [byte[]]@((($embedded[0] -shr 8) -band 255), ($embedded[0] -band 255), (($embedded[1] -shr 8) -band 255), ($embedded[1] -band 255))
            return Test-BuddyPrivateIPv4Bytes $v4
        }
    }
    return $false
}

function Test-BuddyPrivateHostname([string]$HostName) {
    $name = ([string]$HostName).TrimEnd('.').ToLowerInvariant()
    if ($name -in 'localhost', 'localdomain') { return $true }
    foreach ($suffix in '.localhost', '.local', '.internal', '.lan', '.home', '.localdomain') {
        if ($name.EndsWith($suffix)) { return $true }
    }
    return $false
}

function ConvertTo-BuddySitePermissions([string]$Sites) {
    $rules = [Collections.Generic.List[object]]::new()
    $rules.Add(@{ action = '*'; resource = '*'; effect = 'deny' })
    $hosts = [Collections.Generic.List[object]]::new()
    $seen = [Collections.Generic.List[string]]::new()
    if ($Sites) {
        foreach ($part in ($Sites -split '[,;\s]+')) {
            $raw = $part.Trim()
            if (-not $raw) { continue }
            if ($raw.StartsWith('*.')) { $raw = $raw.Substring(2) }
            $hadScheme = $raw -match '://'
            if (-not $hadScheme) { $raw = 'https://' + $raw }
            $uri = $null
            if (-not [Uri]::TryCreate($raw, [UriKind]::Absolute, [ref]$uri)) { continue }
            $schemeName = $uri.Scheme.ToLowerInvariant()
            if ($schemeName -notin 'http', 'https') { continue }
            $schemes = @($schemeName)
            if (-not $hadScheme) { $schemes = @('https', 'http') }
            $hostName = $uri.Host.TrimEnd('.').ToLowerInvariant()
            $names = @()
            if ($uri.HostNameType -eq [UriHostNameType]::IPv4 -or $uri.HostNameType -eq [UriHostNameType]::IPv6) {
                $address = $null
                if (-not [Net.IPAddress]::TryParse($uri.DnsSafeHost, [ref]$address)) { continue }
                if (Test-BuddyPrivateAddress $address) { continue }
                if ($address.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetworkV6) {
                    $hostName = '[' + $address.ToString().ToLowerInvariant() + ']'
                } else {
                    $hostName = $address.ToString()
                }
                $names = @($hostName)
            } else {
                if (Test-BuddyPrivateHostname $hostName) { continue }
                if ($hostName.StartsWith('www.')) { $hostName = $hostName.Substring(4) }
                if ($hostName -notmatch '^[a-z0-9]([a-z0-9.-]*[a-z0-9])?$' -or $hostName -notmatch '\.') { continue }
                $names = @($hostName, "www.$hostName")
            }
            $portPart = if ($uri.IsDefaultPort) { '' } else { ':' + $uri.Port }
            foreach ($name in $names) {
                $key = "$name|$portPart|$($schemes -join ',')"
                if (-not $seen.Contains($key)) {
                    $seen.Add($key)
                    $hosts.Add(@{ Name = $name; Port = $portPart; Schemes = $schemes })
                }
            }
        }
    }
    foreach ($entry in $hosts) {
        $name = $entry.Name + $entry.Port
        foreach ($scheme in $entry.Schemes) {
            $rules.Add(@{ action = 'webfetch'; resource = "${scheme}://$name"; effect = 'allow' })
            $rules.Add(@{ action = 'webfetch'; resource = "${scheme}://$name/"; effect = 'allow' })
            $rules.Add(@{ action = 'webfetch'; resource = "${scheme}://$name/*"; effect = 'allow' })
        }
    }
    return @($rules)
}

function Get-BuddyScheduleList([string]$Root) {
    $json = Invoke-BuddyOpenCodeApi $Root 'GET' '/api/experimental/automation'
    $parsed = ConvertFrom-Json -InputObject $json
    if ($null -eq $parsed -or $null -eq $parsed.data) { return @() }
    return @($parsed.data)
}

function Get-BuddyCheckInSessionIds([string]$Root) {
    $ids = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    try {
        foreach ($item in @(Get-BuddyScheduleList $Root)) {
            if ($null -eq $item) { continue }
            foreach ($property in 'sessionID', 'sessionId', 'session_id') {
                $entry = $item.PSObject.Properties[$property]
                if ($entry -and $entry.Value) { [void]$ids.Add([string]$entry.Value) }
            }
        }
        return @{ Ok = $true; Ids = @($ids) }
    } catch {
        Write-BuddyCatch -Context 'reading scheduled check-ins before clearing chats' -ErrorRecord $_ -Root $Root
        return @{ Ok = $false; Ids = @() }
    }
}

function Format-BuddyScheduleTime($Milliseconds) {
    if ($null -eq $Milliseconds -or [string]$Milliseconds -eq '') { return '' }
    try {
        return [DateTimeOffset]::FromUnixTimeMilliseconds([long]$Milliseconds).ToLocalTime().ToString('ddd d MMM HH:mm')
    } catch {
        Write-BuddyCatch -Context 'formatting a scheduled time' -ErrorRecord $_ -Level 'DEBUG'
        return ''
    }
}

function Show-BuddyScheduleList([string]$Root) {
    try {
        Start-BuddyAutomationService $Root
        $items = @(Get-BuddyScheduleList $Root)
    } catch {
        Write-Host "Could not read scheduled check-ins: $($_.Exception.Message)"
        return
    }
    if ($items.Count -eq 0) {
        Write-Host 'No scheduled check-ins yet. Add one with buddy --schedule (or from buddy menu).'
        return
    }
    Write-Host 'Scheduled check-ins:'
    for ($i = 0; $i -lt $items.Count; $i++) {
        $item = $items[$i]
        $when = Format-BuddyScheduleTime $item.nextDueAt
        $trigger = $item.trigger
        $whenText = if ($trigger.type -eq 'cron') { "cron $($trigger.cron)" }
            elseif ($trigger.type -eq 'every') { "every $($trigger.every)" }
            elseif ($trigger.type -eq 'at') { "once at $($trigger.at)" }
            else { [string]$trigger.type }
        Write-Host ("{0}. {1} [{2}] {3}{4}" -f ($i + 1), $item.name, $item.status, $whenText, $(if ($when) { " (next: $when)" } else { '' }))
    }
}

function Select-BuddySchedule([string]$Root, [string]$Prompt = 'Which number?') {
    $items = @(Get-BuddyScheduleList $Root)
    if ($items.Count -eq 0) { Write-Host 'No scheduled check-ins yet.'; return $null }
    Show-BuddyScheduleList $Root
    $answer = Read-Host $Prompt
    $number = 0
    if (-not [int]::TryParse($answer.Trim(), [ref]$number) -or $number -lt 1 -or $number -gt $items.Count) {
        Write-Host 'Pick one of the numbers shown.'
        return $null
    }
    return $items[$number - 1]
}

function Confirm-BuddyCheckInStartup([string]$Root) {
    $settings = Read-BuddySettings $Root
    $autostart = [bool]($settings.Contains('phoneAutostart') -and $settings.phoneAutostart)
    if ($autostart) {
        Write-Host 'Start at login is on, so scheduled check-ins keep running after a restart.'
        return
    }
    $answer = (Read-Host 'Start buddy automatically at login so scheduled check-ins keep running after a restart? (Y/n)').Trim()
    if ($answer -match '^(?i)n(o)?$') {
        Write-Host 'Start at login is off. Keep Phone buddy running, or run buddy --phone start after a restart so check-ins keep running.'
        return
    }
    $settings['phoneAutostart'] = $true
    Save-BuddySettings $Root $settings
    $started = Set-BuddyPhoneAutostart $Root $true
    if (-not $started) {
        $settings['phoneAutostart'] = $false
        Save-BuddySettings $Root $settings
        Write-Host 'Start at login could not be turned on. Scheduled check-ins run while buddy is open; fix the error above, or run buddy --phone start, then try again.'
        return
    }
    Write-Host 'Start at login is on. Scheduled check-ins will keep running after a restart.'
}

function Add-BuddyScheduledCheckIn([string]$Root) {
    Write-Host 'What should buddy check or do? For example: check these three sites and tell me what changed.'
    $task = (Read-Host 'Task').Trim()
    if (-not $task) { Write-Host 'Nothing added.'; return }
    Write-Host 'Which websites may this check-in open? Enter addresses separated by commas (for example: example.com, news.ycombinator.com), or leave blank for no web access.'
    $sitesText = (Read-Host 'Allowed websites').Trim()
    $permissions = @(ConvertTo-BuddySitePermissions $sitesText)
    $allowedHosts = @($permissions | Where-Object { $_.action -eq 'webfetch' -and $_.effect -eq 'allow' } | ForEach-Object { $_.resource -replace '^https?://(\*\.)?', '' -replace '/\*$', '' } | Select-Object -Unique)
    Write-Host 'When should it run?'
    Write-Host '1 Every morning at 8:00 (default)'
    Write-Host '2 Every day at a time you type (e.g. 18:30)'
    Write-Host '3 Weekdays (Mon-Fri) at a time you type (e.g. 09:00)'
    Write-Host '4 Every few hours (e.g. every 2 hours)'
    Write-Host '5 Once later (e.g. in 30 minutes)'
    Write-Host '6 Custom cron (e.g. 0 9 * * 1-5)'
    $choiceText = (Read-Host 'Choice [1]').Trim()
    if (-not $choiceText) { $choiceText = '1' }
    $choice = 0
    if (-not [int]::TryParse($choiceText, [ref]$choice) -or $choice -lt 1 -or $choice -gt 6) {
        Write-Host 'Pick a number from 1 to 6.'
        return
    }
    $detail = ''
    if ($choice -in 2, 3) { $detail = (Read-Host 'Time (HH:mm)').Trim() }
    elseif ($choice -eq 4) { $detail = (Read-Host 'Every how long? (e.g. 2 hours)').Trim() }
    elseif ($choice -eq 5) { $detail = (Read-Host 'How soon? (e.g. 30 minutes)').Trim() }
    elseif ($choice -eq 6) { $detail = (Read-Host 'Cron schedule').Trim() }
    try {
        $trigger = ConvertTo-BuddyScheduleTrigger $choice $detail
        Start-BuddyAutomationService $Root
        $work = [IO.Path]::Combine($Root, 'work')
        $name = if ($task.Length -gt 48) { $task.Substring(0, 48).Trim() + '...' } else { $task }
        $sessionJson = Invoke-BuddyOpenCodeApi $Root 'POST' '/api/session' @{ title = "Scheduled: $name"; location = @{ directory = $work }; permissions = $permissions }
        $session = (ConvertFrom-Json -InputObject $sessionJson).data
        $sessionId = [string]$session.id
        if (-not $sessionId) { throw 'OpenCode did not create a chat for the schedule.' }
        $siteNote = if ($allowedHosts.Count) { "Allowed websites for this scheduled chat (everything else is denied): $($allowedHosts -join ', '). Do not try other websites." } else { 'No websites are allowed for this scheduled chat; everything outside plain chatting is denied.' }
        $promptText = "This is a scheduled check-in run by buddy.`n$siteNote`nTask: $task`nDo the task now and reply with a short, clear result for the user. If something changed, say what changed and include any links you used."
        $payload = @{
            name = $name
            sessionID = $sessionId
            directory = $work
            trigger = $trigger
            action = @{ type = 'prompt'; prompt = $promptText }
        }
        $createdJson = Invoke-BuddyOpenCodeApi $Root 'POST' '/api/experimental/automation' $payload
        $created = (ConvertFrom-Json -InputObject $createdJson).data
        $next = Format-BuddyScheduleTime $created.nextDueAt
        Write-Host "Scheduled check-in added: $($created.name)."
        if ($allowedHosts.Count) { Write-Host "Locked to these websites only: $($allowedHosts -join ', '). Everything else is denied." }
        else { Write-Host 'No websites are allowed for this scheduled chat.' }
        if ($next) { Write-Host "Next run: $next." }
        Confirm-BuddyCheckInStartup $Root
        Write-Host 'The result appears in the scheduled chat; if the OpenCode app is paired to Phone buddy, OpenCode can send a phone notification when that chat needs attention.'
    } catch {
        Write-Host "Could not add the scheduled check-in: $($_.Exception.Message)"
    }
}

function Invoke-BuddyScheduleMenu([string]$Root, [string]$ConfigDir = '', [string]$AppDir = '', [bool]$ServerSetup = $false) {
    while ($true) {
        Write-Host ''
        Write-Host 'Scheduled check-ins'
        Write-Host '1 List scheduled check-ins'
        Write-Host '2 Add a scheduled check-in'
        Write-Host '3 Run one now'
        Write-Host '4 Pause or resume one'
        Write-Host '5 Delete one'
        Write-Host '6 Back'
        $choice = (Read-Host 'Choice').Trim()
        if ($choice -in '', '6', 'b', 'back') { return }
        try {
            switch ($choice) {
                '1' { Show-BuddyScheduleList $Root }
                '2' { Add-BuddyScheduledCheckIn $Root }
                '3' {
                    Start-BuddyAutomationService $Root
                    $item = Select-BuddySchedule $Root
                    if ($item) {
                        $result = Invoke-BuddyOpenCodeApi $Root 'POST' ("/api/experimental/automation/" + $item.id + '/run') @{}
                        $data = (ConvertFrom-Json -InputObject $result).data
                        Write-Host "Ran $($data.name): $($data.lastOutcome). $($data.lastOutput)"
                    }
                }
                '4' {
                    Start-BuddyAutomationService $Root
                    $item = Select-BuddySchedule $Root
                    if ($item) {
                        $action = if ($item.status -eq 'paused') { 'resume' } else { 'pause' }
                        $result = Invoke-BuddyOpenCodeApi $Root 'POST' ("/api/experimental/automation/" + $item.id + '/' + $action) @{}
                        $data = (ConvertFrom-Json -InputObject $result).data
                        Write-Host "Scheduled check-in is now $($data.status)."
                    }
                }
                '5' {
                    Start-BuddyAutomationService $Root
                    $item = Select-BuddySchedule $Root
                    if ($item) {
                        $confirm = (Read-Host "Delete '$($item.name)'? (y/N)").Trim()
                        if ($confirm -match '^(?i)y(es)?$') {
                            $null = Invoke-BuddyOpenCodeApi $Root 'DELETE' ("/api/experimental/automation/" + $item.id)
                            Write-Host 'Deleted the scheduled check-in.'
                        } else { Write-Host 'Nothing was deleted.' }
                    }
                }
                default { Write-Host 'Pick a number from 1 to 6.' }
            }
        } catch {
            Write-Host "Could not do that: $($_.Exception.Message)"
        }
    }
}

function Invoke-BuddyScheduleAction {
    param([string]$Root = '', [string]$ConfigDir = '', [string]$AppDir = '', [string]$Extra = '', [string]$Confirm = '', [bool]$ServerSetup = $false)
    switch (([string]$Extra).ToLowerInvariant()) {
        'list' { Show-BuddyScheduleList $Root; return 0 }
        'add' { Add-BuddyScheduledCheckIn $Root; return 0 }
        default { Invoke-BuddyScheduleMenu -Root $Root -ConfigDir $ConfigDir -AppDir $AppDir -ServerSetup $ServerSetup; return 0 }
    }
}
