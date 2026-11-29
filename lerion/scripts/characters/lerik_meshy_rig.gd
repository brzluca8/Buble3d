extends "res://scripts/board/part_rig.gd"
## Lerik built in Meshy (skinned mesh, Mixamo skeleton, one real clip "Running"), driven by the
## game's LerikAnimator exactly like the procedural rig: the animator writes a pose Dictionary to
## apply() and reports its state to drive_state(). Presentation only; it never reads or writes the save.
##
## Three layers, in this order every frame:
##   1. skeletal clip   "Running" (from the GLB) while Lerik runs on the board, its cycle locked to
##                      the distance travelled; otherwise "Repaus", the model's own rest pose taken
##                      from the skeleton (no invented motion). Cross-faded by the AnimationPlayer.
##   2. bone layer      the animator's head, ear, tail, arm and leg channels rotate the matching
##                      bones of the imported skeleton (bones that exist in the GLB only). Arms and
##                      legs are left to "Running" while it plays.
##   3. root            lift, lean, roll, twist, squash (part_rig.gd), as for every character.
## Channels with no bone in this model (eyes, lids, brows, mouth, goggles, bandana point, reach)
## are accepted and ignored. See docs/ETAPA_4_7_1_LERIK_MESHY.md.
const RUN_CLIP := "Running"
const REST_CLIP := "Repaus"
const LIBRARY := "lerik"
## Bones of the imported skeleton (names as Godot imports them: ":" becomes "_").
const BONE_HEAD := "mixamorig_Head"
const BONE_NECK := "mixamorig_Neck"
## [x < 0 side, x > 0 side]: the procedural rig's "_l" channels are its x < 0 side.
const BONE_ARMS := ["mixamorig_RightArm", "mixamorig_LeftArm"]
const BONE_LEGS := ["mixamorig_RightUpLeg", "mixamorig_LeftUpLeg"]
const BONE_EARS := ["Bone_065", "Bone_061"]
const BONE_TAIL := ["Bone_008", "Bone_007", "Bone_006"]
## The A-pose arms already hang 45° out: a full "raise" of the old clips (up to 2.85 rad) is
## limited so the arms stop above the head instead of folding behind it.
const RAISE_LIMIT := 2.1
const FADE := 0.18
## Weight clean-up (see _separate_limbs): bones of the arms, and the bones the gloves touch at rest.
const ARM_WORDS := ["Arm", "Hand"]
const ARM_EXTRA := ["Bone_024", "Bone_054", "Bone_055", "Bone_056", "Bone_057"]
const CONTACT := ["mixamorig_Hips", "mixamorig_LeftUpLeg", "mixamorig_RightUpLeg", "mixamorig_LeftLeg", "mixamorig_RightLeg",
	"mixamorig_Head", "mixamorig_Neck", "Bone_008", "Bone_061", "Bone_065"]
## Seconds of "Running" per metre of board travelled for one full cycle (two footfalls) per 0.9 m.
const CYCLE_METRES := 0.9

var skeleton: Skeleton3D
var player: AnimationPlayer
var bones := {}
var rest := {}
var animated := {}
var last_pose: Dictionary = {}
var run_weight := 0.0
var limb_weight := 1.0
var _state := 0
var _phase := 0.0
var _jump := 0.0
var _frame := -1
var _clock := 0
## Vertices whose weights were separated (arm or body), for the documentation and the tests.
var separated := 0
## Triangles that joined a glove to the hips or a shoulder to the head (removed, see _separate_limbs).
var unbridged := 0


func _ready() -> void:
	super()
	skeleton = find_children("*","Skeleton3D",true,false)[0]
	var players := find_children("*","AnimationPlayer",true,false)
	player = players[0]
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for i in range(skeleton.get_bone_count()):
		bones[skeleton.get_bone_name(i)] = i
		rest[i] = skeleton.get_bone_rest(i)
	var run := player.get_animation(RUN_CLIP)
	run.loop_mode = Animation.LOOP_LINEAR
	for t in range(run.get_track_count()):
		var path := str(run.track_get_path(t))
		animated[path.get_slice(":",1)] = true
	# "Repaus": the skeleton's own rest pose on every bone "Running" moves, so the cross-fade has a
	# real target. One key per track; nothing is invented.
	var still := Animation.new()
	still.length = 0.1
	still.loop_mode = Animation.LOOP_LINEAR
	for t in range(run.get_track_count()):
		var path := run.track_get_path(t)
		var bone := int(bones.get(str(path).get_slice(":",1),-1))
		if bone < 0:
			continue
		var kind := run.track_get_type(t)
		var track := still.add_track(kind)
		still.track_set_path(track,path)
		var r: Transform3D = rest[bone]
		match kind:
			Animation.TYPE_POSITION_3D: still.position_track_insert_key(track,0.0,r.origin)
			Animation.TYPE_ROTATION_3D: still.rotation_track_insert_key(track,0.0,r.basis.get_rotation_quaternion())
			Animation.TYPE_SCALE_3D: still.scale_track_insert_key(track,0.0,r.basis.get_scale())
	var library := AnimationLibrary.new()
	library.add_animation(REST_CLIP,still)
	player.add_animation_library(LIBRARY,library)
	player.play(LIBRARY + "/" + REST_CLIP)
	player.advance(0.0)
	_separate_limbs()


## The Meshy auto-rig gives the gloves (which touch the hips at rest) some weight on the hips and
## legs, and the shoulders some weight on the head: raising an arm then stretched a brown strip from
## the glove to the hip. Each vertex shared between an arm and one of those contact bones is given to
## the side that dominates it; shoulder and spine blends are kept. The GLB file is not changed: the
## mesh is rebuilt in memory with the same vertices, normals, UVs and material.
func _separate_limbs() -> void:
	for mesh: MeshInstance3D in find_children("*","MeshInstance3D",true,false):
		if mesh.skin == null:
			continue
		var names: Array[String] = []
		for b in range(mesh.skin.get_bind_count()):
			var bind_name := str(mesh.skin.get_bind_name(b))
			names.append(bind_name if bind_name != "" else skeleton.get_bone_name(mesh.skin.get_bind_bone(b)))
		var built := ArrayMesh.new()
		for s in range(mesh.mesh.get_surface_count()):
			var arrays := mesh.mesh.surface_get_arrays(s)
			var ids: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var per := ids.size()/maxi(1,(arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
			var owner := PackedInt32Array()
			owner.resize(ids.size()/per)
			for vtx in range(ids.size()/per):
				var arm := 0.0
				var contact := 0.0
				for k in range(per):
					var w := weights[vtx*per + k]
					var name := names[ids[vtx*per + k]]
					if _is_arm(name):
						arm += w
					elif name in CONTACT:
						contact += w
				owner[vtx] = 1 if arm > 0.5 else (-1 if contact > 0.5 else 0)
				if arm <= 0.0 or contact <= 0.0:
					continue
				separated += 1
				var drop_arm := contact > arm
				var total := 0.0
				for k in range(per):
					var name := names[ids[vtx*per + k]]
					if (drop_arm and _is_arm(name)) or (not drop_arm and name in CONTACT):
						weights[vtx*per + k] = 0.0
					total += weights[vtx*per + k]
				for k in range(per):
					weights[vtx*per + k] /= maxf(total,1e-6)
			arrays[Mesh.ARRAY_WEIGHTS] = weights
			# The generated surface is fused where a glove touches the hips: those few triangles
			# join an arm vertex to a hip vertex and would stretch into a strip when the arm moves.
			# They are collapsed (hidden at rest by the contact itself).
			var tris: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for t in range(tris.size()/3):
				var a := owner[tris[t*3]]
				var b := owner[tris[t*3 + 1]]
				var c := owner[tris[t*3 + 2]]
				if maxi(a,maxi(b,c)) == 1 and mini(a,mini(b,c)) == -1:
					tris[t*3 + 1] = tris[t*3]
					tris[t*3 + 2] = tris[t*3]
					unbridged += 1
			# The imported material stays as it is (double-sided): through the few openings left
			# under the gloves one sees the inside of the glove, not the background.
			arrays[Mesh.ARRAY_INDEX] = tris
			built.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
			built.surface_set_material(s,mesh.mesh.surface_get_material(s))
		mesh.mesh = built


static func _is_arm(name: String) -> bool:
	if name in ARM_EXTRA:
		return true
	for word: String in ARM_WORDS:
		if name.contains(word) and not name.contains("Shoulder"):
			return true
	return false


## State from LerikAnimator (State enum: 0 IDLE, 1 WATCH, 2 RUN), the run cycle (one unit per two
## footfalls) and the final jump (0..1).
func drive_state(state: int, _clip: String, phase: float, jump: float) -> void:
	_state = state
	_phase = phase
	_jump = jump


func clip_name() -> String:
	return player.current_animation.get_slice("/",1) if player.current_animation.contains("/") else player.current_animation


func apply(pose: Dictionary) -> void:
	last_pose = pose
	var running := _state == 2 and _jump < 0.25
	var frame := Engine.get_process_frames()
	var delta := get_process_delta_time() if frame != _frame else 0.0
	_frame = frame
	var target := RUN_CLIP if running else LIBRARY + "/" + REST_CLIP
	if player.current_animation != target:
		player.play(target,FADE)
		if running:
			player.seek(fposmod(_phase,1.0)*player.current_animation_length,false)
	if running:
		# Keep the clip's cycle locked to the board: correct the drift towards the run phase.
		var want := fposmod(_phase,1.0)*player.current_animation_length
		var err := wrapf(want - player.current_animation_position,-0.5*player.current_animation_length,0.5*player.current_animation_length)
		player.speed_scale = clampf(1.0 + err*4.0,0.5,1.6)
	else:
		player.speed_scale = 1.0
	player.advance(delta)
	run_weight = move_toward(run_weight,1.0 if running else 0.0,delta/FADE if delta > 0.0 else 0.0)
	limb_weight = 1.0 - run_weight
	_bone_layer(pose)
	# The clip has its own bounce: the animator's run bob is reduced while it plays.
	var root := pose.duplicate()
	if run_weight > 0.0:
		root.lift = v(pose,"lift")*(1.0 - 0.7*run_weight)
		root.squash = v(pose,"squash")*(1.0 - 0.7*run_weight)
	apply_root(root)


func _bone_layer(pose: Dictionary) -> void:
	for name: String in BONE_EARS + BONE_TAIL:
		_reset(name)
	var neck_share := 0.35
	var yaw := v(pose,"head_yaw")
	var pitch := v(pose,"head_pitch")
	var roll := v(pose,"head_roll")
	_turn(BONE_NECK,Basis(Vector3.UP,yaw*neck_share)*Basis(Vector3.RIGHT,pitch*neck_share)*Basis(Vector3.BACK,roll*neck_share))
	_turn(BONE_HEAD,Basis(Vector3.UP,yaw*(1.0 - neck_share))*Basis(Vector3.RIGHT,pitch*(1.0 - neck_share))*Basis(Vector3.BACK,roll*(1.0 - neck_share)))
	for i in range(2):
		var side := -1.0 if i == 0 else 1.0
		var tag := "_l" if i == 0 else "_r"
		var flick := v(pose,"ear" + tag)
		_turn(BONE_EARS[i],Basis(Vector3.BACK,-side*flick)*Basis(Vector3.RIGHT,-v(pose,"ear_back")))
		if limb_weight > 0.001:
			var w := limb_weight
			var raise := clampf(v(pose,"raise" + tag),-0.6,RAISE_LIMIT)
			_turn(BONE_ARMS[i],Basis(Vector3.UP,-side*v(pose,"cross" + tag)*w)*Basis(Vector3.BACK,side*raise*w)*Basis(Vector3.RIGHT,v(pose,"arm" + tag)*w))
			_turn(BONE_LEGS[i],Basis(Vector3.RIGHT,v(pose,"leg" + tag)*w))
	# The tail follows the animator's spring channels, spread over the first three bones.
	var tail := Basis(Vector3.UP,v(pose,"tail_yaw")/3.0)*Basis(Vector3.RIGHT,v(pose,"tail_pitch")/3.0)
	for name: String in BONE_TAIL:
		_turn(name,tail)


## Bones that no clip animates start from their rest pose every frame (the layer is absolute).
func _reset(name: String) -> void:
	var bone := int(bones.get(name,-1))
	if bone >= 0 and not animated.has(name):
		var r: Transform3D = rest[bone]
		skeleton.set_bone_pose_rotation(bone,r.basis.get_rotation_quaternion())


## Rotates a bone by `turn`, given in the character's space (+Y up, +Z forward), about its joint.
func _turn(name: String, turn: Basis) -> void:
	var bone := int(bones.get(name,-1))
	if bone < 0 or turn.is_equal_approx(Basis.IDENTITY):
		return
	var parent := skeleton.get_bone_parent(bone)
	var frame := skeleton.get_bone_global_pose(parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY
	var local := Basis(skeleton.get_bone_pose_rotation(bone))
	skeleton.set_bone_pose_rotation(bone,((frame.inverse()*turn*frame)*local).get_rotation_quaternion())


## Transform of the head bone in the character's space (tools and tests; same role as `head`).
func head_transform() -> Transform3D:
	return skeleton.get_bone_global_pose(int(bones[BONE_HEAD]))


## Compatibility with the Etapa 2 API (stride, crouch, cheer, glance), used by older tools.
func pose(stride: float, crouch: float, cheer: float, glance := 0.0) -> void:
	apply({"lift": position.y - rest_position.y, "lean": rotation.x, "roll": rotation.z, "twist": rotation.y,
		"squash": 1.0 - scale.y/maxf(0.001,rest_scale.y),
		"arm_l": -stride*0.8 - 0.1*crouch, "arm_r": stride*0.8 - 0.1*crouch, "raise_l": cheer*2.0, "raise_r": cheer*2.0,
		"leg_l": stride*0.7 + crouch*0.3, "leg_r": -stride*0.7 + crouch*0.3,
		"head_yaw": glance, "head_pitch": crouch*0.20 - cheer*0.19, "head_roll": stride*0.07 + cheer*0.09})


## Simple breathing idle (kept for tools); the game uses LerikAnimator.
func idle(age: float) -> void:
	var breath := sin(age*2.35)
	var look := sin(age*0.83)*smoothstep(0.12,0.88,sin(age*0.49))
	apply({"lift": 0.004 + 0.015*breath, "lean": 0.012*breath, "twist": 0.025*look,
		"arm_l": -0.03*breath, "arm_r": 0.03*breath, "leg_l": 0.035*breath, "leg_r": -0.035*breath,
		"head_yaw": 0.2*look, "head_pitch": 0.009*(breath + 1.0), "head_roll": 0.003*breath})
