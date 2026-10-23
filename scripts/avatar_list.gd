class_name AvatarBodyList
## The avatars bundled in this build (res://avatars/<id>/<id>.vrm). Cached.
static var _ids: PackedStringArray = []
static func ids() -> PackedStringArray:
	if _ids.is_empty():
		for d in DirAccess.get_directories_at("res://avatars"):
			if ResourceLoader.exists("res://avatars/%s/%s.vrm" % [d, d]): _ids.append(d)
	return _ids
