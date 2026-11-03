# gui_walk_wg.ps1 DIR - the installer's GUI with a format-2 bundle (friends2-1103): the private-network page, the install
# (WireGuard + the key made ON THIS PC), then the "Send this code to Zeke" page: a still, the Copy button -> the clipboard
# holds exactly the public key. Runs in the VM's desktop session ELEVATED (run_interactive.ps1 "!..."; win101 only, never the
# tower) so the WireGuard step needs no UAC click. A THROWAWAY test bundle (TEST-NET endpoint): nothing real is reachable.
$dir = $args[0]
$log = Join-Path $dir "gui_wg.log"; $shots = Join-Path $dir "shots_wg"
Remove-Item $shots -Recurse -Force -EA SilentlyContinue; New-Item -ItemType Directory $shots -Force | Out-Null
"start $(Get-Date -Format s)" | Set-Content $log
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @"
using System; using System.Runtime.InteropServices;
public class W2 { [StructLayout(LayoutKind.Sequential)] public struct R { public int L, T, Rt, B; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out R r);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr FindWindowEx(IntPtr p, IntPtr after, string cls, string title);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n); }
"@
function L($m) { "$(Get-Date -Format HH:mm:ss) $m" | Add-Content $log }
function Shot($name, [IntPtr]$h) {
  $r = New-Object W2+R; [void][W2]::GetWindowRect($h, [ref]$r)
  $w = $r.Rt - $r.L; $hh = $r.B - $r.T
  if ($w -le 0 -or $hh -le 0) { L "shot ${name}: no window"; return }
  $bmp = New-Object Drawing.Bitmap $w, $hh
  $g = [Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($r.L, $r.T, 0, 0, $bmp.Size); $g.Dispose()
  $bmp.Save((Join-Path $shots "$name.png"), [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
  L "shot $name ${w}x$hh"
}
function Title([IntPtr]$h) { $sb = New-Object Text.StringBuilder 256; [void][W2]::GetWindowText($h, $sb, 256); $sb.ToString() }
function Keys($k) { [Windows.Forms.SendKeys]::SendWait($k); Start-Sleep -Milliseconds 900 }

$inst = Join-Path $env:LOCALAPPDATA "Programs\VR Iris"
$p = Start-Process (Join-Path $dir "VRIris-Setup.exe") -PassThru
$h = [IntPtr]::Zero
for ($i = 0; $i -lt 240; $i++) {
  Start-Sleep -Milliseconds 500; $p.Refresh(); $h = $p.MainWindowHandle
  if ($h -ne [IntPtr]::Zero -and (Title $h) -like "VR Iris*Setup*") { break }
}
if ((Title $h) -notlike "VR Iris*Setup*") { L "FAIL no setup wizard window (last: '$(Title $h)')"; L "done"; exit 1 }
Start-Sleep 2; [void][W2]::SetForegroundWindow($h); Start-Sleep 1
Keys "{ENTER}"                                  # welcome
Keys "{ENTER}"                                  # folder
Shot "1_invite_wg" $h
Keys "{ENTER}"                                  # invite (filled in from the bundle)
Start-Sleep 1; Shot "2_private_network" $h
Keys "{ENTER}"                                  # private network (ticked) -> install
for ($i = 0; $i -lt 420; $i++) { Start-Sleep 1; if (Test-Path "$inst\tools\wg_last.txt") { break } }
Start-Sleep 4
L "wg step: $(((Get-Content "$inst\tools\wg_last.txt" -Raw -EA SilentlyContinue) + '').Trim())"
$pub = ((Get-Content "$inst\tools\my_public_key.txt" -Raw -EA SilentlyContinue) + "").Trim()
L "code page title: $(Title $h)"
Shot "3_send_code" $h
# the Copy button on the inner dialog (PostMessage BM_CLICK: its "Copied" box is modal, a SendMessage would wait on it)
$inner = [W2]::FindWindowEx($h, [IntPtr]::Zero, "#32770", $null)
$btn = [W2]::FindWindowEx($inner, [IntPtr]::Zero, "Button", "Copy")
L "copy button found: $($btn -ne [IntPtr]::Zero)"
[Windows.Forms.Clipboard]::Clear()
[void][W2]::PostMessage($btn, 0x00F5, [IntPtr]::Zero, [IntPtr]::Zero)
Start-Sleep 2
$mb = [W2]::GetForegroundWindow(); Shot "4_copied" $mb
$clip = [Windows.Forms.Clipboard]::GetText()
L "clipboard = the public key: $($pub -ne '' -and $clip -eq $pub) (code $($pub.Length) chars, head $(if ($pub) { $pub.Substring(0,6) }))"
# the "Copied" box: Enter on it, and if it's still there, close it (11-03: a stray Enter missed it and the walk ran a step behind)
if ($mb -ne $h) { [void][W2]::SetForegroundWindow($mb); Start-Sleep 1; Keys "{ENTER}" }
if ($mb -ne $h -and (Title $mb) -ne "") { [void][W2]::PostMessage($mb, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero); Start-Sleep 1 }
L "copied box closed: $((Title $mb) -eq '' -or $mb -eq $h)"
[void][W2]::SetForegroundWindow($h); Start-Sleep 1
Keys "{ENTER}"                                  # Next -> Finish
Start-Sleep 2; Shot "5_finish" $h
[void][W2]::SetForegroundWindow($h); Start-Sleep 1
Keys "{ENTER}"                                  # Finish (the game may start: killed below)
# Setup must be gone: a window left open keeps the install folder as its current directory (11-03: the final uninstall
# then left an empty folder behind)
if (-not $p.WaitForExit(20000)) { L "setup still open after Finish - killed"; $p.Kill() } else { L "setup closed" }
for ($i = 0; $i -lt 15 -and -not (Get-Process VRIris -EA SilentlyContinue); $i++) { Start-Sleep 1 }
L "game started: $([bool](Get-Process VRIris -EA SilentlyContinue))"
Get-Process VRIris -EA SilentlyContinue | Stop-Process -Force
L "done"
