extends SceneTree
## Board economy in the scene (Etapa 4.4 board): Market flow, building zones, global level bonuses,
## landing labels, START, interruptions and save migration. Multiplier and per-kind rules are covered
## in depth by tools/check_board_v44.gd.
const Scene := preload("res://scenes/board.tscn")
const Legacy := preload("res://scripts/crystal/progress.gd")
const Save := preload("res://scripts/board/board_save.gd")
const Dice := preload("res://scripts/board/dice_roll.gd")
const ECONOMY := preload("res://assets/board/economy.tres")
## Expected value at x1 per tile kind and building level 0..5 (Etapa 4.5 tables).
const EXPECTED := {
	"coin_small":{"coins":[100,130,170,240,330,450]}, "coin_medium":{"coins":[200,260,340,480,660,900]},
	"coin_large":{"coins":[400,520,680,960,1320,1800]}, "construction":{"build_points":[3,4,6,9,13,18]},
	"magic":{"magic_points":[10,12,14,16,18,20]}}
## Slot order of the building config: Mine, Mill, Workshop, Laboratory, Market, Inn.
const OWNED := {"left_bottom":["coin_small","coin_medium","coin_large"],"left_mid":["construction"],"right_mid":["magic"]}
var prefix := "user://rewards_%d_%d" % [OS.get_process_id(),Time.get_ticks_usec()]
var failures := 0
var checks := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)


func start_map():
	var map := Scene.instantiate()
	map.save_prefix = prefix
	root.add_child(map)
	return map


func seed_for(sum: int) -> int:
	var rng := RandomNumberGenerator.new()
	for candidate in range(10000):
		rng.seed = candidate
		var pair := Dice.draw(rng)
		if pair.x + pair.y == sum:
			return candidate
	return -1


func prepare(game: RefCounted, origin: int, sum: int, energy := 40) -> void:
	game.busy = false
	var state: Dictionary = game.state.duplicate(true)
	state.board_position_index = origin
	state.energy = energy
	state.tick = int(Time.get_unix_time_from_system())
	state.last_roll = {}
	# Etapa 4.7: each case starts without a pending ATAC / JAF action (rolls wait for it; see check_raids_v47).
	state.pending_action = {}
	# Etapa 4.6: MAGIC is capped at 200; start each case from 0 so the full tile value is credited.
	state.wallet.magic_points = 0
	check(game._commit(state),"Creare poziție de test")
	game.rng.seed = seed_for(sum)


func market_flow(map: Node) -> void:
	map._select_at(map.camera.unproject_position(map.plots.get_child(4).position + Vector3.UP*0.3))
	var coin_tiles := ECONOMY.tiles_for("left_bottom",36)
	check(coin_tiles == PackedInt32Array([1,4,6,9,11,14,17,19,22,24,27,30,33]),"Piața deține toate cele 13 căsuțe de monede")
	check(map.selected_plot == 4 and map.hud.level_line.text == "Nivel 1  →  Nivel 2  ·  maxim 5" and map.hud.bonus_now.text.begins_with("+130 / +260 / +520 monede") and map.hud.bonus_next.text.begins_with("+170 / +340 / +680 monede") and map.hud.price.text.contains("13 căsuțe cu monede"),"Previzualizarea Pieței")
	check(map.path.studs.multimesh.instance_count == 13,"Marcaj de nivel pe fiecare dală a Pieței")
	check(map.path.selected_tiles == coin_tiles,"Toate dalele cu monede")
	check(map.hud.cost_values.coins.text.ends_with("/ 3000") and map.hud.cost_values.build_points.text.ends_with("/ 25"),"Costul înaintea cumpărării")
	var coins := int(map.game.state.wallet.coins)
	var points := int(map.game.state.wallet.build_points)
	map.hud.confirm.pressed.emit()
	check(map.path.studs.multimesh.instance_count == 26,"Marcajele de nivel după îmbunătățire")
	check(map.village.levels[4] == 2 and map.game.state.levels[4] == 2 and map.hud.bonus_now.text.begins_with("+170 / +340 / +680") and map.hud.bonus_next.text.begins_with("+240 / +480 / +960"),"Model și previzualizare după confirmare")
	check(map.game.state.wallet.coins == coins-3000 and map.game.state.wallet.build_points == points-25,"Costul cumpărării")
	map._deselect()
	prepare(map.game,26,7)
	coins = int(map.game.state.wallet.coins)
	map.hud.roll_button.pressed.emit()
	var confirmed: Dictionary = map.game.state.duplicate(true)
	map.hud.roll_button.pressed.emit()
	map.hud.skip.pressed.emit()
	check(map.game.state == confirmed and not map.game.busy,"Dublu tap + Grăbește păstrează tranzacția")
	check(map.visual_tile == 33 and map.game.state.wallet.coins == coins+170,"Aterizare pe dală după upgrade")
	check(map.hud.get_node("Premiu").text == "+170 monede\nPiața Poznașă · niv. 2" and map.path.markers[33].visible,"Suma afișată și lumina dalei")
	print("Piața · nivel 1 → 2 · 13 dale de monede · aterizare pe 33 · +170 monede")


func check_balance(before: Dictionary, after: Dictionary, award: Dictionary, bonus: int) -> void:
	var key: String = award.get("resource","")
	var amount := int(award.get("amount",0))
	for resource: String in before.wallet:
		var delta := amount if resource == key else 0
		if resource == "coins":
			delta += bonus
		check(after.wallet[resource] == before.wallet[resource] + delta,"Sold exact pentru " + resource)
	check(after.energy == before.energy - 1 + (amount if key == "energy" else 0),"Energie: debitul aruncării plus numai premiul căsuței de energie")
	check(after.laps == before.laps + int(bonus > 0),"Numărul de tururi")


func zones_and_rewards(map: Node) -> void:
	var game: RefCounted = map.game
	for slot in range(6):
		var building: String = game.cfg.buildings.positions[slot].id
		var tiles := ECONOMY.tiles_for(building,36)
		if not OWNED.has(building):
			# Mill: event energy only. Mine and Inn: no tile on the Etapa 4.4 board, level kept for 4.5.
			check(tiles.is_empty(),"Fără dale pentru " + building)
			continue
		# Shorter loops (30..35, not used by Etapa 4.4) sample the authored layout: every zone survives.
		for count in range(30,37):
			var zone := ECONOMY.tiles_for(building,count)
			check(not zone.is_empty() and not zone.has(0),"Zona pentru %d dale" % count)
		map._select_at(map.camera.unproject_position(map.plots.get_child(slot).position+Vector3.UP*0.3))
		for i in range(36):
			check(map.path.markers[i].visible == tiles.has(i),"Evidențiere exclusivă pentru " + building)
		for kind: String in OWNED[building]:
			var tile: int = ECONOMY.tiles_of(kind,36)[0]
			var resource: String = EXPECTED[kind].keys()[0]
			for level in range(6):
				game.state.levels[slot] = level
				map._refresh()
				if level == 5:
					check(map.hud.level_line.text.begins_with("MAXIM") and not map.hud.confirm.visible and not map.hud.bonus_next_box.visible,"Nivel maxim")
				# Actual random pairs; the origin is chosen so the roll lands on the target.
				var rng := RandomNumberGenerator.new()
				rng.seed = level + 7*tile
				var pair := Dice.draw(rng)
				prepare(game,posmod(tile-pair.x-pair.y,36),pair.x+pair.y)
				game.rng.seed = level + 7*tile
				var before: Dictionary = game.state.duplicate(true)
				var receipt: Dictionary = game.roll()
				var reward: Dictionary = receipt.landing
				check(game.state.board_position_index == tile and reward.resource == resource and reward.tile == kind,"Tipul de aterizare " + kind)
				check(reward.amount == EXPECTED[kind][resource][level],"Valoare configurată %s nivel %d" % [kind,level])
				check(map.hud.bonus_now.text.contains("+%d" % int(reward.amount)),"Previzualizare și recompensă")
				check_balance(before,game.state,reward,100 if before.board_position_index > tile else 0)
				game.busy = false
		map._deselect()


func landing_labels(map: Node) -> void:
	# Labels left by earlier steps (no frame has passed yet) would hide the new one's name.
	for old in map.hud.get_children():
		if old is Label and str(old.name).begins_with("Premiu"):
			map.hud.remove_child(old)
			old.queue_free()
	var seen := {}
	for dest in [2,4,5,11,13,25,32,33]:
		var rng := RandomNumberGenerator.new()
		rng.seed = dest
		var faces := Dice.draw(rng)
		prepare(map.game,posmod(dest-faces.x-faces.y,36),faces.x+faces.y)
		map.game.rng.seed = dest
		var before: Dictionary = map.game.state.duplicate(true)
		map._roll()
		map._finish()
		var receipt: Dictionary = map.game.state.last_roll
		var award: Dictionary = receipt.landing
		var gain: int
		if award.resource == "energy":
			gain = int(map.game.state.energy) - int(before.energy) + 1
		else:
			gain = int(map.game.state.wallet[award.resource] - before.wallet[award.resource])
		if award.resource == "coins":
			gain -= int(receipt.start_coins)
		var label: Label = map.hud.get_node("Premiu")
		check(gain == int(award.amount) and label.text.get_slice("\n",0) == "+%d %s" % [gain,ECONOMY.unit(award.resource,gain)],"Mesajul de aterizare corespunde soldului: %d" % dest)
		seen[award.tile] = true
		label.name = "PremiuVechi"
		label.queue_free()
	check(seen.size() == 8,"Opt tipuri de premii afișate")


func start_cases(map: Node) -> void:
	var game: RefCounted = map.game
	game.state.levels.fill(0)
	for sum in [5,2]:
		prepare(game,34,sum)
		var before: Dictionary = game.state.duplicate(true)
		map._roll()
		var receipt: Dictionary = game.state.last_roll
		check(receipt.start_coins == 100 and game.state.board_position_index == (34+sum)%36,"START din 34, suma %d" % sum)
		if sum == 2:
			check(receipt.landing.is_empty(),"Oprirea pe START acordă numai bonusul")
		else:
			check(receipt.landing.action == "attack" and int(receipt.landing.amount) == 0,"34+5 trece prin START și se oprește pe atac (fără plată)")
		check_balance(before,game.state,receipt.landing,100)
		map.hud.skip.pressed.emit()
	var confirmed := Save.new(prefix)
	check(confirmed.state.wallet == game.state.wallet and confirmed.state.laps == game.state.laps,"Redeschidere pe START")
	prepare(game,0,3)
	var coins := int(game.state.wallet.coins)
	map._roll()
	map._finish()
	check(game.state.wallet.coins == coins and game.state.last_roll.start_coins == 0,"Plecare de pe START")


func interruptions(map: Node) -> void:
	prepare(map.game,0,2,100)
	map._roll()
	check(map.game.state.energy == 99 and map.game.state.last_roll.landing.resource == "build_points","Căsuța 2 plătește construcție, energia scade doar cu costul")
	map._finish()
	prepare(map.game,0,5)
	map._roll()
	var confirmed: Dictionary = map.game.state.duplicate(true)
	map.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	map.notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	map._finish()
	check(not map.game.busy and map.game.state == confirmed,"Reluare și Grăbește după magie")
	prepare(map.game,6,4)
	map._roll()
	confirmed = map.game.state.duplicate(true)
	map.free()
	map = start_map()
	check(map.visual_tile == 10 and map.game.state == confirmed and not map.game.busy,"Închidere în mers, aceeași construcție și același sold")
	var real_prefix: String = map.game.save_prefix
	map.game.save_prefix += "/inexistent"
	map._roll()
	check(not map.game.error.is_empty() and not map.game.busy and map.visual_tile == 10 and map.game.state == confirmed,"Scriere eșuată fără debit, mutare sau premiu")
	map.game.save_prefix = real_prefix
	check(Save.new(prefix).state == confirmed,"Salvarea anterioară rămâne intactă")
	map.free()


func migrate_stage_one() -> void:
	var old_prefix := prefix + "_old"
	var initial := Save.new(old_prefix)
	var old := initial.state.duplicate(true)
	old.version = 3
	old.wallet.erase("quest_tokens")
	old.wallet.erase("magic_points")
	old.erase("shields")
	old.wallet.tickets = 71
	old.wallet.fragments = 19
	old.board_position_index = 0
	old.last_roll = {"a":1,"b":1,"from":34}
	old.laps = 17
	old.energy = 29
	old.levels = [2,3,1,2,2,3]
	initial._commit(old)
	var hash_before := FileAccess.get_sha256(initial._path(int(old.seq)%2))
	var migrated := Save.new(old_prefix)
	var backup := initial.save_prefix + ".stage1.bak"
	check(FileAccess.get_sha256(backup) == hash_before,"Backup identic cu ultima salvare a etapei 1")
	var expected := old.duplicate(true)
	expected.seq += 1
	expected.version = Save.VERSION
	expected.wallet.quest_tokens = 0
	expected.wallet.magic_points = 0
	expected.shields = ECONOMY.shields_initial
	check(migrated.state == expected and Save.new(old_prefix).state == expected,"Migrare integrală și idempotentă, fără bonus retroactiv")
	for slot in range(2):
		DirAccess.remove_absolute(initial._path(slot))
	DirAccess.remove_absolute(backup)


func global_categories(map: Node) -> void:
	var game: RefCounted = map.game
	check(map.path.centers.size() == 36 and ECONOMY.tile_types.size() == 36,"Exact 36 de căsuțe")
	check(ECONOMY.kind(0,36) == "start" and ECONOMY.owner(0,36).is_empty(),"START separat")
	for slot in range(6):
		for level in range(4):
			game.state.levels.fill(3)
			game.state.levels[slot] = level
			for tile in range(1,36):
				var kind := ECONOMY.kind(tile,36)
				if not EXPECTED.has(kind):
					continue
				var owner: String = ECONOMY.owner(tile,36)
				var owner_slot: int = game.building_slot(owner)
				check(game.building_at(tile) == owner_slot and owner_slot >= 0,"Categoria are o singură clădire")
				prepare(game,posmod(tile-2,36),2)
				var before: Dictionary = game.state.duplicate(true)
				var receipt: Dictionary = game.roll()
				var reward: Dictionary = receipt.landing
				var expected_level := level if owner_slot == slot else 3
				var resource: String = EXPECTED[kind].keys()[0]
				check(reward.resource == resource,"Premiu exclusiv categoriei")
				check(reward.amount == EXPECTED[kind][resource][expected_level],"Nivel global pe orice dală, celelalte categorii independente")
				check_balance(before,game.state,reward,100 if tile == 1 else 0)
				game.busy = false
	map._deselect()
	check(map.path.selected_tiles.is_empty(),"Deselectarea șterge evidențierea globală")
	print("Global · monede mici/medii/mari, construcție și magie urmează nivelul clădirii lor pe orice dală")


func load_previous_layout() -> void:
	var old_prefix := prefix+"_previous"
	var game := Save.new(old_prefix)
	var old: Dictionary = game.state.duplicate(true)
	old.version = 7
	old.erase("shields")
	old.wallet = {"coins":12417,"fragments":83,"build_points":61,"tickets":19,"quest_tokens":27}
	old.energy = 67
	old.levels = [1,3,2,2,2,1]
	old.laps = 24
	old.board_position_index = 4
	# Tile 4 used to pay a quest token; the receipt must survive the Etapa 4.4 board.
	old.last_roll = {"a":2,"b":2,"from":0,"start_coins":0,"landing":{"resource":"quest_tokens","amount":2}}
	game._commit(old)
	var hashes := [FileAccess.get_sha256(game._path(0)),FileAccess.get_sha256(game._path(1))]
	var loaded := Save.new(old_prefix)
	var expected := old.duplicate(true)
	expected.version = Save.VERSION
	expected.wallet.magic_points = 0
	expected.shields = ECONOMY.shields_initial
	check(loaded.error.is_empty() and loaded.state == expected,"Toate câmpurile versiunii 7 se păstrează, plus câmpurile 4.4 neutre")
	check(loaded.state.last_roll.landing.resource == "quest_tokens" and ECONOMY.kind(4,36) == "coin_medium","Chitanța veche rămâne confirmată după redistribuire")
	check(hashes == [FileAccess.get_sha256(game._path(0)),FileAccess.get_sha256(game._path(1))],"Încărcarea nu rescrie salvările vechi")
	for slot in range(2):
		DirAccess.remove_absolute(game._path(slot))


func _run() -> void:
	var legacy := Legacy.new(prefix)
	legacy.debug_grant()
	legacy.upgrade(4,0)
	var map = start_map()
	await process_frame
	market_flow(map)
	zones_and_rewards(map)
	global_categories(map)
	load_previous_layout()
	landing_labels(map)
	start_cases(map)
	interruptions(map)
	migrate_stage_one()
	for slot in range(2):
		DirAccess.remove_absolute(legacy._path(slot))
		DirAccess.remove_absolute(prefix+"_board_v3.%d.json" % slot)
	print("Economie: %d verificări, %d erori." % [checks,failures])
	quit(1 if failures else 0)
