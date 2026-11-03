; VR IRIS SETUP (friends-1103, Zeke 11-03: "friends download the game, run a setup wizard that installs it and makes a desktop
; shortcut, they input their invite key, everything else pre-set to reach our server — through a WireGuard gateway").
; NSIS 3 (makensis on Linux, headless): `vr.sh installer` builds it (installer/build_installer.sh). Per-user: no admin,
; installs to %LOCALAPPDATA%\Programs\VR Iris. The ONE step that needs admin — WireGuard + the Iris tunnel — runs only when
; the friend's invite bundle carries a tunnel (one UAC prompt, wg_setup.ps1).
; Pages: Welcome → Folder → Your invite (key, validated; an .irisinvite file next to Setup.exe fills it all in) →
;        Private network (only with a tunnel in the bundle) → Install → Finish (Start VR Iris now).
; Nothing personal in here: no address, no key. The server address comes from the bundle, or -DDEFAULT_JOIN at build time
; (a private build, never committed). README.md has the bundle format.
; Silent (tests / power users): Setup.exe /S [/KEY=…] [/BUNDLE=path] [/JOIN=host:port] [/NOWG] [/D=dir — last]
;   exit 0 ok · 2 bad key / server / bundle · 3 installed, but the WireGuard step failed · 4 the game is running
Unicode true
ManifestDPIAware true
SetCompressor /SOLID lzma
!include "MUI2.nsh"
!include "nsDialogs.nsh"
!include "LogicLib.nsh"
!include "FileFunc.nsh"
!include "x64.nsh"

!ifndef BUILD_DIR
  !error "makensis -DBUILD_DIR=<the exported Windows build (VRIris.exe, VRIris.pck, *.dll)>"
!endif
!ifndef OUT_FILE
  !define OUT_FILE "VRIris-Setup.exe"
!endif
!ifndef VERSION
  !define VERSION "0.0.0"
!endif
!ifndef DEFAULT_JOIN
  !define DEFAULT_JOIN ""
!endif
!define APP "VR Iris"
!define REG "Software\VR Iris"
!define UNREG "Software\Microsoft\Windows\CurrentVersion\Uninstall\VRIris"
!define KEY_ABC "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"   ; = net.gd _new_code() (no 0/O/1/I)

Name "${APP}"
OutFile "${OUT_FILE}"
InstallDir "$LOCALAPPDATA\Programs\${APP}"
InstallDirRegKey HKCU "${REG}" "InstallDir"
RequestExecutionLevel user
BrandingText "${APP} ${VERSION}"
VIProductVersion "${VERSION}.0"
VIAddVersionKey "ProductName" "${APP}"
VIAddVersionKey "FileDescription" "${APP} setup"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "LegalCopyright" "VR Iris"
!ifdef ICON
  !define MUI_ICON "${ICON}"
  !define MUI_UNICON "${ICON}"
!endif

Var Key            ; the invite key, normalised (ABCDEF-GHJKLM-NPQRST)
Var Join           ; host[:port]
Var Bundle         ; the .irisinvite file used ("" = none)
Var BundleName     ; who it's for
Var HasWG          ; 1 = the bundle carries a WireGuard tunnel
Var DoWG           ; 1 = set it up
Var WGTunnel
Var KeyField
Var JoinField
Var BundleLabel
Var WGCheck
Var Bad            ; why a key / server was refused ("" = fine)

!define MUI_ABORTWARNING
!define MUI_WELCOMEPAGE_TITLE "Welcome to ${APP}"
!define MUI_WELCOMEPAGE_TEXT "This installs ${APP} for you (no administrator needed) and puts a shortcut on your desktop.$\r$\n$\r$\nHave your INVITE ready — the key Iris sent you (or the .irisinvite file). It's what lets you into the temple.$\r$\n$\r$\nClick Next to continue."
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
Page custom InvitePage InvitePageLeave
Page custom WGPage WGPageLeave
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_TITLE "${APP} is installed"
!define MUI_FINISHPAGE_TEXT "There's a ${APP} shortcut on your desktop.$\r$\n$\r$\nThe first start asks for your name, avatar and height (in VR or on the desktop) and then takes you to the temple."
!define MUI_FINISHPAGE_RUN "$INSTDIR\VRIris.exe"
!define MUI_FINISHPAGE_RUN_TEXT "Start ${APP} now"
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

!include "keycheck.nsh"

; ---------------------------------------------------------------- the invite bundle (.irisinvite, README.md)
; $R0 = path → fills $Key/$Join/$BundleName/$HasWG/$WGTunnel; $Bad = why it's not one
Function LoadBundle
  StrCpy $Bad ""
  ReadINIStr $0 "$R0" "invite" "format"
  ${If} $0 != "1"
    StrCpy $Bad "That isn't a VR Iris invite file (or it's from a newer setup)."
    Return
  ${EndIf}
  StrCpy $Bundle "$R0"
  ReadINIStr $BundleName "$R0" "invite" "name"
  ReadINIStr $0 "$R0" "invite" "join"
  ${If} $0 != ""
    StrCpy $Join $0
  ${EndIf}
  ReadINIStr $0 "$R0" "invite" "key"
  Push $R0
  StrCpy $R0 $0
  Call NormKey
  ${If} $R0 != ""
    StrCpy $Key $R0
  ${EndIf}
  Pop $R0
  StrCpy $Bad ""            ; (a bad key in the file shows on the page, not here)
  ReadINIStr $0 "$R0" "wireguard" "conf"
  ReadINIStr $WGTunnel "$R0" "wireguard" "tunnel"
  ${If} $WGTunnel == ""
    StrCpy $WGTunnel "iris"
  ${EndIf}
  ${If} $0 != ""
    StrCpy $HasWG 1
    StrCpy $DoWG 1
  ${Else}
    StrCpy $HasWG 0
    StrCpy $DoWG 0
  ${EndIf}
FunctionEnd

Function .onInit
  StrCpy $Join "${DEFAULT_JOIN}"
  StrCpy $HasWG 0
  StrCpy $DoWG 0
  StrCpy $WGTunnel "iris"
  ${GetParameters} $R9
  ; a bundle: /BUNDLE=path (a bad one is an error), else the first VALID *.irisinvite next to Setup.exe — a stray or broken
  ; file there is skipped (11-03 win101 I1b: the first one alphabetically was a broken file and the silent install quit)
  ClearErrors
  ${GetOptions} $R9 "/BUNDLE=" $R0
  ${IfNot} ${Errors}
    Call LoadBundle
    ${If} $Bad != ""
    ${AndIf} ${Silent}
      SetErrorLevel 2
      Quit
    ${EndIf}
  ${Else}
    FindFirst $1 $2 "$EXEDIR\*.irisinvite"
    ${DoWhile} $2 != ""
      StrCpy $R0 "$EXEDIR\$2"
      Call LoadBundle
      ${If} $Bad == ""
        ${Break}
      ${EndIf}
      FindNext $1 $2
    ${Loop}
    FindClose $1
    StrCpy $Bad ""
  ${EndIf}
  ClearErrors
  ${GetOptions} $R9 "/KEY=" $R0
  ${IfNot} ${Errors}
    StrCpy $Key $R0
  ${EndIf}
  ClearErrors
  ${GetOptions} $R9 "/JOIN=" $R0
  ${IfNot} ${Errors}
    StrCpy $Join $R0
  ${EndIf}
  ClearErrors
  ${GetOptions} $R9 "/NOWG" $R0
  ${IfNot} ${Errors}
    StrCpy $DoWG 0
  ${EndIf}
  ${If} ${Silent}
    StrCpy $R0 $Key
    Call NormKey
    ${If} $R0 == ""
      SetErrorLevel 2
      Quit
    ${EndIf}
    StrCpy $Key $R0
    StrCpy $R0 $Join
    Call CheckJoin
    ${If} $Bad != ""
      SetErrorLevel 2
      Quit
    ${EndIf}
  ${EndIf}
FunctionEnd

; ---------------------------------------------------------------- page: your invite
Function InvitePage
  !insertmacro MUI_HEADER_TEXT "Your invite" "The key that lets you into the temple."
  nsDialogs::Create 1018
  Pop $0
  ${NSD_CreateLabel} 0 0 100% 24u "Paste the invite key Iris sent you — 18 letters/numbers like ABCDEF-GHJKLM-NPQRST (spaces, dashes and lower case are fine). Or load the invite file you were sent."
  Pop $0
  ${NSD_CreateText} 0 28u 70% 14u "$Key"
  Pop $KeyField
  ${NSD_CreateButton} 72% 27u 28% 16u "Load invite file…"
  Pop $0
  ${NSD_OnClick} $0 OnLoadBundle
  ${NSD_CreateLabel} 0 48u 100% 30u ""
  Pop $BundleLabel
  ${NSD_CreateLabel} 0 82u 100% 10u "Server (filled in from your invite — leave it unless Iris tells you otherwise):"
  Pop $0
  ${NSD_CreateText} 0 94u 70% 14u "$Join"
  Pop $JoinField
  Call ShowBundle
  ${NSD_SetFocus} $KeyField
  nsDialogs::Show
FunctionEnd

Function ShowBundle
  ${If} $Bundle != ""
    ${If} $HasWG == 1
      ${NSD_SetText} $BundleLabel "Invite file loaded$\r$\nfor: $BundleName · server preset · includes a private network (WireGuard) — next page."
    ${Else}
      ${NSD_SetText} $BundleLabel "Invite file loaded$\r$\nfor: $BundleName · server preset."
    ${EndIf}
  ${Else}
    ${NSD_SetText} $BundleLabel ""
  ${EndIf}
FunctionEnd

Function OnLoadBundle
  Pop $0
  nsDialogs::SelectFileDialog open "$EXEDIR\" "VR Iris invite (*.irisinvite)|*.irisinvite|All files|*.*"
  Pop $R0
  ${If} $R0 == ""
    Return
  ${EndIf}
  Call LoadBundle
  ${If} $Bad != ""
    MessageBox MB_OK|MB_ICONEXCLAMATION "$Bad"
    Return
  ${EndIf}
  ${NSD_SetText} $KeyField "$Key"
  ${NSD_SetText} $JoinField "$Join"
  Call ShowBundle
FunctionEnd

Function InvitePageLeave
  ${NSD_GetText} $KeyField $R0
  Call NormKey
  ${If} $R0 == ""
    MessageBox MB_OK|MB_ICONEXCLAMATION "$Bad"
    Abort
  ${EndIf}
  StrCpy $Key $R0
  ${NSD_SetText} $KeyField "$Key"
  ${NSD_GetText} $JoinField $R0
  Call CheckJoin
  ${If} $Bad != ""
    MessageBox MB_OK|MB_ICONEXCLAMATION "$Bad"
    Abort
  ${EndIf}
  StrCpy $Join $R0
FunctionEnd

; ---------------------------------------------------------------- page: private network (only with a tunnel)
Function WGPage
  ${If} $HasWG != 1
    Abort                    ; (skips the page)
  ${EndIf}
  !insertmacro MUI_HEADER_TEXT "Private network" "Iris's server is only reachable through a private network."
  nsDialogs::Create 1018
  Pop $0
  ${If} ${FileExists} "$PROGRAMFILES64\WireGuard\wireguard.exe"
    StrCpy $1 "WireGuard is already installed: setup adds the '$WGTunnel' tunnel from your invite to it."
  ${Else}
    StrCpy $1 "Setup installs WireGuard (the official, free VPN app — wireguard.com) and adds the '$WGTunnel' tunnel from your invite."
  ${EndIf}
  ${NSD_CreateLabel} 0 0 100% 40u "Your invite includes a key for Iris's private network, so nobody without an invite can even reach the server.$\r$\n$\r$\n$1"
  Pop $0
  ${NSD_CreateLabel} 0 44u 100% 30u "Windows asks ONCE for administrator permission for this step (installing a network driver). The tunnel only carries traffic to Iris's server — the rest of your internet is untouched."
  Pop $0
  ${NSD_CreateCheckbox} 0 80u 100% 12u "Set up the private network (needed to play online)"
  Pop $WGCheck
  ${If} $DoWG == 1
    ${NSD_Check} $WGCheck
  ${EndIf}
  nsDialogs::Show
FunctionEnd

Function WGPageLeave
  ${NSD_GetState} $WGCheck $0
  ${If} $0 == ${BST_CHECKED}
    StrCpy $DoWG 1
  ${Else}
    MessageBox MB_YESNO|MB_ICONQUESTION "Without the private network the game can't reach Iris's server (you can still play offline, and re-run Setup later).$\r$\n$\r$\nSkip it?" IDYES +2
    Abort
    StrCpy $DoWG 0
  ${EndIf}
FunctionEnd

; ---------------------------------------------------------------- install
Section "VR Iris" SecMain
  SetOutPath "$INSTDIR"
  ; an older copy that's running holds its files: say so instead of a cryptic retry box
  ${If} ${FileExists} "$INSTDIR\VRIris.exe"
    ClearErrors
    Rename "$INSTDIR\VRIris.exe" "$INSTDIR\VRIris.exe.old"
    ${If} ${Errors}
      ${IfNot} ${Silent}
        MessageBox MB_OK|MB_ICONSTOP "${APP} is running — close it, then run Setup again."
      ${EndIf}
      SetErrorLevel 4
      Quit
    ${EndIf}
    Delete "$INSTDIR\VRIris.exe.old"
  ${EndIf}
  DetailPrint "Installing the game…"
  File "${BUILD_DIR}\VRIris.exe"
  File "${BUILD_DIR}\VRIris.pck"
  File "${BUILD_DIR}\*.dll"
  CreateDirectory "$INSTDIR\MyAvatars"
  CreateDirectory "$INSTDIR\tools"
  File "/oname=$INSTDIR\tools\wg_setup.ps1" "wg_setup.ps1"
  ; the invite: the game reads invite.txt + join.txt next to VRIris.exe (net.gd) — in this per-user folder, never in settings
  DetailPrint "Saving your invite…"
  FileOpen $0 "$INSTDIR\invite.txt" w
  FileWrite $0 "$Key$\r$\n"
  FileClose $0
  ${If} $Join != ""
    FileOpen $0 "$INSTDIR\join.txt" w
    FileWrite $0 "$Join$\r$\n"
    FileClose $0
  ${Else}
    Delete "$INSTDIR\join.txt"
  ${EndIf}
  ; shortcuts (this user only)
  SetShellVarContext current
  CreateShortcut "$DESKTOP\${APP}.lnk" "$INSTDIR\VRIris.exe" "" "$INSTDIR\VRIris.exe" 0
  CreateDirectory "$SMPROGRAMS\${APP}"
  CreateShortcut "$SMPROGRAMS\${APP}\${APP}.lnk" "$INSTDIR\VRIris.exe" "" "$INSTDIR\VRIris.exe" 0
  CreateShortcut "$SMPROGRAMS\${APP}\${APP} (desktop mode, no headset).lnk" "$INSTDIR\VRIris.exe" "--desktop" "$INSTDIR\VRIris.exe" 0
  CreateShortcut "$SMPROGRAMS\${APP}\My avatars folder.lnk" "$INSTDIR\MyAvatars"
  CreateShortcut "$SMPROGRAMS\${APP}\Uninstall ${APP}.lnk" "$INSTDIR\Uninstall.exe"
  ; uninstall entry (Settings ▸ Apps)
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  WriteRegStr HKCU "${REG}" "InstallDir" "$INSTDIR"
  WriteRegStr HKCU "${UNREG}" "DisplayName" "${APP}"
  WriteRegStr HKCU "${UNREG}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${UNREG}" "Publisher" "VR Iris"
  WriteRegStr HKCU "${UNREG}" "DisplayIcon" "$INSTDIR\VRIris.exe"
  WriteRegStr HKCU "${UNREG}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNREG}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegStr HKCU "${UNREG}" "QuietUninstallString" '"$INSTDIR\Uninstall.exe" /S'
  WriteRegDWORD HKCU "${UNREG}" "NoModify" 1
  WriteRegDWORD HKCU "${UNREG}" "NoRepair" 1
  ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
  WriteRegDWORD HKCU "${UNREG}" "EstimatedSize" "$0"
  ; the private network (admin, once)
  ${If} $DoWG == 1
    Call SetupWG
  ${EndIf}
SectionEnd

Function SetupWG
  ${IfNot} ${RunningX64}
    DetailPrint "WireGuard: this setup carries the 64-bit WireGuard only — install it from wireguard.com, then import the tunnel."
    SetErrorLevel 3
    Return
  ${EndIf}
  DetailPrint "Setting up the private network (WireGuard)…"
  InitPluginsDir
  File "/oname=$PLUGINSDIR\wireguard-amd64.msi" "${WG_MSI}"
  Delete "$PLUGINSDIR\wg_result.txt"
  StrCpy $1 '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "$INSTDIR\tools\wg_setup.ps1" -Msi "$PLUGINSDIR\wireguard-amd64.msi" -Bundle "$Bundle" -Tunnel "$WGTunnel" -Result "$PLUGINSDIR\wg_result.txt"'
  ; the 64-bit PowerShell (this installer is 32-bit: plain "powershell.exe" would be the 32-bit one — sysnative reaches past that)
  StrCpy $4 "$WINDIR\sysnative\WindowsPowerShell\v1.0\powershell.exe"
  ${IfNot} ${FileExists} "$4"
    StrCpy $4 "powershell.exe"
  ${EndIf}
  ; already elevated (an admin shell / ssh) ⇒ run it here; else ONE UAC prompt
  UserInfo::GetAccountType
  Pop $0
  ${If} $0 == "Admin"
    nsExec::Exec '"$4" $1'
    Pop $0
  ${Else}
    ExecShellWait "runas" "$4" '$1' SW_HIDE
  ${EndIf}
  ClearErrors
  FileOpen $0 "$PLUGINSDIR\wg_result.txt" r
  ${If} ${Errors}
    StrCpy $2 "FAIL the administrator step didn't run (permission declined?)"
  ${Else}
    FileRead $0 $2
    FileClose $0
  ${EndIf}
  DetailPrint "WireGuard: $2"
  FileOpen $0 "$INSTDIR\tools\wg_last.txt" w      ; (the result stays for support: "send Iris tools\wg_last.txt" — no keys in it)
  FileWrite $0 "$2"
  FileClose $0
  StrCpy $3 $2 2
  ${If} $3 == "OK"
    WriteRegStr HKCU "${REG}" "WGTunnel" "$WGTunnel"
  ${Else}
    SetErrorLevel 3
    ${IfNot} ${Silent}
      MessageBox MB_OK|MB_ICONEXCLAMATION "The game is installed, but the private network step didn't finish:$\r$\n$2$\r$\n$\r$\nRun Setup again (with your invite file) to retry, or ask Iris."
    ${EndIf}
  ${EndIf}
FunctionEnd

; ---------------------------------------------------------------- uninstall
Section "Uninstall"
  SetShellVarContext current
  Delete "$DESKTOP\${APP}.lnk"
  RMDir /r "$SMPROGRAMS\${APP}"
  ReadRegStr $5 HKCU "${REG}" "WGTunnel"
  ${If} $5 != ""
  ${AndIfNot} ${Silent}
    MessageBox MB_YESNO|MB_ICONQUESTION "Also remove the '$5' private-network tunnel from WireGuard? (Windows asks for administrator permission; WireGuard itself stays installed.)" IDNO no_wg
    StrCpy $4 "$WINDIR\sysnative\WindowsPowerShell\v1.0\powershell.exe"
    ${IfNot} ${FileExists} "$4"
      StrCpy $4 "powershell.exe"
    ${EndIf}
    ExecShellWait "runas" "$4" '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "$INSTDIR\tools\wg_setup.ps1" -Remove -Tunnel "$5"' SW_HIDE
    no_wg:
  ${EndIf}
  Delete "$INSTDIR\VRIris.exe"
  Delete "$INSTDIR\VRIris.pck"
  Delete "$INSTDIR\*.dll"
  Delete "$INSTDIR\invite.txt"
  Delete "$INSTDIR\join.txt"
  RMDir /r "$INSTDIR\tools"
  RMDir "$INSTDIR\MyAvatars"      ; (only if empty: your own avatars stay)
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  ${IfNot} ${Silent}
    MessageBox MB_YESNO|MB_ICONQUESTION|MB_DEFBUTTON2 "Also delete your ${APP} settings (name, calibration, avatars you added in the game)?" IDNO keep_data
    RMDir /r "$APPDATA\Godot\app_userdata\${APP}"
    keep_data:
  ${EndIf}
  DeleteRegKey HKCU "${UNREG}"
  DeleteRegKey HKCU "${REG}"
SectionEnd
