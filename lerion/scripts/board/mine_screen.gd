extends CanvasLayer
## Crystal Mine window (Etapa 4.5). Reads `game.mine_status()` and asks for transactions through
## signals; it never changes the save itself. States: NECONSTRUITĂ, GATA DE PORNIRE, ÎN PRODUCȚIE,
## GATA DE COLECTARE, AVARIATĂ.
signal start_requested
signal collect_requested
signal repair_requested(full: bool)
signal closed

const UiKit := preload("res://scripts/crystal/ui_kit.gd")
const ECONOMY := preload("res://assets/board/economy.tres")
const PANEL := Color("#1c3d49")
const DEEP := Color("#143039")
const EDGE := Color("#7fe0ff")
const GOLD := Color("#ffdf99")
const CREAM := Color("#fff3d6")
const SOFT := Color("#cfe6df")
const RED := Color("#ff9d8c")
const TITLES := {"unbuilt":"NECONSTRUITĂ","idle":"GATA DE PORNIRE","producing":"ÎN PRODUCȚIE","ready":"GATA DE COLECTARE","damaged":"AVARIATĂ"}

var hud: CanvasLayer
var game: RefCounted
var screen := Control.new()
var panel := PanelContainer.new()
var state_label: Label
var levels_label: Label
var production_label: Label
var timer_label: Label
var bar := ProgressBar.new()
var start_button: Button
var collect_button: Button
var repair_one: Button
var repair_all: Button
var gem := TextureRect.new()
var age := 0.0
var glow: Tween
var shown_state := ""


func setup(owner_hud: CanvasLayer) -> void:
	hud = owner_hud
	layer = 2
	add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.03,0.08,0.12,0.76)
	screen.add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			close())
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var frame: StyleBoxFlat = hud._style(PANEL,EDGE,26)
	frame.set_border_width_all(3)
	frame.content_margin_left = 22
	frame.content_margin_right = 22
	frame.content_margin_top = 16
	frame.content_margin_bottom = 18
	frame.shadow_color = Color(0.5,0.9,1.0,0.22)
	frame.shadow_size = 14
	panel.add_theme_stylebox_override("panel",frame)
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = 560
	col.add_theme_constant_override("separation",10)
	panel.add_child(col)
	var title: Label = hud._label("MINA DE CRISTALE",32,GOLD)
	title.add_theme_constant_override("outline_size",8)
	title.add_theme_color_override("font_outline_color",DEEP)
	col.add_child(title)
	var head := HBoxContainer.new()
	head.alignment = BoxContainer.ALIGNMENT_CENTER
	head.add_theme_constant_override("separation",16)
	col.add_child(head)
	gem.texture = hud.ICONS["crystal"]
	gem.custom_minimum_size = Vector2(84,84)
	gem.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	gem.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	head.add_child(gem)
	var facts := VBoxContainer.new()
	head.add_child(facts)
	state_label = hud._label("",26,EDGE)
	state_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	facts.add_child(state_label)
	levels_label = hud._label("",19,SOFT)
	levels_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	facts.add_child(levels_label)
	production_label = hud._label("",21,CREAM)
	production_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(production_label)
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.custom_minimum_size.y = 22
	bar.add_theme_stylebox_override("background",hud._style(DEEP,Color("#3f6f72"),10))
	bar.add_theme_stylebox_override("fill",hud._style(Color("#5fd3ea"),Color("#c8f6ff"),10))
	col.add_child(bar)
	timer_label = hud._label("",21,EDGE)
	col.add_child(timer_label)
	start_button = hud._button("PORNEȘTE PRODUCȚIA",func() -> void: start_requested.emit(),true)
	col.add_child(start_button)
	collect_button = hud._button("COLECTEAZĂ",func() -> void: collect_requested.emit(),true)
	col.add_child(collect_button)
	var repairs := HBoxContainer.new()
	repairs.add_theme_constant_override("separation",8)
	col.add_child(repairs)
	repair_one = hud._button("REPARĂ",func() -> void: repair_requested.emit(false))
	repair_one.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	repairs.add_child(repair_one)
	repair_all = hud._button("REPARĂ COMPLET",func() -> void: repair_requested.emit(true))
	repair_all.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	repairs.add_child(repair_all)
	var note: Label = hud._label("Câte un ciclu de 24 de ore, pornit manual. Un ciclu încheiat așteaptă colectarea; zilele fără ciclu nu se adună. Avariile reduc producția chiar și în timpul unui ciclu; reparația o restabilește fără să schimbe timpul.",16,SOFT)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(note)
	col.add_child(hud._button("Închide",close))
	screen.hide()
	hide()
	set_process(false)


func is_open() -> bool:
	return visible


func open(source: RefCounted) -> void:
	game = source
	shown_state = ""
	refresh()
	show()
	screen.show()
	var column := panel.get_child(0) as Control
	column.custom_minimum_size.x = clampf(get_viewport().get_visible_rect().size.x - 76.0,300.0,600.0)
	UiKit.pop_in(panel,hud.prefs.reduced)
	set_process(true)


func close() -> void:
	if not visible:
		return
	hide()
	screen.hide()
	set_process(false)
	if glow:
		glow.kill()
	closed.emit()


func _process(delta: float) -> void:
	age += delta
	if age >= 0.5:
		age = 0.0
		refresh()


static func time_text(seconds: int) -> String:
	return "%d:%02d:%02d" % [seconds/3600,(seconds % 3600)/60,seconds % 60]


func refresh() -> void:
	if game == null or game.state.is_empty():
		return
	var status: Dictionary = game.mine_status()
	var slot: int = game.building_slot("left_top")
	var hurt := int(status.damage)
	var phase: String = status.state
	state_label.text = TITLES.get(phase,"")
	if hurt > 0 and phase != "damaged":
		state_label.text += "  ·  AVARIATĂ"
	state_label.add_theme_color_override("font_color",RED if hurt > 0 else EDGE)
	levels_label.text = "Nivel construit %d/%d  ·  funcțional %d  ·  avarii %d/%d" % [int(status.built),int(status.max_level),int(status.functional),hurt,ECONOMY.max_damage]
	var normal := ECONOMY.amount_text("fragments",int(status.normal)).replace("fragment","cristal")
	var current := ECONOMY.amount_text("fragments",int(status.current)).replace("fragment","cristal")
	match phase:
		"unbuilt":
			production_label.text = "Construiește Mina din panoul clădirii pentru a produce cristale rare."
		"producing", "ready":
			var cycle := ECONOMY.amount_text("fragments",int(status.collectable)).replace("fragment","cristal")
			production_label.text = "Ciclul #%d, pornit la nivelul %d: %s la colectare." % [int(status.cycle_id),int(status.level_at_start),cycle]
		_:
			production_label.text = "Producție pe ciclu: %s." % current
	if hurt > 0:
		production_label.text += "\nProducție normală: %s  ·  Producție actuală: %s  ·  Avarii: %d/%d" % [normal,current,hurt,ECONOMY.max_damage]
	bar.visible = phase in ["producing","ready"]
	bar.value = float(status.progress)
	timer_label.visible = bar.visible
	timer_label.text = "Gata de colectare!" if phase == "ready" else "Timp rămas  %s" % time_text(int(status.remaining))
	start_button.visible = phase == "idle"
	collect_button.visible = phase == "ready"
	collect_button.disabled = int(status.functional) < 1 or game.busy
	collect_button.text = "COLECTEAZĂ · %d" % int(status.collectable) if int(status.functional) >= 1 else "REPARĂ PENTRU A COLECTA"
	repair_one.get_parent().visible = hurt > 0
	if hurt > 0:
		var one: int = game.repair_price(slot,1)
		var all: int = game.repair_price(slot)
		repair_one.text = "REPARĂ · %d" % one
		repair_one.disabled = int(game.state.wallet.coins) < one
		repair_all.visible = hurt > 1
		repair_all.text = "REPARĂ COMPLET · %d" % all
		repair_all.disabled = int(game.state.wallet.coins) < all
	if phase != shown_state:
		shown_state = phase
		_animate(phase)


## Subtle life: the crystal breathes while producing and glows when ready.
func _animate(phase: String) -> void:
	if glow:
		glow.kill()
	gem.modulate = Color.WHITE
	gem.pivot_offset = gem.size*0.5
	gem.scale = Vector2.ONE
	if hud.prefs.reduced or not phase in ["producing","ready"]:
		return
	glow = gem.create_tween().set_loops()
	var peak := 1.1 if phase == "ready" else 1.04
	glow.tween_property(gem,"scale",Vector2.ONE*peak,0.7 if phase == "ready" else 1.4).set_trans(Tween.TRANS_SINE)
	glow.tween_property(gem,"scale",Vector2.ONE,0.7 if phase == "ready" else 1.4).set_trans(Tween.TRANS_SINE)


## Collection effect: crystals rise from the window. Plays after the save confirmed the receipt.
func celebrate(crystals: int) -> void:
	if hud.prefs.reduced:
		return
	for i in range(maxi(1,crystals)):
		var spark := TextureRect.new()
		spark.texture = hud.ICONS["crystal"]
		spark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		spark.size = Vector2(46,46)
		spark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		screen.add_child(spark)
		var origin := gem.get_global_rect().get_center() - spark.size*0.5
		spark.position = origin
		var tween := spark.create_tween().set_parallel(true)
		tween.tween_property(spark,"position",origin + Vector2(-60 + 60*i,-140),0.6).set_delay(0.08*i).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(spark,"modulate:a",0.0,0.3).set_delay(0.45 + 0.08*i)
		tween.chain().tween_callback(spark.queue_free)
