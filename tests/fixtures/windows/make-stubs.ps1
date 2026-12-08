# Builds tiny stand-in programs for the Windows tests (real compiled .exe files
# in a folder the test made): wsl.exe (answers --soa-stand-in with SOA-STAND-IN-WSL; logs its arguments and prints what a file
# says, writes a file to standard error, can sleep), and wt.exe (logs, then runs the "<shell> /c ..." part of its command line in
# the folder given by -d, the way Windows Terminal does; checked against the real
# one for names with & ; ( ) ' and %). Usage: make-stubs.ps1 -Dir <work folder>   (builds <work folder>\stubs)
param([Parameter(Mandatory)][string]$Dir)
# Starts no program by name; the compiler Add-Type uses is found by its own full path.
$env:SOA_TEST_NO_ELEVATE = '1'
$env:PATH = Join-Path $env:SystemRoot 'System32'
$Out = Join-Path $Dir 'stubs'
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$wsl = @'
using System; using System.IO; using System.Text;
public static class P {
  public static int Main(string[] a) {
    if (a.Length == 1 && a[0] == "--soa-stand-in") { Console.Out.Write("SOA-STAND-IN-WSL"); return 0; }
    string log = Environment.GetEnvironmentVariable("SOA_STUB_LOG");
    if (!string.IsNullOrEmpty(log)) {
      var sb = new StringBuilder();
      foreach (var x in a) { sb.Append("[").Append(x).Append("]"); }
      File.AppendAllText(log, "exe " + System.Reflection.Assembly.GetEntryAssembly().Location + "\n", new UTF8Encoding(false));
      File.AppendAllText(log, "wsl" + sb.ToString() + "\n", new UTF8Encoding(false));
    }
    string outFile = Environment.GetEnvironmentVariable("SOA_STUB_OUT");
    if (!string.IsNullOrEmpty(outFile) && File.Exists(outFile)) {
      var o = Console.OpenStandardOutput(); var b = File.ReadAllBytes(outFile); o.Write(b, 0, b.Length); o.Flush();
    }
    string errFile = Environment.GetEnvironmentVariable("SOA_STUB_ERR");
    if (!string.IsNullOrEmpty(errFile) && File.Exists(errFile)) {
      var e = Console.OpenStandardError(); var b2 = File.ReadAllBytes(errFile); e.Write(b2, 0, b2.Length); e.Flush();
    }
    string nap = Environment.GetEnvironmentVariable("SOA_STUB_SLEEP");
    if (!string.IsNullOrEmpty(nap)) System.Threading.Thread.Sleep(int.Parse(nap));
    string code = Environment.GetEnvironmentVariable("SOA_STUB_CODE");
    return string.IsNullOrEmpty(code) ? 0 : int.Parse(code);
  }
}
'@
$wt = @'
using System; using System.Diagnostics; using System.IO; using System.Text;
public static class P {
  public static int Main(string[] a) {
    string cl = Environment.CommandLine;
    string log = Environment.GetEnvironmentVariable("SOA_STUB_LOG");
    if (!string.IsNullOrEmpty(log)) File.AppendAllText(log, "wt " + cl + "\n", new UTF8Encoding(false));
    int i = cl.IndexOf(" /c ", StringComparison.Ordinal);
    if (i < 0) return 9;
    string shell = Environment.GetEnvironmentVariable("ComSpec");
    if (string.IsNullOrEmpty(shell)) shell = Path.Combine(Environment.GetEnvironmentVariable("SystemRoot"), "System32", "cmd.exe");
    var psi = new ProcessStartInfo(shell, cl.Substring(i + 1));
    psi.UseShellExecute = false;
    int d = cl.IndexOf(" -d \"", StringComparison.Ordinal);
    if (d >= 0) {
      int e = cl.IndexOf('"', d + 5);
      psi.WorkingDirectory = cl.Substring(d + 5, e - d - 5).Replace("\\;", ";");
    }
    var p = Process.Start(psi); p.WaitForExit(); return p.ExitCode;
  }
}
'@
foreach ($pair in @(@('wsl', $wsl), @('wt', $wt))) {
    $exe = Join-Path $Out ($pair[0] + '.exe')
    Add-Type -TypeDefinition $pair[1] -OutputAssembly $exe -OutputType ConsoleApplication -ErrorAction Stop
}
# The marker that lets install-windows.ps1 -TestStubDir use this folder (it refuses a folder without it).
Set-Content -LiteralPath (Join-Path $Out 'soa-test-stubs.marker') -Value 'stand-in programs for the tests; nothing here is real' -Encoding ASCII
