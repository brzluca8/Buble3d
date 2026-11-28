extends RefCounted
## Super Crystal and the three MAGIC wheels (Etapa 4.6). Pure functions over the saved state, no
## nodes and no I/O. Configuration: CONFIG/super_crystal.json (single source of truth).
##
## The crystal is charged ONLY by MAGIC points (wallet.magic_points, earned on the 3 MAGIC tiles),
## capped at `magic_cap` (200). The player chooses a wheel manually: Blue 50, Green 100, Purple 200.
## Only the chosen wheel's cost is debited; the rest stays. A spin draws a category by weight, then an
## option by weight, and returns one receipt that the save writes before any animation:
##   {id, version: 2, wheel, prize (= category id), category, option, kind, amount, chest, coins,
##    village, substituted, base_amount, bonus_percent, credited, cost, magic_before, magic_after, presented}
## Receipts written by the v1 wheel (Etapele 3.0–4.5) stay valid and are only ever re-displayed.

const CONFIG := preload("res://CONFIG/super_crystal.json")
const RULES := preload("res://assets/board/rules.tres")
const ENERGY := preload("res://scripts/economy/energy_service.gd")
## Card chests kept in state.chests. Money chests are a separate list (their value is fixed at win).
const CHEST_KINDS := ["wood","silver","gold","legendary"]
const PRIZE_KINDS := ["energy","chest","build_points","shields","money_chest"]


static func config() -> Dictionary:
	return CONFIG.data


static func magic_cap() -> int:
	return int(CONFIG.data.magic_cap)


static func magic(state: Dictionary) -> int:
	return int(state.get("wallet",{}).get("magic_points",0))


## Colour tier of the crystal: dim (0–49), blue (50–99), green (100–199), purple (200, MAX).
static func tier(state_or_points: Variant) -> Dictionary:
	var points: int = state_or_points if state_or_points is int else magic(state_or_points)
	var found: Dictionary = CONFIG.data.tiers[0]
	for item: Dictionary in CONFIG.data.tiers:
		if points >= int(item.from):
			found = item
	return found


static func wheels() -> Array:
	return CONFIG.data.wheels


static func wheel(id: String) -> Dictionary:
	for item: Dictionary in wheels():
		if item.id == id:
			return item
	return {}


static func cost(id: String) -> int:
	return int(wheel(id).get("cost",0))


static func can_open(state: Dictionary, id: String) -> bool:
	return not wheel(id).is_empty() and magic(state) >= cost(id)


## Wheels the player may open now (the purple wheel never hides the cheaper ones).
static func available(state: Dictionary) -> PackedStringArray:
	var ids := PackedStringArray()
	for item: Dictionary in wheels():
		if magic(state) >= int(item.cost):
			ids.append(item.id)
	return ids


## True when at least one wheel can be opened (the crystal is "charged" in the HUD sense).
static func is_ready(state: Dictionary) -> bool:
	return not available(state).is_empty()


static func categories(id: String) -> Array:
	return wheel(id).get("categories",[])


static func category(id: String, category_id: String) -> Dictionary:
	for item: Dictionary in categories(id):
		if item.id == category_id:
			return item
	return {}


static func category_index(id: String, category_id: String) -> int:
	var list := categories(id)
	for i in range(list.size()):
		if list[i].id == category_id:
			return i
	return -1


static func total_weight(id: String) -> int:
	var total := 0
	for item: Dictionary in categories(id):
		total += int(item.weight)
	return total


static func options(item: Dictionary) -> Array:
	return item.get("options",[])


static func option_total(item: Dictionary) -> int:
	var total := 0
	for option: Dictionary in options(item):
		total += int(option.weight)
	return total


## Exact chance of a category, from the configured weights only.
static func probability(id: String, category_id: String) -> float:
	return float(category(id,category_id).get("weight",0))/maxf(1.0,float(total_weight(id)))


## Exact chance of one option of a category, over the whole wheel.
static func option_probability(id: String, category_id: String, option: int) -> float:
	var item := category(id,category_id)
	var list := options(item)
	if option < 0 or option >= list.size():
		return 0.0
	return probability(id,category_id)*float(list[option].weight)/maxf(1.0,float(option_total(item)))


static func _pick(rng: RandomNumberGenerator, weights: Array) -> int:
	var total := 0
	for w: int in weights:
		total += w
	var ticket := rng.randi_range(1,maxi(1,total))
	for i in range(weights.size()):
		ticket -= int(weights[i])
		if ticket <= 0:
			return i
	return weights.size() - 1


## Two-step weighted draw: category, then option. Forced values (DEBUG / tests) replace the draw
## only when they exist in the configuration.
static func draw(rng: RandomNumberGenerator, id: String, forced_category := "", forced_option := -1) -> Dictionary:
	var list := categories(id)
	if list.is_empty():
		return {}
	var index := category_index(id,forced_category)
	if index < 0:
		index = _pick(rng,list.map(func(item: Dictionary) -> int: return int(item.weight)))
	var item: Dictionary = list[index]
	var option := -1
	if not options(item).is_empty():
		option = forced_option if forced_option >= 0 and forced_option < options(item).size() else \
			_pick(rng,options(item).map(func(o: Dictionary) -> int: return int(o.weight)))
	return {"category":str(item.id),"option":option}


## What a category will give for this state, before spinning (used by the UI to announce the
## shield substitution and by the transaction itself, so both always agree).
static func resolve(state: Dictionary, id: String, category_id: String, shield_capacity: int) -> Dictionary:
	var item := category(id,category_id)
	if item.kind == "shields" and int(state.get("shields",0)) >= shield_capacity and item.has("when_full"):
		var swap: Dictionary = item.when_full
		return {"kind":str(swap.kind),"amount":int(swap.get("amount",0)),"substituted":true,"label":str(swap.get("label",""))}
	return {"kind":str(item.kind),"substituted":false,"label":str(item.label)}


## Applies one spin to a state copy. Returns {} and changes nothing when the wheel is unknown, the
## MAGIC balance is below its cost or the draw does not match the configuration.
static func spin(next: Dictionary, id: String, picked: Dictionary, bonus_percent := 0, shield_capacity := 3, village := 0) -> Dictionary:
	var config_wheel := wheel(id)
	if config_wheel.is_empty() or picked.is_empty() or magic(next) < int(config_wheel.cost):
		return {}
	var item := category(id,str(picked.category))
	if item.is_empty():
		return {}
	var option := int(picked.get("option",-1))
	if not options(item).is_empty() and (option < 0 or option >= options(item).size()):
		return {}
	empty_fields(next)
	var before := magic(next)
	next.wallet.magic_points = before - int(config_wheel.cost)
	var outcome := resolve(next,id,str(item.id),shield_capacity)
	var receipt := {"id": int(next.get("last_spin",{}).get("id",0)) + 1, "version": 2, "wheel": id, "prize": str(item.id),
		"category": str(item.id), "option": option, "kind": str(outcome.kind), "amount": 0, "chest": "", "coins": 0,
		"village": village, "substituted": bool(outcome.substituted), "base_amount": 0, "bonus_percent": 0, "credited": 0,
		"cost": int(config_wheel.cost), "magic_before": before, "magic_after": int(next.wallet.magic_points), "presented": false}
	match str(outcome.kind):
		"energy":
			# The wheel multiplier never applies; the Mill bonus is added once by the shared service.
			var base: int = int(outcome.amount) if outcome.substituted else int(options(item)[option].amount)
			var granted := ENERGY.grant_reward(next,base,bonus_percent)
			receipt.base_amount = base
			receipt.bonus_percent = bonus_percent
			receipt.amount = int(granted.requested)
			receipt.credited = int(granted.amount)
		"build_points":
			receipt.amount = int(options(item)[option].amount)
			next.wallet.build_points = int(next.wallet.build_points) + receipt.amount
		"shields":
			var had := int(next.get("shields",0))
			next.shields = maxi(had,shield_capacity)
			receipt.amount = int(next.shields) - had
		"money_chest":
			# Coins and source village are fixed now, so the chest can never be moved for a bigger payout.
			receipt.chest = "money"
			receipt.coins = int(options(item)[option].coins)
			receipt.amount = 1
			next.money_chest_seq = int(next.money_chest_seq) + 1
			next.money_chests.append({"id": int(next.money_chest_seq), "coins": receipt.coins, "village": village, "source": id})
		"chest":
			receipt.chest = str(item.chest)
			receipt.amount = 1
			next.chests[receipt.chest] = int(next.chests.get(receipt.chest,0)) + 1
		_:
			return {}
	next.crystal_activations = int(next.get("crystal_activations",0)) + 1
	next.last_spin = receipt
	return receipt


static func empty_chests() -> Dictionary:
	return {"wood": 0, "silver": 0, "gold": 0, "legendary": 0}


## Etapa 4.6 fields: legendary chest count and the list of money chests (fixed value each).
static func empty_fields(s: Dictionary) -> void:
	if not s.has("chests"):
		s.chests = empty_chests()
	for kind: String in CHEST_KINDS:
		if not s.chests.has(kind):
			s.chests[kind] = 0
	if not s.has("money_chests"):
		s.money_chests = []
	if not s.has("money_chest_seq"):
		s.money_chest_seq = 0


static func chest_name(kind: String) -> String:
	return str(CONFIG.data.chests.get(kind, {}).get("name", "Cufăr"))


static func chest_hint(kind: String) -> String:
	return str(CONFIG.data.chests.get(kind, {}).get("hint", ""))


static func describe(receipt: Dictionary) -> String:
	if int(receipt.get("version",1)) < 2:
		var legacy: Dictionary = CONFIG.data.legacy_prizes
		if legacy.has(str(receipt.get("prize",""))):
			return str(legacy[receipt.prize])
	match str(receipt.get("kind","")):
		"energy":
			var text := "+%d energie" % int(receipt.get("amount",0))
			if bool(receipt.get("substituted",false)):
				text += " (scuturile erau pline)"
			if int(receipt.get("bonus_percent",0)) > 0:
				text += " · Moara +%d%%" % int(receipt.bonus_percent)
			return text
		"build_points":
			return "+%d puncte de construcție" % int(receipt.get("amount",0))
		"shields":
			return "Scuturi reîncărcate (+%d)" % int(receipt.get("amount",0))
		"money_chest":
			return "Cufăr de bani · %d monede" % int(receipt.get("coins",0))
	return chest_name(str(receipt.get("chest","")))


## Save validation helpers shared by the board save and the developer profile.
static func valid_fields(s: Dictionary, integer: Callable) -> bool:
	if not integer.call(s.get("crystal_activations")) or not s.get("chests") is Dictionary or not s.get("last_spin") is Dictionary:
		return false
	# Legendary chests and money chests exist from save version 10.
	var kinds: Array = CHEST_KINDS if int(s.get("version",0)) >= 10 else ["wood","silver","gold"]
	for kind: String in kinds:
		if not integer.call(s.chests.get(kind)):
			return false
	if int(s.get("version",0)) >= 10:
		if not s.get("money_chests") is Array or not integer.call(s.get("money_chest_seq")):
			return false
		for chest: Variant in s.money_chests:
			if not chest is Dictionary or not integer.call(chest.get("id")) or not integer.call(chest.get("coins")) or not integer.call(chest.get("village")):
				return false
	var receipt: Dictionary = s.last_spin
	if receipt.is_empty():
		return true
	# Unknown ids stay loadable so a retuned wheel never invalidates an old receipt.
	return integer.call(receipt.get("id")) and receipt.get("prize") is String and receipt.get("presented") is bool \
		and receipt.get("kind") in PRIZE_KINDS and integer.call(receipt.get("amount"))


static func energy_limit() -> int:
	return RULES.energy_hard_cap
