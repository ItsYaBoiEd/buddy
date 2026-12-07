@echo off
setlocal EnableExtensions DisableDelayedExpansion
if not defined BUDDY_HOME set "BUDDY_HOME=%LOCALAPPDATA%\buddy"
for %%I in ("%BUDDY_HOME%") do set "BUDDY_HOME=%%~fI"
if not exist "%BUDDY_HOME%\runtime\opencode.exe" (
    echo buddy isn't installed properly: run the install line again.
    exit /b 1
)

for %%V in (OPENCODE_CONFIG OPENCODE_CONFIG_CONTENT OPENCODE_CONFIG_DIR OPENCODE_DB OPENCODE_TEST_HOME) do set "%%V="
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

if /i "%~1"=="--phone" goto phone
if /i "%~1"=="--setup" goto setup
if exist "%XDG_CONFIG_HOME%\opencode\opencode.json" goto launch
:setup
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1"
if errorlevel 1 exit /b 1
:launch
cd /d "%BUDDY_HOME%\work" || exit /b 1
set "PWD=%BUDDY_HOME%\work"
set "ERRORLEVEL="
set "BUDDY_CONTINUE_ARG="
set "RANDOM="
:sessionFile
set "BUDDY_SESSION_LIST=%TEMP%\buddy-sessions-%RANDOM%%RANDOM%.txt"
if exist "%BUDDY_SESSION_LIST%" goto sessionFile
"%BUDDY_HOME%\runtime\opencode.exe" session list --standalone >"%BUDDY_SESSION_LIST%" 2>nul
if %errorlevel% equ 0 (
    "%SystemRoot%\System32\findstr.exe" /b /c:"ses_" "%BUDDY_SESSION_LIST%" >nul && set "BUDDY_CONTINUE_ARG=--continue"
)
if exist "%BUDDY_SESSION_LIST%" del /q "%BUDDY_SESSION_LIST%"
"%BUDDY_HOME%\runtime\opencode.exe" "%BUDDY_HOME%\work" --standalone %BUDDY_CONTINUE_ARG%
exit /b %errorlevel%
:phone
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup.ps1" -PhoneOnly
if errorlevel 1 exit /b 1
exit /b 0
