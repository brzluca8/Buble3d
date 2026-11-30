extends SceneTree
## Etapa 4.7 · attacks (Pufi), heists (Pongo), fictional villages and the defence rules.
## A board · B attack · C Mine · D heist · E fictional villages · F saves · G scene and interface.
## Regressions of 4.4 / 4.5 / 4.6 are in their own suites (check_board_v44, check_buildings_v45,
## check_super_crystal), run together with this one.
## XDG_DATA_HOME=$(mktemp -d) godot --headless --fixed-fps 60 --script tools/check_raids_v47.gd
const BOARD := preload("res://scenes/board.tscn")
const Save := preload("res://scripts/board/board_save.gd")
const Profile := preload("res://scripts/developer/dev_profile.gd")
const Raids := preload("res://scripts/economy/raid_service.gd")
const Events := preload("res://scripts/economy/event_service.gd")
const ECONOMY := preload("res://assets/board/economy.tres")
const RULES := preload("res://assets/board/rules.tres")
const RaidScreen := preload("res://scripts/board/raid_screen.gd")
const T := 1800000000
const HOUR := 3600
const MINE := 0
const INN := 5
const GUARDS := [1,2,3,4,5]

class TestSave extends "res://scripts/board/board_save.gd":
	var pair := Vector2i(1,1)
	var forced := ""
	var fail_write := false
	func _draw_faces() -> Vector2i:
		return pair
	func _draw_heist() -> String:
		return Raids.draw_heist(rng,forced)
	func _commit(next: Dictionary) -> bool:
		if fail_write:
			error = "Scriere eșuată (test)"
			return false
		return super(next)

var checks := 0
var failures := 0
var prefix := "user://v47_%d_%d" % [OS.get_process_id(),Time.get_ticks_usec()]
var counter := 0
var made: Array = []


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)


func fresh(levels := [3,3,3,3,3,3]) -> TestSave:
	counter += 1
	var g := TestSave.new("%s_%d" % [prefix,counter],T)
	g.state.clock_mark = 0
	g.state.levels = levels.duplicate()
	g.state.wallet.coins = 10000
	made.append(g)
	return g


func hashes(g: RefCounted) -> Array:
	var out := []
	for slot in range(2):
		out.append(FileAccess.get_sha256(g._path(slot)) if FileAccess.file_exists(g._path(slot)) else "")
	return out


## One real roll from `origin` to `target` at x`multiplier`.
func land(g: TestSave, origin: int, target: int, multiplier := 1) -> Dictionary:
	g.busy = false
	g.state.board_position_index = origin
	g.state.last_roll = {}
	g.state.energy = 100
	g.state.tick = T
	var steps := posmod(target - origin,36)
	if steps < 2:
		steps += 36
	var first := maxi(1,steps - 6)
	g.pair = Vector2i(first,steps - first)
	var receipt := g.roll(T,multiplier)
	g.busy = false
	return receipt


func origin_for(tile: int) -> int:
	return posmod(tile - 7,36)


## Pending action of `kind` at x`multiplier` on a village prepared by `setup`.
func pending(g: TestSave, kind: String, multiplier := 1, setup := Callable()) -> Dictionary:
	land(g,origin_for(ECONOMY.tiles_of(kind,36)[0]),ECONOMY.tiles_of(kind,36)[0],multiplier)
	var village: Dictionary = g.action_village()
	if setup.is_valid():
		setup.call(village)
	return village


func calm(village: Dictionary) -> void:
	village.shields = 0
	village.damage = [0,0,0,0,0,0]
	village.levels = [3,3,3,3,3,3]


# ---- A · board -------------------------------------------------------------------------------

func board() -> void:
	check(ECONOMY.tiles_of("attack",36) == PackedInt32Array([3,12,21,31,35]),"ATAC pe căsuțele 3, 12, 21, 31, 35")
	check(ECONOMY.tiles_of("heist",36) == PackedInt32Array([8,18,26]),"JAF pe căsuțele 8, 18, 26")
	var g := fresh()
	for kind in ["attack","heist"]:
		for tile in ECONOMY.tiles_of(kind,36):
			for multiplier in [1,5,10]:
				g.state.pending_action = {}
				var before: Dictionary = g.state.duplicate(true)
				var receipt := land(g,origin_for(tile),tile,multiplier)
				var p: Dictionary = g.pending_action()
				check(receipt.landing.action == kind and int(receipt.landing.amount) == 0 and int(receipt.landing.action_id) == int(p.id),"%s %d x%d: acțiune salvată cu aruncarea" % [kind,tile,multiplier])
				check(p.kind == kind and int(p.multiplier) == multiplier and int(p.tile) == tile and not Raids.find_village(g.state,str(p.village_id)).is_empty(),"%s %d x%d: multiplicator, căsuță și sat salvate" % [kind,tile,multiplier])
				check(int(g.state.wallet.coins) == int(before.wallet.coins) + int(receipt.start_coins),"%s: aruncarea nu plătește încă nimic" % kind)
	# One action per landing; no roll while it waits.
	var waiting: Dictionary = g.state.duplicate(true)
	g.busy = false
	g.pair = Vector2i(2,3)
	check(g.roll(T,1).is_empty() and g.state == waiting and g.last_refusal.contains("așteptare"),"Aruncare refuzată cât timp acțiunea așteaptă; starea neschimbată")
	check(int(g.pending_action().id) == int(g.state.action_seq),"Id unic, crescător")
	# The multiplier cannot change after landing: the HUD value is irrelevant, the saved one pays.
	var h := fresh()
	pending(h,"attack",5,calm)
	var receipt := h.resolve_action(2,T)
	check(int(receipt.multiplier) == 5 and int(receipt.coins) == 350*5,"Recompensa folosește multiplicatorul salvat (x5)")
	check(h.pending_action().is_empty() and not h.roll(T,1).is_empty(),"După rezolvare se poate arunca din nou")
	# Other tiles never create an action.
	var k := fresh()
	for tile in [1,2,7,13,22,29]:
		land(k,origin_for(tile),tile,1)
		check(k.pending_action().is_empty(),"Căsuța %d nu creează acțiune" % tile)


# ---- B · attack ------------------------------------------------------------------------------

func attack() -> void:
	check(Raids.attack_coins(true,1) == 100 and Raids.attack_coins(false,1) == 350,"Satul 1, x1: blocat 100, reușit 350")
	check(Raids.attack_coins(false,10) == 3500 and Raids.attack_coins(true,5) == 500,"Multiplicatorul înmulțește monedele")
	for level in range(6):
		check(Raids.inn_bonus(350,level) == [0,35,70,105,140,175][level],"Han %d: +%d%% la atac" % [level,level*10])
	check(Raids.inn_bonus(1750,5) == 875 and 1750 + Raids.inn_bonus(1750,5) == 2625,"Exemplu: reușit x5, Han 5 = 1750 + 875 = 2625")
	# Blocked by a shield.
	var g := fresh()
	g.state.levels[INN] = 5
	var village := pending(g,"attack",5,func(v: Dictionary) -> void:
		calm(v)
		v.shields = 2)
	var coins := int(g.state.wallet.coins)
	var r := g.resolve_action(2,T)
	var after: Dictionary = g.state.last_action
	check(r.result == "blocked" and int(r.shields_before) == 2 and int(r.shields_after) == 1 and int(r.damage_after) == 0,"Scut: un scut consumat, nicio avarie")
	check(int(r.coins) == 500 and int(r.inn_bonus) == 250 and int(r.total) == 750 and int(g.state.wallet.coins) == coins + 750,"Blocat x5 cu Han 5: 500 + 250")
	check(Raids.find_village(g.state,str(village.id)).shields == 1 and Raids.find_village(g.state,str(village.id)).damage == [0,0,0,0,0,0],"Satul fictiv salvat: 1 scut, fără avarii")
	check(not after.presented and after.event.type == "attack_completed" and after.event.result == "blocked" and int(after.event.multiplier) == 5 and int(after.event_points) == 0,"Eveniment attack_completed pregătit, fără puncte noi")
	# Success.
	var s := fresh()
	s.state.levels[INN] = 5
	var target := pending(s,"attack",5,calm)
	coins = int(s.state.wallet.coins)
	r = s.resolve_action(3,T)
	check(r.result == "damaged" and int(r.damage_before) == 0 and int(r.damage_after) == 1 and int(r.functional_before) == 3 and int(r.functional_after) == 2,"Reușit: avarie 0 → 1, funcțional 3 → 2")
	check(int(r.total) == 2625 and int(s.state.wallet.coins) == coins + 2625,"Reușit x5, Han 5: +2625")
	check(Raids.find_village(s.state,str(target.id)).damage[3] == 1 and s.state.damage == [0,0,0,0,0,0],"Avaria e pe satul fictiv, nu pe satul jucătorului")
	# Multiplier changes coins only.
	for m in [1,10]:
		var x := fresh()
		pending(x,"attack",m,calm)
		var rx := x.resolve_action(1,T)
		check(int(rx.damage_after) == 1 and int(rx.shields_after) == 0 and int(rx.coins) == 350*m,"x%d: o singură avarie, monede ×%d" % [m,m])
		var y := fresh()
		pending(y,"attack",m,func(v: Dictionary) -> void:
			calm(v)
			v.shields = 3)
		var ry := y.resolve_action(1,T)
		check(int(ry.shields_after) == 2 and int(ry.coins) == 100*m,"x%d: un singur scut consumat" % m)
	# Ineligible buildings: refused BEFORE any shield is spent; nothing changes.
	var e := fresh()
	pending(e,"attack",1,func(v: Dictionary) -> void:
		calm(v)
		v.shields = 2
		v.damage[2] = 2
		v.levels[4] = 1
		v.damage[4] = 1
		v.levels[5] = 0)
	var frozen: Dictionary = e.state.duplicate(true)
	var files := hashes(e)
	for slot in [2,4,5]:
		check(e.resolve_action(slot,T).is_empty() and e.state == frozen and hashes(e) == files,"Clădirea %d indisponibilă: refuz, scutul rămâne" % slot)
	var v: Dictionary = e.action_village()
	check(e.action_block(v,"attack",2) == "Avarii maxime (2/2)" and e.action_block(v,"attack",4) == "Avarii maxime (2/2)" or e.action_block(v,"attack",4) == "Nivel funcțional 0","Motivul indisponibilității explicat")
	check(e.action_block(v,"attack",5) == "Clădire neconstruită","Clădire neconstruită explicată")
	# Level 1 building: only one damage.
	var one := fresh()
	pending(one,"attack",1,func(vv: Dictionary) -> void:
		calm(vv)
		vv.levels[1] = 1)
	var ro := one.resolve_action(1,T)
	check(int(ro.functional_after) == 0 and not one.can_damage(1,one.state.villages.filter(func(q: Dictionary) -> bool: return q.id == ro.village_id)[0]),"Nivel 1: o singură avarie, apoi indisponibilă")
	# Double tap / repeat: the second resolve is refused.
	var d := fresh()
	pending(d,"attack",2,calm)
	var first := d.resolve_action(2,T)
	var snapshot: Dictionary = d.state.duplicate(true)
	check(not first.is_empty() and d.resolve_action(2,T).is_empty() and d.resolve_action(3,T).is_empty() and d.state == snapshot,"Dublu tap / repetare: o singură acțiune, monede o singură dată")
	# Failed save: nothing granted, nothing consumed.
	var f := fresh()
	pending(f,"attack",1,func(vv: Dictionary) -> void:
		calm(vv)
		vv.shields = 1)
	var kept: Dictionary = f.state.duplicate(true)
	f.fail_write = true
	check(f.resolve_action(2,T).is_empty() and f.state == kept,"Scriere eșuată: fără monede, fără scut consumat, acțiunea rămâne")
	f.fail_write = false
	check(not f.resolve_action(2,T).is_empty(),"Reluare după eroare: aceeași acțiune se rezolvă")


# ---- C · Mine --------------------------------------------------------------------------------

func mine() -> void:
	var g := fresh()
	var village := pending(g,"attack",1,calm)
	var v: Dictionary = g.action_village()
	check(not g.mine_attackable(v) and g.action_block(v,"attack",MINE).begins_with("Protejată"),"Mina protejată cât timp o clădire de pază e intactă")
	var frozen: Dictionary = g.state.duplicate(true)
	check(g.resolve_action(MINE,T).is_empty() and g.state == frozen,"Atacul pe Mina protejată e refuzat fără efect")
	for count in range(5):
		var partial := v.duplicate(true)
		for i in range(count):
			partial.damage[GUARDS[i]] = 1
		check(not g.mine_attackable(partial),"%d/5 clădiri avariate: Mina rămâne protejată" % count)
	# Unlock: every guard damaged at least once (through real attacks on the same village).
	var fragments := int(g.state.wallet.fragments)
	var mine_before: Dictionary = g.state.mine.duplicate(true)
	for slot: int in GUARDS:
		if g.pending_action().is_empty():
			land(g,origin_for(3),3,1)
			var next: Dictionary = g.state.duplicate(true)
			next.pending_action.village_id = str(village.id)
			g._commit(next)
		check(not g.resolve_action(slot,T).is_empty(),"Clădirea de pază %d avariată" % slot)
	v = Raids.find_village(g.state,str(village.id))
	check(g.mine_attackable(v) and g.action_block(v,"attack",MINE).is_empty(),"Toate cele 5 avariate: Mina devine atacabilă")
	land(g,origin_for(3),3,1)
	var next2: Dictionary = g.state.duplicate(true)
	next2.pending_action.village_id = str(village.id)
	g._commit(next2)
	var r := g.resolve_action(MINE,T)
	check(r.result == "damaged" and int(r.damage_after) == 1,"Mina deblocată: atacul reușește")
	check(int(g.state.wallet.fragments) == fragments and g.state.mine == mine_before,"Atacul nu dă cristale și nu atinge cronometrul Minei")


# ---- D · heist -------------------------------------------------------------------------------

func heist() -> void:
	# Etapa 4.7.3: the heist became Pufi's three-reel slot (CONFIG/raids.json heist.outcomes): jackpot
	# (3 lingouri) 5%, big (3 saci) 10%, medium (3 monede) 15%, small (pereche) 50%, none (consolare)
	# 20%; 1500/1000/700/450/175 at x1 (expected ~540, close to the 4.7 heist's ~550).
	check(Raids.heist_total_weight() == 100,"Probabilitățile jafului însumează 100")
	var odds := {"jackpot":0.05,"big":0.10,"medium":0.15,"small":0.50,"none":0.20}
	var coins_x1 := {"jackpot":1500,"big":1000,"medium":700,"small":450,"none":175}
	for id: String in odds:
		check(is_equal_approx(Raids.heist_probability(id),odds[id]) and Raids.heist_coins(id,1) == coins_x1[id],"Jaf %s: %d%%, %d monede la x1" % [id,roundi(odds[id]*100.0),coins_x1[id]])
	check(Raids.heist_coins("jackpot",10) == 15000,"Jackpot x10 = 15000")
	var rng := RandomNumberGenerator.new()
	rng.seed = 470
	var seen := {"jackpot":0,"big":0,"medium":0,"small":0,"none":0}
	var draws := 30000
	for i in range(draws):
		seen[Raids.draw_heist(rng)] += 1
	for id: String in seen:
		check(absf(float(seen[id])/draws - Raids.heist_probability(id)) < 0.012,"Distribuție %s: %.3f" % [id,float(seen[id])/draws])
	check(Raids.draw_heist(rng,"jackpot") == "jackpot" and Raids.draw_heist(rng,"necunoscut") in seen.keys(),"Forțarea acceptă doar rezultate configurate")
	# Real transaction for each outcome and multiplier.
	for outcome in seen.keys():
		for m in [1,3,10]:
			var g := fresh()
			g.forced = outcome
			g.state.levels[INN] = 4
			var village := pending(g,"heist",m,func(v: Dictionary) -> void:
				v.coins = 100000
				v.coins_max = 100000
				v.shields = 3)
			var coins := int(g.state.wallet.coins)
			var r := g.resolve_action(2,T)
			var base := Raids.heist_coins(outcome,m)
			var after := Raids.find_village(g.state,str(village.id))
			check(int(r.stolen) == base and int(after.coins) == 100000 - base,"Jaf %s x%d: victima pierde exact %d" % [outcome,m,base])
			check(int(r.inn_bonus) == Raids.inn_bonus(base,4) and int(r.total) == base + int(r.inn_bonus) and int(g.state.wallet.coins) == coins + int(r.total),"Jaf %s x%d: Han +40%% separat, plătit de joc" % [outcome,m])
			check(int(after.shields) == 3 and after.damage == [0,0,0,0,0,0] and r.event.type == "heist_completed","Jaful nu consumă scuturi și nu avariază")
	# Victim limit.
	var poor := fresh()
	poor.forced = "big"
	var pv := pending(poor,"heist",5,func(v: Dictionary) -> void: v.coins = 700)
	var rp := poor.resolve_action(0,T)
	check(int(rp.base) == Raids.heist_coins("big",5) and int(rp.stolen) == 700 and int(Raids.find_village(poor.state,str(pv.id)).coins) == 0,"Victima are doar 700: se fură 700, soldul ajunge la 0")
	var broke: Dictionary = Raids.find_village(poor.state,str(pv.id))
	check(poor.action_targets(broke,"heist").is_empty() and poor.action_block(broke,"heist",2) == "Satul nu mai are monede","Sat fără monede: jaf indisponibil, explicat")
	land(poor,origin_for(8),8,1)
	check(str(poor.pending_action().village_id) != str(pv.id),"Un sat fără monede nu este ales pentru jaf")
	# The chosen building never changes the outcome.
	var outcomes := []
	for slot in range(6):
		var c := fresh()
		c.rng.seed = 99
		pending(c,"heist",1)
		c.rng.seed = 1234
		outcomes.append(str(c.resolve_action(slot,T).result))
	check(outcomes.count(outcomes[0]) == 6,"Aceeași extragere pentru orice clădire aleasă")


# ---- E · fictional villages ------------------------------------------------------------------

func villages() -> void:
	var g := fresh([2,4,1,3,5,0])
	land(g,origin_for(3),3,1)
	var list: Array = g.state.villages
	var names: Array = Raids.village_rules().names
	check(list.size() == int(Raids.village_rules().count),"%d sate fictive create la prima acțiune" % list.size())
	var ids := {}
	for v: Dictionary in list:
		ids[v.id] = true
		check(v.kind == "fictional" and names.has(v.name) and Raids.valid_village(v,g._integer),"%s: sat de joc valid" % v.name)
		for slot in range(6):
			var player := int(g.state.levels[slot])
			check(int(v.levels[slot]) >= mini(1,ECONOMY.max_level(ECONOMY.BUILDINGS[slot])) and int(v.levels[slot]) <= ECONOMY.max_level(ECONOMY.BUILDINGS[slot]) and absi(int(v.levels[slot]) - player) <= 1 or (player == 0 and int(v.levels[slot]) == 1),"%s: nivel apropiat de progresul jucătorului" % v.name)
		check(not v.has("facebook") and not v.has("player_id") and str(v.id).begins_with("fv_"),"Fără identități reale")
	check(ids.size() == list.size(),"ID-uri stabile și unice")
	# Persistent: reload keeps the same villages.
	var again := Save.new(g.save_prefix.trim_suffix("_board_v3"),T)
	check(again.state.villages == g.state.villages,"Satele fictive persistă după repornire")
	# Controlled regeneration, documented: never a full reset in one step.
	var v: Dictionary = list[0].duplicate(true)
	v.coins = 0
	v.damage = [0,2,1,0,0,0]
	v.shields = 0
	v.updated = T
	Raids.regenerate(v,T + 6*HOUR)
	check(int(v.coins) == 6*800 and v.damage == [0,1,1,0,0,0] and int(v.shields) == 0,"6 h: +4800 monede, o avarie reparată, încă fără scut")
	Raids.regenerate(v,T + 8*HOUR)
	check(int(v.shields) == 0 and int(v.coins) == 8*800,"Regenerarea pornește de la ultima actualizare")
	Raids.regenerate(v,T + 30*HOUR)
	check(int(v.shields) <= 3 and int(v.coins) <= int(v.coins_max),"Plafonată la maxim")
	# Always at least one eligible action; exhausted villages are replaced.
	var x := fresh()
	land(x,origin_for(3),3,1)
	for village: Dictionary in x.state.villages:
		for slot in range(6):
			village.damage[slot] = mini(2,int(village.levels[slot]))
		village.coins = 0
	var next: Dictionary = x.state.duplicate(true)
	next.pending_action = {}
	x._commit(next)
	var before_ids: Array = x.state.villages.map(func(q: Dictionary) -> String: return str(q.id))
	land(x,origin_for(12),12,1)
	var chosen: Dictionary = x.action_village()
	check(not chosen.is_empty() and not x.action_targets(chosen,"attack").is_empty() and not before_ids.has(str(chosen.id)),"Toate satele epuizate: unul este înlocuit cu un sat nou, cu ținte disponibile")
	for kind in ["attack","heist"]:
		var z := fresh()
		for i in range(12):
			z.state.pending_action = {}
			land(z,origin_for(ECONOMY.tiles_of(kind,36)[0]),ECONOMY.tiles_of(kind,36)[0],1)
			check(not z.action_targets(z.action_village(),kind).is_empty(),"%s #%d: există mereu o țintă" % [kind,i])
			z.resolve_action_auto(T)


# ---- F · saves -------------------------------------------------------------------------------

func saves() -> void:
	check(Save.VERSION == 11,"Salvare v11")
	var g := fresh()
	var village := pending(g,"heist",3)
	var waiting: Dictionary = g.pending_action().duplicate(true)
	var reopened := Save.new(g.save_prefix.trim_suffix("_board_v3"),T)
	check(reopened.pending_action() == waiting and reopened.action_village() == g.action_village(),"Închis înainte de alegere: acțiunea așteaptă identic (fără reruncare)")
	check(reopened.roll(T,1).is_empty(),"După repornire nu se poate arunca înainte de rezolvare")
	var r := g.resolve_action(1,T)
	reopened = Save.new(g.save_prefix.trim_suffix("_board_v3"),T)
	check(reopened.unpresented_action() == r and int(reopened.state.wallet.coins) == int(g.state.wallet.coins),"Închis după rezultat: chitanța și monedele păstrate, se prezintă din chitanță")
	check(Raids.find_village(reopened.state,str(village.id)).coins == Raids.find_village(g.state,str(village.id)).coins,"Ținta fictivă salvată în aceeași tranzacție")
	check(not reopened.acknowledge_action(int(r.id) + 1) and reopened.acknowledge_action(int(r.id)) and reopened.unpresented_action().is_empty(),"Confirmarea afișării, numai pentru chitanța corectă")
	check(not reopened.acknowledge_action(int(r.id)),"A doua confirmare refuzată")
	# Journal.
	var j := fresh()
	for i in range(int(Raids.config().journal_limit) + 5):
		pending(j,"attack" if i % 2 == 0 else "heist",1)
		j.resolve_action_auto(T)
	check(j.state.raid_log.size() == int(Raids.config().journal_limit),"Jurnal limitat la %d intrări" % int(Raids.config().journal_limit))
	var entry: Dictionary = j.state.raid_log[-1]
	check(entry.direction == "outgoing" and entry.source == "fictional" and entry.has_all(["attacker","victim","building","result","shield_used","time","coins_lost"]),"Intrare jurnal: atacator, clădire, rezultat, scut, dată, monede")
	var own := fresh()
	own.state.shields = 1
	own.resolve_attack(2)
	var test_entry: Dictionary = own.state.raid_log[-1]
	check(test_entry.source == "test" and test_entry.direction == "incoming" and test_entry.shield_used,"Atac de test asupra satului propriu: marcat TEST, nu atac real")
	# v10 save -> v11 in memory, file untouched; first action writes v11.
	var old := fresh()
	var ten: Dictionary = old.state.duplicate(true)
	ten.version = 10
	for field in ["pending_action","last_action","villages","raid_log","action_seq","village_seq"]:
		ten.erase(field)
	ten.wallet.coins = 4321
	ten.levels = [1,2,3,4,5,0]
	old._commit(ten)
	var files := hashes(old)
	var up := Save.new(old.save_prefix.trim_suffix("_board_v3"),T)
	check(up.error.is_empty() and up.state.version == 11 and up.state.pending_action == {} and up.state.villages == [] and up.state.raid_log == [],"v10 → v11: câmpuri noi neutre")
	check(up.state.wallet.coins == 4321 and up.state.levels == [1,2,3,4,5,0] and hashes(up) == files,"Progres păstrat, fișierul nerescris la încărcare")
	# Invalid raid data is rejected (falls back to the other copy).
	var bad := fresh()
	pending(bad,"attack",2)
	var good: Dictionary = bad.state.duplicate(true)
	var broken: Dictionary = good.duplicate(true)
	broken.seq = int(good.seq) + 1
	broken.villages[0].damage[1] = 5
	var file := FileAccess.open(bad._path(int(broken.seq) % 2),FileAccess.WRITE)
	file.store_string(JSON.stringify(broken))
	file.close()
	var fallback := Save.new(bad.save_prefix.trim_suffix("_board_v3"),T)
	check(fallback.state == good,"Sat fictiv invalid (avarie 5): copia bună este folosită")
	broken.villages = good.villages
	broken.pending_action.multiplier = 7
	file = FileAccess.open(bad._path(int(broken.seq) % 2),FileAccess.WRITE)
	file.store_string(JSON.stringify(broken))
	file.close()
	check(Save.new(bad.save_prefix.trim_suffix("_board_v3"),T).state == good,"Multiplicator invalid în acțiune: respins")
	# Events: hook prepared, no points, never double.
	var ev := fresh()
	check(ev.start_event(str(Events.definitions()[0].id),T) and Events.status(ev.state.event,T) == "active","Festival activ")
	pending(ev,"attack",2,calm)
	var points_before := int(ev.state.get("event",{}).get("points",0))
	var er := ev.resolve_action(2,T)
	check(int(er.event_points) == 0 and int(ev.state.get("event",{}).get("points",0)) == points_before,"Atacul nu adaugă puncte de eveniment încă (fără dublare)")
	# Server-ready receipt fields.
	check(er.has_all(["id","attacker_id","victim_id","village_id","target_kind","stolen" if er.kind == "heist" else "coins","inn_bonus","multiplier","time"]),"Chitanța conține datele pentru serverul viitor")


# ---- G · scene and interface -----------------------------------------------------------------

func scene() -> void:
	var map = BOARD.instantiate()
	map.save_prefix = Profile.PREFIX
	root.add_child(map)
	await process_frame
	var g = map.game
	check(g.reset_profile(true),"Profil DEBUG resetat")
	g.set_resource("coins",5000)
	for i in range(6):
		g.set_level(i,3)
	map.get_node("DeveloperPanel").sync_map()
	g.set_energy(50)
	g.force_landing(3)
	map.hud.select_multiplier(2)
	map._roll()
	map._finish()
	check(not g.pending_action().is_empty() and int(g.pending_action().multiplier) == 2,"Aterizare reală pe ATAC x2: acțiune salvată")
	await create_timer(1.6).timeout
	# Etapa 4.7.4: the attack first offers three villages (Pongo); the village opens once one is chosen.
	check(map.raid_active() and map.attack_flow.picker.visible and map.attack_flow.picker.cards.size() == 3 and not map.hud.dock.visible,"Fereastra cu trei sate se deschide; butonul de aruncare ascuns")
	await _pick_first(map)
	check(map.raid_active() and map.raid_screen.phase == "select" and not map.hud.dock.visible,"Satul advers se deschide; butonul de aruncare ascuns")
	check(not map.path.visible and not map.pawn.visible,"Traseul și Lerik se retrag din satul advers")
	var village: Dictionary = g.action_village()
	for slot in range(6):
		check(map.village.levels[slot] == int(village.levels[slot]),"Model %d arată nivelul satului fictiv" % slot)
	check(map.raid_screen.confirm_button.disabled,"Nicio clădire aleasă automat")
	# Touch in 3D on a building.
	var target_slot: int = g.action_targets(village,"attack")[0]
	var model: Node3D = map.village.models[target_slot]
	var picked := -1
	for lift in [0.6,1.0,0.3,1.4]:
		var screen: Vector2 = map.camera.unproject_position(model.global_position + Vector3.UP*lift)
		if map.village.pick(map.camera,screen) == target_slot:
			map._select_at(screen)
			picked = map.raid_screen.selected
			break
	check(picked == target_slot,"Atingerea clădirii în 3D o selectează")
	# Unavailable building is explained and cannot be confirmed.
	map.raid_screen.choose(MINE)
	check(map.raid_screen.confirm_button.disabled and map.raid_screen.status_label.text.contains("Protejată"),"Mina protejată: marcată și explicată")
	map.raid_screen.choose(target_slot)
	check(not map.raid_screen.confirm_button.disabled,"Clădire disponibilă: se poate confirma")
	var coins_before := int(g.state.wallet.coins)
	map.raid_screen._confirm()
	map.raid_screen._confirm()
	check(g.pending_action().is_empty() and int(g.state.action_seq) == 1 and not g.state.last_action.is_empty(),"Dublu tap pe confirmare: o singură tranzacție")
	check(map.raid_screen.phase == "play" and map.raid_active(),"Animația rulează în satul advers")
	check(int(map.hud.coins.text) == coins_before,"Monedele se dezvăluie abia la rezultat")
	map.raid_screen.speed_changed.emit(2.0)
	await create_timer(0.8).timeout
	map.raid_screen.skip_requested.emit()
	await process_frame
	var receipt: Dictionary = g.state.last_action
	check(map.raid_screen.phase == "result","Sari peste: rezultatul apare imediat")
	var texts: Dictionary = RaidScreen.result_text(receipt)
	check(map.raid_screen.result_title.text == texts.title and map.raid_screen.result_total.text.contains(str(int(receipt.total))),"Textul rezultatului vine din chitanță")
	if receipt.result == "damaged":
		check(map.village.damage_count(target_slot) == int(receipt.damage_after),"Avaria vizibilă = avaria salvată")
	_no_overlap(map,"rezultat")
	map.raid_screen.done_requested.emit(int(receipt.id))
	await process_frame
	check(not map.raid_active() and map.hud.dock.visible and map.path.visible and g.state.last_action.presented,"Înapoi în sat: interfața și traseul revin, chitanța confirmată")
	for slot in range(6):
		check(map.village.levels[slot] == int(g.state.levels[slot]) and map.village.damage_count(slot) == int(g.state.damage[slot]),"Model %d revine la satul jucătorului" % slot)
	# Later: the pending action stays; the main button reopens it. (Etapa 4.7.3: the heist now opens
	# Pufi's sequence, tested in check_pufi_heist.gd; this screen's mechanics are checked on the attack.)
	g.prepare_action("heist",3)
	map._refresh()
	check(map.hud.roll_button.text.begins_with("JEFUIEȘTE CU PUFI") and not map.hud.roll_button.disabled,"Butonul principal: JEFUIEȘTE CU PUFI")
	g.cancel_action()
	g.prepare_action("attack",3)
	map._refresh()
	check(map.hud.roll_button.text.begins_with("ATACĂ") and not map.hud.roll_button.disabled,"Butonul principal: ATACĂ CU PONGO")
	map._roll()
	check(map.raid_active() and map.attack_flow.picker.visible,"Butonul redeschide atacul (nu aruncă): fereastra cu satele")
	await _pick_first(map)
	check(map.raid_active() and map.raid_screen.kind == "attack","Satul ales se deschide")
	await process_frame
	_no_overlap(map,"selecție")
	map.raid_screen.later_requested.emit()
	check(not map.raid_active() and not g.pending_action().is_empty(),"Mai târziu: acțiunea rămâne salvată")
	# Restart before choosing: reopens the same action.
	var waiting: Dictionary = g.pending_action().duplicate(true)
	map.free()
	map = BOARD.instantiate()
	map.save_prefix = Profile.PREFIX
	root.add_child(map)
	await process_frame
	await process_frame
	check(map.raid_active() and map.game.pending_action() == waiting and map.raid_screen.phase == "select","Repornire: satul advers se redeschide pe aceeași acțiune")
	# Resolve, then restart before the result is acknowledged: result from the receipt.
	var attack_slot := int(map.game.action_targets(map.game.action_village(),"attack")[0])
	map.raid_screen.choose(attack_slot)
	map.raid_screen._confirm()
	var saved: Dictionary = map.game.state.last_action.duplicate(true)
	var wallet := int(map.game.state.wallet.coins)
	map.free()
	map = BOARD.instantiate()
	map.save_prefix = Profile.PREFIX
	root.add_child(map)
	await process_frame
	await process_frame
	check(map.raid_screen.phase == "result" and map.raid_screen.result_title.text.begins_with("ATAC") and int(map.game.state.wallet.coins) == wallet and map.game.unpresented_action() == saved,"Repornire după rezultat: afișat din chitanță, fără a doua plată")
	map.raid_screen.done_requested.emit(int(saved.id))
	await process_frame
	check(not map.raid_active() and map.game.unpresented_action().is_empty(),"Confirmat după repornire")
	# DEBUG cancel while the village is open closes it.
	map.game.prepare_action("attack",1)
	map.open_raid()
	check(map.raid_active() and map.attack_flow.picker.visible,"Fereastra cu satele e deschisă")
	map.game.cancel_action()
	map._refresh()
	check(not map.raid_active(),"Anulare DEBUG: fereastra și satul advers se închid")
	# DEBUG page «Atac și jaf»: every instant test runs the real transactions and reports ✔.
	var panel = map.get_node("DeveloperPanel")
	check(panel.pages.size() == 12 and is_instance_valid(panel.raid_status),"Pagina DEBUG «Atac și jaf»")
	var cases := [["Atac blocat",panel._test_attack.bind("blocked")],["Atac reușit",panel._test_attack.bind("damaged")],
		["Mina protejată",panel._test_mine.bind(false)],["Mina deblocată",panel._test_mine.bind(true)],["2 avarii",panel._test_two_damages],
		["x10",panel._test_attack_x10],["Jaf mic",panel._test_heist.bind("small",-1)],["Jaf mare",panel._test_heist.bind("big",-1)],
		["Jackpot",panel._test_heist.bind("jackpot",-1)],["Victimă săracă",panel._test_heist.bind("big",300)],["Han 0–5",panel._test_inn],
		["Repetare",panel._test_repeat],["Repornire",panel._test_restart],["Distribuție",panel._test_distribution]]
	for item: Array in cases:
		panel.notice.text = ""
		item[1].call()
		check(panel.notice.text.begins_with("✔"),"DEBUG «%s»: %s" % [item[0],panel.notice.text])
	panel.refresh_data()
	check(panel.raid_log.text.contains("[SAT FICTIV]") or panel.raid_log.text.contains("jackpot"),"Jurnalul afișat în pagină")
	panel._test_interrupt()
	await create_timer(1.2).timeout
	check(map.raid_screen.phase == "result","DEBUG «Întrerupe animația»: rezultatul apare din chitanță")
	map.raid_screen.done_requested.emit(int(map.game.state.last_action.id))
	await process_frame
	# Release: the forced outcomes live only in the DEBUG profile.
	var plain := TestSave.new("%s_release" % prefix,T)
	made.append(plain)
	check(not plain.has_method("force_heist") and not plain.has_method("cancel_action"),"Profilul normal nu are forțări sau anulări")
	map.free()
	await process_frame


## Chooses the first of the three offered villages in the window and waits for the transition.
func _pick_first(map: Node) -> void:
	var id := str(map.game.action_candidates()[0].id)
	map.attack_flow.picker.chosen.emit(id)
	await create_timer(1.3).timeout


func _no_overlap(map: Node, phase: String) -> void:
	var view: Rect2 = map.get_viewport().get_visible_rect()
	var r = map.raid_screen
	var shown: Array[Rect2] = []
	for panel: Control in [r.banner,r.card,r.play_bar,r.result_panel]:
		if panel.visible:
			var box := Rect2(panel.position,panel.size)
			check(view.encloses(box),"Panou în ecran (%s)" % phase)
			for other in shown:
				check(not other.intersects(box),"Panouri fără suprapuneri (%s)" % phase)
			shown.append(box)


func _run() -> void:
	board()
	attack()
	mine()
	heist()
	villages()
	saves()
	await scene()
	for g in made:
		for slot in range(2):
			DirAccess.remove_absolute(g._path(slot))
	print("Etapa 4.7: %d verificări, %d erori." % [checks,failures])
	quit(1 if failures else 0)
