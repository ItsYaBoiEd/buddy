$argv = ConvertTo-Json -InputObject ([Environment]::GetCommandLineArgs()) -Compress
[IO.File]::AppendAllText($env:BUDDY_TEST_SETUP_LOG, $argv + [Environment]::NewLine)
if ($env:BUDDY_TEST_SETUP_FAIL) { exit 1 }
[IO.File]::WriteAllText((Join-Path $env:XDG_CONFIG_HOME 'opencode\opencode.json'), '{}')
exit 0
