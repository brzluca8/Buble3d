extends "res://scripts/board/board_save.gd"
## Local-only debug storage. Every write is gated, including inherited economy calls.
const PREFIX := "user://lerion_developer/profile"
const ROOT := "user://lerion_developer/"
const FUTURE := preload("res://scripts/developer/future_features.json")
var memory_only := false
var forced_pair := Vector2i.ZERO
var forced_prize := ""
var forced_rarity := ""
## Etapa 4.7: forced heist outcome ("small" / "big" / "jackpot"), DEBUG only.
var forced_heist := ""
var recording := false
var op := ""
const LOG_LIMIT := 40

func _init(in_memory := false) -> void:
	memory_only = in_memory
	if OS.is_debug_build():
		DirAccess.make_dir_recursive_absolute(ROOT)
	super(PREFIX if not memory_only else ROOT+"simulation")
	state = typed(state)

func allowed() -> bool:
	return OS.is_debug_build() and ProjectSettings.get_setting("lerion/developer_panel",true) and save_prefix == (PREFIX if not memory_only else ROOT+"simulation")+"_board_v3"

func _commit(next: Dictionary) -> bool:
	if not allowed():
		error = "Operație permisă numai în profilul local DEBUG."
		return false
	if recording:
		var history: Array = next.get("debug_history",[]).duplicate(true)
		history.append({"roll":next.last_roll.duplicate(true),"position":next.board_position_index,
			"wallet":next.wallet.duplicate(),"energy":next.energy,"laps":next.laps})
		if history.size() > 30:
			history.pop_front()
		next.debug_history = history
	if not op.is_empty():
		var log: Array = next.get("debug_log",[]).duplicate(true)
		var ev: Dictionary = next.get("event",{})
		log.append({"op":op,"seq":int(state.get("seq",0))+1,"tile":next.board_position_index,"energy":next.energy,
			"coins":next.wallet.coins,"charge":next.crystal_charge,"magic":int(next.wallet.get("magic_points",0)),"chests":next.chests.duplicate(),
			"event_points":int(ev.get("points",0)),"skew":int(next.get("debug_skew",0)),
			"prize":str(next.last_spin.get("prize","")),"spin_id":int(next.last_spin.get("id",0))})
		while log.size() > LOG_LIMIT:
			log.pop_front()
		next.debug_log = log
	op = ""
	if memory_only:
		next.seq = int(state.get("seq",0))+1
		state = next
		error = ""
		return true
	return super(next)

## Simulated clock: the real time plus the offset stored in the DEBUG profile.
func clock(now := -1) -> int:
	return super(now) + (int(state.get("debug_skew",0)) if now < 0 else 0)

## Regeneration can be paused for tests. While paused the timer does not accumulate.
func _regen(next: Dictionary, now: int) -> void:
	if bool(next.get("debug_regen_off",false)):
		next.clock_mark = Energy.effective_now(next,now)
		if int(next.energy) < Energy.capacity():
			next.tick = int(next.clock_mark)
		return
	super(next,now)

func _draw_faces() -> Vector2i:
	if allowed() and forced_pair != Vector2i.ZERO:
		return forced_pair
	return super()

func _forced_rarity() -> String:
	return forced_rarity if allowed() else ""

func force_rarity(id: String) -> bool:
	if not allowed() or busy or (not id.is_empty() and Cards.rarity(id).is_empty()):
		return false
	forced_rarity = id
	return true

func open_chest(kind: String) -> Dictionary:
	if not allowed():
		return {}
	op = "open_chest " + kind
	var receipt := super(kind)
	op = ""
	return receipt

## Opens `count` chests of one kind on an isolated in-memory copy and reports the statistics.
## The profile and the normal save are never written.
func simulate_chests(kind: String, count: int, seed_value := 4101, rarity := "") -> Dictionary:
	if not allowed() or kind not in Cards.CHEST_KINDS or count < 1 or count > 100000:
		return {}
	var trial = get_script().new(true)
	trial.state = state.duplicate(true)
	trial.state.cards = {}
	trial.state.last_open = {}
	trial.state.chests[kind] = count
	trial.rng.seed = seed_value
	trial.forced_rarity = rarity
	var report := {"chest":kind,"requested":count,"opened":0,"seed":seed_value,"forced_rarity":rarity,"cards_drawn":0,
		"by_rarity":{},"expected_percent":{},"observed_percent":{},"double_open_refused":0}
	for item: Dictionary in Cards.rarities():
		report.by_rarity[item.id] = 0
		report.expected_percent[item.id] = snappedf(Cards.rarity_probability(kind,item.id)*100.0,0.01)
	for i in range(count):
		var receipt: Dictionary = trial.open_chest(kind)
		if receipt.is_empty():
			return {"error":trial.error,"opened":report.opened}
		# A second request before the first is acknowledged must be refused.
		trial.state.chests[kind] += 1
		if trial.open_chest(kind).is_empty():
			report.double_open_refused += 1
		trial.state.chests[kind] -= 1
		trial.acknowledge_open(int(receipt.id))
		report.opened += 1
		for id: String in receipt.cards:
			report.by_rarity[Cards.card(id).rarity] += 1
			report.cards_drawn += 1
	for id: String in report.by_rarity:
		report.observed_percent[id] = snappedf(100.0*report.by_rarity[id]/maxf(1.0,report.cards_drawn),0.01)
	report.unique_cards = Cards.unique_owned(trial.state)
	report.catalog_size = Cards.catalog().size()
	report.total_copies = Cards.total_copies(trial.state)
	report.duplicate_copies = Cards.duplicate_copies(trial.state)
	report.cards_consistent = report.total_copies == report.cards_drawn and report.cards_drawn == count*Cards.chest_size(kind)
	report.chests_left = int(trial.state.chests[kind])
	var collections := {}
	for col: Dictionary in Cards.collections():
		collections[col.name] = "%d/6" % Cards.collection_owned(trial.state,col.id)
	report.collections = collections
	return report

## Compares the in-memory cards, chests and pending opening with a fresh load from disk.
func verify_cards_saved() -> Dictionary:
	if not allowed() or memory_only:
		return {}
	var disk = get_script().new()
	var same: bool = disk.state.cards == state.cards and disk.state.chests == state.chests and disk.state.last_open == state.last_open \
		and disk.state.chests_opened == state.chests_opened
	return {"identical":same,"unique":Cards.unique_owned(state),"unique_disk":Cards.unique_owned(disk.state),
		"copies":Cards.total_copies(state),"copies_disk":Cards.total_copies(disk.state),"opened":int(state.chests_opened),
		"opened_disk":int(disk.state.chests_opened),"pending":not disk.pending_open().is_empty()}

func cards_summary() -> String:
	return "Cărți unice %d/%d · exemplare %d · duplicate %d · cufere deschise %d" % [Cards.unique_owned(state),Cards.catalog().size(),
		Cards.total_copies(state),Cards.duplicate_copies(state),int(state.chests_opened)]

## Forced wheel draw for the next spin (DEBUG): wheel id + category id (+ option index, -1 = random).
var forced_wheel := ""
var forced_option := -1

func _draw_prize(wheel_id: String) -> Dictionary:
	if allowed() and not forced_prize.is_empty() and forced_wheel == wheel_id:
		return Crystal.draw(rng,wheel_id,forced_prize,forced_option)
	return super(wheel_id)

func spin_wheel(now := -1, wheel_id := "") -> Dictionary:
	if not allowed():
		return {}
	op = "spin " + wheel_id
	var receipt := super(now,wheel_id)
	op = ""
	if not receipt.is_empty():
		forced_prize = ""
		forced_wheel = ""
		forced_option = -1
	return receipt

## Next spin of `wheel_id` lands on `category` (and `option` when >= 0). Cleared after a saved spin.
func force_prize(wheel_id: String, category := "", option := -1) -> bool:
	if not allowed() or busy:
		return false
	if not category.is_empty() and Crystal.category_index(wheel_id,category) < 0:
		return false
	forced_wheel = wheel_id
	forced_prize = category
	forced_option = option
	return true

## MAGIC balance for tests (0..200).
func set_magic(points: int) -> bool:
	if not allowed() or busy or points < 0 or points > Crystal.magic_cap():
		return false
	var next := state.duplicate(true)
	next.wallet.magic_points = points
	op = "magic=%d" % points
	return _commit(next)

## Enough MAGIC for a wheel (DEBUG shortcut used by the visual tests).
func charge_crystal(wheel_id := "blue") -> bool:
	return set_magic(maxi(Crystal.magic(state),Crystal.cost(wheel_id)))

func set_chests(wood: int, silver: int, gold: int, legendary := -1) -> bool:
	if not allowed() or busy or mini(wood,mini(silver,gold)) < 0:
		return false
	var next := state.duplicate(true)
	next.chests = {"wood":wood,"silver":silver,"gold":gold,"legendary":maxi(0,legendary) if legendary >= 0 else int(next.chests.get("legendary",0))}
	op = "set_chests"
	return _commit(next)

## Adds a money chest with a chosen value (DEBUG), fixed to the current village.
func add_money_chest(coins: int) -> bool:
	if not allowed() or busy or coins < 1:
		return false
	var next := state.duplicate(true)
	Crystal.empty_fields(next)
	next.money_chest_seq = int(next.money_chest_seq) + 1
	next.money_chests.append({"id":int(next.money_chest_seq),"coins":coins,"village":ECONOMY.village_index,"source":"debug"})
	op = "money_chest %d" % coins
	return _commit(next)

## Many spins of one wheel on an in-memory copy, through the same transaction. The profile is untouched.
func simulate_spins(count: int, seed_value := 3001, wheel_id := "blue") -> Dictionary:
	if not allowed() or count < 1 or count > 100000 or Crystal.wheel(wheel_id).is_empty():
		return {}
	var trial = get_script().new(true)
	trial.state = state.duplicate(true)
	trial.state.last_spin = {}
	trial.rng.seed = seed_value
	var report := {"spins":0,"seed":seed_value,"wheel":wheel_id,"prizes":{},"expected_percent":{},"observed_percent":{},
		"energy_added":0,"chests":Crystal.empty_chests(),"money_chests":0,"double_grants":0}
	for item: Dictionary in Crystal.categories(wheel_id):
		report.prizes[item.id] = 0
		report.expected_percent[item.id] = snappedf(Crystal.probability(wheel_id,item.id)*100.0,0.01)
	for i in range(count):
		trial.state.wallet.magic_points = Crystal.cost(wheel_id)
		trial.state.energy = 0
		var receipt: Dictionary = trial.spin_wheel(-1,wheel_id)
		if receipt.is_empty():
			return {"error":trial.error if not trial.error.is_empty() else trial.last_refusal}
		# A second request before the first is acknowledged must be refused.
		trial.state.wallet.magic_points = Crystal.cost(wheel_id)
		if not trial.spin_wheel(-1,wheel_id).is_empty():
			report.double_grants += 1
		trial.acknowledge_spin(int(receipt.id))
		report.prizes[receipt.category] += 1
		report.spins += 1
		match str(receipt.kind):
			"energy": report.energy_added += int(receipt.credited)
			"chest": report.chests[receipt.chest] += 1
			"money_chest": report.money_chests += 1
	for id: String in report.prizes:
		report.observed_percent[id] = snappedf(100.0*report.prizes[id]/maxf(1.0,report.spins),0.01)
	return report

func force_pair(pair: Vector2i) -> bool:
	if not allowed() or busy or mini(pair.x,pair.y)<1 or maxi(pair.x,pair.y)>6:
		return false
	forced_pair = pair
	return true

func roll(now := -1, multiplier := 1) -> Dictionary:
	if not allowed():
		return {}
	op = "roll x%d" % multiplier
	recording = true
	var receipt := super(now,multiplier)
	recording = false
	op = ""
	if not receipt.is_empty():
		forced_pair = Vector2i.ZERO
	return receipt

func set_resource(key: String, value: int, additive := false) -> bool:
	if not allowed() or busy or value < 0:
		return false
	var next := state.duplicate(true)
	if key == "energy":
		next.energy = clampi(value + (int(next.energy) if additive else 0),0,RULES.energy_max)
		next.tick = int(Time.get_unix_time_from_system())
	elif next.wallet.has(key):
		next.wallet[key] = mini(Crystal.magic_cap() if key == "magic_points" else 1000000000,value + (int(next.wallet[key]) if additive else 0))
	else:
		return false
	return _commit(next)

## Village shields, 0..capacity (Etapa 4.4).
func set_shields(value: int) -> bool:
	if not allowed() or busy or value < 0 or value > ECONOMY.shield_capacity:
		return false
	var next := state.duplicate(true)
	next.shields = value
	op = "shields=%d" % value
	return _commit(next)

## First tile of a kind on the current loop, for forced landings in the Developer Panel.
func tile_of_kind(type: String) -> int:
	var tiles := ECONOMY.tiles_of(type,RULES.tile_count)
	return tiles[0] if not tiles.is_empty() else -1

func teleport(tile: int) -> bool:
	if not allowed() or busy or tile < 0 or tile >= RULES.tile_count:
		return false
	var next := state.duplicate(true)
	next.board_position_index = tile
	next.last_roll = {}
	return _commit(next)

func set_level(slot: int, level: int) -> bool:
	if not allowed() or busy or slot < 0 or slot >= 6 or level < 0 or level > max_level(slot):
		return false
	var next := state.duplicate(true)
	next.levels[slot] = level
	# Damage can never exceed the built level.
	next.damage[slot] = mini(int(next.damage[slot]),mini(level,ECONOMY.max_damage))
	op = "level %d=%d" % [slot,level]
	return _commit(next)

## Direct damage for tests (0..2, at most the built level). No shield is used: this is not an attack.
func set_damage(slot: int, count: int) -> bool:
	if not allowed() or busy or slot < 0 or slot >= 6 or count < 0 or count > mini(ECONOMY.max_damage,int(state.levels[slot])):
		return false
	var next := state.duplicate(true)
	next.damage[slot] = count
	op = "damage %d=%d" % [slot,count]
	return _commit(next)

## A complete simulated attack (shield first, Mine rule), through the prepared Etapa 4.7 path.
func simulate_attack(slot: int) -> Dictionary:
	if not allowed():
		return {}
	op = "attack %d" % slot
	var receipt := resolve_attack(slot)
	op = ""
	return receipt

# ---- Attacks and heists (Etapa 4.7) ------------------------------------------------------------

func _draw_heist() -> String:
	return Raids.draw_heist(rng,forced_heist if allowed() else "")

func force_heist(id: String) -> bool:
	if not allowed() or busy or (not id.is_empty() and Raids.heist_outcome(id).is_empty()):
		return false
	forced_heist = id
	return true

## Lands on the nearest ATAC / JAF tile at `multiplier` with enough energy (DEBUG): one real roll.
func prepare_action(kind: String, multiplier := 1, tile := -1) -> Dictionary:
	if not allowed() or busy or not pending_action().is_empty():
		last_refusal = "Există deja o acțiune în așteptare." if not pending_action().is_empty() else ""
		return {}
	var target := tile if tile >= 0 and ECONOMY.kind(tile,RULES.tile_count) == kind else tile_of_kind(kind)
	if target < 0 or not force_landing(target):
		return {}
	var need := RULES.roll_cost(multiplier)
	if int(state.energy) < need and not set_resource("energy",need):
		return {}
	op = "%s x%d" % [kind,multiplier]
	var receipt := roll(-1,multiplier)
	op = ""
	busy = false
	forced_pair = Vector2i.ZERO
	return receipt

## Points the pending action at another fictional village (DEBUG "alege satul").
func choose_village(id: String) -> bool:
	if not allowed() or busy or pending_action().is_empty() or Raids.find_village(state,id).is_empty():
		return false
	var next := state.duplicate(true)
	next.pending_action.village_id = id
	op = "village %s" % id
	return _commit(next)

## Edits one fictional village for tests: shields, coins, or damage of one building (within limits).
func set_village(id: String, field: String, value: int, slot := -1) -> bool:
	if not allowed() or busy:
		return false
	var next := state.duplicate(true)
	_add_raid_fields(next)
	Raids.ensure_villages(next,rng,clock())
	var village := Raids.find_village(next,id)
	if village.is_empty():
		return false
	match field:
		"shields":
			if value < 0 or value > int(Raids.village_rules().shields_max):
				return false
			village.shields = value
		"coins":
			if value < 0:
				return false
			village.coins_max = maxi(int(village.coins_max),value)
			village.coins = value
		"damage":
			if slot < 0 or slot >= 6 or value < 0 or value > mini(ECONOMY.max_damage,int(village.levels[slot])):
				return false
			village.damage[slot] = value
		"level":
			if slot < 0 or slot >= 6 or value < 0 or value > max_level(slot):
				return false
			village.levels[slot] = value
			village.damage[slot] = mini(int(village.damage[slot]),mini(value,ECONOMY.max_damage))
		_:
			return false
	village.updated = clock()
	op = "village %s %s=%d" % [id,field,value]
	return _commit(next)

## Creates the fictional villages now (normally done by the first ATAC / JAF roll).
func ensure_villages_now() -> bool:
	if not allowed() or busy:
		return false
	var next := state.duplicate(true)
	_add_raid_fields(next)
	Raids.ensure_villages(next,rng,clock())
	return _commit(next)

## DEBUG only: drops the pending action without any reward (test "abandon"). Never in Release.
func cancel_action() -> bool:
	if not allowed() or busy or pending_action().is_empty():
		return false
	var next := state.duplicate(true)
	next.pending_action = {}
	op = "cancel action"
	return _commit(next)

## Heist outcome distribution with the real draw, on a copy (nothing is saved).
func simulate_heists(count: int, seed_value: int) -> Dictionary:
	var local := RandomNumberGenerator.new()
	local.seed = seed_value
	var seen := {}
	for item: Dictionary in Raids.heist_outcomes():
		seen[item.id] = 0
	for i in range(count):
		var id := Raids.draw_heist(local)
		seen[id] = int(seen[id]) + 1
	return seen

func raid_log_text() -> String:
	var lines := PackedStringArray()
	var log: Array = state.get("raid_log",[])
	for i in range(log.size() - 1,-1,-1):
		var e: Dictionary = log[i]
		var when := Time.get_datetime_string_from_unix_time(int(e.get("time",0)),true)
		var what := "%s → %s · %s" % [str(e.get("attacker","")),str(e.get("victim","satul tău")),str(e.get("building",""))]
		var tag := "[TEST] " if str(e.get("source","")) == "test" else ("[SAT FICTIV] " if str(e.get("source","")) == "fictional" else "")
		var outcome := str(e.get("result",""))
		if str(e.get("kind","")) == "heist":
			outcome = "jaf %s · -%d monede victimei" % [outcome,int(e.get("coins_lost",0))]
		else:
			outcome = ("scut folosit" if bool(e.get("shield_used",false)) else "avarie %d/2" % int(e.get("damage_after",0)))
		lines.append("%s%s · %s · %s" % [tag,when,what,outcome])
	return "\n".join(lines) if not lines.is_empty() else "Jurnalul satului este gol."

## Moves the running Mine cycle so it ends now (keeps its 24 h length and its id).
func finish_mine_cycle() -> bool:
	if not allowed() or busy or state.mine.state != "producing":
		return false
	var now := Energy.effective_now(state,clock())
	var next := state.duplicate(true)
	next.mine.end = now
	next.mine.start = now - ECONOMY.mine_cycle_seconds
	op = "mine_finish"
	return _commit(next)

func save_manual() -> bool:
	return allowed() and not busy and _commit(state.duplicate(true))

func write_json(filename: String, data: Dictionary) -> bool:
	if not allowed() or filename not in ["checkpoint.json","diagnostic.json"]:
		return false
	var path := ROOT+filename
	var file := FileAccess.open(path+".tmp",FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(data,"  "))
	file.flush()
	var ok := file.get_error() == OK
	file.close()
	return ok and DirAccess.rename_absolute(path+".tmp",path) == OK

func checkpoint() -> bool:
	return not busy and write_json("checkpoint.json",state)

func restore_checkpoint() -> bool:
	if not allowed() or busy:
		return false
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(ROOT+"checkpoint.json")) if FileAccess.file_exists(ROOT+"checkpoint.json") else null
	if not _valid_board(data):
		error = "Checkpoint absent sau invalid."
		return false
	forced_pair = Vector2i.ZERO
	return _commit(typed(data))

func reset_profile(confirmed: bool) -> bool:
	if not allowed() or busy or not confirmed:
		return false
	var fresh = get_script().new(true)
	var next: Dictionary = fresh.state.duplicate(true)
	next.debug_history = []
	next.debug_log = []
	next.debug_skew = 0
	next.debug_regen_off = false
	forced_pair = Vector2i.ZERO
	forced_prize = ""
	forced_rarity = ""
	forced_heist = ""
	return _commit(next)

func set_future(charge: int, later: bool, prize: String) -> bool:
	if not allowed() or busy or charge < 0 or charge > 100 or prize not in FUTURE.data.prizes:
		return false
	var next := state.duplicate(true)
	next.debug_future = {"charge":charge,"later":later,"next_prize":prize,
		"threshold":int(FUTURE.data.later_rolls if later else FUTURE.data.first_rolls)}
	return _commit(next)

func energy_overflow_test(value: int) -> Dictionary:
	if not allowed():
		return {}
	var trial = get_script().new(true)
	trial.state = state.duplicate(true)
	trial.state.energy = clampi(value,101,10000)
	trial.state.board_position_index = 0
	trial.state.last_roll = {}
	trial.state.pending_action = {}
	trial.state.debug_regen_off = false
	trial.force_pair(Vector2i(1,1))
	var before: int = trial.state.energy
	var receipt: Dictionary = trial.roll()
	return {"before":before,"after":trial.state.energy,"receipt":receipt,
		"note":"Test izolat în memorie: de peste 100 se scade costul aruncării; căsuța de destinație (2) este de construcție."}

# ---- Energy and clock -------------------------------------------------------------------------

func set_energy(value: int) -> bool:
	if not allowed() or busy or value < 0 or value > RULES.energy_hard_cap:
		return false
	var next := state.duplicate(true)
	next.energy = value
	next.tick = clock()
	op = "set_energy"
	return _commit(next)

func set_regen(enabled: bool) -> bool:
	if not allowed() or busy:
		return false
	var next := state.duplicate(true)
	next.debug_regen_off = not enabled
	next.tick = clock()
	op = "regen_on" if enabled else "regen_off"
	return _commit(next)

func regen_enabled() -> bool:
	return not bool(state.get("debug_regen_off",false))

## Moves the simulated clock forward, then credits regeneration through the normal rules.
func advance_time(seconds: int) -> bool:
	if not allowed() or busy or seconds <= 0:
		return false
	var next := state.duplicate(true)
	next.debug_skew = int(next.get("debug_skew",0)) + seconds
	op = "time+%ds" % seconds
	if not _commit(next):
		return false
	regenerate()
	return true

func regen_info() -> Dictionary:
	var now := clock()
	return {"energy":int(state.energy),"enabled":regen_enabled(),"to_next":Energy.seconds_to_next(state,now),
		"to_full":Energy.seconds_to_full(state,now),"interval":Energy.interval(),"skew":int(state.get("debug_skew",0))}

# ---- Dice and path ----------------------------------------------------------------------------

## Prepares one roll that stops exactly on `tile`. Moves Lerik closer without a reward when the
## tile is not 2..12 steps ahead. The roll itself uses the normal transaction.
func force_landing(tile: int) -> bool:
	if not allowed() or busy or tile < 0 or tile >= RULES.tile_count:
		return false
	var need := posmod(tile - int(state.board_position_index),RULES.tile_count)
	if need < 2 or need > 12:
		if not teleport(posmod(tile - 7,RULES.tile_count)):
			return false
		need = 7
	var first := maxi(1,need - 6)
	return force_pair(Vector2i(first,need - first))

# ---- Chests -----------------------------------------------------------------------------------

func add_chests(kind: String, count: int) -> bool:
	if not allowed() or busy or kind not in Crystal.CHEST_KINDS or count < 1:
		return false
	var next := state.duplicate(true)
	next.chests[kind] = mini(1000000,int(next.chests[kind]) + count)
	op = "chest+%d %s" % [count,kind]
	return _commit(next)

## Compares the memory state with what a fresh load from disk returns.
func verify_saved() -> Dictionary:
	if not allowed() or memory_only:
		return {}
	var disk = get_script().new()
	var same: bool = disk.state == state
	var diff := PackedStringArray()
	for key in state:
		if not disk.state.has(key) or disk.state[key] != state[key]:
			diff.append(str(key))
	return {"identical":same,"different_fields":diff,"disk_seq":int(disk.state.get("seq",-1)),"seq":int(state.seq),
		"chests_disk":disk.state.get("chests",{}),"chests":state.chests}

# ---- Events -----------------------------------------------------------------------------------

func start_event(id: String, now := -1) -> bool:
	op = "event_start"
	var ok := super(id,now) if allowed() else false
	op = ""
	return ok

func claim_event_reward(milestone_id: String, now := -1) -> Dictionary:
	if not allowed():
		return {}
	op = "claim " + milestone_id
	var receipt := super(milestone_id,now)
	op = ""
	return receipt

## Removes the running event without archiving. `history` also clears the archive.
func stop_event(history := false) -> bool:
	if not allowed() or busy:
		return false
	var next := state.duplicate(true)
	next.event = {}
	if history:
		next.event_history = []
	op = "event_stop"
	return _commit(next)

func set_event_points(points: int) -> bool:
	if not allowed() or busy or points < 0 or points > 1000000 or state.event.is_empty():
		return false
	var next := state.duplicate(true)
	next.event.points = points
	op = "event_points=%d" % points
	return _commit(next)

## Same points rule as a real landing, without moving Lerik and without the tile reward.
func simulate_event_landing(kind: String) -> int:
	if not allowed() or busy:
		return -1
	var next := state.duplicate(true)
	var gained := Events.award_landing(next,kind,clock())
	op = "event_landing " + kind
	return gained if _commit(next) else -1

func force_milestone(milestone_id: String) -> bool:
	if not allowed() or busy or state.event.is_empty():
		return false
	var item := Events.milestone(Events.definition(str(state.event.id)),milestone_id)
	return not item.is_empty() and set_event_points(maxi(int(state.event.points),int(item.points)))

## stage "claiming": just past the end of the event. stage "closed": past the claim window.
func expire_event(stage: String) -> bool:
	if not allowed() or busy or state.event.is_empty():
		return false
	var target := int(state.event.end) + 1
	if stage == "closed":
		target += Events.grace_seconds()
	var delta := target - clock()
	if delta <= 0:
		return false
	return advance_time(delta)

## Two claims of the same reward on an isolated copy. The profile is not modified.
func duplicate_claim_test(milestone_id: String) -> Dictionary:
	if not allowed() or state.event.is_empty():
		return {}
	var trial = get_script().new(true)
	trial.state = state.duplicate(true)
	var now: int = clock()
	var def := Events.definition(str(trial.state.event.id))
	var item := Events.milestone(def,milestone_id)
	if item.is_empty():
		return {}
	trial.state.event.points = maxi(int(trial.state.event.points),int(item.points))
	trial.state.event.claimed.erase(milestone_id)
	var before_energy: int = trial.state.energy
	var first: Dictionary = trial.claim_event_reward(milestone_id,now)
	var after_first: Dictionary = trial.state.duplicate(true)
	var second: Dictionary = trial.claim_event_reward(milestone_id,now)
	return {"first_granted":not first.is_empty(),"second_refused":second.is_empty(),
		"state_unchanged_by_second":trial.state == after_first,"first_receipt":first,
		"energy_gain":int(after_first.energy) - before_energy}

# ---- Selective reset, history -----------------------------------------------------------------

const RESET_PARTS := {"raids":"Atacuri, jafuri și sate fictive","energy":"Energie","chests":"Cufere","cards":"Cărți și deschideri","crystal":"Super Cristal","event":"Evenimente",
	"position":"Poziție și ture","levels":"Niveluri clădiri","wallet":"Solduri","clock":"Ceas simulat"}

func reset_part(part: String, confirmed: bool) -> bool:
	if not allowed() or busy or not confirmed or not RESET_PARTS.has(part):
		return false
	var fresh = get_script().new(true)
	var base: Dictionary = fresh.state
	var next := state.duplicate(true)
	match part:
		"energy":
			next.energy = base.energy
			next.tick = clock()
			next.debug_regen_off = false
		"chests":
			next.chests = Crystal.empty_chests()
			next.money_chests = []
		"cards":
			next.cards = {}
			next.chests_opened = 0
			next.last_open = {}
			forced_rarity = ""
		"crystal":
			next.crystal_charge = 0
			next.crystal_activations = 0
			next.wallet.magic_points = 0
			next.last_spin = {}
			forced_prize = ""
			forced_wheel = ""
		"event":
			next.event = {}
			next.event_history = []
		"position":
			next.board_position_index = 0
			next.laps = 0
			next.last_roll = {}
			forced_pair = Vector2i.ZERO
		"levels":
			next.levels = base.levels.duplicate()
		"wallet":
			next.wallet = base.wallet.duplicate()
		"clock":
			next.debug_skew = 0
		"raids":
			next.villages = []
			next.pending_action = {}
			next.last_action = {}
			next.raid_log = []
			next.action_seq = 0
			next.village_seq = 0
			forced_heist = ""
	op = "reset_" + part
	return _commit(next)

func spin_history_text() -> String:
	var lines := PackedStringArray()
	var log: Array = state.get("debug_log",[])
	for i in range(log.size() - 1,-1,-1):
		var e: Dictionary = log[i]
		if str(e.op).begins_with("spin"):
			lines.append("Rotire #%d · %s · %s · MAGIE %d · energie %d · cufere %s" % [int(e.spin_id),str(e.op).trim_prefix("spin ").strip_edges(),str(e.prize),
				int(e.get("magic",0)),int(e.energy),str(e.chests)])
	return "\n".join(lines) if not lines.is_empty() else "Nicio rotire în istoricul acestui profil."

func history_text() -> String:
	var lines := PackedStringArray()
	var log: Array = state.get("debug_log",[])
	for i in range(log.size() - 1,-1,-1):
		var e: Dictionary = log[i]
		lines.append("#%d %s · căsuța %d · energie %d · monede %d · MAGIE %d · cufere %s · puncte eveniment %d" % [int(e.seq),e.op,int(e.tile),
			int(e.energy),int(e.coins),int(e.get("magic",0)),str(e.chests),int(e.event_points)])
	return "\n".join(lines) if not lines.is_empty() else "Nicio tranzacție înregistrată în acest profil."

func typed(value: Variant) -> Variant:
	if value is Dictionary:
		var result := {}
		for key in value:
			result[key] = typed(value[key])
		return result
	if value is Array:
		var result := []
		for item in value:
			result.append(typed(item))
		return result
	if value is float and value == floor(value):
		return int(value)
	return value

func _valid_board(value: Variant) -> bool:
	if not super(value):
		return false
	var history: Variant = value.get("debug_history",[])
	var future: Variant = value.get("debug_future",{})
	var log: Variant = value.get("debug_log",[])
	return history is Array and history.size() <= 30 and future is Dictionary and log is Array and log.size() <= LOG_LIMIT
