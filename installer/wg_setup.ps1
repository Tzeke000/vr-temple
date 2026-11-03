# wg_setup.ps1 - VR Iris setup's ONE administrator step (friends-1103): WireGuard for Windows (the official MSI, silent) +
# the friend's tunnel from their invite bundle, as a WireGuard tunnel SERVICE (up at boot, no tray clicking).
#   wg_setup.ps1 -Msi <wireguard-amd64.msi> -Bundle <x.irisinvite> -Tunnel iris -Result <file>     install / update
#   wg_setup.ps1 -Remove -Tunnel iris [-Result <file>]                                             the uninstaller
# Writes ONE line to -Result: "OK ..." or "FAIL <why>" (the installer shows it). The tunnel config (it holds the friend's
# WireGuard PRIVATE key) goes to %ProgramData%\VR Iris\wg\<tunnel>.conf, readable by SYSTEM + Administrators only; it is
# never written anywhere else and never printed.
param([string]$Msi = "", [string]$Bundle = "", [string]$Tunnel = "iris", [string]$Result = "", [switch]$Remove)
$ErrorActionPreference = "Stop"
function Done([string]$line) {
  if ($Result -ne "") { Set-Content -LiteralPath $Result -Value $line -Encoding ASCII }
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
    Done "OK tunnel $Tunnel removed"
  }

  # 1) the tunnel config out of the bundle ([wireguard] conf = base64 of a standard WireGuard .conf)
  if (-not (Test-Path -LiteralPath $Bundle)) { Done "FAIL no invite bundle" }
  $b64 = ""
  $inWg = $false
  foreach ($l in Get-Content -LiteralPath $Bundle) {
    $t = $l.Trim()
    if ($t -match '^\[(.+)\]$') { $inWg = ($matches[1] -eq "wireguard"); continue }
    if ($inWg -and $t -match '^conf\s*=\s*(.+)$') { $b64 = $matches[1].Trim() }
  }
  if ($b64 -eq "") { Done "FAIL the invite has no [wireguard] conf" }
  try { $text = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b64)) } catch { Done "FAIL the tunnel in the invite is damaged (not base64)" }
  if ($text -notmatch '(?m)^\s*\[Interface\]' -or $text -notmatch '(?m)^\s*\[Peer\]' -or $text -notmatch '(?m)^\s*PrivateKey\s*=' -or $text -notmatch '(?m)^\s*Endpoint\s*=') {
    Done "FAIL the tunnel in the invite isn't a WireGuard config ([Interface] PrivateKey, [Peer] Endpoint)"
  }
  # (a full-tunnel AllowedIPs would send ALL the friend's traffic to us - refuse it: the tunnel is for the game server only)
  if ($text -match '(?m)^\s*AllowedIPs\s*=.*(0\.0\.0\.0/0|::/0)') { Done "FAIL the tunnel would route all internet traffic (AllowedIPs 0.0.0.0/0) - ask Iris for a fixed invite" }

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
  Done "OK WireGuard $((Get-Item $wgExe).VersionInfo.ProductVersion), tunnel $Tunnel running"
} catch {
  Done ("FAIL " + $_.Exception.Message)
}
