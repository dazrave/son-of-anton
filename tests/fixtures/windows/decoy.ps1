# Self-check of the safety rules: a decoy wt.exe and wsl.exe on the PATH this
# harness inherited are never found, and Assert-OnlyStandIns refuses a PATH or
# folder that would reach one. The decoys are copies of the stand-ins and are never run.
param([string]$Dir)
. "$PSScriptRoot\guard.ps1"
$decoy = Join-Path $env:TEMP ('soa-2n-decoy-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $decoy | Out-Null
try {
    foreach ($n in 'wsl.exe', 'wt.exe') { Copy-Item -LiteralPath "$Dir\stubs\$n" -Destination "$decoy\$n" }
    $env:PATH = "$decoy;$env:PATH"
    $r = Initialize-Harness $Dir
    "decoy-init=[" + $r + "]"
    "decoy-not-on-path=" + (-not ($env:PATH -like "*$decoy*"))
    $found = @(Get-Resolved 'wt.exe' $env:PATH $Dir)
    "decoy-wt-resolves-to-stand-in=" + ($found[0] -eq "$Dir\stubs\wt.exe")
    "decoy-wt-found-in-decoy=" + [bool]($found | Where-Object { $_ -like "$decoy*" })
    # a PATH that does put the decoy first is refused, for wsl and wt
    "refuse-decoy-path=" + (Assert-OnlyStandIns $Dir "$decoy;$Dir\stubs;$env:SystemRoot\System32" $Dir)
    # a decoy in the current folder is refused too (where.exe looks there first)
    "refuse-decoy-cwd=" + (Assert-OnlyStandIns $Dir "$Dir\stubs;$env:SystemRoot\System32" $decoy)
    # the no-terminal case refuses when any wt.exe can be found
    "refuse-wt-present=" + (Assert-OnlyStandIns $Dir "$Dir\stubs;$env:SystemRoot\System32" $Dir $true)
    # and the clean case is accepted
    "clean-accepted=[" + (Assert-OnlyStandIns $Dir "$Dir\stubs;$env:SystemRoot\System32" $Dir) + "]"
    # missing stand-ins and the real-wsl switch
    Rename-Item -LiteralPath "$Dir\stubs\wt.exe" -NewName 'wt.exe.hidden'
    "refuse-missing-stand-in=" + (Initialize-Harness $Dir)
    Rename-Item -LiteralPath "$Dir\stubs\wt.exe.hidden" -NewName 'wt.exe'
    "refuse-real-wsl-without-allow=" + (Initialize-Harness $Dir -RealWsl)
    "real-wsl-allowed-when-asked=[" + (Initialize-Harness $Dir -RealWsl -AllowReal) + "]"
    # a stand-in folder without the marker file is refused, and so is a missing one
    New-Item -ItemType Directory -Path "$decoy\nomarker" | Out-Null
    Copy-Item -LiteralPath "$Dir\stubs\wsl.exe" -Destination "$decoy\nomarker\wsl.exe"
    "refuse-no-marker=" + (Test-StandIn "$decoy\nomarker")
    "refuse-no-stubs-folder=" + (Test-StandIn "$decoy\absent")
    "stand-in-accepted=[" + (Test-StandIn "$Dir\stubs") + "]"
} finally { Remove-Item -LiteralPath $decoy -Recurse -Force -ErrorAction SilentlyContinue }
