# Setup-Windows.bat hands on the installer's exit code (its "pause" used to make it always 0).
# The real setup is never started: each copy of the .bat has its one powershell.exe line replaced
# by "cmd.exe /c exit N" (by full path), and the copy is run with nothing typed at "pause".
# Usage: -Dir <work folder> -Bat <Setup-Windows.bat>
param([string]$Dir, [string]$Bat)
. "$PSScriptRoot\guard.ps1"
$refused = Initialize-Harness $Dir -NoPrograms
if ($refused) { "harness-refused=$refused"; return }
$cmd = Join-Path (Join-Path $env:SystemRoot 'System32') 'cmd.exe'
$text = [IO.File]::ReadAllText($Bat)
$lines = $text -split "`r?`n"
$idx = @(0..($lines.Count - 1) | Where-Object { $lines[$_] -like 'powershell.exe *install-windows.ps1*' })
"bat-one-powershell-line=" + ($idx.Count -eq 1)
if ($idx.Count -ne 1) { return }
foreach ($n in 0, 1, 7) {
    $copyDir = Join-Path $Dir "bat-$n"
    New-Item -ItemType Directory -Force -Path $copyDir | Out-Null
    $copy = @($lines)
    $copy[$idx[0]] = '"' + $cmd + '" /c exit ' + $n
    [IO.File]::WriteAllText("$copyDir\Setup-Windows.bat", ($copy -join "`r`n"), [Text.Encoding]::ASCII)
    # the file must still find install-windows.ps1 next to it
    [IO.File]::WriteAllText("$copyDir\install-windows.ps1", '# stand-in, never run', [Text.Encoding]::ASCII)
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $cmd
    $psi.Arguments = '/c ""' + $copyDir + '\Setup-Windows.bat""'
    $psi.UseShellExecute = $false; $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $p = [Diagnostics.Process]::Start($psi)
    $so = $p.StandardOutput.ReadToEndAsync(); $se = $p.StandardError.ReadToEndAsync()
    $p.StandardInput.Close()
    if (-not $p.WaitForExit(30000)) { try { $p.Kill() } catch { }; "bat-exit-$n=timeout"; continue }
    "bat-exit-$n=" + $p.ExitCode + " said-stopped=" + ($so.Result -like '*Setup stopped*')
}
