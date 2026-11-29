extends RefCounted
## The Lerik models the Meshy test scene and the board's test mode can show, with the transform that
## brings each one to the size of Lerik on the board (1.64 m model × 1.2 board scale, feet at y = 0).
## Presentation only.
const DIR := "res://assets/characters/lerik_meshy/"
## key -> [label, path, scale, lift]. The received Meshy file is not normalised (feet at y −0.951,
## ear tips at 0.942 in its own units), so it gets scale 1.64/1.893 and is lifted onto the ground.
const MODELS := {
	"meshy_rigged": ["Meshy optimizat + schelet", DIR + "lerik_meshy_rigged.glb", 1.2, 0.0],
	"meshy_original": ["Meshy — fișierul primit (neoptimizat)", DIR + "lerik_meshy_original.glb", 1.2*0.8663, 1.2*0.8663*0.951],
	"rig_test": ["Test schelet: geometria lui Lerik actual", DIR + "test_rig_lerik_procedural.glb", 1.2, 0.0],
	"lerik_current": ["Lerik actual (procedural)", "res://assets/board/lerik.glb", 1.2, 0.0],
}
const ORDER := ["meshy_rigged", "meshy_original", "rig_test", "lerik_current"]
## Clips that loop (the others play once).
const LOOPING := ["Idle", "Walk", "Run"]


static func keys() -> Array:
	return ORDER.duplicate()


static func label(key: String) -> String:
	return str(MODELS[key][0])


static func path(key: String) -> String:
	return str(MODELS[key][1])


static func available(key: String) -> bool:
	return MODELS.has(key) and ResourceLoader.exists(path(key))


## The rigged Meshy model when it exists, otherwise the file as received.
static func default_key() -> String:
	return "meshy_rigged" if available("meshy_rigged") else "meshy_original"


## A new instance, already scaled and placed on the ground (null if the file is missing).
static func instantiate(key: String) -> Node3D:
	if not available(key):
		return null
	var scene: PackedScene = load(path(key))
	var root := Node3D.new()
	root.name = "LerikMeshy"
	var inner: Node3D = scene.instantiate()
	inner.scale = Vector3.ONE*float(MODELS[key][2])
	inner.position.y = float(MODELS[key][3])
	root.add_child(inner)
	# Models painted with vertex colours (the rig test built from the procedural Lerik) carry COLOR_0
	# but the imported material ignores it: let the colours show (in memory only).
	for mesh: MeshInstance3D in inner.find_children("*","MeshInstance3D",true,false):
		for s in range(mesh.mesh.get_surface_count()):
			var mat := mesh.mesh.surface_get_material(s)
			if mat is BaseMaterial3D and mat.albedo_texture == null and mesh.mesh.surface_get_format(s) & Mesh.ARRAY_FORMAT_COLOR:
				mat.vertex_color_use_as_albedo = true
	return root


## Triangles, vertices, distinct materials and textures, bones and animations of an instance.
static func measure(node: Node) -> Dictionary:
	var tris := 0
	var verts := 0
	var materials := {}
	var textures := {}
	for mesh: MeshInstance3D in node.find_children("*","MeshInstance3D",true,false):
		for s in range(mesh.mesh.get_surface_count()):
			var arrays := mesh.mesh.surface_get_arrays(s)
			var vertex := arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array
			verts += vertex.size()
			tris += (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size()/3 if arrays[Mesh.ARRAY_INDEX] != null else vertex.size()/3
			var mat := mesh.mesh.surface_get_material(s)
			if mat:
				materials[mat] = true
			if mat is BaseMaterial3D:
				for tex in [mat.albedo_texture, mat.normal_texture, mat.roughness_texture, mat.metallic_texture]:
					if tex:
						textures[tex] = true
	var bones := 0
	for skeleton: Skeleton3D in node.find_children("*","Skeleton3D",true,false):
		bones += skeleton.get_bone_count()
	var animations := 0
	for player: AnimationPlayer in node.find_children("*","AnimationPlayer",true,false):
		for clip: String in player.get_animation_list():
			animations += int(clip != "RESET")
	return {"triangles": tris, "vertices": verts, "materials": materials.size(), "textures": textures.size(),
		"bones": bones, "animations": animations}


## Material for the inspection views: 0 original (null = no override), 1 colour only, 2 grey, 3 normals.
static func view_material(source: Material, view: int) -> Material:
	match view:
		1:
			var flat := StandardMaterial3D.new()
			flat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			if source is BaseMaterial3D:
				flat.albedo_texture = source.albedo_texture
				flat.albedo_color = source.albedo_color
				flat.vertex_color_use_as_albedo = source.vertex_color_use_as_albedo
			flat.cull_mode = BaseMaterial3D.CULL_DISABLED
			return flat
		2:
			var grey := StandardMaterial3D.new()
			grey.albedo_color = Color("#b9b4ad")
			grey.roughness = 0.8
			grey.cull_mode = BaseMaterial3D.CULL_DISABLED
			return grey
		3:
			var shader := Shader.new()
			shader.code = "shader_type spatial;\nrender_mode unshaded, cull_disabled;\nvarying vec3 n;\nvoid vertex() { n = NORMAL; }\nvoid fragment() { ALBEDO = normalize(n)*0.5 + 0.5; }\n"
			var normals := ShaderMaterial.new()
			normals.shader = shader
			return normals
	return null
