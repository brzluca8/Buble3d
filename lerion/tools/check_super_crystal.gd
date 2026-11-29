extends SceneTree
## Etapa 4.6 · Super Crystal charged by MAGIC only, three wheels (Blue 50, Green 100, Purple 200),
## five chests (money, wood, silver, gold, legendary), album data, save v10 and the scene flow.
## The roll-count charge and the single v1 wheel of Etapele 3.0–4.5 were retired by this stage.
## XDG_DATA_HOME=$(mktemp -d) godot --headless --fixed-fps 60 --script tools/check_super_crystal.gd
const Scene := preload("res://scenes/board.tscn")
const Save := preload("res://scripts/board/board_save.gd")
const Crystal := preload("res://scripts/crystal/super_crystal_service.gd")
const Cards := preload("res://scripts/economy/card_service.gd")
const Wheel := preload("res://scripts/crystal/magic_wheel.gd")
const WheelScreen := preload("res://scripts/crystal/wheel_screen.gd")
const Energy := preload("res://scripts/economy/energy_service.gd")
const ECONOMY := preload("res://assets/board/economy.tres")
const Profile := preload("res://scripts/developer/dev_profile.gd")
const T := 1800000000
## Configured (initial balance) weights, in percent.
const EXPECTED := {
	"blue": {"energy":30,"build":25,"money":20,"wood":15,"silver":10},
	"green": {"money":20,"wood":10,"silver":25,"gold":10,"energy":20,"shields":15},
	"purple": {"silver":35,"gold":35,"legendary":10,"energy_80":12,"energy_160":8}}
var prefix := "user://super46_%d_%d" % [OS.get_process_id(),Time.get_ticks_usec()]
var failures := 0
var checks := 0
var counter := 0


class TestSave extends "res://scripts/board/board_save.gd":
	var forced := {}
	var pair := Vector2i(1,1)
	var fail_write := false
	func _draw_prize(wheel_id: String) -> Dictionary:
		return forced if not forced.is_empty() else super(wheel_id)
	func _draw_faces() -> Vector2i:
		return pair
	func _commit(next: Dictionary) -> bool:
		if fail_write:
			error = "Scriere eșuată (test)"
			return false
		return super(next)


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		push_error(description)
		failures += 1


func fresh() -> TestSave:
	counter += 1
	var g := TestSave.new("%s_%d" % [prefix,counter],T)
	g.state.clock_mark = 0
	return g


func clean(g: RefCounted) -> void:
	for slot in range(2):
		DirAccess.remove_absolute(g._path(slot))


func files(g: RefCounted) -> Array:
	var out := []
	for slot in range(2):
		out.append(FileAccess.get_sha256(g._path(slot)) if FileAccess.file_exists(g._path(slot)) else "")
	return out


func spin(g: TestSave, wheel: String, category := "", option := -1) -> Dictionary:
	g.busy = false
	g.forced = {} if category.is_empty() else {"category":category,"option":option if option >= 0 else (0 if not Crystal.options(Crystal.category(wheel,category)).is_empty() else -1)}
	var receipt := g.spin_wheel(T,wheel)
	if not receipt.is_empty():
		g.acknowledge_spin(int(receipt.id))
	return receipt


# ---- Configuration and odds -----------------------------------------------------------------------

func config_and_odds() -> void:
	check(Crystal.magic_cap() == 200,"Plafon MAGIE 200")
	check(Crystal.cost("blue") == 50 and Crystal.cost("green") == 100 and Crystal.cost("purple") == 200,"Costuri 50 / 100 / 200")
	for id: String in EXPECTED:
		check(Crystal.total_weight(id) == 100,"Roata %s: ponderi totale 100%%" % id)
		check(Crystal.categories(id).size() == EXPECTED[id].size(),"Roata %s: %d categorii" % [id,EXPECTED[id].size()])
		var sum := 0.0
		for category: String in EXPECTED[id]:
			check(is_equal_approx(Crystal.probability(id,category),EXPECTED[id][category]/100.0),"%s/%s = %d%%" % [id,category,EXPECTED[id][category]])
			sum += Crystal.probability(id,category)
			var item := Crystal.category(id,category)
			var inner := 0.0
			for i in range(Crystal.options(item).size()):
				inner += Crystal.option_probability(id,category,i)
				check(int(Crystal.options(item)[i].weight) > 0,"Opțiune validă %s/%s/%d" % [id,category,i])
			if not Crystal.options(item).is_empty():
				check(is_equal_approx(inner,Crystal.probability(id,category)),"Subpremiile %s/%s însumează categoria" % [id,category])
		check(is_equal_approx(sum,1.0),"Roata %s însumează 100%%" % id)
	check(Crystal.options(Crystal.category("blue","energy")).map(func(o: Dictionary) -> int: return int(o.amount)) == [10,20,30],"Albastră: energie 10/20/30")
	check(Crystal.options(Crystal.category("blue","energy")).map(func(o: Dictionary) -> int: return int(o.weight)) == [50,35,15],"Albastră: ponderi interne 50/35/15")
	check(Crystal.options(Crystal.category("blue","build")).map(func(o: Dictionary) -> int: return int(o.weight)) == [40,40,20],"Albastră: construcție 40/40/20")
	check(Crystal.options(Crystal.category("green","energy")).map(func(o: Dictionary) -> int: return int(o.amount)) == [30,45,60],"Verde: energie 30/45/60")
	check(Crystal.options(Crystal.category("blue","money")).map(func(o: Dictionary) -> int: return int(o.coins)) == [500,1000,1500],"Bani Albastră 500/1000/1500")
	check(Crystal.options(Crystal.category("green","money")).map(func(o: Dictionary) -> int: return int(o.coins)) == [1500,2500,3500],"Bani Verde 1500/2500/3500")
	# Reproducible statistical sample (fixed seed), tolerance ±0.6 percentage points over 120 000 draws.
	for id: String in EXPECTED:
		var rng := RandomNumberGenerator.new()
		rng.seed = 4600
		var counts := {}
		var options := {}
		var draws := 120000
		for i in range(draws):
			var pick := Crystal.draw(rng,id)
			counts[pick.category] = int(counts.get(pick.category,0)) + 1
			var key := "%s/%d" % [pick.category,int(pick.option)]
			options[key] = int(options.get(key,0)) + 1
		for category: String in EXPECTED[id]:
			var observed := 100.0*int(counts.get(category,0))/draws
			check(absf(observed - EXPECTED[id][category]) < 0.6,"Eșantion %s/%s: %.2f%% ≈ %d%% (±0,6)" % [id,category,observed,EXPECTED[id][category]])
		for category: String in EXPECTED[id]:
			var item := Crystal.category(id,category)
			for i in range(Crystal.options(item).size()):
				var observed := 100.0*int(options.get("%s/%d" % [category,i],0))/draws
				var expected := 100.0*Crystal.option_probability(id,category,i)
				check(absf(observed - expected) < 0.6,"Subpremiu %s/%s/%d: %.2f%% ≈ %.2f%%" % [id,category,i,observed,expected])
	var rng := RandomNumberGenerator.new()
	check(Crystal.draw(rng,"purple","legendary").category == "legendary" and Crystal.draw(rng,"blue","inexistent").category in EXPECTED.blue,"Forțare numai pentru categorii existente")


func wheel_geometry() -> void:
	for id: String in EXPECTED:
		var wheel := Wheel.new()
		wheel.wheel_id = id
		wheel.size = Vector2(560,560)
		root.add_child(wheel)
		var total := 0.0
		for i in range(Crystal.categories(id).size()):
			var share: float = wheel.spans[i]/TAU
			check(is_equal_approx(share,Crystal.probability(id,Crystal.categories(id)[i].id)),"%s: felia %d proporțională cu șansa" % [id,i])
			total += wheel.spans[i]
		check(is_equal_approx(total,TAU),"%s: feliile acoperă roata" % id)
		var rng := RandomNumberGenerator.new()
		rng.seed = 46
		for i in range(Crystal.categories(id).size()):
			for k in range(60):
				var start := rng.randf_range(-40.0,40.0)
				var end: float = wheel.rotation_for(i,start,5,rng.randf())
				check(wheel.slice_under_pointer(end) == i and end >= start + TAU*5 - 0.0001,"%s: indicatorul pe categoria %d" % [id,i])
		wheel.free()


# ---- MAGIC, thresholds, cap, charging -----------------------------------------------------------

func magic_rules() -> void:
	var tiers := {0:"dim",49:"dim",50:"blue",99:"blue",100:"green",199:"green",200:"purple"}
	for points: int in tiers:
		check(Crystal.tier(points).id == tiers[points],"Prag %d → %s" % [points,tiers[points]])
	var g := fresh()
	var wheels := {49:[],50:["blue"],99:["blue"],100:["blue","green"],125:["blue","green"],199:["blue","green"],200:["blue","green","purple"]}
	for points: int in wheels:
		g.state.wallet.magic_points = points
		check(Array(Crystal.available(g.state)) == wheels[points],"La %d MAGIE: %s" % [points,str(wheels[points])])
	# Only the MAGIC tiles charge the crystal; a roll alone adds nothing.
	g.state.wallet.magic_points = 0
	var charge_before := int(g.state.crystal_charge)
	for target in [1,2,3,4,7,8,13]:
		g.busy = false
		g.state.energy = 100
		g.state.board_position_index = 0
		g.state.pending_action = {}  # Etapa 4.7: no pending ATAC / JAF between cases
		var steps: int = target
		g.pair = Vector2i(maxi(1,steps - 6),steps - maxi(1,steps - 6))
		g.roll(T)
	check(g.state.wallet.magic_points == 0 and int(g.state.crystal_charge) == charge_before,"Aruncări fără MAGIE: cristalul nu se încarcă")
	var lab: int = g.building_slot("right_mid")
	for level in range(6):
		g.state.levels[lab] = level
		g.state.wallet.magic_points = 0
		g.busy = false
		g.state.board_position_index = 0
		g.state.pending_action = {}  # Etapa 4.7: no pending ATAC / JAF between cases
		g.pair = Vector2i(2,3)
		var fragments := int(g.state.wallet.fragments)
		var receipt := g.roll(T,1)
		check(receipt.landing.amount == [10,12,14,16,18,20][level] and g.state.wallet.magic_points == [10,12,14,16,18,20][level] and g.state.wallet.fragments == fragments,"Laborator %d: +%d MAGIE, fără cristale rare" % [level,[10,12,14,16,18,20][level]])
	# Cap 200: only what fits is added, and the receipt says so.
	g.state.levels[lab] = 0
	g.state.wallet.magic_points = 195
	g.busy = false
	g.state.board_position_index = 0
	g.state.pending_action = {}  # Etapa 4.7: no pending ATAC / JAF between cases
	var capped := g.roll(T,5)
	check(g.state.wallet.magic_points == 200 and capped.landing.amount == 5 and capped.landing.requested == 50,"Plafon: 195 + 50 → 200, chitanța arată +5 din 50")
	g.busy = false
	g.state.board_position_index = 0
	g.state.pending_action = {}  # Etapa 4.7: no pending ATAC / JAF between cases
	var full := g.roll(T,1)
	check(g.state.wallet.magic_points == 200 and full.landing.amount == 0,"La 200: +0, fără sold ascuns")
	clean(g)


func spins() -> void:
	# Cost and remainder.
	for case: Array in [[100,"blue",50],[150,"green",50],[200,"purple",0],[125,"blue",75],[125,"green",25]]:
		var g := fresh()
		g.state.wallet.magic_points = case[0]
		var receipt := spin(g,case[1],"wood" if case[1] != "purple" else "silver")
		check(receipt.cost == Crystal.cost(case[1]) and g.state.wallet.magic_points == case[2] and receipt.magic_before == case[0] and receipt.magic_after == case[2],"%d − %s = %d" % case)
		clean(g)
	var g := fresh()
	g.state.wallet.magic_points = 125
	var before: Dictionary = g.state.duplicate(true)
	var files_before := files(g)
	check(g.spin_wheel(T,"purple").is_empty() and g.state == before and g.last_refusal.contains("200") and files(g) == files_before,"La 125: Mov blocată, nimic consumat")
	check(g.spin_wheel(T,"").is_empty() and g.last_refusal == "Alege o roată.","Fără roată aleasă: refuz")
	# At 200 nothing is forced: the cheaper wheels stay available.
	g.state.wallet.magic_points = 200
	check(spin(g,"blue","wood").wheel == "blue" and g.state.wallet.magic_points == 150,"La 200 se poate alege și Albastra")
	# Energy: Mill bonus once, never the dice multiplier.
	var mill: int = g.building_slot("right_top")
	for level in range(6):
		g.state.levels[mill] = level
		g.state.wallet.magic_points = 200
		g.state.energy = 0
		var receipt := spin(g,"purple","energy_160")
		var expected := Energy.with_bonus(160,ECONOMY.mill_percent(level))
		check(receipt.kind == "energy" and receipt.base_amount == 160 and receipt.amount == expected and g.state.energy == expected and receipt.bonus_percent == ECONOMY.mill_percent(level),"Mov energie 160, Moara %d: +%d" % [level,expected])
	g.state.levels[mill] = 0
	g.state.board_position_index = 6
	g.state.last_roll = {"a":3,"b":3,"from":0,"start_coins":0,"landing":{"tile":"coin_small","resource":"coins","amount":1000,"base":100,"multiplier":10},"multiplier":10,"energy_cost":10}
	g.state.wallet.magic_points = 50
	g.state.energy = 0
	var energy := spin(g,"blue","energy",2)
	check(energy.amount == 30 and g.state.energy == 30,"Multiplicatorul zarurilor (x10) nu se aplică roții: +30")
	# Build points, money chest, chests, shields and the transparent substitution.
	g.state.wallet.magic_points = 50
	var points := int(g.state.wallet.build_points)
	var build := spin(g,"blue","build",2)
	check(build.kind == "build_points" and build.amount == 15 and g.state.wallet.build_points == points + 15,"Albastră: +15 construcție")
	g.state.wallet.magic_points = 100
	var coins := int(g.state.wallet.coins)
	var money := spin(g,"green","money",1)
	check(money.kind == "money_chest" and money.coins == 2500 and money.village == ECONOMY.village_index and g.state.wallet.coins == coins,"Verde: cufăr de bani 2500, valoare și sat fixate, monede încă nedeschise")
	check(g.state.money_chests.size() == 1 and g.state.money_chests[0].coins == 2500 and g.state.money_chests[0].village == 0,"Cufărul de bani este în inventar")
	for kind in ["silver","gold","legendary"]:
		g.state.wallet.magic_points = 200
		var have := int(g.state.chests[kind])
		check(spin(g,"purple",kind).chest == kind and g.state.chests[kind] == have + 1,"Mov: cufăr %s în inventar, nedeschis" % kind)
	for start in range(3):
		g.state.shields = start
		g.state.wallet.magic_points = 100
		var shield := spin(g,"green","shields")
		check(shield.kind == "shields" and g.state.shields == 3 and shield.amount == 3 - start and not shield.substituted,"Verde: scuturi %d/3 → 3/3" % start)
	g.state.shields = 3
	g.state.wallet.magic_points = 100
	g.state.energy = 0
	check(Crystal.resolve(g.state,"green","shields",3).substituted,"Substituția este anunțată înainte de rotire")
	var swap := spin(g,"green","shields")
	check(swap.kind == "energy" and swap.substituted and swap.base_amount == 30 and g.state.energy == 30 and swap.prize == "shields","Scuturi pline: 30 energie, marcată în chitanță")
	# Atomicity: failed save, pending receipt, restart.
	g.state.wallet.magic_points = 100
	var kept: Dictionary = g.state.duplicate(true)
	g.fail_write = true
	g.busy = false
	g.forced = {"category":"gold","option":-1}
	check(g.spin_wheel(T,"green").is_empty() and g.state == kept,"Salvare eșuată: nicio MAGIE consumată, niciun premiu")
	g.fail_write = false
	var saved := g.spin_wheel(T,"green")
	check(not saved.is_empty() and not g.pending_spin().is_empty() and g.spin_wheel(T,"blue").is_empty(),"Chitanță în așteptare: a doua rotire refuzată")
	var disk := Save.new(g.save_prefix.trim_suffix("_board_v3"),T)
	check(disk.state.last_spin == g.state.last_spin and not disk.pending_spin().is_empty() and disk.state.chests.gold == g.state.chests.gold,"Premiul este salvat înaintea animației")
	check(g.acknowledge_spin(int(saved.id)) and not g.acknowledge_spin(int(saved.id)),"Confirmare unică")
	check(Save.new(g.save_prefix.trim_suffix("_board_v3"),T).state.chests.gold == g.state.chests.gold,"Repornirea nu dublează premiul")
	check(g.state.wallet.fragments == kept.wallet.fragments,"Roțile nu acordă cristale rare")
	clean(g)


# ---- Chests and cards -------------------------------------------------------------------------------

func chests() -> void:
	var g := fresh()
	check(Cards.chest_size("wood") == 1 and Cards.chest_size("silver") == 2 and Cards.chest_size("gold") == 3 and Cards.chest_size("legendary") == 5,"Lemn 1 · Argint 2 · Aur 3 · Legendar 5")
	check(Cards.rarities().map(func(r: Dictionary) -> String: return str(r.visual)) == ["silver","blue","purple","gold"],"Rarități: argintiu, albastru, mov, auriu")
	check(Cards.rarity_probability("wood","common") > 0.8 and Cards.rarity_probability("gold","rare") > Cards.rarity_probability("silver","rare") and Cards.rarity_probability("silver","uncommon") > Cards.rarity_probability("wood","uncommon"),"Șanse mai bune pe cufere superioare")
	g.state.chests = {"wood":3,"silver":3,"gold":3,"legendary":3}
	var fragments := int(g.state.wallet.fragments)
	for kind in ["wood","silver","gold","legendary"]:
		var receipt: Dictionary = g.open_chest(kind)
		check(receipt.cards.size() == Cards.chest_size(kind) and g.state.chests[kind] == 2,"Cufăr %s: %d cărți, un exemplar consumat" % [kind,Cards.chest_size(kind)])
		g.acknowledge_open(int(receipt.id))
	check(g.state.wallet.fragments == fragments,"Deschiderea cuferelor nu dă cristale rare")
	# Money chest: only coins, exactly the fixed value; the oldest first.
	Crystal.empty_fields(g.state)
	g.state.money_chests = [{"id":1,"coins":1500,"village":0,"source":"blue"},{"id":2,"coins":3500,"village":0,"source":"green"}]
	var cards_before: Dictionary = g.state.cards.duplicate()
	var coins := int(g.state.wallet.coins)
	var paid: Dictionary = g.open_chest("money")
	check(paid.chest == "money" and paid.coins == 1500 and paid.cards.is_empty() and g.state.wallet.coins == coins + 1500 and g.state.cards == cards_before and g.state.money_chests.size() == 1,"Cufăr de bani: numai monede, valoarea fixată")
	check(g.open_chest("money").is_empty(),"Fără a doua deschidere până la confirmare")
	g.acknowledge_open(int(paid.id))
	# Duplicates are kept.
	g.state.cards = {}
	g.state.chests.wood = 0
	Cards.use_catalog([{"id":"t_common","collection":"aventurierii","name":"Test","rarity":"common","art":{"status":"placeholder","icon":"lerik"}}])
	var counts := 0
	for i in range(5):
		g.state.chests.wood = 1
		var r: Dictionary = g.open_chest("wood")
		g.acknowledge_open(int(r.id))
		counts = int(g.state.cards.get("t_common",0))
	check(counts == 5,"Duplicate păstrate: 5 exemplare din aceeași carte")
	Cards.use_catalog([])
	# Legendary: at least one rare card every time; one very-rare roll PER CHEST (25%).
	var rng := RandomNumberGenerator.new()
	rng.seed = 4646
	var floor_ok := true
	var no_legendary := true
	for i in range(2000):
		var drawn := Cards.draw_chest(rng,"legendary")
		var best := 0
		for id: String in drawn.cards:
			best = maxi(best,Cards.rarity_rank(str(Cards.card(id).rarity)))
			no_legendary = no_legendary and str(Cards.card(id).rarity) != "legendary"
		floor_ok = floor_ok and best >= Cards.rarity_rank("uncommon") and drawn.cards.size() == 5
	check(floor_ok,"Legendar: minimum o carte rară în fiecare din 2000 de cufere")
	check(no_legendary,"Fără cărți foarte rare în catalogul actual: nu se pretinde premiul")
	var catalog: Array = Cards.catalog().duplicate(true)
	for i in range(3):
		catalog.append({"id":"t_legend_%d" % i,"collection":"aventurierii","name":"Test %d" % i,"rarity":"legendary","art":{"status":"placeholder","icon":"lerik"}})
	Cards.use_catalog(catalog)
	rng.seed = 2525
	var hits := 0
	var rolls := 0
	var chests_count := 8000
	for i in range(chests_count):
		var drawn := Cards.draw_chest(rng,"legendary")
		var found := 0
		for id: String in drawn.cards:
			found += int(str(Cards.card(id).rarity) == "legendary")
		hits += int(found > 0)
		rolls += int(drawn.very_rare_roll)
		if found > 1:
			check(false,"Cel mult o carte foarte rară din regula pe cufăr")
	var share := 100.0*hits/chests_count
	check(absf(share - 25.0) < 1.5 and hits == rolls,"Foarte rară: %.2f%% din cufere ≈ 25%% (±1,5), nu 76%% (5×25%%)" % share)
	Cards.use_catalog([])
	# Album data foundation.
	var album := Cards.album(g.state)
	check(album.size() == Cards.collections().size() and album[0].has_all(["id","owned","total","duplicates","complete","claimed","cards","layout"]),"Date pentru albume: seturi, progres, duplicate")
	check(int(album[0].layout.slots) == 9 and album[0].layout.reward.status == "planned","Albumul viitor: grilă 3x3, recompensă planificată")
	clean(g)


# ---- Compatibility -------------------------------------------------------------------------------

func compatibility() -> void:
	var g := fresh()
	var old: Dictionary = g.state.duplicate(true)
	old.version = 9
	old.erase("money_chests")
	old.erase("money_chest_seq")
	old.erase("album")
	old.chests = {"wood":2,"silver":1,"gold":1}
	old.wallet.magic_points = 340
	old.crystal_charge = 37
	old.crystal_activations = 4
	old.last_spin = {"id":4,"prize":"chest_gold","kind":"chest","amount":1,"chest":"gold","presented":false}
	old.levels = [2,3,4,5,1,0]
	old.wallet.coins = 7777
	g._commit(old)
	var hashes := files(g)
	var loaded := Save.new(g.save_prefix.trim_suffix("_board_v3"),T)
	check(loaded.error.is_empty() and loaded.state.version == Save.VERSION,"v9 → versiunea curentă se încarcă")
	check(loaded.state.chests == {"wood":2,"silver":1,"gold":1,"legendary":0} and loaded.state.money_chests.is_empty() and loaded.state.album == {"claimed":[]},"Cufere păstrate, câmpuri noi neutre")
	check(loaded.state.wallet.magic_points == 200 and int(loaded.state.magic_trimmed_at_migration) == 140,"MAGIE peste plafon: 340 → 200, diferența înregistrată")
	check(loaded.state.crystal_charge == 37 and loaded.state.wallet.coins == 7777 and loaded.state.levels == old.levels,"Progresul vechi al cristalului nu e convertit; restul intact")
	check(not loaded.pending_spin().is_empty() and Crystal.describe(loaded.state.last_spin) == "Cufăr de aur","Chitanța v1 în așteptare se păstrează și se afișează")
	check(files(loaded) == hashes,"Încărcarea nu rescrie salvarea")
	check(loaded.spin_wheel(T,"blue").is_empty(),"Chitanța veche se confirmă înaintea unei rotiri noi")
	check(loaded.acknowledge_spin(4) and Save.new(g.save_prefix.trim_suffix("_board_v3"),T).state.version == Save.VERSION,"Confirmarea scrie versiunea curentă, fără premiu nou")
	var bad: Dictionary = loaded.state.duplicate(true)
	bad.wallet.magic_points = 201
	check(not loaded._valid_board(bad),"MAGIE peste 200 respinsă în v10")
	bad = loaded.state.duplicate(true)
	bad.money_chests = [{"id":"x","coins":5,"village":0}]
	check(not loaded._valid_board(bad),"Cufăr de bani invalid respins")
	clean(g)


# ---- Scene ---------------------------------------------------------------------------------------

func _wait_phase(map: Node, phase: int, limit := 8.0) -> bool:
	var waited := 0.0
	while map.wheel.phase != phase and waited < limit:
		await process_frame
		waited += 1.0/60.0
	return map.wheel.phase == phase


func _start() -> Node:
	var map := Scene.instantiate()
	map.save_prefix = Profile.PREFIX
	root.add_child(map)
	current_scene = map
	return map


func scene() -> void:
	var normal := Save.new(prefix + "_normal",T)
	normal._commit(normal.state.duplicate(true))
	var normal_files := files(normal)
	root.size = Vector2i(720,1280)
	var map := _start()
	await process_frame
	var game: Profile = map.game
	check(game.reset_profile(true) and game.set_magic(30),"Profil DEBUG, 30 MAGIE")
	map._refresh()
	check(map.hud.crystal_chip.text.contains("30/200"),"HUD: Super Cristal 30/200")
	map.open_crystal()
	check(await _wait_phase(map,WheelScreen.Phase.READY),"Popup-ul se deschide și sub 50")
	check(map.wheel.spin_button.disabled and map.wheel.spin_button.text == "Ai 30 / 50 MAGIE","Sub 50: DESCHIDE blocat, necesarul afișat")
	map.wheel._on_later()
	await create_timer(0.5).timeout
	game.set_magic(125)
	game.set_shields(3)
	map._refresh()
	map.open_crystal()
	check(await _wait_phase(map,WheelScreen.Phase.READY),"Gata la 125")
	map.wheel.select_wheel("purple")
	check(map.wheel.spin_button.disabled,"Mov blocată la 125")
	map.wheel.select_wheel("green")
	check(not map.wheel.spin_button.disabled and map.wheel.spin_button.text == "DESCHIDE · 100 MAGIE","Verde disponibilă")
	check(map.wheel.swap_note.visible and map.wheel.swap_note.text.contains("30 energie"),"Substituția scuturilor anunțată pe ecran")
	map.wheel._toggle_odds()
	await process_frame
	check(map.wheel.odds_panel.visible and map.wheel.odds_list.get_child_count() == Crystal.categories("green").size() + 1,"Premii și șanse: toate categoriile")
	var view: Vector2 = map.wheel.get_viewport().get_visible_rect().size
	check(Rect2(Vector2.ZERO,view).encloses(map.wheel.odds_panel.get_global_rect()),"Panoul de șanse încape pe ecran")
	map.wheel._toggle_odds()
	# Layout: header, wheel, footer do not overlap at three portrait sizes.
	for pixels in [Vector2i(720,1280),Vector2i(720,1600),Vector2i(768,1024)]:
		root.size = pixels
		await process_frame
		map.wheel._layout()
		var w: Node = map.wheel
		var screen := Rect2(Vector2.ZERO,w.get_viewport().get_visible_rect().size)
		# Layout boxes: the wheel's global rect would include its current rotation.
		var parts := [w.selector.get_global_rect(),Rect2(w.wheel.position,w.wheel.size),w.odds_button.get_global_rect(),w.spin_button.get_global_rect()]
		var ok := true
		for i in range(parts.size()):
			ok = ok and screen.encloses(parts[i])
			if i > 0:
				ok = ok and parts[i - 1].end.y <= parts[i].position.y + 1.0
		if not ok:
			print("LAYOUT ",pixels," ",screen," ",parts)
		check(ok,"Fără suprapuneri și elemente tăiate la %s" % str(pixels))
		for id: String in w.wheel_buttons:
			check(w.wheel_buttons[id].get_global_rect().size.y >= 56.0,"Buton %s ușor de atins" % id)
	root.size = Vector2i(720,1280)
	await process_frame
	map.wheel._layout()
	var before: Dictionary = game.state.duplicate(true)
	map.wheel._on_spin()
	map.wheel._on_spin()
	map.wheel.spin_button.pressed.emit()
	check(game.state.seq == before.seq + 1 and game.state.wallet.magic_points == 25,"Dublu tap: o singură rotire salvată, −100 MAGIE")
	var receipt: Dictionary = game.state.last_spin
	check(map.wheel.phase == WheelScreen.Phase.SPINNING and not receipt.presented,"Animația pornește după salvare")
	check(await _wait_phase(map,WheelScreen.Phase.RESULT,8.0),"Roata se oprește")
	check(map.wheel.wheel.slice_under_pointer(map.wheel.wheel.rotation) == Crystal.category_index("green",receipt.category),"Indicatorul arată exact categoria salvată")
	check(map.wheel.result_detail.text.begins_with(Crystal.describe(receipt)),"Premiul afișat = premiul salvat")
	var after: Dictionary = game.state.duplicate(true)
	map.wheel._on_continue()
	map.wheel._on_continue()
	check(game.state.last_spin.presented and game.state.seq == after.seq + 1 and game.state.chests == after.chests and game.state.energy == after.energy,"Confirmare unică, fără modificări")
	await create_timer(0.6).timeout
	# Skip lands on the saved slice; restart during the spin shows the receipt once, without a new prize.
	game.set_magic(200)
	game.force_prize("purple","legendary")
	map._refresh()
	map.open_crystal()
	await _wait_phase(map,WheelScreen.Phase.READY)
	map.wheel.select_wheel("purple")
	map.wheel._on_spin()
	var tap := InputEventMouseButton.new()
	tap.pressed = true
	tap.button_index = MOUSE_BUTTON_LEFT
	map.wheel._screen_input(tap)
	check(map.wheel.phase == WheelScreen.Phase.RESULT and map.wheel.wheel.slice_under_pointer(map.wheel.wheel.rotation) == Crystal.category_index("purple","legendary"),"Grăbește: tot pe premiul salvat (legendar)")
	check(map.wheel.result_title.text.begins_with("LEGENDAR"),"Prezentare specială pentru cufărul legendar")
	var confirmed: Dictionary = game.state.duplicate(true)
	map.free()
	map = _start()
	await process_frame
	await process_frame
	check(map.wheel_open() and map.wheel.phase == WheelScreen.Phase.RESULT and map.game.state.chests == confirmed.chests and map.game.state.wallet == confirmed.wallet,"Repornire: chitanța reafișată, fără premiu nou")
	map.wheel._on_continue()
	check(map.game.pending_spin().is_empty() and map.game.state.chests.legendary == confirmed.chests.legendary,"Confirmare după repornire")
	# DEBUG tools.
	var profile: Profile = map.game
	for value in [0,49,50,99,100,199,200]:
		check(profile.set_magic(value) and Crystal.magic(profile.state) == value,"DEBUG MAGIE %d" % value)
	check(not profile.set_magic(201) and not profile.force_prize("blue","inexistent"),"DEBUG: valori invalide refuzate")
	var kept: Dictionary = profile.state.duplicate(true)
	for id: String in EXPECTED:
		var report: Dictionary = profile.simulate_spins(4000,3001,id)
		check(report.spins == 4000 and report.double_grants == 0,"Simulare %s: 4000 rotiri, fără dublări" % id)
	check(profile.state == kept,"Simulările nu ating profilul")
	var money_before := profile.money_chest_count()
	check(profile.add_money_chest(1500) and profile.money_chest_count() == money_before + 1,"DEBUG: cufăr de bani")
	map.free()
	check(files(normal) == normal_files,"Profilul normal neatins")
	for slot in range(2):
		DirAccess.remove_absolute("%s_normal_board_v3.%d.json" % [prefix,slot])


func _run() -> void:
	config_and_odds()
	wheel_geometry()
	magic_rules()
	spins()
	chests()
	compatibility()
	await scene()
	print("Super Cristal 4.6: %d verificări, %d erori." % [checks,failures])
	quit(1 if failures else 0)
