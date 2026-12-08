# OFF BY DEFAULT: runs only when the test script passes -AllowReal (it does so only
# when SOA_TEST_REAL_WSL=1 is set in the shell that runs the test). It starts the REAL wsl.exe
# (the one in the Windows folder) and so a real Ubuntu if it is stopped. What it
# runs there: `wsl -l -q`, one `bash -c printf` call, then nine `bash -l` login
# shells as the default Linux user (so that user's /etc/profile and ~/.profile
# run), each running a planted install.sh in this run's own Windows temp work
# folder, which only writes ran.txt beside itself; one call with a missing file;
# one `wslpath` call. Nothing is installed, removed or changed in Ubuntu or Windows
# except those ran.txt files. PATH is System32 only.
# Usage: -Dir <work folder> -Script <install-windows.ps1>
param([string]$Dir, [string]$Script, [switch]$AllowReal)
. "$PSScriptRoot\guard.ps1"
$refused = Initialize-Harness $Dir -RealWsl -AllowReal:$AllowReal
if ($refused) { "harness-refused=$refused"; return }
. $Script -NoRun -StateDir "$Dir\st-real"
$e = [string][char]0xE9
$list = Invoke-WslCapture @('-l', '-q')
if (-not (($list.Text -split "`n") | Where-Object { $_.Trim() -ieq 'Ubuntu' })) { "no-ubuntu=1"; return }
"ubuntu=1"
$r = Invoke-WslCapture @('-d', 'Ubuntu', '--exec', 'bash', '-c', 'printf "%s|" "a b" "$HOME" "q\"r"')
"cap-inner-quotes=" + ($r.Text -replace '/home/[^|]*', 'HOME')
$names = [ordered]@{
    accent = "caf${e}"; spaces = 'two words'; amp = 'A&B'; parens = 'Ann (Home)'; quote = "it's me"
    percent = '50%off'; mixed = "J${e}s${e} & (x) 'y' 100%"
    long = (('long-folder-name-number-{0:D2}' -f 1), ('long-folder-name-number-02'), ('long-folder-name-number-03'), ('long-folder-name-number-04') -join '\')
}
foreach ($k in $names.Keys) {
    $d = Join-Path (Join-Path $Dir 'real') $names[$k]
    New-Item -ItemType Directory -Force -Path $d | Out-Null
    [IO.File]::WriteAllText("$d\install.sh", "#!/bin/bash`nprintf 'ran %s' `"`$*`" > `"`$(dirname `"`$0`")/ran.txt`"`n", (New-Object Text.UTF8Encoding($false)))
    $code = Invoke-Native $script:WslProgram (Get-InstallerHandoffArgs "$d\install.sh")
    $ran = if (Test-Path -LiteralPath "$d\ran.txt") { [IO.File]::ReadAllText("$d\ran.txt") } else { 'NO-NOTE' }
    "real-$k=" + $code + " " + $ran + " pathlen=" + "$d\install.sh".Length
}
$code = Invoke-Native $script:WslProgram (Get-InstallerHandoffArgs "$Dir\real\does-not-exist\install.sh")
"real-missing=" + $code
# the way it was before: capture wslpath output and hand it back
$d = Join-Path (Join-Path $Dir 'real') "caf${e}"
$old = (Invoke-WslCapture @('-d', 'Ubuntu', '--exec', 'wslpath', '-u', "$d\install.sh")).Text
"old-style-roundtrip-intact=" + ($old.EndsWith("/caf${e}/install.sh"))
"console-codepage=" + [Console]::OutputEncoding.CodePage
