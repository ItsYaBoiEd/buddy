$ErrorActionPreference = 'Stop'
$root = if ($env:BUDDY_HOME) { [IO.Path]::GetFullPath($env:BUDDY_HOME).TrimEnd('\', '/') } elseif ($IsLinux -or $IsMacOS) { [IO.Path]::Combine($env:HOME, '.local', 'share', 'buddy') } else { [IO.Path]::Combine($env:LOCALAPPDATA, 'buddy') }
$configDir = [IO.Path]::Combine($root, 'home', 'config', 'opencode')
$exe = [IO.Path]::Combine($root, 'runtime', 'opencode.exe')
$work = [IO.Path]::Combine($root, 'work')

. (Join-Path $PSScriptRoot 'secrets.ps1')
Import-BuddySecretsEnv $configDir
$chatStore = Join-Path $PSScriptRoot 'chatstore.ps1'
if ([IO.File]::Exists($chatStore)) { . $chatStore }
if (Get-Command New-BuddyPrivateDirectory -ErrorAction SilentlyContinue) {
    New-BuddyPrivateDirectory $root
    New-BuddyPrivateDirectory ([IO.Path]::Combine($root, 'home'))
}

# After an update, bring the saved instructions and permission rules up to date.
if (Get-Command Invoke-BuddyShippedRefresh -ErrorAction SilentlyContinue) { Invoke-BuddyShippedRefresh $root $PSScriptRoot }
Set-BuddyOpenCodeEnvironment $root

# One-time clickable welcome window on the first normal launch.
$welcomePrompt = ''
$welcomeFile = [IO.Path]::Combine($root, 'home', 'welcomed')
if (-not [IO.File]::Exists($welcomeFile) -and -not $env:BUDDY_TEST_CAPTURE -and -not $env:BUDDY_NO_WELCOME) {
    $redirected = $false
    try { $redirected = [Console]::IsOutputRedirected } catch {
        Write-BuddyCatch -Context 'checking whether launch output is redirected' -ErrorRecord $_ -Root $root -Level 'DEBUG'
    }
    if (-not $redirected) {
        try {
            Add-Type -AssemblyName System.Windows.Forms
            Add-Type -AssemblyName System.Drawing
            $form = New-Object Windows.Forms.Form
            $form.Text = 'Welcome to buddy'
            $form.Width = 500
            $form.Height = 340
            $form.StartPosition = 'CenterScreen'
            $form.FormBorderStyle = 'FixedDialog'
            $form.MaximizeBox = $false
            $title = New-Object Windows.Forms.Label
            $title.Text = "You're set up! This is buddy.`nPick one to start, or close this and type anything in buddy:"
            $title.Left = 18; $title.Top = 14; $title.Width = 450; $title.Height = 44
            $form.Controls.Add($title)
            $examples = @(
                @('Sort out a messy folder', 'Turn a messy folder of mine into one tidy page. Tell me where to put the files so you can work on them, and ask what I want on the page. Then do it.'),
                @('Make me a small program', 'Make me a small program. Ask me what it should do, then write it, run it and show me that it works.'),
                @('Look something up', 'Look something up on the web for me. Ask me what, then answer with links to the pages you used.'),
                @('Write an email', 'Help me write an email. Ask me who it is to and what it should say.')
            )
            $top = 62
            foreach ($example in $examples) {
                $button = New-Object Windows.Forms.Button
                $button.Text = $example[0]
                $button.Tag = $example[1]
                $button.Left = 18; $button.Top = $top; $button.Width = 450; $button.Height = 38
                $button.Add_Click({ $script:welcomePrompt = [string]$this.Tag; $form.Close() })
                $form.Controls.Add($button)
                $top += 46
            }
            $phoneNote = New-Object Windows.Forms.Label
            $phoneNote.Text = 'Phone stops working? Double-click Phone buddy on your desktop for a fresh link.'
            $phoneNote.Left = 18; $phoneNote.Top = 258; $phoneNote.Width = 450; $phoneNote.Height = 20
            $form.Controls.Add($phoneNote)
            [void]$form.ShowDialog()
        } catch {
            Write-BuddyCatch -Context 'showing the welcome window' -ErrorRecord $_ -Root $root
            Write-Host "You're set up! This is buddy. Type anything to try me, or click Phone buddy on your desktop to use me from your phone. If your phone stops working, double-click Phone buddy for a fresh link."
        }
        try {
            $welcomeDir = [IO.Path]::GetDirectoryName($welcomeFile)
            if (-not [IO.Directory]::Exists($welcomeDir)) { $null = [IO.Directory]::CreateDirectory($welcomeDir) }
            [IO.File]::WriteAllText($welcomeFile, '1')
        } catch {
            Write-BuddyCatch -Context "writing welcome marker $welcomeFile" -ErrorRecord $_ -Root $root
        }
    }
}

# A simple new-version note (cached once a day, skipped in tests).
try {
    $updateNotice = Get-BuddyUpdateNotice $root
    if ($updateNotice) { Write-Host $updateNotice }
} catch {
    Write-BuddyCatch -Context 'checking for a newer buddy release' -ErrorRecord $_ -Root $root -Level 'DEBUG'
}

# Apply the chosen chat-history retention before opening buddy.
$chatStore = Join-Path $PSScriptRoot 'chatstore.ps1'
if ([IO.File]::Exists($chatStore)) {
    . $chatStore
    try {
        $closed = Stop-BuddyInteractiveClient $root
        if ($closed -gt 0) { Write-Host 'buddy was already open; closing the earlier window so only one stays open.' }
    } catch {
        Write-BuddyCatch -Context 'closing an earlier buddy window before launch' -ErrorRecord $_ -Root $root
    }
    try { Invoke-BuddyRetention -Root $root -Stage 'before' } catch {
        Write-BuddyCatch -Context 'applying chat retention before launch' -ErrorRecord $_ -Root $root
    }
}

Set-Location -LiteralPath $work
$env:PWD = $work
if (Get-Command Show-BuddyFirstStartMessage -ErrorAction SilentlyContinue) { Show-BuddyFirstStartMessage -Root $root }
$saved = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$list = & $exe session list 2>$null
$listCode = $LASTEXITCODE
$ErrorActionPreference = $saved
try { Sync-BuddyFreeModel -Root $root -AppDir $PSScriptRoot } catch {
    Write-BuddyCatch -Context 'syncing the free OpenCode model before launch' -ErrorRecord $_ -Root $root
}
$continue = @()
if ($listCode -eq 0 -and (($list -join "`n") -cmatch '(?m)^ses_')) { $continue = @('--continue') }
$ErrorActionPreference = 'Continue'
$launchArgs = @($work) + $continue
if ($welcomePrompt) { $launchArgs += @('--prompt', $welcomePrompt) }
& $exe @launchArgs
$code = $LASTEXITCODE
$ErrorActionPreference = $saved

if ([IO.File]::Exists($chatStore)) {
    try { Invoke-BuddyRetention -Root $root -Stage 'after' } catch {
        Write-BuddyCatch -Context 'applying chat retention after launch' -ErrorRecord $_ -Root $root
    }
}
exit $code
