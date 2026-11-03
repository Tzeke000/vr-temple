extends SceneTree
## PRIVATE NETWORK unit suite (friends2-1103, scripts/net.gd tunnel_*): the installer made this PC's WireGuard key and wrote
## tunnel.txt next to the game; until the temple has let us in through it once, an unreachable server reads "waiting for Zeke
## to approve your key" (not a bare "couldn't reach the server"); after that, "the temple isn't answering".
##   godot --headless --path <project> -s <harness>/unit/tunnel_unit.gd
var fails := 0
func t(name: String, ok: bool, detail := "") -> void:
	print(("PASS " if ok else "FAIL ") + name + (("  — " + detail) if detail != "" else "")); if not ok: fails += 1

func _init() -> void:
	await process_frame
	var N = load("res://scripts/net.gd")
	# a well-formed public key, built here (base64 of 32 fixed bytes — not anybody's key)
	var pub := Marshalls.raw_to_base64(PackedByteArray([7, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31]))
	t("T1 tunnel.txt as the installer writes it (CRLF) → the public key", N.read_tunnel("tunnel=iris\r\npubkey=%s\r\n" % pub) == pub)
	t("T2 junk / a truncated or non-key pubkey → none", N.read_tunnel("") == "" and N.read_tunnel("pubkey=abc") == "" and N.read_tunnel("pubkey=" + pub.left(40)) == ""
		and N.read_tunnel("pubkey=" + pub.replace("=", "")) == "")
	t("T3 no tunnel → the old wording", N.unreachable_text("", "") == "couldn't reach the server")
	var w: String = N.unreachable_text(pub, "")
	t("T4 a tunnel never let in → 'waiting for Zeke to approve your key', names the desktop file and the code's first characters",
		w.begins_with("waiting for Zeke to approve your key") and N.CODE_FILE in w and pub.left(6) in w, w)
	t("T5 once welcomed through THIS key → 'the temple isn't answering' instead", "isn't answering" in N.unreachable_text(pub, N.tunnel_tag(pub)))
	var pub2 := Marshalls.raw_to_base64(PackedByteArray(range(32)))
	t("T6 a NEW key (Setup re-made it after the tunnel was removed) → waiting for approval again", N.unreachable_text(pub2, N.tunnel_tag(pub)).begins_with("waiting"))
	t("T7 the saved tag isn't the key itself (settings.cfg goes into bug reports)", not (N.tunnel_tag(pub) in pub) and N.tunnel_tag(pub).length() == 16)
	print("%s: %d failure(s)" % ["tunnel_unit", fails])
	quit(1 if fails else 0)
