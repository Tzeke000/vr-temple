#!/bin/bash
# (audit M2) PROVE ct/nft_temple_limits.nft in a throwaway network namespace (needs sudo; never touches the host's or
# the CT's firewall): a temple server on UDP 7777 inside the netns + the cycling half-open attacker (mp/authflood) from
# one source. Without the table: dozens of connections; with it: ≤ 3 live at once, new flows rate-limited.
# VR_PROJECT=<worktree> to test a worktree's server. Prints PASS/FAIL lines.
H=$(dirname "$(dirname "$(readlink -f "$0")")"); P=${VR_PROJECT:-/data/projects/vr_iris/project}; G=$HOME/.local/bin/godot
XS=/tmp/iris_phys/mp/xs; NFT=$H/ct/nft_temple_limits.nft; U=$(id -un)
run_ns() {   # $1 = with|without → the flood's FLOOD json on stdout
  sudo -n unshare -n bash -c '
    ip link set lo up; [ "$1" = with ] && nft -f "$2"
    AS="setpriv --reuid='$U' --regid='$U' --init-groups env HOME='$HOME' XDG_DATA_HOME='$XS'"
    $AS timeout 70 '$G' --headless --path '$P' -- --server --port=7777 > /tmp/nft_test_srv_$1.log 2>&1 & SP=$!
    for i in $(seq 60); do grep -q "server up" /tmp/nft_test_srv_$1.log 2>/dev/null && break; sleep 1; done
    $AS timeout 60 '$G' --headless --path '$H'/mp/authflood -s flood.gd -- --n=20 --port=7777 --hold=30 --cert='$P'/net/temple_server.crt 2>/dev/null | grep "^FLOOD"
    [ "$1" = with ] && nft list counters table inet temple_limits | grep -o "packets [0-9]*" | tr "\n" " " >&2
    pkill -P $SP 2>/dev/null; kill $SP 2>/dev/null; wait' _ "$1" "$NFT"
}
A=$(run_ns without); echo "without: $A"
B=$(run_ns with 2>/tmp/nft_test_counters); echo "with:    $B   (drops rate/conc: $(cat /tmp/nft_test_counters))"
py() { python3 -c "import json,sys; a=json.loads(sys.argv[1][6:]); b=json.loads(sys.argv[2][6:]); print('PASS' if ($1) else 'FAIL', sys.argv[3])" "$A" "$B" "$2"; }
py "a['max_live']>=10" "L0 without the table the attacker holds >= 10 live connections at once (control)"
py "b['max_live']<=3" "L1 with it: never more than 3 live connections from one source"
py "b['connected']<=5+10*0.6" "L2 with it: new flows rate-limited (<= burst 5 + 10/min over ~36 s)"
py "b['connected']<a['connected']/3" "L3 with it: the attacker gets < 1/3 of the connections it got without"
