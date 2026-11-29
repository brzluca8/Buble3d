extends CanvasLayer
## Etapa 4.7.3 · Pufi's heist minigame: the treasure room of the enemy castle (the approved interior
## render, assets/heist/castle_interior.png, with the painted Pufi and lever removed by
## tools/heist_art/rebuild_interior.py), a magic treasure machine with three reels (MONEDĂ, SAC,
## LINGOU) and one payline, and Pufi himself: the SAME 3D instance that flies round our castle, lent
## to this screen inside a transparent SubViewport (no second Pufi, no 2D redraw of him).
## This screen only PRESENTS: the spin it shows is decided and saved by the save before it starts
## (board_save.spin_heist), and the coins come from the receipt (resolve_heist). Signals tell the
## heist director when the player pulls, when the reels have stopped and when Pufi leaves.
signal pull_requested
signal reels_stopped
signal leave_requested

const BACKGROUND := preload("res://assets/heist/castle_interior.png")
const KNOB := preload("res://assets/heist/lever_knob.png")
const STICK := preload("res://assets/heist/lever_stick.png")
const SYMBOLS := {"coin": preload("res://assets/heist/symbol_coin.png"), "sack": preload("res://assets/heist/symbol_sack.png"),
	"bar": preload("res://assets/heist/symbol_bar.png")}
const Raids := preload("res://scripts/economy/raid_service.gd")
const Character := preload("res://scripts/characters/pufi_character.gd")
## The render's size and the places of its machine (image pixels).
const STAGE := Vector2(941, 1672)
const REELS := [Rect2(424, 718, 108, 208), Rect2(538, 718, 110, 208), Rect2(654, 718, 110, 208)]
const PAYLINE_Y := 822.0
const LEVER_PIVOT := Vector2(858, 885)
const KNOB_REST := Vector2(874, 718)
## Pufi in the room: feet on the floor where the painted Pufi stood; size of the painted one.
const PUFI_SPOT := Vector2(200, 1118)
const PUFI_SCALE := 2.5
const PIXELS_PER_UNIT := 100.0
const TIERS := {"jackpot": 4, "big": 3, "medium": 2, "small": 1, "none": 0}
const TITLES := {"jackpot": "JACKPOT!", "big": "Trei saci!", "medium": "Trei monede!", "small": "Pereche!", "none": "Fără potrivire…"}

enum Phase { CLOSED, ENTERING, READY, PULLING, SPINNING, RESULT, LEAVING }

var phase := Phase.CLOSED
var speed := 1.0
var village := {}
var multiplier := 1
var spin := {}
var receipt := {}
var stage := Control.new()
var backdrop := TextureRect.new()
var reels: Array = []
var lever := Control.new()
var stick := TextureRect.new()
var knob := TextureRect.new()
var pull := 0.0
var payline := Control.new()
var title := Label.new()
var subtitle := Label.new()
var prizes := Label.new()
var button := Button.new()
var banner := Label.new()
var summary := Label.new()
var coins_fx: CPUParticles2D
var viewport := SubViewport.new()
var view := TextureRect.new()
var world := Node3D.new()
var camera := Camera3D.new()
var pufi: Node3D
var pufi_saved := {}
var pufi_pos := Vector2.ZERO
var pufi_yaw := 0.0
var holding := false
var tweens: Array[Tween] = []
var age := 0.0
var sounds: Node
var reduced := false


func _ready() -> void:
	layer = 40
	visible = false
	var back_dim := TextureRect.new()
	back_dim.texture = BACKGROUND
	back_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	back_dim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	back_dim.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	back_dim.modulate = Color(0.42,0.36,0.46)
	add_child(back_dim)
	add_child(stage)
	stage.size = STAGE
	backdrop.texture = BACKGROUND
	backdrop.size = STAGE
	stage.add_child(backdrop)
	for i in range(3):
		var reel := Reel.new()
		reel.position = REELS[i].position
		reel.size = REELS[i].size
		reel.textures = SYMBOLS
		reel.strip = [["coin","sack","bar","coin","bar","sack","coin","sack","bar"], ["sack","coin","bar","sack","bar","coin","bar","coin","sack"],
			["bar","sack","coin","bar","coin","sack","bar","coin","sack"]][i]
		reel.pos = float(i*2)
		reel.tick.connect(func() -> void: _sound("wheel_tick"))
		stage.add_child(reel)
		reels.append(reel)
	payline.position = Vector2(REELS[0].position.x - 6,PAYLINE_Y - 4)
	payline.size = Vector2(REELS[2].end.x - REELS[0].position.x + 12,8)
	payline.draw.connect(_draw_payline)
	stage.add_child(payline)
	_build_lever()
	_build_pufi_view()
	_build_texts()
	get_viewport().size_changed.connect(_fit)
	_fit()


## The whole room scales uniformly to fit the screen (portrait phones and tablets): nothing important
## is cut; the dimmed copy behind fills any margin.
func _fit() -> void:
	var screen := get_viewport().get_visible_rect().size
	var s := minf(screen.x/STAGE.x,screen.y/STAGE.y)
	stage.scale = Vector2.ONE*s
	stage.position = (screen - STAGE*s)*0.5


func _build_lever() -> void:
	lever.position = Vector2.ZERO
	stage.add_child(lever)
	stick.texture = STICK
	stick.position = Vector2(830,745)
	stick.size = Vector2(85,145)
	stick.pivot_offset = Vector2(LEVER_PIVOT.x - 830,LEVER_PIVOT.y - 745)
	lever.add_child(stick)
	knob.texture = KNOB
	knob.size = Vector2(85,82)
	knob.pivot_offset = Vector2(44,43)
	lever.add_child(knob)
	_place_lever()


## pull 0 = up (rest), 1 = pulled down towards the viewer: the stick shortens, the knob comes closer.
func _place_lever() -> void:
	stick.scale = Vector2(1.0,1.0 - 0.72*pull)
	knob.scale = Vector2.ONE*(1.0 + 0.28*pull)
	knob.position = knob_centre() - knob.pivot_offset


func knob_centre() -> Vector2:
	var arm := KNOB_REST - LEVER_PIVOT
	return LEVER_PIVOT + Vector2(arm.x*(1.0 - 0.3*pull),arm.y*(1.0 - 0.72*pull))


func _build_pufi_view() -> void:
	viewport.size = Vector2i(int(STAGE.x*0.75),int(STAGE.y*0.75))
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.transparent_bg = true
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	viewport.add_child(world)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#ffe6c8")
	e.ambient_light_energy = 0.55
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	world.add_child(env)
	var lamp := DirectionalLight3D.new()
	lamp.light_color = Color("#ffd9a8")
	lamp.light_energy = 0.85
	lamp.rotation = Vector3(deg_to_rad(-30.0),deg_to_rad(-25.0),0.0)
	world.add_child(lamp)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.size = STAGE.y/PIXELS_PER_UNIT
	camera.position = Vector3(0,0,20)
	camera.far = 60.0
	world.add_child(camera)
	view.texture = viewport.get_texture()
	view.size = STAGE
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(view)


func _label(text: String, size: int, color := Color("#fff4dc")) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size",size)
	l.add_theme_color_override("font_color",color)
	l.add_theme_color_override("font_outline_color",Color("#2a1430"))
	l.add_theme_constant_override("outline_size",10)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _panel(rect: Rect2, fill := Color(0.12,0.09,0.2,0.92)) -> Panel:
	var p := Panel.new()
	p.position = rect.position
	p.size = rect.size
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = Color("#f2c14e")
	box.set_border_width_all(4)
	box.set_corner_radius_all(26)
	box.shadow_size = 10
	box.shadow_color = Color(0,0,0,0.35)
	p.add_theme_stylebox_override("panel",box)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(p)
	return p


func _build_texts() -> void:
	# Top bar over the painted HUD of the render: the real target, never fake numbers.
	var top := _panel(Rect2(18,18,905,136))
	title.position = Vector2(30,6)
	title.size = Vector2(845,70)
	title.add_theme_font_size_override("font_size",40)
	title.add_theme_color_override("font_color",Color("#ffe39a"))
	title.add_theme_color_override("font_outline_color",Color("#2a1430"))
	title.add_theme_constant_override("outline_size",10)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.clip_text = true
	top.add_child(title)
	subtitle = _label("",30,Color("#e9dcff"))
	subtitle.position = Vector2(30,70)
	subtitle.size = Vector2(845,56)
	top.add_child(subtitle)
	# Possible rewards, over the painted panel (values from CONFIG at this multiplier).
	var rewards := _panel(Rect2(48,1292,845,196))
	prizes = _label("",33)
	prizes.position = Vector2(18,10)
	prizes.size = Vector2(809,176)
	rewards.add_child(prizes)
	summary = _label("",34)
	summary.position = Vector2(18,10)
	summary.size = Vector2(809,176)
	summary.visible = false
	rewards.add_child(summary)
	# The action button, over the painted one (no energy, no stake: the heist was won on the board).
	button.position = Vector2(190,1508)
	button.size = Vector2(560,124)
	button.add_theme_font_size_override("font_size",48)
	var green := StyleBoxFlat.new()
	green.bg_color = Color("#5cc23a")
	green.border_color = Color("#2f7a1e")
	green.set_border_width_all(6)
	green.set_corner_radius_all(40)
	green.shadow_size = 8
	green.shadow_color = Color(0,0,0,0.35)
	for state_name in ["normal","hover","pressed","focus"]:
		button.add_theme_stylebox_override(state_name,green)
	var grey := green.duplicate()
	grey.bg_color = Color("#6b6275")
	grey.border_color = Color("#3d3646")
	button.add_theme_stylebox_override("disabled",grey)
	button.add_theme_color_override("font_color",Color.WHITE)
	button.add_theme_color_override("font_outline_color",Color("#1f4a12"))
	button.add_theme_constant_override("outline_size",10)
	button.pressed.connect(_on_button)
	stage.add_child(button)
	banner = _label("",92,Color("#ffe066"))
	banner.position = Vector2(60,520)
	banner.size = Vector2(821,140)
	banner.pivot_offset = banner.size*0.5
	banner.visible = false
	stage.add_child(banner)
	coins_fx = CPUParticles2D.new()
	coins_fx.emitting = false
	coins_fx.one_shot = true
	coins_fx.texture = SYMBOLS.coin
	coins_fx.scale_amount_min = 0.25
	coins_fx.scale_amount_max = 0.45
	coins_fx.direction = Vector2(0,-1)
	coins_fx.spread = 70.0
	coins_fx.gravity = Vector2(0,1400)
	coins_fx.initial_velocity_min = 650.0
	coins_fx.initial_velocity_max = 1100.0
	coins_fx.angular_velocity_min = -360.0
	coins_fx.angular_velocity_max = 360.0
	coins_fx.lifetime = 1.6
	coins_fx.explosiveness = 0.9
	coins_fx.position = Vector2(594,880)
	stage.add_child(coins_fx)


func _sound(event: String) -> void:
	if sounds and sounds.has_method("play_event"):
		sounds.play_event(event)


# ---- API (heist director) -------------------------------------------------------------------------

## Shows the room for `target` (a fictional village dictionary). `saved_spin` (optional) is a spin
## already decided (restart): the reels then play straight to it. `pufi_node` is the one Pufi.
func open(target: Dictionary, mult: int, inn_percent: int, pufi_node: Node3D, saved_spin := {}) -> void:
	village = target
	multiplier = mult
	spin = saved_spin
	receipt = {}
	visible = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	title.text = "Castelul inamic · %s" % str(target.get("name","?"))
	var level := 0
	for l: Variant in target.get("levels",[]):
		level += int(l)
	subtitle.text = "Sat fictiv · nivel %d · jaf x%d%s" % [level,mult," · Han +%d%%" % inn_percent if inn_percent > 0 else ""]
	var rows: Array[String] = ["Posibile recompense (x%d)" % mult]
	for item: Dictionary in Raids.heist_outcomes():
		rows.append("%s  ·  %d" % [_rule_name(item),Raids.heist_coins(str(item.id),mult)])
	prizes.text = "\n".join(rows.slice(0,1)) + "\n" + "   ".join(rows.slice(1,3)) + "\n" + "   ".join(rows.slice(3))
	prizes.visible = true
	summary.visible = false
	banner.visible = false
	for reel: Reel in reels:
		reel.highlight = false
		reel.speed = 0.0
	pull = 0.0
	_place_lever()
	_take_pufi(pufi_node)
	phase = Phase.ENTERING
	button.text = "Trage de manetă!"
	button.disabled = true
	_enter_room()


func _rule_name(item: Dictionary) -> String:
	match str(item.get("pattern","")):
		"three":
			return "3× %s" % Raids.symbol_name(str(item.symbol))
		"pair":
			return "Pereche"
	return "Consolare"


## Plays the reels to `decided` (saved by the save before this call).
func play_spin(decided: Dictionary) -> void:
	spin = decided
	phase = Phase.PULLING
	button.disabled = true
	_pull_lever()


## Shows the paid receipt (coins stolen, Inn bonus, total) and lets Pufi leave.
func show_result(paid: Dictionary) -> void:
	receipt = paid
	phase = Phase.RESULT
	var lines: Array[String] = []
	lines.append("Monede furate: %d" % int(paid.get("stolen",paid.get("coins",0))))
	if int(paid.get("inn_bonus",0)) > 0:
		lines.append("Bonus Han (+%d%%): +%d" % [int(paid.get("inn_percent",0)),int(paid.inn_bonus)])
	lines.append("TOTAL CÂȘTIGAT: %d" % int(paid.get("total",0)))
	summary.text = "\n".join(lines)
	summary.visible = true
	prizes.visible = false
	button.text = "Pleacă cu prada"
	button.disabled = false


## Static result (restart after the payment): reels already on the saved symbols.
func show_saved(target: Dictionary, mult: int, inn_percent: int, pufi_node: Node3D, paid: Dictionary) -> void:
	open(target,mult,inn_percent,pufi_node,{"outcome":paid.result,"reels":paid.get("reels",[]),"base":int(paid.get("base",0))})
	for i in range(3):
		if i < (paid.get("reels",[]) as Array).size():
			(reels[i] as Reel).snap_to(str(paid.reels[i]))
	_celebrate(str(paid.result),true)
	show_result(paid)


## Returns Pufi (to the caller, unparented) and hides the room.
func release_pufi() -> Node3D:
	var out := pufi
	_stop_tweens()
	holding = false
	if pufi:
		pufi.set_reach(-1,Vector3.ZERO,0.0)
		world.remove_child(pufi)
		for key: String in pufi_saved:
			pufi.set(key,pufi_saved[key])
		pufi.heading_pivot.rotation = pufi_saved.get("heading",Vector3.ZERO)
	pufi = null
	return out


func close() -> void:
	_stop_tweens()
	if pufi:
		release_pufi()
	visible = false
	phase = Phase.CLOSED
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _on_button() -> void:
	match phase:
		Phase.READY:
			button.disabled = true
			pull_requested.emit()
		Phase.RESULT:
			button.disabled = true
			phase = Phase.LEAVING
			leave_requested.emit()


# ---- Pufi in the room --------------------------------------------------------------------------

func _take_pufi(node: Node3D) -> void:
	pufi = node
	pufi_saved = {"scale": node.scale, "rotation": node.rotation}
	pufi_saved.heading = node.heading_pivot.rotation
	if node.get_parent():
		node.get_parent().remove_child(node)
	world.add_child(node)
	node.visible = true
	node.scale = Vector3.ONE*PUFI_SCALE
	node.rotation = Vector3.ZERO


## Image pixel -> world point in the room's plane (orthographic camera, 100 px per unit).
static func to_world(p: Vector2) -> Vector3:
	return Vector3((p.x - STAGE.x*0.5)/PIXELS_PER_UNIT,(STAGE.y*0.5 - p.y)/PIXELS_PER_UNIT,0.0)


static func to_image(w: Vector3) -> Vector2:
	return Vector2(w.x*PIXELS_PER_UNIT + STAGE.x*0.5,STAGE.y*0.5 - w.y*PIXELS_PER_UNIT)


func _put_pufi(feet: Vector2, yaw: float) -> void:
	pufi_pos = feet
	pufi_yaw = yaw
	if pufi:
		pufi.position = to_world(feet)
		pufi.heading_pivot.rotation.y = yaw


func _tween() -> Tween:
	var t := create_tween()
	t.set_speed_scale(speed)
	tweens = tweens.filter(func(old: Tween) -> bool: return old.is_valid())
	tweens.append(t)
	return t


## Stops every animation of the room (Pufi leaves it or the slot closes mid-animation).
func _stop_tweens() -> void:
	for t: Tween in tweens:
		if t.is_valid():
			t.kill()
	tweens.clear()


## Pufi flies in from the left, lands on his spot and turns towards the machine.
func _enter_room() -> void:
	pufi.set_posture(0.55,0.0)
	pufi.set_wings(Character.Wings.HOVER)
	_put_pufi(Vector2(-160,880),PI*0.5)
	var t := _tween()
	t.tween_method(func(u: float) -> void:
		var a := Vector2(-160,880)
		var b := PUFI_SPOT
		var arc := Vector2(a.lerp(b,u).x,lerpf(a.y,b.y,u) - 120.0*sin(PI*u))
		_put_pufi(arc,lerp_angle(PI*0.5,0.45,smoothstep(0.55,1.0,u)))
		if u > 0.55:
			pufi.set_posture(0.0,0.5)
			pufi.set_wings(Character.Wings.FOLD)
	,0.0,1.0,1.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	t.tween_callback(func() -> void:
		pufi.set_wings(Character.Wings.REST)
		if not spin.is_empty() and phase == Phase.ENTERING:
			# Restart with a spin already saved: the reels play to it without a new pull.
			play_spin(spin)
		elif phase == Phase.ENTERING:
			phase = Phase.READY
			button.disabled = false)


## Pufi flies to the lever, grabs the knob with his right hand, pulls it down, lets go; the reels start.
func _pull_lever() -> void:
	var t := _tween()
	pufi.set_wings(Character.Wings.HOVER)
	pufi.set_posture(0.25,0.4)
	var start := pufi_pos
	# Where his feet must be so his hand meets the knob (measured on the model, scale included).
	t.tween_method(func(u: float) -> void:
		var hand := _hand_offset()
		var goal := knob_centre() - hand
		_put_pufi(start.lerp(goal,u) + Vector2(0,-90.0*sin(PI*u)),lerp_angle(0.45,PI*0.5,smoothstep(0.0,0.6,u)))
		pufi.set_reach(-1,to_world(knob_centre()) + Vector3(0,0,0.6),smoothstep(0.4,1.0,u))
	,0.0,1.0,0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	t.tween_callback(func() -> void:
		holding = true
		_sound("click"))
	t.tween_method(func(u: float) -> void:
		pull = u
		_place_lever()
	,0.0,1.0,0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.tween_callback(func() -> void:
		holding = false
		pufi.set_reach(-1,Vector3.ZERO,0.0)
		_start_reels())
	t.tween_method(func(u: float) -> void:
		pull = u
		_place_lever()
	,1.0,0.0,0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	var back := _tween()
	back.tween_interval(1.35)
	back.tween_method(func(u: float) -> void:
		var from := knob_centre() - _hand_offset()
		_put_pufi(from.lerp(PUFI_SPOT,u) + Vector2(0,-60.0*sin(PI*u)),lerp_angle(PI*0.5,0.45,u))
		if u > 0.6:
			pufi.set_posture(0.0,0.4)
			pufi.set_wings(Character.Wings.REST)
	,0.0,1.0,0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## Offset (image pixels) from Pufi's feet to his right hand, with the arm reaching for the knob.
func _hand_offset() -> Vector2:
	if pufi == null:
		return Vector2.ZERO
	return to_image(pufi.hand_position(-1)) - to_image(pufi.global_position)


func _start_reels() -> void:
	phase = Phase.SPINNING
	_sound("wheel_spin")
	for i in range(3):
		(reels[i] as Reel).start(14.0 + 2.0*i)
	var symbols: Array = spin.get("reels",["coin","sack","bar"])
	var t := _tween()
	for i in range(3):
		t.tween_interval(1.15 if i == 0 else 0.6)
		var reel: Reel = reels[i]
		var symbol := str(symbols[i])
		t.tween_callback(func() -> void: reel.stop_on(symbol,0.55/speed))
	t.tween_interval(0.65)
	t.tween_callback(_reels_done)


func _reels_done() -> void:
	_sound("wheel_stop")
	var outcome := str(spin.get("outcome","none"))
	var symbols: Array = spin.get("reels",[])
	for i in range(3):
		var same := 0
		for j in range(3):
			same += int(str(symbols[i]) == str(symbols[j]))
		(reels[i] as Reel).highlight = same >= 2
	_celebrate(outcome,false)
	reels_stopped.emit()


## Result effects and Pufi's reaction, by tier (presentation only).
func _celebrate(outcome: String, quiet: bool) -> void:
	var tier := int(TIERS.get(outcome,0))
	banner.text = TITLES.get(outcome,"")
	banner.visible = true
	banner.add_theme_color_override("font_color",Color("#ffe066") if tier >= 1 else Color("#e9dcff"))
	banner.scale = Vector2.ONE*0.3
	var pop := _tween()
	pop.tween_property(banner,"scale",Vector2.ONE*(1.15 if tier == 4 else 1.0),0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if quiet:
		return
	if tier >= 1:
		coins_fx.amount = [0,10,20,34,60][tier]
		coins_fx.restart()
		coins_fx.emitting = true
		_sound("coin_gain")
	if tier >= 3:
		_sound("cheer")
	if tier == 4:
		_sound("crystal_ready")
	var t := _tween()
	match tier:
		0:
			# A short comic shrug: head shake, wings droop for a moment.
			pufi.set_wings(Character.Wings.FOLD)
			for k in range(3):
				t.tween_method(func(u: float) -> void: _put_pufi(PUFI_SPOT,0.45 + 0.35*sin(TAU*u)),0.0,1.0,0.28)
			t.tween_callback(func() -> void: pufi.set_wings(Character.Wings.REST))
		1, 2:
			for k in range(tier):
				t.tween_method(func(u: float) -> void: _put_pufi(PUFI_SPOT + Vector2(0,-70.0*tier*sin(PI*u)),0.45),0.0,1.0,0.42)
		_:
			pufi.set_wings(Character.Wings.HOVER)
			var height := 130.0 if tier == 3 else 220.0
			var turns := 1.0 if tier == 3 else 2.0
			t.tween_method(func(u: float) -> void:
				_put_pufi(PUFI_SPOT + Vector2(0,-height*sin(PI*u)),0.45 + TAU*turns*smoothstep(0.1,0.9,u))
				pufi.set_posture(0.35*sin(PI*u),0.0)
			,0.0,1.0,1.1 if tier == 3 else 1.6).set_trans(Tween.TRANS_SINE)
			t.tween_callback(func() -> void:
				pufi.set_wings(Character.Wings.REST)
				pufi.set_posture(0.0,0.0))


func _draw_payline() -> void:
	var glow := 0.5 + 0.5*sin(age*4.0)
	var w := payline.size.x
	payline.draw_rect(Rect2(0,-6,w,20),Color(1.0,0.85,0.3,0.12 + 0.1*glow))
	payline.draw_line(Vector2(0,4),Vector2(w,4),Color("#ffd65a"),4.0)


func _process(delta: float) -> void:
	if not visible:
		return
	age += delta
	payline.queue_redraw()
	if pufi:
		if holding:
			# Hold on to the knob while it moves: the body follows the hand.
			_put_pufi(knob_centre() - _hand_offset(),PI*0.5)
		pufi.advance(delta)


## One reel: a looping strip of symbols drawn in a clipped window, a drum shading, motion blur
## while fast, and a soft bounce when it stops on the wanted symbol.
class Reel extends Control:
	signal tick
	var textures := {}
	var strip: Array = []
	var pos := 0.0
	var speed := 0.0
	var spinning := false
	var highlight := false
	var cell := 104.0
	var last_cell := 0
	var tween: Tween

	func _ready() -> void:
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func start(cells_per_second: float) -> void:
		if tween:
			tween.kill()
		spinning = true
		highlight = false
		speed = 0.0
		var t := create_tween()
		t.tween_property(self,"speed",cells_per_second,0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)

	## Stops with `symbol` on the payline after at least two more cells, with a small overshoot.
	func stop_on(symbol: String, duration: float) -> void:
		spinning = false
		var n := strip.size()
		var target := ceilf(pos) + 2.0
		while str(strip[posmod(int(target),n)]) != symbol:
			target += 1.0
		tween = create_tween()
		tween.tween_property(self,"pos",target,maxf(0.2,duration)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_callback(func() -> void:
			speed = 0.0
			tick.emit())

	func snap_to(symbol: String) -> void:
		spinning = false
		speed = 0.0
		var i := strip.find(symbol)
		pos = float(maxi(0,i))
		queue_redraw()

	func _process(delta: float) -> void:
		if spinning:
			pos += speed*delta
		var current := int(floor(pos))
		if current != last_cell:
			last_cell = current
			if spinning:
				tick.emit()
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		# Paper of the drum, darker towards the top and the bottom edges.
		draw_rect(Rect2(0,0,w,h),Color("#fbf1dc"))
		var n := strip.size()
		var centre := h*0.5
		var blur := clampf((speed - 4.0)/10.0,0.0,1.0) if spinning else 0.0
		var base := int(floor(pos))
		for k in range(-2,3):
			var index := base + k
			var y := centre + (float(index) - pos)*cell
			var tex: Texture2D = textures.get(str(strip[posmod(index,n)]))
			if tex == null:
				continue
			var fit := minf(84.0/tex.get_width(),84.0/tex.get_height())
			var sz := Vector2(tex.get_width(),tex.get_height())*fit
			var pulse := 1.0 + (0.08*sin(Time.get_ticks_msec()*0.008) if highlight and k == 0 and absf(y - centre) < 4.0 else 0.0)
			var stretch := Vector2(sz.x,sz.y*(1.0 + 0.35*blur))*pulse
			var rect := Rect2(Vector2(w*0.5,y) - stretch*0.5,stretch)
			if blur > 0.0:
				draw_texture_rect(tex,Rect2(rect.position + Vector2(0,-12),rect.size),false,Color(1,1,1,0.25*blur))
				draw_texture_rect(tex,Rect2(rect.position + Vector2(0,12),rect.size),false,Color(1,1,1,0.25*blur))
			draw_texture_rect(tex,rect,false,Color(1,1,1,1.0 - 0.3*blur))
		for i in range(12):
			var t := float(i)/12.0
			var a := 0.32*(1.0 - t)*(1.0 - t)
			draw_rect(Rect2(0,t*h*0.3,w,h*0.3/12.0 + 1.0),Color(0.35,0.2,0.1,a))
			draw_rect(Rect2(0,h - (t*h*0.3) - h*0.3/12.0,w,h*0.3/12.0 + 1.0),Color(0.35,0.2,0.1,a))
		if highlight:
			draw_rect(Rect2(3,centre - 52,w - 6,104),Color(1.0,0.85,0.25,0.25 + 0.15*sin(Time.get_ticks_msec()*0.01)),false,5.0)
