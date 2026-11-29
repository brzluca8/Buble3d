extends Node3D
## Etapa 4.7.2B · Pufi flight showcase: the real castle (same model, position and scale as on the
## board), Pufi (Meshy) on the same controller and loop as in the game. Check the two postures
## (ground / flight), take-off and landing, the wing beat, gliding, hovering and the banked turns,
## from the game camera, an orbit camera or close cameras that follow Pufi (profile, front,
## three-quarter, back); stop and restart; tune the wing parameters live; show the 3D loop and
## the skeleton for debugging (these debug drawings exist only in this scene).
## Open scenes/pufi_flight_showcase.tscn and press F6.
const PufiScene := preload("res://scenes/characters/pufi.tscn")
const PufiFlight := preload("res://scripts/characters/pufi_flight_controller.gd")
const CASTLE := preload("res://assets/kingdom/castle.glb")
const MEADOW := preload("res://assets/kingdom/meadow.glb")
const CAMERAS := ["Cameră joc", "Orbită", "Urmărește", "Profil", "Față", "3/4", "Spate"]
## Follow cameras: angle round Pufi from his heading (0 = behind) and distance.
const FOLLOW := {2: [0.6, 5.2], 3: [PI*0.5, 4.2], 4: [PI, 4.0], 5: [PI*0.75, 4.4], 6: [0.0, 4.4]}
## Same scale as the board (board_game.gd PUFI_SCALE).
const PUFI_SCALE := 1.1

var castle: Node3D
var pufi: Node3D
var flight: PufiFlight
var route := Path3D.new()
var camera := Camera3D.new()
var camera_mode := 0
var orbit_yaw := 0.4
var orbit_pitch := 0.45
var orbit_distance := 22.0
var dragging := false
var path_lines := MeshInstance3D.new()
var bone_lines := MeshInstance3D.new()
var bones_mesh := ImmediateMesh.new()
var status: Label
var ui := CanvasLayer.new()
var follow := Vector3.ZERO


func _ready() -> void:
	var env := WorldEnvironment.new()
	var sky := Environment.new()
	sky.background_mode = Environment.BG_COLOR
	sky.background_color = Color("#bfe3f5")
	sky.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	sky.ambient_light_color = Color("#fff4e6")
	sky.ambient_light_energy = 0.41
	sky.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = sky
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-48.0),deg_to_rad(28.0),0.0)
	sun.light_energy = 0.8
	add_child(sun)
	add_child(MEADOW.instantiate())
	castle = CASTLE.instantiate()
	castle.position = Vector3(0,0,-10.05)
	castle.scale = Vector3(1.23,1.17,1.23)
	add_child(castle)
	route.name = "PufiFlightPath"
	route.curve = PufiFlight.path_around(bounds(castle))
	add_child(route)
	pufi = PufiScene.instantiate()
	pufi.scale = Vector3.ONE*PUFI_SCALE
	add_child(pufi)
	flight = PufiFlight.new()
	add_child(flight)
	flight.setup(pufi,route)
	flight.start()
	_draw_path()
	add_child(path_lines)
	bone_lines.mesh = bones_mesh
	bone_lines.visible = false
	var line_mat := StandardMaterial3D.new()
	line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_mat.no_depth_test = true
	line_mat.albedo_color = Color("#00e0ff")
	bone_lines.material_override = line_mat
	add_child(bone_lines)
	camera.fov = 58.0
	add_child(camera)
	_build_ui()
	set_camera(0)


static func bounds(node: Node) -> AABB:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in node.find_children("*","MeshInstance3D",true,false):
		var b := mesh.global_transform*mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func _draw_path() -> void:
	var lines := ImmediateMesh.new()
	lines.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	var length := route.curve.get_baked_length()
	var steps := 200
	for i in range(steps + 1):
		lines.surface_add_vertex(route.curve.sample_baked(length*i/steps,true))
	lines.surface_end()
	path_lines.mesh = lines
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color("#ff4fa3")
	path_lines.material_override = mat
	path_lines.visible = false


func _build_ui() -> void:
	add_child(ui)
	var col := VBoxContainer.new()
	col.position = Vector2(12,12)
	col.add_theme_constant_override("separation",6)
	ui.add_child(col)
	status = Label.new()
	status.add_theme_font_size_override("font_size",17)
	status.add_theme_color_override("font_color",Color("#2b2140"))
	col.add_child(status)
	var row1 := HFlowContainer.new()
	row1.custom_minimum_size.x = 690
	col.add_child(row1)
	for i in range(CAMERAS.size()):
		_button(row1,CAMERAS[i],set_camera.bind(i))
	_button(row1,"Pornește / oprește zborul",func() -> void:
		if flight.is_running():
			flight.stop()
		else:
			flight.start())
	var row2 := HFlowContainer.new()
	row2.custom_minimum_size.x = 690
	col.add_child(row2)
	_button(row2,"Postură sol",func() -> void: flight.enter_ground_mode())
	_button(row2,"Postură zbor",func() -> void: flight.enter_flight_mode())
	_button(row2,"Decolare",func() -> void: flight.play_takeoff())
	_button(row2,"Aterizare",land)
	_button(row2,"Planare",func() -> void: flight._enter(PufiFlight.State.GLIDING))
	_button(row2,"Hover",func() -> void: flight._enter(PufiFlight.State.HOVERING))
	_button(row2,"Traseu 3D",func() -> void: path_lines.visible = not path_lines.visible)
	_button(row2,"Schelet",func() -> void: bone_lines.visible = not bone_lines.visible)
	for spec: Array in [["flap_frequency",1.0,3.5], ["hover_flap_frequency",1.5,4.5], ["flap_amplitude",0.2,0.8], ["outer_wing_delay",0.0,0.2],
			["wing_fold_amount",0.0,1.0], ["glide_wing_spread",0.0,0.5], ["hover_amplitude",0.0,0.15]]:
		var line := HBoxContainer.new()
		col.add_child(line)
		var label := Label.new()
		label.text = str(spec[0])
		label.custom_minimum_size.x = 170
		label.add_theme_color_override("font_color",Color("#2b2140"))
		line.add_child(label)
		var slider := HSlider.new()
		slider.min_value = spec[1]
		slider.max_value = spec[2]
		slider.step = 0.01
		slider.value = float(pufi.get(spec[0]))
		slider.custom_minimum_size = Vector2(260,30)
		slider.value_changed.connect(func(value: float) -> void: pufi.set(spec[0],value))
		line.add_child(slider)


func _button(parent: Control, text: String, action: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0,42)
	b.add_theme_font_size_override("font_size",16)
	b.pressed.connect(action)
	parent.add_child(b)


## Lands on the meadow outside the loop, ahead of Pufi.
func land() -> void:
	var ahead: Vector3 = flight._point(flight.distance + 6.0)
	var centre := bounds(castle).get_center()
	var out := Vector3(ahead.x - centre.x,0.0,ahead.z - centre.z).normalized()
	flight.play_landing(Vector3(ahead.x,0.0,ahead.z) + out*1.5)


## 0 the board's camera (position, angle and field of view of kingdom_camera at rest), 1 orbit
## round the castle (drag, wheel), 2–6 cameras that follow Pufi (behind-side, profile, front,
## three-quarter, back).
func set_camera(mode: int) -> void:
	camera_mode = mode
	if mode == 0:
		camera.fov = 58.0
		camera.position = Vector3(0.0,16.32,27.22)
		camera.rotation_degrees = Vector3(-32.0,0.0,0.0)
	else:
		camera.fov = 40.0
	follow = pufi.bank_pivot.global_position


func _process(delta: float) -> void:
	if camera_mode == 1:
		var centre := Vector3(0,4.0,-10.0)
		camera.position = centre + Vector3(sin(orbit_yaw)*cos(orbit_pitch),sin(orbit_pitch),cos(orbit_yaw)*cos(orbit_pitch))*orbit_distance
		camera.look_at(centre)
	elif FOLLOW.has(camera_mode):
		var centre: Vector3 = pufi.bank_pivot.global_position
		follow = follow.lerp(centre,1.0 - exp(-delta*4.0)) if delta > 0.0 else centre
		var spec: Array = FOLLOW[camera_mode]
		var angle: float = flight.heading + PI + float(spec[0])
		camera.position = follow + Vector3(sin(angle),0.0,cos(angle))*float(spec[1]) + Vector3(0,0.9,0)
		camera.look_at(follow)
	if bone_lines.visible:
		_draw_bones()
	status.text = "Pufi · %s · postură %.0f%% · viteză %.2f m/s · înclinare %.0f° · %s · 15.422 triunghiuri, 47 oase" % [
		flight.state_name(),pufi.posture_amount()*100.0,flight.speed,rad_to_deg(flight.bank),"activ" if flight.is_running() else "oprit"]


func _draw_bones() -> void:
	var skeleton: Skeleton3D = pufi.skeleton
	bones_mesh.clear_surfaces()
	bones_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in range(skeleton.get_bone_count()):
		var parent := skeleton.get_bone_parent(i)
		if parent < 0:
			continue
		bones_mesh.surface_add_vertex(skeleton.global_transform*skeleton.get_bone_global_pose(parent).origin)
		bones_mesh.surface_add_vertex(skeleton.global_transform*skeleton.get_bone_global_pose(i).origin)
	bones_mesh.surface_end()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			orbit_distance = maxf(8.0,orbit_distance - 1.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			orbit_distance = minf(40.0,orbit_distance + 1.0)
	elif (event is InputEventMouseMotion and dragging) or event is InputEventScreenDrag:
		orbit_yaw -= event.relative.x*0.01
		orbit_pitch = clampf(orbit_pitch + event.relative.y*0.005,0.05,1.3)
		if camera_mode != 1:
			set_camera(1)
	elif event is InputEventMagnifyGesture:
		orbit_distance = clampf(orbit_distance/event.factor,8.0,40.0)
