function Get-BuddyRoot([string]$Root) {
    if ($Root) { return [IO.Path]::GetFullPath($Root).TrimEnd('\', '/') }
    if ($env:BUDDY_HOME) { return [IO.Path]::GetFullPath($env:BUDDY_HOME).TrimEnd('\', '/') }
    $server = $IsLinux -or $env:BUDDY_TEST_LINUX -eq '1'
    if ($server) {
        $dataDir = if ($env:XDG_DATA_HOME) { $env:XDG_DATA_HOME } else { [IO.Path]::Combine($env:HOME, '.local', 'share') }
        return [IO.Path]::Combine($dataDir, 'buddy')
    }
    return [IO.Path]::Combine($env:LOCALAPPDATA, 'buddy')
}

function Initialize-BuddyRuntimeEnv([string]$Root) {
    $server = $IsLinux -or $env:BUDDY_TEST_LINUX -eq '1'
    $homeDir = [IO.Path]::Combine($Root, 'home')
    $configDir = [IO.Path]::Combine($homeDir, 'config', 'opencode')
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
    foreach ($dir in $configDir, $env:XDG_DATA_HOME, $env:XDG_CACHE_HOME, $env:XDG_STATE_HOME, $env:TMPDIR, $env:TEMP, [IO.Path]::Combine($Root, 'work')) {
        if ($dir -and -not [IO.Directory]::Exists($dir)) { $null = [IO.Directory]::CreateDirectory($dir) }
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
        } catch {}
    }
    return $settings
}

function Save-BuddySettings([string]$Root, $Settings) {
    $path = Get-BuddySettingsPath $Root
    $dir = [IO.Path]::GetDirectoryName($path)
    if (-not [IO.Directory]::Exists($dir)) { $null = [IO.Directory]::CreateDirectory($dir) }
    [IO.File]::WriteAllText($path, ($Settings | ConvertTo-Json), (New-Object Text.UTF8Encoding($false)))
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
    $server = $IsLinux -or $env:BUDDY_TEST_LINUX -eq '1'
    return [IO.Path]::Combine($Root, 'runtime', $(if ($server) { 'opencode' } else { 'opencode.exe' }))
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
    try { $parsed = ConvertFrom-Json -InputObject $text } catch { return @() }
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

function Set-BuddyPhoneAutostart([string]$Root, [bool]$Enabled) {
    if ($IsLinux -or $env:BUDDY_TEST_LINUX -eq '1') { return }
    $startup = $env:BUDDY_TEST_STARTUP_DIR
    if (-not $startup) { $startup = [Environment]::GetFolderPath('Startup') }
    if (-not $startup) { return }
    $link = [IO.Path]::Combine($startup, 'Phone buddy at login.lnk')
    if ($Enabled) {
        if (-not [IO.Directory]::Exists($startup)) { $null = [IO.Directory]::CreateDirectory($startup) }
        $shell = New-Object -ComObject WScript.Shell
        $shortcut = $shell.CreateShortcut($link)
        $shortcut.TargetPath = [IO.Path]::Combine($Root, 'app', 'buddy.cmd')
        $shortcut.Arguments = '--phone start'
        $shortcut.WorkingDirectory = [IO.Path]::Combine($Root, 'app')
        $icon = [IO.Path]::Combine($Root, 'runtime', 'opencode.exe')
        if ([IO.File]::Exists($icon)) { $shortcut.IconLocation = $icon + ',0' }
        $shortcut.Description = 'Restart Phone buddy when I sign in'
        $shortcut.Save()
    } elseif ([IO.File]::Exists($link)) {
        [IO.File]::Delete($link)
    }
}
