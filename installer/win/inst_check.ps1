# inst_check.ps1 MODE ... - the installer test's Windows side (friends-1103, installer/test_win101.sh). Runs over ssh (session 0).
#   refuse SETUP BUNDLE_BAD          silent installs that must be REFUSED (exit 2): bad keys, a bad server, a bad bundle, no server
#   install SETUP BUNDLE             silent install from the bundle (default folder) -> "INST {json}" (files, invite, shortcuts, reg)
#   launch SECS APPDATA_DIR SHOTDIR AUTO   start the game the way the desktop shortcut does (its target + folder, NO args) with
#                                    a fresh user dir -> "LAUNCH {json}" + the log's [setup]/[net] lines
#   uninstall                        silent uninstall -> "UNINST {json}"
#   wg SETUP BUNDLE                  silent install WITH the WireGuard stage -> "WG {json}"; wgclean MSI = remove tunnel + WireGuard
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
  "uninstall" {
    $rc = -1
    if (Test-Path "$inst\Uninstall.exe") { $rc = RunSetup "$inst\Uninstall.exe" @("/S", "_?=$inst"); Remove-Item "$inst\Uninstall.exe" -Force -EA SilentlyContinue; Remove-Item $inst -Force -EA SilentlyContinue }
    J "UNINST" ([ordered]@{ rc = $rc; folder_left = Test-Path $inst; files_left = @(Get-ChildItem $inst -Recurse -EA SilentlyContinue | % Name)
      desktop_left = Test-Path "$desk\VR Iris.lnk"; start_menu_left = Test-Path $sm
      reg_left = Test-Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\VRIris"; reg2_left = Test-Path "HKCU:\Software\VR Iris" })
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
  "wgclean" {
    $msi = $args[1]; $tun = $args[2]
    $r = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $inst "tools\wg_setup.ps1") -Remove -Tunnel $tun
    $p = Start-Process msiexec.exe -ArgumentList @("/x", "`"$msi`"", "/qn", "/norestart") -Wait -PassThru -WindowStyle Hidden
    J "WGCLEAN" ([ordered]@{ remove = "$r"; msi_x = $p.ExitCode; service_left = [bool](Get-Service -Name "WireGuardTunnel`$$tun" -EA SilentlyContinue); wireguard_left = Test-Path "C:\Program Files\WireGuard\wireguard.exe" })
  }
}
