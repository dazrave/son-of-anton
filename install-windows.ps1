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

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File install-windows.ps1
#>
[CmdletBinding()]
param(
    [switch]$DryRun,
    [string]$StateDir = (Join-Path $env:LOCALAPPDATA 'SonOfAnton'),
    [string]$ShortcutDir = [Environment]::GetFolderPath('Desktop'),
    [string]$RawBase = 'https://raw.githubusercontent.com/dazrave/son-of-anton/stable',
    [switch]$Reset,
    [switch]$NoRun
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
    New-Item -ItemType Directory -Force -Path $StateDir -ErrorAction Stop | Out-Null
    $kept = @(Read-StateLines | Where-Object { $_ -notmatch "^$Key=" })
    $temp = "$StateFile.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        Set-Content -LiteralPath $temp -Value ($kept + "$Key=$Value") -Encoding ASCII -ErrorAction Stop
        Move-IntoPlace $temp $StateFile
    } catch {
        Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue
        throw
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

# Run a program attached to this window (so questions and passwords work) and
# return ONLY its exit code, as one number. Output goes to the screen, never
# into what this function returns.
function Invoke-Native([string]$Program, [string[]]$ProgramArgs) {
    $quoted = ($ProgramArgs | ForEach-Object { '"' + (($_ -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"' }) -join ' '
    $p = Start-Process -FilePath $Program -ArgumentList $quoted -NoNewWindow -Wait -PassThru -ErrorAction Stop
    return [int]$p.ExitCode
}

# Run wsl.exe and capture what it says (it prints UTF-16, so drop the NULs).
function Invoke-WslCapture([string[]]$WslArgs) {
    $raw = & wsl.exe @WslArgs 2>&1
    $code = $LASTEXITCODE
    $text = (($raw | ForEach-Object { "$_" }) -join "`n") -replace "`0", ''
    return [pscustomobject]@{ Code = $code; Text = $text.Trim() }
}

function Test-WslProgram { return [bool](Get-Command wsl.exe -ErrorAction SilentlyContinue) }

function Test-WslReady {
    if (-not (Test-WslProgram)) { return $false }
    return ((Invoke-WslCapture @('--status')).Code -eq 0)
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
    return $r.Text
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

function Get-BootStamp {
    try { return (Get-CimInstance Win32_OperatingSystem).LastBootUpTime.ToString('o') } catch { return 'unknown' }
}

# Has a restart been asked for and not happened yet? Checked on every run,
# before any stage is skipped.
function Assert-NoPendingRestart {
    $saved = Get-Saved
    if (-not $saved['restart-after']) { return }
    if ((Get-BootStamp) -eq $saved['restart-after']) {
        Stop-Setup 'Windows still needs a restart to finish switching on WSL. Please restart, then run this again.'
    }
    Save-Value 'restart-after' ''
}

function Stop-ForRestart {
    Save-Value 'restart-after' (Get-BootStamp)
    Say ''
    Warn 'WSL is switched on, but Windows needs to restart first.'
    Say 'Please restart your PC, then run this setup again. It carries on where it stopped.'
    Exit-SetupLock
    exit 0
}

# The one elevated step. Returns the exit code, or stops with "cancelled".
function Start-ElevatedWsl {
    try {
        $p = Start-Process -FilePath 'wsl.exe' -ArgumentList '--install', '--no-distribution' -Verb RunAs -Wait -PassThru -ErrorAction Stop
    } catch {
        Stop-Setup 'The permission prompt was cancelled, so WSL was not switched on. Run this again and choose Yes when Windows asks.'
    }
    if ($null -eq $p) { Stop-Setup 'The permission prompt was cancelled, so WSL was not switched on.' }
    return $p.ExitCode
}

function Invoke-WslFeature {
    if (Test-WslReady) { Ok 'WSL is already switched on.'; return }
    Say 'WSL (Windows Subsystem for Linux) lets Windows run Linux programs. It is not on yet.'
    Say 'Windows will ask for your permission once, to switch it on.'
    if (-not (Confirm-Step 'Switch on WSL now?' $true)) { Stop-Setup 'OK. Run this again whenever you want to continue.' }
    if ($DryRun) { Dry 'run as administrator (the only elevated step): wsl.exe --install --no-distribution'; return }
    $code = Start-ElevatedWsl
    $result = Resolve-FeatureExit $code
    if ($result -eq 'fail') { Stop-Setup "Switching on WSL did not work (code $code). Try the steps at https://aka.ms/wsl, then run this again." }
    if ($result -eq 'restart' -or -not (Test-WslReady)) { Stop-ForRestart }
    Ok 'WSL is switched on.'
}

# ---- stage 3: Ubuntu (installed and first run as YOU) ----------------------------

function Invoke-UbuntuInstall {
    if (Test-DistroInstalled) { Ok "$Distro is already installed."; return }
    Say "Installing $Distro (a free Linux, about 1 GB). This can take a few minutes."
    if ($DryRun) { Dry "wsl.exe --install -d $Distro --no-launch"; Dry "wsl.exe -d $Distro --exec true   (first start, as you)"; return }
    $code = Invoke-Native 'wsl.exe' @('--install', '-d', $Distro, '--no-launch')
    if ($code -ne 0) { Stop-Setup "Installing $Distro did not work (code $code). Run this again, or see https://aka.ms/wsl." }
    Say "Starting $Distro for the first time. If it asks for a user name and password, pick ones you will remember."
    [void](Invoke-Native 'wsl.exe' @('-d', $Distro, '--exec', 'true'))
    if (-not (Test-DistroInstalled)) { Stop-Setup "$Distro did not start. Please run this again." }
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
    $result = @(Invoke-Native 'wsl.exe' (@('-d', $Distro, '-u', 'root', '--exec') + $CommandArgs))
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
    elseif (-not (Invoke-AsRoot @('adduser', '--disabled-password', '--gecos', $name, $name))) { Stop-Setup 'Making the user did not work. Run this again to retry.' }
    if (-not (Test-LinuxPassword $name)) {
        Say 'Choose a password for it. Typing it shows nothing.'
        if (-not (Invoke-AsRoot @('passwd', $name))) { Stop-Setup 'The password was not set. Run this again to retry.' }
    }
    if (-not (Invoke-AsRoot @('usermod', '-aG', 'sudo', $name))) { Stop-Setup 'Could not give the user administrator rights inside Ubuntu.' }
    if (-not (Write-WslConf $name)) { Stop-Setup 'Could not save the default user in /etc/wsl.conf. Your old file was kept.' }
    [void](Invoke-Native 'wsl.exe' @('--terminate', $Distro))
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
    if ($user -eq '') { Stop-Setup "Could not talk to $Distro. Please run this again." }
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

function Get-SupportFile([string]$Relative) {
    if ($PSScriptRoot) {
        $local = Join-Path $PSScriptRoot ($Relative -replace '/', '\')
        if (Test-Path -LiteralPath $local) { return $local }
    }
    $target = Join-Path (Join-Path $StateDir 'files') ($Relative -replace '/', '\')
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
    if (-not $text.TrimEnd().EndsWith('"$END_MARK"')) { Stop-Setup 'The installer file looks cut off. Run this again to download it afresh.' }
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

function Invoke-InstallInside {
    if (Test-LauncherInstalled) { Ok 'Son of Anton is installed inside Ubuntu and healthy.'; return }
    $script = Get-InstallScript
    Say 'Now Son of Anton installs (or repairs itself) inside Ubuntu. It will explain each step and ask first.'
    Say 'Then it opens for its first-time setup. Follow its screens.'
    if ($DryRun) { Dry "wsl.exe -d $Distro --exec bash -l <install.sh from $script> --setup-only   (uses soa --setup-only when this version has it)"; return }
    $linuxPath = (Invoke-WslCapture @('-d', $Distro, '--exec', 'wslpath', '-u', $script)).Text
    if ($linuxPath -eq '') { Stop-Setup 'Could not hand the installer to Ubuntu. Please run this again.' }
    $code = Invoke-Native 'wsl.exe' @('-d', $Distro, '--exec', 'bash', '-l', $linuxPath, '--setup-only')
    if (-not (Test-LauncherInstalled)) { Stop-Setup 'Son of Anton is not healthy yet. Run this again to retry; it carries on.' }
    if ($code -ne 0) { Warn "The first-time setup ended early (code $code). You can finish it from the shortcut." }
    Ok 'Son of Anton is installed inside Ubuntu.'
}

# ---- stage 6: Desktop shortcut named after the brain ---------------------------------------

function Get-BrainName {
    $r = Invoke-WslCapture @('-d', $Distro, '--exec', 'bash', '-lc', 'grep -m1 "^BRAIN_NAME=" "$HOME/.config/son-of-anton/config"')
    $name = ''
    if ($r.Code -eq 0) { $name = ($r.Text -replace '^BRAIN_NAME=', '') }
    $name = ($name -replace "[^A-Za-z0-9 ._()'-]", '').Trim()
    if ($name -eq '') { $name = 'Son of Anton' }
    return $name
}

function Install-TerminalIfWanted {
    if (Get-Command wt.exe -ErrorAction SilentlyContinue) { Ok 'Windows Terminal is installed.'; return }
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
    Set-Content -LiteralPath (Join-Path $StateDir 'brain-name.txt') -Value $Brain -Encoding ASCII -ErrorAction Stop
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
    if ($Reset) { Save-Value 'done' '' }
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
    Exit-SetupLock
    exit 0
} catch {
    Exit-SetupLock
    $message = "$($_.Exception.Message)"
    if ($message.StartsWith('STOP: ')) { $message = $message.Substring(6) }
    Write-Host ''
    Write-Host "  [!] $message" -ForegroundColor Yellow
    Say "Your progress is saved in $StateFile. Run this again and it carries on."
    exit 1
}
