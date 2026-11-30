## THE GAME'S NAME — one place (lumen-rename-1107, Zeke 11-05: "rename the game to LUMEN absolutely everywhere").
## Every user-facing name, file name and folder name the game, the installer, the deploy scripts and the self-updater use
## comes from here. The harness mirrors these values in harness/brand.env (shell/Python/NSIS/PowerShell read that file);
## harness/tools/brand_check.sh fails if the two ever disagree, or if project.godot / export_presets.cfg drift from them.
## Renaming again = edit THIS file + harness/brand.env + project.godot config/name + export_presets.cfg (the check names
## any line you missed). Use as: const Brand := preload("res://scripts/brand.gd")  (no class_name: keeps the class cache out of it)
extends RefCounted

const NAME := "LUMEN"                          ## what players see: window title, menus, loading screen, version label
const USERDATA_DIR := "LUMEN"                  ## user:// = …/godot/app_userdata/<this> (= project.godot application/config/name)
const CLIENT_EXE := "LUMEN.exe"                ## the Windows client (export preset "Windows")
const CLIENT_PCK := "LUMEN.pck"
const CLIENT_PROCESS := "LUMEN"                ## Windows image name without .exe (Get-Process / tasklist)
const SERVER_BIN := "LUMENServer.x86_64"       ## the dedicated server + Iris's bot (export preset "LinuxServer")
const SERVER_PCK := "LUMENServer.pck"
const SETUP_EXE := "LUMEN-Setup.exe"           ## the friend installer (NSIS)
const INSTALL_DIR := "LUMEN"                   ## %LOCALAPPDATA%\Programs\<this> (per-user install)
const SHORTCUT := "LUMEN.lnk"                  ## the desktop / Start-menu shortcut
const ANDROID_APK := "LUMEN.apk"
const ANDROID_PACKAGE := "com.iris.lumen"
const LAUNCHER_NAME := "#191 Client"          ## (hub_update-1128, Zeke 11-28) the launcher app: shortcut, window title, tray
const LAUNCHER_EXE := "191Client.exe"          ## its exe + pck in the install root (export preset "Client"; release files like any other)
const LAUNCHER_PCK := "191Client.pck"
const CODE_FILE := "LUMEN - send this code to Zeke.txt"   ## the desktop file with the player's PUBLIC WireGuard key
## The names before 11-07 — ONLY for migration (the updater's settings move, cleaning an old install). Never shown.
const LEGACY_NAME := "VR Iris"
const LEGACY_USERDATA_DIR := "VR Iris"
const LEGACY_CLIENT_EXE := "VRIris.exe"
const LEGACY_SERVER_BIN := "VRIrisServer.x86_64"
const LEGACY_INSTALL_DIR := "VR Iris"
