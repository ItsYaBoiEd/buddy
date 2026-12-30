[CmdletBinding(DefaultParameterSetName = 'Keep')]
param(
    [Parameter(ParameterSetName = 'Keep')][switch]$Yes,
    [Parameter(ParameterSetName = 'Erase')][switch]$EraseChats
)

$ErrorActionPreference = 'Stop'
$root = if ($env:BUDDY_HOME) { $env:BUDDY_HOME } else { Join-Path $env:LOCALAPPDATA 'buddy' }
$root = [IO.Path]::GetFullPath($root).TrimEnd('\')
$tempDir = Join-Path $root 'home\tmp'

function Remove-Tree([IO.FileSystemInfo]$Item) {
    # A junction in work may point to a folder outside buddy.
    if ($Item -is [IO.DirectoryInfo]) {
        if (-not ($Item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            foreach ($child in $Item.GetFileSystemInfos()) { Remove-Tree $child }
        }
        $Item.Delete()
    } else {
        if ($Item.IsReadOnly) { $Item.IsReadOnly = $false }
        $Item.Delete()
    }
}

function Remove-Installation {
    $parentDir = [IO.Path]::GetDirectoryName($root)
    Set-Location -LiteralPath $parentDir
    [Environment]::CurrentDirectory = $parentDir
    foreach ($folder in 'DesktopDirectory', 'Programs') {
        $directory = [Environment]::GetFolderPath($folder)
        if ($directory) {
            foreach ($name in 'buddy.lnk', 'Phone buddy.lnk') {
                $shortcut = Join-Path $directory $name
                if (Test-Path -LiteralPath $shortcut -PathType Leaf) {
                    Remove-Item -LiteralPath $shortcut -Force
                    Write-Host "Removed $shortcut"
                }
            }
        }
    }
    $directories = @('runtime')
    if ($EraseChats) { $directories += 'work' }
    $directories += 'app'
    foreach ($directory in $directories) {
        $target = [IO.DirectoryInfo]::new((Join-Path $root $directory))
        if ($target.Exists) {
            Remove-Tree $target
            Write-Host "Removed $($target.FullName)"
        }
    }
    if ($EraseChats) {
        $homeDir = [IO.DirectoryInfo]::new((Join-Path $root 'home'))
        Remove-Tree $homeDir
        Write-Host "Removed $($homeDir.FullName)"
        Remove-Tree ([IO.DirectoryInfo]::new($root))
        Write-Host "Removed $root"
    } else {
        Remove-Item -LiteralPath $PSCommandPath -Force
    }
}

try {
    if (-not [IO.Path]::GetDirectoryName($root)) { throw 'The install folder must be below the drive root.' }
    $phoneMarker = Join-Path $root 'home\phone.json'
    $serviceFile = Join-Path $root 'home\config\opencode\service.json'
    if ($PSScriptRoot -ine $tempDir -and ([IO.File]::Exists($phoneMarker) -or [IO.File]::Exists($serviceFile))) {
        try {
            $phoneScript = Join-Path $PSScriptRoot 'phone.ps1'
            if ([IO.File]::Exists($phoneScript)) {
                $shell = (Get-Process -Id $PID).Path
                $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $phoneScript, '-Root', $root, '-Off')
                & $shell @arguments
                if ($LASTEXITCODE -ne 0) { throw 'Phone teardown failed.' }
            }
        } catch {
            Write-Host 'Phone access is still on: run the uninstall again.'
            exit 1
        }
    }
    $prompted = -not ($Yes -or $EraseChats)
    if ($prompted) {
        $work = Join-Path $root 'work'
        $answer = Read-Host "Keep your chats, settings and the files in buddy's folder ($work)? (Y/n)"
        $EraseChats = $answer.Trim() -in 'n', 'no'
    }
    if ($EraseChats -and $PSScriptRoot -ine $tempDir) {
        try {
            . (Join-Path $PSScriptRoot 'secrets.ps1')
            Remove-BuddyCredentials $root
        } catch {}
    }
    if ($PSScriptRoot -ine $tempDir) {
        $null = [IO.Directory]::CreateDirectory($tempDir)
        $copy = Join-Path $tempDir ("uninstall-" + [guid]::NewGuid().ToString('N') + '.ps1')
        [IO.File]::Copy($PSCommandPath, $copy)
        $options = if ($EraseChats) { @{EraseChats = $true} } else { @{Yes = $true} }
        & $copy @options
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    } else {
        Remove-Installation
    }
    if ($prompted -and $EraseChats) { Write-Host "Removed your chats, settings and buddy's folder." }
    elseif ($PSScriptRoot -ine $tempDir) {
        if ($EraseChats) { Write-Host 'Everything removed.' }
        else { Write-Host 'buddy is removed. Your chats and settings were kept.' }
    }
} catch {
    Write-Host $_.Exception.Message
    exit 1
}
exit 0
