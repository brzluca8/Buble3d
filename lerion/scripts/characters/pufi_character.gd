extends Node3D
## Pufi made in Meshy (Etapa 4.7.2): the GLB as delivered (15.422 triangles, Smart Rig skeleton of
## 47 bones, no clips) and its flight animation, computed every frame in each bone's LOCAL space:
## pose = rest rotation turned about an axis fixed in the parent's rest frame. The rest pose of the
## skeleton is never overwritten; with `animate = false` the model shows its original pose.
## Reusable: it knows nothing about castles or boards. A flight controller (or any other code)
## moves this node and may call set_flight() to tell the wings how hard to work.
## Bone map (found from the hierarchy and the rest positions, see docs/ETAPA_4_7_2_PUFI_ZBOR.md).
const ROOT := "Bone_000"
const PELVIS := "Bone_001"
const SPINE := ["Bone_004", "Bone_003", "Bone_002"]
const NECK := "Bone_033"
const HEAD := "Bone_032"
const JAW := ["Bone_043", "Bone_042"]
const SNOUT := ["Bone_046", "Bone_045", "Bone_044"]
## Wings from the body outwards: base (shoulder), upper, middle (the high finger), outer.
const WING_LEFT := ["Bone_037", "Bone_036", "Bone_035", "Bone_034"]     # x > 0 (Pufi's left)
const WING_RIGHT := ["Bone_041", "Bone_040", "Bone_039", "Bone_038"]    # x < 0
const ARM_LEFT := ["Bone_031", "Bone_030", "Bone_029", "Bone_028"]
const ARM_RIGHT := ["Bone_027", "Bone_026", "Bone_025", "Bone_024"]
const LEG_LEFT := ["Bone_009", "Bone_008", "Bone_007", "Bone_006", "Bone_005"]
const LEG_RIGHT := ["Bone_014", "Bone_013", "Bone_012", "Bone_011", "Bone_010"]
const TAIL := ["Bone_023", "Bone_022", "Bone_021", "Bone_020", "Bone_019", "Bone_018", "Bone_017", "Bone_016", "Bone_015"]
## Height of Pufi's body centre above the model's feet (the Pivot turns about it).
const BODY_CENTRE := 0.75

## Wing beats per second.
@export var flap_frequency := 2.2
## Wing stroke (radians at the shoulder); the upstroke uses 60% of it so the wings stay clear of
## the horns and the head.
@export var flap_amplitude := 0.5
## Phase lag of each outer wing segment behind the previous one (fraction of a beat).
@export var outer_wing_delay := 0.08
## Up and down drift of the body while hovering or gliding (metres, model scale).
@export var hover_amplitude := 0.06
## Small natural irregularities in the beat (0 = metronome).
@export var variation := 0.12
## Off: the skeleton keeps its imported rest pose.
@export var animate := true

var skeleton: Skeleton3D
var pivot: Node3D
var bones := {}
var rest := {}
var axes := {}
var phase := 0.0
var age := 0.0
var effort := 1.0
var bank := 0.0
var turn := 0.0
var noise := FastNoiseLite.new()


func _ready() -> void:
	pivot = $Pivot
	skeleton = find_children("*","Skeleton3D",true,false)[0]
	noise.seed = 4712
	noise.frequency = 0.35
	for i in range(skeleton.get_bone_count()):
		bones[skeleton.get_bone_name(i)] = i
		rest[i] = skeleton.get_bone_rest(i).basis.get_rotation_quaternion()


## True when every bone of the map exists in the imported skeleton.
func has_rig() -> bool:
	for name: String in [ROOT, PELVIS, NECK, HEAD] + SPINE + WING_LEFT + WING_RIGHT + LEG_LEFT + LEG_RIGHT + TAIL:
		if not bones.has(name):
			return false
	return true


## How hard the wings work (0.5 glide … 1.4 climb), the bank (radians, + = left wing down, a left turn) and
## the turn rate (rad/s), for the tail and the head.
func set_flight(work: float, bank_angle: float, turn_rate: float) -> void:
	effort = clampf(work,0.3,1.6)
	bank = bank_angle
	turn = turn_rate


## Axis `axis` (skeleton space, at rest) expressed in the rest frame of `bone`'s parent: rotating
## the local pose about it turns the bone about that skeleton axis at its own joint.
func _axis(bone: int, axis: Vector3) -> Vector3:
	var key := Vector2i(bone,int(axis.x*4 + axis.y*2 + axis.z))
	if not axes.has(key):
		var parent := skeleton.get_bone_parent(bone)
		var frame := skeleton.get_bone_global_rest(parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY
		axes[key] = (frame.inverse()*axis).normalized()
	return axes[key]


func _turn(name: String, turns: Array) -> void:
	var bone := int(bones.get(name,-1))
	if bone < 0:
		return
	var q: Quaternion = rest[bone]
	for t: Array in turns:
		if absf(float(t[1])) > 1e-5:
			q = Quaternion(_axis(bone,t[0]),float(t[1]))*q
	skeleton.set_bone_pose_rotation(bone,q)


## Advances the animation by `delta` seconds (called by the owner, so it can be throttled).
func advance(delta: float) -> void:
	if skeleton == null:
		return
	age += delta
	if not animate:
		skeleton.reset_bone_poses()
		pivot.position.y = BODY_CENTRE
		return
	var wobble := 1.0 + variation*noise.get_noise_1d(age*3.0)
	phase += delta*flap_frequency*lerpf(0.75,1.15,clampf(effort - 0.3,0.0,1.0))*wobble
	var amp := flap_amplitude*lerpf(0.65,1.2,clampf(effort - 0.3,0.0,1.0))*(1.0 + 0.5*variation*noise.get_noise_1d(age*1.7 + 40.0))
	for side_index in range(2):
		var side := 1.0 if side_index == 0 else -1.0
		var chain: Array = WING_LEFT if side_index == 0 else WING_RIGHT
		# A banked turn: the lower wing strokes a little less, the upper one a little more.
		var lean := 1.0 - 0.25*clampf(bank*side,-1.0,1.0)
		for k in range(chain.size()):
			var s := sin(TAU*(phase - k*outer_wing_delay))
			var stroke := (s*0.6 if s > 0.0 else s)*amp*lean
			var share: float = [1.0, 0.45, 0.3, 0.25][k]
			var sweep := 0.18*cos(TAU*(phase - k*outer_wing_delay))*(1.0 if k == 0 else 0.4)
			_turn(chain[k],[[Vector3.BACK,side*stroke*share], [Vector3.UP,side*sweep*amp]])
	# The body rises a little on each downstroke and drifts slowly; the pivot carries it.
	var lift := 0.35*hover_amplitude*sin(TAU*phase + 0.6) + hover_amplitude*sin(age*1.1)
	pivot.position.y = BODY_CENTRE + lift
	# Tail: a slow travelling wave, bent towards the outside of a turn.
	for i in range(TAIL.size()):
		var wave := 0.07*sin(age*1.6 - i*0.55) - 0.05*clampf(turn,-1.5,1.5)
		var droop := 0.03*sin(TAU*phase - i*0.3)
		_turn(TAIL[i],[[Vector3.UP,wave], [Vector3.RIGHT,droop]])
	# Legs trail a little in flight; arms tuck slightly; the head stays level against the bank.
	for leg: Array in [LEG_LEFT, LEG_RIGHT]:
		_turn(leg[0],[[Vector3.RIGHT,0.28 + 0.04*sin(age*2.0)]])
	_turn(NECK,[[Vector3.BACK,-0.35*bank], [Vector3.UP,0.12*clampf(turn,-1.5,1.5)]])
	_turn(HEAD,[[Vector3.RIGHT,0.04*sin(TAU*phase + 1.2)]])


func _process(delta: float) -> void:
	# Without a flight controller (showcase, reuse elsewhere) Pufi animates on his own.
	if not has_meta("driven"):
		advance(delta)
