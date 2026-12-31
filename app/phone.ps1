[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$Action,
    [string]$Root,
    [switch]$Off,
    [switch]$Start
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$serverSetup = $IsLinux -or $IsMacOS -or $env:BUDDY_TEST_LINUX -eq '1' -or $env:BUDDY_TEST_MACOS -eq '1'
. (Join-Path $PSScriptRoot 'secrets.ps1')
. (Join-Path $PSScriptRoot 'logging.ps1')

function Resolve-BuddyRoot {
    if ($Root) { return [IO.Path]::GetFullPath($Root).TrimEnd('\', '/') }
    if ($env:BUDDY_HOME) { return [IO.Path]::GetFullPath($env:BUDDY_HOME).TrimEnd('\', '/') }
    if ($serverSetup) {
        $dataDir = if ($env:XDG_DATA_HOME) { $env:XDG_DATA_HOME } else { [IO.Path]::Combine($env:HOME, '.local', 'share') }
        return [IO.Path]::Combine($dataDir, 'buddy')
    }
    return [IO.Path]::Combine($env:LOCALAPPDATA, 'buddy')
}

$root = Resolve-BuddyRoot
$homeDir = [IO.Path]::Combine($root, 'home')
$configDir = [IO.Path]::Combine($homeDir, 'config', 'opencode')
$workDir = [IO.Path]::Combine($root, 'work')
$exe = [IO.Path]::Combine($root, 'runtime', $(if ($serverSetup) { 'opencode' } else { 'opencode.exe' }))
$configFile = [IO.Path]::Combine($configDir, 'opencode.json')
$serviceFile = [IO.Path]::Combine($configDir, 'service.json')
$markerFile = [IO.Path]::Combine($homeDir, 'phone.json')

if ($Off -or $Action -ieq 'off') {
    if ([IO.File]::Exists($exe)) {
        $env:OPENCODE_CONFIG = [IO.Path]::Combine($root, 'app', 'search.json')
        $env:XDG_CONFIG_HOME = [IO.Path]::Combine($homeDir, 'config')
        $env:XDG_DATA_HOME = [IO.Path]::Combine($homeDir, 'data')
        $env:XDG_CACHE_HOME = [IO.Path]::Combine($homeDir, 'cache')
        $env:XDG_STATE_HOME = [IO.Path]::Combine($homeDir, 'state')
        $env:OPENCODE_CONFIG_PROJECT_DISABLE = '1'
        $env:OPENCODE_DISABLE_CLAUDE_CODE = '1'
        $env:OPENCODE_DISABLE_AUTOUPDATE = '1'
        $env:OPENCODE_DISABLE_FREE_MODELS = '1'
        Import-BuddySecretsEnv $configDir
        & $exe service stop *> $null
    }
    $stateServiceFile = [IO.Path]::Combine($homeDir, 'state', 'opencode', 'service.json')
    foreach ($file in $markerFile, $serviceFile, $stateServiceFile) {
        if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) }
    }
    Write-Host 'Phone access is off.'
    if ($serverSetup) { Write-Host 'You can turn it back on anytime with buddy --phone.' }
    else { Write-Host 'You can turn it back on anytime with buddy --phone (or double-click the Phone buddy icon on your desktop).' }
    exit 0
}

if (-not [IO.File]::Exists($exe)) {
    Write-Host "buddy isn't installed properly: run the install line again."
    exit 1
}
if (-not [IO.File]::Exists($configFile)) {
    Write-Host 'Set up buddy first: run buddy, then use Phone buddy again.'
    exit 1
}

foreach ($name in 'OPENCODE_CONFIG_CONTENT', 'OPENCODE_CONFIG_DIR', 'OPENCODE_DB', 'OPENCODE_TEST_HOME') {
    Remove-Item "Env:$name" -ErrorAction SilentlyContinue
}
foreach ($item in @(Get-ChildItem Env:)) {
    if ($item.Name -like 'OPENCODE_SERVER*') { Remove-Item "Env:$($item.Name)" -ErrorAction SilentlyContinue }
}
$env:OPENCODE_CONFIG = [IO.Path]::Combine($root, 'app', 'search.json')
$env:XDG_CONFIG_HOME = [IO.Path]::Combine($homeDir, 'config')
$env:XDG_DATA_HOME = [IO.Path]::Combine($homeDir, 'data')
$env:XDG_CACHE_HOME = [IO.Path]::Combine($homeDir, 'cache')
$env:XDG_STATE_HOME = [IO.Path]::Combine($homeDir, 'state')
$env:OPENCODE_CONFIG_PROJECT_DISABLE = '1'
$env:OPENCODE_DISABLE_CLAUDE_CODE = '1'
$env:OPENCODE_DISABLE_AUTOUPDATE = '1'
$env:OPENCODE_DISABLE_FREE_MODELS = '1'
if ($serverSetup) {
    $env:TMPDIR = [IO.Path]::Combine($homeDir, 'tmp')
} else {
    $env:TEMP = [IO.Path]::Combine($homeDir, 'tmp')
    $env:TMP = $env:TEMP
}
New-BuddyPrivateDirectory $root
New-BuddyPrivateDirectory $homeDir
foreach ($dir in $configDir, $env:XDG_DATA_HOME, $env:XDG_CACHE_HOME, $env:XDG_STATE_HOME, $env:TMPDIR, $env:TEMP, $workDir) {
    if ($dir) { New-BuddyPrivateDirectory $dir }
}
Import-BuddySecretsEnv $configDir
# The phone may start before any window is opened after an update.
. (Join-Path $PSScriptRoot 'chatstore.ps1')
Invoke-BuddyShippedRefresh $root $PSScriptRoot
Set-Location -LiteralPath $workDir
$env:PWD = $workDir

if ($Start -or $Action -ieq 'start') {
    & $exe service start
    $startCode = $LASTEXITCODE
    if ($startCode -eq 0) {
        if ($serverSetup) {
            Write-Host 'Phone buddy service is on. Keep this server on and online while you use buddy from your phone.'
            Write-Host 'For a new phone link, run buddy --phone.'
        } else {
            Write-Host 'Phone buddy service is on. Keep this PC on, awake and online while you use buddy from your phone.'
            Write-Host 'For a new phone link, run buddy --phone or double-click the Phone buddy icon on your desktop.'
        }
    }
    exit $startCode
}

Write-Host 'Phone buddy: open the link below (or scan the QR code) in the OpenCode app on your phone. Scan this in the OpenCode app - same chats will appear there. No second setup needed.'
# Start the service on its own first so it never inherits an installer or caller output pipe.
$null = & $exe service start 2>$null | Out-Null
$redirected = $false
try { $redirected = [Console]::IsOutputRedirected } catch {
    Write-BuddyCatch -Context 'checking whether phone output is redirected' -ErrorRecord $_ -Root $root -Level 'DEBUG'
}
if ($redirected) {
    # A background service started by pair inherits our output handle. When output is a
    # pipe (scripted install, tests) that keeps the caller waiting for end-of-file forever;
    # use files instead, then show what pair printed.
    $id = [guid]::NewGuid().ToString('N')
    $pairOut = [IO.Path]::Combine($homeDir, 'tmp', "pair-$id.out")
    $pairErr = [IO.Path]::Combine($homeDir, 'tmp', "pair-$id.err")
    $savedEncoding = $null
    try {
        $savedEncoding = [Console]::OutputEncoding
        [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
    } catch {
        Write-BuddyCatch -Context 'setting UTF-8 console encoding for phone pairing' -ErrorRecord $_ -Root $root
    }
    $code = 1
    try {
        if ($serverSetup) {
            $shQuote = { param($s) "'" + $s.Replace("'", "'\''") + "'" }
            $line = 'umask 077; exec ' + (& $shQuote $exe) + ' pair --remote --yes > ' + (& $shQuote $pairOut) + ' 2> ' + (& $shQuote $pairErr)
            & /bin/sh -c $line
            $code = $LASTEXITCODE
        } else {
            $batch = [IO.Path]::Combine($homeDir, 'tmp', "pair-$id.cmd")
            $quote = { param($s) '"' + $s.Replace('%', '%%') + '"' }
            $content = '@echo off' + "`r`n" + (& $quote $exe) + ' pair --remote --yes > ' + (& $quote $pairOut) + ' 2> ' + (& $quote $pairErr) + "`r`n"
            [IO.File]::WriteAllText($batch, $content, [Text.Encoding]::Default)
            try {
                & $env:ComSpec /d /c $batch
                $code = $LASTEXITCODE
            } finally {
                try { [IO.File]::Delete($batch) } catch {
                    Write-BuddyCatch -Context "deleting phone pairing batch $batch" -ErrorRecord $_ -Root $root -Level 'DEBUG'
                }
            }
        }
    } finally {
        # Show what pair printed, then restore the console encoding if we changed it.
    }
    $utf8NoBom = [Text.UTF8Encoding]::new($false)
    try {
        foreach ($file in $pairOut, $pairErr) {
            if ([IO.File]::Exists($file)) {
                Set-BuddyPrivateFile $file
                $bytes = [IO.File]::ReadAllBytes($file)
                if ($bytes.Length) {
                    $text = $utf8NoBom.GetString($bytes).TrimEnd("`r", "`n")
                    $text = [regex]::Replace($text, "$([char]27)\[[0-9;?]*[ -/]*[@-~]", '')
                    [Console]::Out.WriteLine($text)
                }
                try { [IO.File]::Delete($file) } catch {
                    Write-BuddyCatch -Context "deleting phone pairing output $file" -ErrorRecord $_ -Root $root -Level 'DEBUG'
                }
            }
        }
    } finally {
        if ($null -ne $savedEncoding) { try { [Console]::OutputEncoding = $savedEncoding } catch {
            Write-BuddyCatch -Context 'restoring console encoding after phone pairing' -ErrorRecord $_ -Root $root -Level 'DEBUG'
        } }
    }
} else {
    & $exe pair --remote --yes
    $code = $LASTEXITCODE
}
if ($code -ne 0) {
    if ($serverSetup) {
        Write-Host "Phone buddy couldn't get a pairing link right now. Check your internet connection, keep this server on and online, then run buddy --phone again."
    } else {
        Write-Host "Phone buddy couldn't get a pairing link right now. Check your internet connection, keep this PC on and awake, then try again from the Phone buddy icon on your desktop."
    }
    exit 1
}
New-BuddyPrivateDirectory $homeDir
[IO.File]::WriteAllText($markerFile, '{"on":true}')
Set-BuddyPrivateFile $markerFile
Write-Host 'Phone buddy is on. Your phone uses the same buddy and key as your PC; each link works once and expires in 5 minutes.'
if ($serverSetup) {
    Write-Host 'Keep this server on and online while you use buddy from your phone.'
    Write-Host 'If your phone stops working or the link dies, run buddy --phone for a fresh link.'
} else {
    Write-Host 'Keep this PC on, awake and online while you use buddy from your phone.'
    Write-Host 'If your phone stops working or the link dies, double-click the Phone buddy icon on your desktop (or run buddy --phone) for a fresh link.'
}
Write-Host 'To turn phone access off, run buddy --phone off.'
exit 0
