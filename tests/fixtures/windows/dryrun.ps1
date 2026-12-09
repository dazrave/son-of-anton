# The whole setup script in -DryRun mode, against the stand-in wsl.exe only. The
# stand-in is chosen INSIDE this process (the script's -TestStubDir, a parameter,
# never an environment variable), the administrator step refuses, and PATH is
# rebuilt by the guard. The stand-in's own call log is read afterwards, so "the
# stand-in answered" is proved from what it recorded.
# Usage: -Dir <work folder>   (install-windows.ps1 and the stubs folder are in it)
param([string]$Dir)
. "$PSScriptRoot\guard.ps1"
$refused = Initialize-Harness $Dir
if ($refused) { "dryrun-refused=$refused"; exit 98 }
$log = "$Dir\dry-stub.log"
Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
$env:SOA_STUB_LOG = $log
$global:LASTEXITCODE = 0
& "$Dir\install-windows.ps1" -DryRun -StateDir "$Dir\state" -ShortcutDir "$Dir\desk" -TestStubDir "$Dir\stubs"
$code = $global:LASTEXITCODE
$lines = if (Test-Path -LiteralPath $log) { @(Get-Content -LiteralPath $log -Encoding UTF8) } else { @() }
$exes = @($lines | Where-Object { $_ -like 'exe *' })
"stub-calls=" + $exes.Count
"stub-foreign-starts=" + @($exes | Where-Object { $_ -ne "exe $Dir\stubs\wsl.exe" }).Count
"stub-first-args=" + (($lines | Where-Object { $_ -like 'wsl[[]*' } | Select-Object -First 1))
"dryrun-exit=$code"
exit $code
