# Redirect only the two actual shell shortcut paths to test files. All other
# operations, including the script's handoff to home\tmp, use the test install.
param([string]$Script, [string]$Mode, [string]$ShortcutDir)
$mapped = @{}
foreach ($name in 'DesktopDirectory', 'Programs') {
    $folder = [Environment]::GetFolderPath($name)
    if (-not $folder) { throw "Missing Windows special folder: $name" }
    $mapped[(Join-Path $folder 'buddy.lnk')] = Join-Path $ShortcutDir "$name.lnk"
    $mapped[(Join-Path $folder 'Phone buddy.lnk')] = Join-Path $ShortcutDir "$name-phone.lnk"
}
function Test-Path([string]$LiteralPath, [string]$PathType) {
    if ($mapped.ContainsKey($LiteralPath)) { $PSBoundParameters['LiteralPath'] = $mapped[$LiteralPath] }
    Microsoft.PowerShell.Management\Test-Path @PSBoundParameters -ErrorAction Stop
}
function Remove-Item([string]$LiteralPath, [switch]$Force) {
    if ($mapped.ContainsKey($LiteralPath)) {
        if ([IO.Path]::GetDirectoryName($MyInvocation.ScriptName) -ine (Join-Path $env:BUDDY_HOME 'home\tmp')) {
            throw 'Shortcut removal did not run from the temporary script copy.'
        }
        $PSBoundParameters['LiteralPath'] = $mapped[$LiteralPath]
    }
    Microsoft.PowerShell.Management\Remove-Item @PSBoundParameters -ErrorAction Stop
}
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
