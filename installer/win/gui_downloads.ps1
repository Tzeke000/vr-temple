# gui_downloads.ps1 DIR - (invitepage-1104) the invite page OFFERS an .irisinvite sitting in the friend's Downloads folder
# (installer/test_win101.sh I4e). Runs IN the VM's desktop session like gui_walk.ps1 (win101 only - never the tower), on a PC
# with NO copy installed (Setup-again keeps the installed invite and offers nothing). Setup.exe runs from DIR\dl, a folder
# WITHOUT an invite; Downloads gets the friend's winfriend.irisinvite + a NEWER file that isn't an invite (must be skipped).
# Welcome -> Folder -> the invite page: "Found winfriend.irisinvite in your Downloads folder - use it?" + a Use it button;
# Use it fills the key and hides the button. Then Setup is closed (nothing installed) and the two files are removed again.
# Stills -> DIR\shots\3c_downloads_offer.png + 3d_downloads_used.png, a log -> DIR\gui_dl.log.
$dir = $args[0]
$log = Join-Path $dir "gui_dl.log"; $shots = Join-Path $dir "shots"
New-Item -ItemType Directory $shots -Force | Out-Null
"start $(Get-Date -Format s)" | Set-Content $log
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @"
using System; using System.Text; using System.Collections.Generic; using System.Runtime.InteropServices;
public class WD { [StructLayout(LayoutKind.Sequential)] public struct R { public int L, T, Rt, B; }
  public delegate bool EP(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out R r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EP cb, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr h, int m, IntPtr w, StringBuilder s);
  [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, int m, IntPtr w, IntPtr l);
  public static List<IntPtr> Kids(IntPtr p) { var k = new List<IntPtr>(); EnumChildWindows(p, (h, l) => { k.Add(h); return true; }, IntPtr.Zero); return k; }
  public static string Txt(IntPtr h) { var s = new StringBuilder(1024); SendMessage(h, 0x000D, (IntPtr)1024, s); return s.ToString(); }
  public static string Cls(IntPtr h) { var s = new StringBuilder(64); GetClassName(h, s, 64); return s.ToString(); } }
"@
function L($m) { "$(Get-Date -Format HH:mm:ss) $m" | Add-Content $log }
function Shot($name, [IntPtr]$h) {
  $r = New-Object WD+R; [void][WD]::GetWindowRect($h, [ref]$r)
  $w = $r.Rt - $r.L; $hh = $r.B - $r.T
  if ($w -le 0 -or $hh -le 0) { L "shot ${name}: no window"; return }
  $bmp = New-Object Drawing.Bitmap $w, $hh
  $g = [Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($r.L, $r.T, 0, 0, $bmp.Size); $g.Dispose()
  $bmp.Save((Join-Path $shots "$name.png"), [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
  L "shot $name ${w}x$hh"
}
function Title([IntPtr]$h) { $sb = New-Object Text.StringBuilder 256; [void][WD]::GetWindowText($h, $sb, 256); $sb.ToString() }
function Keys($k) { [Windows.Forms.SendKeys]::SendWait($k); Start-Sleep -Milliseconds 900 }
function Controls([IntPtr]$h) { [WD]::Kids($h) | ForEach-Object { [pscustomobject]@{ H = $_; Cls = [WD]::Cls($_); Text = [WD]::Txt($_); Vis = [WD]::IsWindowVisible($_) } } }

$key = (Get-Content (Join-Path $dir "goodkey.txt") -Raw).Trim()
$dl = (New-Object -ComObject Shell.Application).NameSpace('shell:Downloads').Self.Path
L "downloads: $dl"
$good = Join-Path $dl "winfriend.irisinvite"; $bad = Join-Path $dl "zz_not_an_invite_test.irisinvite"
if ((Test-Path $good) -or (Test-Path $bad)) { L "FAIL a file of that name is already in Downloads - not touching it"; L "done"; exit 1 }
Copy-Item (Join-Path $dir "winfriend.irisinvite") $good
"; not an invite`r`n[stuff]`r`nx=1" | Set-Content $bad -Encoding ascii
(Get-Item $good).LastWriteTime = (Get-Date).AddMinutes(-10); (Get-Item $bad).LastWriteTime = Get-Date   # the broken one is NEWER
$sd = Join-Path $dir "dl"; New-Item -ItemType Directory $sd -Force | Out-Null
Copy-Item (Join-Path $dir "VRIris-Setup.exe") $sd -Force
try {
  $p = Start-Process (Join-Path $sd "VRIris-Setup.exe") -PassThru
  $h = [IntPtr]::Zero
  for ($i = 0; $i -lt 240; $i++) { Start-Sleep -Milliseconds 500; $p.Refresh(); $h = $p.MainWindowHandle; if ($h -ne [IntPtr]::Zero -and (Title $h) -like "VR Iris*Setup*") { break } }
  if ((Title $h) -notlike "VR Iris*Setup*") { L "FAIL no setup wizard window"; return }
  Start-Sleep 2; [void][WD]::SetForegroundWindow($h); Start-Sleep 1
  Keys "{ENTER}"; Keys "{ENTER}"; Start-Sleep 1
  Shot "3c_downloads_offer" $h
  $c = Controls $h
  $lbl = $c | Where-Object { $_.Vis -and $_.Text -like "Found *Downloads*" } | Select -First 1
  $btn = $c | Where-Object { $_.Cls -eq "Button" -and $_.Text -eq "Use it" } | Select -First 1
  L "offer label: $(if ($lbl) { $lbl.Text } else { '(none)' })"
  L "offer names the valid file: $([bool]($lbl -and $lbl.Text -like 'Found winfriend.irisinvite in your Downloads folder*use it?'))"
  L "use it button shown: $([bool]($btn -and $btn.Vis))"
  L "key box empty before: $(-not ($c | Where-Object { $_.Cls -eq 'Edit' -and $_.Text -eq $key }))"
  if ($btn) {
    [void][WD]::SendMessage($btn.H, 0x00F5, [IntPtr]::Zero, [IntPtr]::Zero); Start-Sleep 2      # BM_CLICK
    Shot "3d_downloads_used" $h
    $c = Controls $h
    $loaded = $c | Where-Object { $_.Vis -and $_.Text -like "Invite file loaded: winfriend.irisinvite*" } | Select -First 1
    $btn2 = $c | Where-Object { $_.H -eq $btn.H } | Select -First 1
    L "after use it: label loaded: $([bool]$loaded), key filled: $([bool]($c | Where-Object { $_.Cls -eq 'Edit' -and $_.Text -eq $key })), button hidden: $(-not $btn2.Vis)"
  }
  $p.Kill()
} finally {
  Start-Sleep 1
  Remove-Item $good, $bad -Force -EA SilentlyContinue
  Remove-Item $sd -Recurse -Force -EA SilentlyContinue
  L "cleaned: $(-not ((Test-Path $good) -or (Test-Path $bad)))"
  L "done"
}
