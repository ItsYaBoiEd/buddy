@echo off
setlocal EnableExtensions DisableDelayedExpansion
if /i "%~1"=="--help" goto help
if /i "%~1"=="-h" goto help
set "ERRORLEVEL="
if not defined BUDDY_HOME set "BUDDY_HOME=%LOCALAPPDATA%\buddy"
for %%I in ("%BUDDY_HOME%") do set "BUDDY_HOME=%%~fI"
if not exist "%BUDDY_HOME%\runtime\opencode.exe" (
    echo buddy isn't installed properly: run the install line again.
    exit /b 1
)

for %%V in (OPENCODE_CONFIG OPENCODE_CONFIG_CONTENT OPENCODE_CONFIG_DIR OPENCODE_DB OPENCODE_TEST_HOME OPENCODE_PASSWORD OPENCODE_API_KEY BUDDY_API_KEY BUDDY_KEENABLE_KEY) do set "%%V="
for /f "tokens=1 delims==" %%V in ('set OPENCODE_SERVER 2^>nul') do set "%%V="
set "OPENCODE_CONFIG=%~dp0search.json"
set "XDG_CONFIG_HOME=%BUDDY_HOME%\home\config"
set "XDG_DATA_HOME=%BUDDY_HOME%\home\data"
set "XDG_CACHE_HOME=%BUDDY_HOME%\home\cache"
set "XDG_STATE_HOME=%BUDDY_HOME%\home\state"
set "TEMP=%BUDDY_HOME%\home\tmp"
set "TMP=%TEMP%"
set "OPENCODE_CONFIG_PROJECT_DISABLE=1"
set "OPENCODE_DISABLE_CLAUDE_CODE=1"
set "OPENCODE_DISABLE_AUTOUPDATE=1"
set "OPENCODE_DISABLE_FREE_MODELS=1"
for %%D in ("%XDG_CONFIG_HOME%\opencode" "%XDG_DATA_HOME%" "%XDG_CACHE_HOME%" "%XDG_STATE_HOME%" "%TEMP%" "%BUDDY_HOME%\work") do (
    if not exist "%%~D\." mkdir "%%~D" || exit /b 1
)

if /i "%~1"=="--hub" goto hub
if /i "%~1"=="hub" goto hub
if /i "%~1"=="--menu" goto menu
if /i "%~1"=="menu" goto menu
if /i "%~1"=="--schedule" goto schedule
if /i "%~1"=="schedule" goto schedule
if /i "%~1"=="--phone" goto phone
if /i "%~1"=="--privacy" goto privacy
if /i "%~1"=="--clear-chats" goto clearchats
if /i "%~1"=="--export-chats" goto exportchats
if /i "%~1"=="--settings" goto settings
if /i "%~1"=="--doctor" goto doctor
if /i "%~1"=="--status" goto status
if /i "%~1"=="--style" goto style
if /i "%~1"=="--compact" goto compact
if /i "%~1"=="--models" goto models
if /i "%~1"=="--examples" goto examples
if /i "%~1"=="--ideas" goto examples
if /i "%~1"=="--simple" goto simple
if /i "%~1"=="--remember" goto remember
if /i "%~1"=="--forget" goto forget
if /i "%~1"=="--upgrade" goto upgrade
if /i "%~1"=="--version" goto version
if /i "%~1"=="--tray" goto tray
if /i "%~1"=="--setup" goto setup
if exist "%XDG_CONFIG_HOME%\opencode\opencode.json" goto launch
:setup
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1"
if errorlevel 1 exit /b 1
:launch
cd /d "%BUDDY_HOME%\work" || exit /b 1
set "PWD=%BUDDY_HOME%\work"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0launch.ps1"
exit /b %errorlevel%
:phone
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0phone.ps1" %2
exit /b %errorlevel%
:hub
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0privacy.ps1" hub
exit /b %errorlevel%
:menu
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0privacy.ps1" menu
exit /b %errorlevel%
:schedule
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0privacy.ps1" schedule %2 %3
exit /b %errorlevel%
:privacy
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0privacy.ps1" show
exit /b %errorlevel%
:clearchats
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0privacy.ps1" clear %2 %3
exit /b %errorlevel%
:exportchats
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0privacy.ps1" export
exit /b %errorlevel%
:settings
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0privacy.ps1" settings
exit /b %errorlevel%
:doctor
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0doctor.ps1"
exit /b %errorlevel%
:status
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0privacy.ps1" status
exit /b %errorlevel%
:style
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0privacy.ps1" style %2
exit /b %errorlevel%
:compact
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0privacy.ps1" compact %2 %3
exit /b %errorlevel%
:models
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0privacy.ps1" models %2
exit /b %errorlevel%
:examples
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0privacy.ps1" examples
exit /b %errorlevel%
:simple
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0privacy.ps1" simple %2
exit /b %errorlevel%
:remember
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0privacy.ps1" remember %2
exit /b %errorlevel%
:forget
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0privacy.ps1" forget %2
exit /b %errorlevel%
:upgrade
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0privacy.ps1" upgrade
exit /b %errorlevel%
:version
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0privacy.ps1" version
exit /b %errorlevel%
:tray
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0tray.ps1" %2
exit /b %errorlevel%
:help
echo buddy commands:
echo   buddy                  open buddy (first run starts setup)
echo   buddy hub              open the full-screen arrow-key terminal dashboard
echo   buddy menu             open the friendly numbered menu
echo   buddy --schedule       set up scheduled check-ins (list, add, run, remove)
echo   buddy --phone          pair a phone or get a new one-time QR and link
echo   buddy --phone start    start the background service without a new link
echo   buddy --phone off      turn phone access off
echo   buddy --privacy        show what is stored, where, and your history setting
echo   buddy --clear-chats    delete chats now (add days, or yes, to skip the question)
echo   buddy --export-chats   export sanitized chat copies
echo   buddy --settings       change chat history and phone-at-login
echo   buddy --setup          change provider, key, freedom or search key
echo   buddy --doctor         check buddy is healthy and reachable
echo   buddy --status         plain-English check of limits, key and phone connection
echo   buddy --style ^<name^>   change default buddy style (writer, coder, research, learn, everyday)
echo   buddy --compact [80%%^|off^|handoff N] control auto-compaction and fresh-chat handoff
echo   buddy --models [n]     show personality cards and switch provider/model
echo   buddy --examples       starter prompts for what you want help with
echo   buddy --simple [on^|off] shorter, everyday, step-by-step answers
echo   buddy --remember "note" save a note buddy keeps in mind on PC and phone
echo   buddy --forget [n^|all] remove a saved note
echo   buddy --upgrade        show the easiest next paid/free option
echo   buddy --version        show version and check for updates
echo   buddy --tray [on^|off] phone status tray icon (Windows)
echo   buddy --help           show this list
echo.
echo buddy is provided as-is, with no warranty or liability; you are fully responsible for your use of it and your AI models.
exit /b 0
