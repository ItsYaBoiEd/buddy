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

function Invoke-BuddySwitchToPreset([string]$PresetName) {
    $shell = (Get-Process -Id $PID).Path
    $setup = Join-Path $PSScriptRoot 'setup.ps1'
    if ($serverSetup) {
        & $shell -NoProfile -File $setup -SwitchPreset $PresetName -SwitchOnly
    } else {
        & $shell -NoProfile -ExecutionPolicy Bypass -File $setup -SwitchPreset $PresetName -SwitchOnly
    }
    return $LASTEXITCODE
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
    Write-Host '  buddy --status                   plain-English check of limits, key and phone connection'
    Write-Host '  buddy --style <name>             change the default buddy style (writer, coder, research, learn, everyday)'
    Write-Host '  buddy --compact [80%|12000t|off] control auto-compaction and fresh-chat handoff'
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
        $presets = @(Get-BuddyPresets $PSScriptRoot)
        Write-Host 'Models for buddy - free options first:'
        for ($i = 0; $i -lt $presets.Count; $i++) {
            $preset = $presets[$i]
            $label = Get-BuddyModelLabel ([string]$preset.baseURL)
            $mark = if ([string]$preset.baseURL -ieq $currentUrl) { '* ' } else { '  ' }
            Write-Host ("{0}{1}  {2} - {3}" -f $mark, ($i + 1), $label, $preset.name)
        }
        if ($currentUrl -and -not ($presets | Where-Object { [string]$_.baseURL -ieq $currentUrl })) {
            Write-Host "*   $(Get-BuddyModelLabel $currentUrl) - $currentProvider ($currentModel)"
        }
        Write-Host ''
        Write-Host "Current: $currentProvider - model $currentModel"
        $pick = if ($Extra) { $Extra.Trim() } else { '' }
        if (-not $pick -and (Test-BuddyInteractive) -and $presets.Count -gt 0) {
            $pick = (Read-Host 'Pick a number to switch (Enter keeps current)').Trim()
            if (-not $pick) { Write-Host "Keeping $currentProvider - model $currentModel."; exit 0 }
        }
        if ($pick) {
            $selected = $null
            $number = 0
            if ([int]::TryParse($pick, [ref]$number) -and $number -ge 1 -and $number -le $presets.Count) {
                $selected = $presets[$number - 1]
            } else {
                foreach ($preset in $presets) { if ([string]$preset.name -ieq $pick) { $selected = $preset; break } }
            }
            if (-not $selected) {
                Write-Host "Pick a number from 1 to $($presets.Count), or a preset name."
                exit 1
            }
            if ([string]$selected.baseURL -ieq $currentUrl) {
                Write-Host "You're already using $($selected.name) - model $currentModel."
                exit 0
            }
            Write-Host "Switching to $($selected.name) ($([string]$selected.baseURL))..."
            $code = Invoke-BuddySwitchToPreset ([string]$selected.name)
            exit $code
        }
        Write-Host 'Switch inside buddy with /models, or run buddy --models to pick another provider here (no JSON editing).'
    }
    'status' {
        $settings = Read-BuddySettings $root
        $provider = if ($settings.Contains('provider')) { [string]$settings.provider } else { 'Not set up' }
        $model = if ($settings.Contains('model')) { [string]$settings.model } else { '' }
        $baseUrl = if ($settings.Contains('baseURL')) { [string]$settings.baseURL } else { '' }
        $presets = @(Get-BuddyPresets $PSScriptRoot)
        $preset = $presets | Where-Object { [string]$_.baseURL -ieq $baseUrl } | Select-Object -First 1
        Write-Host 'buddy status'
        if ($provider -eq 'Not set up') {
            Write-Host 'Setup: not finished yet. Run buddy --setup to pick a free provider.'
        } else {
            Write-Host "Provider: $provider - model $model"
            if ($preset) {
                Write-Host "Plan: $(Get-BuddyModelLabel ([string]$preset.baseURL))"
                if ($preset.note) { Write-Host "Free info: $($preset.note)" }
            }
        }
        $styleId = if ($settings.Contains('useCase') -and $settings.useCase) { [string]$settings.useCase } else { 'everyday' }
        Write-Host "Style: $((Get-BuddyUseCase $PSScriptRoot $styleId).name) - default for new chats; inside a chat use /writer, /coder, /research, /learn or /everyday"
        Write-Host "Auto-compaction: $(Get-BuddyCompactionLabel (Get-BuddyCompactionConfig $configDir))"
        Write-Host "Fresh-chat handoff: $((Get-BuddyHandoffLabel $root).Text)"
        $low = $false
        $usage = Get-BuddyUsageCache $root
        if ($usage) {
            $updated = if ($usage.ContainsKey('updated')) { [long]$usage.updated } else { 0 }
            $ageMinutes = if ($updated -gt 0) { [Math]::Max(0, [int](([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() - $updated) / 60000)) } else { -1 }
            $when = if ($ageMinutes -ge 0 -and $ageMinutes -lt 120) { "$ageMinutes minute(s) ago" }
                elseif ($ageMinutes -ge 120 -and $ageMinutes -lt 2880) { "$([Math]::Floor($ageMinutes / 60)) hour(s) ago" }
                elseif ($ageMinutes -ge 2880) { 'more than a day ago' }
                else { 'recently' }
            $statusCode = if ($usage.ContainsKey('status')) { [int]$usage.status } else { 0 }
            $hasRemaining = $usage.ContainsKey('remainingRequests') -and $null -ne $usage.remainingRequests
            $hasLimit = $usage.ContainsKey('limitRequests') -and $null -ne $usage.limitRequests
            if ($hasRemaining) {
                $remaining = [double]$usage.remainingRequests
                if ($hasLimit) { Write-Host "Free requests: about $([Math]::Floor($remaining)) left on this model out of $([Math]::Floor([double]$usage.limitRequests)) (reported $when)." }
                else { Write-Host "Free requests: about $([Math]::Floor($remaining)) left on this model (reported $when)." }
                if ($remaining -le 5 -or ($hasLimit -and [double]$usage.limitRequests -gt 0 -and $remaining -le ([double]$usage.limitRequests * 0.1))) { $low = $true }
            }
            if ($usage.ContainsKey('remainingTokens') -and $null -ne $usage.remainingTokens) {
                Write-Host "Free tokens: about $([Math]::Floor([double]$usage.remainingTokens)) left on this model (reported $when)."
                if ([double]$usage.remainingTokens -le 0) { $low = $true }
            }
            if ($statusCode -eq 429) {
                Write-Host "Free limit: your last request hit the free limit ($when). Wait a bit, or switch to another free provider."
                $low = $true
            }
        } else {
            Write-Host 'Free requests: no recent report from the provider yet. Chat once in buddy, then run buddy --status again.'
        }
        if ($low) {
            if ($usage -and $usage.ContainsKey('remainingRequests') -and $null -ne $usage.remainingRequests) {
                Write-Host "You've got about $([Math]::Floor([double]$usage.remainingRequests)) free requests left on this model. Want me to switch you to a different free one? Run buddy --models to pick another free provider, or buddy --setup to add another key."
            } else {
                Write-Host 'You are close to the free limit. Want me to switch you to a different free one? Run buddy --models to pick another free provider, or buddy --setup to add another key.'
            }
            if (Test-BuddyInteractive) {
                $answer = (Read-Host 'Switch to another free provider now? (y/N)').Trim()
                if ($answer -match '^(?i)y(es)?$') {
                    $freePresets = @($presets | Where-Object { (Get-BuddyModelLabel ([string]$_.baseURL)) -notmatch 'paid' })
                    $currentIndex = -1
                    for ($i = 0; $i -lt $freePresets.Count; $i++) {
                        if ([string]$freePresets[$i].baseURL -ieq $baseUrl) { $currentIndex = $i }
                    }
                    $target = if ($freePresets.Count -gt 1) { $freePresets[($currentIndex + 1) % $freePresets.Count] }
                        elseif ($freePresets.Count -eq 1) { $freePresets[0] }
                        else { $null }
                    if (-not $target -or [string]$target.baseURL -ieq $baseUrl) {
                        Write-Host 'No other free preset is available here. Run buddy --setup to add another provider or key.'
                        exit 0
                    }
                    Write-Host "Switching to $($target.name)..."
                    $code = Invoke-BuddySwitchToPreset ([string]$target.name)
                    exit $code
                }
            }
        }
        $canCheck = -not ($env:BUDDY_DISABLE_STATUS_CHECK -or $env:BUDDY_TEST_CAPTURE -or $env:BUDDY_NONINTERACTIVE)
        if ($canCheck -and $baseUrl -match '(?i)openrouter\.ai' -and $env:BUDDY_API_KEY) {
            try {
                $headers = @{ Authorization = "Bearer $($env:BUDDY_API_KEY)"; 'User-Agent' = 'buddy-status' }
                $keyInfo = Invoke-RestMethod -Uri 'https://openrouter.ai/api/v1/key' -Headers $headers -TimeoutSec 5
                $data = $keyInfo.data
                if ($null -ne $data) {
                    if ($null -ne $data.limit_remaining) { Write-Host "OpenRouter key: about $($data.limit_remaining) left on your key's spend limit." }
                    elseif ($data.is_free_tier) { Write-Host 'OpenRouter key: free tier (free models have limited requests per minute and per day).' }
                    else { Write-Host 'OpenRouter key: no spend cap set; free models still have their own rate limits.' }
                }
            } catch {
                $status = 0
                try { if ($_.Exception.Response) { $status = [int]$_.Exception.Response.StatusCode } } catch {}
                if ($status -in 401, 403) { Write-Host 'OpenRouter key: rejected - run buddy --setup to check or replace your key.' }
                else { Write-Host 'OpenRouter key: could not check right now (offline or slow connection).' }
            }
        }
        $phone = Get-BuddyPhoneStatus $root
        if (-not $phone.On) { Write-Host 'Phone buddy: off. Run buddy --phone to get a new phone link.' }
        elseif ($phone.Listening) { Write-Host "Phone buddy: on and answering (port $($phone.Port)). Keep this PC on, awake and online while you use your phone." }
        else { Write-Host 'Phone buddy: on, but the background service is not answering. Keep this PC on and awake, or run buddy --phone start. Double-click the Phone buddy icon on your desktop for a fresh link.' }
        $keyState = if ($env:BUDDY_API_KEY -or [IO.File]::Exists((Join-Path $configDir 'key.txt'))) { 'saved' } else { 'not set' }
        Write-Host "AI key: $keyState."
        Write-Host 'Next: buddy --models switches provider/model, buddy --setup changes your key or plan, buddy --examples shows starter prompts, buddy --doctor checks everything.'
    }
    'examples' {
        $settings = Read-BuddySettings $root
        $useCase = if ($settings.Contains('useCase') -and $settings.useCase) { [string]$settings.useCase } else { 'everyday' }
        $case = Get-BuddyUseCase $PSScriptRoot $useCase
        Write-Host "Starter prompts for $($case.name) - copy one into buddy:"
        foreach ($example in $case.examples) { Write-Host "  - $example" }
        Write-Host ''
        Write-Host 'Try also: "Summarize this page: <link>" or "Help me plan my week".'
        Write-Host 'Change what you mostly want help with in buddy --setup (Beginner setup asks again).'
    }
    'simple' {
        $settings = Read-BuddySettings $root
        $current = [bool]($settings.Contains('simpleMode') -and $settings.simpleMode)
        $choice = if ($Extra) { $Extra.Trim().ToLowerInvariant() } else { '' }
        if (-not $choice) {
            Write-Host "Explain it like I'm new mode: $(if ($current) { 'On' } else { 'Off' }). Use buddy --simple on or buddy --simple off."
            exit 0
        }
        if ($choice -notin 'on', 'off') { Write-Host 'Use: buddy --simple on or buddy --simple off.'; exit 1 }
        $want = $choice -eq 'on'
        $stylePath = [IO.Path]::Combine($configDir, 'style.md')
        if ($want) {
            if (-not [IO.Directory]::Exists($configDir)) { $null = [IO.Directory]::CreateDirectory($configDir) }
            [IO.File]::WriteAllText($stylePath, (Get-BuddySimpleStyleText), (New-Object Text.UTF8Encoding($false)))
        } elseif ([IO.File]::Exists($stylePath)) {
            [IO.File]::Delete($stylePath)
        }
        $settings['simpleMode'] = $want
        Save-BuddySettings $root $settings
        Set-BuddyInstructions $configDir
        if ($want) { Write-Host "Explain it like I'm new mode is on. buddy will keep answers shorter, plainer and step by step." }
        else { Write-Host "Explain it like I'm new mode is off. buddy will answer normally." }
    }
    'remember' {
        $notes = @(Read-BuddyNotes $root)
        $text = if ($Extra) { $Extra.Trim() } else { '' }
        if (-not $text) {
            if ($notes.Count -eq 0) { Write-Host 'No saved notes yet. Add one with: buddy --remember "my project deadline is Friday"'; exit 0 }
            Write-Host 'buddy remembers:'
            for ($i = 0; $i -lt $notes.Count; $i++) { Write-Host ("  {0}. {1}" -f ($i + 1), $notes[$i].text) }
            Write-Host 'Remove one with buddy --forget <number>, or all with buddy --forget all.'
            exit 0
        }
        if ($text.Length -gt 500) { Write-Host 'That note is too long: keep it under 500 characters.'; exit 1 }
        $clean = ($text -replace '[\r\n]+', ' ').Trim()
        if ($notes.Count -ge 50) { Write-Host 'You already have 50 saved notes. Remove one with buddy --forget first.'; exit 1 }
        $notes += [pscustomobject]@{ text = $clean; added = [DateTimeOffset]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ') }
        Save-BuddyNotes $root $configDir $notes
        Write-Host "Saved. buddy will remember that in chats on this PC and your phone: `"$clean`""
    }
    'forget' {
        $notes = @(Read-BuddyNotes $root)
        $arg = if ($Extra) { $Extra.Trim() } else { '' }
        if (-not $arg) { Write-Host 'Use: buddy --forget <number> or buddy --forget all'; exit 1 }
        if ($notes.Count -eq 0) { Write-Host 'No saved notes to remove.'; exit 0 }
        if ($arg -ieq 'all') {
            $empty = @()
            Save-BuddyNotes $root $configDir $empty
            Write-Host 'All remembered notes removed.'
            exit 0
        }
        $number = 0
        if (-not [int]::TryParse($arg, [ref]$number) -or $number -lt 1 -or $number -gt $notes.Count) {
            Write-Host "Pick a note number from 1 to $($notes.Count), or all."
            exit 1
        }
        $removed = $notes[$number - 1]
        $kept = @()
        for ($i = 0; $i -lt $notes.Count; $i++) { if ($i -ne ($number - 1)) { $kept += $notes[$i] } }
        Save-BuddyNotes $root $configDir $kept
        Write-Host "Removed note $number`: $($removed.text)"
    }
    'style' {
        $cases = @(Get-BuddyUseCases $PSScriptRoot)
        $settings = Read-BuddySettings $root
        $current = if ($settings.Contains('useCase') -and $settings.useCase) { [string]$settings.useCase } else { 'everyday' }
        $orderedStyleIds = @('writing', 'coding', 'research', 'learning', 'everyday')
        $orderedCases = @()
        $orderedNames = @()
        foreach ($styleId in $orderedStyleIds) {
            foreach ($case in $cases) {
                if ([string]$case.id -ieq $styleId) { $orderedCases += $case; $orderedNames += Get-BuddyStyleCommand $styleId }
            }
        }
        if (-not $Extra) {
            Write-Host 'Buddy styles (switch anytime inside a chat with the slash command):'
            foreach ($case in $orderedCases) {
                $commandName = Get-BuddyStyleCommand ([string]$case.id)
                $mark = if ([string]$case.id -ieq $current) { '*' } else { ' ' }
                Write-Host ("{0} /{1,-10} {2}" -f $mark, $commandName, $case.name)
            }
            Write-Host 'Change the default for new chats: buddy --style writer (or coder, research, learn, everyday).'
            Write-Host 'Inside a chat, type /writer, /coder, /research, /learn or /everyday to switch that chat on the fly; /simple and /normal toggle simpler answers.'
            exit 0
        }
        $choice = $Extra.Trim().ToLowerInvariant()
        $aliases = @{ 'writer' = 'writing'; 'writing' = 'writing'; 'coder' = 'coding'; 'code' = 'coding'; 'coding' = 'coding'; 'research' = 'research'; 'researcher' = 'research'; 'learn' = 'learning'; 'learning' = 'learning'; 'everyday' = 'everyday'; 'daily' = 'everyday'; 'general' = 'everyday' }
        $targetId = if ($aliases.ContainsKey($choice)) { $aliases[$choice] } else { $choice }
        $target = $null
        foreach ($case in $cases) { if ([string]$case.id -ieq $targetId) { $target = $case; break } }
        if (-not $target) {
            $names = $orderedNames -join ', '
            Write-Host "Pick a style: $names (for example buddy --style writer)."
            exit 1
        }
        if (-not [IO.Directory]::Exists($configDir)) { $null = [IO.Directory]::CreateDirectory($configDir) }
        $utf8 = New-Object Text.UTF8Encoding($false)
        [IO.File]::WriteAllText([IO.Path]::Combine($configDir, 'persona.md'), (Get-BuddyPersonaText $PSScriptRoot ([string]$target.id)), $utf8)
        $settings['useCase'] = [string]$target.id
        Save-BuddySettings $root $settings
        Set-BuddyInstructions $configDir
        $commandName = Get-BuddyStyleCommand ([string]$target.id)
        Write-Host "Default buddy style is now $($target.name). New chats use it automatically."
        Write-Host "In a chat already open, type /$commandName to switch it there too (or /writer, /coder, /research, /learn, /everyday)."
        exit 0
    }
    'compact' {
        $configFile = [IO.Path]::Combine($configDir, 'opencode.json')
        $arg = if ($Extra) { $Extra.Trim() } else { '' }
        $arg2 = if ($Confirm) { $Confirm.Trim() } else { '' }
        if (-not $arg) {
            $compaction = Get-BuddyCompactionConfig $configDir
            $handoff = Get-BuddyHandoffLabel $root
            Write-Host "Auto-compaction: $(Get-BuddyCompactionLabel $compaction)"
            Write-Host "Fresh-chat handoff: $($handoff.Text)"
            if ($handoff.Count -gt 0) {
                $times = if ($handoff.Count -eq 1) { 'once' } else { "$($handoff.Count) times" }
                Write-Host "When one chat has been compacted $times, buddy starts a fresh chat with the handoff notes and leaves you a note in the old chat."
            }
            Write-Host 'Set it:'
            Write-Host '  buddy --compact 80%        auto-compact when a chat is about 80% full (10%-95%)'
            Write-Host '  buddy --compact 12000t     auto-compact when fewer than 12,000 tokens of room are left'
            Write-Host '  buddy --compact off        turn auto-compaction off'
            Write-Host '  buddy --compact on         turn auto-compaction back on'
            Write-Host '  buddy --compact default    use the default compaction point'
            Write-Host '  buddy --compact handoff 3  start a fresh chat after 3 compactions (off to disable)'
            exit 0
        }
        if ($arg -ieq 'handoff') {
            if (-not $arg2) { Write-Host 'Use: buddy --compact handoff 2 (or off).'; exit 1 }
            $settings = Read-BuddySettings $root
            if ($arg2 -ieq 'off' -or $arg2 -eq '0') {
                $settings['handoffAfter'] = 0
                Save-BuddySettings $root $settings
                Write-Host 'Fresh-chat handoff is off. Long chats will keep compacting in place.'
                exit 0
            }
            $n = 0
            if ($arg2 -ieq 'default') { $n = 2 }
            elseif (-not [int]::TryParse($arg2, [ref]$n) -or $n -lt 1 -or $n -gt 10) {
                Write-Host 'Pick a handoff count from 1 to 10, or off (default is 2).'
                exit 1
            }
            $settings['handoffAfter'] = $n
            Save-BuddySettings $root $settings
            Write-Host "Fresh-chat handoff is on: after $n compaction(s) in one chat, buddy will start a fresh chat with the handoff notes and leave you a note in the old chat."
            exit 0
        }
        if (-not [IO.File]::Exists($configFile)) { Write-Host 'Set up buddy first: run buddy --setup.'; exit 1 }
        $config = $null
        try { $config = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($configFile)) } catch {
            Write-Host 'buddy cannot read its config file. Run buddy --setup to fix it.'
            exit 1
        }
        if ($null -eq $config) { $config = [pscustomobject]@{} }
        $existing = @{}
        if ($config.PSObject.Properties['compaction'] -and $config.compaction) {
            foreach ($property in $config.compaction.PSObject.Properties) { $existing[$property.Name] = $property.Value }
        }
        $mode = $arg.ToLowerInvariant()
        $offMessage = ''
        if ($mode -eq 'off') {
            $existing['auto'] = $false
            $offMessage = 'Auto-compaction is off. Long chats will eventually hit the model window; run /compact or buddy --compact on before that.'
        } elseif ($mode -eq 'on') {
            $existing['auto'] = $true
        } elseif ($mode -eq 'default') {
            $existing['auto'] = $true
            if ($existing.ContainsKey('buffer')) { $existing.Remove('buffer') }
        } elseif ($mode -match '^([0-9]+)%$') {
            $full = [int]$Matches[1]
            if ($full -lt 10 -or $full -gt 95) {
                Write-Host 'Pick a fill level from 10% to 95%, for example buddy --compact 80%.'
                exit 1
            }
            $existing['auto'] = $true
            $existing['buffer'] = "$(100 - $full)%"
        } elseif ($mode -match '^([0-9]+)t?$') {
            $tokens = 0
            if (-not [int]::TryParse($Matches[1], [ref]$tokens) -or $tokens -lt 500 -or $tokens -gt 200000) {
                Write-Host 'Token room must be between 500 and 200000, for example buddy --compact 12000t.'
                exit 1
            }
            $existing['auto'] = $true
            $existing['buffer'] = $tokens
        } else {
            Write-Host 'Use: buddy --compact [on|off|default|80%|12000t|handoff N]. Run buddy --compact alone to see what each means.'
            exit 1
        }
        $newCompaction = [pscustomobject]$existing
        $config | Add-Member -NotePropertyName compaction -NotePropertyValue $newCompaction -Force
        [IO.File]::WriteAllText($configFile, (ConvertTo-Json $config -Depth 10), (New-Object Text.UTF8Encoding($false)))
        $compactionNow = Get-BuddyCompactionConfig $configDir
        if ($offMessage) { Write-Host $offMessage }
        else { Write-Host "Auto-compaction: $(Get-BuddyCompactionLabel $compactionNow)" }
        if ($mode -ne 'off') {
            $handoff = Get-BuddyHandoffLabel $root
            Write-Host "Fresh-chat handoff: $($handoff.Text)."
        }
        Write-Host 'Takes effect for new chat turns (opencode reloads its config automatically).'
    }
    'upgrade' {
        Write-Host 'Want more requests or a stronger model?'
        Write-Host '1. Add another free provider: run buddy --setup and pick one (OpenRouter, dl.new, Gemini, Groq, Requesty, Kado).'
        Write-Host '2. Cheapest paid option in the preset list: Refuseless (cheap per use) - https://refuseless.com - choose Refuseless in buddy --setup.'
        Write-Host '3. Or choose Other in buddy --setup for any OpenAI-compatible service you already pay for.'
        Write-Host 'Check what is left first: buddy --status. Switch provider fast: buddy --models.'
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
        Write-Host 'Use: buddy --privacy | --status | --style <name> | --compact [on|off|80%|12000t|handoff N] | --models | --examples | --simple [on|off] | --remember "note" | --forget [n|all] | --clear-chats [days|yes] | --export-chats | --settings | --upgrade | --version'
        exit 1
    }
}
exit 0
