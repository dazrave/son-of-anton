# Builds tiny stand-in programs for the Windows tests (real compiled .exe files
# in a folder the test made): wsl.exe (answers --soa-stand-in with SOA-STAND-IN-WSL; fails "--exec adduser" and other /usr/sbin names by bare name like the real one; SOA_STUB_MODE not-installed / unable-to-start / package-but-no-vmp (package there, Virtual Machine Platform off: status and list both exit 0) copies the real messages and exit codes; logs its arguments and prints what a file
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
      string tmpV = Environment.GetEnvironmentVariable("TEMP");
      File.AppendAllText(log, "env TEMP=" + tmpV + " TMP=" + Environment.GetEnvironmentVariable("TMP") + " temp-exists=" + (!string.IsNullOrEmpty(tmpV) && Directory.Exists(tmpV)) + "\n", new UTF8Encoding(false));
    }
    // Behaviour measured on a real Windows 11 VM (see docs/WINDOWS-VM-CHECKS.md):
    // 1. programs in /usr/sbin are NOT found by "--exec <bare name>" (execvpe fails), only by full path
    string[] sbin = { "adduser", "usermod", "useradd", "groupadd", "addgroup", "deluser", "chpasswd", "visudo", "groupmod", "userdel" };
    for (int i = 0; i + 1 < a.Length; i++) {
      if (a[i] == "--exec") {
        if (a[i + 1].IndexOf('/') < 0 && Array.IndexOf(sbin, a[i + 1]) >= 0) {
          var er = Console.OpenStandardError();
          var eb = Encoding.UTF8.GetBytes("<3>WSL (457 - Relay) ERROR: CreateProcessCommon:881: execvpe(" + a[i + 1] + ") failed: No such file or directory\n");
          er.Write(eb, 0, eb.Length); er.Flush();
          return 1;
        }
        break;
      }
    }
    // 2. SOA_STUB_MODE shapes what wsl.exe says. Real wsl.exe writes its messages as UTF-16 (no BOM)
    //    to standard error, except "--status" and "-l -v" text after install, which go to standard output.
    string mode = Environment.GetEnvironmentVariable("SOA_STUB_MODE");
    if (mode == "not-installed") {
      var u16 = new UnicodeEncoding(false, false);
      var eb2 = u16.GetBytes("The Windows Subsystem for Linux is not installed. You can install by running 'wsl.exe --install'.\r\nFor more information please visit https://aka.ms/wslinstall\r\n");
      var er2 = Console.OpenStandardError(); er2.Write(eb2, 0, eb2.Length); er2.Flush();
      return (a.Length > 0 && a[0] == "--status") ? 50 : 1;
    }
    if (mode == "unable-to-start" || mode == "package-but-no-vmp") {
      var u16 = new UnicodeEncoding(false, false);
      var so = Console.OpenStandardOutput();
      if (a.Length > 0 && a[0] == "--status") { var b1 = u16.GetBytes("WSL2 is unable to start since virtualization is not enabled.\r\nEnable Virtual Machine Platform by running wsl.exe --install --no-distribution\r\n"); so.Write(b1, 0, b1.Length); so.Flush(); return 0; }
      if (a.Length > 0 && a[0] == "--version") return 0;
      if (a.Length > 1 && a[0] == "-l" && a[1] == "-q") return 0;
      if (a.Length > 1 && a[0] == "-l" && a[1] == "-v") { var b2 = u16.GetBytes("Windows Subsystem for Linux has no installed distributions.\r\n"); so.Write(b2, 0, b2.Length); so.Flush(); return -1; }
      if (a.Length > 0 && (a[0] == "-d" || a[0] == "--install")) {
        var b3 = u16.GetBytes("There is no distribution with the supplied name.\r\nError code: Wsl/Service/WSL_E_DISTRO_NOT_FOUND\r\n");
        var er3 = Console.OpenStandardError(); er3.Write(b3, 0, b3.Length); er3.Flush(); return -1;
      }
    }
    // SOA_STUB_START_FAILS=N with SOA_STUB_COUNTER=<file>: the first N runs of "-d <name> --exec true" fail like a
    // Linux that is not quite up yet; later runs work
    string sf = Environment.GetEnvironmentVariable("SOA_STUB_START_FAILS");
    string cf = Environment.GetEnvironmentVariable("SOA_STUB_COUNTER");
    if (!string.IsNullOrEmpty(sf) && !string.IsNullOrEmpty(cf) && a.Length == 4 && a[0] == "-d" && a[2] == "--exec" && a[3] == "true") {
      int seen = File.Exists(cf) ? int.Parse(File.ReadAllText(cf).Trim()) : 0;
      seen++; File.WriteAllText(cf, seen.ToString());
      if (seen <= int.Parse(sf)) {
        var u16s = new UnicodeEncoding(false, false);
        var bs = u16s.GetBytes("The distribution failed to start. Error code: 17, failure step: 3\r\nE_FAIL\r\n");
        var ers = Console.OpenStandardError(); ers.Write(bs, 0, bs.Length); ers.Flush();
        return 1;
      }
    }
    // SOA_STUB_TEMP_WRITE "name=text": writes that file into TEMP (like the installer's log or a downloaded installer)
    string tw = Environment.GetEnvironmentVariable("SOA_STUB_TEMP_WRITE");
    if (!string.IsNullOrEmpty(tw) && tw.IndexOf('=') > 0) {
      string tdir = Environment.GetEnvironmentVariable("TEMP");
      int eq = tw.IndexOf('=');
      if (!string.IsNullOrEmpty(tdir) && Directory.Exists(tdir)) File.WriteAllText(Path.Combine(tdir, tw.Substring(0, eq)), tw.Substring(eq + 1), new UTF8Encoding(false));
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
