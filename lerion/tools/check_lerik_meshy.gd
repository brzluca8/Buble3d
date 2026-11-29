extends SceneTree
## Etapa 4.7.1 · Lerik Meshy: the imported model, its skeleton and clip, the rig adapter, the game on
## the board (run on the 36-tile loop, orientation, camera, landing, rewards, save), the reversible
## switch to the previous model, the showcase, Pongo / Pufi untouched.
## XDG_DATA_HOME=$(mktemp -d) godot --headless --fixed-fps 60 --script tools/check_lerik_meshy.gd
const SOURCE := "res://assets/characters/lerik_meshy/source/Meshy_AI_Vulpoiul_Aventurier_20261129_animated_mixamo_Running.glb"
const SOURCE_SHA := "a0fd4bb2c37a8265b0e6ac492e43ea1a89c6d412408e124e1f74c5f45c42701d"
const SCENE := "res://scenes/characters/lerik_meshy.tscn"
const SHOWCASE := "res://scenes/lerik_meshy_showcase.tscn"
const BOARD := preload("res://scenes/board.tscn")
const LerikModel := preload("res://scripts/characters/lerik_model.gd")
const Showcase := preload("res://scripts/characters/lerik_meshy_showcase.gd")
const Animator := preload("res://scripts/board/lerik_animator.gd")
const Profile := preload("res://scripts/developer/dev_profile.gd")
const Save := preload("res://scripts/board/board_save.gd")
## The previous models stay byte-identical.
const SHAS := {"res://assets/board/lerik.glb": "075b41d6e7c73615c0f82b4c0497d608841e2d73dd7fddb141ef30f0dd7c1ba5",
	"res://assets/board/pongo.glb": "445c7181e2aa3d07fadc58c26e535dbd3a4cf06ea2b3c06296b88d98c2404759",
	"res://assets/board/pufi.glb": "114da65fc3dba544100b8ab3daed3840169625cad7fe3be3bfb8d7db57f6de3e"}

var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)


## World-space bounds of the skinned mesh in its current pose.
func bounds(node: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mesh: MeshInstance3D in node.find_children("*","MeshInstance3D",true,false):
		var b := mesh.global_transform*mesh.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


func source() -> void:
	check(FileAccess.get_sha256(SOURCE) == SOURCE_SHA,"Fișierul Meshy original este neschimbat")
	for path: String in SHAS:
		check(FileAccess.get_sha256(path) == SHAS[path],"Model neschimbat: " + path)
	var model: Node3D = load(SOURCE).instantiate()
	root.add_child(model)
	var stats: Dictionary = Showcase.measure(model)
	print("Lerik Meshy: %d triunghiuri, %d vârfuri, %d suprafețe, %d material, %d texturi de %d px, %d oase, clipuri %s" % [
		stats.triangles,stats.vertices,stats.surfaces,stats.materials,stats.textures,stats.texture_size,stats.bones,str(stats.clips)])
	check(int(stats.triangles) >= 9000 and int(stats.triangles) <= 12000,"~10.000 triunghiuri (%d)" % stats.triangles)
	check(int(stats.surfaces) == 1 and int(stats.materials) == 1,"Un singur material, un draw call")
	check(int(stats.textures) == 3 and int(stats.texture_size) == 2048,"Texturile originale: culoare, normală, rugozitate (2048 px)")
	var mat: BaseMaterial3D = (model.find_children("*","MeshInstance3D",true,false)[0] as MeshInstance3D).mesh.surface_get_material(0)
	check(mat.albedo_texture != null and mat.normal_enabled and mat.normal_texture != null and mat.roughness_texture != null,"Materialul folosește texturile Meshy")
	check(mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED,"Fără transparență")
	check(int(stats.bones) == 71,"Schelet Mixamo cu 71 de oase")
	var skeleton: Skeleton3D = model.find_children("*","Skeleton3D",true,false)[0]
	for bone in ["mixamorig_Hips","mixamorig_Head","mixamorig_LeftArm","mixamorig_RightArm","mixamorig_LeftUpLeg","mixamorig_RightUpLeg",
			"Bone_061","Bone_065","Bone_008"]:
		check(skeleton.find_bone(bone) >= 0,"Osul există: " + bone)
	var player: AnimationPlayer = model.find_children("*","AnimationPlayer",true,false)[0]
	check(player.has_animation("Running"),"Clipul real «Running» există în GLB")
	var run := player.get_animation("Running")
	check(run.length > 0.5 and run.length < 0.8 and run.get_track_count() > 50,"«Running»: un ciclu de %.2f s, %d piste" % [run.length,run.get_track_count()])
	for missing in ["Idle","Walk","Celebrate","Surprise"]:
		check(not player.has_animation(missing),"Raportat corect: «%s» nu există în GLB" % missing)
	model.free()


func rig() -> void:
	var body: Node3D = load(SCENE).instantiate()
	body.scale = Vector3.ONE*1.2
	root.add_child(body)
	body.apply({})
	var box := bounds(body)
	print("Pe tablă: înălțime %.2f m, tălpi la %.3f m, centru x %.3f z %.3f" % [box.size.y,box.position.y,box.get_center().x,box.get_center().z])
	check(absf(box.position.y) < 0.03,"Tălpile pe sol (%.3f)" % box.position.y)
	check(box.size.y > 1.8 and box.size.y < 2.1,"Înălțime ca a lui Lerik vechi, ~1,97 m (%.2f)" % box.size.y)
	check(absf(box.get_center().x) < 0.06,"Centrat pe căsuță")
	check(body.separated > 1000 and body.unbridged > 0 and body.unbridged < 400,"Ponderi curățate (%d vârfuri), %d triunghiuri dintre mănuși și șolduri ascunse" % [body.separated,body.unbridged])
	check(body.clip_name() == "Repaus","În repaus: poza de repaus a scheletului")
	body.drive_state(Animator.State.RUN,"",0.25,0.0)
	body.apply({})
	check(body.clip_name() == "Running","La alergare: clipul «Running»")
	body.drive_state(Animator.State.RUN,"",0.95,0.8)
	body.apply({})
	check(body.clip_name() == "Repaus","Săritura de pe ultima căsuță iese din «Running»")
	body.drive_state(Animator.State.IDLE,"",0.0,0.0)
	body.apply({})
	var head: Transform3D = body.head_transform()
	body.apply({"head_yaw": 0.5,"head_pitch": 0.2})
	check(not body.head_transform().is_equal_approx(head),"Capul urmărește privirea (osul capului)")
	var ear: int = body.bones["Bone_061"]
	var tail: int = body.bones["Bone_008"]
	body.apply({})
	var ear_rest: Quaternion = body.skeleton.get_bone_pose_rotation(ear)
	var tail_rest: Quaternion = body.skeleton.get_bone_pose_rotation(tail)
	body.apply({"ear_r": 0.4,"tail_pitch": 0.5})
	check(not body.skeleton.get_bone_pose_rotation(ear).is_equal_approx(ear_rest),"Urechile au oase și se mișcă")
	check(not body.skeleton.get_bone_pose_rotation(tail).is_equal_approx(tail_rest),"Coada are oase și se mișcă")
	body.apply({})
	check(body.skeleton.get_bone_pose_rotation(ear).is_equal_approx(ear_rest),"Urechile revin în repaus")
	# Two writes in one frame do not add the bone layer twice.
	body.apply({"raise_l": 1.0})
	var once: Quaternion = body.skeleton.get_bone_pose_rotation(body.bones["mixamorig_RightArm"])
	body.apply({"raise_l": 1.0})
	check(body.skeleton.get_bone_pose_rotation(body.bones["mixamorig_RightArm"]).is_equal_approx(once),"Stratul de oase nu se acumulează")
	body.apply({"lift": 0.2,"lean": 0.1,"squash": 0.1})
	check(body.position.y > 0.19 and body.scale.y < 1.2,"Mișcarea rădăcinii (salt, aplecare, turtire)")
	body.apply({})
	check(body.scale.is_equal_approx(Vector3.ONE*1.2) and body.position.is_zero_approx(),"Revine la repaus")
	body.free()


func game() -> void:
	check(LerikModel.kind() == "meshy","Setarea proiectului alege Lerik Meshy")
	var map = BOARD.instantiate()
	map.save_prefix = Profile.PREFIX
	root.add_child(map)
	await process_frame
	var g = map.game
	check(g.reset_profile(true),"Profil DEBUG")
	g.set_energy(50)
	map.get_node("DeveloperPanel").sync_map()
	await process_frame
	var anim = map.animator
	check(LerikModel.is_meshy(map.body) and map.body.name == "Corp" and map.get_node("Lerik/Corp") == map.body,"Pe tablă: Lerik Meshy în locul lui «Corp»")
	check(anim.rig == map.body and map.body.scale.is_equal_approx(map.rest_scale),"Animatorul jocului conduce noul model")
	check(map.pawn.find_child("Rucsac",true,false) == null,"Fără rucsac")
	var saved: Dictionary = g.state.duplicate(true)
	g.force_pair(Vector2i(3,4))
	map._roll()
	await create_timer(0.5).timeout
	check(anim.state == anim.State.WATCH and map.body.clip_name() == "Repaus","Privește zarurile (repaus + capul)")
	check(map.camera.shot != map.camera.Shot.OVERVIEW,"Camera urmărește aruncarea")
	await create_timer(1.2).timeout
	check(anim.state == anim.State.RUN,"Aleargă pe tablă")
	var running_seen := false
	var aligned := 0
	var samples := 0
	var last: Vector3 = map.pawn.global_position
	for i in range(40):
		await process_frame
		running_seen = running_seen or map.body.clip_name() == "Running"
		var now: Vector3 = map.pawn.global_position
		var move := Vector3(now.x - last.x,0,now.z - last.z)
		if move.length() > 0.01:
			samples += 1
			var facing: Vector3 = map.pawn.global_basis.z
			aligned += int(Vector3(facing.x,0,facing.z).normalized().dot(move.normalized()) > 0.8)
		last = now
	check(running_seen,"Clipul «Running» rulează în timpul deplasării")
	check(samples > 5 and aligned >= samples - 2,"Orientat în direcția deplasării la curbe (%d/%d)" % [aligned,samples])
	check(absf(map.body.global_position.y - map.pawn.global_position.y) < 0.6,"Rămâne pe pion (nicio deplasare a modelului)")
	await create_timer(3.0).timeout
	check(not g.busy and map.visual_tile == int(g.state.board_position_index) and map.visual_tile == 7,"Ajunge pe căsuța 7 (3 + 4)")
	var tile: Vector3 = map.path.at_step(7.0)
	check(Vector2(map.pawn.global_position.x - tile.x,map.pawn.global_position.z - tile.z).length() < 0.05,"Centrat pe căsuță")
	await create_timer(0.6).timeout
	check(anim.state == anim.State.IDLE and map.body.clip_name() == "Repaus","După deplasare: Running → Repaus")
	anim.land("big",7)
	check(anim.clip == "land_big","Recompensă mare: reacția de bucurie")
	anim.play("surprise")
	await create_timer(0.1).timeout
	check(map.body.position.y > map.body.rest_position.y + 0.02,"Surpriză: săritura pe modelul nou")
	anim.settle()
	await process_frame
	# The idle breath lifts the body by a few millimetres.
	check(not anim.busy() and map.body.scale.distance_to(map.rest_scale) < 0.05 and map.body.position.distance_to(map.body.rest_position) < 0.03,"Settle: repaus valid")
	g.force_pair(Vector2i(2,2))
	map._roll()
	await create_timer(0.3).timeout
	map.hud.skip.pressed.emit()
	await process_frame
	await process_frame
	check(not g.busy and map.visual_tile == 11 and anim.state == anim.State.IDLE and map.body.clip_name() == "Repaus","Grăbește: aterizare imediată, repaus valid")
	check(int(g.state.version) == Save.VERSION and g.state.levels == saved.levels,"Salvare v%d; modelul nu schimbă progresul" % Save.VERSION)
	var reloaded := Profile.new()
	check(reloaded.state == g.state and int(reloaded.state.board_position_index) == 11,"Reîncărcare: aceeași stare și poziție")
	# Reversible: the previous model comes back and the game goes on.
	map.use_lerik("procedural")
	check(not LerikModel.is_meshy(map.body) and map.body.find_child("PleoapaStanga",true,false) != null and anim.rig == map.body,"Comutare la Lerik procedural (rezervă)")
	map.use_lerik("meshy")
	var corps: Array = map.pawn.get_children().filter(func(c: Node) -> bool: return c.name == "Corp")
	check(LerikModel.is_meshy(map.body) and anim.rig == map.body and corps.size() == 1,"Înapoi la Lerik Meshy (un singur «Corp»)")
	map.free()
	await process_frame


func showcase() -> void:
	check(ResourceLoader.exists(SHOWCASE),"Scena showcase există")
	var show = load(SHOWCASE).instantiate()
	root.add_child(show)
	await process_frame
	check(show.counts.text.contains("10394 triunghiuri") and show.counts.text.contains("Running"),"Showcase: triunghiuri și clipuri afișate")
	check(show.VIEW_ORDER.size() == 6,"Față, lateral, spate și 3/4")
	for name: String in show.VIEW_ORDER:
		show.snap_view(name)
		check(is_equal_approx(show.turntable.rotation.y,float(show.VIEWS[name])),"Unghi «%s»" % name)
	for action: String in show.ACTIONS:
		show.play_action(action)
		for i in range(10):
			await process_frame
		check(show.status.text.contains(action),"Acțiunea «%s»" % action)
	show.play_action("Run")
	await create_timer(0.3).timeout
	check(show.body.clip_name() == "Running","Run în showcase: clipul real")
	for i in range(show.MATERIALS.size()):
		show.set_material_view(i)
	show.set_material_view(0)
	show.toggle_twin()
	check(show.twin != null,"Comparație cu Lerik vechi")
	show.free()


func _run() -> void:
	source()
	rig()
	await game()
	await showcase()
	print("Lerik Meshy: %d verificări, %d erori." % [checks,failures])
	quit(1 if failures else 0)
