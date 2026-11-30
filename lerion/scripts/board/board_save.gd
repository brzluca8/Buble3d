extends "res://scripts/save_game.gd"

const Legacy := preload("res://scripts/crystal/progress.gd")
const Dice := preload("res://scripts/board/dice_roll.gd")
const RULES := preload("res://assets/board/rules.tres")
const ECONOMY := preload("res://assets/board/economy.tres")
const Crystal := preload("res://scripts/crystal/super_crystal_service.gd")
const Energy := preload("res://scripts/economy/energy_service.gd")
const Events := preload("res://scripts/economy/event_service.gd")
const Cards := preload("res://scripts/economy/card_service.gd")
const Raids := preload("res://scripts/economy/raid_service.gd")
const WALLET := ["coins","build_points","fragments","tickets"]
const VERSION := 11
## Why the last roll request was refused (not enough energy, invalid multiplier). Empty after a roll.
var last_refusal := ""


## The only place that reads the device clock. The developer profile adds its simulated offset;
## tests and a future server client pass `now` explicitly.
func clock(now := -1) -> int:
	return now if now >= 0 else int(Time.get_unix_time_from_system())


func _init(prefix := "user://satul_trasnitilor", now := -1) -> void:
	now = clock(now)
	save_prefix = prefix + "_board_v3"
	cfg = preload("res://CONFIG_PROTOTIP.json").data.duplicate(true)
	cfg.energy.max = RULES.energy_max
	cfg.energy.regenerate_one_per_minutes = RULES.regeneration_seconds / 60.0 / maxf(1.0, RULES.regen_amount)
	cfg.activation.energy_cost = RULES.energy_cost
	# Etapa 4.5: building prices come from the economy resource (levels 1..5). The V2 prototype file
	# keeps its own 3-level table for the legacy mode. `max_level` here is only the highest level of
	# any building; every check uses the per-building limit `max_level(slot)` (the Mine stops at 3).
	var costs := {}
	for target in range(1,ECONOMY.upgrade_costs.size() + 1):
		costs[str(target)] = ECONOMY.upgrade_cost(target)
	cfg.buildings.costs_to_reach_level = costs
	var highest := 0
	for id: String in ECONOMY.building_rules:
		highest = maxi(highest,ECONOMY.max_level(id))
	cfg.buildings.max_level = highest
	var found := false
	var loaded_path := ""
	for slot in range(2):
		var path := _path(slot)
		if not FileAccess.file_exists(path):
			continue
		found = true
		var reader := JSON.new()
		if reader.parse(FileAccess.get_file_as_string(path)) == OK and _valid_board(reader.data):
			if state.is_empty() or reader.data.seq > state.seq:
				state = reader.data
				loaded_path = path
		else:
			recovery_notice = "O copie a salvării V3 este deteriorată."
	if state.is_empty():
		if found:
			error = "Salvarea V3 necesită recuperare. Copiile existente sunt păstrate."
			return
		# Migration is read-only, even when regeneration is due in the old save.
		var legacy := Legacy.new(prefix,now,true)
		if legacy.state.is_empty() or (legacy.state.seq == 0 and not legacy.recovery_notice.is_empty()):
			error = "Progresul V2 necesită recuperare înainte de migrare."
			return
		var old := legacy.state
		state = {"seq":0}
		var next := {"version":VERSION,"mode":"board_v3","seq":0,"wallet":old.wallet.duplicate(),
			"energy":old.energy,"tick":old.tick,"levels":old.levels.duplicate(),
			"board_position_index":0,"tile_count":RULES.tile_count,"laps":0,"last_roll":{},
			"crystal_charge":0,"super_crystal_remaining_landings":0}
		_add_crystal_fields(next)
		_add_event_fields(next)
		Cards.empty_fields(next)
		next.wallet.quest_tokens = 0
		_add_board_fields(next)
		_add_building_fields(next)
		_add_crystal_v10_fields(next)
		_add_raid_fields(next)
		if not _commit(next):
			state.clear()
			return
		recovery_notice = legacy.recovery_notice
	if state.version == 3:
		var backup := save_prefix + ".stage1.bak"
		if not FileAccess.file_exists(backup):
			var temp := backup + ".tmp"
			if DirAccess.copy_absolute(loaded_path, temp) != OK or DirAccess.rename_absolute(temp, backup) != OK:
				error = "Copia pentru migrare nu a putut fi salvată."
				state.clear()
				return
		var migrated := state.duplicate(true)
		migrated.version = VERSION
		migrated.wallet.quest_tokens = int(migrated.wallet.get("quest_tokens", 0))
		_add_crystal_fields(migrated)
		_add_event_fields(migrated)
		Cards.empty_fields(migrated)
		_add_board_fields(migrated)
		_add_building_fields(migrated)
		_add_crystal_v10_fields(migrated)
		_add_raid_fields(migrated)
		if not _commit(migrated):
			state.clear()
			return
	if state.version < VERSION:
		# Versions 4 and 5 only lack fields that default to neutral values (Super Crystal,
		# events, clock mark). The file is rewritten by the next real transaction, never by loading.
		# Version 7 only lacks the Etapa 4.4 shields and magic points (neutral defaults).
		state.version = VERSION
		_add_crystal_fields(state)
		_add_event_fields(state)
		Cards.empty_fields(state)
		_add_board_fields(state)
		_add_building_fields(state)
		_add_crystal_v10_fields(state)
		_add_raid_fields(state)
	state.wallet.quest_tokens = int(state.wallet.quest_tokens)
	# JSON numbers are doubles. Restore integer resource and movement counters.
	for field: String in ["version","energy","seq","tick","laps","board_position_index","tile_count","crystal_charge","super_crystal_remaining_landings"]:
		state[field] = int(state[field])
	for key: String in WALLET:
		state.wallet[key] = int(state.wallet[key])
	state.wallet.magic_points = int(state.wallet.magic_points)
	state.shields = int(state.shields)
	for i in range(6):
		state.damage[i] = int(state.damage[i])
	for field: String in ["cycle_id","start","end","level_at_start"]:
		state.mine[field] = int(state.mine[field])
	for field: String in ["cycle_id","crystals","level_at_start","functional","time"]:
		if state.mine.last_collect.has(field):
			state.mine.last_collect[field] = int(state.mine.last_collect[field])
	var last: Dictionary = state.last_roll
	for field: String in ["a","b","from","start_coins","multiplier","energy_cost"]:
		if last.has(field):
			last[field] = int(last[field])
	if last.has("landing") and not last.landing.is_empty():
		for field: String in ["amount","base","multiplier","requested","shields","bonus_percent","action_id"]:
			if last.landing.has(field):
				last.landing[field] = int(last.landing[field])
	for i in range(6):
		state.levels[i] = int(state.levels[i])
	state.crystal_activations = int(state.crystal_activations)
	for kind: String in Crystal.CHEST_KINDS:
		state.chests[kind] = int(state.chests[kind])
	for field: String in ["id","amount","base_amount","bonus_percent","version","option","coins","village","credited","cost","magic_before","magic_after"]:
		if state.last_spin.has(field):
			state.last_spin[field] = int(state.last_spin[field])
	state.money_chest_seq = int(state.money_chest_seq)
	_cast_raid_fields(state)
	for chest: Dictionary in state.money_chests:
		for field: String in ["id","coins","village"]:
			chest[field] = int(chest[field])
	state.clock_mark = int(state.clock_mark)
	state.chests_opened = int(state.chests_opened)
	for id: String in state.cards:
		state.cards[id] = int(state.cards[id])
	if not state.last_open.is_empty():
		state.last_open.id = int(state.last_open.id)
		for field: String in ["coins","money_id","village"]:
			if state.last_open.has(field):
				state.last_open[field] = int(state.last_open[field])
		for i in range(state.last_open.counts.size()):
			state.last_open.counts[i] = int(state.last_open.counts[i])
	for field: String in ["start","end","points"]:
		if state.event.has(field):
			state.event[field] = int(state.event[field])
	for receipt: Dictionary in state.event.get("claims", []):
		for field: String in ["amount","base_amount","bonus_percent"]:
			receipt[field] = int(receipt.get(field, 0))
		if receipt.has("credited"):
			receipt.credited = int(receipt.credited)
	if state.last_roll.has("event_points"):
		state.last_roll.event_points = int(state.last_roll.event_points)
	# Keep the closest equivalent tile when tuning the length of the circuit.
	if int(state.tile_count) != RULES.tile_count:
		var next := state.duplicate(true)
		next.board_position_index = roundi(float(next.board_position_index) * RULES.tile_count / next.tile_count) % RULES.tile_count
		next.tile_count = RULES.tile_count
		next.last_roll = {}
		if not _commit(next):
			state.clear()
			return
	regenerate(now)


func _valid_board(s: Variant) -> bool:
	if not s is Dictionary or not s.has_all(["mode","version","seq","energy","tick","wallet","levels","board_position_index","tile_count","laps","last_roll","crystal_charge","super_crystal_remaining_landings"]):
		return false
	if s.mode != "board_v3" or not (s.version >= 3 and s.version <= VERSION) or not _integer(s.seq) or not _integer(s.tick) or not _integer(s.energy,Crystal.energy_limit()) or not _integer(s.laps):
		return false
	if not _integer(s.tile_count,36) or s.tile_count < 30 or not _integer(s.board_position_index,int(s.tile_count)-1):
		return false
	if not s.wallet is Dictionary or not s.levels is Array or s.levels.size() != 6 or not s.last_roll is Dictionary:
		return false
	if (s.version >= 4 or s.wallet.has("quest_tokens")) and not _integer(s.wallet.get("quest_tokens")):
		return false
	for key: String in WALLET:
		if not _integer(s.wallet.get(key)):
			return false
	for slot in range(6):
		if not _integer(s.levels[slot],max_level(slot)):
			return false
	if not s.last_roll.is_empty():
		var r: Dictionary = s.last_roll
		if not r.has_all(["a","b","from"]) or not _integer(r.a,6) or not _integer(r.b,6) or mini(int(r.a),int(r.b)) < 1 or not _integer(r.from,int(s.tile_count)-1):
			return false
		if (int(r.from) + int(r.a) + int(r.b)) % int(s.tile_count) != s.board_position_index:
			return false
		if r.has("landing") or r.has("start_coins"):
			if not _integer(r.get("start_coins")) or not r.get("landing") is Dictionary:
				return false
			if int(s.board_position_index) == 0:
				if not r.landing.is_empty():
					return false
			elif r.landing.has("action"):
				# Etapa 4.4: attack and heist tiles record the action only; they pay nothing yet.
				if not ECONOMY.ACTIONS.has(r.landing.action) or int(r.landing.get("amount",-1)) != 0:
					return false
			elif not ECONOMY.UNITS.has(r.landing.get("resource")) or not _integer(r.landing.get("amount")):
				return false
		if r.has("multiplier") and (not _integer(r.multiplier) or not RULES.valid_multiplier(int(r.multiplier))):
			return false
	if s.version >= 5 and not Crystal.valid_fields(s,_integer):
		return false
	if s.version >= 6 and not Events.valid_fields(s,_integer):
		return false
	if s.version >= 7 and not Cards.valid_fields(s,_integer):
		return false
	if s.version >= 8 and (not _integer(s.get("shields"),ECONOMY.shield_capacity) or not _integer(s.wallet.get("magic_points"))):
		return false
	if s.version >= 9 and not _valid_buildings(s):
		return false
	if s.version >= 11 and not _valid_raids(s):
		return false
	# crystal_charge is the retired roll counter (Etapele 3.0–4.5): kept for old saves, no longer used.
	if s.version >= 10 and not _integer(s.wallet.get("magic_points"),Crystal.magic_cap()):
		return false
	return _integer(s.crystal_charge,LEGACY_CHARGE_MAX) and _integer(s.super_crystal_remaining_landings,3)


## Etapa 4.7 fields: the pending social action (attack / heist) saved with the roll, the last action
## receipt, the fictional villages (persistent), and the village journal. Nothing is generated here:
## villages are created inside the first roll that needs one.
func _add_raid_fields(s: Dictionary) -> void:
	for field: String in ["pending_action","last_action"]:
		if not s.has(field):
			s[field] = {}
	for field: String in ["villages","raid_log"]:
		if not s.has(field):
			s[field] = []
	for field: String in ["action_seq","village_seq"]:
		if not s.has(field):
			s[field] = 0


const ACTION_INTS := ["id","multiplier","tile","created","slot","base","coins","stolen","inn_percent","inn_bonus","total",
	"damage_before","damage_after","functional_before","functional_after","shields_before","shields_after","time",
	"victim_coins_before","victim_coins_after","event_points"]

func _cast_raid_fields(s: Dictionary) -> void:
	s.action_seq = int(s.action_seq)
	s.village_seq = int(s.village_seq)
	if s.pending_action.get("spin") is Dictionary:
		for field: String in ["base","time"]:
			if s.pending_action.spin.has(field):
				s.pending_action.spin[field] = int(s.pending_action.spin[field])
	for receipt: Dictionary in [s.pending_action,s.last_action]:
		for field: String in ACTION_INTS:
			if receipt.has(field):
				receipt[field] = int(receipt[field])
		if receipt.get("event") is Dictionary and receipt.event.has("multiplier"):
			receipt.event.multiplier = int(receipt.event.multiplier)
	for village: Dictionary in s.villages:
		for field: String in ["shields","coins","coins_max","updated","tint","visits"]:
			village[field] = int(village.get(field,0))
		for slot in range(6):
			village.levels[slot] = int(village.levels[slot])
			village.damage[slot] = int(village.damage[slot])
	for entry: Dictionary in s.raid_log:
		for field: String in ACTION_INTS:
			if entry.has(field):
				entry[field] = int(entry[field])


func _valid_raids(s: Dictionary) -> bool:
	if not s.get("pending_action") is Dictionary or not s.get("last_action") is Dictionary or not s.get("villages") is Array or not s.get("raid_log") is Array:
		return false
	if not _integer(s.get("action_seq")) or not _integer(s.get("village_seq")):
		return false
	var pending: Dictionary = s.pending_action
	if not pending.is_empty() and (pending.get("kind") not in Raids.KINDS or not _integer(pending.get("id")) or not RULES.valid_multiplier(int(pending.get("multiplier",0))) or not pending.get("village_id") is String):
		return false
	if not pending.is_empty() and pending.has("candidates") and (not pending.candidates is Array or pending.candidates.is_empty() or not pending.candidates.all(func(c: Variant) -> bool: return c is String)):
		return false
	if not pending.is_empty() and pending.has("spin"):
		var spin: Variant = pending.spin
		if not spin is Dictionary or not spin.get("reels") is Array or Raids.outcome_of(spin.reels) != str(spin.get("outcome","")) or not _integer(spin.get("base")):
			return false
	var done: Dictionary = s.last_action
	if not done.is_empty() and (done.get("kind") not in Raids.KINDS or not _integer(done.get("id")) or not _integer(done.get("total")) or not done.get("presented") is bool):
		return false
	for village: Variant in s.villages:
		if not Raids.valid_village(village,_integer):
			return false
	return s.raid_log.size() <= int(Raids.config().journal_limit)


## Etapa 4.6 fields: legendary chests, money chests (fixed value), album data, MAGIC within the cap.
## The old roll-based crystal charge is not converted into MAGIC (no approved rule); points above the
## new 200 cap (possible in 4.4/4.5 saves) are trimmed once and the trimmed amount is recorded.
const LEGACY_CHARGE_MAX := 100

func _add_crystal_v10_fields(s: Dictionary) -> void:
	Crystal.empty_fields(s)
	Cards.empty_fields(s)
	var points := int(s.wallet.get("magic_points",0))
	if points > Crystal.magic_cap():
		s.magic_trimmed_at_migration = points - Crystal.magic_cap()
		s.wallet.magic_points = Crystal.magic_cap()


## Etapa 4.5 fields: damage per building (0..2, never above the built level) and the Mine cycle.
## Old saves start undamaged, with an idle Mine and nothing produced retroactively.
func _add_building_fields(s: Dictionary) -> void:
	if not s.has("damage"):
		s.damage = [0,0,0,0,0,0]
	if not s.has("mine"):
		s.mine = MINE_IDLE.duplicate(true)


const MINE_IDLE := {"state":"idle","cycle_id":0,"start":0,"end":0,"level_at_start":0,"last_collect":{}}


func _valid_buildings(s: Dictionary) -> bool:
	if not s.get("damage") is Array or s.damage.size() != 6 or not s.get("mine") is Dictionary:
		return false
	for slot in range(6):
		if not _integer(s.damage[slot],mini(ECONOMY.max_damage,int(s.levels[slot]))):
			return false
	var mine: Dictionary = s.mine
	if not mine.get("state") in ["idle","producing"] or not mine.get("last_collect") is Dictionary:
		return false
	for field: String in ["cycle_id","start","end"]:
		if not _integer(mine.get(field)):
			return false
	if not _integer(mine.get("level_at_start"),ECONOMY.max_level("left_top")):
		return false
	return mine.state == "idle" or (int(mine.end) - int(mine.start) == ECONOMY.mine_cycle_seconds and int(mine.level_at_start) >= 1)


## Etapa 4.4 fields: village shields (0..capacity) and MAGIC points for the Super Crystal.
## Nothing existing is reset; old fragments and quest tokens stay in the wallet.
func _add_board_fields(s: Dictionary) -> void:
	if not s.has("shields"):
		s.shields = ECONOMY.shields_initial
	if not s.wallet.has("magic_points"):
		s.wallet.magic_points = 0


func _add_event_fields(s: Dictionary) -> void:
	Events.empty_fields(s)
	if not s.has("clock_mark"):
		s.clock_mark = 0


func _add_crystal_fields(s: Dictionary) -> void:
	if not s.has("crystal_activations"):
		s.crystal_activations = 0
	if not s.has("chests"):
		s.chests = Crystal.empty_chests()
	if not s.has("last_spin"):
		s.last_spin = {}


## One roll is one atomic transaction: energy check for the chosen multiplier, two independent dice,
## destination, energy debit, START bonus (never multiplied), the landing reward (multiplied when the
## tile allows it), event points, Super Crystal charge, then one save with the receipt. If the save
## fails nothing is granted and the roll does not happen. The multiplier never changes the dice.
func roll(now := -1, multiplier := 1) -> Dictionary:
	last_refusal = ""
	if busy or state.is_empty():
		return {}
	if not RULES.valid_multiplier(multiplier):
		last_refusal = "Multiplicator invalid: x%d." % multiplier
		return {}
	if not state.get("pending_action",{}).is_empty():
		last_refusal = "Termină mai întâi %s în așteptare." % ("atacul" if state.pending_action.kind == "attack" else "jaful")
		return {}
	now = clock(now)
	var next := state.duplicate(true)
	_add_board_fields(next)
	_regen(next,now)
	Events.archive_closed(next,now)
	var cost := RULES.roll_cost(multiplier)
	if not Energy.can_spend(next,cost):
		last_refusal = "Energie insuficientă: x%d necesită %d energie, ai %d." % [multiplier,cost,int(next.energy)]
		return {}
	var faces := _draw_faces()
	var origin := int(next.board_position_index)
	var steps := Dice.walk(origin,faces,RULES.tile_count)
	Energy.spend(next,now,cost)
	next.board_position_index = steps[-1]
	var bonus := 0
	if steps.has(0):
		next.laps = int(next.laps) + 1
		bonus = ECONOMY.start_coins
		next.wallet.coins = int(next.wallet.coins) + bonus
	var slot := building_at(steps[-1])
	# Etapa 4.5: rewards follow the FUNCTIONAL level (built minus damage).
	var level := _functional(next,slot) if slot >= 0 else 0
	var landing := ECONOMY.award(steps[-1], RULES.tile_count, level, multiplier)
	_apply_landing(next,landing)
	if landing.has("action"):
		# Etapa 4.7: the social action is saved with the roll (one transaction), with the roll's own
		# multiplier and the chosen fictional village. Its outcome is decided later, once.
		_add_raid_fields(next)
		landing.action_id = _open_action(next,str(landing.action),multiplier,steps[-1],now)
	next.last_roll = {"a":faces.x,"b":faces.y,"from":origin,"start_coins":bonus,"landing":landing,
		"multiplier":multiplier,"energy_cost":cost}
	# Event points are an extra, granted only for the tile where the roll stopped.
	var points := Events.award_landing(next,ECONOMY.kind(steps[-1],RULES.tile_count),now)
	if points > 0:
		next.last_roll.event_points = points
	# Etapa 4.6: the Super Crystal is charged only by MAGIC tiles; a roll alone adds nothing.
	if not _commit(next):
		return {}
	busy = true
	return next.last_roll


## Credits a landing receipt to `next` and rewrites its amount with what was actually credited.
func _apply_landing(next: Dictionary, landing: Dictionary) -> void:
	if landing.is_empty() or landing.has("action"):
		return
	match str(landing.resource):
		"energy":
			# After the roll's debit; Mill bonus once, then the hard cap. The amount is what was credited.
			var granted := Energy.grant_reward(next,int(landing.amount),_mill_percent(next))
			landing.requested = int(granted.requested)
			landing.bonus_percent = int(granted.bonus_percent)
			landing.amount = int(granted.amount)
		"shields":
			var before := int(next.shields)
			next.shields = maxi(before,ECONOMY.shield_capacity)
			landing.amount = int(next.shields) - before
			landing.shields = int(next.shields)
		"magic_points":
			# Capped at 200: the receipt shows what was actually added, no hidden balance.
			var had := int(next.wallet.get("magic_points",0))
			landing.requested = int(landing.amount)
			next.wallet.magic_points = mini(Crystal.magic_cap(),had + int(landing.amount))
			landing.amount = int(next.wallet.magic_points) - had
		_:
			next.wallet[landing.resource] = int(next.wallet.get(landing.resource,0)) + int(landing.amount)


func building_at(index: int) -> int:
	var id := ECONOMY.owner(index, RULES.tile_count)
	for slot in range(cfg.buildings.positions.size()):
		if cfg.buildings.positions[slot].id == id:
			return slot
	return -1


func _draw_faces() -> Vector2i:
	return Dice.draw(rng)


## MAGIC wheel transaction (Etapa 4.6): the chosen wheel, the MAGIC balance and the pending receipt
## are checked; the prize is drawn once (category, then option); shield substitution, the Mill bonus
## and the fixed money-chest value are resolved; MAGIC is debited and the prize credited; then ONE save
## with the receipt. The animation only presents this receipt. A failed save grants and debits nothing.
func spin_wheel(now := -1, wheel_id := "") -> Dictionary:
	last_refusal = ""
	if busy or state.is_empty() or not pending_spin().is_empty():
		return {}
	if Crystal.wheel(wheel_id).is_empty():
		last_refusal = "Alege o roată."
		return {}
	if not Crystal.can_open(state,wheel_id):
		last_refusal = "%s cere %d MAGIE · ai %d." % [Crystal.wheel(wheel_id).name,Crystal.cost(wheel_id),Crystal.magic(state)]
		return {}
	now = clock(now)
	var next := state.duplicate(true)
	_regen(next,now)
	var receipt := Crystal.spin(next,wheel_id,_draw_prize(wheel_id),_mill_percent(next),ECONOMY.shield_capacity,ECONOMY.village_index)
	if receipt.is_empty() or not _commit(next):
		return {}
	return receipt.duplicate()


## A confirmed prize whose presentation has not been acknowledged (e.g. closed during the spin).
func pending_spin() -> Dictionary:
	var receipt: Dictionary = state.get("last_spin",{})
	return receipt if not receipt.is_empty() and not receipt.presented else {}


## Marks the presentation as seen. Balances are untouched, so repeating it never grants twice.
func acknowledge_spin(id: int) -> bool:
	var receipt := pending_spin()
	if busy or receipt.is_empty() or int(receipt.id) != id:
		return false
	var next := state.duplicate(true)
	next.last_spin.presented = true
	return _commit(next)


func _draw_prize(wheel_id: String) -> Dictionary:
	return Crystal.draw(rng,wheel_id)


# Energy regeneration. The rules are in scripts/economy/energy_service.gd.

func _regen(next: Dictionary, now: int) -> void:
	Energy.regenerate(next,now)


func regenerate(now := -1) -> void:
	if state.is_empty():
		return
	now = clock(now)
	if int(state.energy) >= Energy.capacity() or Energy.effective_now(state,now) - int(state.tick) < Energy.interval():
		return
	var next := state.duplicate(true)
	_regen(next,now)
	if next.energy != state.energy:
		_commit(next)


# Events. The rules are in scripts/economy/event_service.gd.

func event_status(now := -1) -> String:
	return Events.status(state.event,clock(now))


## Functional level of the Mill (damage lowers it).
func mill_level() -> int:
	return functional_level(building_slot("right_top"))


func mill_percent() -> int:
	return _mill_percent(state)


func _mill_percent(s: Dictionary) -> int:
	return ECONOMY.mill_percent(_functional(s,building_slot("right_top")))


func building_slot(id: String) -> int:
	for slot in range(cfg.buildings.positions.size()):
		if cfg.buildings.positions[slot].id == id:
			return slot
	return -1


## Starts a configured event now. Refused while another event is active or claimable.
func start_event(id: String, now := -1) -> bool:
	if busy or state.is_empty():
		return false
	now = clock(now)
	var next := state.duplicate(true)
	return Events.start(next,id,now) and _commit(next)


## Starts every event marked `autostart` that has never run. No-op for the default config.
func start_scheduled_events(now := -1) -> bool:
	if busy or state.is_empty():
		return false
	now = clock(now)
	for def: Dictionary in Events.definitions():
		if not bool(def.get("autostart",false)):
			continue
		var ran: bool = state.event.get("id","") == def.id
		for old: Dictionary in state.event_history:
			ran = ran or old.id == def.id
		if not ran:
			return start_event(def.id,now)
	return false


## Archives an event whose claim window has ended. Returns true when the state changed.
func close_expired_events(now := -1) -> bool:
	if busy or state.is_empty():
		return false
	now = clock(now)
	var next := state.duplicate(true)
	return Events.archive_closed(next,now) and _commit(next)


## One claim transaction: reward and "claimed" flag are saved together, once.
func claim_event_reward(milestone_id: String, now := -1) -> Dictionary:
	if busy or state.is_empty():
		return {}
	now = clock(now)
	var next := state.duplicate(true)
	_regen(next,now)
	var receipt := Events.claim(next,milestone_id,now,_mill_percent(next))
	if receipt.is_empty() or not _commit(next):
		return {}
	return receipt


# Chest opening. The rules are in scripts/economy/card_service.gd.

## One transaction: the contents are drawn once, then the consumed chest, every card and the
## receipt are written in the same save. The animation only presents this receipt.
func open_chest(kind: String) -> Dictionary:
	if busy or state.is_empty() or not pending_open().is_empty():
		return {}
	if kind == "money":
		return open_money_chest()
	var next := state.duplicate(true)
	Cards.empty_fields(next)
	var receipt := {}
	if int(next.chests.get(kind,0)) > 0 and kind in Cards.CHEST_KINDS:
		var drawn := _draw_chest(kind)
		receipt = Cards.open(next,kind,drawn.cards)
		if not receipt.is_empty() and kind == "legendary":
			# Recorded for transparency and tests: one very-rare roll per legendary chest.
			receipt.very_rare_roll = drawn.very_rare_roll
			receipt.very_rare_available = drawn.very_rare_available
			next.last_open = receipt.duplicate(true)
	if receipt.is_empty() or not _commit(next):
		return {}
	return receipt.duplicate(true)


func money_chest_count() -> int:
	return state.get("money_chests",[]).size()


## Opens the oldest money chest: only coins, exactly the value fixed when it was won. One save,
## with a receipt in last_open (chest "money"), presented like the card chests.
func open_money_chest() -> Dictionary:
	if busy or state.is_empty() or not pending_open().is_empty() or money_chest_count() == 0:
		return {}
	var next := state.duplicate(true)
	Cards.empty_fields(next)
	var chest: Dictionary = next.money_chests.pop_front()
	next.wallet.coins = int(next.wallet.coins) + int(chest.coins)
	var receipt := {"id": int(next.last_open.get("id",0)) + 1, "chest": "money", "cards": [], "new": [], "counts": [],
		"coins": int(chest.coins), "money_id": int(chest.id), "village": int(chest.village), "presented": false}
	next.chests_opened = int(next.chests_opened) + 1
	next.last_open = receipt
	if not _commit(next):
		return {}
	return receipt.duplicate(true)


## A confirmed opening whose presentation was not acknowledged (e.g. closed during the animation).
func pending_open() -> Dictionary:
	var receipt: Dictionary = state.get("last_open",{})
	return receipt if not receipt.is_empty() and not receipt.presented else {}


## Marks the opening as seen. Cards and chests are untouched, so repeating it never grants twice.
func acknowledge_open(id: int) -> bool:
	var receipt := pending_open()
	if busy or receipt.is_empty() or int(receipt.id) != id:
		return false
	var next := state.duplicate(true)
	next.last_open.presented = true
	return _commit(next)


func _draw_cards(kind: String) -> Array:
	return _draw_chest(kind).cards


func _draw_chest(kind: String) -> Dictionary:
	return Cards.draw_chest(rng,kind,_forced_rarity())


func _forced_rarity() -> String:
	return ""


# ---- Buildings, damage, repairs and the Crystal Mine (Etapa 4.5) --------------------------------
# Pure rules come from assets/board/economy.tres. Each action below is one transaction: checks,
# exact costs, one save, then the receipt. Nothing is granted or spent when the save fails.

const MINE := "left_top"
## The five buildings that guard the Mine ("Ultima linie de apărare").
const GUARDS := ["left_bottom","left_mid","right_mid","right_bottom","right_top"]


func building_id(slot: int) -> String:
	return str(cfg.buildings.positions[slot].id) if slot >= 0 and slot < cfg.buildings.positions.size() else ""


func max_level(slot: int) -> int:
	return ECONOMY.max_level(building_id(slot))


func damage(slot: int) -> int:
	return int(state.get("damage",[0,0,0,0,0,0])[slot]) if slot >= 0 else 0


func functional_level(slot: int) -> int:
	return _functional(state,slot)


func _functional(s: Dictionary, slot: int) -> int:
	if slot < 0:
		return 0
	var hurt: Array = s.get("damage",[0,0,0,0,0,0])
	return ECONOMY.functional_level(int(s.levels[slot]),int(hurt[slot]))


## Why an upgrade is refused right now ("" when allowed). Used by the transaction and the panel.
func upgrade_block(slot: int, s := {}) -> String:
	var src: Dictionary = state if s.is_empty() else s
	if slot < 0 or slot >= 6:
		return "Clădire necunoscută."
	var level := int(src.levels[slot])
	if level >= max_level(slot):
		return "Nivel maxim."
	if int(src.get("damage",[0,0,0,0,0,0])[slot]) > 0:
		return "Clădirea este avariată. Repar-o înainte de îmbunătățire."
	var price := ECONOMY.upgrade_cost(level + 1)
	var missing_coins := maxi(0,int(price.coins) - int(src.wallet.coins))
	var missing_points := maxi(0,int(price.build_points) - int(src.wallet.build_points))
	if missing_coins > 0 or missing_points > 0:
		return "Resurse insuficiente."
	return ""


## Upgrade transaction: current level, damage, per-building maximum, exact resources, one save.
func upgrade(slot: int, from_level: int) -> bool:
	last_refusal = ""
	if busy or state.is_empty() or slot < 0 or slot >= 6 or int(state.levels[slot]) != from_level:
		return false
	var why := upgrade_block(slot)
	if not why.is_empty():
		last_refusal = why
		return false
	var price := ECONOMY.upgrade_cost(from_level + 1)
	var next := state.duplicate(true)
	_add_building_fields(next)
	next.wallet.coins = int(next.wallet.coins) - int(price.coins)
	next.wallet.build_points = int(next.wallet.build_points) - int(price.build_points)
	next.levels[slot] = from_level + 1
	return _commit(next)


## Coins to restore `levels` functional levels (all damage when -1). Build points are never charged.
func repair_price(slot: int, levels := -1) -> int:
	var count := damage(slot) if levels < 0 else mini(levels,damage(slot))
	var total := 0
	var from := functional_level(slot)
	for i in range(count):
		total += ECONOMY.repair_cost(building_id(slot),from + i)
	return total


## Repairs one level (`full` = false) or every damaged level. Instant, atomic; time is not touched.
func repair(slot: int, full := false) -> Dictionary:
	last_refusal = ""
	if busy or state.is_empty() or slot < 0 or slot >= 6 or damage(slot) == 0:
		return {}
	var count := damage(slot) if full else 1
	var price := repair_price(slot,count)
	if int(state.wallet.coins) < price:
		var missing := price - int(state.wallet.coins)
		last_refusal = "Îți %s %s." % ["lipsește" if missing == 1 else "lipsesc",ECONOMY.amount_text("coins",missing)]
		return {}
	var next := state.duplicate(true)
	next.wallet.coins = int(next.wallet.coins) - price
	next.damage[slot] = int(next.damage[slot]) - count
	if not _commit(next):
		return {}
	return {"slot":slot,"levels":count,"coins":price,"functional":functional_level(slot)}


## "Ultima linie de apărare": the Mine can be attacked only while each of the other five buildings
## has at least one active damage. Shields still protect the village before that.
func mine_attackable(s := {}) -> bool:
	var src: Dictionary = state if s.is_empty() else s
	for id: String in GUARDS:
		if int(src.damage[building_slot(id)]) < 1:
			return false
	return true


## Whether one more effective damage can be applied (max 2, never below functional level 0, Mine rule).
func can_damage(slot: int, s := {}) -> bool:
	var src: Dictionary = state if s.is_empty() else s
	if slot < 0 or slot >= 6:
		return false
	if _functional(src,slot) < 1 or int(src.damage[slot]) >= ECONOMY.max_damage:
		return false
	return building_id(slot) != MINE or mine_attackable(src)


## Prepared for Etapa 4.7: one complete attack on `slot`. A shield absorbs it first (one shield,
## no damage); otherwise one damage is applied. No coins move here: attack rewards come in 4.7.
func resolve_attack(slot: int) -> Dictionary:
	if busy or state.is_empty():
		return {}
	if not can_damage(slot):
		last_refusal = "Mina este protejată: toate celelalte cinci clădiri trebuie să aibă o avarie." if building_id(slot) == MINE and _functional(state,slot) >= 1 and damage(slot) < ECONOMY.max_damage else "Clădirea nu mai poate fi avariată."
		return {"result":"refused","slot":slot}
	var next := state.duplicate(true)
	var result := _apply_attack(next,slot)
	# DEBUG / future server path on the player's own village: recorded as a test entry, not an attack.
	_add_raid_fields(next)
	_journal(next,{"direction":"incoming","source":"test","attacker":"Developer Panel","kind":"attack","slot":slot,
		"building":building_name(slot),"result":result,"shield_used":result == "blocked","damage_after":int(next.damage[slot]),"time":clock()})
	if not _commit(next):
		return {}
	return {"result":result,"slot":slot,"shields":int(state.shields),"damage":damage(slot)}


## One attack on an eligible building of `target` (the player's village or a fictional one): a shield
## absorbs it (one shield, no damage), otherwise exactly one damage. Eligibility is checked by the caller
## BEFORE this, so a shield is never spent on a building that cannot be attacked.
func _apply_attack(target: Dictionary, slot: int) -> String:
	if int(target.shields) > 0:
		target.shields = int(target.shields) - 1
		return "blocked"
	target.damage[slot] = int(target.damage[slot]) + 1
	return "damaged"


func building_name(slot: int) -> String:
	return str(cfg.buildings.positions[slot].building) if slot >= 0 and slot < cfg.buildings.positions.size() else ""


# Crystal Mine: manual 24 h cycles. One finished cycle waits until it is collected; no backlog.

func mine_status(now := -1) -> Dictionary:
	now = Energy.effective_now(state,clock(now))
	var slot := building_slot(MINE)
	var built := int(state.levels[slot])
	var mine: Dictionary = state.get("mine",MINE_IDLE)
	var functional := functional_level(slot)
	var status := {"built":built,"functional":functional,"damage":damage(slot),"max_level":max_level(slot),
		"normal":ECONOMY.mine_crystals(built),"cycle_id":int(mine.cycle_id),"remaining":0,"progress":0.0,
		"level_at_start":int(mine.level_at_start),"collectable":0}
	if built == 0:
		status.state = "unbuilt"
	elif mine.state == "producing":
		var left: int = maxi(0,int(mine.end) - now)
		status.remaining = left
		status.progress = clampf(1.0 - float(left)/ECONOMY.mine_cycle_seconds,0.0,1.0)
		status.collectable = ECONOMY.mine_crystals(mini(int(mine.level_at_start),functional))
		status.state = "ready" if left == 0 else "producing"
	else:
		status.state = "idle" if functional >= 1 else "damaged"
	status.current = ECONOMY.mine_crystals(functional)
	return status


func start_mine(now := -1) -> Dictionary:
	last_refusal = ""
	if busy or state.is_empty():
		return {}
	var slot := building_slot(MINE)
	if functional_level(slot) < 1:
		last_refusal = "Mina trebuie construită și funcțională (nivel funcțional cel puțin 1)."
		return {}
	if state.mine.state != "idle":
		last_refusal = "Un ciclu este deja în desfășurare sau așteaptă colectarea."
		return {}
	now = Energy.effective_now(state,clock(now))
	var next := state.duplicate(true)
	next.clock_mark = maxi(int(next.get("clock_mark",0)),now)
	next.mine.state = "producing"
	next.mine.cycle_id = int(next.mine.cycle_id) + 1
	next.mine.start = now
	next.mine.end = now + ECONOMY.mine_cycle_seconds
	next.mine.level_at_start = int(next.levels[slot])
	if not _commit(next):
		return {}
	return {"cycle_id":int(state.mine.cycle_id),"start":now,"end":int(state.mine.end),"level_at_start":int(state.mine.level_at_start)}


## Crystals = mine_crystals(min(built level at start, functional level now)). Refused before the end,
## at functional level 0, or when there is nothing to collect. The cycle closes in the same save.
func collect_mine(now := -1) -> Dictionary:
	last_refusal = ""
	if busy or state.is_empty():
		return {}
	var status := mine_status(now)
	if status.state != "ready":
		last_refusal = "Producția nu este gata." if status.state == "producing" else "Nu există producție de colectat."
		return {}
	if int(status.functional) < 1:
		last_refusal = "Mina este avariată complet. Repar-o cel puțin la nivelul 1 pentru a colecta."
		return {}
	var crystals := int(status.collectable)
	now = Energy.effective_now(state,clock(now))
	var next := state.duplicate(true)
	next.wallet.fragments = int(next.wallet.fragments) + crystals
	var receipt := {"cycle_id":int(next.mine.cycle_id),"crystals":crystals,"level_at_start":int(next.mine.level_at_start),
		"functional":int(status.functional),"time":now}
	next.mine.state = "idle"
	next.mine.start = 0
	next.mine.end = 0
	next.mine.level_at_start = 0
	next.mine.last_collect = receipt
	if not _commit(next):
		return {}
	return receipt.duplicate()



# ---- Attacks (Pufi) and heists (Pongo) against fictional villages (Etapa 4.7) ---------------------
# Flow: the roll that lands on ATAC / JAF saves `pending_action` (id, kind, multiplier, village). The
# player picks a building; resolve_action() validates it, decides the outcome once, changes the
# fictional village and the player's wallet, writes the receipt and the journal, and saves ONCE.
# The animation only presents `last_action`. Until the action is resolved no new roll is allowed.

## Creates the pending action on `next` (inside the roll transaction). Returns its id.
func _open_action(next: Dictionary, kind: String, multiplier: int, tile: int, now: int) -> int:
	var rng_local := rng
	Raids.ensure_villages(next,rng_local,now)
	for village: Dictionary in next.villages:
		Raids.regenerate(village,now)
	var chosen := _pick_village(next,kind)
	if chosen.is_empty():
		chosen = _replace_exhausted(next,kind,now)
	next.action_seq = int(next.action_seq) + 1
	next.pending_action = {"id":int(next.action_seq),"kind":kind,"multiplier":multiplier,"tile":tile,
		"village_id":str(chosen.id),"created":now}
	# Etapa 4.7.3: a heist offers three fictional villages to choose from (saved with the action, so a
	# restart shows the same three). The first one is the default until the player chooses.
	# Etapa 4.7.4: the attack offers its three villages the same way.
	if kind == "heist" or kind == "attack":
		var offer := _heist_offer(next,chosen,now,kind)
		next.pending_action.candidates = offer
		next.pending_action.village_id = str(offer[0])
		next.pending_action.chosen = false
	return int(next.action_seq)


## Etapa 4.7.3: three different fictional villages that still have coins (random order); exhausted
## villages are replaced by new fictional ones when fewer than three are eligible.
func _heist_offer(next: Dictionary, first: Dictionary, now: int, kind := "heist") -> Array:
	var wanted := int(Raids.config().heist.get("candidates",3))
	var eligible: Array = []
	for village: Dictionary in next.villages:
		var usable: bool = int(village.coins) > 0 if kind == "heist" else not action_targets(village,kind).is_empty()
		if usable and village.id != first.id:
			eligible.append(str(village.id))
	for i in range(eligible.size() - 1,0,-1):
		var j := rng.randi_range(0,i)
		var t: Variant = eligible[i]
		eligible[i] = eligible[j]
		eligible[j] = t
	var offer: Array = [str(first.id)] + eligible
	while offer.size() < wanted:
		var fresh := _replace_exhausted_except(next,offer,now)
		if fresh.is_empty():
			break
		offer.append(str(fresh.id))
	offer.resize(mini(offer.size(),wanted))
	return offer


func _replace_exhausted_except(s: Dictionary, keep: Array, now: int) -> Dictionary:
	for i in range(s.villages.size()):
		var v: Dictionary = s.villages[i]
		if str(v.id) in keep:
			continue
		s.village_seq = int(s.village_seq) + 1
		var fresh := Raids.generate_village(rng,int(Raids.village_rules().count) + int(s.village_seq),s.levels,now)
		s.villages[i] = fresh
		return fresh
	return {}


## Villages with at least one possible action of this kind; the least visited first.
func _pick_village(s: Dictionary, kind: String) -> Dictionary:
	var eligible := []
	for village: Dictionary in s.villages:
		if not action_targets(village,kind).is_empty():
			eligible.append(village)
	if eligible.is_empty():
		return {}
	var fewest := INF
	for village: Dictionary in eligible:
		fewest = minf(fewest,float(village.visits))
	var least := eligible.filter(func(v: Dictionary) -> bool: return float(v.visits) == fewest)
	return least[rng.randi_range(0,least.size() - 1)]


## No village can host this action: the most exhausted one is replaced by a new fictional village
## (new id, documented). Nothing is granted by the replacement itself.
func _replace_exhausted(s: Dictionary, kind: String, now: int) -> Dictionary:
	var worst := 0
	var worst_score := -1
	for i in range(s.villages.size()):
		var v: Dictionary = s.villages[i]
		var score := int(v.damage.reduce(func(a: int, b: int) -> int: return a + b,0)) + (1000 if int(v.coins) <= 0 else 0)
		if score > worst_score:
			worst_score = score
			worst = i
	s.village_seq = int(s.village_seq) + 1
	var fresh := Raids.generate_village(rng,int(Raids.village_rules().count) + int(s.village_seq),s.levels,now)
	s.villages[worst] = fresh
	return fresh


## Buildings that can receive this action: attack = one more damage possible (max 2, functional >= 1,
## Mine only behind the last line of defence); heist = any built building (no damage, coins only).
func action_targets(village: Dictionary, kind: String) -> PackedInt32Array:
	var slots := PackedInt32Array()
	if kind == "heist":
		if int(village.get("coins",0)) <= 0:
			return slots
		for slot in range(6):
			if int(village.levels[slot]) > 0:
				slots.append(slot)
		return slots
	for slot in range(6):
		if can_damage(slot,village):
			slots.append(slot)
	return slots


## Why a building cannot be chosen ("" when it can), for the selection screen.
func action_block(village: Dictionary, kind: String, slot: int) -> String:
	if int(village.levels[slot]) == 0:
		return "Clădire neconstruită"
	if kind == "heist":
		return "" if int(village.get("coins",0)) > 0 else "Satul nu mai are monede"
	if building_id(slot) == MINE and not mine_attackable(village) and _functional(village,slot) >= 1 and int(village.damage[slot]) < ECONOMY.max_damage:
		return "Protejată: Ultima linie de apărare"
	if int(village.damage[slot]) >= ECONOMY.max_damage:
		return "Avarii maxime (2/2)"
	if _functional(village,slot) < 1:
		return "Nivel funcțional 0"
	return ""


func pending_action() -> Dictionary:
	return state.get("pending_action",{})


func action_village() -> Dictionary:
	var pending := pending_action()
	return Raids.find_village(state,str(pending.get("village_id",""))) if not pending.is_empty() else {}


func _draw_heist() -> String:
	return Raids.draw_heist(rng)


# ---- Etapa 4.7.3: Pufi's heist (choose a village, then the three-reel slot) -----------------------
# choose_heist_village() saves the chosen village; spin_heist() decides and SAVES the outcome and the
# reels before any animation (calling it again returns the same spin: no re-roll); resolve_heist()
# pays it ONCE through resolve_action (victim's coins limit, Inn bonus once, receipt, journal).

## The villages offered for the pending action (heist or attack): the saved three; older saves: the
## saved village.
func action_candidates() -> Array:
	var pending := pending_action()
	if pending.is_empty() or not str(pending.kind) in ["heist","attack"]:
		return []
	var ids: Array = pending.get("candidates",[str(pending.village_id)])
	var out: Array = []
	for id: Variant in ids:
		var village := Raids.find_village(state,str(id))
		if not village.is_empty():
			out.append(village)
	return out


func heist_candidates() -> Array:
	return action_candidates() if str(pending_action().get("kind","")) == "heist" else []


## True once the village was chosen (or there was nothing to choose: older saves, a spin already saved).
func action_chosen() -> bool:
	var pending := pending_action()
	return not pending.is_empty() and (bool(pending.get("chosen",false)) or pending.has("spin") or not pending.has("candidates"))


func heist_chosen() -> bool:
	return action_chosen()


## Saves the player's choice of village among the offered ones. A heist needs coins in the village, an
## attack needs at least one building that can be attacked. Refused (nothing changes) otherwise.
func choose_action_village(id: String) -> bool:
	last_refusal = ""
	var pending := pending_action()
	if busy or pending.is_empty() or not str(pending.kind) in ["heist","attack"] or pending.has("spin"):
		return false
	var ids: Array = pending.get("candidates",[str(pending.village_id)])
	var village := Raids.find_village(state,id)
	if not id in ids or village.is_empty():
		last_refusal = "Satul nu este printre cele propuse."
		return false
	if str(pending.kind) == "heist" and int(village.coins) <= 0:
		last_refusal = "Satul nu mai are monede."
		return false
	if str(pending.kind) == "attack" and action_targets(village,"attack").is_empty():
		last_refusal = "Satul nu mai are clădiri de atacat."
		return false
	var next := state.duplicate(true)
	next.pending_action.village_id = id
	next.pending_action.chosen = true
	return _commit(next)


func choose_heist_village(id: String) -> bool:
	return choose_action_village(id) if str(pending_action().get("kind","")) == "heist" else false


## The saved spin of the pending heist ({} when none yet).
func heist_spin() -> Dictionary:
	return pending_action().get("spin",{})


## Decides and saves the slot result (outcome, reels, coins before the victim's limit). Nothing is
## paid here. Returns the spin, or {} when there is no heist or the save fails.
func spin_heist(now := -1) -> Dictionary:
	last_refusal = ""
	var pending := pending_action()
	if busy or pending.is_empty() or str(pending.kind) != "heist":
		return {}
	if pending.has("spin"):
		return (pending.spin as Dictionary).duplicate(true)
	now = clock(now)
	var outcome := _draw_heist()
	var spin := {"outcome":outcome,"reels":Raids.reels_for(outcome,rng),"base":Raids.heist_coins(outcome,int(pending.multiplier)),"time":now}
	var next := state.duplicate(true)
	next.pending_action.spin = spin
	next.pending_action.chosen = true
	if not _commit(next):
		return {}
	return spin.duplicate(true)


## Pays the saved heist spin once (see resolve_action).
func resolve_heist(now := -1) -> Dictionary:
	return resolve_action(-1,now)


## Resolves the pending action on `slot`. Returns the receipt, or {} and changes nothing when there is
## no pending action, the building is not eligible (no shield is spent) or the save fails.
func resolve_action(slot: int, now := -1) -> Dictionary:
	last_refusal = ""
	if busy or state.is_empty() or pending_action().is_empty():
		return {}
	now = clock(now)
	var next := state.duplicate(true)
	var pending: Dictionary = next.pending_action
	var village := Raids.find_village(next,str(pending.village_id))
	var kind := str(pending.kind)
	# Etapa 4.7.3: Pufi's heist happens in the castle (slot -1); the building never changed the odds.
	var castle_heist := kind == "heist" and slot == -1
	if village.is_empty() or ((slot < 0 or slot >= 6) and not castle_heist):
		last_refusal = "Sat sau clădire necunoscută."
		return {}
	var why := ("" if int(village.get("coins",0)) > 0 else "Satul nu mai are monede") if castle_heist else action_block(village,kind,slot)
	if not why.is_empty():
		last_refusal = why
		return {}
	var multiplier := int(pending.multiplier)
	var inn_level := _functional(next,building_slot("right_bottom"))
	var receipt := {"id":int(pending.id),"kind":kind,"multiplier":multiplier,"tile":int(pending.tile),"slot":slot,
		"building":"Castelul" if castle_heist else building_name(slot),"village_id":str(village.id),"village_name":str(village.name),"target_kind":str(village.kind),
		"attacker_id":"local_player","victim_id":str(village.id),"time":now,"presented":false,
		"inn_percent":ECONOMY.inn_percent(inn_level),"event_points":0}
	if kind == "attack":
		receipt.shields_before = int(village.shields)
		receipt.damage_before = int(village.damage[slot])
		receipt.functional_before = _functional(village,slot)
		var result := _apply_attack(village,slot)
		receipt.result = result
		receipt.shields_after = int(village.shields)
		receipt.damage_after = int(village.damage[slot])
		receipt.functional_after = _functional(village,slot)
		receipt.base = Raids.attack_coins(result == "blocked",multiplier)
		receipt.coins = receipt.base
	else:
		# The slot's saved spin decides (4.7.3); without one (tests, older flows) it is drawn here.
		var spin: Dictionary = pending.get("spin",{})
		var outcome := str(spin.outcome) if not spin.is_empty() else _draw_heist()
		receipt.reels = (spin.reels as Array).duplicate() if not spin.is_empty() else Raids.reels_for(outcome,rng)
		receipt.result = outcome
		receipt.base = Raids.heist_coins(outcome,multiplier)
		receipt.victim_coins_before = int(village.coins)
		# The victim can never lose more than it has; the Inn bonus below is not taken from it.
		receipt.stolen = mini(int(receipt.base),int(village.coins))
		village.coins = int(village.coins) - int(receipt.stolen)
		receipt.victim_coins_after = int(village.coins)
		receipt.coins = receipt.stolen
	receipt.inn_bonus = Raids.inn_bonus(int(receipt.coins),inn_level)
	receipt.total = int(receipt.coins) + int(receipt.inn_bonus)
	village.visits = int(village.visits) + 1
	next.wallet.coins = int(next.wallet.coins) + int(receipt.total)
	# Prepared for Etapa 4.8: the event hook receives the outcome and the multiplier; no points yet.
	receipt.event = {"type":"attack_completed" if kind == "attack" else "heist_completed","result":str(receipt.result),"multiplier":multiplier}
	receipt.event_points = Events.action_points(next,str(receipt.event.type),str(receipt.result),multiplier,now)
	# Same key type as a reloaded save (JSON), so the receipt compares equal after a restart.
	receipt = _plain(receipt)
	next.last_action = receipt
	next.pending_action = {}
	_journal(next,{"direction":"outgoing","source":"fictional","attacker":"Tu","victim":str(village.name),"kind":kind,"slot":slot,
		"building":str(receipt.building),"result":str(receipt.result),"shield_used":str(receipt.result) == "blocked",
		"damage_after":int(receipt.get("damage_after",0)),"coins_lost":int(receipt.get("stolen",0)),"coins":int(receipt.total),"time":now,"id":int(receipt.id)})
	if not _commit(next):
		return {}
	return receipt.duplicate(true)


static func _plain(source: Dictionary) -> Dictionary:
	var out := {}
	for key: Variant in source:
		var value: Variant = source[key]
		out[str(key)] = _plain(value) if value is Dictionary else value
	return out


## Tests and simulations: resolves the pending action on its first eligible building.
func resolve_action_auto(now := -1) -> Dictionary:
	var village := action_village()
	if village.is_empty():
		return {}
	var targets := action_targets(village,str(pending_action().kind))
	return resolve_action(targets[0],now) if not targets.is_empty() else {}


## A confirmed action whose presentation was not acknowledged (closed during the animation).
func unpresented_action() -> Dictionary:
	var receipt: Dictionary = state.get("last_action",{})
	return receipt if not receipt.is_empty() and not receipt.presented else {}


func acknowledge_action(id: int) -> bool:
	var receipt := unpresented_action()
	if busy or receipt.is_empty() or int(receipt.id) != id:
		return false
	var next := state.duplicate(true)
	next.last_action.presented = true
	return _commit(next)


## Village journal (newest last), limited. Outgoing entries are attacks on fictional villages; incoming
## entries are DEBUG tests today and, later, real attacks delivered by the server.
func _journal(next: Dictionary, entry: Dictionary) -> void:
	next.raid_log.append(entry)
	while next.raid_log.size() > int(Raids.config().journal_limit):
		next.raid_log.pop_front()
