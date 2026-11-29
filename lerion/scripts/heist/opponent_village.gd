extends Node3D
## Etapa 4.7.3 · the enemy village for Pufi's heist: a light, reusable scene built from the game's own
## models (meadow, groves, castle, the six buildings, the village borders), dressed from the saved
## fictional village (its building levels and damage, its banner colour, a few decorations placed from
## its id) and its own camera. It is not a board: no tiles, no path. It lives far from our village
## (OFFSET) only while the heist needs it and is freed afterwards. Presentation only.
const OFFSET := Vector3(0.0,0.0,-2400.0)
const MEADOW := preload("res://assets/kingdom/meadow.glb")
const GROVES := preload("res://assets/kingdom/groves.glb")
const CASTLE := preload("res://assets/kingdom/castle.glb")
const BORDERS := preload("res://assets/board/court_garden.glb")
const Village := preload("res://scripts/village.gd")
## Same building plots and castle transform as our village (the borders fit them).
const PLOTS := [Vector3(-6.05,0,-6.45), Vector3(6.05,0,-6.45), Vector3(-6.3,0,0.2), Vector3(6.3,0,0.2), Vector3(-5.28,0,9.37), Vector3(5.28,0,9.37)]
const CASTLE_AT := Vector3(0,0,-10.05)
const CASTLE_SCALE := Vector3(1.23,1.17,1.23)
const TINTS := [Color(1.0,1.0,1.0), Color(1.0,0.93,0.86), Color(0.9,0.97,1.0), Color(0.96,0.9,1.0), Color(0.92,1.0,0.9), Color(1.0,0.9,0.92)]
const BANNERS := [Color("#ffd35a"), Color("#ff9f6a"), Color("#7fd6ff"), Color("#c49cff"), Color("#8fe39a"), Color("#ff8fae")]

var castle: Node3D
var buildings: Node3D
var camera := Camera3D.new()
var castle_box := AABB()
var target := {}


## Builds the village for `village` (a fictional village dictionary from the save).
func build(village: Dictionary) -> void:
	target = village
	name = "SatAdversar"
	position = OFFSET
	add_child(MEADOW.instantiate())
	var trees: Node3D = GROVES.instantiate()
	add_child(trees)
	add_child(BORDERS.instantiate())
	castle = CASTLE.instantiate()
	castle.position = CASTLE_AT
	castle.scale = CASTLE_SCALE
	add_child(castle)
	var tint := int(village.get("tint",0)) % TINTS.size()
	var enamel := StandardMaterial3D.new()
	enamel.vertex_color_use_as_albedo = true
	enamel.albedo_color = TINTS[tint]
	enamel.roughness = 0.72
	enamel.metallic_specular = 0.27
	enamel.rim_enabled = true
	enamel.rim = 0.22
	enamel.rim_tint = 0.55
	for part: MeshInstance3D in castle.find_children("*","MeshInstance3D",true,false):
		part.material_override = enamel
	var banner := StandardMaterial3D.new()
	banner.albedo_color = BANNERS[tint]
	banner.roughness = 0.8
	for flag: MeshInstance3D in castle.find_children("Steag*","MeshInstance3D",true,false):
		flag.material_override = banner
	# The six buildings at their saved levels and damage (same models as ours).
	var plots := Node3D.new()
	add_child(plots)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(village.get("id","")))
	for p: Vector3 in PLOTS:
		var marker := Node3D.new()
		marker.position = p + Vector3(rng.randf_range(-0.35,0.35),0.0,rng.randf_range(-0.35,0.35))
		plots.add_child(marker)
	buildings = Village.new()
	add_child(buildings)
	buildings.populate(plots,village.get("levels",[1,1,1,1,1,1]))
	for slot in range(6):
		buildings.set_damage(slot,int((village.get("damage",[0,0,0,0,0,0]) as Array)[slot]))
	for model: Node3D in buildings.models:
		for part: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
			if not part.has_meta("decor"):
				part.material_override = enamel
	_decorate(rng)
	castle_box = _bounds(castle)
	camera.fov = 52.0
	camera.far = 260.0
	add_child(camera)


## A few rocks and bushes placed from the village id (variety without new models).
func _decorate(rng: RandomNumberGenerator) -> void:
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color("#a9a39a")
	stone.roughness = 0.95
	var leaf := StandardMaterial3D.new()
	leaf.albedo_color = Color("#5fae4a")
	leaf.roughness = 0.9
	for i in range(10):
		var rock := MeshInstance3D.new()
		var mesh := SphereMesh.new()
		var bush := i % 3 == 0
		mesh.radius = rng.randf_range(0.25,0.55)
		mesh.height = mesh.radius*(1.6 if bush else 1.1)
		mesh.radial_segments = 7
		mesh.rings = 3
		mesh.material = leaf if bush else stone
		rock.mesh = mesh
		var a := rng.randf_range(0.0,TAU)
		var r := rng.randf_range(10.5,14.0)
		rock.position = Vector3(sin(a)*r,mesh.radius*0.35,cos(a)*r*0.9 - 1.0)
		rock.rotation.y = rng.randf_range(0.0,TAU)
		rock.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(rock)


static func _bounds(node: Node) -> AABB:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in node.find_children("*","MeshInstance3D",true,false):
		var b := mesh.global_transform*mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


## Gate of the castle (world): the middle of its front face, at door height, just in front of it.
func gate() -> Vector3:
	return Vector3(castle_box.get_center().x,castle_box.position.y + 1.25,castle_box.end.z - 0.55)


## Inside the gate (where Pufi disappears).
func gate_inside() -> Vector3:
	return gate() + Vector3(0.0,0.0,-1.6)


## A wide view of the village and its castle (start of the approach) and a closer one on the gate.
func frame_wide() -> Transform3D:
	var look := castle_box.get_center() + Vector3(0,-1.0,3.0)
	var eye := look + Vector3(0.0,9.0,22.0)
	return Transform3D(Basis.looking_at(look - eye,Vector3.UP),eye)


func frame_gate() -> Transform3D:
	var look := gate() + Vector3(0,1.4,0)
	var eye := look + Vector3(2.5,3.6,11.0)
	return Transform3D(Basis.looking_at(look - eye,Vector3.UP),eye)
