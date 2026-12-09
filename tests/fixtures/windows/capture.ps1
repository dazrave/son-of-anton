# What the setup script reads from wsl.exe and which wsl.exe it starts: stand-in
# wsl.exe only. Standard output is the only data; a warning on standard error (or
# a "wsl: ..." line on standard output) never reaches a parser; the one wsl.exe
# is the full path in the Windows folder, never found in the current folder; the
# administrator step refuses in test mode; a long wait prints "still working";
# shortcut names. Usage: -Dir <work folder> -Script <install-windows.ps1>
param([string]$Dir, [string]$Script)
. "$PSScriptRoot\guard.ps1"
$refused = Initialize-Harness $Dir
if ($refused) { "harness-refused=$refused"; return }
. $Script -NoRun -StateDir "$Dir\st-cap" -TestStubDir "$Dir\stubs"
$stub = "$Dir\stubs\wsl.exe"
# what test mode resolved to, so a failing run explains itself
"diag-stub-folder=[" + $script:StubFolder.Replace($Dir, 'DIR') + "]"
"diag-wsl-program=[" + $script:WslProgram.Replace($Dir, 'DIR') + "]"
$probeOut = "$Dir\decoy-cwd\wsl.exe"
$probeFull = try { [IO.Path]::GetFullPath($probeOut) } catch { 'unresolvable' }
$probeRoot = if ($script:StubFolder) { $script:StubFolder.TrimEnd('\') + '\' } else { '' }
"diag-outside-program=[" + $probeFull.Replace($Dir, 'DIR') + "] root=[" + $probeRoot.Replace($Dir, 'DIR') + "] inside=" + ($probeRoot -ne '' -and $probeFull.StartsWith($probeRoot, [StringComparison]::OrdinalIgnoreCase))
$log = "$Dir\cap.log"
$env:SOA_STUB_LOG = $log
$u8 = New-Object Text.UTF8Encoding($false)
$u16 = New-Object Text.UnicodeEncoding($false, $true)
$e = [string][char]0xE9
# print without accents: every character above 126 as \uXXXX
function Esc([string]$t) { return (($t.ToCharArray() | ForEach-Object { if ([int]$_ -gt 126) { '\u{0:x4}' -f [int]$_ } else { [string]$_ } }) -join '') }

# ---- one resolver, a full path ----
$real = Join-Path (Join-Path $env:SystemRoot 'System32') 'wsl.exe'
"resolver-full-path=" + [IO.Path]::IsPathRooted((Get-WslPath))
"resolver-is-windows-folder=" + ((Get-WslPath) -like "$env:SystemRoot\*\wsl.exe" -or (Get-WslPath) -eq '')
# test mode (-TestStubDir) points wsl.exe at the stand-in by itself, with no line in the harness
"test-mode-wsl-is-stand-in=" + ($script:WslProgram -eq "$Dir\stubs\wsl.exe")
# a folder without the marker file is refused, outright
try { & { . $Script -NoRun -StateDir "$Dir\st-cap-x" -TestStubDir $Dir }; "no-marker-refused=started" } catch { "no-marker-refused=" + $_.Exception.Message.Replace($Dir, 'DIR') }
# a wsl.exe or wt.exe planted through the environment changes nothing in a real (non-test) run:
# the variables are not read anywhere, so the program is still the one in the Windows folder
$env:SOA_WSL_EXE = "$Dir\decoy-cwd\wsl.exe"; $env:SOA_WT_EXE = "$Dir\decoy-cwd\wt.exe"
$realChoice = & { . $Script -NoRun -StateDir "$Dir\st-cap-y"; $script:WslProgram }
Remove-Item Env:SOA_WSL_EXE, Env:SOA_WT_EXE
"planted-env-ignored=" + ($realChoice -eq (Get-WslPath))
# the two checks above load the script into this same script scope, so load it again in test mode
. $Script -NoRun -StateDir "$Dir\st-cap" -TestStubDir "$Dir\stubs"
"test-mode-restored=" + ($script:StubFolder -eq "$Dir\stubs" -and $script:WslProgram -eq "$Dir\stubs\wsl.exe")
# a program outside the stand-in folder is refused in test mode, never started
# (test mode was switched on again just above)
$script:WslProgram = "$Dir\decoy-cwd\wsl.exe"
New-Item -ItemType Directory -Force -Path "$Dir\decoy-cwd" | Out-Null
Copy-Item -LiteralPath "$Dir\stubs\wsl.exe" -Destination "$Dir\decoy-cwd\wsl.exe" -Force
Remove-Item -LiteralPath "$Dir\cap.log" -ErrorAction SilentlyContinue
$env:SOA_STUB_LOG = "$Dir\cap.log"
$r0 = Invoke-WslCapture @('x')
"outside-stubs-refused=" + (($r0.Code -ne 0) -and ($r0.Err -like 'TEST MODE: refusing to start*'))
"outside-stubs-not-started=" + (-not (Test-Path -LiteralPath "$Dir\cap.log"))
try { $null = Start-Program "$Dir\decoy-cwd\wsl.exe" 'x' 'capture'; "outside-stubs-direct=started" } catch { "outside-stubs-direct=" + ($_.Exception.Message -like 'TEST MODE: refusing to start*') }
try { $null = Invoke-Native "$Dir\decoy-cwd\wsl.exe" @('x'); "outside-stubs-native=started" } catch { "outside-stubs-native=" + ($_.Exception.Message -like 'TEST MODE: refusing to start*') }
$script:WslProgram = "$Dir\stubs\wsl.exe"
$planted = "$Dir\decoy-cwd"
New-Item -ItemType Directory -Force -Path $planted | Out-Null
Copy-Item -LiteralPath $stub -Destination "$planted\wsl.exe" -Force
Push-Location $planted
try {
    "decoy-cwd-not-chosen=" + ((Get-WslPath) -ne "$planted\wsl.exe")
    "decoy-cwd-resolver-still-windows-folder=" + ((Get-WslPath) -like "$env:SystemRoot\*")
    $script:WslProgram = $stub
    Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
    $null = Invoke-WslCapture @('x')
    $exe = @(Get-Content -LiteralPath $log -Encoding UTF8 | Where-Object { $_ -like 'exe *' })[0]
    "decoy-cwd-started=" + $exe.Replace($Dir, 'DIR')
} finally { Pop-Location }
"missing-wsl-says-so=" + (& { $script:WslProgram = ''; (Invoke-WslCapture @('x')).Err })
$script:WslProgram = $stub

# ---- no administrator prompt in test mode ----
Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
try { $null = Start-ElevatedWsl; "elevate-in-test-mode=asked" } catch { "elevate-in-test-mode=" + $_.Exception.Message }
"elevate-started-nothing=" + (-not (Test-Path -LiteralPath $log))

# ---- only standard output is data ----
$warn = 'wsl: A localhost proxy configuration was detected but not mirrored into WSL. WSL in NAT mode does not support localhost proxies.'
function Answer([string]$StdOut, $OutEnc, $ErrText, $ErrEnc, [int]$Code = 0) {
    [IO.File]::WriteAllBytes("$Dir\cap-out.bin", $OutEnc.GetBytes($StdOut))
    $env:SOA_STUB_OUT = "$Dir\cap-out.bin"
    if ($null -ne $ErrText) { [IO.File]::WriteAllBytes("$Dir\cap-err.bin", $ErrEnc.GetBytes($ErrText)); $env:SOA_STUB_ERR = "$Dir\cap-err.bin" } else { Remove-Item Env:SOA_STUB_ERR -ErrorAction SilentlyContinue }
    $env:SOA_STUB_CODE = [string]$Code
}
foreach ($enc in @(@('utf16', $u16), @('utf8', $u8))) {
    $t = $enc[0]; $errEnc = $enc[1]
    Answer "testuser`n" $u8 $warn $errEnc
    "capture-user-$t=[" + (Get-LinuxUser) + "]"
    Answer "4242`n" $u8 $warn $errEnc
    "capture-uid-$t=[" + (Get-LinuxUserId) + "]"
    Answer ([Convert]::ToBase64String($u8.GetBytes("[user]`ndefault=sam`n"))) $u8 $warn $errEnc
    "capture-conf-$t=[" + ((Read-WslConf) -replace "`n", '|') + "]"
    Answer "BRAIN_NAME=My Brain`n" $u8 $warn $errEnc
    "capture-brain-$t=[" + (Get-BrainName) + "]"
}
# the same warning arriving on standard output, in front of the answer
Answer ($warn + "`ntestuser`n") $u8 $null $null
"capture-user-warning-on-stdout=[" + (Get-LinuxUser) + "]"
Answer ($warn + "`n4242`n") $u8 $null $null
"capture-uid-warning-on-stdout=[" + (Get-LinuxUserId) + "]"
# a failure's own words come from standard error, for the message
Answer '' $u8 'The distribution could not be started.' $u16 1
$null = Invoke-WslCapture @('-d', 'Ubuntu', '--exec', 'id', '-un')
"capture-note-from-stderr=" + (Get-WslNote)
Remove-Item Env:SOA_STUB_OUT, Env:SOA_STUB_ERR, Env:SOA_STUB_CODE -ErrorAction SilentlyContinue

# ---- a long wait says it is still working, and is stopped in the end ----
$script:WslPatienceMs = 300; $script:WslTimeoutMs = 5000; $script:StillWorking = 0
$env:SOA_STUB_SLEEP = '1300'
$r = Invoke-WslCapture @('x')
"wait-code=" + $r.Code
"wait-said-still-working=" + ($script:StillWorking -ge 2)
$script:WslPatienceMs = 200; $script:WslTimeoutMs = 600; $env:SOA_STUB_SLEEP = '4000'
$sw = [Diagnostics.Stopwatch]::StartNew()
$r = Invoke-WslCapture @('x')
"timeout-code=" + $r.Code + " quick=" + ($sw.Elapsed.TotalSeconds -lt 3.5) + " says=" + $r.Err
Remove-Item Env:SOA_STUB_SLEEP

# ---- shortcut names ----
foreach ($raw in @("Zo$e Brain", 'CON', 'nul.txt', 'Com1', 'COM10', 'a/b:c*d?e', 'Name. ', '', 'Aux', ('x' * 120))) {
    "name[" + (Esc $raw).Replace('x' * 120, 'x120') + "]=" + (Esc (ConvertTo-ShortcutName $raw)).Replace('x' * 80, 'x80')
}
"batch-name-accent=" + (Esc (ConvertTo-BatchName "Zo$e Brain"))
"batch-name-accent-only=" + (Esc (ConvertTo-BatchName ([string][char]0x00E9 + [char]0x00E8)))
Answer "BRAIN_NAME=Zo$e Brain`n" $u8 $null $null
"brain-shortcut-keeps-accent=" + ((Get-BrainName) -eq "Zo$e Brain")
Remove-Item Env:SOA_STUB_OUT, Env:SOA_STUB_CODE -ErrorAction SilentlyContinue
