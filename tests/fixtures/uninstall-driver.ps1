# Redirect shortcuts to test folders. All other operations use the test install.
param([string]$Script, [string]$Mode, [string]$ShortcutDir)
$env:BUDDY_TEST_SHORTCUT_DIR = $ShortcutDir
function Read-Host([string]$Prompt) {
    Write-Host "PROMPT $Prompt"
    if ($Mode -eq 'Decline') { return 'n' }
    if ($Mode -eq 'Default') { return '' }
    throw "Unexpected prompt: $Prompt"
}
switch ($Mode) {
    'Yes' { & $Script -Yes }
    'EraseChats' { & $Script -EraseChats }
    default { & $Script }
}
exit $LASTEXITCODE
