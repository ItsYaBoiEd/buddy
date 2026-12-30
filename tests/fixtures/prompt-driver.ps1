param([string]$Script, [string]$AnswersFile, [Parameter(ValueFromRemainingArguments = $true)][string[]]$ExtraArgs)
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
if ($ExtraArgs -and $ExtraArgs.Count -gt 0) { & $Script @ExtraArgs } else { & $Script }
exit $LASTEXITCODE
