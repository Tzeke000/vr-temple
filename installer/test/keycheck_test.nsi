; keycheck_test.nsi — NSIS unit test of keycheck.nsh (friends-1103): every case → "PASS/FAIL name" in keycheck_out.txt next to
; the exe. Run silently on win101 (test_win101.sh I0). Keys here are the documentation example + its variants, never real ones.
Unicode true
!include "LogicLib.nsh"
!define KEY_ABC "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
OutFile "${OUT}"
RequestExecutionLevel user
SilentInstall silent
Var Bad
Var Out
!include "keycheck.nsh"
!macro KEY name in want
  StrCpy $R0 `${in}`
  Call NormKey
  ${If} $R0 == `${want}`
    FileWrite $Out "PASS K ${name}$\r$\n"
  ${Else}
    FileWrite $Out "FAIL K ${name}: got '$R0' ($Bad)$\r$\n"
  ${EndIf}
!macroend
!macro JOIN name in ok
  StrCpy $R0 `${in}`
  Call CheckJoin
  ${If} $Bad == ""
    StrCpy $1 1
  ${Else}
    StrCpy $1 0
  ${EndIf}
  ${If} $1 == ${ok}
    FileWrite $Out "PASS J ${name}$\r$\n"
  ${Else}
    FileWrite $Out "FAIL J ${name}: ($Bad)$\r$\n"
  ${EndIf}
!macroend
Section
  FileOpen $Out "$EXEDIR\keycheck_out.txt" w
  !insertmacro KEY "canonical" "ABCDEF-GHJKLM-NPQRST" "ABCDEF-GHJKLM-NPQRST"
  !insertmacro KEY "lower case" "abcdef-ghjklm-npqrst" "ABCDEF-GHJKLM-NPQRST"
  !insertmacro KEY "spaces, no dashes" "abcdef ghjklm npqrst" "ABCDEF-GHJKLM-NPQRST"
  !insertmacro KEY "run together" "ABCDEFGHJKLMNPQRST" "ABCDEF-GHJKLM-NPQRST"
  !insertmacro KEY "in quotes" `"abcdef ghjklm npqrst"` "ABCDEF-GHJKLM-NPQRST"
  !insertmacro KEY "padded" "  ABCDEF-GHJKLM-NPQRST  " "ABCDEF-GHJKLM-NPQRST"
  !insertmacro KEY "empty" "" ""
  !insertmacro KEY "short" "ABCDEF-GHJK" ""
  !insertmacro KEY "long" "ABCDEF-GHJKLM-NPQRSTU" ""
  !insertmacro KEY "has O" "ABCDEF-GHJKLM-NPQRSO" ""
  !insertmacro KEY "has 0" "ABCDEF-GHJKLM-NPQRS0" ""
  !insertmacro KEY "has I" "ABCDEF-GHJKLM-NPQRSI" ""
  !insertmacro KEY "has 1" "ABCDEF-GHJKLM-NPQRS1" ""
  !insertmacro KEY "symbol" "ABCDEF-GHJKLM-NPQRS!" ""
  !insertmacro JOIN "host:port" "temple.example:7777" 1
  !insertmacro JOIN "host only" "temple.example" 1
  !insertmacro JOIN "empty" "" 0
  !insertmacro JOIN "space" "bad host:7777" 0
  !insertmacro JOIN "port 0" "temple.example:0" 0
  !insertmacro JOIN "port 99999" "temple.example:99999" 0
  !insertmacro JOIN "two colons" "a:1:2" 0
  !insertmacro JOIN "no host" ":7777" 0
  !insertmacro JOIN "letters in port" "temple.example:77x7" 0
  FileClose $Out
SectionEnd
