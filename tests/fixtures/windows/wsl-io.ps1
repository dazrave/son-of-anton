# Text and paths going to and from wsl.exe, with a stand-in wsl.exe that logs its
# arguments and prints the bytes of a file. Usage: -Dir <work folder> -Script <install-windows.ps1>
param([string]$Dir, [string]$Script)
. "$PSScriptRoot\guard.ps1"
$refused = Initialize-Harness $Dir
if ($refused) { "harness-refused=$refused"; return }
. $Script -NoRun -StateDir "$Dir\st-io" -TestStubDir "$Dir\stubs"
$stub = "$Dir\stubs\wsl.exe"
$script:WslProgram = $stub
$log = "$Dir\io-args.log"
$env:SOA_STUB_LOG = $log
$e = [string][char]0xE9
$enc = New-Object Text.UTF8Encoding($false)
function Bytes([string]$Name, [byte[]]$B) { $p = "$Dir\$Name"; [IO.File]::WriteAllBytes($p, $B); return $p }

# --- decoding raw bytes ---
"dec-empty=[" + (ConvertFrom-ProgramBytes @()) + "]"
"dec-utf16-bom=" + (ConvertFrom-ProgramBytes ([byte[]](@(0xFF, 0xFE) + [Text.Encoding]::Unicode.GetBytes("Default Version: 2"))))
"dec-utf16-nobom=" + (ConvertFrom-ProgramBytes ([Text.Encoding]::Unicode.GetBytes("Default Distribution: Ubuntu")))
"dec-utf16-accent=" + ((ConvertFrom-ProgramBytes ([Text.Encoding]::Unicode.GetBytes("Distribuci${e}n predeterminada"))) -eq "Distribuci${e}n predeterminada")
"dec-utf16-short=" + (ConvertFrom-ProgramBytes ([Text.Encoding]::Unicode.GetBytes("A")))
"dec-utf8-accent=" + ((ConvertFrom-ProgramBytes ($enc.GetBytes("/mnt/c/Users/Jos${e}/x"))) -eq "/mnt/c/Users/Jos${e}/x")
"dec-utf8-bom=" + (ConvertFrom-ProgramBytes ([byte[]](@(0xEF, 0xBB, 0xBF) + $enc.GetBytes("ok"))))
"dec-ascii=" + (ConvertFrom-ProgramBytes ([Text.Encoding]::ASCII.GetBytes("plain text")))
"dec-oem-fallback-length=" + (ConvertFrom-ProgramBytes ([byte[]](0x63, 0x61, 0x66, 0xE9))).Length

# --- Invoke-WslCapture through the stand-in ---
$env:SOA_STUB_OUT = Bytes 'out16.bin' ([byte[]](@(0xFF, 0xFE) + [Text.Encoding]::Unicode.GetBytes("Default Distribution: Ubuntu`r`nDefault Version: 2`r`n")))
$env:SOA_STUB_CODE = '0'
$r = Invoke-WslCapture @('--status')
"cap-utf16-code=" + $r.Code
"cap-utf16-text=" + ($r.Text -replace "`n", '|')
$env:SOA_STUB_OUT = Bytes 'out8.bin' ($enc.GetBytes("/mnt/c/Users/Jos${e}/caf${e}/install.sh"))
$r = Invoke-WslCapture @('-d', 'Ubuntu', '--exec', 'echo')
"cap-utf8-same=" + ($r.Text -eq "/mnt/c/Users/Jos${e}/caf${e}/install.sh")
$env:SOA_STUB_CODE = '7'
"cap-code=" + (Invoke-WslCapture @('x')).Code
Remove-Item Env:SOA_STUB_OUT; Remove-Item Env:SOA_STUB_CODE
$script:WslProgram = "$Dir\stubs\does-not-exist.exe"
$r = Invoke-WslCapture @('x')
"cap-missing-program=" + ($r.Code -ne 0)
$script:WslProgram = $stub

# --- a Windows path goes in as ONE argument, unchanged ---
$long = "C:\Users\Jos${e}\AppData\Local\" + ((1..12 | ForEach-Object { "folder-number-$_" }) -join '\') + "\install.sh"
$paths = [ordered]@{
    accent   = "C:\Users\Jos${e}\AppData\Local\SonOfAnton\install.sh"
    spaces   = "C:\Users\Ann Lee\AppData\Local\SonOfAnton\install.sh"
    amp      = "C:\Users\A&B\AppData\Local\SonOfAnton\install.sh"
    parens   = "C:\Users\Ann (Home)\AppData\Local\SonOfAnton\install.sh"
    quote    = "C:\Users\it's me\AppData\Local\SonOfAnton\install.sh"
    percent  = "C:\Users\50%off %PATH%\AppData\Local\SonOfAnton\install.sh"
    otherdrv = "D:\Profiles\Jos${e}\SonOfAnton\install.sh"
    long     = $long
    mixed    = "E:\caf${e} & (b) 'c' %d%\x\install.sh"
}
"long-length=" + $long.Length
foreach ($k in $paths.Keys) {
    Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
    $code = Invoke-Native $stub (Get-InstallerHandoffArgs $paths[$k])
    $lines = @(Get-Content -LiteralPath $log -Encoding UTF8)
    $got = @($lines | Where-Object { $_ -match '^wsl\[' })[0]
    $ok = $got.EndsWith('[soa][' + $paths[$k] + ']')
    "path-$k=" + $ok + " code=" + $code + " argcount=" + ($got -split '\]\[').Count
}
"handoff-script-has-wslpath=" + (@(Get-InstallerHandoffArgs 'C:\x')[5] -match 'wslpath -u "\$1"')
"handoff-no-path-in-script=" + (-not ((@(Get-InstallerHandoffArgs 'C:\Users\Zed\x')[5]) -match 'Zed'))

# --- quoting a command line ---
"quote-plain=" + (ConvertTo-ArgumentString @('a b', 'c'))
"quote-inner=" + (ConvertTo-ArgumentString @('say "hi"'))
"quote-trailing-backslash=" + (ConvertTo-ArgumentString @('C:\a b\'))
