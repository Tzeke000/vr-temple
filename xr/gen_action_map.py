#!/usr/bin/env python3
"""gen_action_map.py — (re)write the controller profiles of project/openxr_action_map.tres from ONE table (10-25).

Why: Zeke plays Quest 3 over Air Link → SteamVR. SteamVR (OpenXR 1.0) offers /interaction_profiles/oculus/touch_controller;
an OpenXR 1.1 runtime (Meta Link, Monado) prefers the Quest-3-specific meta/touch_plus_controller (Godot name
meta/touch_controller_plus — it maps it to the 1.1 path or XR_META_touch_controller_plus). Every Touch-family profile gets
the SAME full set: trigger value/click/touch, squeeze value/click, thumbstick xy/click/touch, THUMBREST touch, A/B/X/Y
click+touch, menu, aim/grip/palm poses, haptics. Plus valve/index_controller (Index users + the Monado test harness).
Profiles not listed in TOUCH/INDEX (khr generic, pico4, hand_interaction_ext) are left exactly as they are.

usage: gen_action_map.py [path/to/openxr_action_map.tres]   (rewrites in place; prints a summary)
"""
import random
import re
import sys

PATH = sys.argv[1] if len(sys.argv) > 1 else "/data/projects/vr_iris/project/openxr_action_map.tres"

NEW_ACTIONS = [  # name, localized, type (0 bool, 1 float, 2 vec2, 3 pose, 4 haptic)
    ("thumbrest_touch", "Thumbrest touching", 0),
]

POSES = [("default_pose", "aim/pose"), ("aim_pose", "aim/pose"), ("grip_pose", "grip/pose"), ("palm_pose", "grip_surface/pose")]

def touch_like(extra_right=None):
    L, R = "/user/hand/left/input/", "/user/hand/right/input/"
    b = []
    for act, comp in POSES:
        b += [(act, L + comp), (act, R + comp)]
    b += [("menu_button", L + "menu/click")]
    b += [("ax_button", L + "x/click"), ("ax_button", R + "a/click"), ("ax_touch", L + "x/touch"), ("ax_touch", R + "a/touch"),
          ("by_button", L + "y/click"), ("by_button", R + "b/click"), ("by_touch", L + "y/touch"), ("by_touch", R + "b/touch")]
    for side in (L, R):
        b += [("trigger", side + "trigger/value"), ("trigger_click", side + "trigger/value"), ("trigger_touch", side + "trigger/touch"),
              ("grip", side + "squeeze/value"), ("grip_click", side + "squeeze/value"),
              ("primary", side + "thumbstick"), ("primary_click", side + "thumbstick/click"), ("primary_touch", side + "thumbstick/touch"),
              ("thumbrest_touch", side + "thumbrest/touch")]
    b += [("haptic", "/user/hand/left/output/haptic"), ("haptic", "/user/hand/right/output/haptic")]
    return b

def index():
    L, R = "/user/hand/left/input/", "/user/hand/right/input/"
    b = []
    for act, comp in POSES:
        b += [(act, L + comp), (act, R + comp)]
    for side in (L, R):     # Index: A/B on both hands (left A/B play the X/Y roles), no menu button (B is the usual menu)
        b += [("ax_button", side + "a/click"), ("ax_touch", side + "a/touch"), ("by_button", side + "b/click"), ("by_touch", side + "b/touch"),
              ("trigger", side + "trigger/value"), ("trigger_click", side + "trigger/click"), ("trigger_touch", side + "trigger/touch"),
              ("grip", side + "squeeze/value"), ("grip_click", side + "squeeze/value"), ("grip_force", side + "squeeze/force"),
              ("primary", side + "thumbstick"), ("primary_click", side + "thumbstick/click"), ("primary_touch", side + "thumbstick/touch"),
              ("secondary", side + "trackpad"), ("secondary_click", side + "trackpad/force"), ("secondary_touch", side + "trackpad/touch"),
              ("thumbrest_touch", side + "trackpad/touch")]
    b += [("haptic", "/user/hand/left/output/haptic"), ("haptic", "/user/hand/right/output/haptic")]
    return b

ROLES = ["left_foot", "right_foot", "left_shoulder", "right_shoulder", "left_elbow", "right_elbow", "left_knee", "right_knee",
         "waist", "chest", "camera", "keyboard", "left_wrist", "right_wrist", "left_ankle", "right_ankle"]

def trackers():
    """FBT (10-26, Zeke: SlimeTora/HaritoraX → SteamVR trackers). Without THIS profile no tracker ever got a pose:
    the action had the /user/vive_tracker_htcx/role/* top-level paths but nothing bound them (research gestures_menus_mocap §3.2).
    IO paths = Godot's modules/openxr/extensions/openxr_htc_vive_tracker_extension.cpp."""
    b = []
    for r in ROLES:
        base = "/user/vive_tracker_htcx/role/" + r
        b += [("default_pose", base + "/input/grip/pose"), ("haptic", base + "/output/haptic")]
    return b

PROFILES = {
    "/interaction_profiles/oculus/touch_controller": touch_like(),          # SteamVR / any 1.0 runtime, Quest 1/2/3
    "/interaction_profiles/meta/touch_controller_plus": touch_like(),       # Quest 3 / 3S (XR_META_touch_controller_plus or 1.1)
    "/interaction_profiles/meta/touch_pro_controller": touch_like(),        # Quest Pro controllers (1.1 / XR_FB_touch_controller_pro)
    "/interaction_profiles/meta/touch_controller_quest_2": touch_like(),    # 1.1 split of the old touch profile
    "/interaction_profiles/valve/index_controller": index(),
    "/interaction_profiles/htc/vive_tracker_htcx": trackers(),
}

def rid(prefix, used):
    while True:
        s = prefix + "_" + "".join(random.choice("abcdefghijklmnopqrstuvwxyz0123456789") for _ in range(5))
        if s not in used:
            used.add(s)
            return s

def main():
    t = open(PATH).read()
    used = set(re.findall(r'id="(\w+)"', t))
    head, rest = t.split("\n\n", 1)
    blocks = [b for b in rest.split("\n\n") if b.strip()]
    # parse
    actions, others = {}, []
    act_blocks, bind_blocks, prof_blocks, set_block, res_block = [], {}, [], None, None
    for b in blocks:
        m = re.match(r'\[sub_resource type="(\w+)" id="(\w+)"\]', b)
        if not m:
            res_block = b
            continue
        typ, i = m.groups()
        if typ == "OpenXRAction":
            actions[re.search(r'resource_name = "(.*?)"', b).group(1)] = i
            act_blocks.append(b)
        elif typ == "OpenXRActionSet":
            set_block = b
        elif typ == "OpenXRIPBinding":
            bind_blocks[i] = b
        elif typ == "OpenXRInteractionProfile":
            prof_blocks.append(b)
        else:
            others.append(b)
    # new actions
    for name, loc, typ in NEW_ACTIONS:
        if name in actions:
            continue
        i = rid("OpenXRAction", used)
        actions[name] = i
        act_blocks.append('[sub_resource type="OpenXRAction" id="%s"]\nresource_name = "%s"\nlocalized_name = "%s"\naction_type = %d\n'
                          'toplevel_paths = PackedStringArray("/user/hand/left", "/user/hand/right")' % (i, name, loc, typ))
        set_block = re.sub(r'(actions = \[.*)\]', lambda mm: mm.group(1) + ', SubResource("%s")]' % i, set_block)
    # keep untouched profiles (and their bindings)
    keep_profiles, keep_binds = [], []
    for b in prof_blocks:
        path = re.search(r'interaction_profile_path = "(.*?)"', b).group(1)
        if path in PROFILES:
            continue
        keep_profiles.append(b)
        keep_binds += re.findall(r'SubResource\("(OpenXRIPBinding_\w+)"\)', b)
    out_binds = [bind_blocks[i] for i in keep_binds]
    new_profiles = []
    for path, binds in PROFILES.items():
        ids = []
        for act, bp in binds:
            i = rid("OpenXRIPBinding", used)
            ids.append(i)
            out_binds.append('[sub_resource type="OpenXRIPBinding" id="%s"]\naction = SubResource("%s")\nbinding_path = "%s"' % (i, actions[act], bp))
        pi = rid("OpenXRInteractionProfile", used)
        new_profiles.append('[sub_resource type="OpenXRInteractionProfile" id="%s"]\ninteraction_profile_path = "%s"\nbindings = [%s]'
                            % (pi, path, ", ".join('SubResource("%s")' % i for i in ids)))
    profiles = keep_profiles + new_profiles
    pids = [re.match(r'\[sub_resource type="OpenXRInteractionProfile" id="(\w+)"\]', b).group(1) for b in profiles]
    res_block = re.sub(r'interaction_profiles = \[.*\]', "interaction_profiles = [%s]" % ", ".join('SubResource("%s")' % i for i in pids), res_block)
    body = act_blocks + [set_block] + out_binds + profiles + others + [res_block]
    head = re.sub(r'load_steps=\d+ ', '', head)
    open(PATH, "w").write(head + "\n\n" + "\n\n".join(b.strip("\n") for b in body) + "\n")
    print("actions:", len(actions), "| profiles:")
    for b in profiles:
        p = re.search(r'interaction_profile_path = "(.*?)"', b).group(1)
        print("  %-55s %d bindings" % (p, b.count("SubResource(")))

if __name__ == "__main__":
    main()
