# dump.ps1 PID OUTFILE — full-memory minidump of a (hung) process via dbghelp (built into Windows; nothing installed)
param([int]$procId, [string]$out)
Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices; using Microsoft.Win32.SafeHandles;
public static class Dmp {
  [DllImport("dbghelp.dll", SetLastError=true)]
  public static extern bool MiniDumpWriteDump(IntPtr hProcess, uint pid, SafeFileHandle hFile, uint type, IntPtr e, IntPtr u, IntPtr c);
}
"@
$p = Get-Process -Id $procId
$fs = [System.IO.File]::Create($out)
# FullMemory 0x2 | HandleData 0x4 | UnloadedModules 0x20 | ProcessThreadData 0x100 | FullMemoryInfo 0x800 | ThreadInfo 0x1000
$ok = [Dmp]::MiniDumpWriteDump($p.Handle, [uint32]$procId, $fs.SafeFileHandle, [uint32](0x2 -bor 0x4 -bor 0x20 -bor 0x100 -bor 0x800 -bor 0x1000), [IntPtr]::Zero, [IntPtr]::Zero, [IntPtr]::Zero)
$err = [Runtime.InteropServices.Marshal]::GetLastWin32Error()
$fs.Close()
"dump ok=$ok err=$err size=$([math]::Round((Get-Item $out).Length/1MB)) MB -> $out"
