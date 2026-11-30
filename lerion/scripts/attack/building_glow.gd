extends Node3D
## Etapa 4.7.4 · which buildings of the opposing village can be chosen, and which one is chosen.
## A building that can be attacked gets a luminous contour (a rim glow, outline.gdshader, laid over the
## model as its material overlay, pulsing softly) and a small arrow bobbing above it; the chosen one gets a stronger contour, a larger
## arrow and a ground ring. A building that cannot be chosen (not built, protected Mine, 2 damages) gets
## a grey cross instead: nothing glows for it. Presentation only; eligibility comes from the save.
const SHADER := preload("res://assets/attack/outline.gdshader")
const GOLD := Color(1.0,0.86,0.28,1.0)
const WHITE := Color(1.0,0.97,0.78,1.0)

var village: Node3D
var slots := {}
var selected := -1
var age := 0.0
var ring: MeshInstance3D


func setup(owner_village: Node3D) -> void:
	village = owner_village
	name = "ContureClădiri"
	ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 1.55
	torus.outer_radius = 1.9
	torus.rings = 40
	torus.ring_segments = 6
	var lit := StandardMaterial3D.new()
	lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lit.albedo_color = Color("#ffe27a")
	torus.material = lit
	ring.mesh = torus
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.visible = false
	add_child(ring)
	set_process(false)


## Dresses the six buildings: `eligible[slot]` says whether it can be chosen.
func show_for(eligible: Array) -> void:
	clear()
	for slot in range(village.models.size()):
		var model: Node3D = village.models[slot]
		if not model.visible:
			continue
		var entry := {"parts": [], "arrow": null, "cross": null, "ok": bool(eligible[slot]), "top": 0.0}
		var top := model.global_position.y
		for part: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
			top = maxf(top,(part.global_transform*part.get_aabb()).end.y) if not part.has_meta("decor") else top
		entry.top = top
		if bool(eligible[slot]):
			var material := ShaderMaterial.new()
			material.shader = SHADER
			material.set_shader_parameter("tint",GOLD)
			entry.material = material
			for part: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
				if part.has_meta("decor") or part.mesh == null:
					continue
				part.material_overlay = material
				entry.parts.append(part)
			var arrow := MeshInstance3D.new()
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = 0.3
			cone.height = 0.55
			cone.radial_segments = 8
			var glow := StandardMaterial3D.new()
			glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			glow.albedo_color = Color("#ffd23a")
			cone.material = glow
			arrow.mesh = cone
			arrow.rotation.x = PI
			arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(arrow)
			entry.arrow = arrow
		else:
			var cross := Label3D.new()
			cross.text = "✕"
			cross.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			cross.font_size = 64
			cross.outline_size = 12
			cross.pixel_size = 0.008
			cross.modulate = Color(0.78,0.74,0.82,0.85)
			cross.outline_modulate = Color("#2b1d33")
			cross.no_depth_test = true
			add_child(cross)
			entry.cross = cross
		slots[slot] = entry
	_place()
	selected = -1
	set_process(true)


func clear() -> void:
	for slot: int in slots:
		for part: MeshInstance3D in slots[slot].parts:
			if is_instance_valid(part):
				part.material_overlay = null
		if slots[slot].arrow and is_instance_valid(slots[slot].arrow):
			slots[slot].arrow.queue_free()
		if slots[slot].cross and is_instance_valid(slots[slot].cross):
			slots[slot].cross.queue_free()
	slots.clear()
	selected = -1
	ring.visible = false
	set_process(false)


func hide_marks() -> void:
	for slot: int in slots:
		for part: MeshInstance3D in slots[slot].parts:
			if is_instance_valid(part):
				part.material_overlay = null
		if slots[slot].arrow:
			slots[slot].arrow.visible = false
		if slots[slot].cross:
			slots[slot].cross.visible = false
	ring.visible = false
	set_process(false)


func select(slot: int) -> void:
	selected = slot
	if slot < 0 or not slots.has(slot):
		ring.visible = false
		return
	var model: Node3D = village.models[slot]
	ring.position = Vector3(model.global_position.x,0.58,model.global_position.z)
	ring.visible = bool(slots[slot].ok)
	ring.scale = Vector3.ONE*0.85
	var pop := ring.create_tween()
	pop.tween_property(ring,"scale",Vector3.ONE,0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _place() -> void:
	for slot: int in slots:
		var entry: Dictionary = slots[slot]
		var model: Node3D = village.models[slot]
		var at := Vector3(model.global_position.x,float(entry.top) + 0.75,model.global_position.z)
		if entry.arrow:
			(entry.arrow as Node3D).position = at
		if entry.cross:
			(entry.cross as Node3D).position = at


func _process(delta: float) -> void:
	age += delta
	for slot: int in slots:
		var entry: Dictionary = slots[slot]
		var chosen := slot == selected
		if entry.ok:
			var pulse := 0.62 + 0.38*sin(age*3.2 + float(slot))
			var material: ShaderMaterial = entry.material
			material.set_shader_parameter("pulse",pulse)
			material.set_shader_parameter("strength",1.9 if chosen else 1.0)
			material.set_shader_parameter("tint",WHITE if chosen else GOLD)
			var arrow: Node3D = entry.arrow
			var bob := sin(age*4.0 + float(slot)*1.3)*0.12
			arrow.position.y = float(entry.top) + 0.75 + bob + (0.25 if chosen else 0.0)
			arrow.scale = Vector3.ONE*(1.45 if chosen else 1.0)
	if ring.visible:
		ring.rotation.y += delta*0.8
