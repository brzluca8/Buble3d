extends SceneTree
## Etapa 4.5 · buildings and economy: per-building levels, costs, Market / Workshop / Laboratory /
## Inn / Mill bonuses, the Crystal Mine (24 h cycles), damage, the Mine's last line of defence,
## repairs, save v9 and compatibility with Etapa 4.4.
## XDG_DATA_HOME=$(mktemp -d) godot --headless --fixed-fps 60 --script tools/check_buildings_v45.gd
const BOARD := preload("res://scenes/board.tscn")
const Save := preload("res://scripts/board/board_save.gd")
const Profile := preload("res://scripts/developer/dev_profile.gd")
const ECONOMY := preload("res://assets/board/economy.tres")
const RULES := preload("res://assets/board/rules.tres")
const Energy := preload("res://scripts/economy/energy_service.gd")
const Crystal := preload("res://scripts/crystal/super_crystal_service.gd")
const T := 1800000000
const DAY := 86400
## Slots: 0 Mine, 1 Mill, 2 Workshop, 3 Laboratory, 4 Market, 5 Inn.
const MINE := 0
const MILL := 1
const WORKSHOP := 2
const LAB := 3
const MARKET := 4
const INN := 5

class TestSave extends "res://scripts/board/board_save.gd":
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
var prefix := "user://v45_%d_%d" % [OS.get_process_id(),Time.get_ticks_usec()]
var counter := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)


func fresh() -> TestSave:
	counter += 1
	var g := TestSave.new("%s_%d" % [prefix,counter],T)
	g.state.clock_mark = 0
	return g


func clean(g: RefCounted) -> void:
	for slot in range(2):
		DirAccess.remove_absolute(g._path(slot))


func hashes(g: RefCounted) -> Array:
	var out := []
	for slot in range(2):
		out.append(FileAccess.get_sha256(g._path(slot)) if FileAccess.file_exists(g._path(slot)) else "")
	return out


func land(g: TestSave, origin: int, target: int, multiplier := 1) -> Dictionary:
	g.busy = false
	g.state.board_position_index = origin
	g.state.last_roll = {}
	# Etapa 4.7: each case starts without a pending ATAC / JAF action (rolls wait for it; see check_raids_v47).
	g.state.pending_action = {}
	g.state.energy = 100
	g.state.tick = T
	var steps := posmod(target - origin,36)
	var first := maxi(1,steps - 6)
	g.pair = Vector2i(first,steps - first)
	var receipt := g.roll(T,multiplier)
	g.busy = false
	return receipt


func rich(g: RefCounted, coins := 10000000, points := 100000) -> void:
	g.state.wallet.coins = coins
	g.state.wallet.build_points = points


# ---- A. Levels, B. Costs -------------------------------------------------------------------------

func levels_and_costs() -> void:
	var g := fresh()
	var limits := [3,5,5,5,5,5]
	for slot in range(6):
		check(g.max_level(slot) == limits[slot],"Nivel maxim %s = %d" % [g.building_id(slot),limits[slot]])
	var prices := [[1000,10],[3000,25],[8000,45],[16000,70],[30000,100]]
	for i in range(5):
		var cost := ECONOMY.upgrade_cost(i + 1)
		check(cost.coins == prices[i][0] and cost.build_points == prices[i][1],"Cost nivel %d → %d" % [i,i + 1])
	check(ECONOMY.upgrade_cost(0).is_empty() and ECONOMY.upgrade_cost(6).is_empty(),"Niveluri inexistente fără preț")
	# Totals from the configuration.
	var village := Vector2i.ZERO
	var upgrades := 0
	for slot in range(6):
		var total := Vector2i.ZERO
		for target in range(1,g.max_level(slot) + 1):
			var c := ECONOMY.upgrade_cost(target)
			total += Vector2i(int(c.coins),int(c.build_points))
			upgrades += 1
		check(total == (Vector2i(12000,80) if slot == MINE else Vector2i(58000,250)),"Total %s: %s" % [g.building_id(slot),str(total)])
		village += total
	check(village == Vector2i(302000,1330) and upgrades == 28,"Satul întreg: 302.000 monede, 1.330 puncte, 28 upgrade-uri")
	# Buy the whole village with exactly enough: everything ends at 0, the Mine stops at 3.
	g.state.wallet.coins = 302000
	g.state.wallet.build_points = 1330
	for slot in range(6):
		for level in range(g.max_level(slot)):
			check(g.upgrade(slot,level),"Upgrade %s %d → %d" % [g.building_id(slot),level,level + 1])
	check(g.state.levels == [3,5,5,5,5,5] and g.state.wallet.coins == 0 and g.state.wallet.build_points == 0,"Toate cele 28 de upgrade-uri, sold exact 0")
	check(not g.upgrade(MINE,3) and g.last_refusal == "Nivel maxim.","Mina nu trece de nivelul 3")
	check(not g.upgrade(MARKET,5) and g.last_refusal == "Nivel maxim.","Piața nu trece de nivelul 5")
	var reloaded := Save.new(g.save_prefix.trim_suffix("_board_v3"),T)
	check(reloaded.error.is_empty() and reloaded.state.levels == [3,5,5,5,5,5],"Niveluri 5 și Mina 3 salvate și încărcate")
	clean(g)
	# Insufficient, failed save, double purchase.
	var h := fresh()
	h.state.wallet.coins = 999
	h.state.wallet.build_points = 10
	var before: Dictionary = h.state.duplicate(true)
	check(not h.upgrade(MARKET,0) and h.state == before,"Monede insuficiente: refuz fără cost")
	h.state.wallet.coins = 1000
	h.state.wallet.build_points = 9
	check(not h.upgrade(MARKET,0) and h.state.levels[MARKET] == 0,"Puncte insuficiente: refuz")
	rich(h)
	h.fail_write = true
	before = h.state.duplicate(true)
	check(not h.upgrade(MARKET,0) and h.state == before,"Salvare eșuată: nimic cumpărat")
	h.fail_write = false
	check(h.upgrade(MARKET,0) and not h.upgrade(MARKET,0) and h.state.levels[MARKET] == 1,"Fără dublă cumpărare a aceluiași nivel")
	clean(h)
	# Invalid levels are rejected when loading.
	var bad := fresh()
	rich(bad)
	bad._commit(bad.state.duplicate(true))
	for broken in [[MINE,4],[MARKET,6]]:
		var copy: Dictionary = bad.state.duplicate(true)
		copy.levels[broken[0]] = broken[1]
		copy.seq = int(bad.state.seq) + 1
		var file := FileAccess.open(bad._path(int(copy.seq) % 2),FileAccess.WRITE)
		file.store_string(JSON.stringify(copy))
		file.close()
		var loaded := Save.new(bad.save_prefix.trim_suffix("_board_v3"),T)
		check(loaded.state.levels[broken[0]] != broken[1] and not loaded.recovery_notice.is_empty(),"Nivel invalid respins: %s" % str(broken))
	clean(bad)


# ---- C-E. Market, Workshop, Laboratory ----------------------------------------------------------

func tile_bonuses() -> void:
	var g := fresh()
	var market := [100,130,170,240,330,450]
	var base := {"coin_small":1,"coin_medium":4,"coin_large":11}
	var values := {"coin_small":100,"coin_medium":200,"coin_large":400}
	for level in range(6):
		g.state.levels[MARKET] = level
		for kind: String in base:
			for m in [1,5,10]:
				var receipt := land(g,0 if base[kind] > 1 else 35,base[kind],m)
				var per: int = (values[kind]*market[level] + 50)/100
				check(receipt.landing.amount == per*m,"Piața %d %s x%d = %d" % [level,kind,m,per*m])
	check(ECONOMY.tile_amount("coin_small",1) == 130 and ECONOMY.tile_amount("coin_medium",4) == 660 and ECONOMY.tile_amount("coin_large",5) == 1800,"Valori aprobate 130 / 660 / 1800")
	# Damage lowers the bonus at once; repair restores it.
	g.state.levels[MARKET] = 5
	g.state.damage[MARKET] = 2
	check(land(g,35,1).landing.amount == 240,"Piața 5 cu 2 avarii plătește ca nivelul 3")
	g.state.wallet.coins = 100000
	check(not g.repair(MARKET,true).is_empty() and land(g,35,1).landing.amount == 450,"După reparare: din nou 450")
	var workshop := [3,4,6,9,13,18]
	var lab := [10,12,14,16,18,20]
	for level in range(6):
		g.state.levels[WORKSHOP] = level
		g.state.levels[LAB] = level
		for m in [1,5,10]:
			var before: Dictionary = g.state.duplicate(true)
			var built := land(g,0,2,m)
			check(built.landing.amount == workshop[level]*m and g.state.wallet.build_points == before.wallet.build_points + workshop[level]*m,"Atelier %d x%d = %d" % [level,m,workshop[level]*m])
			# Etapa 4.6: MAGIC is capped at 200; start from 0 so the full value is credited.
			g.state.wallet.magic_points = 0
			before = g.state.duplicate(true)
			var magic := land(g,0,5,m)
			check(magic.landing.amount == lab[level]*m and g.state.wallet.magic_points == before.wallet.magic_points + lab[level]*m and g.state.wallet.fragments == before.wallet.fragments,"Laborator %d x%d = %d, fără cristale rare" % [level,m,lab[level]*m])
	check(land(g,0,2,5).landing.amount == 90 and true,"Atelier 5 la x5 = 90")
	g.state.levels[WORKSHOP] = 3
	check(land(g,0,2,5).landing.amount == 45,"Exemplu: nivel 3, x5 = 45")
	g.state.levels[WORKSHOP] = 5
	check(land(g,0,2,10).landing.amount == 180,"Exemplu: nivel 5, x10 = 180")
	g.state.damage[WORKSHOP] = 1
	check(land(g,0,2,1).landing.amount == 13,"Atelier 5 cu o avarie: +13 (nivel funcțional 4)")
	g.state.levels[LAB] = 5
	g.state.wallet.magic_points = 0
	check(land(g,0,5,5).landing.amount == 100,"Exemplu: Laborator 5, x5 = 100 MAGIE")
	g.state.energy = 0
	g._commit(g.state.duplicate(true))
	var loaded := Save.new(g.save_prefix.trim_suffix("_board_v3"),T)
	check(loaded.state.wallet.magic_points == g.state.wallet.magic_points and loaded.state.damage[WORKSHOP] == 1,"MAGIE și avarii salvate")
	clean(g)


# ---- F. Inn, G. Mill ----------------------------------------------------------------------------

func inn_and_mill() -> void:
	var g := fresh()
	for level in range(6):
		check(ECONOMY.inn_percent(level) == [0,10,20,30,40,50][level],"Han nivel %d: +%d%%" % [level,ECONOMY.inn_percent(level)])
		check(ECONOMY.inn_reward(1000,level) == 1000 + 100*level,"Jaf de 1000 la Han %d = %d" % [level,1000 + 100*level])
	check(ECONOMY.inn_reward(1000,3) == 1300 and ECONOMY.inn_reward(1000,5) == 1500,"Exemplele 1300 și 1500")
	# Prepared only: attack and heist tiles still pay nothing, whatever the Inn level.
	g.state.levels[INN] = 5
	var before: Dictionary = g.state.duplicate(true)
	var attack := land(g,0,3,5)
	check(attack.landing.action == "attack" and attack.landing.amount == 0 and g.state.wallet == before.wallet,"Han 5: atacul nu acordă încă monede")
	# Mill: shared service, rounded half up, once.
	var table := [0,5,10,15,20,25]
	for level in range(6):
		check(ECONOMY.mill_percent(level) == table[level],"Moara nivel %d: +%d%%" % [level,table[level]])
	check(Energy.with_bonus(100,25) == 125 and Energy.with_bonus(3,25) == 4 and Energy.with_bonus(1,25) == 1 and Energy.with_bonus(30,25) == 38,"Rotunjire: 125 / 4 / 1 / 38")
	g.state.levels[MILL] = 5
	for m in [1,10]:
		var receipt := land(g,26,32,m)
		var asked := Energy.with_bonus(3*m,25)
		check(receipt.landing.amount == asked and receipt.landing.bonus_percent == 25 and g.state.energy == 100 - m + asked,"Căsuța +3 la x%d cu Moara 5: +%d" % [m,asked])
	g.state.damage[MILL] = 2
	check(land(g,26,32,1).landing.amount == Energy.with_bonus(3,15),"Moara avariată: bonusul scade la +15%")
	g.state.damage[MILL] = 0
	# Wheel energy prize with the Mill, exactly once (Etapa 4.6: Blue wheel, energy 30).
	g.state.wallet.magic_points = 50
	g.state.energy = 0
	g.state.last_spin = {}
	var spin := Crystal.spin(g.state,"blue",{"category":"energy","option":2},g.mill_percent())
	var base := 30
	check(spin.amount == Energy.with_bonus(base,25) and g.state.energy == Energy.with_bonus(base,25) and spin.base_amount == base,"Ruleta: energie %d → %d cu Moara 5" % [base,spin.amount])
	# Event energy: the Mill bonus once (the old event-only table is gone).
	g.busy = false
	g.start_event("pufi_festival",T)
	g.state.event.points = 5000
	g.state.energy = 0
	var claim := g.claim_event_reward("p700",T + 1)
	check(claim.amount == 125 and claim.bonus_percent == 25 and g.state.energy == 125,"Eveniment: 100 → 125, o singură dată")
	# Regeneration is unchanged by the Mill.
	var regen := {"energy":10,"tick":T,"clock_mark":0}
	Energy.regenerate(regen,T + 600)
	check(regen.energy == 11,"Regenerarea naturală rămâne +1 la 10 minute")
	clean(g)


# ---- H. Mine ------------------------------------------------------------------------------------

func mine() -> void:
	var g := fresh()
	check(g.mine_status(T).state == "unbuilt" and g.start_mine(T).is_empty(),"Mina neconstruită nu pornește")
	rich(g)
	g.upgrade(MINE,0)
	check(g.mine_status(T).state == "idle","Gata de pornire, fără producție automată")
	check(g.mine_status(T + 5*DAY).state == "idle" and g.collect_mine(T + 5*DAY).is_empty(),"Fără producție fără pornire manuală")
	var started := g.start_mine(T)
	check(started.cycle_id == 1 and started.end == T + DAY and started.level_at_start == 1,"Pornire manuală: ciclul #1, 24 h")
	check(g.start_mine(T + 10).is_empty(),"Un singur ciclu activ")
	check(g.collect_mine(T + DAY - 1).is_empty() and g.last_refusal == "Producția nu este gata.","Colectare prematură refuzată")
	var saved: Dictionary = g.state.duplicate(true)
	var restarted := Save.new(g.save_prefix.trim_suffix("_board_v3"),T + 100)
	check(restarted.state.mine == saved.mine and restarted.mine_status(T + 100).state == "producing","Ciclul se păstrează după repornire")
	var got := g.collect_mine(T + 5*DAY)
	check(got.crystals == 1 and got.cycle_id == 1 and g.state.wallet.fragments == saved.wallet.fragments + 1,"După 5 zile: un singur ciclu, 1 cristal")
	check(g.collect_mine(T + 5*DAY).is_empty() and g.state.wallet.fragments == saved.wallet.fragments + 1,"Un singur premiu pe ciclu")
	# Upgrade during a cycle: this cycle keeps its starting level, the next one uses the new level.
	g.start_mine(T + 6*DAY)
	check(g.upgrade(MINE,1),"Upgrade în timpul ciclului")
	check(g.collect_mine(T + 7*DAY).crystals == 1,"Ciclul pornit la nivel 1 dă 1 cristal")
	g.start_mine(T + 7*DAY)
	check(g.collect_mine(T + 8*DAY).crystals == 2,"Ciclul următor dă 2")
	# Level 3 with damage during the cycle, then repair before collecting.
	g.upgrade(MINE,2)
	for case: Array in [[0,3],[1,2],[2,1]]:
		g.state.damage = [0,0,0,0,0,0]
		g.start_mine(T + 9*DAY)
		g.state.damage[MINE] = case[0]
		check(g.mine_status(T + 10*DAY).collectable == case[1] and g.collect_mine(T + 10*DAY).crystals == case[1],"Mina 3 cu %d avarii: %d cristale" % case)
	g.state.damage[MINE] = 0
	g.start_mine(T + 11*DAY)
	g.state.damage[MINE] = 2
	var cycle_end: int = g.state.mine.end
	check(g.repair(MINE,true).coins == 11000,"Reparare completă a Minei: 11.000 monede")
	check(g.state.mine.end == cycle_end and g.state.mine.state == "producing","Reparația nu schimbă timpul și nu repornește ciclul")
	check(g.collect_mine(T + 12*DAY).crystals == 3,"Reparată înainte de colectare: 3 cristale")
	# Functional level 0: the finished cycle waits until a repair.
	var low := fresh()
	rich(low)
	low.upgrade(MINE,0)
	low.start_mine(T)
	low.state.damage[MINE] = 1
	check(low.collect_mine(T + DAY).is_empty() and low.mine_status(T + DAY).state == "ready","Nivel funcțional 0: fără colectare")
	check(low.start_mine(T + DAY).is_empty(),"Nu se pornește alt ciclu peste unul necolectat")
	low.repair(MINE)
	check(low.collect_mine(T + DAY).crystals == 1,"După reparare se colectează")
	# Never more than 3 per cycle; never negative.
	var top := 0
	for level in range(4):
		for hurt in range(3):
			top = maxi(top,ECONOMY.mine_crystals(maxi(0,level - hurt)))
			check(ECONOMY.mine_crystals(maxi(0,level - hurt)) >= 0,"Producție nenegativă")
	check(top == 3,"Maximum 3 cristale pe ciclu")
	# Clock moved back: progress never goes backwards and nothing is granted twice.
	var clocked := fresh()
	rich(clocked)
	clocked.upgrade(MINE,0)
	clocked.start_mine(T + 1000)
	check(clocked.mine_status(T).remaining == DAY and clocked.collect_mine(T).is_empty(),"Ceas dat înapoi: timpul rămas nu crește, nimic acordat")
	# A failed save at collection grants nothing and keeps the cycle.
	clocked.fail_write = true
	var kept: Dictionary = clocked.state.duplicate(true)
	check(clocked.collect_mine(T + 2*DAY).is_empty() and clocked.state == kept,"Colectare cu salvare eșuată: fără cristale")
	clocked.fail_write = false
	check(clocked.collect_mine(T + 2*DAY).crystals == 1,"Reîncercare: o singură colectare")
	for save in [g,low,clocked]:
		clean(save)


# ---- I. Damage, J. Mine protection, K. Repairs --------------------------------------------------

func damage_and_repairs() -> void:
	var g := fresh()
	rich(g)
	g.state.levels = [3,5,5,5,5,1]
	g.state.shields = 0
	check(g.functional_level(MARKET) == 5,"Fără avarii: funcțional = construit")
	check(g.resolve_attack(MARKET).result == "damaged" and g.functional_level(MARKET) == 4 and g.state.levels[MARKET] == 5,"O avarie: funcțional 4, construit 5")
	check(g.resolve_attack(MARKET).result == "damaged" and g.functional_level(MARKET) == 3,"Două avarii: funcțional 3")
	check(g.resolve_attack(MARKET).result == "refused" and g.damage(MARKET) == 2,"Maximum două avarii")
	check(g.resolve_attack(INN).result == "damaged" and g.functional_level(INN) == 0 and g.resolve_attack(INN).result == "refused","Nivel 1: o singură avarie efectivă")
	check(not g.upgrade(MARKET,5) and not g.upgrade(INN,1) and g.last_refusal.contains("avariată"),"Fără upgrade cât este avariată")
	# Shields absorb a complete attack first.
	g.state.shields = 2
	var blocked := g.resolve_attack(WORKSHOP)
	check(blocked.result == "blocked" and g.state.shields == 1 and g.damage(WORKSHOP) == 0,"Scutul oprește atacul, fără avarie")
	g.state.shields = 0
	# Last line of defence.
	g.state.damage = [0,0,0,0,0,0]
	for guard in [MILL,WORKSHOP,LAB,MARKET]:
		g.state.damage[guard] = 1
	check(not g.mine_attackable() and g.resolve_attack(MINE).result == "refused" and g.damage(MINE) == 0,"4/5 clădiri avariate: Mina protejată")
	g.state.damage[INN] = 1
	check(g.mine_attackable() and g.resolve_attack(MINE).result == "damaged" and g.damage(MINE) == 1,"5/5: Mina atacabilă")
	g._commit(g.state.duplicate(true))
	check(not g.repair(LAB).is_empty() and not g.mine_attackable(),"Repararea unei clădiri protejează Mina din nou")
	check(g.damage(MINE) == 1 and Save.new(g.save_prefix.trim_suffix("_board_v3"),T).state.damage[MINE] == 1,"Avaria existentă a Minei rămâne salvată")
	check(g.resolve_attack(MINE).result == "refused","Atac nou respins cât e protejată")
	# Repairs: 25% for regular buildings, 100% for the Mine, coins only.
	var r := fresh()
	r.state.levels = [3,5,5,5,5,5]
	r.state.wallet.coins = 50000
	r.state.wallet.build_points = 777
	r.state.damage[MARKET] = 2
	check(r.repair_price(MARKET,1) == 4000 and r.repair_price(MARKET) == 11500,"Piața 5 cu 2 avarii: 4.000 apoi 7.500 = 11.500")
	r.state.levels[WORKSHOP] = 3
	r.state.damage[WORKSHOP] = 1
	check(r.repair_price(WORKSHOP) == 2000,"Funcțional 2 → 3: 2.000")
	r.state.damage[MINE] = 2
	check(r.repair_price(MINE,1) == 3000 and r.repair_price(MINE) == 11000,"Mina 3 cu 2 avarii: 3.000 + 8.000 = 11.000")
	var one := r.repair(MARKET)
	check(one.coins == 4000 and one.levels == 1 and r.damage(MARKET) == 1 and r.state.wallet.coins == 46000 and r.state.wallet.build_points == 777,"Reparare individuală: 4.000, fără puncte")
	var rest := r.repair(MARKET,true)
	check(rest.coins == 7500 and r.damage(MARKET) == 0 and r.functional_level(MARKET) == 5,"Reparare completă a restului: 7.500")
	r.state.wallet.coins = 2999
	var poor: Dictionary = r.state.duplicate(true)
	check(r.repair(MINE).is_empty() and r.state == poor and r.last_refusal == "Îți lipsește 1 monedă.","Sold insuficient: refuz exact")
	r.state.wallet.coins = 20000
	r.fail_write = true
	poor = r.state.duplicate(true)
	check(r.repair(MINE,true).is_empty() and r.state == poor,"Reparare cu salvare eșuată: nimic schimbat")
	r.fail_write = false
	check(r.repair(MINE,true).coins == 11000 and r.state.wallet.build_points == 777,"Mina: 100% din monede, fără puncte")
	for save in [g,r]:
		clean(save)


# ---- L. Compatibility, village factor ------------------------------------------------------------

func compatibility() -> void:
	# v7 file (no shields, magic, damage or Mine) -> loads as v9 with neutral fields, not rewritten.
	var g := fresh()
	var old: Dictionary = g.state.duplicate(true)
	old.version = 7
	for field in ["shields","damage","mine"]:
		old.erase(field)
	old.wallet = {"coins":5432,"fragments":21,"build_points":98,"tickets":2,"quest_tokens":6}
	old.levels = [3,2,1,3,0,2]
	old.energy = 88
	old.board_position_index = 22
	old.last_roll = {"a":4,"b":4,"from":14,"start_coins":0,"landing":{"resource":"quest_tokens","amount":3}}
	g._commit(old)
	var files := hashes(g)
	var loaded := Save.new(g.save_prefix.trim_suffix("_board_v3"),T)
	check(loaded.error.is_empty() and loaded.state.version == Save.VERSION,"v7 → versiunea curentă se încarcă")
	check(loaded.state.levels == old.levels and loaded.state.energy == 88 and loaded.state.board_position_index == 22,"Niveluri, energie, poziție păstrate")
	for key in old.wallet:
		check(loaded.state.wallet[key] == old.wallet[key],"Resursa %s păstrată" % key)
	check(loaded.state.wallet.magic_points == 0 and loaded.state.shields == ECONOMY.shields_initial and loaded.state.damage == [0,0,0,0,0,0] and loaded.state.mine.state == "idle" and loaded.state.mine.cycle_id == 0,"Câmpuri v8 și v9 neutre, Mina neactivată, fără cristale retroactive")
	check(loaded.state.last_roll.landing == {"resource":"quest_tokens","amount":3},"Chitanța veche validă")
	check(hashes(loaded) == files,"Încărcarea nu rescrie salvarea")
	# v8 file -> v9.
	var v8 := fresh()
	var eight: Dictionary = v8.state.duplicate(true)
	eight.version = 8
	eight.erase("damage")
	eight.erase("mine")
	eight.levels = [1,3,3,3,3,3]
	eight.shields = 2
	eight.wallet.magic_points = 40
	v8._commit(eight)
	var up := Save.new(v8.save_prefix.trim_suffix("_board_v3"),T)
	check(up.error.is_empty() and up.state.version == Save.VERSION and up.state.levels == eight.levels and up.state.shields == 2 and up.state.wallet.magic_points == 40 and up.state.damage == [0,0,0,0,0,0],"v8 → v9 fără pierderi")
	# Alternate copies: a broken newest copy falls back to the previous one.
	rich(up)
	up.upgrade(MARKET,3)
	var good: Dictionary = up.state.duplicate(true)
	var broken: Dictionary = good.duplicate(true)
	broken.seq = int(good.seq) + 1
	broken.damage = [0,0,0,0,3,0]
	var file := FileAccess.open(up._path(int(broken.seq) % 2),FileAccess.WRITE)
	file.store_string(JSON.stringify(broken))
	file.close()
	var fallback := Save.new(up.save_prefix.trim_suffix("_board_v3"),T)
	check(fallback.state == good and not fallback.recovery_notice.is_empty(),"Copie alternativă: avarie invalidă respinsă, se folosește copia bună")
	for save in [g,v8]:
		clean(save)
	# Board and dice unchanged.
	check(ECONOMY.tile_types.size() == 36 and RULES.multipliers == PackedInt32Array([1,2,3,5,10]),"Tabla de 36 de căsuțe și multiplicatorii 4.4 neschimbați")
	# Village factor: 1.0 here, 1.6 per later village, applied once.
	check(is_equal_approx(ECONOMY.village_factor(0),1.0) and is_equal_approx(ECONOMY.village_factor(1),1.6) and is_equal_approx(ECONOMY.village_factor(2),2.56),"Factor sat 1,0 / 1,6 / 2,56")
	check(ECONOMY.scaled(1000,0) == 1000 and ECONOMY.scaled(1000,1) == 1600 and ECONOMY.upgrade_cost(1).coins == 1000,"Primul sat cu factor 1,0")


# ---- Scene: panel, Mine window, Developer Panel ---------------------------------------------------

func scene() -> void:
	var normal := Save.new("user://v45_normal",T)
	normal.state.wallet.coins = 4242
	normal._commit(normal.state.duplicate(true))
	var normal_files := hashes(normal)
	root.size = Vector2i(720,1280)
	var map = BOARD.instantiate()
	map.save_prefix = Profile.PREFIX
	root.add_child(map)
	await process_frame
	var game: Profile = map.game
	check(game.reset_profile(true),"Profil DEBUG")
	game.set_resource("coins",500000)
	game.set_resource("build_points",5000)
	check(not game.set_level(MINE,4) and game.set_level(MINE,3) and game.set_level(MARKET,5),"DEBUG: Mina 0–3, Piața 0–5")
	map.get_node("DeveloperPanel").sync_map()
	# Level 5 building: selection works, decorations shown, MAXIM.
	map._select_at(map.camera.unproject_position(map.plots.get_child(MARKET).position + Vector3.UP*0.3))
	await process_frame
	check(map.selected_plot == MARKET and map.hud.level_line.text.begins_with("MAXIM  ·  Nivel 5/5") and not map.hud.confirm.visible,"Nivel 5: MAXIM fără buton")
	check(map.village.models[MARKET].find_child("Decor5",true,false).visible and map.village.models[MARKET].find_child("Decor4",true,false).visible,"Decorațiuni nivel 4 și 5 vizibile")
	map._deselect()
	# Upgrades 3 -> 4 -> 5 through the scene: no missing mesh, effects play.
	game.set_level(WORKSHOP,3)
	map.get_node("DeveloperPanel").sync_map()
	map._select_at(map.camera.unproject_position(map.plots.get_child(WORKSHOP).position + Vector3.UP*0.3))
	for level in [3,4]:
		map._upgrade(WORKSHOP,level)
		await process_frame
		check(game.state.levels[WORKSHOP] == level + 1 and map.village.levels[WORKSHOP] == level + 1,"Upgrade în scenă %d → %d" % [level,level + 1])
	map._deselect()
	# Damaged building: AVARIATĂ, repair buttons, no upgrade button; repair through the HUD signal.
	game.set_level(LAB,4)
	game.set_damage(LAB,2)
	map.get_node("DeveloperPanel").sync_map()
	map._select_at(map.camera.unproject_position(map.plots.get_child(LAB).position + Vector3.UP*0.3))
	await process_frame
	var hud: Node = map.hud
	check(hud.damage_line.visible and hud.damage_line.text.begins_with("AVARIATĂ") and hud.damage_line.text.contains("nivel funcțional 2"),"Panou: AVARIATĂ și nivel funcțional")
	check(hud.repair_row.visible and hud.repair_one.text == "REPARĂ · %d" % game.repair_price(LAB,1) and hud.repair_all.visible and not hud.confirm.visible,"REPARĂ / REPARĂ COMPLET, fără ÎMBUNĂTĂȚEȘTE")
	check(hud.bonus_now.text == ECONOMY.bonus_text("right_mid",2),"Bonusul afișat este cel funcțional")
	var coins_before := int(game.state.wallet.coins)
	hud.repair_requested.emit(LAB,true)
	await process_frame
	check(game.damage(LAB) == 0 and int(game.state.wallet.coins) == coins_before - 2000 - 4000 and not hud.repair_row.visible and hud.confirm.visible,"Reparare completă din panou")
	map._deselect()
	# Switching from a damaged panel to an undamaged one keeps the dock on screen (no stale height).
	game.set_level(MILL,5)
	game.set_level(INN,5)
	game.set_damage(MARKET,2)
	var wallet_coins := int(game.state.wallet.coins)
	game.set_resource("coins",23500)
	game.set_resource("build_points",60)
	map.get_node("DeveloperPanel").sync_map()
	for slot in [MARKET,LAB,MARKET,WORKSHOP]:
		map._select_at(map.camera.unproject_position(map.plots.get_child(slot).position + Vector3.UP*0.3))
		for i in range(4):
			await process_frame
		var view: Vector2 = hud.get_viewport().get_visible_rect().size
		check(hud.dock.position.y > view.y*0.4 and hud.dock.get_global_rect().end.y <= view.y,"Panoul rămâne jos și întreg după %s" % game.building_id(slot))
		map._deselect()
		for i in range(4):
			await process_frame
	game.set_damage(MARKET,0)
	game.set_resource("coins",wallet_coins)
	game.set_resource("build_points",5000)
	# Mine window: start, finish via DEBUG clock, collect once.
	map._select_at(map.camera.unproject_position(map.plots.get_child(MINE).position + Vector3.UP*0.3))
	await process_frame
	check(hud.mine_button.visible,"Butonul Minei în panou")
	hud.mine_requested.emit()
	var screen: Node = map.mine_screen
	check(screen.is_open() and screen.state_label.text == "GATA DE PORNIRE" and screen.start_button.visible,"Fereastra Minei: gata de pornire")
	screen.start_requested.emit()
	screen.refresh()
	check(screen.state_label.text == "ÎN PRODUCȚIE" and screen.bar.visible and not screen.collect_button.visible,"În producție, cu bară")
	var fragments := int(game.state.wallet.fragments)
	check(game.finish_mine_cycle(),"DEBUG: ciclul se încheie")
	screen.refresh()
	check(screen.state_label.text == "GATA DE COLECTARE" and screen.collect_button.visible and screen.collect_button.text == "COLECTEAZĂ · 3","Gata de colectare: 3")
	screen.collect_requested.emit()
	screen.collect_requested.emit()
	screen.refresh()
	check(int(game.state.wallet.fragments) == fragments + 3 and screen.state_label.text == "GATA DE PORNIRE","Colectare unică din fereastră")
	# Damaged Mine in the window.
	game.state.mine.state = "idle"
	for guard in [MILL,WORKSHOP,LAB,MARKET,INN]:
		if int(game.state.levels[guard]) == 0:
			game.set_level(guard,1)
		game.set_damage(guard,1)
	check(game.mine_attackable(),"Toate cele 5 avariate")
	game.set_shields(0)
	var hit: Dictionary = map.get_node("DeveloperPanel").map.game.simulate_attack(MINE)
	check(hit.result == "damaged","Atac complet DEBUG asupra Minei")
	game.set_damage(MINE,2)
	screen.refresh()
	check(screen.state_label.text.contains("AVARIATĂ") and screen.production_label.text.contains("Producție normală: 3 cristale") and screen.production_label.text.contains("Producție actuală: 1 cristal") and screen.production_label.text.contains("Avarii: 2/2"),"Mina avariată: normal 3, actual 1, avarii 2/2")
	screen.close()
	map.free()
	check(hashes(normal) == normal_files,"Profilul normal neatins")
	for slot in range(2):
		DirAccess.remove_absolute("user://v45_normal_board_v3.%d.json" % slot)


## Regression: the first panel of a fresh scene is a damaged one (cost rows never laid out yet),
## then an undamaged building with an upgrade. The dock must shrink back and stay on screen.
func dock_regression() -> void:
	root.size = Vector2i(720,1280)
	var map = BOARD.instantiate()
	map.save_prefix = Profile.PREFIX
	root.add_child(map)
	for i in range(5):
		await process_frame
	var game: Profile = map.game
	game.reset_profile(true)
	game.set_resource("coins",23500)
	game.set_resource("build_points",60)
	for slot in range(6):
		game.set_level(slot,game.max_level(slot))
	game.set_level(LAB,4)
	game.set_damage(MARKET,2)
	map.get_node("DeveloperPanel").sync_map()
	for slot in [MARKET,LAB]:
		map._select_at(map.camera.unproject_position(map.plots.get_child(slot).position + Vector3.UP*0.3))
		for i in range(5):
			await process_frame
		var view: Vector2 = map.hud.get_viewport().get_visible_rect().size
		check(map.hud.dock.position.y > view.y*0.4 and map.hud.dock.get_global_rect().end.y <= view.y + 1.0,"Panoul rămâne jos și întreg: %s (y %d)" % [game.building_id(slot),int(map.hud.dock.position.y)])
		map._deselect()
		for i in range(5):
			await process_frame
	map.free()


func _run() -> void:
	levels_and_costs()
	tile_bonuses()
	inn_and_mill()
	mine()
	damage_and_repairs()
	compatibility()
	await scene()
	await dock_regression()
	print("Etapa 4.5: %d verificări, %d erori." % [checks,failures])
	quit(1 if failures else 0)
