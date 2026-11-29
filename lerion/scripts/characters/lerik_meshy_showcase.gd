extends Node3D
## Etapa 4.7.1 · Lerik Meshy showcase. The model as it stands on the board (scenes/characters/
## lerik_meshy.tscn) driven by the game's own LerikAnimator: rotate 360°, zoom, fixed views, the
## imported clip and the game reactions, material checks, counts, and the previous Lerik beside it.
## Presentation only; nothing is saved. Open scenes/lerik_meshy_showcase.tscn and press F6.
##   Views 1–6 · drag = rotate · wheel / pinch / slider = zoom
const LerikModel := preload("res://scripts/characters/lerik_model.gd")
const Animator := preload("res://scripts/board/lerik_animator.gd")
const VIEWS := {"Față": 0.0, "3/4 față": -0.65, "Stânga": -PI*0.5, "Spate": PI, "Dreapta": PI*0.5, "3/4 spate": PI + 0.65}
const VIEW_ORDER := ["Față", "3/4 față", "Stânga", "Spate", "Dreapta", "3/4 spate"]
## Actions -> what they play. "Walk" has no clip in the GLB (see docs): it is listed, disabled.
const ACTIONS := ["Idle", "Run", "Walk", "Watch Dice", "Dice Reaction", "Land", "Celebrate", "Surprise", "Confused"]
const MATERIALS := ["Material original (în joc)", "Fețe spate ascunse (comparație)", "Doar culoare", "Gri (fără texturi)"]

var turntable := Node3D.new()
var pawn := Node3D.new()
var body: Node3D
var shade: MeshInstance3D
var animator: Animator
var twin: Node3D
var camera := Camera3D.new()
var yaw := 0.0
var target_yaw := 0.0
var spin := false
var zoom := 1.0
var running := false
var run_step := 0.0
var dragging := false
var material_view := 0
var status: Label
var counts: Label
var ui := CanvasLayer.new()
var stats := {}


func _ready() -> void:
	var env := WorldEnvironment.new()
	var sky := Environment.new()
	sky.background_mode = Environment.BG_COLOR
	sky.background_color = Color("#f6ead8")
	sky.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	sky.ambient_light_color = Color("#fff4e6")
	# The board's light (board_ambient.gd 0.41, sun 0.8): the Meshy PBR textures wash out to yellow
	# under the brighter light of the procedural showcase, so this scene matches the game.
	sky.ambient_light_energy = 0.41
	sky.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = sky
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-48.0),deg_to_rad(28.0),0.0)
	sun.light_energy = 0.8
	# No real-time shadow here (the soft disc under Lerik stays): in this small bright scene the
	# shadowed sun washed the textures out on the GL Compatibility renderer; on the board they are right.
	sun.shadow_enabled = false
	add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation = Vector3(deg_to_rad(-20.0),deg_to_rad(200.0),0.0)
	fill.light_energy = 0.2
	add_child(fill)
	var floor_mesh := CylinderMesh.new()
	floor_mesh.top_radius = 1.6
	floor_mesh.bottom_radius = 1.65
	floor_mesh.height = 0.08
	floor_mesh.radial_segments = 40
	var grass := StandardMaterial3D.new()
	grass.albedo_color = Color("#8fcf5a")
	grass.roughness = 0.9
	floor_mesh.material = grass
	var floor_node := MeshInstance3D.new()
	floor_node.mesh = floor_mesh
	floor_node.position.y = -0.04
	add_child(floor_node)
	add_child(turntable)
	turntable.add_child(pawn)
	body = LerikModel.MESHY.instantiate()
	body.scale = Vector3.ONE*1.2
	pawn.add_child(body)
	var shadow := QuadMesh.new()
	shadow.size = Vector2(0.9,0.9)
	shade = MeshInstance3D.new()
	shade.mesh = shadow
	shade.rotation.x = -PI*0.5
	shade.position.y = 0.005
	var dark := StandardMaterial3D.new()
	dark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dark.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dark.albedo_color = Color(0,0,0,0.18)
	shadow.material = dark
	pawn.add_child(shade)
	animator = Animator.new()
	add_child(animator)
	animator.setup(pawn,body,shade)
	animator.rng.seed = 7
	stats = measure(body)
	camera.fov = 30.0
	add_child(camera)
	_place_camera()
	_build_ui()
	_update_counts()


## Triangles, vertices, surfaces (draw calls), materials, textures, bones and clips of a model.
static func measure(node: Node) -> Dictionary:
	var tris := 0
	var verts := 0
	var surfaces := 0
	var materials := {}
	var textures := {}
	var largest := 0
	for mesh: MeshInstance3D in node.find_children("*","MeshInstance3D",true,false):
		for s in range(mesh.mesh.get_surface_count()):
			surfaces += 1
			var arrays := mesh.mesh.surface_get_arrays(s)
			var vertex := arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
			verts += vertex.size()
			tris += (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size()/3 if arrays[Mesh.ARRAY_INDEX] != null else vertex.size()/3
			var mat := mesh.mesh.surface_get_material(s)
			if mat:
				materials[mat] = true
			if mat is BaseMaterial3D:
				for tex: Texture2D in [mat.albedo_texture, mat.normal_texture, mat.roughness_texture, mat.metallic_texture]:
					if tex:
						textures[tex] = true
						largest = maxi(largest,tex.get_width())
	var bones := 0
	for skeleton: Skeleton3D in node.find_children("*","Skeleton3D",true,false):
		bones += skeleton.get_bone_count()
	var clips: Array[String] = []
	for player: AnimationPlayer in node.find_children("*","AnimationPlayer",true,false):
		for clip: String in player.get_animation_list():
			# The rig's "lerik/Repaus" is the skeleton's rest pose, not a clip of the file.
			if not clip.begins_with("lerik/"):
				clips.append(clip)
	return {"triangles": tris, "vertices": verts, "surfaces": surfaces, "materials": materials.size(),
		"textures": textures.size(), "texture_size": largest, "bones": bones, "clips": clips}


func _place_camera() -> void:
	camera.position = Vector3(0,1.15 + 0.15*zoom,5.2*zoom)
	camera.look_at(Vector3(0,1.0,0))


func _build_ui() -> void:
	add_child(ui)
	var col := VBoxContainer.new()
	col.position = Vector2(12,12)
	col.add_theme_constant_override("separation",6)
	ui.add_child(col)
	status = Label.new()
	status.add_theme_font_size_override("font_size",20)
	status.add_theme_color_override("font_color",Color("#3b2a4a"))
	status.text = "Lerik Meshy · showcase"
	col.add_child(status)
	counts = Label.new()
	counts.add_theme_font_size_override("font_size",15)
	counts.add_theme_color_override("font_color",Color("#3b2a4a"))
	counts.custom_minimum_size.x = 690
	counts.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(counts)
	var views := HFlowContainer.new()
	views.custom_minimum_size.x = 690
	col.add_child(views)
	for name: String in VIEW_ORDER:
		_button(views,name,show_view.bind(name))
	_button(views,"Rotire 360°",func() -> void: spin = not spin)
	_button(views,"Comparație cu Lerik vechi",toggle_twin)
	var actions := HFlowContainer.new()
	actions.custom_minimum_size.x = 690
	col.add_child(actions)
	for name: String in ACTIONS:
		var b := _button(actions,name,play_action.bind(name))
		if name == "Walk":
			b.disabled = true
			b.tooltip_text = "Nu există clip Walk în GLB-ul Meshy (vezi documentația)."
	var mats := HFlowContainer.new()
	mats.custom_minimum_size.x = 690
	col.add_child(mats)
	for i in range(MATERIALS.size()):
		_button(mats,MATERIALS[i],set_material_view.bind(i))
	var slider := HSlider.new()
	slider.min_value = 0.35
	slider.max_value = 1.6
	slider.step = 0.01
	slider.value = zoom
	slider.custom_minimum_size = Vector2(300,32)
	slider.value_changed.connect(func(value: float) -> void:
		zoom = value
		_place_camera())
	col.add_child(slider)


func _button(parent: Control, text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0,44)
	b.add_theme_font_size_override("font_size",17)
	b.pressed.connect(action)
	parent.add_child(b)
	return b


func _update_counts() -> void:
	counts.text = "%d triunghiuri · %d vârfuri · %d suprafețe (draw calls) · %d material · %d texturi %d px · schelet %d oase · clipuri GLB: %s (+ Repaus = poza de repaus) · redare: %s · material: %s" % [
		int(stats.triangles),int(stats.vertices),int(stats.surfaces),int(stats.materials),int(stats.textures),int(stats.texture_size),
		int(stats.bones),", ".join(stats.clips),body.clip_name(),MATERIALS[material_view]]


func show_view(name: String) -> void:
	spin = false
	target_yaw = float(VIEWS.get(name,0.0))


## Jumps straight to a view (captures and tests).
func snap_view(name: String) -> void:
	show_view(name)
	yaw = target_yaw
	turntable.rotation.y = yaw


func play_action(name: String) -> void:
	running = false
	animator.settle()
	match name:
		"Idle":
			animator.idle_timer = 0.4
		"Run":
			running = true
			run_step = 0.0
			animator.start_run(0.0,1000,1.6)
		"Walk":
			status.text = "Lerik · Walk: clipul nu există în GLB"
			return
		"Watch Dice":
			animator.watch_dice(pawn.global_position + pawn.global_basis.z*2.0 + Vector3(0.9,0.0,0.0))
		"Dice Reaction":
			animator.react_to_dice(11)
		"Land":
			animator.land("normal",7)
		"Celebrate":
			animator.land("big",7)
		"Surprise":
			animator.play("surprise")
		"Confused":
			animator.play("confused")
	status.text = "Lerik · %s" % name


## 0 the imported material as used in the game, 1 back faces culled (comparison), 2 colour only, 3 grey.
func set_material_view(index: int) -> void:
	material_view = index
	for mesh: MeshInstance3D in body.find_children("*","MeshInstance3D",true,false):
		for s in range(mesh.mesh.get_surface_count()):
			var source := mesh.mesh.surface_get_material(s) as BaseMaterial3D
			if index == 0:
				mesh.set_surface_override_material(s,null)
				continue
			var mat: BaseMaterial3D = source.duplicate()
			match index:
				1:
					mat.cull_mode = BaseMaterial3D.CULL_BACK
				2:
					mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
					mat.normal_enabled = false
				3:
					mat.albedo_texture = null
					mat.albedo_color = Color("#b9b4ad")
			mesh.set_surface_override_material(s,mat)
	_update_counts()


## The previous (procedural) Lerik beside the new one, same scale, for comparison.
func toggle_twin() -> void:
	if twin:
		twin.queue_free()
		twin = null
		pawn.position.x = 0.0
		return
	twin = LerikModel.PROCEDURAL.instantiate()
	twin.set_script(LerikModel.POSE)
	twin.scale = Vector3.ONE*1.2
	twin.position = Vector3(0.75,0,0)
	turntable.add_child(twin)
	twin.apply({"lift": 0.02})
	pawn.position.x = -0.75


func _process(delta: float) -> void:
	if spin:
		target_yaw += delta*0.8
	yaw = lerp_angle(yaw,target_yaw,1.0 - exp(-delta*8.0)) if not spin else target_yaw
	turntable.rotation.y = yaw
	if running:
		run_step += delta*0.9
		animator.drive_run(run_step,0.0)
	if Engine.get_process_frames() % 15 == 0:
		_update_counts()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode >= KEY_1 and event.keycode <= KEY_6:
		show_view(VIEW_ORDER[event.keycode - KEY_1])
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = maxf(0.35,zoom - 0.05)
			_place_camera()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = minf(1.6,zoom + 0.05)
			_place_camera()
	elif event is InputEventMouseMotion and dragging:
		spin = false
		target_yaw += event.relative.x*0.01
		yaw = target_yaw
	elif event is InputEventScreenDrag:
		spin = false
		target_yaw += event.relative.x*0.01
		yaw = target_yaw
	elif event is InputEventMagnifyGesture:
		zoom = clampf(zoom/event.factor,0.35,1.6)
		_place_camera()
