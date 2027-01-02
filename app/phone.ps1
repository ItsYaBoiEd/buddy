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
. (Join-Path $PSScriptRoot 'chatstore.ps1')

function Resolve-BuddyRoot {
    if ($Root) { return [IO.Path]::GetFullPath($Root).TrimEnd('\', '/') }
    if ($env:BUDDY_HOME) { return [IO.Path]::GetFullPath($env:BUDDY_HOME).TrimEnd('\', '/') }
    if ($serverSetup) {
        $dataDir = if ($env:XDG_DATA_HOME) { $env:XDG_DATA_HOME } else { [IO.Path]::Combine($env:HOME, '.local', 'share') }
        return [IO.Path]::Combine($dataDir, 'buddy')
    }
    return [IO.Path]::Combine($env:LOCALAPPDATA, 'buddy')
}

function Test-BuddyPairingCommandLine([string]$CommandLine, [string]$Exe) {
    if (-not $CommandLine) { return $false }
    if ($CommandLine.IndexOf($Exe, [StringComparison]::OrdinalIgnoreCase) -lt 0) { return $false }
    return ($CommandLine -match '(?i)(^|[\s"])pair([\s"]|$)')
}

function Stop-BuddyPairingProcess([int]$WrapperId, [string]$Exe) {
    if (-not $WrapperId) { return }
    $children = @()
    if ($serverSetup) {
        try {
            $rows = & ps -eo pid=,ppid=,command= 2>$null
            foreach ($row in $rows) {
                $match = [regex]::Match([string]$row, '^\s*(\d+)\s+(\d+)\s+(.*)$')
                if (-not $match.Success) { continue }
                $parentId = 0
                if (-not [int]::TryParse($match.Groups[2].Value, [ref]$parentId)) { continue }
                if ($parentId -ne $WrapperId) { continue }
                if (Test-BuddyPairingCommandLine $match.Groups[3].Value $Exe) {
                    $childId = 0
                    if ([int]::TryParse($match.Groups[1].Value, [ref]$childId) -and $childId -ne $PID) { $children += $childId }
                }
            }
        } catch {
            Write-BuddyCatch -Context "listing direct child of phone pairing $WrapperId" -ErrorRecord $_ -Root $root -Level 'DEBUG'
        }
    } else {
        $rows = @()
        try {
            $rows = @(Get-CimInstance Win32_Process -Filter "ParentProcessId = $WrapperId" -ErrorAction Stop)
        } catch {
            try { $rows = @(Get-WmiObject Win32_Process -Filter "ParentProcessId = $WrapperId" -ErrorAction Stop) } catch {
                Write-BuddyCatch -Context "listing direct child of phone pairing $WrapperId" -ErrorRecord $_ -Root $root -Level 'DEBUG'
            }
        }
        foreach ($row in $rows) {
            $childId = 0
            if (-not [int]::TryParse([string]$row.ProcessId, [ref]$childId)) { continue }
            if ($childId -eq $PID) { continue }
            if (Test-BuddyPairingCommandLine ([string]$row.CommandLine) $Exe) { $children += $childId }
        }
    }
    foreach ($child in $children) {
        try { Stop-Process -Id $child -Force -ErrorAction SilentlyContinue } catch {
            Write-BuddyCatch -Context "stopping phone pairing command $child" -ErrorRecord $_ -Root $root -Level 'DEBUG'
        }
    }
    try { Stop-Process -Id $WrapperId -Force -ErrorAction SilentlyContinue } catch {
        Write-BuddyCatch -Context "stopping timed-out phone pairing wrapper $WrapperId" -ErrorRecord $_ -Root $root -Level 'DEBUG'
    }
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
        Import-BuddySecretsEnv $configDir
        Set-BuddyOpenCodeEnvironment $root
        Show-BuddyFirstStartMessage -Root $root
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
Set-BuddyOpenCodeEnvironment $root
# The phone may start before any window is opened after an update.
Invoke-BuddyShippedRefresh $root $PSScriptRoot
Set-Location -LiteralPath $workDir
$env:PWD = $workDir

if ($Start -or $Action -ieq 'start') {
    Show-BuddyFirstStartMessage -Root $root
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
Show-BuddyFirstStartMessage -Root $root
$null = & $exe service start 2>$null | Out-Null
$redirected = $false
try { $redirected = [Console]::IsOutputRedirected } catch {
    Write-BuddyCatch -Context 'checking whether phone output is redirected' -ErrorRecord $_ -Root $root -Level 'DEBUG'
}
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
$timedOut = $false
$refusal = ''
# The program gives up on its own after 3 minutes and says why; this is the backstop behind it.
$timeoutSeconds = 200
if ($env:BUDDY_TEST_PHONE_TIMEOUT -match '^[0-9]+$' -and [int]$env:BUDDY_TEST_PHONE_TIMEOUT -gt 0) { $timeoutSeconds = [int]$env:BUDDY_TEST_PHONE_TIMEOUT }
$launcherFile = $null
try {
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $workDir
    if ($serverSetup) {
        $launcherFile = [IO.Path]::Combine($homeDir, 'tmp', "pair-$id.sh")
        $shQuote = { param($s) "'" + $s.Replace("'", "'\''") + "'" }
        $line = '#!/bin/sh' + "`n" + 'umask 077; ' + (& $shQuote $exe) + ' pair --remote --yes > ' + (& $shQuote $pairOut) + ' 2> ' + (& $shQuote $pairErr) + "`n"
        [IO.File]::WriteAllText($launcherFile, $line, [Text.UTF8Encoding]::new($false))
        $psi.FileName = '/bin/sh'
        $psi.Arguments = (& $shQuote $launcherFile)
    } else {
        $launcherFile = [IO.Path]::Combine($homeDir, 'tmp', "pair-$id.cmd")
        $quote = { param($s) '"' + $s.Replace('%', '%%') + '"' }
        $content = '@echo off' + "`r`n" + (& $quote $exe) + ' pair --remote --yes > ' + (& $quote $pairOut) + ' 2> ' + (& $quote $pairErr) + "`r`n"
        [IO.File]::WriteAllText($launcherFile, $content, [Text.Encoding]::Default)
        $psi.FileName = $env:ComSpec
        $psi.Arguments = '/d /c "' + $launcherFile + '"'
    }
    $pairProcess = [Diagnostics.Process]::Start($psi)
    if (-not $pairProcess) { throw 'Phone pairing could not start.' }
    Write-Host 'Making a link for your phone. This can take a minute or two.'
    $finished = $pairProcess.WaitForExit($timeoutSeconds * 1000)
    if (-not $finished) {
        $timedOut = $true
        Stop-BuddyPairingProcess $pairProcess.Id $exe
        try { $null = $pairProcess.WaitForExit(5000) } catch {
            Write-BuddyCatch -Context 'waiting for timed-out phone pairing to stop' -ErrorRecord $_ -Root $root -Level 'DEBUG'
        }
        $code = 1
    } else {
        $code = $pairProcess.ExitCode
    }
} catch {
    Write-BuddyCatch -Context 'starting phone pairing' -ErrorRecord $_ -Root $root
    $code = 1
} finally {
    if ($launcherFile) {
        try { [IO.File]::Delete($launcherFile) } catch {
            Write-BuddyCatch -Context "deleting phone pairing launcher $launcherFile" -ErrorRecord $_ -Root $root -Level 'DEBUG'
        }
    }
}
$utf8NoBom = [Text.UTF8Encoding]::new($false)
try {
    foreach ($file in $pairOut, $pairErr) {
        if (-not [IO.File]::Exists($file)) { continue }
        try {
            Set-BuddyPrivateFile $file
            $bytes = [IO.File]::ReadAllBytes($file)
            if ($bytes.Length) {
                $text = $utf8NoBom.GetString($bytes).TrimEnd("`r", "`n")
                if ($redirected) { $text = [regex]::Replace($text, "$([char]27)\[[0-9;?]*[ -/]*[@-~]", '') }
                if ($code -eq 0) {
                    if ($text) {
                        $dropLines = @(
                            'This will expose your OpenCode server to the internet.',
                            'To pair locally instead, run `opencode pair` without the --remote flag.',
                            'Setting up remote access; this can take a minute...'
                        )
                        foreach ($line in [regex]::Split($text, '\r?\n')) {
                            $clean = [regex]::Replace($line, "$([char]27)\[[0-9;?]*[ -/]*[@-~]", '')
                            $normalized = [regex]::Replace($clean, '^[\s\u2500-\u257F\u2580-\u259F\u25A0-\u25FF]+', '').TrimEnd()
                            if (($dropLines -ccontains $normalized) -or $normalized.StartsWith('Traffic is end-to-end encrypted, and access ') -or $clean.Trim() -ceq [string][char]0x2502) { continue }
                            [Console]::Out.WriteLine($line)
                        }
                    }
                } elseif ($text) {
                    $text = [regex]::Replace($text, '(/auth/connect/)\S+', '$1[hidden]')
                    # OpenCode's link service turned it down: not the person's connection.
                    if ($text -cmatch 'RateLimitedError: [^\r\n]*try again in (a minute|\d+ minutes)') {
                        $refusal = "OpenCode's phone link service has made too many links for your internet connection. Try again in $($Matches[1])"
                    } elseif ($text -cmatch 'ServiceUnavailableError: ') {
                        $refusal = "OpenCode's phone link service is busy right now, so there is no link yet. Nothing is wrong on your side. Try again later"
                    }
                    $streamName = if ($file -eq $pairOut) { 'output' } else { 'error output' }
                    $reason = if ($timedOut) { "timed out after $timeoutSeconds seconds" } else { "exited $code" }
                    Write-BuddyLog -Message "Phone pairing $streamName ($reason): $text" -Level 'ERROR' -Root $root
                }
            }
        } catch {
            Write-BuddyCatch -Context "reading phone pairing output $file" -ErrorRecord $_ -Root $root
        } finally {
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
if ($timedOut) {
    Write-BuddyLog -Message "Phone pairing timed out after $timeoutSeconds seconds." -Level 'ERROR' -Root $root
    # When their service is overloaded it accepts the link and then never finishes it.
    if (-not $refusal) { $refusal = "OpenCode's phone link service didn't finish your link in time. That is usually their service, not your PC or your internet. Try again later" }
}
if ($code -ne 0) {
    if ($refusal) {
        Write-Host "$refusal $(if ($serverSetup) { 'with buddy --phone.' } else { 'from the Phone buddy icon on your desktop.' })"
    } elseif ($serverSetup) {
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
