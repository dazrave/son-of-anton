# launch.bat under folder names that cmd and Windows Terminal treat specially,
# with stand-in wt.exe and wsl.exe (the stand-in wt.exe starts the command line
# the way the real one does, in the -d folder; checked by hand against the real
# one for these names). The launcher is told the stand-ins by SOA_WT_EXE and
# SOA_WSL_EXE, and PATH is <work>\stubs;System32 only, so no real wt.exe or
# wsl.exe is reachable. Programs this harness starts: cmd.exe and where.exe, both
# by full path in the Windows folder, and the stand-ins.
# Usage: -Dir <work folder> -Launch <launch.bat> -Tag <label>
param([string]$Dir, [string]$Launch, [string]$Tag)
. "$PSScriptRoot\guard.ps1"
$refused = Initialize-Harness $Dir
if ($refused) { "launch-guard=$refused"; return }
$sys = Join-Path $env:SystemRoot 'System32'
$cmd = Join-Path $sys 'cmd.exe'
$e = [string][char]0xE9
$names = [ordered]@{
    plain = 'plain dir'; parens = 'Ann (Home)'; amp = 'A&B'; quote = "it's"; percent = '50%off'
    accent = "caf$e"; mixed = 'x (a) & (b)'; semi = 'semi;colon'; semimix = 'a;b (c) & d;e'
    bang = 'bang!'; caret = 'care^t'; bangcaret = 'a!b^c (d)'
}

function Start-Launcher([string]$Folder, [string]$Log, [string]$Path, [string]$WtExe) {
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $cmd
    $psi.Arguments = '/c ""' + $Folder + '\launch.bat""'
    $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.EnvironmentVariables['PATH'] = $Path
    $psi.EnvironmentVariables['SOA_STUB_LOG'] = $Log
    $psi.EnvironmentVariables['SOA_WSL_EXE'] = "$Dir\stubs\wsl.exe"
    $psi.EnvironmentVariables['SOA_WT_EXE'] = $WtExe
    [void]$psi.EnvironmentVariables.Remove('WT_SESSION'); [void]$psi.EnvironmentVariables.Remove('SOA_PLAIN')
    $p = [Diagnostics.Process]::Start($psi)
    $so = $p.StandardOutput.ReadToEndAsync(); $se = $p.StandardError.ReadToEndAsync()
    [void]$p.WaitForExit(20000)
}
function Wait-ForWsl([string]$Log) {
    # the Terminal opens a tab and the first window ends at once, so wait for the wsl line
    for ($i = 0; $i -lt 40; $i++) {
        if ((Test-Path -LiteralPath $Log) -and [bool](@(Get-Content -LiteralPath $Log -Encoding UTF8) -match '^wsl\[-d\]\[Ubuntu\]\[--exec\]\[bash\]\[-lic\]\[exec soa\]$')) { return $true }
        Start-Sleep -Milliseconds 250
    }
    return $false
}

$path = "$Dir\stubs;$sys"
foreach ($k in $names.Keys) {
    $d = Join-Path (Join-Path $Dir "launch-$Tag") $names[$k]
    New-Item -ItemType Directory -Force -Path $d | Out-Null
    Copy-Item -LiteralPath $Launch -Destination "$d\launch.bat" -Force
    [IO.File]::WriteAllText("$d\brain-name.txt", "Son of Anton`r`n")
    $log = "$Dir\launch-$Tag-$k.log"; Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
    $why = Assert-OnlyStandIns $Dir $path $d
    if ($why) { "launch-$Tag-$k=$why"; continue }
    Start-Launcher $d $log $path "$Dir\stubs\wt.exe"
    "launch-$Tag-$k=" + (Wait-ForWsl $log)
    "launch-$Tag-$k-wt-used=" + ((Test-Path -LiteralPath $log) -and [bool](@(Get-Content -LiteralPath $log -Encoding UTF8) -match '^wt '))
}
# a planted wt.exe and wsl.exe in the launcher's own folder are never started
$d = Join-Path (Join-Path $Dir "launch-$Tag") 'planted'
New-Item -ItemType Directory -Force -Path $d | Out-Null
Copy-Item -LiteralPath $Launch -Destination "$d\launch.bat" -Force
$plantLog = "$Dir\launch-$Tag-planted-ran.log"; Remove-Item -LiteralPath $plantLog -ErrorAction SilentlyContinue
foreach ($n in 'wsl.exe', 'wt.exe') { Copy-Item -LiteralPath "$Dir\stubs\$n" -Destination "$d\$n" }
$log = "$Dir\launch-$Tag-planted.log"; Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
Start-Launcher $d $log $path "$Dir\stubs\wt.exe"
$reached = Wait-ForWsl $log
$lines = if (Test-Path -LiteralPath $log) { @(Get-Content -LiteralPath $log -Encoding UTF8) } else { @() }
"launch-$Tag-planted-never-started=" + (-not [bool]($lines | Where-Object { $_ -like "*$d\wt.exe*" -or $_ -like "exe $d\wsl.exe*" }))
"launch-$Tag-planted-stand-in-was-started=" + [bool]($lines | Where-Object { $_ -like "exe $Dir\stubs\wsl.exe*" })
"launch-$Tag-planted-reached=" + $reached

# without Windows Terminal at all: a plain console, straight to wsl.exe
$d = Join-Path (Join-Path $Dir "launch-$Tag") 'A&B (plain)'
New-Item -ItemType Directory -Force -Path $d | Out-Null
Copy-Item -LiteralPath $Launch -Destination "$d\launch.bat" -Force
$log = "$Dir\launch-$Tag-nowt.log"; Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
$empty = "$Dir\no-wt-bin"; New-Item -ItemType Directory -Force -Path $empty | Out-Null
Copy-Item -LiteralPath "$Dir\stubs\wsl.exe" -Destination $empty -Force
$nowtPath = "$empty;$sys"
$why = Assert-OnlyStandIns $Dir $nowtPath $d $true
if ($why) { "launch-$Tag-nowt=$why"; return }
Start-Launcher $d $log $nowtPath "$Dir\stubs\absent-wt.exe"
"launch-$Tag-nowt=" + ((Test-Path -LiteralPath $log) -and [bool](@(Get-Content -LiteralPath $log -Encoding UTF8) -match '^wsl\[-d\]\[Ubuntu\]'))
