# Says whether <work>\stubs holds the stand-in wsl.exe (with its marker file) and
# whether it answers the self-identifying probe. Starts only that stand-in.
# Usage: -Dir <work folder>
param([string]$Dir)
. "$PSScriptRoot\guard.ps1"
$why = Test-StandIn (Join-Path $Dir 'stubs')
if ($why) { "stand-in=$why" } else { "stand-in=ok" }
