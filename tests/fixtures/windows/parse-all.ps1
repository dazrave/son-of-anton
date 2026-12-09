# Parses every PowerShell file of the Windows setup without running any of them, and the fixed
# text the elevated step runs (it is stored inside install-windows.ps1). Prints parse-ok=FILE for
# a file with no error, and FILE:LINE: message for each error. Exit code 1 if anything failed to
# parse, otherwise 0. Starts no program. Run it first on a new machine:
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\fixtures\windows\parse-all.ps1
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..\..')).Path
$files = @()
$files += Get-ChildItem -LiteralPath (Join-Path $root 'windows') -Filter '*.ps1' -ErrorAction SilentlyContinue
$files += Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.ps1'
$files += Get-Item -LiteralPath (Join-Path $root 'install-windows.ps1')
$failed = 0
$checked = 0
foreach ($f in $files) {
    $tokens = $null; $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errors)
    $checked++
    if ($errors -and $errors.Count -gt 0) {
        $failed++
        foreach ($e in $errors) { Write-Output ("{0}:{1}: {2}" -f $f.FullName, $e.Extent.StartLineNumber, $e.Message) }
    } else {
        Write-Output ("parse-ok=" + $f.Name)
    }
}
# the fixed text run by the elevated step
$main = Get-Content -LiteralPath (Join-Path $root 'install-windows.ps1') -Raw
$m = [regex]::Match($main, "(?s)function Get-ElevatedSwitchOnScript \{\s*return @'\r?\n(.*?)\r?\n'@")
$checked++
if (-not $m.Success) {
    $failed++
    Write-Output 'install-windows.ps1:0: the fixed text of the elevated step was not found'
} else {
    $tokens = $null; $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseInput($m.Groups[1].Value, [ref]$tokens, [ref]$errors)
    if ($errors -and $errors.Count -gt 0) {
        $failed++
        foreach ($e in $errors) { Write-Output ("elevated-script:{0}: {1}" -f $e.Extent.StartLineNumber, $e.Message) }
    } else {
        Write-Output 'parse-ok=elevated-script'
    }
}
Write-Output ("parse-all: checked {0}, failed {1}" -f $checked, $failed)
if ($failed -gt 0) { exit 1 }
exit 0
