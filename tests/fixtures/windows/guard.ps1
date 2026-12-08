# Safety for every harness in this folder. A harness may start a program only by
# a name that resolves INSIDE its own work folder (the stand-ins) or by the full
# path of a Windows program. Nothing here ever reaches the real wt.exe or wsl.exe
# unless Initialize-Harness -RealWsl is used (and then only with SOA_TEST_REAL_WSL=1).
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

# Set up this process: no administrator prompt can ever be started (the script's
# own test-only refusal), and PATH is rebuilt from nothing. Returns '' or why not.
#   default      PATH = <work>\stubs;System32, and both stand-ins must exist and win
#   -NoPrograms  PATH = System32 (the harness starts no program by name)
#   -RealWsl     PATH = System32; refuses unless SOA_TEST_REAL_WSL=1 (the one harness that runs the real wsl.exe)
function Initialize-Harness([string]$Dir, [switch]$NoPrograms, [switch]$RealWsl) {
    $env:SOA_TEST_NO_ELEVATE = '1'
    Remove-Item Env:SOA_WSL_EXE, Env:SOA_WT_EXE -ErrorAction SilentlyContinue
    $sys = Join-Path $env:SystemRoot 'System32'
    if ($RealWsl) {
        if ($env:SOA_TEST_REAL_WSL -ne '1') { return 'REFUSED: SOA_TEST_REAL_WSL=1 is not set' }
        $env:PATH = $sys
        return ''
    }
    if ($NoPrograms) { $env:PATH = $sys; return '' }
    $stubs = Join-Path $Dir 'stubs'
    foreach ($n in 'wsl.exe', 'wt.exe') { if (-not (Test-Path -LiteralPath (Join-Path $stubs $n))) { return "REFUSED: the stand-in $n is missing" } }
    $env:PATH = "$stubs;$sys"
    return (Assert-OnlyStandIns $Dir $env:PATH $Dir)
}
