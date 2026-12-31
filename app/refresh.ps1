# An update replaces buddy's program files, but the instructions and permission rules in use are copies
# that setup wrote earlier. Bring those copies up to date too, and never touch one the person changed.

function Get-BuddyTextHash([string]$Text) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $bytes = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text.TrimStart([char]0xFEFF).Replace("`r`n", "`n"))) } finally { $sha.Dispose() }
    return [BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
}

function Get-BuddyRulesHash($Rules) {
    return Get-BuddyTextHash ((@($Rules) | ForEach-Object { "$($_.action)|$($_.resource)|$($_.effect)" }) -join "`n")
}

function Get-BuddyLevelText([string]$Path, [bool]$Server) {
    $text = [IO.File]::ReadAllText($Path)
    if (-not $Server) { return $text }
    return $text.Replace('this PC', 'this server').Replace('your Windows account', 'your account on this server').Replace('this Windows account', 'this account')
}

function Save-BuddyRefreshedFile([string]$Path, [string]$Text) {
    $temp = "$Path.new"
    [IO.File]::WriteAllText($temp, $Text, (New-Object Text.UTF8Encoding($false)))
    if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temp, $Path, [NullString]::Value) } else { [IO.File]::Move($temp, $Path) }
    Set-BuddyPrivateFile $Path
}

function Update-BuddyShippedInstructions([string]$Root, [string]$AppDir) {
    $configDir = [IO.Path]::Combine($Root, 'home', 'config', 'opencode')
    $configFile = [IO.Path]::Combine($configDir, 'opencode.json')
    if (-not [IO.File]::Exists($configFile)) { return $false }
    $profileDir = [IO.Path]::Combine($AppDir, 'profile')
    $server = [bool]($IsLinux -or $IsMacOS -or $env:BUDDY_TEST_LINUX -eq '1' -or $env:BUDDY_TEST_MACOS -eq '1')
    $settings = Read-BuddySettings $Root
    $level = ([string]$settings['level']).ToLowerInvariant()
    if (@('chat', 'ask', 'full') -notcontains $level) { return $false }

    # shipped.json: every version released before buddy started keeping its own record (the state file).
    $shipped = $null
    $shippedFile = [IO.Path]::Combine($profileDir, 'shipped.json')
    if ([IO.File]::Exists($shippedFile)) { $shipped = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($shippedFile)) }
    $stateFile = [IO.Path]::Combine($Root, 'home', 'shipped-state.json')
    $state = [ordered]@{}
    if ([IO.File]::Exists($stateFile)) {
        try {
            $saved = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($stateFile))
            foreach ($property in $saved.PSObject.Properties) { $state[$property.Name] = [string]$property.Value }
        } catch { Write-BuddyCatch -Context "reading $stateFile" -ErrorRecord $_ -Root $Root }
    }
    $before = ConvertTo-Json $state

    # Only a copy that buddy itself wrote, for this same freedom level, may be replaced.
    $isOurs = {
        param([string]$Key, [string]$Hash)
        if ([string]$state[$Key] -ceq $Hash) { return $true }
        return [bool]($shipped -and $shipped.PSObject.Properties[$Key] -and (@($shipped.$Key) -ccontains $Hash))
    }

    $changed = $false
    $texts = @(
        @{ Key = 'AGENTS.md'; File = 'AGENTS.md'; Text = [IO.File]::ReadAllText([IO.Path]::Combine($profileDir, 'AGENTS.md')) },
        @{ Key = "level.md:$level"; File = 'level.md'; Text = (Get-BuddyLevelText ([IO.Path]::Combine($profileDir, 'levels', "$level.md")) $server) }
    )
    foreach ($item in $texts) {
        $path = [IO.Path]::Combine($configDir, $item.File)
        if (-not [IO.File]::Exists($path)) { continue }
        $new = Get-BuddyTextHash $item.Text
        $now = Get-BuddyTextHash ([IO.File]::ReadAllText($path))
        if ($now -cne $new) {
            if (-not (& $isOurs $item.Key $now)) { continue }
            Save-BuddyRefreshedFile $path $item.Text
            $changed = $true
        }
        $state[$item.Key] = $new
    }

    $rulesFile = [IO.Path]::Combine($profileDir, 'levels', "$level.json")
    if ([IO.File]::Exists($rulesFile)) {
        $rules = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($rulesFile))
        $config = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($configFile))
        $key = "permissions:$level"
        $new = Get-BuddyRulesHash $rules
        $now = Get-BuddyRulesHash $config.permissions
        if ($now -cne $new -and (& $isOurs $key $now)) {
            $config.permissions = @($rules)
            Save-BuddyRefreshedFile $configFile (ConvertTo-Json $config -Depth 20)
            $changed = $true
            $now = $new
        }
        if ($now -ceq $new) { $state[$key] = $new }
    }

    if ((ConvertTo-Json $state) -cne $before) { Save-BuddyRefreshedFile $stateFile (ConvertTo-Json $state) }
    return $changed
}

function Invoke-BuddyShippedRefresh([string]$Root, [string]$AppDir) {
    try {
        if (Update-BuddyShippedInstructions $Root $AppDir) {
            Write-Host "buddy's own instructions and permission rules are now this version's. Any you changed yourself are kept."
        }
    } catch {
        Write-BuddyCatch -Context 'bringing the saved instructions up to date' -ErrorRecord $_ -Root $Root
    }
}
