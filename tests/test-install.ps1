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
$bundle = 'buddy-1.0.0.zip'
$marker = Join-Path $root 'launch-marker.txt'
$variables = @('TEMP', 'TMP', 'BUDDY_HOME', 'BUDDY_RELEASE_BASE', 'BUDDY_TEST_SHORTCUT_DIR',
    'BUDDY_TEST_BUDDY_SHA256', 'BUDDY_TEST_OPENCODE_SHA256', 'BUDDY_TEST_LAUNCH_FAIL',
    'PROCESSOR_ARCHITECTURE', 'PROCESSOR_ARCHITEW6432')
$saved = @{}
foreach ($key in $variables) { $saved[$key] = [Environment]::GetEnvironmentVariable($key) }

function Assert($condition, $message) {
    if (!$condition) { throw $message }
}
function Digest($path) { (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash }
function Assert-Names($actual, $expected) {
    $a = ($actual | Sort-Object) -join '|'
    $e = ($expected | Sort-Object) -join '|'
    Assert ($a -ceq $e) "Expected [$e], got [$a]."
}
function Run-Child([string[]] $arguments, [int] $code, [string] $line) {
    # Windows PowerShell wraps redirected native stderr in ErrorRecord.
    $ErrorActionPreference = 'Continue'
    $output = @(& $hostExe @arguments 2>&1 | ForEach-Object { "$_".Replace('\', '/') })
    Assert ($LASTEXITCODE -eq $code -and $output -ccontains $line) (
        "Expected exit $code and '$line', got exit $LASTEXITCODE and [$($output -join ' | ')].")
}
function Build([int] $code, [string] $line) {
    Run-Child @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $repo 'release.ps1'),
        '-Version', '1.0.0', '-OpencodeDir', $mirror) $code $line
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
        $file = Join-Path $env:BUDDY_TEST_SHORTCUT_DIR "$place\buddy.lnk"
        Assert ([IO.File]::Exists($file)) "Missing shortcut $file."
        $link = $shell.CreateShortcut($file)
        Assert ($link.TargetPath -eq (Join-Path $root 'app\buddy.cmd')) "Bad $place target."
        Assert ($link.WorkingDirectory -eq (Join-Path $root 'app')) "Bad $place working directory."
        Assert (($link.IconLocation -replace ',\s*0$', ',0') -eq ((Join-Path $root 'runtime\opencode.exe') + ',0')) "Bad $place icon."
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
    foreach ($name in 'release.ps1', 'install.template.ps1', 'LICENSE', 'THIRD-PARTY-NOTICES.md') {
        Copy-Item -LiteralPath (Join-Path $project $name) -Destination $repo
    }
    Copy-Item -LiteralPath (Join-Path $fixtures 'app') -Destination $repo -Recurse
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
    $testHash = Digest (Join-Path $mirror $x64)
    $env:BUDDY_TEST_OPENCODE_SHA256 = $testHash
    $assets = @($bundle, $arm, $x64, 'install.ps1')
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
    Build 0 $installLine
    # Repeat with optional README present and confirm exactly what is published.
    [IO.File]::WriteAllText((Join-Path $repo 'README.md'), 'public readme')
    Build 0 $installLine
    Assert-Names (Get-ChildItem -LiteralPath $dist -Name) ($assets + 'SHA256SUMS.txt')
    $sums = foreach ($name in $assets) { (Digest (Join-Path $dist $name)).ToLowerInvariant() + "  $name" }
    Assert-Names ([IO.File]::ReadAllLines((Join-Path $dist 'SHA256SUMS.txt'))) $sums
    foreach ($name in $arm, $x64) { Assert ((Digest (Join-Path $dist $name)) -eq $testHash) "Bad mirror $name." }
    $zip = [IO.Compression.ZipFile]::OpenRead((Join-Path $dist $bundle))
    try {
        $entries = $zip.Entries | Where-Object Name | ForEach-Object { $_.FullName.Replace('\', '/') }
        Assert-Names $entries @('app/buddy.cmd', 'app/profile/config.txt', 'app/LICENSE', 'app/THIRD-PARTY-NOTICES.md',
            'LICENSE', 'THIRD-PARTY-NOTICES.md', 'README.md')
    } finally { $zip.Dispose() }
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
    Write-Output "PASS PowerShell $($PSVersionTable.PSVersion)"
} finally {
    foreach ($key in $variables) { [Environment]::SetEnvironmentVariable($key, $saved[$key]) }
    if ([IO.Directory]::Exists($run)) { Remove-Item -LiteralPath $run -Recurse -Force }
}
