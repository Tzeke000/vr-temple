# run_interactive.ps1 OUTFILE TIMEOUT_S SCRIPT.ps1 [args...] - run a PowerShell script in the VM's DESKTOP session (win101
# only: an "interactive" one-off scheduled task as the logged-on user), wait for it, print what it wrote (friends-1103).
# Why: over ssh we're in session 0, where win101 can't open a window (no OpenGL 3.3; ANGLE can't make a window there), and a
# GUI installer has no desktop to draw on. Never used on the tower (Zeke's screens).
$out = $args[0]; $limit = [int]$args[1]; $script = $args[2]; $rest = @($args | Select -Skip 3)
# (friends2-1103) SCRIPT given as "!path" = run it ELEVATED (RunLevel Highest): the installer's WireGuard step then runs
# without a UAC prompt (a prompt sits on the secure desktop, where nothing can click it)
$high = $script.StartsWith("!"); if ($high) { $script = $script.Substring(1) }
$name = "iris_inst_" + [guid]::NewGuid().ToString("N").Substring(0, 8)
$q = ($rest | % { "'" + ($_ -replace "'", "''") + "'" }) -join " "
$cmd = "& '$script' $q *> '$out'"
$a = New-ScheduledTaskAction -Execute "powershell.exe" -Argument ("-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command `"$cmd`"")
$p = if ($high) { New-ScheduledTaskPrincipal -UserId (whoami) -LogonType Interactive -RunLevel Highest } else { New-ScheduledTaskPrincipal -UserId (whoami) -LogonType Interactive }
Remove-Item $out -Force -EA SilentlyContinue
Register-ScheduledTask -TaskName $name -Action $a -Principal $p -Force | Out-Null
Start-ScheduledTask -TaskName $name
$t0 = Get-Date
Start-Sleep 2
while (((Get-Date) - $t0).TotalSeconds -lt $limit) {
  if ((Get-ScheduledTask -TaskName $name).State -ne "Running") { break }
  Start-Sleep 2
}
$st = (Get-ScheduledTask -TaskName $name).State
if ($st -eq "Running") { Stop-ScheduledTask -TaskName $name; "RUN_INTERACTIVE timeout after $limit s" }
$info = Get-ScheduledTaskInfo -TaskName $name
Unregister-ScheduledTask -TaskName $name -Confirm:$false
Get-Content $out -EA SilentlyContinue
"RUN_INTERACTIVE result $($info.LastTaskResult)"
