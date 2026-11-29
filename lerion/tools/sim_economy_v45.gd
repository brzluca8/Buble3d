extends SceneTree
## Etapa 4.5 economy simulation for the first village (302 000 coins, 1 330 build points, 28 upgrades).
## Uses the real roll / upgrade / wheel / Mine transactions on an in-memory DEBUG profile.
## A = implemented economy (tiles, START, energy tiles, MAGIC wheels, Mill, Mine and, from Etapa 4.7,
##     the real attacks / heists on fictional villages: resolved on the first eligible building).
## B = A + ASSUMED event energy (not implemented yet; see the constant).
## XDG_DATA_HOME=$(mktemp -d) godot --headless --script tools/sim_economy_v45.gd
const Profile := preload("res://scripts/developer/dev_profile.gd")
const ECONOMY := preload("res://assets/board/economy.tres")
const RULES := preload("res://assets/board/rules.tres")
const Crystal := preload("res://scripts/crystal/super_crystal_service.gd")
const DAY := 86400
const MAX_DAYS := 60
## B assumption (placeholder for Etapa 4.8, NOT game data): event energy per day.
const ASSUMED_EVENT_ENERGY := 85
const SLOTS := {"mine":0,"mill":1,"workshop":2,"lab":3,"market":4,"inn":5}


func _initialize() -> void:
	call_deferred("_run")


## Picks the next upgrade: the preferred building when affordable, else the cheapest affordable one.
func buy(game: Profile, prefer: Array) -> bool:
	var bought := false
	while true:
		var choice := -1
		for slot: int in prefer:
			if game.upgrade_block(slot).is_empty():
				choice = slot
				break
		if choice < 0:
			var best := INF
			for slot in range(6):
				if game.upgrade_block(slot).is_empty():
					var price := float(ECONOMY.upgrade_cost(int(game.state.levels[slot]) + 1).coins)
					if price < best:
						best = price
						choice = slot
		if choice < 0:
			return bought
		game.upgrade(choice,int(game.state.levels[choice]))
		bought = true
	return bought


func done(game: Profile) -> bool:
	for slot in range(6):
		if int(game.state.levels[slot]) < game.max_level(slot):
			return false
	return true


func run(multiplier: int, daily_energy: int, occasional: bool, prefer: Array, estimate: bool, seed_value: int) -> Dictionary:
	var game := Profile.new(true)
	game.reset_profile(true)
	game.rng.seed = seed_value
	game.state.energy = 0
	game.state.debug_regen_off = true
	var cost := RULES.roll_cost(multiplier)
	var rolls := 0
	var coins_tiles := 0
	var coins_start := 0
	var coins_estimated := 0
	var energy_tiles := 0
	var now := 1800000000
	for day in range(MAX_DAYS):
		# Daily energy: regeneration (an active player spends it as it comes; an occasional one is capped at 100).
		var regen := daily_energy if not occasional else mini(daily_energy,maxi(0,RULES.energy_max - int(game.state.energy)))
		game.state.energy = int(game.state.energy) + regen + (ASSUMED_EVENT_ENERGY if estimate else 0)
		# The Mine: collect and restart once a day when built (rare crystals, not part of the coin budget).
		game.collect_mine(now)
		game.start_mine(now)
		while int(game.state.energy) >= cost:
			game.busy = false
			var receipt: Dictionary = game.roll(now,multiplier)
			if receipt.is_empty():
				break
			game.busy = false
			rolls += 1
			coins_start += int(receipt.start_coins)
			var landing: Dictionary = receipt.landing
			if landing.get("resource","") == "coins":
				coins_tiles += int(landing.amount)
			elif landing.get("resource","") == "energy":
				energy_tiles += int(landing.amount)
			elif landing.has("action"):
				# Etapa 4.7: the real transaction (village coins limit the heist, Inn bonus once).
				var done: Dictionary = game.resolve_action_auto(now)
				if not done.is_empty():
					game.acknowledge_action(int(done.id))
					coins_estimated += int(done.total)
			# Etapa 4.6: the most valuable wheel the MAGIC allows (energy / build points count; chests do not).
			var wheels: PackedStringArray = Crystal.available(game.state)
			if not wheels.is_empty() and not game.spin_wheel(now,wheels[-1]).is_empty():
				game.acknowledge_spin(int(game.state.last_spin.id))
			buy(game,prefer)
			if done(game):
				return {"days":day + 1,"rolls":rolls,"coins_tiles":coins_tiles,"coins_start":coins_start,"coins_actions":coins_estimated,"energy_tiles":energy_tiles,"done":true}
		now += DAY
	return {"days":MAX_DAYS,"rolls":rolls,"coins_tiles":coins_tiles,"coins_start":coins_start,"coins_actions":coins_estimated,"energy_tiles":energy_tiles,"done":false,"levels":game.state.levels}


func _run() -> void:
	var active := 144
	var scenarios := [
		["Activ x1, cel mai ieftin întâi",1,active,false,[]],
		["Activ x2",2,active,false,[]],
		["Activ x5",5,active,false,[]],
		["Activ x10",10,active,false,[]],
		["Ocazional x1 (o sesiune/zi, energie max 100)",1,active,true,[]],
		["Activ x1, Piața prioritar",1,active,false,[SLOTS.market]],
		["Activ x1, Atelierul prioritar",1,active,false,[SLOTS.workshop]],
		["Activ x1, ordine inversă (Han, Moară, Mină)",1,active,false,[SLOTS.inn,SLOTS.mill,SLOTS.mine]]]
	print("| Scenariu | A: zile | A: aruncări | A: monede căsuțe / START / atac+jaf | B (A + energie evenimente estimată): zile |")
	print("|---|---|---|---|---|")
	for scenario: Array in scenarios:
		var a := {"days":0.0,"rolls":0.0,"tiles":0.0,"start":0.0,"actions":0.0,"done":0}
		var b := {"days":0.0,"done":0}
		var seeds := [11,22,33]
		for seed_value in seeds:
			var ra := run(scenario[1],scenario[2],scenario[3],scenario[4],false,seed_value)
			a.days += ra.days
			a.rolls += ra.rolls
			a.tiles += ra.coins_tiles
			a.start += ra.coins_start
			a.actions += ra.coins_actions
			a.done += int(ra.done)
			var rb := run(scenario[1],scenario[2],scenario[3],scenario[4],true,seed_value)
			b.days += rb.days
			b.done += int(rb.done)
		var n := float(seeds.size())
		print("| %s | %.1f%s | %d | %d / %d / %d | %.1f%s |" % [scenario[0],a.days/n,"" if a.done == seeds.size() else " (neterminat)",int(a.rolls/n),int(a.tiles/n),int(a.start/n),int(a.actions/n),
			b.days/n,"" if b.done == seeds.size() else " (neterminat)"])
	quit()
