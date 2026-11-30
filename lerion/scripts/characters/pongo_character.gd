extends Node3D
## Etapa 4.7.4 · Pongo (Meshy): the GLB as delivered (15.541 triangles, Mixamo skeleton of 50 bones, three
## useful clips: Walking, Running, Heavy_Hammer_Swing). Presentation only: never reads or writes the save.
##
## Every action has a base pose and a procedural layer, blended with the pose of the frame before:
##   base      a real clip sampled at a controlled time (Walking / Running / Heavy_Hammer_Swing), or the
##             skeleton's own rest pose
##   layer     "channels": rotations of the real bones (hips, spine, neck, head, arms, forearms, legs)
##             given in the character's space and applied about each joint (idle, reactions, recoil,
##             dizzy, victory, get-up, the cartoon anticipation of the swing)
##   root      small offsets of the model (hop, being thrown back, sitting)
## Nothing turns the whole model to fake a movement; the node itself is only moved by a controller.
## The hammer is a separate 3D object: it follows the two hands (the handle goes through both), flies
## free when the shield sends it back, and shrinks away when it is put away.
## Stepping is manual (advance(delta)) so a showcase, a test or the board drive it identically.
signal event(name: String, at: Vector3)
signal action_finished(name: String)

const CLIP_WALK := "Walking"
const CLIP_RUN := "Running"
const CLIP_SWING := "Heavy_Hammer_Swing"
## Moments of Heavy_Hammer_Swing (seconds): hands lowest before the rise, hammer standing up above the
## head (its head is at 1.7 m, over the helmet), the head touches the ground, the end of the clip.
const SWING_DIP := 0.46
const SWING_PEAK := 1.36
const SWING_IMPACT := 1.66
const SWING_END := 1.83
## Ground speed (model units per second) of one real cycle of each clip, measured from the feet.
const WALK_SPEED := 0.65
const RUN_SPEED := 1.57
## Where the hammer's head lands at SWING_IMPACT, from the model origin (model space; the model faces +Z).
const IMPACT_POINT := Vector3(-0.48,0.0,0.87)
const BONE_NAMES := {"hips": "mixamorig_Hips", "neck": "mixamorig_Neck", "head": "mixamorig_Head", "top": "mixamorig_HeadTop_End", "front": "headfront"}
const SPINE := ["mixamorig_Spine", "mixamorig_Spine1", "mixamorig_Spine2"]
const SPINE_SHARE := [0.3, 0.3, 0.4]
## [right (x < 0), left (x > 0)]
const ARM := ["mixamorig_RightArm", "mixamorig_LeftArm"]
const FOREARM := ["mixamorig_RightForeArm", "mixamorig_LeftForeArm"]
const UPLEG := ["mixamorig_RightUpLeg", "mixamorig_LeftUpLeg"]
const KNEE := ["mixamorig_RightLeg", "mixamorig_LeftLeg"]
const FOOT := ["mixamorig_RightFoot", "mixamorig_LeftFoot"]
const HAND := ["mixamorig_RightHand", "mixamorig_LeftHand"]
## The hammer: handle from -0.2 to +1.5 above the lower hand; the head sits at HEAD_AT.
const HEAD_AT := 1.2
const HAMMER_HALF := 0.25
const STAR_COUNT := 5

var skeleton: Skeleton3D
var player: AnimationPlayer
var model: Node3D
var bones := {}
var rest := {}
var tracked: Array[int] = []
var hips := -1
var hammer: Node3D
var hammer_mode := "hidden"
var hammer_scale := 0.0
var stars: Node3D
var stars_on := 0.0
var star_age := 0.0

var action := "idle"
var clock := 0.0
var age := 0.0
var speed := 1.0
var params := {}
var fired := {}
var chan := {}
var root_pos := Vector3.ZERO
var root_pitch := 0.0
var move_speed := 0.0
var cycle := 0.0
var from_pose := {}
var from_hips := Vector3.ZERO
var from_root := Vector3.ZERO
var blend_time := 0.0
var blend_w := 1.0
var hands_free := false
## Free-flying hammer (the rebound): start transform, and the way it goes.
var free_from := Transform3D()
var free_to := Transform3D()
var free_mid := Vector3.ZERO
var rng := RandomNumberGenerator.new()
var _next_idle_reaction := 6.0


func _ready() -> void:
	rng.seed = 474
	model = find_child("Modelul",true,false) as Node3D
	if model == null:
		model = self
	skeleton = find_children("*","Skeleton3D",true,false)[0]
	player = find_children("*","AnimationPlayer",true,false)[0]
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for i in range(skeleton.get_bone_count()):
		bones[skeleton.get_bone_name(i)] = i
		rest[i] = skeleton.get_bone_rest(i)
	hips = int(bones[BONE_NAMES.hips])
	var swing := player.get_animation(CLIP_SWING)
	for t in range(swing.get_track_count()):
		var name := str(swing.track_get_path(t)).get_slice(":",1)
		var idx := int(bones.get(name,-1))
		if idx >= 0 and not tracked.has(idx):
			tracked.append(idx)
	_build_hammer()
	_build_stars()
	_snapshot()
	play("idle",0.0)
	advance(0.0)


## ---- Public API -----------------------------------------------------------------------------------

## Starts an action (see _update): idle, walk, run, brake, equip, ready, anticipate, smash, recover,
## victory, recoil, dizzy, get_up, stretch, scratch, startle, inspect.
func play(name: String, blend := 0.25, extra := {}) -> void:
	_snapshot()
	action = name
	clock = 0.0
	params = extra
	fired = {}
	blend_time = blend
	blend_w = 0.0 if blend > 0.0 else 1.0
	hands_free = name in ["victory","recoil","dizzy","get_up","stretch","scratch","startle","brake"]


func is_busy() -> bool:
	return action not in ["idle","walk","run","ready","dizzy"]


## Ground speed in world metres per second for walk / run (the real cycle follows the distance).
func set_locomotion(metres_per_second: float) -> void:
	move_speed = metres_per_second


func show_hammer(on: bool, pop := true) -> void:
	if on and hammer.get_parent() != model:
		hammer.reparent(model,false)
	fall_age = -1.0
	hammer_mode = "held" if on else "hidden"
	if on and pop:
		hammer_scale = 0.01
	elif not on:
		hammer_scale = 0.0
	hammer.visible = on


## Horizontal offset, in the character's space and metres of the model, from the model origin to where the
## hammer's head lands at the end of the swing: the director places Pongo so that it falls on the target.
func impact_offset() -> Vector3:
	return IMPACT_POINT*ground_scale


func head_world() -> Vector3:
	return skeleton.global_transform*skeleton.get_bone_global_pose(int(bones[BONE_NAMES.head])).origin


func face_world() -> Vector3:
	return skeleton.global_transform*skeleton.get_bone_global_pose(int(bones[BONE_NAMES.front])).origin


func hammer_head_world() -> Vector3:
	return hammer.global_transform*Vector3(0.0,HEAD_AT,0.0)


## ---- Frame step -----------------------------------------------------------------------------------

func advance(delta: float) -> void:
	var dt := delta*speed
	age += dt
	clock += dt
	if blend_w < 1.0:
		blend_w = minf(1.0,blend_w + (dt/blend_time if blend_time > 0.0 else 1.0))
	chan = {}
	root_pos = Vector3.ZERO
	root_pitch = 0.0
	var base := _update(dt)
	_write_base(base)
	_layer(chan)
	if blend_w < 1.0:
		var w := smoothstep(0.0,1.0,blend_w)
		for idx: int in tracked:
			var q: Quaternion = from_pose[idx]
			skeleton.set_bone_pose_rotation(idx,q.slerp(skeleton.get_bone_pose_rotation(idx),w))
		skeleton.set_bone_pose_position(hips,from_hips.lerp(skeleton.get_bone_pose_position(hips),w))
		root_pos = from_root.lerp(root_pos,w)
	model.position = root_pos
	model.rotation.x = root_pitch
	_update_hammer(dt)
	_update_stars(dt)


func _snapshot() -> void:
	from_pose = {}
	for idx: int in tracked:
		from_pose[idx] = skeleton.get_bone_pose_rotation(idx)
	from_hips = skeleton.get_bone_pose_position(hips)
	from_root = model.position if model else Vector3.ZERO


func _emit(name: String, at := Vector3.ZERO) -> void:
	event.emit(name,at)


func _once(key: String, condition: bool, call: Callable) -> void:
	if condition and not fired.has(key):
		fired[key] = true
		call.call()


## The sampled base pose: {"clip": name or "", "time": seconds}.
func _update(dt: float) -> Dictionary:
	match action:
		"walk":
			cycle += dt*_rate(WALK_SPEED)
			chan = _idle_channels()
			chan.spine_pitch = float(chan.get("spine_pitch",0.0)) + 0.04
			return {"clip": CLIP_WALK, "time": fposmod(cycle,1.0)}
		"run":
			cycle += dt*_rate(RUN_SPEED)
			chan = {"spine_pitch": 0.06}
			return {"clip": CLIP_RUN, "time": fposmod(cycle,1.0)}
		"brake":
			# A skid: leaning back, arms out, settling in a third of a second.
			var u := clampf(clock/0.38,0.0,1.0)
			var k := (1.0 - u)*(1.0 - u)
			chan = {"spine_pitch": -0.3*k, "head_pitch": 0.1*k, "raise_r": 0.7*k, "raise_l": 0.7*k, "leg_r": 0.35*k, "leg_l": 0.15*k, "knee_r": 0.2*k, "knee_l": 0.2*k, "hips_pitch": -0.1*k}
			_once("done",u >= 1.0,func() -> void: _finish("brake","idle",0.2))
			return {"clip": "", "time": 0.0}
		"equip":
			# The hammer pops into both hands; Pongo settles into the clip's first pose (the ready stance).
			var u := clampf(clock/0.9,0.0,1.0)
			chan = {"spine_pitch": 0.05*sin(PI*u), "head_pitch": -0.05*sin(PI*u)}
			_once("pop",clock >= 0.28,func() -> void:
				show_hammer(true)
				_emit("hammer_appear",hammer.global_position))
			_once("done",u >= 1.0,func() -> void: _finish("equip","ready",0.1))
			return {"clip": CLIP_SWING, "time": 0.0}
		"ready":
			var b := sin(age*2.6)
			chan = {"spine_pitch": 0.012*b, "head_pitch": 0.01*b, "hips_roll": 0.012*sin(age*0.9)}
			return {"clip": CLIP_SWING, "time": 0.0}
		"anticipate":
			# Down a little, up and back to the top of the swing, then a trembling hold: the cartoon
			# anticipation of the blow. params.duration / params.hold.
			var duration := float(params.get("duration",1.15))
			var hold := float(params.get("hold",0.3))
			var u := clampf(clock/duration,0.0,1.0)
			var t := SWING_PEAK*u*u*(3.0 - 2.0*u)*0.35 + SWING_PEAK*u*0.65
			if u >= 1.0:
				var h := clampf((clock - duration)/hold,0.0,1.0)
				var tremble := sin(clock*58.0)*0.045*sin(PI*h)
				chan = {"spine_pitch": -0.09*smoothstep(0.0,0.4,h) + tremble, "head_pitch": -0.06*h, "raise_r": 0.08*h, "raise_l": 0.08*h, "hips_pitch": -0.04*h}
				root_pos = Vector3(0.0,0.03*sin(PI*h),0.0)
				_once("peak",true,func() -> void: _emit("anticipation_peak",hammer_head_world()))
				_once("done",clock >= duration + hold,func() -> void: _finish("anticipate","anticipate_hold",0.0))
			return {"clip": CLIP_SWING, "time": t}
		"anticipate_hold":
			chan = {"spine_pitch": -0.09 + sin(age*58.0)*0.02, "hips_pitch": -0.04}
			return {"clip": CLIP_SWING, "time": SWING_PEAK}
		"smash":
			# From the top: very fast down, hit-stop at the contact, the rest of the clip as follow-through.
			var down := float(params.get("down",0.26))
			var stop := float(params.get("stop",0.12))
			var through := float(params.get("through",0.22))
			var t := SWING_PEAK
			if clock < down:
				var u := clock/down
				t = lerpf(SWING_PEAK,SWING_IMPACT,pow(u,2.1))
			elif clock < down + stop:
				t = SWING_IMPACT
				chan = {"spine_pitch": sin(clock*90.0)*0.02}
			else:
				t = lerpf(SWING_IMPACT,SWING_END,clampf((clock - down - stop)/through,0.0,1.0))
			_once("impact",clock >= down,func() -> void: _emit("impact",hammer_head_world()))
			if not bool(params.get("keep",false)):
				_once("done",clock >= down + stop + through,func() -> void: _finish("smash","smash_hold",0.0))
			return {"clip": CLIP_SWING, "time": t}
		"smash_hold":
			chan = {"spine_pitch": sin(age*60.0)*0.01}
			return {"clip": CLIP_SWING, "time": SWING_END}
		"recover":
			# Straightens up from the blow (blend to the ready stance), then puts the hammer away.
			var u := clampf(clock/0.9,0.0,1.0)
			chan = {"spine_pitch": 0.06*sin(PI*u), "head_pitch": 0.08*(1.0 - u)}
			_once("put",clock >= 0.5,func() -> void:
				_emit("hammer_stash",hammer.global_position)
				hammer_mode = "stash")
			_once("done",u >= 1.0,func() -> void: _finish("recover","idle",0.3))
			return {"clip": CLIP_SWING, "time": 0.0}
		"victory":
			_victory(clock)
			_once("done",clock >= 1.9,func() -> void: _finish("victory","idle",0.3))
			return {"clip": "", "time": 0.0}
		"recoil":
			_recoil(clock)
			return {"clip": CLIP_SWING, "time": SWING_IMPACT, "rest_mix": smoothstep(0.45,0.9,clock)}
		"dizzy":
			_dizzy()
			return {"clip": "", "time": 0.0}
		"get_up":
			_get_up(clock)
			_once("done",clock >= 1.5,func() -> void: _finish("get_up","idle",0.25))
			return {"clip": "", "time": 0.0}
		"stretch", "scratch", "startle", "inspect":
			var length := _reaction(action,clock)
			_once("done",clock >= length,func() -> void: _finish(action,"idle",0.3))
			return {"clip": "", "time": 0.0}
		_:
			chan = _idle_channels()
			_idle_reactions(dt)
			return {"clip": "", "time": 0.0}


func _rate(reference: float) -> float:
	var clip_length := player.get_animation(CLIP_WALK if reference == WALK_SPEED else CLIP_RUN).length
	return move_speed/maxf(0.001,reference*ground_scale)/clip_length


func _finish(finished: String, next: String, blend: float) -> void:
	action_finished.emit(finished)
	if action == finished:
		play(next,blend)


## An occasional small reaction while idling around (ambient only; the board enables it).
var reactions_enabled := false

func _idle_reactions(dt: float) -> void:
	if not reactions_enabled:
		return
	_next_idle_reaction -= dt
	if _next_idle_reaction <= 0.0:
		_next_idle_reaction = rng.randf_range(4.0,9.0)
		play(["stretch","scratch","startle","inspect"][rng.randi() % 4],0.3)


func _idle_channels() -> Dictionary:
	var b := sin(age*2.3)
	var look := sin(age*0.71)*smoothstep(0.15,0.85,sin(age*0.43 + 1.0))
	return {"spine_pitch": 0.014*b, "spine_yaw": 0.09*look, "head_yaw": 0.38*look, "head_pitch": 0.018*b + 0.04*absf(look),
		"raise_l": 0.03*b, "raise_r": 0.03*b, "hips_roll": 0.025*sin(age*0.6), "root_y": 0.004*b}


## ---- Base pose --------------------------------------------------------------------------------------

func _write_base(base: Dictionary) -> void:
	var clip := str(base.clip)
	if clip.is_empty() or float(base.time) < 0.0:
		for idx: int in tracked:
			skeleton.set_bone_pose_rotation(idx,(rest[idx] as Transform3D).basis.get_rotation_quaternion())
		skeleton.set_bone_pose_position(hips,(rest[hips] as Transform3D).origin)
		return
	var animation := player.get_animation(clip)
	var seconds := float(base.time)
	if clip == CLIP_WALK or clip == CLIP_RUN:
		seconds *= animation.length
	if player.current_animation != clip:
		player.play(clip)
		player.speed_scale = 0.0
	player.seek(clampf(seconds,0.0,animation.length),true)
	var to_rest := float(base.get("rest_mix",0.0))
	if to_rest > 0.0:
		for idx: int in tracked:
			var q := skeleton.get_bone_pose_rotation(idx)
			skeleton.set_bone_pose_rotation(idx,q.slerp((rest[idx] as Transform3D).basis.get_rotation_quaternion(),to_rest))
		skeleton.set_bone_pose_position(hips,skeleton.get_bone_pose_position(hips).lerp((rest[hips] as Transform3D).origin,to_rest))


## ---- Procedural layer -----------------------------------------------------------------------------------

func _c(name: String) -> float:
	return float(chan.get(name,0.0))


func _layer(_channels: Dictionary) -> void:
	root_pos += Vector3(_c("root_x"),_c("root_y"),_c("root_z"))
	root_pitch += _c("root_pitch")
	var hip := Basis(Vector3.RIGHT,_c("hips_pitch"))*Basis(Vector3.UP,_c("hips_yaw"))*Basis(Vector3.BACK,_c("hips_roll"))
	_turn(BONE_NAMES.hips,hip)
	for i in range(3):
		var s: float = SPINE_SHARE[i]
		_turn(SPINE[i],Basis(Vector3.RIGHT,_c("spine_pitch")*s)*Basis(Vector3.UP,_c("spine_yaw")*s)*Basis(Vector3.BACK,_c("spine_roll")*s))
	_turn(BONE_NAMES.neck,Basis(Vector3.RIGHT,_c("head_pitch")*0.35)*Basis(Vector3.UP,_c("head_yaw")*0.35)*Basis(Vector3.BACK,_c("head_roll")*0.35))
	_turn(BONE_NAMES.head,Basis(Vector3.RIGHT,_c("head_pitch")*0.65)*Basis(Vector3.UP,_c("head_yaw")*0.65)*Basis(Vector3.BACK,_c("head_roll")*0.65))
	for i in range(2):
		var tag := "_r" if i == 0 else "_l"
		var side := -1.0 if i == 0 else 1.0
		if _c("arm_all") != 0.0 or chan.has("raise" + tag) or chan.has("fwd" + tag) or chan.has("back" + tag):
			_turn(ARM[i],Basis(Vector3.BACK,side*_c("raise" + tag))*Basis(Vector3.RIGHT,-_c("fwd" + tag) + _c("back" + tag))*Basis(Vector3.UP,side*_c("twist" + tag)))
		if chan.has("bend" + tag):
			_turn(FOREARM[i],Basis(Vector3.RIGHT,-_c("bend" + tag)))
		if chan.has("leg" + tag):
			_turn(UPLEG[i],Basis(Vector3.RIGHT,-_c("leg" + tag))*Basis(Vector3.BACK,side*_c("spread" + tag)))
		if chan.has("knee" + tag):
			_turn(KNEE[i],Basis(Vector3.RIGHT,_c("knee" + tag)))
		if chan.has("foot" + tag):
			_turn(FOOT[i],Basis(Vector3.RIGHT,_c("foot" + tag)))
	if chan.has("hips_y") or chan.has("hips_z"):
		var at := skeleton.get_bone_pose_position(hips)
		skeleton.set_bone_pose_position(hips,at + Vector3(0.0,_c("hips_y"),_c("hips_z")))


## Rotates a bone by `turn`, given in the character's space (+Y up, +Z forward), about its joint.
func _turn(name: String, turn: Basis) -> void:
	var bone := int(bones.get(name,-1))
	if bone < 0 or turn.is_equal_approx(Basis.IDENTITY):
		return
	var parent := skeleton.get_bone_parent(bone)
	var frame := skeleton.get_bone_global_pose(parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY
	var local := Basis(skeleton.get_bone_pose_rotation(bone))
	skeleton.set_bone_pose_rotation(bone,((frame.inverse()*turn*frame)*local).get_rotation_quaternion())


## ---- Keyed procedural actions ----------------------------------------------------------------------------

static func _mix(a: Dictionary, b: Dictionary, u: float) -> Dictionary:
	var out := {}
	for key: String in a:
		out[key] = lerpf(float(a[key]),float(b.get(key,0.0)),u)
	for key: String in b:
		if not out.has(key):
			out[key] = lerpf(0.0,float(b[key]),u)
	return out


static func _keyed(keys: Array, t: float) -> Dictionary:
	if t <= float(keys[0][0]):
		return keys[0][1]
	for i in range(1,keys.size()):
		if t <= float(keys[i][0]):
			var a: Array = keys[i - 1]
			var b: Array = keys[i]
			var u := (t - float(a[0]))/maxf(0.0001,float(b[0]) - float(a[0]))
			return _mix(a[1],b[1],u*u*(3.0 - 2.0*u))
	return keys[-1][1]


const POSE_SIT := {"hips_y": -0.43, "hips_z": -0.08, "hips_pitch": 0.0, "leg_r": 1.55, "leg_l": 1.45, "knee_r": 0.25, "knee_l": 0.35,
	"spread_r": 0.12, "spread_l": 0.12, "spine_pitch": 0.1, "raise_r": 0.5, "raise_l": 0.45, "fwd_r": 0.35, "fwd_l": 0.2, "bend_r": 0.25, "bend_l": 0.25, "head_pitch": 0.28}

func _victory(t: float) -> void:
	# Crouch, spring up with both fists in the air, a second small hop, a proud chest.
	var keys := [
		[0.0, {}],
		[0.22, {"hips_y": -0.08, "knee_r": 0.55, "knee_l": 0.55, "leg_r": -0.1, "leg_l": -0.1, "spine_pitch": 0.2, "raise_r": 0.2, "raise_l": 0.2, "back_r": 0.5, "back_l": 0.5}],
		[0.46, {"root_y": 0.3, "raise_r": 2.15, "raise_l": 2.15, "bend_r": 0.5, "bend_l": 0.5, "twist_r": 0.3, "twist_l": 0.3, "spine_pitch": -0.18, "head_pitch": -0.2, "knee_r": 0.45, "knee_l": 0.45, "leg_r": 0.3, "leg_l": 0.1}],
		[0.72, {"root_y": 0.02, "raise_r": 1.9, "raise_l": 1.9, "bend_r": 0.5, "bend_l": 0.5, "spine_pitch": -0.08, "head_pitch": -0.12, "hips_y": -0.05, "knee_r": 0.4, "knee_l": 0.4}],
		[0.98, {"root_y": 0.22, "raise_r": 2.2, "raise_l": 2.2, "bend_r": 0.4, "bend_l": 0.4, "spine_pitch": -0.15, "head_pitch": -0.15, "head_roll": 0.15, "knee_r": 0.4, "knee_l": 0.4}],
		[1.25, {"root_y": 0.0, "raise_r": 1.2, "raise_l": 1.2, "bend_r": 1.3, "bend_l": 1.3, "spine_pitch": -0.12, "head_pitch": -0.08, "hips_y": -0.03}],
		[1.6, {"raise_r": 0.5, "raise_l": 0.5, "bend_r": 1.5, "bend_l": 1.5, "spine_pitch": -0.1, "head_pitch": -0.05, "head_yaw": 0.2}],
		[1.9, {}]]
	chan = _keyed(keys,t)
	if t > 0.3 and t < 0.5:
		_once("jump",true,func() -> void: _emit("victory_jump",global_position))
	_once("land",t >= 0.72,func() -> void: _emit("victory_land",global_position))
	_once("land2",t >= 1.25,func() -> void: _emit("victory_land",global_position))


## The rebound: the blow is stopped, the hammer comes back and hits Pongo's snout, Pongo is thrown back,
## lands sitting. Events: rebound (the hammer leaves the hands), hammer_hit, flung, land.
const T_REBOUND := 0.22
const T_HIT := 0.66
const T_LAND := 1.28
const THROW_BACK := 1.25

func _recoil(t: float) -> void:
	var keys := [
		[0.0, {"spine_pitch": 0.0}],
		[T_REBOUND, {"spine_pitch": -0.1, "head_pitch": -0.15, "raise_r": 0.2, "raise_l": 0.2, "hips_pitch": -0.05}],
		[T_HIT - 0.06, {"spine_pitch": -0.2, "head_pitch": -0.1, "raise_r": 0.5, "raise_l": 0.5, "hips_pitch": -0.08, "knee_r": 0.2, "knee_l": 0.2}],
		[T_HIT, {"spine_pitch": -0.4, "head_pitch": -0.75, "head_roll": 0.1, "raise_r": 1.4, "raise_l": 1.2, "bend_r": 0.4, "bend_l": 0.3, "hips_pitch": -0.25, "leg_r": 0.2, "leg_l": 0.0, "hips_y": 0.0}],
		[T_HIT + 0.3, {"spine_pitch": -0.5, "head_pitch": -0.6, "head_roll": -0.15, "raise_r": 2.2, "raise_l": 1.6, "bend_r": 0.5, "bend_l": 0.7, "hips_pitch": -0.55, "leg_r": 0.8, "leg_l": 0.5, "knee_r": 0.6, "knee_l": 0.4, "hips_y": 0.0}],
		[T_LAND, {"spine_pitch": -0.2, "head_pitch": 0.1, "raise_r": 1.0, "raise_l": 1.2, "bend_r": 0.5, "bend_l": 0.5, "hips_pitch": -0.2, "leg_r": 1.4, "leg_l": 1.2, "knee_r": 0.5, "knee_l": 0.4, "hips_y": -0.35, "hips_z": -0.06}],
		[T_LAND + 0.18, POSE_SIT]]
	chan = _keyed(keys,t)
	if t < T_REBOUND:
		chan.spine_pitch = float(chan.get("spine_pitch",0.0)) + sin(t*120.0)*0.03
	# Thrown back: a short arc away from the blow.
	if t > T_HIT:
		var u := clampf((t - T_HIT)/(T_LAND - T_HIT),0.0,1.0)
		var e := 1.0 - pow(1.0 - u,2.0)
		root_pos = Vector3(0.0,0.42*sin(PI*u),-THROW_BACK*e)
		if u < 1.0:
			root_pitch = 0.0
	_once("rebound",t >= T_REBOUND,func() -> void: _begin_rebound())
	_once("hit",t >= T_HIT,func() -> void:
		_emit("hammer_hit",face_world())
		_fall_hammer())
	_once("flung",t >= T_HIT + 0.02,func() -> void: _emit("flung",face_world()))
	_once("land",t >= T_LAND,func() -> void: _emit("land",global_position + global_transform.basis*Vector3(0.0,0.0,-THROW_BACK*ground_scale)))
	if t >= T_LAND + 0.3:
		_once("sit",true,func() -> void:
			stars_on = 1.0
			_emit("dizzy_start",head_world())
			_finish("recoil","dizzy",0.0))


func _dizzy() -> void:
	var w := sin(age*3.1)
	var c := cos(age*3.1)
	chan = POSE_SIT.duplicate()
	chan.head_roll = 0.32*w
	chan.head_yaw = 0.35*c
	chan.head_pitch = 0.28 + 0.12*absf(w)
	chan.spine_roll = 0.14*w
	chan.spine_pitch = 0.1 + 0.05*c
	chan.raise_r = 0.5 + 0.1*w
	chan.raise_l = 0.45 - 0.1*w
	root_pos = Vector3(0.0,0.0,-THROW_BACK*ground_scale/maxf(ground_scale,0.001))


func _get_up(t: float) -> void:
	var keys := [
		[0.0, POSE_SIT],
		[0.3, {"hips_y": -0.35, "hips_z": -0.05, "leg_r": 1.4, "leg_l": 1.3, "knee_r": 0.5, "knee_l": 0.6, "spine_pitch": 0.45, "raise_r": 0.3, "raise_l": 0.3, "fwd_r": 0.9, "fwd_l": 0.9, "head_pitch": 0.3}],
		[0.7, {"hips_y": -0.12, "leg_r": 1.0, "leg_l": 0.9, "knee_r": 1.2, "knee_l": 1.1, "spine_pitch": 0.5, "raise_r": 0.2, "raise_l": 0.2, "fwd_r": 0.6, "fwd_l": 0.6, "head_pitch": 0.2, "hips_pitch": 0.1}],
		[1.05, {"hips_y": -0.03, "leg_r": 0.2, "leg_l": 0.1, "knee_r": 0.3, "knee_l": 0.3, "spine_pitch": 0.2, "head_roll": 0.2, "head_yaw": 0.3, "raise_r": 0.2, "raise_l": 0.15, "hips_roll": 0.06}],
		[1.25, {"spine_pitch": 0.02, "head_roll": -0.12, "head_yaw": -0.2, "hips_roll": -0.05, "raise_r": 0.1, "raise_l": 0.1}],
		[1.5, {}]]
	chan = _keyed(keys,t)
	stars_on = clampf(1.0 - t/1.0,0.0,1.0)
	var k := clampf(t/0.9,0.0,1.0)
	root_pos = Vector3(0.0,0.0,-THROW_BACK*ground_scale/maxf(ground_scale,0.001)*(1.0 - 0.0))
	chan.head_yaw = float(chan.get("head_yaw",0.0)) + 0.2*sin(t*9.0)*(1.0 - k)
	_once("recovered",t >= 1.4,func() -> void: _emit("recovered",global_position))


func _reaction(kind: String, t: float) -> float:
	var keys: Array = []
	var length := 1.6
	match kind:
		"stretch":
			length = 2.0
			keys = [[0.0, {}],
				[0.5, {"raise_r": 2.2, "raise_l": 2.2, "spine_pitch": -0.2, "head_pitch": -0.2, "bend_r": 0.4, "bend_l": 0.4, "leg_r": -0.05, "leg_l": -0.05}],
				[1.3, {"raise_r": 2.3, "raise_l": 2.3, "spine_pitch": -0.32, "head_pitch": -0.28, "head_roll": 0.1, "bend_r": 0.3, "bend_l": 0.3}],
				[2.0, {}]]
		"scratch":
			length = 1.9
			keys = [[0.0, {}],
				[0.4, {"fwd_r": 2.0, "raise_r": 0.2, "bend_r": 1.9, "head_roll": 0.15, "head_pitch": -0.05}],
				[0.7, {"fwd_r": 2.1, "raise_r": 0.25, "bend_r": 2.15, "head_roll": 0.2}],
				[1.0, {"fwd_r": 2.0, "raise_r": 0.2, "bend_r": 1.85, "head_roll": 0.2}],
				[1.3, {"fwd_r": 2.1, "raise_r": 0.25, "bend_r": 2.15, "head_roll": 0.15}],
				[1.9, {}]]
		"startle":
			length = 1.2
			keys = [[0.0, {}],
				[0.12, {"hips_y": -0.04, "knee_r": 0.3, "knee_l": 0.3}],
				[0.3, {"root_y": 0.26, "raise_r": 1.5, "raise_l": 1.5, "bend_r": 0.9, "bend_l": 0.9, "spine_pitch": -0.15, "head_pitch": -0.18, "knee_r": 0.5, "knee_l": 0.5, "leg_r": 0.3, "leg_l": 0.15}],
				[0.56, {"root_y": 0.0, "raise_r": 1.2, "raise_l": 1.2, "bend_r": 0.8, "bend_l": 0.8, "head_yaw": 0.5, "spine_pitch": -0.05}],
				[0.9, {"raise_r": 0.5, "raise_l": 0.5, "bend_r": 0.5, "bend_l": 0.5, "head_yaw": -0.4}],
				[1.2, {}]]
		"inspect":
			length = 2.2
			keys = [[0.0, {}],
				[0.5, {"spine_pitch": 0.28, "head_pitch": 0.1, "head_yaw": 0.3, "back_r": 0.5, "back_l": 0.5, "hips_pitch": 0.08}],
				[1.1, {"spine_pitch": 0.32, "head_pitch": 0.15, "head_yaw": -0.35, "back_r": 0.5, "back_l": 0.5, "hips_pitch": 0.08}],
				[1.7, {"spine_pitch": 0.25, "head_pitch": 0.0, "head_yaw": 0.0, "back_r": 0.4, "back_l": 0.4, "hips_pitch": 0.06}],
				[2.2, {}]]
	chan = _keyed(keys,t)
	return length


## ---- Hammer -----------------------------------------------------------------------------------------------

## World metres per model unit (the node's own scale, whatever the board gives it).
var ground_scale: float:
	get:
		return model.global_transform.basis.get_scale().x if model != null and model.is_inside_tree() else 1.0


func _build_hammer() -> void:
	hammer = Node3D.new()
	hammer.name = "Ciocan"
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color("#a8622d")
	wood.roughness = 0.8
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color("#9aa0ad")
	stone.roughness = 0.55
	stone.metallic = 0.15
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color("#4b4f5c")
	iron.roughness = 0.45
	iron.metallic = 0.35
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color("#ffc331")
	gold.roughness = 0.4
	gold.emission_enabled = true
	gold.emission = Color("#ff9a00")
	gold.emission_energy_multiplier = 0.35
	var handle := CylinderMesh.new()
	handle.top_radius = 0.045
	handle.bottom_radius = 0.052
	handle.height = 1.7
	handle.radial_segments = 8
	handle.rings = 1
	handle.material = wood
	_part(handle,Vector3(0.0,0.65,0.0),Vector3.ZERO)
	var grip := CylinderMesh.new()
	grip.top_radius = 0.058
	grip.bottom_radius = 0.058
	grip.height = 0.22
	grip.radial_segments = 8
	grip.material = iron
	_part(grip,Vector3(0.0,-0.14,0.0),Vector3.ZERO)
	# Head: an octagonal prism whose axis (the striking axis) is the local Z; the handle goes through it.
	var head := CylinderMesh.new()
	head.top_radius = 0.2
	head.bottom_radius = 0.2
	head.height = HAMMER_HALF*2.0
	head.radial_segments = 8
	head.rings = 1
	head.material = stone
	_part(head,Vector3(0.0,HEAD_AT,0.0),Vector3(PI*0.5,0.0,0.0))
	for sign: float in [-1.0, 1.0]:
		var band := CylinderMesh.new()
		band.top_radius = 0.225
		band.bottom_radius = 0.225
		band.height = 0.07
		band.radial_segments = 8
		band.material = iron
		_part(band,Vector3(0.0,HEAD_AT,sign*(HAMMER_HALF - 0.035)),Vector3(PI*0.5,0.0,0.0))
	# Gear emblem on both flat sides of the head (the sides along the handle's lateral axis).
	var gear := _gear_mesh(0.085,0.12,8,0.03)
	gear.surface_set_material(0,gold)
	for sign: float in [-1.0, 1.0]:
		var piece := MeshInstance3D.new()
		piece.mesh = gear
		piece.transform = Transform3D(Basis(Vector3.UP,PI*0.5),Vector3(sign*0.199,HEAD_AT,0.0))
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		hammer.add_child(piece)
	hammer.visible = false
	model.add_child(hammer)


func _part(mesh: Mesh, at: Vector3, turn: Vector3) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = at
	node.rotation = turn
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hammer.add_child(node)
	return node


## A flat gear (or star) polygon extruded along Z: `teeth` teeth between the radii.
static func _gear_mesh(inner: float, outer: float, teeth: int, thick: float) -> ArrayMesh:
	var ring := PackedVector2Array()
	for k in range(teeth*2):
		var a := TAU*float(k)/float(teeth*2)
		var r := outer if k % 2 == 0 else inner
		ring.append(Vector2(cos(a),sin(a))*r)
	return _prism(ring,thick)


static func _prism(ring: PackedVector2Array, thick: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := ring.size()
	var front := thick*0.5
	for k in range(n):
		var a := ring[k]
		var b := ring[(k + 1) % n]
		st.add_vertex(Vector3(0,0,front))
		st.add_vertex(Vector3(a.x,a.y,front))
		st.add_vertex(Vector3(b.x,b.y,front))
		st.add_vertex(Vector3(0,0,-front))
		st.add_vertex(Vector3(b.x,b.y,-front))
		st.add_vertex(Vector3(a.x,a.y,-front))
		st.add_vertex(Vector3(a.x,a.y,front))
		st.add_vertex(Vector3(a.x,a.y,-front))
		st.add_vertex(Vector3(b.x,b.y,-front))
		st.add_vertex(Vector3(a.x,a.y,front))
		st.add_vertex(Vector3(b.x,b.y,-front))
		st.add_vertex(Vector3(b.x,b.y,front))
	st.generate_normals()
	return st.commit()


## The hammer follows both hands: its handle runs from the left hand through the right hand (the head
## beyond it), its lateral axis stays the character's X, so the head always faces the swing.
func _update_hammer(dt: float) -> void:
	match hammer_mode:
		"hidden":
			hammer.visible = false
			return
		"stash":
			hammer_scale = maxf(0.0,hammer_scale - dt/0.25)
			if hammer_scale <= 0.0:
				hammer_mode = "hidden"
				hammer.visible = false
		"held", "dropping":
			hammer_scale = minf(1.0,hammer_scale + dt/0.22)
		"free":
			_update_free(dt)
			return
	hammer.visible = hammer_scale > 0.01
	if hammer_mode == "dropping":
		return
	var left := skeleton.get_bone_global_pose(int(bones[HAND[1]])).origin
	var right := skeleton.get_bone_global_pose(int(bones[HAND[0]])).origin
	var along := right - left
	if along.length() < 0.1:
		along = Vector3(-0.2,-0.3,-0.9)
	along = along.normalized()
	var lateral := (Vector3.RIGHT - along*along.x).normalized()
	var striking := lateral.cross(along).normalized()
	var basis := Basis(lateral,along,striking)
	var pop := hammer_scale*(1.0 + 0.25*sin(PI*clampf(hammer_scale,0.0,1.0)))
	var t := Transform3D(basis.scaled(Vector3.ONE*maxf(pop,0.001)),left - along*0.0)
	hammer.transform = skeleton.transform*t


func _begin_rebound() -> void:
	hammer_mode = "free"
	# From now on the hammer is Pongo's world, not the model's: being thrown back leaves it behind.
	var adaptor := model.get_parent()
	if hammer.get_parent() != adaptor:
		hammer.reparent(adaptor,true)
	free_from = hammer.transform
	_emit("rebound",hammer.global_position)


## The head of the hammer returns to Pongo's snout (tracked while he moves), tumbling, handle trailing.
func _free_target() -> Transform3D:
	var adaptor := model.get_parent() as Node3D
	var face: Vector3 = adaptor.global_transform.affine_inverse()*face_world()
	var head_at := face + Vector3(0.0,0.02,0.2)
	var along := Vector3(0.0,-0.25,-1.0).normalized()
	var lateral := Vector3.RIGHT
	var basis := Basis(lateral,along,lateral.cross(along))
	return Transform3D(basis,head_at - along*HEAD_AT)


var fall_age := -1.0
var fall_from := Transform3D()

func _update_free(_dt: float) -> void:
	hammer.visible = true
	if fall_age >= 0.0:
		_fall_update()
		return
	if action != "recoil" or clock >= T_HIT:
		return
	var u := clampf((clock - T_REBOUND)/(T_HIT - T_REBOUND),0.0,1.0)
	var target := _free_target()
	var mid := free_from.origin.lerp(target.origin,0.5) + Vector3(0.1,1.15,0.7)
	var p := free_from.origin.lerp(mid,u).lerp(mid.lerp(target.origin,u),u)
	var from_q := free_from.basis.get_rotation_quaternion()
	var to_q := target.basis.get_rotation_quaternion()
	# A tumble over the top: half a turn about the lateral axis on the way, then onto the target.
	var tumble := Quaternion(Vector3.RIGHT,-PI*sin(PI*u)*0.0)
	hammer.transform = Transform3D(Basis(from_q.slerp(to_q,smoothstep(0.0,1.0,u))*tumble),p)


func _fall_hammer() -> void:
	fall_age = 0.0
	fall_from = hammer.transform


func _fall_update() -> void:
	fall_age += get_process_delta_time()*speed
	var u := clampf(fall_age/0.7,0.0,1.0)
	# Bounces off the snout, spins, drops and lies on the ground with one small bounce.
	var ground := Vector3(fall_from.origin.x + 0.1,HAMMER_HALF*0.5,fall_from.origin.z + 0.9)
	var drop := ground.y + 0.55*sin(PI*minf(1.0,u*1.0))*(1.0 - u*0.4) + 0.12*sin(PI*clampf((u - 0.8)/0.2,0.0,1.0))
	var q := fall_from.basis.get_rotation_quaternion().slerp(Basis(Vector3.RIGHT,-PI*0.5).get_rotation_quaternion(),smoothstep(0.0,1.0,u))
	var at := fall_from.origin.lerp(ground,u)
	at.y = lerpf(fall_from.origin.y,ground.y,u) + 0.55*sin(PI*u)*(1.0 - u) + (0.0 if u < 0.8 else 0.1*sin(PI*(u - 0.8)/0.2))
	hammer.transform = Transform3D(Basis(q),at)


func put_hammer_away() -> void:
	fall_age = -1.0
	if hammer.get_parent() != model:
		hammer.reparent(model,false)
		hammer.transform = Transform3D.IDENTITY
	hammer_mode = "hidden"
	hammer.visible = false
	hammer_scale = 0.0


## ---- Stars ------------------------------------------------------------------------------------------------

func _build_stars() -> void:
	stars = Node3D.new()
	stars.name = "Stele"
	var star := PackedVector2Array()
	for k in range(10):
		var a := TAU*float(k)/10.0 - PI*0.5
		star.append(Vector2(cos(a),sin(a))*(0.19 if k % 2 == 0 else 0.085))
	var mesh := _prism(star,0.025)
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color("#ffe14a")
	glow.emission_enabled = true
	glow.emission = Color("#ffd21f")
	glow.emission_energy_multiplier = 1.2
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.surface_set_material(0,glow)
	for i in range(STAR_COUNT):
		var piece := MeshInstance3D.new()
		piece.mesh = mesh
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stars.add_child(piece)
	stars.visible = false
	model.add_child(stars)


func _update_stars(dt: float) -> void:
	if action != "dizzy" and action != "get_up" and action != "recoil":
		stars_on = 0.0
	if action == "dizzy":
		stars_on = 1.0
	stars.visible = stars_on > 0.01
	if not stars.visible:
		return
	star_age += dt
	var top := skeleton.get_bone_global_pose(int(bones[BONE_NAMES.top])).origin + Vector3(0.0,0.26,0.0)
	for i in range(STAR_COUNT):
		var a := star_age*4.2 + TAU*float(i)/float(STAR_COUNT)
		var piece := stars.get_child(i) as Node3D
		piece.position = top + Vector3(cos(a)*0.5,0.05*sin(star_age*9.0 + i),sin(a)*0.5*0.8)
		piece.rotation = Vector3(0.0,star_age*5.0 + i,0.0)
		piece.scale = Vector3.ONE*stars_on*(0.9 + 0.2*sin(star_age*7.0 + i*2.0))
