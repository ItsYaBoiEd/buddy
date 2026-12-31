# Friendly numbered command menu for buddy.

function Invoke-BuddyMenuScript([string]$AppDir, [string]$Script, [string[]]$Arguments = @()) {
    $shell = (Get-Process -Id $PID).Path
    $launchArgs = @('-NoProfile')
    if ($env:OS -eq 'Windows_NT') { $launchArgs += @('-ExecutionPolicy', 'Bypass') }
    $launchArgs += @('-File', [IO.Path]::Combine($AppDir, $Script)) + $Arguments
    $quoted = @($launchArgs | ForEach-Object {
        $text = [string]$_
        if ($text -eq '' -or $text -match '[\s"]') { '"' + ($text -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"' } else { $text }
    }) -join ' '
    $process = Start-Process -FilePath $shell -ArgumentList $quoted -NoNewWindow -PassThru
    $process.WaitForExit()
    return $process.ExitCode
}

function Invoke-BuddyMenuAction {
    param([string]$Root = '', [string]$ConfigDir = '', [string]$AppDir = '', [bool]$ServerSetup = $false)
    $isUnix = $IsLinux -or $IsMacOS -or $env:BUDDY_TEST_LINUX -eq '1' -or $env:BUDDY_TEST_MACOS -eq '1'
    while ($true) {
        Write-Host ''
        Write-Host 'buddy menu - pick a number:'
        Write-Host '1  Open buddy'
        Write-Host '2  Phone buddy (status / new phone link)'
        Write-Host '3  Check status (limits, key, phone)'
        Write-Host '4  Run doctor check'
        Write-Host '5  Change AI provider or key (sign in or paste)'
        Write-Host '6  Switch model'
        Write-Host '7  Change buddy style'
        Write-Host '8  Chat history and privacy'
        Write-Host '9  Scheduled check-ins'
        Write-Host '10 Remembered notes'
        Write-Host '11 Export chats'
        Write-Host '12 Settings (history, phone at login, setup style)'
        Write-Host '13 Uninstall'
        Write-Host '14 Quit'
        $answer = (Read-Host 'Choice [14]').Trim()
        if (-not $answer -or $answer -in '14', 'q', 'quit', 'exit') { return 0 }
        try {
            switch ($answer) {
                '1' {
                    if ($isUnix) { & /bin/bash ([IO.Path]::Combine($AppDir, 'buddy.sh')) } else { $null = Invoke-BuddyMenuScript $AppDir 'launch.ps1' @() }
                }
                '2' { $null = Invoke-BuddyMenuScript $AppDir 'phone.ps1' @('-Root', $Root) }
                '3' { $null = Invoke-BuddyMenuScript $AppDir 'privacy.ps1' @('status') }
                '4' { $null = Invoke-BuddyMenuScript $AppDir 'doctor.ps1' @() }
                '5' { $null = Invoke-BuddyMenuScript $AppDir 'setup.ps1' @() }
                '6' { $null = Invoke-BuddyMenuScript $AppDir 'privacy.ps1' @('models') }
                '7' { $null = Invoke-BuddyMenuScript $AppDir 'privacy.ps1' @('style') }
                '8' { $null = Invoke-BuddyMenuScript $AppDir 'privacy.ps1' @('show') }
                '9' { Invoke-BuddyScheduleMenu -Root $Root -ConfigDir $ConfigDir -AppDir $AppDir -ServerSetup $ServerSetup }
                '10' { $null = Invoke-BuddyMenuScript $AppDir 'privacy.ps1' @('remember') }
                '11' { $null = Invoke-BuddyMenuScript $AppDir 'privacy.ps1' @('export') }
                '12' { $null = Invoke-BuddyMenuScript $AppDir 'privacy.ps1' @('settings') }
                '13' {
                    if ($isUnix) { Write-Host 'Run buddy --uninstall in a terminal to remove buddy.' }
                    else { $null = Invoke-BuddyMenuScript $AppDir 'uninstall.ps1' @() }
                }
                default { Write-Host 'Pick a number from 1 to 14.' }
            }
        } catch {
            Write-Host "Could not do that: $($_.Exception.Message)"
        }
    }
}
