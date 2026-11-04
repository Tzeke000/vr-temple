# wg_setup.ps1 - VR Iris setup's ONE administrator step (friends-1103): WireGuard for Windows (the official MSI, silent) +
# the friend's tunnel from their invite bundle, as a WireGuard tunnel SERVICE (up at boot, no tray clicking).
#   wg_setup.ps1 -Msi <wireguard-amd64.msi> -Bundle <x.irisinvite> -Tunnel iris -Result <file>     install / update
#   wg_setup.ps1 -Remove -Tunnel iris [-Result <file>]                                             the uninstaller
#   wg_setup.ps1 -AddrOf <public key>                                   the tunnel address rule only (tests; no admin)
# Writes "OK ..." or "FAIL <why>" as the first line of -Result (the installer shows it). The tunnel config (it holds the
# friend's WireGuard PRIVATE key) goes to %ProgramData%\VR Iris\wg\<tunnel>.conf, readable by SYSTEM + Administrators only;
# it is never written anywhere else and never printed.
# Two kinds of bundle (installer/README.md):
#   [wireguard] server_pub + endpoint  (format 2, friends2-1103 - the normal one): the friend's keypair is MADE HERE, on their
#        PC (wg.exe genkey). Only the PUBLIC key leaves: it is the 2nd line of -Result ("PUB <key>") for the installer's
#        "Send this code to Zeke" page. A tunnel that already has a key keeps it (re-running Setup must not undo an approval).
#   [wireguard] conf  (format 1): a whole client config made elsewhere (its private key travelled in the bundle).
param([string]$Msi = "", [string]$Bundle = "", [string]$Tunnel = "iris", [string]$Result = "", [switch]$Remove, [string]$AddrOf = "")
# The friend's tunnel address from their PUBLIC key - the SAME rule as the server's wg_add_pubkey.sh and installer/wg_addr.py:
# h = SHA-256 of the base64 key string (ASCII); 10.66.(1 + h[0] % 250).(2 + h[1] % 250)/32
function Get-IrisWgAddress([string]$pub) {
  $sha = [Security.Cryptography.SHA256]::Create()
  $h = $sha.ComputeHash([Text.Encoding]::ASCII.GetBytes($pub.Trim()))
  return "10.66.{0}.{1}/32" -f (1 + $h[0] % 250), (2 + $h[1] % 250)
}
function Test-WgKey([string]$k) {
  if ($k -notmatch '^[A-Za-z0-9+/]{42}[AEIMQUYcgkosw048]=$') { return $false }
  try { return ([Convert]::FromBase64String($k)).Length -eq 32 } catch { return $false }
}
if ($AddrOf -ne "") { if (Test-WgKey $AddrOf) { Write-Output (Get-IrisWgAddress $AddrOf); exit 0 } else { Write-Output "FAIL not a key"; exit 1 } }
$Pub = ""
$MADE_HERE = "# VR Iris setup: this key was made on this PC (only its public half was shown, to send to Zeke)"
$ErrorActionPreference = "Stop"
function Done([string]$line) {
  if ($Result -ne "") { $out = @($line); if ($Pub -ne "") { $out += "PUB $Pub" }; Set-Content -LiteralPath $Result -Value $out -Encoding ASCII }
  Write-Output $line
  if ($line.StartsWith("OK")) { exit 0 } else { exit 1 }
}
try {
  if ($Tunnel -notmatch '^[A-Za-z0-9_=+.-]{1,32}$') { Done "FAIL bad tunnel name" }
  # (the installer is a 32-bit program: a PowerShell it starts may be the 32-bit one, where ProgramFiles = "Program Files (x86)"
  #  - WireGuard is 64-bit: ProgramW6432 is the real one. 11-03 win101 I6: installed fine, then "didn't install".)
  $pf = if ($env:ProgramW6432) { $env:ProgramW6432 } else { $env:ProgramFiles }
  $wgExe = Join-Path $pf "WireGuard\wireguard.exe"
  $dir = Join-Path $env:ProgramData "VR Iris\wg"
  $conf = Join-Path $dir "$Tunnel.conf"
  $svc = "WireGuardTunnel`$$Tunnel"
  $admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
  if (-not $admin) { Done "FAIL not running as administrator" }

  if ($Remove) {
    if (Get-Service -Name $svc -ErrorAction SilentlyContinue) {
      if (Test-Path $wgExe) { & $wgExe /uninstalltunnelservice $Tunnel | Out-Null; Start-Sleep -Seconds 2 }
    }
    Remove-Item -LiteralPath $conf -Force -ErrorAction SilentlyContinue
    # (bugpass-1104) the last tunnel gone: its folder (+ the WireGuard install log kept there) goes too, and "VR Iris" in
    # ProgramData if that leaves it empty - win101 I5 found wg\wireguard_msi.log left after uninstall + tunnel removal
    if (-not (Get-ChildItem -LiteralPath $dir -Filter *.conf -ErrorAction SilentlyContinue)) {
      Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
      $top = Split-Path $dir
      if (-not (Get-ChildItem -LiteralPath $top -Force -ErrorAction SilentlyContinue)) { Remove-Item -LiteralPath $top -Force -ErrorAction SilentlyContinue }
    }
    Done "OK tunnel $Tunnel removed"
  }

  # 1) what the bundle says: [wireguard] server_pub + endpoint (keys made here) or conf (a whole config, format 1)
  if (-not (Test-Path -LiteralPath $Bundle)) { Done "FAIL no invite bundle" }
  $wgv = @{}
  $inWg = $false
  foreach ($l in Get-Content -LiteralPath $Bundle) {
    $t = $l.Trim()
    if ($t -match '^\[(.+)\]$') { $inWg = ($matches[1] -eq "wireguard"); continue }
    if ($inWg -and $t -match '^([a-z_]+)\s*=\s*(.+)$') { $wgv[$matches[1]] = $matches[2].Trim() }
  }
  $text = ""
  $makeKey = $false
  if ($wgv["server_pub"]) {
    $makeKey = $true
    if (-not (Test-WgKey $wgv["server_pub"])) { Done "FAIL the server key in the invite is damaged - ask Zeke for a new invite file" }
    $ep = "" + $wgv["endpoint"]
    if ($ep -notmatch '^[A-Za-z0-9][A-Za-z0-9.-]{0,252}(:[0-9]{1,5})?$') { Done "FAIL the invite has no valid private-network endpoint (host:port)" }
    if ($ep -notmatch ':') { $ep = "${ep}:51820" }
  } elseif ($wgv["conf"]) {
    try { $text = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($wgv["conf"])) } catch { Done "FAIL the tunnel in the invite is damaged (not base64)" }
    if ($text -notmatch '(?m)^\s*\[Interface\]' -or $text -notmatch '(?m)^\s*\[Peer\]' -or $text -notmatch '(?m)^\s*PrivateKey\s*=' -or $text -notmatch '(?m)^\s*Endpoint\s*=') {
      Done "FAIL the tunnel in the invite isn't a WireGuard config ([Interface] PrivateKey, [Peer] Endpoint)"
    }
    # (a full-tunnel AllowedIPs would send ALL the friend's traffic to us - refuse it: the tunnel is for the game server only)
    if ($text -match '(?m)^\s*AllowedIPs\s*=.*(0\.0\.0\.0/0|::/0)') { Done "FAIL the tunnel would route all internet traffic (AllowedIPs 0.0.0.0/0) - ask Iris for a fixed invite" }
  } else { Done "FAIL the invite has no private network ([wireguard] server_pub/endpoint or conf)" }

  # 2) WireGuard itself (skip if present; the MSI also updates an older one)
  if (-not (Test-Path $wgExe)) {
    if (-not (Test-Path -LiteralPath $Msi)) { Done "FAIL WireGuard installer missing" }
    $sig = Get-AuthenticodeSignature -LiteralPath $Msi
    if ($sig.Status -ne "Valid" -or $sig.SignerCertificate.Subject -notmatch "WireGuard LLC") { Done "FAIL the WireGuard installer's signature isn't WireGuard LLC's ($($sig.Status))" }
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $mlog = Join-Path $dir "wireguard_msi.log"
    # (11-03 win101: once msiexec said OK and no wireguard.exe appeared in 15 s - a verbose log + 2 tries + 60 s now)
    for ($try = 1; $try -le 2 -and -not (Test-Path $wgExe); $try++) {
      $p = Start-Process msiexec.exe -ArgumentList @("/i", "`"$Msi`"", "/qn", "/norestart", "DO_NOT_LAUNCH=1", "/l*v", "`"$mlog`"") -Wait -PassThru -WindowStyle Hidden
      if ($p.ExitCode -ne 0 -and $p.ExitCode -ne 3010 -and $p.ExitCode -ne 1618) { Done "FAIL WireGuard install (msiexec $($p.ExitCode); log $mlog)" }
      for ($i = 0; $i -lt 120 -and -not (Test-Path $wgExe); $i++) { Start-Sleep -Milliseconds 500 }
    }
    if (-not (Test-Path $wgExe)) {
      $why = (Get-Content $mlog -EA SilentlyContinue | Select-String -Pattern "Return value 3|Error \d+|1618|Product: WireGuard" | Select -Last 2 | % { $_.Line.Trim() }) -join " / "
      Done "FAIL WireGuard didn't install (msiexec $($p.ExitCode): $why)"
    }
  }

  # 3) the config, locked down (SYSTEM + Administrators), then the tunnel service (replacing an older one of that name)
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  & icacls.exe $dir /inheritance:r /grant:r "*S-1-5-18:(OI)(CI)F" "*S-1-5-32-544:(OI)(CI)F" | Out-Null
  if ($makeKey) {
    # the friend's keypair, made HERE: an earlier key for this tunnel is kept (Zeke may already have approved it)
    $wgCli = Join-Path $pf "WireGuard\wg.exe"
    if (-not (Test-Path $wgCli)) { Done "FAIL wg.exe is missing from the WireGuard install" }
    $priv = ""
    if (Test-Path -LiteralPath $conf) {
      $old = [IO.File]::ReadAllText($conf)
      $m = [regex]::Match($old, '(?m)^\s*PrivateKey\s*=\s*(\S+)')
      # (only a key MADE HERE is kept - not one that travelled in an old format-1 bundle)
      if ($old.Contains($MADE_HERE) -and $m.Success -and (Test-WgKey $m.Groups[1].Value)) { $priv = $m.Groups[1].Value; $kept = $true }
    }
    if ($priv -eq "") { $priv = ("" + (& $wgCli genkey)).Trim(); $kept = $false }
    if (-not (Test-WgKey $priv)) { Done "FAIL couldn't make a private-network key (wg genkey)" }
    $Pub = ("" + ($priv | & $wgCli pubkey)).Trim()
    if (-not (Test-WgKey $Pub)) { $Pub = ""; Done "FAIL couldn't make a private-network key (wg pubkey)" }
    $addr = Get-IrisWgAddress $Pub
    # AllowedIPs = the game server's tunnel address only: nothing else of the friend's traffic goes through us
    $text = "$MADE_HERE`r`n[Interface]`r`nPrivateKey = $priv`r`nAddress = $addr`r`n`r`n[Peer]`r`nPublicKey = $($wgv['server_pub'])`r`nEndpoint = $ep`r`nAllowedIPs = 10.66.0.1/32`r`nPersistentKeepalive = 25`r`n"
    $priv = ""
  }
  [IO.File]::WriteAllText($conf, $text, (New-Object Text.UTF8Encoding($false)))
  & icacls.exe $conf /inheritance:r /grant:r "*S-1-5-18:F" "*S-1-5-32-544:F" | Out-Null
  if (Get-Service -Name $svc -ErrorAction SilentlyContinue) {
    & $wgExe /uninstalltunnelservice $Tunnel | Out-Null
    for ($i = 0; $i -lt 20 -and (Get-Service -Name $svc -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 500 }
  }
  # (right after a fresh MSI install the first /installtunnelservice can come back with nothing created: up to 3 tries,
  #  each given 15 s to show a running service; wireguard.exe is a GUI program, so wait for it explicitly)
  $st = ""; $how = ""
  for ($try = 1; $try -le 3 -and $st -ne "Running"; $try++) {
    $p = Start-Process -FilePath $wgExe -ArgumentList @("/installtunnelservice", "`"$conf`"") -Wait -PassThru -WindowStyle Hidden
    $how = "try $try exit $($p.ExitCode)"
    for ($i = 0; $i -lt 30; $i++) {
      $s = Get-Service -Name $svc -ErrorAction SilentlyContinue
      if ($s) { $st = "$($s.Status)"; if ($st -eq "Running") { break } }
      Start-Sleep -Milliseconds 500
    }
    if ($st -ne "Running" -and (Get-Service -Name $svc -ErrorAction SilentlyContinue)) { & $wgExe /uninstalltunnelservice $Tunnel | Out-Null; Start-Sleep 2 }
  }
  if ($st -ne "Running") { Done "FAIL the tunnel service didn't start ($(if ($st) { $st } else { 'not created' }); $how)" }
  $how = if ($makeKey) { if ($kept) { ", your key kept" } else { ", new key made on this PC" } } else { "" }
  Done "OK WireGuard $((Get-Item $wgExe).VersionInfo.ProductVersion), tunnel $Tunnel running$how"
} catch {
  Done ("FAIL " + $_.Exception.Message)
}
