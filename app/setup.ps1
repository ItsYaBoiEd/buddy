[CmdletBinding(DefaultParameterSetName = 'SetSearchKey')]
param(
    [string]$BaseUrl,
    [string]$Model,
    [string]$KeyFile,
    [ValidateSet('chat', 'ask', 'full')][string]$Level,
    [string]$Provider,
    [switch]$NonInteractive,
    [Parameter(ParameterSetName = 'SetSearchKey')][string]$KeenableKeyFile,
    [Parameter(ParameterSetName = 'ClearSearchKey')][switch]$ClearKeenableKey
)

$ErrorActionPreference = 'Stop'
$root = if ($env:BUDDY_HOME) { $env:BUDDY_HOME } else { Join-Path $env:LOCALAPPDATA 'buddy' }
$homeDir = Join-Path ([IO.Path]::GetFullPath($root)) 'home'
$configDir = Join-Path $homeDir 'config\opencode'
$settingsFile = Join-Path $homeDir 'buddy-settings.json'
$installedKey = Join-Path $configDir 'key.txt'
$profileDir = Join-Path $PSScriptRoot 'profile'
$levels = @('chat', 'ask', 'full')
$utf8 = New-Object Text.UTF8Encoding($false)
$invalidSearchKey = "That doesn't look like a Keenable key (they start with keen_). Try again or press Enter to skip."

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

function Read-Value([string]$Prompt, [string]$Default) {
    if ($Default) { $Prompt += " [$Default]" }
    while ($true) {
        $answer = (Read-Host $Prompt).Trim()
        if ($answer) { return $answer }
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

function Test-Completion([hashtable]$Body) {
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

function Save-File([string]$Path, [byte[]]$Bytes) {
    $tempPath = "$Path.tmp"
    [IO.File]::WriteAllBytes($tempPath, $Bytes)
    if ([IO.File]::Exists($Path)) {
        [IO.File]::Replace($tempPath, $Path, [NullString]::Value)
    } else {
        [IO.File]::Move($tempPath, $Path)
    }
}

try {
    if ([Net.ServicePointManager]::SecurityProtocol -ne [Net.SecurityProtocolType]::SystemDefault) {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    }
    $saved = $null
    $apiKey = ''
    $providerFile = Join-Path $profileDir 'providers.json'
    try {
        $providers = @((ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($providerFile))))
    } catch {
        if (-not $NonInteractive) { throw }
        $providers = @()
    }
    if ($NonInteractive) {
        if (-not ($BaseUrl -and $Model -and $KeyFile -and $Level)) {
            throw 'Non-interactive setup requires -BaseUrl, -Model, -KeyFile and -Level.'
        }
        $apiKey = [IO.File]::ReadAllText((Get-Item -LiteralPath $KeyFile).FullName).TrimEnd([char[]]"`r`n")
        if (-not $apiKey) { throw 'The key file is empty.' }
        if (-not $Provider) { $Provider = 'Other' }
        $next = 'test'
    } else {
        if ([IO.File]::Exists($settingsFile)) {
            $saved = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($settingsFile))
            $Provider = $saved.provider
            $BaseUrl = $saved.baseURL
            $Model = $saved.model
        }
        $next = 'service'
    }

    $toolsEnabled = $true
    while ($true) {
        if ($next -eq 'service') {
            $previousUrl = $BaseUrl
            $default = 0
            Write-Host "Free options change fast. What's free right now: https://discord.gg/3uSVKsGfNF"
            for ($i = 0; $i -lt $providers.Count; $i++) {
                Write-Host "$($i + 1) $($providers[$i].name)"
                if ($providers[$i].name -eq $Provider) { $default = $i + 1 }
            }
            $other = $providers.Count + 1
            Write-Host "$other Other (any OpenAI-compatible service)"
            if ($Provider -and -not $default) { $default = $other }
            $choice = Read-Choice 'Service' $other $default
            $preset = $null
            if ($choice -eq $other) {
                $Provider = 'Other'
                $BaseUrl = Read-Value 'Base URL' $BaseUrl
            } else {
                $preset = $providers[$choice - 1]
                $Provider = $preset.name
                $BaseUrl = $preset.baseURL
                Write-Host $preset.keyPage
                Write-Host $preset.note
            }
            if (([string]$previousUrl).TrimEnd('/') -cne $BaseUrl.TrimEnd('/')) {
                $apiKey = ''
                if (-not $saved) { $Model = $preset.model }
            }
            if (-not $apiKey -and $saved -and $BaseUrl.TrimEnd('/') -ceq $saved.baseURL.TrimEnd('/') -and [IO.File]::Exists($installedKey)) {
                $apiKey = [IO.File]::ReadAllText($installedKey)
            }
            $next = 'keyAndModel'
        }
        if ($next -in 'keyAndModel', 'key') {
            $apiKey = Read-Key $apiKey
            if ($next -eq 'keyAndModel') { $next = 'model' }
        }
        if ($next -eq 'model') { $Model = Read-Value 'Model name' $Model }

        $body = @{
            model = $Model
            messages = @(@{role = 'user'; content = 'Reply with the single word OK.'})
        }
        $failure = Test-Completion $body
        if (-not $failure) {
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
            $failure = Test-Completion $body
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
        Write-Host '1 try a different key, 2 change the model, 3 change the service, 4 quit'
        $next = @('key', 'model', 'service', 'quit')[(Read-Choice 'Choice' 4) - 1]
        if ($next -eq 'quit') { exit 1 }
    }

    if (-not $NonInteractive) {
        Write-Host ([IO.File]::ReadAllText((Join-Path $profileDir 'levels.txt')).TrimEnd([char[]]"`r`n"))
        $default = [array]::IndexOf($levels, [string]$saved.level) + 1
        if (-not $default) { $default = 2 }
        $Level = $levels[(Read-Choice 'Freedom level' 3 $default) - 1]
    }
    $Level = $Level.ToLowerInvariant()
    $searchKey = if ($NonInteractive) {
        if ($ClearKeenableKey) {
            'clear'
        } elseif ($PSBoundParameters.ContainsKey('KeenableKeyFile')) {
            $value = [IO.File]::ReadAllText((Get-Item -LiteralPath $KeenableKeyFile).FullName).TrimEnd([char[]]"`r`n")
            if (-not $value.StartsWith('keen_', [StringComparison]::Ordinal)) { throw $invalidSearchKey }
            $value
        }
    } elseif (-not $failure) {
        Read-KeenableKey
    }
    $levelFile = Join-Path $profileDir "levels\$Level"
    if ($toolsEnabled) {
        $rules = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText("$levelFile.json"))
    } else {
        $rules = [ordered]@{action = '*'; resource = '*'; effect = 'deny'}
    }
    $matchedPreset = Get-MatchingPreset $BaseUrl
    $config = [ordered]@{
        model = 'buddy/chat'
        providers = @{buddy = @{
            package = '@opencode/ai/providers/openai-compatible'
            settings = @{baseURL = $BaseUrl; apiKey = '{file:key.txt}'}
            models = Get-ProviderModels $matchedPreset
        }}
        permissions = @($rules)
        instructions = @('level.md')
        update = 'disable'
    }
    if ($null -ne $matchedPreset.toolOutputBytes) {
        $config.tool_output = @{max_bytes = $matchedPreset.toolOutputBytes}
    }
    $settings = [ordered]@{provider = $Provider; baseURL = $BaseUrl; model = $Model; level = $Level; tools = $toolsEnabled}
    $null = [IO.Directory]::CreateDirectory($configDir)
    Save-File (Join-Path $configDir 'level.md') ([IO.File]::ReadAllBytes("$levelFile.md"))
    $agents = Join-Path $configDir 'AGENTS.md'
    if (-not [IO.File]::Exists($agents)) {
        Save-File $agents ([IO.File]::ReadAllBytes((Join-Path $profileDir 'AGENTS.md')))
    }
    Save-File $installedKey ($utf8.GetBytes($apiKey))
    Save-File $settingsFile ($utf8.GetBytes((ConvertTo-Json $settings)))
    $searchKeyPath = Join-Path $configDir 'keenable-key.txt'
    if ($searchKey -ceq 'clear') {
        [IO.File]::Delete($searchKeyPath)
    } elseif ($searchKey) {
        Save-File $searchKeyPath ($utf8.GetBytes($searchKey))
    }
    Save-File (Join-Path $configDir 'opencode.json') ($utf8.GetBytes((ConvertTo-Json $config -Depth 10)))
    if ($config.providers.buddy.models.get_Count() -gt 1) {
        Write-Host "If buddy says it's busy, type /models in buddy to switch to another model."
    }
    Write-Host 'All set.'
} catch {
    Write-Host $_.Exception.Message
    exit 1
}
exit 0
