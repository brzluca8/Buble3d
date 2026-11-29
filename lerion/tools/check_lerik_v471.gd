extends SceneTree
## Etapa 4.7.1 · Lerik rebuilt after the reference sheet (tools/build_characters.py, lerik()):
## model, rig, animated face, animations, showcase, game integration, Pongo / Pufi untouched.
## XDG_DATA_HOME=$(mktemp -d) godot --headless --fixed-fps 60 --script tools/check_lerik_v471.gd
const BOARD := preload("res://scenes/board.tscn")
const SHOWCASE := "res://scenes/lerik_showcase.tscn"
const MODEL := "res://assets/board/lerik.glb"
const LEGACY := "res://assets/board/legacy/lerik_etapa_4_7.glb"
const POSE := preload("res://scripts/board/lerik_pose.gd")
const Animator := preload("res://scripts/board/lerik_animator.gd")
const Profile := preload("res://scripts/developer/dev_profile.gd")
const Save := preload("res://scripts/board/board_save.gd")
const PARTS := ["Trunchi","CapatEsarfa","Cap","Ochi","Pupile","PleoapaStanga","PleoapaDreapta","SprancenaStanga",
	"SprancenaDreapta","GuraDeschisa","Ochelari","CureaOchelari","UrecheStanga","UrecheDreapta","Coada",
	"PiciorStang","PiciorDrept","BratStang","BratDrept","ManaStanga","ManaDreapta"]
## Centre of the right glove in the model (rest pose).
const GLOVE_R := Vector3(0.278,0.43,0.02)
## Pongo and Pufi must stay byte-identical to Etapa 4.7.
const PONGO_SHA := "445c7181e2aa3d07fadc58c26e535dbd3a4cf06ea2b3c06296b88d98c2404759"
const PUFI_SHA := "114da65fc3dba544100b8ab3daed3840169625cad7fe3be3bfb8d7db57f6de3e"
const MAX_TRIANGLES := 6000
## Every part is one draw call with the shared material; 21 parts (Etapa 4.7: 14).
const MAX_PARTS := 24

var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)


func rig() -> Node3D:
	var lerik: Node3D = load(MODEL).instantiate()
	lerik.set_script(POSE)
	root.add_child(lerik)
	return lerik


func box(part: Node3D) -> AABB:
	var mesh := part as MeshInstance3D
	return part.transform*mesh.get_aabb() if mesh else AABB()


func triangles(model: Node3D) -> int:
	var total := 0
	for mesh: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		for surface in range(mesh.mesh.get_surface_count()):
			total += (mesh.mesh.surface_get_arrays(surface)[Mesh.ARRAY_INDEX] as PackedInt32Array).size()/3
	return total


func near(a: Vector3, b: Vector3, tolerance := 0.0005) -> bool:
	return a.distance_to(b) <= tolerance


func model() -> void:
	check(ResourceLoader.exists(MODEL) and ResourceLoader.exists(LEGACY),"GLB nou importat; modelul 4.7 păstrat în assets/board/legacy")
	check(FileAccess.get_sha256("res://assets/board/pongo.glb") == PONGO_SHA and FileAccess.get_sha256("res://assets/board/pufi.glb") == PUFI_SHA,"Pongo și Pufi identici cu Etapa 4.7")
	var lerik := rig()
	var names := []
	for part in lerik.get_children():
		names.append(str(part.name))
	for name: String in PARTS:
		check(name in names,"Piesa %s există" % name)
	check(not "Rucsac" in names and lerik.find_child("Rucsac",true,false) == null,"Nicio piesă «Rucsac»")
	lerik.apply({})
	# Nothing big on the back: only the tail goes behind the body.
	for part: Node3D in lerik.get_children():
		if part.name != "Coada":
			check(box(part).position.z > -0.42,"Fără volum pe spate: %s (z min %.3f)" % [part.name,box(part).position.z])
	var top := 0.0
	var bottom := 1.0
	for part: Node3D in lerik.get_children():
		top = maxf(top,box(part).end.y)
		bottom = minf(bottom,box(part).position.y)
	check(absf(bottom) < 0.02 and top > 1.5 and top < 1.75,"Tălpile pe sol, înălțime compatibilă cu pionul (%.2f m)" % top)
	var head := box(lerik.part("Cap"))
	check(head.size.x > box(lerik.part("Trunchi")).size.x and head.size.y > 0.45,"Capul domină silueta (%.2f × %.2f m)" % [head.size.x,head.size.y])
	var now := triangles(lerik)
	var before_model: Node3D = load(LEGACY).instantiate()
	print("Lerik: %d triunghiuri, %d piese (Etapa 4.7: %d triunghiuri, %d piese)" % [now,lerik.get_child_count(),triangles(before_model),before_model.get_child_count()])
	before_model.free()
	check(now <= MAX_TRIANGLES and lerik.get_child_count() <= MAX_PARTS,"Buget Android: %d triunghiuri, %d piese" % [now,lerik.get_child_count()])
	lerik.queue_free()


func pivots() -> void:
	var lerik := rig()
	lerik.apply({})
	check(lerik.scale.is_equal_approx(lerik.rest_scale),"Poza neutră păstrează scara")
	for i in range(2):
		var tag := "_l" if i == 0 else "_r"
		var arm := "BratStang" if i == 0 else "BratDrept"
		for pose in [{"raise" + tag: 1.0},{"arm" + tag: -1.0},{"cross" + tag: 0.6,"arm" + tag: -1.6}]:
			lerik.apply(pose)
			check(near(lerik.part(arm).transform*lerik.SHOULDERS[i],lerik.SHOULDERS[i]),"Umăr fix %s %s" % [tag,str(pose)])
		lerik.apply({"leg" + tag: 0.7})
		check(near(lerik.part("PiciorStang" if i == 0 else "PiciorDrept").transform*lerik.HIPS[i],lerik.HIPS[i]),"Șold fix " + tag)
		lerik.apply({"ear" + tag: 0.4,"ear_back": 0.3})
		check(near(lerik.part("UrecheStanga" if i == 0 else "UrecheDreapta").transform*lerik.EARS[i],lerik.EARS[i]),"Baza urechii fixă " + tag)
	lerik.apply({"head_yaw": 0.5,"head_pitch": 0.25,"head_roll": 0.2})
	for name in ["Cap","Ochi","Pupile","UrecheDreapta","Ochelari","SprancenaStanga"]:
		check(near(lerik.part(name).transform*lerik.NECK,lerik.NECK),"Gâtul este pivotul pentru " + name)
	lerik.apply({"tail_pitch": 0.4,"tail_yaw": -0.3})
	check(near(lerik.part("Coada").transform*lerik.TAIL,lerik.TAIL),"Baza cozii fixă")
	lerik.apply({"scarf": 0.6})
	check(near(lerik.part("CapatEsarfa").transform*lerik.SCARF,lerik.SCARF),"Nodul bandanei fix")
	lerik.apply({"reach_r": 0.5,"raise_r": 0.8})
	var stretched: Vector3 = lerik.part("ManaDreapta").transform*GLOVE_R
	lerik.apply({"raise_r": 0.8})
	check(near(lerik.part("BratDrept").transform*lerik.SHOULDERS[1],lerik.SHOULDERS[1]) and stretched.distance_to(lerik.part("ManaDreapta").transform*GLOVE_R) > 0.06,"Brațul se întinde, mănușa urmează")
	lerik.apply({})
	var lens: Vector3 = lerik.part("Ochelari").transform*lerik.LENS
	lerik.apply({"goggles": 1.0})
	check((lerik.part("Ochelari").transform*lerik.LENS).y < lens.y - 0.15,"Ochelarii coboară pe ochi")
	# Animated face: blink, wink, "^^", wide eyes, pupils, brows, mouth.
	lerik.apply({})
	for name in ["PleoapaStanga","PleoapaDreapta"]:
		check(box(lerik.part(name)).size.y < 0.05,"%s deschisă e subțire (%.3f)" % [name,box(lerik.part(name)).size.y])
	var eye := box(lerik.part("Ochi"))
	lerik.apply({"blink": 1.0})
	for name in ["PleoapaStanga","PleoapaDreapta"]:
		check(box(lerik.part(name)).size.y > 0.12,"Clipirea închide %s" % name)
	lerik.apply({"wink_r": 1.0})
	check(box(lerik.part("PleoapaDreapta")).size.y > 0.12 and box(lerik.part("PleoapaStanga")).size.y < 0.05,"Năzdrăvan: un singur ochi se închide")
	lerik.apply({"happy_eyes": 1.0})
	check(box(lerik.part("PleoapaStanga")).size.y > 0.12 and box(lerik.part("PleoapaDreapta")).size.y > 0.12,"Încântat: ochii «^^»")
	lerik.apply({"eye_wide": 1.0})
	check(box(lerik.part("Ochi")).size.x > eye.size.x*1.05,"Surprins: ochii se măresc")
	lerik.apply({"look_x": 1.0})
	var right: float = lerik.part("Pupile").transform.origin.x
	lerik.apply({"look_x": -1.0})
	check(right > lerik.part("Pupile").transform.origin.x + 0.02,"Pupilele urmăresc privirea")
	lerik.apply({})
	var smile := absf(lerik.part("GuraDeschisa").transform.basis.determinant())
	check(smile > 0.3,"Zâmbetul deschis din fișă e fața de repaus")
	lerik.apply({"mouth": -0.8})
	check(absf(lerik.part("GuraDeschisa").transform.basis.determinant()) < 0.01,"Gura se poate închide")
	lerik.apply({"mouth": 0.25,"mouth_round": 1.0})
	check(absf(lerik.part("GuraDeschisa").transform.basis.determinant()) > smile,"Gura se deschide (surpriză)")
	lerik.apply({"brow_l": 1.0})
	var brow_y: float = lerik.part("SprancenaStanga").transform.origin.y
	lerik.apply({"brow_l": -1.0})
	check(brow_y > lerik.part("SprancenaStanga").transform.origin.y + 0.03,"Sprâncenele se ridică și coboară")
	for name in ["happy","delighted","surprised","confused","focus","wink"]:
		check(Animator.EXPRESSIONS.has(name),"Expresia din fișă există: " + name)
	for name: String in Animator.EXPRESSIONS:
		if name == "neutral":
			continue
		lerik.apply({})
		var rest := {}
		for part in ["PleoapaStanga","PleoapaDreapta","GuraDeschisa","Pupile","Ochi","Cap","SprancenaStanga","SprancenaDreapta"]:
			rest[part] = lerik.part(part).transform
		lerik.apply(Animator.EXPRESSIONS[name])
		var moved := 0
		for part: String in rest:
			moved += int(not lerik.part(part).transform.is_equal_approx(rest[part]))
		check(moved >= 1,"Expresia «%s» schimbă fața (%d piese)" % [name,moved])
	# The gloves reach the bandana and the chin in the clips, and go up to the goggles.
	for spec in [["adjust_scarf",0.45,Vector3(0.06,0.73,0.24),0.08],["confused",0.34,Vector3(0.1,0.9,0.27),0.12]]:
		lerik.apply(Animator.sample(spec[0],spec[1]))
		var d: float = (lerik.part("ManaDreapta").transform*GLOVE_R).distance_to(spec[2])
		check(d < float(spec[3]),"«%s»: mănușa ajunge (%.2f m)" % [spec[0],d])
	lerik.apply(Animator.sample("goggles",0.6))
	var glove_y: float = (lerik.part("ManaDreapta").transform*GLOVE_R).y
	check(glove_y > 0.95 and float(Animator.sample("goggles",0.6).get("goggles",0.0)) > 0.9,"«goggles»: mâinile urcă, ochelarii coboară (y %.2f)" % glove_y)
	# No pack logic; run steps match the ground.
	check(Animator.CLIPS.has("adjust_scarf") and not Animator.CLIPS.has("hitch_pack") and "adjust_scarf" in Animator.IDLE_CLIPS,"«adjust_scarf» înlocuiește «hitch_pack»")
	var anim := Animator.new()
	for key: String in anim.spring:
		check(not key.begins_with("pack"),"Fără arc secundar de rucsac: " + key)
	anim.free()
	var sweep: float = 2.0*lerik.HIPS[0].y*1.2*sin(Animator.LEG_SWING)
	check(absf(sweep - 0.45)/0.45 < 0.15,"Pasul se potrivește cu solul (%.2f m față de 0.45 m)" % sweep)
	check(Animator.WATCH_BOUNCE <= 7.0,"Fără tremur la privirea spre zaruri")
	lerik.queue_free()


func game() -> void:
	var map = BOARD.instantiate()
	map.save_prefix = Profile.PREFIX
	root.add_child(map)
	await process_frame
	var g = map.game
	check(g.reset_profile(true),"Profil DEBUG")
	g.set_energy(50)
	map.get_node("DeveloperPanel").sync_map()
	await process_frame
	# Since the Meshy integration (docs/ETAPA_4_7_1_LERIK_MESHY.md) this model is the backup: the
	# game part of this suite switches the board to it, so the backup keeps being tested in play.
	map.use_lerik("procedural")
	var anim = map.animator
	check(map.body.find_child("Rucsac",true,false) == null and map.body.find_child("PleoapaStanga",true,false) != null,"Pe tablă: Lerik procedural (rezervă), fără rucsac")
	var saved: Dictionary = g.state.duplicate(true)
	g.force_pair(Vector2i(3,4))
	map._roll()
	await create_timer(0.5).timeout
	check(anim.state == anim.State.WATCH,"Privește zarurile")
	var watch: Dictionary = anim._watch_pose()
	check(float(watch.get("look_y",0.0)) < 0.0 and float(watch.get("lid",0.0)) > 0.0,"Concentrare: privire în jos spre zaruri")
	check(map.camera.shot != map.camera.Shot.OVERVIEW,"Camera urmărește aruncarea")
	await create_timer(1.2).timeout
	check(anim.state == anim.State.RUN,"Aleargă pe tablă")
	await create_timer(3.0).timeout
	check(not g.busy and map.visual_tile == int(g.state.board_position_index) and map.visual_tile == 7,"Ajunge pe căsuța 7 (3 + 4)")
	check(anim.state == anim.State.IDLE,"Revine în repaus după aterizare")
	anim.land("big",7)
	check(anim.clip == "land_big","Recompensă mare: «land_big»")
	var peak: Dictionary = Animator.sample("land_big",0.5)
	check(float(peak.get("happy_eyes",0.0)) > 0.8 and float(peak.raise_l) > 0.8,"Bucurie: ochi «^^», brațe sus")
	anim.land("normal",12)
	check(anim.clip == "surprise","Dublu șase: surpriză")
	anim.play("goggles")
	await create_timer(0.55).timeout
	anim.settle()
	var rest: Dictionary = anim.last_pose
	for key in ["raise_l","raise_r","arm_r","cross_r","reach_r","goggles","mouth","blink","happy_eyes","eye_wide","head_roll"]:
		check(absf(float(rest.get(key,0.0))) < 0.06,"După settle: %s neutru (%.3f)" % [key,float(rest.get(key,0.0))])
	check(not anim.busy(),"Nicio animație activă după settle")
	g.force_pair(Vector2i(2,2))
	map._roll()
	await create_timer(0.3).timeout
	map.hud.skip.pressed.emit()
	await process_frame
	check(not g.busy and map.visual_tile == 11 and anim.state == anim.State.IDLE,"Grăbește: aterizare imediată, repaus valid")
	anim.play("adjust_scarf")
	check(anim.clip == "adjust_scarf","Clipul eșarfei din Developer Panel")
	var reloaded := Profile.new()
	check(reloaded.state == g.state,"Salvarea reflectă doar tranzacțiile (aruncările)")
	check(int(g.state.version) == Save.VERSION and g.state.levels == saved.levels,"Salvare v%d păstrată; animațiile nu schimbă progresul" % Save.VERSION)
	map.free()
	await process_frame


func showcase() -> void:
	check(ResourceLoader.exists(SHOWCASE),"Scena showcase există")
	var show = load(SHOWCASE).instantiate()
	root.add_child(show)
	await process_frame
	check(show.VIEW_ORDER.size() == 6,"Șase unghiuri de inspecție")
	for name: String in show.VIEW_ORDER:
		show.snap_view(name)
		check(is_equal_approx(show.turntable.rotation.y,float(show.VIEWS[name])),"Unghi «%s»" % name)
	for action: String in show.ACTIONS:
		show.play_action(action)
		for i in range(20):
			await process_frame
		check(show.status.text.contains(action),"Acțiunea «%s» rulează" % action)
	show.play_action("Run")
	await create_timer(0.4).timeout
	check(show.animator.state == show.animator.State.RUN and show.running,"Run în showcase")
	show.spin = true
	var before: float = show.turntable.rotation.y
	await create_timer(0.3).timeout
	check(not is_equal_approx(before,show.turntable.rotation.y),"Rotire automată")
	show.free()


func _run() -> void:
	model()
	pivots()
	await game()
	await showcase()
	print("Lerik 4.7.1: %d verificări, %d erori." % [checks,failures])
	quit(1 if failures else 0)
