extends SceneTree
## Etapa 4.7.1A · rebuilt Lerik: model, rig, expressions, animations, showcase and game integration.
## XDG_DATA_HOME=$(mktemp -d) godot --headless --fixed-fps 60 --script tools/check_lerik_v471.gd
const BOARD := preload("res://scenes/board.tscn")
const SHOWCASE := "res://scenes/lerik_showcase.tscn"
const MODEL := "res://assets/board/lerik.glb"
const LEGACY := "res://assets/board/legacy/lerik_v42.glb"
const POSE := preload("res://scripts/board/lerik_pose.gd")
const Animator := preload("res://scripts/board/lerik_animator.gd")
const Profile := preload("res://scripts/developer/dev_profile.gd")
const Save := preload("res://scripts/board/board_save.gd")
const PARTS := ["Trunchi","Esarfa","CapatEsarfa","Cap","Ochi","Pupile","Pleoape","SprancenaStanga","SprancenaDreapta","Gura","GuraDeschisa",
	"Ochelari","CureaOchelari","UrecheStanga","UrecheDreapta","Coada","PiciorStang","PiciorDrept","BratStang","BratDrept","ManaStanga","ManaDreapta","Felinar"]
const GLOVE := Vector3(0.292,0.405,0.022)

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


# 1-4 · import, parts, no backpack, cost --------------------------------------------------------

func model() -> void:
	check(ResourceLoader.exists(MODEL) and ResourceLoader.exists(LEGACY),"GLB nou importat; modelul vechi păstrat în assets/board/legacy")
	var lerik := rig()
	var names := []
	for part in lerik.get_children():
		names.append(str(part.name))
	for name: String in PARTS:
		check(name in names,"Piesa %s există" % name)
	check(not "Rucsac" in names and lerik.find_child("Rucsac",true,false) == null,"Nicio piesă «Rucsac»")
	# Nothing sits on the back beyond the head and the strap; only the tail goes further back.
	for part: Node3D in lerik.get_children():
		if part.name != "Coada":
			check(box(part).position.z > -0.32,"Fără volum pe spate: %s (z min %.3f)" % [part.name,box(part).position.z])
	check(box(lerik.part("Trunchi")).position.z > -0.24,"Trunchiul nu are rucsac (z min %.3f)" % box(lerik.part("Trunchi")).position.z)
	var head := box(lerik.part("Cap"))
	var body := box(lerik.part("Trunchi"))
	check(head.size.x > body.size.x and head.size.y > 0.5,"Capul domină silueta (%.2f × %.2f m)" % [head.size.x,head.size.y])
	var top := 0.0
	for part: Node3D in lerik.get_children():
		top = maxf(top,box(part).end.y)
	check(top > 1.55 and top < 1.8,"Înălțime compatibilă cu pionul (%.2f m înainte de scara 1.2)" % top)
	var legacy: Node3D = load(LEGACY).instantiate()
	var now := triangles(lerik)
	var before := triangles(legacy)
	print("Lerik: %d triunghiuri (înainte %d), %d piese (înainte %d)" % [now,before,lerik.get_child_count(),legacy.get_child_count()])
	check(now < 16000,"Buget geometric Android: %d triunghiuri" % now)
	legacy.free()
	# The lantern is hidden in normal play.
	lerik.apply({})
	check(not lerik.part("Felinar").visible,"Felinarul e ascuns implicit")
	lerik.apply({"lantern": 1.0})
	check(lerik.part("Felinar").visible,"Felinarul se poate activa")
	lerik.queue_free()


# 5-8 · pivots, blink, goggles, scarf -------------------------------------------------------------

func pivots() -> void:
	var lerik := rig()
	lerik.apply({})
	check(lerik.scale.is_equal_approx(lerik.rest_scale),"Poza neutră păstrează scara")
	for side in [-1.0,1.0]:
		var tag := "_l" if side < 0 else "_r"
		var arm := "BratStang" if side < 0 else "BratDrept"
		var hand := "ManaStanga" if side < 0 else "ManaDreapta"
		var shoulder := POSE.SHOULDER*Vector3(side,1,1)
		var elbow := Vector3(side*0.25,0.53,0.0)
		for pose in [{"raise" + tag: 1.2},{"arm" + tag: -1.0},{"raise" + tag: 2.6,"arm" + tag: -0.5,"reach" + tag: 1.0},{"cross" + tag: 0.8,"arm" + tag: -1.7,"reach" + tag: 0.3}]:
			lerik.apply(pose)
			check(near(lerik.part(arm).transform*shoulder,shoulder),"Umăr fix %s %s" % [tag,str(pose)])
			check(near(lerik.part(arm).transform*elbow,lerik.part(hand).transform*elbow),"Mâna rămâne prinsă de braț %s %s" % [tag,str(pose)])
		var hip := POSE.HIP*Vector3(side,1,1)
		lerik.apply({"leg" + tag: 0.8})
		check(near(lerik.part("PiciorStang" if side < 0 else "PiciorDrept").transform*hip,hip),"Șold fix " + tag)
		var ear := POSE.EAR*Vector3(side,1,1)
		lerik.apply({"ear" + tag: 0.5,"ear_back": 0.4})
		check(near(lerik.part("UrecheStanga" if side < 0 else "UrecheDreapta").transform*ear,ear),"Baza urechii fixă " + tag)
	lerik.apply({"head_yaw": 0.6,"head_pitch": 0.3,"head_roll": 0.2})
	for name in ["Cap","Ochi","Ochelari","UrecheStanga","Gura"]:
		check(near(lerik.part(name).transform*POSE.NECK,POSE.NECK),"Gâtul este pivotul pentru " + name)
	lerik.apply({"tail_pitch": 0.5,"tail_yaw": -0.4})
	check(near(lerik.part("Coada").transform*POSE.TAIL,POSE.TAIL),"Baza cozii fixă")
	lerik.apply({"scarf": 0.6})
	check(near(lerik.part("CapatEsarfa").transform*POSE.SCARF,POSE.SCARF) and not lerik.part("CapatEsarfa").transform.is_equal_approx(Transform3D.IDENTITY),"Vârful eșarfei se balansează din nod")
	# Blink: the lid closes over the whole eye, in front of the pupils; open, it is a thin sliver.
	lerik.apply({})
	var lid_open := box(lerik.part("Pleoape"))
	lerik.apply({"blink": 1.0})
	var lid := box(lerik.part("Pleoape"))
	var eye := box(lerik.part("Ochi"))
	var pupils := box(lerik.part("Pupile"))
	check(lid_open.size.y < 0.04,"Pleoapa deschisă e subțire (%.3f)" % lid_open.size.y)
	check(lid.position.y <= eye.position.y + 0.005 and lid.end.y >= eye.end.y - 0.005 and lid.end.z > pupils.end.z,"Clipirea acoperă ochiul și pupilele")
	# Expressions move the face parts.
	for name: String in Animator.EXPRESSIONS:
		if name == "neutral":
			continue
		lerik.apply({})
		var rest := {}
		for part in ["Pleoape","SprancenaStanga","SprancenaDreapta","GuraDeschisa","Pupile","Ochi"]:
			rest[part] = lerik.part(part).transform
		lerik.apply(Animator.EXPRESSIONS[name])
		var moved := 0
		for part: String in rest:
			moved += int(not lerik.part(part).transform.is_equal_approx(rest[part]))
		check(moved >= 2,"Expresia «%s» schimbă fața (%d piese)" % [name,moved])
	lerik.apply({"brow_l": 1.0,"brow_r": -1.0})
	check(lerik.part("SprancenaStanga").transform.origin.y > lerik.part("SprancenaDreapta").transform.origin.y,"Sprâncene independente (confuzie)")
	lerik.apply({})
	check(box(lerik.part("GuraDeschisa")).size.y < 0.002,"Gura deschisă e ascunsă în repaus (rămâne zâmbetul)")
	lerik.apply({"mouth_open": 1.0})
	check(box(lerik.part("GuraDeschisa")).size.y > 0.05,"Gura se deschide")
	# Goggles: on the forehead at rest, over the eyes when pulled down, never inside the head.
	lerik.apply({})
	var lens_up := box(lerik.part("Ochelari"))
	check(lens_up.get_center().y > 1.2 and lens_up.position.y > eye.end.y - 0.02,"Ochelarii stau pe frunte, nu acoperă ochii")
	lerik.apply({"goggles": 1.0})
	var lens_down := box(lerik.part("Ochelari"))
	check(absf(lens_down.get_center().y - POSE.EYES.y) < 0.05 and lens_down.end.z > pupils.end.z + 0.02,"Ochelarii coborâți stau în fața ochilor")
	# The hands really reach the goggles and the bandana in their clips.
	# Goggles: the gloves hold the outer rims when grabbing (t 0.28, on the forehead) and while
	# pulling them down (t 0.5); bandana: both gloves on the knot (t 0.42).
	for clip_time in [["goggles",0.28,"Ochelari"],["goggles",0.5,"Ochelari"],["adjust_scarf",0.42,"Esarfa"]]:
		var pose := Animator.sample(clip_time[0],clip_time[1])
		lerik.apply(pose)
		var center: Vector3 = box(lerik.part(clip_time[2])).get_center()
		for side in [-1.0,1.0]:
			var target := center + Vector3(side*0.2,0,0) if clip_time[2] == "Ochelari" else Vector3(side*0.05,0.69,0.22)
			var hand: Node3D = lerik.part("ManaStanga" if side < 0 else "ManaDreapta")
			var glove: Vector3 = hand.transform*(GLOVE*Vector3(side,1,1))
			check(glove.distance_to(target) < 0.1,"«%s» t=%.2f: mâna %s la %s (%.2f m)" % [clip_time[0],clip_time[1],"stângă" if side < 0 else "dreaptă",clip_time[2],glove.distance_to(target)])
	check(Animator.CLIPS.has("adjust_scarf") and not Animator.CLIPS.has("hitch_pack") and "adjust_scarf" in Animator.IDLE_CLIPS,"«adjust_scarf» înlocuiește «hitch_pack»")
	var anim := Animator.new()
	for key: String in anim.spring:
		check(not key.begins_with("pack"),"Fără arc secundar de rucsac: " + key)
	check(anim.spring.has("tail_pitch") and anim.spring.has("scarf") and anim.spring.has("ear_l"),"Arcuri pentru coadă, eșarfă și urechi")
	anim.free()
	lerik.queue_free()


# 9-19 · game integration -------------------------------------------------------------------------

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
	var anim = map.animator
	check(map.body.find_child("Rucsac",true,false) == null and map.body.find_child("Felinar",true,false) != null,"Pe tablă: Lerik nou, fără rucsac")
	check(not map.body.part("Felinar").visible,"Felinarul ascuns în joc")
	var saved: Dictionary = g.state.duplicate(true)
	# Watch the dice, run, land.
	g.force_pair(Vector2i(3,4))
	map._roll()
	await create_timer(0.5).timeout
	check(anim.state == anim.State.WATCH,"Privește zarurile")
	var watch: Dictionary = anim._watch_pose()
	check(float(watch.get("look_y",0.0)) < 0.0 and float(watch.get("brow_tilt",0.0)) > 0.0 and float(watch.get("lid",0.0)) > 0.0,"Concentrare: privire în jos spre zaruri, sprâncene încruntate")
	check(map.camera.shot != map.camera.Shot.OVERVIEW,"Camera urmărește aruncarea")
	await create_timer(1.2).timeout
	check(anim.state == anim.State.RUN,"Aleargă pe tablă")
	var run: Dictionary = anim._run_pose()
	check(absf(float(run.leg_l)) > 0.0 or absf(float(run.arm_l)) > 0.0,"Pași și balans al brațelor")
	await create_timer(3.0).timeout
	check(not g.busy and map.visual_tile == int(g.state.board_position_index) and map.visual_tile == 7,"Ajunge pe căsuța 7 (3 + 4)")
	check(anim.state == anim.State.IDLE,"Revine în repaus după aterizare")
	# Land and reward reactions.
	anim.land("big",7)
	check(anim.clip == "land_big","Recompensă mare: «land_big»")
	var peak: Dictionary = Animator.sample("land_big",0.5)
	check(float(peak.mouth_open) > 0.8 and float(peak.eye_wide) > 0.8 and float(peak.raise_l) > 2.0,"Bucurie: gură deschisă, ochi mari, brațe sus")
	anim.land("normal",12)
	check(anim.clip == "surprise","Dublu șase: surpriză")
	anim.land("normal",2)
	check(anim.clip in ["confused","land"],"Dublu unu: confuzie")
	# Interrupted clip + settle() = valid neutral pose.
	anim.play("goggles")
	await create_timer(0.55).timeout
	anim.settle()
	var rest: Dictionary = anim.last_pose
	for key in ["raise_l","raise_r","reach_l","reach_r","goggles","mouth_open","blink","eye_wide","brow_tilt"]:
		check(absf(float(rest.get(key,0.0))) < 0.06,"După settle: %s neutru (%.3f)" % [key,float(rest.get(key,0.0))])
	check(not anim.busy(),"Nicio animație activă după settle")
	# Skip during a walk lands at once with the same result.
	g.force_pair(Vector2i(2,2))
	map._roll()
	await create_timer(0.3).timeout
	map.hud.skip.pressed.emit()
	await process_frame
	check(not g.busy and map.visual_tile == 11 and anim.state == anim.State.IDLE,"Grăbește: aterizare imediată, repaus valid")
	# DEBUG page plays the new clip; the lantern can be toggled there only.
	anim.play("adjust_scarf")
	check(anim.clip == "adjust_scarf","Clipul eșarfei din Developer Panel")
	anim.lantern = true
	await process_frame
	check(map.body.part("Felinar").visible,"Felinar activat din DEBUG")
	anim.lantern = false
	await process_frame
	check(not map.body.part("Felinar").visible,"Felinar ascuns din nou")
	# Presentation never writes the save: only the two rolls changed it.
	var reloaded := Profile.new()
	check(reloaded.state == g.state,"Salvarea reflectă doar tranzacțiile (aruncările)")
	check(int(g.state.version) == Save.VERSION and g.state.levels == saved.levels and g.state.villages == saved.get("villages",[]),"Salvare v%d păstrată; animațiile nu schimbă progresul" % Save.VERSION)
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
	show.set_lantern(true)
	await process_frame
	check(show.body.part("Felinar").visible,"Felinar în showcase")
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
	print("Lerik 4.7.1A: %d verificări, %d erori." % [checks,failures])
	quit(1 if failures else 0)
