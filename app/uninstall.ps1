[CmdletBinding(DefaultParameterSetName = 'Keep')]
param(
    [Parameter(ParameterSetName = 'Keep')][switch]$Yes,
    [Parameter(ParameterSetName = 'Erase')][switch]$EraseChats
)

$ErrorActionPreference = 'Stop'
$loggingScript = Join-Path $PSScriptRoot 'logging.ps1'
if ([IO.File]::Exists($loggingScript)) {
    . $loggingScript
} else {
    function Write-BuddyLog {
        param([string]$Message = '', [string]$Level = 'INFO', [string]$Root = '')
        try { [Console]::Error.WriteLine("buddy [$Level] $Message") } catch { $null = $Message }
    }
    function Write-BuddyCatch {
        param([string]$Context = 'buddy', $ErrorRecord = $null, [string]$Root = '', [string]$Level = 'WARN')
        $detail = if ($ErrorRecord -and $ErrorRecord.Exception) { $ErrorRecord.Exception.Message } elseif ($null -ne $ErrorRecord) { [string]$ErrorRecord } else { 'unknown error' }
        Write-BuddyLog -Message ("$Context failed: $detail") -Level $Level -Root $Root
    }
}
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

function Test-OwnedShortcut([string]$Path, [string]$Root) {
    try {
        if (-not [IO.File]::Exists($Path)) { return $false }
        $shell = New-Object -ComObject WScript.Shell
        $shortcut = $shell.CreateShortcut($Path)
        $target = [string]$shortcut.TargetPath
        $arguments = [string]$shortcut.Arguments
        $appDir = [IO.Path]::GetFullPath([IO.Path]::Combine($Root, 'app')).TrimEnd('\', '/')
        if ($target) {
            $targetNorm = [IO.Path]::GetFullPath($target).TrimEnd('\', '/')
            if ($targetNorm -ieq $appDir -or $targetNorm.StartsWith($appDir + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) { return $true }
        }
        if ($arguments -and $arguments.IndexOf($appDir, [StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true }
        return $false
    } catch {
        Write-BuddyCatch -Context "checking shortcut ownership $Path" -ErrorRecord $_ -Root $Root
        return $false
    }
}

function Remove-Installation {
    $parentDir = [IO.Path]::GetDirectoryName($root)
    Set-Location -LiteralPath $parentDir
    [Environment]::CurrentDirectory = $parentDir
    foreach ($folder in 'DesktopDirectory', 'Programs') {
        $directory = if ($env:BUDDY_TEST_SHORTCUT_DIR) { Join-Path $env:BUDDY_TEST_SHORTCUT_DIR $folder } else { [Environment]::GetFolderPath($folder) }
        if ($directory) {
            foreach ($name in 'buddy.lnk', 'buddy hub.lnk', 'Phone buddy.lnk') {
                $shortcut = Join-Path $directory $name
                if ((Test-Path -LiteralPath $shortcut -PathType Leaf) -and (Test-OwnedShortcut $shortcut $root)) {
                    Remove-Item -LiteralPath $shortcut -Force
                    Write-Host "Removed $shortcut"
                }
            }
        }
    }
    $startupDirectory = if ($env:BUDDY_TEST_STARTUP_DIR) { $env:BUDDY_TEST_STARTUP_DIR } else { [Environment]::GetFolderPath('Startup') }
    if ($startupDirectory) {
        foreach ($name in 'Phone buddy at login.lnk', 'buddy tray.lnk') {
            $shortcut = Join-Path $startupDirectory $name
            if ((Test-Path -LiteralPath $shortcut -PathType Leaf) -and (Test-OwnedShortcut $shortcut $root)) {
                Remove-Item -LiteralPath $shortcut -Force
                Write-Host "Removed $shortcut"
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
            Write-BuddyCatch -Context 'stopping phone access during uninstall' -ErrorRecord $_ -Root $root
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
            $secretsScript = Join-Path $PSScriptRoot 'secrets.ps1'
            if ([IO.File]::Exists($secretsScript)) {
                . $secretsScript
                Remove-BuddyCredentials $root
            }
        } catch {
            Write-BuddyCatch -Context 'removing saved buddy credentials' -ErrorRecord $_ -Root $root
        }
    }
    if ($PSScriptRoot -ine $tempDir) {
        $null = [IO.Directory]::CreateDirectory($tempDir)
        $copy = Join-Path $tempDir ("uninstall-" + [guid]::NewGuid().ToString('N') + '.ps1')
        [IO.File]::Copy($PSCommandPath, $copy)
        $loggingCopy = Join-Path $tempDir 'logging.ps1'
        if ([IO.File]::Exists($loggingScript)) { [IO.File]::Copy($loggingScript, $loggingCopy, $true) }
        $options = if ($EraseChats) { @{EraseChats = $true} } else { @{Yes = $true} }
        $copyCode = 0
        try {
            & $copy @options
            $copyCode = $LASTEXITCODE
        } finally {
            if ([IO.File]::Exists($loggingCopy)) {
                try { [IO.File]::Delete($loggingCopy) } catch {
                    Write-BuddyCatch -Context "deleting temporary uninstall log helper $loggingCopy" -ErrorRecord $_ -Root $root -Level 'DEBUG'
                }
            }
        }
        if ($copyCode -ne 0) { exit $copyCode }
    } else {
        Remove-Installation
    }
    if ($prompted -and $EraseChats) { Write-Host "Removed your chats, settings and buddy's folder." }
    elseif ($PSScriptRoot -ine $tempDir) {
        if ($EraseChats) { Write-Host 'Everything removed.' }
        else { Write-Host 'buddy is removed. Your chats and settings were kept.' }
    }
} catch {
    Write-BuddyCatch -Context 'running uninstall' -ErrorRecord $_ -Root $root
    Write-Host $_.Exception.Message
    exit 1
}
exit 0
