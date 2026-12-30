[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$Action = 'show',
    [Parameter(Position = 1)][string]$Extra,
    [Parameter(Position = 2)][string]$Confirm,
    [switch]$Yes,
    [int]$Days = 0
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$serverSetup = $IsLinux -or $env:BUDDY_TEST_LINUX -eq '1'
. (Join-Path $PSScriptRoot 'secrets.ps1')
. (Join-Path $PSScriptRoot 'chatstore.ps1')
$root = Get-BuddyRoot
$configDir = Initialize-BuddyRuntimeEnv $root
Import-BuddySecretsEnv $configDir

$actionName = ([string]$Action).ToLowerInvariant()
if ($actionName -eq 'privacy') { $actionName = 'show' }
if ($Extra -ieq 'yes') { $Yes = $true }
elseif ($Extra -match '^\d+$') {
    [void][int]::TryParse($Extra, [ref]$Days)
    if ($Confirm -ieq 'yes') { $Yes = $true }
}

function Read-PrivacyChoice([string]$Prompt, [int]$Count, [int]$Default = 0) {
    if ($Default) { $Prompt += " [$Default]" }
    while ($true) {
        $answer = Read-Host $Prompt
        if ($answer -eq '' -and $Default) { return $Default }
        $number = 0
        if ([int]::TryParse($answer, [ref]$number) -and $number -ge 1 -and $number -le $Count) { return $number }
        Write-Host "Enter a number from 1 to $Count."
    }
}

function Show-PrivacySummary {
    $settings = Read-BuddySettings $root
    $retention = if ($settings.Contains('retention') -and $settings.retention) { [string]$settings.retention } else { 'keep' }
    $autostart = if ($settings.Contains('phoneAutostart') -and $settings.phoneAutostart) { $true } else { $false }
    $dpapi = Test-BuddyDpapi
    $keyProtected = [IO.Path]::Combine($configDir, 'key.dpapi')
    $keyPlain = [IO.Path]::Combine($configDir, 'key.txt')
    $searchProtected = [IO.Path]::Combine($configDir, 'keenable-key.dpapi')
    $searchPlain = [IO.Path]::Combine($configDir, 'keenable-key.txt')
    if ($dpapi) {
        if (Read-BuddyCredential $configDir 'provider') { $keyState = 'Stored in Windows Credential Manager' }
        elseif ([IO.File]::Exists($keyProtected) -or [IO.File]::Exists($keyPlain)) { $keyState = 'Saved in an older file; it moves to Windows Credential Manager on next launch or --setup' }
        else { $keyState = 'Not set (run buddy --setup)' }
        if (Read-BuddyCredential $configDir 'keenable') { $searchState = 'Stored in Windows Credential Manager' }
        elseif ([IO.File]::Exists($searchProtected) -or [IO.File]::Exists($searchPlain)) { $searchState = 'Saved in an older file; it moves to Windows Credential Manager on next launch or --setup' }
        else { $searchState = 'Not set (free public search is used)' }
    } else {
        $keyState = if ([IO.File]::Exists($keyPlain)) { 'Saved in key.txt (mode 600)' } else { 'Not set (run buddy --setup)' }
        $searchState = if ([IO.File]::Exists($searchPlain)) { 'Saved in keenable-key.txt (mode 600)' } else { 'Not set (free public search is used)' }
    }
    $phoneOn = [IO.File]::Exists([IO.Path]::Combine($root, 'home', 'phone.json'))
    $beginner = if ($settings.Contains('beginnerMode') -and $settings.beginnerMode) { $true } else { $false }
    Write-Host "buddy data folder: $root"
    Write-Host "Setup style: $(if ($beginner) { 'Beginner (simple choices)' } else { 'Advanced (all choices)' })"
    Write-Host "Chat history: $(Get-BuddyRetentionLabel $retention)"
    Write-Host "Chats are stored inside that folder on this computer. Clearing chats does not delete files buddy made in work."
    Write-Host "AI key: $keyState"
    Write-Host "Web search key: $searchState"
    Write-Host "Phone buddy: $(if ($phoneOn) { 'On (turn off with: buddy --phone off)' } else { 'Off (pair with: buddy --phone)' })"
    Write-Host "Phone buddy starts at login: $(if ($autostart) { 'Yes' } else { 'No' })"
    Write-Host ''
    Write-Host 'Other commands:'
    Write-Host '  buddy --clear-chats [days|yes]   delete chats now (asks first unless yes)'
    Write-Host '  buddy --export-chats             save sanitized copies to the exports folder'
    Write-Host '  buddy --settings                 change history retention or phone start at login'
    Write-Host '  buddy --doctor                   check buddy is healthy'
    Write-Host '  buddy --models                   list models with free options first'
    Write-Host '  buddy --upgrade                  show the easiest next paid/free option'
    Write-Host '  buddy --version                  show version and check for updates'
    Write-Host '  buddy --tray [on|off]            phone status tray icon'
}

switch ($actionName) {
    'show' {
        Show-PrivacySummary
    }
    'clear' {
        $sessions = @(Get-BuddySessions $root)
        if ($Days -le 0) { $target = @(Select-BuddySessionsToClear $sessions -All) }
        else { $target = @(Select-BuddySessionsToClear $sessions -Days $Days) }
        if ($sessions.Count -eq 0) { Write-Host 'No chats to clear.'; exit 0 }
        if ($target.Count -eq 0) { Write-Host "No chats older than $Days days."; exit 0 }
        if (-not $Yes) {
            $answer = Read-Host "Delete $($target.Count) chat(s)? This cannot be undone. (y/N)"
            if ($answer.Trim() -notin 'y', 'yes') { Write-Host 'Nothing was deleted.'; exit 0 }
        }
        $deleted = Clear-BuddySessions $root $target
        Write-Host "Cleared $deleted chat(s). Files in buddy's work folder were not touched."
    }
    'export' {
        $sessions = @(Get-BuddySessions $root)
        if ($sessions.Count -eq 0) { Write-Host 'No chats to export.'; exit 0 }
        $folder = [IO.Path]::Combine($root, 'exports')
        if (-not [IO.Directory]::Exists($folder)) { $null = [IO.Directory]::CreateDirectory($folder) }
        $count = 0
        foreach ($session in $sessions) {
            if (-not $session.id) { continue }
            $result = Invoke-BuddyOpenCode $root @('session', 'export', '--standalone', '--sanitize', ([string]$session.id))
            if ($result.Code -eq 0) {
                [IO.File]::WriteAllLines([IO.Path]::Combine($folder, ([string]$session.id + '.json')), [string[]]$result.Output)
                $count++
            }
        }
        Write-Host "Exported $count chat(s) to $folder"
    }
    'models' {
        $settings = Read-BuddySettings $root
        $currentUrl = if ($settings.Contains('baseURL')) { [string]$settings.baseURL } else { '' }
        $currentProvider = if ($settings.Contains('provider')) { [string]$settings.provider } else { '' }
        $currentModel = if ($settings.Contains('model')) { [string]$settings.model } else { '' }
        Write-Host 'Models for buddy - free options first:'
        $presets = @()
        $presetFile = Join-Path $PSScriptRoot 'profile\providers.json'
        if ([IO.File]::Exists($presetFile)) { try { $presets = @(ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($presetFile))) } catch {} }
        foreach ($preset in $presets) {
            $label = Get-BuddyModelLabel ([string]$preset.baseURL)
            $mark = if ([string]$preset.baseURL -ieq $currentUrl) { '* ' } else { '  ' }
            Write-Host "$mark$label - $($preset.name)"
        }
        if ($currentUrl -and -not ($presets | Where-Object { $_.baseURL -ieq $currentUrl })) {
            Write-Host "* $(Get-BuddyModelLabel $currentUrl) - $currentProvider ($currentModel)"
        }
        Write-Host ''
        Write-Host "Current: $currentProvider - model $currentModel"
        Write-Host 'Switch inside buddy with /models, or run buddy --setup to change provider or key.'
    }
    'upgrade' {
        Write-Host 'Want more requests or a stronger model?'
        Write-Host '1. Add another free provider: run buddy --setup and pick one (OpenRouter, dl.new, Gemini, Groq, Requesty, Kado).'
        Write-Host '2. Cheapest paid option in the preset list: Refuseless (cheap per use) - https://refuseless.com - choose Refuseless in buddy --setup.'
        Write-Host '3. Or choose Other in buddy --setup for any OpenAI-compatible service you already pay for.'
        Write-Host 'Current provider/model:'
        $settings = Read-BuddySettings $root
        if ($settings.Contains('provider')) { Write-Host "  $($settings.provider) - $($settings.model)" }
    }
    'version' {
        $local = Get-BuddyLocalVersion $root
        Write-Host "buddy $local"
        $latest = Get-BuddyLatestVersion $root -Force
        if ($latest) {
            if ((Compare-BuddyVersions $latest $local) -gt 0) {
                Write-Host "A newer version is available: v$latest. Run the install line again to update; chats and settings are kept."
            } else {
                Write-Host "You're up to date (latest release: v$latest)."
            }
        } else {
            Write-Host 'Could not check for updates right now.'
        }
    }
    'settings' {
        while ($true) {
            $settings = Read-BuddySettings $root
            $retention = if ($settings.Contains('retention') -and $settings.retention) { [string]$settings.retention } else { 'keep' }
            $autostart = if ($settings.Contains('phoneAutostart') -and $settings.phoneAutostart) { $true } else { $false }
            $beginner = if ($settings.Contains('beginnerMode')) { [bool]$settings.beginnerMode } else { $false }
            Write-Host 'Settings:'
            Write-Host "1 Chat history: $(Get-BuddyRetentionLabel $retention)"
            Write-Host "2 Phone buddy at login: $(if ($autostart) { 'yes' } else { 'no' })"
            Write-Host "3 Setup style: $(if ($beginner) { 'Beginner (simple choices)' } else { 'Advanced (all choices)' })"
            Write-Host '4 Done'
            $choice = Read-PrivacyChoice 'Choice' 4 4
            if ($choice -eq 4) { break }
            if ($choice -eq 1) {
                Write-Host '1 keep chats until I clear them (default)'
                Write-Host '2 clear chats older than 7 days automatically'
                Write-Host '3 clear chats older than 30 days automatically'
                Write-Host '4 clear chats every time buddy closes'
                $current = switch ($retention) { '7' { 2 } '30' { 3 } 'close' { 4 } default { 1 } }
                $settings['retention'] = @('keep', '7', '30', 'close')[(Read-PrivacyChoice 'Chat history' 4 $current) - 1]
                Save-BuddySettings $root $settings
                Write-Host "Chat history: $(Get-BuddyRetentionLabel $settings['retention'])"
            } elseif ($choice -eq 2) {
                $settings['phoneAutostart'] = -not $autostart
                Save-BuddySettings $root $settings
                Set-BuddyPhoneAutostart $root ([bool]$settings['phoneAutostart'])
                Write-Host "Phone buddy at login: $(if ($settings['phoneAutostart']) { 'yes' } else { 'no' })"
            } elseif ($choice -eq 3) {
                $settings['beginnerMode'] = -not $beginner
                Save-BuddySettings $root $settings
                Write-Host "Setup style: $(if ($settings['beginnerMode']) { 'Beginner (simple choices)' } else { 'Advanced (all choices)' })"
            }
        }
    }
    default {
        Write-Host 'Use: buddy --privacy | --clear-chats [days|yes] | --export-chats | --settings | --models | --upgrade | --version'
        exit 1
    }
}
exit 0
