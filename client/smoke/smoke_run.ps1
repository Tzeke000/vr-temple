# smoke_run.ps1 TAG BINDIR JOIN CODE TIMEOUT_S DUMP(0|1) [extra godot args...]
# ONE client smoke run (client-watchdog-1102), on the Windows box, in the ssh session (session 0): no window on anyone's
# screen, no focus taken. The exported client runs like a player's (desktop mode) with its OWN user data
# (APPDATA=<BINDIR's parent>\<TAG>: the settings fixture, nothing of the real player's) and joins the test server.
# Prints "SMOKE {json}" — the verdict + timings — then the log's tail. Never touches the real install.
$tag = $args[0]; $bin = $args[1]; $join = $args[2]; $code = $args[3]; $limit = [int]$args[4]; $dump = $args[5]
$extra = @($args | Select -Skip 6)
# (friends2-1103) "--smoke-hold=N": stay N s after online (perf samples for the release README); "--perfstats" is a game
# (user) argument, so it goes after "--" with the join + code
$hold = 0; $uextra = @()
foreach ($a in @($extra)) { if ($a -match '^--smoke-hold=(\d+)$') { $hold = [int]$matches[1] } elseif ($a -eq "--perfstats") { $uextra += "--perfstats=1" } }
$extra = @($extra | ? { $_ -notmatch '^--smoke-hold=' -and $_ -ne "--perfstats" })
# (bugpass-1104) the smoke folder = BINDIR's parent (D:\iris_smoke on the tower, F:\iris_smoke on win101, which has no D:)
$base = Split-Path $bin
$root = "$base\$tag"; $ud = "$root\Godot\app_userdata\VR Iris"
Remove-Item $root -Recurse -Force -EA SilentlyContinue
New-Item -ItemType Directory $ud -Force | Out-Null
Copy-Item "$base\smoke_settings.cfg" "$ud\settings.cfg"
$psi = New-Object System.Diagnostics.ProcessStartInfo "$bin\VRIris.exe"
$psi.Arguments = (@($extra) + @("--", "--join=$join", "--code=$code") + $uextra) -join " "
$psi.WorkingDirectory = $bin; $psi.UseShellExecute = $false
$psi.EnvironmentVariables["APPDATA"] = $root
$psi.EnvironmentVariables["IRIS_MODE"] = "desktop"
$psi.EnvironmentVariables["IRIS_WATCHDOG_S"] = "20"
$psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
$p = [System.Diagnostics.Process]::Start($psi)
$sb = New-Object System.Text.StringBuilder
$evt = Register-ObjectEvent $p OutputDataReceived -Action { [void]$Event.MessageData.AppendLine($EventArgs.Data) } -MessageData $sb
$p.BeginOutputReadLine(); $p.BeginErrorReadLine()
$t0 = Get-Date; $i = 0; $prev = 0.0; $idle = 0; $first = -1; $online = -1; $stall = $false; $stallAt = -1; $verdict = ""
while ($true) {
  Start-Sleep -Milliseconds 1000
  $el = ((Get-Date) - $t0).TotalSeconds; $log = $sb.ToString()
  if ($first -lt 0 -and $log -match "\[boot\] first frame drawn") { $first = [math]::Round($el, 1) }
  if ($online -lt 0 -and $log -match "\[net\] online") { $online = [math]::Round($el, 1) }
  # a STALL that comes back ("main loop back") is a long frame — a cold first frame compiles ~300 pipelines for ~20 s
  if ($stallAt -lt 0 -and $log -match "\[watchdog\] STALL") { $stall = $true; $stallAt = $el }
  $back = $log -match "\[watchdog\] main loop back"
  if ($p.HasExited) { $verdict = "EXITED"; break }
  $i++
  if ($i % 5 -eq 0) {
    $p.Refresh(); $c = $p.TotalProcessorTime.TotalSeconds
    if ($c - $prev -lt 0.3) { $idle++ } else { $idle = 0 }; $prev = $c
  }
  # HUNG = ~20 s at CPU ~0 (a deadlock; a compiling frame is busy), or the watchdog's stall not back within 60 s
  if ($idle -ge 4 -or ($stallAt -ge 0 -and -not $back -and $el -ge $stallAt + 60)) { $verdict = "HUNG"; break }
  if ($first -ge 0 -and $online -ge 0 -and $el -ge $online + 5 + $hold -and ($log -match "\[load\] cover off" -or $el -ge $online + 30)) { $verdict = "OK"; break }
  if ($el -ge $limit) { $verdict = "TIMEOUT"; break }
}
$dumpPath = ""
if ($verdict -eq "HUNG" -and $dump -eq "1" -and -not $p.HasExited) {
  Start-Sleep 3                                                          # (the watchdog report lands at 20 s of silence)
  $dumpPath = "$root\hang.dmp"; & "$env:USERPROFILE\iris_smoke_dump.ps1" $p.Id $dumpPath | Out-Null
}
# (client-load-1102) the loading screen must be the first thing drawn, BEFORE the world builds ("[launch]" = the player rig,
# the end of the build): "[load] loading screen up after N s (before the world build)" ahead of it in the log
$log = $sb.ToString()
$iScreen = $log.IndexOf("[load] loading screen up"); $iWorld = $log.IndexOf("[launch]")
$screen = -1; if ($log -match "\[load\] loading screen up after ([\d.]+) s \(before the world build\)") { $screen = [double]$matches[1] }
$screenFirst = ($iScreen -ge 0) -and ($iWorld -gt $iScreen) -and ($screen -ge 0)
$coverOff = -1; if ($log -match "\[load\] cover off .* ([\d.]+) s since start") { $coverOff = [double]$matches[1] }
$alive = -not $p.HasExited
if ($alive) { $p.Kill(); $p.WaitForExit(5000) | Out-Null }
Unregister-Event -SourceIdentifier $evt.Name
$reports = @(Get-ChildItem "$ud\hang_reports" -Filter "hang_*.txt" -EA SilentlyContinue | % FullName)
$res = [ordered]@{ tag = $tag; verdict = $verdict; first_frame_s = $first; online_s = $online; watchdog_stall = $stall; stall_recovered = [bool]$back
  hang_reports = $reports; dump = $dumpPath; screen_s = $screen; screen_before_world = $screenFirst; cover_off_s = $coverOff; secs = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
  exit_code = $(if ($alive) { $null } else { $p.ExitCode }); args = $psi.Arguments -replace "--code=\S+", "--code=…" }
"SMOKE " + ($res | ConvertTo-Json -Compress)
foreach ($r in $reports) { "=== HANG REPORT $r"; Get-Content $r -Encoding UTF8 | Select -First 60 }
[Console]::OutputEncoding = [Text.Encoding]::UTF8
"=== GPU+PERF"
($sb.ToString() -split "`n") | ? { $_ -match "^\[gpu\]|^\[perf\]" } | Select -Last 40
"=== LOG TAIL"
($sb.ToString() -split "`n") | ? { $_ -notmatch "RGB8|RGBFloat|_validate_texture_format|^\s*$" } | Select -Last 30
