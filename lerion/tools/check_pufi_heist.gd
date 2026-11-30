extends SceneTree
## Etapa 4.7.3 · Pufi's heist: the slot rules, the save (three offered villages, the choice, the spin
## saved before any animation, one payment), the whole sequence on the real board (selection,
## departure, enemy village, castle entry, slot, result, exit, return, Lerik goes on), restarts in the
## middle, the DEBUG phases, and the attack left as it was.
## XDG_DATA_HOME=$(mktemp -d) godot --headless --fixed-fps 60 --script tools/check_pufi_heist.gd
const BOARD := preload("res://scenes/board.tscn")
const Profile := preload("res://scripts/developer/dev_profile.gd")
const Raids := preload("res://scripts/economy/raid_service.gd")
const Save := preload("res://scripts/board/board_save.gd")
const ECONOMY := preload("res://assets/board/economy.tres")
const T := 1_800_000_000

var checks := 0
var failures := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)


func fresh() -> Profile:
	var g := Profile.new()
	g.reset_profile(true)
	g.set_energy(100)
	return g


func pufis() -> int:
	var count := 0
	for node in root.find_children("*","Node3D",true,false):
		count += int(node.get_script() == load("res://scripts/characters/pufi_character.gd"))
	return count


# ---- A · slot rules ------------------------------------------------------------------------------

func rules() -> void:
	check(Raids.symbols() == ["coin","sack","bar"],"Doar trei simboluri: MONEDĂ, SAC, LINGOU")
	var ev := 0.0
	for item: Dictionary in Raids.heist_outcomes():
		ev += float(item.coins)*Raids.heist_probability(str(item.id))
	check(absf(ev - 540.0) < 1.0,"Valoarea așteptată la x1 ≈ 540 (jaful 4.7: ~550) · %.0f" % ev)
	var rng := RandomNumberGenerator.new()
	rng.seed = 473
	var shapes_ok := true
	for item: Dictionary in Raids.heist_outcomes():
		for i in range(300):
			var reels: Array = Raids.reels_for(str(item.id),rng)
			var distinct := {}
			for sym: Variant in reels:
				distinct[sym] = true
			var want: int = {"three":1,"pair":2,"none":3}[str(item.pattern)]
			shapes_ok = shapes_ok and reels.size() == 3 and distinct.size() == want and Raids.outcome_of(reels) == str(item.id)
	check(shapes_ok,"Tamburii arată exact categoria: 3 la fel / pereche / toate diferite")
	check(Raids.reels_for("jackpot",rng) == ["bar","bar","bar"] and Raids.reels_for("big",rng) == ["sack","sack","sack"] and Raids.reels_for("medium",rng) == ["coin","coin","coin"],"Jackpot = 3 lingouri, mare = 3 saci, mediu = 3 monede")


# ---- B · save transactions -------------------------------------------------------------------------

func save() -> void:
	for tile in [8,18,26]:
		var g := fresh()
		var roll: Dictionary = g.prepare_action("heist",2,tile)
		var pending: Dictionary = g.pending_action()
		check(not roll.is_empty() and int(g.state.board_position_index) == tile and str(pending.kind) == "heist","Căsuța JAF %d deschide un jaf" % tile)
		var offer: Array = g.heist_candidates()
		var ids := {}
		for v: Dictionary in offer:
			ids[v.id] = int(v.coins) > 0
		check(offer.size() == 3 and ids.size() == 3 and ids.values().all(func(ok: bool) -> bool: return ok),"Trei sate fictive diferite, cu monede")
		check(not g.heist_chosen() and g.heist_spin().is_empty(),"Nimic ales, nimic tras")
		check(g.roll(-1,1).is_empty(),"Nicio aruncare nouă cât jaful așteaptă")
	var g := fresh()
	g.state.levels[g.building_slot("right_bottom")] = 3
	g._commit(g.state)
	g.prepare_action("heist",5)
	var offer: Array = g.heist_candidates()
	var energy := int(g.state.energy)
	var coins := int(g.state.wallet.coins)
	check(not g.choose_heist_village("fv_inexistent"),"Un sat din afara ofertei este refuzat")
	var target: Dictionary = offer[1]
	check(g.choose_heist_village(str(target.id)) and g.heist_chosen() and str(g.pending_action().village_id) == str(target.id),"Alegerea satului este salvată")
	var copy := Profile.new()
	check(copy.pending_action() == g.pending_action() and copy.heist_candidates().size() == 3,"După repornire: aceleași trei sate și aceeași alegere")
	g.force_heist("big")
	var spin: Dictionary = g.spin_heist()
	check(str(spin.outcome) == "big" and spin.reels == ["sack","sack","sack"] and int(spin.base) == Raids.heist_coins("big",5),"Tragerea: rezultatul și tamburii stabiliți înainte de animație")
	check(int(g.state.wallet.coins) == coins and int(g.state.energy) == energy,"Tragerea nu plătește și nu consumă energie")
	g.force_heist("jackpot")
	check(g.spin_heist() == spin and Profile.new().pending_action().spin == spin,"A doua tragere / repornirea: același rezultat, fără reruncare")
	check(not g.choose_heist_village(str(offer[0].id)),"După tragere, satul nu se mai schimbă")
	var village_coins := int(Raids.find_village(g.state,str(target.id)).coins)
	var paid: Dictionary = g.resolve_heist(T)
	var stolen := mini(Raids.heist_coins("big",5),village_coins)
	var inn := ECONOMY.inn_percent(3)
	check(int(paid.stolen) == stolen and int(paid.inn_bonus) == Raids.inn_bonus(stolen,3) and int(paid.total) == stolen + int(paid.inn_bonus),"Plata: furat min(bază x5, vistierie) + Han %d%% o singură dată" % inn)
	check(int(g.state.wallet.coins) == coins + int(paid.total) and int(Raids.find_village(g.state,str(target.id)).coins) == village_coins - stolen,"Portofelul crește cu totalul; satul pierde doar ce s-a furat")
	check(paid.reels == ["sack","sack","sack"] and str(paid.result) == "big" and str(paid.building) == "Castelul" and g.pending_action().is_empty(),"Chitanța păstrează tamburii; acțiunea se închide")
	check(g.resolve_heist(T).is_empty() and int(g.state.wallet.coins) == coins + int(paid.total),"Nicio a doua plată pentru același jaf")
	check(g.unpresented_action() == paid and g.acknowledge_action(int(paid.id)) and g.unpresented_action().is_empty(),"Prezentarea se confirmă o dată")
	# Every category, through the real transactions.
	for id: String in ["jackpot","big","medium","small","none"]:
		var c := fresh()
		c.prepare_action("heist",1)
		c.set_village(str(c.pending_action().village_id),"coins",50000)
		c.force_heist(id)
		var s: Dictionary = c.spin_heist()
		var r: Dictionary = c.resolve_heist(T)
		check(str(r.result) == id and Raids.outcome_of(r.reels) == id and int(r.stolen) == Raids.heist_coins(id,1),"Categoria %s: tamburi %s, %d monede" % [id,str(s.reels),int(r.stolen)])
	# Victim limit.
	var poor := fresh()
	poor.prepare_action("heist",10)
	poor.set_village(str(poor.pending_action().village_id),"coins",900)
	poor.force_heist("jackpot")
	poor.spin_heist()
	var rp: Dictionary = poor.resolve_heist(T)
	check(int(rp.stolen) == 900 and int(rp.base) == Raids.heist_coins("jackpot",10),"Plafonul: se fură cel mult cât are satul (900 din 15000)")
	# Older v11 pending heist (saved before 4.7.3: no candidates).
	var old := fresh()
	old.prepare_action("heist",1)
	old.state.pending_action.erase("candidates")
	old.state.pending_action.erase("chosen")
	check(old.heist_chosen() and old.heist_candidates().size() == 1 and old._valid_raids(old.state),"Salvare veche (fără oferte): satul salvat e cel ales, validă")
	var bad := old.state.duplicate(true)
	bad.pending_action.spin = {"outcome":"jackpot","reels":["bar","coin","bar"],"base":1500}
	check(not old._valid_raids(bad),"Un rezultat salvat incoerent (tamburi ≠ categorie) este respins")


# ---- C · the whole sequence on the board -----------------------------------------------------------

func wait_phase(map: Node, name: String, limit := 20.0) -> bool:
	var t := 0.0
	while map.heist.phase_name() != name and t < limit:
		await process_frame
		t += 1.0/60.0
	return map.heist.phase_name() == name


func board() -> void:
	fresh()  # no heist left from the save tests
	var map = BOARD.instantiate()
	map.save_prefix = Profile.PREFIX
	root.add_child(map)
	await process_frame
	var g = map.game
	g.reset_profile(true)
	g.set_energy(50)
	map.get_node("DeveloperPanel").sync_map()
	await process_frame
	check(pufis() == 1,"Un singur Pufi în joc")
	g.force_heist("medium")
	g.force_pair(Vector2i(3,5))
	var energy_before := int(g.state.energy)
	map._roll()
	check(await wait_phase(map,"TARGET_SELECTION",12.0),"Aterizare pe JAF (8): fereastra adversarilor")
	var pawn_at: Vector3 = map.pawn.global_position
	var tile := int(g.state.board_position_index)
	check(map.heist.picker.visible and map.heist.picker.cards.size() == 3 and map.heist.picker.title.text == "ALEGE SATUL PE CARE VREI SĂ-L JEFUIEȘTI","Trei adversari, titlul cerut")
	check(int(g.state.energy) == energy_before - 1,"Doar aruncarea a costat energie")
	var roll_count := int(g.state.get("rolls",0))
	map._roll()
	check(int(g.state.get("rolls",0)) == roll_count and map.raid_active(),"În timpul jafului nu se poate arunca")
	var chosen_id := str(g.heist_candidates()[2].id)
	map.heist.picker.chosen.emit(chosen_id)
	await process_frame
	check(not map.heist.picker.visible and g.heist_chosen() and str(g.pending_action().village_id) == chosen_id and map.heist.phase_name() == "PLAYER_VILLAGE_DEPARTURE","Alegerea: fereastra se închide, satul salvat, Pufi pleacă")
	check(not map.pufi_flight.is_running() and map.heist.flying,"Zborul ambiental oprit controlat, Pufi zboară spre ieșire")
	check(await wait_phase(map,"OPPONENT_VILLAGE_APPROACH"),"Satul adversarului")
	await process_frame
	var enemy: Node3D = map.heist.village_scene
	check(enemy != null and enemy.camera.current and enemy.target.id == chosen_id and enemy.buildings.models.size() == 6,"Sat advers construit din modelele jocului, cu propria cameră")
	check(await wait_phase(map,"CASTLE_ENTRY"),"Pufi se îndreaptă spre poarta castelului")
	var gate_distance := INF
	while map.heist.phase_name() == "CASTLE_ENTRY":
		gate_distance = minf(gate_distance,map.heist.pufi.bank_pivot.global_position.distance_to(enemy.gate()))
		await process_frame
	check(gate_distance < 0.8,"Intră prin poartă (trece la %.2f m de ea)" % gate_distance)
	check(map.heist.phase_name() == "SLOT_READY" and map.heist.slot.visible,"Interiorul castelului: minijocul")
	check(map.heist.slot.pufi == map.pufi_flight.pufi and map.heist.slot.world.is_ancestor_of(map.pufi_flight.pufi) and pufis() == 1,"Același Pufi, împrumutat camerei slotului")
	await create_timer(1.6).timeout
	check(not map.heist.slot.button.disabled,"Butonul «Trage de manetă!» activ")
	var coins := int(g.state.wallet.coins)
	map.heist.slot._on_button()
	check(not g.heist_spin().is_empty() and int(g.state.wallet.coins) == coins,"Rezultatul salvat la tragere, înainte de animație; nimic plătit încă")
	var knob_moved := false
	var hand_gap := INF
	while map.heist.phase_name() == "SLOT_SPINNING":
		knob_moved = knob_moved or map.heist.slot.pull > 0.5
		if map.heist.slot.holding:
			hand_gap = minf(hand_gap,map.heist.slot.to_image(map.heist.slot.pufi.hand_position(-1)).distance_to(map.heist.slot.knob_centre()))
		await process_frame
	check(knob_moved and hand_gap < 12.0,"Pufi trage maneta (mâna la %.0f px de bilă)" % hand_gap)
	var symbols: Array = []
	for reel in map.heist.slot.reels:
		symbols.append(str(reel.strip[posmod(roundi(reel.pos),reel.strip.size())]))
	check(map.heist.phase_name() == "SLOT_RESULT" and symbols == ["coin","coin","coin"],"Tamburii se opresc pe simbolurile salvate: %s" % str(symbols))
	var paid: Dictionary = g.state.last_action
	check(str(paid.result) == "medium" and int(g.state.wallet.coins) == coins + int(paid.total) and g.pending_action().is_empty(),"Plătit o dată, la finalul minijocului")
	check(map.heist.slot.summary.text.contains("TOTAL CÂȘTIGAT: %d" % int(paid.total)),"Rezultatul afișat din chitanță")
	map.heist.slot._on_button()
	check(await wait_phase(map,"CASTLE_EXIT"),"Pufi iese din castel")
	check(map.heist.sack != null and pufis() == 1 and not map.heist.slot.visible,"Cu prada; slotul închis; tot un singur Pufi")
	check(await wait_phase(map,"RETURN_FLIGHT"),"Întoarcerea în satul nostru")
	check(map.heist.village_scene == null and map.camera.current,"Satul advers eliberat, camera noastră revine")
	check(await wait_phase(map,"IDLE",10.0),"Jaful se încheie")
	await process_frame
	check(map.pufi_flight.is_running() and map.pufi_flight.pufi.get_parent() == map and map.pufi_flight.pufi.in_flight_pose(),"Pufi reia zborul ambiental în jurul castelului")
	check(map.pawn.global_position.distance_to(pawn_at) < 0.01 and int(g.state.board_position_index) == tile,"Lerik în aceeași poziție")
	check(not map.raid_active() and map.hud.dock.visible and g.unpresented_action().is_empty() and int(g.state.wallet.coins) == coins + int(paid.total),"Interfața revine, chitanța confirmată, fără plată în plus")
	g.force_pair(Vector2i(1,1))
	map._roll()
	await create_timer(3.5).timeout
	check(int(g.state.board_position_index) == tile + 2,"Lerik continuă să joace (căsuța %d)" % int(g.state.board_position_index))
	# The attack is left exactly as before (its own screen).
	await create_timer(0.5).timeout
	if map.raid_active():
		await create_timer(2.0).timeout
	g.prepare_action("attack",1)
	g.choose_action_village(str(g.action_candidates()[0].id))
	map.open_raid()
	check(map.raid_screen.kind == "attack" and map.raid_stage.active and not map.heist.active(),"ATAC: ecranul lui (Pongo, din 4.7.4), nu jaful")
	map.raid_screen.later_requested.emit()
	g.cancel_action()
	# Restart after the pull (spin saved, not paid): the same reels, paid once.
	g.prepare_action("heist",2)
	g.choose_heist_village(str(g.heist_candidates()[0].id))
	g.force_heist("jackpot")
	var saved_spin: Dictionary = g.spin_heist()
	var wallet := int(g.state.wallet.coins)
	map.free()
	await process_frame
	map = BOARD.instantiate()
	map.save_prefix = Profile.PREFIX
	root.add_child(map)
	check(await wait_phase(map,"SLOT_RESULT",20.0),"Repornire după tragere: interiorul se redeschide și arată tragerea salvată")
	g = map.game
	check(g.state.last_action.reels == saved_spin.reels and int(g.state.wallet.coins) == wallet + int(g.state.last_action.total),"…aceiași tamburi, plătit o singură dată")
	map.heist.slot._on_button()
	await wait_phase(map,"IDLE",15.0)
	# Restart after the payment, before the end: the saved result, no new payment.
	g.prepare_action("heist",1)
	g.choose_heist_village(str(g.heist_candidates()[0].id))
	g.spin_heist()
	var done: Dictionary = g.resolve_heist()
	wallet = int(g.state.wallet.coins)
	map.free()
	await process_frame
	map = BOARD.instantiate()
	map.save_prefix = Profile.PREFIX
	root.add_child(map)
	await process_frame
	await process_frame
	check(map.heist.phase_name() == "SLOT_RESULT" and map.heist.slot.summary.text.contains(str(int(done.total))) and int(map.game.state.wallet.coins) == wallet,"Repornire după plată: rezultatul din chitanță, fără a doua plată")
	map.heist.slot._on_button()
	check(await wait_phase(map,"IDLE",15.0) and map.game.unpresented_action().is_empty(),"Confirmat după repornire")
	# DEBUG phases.
	var panel = map.get_node("DeveloperPanel")
	check(panel.has_method("_heist_phase"),"Meniul DEBUG are fazele jafului")
	panel._heist_phase("slot")
	var waited := 0
	while not map.heist.slot.visible and waited < 300:
		await process_frame
		waited += 1
	check(map.heist.phase_name() == "SLOT_READY" and map.heist.slot.visible and map.heist.slot.pufi != null,"DEBUG: direct în interior (după tranziție)")
	map.heist._abort("Test")
	check(not map.heist.active() and map.pufi_flight.is_running() and not map.game.pending_action().is_empty(),"Ieșire de siguranță: înapoi pe tablă, jaful rămâne salvat")
	map.game.cancel_action()
	check(int(map.game.state.version) == Save.VERSION,"Salvare v%d" % Save.VERSION)
	map.free()
	await process_frame


func _run() -> void:
	rules()
	save()
	await board()
	print("Jaful lui Pufi: %d verificări, %d erori." % [checks,failures])
	quit(1 if failures else 0)
