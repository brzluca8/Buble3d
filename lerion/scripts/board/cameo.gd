extends Node3D
## A short, contextual appearance of Pongo or Pufi on the map. It pops in, plays one authored
## clip, emits `event` at marked moments (hits, sneezes, cheers) so the scene can add effects
## and sound, then pops out and frees itself. Rare by design; never blocks input or state.
signal event(name: String, at: Vector3)
const Animator := preload("res://scripts/board/lerik_animator.gd")
const MODELS := {"pongo": preload("res://assets/board/pongo.glb"), "pufi": preload("res://assets/board/pufi.glb")}
const RIG := preload("res://scripts/board/cameo_rig.gd")
## Clips: [duration, keys, events]. `pop` scales the whole character in and out.
const CLIPS := {
	"pongo_build": [2.5, [
		[0.0, {"pop": 0.0, "lift": 0.5}],
		[0.18, {"pop": 1.12, "lift": 0.0, "squash": 0.22}],
		[0.3, {"pop": 1.0, "squash": 0.0}],
		[0.45, {"pop": 1.0, "raise_r": 2.4, "arm_r": -0.4, "hammer": 0.5, "head_pitch": -0.12}],
		[0.58, {"pop": 1.0, "raise_r": 0.5, "arm_r": -1.3, "hammer": -0.7, "squash": 0.08, "head_pitch": 0.15}],
		[0.72, {"pop": 1.0, "raise_r": 2.4, "arm_r": -0.4, "hammer": 0.5}],
		[0.85, {"pop": 1.0, "raise_r": 0.5, "arm_r": -1.3, "hammer": -0.7, "squash": 0.08, "head_pitch": 0.15}],
		[1.05, {"pop": 1.0, "raise_r": 2.9, "arm_r": 0.2, "hammer": 0.9, "lean": -0.15, "lift": 0.06, "head_pitch": -0.2}],
		[1.22, {"pop": 1.0, "raise_r": 0.3, "arm_r": -1.5, "hammer": -1.0, "squash": 0.26, "lean": 0.2, "head_pitch": 0.25}],
		[1.38, {"pop": 1.0, "raise_r": 0.3, "raise_l": 2.4, "arm_l": -1.2, "leg_l": -0.7, "lift": 0.16, "roll": 0.22, "head_roll": -0.3, "blink": 1.0}],
		[1.55, {"pop": 1.0, "raise_l": 2.2, "arm_l": -1.1, "leg_r": -0.7, "lift": 0.12, "roll": -0.22, "head_roll": 0.3, "blink": 1.0}],
		[1.72, {"pop": 1.0, "raise_l": 2.4, "arm_l": -1.2, "leg_l": -0.6, "lift": 0.14, "roll": 0.18, "head_roll": -0.25}],
		[1.92, {"pop": 1.0, "raise_l": 2.7, "raise_r": 2.7, "lift": 0.3, "squash": -0.12, "head_pitch": -0.25}],
		[2.1, {"pop": 1.0, "squash": 0.15, "lift": 0.0}],
		[2.3, {"pop": 1.06}],
		[2.5, {"pop": 0.0, "lift": 0.3}]],
		[[0.58, "hit"], [0.85, "hit"], [1.22, "big_hit"], [1.92, "cheer"]]],
	"pufi_sneeze": [2.3, [
		[0.0, {"pop": 0.0, "lift": 1.8}],
		[0.25, {"pop": 1.0, "lift": 1.15}],
		[0.5, {"pop": 1.0, "lift": 1.05, "head_pitch": -0.2, "squash": -0.08}],
		[0.72, {"pop": 1.0, "lift": 1.08, "head_pitch": -0.38, "squash": -0.16, "blink": 1.0}],
		[0.84, {"pop": 1.0, "lift": 1.0, "head_pitch": 0.45, "squash": 0.24, "lean": 0.3, "blink": 1.0}],
		[1.02, {"pop": 1.0, "lift": 1.25, "shift_z": -0.35, "roll": 0.45, "head_roll": 0.2}],
		[1.3, {"pop": 1.0, "lift": 1.15, "shift_z": -0.2, "head_roll": 0.25, "blink": 1.0, "raise_l": 1.4, "raise_r": 1.4}],
		[1.55, {"pop": 1.0, "lift": 1.25, "twist": 0.0}],
		[1.95, {"pop": 1.0, "lift": 1.4, "twist": 6.283}],
		[2.1, {"pop": 1.0, "lift": 1.7, "twist": 6.283}],
		[2.3, {"pop": 0.0, "lift": 2.3, "twist": 6.283}]],
		[[0.84, "sneeze"]]],
	"pufi_orbit": [2.6, [
		[0.0, {"pop": 0.0, "lift": 0.6}],
		[0.3, {"pop": 1.0, "lift": 0.4}],
		[1.6, {"pop": 1.0, "lift": 0.7, "roll": -0.3}],
		[1.85, {"pop": 1.0, "lift": 0.6, "head_pitch": -0.35, "squash": -0.15, "blink": 1.0}],
		[1.98, {"pop": 1.0, "lift": 0.55, "head_pitch": 0.45, "squash": 0.22, "lean": 0.3, "blink": 1.0}],
		[2.25, {"pop": 1.0, "lift": 0.9, "raise_l": 1.6, "raise_r": 1.6}],
		[2.6, {"pop": 0.0, "lift": 1.6}]],
		[[1.98, "sneeze"]]],
}
var character := "pongo"
var clip := ""
var time := 0.0
var rig: Node3D
var model: Node3D
var base_scale := 1.0
var fired := {}
var orbit_center := Vector3.ZERO
var orbit := false
var speed := 1.0
var shovel: MeshInstance3D
var sack: Node3D
var sack_size := 1.0
var data: Array = []


func start(who: String, name: String, at: Vector3, look_at_point: Vector3, size := 1.0) -> void:
	# Etapa 4.7.2: while this Pufi is on stage the ambient Meshy Pufi steps aside (one Pufi at a time).
	if who == "pufi":
		add_to_group("pufi_on_stage")
	character = who
	clip = name
	base_scale = size
	model = MODELS[who].instantiate()
	add_child(model)
	model.set_script(RIG)
	rig = model
	rig.character = who
	rig.rest_scale = Vector3.ONE*size
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.roughness = 0.68
	paint.metallic_specular = 0.3
	paint.rim_enabled = true
	paint.rim = 0.25
	paint.rim_tint = 0.5
	for part: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		part.material_override = paint
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	data = clip_data(name)
	if name.begins_with("pongo_dig"):
		_add_props(name)
	global_position = at
	var to := look_at_point - at
	rotation.y = atan2(to.x,to.z)
	_evaluate()


func length() -> float:
	return float(data[0])


## Jumps to the end of the clip (skip): remaining events are emitted at once so the scene settles.
func finish_now() -> void:
	time = float(data[0])


# ---- Etapa 4.7 clips: Pufi's attack and Pongo's heist ---------------------------------------------

## Clip data by name: the authored CLIPS, or the raid clips composed from shared phases.
static func clip_data(name: String) -> Array:
	if CLIPS.has(name):
		return CLIPS[name]
	match name:
		"pufi_attack_hit", "pufi_attack_blocked":
			return _pufi_attack(name.ends_with("hit"))
		"pongo_dig_small", "pongo_dig_big", "pongo_dig_jackpot":
			return _pongo_dig(name.trim_prefix("pongo_dig_"))
	return CLIPS["pufi_sneeze"]


## Pufi flies in, hovers near the target, puffs up to charge, breathes a magic bolt (event "fire"),
## then either cheers (hit) or is knocked back by the shield flash and shakes his head (blocked).
static func _pufi_attack(hit: bool) -> Array:
	var keys := [
		[0.0, {"pop": 0.0, "lift": 2.4, "shift_z": -1.4}],
		[0.35, {"pop": 1.0, "lift": 1.7, "shift_z": -0.9, "roll": 0.2}],
		[0.8, {"pop": 1.0, "lift": 1.3, "shift_z": -0.2, "roll": -0.15}],
		[1.05, {"pop": 1.0, "lift": 1.25, "shift_z": 0.0, "head_pitch": -0.1}],
		[1.35, {"pop": 1.0, "lift": 1.32, "squash": -0.16, "head_pitch": -0.42, "raise_l": 1.3, "raise_r": 1.3, "blink": 1.0}],
		[1.62, {"pop": 1.0, "lift": 1.36, "squash": -0.2, "head_pitch": -0.5, "raise_l": 1.5, "raise_r": 1.5, "blink": 1.0}],
		[1.8, {"pop": 1.0, "lift": 1.22, "squash": 0.28, "head_pitch": 0.5, "lean": 0.32, "shift_z": 0.12}],
		[2.05, {"pop": 1.0, "lift": 1.3, "squash": 0.0, "head_pitch": 0.1, "lean": 0.05, "shift_z": -0.2}]]
	var events := [[1.12, "charge"], [1.8, "fire"]]
	if hit:
		keys += [
			[2.5, {"pop": 1.0, "lift": 1.32, "shift_z": -0.15}],
			[2.75, {"pop": 1.0, "lift": 1.7, "raise_l": 2.6, "raise_r": 2.6, "squash": -0.14, "blink": 1.0}],
			[3.15, {"pop": 1.0, "lift": 1.55, "twist": 6.283, "raise_l": 2.2, "raise_r": 2.2}],
			[3.5, {"pop": 1.0, "lift": 1.62, "twist": 6.283, "head_roll": 0.25}],
			[3.75, {"pop": 1.06, "lift": 1.8, "twist": 6.283}],
			[4.2, {"pop": 0.0, "lift": 2.6, "twist": 6.283, "shift_z": -1.0}]]
		events += [[2.75, "cheer"]]
	else:
		keys += [
			[2.4, {"pop": 1.0, "lift": 1.3, "shift_z": -0.2}],
			[2.55, {"pop": 1.0, "lift": 1.45, "shift_z": -0.75, "lean": -0.45, "roll": 0.35, "squash": -0.12, "blink": 1.0}],
			[2.85, {"pop": 1.0, "lift": 1.2, "shift_z": -0.7, "roll": -0.3, "head_roll": 0.4, "blink": 1.0}],
			[3.1, {"pop": 1.0, "lift": 1.25, "shift_z": -0.7, "roll": 0.25, "head_roll": -0.4, "head_yaw": 0.4}],
			[3.3, {"pop": 1.0, "lift": 1.25, "shift_z": -0.7, "head_yaw": -0.45}],
			[3.5, {"pop": 1.0, "lift": 1.25, "shift_z": -0.7, "head_yaw": 0.45}],
			[3.75, {"pop": 1.0, "lift": 1.3, "shift_z": -0.7, "raise_l": 1.0, "raise_r": 1.0, "head_pitch": 0.2, "squash": 0.1}],
			[4.2, {"pop": 0.0, "lift": 2.3, "shift_z": -1.6}]]
		events += [[2.45, "bounce"], [3.75, "shrug"]]
	return [4.2, keys, events]


## Pongo sneaks in, looks left and right, digs beside the building (events "dig"), spots the glint,
## opens the sack and fills it, lifts it and runs off. Big: a heavier sack and a struggle. Jackpot: a
## pillar of light, a huge sack and an almost-fall before the getaway.
static func _pongo_dig(outcome: String) -> Array:
	var keys := [
		[0.0, {"pop": 0.0, "lift": 0.4, "shift_x": -1.6}],
		[0.25, {"pop": 1.0, "lift": 0.18, "shift_x": -1.2, "leg_l": -0.6}],
		[0.45, {"pop": 1.0, "lift": 0.05, "shift_x": -0.7, "leg_r": -0.6, "lean": 0.2}],
		[0.65, {"pop": 1.0, "lift": 0.0, "shift_x": 0.0, "lean": 0.12, "squash": 0.1}],
		[0.95, {"pop": 1.0, "head_yaw": -0.7, "lean": 0.1}],
		[1.25, {"pop": 1.0, "head_yaw": 0.7, "lean": 0.1}],
		[1.45, {"pop": 1.0, "head_yaw": 0.0, "blink": 1.0}]]
	var events := []
	var t := 1.45
	for stroke in range(3):
		keys.append([t + 0.18, {"pop": 1.0, "raise_r": 0.9, "arm_r": 0.5, "lean": -0.05, "hammer": 0.3}])
		keys.append([t + 0.36, {"pop": 1.0, "raise_r": 0.2, "arm_r": -0.9, "lean": 0.32, "squash": 0.14, "hammer": -0.3}])
		events.append([t + 0.36, "dig"])
		t += 0.42
	keys.append([t + 0.15, {"pop": 1.0, "lift": 0.14, "head_pitch": 0.35, "blink": 1.0, "squash": -0.12}])
	events.append([t + 0.1, "glint"])
	t += 0.4
	keys.append([t, {"pop": 1.0, "sack": 0.0, "raise_l": 1.2, "arm_l": -0.6, "lean": 0.18}])
	events.append([t, "sack"])
	keys.append([t + 0.5, {"pop": 1.0, "sack": 1.0, "raise_l": 1.0, "arm_l": -0.5, "raise_r": 0.6, "arm_r": -0.8, "lean": 0.25}])
	t += 0.5
	match outcome:
		"big":
			keys += [[t + 0.25, {"pop": 1.0, "sack": 1.0, "raise_l": 2.3, "squash": 0.22, "lean": -0.1, "roll": 0.14}],
				[t + 0.5, {"pop": 1.0, "sack": 1.0, "raise_l": 2.4, "squash": 0.18, "roll": -0.14}],
				[t + 0.75, {"pop": 1.0, "sack": 1.0, "raise_l": 2.5, "squash": 0.08, "roll": 0.08, "head_pitch": -0.2}]]
			events.append([t + 0.25, "lift"])
			t += 0.85
		"jackpot":
			keys += [[t + 0.2, {"pop": 1.0, "sack": 1.0, "raise_l": 2.6, "raise_r": 2.6, "lift": 0.25, "squash": -0.15, "blink": 1.0}],
				[t + 0.55, {"pop": 1.0, "sack": 1.0, "raise_l": 2.4, "squash": 0.26, "roll": 0.42, "lean": -0.2}],
				[t + 0.85, {"pop": 1.0, "sack": 1.0, "raise_l": 2.4, "squash": 0.2, "roll": -0.35, "leg_l": -0.7, "head_roll": 0.3}],
				[t + 1.1, {"pop": 1.0, "sack": 1.0, "raise_l": 2.5, "squash": 0.1, "roll": 0.12, "leg_r": -0.6}],
				[t + 1.35, {"pop": 1.0, "sack": 1.0, "raise_l": 2.6, "raise_r": 2.6, "lift": 0.2, "squash": -0.1}]]
			events += [[t + 0.05, "jackpot"], [t + 0.55, "lift"], [t + 0.85, "wobble"]]
			t += 1.45
		_:
			keys.append([t + 0.3, {"pop": 1.0, "sack": 1.0, "raise_l": 2.4, "lift": 0.08, "head_pitch": -0.15}])
			events.append([t + 0.3, "lift"])
			t += 0.4
	# Getaway: quick steps to the side, then out.
	for step in range(4):
		keys.append([t + 0.15*(step + 1), {"pop": 1.0, "sack": 1.0, "raise_l": 2.4, "shift_x": 0.45*(step + 1),
			"leg_l": -0.7 if step % 2 == 0 else 0.3, "leg_r": 0.3 if step % 2 == 0 else -0.7, "lift": 0.1 if step % 2 == 0 else 0.0, "lean": 0.18}])
	events.append([t + 0.15, "run"])
	t += 0.75
	keys.append([t, {"pop": 0.0, "sack": 1.0, "shift_x": 2.6, "lift": 0.2}])
	return [t, keys, events]


## Pongo's heist props: a shovel replaces the hammer in his right paw; a coin sack hangs from the left.
func _add_props(name: String) -> void:
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color("#8b5a33")
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color("#a9b4c0")
	steel.metallic = 0.5
	steel.roughness = 0.35
	shovel = MeshInstance3D.new()
	shovel.name = "Lopata"
	var handle := CylinderMesh.new()
	handle.top_radius = 0.028
	handle.bottom_radius = 0.028
	handle.height = 0.78
	handle.radial_segments = 6
	handle.material = wood
	shovel.mesh = handle
	var blade := MeshInstance3D.new()
	var plate := BoxMesh.new()
	plate.size = Vector3(0.2, 0.22, 0.03)
	plate.material = steel
	blade.mesh = plate
	blade.position = Vector3(0, -0.46, 0)
	shovel.add_child(blade)
	var grip := MeshInstance3D.new()
	var bar := BoxMesh.new()
	bar.size = Vector3(0.16, 0.04, 0.04)
	bar.material = wood
	grip.mesh = bar
	grip.position = Vector3(0, 0.39, 0)
	shovel.add_child(grip)
	model.add_child(shovel)
	var hammer := model.find_child("Ciocan", true, false) as Node3D
	if hammer:
		hammer.hide()
	sack_size = {"pongo_dig_small": 0.75, "pongo_dig_big": 1.15, "pongo_dig_jackpot": 1.6}.get(name, 1.0)
	sack = Node3D.new()
	sack.name = "Sac"
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = Color("#c79a5b")
	cloth.roughness = 0.95
	var bag := MeshInstance3D.new()
	var body := SphereMesh.new()
	body.radius = 0.2
	body.height = 0.36
	body.radial_segments = 10
	body.rings = 5
	body.material = cloth
	bag.mesh = body
	bag.position = Vector3(0, -0.2, 0)
	sack.add_child(bag)
	var tie := MeshInstance3D.new()
	var knot := CylinderMesh.new()
	knot.top_radius = 0.07
	knot.bottom_radius = 0.04
	knot.height = 0.1
	knot.material = cloth
	tie.mesh = knot
	tie.position = Vector3(0, 0.0, 0)
	sack.add_child(tie)
	var coin := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.07
	disc.bottom_radius = 0.07
	disc.height = 0.02
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color("#ffd35a")
	gold.metallic = 0.7
	gold.roughness = 0.3
	gold.emission_enabled = true
	gold.emission = Color("#ffb52e")
	gold.emission_energy_multiplier = 0.4
	disc.material = gold
	coin.mesh = disc
	coin.position = Vector3(0.05, 0.07, 0.03)
	coin.rotation.x = 1.1
	sack.add_child(coin)
	sack.scale = Vector3.ONE*0.001
	model.add_child(sack)
	for part: MeshInstance3D in [shovel, blade, grip, bag, tie, coin]:
		part.set_meta("prop", true)


func _place_props(pose: Dictionary) -> void:
	if shovel == null:
		return
	var right := model.find_child("BratDrept", true, false) as Node3D
	var left := model.find_child("BratStang", true, false) as Node3D
	# Shovel held at the grip, swinging about it like the hammer; the blade points down.
	var grip := Vector3(0.42, 0.3, 0.12)
	var swing := RIG.hinge(grip, Basis(Vector3.RIGHT, float(pose.get("hammer", 0.0))))
	shovel.transform = right.transform*swing*Transform3D(Basis(Vector3.RIGHT, 0.25), grip + Vector3(0, 0.02, 0))
	var fill := clampf(float(pose.get("sack", 0.0)), 0.0, 1.0)
	sack.visible = fill > 0.01
	sack.transform = left.transform*Transform3D(Basis.from_scale(Vector3.ONE*maxf(0.001, fill)*sack_size), Vector3(-0.42, 0.28, 0.08))


## Pufi's orbit: circles `center` once while the clip plays, facing along the path.
func circle(center: Vector3) -> void:
	orbit = true
	orbit_center = center


func _process(delta: float) -> void:
	if rig == null:
		return
	time += delta*speed
	_evaluate()
	for item: Array in data[2]:
		if time >= float(item[0]) and not fired.has(item[1] + str(item[0])):
			fired[item[1] + str(item[0])] = true
			event.emit(str(item[1]),global_position + Vector3.UP*(0.9 if character == "pongo" else 1.4))
	if time >= float(data[0]):
		queue_free()


func _evaluate() -> void:
	var pose := Animator.sample_keys(data[1],time)
	if pose.has("twist"):
		pose = pose.duplicate()
		pose.twist = wrapf(float(pose.twist),-PI,PI)
	if character == "pufi":
		pose["wings"] = 0.5 + 0.5*sin(time*26.0)
		pose["tail_yaw"] = 0.3*sin(time*6.0)
	pose["blink"] = maxf(float(pose.get("blink",0.0)),1.0 if fposmod(time,2.7) < 0.12 else 0.0)
	var pop := float(pose.get("pop",1.0))
	rig.rest_scale = Vector3.ONE*base_scale*maxf(0.001,pop)
	rig.apply(pose)
	_place_props(pose)
	if orbit:
		var u := clampf(time/float(data[0]),0.0,1.0)
		var a := u*TAU*1.15 - PI*0.5
		var radius := 1.9 - 0.6*u
		global_position = orbit_center + Vector3(cos(a)*radius,0.0,sin(a)*radius)
		rotation.y = atan2(-sin(a),cos(a)) + PI*0.5
