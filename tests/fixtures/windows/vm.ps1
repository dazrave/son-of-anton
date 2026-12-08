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

# ---- programs in /usr/sbin are run by full path ----
Reset-Log
"sbin-bare-adduser-fails=" + (-not (Invoke-AsRoot @('adduser', 'x')))
"sbin-bare-usermod-fails=" + (-not (Invoke-AsRoot @('usermod', '-aG', 'sudo', 'x')))
"sbin-full-adduser-works=" + (Invoke-AsRoot @('/usr/sbin/adduser', 'x'))
function Read-LinuxUserName { return 'zed' }
function Test-LinuxAccount([string]$Name) { return $false }
function Test-LinuxPassword([string]$Name) { return $true }
function Write-WslConf([string]$Name) { return $true }
function Confirm-LinuxUserReady([string]$Name) { return $true }
Reset-Log
$made = Msg { New-LinuxUser }
"sbin-new-user=" + $made
$lines = if (Test-Path -LiteralPath $log) { @(Get-Content -LiteralPath $log -Encoding UTF8) } else { @() }
"sbin-adduser-by-full-path=" + [bool]($lines -contains 'wsl[-d][Ubuntu][-u][root][--exec][/usr/sbin/adduser][--disabled-password][--gecos][zed][zed]')
"sbin-usermod-by-full-path=" + [bool]($lines -contains 'wsl[-d][Ubuntu][-u][root][--exec][/usr/sbin/usermod][-aG][sudo][zed]')

# ---- WSL answering "fine" is not proof; a restart is always asked for after the switch-on ----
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
"restart-after-switch-on-after-switch-on=" + (Run-Feature) + " elevated=" + $script:elev
"restart-after-switch-on-status-now-says-ready=" + (Test-WslReady)
"restart-after-switch-on-restart-marker-saved=" + [bool](Get-Saved)['restart-after']
"restart-after-switch-on-feature-marker-saved=" + [bool](Get-Saved)['feature-on']
"restart-after-switch-on-rerun-same-boot=" + (Run-Feature) + " elevated=" + $script:elev
$script:boot = 'cim:2026-02-01T10:00:00.0000000Z'
"restart-after-switch-on-after-restart=" + (Run-Feature) + " elevated=" + $script:elev
"restart-after-switch-on-after-restart-marker-cleared=[" + (Get-Saved)['restart-after'] + "]"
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
"restart-after-switch-on-ubuntu-same-boot=" + (Run-Ubuntu) + " marker-saved=" + [bool](Get-Saved)['restart-after']
New-State; Save-Value 'feature-on' ('after:' + $script:boot)
"restart-after-switch-on-ubuntu-after-restart=" + (Run-Ubuntu)
New-State; Save-Value 'feature-on' 'cim:2025-12-01T10:00:00.0000000Z'
"restart-after-switch-on-ubuntu-later-boot=" + (Run-Ubuntu)
New-State
"restart-after-switch-on-ubuntu-no-marker=" + (Run-Ubuntu)
Remove-Item Env:SOA_STUB_MODE

# ---- a space in the temp folder; a private folder without one; a time limit ----
"safe-temp-space-detected=" + (Test-HasSpace 'C:\Users\jose cafe\AppData\Local\Temp') + " plain=" + (Test-HasSpace 'C:\Temp')
$env:TEMP = 'C:\Temp'; $env:TMP = 'C:\Temp'
"safe-temp-no-space-left-alone=" + (Invoke-WithSafeTemp { $env:TEMP })
$spaced = Join-Path $Dir 'a b\Temp'
$env:TEMP = $spaced; $env:TMP = $spaced
$seen = @(Invoke-WithSafeTemp {
    $t = $env:TEMP
    $it = Get-Item -LiteralPath $t -Force
    "$t|$env:TMP|link=" + [bool]($it.Attributes -band [IO.FileAttributes]::ReparsePoint) + "|protected=" + (Get-Acl -LiteralPath $t).AreAccessRulesProtected
})
$parts = ($seen[$seen.Count - 1]) -split '\|'
"safe-temp-private-folder-under-base=" + $parts[0].StartsWith((Join-Path $script:SafeTempBase 'tmp'), [StringComparison]::OrdinalIgnoreCase)
"safe-temp-private-folder-no-space=" + (-not (Test-HasSpace $parts[0]))
"safe-temp-tmp-too=" + ($parts[0] -eq $parts[1])
"safe-temp-not-a-link=" + ($parts[2] -replace '^link=', '') + " acl-protected=" + ($parts[3] -replace '^protected=', '')
"safe-temp-env-restored=" + ($env:TEMP -eq $spaced -and $env:TMP -eq $spaced)
"safe-temp-folder-removed=" + (@(Get-ChildItem -LiteralPath (Join-Path $script:SafeTempBase 'tmp') -ErrorAction SilentlyContinue).Count -eq 0)
$boom = Msg { Invoke-WithSafeTemp { throw 'boom' } }
"safe-temp-failing-step=" + $boom + " env-restored=" + ($env:TEMP -eq $spaced) + " left=" + @(Get-ChildItem -LiteralPath (Join-Path $script:SafeTempBase 'tmp') -ErrorAction SilentlyContinue).Count
# a pre-planted link where our folder should be is refused
$other = Join-Path $safeRoot 'elsewhere'; New-Item -ItemType Directory -Force -Path $other | Out-Null
$script:SafeTempBase = Join-Path $safeRoot 'planted\SonOfAnton'
New-Item -ItemType Directory -Force -Path (Join-Path $safeRoot 'planted') | Out-Null
New-Item -ItemType Junction -Path $script:SafeTempBase -Target $other | Out-Null
$refusal = Msg { Invoke-WithSafeTemp { 'ran' } }
"safe-temp-planted-link-refused=" + ($refusal -like 'STOP: *could not make a safe temporary folder*')
"safe-temp-nothing-made-in-link-target=" + (@(Get-ChildItem -LiteralPath $other -Force -ErrorAction SilentlyContinue).Count -eq 0)
$env:TEMP = $origTemp; $env:TMP = $origTmp
# the time limit stops OUR process object and says so plainly
$env:SOA_STUB_SLEEP = '8000'
$p = Start-Program $stub 'x' 'capture'
$said = Msg { Wait-ForOurProcess $p 700 'switch WSL on' }
"safe-temp-limit-message=" + $said.Replace('STOP: ', '')
Start-Sleep -Milliseconds 800
"safe-temp-our-process-stopped=" + $p.HasExited
Remove-Item Env:SOA_STUB_SLEEP
$p2 = Start-Program $stub 'x' 'capture'
"safe-temp-quick-step-fine=" + [string](Msg { Wait-ForOurProcess $p2 20000 'switch WSL on'; 'ok' })
Remove-Item -LiteralPath $safeRoot -Recurse -Force -ErrorAction SilentlyContinue
"safe-temp-test-folders-removed=" + (-not (Test-Path -LiteralPath $safeRoot))

# ---- a read-only progress file is a plain message, nothing half done ----
New-State; Save-Value 'a' '1'
(Get-Item -LiteralPath $StateFile).IsReadOnly = $true
$why = Msg { Save-Value 'a' '2' }
(Get-Item -LiteralPath $StateFile).IsReadOnly = $false
"progress-file-message=" + $why.Substring(0, [Math]::Min(60, $why.Length))
"progress-file-no-dotnet-text=" + (-not ($why -like '*Exception calling*'))
"progress-file-names-the-file=" + ($why -like "*$StateFile*")
"progress-file-state-unchanged=" + ((Get-Saved)['a'] -eq '1')
"progress-file-no-temp-left=" + (@(Get-ChildItem -LiteralPath $StateDir -Filter '*.tmp' -ErrorAction SilentlyContinue).Count -eq 0)

# ---- the elevated switch-on makes its own temp folder: it must not rely on the TEMP it is given ----
# The elevated step cannot be started in a test (Start-Program refuses 'elevated' in test mode), so the
# fixed script text it would run is run here in an ordinary child PowerShell with a "fresh environment":
# TEMP and TMP are set to a folder name WITH A SPACE (what a new elevated process gets for an account
# whose folder has a space), and the stand-in wsl.exe reports the TEMP it was started with.
$elevBase = Join-Path $Dir 'elev-base'
New-Item -ItemType Directory -Force -Path $elevBase | Out-Null
$ps = Get-PowerShellPath
"elevated-powershell-found-by-full-path=" + ([bool]$ps -and [IO.Path]::IsPathRooted($ps))
$elevArgs = Get-ElevatedSwitchOnArguments $stub $elevBase
"elevated-arguments-encoded=" + ($elevArgs -like '-NoProfile * -EncodedCommand *')
"elevated-arguments-paste-no-path=" + (-not ($elevArgs -like "*$Dir*"))
function Invoke-FreshEnvironment([string]$Code) {
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $ps
    $psi.Arguments = $elevArgs
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.EnvironmentVariables['TEMP'] = 'C:\Users\fresh person\AppData\Local\Temp'
    $psi.EnvironmentVariables['TMP'] = 'C:\Users\fresh person\AppData\Local\Temp'
    $psi.EnvironmentVariables['SOA_STUB_CODE'] = $Code
    $proc = [Diagnostics.Process]::Start($psi)
    $null = $proc.StandardOutput.ReadToEnd(); $null = $proc.StandardError.ReadToEnd()
    $proc.WaitForExit()
    return $proc.ExitCode
}
Reset-Log
$elevCode = Invoke-FreshEnvironment '5'
$elevLines = if (Test-Path -LiteralPath $log) { @(Get-Content -LiteralPath $log -Encoding UTF8) } else { @() }
"elevated-exit-code-passed-on=" + $elevCode
"elevated-wsl-called-with=" + [bool]($elevLines -contains 'wsl[--install][--no-distribution]')
$envLine = [string]($elevLines | Where-Object { $_ -like 'env TEMP=*' } | Select-Object -First 1)
"elevated-temp-is-its-own-folder=" + ($envLine -like ('env TEMP=' + $elevBase + '\soa-*'))
$tempValue = [regex]::Match($envLine, 'TEMP=(.*) TMP=').Groups[1].Value
$tmpValue = [regex]::Match($envLine, ' TMP=(.*) temp-exists=').Groups[1].Value
"elevated-temp-no-space=" + ($tempValue -ne '' -and $tempValue -notmatch '\s')
"elevated-temp-tmp-same=" + ($tempValue -ne '' -and $tempValue -eq $tmpValue)
"elevated-temp-existed-during-call=" + ($envLine -like '*temp-exists=True*')
"elevated-temp-removed-after=" + (@(Get-ChildItem -LiteralPath $elevBase -Force).Count -eq 0)
"elevated-zero-exit=" + (Invoke-FreshEnvironment '0')
# a base folder that cannot be used gives code 90 and does not call wsl.exe
Reset-Log
$fileAsBase = Join-Path $Dir 'base-is-a-file'
Set-Content -LiteralPath $fileAsBase -Value 'x'
$elevArgs = Get-ElevatedSwitchOnArguments $stub $fileAsBase
$elevBad = Invoke-FreshEnvironment '0'
"elevated-unusable-base-code=" + $elevBad
"elevated-unusable-base-wsl-not-called=" + (-not (Test-Path -LiteralPath $log) -or -not (@(Get-Content -LiteralPath $log) -contains 'wsl[--install][--no-distribution]'))
Remove-Item -LiteralPath $elevBase, $fileAsBase -Recurse -Force -ErrorAction SilentlyContinue
# in test mode nothing can be elevated, whatever else is set
"elevated-refused-in-test-mode=" + [string](Msg { Start-Program $stub 'x' 'elevated' })

# ---- WSL package there, Virtual Machine Platform off: not ready, the switch-on is offered ----
$env:SOA_STUB_MODE = 'package-but-no-vmp'
$script:TestFeatureStates = @{ 'VirtualMachinePlatform' = 2; 'Microsoft-Windows-Subsystem-Linux' = 1 }
"no-vmp-wsl-answers=" + ((Invoke-WslCapture @('--status')).Code -eq 0) + " list=" + ((Invoke-WslCapture @('-l', '-q')).Code -eq 0)
"no-vmp-ready=" + (Test-WslReady)
$script:TestFeatureStates = @{ 'VirtualMachinePlatform' = 1; 'Microsoft-Windows-Subsystem-Linux' = 1 }
"no-vmp-both-on-ready=" + (Test-WslReady)
$script:TestFeatureStates = @{ 'VirtualMachinePlatform' = 1; 'Microsoft-Windows-Subsystem-Linux' = 2 }
"no-vmp-subsystem-off-ready=" + (Test-WslReady)
$script:TestFeatureStates = @{}
"no-vmp-cannot-tell-ready=" + (Test-WslReady) + " (cannot tell keeps the old answer)"
$script:TestFeatureStates = @{ 'VirtualMachinePlatform' = 2; 'Microsoft-Windows-Subsystem-Linux' = 1 }
$script:elev = 0
function Start-ElevatedWsl { $script:elev++; return 0 }
New-State
"no-vmp-run-1-same-boot=" + (Run-Feature) + " elevated=" + $script:elev
"no-vmp-run-2-same-boot=" + (Run-Feature) + " elevated=" + $script:elev
$script:boot = 'cim:2026-02-01T10:00:00.0000000Z'
"no-vmp-after-restart=" + (Run-Feature) + " elevated=" + $script:elev
"no-vmp-after-restart-again=" + (Run-Feature) + " elevated=" + $script:elev
$script:boot = 'cim:2026-03-01T10:00:00.0000000Z'
"no-vmp-second-restart=" + (Run-Feature).Substring(0, 60) + " elevated=" + $script:elev + " marker=[" + (Get-Saved)['feature-on'] + "]"
"no-vmp-then-asks-again=" + (Run-Feature) + " elevated=" + $script:elev
$script:TestFeatureStates = @{}
Remove-Item Env:SOA_STUB_MODE
New-State

# ---- a long switch-on says it is still working; a switch-on still going is not started twice ----
$origSay = ${function:Say}
$script:said = @()
function Say([string]$Text) { $script:said += $Text }
$script:WaitSliceMs = 300
$env:SOA_STUB_SLEEP = '4000'
$pw = Start-Program $stub 'x' 'capture'
$stopMsg = Msg { Wait-ForOurProcess $pw 1000 'switch WSL on' }
${function:Say} = $origSay
$script:WaitSliceMs = 60 * 1000
"still-working-line-said=" + [bool]($script:said | Where-Object { $_ -like '*Still working*' })
"still-working-limit-message=" + $stopMsg.Replace('STOP: ', '').Substring(0, 70)
"switch-on-limit-minutes=" + ($script:ElevatedLimitMs / 60000)
$null = Msg { $pw.WaitForExit(6000) }
Remove-Item Env:SOA_STUB_SLEEP
New-State
"switch-on-running-nothing-saved=" + (Test-SwitchOnRunning)
$env:SOA_STUB_SLEEP = '20000'
$pr = Start-Program $stub 'x' 'capture'
Save-SwitchOnProcess $pr
"switch-on-running-same-process-alive=" + (Test-SwitchOnRunning)
$script:elev = 0
"switch-on-running-run-says=" + (Run-Feature) + " elevated=" + $script:elev
Save-Value 'switch-on-process' ((Get-Saved)['switch-on-process'] -replace '\|\d+$', '|1')
"switch-on-running-other-start-time-not-ours=" + (Test-SwitchOnRunning)
Save-SwitchOnProcess $pr
try { $pr.Kill() } catch { }
$null = $pr.WaitForExit(6000)
"switch-on-running-after-exit=" + (Test-SwitchOnRunning)
Remove-Item Env:SOA_STUB_SLEEP
Save-Value 'switch-on-process' 'garbage'
"switch-on-running-garbage-value=" + (Test-SwitchOnRunning)
Save-Value 'switch-on-process' ''

# ---- the uptime fallback does not wrap: 100 days at 10 MHz, and bad input ----
""uptime-large-value-ms=" + (ConvertTo-UptimeMs ([int64]86400000000000) 10000000)
"uptime-100-days-ms=" + ((ConvertTo-UptimeMs ([int64]8640000000000000) 10000000) -eq 864000000000)
"uptime-bad-input=" + (ConvertTo-UptimeMs 5 0) + " " + (ConvertTo-UptimeMs -5 10)
"uptime-real-positive=" + ((Get-UptimeMs) -gt 0)
