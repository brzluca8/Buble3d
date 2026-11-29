extends SceneTree
## Etapa 4.7.2 / 4.7.2B · Pufi (Meshy) flying round the castle: import, materials, skeleton and bone
## map, the two postures (GROUND_POSE upright, FLIGHT_POSE horizontal, belly down, head up), the
## skinned surfaces (computed per vertex: membranes, tail, neck keep their shape), wing beat, the
## seven states and their transitions (take-off, landing: no jumps), the closed loop and the
## clearance of the horizontal body, off-screen thinning, and the board (Lerik plays exactly as
## before, camera, save, cameos).
## XDG_DATA_HOME=$(mktemp -d) godot --headless --fixed-fps 60 --script tools/check_pufi_flight.gd
const SOURCE := "res://assets/characters/pufi_meshy/source/Meshy_AI_Gogglewing_the_Tiny_Explorer_20261129_character.glb"
const SOURCE_SHA := "4a191eaa318bee7e358c537a012c6a1a1a44934514b82fec2d8f96bc02b8762f"
const PUFI := preload("res://scenes/characters/pufi.tscn")
const Flight := preload("res://scripts/characters/pufi_flight_controller.gd")
const Showcase := preload("res://scripts/characters/lerik_meshy_showcase.gd")
const BOARD := preload("res://scenes/board.tscn")
const Profile := preload("res://scripts/developer/dev_profile.gd")
const Save := preload("res://scripts/board/board_save.gd")
## Models that must stay byte-identical (Pongo, the previous Pufi used by the cameos, both Leriks).
const SHAS := {"res://assets/board/pongo.glb": "445c7181e2aa3d07fadc58c26e535dbd3a4cf06ea2b3c06296b88d98c2404759",
	"res://assets/board/pufi.glb": "114da65fc3dba544100b8ab3daed3840169625cad7fe3be3bfb8d7db57f6de3e",
	"res://assets/board/lerik.glb": "075b41d6e7c73615c0f82b4c0497d608841e2d73dd7fddb141ef30f0dd7c1ba5",
	"res://assets/characters/lerik_meshy/source/Meshy_AI_Vulpoiul_Aventurier_20261129_animated_mixamo_Running.glb": "a0fd4bb2c37a8265b0e6ac492e43ea1a89c6d412408e124e1f74c5f45c42701d"}

var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)


func world_joint(p: Node3D, name: String) -> Vector3:
	var sk: Skeleton3D = p.skeleton
	return sk.global_transform*sk.get_bone_global_pose(sk.find_bone(name)).origin


## Software skinning of Pufi's mesh (rest vs current pose) to measure how the surfaces stretch.
class SkinCheck:
	var skeleton: Skeleton3D
	var verts: PackedVector3Array
	var ids: PackedInt32Array
	var weights: PackedFloat32Array
	var tris: PackedInt32Array
	var binds: Array[Transform3D] = []
	var bones: Array[int] = []
	var regions := {}
	var rest_points: PackedVector3Array

	func _init(pufi: Node3D) -> void:
		skeleton = pufi.skeleton
		var mesh: MeshInstance3D = pufi.find_children("*","MeshInstance3D",true,false)[0]
		var arrays := mesh.mesh.surface_get_arrays(0)
		verts = arrays[Mesh.ARRAY_VERTEX]
		ids = arrays[Mesh.ARRAY_BONES]
		weights = arrays[Mesh.ARRAY_WEIGHTS]
		tris = arrays[Mesh.ARRAY_INDEX]
		for b in range(mesh.skin.get_bind_count()):
			binds.append(mesh.skin.get_bind_pose(b))
			var bone := mesh.skin.get_bind_bone(b)
			bones.append(bone if bone >= 0 else skeleton.find_bone(mesh.skin.get_bind_name(b)))
		var groups := {"membrane aripi": pufi.WING_LEFT + pufi.WING_RIGHT, "coadă": pufi.TAIL, "gât și cap": ["Bone_033", "Bone_032"],
			"picioare": pufi.BONES.leg_l + pufi.BONES.leg_r}
		for region: String in groups:
			var wanted := {}
			for name: String in groups[region]:
				wanted[skeleton.find_bone(name)] = true
			var list := PackedInt32Array()
			for t in range(tris.size()/3):
				var all := true
				for c in range(3):
					var v := tris[t*3 + c]
					var share := 0.0
					for k in range(4):
						if wanted.has(bones[ids[v*4 + k]]):
							share += weights[v*4 + k]
					all = all and share > 0.5
				if all:
					list.append(t)
			regions[region] = list
		rest_points = skin(true)

	func skin(at_rest: bool) -> PackedVector3Array:
		var mats: Array[Transform3D] = []
		for b in range(binds.size()):
			var pose := skeleton.get_bone_global_rest(bones[b]) if at_rest else skeleton.get_bone_global_pose(bones[b])
			mats.append(pose*binds[b])
		var out := PackedVector3Array()
		out.resize(verts.size())
		for v in range(verts.size()):
			var p := Vector3.ZERO
			for k in range(4):
				var w := weights[v*4 + k]
				if w > 0.0:
					p += (mats[ids[v*4 + k]]*verts[v])*w
			out[v] = p
		return out

	## 99th percentile of max(edge / rest edge, rest edge / edge) per region.
	func stretch() -> Dictionary:
		var now := skin(false)
		var result := {}
		for region: String in regions:
			var ratios: Array[float] = []
			for t: int in regions[region]:
				for c in range(3):
					var a := tris[t*3 + c]
					var b := tris[t*3 + (c + 1) % 3]
					var r0 := rest_points[a].distance_to(rest_points[b])
					if r0 < 1e-5:
						continue
					var r1 := now[a].distance_to(now[b])
					ratios.append(maxf(r1/r0,r0/maxf(r1,1e-6)))
			ratios.sort()
			result[region] = ratios[int(ratios.size()*0.99)] if ratios.size() > 0 else 1.0
		return result


func joint(p: Node3D, name: String) -> Vector3:
	var sk: Skeleton3D = p.skeleton
	return sk.get_bone_global_pose(sk.find_bone(name)).origin


func model() -> void:
	check(FileAccess.get_sha256(SOURCE) == SOURCE_SHA,"Fișierul Meshy al lui Pufi este neschimbat")
	for path: String in SHAS:
		check(FileAccess.get_sha256(path) == SHAS[path],"Model neschimbat: " + path)
	var p: Node3D = PUFI.instantiate()
	p.set_meta("driven",true)
	root.add_child(p)
	var stats: Dictionary = Showcase.measure(p)
	print("Pufi Meshy: %d triunghiuri, %d vârfuri, %d suprafețe, %d material, %d texturi de %d px, %d oase, clipuri %s" % [
		stats.triangles,stats.vertices,stats.surfaces,stats.materials,stats.textures,stats.texture_size,stats.bones,str(stats.clips)])
	check(int(stats.triangles) == 15422,"15.422 triunghiuri (valoarea reală din GLB)")
	check(int(stats.surfaces) == 1 and int(stats.materials) == 1,"Un material, un draw call")
	check(int(stats.textures) == 2 and int(stats.texture_size) == 2048,"Texturile originale: culoare și metal/rugozitate, 2048 px")
	var mat: BaseMaterial3D = (p.find_children("*","MeshInstance3D",true,false)[0] as MeshInstance3D).mesh.surface_get_material(0)
	check(mat.albedo_texture != null and mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED,"Material cu textura Meshy, fără transparență")
	check(int(stats.bones) == 47 and p.has_rig(),"Schelet Smart Rig cu 47 de oase; toate oasele din hartă există")
	check(p.find_children("*","CollisionObject3D",true,false).is_empty(),"Fără coliziuni (nu poate fi selectat)")
	# The bone map matches the anatomy (rest pose).
	p.animate = false
	p.advance(0.0)
	check(joint(p,"Bone_034").x > 0.5 and joint(p,"Bone_038").x < -0.5,"Aripa stângă x > 0, aripa dreaptă x < 0 (vârfurile)")
	check(joint(p,"Bone_035").y > joint(p,"Bone_036").y,"Segmentul mijlociu al aripii este cel înalt")
	check(joint(p,"Bone_032").y > joint(p,"Bone_033").y and joint(p,"Bone_033").y > joint(p,"Bone_002").y,"Gât și cap deasupra pieptului")
	check(joint(p,"Bone_015").z < -0.6 and joint(p,"Bone_023").z > joint(p,"Bone_019").z,"Coada spre spate, 9 oase")
	check(joint(p,"Bone_005").y < 0.05 and joint(p,"Bone_010").y < 0.05,"Labele picioarelor la sol")
	var rest_ok := true
	for i in range(p.skeleton.get_bone_count()):
		rest_ok = rest_ok and p.skeleton.get_bone_pose_rotation(i).is_equal_approx(p.skeleton.get_bone_rest(i).basis.get_rotation_quaternion())
	check(rest_ok,"Animația oprită: poza originală a scheletului")
	# FLIGHT_POSE: horizontal, belly down, head raised and looking ahead, tail in line.
	p.animate = true
	p.set_posture(1.0,0.0)
	p.set_wings(p.Wings.GLIDE)
	p.w_glide = 1.0
	p.advance(0.0)
	var body_axis := world_joint(p,"Bone_033") - world_joint(p,"Bone_001")
	var tilt := rad_to_deg(asin(clampf(body_axis.normalized().y,-1.0,1.0)))
	var belly: Vector3 = p.pose_pivot.global_basis*Vector3.BACK
	var gaze := (world_joint(p,"Bone_044") - world_joint(p,"Bone_032")).normalized()
	var tail := (world_joint(p,"Bone_015") - world_joint(p,"Bone_023")).normalized()
	print("Postură de zbor: trunchi %.0f° față de orizontală, burta %.2f, privirea %s, coada %s" % [tilt,belly.y,str(gaze.snapped(Vector3.ONE*0.01)),str(tail.snapped(Vector3.ONE*0.01))])
	check(absf(tilt) < 30.0,"Zbor: trunchiul aproape orizontal (%.0f°)" % tilt)
	check(belly.y < -0.85,"Zbor: burta spre sol (%.2f)" % belly.y)
	check(gaze.z > 0.5 and absf(gaze.y) < 0.6,"Zbor: capul ridicat, privește înainte")
	check(tail.z < -0.7 and absf(tail.y) < 0.55,"Zbor: coada în continuarea corpului")
	check(world_joint(p,"Bone_005").z < world_joint(p,"Bone_001").z,"Zbor: picioarele trase înapoi")
	# GROUND_POSE: upright again, the imported pose exactly.
	p.set_posture(0.0,0.0)
	p.set_wings(p.Wings.REST)
	p.w_glide = 0.0
	p.advance(0.0)
	var upright := (world_joint(p,"Bone_033") - world_joint(p,"Bone_001")).normalized()
	check(upright.y > 0.9,"Sol: postura verticală disponibilă (%.2f)" % upright.y)
	# Every bone is back at its rest rotation; only the tail keeps a slow breath (< 0.1 rad).
	var restored := true
	var tail_ids: Array[int] = []
	for name: String in p.TAIL:
		tail_ids.append(p.skeleton.find_bone(name))
	for i in range(p.skeleton.get_bone_count()):
		var q: Quaternion = p.skeleton.get_bone_pose_rotation(i)
		var r: Quaternion = p.skeleton.get_bone_rest(i).basis.get_rotation_quaternion()
		restored = restored and (q.is_equal_approx(r) or (i in tail_ids and q.angle_to(r) < 0.1))
	check(restored,"Sol: poza din GLB (nimic nu se acumulează; coada respiră ușor)")
	# Wing beat in FLIGHT_POSE: up and down about the body axis, symmetric, outer segments lag.
	p.set_posture(1.0,0.0)
	p.set_wings(p.Wings.FLAP)
	p.w_flap = 1.0
	p.variation = 0.0
	p.set_flight(1.0,0.0,0.0)
	var tips := {}
	var head_hit := false
	for k in range(24):
		p.phase = k/24.0
		p.age = 0.0
		p.advance(0.0)
		tips[k] = [world_joint(p,"Bone_034"),world_joint(p,"Bone_038"),world_joint(p,"Bone_036")]
		var head := world_joint(p,"Bone_032")
		for name: String in p.WING_LEFT + p.WING_RIGHT:
			var j := world_joint(p,name)
			head_hit = head_hit or (absf(j.x) < 0.25 and j.z > head.z - 0.1)
	var high := -1e9
	var low := 1e9
	var asym := 0.0
	var peak_base := 0
	var peak_tip := 0
	for key: int in tips:
		high = maxf(high,tips[key][0].y)
		low = minf(low,tips[key][0].y)
		asym = maxf(asym,absf(tips[key][0].y - tips[key][1].y) + absf(tips[key][0].x + tips[key][1].x))
		if tips[key][2].y > tips[peak_base][2].y: peak_base = key
		if tips[key][0].y > tips[peak_tip][0].y: peak_tip = key
	check(high - low > 0.35,"Aripile urcă și coboară în zbor (vârf: %.2f m)" % (high - low))
	check(asym < 0.02,"Bătaie simetrică (abatere %.3f)" % asym)
	check(peak_tip >= peak_base,"Segmentele exterioare întârzie după bază (%d ≥ %d)" % [peak_tip,peak_base])
	check(not head_hit,"Aripile nu trec prin cap și coarne")
	# Skinned surfaces: every vertex skinned in software, edge lengths compared with the rest pose.
	var skin := SkinCheck.new(p)
	var worst := {}
	for spec: Array in [[1.0, p.Wings.FLAP, 0.25], [1.0, p.Wings.FLAP, 0.75], [1.0, p.Wings.GLIDE, 0.0], [0.5, p.Wings.HOVER, 0.4], [0.0, p.Wings.FOLD, 0.0]]:
		p.set_posture(spec[0],0.0)
		p.set_wings(spec[1])
		p.w_flap = 1.0 if spec[1] == p.Wings.FLAP else 0.0
		p.w_glide = 1.0 if spec[1] == p.Wings.GLIDE else 0.0
		p.w_hover = 1.0 if spec[1] == p.Wings.HOVER else 0.0
		p.w_fold = 1.0 if spec[1] == p.Wings.FOLD else 0.0
		p.phase = spec[2]
		p.advance(0.0)
		var stretch: Dictionary = skin.stretch()
		for region: String in stretch:
			worst[region] = maxf(float(worst.get(region,1.0)),float(stretch[region]))
	print("Deformare (raportul maxim al muchiilor față de repaus, percentila 99): %s" % str(worst))
	# Limits: membranes are moved by rotations only (< 1.3); at a bent joint the inner side of the
	# skin compresses (legs, tail base, neck), ~1.3–1.4 for these bends with Meshy's weights.
	for region: String in worst:
		var limit := 1.3 if region == "membrane aripi" else 1.4
		check(float(worst[region]) < limit,"Suprafața «%s» își păstrează forma (%.2f < %.1f)" % [region,worst[region],limit])
	p.free()


## Distance on the ground plane from p to a box's footprint.
func footprint_distance(box: AABB, p: Vector3) -> float:
	var dx := maxf(maxf(box.position.x - p.x,0.0),p.x - box.end.x)
	var dz := maxf(maxf(box.position.z - p.z,0.0),p.z - box.end.z)
	return Vector2(dx,dz).length()


func path_and_flight(castle: AABB, buildings: Array) -> void:
	var curve: Curve3D = Flight.path_around(castle)
	var length := curve.get_baked_length()
	var first := curve.sample_baked(0.0,true)
	check(first.distance_to(curve.sample_baked(length,true)) < 0.01,"Traseu închis")
	var tangent_a := (curve.sample_baked(0.3,true) - first).normalized()
	var tangent_b := (first - curve.sample_baked(length - 0.3,true)).normalized()
	check(tangent_a.dot(tangent_b) > 0.97,"Închiderea buclei fără salt (tangente %.3f)" % tangent_a.dot(tangent_b))
	var low := 1e9
	var high := -1e9
	var near := 1e9
	var radii: Array[float] = []
	var jump := 0.0
	var last := first
	var building_gap := 1e9
	var steps := int(length/0.1)
	for i in range(steps + 1):
		var p := curve.sample_baked(length*i/steps,true)
		low = minf(low,p.y)
		high = maxf(high,p.y)
		near = minf(near,footprint_distance(castle,p))
		radii.append(Vector2(p.x - castle.get_center().x,p.z - castle.get_center().z).length())
		jump = maxf(jump,p.distance_to(last))
		last = p
		for box: AABB in buildings:
			if p.y < box.end.y + 1.5:
				building_gap = minf(building_gap,footprint_distance(box,p))
	var mean := 0.0
	for r in radii: mean += r
	mean /= radii.size()
	var spread := 0.0
	for r in radii: spread = maxf(spread,absf(r - mean))
	print("Traseu: %.1f m, altitudine %.2f–%.2f m (castel %.2f m), distanța minimă față de castel %.2f m" % [length,low,high,castle.end.y,near])
	check(near > 1.1,"Nu intră în castel: ≥ 1,1 m de amprenta lui (%.2f m), aripile au 0,94 m" % near)
	check(high - low > 1.2 and spread > 0.3,"Nu e un cerc la altitudine constantă (Δh %.1f m, raze ±%.2f m)" % [high - low,spread])
	check(low > castle.position.y + 0.55*castle.size.y,"Pe lângă turnuri, nu prin tablă (cel mai jos %.1f m)" % low)
	check(building_gap > 1.0,"Departe de celelalte clădiri")
	check(jump < 0.2,"Curbă lină, fără salturi")
	# Flight on that loop: 150 s simulated at 30 FPS.
	var p: Node3D = PUFI.instantiate()
	root.add_child(p)
	var route := Path3D.new()
	route.curve = curve
	root.add_child(route)
	var flight: Flight = Flight.new()
	root.add_child(flight)
	flight.setup(p,route)
	flight.start()
	var seen := {}
	var worst := 1.0
	var worst_turn := 0.0
	var max_bank := 0.0
	var max_step := 0.0
	var tightest := 1e9
	var flat_frames := 0
	var air_frames := 0
	var previous: Vector3 = p.bank_pivot.global_position
	var previous_heading: float = flight.heading
	for frame in range(150*30):
		flight.advance(1.0/30.0)
		seen[flight.state] = true
		var centre: Vector3 = p.bank_pivot.global_position
		var move := centre - previous
		max_step = maxf(max_step,move.length())
		if Vector2(move.x,move.z).length() > 0.02:
			var facing := Vector2(sin(flight.heading),cos(flight.heading)).dot(Vector2(move.x,move.z).normalized())
			worst = minf(worst,facing)
		worst_turn = maxf(worst_turn,absf(angle_difference(previous_heading,flight.heading))*30.0)
		max_bank = maxf(max_bank,absf(flight.bank))
		previous = centre
		previous_heading = flight.heading
		if frame % 10 == 0:
			# The horizontal body is longer than the upright one: wing tips, snout, head and tail tip
			# all stay clear of the castle (unless above its highest point).
			for name: String in ["Bone_034", "Bone_038", "Bone_044", "Bone_032", "Bone_015", "Bone_005", "Bone_010"]:
				var j := world_joint(p,name)
				if j.y < castle.end.y:
					tightest = minf(tightest,footprint_distance(castle,j))
			air_frames += 1
			var axis := world_joint(p,"Bone_033") - world_joint(p,"Bone_001")
			flat_frames += int(absf(asin(clampf(axis.normalized().y,-1.0,1.0))) < deg_to_rad(40.0))
	print("Zbor 150 s: stări %s, cea mai mică distanță corp/aripi–castel %.2f m, corp orizontal în %d/%d eșantioane" % [str(seen.keys().map(func(k: int) -> String: return Flight.STATE_NAMES[k])),tightest,flat_frames,air_frames])
	for want in [Flight.State.FLYING, Flight.State.GLIDING, Flight.State.HOVERING, Flight.State.TURNING]:
		check(seen.has(want),"Starea %s apare în zborul ambiental" % Flight.STATE_NAMES[want])
	check(worst > 0.8,"Zboară cu fața în direcția deplasării, niciodată cu spatele (cel mai rău cos %.2f)" % worst)
	check(worst_turn <= flight.max_turn_rate + 0.01,"Fără rotiri bruște: max %.2f rad/s" % worst_turn)
	check(max_bank > 0.05 and max_bank <= flight.max_bank + 0.01,"Se înclină în viraje (max %.0f°)" % rad_to_deg(max_bank))
	check(max_step < 0.2,"Mișcare continuă (cel mai mare pas %.3f m)" % max_step)
	check(tightest > 0.5,"Corpul orizontal, aripile și coada nu intră în castel (%.2f m)" % tightest)
	check(flat_frames == air_frames,"Nu zboară vertical: trunchiul sub 40° tot zborul (%d/%d)" % [flat_frames,air_frames])
	# Landing then take-off: smooth (no bone, posture or position jumps), ends in valid states.
	var centre := castle.get_center()
	var ahead: Vector3 = flight._point(flight.distance + 6.0)
	var out := Vector3(ahead.x - centre.x,0.0,ahead.z - centre.z).normalized()
	var spot := Vector3(ahead.x,castle.position.y,ahead.z) + out*1.5
	var landed := [false]
	flight.landed.connect(func() -> void: landed[0] = true)
	flight.play_landing(spot)
	var jumps := sequence(flight,p,12.0,Flight.State.GROUND_IDLE)
	check(landed[0] and flight.state == Flight.State.GROUND_IDLE and p.in_ground_pose(),"Aterizare: ajunge în GROUND_IDLE, postura verticală")
	check(p.global_position.distance_to(spot) < 0.05,"Aterizare: tălpile pe locul ales")
	check(float(jumps.bone) < 0.3 and float(jumps.step) < 0.25,"Aterizare lină: os %.2f rad/cadru, pas %.2f m/cadru" % [jumps.bone,jumps.step])
	flight.play_takeoff()
	jumps = sequence(flight,p,8.0,Flight.State.FLYING)
	check(flight.state == Flight.State.FLYING and p.in_flight_pose(),"Decolare: din vertical în orizontal, apoi pe buclă")
	check(float(jumps.bone) < 0.3 and float(jumps.step) < 0.25,"Decolare lină: os %.2f rad/cadru, pas %.2f m/cadru" % [jumps.bone,jumps.step])
	check(p.bank_pivot.global_position.distance_to(flight._point(flight.distance)) < 0.3,"După decolare: pe buclă")
	flight.enter_ground_mode(true)
	check(p.in_ground_pose() and flight.state == Flight.State.GROUND_IDLE,"enter_ground_mode: postura de sol la cerere")
	flight.enter_flight_mode(true)
	flight.advance(1.0/30.0)
	check(p.in_flight_pose() and flight.state == Flight.State.FLYING,"enter_flight_mode: postura de zbor la cerere")
	# Off screen (no camera here): updates thinned out, time stays continuous.
	flight.updates = 0
	var age_before: float = flight.age
	for i in range(40):
		await process_frame
	check(flight.updates <= 12 and flight.updates >= 8,"În afara cadrului: o actualizare la 4 cadre (%d din 40)" % flight.updates)
	check(absf((flight.age - age_before) - 40.0/60.0) < 0.1,"Timpul curge continuu și în afara cadrului")
	flight.stop()
	var stopped_at := p.global_position
	for i in range(8):
		await process_frame
	check(p.global_position == stopped_at,"Oprit: nu se mai mișcă")
	flight.start()
	flight.queue_free()
	p.queue_free()
	route.queue_free()
	await process_frame


## Runs the controller at 30 FPS until `until` (or `seconds`); returns the largest per-frame change
## of any bone rotation (radians) and of the body-centre position (metres).
func sequence(flight: Flight, p: Node3D, seconds: float, until: int) -> Dictionary:
	var sk: Skeleton3D = p.skeleton
	var last: Array[Quaternion] = []
	for i in range(sk.get_bone_count()):
		last.append(sk.get_bone_pose_rotation(i))
	var centre: Vector3 = p.bank_pivot.global_position
	var bone := 0.0
	var step := 0.0
	for frame in range(int(seconds*30.0)):
		flight.advance(1.0/30.0)
		for i in range(sk.get_bone_count()):
			var q := sk.get_bone_pose_rotation(i)
			bone = maxf(bone,last[i].angle_to(q))
			last[i] = q
		step = maxf(step,p.bank_pivot.global_position.distance_to(centre))
		centre = p.bank_pivot.global_position
		if flight.state == until and frame > 5:
			break
	return {"bone": bone, "step": step}


func board() -> void:
	var map = BOARD.instantiate()
	map.save_prefix = Profile.PREFIX
	root.add_child(map)
	await process_frame
	var g = map.game
	check(g.reset_profile(true),"Profil DEBUG")
	g.set_energy(50)
	map.get_node("DeveloperPanel").sync_map()
	await process_frame
	var flight = map.pufi_flight
	check(flight != null and flight.is_running() and flight.pufi.is_inside_tree(),"Pufi zboară pe tablă de la pornire")
	check(flight.pufi.in_flight_pose() and flight.state != Flight.State.GROUND_IDLE,"Pe tablă: în FLIGHT_POSE (orizontal)")
	check(map.find_children("PufiAmbient","",true,false).size() == 1,"O singură instanță Pufi Meshy")
	var castle := AABB()
	var first := true
	for mesh: MeshInstance3D in map.get_node("Castel").find_children("*","MeshInstance3D",true,false):
		var box := mesh.global_transform*mesh.get_aabb()
		castle = box if first else castle.merge(box)
		first = false
	var buildings: Array = []
	for model: Node3D in map.village.models:
		var b := AABB()
		var f := true
		for mesh: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
			var box := mesh.global_transform*mesh.get_aabb()
			b = box if f else b.merge(box)
			f = false
		buildings.append(b)
	await path_and_flight(castle,buildings)
	check(flight.curve.get_baked_length() > 20.0 and footprint_distance(castle,flight.pufi.global_position) > 1.0,"Pe tablă: bucla calculată din castelul real")
	# Lerik plays exactly as before while Pufi flies.
	var camera_home: Transform3D = map.camera.global_transform
	var saved: Dictionary = g.state.duplicate(true)
	var start: Vector3 = flight.pufi.global_position
	g.force_pair(Vector2i(3,4))
	map._roll()
	await create_timer(5.0).timeout
	check(not g.busy and map.visual_tile == 7 and int(g.state.board_position_index) == 7,"Aruncarea și deplasarea lui Lerik: căsuța 7, ca înainte")
	check(flight.pufi.global_position.distance_to(start) > 1.0 and flight.is_running(),"Pufi a zburat în tot acest timp")
	check(int(g.state.energy) == 49 and int(g.state.version) == Save.VERSION and g.state.levels == saved.levels,"Energia, salvarea v%d și progresul: doar efectul aruncării" % Save.VERSION)
	await create_timer(3.0).timeout
	check(map.camera.global_transform.origin.distance_to(camera_home.origin) < 0.6,"Camera revine la Lerik, nu urmărește Pufi")
	var reloaded := Profile.new()
	check(reloaded.state == g.state,"Reîncărcare: aceeași stare")
	# One Pufi at a time: the cameo of the previous model makes the ambient Pufi step aside.
	var cameo = map.pufi_cameo()
	check(cameo != null,"Cameo-ul cu Pufi vechi pornește (efecte speciale active)")
	await process_frame
	await process_frame
	if cameo:
		check(not flight.pufi.visible and flight.suppressed,"În timpul cameo-ului cu Pufi, Pufi ambiental se ascunde")
		cameo.finish_now()
		cameo.queue_free()
		await process_frame
		await process_frame
		await process_frame
		check(flight.pufi.visible and not flight.suppressed,"După cameo, Pufi ambiental revine")
	map.set_presentation("ambient",false)
	check(not flight.is_running(),"Comutatorul animațiilor ambientale oprește zborul")
	map.set_presentation("ambient",true)
	check(flight.is_running(),"…și îl repornește")
	map.free()
	await process_frame


func showcase() -> void:
	var show = load("res://scenes/pufi_flight_showcase.tscn").instantiate()
	root.add_child(show)
	await process_frame
	check(show.flight.is_running() and show.route.curve.get_baked_length() > 20.0,"Showcase: zbor pe bucla castelului")
	for i in range(3):
		show.set_camera(i)
		await process_frame
	show.path_lines.visible = true
	show.bone_lines.visible = true
	await process_frame
	check(show.bones_mesh.get_surface_count() == 1,"Showcase: scheletul se poate desena")
	show.flight.stop()
	check(not show.flight.is_running(),"Showcase: oprire")
	show.flight.start()
	show.flight._enter(Flight.State.HOVERING)
	check(show.flight.state == Flight.State.HOVERING,"Showcase: hover la cerere")
	show.land()
	check(show.flight.state == Flight.State.LANDING,"Showcase: aterizare la cerere")
	show.flight.play_takeoff()
	check(show.flight.state == Flight.State.TAKEOFF,"Showcase: decolare la cerere")
	show.free()


func _run() -> void:
	model()
	await board()
	await showcase()
	print("Pufi zbor: %d verificări, %d erori." % [checks,failures])
	quit(1 if failures else 0)
