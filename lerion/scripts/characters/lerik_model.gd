extends RefCounted
## Which Lerik stands on the board (Etapa 4.7.1). Project setting "lerion/lerik_model":
##   "meshy"       the model made in Meshy (scenes/characters/lerik_meshy.tscn), default
##   "procedural"  the previous model (assets/board/lerik.glb + lerik_pose.gd), kept as backup
## Both answer the same LerikAnimator; switching changes only the presentation, never the save.
const MESHY := preload("res://scenes/characters/lerik_meshy.tscn")
const PROCEDURAL := preload("res://assets/board/lerik.glb")
const POSE := preload("res://scripts/board/lerik_pose.gd")
const SETTING := "lerion/lerik_model"


static func kind() -> String:
	return str(ProjectSettings.get_setting(SETTING,"meshy"))


static func is_meshy(body: Node) -> bool:
	return body != null and body.has_method("drive_state")


## Puts the wanted model in place of `body` (same name "Corp", same rest transform) and returns
## it; returns `body` itself when it already is that model.
static func install(pawn: Node3D, body: Node3D, wanted := "") -> Node3D:
	if wanted == "":
		wanted = kind()
	if (wanted == "meshy") == is_meshy(body):
		return body
	var next: Node3D
	if wanted == "meshy":
		next = MESHY.instantiate()
	else:
		next = PROCEDURAL.instantiate()
		next.set_script(POSE)
	var rest_scale: Vector3 = body.get("rest_scale") if body.get("rest_scale") != null else body.scale
	var rest_position: Vector3 = body.get("rest_position") if body.get("rest_position") != null else body.position
	next.scale = rest_scale
	next.position = rest_position
	var index := body.get_index()
	body.name = "CorpInlocuit"
	pawn.remove_child(body)
	body.queue_free()
	next.name = "Corp"
	pawn.add_child(next)
	pawn.move_child(next,index)
	return next
