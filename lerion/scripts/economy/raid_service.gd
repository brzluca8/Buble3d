extends RefCounted
## Etapa 4.7 · attacks (Pufi) and heists (Pongo) as pure rules over dictionaries, plus the local
## FICTIONAL villages used while there is no multiplayer. No nodes, no I/O, no real clock.
## Configuration: CONFIG/raids.json (single source of truth).
##
## Target dictionaries share the shape of a player's village where the rules overlap:
##   {levels: [6], damage: [6], shields: int}  (+ for fictional villages: id, name, kind, coins, ...)
## so the damage / shield / Mine rules of board_save.gd apply to both without a second copy.
## A real target (future server) will use kind "real" and the server will own the transfer.
const CONFIG := preload("res://CONFIG/raids.json")
const ECONOMY := preload("res://assets/board/economy.tres")
const KINDS := ["attack","heist"]


static func config() -> Dictionary:
	return CONFIG.data


static func village_rules() -> Dictionary:
	return CONFIG.data.villages


# ---- Rewards (before the Inn bonus) ----------------------------------------------------------------

## Attack coins for the attacker at x`multiplier` in the current village, before the Inn bonus.
static func attack_coins(blocked: bool, multiplier: int) -> int:
	var base := int(CONFIG.data.attack.blocked_coins if blocked else CONFIG.data.attack.success_coins)
	return ECONOMY.scaled(base)*multiplier


static func heist_outcomes() -> Array:
	return CONFIG.data.heist.outcomes


static func heist_outcome(id: String) -> Dictionary:
	for item: Dictionary in heist_outcomes():
		if item.id == id:
			return item
	return {}


static func heist_total_weight() -> int:
	var total := 0
	for item: Dictionary in heist_outcomes():
		total += int(item.weight)
	return total


static func heist_probability(id: String) -> float:
	return float(heist_outcome(id).get("weight",0))/maxf(1.0,float(heist_total_weight()))


## Weighted draw of the heist result. The chosen building never changes it.
static func draw_heist(rng: RandomNumberGenerator, forced := "") -> String:
	if not heist_outcome(forced).is_empty():
		return forced
	var ticket := rng.randi_range(1,maxi(1,heist_total_weight()))
	for item: Dictionary in heist_outcomes():
		ticket -= int(item.weight)
		if ticket <= 0:
			return str(item.id)
	return str(heist_outcomes()[-1].id)


## Coins the heist tries to take at x`multiplier`, before the victim's limit and the Inn bonus.
static func heist_coins(id: String, multiplier: int) -> int:
	return ECONOMY.scaled(int(heist_outcome(id).get("coins",0)))*multiplier


## Inn bonus on top of what the attacker earned (rounded half up, once). The victim never pays it.
static func inn_bonus(earned: int, inn_level: int) -> int:
	return ECONOMY.inn_reward(earned,inn_level) - earned


# ---- Fictional villages --------------------------------------------------------------------------

## Builds one fictional village near the player's progress. Levels follow the player's built level of
## the same building +/- `level_spread`, at least `min_level`, never above that building's maximum.
static func generate_village(rng: RandomNumberGenerator, index: int, player_levels: Array, now: int) -> Dictionary:
	var rules := village_rules()
	var names: Array = rules.names
	var levels := []
	var spread: Array = rules.level_spread
	for slot in range(6):
		var top := ECONOMY.max_level(ECONOMY.BUILDINGS[slot])
		var wanted := int(player_levels[slot]) + rng.randi_range(int(spread[0]),int(spread[1]))
		levels.append(clampi(wanted,mini(int(rules.min_level),top),top))
	var coins_max := int(rules.coins_min) + int(rules.coins_per_level)*int(levels.reduce(func(a: int, b: int) -> int: return a + b,0))
	return {"id":"fv_%d" % index, "name":str(names[index % names.size()]), "kind":"fictional", "levels":levels,
		"damage":[0,0,0,0,0,0], "shields":rng.randi_range(0,int(rules.shields_max)), "coins":coins_max, "coins_max":coins_max,
		"updated":now, "tint":rng.randi_range(0,5), "visits":0}


## Creates the pool once (or completes it after a configuration change). Existing villages are kept.
static func ensure_villages(s: Dictionary, rng: RandomNumberGenerator, now: int) -> void:
	if not s.has("villages"):
		s.villages = []
	var count := int(village_rules().count)
	while s.villages.size() < count:
		s.villages.append(generate_village(rng,s.villages.size(),s.levels,now))


## Controlled recovery between visits (documented in CONFIG): coins come back slowly, one damage is
## repaired every `repair_one_damage_hours`, one shield every `shield_refill_hours`. It never grants
## the player anything and never resets a village in one step.
static func regenerate(village: Dictionary, now: int) -> void:
	var rules := village_rules()
	var hours := float(maxi(0,now - int(village.updated)))/3600.0
	if hours <= 0.0:
		return
	village.coins = mini(int(village.coins_max),int(village.coins) + floori(hours*float(rules.regen_coins_per_hour)))
	var repairs := floori(hours/float(rules.repair_one_damage_hours))
	for i in range(repairs):
		for slot in range(6):
			if int(village.damage[slot]) > 0:
				village.damage[slot] = int(village.damage[slot]) - 1
				break
	village.shields = mini(int(rules.shields_max),int(village.shields) + floori(hours/float(rules.shield_refill_hours)))
	village.updated = now


static func find_village(s: Dictionary, id: String) -> Dictionary:
	for village: Dictionary in s.get("villages",[]):
		if village.id == id:
			return village
	return {}


static func valid_village(v: Variant, integer: Callable) -> bool:
	if not v is Dictionary or not v.get("id") is String or not v.get("name") is String or v.get("kind") not in ["fictional","real"]:
		return false
	if not v.get("levels") is Array or v.levels.size() != 6 or not v.get("damage") is Array or v.damage.size() != 6:
		return false
	for slot in range(6):
		if not integer.call(v.levels[slot],ECONOMY.max_level(ECONOMY.BUILDINGS[slot])) or not integer.call(v.damage[slot],mini(int(ECONOMY.max_damage),int(v.levels[slot]))):
			return false
	return integer.call(v.get("shields"),int(village_rules().shields_max)) and integer.call(v.get("coins")) and integer.call(v.get("coins_max")) \
		and integer.call(v.get("updated")) and int(v.coins) <= int(v.coins_max)
