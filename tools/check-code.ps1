# Static checks shared by local development and GitHub Actions.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$app = Join-Path $root 'app'
$failed = $false

function Fail([string]$Message) {
    Write-Host "FAIL $Message"
    $script:failed = $true
}

# 1. PowerShell files must parse.
$psFiles = @(Get-ChildItem -LiteralPath (Join-Path $root 'app') -Filter *.ps1 -Recurse | Sort-Object FullName)
foreach ($file in $psFiles) {
    $tokens = $null
    $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$errors)
    if ($errors.Count) {
        Fail "$($file.FullName.Substring($root.Length + 1)) has PowerShell parse errors: $($errors[0].Message)"
    }
}
if (-not $failed) { Write-Host "PASS PowerShell syntax parsed ($($psFiles.Count) files)" }

# 2. Empty catch blocks hide failures; every catch must log or visibly report.
$emptyCatch = [regex]'catch\s*(\([^)]*\))?\s*\{\s*\}'
$emptyArrowCatch = [regex]'\.catch\(\s*(\([^)]*\)|[A-Za-z_$][\w$]*)\s*=>\s*\{\s*\}\s*\)'
$silent = @()
foreach ($file in @(Get-ChildItem -LiteralPath $app -Recurse -File | Where-Object { $_.Extension -in '.ps1', '.js' } | Sort-Object FullName)) {
    $text = [IO.File]::ReadAllText($file.FullName)
    if ($emptyCatch.IsMatch($text) -or $emptyArrowCatch.IsMatch($text)) {
        $silent += $file.FullName.Substring($root.Length + 1)
    }
}
if ($silent.Count) { Fail "silent catch blocks found in: $($silent -join ', ')" }
else { Write-Host 'PASS no silent empty catch blocks in app scripts or plugins' }

# 3. Keep PowerShell scripts focused and reviewable.
$maxLines = 500
foreach ($file in @(Get-ChildItem -LiteralPath $app -Filter *.ps1 -Recurse | Sort-Object FullName)) {
    $lines = (Get-Content -LiteralPath $file.FullName).Count
    if ($lines -gt $maxLines) { Fail "$($file.Name) has $lines lines (limit $maxLines); split it into smaller modules" }
}
if (-not $failed) { Write-Host "PASS PowerShell scripts are at most $maxLines lines each" }

# 4. JavaScript syntax when Node is available.
$node = Get-Command node -ErrorAction SilentlyContinue
if ($node) {
    $jsFiles = @(Get-ChildItem -LiteralPath $app -Filter *.js -Recurse | Sort-Object FullName)
    foreach ($file in $jsFiles) {
        $output = & $node.Source --check $file.FullName 2>&1
        if ($LASTEXITCODE -ne 0) { Fail "JavaScript syntax error in $($file.Name): $($output -join ' ')" }
    }
    if (-not $failed) { Write-Host "PASS JavaScript syntax checked ($($jsFiles.Count) files)" }
} else {
    Write-Host 'SKIP JavaScript syntax check (node not on PATH)'
}

# 5. CI workflow must exist (and, in the dev repo, be listed in the public export paths).
$ciPath = '.github/workflows/ci.yml'
$pathsFile = Join-Path $root 'tools\public-export.paths'
if (-not (Test-Path -LiteralPath (Join-Path $root $ciPath))) { Fail "$ciPath is missing" }
elseif ((Test-Path -LiteralPath $pathsFile) -and -not ((Get-Content -LiteralPath $pathsFile) -contains $ciPath)) { Fail "$ciPath is not listed in tools/public-export.paths" }
else { Write-Host 'PASS CI workflow is present and exported' }

if ($failed) { exit 1 }
Write-Host 'All code checks passed.'
exit 0
