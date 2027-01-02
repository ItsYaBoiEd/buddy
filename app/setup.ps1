# Interactive setup flow for buddy. Helper functions live in setup-lib.ps1.

[CmdletBinding(DefaultParameterSetName = 'SetSearchKey')]
param(
    [string]$BaseUrl,
    [string]$Model,
    [string]$KeyFile,
    [ValidateSet('chat', 'ask', 'full')][string]$Level,
    [string]$Provider,
    [string]$SwitchPreset,
    [switch]$SwitchOnly,
    [switch]$NonInteractive,
    [Parameter(ParameterSetName = 'SetSearchKey')][string]$KeenableKeyFile,
    [Parameter(ParameterSetName = 'ClearSearchKey')][switch]$ClearKeenableKey
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$serverSetup = $IsLinux -or $IsMacOS -or $env:BUDDY_TEST_LINUX -eq '1' -or $env:BUDDY_TEST_MACOS -eq '1'
$root = if ($env:BUDDY_HOME) { $env:BUDDY_HOME } elseif ($serverSetup) { $dataDir = if ($env:XDG_DATA_HOME) { $env:XDG_DATA_HOME } else { [IO.Path]::Combine($env:HOME, '.local', 'share') }; Join-Path $dataDir 'buddy' } else { Join-Path $env:LOCALAPPDATA 'buddy' }
$homeDir = Join-Path ([IO.Path]::GetFullPath($root)) 'home'
$configDir = [IO.Path]::Combine($homeDir, 'config', 'opencode')
$settingsFile = Join-Path $homeDir 'buddy-settings.json'
$installedKey = Join-Path $configDir 'key.txt'
$protectedKey = Join-Path $configDir 'key.dpapi'
$installedSearchKey = Join-Path $configDir 'keenable-key.txt'
$protectedSearchKey = Join-Path $configDir 'keenable-key.dpapi'
$usesDpapi = -not $serverSetup
$profileDir = Join-Path $PSScriptRoot 'profile'
$utf8 = New-Object Text.UTF8Encoding($false)
$invalidSearchKey = "That doesn't look like a Keenable key (they start with keen_). Try again or press Enter to skip."
. (Join-Path $PSScriptRoot 'secrets.ps1')
. (Join-Path $PSScriptRoot 'chatstore.ps1')
. (Join-Path $PSScriptRoot 'setup-lib.ps1')
. (Join-Path $PSScriptRoot 'openrouter.ps1')

try {
    if ([Net.ServicePointManager]::SecurityProtocol -ne [Net.SecurityProtocolType]::SystemDefault) { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 }
    $saved = $null
    $previous = $null
    $settingsCorrupt = $false
    if ([IO.File]::Exists($settingsFile)) {
        try { $previous = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($settingsFile)) } catch {
            Write-BuddyCatch -Context "reading existing settings $settingsFile" -ErrorRecord $_ -Root $root
            $settingsCorrupt = $true
            $null = Backup-BuddyBrokenFile $settingsFile
        }
    }
    $apiKey = ''
    $providerFile = Join-Path $profileDir 'providers.json'
    try {
        $providers = @((ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($providerFile))))
    } catch {
        Write-BuddyCatch -Context "reading provider presets $providerFile" -ErrorRecord $_ -Root $root
        if (-not $NonInteractive) { throw }
        $providers = @()
    }
    $wasFree = $previous -and $previous.kind -eq 'opencode-free'
    if ($SwitchOnly) {
        if (-not $SwitchPreset) { throw 'Switch mode needs a provider preset.' }
        if (-not $previous) { throw 'Set up buddy first: run buddy --setup.' }
        $saved = $previous
        $preset = $null
        foreach ($candidate in $providers) { if ($SwitchPreset -in $candidate.name, $candidate.shortName) { $preset = $candidate; break } }
        if (-not $preset) { throw "That provider preset isn't available: $SwitchPreset" }
        $Provider = $preset.name
        $BaseUrl = $preset.baseURL
        $Model = $preset.model
        if (Test-BuddyFreePreset $preset) {
            $next = 'free'
        } else {
            Show-BuddyPresetKeyPage $preset
            $next = 'keyAndModel'
        }
        $Level = if ($saved.PSObject.Properties['level'] -and $saved.level) { [string]$saved.level } else { 'ask' }
    } elseif ($NonInteractive) {
        $preset = Resolve-BuddyFreeNonInteractive $providers $Provider $BaseUrl $Model
        if ($preset) {
            if (-not $Level) { $Level = if ($previous -and $previous.PSObject.Properties['level'] -and $previous.level) { [string]$previous.level } else { 'ask' } }
            $next = 'free'
        } else {
            if (-not ($BaseUrl -and $Model -and $KeyFile -and $Level)) {
                throw 'Non-interactive setup requires -BaseUrl, -Model, -KeyFile and -Level.'
            }
            $apiKey = [IO.File]::ReadAllText((Get-Item -LiteralPath $KeyFile).FullName).TrimEnd([char[]]"`r`n")
            if (-not $apiKey) { throw 'The key file is empty.' }
            if (-not $Provider) { $Provider = 'Other' }
            $next = 'test'
        }
    } else {
        Write-Host 'NOTICE: buddy is provided as-is, with no warranty and no liability. You are fully responsible for what you do with it, your AI models, prompts, inputs, outputs and anything else; the author accepts no responsibility (see README and LICENSE). By continuing, you accept this.'
        if ($settingsCorrupt) {
            Write-Host 'Your saved settings could not be read; a backup was kept and setup will start fresh.'
            Write-Host 'Before you start:'
            Write-Host '- Your chats are saved on this computer; you choose how long below.'
            Write-Host '- Messages go to the AI provider you pick; buddy never sees them.'
            Write-Host '- Phone buddy lets your phone use the same buddy and chats while this computer is on and awake; turn it off with buddy --phone off.'
            Write-Host '- Free tiers are limited; paid use is between you and your provider.'
        } elseif ($previous) {
            $saved = $previous
            $Provider = $saved.provider
            $BaseUrl = $saved.baseURL
            $Model = $saved.model
        } else {
            Write-Host 'Before you start:'
            Write-Host '- Your chats are saved on this computer; you choose how long below.'
            Write-Host '- Messages go to the AI provider you pick; buddy never sees them.'
            Write-Host '- Phone buddy lets your phone use the same buddy and chats while this computer is on and awake; turn it off with buddy --phone off.'
            Write-Host '- Free tiers are limited; paid use is between you and your provider.'
        }
        $next = 'service'
    }

    $hasStarterPresets = @($providers | Where-Object { (Test-BuddyFreePreset $_) -or $_.baseURL -match '(?i)openrouter\.ai|dl\.new' }).Count -ge 2
    $beginnerMode = $false
    if ($saved -and $saved.PSObject.Properties['beginnerMode']) {
        $beginnerMode = [bool]$saved.beginnerMode
    } elseif (-not $NonInteractive -and -not $SwitchOnly -and $hasStarterPresets) {
        Write-Host 'Setup style:'
        Write-Host '1 Beginner (recommended) - simple choices, free providers first'
        Write-Host '2 Advanced - all providers, custom endpoints, every freedom level'
        $beginnerMode = (Read-Choice 'Setup style' 2 1) -eq 1
    }

    $useCase = ''
    $simpleMode = $false
    if ($previous) {
        if ($previous.PSObject.Properties['useCase'] -and $previous.useCase) { $useCase = [string]$previous.useCase }
        if ($previous.PSObject.Properties['simpleMode']) { $simpleMode = [bool]$previous.simpleMode }
    }
    if ($saved) {
        if ($saved.PSObject.Properties['useCase'] -and $saved.useCase) { $useCase = [string]$saved.useCase }
        if ($saved.PSObject.Properties['simpleMode']) { $simpleMode = [bool]$saved.simpleMode }
    }
    if ($beginnerMode -and -not $NonInteractive -and -not $SwitchOnly) {
        $cases = @(Get-BuddyUseCases $PSScriptRoot)
        Write-Host 'What do you mostly want help with?'
        for ($i = 0; $i -lt $cases.Count; $i++) { Write-Host "$($i + 1) $($cases[$i].name)" }
        $defaultCase = 1
        if ($useCase) {
            for ($i = 0; $i -lt $cases.Count; $i++) { if ([string]$cases[$i].id -ieq $useCase) { $defaultCase = $i + 1 } }
        } else {
            for ($i = 0; $i -lt $cases.Count; $i++) { if ([string]$cases[$i].id -ieq 'everyday') { $defaultCase = $i + 1 } }
        }
        $useCase = [string]$cases[(Read-Choice 'What do you mostly want help with?' $cases.Count $defaultCase) - 1].id
    }
    if (-not $useCase) { $useCase = 'everyday' }

    $toolsEnabled = $true
    $skipped = $false
    $starterPreset = $null
    while ($true) {
        if ($next -eq 'free') {
            $freeChoice = Confirm-BuddyFreeModelRun $root $PSScriptRoot $preset ($PSBoundParameters['Model']) -NonInteractive:$NonInteractive
            if (-not $freeChoice) { $next = 'service'; continue }
            $matchedPreset = $preset
            $Provider = $preset.shortName
            $BaseUrl = $preset.baseURL
            $Model = $freeChoice.Model
            $apiKey = ''
            break
        }
        if ($next -eq 'service') {
            $previousUrl = $BaseUrl
            $default = 0
            $starterIndex = 0
            $deepseekIndex = 0
            $freeIndex = 0
            $visible = @($providers)
            if ($beginnerMode) {
                $visible = @($providers | Where-Object { (Test-BuddyFreePreset $_) -or $_.baseURL -match '(?i)openrouter\.ai|dl\.new' })
            }
            for ($i = 0; $i -lt $visible.Count; $i++) {
                if (Test-BuddyFreePreset $visible[$i]) { $freeIndex = $i + 1 }
                if ($visible[$i].baseURL -match '(?i)openrouter\.ai') { $starterIndex = $i + 1 }
                if ($visible[$i].baseURL -match '(?i)dl\.new') { $deepseekIndex = $i + 1 }
            }
            if ($freeIndex -and $starterIndex -and $deepseekIndex) {
                Write-Host "New to this? Pick $freeIndex to start free now, with no account and no key. $starterIndex OpenRouter (free models, no card) and $deepseekIndex dl.new (free DeepSeek, no card) are free too, with a key from them."
            }
            Write-Host "Free tiers are limited: heavy use will hit limits. Check the provider page, or ask in the Discord (a direct line to buddy's maker) for current free options."
            Write-Host "Free options change fast. What's free right now: https://discord.gg/3uSVKsGfNF"
            for ($i = 0; $i -lt $visible.Count; $i++) {
                Write-Host "$($i + 1) $($visible[$i].name)"
                if ($Provider -and $Provider -in $visible[$i].name, $visible[$i].shortName) { $default = $i + 1 }
            }
            $other = 0
            if ($beginnerMode) {
                $skip = $visible.Count + 1
            } else {
                $other = $visible.Count + 1
                Write-Host "$other Other (any OpenAI-compatible service)"
                $skip = $other + 1
            }
            Write-Host "$skip Skip for now (I don't have a key yet - look around, add one later with buddy --setup)"
            if ($beginnerMode) {
                if (-not $default -and $freeIndex) { $default = $freeIndex }
                elseif (-not $default -and $starterIndex) { $default = $starterIndex }
            } else {
                if ($Provider -and -not $default) { $default = $other }
                elseif (-not $default -and $freeIndex) { $default = $freeIndex }
                elseif (-not $default -and $starterIndex) { $default = $starterIndex }
            }
            $choice = Read-Choice 'Service' $skip $default
            if ($choice -eq $skip) {
                $skipped = $true
                if ($wasFree) {
                    $starterPreset = Get-BuddyFreePreset $PSScriptRoot
                    $Provider = $starterPreset.shortName
                    $BaseUrl = $starterPreset.baseURL
                    $Model = $previous.model
                    break
                }
                if ($previous -and $previous.PSObject.Properties['baseURL'] -and $previous.baseURL) {
                    # Re-running setup and choosing Skip keeps the working provider and key instead of deleting them.
                    $Provider = if ($previous.PSObject.Properties['provider'] -and $previous.provider) { [string]$previous.provider } else { 'Other' }
                    $BaseUrl = [string]$previous.baseURL
                    $Model = if ($previous.PSObject.Properties['model'] -and $previous.model) { [string]$previous.model } else { $Model }
                    $starterPreset = Get-MatchingPreset $BaseUrl
                    if ($usesDpapi) { $apiKey = Read-BuddyStoredKey $configDir 'provider' }
                    elseif ([IO.File]::Exists($installedKey)) { $apiKey = ([IO.File]::ReadAllText($installedKey)).TrimEnd([char[]]"`r`n") }
                    if ($apiKey) { Write-Host 'Keeping your saved provider and key.' }
                } else {
                    if ($starterIndex) { $starterPreset = $visible[$starterIndex - 1] }
                    elseif ($visible.Count -gt 0) { $starterPreset = $visible[0] }
                    if ($starterPreset) {
                        $Provider = $starterPreset.name
                        $BaseUrl = $starterPreset.baseURL
                        $Model = $starterPreset.model
                    } else {
                        $Provider = 'Other'
                        $BaseUrl = 'https://openrouter.ai/api/v1'
                        $Model = 'openrouter/free'
                    }
                    $apiKey = ''
                }
                break
            }
            $preset = $null
            if (-not $beginnerMode -and $choice -eq $other) {
                $Provider = 'Other'
                $BaseUrl = Read-Value 'Base URL' $BaseUrl
                Set-BuddyKeyPage ''
            } else {
                $preset = $visible[$choice - 1]
                $Provider = $preset.name
                $BaseUrl = $preset.baseURL
                if (Test-BuddyFreePreset $preset) {
                    $next = 'free'
                    continue
                }
                Show-BuddyPresetKeyPage $preset
            }
            if (([string]$previousUrl).TrimEnd('/') -cne $BaseUrl.TrimEnd('/')) {
                $apiKey = ''
                if ($saved -and $BaseUrl.TrimEnd('/') -ceq $saved.baseURL.TrimEnd('/')) {
                    $Model = $saved.model
                } elseif ($preset) {
                    $Model = $preset.model
                } else {
                    $Model = ''
                }
            }
            if (-not $apiKey -and $saved -and $BaseUrl.TrimEnd('/') -ceq $saved.baseURL.TrimEnd('/')) {
                if ($usesDpapi) {
                    $apiKey = Read-BuddyStoredKey $configDir 'provider'
                } elseif ([IO.File]::Exists($installedKey)) {
                    $apiKey = [IO.File]::ReadAllText($installedKey)
                }
            }
            $next = 'keyAndModel'
        }
        if ($next -in 'keyAndModel', 'key') {
            if (-not $NonInteractive -and -not $apiKey -and $BaseUrl -match '(?i)openrouter\.ai') {
                $apiKey = Invoke-BuddyOpenRouterSignIn
                if ($apiKey) { $next = if ($next -eq 'keyAndModel') { 'model' } else { 'keyDone' } }
            }
            if ($next -in 'keyAndModel', 'key') {
                $apiKey = Read-Key $apiKey
                if ($next -eq 'keyAndModel') { $next = 'model' }
            }
        }
        if ($next -eq 'model') { $Model = Read-Value 'Model name' $Model }

        $matchedPreset = Get-MatchingPreset $BaseUrl
        if (-not (Test-BuddyFreePreset $matchedPreset)) {
            $body = @{
                model = $Model
                messages = @(@{role = 'user'; content = 'Reply with the single word OK.'})
            }
            $failure = Test-Completion $body $matchedPreset.body
            if (-not $failure) {
                if (-not $NonInteractive) { Write-Host 'Key accepted: the provider replied.' }
                $body.tools = @(@{
                    type = 'function'
                    function = @{
                        name = 'web_search'
                        description = 'Search the web'
                        parameters = @{
                            type = 'object'
                            properties = @{query = @{type = 'string'}}
                            required = @('query')
                        }
                    }
                })
                $failure = Test-Completion $body $matchedPreset.body
                if (-not $failure) { break }
                if ($failure.InvalidCompletion) {
                    Write-Host "That didn't work: $($failure.Message)"
                } elseif ($failure.Status -notin 400, 404, 422) {
                    Write-Host "Couldn't check web search with this model right now; carrying on."
                    break
                }
                Write-Host "This model can't use tools, so web search won't work with it. You can pick another model, or carry on without search."
                if (-not $NonInteractive) {
                    Write-Host '1 change the model, 2 carry on'
                    if ((Read-Choice 'Choice' 2) -eq 1) {
                        $next = 'model'
                        continue
                    }
                }
                $toolsEnabled = $false
                Write-Host "buddy will chat without tools: no web search, and it can't touch this PC."
                break
            }
            $reason = (@($failure.Status, $failure.Message) | Where-Object { $_ }) -join ' '
            Write-Host "That didn't work: $reason"
            if ($NonInteractive) { exit 1 }
            Write-Host 'Key check failed: check the key and service, then try again.'
            Write-Host 'Tip: copy the whole key from the provider key page (not the page address or your password); extra spaces or quotes around a pasted key are trimmed for you.'
            Write-Host '1 try a different key, 2 change the model, 3 change the service, 4 quit'
            $next = @('key', 'model', 'service', 'quit')[(Read-Choice 'Choice' 4) - 1]
            if ($next -eq 'quit') { exit 1 }
        }
    }

    $retention = if ($saved -and $saved.PSObject.Properties['retention'] -and $saved.retention) { [string]$saved.retention } else { 'keep' }
    $phoneAutostart = [bool]($saved -and $saved.PSObject.Properties['phoneAutostart'] -and $saved.phoneAutostart)
    if (-not $NonInteractive -and -not $SwitchOnly) {
        $savedLevel = if ($saved -and $saved.PSObject.Properties['level']) { [string]$saved.level } else { '' }
        $Level = Read-BuddyFreedomLevel -BeginnerMode $beginnerMode -SavedLevel $savedLevel -ProfileDir $profileDir
        Write-Host 'Chat history is saved on this computer so you can come back to it. How long should buddy keep it?'
        Write-Host '1 keep chats until I clear them (default)'
        Write-Host '2 clear chats older than 7 days automatically'
        Write-Host '3 clear chats older than 30 days automatically'
        Write-Host '4 clear chats every time buddy closes'
        $currentRetention = switch ($retention) { '7' { 2 } '30' { 3 } 'close' { 4 } default { 1 } }
        $retention = @('keep', '7', '30', 'close')[(Read-Choice 'Chat history' 4 $currentRetention) - 1]
        if (-not $serverSetup -and -not $beginnerMode) {
            Write-Host 'Start Phone buddy automatically when you sign in to Windows?'
            Write-Host '1 no, start it only when I open buddy or ask (default)'
            Write-Host '2 yes, restart it when I sign in'
            $currentStart = if ($phoneAutostart) { 2 } else { 1 }
            $phoneAutostart = (Read-Choice 'Phone buddy at login' 2 $currentStart) -eq 2
        }
    }
    if (-not $Level) { $Level = if ($saved -and $saved.PSObject.Properties['level'] -and $saved.level) { [string]$saved.level } else { 'ask' } }
    $Level = $Level.ToLowerInvariant()
    if ($skipped) {
        $matchedPreset = $starterPreset
        $toolsEnabled = $true
    }
    $isFreeSetup = Test-BuddyFreePreset $matchedPreset
    $searchKey = if ($NonInteractive) {
        if ($ClearKeenableKey) {
            'clear'
        } elseif ($PSBoundParameters.ContainsKey('KeenableKeyFile')) {
            $value = [IO.File]::ReadAllText((Get-Item -LiteralPath $KeenableKeyFile).FullName).TrimEnd([char[]]"`r`n")
            if (-not $value.StartsWith('keen_', [StringComparison]::Ordinal)) { throw $invalidSearchKey }
            $value
        }
    } elseif (-not $SwitchOnly -and -not $failure -and -not $beginnerMode -and -not $isFreeSetup) {
        Read-KeenableKey
    }
    $personalityId = Read-BuddyPersonalityChoice -AppDir $PSScriptRoot -Previous $previous -Saved $saved -SkipPrompt ($NonInteractive -or $SwitchOnly)
    $unhinged = if ($personalityId -ieq 'bro') { Read-BuddyUnhingedChoice -Previous $previous -Saved $saved -SkipPrompt ($NonInteractive -or $SwitchOnly) } else { 3 }
    $levelFile = [IO.Path]::Combine($profileDir, 'levels', $Level)
    if ($toolsEnabled) {
        $rules = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText("$levelFile.json"))
    } else {
        $rules = [ordered]@{action = '*'; resource = '*'; effect = 'deny'}
    }
    $modelMap = if ($skipped -or $isFreeSetup) {
        $limits = if ($matchedPreset -and $matchedPreset.limit) {
            @{context = $matchedPreset.limit.context; output = $matchedPreset.limit.output}
        } else {
            @{context = 65536; output = 8192}
        }
        [ordered]@{ chat = @{ modelID = $Model; limit = $limits } }
    } else {
        Get-ProviderModels $matchedPreset
    }
    $apiKeyRef = if ($usesDpapi) { '{env:BUDDY_API_KEY}' } else { '{file:key.txt}' }
    $instructionFiles = @('level.md', 'persona.md', 'personality.md')
    if ([IO.File]::Exists((Join-Path $configDir 'style.md'))) { $instructionFiles += 'style.md' }
    if ([IO.File]::Exists((Join-Path $configDir 'notes.md'))) { $instructionFiles += 'notes.md' }
    $existingCompaction = $null
    $existingCustomInstructions = @()
    $existingConfigFile = Join-Path $configDir 'opencode.json'
    if ([IO.File]::Exists($existingConfigFile)) {
        try {
            $existingConfig = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($existingConfigFile))
            if ($existingConfig.PSObject.Properties['compaction'] -and $existingConfig.compaction) { $existingCompaction = $existingConfig.compaction }
            if ($existingConfig.PSObject.Properties['instructions'] -and $null -ne $existingConfig.instructions) {
                foreach ($entry in @($existingConfig.instructions)) {
                    $text = [string]$entry
                    if ($text -and (@('level.md', 'persona.md', 'personality.md', 'style.md', 'notes.md') -notcontains $text) -and ($existingCustomInstructions -notcontains $text)) {
                        $existingCustomInstructions += $text
                    }
                }
            }
        } catch {
            Write-BuddyCatch -Context "reading existing compaction settings from $existingConfigFile" -ErrorRecord $_ -Root $root
            $null = Backup-BuddyBrokenFile $existingConfigFile
        }
    }
    foreach ($customInstruction in $existingCustomInstructions) { if ($instructionFiles -notcontains $customInstruction) { $instructionFiles += $customInstruction } }
    $handoffAfter = 2
    if ($previous -and $previous.PSObject.Properties['handoffAfter'] -and $null -ne $previous.handoffAfter) {
        $parsedHandoff = 0
        if ([int]::TryParse([string]$previous.handoffAfter, [ref]$parsedHandoff)) { $handoffAfter = $parsedHandoff }
    }
    $setupOutput = New-BuddySetupOutput $rules $instructionFiles $isFreeSetup $BaseUrl $apiKeyRef $modelMap $matchedPreset $existingCompaction $Provider $Model $Level $toolsEnabled $retention $phoneAutostart $beginnerMode $useCase $simpleMode $personalityId $unhinged $handoffAfter
    $config = $setupOutput.Config
    $settings = $setupOutput.Settings
    New-BuddyPrivateDirectory $root
    New-BuddyPrivateDirectory (Join-Path $root 'home')
    New-BuddyPrivateDirectory $configDir
    if ($serverSetup) {
        $levelBytes = $utf8.GetBytes((Get-LevelText "$levelFile.md"))
    } else {
        $levelBytes = [IO.File]::ReadAllBytes("$levelFile.md")
    }
    Save-File (Join-Path $configDir 'level.md') $levelBytes -Private
    Save-File (Join-Path $configDir 'persona.md') ($utf8.GetBytes((Get-BuddyPersonaText $PSScriptRoot $useCase))) -Private
    Save-File (Join-Path $configDir 'personality.md') ($utf8.GetBytes((Get-BuddyPersonalityText $PSScriptRoot $personalityId $unhinged))) -Private
    $agents = Join-Path $configDir 'AGENTS.md'
    if (-not [IO.File]::Exists($agents)) { Save-File $agents ([IO.File]::ReadAllBytes((Join-Path $profileDir 'AGENTS.md'))) }
    if ($isFreeSetup) {
        # Keep any saved provider key stored but unused while on the free start.
    } elseif ($usesDpapi) {
        if (-not $skipped -or $apiKey) {
            Set-BuddyCredential $configDir 'provider' $apiKey
            if ([IO.File]::Exists($protectedKey)) { [IO.File]::Delete($protectedKey) }
            if ([IO.File]::Exists($installedKey)) { [IO.File]::Delete($installedKey) }
        }
    } else {
        if (-not $skipped -or $apiKey) { Save-File $installedKey ($utf8.GetBytes($apiKey)) -Private }
    }
    Save-File $settingsFile ($utf8.GetBytes((ConvertTo-Json $settings))) -Private
    if ($usesDpapi) {
        if ($searchKey -ceq 'clear') {
            Remove-BuddyCredential $configDir 'keenable'
            if ([IO.File]::Exists($protectedSearchKey)) { [IO.File]::Delete($protectedSearchKey) }
            if ([IO.File]::Exists($installedSearchKey)) { [IO.File]::Delete($installedSearchKey) }
        } elseif ($searchKey) {
            Set-BuddyCredential $configDir 'keenable' $searchKey
            if ([IO.File]::Exists($protectedSearchKey)) { [IO.File]::Delete($protectedSearchKey) }
            if ([IO.File]::Exists($installedSearchKey)) { [IO.File]::Delete($installedSearchKey) }
        }
    } elseif ($searchKey -ceq 'clear') {
        [IO.File]::Delete($installedSearchKey)
    } elseif ($searchKey) {
        Save-File $installedSearchKey ($utf8.GetBytes($searchKey)) -Private
    }
    $orderedStyleNames = @(Install-BuddyCommandFiles -ConfigDir $configDir -AppDir $PSScriptRoot)
    Save-File (Join-Path $configDir 'opencode.json') ($utf8.GetBytes((ConvertTo-Json $config -Depth 10))) -Private
    if ($previous -and $wasFree -ne $isFreeSetup) { Stop-BuddyOpenCodeServiceForSetup $root }
    $null = Set-BuddyPhoneAutostart $root $phoneAutostart
    if (-not $SwitchOnly) { Invoke-PhoneSetup }
    if (-not $NonInteractive) {
        if ($SwitchOnly) {
            Write-Host "Switched to $Provider - model $Model."
        } else {
            if ($skipped -and -not $isFreeSetup) { Write-Host 'No API key saved yet. Get a free key from a provider link above, or ask in the DevHub Discord, then run buddy --setup.' }
            Write-Host 'What now: type anything to start, or ask "what can I do?" for ideas. Try "sort the files in my work folder into one page", "make me a small program that renames my photos", or "look this up and link your sources".'
            Write-Host 'Type /models to switch models. The Phone buddy icon on your desktop gives a new phone link anytime you need one.'
            if ($serverSetup) {
                Write-Host 'If your phone stops working, run buddy --phone on this server for a fresh link. Keep this server on and online while you use your phone.'
            } else {
                Write-Host 'If your phone stops working, just double-click the Phone buddy icon on your desktop for a fresh link. Keep this PC on, awake and online while you use your phone.'
            }
            $caseInfo = Get-BuddyUseCase $PSScriptRoot $useCase
            Write-Host "Starter prompts for $($caseInfo.name) - copy one into buddy:"
            foreach ($example in $caseInfo.examples) { Write-Host "  - $example" }
            Write-Host "Change buddy's style anytime inside a chat: type $($orderedStyleNames -join ', '). Type /simple for shorter, plainer answers, and /normal to go back."
            Write-Host 'Long chats: buddy compacts automatically so they keep working. Change when with buddy --compact; after 2 compactions buddy starts a fresh chat with a handoff so quality stays high.'
            Write-Host 'Your chats stay on this computer; the AI provider sees messages you send, and buddy never sends them anywhere else.'
            Write-Host 'More starter prompts anytime: buddy --examples. Check limits or connection: buddy --status or buddy --doctor.'
            Write-Host 'Change any of this later with buddy --settings (history, phone at login), buddy --privacy or buddy --setup (key, freedom).'
            Write-Host 'Having trouble? Ask in the DevHub Discord (a direct line to buddy): https://discord.gg/3uSVKsGfNF'
        }
    }
    if (-not $isFreeSetup -and $config.providers.buddy.models.get_Count() -gt 1) { Write-Host "If buddy says it's busy, type /models in buddy to switch to another model." }
    Write-Host 'All set.'
} catch {
    Write-BuddyCatch -Context 'running setup' -ErrorRecord $_ -Root $root; Write-Host $_.Exception.Message; exit 1
}
exit 0
