; keycheck.nsh — the installer's invite-key + server checks (friends-1103), shared by iris_setup.nsi and the NSIS unit test
; (test/keycheck_test.nsi, run on win101 by test_win101.sh). Needs Var Bad, LogicLib and !define KEY_ABC.
; ---------------------------------------------------------------- the invite key: normalise + check
; in $R0 (as typed) → out $R0 = ABCDEF-GHJKLM-NPQRST ("" = refused, $Bad says why)
Function NormKey
  Push $R1
  Push $R2
  Push $R3
  Push $R4
  Push $R5
  StrCpy $Bad ""
  StrCpy $R1 ""            ; the 18 key characters (upper case: each typed one is replaced by the alphabet's own)
  StrLen $R2 $R0
  StrCpy $R3 0
  ${While} $R3 < $R2
    StrCpy $R4 $R0 1 $R3
    IntOp $R3 $R3 + 1
    ${If} $R4 == " "
    ${OrIf} $R4 == "-"
    ${OrIf} $R4 == "$\t"
    ${OrIf} $R4 == '"'
    ${OrIf} $R4 == "'"
      ${Continue}                ; (separators, and the quotes of /KEY="…" or a pasted "key")
    ${EndIf}
    ; is it in the key alphabet? StrCmp ignores case, so a lower-case letter matches and the ALPHABET's (upper-case) letter
    ; is kept — (11-03 win101 I1b: the System-plugin CharUpper this used didn't work, every lower-case key was refused)
    StrCpy $R5 0
    ${Do}
      StrCpy $9 "${KEY_ABC}" 1 $R5
      ${If} $9 == ""
        StrCpy $Bad "'$R4' can't be in an invite key (0/O and 1/I are never used) — check the key you were sent."
        ${Break}
      ${EndIf}
      StrCmp $9 $R4 0 +2
      ${Break}
      IntOp $R5 $R5 + 1
    ${Loop}
    ${If} $Bad != ""
      ${Break}
    ${EndIf}
    StrCpy $R1 "$R1$9"
  ${EndWhile}
  StrLen $R2 $R1
  ${If} $Bad == ""
    ${If} $R2 == 0
      StrCpy $Bad "Paste the invite key Iris sent you."
    ${ElseIf} $R2 != 18
      StrCpy $Bad "An invite key is 18 letters/numbers, like ABCDEF-GHJKLM-NPQRST (yours has $R2)."
    ${EndIf}
  ${EndIf}
  ${If} $Bad == ""
    StrCpy $R3 $R1 6 0
    StrCpy $R4 $R1 6 6
    StrCpy $R5 $R1 6 12
    StrCpy $R0 "$R3-$R4-$R5"
  ${Else}
    StrCpy $R0 ""
  ${EndIf}
  Pop $R5
  Pop $R4
  Pop $R3
  Pop $R2
  Pop $R1
FunctionEnd

; the server: host[:port] — letters, digits, . and - ; port 1–65535 (= net.gd clean_join). in $R0 → $Bad ("" = ok)
Function CheckJoin
  Push $R1
  Push $R2
  Push $R3
  Push $R4
  StrCpy $Bad ""
  StrCpy $R4 ""            ; the port digits once ':' is seen
  StrCpy $R3 0             ; seen ':'
  StrLen $R1 $R0
  ${If} $R1 == 0
    StrCpy $Bad "No server address — it comes with your invite file (ask Iris for it), or type it in."
  ${EndIf}
  StrCpy $R2 0
  ${While} $R2 < $R1
    ${If} $Bad != ""
      ${Break}
    ${EndIf}
    StrCpy $9 $R0 1 $R2
    IntOp $R2 $R2 + 1
    ${If} $9 == ":"
      ${If} $R3 == 1
      ${OrIf} $R2 == 1
        StrCpy $Bad "The server should look like name-or-address:port."
      ${EndIf}
      StrCpy $R3 1
      ${Continue}
    ${EndIf}
    ${If} $R3 == 1
      ${If} $9 S< "0"
      ${OrIf} $9 S> "9"
        StrCpy $Bad "The port (after ':') is a number."
      ${EndIf}
      StrCpy $R4 "$R4$9"
      ${Continue}
    ${EndIf}
    ${If} $9 == "."
    ${OrIf} $9 == "-"
      ${Continue}
    ${EndIf}
    ${If} $9 S>= "0"
    ${AndIf} $9 S<= "9"
      ${Continue}
    ${EndIf}
    ${If} $9 S>= "A"
    ${AndIf} $9 S<= "Z"
      ${Continue}
    ${EndIf}
    ${If} $9 S>= "a"
    ${AndIf} $9 S<= "z"
      ${Continue}
    ${EndIf}
    StrCpy $Bad "'$9' can't be in a server address."
  ${EndWhile}
  ${If} $Bad == ""
  ${AndIf} $R3 == 1
    StrLen $R1 $R4
    ${If} $R1 == 0
    ${OrIf} $R1 > 5
      StrCpy $Bad "The port (after ':') should be 1–65535."
    ${ElseIf} $R4 < 1
    ${OrIf} $R4 > 65535
      StrCpy $Bad "The port (after ':') should be 1–65535."
    ${EndIf}
  ${EndIf}
  Pop $R4
  Pop $R3
  Pop $R2
  Pop $R1
FunctionEnd

