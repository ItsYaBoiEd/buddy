# Free-start setup helpers shared by setup, launch, phone, schedule and privacy.
if (-not (Get-Command Write-BuddyCatch -ErrorAction SilentlyContinue)) { . (Join-Path $PSScriptRoot 'logging.ps1') }

function Test-BuddyFreePreset($Preset) {
    return ($null -ne $Preset -and $Preset.PSObject.Properties['kind'] -and [string]$Preset.kind -ieq 'opencode-free')
}

function Get-BuddyFreePreset([string]$AppDir) {
    foreach ($preset in @(Get-BuddyPresets $AppDir)) {
        if (Test-BuddyFreePreset $preset) { return $preset }
    }
    return $null
}

function Get-BuddyFreeModelPreferences([string]$AppDir) {
    $file = [IO.Path]::Combine($AppDir, 'profile', 'opencode-free-models.json')
    if (-not [IO.File]::Exists($file)) { return @() }
    try {
        $parsed = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($file))
        $ids = @()
        foreach ($entry in @($parsed)) {
            $id = ([string]$entry).Trim()
            if ($id -match '(?i)^opencode/') { $id = $id.Substring(9) }
            if ($id -and ($ids -notcontains $id)) { $ids += $id }
        }
        return $ids
    } catch {
        Write-BuddyCatch -Context "reading preferred free models $file" -ErrorRecord $_
        return @()
    }
}

function Get-BuddyFreeChoiceNotice([string]$AppDir, [string]$Model) {
    $preset = Get-BuddyFreePreset $AppDir
    $text = if ($preset -and $preset.PSObject.Properties['note']) { [string]$preset.note } else { '' }
    $id = ([string]$Model).Trim()
    if ($id -match '(?i)^opencode/') { $id = $id.Substring(9) }
    $preferred = @(Get-BuddyFreeModelPreferences $AppDir)
    if ($id -and ($preferred -contains $id)) {
        if ($text) { $text += ' ' }
        $text += "The one buddy starts you on doesn't, OpenCode says."
    }
    return $text
}

function Test-BuddyFreeSetup([string]$Root) {
    $settings = Read-BuddySettings $Root
    return ($settings['kind'] -eq 'opencode-free')
}

function Set-BuddyOpenCodeEnvironment([string]$Root) {
    if (Test-BuddyFreeSetup $Root) {
        # A saved key stays saved, but the free start has no use for it.
        Remove-Item -LiteralPath 'Env:OPENCODE_DISABLE_FREE_MODELS', 'Env:BUDDY_API_KEY' -ErrorAction SilentlyContinue
    } else {
        $env:OPENCODE_DISABLE_FREE_MODELS = '1'
    }
    Remove-Item -LiteralPath 'Env:OPENCODE_API_KEY' -ErrorAction SilentlyContinue
}

function Read-BuddyFreeModel([string]$StateHome) {
    $file = [IO.Path]::Combine($StateHome, 'opencode', 'buddy-free-model.json')
    if (-not [IO.File]::Exists($file)) { return '' }
    try {
        $state = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($file))
        if ($state.model -is [string] -and $state.model -cmatch '^opencode/[^\s\p{C}]+$') {
            return $state.model
        }
    } catch {
        Write-BuddyCatch -Context "reading the selected free model in $file" -ErrorRecord $_ -Level 'DEBUG'
    }
    return ''
}

function Sync-BuddyFreeModel([string]$Root, [string]$AppDir) {
    $settings = Read-BuddySettings $Root
    if ($settings['kind'] -ne 'opencode-free') { return }
    $model = Read-BuddyFreeModel ([IO.Path]::Combine($Root, 'home', 'state'))
    $old = [string]$settings['model'] -replace '^opencode/', ''
    if (-not $model) { return }
    $new = $model -replace '^opencode/', ''
    if ($new -ceq $old) { return }

    $settings['model'] = $model
    Save-BuddySettings $Root $settings
    $message = "The free model $old is no longer available, so buddy switched to $new."
    if (@(Get-BuddyFreeModelPreferences $AppDir) -notcontains $new) {
        $message += " This one may keep or learn from what you type, so don't type secrets."
    }
    Write-Host $message
}

function Resolve-BuddyFreeNonInteractive($Providers, [string]$Provider, [string]$BaseUrl, [string]$Model) {
    foreach ($candidate in $Providers) {
        if (-not (Test-BuddyFreePreset $candidate)) { continue }
        if ($Provider) {
            if ($Provider -in $candidate.name, $candidate.shortName) { return $candidate }
        } elseif ($BaseUrl -eq 'opencode' -or $Model -match '^opencode/') {
            return $candidate
        }
    }
}

function Confirm-BuddyFreeModelRun([string]$Root, [string]$AppDir, $Preset, [string]$RequestedModel, [switch]$NonInteractive) {
    if ($NonInteractive -and $RequestedModel -and $RequestedModel -ne $Preset.model) {
        Write-Host 'The free start picks its own model; choose another with /models in buddy.'
    }
    while ($true) {
        $check = Test-BuddyFreeModelRun -Root $Root -AppDir $AppDir
        if ($check.Ok) { break }
        Write-Host $check.Message
        if ($NonInteractive) { exit 1 }
        Write-Host '1 try again, 2 choose another service, 3 carry on anyway'
        $choice = Read-Choice 'Choice' 3 1
        if ($choice -eq 1) { continue }
        if ($choice -eq 2) { return $null }
        break
    }
    Write-Host (Get-BuddyFreeChoiceNotice $AppDir $check.Model)
    if (-not $check.Model) { $check.Model = $Preset.model }
    return $check
}

function New-BuddySetupOutput($Rules, $InstructionFiles, [bool]$IsFree, $BaseUrl, $ApiKeyRef, $ModelMap, $MatchedPreset, $ExistingCompaction, $Provider, $Model, $Level, $ToolsEnabled, $Retention, $PhoneAutostart, $BeginnerMode, $UseCase, $SimpleMode, $PersonalityId, $Unhinged, $HandoffAfter) {
    if ($IsFree) {
        $config = [ordered]@{ permissions = @($Rules); instructions = @($InstructionFiles); update = 'disable' }
    } else {
        $config = [ordered]@{
            model = 'buddy/chat'
            providers = @{buddy = @{ package = '@opencode/ai/providers/openai-compatible'; settings = @{baseURL = $BaseUrl; apiKey = $ApiKeyRef}; models = $ModelMap }}
            permissions = @($Rules); instructions = @($InstructionFiles); update = 'disable'
        }
        if ($null -ne $MatchedPreset.body) { $config.providers.buddy.body = $MatchedPreset.body }
        if ($null -ne $MatchedPreset.toolOutputBytes) { $config.tool_output = @{max_bytes = $MatchedPreset.toolOutputBytes} }
    }
    if ($null -ne $ExistingCompaction) { $config['compaction'] = $ExistingCompaction }
    $settings = [ordered]@{provider = $Provider; baseURL = $BaseUrl; model = $Model; level = $Level; tools = $ToolsEnabled; retention = $Retention; phoneAutostart = $PhoneAutostart; beginnerMode = $BeginnerMode; useCase = $UseCase; simpleMode = $SimpleMode; personality = $PersonalityId; unhinged = $Unhinged; handoffAfter = $HandoffAfter}
    if ($IsFree) { $settings['kind'] = 'opencode-free' }
    return @{ Config = $config; Settings = $settings }
}

function New-BuddySetupProcess([string]$Root, [string]$AppDir, [string]$BuddyHome, [string]$Arguments) {
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = Get-BuddyRuntimeExe $Root
    $psi.Arguments = $Arguments
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardErrorEncoding = [Text.Encoding]::UTF8

    $child = $psi.EnvironmentVariables
    foreach ($name in @($child.Keys)) {
        if ($name -like 'OPENCODE_SERVER*' -or $name -in 'OPENCODE_CONFIG_DIR', 'OPENCODE_CONFIG_CONTENT', 'OPENCODE_DB', 'OPENCODE_TEST_HOME', 'OPENCODE_API_KEY', 'OPENCODE_PASSWORD', 'BUDDY_API_KEY', 'BUDDY_KEENABLE_KEY') {
            $child.Remove($name)
        }
    }
    $child['BUDDY_HOME'] = $BuddyHome
    $child['OPENCODE_CONFIG'] = [IO.Path]::Combine($AppDir, 'search.json')
    $child['OPENCODE_CONFIG_PROJECT_DISABLE'] = '1'
    $child['OPENCODE_DISABLE_CLAUDE_CODE'] = '1'
    $child['OPENCODE_DISABLE_AUTOUPDATE'] = '1'
    foreach ($folder in 'config', 'data', 'cache', 'state') {
        $path = [IO.Path]::Combine($BuddyHome, 'home', $folder)
        $null = [IO.Directory]::CreateDirectory($path)
        $child["XDG_$($folder.ToUpperInvariant())_HOME"] = $path
    }
    $psi.WorkingDirectory = Join-Path $BuddyHome 'work'
    $null = [IO.Directory]::CreateDirectory($psi.WorkingDirectory)
    return $psi
}

function Wait-BuddySetupProcess($Process, [int]$Milliseconds) {
    if ($Process.WaitForExit($Milliseconds)) { return $true }
    if ($PSVersionTable.PSVersion.Major -ge 7) { $Process.Kill($true) }
    else { $Process.Kill() }
    return $false
}

function Stop-BuddyOpenCodeServiceForSetup([string]$Root) {
    if (-not [IO.File]::Exists((Get-BuddyRuntimeExe $Root))) { return }
    $process = [Diagnostics.Process]::new()
    try {
        $process.StartInfo = New-BuddySetupProcess $Root $PSScriptRoot $Root 'service stop'
        $null = $process.Start()
        $process.StandardInput.Close()
        $null = $process.StandardOutput.ReadToEndAsync()
        $null = $process.StandardError.ReadToEndAsync()
        $null = Wait-BuddySetupProcess $process 20000
    } catch {
        Write-BuddyCatch -Context 'stopping the old buddy service before starting phone setup' -ErrorRecord $_ -Root $Root
    } finally {
        $process.Dispose()
    }
}

function Get-BuddyReplyModel([string]$ErrorText, [string]$StateHome) {
    $plain = $ErrorText -replace '\x1b\[[0-9;]*m', ''
    if ($plain -match '(?m)^\s*>\s*build\s+\u00b7\s+(?:opencode/)?([^\s\p{C}]+)\s*$') {
        return "opencode/$($Matches[1])"
    }
    return Read-BuddyFreeModel $StateHome
}

function Test-BuddyFreeModelRun([string]$Root, [string]$AppDir) {
    $failure = @{ Ok = $false; Message = "The free model didn't answer. Check your internet connection."; Model = '' }
    Show-BuddyFirstStartMessage -Root $Root
    Write-Host 'Checking that a free model answers. This can take a minute.'
    if (-not [IO.File]::Exists((Get-BuddyRuntimeExe $Root))) { return $failure }
    $timeout = 120000
    if ($env:BUDDY_TEST_FREE_CHECK_MS -match '^[1-9][0-9]*$') { $timeout = [int]$env:BUDDY_TEST_FREE_CHECK_MS }
    $temp = [IO.Path]::Combine([IO.Path]::GetTempPath(), 'buddy-free-check-' + [guid]::NewGuid().ToString('N'))
    $process = [Diagnostics.Process]::new()
    try {
        $psi = New-BuddySetupProcess $Root $AppDir $temp 'run --standalone "Reply with OK."'
        $tmpDir = Join-Path $temp 'tmp'
        $null = [IO.Directory]::CreateDirectory($tmpDir)
        foreach ($name in 'TEMP', 'TMP', 'TMPDIR') { $psi.EnvironmentVariables[$name] = $tmpDir }
        $psi.EnvironmentVariables.Remove('OPENCODE_DISABLE_FREE_MODELS')
        # Run the check as a free setup, so buddy's add-ons word a refusal as they will later.
        [IO.File]::WriteAllText([IO.Path]::Combine($temp, 'home', 'buddy-settings.json'), '{"kind":"opencode-free","baseURL":"opencode"}')
        $process.StartInfo = $psi
        $null = $process.Start()
        $process.StandardInput.Close()
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        if (-not (Wait-BuddySetupProcess $process $timeout)) {
            $failure.Message = "The free model didn't answer within two minutes."
            return $failure
        }
        if ($process.ExitCode -eq 0 -and $stdout.Result.Trim()) {
            $model = Get-BuddyReplyModel $stderr.Result $psi.EnvironmentVariables['XDG_STATE_HOME']
            return @{ Ok = $true; Message = ''; Model = $model }
        }
        $answer = $stdout.Result + $stderr.Result
        if ($answer -match 'free limit|Free usage|subscribe to (OpenCode )?Go|rate.?limit|quota') {
            $failure.Message = "OpenCode's free limit is used up for now. It counts everyone on your internet connection."
            if ($answer -match 'try again in (about \d+ [a-z]+)') { $failure.Message += " OpenCode says you can try again in $($Matches[1])." }
        }
        return $failure
    } catch {
        Write-BuddyCatch -Context 'checking the free OpenCode model' -ErrorRecord $_ -Level 'DEBUG'
        return $failure
    } finally {
        $process.Dispose()
        try {
            if ([IO.Directory]::Exists($temp)) { [IO.Directory]::Delete($temp, $true) }
        } catch {
            Write-BuddyCatch -Context 'removing the temporary free check folder' -ErrorRecord $_ -Level 'DEBUG'
        }
    }
}
