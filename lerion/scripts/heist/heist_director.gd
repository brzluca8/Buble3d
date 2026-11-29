extends Node
## Etapa 4.7.3 · Pufi's heist, from the JAF tile to the return home. The save decides everything
## (board_save: choose_heist_village, spin_heist, resolve_heist, acknowledge_action); this director
## only stages it and never pays, never draws. One action at a time; the board is blocked while it
## runs (board_game.raid_active()); every phase can be resumed after a restart from what was saved.
##   IDLE → TARGET_SELECTION → PLAYER_VILLAGE_DEPARTURE → OPPONENT_VILLAGE_APPROACH → CASTLE_ENTRY →
##   SLOT_READY → SLOT_SPINNING → SLOT_RESULT → CASTLE_EXIT → RETURN_FLIGHT → COMPLETE → IDLE
## Pufi is always the same instance (the ambient one): taken from its flight, flown by this director,
## lent to the slot room, flown back and handed back to its flight round our castle.
signal phase_changed(phase: int)
signal finished

enum Phase { IDLE, TARGET_SELECTION, PLAYER_VILLAGE_DEPARTURE, OPPONENT_VILLAGE_APPROACH, CASTLE_ENTRY,
	SLOT_READY, SLOT_SPINNING, SLOT_RESULT, CASTLE_EXIT, RETURN_FLIGHT, COMPLETE }
const PHASE_NAMES := ["IDLE", "TARGET_SELECTION", "PLAYER_VILLAGE_DEPARTURE", "OPPONENT_VILLAGE_APPROACH", "CASTLE_ENTRY",
	"SLOT_READY", "SLOT_SPINNING", "SLOT_RESULT", "CASTLE_EXIT", "RETURN_FLIGHT", "COMPLETE"]
const Picker := preload("res://scripts/heist/heist_target_picker.gd")
const SLOT := preload("res://scenes/minigames/pufi_heist_slot.tscn")
const OpponentVillage := preload("res://scripts/heist/opponent_village.gd")
const Character := preload("res://scripts/characters/pufi_character.gd")
const SACK := preload("res://assets/heist/symbol_sack.png")
const Raids := preload("res://scripts/economy/raid_service.gd")

var map: Node
var game: RefCounted
var flight: Node
var pufi: Node3D
var phase := Phase.IDLE
var picker: Picker
var slot: CanvasLayer
var village_scene: Node3D
var fade_layer := CanvasLayer.new()
var fade := ColorRect.new()
var speed := 1.0
var receipt := {}
var target := {}
# Pufi's flight while the director flies him: cubic Bézier, duration, easing (power > 1 accelerates).
var route: Array = []
var route_time := 0.0
var route_length := 1.0
var route_ease := 1.0
var route_done := Callable()
var route_posture := 1.0
var heading := 0.0
var bank := 0.0
var flying := false
var camera_from := Transform3D()
var camera_to := Transform3D()
var camera_time := -1.0
var camera_length := 1.0
var sack: Sprite3D
var board_scale := Vector3.ONE


func setup(board: Node) -> void:
	map = board
	game = board.game
	flight = board.pufi_flight
	picker = Picker.new()
	picker.name = "AlegeSatul"
	add_child(picker)
	picker.chosen.connect(_on_chosen)
	picker.later.connect(_on_later)
	slot = SLOT.instantiate()
	slot.name = "SlotJaf"
	add_child(slot)
	slot.pull_requested.connect(_on_pull)
	slot.reels_stopped.connect(_on_reels_stopped)
	slot.leave_requested.connect(_exit_castle)
	fade_layer.layer = 60
	add_child(fade_layer)
	fade.color = Color("#1b0f2e")
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade.modulate.a = 0.0
	fade.visible = false
	fade_layer.add_child(fade)


func active() -> bool:
	return phase != Phase.IDLE


func phase_name() -> String:
	return PHASE_NAMES[phase]


func _set_phase(next: Phase) -> void:
	phase = next
	phase_changed.emit(next)


func _sound(event: String) -> void:
	if map and map.sounds:
		map.sounds.play_event(event)


# ---- Entry points (board_game) -------------------------------------------------------------------

## Starts (or resumes) the heist saved in the pending action.
func begin() -> void:
	if active() or game.state.is_empty():
		return
	var pending: Dictionary = game.pending_action()
	if pending.is_empty() or str(pending.kind) != "heist":
		return
	speed = 1.6 if map.hud.prefs.reduced else 1.0
	slot.speed = speed
	slot.sounds = map.sounds
	board_scale = flight.pufi.scale
	map._raid_hud(true)
	if game.heist_chosen():
		# Restart (or DEBUG): the village was already chosen; go straight into its castle.
		target = game.action_village()
		_fade_then(_inside)
		return
	_set_phase(Phase.TARGET_SELECTION)
	picker.open(game.heist_candidates(),int(pending.multiplier))


## Restart after the payment but before the end of the presentation: the room shows the saved
## result (no new spin, no new payment), then Pufi flies home.
func resume_paid(done: Dictionary) -> void:
	if active():
		return
	speed = 1.6 if map.hud.prefs.reduced else 1.0
	slot.speed = speed
	slot.sounds = map.sounds
	board_scale = flight.pufi.scale
	receipt = done
	target = Raids.find_village(game.state,str(done.village_id))
	if target.is_empty():
		target = {"id": str(done.village_id), "name": str(done.village_name), "levels": [1,1,1,1,1,1], "damage": [0,0,0,0,0,0]}
	map._raid_hud(true)
	_take_pufi()
	_set_phase(Phase.SLOT_RESULT)
	map.get_viewport().disable_3d = true
	slot.show_saved(target,int(done.multiplier),int(done.get("inn_percent",0)),pufi,done)


# ---- Phases -------------------------------------------------------------------------------------

func _on_chosen(id: String) -> void:
	if phase != Phase.TARGET_SELECTION:
		return
	if not game.choose_heist_village(id):
		map.message.text = game.last_refusal if not game.last_refusal.is_empty() else "Nu s-a putut salva alegerea."
		picker.open(game.heist_candidates(),int(game.pending_action().get("multiplier",1)))
		return
	target = game.action_village()
	picker.close()
	_depart()


func _on_later() -> void:
	picker.close()
	_set_phase(Phase.IDLE)
	map._raid_hud(false)
	map.message.text = "Pufi așteaptă: apasă JEFUIEȘTE"
	map._refresh()


func _take_pufi() -> void:
	flight.stop()
	pufi = flight.pufi
	if pufi.get_parent() != map:
		pufi.get_parent().remove_child(pufi)
		map.add_child(pufi)
	pufi.visible = true
	pufi.scale = board_scale
	heading = pufi.heading_pivot.global_rotation.y


## Pufi leaves our village: from where he flies, faster and faster, up and out of the frame.
func _depart() -> void:
	_set_phase(Phase.PLAYER_VILLAGE_DEPARTURE)
	_take_pufi()
	var cam: Camera3D = map.camera
	var start: Vector3 = pufi.bank_pivot.global_position
	var forward := Vector3(sin(heading),0.0,cos(heading))
	var screen: Vector2 = map.get_viewport().get_visible_rect().size
	var away: Vector3 = cam.project_position(Vector2(screen.x*0.75,-screen.y*0.45),60.0)
	_sound("wheel_spin")
	_fly([start, start + forward*5.0 + Vector3.UP*1.5, away + Vector3(0,-6,10), away],1.9,2.2,1.0,func() -> void:
		_fade_then(_approach))


## The enemy village appears; Pufi comes in fast from the side; the camera closes in on the castle.
func _approach() -> void:
	_set_phase(Phase.OPPONENT_VILLAGE_APPROACH)
	village_scene = OpponentVillage.new()
	map.add_child(village_scene)
	village_scene.build(target)
	village_scene.camera.global_transform = village_scene.frame_wide()
	village_scene.camera.make_current()
	_camera_move(village_scene.frame_wide(),village_scene.frame_gate(),3.2)
	# From above and behind the camera (out of the frame) down the middle of the picture towards the
	# castle: the portrait frame is narrow, so he comes in along the view, seen from behind.
	var gate: Vector3 = village_scene.gate()
	var eye: Vector3 = village_scene.frame_wide().origin
	var start := eye + Vector3(2.5,4.5,-1.0)
	var mid := gate + Vector3(0.6,2.4,5.5)
	_fly([start, start + Vector3(-1.5,-1.0,-8.0), gate + Vector3(2.0,3.5,9.0), mid],2.2,1.0,1.0,_castle_entry)


## Last stretch: faster, down to the gate, in through the door; the room opens.
func _castle_entry() -> void:
	_set_phase(Phase.CASTLE_ENTRY)
	var gate: Vector3 = village_scene.gate()
	var mid: Vector3 = pufi.bank_pivot.global_position
	_sound("crystal_pulse")
	_fly([mid, mid + Vector3(-0.3,-0.6,-1.6), gate + Vector3(0.1,0.3,1.6), village_scene.gate_inside()],0.85,2.0,1.0,func() -> void:
		_fade_then(_inside,Color("#3a2410")))


## Inside the castle: the slot room (2D) with Pufi lent to it. The 3D view is paused meanwhile.
func _inside() -> void:
	flying = false
	if pufi == null:
		_take_pufi()
	if village_scene:
		village_scene.visible = false
	map.get_viewport().disable_3d = true
	var pending: Dictionary = game.pending_action()
	if pending.is_empty():
		_abort("Jaful nu mai există.")
		return
	if target.is_empty():
		target = game.action_village()
	var spin: Dictionary = game.heist_spin()
	_set_phase(Phase.SLOT_SPINNING if not spin.is_empty() else Phase.SLOT_READY)
	var inn: int = map.game.ECONOMY.inn_percent(map.game._functional(game.state,map.game.building_slot("right_bottom")))
	slot.open(target,int(pending.multiplier),inn,pufi,spin)


func _on_pull() -> void:
	if phase != Phase.SLOT_READY:
		return
	# The result is decided and SAVED here, before the lever and the reels move.
	var spin: Dictionary = game.spin_heist()
	if spin.is_empty():
		map.message.text = game.last_refusal if not game.last_refusal.is_empty() else "Nu s-a putut salva tragerea. Încearcă din nou."
		slot.button.disabled = false
		return
	_set_phase(Phase.SLOT_SPINNING)
	slot.play_spin(spin)


## The reels show the saved result: now it is paid, once.
func _on_reels_stopped() -> void:
	var paid: Dictionary = game.resolve_heist()
	if paid.is_empty():
		# Save error: nothing is paid; the spin stays saved and the heist resumes later.
		map.message.text = "Nu s-a putut salva prada. Jaful se reia la următoarea deschidere."
		slot.show_result({"stolen":0,"total":0,"result":game.heist_spin().get("outcome","none")})
		receipt = {}
	else:
		receipt = paid
		map.hud.pending_coins = int(paid.total)
		slot.show_result(paid)
		map._refresh()
	_set_phase(Phase.SLOT_RESULT)


## Out of the castle with the loot: Pufi bursts out of the gate, takes to the air, leaves.
func _exit_castle() -> void:
	_fade_then(_exit_outside,Color("#3a2410"))


func _exit_outside() -> void:
	_set_phase(Phase.CASTLE_EXIT)
	pufi = slot.release_pufi()
	slot.close()
	map.get_viewport().disable_3d = false
	map.add_child(pufi)
	pufi.scale = board_scale
	if village_scene == null:
		village_scene = OpponentVillage.new()
		map.add_child(village_scene)
		village_scene.build(target)
	village_scene.visible = true
	village_scene.camera.global_transform = village_scene.frame_gate()
	village_scene.camera.make_current()
	_camera_move(village_scene.frame_gate(),village_scene.frame_wide(),2.4)
	_carry_sack(true)
	pufi.set_posture(0.4,0.0)
	var gate: Vector3 = village_scene.gate()
	var out := gate + Vector3(22.0,13.0,10.0)
	heading = 0.0
	_fly([village_scene.gate_inside(), gate + Vector3(0,0.6,2.6), gate + Vector3(5,4,5), out],2.3,1.8,1.0,_leave_enemy_village)


func _leave_enemy_village() -> void:
	_fade_then(_return_home)


## Home again: our village, Pufi flies in from the sky back onto his loop round our castle.
func _return_home() -> void:
	_set_phase(Phase.RETURN_FLIGHT)
	if village_scene:
		village_scene.queue_free()
		village_scene = null
	var cam: Camera3D = map.camera
	cam.make_current()
	cam.return_home()
	var screen: Vector2 = map.get_viewport().get_visible_rect().size
	var sky: Vector3 = cam.project_position(Vector2(-screen.x*0.3,-screen.y*0.3),60.0)
	var join_at: float = fposmod(flight.distance + 6.0,flight.curve.get_baked_length())
	var join: Vector3 = flight._point(join_at)
	var tangent: Vector3 = (flight._point(join_at + 1.0) - join).normalized()
	_fly([sky, sky + Vector3(6,-6,6), join - tangent*5.0 + Vector3.UP*1.5, join],2.4,0.6,1.0,func() -> void:
		_carry_sack(false)
		flight.distance = join_at
		flight.heading = heading
		flight.enter_flight_mode(true)
		flight.start()
		flying = false
		_complete())


func _complete() -> void:
	_set_phase(Phase.COMPLETE)
	var done: Dictionary = game.unpresented_action()
	if not done.is_empty() and str(done.kind) == "heist":
		game.acknowledge_action(int(done.id))
	map._raid_hud(false)
	map.hud.pending_coins = 0
	if not receipt.is_empty():
		map.hud.fly_prize("coins",map.pawn.global_position + Vector3.UP*1.2,map.camera,int(game.state.wallet.coins),str(receipt.result) == "jackpot",maxi(1,int(receipt.total)))
		map.message.text = "+%d monede · jaf la %s" % [int(receipt.total),str(receipt.village_name)]
		map.sounds.reward("coins")
	map._refresh()
	receipt = {}
	target = {}
	_set_phase(Phase.IDLE)
	finished.emit()
	if not game.pending_action().is_empty():
		map.open_raid.call_deferred()


## Something could not be staged (missing data, a scene that did not load): back to the board, the
## saved action stays as it is (spin and payment included) and resumes at the next opening.
func _abort(reason: String) -> void:
	flying = false
	if slot.visible:
		var p: Node3D = slot.release_pufi()
		if p:
			map.add_child(p)
			p.scale = board_scale
		slot.close()
	map.get_viewport().disable_3d = false
	if village_scene:
		village_scene.queue_free()
		village_scene = null
	map.camera.make_current()
	_carry_sack(false)
	flight.enter_flight_mode(true)
	flight.start()
	map._raid_hud(false)
	map.message.text = reason
	_set_phase(Phase.IDLE)
	finished.emit()


## Developer Panel (DEBUG): starts the heist saved in the pending action directly at `step`
## ("selection", "departure", "approach", "slot", "exit"). The save decides everything as usual.
func debug_start(step: String) -> bool:
	if active() or game.pending_action().is_empty() or str(game.pending_action().kind) != "heist":
		return false
	speed = 1.6 if map.hud.prefs.reduced else 1.0
	slot.speed = speed
	slot.sounds = map.sounds
	board_scale = flight.pufi.scale
	if step == "selection":
		begin()
		return true
	if not game.heist_chosen() and not game.choose_heist_village(str(game.heist_candidates()[0].id)):
		return false
	target = game.action_village()
	map._raid_hud(true)
	match step:
		"departure":
			_depart()
		"approach":
			_take_pufi()
			_set_phase(Phase.OPPONENT_VILLAGE_APPROACH)
			_fade_then(_approach)
		"slot":
			_take_pufi()
			_set_phase(Phase.SLOT_READY)
			_fade_then(_inside)
		"exit":
			# Pays the heist now (real transaction), then plays the way out and home.
			if game.spin_heist().is_empty():
				return false
			var paid: Dictionary = game.resolve_heist()
			if paid.is_empty():
				return false
			receipt = paid
			_take_pufi()
			slot.show_saved(target,int(paid.multiplier),int(paid.get("inn_percent",0)),pufi,paid)
			_set_phase(Phase.SLOT_RESULT)
			_exit_castle()
		_:
			return false
	return true


# ---- Helpers ------------------------------------------------------------------------------------

## Fade to `tint`, run `middle` while covered, fade back.
func _fade_then(middle: Callable, tint := Color("#1b0f2e")) -> void:
	fade.color = tint
	fade.visible = true
	var t := create_tween()
	t.tween_property(fade,"modulate:a",1.0,0.3/speed)
	t.tween_callback(middle)
	t.tween_property(fade,"modulate:a",0.0,0.35/speed)
	t.tween_callback(func() -> void: fade.visible = false)


func _fly(points: Array, duration: float, ease_power: float, posture: float, done: Callable) -> void:
	route = points
	route_time = 0.0
	route_length = duration/speed
	route_ease = ease_power
	route_posture = posture
	route_done = done
	flying = true
	pufi.set_posture(posture,0.6/speed)
	pufi.set_wings(Character.Wings.FLAP)


static func bezier(p: Array, u: float) -> Vector3:
	var a: Vector3 = (p[0] as Vector3).lerp(p[1],u)
	var b: Vector3 = (p[1] as Vector3).lerp(p[2],u)
	var c: Vector3 = (p[2] as Vector3).lerp(p[3],u)
	return a.lerp(b,u).lerp(b.lerp(c,u),u)


func _camera_move(from: Transform3D, to: Transform3D, seconds: float) -> void:
	camera_from = from
	camera_to = to
	camera_time = 0.0
	camera_length = seconds/speed


func _carry_sack(on: bool) -> void:
	if on and sack == null:
		sack = Sprite3D.new()
		sack.texture = SACK
		sack.pixel_size = 0.0055
		sack.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		map.add_child(sack)
	elif not on and sack:
		sack.queue_free()
		sack = null


func _process(delta: float) -> void:
	if camera_time >= 0.0 and village_scene and village_scene.camera.current:
		camera_time += delta
		var u := smoothstep(0.0,1.0,minf(1.0,camera_time/maxf(0.01,camera_length)))
		village_scene.camera.global_transform = camera_from.interpolate_with(camera_to,u)
		if camera_time >= camera_length:
			camera_time = -1.0
	if not flying or pufi == null or not pufi.is_inside_tree():
		return
	route_time += delta
	var linear := minf(1.0,route_time/maxf(0.01,route_length))
	var u := pow(linear,route_ease) if route_ease >= 1.0 else 1.0 - pow(1.0 - linear,1.0/maxf(0.05,route_ease))
	var here := bezier(route,u)
	var ahead := bezier(route,minf(1.0,u + 0.02)) - here
	if ahead.length() < 1e-4:
		ahead = here - bezier(route,maxf(0.0,u - 0.02))
	var turn := 0.0
	if Vector2(ahead.x,ahead.z).length() > 1e-4:
		var want := atan2(ahead.x,ahead.z)
		var step := clampf(angle_difference(heading,want),-5.0*delta,5.0*delta)
		heading = wrapf(heading + step,-PI,PI)
		turn = step/maxf(delta,1e-4)
	bank = lerpf(bank,clampf(turn*0.25,-0.55,0.55),1.0 - exp(-delta*4.0))
	var climb := clampf(ahead.normalized().y*1.5,-1.0,1.0)
	pufi.heading_pivot.rotation.y = heading - pufi.global_rotation.y
	pufi.global_position = here - pufi.heading_pivot.global_basis*Character.CENTRE
	pufi.set_flight(1.5,bank,turn,climb)
	pufi.advance(delta)
	if sack:
		sack.global_position = pufi.hand_position(-1) + Vector3(0,-0.25,0)
	if linear >= 1.0:
		flying = false
		var done := route_done
		route_done = Callable()
		if done.is_valid():
			done.call()
