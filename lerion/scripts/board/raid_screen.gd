extends CanvasLayer
## Etapa 4.7 · interface of an attack (Pongo, from 4.7.4) on a fictional village.
## SELECT: banner (village, ATAC / JAF, shields, multiplier) + a card with the chosen building, its
## built / functional level, damage, availability (with the reason when it cannot be chosen), the
## possible reward and the confirm button. The player chooses by touching a building in 3D or one of
## the six building buttons; nothing is chosen automatically.
## PLAY: speed x1 / x2 and skip. RESULT: the texts of the saved receipt (never recomputed here).
## The screen never changes the save: it asks through signals.
signal target_changed(slot: int)
signal confirm_requested(slot: int)
signal later_requested
signal skip_requested
signal speed_changed(value: float)
signal done_requested(id: int)

const UiKit := preload("res://scripts/crystal/ui_kit.gd")
const Raids := preload("res://scripts/economy/raid_service.gd")
const ECONOMY := preload("res://assets/board/economy.tres")
const PANEL := Color("#2a2140")
const DEEP := Color("#1a1428")
const ATTACK := Color("#ff9ad8")
const HEIST := Color("#9ff08a")
const GOLD := Color("#ffdf99")
const CREAM := Color("#fff3d6")
const SOFT := Color("#d9d0ea")
const RED := Color("#ff9d8c")
const GREEN := Color("#a6f0a0")
const SHORT := ["Mina", "Moara", "Atelierul", "Laboratorul", "Piața", "Hanul"]

var hud: CanvasLayer
var game: RefCounted
var root := Control.new()
var banner := PanelContainer.new()
var card := PanelContainer.new()
var play_bar := PanelContainer.new()
var result_panel := PanelContainer.new()
var mode_label: Label
var village_label: Label
var info_label: Label
var hint_label: Label
var building_label: Label
var levels_label: Label
var status_label: Label
var reward_label: Label
var confirm_button: Button
var later_button: Button
var speed_button: Button
var chips: Array[Button] = []
var result_title: Label
var result_lines: Label
var result_total: Label
var done_button: Button
var kind := "attack"
var selected := -1
var village := {}
var pending := {}
var phase := "closed"
var speed := 1.0
var shown_receipt := {}


func setup(owner_hud: CanvasLayer) -> void:
	hud = owner_hud
	layer = 2
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_banner()
	_build_card()
	_build_play_bar()
	_build_result()
	root.resized.connect(_layout)
	# Text changes alter heights (autowrap): re-place the panels once the new minimum is known.
	play_bar.size = play_bar.get_combined_minimum_size()
	for panel: PanelContainer in [banner,card,result_panel]:
		panel.minimum_size_changed.connect(_queue_layout)
	hide()


func _frame(edge: Color, radius := 24) -> StyleBoxFlat:
	var frame: StyleBoxFlat = hud._style(PANEL,edge,radius)
	frame.set_border_width_all(3)
	frame.content_margin_left = 18
	frame.content_margin_right = 18
	frame.content_margin_top = 12
	frame.content_margin_bottom = 14
	frame.shadow_color = Color(edge,0.25)
	frame.shadow_size = 10
	return frame


func _text(value: String, size: int, color: Color, left := false) -> Label:
	var label: Label = hud._label(value,size,color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if left:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	return label


func _build_banner() -> void:
	banner.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(banner)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation",2)
	banner.add_child(col)
	mode_label = _text("",22,ATTACK)
	col.add_child(mode_label)
	village_label = _text("",30,GOLD)
	village_label.add_theme_constant_override("outline_size",8)
	village_label.add_theme_color_override("font_outline_color",DEEP)
	col.add_child(village_label)
	info_label = _text("",18,SOFT)
	col.add_child(info_label)


func _build_card() -> void:
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(card)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation",7)
	card.add_child(col)
	hint_label = _text("",19,CREAM)
	col.add_child(hint_label)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation",6)
	grid.add_theme_constant_override("v_separation",6)
	col.add_child(grid)
	for slot in range(6):
		var chip: Button = hud._button(SHORT[slot],func() -> void: choose(slot))
		chip.custom_minimum_size = Vector2(0,48)
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.add_theme_font_size_override("font_size",17)
		chip.toggle_mode = true
		grid.add_child(chip)
		chips.append(chip)
	building_label = _text("",23,GOLD)
	col.add_child(building_label)
	levels_label = _text("",18,SOFT)
	col.add_child(levels_label)
	status_label = _text("",19,GREEN)
	col.add_child(status_label)
	reward_label = _text("",18,CREAM)
	col.add_child(reward_label)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",8)
	col.add_child(row)
	later_button = hud._button("Mai târziu",func() -> void: later_requested.emit())
	later_button.custom_minimum_size = Vector2(150,64)
	row.add_child(later_button)
	confirm_button = hud._button("ATACĂ!",_confirm,true)
	confirm_button.custom_minimum_size.y = 64
	confirm_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(confirm_button)


func _build_play_bar() -> void:
	play_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(play_bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",8)
	play_bar.add_child(row)
	speed_button = hud._button("Viteză x1",_toggle_speed)
	speed_button.custom_minimum_size = Vector2(170,54)
	row.add_child(speed_button)
	var skip: Button = hud._button("Sari peste",func() -> void: skip_requested.emit())
	skip.custom_minimum_size = Vector2(170,54)
	row.add_child(skip)


func _build_result() -> void:
	result_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(result_panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation",8)
	result_panel.add_child(col)
	result_title = _text("",36,GOLD)
	result_title.add_theme_constant_override("outline_size",10)
	result_title.add_theme_color_override("font_outline_color",DEEP)
	col.add_child(result_title)
	result_lines = _text("",21,CREAM)
	col.add_child(result_lines)
	result_total = _text("",30,GOLD)
	col.add_child(result_total)
	done_button = hud._button("ÎNAPOI ÎN SAT",func() -> void: done_requested.emit(int(shown_receipt.get("id",0))),true)
	done_button.custom_minimum_size.y = 66
	col.add_child(done_button)


func is_open() -> bool:
	return visible


## Opens the selection for the saved pending action.
func open(source: RefCounted) -> void:
	game = source
	pending = game.pending_action()
	village = game.action_village()
	kind = str(pending.get("kind","attack"))
	selected = -1
	phase = "select"
	show()
	banner.show()
	card.show()
	play_bar.hide()
	result_panel.hide()
	confirm_button.disabled = true
	_fill_banner(int(village.get("shields",0)))
	refresh()
	_layout.call_deferred()
	UiKit.pop_in(card,hud.prefs.reduced)


func _fill_banner(shields: int) -> void:
	var attack := kind == "attack"
	var tint := ATTACK if attack else HEIST
	banner.add_theme_stylebox_override("panel",_frame(tint))
	card.add_theme_stylebox_override("panel",_frame(tint))
	play_bar.add_theme_stylebox_override("panel",_frame(tint,20))
	mode_label.text = "ATAC · PONGO" if attack else "JAF · PUFI"
	mode_label.add_theme_color_override("font_color",tint)
	village_label.text = str(village.get("name",""))
	var multiplier := int(pending.get("multiplier",shown_receipt.get("multiplier",1)))
	if attack:
		var marks := ""
		for i in range(int(Raids.village_rules().shields_max)):
			marks += "◆" if i < shields else "◇"
		info_label.text = "Sat fictiv  ·  Scuturi %s %d/%d  ·  Multiplicator x%d" % [marks,shields,int(Raids.village_rules().shields_max),multiplier]
	else:
		info_label.text = "Sat fictiv  ·  Scuturile nu opresc jaful  ·  Multiplicator x%d" % multiplier


func choose(slot: int) -> void:
	if phase != "select":
		return
	selected = slot
	refresh()
	target_changed.emit(slot)


func refresh() -> void:
	if game == null or village.is_empty():
		return
	var attack := kind == "attack"
	var multiplier := int(pending.get("multiplier",1))
	for slot in range(6):
		var why: String = game.action_block(village,kind,slot)
		var chip := chips[slot]
		chip.set_pressed_no_signal(slot == selected)
		chip.modulate = Color(1,1,1) if why.is_empty() else Color(0.72,0.66,0.74)
		chip.text = SHORT[slot] if why.is_empty() else "%s ✕" % SHORT[slot]
		chip.tooltip_text = why
	hint_label.text = ("Atinge o clădire care strălucește: Pongo o lovește cu ciocanul uriaș." if attack else "Atinge o clădire lângă care să sape Pongo.") if selected < 0 else ""
	hint_label.visible = selected < 0
	building_label.visible = selected >= 0
	levels_label.visible = selected >= 0
	status_label.visible = selected >= 0
	var inn: int = game.ECONOMY.inn_percent(game.functional_level(game.building_slot("right_bottom")))
	if attack:
		var hit := Raids.attack_coins(false,multiplier)
		var blocked := Raids.attack_coins(true,multiplier)
		reward_label.text = "Recompensă x%d: reușit %d · blocat de scut %d monede%s" % [multiplier,hit,blocked,
			"  ·  Han +%d%%" % inn if inn > 0 else ""]
		if int(village.shields) > 0:
			reward_label.text += "\nSatul are scuturi: primul atac va fi blocat (scutul se consumă)."
	else:
		var parts := PackedStringArray()
		for item: Dictionary in Raids.heist_outcomes():
			parts.append("%s %d (%d%%)" % [{"small":"mic","big":"mare","jackpot":"JACKPOT"}.get(item.id,item.id),Raids.heist_coins(str(item.id),multiplier),roundi(Raids.heist_probability(str(item.id))*100.0)])
		reward_label.text = "Jaf x%d: %s%s\nCel mult cât are satul: %d monede. Clădirea aleasă nu schimbă șansele." % [multiplier,"  ·  ".join(parts),
			"  ·  Han +%d%%" % inn if inn > 0 else "",int(village.coins)]
	if selected < 0:
		confirm_button.disabled = true
		confirm_button.text = "ALEGE O CLĂDIRE"
		return
	var built := int(village.levels[selected])
	var hurt := int(village.damage[selected])
	building_label.text = str(game.cfg.buildings.positions[selected].building)
	levels_label.text = "Nivel construit %d  ·  funcțional %d  ·  avarii %d/%d" % [built,maxi(0,built - hurt),hurt,ECONOMY.max_damage]
	var block: String = game.action_block(village,kind,selected)
	status_label.text = "Disponibilă" if block.is_empty() else "Indisponibilă: %s" % block
	status_label.add_theme_color_override("font_color",GREEN if block.is_empty() else RED)
	confirm_button.disabled = not block.is_empty() or game.busy
	confirm_button.text = ("ATACĂ!" if attack else "SAPĂ AICI!") if block.is_empty() else "INDISPONIBILĂ"


func _confirm() -> void:
	if phase != "select" or selected < 0 or confirm_button.disabled:
		return
	# One press = one request; the button stays off until the save answers.
	confirm_button.disabled = true
	confirm_requested.emit(selected)


## The save refused (not eligible / save error): say why and allow another choice.
func refused(reason: String) -> void:
	status_label.text = reason if not reason.is_empty() else "Acțiunea nu a putut fi salvată. Încearcă din nou."
	status_label.add_theme_color_override("font_color",RED)
	status_label.show()
	village = game.action_village()
	refresh()


## The receipt is saved: hide the choice, show speed and skip while the animation plays.
func playing(receipt: Dictionary) -> void:
	shown_receipt = receipt
	phase = "play"
	card.hide()
	result_panel.hide()
	play_bar.show()
	_fill_banner(int(receipt.get("shields_before",village.get("shields",0))))
	_layout.call_deferred()


func show_impact(receipt: Dictionary) -> void:
	if kind == "attack":
		_fill_banner(int(receipt.get("shields_after",0)))


func _toggle_speed() -> void:
	speed = 2.0 if speed < 1.5 else 1.0
	speed_button.text = "Viteză x%d" % int(speed)
	speed_changed.emit(speed)


## Result texts, from the confirmed receipt only.
static func result_text(receipt: Dictionary) -> Dictionary:
	var total := int(receipt.get("total",0))
	var bonus := int(receipt.get("inn_bonus",0))
	var lines := PackedStringArray()
	var title := ""
	if str(receipt.get("kind","")) == "attack":
		var building := str(receipt.get("building",""))
		if str(receipt.get("result","")) == "blocked":
			title = "ATAC BLOCAT!"
			lines.append("Scut distrus")
			lines.append("%s a rămas neatinsă." % building)
		else:
			title = "ATAC REUȘIT!"
			lines.append("Clădire avariată: %s" % building)
			lines.append("Nivel funcțional %d → %d" % [int(receipt.get("functional_before",0)),int(receipt.get("functional_after",0))])
		lines.append("Monede atac: %d (x%d)" % [int(receipt.get("coins",0)),int(receipt.get("multiplier",1))])
	else:
		var stolen := int(receipt.get("stolen",0))
		match str(receipt.get("result","")):
			"jackpot":
				title = "JACKPOT!"
				lines.append("Pongo a găsit %d monede!" % stolen)
			"big":
				title = "Jaf reușit!"
				lines.append("Jaf reușit! %d monede!" % stolen)
			_:
				title = "Jaf mic"
				lines.append("Ai furat %d monede!" % stolen)
		if stolen < int(receipt.get("base",0)):
			lines.append("Satul avea doar %d monede (din %d posibile)." % [stolen,int(receipt.get("base",0))])
		lines.append("Monede furate: %d (x%d)" % [stolen,int(receipt.get("multiplier",1))])
	if bonus > 0:
		lines.append("Bonus Han: +%d (+%d%%)" % [bonus,int(receipt.get("inn_percent",0))])
	return {"title":title,"lines":"\n".join(lines),"total":"TOTAL CÂȘTIGAT: +%d monede" % total}


func show_result(receipt: Dictionary) -> void:
	shown_receipt = receipt
	if not visible:
		kind = str(receipt.get("kind","attack"))
		village = {"name":receipt.get("village_name","")}
		pending = {"multiplier":receipt.get("multiplier",1)}
		show()
		banner.show()
		_fill_banner(int(receipt.get("shields_after",0)))
	phase = "result"
	card.hide()
	play_bar.hide()
	var text := result_text(receipt)
	result_title.text = text.title
	var colour := GOLD
	if str(receipt.get("result","")) == "blocked":
		colour = Color("#9fd4ff")
	elif str(receipt.get("kind","")) == "attack":
		colour = ATTACK
	elif str(receipt.get("result","")) == "jackpot":
		colour = Color("#ffe27a")
	result_title.add_theme_color_override("font_color",colour)
	result_lines.text = text.lines
	result_total.text = text.total
	result_panel.add_theme_stylebox_override("panel",_frame(colour,28))
	result_panel.show()
	done_button.disabled = false
	_layout.call_deferred()
	UiKit.pop_in(result_panel,hud.prefs.reduced)


func close() -> void:
	phase = "closed"
	shown_receipt = {}
	hide()


var layout_queued := false

func _queue_layout() -> void:
	if not layout_queued:
		layout_queued = true
		_layout.call_deferred()


func _layout() -> void:
	layout_queued = false
	if not is_inside_tree():
		return
	var view := get_viewport().get_visible_rect().size
	var width := clampf(view.x - 32.0,300.0,680.0)
	var left := (view.x - width)*0.5
	var top := 16.0
	if hud.top:
		top = hud.top.get_global_rect().end.y + 10.0
	play_bar.size = play_bar.get_combined_minimum_size()
	for panel: PanelContainer in [banner,card,result_panel]:
		panel.custom_minimum_size.x = width
		panel.size = Vector2(width,panel.get_combined_minimum_size().y)
	banner.position = Vector2(left,top)
	card.position = Vector2(left,view.y - card.size.y - 18.0)
	play_bar.position = Vector2((view.x - play_bar.size.x)*0.5,view.y - play_bar.size.y - 24.0)
	result_panel.position = Vector2(left,maxf(banner.position.y + banner.size.y + 12.0,(view.y - result_panel.size.y)*0.5))
