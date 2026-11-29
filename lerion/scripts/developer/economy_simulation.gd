extends RefCounted
const Profile := preload("res://scripts/developer/dev_profile.gd")
const RULES := preload("res://assets/board/rules.tres")
var cancelled := false

func run(source: Dictionary, count: int, tree: SceneTree, seed_value := 2801) -> Dictionary:
	if not OS.is_debug_build() or count not in [100,1000,10000]:
		return {}
	var current := Profile.new(true)
	var baseline := Profile.new(true)
	current.state = source.duplicate(true)
	baseline.state = source.duplicate(true)
	baseline.state.levels.fill(0)
	current.rng.seed = seed_value
	baseline.rng.seed = seed_value
	var report := {"seed":seed_value,"requested":count,"completed":0,"categories":{},
		"rewards":{},"baseline_rewards":{},"energy_spent":0,"energy_from_tiles":0,"event_points":0,
		"crystal_charge_end":0,"regen_per_day":86400.0/float(RULES.regeneration_seconds),
		"energy_supplied":0,"baseline_energy_supplied":0,"start_passes":0,"start_coins":0,
		"levels":source.levels.duplicate()}
	# Etapa 4.7: a copied state may hold a pending ATAC / JAF; resolve it on the copy so rolls can start.
	for model in [current,baseline]:
		if not model.pending_action().is_empty():
			model.busy = false
			var first: Dictionary = model.resolve_action_auto(int(source.tick))
			if not first.is_empty():
				model.acknowledge_action(int(first.id))
	# Refill only at zero so energy-cap behaviour stays part of the experiment.
	for i in range(count):
		if cancelled:
			break
		for model in [current,baseline]:
			model.busy = false
			if model.state.energy < 1:
				var field := "energy_supplied" if model == current else "baseline_energy_supplied"
				report[field] += 100
				model.set_resource("energy",100)
			var receipt: Dictionary = model.roll(int(source.tick))
			if receipt.is_empty():
				return {"error":model.error}
			var key := "rewards" if model == current else "baseline_rewards"
			var award: Dictionary = receipt.landing
			if not award.is_empty() and award.has("action"):
				report[key][award.action] = int(report[key].get(award.action,0))+1
				# Etapa 4.7: the action is resolved on its first eligible building (real transaction),
				# so the next roll is allowed and its coins count in the report.
				model.busy = false
				var done: Dictionary = model.resolve_action_auto(int(source.tick))
				if not done.is_empty():
					model.acknowledge_action(int(done.id))
					report[key]["coins"] = int(report[key].get("coins",0)) + int(done.total)
			elif not award.is_empty():
				report[key][award.resource] = int(report[key].get(award.resource,0))+int(award.amount)
			if model == current:
				var kind: String = model.ECONOMY.kind(model.state.board_position_index,36)
				report.categories[kind] = int(report.categories.get(kind,0))+1
				report.energy_spent += 1
				if award.get("resource") == "energy":
					report.energy_from_tiles += int(award.amount)
				report.event_points += int(receipt.get("event_points",0))
				report.start_coins += int(receipt.start_coins)
				report.start_passes += int(receipt.start_coins > 0)
		report.completed += 1
		if i%50 == 49 and tree != null:
			await tree.process_frame
	report.crystal_charge_end = int(current.state.crystal_charge)
	report.net_energy = int(report.energy_supplied) - int(report.energy_spent)
	report.cancelled = cancelled
	return report
