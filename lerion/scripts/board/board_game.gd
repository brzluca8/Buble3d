extends "res://scripts/main.gd"

const CONSTRUCTION_PUFF := preload("res://scenes/construction_puff.tscn")
const BoardSave := preload("res://scripts/board/board_save.gd")
const RULES := preload("res://assets/board/rules.tres")
const LoopPath := preload("res://scripts/board/loop_path.gd")
const Crystal := preload("res://scripts/crystal/super_crystal_service.gd")
const CrystalGlow := preload("res://scripts/board/crystal_glow.gd")
const Polish := preload("res://scripts/board/polish.gd")
const LerikAnimator := preload("res://scripts/board/lerik_animator.gd")
const LerikModel := preload("res://scripts/characters/lerik_model.gd")
const PufiScene := preload("res://scenes/characters/pufi.tscn")
const PufiFlight := preload("res://scripts/characters/pufi_flight_controller.gd")
const HeistDirector := preload("res://scripts/heist/heist_director.gd")
const PongoPatrol := preload("res://scripts/characters/pongo_patrol.gd")
const AttackFlow := preload("res://scripts/attack/attack_flow.gd")
## Etapa 4.7.2: Pufi's size on the board (the model is 1.7 m; the castle is 8.7 m tall).
const PUFI_SCALE := 1.1
const EnvironmentLife := preload("res://scripts/board/environment_life.gd")
const Cameo := preload("res://scripts/board/cameo.gd")
var life: EnvironmentLife
var cameo_rng := RandomNumberGenerator.new()
var awaken_pending := false
var animator: LerikAnimator
var dice_reacted := false
var roll_total := 7
var polish: Polish
var aura: MeshInstance3D
var aura_material: StandardMaterial3D
var aura_tween: Tween
var last_charge := -1
var last_ready := false
const WheelScreen := preload("res://scripts/crystal/wheel_screen.gd")
const FacetTransition := preload("res://scripts/crystal/facet_transition.gd")
var facets: FacetTransition
var crystal_glow: CrystalGlow
var wheel: WheelScreen
const EventScreen := preload("res://scripts/crystal/event_screen.gd")
const Events := preload("res://scripts/economy/event_service.gd")
var event_screen: EventScreen
const ChestScreen := preload("res://scripts/crystal/chest_screen.gd")
const CardsScreen := preload("res://scripts/crystal/cards_screen.gd")
const CardService := preload("res://scripts/economy/card_service.gd")
var chest_screen: ChestScreen
var cards_screen: CardsScreen
const BuildPointsScreen := preload("res://scripts/board/build_points_screen.gd")
var build_screen: BuildPointsScreen
const MineScreen := preload("res://scripts/board/mine_screen.gd")
var mine_screen: MineScreen
var event_clock := 0.0
const RaidStage := preload("res://scripts/board/raid_stage.gd")
const RaidScreen := preload("res://scripts/board/raid_screen.gd")
const Raids := preload("res://scripts/economy/raid_service.gd")
var raid_stage: RaidStage
var raid_screen: RaidScreen
## Shared satin finish of the buildings; tinted while a fictional village is shown.
var enamel: StandardMaterial3D
var marked_damage: Array = []
@onready var sounds := $Sunete
@onready var dice := $Zaruri
@onready var path: LoopPath = $LoopPath
@onready var pawn: Node3D = $Lerik
@onready var body := $Lerik/Corp
@onready var shade: MeshInstance3D = $Lerik/Umbra
@onready var rest_scale: Vector3 = body.scale
var camera_tween: Tween
var construction_tweens := {}
var reveals := {}
var joy: Tween
var launch_yaw := 0.2
var launch_step := 0
var marked_levels: Array = []
var travel: Tween
var idle_turn: Tween
var visual_tile := 0
var walked_steps := 0
var idle_age := 0.0
var rare_joy := false
## Etapa 4.7.2: the ambient Pufi flying round the castle (presentation only).
var pufi_flight: PufiFlight
## Etapa 4.7.3: Pufi's heist (choose a village, fly there, the slot room, fly back).
var heist: HeistDirector
## Etapa 4.7.4: Pongo (Meshy) wandering through the village; lent to the attack.
var patrol: PongoPatrol
## Etapa 4.7.4: the choice of the attacked village and the transition (the village itself is raid_stage).
var attack_flow: AttackFlow


func _open_game() -> RefCounted:
	if OS.is_debug_build() and save_prefix == "user://lerion_developer/profile":
		return load("res://scripts/developer/dev_profile.gd").new()
	return BoardSave.new(save_prefix)


func _connect_mode() -> void:
	# The painted buildings share one satin finish at every level.
	enamel = StandardMaterial3D.new()
	enamel.vertex_color_use_as_albedo = true
	enamel.roughness = 0.72
	enamel.metallic_specular = 0.27
	# A faint warm rim keeps the silhouettes of roofs and towers readable against the meadow.
	enamel.rim_enabled = true
	enamel.rim = 0.22
	enamel.rim_tint = 0.55
	for group in [village,$Castel]:
		for part in group.find_children("*","MeshInstance3D",true,false):
			if not part.has_meta("decor"):
				part.material_override = enamel
	hud.preferences_changed.connect(apply_preferences)
	hud.control_touched.connect(sounds.click)
	hud.stat_popped.connect(func() -> void: sounds.play_event("hud_pop"))
	dice.ground_hit.connect(sounds.impact)
	dice.ground_hit.connect(_dice_hit)
	dice.settled.connect(_dice_settled)
	apply_preferences()
	hud.roll_requested.connect(_roll)
	hud.indices_requested.connect(path.toggle_indices)
	crystal_glow = CrystalGlow.new()
	crystal_glow.name = "SuperCristal"
	add_child(crystal_glow)
	crystal_glow.setup($Ambient.gem,glow)
	polish = Polish.new()
	polish.name = "Polish"
	add_child(polish)
	polish.setup(path,village,crystal_glow.crystal_center())
	polish.configure(hud.prefs.quality,hud.prefs.reduced)
	_make_aura()
	# Etapa 4.7.1: the Meshy Lerik replaces the procedural one (setting "lerion/lerik_model").
	body = LerikModel.install(pawn,body)
	animator = LerikAnimator.new()
	animator.name = "AnimatieLerik"
	add_child(animator)
	animator.setup(pawn,body,shade)
	life = EnvironmentLife.new()
	life.name = "ViataRegatului"
	add_child(life)
	life.setup(village,$Ambient,$Castel,$Fantana,[$Vegetatie,$Gradina])
	life.configure(hud.prefs.quality,hud.prefs.reduced)
	_add_ambient_pufi()
	patrol = PongoPatrol.new()
	patrol.name = "PatrulaPongo"
	add_child(patrol)
	patrol.setup(self)
	heist = HeistDirector.new()
	heist.name = "JafulLuiPufi"
	add_child(heist)
	heist.setup(self)
	cameo_rng.randomize()
	camera.occluders = _building_bounds()
	animator.reduced = hud.prefs.reduced
	facets = FacetTransition.new()
	facets.name = "TranzitieFatete"
	add_child(facets)
	wheel = WheelScreen.new()
	wheel.name = "RuletaMagica"
	add_child(wheel)
	wheel.setup(hud,sounds)
	wheel.spin_requested.connect(_spin_wheel)
	wheel.closed.connect(_wheel_closed)
	wheel.later_requested.connect(_wheel_later)
	hud.crystal_requested.connect(open_crystal)
	event_screen = EventScreen.new()
	event_screen.name = "Eveniment"
	add_child(event_screen)
	event_screen.setup(hud)
	event_screen.claim_requested.connect(_claim_event)
	hud.event_requested.connect(open_event)
	chest_screen = ChestScreen.new()
	chest_screen.name = "DeschidereCufar"
	add_child(chest_screen)
	chest_screen.setup(hud,sounds)
	chest_screen.open_requested.connect(_open_chest_request)
	chest_screen.closed.connect(_chest_closed)
	cards_screen = CardsScreen.new()
	cards_screen.name = "CartileMele"
	add_child(cards_screen)
	cards_screen.setup(hud)
	hud.open_chest_requested.connect(open_chest)
	hud.cards_requested.connect(open_cards)
	build_screen = BuildPointsScreen.new()
	build_screen.name = "PuncteConstructie"
	add_child(build_screen)
	build_screen.setup(hud)
	hud.build_points_requested.connect(open_build_points)
	hud.multiplier_changed.connect(_refresh)
	mine_screen = MineScreen.new()
	mine_screen.name = "MinaDeCristale"
	add_child(mine_screen)
	mine_screen.setup(hud)
	mine_screen.start_requested.connect(_start_mine)
	mine_screen.collect_requested.connect(_collect_mine)
	mine_screen.repair_requested.connect(func(full: bool) -> void: _repair(game.building_slot("left_top"),full))
	hud.mine_requested.connect(open_mine)
	hud.repair_requested.connect(_repair)
	raid_stage = RaidStage.new()
	raid_stage.name = "SatAdvers"
	add_child(raid_stage)
	raid_stage.setup(self)
	raid_stage.finished.connect(_raid_finished)
	raid_stage.impact.connect(func(receipt: Dictionary) -> void: raid_screen.show_impact(receipt))
	raid_screen = RaidScreen.new()
	raid_screen.name = "EcranAtacJaf"
	add_child(raid_screen)
	raid_screen.setup(hud)
	raid_screen.target_changed.connect(func(slot: int) -> void: raid_stage.select(slot))
	raid_screen.confirm_requested.connect(_raid_confirm)
	raid_screen.later_requested.connect(_raid_later)
	raid_screen.skip_requested.connect(func() -> void: raid_stage.skip())
	raid_screen.speed_changed.connect(func(value: float) -> void: raid_stage.set_speed(value))
	raid_screen.done_requested.connect(_raid_done)
	attack_flow = AttackFlow.new()
	attack_flow.name = "AlegereaSatuluiDeAtac"
	add_child(attack_flow)
	attack_flow.setup(self)
	attack_flow.chosen_village.connect(_open_attack_village)
	attack_flow.later.connect(_attack_later)
	game.start_scheduled_events()
	game.close_expired_events()
	_sync_crystal()
	if not game.pending_spin().is_empty():
		_recover_spin.call_deferred()
	elif not game.pending_open().is_empty():
		_recover_open.call_deferred()
	elif not game.unpresented_action().is_empty() or not game.pending_action().is_empty():
		_recover_raid.call_deferred()
	_pose(float(game.state.board_position_index))
	pawn.rotation.y = 0.20
	if OS.is_debug_build() and ProjectSettings.get_setting("lerion/developer_panel",true):
		var panel = load("res://scenes/DeveloperPanel.tscn").instantiate()
		panel.map = self
		add_child(panel)


func _last_message() -> String:
	var lap := int(game.state.laps) + 1
	var tile := int(game.state.board_position_index)
	return "START  ·  Turul %d" % lap if tile == 0 else "Căsuța %d  ·  Turul %d" % [tile,lap]


func _roll() -> void:
	if raid_active() or selected_plot >= 0 or hud.overlay.visible or wheel_open() or event_screen.is_open() or _screens_open():
		return
	# Etapa 4.7: a saved ATAC / JAF waits for its building; the main button reopens it (no new roll).
	if not game.pending_action().is_empty():
		open_raid()
		return
	var roll: Dictionary = game.roll(-1,hud.multiplier)
	if roll.is_empty():
		# Refused before anything was spent (energy for this multiplier, busy, save error): say why,
		# never animate dice for a roll that did not happen.
		_refresh()
		if not game.last_refusal.is_empty():
			message.text = game.last_refusal
		return
	if idle_turn:
		idle_turn.kill()
	hud.throwing = true
	hud.lap_revealed = false
	path.clear_flash()
	walked_steps = 0
	var origin := int(roll.from)
	var steps := int(roll.a) + int(roll.b)
	_refresh()
	sounds.toss()
	polish.ring_burst(pawn.position,Color("#ffe08a"),1.2,0.4)
	hud.spark_screen(hud.roll_button.get_global_rect().get_center(),Color("#ffe08a"))
	dice.play(Vector2i(roll.a,roll.b),camera,hud.map_window())
	camera.frame_throw(dice.global_position)
	roll_total = steps
	dice_reacted = false
	animator.watch_dice(dice.global_position)
	launch_yaw = pawn.rotation.y
	launch_step = origin
	travel = create_tween()
	travel.tween_method(_anticipate,0.0,1.0,dice.ROLL_TIME)
	travel.tween_callback(_start_walk)
	for step in range(steps):
		var start := float(origin+step)
		travel.tween_method(_pose,start,start+1.0,RULES.duration(steps)/steps)
		travel.tween_callback(_arrived.bind((origin+step+1)%RULES.tile_count))
	travel.tween_callback(_finish)


func _start_walk() -> void:
	hud.throwing = false
	animator.start_run(float(launch_step),walked_target(),path.stride)
	_show_aura(true)
	_refresh()


## Lerik watches the dice; when they settle (the face is the confirmed result) he reacts to the sum.
func _anticipate(t: float) -> void:
	if t >= 0.78 and not dice_reacted:
		dice_reacted = true
		animator.react_to_dice(roll_total)


func walked_target() -> int:
	var last: Dictionary = game.state.last_roll
	return int(last.get("a",1)) + int(last.get("b",1))


const TURN_SPEED := 10.0

func _pose(step: float) -> void:
	var here := path.at_step(step)
	var direction := path.at_step(step+0.18) - path.at_step(step-0.10)
	var next_direction := path.at_step(step+0.50) - here
	var bank := clampf(direction.signed_angle_to(next_direction,Vector3.UP),-0.40,0.40)
	var phase := fposmod(step,1.0)
	var hop := 4.0*phase*(1.0-phase)
	if game.busy and not hud.throwing:
		camera.track_path(here,path.at_step(step+3.7))
	animator.drive_run(step,bank)
	pawn.position = here + Vector3.UP * 0.038
	var heading := atan2(direction.x,direction.z)
	if game.busy and not hud.throwing:
		# Etapa 4.3: while walking, turn toward the path with a damped, speed-limited turn
		# (the first turn from the dice and every curve), never a per-frame snap.
		var dt := get_process_delta_time()
		var diff := angle_difference(pawn.rotation.y,heading)
		var turn := clampf(diff*(1.0 - exp(-dt*16.0)),-TURN_SPEED*dt,TURN_SPEED*dt)
		pawn.rotation.y = wrapf(pawn.rotation.y + turn,-PI,PI)
	else:
		pawn.rotation.y = heading
	visual_tile = posmod(roundi(step),RULES.tile_count)


func _arrived(index: int) -> void:
	walked_steps += 1
	sounds.step(index)
	polish.step_dust(pawn.position)
	if index == 0:
		_show_lap()
		animator.cheer_pass()
	message.text = "START" if index == 0 else "Căsuța %d" % index


func _finish() -> void:
	if not game.busy:
		return
	if travel:
		travel.kill()
	dice.cancel()
	hud.throwing = false
	sounds.land()
	_pose(float(game.state.board_position_index))
	# Even a skipped wrap ends facing along the curve at the destination.
	var tangent := path.at_step(visual_tile+0.025) - path.at_step(visual_tile)
	pawn.rotation.y = atan2(tangent.x,tangent.z)
	idle_turn = create_tween()
	var forward := pawn.rotation.y + angle_difference(pawn.rotation.y,0.20)
	idle_turn.tween_property(pawn,"rotation:y",forward,0.42).set_delay(0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	camera.frame_landing(pawn.position,walked_steps > 0)
	game.busy = false
	message.text = _last_message()
	_refresh()

	if not hud.lap_revealed and game.state.last_roll.start_coins > 0:
		_show_lap()
	var landing: Dictionary = game.state.last_roll.landing
	var key := str(landing.get("resource","coins"))
	var tile_kind: String = game.ECONOMY.kind(visual_tile,RULES.tile_count)
	rare_joy = tile_kind in ["magic","coin_large"] or int(landing.get("multiplier",1)) >= 5
	path.flash(visual_tile,hud.prize_color(key))
	_show_aura(false)
	var category: String = game.ECONOMY.kind(visual_tile,RULES.tile_count)
	polish.landing(path.centers[visual_tile],Color(path.CATEGORY_TINT.get(category,"ffd866")).lightened(0.25),rare_joy)
	if not landing.is_empty() and not landing.has("action"):
		polish.emote(pawn.position + Vector3.UP*1.95,str(landing.resource))
	# Rare and short: sometimes Pufi pops in to sneeze magic over a magic tile.
	if awaken_pending:
		awaken_pending = false
		get_tree().create_timer(0.7).timeout.connect(awaken)
	elif category == "magic" and cameo_rng.randf() < 0.3:
		pufi_cameo()
	var event_points := int(game.state.last_roll.get("event_points",0))
	if event_points > 0:
		hud.show_event_points(event_points,str(Events.definition(str(game.state.event.id)).name))
	_celebrate()
	if landing.has("action"):
		_action_tile(landing)
	elif landing.get("resource","") == "shields":
		_shield_tile(landing)
	elif not landing.is_empty():
		sounds.reward(landing.resource)
		if game.ECONOMY.kind(visual_tile,RULES.tile_count) == "magic":
			sounds.magic()
		var text: String = game.ECONOMY.describe(landing)
		var slot: int = game.building_at(visual_tile)
		if slot >= 0 and game.state.levels[slot] > 0:
			text += "\n%s · niv. %d" % [game.cfg.buildings.positions[slot].building,game.state.levels[slot]]
		if rare_joy:
			_camera_lift(0.085)
		var balance := int(game.state.wallet.get(landing.resource,game.state.energy))
		if key == "energy" and int(landing.get("requested",landing.amount)) > int(landing.amount):
			text += "\nPlafon tehnic de energie atins"
		hud.fly_prize(landing.resource,pawn.global_position + Vector3.UP*0.8,camera,balance,rare_joy,int(landing.amount))
		hud.show_landing(text,camera,pawn.global_position + Vector3.UP * 2.13,key)


## Attack (Pongo, from 4.7.4) and heist (Pufi, from 4.7.3) tiles: the roll already saved the pending action
## with its multiplier and its offered fictional villages; after a short beat the choice of village opens.
func _action_tile(landing: Dictionary) -> void:
	var attack: bool = landing.action == "attack"
	sounds.play_event("crystal_pulse" if attack else "click")
	var pending: Dictionary = game.pending_action()
	var where := str(game.action_village().get("name",""))
	var text := ("ATAC · x%d\nPongo pornește cu ciocanul uriaș" % int(pending.get("multiplier",1))) if attack else ("JAF · x%d\nPufi pleacă la jaf" % int(pending.get("multiplier",1)))
	hud.show_landing(text,camera,pawn.global_position + Vector3.UP*2.13,"")
	hud.react("pongo" if attack else "pufi","La atac!" if attack else "La jaf!")
	get_tree().create_timer(1.1 if not hud.prefs.reduced else 0.4).timeout.connect(func() -> void:
		if is_inside_tree() and not game.busy:
			open_raid())


## Shield tile: every village shield is refilled. The multiplier never changes it.
func _shield_tile(landing: Dictionary) -> void:
	sounds.reward("shields")
	polish.ring_burst(pawn.position,Color("#9fc8ff"),1.5,0.6)
	var capacity: int = game.ECONOMY.shield_capacity
	var text := "Scuturi reîncărcate · %d/%d" % [int(landing.get("shields",capacity)),capacity]
	if int(landing.amount) == 0:
		text = "Scuturile erau pline · %d/%d" % [capacity,capacity]
	hud.fly_prize("shields",pawn.global_position + Vector3.UP*0.8,camera,int(game.state.shields),false,maxi(1,int(landing.amount)))
	hud.show_landing(text,camera,pawn.global_position + Vector3.UP*2.13,"shields")


func _show_lap() -> void:
	hud.lap_revealed = true
	if game.busy:
		_refresh()
	_camera_lift(0.085)
	polish.start_burst(path.centers[0])
	hud.pop_stat("coins",0,1.3)
	var coins := int(game.state.last_roll.start_coins)
	sounds.reward("coins")
	hud.fly_prize("coins",path.centers[0]+Vector3.UP*0.75,camera,int(game.state.wallet.coins))
	if game.state.board_position_index == 0:
		hud.show_landing("Tur nou · +%d monede" % coins,camera,path.centers[0] + Vector3.UP * 1.0)
	else:
		hud.show_lap(coins)


func _refresh() -> void:
	super()
	_sync_crystal()
	if raid_stage != null and raid_stage.active and raid_screen.phase == "select" and game.pending_action().is_empty():
		# The pending action disappeared outside the screen (DEBUG cancel / reset): leave the village.
		_leave_raid()
	elif attack_flow != null and attack_flow.picker.visible and game.pending_action().is_empty():
		attack_flow.close()
		_raid_hud(false)
	if raid_stage == null or not raid_stage.active:
		var hurt: Array = game.state.get("damage",[0,0,0,0,0,0])
		if marked_damage != hurt:
			marked_damage = hurt.duplicate()
			for i in range(mini(hurt.size(),village.models.size())):
				village.set_damage(i,int(hurt[i]))
	if build_screen != null and build_screen.is_open():
		build_screen.refresh()
	if mine_screen != null and mine_screen.is_open():
		mine_screen.refresh()
	if marked_levels != game.state.levels:
		marked_levels = game.state.levels.duplicate()
		path.mark_levels(marked_levels, game.cfg.buildings.positions)
	var tiles := PackedInt32Array()
	if selected_plot >= 0:
		if path.flashing >= 0:
			path.clear_flash()
		var building: String = game.cfg.buildings.positions[selected_plot].id
		tiles = game.ECONOMY.tiles_for(building, RULES.tile_count)
	path.show_zone(tiles)


func _upgrade(slot: int, level: int) -> void:
	if slot != selected_plot or not game.upgrade(slot, level):
		_refresh()
		return
	sounds.upgrade()
	village.set_level(slot, level + 1)
	camera.occluders = _building_bounds()
	_refresh()
	path.pulse_zone()
	var model: Node3D = village.models[slot]
	var previous: Tween = construction_tweens.get(slot)
	if previous:
		previous.kill()
	# Models are instantiated at unit scale; animate about their ground-level root.
	_camera_lift(0.09)
	model.scale = Vector3(1.04,0.85,1.04)
	var pop := model.create_tween()
	construction_tweens[slot] = pop
	pop.tween_property(model,"scale",Vector3(0.98,1.06,0.98),0.16).set_trans(Tween.TRANS_SINE)
	pop.tween_property(model,"scale",Vector3.ONE,0.20).set_trans(Tween.TRANS_SINE)
	if reveals.has(slot):
		reveals[slot].material_overlay = null
	var part: MeshInstance3D = village.part_for_level(slot,level + 1)
	var gild := ShaderMaterial.new()
	gild.shader = preload("res://assets/board/reveal.gdshader")
	part.material_overlay = gild
	reveals[slot] = part
	pop.parallel().tween_method(func(t: float) -> void: gild.set_shader_parameter("sweep",t),0.0,1.0,0.42)
	pop.tween_callback(func() -> void:
		part.material_overlay = null
		reveals.erase(slot)
		construction_tweens.erase(slot))
	hud.spark_at(camera,model.global_position+Vector3.UP*1.45,Color("#ffe992"))
	polish.upgrade_burst(model.global_position)
	sounds.play_event("upgrade")
	pongo_cameo(slot)
	if not hud.prefs.reduced:
		var puff := CONSTRUCTION_PUFF.instantiate() as CPUParticles3D
		puff.amount = [5,8,12][hud.prefs.quality]
		add_child(puff)
		puff.position = model.position + Vector3.UP * 0.67
		puff.finished.connect(puff.queue_free)
		puff.emitting = true
	var building: String = game.cfg.buildings.positions[slot].id
	# Preview the transition just purchased; the panel already shows the next one.
	message.text = game.ECONOMY.preview(building, level)


func _select_at(screen_point: Vector2) -> void:
	if raid_active():
		_raid_tap(screen_point)
		return
	if event_screen.is_open() or _screens_open():
		return
	if not game.busy and not wheel_open() and _crystal_hit(screen_point):
		open_crystal()
		return
	super(screen_point)
	if selected_plot >= 0 and game.error.is_empty():
		var indices := PackedStringArray()
		for tile in path.selected_tiles:
			indices.append(str(tile))
		var place: Dictionary = game.cfg.buildings.positions[selected_plot]
		if not indices.is_empty():
			message.text = "Bonus global · căsuțele %s" % ", ".join(indices)
		else:
			message.text = {"right_top":"Moara Trăsnită · mai multă energie din premii",
				"left_top":"Mina de Cristale · cristale rare la fiecare 24 de ore",
				"right_bottom":"Hanul Aventurierilor · bonus pentru atac și jaf"}.get(place.id,str(place.building))


## Landing and joy are played by the animator; the kind depends on the confirmed receipt only.
func _celebrate() -> void:
	var landing: Dictionary = game.state.last_roll.get("landing",{})
	animator.land("big" if rare_joy else ("empty" if landing.is_empty() else "normal"),roll_total)


func _camera_lift(height: float) -> void:
	if hud.prefs.reduced:
		return
	if camera_tween:
		camera_tween.kill()
	camera_tween = create_tween()
	camera_tween.tween_property(camera,"v_offset",height,0.13).set_trans(Tween.TRANS_SINE)
	camera_tween.tween_property(camera,"v_offset",0.0,0.24).set_trans(Tween.TRANS_SINE)

func _process(delta: float) -> void:
	super(delta)
	event_clock += delta
	if event_clock >= 1.0:
		event_clock = 0.0
		_tick_events()

func apply_preferences() -> void:
	var tier: int = hud.prefs.quality
	var viewport := get_viewport()
	Engine.max_fps = 30 if tier == 0 else 60
	viewport.scaling_3d_scale = [0.70,0.86,1.0][tier]
	viewport.msaa_3d = Viewport.MSAA_2X if tier == 2 else Viewport.MSAA_DISABLED
	var sun: DirectionalLight3D = $Soare
	sun.shadow_enabled = tier > 0
	sun.directional_shadow_max_distance = 44.0 if tier == 2 else 31.0
	$Ambient.configure(tier,hud.prefs.reduced)
	sounds.configure(hud.prefs.music,hud.prefs.sfx)
	camera.reduced = hud.prefs.reduced
	camera.motion = hud.prefs.camera_motion
	if animator:
		animator.reduced = hud.prefs.reduced
	if crystal_glow:
		crystal_glow.configure(tier,hud.prefs.reduced)
	if polish:
		polish.configure(tier,hud.prefs.reduced)
	if life:
		life.configure(tier,hud.prefs.reduced or not polish.ambient_on)
	if wheel:
		wheel.reduced = hud.prefs.reduced
		# The 3D chest views follow the quality tier: no MSAA on Low.
		wheel.result_stage.viewport.msaa_3d = Viewport.MSAA_2X if tier > 0 else Viewport.MSAA_DISABLED
	if chest_screen:
		chest_screen.chest.viewport.msaa_3d = Viewport.MSAA_2X if tier > 0 else Viewport.MSAA_DISABLED
	if chest_screen:
		chest_screen.reduced = hud.prefs.reduced
	dice.reduced = hud.prefs.reduced
	dice.impacts.multimesh.visible_instance_count = 8 if tier == 0 else 16
	if camera.reduced and camera.shot != camera.Shot.OVERVIEW:
		camera.return_home()


# Super Crystal and Magic Wheel. The save owns every decision; the wheel only presents receipts.

func wheel_open() -> bool:
	return wheel != null and wheel.is_open()


func _sync_crystal() -> void:
	if crystal_glow == null or game.state.is_empty():
		return
	var s: Dictionary = game.state
	# Etapa 4.6: MAGIC points (0..200) charge the crystal; its colour follows the tier.
	var charge := Crystal.magic(s)
	var ready := Crystal.is_ready(s)
	crystal_glow.set_tier(Color(Crystal.tier(s).color))
	crystal_glow.set_progress(float(charge)/Crystal.magic_cap(),ready)
	# Visual beats only: a pulse for every point of charge, a burst when the crystal becomes ready.
	if last_charge >= 0 and polish:
		if ready and not last_ready:
			# The roll that fills the crystal is still on screen: wake the kingdom after landing.
			if game.busy:
				awaken_pending = true
			else:
				awaken()
		elif charge > last_charge:
			crystal_glow.pulse_now(0.7)
			sounds.play_event("crystal_pulse")
	last_charge = charge
	last_ready = ready


func _crystal_hit(screen_point: Vector2) -> bool:
	if crystal_glow == null or camera.is_position_behind(crystal_glow.crystal_center()):
		return false
	var point := crystal_glow.crystal_center()
	var middle := camera.unproject_position(point)
	var reach := middle.distance_to(camera.unproject_position(point + camera.global_basis.x*1.15))
	# The fountain basin below the gem counts too, with a finger-sized minimum.
	var base := camera.unproject_position(point - Vector3.UP*1.0)
	return screen_point.distance_to(middle) <= maxf(reach,46.0) or screen_point.distance_to(base) <= maxf(reach,46.0)


func open_crystal() -> void:
	if game.busy or wheel_open() or _screens_open() or hud.overlay.visible or game.state.is_empty():
		return
	if selected_plot >= 0:
		_deselect()
	var s: Dictionary = game.state
	wheel.set_state(Crystal.magic(s),int(s.get("shields",0)) >= game.ECONOMY.shield_capacity)
	if not Crystal.is_ready(s):
		# Below 50 MAGIC the screen still opens: progress, wheels and odds, nothing to spin yet.
		message.text = "Super Cristal · %d/%d MAGIE" % [Crystal.magic(s),Crystal.magic_cap()]
		crystal_glow.burst()
		wheel.open(0.0)
		return
	camera.manual_override = false
	camera.frame_crystal(crystal_glow.crystal_center())
	message.text = "Ruleta Magică"
	if hud.prefs.reduced or not polish.special_active():
		crystal_glow.burst()
		polish.crystal_burst()
		sounds.magic()
		wheel.open()
		return
	# Crystal dive: energy is drawn in, a wave leaves the fountain, and crystal facets open onto
	# the wheel. The wheel screen is already open (transparent) so input and state stay consistent.
	polish.crystal_gather()
	crystal_glow.pulse_now(1.0)
	sounds.play_event("crystal_activate")
	wheel.open(1.0)
	var beat := create_tween()
	beat.tween_interval(0.5)
	beat.tween_callback(func() -> void:
		crystal_glow.pulse_now(2.0)
		crystal_glow.burst()
		polish.crystal_wave()
		sounds.magic())
	beat.tween_interval(0.08)
	beat.tween_callback(func() -> void:
		var point := crystal_glow.crystal_center()
		var origin := camera.unproject_position(point) if not camera.is_position_behind(point) else get_viewport().get_visible_rect().size*0.5
		facets.play(origin))


func _spin_wheel(wheel_id: String) -> void:
	var receipt: Dictionary = game.spin_wheel(-1,wheel_id)
	if receipt.is_empty():
		wheel.refuse(game.error if not game.error.is_empty() else (game.last_refusal if not game.last_refusal.is_empty() else "Roata nu poate fi deschisă."))
		return
	_sync_crystal()
	_refresh()
	wheel.play(receipt)


func _wheel_later() -> void:
	camera.return_home()
	message.text = "Super Cristal · %d/%d MAGIE" % [Crystal.magic(game.state),Crystal.magic_cap()]
	_refresh()


func _wheel_closed(receipt: Dictionary) -> void:
	var open_now: bool = wheel.open_now
	camera.return_home()
	if not game.acknowledge_spin(int(receipt.get("id",0))) and not game.pending_spin().is_empty():
		message.text = game.error
	else:
		message.text = "Ruleta Magică · " + Crystal.describe(receipt)
	_refresh()
	match str(receipt.get("kind","")):
		"energy":
			hud.fly_prize("energy",crystal_glow.crystal_center(),camera,int(game.state.energy),true,int(receipt.get("credited",receipt.amount)))
		"build_points":
			hud.fly_prize("build_points",crystal_glow.crystal_center(),camera,int(game.state.wallet.build_points),true,int(receipt.amount))
		"shields":
			hud.fly_prize("shields",crystal_glow.crystal_center(),camera,int(game.state.shields),true,maxi(1,int(receipt.amount)))
		_:
			hud.spark_at(camera,crystal_glow.crystal_center(),Color("#ffd04a"),"",true)
	crystal_glow.burst()
	if open_now and str(receipt.get("kind","")) in ["chest","money_chest"]:
		_open_when_wheel_gone(str(receipt.chest))
	elif not game.pending_open().is_empty():
		_open_when_wheel_gone("")


func _recover_spin() -> void:
	var receipt: Dictionary = game.pending_spin()
	if receipt.is_empty() or wheel_open():
		return
	message.text = "Premiu confirmat · " + Crystal.describe(receipt)
	wheel.show_recovered(receipt)


# Events. The screen shows the saved state; claims go through the save transaction.

func open_event() -> void:
	if game.busy or wheel_open() or _screens_open() or hud.overlay.visible or game.state.event.is_empty():
		return
	if selected_plot >= 0:
		_deselect()
	event_screen.open(game)


func _claim_event(milestone_id: String) -> void:
	var receipt: Dictionary = game.claim_event_reward(milestone_id)
	if receipt.is_empty():
		event_screen.refresh()
		return
	sounds.reward("energy" if receipt.kind == "energy" else "coins")
	message.text = "Eveniment · " + Events.describe(receipt)
	_refresh()
	event_screen.refresh()
	hud.spark_at(camera,pawn.global_position + Vector3.UP*1.2,Color("#9ef0e1"),"",true)


func _tick_events() -> void:
	if game.state.is_empty() or game.busy:
		return
	var before: String = Events.status(game.state.event,game.clock())
	if before == "closed":
		game.close_expired_events()
		event_screen.refresh()
	hud.refresh_event(game,game.state)


# Chests and cards. The screens show saved receipts; opening goes through the save transaction.

func _screens_open() -> bool:
	if raid_active():
		return true
	return chest_screen != null and (chest_screen.is_open() or cards_screen.is_open() or (build_screen != null and build_screen.is_open()) or (mine_screen != null and mine_screen.is_open()))


# ---- Etapa 4.5: repairs and the Crystal Mine. Each effect plays after the save confirmed it. ----

func open_mine() -> void:
	if game.state.is_empty() or game.busy or wheel_open() or event_screen.is_open() or (mine_screen.is_open()):
		return
	_deselect()
	mine_screen.open(game)


func _repair(slot: int, full: bool) -> void:
	var receipt: Dictionary = game.repair(slot,full)
	if receipt.is_empty():
		message.text = game.last_refusal if not game.last_refusal.is_empty() else "Reparația nu a putut fi salvată."
		_refresh()
		return
	sounds.upgrade()
	var model: Node3D = village.models[slot]
	hud.spark_at(camera,model.global_position + Vector3.UP*1.3,Color("#9be8a8"))
	polish.ring_burst(model.global_position,Color("#9be8a8"),1.6,0.5)
	message.text = "%s reparată · −%d monede · nivel funcțional %d" % [game.cfg.buildings.positions[slot].building,int(receipt.coins),int(receipt.functional)]
	_refresh()


func _start_mine() -> void:
	var receipt: Dictionary = game.start_mine()
	if receipt.is_empty():
		message.text = game.last_refusal
		_refresh()
		return
	sounds.play_event("crystal_pulse")
	var model: Node3D = village.models[game.building_slot("left_top")]
	polish.ring_burst(model.global_position,Color("#7fe0ff"),1.4,0.6)
	message.text = "Mina a pornit · ciclul #%d · 24 de ore" % int(receipt.cycle_id)
	_refresh()


func _collect_mine() -> void:
	var receipt: Dictionary = game.collect_mine()
	if receipt.is_empty():
		message.text = game.last_refusal
		_refresh()
		return
	sounds.play_event("win_chest_gold")
	var model: Node3D = village.models[game.building_slot("left_top")]
	hud.fly_prize("fragments",model.global_position + Vector3.UP*1.0,camera,int(game.state.wallet.fragments),true,int(receipt.crystals))
	polish.ring_burst(model.global_position,Color("#7fe0ff"),2.0,0.7)
	mine_screen.celebrate(int(receipt.crystals))
	message.text = "Mina · ciclul #%d colectat · +%d cristale" % [int(receipt.cycle_id),int(receipt.crystals)]
	_refresh()


## Build-points window, opened from the hammer counter. Read-only: it shows the saved balance.
func open_build_points() -> void:
	if game.state.is_empty() or wheel_open() or event_screen.is_open() or _screens_open() or hud.overlay.visible:
		return
	build_screen.open(game)


func open_chest(kind: String) -> void:
	if game.busy or wheel_open() or event_screen.is_open() or _screens_open() or hud.overlay.visible or game.state.is_empty():
		return
	if selected_plot >= 0:
		_deselect()
	if not game.pending_open().is_empty():
		_recover_open()
		return
	var count: int = game.money_chest_count() if kind == "money" else int(game.state.chests.get(kind,0))
	if count < 1:
		message.text = "Nu ai cufere de acest tip"
		return
	chest_screen.next_money_coins = int(game.state.money_chests[0].coins) if kind == "money" else 0
	chest_screen.open(kind,count)


func _open_chest_request(kind: String) -> void:
	var receipt: Dictionary = game.open_chest(kind)
	if receipt.is_empty():
		chest_screen.refuse(game.error if not game.error.is_empty() else "Cufărul nu a putut fi deschis.")
		return
	_refresh()
	chest_screen.play(receipt)


func _chest_closed(receipt: Dictionary) -> void:
	game.acknowledge_open(int(receipt.get("id",0)))
	if str(receipt.get("chest","")) == "money":
		message.text = "Cufăr de bani · +%d monede" % int(receipt.get("coins",0))
	else:
		message.text = "Cufăr deschis · " + CardService.describe(receipt)
	_refresh()


## The wheel fades out for a moment after it is closed; the chest screen opens right after.
func _open_when_wheel_gone(kind: String) -> void:
	while wheel_open():
		await get_tree().process_frame
	if kind.is_empty():
		_recover_open()
	else:
		open_chest(kind)


func _recover_open() -> void:
	var receipt: Dictionary = game.pending_open()
	if receipt.is_empty() or _screens_open() or wheel_open():
		return
	message.text = "Cărți confirmate · " + CardService.describe(receipt)
	chest_screen.show_recovered(receipt)


func open_cards() -> void:
	if game.busy or wheel_open() or _screens_open() or hud.overlay.visible:
		return
	cards_screen.open(game.state)


# Soft golden ground spot that follows Lerik while he walks, so the eye keeps him in view.

func _make_aura() -> void:
	aura_material = polish.glow_material(Polish.soft_texture,false)
	aura_material.albedo_color = Color(1.0,0.86,0.45,0.0)
	var disc := QuadMesh.new()
	disc.size = Vector2(2.3,2.3)
	disc.orientation = PlaneMesh.FACE_Y
	disc.material = aura_material
	aura = MeshInstance3D.new()
	aura.name = "Aura"
	aura.mesh = disc
	aura.position = Vector3(0,-0.17,0)
	aura.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	aura.visible = false
	pawn.add_child(aura)


func _show_aura(on: bool) -> void:
	if aura == null:
		return
	if aura_tween:
		aura_tween.kill()
	if not on or not polish.special_active():
		aura_tween = create_tween()
		aura_tween.tween_property(aura_material,"albedo_color:a",0.0,0.2)
		aura_tween.tween_callback(func() -> void: aura.visible = false)
		return
	aura.visible = true
	aura_tween = create_tween()
	aura_tween.tween_property(aura_material,"albedo_color:a",0.5,0.2)


# Visual-effect tests for the Developer Panel. They only play effects: no state is read for rewards
# and nothing is saved.

func debug_gain(key: String, amount: int) -> void:
	# No counter pop or "+X" badge here: those are reserved for confirmed balance changes.
	hud.fly_prize(key,pawn.global_position + Vector3.UP*0.8,camera,0,amount >= 100,amount)
	polish.emote(pawn.position + Vector3.UP*1.95,key)
	# Demonstration only: the label says so, and no counter shows a balance it does not have.
	hud.show_landing("+%d %s\nDemonstrație · soldul nu se schimbă" % [amount,game.ECONOMY.unit(key,amount)],camera,pawn.global_position + Vector3.UP*2.13,key)
	sounds.play_event("coin_gain" if key == "coins" else "hud_pop")


func debug_landing_effect(rare := false) -> void:
	var tile := visual_tile
	polish.landing(path.centers[tile],Color("#ffd866"),rare)
	path.flash(tile,Color("#fff0a4"))
	_celebrate()


func debug_start_effect() -> void:
	polish.start_burst(path.centers[0])
	hud.pop_stat("coins",0,1.3)


func debug_upgrade_effect(slot := 0) -> void:
	var model: Node3D = village.models[slot]
	polish.upgrade_burst(model.global_position)
	hud.spark_at(camera,model.global_position + Vector3.UP*1.45,Color("#ffe992"))


func debug_crystal_pulse(ready := false) -> void:
	crystal_glow.pulse_now(1.5 if ready else 0.8)
	if ready:
		polish.crystal_burst()


# Dice choreography: the physics look is scripted towards the confirmed faces; these are only effects.

func _dice_hit(strength: float) -> void:
	var points := []
	for die in dice.faces:
		points.append(die.global_position)
	polish.dice_impact(points,strength)
	camera.kick(strength)


func _dice_settled() -> void:
	var points := []
	for die in dice.faces:
		points.append(die.global_position)
	polish.dice_settle(points)
	sounds.play_event("dice_settle")


## World boxes of the castle and the built houses, for the camera's line-of-sight check.
func _building_bounds() -> Array[AABB]:
	var boxes: Array[AABB] = []
	for node: Node3D in village.models + [$Castel]:
		if not node.visible:
			continue
		var merged := AABB()
		var first := true
		for mesh: MeshInstance3D in node.find_children("*","MeshInstance3D",true,false):
			var box := mesh.global_transform*mesh.get_aabb()
			merged = box if first else merged.merge(box)
			first = false
		if not first:
			boxes.append(merged.grow(-0.15))
	return boxes


# Pongo and Pufi cameos and the kingdom awakening. Visual only, never blocking.

func _cameo_running(who: String) -> bool:
	for node in get_children():
		if node is Cameo and node.character == who:
			return true
	return false


func spawn_cameo(who: String, clip: String, at: Vector3, look: Vector3, size := 1.0) -> Node:
	if not polish.special_active() or _cameo_running(who):
		return null
	var cameo := Cameo.new()
	cameo.name = "Cameo_" + who
	add_child(cameo)
	cameo.start(who,clip,at,look,size)
	cameo.event.connect(_cameo_event)
	return cameo


## Pongo (Meshy) goes to the building he just upgraded, hammers beside it twice, overdoes the last
## blow and cheers (Etapa 4.7.4: the same Pongo that wanders through the village; nothing when he is busy).
func pongo_cameo(slot: int) -> Node:
	if patrol == null or patrol.is_suspended() or patrol.working or not polish.special_active():
		return null
	patrol.work_at(slot)
	return patrol.pongo if patrol.working else null


## Pufi flies in beside Lerik, sneezes magic bubbles; Lerik jumps back in surprise.
func pufi_cameo() -> Node:
	var right := pawn.global_basis.x
	return spawn_cameo("pufi","pufi_sneeze",pawn.global_position + right*0.95 + Vector3(0,0,0.2),pawn.global_position,0.95)


func _cameo_event(name: String, at: Vector3) -> void:
	match name:
		"hit":
			polish.sparkle_burst(at + Vector3(0.4,-0.4,0.2),Color("#ffc36b"),0.35)
			sounds.play_event("hammer")
		"big_hit":
			polish.sparkle_burst(at + Vector3(0.4,-0.3,0.2),Color("#fff0a8"),0.8)
			polish.ring_burst(Vector3(at.x,0.05,at.z),Color("#ffd27a"),1.6,0.4)
			polish.plank_jump(at + Vector3(0.5,0.1,0.1))
			camera.kick(0.6)
			sounds.play_event("hammer_big")
		"cheer":
			polish.emote(at + Vector3.UP*0.9,"build_points")
			sounds.play_event("cheer")
		"sneeze":
			polish.bubble_burst(at + Vector3(0,0.1,0.25))
			sounds.play_event("sneeze")
			if at.distance_to(pawn.global_position) < 3.0 and not game.busy:
				animator.play("surprise")


## WOW: the kingdom wakes up when the Super Crystal is full. A wave of light runs out from
## the fountain over every tile, each building hops as it reaches it, the flags catch a gust
## and Pufi circles the crystal once and sneezes magic into it.
func awaken() -> void:
	crystal_glow.pulse_now(1.6)
	sounds.play_event("crystal_ready")
	if not polish.special_active():
		polish.crystal_burst()
		return
	var center := crystal_glow.crystal_center()
	polish.crystal_wave()
	polish.tile_wave(path.centers,center)
	$Ambient.blow(1.0)
	for slot in range(village.models.size()):
		var model: Node3D = village.models[slot]
		if not model.visible or construction_tweens.has(slot):
			continue
		var delay := 0.15 + Vector2(model.global_position.x,model.global_position.z).length()*0.07
		var hop := model.create_tween()
		hop.tween_interval(delay)
		hop.tween_property(model,"scale",Vector3(1.05,0.86,1.05),0.1).set_trans(Tween.TRANS_SINE)
		hop.tween_property(model,"scale",Vector3(0.97,1.08,0.97),0.14).set_trans(Tween.TRANS_SINE)
		hop.tween_property(model,"scale",Vector3.ONE,0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		hop.tween_callback(func() -> void: polish.sparkle_burst(model.global_position + Vector3.UP*1.6,Color("#fff0b0"),0.4))
	var pufi := spawn_cameo("pufi","pufi_orbit",center + Vector3(0,-0.8,1.9),center,0.85)
	if pufi:
		pufi.circle(Vector3(center.x,center.y - 0.9,center.z))
	if not game.busy:
		animator.play("wow")


## Presentation switches used by the Developer Panel. Visual only; nothing is saved.
func set_presentation(key: String, on: bool) -> void:
	match key:
		"ambient", "special", "post":
			polish.set_toggle(key,on)
			if key == "ambient":
				life.configure(hud.prefs.quality,hud.prefs.reduced or not on)
				# Etapa 4.7.2: Pufi's ambient flight follows the ambient-animation switch.
				if pufi_flight:
					if on:
						pufi_flight.start()
					else:
						pufi_flight.stop()
		"camera":
			camera.motion = hud.prefs.camera_motion if on else 2
			if not on:
				camera.return_home()
		"sound":
			sounds.configure(hud.prefs.music,on)


## Dice tumble on their own (no roll, no transaction), with the full presentation.
func debug_dice() -> void:
	var pair := Vector2i(cameo_rng.randi_range(1,6),cameo_rng.randi_range(1,6))
	dice.play(pair,camera,hud.map_window())
	camera.frame_throw(dice.global_position)
	animator.watch_dice(dice.global_position)
	sounds.toss()
	get_tree().create_timer(dice.ROLL_TIME + 0.4).timeout.connect(func() -> void:
		animator.react_to_dice(pair.x + pair.y)
		animator.state = animator.State.IDLE
		camera.return_home())


# ---- Etapa 4.7: attacks (Pufi) and heists (Pongo) on fictional villages ---------------------------
# The save decides everything (resolve_action) before any effect; this side only presents the receipt.

func raid_active() -> bool:
	return (raid_stage != null and raid_stage.active) or (heist != null and heist.active()) or (attack_flow != null and attack_flow.active())


func _raid_hud(on: bool) -> void:
	hud.dock.visible = not on
	for chip: Control in [hud.crystal_chip,hud.event_chip]:
		if chip:
			chip.visible = not on
	($Interfata/Bara as Control).visible = not on


## Opens the opposing village for the saved pending action (selection phase).
func open_raid() -> void:
	if game.state.is_empty() or game.busy or raid_active() or game.pending_action().is_empty():
		return
	if wheel_open() or event_screen.is_open() or (chest_screen != null and (chest_screen.is_open() or cards_screen.is_open())):
		return
	# Etapa 4.7.3: the heist is Pufi's (choose a village, the castle, the slot); the attack is unchanged.
	if str(game.pending_action().kind) == "heist":
		_deselect()
		heist.begin()
		return
	_deselect()
	# Etapa 4.7.4: the attack first offers three villages; the village opens once one is chosen.
	if not game.action_chosen():
		_raid_hud(true)
		attack_flow.speed = 1.6 if hud.prefs.reduced else 1.0
		attack_flow.begin()
		return
	_open_attack_village()


## The chosen village opens (selection of a building: the buildings that can be hit glow).
func _open_attack_village() -> void:
	var target: Dictionary = game.action_village()
	if target.is_empty() or game.pending_action().is_empty():
		_raid_hud(false)
		return
	_raid_hud(true)
	raid_stage.enter(target,str(game.pending_action().kind))
	raid_screen.open(game)
	sounds.play_event("crystal_pulse")
	message.text = str(target.name)


func _attack_later() -> void:
	_raid_hud(false)
	message.text = "Pongo așteaptă: apasă ATACĂ"
	_refresh()


func _raid_tap(screen_point: Vector2) -> void:
	if raid_screen.phase != "select":
		return
	var slot: int = village.pick(camera,screen_point)
	if slot >= 0:
		sounds.click()
		raid_screen.choose(slot)


## One confirmed choice = one transaction. A refusal (not eligible, save error) changes nothing.
func _raid_confirm(slot: int) -> void:
	var receipt: Dictionary = game.resolve_action(slot)
	if receipt.is_empty():
		raid_screen.refused(game.last_refusal)
		return
	# The coins are saved; the top bar reveals them when the result is shown.
	hud.pending_coins = int(receipt.total)
	raid_screen.playing(receipt)
	raid_stage.play(receipt,hud.prefs.reduced)
	_refresh()


func _raid_finished(receipt: Dictionary) -> void:
	raid_screen.show_result(receipt)
	sounds.reward("coins")
	if str(receipt.result) == "jackpot":
		sounds.play_event("cheer")


func _raid_done(id: int) -> void:
	var receipt: Dictionary = game.unpresented_action()
	if not receipt.is_empty() and int(receipt.id) == id:
		game.acknowledge_action(id)
	var point: Vector3 = village.models[int(receipt.get("slot",0))].global_position + Vector3.UP*1.2
	_leave_raid()
	if not receipt.is_empty():
		hud.fly_prize("coins",point,camera,int(game.state.wallet.coins),str(receipt.result) == "jackpot",maxi(1,int(receipt.total)))
		message.text = "+%d monede · %s" % [int(receipt.total),str(receipt.village_name)]
	# A new action saved meanwhile (DEBUG) opens next.
	if not game.pending_action().is_empty():
		open_raid.call_deferred()


func _raid_later() -> void:
	var attack: bool = str(game.pending_action().get("kind","attack")) == "attack"
	_leave_raid()
	message.text = "Pongo așteaptă: apasă ATACĂ" if attack else "Pufi așteaptă: apasă JEFUIEȘTE"


func _leave_raid() -> void:
	attack_flow.close()
	raid_stage.exit(game.state)
	raid_screen.close()
	_raid_hud(false)
	hud.pending_coins = 0
	marked_damage = []
	camera.occluders = _building_bounds()
	_refresh()


## Restart: a confirmed but unpresented action shows its result from the receipt (no new draw);
## otherwise the pending action reopens on its saved village with its saved multiplier.
func _recover_raid() -> void:
	if game.busy or raid_active():
		return
	var done: Dictionary = game.unpresented_action()
	if not done.is_empty() and str(done.kind) == "heist" and done.has("reels"):
		heist.resume_paid(done)
		return
	if not done.is_empty():
		var target: Dictionary = Raids.find_village(game.state,str(done.village_id))
		_raid_hud(true)
		if not target.is_empty():
			raid_stage.enter(target,str(done.kind))
			raid_stage.glow.hide_marks()
		raid_screen.show_result(done)
		message.text = "Rezultat recuperat · %s" % str(done.village_name)
		return
	open_raid()


## Switches the Lerik model on the board ("meshy" or "procedural"); presentation only (Developer Panel).
func use_lerik(kind: String) -> void:
	animator.settle()
	body = LerikModel.install(pawn,body,kind)
	animator.rig = body
	animator.has_history = false
	animator.settle()



## Etapa 4.7.2: Pufi (Meshy model) flies round the castle on his own, whatever the game is doing.
## The loop is computed from the castle's real bounds. No collision, no input, nothing saved.
func _add_ambient_pufi() -> void:
	var castle := AABB()
	var first := true
	for mesh: MeshInstance3D in $Castel.find_children("*","MeshInstance3D",true,false):
		var box := mesh.global_transform*mesh.get_aabb()
		castle = box if first else castle.merge(box)
		first = false
	var route := Path3D.new()
	route.name = "PufiFlightPath"
	route.curve = PufiFlight.path_around(castle)
	add_child(route)
	var pufi := PufiScene.instantiate()
	pufi.name = "PufiAmbient"
	pufi.scale = Vector3.ONE*PUFI_SCALE
	add_child(pufi)
	pufi_flight = PufiFlight.new()
	pufi_flight.name = "ZborPufi"
	add_child(pufi_flight)
	pufi_flight.setup(pufi,route)
	pufi_flight.start()
