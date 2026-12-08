# WSL states and the restart check: what setup does in each real state, and that
# none of them can make it ask for the same restart again and again.
# A stand-in wsl.exe prints what a file holds (UTF-16 like the real one, or UTF-8)
# and exits with a chosen code. Usage: -Dir <work folder> -Script <install-windows.ps1>
param([string]$Dir, [string]$Script)
. "$PSScriptRoot\guard.ps1"
$refused = Initialize-Harness $Dir
if ($refused) { "harness-refused=$refused"; return }
. $Script -NoRun -StateDir "$Dir\st-states" -TestStubDir "$Dir\stubs"
$script:WslProgram = "$Dir\stubs\wsl.exe"
# the private temp folder of a step is made here, never in ProgramData, and removed at the end
$safeRoot = Join-Path $env:SystemDrive ("soa-2n-st-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
$script:SafeTempBase = Join-Path $safeRoot 'SonOfAnton'
$realCapture = ${function:Invoke-WslCapture}
$u16 = New-Object Text.UnicodeEncoding($false, $false)
$u8 = New-Object Text.UTF8Encoding($false)
$outFile = "$Dir\states-out.bin"

# What the stand-in answers: status / list / other = @(exit code, text, encoding)
$script:ans = @{}
function Set-Answers($status, $list, $other = @(0, '', $u8)) { $script:ans = @{ status = $status; list = $list; other = $other } }
function Invoke-WslCapture([string[]]$WslArgs) {
    $key = 'other'
    if ($WslArgs[0] -eq '--status') { $key = 'status' } elseif ($WslArgs[0] -eq '-l') { $key = 'list' }
    $a = $script:ans[$key]
    [IO.File]::WriteAllBytes($outFile, $a[2].GetBytes($a[1]))
    $env:SOA_STUB_OUT = $outFile; $env:SOA_STUB_CODE = [string]$a[0]
    return (& $realCapture $WslArgs)
}
function Confirm-Step([string]$Question, [bool]$Default = $true) { return $true }
$script:elevated = 0; $script:elevCode = 3010
function Start-ElevatedWsl { $script:elevated++; return $script:elevCode }
function Stop-ForRestart { Save-RestartMarker; throw 'RESTART' }
$script:boot = 'cim:2026-01-01T10:00:00.0000000Z'
$realBootStamp = ${function:Get-BootStamp}
$realUptime = ${function:Get-UptimeMs}
$script:useRealBoot = $false; $script:uptimeMs = $null; $script:cimBroken = $false
function Get-BootStamp { if ($script:useRealBoot) { return (& $realBootStamp) } return $script:boot }
function Get-UptimeMs { if ($null -ne $script:uptimeMs) { return $script:uptimeMs } return (& $realUptime) }
function Get-CimInstance { if ($script:cimBroken) { throw 'WMI is broken' } else { CimCmdlets\Get-CimInstance @args } }
function New-State { Remove-Item -LiteralPath $StateDir -Recurse -Force -ErrorAction SilentlyContinue; $script:elevated = 0; $script:elevCode = 3010; $script:boot = 'cim:2026-01-01T10:00:00.0000000Z' }
$script:bootN = 1
function Restart-Windows { $script:bootN++; $script:boot = 'cim:2026-02-{0:D2}T10:00:00.0000000Z' -f $script:bootN }
# one run of the first two things setup does: the restart check, then the feature stage
function Run-Feature {
    try { Assert-NoPendingRestart; Invoke-WslFeature | Out-Null; return 'continued' }
    catch { if ($_.Exception.Message -eq 'RESTART') { return 'restart' } else { return $_.Exception.Message } }
}
$noWsl = @(1, "Windows Subsystem for Linux is not installed. You can install by running 'wsl.exe --install'.", $u16)
$noDistro = @(1, 'Windows Subsystem for Linux has no installed distributions.', $u16)

# ---- A. feature absent: asked once, one restart, then it carries on ----
New-State; Set-Answers $noWsl $noWsl
"A-run1=" + (Run-Feature) + " elevated=" + $script:elevated
"A-run1-marker-is-boot-stamp=" + ((Get-Saved)['feature-on'] -eq 'cim:2026-01-01T10:00:00.0000000Z')
"A-same-boot=" + (Run-Feature) + " elevated=" + $script:elevated
Restart-Windows
Set-Answers @(0, 'Default Distribution: Ubuntu', $u16) @(0, 'Ubuntu', $u16)
"A-after-restart-ready=" + (Run-Feature) + " elevated=" + $script:elevated
"A-marker-cleared-when-ready=[" + (Get-Saved)['feature-on'] + "]"

# ---- B. U1: WSL on, no Linux yet, wsl --status keeps failing: no loop ----
New-State; Set-Answers $noDistro $noDistro; $script:elevCode = 0
"B-run1=" + (Run-Feature) + " elevated=" + $script:elevated
Restart-Windows
$results = @(); foreach ($i in 1..4) { $results += (Run-Feature) }
"B-later-runs=" + ($results -join ',') + " elevated=" + $script:elevated
"B-still-unready=" + (-not (Test-WslReady))
"B-marker-after-first-run=" + ((Get-Saved)['feature-on'] -like 'after:cim:*')
# a later boot and WSL still not ready: plain message, marker cleared; next run asks again (2nd switch-on)
Restart-Windows
"B-two-boots-later=" + (Run-Feature) + " elevated=" + $script:elevated
"B-marker-cleared-after-two-boots=[" + (Get-Saved)['feature-on'] + "]"
"B-asks-again-run=" + (Run-Feature) + " elevated=" + $script:elevated
"B-marker-is-new-stamp=" + ((Get-Saved)['feature-on'] -like 'cim:*')
# R4: marker set, Windows not restarted since (restart check bypassed)
New-State; Set-Answers $noDistro $noDistro
Save-Value 'feature-on' $script:boot
try { Invoke-WslFeature; "R4-no-restart-since=continued" } catch { "R4-no-restart-since=" + $_.Exception.Message }
# R-unknown: a boot time that cannot be read never stops and never asks again
New-State; Set-Answers $noDistro $noDistro
Save-Value 'feature-on' 'unreadable'
$u = @(); foreach ($i in 1..3) { try { Invoke-WslFeature | Out-Null; $u += 'continued' } catch { $u += $_.Exception.Message } }
"R-unknown-boot=" + ($u -join ',') + " elevated=" + $script:elevated
"R-unknown-marker=" + (Get-Saved)['feature-on']

# ---- C. WSL on and answering, no Linux yet: the feature stage is fine ----
New-State; Set-Answers @(0, 'Default Version: 2', $u16) $noDistro
"C-run=" + (Run-Feature) + " elevated=" + $script:elevated
"C-distro-installed=" + (Test-DistroInstalled)

# ---- D. which Linux is there ----
Set-Answers @(0, 'x', $u16) @(0, "Debian`r`n", $u16)
"D-debian-only=" + (Test-DistroInstalled)
Set-Answers @(0, 'x', $u16) @(0, "Debian`r`nUbuntu`r`n", $u16)
"D-debian-and-ubuntu=" + (Test-DistroInstalled)
Set-Answers @(0, 'x', $u16) @(0, "Ubuntu-22.04`r`n", $u16)
"D-other-ubuntu-name-only=" + (Test-DistroInstalled)
Set-Answers @(0, 'x', $u8) @(0, "Ubuntu`n", $u8)
"D-utf8-list=" + (Test-DistroInstalled)
Set-Answers @(1, 'x', $u16) @(0, "Ubuntu`r`n", $u16)
"D-status-fails-list-works-is-ready=" + (Test-WslReady)
Set-Answers @(1, 'x', $u16) @(1, 'x', $u16)
"D-both-fail-not-ready=" + (-not (Test-WslReady))

# ---- E. Ubuntu there but never opened (starts as root) ----
Set-Answers @(0, 'x', $u16) @(0, "Ubuntu`r`n", $u16) @(0, "root`n", $u8)
"E-user=" + (Get-LinuxUser)
Set-Answers @(0, 'x', $u16) @(0, "Ubuntu`r`n", $u16) @(1, 'The distribution could not be started.', $u16)
"E-no-answer-user=[" + (Get-LinuxUser) + "]"
try { Invoke-UserCheck; "E-no-answer=continued" } catch { "E-no-answer=" + $_.Exception.Message }

# ---- F. switching on WSL fails or is cancelled ----
New-State; Set-Answers $noWsl $noWsl; $script:elevCode = 1
"F-failed=" + (Run-Feature)
"F-failed-marker=[" + (Get-Saved)['feature-on'] + "]"

# ---- G. the same restart is never asked for twice when Windows cannot say its boot time ----
$script:useRealBoot = $true; $script:cimBroken = $true; $script:uptimeMs = -1
"G-boot-stamp-unreadable=[" + (Get-BootStamp) + "]"
New-State; Set-Answers $noDistro $noDistro; $script:elevCode = 0
"G-run1=" + (Run-Feature)
"G-marker=" + (Get-Saved)['restart-after']
"G-run2=" + (Run-Feature) + " elevated=" + $script:elevated
"G-run3=" + (Run-Feature) + " elevated=" + $script:elevated
"G-marker-cleared=[" + (Get-Saved)['restart-after'] + "]"
# the old saved value 'unknown' (from an earlier version) does not block either
Save-Value 'restart-after' 'unknown'
"G-legacy-unknown=" + (Run-Feature)
# and the same with only WMI broken: the uptime counter takes over
$script:uptimeMs = $null
"G-wmi-broken-uses-uptime=" + ((Get-BootStamp) -match '^up:')
$stamp = Get-BootStamp
New-State; Set-Answers $noDistro $noDistro; $script:elevCode = 0
"G-up-run1=" + (Run-Feature)
"G-up-marker-prefix=" + ((Get-Saved)['restart-after']).Substring(0, 3)
"G-up-same-boot=" + (Run-Feature)

# ---- H. the second way to read the boot time ----
$script:uptimeMs = 3600000
$s = Get-BootStamp
"H-from-uptime-prefix=" + $s.Substring(0, 3)
$then = [DateTime]::Parse($s.Substring(3), [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)
"H-from-uptime-about-1h-ago=" + ([Math]::Abs((((Get-Date).ToUniversalTime() - $then).TotalMinutes) - 60) -lt 2)
$script:uptimeMs = $null; $script:cimBroken = $false
"H-real-uptime-positive=" + ((Get-UptimeMs) -gt 0)
"H-real-stamp=" + ((Get-BootStamp) -match '^(cim|up):')
$script:useRealBoot = $false

# ---- I. comparing two readings ----
"I-same=" + (Compare-BootStamp 'cim:2026-01-01T10:00:00.0000000Z' 'cim:2026-01-01T10:00:00.0000000Z')
"I-mixed-sources-seconds-apart=" + (Compare-BootStamp 'cim:2026-01-01T10:00:00.0000000Z' 'up:2026-01-01T10:00:03.0000000Z')
"I-different=" + (Compare-BootStamp 'cim:2026-01-01T10:00:00.0000000Z' 'cim:2026-01-01T11:30:00.0000000Z')
"I-unknown-saved=" + (Compare-BootStamp 'unreadable' 'cim:2026-01-01T10:00:00.0000000Z')
"I-unknown-now=" + (Compare-BootStamp 'cim:2026-01-01T10:00:00.0000000Z' '')
"I-legacy=" + (Compare-BootStamp 'unknown' 'unknown')
Remove-Item -LiteralPath $safeRoot -Recurse -Force -ErrorAction SilentlyContinue
