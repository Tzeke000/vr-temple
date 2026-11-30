extends Node
## THE GAME, AS THE #191 CLIENT SEES IT (hubapp-1128). The shared updater (scripts/updater/updater.gd, the SAME file the game
## runs) reads /root/Settings (invite + name) and /root/Net (pinned-cert DTLS). The launcher has neither game autoload, so
## this script is registered under both names. Read-only on the game's files: invite.txt / join.txt beside the exe (what
## net.gd reads) and the game's user://settings.cfg (the sibling app_userdata/LUMEN folder).
const Brand := preload("res://scripts/brand.gd")
const CERT_PATH := "res://net/temple_server.crt"   ## = net.gd CERT_PATH / TLS_NAME (client_guard_unit checks they match)
const TLS_NAME := "iris-temple"

static func install_dir() -> String:
	return OS.get_executable_path().get_base_dir()

static func game_cfg_path() -> String:
	return OS.get_user_data_dir().get_base_dir().path_join(Brand.USERDATA_DIR).path_join("settings.cfg")

static func game_cfg() -> ConfigFile:
	var c := ConfigFile.new()
	c.load(game_cfg_path())
	return c

static func _beside(f: String) -> String:
	var p := install_dir().path_join(f)
	return FileAccess.get_file_as_string(p).strip_edges().get_slice("\n", 0).strip_edges() if FileAccess.file_exists(p) else ""

## Settings stand-in. [update] = the launcher's own user://client.cfg (its Settings toggle); the invite key + temple address beside
## the exe win over the game's saved ones (net.gd does the same); anything else = the game's settings.cfg. null = unset.
func get_value(section: String, key: String) -> Variant:
	if section == "update":
		var c := ConfigFile.new(); c.load("user://client.cfg"); return c.get_value(section, key, null)
	if section == "net" and key == "join_code" and _beside("invite.txt") != "": return _beside("invite.txt")
	var t := temple()
	if section == "net" and key in ["address", "port"] and t.size() == 2: return t[0] if key == "address" else t[1]
	return game_cfg().get_value(section, key, null)

## the temple's HOST:PORT: --temple=H:P (tests) > join.txt beside the exe > the game's saved address
func temple() -> Array:
	var j := ""
	for a in OS.get_cmdline_user_args() + OS.get_cmdline_args():
		if a.begins_with("--temple="): j = a.get_slice("=", 1)
	if j == "": j = _beside("join.txt")
	if j == "": j = "%s:%d" % [str(game_cfg().get_value("net", "address", "")), int(game_cfg().get_value("net", "port", 7777))]
	var host := j.get_slice(":", 0)
	return [host, int(j.get_slice(":", 1)) if j.count(":") == 1 else 7777] if host != "" else []

## Net stand-in
func _secure_client(peer: ENetMultiplayerPeer) -> int:
	if not ResourceLoader.exists(CERT_PATH): return ERR_UNAUTHORIZED
	return peer.host.dtls_client_setup(TLS_NAME, TLSOptions.client(load(CERT_PATH)))
