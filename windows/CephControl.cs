// CephControl.exe - launcher for CephControl.ps1 in the same folder (elevates, hidden PowerShell window).
// Build: csc /target:winexe /win32icon:ceph-control.ico /out:CephControl.exe CephControl.cs   (install.ps1 does this)
using System; using System.Diagnostics; using System.IO; using System.Security.Principal;
class P {
  static int Main() {
    string ps1 = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "CephControl.ps1");
    var psi = new ProcessStartInfo("powershell.exe", "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + ps1 + "\"");
    psi.UseShellExecute = true; psi.WindowStyle = ProcessWindowStyle.Hidden;
    if (!new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator)) psi.Verb = "runas";
    try { Process.Start(psi); return 0; } catch (Exception) { return 1; }
  }
}
