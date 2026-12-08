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
    Forget saved progress and start from the first stage.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File install-windows.ps1
#>
[CmdletBinding()]
param(
    [switch]$DryRun,
    [string]$StateDir = (Join-Path $env:LOCALAPPDATA 'SonOfAnton'),
    [string]$ShortcutDir = [Environment]::GetFolderPath('Desktop'),
    [string]$Distro = 'Ubuntu',
    [string]$RawBase = 'https://raw.githubusercontent.com/dazrave/son-of-anton/main',
    [switch]$Reset
)

$ErrorActionPreference = 'Continue'
$env:WSL_UTF8 = '1'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }

$Stages = @('checks', 'wsl-feature', 'ubuntu', 'user', 'install', 'shortcut')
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

function Get-Saved {
    if (-not (Test-Path -LiteralPath $StateFile)) { return @{} }
    $saved = @{}
    foreach ($line in Get-Content -LiteralPath $StateFile) {
        if ($line -match '^([a-z-]+)=(.*)$') { $saved[$Matches[1]] = $Matches[2] }
    }
    return $saved
}

function Save-Value([string]$Key, [string]$Value) {
    if ($DryRun) { Dry "remember $Key=$Value in $StateFile"; return }
    New-Item -ItemType Directory -Force -Path $StateDir | Out-Null
    $kept = @()
    if (Test-Path -LiteralPath $StateFile) {
        $kept = @(Get-Content -LiteralPath $StateFile | Where-Object { $_ -notmatch "^$Key=" })
    }
    Set-Content -LiteralPath $StateFile -Value ($kept + "$Key=$Value") -Encoding ASCII
}

function Test-Done([hashtable]$Saved, [string]$Stage) { return ($Saved['done'] -split ',') -contains $Stage }

function Save-Done([string]$Stage) {
    $saved = Get-Saved
    $list = @(($saved['done'] -split ',') | Where-Object { $_ -ne '' })
    if ($list -notcontains $Stage) { $list += $Stage }
    Save-Value 'done' ($list -join ',')
}

# ---- looking at WSL ----------------------------------------------------------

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

# ---- stage 1: checks -----------------------------------------------------------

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

function Invoke-WslFeature {
    if (Test-WslReady) { Ok 'WSL is already switched on.'; return }
    $saved = Get-Saved
    if ($saved['restart-after'] -and (Get-BootStamp) -eq $saved['restart-after']) {
        Stop-Setup 'Windows still needs a restart to finish switching on WSL. Please restart, then run this again.'
    }
    Say 'WSL (Windows Subsystem for Linux) lets Windows run Linux programs. It is not on yet.'
    Say 'Windows will ask for your permission once, to switch it on.'
    if (-not (Confirm-Step 'Switch on WSL now?' $true)) { Stop-Setup 'OK. Run this again whenever you want to continue.' }
    if ($DryRun) { Dry 'run as administrator (the only elevated step): wsl.exe --install --no-distribution'; return }
    $p = Start-Process -FilePath 'wsl.exe' -ArgumentList '--install', '--no-distribution' -Verb RunAs -Wait -PassThru
    if ($p.ExitCode -ne 0) { Stop-Setup "Switching on WSL did not work (code $($p.ExitCode)). Try the steps at https://aka.ms/wsl, then run this again." }
    if (-not (Test-WslReady)) {
        Save-Value 'restart-after' (Get-BootStamp)
        Say ''
        Warn 'WSL is switched on, but Windows needs to restart first.'
        Say 'Please restart your PC, then run this setup again. It carries on where it stopped.'
        exit 0
    }
    Ok 'WSL is switched on.'
}

function Get-BootStamp {
    try { return (Get-CimInstance Win32_OperatingSystem).LastBootUpTime.ToString('o') } catch { return 'unknown' }
}

# ---- stage 3: Ubuntu (installed and first run as YOU) ----------------------------

function Invoke-UbuntuInstall {
    if (Test-DistroInstalled) { Ok "$Distro is already installed."; return }
    Say "Installing $Distro (a free Linux, about 1 GB). This can take a few minutes."
    if ($DryRun) { Dry "wsl.exe --install -d $Distro --no-launch"; Dry "wsl.exe -d $Distro --exec true   (first start, as you)"; return }
    & wsl.exe --install -d $Distro --no-launch
    if ($LASTEXITCODE -ne 0) { Stop-Setup "Installing $Distro did not work (code $LASTEXITCODE). Run this again, or see https://aka.ms/wsl." }
    Say "Starting $Distro for the first time. If it asks for a user name and password, pick ones you will remember."
    & wsl.exe -d $Distro --exec true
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

function New-LinuxUser {
    Say "$Distro has no everyday user yet (it would run as 'root', which is risky)."
    Say 'Let us make one. You will be asked to choose a password; typing it shows nothing.'
    $name = Read-LinuxUserName
    & wsl.exe -d $Distro -u root --exec adduser --gecos $name $name
    if ($LASTEXITCODE -ne 0) { Stop-Setup 'Making the user did not work. Run this again to retry.' }
    & wsl.exe -d $Distro -u root --exec usermod -aG sudo $name
    $conf = "grep -q '^\[user\]' /etc/wsl.conf 2>/dev/null || printf '[user]\ndefault=$name\n' >> /etc/wsl.conf"
    & wsl.exe -d $Distro -u root --exec sh -c $conf
    & wsl.exe --terminate $Distro
}

function Invoke-UserCheck {
    if ($DryRun -and -not (Test-DistroInstalled)) { Dry "would check that $Distro starts as a normal user, not root"; return }
    $user = Get-LinuxUser
    if ($user -eq '') { Stop-Setup "Could not talk to $Distro. Please run this again." }
    if ($user -eq 'root') {
        if ($DryRun) { Dry "$Distro starts as root: would make a normal user (adduser, sudo group, default in /etc/wsl.conf)"; return }
        New-LinuxUser
        $user = Get-LinuxUser
        if ($user -eq 'root' -or $user -eq '') { Stop-Setup "$Distro still starts as root. Please run this again, or see https://aka.ms/wsl." }
    }
    Ok "$Distro starts as the normal user '$user'."
}

# ---- files from the launcher (next to this script, or downloaded) --------------------

function Get-SupportFile([string]$Relative) {
    if ($PSScriptRoot) {
        $local = Join-Path $PSScriptRoot ($Relative -replace '/', '\')
        if (Test-Path -LiteralPath $local) { return $local }
    }
    $target = Join-Path (Join-Path $StateDir 'files') ($Relative -replace '/', '\')
    $url = "$RawBase/$Relative"
    if ($DryRun) { Dry "download $url"; return $target }
    New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null
    try { Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $target } catch { Stop-Setup "Could not download $url. Check your internet and run this again." }
    return $target
}

# install.sh with Unix line endings, kept where Linux can read it.
function Get-InstallScript {
    $source = Get-SupportFile 'install.sh'
    if ($DryRun) { return $source }
    $copy = Join-Path $StateDir 'install.sh'
    $text = [IO.File]::ReadAllText($source) -replace "`r`n", "`n"
    [IO.File]::WriteAllText($copy, $text, (New-Object Text.UTF8Encoding($false)))
    return $copy
}

# ---- stage 5: install Son of Anton inside Ubuntu --------------------------------------

function Invoke-InstallInside {
    $check = Invoke-WslCapture @('-d', $Distro, '--exec', 'bash', '-lc', 'command -v soa')
    if ($check.Code -eq 0 -and $check.Text -ne '') { Ok 'Son of Anton is already installed inside Ubuntu.'; return }
    $script = Get-InstallScript
    Say 'Now Son of Anton installs itself inside Ubuntu. It will explain each step and ask first.'
    Say 'It opens its menu when finished. Choose 0 (Close) there, and I will make your shortcut.'
    if ($DryRun) { Dry "wsl.exe -d $Distro --exec bash -l <install.sh from $script>"; return }
    $linuxPath = (Invoke-WslCapture @('-d', $Distro, '--exec', 'wslpath', '-u', $script)).Text
    if ($linuxPath -eq '') { Stop-Setup 'Could not hand the installer to Ubuntu. Please run this again.' }
    & wsl.exe -d $Distro --exec bash -l $linuxPath
    $after = Invoke-WslCapture @('-d', $Distro, '--exec', 'bash', '-lc', 'command -v soa')
    if ($after.Code -ne 0) { Stop-Setup 'Son of Anton did not finish installing. Run this again to retry; it carries on.' }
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
    & winget.exe install --id Microsoft.WindowsTerminal -e --accept-source-agreements --accept-package-agreements
}

function Write-LauncherFiles([string]$Brain) {
    $bat = Get-SupportFile 'windows/launch.bat'
    $ico = Get-SupportFile 'windows/icon.ico'
    if ($DryRun) { Dry "copy launch.bat and icon.ico to $StateDir, write brain-name.txt ($Brain)"; return }
    New-Item -ItemType Directory -Force -Path $StateDir | Out-Null
    Copy-Item -LiteralPath $bat -Destination (Join-Path $StateDir 'launch.bat') -Force
    Copy-Item -LiteralPath $ico -Destination (Join-Path $StateDir 'icon.ico') -Force
    Set-Content -LiteralPath (Join-Path $StateDir 'brain-name.txt') -Value $Brain -Encoding ASCII
}

function Invoke-Shortcut {
    $brain = Get-BrainName
    Install-TerminalIfWanted
    Write-LauncherFiles $brain
    $link = Join-Path $ShortcutDir "$brain.lnk"
    if ($DryRun) { Dry "create shortcut '$link' -> $StateDir\launch.bat (icon.ico)"; return }
    New-Item -ItemType Directory -Force -Path $ShortcutDir | Out-Null
    $shell = New-Object -ComObject WScript.Shell
    $lnk = $shell.CreateShortcut($link)
    $lnk.TargetPath = Join-Path $StateDir 'launch.bat'
    $lnk.WorkingDirectory = $StateDir
    $lnk.IconLocation = (Join-Path $StateDir 'icon.ico') + ',0'
    $lnk.WindowStyle = 7
    $lnk.Description = 'Open Son of Anton'
    $lnk.Save()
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

function Invoke-Setup {
    Write-Host ''
    Write-Host '  Son of Anton: setup for Windows' -ForegroundColor Green
    if ($DryRun) { Write-Host '  DRY RUN: every action is shown, nothing is changed.' -ForegroundColor Yellow }
    if ($Reset -and -not $DryRun -and (Test-Path -LiteralPath $StateFile)) { Remove-Item -LiteralPath $StateFile -Force }
    $saved = Get-Saved
    for ($i = 0; $i -lt $Stages.Count; $i++) {
        $stage = $Stages[$i]
        Show-Step ($i + 1) $StageLabels[$stage]
        if ((Test-Done $saved $stage) -and -not $DryRun) { Ok 'Done earlier. Skipping.'; continue }
        & $StageActions[$stage]
        Save-Done $stage
    }
    Write-Host ''
    if ($DryRun) { Say 'That was a dry run. Nothing was changed.' } else { Ok 'All done. Use the shortcut on your Desktop to open Son of Anton.' }
}

try {
    Invoke-Setup
    exit 0
} catch {
    $message = "$($_.Exception.Message)"
    if ($message.StartsWith('STOP: ')) { $message = $message.Substring(6) }
    Write-Host ''
    Write-Host "  [!] $message" -ForegroundColor Yellow
    Say "Your progress is saved in $StateFile. Run this again and it carries on."
    exit 1
}
