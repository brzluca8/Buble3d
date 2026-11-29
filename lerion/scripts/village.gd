extends Node3D

const MODELS := [preload("res://assets/village/mine.glb"), preload("res://assets/village/mill.glb"),
	preload("res://assets/village/workshop.glb"), preload("res://assets/village/lab.glb"),
	preload("res://assets/village/market.glb"), preload("res://assets/village/inn.glb")]
const PIVOTS := [Vector3(-0.38,0.82,0.58), Vector3(0,1.48,0.65), Vector3(0,1.81,0.79),
	Vector3(-0.66,0.57,0.54), Vector3(0.72,1.64,-0.18), Vector3(1.03,1.13,0.56)]
var models: Array[Node3D] = []
var accents: Array[Node3D] = []
var levels: Array = []
var damages: Array = []
@export_range(1,3) var mill_moves_from_level := 3
var phase := 0.0
var mill_angle := 0.0


func populate(plots: Node3D, saved: Array) -> void:
	for i in range(MODELS.size()):
		var model: Node3D = MODELS[i].instantiate()
		model.position = plots.get_child(i).position + Vector3.UP * 0.26
		model.rotation.y = 0.28 if i % 2 == 0 else -0.28
		add_child(model)
		models.append(model)
		var accent := model.find_child("Accent", true, false) as Node3D
		accents.append(accent)
		accent.position = PIVOTS[i]
		levels.append(-1)
		damages.append(0)
		_add_decor(i, model)
		_add_damage(i, model)
		set_level(i, int(saved[i]))


func set_level(i: int, level: int) -> void:
	if level == levels[i]:
		return
	levels[i] = level
	models[i].visible = level > 0
	if damages.size() > i:
		set_damage(i, mini(int(damages[i]), level))
	models[i].find_child("Upgrade2", true, false).visible = level >= 2
	models[i].find_child("Upgrade3", true, false).visible = level >= 3
	# Etapa 4.5: levels 4 and 5 add light modular decorations (banner, golden crest), no new models.
	models[i].find_child("Decor4", true, false).visible = level >= 4
	models[i].find_child("Decor5", true, false).visible = level >= 5
	accents[i].visible = level >= 3 or i == 1
	var animated := false
	for l in levels:
		animated = animated or int(l) >= 3
	set_process(animated or (levels.size() > 1 and levels[1] >= mill_moves_from_level))


## Etapa 4.7: visible damage that follows the saved count (0..2). Nothing is destroyed: scorch marks,
## a cracked plank and, at 2 damages, a thin smoke wisp. Repairs hide them again.
func set_damage(i: int, count: int) -> void:
	count = clampi(count, 0, 2)
	damages[i] = count
	var scorch := models[i].find_child("Avarie1", true, false) as Node3D
	var broken := models[i].find_child("Avarie2", true, false) as Node3D
	scorch.visible = count >= 1
	broken.visible = count >= 2
	var smoke := broken.find_child("Fum", true, false) as CPUParticles3D
	if smoke:
		smoke.emitting = count >= 2 and models[i].visible


func damage_count(i: int) -> int:
	return int(damages[i])


## Scorch decals and a broken beam, built once per model (tagged "decor" so the enamel skips them).
func _add_damage(i: int, model: Node3D) -> void:
	var bounds := AABB()
	var first := true
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var box: AABB = part.transform * part.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	var soot := StandardMaterial3D.new()
	soot.albedo_color = Color(0.16, 0.12, 0.14, 0.78)
	soot.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	soot.roughness = 1.0
	var charred := StandardMaterial3D.new()
	charred.albedo_color = Color("#5a3a2c")
	charred.roughness = 0.9
	var one := Node3D.new()
	one.name = "Avarie1"
	model.add_child(one)
	var center := bounds.get_center()
	var front := bounds.end.z + 0.012
	for k in range(3):
		var mark := MeshInstance3D.new()
		mark.set_meta("decor", true)
		var quad := QuadMesh.new()
		quad.size = Vector2(0.34 - 0.07*k, 0.22 - 0.04*k)
		mark.mesh = quad
		mark.material_override = soot
		mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mark.position = Vector3(center.x + [-0.22, 0.18, 0.02][k]*bounds.size.x, bounds.position.y + bounds.size.y*[0.32, 0.5, 0.7][k], front)
		mark.rotation.z = [0.4, -0.7, 1.2][k]
		one.add_child(mark)
	var plank := MeshInstance3D.new()
	plank.set_meta("decor", true)
	var board := BoxMesh.new()
	board.size = Vector3(0.5, 0.07, 0.12)
	plank.mesh = board
	plank.material_override = charred
	plank.position = Vector3(center.x + bounds.size.x*0.32, bounds.position.y + 0.08, bounds.end.z + 0.18)
	plank.rotation = Vector3(0.1, 0.5, 0.25)
	one.add_child(plank)
	var two := Node3D.new()
	two.name = "Avarie2"
	model.add_child(two)
	var beam := MeshInstance3D.new()
	beam.set_meta("decor", true)
	var bar := BoxMesh.new()
	bar.size = Vector3(0.08, 0.62, 0.08)
	beam.mesh = bar
	beam.material_override = charred
	beam.position = Vector3(center.x - bounds.size.x*0.34, bounds.position.y + bounds.size.y*0.55, bounds.end.z + 0.05)
	beam.rotation.z = 0.85
	two.add_child(beam)
	var smoke := CPUParticles3D.new()
	smoke.name = "Fum"
	var puff := QuadMesh.new()
	puff.size = Vector2(0.32, 0.32)
	var haze := StandardMaterial3D.new()
	haze.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	haze.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	haze.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	haze.vertex_color_use_as_albedo = true
	haze.albedo_texture = _soft_dot()
	puff.material = haze
	smoke.mesh = puff
	smoke.amount = 6
	smoke.lifetime = 2.4
	smoke.direction = Vector3.UP
	smoke.spread = 12.0
	smoke.gravity = Vector3(0.12, 0.35, 0)
	smoke.initial_velocity_min = 0.2
	smoke.initial_velocity_max = 0.35
	smoke.scale_amount_min = 0.7
	smoke.scale_amount_max = 1.4
	smoke.color = Color(0.32, 0.3, 0.33, 0.45)
	smoke.position = Vector3(center.x, bounds.end.y*0.85, center.z)
	smoke.emitting = false
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	two.add_child(smoke)
	one.hide()
	two.hide()


static var _dot: Texture2D
static func _soft_dot() -> Texture2D:
	if _dot == null:
		var gradient := Gradient.new()
		gradient.set_color(0, Color(1, 1, 1, 1))
		gradient.set_color(1, Color(1, 1, 1, 0))
		var texture := GradientTexture2D.new()
		texture.gradient = gradient
		texture.fill = GradientTexture2D.FILL_RADIAL
		texture.fill_from = Vector2(0.5, 0.5)
		texture.fill_to = Vector2(0.5, 0.0)
		texture.width = 32
		texture.height = 32
		_dot = texture
	return _dot


## Mesh revealed by the upgrade that reached `level` (1..5).
func part_for_level(i: int, level: int) -> MeshInstance3D:
	var name: String = ["Base","Upgrade2","Upgrade3","Decor4","Decor5"][clampi(level,1,5) - 1]
	return models[i].find_child(name, true, false) as MeshInstance3D


const DECOR_TINTS := [Color("#7fe0ff"), Color("#ffd35a"), Color("#ffb06a"), Color("#c49cff"), Color("#ff8f8f"), Color("#8fd0ff")]

## Level 4: a pennant on a slim pole beside the roof. Level 5: a slowly turning golden crest above it.
## Both are small (a few dozen triangles) and use their own materials (tagged with meta "decor").
func _add_decor(i: int, model: Node3D) -> void:
	var bounds := AABB()
	var first := true
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var box: AABB = part.transform * part.get_aabb()
		bounds = box if first else bounds.merge(box)
		first = false
	var top := bounds.end.y
	var side := Vector3(bounds.position.x + bounds.size.x*0.12, 0, bounds.get_center().z + bounds.size.z*0.28)
	var cloth := StandardMaterial3D.new()
	cloth.albedo_color = DECOR_TINTS[i]
	cloth.roughness = 0.7
	cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color("#8a5a3a")
	var height := top*0.92 + 0.42
	var pole := MeshInstance3D.new()
	pole.name = "Decor4"
	pole.set_meta("decor", true)
	var stick := CylinderMesh.new()
	stick.top_radius = 0.022
	stick.bottom_radius = 0.028
	stick.height = height
	stick.radial_segments = 6
	stick.rings = 0
	pole.mesh = stick
	pole.material_override = wood
	pole.position = side + Vector3.UP*height*0.5
	model.add_child(pole)
	var flag := MeshInstance3D.new()
	flag.set_meta("decor", true)
	var sheet := PrismMesh.new()
	sheet.size = Vector3(0.24, 0.36, 0.025)
	flag.mesh = sheet
	flag.material_override = cloth
	flag.rotation.z = -PI*0.5
	flag.position = Vector3(0.18, height*0.5 - 0.14, 0)
	pole.add_child(flag)
	var gold := StandardMaterial3D.new()
	gold.albedo_color = Color("#ffd35a")
	gold.metallic = 0.6
	gold.roughness = 0.3
	gold.emission_enabled = true
	gold.emission = Color("#ffb52e")
	gold.emission_energy_multiplier = 0.35
	var crest := MeshInstance3D.new()
	crest.name = "Decor5"
	crest.set_meta("decor", true)
	var gem := SphereMesh.new()
	gem.radius = 0.15
	gem.height = 0.34
	gem.radial_segments = 6
	gem.rings = 2
	crest.mesh = gem
	crest.material_override = gold
	crest.position = Vector3(bounds.get_center().x, top + 0.3, bounds.get_center().z)
	crest.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.add_child(crest)
	pole.hide()
	crest.hide()


func _process(delta: float) -> void:
	phase = fmod(phase + delta, TAU * 20)
	for i in range(levels.size()):
		if levels[i] >= 5:
			var crest: Node3D = models[i].find_child("Decor5", true, false)
			crest.rotation.y = fmod(phase*0.8 + i, TAU)
			crest.position.y = crest.get_meta("rest_y", crest.position.y)
			if not crest.has_meta("rest_y"):
				crest.set_meta("rest_y", crest.position.y)
			crest.position.y += 0.05*sin(phase*1.6 + i)
		if levels[i] < 3 and (i != 1 or levels[i] < mill_moves_from_level):
			continue
		match i:
			0, 3: accents[i].position.y = PIVOTS[i].y + 0.08 * sin(phase * (2 + i))
			1:
				# Blades speed up and ease off with the breeze; the angle is accumulated so it never jumps.
				mill_angle = fmod(mill_angle + delta*(0.85 + 0.35*sin(phase*0.41) + 0.12*sin(phase*1.7)),TAU)
				accents[i].rotation.z = mill_angle
				accents[i].rotation.x = 0.025*sin(phase*0.9)
			2: accents[i].rotation.z = 0.32 * sin(phase * 3)
			4, 5: accents[i].rotation.z = 0.13 * sin(phase * 2 + i)


func pick(camera: Camera3D, screen: Vector2) -> int:
	var origin := camera.project_ray_origin(screen)
	var ray := camera.project_ray_normal(screen)
	var closest := INF
	var slot := -1
	for i in range(models.size()):
		if not models[i].visible:
			continue
		var model := models[i]
		var local_origin := model.to_local(origin)
		var local_ray := model.global_transform.basis.inverse() * ray
		for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			if not part.visible:
				continue
			var box: AABB = part.transform * part.get_aabb()
			var hit: Variant = box.intersects_ray(local_origin, local_ray)
			if hit is Vector3:
				var dist := local_origin.distance_squared_to(hit)
				if dist < closest:
					closest = dist
					slot = i
	return slot
