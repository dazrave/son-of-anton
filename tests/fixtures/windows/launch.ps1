# launch.bat under folder names that cmd and Windows Terminal treat specially,
# with stand-in wt.exe and wsl.exe (the stand-in wt.exe starts the command line
# the way the real one does, in the -d folder; checked by hand against the real
# one for these names). The shipped launch.bat has fixed full paths and reads nothing
# from the environment, so each case runs a COPY in which the two "set" lines for
# wsl.exe and wt.exe name the stand-ins (the copy step fails the case if a line is not
# found). A planted SOA_WSL_EXE/SOA_WT_EXE in the environment is passed to every
# run to show it changes nothing. PATH is <work>\stubs;System32 only, so no real
# wt.exe or wsl.exe is reachable. Programs this harness starts: cmd.exe and where.exe, both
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

$lineWsl = 'set "SOA_WSL_EXE=%SystemRoot%\System32\wsl.exe"'
$lineWt = 'set "SOA_WT_EXE=%LOCALAPPDATA%\Microsoft\WindowsApps\wt.exe"'
# Write the launcher copy for one case; the two set lines are swapped for the stand-ins.
# Returns $true when both lines were found (the old launcher has none, and runs as it is).
function New-LauncherCopy([string]$DestFolder, [string]$WtExe) {
    $text = [IO.File]::ReadAllText($Launch)
    $found = $text.Contains($lineWsl) -and $text.Contains($lineWt)
    if ($found) {
        $text = $text.Replace($lineWsl, 'set "SOA_WSL_EXE=' + "$Dir\stubs\wsl.exe" + '"').Replace($lineWt, 'set "SOA_WT_EXE=' + $WtExe + '"')
    }
    [IO.File]::WriteAllText("$DestFolder\launch.bat", $text, [Text.Encoding]::ASCII)
    return $found
}
function Start-Launcher([string]$Folder, [string]$Log, [string]$Path, [string]$PlantedDir) {
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $cmd
    $psi.Arguments = '/c ""' + $Folder + '\launch.bat""'
    $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.EnvironmentVariables['PATH'] = $Path
    $psi.EnvironmentVariables['SOA_STUB_LOG'] = $Log
    # planted on purpose: the launcher must ignore these
    $psi.EnvironmentVariables['SOA_WSL_EXE'] = "$PlantedDir\wsl.exe"
    $psi.EnvironmentVariables['SOA_WT_EXE'] = "$PlantedDir\wt.exe"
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
    $subbed = New-LauncherCopy $d "$Dir\stubs\wt.exe"
    "launch-$Tag-$k-substituted=$subbed"
    [IO.File]::WriteAllText("$d\brain-name.txt", "Son of Anton`r`n")
    $log = "$Dir\launch-$Tag-$k.log"; Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
    $why = Assert-OnlyStandIns $Dir $path $d
    if ($why) { "launch-$Tag-$k=$why"; continue }
    $decoyDir = "$Dir\env-decoy"; New-Item -ItemType Directory -Force -Path $decoyDir | Out-Null
    Start-Launcher $d $log $path $decoyDir
    "launch-$Tag-$k=" + (Wait-ForWsl $log)
    $logLines = if (Test-Path -LiteralPath $log) { @(Get-Content -LiteralPath $log -Encoding UTF8) } else { @() }
    "launch-$Tag-$k-wt-used=" + [bool]($logLines -match '^wt ')
    # the form Windows Terminal is given: -d "<folder>" (a ; written \;) and "<cmd>" /c launch.bat by plain name
    $wtLine = @($logLines | Where-Object { $_ -like 'wt *' })[0]
    $expectDir = '-d "' + (($d + '\.') -replace ';', '\;') + '"'
    "launch-$Tag-$k-wt-cmdline-form=" + ([bool]$wtLine -and $wtLine.Contains($expectDir) -and $wtLine.EndsWith(' /c launch.bat'))
    # what the runner would show if the old launcher does not find the stand-in Terminal
    "launch-$Tag-$k-diag=where[" + ((Get-Resolved 'wt.exe' $path $d) -join ';').Replace($Dir, 'DIR') + "] log[" + (($logLines | ForEach-Object { if ($_.Length -gt 90) { $_.Substring(0, 90) } else { $_ } }) -join ' / ').Replace($Dir, 'DIR') + "]"
}
# a planted wt.exe and wsl.exe in the launcher's own folder are never started
$d = Join-Path (Join-Path $Dir "launch-$Tag") 'planted'
New-Item -ItemType Directory -Force -Path $d | Out-Null
[void](New-LauncherCopy $d "$Dir\stubs\wt.exe")
$plantLog = "$Dir\launch-$Tag-planted-ran.log"; Remove-Item -LiteralPath $plantLog -ErrorAction SilentlyContinue
foreach ($n in 'wsl.exe', 'wt.exe') { Copy-Item -LiteralPath "$Dir\stubs\$n" -Destination "$d\$n" }
$log = "$Dir\launch-$Tag-planted.log"; Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
Start-Launcher $d $log $path $d
$reached = Wait-ForWsl $log
$lines = if (Test-Path -LiteralPath $log) { @(Get-Content -LiteralPath $log -Encoding UTF8) } else { @() }
"launch-$Tag-planted-never-started=" + (-not [bool]($lines | Where-Object { $_ -like "*$d\wt.exe*" -or $_ -like "exe $d\wsl.exe*" }))
"launch-$Tag-planted-stand-in-was-started=" + [bool]($lines | Where-Object { $_ -like "exe $Dir\stubs\wsl.exe*" })
"launch-$Tag-planted-reached=" + $reached

# without Windows Terminal at all: a plain console, straight to wsl.exe
$d = Join-Path (Join-Path $Dir "launch-$Tag") 'A&B (plain)'
New-Item -ItemType Directory -Force -Path $d | Out-Null
[void](New-LauncherCopy $d "$Dir\stubs\absent-wt.exe")
$log = "$Dir\launch-$Tag-nowt.log"; Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
$empty = "$Dir\no-wt-bin"; New-Item -ItemType Directory -Force -Path $empty | Out-Null
Copy-Item -LiteralPath "$Dir\stubs\wsl.exe" -Destination $empty -Force
$nowtPath = "$empty;$sys"
$why = Assert-OnlyStandIns $Dir $nowtPath $d $true
if ($why) { "launch-$Tag-nowt=$why"; return }
Start-Launcher $d $log $nowtPath $d
"launch-$Tag-nowt=" + ((Test-Path -LiteralPath $log) -and [bool](@(Get-Content -LiteralPath $log -Encoding UTF8) -match '^wsl\[-d\]\[Ubuntu\]'))
