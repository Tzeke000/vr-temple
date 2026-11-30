class_name MeshTangents
## THE ONE WAY TO CALL SurfaceTool.generate_tangents() (bootuv-1125). Godot prints
##   ERROR: UVs are required to generate tangents. at: generate_tangents (scene/resources/surface_tool.cpp)
## when the tool holds NO UVs — and a tool that got NOTHING appended (an empty parts list) has no format at all, so it hits
## the same error. 9A booted with two of those lines on the server AND every client (boot_clean BC1–3 red). This helper
## skips empty / UV-less / normal-less surfaces (nothing to tangent-space map: the mesh needs no tangents) and logs the
## site ONCE per boot as a plain line (not an ERROR), so the next empty builder is findable without failing the boot.
## GUARD: harness unit/mesh_tangents_guard_unit.gd rejects any bare `.generate_tangents()` under scripts/ but this file.

static var _logged := {}

## true ⇒ tangents generated; false ⇒ skipped (empty or no UVs/normals). `site` names the caller in the skip log.
static func gen(st: SurfaceTool, site: String) -> bool:
	var why := skip_reason(st)
	if why != "":
		if not _logged.has(site):
			_logged[site] = true
			print("[meshtan] skip site=%s (%s)" % [site, why])
		return false
	st.generate_tangents()
	return true

## "" when generate_tangents() is safe; else why not. (commit_to_arrays copies — boot-time builders only, fine)
static func skip_reason(st: SurfaceTool) -> String:
	var a := st.commit_to_arrays()
	var v = a[Mesh.ARRAY_VERTEX]
	if v == null or (v as PackedVector3Array).is_empty(): return "empty"
	if a[Mesh.ARRAY_TEX_UV] == null: return "no UVs"
	if a[Mesh.ARRAY_NORMAL] == null: return "no normals"
	return ""
