#!/bin/bash
# COMPILE every game script (the bot/server never load rig_xr.gd / player_flat.gd — a parse error there hid for hours, 10-23)
# (11-01: + subfolders — scripts/kit/*.gd hid a parse error from this check)
cd ${VR_PROJECT:-/data/projects/vr_iris/project}
{ echo 'extends SceneTree'; echo 'func _initialize() -> void:'; echo '	var bad := 0'
  for f in $(find scripts -name '*.gd' | sort); do echo "	if not (load(\"res://$f\") as Script).can_instantiate(): print(\"CC FAIL $f\"); bad += 1"; done
  echo '	print("CC done, failures: ", bad)'; echo '	quit()'; } > _cc.gd
timeout 60 ~/.local/bin/godot --headless --path . -s _cc.gd 2>&1 | grep "CC \|SCRIPT ERROR\|Parse Error" -A1 | grep -v "^--$"
rm -f _cc.gd
