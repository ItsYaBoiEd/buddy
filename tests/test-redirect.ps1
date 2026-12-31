$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$exe = $env:BUDDY_TEST_OPENCODE
if (-not $exe) {
    $relative = '.scratch\real install\runtime\opencode.exe'
    $exe = Join-Path $root $relative
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) {
        $common = git -C $root rev-parse --path-format=absolute --git-common-dir
        if ($LASTEXITCODE -eq 0) { $exe = Join-Path (Split-Path $common -Parent) $relative }
    }
}
if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw 'Set BUDDY_TEST_OPENCODE to the pinned opencode.exe.' }
& python -B (Join-Path $PSScriptRoot 'fixtures\guard-redirect-test.py') (Resolve-Path -LiteralPath $exe).Path
exit $LASTEXITCODE
