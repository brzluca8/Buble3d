extends Node3D
## Etapa 4.7.1A · Lerik showcase. Inspect the rebuilt model from six fixed views (same camera
## distance, field of view and light for fair comparisons), rotate it freely, zoom, and play every
## animation of the game controller on the real rig. Presentation only; nothing is saved.
## Open scenes/lerik_showcase.tscn and press F6 (Run Current Scene).
##   Views: Față · 3/4 față · Stânga · Spate · Dreapta · 3/4 spate (keys 1–6)
##   Rotire: drag horizontally, or "Rotire automată"; Zoom: wheel / pinch / slider
const MODEL := preload("res://assets/board/lerik.glb")
const POSE := preload("res://scripts/board/lerik_pose.gd")
const Animator := preload("res://scripts/board/lerik_animator.gd")
## Yaw of the character for each named view (the camera stays fixed, the turntable turns).
const VIEWS := {"Față": 0.0, "3/4 față": -0.65, "Stânga": -PI*0.5, "Spate": PI, "Dreapta": PI*0.5, "3/4 spate": PI - 0.65}
const VIEW_ORDER := ["Față", "3/4 față", "Stânga", "Spate", "Dreapta", "3/4 spate"]
const ACTIONS := ["Idle", "Run", "Watch Dice", "Land", "Big Reward", "Surprise", "Confused", "Goggles", "Adjust Scarf"]

var turntable := Node3D.new()
var pawn := Node3D.new()
var body: Node3D
var shade: MeshInstance3D
var animator: Animator
var camera := Camera3D.new()
var yaw := 0.0
var target_yaw := 0.0
var spin := false
var zoom := 1.0
var running := false
var run_step := 0.0
var dragging := false
var status: Label
var ui := CanvasLayer.new()


func _ready() -> void:
	var env := WorldEnvironment.new()
	var sky := Environment.new()
	sky.background_mode = Environment.BG_COLOR
	sky.background_color = Color("#f6ead8")
	sky.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	sky.ambient_light_color = Color("#fff4e6")
	sky.ambient_light_energy = 0.85
	sky.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = sky
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-48.0),deg_to_rad(28.0),0.0)
	sun.light_energy = 1.0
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
	body = MODEL.instantiate()
	body.set_script(POSE)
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
	camera.fov = 30.0
	add_child(camera)
	_place_camera()
	_build_ui()
	set_lantern(false)


func _place_camera() -> void:
	var distance := 5.2*zoom
	camera.position = Vector3(0,1.15 + 0.15*zoom,distance)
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
	col.add_child(status)
	var views := HFlowContainer.new()
	views.custom_minimum_size.x = 690
	col.add_child(views)
	for name: String in VIEW_ORDER:
		_button(views,name,show_view.bind(name))
	_button(views,"Rotire automată",func() -> void: spin = not spin)
	_button(views,"Felinar",func() -> void: set_lantern(not animator.lantern))
	var actions := HFlowContainer.new()
	actions.custom_minimum_size.x = 690
	col.add_child(actions)
	for name: String in ACTIONS:
		_button(actions,name,play_action.bind(name))
	var slider := HSlider.new()
	slider.min_value = 0.45
	slider.max_value = 1.6
	slider.step = 0.01
	slider.value = zoom
	slider.custom_minimum_size = Vector2(300,32)
	slider.value_changed.connect(func(value: float) -> void:
		zoom = value
		_place_camera())
	col.add_child(slider)


func _button(parent: Control, text: String, action: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0,44)
	b.add_theme_font_size_override("font_size",18)
	b.pressed.connect(action)
	parent.add_child(b)


func show_view(name: String) -> void:
	spin = false
	target_yaw = float(VIEWS.get(name,0.0))


## Jumps straight to a view (captures and tests).
func snap_view(name: String) -> void:
	show_view(name)
	yaw = target_yaw
	turntable.rotation.y = yaw


func set_lantern(on: bool) -> void:
	animator.lantern = on
	body.part("Felinar").visible = on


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
		"Watch Dice":
			animator.watch_dice(pawn.global_position + pawn.global_basis.z*2.0 + Vector3(0.9,0.0,0.0))
		"Land":
			animator.play("land")
		"Big Reward":
			animator.play("land_big")
		"Surprise":
			animator.play("surprise")
		"Confused":
			animator.play("confused")
		"Goggles":
			animator.play("goggles")
		"Adjust Scarf":
			animator.play("adjust_scarf")
	status.text = "Lerik · %s" % name


func _process(delta: float) -> void:
	if spin:
		target_yaw += delta*0.8
	yaw = lerp_angle(yaw,target_yaw,1.0 - exp(-delta*8.0)) if not spin else target_yaw
	turntable.rotation.y = yaw
	if running:
		# Runs on the spot: the stride follows a virtual distance of 0.9 tile per second.
		run_step += delta*0.9
		animator.drive_run(run_step,0.0)
	if status.text.is_empty():
		status.text = "Lerik · showcase (1–6 unghiuri, tragere = rotire)"


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode >= KEY_1 and event.keycode <= KEY_6:
		show_view(VIEW_ORDER[event.keycode - KEY_1])
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = maxf(0.45,zoom - 0.05)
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
		zoom = clampf(zoom/event.factor,0.45,1.6)
		_place_camera()
