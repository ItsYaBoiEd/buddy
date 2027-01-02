# Local troubleshooting log helpers. Logging must never break a command, but a failed
# log write is reported to stderr instead of swallowed.
$script:BuddyLogFallbackWarned = $false

function Set-BuddyPrivatePath {
    param([string]$Path, [switch]$Directory)
    if (-not ($IsLinux -or $IsMacOS)) { return }
    if (-not $Path) { return }
    try {
        if ($Directory) {
            if (-not [IO.Directory]::Exists($Path)) { return }
            [IO.File]::SetUnixFileMode($Path, [IO.UnixFileMode]'UserRead, UserWrite, UserExecute')
        } else {
            if (-not [IO.File]::Exists($Path)) { return }
            [IO.File]::SetUnixFileMode($Path, [IO.UnixFileMode]'UserRead, UserWrite')
        }
    } catch {
        Write-BuddyCatch -Context "setting private permissions on $Path" -ErrorRecord $_ -Level 'DEBUG'
    }
}

function New-BuddyPrivateDirectory([string]$Path) {
    if (-not $Path) { return }
    if (-not [IO.Directory]::Exists($Path)) { $null = [IO.Directory]::CreateDirectory($Path) }
    Set-BuddyPrivatePath -Path $Path -Directory
}

function Set-BuddyPrivateFile([string]$Path) {
    Set-BuddyPrivatePath -Path $Path
}

function Get-BuddyLogFile([string]$Root = '') {
    if ($env:BUDDY_LOG_PATH) { return $env:BUDDY_LOG_PATH }
    if (-not $Root) {
        if ($env:BUDDY_HOME) { $Root = $env:BUDDY_HOME }
        elseif ($IsLinux -or $IsMacOS -or $env:BUDDY_TEST_LINUX -eq '1' -or $env:BUDDY_TEST_MACOS -eq '1') {
            $base = if ($env:XDG_DATA_HOME) { $env:XDG_DATA_HOME } else { [IO.Path]::Combine($env:HOME, '.local', 'share') }
            $Root = [IO.Path]::Combine($base, 'buddy')
        } elseif ($env:LOCALAPPDATA) {
            $Root = [IO.Path]::Combine($env:LOCALAPPDATA, 'buddy')
        }
    }
    if (-not $Root) { return '' }
    $homeDir = [IO.Path]::Combine($Root, 'home')
    if (-not [IO.Directory]::Exists($homeDir)) {
        # Setup probes must not create the buddy home when they fail; keep early logs in a private per-user temp dir.
        $temp = if ($env:TEMP) { $env:TEMP } elseif ($env:TMP) { $env:TMP } else { [IO.Path]::GetTempPath() }
        $logDir = 'buddy-logs'
        if ($IsLinux -or $IsMacOS) {
            $user = if ($env:USER) { $env:USER } elseif ($env:LOGNAME) { $env:LOGNAME } else { [Environment]::UserName }
            $safeUser = ([string]$user) -replace '[^A-Za-z0-9._-]', '_'
            if ($safeUser) { $logDir = "buddy-logs-$safeUser" }
        }
        return [IO.Path]::Combine($temp, $logDir, 'buddy.log')
    }
    return [IO.Path]::Combine($homeDir, 'logs', 'buddy.log')
}

function Write-BuddyLog {
    [CmdletBinding()]
    param(
        [Parameter(Position = 0)][string]$Message = '',
        [Parameter(Position = 1)][string]$Level = 'INFO',
        [string]$Root = ''
    )
    try {
        $file = Get-BuddyLogFile $Root
        if (-not $file) { throw 'no local buddy home is available for the log file' }
        $dir = [IO.Path]::GetDirectoryName($file)
        if ($dir) { New-BuddyPrivateDirectory $dir }
        $clean = ($Message -replace '[\r\n]+', ' ').Trim()
        $line = '{0} [{1}] {2}' -f [DateTimeOffset]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ'), $Level, $clean
        [IO.File]::AppendAllText($file, $line + [Environment]::NewLine, (New-Object Text.UTF8Encoding($false)))
        Set-BuddyPrivateFile $file
    } catch {
        $logError = $_.Exception.Message
        try { [Console]::Error.WriteLine("buddy: could not write log: $logError") }
        catch { $null = $logError }
    }
}

function Write-BuddyCatch {
    param(
        [Parameter(Position = 0)][string]$Context = 'buddy',
        [Parameter(Position = 1)]$ErrorRecord = $null,
        [string]$Root = '',
        [string]$Level = 'WARN'
    )
    $detail = if ($ErrorRecord -and $ErrorRecord.Exception) { $ErrorRecord.Exception.Message }
        elseif ($null -ne $ErrorRecord) { [string]$ErrorRecord }
        else { 'unknown error' }
    Write-BuddyLog -Message ("$Context failed: $detail") -Level $Level -Root $Root
}

function Show-BuddyFirstStartMessage {
    param([string]$Root = '')
    if ($IsLinux -or $IsMacOS -or $env:BUDDY_TEST_LINUX -eq '1' -or $env:BUDDY_TEST_MACOS -eq '1') { return }
    if (-not $Root) { return }
    $exe = [IO.Path]::Combine($Root, 'runtime', 'opencode.exe')
    if (-not [IO.File]::Exists($exe)) { return }
    $stamp = ''
    try {
        $info = [IO.FileInfo]::new($exe)
        $stamp = '{0}:{1}' -f $info.Length, $info.LastWriteTimeUtc.Ticks
    } catch {
        Write-BuddyCatch -Context "reading installed program details for $exe" -ErrorRecord $_ -Root $Root
        return
    }
    $markerDir = [IO.Path]::Combine($Root, 'home')
    $marker = [IO.Path]::Combine($markerDir, 'first-start')
    $seen = $false
    try {
        if ([IO.File]::Exists($marker)) { $seen = ([IO.File]::ReadAllText($marker) -ceq $stamp) }
    } catch {
        Write-BuddyCatch -Context "reading first-start marker $marker" -ErrorRecord $_ -Root $Root -Level 'DEBUG'
    }
    if ($seen) { return }
    Write-Host 'Windows is checking buddy the first time. This can take half a minute.'
    try {
        if (-not [IO.Directory]::Exists($markerDir)) { $null = [IO.Directory]::CreateDirectory($markerDir) }
        [IO.File]::WriteAllText($marker, $stamp, [Text.UTF8Encoding]::new($false))
        Set-BuddyPrivateFile $marker
    } catch {
        Write-BuddyCatch -Context "writing first-start marker $marker" -ErrorRecord $_ -Root $Root
    }
}
