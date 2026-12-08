# Where install.sh and windows\* come from. The one-line install leaves this script
# in the Temp folder beside whatever else is there; Setup-Windows.bat runs it from a
# real downloaded copy with -UseLocalFiles. Usage: -Dir <work folder> -Script <install-windows.ps1>
param([string]$Dir, [string]$Script)
. "$PSScriptRoot\guard.ps1"
$refused = Initialize-Harness $Dir -NoPrograms
if ($refused) { "harness-refused=$refused"; return }
# No case may reach the network: the real web call is replaced by one that counts
# and fails, and every case also replaces the download function itself.
$script:net = 0
function Invoke-WebRequest { $script:net++; throw 'REAL NETWORK CALL REACHED' }
$enc = New-Object Text.UTF8Encoding($false)
$remote = "$Dir\remote"; $temp = "$Dir\faketemp"
foreach ($p in @("$remote\windows", "$temp\windows")) { New-Item -ItemType Directory -Force -Path $p | Out-Null }
[IO.File]::WriteAllText("$remote\install.sh", "echo REMOTE`n" + '"$END_MARK"' + "`n", $enc)
[IO.File]::WriteAllText("$remote\windows\launch.bat", 'REMOTE-BAT', $enc)
[IO.File]::WriteAllText("$remote\windows\icon.ico", 'REMOTE-ICO', $enc)
# planted beside the script, as another program might leave them in %TEMP%
[IO.File]::WriteAllText("$temp\install.sh", 'PLANTED', $enc)
[IO.File]::WriteAllText("$temp\windows\launch.bat", 'PLANTED-BAT', $enc)
[IO.File]::WriteAllText("$temp\windows\icon.ico", 'PLANTED-ICO', $enc)
Copy-Item -LiteralPath $Script -Destination "$temp\soa-setup-abc.ps1" -Force

function Read-It([string]$Path) { return ([IO.File]::ReadAllText($Path) -replace "`n", '').Trim() }

# ---- the one-line route: no -UseLocalFiles, nothing local is trusted ----
function Use-FakeDownload {
    function Get-Download([string]$Url, [string]$Target) {
        $script:fakeDownloads++
        New-Item -ItemType Directory -Force -Path (Split-Path $Target) | Out-Null
        Copy-Item -LiteralPath ("$remote\" + ($Url.Substring($RawBase.Length + 1) -replace '/', '\')) -Destination $Target
    }
}
$script:fakeDownloads = 0
function Case-OneLine([string]$Tag, [string]$State) {
    . "$temp\soa-setup-abc.ps1" -NoRun -StateDir $State -TestStubDir "$Dir\stubs"
    . Use-FakeDownload
    $a = Get-SupportFile 'install.sh'
    $b = Get-SupportFile 'windows/launch.bat'
    "$Tag-root=[" + (Get-LocalSupportRoot) + "]"
    "$Tag-content=" + (Read-It $a)
    "$Tag-bat-content=" + (Read-It $b)
    "$Tag-under-statedir=" + $a.StartsWith($StateDir + '\')
    "$Tag-folder-name-random=" + ((Split-Path (Split-Path $a -Parent) -Leaf) -match '^download-[0-9a-f]{32}$')
    "$Tag-same-folder-for-both=" + ((Split-Path $a -Parent) -eq (Split-Path (Split-Path $b -Parent) -Parent))
    "$Tag-folder-is-new=" + ((Get-ChildItem -LiteralPath $StateDir -Directory).Count)
    "$Tag-folder=" + (Split-Path $a -Parent)
    "$Tag-install-copy=" + (Read-It (Get-InstallScript))
    $f = $script:FetchDir
    Remove-FetchFolder
    "$Tag-removed=" + (-not (Test-Path -LiteralPath $f))
}
$folders = @()
foreach ($i in 1, 2) { $r = @(Case-OneLine "oneline$i" "$Dir\st-fetch$i"); $r; $folders += ($r | Where-Object { $_ -like "oneline$i-folder=*" }) }
"oneline-folders-differ=" + ($folders[0].Split('=')[1] -ne $folders[1].Split('=')[1].Replace('st-fetch2', 'st-fetch1'))

# ---- the Setup-Windows.bat route: -UseLocalFiles, and only when everything is there ----
$local = "$Dir\localcopy"
New-Item -ItemType Directory -Force -Path "$local\windows" | Out-Null
[IO.File]::WriteAllText("$local\install.sh", "echo LOCAL`n" + '"$END_MARK"' + "`n", $enc)
[IO.File]::WriteAllText("$local\windows\launch.bat", 'LOCAL-BAT', $enc)
[IO.File]::WriteAllText("$local\windows\icon.ico", 'LOCAL-ICO', $enc)
Copy-Item -LiteralPath $Script -Destination "$local\install-windows.ps1" -Force
function Case-Local([string]$Tag, [string]$State, [bool]$Switch) {
    if ($Switch) { . "$local\install-windows.ps1" -NoRun -UseLocalFiles -StateDir $State -TestStubDir "$Dir\stubs" }
    else { . "$local\install-windows.ps1" -NoRun -StateDir $State -TestStubDir "$Dir\stubs" }
    . Use-FakeDownload
    New-Item -ItemType Directory -Force -Path $StateDir | Out-Null
    "$Tag-root=[" + (Get-LocalSupportRoot).Replace($Dir, 'DIR') + "]"
    if (Get-LocalSupportRoot) {
        "$Tag-file=" + (Get-SupportFile 'install.sh').Replace($Dir, 'DIR')
        "$Tag-bat=" + (Get-SupportFile 'windows/launch.bat').Replace($Dir, 'DIR')
        "$Tag-no-folder-made=" + (-not $script:FetchDir)
    }
    try { "$Tag-install-copy=" + (Read-It (Get-InstallScript)) } catch { "$Tag-install-copy=" + $_.Exception.Message }
}
Case-Local 'local' "$Dir\st-local" $true
Case-Local 'noswitch-root' "$Dir\st-local3" $false | Select-Object -First 1
Remove-Item -LiteralPath "$local\windows\icon.ico"
Case-Local 'partial' "$Dir\st-local2" $true | Select-Object -First 1
[IO.File]::WriteAllText("$local\windows\icon.ico", 'LOCAL-ICO', $enc)
[IO.File]::WriteAllText("$local\install.sh", "echo cut off", $enc)
Case-Local 'cutoff' "$Dir\st-local4" $true | Select-Object -Last 1
"network-calls=" + $script:net
# the guard itself: the real download function does reach the (replaced) web call
. "$local\install-windows.ps1" -NoRun -StateDir "$Dir\st-guard" -TestStubDir "$Dir\stubs"
try { Get-Download 'http://example.invalid/x' "$Dir\guard-target" } catch { }
"network-guard-trips=" + ($script:net -eq 1)
