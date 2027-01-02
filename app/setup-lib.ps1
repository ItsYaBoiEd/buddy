# Helpers shared by setup.ps1: prompts, provider probes, file saves and phone pairing.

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

function ConvertTo-CleanKey([string]$Value) {
    $key = ([string]$Value).Trim()
    if ($key.Length -ge 2 -and (($key.StartsWith('"') -and $key.EndsWith('"')) -or ($key.StartsWith("'") -and $key.EndsWith("'")))) {
        $key = $key.Substring(1, $key.Length - 2).Trim()
    }
    if ($key -match '^(?i)bearer\s+(.+)$') { $key = $Matches[1].Trim() }
    return $key
}

function Open-BuddyBrowser([string]$Url) {
    if ($env:BUDDY_NO_OPEN_BROWSER -eq '1') { return $false }
    try {
        if ($env:OS -eq 'Windows_NT') {
            Start-Process $Url | Out-Null
            return $true
        }
        $command = if ($IsMacOS -or $env:BUDDY_TEST_MACOS -eq '1') { 'open' } else { 'xdg-open' }
        if (Get-Command $command -ErrorAction SilentlyContinue) {
            & $command $Url 2>$null | Out-Null
            return ($LASTEXITCODE -eq 0)
        }
    } catch {
        Write-BuddyCatch -Context "opening the browser for $Url" -ErrorRecord $_
    }
    return $false
}

function Show-BuddyKeyHelp([string]$KeyPage) {
    if ($env:BUDDY_TEST_NO_WAIT -eq '1' -or -not (Test-BuddyInteractive)) { return }
    if ($KeyPage -and $KeyPage -match '^https?://') {
        Write-Host ''
        Write-Host "How to get a key: open $KeyPage in your browser, sign in or create an account, create an API key, then copy the whole key (not the page address)."
        if ($env:BUDDY_NO_OPEN_BROWSER -ne '1') {
            if (Open-BuddyBrowser $KeyPage) {
                Write-Host 'buddy opened that page in your browser. If it did not open, copy the link above into your browser.'
            } else {
                Write-Host 'If your browser did not open, copy the link above into your browser.'
            }
        }
        Write-Host ''
    }
    Write-Host 'Paste the key at the prompt (Ctrl+V, or right-click and Paste), then press Enter. It stays hidden while you type.'
}

function Set-BuddyKeyPage([string]$KeyPage) {
    $script:BuddyKeyPage = [string]$KeyPage
    $script:BuddyKeyHelpShown = $false
}

function Show-BuddyPresetKeyPage($Preset) {
    Set-BuddyKeyPage ([string]$Preset.keyPage)
    Write-Host "Key page: $($Preset.keyPage)"
    Write-Host $Preset.note
}

function Read-BuddyPersonalityChoice {
    param([string]$AppDir, $Previous = $null, $Saved = $null, [bool]$SkipPrompt = $false)
    $items = @(Get-BuddyPersonalities $AppDir)
    $defaultId = 'friendly'
    if ($Saved -and $Saved.PSObject.Properties['personality'] -and $Saved.personality) { $defaultId = [string]$Saved.personality }
    elseif ($Previous -and $Previous.PSObject.Properties['personality'] -and $Previous.personality) { $defaultId = [string]$Previous.personality }
    $default = 1
    for ($i = 0; $i -lt $items.Count; $i++) { if ([string]$items[$i].id -ieq $defaultId) { $default = $i + 1 } }
    if ($SkipPrompt) { return [string]$items[$default - 1].id }
    Write-Host 'How should buddy talk to you? This applies to all your chats; you can change it later with buddy --setup.'
    for ($i = 0; $i -lt $items.Count; $i++) {
        Write-Host "$($i + 1) $($items[$i].name) - $($items[$i].description)"
        if ($items[$i].PSObject.Properties['example'] -and $items[$i].example) { Write-Host "   Example: `"$($items[$i].example)`"" }
    }
    $choice = Read-Choice 'Personality' $items.Count $default
    return [string]$items[$choice - 1].id
}

function Read-BuddyUnhingedChoice {
    param($Previous = $null, $Saved = $null, [bool]$SkipPrompt = $false)
    $default = 3
    if ($Saved -and $Saved.PSObject.Properties['unhinged'] -and $Saved.unhinged) { $default = [int]$Saved.unhinged }
    elseif ($Previous -and $Previous.PSObject.Properties['unhinged'] -and $Previous.unhinged) { $default = [int]$Previous.unhinged }
    if ($default -lt 1 -or $default -gt 5) { $default = 3 }
    if ($SkipPrompt) { return $default }
    Write-Host 'How unhinged should Bro be? (1 chill -> 5 fully unhinged, with an example reply for each)'
    Write-Host '1 Chill - light swearing, mostly normal'
    Write-Host "   Example: `"Ah, that's annoying. No stress - line 12's missing a bracket; pop it in and it'll run.`""
    Write-Host '2 Feisty - casual with a bit of bite'
    Write-Host "   Example: `"Oof, rough one. Line 12's missing a bracket - slap it in and we're good.`""
    Write-Host '3 Standard - normal Bro (default)'
    Write-Host "   Example: `"Aw bro. Bro no. Who hurt this code? Line 12's missing a bracket. Slap that in and we ride.`""
    Write-Host '4 Unhinged - louder, sweary, more chaos'
    Write-Host "   Example: `"BRO. What the hell happened to this poor thing? Line 12's missing a bracket, you absolute menace. Fix it before it bites us.`""
    Write-Host '5 Fully unhinged - zero chill'
    Write-Host "   Example: `"WHAT THE FUCK IS THIS. This code's been through a blender. Line 12's missing a bracket, you glorious disaster. Slap it in and let's goooo.`""
    return [int](Read-Choice 'Unhinged' 5 $default)
}

function Read-BuddyFreedomLevel {
    param([bool]$BeginnerMode, [string]$SavedLevel = '', [string]$ProfileDir = '')
    $saved = ([string]$SavedLevel).ToLowerInvariant()
    $keepFull = $BeginnerMode -and $saved -eq 'full'
    $availableLevels = if ($BeginnerMode -and $keepFull) { @('chat', 'ask', 'full') } elseif ($BeginnerMode) { @('chat', 'ask') } else { @('chat', 'ask', 'full') }
    if ($BeginnerMode) {
        Write-Host '1  Chat and search'
        Write-Host '   buddy talks with you and looks things up on the web. It cannot open, change or run anything on this computer.'
        Write-Host '2  Ask first (the default)'
        Write-Host '   buddy can also work with files in its own folder and asks before anything outside it.'
        if ($keepFull) {
            Write-Host '3  Keep Full freedom (current)'
            Write-Host '   buddy can open, change and run anything on this computer. Pick this only if you trust what buddy does.'
        } else {
            Write-Host '(Other freedom levels are hidden in Beginner mode; change this later in buddy --setup in Advanced mode.)'
        }
    } else {
        Write-Host ((Get-LevelText (Join-Path $ProfileDir 'levels.txt')).TrimEnd([char[]]"`r`n"))
    }
    $default = [array]::IndexOf($availableLevels, $saved) + 1
    if (-not $default -or $default -gt $availableLevels.Count) { $default = 2 }
    return $availableLevels[(Read-Choice 'Freedom level' $availableLevels.Count $default) - 1]
}

function Read-Key([string]$Current) {
    if (-not $script:BuddyKeyHelpShown) {
        $script:BuddyKeyHelpShown = $true
        Show-BuddyKeyHelp ([string]$script:BuddyKeyPage)
    }
    $prompt = 'API key'
    if ($Current) { $prompt += ' [Enter keeps the current key]' }
    while ($true) {
        $hidden = Read-Host $prompt -AsSecureString
        try {
            if ($hidden.Length) {
                $value = ConvertTo-CleanKey (([PSCredential]::new('buddy', $hidden)).GetNetworkCredential().Password)
                if ($value) { return $value }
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
            $value = ConvertTo-CleanKey (([PSCredential]::new('buddy', $hidden)).GetNetworkCredential().Password)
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
                    Write-BuddyCatch -Context 'parsing provider error details' -ErrorRecord $_ -Level 'DEBUG'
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
            Write-BuddyCatch -Context 'parsing provider completion response' -ErrorRecord $_ -Level 'DEBUG'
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
        Write-BuddyCatch -Context "listing models from $BaseUrl" -ErrorRecord $_ -Level 'DEBUG'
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
    return Get-BuddyLevelText $Path ([bool]$serverSetup)
}

function Save-File([string]$Path, [byte[]]$Bytes, [switch]$Private) {
    if ($Private -and ($IsLinux -or $IsMacOS)) {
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
    # Nobody is asked in a scripted setup, so it makes no phone link.
    $makeLink = -not $NonInteractive
    if ($makeLink) {
        Write-Host 'Set up your phone now?'
        if ($serverSetup) {
            Write-Host 'Your phone then reaches buddy on this computer over the internet, through an encrypted link that only phones you pair can use.'
        } else {
            Write-Host 'Your phone then reaches buddy on this PC over the internet, through an encrypted link that only phones you pair can use.'
        }
        Write-Host '1 Yes'
        Write-Host '2 Later'
        if ((Read-Choice 'Phone' 2 1) -ne 1) {
            if ($serverSetup) { Write-Host 'You can set up phone buddy later with buddy --phone on this server.' }
            else { Write-Host 'You can set up phone buddy later from the Phone buddy icon on your desktop.' }
            $makeLink = $false
        }
    }
    if (-not $makeLink) {
        # A phone that is already on needs the shared service back: setup may have stopped it.
        if ([IO.File]::Exists([IO.Path]::Combine($root, 'home', 'phone.json'))) { $null = & $shell @arguments -Start }
        return
    }
    try { & $shell @arguments } catch {
        Write-BuddyCatch -Context 'starting phone pairing during setup' -ErrorRecord $_ -Root $root
        if ($serverSetup) { Write-Host "Phone buddy couldn't get a pairing link right now. Run buddy --phone on this server to try again." }
        else { Write-Host "Phone buddy couldn't get a pairing link right now. Open Phone buddy on your desktop to try again." }
    }
}

function Install-BuddyCommandFiles {
    param([string]$ConfigDir, [string]$AppDir)
    $utf8 = New-Object Text.UTF8Encoding($false)
    $commandsDir = [IO.Path]::Combine($ConfigDir, 'commands')
    if (-not [IO.Directory]::Exists($commandsDir)) { $null = [IO.Directory]::CreateDirectory($commandsDir) }
    $helpText = @'
---
description: Show what buddy can do
---
Without using any tools, reply in plain, friendly language with the things the user can do with buddy right now: hand over a whole job, such as turning a folder of files into one tidy page; write, fix and run small programs; look things up on the web with sources; write emails and explain things; set up check-ins that run on a schedule with buddy --schedule; all within the freedom level they chose, asking first where that level says so; switch models with /models; switch buddy's style anytime with /writer, /coder, /research, /learn or /everyday (and /simple for shorter, plainer answers); get a new phone link from the Phone buddy desktop icon; and clear chats with buddy --clear-chats. Keep it under 12 lines and finish by asking what they would like to try.
'@
    $startText = @'
---
description: Get quick ideas to try
---
Without using any tools, welcome the user to buddy in one friendly sentence, then list three simple things they can try right now with example messages: sorting a folder of files into one tidy page, making or fixing a small program, and looking something up on the web. Mention that they can switch buddy's style anytime with /writer, /coder, /research, /learn or /everyday. Keep it under 9 lines.
'@
    Save-File (Join-Path $commandsDir 'help.md') ($utf8.GetBytes($helpText))
    Save-File (Join-Path $commandsDir 'start.md') ($utf8.GetBytes($startText))
    $styleCommandNames = @()
    $styleCommandMap = @{}
    foreach ($case in @(Get-BuddyUseCases $AppDir)) {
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
    return $orderedStyleNames
}


