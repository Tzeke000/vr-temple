# inst_check.ps1 MODE ... - the installer test's Windows side (friends-1103, installer/test_win101.sh). Runs over ssh (session 0).
#   refuse SETUP BUNDLE_BAD          silent installs that must be REFUSED (exit 2): bad keys, a bad server, a bad bundle, no server
#   install SETUP BUNDLE             silent install from the bundle (default folder) -> "INST {json}" (files, invite, shortcuts, reg)
#   launch SECS APPDATA_DIR SHOTDIR AUTO   start the game the way the desktop shortcut does (its target + folder, NO args) with
#                                    a fresh user dir -> "LAUNCH {json}" + the log's [setup]/[net] lines
#   uninstall                        silent uninstall -> "UNINST {json}"
#   wg SETUP BUNDLE                  silent install WITH the WireGuard stage -> "WG {json}"; wgclean MSI = remove tunnel + WireGuard
#   addr WG_SETUP_PS1 PUB...         (friends2-1103) the tunnel address rule (wg_setup.ps1 -AddrOf) -> "ADDR <pub> <address>" lines
#   wgkey SETUP BUNDLE TUN           (friends2-1103) silent install of a format-2 bundle (keys made HERE) -> "WGKEY {json}": the
#                                    conf's address/peer/AllowedIPs, the desktop code = the conf's public key, no private key outside
#                                    the locked conf. Never prints a key.
#   uacwg SETUP BUNDLE TUN           (wgfix-1103, desktop session, NOT elevated) silent install of a WireGuard bundle from a
#                                    FILTERED token (a UAC-split admin, like a friend's PC): the runas branch -> "UACWG {json}"
#   waitkey SECS APPDATA             (desktop session) the game from the shortcut, wizard off, joining through a tunnel that can't
#                                    handshake -> "WAITKEY {json}" + its [net] lines: it must say "waiting for Zeke to approve"
#   reinstall OLD NEW BUNDLE VER     (bugpass-1104) the UPGRADE / "run Setup again" path: OLD Setup from the bundle, a friend's
#                                    own things added (MyAvatars file, tunnel.txt + public key as Setup writes them for a
#                                    keys-made-here tunnel), then NEW Setup with NO bundle/key/server -> "REINST {json}"
#   asuser USER PASS SETUP BUNDLE    (bugpass-1104) a STANDARD (non-admin) user with an unusual profile path (spaces, an
#                                    apostrophe, non-ASCII) installs + uninstalls silently -> "ASUSER {json}"
#   running SETUP BUNDLE             (bugpass-1104) Setup + uninstall while the game RUNS (--headless here): both must refuse
#                                    with exit 4 and touch nothing -> "RUNNING {json}"
$mode = $args[0]
$inst = Join-Path $env:LOCALAPPDATA "Programs\VR Iris"
$desk = [Environment]::GetFolderPath("Desktop")
$sm = Join-Path ([Environment]::GetFolderPath("Programs")) "VR Iris"
function J($tag, $o) { "$tag " + ($o | ConvertTo-Json -Compress -Depth 4) }
function RunSetup([string]$exe, [string[]]$a) {
  $p = Start-Process -FilePath $exe -ArgumentList $a -Wait -PassThru -WindowStyle Hidden
  return $p.ExitCode
}
function Lnk([string]$path) {
  if (-not (Test-Path -LiteralPath $path)) { return $null }
  $s = (New-Object -ComObject WScript.Shell).CreateShortcut($path)
  return @{ target = $s.TargetPath; args = $s.Arguments; dir = $s.WorkingDirectory }
}

switch ($mode) {
  "refuse" {
    $setup = $args[1]; $bad = $args[2]
    $abc = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
    $good = -join (0..17 | % { $abc[($_ * 7 + 3) % 32] })      # a well-formed key, made here (never a real one)
    $g3 = $good.Substring(0,6) + "-" + $good.Substring(6,6) + "-" + $good.Substring(12,6)
    $cases = [ordered]@{
      "empty key"        = @("/S", "/KEY=", "/JOIN=example.invalid:7777")
      "short key"        = @("/S", "/KEY=$($g3.Substring(0,10))", "/JOIN=example.invalid:7777")
      "O and 0 in a key" = @("/S", "/KEY=$($g3.Substring(0,4))O0$($g3.Substring(6))", "/JOIN=example.invalid:7777")
      "symbols"          = @("/S", "/KEY=$($g3.Substring(0,5))!$($g3.Substring(6))", "/JOIN=example.invalid:7777")
      "no server"        = @("/S", "/KEY=$g3")
      "bad server"       = @("/S", "/KEY=$g3", "/JOIN=bad host:7777")
      "bad port"         = @("/S", "/KEY=$g3", "/JOIN=example.invalid:99999")
      "not an invite file" = @("/S", "/BUNDLE=$bad")
    }
    $res = [ordered]@{}
    foreach ($k in $cases.Keys) { $res[$k] = RunSetup $setup $cases[$k] }
    $res["installed anyway"] = Test-Path $inst
    # a good key typed messily (lower case, no dashes) + a server = accepted (then uninstalled again). (Spaces + quotes are
    # covered by I0 on the key check itself: on a command line they'd be the shell's quoting, not the friend's typing.)
    $messy = $g3.ToLower().Replace("-", "")
    $res["messy but good key"] = RunSetup $setup @("/S", "/KEY=$messy", "/JOIN=example.invalid:7777", "/NOWG")
    $res["messy key saved as"] = if (Test-Path "$inst\invite.txt") { if ((Get-Content "$inst\invite.txt" -Raw).Trim() -eq $g3) { "normalised" } else { "WRONG" } } else { "missing" }
    if (Test-Path "$inst\Uninstall.exe") { Start-Process "$inst\Uninstall.exe" -ArgumentList @("/S", "_?=$inst") -Wait -WindowStyle Hidden; Remove-Item "$inst\Uninstall.exe" -Force -EA SilentlyContinue; Remove-Item $inst -Force -Recurse -EA SilentlyContinue }
    J "REFUSE" $res
  }
  "install" {
    $setup = $args[1]; $bundle = $args[2]
    $t0 = Get-Date
    $rc = RunSetup $setup @("/S", "/BUNDLE=$bundle")
    $key = ""; $join = ""
    $ini = Get-Content -LiteralPath $bundle
    foreach ($l in $ini) { if ($l -match '^key=(.+)$') { $key = $matches[1].Trim() }; if ($l -match '^join=(.+)$') { $join = $matches[1].Trim() } }
    $u = Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\VRIris" -EA SilentlyContinue
    $files = @("VRIris.exe", "VRIris.pck", "invite.txt", "join.txt", "Uninstall.exe", "tools\wg_setup.ps1") | ? { -not (Test-Path (Join-Path $inst $_)) }
    $acl = (Get-Acl "$inst\invite.txt" -EA SilentlyContinue).Access | % { "$($_.IdentityReference)" } | Sort -Unique
    J "INST" ([ordered]@{ rc = $rc; secs = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1); dir = $inst; missing = $files
      dlls = @(Get-ChildItem "$inst\*.dll" -EA SilentlyContinue).Count
      invite_ok = ((Get-Content "$inst\invite.txt" -Raw -EA SilentlyContinue) -replace '\s', '') -eq $key
      join_ok = ((Get-Content "$inst\join.txt" -Raw -EA SilentlyContinue) -replace '\s', '') -eq $join
      invite_readers = $acl
      desktop = Lnk "$desk\VR Iris.lnk"; start_menu = @(Get-ChildItem $sm -Filter *.lnk -EA SilentlyContinue | % Name)
      desktop_mode = Lnk "$sm\VR Iris (desktop mode, no headset).lnk"
      uninstall_entry = [bool]$u; uninstall_cmd = $u.UninstallString; display = $u.DisplayName; version = $u.DisplayVersion; size_kb = $u.EstimatedSize
      myavatars = Test-Path "$inst\MyAvatars"; admin_needed = $false })
  }
  "launch" {
    # (runs in the VM's desktop session via run_interactive.ps1: win101 can't open a game window in session 0)
    $secs = [int]$args[1]; $ad = $args[2]; $shots = $args[3]; $auto = $args[4]
    $l = Lnk "$desk\VR Iris.lnk"
    Remove-Item $ad -Recurse -Force -EA SilentlyContinue; New-Item -ItemType Directory $ad -Force | Out-Null
    Remove-Item $shots -Recurse -Force -EA SilentlyContinue
    $psi = New-Object System.Diagnostics.ProcessStartInfo $l.target
    $psi.Arguments = (@("--rendering-driver", "opengl3") + $(if ($l.args) { @($l.args) } else { @() })) -join " "   # (no GPU on win101)
    $psi.WorkingDirectory = $l.dir; $psi.UseShellExecute = $false
    $psi.EnvironmentVariables["APPDATA"] = $ad                       # a brand-new player on this PC
    $psi.EnvironmentVariables["IRIS_MODE"] = "desktop"
    $psi.EnvironmentVariables["IRIS_SETUP_AUTO"] = $auto
    $psi.EnvironmentVariables["IRIS_SETUP_SHOTS"] = $shots
    $glog = Join-Path $ad "Godot\app_userdata\VR Iris\logs\godot.log"
    $crashes = @()
    for ($attempt = 1; $attempt -le 2; $attempt++) {
      $p = [System.Diagnostics.Process]::Start($psi)
      $t0 = Get-Date; $log = ""
      while (((Get-Date) - $t0).TotalSeconds -lt $secs) {
        Start-Sleep 2
        $log = (Get-Content $glog -Raw -EA SilentlyContinue) + ""
        if ($log -match "\[net\] online" -and $log -match "\[setup\] wizard (finished|skipped)") { Start-Sleep 4; break }
        if ($p.HasExited) { break }
      }
      # (11-03: 3 of ~10 first starts on win101 died 2-5 s in, before the log opened - WER 0xc06d007f. A full dump: dinput8.dll
      #  (DirectInput, the engine's gamepad layer) on a thread-pool thread delay-loads ext-ms-win-mininput-inputhost-l1-1-1.dll
      #  !CreateInputHostForProcess, which this VM's inputhost.dll doesn't export - a Windows component mismatch + a race, not
      #  the game. Report it and retry once rather than call the install broken.)
      if ($p.HasExited -and ((Get-Date) - $t0).TotalSeconds -lt 20 -and $log -eq "") { $crashes += "exit 0x{0:x} at start" -f $p.ExitCode; continue }
      break
    }
    $alive = -not $p.HasExited
    if ($alive) { $p.Kill(); $p.WaitForExit(5000) | Out-Null }
    Start-Sleep 1
    $log = (Get-Content $glog -Raw -EA SilentlyContinue) + ""
    $cfg = Join-Path $ad "Godot\app_userdata\VR Iris\settings.cfg"
    J "LAUNCH" ([ordered]@{ target = $l.target; args = $l.args; start_crashes = $crashes; secs = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1); exited_early = -not $alive
      shots = @(Get-ChildItem $shots -Filter *.png -EA SilentlyContinue | % Name)
      settings = @(Get-Content $cfg -EA SilentlyContinue | ? { $_ -match '^(name|avatar|height_m|done)=' } | % { "$_" }) })
    "=== LOG"
    ($log -split "`n") | ? { $_ -match "\[setup\]|\[net\]|\[launch\]|\[load\] cover|SCRIPT ERROR|first frame|ANGLE|OpenGL API" } | Select -First 60
  }
  "reinstall" {
    $old = $args[1]; $new = $args[2]; $bundle = $args[3]; $want = $args[4]
    $key = ""; $join = ""
    foreach ($l in Get-Content -LiteralPath $bundle) { if ($l -match '^key=(.+)$') { $key = $matches[1].Trim() }; if ($l -match '^join=(.+)$') { $join = $matches[1].Trim() } }
    $rc1 = RunSetup $old @("/S", "/BUNDLE=$bundle")
    $v1 = (Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\VRIris" -EA SilentlyContinue).DisplayVersion
    # what a friend's install has by now (markers, not keys): an avatar of their own + the keys-made-here tunnel's files
    Set-Content -LiteralPath "$inst\MyAvatars\mine.vrm" -Value "test avatar" -EA SilentlyContinue
    Set-Content -LiteralPath "$inst\tunnel.txt" -Value "tunnel=iristest`r`npubkey=TESTMARKER" -EA SilentlyContinue
    Set-Content -LiteralPath "$inst\tools\my_public_key.txt" -Value "TESTMARKER" -EA SilentlyContinue
    $h1 = (Get-FileHash "$inst\VRIris.pck" -Algorithm MD5 -EA SilentlyContinue).Hash
    $rc2 = RunSetup $new @("/S")                                   # Setup again: no bundle next to it, no /KEY, no /JOIN
    $u = Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\VRIris" -EA SilentlyContinue
    J "REINST" ([ordered]@{ rc_old = $rc1; rc_new = $rc2; version_old = $v1; version_new = $u.DisplayVersion; version_want = $want
      invite_kept = ((Get-Content "$inst\invite.txt" -Raw -EA SilentlyContinue) -replace '\s', '') -eq $key
      join_kept = ((Get-Content "$inst\join.txt" -Raw -EA SilentlyContinue) -replace '\s', '') -eq $join
      tunnel_kept = ((Get-Content "$inst\tunnel.txt" -Raw -EA SilentlyContinue) + "").Contains("pubkey=TESTMARKER")
      pub_kept = ((Get-Content "$inst\tools\my_public_key.txt" -Raw -EA SilentlyContinue) + "").Trim() -eq "TESTMARKER"
      avatar_kept = Test-Path "$inst\MyAvatars\mine.vrm"
      pck_replaced = ($h1 -ne (Get-FileHash "$inst\VRIris.pck" -Algorithm MD5 -EA SilentlyContinue).Hash)
      old_exe_left = Test-Path "$inst\VRIris.exe.old"; desktop = [bool](Lnk "$desk\VR Iris.lnk") })
    Remove-Item "$inst\MyAvatars\mine.vrm" -Force -EA SilentlyContinue
  }
  "asuser" {
    # (bugpass-1104) a friend who is NOT an administrator, with a profile path that has a space, an apostrophe and a non-ASCII
    # letter. A throwaway local user (a random password made here, never printed) runs inst_check install/uninstall through a
    # one-off scheduled task (a batch logon: no desktop, nothing on screen); the user + its profile are deleted after.
    # $args[1] = the user name as UTF-16 code points joined by "." (ssh can't carry non-ASCII on a command line)
    $user = -join ($args[1].Split(".") | % { [char][int]$_ }); $setup = $args[2]; $bundle = $args[3]
    $dir = Join-Path (Split-Path $setup) "asuser"
    Remove-Item $dir -Recurse -Force -EA SilentlyContinue; New-Item -ItemType Directory $dir -Force | Out-Null
    $abc = "abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789"
    $pw = (-join (1..20 | % { $abc[(Get-Random -Maximum $abc.Length)] })) + "#7a"
    $sec = ConvertTo-SecureString $pw -AsPlainText -Force
    Get-LocalUser -Name $user -EA SilentlyContinue | Remove-LocalUser -EA SilentlyContinue
    Get-CimInstance Win32_UserProfile | ? { $_.LocalPath -like "*\$user*" } | Remove-CimInstance -EA SilentlyContinue
    Get-ChildItem C:\Users -Directory | ? { $_.Name.StartsWith($user) } | % { Remove-Item -LiteralPath $_.FullName -Recurse -Force -EA SilentlyContinue }
    New-LocalUser -Name $user -Password $sec -AccountNeverExpires -PasswordNeverExpires -UserMayNotChangePassword | Out-Null
    Add-LocalGroupMember -Group (Get-LocalGroup -SID "S-1-5-32-545").Name -Member $user -EA SilentlyContinue   # Users only
    # a scheduled task with a password = a BATCH logon, which only admins may do by default: grant it to this throwaway user
    # (LSA; removed again below). Start-Process -Credential from ssh dies 0xC0000142 (no window station in session 0).
    Add-Type -TypeDefinition @"
using System; using System.Runtime.InteropServices; using System.Security.Principal;
public static class IrisLsa {
  [StructLayout(LayoutKind.Sequential)] struct U { public ushort L; public ushort M; [MarshalAs(UnmanagedType.LPWStr)] public string B; }
  [StructLayout(LayoutKind.Sequential)] struct OA { public int Len; public IntPtr R; public IntPtr N; public int A; public IntPtr S; public IntPtr Q; }
  [DllImport("advapi32.dll")] static extern int LsaOpenPolicy(IntPtr s, ref OA o, int acc, out IntPtr h);
  [DllImport("advapi32.dll")] static extern int LsaAddAccountRights(IntPtr h, byte[] sid, U[] r, int n);
  [DllImport("advapi32.dll")] static extern int LsaRemoveAccountRights(IntPtr h, byte[] sid, bool all, U[] r, int n);
  [DllImport("advapi32.dll")] static extern int LsaClose(IntPtr h);
  public static int Batch(string user, bool add) {
    var sid = (SecurityIdentifier)new NTAccount(user).Translate(typeof(SecurityIdentifier));
    var b = new byte[sid.BinaryLength]; sid.GetBinaryForm(b, 0);
    var oa = new OA(); IntPtr h; int r = LsaOpenPolicy(IntPtr.Zero, ref oa, 0x00000800 | 0x00000010, out h); if (r != 0) return r;
    var u = new U[] { new U { B = "SeBatchLogonRight", L = 34, M = 36 } };
    r = add ? LsaAddAccountRights(h, b, u, 1) : LsaRemoveAccountRights(h, b, false, u, 1); LsaClose(h); return r;
  }
}
"@
    $res_batch = [IrisLsa]::Batch($user, $true)
    $acl = Get-Acl $dir; $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($user, "Modify", "ContainerInherit,ObjectInherit", "None", "Allow"))); Set-Acl $dir $acl
    Copy-Item -LiteralPath $bundle (Join-Path $dir "a.irisinvite")
    $me = $MyInvocation.MyCommand.Path
    $res = [ordered]@{ user = $user; batch_right = $res_batch }
    foreach ($step in @("whoami", "install", "uninstall")) {
      $out = Join-Path $dir "$step.txt"
      $inner = if ($step -eq "whoami") {
        "`$a = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent(); 'WHO ' + (@{ admin = `$a.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator); in_admins = [bool]((whoami /groups /fo csv) -match 'S-1-5-32-544'); localappdata = `$env:LOCALAPPDATA; profile_is_name = ((Split-Path -Leaf (Split-Path (Split-Path `$env:LOCALAPPDATA))).StartsWith(`$env:USERNAME)); nonascii = [bool](`$env:LOCALAPPDATA -match '[^\x00-\x7F]'); apostrophe = `$env:LOCALAPPDATA.Contains([string][char]39); space = `$env:LOCALAPPDATA.Contains(' ') } | ConvertTo-Json -Compress)"
      } elseif ($step -eq "install") { "& '$me' install '$setup' '$dir\a.irisinvite'" } else { "& '$me' uninstall" }
      $cmd = "$inner *> '$out'"
      $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
      $name = "iris_asuser_" + [guid]::NewGuid().ToString("N").Substring(0, 8)
      $act = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -ExecutionPolicy Bypass -EncodedCommand $enc"
      Register-ScheduledTask -TaskName $name -Action $act -User $user -Password $pw -Force | Out-Null
      Start-ScheduledTask -TaskName $name; $t0 = Get-Date
      while (((Get-Date) - $t0).TotalSeconds -lt 30 -and (Get-ScheduledTaskInfo -TaskName $name).LastTaskResult -eq 267011 -and (Get-ScheduledTask -TaskName $name).State -ne "Running") { Start-Sleep 1 }
      while (((Get-Date) - $t0).TotalSeconds -lt 600 -and (Get-ScheduledTask -TaskName $name).State -eq "Running") { Start-Sleep 2 }
      $res["task_$step"] = (Get-ScheduledTaskInfo -TaskName $name).LastTaskResult
      Unregister-ScheduledTask -TaskName $name -Confirm:$false
      $txt = (Get-Content $out -Raw -EA SilentlyContinue) + ""
      $line = ($txt -split "`n" | ? { $_ -match '^(WHO|INST|UNINST) ' } | Select -First 1)
      $res[$step] = if ($line) { $line.Substring($line.IndexOf(" ") + 1).Trim() | ConvertFrom-Json } else { $txt.Trim() }
    }
    $pw = ""
    [IrisLsa]::Batch($user, $false) | Out-Null
    Remove-LocalUser -Name $user -EA SilentlyContinue
    Get-CimInstance Win32_UserProfile | ? { $_.LocalPath -like "*\$user*" } | Remove-CimInstance -EA SilentlyContinue
    # (a deleted user's folder belongs to a SID nobody has any more: take it over first, then delete)
    Get-ChildItem C:\Users -Directory | ? { $_.Name.StartsWith($user) } | % { takeown /f $_.FullName /r /d y 2>&1 | Out-Null; icacls $_.FullName /grant "*S-1-5-32-544:(OI)(CI)F" /t /c /q 2>&1 | Out-Null; Remove-Item -LiteralPath $_.FullName -Recurse -Force -EA SilentlyContinue }
    $res["profiles_left"] = @(Get-ChildItem C:\Users -Directory | ? { $_.Name.StartsWith($user) }).Count
    Remove-Item $dir -Recurse -Force -EA SilentlyContinue
    J "ASUSER" $res
  }
  "running" {
    $setup = $args[1]; $bundle = $args[2]
    $rc0 = RunSetup $setup @("/S", "/BUNDLE=$bundle")
    $p = Start-Process "$inst\VRIris.exe" -ArgumentList "--headless" -PassThru -WindowStyle Hidden
    Start-Sleep 12
    $up = -not $p.HasExited
    $h0 = (Get-FileHash "$inst\VRIris.pck" -Algorithm MD5).Hash; $t0 = (Get-Item "$inst\VRIris.pck").LastWriteTimeUtc
    $rc1 = RunSetup $setup @("/S", "/BUNDLE=$bundle")
    $touched = ((Get-Item "$inst\VRIris.pck").LastWriteTimeUtc -ne $t0) -or ((Get-FileHash "$inst\VRIris.pck" -Algorithm MD5).Hash -ne $h0)
    $old = Test-Path "$inst\VRIris.exe.old"
    $rc2 = RunSetup "$inst\Uninstall.exe" @("/S", "_?=$inst")
    $after = [ordered]@{ exe = Test-Path "$inst\VRIris.exe"; pck = Test-Path "$inst\VRIris.pck"; invite = Test-Path "$inst\invite.txt"
      entry = Test-Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\VRIris"; desktop = Test-Path "$desk\VR Iris.lnk" }
    $still = -not $p.HasExited
    if ($still) { $p.Kill(); $p.WaitForExit(5000) | Out-Null }
    Start-Sleep 1
    $rc3 = RunSetup $setup @("/S")                                  # closed now: Setup again goes through (and keeps the invite)
    J "RUNNING" ([ordered]@{ rc_install = $rc0; game_up = $up; rc_setup_running = $rc1; pck_touched = $touched; old_exe_left = $old
      rc_uninstall_running = $rc2; after_uninstall = $after; game_survived = $still; rc_setup_closed = $rc3; old_exe_after = Test-Path "$inst\VRIris.exe.old" })
  }
  "uninstall" {
    $rc = -1
    if (Test-Path "$inst\Uninstall.exe") { $rc = RunSetup "$inst\Uninstall.exe" @("/S", "_?=$inst"); Remove-Item "$inst\Uninstall.exe" -Force -EA SilentlyContinue; Remove-Item $inst -Force -EA SilentlyContinue }
    J "UNINST" ([ordered]@{ rc = $rc; folder_left = Test-Path $inst; files_left = @(Get-ChildItem $inst -Recurse -EA SilentlyContinue | % Name)
      desktop_left = Test-Path "$desk\VR Iris.lnk"; start_menu_left = Test-Path $sm
      reg_left = Test-Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\VRIris"; reg2_left = Test-Path "HKCU:\Software\VR Iris"
      code_file_left = Test-Path (Join-Path $desk "VR Iris - send this code to Zeke.txt"); programdata_left = [bool](Get-ChildItem (Join-Path $env:ProgramData "VR Iris") -Recurse -File -EA SilentlyContinue) })
  }
  "wg" {
    $setup = $args[1]; $bundle = $args[2]; $tun = $args[3]
    $rc = RunSetup $setup @("/S", "/BUNDLE=$bundle")
    $svc = Get-Service -Name "WireGuardTunnel`$$tun" -EA SilentlyContinue
    $conf = Join-Path $env:ProgramData "VR Iris\wg\$tun.conf"
    $acl = (Get-Acl $conf -EA SilentlyContinue).Access | % { "$($_.IdentityReference)" } | Sort -Unique
    $wgExe = "C:\Program Files\WireGuard\wireguard.exe"
    $sig = if (Test-Path $wgExe) { Get-AuthenticodeSignature $wgExe } else { $null }
    $route = @(Get-NetRoute -EA SilentlyContinue | ? { $_.InterfaceAlias -eq $tun } | % DestinationPrefix)
    J "WG" ([ordered]@{ rc = $rc; wireguard = Test-Path $wgExe; signer = $(if ($sig) { $sig.SignerCertificate.Subject } else { "" }); sig = $(if ($sig) { "$($sig.Status)" } else { "" })
      service = $(if ($svc) { "$($svc.Status)" } else { "none" }); conf_readers = $acl; routes = $route
      reg_tunnel = (Get-ItemProperty "HKCU:\Software\VR Iris" -EA SilentlyContinue).WGTunnel
      result = (Get-Content (Join-Path $inst "tools\wg_last.txt") -Raw -EA SilentlyContinue) + "" })
  }
  "addr" {
    $ps1 = $args[1]
    foreach ($k in @($args | Select -Skip 2)) { "ADDR $k " + (& powershell -NoProfile -ExecutionPolicy Bypass -File $ps1 -AddrOf $k | Select -First 1) }
  }
  "wgkey" {
    $setup = $args[1]; $bundle = $args[2]; $tun = $args[3]
    $rc = RunSetup $setup @("/S", "/BUNDLE=$bundle")
    $conf = Join-Path $env:ProgramData "VR Iris\wg\$tun.conf"
    $ct = [IO.File]::ReadAllText($conf)
    $m = [regex]::Match($ct, '(?m)^\s*PrivateKey\s*=\s*(\S+)'); $priv = if ($m.Success) { $m.Groups[1].Value } else { "" }
    $wgCli = "C:\Program Files\WireGuard\wg.exe"
    $pubOfConf = if ($priv) { ("" + ($priv | & $wgCli pubkey)).Trim() } else { "" }
    $codeFile = Join-Path $desk "VR Iris - send this code to Zeke.txt"
    $codeTxt = (Get-Content -LiteralPath $codeFile -Raw -EA SilentlyContinue) + ""
    $mine = ((Get-Content "$inst\tools\my_public_key.txt" -Raw -EA SilentlyContinue) + "").Trim()
    $tunTxt = (Get-Content "$inst\tunnel.txt" -Raw -EA SilentlyContinue) + ""
    $addrWant = (& powershell -NoProfile -ExecutionPolicy Bypass -File "$inst\tools\wg_setup.ps1" -AddrOf $pubOfConf | Select -First 1)
    $sp = ""; $ep = ""
    foreach ($l in Get-Content -LiteralPath $bundle) { if ($l -match '^server_pub=(.+)$') { $sp = $matches[1].Trim() }; if ($l -match '^endpoint=(.+)$') { $ep = $matches[1].Trim() } }
    # the private key must be NOWHERE but the locked conf: not the desktop file, tunnel.txt, the install folder, the bundle
    $leaks = @()
    if ($priv) {
      if ($codeTxt.Contains($priv)) { $leaks += "desktop code file" }
      if ($tunTxt.Contains($priv)) { $leaks += "tunnel.txt" }
      foreach ($f in Get-ChildItem $inst -Recurse -File -Include *.txt, *.cfg, *.ps1 -EA SilentlyContinue) { if (([IO.File]::ReadAllText($f.FullName)).Contains($priv)) { $leaks += $f.Name } }
      if (([IO.File]::ReadAllText($bundle)).Contains($priv)) { $leaks += "bundle" }
    }
    $acl = (Get-Acl $conf -EA SilentlyContinue).Access | % { "$($_.IdentityReference)" } | Sort -Unique
    $svc = Get-Service -Name "WireGuardTunnel`$$tun" -EA SilentlyContinue
    J "WGKEY" ([ordered]@{ rc = $rc; service = $(if ($svc) { "$($svc.Status)" } else { "none" })
      has_private = [bool]$priv; pub_matches_desktop = ($pubOfConf -ne "" -and $codeTxt.Contains($pubOfConf)); pub_matches_tools = ($mine -eq $pubOfConf)
      pub_in_tunnel_txt = $tunTxt.Contains("pubkey=$pubOfConf"); pub_head = $(if ($pubOfConf) { $pubOfConf.Substring(0, 6) } else { "" })
      address_ok = ($ct -match ("(?m)^\s*Address\s*=\s*" + [regex]::Escape($addrWant) + "\s*$")); address = $addrWant
      peer_ok = ($ct -match ("(?m)^\s*PublicKey\s*=\s*" + [regex]::Escape($sp) + "\s*$")); endpoint_ok = ($ct -match ("(?m)^\s*Endpoint\s*=\s*" + [regex]::Escape($ep) + "\s*$"))
      allowed = ([regex]::Match($ct, '(?m)^\s*AllowedIPs\s*=\s*(.+)$').Groups[1].Value.Trim()); keepalive = ($ct -match '(?m)^\s*PersistentKeepalive\s*=\s*25')
      leaks = $leaks; conf_readers = $acl; result = ((Get-Content (Join-Path $inst "tools\wg_last.txt") -Raw -EA SilentlyContinue) + "").Trim() })
    $priv = ""
  }
  "waitkey" {
    # (desktop session, run_interactive.ps1) the shortcut's game, the wizard off (IRIS_SETUP=0: the join would wait for it)
    $secs = [int]$args[1]; $ad = $args[2]
    $l = Lnk "$desk\VR Iris.lnk"
    Remove-Item $ad -Recurse -Force -EA SilentlyContinue; New-Item -ItemType Directory $ad -Force | Out-Null
    $psi = New-Object System.Diagnostics.ProcessStartInfo $l.target
    $psi.Arguments = "--rendering-driver opengl3"; $psi.WorkingDirectory = $l.dir; $psi.UseShellExecute = $false
    $psi.EnvironmentVariables["APPDATA"] = $ad; $psi.EnvironmentVariables["IRIS_MODE"] = "desktop"; $psi.EnvironmentVariables["IRIS_SETUP"] = "0"
    $glog = Join-Path $ad "Godot\app_userdata\VR Iris\logs\godot.log"
    $crashes = @(); $log = ""
    for ($attempt = 1; $attempt -le 2; $attempt++) {
      $p = [System.Diagnostics.Process]::Start($psi); $t0 = Get-Date; $log = ""
      while (((Get-Date) - $t0).TotalSeconds -lt $secs) {
        Start-Sleep 2; $log = (Get-Content $glog -Raw -EA SilentlyContinue) + ""
        if ($log -match "\[net\] waiting for Zeke to approve your key" -or $log -match "\[net\] online" -or $p.HasExited) { Start-Sleep 3; break }
      }
      # (the win101-only dinput8 start crash, ~3 in 10: retry once - inst_check launch has the story)
      if ($p.HasExited -and ((Get-Date) - $t0).TotalSeconds -lt 20 -and $log -eq "") { $crashes += "exit 0x{0:x} at start" -f $p.ExitCode; continue }
      break
    }
    $secsTaken = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
    if (-not $p.HasExited) { $p.Kill(); $p.WaitForExit(5000) | Out-Null }
    Start-Sleep 1; $log = (Get-Content $glog -Raw -EA SilentlyContinue) + ""
    J "WAITKEY" ([ordered]@{ secs = $secsTaken; start_crashes = $crashes; waiting = ($log -match "\[net\] waiting for Zeke to approve your key"); online = ($log -match "\[net\] online")
      through_tunnel = ($log -match "\[net\] connecting to .* through the private network") })
    "=== LOG"
    ($log -split "`n") | ? { $_ -match "\[net\]|\[gpu\]|SCRIPT ERROR" } | Select -First 20
  }
  "uacwg" {
    # (wgfix-1103, desktop session, NOT elevated - run_interactive.ps1 without "!") the WireGuard step the way a friend's PC
    # runs it: a UAC-split admin whose Setup has a FILTERED token must take the runas branch (one UAC prompt). The test shell
    # sets ConsentPromptBehaviorAdmin=0 around this, so the prompt elevates without a click. Zeke's laptop 11-03: "FAIL the
    # administrator step didn't run", no prompt ever - every earlier run here was elevated (ssh / RunLevel Highest).
    $setup = $args[1]; $bundle = $args[2]; $tun = $args[3]
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $elev = ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $inAdmins = [bool]((whoami /groups /fo csv) -match "S-1-5-32-544")   # (a filtered token lists it deny-only; .Groups hides that)
    $t0 = Get-Date
    $rc = RunSetup $setup @("/S", "/BUNDLE=$bundle")
    $svc = Get-Service -Name "WireGuardTunnel`$$tun" -EA SilentlyContinue
    J "UACWG" ([ordered]@{ rc = $rc; secs = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1); elevated_before = $elev; admin_group = $inAdmins
      service = $(if ($svc) { "$($svc.Status)" } else { "none" }); wireguard = Test-Path "C:\Program Files\WireGuard\wireguard.exe"
      conf = Test-Path (Join-Path $env:ProgramData "VR Iris\wg\$tun.conf"); code_file = Test-Path (Join-Path $desk "VR Iris - send this code to Zeke.txt")
      result = ((Get-Content (Join-Path $inst "tools\wg_last.txt") -Raw -EA SilentlyContinue) + "").Trim() })
  }
  "wgclean" {
    $msi = $args[1]; $tun = $args[2]; $ps1 = if ($args[3]) { $args[3] } else { Join-Path $inst "tools\wg_setup.ps1" }   # (wgfix-1103: also with no game installed)
    $r = & powershell -NoProfile -ExecutionPolicy Bypass -File $ps1 -Remove -Tunnel $tun
    $p = Start-Process msiexec.exe -ArgumentList @("/x", "`"$msi`"", "/qn", "/norestart") -Wait -PassThru -WindowStyle Hidden
    J "WGCLEAN" ([ordered]@{ remove = "$r"; msi_x = $p.ExitCode; service_left = [bool](Get-Service -Name "WireGuardTunnel`$$tun" -EA SilentlyContinue); wireguard_left = Test-Path "C:\Program Files\WireGuard\wireguard.exe" })
  }
}
