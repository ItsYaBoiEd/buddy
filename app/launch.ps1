$ErrorActionPreference = 'Stop'
$root = if ($env:BUDDY_HOME) { [IO.Path]::GetFullPath($env:BUDDY_HOME).TrimEnd('\', '/') } else { [IO.Path]::Combine($env:LOCALAPPDATA, 'buddy') }
$configDir = [IO.Path]::Combine($root, 'home', 'config', 'opencode')
$exe = [IO.Path]::Combine($root, 'runtime', 'opencode.exe')
$work = [IO.Path]::Combine($root, 'work')

. (Join-Path $PSScriptRoot 'secrets.ps1')
Import-BuddySecretsEnv $configDir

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
