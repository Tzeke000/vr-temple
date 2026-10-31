# Applying `nft_temple_limits.nft` on CT 110 (audit M2) — for Iris

**What it does:** a separate nftables table, `inet temple_limits`. It only ever drops packets and never accepts
anything; `/etc/nftables.conf`'s own rules still decide everything else. Limits on NEW UDP 7777 flows:
- at most 10 per minute per source address (burst 5);
- at most 3 live at once per source address (IPv6: per /64).

**Proof (no CT needed):** `ct/test_nft_limits.sh` runs a temple server plus the cycling half-open attacker in a throwaway
network namespace. 10-31 result: without the table, 20 live connections at once (180 total); with it, 3 at once
(3 total) and 233 packets dropped by the rate rule.

**Before you apply it:**
- A real player uses 1 flow per join. A crash plus rejoin is 2, because conntrack keeps a UDP flow for about 120 s.
- Two friends behind one home router share an address. If that ever bites, raise `ct count over 3` to 5 and
  re-apply.
- The bot reconnecting from iris-home is 1 flow, so it fits. You can also exempt the home LAN (step 3).

## Apply (as root on the CT; `T` = the ssh line from deploy_temple_server.sh)
1. **Look first:** run `$T 'head -5 /etc/nftables.conf; nft list tables'`. Expect `flush ruleset` at the top and your
   `inet filter` table. If `temple_limits` is already listed, it's already applied.
2. **Copy, check, apply live** (this adds the table without touching the existing rules):
   `scp -i ~/.ssh/id_ed25519_temple -o IdentitiesOnly=yes ct/nft_temple_limits.nft root@$TEMPLE_HOST:/etc/nftables-temple-limits.nft`
   `$T 'nft -c -f /etc/nftables-temple-limits.nft && nft -f /etc/nftables-temple-limits.nft && nft list table inet temple_limits | head -20'`
3. **(Optional) exempt the home LAN.** The address goes ONLY on the CT, never in the repo. Take the /22 from the
   `[access] home_nets` value in the CT's server.cfg, or from ~/.iris_private.env:
   `$T "echo 'add element inet temple_limits exempt4 { <LAN-CIDR> }' > /etc/nftables-temple-exempt.nft && nft -f /etc/nftables-temple-exempt.nft"`
4. **Verify:**
   - `vr_temple status`: my bot is still in.
   - Zeke (or `vr.sh safe`) can still join.
   - `$T 'nft list counters table inet temple_limits'` should show 0 drops (or a few) under normal play.
5. **Persist across reboots:** append the include lines to the END of `/etc/nftables.conf`, AFTER its own tables:
   `$T 'printf "include \"/etc/nftables-temple-limits.nft\"\n" >> /etc/nftables.conf'`
   (plus `include "/etc/nftables-temple-exempt.nft"` if you did step 3). Then run
   `$T 'nft -c -f /etc/nftables.conf && systemctl restart nftables && nft list tables'`. That reloads the WHOLE
   ruleset, so re-run step 4 afterwards.

## Rollback (instant, no restart of the game)
`$T 'nft delete table inet temple_limits'`. Then remove the `include` line(s) from `/etc/nftables.conf` (`sed -i '/nftables-temple-/d' /etc/nftables.conf`).
