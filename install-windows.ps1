<#
.SYNOPSIS
    Sets up Son of Anton on Windows: WSL, Ubuntu, the launcher and a Desktop shortcut.

.DESCRIPTION
    Runs in stages and remembers where it got to, so you can run it again after a
    restart (or after any problem) and it carries on. Progress is kept in
    %LOCALAPPDATA%\SonOfAnton\setup-state.txt. Only the stage that turns on the
    Windows feature for WSL asks for administrator rights; everything else,
    including Ubuntu's first start, runs as you.

.PARAMETER DryRun
    Show every action and change nothing (no installs, no files, no shortcut).

.PARAMETER StateDir
    Where progress and the launcher files are kept. Default: %LOCALAPPDATA%\SonOfAnton

.PARAMETER ShortcutDir
    Where the shortcut goes. Default: your Desktop.

.PARAMETER Reset
    Forget which stages were done and start from the first stage. It still waits for a pending restart first, and it never runs next to another setup window.

.PARAMETER NoRun
    Only load the functions (used by the tests). Does nothing else.

.PARAMETER TestStubDir
    For the tests only. A folder holding stand-in programs and the file
    soa-test-stubs.marker. wsl.exe is then the stand-in in that folder, and
    nothing outside that folder is started. Without the marker file this stops.
    Never needed in real use (no environment variable can do this).

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File install-windows.ps1
#>
[CmdletBinding(PositionalBinding = $false)]
param(
    [switch]$DryRun,
    [string]$StateDir = (Join-Path $env:LOCALAPPDATA 'SonOfAnton'),
    [string]$ShortcutDir = [Environment]::GetFolderPath('Desktop'),
    [string]$RawBase = 'https://raw.githubusercontent.com/dazrave/son-of-anton/stable',
    [switch]$Reset,
    [switch]$NoRun,
    # Set only by Setup-Windows.bat: use install.sh and windows\* lying next to this
    # script (a real downloaded copy). Without it everything is downloaded afresh.
    [switch]$UseLocalFiles,
    # Tests only, see above.
    [string]$TestStubDir = ''
)

$ErrorActionPreference = 'Continue'
$env:WSL_UTF8 = '1'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }

$Stages = @('checks', 'wsl-feature', 'ubuntu', 'user', 'install', 'shortcut')
$Distro = 'Ubuntu'
$StateFile = Join-Path $StateDir 'setup-state.txt'
$MinBuild = 19041

# ---- talking to the person ---------------------------------------------------

function Say([string]$Text) { Write-Host "  $Text" }
function Ok([string]$Text) { Write-Host "  [ok] $Text" -ForegroundColor Green }
function Warn([string]$Text) { Write-Host "  [!] $Text" -ForegroundColor Yellow }
function Dry([string]$Text) { Write-Host "  DRY RUN: $Text" -ForegroundColor Yellow }

function Show-Step([int]$Number, [string]$Label) {
    $total = $Stages.Count
    $bar = ('#' * $Number) + ('.' * ($total - $Number))
    Write-Host ''
    Write-Host "  Step $Number of $total  [$bar]  $Label" -ForegroundColor Green
}

function Stop-Setup([string]$Text) { throw "STOP: $Text" }

# Ask a yes/no question. In a dry run nothing is asked: the default is used.
function Confirm-Step([string]$Question, [bool]$Default = $true) {
    if ($DryRun) { Dry "would ask: $Question (default: $(if ($Default) { 'yes' } else { 'no' }))"; return $Default }
    $hint = if ($Default) { '[Y/n]' } else { '[y/N]' }
    $answer = (Read-Host "  $Question $hint").Trim().ToLower()
    if ($answer -eq '') { return $Default }
    return ($answer -eq 'y' -or $answer -eq 'yes')
}

# ---- saved progress ----------------------------------------------------------

# The saved lines. A file that is not there is an empty list; a file that is
# there but cannot be read STOPS the setup (it is never read as "empty", which
# a later save would then write over the real progress).
function Read-StateLines {
    if (-not (Test-Path -LiteralPath $StateFile)) { return @() }
    try { return @(Get-Content -LiteralPath $StateFile -ErrorAction Stop) }
    catch { Stop-Setup "Could not read your saved progress in $StateFile (it was left as it is). Close anything using it, then run this again." }
}

function Get-Saved {
    $saved = @{}
    foreach ($line in Read-StateLines) {
        if ($line -match '^([a-z-]+)=(.*)$') { $saved[$Matches[1]] = $Matches[2] }
    }
    return $saved
}

# Only one setup at a time: hold setup.lock open with no sharing.
$script:LockStream = $null
function Enter-SetupLock {
    New-Item -ItemType Directory -Force -Path $StateDir -ErrorAction Stop | Out-Null
    try {
        $script:LockStream = [IO.File]::Open((Join-Path $StateDir 'setup.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    } catch {
        Stop-Setup 'Another Son of Anton setup window is already running. Finish or close it, then run this again.'
    }
}

function Exit-SetupLock { if ($script:LockStream) { $script:LockStream.Dispose(); $script:LockStream = $null } }

# Put TEMP in place of TARGET in one step. An existing file is swapped with
# File.Replace (the old one is never deleted first); Move is used only when
# there is nothing there yet.
function Move-IntoPlace([string]$Temp, [string]$Target) {
    if (Test-Path -LiteralPath $Target) { [IO.File]::Replace($Temp, $Target, [NullString]::Value) }
    else { [IO.File]::Move($Temp, $Target) }
}

function Save-Value([string]$Key, [string]$Value) {
    if ($DryRun) { Dry "remember $Key=$Value in $StateFile"; return }
    $kept = @(Read-StateLines | Where-Object { $_ -notmatch "^$Key=" })
    $temp = "$StateFile.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        New-Item -ItemType Directory -Force -Path $StateDir -ErrorAction Stop | Out-Null
        Set-Content -LiteralPath $temp -Value ($kept + "$Key=$Value") -Encoding ASCII -ErrorAction Stop
        Move-IntoPlace $temp $StateFile
    } catch {
        $inner = $_.Exception
        while ($inner.InnerException) { $inner = $inner.InnerException }
        $why = (("$($inner.Message)" -split "`r?`n")[0]).Trim()
        $why = ($why -replace '^Exception calling .*?:\s*"?', '').TrimEnd('"').Trim()
        Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue
        Stop-Setup "Setup could not save its progress to $StateFile (Windows said: $why). Nothing was changed there. Check that the file is not read-only and that you may write to that folder, then run this again."
    }
}

function Test-Done([hashtable]$Saved, [string]$Stage) { return ($Saved['done'] -split ',') -contains $Stage }

function Save-Done([string]$Stage) {
    $saved = Get-Saved
    $list = @(($saved['done'] -split ',') | Where-Object { $_ -ne '' })
    if ($list -notcontains $Stage) { $list += $Stage }
    Save-Value 'done' ($list -join ',')
}

# ---- looking at WSL ----------------------------------------------------------

# How a program's arguments are written on its command line (the usual Windows
# rules): an argument with a space, a quote or nothing in it goes in double
# quotes, with inner quotes and trailing backslashes escaped; any other is left
# as it is (wsl.exe does not recognise its own options when they are quoted).
# Windows PowerShell 5.1 does not do this itself for programs it starts.
function ConvertTo-ArgumentString([string[]]$ProgramArgs) {
    $parts = foreach ($a in $ProgramArgs) {
        if ($a -ne '' -and $a -notmatch '[\s"]') { $a }
        else { '"' + (($a -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"' }
    }
    return ($parts -join ' ')
}

# Run a program attached to this window (so questions and passwords work) and
# return ONLY its exit code, as one number. Output goes to the screen, never
# into what this function returns.
function Invoke-Native([string]$Program, [string[]]$ProgramArgs) {
    $quoted = ConvertTo-ArgumentString $ProgramArgs
    $p = Start-Program $Program $quoted 'attached'
    return [int]$p.ExitCode
}

# The one rule for text that comes back from a program: read its raw bytes and
# decode them ourselves, never through the console code page (which turns an
# accented letter into rubbish on most PCs). wsl.exe itself prints UTF-16 for
# its own messages and UTF-8 for what Linux prints, so look at the bytes:
# a byte order mark, or zero bytes in every second place, means UTF-16;
# valid UTF-8 is UTF-8; anything else is read in the PC's own old code page.
function ConvertFrom-ProgramBytes([byte[]]$Bytes) {
    if ($null -eq $Bytes -or $Bytes.Length -eq 0) { return '' }
    $n = $Bytes.Length
    if ($n -ge 2 -and $Bytes[0] -eq 0xFF -and $Bytes[1] -eq 0xFE) { return [Text.Encoding]::Unicode.GetString($Bytes, 2, $n - 2) }
    if ($n -ge 2 -and $Bytes[0] -eq 0xFE -and $Bytes[1] -eq 0xFF) { return [Text.Encoding]::BigEndianUnicode.GetString($Bytes, 2, $n - 2) }
    if ($n -ge 3 -and $Bytes[0] -eq 0xEF -and $Bytes[1] -eq 0xBB -and $Bytes[2] -eq 0xBF) { return [Text.Encoding]::UTF8.GetString($Bytes, 3, $n - 3) }
    $oddZeros = 0; $evenZeros = 0
    for ($i = 0; $i -lt $n; $i++) {
        if ($Bytes[$i] -eq 0) { if ($i % 2 -eq 1) { $oddZeros++ } else { $evenZeros++ } }
    }
    $pairs = [Math]::Floor($n / 2)
    if ($pairs -gt 0 -and $oddZeros -ge ($pairs / 3) -and $oddZeros -gt (2 * $evenZeros)) { return [Text.Encoding]::Unicode.GetString($Bytes) }
    if ($pairs -gt 0 -and $evenZeros -ge ($pairs / 3) -and $evenZeros -gt (2 * $oddZeros)) { return [Text.Encoding]::BigEndianUnicode.GetString($Bytes) }
    try { return (New-Object Text.UTF8Encoding($false, $true)).GetString($Bytes) } catch { }
    try { return [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage).GetString($Bytes) } catch { }
    return [Text.Encoding]::GetEncoding(28591).GetString($Bytes)
}

# The one place that says which wsl.exe is run: the one in the Windows folder,
# by its full path, never found by name (a bare name is looked for in the
# current folder first, which can be the folder this was unzipped to). A 32-bit
# PowerShell on 64-bit Windows is shown System32 as SysWOW64, so it uses Sysnative.
# '' when there is none. Every start of wsl.exe, the elevated one too, uses
# $script:WslProgram (the tests point it at a stand-in).
function Get-WslPath {
    $root = $env:SystemRoot
    if (-not $root) { return '' }
    $folder = 'System32'
    if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) { $folder = 'Sysnative' }
    $path = Join-Path (Join-Path $root $folder) 'wsl.exe'
    if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
    return ''
}
$script:WslProgram = Get-WslPath

# TEST ONLY, and only through the -TestStubDir parameter (never an environment
# variable, so nothing left in a real user's settings can swap wsl.exe). With it,
# wsl.exe is the stand-in in that folder and any program outside the folder is
# refused, so a test that forgets to point at a stand-in fails instead of
# reaching a real program. The folder must hold soa-test-stubs.marker.
# NOT named like the -TestStubDir parameter: a script parameter IS a script-scope variable, so
# the same name would be reset here and test mode would silently switch itself off.
$script:StubFolder = ''
function Enable-TestStubs([string]$Folder) {
    $full = [IO.Path]::GetFullPath($Folder)
    if (-not (Test-Path -LiteralPath (Join-Path $full 'soa-test-stubs.marker') -PathType Leaf)) {
        throw "TEST MODE refused: $full has no soa-test-stubs.marker file."
    }
    $script:StubFolder = $full
    $script:WslProgram = Join-Path $full 'wsl.exe'
}
function Assert-ProgramAllowed([string]$Program) {
    if (-not $script:StubFolder) { return }
    $full = ''
    try { $full = [IO.Path]::GetFullPath($Program) } catch { }
    $root = $script:StubFolder.TrimEnd('\') + '\'
    if (-not $full -or -not $full.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) {
        throw "TEST MODE: refusing to start '$Program', which is not inside $script:StubFolder"
    }
}

# The ONE place in this script that starts a program. In test mode it throws before
# starting anything outside the stand-in folder. Modes: 'capture' (output read by us,
# returns the running process), 'attached' (shares this window, waits), 'elevated'
# (asks for administrator rights, waits). A test reads this file and fails if a
# program is started anywhere else.
function Start-Program([string]$Program, [string]$Arguments, [string]$Mode) {
    if ($Mode -eq 'elevated' -and $script:StubFolder) { throw 'TEST MODE: refusing to elevate anything.' }
    Assert-ProgramAllowed $Program
    if ($Mode -eq 'capture') {
        $psi = New-Object Diagnostics.ProcessStartInfo
        $psi.FileName = $Program
        $psi.Arguments = $Arguments
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        return [Diagnostics.Process]::Start($psi)
    }
    if ($Mode -eq 'attached') { return (Start-Process -FilePath $Program -ArgumentList $Arguments -NoNewWindow -Wait -PassThru -ErrorAction Stop) }
    # not waited for here: the caller waits with a time limit (Wait-ForOurProcess)
    if ($Mode -eq 'elevated') { return (Start-Process -FilePath $Program -ArgumentList $Arguments -Verb RunAs -PassThru -ErrorAction Stop) }
    throw "Start-Program: unknown mode '$Mode'"
}
if ($TestStubDir) { Enable-TestStubs $TestStubDir }
$script:WslTimeoutMs = 180000
$script:WslPatienceMs = 20000
$script:StillWorking = 0
$script:LastWsl = $null

# Run wsl.exe and capture what it says: Code (the exit code), Text (what it
# printed on standard output, the only thing callers read as data) and Err (what
# it complained about on standard error, used only in messages). Both are decoded
# from raw bytes. A line "wsl: ..." on standard output is a warning from wsl.exe
# itself (a proxy, the systemd session) and is dropped, so it can never be taken
# for a user name or a file. While it waits, a line says it is still working.
function Invoke-WslCapture([string[]]$WslArgs) {
    $result = [pscustomobject]@{ Code = -1; Text = ''; Err = '' }
    if (-not $script:WslProgram) {
        $result.Err = 'wsl.exe was not found in the Windows folder.'
        $script:LastWsl = $result
        return $result
    }
    try {
        $p = Start-Program $script:WslProgram (ConvertTo-ArgumentString $WslArgs) 'capture'
        $p.StandardInput.Close()
        $outStream = New-Object IO.MemoryStream
        $errStream = New-Object IO.MemoryStream
        $outTask = $p.StandardOutput.BaseStream.CopyToAsync($outStream)
        $errTask = $p.StandardError.BaseStream.CopyToAsync($errStream)
        $waited = 0
        $finished = $true
        while (-not $p.WaitForExit($script:WslPatienceMs)) {
            $waited += $script:WslPatienceMs
            if ($waited -ge $script:WslTimeoutMs) { $finished = $false; break }
            $script:StillWorking++
            Say 'Still working, please wait...'
        }
        if (-not $finished) {
            try { $p.Kill() } catch { }
            $result = [pscustomobject]@{ Code = -2; Text = ''; Err = 'It did not answer in time.' }
        } else {
            $p.WaitForExit()
            [void][Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($outTask, $errTask), 10000)
            $out = ((ConvertFrom-ProgramBytes $outStream.ToArray()) -replace "`0", '') -replace "`r", ''
            $lines = @($out -split "`n" | Where-Object { $_ -notmatch '^wsl: ' })
            $err = ((ConvertFrom-ProgramBytes $errStream.ToArray()) -replace "`0", '') -replace "`r", ''
            $result = [pscustomobject]@{ Code = [int]$p.ExitCode; Text = (($lines -join "`n").Trim()); Err = $err.Trim() }
        }
        $p.Dispose()
    } catch {
        $result = [pscustomobject]@{ Code = -1; Text = ''; Err = "$($_.Exception.Message)" }
    }
    $script:LastWsl = $result
    return $result
}

# A short note on the last wsl.exe call, for messages: " (code 1: first line)".
function Get-WslNote {
    $r = $script:LastWsl
    if ($null -eq $r) { return '' }
    $say = "$($r.Err)"
    if ($say.Trim() -eq '') { $say = "$($r.Text)" }
    $line = (($say -split "`n") | Where-Object { $_.Trim() -ne '' } | Select-Object -First 1)
    if ($line -and $line.Length -gt 120) { $line = $line.Substring(0, 120) }
    if ($line) { return " (code $($r.Code): $($line.Trim()))" }
    return " (code $($r.Code))"
}

function Test-WslProgram { return [bool]($script:WslProgram -and (Test-Path -LiteralPath $script:WslProgram -PathType Leaf)) }

# WSL answers. Either wsl --status or wsl --list working counts (--status can
# fail on a PC that has WSL but no Linux installed yet, and that must not be
# read as "WSL is off").
# Windows feature state as number (1 = on, 2 = off, 3 = absent), without administrator rights.
# $null when it cannot be told (no answer, an error): that never counts as "off". In test
# mode the real PC is never asked; a test sets $script:TestFeatureStates.
$script:TestFeatureStates = @{}
function Get-OptionalFeatureState([string]$Name) {
    if ($script:StubFolder -or $env:SOA_TEST_NO_ELEVATE) {
        if ($script:TestFeatureStates.ContainsKey($Name)) { return $script:TestFeatureStates[$Name] }
        return $null
    }
    try {
        $f = Get-CimInstance -ClassName Win32_OptionalFeature -Filter "Name='$Name'" -OperationTimeoutSec 15 -ErrorAction Stop | Select-Object -First 1
        if ($f) { return [int]$f.InstallState }
    } catch { }
    return $null
}
# $false only when Virtual Machine Platform is known to be off. The optional feature "Windows
# Subsystem for Linux" is NOT asked: a healthy modern WSL install (the one "wsl --install
# --no-distribution" puts in) has it switched off and runs WSL 2 without it.
function Test-WslFeaturesOn {
    $state = Get-OptionalFeatureState 'VirtualMachinePlatform'
    if ($null -ne $state -and $state -ne 1) { return $false }
    return $true
}
# wsl.exe answering is not enough: with the WSL package installed and Virtual Machine
# Platform off, "wsl --status" and "wsl -l -q" both exit 0 but nothing can start.
function Test-WslReady {
    if (-not (Test-WslProgram)) { return $false }
    $answers = ((Invoke-WslCapture @('--status')).Code -eq 0) -or ((Invoke-WslCapture @('-l', '-q')).Code -eq 0)
    if (-not $answers) { return $false }
    return (Test-WslFeaturesOn)
}

function Test-DistroInstalled {
    if (-not (Test-WslProgram)) { return $false }
    $list = Invoke-WslCapture @('-l', '-q')
    if ($list.Code -ne 0) { return $false }
    foreach ($name in ($list.Text -split "`n")) { if ($name.Trim() -ieq $Distro) { return $true } }
    return $false
}

# The Linux user that Ubuntu starts as: its name, or '' when it cannot be read.
function Get-LinuxUser {
    $r = Invoke-WslCapture @('-d', $Distro, '--exec', 'id', '-un')
    if ($r.Code -ne 0) { return '' }
    return $r.Text.Trim()
}

function Test-Elevated {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    return ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# ---- stage 1: checks (run on EVERY start, never skipped) ----------------------

function Invoke-Checks {
    $build = [Environment]::OSVersion.Version.Build
    if ($build -lt $MinBuild) {
        Stop-Setup "This Windows (build $build) is too old for WSL 2. Windows 10 version 2004 (build $MinBuild) or newer is needed."
    }
    Ok "Windows build $build is new enough."
    if (-not [Environment]::Is64BitOperatingSystem) { Stop-Setup 'WSL needs a 64-bit Windows.' }
    if (Test-Elevated) {
        Stop-Setup 'Please run this as yourself, not as administrator. It asks for administrator rights only when it must. Close this window and open it normally.'
    }
    Ok 'Running as you, not as administrator. Good.'
    if ($DryRun) { Say "Progress would be kept in: $StateFile" }
}

# ---- stage 2: the WSL feature (the only one that elevates) -----------------------

# 0 = fine, 3010 = fine but Windows must restart, anything else (including
# nothing at all, which is what a cancelled prompt leaves) = failed.
function Resolve-FeatureExit($Code) {
    if ($null -eq $Code -or $Code -isnot [int]) { return 'fail' }
    if ($Code -eq 0) { return 'ok' }
    if ($Code -eq 3010 -or $Code -eq -2147023278) { return 'restart' }
    return 'fail'
}

# Milliseconds since Windows started, from the system clock counter (a second
# way to know, independent of WMI). -1 when it cannot be read.
function ConvertTo-UptimeMs([int64]$Ticks, [int64]$PerSecond) {
    if ($PerSecond -le 0 -or $Ticks -lt 0) { return -1 }
    return ([double]$Ticks / [double]$PerSecond * 1000)
}
function Get-UptimeMs {
    try { return (ConvertTo-UptimeMs ([System.Diagnostics.Stopwatch]::GetTimestamp()) ([System.Diagnostics.Stopwatch]::Frequency)) }
    catch { return -1 }
}

# A note of which start of Windows this is: the boot time from WMI ('cim:...'),
# or else the clock minus the uptime ('up:...'). '' when neither can be read.
function Get-BootStamp {
    try {
        $boot = (Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).LastBootUpTime
        if ($boot) { return 'cim:' + $boot.ToUniversalTime().ToString('o') }
    } catch { }
    $ms = Get-UptimeMs
    if ($ms -gt 0) { return 'up:' + (Get-Date).ToUniversalTime().AddMilliseconds(-$ms).ToString('o') }
    return ''
}

function ConvertFrom-BootStamp([string]$Stamp) {
    if ($Stamp -notmatch '^(cim|up):(.+)$') { return $null }
    $when = [DateTime]::MinValue
    if ([DateTime]::TryParse($Matches[2], [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind, [ref]$when)) { return $when.ToUniversalTime() }
    return $null
}

# 'same' (no restart since), 'different' (restarted) or 'unknown' (one of the
# two could not be read). Two readings from the same boot differ by seconds at
# most, so two minutes apart is the same start of Windows.
function Compare-BootStamp([string]$Before, [string]$Now) {
    $a = ConvertFrom-BootStamp $Before
    $b = ConvertFrom-BootStamp $Now
    if ($null -eq $a -or $null -eq $b) { return 'unknown' }
    if ([Math]::Abs(($a - $b).TotalSeconds) -le 120) { return 'same' }
    return 'different'
}

# Has a restart been asked for and not happened yet? Checked on every run,
# before any stage is skipped. When it cannot be told, setup carries on to the
# WSL check itself (which is what really matters) instead of asking again forever.
function Assert-NoPendingRestart {
    $saved = Get-Saved
    if (-not $saved['restart-after']) { return }
    $verdict = Compare-BootStamp $saved['restart-after'] (Get-BootStamp)
    if ($verdict -eq 'same') {
        Stop-Setup 'Windows still needs a restart to finish switching on WSL. Please restart, then run this again.'
    }
    if ($verdict -eq 'unknown') {
        Warn 'Windows would not say when it last started, so I cannot tell if it restarted.'
        Say 'Carrying on. If WSL then says it still needs a restart, restart your PC and run this again.'
    }
    Save-Value 'restart-after' ''
}

# Note which start of Windows this was, so the next run can tell a restart happened.
function Save-RestartMarker {
    $stamp = Get-BootStamp
    Save-Value 'restart-after' $(if ($stamp) { $stamp } else { 'unreadable' })
}

# ---- a step that must not hang for ever, and WSL's installer with a space in the temp folder ----

$script:ElevatedLimitMs = 60 * 60 * 1000
$script:WaitSliceMs = 60 * 1000

# Wait for a process WE started. At the limit, stop that process object (never a
# program found by name) and say so plainly. An elevated process may refuse to be
# stopped by a normal one; then the message says it may still be running.
function Wait-ForOurProcess($Process, [int]$LimitMs, [string]$What) {
    $waited = 0
    while ($waited -lt $LimitMs) {
        $slice = [Math]::Min($script:WaitSliceMs, $LimitMs - $waited)
        if ($Process.WaitForExit($slice)) { $Process.WaitForExit(); return }
        $waited += $slice
        if ($waited -lt $LimitMs) { Say ("  Still working: waiting for Windows to $What ({0} min so far)..." -f [int][Math]::Round($waited / 60000)) }
    }
    $stopped = $false
    try { $Process.Kill(); $stopped = $true } catch { }
    $minutes = [Math]::Max(1, [int][Math]::Round($LimitMs / 60000))
    $unit = $(if ($minutes -eq 1) { 'minute' } else { 'minutes' })
    $tail = $(if ($stopped) { 'That step was stopped.' } else { 'It may still be running in the background. Give it more time, or restart your PC.' })
    Stop-Setup "Windows is taking too long to $What (more than $minutes $unit), so setup stopped waiting. $tail Then run this again."
}

# The elevated step we started is remembered (its process number and when it started), so a
# later run can tell it is still going and start nothing new.
$script:SwitchOnProcessName = 'powershell'
# When the process started (UTC), or $null when Windows will not say (a normal process often
# may not read an elevated one's start time). A test replaces this to drive both cases.
function Get-ProcessStartTime($Process) {
    try { return $Process.StartTime.ToUniversalTime() } catch { return $null }
}
$script:SwitchOnRecordLimitMs = 75 * 60 * 1000
function Save-SwitchOnProcess($Process) {
    $now = (Get-Date).ToUniversalTime().Ticks
    $started = $now; $known = 0
    $startTime = Get-ProcessStartTime $Process
    if ($startTime) { $started = $startTime.Ticks; $known = 1 }
    $boot = Get-BootStamp
    Save-Value 'switch-on-process' ("{0}|{1}|{2}|{3}|{4}" -f $Process.Id, $started, $known, $now, $boot)
}
# True only for the very process we started, in this same start of Windows. A record from another
# start of Windows, a process that has gone, or another process with that number is dropped. When
# the start time of an elevated process cannot be read, the record is trusted for 75 minutes after it
# was saved (the limit of the step) and then dropped with a plain line.
function Test-SwitchOnRunning {
    $saved = (Get-Saved)['switch-on-process']
    if (-not $saved) { return $false }
    if (-not ($saved -match '^(\d+)\|(\d+)\|([01])\|(\d+)\|(.*)$')) { Save-Value 'switch-on-process' ''; return $false }
    $id = [int]$Matches[1]; $ticks = [int64]$Matches[2]; $known = ($Matches[3] -eq '1'); $savedAt = [int64]$Matches[4]; $boot = $Matches[5]
    if ($boot -and (Compare-BootStamp $boot (Get-BootStamp)) -eq 'different') { Save-Value 'switch-on-process' ''; return $false }
    $proc = $null
    try { $proc = Get-Process -Id $id -ErrorAction Stop } catch { Save-Value 'switch-on-process' ''; return $false }
    try { if ($proc.HasExited) { Save-Value 'switch-on-process' ''; return $false } } catch { }
    $start = Get-ProcessStartTime $proc
    if ($start -and $known) {
        $then = (New-Object DateTime $ticks, 'Utc')
        if ([Math]::Abs(($start - $then).TotalSeconds) -lt 5) { return $true }
        Save-Value 'switch-on-process' ''
        return $false
    }
    # the start time was not known when the note was made, or cannot be read now
    $ageMs = ((Get-Date).ToUniversalTime() - (New-Object DateTime $savedAt, 'Utc')).TotalMilliseconds
    if ($ageMs -gt $script:SwitchOnRecordLimitMs) {
        Say 'An old note about WSL being switched on was dropped: it is more than 75 minutes old.'
        Save-Value 'switch-on-process' ''
        return $false
    }
    return ($proc.ProcessName -eq $script:SwitchOnProcessName)
}

# WSL's own installer runs its installer program with the log path unquoted, so a space in
# the temp folder (a user folder like "John Smith") makes it wait for ever. This is for the
# normal (not elevated) Ubuntu install: when TEMP or TMP has a space, both point at a folder
# with no space that this run makes in ONE call with its access list (this user, SYSTEM and
# administrators), and removes afterwards. The elevated switch-on does the same inside the
# elevated command itself (Get-ElevatedSwitchOnScript), because it cannot inherit TEMP.
$script:SafeTempBase = ''
function Test-HasSpace([string]$Path) { return [bool]($Path -match '\s') }

function Assert-RealFolder([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if (-not $item.PSIsContainer) { throw "$Path is not a folder" }
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "$Path is a link, not a real folder" }
    $owner = (Get-Acl -LiteralPath $Path).Owner
    $me = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    if (@($me, 'BUILTIN\Administrators', 'NT AUTHORITY\SYSTEM', 'NT SERVICE\TrustedInstaller') -notcontains $owner) { throw "$Path belongs to $owner" }
}

function New-PrivateTempFolder {
    $base = $script:SafeTempBase
    if (-not $base) { $base = Join-Path $env:ProgramData 'SonOfAnton' }
    $root = Join-Path $base 'tmp'
    foreach ($d in @($base, $root)) {
        if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -ErrorAction Stop | Out-Null }
        Assert-RealFolder $d
    }
    $leaf = Join-Path $root ([guid]::NewGuid().ToString('N'))
    if (Test-Path -LiteralPath $leaf) { throw "$leaf already exists" }
    # made in ONE call with its access list (this user, SYSTEM, administrators; nothing inherited),
    # so there is no moment when someone else could put anything in it
    $sec = New-Object Security.AccessControl.DirectorySecurity
    $sec.SetAccessRuleProtection($true, $false)
    $sids = @([Security.Principal.WindowsIdentity]::GetCurrent().User, (New-Object Security.Principal.SecurityIdentifier 'S-1-5-18'), (New-Object Security.Principal.SecurityIdentifier 'S-1-5-32-544'))
    foreach ($sid in $sids) {
        $sec.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($sid, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')))
    }
    [void][IO.Directory]::CreateDirectory($leaf, $sec)
    Assert-RealFolder $leaf
    if (@(Get-ChildItem -LiteralPath $leaf -Force).Count -ne 0) { throw "$leaf was not empty" }
    if (Test-HasSpace $leaf) { throw "$leaf has a space in it" }
    return $leaf
}

function Invoke-WithSafeTemp([scriptblock]$Action) {
    if (-not ((Test-HasSpace $env:TEMP) -or (Test-HasSpace $env:TMP))) { return ($null | ForEach-Object -Process $Action) }
    $folder = ''
    try { $folder = New-PrivateTempFolder }
    catch { Stop-Setup "Your Windows user folder has a space in its name, and WSL's installer cannot cope with that. Setup could not make a safe temporary folder to work around it ($($_.Exception.Message)). Please run this from a Windows user whose name has no space, or ask for help." }
    Say 'Your Windows user folder has a space in its name, which stops WSL''s installer. Using a private temporary folder for this step.'
    $oldTemp = $env:TEMP; $oldTmp = $env:TMP
    $env:TEMP = $folder; $env:TMP = $folder
    try { return ($null | ForEach-Object -Process $Action) }
    finally {
        $env:TEMP = $oldTemp; $env:TMP = $oldTmp
        Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Stop-ForRestart {
    Save-RestartMarker
    Say ''
    Warn 'WSL is switched on, but Windows needs to restart first.'
    Say 'Please restart your PC, then run this setup again. It carries on where it stopped.'
    Remove-FetchFolder
    Exit-SetupLock
    exit 0
}

# The text the ELEVATED PowerShell runs. It is fixed text (no value from here is pasted into it).
# Elevation starts a process with its own fresh environment, so TEMP and TMP cannot be passed on;
# the elevated side makes its own private working folder and sets them itself, every time:
# a new random folder under the Windows folder, made in one call with an access list for SYSTEM
# and administrators only (nothing inherited), checked to be empty and not a link, removed
# afterwards. WSL's installer hangs when TEMP has a space in it; this folder never has one.
# Exit code: wsl.exe's own, or 90 when the working folder could not be made safely.
function ConvertTo-DataText([string]$Value) {
    return [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($Value))
}
function Get-ElevatedSwitchOnScript {
    return @'
$ErrorActionPreference = 'Stop'
# exit codes: wsl.exe's own (0, 3010 and -2147023278, a restart is needed, mean it worked); 90 = no safe working folder;
# 91 = wsl.exe not found or not started; 92 = it failed and the record could not be kept;
# 93 = the download came back empty (an installer of 0 bytes, or error 1619);
# 99 = wsl.exe itself exited with 90 to 93
$code = 90
$reason = ''
$folder = $null
$failed = $true
$logDir = Join-Path $env:ProgramData 'SonOfAnton-logs'
$wsl = Join-Path $env:SystemRoot 'System32\wsl.exe'
$base = Join-Path $env:SystemRoot 'Temp'
function Read-Data([string]$Text) { return [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($Text)) }
function New-ProtectedSecurity {
    $sec = New-Object System.Security.AccessControl.DirectorySecurity
    $sec.SetAccessRuleProtection($true, $false)
    foreach ($sid in 'S-1-5-18', 'S-1-5-32-544') {
        $id = New-Object System.Security.Principal.SecurityIdentifier $sid
        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule($id, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
        $sec.AddAccessRule($rule)
    }
    return $sec
}
try {
    $me = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $isAdmin = ([System.Security.Principal.WindowsPrincipal]$me).IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($dataWsl) { $wsl = Read-Data $dataWsl }
    if ($dataBase) { $base = Read-Data $dataBase }
    if ($dataLogs) { $logDir = Read-Data $dataLogs }
    if ($dataWsl -or $dataBase -or $dataLogs) {
        # test-only values: never honoured in a really elevated process unless the stand-in folder says so
        if ($isAdmin -and -not (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $wsl) 'soa-test-stubs.marker') -PathType Leaf)) { throw 'test-only values are not allowed here' }
    }
    $code = 91
    if (-not (Test-Path -LiteralPath $wsl -PathType Leaf)) { throw "wsl.exe was not found at $wsl" }
    $code = 90
    $folder = Join-Path $base ('soa-' + [guid]::NewGuid().ToString('N'))
    if (Test-Path -LiteralPath $folder) { throw 'the working folder already exists' }
    [void][System.IO.Directory]::CreateDirectory($folder, (New-ProtectedSecurity))
    $item = Get-Item -LiteralPath $folder -Force
    $acl = Get-Acl -LiteralPath $folder
    if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -or @(Get-ChildItem -LiteralPath $folder -Force).Count -ne 0 -or -not $acl.AreAccessRulesProtected -or $acl.Access.Count -ne 2) { throw 'the working folder is not as expected' }
    $env:TEMP = $folder
    $env:TMP = $folder
    Write-Host 'Switching on WSL. This can take several minutes. Please wait...'
    $code = 91
    $p = Start-Process -FilePath $wsl -ArgumentList '--install --no-distribution' -PassThru -NoNewWindow
    $null = $p.Handle
    $p.WaitForExit()
    $code = [int]$p.ExitCode
    if ($code -eq 0 -or $code -eq 3010 -or $code -eq -2147023278) { $failed = $false }
    else {
        $reason = "wsl.exe exited with code $code"
        if ($code -ge 90 -and $code -le 93) { $code = 99 }
        # an empty download: an installer file of 0 bytes, or the installer's own error 1619
        $empty = $false
        try {
            if (@(Get-ChildItem -LiteralPath $folder -Filter '*.msi' -Force | Where-Object { $_.Length -eq 0 }).Count -gt 0) { $empty = $true }
            $wslLog = Join-Path $folder 'wsl-install-logs.txt'
            if ((Test-Path -LiteralPath $wslLog -PathType Leaf) -and ((Get-Content -LiteralPath $wslLog -Raw) -match '(?m)(MainEngineThread is returning|Installation success or error status:)\s*1619\b')) { $empty = $true }
        } catch { }
        if ($empty) { $code = 93; $reason = $reason + ' (the download came back empty: the installer file has 0 bytes, or error 1619)' }
    }
} catch {
    $reason = $_.Exception.Message
}
if ($failed) {
    Write-Host ('Could not switch on WSL: ' + $reason)
    try {
        if (-not (Test-Path -LiteralPath $logDir)) { [void][System.IO.Directory]::CreateDirectory($logDir, (New-ProtectedSecurity)) }
        $li = Get-Item -LiteralPath $logDir -Force
        $la = Get-Acl -LiteralPath $logDir
        $owners = @('BUILTIN\Administrators', 'NT AUTHORITY\SYSTEM', $me.Name)
        if (($li.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -or -not $la.AreAccessRulesProtected -or $la.Access.Count -ne 2 -or $owners -notcontains $la.Owner) { throw 'the log folder is not as expected' }
        $text = 'Switch-on of WSL, ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + [Environment]::NewLine + $reason + [Environment]::NewLine
        if ($folder) {
            $wslLog = Join-Path $folder 'wsl-install-logs.txt'
            if (Test-Path -LiteralPath $wslLog -PathType Leaf) { $text += [Environment]::NewLine + (Get-Content -LiteralPath $wslLog -Raw) }
        }
        $name = 'switch-on-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6) + '.log'
        [System.IO.File]::WriteAllText((Join-Path $logDir $name), $text)
    } catch {
        Write-Host ('Could not keep the log: ' + $_.Exception.Message)
        $code = 92
    }
}
if ($folder -and (Test-Path -LiteralPath $folder)) { Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue }
exit $code
'@
}

# The arguments for the elevated PowerShell: the fixed script above, encoded.
# The three values are empty in real use (the script then uses the Windows folder and
# %ProgramData%); a test passes a stand-in, a base folder and a log folder. They travel as
# encoded data, never as script text, and a really elevated script ignores them unless
# the stand-in folder holds the test marker.
function Get-ElevatedSwitchOnArguments([string]$WslPath = '', [string]$BaseFolder = '', [string]$LogFolder = '') {
    $data = "`$dataWsl = '" + (ConvertTo-DataText $WslPath) + "'; `$dataBase = '" + (ConvertTo-DataText $BaseFolder) + "'; `$dataLogs = '" + (ConvertTo-DataText $LogFolder) + "'`n"
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($data + (Get-ElevatedSwitchOnScript)))
    return "-NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand $encoded"
}

# Plain words for what the elevated switch-on returned, and where the record is kept.
function Get-SwitchOnLogFolder { return (Join-Path $env:ProgramData 'SonOfAnton-logs') }
function Get-SwitchOnFailureText($Code) {
    $where = " An administrator can read what Windows said in the newest switch-on file in $(Get-SwitchOnLogFolder)."
    if ($Code -eq 90) { return "Windows would not let setup make a safe working folder for this step, so nothing was switched on.$where" }
    if ($Code -eq 91) { return "Setup could not start wsl.exe to switch WSL on.$where" }
    if ($Code -eq 92) { return "Switching on WSL did not work, and setup could not keep the record of what Windows said. Try the steps at https://aka.ms/wsl, then run this again." }
    if ($Code -eq 93) { return "Windows could not download WSL just now (the download came back empty). Check the internet connection, restart the computer, then run Setup again. What Windows said is kept in the newest switch-on file in $(Get-SwitchOnLogFolder)." }
    if ($Code -eq 99) { return "Switching on WSL did not work (wsl.exe gave an unusual code).$where Try the steps at https://aka.ms/wsl, then run this again." }
    return "Switching on WSL did not work (wsl.exe exited with code $Code).$where Try the steps at https://aka.ms/wsl, then run this again."
}

# Windows PowerShell by its full path (the 64-bit one, so the elevated side sees the real System32).
function Get-PowerShellPath {
    $root = $env:SystemRoot
    if (-not $root) { return '' }
    $folder = 'System32'
    if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) { $folder = 'Sysnative' }
    $path = Join-Path (Join-Path (Join-Path $root $folder) 'WindowsPowerShell\v1.0') 'powershell.exe'
    if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
    return ''
}

# The one elevated step. Returns the exit code, or stops with "cancelled".
# TEST ONLY: when the variable SOA_TEST_NO_ELEVATE is set this REFUSES to ask
# for administrator rights (it can only ever refuse, so setting it by accident
# is safe). Every test harness sets it.
function Start-ElevatedWsl {
    if ($env:SOA_TEST_NO_ELEVATE) { Stop-Setup 'Test mode: not asking for administrator rights.' }
    if (-not (Test-WslProgram)) { Stop-Setup 'wsl.exe was not found in the Windows folder, so WSL cannot be switched on here. This Windows may be too old or damaged for WSL.' }
    $ps = Get-PowerShellPath
    if (-not $ps) { Stop-Setup 'Windows PowerShell was not found in the Windows folder, so WSL cannot be switched on here.' }
    $p = $null
    try {
        $p = Start-Program $ps (Get-ElevatedSwitchOnArguments) 'elevated'
    } catch {
        if ($_.Exception.Message -like 'TEST MODE*') { throw }
        Stop-Setup 'The permission prompt was cancelled, so WSL was not switched on. Run this again and choose Yes when Windows asks.'
    }
    if ($null -eq $p) { Stop-Setup 'The permission prompt was cancelled, so WSL was not switched on.' }
    Save-SwitchOnProcess $p
    Wait-ForOurProcess $p $script:ElevatedLimitMs 'switch WSL on'
    Save-Value 'switch-on-process' ''
    return $p.ExitCode
}

# 'feature-on' remembers that WSL was switched on, so a restart is not asked for
# again and again when wsl --status keeps failing before any Linux is installed.
# It holds the boot stamp of the switch-on ('after:' and the boot stamp once the
# first run after a restart has gone on). Each row of what happens:
#   WSL ready                                  -> carry on, marker cleared
#   not ready, no marker                       -> ask to switch on (UAC), save the marker, restart
#   not ready, marker, no restart since        -> stop: please restart
#   not ready, marker, restarted (or unknown)  -> carry on once, marker becomes 'after:<boot>'
#   not ready, 'after:', same boot             -> carry on
#   not ready, 'after:', a later boot          -> clear the marker, stop: Windows did not switch WSL on
# So the switch-on is asked for at most once in two boots.
# What to say when WSL still does not work after a restart. With Virtual Machine Platform known to be
# on, asking for it to be ticked would be wrong: the firmware is the likely cause.
function Get-NotSwitchedOnText {
    if ((Get-OptionalFeatureState 'VirtualMachinePlatform') -eq 1) {
        return 'Windows says Virtual Machine Platform is on, but WSL still does not start. Virtualization may be switched off in the computer''s firmware (BIOS/UEFI) settings; see aka.ms/wsl for help.'
    }
    return 'Windows did not switch WSL on, even after a restart. Two things to check. First, open "Turn Windows features on or off", tick "Virtual Machine Platform", and restart. Second, virtualization may be switched off in your computer''s own start-up settings (BIOS or UEFI): look for a setting called Virtualization, Intel VT-x or AMD-V and switch it on. Then run this again.'
}
function Resolve-FeatureMarker([string]$Value) {
    $after = $Value.StartsWith('after:')
    $stamp = $Value -replace '^after:', ''
    $now = Get-BootStamp
    $verdict = Compare-BootStamp $stamp $now
    if ($verdict -eq 'same' -and -not $after) {
        Stop-Setup 'Windows has not restarted since WSL was switched on. Please restart your PC, then run this again.'
    }
    if ($after -and $verdict -eq 'different') {
        Save-Value 'feature-on' ''
        Stop-Setup (Get-NotSwitchedOnText)
    }
    if (-not $after) { Save-Value 'feature-on' ('after:' + $(if ($now) { $now } else { 'unreadable' })) }
    Warn 'WSL was switched on earlier, but it does not report itself ready yet. That is normal before Ubuntu is installed.'
    Say 'Carrying on. If a later step says WSL needs a restart, restart your PC and run this again.'
}

function Invoke-WslFeature {
    $marker = (Get-Saved)['feature-on']
    if (-not $DryRun -and (Test-SwitchOnRunning)) { Stop-Setup 'Windows is still switching WSL on: wait for it to finish, then run this again.' }
    if (Test-WslReady) {
        Ok 'WSL is already switched on.'
        if ($marker -and -not $DryRun) { Save-Value 'feature-on' '' }
        return
    }
    if ($marker) { Resolve-FeatureMarker $marker; return }
    Say 'WSL (Windows Subsystem for Linux) lets Windows run Linux programs. It is not on yet.'
    Say 'Windows will ask for your permission once, to switch it on.'
    if (-not (Confirm-Step 'Switch on WSL now?' $true)) { Stop-Setup 'OK. Run this again whenever you want to continue.' }
    if ($DryRun) { Dry 'run as administrator (the only elevated step): wsl.exe --install --no-distribution'; return }
    $code = Start-ElevatedWsl
    $result = Resolve-FeatureExit $code
    if ($result -eq 'fail') { Stop-Setup (Get-SwitchOnFailureText $code) }
    $stamp = Get-BootStamp
    Save-Value 'feature-on' $(if ($stamp) { $stamp } else { 'unreadable' })
    # The switch-on step ran in this boot, so Windows needs a restart whatever 'wsl --status'
    # says now: it answered "all fine" (exit 0) while virtualization was still off and a restart
    # was pending. So: always save the boot marker and ask, and never try Ubuntu in this boot.
    Stop-ForRestart
}

# ---- stage 3: Ubuntu (installed and first run as YOU) ----------------------------

# Ubuntu failed to install or start. If WSL was switched on in THIS boot and Windows has not
# restarted since, that is the likely reason ("no distribution" and similar): say so, save
# the restart marker and stop, in plain words. After a restart (marker 'after:' or empty)
# this does nothing, so it cannot loop.
function Stop-IfRestartStillPending {
    $m = (Get-Saved)['feature-on']
    if (-not $m -or $m.StartsWith('after:')) { return }
    if ((Compare-BootStamp $m (Get-BootStamp)) -eq 'same') { Stop-ForRestart }
}

# The first start of the new Linux can fail once right after a restart and then work (wsl.exe
# prints a raw error such as "The distribution failed to start"). So its output is captured, not
# shown; on a failure setup waits 5 seconds and tries again, up to 3 tries in all, saying
# "still starting" once. wsl.exe's own text is shown only if the last try fails too (Get-WslNote).
$script:StartRetryWaitSec = 5
function Start-DistroFirstTime {
    for ($try = 1; $try -le 3; $try++) {
        if ((Invoke-WslCapture @('-d', $Distro, '--exec', 'true')).Code -eq 0) { return $true }
        if ($try -eq 1) { Say "$Distro is still starting..." }
        if ($try -lt 3) { Start-Sleep -Seconds $script:StartRetryWaitSec }
    }
    return $false
}

function Invoke-UbuntuInstall {
    if (Test-DistroInstalled) { Ok "$Distro is already installed."; return }
    Say "Installing $Distro (a free Linux, about 1 GB). This can take a few minutes."
    Say "A 'Welcome to WSL' window may open. You can close it; setup carries on here."
    if ($DryRun) { Dry "wsl.exe --install -d $Distro --no-launch"; Dry "wsl.exe -d $Distro --exec true   (first start, as you)"; return }
    $code = Invoke-WithSafeTemp { Invoke-Native $script:WslProgram @('--install', '-d', $Distro, '--no-launch') }
    if ($code -ne 0) { Stop-IfRestartStillPending; Stop-Setup "Installing $Distro did not work (code $code). If WSL needs a restart, restart your PC. If WSL was turned off or removed since, run this again with -Reset. Otherwise run this again, or see https://aka.ms/wsl." }
    Say "Starting $Distro for the first time. If it asks for a user name and password, pick ones you will remember."
    $started = Start-DistroFirstTime
    $note = Get-WslNote
    if (-not $started -and -not (Test-DistroInstalled)) { Stop-IfRestartStillPending; Stop-Setup "$Distro did not start$note. If Windows needs a restart, restart your PC. Then run this again." }
    Ok "$Distro is installed."
}

# ---- stage 4: a normal (non-root) Linux user ---------------------------------------

function Get-SuggestedUser {
    $name = ($env:USERNAME + '').ToLower() -replace '[^a-z0-9_-]', ''
    if ($name -notmatch '^[a-z]') { $name = 'user' }
    if ($name.Length -gt 30) { $name = $name.Substring(0, 30) }
    return $name
}

function Read-LinuxUserName {
    $suggested = Get-SuggestedUser
    while ($true) {
        $typed = (Read-Host "  Choose a Linux user name (lowercase letters and numbers) [$suggested]").Trim()
        if ($typed -eq '') { $typed = $suggested }
        if ($typed -match '^[a-z][a-z0-9_-]{0,30}$' -and $typed -ne 'root') { return $typed }
        Warn 'Use lowercase letters, numbers, - or _, starting with a letter.'
    }
}

# Text of /etc/wsl.conf with [user] default=NAME, keeping every other line and
# section. Handles: no file, no [user] section, a [user] section with or
# without a default line (for example default=root).
function Set-WslConfDefaultUser([string]$Text, [string]$User) {
    $lines = @()
    if ($Text) { $lines = @($Text -replace "`r", '' -split "`n") }
    while ($lines.Count -gt 0 -and $lines[-1] -eq '') { $lines = @($lines | Select-Object -First ($lines.Count - 1)) }
    $out = New-Object System.Collections.Generic.List[string]
    $inUser = $false; $sawUser = $false; $set = $false
    foreach ($line in $lines) {
        if ($line -match '^\s*\[(.+)\]\s*$') {
            if ($inUser -and -not $set) { $out.Add("default=$User"); $set = $true }
            $inUser = ($Matches[1].Trim().ToLower() -eq 'user')
            if ($inUser) { $sawUser = $true }
            $out.Add($line); continue
        }
        if ($inUser -and $line -match '^\s*default\s*=') {
            if (-not $set) { $out.Add("default=$User"); $set = $true }
            continue
        }
        $out.Add($line)
    }
    if ($inUser -and -not $set) { $out.Add("default=$User"); $set = $true }
    if (-not $sawUser) {
        if ($out.Count -gt 0) { $out.Add('') }
        $out.Add('[user]'); $out.Add("default=$User")
    }
    return (($out -join "`n") + "`n")
}

# Run a command as root inside Ubuntu. Returns exactly one Boolean, whatever
# the command prints (that goes to the screen).
function Invoke-AsRoot([string[]]$CommandArgs) {
    $result = @(Invoke-Native $script:WslProgram (@('-d', $Distro, '-u', 'root', '--exec') + $CommandArgs))
    $code = $result[$result.Count - 1]
    return [bool]($code -is [int] -and $code -eq 0)
}

function Test-LinuxAccount([string]$Name) {
    $r = Invoke-WslCapture (@('-d', $Distro, '-u', 'root', '--exec', 'id', '-u', $Name))
    return ($r.Code -eq 0)
}

# Has the account a usable password? passwd -S prints "name P ..." when it does.
function Test-LinuxPassword([string]$Name) {
    $r = Invoke-WslCapture (@('-d', $Distro, '-u', 'root', '--exec', 'passwd', '-S', $Name))
    return ($r.Code -eq 0 -and $r.Text -match "^$([regex]::Escape($Name))\s+P\b")
}

function Test-LinuxSudo([string]$Name) {
    $r = Invoke-WslCapture (@('-d', $Distro, '-u', 'root', '--exec', 'id', '-nG', $Name))
    return ($r.Code -eq 0 -and (($r.Text -split '\s+') -contains 'sudo'))
}

# /etc/wsl.conf as text. '' when there is no such file; STOPS when it exists
# but cannot be read (a read failure is never treated as "no file"). It is
# read as base64 so every character comes through unharmed.
function Read-WslConf {
    $exists = Invoke-WslCapture @('-d', $Distro, '-u', 'root', '--exec', 'test', '-e', '/etc/wsl.conf')
    if ($exists.Code -eq 1) { return '' }
    if ($exists.Code -ne 0) { Stop-Setup "Could not look at /etc/wsl.conf inside $Distro (code $($exists.Code)). Nothing was changed." }
    $r = Invoke-WslCapture @('-d', $Distro, '-u', 'root', '--exec', 'base64', '-w0', '/etc/wsl.conf')
    if ($r.Code -ne 0) { Stop-Setup 'Could not read /etc/wsl.conf. Nothing was changed.' }
    return [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($r.Text))
}

# The shell commands that replace the file safely: write a sibling file,
# check it, keep a backup of the old one, then move it into place in one step.
# (The user name was checked earlier: lowercase letters, digits, - and _.)
function Get-WslConfWriteScript([string]$Text, [string]$User, [string]$Dir = '/etc') {
    $b64 = [Convert]::ToBase64String((New-Object Text.UTF8Encoding($false)).GetBytes($Text))
    return ('set -e; cd ' + $Dir + '; echo ' + $b64 + ' | base64 -d > wsl.conf.soa-new; ' +
        'grep -qxF default=' + $User + ' wsl.conf.soa-new; ' +
        'if [ -f wsl.conf ]; then cp -p wsl.conf wsl.conf.soa-backup-$(date +%s); fi; ' +
        'mv wsl.conf.soa-new wsl.conf')
}

function Write-WslConf([string]$User) {
    $new = Set-WslConfDefaultUser (Read-WslConf) $User
    return (Invoke-AsRoot @('sh', '-c', (Get-WslConfWriteScript $new $User)))
}

# Account, password, sudo and a non-root default: all four, or it is not accepted.
function Confirm-LinuxUserReady([string]$Name) {
    if (-not (Test-LinuxAccount $Name)) { return $false }
    if (-not (Test-LinuxPassword $Name)) { return $false }
    if (-not (Test-LinuxSudo $Name)) { return $false }
    return ((Get-LinuxUser) -eq $Name -and (Get-LinuxUserId) -gt 0)
}

# Make (or finish making) a normal user, so a closed window half way is fine.
function New-LinuxUser {
    Say "$Distro has no everyday user yet (it would run as 'root', which is risky)."
    $name = Read-LinuxUserName
    if (Test-LinuxAccount $name) { Say "The account '$name' already exists. Carrying on with it." }
    elseif (-not (Invoke-AsRoot @('/usr/sbin/adduser', '--disabled-password', '--gecos', $name, $name))) { Stop-Setup 'Making the user did not work. Run this again to retry.' }
    if (-not (Test-LinuxPassword $name)) {
        Say 'Choose a password for it. Typing it shows nothing.'
        if (-not (Invoke-AsRoot @('passwd', $name))) { Stop-Setup 'The password was not set. Run this again to retry.' }
    }
    if (-not (Invoke-AsRoot @('/usr/sbin/usermod', '-aG', 'sudo', $name))) { Stop-Setup 'Could not give the user administrator rights inside Ubuntu.' }
    if (-not (Write-WslConf $name)) { Stop-Setup 'Could not save the default user in /etc/wsl.conf. Your old file was kept.' }
    [void](Invoke-Native $script:WslProgram @('--terminate', $Distro))
    if (-not (Confirm-LinuxUserReady $name)) { Stop-Setup "The user '$name' is not ready (password, administrator rights or default user). Run this again." }
    return $name
}

function Get-LinuxUserId {
    $r = Invoke-WslCapture @('-d', $Distro, '--exec', 'id', '-u')
    if ($r.Code -ne 0 -or $r.Text -notmatch '^\d+$') { return -1 }
    return [int]$r.Text
}

function Invoke-UserCheck {
    if ($DryRun -and -not (Test-DistroInstalled)) { Dry "would check that $Distro starts as a normal user, not root"; return }
    $user = Get-LinuxUser
    if ($user -eq '') { Stop-Setup "Could not talk to $Distro$(Get-WslNote). If Windows needs a restart, restart your PC. Then run this again." }
    if ($user -eq 'root') {
        if ($DryRun) { Dry "$Distro starts as root: would make a normal user (adduser, password, sudo group, default user in /etc/wsl.conf) and check it after a restart"; return }
        $user = New-LinuxUser
        if ($user -isnot [string] -or (Get-LinuxUser) -ne $user) { Stop-Setup "$Distro still starts as root. Please run this again, or see https://aka.ms/wsl." }
    }
    Ok "$Distro starts as the normal user '$user'."
}

# ---- files from the launcher (next to this script, or downloaded) --------------------

# Download URL to TARGET; the file only appears when the whole download worked.
function Get-Download([string]$Url, [string]$Target) {
    New-Item -ItemType Directory -Force -Path (Split-Path $Target) -ErrorAction Stop | Out-Null
    $part = "$Target.part"
    try { Invoke-WebRequest -UseBasicParsing -Uri $Url -OutFile $part -ErrorAction Stop } catch { Stop-Setup "Could not download $Url. Check your internet and run this again." }
    Move-IntoPlace $part $Target
}

# Local copies are used ONLY when this was started from a real downloaded copy
# (Setup-Windows.bat passes -UseLocalFiles) and every file is there next to it.
# Otherwise (the one-line install, where this script sits in the Temp folder
# next to whatever else is there) nothing local is ever trusted.
function Get-LocalSupportRoot {
    if (-not $UseLocalFiles -or -not $PSScriptRoot) { return '' }
    foreach ($name in @('install.sh', 'windows\launch.bat', 'windows\icon.ico')) {
        if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $name) -PathType Leaf)) { return '' }
    }
    return $PSScriptRoot
}

# A new folder of this run's own for downloads: random name, and creation fails
# if anything by that name is already there (no -Force), so nothing planted
# can be inside it. Made only when the first download needs it.
$script:FetchDir = $null
function Get-FetchFolder {
    if (-not $script:FetchDir) {
        $script:FetchDir = Join-Path $StateDir ('download-' + [guid]::NewGuid().ToString('N'))
        if (-not $DryRun) {
            New-Item -ItemType Directory -Force -Path $StateDir -ErrorAction Stop | Out-Null
            New-Item -ItemType Directory -Path $script:FetchDir -ErrorAction Stop | Out-Null
        }
    }
    return $script:FetchDir
}

function Remove-FetchFolder {
    if ($script:FetchDir -and (Test-Path -LiteralPath $script:FetchDir)) {
        Remove-Item -LiteralPath $script:FetchDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    $script:FetchDir = $null
}

function Get-SupportFile([string]$Relative) {
    $root = Get-LocalSupportRoot
    if ($root) { return (Join-Path $root ($Relative -replace '/', '\')) }
    $target = Join-Path (Get-FetchFolder) ($Relative -replace '/', '\')
    $url = "$RawBase/$Relative"
    if ($DryRun) { Dry "download $url"; return $target }
    Get-Download $url $target
    return $target
}

# install.sh with Unix line endings, kept where Linux can read it.
function Get-InstallScript {
    $source = Get-SupportFile 'install.sh'
    if ($DryRun) { return $source }
    $copy = Join-Path $StateDir 'install.sh'
    $text = [IO.File]::ReadAllText($source) -replace "`r`n", "`n"
    if (-not $text.TrimEnd().EndsWith('"$END_MARK"')) {
        if (Get-LocalSupportRoot) { Stop-Setup 'The installer file next to this setup looks cut off. Download the whole Son of Anton folder again.' }
        Stop-Setup 'The installer file looks cut off. Run this again to download it afresh.'
    }
    [IO.File]::WriteAllText($copy, $text, (New-Object Text.UTF8Encoding($false)))
    return $copy
}

# ---- stage 5: install Son of Anton inside Ubuntu --------------------------------------

# The real thing: the Linux installer's own health check on the installed
# copy (helpers present, launcher passes its self-check, linked, updates not
# paused). A launcher that only answers --version is NOT enough.
# In a dry run it only looks (the normal check writes and removes a few
# temporary files).
function Test-LauncherInstalled {
    $flags = if ($DryRun) { '--check --dry-run' } else { '--check' }
    $r = Invoke-WslCapture @('-d', $Distro, '--exec', 'bash', '-lc', "bash ~/.local/share/son-of-anton/install.sh $flags")
    return ($r.Code -eq 0)
}

# The Windows path of install.sh goes into Ubuntu as an ARGUMENT, never as text
# captured from a program and handed back: arguments travel as Unicode, so
# accents, spaces and & ( ) ' % in your profile folder name arrive intact, and
# Ubuntu itself turns the path into a Linux one (wslpath) with the right mount
# point. Exit code $InstallerNotFoundCode means "no such file for Ubuntu".
$InstallerNotFoundCode = 197
$InstallerHandoffScript = 'p=$(wslpath -u "$1") || exit 197; [ -f "$p" ] || exit 197; exec bash -l "$p" --setup-only'

function Get-InstallerHandoffArgs([string]$WindowsPath) {
    return @('-d', $Distro, '--exec', 'bash', '-c', $InstallerHandoffScript, 'soa', $WindowsPath)
}

function Invoke-InstallInside {
    if (Test-LauncherInstalled) { Ok 'Son of Anton is installed inside Ubuntu and healthy.'; return }
    $script = Get-InstallScript
    Say 'Now Son of Anton installs (or repairs itself) inside Ubuntu. It will explain each step and ask first.'
    Say 'Then it opens for its first-time setup. Follow its screens.'
    if ($DryRun) { Dry "wsl.exe -d $Distro --exec bash -c <run install.sh from $script> --setup-only   (uses soa --setup-only when this version has it)"; return }
    $code = Invoke-Native $script:WslProgram (Get-InstallerHandoffArgs $script)
    if ($code -eq $InstallerNotFoundCode) { Stop-Setup "Ubuntu could not find the installer file ($script). Run this again to retry." }
    if (-not (Test-LauncherInstalled)) {
        foreach ($line in @((($script:LastWsl.Text) -split "`n") | Where-Object { $_.Trim() -ne '' } | Select-Object -Last 3)) { Say $line.Trim() }
        Stop-Setup 'Son of Anton is not healthy yet. Run this again to retry; it carries on.'
    }
    if ($code -ne 0) { Warn "The first-time setup ended early (code $code). You can finish it from the shortcut." }
    Ok 'Son of Anton is installed inside Ubuntu.'
}

# ---- stage 6: Desktop shortcut named after the brain ---------------------------------------

# The name for the shortcut file: accented letters and symbols stay; only what
# Windows file names forbid is removed, and the reserved names (CON, NUL, COM1 ...)
# fall back to "Son of Anton".
function ConvertTo-ShortcutName([string]$Raw) {
    $name = ($Raw -replace '[\\/:*?"<>|\x00-\x1f]', '').Trim().TrimEnd('.', ' ')
    if ($name.Length -gt 80) { $name = $name.Substring(0, 80).TrimEnd('.', ' ') }
    if ($name -eq '' -or $name -match '^(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])(\..*)?$') { return 'Son of Anton' }
    return $name
}

# The name launch.bat reads (brain-name.txt, plain ASCII, used in a batch file):
# only letters, digits and a few safe marks.
function ConvertTo-BatchName([string]$Raw) {
    $name = ($Raw -replace "[^A-Za-z0-9 ._()'-]", '').Trim()
    if ($name -eq '') { return 'Son of Anton' }
    return $name
}

# The brain's own name as typed (first BRAIN_NAME line), '' when it cannot be read.
function Get-BrainNameRaw {
    $r = Invoke-WslCapture @('-d', $Distro, '--exec', 'bash', '-lc', 'grep -m1 "^BRAIN_NAME=" "$HOME/.config/son-of-anton/config"')
    if ($r.Code -ne 0) { return '' }
    return (($r.Text -split "`n" | Select-Object -First 1) -replace '^BRAIN_NAME=', '')
}

function Get-BrainName { return (ConvertTo-ShortcutName (Get-BrainNameRaw)) }

# The one rule for "Windows Terminal is here": the Store copy in your own
# WindowsApps folder. windows\launch.bat applies the same test (if exist on the
# same path), so a portable or scoop copy counts in neither place.
function Test-StoreTerminal {
    if (-not $env:LOCALAPPDATA) { return $false }
    $wt = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\wt.exe'
    return ((Test-Path -LiteralPath $wt) -or [IO.File]::Exists($wt))
}

function Install-TerminalIfWanted {
    if (Test-StoreTerminal) { Ok 'Windows Terminal is installed.'; return }
    Say 'Windows Terminal makes this look nicer (colours and tabs). Without it a plain window is used.'
    if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) { Say 'It can be added later from the Microsoft Store.'; return }
    if (-not (Confirm-Step 'Install Windows Terminal now?' $true)) { return }
    if ($DryRun) { Dry 'winget install --id Microsoft.WindowsTerminal -e'; return }
    $wingetCode = Invoke-Native 'winget.exe' @('install', '--id', 'Microsoft.WindowsTerminal', '-e', '--accept-source-agreements', '--accept-package-agreements')
    if ($wingetCode -ne 0) { Warn 'Windows Terminal could not be installed. A plain window will be used.' }
}

function Write-LauncherFiles([string]$Brain) {
    $bat = Get-SupportFile 'windows/launch.bat'
    $ico = Get-SupportFile 'windows/icon.ico'
    if ($DryRun) { Dry "copy launch.bat and icon.ico to $StateDir, write brain-name.txt ($Brain)"; return }
    New-Item -ItemType Directory -Force -Path $StateDir -ErrorAction Stop | Out-Null
    Copy-Item -LiteralPath $bat -Destination (Join-Path $StateDir 'launch.bat') -Force -ErrorAction Stop
    Copy-Item -LiteralPath $ico -Destination (Join-Path $StateDir 'icon.ico') -Force -ErrorAction Stop
    Set-Content -LiteralPath (Join-Path $StateDir 'brain-name.txt') -Value (ConvertTo-BatchName $Brain) -Encoding ASCII -ErrorAction Stop
}

# Is this .lnk one this setup made (same target and description)?
function Test-OurShortcut([string]$Link) {
    try {
        $shell = New-Object -ComObject WScript.Shell
        $existing = $shell.CreateShortcut($Link)
        return ($existing.TargetPath -eq (Join-Path $StateDir 'launch.bat') -and $existing.Description -eq 'Open Son of Anton')
    } catch { return $false }
}

function Test-ShortcutMade {
    $brain = Get-BrainName
    $link = Join-Path $ShortcutDir "$brain.lnk"
    return ((Test-Path -LiteralPath $link) -and (Test-OurShortcut $link) -and (Test-Path -LiteralPath (Join-Path $StateDir 'launch.bat')))
}

function Invoke-Shortcut {
    $brain = Get-BrainName
    Install-TerminalIfWanted
    $link = Join-Path $ShortcutDir "$brain.lnk"
    if ($DryRun) {
        Write-LauncherFiles $brain
        Dry "create shortcut '$link' -> $StateDir\launch.bat (icon.ico); an existing shortcut that is not ours is only replaced if you say yes"
        return
    }
    if ((Test-Path -LiteralPath $link) -and -not (Test-OurShortcut $link)) {
        Warn "A shortcut called '$brain' is already on your Desktop, and Son of Anton did not make it."
        if (-not (Confirm-Step 'Replace it?' $false)) { Stop-Setup 'OK, I left it. Rename your brain or that shortcut and run this again.' }
    }
    Write-LauncherFiles $brain
    New-Item -ItemType Directory -Force -Path $ShortcutDir -ErrorAction Stop | Out-Null
    $shell = New-Object -ComObject WScript.Shell
    $lnk = $shell.CreateShortcut($link)
    $lnk.TargetPath = Join-Path $StateDir 'launch.bat'
    $lnk.WorkingDirectory = $StateDir
    $lnk.IconLocation = (Join-Path $StateDir 'icon.ico') + ',0'
    $lnk.WindowStyle = 7
    $lnk.Description = 'Open Son of Anton'
    $lnk.Save()
    if (-not (Test-Path -LiteralPath $link)) { Stop-Setup 'The shortcut could not be saved.' }
    Ok "Shortcut '$brain' is on your Desktop."
}

# ---- the stages in order -----------------------------------------------------------------

$StageLabels = @{
    'checks' = 'Checking your PC'; 'wsl-feature' = 'Switching on WSL'; 'ubuntu' = 'Installing Ubuntu'
    'user' = 'Checking your Linux user'; 'install' = 'Installing Son of Anton'; 'shortcut' = 'Making your shortcut'
}
$StageActions = @{
    'checks' = { Invoke-Checks }; 'wsl-feature' = { Invoke-WslFeature }; 'ubuntu' = { Invoke-UbuntuInstall }
    'user' = { Invoke-UserCheck }; 'install' = { Invoke-InstallInside }; 'shortcut' = { Invoke-Shortcut }
}
# What must be true for a stage saved as done to really be done. 'checks'
# is never skipped, so it has none.
$StageProof = @{
    'wsl-feature' = { Test-WslReady }; 'ubuntu' = { Test-DistroInstalled }
    'user' = { (Get-LinuxUserId) -gt 0 }; 'install' = { Test-LauncherInstalled }; 'shortcut' = { Test-ShortcutMade }
}

# Saved as done AND still true now: only then is a stage skipped.
function Test-CanSkip([hashtable]$Saved, [string]$Stage) {
    if ($DryRun -or -not $StageProof.ContainsKey($Stage)) { return $false }
    if (-not (Test-Done $Saved $Stage)) { return $false }
    return [bool](& $StageProof[$Stage])
}

function Invoke-Setup {
    Write-Host ''
    Write-Host '  Son of Anton: setup for Windows' -ForegroundColor Green
    if ($DryRun) { Write-Host '  DRY RUN: every action is shown, nothing is changed.' -ForegroundColor Yellow }
    if (-not $DryRun) { Enter-SetupLock }
    Assert-NoPendingRestart
    # Only now, holding the lock and with no restart pending: forget which
    # stages were done (everything else in the saved progress is kept).
    if ($Reset) { Save-Value 'done' ''; Save-Value 'feature-on' '' }
    $saved = Get-Saved
    for ($i = 0; $i -lt $Stages.Count; $i++) {
        $stage = $Stages[$i]
        Show-Step ($i + 1) $StageLabels[$stage]
        if (Test-CanSkip $saved $stage) { Ok 'Done earlier, and still in place. Skipping.'; continue }
        & $StageActions[$stage]
        Save-Done $stage
    }
    Write-Host ''
    if ($DryRun) { Say 'That was a dry run. Nothing was changed.' } else { Ok 'All done. Use the shortcut on your Desktop to open Son of Anton.' }
}

if ($NoRun) { return }

try {
    Invoke-Setup
    Remove-FetchFolder
    Exit-SetupLock
    exit 0
} catch {
    $message = "$($_.Exception.Message)"
    if ($message.StartsWith('STOP: ')) { $message = $message.Substring(6) }
    Write-Host ''
    Write-Host "  [!] $message" -ForegroundColor Yellow
    Say "Your progress is saved in $StateFile. Run this again and it carries on."
    exit 1
} finally {
    # also runs on Ctrl+C: the folder of this run's downloads goes, the lock is let go
    Remove-FetchFolder
    Exit-SetupLock
}
