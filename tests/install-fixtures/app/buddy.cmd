@echo off
setlocal
set "downloads=gone"
for /d %%D in ("%TEMP%\buddy-*") do set "downloads=present"
set "stage=gone"
for /d %%D in ("%BUDDY_HOME%\staging\*") do set "stage=present"
set "lock=released"
if exist "%BUDDY_HOME%\staging\install.lock" set "lock=present"
>>"%BUDDY_HOME%\launch-state.txt" echo downloads=%downloads% stage=%stage% lock=%lock%
echo launched>>"%BUDDY_HOME%\launch-marker.txt"
if defined BUDDY_TEST_LAUNCH_FAIL exit /b 1
exit /b 0
