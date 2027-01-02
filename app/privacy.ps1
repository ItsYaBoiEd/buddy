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
$serverSetup = $IsLinux -or $IsMacOS -or $env:BUDDY_TEST_LINUX -eq '1' -or $env:BUDDY_TEST_MACOS -eq '1'
. (Join-Path $PSScriptRoot 'secrets.ps1')
. (Join-Path $PSScriptRoot 'chatstore.ps1')
. (Join-Path $PSScriptRoot 'privacy-actions.ps1')
. (Join-Path $PSScriptRoot 'schedule.ps1')
. (Join-Path $PSScriptRoot 'menu.ps1')
. (Join-Path $PSScriptRoot 'hub.ps1')
$root = Get-BuddyRoot
$configDir = Initialize-BuddyRuntimeEnv $root
Import-BuddySecretsEnv $configDir

$actionName = ([string]$Action).ToLowerInvariant()
if ($actionName -eq 'privacy') { $actionName = 'show' }
if ($actionName -eq 'clear') {
    if ($Extra -ieq 'yes') {
        $Yes = $true
    } elseif ($Extra) {
        $parsedDays = 0
        if ($Extra -notmatch '^\d+$' -or -not [int]::TryParse($Extra, [ref]$parsedDays) -or $parsedDays -lt 1 -or $parsedDays -gt 36500) {
            Write-Host 'Give a number of days from 1 to 36500, or use yes to delete all chats.'
            exit 1
        }
        $Days = $parsedDays
        if ($Confirm -ieq 'yes') { $Yes = $true }
    }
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
    if (Test-BuddyFreeSetup $root) {
        $keyState = 'Not needed on the free start'
        $savedKeyExists = ($dpapi -and (Read-BuddyCredential $configDir 'provider')) -or [IO.File]::Exists($keyProtected) -or [IO.File]::Exists($keyPlain)
        if ($savedKeyExists) {
            $keyState = 'Not needed on the free start (your saved key stays stored, unused)'
        }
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
    $useCaseId = if ($settings.Contains('useCase') -and $settings.useCase) { [string]$settings.useCase } else { 'everyday' }
    $useCaseName = (Get-BuddyUseCase $PSScriptRoot $useCaseId).name
    $simple = [bool]($settings.Contains('simpleMode') -and $settings.simpleMode)
    $noteCount = @(Read-BuddyNotes $root).Count
    Write-Host "Main help with: $useCaseName"
    Write-Host "Explain it like I'm new: $(if ($simple) { 'On' } else { 'Off' })"
    Write-Host "Remembered notes: $(if ($noteCount) { "$noteCount (view: buddy --remember, remove: buddy --forget)" } else { 'none (add: buddy --remember "my project deadline is Friday")' })"
    Write-Host "Auto-compaction: $(Get-BuddyCompactionLabel (Get-BuddyCompactionConfig $configDir))"
    Write-Host "Fresh-chat handoff: $((Get-BuddyHandoffLabel $root).Text)"
    Write-Host ''
    Write-Host 'Other commands:'
    Write-Host '  buddy hub                        open the full-screen arrow-key terminal dashboard'
    Write-Host '  buddy menu                       open the numbered menu for everything below'
    Write-Host '  buddy --status                   plain-English check of limits, key and phone connection'
    Write-Host '  buddy --style <name>             change the default buddy style (writer, coder, research, learn, everyday)'
    Write-Host '  buddy --compact [80%|12000t|off] control auto-compaction and fresh-chat handoff'
    Write-Host '  buddy --schedule                 set up scheduled check-ins (e.g. every morning at 8)'
    Write-Host '  buddy --models [n]               show personality cards and switch provider/model'
    Write-Host '  buddy --examples                 starter prompts for what you want help with'
    Write-Host '  buddy --simple [on|off]          shorter, everyday, step-by-step answers'
    Write-Host '  buddy --remember "note"          save a note buddy keeps in mind on PC and phone'
    Write-Host '  buddy --forget [n|all]           remove a saved note'
    Write-Host '  buddy --clear-chats [days|yes]   delete chats now (asks first unless yes)'
    Write-Host '  buddy --export-chats             save sanitized copies to the exports folder'
    Write-Host '  buddy --settings                 change history retention or phone start at login'
    Write-Host '  buddy --doctor                   check buddy is healthy and reachable'
    Write-Host '  buddy --upgrade                  show the easiest next paid/free option'
    Write-Host '  buddy --version                  show version and check for updates'
    Write-Host '  buddy --tray [on|off]            phone status tray icon'
}

switch ($actionName) {
    'runtime-env' {
        $lines = if (Test-BuddyFreeSetup $root) { 'unset OPENCODE_DISABLE_FREE_MODELS OPENCODE_API_KEY' } else { "export OPENCODE_DISABLE_FREE_MODELS=1`nunset OPENCODE_API_KEY" }
        if ($Extra) { [IO.File]::WriteAllText($Extra, $lines + "`n") } else { Write-Output $lines }
        exit 0
    }
    'sync-free-model' {
        Sync-BuddyFreeModel -Root $root -AppDir $PSScriptRoot
        exit 0
    }
    'retention' {
        $stage = ([string]$Extra).ToLowerInvariant()
        if ($stage -notin 'before', 'after') { $stage = 'before' }
        # On Linux and macOS this runs before every launch, so an update's instructions arrive here.
        if ($stage -eq 'before') { Invoke-BuddyShippedRefresh $root $PSScriptRoot }
        Invoke-BuddyRetention -Root $root -Stage $stage
    }
    'show' {
        Show-PrivacySummary
    }
    'clear' {
        $sessions = @(Get-BuddySessions $root)
        if ($Days -le 0) { $target = @(Select-BuddySessionsToClear $sessions -All) }
        else { $target = @(Select-BuddySessionsToClear $sessions -Days $Days) }
        if ($sessions.Count -eq 0) { Write-Host 'No chats to clear.'; exit 0 }
        if ($target.Count -eq 0) { Write-Host "No chats older than $Days days."; exit 0 }
        $checkins = Get-BuddyCheckInSessionIds $root
        if (-not $checkins.Ok) { Write-Host 'Could not check scheduled check-ins right now, so nothing was cleared.'; exit 1 }
        $checkinIds = @($checkins.Ids)
        $checkinTarget = @($target | Where-Object { $checkinIds -contains [string]$_.id })
        $normalTarget = @($target | Where-Object { $checkinIds -notcontains [string]$_.id })
        $includeCheckins = $false
        if ($checkinTarget.Count -gt 0) {
            if ($Yes) {
                $includeCheckins = $true
                Write-Host "Including $($checkinTarget.Count) chat(s) used by scheduled check-ins."
            } else {
                $answer = (Read-Host "$($checkinTarget.Count) chat(s) belong to scheduled check-ins. Delete them too? Their check-ins will stop working. (y/N)").Trim()
                $includeCheckins = $answer -in 'y', 'yes'
                if (-not $includeCheckins) { Write-Host "Keeping $($checkinTarget.Count) check-in chat(s)." }
            }
        }
        $toDelete = if ($includeCheckins) { $target } else { $normalTarget }
        if ($toDelete.Count -eq 0) { Write-Host 'Nothing was deleted.'; exit 0 }
        if (-not $Yes) {
            $answer = Read-Host "Delete $($toDelete.Count) chat(s)? This cannot be undone. (y/N)"
            if ($answer.Trim() -notin 'y', 'yes') { Write-Host 'Nothing was deleted.'; exit 0 }
        }
        $deleted = Clear-BuddySessions $root $toDelete
        Write-Host "Cleared $deleted chat(s). Files in buddy's work folder were not touched."
    }
    'export' {
        $sessions = @(Get-BuddySessions $root)
        if ($sessions.Count -eq 0) { Write-Host 'No chats to export.'; exit 0 }
        $folder = [IO.Path]::Combine($root, 'exports')
        if (-not [IO.Directory]::Exists($folder)) { $null = [IO.Directory]::CreateDirectory($folder) }
        $count = 0
        $failed = @()
        foreach ($session in $sessions) {
            if (-not $session.id) { continue }
            $sessionId = [string]$session.id
            $result = Invoke-BuddyOpenCode $root @('session', 'export', '--standalone', '--sanitize', $sessionId)
            if ($result.Code -eq 0) {
                try {
                    [IO.File]::WriteAllLines([IO.Path]::Combine($folder, ($sessionId + '.json')), [string[]]$result.Output)
                    $count++
                } catch {
                    Write-BuddyCatch -Context "writing export for $sessionId" -ErrorRecord $_ -Root $root
                    $failed += "$sessionId (could not write file)"
                }
            } else {
                Write-BuddyLog -Message "exporting chat $sessionId failed with exit code $($result.Code)" -Level 'WARN' -Root $root
                $failed += "$sessionId (exit $($result.Code))"
            }
        }
        Write-Host "Exported $count chat(s) to $folder"
        if ($failed.Count) {
            Write-Host "Could not export $($failed.Count) chat(s): $($failed -join ', '). Details are in $((Get-BuddyLogFile $root))."
            exit 1
        }
    }
    'models' { exit (Invoke-BuddyModelsAction -Root $root -ConfigDir $configDir -AppDir $PSScriptRoot -Extra $Extra) }
    'status' { exit (Invoke-BuddyStatusAction -Root $root -ConfigDir $configDir -AppDir $PSScriptRoot -ServerSetup $serverSetup) }
    'examples' { exit (Invoke-BuddyExamplesAction -Root $root -ConfigDir $configDir -AppDir $PSScriptRoot) }
    'simple' { exit (Invoke-BuddySimpleAction -Root $root -ConfigDir $configDir -AppDir $PSScriptRoot -Extra $Extra) }
    'remember' { exit (Invoke-BuddyRememberAction -Root $root -ConfigDir $configDir -AppDir $PSScriptRoot -Extra $Extra) }
    'forget' { exit (Invoke-BuddyForgetAction -Root $root -ConfigDir $configDir -AppDir $PSScriptRoot -Extra $Extra) }
    'style' { exit (Invoke-BuddyStyleAction -Root $root -ConfigDir $configDir -AppDir $PSScriptRoot -Extra $Extra) }
    'compact' { exit (Invoke-BuddyCompactAction -Root $root -ConfigDir $configDir -AppDir $PSScriptRoot -Extra $Extra -Confirm $Confirm) }
    'upgrade' { exit (Invoke-BuddyUpgradeAction -Root $root -ConfigDir $configDir -AppDir $PSScriptRoot) }
    'version' { exit (Invoke-BuddyVersionAction -Root $root -ConfigDir $configDir -AppDir $PSScriptRoot) }
    'menu' { exit (Invoke-BuddyMenuAction -Root $root -ConfigDir $configDir -AppDir $PSScriptRoot -ServerSetup $serverSetup) }
    'hub' { exit (Invoke-BuddyHubAction -Root $root -ConfigDir $configDir -AppDir $PSScriptRoot -ServerSetup $serverSetup) }
    'schedule' { exit (Invoke-BuddyScheduleAction -Root $root -ConfigDir $configDir -AppDir $PSScriptRoot -Extra $Extra -Confirm $Confirm -ServerSetup $serverSetup) }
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
                $wanted = -not $autostart
                $settings['phoneAutostart'] = $wanted
                Save-BuddySettings $root $settings
                $changed = Set-BuddyPhoneAutostart $root $wanted
                if ($wanted -and -not $changed) {
                    $settings['phoneAutostart'] = $false
                    Save-BuddySettings $root $settings
                    Write-Host 'Phone buddy at login: could not be turned on. Fix the error above and try again.'
                } else {
                    Write-Host "Phone buddy at login: $(if ($settings['phoneAutostart']) { 'yes' } else { 'no' })"
                }
            } elseif ($choice -eq 3) {
                $settings['beginnerMode'] = -not $beginner
                Save-BuddySettings $root $settings
                Write-Host "Setup style: $(if ($settings['beginnerMode']) { 'Beginner (simple choices)' } else { 'Advanced (all choices)' })"
            }
        }
    }
    default {
        Write-Host 'Use: buddy menu | buddy --schedule | buddy --privacy | --status | --style <name> | --compact [on|off|80%|12000t|handoff N] | --models | --examples | --simple [on|off] | --remember "note" | --forget [n|all] | --clear-chats [days|yes] | --export-chats | --settings | --upgrade | --version'
        exit 1
    }
}
exit 0
