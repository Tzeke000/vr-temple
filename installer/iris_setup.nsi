; VR IRIS SETUP (friends-1103, Zeke 11-03: "friends download the game, run a setup wizard that installs it and makes a desktop
; shortcut, they input their invite key, everything else pre-set to reach our server — through a WireGuard gateway").
; NSIS 3 (makensis on Linux, headless): `vr.sh installer` builds it (installer/build_installer.sh). Per-user: no admin,
; installs to %LOCALAPPDATA%\Programs\VR Iris. The ONE step that needs admin — WireGuard + the Iris tunnel — runs only when
; the friend's invite bundle carries a tunnel (one UAC prompt, wg_setup.ps1).
; Pages: Welcome → Folder → Your invite (key, validated; an .irisinvite file next to Setup.exe fills it all in) →
;        Private network (only with a tunnel in the bundle) → Install → Send this code to Zeke (only when the private-network
;        key was MADE ON THIS PC — friends2-1103) → Finish (Start VR Iris now).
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
!include "TextFunc.nsh"
!include "WinMessages.nsh"
!include "StrFunc.nsh"
${StrLoc}
!include "x64.nsh"

!ifndef BUILD_DIR
  !error "makensis -DBUILD_DIR=<the exported Windows build (VRIris.exe, VRIris.pck, *.dll)>"
!endif
!ifndef OUT_FILE
  !define OUT_FILE "VRIris-Setup.exe"
!endif
!ifndef VERSION
  !define VERSION "0.0.0.0"     ; (bugpass-1104) YY.M.D.N, read out of the build's .pck by build_installer.sh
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
VIProductVersion "${VERSION}"     ; (4 parts already: "${VERSION}.0" made a 5-part version makensis refuses)
VIAddVersionKey "ProductName" "${APP}"
VIAddVersionKey "FileDescription" "${APP} setup"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "ProductVersion" "${VERSION}"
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
Var WGMake         ; 1 = the bundle has server_pub + endpoint: the friend's WireGuard keypair is made here (format 2)
Var WGPub          ; the friend's WireGuard PUBLIC key, made on this PC ("" = none) — safe to share, it's what Zeke approves
Var PubField
Var Kept           ; 1 = the key/server came from the copy already installed (Setup run again: an update / repair)
Var Offer          ; (invitepage-1104) a valid .irisinvite found in the friend's Downloads folder, offered on the invite page
Var OfferBtn
Var Downloads      ; the friend's Downloads folder ("" = none) — the Browse dialog starts there
Var XRNote         ; the Finish page's line about the PC's OpenXR runtime (the VR app the game talks to)
!define CODE_FILE "VR Iris - send this code to Zeke.txt"

!define MUI_ABORTWARNING
!define MUI_WELCOMEPAGE_TITLE "Welcome to ${APP}"
!define MUI_WELCOMEPAGE_TEXT "This installs ${APP} for you and puts a shortcut on your desktop.$\r$\n$\r$\nHave your INVITE ready: the .irisinvite file the person who invited you sent you (on Discord or by text). Easiest: save it in the SAME FOLDER as this Setup and it loads by itself (Setup also looks in your Downloads folder). It's what lets you into the temple.$\r$\n$\r$\n(If Windows showed a blue $\"Windows protected your PC$\" box before this: that's because this small private setup isn't code-signed — $\"More info$\" → $\"Run anyway$\" is the right answer for a file you got from the person who invited you.)$\r$\n$\r$\nClick Next to continue."
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
Page custom InvitePage InvitePageLeave
Page custom WGPage WGPageLeave
!insertmacro MUI_PAGE_INSTFILES
Page custom CodePage
!define MUI_FINISHPAGE_TITLE "${APP} is installed"
!define MUI_FINISHPAGE_TEXT "There's a ${APP} shortcut on your desktop.$\r$\n$\r$\nThe first start asks for your name, avatar and height (in VR or on the desktop) and then takes you to the temple.$\r$\n$\r$\n$XRNote"
!define MUI_FINISHPAGE_RUN "$INSTDIR\VRIris.exe"
!define MUI_FINISHPAGE_RUN_TEXT "Start ${APP} now"
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

!include "keycheck.nsh"

; ---------------------------------------------------------------- the PC's VR runtime (friends2-1103)
; Windows keeps ONE active OpenXR runtime: HKLM\SOFTWARE\Khronos\OpenXR\1 ActiveRuntime = the path of its JSON manifest
; (Khronos loader spec). None = the game starts in desktop mode — say how to fix that before the friend wonders why.
Function DetectXR
  SetRegView 64
  ReadRegStr $0 HKLM "SOFTWARE\Khronos\OpenXR\1" "ActiveRuntime"
  SetRegView lastused
  ${If} $0 == ""
    StrCpy $XRNote "No VR app is set up on this PC yet (no OpenXR runtime). For VR: install your headset's PC app — Meta Quest Link, SteamVR or Virtual Desktop — and turn on 'set as OpenXR runtime' in it. Without one the game runs in desktop mode."
    Return
  ${EndIf}
  StrCpy $1 "your VR app"
  ${StrLoc} $2 $0 "SteamVR" ">"
  ${If} $2 != ""
    StrCpy $1 "SteamVR"
  ${EndIf}
  ${StrLoc} $2 $0 "oculus" ">"
  ${If} $2 != ""
    StrCpy $1 "Meta Quest Link"
  ${EndIf}
  ${StrLoc} $2 $0 "Virtual Desktop" ">"
  ${If} $2 != ""
    StrCpy $1 "Virtual Desktop"
  ${EndIf}
  ${StrLoc} $2 $0 "MixedReality" ">"
  ${If} $2 != ""
    StrCpy $1 "Windows Mixed Reality (removed in Windows 11 24H2)"
  ${EndIf}
  StrCpy $XRNote "VR: $1 is this PC's OpenXR runtime. Start it (and connect the headset) before VR Iris."
FunctionEnd

; ---------------------------------------------------------------- the invite bundle (.irisinvite, README.md)
; $R0 = path → fills $Key/$Join/$BundleName/$HasWG/$WGTunnel; $Bad = why it's not one
Function LoadBundle
  StrCpy $Bad ""
  ReadINIStr $0 "$R0" "invite" "format"
  ${If} $0 != "1"
  ${AndIf} $0 != "2"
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
  ReadINIStr $1 "$R0" "wireguard" "server_pub"
  StrCpy $WGMake 0
  ${If} $1 != ""
    StrCpy $WGMake 1
    StrCpy $0 $1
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
  StrCpy $WGMake 0
  StrCpy $WGPub ""
  Call DetectXR
  ; (bugpass-1104) Setup run AGAIN (an update, a repair) starts from the invite ALREADY INSTALLED. Zeke told friends "rerun
  ; Setup, invite and key stay", but without the .irisinvite next to it the key field came up empty and a silent re-run quit
  ; with 2 (win101 REINST rc_new=2). A bundle, /KEY or /JOIN below still override it. ($INSTDIR = InstallDirRegKey or /D=.)
  StrCpy $Kept 0
  ClearErrors
  FileOpen $0 "$INSTDIR\invite.txt" r
  ${IfNot} ${Errors}
    FileRead $0 $R0
    FileClose $0
    ${TrimNewLines} $R0 $R0
    Call NormKey
    ${If} $R0 != ""
      StrCpy $Key $R0
      StrCpy $Kept 1
    ${EndIf}
  ${EndIf}
  ClearErrors
  FileOpen $0 "$INSTDIR\join.txt" r
  ${IfNot} ${Errors}
    FileRead $0 $R0
    FileClose $0
    ${TrimNewLines} $R0 $R0
    Call CheckJoin
    ${If} $Bad == ""
    ${AndIf} $R0 != ""
      StrCpy $Join $R0
    ${EndIf}
  ${EndIf}
  StrCpy $Bad ""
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
  ; (perf-1104, Zeke's hotspot test) the page has to say WHERE the invite comes from, and Browse is the big obvious button —
  ; the key box is the fallback underneath it. (invitepage-1104) name-neutral: "the person who invited you", not a name;
  ; and a valid invite sitting in Downloads is OFFERED ("use it?") — next to Setup it still loads by itself (.onInit)
  Call FindDownloadsBundle
  ${NSD_CreateLabel} 0 0 100% 28u "Your invite file is called YOURNAME.irisinvite — the person who invited you sends it to you (on Discord or by text). Save it in the same folder as this Setup and it loads by itself, or Browse to it:"
  Pop $0
  ${NSD_CreateButton} 0 30u 100% 20u "Browse for your .irisinvite file…"
  Pop $0
  ${NSD_OnClick} $0 OnLoadBundle
  ${If} $Offer != ""
    ${NSD_CreateLabel} 0 54u 76% 18u ""
    Pop $BundleLabel
    ${NSD_CreateButton} 78% 54u 22% 16u "Use it"
    Pop $OfferBtn
    ${NSD_OnClick} $OfferBtn OnUseOffer
  ${Else}
    ${NSD_CreateLabel} 0 54u 100% 18u ""
    Pop $BundleLabel
  ${EndIf}
  ${NSD_CreateLabel} 0 74u 100% 10u "No file? Paste the invite key instead (18 letters/numbers, like ABCDEF-GHJKLM-NPQRST):"
  Pop $0
  ${NSD_CreateText} 0 85u 70% 14u "$Key"
  Pop $KeyField
  ${NSD_CreateLabel} 0 104u 100% 10u "Server (filled in from your invite — leave it unless Iris tells you otherwise):"
  Pop $0
  ${NSD_CreateText} 0 115u 70% 14u "$Join"
  Pop $JoinField
  Call ShowBundle
  ${NSD_SetFocus} $KeyField
  nsDialogs::Show
FunctionEnd

; (invitepage-1104) $Downloads = the friend's Downloads folder (the shell's own setting — it can be moved, e.g. to OneDrive —
; else %USERPROFILE%\Downloads). $Offer = the NEWEST valid *.irisinvite in it, only when nothing is loaded yet and this isn't
; Setup-again keeping the installed invite. Never used by a silent install (pages don't run).
Function FindDownloadsBundle
  StrCpy $Offer ""
  ReadRegStr $0 HKCU "Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders" "{374DE290-123F-4565-9164-39C4925E467B}"
  ExpandEnvStrings $0 $0
  ${If} $0 == ""
  ${OrIfNot} ${FileExists} "$0\*.*"
    StrCpy $0 "$PROFILE\Downloads"
  ${EndIf}
  StrCpy $Downloads ""
  ${If} ${FileExists} "$0\*.*"
    StrCpy $Downloads $0
  ${EndIf}
  ${If} $Downloads == ""
  ${OrIf} $Bundle != ""
  ${OrIf} $Kept == 1
    Return
  ${EndIf}
  StrCpy $R6 0      ; newest so far: high / low FILETIME words
  StrCpy $R7 0
  FindFirst $1 $2 "$Downloads\*.irisinvite"
  ${DoWhile} $2 != ""
    ReadINIStr $3 "$Downloads\$2" "invite" "format"
    ${If} $3 == "1"
    ${OrIf} $3 == "2"
      GetFileTime "$Downloads\$2" $4 $5
      ${If} $Offer == ""
        StrCpy $3 1
      ${Else}
        StrCpy $3 0
        IntCmpU $4 $R6 +1 +3 +2     ; newer = a higher high word, or the same high word and a higher low word
        IntCmpU $5 $R7 +2 +2 +1
        StrCpy $3 1
      ${EndIf}
      ${If} $3 == 1
        StrCpy $Offer "$Downloads\$2"
        StrCpy $R6 $4
        StrCpy $R7 $5
      ${EndIf}
    ${EndIf}
    FindNext $1 $2
  ${Loop}
  FindClose $1
FunctionEnd

Function OnUseOffer
  Pop $0
  StrCpy $R0 $Offer
  Call LoadBundle
  ${If} $Bad != ""
    MessageBox MB_OK|MB_ICONEXCLAMATION "$Bad"
    Return
  ${EndIf}
  StrCpy $Offer ""
  ShowWindow $OfferBtn ${SW_HIDE}
  ${NSD_SetText} $KeyField "$Key"
  ${NSD_SetText} $JoinField "$Join"
  Call ShowBundle
FunctionEnd

Function ShowBundle
  ${If} $Bundle != ""
    ${GetFileName} $Bundle $0
    ${If} $HasWG == 1
      ${NSD_SetText} $BundleLabel "Invite file loaded: $0$\r$\nfor: $BundleName · server preset · includes a private network (WireGuard) — next page."
    ${Else}
      ${NSD_SetText} $BundleLabel "Invite file loaded: $0$\r$\nfor: $BundleName · server preset."
    ${EndIf}
  ${ElseIf} $Kept == 1
    ${NSD_SetText} $BundleLabel "Your invite from the copy already installed is kept (key + server).$\r$\nJust click Next to update ${APP}."
  ${ElseIf} $Offer != ""
    ${GetFileName} $Offer $0
    ${NSD_SetText} $BundleLabel "Found $0 in your Downloads folder — use it?"
  ${Else}
    ${NSD_SetText} $BundleLabel "No invite file found next to Setup or in your Downloads folder — Browse to wherever you saved it, or paste the key below."
  ${EndIf}
FunctionEnd

Function OnLoadBundle
  Pop $0
  StrCpy $1 "$EXEDIR\"
  ${If} $Downloads != ""
    StrCpy $1 "$Downloads\"
  ${EndIf}
  nsDialogs::SelectFileDialog open "$1" "VR Iris invite (*.irisinvite)|*.irisinvite|All files|*.*"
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
  ${If} $Offer != ""
    StrCpy $Offer ""
    ShowWindow $OfferBtn ${SW_HIDE}
  ${EndIf}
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
  ${If} $WGMake == 1
    ${NSD_CreateLabel} 0 0 100% 40u "Iris's server sits behind a private network, so nobody without an invite can even reach it. Setup makes YOUR key for it right here on this PC — the secret half never leaves it.$\r$\n$\r$\n$1"
  ${Else}
    ${NSD_CreateLabel} 0 0 100% 40u "Your invite includes a key for Iris's private network, so nobody without an invite can even reach the server.$\r$\n$\r$\n$1"
  ${EndIf}
  Pop $0
  ${NSD_CreateLabel} 0 44u 100% 30u "Windows asks ONCE for administrator permission for this step (installing a network driver). The tunnel only carries traffic to Iris's server — the rest of your internet is untouched.$\r$\n(After installing you get a short code to send to Zeke: you're in once it's approved.)"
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
  ; an older copy that's running: say so instead of overwriting files under it.
  ; (bugpass-1104) this was a Rename test, but Windows LETS you rename a running exe (win101: renamed fine with the game up),
  ; so exit 4 never happened: Setup wrote a new .pck under the running game and left VRIris.exe.old. A running image can't
  ; be opened for WRITING (sharing violation) — that is the test now (append mode, nothing written).
  Delete "$INSTDIR\VRIris.exe.old"
  Call GameRunning
  ${If} $0 == 1
    ${IfNot} ${Silent}
      MessageBox MB_OK|MB_ICONSTOP "${APP} is running — close it, then run Setup again."
    ${EndIf}
    SetErrorLevel 4
    Quit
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

; ---------------------------------------------------------------- is the installed game running? (bugpass-1104) → $0 = 1 / 0
!macro GAME_RUNNING UN
Function ${UN}GameRunning
  StrCpy $0 0
  ${If} ${FileExists} "$INSTDIR\VRIris.exe"
    ClearErrors
    FileOpen $1 "$INSTDIR\VRIris.exe" a        ; (GENERIC_WRITE: refused while the image is mapped by a running process)
    ${If} ${Errors}
      StrCpy $0 1
    ${Else}
      FileClose $1
    ${EndIf}
  ${EndIf}
FunctionEnd
!macroend
!insertmacro GAME_RUNNING ""
!insertmacro GAME_RUNNING "un."

; ---------------------------------------------------------------- the ONE admin step's launcher (wgfix-1103)
; in: $R0 = the PowerShell arguments. out: $R1 = its exit code ("" = it never started), $R2 = the Win32 error when it never
; started (1223 = the UAC box was answered No), $R3 = how it ran ("already elevated" / "UAC").
; Zeke's laptop 11-03: "FAIL the administrator step didn't run (permission declined?)" and NO UAC box. This used to runas
; "$WINDIR\sysnative\…\powershell.exe": sysnative exists only INSIDE a 32-bit process, and an elevated launch is carried out
; by the 64-bit AppInfo service, which can't find it ⇒ "the system cannot find the path specified" before any prompt
; (reproduced on win101 with a filtered token; the tests had only ever run elevated). Now the real $WINDIR\System32 path with
; the WOW64 file-system redirection off around ShellExecuteExW, which also hands back the error + the process to wait on.
; "Elevated" = the ACTUAL token (shell32 IsUserAnAdmin: a UAC-split admin's normal token is not), not group membership.
!macro ELEVATED_PS UN
Function ${UN}ElevatedPS
  StrCpy $R1 ""
  StrCpy $R2 ""
  System::Call 'shell32::IsUserAnAdmin() i .R5'
  ${If} $R5 <> 0
    StrCpy $R3 "already elevated"
    ; (an in-process start: sysnative is right HERE — the 32-bit installer's own CreateProcess resolves it)
    StrCpy $R4 "$WINDIR\sysnative\WindowsPowerShell\v1.0\powershell.exe"
    ${IfNot} ${FileExists} "$R4"
      StrCpy $R4 "powershell.exe"
    ${EndIf}
    nsExec::Exec '"$R4" $R0'
    Pop $R1
    ${If} $R1 == "error"
      StrCpy $R1 ""
      StrCpy $R2 "nsExec"
    ${EndIf}
  ${Else}
    StrCpy $R3 "UAC"
    StrCpy $R4 "$WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe"
    ; SHELLEXECUTEINFOW: SEE_MASK_NOCLOSEPROCESS 0x40 | SEE_MASK_FLAG_NO_UI 0x400, nShow 0 (SW_HIDE); built BEFORE the
    ; redirection goes off (nothing should load a DLL while it is off)
    System::Call '*(&l4, i 0x440, p $HWNDPARENT, w "runas", w R4, w R0, p 0, i 0, p 0, p 0, p 0, p 0, i 0, p 0, p 0) p .R6'
    ${DisableX64FSRedirection}
    System::Call 'shell32::ShellExecuteExW(p R6) i .R7 ?e'
    Pop $R5
    ${EnableX64FSRedirection}
    ${If} $R7 <> 0
      System::Call '*$R6(i, i, p, p, p, p, p, i, p, p, p, p, i, p, p .R8)'
      ${If} $R8 <> 0
        System::Call 'kernel32::WaitForSingleObject(p R8, i -1)'
        System::Call 'kernel32::GetExitCodeProcess(p R8, *i .R1)'
        System::Call 'kernel32::CloseHandle(p R8)'
      ${Else}
        StrCpy $R1 "?"
      ${EndIf}
    ${Else}
      StrCpy $R2 $R5
    ${EndIf}
    System::Free $R6
  ${EndIf}
FunctionEnd
!macroend
!insertmacro ELEVATED_PS ""
!insertmacro ELEVATED_PS "un."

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
  ; (the step's start goes to tools\wg_last.txt FIRST: if Setup dies in the middle, support still sees it began)
  FileOpen $0 "$INSTDIR\tools\wg_last.txt" w
  FileWrite $0 "started: the administrator step (wg_setup.ps1), no result yet$\r$\n"
  FileClose $0
  ; already elevated (an admin shell / ssh) ⇒ run it here; else ONE UAC prompt (ElevatedPS)
  StrCpy $R0 $1
  Call ElevatedPS
  ClearErrors
  StrCpy $WGPub ""
  FileOpen $0 "$PLUGINSDIR\wg_result.txt" r
  ${If} ${Errors}
    ${If} $R1 != ""
      StrCpy $2 "FAIL the administrator step ran but left no result (exit code $R1)"
    ${ElseIf} $R2 == 1223
      StrCpy $2 "FAIL the administrator permission was declined (Windows asked: 'allow this app to make changes?' - the answer was No)"
    ${Else}
      StrCpy $2 "FAIL the administrator step couldn't start (Windows error $R2 - not a declined permission)"
    ${EndIf}
  ${Else}
    FileRead $0 $2
    FileRead $0 $5                                  ; line 2: "PUB <the friend's public key>" (keys made here)
    FileClose $0
    ${TrimNewLines} $2 $2
    ${TrimNewLines} $5 $5
    StrCpy $6 $5 4
    ${If} $6 == "PUB "
      StrCpy $WGPub $5 "" 4
    ${EndIf}
  ${EndIf}
  DetailPrint "WireGuard: $2"
  FileOpen $0 "$INSTDIR\tools\wg_last.txt" w      ; (the result stays for support: "send Iris tools\wg_last.txt" — no keys in it)
  FileWrite $0 "$2$\r$\nstarted: the administrator step via $R3; exit code $\"$R1$\"; Windows error $\"$R2$\"$\r$\n"
  FileClose $0
  StrCpy $3 $2 2
  ${If} $WGPub != ""
    Call SaveCode            ; (also when the service then failed: the key exists in the conf, the next Setup keeps it)
  ${EndIf}
  ${If} $3 == "OK"
    WriteRegStr HKCU "${REG}" "WGTunnel" "$WGTunnel"
  ${Else}
    SetErrorLevel 3
    ${IfNot} ${Silent}
      MessageBox MB_OK|MB_ICONEXCLAMATION "The game is installed, but the private network step didn't finish:$\r$\n$2$\r$\n$\r$\nRun Setup again (with your invite file) to retry, or ask Iris."
    ${EndIf}
  ${EndIf}
FunctionEnd

; ---------------------------------------------------------------- the friend's public key ("send this code to Zeke")
; The keypair was made on this PC (wg_setup.ps1); its PUBLIC half is safe to share — Zeke adds it on the server
; (wg_add_pubkey.sh NAME KEY) and until then the tunnel can't handshake. Saved three ways: a text file on the desktop
; ($DESKTOP follows a OneDrive-redirected Desktop: SHGetFolderPath), tools\my_public_key.txt, and tunnel.txt next to the
; game (net.gd reads it: its connect screen then says "waiting for Zeke to approve your key" instead of a bare failure).
Function SaveCode
  SetShellVarContext current
  FileOpen $0 "$DESKTOP\${CODE_FILE}" w
  FileWrite $0 "VR Iris - your private-network code$\r$\n$\r$\nSend this line to Zeke (it's safe to share - it's only the PUBLIC half of your key; the secret half never leaves your PC):$\r$\n$\r$\n$WGPub$\r$\n$\r$\nThe game can reach the temple once Zeke has added it. Until then it says $\"waiting for Zeke to approve your key$\". You can delete this file afterwards.$\r$\n"
  FileClose $0
  FileOpen $0 "$INSTDIR\tools\my_public_key.txt" w
  FileWrite $0 "$WGPub$\r$\n"
  FileClose $0
  FileOpen $0 "$INSTDIR\tunnel.txt" w
  FileWrite $0 "tunnel=$WGTunnel$\r$\npubkey=$WGPub$\r$\n"
  FileClose $0
FunctionEnd

Function CodePage
  ${If} $WGPub == ""
    Abort                    ; (no key made here: skip the page)
  ${EndIf}
  !insertmacro MUI_HEADER_TEXT "Send this code to Zeke" "One last step: Zeke approves your private-network key."
  nsDialogs::Create 1018
  Pop $0
  ${NSD_CreateLabel} 0 0 100% 30u "Setup made a private-network key on this PC. Send Zeke the code below (Discord, text, anything — it's safe to share: it's only the public half, the secret half never leaves this PC)."
  Pop $0
  ${NSD_CreateText} 0 34u 78% 14u "$WGPub"
  Pop $PubField
  SendMessage $PubField ${EM_SETREADONLY} 1 0
  ${NSD_CreateButton} 80% 33u 20% 16u "Copy"
  Pop $0
  ${NSD_OnClick} $0 OnCopyCode
  ${NSD_CreateLabel} 0 56u 100% 40u "It's also saved on your desktop as $\"${CODE_FILE}$\".$\r$\n$\r$\nUntil Zeke has added it the game can't reach the temple yet — it says $\"waiting for Zeke to approve your key$\" and keeps trying on its own. You can start playing offline meanwhile."
  Pop $0
  nsDialogs::Show
FunctionEnd

Function OnCopyCode
  Pop $0
  StrLen $1 $WGPub
  IntOp $1 $1 + 1
  IntOp $1 $1 * 2                                   ; UTF-16 bytes incl. the terminator
  System::Call 'user32::OpenClipboard(p $HWNDPARENT) i .r2'
  ${If} $2 <> 0
    System::Call 'user32::EmptyClipboard()'
    System::Call 'kernel32::GlobalAlloc(i 0x0002, p r1) p .r3'      ; GMEM_MOVEABLE
    System::Call 'kernel32::GlobalLock(p r3) p .r4'
    System::Call 'kernel32::lstrcpyW(p r4, w "$WGPub")'
    System::Call 'kernel32::GlobalUnlock(p r3)'
    System::Call 'user32::SetClipboardData(i 13, p r3)'             ; CF_UNICODETEXT (the clipboard owns it now)
    System::Call 'user32::CloseClipboard()'
    MessageBox MB_OK|MB_ICONINFORMATION "Copied — paste it to Zeke."
  ${EndIf}
FunctionEnd

; ---------------------------------------------------------------- uninstall
Section "Uninstall"
  SetShellVarContext current
  ; (bugpass-1104) with the game running, Delete of VRIris.exe failed quietly and the rest went: half an install with no
  ; uninstall entry. Same test as Setup's (GameRunning).
  Call un.GameRunning
  ${If} $0 == 1
    ${IfNot} ${Silent}
      MessageBox MB_OK|MB_ICONSTOP "${APP} is running — close it, then uninstall again."
    ${EndIf}
    SetErrorLevel 4
    Quit
  ${EndIf}
  Delete "$DESKTOP\${APP}.lnk"
  RMDir /r "$SMPROGRAMS\${APP}"
  ReadRegStr $5 HKCU "${REG}" "WGTunnel"
  ${If} $5 != ""
  ${AndIfNot} ${Silent}
    MessageBox MB_YESNO|MB_ICONQUESTION|MB_DEFBUTTON2 "Also remove the '$5' private-network tunnel from WireGuard? (Windows asks for administrator permission; WireGuard itself stays installed.)$\r$\n$\r$\nIts key goes too: after a reinstall Zeke would have to approve a new code. Say No if you're just reinstalling." IDNO no_wg
    StrCpy $R0 '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "$INSTDIR\tools\wg_setup.ps1" -Remove -Tunnel "$5"'
    Call un.ElevatedPS        ; (the same launcher as Setup's: wgfix-1103)
    ${If} $R1 == ""
      MessageBox MB_OK|MB_ICONEXCLAMATION "The tunnel wasn't removed (Windows error $R2$\r$\n1223 = the permission was declined). The game is still uninstalled; the tunnel can be removed in the WireGuard app."
    ${EndIf}
    no_wg:
  ${EndIf}
  Delete "$INSTDIR\VRIris.exe"
  Delete "$INSTDIR\VRIris.exe.old"
  Delete "$INSTDIR\VRIris.pck"
  Delete "$INSTDIR\*.dll"
  Delete "$INSTDIR\invite.txt"
  Delete "$INSTDIR\join.txt"
  Delete "$INSTDIR\tunnel.txt"
  Delete "$DESKTOP\${CODE_FILE}"
  RMDir /r "$INSTDIR\tools"
  RMDir "$INSTDIR\MyAvatars"      ; (only if empty: your own avatars stay)
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  ${IfNot} ${Silent}
    MessageBox MB_YESNO|MB_ICONQUESTION|MB_DEFBUTTON2 "Also delete your ${APP} settings (name, calibration, avatars you added in the game)?" IDNO keep_data
    RMDir /r "$APPDATA\Godot\app_userdata\${APP}"
    RMDir "$APPDATA\Godot\app_userdata"      ; (only if empty: other Godot games' data stays)
    RMDir "$APPDATA\Godot"
    keep_data:
  ${EndIf}
  DeleteRegKey HKCU "${UNREG}"
  DeleteRegKey HKCU "${REG}"
SectionEnd
