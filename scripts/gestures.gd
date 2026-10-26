extends Node
## HAND GESTURES (Zeke 10-26: "a gestures system — hand poses → actions"; research gestures_menus_mocap §2). VRChat's eight
## standard gestures read from Touch (grip = middle/ring/pinky, trigger = index, any thumb sensor = thumb), with hysteresis +
## a dwell so capacitive flicker never shows. The DISPLAYED gesture drives my avatar's fingers (canned five-finger poses —
## Touch can't move fingers separately, so a peace sign / rock-on / finger gun need presets) and rides the pose packet so
## everyone sees it. Actions (emotes etc.) are deliberately NOT bound yet — asked Zeke what each should do.
##   0 Neutral · 1 Fist · 2 HandOpen · 3 FingerPoint · 4 Victory · 5 RockNRoll · 6 HandGun · 7 ThumbsUp

const NAMES := ["Neutral", "Fist", "HandOpen", "FingerPoint", "Victory", "RockNRoll", "HandGun", "ThumbsUp"]
const DWELL_S := 0.15                  ## (> the thumb UP debounce 80 ms + a brush — measured: a 40 ms brush showed a Fist at 0.1)
const THUMB_UP_S := 0.08
const INDEX_OFF_S := 0.06

var rig: Node3D
var shown := [0, 0]                   ## the displayed gesture per hand (0 left, 1 right)
var _grip_dn := [false, false]
var _idx := [0, 0]                    ## 0 off · 1 touching · 2 pulling
var _idx_off_t := [0.0, 0.0]
var _thumb_dn := [false, false]
var _thumb_up_t := [0.0, 0.0]
var _cand := [0, 0]
var _cand_t := [0.0, 0.0]
var test_state = null                 ## tests: [{grip, trigger, trigger_touch, thumb_down}, {…}]

static func classify(grip_dn: bool, idx: int, thumb_dn: bool) -> int:
	# VRChat's Touch chart (docs.vrchat.com/docs/touch); unlisted cells → Neutral
	if grip_dn and idx == 2 and thumb_dn: return 1                  # Fist
	if not grip_dn and idx == 0 and not thumb_dn: return 2          # HandOpen
	if grip_dn and idx == 0 and thumb_dn: return 3                  # FingerPoint
	if grip_dn and idx >= 1 and not thumb_dn: return 7              # ThumbsUp
	if not grip_dn and idx == 0 and thumb_dn: return 4              # Victory
	if grip_dn and idx == 0 and not thumb_dn: return 6              # HandGun
	if not grip_dn and idx == 2 and thumb_dn: return 5              # RockNRoll
	if grip_dn and idx == 1 and thumb_dn: return 1                  # (resting index on a closed hand = a fist)
	return 0

func _physics_process(delta: float) -> void:
	if rig == null: return
	for i in 2:
		var st: Dictionary = (test_state[i] if test_state != null else rig.input_state(i))
		if st.is_empty() or not bool(st.get("tracked", true)): continue
		var g := float(st.get("grip", 0.0)); var t := float(st.get("trigger", 0.0))
		# grip: DOWN > 0.80, UP < 0.60 (the pickup's own band — a fist and a grab never disagree)
		if g > 0.8: _grip_dn[i] = true
		elif g < 0.6: _grip_dn[i] = false
		# index: PULL > 0.75 (leave < 0.55); ON = touching; OFF only after 60 ms of no touch
		var touch: bool = bool(st.get("trigger_touch", false)) or t > 0.05
		if _idx[i] == 2:
			if t < 0.55: _idx[i] = 1 if touch else 0
		elif t > 0.75: _idx[i] = 2
		elif touch: _idx[i] = 1; _idx_off_t[i] = 0.0
		else:
			_idx_off_t[i] += delta
			if _idx_off_t[i] >= INDEX_OFF_S: _idx[i] = 0
		# thumb: DOWN at once, UP only after 80 ms (the sensors flicker as the thumb slides between stick / buttons / rest)
		if bool(st.get("thumb_down", false)): _thumb_dn[i] = true; _thumb_up_t[i] = 0.0
		else:
			_thumb_up_t[i] += delta
			if _thumb_up_t[i] >= THUMB_UP_S: _thumb_dn[i] = false
		var c := classify(_grip_dn[i], _idx[i], _thumb_dn[i])
		if c != _cand[i]: _cand[i] = c; _cand_t[i] = 0.0
		else: _cand_t[i] += delta
		if _cand_t[i] >= DWELL_S and shown[i] != c: shown[i] = c
	var ob = rig.get("own_body")
	if ob and "gesture" in ob: ob.gesture = shown.duplicate()
