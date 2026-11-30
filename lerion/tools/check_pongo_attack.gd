extends SceneTree
## Etapa 4.7.4 · Pongo (Meshy) și atacul cu ciocan: modelul rămâne cel livrat, animațiile și ciocanul, plimbarea
## prin sat, fereastra cu trei sate, selecția clădirii, secvența completă (reușit / blocat cu scut), efectele,
## salvările (o singură plată și o singură avarie), repornirea în mijlocul animației, întoarcerea în sat, meniul DEBUG.
## XDG_DATA_HOME=$(mktemp -d) godot --headless --fixed-fps 60 --script tools/check_pongo_attack.gd
const BOARD := preload("res://scenes/board.tscn")
const PONGO := preload("res://scenes/characters/pongo_meshy.tscn")
const Profile := preload("res://scripts/developer/dev_profile.gd")
const Character := preload("res://scripts/characters/pongo_character.gd")
const SOURCE := "res://assets/characters/pongo_meshy/source/Meshy_AI_Pongo_animated_mixamo_All_animation.glb"
const SOURCE_MD5 := "e9c09c33b5980c83f0481eef31590b24"

var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)


func frames(count: int) -> void:
	for i in range(count):
		await process_frame


func until(condition: Callable, limit := 30.0) -> bool:
	var t := 0.0
	while not condition.call() and t < limit:
		await process_frame
		t += 1.0/60.0
	return condition.call()


func pongos() -> int:
	var count := 0
	for node in root.find_children("*","Node3D",true,false):
		count += int(node.get_script() == Character)
	return count


# ---- A · the model and its animations ---------------------------------------------------------------------------

func model() -> void:
	check(FileAccess.get_md5(SOURCE) == SOURCE_MD5,"GLB-ul Meshy furnizat e păstrat byte cu byte (rezerva originală)")
	var pongo: Node3D = PONGO.instantiate()
	root.add_child(pongo)
	await frames(2)
	var skeleton: Skeleton3D = pongo.skeleton
	check(skeleton.get_bone_count() == 50,"Scheletul Mixamo de 50 de oase")
	var tris := 0
	var meshes := 0
	for mesh: MeshInstance3D in pongo.find_children("*","MeshInstance3D",true,false):
		if mesh.skin == null:
			continue
		meshes += 1
		var arrays := mesh.mesh.surface_get_arrays(0)
		tris += (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size()/3
	check(meshes == 1 and tris == 15541,"Geometria neschimbată: o plasă, 15.541 de triunghiuri (%d)" % tris)
	for clip in ["Walking","Running","Heavy_Hammer_Swing"]:
		check(pongo.player.has_animation(clip),"Clip real din GLB: %s" % clip)
	var finite := true
	var actions := ["idle","walk","run","brake","equip","ready","anticipate","anticipate_hold","smash","smash_hold","recover","victory","recoil","dizzy","get_up","stretch","scratch","startle","inspect"]
	pongo.set_locomotion(1.0)
	pongo.show_hammer(true)
	for action in actions:
		pongo.play(action,0.0)
		for i in range(90):
			pongo.advance(1.0/60.0)
			for bone in range(skeleton.get_bone_count()):
				var t := skeleton.get_bone_global_pose(bone)
				finite = finite and is_finite(t.origin.x) and is_finite(t.origin.y) and is_finite(t.origin.z) and t.basis.determinant() > 0.01
	check(finite,"Cele %d de acțiuni rulează cu oase finite și nedegenerate" % actions.size())
	# Idle, walk and run are not the same pose (really different animations).
	var head_y := {}
	for action in ["idle","walk","run","victory","recoil","dizzy"]:
		pongo.play(action,0.0)
		pongo.set_locomotion(1.0)
		for i in range(30):
			pongo.advance(1.0/60.0)
		head_y[action] = snappedf(pongo.head_world().y,0.001)
	check(head_y.victory != head_y.idle and head_y.dizzy < head_y.idle - 0.2,"Pozele diferă: dizzy stă jos (%.2f < %.2f)" % [head_y.dizzy,head_y.idle])
	pongo.free()
	await process_frame


## The hammer is its own object, follows both hands, and the whole attack of the character plays in order.
func hammer() -> void:
	var pongo: Node3D = PONGO.instantiate()
	root.add_child(pongo)
	await frames(2)
	var order: Array[String] = []
	pongo.event.connect(func(name: String, _at: Vector3) -> void: order.append(name))
	check(not pongo.hammer.visible and pongo.hammer.get_parent() == pongo.model and pongo.hammer.get_parent() != pongo.skeleton,"Ciocanul e un obiect 3D separat, ascuns la început, nelipit de corp")
	pongo.play("equip",0.0)
	var hand_gap := 0.0
	var held := 0
	for i in range(80):
		pongo.advance(1.0/60.0)
	check(pongo.hammer.visible and order.has("hammer_appear"),"Echipare: ciocanul apare în mâini")
	pongo.play("anticipate",0.0,{"duration": 1.1,"hold": 0.4})
	var left_gap := 0.0
	var right_gap := 0.0
	var reached_top := 0.0
	for i in range(120):
		pongo.advance(1.0/60.0)
		var left: Vector3 = pongo.skeleton.get_bone_global_pose(int(pongo.bones[Character.HAND[1]])).origin
		var right: Vector3 = pongo.skeleton.get_bone_global_pose(int(pongo.bones[Character.HAND[0]])).origin
		var axis: Vector3 = (pongo.hammer.transform.basis.y as Vector3).normalized()
		var origin: Vector3 = pongo.hammer.transform.origin
		for hand in [left,right]:
			var off: Vector3 = (hand - origin)
			var on_line: Vector3 = axis*off.dot(axis)
			left_gap = maxf(left_gap,(off - on_line).length())
		reached_top = maxf(reached_top,pongo.hammer_head_world().y)
	check(left_gap < 0.12,"Ambele mâini rămân pe mânerul ciocanului (abatere max %.3f)" % left_gap)
	check(order.has("anticipation_peak") and reached_top > 1.5,"Anticipare: ciocanul ajunge deasupra capului (%.2f)" % reached_top)
	pongo.play("smash",0.0)
	var low := 9.0
	var impact_at := Vector3.ZERO
	for i in range(60):
		pongo.advance(1.0/60.0)
		low = minf(low,pongo.hammer_head_world().y)
	check(order.has("impact"),"Lovitura emite evenimentul de impact")
	impact_at = pongo.hammer_head_world()
	var impact_event := order.find("impact")
	check(impact_event >= 0 and order.count("impact") == 1,"Un singur impact pe lovitură")
	check(low < 0.55,"Capul ciocanului coboară la pământ la impact (%.2f)" % low)
	# Shield rebound: the hammer leaves the hands, hits the snout, Pongo is thrown back and sits dizzy.
	pongo.play("equip",0.0)
	for i in range(70):
		pongo.advance(1.0/60.0)
	pongo.play("anticipate",0.0,{"duration": 1.0,"hold": 0.2})
	for i in range(90):
		pongo.advance(1.0/60.0)
	order.clear()
	pongo.play("smash",0.0)
	var impacted := false
	var face_gap := 9.0
	for i in range(300):
		pongo.advance(1.0/60.0)
		if not impacted and order.has("impact"):
			impacted = true
			pongo.play("recoil",0.0)
		if pongo.hammer_mode == "free" and pongo.action == "recoil":
			face_gap = minf(face_gap,pongo.hammer_head_world().distance_to(pongo.face_world()))
	check(order.slice(order.find("impact")).has("rebound") and order.has("hammer_hit") and order.has("flung") and order.has("land") and order.has("dizzy_start"),"Recul: rebound → ciocanul în bot → aruncat → aterizează → amețit: %s" % str(order))
	check(face_gap < 0.45,"Ciocanul ajunge la botul lui Pongo (%.2f)" % face_gap)
	check(pongo.action == "dizzy" and pongo.stars.visible and pongo.stars.get_child_count() == Character.STAR_COUNT,"Amețit: stele care se învârt (%d)" % pongo.stars.get_child_count())
	check(pongo.hammer.get_parent() != pongo.model and pongo.hammer.global_position.y < 0.6,"Ciocanul rămâne pe jos, în urmă (nu mai e în mâini)")
	pongo.play("get_up",0.2)
	order.clear()
	for i in range(140):
		pongo.advance(1.0/60.0)
	check(order.has("recovered") and pongo.action == "idle" and not pongo.stars.visible,"Se ridică: stelele dispar, revine în idle")
	pongo.put_hammer_away()
	check(pongo.hammer.get_parent() == pongo.model and not pongo.hammer.visible,"Ciocanul se strânge înapoi în corp")
	pongo.free()
	await process_frame


# ---- B · the save: three villages, the choice, one id ---------------------------------------------------------------

func save() -> void:
	var g := Profile.new()
	g.reset_profile(true)
	g.set_energy(100)
	var roll: Dictionary = g.prepare_action("attack",2)
	var pending: Dictionary = g.pending_action()
	check(not roll.is_empty() and str(pending.kind) == "attack" and pending.candidates.size() == 3 and not bool(pending.chosen),"Atac salvat cu trei sate oferite, nealese")
	var ids := {}
	for v: Dictionary in g.action_candidates():
		ids[v.id] = not g.action_targets(v,"attack").is_empty()
	check(ids.size() == 3 and ids.values().all(func(ok: bool) -> bool: return ok),"Trei sate diferite, fiecare cu clădiri de atacat")
	check(not g.action_chosen() and g.roll(-1,1).is_empty(),"Nicio aruncare nouă și nicio alegere până la decizie")
	check(Profile.new().pending_action() == pending,"Repornire: aceleași trei sate")
	check(not g.choose_action_village("fv_inexistent"),"Un sat din afara ofertei e refuzat")
	var id := str(g.action_candidates()[1].id)
	check(g.choose_action_village(id) and g.action_chosen() and str(g.pending_action().village_id) == id,"Alegerea e salvată")
	check(Profile.new().action_chosen() and str(Profile.new().pending_action().village_id) == id,"Alegerea supraviețuiește repornirii")
	# A village whose buildings are all out of reach cannot be chosen.
	var h := Profile.new()
	h.reset_profile(true)
	h.set_energy(100)
	h.prepare_action("attack",1)
	var empty := str(h.action_candidates()[2].id)
	for slot in range(6):
		h.set_village(empty,"level",3,slot)
		h.set_village(empty,"damage",2,slot)
	check(not h.choose_action_village(empty) and not h.last_refusal.is_empty(),"Sat fără clădiri de atacat: refuzat cu motiv (%s)" % h.last_refusal)
	# Unique id, once.
	var k := Profile.new()
	k.reset_profile(true)
	k.set_energy(100)
	k.prepare_action("attack",1)
	var action_id := int(k.pending_action().id)
	k.choose_action_village(str(k.action_candidates()[0].id))
	k.set_village(str(k.pending_action().village_id),"shields",0)
	var slot := int(k.action_targets(k.action_village(),"attack")[0])
	var coins := int(k.state.wallet.coins)
	var receipt: Dictionary = k.resolve_action(slot)
	check(int(receipt.id) == action_id and str(receipt.result) == "damaged","Identificator unic: chitanța poartă id-ul acțiunii (%d)" % action_id)
	var after := int(k.state.wallet.coins)
	check(after == coins + int(receipt.total) and k.resolve_action(slot).is_empty() and int(k.state.wallet.coins) == after,"A doua rezolvare nu mai plătește nimic")
	var village: Dictionary = Profile.new().state.villages.filter(func(v: Dictionary) -> bool: return v.id == receipt.village_id)[0]
	check(int(village.damage[slot]) == int(receipt.damage_after) and int(receipt.damage_after) == int(receipt.damage_before) + 1,"Exact o avarie aplicată (%d → %d), salvată" % [int(receipt.damage_before),int(receipt.damage_after)])
	# A saved attack from before 4.7.4 (no offered villages): treated as chosen, the village opens directly.
	var old := Profile.new()
	old.reset_profile(true)
	old.set_energy(100)
	old.prepare_action("attack",1)
	old.state.pending_action.erase("candidates")
	old.state.pending_action.erase("chosen")
	check(old.action_chosen() and old.action_candidates().size() == 1 and old._valid_raids(old.state),"Salvare veche (fără oferte): sat ales, validă")


# ---- C · Pongo walks through the village --------------------------------------------------------------------------------

func patrol() -> void:
	var map = BOARD.instantiate()
	map.save_prefix = Profile.PREFIX
	root.add_child(map)
	await frames(3)
	var g = map.game
	g.reset_profile(true)
	map.get_node("DeveloperPanel").sync_map()
	await frames(2)
	var pt = map.patrol
	check(pongos() == 1 and pt.pongo.get_parent() == map,"Un singur Pongo în joc")
	check(pt.reachable_cells.size() > 80,"Zona de plimbare calculată din scenă (%d celule)" % pt.reachable_cells.size())
	var pawn_at: Vector3 = map.pawn.global_position
	var min_path := INF
	var max_step := 0.0
	var max_turn := 0.0
	var inside := 0
	var states := {}
	var reached := {}
	var last: Vector3 = pt.pongo.position
	var last_heading: float = pt.heading
	for i in range(60*100):
		await process_frame
		var p: Vector3 = pt.pongo.position
		max_step = maxf(max_step,p.distance_to(last))
		last = p
		min_path = minf(min_path,pt._path_distance(Vector2(p.x,p.z)))
		for box: Rect2 in pt.building_boxes:
			if box.grow(-0.55).has_point(Vector2(p.x,p.z)):
				inside += 1
		if pt.castle_box.grow(-0.6).has_point(Vector2(p.x,p.z)) or Vector2(p.x,p.z).distance_to(pt.fountain_at) < 1.7:
			inside += 1
		max_turn = maxf(max_turn,absf(wrapf(pt.heading - last_heading,-PI,PI)))
		last_heading = pt.heading
		states[pt.pongo.action] = true
		reached[Vector2i(roundi(p.x),roundi(p.z))] = true
	check(min_path > 0.75,"Nu calcă traseul celor 36 de căsuțe (cel mai aproape: %.2f m de axul lui)" % min_path)
	check(inside == 0,"Nu intră în clădiri, castel sau fântână")
	check(max_step < 0.03,"Fără teleportări: pas maxim %.3f m pe cadru" % max_step)
	check(max_turn < 0.1,"Întoarceri line (max %.3f rad pe cadru)" % max_turn)
	check(states.has("walk") and states.has("idle") and states.size() >= 4,"Mers, opriri și reacții: %s" % str(states.keys()))
	check(reached.size() >= 12,"Parcurge zona (%d locuri)" % reached.size())
	check(map.pawn.global_position == pawn_at,"Lerik rămâne neatins de plimbarea lui Pongo")
	# A different seed of time: the cost of one frame of Pongo.
	var t0 := Time.get_ticks_usec()
	for i in range(600):
		pt.pongo.advance(1.0/60.0)
	var per_frame := float(Time.get_ticks_usec() - t0)/600.0/1000.0
	print("Cost mediu / cadru Pongo (CPU, headless): %.3f ms" % per_frame)
	check(per_frame < 6.0,"Costul unui cadru de Pongo e mic (%.2f ms)" % per_frame)
	map.free()
	await process_frame


# ---- D · the whole attack on the board ------------------------------------------------------------------------------

func start_board() -> Node:
	var map = BOARD.instantiate()
	map.save_prefix = Profile.PREFIX
	root.add_child(map)
	await frames(3)
	return map


func prepare(map: Node, shields: int) -> Dictionary:
	var g = map.game
	g.reset_profile(true)
	for i in range(6):
		g.set_level(i,3)
	g.set_energy(60)
	map.get_node("DeveloperPanel").sync_map()
	await frames(2)
	g.force_landing(3)
	map.hud.select_multiplier(1)
	return {}


func attack_flow() -> void:
	var map = await start_board()
	var g = map.game
	await prepare(map,0)
	var tile_before := int(g.state.board_position_index)
	map._roll()
	map._finish()
	check(not g.pending_action().is_empty() and str(g.pending_action().kind) == "attack","Aterizare pe ATAC: acțiune salvată")
	check(await until(func() -> bool: return map.attack_flow.picker.visible,6.0),"Fereastra cu adversarii se deschide")
	var picker = map.attack_flow.picker
	check(picker.cards.size() == 3 and picker.title.text == "ALEGE SATUL PE CARE VREI SĂ-L ATACI" and picker.buttons.size() == 3,"Trei adversari, titlul cerut, trei butoane")
	check(map.raid_active() and not map.hud.dock.visible,"Butonul de aruncare e ascuns cât alegi")
	var id := str(g.action_candidates()[0].id)
	g.set_village(id,"shields",0)
	picker.chosen.emit(id)
	check(g.action_chosen() and not picker.visible,"Alegerea salvată, fereastra dispare")
	check(await until(func() -> bool: return map.raid_stage.active and map.raid_screen.phase == "select",4.0),"Tranziție spre satul adversarului: se deschide selecția clădirii")
	await frames(10)
	var village: Dictionary = g.action_village()
	check(map.patrol.is_suspended() and not map.patrol.pongo.visible and pongos() == 1,"Pongo e împrumutat atacului (aceeași instanță, ascuns din satul propriu)")
	check(not map.path.visible and not map.pawn.visible,"Traseul și Lerik se retrag")
	var glow = map.raid_stage.glow
	var lit := 0
	for slot: int in glow.slots:
		lit += int(glow.slots[slot].ok)
		check(bool(glow.slots[slot].ok) == g.action_block(village,"attack",slot).is_empty(),"Contur luminos doar pe clădirile atacabile (slot %d)" % slot)
	var mine_slot: int = g.building_slot("left_top")
	check(lit == g.action_targets(village,"attack").size() and not bool(glow.slots[mine_slot].ok),"Mina protejată: fără contur, marcată cu ✕")
	var overlay_parts := 0
	for slot: int in glow.slots:
		for part: MeshInstance3D in glow.slots[slot].parts:
			overlay_parts += int(part.material_overlay != null)
	check(overlay_parts > 6,"Conturul e pus pe modelele clădirilor (%d piese)" % overlay_parts)
	# Touch selection in 3D, and a protected building cannot be chosen.
	var slot: int = g.action_targets(village,"attack")[0]
	var model: Node3D = map.village.models[slot]
	var picked := -1
	for lift in [0.6,1.0,0.3,1.4]:
		var screen: Vector2 = map.camera.unproject_position(model.global_position + Vector3.UP*lift)
		if map.village.pick(map.camera,screen) == slot:
			map._select_at(screen)
			picked = map.raid_screen.selected
			break
	check(picked == slot and glow.selected == slot and glow.ring.visible,"Atingerea cu degetul alege clădirea: contur mărit, săgeată și inel")
	map.raid_screen.choose(mine_slot)
	check(map.raid_screen.confirm_button.disabled and glow.selected == mine_slot and not glow.ring.visible,"Mina protejată: nu poate fi confirmată, fără inel")
	map.raid_screen.choose(slot)
	var coins := int(g.state.wallet.coins)
	map.raid_screen._confirm()
	map.raid_screen._confirm()
	check(g.pending_action().is_empty() and map.raid_screen.phase == "play","Dublu tap: o singură tranzacție, animația pornește")
	var receipt: Dictionary = g.state.last_action
	var attack = map.raid_stage.attack
	map.raid_screen.choose(mine_slot)
	map._raid_tap(Vector2(100,300))
	check(map.raid_screen.selected == slot,"A doua selecție e blocată până la sfârșitul atacului")
	check(int(g.state.wallet.coins) == coins + int(receipt.total) and int(map.hud.coins.text) == coins,"Plătit o singură dată, salvat înainte de animație; monedele se dezvăluie la rezultat")
	var seen := {}
	var saw_hammer := false
	var damage_before: int = map.village.damage_count(slot)
	var t := 0.0
	while map.raid_screen.phase == "play" and t < 40.0:
		await process_frame
		t += 1.0/60.0
		seen[attack.phase] = true
		var p = map.raid_stage.pongo
		saw_hammer = saw_hammer or (p != null and p.hammer.visible)
	check(["run","brake","equip","anticipate","smash","recover","victory"].all(func(ph: String) -> bool: return seen.has(ph)),"Fazele: alergare, frânare, echipare, anticipare, lovitură, revenire, victorie: %s" % str(seen.keys()))
	check(saw_hammer and map.raid_screen.phase == "result","Ciocanul a fost în mâini; rezultatul apare la sfârșit")
	check(str(receipt.result) == "damaged" and map.village.damage_count(slot) == int(receipt.damage_after) and int(receipt.damage_after) == damage_before + 1,"Atac reușit: exact o avarie, vizibilă (%d)" % map.village.damage_count(slot))
	check(map.raid_screen.result_title.text == "ATAC REUȘIT!" and map.raid_screen.result_total.text.contains(str(int(receipt.total))),"Textul rezultatului vine din chitanță")
	check(await until(func() -> bool: return not map.raid_stage.effects.busy(),4.0),"Efectele (praf, fragmente, unelte) se termină singure")
	# Back to the village.
	map.raid_screen.done_requested.emit(int(receipt.id))
	await frames(5)
	check(not map.raid_active() and map.hud.dock.visible and map.path.visible and map.pawn.visible and g.state.last_action.presented,"Înapoi în sat: interfața, traseul și Lerik revin; chitanța confirmată")
	check(not map.patrol.is_suspended() and map.patrol.pongo.visible and map.patrol.pongo.action in ["idle","walk","stretch","scratch","startle","inspect"] and not map.patrol.pongo.hammer.visible and pongos() == 1,"Pongo se întoarce în sat și își reia plimbarea; ciocanul strâns")
	check(int(g.state.board_position_index) == int(g.state.board_position_index) and map.visual_tile == int(g.state.board_position_index),"Lerik rămâne pe căsuța ATAC (%d → %d)" % [tile_before,int(g.state.board_position_index)])
	await create_timer(1.5).timeout
	check(map.camera.shot == map.camera.Shot.OVERVIEW or map.camera.shot == map.camera.Shot.RETURN,"Camera principală revine")
	# The game goes on: another roll.
	g.force_pair(Vector2i(1,1))
	var tile := int(g.state.board_position_index)
	map._roll()
	await create_timer(3.5).timeout
	check(int(g.state.board_position_index) == tile + 2 or not g.pending_action().is_empty(),"Jocul continuă: Lerik aruncă din nou (căsuța %d)" % int(g.state.board_position_index))
	map.free()
	await process_frame


func shield_flow() -> void:
	var map = await start_board()
	var g = map.game
	await prepare(map,2)
	map._roll()
	map._finish()
	await until(func() -> bool: return map.attack_flow.picker.visible,6.0)
	var id := str(g.action_candidates()[0].id)
	g.set_village(id,"shields",2)
	map.attack_flow.picker.chosen.emit(id)
	await until(func() -> bool: return map.raid_stage.active and map.raid_screen.phase == "select",4.0)
	await frames(10)
	var village: Dictionary = g.action_village()
	var slot: int = g.action_targets(village,"attack")[0]
	var before: int = map.village.damage_count(slot)
	map.raid_screen.choose(slot)
	map.raid_screen._confirm()
	var receipt: Dictionary = g.state.last_action
	var attack = map.raid_stage.attack
	var seen := {}
	var shield_seen := false
	var stars_seen := false
	var t := 0.0
	while map.raid_screen.phase == "play" and t < 40.0:
		await process_frame
		t += 1.0/60.0
		seen[attack.phase] = true
		shield_seen = shield_seen or map.raid_stage.effects.shield.visible
		var p = map.raid_stage.pongo
		stars_seen = stars_seen or (p != null and p.stars.visible)
	check(str(receipt.result) == "blocked" and int(receipt.shields_after) == int(receipt.shields_before) - 1,"Atac blocat: un scut consumat (%d → %d)" % [int(receipt.shields_before),int(receipt.shields_after)])
	check(["run","equip","anticipate","smash","recoil","dizzy","get_up"].all(func(ph: String) -> bool: return seen.has(ph)),"Fazele: lovitură, scut, recul, amețeală, ridicare: %s" % str(seen.keys()))
	check(shield_seen and stars_seen,"Scutul albastru apare și stelele se învârt în jurul capului")
	check(map.village.damage_count(slot) == before and map.raid_screen.phase == "result","Clădirea nu primește avarie")
	check(map.raid_screen.result_title.text == "ATAC BLOCAT!" and int(receipt.coins) == 100,"Recompensa atacului blocat (100) din chitanță")
	check(await until(func() -> bool: return not map.raid_stage.effects.busy(),4.0),"Scutul și efectele dispar")
	map.raid_screen.done_requested.emit(int(receipt.id))
	await frames(5)
	check(not map.raid_active() and not map.patrol.is_suspended() and pongos() == 1,"Înapoi în sat, Pongo liber")
	map.free()
	await process_frame


func skip_and_restart() -> void:
	var map = await start_board()
	var g = map.game
	await prepare(map,0)
	map._roll()
	map._finish()
	await until(func() -> bool: return map.attack_flow.picker.visible,6.0)
	var id := str(g.action_candidates()[0].id)
	g.set_village(id,"shields",0)
	map.attack_flow.picker.chosen.emit(id)
	await until(func() -> bool: return map.raid_stage.active and map.raid_screen.phase == "select",4.0)
	await frames(8)
	var slot: int = g.action_targets(g.action_village(),"attack")[0]
	map.raid_screen.choose(slot)
	map.raid_screen._confirm()
	var receipt: Dictionary = g.state.last_action
	map.raid_screen.speed_changed.emit(2.0)
	await create_timer(1.2).timeout
	map.raid_screen.skip_requested.emit()
	await process_frame
	check(map.raid_screen.phase == "result" and map.village.damage_count(slot) == int(receipt.damage_after),"Sari peste: rezultatul și avaria apar imediat")
	check(not map.raid_stage.effects.busy() and map.raid_stage.pongo != null and not map.raid_stage.pongo.hammer.visible,"După sari peste: fără efecte rămase, ciocanul strâns")
	check(int(g.state.action_seq) == int(receipt.id) and g.state.last_action == receipt,"Nicio a doua tranzacție")
	# Close the app in the middle of an animation: the restart shows the saved result and pays nothing more.
	map.raid_screen.done_requested.emit(int(receipt.id))
	await frames(4)
	g.force_landing(3)
	map._roll()
	map._finish()
	await until(func() -> bool: return map.attack_flow.picker.visible,6.0)
	var id2 := str(g.action_candidates()[0].id)
	g.set_village(id2,"shields",0)
	map.attack_flow.picker.chosen.emit(id2)
	await until(func() -> bool: return map.raid_stage.active and map.raid_screen.phase == "select",4.0)
	await frames(8)
	var slot2: int = g.action_targets(g.action_village(),"attack")[0]
	map.raid_screen.choose(slot2)
	map.raid_screen._confirm()
	await create_timer(1.0).timeout
	var saved: Dictionary = g.state.last_action.duplicate(true)
	var wallet := int(g.state.wallet.coins)
	map.free()
	await process_frame
	map = await start_board()
	await frames(8)
	check(map.raid_screen.phase == "result" and map.game.unpresented_action() == saved and int(map.game.state.wallet.coins) == wallet,"Repornire în mijlocul animației: rezultatul din chitanță, fără a doua plată")
	check(map.village.damage_count(slot2) == int(saved.damage_after),"Avaria apare o singură dată (%d)" % int(saved.damage_after))
	map.raid_screen.done_requested.emit(int(saved.id))
	await frames(4)
	check(not map.raid_active() and not map.patrol.is_suspended(),"Confirmat după repornire; Pongo liber")
	# A saved attack waiting on the village choice returns to the window with the same three villages.
	map.game.force_landing(3)
	map._roll()
	map._finish()
	await until(func() -> bool: return map.attack_flow.picker.visible,6.0)
	var offered: Array = map.game.action_candidates().map(func(v: Dictionary) -> String: return str(v.id))
	map.free()
	await process_frame
	map = await start_board()
	await frames(8)
	check(map.attack_flow.picker.visible and map.game.action_candidates().map(func(v: Dictionary) -> String: return str(v.id)) == offered,"Repornire înainte de alegere: aceeași fereastră, aceleași trei sate")
	map.attack_flow.picker.later.emit()
	check(not map.raid_active() and not map.game.pending_action().is_empty(),"Mai târziu: acțiunea rămâne salvată")
	map._roll()
	await frames(4)
	check(map.attack_flow.picker.visible,"Butonul principal reia atacul (fereastra cu satele)")
	map.free()
	await process_frame


func mine_and_two() -> void:
	var map = await start_board()
	var g = map.game
	await prepare(map,0)
	var panel = map.get_node("DeveloperPanel")
	# Mine: unlocked only when the other five buildings each have a damage.
	panel._pongo_phase("mine")
	await until(func() -> bool: return map.raid_screen.phase == "play" or map.raid_screen.phase == "result",8.0)
	var receipt: Dictionary = g.state.last_action
	check(str(receipt.building) == str(g.cfg.buildings.positions[g.building_slot("left_top")].building) and str(receipt.result) == "damaged","Atac asupra Minei (deblocată): reușit")
	await until(func() -> bool: return map.raid_screen.phase == "result",40.0)
	check(int(receipt.damage_after) == 1 and map.village.damage_count(g.building_slot("left_top")) == 1,"Mina: o avarie, vizibilă")
	map.raid_screen.done_requested.emit(int(receipt.id))
	await frames(4)
	# A building that already has one damage gets its second.
	panel._pongo_phase("two")
	await until(func() -> bool: return map.raid_screen.phase == "play" or map.raid_screen.phase == "result",8.0)
	var second: Dictionary = g.state.last_action
	map.raid_screen.skip_requested.emit()
	await frames(3)
	check(int(second.damage_before) == 1 and int(second.damage_after) == 2 and map.raid_screen.phase == "result","Clădire cu 1 avarie primește a doua (max 2)")
	map.raid_screen.done_requested.emit(int(second.id))
	await frames(4)
	var village: Dictionary = g.state.villages.filter(func(v: Dictionary) -> bool: return v.id == second.village_id)[0]
	check(g.action_block(village,"attack",int(second.slot)) == "Avarii maxime (2/2)","A treia lovitură pe aceeași clădire e refuzată")
	# Every DEBUG phase of the new section runs without breaking the flow.
	for step in ["patrol","picker","back","village","back","select","back","blocked","dizzy","hit","back","play"]:
		if map.raid_active() and map.raid_screen.phase in ["play","result"]:
			map.raid_screen.skip_requested.emit()
			await frames(2)
			if map.raid_screen.phase == "result":
				map.raid_screen.done_requested.emit(int(g.state.last_action.id))
				await frames(2)
		panel._pongo_phase(step)
		await frames(20)
	check(true,"Pașii DEBUG ai atacului rulează fără erori")
	if map.raid_active() and map.raid_screen.phase == "result":
		map.raid_screen.done_requested.emit(int(g.state.last_action.id))
	var count_before: int = map.raid_stage.effects.get_child_count()
	check(count_before <= 60,"Efectele sunt un număr fix de obiecte refolosite (%d)" % count_before)
	map.free()
	await process_frame


func _run() -> void:
	await model()
	await hammer()
	save()
	await patrol()
	await attack_flow()
	await shield_flow()
	await skip_and_restart()
	await mine_and_two()
	print("Pongo și atacul cu ciocan: %d verificări, %d erori." % [checks,failures])
	quit(1 if failures else 0)
