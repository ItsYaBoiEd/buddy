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

function Get-BuddyModelLabel([string]$BaseUrl) {
    if ($BaseUrl -match '(?i)openrouter\.ai') { return 'Fast & free (OpenRouter) - picks a free model for you; good for quick questions' }
    if ($BaseUrl -match '(?i)dl\.new') { return 'Fast & free (DeepSeek) - good for quick questions and long free use' }
    if ($BaseUrl -match '(?i)generativelanguage\.googleapis\.com') { return 'Clear explainer (Gemini) - better when you want things broken down' }
    if ($BaseUrl -match '(?i)api\.groq\.com') { return 'Super fast (Groq) - short answers on the free plan' }
    if ($BaseUrl -match '(?i)requesty\.ai') { return 'Free models (Requesty) - 200 requests a day' }
    if ($BaseUrl -match '(?i)kado\.so') { return 'Big free allowance (Kado) - 25M invite tokens, ad-supported' }
    if ($BaseUrl -match '(?i)refuseless\.com') { return 'More requests (Refuseless, paid) - cheap per use' }
    return 'Custom provider'
}

function Get-BuddyPresets([string]$AppDir) {
    $file = [IO.Path]::Combine($AppDir, 'profile', 'providers.json')
    if (-not [IO.File]::Exists($file)) { return @() }
    try {
        $parsed = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($file))
        if ($null -eq $parsed) { return @() }
        return @($parsed)
    } catch { return @() }
}

function Get-BuddyUseCases([string]$AppDir) {
    $file = [IO.Path]::Combine($AppDir, 'profile', 'use-cases.json')
    $cases = @()
    if ([IO.File]::Exists($file)) {
        try {
            $parsed = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($file))
            if ($null -ne $parsed) { $cases = @($parsed) }
        } catch { $cases = @() }
    }
    if (-not $cases.Count) {
        $cases = @([pscustomobject]@{
            id = 'everyday'; name = 'Everyday tasks'
            prompt = 'Help with everyday tasks in plain language, giving simple doable steps.'
            examples = @('Summarize this page: <paste a link>', 'Help me write a short email.', 'Explain something simply: <topic>')
        })
    }
    return $cases
}

function Get-BuddyUseCase([string]$AppDir, [string]$Id) {
    $cases = @(Get-BuddyUseCases $AppDir)
    if ($Id) {
        foreach ($case in $cases) { if ([string]$case.id -ieq $Id) { return $case } }
    }
    foreach ($case in $cases) { if ([string]$case.id -ieq 'everyday') { return $case } }
    return $cases[0]
}

function Get-BuddyStyleCommand([string]$Id) {
    switch ([string]$Id) {
        'writing' { return 'writer' }
        'coding' { return 'coder' }
        'research' { return 'research' }
        'learning' { return 'learn' }
        'everyday' { return 'everyday' }
        default { return 'everyday' }
    }
}

function Get-BuddyPersonaText([string]$AppDir, [string]$Id) {
    $case = Get-BuddyUseCase $AppDir $Id
    $name = ([string]$case.name).ToLowerInvariant()
    $lines = @(
        '# What this person mainly wants help with',
        "The user mostly uses buddy for $name. $($case.prompt)",
        'Let that shape your examples and suggestions, but still help with anything else they ask.'
    )
    return (($lines -join "`n") + "`n")
}

function Set-BuddyInstructions([string]$ConfigDir) {
    $configFile = [IO.Path]::Combine($ConfigDir, 'opencode.json')
    if (-not [IO.File]::Exists($configFile)) { return }
    try {
        $config = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($configFile))
        $names = [Collections.Generic.List[string]]::new()
        foreach ($name in 'level.md', 'persona.md', 'style.md', 'notes.md') {
            if ([IO.File]::Exists([IO.Path]::Combine($ConfigDir, $name))) { $names.Add($name) }
        }
        $config | Add-Member -NotePropertyName instructions -NotePropertyValue ([string[]]$names.ToArray()) -Force
        [IO.File]::WriteAllText($configFile, (ConvertTo-Json $config -Depth 10), (New-Object Text.UTF8Encoding($false)))
    } catch {}
}

function Get-BuddyCompactionConfig([string]$ConfigDir) {
    $result = @{ Present = $false; Auto = $true; Buffer = $null; Background = $null; KeepTokens = $null }
    $file = [IO.Path]::Combine($ConfigDir, 'opencode.json')
    if (-not [IO.File]::Exists($file)) { return $result }
    try {
        $config = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($file))
        if ($config.PSObject.Properties['compaction'] -and $config.compaction) {
            $result.Present = $true
            $compaction = $config.compaction
            if ($compaction.PSObject.Properties['auto'] -and $null -ne $compaction.auto) { $result.Auto = [bool]$compaction.auto }
            if ($compaction.PSObject.Properties['buffer'] -and $null -ne $compaction.buffer) { $result.Buffer = $compaction.buffer }
            if ($compaction.PSObject.Properties['background'] -and $null -ne $compaction.background) { $result.Background = [bool]$compaction.background }
            if ($compaction.PSObject.Properties['keep'] -and $compaction.keep -and $compaction.keep.PSObject.Properties['tokens']) {
                $result.KeepTokens = [int]$compaction.keep.tokens
            }
        }
    } catch {}
    return $result
}

function Get-BuddyCompactionLabel($Compaction) {
    if ($null -eq $Compaction) { return 'on - default (when the chat nears the top of the model window)' }
    if ($Compaction.ContainsKey('Auto') -and -not $Compaction.Auto) { return 'off' }
    $buffer = if ($Compaction.ContainsKey('Buffer')) { $Compaction.Buffer } else { $null }
    if ($null -ne $buffer -and [string]$buffer -ne '') {
        $text = [string]$buffer
        if ($text -match '^([0-9]+(?:\.[0-9]+)?)%$') {
            $room = [double]$Matches[1]
            $full = [Math]::Round(100 - $room, 0)
            return "on - compacts when the chat is about $full% full ($text of the model's window kept free)"
        }
        return "on - compacts when fewer than $text tokens of room are left in the model's window"
    }
    return 'on - default (when the chat nears the top of the model window)'
}

function Get-BuddyHandoffLabel([string]$Root) {
    $settings = Read-BuddySettings $Root
    $has = $settings.Contains('handoffAfter') -and $null -ne $settings['handoffAfter'] -and [string]$settings['handoffAfter'] -ne ''
    $count = if ($has) { [int]$settings['handoffAfter'] } else { 2 }
    if ($count -le 0) { return @{ Count = 0; Text = 'off'; IsDefault = $false } }
    $isDefault = (-not $has) -or ($count -eq 2)
    $text = if ($count -eq 1) { 'after 1 compaction' } else { "after $count compactions" }
    if ($isDefault) { $text += ' (default)' }
    return @{ Count = $count; Text = $text; IsDefault = $isDefault }
}

function Get-BuddyNotesPath([string]$Root) {
    return [IO.Path]::Combine($Root, 'home', 'notes.json')
}

function Read-BuddyNotes([string]$Root) {
    $path = Get-BuddyNotesPath $Root
    if (-not [IO.File]::Exists($path)) { return @() }
    try {
        $parsed = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($path))
        $notes = @()
        foreach ($item in @($parsed)) {
            if ($null -eq $item) { continue }
            if ($item -is [string]) { $notes += [pscustomobject]@{ text = [string]$item; added = '' } }
            elseif ($item.PSObject.Properties['text']) { $notes += $item }
        }
        return $notes
    } catch { return @() }
}

function Save-BuddyNotes([string]$Root, [string]$ConfigDir, $Notes) {
    $utf8 = New-Object Text.UTF8Encoding($false)
    $path = Get-BuddyNotesPath $Root
    $dir = [IO.Path]::GetDirectoryName($path)
    if (-not [IO.Directory]::Exists($dir)) { $null = [IO.Directory]::CreateDirectory($dir) }
    $items = @($Notes)
    if ($items.Count -eq 0) {
        [IO.File]::WriteAllText($path, '[]', $utf8)
        $notesFile = [IO.Path]::Combine($ConfigDir, 'notes.md')
        if ([IO.File]::Exists($notesFile)) { [IO.File]::Delete($notesFile) }
        Set-BuddyInstructions $ConfigDir
        return
    }
    [IO.File]::WriteAllText($path, (ConvertTo-Json -InputObject @($items) -Depth 5), $utf8)
    if (-not [IO.Directory]::Exists($ConfigDir)) { $null = [IO.Directory]::CreateDirectory($ConfigDir) }
    $lines = @('Things the user asked you to remember. Use them when relevant, and do not read them out unless asked:', '')
    foreach ($note in $items) { $lines += "- $([string]$note.text)" }
    [IO.File]::WriteAllText([IO.Path]::Combine($ConfigDir, 'notes.md'), (($lines -join "`n") + "`n"), $utf8)
    Set-BuddyInstructions $ConfigDir
}

function Get-BuddySimpleStyleText {
    $lines = @(
        'The user turned on "Explain it like I''m new" mode.',
        '- Keep answers short and use everyday words. Avoid jargon; if a term is needed, explain it in one plain sentence.',
        '- Lead with the simplest useful answer. For anything practical, use a few short numbered steps in order.',
        '- If an answer is still long or complicated, offer to break it into smaller steps or give an even simpler version.'
    )
    return (($lines -join "`n") + "`n")
}

function Test-BuddyTcpPort([int]$Port, [int]$TimeoutMs = 400) {
    if ($Port -le 0 -or $Port -gt 65535) { return $false }
    $client = $null
    try {
        $client = New-Object Net.Sockets.TcpClient
        $task = $client.ConnectAsync('127.0.0.1', $Port)
        if (-not $task.Wait($TimeoutMs)) { return $false }
        return $client.Connected
    } catch {
        return $false
    } finally {
        if ($client) { try { $client.Close() } catch {} }
    }
}

function Get-BuddyPhoneStatus([string]$Root) {
    $homeDir = [IO.Path]::Combine($Root, 'home')
    $offline = 'Phone offline - click for new link'
    $online = 'Phone buddy is on - click for a new link'
    if (-not [IO.File]::Exists([IO.Path]::Combine($homeDir, 'phone.json'))) {
        return @{ On = $false; Listening = $false; Port = 0; Text = $offline }
    }
    $port = 0
    $candidates = @(
        [IO.Path]::Combine($homeDir, 'state', 'opencode', 'service.json'),
        [IO.Path]::Combine($homeDir, 'config', 'opencode', 'service.json')
    )
    foreach ($file in $candidates) {
        if (-not [IO.File]::Exists($file)) { continue }
        try {
            $json = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($file))
            if ($json.PSObject.Properties['url'] -and [string]$json.url) {
                $uri = $null
                if ([Uri]::TryCreate([string]$json.url, [UriKind]::Absolute, [ref]$uri) -and $uri.Port -gt 0) { $port = $uri.Port; break }
            }
            if ($json.PSObject.Properties['port'] -and [int]$json.port -gt 0) { $port = [int]$json.port; break }
        } catch {}
    }
    # opencode's default background service port when nothing is saved yet.
    if ($port -le 0) { $port = 49374 }
    if (Test-BuddyTcpPort $port) {
        return @{ On = $true; Listening = $true; Port = $port; Text = $online }
    }
    return @{ On = $true; Listening = $false; Port = $port; Text = $offline }
}

function Get-BuddyUsageCache([string]$Root) {
    $path = [IO.Path]::Combine($Root, 'home', 'state', 'opencode', 'buddy-usage.json')
    if (-not [IO.File]::Exists($path)) { return $null }
    try {
        $json = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($path))
        $result = @{}
        foreach ($property in $json.PSObject.Properties) { $result[$property.Name] = $property.Value }
        return $result
    } catch { return $null }
}

function Test-BuddyInteractive {
    if ($env:BUDDY_TEST_INTERACTIVE -eq '1') { return $true }
    if ($env:BUDDY_TEST_CAPTURE -or $env:BUDDY_NONINTERACTIVE) { return $false }
    try { return -not [Console]::IsInputRedirected } catch { return $false }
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

function Get-BuddyLocalVersion([string]$Root) {
    $file = [IO.Path]::Combine($Root, 'app', 'version.txt')
    if ([IO.File]::Exists($file)) { return ([IO.File]::ReadAllText($file)).Trim() }
    return '0.14.0'
}

function Get-BuddyLatestVersion([string]$Root, [switch]$Force) {
    if ($env:BUDDY_DISABLE_UPDATE_CHECK) { return '' }
    $cacheFile = [IO.Path]::Combine($Root, 'home', 'update-check.json')
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    if (-not $Force -and [IO.File]::Exists($cacheFile)) {
        try {
            $cache = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($cacheFile))
            if ($cache.latest -and ([long]$cache.checked -gt ($now - 86400))) { return [string]$cache.latest }
        } catch {}
    }
    $latest = ''
    try {
        $headers = @{ 'User-Agent' = 'buddy-update-check' }
        $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/ItsYaBoiEd/buddy/releases/latest' -Headers $headers -TimeoutSec 4
        if ($release.tag_name) { $latest = ([string]$release.tag_name).TrimStart('v') }
    } catch { return '' }
    if ($latest) {
        try {
            $dir = [IO.Path]::GetDirectoryName($cacheFile)
            if (-not [IO.Directory]::Exists($dir)) { $null = [IO.Directory]::CreateDirectory($dir) }
            [IO.File]::WriteAllText($cacheFile, (ConvertTo-Json @{ checked = $now; latest = $latest }))
        } catch {}
    }
    return $latest
}

function Compare-BuddyVersions([string]$A, [string]$B) {
    try { return ([version]$A).CompareTo([version]$B) } catch { return 0 }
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
    if ($IsLinux -or $env:BUDDY_TEST_LINUX -eq '1') { return }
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
