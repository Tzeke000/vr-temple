# gui_walk.ps1 DIR - the installer's GUI pages like a friend clicks them (friends-1103, installer/test_win101.sh). Runs IN the
# VM's desktop session (a one-off scheduled task, win101 only - never the tower): Setup.exe from DIR with the friend's
# .irisinvite next to it; Enter = the focused/default button. Stills of every page -> DIR\shots\*.png, a log -> DIR\gui.log.
# Then Finish with "Start VR Iris now" ticked: the game starts (first launch -> the setup wizard) -> a still of that -> killed.
# (bugpass-1104) Then Setup AGAIN from a folder with NO invite file (an update / repair, the way Zeke told friends: "rerun
# Setup, invite and key stay"): the invite page must already hold the installed key - Next goes on without a message box.
$dir = $args[0]
$log = Join-Path $dir "gui.log"; $shots = Join-Path $dir "shots"
Remove-Item $shots -Recurse -Force -EA SilentlyContinue; New-Item -ItemType Directory $shots -Force | Out-Null
"start $(Get-Date -Format s)" | Set-Content $log
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @"
using System; using System.Runtime.InteropServices;
public class W { [StructLayout(LayoutKind.Sequential)] public struct R { public int L, T, Rt, B; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out R r);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n); }
"@
function L($m) { "$(Get-Date -Format HH:mm:ss) $m" | Add-Content $log }
function Shot($name, [IntPtr]$h) {
  $r = New-Object W+R; [void][W]::GetWindowRect($h, [ref]$r)
  $w = $r.Rt - $r.L; $hh = $r.B - $r.T
  if ($w -le 0 -or $hh -le 0) { L "shot ${name}: no window"; return }
  $bmp = New-Object Drawing.Bitmap $w, $hh
  $g = [Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($r.L, $r.T, 0, 0, $bmp.Size); $g.Dispose()
  $bmp.Save((Join-Path $shots "$name.png"), [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
  L "shot $name ${w}x$hh"
}
function Title([IntPtr]$h) { $sb = New-Object Text.StringBuilder 256; [void][W]::GetWindowText($h, $sb, 256); $sb.ToString() }
function Keys($k) { [Windows.Forms.SendKeys]::SendWait($k); Start-Sleep -Milliseconds 900 }

$key = (Get-Content (Join-Path $dir "goodkey.txt") -Raw).Trim()
$p = Start-Process (Join-Path $dir "VRIris-Setup.exe") -PassThru
# a 336 MB installer first shows a small "verifying installer: N%" window (its CRC check): wait for the WIZARD window
$h = [IntPtr]::Zero
for ($i = 0; $i -lt 240; $i++) {
  Start-Sleep -Milliseconds 500; $p.Refresh(); $h = $p.MainWindowHandle
  if ($h -ne [IntPtr]::Zero -and (Title $h) -like "VR Iris*Setup*") { break }
}
if ((Title $h) -notlike "VR Iris*Setup*") { L "FAIL no setup wizard window (last: '$(Title $h)')"; L "done"; exit 1 }
Start-Sleep 2; [void][W]::SetForegroundWindow($h); Start-Sleep 1
L "window: $(Title $h)"
Shot "1_welcome" $h
Keys "{ENTER}"; Shot "2_folder" $h
Keys "{ENTER}"; Shot "3_invite" $h
# a WRONG key: the page refuses it with a message box (the box is the foreground window)
Keys "^a"; Keys "ABCD-0OI1"; Keys "{ENTER}"; Start-Sleep 1
$mb = [W]::GetForegroundWindow()
L "after bad key: a message box: $($mb -ne $h) (foreground '$(Title $mb)')"
Shot "4_bad_key" $mb
Keys "{ENTER}"
# the right key, typed the messy way a person might (lower case, spaces)
Keys "^a"; Keys ($key.ToLower().Replace("-", " ")); Shot "5_invite_typed" $h
Keys "{ENTER}"
$inst = Join-Path $env:LOCALAPPDATA "Programs\VR Iris"
for ($i = 0; $i -lt 240; $i++) { Start-Sleep 1; if (Test-Path "$inst\Uninstall.exe") { break } }
Start-Sleep 4
Shot "6_finish" $h
L "installed: $(Test-Path "$inst\Uninstall.exe"), invite: $((Get-Content "$inst\invite.txt" -Raw -EA SilentlyContinue).Trim() -eq $key)"
Keys "{ENTER}"                                        # Finish, with "Start VR Iris now" ticked
$g = $null
for ($i = 0; $i -lt 30 -and -not $g; $i++) { Start-Sleep 1; $g = Get-Process VRIris -EA SilentlyContinue | Select -First 1 }
L "game started by Finish: $([bool]$g) $(if ($g) { $g.Path })"
if ($g) {
  # the first launch: wait for the window, then for the setup wizard to come up (software GL here: slow)
  $ud = Join-Path $env:APPDATA "Godot\app_userdata\VR Iris"
  for ($i = 0; $i -lt 240; $i++) {
    Start-Sleep 1; $g.Refresh()
    if ($g.HasExited) { L "game exited ($($g.ExitCode))"; break }
    $lg = Get-ChildItem (Join-Path $ud "logs") -Filter *.log -EA SilentlyContinue | Sort LastWriteTime | Select -Last 1
    if ($lg -and (Select-String -Path $lg.FullName -Pattern "\[setup\] page welcome" -Quiet)) { L "wizard up after $i s"; Start-Sleep 3; break }
  }
  if (-not $g.HasExited) { [void][W]::SetForegroundWindow($g.MainWindowHandle); Start-Sleep 1; Shot "7_first_launch" $g.MainWindowHandle; $g.Kill() }
}
$again = Join-Path $dir "again"
New-Item -ItemType Directory $again -Force | Out-Null; Copy-Item (Join-Path $dir "VRIris-Setup.exe") $again -Force
$p = Start-Process (Join-Path $again "VRIris-Setup.exe") -PassThru
$h = [IntPtr]::Zero
for ($i = 0; $i -lt 240; $i++) { Start-Sleep -Milliseconds 500; $p.Refresh(); $h = $p.MainWindowHandle; if ($h -ne [IntPtr]::Zero -and (Title $h) -like "VR Iris*Setup*") { break } }
if ((Title $h) -like "VR Iris*Setup*") {
  Start-Sleep 2; [void][W]::SetForegroundWindow($h); Start-Sleep 1
  $before = (Get-Item "$inst\invite.txt").LastWriteTime
  Keys "{ENTER}"; Keys "{ENTER}"; Shot "8_again_invite" $h
  Keys "{ENTER}"; Start-Sleep 1
  $fg = [W]::GetForegroundWindow()
  L "setup again: invite page went on without a message box: $($fg -eq $h) (foreground '$(Title $fg)')"
  if ($fg -ne $h) { Shot "8b_again_box" $fg; Keys "{ENTER}"; $p.Kill() }
  else {
    for ($i = 0; $i -lt 240; $i++) { Start-Sleep 1; if ((Get-Item "$inst\invite.txt").LastWriteTime -ne $before) { break } }
    Start-Sleep 4; Shot "9_again_finish" $h
    L "setup again: installed, invite kept: $((Get-Content "$inst\invite.txt" -Raw -EA SilentlyContinue).Trim() -eq $key)"
    Keys "{ENTER}"; Start-Sleep 5
    Get-Process VRIris -EA SilentlyContinue | Stop-Process -Force
  }
} else { L "setup again: FAIL no wizard window" }
Remove-Item $again -Recurse -Force -EA SilentlyContinue
L "done"
