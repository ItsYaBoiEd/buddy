$ErrorActionPreference = 'Stop'
$root = if ($env:BUDDY_HOME) { [IO.Path]::GetFullPath($env:BUDDY_HOME).TrimEnd('\', '/') } else { [IO.Path]::Combine($env:LOCALAPPDATA, 'buddy') }
$configDir = [IO.Path]::Combine($root, 'home', 'config', 'opencode')
$exe = [IO.Path]::Combine($root, 'runtime', 'opencode.exe')
$work = [IO.Path]::Combine($root, 'work')

. (Join-Path $PSScriptRoot 'secrets.ps1')
Import-BuddySecretsEnv $configDir

# One-time welcome screen on the first normal launch.
$welcomeFile = [IO.Path]::Combine($root, 'home', 'welcomed')
if (-not [IO.File]::Exists($welcomeFile) -and -not $env:BUDDY_TEST_CAPTURE -and -not $env:BUDDY_NO_WELCOME) {
    $redirected = $false
    try { $redirected = [Console]::IsOutputRedirected } catch {}
    if (-not $redirected) {
        Write-Host ''
        Write-Host '============================================================'
        Write-Host " You're set up! This is buddy."
        Write-Host ' Type anything to try me, or click Phone buddy on your desktop to use me from your phone.'
        Write-Host ' Try: "Summarize this page: <link>"  |  "Help me write an email"  |  "Find free AI tools"'
        Write-Host ' Type /help or /start for ideas, /models to switch models.'
        Write-Host '============================================================'
        Write-Host ' Press Enter to open buddy...'
        try { [void](Read-Host) } catch {}
        try {
            $welcomeDir = [IO.Path]::GetDirectoryName($welcomeFile)
            if (-not [IO.Directory]::Exists($welcomeDir)) { $null = [IO.Directory]::CreateDirectory($welcomeDir) }
            [IO.File]::WriteAllText($welcomeFile, '1')
        } catch {}
    }
}

# Apply the chosen chat-history retention before opening buddy.
$chatStore = Join-Path $PSScriptRoot 'chatstore.ps1'
if ([IO.File]::Exists($chatStore)) {
    . $chatStore
    try { Invoke-BuddyRetention -Root $root -Stage 'before' } catch {}
}

Set-Location -LiteralPath $work
$env:PWD = $work
$saved = $ErrorActionPreference
$ErrorActionPreference = 'Continue'
$list = & $exe session list 2>$null
$listCode = $LASTEXITCODE
$ErrorActionPreference = $saved
$continue = @()
if ($listCode -eq 0 -and (($list -join "`n") -cmatch '(?m)^ses_')) { $continue = @('--continue') }
$ErrorActionPreference = 'Continue'
& $exe $work @continue
$code = $LASTEXITCODE
$ErrorActionPreference = $saved

if ([IO.File]::Exists($chatStore)) {
    try { Invoke-BuddyRetention -Root $root -Stage 'after' } catch {}
}
exit $code
