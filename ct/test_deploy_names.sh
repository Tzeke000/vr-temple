#!/bin/bash
# (audit L3/M3) deploy_temple_server.sh: hostile invite names are refused BEFORE any ssh; a good name reaches the CT
# quoted as expected; invite keys never reach stdout; the invite file is owner-only. No CT needed: TEMPLE_T = a fake.
D=$(dirname "$(readlink -f "$0")"); S=$D/deploy_temple_server.sh; F=$(mktemp -d); trap 'rm -rf "$F" /tmp/temple_invites/Zz_test_1031' EXIT
cat > $F/fake <<'X'
#!/bin/bash
echo "$*" >> "$(dirname "$0")/calls"
case "$*" in *make-invite*) echo "[net] invite for Zz_test_1031: key QWER… -> /x/invite.txt" ;; cat*) echo "QWERTY-ASDFGH-ZXCVBN" ;;
  *revoke-invite*) echo "[net] revoke Zz_test_1031: 1 invite(s) revoked" ;; *journalctl*) echo "[net] SECURITY invite QWER… revoked — dropping 5 (Zz_test_1031)" ;; esac
X
chmod +x $F/fake; export TEMPLE_T=$F/fake; pass=0; fail=0
ok() { if eval "$2"; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi; }
for n in "x'; touch /tmp/pwned_1031; echo '" 'a$(id)' 'a`id`' '../../etc' "a\"b" $'bee\n' 'ThisNameIsWayTooLongForAnInvite' '' '   ' 'a;b' 'bee/..'; do
  rm -f $F/calls; out=$(bash $S invite "$n" 2>&1); rc=$?
  ok "N refuses invite $(printf %q "$n") (rc 2, no ssh)" '[ $rc = 2 ] && [ ! -e $F/calls ]'
  rm -f $F/calls; bash $S revoke "$n" >/dev/null 2>&1; rc=$?
  ok "N refuses revoke $(printf %q "$n") (rc 2, no ssh)" '[ $rc = 2 ] && [ ! -e $F/calls ]'
done
ok "N1 the injection never ran" '[ ! -e /tmp/pwned_1031 ]'
rm -f $F/calls; out=$(bash $S invite Zz_test_1031 2>&1); rc=$?
ok "G1 a good name reaches the CT quoted: --make-invite='Zz_test_1031'" "[ $rc = 0 ] && grep -qF -- \"--make-invite='Zz_test_1031'\" $F/calls"
ok "G2 the full key never reaches stdout (only QWER…)" "! grep -q 'QWERTY-ASDFGH' <<<\"\$out\" && grep -q 'key QWER…' <<<\"\$out\""
ok "G3 invite.txt holds the key and is owner-only (600, dir 700)" "[ \"\$(stat -c %a /tmp/temple_invites/Zz_test_1031/invite.txt)\" = 600 ] && [ \"\$(stat -c %a /tmp/temple_invites/Zz_test_1031)\" = 700 ] && grep -q QWERTY-ASDFGH-ZXCVBN /tmp/temple_invites/Zz_test_1031/invite.txt"
ok "G4 --admin passes through; junk options are refused" "bash $S invite Zz_test_1031 --admin >/dev/null && grep -qF -- \"--make-invite='Zz_test_1031' --admin\" $F/calls && ! bash $S invite Zz_test_1031 '--admin; id' 2>/dev/null"
rm -f $F/calls; out=$(bash $S revoke Zz_test_1031 2>&1)
ok "R1 revoke runs --revoke-invite as vrtemple, then reports the live drop" "grep -qF -- \"setpriv --reuid=vrtemple\" $F/calls && grep -qF -- \"--revoke-invite='Zz_test_1031'\" $F/calls && grep -q 'revoked — dropping' <<<\"\$out\""
echo "deploy_names: $pass pass, $fail fail"
