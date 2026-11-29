extends Node3D
## Lerik Meshy · test scene. Inspect the Meshy model (and the models built from it by
## tools/lerik_meshy/build_lerik_meshy.py) next to the current Lerik: rotate, zoom, switch the
## material view, play the animations the file really contains, read the triangle and bone counts.
## Presentation only; nothing is saved. Open scenes/lerik_meshy_showcase.tscn and press F6.
##   Drag = rotate · wheel / pinch / slider = zoom · keys 1–4 = material view
const Models := preload("res://scripts/characters/lerik_meshy_models.gd")
const VIEWS := ["Material complet", "Doar culoare (fără lumină)", "Fără texturi (gri)", "Normale"]

var turntable := Node3D.new()
var holder := Node3D.new()
var model: Node3D
var player: AnimationPlayer
var camera := Camera3D.new()
var yaw := 0.0
var zoom := 1.0
var spin := false
var dragging := false
var view := 0
var current := ""
var info: Label
var clips: HFlowContainer
var ui := CanvasLayer.new()
var stats := {}


func _ready() -> void:
	var env := WorldEnvironment.new()
	var sky := Environment.new()
	sky.background_mode = Environment.BG_COLOR
	sky.background_color = Color("#f6ead8")
	sky.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	sky.ambient_light_color = Color("#fff4e6")
	sky.ambient_light_energy = 0.8
	sky.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = sky
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-48.0),deg_to_rad(28.0),0.0)
	sun.shadow_enabled = true
	add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation = Vector3(deg_to_rad(-20.0),deg_to_rad(200.0),0.0)
	fill.light_energy = 0.35
	add_child(fill)
	var floor_mesh := CylinderMesh.new()
	floor_mesh.top_radius = 1.6
	floor_mesh.bottom_radius = 1.65
	floor_mesh.height = 0.08
	var grass := StandardMaterial3D.new()
	grass.albedo_color = Color("#8fcf5a")
	floor_mesh.material = grass
	var floor_node := MeshInstance3D.new()
	floor_node.mesh = floor_mesh
	floor_node.position.y = -0.04
	add_child(floor_node)
	add_child(turntable)
	turntable.add_child(holder)
	camera.fov = 30.0
	add_child(camera)
	_place_camera()
	_build_ui()
	show_model(Models.default_key())


func _place_camera() -> void:
	camera.position = Vector3(0,1.15 + 0.15*zoom,5.2*zoom)
	camera.look_at(Vector3(0,1.0,0))


func _build_ui() -> void:
	add_child(ui)
	var col := VBoxContainer.new()
	col.position = Vector2(12,12)
	col.add_theme_constant_override("separation",6)
	ui.add_child(col)
	info = Label.new()
	info.add_theme_font_size_override("font_size",18)
	info.add_theme_color_override("font_color",Color("#3b2a4a"))
	info.custom_minimum_size.x = 690
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(info)
	var models := HFlowContainer.new()
	models.custom_minimum_size.x = 690
	col.add_child(models)
	for key: String in Models.keys():
		_button(models,Models.label(key),show_model.bind(key))
	var views := HFlowContainer.new()
	views.custom_minimum_size.x = 690
	col.add_child(views)
	for i in range(VIEWS.size()):
		_button(views,VIEWS[i],set_view.bind(i))
	_button(views,"Rotire automată",func() -> void: spin = not spin)
	clips = HFlowContainer.new()
	clips.custom_minimum_size.x = 690
	col.add_child(clips)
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


## Loads one of the models of lerik_meshy_models.gd, scaled to the size of Lerik on the board.
func show_model(key: String) -> void:
	if model:
		model.queue_free()
		model = null
	player = null
	current = key
	model = Models.instantiate(key)
	if model == null:
		info.text = "%s: fișierul lipsește (%s)" % [Models.label(key),Models.path(key)]
		_fill_clips()
		return
	holder.add_child(model)
	stats = Models.measure(model)
	var players := model.find_children("*","AnimationPlayer",true,false)
	player = players[0] if players.size() > 0 else null
	set_view(view)
	_fill_clips()
	_update_info()


func _fill_clips() -> void:
	for child in clips.get_children():
		child.queue_free()
	if player == null:
		var none := Label.new()
		none.text = "Animații: niciuna în fișier (modelul nu are schelet)." if int(stats.get("bones",0)) == 0 else "Animații: niciuna în fișier."
		none.add_theme_color_override("font_color",Color("#7a2a2a"))
		clips.add_child(none)
		return
	for clip: String in player.get_animation_list():
		if clip == "RESET":
			continue
		_button(clips,clip,play_clip.bind(clip))
	_button(clips,"Oprește",func() -> void:
		player.stop()
		_update_info())


func play_clip(clip: String) -> void:
	if player == null or not player.has_animation(clip):
		return
	var anim := player.get_animation(clip)
	anim.loop_mode = Animation.LOOP_LINEAR if clip in Models.LOOPING else Animation.LOOP_NONE
	player.stop()
	player.play(clip)
	_update_info()


## 0 full material, 1 albedo only (unshaded), 2 grey (no textures), 3 normals as colours.
func set_view(index: int) -> void:
	view = index
	if model == null:
		return
	for mesh: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		for s in range(mesh.mesh.get_surface_count()):
			mesh.set_surface_override_material(s,Models.view_material(mesh.mesh.surface_get_material(s),index))
	_update_info()


func _update_info() -> void:
	var anim := "—"
	if player and player.is_playing():
		anim = player.current_animation
	info.text = "%s\n%d triunghiuri · %d vârfuri · %d materiale · %d texturi · schelet: %s · animații: %d · redare: %s\nVedere: %s" % [
		Models.label(current),int(stats.get("triangles",0)),int(stats.get("vertices",0)),int(stats.get("materials",0)),
		int(stats.get("textures",0)),("%d oase" % int(stats.bones)) if int(stats.get("bones",0)) > 0 else "nu",
		int(stats.get("animations",0)),anim,VIEWS[view]]


func _process(delta: float) -> void:
	if spin:
		yaw += delta*0.8
	turntable.rotation.y = yaw


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode >= KEY_1 and event.keycode <= KEY_4:
		set_view(event.keycode - KEY_1)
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
		yaw += event.relative.x*0.01
	elif event is InputEventScreenDrag:
		spin = false
		yaw += event.relative.x*0.01
	elif event is InputEventMagnifyGesture:
		zoom = clampf(zoom/event.factor,0.35,1.6)
		_place_camera()
