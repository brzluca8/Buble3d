extends Node
## Character Animation Controller for Lerik. Presentation only: it never reads or changes the save.
##
## Layers, evaluated every frame and written to the rigid-part rig (lerik_pose.gd):
##   1. base state     IDLE (breathing, looking around), WATCH (ready stance, eyes on the dice),
##                     RUN (stride cycle locked to distance travelled, lean, final jump)
##   2. one-shot clip  keyframed poses authored as data in CLIPS (landing, joy, comic reactions,
##                     idle fidgets), blended in and out; can be interrupted at any time
##   3. secondary      damped springs on ears, tail and the bandana point, driven by the real
##                     acceleration of the body, so every jump and stop moves them naturally
##   4. face           automatic blinking (sometimes a double blink)
## This is not skeletal animation: Lerik's model has no skeleton. A skinned model with the same
## part names can replace it; the clip data then becomes the reference for authored animations.
signal clip_finished(name: String)
enum State { IDLE, WATCH, RUN }
const BASE_LIFT := 0.02
## Run leg swing (rad). One step covers 0.45 m on the board; with the hip at 0.34 m (x1.2 scale) a
## swing of ±0.62 sweeps the foot ~0.48 m, so the feet keep pace with the ground (no skating).
const LEG_SWING := 0.62
## Watch-the-dice ready bounce: a calm 1 Hz sway (no continuous trembling).
const WATCH_BOUNCE := 6.3
## Clips: name -> [duration, [[time, pose], ...]]. Missing joints are neutral. Times are seconds.
const CLIPS := {
	"land": [0.5, [
		[0.0, {"squash": 0.22, "leg_l": 0.32, "leg_r": 0.32, "raise_l": 0.45, "raise_r": 0.45, "head_pitch": 0.2, "lean": 0.1, "lid": 0.4, "ear_back": 0.2}],
		[0.09, {"squash": 0.1, "leg_l": 0.14, "leg_r": 0.14, "raise_l": 0.65, "raise_r": 0.65, "lid": 0.2}],
		[0.2, {"squash": -0.07, "lift": 0.18, "raise_l": 1.25, "raise_r": 1.25, "arm_l": -0.3, "arm_r": -0.3, "head_pitch": -0.16, "leg_l": -0.22, "leg_r": -0.22, "mouth_open": 0.6, "brow_l": 0.5, "brow_r": 0.5, "ear_back": -0.2}],
		[0.33, {"squash": 0.0, "lift": 0.22, "raise_l": 1.45, "raise_r": 1.45, "head_pitch": -0.18, "mouth_open": 0.7, "brow_l": 0.5, "brow_r": 0.5}],
		[0.43, {"squash": 0.08, "lift": 0.0, "raise_l": 0.4, "raise_r": 0.4, "mouth_open": 0.3}],
		[0.5, {}]]],
	"land_big": [0.9, [
		[0.0, {"squash": 0.26, "leg_l": 0.38, "leg_r": 0.38, "raise_l": 0.5, "raise_r": 0.5, "head_pitch": 0.22, "lean": 0.12, "lid": 0.5}],
		[0.12, {"squash": 0.15, "leg_l": 0.28, "leg_r": 0.28, "head_pitch": 0.08, "eye_wide": 0.6, "brow_l": 0.6, "brow_r": 0.6}],
		[0.3, {"squash": -0.1, "lift": 0.44, "twist": 3.14, "raise_l": 2.4, "raise_r": 2.4, "leg_l": -0.5, "leg_r": -0.5, "ear_back": -0.35, "head_pitch": -0.24, "mouth_open": 1.0, "eye_wide": 1.0, "brow_l": 1.0, "brow_r": 1.0}],
		[0.5, {"squash": -0.04, "lift": 0.5, "twist": 6.283, "raise_l": 2.6, "raise_r": 2.6, "leg_l": -0.4, "leg_r": -0.4, "head_pitch": -0.28, "mouth_open": 1.0, "eye_wide": 1.0, "brow_l": 1.0, "brow_r": 1.0, "ear_back": -0.3}],
		[0.62, {"squash": 0.17, "lift": 0.0, "twist": 6.283, "raise_l": 1.0, "raise_r": 2.4, "arm_r": -0.6, "leg_l": 0.3, "leg_r": 0.3, "mouth_open": 0.8, "eye_wide": 0.6, "brow_l": 0.7, "brow_r": 0.7}],
		[0.76, {"squash": -0.03, "lift": 0.05, "twist": 6.283, "raise_r": 2.7, "arm_r": -0.9, "head_pitch": -0.14, "mouth_open": 0.7, "brow_l": 0.6, "brow_r": 0.6, "lid": 0.3}],
		[0.9, {"twist": 6.283}]]],
	"pass_cheer": [0.42, [
		[0.0, {}], [0.12, {"raise_l": 1.6, "raise_r": 1.6, "head_pitch": -0.2, "ear_back": -0.2, "mouth_open": 0.7, "brow_l": 0.6, "brow_r": 0.6}],
		[0.3, {"raise_l": 1.4, "raise_r": 1.4, "mouth_open": 0.5, "brow_l": 0.4, "brow_r": 0.4}], [0.42, {}]]],
	"wow": [0.38, [
		[0.0, {}], [0.08, {"squash": 0.1, "leg_l": 0.2, "leg_r": 0.2, "eye_wide": 0.6}],
		[0.2, {"lift": 0.18, "squash": -0.06, "raise_l": 2.0, "raise_r": 2.0, "head_pitch": -0.25, "ear_back": -0.3, "mouth_open": 0.9, "eye_wide": 1.0, "brow_l": 1.0, "brow_r": 1.0}],
		[0.32, {"squash": 0.06, "raise_l": 1.2, "raise_r": 1.2, "mouth_open": 0.6, "eye_wide": 0.5, "brow_l": 0.6, "brow_r": 0.6}], [0.38, {}]]],
	"hmm": [0.4, [
		[0.0, {}], [0.15, {"head_roll": 0.3, "head_yaw": 0.15, "raise_r": 2.6, "arm_r": -0.1, "cross_r": 0.7, "reach_r": 0.2, "ear_r": 0.3, "brow_l": 0.6, "brow_r": -0.4, "look_x": 0.5, "look_y": 0.6}],
		[0.3, {"head_roll": 0.28, "raise_r": 2.6, "arm_r": -0.1, "cross_r": 0.7, "reach_r": 0.2, "ear_r": 0.25, "brow_l": 0.6, "brow_r": -0.4, "look_x": 0.5, "look_y": 0.6}], [0.4, {}]]],
	"nod": [0.3, [[0.0, {}], [0.1, {"head_pitch": 0.25, "lid": 0.4, "mouth_open": 0.2}], [0.2, {"head_pitch": -0.05, "mouth_open": 0.3}], [0.3, {}]]],
	"surprise": [0.8, [
		[0.0, {}], [0.07, {"lift": 0.15, "shift_z": -0.08, "squash": -0.12, "raise_l": 2.0, "raise_r": 2.0, "arm_l": -0.4, "arm_r": -0.4, "ear_back": -0.45, "head_pitch": -0.3, "eye_wide": 1.0, "mouth_open": 1.0, "brow_l": 1.0, "brow_r": 1.0}],
		[0.2, {"lift": 0.11, "shift_z": -0.1, "raise_l": 1.9, "raise_r": 1.9, "arm_l": -0.4, "arm_r": -0.4, "ear_back": -0.45, "head_pitch": -0.24, "eye_wide": 1.0, "mouth_open": 0.9, "brow_l": 1.0, "brow_r": 1.0}],
		[0.34, {"lift": 0.0, "squash": 0.08, "shift_z": -0.1, "raise_l": 1.1, "raise_r": 1.1, "eye_wide": 0.7, "mouth_open": 0.6, "brow_l": 0.8, "brow_r": 0.8}],
		[0.55, {"shift_z": -0.05, "head_roll": 0.1, "raise_l": 0.3, "raise_r": 0.3, "eye_wide": 0.3, "mouth_open": 0.3, "brow_l": 0.4, "brow_r": 0.4}], [0.8, {}]]],
	"confused": [1.0, [
		[0.0, {}], [0.18, {"head_roll": 0.36, "ear_l": 0.5, "ear_r": -0.2, "raise_r": 2.6, "arm_r": -0.1, "cross_r": 0.7, "reach_r": 0.2, "lean": -0.04, "roll": 0.06, "brow_l": 0.9, "brow_r": -0.5, "brow_tilt": -0.3, "look_x": -0.5, "look_y": 0.8, "mouth_open": 0.15}],
		[0.34, {"head_roll": 0.32, "ear_l": 0.5, "raise_r": 2.65, "arm_r": -0.15, "cross_r": 0.75, "reach_r": 0.2, "head_yaw": 0.12, "roll": 0.06, "brow_l": 0.9, "brow_r": -0.5, "look_x": 0.5, "look_y": 0.8, "mouth_open": 0.15}],
		[0.5, {"head_roll": 0.36, "ear_l": 0.5, "raise_r": 2.6, "arm_r": -0.1, "cross_r": 0.7, "reach_r": 0.2, "head_yaw": -0.1, "roll": 0.06, "brow_l": 0.9, "brow_r": -0.5, "look_x": -0.5, "look_y": 0.8, "mouth_open": 0.15}],
		[0.66, {"head_roll": 0.34, "ear_l": 0.45, "raise_r": 2.65, "arm_r": -0.15, "cross_r": 0.75, "reach_r": 0.2, "roll": 0.05, "brow_l": 0.9, "brow_r": -0.5, "look_y": 0.8, "mouth_open": 0.1}],
		[0.84, {"head_roll": 0.1, "raise_r": 0.4, "brow_l": 0.3}], [1.0, {}]]],
	"wobble": [1.0, [
		[0.0, {}], [0.1, {"roll": 0.22, "raise_l": 1.8, "raise_r": 0.3, "leg_r": -0.3, "shift_x": 0.05, "head_roll": -0.2, "eye_wide": 0.6, "mouth_open": 0.5, "brow_l": 0.6, "brow_r": 0.6}],
		[0.24, {"roll": -0.26, "raise_l": 0.3, "raise_r": 1.9, "leg_l": -0.3, "shift_x": -0.06, "head_roll": 0.25, "ear_l": 0.3, "eye_wide": 0.8, "mouth_open": 0.6, "brow_l": 0.8, "brow_r": 0.8}],
		[0.38, {"roll": 0.18, "raise_l": 1.6, "raise_r": 0.4, "leg_r": -0.25, "shift_x": 0.04, "head_roll": -0.15, "eye_wide": 0.6, "mouth_open": 0.5}],
		[0.52, {"roll": -0.1, "raise_l": 0.6, "raise_r": 1.2, "squash": 0.06, "mouth_open": 0.2}],
		[0.66, {"squash": 0.14, "lift": 0.0, "raise_l": 0.9, "raise_r": 0.9, "lid": 0.4}],
		[0.8, {"squash": -0.05, "lift": 0.08, "raise_l": 1.6, "raise_r": 0.2, "head_pitch": -0.15, "mouth_open": 0.6, "brow_l": 0.4, "brow_r": 0.4}], [1.0, {}]]],
	"look_around": [2.4, [
		[0.0, {}], [0.4, {"head_yaw": -0.7, "head_pitch": -0.06, "ear_l": -0.15, "twist": -0.12, "look_x": -0.8, "brow_l": 0.2}],
		[1.0, {"head_yaw": -0.66, "head_pitch": -0.05, "twist": -0.1, "look_x": -0.7, "brow_l": 0.2}],
		[1.45, {"head_yaw": 0.7, "head_pitch": -0.08, "ear_r": 0.15, "twist": 0.12, "look_x": 0.8, "brow_r": 0.2}],
		[2.0, {"head_yaw": 0.66, "twist": 0.1, "look_x": 0.7}], [2.4, {}]]],
	"goggles": [1.6, [
		[0.0, {}],
		[0.22, {"head_pitch": -0.18, "raise_l": 1.4, "raise_r": 1.4, "arm_l": -0.5, "arm_r": -0.5, "brow_l": 0.6, "brow_r": 0.6, "squash": -0.04}],
		[0.36, {"head_pitch": 0.38, "raise_l": 2.2, "raise_r": 2.2, "arm_l": -0.6, "arm_r": -0.6, "cross_l": 0.1, "cross_r": 0.1, "reach_l": 0.25, "reach_r": 0.25, "goggles": 1.0, "squash": 0.06, "blink": 1.0}],
		[0.55, {"raise_r": 2.9, "raise_l": 2.9, "arm_r": -0.7, "arm_l": -0.7, "cross_l": 0.1, "cross_r": 0.1, "reach_l": 0.5, "reach_r": 0.5, "goggles": 1.0, "head_pitch": 0.1}],
		[0.8, {"raise_r": 2.9, "raise_l": 2.9, "arm_r": -0.7, "arm_l": -0.7, "cross_l": 0.1, "cross_r": 0.1, "reach_l": 0.5, "reach_r": 0.5, "goggles": 1.0, "head_pitch": 0.08, "head_roll": 0.06, "mouth_open": 0.5, "brow_l": 0.5, "brow_r": 0.5}],
		[1.0, {"raise_l": 0.9, "raise_r": 1.6, "arm_r": -0.9, "goggles": 1.0, "mouth_open": 0.6, "brow_l": 0.4, "brow_r": 0.4, "squash": -0.03}],
		[1.2, {"head_pitch": -0.32, "raise_l": 0.6, "raise_r": 0.6, "goggles": 0.0, "lift": 0.04, "ear_back": -0.2}],
		[1.6, {}]]],
	"adjust_scarf": [1.1, [
		[0.0, {}],
		[0.22, {"raise_l": 1.8, "arm_l": -1.6, "cross_l": 0.6, "raise_r": 1.8, "arm_r": -1.6, "cross_r": 0.6, "head_pitch": 0.22, "lid": 0.5, "look_y": -0.8}],
		[0.42, {"raise_l": 1.9, "arm_l": -1.65, "cross_l": 0.65, "raise_r": 1.7, "arm_r": -1.55, "cross_r": 0.55, "head_pitch": 0.24, "lid": 0.5, "look_y": -0.8, "scarf": -0.35, "lift": 0.02}],
		[0.6, {"raise_l": 1.7, "arm_l": -1.55, "cross_l": 0.55, "raise_r": 1.9, "arm_r": -1.65, "cross_r": 0.65, "head_pitch": 0.24, "lid": 0.5, "look_y": -0.8, "scarf": 0.3, "squash": -0.04}],
		[0.8, {"raise_l": 0.35, "raise_r": 0.35, "arm_l": -0.35, "arm_r": -0.35, "head_pitch": -0.1, "mouth_open": 0.35, "brow_l": 0.3, "brow_r": 0.3, "squash": 0.04}], [1.1, {}]]],
	"stretch": [1.6, [
		[0.0, {}], [0.4, {"raise_l": 2.8, "raise_r": 2.8, "lean": -0.12, "squash": -0.08, "head_pitch": -0.35, "blink": 1.0, "mouth_open": 1.0, "brow_l": -0.3, "brow_r": -0.3}],
		[0.95, {"raise_l": 2.85, "raise_r": 2.85, "lean": -0.14, "squash": -0.09, "head_pitch": -0.38, "blink": 1.0, "mouth_open": 0.9}],
		[1.25, {"raise_l": 0.4, "raise_r": 0.4, "squash": 0.04, "lid": 0.4}], [1.6, {}]]],
}
## Facial expressions (pose keys of the face only), for presentation code and the showcase.
const EXPRESSIONS := {
	"neutral": {},
	"happy": {"mouth_open": 0.55, "brow_l": 0.35, "brow_r": 0.35, "lid": 0.15},
	"surprised": {"eye_wide": 1.0, "mouth_open": 0.95, "brow_l": 1.0, "brow_r": 1.0, "ear_back": -0.3},
	"confused": {"brow_l": 0.9, "brow_r": -0.5, "brow_tilt": -0.3, "look_x": -0.5, "look_y": 0.8, "mouth_open": 0.12},
	"focus": {"brow_tilt": 0.55, "brow_l": -0.25, "brow_r": -0.25, "lid": 0.35},
}
const IDLE_CLIPS := ["look_around", "goggles", "adjust_scarf", "stretch"]

var pawn: Node3D
var rig: Node3D
var shade: Node3D
var state := State.IDLE
var age := 0.0
var clip := ""
var clip_time := 0.0
var clip_weight := 0.0
var clip_speed := 1.0
var watch_target := Vector3.ZERO
var run_step := 0.0
var run_origin := 0.0
var run_steps := 1
var run_bank := 0.0
var run_cycles := 1.0
var idle_timer := 6.0
var blink_timer := 2.0
var blink := 0.0
var double_blink := false
var reduced := false
## Optional lantern in the right glove (hidden in normal play; showcase / special moments).
var lantern := false
var intensity := 1.0
var rng := RandomNumberGenerator.new()
# Secondary motion: value and velocity per channel.
var spring := {"ear_l": Vector2.ZERO, "ear_r": Vector2.ZERO,
	"ear_back": Vector2.ZERO, "tail_pitch": Vector2.ZERO, "tail_yaw": Vector2.ZERO, "scarf": Vector2.ZERO}
var last_world := Vector3.ZERO
var last_velocity := Vector3.ZERO
var has_history := false
var last_pose: Dictionary = {}
# Etapa 4.3: state changes cross-fade from the last base pose instead of snapping; the bank angle
# and the measured acceleration are low-pass filtered so curves and frame hitches do not jitter.
const STATE_FADE := 0.22
var base_pose: Dictionary = {}
var state_from: Dictionary = {}
var state_age := 1.0
var smooth_bank := 0.0
var smooth_accel := Vector3.ZERO


func setup(owner_pawn: Node3D, body: Node3D, shadow: Node3D) -> void:
	pawn = owner_pawn
	rig = body
	shade = shadow
	rng.randomize()
	set_process(true)


# ---- Commands from the game -------------------------------------------------------------------

func _enter(next: State) -> void:
	if next != state and not base_pose.is_empty():
		state_from = base_pose.duplicate()
		state_age = 0.0
	state = next


func watch_dice(target: Vector3) -> void:
	_enter(State.WATCH)
	watch_target = target
	idle_timer = 8.0


## Short reaction while the dice settle, chosen from the confirmed sum.
func react_to_dice(total: int) -> void:
	play("wow" if total >= 10 else ("hmm" if total <= 3 else "nod"))


func start_run(origin: float, steps: int, tile_length: float) -> void:
	_enter(State.RUN)
	run_origin = origin
	run_steps = maxi(1,steps)
	run_step = origin
	# Two footfalls per stride; a stride covers about 0.9 m, so the feet keep pace with the ground.
	run_cycles = tile_length/0.9
	if clip in ["nod", "hmm"]:
		stop_clip()


func drive_run(step: float, bank: float) -> void:
	run_step = step
	run_bank = bank


func cheer_pass() -> void:
	play("pass_cheer")


## Landing on the final tile. `kind` is "normal", "big" (rare reward) or "empty" (START, no reward).
## `total` lets the dice result trigger an occasional comic reaction.
func land(kind := "normal", total := 7) -> void:
	_enter(State.IDLE)
	idle_timer = 5.0 + rng.randf()*4.0
	var comic := ""
	if total == 2:
		comic = "confused"
	elif total == 12:
		comic = "surprise"
	elif kind != "big" and rng.randf() < 0.12:
		comic = "wobble"
	if comic != "" and not reduced:
		play(comic)
	else:
		play("land_big" if kind == "big" else "land")


func play(name: String, speed := 1.0) -> void:
	if not CLIPS.has(name):
		return
	clip = name
	clip_time = 0.0
	clip_speed = speed*(1.6 if reduced else 1.0)


func stop_clip() -> void:
	if clip != "":
		var ended := clip
		clip = ""
		clip_weight = 0.0
		clip_finished.emit(ended)


## Jump straight to rest (Grăbește, profile switch, tests).
func settle() -> void:
	state = State.IDLE
	state_from = {}
	state_age = 1.0
	smooth_bank = 0.0
	smooth_accel = Vector3.ZERO
	stop_clip()
	for key: String in spring:
		spring[key] = Vector2.ZERO
	has_history = false
	# Polish: an interrupted blink never stays half-closed.
	blink = 0.0
	blink_timer = maxf(blink_timer,0.8)
	double_blink = false
	_write(_idle_pose())


func busy() -> bool:
	return clip != "" or state != State.IDLE


# ---- Evaluation -------------------------------------------------------------------------------

static func sample(name: String, time: float) -> Dictionary:
	return sample_keys(CLIPS[name][1],time)


## Interpolates a list of [time, pose] keys with ease-in-out between neighbours.
static func sample_keys(keys: Array, time: float) -> Dictionary:
	if time <= float(keys[0][0]):
		return (keys[0][1] as Dictionary).duplicate()
	for i in range(keys.size() - 1):
		var a: Array = keys[i]
		var b: Array = keys[i + 1]
		if time <= float(b[0]):
			var u := smoothstep(0.0,1.0,(time - float(a[0]))/maxf(0.0001,float(b[0]) - float(a[0])))
			return blend(a[1],b[1],u)
	return (keys[-1][1] as Dictionary).duplicate()


static func blend(a: Dictionary, b: Dictionary, w: float) -> Dictionary:
	var out := {}
	for key in a:
		out[key] = float(a[key])*(1.0 - w)
	for key in b:
		out[key] = float(out.get(key,0.0)) + float(b[key])*w
	return out


func _idle_pose() -> Dictionary:
	var breath := sin(age*2.35)
	var look := sin(age*0.83)*smoothstep(0.12,0.88,sin(age*0.49))
	return {"lift": 0.004 + 0.012*breath, "lean": 0.012*breath, "twist": 0.02*look,
		"arm_l": -0.04*breath - 0.02, "arm_r": 0.04*breath - 0.02, "raise_l": 0.04, "raise_r": 0.04,
		"leg_l": 0.03*breath, "leg_r": -0.03*breath, "head_yaw": 0.25*look, "head_pitch": 0.01*(breath + 1.0),
		"head_roll": 0.004*breath, "ear_l": 0.04*sin(age*0.6), "ear_r": -0.04*sin(age*0.7 + 1.0),
		"look_x": 0.45*look, "mouth_open": 0.0, "brow_l": 0.05*breath, "brow_r": 0.05*breath}


func _watch_pose() -> Dictionary:
	var local := pawn.to_local(watch_target)
	var yaw := clampf(atan2(local.x,local.z),-1.1,1.1)
	var bounce := sin(age*WATCH_BOUNCE)
	return {"lift": 0.01 + 0.008*absf(bounce), "squash": 0.05 + 0.012*bounce, "lean": 0.1, "twist": yaw*0.35,
		"head_yaw": yaw*0.65, "head_pitch": 0.18, "raise_l": 0.35, "raise_r": 0.35, "arm_l": -0.55, "arm_r": -0.55,
		"leg_l": 0.25, "leg_r": 0.25, "ear_back": -0.15, "ear_l": 0.03*bounce, "ear_r": -0.03*bounce,
		"look_x": clampf(yaw*0.9,-1.0,1.0), "look_y": -0.55, "brow_tilt": 0.5, "brow_l": -0.2, "brow_r": -0.2, "lid": 0.3}


func _run_pose() -> Dictionary:
	var travelled := run_step - run_origin
	var final := float(run_steps)
	var phase := travelled*run_cycles
	var stride := sin(TAU*phase)
	var contact := absf(cos(TAU*phase))
	var pose := {"lift": 0.075*(1.0 - contact), "squash": 0.05*contact - 0.03, "lean": 0.17*intensity + 0.02,
		"roll": -smooth_bank*0.32, "twist": 0.06*stride, "arm_l": -stride*0.8, "arm_r": stride*0.8,
		"raise_l": 0.18, "raise_r": 0.18, "leg_l": stride*LEG_SWING, "leg_r": -stride*LEG_SWING,
		"head_pitch": -0.05 + 0.04*contact, "head_roll": -0.04*stride + smooth_bank*0.25, "head_yaw": smooth_bank*0.6,
		"ear_back": 0.12, "mouth_open": 0.3 + 0.1*contact, "look_x": clampf(smooth_bank*1.2,-1.0,1.0), "brow_l": 0.2, "brow_r": 0.2}
	# The last tile is a jump: short crouch, take-off, tucked flight, and the landing clip follows.
	var p := travelled - (final - 1.0)
	if p > 0.0:
		var jump := {}
		if p < 0.2:
			var c := p/0.2
			jump = {"squash": 0.16*c, "lift": -0.02*c, "leg_l": 0.35*c, "leg_r": 0.35*c, "raise_l": 0.3, "raise_r": 0.3,
				"arm_l": 0.5*c, "arm_r": 0.5*c, "lean": 0.24, "head_pitch": 0.15*c}
		else:
			var u := clampf((p - 0.2)/0.8,0.0,1.0)
			var arc := sin(PI*u)
			jump = {"lift": 0.42*arc*intensity + 0.02, "squash": -0.09*arc + 0.08*smoothstep(0.85,1.0,u), "lean": 0.1 - 0.15*arc,
				"leg_l": -0.55*arc, "leg_r": -0.35*arc, "raise_l": 0.4 + 1.2*arc, "raise_r": 0.4 + 1.2*arc,
				"arm_l": -0.6*arc, "arm_r": -0.6*arc, "head_pitch": -0.15*arc, "ear_back": 0.35*arc}
		pose = blend(pose,jump,smoothstep(0.0,0.12,p))
	return pose


func _process(delta: float) -> void:
	if rig == null:
		return
	delta = minf(delta,1.0/15.0)
	age += delta
	var pose: Dictionary
	smooth_bank = lerpf(smooth_bank,run_bank,1.0 - exp(-delta*9.0))
	match state:
		State.WATCH: pose = _watch_pose()
		State.RUN: pose = _run_pose()
		_: pose = _idle_pose()
	base_pose = pose
	if state_age < STATE_FADE and not state_from.is_empty():
		state_age += delta
		pose = blend(state_from,pose,smoothstep(0.0,1.0,state_age/STATE_FADE))
	if clip != "":
		clip_time += delta*clip_speed
		var length := float(CLIPS[clip][0])
		# Ease in and out over a share of the clip, so short clips still blend without a pop.
		var fade_in := clampf(clip_time/minf(0.12,length*0.25),0.0,1.0)
		var fade_out := clampf((length - clip_time)/minf(0.16,length*0.3),0.0,1.0)
		clip_weight = minf(fade_in,fade_out) if clip_time > 0.0 else 0.0
		var key_pose := sample(clip,clip_time)
		if key_pose.has("twist"):
			# Spins end on a full turn; wrap so fading out never unwinds them.
			key_pose = key_pose.duplicate()
			key_pose.twist = wrapf(float(key_pose.twist),-PI,PI)
		pose = blend(pose,key_pose,clip_weight)
		if clip_time >= length:
			stop_clip()
	elif state == State.IDLE:
		idle_timer -= delta
		if idle_timer <= 0.0 and not reduced:
			play(IDLE_CLIPS[rng.randi_range(0,IDLE_CLIPS.size() - 1)])
			idle_timer = 7.0 + rng.randf()*6.0
	_blink(delta)
	pose["blink"] = maxf(float(pose.get("blink",0.0)),blink)
	_secondary(delta,pose)
	pose["lift"] = float(pose.get("lift",0.0)) + BASE_LIFT
	if lantern:
		pose["lantern"] = 1.0
	_write(pose)


func _blink(delta: float) -> void:
	blink_timer -= delta
	if blink_timer <= 0.0:
		var t := -blink_timer
		blink = sin(PI*clampf(t/0.13,0.0,1.0))
		if t >= 0.13:
			blink = 0.0
			if double_blink:
				double_blink = false
				blink_timer = 0.12
			else:
				double_blink = rng.randf() < 0.2
				blink_timer = 2.2 + rng.randf()*3.5


## Damped springs driven by the body's real acceleration in Lerik's own frame.
func _secondary(delta: float, pose: Dictionary) -> void:
	var world := rig.global_position
	if not has_history or world.distance_to(last_world) > 1.2:
		last_world = world
		last_velocity = Vector3.ZERO
		has_history = true
	var velocity := (world - last_world)/maxf(delta,0.001)
	var accel := ((velocity - last_velocity)/maxf(delta,0.001)).limit_length(40.0)
	last_world = world
	last_velocity = velocity
	smooth_accel = smooth_accel.lerp(accel,1.0 - exp(-delta*12.0))
	var local := pawn.global_basis.inverse()*smooth_accel
	var speed := (pawn.global_basis.inverse()*velocity).z
	var forces := {"ear_l": -local.y*0.004, "ear_r": -local.y*0.004, "ear_back": local.z*0.006,
		"tail_pitch": -local.z*0.008 - local.y*0.006, "tail_yaw": -local.x*0.012, "scarf": -local.z*0.006}
	var rest := {"scarf": clampf(-speed*0.22,-0.9,0.2)}
	# Fixed sub-steps keep the springs stable and identical at 30, 60 or 120 FPS.
	var substeps := maxi(1,ceili(delta/(1.0/120.0)))
	var h := delta/substeps
	for key: String in spring:
		var s: Vector2 = spring[key]
		var stiffness := 90.0 if key.begins_with("ear") else 70.0
		var damping := 10.0
		for i in range(substeps):
			var acc := stiffness*(float(rest.get(key,0.0)) - s.x) - damping*s.y + float(forces[key])*stiffness*intensity
			s.y += acc*h
			s.x = clampf(s.x + s.y*h,-0.7,0.7)
		spring[key] = s
		pose[key] = float(pose.get(key,0.0)) + s.x


func _write(pose: Dictionary) -> void:
	last_pose = pose
	rig.apply(pose)
	if shade:
		shade.scale = Vector3.ONE*clampf(1.0 - 0.45*(float(pose.get("lift",0.0)) - BASE_LIFT),0.6,1.05)
