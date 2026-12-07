param([string]$Script, [string]$AnswersFile, [switch]$PhoneOnly)
. (Join-Path $PSScriptRoot 'phone-process.ps1')
function Get-NetRoute { [pscustomobject]@{InterfaceIndex = 5; DestinationPrefix = '0.0.0.0/0'; RouteMetric = 0} }
function Get-NetIPInterface($AddressFamily) { [pscustomobject]@{InterfaceIndex = 5; InterfaceMetric = 10} }
function Get-NetIPAddress($InterfaceIndex) { [pscustomobject]@{AddressFamily = 'IPv4'; IPAddress = '192.0.2.18'; PrefixOrigin = 'Dhcp'} }
$answers = [Collections.Queue]::new()
foreach ($answer in (ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($AnswersFile)))) {
    $answers.Enqueue($answer)
}
function Read-Host([string]$Prompt, [switch]$AsSecureString) {
    if (-not $answers.Count) { throw "Unexpected prompt: $Prompt" }
    $value = $answers.Dequeue()
    Write-Host "PROMPT $Prompt"
    if ($AsSecureString) {
        Write-Host 'HIDDEN INPUT'
        if (-not $value) { return [Security.SecureString]::new() }
        return ConvertTo-SecureString $value -AsPlainText -Force
    }
    return $value
}
& $Script -PhoneOnly:$PhoneOnly
exit $LASTEXITCODE
