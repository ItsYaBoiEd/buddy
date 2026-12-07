param([switch]$On, [switch]$NewKey, [switch]$Off, [string]$Owner, [string]$PublicKeyFile, [string]$ResultFile, [string]$MessageFile)
$ErrorActionPreference = 'Stop'
$record = [ordered]@{
    action = if ($On) { 'On' } elseif ($NewKey) { 'NewKey' } else { 'Off' }
    owner = $Owner
    keyFile = $PublicKeyFile
    resultFile = $ResultFile
    messageFile = $MessageFile
    key = if ($PublicKeyFile) { [IO.File]::ReadAllText($PublicKeyFile) }
}
[IO.File]::AppendAllText("$Owner.calls", (ConvertTo-Json $record -Compress) + [Environment]::NewLine)
if ($MessageFile -and [IO.File]::Exists("$Owner.messages")) {
    [IO.File]::AppendAllText($MessageFile, [IO.File]::ReadAllText("$Owner.messages"))
}
if ([IO.File]::Exists("$Owner.fail")) { exit 1 }
$marker = Join-Path $Owner 'home\phone.json'
if ($Off) { [IO.File]::Delete($marker) } else {
    [IO.File]::WriteAllText($marker, '{}')
    [IO.File]::WriteAllText($ResultFile, '{"address":"192.0.2.17","port":22,"user":"buddyphone"}')
}
exit 0
