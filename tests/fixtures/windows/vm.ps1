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
$elevLogs = Join-Path $Dir 'elev-logs'
$elevArgs = Get-ElevatedSwitchOnArguments $stub $elevBase $elevLogs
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
$keptLogs = @(Get-ChildItem -LiteralPath $elevLogs -Filter 'switch-on-*.log' -ErrorAction SilentlyContinue)
"elevated-failure-keeps-one-log=" + ($keptLogs.Count -eq 1)
$keptText = if ($keptLogs.Count -eq 1) { Get-Content -LiteralPath $keptLogs[0].FullName -Raw } else { '' }
"elevated-failure-log-says-code=" + ($keptText -like '*wsl.exe exited with code 5*')
$logAcl = Get-Acl -LiteralPath $elevLogs
"elevated-log-folder-protected=" + $logAcl.AreAccessRulesProtected + " rules=" + $logAcl.Access.Count
Remove-Item -LiteralPath $elevLogs -Recurse -Force -ErrorAction SilentlyContinue
"elevated-zero-exit=" + (Invoke-FreshEnvironment '0')
"elevated-success-keeps-nothing=" + (@(Get-ChildItem -LiteralPath $elevLogs -ErrorAction SilentlyContinue).Count -eq 0)
"elevated-wsl-code-in-90-range=" + (Invoke-FreshEnvironment '91')
Remove-Item -LiteralPath $elevLogs -Recurse -Force -ErrorAction SilentlyContinue
# a base folder that cannot be used gives code 90 and does not call wsl.exe
Reset-Log
$fileAsBase = Join-Path $Dir 'base-is-a-file'
Set-Content -LiteralPath $fileAsBase -Value 'x'
$elevArgs = Get-ElevatedSwitchOnArguments $stub $fileAsBase $elevLogs
$elevBad = Invoke-FreshEnvironment '0'
"elevated-unusable-base-code=" + $elevBad
"elevated-unusable-base-wsl-not-called=" + (-not (Test-Path -LiteralPath $log) -or -not (@(Get-Content -LiteralPath $log) -contains 'wsl[--install][--no-distribution]'))
"elevated-unusable-base-keeps-a-log=" + (@(Get-ChildItem -LiteralPath $elevLogs -Filter 'switch-on-*.log' -ErrorAction SilentlyContinue).Count -eq 1)
# a wsl.exe that is not there gives code 91
Remove-Item -LiteralPath $elevLogs -Recurse -Force -ErrorAction SilentlyContinue
$elevArgs = Get-ElevatedSwitchOnArguments (Join-Path $Dir 'stubs\no-such-wsl.exe') $elevBase $elevLogs
"elevated-missing-wsl-code=" + (Invoke-FreshEnvironment '0')
# a log folder that cannot be made (a file is there) gives code 92 when the step failed
Remove-Item -LiteralPath $elevLogs -Recurse -Force -ErrorAction SilentlyContinue
Set-Content -LiteralPath $elevLogs -Value 'x'
$elevArgs = Get-ElevatedSwitchOnArguments $stub $elevBase $elevLogs
"elevated-log-cannot-be-kept-code=" + (Invoke-FreshEnvironment '7')
Remove-Item -LiteralPath $elevLogs -Force -ErrorAction SilentlyContinue
# test-only values given to a really elevated script are refused unless the stand-in folder has the marker
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$unmarked = Join-Path $Dir 'unmarked'; New-Item -ItemType Directory -Force -Path $unmarked | Out-Null
Copy-Item -LiteralPath $stub -Destination (Join-Path $unmarked 'wsl.exe')
$elevArgs = Get-ElevatedSwitchOnArguments (Join-Path $unmarked 'wsl.exe') $elevBase $elevLogs
$unmarkedCode = Invoke-FreshEnvironment '0'
"elevated-unmarked-test-values=" + $(if ($isAdmin) { [string]($unmarkedCode -eq 90) } else { 'skipped-not-elevated' })
Remove-Item -LiteralPath $unmarked, $elevLogs -Recurse -Force -ErrorAction SilentlyContinue
# the plain words for each code
foreach ($c in 90, 91, 92, 99, 1) { "failure-text-$c=" + (Get-SwitchOnFailureText $c) }
Remove-Item -LiteralPath $elevBase, $fileAsBase, $elevLogs -Recurse -Force -ErrorAction SilentlyContinue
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
"wsl-feature-off-vmp-on-ready=" + (Test-WslReady) + " (the optional Windows Subsystem for Linux feature is not asked)"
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
Save-Value 'switch-on-process' ((Get-Saved)['switch-on-process'] -replace '^(\d+)\|\d+', '$1|1')
"switch-on-running-other-start-time-not-ours=" + (Test-SwitchOnRunning) + " record-dropped=" + (-not (Get-Saved)['switch-on-process'])
Save-SwitchOnProcess $pr
$script:boot = 'cim:2026-09-01T10:00:00.0000000Z'
"switch-on-running-other-boot=" + (Test-SwitchOnRunning) + " record-dropped=" + (-not (Get-Saved)['switch-on-process'])
$script:boot = 'cim:2026-01-01T10:00:00.0000000Z'
# a note made when the start time was not known: trusted only by process name, and only for 75 minutes,
# whether or not Windows would say the start time now (both are driven here, not left to chance)
$origStartTime = ${function:Get-ProcessStartTime}
function Get-ProcessStartTime($Process) { return $null }
$fresh = (Get-Date).ToUniversalTime().Ticks
Save-SwitchOnProcess $pr
"switch-on-start-time-unreadable-note-says=" + [bool]((Get-Saved)['switch-on-process'] -match '^\d+\|\d+\|0\|')
Save-Value 'switch-on-process' ("{0}|{1}|0|{2}|{3}" -f $pr.Id, $fresh, $fresh, $script:boot)
$script:SwitchOnProcessName = 'wsl'
"switch-on-unreadable-start-same-name-recent=" + (Test-SwitchOnRunning)
$script:SwitchOnProcessName = 'powershell'
"switch-on-unreadable-start-other-name=" + (Test-SwitchOnRunning)
${function:Get-ProcessStartTime} = $origStartTime
"switch-on-note-without-start-time-readable-now-other-name=" + (Test-SwitchOnRunning)
$script:SwitchOnProcessName = 'wsl'
"switch-on-note-without-start-time-readable-now-same-name=" + (Test-SwitchOnRunning)
$old = (Get-Date).ToUniversalTime().AddMinutes(-76).Ticks
Save-Value 'switch-on-process' ("{0}|{1}|0|{2}|{3}" -f $pr.Id, $fresh, $old, $script:boot)
$script:said = @()
function Say([string]$Text) { $script:said += $Text }
"switch-on-unreadable-start-old-record=" + (Test-SwitchOnRunning) + " dropped=" + (-not (Get-Saved)['switch-on-process']) + " said=" + [bool]($script:said | Where-Object { $_ -like '*dropped*' })
${function:Say} = $origSay
$script:SwitchOnProcessName = 'powershell'
Save-SwitchOnProcess $pr
try { $pr.Kill() } catch { }
$null = $pr.WaitForExit(6000)
"switch-on-running-after-exit=" + (Test-SwitchOnRunning) + " record-dropped=" + (-not (Get-Saved)['switch-on-process'])
Remove-Item Env:SOA_STUB_SLEEP
Save-Value 'switch-on-process' 'garbage'
"switch-on-running-garbage-value=" + (Test-SwitchOnRunning)
Save-Value 'switch-on-process' ''

# ---- the uptime fallback does not wrap: 100 days at 10 MHz, and bad input ----
"uptime-large-value-ms=" + (ConvertTo-UptimeMs ([int64]86400000000000) 10000000)
"uptime-100-days-ms=" + ((ConvertTo-UptimeMs ([int64]8640000000000000) 10000000) -eq 864000000000)
"uptime-bad-input=" + (ConvertTo-UptimeMs 5 0) + " " + (ConvertTo-UptimeMs -5 10)
"uptime-real-positive=" + ((Get-UptimeMs) -gt 0)

# ---- an empty download is told in plain words (code 93); a failed switch-on leaves nothing that blocks a re-run ----
$script:elevBase2 = Join-Path $Dir 'elev-base2'; $script:elevLogs2 = Join-Path $Dir 'elev-logs2'
New-Item -ItemType Directory -Force -Path $script:elevBase2 | Out-Null
$elevArgs = Get-ElevatedSwitchOnArguments $stub $script:elevBase2 $script:elevLogs2
$env:SOA_STUB_TEMP_WRITE = 'wsl.msi='
"empty-msi-code=" + (Invoke-FreshEnvironment '1')
$kept = @(Get-ChildItem -LiteralPath $script:elevLogs2 -Filter 'switch-on-*.log' -ErrorAction SilentlyContinue)
"empty-msi-log-says=" + [bool]($kept.Count -eq 1 -and (Get-Content -LiteralPath $kept[0].FullName -Raw) -like '*download came back empty*')
Remove-Item -LiteralPath $script:elevLogs2 -Recurse -Force -ErrorAction SilentlyContinue
$env:SOA_STUB_TEMP_WRITE = 'wsl-install-logs.txt=MSI (c) (1A:2B) [10:00:00:000]: MainEngineThread is returning 1619'
"error-1619-code=" + (Invoke-FreshEnvironment '1')
Remove-Item -LiteralPath $script:elevLogs2 -Recurse -Force -ErrorAction SilentlyContinue
$env:SOA_STUB_TEMP_WRITE = 'wsl-install-logs.txt=MSI (s) Note: 1: 2203 2: C:\Windows\Temp\soa-1619\x.msi 3: 1619 (a number in a path, not the status)'
"error-1619-elsewhere-in-log-keeps-code=" + (Invoke-FreshEnvironment '1')
Remove-Item -LiteralPath $script:elevLogs2 -Recurse -Force -ErrorAction SilentlyContinue
$env:SOA_STUB_TEMP_WRITE = 'wsl-install-logs.txt=MSI (s) (1A:2B): Installation success or error status: 1619.'
"error-1619-status-line-code=" + (Invoke-FreshEnvironment '1')
Remove-Item -LiteralPath $script:elevLogs2 -Recurse -Force -ErrorAction SilentlyContinue
$env:SOA_STUB_TEMP_WRITE = 'wsl-install-logs.txt=some other failure, error 1603'
"other-failure-keeps-its-code=" + (Invoke-FreshEnvironment '1603')
Remove-Item Env:SOA_STUB_TEMP_WRITE
Remove-Item -LiteralPath $script:elevBase2, $script:elevLogs2 -Recurse -Force -ErrorAction SilentlyContinue
# a restart-needed code (-2147023278, like 3010) is a success: no failure branch and no stray log
Remove-Item -LiteralPath $script:elevLogs2 -Recurse -Force -ErrorAction SilentlyContinue
"reboot-required-code-passed-on=" + (Invoke-FreshEnvironment '-2147023278')
"reboot-required-keeps-no-log=" + (-not (Test-Path -LiteralPath $script:elevLogs2))
"reboot-required-3010-keeps-no-log=" + ((Invoke-FreshEnvironment '3010') -eq 3010 -and -not (Test-Path -LiteralPath $script:elevLogs2))
"reboot-required-seen-as-restart=" + (Resolve-FeatureExit ([int]-2147023278)) + " 3010=" + (Resolve-FeatureExit 3010)
"failure-text-93=" + (Get-SwitchOnFailureText 93)
# a failed switch-on, then a re-run: no note of a running switch-on, no restart marker, so it asks again
New-State
$script:elev = 0; $script:retCode = 93
function Start-ElevatedWsl { $script:elev++; return $script:retCode }
$env:SOA_STUB_MODE = 'not-installed'
"failed-switch-on-first-run=" + (Run-Feature).Substring(0, 50) + " elevated=" + $script:elev
$left = Get-Saved
"failed-switch-on-leaves-no-markers=" + (-not $left['switch-on-process'] -and -not $left['feature-on'] -and -not $left['restart-after'])
"failed-switch-on-no-note-of-running=" + (-not (Test-SwitchOnRunning))
"failed-switch-on-second-run-asks-again=" + (Run-Feature).Substring(0, 50) + " elevated=" + $script:elev
$script:retCode = 0
"failed-switch-on-then-good-run=" + (Run-Feature) + " elevated=" + $script:elev
Remove-Item Env:SOA_STUB_MODE
New-State

# ---- the stop after a restart: tick advice only when Virtual Machine Platform is off or unknown ----
$env:SOA_STUB_MODE = 'not-installed'
function Run-AfterRestart([hashtable]$States) {
    $script:TestFeatureStates = $States
    New-State
    Save-Value 'feature-on' 'after:cim:2025-12-01T10:00:00.0000000Z'
    return (Run-Feature)
}
"stop-vmp-on-says-firmware=" + (Run-AfterRestart @{ 'VirtualMachinePlatform' = 1 })
"stop-vmp-off-says-tick=" + (Run-AfterRestart @{ 'VirtualMachinePlatform' = 2 })
"stop-vmp-unknown-says-tick=" + (Run-AfterRestart @{})
$script:TestFeatureStates = @{}
Remove-Item Env:SOA_STUB_MODE
New-State

# ---- the first start of Ubuntu: a failure that goes away is not shown; a lasting one is ----
$script:StartRetryWaitSec = 0
$script:calls = 0; $script:distroUp = $true
function Invoke-Native([string]$Program, [string[]]$ProgramArgs) { return 0 }
function Test-DistroInstalled { $script:calls++; return ($script:calls -gt 1 -and $script:distroUp) }
function Run-FirstStart([int]$Fails, [bool]$StaysDown) {
    $script:calls = 0; $script:distroUp = -not $StaysDown; $script:said = @(); $script:oks = @()
    $counter = Join-Path $Dir 'start-counter.txt'; Remove-Item -LiteralPath $counter -ErrorAction SilentlyContinue
    $env:SOA_STUB_START_FAILS = "$Fails"; $env:SOA_STUB_COUNTER = $counter
    Reset-Log
    $outcome = try { Invoke-UbuntuInstall | Out-Null; 'continued' } catch { $_.Exception.Message }
    Remove-Item Env:SOA_STUB_START_FAILS, Env:SOA_STUB_COUNTER
    $starts = 0
    if (Test-Path -LiteralPath $log) { $starts = @(Get-Content -LiteralPath $log | Where-Object { $_ -eq 'wsl[-d][Ubuntu][--exec][true]' }).Count }
    return [pscustomobject]@{ Outcome = $outcome; Starts = $starts }
}
$origSay = ${function:Say}; $origOk = ${function:Ok}
function Say([string]$Text) { $script:said += $Text }
function Ok([string]$Text) { $script:oks += $Text }
$r = Run-FirstStart 0 $false
"first-start-clean=" + $r.Outcome + " starts=" + $r.Starts + " still-starting-lines=" + @($script:said | Where-Object { $_ -like '*still starting*' }).Count + " ok-lines=" + $script:oks.Count
$r = Run-FirstStart 1 $false
"first-start-fails-once=" + $r.Outcome + " starts=" + $r.Starts + " still-starting-lines=" + @($script:said | Where-Object { $_ -like '*still starting*' }).Count + " ok-lines=" + $script:oks.Count + " error-text-shown=" + [bool]($script:said | Where-Object { $_ -like '*failed to start*' })
$r = Run-FirstStart 2 $false
"first-start-fails-twice=" + $r.Outcome + " starts=" + $r.Starts + " still-starting-lines=" + @($script:said | Where-Object { $_ -like '*still starting*' }).Count + " ok-lines=" + $script:oks.Count
$r = Run-FirstStart 99 $true
"first-start-always-fails=" + $r.Outcome.Substring(0, [Math]::Min(150, $r.Outcome.Length)) + " starts=" + $r.Starts + " still-starting-lines=" + @($script:said | Where-Object { $_ -like '*still starting*' }).Count + " ok-lines=" + $script:oks.Count
${function:Say} = $origSay; ${function:Ok} = $origOk
