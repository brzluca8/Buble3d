extends Node3D
## Etapa 4.7.4 · Pongo (Meshy) inspection scene: every action on its own, the two attack sequences, a
## side / front / free view and the speed. Open scenes/pongo_showcase.tscn and press F6.
const PongoScene := preload("res://scenes/characters/pongo_meshy.tscn")
const ACTIONS := [["Idle","idle"],["Walk","walk"],["Run","run"],["Frânare","brake"],["Echipează ciocanul","equip"],["Pregătit","ready"],
	["Anticipare","anticipate"],["Lovitură","smash"],["Revenire","recover"],["Victorie","victory"],["Recul (scut)","recoil"],["Amețit","dizzy"],
	["Se ridică","get_up"],["Se întinde","stretch"],["Se scarpină","scratch"],["Speriat","startle"],["Inspectează","inspect"]]

var pongo: Node3D
var camera := Camera3D.new()
var view := "side"
var speed := 1.0
var label := Label.new()
var chain: Array = []


func _ready() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42,35,0)
	add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#8ec9f0")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.75,0.75,0.75)
	add_child(env)
	var floor := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(30,30)
	var grass := StandardMaterial3D.new()
	grass.albedo_color = Color("#6fbf5a")
	plane.material = grass
	floor.mesh = plane
	add_child(floor)
	pongo = PongoScene.instantiate()
	add_child(pongo)
	pongo.action_finished.connect(_on_finished)
	camera.fov = 38
	add_child(camera)
	var ui := CanvasLayer.new()
	add_child(ui)
	var box := VBoxContainer.new()
	box.position = Vector2(8,8)
	ui.add_child(box)
	label.add_theme_font_size_override("font_size",20)
	box.add_child(label)
	var grid := GridContainer.new()
	grid.columns = 4
	box.add_child(grid)
	for item: Array in ACTIONS:
		_button(grid,str(item[0]),func() -> void: _play(str(item[1])))
	_button(grid,"Atac REUȘIT",_attack_hit)
	_button(grid,"Atac BLOCAT",_attack_blocked)
	_button(grid,"Cameră: %s" % view,func() -> void:
		view = {"side":"front","front":"side"}[view])
	_button(grid,"Viteză x1 / x0.5",func() -> void:
		speed = 0.5 if speed > 0.9 else 1.0
		pongo.speed = speed)


func _button(parent: Node, text: String, call: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.pressed.connect(call)
	parent.add_child(b)


func _play(name: String) -> void:
	chain.clear()
	pongo.put_hammer_away()
	if name in ["walk","run"]:
		pongo.set_locomotion(0.9 if name == "walk" else 2.4)
	if name in ["anticipate","smash","ready","recover"]:
		pongo.show_hammer(true)
	pongo.play(name,0.25,{})


func _attack_hit() -> void:
	chain = ["anticipate","smash","recover","victory"]
	pongo.put_hammer_away()
	pongo.play("equip",0.25)


func _attack_blocked() -> void:
	chain = ["anticipate","recoil"]
	pongo.put_hammer_away()
	pongo.play("equip",0.25)
	pongo.event.connect(_block_on_impact,CONNECT_ONE_SHOT)


func _block_on_impact(name: String, _at: Vector3) -> void:
	if name != "impact":
		pongo.event.connect(_block_on_impact,CONNECT_ONE_SHOT)
		return
	pongo.play("recoil",0.0)
	chain.clear()


func _on_finished(_name: String) -> void:
	if chain.is_empty():
		return
	var next: String = chain.pop_front()
	pongo.play(next,0.2,{"duration": 1.1,"hold": 0.35} if next == "anticipate" else {})


func _process(delta: float) -> void:
	pongo.advance(delta)
	var at := Vector3(0.0,0.9,0.0)
	if view == "front":
		camera.global_position = at + Vector3(0.6,0.7,6.4)
	else:
		camera.global_position = at + Vector3(5.2,0.5,0.0)
	camera.look_at(at)
	label.text = "Pongo · %s · cameră %s · viteză x%.1f" % [pongo.action,view,speed]
