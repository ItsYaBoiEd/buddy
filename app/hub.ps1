# buddy hub: pretty, responsive full-screen ASCII terminal UI with arrow-key navigation.

$script:HubEsc = [char]27
$script:HubTestKeys = $null
if ($env:BUDDY_TEST_HUB_KEYS) { $script:HubTestKeys = [Collections.Queue]::new([string[]]($env:BUDDY_TEST_HUB_KEYS -split ',')) }
$script:HubPalette = @{
    Border = '38;5;99'; Accent = '1;38;5;154'; Cyan = '38;5;81'; Text = '38;5;252'
    Muted = '38;5;244'; Green = '38;5;114'; Amber = '38;5;221'; Pink = '38;5;213'; Bad = '38;5;203'
    Selected = '48;5;236;1;38;5;154'
}
function Enable-BuddyHubVT {
    if ($env:OS -ne 'Windows_NT') { return }
    try {
        if (-not ('BuddyHubVt' -as [type])) {
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class BuddyHubVt {
    [DllImport("kernel32.dll", SetLastError = true)] static extern IntPtr GetStdHandle(int n);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool GetConsoleMode(IntPtr h, out uint mode);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool SetConsoleMode(IntPtr h, uint mode);
    public static void Enable() {
        IntPtr h = GetStdHandle(-11);
        uint mode;
        if (GetConsoleMode(h, out mode)) SetConsoleMode(h, mode | 0x4);
    }
}
'@
        }
        [BuddyHubVt]::Enable()
    } catch {
        Write-BuddyCatch -Context 'enabling ANSI colours for buddy hub' -ErrorRecord $_ -Level 'DEBUG'
    }
}
function Read-BuddyHubKey {
    if ($script:HubTestKeys) {
        if ($script:HubTestKeys.Count -eq 0) { return @{ Key = 'Q'; Char = 'q' } }
        $token = [string]$script:HubTestKeys.Dequeue()
        switch -Regex ($token) {
            '^(?i)up$' { return @{ Key = 'Up'; Char = '' } }
            '^(?i)down$' { return @{ Key = 'Down'; Char = '' } }
            '^(?i)left$' { return @{ Key = 'Left'; Char = '' } }
            '^(?i)right$' { return @{ Key = 'Right'; Char = '' } }
            '^(?i)enter$' { return @{ Key = 'Enter'; Char = '' } }
            '^(?i)esc$' { return @{ Key = 'Escape'; Char = '' } }
            '^(?i)s$' { return @{ Key = 'S'; Char = 's' } }
            '^(?i)q$' { return @{ Key = 'Q'; Char = 'q' } }
            '^(?i)char:(.*)$' { return @{ Key = 'Char'; Char = $Matches[1] } }
            default { return @{ Key = 'Char'; Char = $token } }
        }
    }
    try {
        $info = [Console]::ReadKey($true)
        return @{ Key = [string]$info.Key; Char = [string]$info.KeyChar }
    } catch {
        Write-BuddyCatch -Context 'reading a key in buddy hub' -ErrorRecord $_ -Level 'DEBUG'
        return @{ Key = 'Q'; Char = 'q' }
    }
}
function Format-BuddyHubCell([string]$Text, [int]$Width) {
    if ($null -eq $Text) { $Text = '' }
    if ($Width -le 0) { return '' }
    if ($Text.Length -gt $Width) {
        if ($Width -eq 1) { return $Text.Substring(0, 1) }
        return $Text.Substring(0, $Width - 1) + '…'
    }
    return $Text.PadRight($Width)
}
function Get-BuddyHubLayout {
    $width = 86
    $height = 24
    try {
        if ([Console]::WindowWidth -gt 0 -and -not [Console]::IsOutputRedirected) { $width = [Console]::WindowWidth }
        if ([Console]::WindowHeight -gt 0 -and -not [Console]::IsOutputRedirected) { $height = [Console]::WindowHeight }
    } catch {
        Write-BuddyCatch -Context 'reading the terminal size for buddy hub' -ErrorRecord $_ -Level 'DEBUG'
    }
    $width = [Math]::Min(108, [Math]::Max(44, $width - 2))
    $narrow = $width -lt 68
    $compact = $height -lt 22
    $inner = $width - 4
    $leftWidth = if ($narrow) { 0 } elseif ($width -ge 94) { 31 } else { 27 }
    $rightWidth = if ($narrow) { $inner } else { $inner - $leftWidth - 1 }
    return @{ Width = $width; Height = $height; Inner = $inner; Narrow = $narrow; Compact = $compact; LeftWidth = $leftWidth; RightWidth = $rightWidth }
}
function New-BuddyHubRow {
    param([string]$Left, [string]$Right, $Layout, [string]$LeftColor = '', [string]$RightColor = '')
    $esc = $script:HubEsc
    if (-not $LeftColor) { $LeftColor = $script:HubPalette.Text }
    if (-not $RightColor) { $RightColor = $script:HubPalette.Text }
    if ($Layout.Narrow) {
        $t = Format-BuddyHubCell $Right $Layout.Inner
        return "${esc}[$($script:HubPalette.Border)m│${esc}[0m${esc}[${RightColor}m$t${esc}[0m${esc}[$($script:HubPalette.Border)m│${esc}[0m"
    }
    $l = Format-BuddyHubCell $Left $Layout.LeftWidth
    $r = Format-BuddyHubCell $Right $Layout.RightWidth
    return "${esc}[$($script:HubPalette.Border)m│${esc}[0m${esc}[${LeftColor}m$l${esc}[0m${esc}[$($script:HubPalette.Border)m│${esc}[0m${esc}[${RightColor}m$r${esc}[0m${esc}[$($script:HubPalette.Border)m│${esc}[0m"
}
function New-BuddyHubFullRow {
    param([string]$Text, $Layout, [string]$Color = '')
    $esc = $script:HubEsc
    if (-not $Color) { $Color = $script:HubPalette.Muted }
    $t = Format-BuddyHubCell $Text $Layout.Inner
    return "${esc}[$($script:HubPalette.Border)m│${esc}[0m${esc}[${Color}m$t${esc}[0m${esc}[$($script:HubPalette.Border)m│${esc}[0m"
}
function Show-BuddyHubScreen {
    param([string]$Title, [string]$Subtitle, [string[]]$Rows)
    $esc = $script:HubEsc
    $layout = Get-BuddyHubLayout
    $inner = $layout.Inner
    $out = [Text.StringBuilder]::new()
    [void]$out.Append("${esc}[H")
    $titleText = Format-BuddyHubCell ("  " + $Title) $inner
    [void]$out.Append("${esc}[$($script:HubPalette.Border)m╭─" + ("─" * $inner) + "╮${esc}[0m${esc}[K`n")
    [void]$out.Append("${esc}[$($script:HubPalette.Border)m│${esc}[0m${esc}[$($script:HubPalette.Accent)m$titleText${esc}[0m${esc}[$($script:HubPalette.Border)m│${esc}[0m${esc}[K`n")
    if ($Subtitle) {
        $sub = Format-BuddyHubCell ("  " + $Subtitle) $inner
        [void]$out.Append("${esc}[$($script:HubPalette.Border)m│${esc}[0m${esc}[$($script:HubPalette.Muted)m$sub${esc}[0m${esc}[$($script:HubPalette.Border)m│${esc}[0m${esc}[K`n")
    }
    [void]$out.Append("${esc}[$($script:HubPalette.Border)m├─" + ("─" * $inner) + "┤${esc}[0m${esc}[K`n")
    foreach ($row in $Rows) {
        if ($null -ne $row -and $row -ne '') {
            if ($row.StartsWith('FULL:')) {
                $parts = $row.Substring(5).Split('|', 2)
                $color = if ($parts.Count -gt 1 -and $parts[1]) { $parts[1] } else { $script:HubPalette.Muted }
                [void]$out.Append((New-BuddyHubFullRow $parts[0] $layout $color))
            } else {
                [void]$out.Append($row)
            }
        } else {
            [void]$out.Append("${esc}[$($script:HubPalette.Border)m│${esc}[0m" + (' ' * $inner) + "${esc}[$($script:HubPalette.Border)m│${esc}[0m")
        }
        [void]$out.Append("${esc}[K`n")
    }
    [void]$out.Append("${esc}[$($script:HubPalette.Border)m╰─" + ("─" * $inner) + "╯${esc}[0m${esc}[K${esc}[J${esc}[?25l")
    [Console]::Out.Write($out.ToString())
}
function Get-BuddyHubSettings {
    $settings = Read-BuddySettings $script:HubRoot
    if (-not $settings.Contains('retention') -or -not $settings['retention']) { $settings['retention'] = 'keep' }
    if (-not $settings.Contains('phoneAutostart')) { $settings['phoneAutostart'] = $false }
    if (-not $settings.Contains('beginnerMode')) { $settings['beginnerMode'] = $false }
    return $settings
}
function Get-BuddyHubLevelLabel([string]$Level) {
    switch ($Level) {
        'chat' { return 'Chat and search only' }
        'ask' { return 'Ask first' }
        'full' { return 'Full freedom' }
        default { return 'Not set up' }
    }
}
function Invoke-BuddyHubChild {
    param([string]$AppDir, [string]$Script, [string[]]$Arguments = @())
    [Console]::Out.Write("$($script:HubEsc)[?25h$($script:HubEsc)[0m$($script:HubEsc)[2J$($script:HubEsc)[H")
    $null = Invoke-BuddyMenuScript $AppDir $Script $Arguments
    Write-Host ''
    Write-Host 'Press any key to return to buddy hub...'
    $null = Read-BuddyHubKey
}
function Get-BuddyHubNav {
    param([int]$Selected, [int]$Count, $Key, [switch]$AllowS)
    if ($Key.Key -in 'Up', 'K') { return @{ Selected = ($Selected + $Count - 1) % $Count; Action = 'nav' } }
    if ($Key.Key -in 'Down', 'J') { return @{ Selected = ($Selected + 1) % $Count; Action = 'nav' } }
    if ($Key.Key -in 'Q' -or $Key.Char -eq 'q') { return @{ Selected = $Selected; Action = 'quit' } }
    if ($Key.Key -eq 'Escape') { return @{ Selected = $Selected; Action = 'back' } }
    if ($AllowS -and ($Key.Key -eq 'S' -or $Key.Char -eq 's')) { return @{ Selected = $Selected; Action = 'save' } }
    if ($Key.Key -in 'Enter', 'Spacebar' -or $Key.Char -eq ' ') { return @{ Selected = $Selected; Action = 'enter' } }
    return @{ Selected = $Selected; Action = 'none' }
}
function Show-BuddyHubHome {
    param([int]$Selected, [string]$Message = '')
    $settings = Get-BuddyHubSettings
    $provider = if ($settings.Contains('provider') -and $settings.provider) { [string]$settings.provider } else { 'Not set up' }
    $model = if ($settings.Contains('model') -and $settings.model) { [string]$settings.model } else { '(no model yet)' }
    $level = if ($settings.Contains('level') -and $settings.level) { [string]$settings.level } else { 'ask' }
    $phone = Get-BuddyPhoneStatus $script:HubRoot
    $phoneLabel = if ($phone.On -and $phone.Listening) { "On · port $($phone.Port)" } elseif ($phone.On) { 'On · not answering' } else { 'Off' }
    $version = Get-BuddyLocalVersion $script:HubRoot
    $notes = @(Read-BuddyNotes $script:HubRoot).Count
    $items = @(
        @{ Title = 'Open buddy chat'; Hint = 'Start chatting in the terminal' },
        @{ Title = 'Setup / choose a provider'; Hint = 'Provider, key and freedom level' },
        @{ Title = 'Phone buddy'; Hint = 'Pair a phone, new link, on/off' },
        @{ Title = 'Switch model'; Hint = 'Pick another free or custom model' },
        @{ Title = 'Change style'; Hint = 'writer, coder, research, learn, everyday' },
        @{ Title = 'Scheduled check-ins'; Hint = 'e.g. every morning at 8' },
        @{ Title = 'Settings & save'; Hint = 'History, phone at login, setup style' },
        @{ Title = 'Privacy & chat history'; Hint = 'Where data lives, clear, export' },
        @{ Title = 'Doctor check'; Hint = 'Check runtime, provider and phone' },
        @{ Title = 'Quit'; Hint = 'Close buddy hub' }
    )
    $layout = Get-BuddyHubLayout
    $rows = [Collections.Generic.List[string]]::new()
    $phoneColor = if ($phone.On -and $phone.Listening) { $script:HubPalette.Green } elseif ($phone.On) { $script:HubPalette.Amber } else { $script:HubPalette.Muted }
    if ($layout.Narrow) {
        $rows.Add("FULL:  ✦ provider  $provider|$($script:HubPalette.Cyan)")
        $rows.Add("FULL:  ✦ model     $model|$($script:HubPalette.Cyan)")
        $rows.Add("FULL:  ✦ freedom   $(Get-BuddyHubLevelLabel $level)|$($script:HubPalette.Cyan)")
        $rows.Add("FULL:  ● phone     $phoneLabel|$phoneColor")
        $rows.Add('')
        for ($i = 0; $i -lt $items.Count; $i++) {
            $mark = if ($i -eq $Selected) { ' ▸ ' } else { '   ' }
            $color = if ($i -eq $Selected) { $script:HubPalette.Selected } else { $script:HubPalette.Text }
            $rows.Add("FULL: $mark$($i + 1). $($items[$i].Title)|$color")
        }
        if (-not $layout.Compact) { $rows.Add("FULL:  $($items[$Selected].Hint)|$($script:HubPalette.Muted)") }
        if ($Message) { $rows.Add("FULL:  $Message|$($script:HubPalette.Green)") }
        $rows.Add("FULL:  ↑↓ move   Enter open   S save   Q quit|$($script:HubPalette.Muted)")
    } else {
        $left = @(
            '  ╭───────────────────────╮',
            '  │   ◕   ◕   b u d d y   │',
            '  │        ‿     h u b    │',
            '  ╰───────────────────────╯',
            '',
            '  ◆ PROVIDER',
            "    $provider",
            '  ◆ MODEL',
            "    $model",
            '  ◆ FREEDOM',
            "    $(Get-BuddyHubLevelLabel $level)",
            '  ◆ PHONE BUDDY',
            "    $phoneLabel",
            '  ◆ NOTES',
            "    $notes remembered",
            '',
            "  ✦ v$version"
        )
        $right = @('  MENU', '')
        for ($i = 0; $i -lt $items.Count; $i++) {
            $mark = if ($i -eq $Selected) { ' ▸ ' } else { '   ' }
            $right += "$mark$($i + 1). $($items[$i].Title)"
        }
        $right += ''
        if (-not $layout.Compact) { $right += "  $($items[$Selected].Hint)" }
        $height = [Math]::Max($left.Count, $right.Count)
        if ($layout.Compact) { $height = [Math]::Min($height, 17) }
        for ($i = 0; $i -lt $height; $i++) {
            $l = if ($i -lt $left.Count) { $left[$i] } else { '' }
            $r = if ($i -lt $right.Count) { $right[$i] } else { '' }
            $isSel = ($i -eq $Selected + 2)
            $leftColor = if ($i -in 0, 1, 2, 3, 16) { $script:HubPalette.Accent } elseif ($i -in 5, 7, 9, 11, 13) { $script:HubPalette.Cyan } elseif ($i -eq 12) { $phoneColor } else { $script:HubPalette.Text }
            $rightColor = if ($isSel) { $script:HubPalette.Selected } elseif ($i -eq 0) { $script:HubPalette.Accent } else { $script:HubPalette.Text }
            if ($i -ge $left.Count -and $i -lt $right.Count -and $i -gt 2 -and $i -lt $items.Count + 2) {
                $rows.Add((New-BuddyHubRow $l ('  ' + $r.TrimStart()) $layout $leftColor $(if ($isSel) { $script:HubPalette.Selected } else { $script:HubPalette.Text })))
            } else {
                $rows.Add((New-BuddyHubRow $l $r $layout $leftColor $rightColor))
            }
        }
        if ($Message) { $rows.Add((New-BuddyHubFullRow ("  " + $Message) $layout $script:HubPalette.Green)) }
    }
    Show-BuddyHubScreen "BUDDY HUB   ·   $version" 'AI agent on your PC and phone' $rows.ToArray()
}
function Show-BuddyHubSettings {
    param($Edit, [int]$Selected, [string]$Message = '')
    $layout = Get-BuddyHubLayout
    $rows = [Collections.Generic.List[string]]::new()
    $retentionLabel = Get-BuddyRetentionLabel ([string]$Edit['retention'])
    $phoneAtLogin = if ([bool]$Edit['phoneAutostart']) { 'yes' } else { 'no' }
    $styleLabel = if ([bool]$Edit['beginnerMode']) { 'Beginner (simple choices)' } else { 'Advanced (all choices)' }
    if ($layout.Narrow) {
        $entries = @("Chat history  ◂ $retentionLabel ▸", "Phone buddy at login  ◂ $phoneAtLogin ▸", "Setup style  ◂ $styleLabel ▸")
        $rows.Add('FULL:  ←→ change a value, S saves and closes|' + $script:HubPalette.Muted)
        $rows.Add('')
        for ($i = 0; $i -lt $entries.Count; $i++) {
            $color = if ($i -eq $Selected) { $script:HubPalette.Selected } else { $script:HubPalette.Text }
            $mark = if ($i -eq $Selected) { ' ▸ ' } else { '   ' }
            $rows.Add("FULL: $mark$($entries[$i])|$color")
        }
        $rows.Add('')
        if ($Message) { $rows.Add("FULL:  $Message|$($script:HubPalette.Green)") }
        $rows.Add("FULL:  ↑↓ choose   ←→ change   S save & close   Esc cancel   Q quit|$($script:HubPalette.Muted)")
    } else {
        $left = @(
            '  EDITING BUDDY',
            '',
            '  ▸ Changes are written only',
            '    when you press S to save.',
            '',
            '  ▸ ←→ change a value.',
            '  ▸ Esc cancels your changes.',
            '',
            '  ▸ Saving closes this window',
            '    automatically.'
        )
        $right = @('  SETTINGS', '', "  Chat history: $retentionLabel", "  Phone buddy at login: $phoneAtLogin", "  Setup style: $styleLabel")
        $height = [Math]::Max($left.Count, $right.Count)
        for ($i = 0; $i -lt $height; $i++) {
            $l = if ($i -lt $left.Count) { $left[$i] } else { '' }
            $r = if ($i -lt $right.Count) { $right[$i] } else { '' }
            $isSel = ($i -eq $Selected + 2)
            if ($isSel) { $r = ' ▸ ' + $r.TrimStart() }
            $rows.Add((New-BuddyHubRow $l $r $layout $(if ($i -eq 0) { $script:HubPalette.Accent } else { $script:HubPalette.Muted }) $(if ($isSel) { $script:HubPalette.Selected } else { $script:HubPalette.Text })))
        }
        if ($Message) { $rows.Add((New-BuddyHubFullRow ("  " + $Message) $layout $script:HubPalette.Green)) }
    }
    if (-not $layout.Narrow) { $rows.Add((New-BuddyHubFullRow '  ↑↓ choose   ←→ change   S save & close   Esc cancel   Q quit' $layout $script:HubPalette.Muted)) }
    Show-BuddyHubScreen 'BUDDY HUB   ·   Settings' 'changes save when you press S' $rows.ToArray()
}
function Show-BuddyHubPhone {
    param([int]$Selected)
    $phone = Get-BuddyPhoneStatus $script:HubRoot
    $phoneLabel = if ($phone.On -and $phone.Listening) { "On · listening on port $($phone.Port)" } elseif ($phone.On) { 'On · service not answering' } else { 'Off' }
    $layout = Get-BuddyHubLayout
    $rows = [Collections.Generic.List[string]]::new()
    $items = @('Get a new phone link / pair phone', 'Start the phone service quietly', 'Turn phone access off', 'Back to menu')
    $phoneColor = if ($phone.On -and $phone.Listening) { $script:HubPalette.Green } elseif ($phone.On) { $script:HubPalette.Amber } else { $script:HubPalette.Muted }
    if ($layout.Narrow) {
        $rows.Add("FULL:  ● $phoneLabel|$phoneColor")
        $rows.Add('')
        for ($i = 0; $i -lt $items.Count; $i++) {
            $mark = if ($i -eq $Selected) { ' ▸ ' } else { '   ' }
            $color = if ($i -eq $Selected) { $script:HubPalette.Selected } else { $script:HubPalette.Text }
            $rows.Add("FULL: $mark$($items[$i])|$color")
        }
        $rows.Add("FULL:  ↑↓ move   Enter choose   Esc back   Q quit|$($script:HubPalette.Muted)")
    } else {
        $left = @(
            '  PHONE BUDDY',
            '',
            "  ● $phoneLabel",
            "  port: $(if ($phone.Port) { $phone.Port } else { 'unknown' })",
            '',
            '  Same chats and provider as your PC.',
            '  Keep this computer awake while',
            '  you use buddy from your phone.'
        )
        $right = @('  ACTIONS', '')
        foreach ($item in $items) { $right += "  $item" }
        $height = [Math]::Max($left.Count, $right.Count)
        for ($i = 0; $i -lt $height; $i++) {
            $l = if ($i -lt $left.Count) { $left[$i] } else { '' }
            $r = if ($i -lt $right.Count) { $right[$i] } else { '' }
            $isSel = ($i -eq $Selected + 2)
            if ($isSel) { $r = ' ▸ ' + $r.TrimStart() }
            $rows.Add((New-BuddyHubRow $l $r $layout $(if ($i -eq 2) { $phoneColor } else { $script:HubPalette.Text }) $(if ($isSel) { $script:HubPalette.Selected } else { $script:HubPalette.Text })))
        }
        $rows.Add((New-BuddyHubFullRow '  ↑↓ move   Enter choose   Esc back   Q quit' $layout $script:HubPalette.Muted))
    }
    Show-BuddyHubScreen 'BUDDY HUB   ·   Phone buddy' 'connect your phone with a QR code or link' $rows.ToArray()
}
function Show-BuddyHubPrivacy {
    param([int]$Selected)
    $layout = Get-BuddyHubLayout
    $rows = [Collections.Generic.List[string]]::new()
    $items = @('Show what is stored and where', 'Clear chats now', 'Export sanitized chats', 'Back to menu')
    if ($layout.Narrow) {
        $rows.Add("FULL:  chats stay on this computer|$($script:HubPalette.Muted)")
        $rows.Add('')
        for ($i = 0; $i -lt $items.Count; $i++) {
            $mark = if ($i -eq $Selected) { ' ▸ ' } else { '   ' }
            $color = if ($i -eq $Selected) { $script:HubPalette.Selected } else { $script:HubPalette.Text }
            $rows.Add("FULL: $mark$($items[$i])|$color")
        }
        $rows.Add("FULL:  ↑↓ move   Enter choose   Esc back   Q quit|$($script:HubPalette.Muted)")
    } else {
        $left = @(
            '  PRIVACY',
            '',
            '  ● Chats stay on this computer.',
            '  ● AI messages go only to your',
            '    chosen provider.',
            '',
            '  Clearing chats never deletes',
            '  files in the work folder.'
        )
        $right = @('  ACTIONS', '')
        foreach ($item in $items) { $right += "  $item" }
        $height = [Math]::Max($left.Count, $right.Count)
        for ($i = 0; $i -lt $height; $i++) {
            $l = if ($i -lt $left.Count) { $left[$i] } else { '' }
            $r = if ($i -lt $right.Count) { $right[$i] } else { '' }
            $isSel = ($i -eq $Selected + 2)
            if ($isSel) { $r = ' ▸ ' + $r.TrimStart() }
            $rows.Add((New-BuddyHubRow $l $r $layout $script:HubPalette.Text $(if ($isSel) { $script:HubPalette.Selected } else { $script:HubPalette.Text })))
        }
        $rows.Add((New-BuddyHubFullRow '  ↑↓ move   Enter choose   Esc back   Q quit' $layout $script:HubPalette.Muted))
    }
    Show-BuddyHubScreen 'BUDDY HUB   ·   Privacy & chat history' 'you are in control of your data' $rows.ToArray()
}
function Invoke-BuddyHubAction {
    param([string]$Root = '', [string]$ConfigDir = '', [string]$AppDir = '', [bool]$ServerSetup = $false)
    $script:HubRoot = $Root
    $script:HubAppDir = $AppDir
    $script:HubConfigDir = $ConfigDir
    $script:HubServerSetup = $ServerSetup
    Enable-BuddyHubVT
    $savedOutEncoding = $null
    try { $savedOutEncoding = [Console]::OutputEncoding; [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) } catch {
        Write-BuddyCatch -Context 'setting UTF-8 output for buddy hub' -ErrorRecord $_ -Level 'DEBUG'
    }
    $esc = $script:HubEsc
    [Console]::Out.Write("${esc}[?25l${esc}[2J${esc}[H")
    $result = 'closed'
    try {
        :main while ($true) {
            $page = 'home'
            $selected = 0
            $message = ''
            $edit = $null
            $editIndex = 0
            while ($true) {
                if ($page -eq 'home') {
                    Show-BuddyHubHome $selected $message
                    $message = ''
                    $key = Read-BuddyHubKey
                    if ($key.Key -in 'Q' -or $key.Char -eq 'q') { break main }
                    if ($key.Key -in 'Up', 'K') { $selected = ($selected + 9) % 10; continue }
                    if ($key.Key -in 'Down', 'J') { $selected = ($selected + 1) % 10; continue }
                    if ($key.Key -eq 'S' -or $key.Char -eq 's') { $edit = Get-BuddyHubSettings; $editIndex = 0; $page = 'settings'; continue }
                    if ($key.Key -notin 'Enter', 'Spacebar' -and $key.Char -ne ' ') { continue }
                    switch ($selected) {
                        0 {
                            if ($ServerSetup) {
                                [Console]::Out.Write("${esc}[?25h${esc}[0m${esc}[2J${esc}[H")
                                & /bin/bash ([IO.Path]::Combine($AppDir, 'buddy.sh'))
                                Write-Host ''; Write-Host 'Press any key to return to buddy hub...'
                                $null = Read-BuddyHubKey
                            } else { Invoke-BuddyHubChild $AppDir 'launch.ps1' }
                        }
                        1 { Invoke-BuddyHubChild $AppDir 'setup.ps1' }
                        2 { $page = 'phone'; $selected = 0 }
                        3 { Invoke-BuddyHubChild $AppDir 'privacy.ps1' @('models') }
                        4 { Invoke-BuddyHubChild $AppDir 'privacy.ps1' @('style') }
                        5 { Invoke-BuddyHubChild $AppDir 'privacy.ps1' @('schedule') }
                        6 { $edit = Get-BuddyHubSettings; $editIndex = 0; $page = 'settings' }
                        7 { $page = 'privacy'; $selected = 0 }
                        8 { Invoke-BuddyHubChild $AppDir 'doctor.ps1' }
                        9 { break main }
                    }
                } elseif ($page -eq 'settings') {
                    Show-BuddyHubSettings $edit $editIndex $message
                    $message = ''
                    $key = Read-BuddyHubKey
                    if ($key.Key -eq 'Escape') { $page = 'home'; $selected = 6; continue }
                    if ($key.Key -in 'Q' -or $key.Char -eq 'q') { break main }
                    if ($key.Key -in 'Up', 'K') { $editIndex = ($editIndex + 2) % 3; continue }
                    if ($key.Key -in 'Down', 'J') { $editIndex = ($editIndex + 1) % 3; continue }
                    if ($key.Key -eq 'S' -or $key.Char -eq 's') {
                        Save-BuddySettings $Root $edit
                        $null = Set-BuddyPhoneAutostart $Root ([bool]$edit['phoneAutostart'])
                        $result = 'saved'
                        break main
                    }
                    $change = 0
                    if ($key.Key -in 'Left', 'H') { $change = -1 }
                    elseif ($key.Key -in 'Right', 'L', 'Enter', 'Spacebar' -or $key.Char -eq ' ') { $change = 1 }
                    if ($change -ne 0) {
                        if ($editIndex -eq 0) {
                            $order = @('keep', '7', '30', 'close')
                            $idx = [array]::IndexOf($order, [string]$edit['retention'])
                            if ($idx -lt 0) { $idx = 0 }
                            $edit['retention'] = $order[(($idx + $change) % 4 + 4) % 4]
                        } elseif ($editIndex -eq 1) { $edit['phoneAutostart'] = -not [bool]$edit['phoneAutostart'] }
                        else { $edit['beginnerMode'] = -not [bool]$edit['beginnerMode'] }
                    }
                } elseif ($page -eq 'phone') {
                    Show-BuddyHubPhone $selected
                    $key = Read-BuddyHubKey
                    if ($key.Key -eq 'Escape') { $page = 'home'; $selected = 2; continue }
                    if ($key.Key -in 'Q' -or $key.Char -eq 'q') { break main }
                    if ($key.Key -in 'Up', 'K') { $selected = ($selected + 3) % 4; continue }
                    if ($key.Key -in 'Down', 'J') { $selected = ($selected + 1) % 4; continue }
                    if ($key.Key -notin 'Enter', 'Spacebar' -and $key.Char -ne ' ') { continue }
                    if ($selected -eq 0) { Invoke-BuddyHubChild $AppDir 'phone.ps1' @('-Root', $Root) }
                    elseif ($selected -eq 1) { Invoke-BuddyHubChild $AppDir 'phone.ps1' @('-Root', $Root, '-Start') }
                    elseif ($selected -eq 2) { Invoke-BuddyHubChild $AppDir 'phone.ps1' @('-Root', $Root, '-Off') }
                    else { $page = 'home'; $selected = 2 }
                } elseif ($page -eq 'privacy') {
                    Show-BuddyHubPrivacy $selected
                    $key = Read-BuddyHubKey
                    if ($key.Key -eq 'Escape') { $page = 'home'; $selected = 7; continue }
                    if ($key.Key -in 'Q' -or $key.Char -eq 'q') { break main }
                    if ($key.Key -in 'Up', 'K') { $selected = ($selected + 3) % 4; continue }
                    if ($key.Key -in 'Down', 'J') { $selected = ($selected + 1) % 4; continue }
                    if ($key.Key -notin 'Enter', 'Spacebar' -and $key.Char -ne ' ') { continue }
                    if ($selected -eq 0) { Invoke-BuddyHubChild $AppDir 'privacy.ps1' @('show') }
                    elseif ($selected -eq 1) { Invoke-BuddyHubChild $AppDir 'privacy.ps1' @('clear') }
                    elseif ($selected -eq 2) { Invoke-BuddyHubChild $AppDir 'privacy.ps1' @('export') }
                    else { $page = 'home'; $selected = 7 }
                }
            }
        }
    } finally {
        [Console]::Out.Write("${esc}[?25h${esc}[0m${esc}[2J${esc}[H")
        if ($null -ne $savedOutEncoding) { try { [Console]::OutputEncoding = $savedOutEncoding } catch {
            Write-BuddyCatch -Context 'restoring console encoding after buddy hub' -ErrorRecord $_ -Level 'DEBUG'
        } }
    }
    if ($result -eq 'saved') { Write-Host 'Saved settings. Closing buddy hub...' }
    else { Write-Host 'buddy hub closed.' }
    return 0
}
