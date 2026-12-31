# Core settings, sessions, retention, update checks and autostart helpers.
# Persona, notes, compaction and status helpers live in features.ps1.
. (Join-Path $PSScriptRoot 'logging.ps1')
. (Join-Path $PSScriptRoot 'features.ps1')

function Get-BuddyRoot([string]$Root) {
    if ($Root) { return [IO.Path]::GetFullPath($Root).TrimEnd('\', '/') }
    if ($env:BUDDY_HOME) { return [IO.Path]::GetFullPath($env:BUDDY_HOME).TrimEnd('\', '/') }
    $server = $IsLinux -or $IsMacOS -or $env:BUDDY_TEST_LINUX -eq '1' -or $env:BUDDY_TEST_MACOS -eq '1'
    if ($server) {
        $dataDir = if ($env:XDG_DATA_HOME) { $env:XDG_DATA_HOME } else { [IO.Path]::Combine($env:HOME, '.local', 'share') }
        return [IO.Path]::Combine($dataDir, 'buddy')
    }
    return [IO.Path]::Combine($env:LOCALAPPDATA, 'buddy')
}

function Initialize-BuddyRuntimeEnv([string]$Root) {
    $server = $IsLinux -or $IsMacOS -or $env:BUDDY_TEST_LINUX -eq '1' -or $env:BUDDY_TEST_MACOS -eq '1'
    $homeDir = [IO.Path]::Combine($Root, 'home')
    $configDir = [IO.Path]::Combine($homeDir, 'config', 'opencode')
    # Helper commands must not inherit the user's own OpenCode environment.
    foreach ($name in 'OPENCODE_CONFIG_CONTENT', 'OPENCODE_CONFIG_DIR', 'OPENCODE_DB', 'OPENCODE_TEST_HOME', 'OPENCODE_PASSWORD', 'BUDDY_API_KEY', 'BUDDY_KEENABLE_KEY') {
        Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue
    }
    foreach ($item in @(Get-ChildItem Env:)) {
        if ($item.Name -like 'OPENCODE_SERVER*') { Remove-Item -LiteralPath "Env:$($item.Name)" -ErrorAction SilentlyContinue }
    }
    $env:OPENCODE_CONFIG = [IO.Path]::Combine($Root, 'app', 'search.json')
    $env:XDG_CONFIG_HOME = [IO.Path]::Combine($homeDir, 'config')
    $env:XDG_DATA_HOME = [IO.Path]::Combine($homeDir, 'data')
    $env:XDG_CACHE_HOME = [IO.Path]::Combine($homeDir, 'cache')
    $env:XDG_STATE_HOME = [IO.Path]::Combine($homeDir, 'state')
    $env:OPENCODE_CONFIG_PROJECT_DISABLE = '1'
    $env:OPENCODE_DISABLE_CLAUDE_CODE = '1'
    $env:OPENCODE_DISABLE_AUTOUPDATE = '1'
    $env:OPENCODE_DISABLE_FREE_MODELS = '1'
    if ($server) { $env:TMPDIR = [IO.Path]::Combine($homeDir, 'tmp') }
    else { $env:TEMP = [IO.Path]::Combine($homeDir, 'tmp'); $env:TMP = $env:TEMP }
    New-BuddyPrivateDirectory $Root
    New-BuddyPrivateDirectory $homeDir
    foreach ($dir in $configDir, $env:XDG_DATA_HOME, $env:XDG_CACHE_HOME, $env:XDG_STATE_HOME, $env:TMPDIR, $env:TEMP, [IO.Path]::Combine($Root, 'work')) {
        if ($dir) { New-BuddyPrivateDirectory $dir }
    }
    return $configDir
}

function Get-BuddySettingsPath([string]$Root) {
    return [IO.Path]::Combine($Root, 'home', 'buddy-settings.json')
}

function Read-BuddySettings([string]$Root) {
    $settings = [ordered]@{}
    $path = Get-BuddySettingsPath $Root
    if ([IO.File]::Exists($path)) {
        try {
            $json = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($path))
            foreach ($property in $json.PSObject.Properties) { $settings[$property.Name] = $property.Value }
        } catch {
            Write-BuddyCatch -Context "reading buddy settings $path" -ErrorRecord $_
        }
    }
    return $settings
}

function Save-BuddySettings([string]$Root, $Settings) {
    $path = Get-BuddySettingsPath $Root
    $dir = [IO.Path]::GetDirectoryName($path)
    New-BuddyPrivateDirectory $Root
    if ($dir) { New-BuddyPrivateDirectory $dir }
    if ([IO.File]::Exists($path)) {
        $valid = $false
        try { $null = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($path)); $valid = $true } catch {
            Write-BuddyCatch -Context "reading settings $path before saving" -ErrorRecord $_ -Level 'DEBUG'
        }
        if (-not $valid) { $null = Backup-BuddyBrokenFile $path }
    }
    [IO.File]::WriteAllText($path, ($Settings | ConvertTo-Json), (New-Object Text.UTF8Encoding($false)))
    Set-BuddyPrivateFile $path
}

function Get-BuddyRetentionLabel([string]$Value) {
    switch ([string]$Value) {
        '7' { return 'clear chats older than 7 days automatically' }
        '30' { return 'clear chats older than 30 days automatically' }
        'close' { return 'clear chats every time buddy closes' }
        default { return 'keep chats until I clear them' }
    }
}

function Get-BuddyRuntimeExe([string]$Root) {
    $server = $IsLinux -or $IsMacOS -or $env:BUDDY_TEST_LINUX -eq '1' -or $env:BUDDY_TEST_MACOS -eq '1'
    return [IO.Path]::Combine($Root, 'runtime', $(if ($server) { 'opencode' } else { 'opencode.exe' }))
}

function Stop-BuddyInteractiveClient([string]$Root) {
    # Keep one interactive buddy window open on Windows: close any earlier TUI client for this install.
    # The shared background service (serve --service) is left alone.
    $exe = Get-BuddyRuntimeExe $Root
    $work = [IO.Path]::Combine($Root, 'work')
    $stopped = 0
    try {
        Get-CimInstance Win32_Process -Filter "Name='opencode.exe'" -ErrorAction SilentlyContinue | Where-Object {
            $_.ProcessId -ne $PID -and $_.CommandLine -and
            $_.CommandLine.IndexOf($exe, [StringComparison]::OrdinalIgnoreCase) -ge 0 -and
            $_.CommandLine.IndexOf($work, [StringComparison]::OrdinalIgnoreCase) -ge 0 -and
            $_.CommandLine -notmatch '(?i)--service|\bserve\b|\bservice\s+(start|stop)'
        } | ForEach-Object {
            try {
                Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
                $stopped++
            } catch {
                Write-BuddyCatch -Context "closing earlier buddy window process $($_.ProcessId)" -ErrorRecord $_ -Root $Root
            }
        }
    } catch {
        Write-BuddyCatch -Context 'looking for an earlier buddy window' -ErrorRecord $_ -Root $Root
    }
    return $stopped
}

function Stop-BuddyTrayHelperWindow([string]$Root) {
    # Close the one helper window the tray opened last time before opening another.
    $pidFile = [IO.Path]::Combine($Root, 'home', 'tmp', 'tray-helper.pid')
    if (-not [IO.File]::Exists($pidFile)) { return $false }
    $killed = $false
    try {
        $text = ([IO.File]::ReadAllText($pidFile)).Trim()
        $oldPid = 0
        if ([int]::TryParse($text, [ref]$oldPid) -and $oldPid -gt 0 -and $oldPid -ne $PID) {
            $process = Get-CimInstance Win32_Process -Filter "ProcessId=$oldPid" -ErrorAction SilentlyContinue
            if ($process -and $process.Name -match '^(powershell|pwsh)\.exe$' -and $process.CommandLine -and $process.CommandLine -match '(?i)-EncodedCommand|-File\s') {
                $null = & taskkill.exe /PID $oldPid /T /F 2>$null
                $killed = $true
            }
        }
    } catch {
        Write-BuddyCatch -Context 'stopping the previous tray helper window' -ErrorRecord $_ -Root $Root
    } finally {
        try { [IO.File]::Delete($pidFile) } catch {
            Write-BuddyCatch -Context "deleting tray helper pid file $pidFile" -ErrorRecord $_ -Root $Root -Level 'DEBUG'
        }
    }
    return $killed
}

function Invoke-BuddyOpenCode([string]$Root, [string[]]$Arguments) {
    $exe = Get-BuddyRuntimeExe $Root
    if (-not [IO.File]::Exists($exe)) { return @{ Code = 1; Output = @() } }
    $work = [IO.Path]::Combine($Root, 'work')
    if (-not [IO.Directory]::Exists($work)) { $null = [IO.Directory]::CreateDirectory($work) }
    Push-Location -LiteralPath $work
    $saved = $ErrorActionPreference
    $savedPwd = $env:PWD
    try {
        $env:PWD = $work
        $ErrorActionPreference = 'Continue'
        $output = & $exe @Arguments 2>$null
        $code = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $saved
        if ($null -eq $savedPwd) { Remove-Item Env:PWD -ErrorAction SilentlyContinue } else { $env:PWD = $savedPwd }
        Pop-Location
    }
    return @{ Code = $code; Output = @($output) }
}

function Get-BuddySessions([string]$Root) {
    # A temporary server lets this work even before the shared service is started.
    $result = Invoke-BuddyOpenCode $Root @('session', 'list', '--standalone', '--format', 'json')
    if ($result.Code -ne 0) { return @() }
    $text = ($result.Output -join "`n").Trim()
    if (-not $text) { return @() }
    try { $parsed = ConvertFrom-Json -InputObject $text } catch {
        Write-BuddyCatch -Context 'reading the chat session list' -ErrorRecord $_
        return @()
    }
    if ($null -eq $parsed) { return @() }
    return @($parsed)
}

function Get-BuddySessionTimestamp($Session) {
    $value = 0
    if ($Session.PSObject.Properties['updated']) { $value = [long]$Session.updated }
    elseif ($Session.PSObject.Properties['created']) { $value = [long]$Session.created }
    return $value
}

function Select-BuddySessionsToClear($Sessions, [int]$Days = 0, [switch]$All) {
    if ($All) { return @($Sessions) }
    if ($Days -le 0) { return @() }
    $cutoff = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() - ([long]$Days * 86400000)
    $selected = @()
    foreach ($session in $Sessions) {
        $stamp = Get-BuddySessionTimestamp $session
        if ($stamp -gt 0 -and $stamp -lt $cutoff) { $selected += $session }
    }
    return $selected
}

function Clear-BuddySessions([string]$Root, $Sessions) {
    $deleted = 0
    foreach ($session in @($Sessions)) {
        if (-not $session.id) { continue }
        $result = Invoke-BuddyOpenCode $Root @('session', 'delete', '--standalone', ([string]$session.id))
        if ($result.Code -eq 0) { $deleted++ }
    }
    return $deleted
}

function Invoke-BuddyRetention([string]$Root, [string]$Stage) {
    $settings = Read-BuddySettings $Root
    $retention = if ($settings.Contains('retention') -and $settings.retention) { [string]$settings.retention } else { 'keep' }
    if ($Stage -eq 'before') {
        if ($retention -eq '7') { $sessions = Get-BuddySessions $Root; $null = Clear-BuddySessions $Root (Select-BuddySessionsToClear $sessions -Days 7) }
        elseif ($retention -eq '30') { $sessions = Get-BuddySessions $Root; $null = Clear-BuddySessions $Root (Select-BuddySessionsToClear $sessions -Days 30) }
    } elseif ($Stage -eq 'after' -and $retention -eq 'close') {
        $sessions = Get-BuddySessions $Root
        $null = Clear-BuddySessions $Root $sessions
    }
}

function Get-BuddyLocalVersion([string]$Root) {
    $file = [IO.Path]::Combine($Root, 'app', 'version.txt')
    if ([IO.File]::Exists($file)) { return ([IO.File]::ReadAllText($file)).Trim() }
    return '0.16.5'
}

function Get-BuddyLatestVersion([string]$Root, [switch]$Force) {
    if ($env:BUDDY_DISABLE_UPDATE_CHECK) { return '' }
    $cacheFile = [IO.Path]::Combine($Root, 'home', 'update-check.json')
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    if (-not $Force -and [IO.File]::Exists($cacheFile)) {
        try {
            $cache = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($cacheFile))
            if ($cache.latest -and ([long]$cache.checked -gt ($now - 86400))) { return [string]$cache.latest }
        } catch {
            Write-BuddyCatch -Context "reading update-check cache $cacheFile" -ErrorRecord $_ -Level 'DEBUG'
        }
    }
    $latest = ''
    try {
        $headers = @{ 'User-Agent' = 'buddy-update-check' }
        $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/ItsYaBoiEd/buddy/releases/latest' -Headers $headers -TimeoutSec 4
        if ($release.tag_name) { $latest = ([string]$release.tag_name).TrimStart('v') }
    } catch {
        Write-BuddyCatch -Context 'checking GitHub for the latest buddy release' -ErrorRecord $_ -Level 'DEBUG'
        return ''
    }
    if ($latest) {
        try {
            $dir = [IO.Path]::GetDirectoryName($cacheFile)
            if (-not [IO.Directory]::Exists($dir)) { $null = [IO.Directory]::CreateDirectory($dir) }
            [IO.File]::WriteAllText($cacheFile, (ConvertTo-Json @{ checked = $now; latest = $latest }))
        } catch {
            Write-BuddyCatch -Context "writing update-check cache $cacheFile" -ErrorRecord $_
        }
    }
    return $latest
}

function Compare-BuddyVersions([string]$A, [string]$B) {
    try { return ([version]$A).CompareTo([version]$B) } catch {
        Write-BuddyCatch -Context "comparing versions '$A' and '$B'" -ErrorRecord $_
        return 0
    }
}

function Get-BuddyUpdateNotice([string]$Root) {
    if ($env:BUDDY_TEST_CAPTURE -or $env:BUDDY_DISABLE_UPDATE_CHECK) { return '' }
    $local = Get-BuddyLocalVersion $Root
    $latest = Get-BuddyLatestVersion $Root
    if ($latest -and (Compare-BuddyVersions $latest $local) -gt 0) {
        return "A newer buddy is available (v$latest; you have v$local). Run the install line again to update; chats and settings are kept."
    }
    return ''
}

function Set-BuddyTrayAutostart([string]$Root, [bool]$Enabled) {
    if ($IsLinux -or $IsMacOS -or $env:BUDDY_TEST_LINUX -eq '1' -or $env:BUDDY_TEST_MACOS -eq '1') { return }
    $startup = $env:BUDDY_TEST_STARTUP_DIR
    if (-not $startup) { $startup = [Environment]::GetFolderPath('Startup') }
    if (-not $startup) { return }
    $link = [IO.Path]::Combine($startup, 'buddy tray.lnk')
    if ($Enabled) {
        if (-not [IO.Directory]::Exists($startup)) { $null = [IO.Directory]::CreateDirectory($startup) }
        $shell = New-Object -ComObject WScript.Shell
        $shortcut = $shell.CreateShortcut($link)
        $shortcut.TargetPath = [IO.Path]::Combine($env:SystemRoot, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe')
        $shortcut.Arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + [IO.Path]::Combine($Root, 'app', 'tray.ps1') + '"'
        $shortcut.WorkingDirectory = [IO.Path]::Combine($Root, 'app')
        $shortcut.Description = 'buddy tray status'
        $shortcut.Save()
    } elseif ([IO.File]::Exists($link)) {
        [IO.File]::Delete($link)
    }
}

function Get-BuddyServiceScriptPath([string]$Root) {
    return [IO.Path]::Combine($Root, 'home', 'start-service.sh')
}

function Write-BuddyServiceScript([string]$Root) {
    $utf8 = New-Object Text.UTF8Encoding($false)
    $homeDir = [IO.Path]::Combine($Root, 'home')
    $scriptPath = Get-BuddyServiceScriptPath $Root
    $quote = { param([string]$Value) return "'" + $Value.Replace("'", "'\''") + "'" }
    $work = [IO.Path]::Combine($Root, 'work')
    $qRoot = & $quote $Root
    $qConfig = & $quote ([IO.Path]::Combine($homeDir, 'config'))
    $qData = & $quote ([IO.Path]::Combine($homeDir, 'data'))
    $qCache = & $quote ([IO.Path]::Combine($homeDir, 'cache'))
    $qState = & $quote ([IO.Path]::Combine($homeDir, 'state'))
    $qTmp = & $quote ([IO.Path]::Combine($homeDir, 'tmp'))
    $qSearch = & $quote ([IO.Path]::Combine($Root, 'app', 'search.json'))
    $qWork = & $quote $work
    $qExe = & $quote ([IO.Path]::Combine($Root, 'runtime', 'opencode'))
    $lines = @(
        '#!/bin/sh',
        'umask 077',
        ('export BUDDY_HOME=' + $qRoot),
        ('export XDG_CONFIG_HOME=' + $qConfig),
        ('export XDG_DATA_HOME=' + $qData),
        ('export XDG_CACHE_HOME=' + $qCache),
        ('export XDG_STATE_HOME=' + $qState),
        ('export TMPDIR=' + $qTmp),
        ('export OPENCODE_CONFIG=' + $qSearch),
        'export OPENCODE_CONFIG_PROJECT_DISABLE=1',
        'export OPENCODE_DISABLE_CLAUDE_CODE=1',
        'export OPENCODE_DISABLE_AUTOUPDATE=1',
        'export OPENCODE_DISABLE_FREE_MODELS=1',
        ('mkdir -p "$XDG_CONFIG_HOME/opencode" "$XDG_DATA_HOME" "$XDG_CACHE_HOME" "$XDG_STATE_HOME" "$TMPDIR" ' + $qWork),
        ('cd ' + $qWork),
        ('exec ' + $qExe + ' serve --service')
    )
    $text = ($lines -join "`n") + "`n"
    $dir = [IO.Path]::GetDirectoryName($scriptPath)
    if (-not [IO.Directory]::Exists($dir)) { $null = [IO.Directory]::CreateDirectory($dir) }
    $existing = ''
    if ([IO.File]::Exists($scriptPath)) {
        try { $existing = [IO.File]::ReadAllText($scriptPath) } catch {
            Write-BuddyCatch -Context "reading $scriptPath" -ErrorRecord $_ -Root $Root -Level 'DEBUG'
        }
    }
    if ($existing -cne $text) { [IO.File]::WriteAllText($scriptPath, $text, $utf8) }
    if ($IsLinux -or $IsMacOS) {
        try { & chmod 700 $scriptPath } catch {
            Write-BuddyCatch -Context "making $scriptPath executable" -ErrorRecord $_ -Root $Root
        }
    }
    return $scriptPath
}

function Set-BuddySystemdAutostart([string]$Root, [bool]$Enabled) {
    $utf8 = New-Object Text.UTF8Encoding($false)
    $unitDir = if ($env:BUDDY_TEST_SYSTEMD_DIR) { $env:BUDDY_TEST_SYSTEMD_DIR } else { [IO.Path]::Combine($HOME, '.config', 'systemd', 'user') }
    $unitPath = [IO.Path]::Combine($unitDir, 'buddy.service')
    $realSystemd = $IsLinux -and $env:BUDDY_TEST_LINUX -ne '1'
    if (-not $Enabled) {
        if ($realSystemd) {
            try { & systemctl --user disable --now buddy.service *> $null } catch {
                Write-BuddyCatch -Context 'disabling the systemd user service for buddy' -ErrorRecord $_ -Root $Root
            }
        }
        if ([IO.File]::Exists($unitPath)) {
            try { [IO.File]::Delete($unitPath) } catch {
                Write-BuddyCatch -Context "deleting $unitPath" -ErrorRecord $_ -Root $Root
            }
        }
        if ($realSystemd) {
            try { & systemctl --user daemon-reload *> $null } catch {
                Write-BuddyCatch -Context 'reloading systemd units after removing buddy.service' -ErrorRecord $_ -Root $Root
            }
        }
        return
    }
    $scriptPath = Write-BuddyServiceScript $Root
    if (-not [IO.Directory]::Exists($unitDir)) { $null = [IO.Directory]::CreateDirectory($unitDir) }
    $unitScript = $scriptPath.Replace('%', '%%').Replace('"', '\"')
    $unit = @(
        '[Unit]',
        'Description=buddy background service (phone and scheduled check-ins)',
        'After=network-online.target',
        'Wants=network-online.target',
        '',
        '[Service]',
        'Type=simple',
        "ExecStart=/bin/sh `"$unitScript`"",
        'Restart=on-failure',
        'RestartSec=5',
        '',
        '[Install]',
        'WantedBy=default.target'
    ) -join "`n"
    [IO.File]::WriteAllText($unitPath, $unit + "`n", $utf8)
    if ($realSystemd) {
        try {
            $exe = [IO.Path]::Combine($Root, 'runtime', 'opencode')
            if ([IO.File]::Exists($exe)) { & $exe service stop *> $null }
            & systemctl --user daemon-reload *> $null
            $reload = $LASTEXITCODE
            & systemctl --user enable --now buddy.service *> $null
            $enable = $LASTEXITCODE
            if ($reload -ne 0 -or $enable -ne 0) {
                Write-BuddyLog -Message "enabling buddy.service failed (daemon-reload $reload, enable $enable)" -Level 'WARN' -Root $Root
                Write-Host 'Could not start the systemd user service now. Run: systemctl --user enable --now buddy.service'
                if ([IO.File]::Exists($exe)) { & $exe service start *> $null }
            }
            $lingerUser = if ($env:USER) { $env:USER } else { [Environment]::UserName }
            & loginctl enable-linger $lingerUser *> $null
            if ($LASTEXITCODE -ne 0) {
                Write-BuddyLog -Message 'loginctl enable-linger failed; check-ins start after login until lingering is enabled' -Level 'WARN' -Root $Root
                Write-Host "To keep check-ins running after a reboot without logging in, run: sudo loginctl enable-linger $lingerUser"
            }
        } catch {
            Write-BuddyCatch -Context 'enabling the systemd user service for buddy' -ErrorRecord $_ -Root $Root
        }
    }
}

function Set-BuddyLaunchAgentAutostart([string]$Root, [bool]$Enabled) {
    $utf8 = New-Object Text.UTF8Encoding($false)
    $plistDir = if ($env:BUDDY_TEST_LAUNCHAGENTS_DIR) { $env:BUDDY_TEST_LAUNCHAGENTS_DIR } else { [IO.Path]::Combine($HOME, 'Library', 'LaunchAgents') }
    $plistPath = [IO.Path]::Combine($plistDir, 'com.buddy.background.plist')
    $realMac = $IsMacOS -and $env:BUDDY_TEST_MACOS -ne '1'
    if (-not $Enabled) {
        if ($realMac) {
            try { $uid = (& id -u).Trim(); & launchctl bootout "gui/$uid" $plistPath *> $null } catch {
                Write-BuddyCatch -Context 'unloading the buddy LaunchAgent' -ErrorRecord $_ -Root $Root
            }
        }
        if ([IO.File]::Exists($plistPath)) {
            try { [IO.File]::Delete($plistPath) } catch {
                Write-BuddyCatch -Context "deleting $plistPath" -ErrorRecord $_ -Root $Root
            }
        }
        return
    }
    $scriptPath = Write-BuddyServiceScript $Root
    if (-not [IO.Directory]::Exists($plistDir)) { $null = [IO.Directory]::CreateDirectory($plistDir) }
    $logDir = [IO.Path]::Combine($Root, 'home', 'logs')
    if (-not [IO.Directory]::Exists($logDir)) { $null = [IO.Directory]::CreateDirectory($logDir) }
    $logFile = [IO.Path]::Combine($logDir, 'schedule-service.log')
    $escape = { param([string]$Value) [Security.SecurityElement]::Escape($Value) }
    $plist = @(
        '<?xml version="1.0" encoding="UTF-8"?>',
        '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">',
        '<plist version="1.0">',
        '<dict>',
        '  <key>Label</key><string>com.buddy.background</string>',
        '  <key>ProgramArguments</key>',
        '  <array><string>/bin/sh</string><string>' + (& $escape $scriptPath) + '</string></array>',
        '  <key>RunAtLoad</key><true/>',
        '  <key>StandardOutPath</key><string>' + (& $escape $logFile) + '</string>',
        '  <key>StandardErrorPath</key><string>' + (& $escape $logFile) + '</string>',
        '</dict>',
        '</plist>'
    ) -join "`n"
    [IO.File]::WriteAllText($plistPath, $plist + "`n", $utf8)
    if ($realMac) {
        try {
            $uid = (& id -u).Trim()
            & launchctl bootout "gui/$uid" $plistPath *> $null
            & launchctl bootstrap "gui/$uid" $plistPath *> $null
            if ($LASTEXITCODE -ne 0) { Write-BuddyLog -Message "launchctl bootstrap failed with exit code $LASTEXITCODE" -Level 'WARN' -Root $Root }
        } catch {
            Write-BuddyCatch -Context 'loading the buddy LaunchAgent' -ErrorRecord $_ -Root $Root
        }
    }
}

function Set-BuddyPhoneAutostart([string]$Root, [bool]$Enabled) {
    if ($IsLinux -or $env:BUDDY_TEST_LINUX -eq '1') { Set-BuddySystemdAutostart $Root $Enabled; return }
    if ($IsMacOS -or $env:BUDDY_TEST_MACOS -eq '1') { Set-BuddyLaunchAgentAutostart $Root $Enabled; return }
    $startup = $env:BUDDY_TEST_STARTUP_DIR
    if (-not $startup) { $startup = [Environment]::GetFolderPath('Startup') }
    if (-not $startup) { return }
    $link = [IO.Path]::Combine($startup, 'Phone buddy at login.lnk')
    if ($Enabled) {
        if (-not [IO.Directory]::Exists($startup)) { $null = [IO.Directory]::CreateDirectory($startup) }
        $shell = New-Object -ComObject WScript.Shell
        $shortcut = $shell.CreateShortcut($link)
        $shortcut.TargetPath = [IO.Path]::Combine($env:SystemRoot, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe')
        $shortcut.Arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + [IO.Path]::Combine($Root, 'app', 'phone.ps1') + '" -Root "' + $Root + '" -Start'
        $shortcut.WorkingDirectory = [IO.Path]::Combine($Root, 'app')
        $shortcut.WindowStyle = 7
        $icon = [IO.Path]::Combine($Root, 'runtime', 'opencode.exe')
        if ([IO.File]::Exists($icon)) { $shortcut.IconLocation = $icon + ',0' }
        $shortcut.Description = 'Restart Phone buddy when I sign in'
        $shortcut.Save()
    } elseif ([IO.File]::Exists($link)) {
        [IO.File]::Delete($link)
    }
}
