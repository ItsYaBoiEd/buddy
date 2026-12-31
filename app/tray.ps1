[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$Action = ''
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. (Join-Path $PSScriptRoot 'chatstore.ps1')
$root = Get-BuddyRoot
$serverSetup = $IsLinux -or $IsMacOS -or $env:BUDDY_TEST_LINUX -eq '1' -or $env:BUDDY_TEST_MACOS -eq '1'
$actionName = ([string]$Action).ToLowerInvariant()

function Stop-BuddyTrayProcesses([string]$Root) {
    $needle = [IO.Path]::Combine($Root, 'app', 'tray.ps1')
    try {
        Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" -ErrorAction SilentlyContinue | Where-Object {
            $_.ProcessId -ne $PID -and $_.CommandLine -and
            $_.CommandLine.IndexOf($needle, [StringComparison]::OrdinalIgnoreCase) -ge 0
        } | ForEach-Object {
            try { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue } catch {
                Write-BuddyCatch -Context "stopping tray process $($_.ProcessId)" -ErrorRecord $_ -Root $Root
            }
        }
    } catch {
        Write-BuddyCatch -Context 'listing tray processes' -ErrorRecord $_ -Root $Root
    }
}

if ($actionName -eq 'status') {
    $status = Get-BuddyPhoneStatus $root
    Write-Host $status.Text
    exit 0
}

if ($actionName -eq 'on') {
    if ($serverSetup) {
        Write-Host 'The buddy tray icon is for Windows only. On Linux use buddy --phone to manage phone access.'
        exit 1
    }
    Set-BuddyTrayAutostart $root $true
    Write-Host 'The buddy tray icon will start when you sign in to Windows. Start it now with: buddy --tray'
    exit 0
}

if ($actionName -eq 'off') {
    Set-BuddyTrayAutostart $root $false
    $null = Stop-BuddyTrayHelperWindow $root
    Stop-BuddyTrayProcesses $root
    Write-Host 'The buddy tray icon is off.'
    exit 0
}

if ($actionName) {
    Write-Host 'Use: buddy --tray (start the icon), buddy --tray on (start at sign in) or buddy --tray off (remove it).'
    exit 1
}

if ($serverSetup) {
    Write-Host 'The buddy tray icon is for Windows only. On Linux use buddy --phone to manage phone access.'
    exit 1
}

# Only one tray icon per install; running buddy --tray again reuses the existing one.
try {
    $trayScript = [IO.Path]::Combine($root, 'app', 'tray.ps1')
    $existingTray = Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" -ErrorAction SilentlyContinue | Where-Object {
        $_.ProcessId -ne $PID -and $_.CommandLine -and
        $_.CommandLine.IndexOf($trayScript, [StringComparison]::OrdinalIgnoreCase) -ge 0
    } | Select-Object -First 1
    if ($existingTray) { exit 0 }
} catch {
    Write-BuddyCatch -Context 'checking for an existing tray icon' -ErrorRecord $_ -Root $root
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$buddyCmd = [IO.Path]::Combine($root, 'app', 'buddy.cmd')
$psExe = [IO.Path]::Combine($env:SystemRoot, 'System32', 'WindowsPowerShell', 'v1.0', 'powershell.exe')

function Start-BuddyWindow([string]$Arguments, [switch]$Pause) {
    # Reuse one tray-opened window: close the previous helper window and its child tree first.
    $null = Stop-BuddyTrayHelperWindow $root
    $quoted = "'" + $buddyCmd.Replace("'", "''") + "'"
    $scriptText = '& ' + $quoted
    if ($Arguments) { $scriptText += ' ' + $Arguments }
    if ($Pause) { $scriptText += '; Write-Host ""; Read-Host "Press Enter to close this window" | Out-Null' }
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($scriptText))
    $line = '-NoProfile -ExecutionPolicy Bypass -EncodedCommand ' + $encoded
    try {
        $process = Start-Process -FilePath $psExe -ArgumentList $line -PassThru
        $pidFile = [IO.Path]::Combine($root, 'home', 'tmp', 'tray-helper.pid')
        $dir = [IO.Path]::GetDirectoryName($pidFile)
        if (-not [IO.Directory]::Exists($dir)) { $null = [IO.Directory]::CreateDirectory($dir) }
        [IO.File]::WriteAllText($pidFile, [string]$process.Id)
    } catch {
        Write-BuddyCatch -Context 'opening a buddy window from the tray' -ErrorRecord $_ -Root $root
    }
}

$script:Status = Get-BuddyPhoneStatus $root
$script:WasListening = [bool]$script:Status.Listening

$script:Notify = New-Object Windows.Forms.NotifyIcon
$script:Notify.Icon = [Windows.Forms.SystemIcons]::Application
$script:Notify.Visible = $true

function Update-BuddyTray {
    $script:Status = Get-BuddyPhoneStatus $root
    $text = if ($script:Status.Listening) { 'Phone buddy: on (click for a new link)' } else { 'Phone offline - click for new link' }
    try { $script:Notify.Text = $text } catch {
        Write-BuddyCatch -Context 'updating tray tooltip' -ErrorRecord $_ -Root $root -Level 'DEBUG'
    }
    if ($script:WasListening -and -not $script:Status.Listening) {
        try {
            $script:Notify.ShowBalloonTip(5000, 'Phone buddy', 'Phone connection dropped. Keep this PC on and awake, then click here for a new link.', [Windows.Forms.ToolTipIcon]::Warning)
        } catch {
            Write-BuddyCatch -Context 'showing the phone connection dropped balloon' -ErrorRecord $_ -Root $root -Level 'DEBUG'
        }
    }
    $script:WasListening = [bool]$script:Status.Listening
}

Update-BuddyTray

$script:Menu = New-Object Windows.Forms.ContextMenuStrip
$openItem = $script:Menu.Items.Add('Open buddy')
$phoneItem = $script:Menu.Items.Add('New phone link')
$privacyItem = $script:Menu.Items.Add('Privacy')
[void]$script:Menu.Items.Add('-')
$exitItem = $script:Menu.Items.Add('Exit')

$openItem.Add_Click({ Start-BuddyWindow '' })
$phoneItem.Add_Click({ Start-BuddyWindow '--phone' -Pause })
$privacyItem.Add_Click({ Start-BuddyWindow '--privacy' -Pause })
$exitItem.Add_Click({
    try { $script:Notify.Visible = $false; $script:Notify.Dispose() } catch {
        Write-BuddyCatch -Context 'disposing the tray icon on exit' -ErrorRecord $_ -Root $root -Level 'DEBUG'
    }
    [Windows.Forms.Application]::Exit()
})
$script:Menu.Add_Opening({ Update-BuddyTray })
$script:Notify.ContextMenuStrip = $script:Menu
$script:Notify.Add_MouseClick({
    param($sender, $eventArgs)
    if ($eventArgs.Button -eq [Windows.Forms.MouseButtons]::Left) { Start-BuddyWindow '--phone' -Pause }
})

$script:Timer = New-Object Windows.Forms.Timer
$script:Timer.Interval = 5000
$script:Timer.Add_Tick({ Update-BuddyTray })
$script:Timer.Start()

[Windows.Forms.Application]::EnableVisualStyles()
try {
    [Windows.Forms.Application]::Run()
} finally {
    try { $script:Timer.Dispose() } catch {
        Write-BuddyCatch -Context 'disposing tray timer' -ErrorRecord $_ -Root $root -Level 'DEBUG'
    }
    try { $script:Notify.Visible = $false; $script:Notify.Dispose() } catch {
        Write-BuddyCatch -Context 'disposing tray icon' -ErrorRecord $_ -Root $root -Level 'DEBUG'
    }
}
