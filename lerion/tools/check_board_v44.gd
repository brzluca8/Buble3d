extends SceneTree
## Etapa 4.4 · definitive board, roll multiplier, coins / construction / energy / shields / MAGIC,
## attack and heist placeholders, transactions, save migration and HUD.
## XDG_DATA_HOME=$(mktemp -d) godot --headless --fixed-fps 60 --script tools/check_board_v44.gd
const BOARD := preload("res://scenes/board.tscn")
const Save := preload("res://scripts/board/board_save.gd")
const Profile := preload("res://scripts/developer/dev_profile.gd")
const Dice := preload("res://scripts/board/dice_roll.gd")
const ECONOMY := preload("res://assets/board/economy.tres")
const RULES := preload("res://assets/board/rules.tres")
const Crystal := preload("res://scripts/crystal/super_crystal_service.gd")
const LAYOUT := ["start","coin_small","construction","attack","coin_medium","magic","coin_small","shield","heist","coin_small",
	"construction","coin_large","attack","energy_1","coin_small","magic","construction","coin_medium","heist","coin_small",
	"shield","attack","coin_large","construction","coin_small","energy_2","heist","coin_medium","magic","construction",
	"coin_medium","attack","energy_3","coin_small","construction","attack"]
const COUNTS := {"coin_small":7,"coin_medium":4,"coin_large":2,"construction":6,"attack":5,"heist":3,"magic":3,
	"energy_1":1,"energy_2":1,"energy_3":1,"shield":2,"start":1}

## Same transaction, with the two dice chosen by the test.
class PairSave extends "res://scripts/board/board_save.gd":
	var pair := Vector2i(1,1)
	var fail_write := false
	func _draw_faces() -> Vector2i:
		return pair
	func _commit(next: Dictionary) -> bool:
		if fail_write:
			error = "Scriere eșuată (test)"
			return false
		return super(next)

var checks := 0
var failures := 0
var prefix := "user://v44_%d_%d" % [OS.get_process_id(),Time.get_ticks_usec()]
const T := 1800000000


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)


func hashes(game: RefCounted) -> Array:
	var out := []
	for slot in range(2):
		out.append(FileAccess.get_sha256(game._path(slot)) if FileAccess.file_exists(game._path(slot)) else "")
	return out


func clean(p: String) -> void:
	for slot in range(2):
		DirAccess.remove_absolute("%s_board_v3.%d.json" % [p,slot])


## Rolls from `origin` onto `target` with the given multiplier and starting energy.
func land(game: PairSave, origin: int, target: int, multiplier := 1, energy := 100) -> Dictionary:
	game.busy = false
	game.state.board_position_index = origin
	game.state.last_roll = {}
	# Etapa 4.7: each case starts without a pending ATAC / JAF action (rolls wait for it; see check_raids_v47).
	game.state.pending_action = {}
	game.state.energy = energy
	game.state.tick = T
	game.state.clock_mark = 0
	var steps := posmod(target - origin,36)
	if steps < 2:
		steps += 36
	var first := maxi(1,steps - 6)
	game.pair = Vector2i(first,steps - first)
	var receipt := game.roll(T,multiplier)
	game.busy = false
	return receipt


func origin_for(target: int) -> int:
	# Seven steps back keeps every landing away from START unless the test wants it.
	return posmod(target - 7,36) if posmod(target - 7,36) < target else posmod(target - 2,36)


# ---- A. Board --------------------------------------------------------------------------------

func board() -> void:
	check(ECONOMY.tile_types.size() == 36 and RULES.tile_count == 36,"Exact 36 de căsuțe")
	var counts := {}
	for tile in range(36):
		var type := ECONOMY.kind(tile,36)
		counts[type] = int(counts.get(type,0)) + 1
		check(type == LAYOUT[tile],"Căsuța %02d este %s" % [tile,LAYOUT[tile]])
		check(type == "start" or ECONOMY.tile_rules.has(type),"Tip valid pe căsuța %d" % tile)
	check(counts == COUNTS,"Distribuția exactă: " + str(counts))
	check(ECONOMY.kind(0,36) == "start" and ECONOMY.tiles_of("start",36) == PackedInt32Array([0]),"START numai la 0")
	for old in ["coin","crystal","quest","energy"]:
		check(not ECONOMY.tile_types.has(old),"Tipul vechi %s nu mai e pe tablă" % old)
	# Closed circuit: walking 36 steps from any tile returns to it.
	for origin in range(36):
		var path := Dice.walk(origin,Vector2i(6,6),36)
		check(path.size() == 12 and path[-1] == (origin + 12) % 36,"Circuit închis din %d" % origin)


# ---- B. Dice ---------------------------------------------------------------------------------

func dice() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4404
	var pairs := {}
	var sums := {}
	var total := 36000
	var outside := 0
	for i in range(total):
		var d := Dice.draw(rng)
		outside += int(d.x < 1 or d.x > 6 or d.y < 1 or d.y > 6)
		pairs[d] = int(pairs.get(d,0)) + 1
		sums[d.x + d.y] = int(sums.get(d.x + d.y,0)) + 1
	check(outside == 0,"Zaruri între 1 și 6")
	check(pairs.size() == 36,"Toate cele 36 de perechi apar")
	var uniform := true
	for p: Vector2i in pairs:
		uniform = uniform and absf(pairs[p] - total/36.0) < total/36.0*0.15
	check(uniform,"Perechi uniforme și independente (±15%)")
	check(sums.keys().min() == 2 and sums.keys().max() == 12,"Pași între 2 și 12")
	# The multiplier never changes the dice nor the distance.
	for multiplier in RULES.multipliers:
		var a := PairSave.new(prefix + "_dice_a",T)
		var b := PairSave.new(prefix + "_dice_b",T)
		for game: PairSave in [a,b]:
			game.state.energy = 100
			game.state.board_position_index = 9
			game.state.clock_mark = 0
			game.rng.seed = 77
		var plain := a.roll(T,1)
		var boosted := b.roll(T,multiplier)
		check(plain.a == boosted.a and plain.b == boosted.b and a.state.board_position_index == b.state.board_position_index,"x%d: aceleași zaruri și aceeași distanță" % multiplier)
		check(a.state.board_position_index == (9 + plain.a + plain.b) % 36,"Distanța este suma zarurilor")
		clean(prefix + "_dice_a")
		clean(prefix + "_dice_b")
	# START: exactly one bonus when crossing or stopping on it, never multiplied.
	var g := PairSave.new(prefix + "_start",T)
	for multiplier in [1,10]:
		var before: Dictionary = g.state.duplicate(true)
		var crossing := land(g,33,3,multiplier)
		check(crossing.start_coins == 100 and g.state.laps == before.laps + 1 and g.state.wallet.coins == before.wallet.coins + 100,"Trecere prin START: +100 o singură dată la x%d" % multiplier)
		before = g.state.duplicate(true)
		var exact := land(g,34,0,multiplier)
		check(exact.start_coins == 100 and exact.landing.is_empty() and g.state.wallet.coins == before.wallet.coins + 100 and g.state.laps == before.laps + 1,"Oprire pe START: +100 o singură dată la x%d" % multiplier)
	var before_plain: Dictionary = g.state.duplicate(true)
	var no_start := land(g,0,7)
	check(no_start.start_coins == 0 and g.state.laps == before_plain.laps,"Plecarea de pe START nu dă bonus")
	clean(prefix + "_start")


# ---- C. Multiplier and D-H. Rewards ------------------------------------------------------------

func multipliers() -> void:
	var g := PairSave.new(prefix + "_mult",T)
	check(RULES.multipliers == PackedInt32Array([1,2,3,5,10]),"Multiplicatori x1 x2 x3 x5 x10")
	for multiplier in RULES.multipliers:
		var receipt := land(g,0,7,multiplier,50)
		check(g.state.energy == 50 - multiplier and receipt.energy_cost == multiplier and receipt.multiplier == multiplier,"x%d consumă %d energie" % [multiplier,multiplier])
	# Not enough energy: refused before anything happens, with a clear reason, nothing written.
	g.state.energy = 7
	g.state.board_position_index = 4
	g.state.last_roll = {}
	g._commit(g.state.duplicate(true))
	var saved: Dictionary = g.state.duplicate(true)
	var files := hashes(g)
	g.busy = false
	var refused := g.roll(T,10)
	check(refused.is_empty() and not g.busy and g.state == saved and hashes(g) == files,"x10 cu 7 energie: refuzat, nimic consumat sau scris")
	check(g.last_refusal.contains("x10") and g.last_refusal.contains("10") and g.last_refusal.contains("7"),"Mesaj clar: " + g.last_refusal)
	check(g.roll(T,4).is_empty() and g.roll(T,0).is_empty() and g.state == saved,"Multiplicator invalid refuzat")
	var ok := g.roll(T,5)
	check(not ok.is_empty() and g.state.energy == 2 and ok.multiplier == 5,"x5 cu 7 energie: permis, fără reducere automată")
	clean(prefix + "_mult")


func coins() -> void:
	var g := PairSave.new(prefix + "_coins",T)
	g.state.levels.fill(0)
	var tiles := {"coin_small":1,"coin_medium":4,"coin_large":11}
	var base := {"coin_small":100,"coin_medium":200,"coin_large":400}
	for kind: String in tiles:
		for multiplier in [1,2,3,5,10]:
			var before: Dictionary = g.state.duplicate(true)
			var receipt := land(g,origin_for(tiles[kind]),tiles[kind],multiplier)
			var paid: int = base[kind]*multiplier
			check(receipt.landing.tile == kind and receipt.landing.amount == paid and receipt.landing.base == base[kind],"%s x%d = %d" % [kind,multiplier,paid])
			check(g.state.wallet.coins == before.wallet.coins + paid + int(receipt.start_coins),"Sold exact %s x%d (o singură înmulțire)" % [kind,multiplier])
	# Market bonus applies to every coin tile, once (Etapa 4.5 table, levels 0..5).
	var market: int = g.building_slot("left_bottom")
	var percent := [100,130,170,240,330,450]
	for level in range(6):
		g.state.levels[market] = level
		for kind: String in tiles:
			for tile in ECONOMY.tiles_of(kind,36):
				var receipt := land(g,origin_for(tile),tile,5)
				var per: int = (base[kind]*percent[level] + 50)/100
				check(receipt.landing.amount == per*5 and receipt.landing.base == per,"Piața nivel %d pe %s (căsuța %d) la x5 = %d" % [level,kind,tile,per*5])
	clean(prefix + "_coins")


func construction_and_magic() -> void:
	var p := prefix + "_build"
	var g := PairSave.new(p,T)
	g.state.levels.fill(0)
	var workshop: int = g.building_slot("left_mid")
	var lab: int = g.building_slot("right_mid")
	for level in range(6):
		g.state.levels[workshop] = level
		g.state.levels[lab] = level
		for multiplier in [1,5,10]:
			var before: Dictionary = g.state.duplicate(true)
			var receipt := land(g,0,2,multiplier)
			var points: int = [3,4,6,9,13,18][level]*multiplier
			check(receipt.landing.resource == "build_points" and receipt.landing.amount == points and g.state.wallet.build_points == before.wallet.build_points + points,"Construcție nivel %d x%d = %d" % [level,multiplier,points])
			# Etapa 4.6: MAGIC is capped at 200; start from 0 so the full value is credited.
			g.state.wallet.magic_points = 0
			before = g.state.duplicate(true)
			receipt = land(g,0,5,multiplier)
			var magic: int = [10,12,14,16,18,20][level]*multiplier
			check(receipt.landing.resource == "magic_points" and receipt.landing.amount == magic and g.state.wallet.magic_points == before.wallet.magic_points + magic,"Magie nivel %d x%d = %d" % [level,multiplier,magic])
			check(g.state.wallet.fragments == before.wallet.fragments and g.state.wallet.quest_tokens == before.wallet.quest_tokens,"Magia nu dă fragmente sau cristale")
	var reloaded := Save.new(p,T)
	check(reloaded.state.wallet.build_points == g.state.wallet.build_points and reloaded.state.wallet.magic_points == g.state.wallet.magic_points,"Construcție și magie persistente după repornire")
	clean(p)


func energy() -> void:
	var g := PairSave.new(prefix + "_energy",T)
	var tiles := {13:1,25:2,32:3}
	for tile: int in tiles:
		for multiplier in [1,5,10]:
			var receipt := land(g,origin_for(tile),tile,multiplier,50)
			var gained: int = tiles[tile]*multiplier
			check(receipt.landing.resource == "energy" and receipt.landing.amount == gained and g.state.energy == 50 - multiplier + gained,"Energie +%d x%d = +%d (după debit)" % [tiles[tile],multiplier,gained])
	# Exactly the cost: the debit happens first, then the prize.
	var exact := land(g,origin_for(32),32,10,10)
	check(not exact.is_empty() and g.state.energy == 30,"Cu exact 10 energie: −10 apoi +30")
	# Above the normal maximum (regeneration stops at 100, prizes do not).
	land(g,origin_for(32),32,10,100)
	check(g.state.energy == 120,"Premiul depășește limita normală 100")
	# Technical cap: the receipt shows what was actually credited.
	var capped := land(g,origin_for(32),32,10,RULES.energy_hard_cap - 5)
	check(g.state.energy == RULES.energy_hard_cap and capped.landing.amount == 15 and capped.landing.requested == 30,"Plafon tehnic respectat, chitanța arată +15 din 30")
	clean(prefix + "_energy")


func shields() -> void:
	var p := prefix + "_shield"
	var g := PairSave.new(p,T)
	check(g.state.shields == ECONOMY.shields_initial and ECONOMY.shield_capacity == 3,"Scuturi inițiale și capacitate 3")
	for start in range(4):
		for multiplier in [1,10]:
			g.state.shields = start
			var before: Dictionary = g.state.duplicate(true)
			var receipt := land(g,0,7,multiplier)
			check(g.state.shields == 3 and receipt.landing.resource == "shields" and receipt.landing.amount == 3 - start and receipt.landing.shields == 3,"%d/3 → 3/3 la x%d" % [start,multiplier])
			check(g.state.wallet == before.wallet,"Scutul nu schimbă alte resurse")
	g.state.shields = 0
	land(g,13,20)
	check(Save.new(p,T).state.shields == 3,"Scuturi persistente")
	clean(p)


func actions() -> void:
	var g := PairSave.new(prefix + "_actions",T)
	for kind in ["attack","heist"]:
		for tile in ECONOMY.tiles_of(kind,36):
			for multiplier in [1,5]:
				var before: Dictionary = g.state.duplicate(true)
				var receipt := land(g,origin_for(tile),tile,multiplier)
				check(receipt.landing.action == kind and receipt.landing.amount == 0 and receipt.landing.resource == "","%s pe %d: acțiune înregistrată, fără plată" % [kind,tile])
				var expected: Dictionary = before.wallet.duplicate()
				expected.coins += int(receipt.start_coins)
				check(g.state.wallet == expected and g.state.levels == before.levels and g.state.shields == before.shields,"%s nu acordă premii fictive" % kind)
	clean(prefix + "_actions")


## One multiplier per roll, applied once; events, crystal charge and chests are never multiplied.
func transactions() -> void:
	var p := prefix + "_tx"
	var g := PairSave.new(p,T)
	g.start_event("pufi_festival",T)
	var before: Dictionary = g.state.duplicate(true)
	var receipt := land(g,0,2,5)
	check(int(receipt.event_points) == 3 and g.state.event.points == before.event.points + 3,"Puncte de eveniment nemultiplicate în 4.4")
	# Etapa 4.6: a roll no longer charges the crystal; only MAGIC tiles do (tile 2 is construction).
	check(g.state.crystal_charge == before.crystal_charge and g.state.wallet.magic_points == before.wallet.magic_points,"Super Cristalul nu se încarcă din aruncări, la niciun multiplicator")
	check(g.state.chests == before.chests and g.state.levels == before.levels,"Cuferele și nivelurile nu se multiplică")
	# Save failure: nothing debited, granted or moved.
	g.state.energy = 40
	var saved: Dictionary = g.state.duplicate(true)
	g.fail_write = true
	g.pair = Vector2i(2,3)
	check(g.roll(T,10).is_empty() and g.state == saved and not g.busy,"Salvare eșuată: nicio recompensă parțială")
	g.fail_write = false
	# Receipt keeps the multiplier; reloading never grants again.
	var confirmed := g.roll(T,3)
	var after: Dictionary = g.state.duplicate(true)
	var reloaded := Save.new(p,T)
	check(reloaded.state == after and reloaded.state.last_roll.multiplier == 3 and reloaded.state.last_roll.energy_cost == 3,"Chitanța salvată cu multiplicatorul folosit")
	check(not confirmed.is_empty() and g.roll(T,3).is_empty(),"A doua cerere în timpul animației este refuzată")
	clean(p)


# ---- I. Compatibility ---------------------------------------------------------------------------

func compatibility() -> void:
	var p := prefix + "_v7"
	var game := Save.new(p,T)
	var old: Dictionary = game.state.duplicate(true)
	old.version = 7
	old.erase("shields")
	old.wallet = {"coins":4321,"fragments":66,"build_points":12,"tickets":3,"quest_tokens":9}
	old.levels = [1,2,3,1,2,0]
	old.energy = 73
	old.board_position_index = 10
	old.last_roll = {"a":3,"b":3,"from":4,"start_coins":0,"landing":{"resource":"fragments","amount":6}}
	old.chests = {"wood":1,"silver":2,"gold":0}
	game._commit(old)
	var files := hashes(game)
	var loaded := Save.new(p,T)
	check(loaded.error.is_empty() and loaded.state.version == Save.VERSION,"Salvarea v7 se încarcă în versiunea curentă")
	for key in ["coins","fragments","build_points","tickets","quest_tokens"]:
		check(loaded.state.wallet[key] == old.wallet[key],"Resursa %s păstrată" % key)
	check(loaded.state.wallet.magic_points == 0 and loaded.state.shields == ECONOMY.shields_initial,"Câmpuri noi neutre")
	check(loaded.state.levels == old.levels and loaded.state.energy == 73 and loaded.state.board_position_index == 10 and loaded.state.chests == old.chests.merged({"legendary":0}),"Niveluri, energie, poziție și cufere păstrate")
	check(loaded.state.last_roll.landing == {"resource":"fragments","amount":6},"Chitanța veche (fragmente) rămâne validă")
	check(hashes(loaded) == files,"Încărcarea nu rescrie salvarea veche")
	loaded.state.energy = 73
	check(not loaded.roll(T,1).is_empty() and Save.new(p,T).state.version == Save.VERSION,"Prima aruncare scrie versiunea curentă")
	# Invalid new fields are rejected instead of loaded.
	var bad: Dictionary = Save.new(p,T).state.duplicate(true)
	bad.shields = 9
	var file := FileAccess.open("%s_board_v3.%d.json" % [p,int(bad.seq + 1) % 2],FileAccess.WRITE)
	bad.seq += 1
	file.store_string(JSON.stringify(bad))
	file.close()
	var guarded := Save.new(p,T)
	check(guarded.state.shields <= 3 and not guarded.recovery_notice.is_empty(),"Scuturi peste capacitate: copia invalidă e ignorată")
	clean(p)


func scene() -> void:
	var normal := Save.new("user://v44_normal",T)
	normal.state.wallet.coins = 777
	normal._commit(normal.state.duplicate(true))
	var normal_files := hashes(normal)
	root.size = Vector2i(720,1280)
	var map = BOARD.instantiate()
	map.save_prefix = Profile.PREFIX
	root.add_child(map)
	await process_frame
	var game: Profile = map.game
	check(game.reset_profile(true),"Profil DEBUG separat")
	var hud: Node = map.hud
	check(hud.multiplier_buttons.size() == 5,"Cinci butoane de multiplicator")
	for value: int in hud.multiplier_buttons:
		var choice: Button = hud.multiplier_buttons[value]
		check(choice.get_combined_minimum_size().y >= 56,"Buton x%d ușor de atins" % value)
	hud.select_multiplier(5)
	map._refresh()
	check(hud.multiplier_buttons[5].button_pressed and not hud.multiplier_buttons[1].button_pressed,"Multiplicatorul ales este evident")
	check(hud.roll_button.text == "ARUNCĂ — 5 ENERGIE" and hud.rolls_left.text.begins_with("MULTIPLICATOR x5"),"Costul afișat pe buton")
	check(hud.prefs.multiplier == 5,"Alegerea se păstrează")
	# Buildings without tiles describe their own role (Etapa 4.5: the Mine produces crystals).
	map._select_at(map.camera.unproject_position(map.plots.get_child(0).position + Vector3.UP*0.3))
	check(map.selected_plot == 0 and map.message.text == "Mina de Cristale · cristale rare la fiecare 24 de ore" and hud.bonus_now.text == "Nu produce","Mina fără căsuțe: mesaj corect")
	map._deselect()
	# Insufficient energy: clear text, the transaction is refused and no dice are animated.
	game.set_energy(7)
	hud.select_multiplier(10)
	map._refresh()
	check(hud.roll_button.disabled and hud.roll_button.text == "x10 cere 10 energie · ai 7","Necesarul afișat clar")
	var saved: Dictionary = game.state.duplicate(true)
	map._roll()
	check(game.state == saved and not map.dice.visible and not game.busy and map.message.text.contains("Energie insuficientă"),"Refuz în scenă, fără zaruri")
	check(hud.multiplier == 10,"Multiplicatorul nu e redus automat")
	# A real x5 roll onto a small coin tile; HUD reveals at landing; Grăbește and restart never repeat it.
	hud.select_multiplier(5)
	game.set_energy(40)
	game.teleport(26)
	map.get_node("DeveloperPanel").sync_map()
	game.force_pair(Vector2i(3,4))
	var coins_before := int(game.state.wallet.coins)
	map._roll()
	var confirmed: Dictionary = game.state.duplicate(true)
	check(confirmed.last_roll.multiplier == 5 and confirmed.wallet.coins == coins_before + 500 and confirmed.energy == 35,"x5 pe monede mici: +500, −5 energie")
	check(hud.shown.coins == coins_before,"HUD ascunde premiul până la aterizare")
	hud.select_multiplier(1)
	check(hud.multiplier == 5 and game.state.last_roll.multiplier == 5,"Multiplicatorul nu se schimbă după confirmare")
	map.hud.skip.pressed.emit()
	await process_frame
	check(game.state == confirmed and hud.shown.coins == coins_before + 500 and hud.coins.text == str(coins_before + 500),"Grăbește: sold afișat o singură dată")
	check(map.hud.get_node("Premiu").text.begins_with("+500 monede  ·  x5"),"Eticheta arată multiplicatorul")
	# Shield landing in the scene updates the shield counter.
	game.set_shields(1)
	game.teleport(0)
	map.get_node("DeveloperPanel").sync_map()
	game.force_pair(Vector2i(3,4))
	map._roll()
	map._finish()
	await process_frame
	check(hud.shield_stat.text == "3/3" and game.state.shields == 3,"HUD: SCUTURI 3/3")
	# Magic is shown with the crystal.
	game.teleport(0)
	map.get_node("DeveloperPanel").sync_map()
	game.force_pair(Vector2i(2,3))
	map._roll()
	map._finish()
	await process_frame
	check(hud.crystal_chip.text.contains("%d/200 MAGIE" % int(game.state.wallet.magic_points)) and int(game.state.wallet.magic_points) == 50,"Magia afișată lângă Super Cristal (x5 = 50)")
	# Restart during a walk: same state, no second grant.
	game.teleport(30)
	map.get_node("DeveloperPanel").sync_map()
	game.force_pair(Vector2i(1,2))
	map._roll()
	var walking: Dictionary = game.state.duplicate(true)
	map.free()
	map = BOARD.instantiate()
	map.save_prefix = Profile.PREFIX
	root.add_child(map)
	await process_frame
	check(map.game.state == walking and not map.game.busy and map.visual_tile == walking.board_position_index,"Repornire în mers: fără premiu dublu")
	# The x1 tap during the walk was refused, so the last real choice (x5) is restored.
	check(map.hud.multiplier == 5,"Multiplicatorul ales se păstrează după repornire")
	# Developer Panel: refusal test and a forced landing on every new tile kind, through real rolls.
	var panel = map.get_node("DeveloperPanel")
	panel.test_insufficient_energy()
	check(panel.notice.text.begins_with("✔ Refuzat corect") and map.game.state.energy == 7,"Panou: test de energie insuficientă")
	panel.map.hud.select_multiplier(2)
	for kind in ["coin_small","coin_medium","coin_large","construction","magic","energy_1","energy_2","energy_3","shield","attack","heist"]:
		map.game.busy = false
		# Etapa 4.7: the ATAC landing leaves a pending attack; the DEBUG profile drops it (no reward)
		# so the next landing can be rolled. The attack itself is covered by check_raids_v47.
		if not map.game.pending_action().is_empty():
			check(map.game.cancel_action(),"Panou: acțiunea în așteptare anulată (DEBUG)")
		panel.land_on_kind(kind)
		var landed: Dictionary = map.game.state.last_roll.get("landing",{})
		check(map.game.busy and ECONOMY.kind(map.game.state.board_position_index,36) == kind and landed.get("tile","") == kind and int(map.game.state.last_roll.multiplier) == 2,"Panou: aterizare reală pe " + kind)
		map._finish()
	map.free()
	check(hashes(normal) == normal_files,"Profilul normal neatins")
	clean("user://v44_normal")


func _run() -> void:
	board()
	dice()
	multipliers()
	coins()
	construction_and_magic()
	energy()
	shields()
	actions()
	transactions()
	compatibility()
	await scene()
	print("Etapa 4.4: %d verificări, %d erori." % [checks,failures])
	quit(1 if failures else 0)
