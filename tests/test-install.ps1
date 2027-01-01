$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$project = Split-Path $PSScriptRoot -Parent
$fixtures = Join-Path $PSScriptRoot 'install-fixtures'
$scratch = Join-Path $fixtures '.scratch'
$run = Join-Path $scratch ('install test ' + [guid]::NewGuid().ToString('N'))
$repo = Join-Path $run 'source'
$dist = Join-Path $repo 'dist'
$mirror = Join-Path $run 'mirror'
$root = Join-Path $run 'buddy home'
$hostExe = (Get-Process -Id $PID).Path
$x64 = 'opencode-windows-x64-baseline.zip'
$arm = 'opencode-windows-arm64.zip'
$linuxAssets = @('opencode-linux-x64-baseline.tar.gz', 'opencode-linux-arm64.tar.gz',
    'opencode-darwin-arm64.zip', 'opencode-darwin-x64-baseline.zip',
    'powershell-7.7.0-linux-x64.tar.gz', 'powershell-7.7.0-linux-arm64.tar.gz',
    'powershell-7.7.0-osx-arm64.tar.gz', 'powershell-7.7.0-osx-x64.tar.gz')
$bundle = 'buddy-1.0.0.zip'
$marker = Join-Path $root 'launch-marker.txt'
$variables = @('TEMP', 'TMP', 'BUDDY_HOME', 'BUDDY_RELEASE_BASE', 'BUDDY_TEST_SHORTCUT_DIR',
    'BUDDY_TEST_BUDDY_SHA256', 'BUDDY_TEST_OPENCODE_SHA256', 'BUDDY_TEST_LAUNCH_FAIL',
    'PROCESSOR_ARCHITECTURE', 'PROCESSOR_ARCHITEW6432', 'DUMP_PATH', 'BUDDY_TEST_SERVICE_FAIL',
    'BUDDY_API_KEY', 'BUDDY_KEENABLE_KEY', 'OPENCODE_PASSWORD', 'OPENCODE_SERVER_TEST')
$saved = @{}
foreach ($key in $variables) { $saved[$key] = [Environment]::GetEnvironmentVariable($key) }

function Assert($condition, $message) {
    if (!$condition) { throw $message }
}
function Digest($path) { (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash }
function Read-ShellScript($path) {
    $bytes = [IO.File]::ReadAllBytes($path)
    $text = [Text.UTF8Encoding]::new($false, $true).GetString($bytes)
    Assert ($text.StartsWith('#!/usr/bin/env bash' + "`n") -and !$text.Contains("`r")) "Expected BOM-free UTF-8 and LF in $path."
    return $text
}
function Assert-Names($actual, $expected) {
    $a = ($actual | Sort-Object) -join '|'
    $e = ($expected | Sort-Object) -join '|'
    Assert ($a -ceq $e) "Expected [$e], got [$a]."
}
function Run-Child([string[]] $arguments, [int] $code, [string] $line) {
    # Windows PowerShell wraps redirected native stderr in ErrorRecord.
    $ErrorActionPreference = 'Continue'
    $output = @(& $hostExe @arguments 2>&1 | ForEach-Object { "$_".Replace('\', '/') })
    $script:childOutput = $output -join ' | '
    Assert ($LASTEXITCODE -eq $code -and $output -ccontains $line) (
        "Expected exit $code and '$line', got exit $LASTEXITCODE and [$($output -join ' | ')].")
}
function Build([int] $code, [string] $line, [string] $version = '1.0.0') {
    Run-Child @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $repo 'release.ps1'),
        '-Version', $version, '-OpencodeDir', $mirror) $code $line
}
function Test-UpstreamDownloads {
    $requests = [Collections.Generic.List[string]]::new()
    function Invoke-WebRequest([switch] $UseBasicParsing, [uri] $Uri, [string] $OutFile) {
        $requests.Add($Uri.AbsoluteUri)
        Copy-Item -LiteralPath (Join-Path $mirror ([IO.Path]::GetFileName($OutFile))) -Destination $OutFile
    }
    $output = & (Join-Path $repo 'release.ps1') -Version 1.0.0
    Assert ($output -contains $installLine) 'Release from the fixture upstream failed.'
    $expectedUrls = foreach ($name in @($arm, $x64) + $linuxAssets) {
        if ($name.StartsWith('powershell-')) {
            "https://github.com/PowerShell/PowerShell/releases/download/v7.7.0/$name"
        } else {
            "https://github.com/anomalyco/opencode/releases/download/v2.4.5/$name"
        }
    }
    Assert-Names $requests $expectedUrls
    # This process has already used ZipFile to make the fake runtime archive.
    $zip = [IO.Compression.ZipFile]::OpenRead((Join-Path $dist $bundle))
    try { Assert ($null -ne $zip.GetEntry('app/buddy.sh')) 'The release ZIP used Windows-only path separators.' }
    finally { $zip.Dispose() }
}
function Install([int] $code, [string] $line) {
    Run-Child @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $dist 'install.ps1')) $code $line
}
function Assert-LaunchCleanup {
    $state = [IO.File]::ReadAllLines((Join-Path $root 'launch-state.txt'))[-1]
    Assert ($state -ceq 'downloads=gone stage=gone lock=released') "During buddy.cmd: $state."
}
function Check-Links {
    $shell = New-Object -ComObject WScript.Shell
    foreach ($place in 'Desktop', 'Programs') {
        foreach ($item in @(
            @{ Name = 'buddy.lnk'; Arguments = ''; Description = 'Open buddy' },
            @{ Name = 'buddy hub.lnk'; Arguments = 'hub'; Description = 'Open buddy hub setup menu' },
            @{ Name = 'Phone buddy.lnk'; Arguments = '--phone'; Description = 'Click me anytime you want a new phone link' }
        )) {
            $file = Join-Path $env:BUDDY_TEST_SHORTCUT_DIR "$place\$($item.Name)"
            Assert ([IO.File]::Exists($file)) "Missing shortcut $file."
            $link = $shell.CreateShortcut($file)
            Assert ($link.TargetPath -eq (Join-Path $root 'app\buddy.cmd')) "Bad $place $($item.Name) target."
            Assert ($link.Arguments -eq $item.Arguments) "Bad $place $($item.Name) arguments."
            Assert ($link.Description -eq $item.Description) "Bad $place $($item.Name) tooltip."
            Assert ($link.WorkingDirectory -eq (Join-Path $root 'app')) "Bad $place $($item.Name) working directory."
            Assert (($link.IconLocation -replace ',\s*0$', ',0') -eq ((Join-Path $root 'runtime\opencode.exe') + ',0')) "Bad $place $($item.Name) icon."
        }
    }
}
function Tree-Digests($path) {
    @(Get-ChildItem -LiteralPath $path -File -Recurse -Force | Sort-Object FullName | ForEach-Object {
        $_.FullName.Substring($path.Length) + '=' + (Digest $_.FullName)
    }) -join '|'
}

$installLine = 'irm https://github.com/ItsYaBoiEd/buddy/releases/latest/download/install.ps1 | iex'
$started = 'buddy is installed. Starting it now...'
try {
    [void][IO.Directory]::CreateDirectory($repo)
    $env:TEMP = Join-Path $run 'temp'
    $env:TMP = $env:TEMP
    [void][IO.Directory]::CreateDirectory($env:TEMP)
    $env:BUDDY_HOME = $root
    $env:BUDDY_RELEASE_BASE = $dist
    $env:BUDDY_TEST_SHORTCUT_DIR = Join-Path $run 'shortcuts'
    $env:BUDDY_TEST_BUDDY_SHA256 = $null
    $env:BUDDY_TEST_LAUNCH_FAIL = $null
    $env:PROCESSOR_ARCHITECTURE = 'AMD64'
    $env:PROCESSOR_ARCHITEW6432 = $null
    foreach ($name in 'release.ps1', 'install.template.ps1', 'install.template.sh', 'LICENSE', 'THIRD-PARTY-NOTICES.md') {
        Copy-Item -LiteralPath (Join-Path $project $name) -Destination $repo
    }
    Copy-Item -LiteralPath (Join-Path $fixtures 'app') -Destination $repo -Recurse
    Copy-Item -LiteralPath (Join-Path $project 'app/buddy.sh') -Destination (Join-Path $repo 'app')
    Copy-Item -LiteralPath (Join-Path $project 'app/secrets.ps1') -Destination (Join-Path $repo 'app')
    Copy-Item -LiteralPath (Join-Path $project 'app/logging.ps1') -Destination (Join-Path $repo 'app')
    $launcherText = Read-ShellScript (Join-Path $repo 'app/buddy.sh')
    foreach ($flag in '--setup', '--phone', '--autostart', '--uninstall', '--continue') {
        Assert ($launcherText.Contains($flag)) "Missing $flag in buddy.sh."
    }
    $stop = [regex]::Match($launcherText, '(?ms)^stop_buddy\(\) \{\n(.*?)^\}$').Groups[1].Value
    Assert ($stop.Contains('buddy was still open from an earlier connection. Closing that one so this one carries on.')) 'Missing Linux launch closing message in the shared stop function.'
    Assert ($stop.Contains("Couldn't close the earlier buddy. Restart the server if this keeps happening.")) 'Missing Linux launch failure message.'
    Assert ($stop.Contains('Closing buddy, which is still open in another session.')) 'Missing Linux uninstall closing message.'
    Assert ($stop.Contains("Couldn't close buddy. Restart the server, then run buddy --uninstall again.")) 'Missing Linux uninstall failure message.'
    $trapGuard = $launcherText.IndexOf("trap '' INT")
    $sttyOff = $launcherText.IndexOf('stty -isig')
    $cleanupAfter = $launcherText.IndexOf('retention after')
    $sttyOn = $launcherText.IndexOf('stty isig')
    Assert ($trapGuard -ge 0 -and $sttyOff -gt $trapGuard -and $cleanupAfter -gt $sttyOff -and $sttyOn -gt $cleanupAfter) 'Linux launch guards post-close cleanup from Ctrl+C and restores terminal signals.'
    Assert (!$launcherText.Contains('Close buddy first, then run buddy --uninstall again.')) 'Linux uninstall still asks the user to close buddy.'
    Assert ($launcherText -cmatch '(?ms)^    --uninstall\).*?^        stop_buddy uninstall\n        update_bashrc remove$') 'Linux uninstall must stop buddy before removal.'
    $setup = $launcherText.IndexOf('"$root/pwsh/pwsh" -NoProfile')
    $launchStop = $launcherText.IndexOf("`nstop_buddy launch`n")
    $sessionCheck = $launcherText.IndexOf('"$opencode" session list >')
    Assert ($setup -ge 0 -and $launchStop -gt $setup -and $sessionCheck -gt $launchStop) 'Linux launch must stop buddy after optional setup and before checking sessions.'
    Assert (!$launcherText.Contains('--standalone')) 'Linux launch must use the shared background service so the phone stays connected.'
    $selector = '-u "$(id -u)" -f "$process_pattern"'
    Assert ($stop.Contains('process_pattern="(^|[[:space:]])${pattern}([[:space:]]|$)"') -and
        $stop.Contains("if pgrep $selector")) 'Linux stop must check this user and runtime path.'
    Assert ($stop.Contains("pkill -TERM $selector") -and $stop.Contains("pkill -KILL $selector")) 'Linux stop must scope both signals to the same user and runtime path.'
    Assert ($stop.Contains('for ((waited=0; ; waited++)); do') -and $stop.Contains('sleep 1') -and
        $stop -cmatch '10\)\s+pkill -KILL ' -and $stop -cmatch '(?s)15\)\s+.*?echo "Couldn''t close buddy[^\n]+\n\s+return 1\b') 'Expected Linux stop to escalate after 10 seconds and give up after 15.'
    $profile = Join-Path $repo 'app\profile'
    [void][IO.Directory]::CreateDirectory($profile)
    [IO.File]::WriteAllText((Join-Path $profile 'config.txt'), 'fixture')
    [IO.File]::WriteAllText((Join-Path $repo 'private.txt'), 'outside the allow-list')

    $unpacked = Join-Path $run 'fake upstream'
    $nested = Join-Path $unpacked 'bin\windows'
    [void][IO.Directory]::CreateDirectory($nested)
    # A renamed local cmd.exe can also exercise the real running-process guard.
    $fakeExe = Join-Path $nested 'opencode.exe'
    Copy-Item -LiteralPath $env:ComSpec -Destination $fakeExe
    [void][IO.Directory]::CreateDirectory($mirror)
    [IO.Compression.ZipFile]::CreateFromDirectory($unpacked, (Join-Path $mirror $x64))
    Copy-Item -LiteralPath (Join-Path $mirror $x64) -Destination (Join-Path $mirror $arm)
    foreach ($name in $linuxAssets) {
        Copy-Item -LiteralPath (Join-Path $mirror $x64) -Destination (Join-Path $mirror $name)
    }
    $testHash = Digest (Join-Path $mirror $x64)
    $env:BUDDY_TEST_OPENCODE_SHA256 = $testHash
    $assets = @($bundle, $arm, $x64, 'install.ps1', 'install.sh') + $linuxAssets
    Build 0 'No release-denylist.txt: skipping the private-string check.'
    Assert-Names (Get-ChildItem -LiteralPath $dist -Name) ($assets + 'SHA256SUMS.txt')
    $privateList = Join-Path $project 'release-denylist.txt'
    if (Test-Path -LiteralPath $privateList) { Copy-Item -LiteralPath $privateList -Destination $repo }
    $env:BUDDY_TEST_OPENCODE_SHA256 = $null
    Build 1 "SHA256 mismatch for $x64."
    $env:BUDDY_TEST_OPENCODE_SHA256 = $testHash
    [IO.File]::AppendAllText((Join-Path $mirror $arm), 'changed')
    Build 1 "SHA256 mismatch for $arm."
    Copy-Item -LiteralPath (Join-Path $mirror $x64) -Destination (Join-Path $mirror $arm) -Force
    foreach ($name in $linuxAssets) {
        [IO.File]::AppendAllText((Join-Path $mirror $name), 'changed')
        Build 1 "SHA256 mismatch for $name."
        Copy-Item -LiteralPath (Join-Path $mirror $x64) -Destination (Join-Path $mirror $name) -Force
    }
    foreach ($invalid in "1'2", '1 2', '1/2') {
        Build 1 'The version cannot contain a single quote, space or slash.' $invalid
    }
    Test-UpstreamDownloads
    Build 0 $installLine
    # Repeat with optional README present and confirm exactly what is published.
    [IO.File]::WriteAllText((Join-Path $repo 'README.md'), 'public readme')
    Build 0 $installLine
    Assert-Names (Get-ChildItem -LiteralPath $dist -Name) ($assets + 'SHA256SUMS.txt')
    $sums = foreach ($name in $assets) { (Digest (Join-Path $dist $name)).ToLowerInvariant() + "  $name" }
    Assert-Names ([IO.File]::ReadAllLines((Join-Path $dist 'SHA256SUMS.txt'))) $sums
    foreach ($name in @($arm, $x64) + $linuxAssets) { Assert ((Digest (Join-Path $dist $name)) -eq $testHash) "Bad mirror $name." }
    $zip = [IO.Compression.ZipFile]::OpenRead((Join-Path $dist $bundle))
    try {
        $entries = $zip.Entries | Where-Object Name | ForEach-Object { $_.FullName }
        Assert-Names $entries @('app/buddy.cmd', 'app/buddy.sh', 'app/secrets.ps1', 'app/logging.ps1', 'app/profile/config.txt', 'app/LICENSE', 'app/THIRD-PARTY-NOTICES.md',
            'app/version.txt', 'LICENSE', 'THIRD-PARTY-NOTICES.md', 'README.md')
        $reader = [IO.StreamReader]::new($zip.GetEntry('app/version.txt').Open())
        try { $packedVersion = $reader.ReadToEnd().Trim() } finally { $reader.Dispose() }
        Assert ($packedVersion -ceq '1.0.0') 'Release writes the requested version into app/version.txt.'
    } finally { $zip.Dispose() }
    $linuxInstaller = Read-ShellScript (Join-Path $dist 'install.sh')
    $expectedInstaller = (Read-ShellScript (Join-Path $repo 'install.template.sh')).Replace(
        '__BUDDY_ZIP_SHA256__', (Digest (Join-Path $dist $bundle)).ToLowerInvariant()).Replace('__BUDDY_VERSION__', '1.0.0')
    Assert ($linuxInstaller -ceq $expectedInstaller -and $linuxInstaller.Contains("version='1.0.0'") -and
        $linuxInstaller.Contains((Digest (Join-Path $dist $bundle)).ToLowerInvariant())) 'Linux installer substitution failed.'
    $steps = ($linuxInstaller -split "`n").Trim()
    $fetches = $steps -clike 'fetch_checked *'
    $download = [array]::IndexOf($steps, "echo 'Downloading buddy (about 210 MB). This can take a minute or two.'")
    $unpack = [array]::IndexOf($steps, "echo 'Unpacking buddy.'")
    $firstTar = [array]::IndexOf($steps, ($steps -clike 'tar -xzf *')[0])
    Assert ($download -ge 0 -and $download -lt [array]::IndexOf($steps, $fetches[0])) 'Expected the download message before the first fetch.'
    Assert ($unpack -gt [array]::IndexOf($steps, $fetches[-1]) -and $unpack -lt $firstTar) 'Expected the unpack message after downloads and before extraction.'
    Assert ($linuxInstaller.Contains('-Command "\$ProgressPreference = ''SilentlyContinue''; Expand-Archive ')) 'Expected progress suppression inside the Expand-Archive command.'
    $scriptText = [IO.File]::ReadAllText((Join-Path $dist 'install.ps1'))
    Assert ($scriptText -notmatch '__BUDDY_(VERSION|ZIP_SHA256)__' -and
        $scriptText.Contains((Digest (Join-Path $dist $bundle)).ToLowerInvariant())) 'Installer substitution failed.'
    $denylist = Join-Path $repo 'release-denylist.txt'
    [IO.File]::WriteAllText($denylist, "# fixture comment secret-word fixture comment" + [Environment]::NewLine + [Environment]::NewLine + 'SeCrEt-WoRd')
    [IO.File]::WriteAllText((Join-Path $profile 'config.txt'), 'with secret-word here')
    Build 1 "Release refused: app/profile/config.txt contains 'SeCrEt-WoRd'."
    # Windows files can contain UTF-16 text without a byte-order mark.
    [IO.File]::WriteAllBytes((Join-Path $profile 'config.txt'), [Text.Encoding]::Unicode.GetBytes('with SECRET-WORD here'))
    Build 1 "Release refused: app/profile/config.txt contains 'SeCrEt-WoRd'."
    Assert-Names ([IO.File]::ReadAllLines((Join-Path $dist 'SHA256SUMS.txt'))) $sums
    Write-Output 'PASS release allow-list, optional README, mirrors, checksum failures, installer, sums, install line and denylist'

    $env:BUDDY_TEST_BUDDY_SHA256 = '0' * 64
    Install 1 "Download check failed for $bundle. Nothing was installed."
    Assert (![IO.Directory]::Exists($root)) 'Failed verification created the install root.'
    $env:BUDDY_TEST_BUDDY_SHA256 = $null
    $env:BUDDY_TEST_OPENCODE_SHA256 = $null
    Install 1 "Download check failed for $x64. Nothing was installed."
    Assert (![IO.Directory]::Exists($root)) 'The runtime check created the install root.'
    $env:BUDDY_TEST_OPENCODE_SHA256 = $testHash
    # Resolve rehearsal paths from the PowerShell location, even after Set-Location.
    Push-Location -LiteralPath (Join-Path $repo 'app')
    try {
        $env:BUDDY_HOME = '..\buddy home'
        $env:BUDDY_RELEASE_BASE = 'dist'
        Run-Child @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command',
            'Set-Location ..; & .\dist\install.ps1; exit $LASTEXITCODE') 0 $started
    } finally {
        Pop-Location
        $env:BUDDY_HOME = $root
        $env:BUDDY_RELEASE_BASE = $dist
    }
    Assert ((Digest (Join-Path $root 'runtime\opencode.exe')) -eq (Digest $fakeExe)) 'Wrong installed executable.'
    Assert ((Digest (Join-Path $root 'app\buddy.cmd')) -eq (Digest (Join-Path $fixtures 'app\buddy.cmd'))) 'Wrong installed launcher.'
    Assert ([IO.File]::ReadAllText((Join-Path $root 'app\profile\config.txt')) -ceq 'fixture') 'Missing recursive app payload.'
    foreach ($name in 'LICENSE', 'THIRD-PARTY-NOTICES.md') {
        Assert ((Digest (Join-Path $root "app\$name")) -eq (Digest (Join-Path $project $name))) "Wrong installed $name."
    }
    $notice = [IO.File]::ReadAllLines((Join-Path $root 'app\THIRD-PARTY-NOTICES.md'))
    Assert ($notice -ccontains 'Copyright (c) 2025 opencode') 'Missing the opencode copyright line.'
    Assert ([IO.File]::ReadAllText($marker).Trim() -ceq 'launched') 'Launcher did not write the marker.'
    Assert-LaunchCleanup
    Check-Links
    Write-Output 'PASS fresh install under a path with spaces, nested executable, both shortcuts and same-window launcher'

    foreach ($name in 'home', 'work') {
        $folder = Join-Path $root "$name\nested"
        [void][IO.Directory]::CreateDirectory($folder)
        [IO.File]::WriteAllBytes((Join-Path $folder 'keep.bin'), [byte[]](0, 1, 13, 10, 128, 255))
    }
    $homeBefore = Tree-Digests (Join-Path $root 'home')
    $workBefore = Tree-Digests (Join-Path $root 'work')
    foreach ($name in 'app', 'runtime') {
        [IO.File]::WriteAllText((Join-Path $root "$name\previous-only.txt"), 'from the prior install')
    }
    $before = Tree-Digests $root
    $linksBefore = Tree-Digests $env:BUDDY_TEST_SHORTCUT_DIR
    $env:PROCESSOR_ARCHITEW6432 = 'ARM64'
    [IO.File]::AppendAllText((Join-Path $dist $arm), 'tamper')
    Install 1 "Download check failed for $arm. Nothing was installed."
    Assert ((Tree-Digests $root) -ceq $before) 'Tampered runtime changed the previous installation.'
    Copy-Item -LiteralPath (Join-Path $mirror $arm) -Destination $dist -Force
    $zipBytes = [IO.File]::ReadAllBytes((Join-Path $dist $bundle))
    [IO.File]::AppendAllText((Join-Path $dist $bundle), 'tamper')
    Install 1 "Download check failed for $bundle. Nothing was installed."
    Assert ((Tree-Digests $root) -ceq $before) 'Tampered buddy archive changed the previous installation.'
    [IO.File]::WriteAllBytes((Join-Path $dist $bundle), $zipBytes)
    Assert ((Tree-Digests $env:BUDDY_TEST_SHORTCUT_DIR) -ceq $linksBefore) 'Tampering changed shortcuts.'

    $process = [Diagnostics.Process]::new()
    $process.StartInfo.FileName = Join-Path $root 'runtime\opencode.exe'
    $process.StartInfo.Arguments = '/d /q /k'
    $process.StartInfo.UseShellExecute = $false
    $process.StartInfo.CreateNoWindow = $true
    $process.StartInfo.RedirectStandardInput = $true
    $process.StartInfo.RedirectStandardOutput = $true
    try {
        Assert ($process.Start()) 'Fixture process did not start.'
        Install 1 'Close buddy first, then run the install line again.'
        Assert ((Tree-Digests $root) -ceq $before) 'Running-process check changed the install.'
    } finally {
        if ($process.Id -and !$process.HasExited) { $process.Kill(); $process.WaitForExit() }
        $process.Dispose()
    }
    # Lock a runtime file so the app has already moved when the runtime swap fails.
    $held = [IO.File]::Open((Join-Path $root 'runtime\opencode.exe'), 'Open', 'Read', 'Read')
    try { Install 1 'Could not replace the buddy program files.' } finally { $held.Dispose() }
    Assert ((Tree-Digests $root) -ceq $before) 'Failed swap did not restore the previous installation.'
    $held = [IO.File]::Open((Join-Path $env:BUDDY_TEST_SHORTCUT_DIR 'Programs\buddy.lnk'), 'Open', 'Read', 'None')
    try { Install 1 'Could not create the buddy shortcuts.' } finally { $held.Dispose() }
    Assert ((Tree-Digests $root) -ceq $before) 'Shortcut failure did not restore the previous installation.'
    Assert ((Tree-Digests $env:BUDDY_TEST_SHORTCUT_DIR) -ceq $linksBefore) 'Shortcut rollback changed a link.'
    Write-Output 'PASS both tamper cases, running-process refusal, mid-swap rollback and shortcut rollback'

    # Serve three local requests so the pasted command and URL override run together.
    $tcp = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $tcp.Start()
    $base = "http://127.0.0.1:$($tcp.LocalEndpoint.Port)"
    $server = [PowerShell]::Create()
    [void]$server.AddScript({
        param($listener, $dir, $bundleName, $runtimeName)
        foreach ($name in 'install.ps1', $bundleName, $runtimeName) {
            $client = $listener.AcceptTcpClient()
            try {
                $stream = $client.GetStream()
                $reader = [IO.StreamReader]::new($stream)
                $request = $reader.ReadLine()
                while ($reader.ReadLine()) {}
                if ($request -notlike "GET /$name HTTP/*") {
                    $errorHeader = [Text.Encoding]::ASCII.GetBytes("HTTP/1.1 404 Not Found" + [Environment]::NewLine * 2)
                    $stream.Write($errorHeader, 0, $errorHeader.Length)
                    throw "Unexpected request $request."
                }
                $bytes = [IO.File]::ReadAllBytes((Join-Path $dir $name))
                $type = if ($name -eq 'install.ps1') { 'text/plain' } else { 'application/zip' }
                $header = @('HTTP/1.1 200 OK', "Content-Type: $type", "Content-Length: $($bytes.Length)", 'Connection: close', '', '') -join [Environment]::NewLine
                $head = [Text.Encoding]::ASCII.GetBytes($header)
                $stream.Write($head, 0, $head.Length)
                $stream.Write($bytes, 0, $bytes.Length)
            } finally { $client.Close() }
        }
    }).AddArgument($tcp).AddArgument($dist).AddArgument($bundle).AddArgument($arm)
    $job = $server.BeginInvoke()
    try {
        $env:PROCESSOR_ARCHITECTURE = 'ARM64'
        $env:PROCESSOR_ARCHITEW6432 = $null
        $env:BUDDY_RELEASE_BASE = $base
        Run-Child @('-NoProfile', '-NonInteractive', '-Command', "irm $base/install.ps1 | iex") 0 $started
        Assert ($job.AsyncWaitHandle.WaitOne(5000)) 'The pasted installer did not fetch both archives.'
        [void]$server.EndInvoke($job)
    } finally {
        $tcp.Stop()
        $server.Dispose()
    }
    Assert (([IO.File]::ReadAllLines($marker)).Count -eq 2) 'Reinstall did not run the launcher exactly once.'
    Assert-LaunchCleanup
    Assert ((Tree-Digests (Join-Path $root 'home')) -ceq $homeBefore) 'Reinstall changed home.'
    Assert ((Tree-Digests (Join-Path $root 'work')) -ceq $workBefore) 'Reinstall changed work.'
    foreach ($name in 'app', 'runtime') {
        Assert (![IO.File]::Exists((Join-Path $root "$name\previous-only.txt"))) "Reinstall did not replace $name."
    }
    Check-Links
    Write-Output 'PASS pasted irm | iex over loopback, ARM64 selection, repeat launch, both shortcuts and byte-identical home/work'

    $launcher = Join-Path $root 'app\buddy.cmd'
    $runtimeExe = Join-Path $root 'runtime\opencode.exe'
    [IO.File]::WriteAllText($launcher, '@exit /b 0')
    [IO.File]::WriteAllText($runtimeExe, 'previous runtime')
    $env:BUDDY_TEST_SHORTCUT_DIR = Join-Path $run 'new shortcuts'
    $env:BUDDY_RELEASE_BASE = $dist
    $env:BUDDY_TEST_LAUNCH_FAIL = '1'
    Install 0 'buddy is installed. Start it any time from the buddy icon on your desktop.'
    Assert (([IO.File]::ReadAllLines($marker)).Count -eq 3) 'Expected the new launcher to run once.'
    Assert ((Digest $launcher) -eq (Digest (Join-Path $fixtures 'app\buddy.cmd'))) 'The new launcher was rolled back.'
    Assert ((Digest $runtimeExe) -eq (Digest $fakeExe)) 'The new runtime was rolled back.'
    Check-Links
    Assert (!(Test-Path -LiteralPath (Join-Path $root 'staging'))) 'The staging backup was left behind.'
    Write-Output 'PASS launcher exit 1 keeps the upgrade and both shortcuts, removes staging and reports success'

    # NEW-1: an update with Phone buddy on restarts the service with keys, isolation flags and no inherited OpenCode env.
    $phone = Join-Path $run 'phone service'
    [void][IO.Directory]::CreateDirectory($phone)
    $dumpSource = Join-Path $phone 'dump.cs'
    $dumpExe = Join-Path $phone 'opencode.exe'
    @'
using System;
using System.IO;
using System.Text;
class P {
    static int Main(string[] a) {
        string pidFile = Environment.GetEnvironmentVariable("DUMP_PATH") + ".pid";
        // The real service keeps running after "service start" and keeps every handle it was given.
        if (a.Length > 0 && a[0] == "serve") { System.Threading.Thread.Sleep(60000); return 0; }
        var sb = new StringBuilder();
        sb.AppendLine("ARGS=" + string.Join(" ", a));
        foreach (System.Collections.DictionaryEntry e in Environment.GetEnvironmentVariables()) {
            string k = (string)e.Key;
            if (k.StartsWith("BUDDY") || k.StartsWith("OPENCODE") || k.StartsWith("XDG_") || k == "TEMP" || k == "TMP") sb.AppendLine(k + "=" + e.Value);
        }
        string config = Path.Combine(Environment.GetEnvironmentVariable("XDG_CONFIG_HOME") ?? "", "opencode", "opencode.json");
        sb.AppendLine("NEW_RULES=" + (File.Exists(config) && File.ReadAllText(config).Contains("glob")));
        File.AppendAllText(Environment.GetEnvironmentVariable("DUMP_PATH"), sb.ToString() + "\n---\n");
        if (Environment.GetEnvironmentVariable("BUDDY_TEST_SERVICE_FAIL") == "1" && a.Length > 1 && a[0] == "service" && a[1] == "start") return 1;
        if (a.Length > 1 && a[0] == "service" && a[1] == "start") {
            var info = new System.Diagnostics.ProcessStartInfo(System.Reflection.Assembly.GetExecutingAssembly().Location, "serve --service");
            info.UseShellExecute = false;
            File.WriteAllText(pidFile, System.Diagnostics.Process.Start(info).Id.ToString());
        }
        if (a.Length > 1 && a[0] == "service" && a[1] == "stop" && File.Exists(pidFile)) {
            try { System.Diagnostics.Process.GetProcessById(int.Parse(File.ReadAllText(pidFile))).Kill(); } catch (ArgumentException) { }
            File.Delete(pidFile);
        }
        return 0;
    }
}
'@ | Set-Content -LiteralPath $dumpSource -Encoding UTF8
    & $hostExe -NoProfile -NonInteractive -Command {
        param($Source, $Output)
        $ErrorActionPreference = 'Stop'
        $ProgressPreference = 'SilentlyContinue'
        Add-Type -TypeDefinition ([IO.File]::ReadAllText($Source)) -OutputType ConsoleApplication -OutputAssembly $Output
    } -Args $dumpSource,$dumpExe
    Assert ($LASTEXITCODE -eq 0) 'compile phone service env dumper'
    $dumpZip = Join-Path $phone $x64
    $zip = [IO.Compression.ZipFile]::Open($dumpZip, 'Create')
    try { [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $dumpExe, 'opencode.exe') } finally { $zip.Dispose() }
    $dumpHash = Digest $dumpZip
    $phoneDist = Join-Path $phone 'dist'
    Copy-Item -LiteralPath $dist -Destination $phoneDist -Recurse
    Copy-Item -LiteralPath $dumpZip -Destination (Join-Path $phoneDist $x64) -Force
    $phoneRoot = Join-Path $phone 'root with spaces'
    $phoneConfig = Join-Path $phoneRoot 'home\config\opencode'
    [void][IO.Directory]::CreateDirectory($phoneConfig)
    [IO.File]::WriteAllText((Join-Path $phoneRoot 'home\phone.json'), '{"on":true}')
    # An Ask first setup as an earlier release wrote it, updated by a payload with buddy's real scripts.
    $oldRules = @((ConvertFrom-Json -InputObject ([IO.File]::ReadAllText((Join-Path $project 'app\profile\levels\ask.json')))) | Where-Object { $_.action -notin 'glob', 'grep' })
    [IO.File]::WriteAllText((Join-Path $phoneConfig 'opencode.json'), (ConvertTo-Json @{ model = 'buddy/chat'; permissions = $oldRules } -Depth 5))
    [IO.File]::WriteAllText((Join-Path $phoneRoot 'home\buddy-settings.json'), '{"level":"ask","tools":true}')
    $phonePayload = @(Get-ChildItem -LiteralPath $phoneDist -Filter 'buddy-*.zip')[0].FullName
    $zip = [IO.Compression.ZipFile]::Open($phonePayload, 'Update')
    try {
        foreach ($file in @(Get-ChildItem -LiteralPath (Join-Path $project 'app') -Filter *.ps1) + @(Get-ChildItem -LiteralPath (Join-Path $project 'app\profile') -File -Recurse)) {
            $entry = 'app/' + $file.FullName.Substring((Join-Path $project 'app').Length + 1).Replace('\', '/')
            $known = $zip.GetEntry($entry)
            if ($known) { $known.Delete() }
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $file.FullName, $entry)
        }
    } finally { $zip.Dispose() }
    . (Join-Path $project 'app\secrets.ps1')
    $phoneEnv = @{}
    foreach ($name in 'BUDDY_HOME', 'BUDDY_RELEASE_BASE', 'BUDDY_TEST_SHORTCUT_DIR', 'BUDDY_TEST_OPENCODE_SHA256',
        'BUDDY_TEST_BUDDY_SHA256', 'BUDDY_TEST_LAUNCH_FAIL', 'DUMP_PATH', 'BUDDY_TEST_SERVICE_FAIL',
        'BUDDY_API_KEY', 'BUDDY_KEENABLE_KEY', 'OPENCODE_PASSWORD', 'OPENCODE_SERVER_TEST',
        'PROCESSOR_ARCHITECTURE', 'PROCESSOR_ARCHITEW6432') {
        $phoneEnv[$name] = [Environment]::GetEnvironmentVariable($name)
    }
    try {
        Set-BuddyCredential $phoneConfig 'provider' 'phone-fixture-key'
        Set-BuddyCredential $phoneConfig 'keenable' 'keen_phone_fixture'
        $env:BUDDY_HOME = $phoneRoot
        $env:BUDDY_RELEASE_BASE = $phoneDist
        $env:BUDDY_TEST_SHORTCUT_DIR = Join-Path $phone 'shortcuts'
        $env:BUDDY_TEST_OPENCODE_SHA256 = $dumpHash
        $env:BUDDY_TEST_BUDDY_SHA256 = Digest $phonePayload
        $env:BUDDY_TEST_LAUNCH_FAIL = $null
        $env:DUMP_PATH = Join-Path $phone 'env-dump.txt'
        $env:BUDDY_TEST_SERVICE_FAIL = $null
        $env:BUDDY_API_KEY = $null
        $env:BUDDY_KEENABLE_KEY = $null
        $env:OPENCODE_PASSWORD = 'leaked'
        $env:OPENCODE_SERVER_TEST = 'leaked'
        $env:PROCESSOR_ARCHITECTURE = 'AMD64'
        $env:PROCESSOR_ARCHITEW6432 = $null
        # Pasted into a window with Windows' default policy, which refuses script files.
        $pasted = "Invoke-Expression ([IO.File]::ReadAllText('$((Join-Path $phoneDist 'install.ps1').Replace("'", "''"))'))"
        Run-Child @('-NoProfile', '-ExecutionPolicy', 'Restricted', '-Command', $pasted) 0 $started
        $log = Join-Path $phoneRoot 'home\logs\buddy.log'
        Assert (-not $childOutput.Contains('Could not restart Phone buddy')) "phone restarts under the default script policy: service command reached $([IO.File]::Exists($env:DUMP_PATH)), [$childOutput] $(if ([IO.File]::Exists($log)) { [IO.File]::ReadAllText($log) })"
        $servicePid = [int][IO.File]::ReadAllText("$env:DUMP_PATH.pid")
        Assert ($null -ne (Get-Process -Id $servicePid -ErrorAction SilentlyContinue)) 'the update finishes while the restarted phone service keeps running'
        Write-Output 'PASS update finishes while the restarted phone service keeps running'
        $dump = [IO.File]::ReadAllText($env:DUMP_PATH)
        Assert ($dump.Contains('NEW_RULES=True') -and -not $dump.Contains('NEW_RULES=False')) 'the phone service starts with the new rules'
        Assert ($dump.Contains('ARGS=service start')) 'update with Phone buddy on restarts the service'
        Assert ($dump.Contains('BUDDY_API_KEY=phone-fixture-key')) 'restarted phone service gets the stored provider key'
        Assert ($dump.Contains('BUDDY_KEENABLE_KEY=keen_phone_fixture')) 'restarted phone service gets the stored search key'
        Assert ($dump.Contains('OPENCODE_CONFIG_PROJECT_DISABLE=1') -and $dump.Contains('OPENCODE_DISABLE_CLAUDE_CODE=1') -and
            $dump.Contains('OPENCODE_DISABLE_AUTOUPDATE=1') -and $dump.Contains('OPENCODE_DISABLE_FREE_MODELS=1')) 'restarted phone service gets the isolation flags'
        Assert (-not $dump.Contains('OPENCODE_PASSWORD=leaked') -and -not $dump.Contains('OPENCODE_SERVER_TEST=leaked')) 'restarted phone service does not inherit caller OpenCode env'
        Assert ($dump.Contains('XDG_CONFIG_HOME=' + (Join-Path $phoneRoot 'home\config'))) 'restarted phone service uses the buddy config folder'
        $env:BUDDY_TEST_SERVICE_FAIL = '1'
        Install 0 'Could not restart Phone buddy automatically; open Phone buddy on your desktop if you need a new link.'
        Write-Output 'PASS update restarts Phone buddy under the default script policy with the new rules, keys, isolation flags, clean env and reports a failed service start'
    } finally {
        if ([IO.File]::Exists("$env:DUMP_PATH.pid")) {
            Stop-Process -Id ([int][IO.File]::ReadAllText("$env:DUMP_PATH.pid")) -Force -ErrorAction SilentlyContinue
        }
        Remove-BuddyCredentials $phoneRoot
        foreach ($name in $phoneEnv.Keys) { [Environment]::SetEnvironmentVariable($name, $phoneEnv[$name], 'Process') }
    }
    Write-Output "PASS PowerShell $($PSVersionTable.PSVersion)"
} finally {
    foreach ($key in $variables) { [Environment]::SetEnvironmentVariable($key, $saved[$key]) }
    if ([IO.Directory]::Exists($run)) { Remove-Item -LiteralPath $run -Recurse -Force }
}
