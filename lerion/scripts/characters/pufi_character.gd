extends Node3D
## Pufi made in Meshy (Etapa 4.7.2B): the GLB as delivered (15.422 triangles, Smart Rig skeleton of
## 47 bones, no clips), with two postures on the same model:
##   GROUND_POSE   upright, the imported rest pose (standing, walking, the future raids)
##   FLIGHT_POSE   body almost horizontal, belly down, head raised to look ahead, legs trailing,
##                 tail continuing the body, wings spread sideways and beating
## Node chain (scenes/characters/pufi.tscn), each with one job:
##   Pufi (this node)   position in the world (moved by a controller)
##   HeadingPivot       yaw: where Pufi is going
##   BankPivot          roll in turns and the small vertical bob; sits at the body centre
##   FlightPosePivot    pitch: the posture (0° standing … POSE_PITCH flying) + nose up when climbing
##   Model              the GLB and its Skeleton3D: wings, head, neck, tail, legs, arms
## The skeleton is posed every frame from its rest rotations (never from the previous frame): each
## bone = rest rotation turned about axes fixed in its parent's rest frame. Nothing accumulates,
## the rest pose is never overwritten, and with posture 0 and folded-off wings Pufi shows exactly
## the imported pose. Reusable: no castle, no path, no board in here.
## Bone map (from the hierarchy and the rest positions; see docs/PUFI_FLIGHT_POSE_IMPLEMENTATION.md).
const BONES := {
	"root": "Bone_000", "pelvis": "Bone_001", "spine": ["Bone_004", "Bone_003", "Bone_002"],
	"neck": "Bone_033", "head": "Bone_032", "jaw": ["Bone_043", "Bone_042"], "snout": ["Bone_046", "Bone_045", "Bone_044"],
	"wing_l": ["Bone_037", "Bone_036", "Bone_035", "Bone_034"], "wing_r": ["Bone_041", "Bone_040", "Bone_039", "Bone_038"],
	"arm_l": ["Bone_031", "Bone_030", "Bone_029", "Bone_028"], "arm_r": ["Bone_027", "Bone_026", "Bone_025", "Bone_024"],
	"leg_l": ["Bone_009", "Bone_008", "Bone_007", "Bone_006", "Bone_005"], "leg_r": ["Bone_014", "Bone_013", "Bone_012", "Bone_011", "Bone_010"],
	"tail": ["Bone_023", "Bone_022", "Bone_021", "Bone_020", "Bone_019", "Bone_018", "Bone_017", "Bone_016", "Bone_015"]}
## Compatibility names (Etapa 4.7.2).
const WING_LEFT := ["Bone_037", "Bone_036", "Bone_035", "Bone_034"]
const WING_RIGHT := ["Bone_041", "Bone_040", "Bone_039", "Bone_038"]
const TAIL := ["Bone_023", "Bone_022", "Bone_021", "Bone_020", "Bone_019", "Bone_018", "Bone_017", "Bone_016", "Bone_015"]
## Body centre in the model (the pivots turn about it; see pufi.tscn).
const CENTRE := Vector3(0.0,0.6,0.28)
## Pitch of the body in FLIGHT_POSE (from upright; ~72° leaves the chest slightly higher than the tail).
const POSE_PITCH := deg_to_rad(72.0)
## Share of each wing segment in the stroke, from the shoulder outwards.
const SHARE := [1.0, 0.45, 0.3, 0.25]
## How the tail bend that keeps it in line with the body is spread from base to tip.
const TAIL_SPREAD := [0.2, 0.18, 0.16, 0.13, 0.11, 0.08, 0.06, 0.05, 0.03]

enum Wings { REST, FLAP, GLIDE, HOVER, FOLD }

## Full wing beats per second while flying (scaled a little with the effort / speed).
@export var flap_frequency := 2.0
## Beats per second while hovering (faster, shorter strokes).
@export var hover_flap_frequency := 3.0
## Stroke at the shoulder (radians); the downstroke uses all of it, the upstroke 85% in flight.
@export var flap_amplitude := 0.55
## Phase lag of each outer segment behind the previous one (fraction of a beat).
@export var outer_wing_delay := 0.08
## How far the wings fold back and down when folded (landing, ground), 0..1.
@export var wing_fold_amount := 0.45
## Angle the wings are held above the body plane while gliding (radians).
@export var glide_wing_spread := 0.22
## Up and down drift of the body in the air (metres, model scale).
@export var hover_amplitude := 0.05
## Natural irregularities in the beat (0 = metronome).
@export var variation := 0.1
## Share of the body pitch the neck and head take back so Pufi looks ahead (1 = level eyes).
@export var head_lift := 0.9
## Share of the body pitch the tail takes back so it continues the body line (its rest pose curves
## up towards the tip, hence a little more than 1).
@export var tail_follow := 1.15
## Off: the skeleton keeps its imported rest pose.
@export var animate := true

var skeleton: Skeleton3D
var heading_pivot: Node3D
var bank_pivot: Node3D
var pose_pivot: Node3D
var ids := {}
var rest: Array[Quaternion] = []
var parent_rest_inverse: Array[Basis] = []
var phase := 0.0
var age := 0.0
## Posture: linear progress 0 (ground) .. 1 (flight); eased when used.
var posture := 0.0
var posture_target := 0.0
var posture_rate := 1.0
## Wing mode weights, smoothed towards the targets of `wings`.
var wings := Wings.REST
var w_flap := 0.0
var w_glide := 0.0
var w_hover := 0.0
var w_fold := 0.0
var freq := 2.0
var effort := 1.0
var bank := 0.0
var turn := 0.0
var climb := 0.0
var tail_turn: Array[float] = []
var noise := FastNoiseLite.new()
## Backwards-compatible name of the BankPivot (Etapa 4.7.2 called it "Pivot").
var pivot: Node3D
## Etapa 4.7.3: an arm reaching for a point in the world (the slot lever). side +1 = left arm (x > 0),
## -1 = right arm; {"target": Vector3 (global), "weight": 0..1}.
var reach := {}


func _ready() -> void:
	heading_pivot = $HeadingPivot
	bank_pivot = $HeadingPivot/BankPivot
	pose_pivot = $HeadingPivot/BankPivot/FlightPosePivot
	pivot = bank_pivot
	skeleton = find_children("*","Skeleton3D",true,false)[0]
	noise.seed = 4712
	noise.frequency = 0.35
	# Bones are looked up once; every frame uses these indices and cached rest frames.
	for i in range(skeleton.get_bone_count()):
		ids[skeleton.get_bone_name(i)] = i
		rest.append(skeleton.get_bone_rest(i).basis.get_rotation_quaternion())
		var parent := skeleton.get_bone_parent(i)
		parent_rest_inverse.append(skeleton.get_bone_global_rest(parent).basis.orthonormalized().inverse() if parent >= 0 else Basis.IDENTITY)
	tail_turn.resize(TAIL.size())
	tail_turn.fill(0.0)
	freq = flap_frequency


## True when every bone of the map exists in the imported skeleton.
func has_rig() -> bool:
	for value: Variant in BONES.values():
		for name: String in (value if value is Array else [value]):
			if not ids.has(name):
				return false
	return true


func bone(name: String) -> int:
	return int(ids.get(name,-1))


# ---- API ---------------------------------------------------------------------------------------

## Into FLIGHT_POSE over `duration` seconds (0 = at once).
func enter_flight_mode(duration := 1.2, level := 1.0) -> void:
	set_posture(level,duration)
	if wings in [Wings.REST, Wings.FOLD]:
		set_wings(Wings.FLAP)


## Into GROUND_POSE over `duration` seconds (0 = at once); the wings fold partly.
func enter_ground_mode(duration := 1.2) -> void:
	set_posture(0.0,duration)
	set_wings(Wings.FOLD if duration > 0.0 else Wings.REST)


func set_posture(target: float, duration: float) -> void:
	posture_target = clampf(target,0.0,1.0)
	if duration <= 0.0:
		posture = posture_target
	else:
		posture_rate = 1.0/duration


func set_wings(mode: Wings) -> void:
	wings = mode


## 0 standing … 1 flying, eased (what the pivots and bones actually use).
func posture_amount() -> float:
	return smoothstep(0.0,1.0,posture)


## Points one arm at `target` (global position) with `weight` (0 = its normal pose).
func set_reach(side: int, target: Vector3, weight: float) -> void:
	if weight <= 0.0:
		reach.erase(side)
	else:
		reach[side] = {"target": target, "weight": clampf(weight,0.0,1.0)}


## Global position of a hand (side +1 left, -1 right).
func hand_position(side: int) -> Vector3:
	var chain: Array = BONES.arm_l if side > 0 else BONES.arm_r
	var b := bone(chain[3])
	return skeleton.global_transform*skeleton.get_bone_global_pose(b).origin


func in_flight_pose() -> bool:
	return posture >= 0.999


func in_ground_pose() -> bool:
	return posture <= 0.001


## How hard the wings work (0.3 glide … 1.6 climb), the bank (radians, + = left wing down, a left
## turn), the turn rate (rad/s) and the climb (−1 dive … 1 climb), for wings, head and tail.
func set_flight(work: float, bank_angle: float, turn_rate: float, climb_rate := 0.0) -> void:
	effort = clampf(work,0.3,1.6)
	bank = bank_angle
	turn = turn_rate
	climb = clampf(climb_rate,-1.0,1.0)


# ---- Animation -----------------------------------------------------------------------------------

## Turns `name` about axes given in the model's rest space, applied in order, starting from its
## rest rotation (local space of the bone; nothing accumulates between frames).
func _pose(index: int, turns: Array) -> void:
	if index < 0:
		return
	var q := rest[index]
	for t: Array in turns:
		var angle := float(t[1])
		if absf(angle) > 1e-5:
			q = Quaternion((parent_rest_inverse[index]*(t[0] as Vector3)).normalized(),angle)*q
	skeleton.set_bone_pose_rotation(index,q)


## Advances the animation by `delta` seconds (called by the owner, so it can be throttled).
func advance(delta: float) -> void:
	if skeleton == null:
		return
	age += delta
	posture = move_toward(posture,posture_target,delta*posture_rate)
	if not animate:
		skeleton.reset_bone_poses()
		_place_pivots(0.0,0.0)
		return
	var e := posture_amount()
	var p := POSE_PITCH*e
	# Body axes of the moment, in the model's rest space: forward = along the body (towards the
	# head in flight), up = the world's up as the body sees it.
	var forward := Vector3(0.0,sin(p),cos(p))
	var up := Vector3(0.0,cos(p),-sin(p))
	# Wing mode weights move smoothly (no sudden change of wing angle between modes).
	var k := 1.0 - exp(-delta*3.0)
	w_flap = lerpf(w_flap,1.0 if wings == Wings.FLAP else 0.0,k)
	w_glide = lerpf(w_glide,1.0 if wings == Wings.GLIDE else 0.0,k)
	w_hover = lerpf(w_hover,1.0 if wings == Wings.HOVER else 0.0,k)
	w_fold = lerpf(w_fold,1.0 if wings == Wings.FOLD else 0.0,k)
	var beating := clampf(w_flap + w_hover,0.0,1.0)
	var work := clampf(effort - 0.3,0.0,1.3)
	var target_freq := lerpf(flap_frequency*lerpf(0.85,1.15,work/1.3),hover_flap_frequency,w_hover/maxf(0.001,beating)) if beating > 0.01 else flap_frequency*0.5
	freq = lerpf(freq,target_freq,1.0 - exp(-delta*2.0))
	phase += delta*freq*(1.0 + variation*noise.get_noise_1d(age*3.0))
	# Slow flight beats wider; hovering beats shorter and quicker.
	var amp := flap_amplitude*beating*lerpf(1.15,0.85,work/1.3)*lerpf(1.0,0.8,w_hover)*(1.0 + 0.5*variation*noise.get_noise_1d(age*1.7 + 40.0))
	var up_share := lerpf(0.6,0.85,e)
	for side_index in range(2):
		var side := 1.0 if side_index == 0 else -1.0
		var chain: Array = BONES.wing_l if side_index == 0 else BONES.wing_r
		var lean := 1.0 - 0.25*clampf(bank*side,-1.0,1.0)
		for s in range(chain.size()):
			var wave := sin(TAU*(phase - s*outer_wing_delay))
			var stroke := (wave*up_share if wave > 0.0 else wave)*amp*lean*float(SHARE[s])
			var held := w_glide*glide_wing_spread*(1.0 if s == 0 else 0.3)
			var fold := w_fold*wing_fold_amount
			var lift := stroke + held - (fold*0.35 if s == 0 else fold*0.25)
			var sweep := 0.16*cos(TAU*(phase - s*outer_wing_delay))*amp*(1.0 if s == 0 else 0.4) + (fold*0.9 if s == 0 else fold*0.5)
			_pose(bone(chain[s]),[[forward,side*lift], [up,side*sweep]])
	# Neck and head take back most of the body pitch so Pufi looks ahead; they stay level in a
	# bank, look a little into the turn and lift the snout when climbing.
	var head_pitch := -head_lift*p - 0.18*climb*e
	var look := 0.12*clampf(turn,-1.5,1.5)*e
	# Spread over chest, neck and head so no single joint bends sharply.
	_pose(bone(BONES.spine[2]),[[Vector3.RIGHT,head_pitch*0.22]])
	_pose(bone(BONES.neck),[[Vector3.RIGHT,head_pitch*0.4], [up,look*0.5], [forward,-0.3*bank*e]])
	_pose(bone(BONES.head),[[Vector3.RIGHT,head_pitch*0.38 + 0.03*sin(TAU*phase + 1.2)*beating], [up,look*0.5]])
	# Tail: in line with the body in flight, a gentle travelling wave, the tip answering turns later.
	for i in range(TAIL.size()):
		var lag := 1.0 - exp(-delta*(4.0 - 0.35*i))
		tail_turn[i] = lerpf(tail_turn[i],clampf(turn,-1.5,1.5),lag)
		var share: float = TAIL_SPREAD[i]
		var sway := (0.05 + 0.015*i)*sin(age*1.6 - i*0.55)*(0.4 + 0.6*e) - 0.06*tail_turn[i]*e
		var dip := 0.02*sin(TAU*phase - i*0.3)*beating
		_pose(bone(TAIL[i]),[[Vector3.RIGHT,-tail_follow*p*share + dip], [up,sway*(0.3 if i == 0 else 1.0)]])
	# Legs trail and bend a little in flight; arms stay close to the chest.
	for side_index in range(2):
		var leg: Array = BONES.leg_l if side_index == 0 else BONES.leg_r
		var arm: Array = BONES.arm_l if side_index == 0 else BONES.arm_r
		_pose(bone(leg[0]),[[Vector3.RIGHT,(0.3 + 0.03*sin(age*2.0))*e]])
		_pose(bone(leg[1]),[[Vector3.RIGHT,-0.1*e]])
		# Toes point back instead of down (spread over ankle and foot).
		_pose(bone(leg[2]),[[Vector3.RIGHT,0.25*e]])
		_pose(bone(leg[3]),[[Vector3.RIGHT,0.35*e]])
		_pose(bone(arm[0]),[])
		_pose(bone(arm[1]),[[Vector3.RIGHT,-0.35*e]])
	# Reaching arms (lever): the shoulder bone turns so the hand points at the target.
	for side: int in reach:
		var chain: Array = BONES.arm_l if side > 0 else BONES.arm_r
		var shoulder := bone(chain[0])
		var parent := skeleton.get_bone_parent(shoulder)
		var target: Vector3 = skeleton.global_transform.affine_inverse()*(reach[side].target as Vector3)
		var from := skeleton.get_bone_global_pose(shoulder).origin
		var now_dir := skeleton.get_bone_global_pose(bone(chain[3])).origin - from
		var want_dir := target - from
		if now_dir.length() > 1e-4 and want_dir.length() > 1e-4:
			var turn := Quaternion(now_dir.normalized(),want_dir.normalized())
			turn = Quaternion.IDENTITY.slerp(turn,float(reach[side].weight))
			var frame := skeleton.get_bone_global_pose(parent).basis.get_rotation_quaternion() if parent >= 0 else Quaternion.IDENTITY
			var local := skeleton.get_bone_pose_rotation(shoulder)
			skeleton.set_bone_pose_rotation(shoulder,(frame.inverse()*turn*frame*local).normalized())
	# Body: a small rise on each downstroke and a slow drift.
	var drift := (0.35*hover_amplitude*sin(TAU*phase + 0.6) + hover_amplitude*sin(age*1.1))*beating
	_place_pivots(p,drift)


func _place_pivots(pitch: float, drift: float) -> void:
	var e := posture_amount()
	pose_pivot.rotation = Vector3(pitch - 0.22*climb*e,0.0,0.0)
	bank_pivot.rotation = Vector3(0.0,0.0,-bank*e)
	bank_pivot.position = CENTRE + Vector3(0.0,drift,0.0)


func _process(delta: float) -> void:
	# Without a controller (showcase, reuse elsewhere) Pufi animates on his own.
	if not has_meta("driven"):
		advance(delta)
