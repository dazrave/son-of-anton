# Safety for every harness in this folder. A harness may start a program only by
# a name that resolves INSIDE its own work folder (the stand-ins) or by the full
# path of a Windows program. Nothing here ever reaches the real wt.exe or wsl.exe
# unless Initialize-Harness -RealWsl -AllowReal is used (the test script passes -AllowReal only with SOA_TEST_REAL_WSL=1).
# Dot-source this file, then call Initialize-Harness and stop if it returns text.

# Every place a program name would be found, as `where.exe` sees it, with the PATH
# and the current folder given (where.exe looks in the current folder first).
function Get-Resolved([string]$Name, [string]$Path, [string]$Cwd) {
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = Join-Path $env:SystemRoot 'System32\where.exe'
    $psi.Arguments = $Name
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.WorkingDirectory = $Cwd
    $psi.EnvironmentVariables['PATH'] = $Path
    $p = [Diagnostics.Process]::Start($psi)
    $o = $p.StandardOutput.ReadToEnd(); [void]$p.StandardError.ReadToEnd(); $p.WaitForExit()
    return @(($o -split "`r?`n") | Where-Object { $_.Trim() -ne '' })
}

function Test-Inside([string]$Path, [string]$Dir) {
    $full = [IO.Path]::GetFullPath($Path); $root = [IO.Path]::GetFullPath($Dir).TrimEnd('\') + '\'
    return $full.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)
}

# '' when this PATH and folder can only reach the stand-ins; otherwise why not.
# wt.exe must resolve (first) inside the work folder, or, when $NoTerminal, to nothing.
function Assert-OnlyStandIns([string]$Dir, [string]$Path, [string]$Cwd, [bool]$NoTerminal = $false) {
    $wsl = @(Get-Resolved 'wsl.exe' $Path $Cwd)
    if ($wsl.Count -eq 0 -or -not (Test-Inside $wsl[0] $Dir)) { return "REFUSED: wsl.exe would resolve to [$($wsl -join ';')], not a stand-in" }
    $wt = @(Get-Resolved 'wt.exe' $Path $Cwd)
    if ($NoTerminal) {
        if ($wt.Count -ne 0) { return "REFUSED: wt.exe must not be found at all but resolves to [$($wt -join ';')]" }
    } else {
        if ($wt.Count -eq 0 -or -not (Test-Inside $wt[0] $Dir)) { return "REFUSED: wt.exe would resolve to [$($wt -join ';')], not a stand-in" }
    }
    return ''
}

# '' when <stubs>\wsl.exe exists, has the marker file beside it and answers the
# self-identifying probe like the stand-in does; otherwise one plain line saying why.
# This is the only wsl.exe a harness may ever start (and the probe is the only call).
function Test-StandIn([string]$Stubs) {
    $exe = Join-Path $Stubs 'wsl.exe'
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { return "REFUSED: the stand-in wsl.exe is missing ($exe)" }
    if (-not (Test-Path -LiteralPath (Join-Path $Stubs 'soa-test-stubs.marker') -PathType Leaf)) { return "REFUSED: no soa-test-stubs.marker beside the stand-in wsl.exe ($Stubs)" }
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $exe; $psi.Arguments = '--soa-stand-in'
    $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.CreateNoWindow = $true
    $p = [Diagnostics.Process]::Start($psi)
    $o = $p.StandardOutput.ReadToEnd(); [void]$p.StandardError.ReadToEnd(); [void]$p.WaitForExit(15000)
    if ($o -ne 'SOA-STAND-IN-WSL') { return "REFUSED: $exe did not answer as the stand-in does (it may be a real program)" }
    return ''
}

# Set up this process: no administrator prompt can ever be started (the script's
# own test-only refusal), and PATH is rebuilt from nothing. Returns '' or why not.
#   default      PATH = <work>\stubs;System32, and both stand-ins must exist and win
#   -NoPrograms  PATH = System32 (the harness starts no program by name)
#   -RealWsl     PATH = System32; refuses unless -AllowReal is also given (the one harness that runs the real wsl.exe;
#                the test script passes -AllowReal only when SOA_TEST_REAL_WSL=1 is set in ITS shell, as a
#                parameter, never through the environment)
function Initialize-Harness([string]$Dir, [switch]$NoPrograms, [switch]$RealWsl, [switch]$AllowReal) {
    $env:SOA_TEST_NO_ELEVATE = '1'
    $sys = Join-Path $env:SystemRoot 'System32'
    if ($RealWsl) {
        if (-not $AllowReal) { return 'REFUSED: the real wsl.exe was not allowed (-AllowReal is only passed when SOA_TEST_REAL_WSL=1 is set in the test shell)' }
        $env:PATH = $sys
        return ''
    }
    $stubs = Join-Path $Dir 'stubs'
    $notStandIn = Test-StandIn $stubs
    if ($notStandIn) { return $notStandIn }
    if ($NoPrograms) { $env:PATH = $sys; return '' }
    foreach ($n in 'wsl.exe', 'wt.exe') { if (-not (Test-Path -LiteralPath (Join-Path $stubs $n))) { return "REFUSED: the stand-in $n is missing" } }
    $env:PATH = "$stubs;$sys"
    return (Assert-OnlyStandIns $Dir $env:PATH $Dir)
}
