class_name AvatarBodyList
## Avatars this player can wear.
##  - bundled (shared with everyone, licence-clean): res://avatars/<id>/<id>.vrm
##  - PRIVATE "bring your own" (bought avatars — never shipped, never sent to other players):
##    GLB/VRM files in user://avatars_private/ or <exe dir>/MyAvatars/ ⇒ ids "my:<file stem>".
##    Wearing one: YOU see it; everyone else sees your profile.avatar_public (a bundled id).
static var _ids: PackedStringArray = []

static func ids() -> PackedStringArray:
	if _ids.is_empty():
		for d in DirAccess.get_directories_at("res://avatars"):
			if ResourceLoader.exists("res://avatars/%s/%s.vrm" % [d, d]): _ids.append(d)
	return _ids

static func private_dirs() -> PackedStringArray:
	return PackedStringArray([ProjectSettings.globalize_path("user://avatars_private"),
		OS.get_executable_path().get_base_dir().path_join("MyAvatars")])

static func private_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for d in private_dirs():
		if not DirAccess.dir_exists_absolute(d): continue
		for f in DirAccess.get_files_at(d):
			var e := f.get_extension().to_lower()
			if e in ["glb", "vrm", "gltf"]: out.append("my:" + f.get_basename())
	return out

static func private_path(id: String) -> String:
	var stem := id.trim_prefix("my:")
	for d in private_dirs():
		for e in ["glb", "vrm", "gltf"]:
			var p := d.path_join(stem + "." + e)
			if FileAccess.file_exists(p): return p
	return ""

static func is_private(id: String) -> bool:
	return id.begins_with("my:")

## What OTHER players should see for my current choice.
static func public_for(id: String, fallback: String) -> String:
	return fallback if is_private(id) else id
