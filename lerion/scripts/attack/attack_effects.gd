extends Node3D
## Etapa 4.7.4 · the effects of Pongo's hammer blow, built once and reused (pooling): no physics bodies,
## no per-blow allocation, a fixed number of objects (budget below) whatever the quality.
##   dust      a cloud of stylised puffs (low-poly spheres) that billow out of the building's base
##   debris    planks, stones and roof tiles leaving the roof and walls: ballistic fragments with one
##             bounce, then they shrink away (temporary, the building model is never broken)
##   tools     a wrench, a screwdriver and a small hammer jumping out of the dust
##   shield    the blue magic shield (shield.gdshader): appears, ripples where the hammer hit, breaks
##   pops      comic words (BUM!, BONK!) that pop up and drift off
## Speed (x1 / x2 / skip) is the `speed` property: every motion here advances by delta * speed.
const SHIELD_SHADER := preload("res://assets/attack/shield.gdshader")
const DUST := 14
const DEBRIS := 26
const GRAVITY := 13.0
const GROUND := 0.26

var speed := 1.0
var map: Node3D
var dust_pool: Array[MeshInstance3D] = []
var dust_state: Array[Dictionary] = []
var debris_pool: Array[MeshInstance3D] = []
var debris_state: Array[Dictionary] = []
var tool_pool: Array[Node3D] = []
var tool_state: Array[Dictionary] = []
var shield: MeshInstance3D
var shield_material: ShaderMaterial
var shield_age := -1.0
var shield_phase := "off"
var shield_clock := 0.0
var pops: Array[Label3D] = []
var pop_state: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()
var reduced := false


func setup(owner_map: Node3D) -> void:
	map = owner_map
	name = "EfecteAtac"
	rng.seed = 4741
	_build_dust()
	_build_debris()
	_build_tools()
	_build_shield()
	_build_pops()


func busy() -> bool:
	for state in dust_state + debris_state + tool_state + pop_state:
		if bool(state.live):
			return true
	return shield_phase != "off"


func clear_all() -> void:
	for i in range(DUST):
		dust_state[i].live = false
		dust_pool[i].visible = false
	for i in range(DEBRIS):
		debris_state[i].live = false
		debris_pool[i].visible = false
	for i in range(tool_pool.size()):
		tool_state[i].live = false
		tool_pool[i].visible = false
	for i in range(pops.size()):
		pop_state[i].live = false
		pops[i].visible = false
	shield.visible = false
	shield_phase = "off"


## ---- Build ---------------------------------------------------------------------------------------------------

func _build_dust() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 9
	sphere.rings = 5
	for i in range(DUST):
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = Color(0.97,0.91,0.8,0.0)
		var puff := MeshInstance3D.new()
		puff.mesh = sphere
		puff.material_override = material
		puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		puff.visible = false
		add_child(puff)
		dust_pool.append(puff)
		dust_state.append({"live": false})


func _build_debris() -> void:
	var plank := BoxMesh.new()
	plank.size = Vector3(0.55,0.09,0.15)
	var stone := BoxMesh.new()
	stone.size = Vector3(0.24,0.2,0.22)
	var tile := BoxMesh.new()
	tile.size = Vector3(0.3,0.05,0.28)
	var kinds := [[plank,Color("#b0713a")],[stone,Color("#9c9aa3")],[tile,Color("#3f68cf")],[plank,Color("#8f5a2e")],[stone,Color("#c9c3b6")]]
	for i in range(DEBRIS):
		var kind: Array = kinds[i % kinds.size()]
		var material := StandardMaterial3D.new()
		material.albedo_color = kind[1]
		material.roughness = 0.8
		var piece := MeshInstance3D.new()
		piece.mesh = kind[0]
		piece.material_override = material
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		piece.visible = false
		add_child(piece)
		debris_pool.append(piece)
		debris_state.append({"live": false})


func _build_tools() -> void:
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color("#aeb4c2")
	steel.metallic = 0.4
	steel.roughness = 0.4
	var red := StandardMaterial3D.new()
	red.albedo_color = Color("#e5483c")
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color("#a8622d")
	var specs := [
		[[Vector3(0.55,0.08,0.06),Vector3.ZERO,steel],[Vector3(0.16,0.2,0.07),Vector3(0.3,0.0,0.0),steel]],
		[[Vector3(0.32,0.07,0.07),Vector3.ZERO,red],[Vector3(0.3,0.03,0.03),Vector3(0.3,0.0,0.0),steel]],
		[[Vector3(0.45,0.06,0.06),Vector3.ZERO,wood],[Vector3(0.18,0.16,0.16),Vector3(0.22,0.0,0.0),steel]]]
	for spec: Array in specs:
		var tool := Node3D.new()
		for piece: Array in spec:
			var part := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = piece[0]
			part.mesh = box
			part.position = piece[1]
			part.material_override = piece[2]
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			tool.add_child(part)
		tool.visible = false
		add_child(tool)
		tool_pool.append(tool)
		tool_state.append({"live": false})


func _build_shield() -> void:
	shield = MeshInstance3D.new()
	var shell := SphereMesh.new()
	shell.radius = 2.15
	shell.height = 4.3
	shell.radial_segments = 28
	shell.rings = 14
	shield_material = ShaderMaterial.new()
	shield_material.shader = SHIELD_SHADER
	shell.material = shield_material
	shield.mesh = shell
	shield.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shield.visible = false
	add_child(shield)


func _build_pops() -> void:
	for i in range(2):
		var label := Label3D.new()
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.font_size = 120
		label.outline_size = 32
		label.pixel_size = 0.0036
		label.no_depth_test = true
		label.outline_modulate = Color("#3b1d0e")
		label.visible = false
		add_child(label)
		pops.append(label)
		pop_state.append({"live": false})


## ---- Spawning ----------------------------------------------------------------------------------------------------

## A cloud of dust around `at` (ground level); radius is the building's half width.
func dust(at: Vector3, radius := 1.5, strength := 1.0) -> void:
	var count := roundi(DUST*clampf(strength,0.3,1.0)*(0.6 if reduced else 1.0))
	radius *= 1.35
	for i in range(count):
		var s := _free(dust_state)
		if s < 0:
			return
		var a := TAU*float(i)/float(count) + rng.randf_range(-0.2,0.2)
		var r := radius*rng.randf_range(0.7,1.1)
		dust_state[s] = {"live": true, "age": 0.0, "life": rng.randf_range(0.95,1.35), "from": at + Vector3(cos(a)*r*0.4,0.1,sin(a)*r*0.4),
			"vel": Vector3(cos(a)*rng.randf_range(1.2,2.2),rng.randf_range(0.7,1.6),sin(a)*rng.randf_range(1.2,2.2)), "size": rng.randf_range(1.5,2.5), "grey": rng.randf_range(0.88,1.0)}
		dust_pool[s].visible = true
		dust_pool[s].position = dust_state[s].from
		dust_pool[s].scale = Vector3.ONE*0.2


## Fragments leave `box` (the building's bounds) from the top and the walls, away from `from`.
func debris(box: AABB, from: Vector3, count := 22) -> void:
	count = mini(count,DEBRIS) if not reduced else mini(count,12)
	for i in range(count):
		var s := _free(debris_state)
		if s < 0:
			return
		var start := Vector3(box.position.x + box.size.x*rng.randf(),box.position.y + box.size.y*rng.randf_range(0.35,1.0),box.position.z + box.size.z*rng.randf())
		var away := (start - from)
		away.y = 0.0
		away = away.normalized() if away.length() > 0.05 else Vector3(rng.randf_range(-1.0,1.0),0.0,rng.randf_range(-1.0,1.0)).normalized()
		debris_state[s] = {"live": true, "age": 0.0, "life": rng.randf_range(1.5,2.1), "vel": away*rng.randf_range(1.2,3.6) + Vector3(0.0,rng.randf_range(4.2,7.8),0.0),
			"spin": Vector3(rng.randf_range(-9.0,9.0),rng.randf_range(-9.0,9.0),rng.randf_range(-9.0,9.0)), "bounced": false, "size": rng.randf_range(0.8,1.3)}
		debris_pool[s].position = start
		debris_pool[s].rotation = Vector3(rng.randf_range(0.0,TAU),rng.randf_range(0.0,TAU),0.0)
		debris_pool[s].scale = Vector3.ONE*debris_state[s].size
		debris_pool[s].visible = true


func tools(at: Vector3) -> void:
	for i in range(tool_pool.size()):
		var a := rng.randf_range(0.0,TAU)
		tool_state[i] = {"live": true, "age": 0.0, "life": rng.randf_range(1.7,2.2), "vel": Vector3(cos(a)*rng.randf_range(1.0,2.2),rng.randf_range(5.2,7.0),sin(a)*rng.randf_range(1.0,2.2)),
			"spin": Vector3(rng.randf_range(-8.0,8.0),rng.randf_range(-8.0,8.0),rng.randf_range(-10.0,10.0)), "bounced": false}
		tool_pool[i].position = at
		tool_pool[i].visible = true


func pop(text: String, at: Vector3, color: Color, size := 1.0) -> void:
	var s := _free(pop_state)
	if s < 0:
		s = 0
	pops[s].text = text
	pops[s].modulate = color
	pops[s].position = at
	pops[s].scale = Vector3.ONE*0.2
	pops[s].visible = true
	pop_state[s] = {"live": true, "age": 0.0, "life": 1.15, "at": at, "size": size}


## The shield appears around `centre` (building centre, raised); it keeps glowing until broken.
func shield_on(centre: Vector3) -> void:
	shield.position = centre + Vector3(0.0,0.9,0.0)
	shield.visible = true
	shield_phase = "in"
	shield_clock = 0.0
	shield_material.set_shader_parameter("fade",0.0)
	shield_material.set_shader_parameter("ripple",1.0)
	shield_material.set_shader_parameter("flash",0.0)


func shield_hit(point: Vector3) -> void:
	shield_material.set_shader_parameter("hit_point",point)
	shield_age = 0.0


func shield_break() -> void:
	if shield_phase == "off":
		return
	shield_phase = "out"
	shield_clock = 0.0


func _free(states: Array[Dictionary]) -> int:
	for i in range(states.size()):
		if not bool(states[i].live):
			return i
	return -1


## ---- Frame ---------------------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	var dt := delta*speed
	for i in range(dust_state.size()):
		if bool(dust_state[i].live):
			_step_dust(i,dt)
	for i in range(debris_state.size()):
		if bool(debris_state[i].live):
			_step_body(debris_pool[i],debris_state[i],dt,GROUND + 0.04)
			if not bool(debris_state[i].live):
				debris_pool[i].visible = false
	for i in range(tool_state.size()):
		if bool(tool_state[i].live):
			_step_body(tool_pool[i],tool_state[i],dt,GROUND + 0.06)
			if not bool(tool_state[i].live):
				tool_pool[i].visible = false
	for i in range(pop_state.size()):
		if bool(pop_state[i].live):
			_step_pop(i,dt)
	_step_shield(dt)


func _step_dust(i: int, dt: float) -> void:
	var s := dust_state[i]
	s.age = float(s.age) + dt
	var u := clampf(float(s.age)/float(s.life),0.0,1.0)
	if u >= 1.0:
		s.live = false
		dust_pool[i].visible = false
		return
	var vel: Vector3 = s.vel
	var drag := exp(-2.1*float(s.age))
	dust_pool[i].position = (s.from as Vector3) + vel*((1.0 - drag)/2.1) + Vector3(0.0,0.5*float(s.age),0.0)
	var grow := lerpf(0.25,float(s.size),1.0 - pow(1.0 - u,2.4))
	dust_pool[i].scale = Vector3.ONE*grow
	var material := dust_pool[i].material_override as StandardMaterial3D
	var g := float(s.grey)
	material.albedo_color = Color(0.97*g,0.91*g,0.8*g,0.9*(1.0 - u)*smoothstep(0.0,0.08,u))


func _step_body(node: Node3D, s: Dictionary, dt: float, ground: float) -> void:
	s.age = float(s.age) + dt
	if float(s.age) >= float(s.life):
		s.live = false
		return
	var vel: Vector3 = s.vel
	vel.y -= GRAVITY*dt
	node.position += vel*dt
	if node.position.y < ground and vel.y < 0.0:
		node.position.y = ground
		vel.y = -vel.y*0.34
		vel.x *= 0.7
		vel.z *= 0.7
		s.spin = (s.spin as Vector3)*0.5
		if not bool(s.bounced):
			s.bounced = true
	s.vel = vel
	node.rotation += (s.spin as Vector3)*dt
	var fade := clampf((float(s.life) - float(s.age))/0.35,0.0,1.0)
	node.scale = Vector3.ONE*maxf(0.01,fade)*float(s.get("size",1.0))


func _step_pop(i: int, dt: float) -> void:
	var s := pop_state[i]
	s.age = float(s.age) + dt
	var u := clampf(float(s.age)/float(s.life),0.0,1.0)
	if u >= 1.0:
		s.live = false
		pops[i].visible = false
		return
	var grow := 1.0 + 0.0
	var pop_in := clampf(float(s.age)/0.16,0.0,1.0)
	grow = float(s.size)*(0.2 + 1.0*(1.0 - pow(1.0 - pop_in,3.0)) + 0.12*sin(float(s.age)*18.0)*(1.0 - u))
	pops[i].scale = Vector3.ONE*grow
	pops[i].position = (s.at as Vector3) + Vector3(0.0,0.9*u,0.0)
	var m := pops[i].modulate
	m.a = 1.0 - smoothstep(0.65,1.0,u)
	pops[i].modulate = m
	pops[i].outline_modulate.a = m.a


func _step_shield(dt: float) -> void:
	if shield_phase == "off":
		return
	shield_clock += dt
	if shield_age >= 0.0:
		shield_age += dt
		var ripple := clampf(shield_age/0.9,0.0,1.0)
		shield_material.set_shader_parameter("ripple",ripple)
		shield_material.set_shader_parameter("flash",maxf(0.0,1.0 - shield_age/0.28))
		if ripple >= 1.0:
			shield_age = -1.0
	match shield_phase:
		"in":
			var u := clampf(shield_clock/0.22,0.0,1.0)
			shield_material.set_shader_parameter("fade",u)
			shield.scale = Vector3.ONE*(0.85 + 0.15*(1.0 - pow(1.0 - u,3.0)))
			if u >= 1.0:
				shield_phase = "hold"
		"hold":
			shield_material.set_shader_parameter("fade",0.85 + 0.15*sin(shield_clock*7.0))
		"out":
			var u := clampf(shield_clock/0.6,0.0,1.0)
			shield_material.set_shader_parameter("fade",(1.0 - u)*(0.7 + 0.5*sin(u*40.0)*0.5))
			shield.scale = Vector3.ONE*(1.0 + 0.3*u)
			if u >= 1.0:
				shield_phase = "off"
				shield.visible = false
