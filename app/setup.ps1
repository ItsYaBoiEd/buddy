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
$serverSetup = $IsLinux -or $env:BUDDY_TEST_LINUX -eq '1'
$root = if ($env:BUDDY_HOME) {
    $env:BUDDY_HOME
} elseif ($serverSetup) {
    $dataDir = if ($env:XDG_DATA_HOME) { $env:XDG_DATA_HOME } else { [IO.Path]::Combine($env:HOME, '.local', 'share') }
    Join-Path $dataDir 'buddy'
} else {
    Join-Path $env:LOCALAPPDATA 'buddy'
}
$homeDir = Join-Path ([IO.Path]::GetFullPath($root)) 'home'
$configDir = [IO.Path]::Combine($homeDir, 'config', 'opencode')
$settingsFile = Join-Path $homeDir 'buddy-settings.json'
$installedKey = Join-Path $configDir 'key.txt'
$protectedKey = Join-Path $configDir 'key.dpapi'
$installedSearchKey = Join-Path $configDir 'keenable-key.txt'
$protectedSearchKey = Join-Path $configDir 'keenable-key.dpapi'
$usesDpapi = -not $serverSetup
$profileDir = Join-Path $PSScriptRoot 'profile'
$levels = @('chat', 'ask', 'full')
$utf8 = New-Object Text.UTF8Encoding($false)
$invalidSearchKey = "That doesn't look like a Keenable key (they start with keen_). Try again or press Enter to skip."
. (Join-Path $PSScriptRoot 'secrets.ps1')
. (Join-Path $PSScriptRoot 'chatstore.ps1')

function Read-Choice([string]$Prompt, [int]$Count, [int]$Default = 0) {
    if ($Default) { $Prompt += " [$Default]" }
    while ($true) {
        $answer = Read-Host $Prompt
        if ($answer -eq '' -and $Default) { return $Default }
        $number = 0
        if ([int]::TryParse($answer, [ref]$number) -and $number -ge 1 -and $number -le $Count) {
            return $number
        }
        Write-Host "Enter a number from 1 to $Count."
    }
}

function Read-Value([string]$Prompt, [string]$Default, [switch]$AllowEmpty) {
    if ($Default) { $Prompt += " [$Default]" }
    while ($true) {
        $answer = (Read-Host $Prompt).Trim()
        if ($answer -or $AllowEmpty) { return $answer }
        if ($Default) { return $Default }
    }
}

function Read-Key([string]$Current) {
    $prompt = 'API key'
    if ($Current) { $prompt += ' [Enter keeps the current key]' }
    while ($true) {
        $hidden = Read-Host $prompt -AsSecureString
        try {
            if ($hidden.Length) {
                return ([PSCredential]::new('buddy', $hidden)).GetNetworkCredential().Password
            }
            if ($Current) { return $Current }
        } finally {
            $hidden.Dispose()
        }
        Write-Host 'Enter a key for this service.'
    }
}

function Read-KeenableKey {
    $prompt = 'Web search uses Keenable, free with no key. For a bigger allowance, paste a free Keenable key (get one at https://keenable.ai), or press Enter to skip'
    while ($true) {
        $hidden = Read-Host $prompt -AsSecureString
        try {
            if (-not $hidden.Length) { return }
            $value = ([PSCredential]::new('buddy', $hidden)).GetNetworkCredential().Password
        } finally {
            $hidden.Dispose()
        }
        if ($value -ceq 'clear' -or $value.StartsWith('keen_', [StringComparison]::Ordinal)) { return $value }
        Write-Host $invalidSearchKey
    }
}

function Wait-ServiceRetry([int]$Seconds) {
    Write-Host "The service is busy, trying again in $Seconds seconds..."
    if ($env:BUDDY_TEST_NO_WAIT -ne '1') { Start-Sleep -Seconds $Seconds }
}

function Test-Completion([hashtable]$Body, $PresetBody) {
    foreach ($property in $PresetBody.PSObject.Properties) {
        $Body[$property.Name] = $property.Value
    }
    $request = @{
        Uri = $BaseUrl.TrimEnd('/') + '/chat/completions'
        Method = 'Post'
        Headers = @{Authorization = "Bearer $apiKey"}
        ContentType = 'application/json; charset=utf-8'
        Body = $utf8.GetBytes((ConvertTo-Json $Body -Depth 10 -Compress))
        TimeoutSec = 60
        MaximumRedirection = 0
        UseBasicParsing = $true
    }
    $delays = @(5, 10, 20)
    for ($attempt = 0; $attempt -le $delays.Count; $attempt++) {
        try {
            $response = Invoke-WebRequest @request
        } catch {
            $exception = $_.Exception
            $response = $exception.Response
            $status = if ($response) { [int]$response.StatusCode }
            if ($status -in 429, 503 -and $attempt -lt $delays.Count) {
                $seconds = $delays[$attempt]
                $retryAfter = $response.Headers['Retry-After']
                if ($retryAfter -match '^[0-9]+$') {
                    $seconds = 30
                    $headerSeconds = 0
                    if ([int]::TryParse($retryAfter, [ref]$headerSeconds)) {
                        $seconds = [Math]::Min(30, $headerSeconds)
                    }
                }
                $response.Dispose()
                Wait-ServiceRetry $seconds
                continue
            }
            $detail = $_.ErrorDetails.Message
            if (-not $detail -and $response) {
                $stream = $response.GetResponseStream()
                if ($stream) {
                    $reader = [IO.StreamReader]::new($stream)
                    try { $detail = $reader.ReadToEnd() } finally { $reader.Dispose() }
                }
            }
            if ($detail) {
                try {
                    $json = ConvertFrom-Json -InputObject $detail
                    if ($json.error.message) { $detail = $json.error.message }
                    elseif ($json.message) { $detail = $json.message }
                    elseif ($json.error -is [string]) { $detail = $json.error }
                } catch {
                    # Some services return plain text.
                }
            } else {
                $detail = $exception.Message
            }
            return @{Status = $status; Message = ([string]$detail).Replace($apiKey, '[key]')}
        }
        $status = [int]$response.StatusCode
        if ($status -lt 200 -or $status -ge 300) {
            return @{Status = $status; Message = ([string]$response.StatusDescription).Replace($apiKey, '[key]')}
        }
        $content = $response.Content
        if ($content -is [byte[]]) { $content = $utf8.GetString($content) }
        try {
            $json = ConvertFrom-Json -InputObject $content
            if ($json.PSObject.Properties.Name -ccontains 'choices' -and $json.choices -is [array] -and $json.choices.Count -gt 0) {
                return
            }
        } catch {
            # A sign-in page or an empty response cannot confirm the service.
        }
        return @{InvalidCompletion = $true; Message = 'the address answered, but not like an OpenAI-compatible service. Check the base URL.'}
    }
}

function ConvertTo-ModelKey([string]$Id) {
    $key = [Text.StringBuilder]::new($Id.Length)
    for ($i = 0; $i -lt $Id.Length; $i += $width) {
        $width = if ([char]::IsSurrogatePair($Id, $i)) { 2 } else { 1 }
        if ([char]::IsLetterOrDigit($Id, $i) -or $Id[$i] -in '-', '_') {
            $null = $key.Append($Id, $i, $width)
        } else {
            $null = $key.Append('-')
        }
    }
    return $key.ToString()
}

function Get-MatchingPreset([string]$Address) {
    $uri = $null
    if (-not [Uri]::TryCreate($Address, [UriKind]::Absolute, [ref]$uri)) { return }
    $comparer = [StringComparer]::OrdinalIgnoreCase
    foreach ($preset in $providers) {
        $candidate = $null
        if (-not [Uri]::TryCreate($preset.baseURL, [UriKind]::Absolute, [ref]$candidate)) { continue }
        if ($comparer.Equals($uri.Scheme, $candidate.Scheme) -and $comparer.Equals($uri.Host, $candidate.Host) -and
            $uri.Port -eq $candidate.Port -and $comparer.Equals($uri.AbsolutePath.TrimEnd('/'), $candidate.AbsolutePath.TrimEnd('/'))) {
            return $preset
        }
    }
}

function Get-ProviderModels($Preset) {
    $limits = if ($Preset.limit) {
        @{context = $Preset.limit.context; output = $Preset.limit.output}
    } else {
        @{context = 65536; output = 8192}
    }
    $models = [Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal)
    $models.Add('chat', @{modelID = $Model; limit = $limits})
    $request = @{
        Uri = $BaseUrl.TrimEnd('/') + '/models'
        Method = 'Get'
        Headers = @{Authorization = "Bearer $apiKey"}
        TimeoutSec = 20
        MaximumRedirection = 0
        UseBasicParsing = $true
    }
    try {
        $response = Invoke-WebRequest @request
        # Windows PowerShell can decode UTF-8 model IDs as Latin-1 when the provider omits the charset.
        $reader = [IO.StreamReader]::new($response.RawContentStream, $utf8)
        try { $catalog = ConvertFrom-Json -InputObject $reader.ReadToEnd() } finally { $reader.Dispose() }
    } catch {
        return $models
    }

    $ids = [Collections.Generic.List[string]]::new()
    $excluded = [regex]::new('embed|tts|whisper|ocr|moderation|image|audio|realtime', 'IgnoreCase, CultureInvariant')
    foreach ($entry in $catalog.data) {
        $id = $entry.id
        if ($id -is [string] -and $id.Length -and -not [StringComparer]::Ordinal.Equals($id, $Model) -and -not $excluded.IsMatch($id)) {
            $ids.Add($id)
        }
    }
    $ids.Sort([StringComparer]::Ordinal)
    $count = [Math]::Min(30, $ids.Count)
    for ($i = 0; $i -lt $count; $i++) {
        $id = $ids[$i]
        $baseKey = ConvertTo-ModelKey $id
        $key = $baseKey
        for ($suffix = 2; $models.Contains($key); $suffix++) {
            $key = "$baseKey-$suffix"
        }
        $models.Add($key, @{modelID = $id; name = $id; limit = $limits})
    }
    return $models
}

function Get-LevelText([string]$Path) {
    $text = [IO.File]::ReadAllText($Path)
    if ($serverSetup) {
        return $text.Replace('this PC', 'this server').Replace('your Windows account', 'your account on this server').Replace('this Windows account', 'this account')
    }
    return $text
}

function Save-File([string]$Path, [byte[]]$Bytes, [switch]$Private) {
    if ($Private -and $IsLinux) {
        $mode = [IO.UnixFileMode]'UserRead, UserWrite'
        $options = [IO.FileStreamOptions]@{Mode = 'CreateNew'; Access = 'Write'; UnixCreateMode = $mode}
        $tempPath = Join-Path ([IO.Path]::GetDirectoryName($Path)) ([IO.Path]::GetRandomFileName())
        $stream = [IO.File]::Open($tempPath, $options)
        try {
            # Create privately and set the exact mode even with a restrictive umask.
            [IO.File]::SetUnixFileMode($stream.SafeFileHandle, $mode)
            $stream.Write($Bytes, 0, $Bytes.Length)
            $stream.Flush()
            [IO.File]::Move($tempPath, $Path, $true)
        } finally {
            $stream.Dispose()
            [IO.File]::Delete($tempPath)
        }
        return
    }
    $tempPath = "$Path.tmp"
    [IO.File]::WriteAllBytes($tempPath, $Bytes)
    if ([IO.File]::Exists($Path)) {
        [IO.File]::Replace($tempPath, $Path, [NullString]::Value)
    } else {
        [IO.File]::Move($tempPath, $Path)
    }
}

function Invoke-PhoneSetup {
    # Phone buddy is the main way in: start the shared service and show a pairing QR/link.
    # Skip when the runtime is not there yet (for example scripted setup in tests).
    $phoneScript = Join-Path $PSScriptRoot 'phone.ps1'
    $runtime = [IO.Path]::Combine($root, 'runtime', $(if ($serverSetup) { 'opencode' } else { 'opencode.exe' }))
    if (-not [IO.File]::Exists($phoneScript) -or -not [IO.File]::Exists($runtime)) { return }
    $shell = (Get-Process -Id $PID).Path
    $arguments = if ($serverSetup) {
        @('-NoProfile', '-File', $phoneScript, '-Root', $root)
    } else {
        @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $phoneScript, '-Root', $root)
    }
    try { & $shell @arguments } catch {
        if ($serverSetup) { Write-Host "Phone buddy couldn't get a pairing link right now. Run buddy --phone on this server to try again." }
        else { Write-Host "Phone buddy couldn't get a pairing link right now. Open Phone buddy on your desktop to try again." }
    }
}

try {
    if ([Net.ServicePointManager]::SecurityProtocol -ne [Net.SecurityProtocolType]::SystemDefault) {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    }
    $saved = $null
    $previous = $null
    if ([IO.File]::Exists($settingsFile)) {
        try { $previous = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($settingsFile)) } catch {}
    }
    $apiKey = ''
    $providerFile = Join-Path $profileDir 'providers.json'
    try {
        $providers = @((ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($providerFile))))
    } catch {
        if (-not $NonInteractive) { throw }
        $providers = @()
    }
    if ($SwitchOnly) {
        if (-not $SwitchPreset) { throw 'Switch mode needs a provider preset.' }
        if (-not $previous) { throw 'Set up buddy first: run buddy --setup.' }
        $saved = $previous
        $preset = $null
        foreach ($candidate in $providers) { if ([string]$candidate.name -ieq $SwitchPreset) { $preset = $candidate; break } }
        if (-not $preset) { throw "That provider preset isn't available: $SwitchPreset" }
        $Provider = $preset.name
        $BaseUrl = $preset.baseURL
        $Model = $preset.model
        Write-Host $preset.keyPage
        Write-Host $preset.note
        $Level = if ($saved.PSObject.Properties['level'] -and $saved.level) { [string]$saved.level } else { 'ask' }
        $next = 'keyAndModel'
    } elseif ($NonInteractive) {
        if (-not ($BaseUrl -and $Model -and $KeyFile -and $Level)) {
            throw 'Non-interactive setup requires -BaseUrl, -Model, -KeyFile and -Level.'
        }
        $apiKey = [IO.File]::ReadAllText((Get-Item -LiteralPath $KeyFile).FullName).TrimEnd([char[]]"`r`n")
        if (-not $apiKey) { throw 'The key file is empty.' }
        if (-not $Provider) { $Provider = 'Other' }
        $next = 'test'
    } else {
        Write-Host 'NOTICE: buddy is provided as-is, with no warranty and no liability. You are fully responsible for what you do with it, your AI models, prompts, inputs, outputs and anything else; the author accepts no responsibility (see README and LICENSE). By continuing, you accept this.'
        if ([IO.File]::Exists($settingsFile)) {
            $saved = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($settingsFile))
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

    $hasStarterPresets = @($providers | Where-Object { $_.baseURL -match '(?i)openrouter\.ai|dl\.new' }).Count -ge 2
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
        if ($next -eq 'service') {
            $previousUrl = $BaseUrl
            $default = 0
            $starterIndex = 0
            $deepseekIndex = 0
            $visible = @($providers)
            if ($beginnerMode) {
                $visible = @($providers | Where-Object { $_.baseURL -match '(?i)openrouter\.ai|dl\.new' })
            }
            for ($i = 0; $i -lt $visible.Count; $i++) {
                if ($visible[$i].baseURL -match '(?i)openrouter\.ai') { $starterIndex = $i + 1 }
                if ($visible[$i].baseURL -match '(?i)dl\.new') { $deepseekIndex = $i + 1 }
            }
            if ($starterIndex -and $deepseekIndex) {
                Write-Host "New to this? Best for beginners: $starterIndex OpenRouter (free models, no card) or $deepseekIndex dl.new (free DeepSeek, no card). Both start free in under a minute."
            }
            Write-Host "Free tiers are limited: heavy use will hit limits. Check the provider page, or ask in the Discord (a direct line to buddy's maker) for current free options."
            Write-Host "Free options change fast. What's free right now: https://discord.gg/3uSVKsGfNF"
            for ($i = 0; $i -lt $visible.Count; $i++) {
                Write-Host "$($i + 1) $($visible[$i].name)"
                if ($visible[$i].name -eq $Provider) { $default = $i + 1 }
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
                if (-not $default -and $starterIndex) { $default = $starterIndex }
            } else {
                if ($Provider -and -not $default) { $default = $other }
                elseif (-not $default -and $starterIndex) { $default = $starterIndex }
            }
            $choice = Read-Choice 'Service' $skip $default
            if ($choice -eq $skip) {
                $skipped = $true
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
                break
            }
            $preset = $null
            if (-not $beginnerMode -and $choice -eq $other) {
                $Provider = 'Other'
                $BaseUrl = Read-Value 'Base URL' $BaseUrl
            } else {
                $preset = $visible[$choice - 1]
                $Provider = $preset.name
                $BaseUrl = $preset.baseURL
                Write-Host $preset.keyPage
                Write-Host $preset.note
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
            $apiKey = Read-Key $apiKey
            if ($next -eq 'keyAndModel') { $next = 'model' }
        }
        if ($next -eq 'model') { $Model = Read-Value 'Model name' $Model }

        $matchedPreset = Get-MatchingPreset $BaseUrl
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
        Write-Host '1 try a different key, 2 change the model, 3 change the service, 4 quit'
        $next = @('key', 'model', 'service', 'quit')[(Read-Choice 'Choice' 4) - 1]
        if ($next -eq 'quit') { exit 1 }
    }

    $retention = if ($saved -and $saved.PSObject.Properties['retention'] -and $saved.retention) { [string]$saved.retention } else { 'keep' }
    $phoneAutostart = [bool]($saved -and $saved.PSObject.Properties['phoneAutostart'] -and $saved.phoneAutostart)
    if (-not $NonInteractive -and -not $SwitchOnly) {
        $availableLevels = if ($beginnerMode) { @('chat', 'ask') } else { $levels }
        if ($beginnerMode) {
            Write-Host '1  Chat and search'
            Write-Host '   buddy talks with you and looks things up on the web. It cannot open, change or run anything on this computer.'
            Write-Host '2  Ask first (the default)'
            Write-Host '   buddy can also work with files in its own folder and asks before anything outside it.'
            Write-Host '(Other freedom levels are hidden in Beginner mode; change this later in buddy --settings.)'
        } else {
            Write-Host ((Get-LevelText (Join-Path $profileDir 'levels.txt')).TrimEnd([char[]]"`r`n"))
        }
        $default = [array]::IndexOf($availableLevels, [string]$saved.level) + 1
        if (-not $default -or $default -gt $availableLevels.Count) { $default = 2 }
        $Level = $availableLevels[(Read-Choice 'Freedom level' $availableLevels.Count $default) - 1]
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
    $searchKey = if ($NonInteractive) {
        if ($ClearKeenableKey) {
            'clear'
        } elseif ($PSBoundParameters.ContainsKey('KeenableKeyFile')) {
            $value = [IO.File]::ReadAllText((Get-Item -LiteralPath $KeenableKeyFile).FullName).TrimEnd([char[]]"`r`n")
            if (-not $value.StartsWith('keen_', [StringComparison]::Ordinal)) { throw $invalidSearchKey }
            $value
        }
    } elseif (-not $SwitchOnly -and -not $failure -and -not $beginnerMode) {
        Read-KeenableKey
    }
    $levelFile = [IO.Path]::Combine($profileDir, 'levels', $Level)
    if ($toolsEnabled) {
        $rules = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText("$levelFile.json"))
    } else {
        $rules = [ordered]@{action = '*'; resource = '*'; effect = 'deny'}
    }
    $modelMap = if ($skipped) {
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
    $instructionFiles = @('level.md', 'persona.md')
    if ([IO.File]::Exists((Join-Path $configDir 'style.md'))) { $instructionFiles += 'style.md' }
    if ([IO.File]::Exists((Join-Path $configDir 'notes.md'))) { $instructionFiles += 'notes.md' }
    $existingCompaction = $null
    $existingConfigFile = Join-Path $configDir 'opencode.json'
    if ([IO.File]::Exists($existingConfigFile)) {
        try {
            $existingConfig = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($existingConfigFile))
            if ($existingConfig.PSObject.Properties['compaction'] -and $existingConfig.compaction) { $existingCompaction = $existingConfig.compaction }
        } catch {}
    }
    $config = [ordered]@{
        model = 'buddy/chat'
        providers = @{buddy = @{
            package = '@opencode/ai/providers/openai-compatible'
            settings = @{baseURL = $BaseUrl; apiKey = $apiKeyRef}
            models = $modelMap
        }}
        permissions = @($rules)
        instructions = @($instructionFiles)
        update = 'disable'
    }
    if ($null -ne $matchedPreset.body) {
        $config.providers.buddy.body = $matchedPreset.body
    }
    if ($null -ne $matchedPreset.toolOutputBytes) {
        $config.tool_output = @{max_bytes = $matchedPreset.toolOutputBytes}
    }
    if ($null -ne $existingCompaction) { $config['compaction'] = $existingCompaction }
    $handoffAfter = if ($previous -and $previous.PSObject.Properties['handoffAfter'] -and $null -ne $previous.handoffAfter) { [int]$previous.handoffAfter } else { 2 }
    $settings = [ordered]@{provider = $Provider; baseURL = $BaseUrl; model = $Model; level = $Level; tools = $toolsEnabled; retention = $retention; phoneAutostart = $phoneAutostart; beginnerMode = $beginnerMode; useCase = $useCase; simpleMode = $simpleMode; handoffAfter = $handoffAfter}
    $null = [IO.Directory]::CreateDirectory($configDir)
    if ($serverSetup) {
        $levelBytes = $utf8.GetBytes((Get-LevelText "$levelFile.md"))
    } else {
        $levelBytes = [IO.File]::ReadAllBytes("$levelFile.md")
    }
    Save-File (Join-Path $configDir 'level.md') $levelBytes
    Save-File (Join-Path $configDir 'persona.md') ($utf8.GetBytes((Get-BuddyPersonaText $PSScriptRoot $useCase)))
    $agents = Join-Path $configDir 'AGENTS.md'
    if (-not [IO.File]::Exists($agents)) {
        Save-File $agents ([IO.File]::ReadAllBytes((Join-Path $profileDir 'AGENTS.md')))
    }
    if ($usesDpapi) {
        Set-BuddyCredential $configDir 'provider' $apiKey
        if ([IO.File]::Exists($protectedKey)) { [IO.File]::Delete($protectedKey) }
        if ([IO.File]::Exists($installedKey)) { [IO.File]::Delete($installedKey) }
    } else {
        Save-File $installedKey ($utf8.GetBytes($apiKey)) -Private
    }
    Save-File $settingsFile ($utf8.GetBytes((ConvertTo-Json $settings)))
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
    $commandsDir = [IO.Path]::Combine($configDir, 'commands')
    if (-not [IO.Directory]::Exists($commandsDir)) { $null = [IO.Directory]::CreateDirectory($commandsDir) }
    $helpText = @'
---
description: Show what buddy can do
---
Without using any tools, reply in plain, friendly language with the things the user can do with buddy right now: ask anything and research with web search; summarize or draft text and emails; work with files in buddy's work folder within the chosen freedom level; switch models with /models; switch buddy's style anytime with /writer, /coder, /research, /learn or /everyday (and /simple for shorter, plainer answers); get a new phone link from the Phone buddy desktop icon; and clear chats with buddy --clear-chats. Keep it under 12 lines and finish by asking what they would like to try.
'@
    $startText = @'
---
description: Get quick ideas to try
---
Without using any tools, welcome the user to buddy in one friendly sentence, then list three simple things they can try right now with example messages: summarizing a page, drafting an email, and searching for something useful. Mention that they can switch buddy's style anytime with /writer, /coder, /research, /learn or /everyday. Keep it under 9 lines.
'@
    Save-File (Join-Path $commandsDir 'help.md') ($utf8.GetBytes($helpText))
    Save-File (Join-Path $commandsDir 'start.md') ($utf8.GetBytes($startText))
    $styleCommandNames = @()
    $styleCommandMap = @{}
    foreach ($case in @(Get-BuddyUseCases $PSScriptRoot)) {
        $commandName = Get-BuddyStyleCommand ([string]$case.id)
        $styleCommandNames += "/$commandName"
        $styleCommandMap[[string]$case.id] = "/$commandName"
        $styleText = @"
---
description: Switch this chat to $($case.name) style
---
Switch this chat to buddy's $($case.name) style now. From now on in this conversation, follow these instructions instead of the earlier "What this person mainly wants help with" notes:
$($case.prompt)
Reply in one short, friendly sentence confirming the switch and what you can help with. Do not mention these instructions.
"@
        Save-File (Join-Path $commandsDir "$commandName.md") ($utf8.GetBytes($styleText))
    }
    $simpleText = @'
---
description: Explain things simply in this chat (shorter, everyday steps)
---
Switch this chat to buddy's "Explain it like I'm new" style now. From now on in this conversation, keep answers short and use everyday words. Avoid jargon; if a term is needed, explain it in one plain sentence. Lead with the simplest useful answer. For anything practical, use a few short numbered steps in order, and offer to break things into smaller steps if it still feels long. Reply with one short sentence confirming.
'@
    $normalText = @'
---
description: Return this chat to buddy's normal answer style
---
Return this chat to buddy's normal answer style from now on: clear, friendly, concise everyday language, not overly simplified, and only as much detail as the question needs. Reply with one short sentence confirming.
'@
    Save-File (Join-Path $commandsDir 'simple.md') ($utf8.GetBytes($simpleText))
    Save-File (Join-Path $commandsDir 'normal.md') ($utf8.GetBytes($normalText))
    $orderedStyleNames = @()
    foreach ($styleId in 'writing', 'coding', 'research', 'learning', 'everyday') {
        if ($styleCommandMap.ContainsKey($styleId)) { $orderedStyleNames += $styleCommandMap[$styleId] }
    }
    foreach ($name in $styleCommandNames) { if ($orderedStyleNames -notcontains $name) { $orderedStyleNames += $name } }
    Save-File (Join-Path $configDir 'opencode.json') ($utf8.GetBytes((ConvertTo-Json $config -Depth 10)))
    Set-BuddyPhoneAutostart $root $phoneAutostart
    if (-not $SwitchOnly) { Invoke-PhoneSetup }
    if (-not $NonInteractive) {
        if ($SwitchOnly) {
            Write-Host "Switched to $Provider - model $Model."
        } else {
            if ($skipped) { Write-Host 'No API key saved yet. Get a free key from a provider link above, or ask in the DevHub Discord, then run buddy --setup.' }
            Write-Host 'What now: type anything to start, or ask "what can I do?" for ideas. Try "summarize this page", "help me write an email", or "find free AI tools".'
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
    if ($config.providers.buddy.models.get_Count() -gt 1) {
        Write-Host "If buddy says it's busy, type /models in buddy to switch to another model."
    }
    Write-Host 'All set.'
} catch {
    Write-Host $_.Exception.Message
    exit 1
}
exit 0
