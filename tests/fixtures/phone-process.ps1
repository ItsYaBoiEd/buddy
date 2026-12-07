# Keep the production RunAs command line intact while launching the installed
# phone fixture as the test user. Never request elevation from a test.
function Start-Process([string]$FilePath, [string]$ArgumentList, [string]$Verb, [switch]$Wait, [switch]$PassThru, $ErrorAction) {
    $script = Join-Path $env:BUDDY_HOME 'app\phone.ps1'
    if ($FilePath -ine 'powershell.exe' -or $Verb -ne 'RunAs' -or -not $Wait -or -not $PassThru -or
        -not $ArgumentList.StartsWith("-NoProfile -ExecutionPolicy Bypass -File `"$script`" ")) { throw 'Unexpected elevation request.' }
    if ((Get-FileHash -LiteralPath $script).Hash -ne (Get-FileHash -LiteralPath (Join-Path $PSScriptRoot 'record-phone.ps1')).Hash) {
        throw 'Expected the test phone fixture.'
    }
    Microsoft.PowerShell.Management\Start-Process $FilePath -ArgumentList $ArgumentList -Wait -PassThru -NoNewWindow
}
