& {
    param([bool] $invokedAsFile)

    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $version = '__BUDDY_VERSION__'
    $buddyName = "buddy-$version.zip"
    $buddyHash = '__BUDDY_ZIP_SHA256__'
    if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64' -or $env:PROCESSOR_ARCHITEW6432 -eq 'ARM64') {
        $runtimeName = 'opencode-windows-arm64.zip'
        $runtimeHash = '17c6f93af9dd402948c441166b5232798a647de3790594bb918ce1ee889de04f'
    } else {
        $runtimeName = 'opencode-windows-x64-baseline.zip'
        $runtimeHash = 'ed2ae9dc00d7f268bc96f456eb4d61297a0001a12d3eeaf87dd115bffc9bb0a8'
    }
    if ($env:BUDDY_TEST_BUDDY_SHA256) { $buddyHash = $env:BUDDY_TEST_BUDDY_SHA256 }
    if ($env:BUDDY_TEST_OPENCODE_SHA256) { $runtimeHash = $env:BUDDY_TEST_OPENCODE_SHA256 }

    function Test-BuddyRunning($runtimePath) {
        $prefix = $runtimePath + '\'
        foreach ($process in @(Get-Process -Name opencode -ErrorAction SilentlyContinue)) {
            $path = $process.Path
            if (!$path) {
                # A 32-bit PowerShell process can use WMI to inspect a 64-bit buddy.
                $path = (Get-CimInstance Win32_Process -Filter "ProcessId=$($process.Id)").ExecutablePath
            }
            if ($path -and $path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { return $true }
        }
        return $false
    }

    function Invoke-BuddyServiceCommand($rootPath, $runtimePath, [string[]]$serviceArgs, [bool]$withSecrets) {
        $exe = Join-Path $runtimePath 'opencode.exe'
        if (![IO.File]::Exists($exe)) { return -1 }
        foreach ($dir in @(
            (Join-Path $rootPath 'home\config\opencode'), (Join-Path $rootPath 'home\data'),
            (Join-Path $rootPath 'home\cache'), (Join-Path $rootPath 'home\state'),
            (Join-Path $rootPath 'home\tmp'), (Join-Path $rootPath 'work')
        )) {
            if (![IO.Directory]::Exists($dir)) { $null = [IO.Directory]::CreateDirectory($dir) }
        }
        $settings = [ordered]@{
            BUDDY_HOME = $rootPath
            XDG_CONFIG_HOME = Join-Path $rootPath 'home\config'
            XDG_DATA_HOME = Join-Path $rootPath 'home\data'
            XDG_CACHE_HOME = Join-Path $rootPath 'home\cache'
            XDG_STATE_HOME = Join-Path $rootPath 'home\state'
            TEMP = Join-Path $rootPath 'home\tmp'
            TMP = Join-Path $rootPath 'home\tmp'
            OPENCODE_CONFIG = Join-Path $rootPath 'app\search.json'
            OPENCODE_CONFIG_PROJECT_DISABLE = '1'
            OPENCODE_DISABLE_CLAUDE_CODE = '1'
            OPENCODE_DISABLE_AUTOUPDATE = '1'
            OPENCODE_DISABLE_FREE_MODELS = '1'
        }
        $cleared = @('OPENCODE_CONFIG_CONTENT', 'OPENCODE_CONFIG_DIR', 'OPENCODE_DB', 'OPENCODE_TEST_HOME',
            'OPENCODE_PASSWORD', 'BUDDY_API_KEY', 'BUDDY_KEENABLE_KEY')
        $saved = @{}
        foreach ($name in @($settings.Keys) + $cleared) {
            $saved[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        }
        $serverVars = @()
        foreach ($item in @(Get-ChildItem Env:)) {
            if ($item.Name -like 'OPENCODE_SERVER*') { $serverVars += ,@($item.Name, [string]$item.Value) }
        }
        try {
            foreach ($name in $settings.Keys) { [Environment]::SetEnvironmentVariable($name, $settings[$name], 'Process') }
            foreach ($name in $cleared) { [Environment]::SetEnvironmentVariable($name, $null, 'Process') }
            foreach ($pair in $serverVars) { Remove-Item -LiteralPath ("Env:" + $pair[0]) -ErrorAction SilentlyContinue }
            if ($withSecrets) {
                # buddy's own phone start brings this version's instructions and rules in first, then adds the
                # decrypted key. It runs in a child because Windows' default policy refuses script files here.
                $shell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
                # No pipe here: the service keeps every handle it is given for as long as it runs, so a piped call
                # would never end.
                $start = New-Object Diagnostics.ProcessStartInfo $shell
                $start.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Root "{1}" -Start' -f (Join-Path $rootPath 'app\phone.ps1'), ($rootPath -replace '(\\+)$', '$1$1')
                $start.UseShellExecute = $true
                $start.WindowStyle = 'Hidden'
                $child = [Diagnostics.Process]::Start($start)
                if (!$child.WaitForExit(120000)) { return -1 }
                return $child.ExitCode
            }
            & $exe @serviceArgs 2>$null | Out-Null
            return $LASTEXITCODE
        } catch {
            return -1
        } finally {
            foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name], 'Process') }
            foreach ($pair in $serverVars) { [Environment]::SetEnvironmentVariable($pair[0], $pair[1], 'Process') }
        }
    }

    function Stop-BuddyService($rootPath, $runtimePath) {
        # The background service answers the phone, so a reinstall or update would see it as a
        # running buddy. Stop only that service; an open interactive buddy still refuses safely.
        $prefix = $runtimePath + '\'
        $service = $false
        foreach ($process in @(Get-Process -Name opencode -ErrorAction SilentlyContinue)) {
            $path = $process.Path
            $info = $null
            try { $info = Get-CimInstance Win32_Process -Filter "ProcessId=$($process.Id)" } catch {
                Write-Host "Could not inspect a running buddy process: $($_.Exception.Message)"
            }
            if (!$path -and $info) { $path = $info.ExecutablePath }
            if (!$path -or !$path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { continue }
            $command = if ($info -and $info.CommandLine) { [string]$info.CommandLine } else { '' }
            if ($command -notmatch '(^|\s)serve(\s|$)') { return }
            $service = $true
        }
        if (!$service) { return }
        $null = Invoke-BuddyServiceCommand $rootPath $runtimePath @('service', 'stop') $false
        for ($waited = 0; $waited -lt 20 -and (Test-BuddyRunning $runtimePath); $waited++) {
            Start-Sleep -Milliseconds 250
        }
    }

    function Start-BuddyService($rootPath, $runtimePath) {
        # Updates stop the shared phone service to swap the runtime; bring it back if phone was on.
        $code = Invoke-BuddyServiceCommand $rootPath $runtimePath @('service', 'start') $true
        if ($code -ne 0) {
            Write-Host 'Could not restart Phone buddy automatically; open Phone buddy on your desktop if you need a new link.'
        }
    }

    $downloads = $null
    $stage = $null
    $lock = $null
    $undoMoves = [Collections.Stack]::new()
    $undoLinks = [Collections.Stack]::new()
    $keepBackup = $false
    $failure = 'buddy could not prepare the install folder.'
    try {
        $root = $env:BUDDY_HOME
        if (!$root) { $root = Join-Path $env:LOCALAPPDATA 'buddy' }
        $root = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($root)
        $runtime = Join-Path $root 'runtime'
        $closeFirst = 'Close buddy first, then run the install line again.'
        if (Test-BuddyRunning $runtime) {
            Stop-BuddyService $root $runtime
            if (Test-BuddyRunning $runtime) { $failure = $closeFirst; throw $failure }
        }

        $base = $env:BUDDY_RELEASE_BASE
        if (!$base) { $base = "https://github.com/ItsYaBoiEd/buddy/releases/download/v$([Uri]::EscapeDataString($version))/" }
        $id = [guid]::NewGuid().ToString('N')
        $downloads = Join-Path ([IO.Path]::GetTempPath()) "buddy-$id"
        [void][IO.Directory]::CreateDirectory($downloads)
        $hashes = [ordered]@{ $buddyName = $buddyHash; $runtimeName = $runtimeHash }
        foreach ($name in $hashes.Keys) {
            Write-Host "Downloading $name."
            $failure = "Could not download $name."
            $file = Join-Path $downloads $name
            if ($base -match '^https?://') {
                $url = $base.TrimEnd('/') + '/' + [Uri]::EscapeDataString($name)
                $options = @{}
                if ($PSVersionTable.PSVersion.Major -ge 7) { $options.SslProtocol = 'Tls12' }
                Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $file @options
            } else {
                Copy-Item -LiteralPath (Join-Path $base $name) -Destination $file
            }
            Write-Host "Checking $name."
            $failure = "Download check failed for $name. Nothing was installed."
            if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $hashes[$name]) {
                throw $failure
            }
        }

        Write-Host 'Unpacking buddy.'
        $failure = 'buddy could not prepare the install folder.'
        $staging = Join-Path $root 'staging'
        [void][IO.Directory]::CreateDirectory($staging)
        $lockPath = Join-Path $staging 'install.lock'
        $failure = 'Could not lock the buddy install folder.'
        $lock = [IO.FileStream]::new($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite,
            [IO.FileShare]::None, 4096, [IO.FileOptions]::DeleteOnClose)
        $stage = Join-Path $staging $id
        $payload = Join-Path $stage 'buddy'
        $unpacked = Join-Path $stage 'opencode'
        $newRuntime = Join-Path $payload 'runtime'
        $failure = 'Could not unpack the buddy release.'
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::ExtractToDirectory((Join-Path $downloads $buddyName), $payload)
        [IO.Compression.ZipFile]::ExtractToDirectory((Join-Path $downloads $runtimeName), $unpacked)
        $exe = @([IO.Directory]::GetFiles($unpacked, 'opencode.exe', [IO.SearchOption]::AllDirectories))
        if ($exe.Count -ne 1 -or ![IO.File]::Exists((Join-Path $payload 'app\buddy.cmd'))) { throw $failure }
        [void][IO.Directory]::CreateDirectory($newRuntime)
        [IO.File]::Move($exe[0], (Join-Path $newRuntime 'opencode.exe'))

        Write-Host 'Installing buddy.'
        $failure = 'Could not replace the buddy program files.'
        if (Test-BuddyRunning $runtime) { $failure = $closeFirst; throw $failure }
        foreach ($name in 'app', 'runtime') {
            $live = Join-Path $root $name
            $old = Join-Path $stage "old-$name"
            $new = Join-Path $payload $name
            if ([IO.Directory]::Exists($live)) {
                [IO.Directory]::Move($live, $old)
                $undoMoves.Push(@{ From = $old; To = $live })
            }
            [IO.Directory]::Move($new, $live)
            $undoMoves.Push(@{ From = $live; To = $new })
        }

        Write-Host 'Creating the buddy shortcuts.'
        $failure = 'Could not create the buddy shortcuts.'
        $shell = New-Object -ComObject WScript.Shell
        $app = Join-Path $root 'app'
        foreach ($place in 'Desktop', 'Programs') {
            if ($env:BUDDY_TEST_SHORTCUT_DIR) {
                $redirected = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($env:BUDDY_TEST_SHORTCUT_DIR)
                $folder = Join-Path $redirected $place
            } else {
                $folder = [Environment]::GetFolderPath($place)
            }
            [void][IO.Directory]::CreateDirectory($folder)
            foreach ($item in @(
                @{ Name = 'buddy.lnk'; Arguments = ''; Description = 'Open buddy' },
                @{ Name = 'buddy hub.lnk'; Arguments = 'hub'; Description = 'Open buddy hub setup menu' },
                @{ Name = 'Phone buddy.lnk'; Arguments = '--phone'; Description = 'Click me anytime you want a new phone link' }
            )) {
                $link = Join-Path $folder $item.Name
                $original = $null
                if ([IO.File]::Exists($link)) { $original = [IO.File]::ReadAllBytes($link) }
                $undoLinks.Push(@{ Path = $link; Bytes = $original })
                $shortcut = $shell.CreateShortcut($link)
                $shortcut.TargetPath = Join-Path $app 'buddy.cmd'
                if ($item.Arguments) { $shortcut.Arguments = $item.Arguments }
                if ($item.Description) { $shortcut.Description = $item.Description }
                $shortcut.WorkingDirectory = $app
                $shortcut.IconLocation = (Join-Path $runtime 'opencode.exe') + ',0'
                $shortcut.Save()
            }
        }
    } catch {
        # Undo only completed moves, in reverse order, including a half-finished pair.
        foreach ($move in $undoMoves) {
            try { [IO.Directory]::Move($move.From, $move.To) } catch { $keepBackup = $true }
        }
        foreach ($link in $undoLinks) {
            try {
                if ($null -eq $link.Bytes) { [IO.File]::Delete($link.Path) }
                else { [IO.File]::WriteAllBytes($link.Path, $link.Bytes) }
            } catch { $keepBackup = $true }
        }
        if ($keepBackup) { $failure = 'Could not restore the full install from the backup in staging.' }
        Write-Host $failure
        if ($invokedAsFile) { exit 1 }
        return
    } finally {
        if ($downloads -and [IO.Directory]::Exists($downloads)) {
            Remove-Item -LiteralPath $downloads -Recurse -Force -ErrorAction SilentlyContinue
        }
        if ($stage -and !$keepBackup -and [IO.Directory]::Exists($stage)) {
            Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
        }
        if ($lock) {
            $lock.Dispose()
            # Remove staging only if it is empty; a concurrent installer may have acquired it.
            try { [IO.Directory]::Delete($staging) } catch [IO.IOException] {}
        }
    }

    if ([IO.Directory]::Exists($downloads) -or [IO.Directory]::Exists($stage)) {
        Write-Host 'buddy is installed, but could not remove the temporary install files.'
        if ($invokedAsFile) { exit 1 }
        return
    }

    if ([IO.File]::Exists((Join-Path $root 'home\phone.json'))) {
        Start-BuddyService $root $runtime
    }

    try {
        $originalHome = $env:BUDDY_HOME
        Push-Location -LiteralPath $app
        try {
            if ($originalHome) { $env:BUDDY_HOME = $root }
            Write-Host 'buddy is installed. Starting it now...'
            # Handle buddy's exit code here even when PowerShell 7 treats native exits as errors.
            $PSNativeCommandUseErrorActionPreference = $false
            & cmd.exe /c .\buddy.cmd
            if ($LASTEXITCODE -ne 0) {
                Write-Host 'buddy is installed. Start it any time from the buddy icon on your desktop.'
                if ($invokedAsFile) { exit 0 }
            }
        } finally {
            $env:BUDDY_HOME = $originalHome
            Pop-Location
        }
    } catch {
        Write-Host 'Could not start buddy.'
        if ($invokedAsFile) { exit 1 }
    }
} ($MyInvocation.MyCommand -is [Management.Automation.ExternalScriptInfo])
