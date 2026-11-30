extends Node3D
## Etapa 4.7 · the 3D side of an attack (Pufi) or a heist (Pongo) on a FICTIONAL village.
## No second village is loaded: the board's own six models are re-dressed with the target's levels,
## saved damage and colour tint, the player's path and Lerik step aside, and everything is put back
## on exit. It never decides anything: `play(receipt)` only presents a result already saved.
## Effects follow the cameo events (charge, fire, bounce, cheer / dig, glint, sack, lift, jackpot,
## run). Speed (x1 / x2) and skip are supported; skipping shows the final saved state at once.
signal finished(receipt: Dictionary)
signal impact(receipt: Dictionary)

const Cameo := preload("res://scripts/board/cameo.gd")
const PongoAttack := preload("res://scripts/attack/pongo_attack.gd")
const AttackEffects := preload("res://scripts/attack/attack_effects.gd")
const BuildingGlow := preload("res://scripts/attack/building_glow.gd")
const TINTS := [Color(1.0,1.0,1.0), Color(1.0,0.93,0.86), Color(0.9,0.97,1.0), Color(0.96,0.9,1.0), Color(0.92,1.0,0.9), Color(1.0,0.9,0.92)]
const BANNERS := [Color("#ffd35a"), Color("#ff9f6a"), Color("#7fd6ff"), Color("#c49cff"), Color("#8fe39a"), Color("#ff8fae")]

var map: Node3D
var village: Node3D
var polish: Node
var camera: Camera3D
var active := false
var target := {}
var kind := "attack"
var speed := 1.0
var playing := false
var cameo: Node3D
var receipt := {}
var tweens: Array[Tween] = []
var fx := Node3D.new()
var dome: MeshInstance3D
var dome_material: StandardMaterial3D
var sign: Label3D
var marker: MeshInstance3D
var hole: MeshInstance3D
var hidden_nodes: Array[Node3D] = []
var impacted := false
var rest_positions: Array[Vector3] = []
var rest_scales: Array[Vector3] = []
## Etapa 4.7.4: the attack is Pongo's (the lent village patrol Pongo) and has its own effects and glow.
var effects: Node3D
var glow: Node3D
var attack: Node
var pongo: Node3D


func setup(owner_map: Node3D) -> void:
	map = owner_map
	village = map.village
	polish = map.polish
	camera = map.camera
	fx.name = "EfecteRaid"
	add_child(fx)
	dome_material = StandardMaterial3D.new()
	dome_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dome_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dome_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	dome_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	dome_material.albedo_color = Color(0.5,0.78,1.0,0.0)
	dome = MeshInstance3D.new()
	var shell := SphereMesh.new()
	shell.radius = 6.6
	shell.height = 6.6
	shell.is_hemisphere = true
	shell.radial_segments = 32
	shell.rings = 10
	dome.mesh = shell
	dome.material_override = dome_material
	dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dome.position = Vector3(0,0.05,-0.2)
	dome.hide()
	add_child(dome)
	sign = Label3D.new()
	sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sign.font_size = 72
	sign.outline_size = 18
	sign.pixel_size = 0.006
	sign.no_depth_test = true
	sign.position = Vector3(0,3.6,-0.4)
	sign.hide()
	add_child(sign)
	marker = MeshInstance3D.new()
	var ring := TorusMesh.new()
	ring.inner_radius = 1.62
	ring.outer_radius = 1.84
	ring.rings = 40
	ring.ring_segments = 6
	var lit := StandardMaterial3D.new()
	lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lit.albedo_color = Color("#ffe27a")
	ring.material = lit
	marker.mesh = ring
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker.hide()
	add_child(marker)
	for model: Node3D in village.models:
		rest_positions.append(model.position)
		rest_scales.append(model.scale)
	effects = AttackEffects.new()
	add_child(effects)
	effects.setup(map)
	glow = BuildingGlow.new()
	add_child(glow)
	glow.setup(village)
	attack = PongoAttack.new()
	attack.name = "AtaculLuiPongo"
	add_child(attack)
	attack.impact.connect(func(confirmed: Dictionary) -> void: impact.emit(confirmed))
	attack.finished.connect(_on_attack_finished)
	attack.set_process(false)
	set_process(false)


func _hide(node: Node3D) -> void:
	if node and node.visible:
		node.hide()
		hidden_nodes.append(node)


## Shows `village_state` (a fictional village dictionary) on the board's models.
func enter(village_state: Dictionary, action_kind: String) -> void:
	target = village_state
	kind = action_kind
	active = true
	impacted = false
	for i in range(6):
		village.set_level(i,int(target.levels[i]))
		village.set_damage(i,int(target.damage[i]))
	var tint := int(target.get("tint",0)) % TINTS.size()
	map.enamel.albedo_color = TINTS[tint]
	for node: Node3D in [map.path,map.pawn,map.dice]:
		_hide(node)
	if map.aura:
		_hide(map.aura)
	sign.text = str(target.name)
	sign.modulate = BANNERS[tint].lightened(0.35)
	sign.outline_modulate = Color("#2b1d33")
	# The village name is shown in the banner; the 3D sign stays off (too small at the wide view).
	show_shields(int(target.shields))
	marker.hide()
	camera.occluders = map._building_bounds()
	if kind == "attack":
		# Pongo leaves his walk through our village (the same instance); the buildings that can be chosen glow.
		pongo = map.patrol.take()
		pongo.visible = false
		var eligible := []
		for slot in range(6):
			eligible.append(map.game.action_block(target,kind,slot).is_empty())
		glow.show_for(eligible)
	overview()


func overview() -> void:
	var tint := int(target.get("tint",0))
	# The same wide view as the player's own village (every building visible and tappable), with a
	# small per-village turn so each opposing village reads as a different place.
	camera.frame_raid(camera.focus,camera.distance*0.97,camera.pitch_degrees,(float(tint % 5) - 2.0)*0.05)


## A faint dome over the whole village while it still has shields (attack only: shields never stop
## a heist, so the dome stays off for Pongo).
func show_shields(count: int) -> void:
	dome.visible = kind == "attack" and count > 0
	dome_material.albedo_color.a = 0.04 + 0.025*count


func select(slot: int) -> void:
	if kind == "attack":
		glow.select(slot)
		if slot >= 0:
			var chosen: Node3D = village.models[slot]
			polish.ring_burst(Vector3(chosen.global_position.x,0.3,chosen.global_position.z),Color("#ffe27a"),2.0,0.4)
		return
	if slot < 0:
		marker.hide()
		return
	var model: Node3D = village.models[slot]
	marker.position = Vector3(model.global_position.x,0.36,model.global_position.z)
	marker.show()
	var pulse := marker.create_tween()
	marker.scale = Vector3.ONE*0.85
	pulse.tween_property(marker,"scale",Vector3.ONE,0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	polish.ring_burst(Vector3(model.global_position.x,0.3,model.global_position.z),Color("#ffe27a"),2.0,0.4)


func building_point(slot: int) -> Vector3:
	return village.models[slot].global_position


## Presents a confirmed receipt. Never changes the save.
func play(confirmed: Dictionary, reduced := false) -> void:
	receipt = confirmed
	playing = true
	impacted = false
	var slot := int(receipt.slot)
	select(-1)
	var base := building_point(slot)
	var toward := camera.global_position - base
	toward.y = 0.0
	toward = toward.normalized() if toward.length() > 0.01 else Vector3.BACK
	var side := toward.cross(Vector3.UP).normalized()
	if kind == "attack":
		glow.hide_marks()
		marker.hide()
		attack.speed = speed
		attack.setup(self,pongo,effects)
		attack.start(receipt,reduced)
		attack.set_process(true)
		return
	camera.frame_raid(base + Vector3.UP*0.7 + toward*1.2,10.5 if kind == "attack" else 9.0,40.0,camera.target_yaw)
	cameo = Cameo.new()
	cameo.name = "Raid_" + ("pufi" if kind == "attack" else "pongo")
	add_child(cameo)
	if kind == "attack":
		var clip := "pufi_attack_blocked" if str(receipt.result) == "blocked" else "pufi_attack_hit"
		cameo.start("pufi",clip,base + toward*2.7 + side*0.9,base,1.0)
	else:
		var outcome := str(receipt.result)
		var spot := base + toward*1.4 + side*1.0
		cameo.start("pongo","pongo_dig_" + outcome,spot,spot + toward*4.0,1.2)
	cameo.speed = speed*(1.25 if reduced else 1.0)
	cameo.event.connect(_on_event)
	cameo.tree_exited.connect(_cameo_done)


func set_speed(value: float) -> void:
	speed = value
	if attack:
		attack.speed = value
	if effects:
		effects.speed = value
	if cameo and is_instance_valid(cameo):
		cameo.speed = value
	for tween in tweens:
		if tween and tween.is_valid():
			tween.set_speed_scale(value)


func _track(tween: Tween) -> Tween:
	tween.set_speed_scale(speed)
	tweens.append(tween)
	return tween


func _on_event(name: String, at: Vector3) -> void:
	if not playing:
		return
	var slot := int(receipt.slot)
	var base := building_point(slot)
	match name:
		"charge":
			polish.sparkle_burst(at + Vector3(0,0.1,0.2),Color("#ffb3f0"),0.6)
			polish.ring_burst(Vector3(at.x,0.08,at.z),Color("#e6a6ff"),1.2,0.6)
			map.sounds.play_event("crystal_pulse")
		"fire":
			_bolt(cameo.global_position + Vector3.UP*1.45 + (base - cameo.global_position).normalized()*0.3,base + Vector3.UP*0.9)
			map.sounds.play_event("sneeze")
		"cheer":
			polish.emote(at + Vector3.UP*0.6,"coins")
			map.sounds.play_event("cheer")
		"bounce":
			polish.bubble_burst(at)
		"shrug":
			polish.sparkle_burst(at + Vector3.UP*0.3,Color("#d9c2ff"),0.3)
		"dig":
			var spot := _dig_spot()
			polish._particles(spot + Vector3.UP*0.12,Color("#8a5a33"),10,2.0,0.6,0.16)
			polish.dust_puff(spot,0.7)
			_grow_hole(spot)
			map.sounds.play_event("hammer")
		"glint":
			var spot := _dig_spot()
			polish.sparkle_burst(spot + Vector3.UP*0.25,Color("#ffe27a"),0.9)
			map.sounds.play_event("crystal_pulse")
		"sack":
			polish.emote(cameo.global_position + Vector3.UP*1.4,"coins")
			map.sounds.reward("coins")
		"lift":
			polish.sparkle_burst(cameo.global_position + Vector3.UP*0.9,Color("#ffd35a"),0.7 if str(receipt.result) == "small" else 1.0)
			impact.emit(receipt)
		"jackpot":
			_jackpot_light(_dig_spot())
			map.sounds.play_event("crystal_ready")
		"wobble":
			camera.kick(0.4)
		"run":
			polish.dust_puff(cameo.global_position,0.9)


## Pufi's magic bolt: a glowing orb with a short trail, on a gentle arc. It lands either on the
## building's own shield (blocked) or on the building (damaged).
func _bolt(from: Vector3, to: Vector3) -> void:
	var orb := MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radius = 0.17
	ball.height = 0.34
	ball.radial_segments = 12
	ball.rings = 6
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = Color("#ffc6f6")
	glow.emission_enabled = true
	glow.emission = Color("#ff7ae0")
	ball.material = glow
	orb.mesh = ball
	orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fx.add_child(orb)
	orb.global_position = from
	var stop := to
	if str(receipt.result) == "blocked":
		stop = to + (from - to).normalized()*1.2
	var flight := _track(orb.create_tween())
	flight.tween_method(func(t: float) -> void:
		orb.global_position = from.lerp(stop,t) + Vector3.UP*sin(PI*t)*0.6
		orb.scale = Vector3.ONE*(0.8 + 0.4*sin(PI*t*3.0))
		if int(t*20.0) % 3 == 0:
			polish._particles(orb.global_position,Color("#ff9ae8"),2,0.4,0.35,0.18),0.0,1.0,0.5)
	flight.tween_callback(func() -> void:
		orb.queue_free()
		_hit(stop))


func _hit(point: Vector3) -> void:
	impacted = true
	var slot := int(receipt.slot)
	if str(receipt.result) == "blocked":
		_shield_break(slot,point)
	else:
		_damage_hit(slot,point)
	show_shields(int(receipt.get("shields_after",target.shields)))
	impact.emit(receipt)


## The building's own luminous shield appears at the impact, holds the bolt, cracks and shatters.
## The building is untouched.
func _shield_break(slot: int, point: Vector3) -> void:
	var base := building_point(slot)
	var bubble := MeshInstance3D.new()
	var shell := SphereMesh.new()
	shell.radius = 1.45
	shell.height = 2.4
	shell.radial_segments = 24
	shell.rings = 10
	var skin := StandardMaterial3D.new()
	skin.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	skin.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	skin.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	skin.cull_mode = BaseMaterial3D.CULL_DISABLED
	skin.albedo_color = Color(0.55,0.85,1.0,0.0)
	shell.material = skin
	bubble.mesh = shell
	bubble.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fx.add_child(bubble)
	bubble.global_position = base + Vector3.UP*1.0
	bubble.scale = Vector3.ONE*0.9
	polish.ring_burst(Vector3(point.x,point.y,point.z),Color("#bfe8ff"),1.0,0.4)
	polish.sparkle_burst(point,Color("#d8f4ff"),0.8)
	map.sounds.play_event("hud_pop")
	var show := _track(bubble.create_tween())
	show.tween_property(skin,"albedo_color:a",0.55,0.12)
	show.parallel().tween_property(bubble,"scale",Vector3.ONE,0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# Crack: two quick flickers, then the shell bursts into shards.
	show.tween_property(skin,"albedo_color:a",0.25,0.1)
	show.tween_property(skin,"albedo_color:a",0.6,0.08)
	show.tween_property(skin,"albedo_color:a",0.3,0.08)
	show.tween_callback(func() -> void:
		polish._particles(base + Vector3.UP*1.0,Color("#bfe8ff"),24,3.4,0.8,0.2,false,polish.star_texture)
		polish.ring_burst(Vector3(base.x,0.1,base.z),Color("#9fd4ff"),2.6,0.55)
		map.sounds.play_event("dice_settle"))
	show.tween_property(bubble,"scale",Vector3.ONE*1.25,0.18)
	show.parallel().tween_property(skin,"albedo_color:a",0.0,0.18)
	show.tween_callback(bubble.queue_free)


## Success: impact flash, smoke and sparks, the building shakes, then shows the saved damage.
func _damage_hit(slot: int, point: Vector3) -> void:
	var model: Node3D = village.models[slot]
	var base := model.global_position
	polish.ring_burst(Vector3(base.x,0.1,base.z),Color("#ffb46a"),2.4,0.5)
	polish.sparkle_burst(point,Color("#ffcf7a"),1.2)
	polish._particles(point,Color(0.36,0.33,0.36,0.75),14,1.6,1.1,0.42,true)
	polish.dust_puff(Vector3(base.x,0.1,base.z),1.4)
	camera.kick(0.8)
	map.sounds.play_event("hammer_big")
	var rest := rest_positions[slot]
	var shake := _track(model.create_tween())
	for k in range(6):
		var push := Vector3(0.09*(1.0 - k/6.0)*(1.0 if k % 2 == 0 else -1.0),0.0,0.05*(1.0 - k/6.0)*(1.0 if k % 3 == 0 else -1.0))
		shake.tween_property(model,"position",rest + push,0.05)
	shake.tween_property(model,"position",rest,0.06)
	shake.tween_callback(func() -> void: village.set_damage(slot,int(receipt.damage_after)))


func _dig_spot() -> Vector3:
	if cameo and is_instance_valid(cameo):
		return cameo.to_global(Vector3(0.45,0.0,0.32))
	return building_point(int(receipt.slot))


func _grow_hole(spot: Vector3) -> void:
	if hole == null:
		hole = MeshInstance3D.new()
		var pit := CylinderMesh.new()
		pit.top_radius = 0.3
		pit.bottom_radius = 0.3
		pit.height = 0.02
		pit.radial_segments = 16
		var earth := StandardMaterial3D.new()
		earth.albedo_color = Color("#4a2e1c")
		earth.roughness = 1.0
		pit.material = earth
		hole.mesh = pit
		hole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fx.add_child(hole)
		hole.global_position = Vector3(spot.x,0.235,spot.z)
		hole.scale = Vector3(0.2,1,0.2)
	var grow := _track(hole.create_tween())
	grow.tween_property(hole,"scale",hole.scale + Vector3(0.3,0,0.3),0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _jackpot_light(spot: Vector3) -> void:
	var beam := MeshInstance3D.new()
	var pillar := CylinderMesh.new()
	pillar.top_radius = 0.55
	pillar.bottom_radius = 0.35
	pillar.height = 5.0
	pillar.radial_segments = 16
	var light := StandardMaterial3D.new()
	light.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	light.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	light.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	light.cull_mode = BaseMaterial3D.CULL_DISABLED
	light.albedo_color = Color(1.0,0.85,0.4,0.0)
	pillar.material = light
	beam.mesh = pillar
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fx.add_child(beam)
	beam.global_position = Vector3(spot.x,2.5,spot.z)
	polish.ring_burst(Vector3(spot.x,0.1,spot.z),Color("#ffe27a"),3.2,0.8)
	polish.sparkle_burst(spot + Vector3.UP*0.8,Color("#fff0a8"),1.6)
	var glow := _track(beam.create_tween())
	glow.tween_property(light,"albedo_color:a",0.5,0.25)
	glow.tween_interval(0.9)
	glow.tween_property(light,"albedo_color:a",0.0,0.5)
	glow.tween_callback(beam.queue_free)


func _on_attack_finished(_confirmed: Dictionary) -> void:
	if playing:
		_end()


func _cameo_done() -> void:
	cameo = null
	if playing:
		_end()


func _end() -> void:
	playing = false
	_final_state()
	finished.emit(receipt)


## Skip: stop everything and show the saved outcome immediately.
func skip() -> void:
	if not playing:
		return
	if kind == "attack":
		attack.fast_forward()
		if playing:
			_end()
		return
	for tween in tweens:
		if tween and tween.is_valid():
			tween.kill()
	tweens.clear()
	if cameo and is_instance_valid(cameo):
		cameo.tree_exited.disconnect(_cameo_done)
		cameo.queue_free()
		cameo = null
	for child in fx.get_children():
		child.queue_free()
	hole = null
	if not impacted:
		impact.emit(receipt)
	_end()


func _final_state() -> void:
	if receipt.is_empty():
		return
	var slot := int(receipt.slot)
	village.models[slot].position = rest_positions[slot]
	if kind == "attack":
		village.set_damage(slot,int(receipt.get("damage_after",0)))
		show_shields(int(receipt.get("shields_after",0)))


## Puts the player's own village back exactly as saved.
func exit(player_state: Dictionary) -> void:
	skip()
	if kind == "attack" and pongo != null:
		glow.clear()
		attack.stop()
		effects.clear_all()
		var model_at: Array[Vector3] = rest_positions
		for i in range(village.models.size()):
			village.models[i].position = model_at[i]
			village.models[i].scale = rest_scales[i]
		pongo = null
		map.patrol.give_back()
	active = false
	receipt = {}
	for child in fx.get_children():
		child.queue_free()
	hole = null
	for i in range(6):
		village.set_level(i,int(player_state.levels[i]))
		village.set_damage(i,int(player_state.damage[i]))
	map.enamel.albedo_color = Color.WHITE
	for node in hidden_nodes:
		if is_instance_valid(node):
			node.show()
	hidden_nodes.clear()
	dome.hide()
	sign.hide()
	marker.hide()
	camera.occluders = map._building_bounds()
	camera.return_home()
