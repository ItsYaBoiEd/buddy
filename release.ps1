[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string] $Version,
    [string] $OpencodeDir,
    [switch] $SkipTests
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$upstream = 'https://github.com/anomalyco/opencode/releases/download/v2.4.5'
$powershellUpstream = 'https://github.com/PowerShell/PowerShell/releases/download/v7.7.0'
$assets = [ordered]@{
    'opencode-windows-x64-baseline.zip' = 'ed2ae9dc00d7f268bc96f456eb4d61297a0001a12d3eeaf87dd115bffc9bb0a8'
    'opencode-windows-arm64.zip'        = '17c6f93af9dd402948c441166b5232798a647de3790594bb918ce1ee889de04f'
    'opencode-linux-x64-baseline.tar.gz' = '51a439e5522d4dd05c2ac8e97cf3cfddeffdc3d4116f644acb901741d940fdff'
    'opencode-linux-arm64.tar.gz'        = 'd9728b00903624972871c9c19d5c66a1851f8499d532c93666acf5a465454a5e'
    'opencode-darwin-arm64.zip'          = '97077ee772f5ec5f6a5ab9c8365b1022c3fe83368f4aec83d38eb544dfb3400e'
    'opencode-darwin-x64-baseline.zip'   = 'c57a442a1ccc2a3e0a5c841710bbf056c2a1ded2478736a275b557cc71e29a9b'
    'powershell-7.7.0-linux-x64.tar.gz'  = 'c89d9c682d2c403dfe726f3df948e359675235a5bd6fab535776de69729ca0cb'
    'powershell-7.7.0-linux-arm64.tar.gz' = 'e59c89776eaa59790d44b3edd14277435225ab08b6e7603763101b89de83d935'
    'powershell-7.7.0-osx-arm64.tar.gz'  = '76449f078f30193fce9cdf6610b77fda14f4224cafcbdf230245ec0dab9ef10d'
    'powershell-7.7.0-osx-x64.tar.gz'    = '61906bf8f407ef5cc263874c904c551d69fbb61d42dbd8f848a461ec47bf68b5'
}

function Test-ArchiveContents($zipPath, $denylist) {
    # Honor a BOM when present. Windows text without one may use any of these encodings.
    $encodings = @([Text.Encoding]::UTF8, [Text.Encoding]::Unicode, [Text.Encoding]::BigEndianUnicode,
        [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.ANSICodePage))
    $archive = [IO.Compression.ZipFile]::OpenRead($zipPath)
    try {
        foreach ($entry in $archive.Entries) {
            if (!$entry.Name) { continue }
            foreach ($encoding in $encodings) {
                $reader = [IO.StreamReader]::new($entry.Open(), $encoding, $true)
                try { $contents = $reader.ReadToEnd() } finally { $reader.Dispose() }
                foreach ($term in $denylist) {
                    if ($contents.IndexOf($term, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                        throw "Release refused: $($entry.FullName) contains '$term'."
                    }
                }
            }
        }
    } finally { $archive.Dispose() }
}

$build = $null
try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    if ($Version -match "[' /]") {
        throw 'The version cannot contain a single quote, space or slash.'
    }
    if ($Version.IndexOfAny([IO.Path]::GetInvalidFileNameChars()) -ge 0) {
        throw 'The version must be usable in a Windows file name.'
    }
    if (-not $SkipTests) {
        # Release gate: run the same public checks as CI before building any release artifacts.
        foreach ($step in @(
            @{ Name = 'code checks'; Path = (Join-Path $PSScriptRoot 'tools\check-code.ps1') },
            @{ Name = 'app tests'; Path = (Join-Path $PSScriptRoot 'tests\test-app.ps1') },
            @{ Name = 'install tests'; Path = (Join-Path $PSScriptRoot 'tests\test-install.ps1') }
        )) {
            if (-not [IO.File]::Exists($step.Path)) { continue }
            Write-Host "Release preflight: $($step.Name)..."
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $step.Path
            if ($LASTEXITCODE -ne 0) { throw "Release preflight failed: $($step.Name)." }
        }
        $exportTests = Join-Path $PSScriptRoot 'tools\test_public_export.py'
        if ([IO.File]::Exists($exportTests)) {
            Write-Host 'Release preflight: public export tests...'
            & python -m unittest discover -s (Join-Path $PSScriptRoot 'tools') -p test_public_export.py
            if ($LASTEXITCODE -ne 0) { throw 'Release preflight failed: public export tests.' }
        }
    }
    $scratch = Join-Path $PSScriptRoot '.scratch'
    $build = Join-Path $scratch ('release-' + [guid]::NewGuid().ToString('N'))
    $payload = Join-Path $build 'payload'
    $output = Join-Path $build 'output'
    [void][IO.Directory]::CreateDirectory($payload)
    [void][IO.Directory]::CreateDirectory($output)

    foreach ($name in 'app\buddy.cmd', 'app\buddy.sh', 'LICENSE', 'THIRD-PARTY-NOTICES.md') {
        if (!(Test-Path -LiteralPath (Join-Path $PSScriptRoot $name) -PathType Leaf)) {
            throw "Release requires $name."
        }
    }
    foreach ($name in 'app', 'LICENSE', 'THIRD-PARTY-NOTICES.md', 'README.md') {
        $source = Join-Path $PSScriptRoot $name
        if ($name -eq 'README.md' -and ![IO.File]::Exists($source)) { continue }
        Copy-Item -LiteralPath $source -Destination $payload -Recurse -Force
    }
    foreach ($name in 'LICENSE', 'THIRD-PARTY-NOTICES.md') {
        Copy-Item -LiteralPath (Join-Path $payload $name) -Destination (Join-Path $payload 'app') -Force
    }
    [IO.File]::WriteAllText((Join-Path $payload 'app\version.txt'), $Version + "`n", [Text.UTF8Encoding]::new($false))
    $buddyName = "buddy-$Version.zip"
    $buddyZip = Join-Path $output $buddyName
    # CreateFromDirectory can cache Windows-only separators for the entire PowerShell session.
    $zip = [IO.Compression.ZipFile]::Open($buddyZip, 'Create')
    try {
        foreach ($item in Get-ChildItem -LiteralPath $payload -Recurse -Force) {
            $entry = $item.FullName.Substring($payload.Length + 1).Replace('\', '/')
            if ($item.PSIsContainer) {
                [void]$zip.CreateEntry("$entry/")
            } else {
                [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $item.FullName, $entry)
            }
        }
    } finally { $zip.Dispose() }
    $denylistPath = Join-Path $PSScriptRoot 'release-denylist.txt'
    if (Test-Path -LiteralPath $denylistPath) {
        $denylist = @([IO.File]::ReadAllLines($denylistPath) |
            Where-Object { !$_.StartsWith('#') -and ![string]::IsNullOrWhiteSpace($_) })
        if ($denylist.Count) { Test-ArchiveContents $buddyZip $denylist }
    } else {
        Write-Host 'No release-denylist.txt: skipping the private-string check.'
    }
    $buddyHash = (Get-FileHash -LiteralPath $buddyZip -Algorithm SHA256).Hash.ToLowerInvariant()

    foreach ($name in $assets.Keys) {
        $file = Join-Path $output $name
        if ($OpencodeDir) {
            Copy-Item -LiteralPath (Join-Path $OpencodeDir $name) -Destination $file
        } else {
            $sourceBase = if ($name.StartsWith('powershell-')) { $powershellUpstream } else { $upstream }
            Invoke-WebRequest -UseBasicParsing -Uri "$sourceBase/$name" -OutFile $file
        }
        $expected = $assets[$name]
        if ($env:BUDDY_TEST_OPENCODE_SHA256) { $expected = $env:BUDDY_TEST_OPENCODE_SHA256 }
        if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $expected) {
            throw "SHA256 mismatch for $name."
        }
    }

    if (-not $SkipTests -and -not $env:BUDDY_TEST_OPENCODE_SHA256) {
        # Run against the verified pinned runtime so an opencode update is checked for redirect re-evaluation.
        $redirectTest = Join-Path $PSScriptRoot 'tests\fixtures\guard-redirect-test.py'
        if ([IO.File]::Exists($redirectTest)) {
            $redirectExe = if ($env:BUDDY_TEST_OPENCODE) { $env:BUDDY_TEST_OPENCODE } else { $null }
            if (-not $redirectExe -and $env:OS -eq 'Windows_NT') {
                $runtimeZip = Join-Path $output 'opencode-windows-x64-baseline.zip'
                $redirectDir = Join-Path $build 'redirect-test'
                [void][IO.Directory]::CreateDirectory($redirectDir)
                $redirectExe = Join-Path $redirectDir 'opencode.exe'
                $archive = [IO.Compression.ZipFile]::OpenRead($runtimeZip)
                try {
                    $entry = @($archive.Entries | Where-Object { $_.Name -eq 'opencode.exe' })[0]
                    if (!$entry) { throw 'opencode.exe is missing from the Windows runtime archive.' }
                    [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $redirectExe, $true)
                } finally { $archive.Dispose() }
            }
            if ($redirectExe -and [IO.File]::Exists($redirectExe)) {
                Write-Host 'Release preflight: live redirect guard test...'
                & python -B $redirectTest $redirectExe
                if ($LASTEXITCODE -ne 0) { throw 'Release preflight failed: live redirect guard test.' }
            } else {
                Write-Host 'Skipping live redirect guard test (no runnable opencode for this platform).'
            }
        }
    }

    $template = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'install.template.ps1'))
    $installer = $template.Replace('__BUDDY_ZIP_SHA256__', $buddyHash).Replace('__BUDDY_VERSION__', $Version.Replace("'", "''"))
    [IO.File]::WriteAllText((Join-Path $output 'install.ps1'), $installer)
    $template = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'install.template.sh'))
    $installer = $template.Replace('__BUDDY_ZIP_SHA256__', $buddyHash).Replace('__BUDDY_VERSION__', $Version)
    [IO.File]::WriteAllText((Join-Path $output 'install.sh'), $installer.Replace("`r`n", "`n"), [Text.UTF8Encoding]::new($false))
    $names = @($buddyName) + @($assets.Keys) + @('install.ps1', 'install.sh')
    $sums = foreach ($name in $names) {
        $hash = (Get-FileHash -LiteralPath (Join-Path $output $name) -Algorithm SHA256).Hash.ToLowerInvariant()
        "$hash  $name"
    }
    [IO.File]::WriteAllLines((Join-Path $output 'SHA256SUMS.txt'), [string[]]$sums)
    $dist = Join-Path $PSScriptRoot 'dist'
    [void][IO.Directory]::CreateDirectory($dist)
    foreach ($name in $names + @('SHA256SUMS.txt')) {
        Copy-Item -LiteralPath (Join-Path $output $name) -Destination $dist -Force
    }
    Write-Output 'irm https://github.com/ItsYaBoiEd/buddy/releases/latest/download/install.ps1 | iex'
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
} finally {
    if ($build -and [IO.Directory]::Exists($build)) {
        Remove-Item -LiteralPath $build -Recurse -Force
    }
}
