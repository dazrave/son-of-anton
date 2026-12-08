# What a real Windows 11 VM run showed that a plain stand-in missed (VM-RUN-1), with the stand-in
# wsl.exe taught to behave the same way: its messages and exit codes before and after install,
# no /usr/sbin on the --exec PATH, and WSL answering "fine" while a restart is still pending.
# Stand-in programs only (the guard rebuilds PATH). Temporary folders it makes are removed.
# Usage: -Dir <work folder> -Script <install-windows.ps1>
param([string]$Dir, [string]$Script)
. "$PSScriptRoot\guard.ps1"
$refused = Initialize-Harness $Dir
if ($refused) { "harness-refused=$refused"; return }
. $Script -NoRun -StateDir "$Dir\st-vm" -TestStubDir "$Dir\stubs"
$stub = "$Dir\stubs\wsl.exe"
$log = "$Dir\vm.log"
$env:SOA_STUB_LOG = $log
$guidTag = [guid]::NewGuid().ToString('N').Substring(0, 8)
$safeRoot = Join-Path $env:SystemDrive "soa-2n-vm-$guidTag"
$script:SafeTempBase = Join-Path $safeRoot 'SonOfAnton'
$origTemp = $env:TEMP; $origTmp = $env:TMP
function Msg([scriptblock]$Block) { try { & $Block } catch { return $_.Exception.Message } }
function Reset-Log { Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue }

# ---- baseline: what the real wsl.exe says and returns ----
$env:SOA_STUB_MODE = 'not-installed'
$r = Invoke-WslCapture @('--status')
"base-notinst-status-code=" + $r.Code
"base-notinst-text-empty=" + ($r.Text -eq '')
"base-notinst-err-is-readable-utf16=" + ($r.Err -like '*is not installed*')
"base-notinst-list-code=" + (Invoke-WslCapture @('-l', '-q')).Code
"base-notinst-ready=" + (Test-WslReady)
$env:SOA_STUB_MODE = 'unable-to-start'
$r = Invoke-WslCapture @('--status')
"base-unable-status-code=" + $r.Code
"base-unable-says=" + ($r.Text -like '*unable to start*')
"base-unable-list-v-code=" + (Invoke-WslCapture @('-l', '-v')).Code
"base-unable-looks-ready=" + (Test-WslReady)
$r = Invoke-WslCapture @('-d', 'Ubuntu', '--exec', '/bin/true')
"base-unable-distro-code=" + $r.Code + " names-the-error=" + ($r.Err -like '*WSL_E_DISTRO_NOT_FOUND*')
Remove-Item Env:SOA_STUB_MODE

# ---- V2: programs in /usr/sbin are run by full path ----
Reset-Log
"v2-bare-adduser-fails=" + (-not (Invoke-AsRoot @('adduser', 'x')))
"v2-bare-usermod-fails=" + (-not (Invoke-AsRoot @('usermod', '-aG', 'sudo', 'x')))
"v2-full-adduser-works=" + (Invoke-AsRoot @('/usr/sbin/adduser', 'x'))
function Read-LinuxUserName { return 'zed' }
function Test-LinuxAccount([string]$Name) { return $false }
function Test-LinuxPassword([string]$Name) { return $true }
function Write-WslConf([string]$Name) { return $true }
function Confirm-LinuxUserReady([string]$Name) { return $true }
Reset-Log
$made = Msg { New-LinuxUser }
"v2-new-user=" + $made
$lines = if (Test-Path -LiteralPath $log) { @(Get-Content -LiteralPath $log -Encoding UTF8) } else { @() }
"v2-adduser-by-full-path=" + [bool]($lines -contains 'wsl[-d][Ubuntu][-u][root][--exec][/usr/sbin/adduser][--disabled-password][--gecos][zed][zed]')
"v2-usermod-by-full-path=" + [bool]($lines -contains 'wsl[-d][Ubuntu][-u][root][--exec][/usr/sbin/usermod][-aG][sudo][zed]')

# ---- V3: WSL answering "fine" is not proof; a restart is always asked for after the switch-on ----
$script:boot = 'cim:2026-01-01T10:00:00.0000000Z'
function Get-BootStamp { return $script:boot }
function New-State { Remove-Item -LiteralPath $StateDir -Recurse -Force -ErrorAction SilentlyContinue; $script:boot = 'cim:2026-01-01T10:00:00.0000000Z' }
function Confirm-Step([string]$Question, [bool]$Default = $true) { return $true }
function Stop-ForRestart { Save-RestartMarker; throw 'RESTART' }
$script:elev = 0
function Start-ElevatedWsl { $script:elev++; $env:SOA_STUB_MODE = 'unable-to-start'; return 0 }
function Run-Feature {
    try { Assert-NoPendingRestart; Invoke-WslFeature | Out-Null; return 'continued' }
    catch { if ($_.Exception.Message -eq 'RESTART') { return 'restart' } else { return $_.Exception.Message } }
}
New-State; $env:SOA_STUB_MODE = 'not-installed'
"v3-after-switch-on=" + (Run-Feature) + " elevated=" + $script:elev
"v3-status-now-says-ready=" + (Test-WslReady)
"v3-restart-marker-saved=" + [bool](Get-Saved)['restart-after']
"v3-feature-marker-saved=" + [bool](Get-Saved)['feature-on']
"v3-rerun-same-boot=" + (Run-Feature) + " elevated=" + $script:elev
$script:boot = 'cim:2026-02-01T10:00:00.0000000Z'
"v3-after-restart=" + (Run-Feature) + " elevated=" + $script:elev
"v3-after-restart-marker-cleared=[" + (Get-Saved)['restart-after'] + "]"
Remove-Item Env:SOA_STUB_MODE
# the Ubuntu step failing in the boot of the switch-on is "needs a restart", never a raw error
$script:natives = @()
function Invoke-Native([string]$Program, [string[]]$ProgramArgs) { $script:natives += ($ProgramArgs -join ' '); return -1 }
function Run-Ubuntu {
    try { Invoke-UbuntuInstall | Out-Null; return 'continued' }
    catch { if ($_.Exception.Message -eq 'RESTART') { return 'restart' } else { return $_.Exception.Message } }
}
$env:SOA_STUB_MODE = 'unable-to-start'
New-State; Save-Value 'feature-on' $script:boot
"v3-ubuntu-same-boot=" + (Run-Ubuntu) + " marker-saved=" + [bool](Get-Saved)['restart-after']
New-State; Save-Value 'feature-on' ('after:' + $script:boot)
"v3-ubuntu-after-restart=" + (Run-Ubuntu)
New-State; Save-Value 'feature-on' 'cim:2025-12-01T10:00:00.0000000Z'
"v3-ubuntu-later-boot=" + (Run-Ubuntu)
New-State
"v3-ubuntu-no-marker=" + (Run-Ubuntu)
Remove-Item Env:SOA_STUB_MODE

# ---- V1: a space in the temp folder; a private folder without one; a time limit ----
"v1-space-detected=" + (Test-HasSpace 'C:\Users\jose cafe\AppData\Local\Temp') + " plain=" + (Test-HasSpace 'C:\Temp')
$env:TEMP = 'C:\Temp'; $env:TMP = 'C:\Temp'
"v1-no-space-left-alone=" + (Invoke-WithSafeTemp { $env:TEMP })
$spaced = Join-Path $Dir 'a b\Temp'
$env:TEMP = $spaced; $env:TMP = $spaced
$seen = @(Invoke-WithSafeTemp {
    $t = $env:TEMP
    $it = Get-Item -LiteralPath $t -Force
    "$t|$env:TMP|link=" + [bool]($it.Attributes -band [IO.FileAttributes]::ReparsePoint) + "|protected=" + (Get-Acl -LiteralPath $t).AreAccessRulesProtected
})
$parts = ($seen[$seen.Count - 1]) -split '\|'
"v1-private-folder-under-base=" + $parts[0].StartsWith((Join-Path $script:SafeTempBase 'tmp'), [StringComparison]::OrdinalIgnoreCase)
"v1-private-folder-no-space=" + (-not (Test-HasSpace $parts[0]))
"v1-tmp-too=" + ($parts[0] -eq $parts[1])
"v1-not-a-link=" + $parts[2] + " acl-protected=" + $parts[3]
"v1-env-restored=" + ($env:TEMP -eq $spaced -and $env:TMP -eq $spaced)
"v1-folder-removed=" + (@(Get-ChildItem -LiteralPath (Join-Path $script:SafeTempBase 'tmp') -ErrorAction SilentlyContinue).Count -eq 0)
$boom = Msg { Invoke-WithSafeTemp { throw 'boom' } }
"v1-failing-step=" + $boom + " env-restored=" + ($env:TEMP -eq $spaced) + " left=" + @(Get-ChildItem -LiteralPath (Join-Path $script:SafeTempBase 'tmp') -ErrorAction SilentlyContinue).Count
# a pre-planted link where our folder should be is refused
$other = Join-Path $safeRoot 'elsewhere'; New-Item -ItemType Directory -Force -Path $other | Out-Null
$script:SafeTempBase = Join-Path $safeRoot 'planted\SonOfAnton'
New-Item -ItemType Directory -Force -Path (Join-Path $safeRoot 'planted') | Out-Null
New-Item -ItemType Junction -Path $script:SafeTempBase -Target $other | Out-Null
$refusal = Msg { Invoke-WithSafeTemp { 'ran' } }
"v1-planted-link-refused=" + ($refusal -like 'STOP: *could not make a safe temporary folder*')
"v1-nothing-made-in-link-target=" + (@(Get-ChildItem -LiteralPath $other -Force -ErrorAction SilentlyContinue).Count -eq 0)
$env:TEMP = $origTemp; $env:TMP = $origTmp
# the time limit stops OUR process object and says so plainly
$env:SOA_STUB_SLEEP = '8000'
$p = Start-Program $stub 'x' 'capture'
$said = Msg { Wait-ForOurProcess $p 700 'switch WSL on' }
"v1-limit-message=" + $said.Replace('STOP: ', '')
Start-Sleep -Milliseconds 800
"v1-our-process-stopped=" + $p.HasExited
Remove-Item Env:SOA_STUB_SLEEP
$p2 = Start-Program $stub 'x' 'capture'
"v1-quick-step-fine=" + [string](Msg { Wait-ForOurProcess $p2 20000 'switch WSL on'; 'ok' })
Remove-Item -LiteralPath $safeRoot -Recurse -Force -ErrorAction SilentlyContinue
"v1-test-folders-removed=" + (-not (Test-Path -LiteralPath $safeRoot))

# ---- V4: a read-only progress file is a plain message, nothing half done ----
New-State; Save-Value 'a' '1'
(Get-Item -LiteralPath $StateFile).IsReadOnly = $true
$why = Msg { Save-Value 'a' '2' }
(Get-Item -LiteralPath $StateFile).IsReadOnly = $false
"v4-message=" + $why.Substring(0, [Math]::Min(60, $why.Length))
"v4-no-dotnet-text=" + (-not ($why -like '*Exception calling*'))
"v4-names-the-file=" + ($why -like "*$StateFile*")
"v4-state-unchanged=" + ((Get-Saved)['a'] -eq '1')
"v4-no-temp-left=" + (@(Get-ChildItem -LiteralPath $StateDir -Filter '*.tmp' -ErrorAction SilentlyContinue).Count -eq 0)
