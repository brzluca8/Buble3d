@tool
extends Resource
## Board economy: the single source of truth for the tile layout and every tile reward.
## Values live in assets/board/economy.tres. Etapa 4.4 board (see docs/ETAPA_4_4_TABLA_MULTIPLICATOR.md).
##
## Tile ids refer to the authored 36-tile layout. Shorter loops (tile_count 30..35) sample that layout.
##
## `tile_rules[kind]` describes one tile kind:
##   resource  wallet key paid ("coins", "build_points", "magic_points"), "energy", "shields" or ""
##   action    "attack" / "heist" (presentation placeholder until Etapa 4.7), "shield_refill"
##   base      value at x1 (coins: before the Market percentage; energy: fixed)
##   building  building id whose level scales the tile ("" for none)
##   scale     "percent" (base x level_tables[building][level] / 100), "table" (level_tables value),
##             "fixed" (base), "refill" (shields back to shield_capacity)
##   multiplied whether the roll multiplier applies
## `level_tables[building]` lists one value per building level (0..max). Etapa 4.5 only edits this table.
@export var tile_types: PackedStringArray
@export var tile_rules: Dictionary
@export var level_tables: Dictionary
## Building id -> category shown in the building panel ("coin", "construction", "magic", ...).
@export var building_categories: Dictionary
## Etapa 4.5: per-building rules ({"max_level", "repair_percent"}), the shared upgrade price list
## (index 0 = level 0 -> 1), damage limit, Mine cycle and the village growth factor.
@export var building_rules: Dictionary
@export var upgrade_costs: Array
@export var max_damage := 2
@export var mine_cycle_seconds := 86400
## Village being played (0 = Satul Trăsniților, factor 1.0). Each later village multiplies economic
## values by `village_growth` once; it is never compounded with the previous village's bonus.
@export var village_index := 0
@export var village_growth := 1.6
@export var start_coins := 100
@export var shield_capacity := 3
## Shields given to new profiles and to saves migrated from version 7 or older.
@export var shields_initial := 0
## Every resource a receipt may name. Old units (fragments, quest tokens, energy) stay known so that
## receipts written by earlier versions keep loading.
const UNITS := {"coins":["monedă","monede"], "fragments":["fragment","fragmente"],
	"build_points":["punct de construcție","puncte de construcție"],
	"energy":["energie","energie"], "quest_tokens":["jeton local","jetoane locale"],
	"magic_points":["punct de magie","puncte de magie"], "shields":["scut","scuturi"]}
const ACTIONS := ["attack","heist"]
const TITLES := {"start":"START","coin_small":"Monede mici","coin_medium":"Monede medii","coin_large":"Monede mari",
	"construction":"Construcție","attack":"Atac","heist":"Jaf","magic":"Magie","energy_1":"Energie +1",
	"energy_2":"Energie +2","energy_3":"Energie +3","shield":"Scut"}


func authored_id(index: int, count: int) -> int:
	return roundi(float(index) * tile_types.size() / count)


func kind(index: int, count: int) -> String:
	return tile_types[authored_id(index,count)]


func rule(type: String) -> Dictionary:
	return tile_rules.get(type,{})


## Building whose level scales this tile ("" for START, energy, shields, attack and heist).
func owner(index: int, count: int) -> String:
	var type := kind(index,count)
	return str(rule(type).get("building",""))


func tiles_for(building: String, count: int) -> PackedInt32Array:
	var tiles := PackedInt32Array()
	for index in range(1, count):
		if owner(index, count) == building:
			tiles.append(index)
	return tiles


func tiles_of(type: String, count: int) -> PackedInt32Array:
	var tiles := PackedInt32Array()
	for index in range(count):
		if kind(index,count) == type:
			tiles.append(index)
	return tiles


func level_value(building: String, level: int) -> int:
	var table: Array = level_tables.get(building,[])
	return int(table[clampi(level,0,table.size() - 1)]) if not table.is_empty() else 0


func max_table_level(building: String) -> int:
	return maxi(0,(level_tables.get(building,[]) as Array).size() - 1)


## Value of one tile at x1 for the given level of its building. Integer, rounded half up.
## Coins and build points follow the village factor (1.0 for the first village); energy and MAGIC do not.
func tile_amount(type: String, level: int) -> int:
	var r := rule(type)
	var value := 0
	match str(r.get("scale","fixed")):
		"percent":
			value = (int(r.base)*level_value(str(r.building),level) + 50)/100
		"table":
			value = level_value(str(r.building),level)
		"fixed":
			value = int(r.get("base",0))
	return scaled(value) if str(r.get("resource","")) in ["coins","build_points"] else value


# ---- Buildings (Etapa 4.5) ------------------------------------------------------------------------

## Economic factor of the current village: growth ^ index (1.0, 1.6, 2.56 ...).
func village_factor(index := -1) -> float:
	return pow(village_growth,village_index if index < 0 else index)


## Applies the village factor once, rounded half up. Identity for the first village.
func scaled(value: int, index := -1) -> int:
	var factor := village_factor(index)
	return value if is_equal_approx(factor,1.0) else floori(value*factor + 0.5)


func max_level(building: String) -> int:
	return int(building_rules.get(building,{}).get("max_level",0))


## Price of reaching `target` (1..5), in the current village.
func upgrade_cost(target: int) -> Dictionary:
	if target < 1 or target > upgrade_costs.size():
		return {}
	var price: Dictionary = upgrade_costs[target - 1]
	return {"coins":scaled(int(price.coins)),"build_points":scaled(int(price.build_points))}


## Built level minus active damage, never below 0.
static func functional_level(built: int, damage: int) -> int:
	return maxi(0,built - damage)


## Coins to restore functional level `from` -> `from + 1`: a share of that level's coin price.
## Build points are never charged for repairs.
func repair_cost(building: String, from: int) -> int:
	var price := upgrade_cost(from + 1)
	if price.is_empty():
		return 0
	return (int(price.coins)*int(building_rules.get(building,{}).get("repair_percent",25)) + 50)/100


## Mill: extra energy from rewards, percent at a functional level.
func mill_percent(level: int) -> int:
	return level_value("right_top",level)


## Inn: extra coins for the attacker from attacks and heists, percent at a functional level.
func inn_percent(level: int) -> int:
	return level_value("right_bottom",level)


## Inn bonus applied once to the attacker's coins. The victim only ever loses `base`.
func inn_reward(base: int, level: int) -> int:
	return (base*(100 + inn_percent(level)) + 50)/100


## Rare crystals produced by one 24 h Mine cycle at a functional level (0..3).
func mine_crystals(level: int) -> int:
	return level_value("left_top",level)


## Receipt for landing on `index` with the given building level and roll multiplier.
## Shields and energy are finished by the save (they depend on the current balance).
func award(index: int, count: int, level: int, multiplier := 1) -> Dictionary:
	if index == 0:
		return {}
	var type := kind(index,count)
	var r := rule(type)
	if r.has("action") and ACTIONS.has(r.action):
		return {"tile":type,"action":str(r.action),"resource":"","amount":0,"multiplier":multiplier}
	if str(r.get("scale","")) == "refill":
		return {"tile":type,"resource":"shields","amount":0,"multiplier":multiplier}
	var per_tile := tile_amount(type,level)
	var factor := multiplier if bool(r.get("multiplied",true)) else 1
	return {"tile":type,"resource":str(r.resource),"amount":per_tile*factor,"base":per_tile,"multiplier":factor}


func unit(key: String, value: int) -> String:
	return UNITS[key][0 if value == 1 else 1] if UNITS.has(key) else key


func describe(receipt: Dictionary) -> String:
	if receipt.has("action"):
		return TITLES.get(receipt.get("tile",""),"")
	if receipt.get("resource","") == "shields":
		return "Scuturi reîncărcate"
	var text := "+%d %s" % [receipt.amount, unit(receipt.resource, int(receipt.amount))]
	var factor := int(receipt.get("multiplier",1))
	return text + ("  ·  x%d" % factor if factor > 1 else "")


# Building panel helpers. They read the same tables as the rewards above.

const CATEGORY_TILES := {"coin":"monede","construction":"ciocan","magic":"magie"}
const BUILDINGS := ["left_top","right_top","left_mid","right_mid","left_bottom","right_bottom"]


## "7 monede", "20 de monede", "1 monedă": Romanian counts take "de" from 20 upwards (and at 100, 200…).
static func count_text(value: int, one: String, many: String) -> String:
	if value == 1:
		return "1 " + one
	var rest := absi(value) % 100
	return "%d %s%s" % [value,"de " if rest >= 20 or (rest == 0 and value != 0) else "",many]


func amount_text(key: String, value: int) -> String:
	return count_text(value,UNITS[key][0],UNITS[key][1])


## Kinds of tile scaled by this building, in layout order (e.g. small, medium, large coins).
func kinds_for(building: String) -> PackedStringArray:
	var kinds := PackedStringArray()
	for type: String in tile_rules:
		if str(rule(type).get("building","")) == building and not kinds.has(type):
			kinds.append(type)
	return kinds


## Bonus paid by the tiles of this building at `level` (x1), e.g. "+3 puncte de construcție".
func bonus_text(building: String, level: int) -> String:
	var type: String = building_categories.get(building,"")
	match type:
		"energy_bonus":
			return "+%d%% energie din premii" % mill_percent(level) if mill_percent(level) > 0 else "Fără bonus de energie"
		"raid_bonus":
			return "+%d%% monede din atac și jaf" % inn_percent(level) if inn_percent(level) > 0 else "Fără bonus de atac și jaf"
		"mine":
			var crystals := mine_crystals(level)
			return "Nu produce" if crystals == 0 else "%s / 24 h" % count_text(crystals,"cristal","cristale")
	var kinds := kinds_for(building)
	if kinds.is_empty():
		return "Fără căsuțe pe tabla actuală"
	var values := PackedStringArray()
	var key := str(rule(kinds[0]).resource)
	for k: String in kinds:
		values.append(str(tile_amount(k,level)))
	return "+%s %s" % [" / +".join(values),unit(key,2 if kinds.size() > 1 else tile_amount(kinds[0],level))] + (" (mici / medii / mari)" if kinds.size() == 3 else "")


## Where the bonus applies, read from the 36-tile layout.
func scope_text(building: String, count: int) -> String:
	var type: String = building_categories.get(building,"")
	match type:
		"energy_bonus":
			return "Se aplică energiei din căsuțele de energie, din Ruleta Magică și din evenimente (nu regenerării)."
		"raid_bonus":
			return "Mărește monedele atacatorului din atacurile lui Pongo și jafurile lui Pufi. Devine activ odată cu atacul și jaful (Etapa 4.7)."
		"mine":
			return "Producție pornită manual, câte un ciclu de 24 de ore. Cristalele rare se colectează la final."
	var tiles := tiles_for(building,count).size()
	if tiles == 0:
		return "Nicio căsuță a tablei din Etapa 4.4 nu folosește această clădire. Nivelul se păstrează pentru etapele următoare."
	return "Se aplică tuturor celor %d căsuțe cu %s de pe traseu, înmulțit cu multiplicatorul aruncării." % [tiles,CATEGORY_TILES.get(type,type)]


func preview(building: String, level: int) -> String:
	var top := max_level(building)
	var heading := "Nivel maxim" if level >= top else "Nivel %d → %d" % [level, level + 1]
	var change := bonus_text(building,level) if level >= top else "%s → %s" % [bonus_text(building,level),bonus_text(building,level + 1)]
	return "%s\n%s" % [heading,change]
