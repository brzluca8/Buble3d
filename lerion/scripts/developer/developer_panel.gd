extends CanvasLayer
const Profile := preload("res://scripts/developer/dev_profile.gd")
const Simulation := preload("res://scripts/developer/economy_simulation.gd")
const Crystal := preload("res://scripts/crystal/super_crystal_service.gd")
const Energy := preload("res://scripts/economy/energy_service.gd")
const Events := preload("res://scripts/economy/event_service.gd")
const RULES := preload("res://assets/board/rules.tres")
const Cards := preload("res://scripts/economy/card_service.gd")
var card_status: Label
var card_probe := {}
var rarity_menu: OptionButton
var sim_kind: OptionButton
var energy_report: TextEdit
var charge_value: SpinBox
var energy_status: Label
var event_status: Label
var event_report: TextEdit
var history_view: TextEdit
var spin_history_view: TextEdit
var travel_sim: TextEdit
var chest_report: TextEdit
var pending_part := ""
var reset_part_menu: OptionButton
var event_menu: OptionButton
var landing_input: SpinBox
var live_age := 0.0
var visual_status: Label
var visual_prize: OptionButton
var crystal_status: Label
var chest_status: Label
var sim_wheel: TextEdit
var recovery_probe := {}
var map: Node
var launcher: Button
var cover: ColorRect
var frame: PanelContainer
var pages: Array[ScrollContainer] = []
var section: OptionButton
var status: Label
var diagnostic: TextEdit
var sim_result: TextEdit
var confirmation: ConfirmationDialog
var speed := 1
var simulation: Simulation
var last_simulation := {}
var old_normal_prefix := "user://satul_trasnitilor"
var active := false
var spin_a: SpinBox
var spin_b: SpinBox
var tile_input: SpinBox
var future_prize: OptionButton
## Persistent confirmation of the last real change (Etapa 4.3). Live read-outs never overwrite it.
var notice: Label
var balance_labels := {}
const RESOURCE_NAMES := {"coins":"Monede","fragments":"Fragmente","build_points":"Puncte de construcție","quest_tokens":"Jetoane de aventură","magic_points":"Puncte MAGIE"}
const ECONOMY := preload("res://assets/board/economy.tres")
var shield_input: SpinBox
var multiplier_menu: OptionButton
const Raids := preload("res://scripts/economy/raid_service.gd")
var raid_status: Label
var raid_log: TextEdit
var raid_village_menu: OptionButton
var raid_multiplier := 1
var raid_shields: SpinBox
var raid_coins: SpinBox
var raid_slot: OptionButton
var raid_damage: SpinBox

func _ready() -> void:
	if not OS.is_debug_build() or not ProjectSettings.get_setting("lerion/developer_panel",true):
		queue_free()
		return
	active = map.game is Profile and map.game.allowed()
	launcher = button(null,"⚒",open_panel)
	launcher.accessibility_name = "Developer Panel"
	launcher.tooltip_text = "Profil de dezvoltare"
	add_child(launcher)
	cover = ColorRect.new()
	cover.color = Color(0.02,0.06,0.09,0.85)
	add_child(cover)
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame = PanelContainer.new()
	cover.add_child(frame)
	frame.minimum_size_changed.connect(func() -> void: layout_panel.call_deferred())
	frame.add_theme_stylebox_override("panel",map.hud._style(Color("#193944"),Color("#ffc877"),18))
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation",10)
	frame.add_child(layout)
	var heading := HBoxContainer.new()
	layout.add_child(heading)
	label(heading,"DEZVOLTARE · profil local" if active else "Developer Panel")
	button(heading,"Închide",close_panel)
	status = label(layout,"")
	status.add_theme_color_override("font_color",Color("#ffe29c"))
	notice = label(layout,"")
	notice.add_theme_font_size_override("font_size",20)
	notice.hide()
	if not active:
		label(layout,"Intră în profilul DEBUG separat pentru a testa resurse, zaruri și clădiri.")
		button(layout,"Intră în profilul de dezvoltare",switch_profile.bind(true))
	else:
		button(layout,"Înapoi la progresul normal",switch_profile.bind(false))
		section = OptionButton.new()
		section.custom_minimum_size.y = 58
		section.add_theme_font_size_override("font_size",23)
		layout.add_child(section)
		var names := ["Resurse","Energie","Zaruri și traseu","Clădiri","Super Cristal","Cufere","Efecte vizuale","Animații și momente","Evenimente","Salvări și diagnostic","Simularea economiei","Atac și jaf"]
		for title in names:
			section.add_item(title)
			var scroll := ScrollContainer.new()
			scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
			scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
			layout.add_child(scroll)
			var col := VBoxContainer.new()
			col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			col.add_theme_constant_override("separation",12)
			scroll.add_child(col)
			pages.append(scroll)
		_resources(pages[0].get_child(0))
		_energy(pages[1].get_child(0))
		_travel(pages[2].get_child(0))
		_buildings(pages[3].get_child(0))
		_future(pages[4].get_child(0))
		_chests(pages[5].get_child(0))
		_visual(pages[6].get_child(0))
		_moments(pages[7].get_child(0))
		_events(pages[8].get_child(0))
		_diagnostics(pages[9].get_child(0))
		_simulations(pages[10].get_child(0))
		_raids(pages[11].get_child(0))
		section.item_selected.connect(show_page)
		show_page(0)
		map.hud.roll_requested.connect(apply_speed)
	confirmation = ConfirmationDialog.new()
	confirmation.title = "Resetare profil DEBUG"
	confirmation.dialog_text = "Resetezi resursele, nivelurile și poziția profilului local de dezvoltare?"
	confirmation.ok_button_text = "Resetează DEBUG"
	confirmation.cancel_button_text = "Anulează"
	confirmation.confirmed.connect(_confirmed_reset)
	add_child(confirmation)
	cover.hide()
	get_viewport().size_changed.connect(layout_panel)
	layout_panel()

func label(parent: Node, text: String) -> Label:
	var item := Label.new()
	item.text = text
	item.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item.add_theme_font_size_override("font_size",22)
	item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(item)
	return item

func button(parent: Node, text: String, action: Callable) -> Button:
	var item: Button = map.hud._button(text,action)
	item.custom_minimum_size.y = 58
	item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if parent != null:
		parent.add_child(item)
	return item

func number(parent: Node, maximum: int, value: int) -> SpinBox:
	var item := SpinBox.new()
	item.min_value = 0
	item.max_value = maximum
	item.step = 1
	item.value = value
	item.custom_minimum_size = Vector2(140,58)
	item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item.add_theme_font_size_override("font_size",23)
	item.get_line_edit().virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	item.get_line_edit().add_theme_font_size_override("font_size",22)
	parent.add_child(item)
	return item

func row(parent: Node) -> HBoxContainer:
	var item := HBoxContainer.new()
	item.add_theme_constant_override("separation",8)
	parent.add_child(item)
	return item

func layout_panel() -> void:
	if not is_inside_tree() or not is_instance_valid(cover):
		return
	var size_px := get_viewport().get_visible_rect().size
	var lo := Vector2(16,16)
	var hi := size_px-Vector2(16,18)
	if OS.has_feature("android"):
		var safe := DisplayServer.get_display_safe_area()
		var inv := get_viewport().get_screen_transform().affine_inverse()
		lo = lo.max(inv*Vector2(safe.position)+Vector2(12,12))
		hi = hi.min(inv*Vector2(safe.end)-Vector2(12,12))
	frame.position = lo
	frame.size = hi-lo
	launcher.size = Vector2(62,58)
	launcher.position = Vector2(hi.x-62,map.hud.top.position.y+map.hud.top.size.y+10)
	if active:
		launcher.text = "⚒ D"
	confirmation.size = Vector2i(mini(540,int(hi.x-lo.x)),230) if is_instance_valid(confirmation) else Vector2i(540,230)

func show_page(index: int) -> void:
	for i in range(pages.size()):
		pages[i].visible = i == index
	refresh_data()
	layout_panel.call_deferred()

func open_panel() -> void:
	if map.game.busy or map.wheel_open() or map.chest_screen.is_open():
		return
	cover.show()
	map.camera._reset_gesture()
	refresh_data()
	layout_panel()

func close_panel() -> void:
	cover.hide()

func switch_profile(development: bool) -> void:
	if map.game.busy or (simulation != null):
		status.text = "Așteaptă finalul operației."
		return
	_switch.call_deferred(development)

func _switch(development: bool, open_after := true) -> void:
	var next = load("res://scenes/board.tscn").instantiate()
	next.save_prefix = Profile.PREFIX if development else old_normal_prefix
	var tree := get_tree()
	var parent := map.get_parent()
	var previous := map
	parent.remove_child(previous)
	parent.add_child(next)
	tree.current_scene = next
	if development:
		var panel = next.get_node("DeveloperPanel")
		panel.old_normal_prefix = old_normal_prefix if active else previous.save_prefix
		if not card_probe.is_empty():
			panel.card_probe = card_probe
			panel.status.text = "Repornit. Cărțile confirmate #%d trebuie afișate o singură dată." % int(card_probe.receipt.id)
		if not recovery_probe.is_empty():
			panel.recovery_probe = recovery_probe
			panel.status.text = "Repornit. Premiul confirmat #%d trebuie să apară o singură dată." % int(recovery_probe.receipt.id)
		if open_after:
			panel.open_panel()
	previous.queue_free()

func result(ok: bool, done := "Profil DEBUG actualizat și salvat.") -> void:
	if not ok:
		confirm(false,map.game.error if not map.game.error.is_empty() else "Operație refuzată. Verifică valorile sau așteaptă oprirea.")
		return
	sync_map()
	confirm(true,done)
	refresh_data()


## Shows the outcome of the last real change until the next one; it survives refreshes and page changes.
func confirm(ok: bool, text: String) -> void:
	if not is_instance_valid(notice):
		return
	notice.text = ("✔ " if ok else "✖ ") + text
	notice.add_theme_color_override("font_color",Color("#9be8a8") if ok else Color("#ff9d8c"))
	notice.show()


## Real resource change in the DEBUG save, confirmed with the balance before and after.
func change_resource(key: String, field: SpinBox, mode: String) -> void:
	# Digits typed on the on-screen keyboard are applied even without pressing Enter.
	if field.has_meta("typed"):
		field.remove_meta("typed")
		field.apply()
	var before := int(map.game.state.wallet[key])
	var amount := int(field.value)
	var ok: bool
	match mode:
		"add": ok = map.game.set_resource(key,amount,true)
		"zero": ok = map.game.set_resource(key,0)
		_: ok = map.game.set_resource(key,amount)
	var after := int(map.game.state.wallet[key])
	var verb: String = {"add":"adăugat %d" % amount,"zero":"pus pe zero"}.get(mode,"setat la %d" % amount)
	result(ok,"%s: %s · sold %d → %d · salvat în profilul DEBUG." % [RESOURCE_NAMES[key],verb,before,after])

func sync_map() -> void:
	if not active or map.game.busy:
		return
	map.dice.cancel()
	map.path.clear_flash()
	map._pose(float(map.game.state.board_position_index))
	for i in range(6):
		if map.construction_tweens.has(i):
			map.construction_tweens[i].kill()
			map.construction_tweens.erase(i)
		if map.reveals.has(i):
			map.reveals[i].material_overlay = null
			map.reveals.erase(i)
		map.village.models[i].scale = Vector3.ONE
		map.village.set_level(i,int(map.game.state.levels[i]))
	map._refresh()
	map.message.text = "Profil DEBUG · " + map._last_message()

func _resources(col: Node) -> void:
	label(col,"MODIFICARE REALĂ · se salvează numai în profilul DEBUG. Efectele demonstrative sunt în «Efecte vizuale».")
	label(col,"Energia se editează în pagina «Energie».")
	for key: String in ["coins","build_points","magic_points","fragments","quest_tokens"]:
		label(col,RESOURCE_NAMES[key])
		balance_labels[key] = label(col,"")
		balance_labels[key].add_theme_color_override("font_color",Color("#b7f5e8"))
		var controls := row(col)
		var value := number(controls,1000000000,map.game.state.wallet[key])
		value.get_line_edit().text_changed.connect(func(_text: String) -> void: value.set_meta("typed",true))
		button(controls,"Setează",change_resource.bind(key,value,"set"))
		button(controls,"Adaugă",change_resource.bind(key,value,"add"))
		button(controls,"Zero",change_resource.bind(key,value,"zero"))
	label(col,"Scuturi (0–%d)" % ECONOMY.shield_capacity)
	balance_labels["shields"] = label(col,"")
	balance_labels["shields"].add_theme_color_override("font_color",Color("#b7f5e8"))
	var shield_row := row(col)
	shield_input = number(shield_row,ECONOMY.shield_capacity,int(map.game.state.get("shields",0)))
	button(shield_row,"Setează",func() -> void:
		shield_input.apply()
		var before := int(map.game.state.get("shields",0))
		result(map.game.set_shields(int(shield_input.value)),"Scuturi: %d → %d · salvat în profilul DEBUG." % [before,int(shield_input.value)]))

func _travel(col: Node) -> void:
	label(col,"Multiplicator pentru aruncările următoare (același ca în HUD). Nu schimbă zarurile, doar costul și premiul.")
	multiplier_menu = OptionButton.new()
	for value: int in RULES.multipliers:
		multiplier_menu.add_item("x%d · %d energie" % [value,RULES.roll_cost(value)],value)
	multiplier_menu.select(RULES.multipliers.find(map.hud.multiplier))
	multiplier_menu.custom_minimum_size.y = 58
	multiplier_menu.add_theme_font_size_override("font_size",22)
	multiplier_menu.item_selected.connect(func(index: int) -> void:
		map.hud.select_multiplier(RULES.multipliers[index])
		confirm(true,"Multiplicator x%d pentru aruncarea următoare." % map.hud.multiplier))
	col.add_child(multiplier_menu)
	label(col,"TRANZACȚIE REALĂ · aterizare forțată pe fiecare tip de căsuță (premiu după regulile Etapei 4.4)")
	var kinds := ["coin_small","coin_medium","coin_large","construction","magic","energy_1","energy_2","energy_3","shield","attack","heist"]
	var kind_row: HBoxContainer
	for i in range(kinds.size()):
		if i % 3 == 0:
			kind_row = row(col)
		var kind: String = kinds[i]
		button(kind_row,ECONOMY.TITLES[kind],func() -> void: land_on_kind(kind))
	label(col,"Test energie insuficientă: setează energia la 7 și încearcă x10 (trebuie refuzat, fără consum).")
	button(col,"Testează x10 cu 7 energie",test_insufficient_energy)
	label(col,"Următoarea aruncare · două zaruri 1–6")
	var pair := row(col)
	spin_a = number(pair,6,1)
	spin_b = number(pair,6,1)
	spin_a.min_value = 1
	spin_b.min_value = 1
	button(col,"Fixează următoarea pereche",func() -> void:
		var ok: bool = map.game.force_pair(Vector2i(int(spin_a.value),int(spin_b.value)))
		status.text = "Pereche pregătită pentru o singură aruncare." if ok else "Așteaptă oprirea.")
	button(col,"Revino la zaruri aleatorii",func() -> void:
		map.game.forced_pair = Vector2i.ZERO
		status.text = "Zaruri aleatorii.")
	label(col,"Alege căsuța de aterizare (aruncare normală, cu premiu)")
	landing_input = number(col,35,7)
	button(col,"Aterizează pe căsuță",func() -> void:
		if map.game.force_landing(int(landing_input.value)):
			sync_map()
			play_roll()
		else:
			status.text = "Așteaptă oprirea.")
	_travel_sims(col)
	label(col,"Mutare directă, fără premiu")
	tile_input = number(col,35,0)
	button(col,"Mută pe căsuță",func() -> void: result(map.game.teleport(int(tile_input.value))))
	var timing := OptionButton.new()
	for title in ["Viteză 1×","Viteză 3×","Instantaneu"]:
		timing.add_item(title)
	timing.custom_minimum_size.y = 58
	timing.add_theme_font_size_override("font_size",22)
	timing.item_selected.connect(func(index: int) -> void: speed = [1,3,0][index])
	col.add_child(timing)
	button(col,"Simulează o aruncare completă",play_roll)
	button(col,"Testează START · 34 + (2 + 3)",func() -> void:
		if map.game.teleport(34) and map.game.force_pair(Vector2i(2,3)):
			sync_map()
			play_roll())
	button(col,"Testează oprirea pe START · 34 + (1 + 1)",func() -> void:
		if map.game.teleport(34) and map.game.force_pair(Vector2i(1,1)):
			sync_map()
			play_roll())

## Real roll that stops on the first tile of `kind`, with the multiplier selected in the HUD.
func land_on_kind(kind: String) -> void:
	var tile: int = map.game.tile_of_kind(kind)
	if tile < 0 or not map.game.force_landing(tile):
		confirm(false,"Aterizare imposibilă acum. Așteaptă oprirea.")
		return
	var cost := RULES.roll_cost(map.hud.multiplier)
	if int(map.game.state.energy) < cost and not map.game.set_energy(cost):
		confirm(false,"Energia nu a putut fi pregătită.")
		return
	confirm(true,"Aterizare pe %s (căsuța %d) cu x%d." % [ECONOMY.TITLES[kind],tile,map.hud.multiplier])
	sync_map()
	play_roll()


## x10 with 7 energy must be refused before anything is spent or animated.
func test_insufficient_energy() -> void:
	if map.game.busy or not map.game.set_energy(7):
		confirm(false,"Așteaptă oprirea.")
		return
	map.hud.select_multiplier(10)
	sync_map()
	var before: Dictionary = map.game.state.duplicate(true)
	var receipt: Dictionary = map.game.roll(-1,10)
	var unchanged: bool = map.game.state == before and receipt.is_empty() and not map.game.busy
	confirm(unchanged,"Refuzat corect: %s Starea nu s-a schimbat." % map.game.last_refusal if unchanged else "EROARE: aruncarea nu a fost refuzată corect.")
	sync_map()


func _travel_sims(col: Node) -> void:
	label(col,"Simulare pe o copie izolată a stării (profilul nu se modifică). Statistici: premii, consum de energie, puncte de eveniment.")
	var sims := row(col)
	for count in [100,1000,10000]:
		button(sims,str(count),start_simulation.bind(count))
	travel_sim = text_area(col,320)

func play_roll() -> void:
	if not active or map.game.busy:
		return
	map._deselect()
	map.hud.overlay.hide()
	close_panel()
	map.hud.roll_requested.emit()

func apply_speed() -> void:
	if not active or not map.game.busy:
		return
	if speed == 0:
		map._finish()
	else:
		map.travel.set_speed_scale(speed)
		map.dice.motion.set_speed_scale(speed)

var building_labels := {}

## Etapa 4.5: built level (0..max per building), damage (0..2), functional level, repairs,
## complete simulated attacks, the Mine cycle and the Inn / Mill bonus calculators.
func _buildings(col: Node) -> void:
	label(col,"MODIFICĂRI REALE în profilul DEBUG. Avaria directă nu consumă scuturi; «Atac complet» folosește întâi un scut.")
	for slot in range(6):
		var building: Dictionary = map.game.cfg.buildings.positions[slot]
		var top: int = map.game.max_level(slot)
		label(col,"%s · maxim %d" % [building.building,top])
		building_labels[slot] = label(col,"")
		building_labels[slot].add_theme_color_override("font_color",Color("#b7f5e8"))
		var levels := row(col)
		var level := number(levels,top,int(map.game.state.levels[slot]))
		button(levels,"Setează nivel",func() -> void: result(map.game.set_level(slot,int(level.value)),"%s: nivel construit %d." % [building.building,int(level.value)]))
		var hurts := row(col)
		var hurt := number(hurts,2,map.game.damage(slot))
		button(hurts,"Setează avarii",func() -> void: result(map.game.set_damage(slot,int(hurt.value)),"%s: %d avarii, nivel funcțional %d." % [building.building,int(hurt.value),map.game.functional_level(slot)]))
		var fixes := row(col)
		button(fixes,"Repară 1",func() -> void: _debug_repair(slot,false))
		button(fixes,"Repară complet",func() -> void: _debug_repair(slot,true))
		button(fixes,"Atac complet",func() -> void:
			var receipt: Dictionary = map.game.simulate_attack(slot)
			var outcome: String = {"blocked":"blocat de un scut","damaged":"avarie aplicată","refused":"refuzat · " + map.game.last_refusal}.get(receipt.get("result",""),"eșuat")
			result(not receipt.is_empty(),"%s: atac %s." % [building.building,outcome]))
		button(col,"Testează upgrade-ul cu cost",func() -> void:
			if map.game.busy:
				return
			var current: int = map.game.state.levels[slot]
			var why: String = map.game.upgrade_block(slot)
			if not why.is_empty():
				confirm(false,"%s: %s" % [building.building,why])
				return
			close_panel()
			map.selected_plot = slot
			map._refresh()
			map._upgrade(slot,current))
	label(col,"Mina de Cristale · ciclu de 24 h (timpul simulat folosește ceasul DEBUG, nu ceasul sistemului)")
	var mine := row(col)
	button(mine,"Pornește",func() -> void:
		var receipt: Dictionary = map.game.start_mine()
		result(not receipt.is_empty(),"Mina: ciclul #%d pornit." % int(receipt.get("cycle_id",0)) if not receipt.is_empty() else map.game.last_refusal))
	button(mine,"+12 h",func() -> void: result(map.game.advance_time(12*3600),"Ceas DEBUG +12 h."))
	button(mine,"Termină ciclul",func() -> void: result(map.game.finish_mine_cycle(),"Ciclul Minei s-a încheiat."))
	var mine2 := row(col)
	button(mine2,"Colectează",func() -> void:
		var receipt: Dictionary = map.game.collect_mine()
		if receipt.is_empty():
			confirm(false,"Colectare refuzată: " + map.game.last_refusal)
		else:
			result(true,"Mina: +%d cristale (ciclul #%d)." % [int(receipt.crystals),int(receipt.cycle_id)]))
	button(mine2,"Mina atacabilă?",func() -> void:
		confirm(true,"Ultima linie de apărare: Mina este %s." % ("ATACABILĂ (toate cele 5 clădiri au avarii)" if map.game.mine_attackable() else "PROTEJATĂ (o clădire de pază e intactă)")))
	button(mine2,"Fereastra Minei",func() -> void:
		close_panel()
		map.open_mine())
	label(col,"Scuturi: «Atac complet» consumă un scut; căsuța SCUT le reîncarcă (vezi «Zaruri și traseu»).")
	label(col,"Calculator bonusuri (fără tranzacție)")
	var calc := row(col)
	button(calc,"Han · 1000 monede",func() -> void:
		var level: int = map.game.functional_level(map.game.building_slot("right_bottom"))
		confirm(true,"Han nivel funcțional %d: jaf de 1000 → %d monede pentru atacator (victima pierde doar 1000). Activ din Etapa 4.7." % [level,map.game.ECONOMY.inn_reward(1000,level)]))
	button(calc,"Moară · 100 energie",func() -> void:
		confirm(true,"Moara: +%d%% → un premiu de 100 energie devine %d. Regenerarea nu primește bonus." % [map.game.mill_percent(),Energy.with_bonus(100,map.game.mill_percent())]))


func _debug_repair(slot: int, full: bool) -> void:
	var receipt: Dictionary = map.game.repair(slot,full)
	if receipt.is_empty():
		confirm(false,"Reparație refuzată: " + (map.game.last_refusal if not map.game.last_refusal.is_empty() else "fără avarii."))
		return
	result(true,"Reparat %d nivel(uri) · −%d monede · nivel funcțional %d." % [int(receipt.levels),int(receipt.coins),int(receipt.functional)])


func _energy(col: Node) -> void:
	label(col,"Energie · valorile se aplică numai profilului DEBUG. Costul aruncării și regenerarea sunt în assets/board/rules.tres.")
	energy_status = label(col,"")
	label(col,"Setează energia")
	var presets := row(col)
	for value in [0,1,50]:
		button(presets,str(value),func() -> void: result(map.game.set_energy(value)))
	var presets_high := row(col)
	for value in [99,100,500]:
		button(presets_high,str(value),func() -> void: result(map.game.set_energy(value)))
	var custom := row(col)
	var amount := number(custom,RULES.energy_hard_cap,100)
	button(custom,"Setează",func() -> void: result(map.game.set_energy(int(amount.value))))
	var regen := CheckButton.new()
	regen.text = "Regenerare automată activă"
	regen.custom_minimum_size.y = 58
	regen.add_theme_font_size_override("font_size",22)
	regen.button_pressed = map.game.regen_enabled()
	regen.toggled.connect(func(on: bool) -> void: result(map.game.set_regen(on)))
	col.add_child(regen)
	label(col,"Simulează trecerea timpului (ceasul profilului DEBUG)")
	var jumps := row(col)
	for entry in [["10 min",600],["1 oră",3600],["24 ore",86400]]:
		button(jumps,entry[0],func() -> void: result(map.game.advance_time(int(entry[1]))))
	label(col,"Test separat cu energie peste plafon, pe o copie în memorie.")
	var extra := number(col,10000,150)
	extra.min_value = 101
	button(col,"Testează energia peste plafon",func() -> void:
		energy_report.text = JSON.stringify(map.game.energy_overflow_test(int(extra.value)),"  "))
	energy_report = text_area(col,220)

var wheel_menu: OptionButton

## Etapa 4.6: MAGIC balance, the three wheels, forced prizes, shields, Mill, simulations, recovery.
func _future(col: Node) -> void:
	label(col,"Super Cristal · MAGIE 0–%d. Roți: Albastră %d, Verde %d, Mov %d. Modificări REALE numai în profilul DEBUG." % [Crystal.magic_cap(),Crystal.cost("blue"),Crystal.cost("green"),Crystal.cost("purple")])
	crystal_status = label(col,"")
	label(col,"Setează MAGIE")
	var presets := row(col)
	var presets2 := row(col)
	for value in [0,49,50,99,100,199,200]:
		button(presets if value < 99 else presets2,str(value),func() -> void: result(map.game.set_magic(value),"MAGIE = %d." % value))
	var set_row := row(col)
	charge_value = number(set_row,Crystal.magic_cap(),0)
	button(set_row,"Setează",func() -> void:
		charge_value.apply()
		result(map.game.set_magic(int(charge_value.value)),"MAGIE = %d." % int(charge_value.value)))
	label(col,"Roata și premiul forțat pentru rotirea următoare")
	wheel_menu = OptionButton.new()
	for item: Dictionary in Crystal.wheels():
		wheel_menu.add_item("%s · %d MAGIE" % [item.name,int(item.cost)])
	wheel_menu.custom_minimum_size.y = 58
	wheel_menu.add_theme_font_size_override("font_size",21)
	col.add_child(wheel_menu)
	future_prize = OptionButton.new()
	future_prize.custom_minimum_size.y = 58
	future_prize.add_theme_font_size_override("font_size",21)
	col.add_child(future_prize)
	wheel_menu.item_selected.connect(func(_index: int) -> void: _fill_future_prizes())
	_fill_future_prizes()
	button(col,"Aplică premiul forțat",func() -> void:
		var wheel_id := _chosen_wheel()
		var category: String = "" if future_prize.selected <= 0 else str(Crystal.categories(wheel_id)[future_prize.selected - 1].id)
		confirm(map.game.force_prize(wheel_id,category),"Rotirea următoare a roții %s: %s." % [wheel_id,"aleatorie" if category.is_empty() else category]))
	var opens := row(col)
	button(opens,"Încarcă și deschide",func() -> void:
		if map.game.busy or not map.game.pending_spin().is_empty():
			return
		if not map.game.charge_crystal(_chosen_wheel()):
			result(false)
			return
		sync_map()
		close_panel()
		map.open_crystal())
	button(opens,"Deschide Super Cristalul",func() -> void:
		if map.game.busy:
			return
		close_panel()
		map.open_crystal())
	label(col,"Scuturi și substituția Roții Verzi (scuturi 3/3 → 30 energie)")
	var shields := row(col)
	button(shields,"Scuturi 0/3",func() -> void: result(map.game.set_shields(0),"Scuturi 0/3."))
	button(shields,"Scuturi 3/3",func() -> void: result(map.game.set_shields(map.game.ECONOMY.shield_capacity),"Scuturi 3/3."))
	button(shields,"Forțează Scuturi (Verde)",func() -> void: confirm(map.game.force_prize("green","shields"),"Roata Verde va da Scuturi (sau 30 energie dacă sunt pline)."))
	label(col,"Moara (bonus o singură dată la energia roților): setează nivelul, apoi forțează energie")
	var mills := row(col)
	for level in range(6):
		button(mills,str(level),func() -> void: result(map.game.set_level(map.game.building_slot("right_top"),level),"Moara nivel %d: +%d%% energie din premii." % [level,map.game.ECONOMY.mill_percent(level)]))
	button(col,"Forțează energie pe roata aleasă",func() -> void:
		var wheel_id := _chosen_wheel()
		for item: Dictionary in Crystal.categories(wheel_id):
			if item.kind == "energy":
				confirm(map.game.force_prize(wheel_id,str(item.id)),"Rotirea următoare: %s." % item.label)
				return
		confirm(false,"Roata aleasă nu are energie."))
	label(col,"Simulează rotiri pe o copie în memorie (aceeași tranzacție, profilul neschimbat)")
	var sims := row(col)
	for count in [100,1000,10000]:
		button(sims,str(count),func() -> void:
			var report: Dictionary = map.game.simulate_spins(count,3001,_chosen_wheel())
			last_simulation = {"wheel":report}
			sim_wheel.text = JSON.stringify(report,"  "))
	sim_wheel = text_area(col,260)
	label(col,"Recuperare după restart: salvează o rotire fără animație, apoi repornește scena. Premiul trebuie afișat o singură dată, fără a fi acordat din nou.")
	button(col,"Testează recuperarea după restart",test_recovery)
	label(col,"Istoric premii (ultimele rotiri din acest profil)")
	spin_history_view = text_area(col,220)


func _chosen_wheel() -> String:
	return str(Crystal.wheels()[maxi(0,wheel_menu.selected)].id) if is_instance_valid(wheel_menu) else "blue"


func _fill_future_prizes() -> void:
	future_prize.clear()
	future_prize.add_item("Aleatoriu (probabilități configurate)")
	var wheel_id := _chosen_wheel()
	for item: Dictionary in Crystal.categories(wheel_id):
		future_prize.add_item("%s · %s%%" % [item.label,str(snappedf(Crystal.probability(wheel_id,item.id)*100.0,0.1))])

func _chests(col: Node) -> void:
	label(col,"Cufere și cărți · profilul DEBUG. Probabilitățile de câștigare a cuferelor la ruletă nu se modifică aici.")
	chest_status = label(col,"")
	card_status = label(col,"")
	label(col,"Adaugă cufere")
	for kind in ["wood","silver","gold","legendary"]:
		var title: String = Crystal.chest_name(kind)
		var line := row(col)
		for count in [1,10,100]:
			button(line,"+%d %s" % [count,title.replace("Cufăr de ","")],func() -> void: result(map.game.add_chests(kind,count)))
	var money := row(col)
	for coins in [500,1500,3500]:
		button(money,"+Bani %d" % coins,func() -> void: result(map.game.add_money_chest(coins),"Cufăr de bani de %d monede adăugat." % coins))
	button(col,"Golește cuferele de cărți",func() -> void: result(map.game.set_chests(0,0,0,0)))
	label(col,"Deschide un cufăr real (cu animație). Adaugă unul dacă nu ai.")
	var openers := row(col)
	for kind in ["wood","silver","gold","legendary","money"]:
		button(openers,{"wood":"Lemn","silver":"Argint","gold":"Aur","legendary":"Legendar","money":"Bani"}[kind],func() -> void:
			if map.game.busy or not map.game.pending_open().is_empty():
				status.text = "Așteaptă finalul operației."
				return
			var have: int = map.game.money_chest_count() if kind == "money" else int(map.game.state.chests[kind])
			if have < 1 and not (map.game.add_money_chest(1000) if kind == "money" else map.game.add_chests(kind,1)):
				result(false)
				return
			close_panel()
			sync_map()
			map.open_chest(kind))
	label(col,"Forțează raritatea tuturor cărților următoarelor deschideri (până la repornire)")
	rarity_menu = OptionButton.new()
	rarity_menu.add_item("Aleatoriu (ponderi configurate)")
	for item: Dictionary in Cards.rarities():
		rarity_menu.add_item("Numai %s" % str(item.name).to_lower())
	rarity_menu.custom_minimum_size.y = 58
	rarity_menu.add_theme_font_size_override("font_size",21)
	col.add_child(rarity_menu)
	button(col,"Aplică raritatea",func() -> void:
		var id: String = "" if rarity_menu.selected <= 0 else str(Cards.rarities()[rarity_menu.selected-1].id)
		var ok: bool = map.game.force_rarity(id)
		status.text = ("Raritate forțată: %s." % id if not id.is_empty() else "Rarități aleatorii.") if ok else "Așteaptă oprirea.")
	label(col,"Simulare izolată: deschide 10 / 100 / 1.000 de cufere pe o copie în memorie (profilul rămâne neschimbat)")
	sim_kind = OptionButton.new()
	for title in ["Cufere de lemn","Cufere de argint","Cufere de aur","Cufere legendare"]:
		sim_kind.add_item(title)
	sim_kind.custom_minimum_size.y = 58
	sim_kind.add_theme_font_size_override("font_size",21)
	col.add_child(sim_kind)
	var sims := row(col)
	for count in [10,100,1000]:
		button(sims,str(count),func() -> void:
			var kind: String = ["wood","silver","gold","legendary"][sim_kind.selected]
			var forced: String = "" if rarity_menu.selected <= 0 else str(Cards.rarities()[rarity_menu.selected-1].id)
			var report: Dictionary = map.game.simulate_chests(kind,count,4101,forced)
			last_simulation = {"chests":report}
			chest_report.text = _format_chest_report(report))
	chest_report = text_area(col,420)
	label(col,"Salvare și redeschidere")
	button(col,"Testează salvarea și redeschiderea",test_card_save)
	button(col,"Testează restart în timpul deschiderii",test_card_recovery)
	for title in ["Completează colecția","Testează recompensa albumului","Schimburi între jucători"]:
		var control := button(col,title+" · indisponibil",func() -> void: pass)
		control.disabled = true
		control.tooltip_text = "Albumul complet și schimburile vor fi implementate într-o etapă viitoare."

func _format_chest_report(report: Dictionary) -> String:
	if report.is_empty() or report.has("error"):
		return "Simularea a eșuat: %s" % str(report)
	var lines := PackedStringArray()
	lines.append("%d × %s · %d cărți extrase%s" % [int(report.opened),Crystal.chest_name(str(report.chest)),int(report.cards_drawn),
		(" · raritate forțată " + str(report.forced_rarity)) if str(report.forced_rarity) != "" else ""])
	for item: Dictionary in Cards.rarities():
		lines.append("  %s: %d (%s%% observat, %s%% configurat)" % [item.name,int(report.by_rarity[item.id]),str(report.observed_percent[item.id]),str(report.expected_percent[item.id])])
	lines.append("Cărți unice: %d din %d · duplicate: %d · exemplare: %d" % [int(report.unique_cards),int(report.catalog_size),int(report.duplicate_copies),int(report.total_copies)])
	lines.append("Contabilitate corectă: %s · a doua deschidere refuzată: %d/%d" % [str(report.cards_consistent),int(report.double_open_refused),int(report.opened)])
	for key: String in report.collections:
		lines.append("  %s: %s" % [key,str(report.collections[key])])
	return "\n".join(lines)

func test_card_save() -> void:
	if map.game.busy or not map.game.pending_open().is_empty():
		status.text = "Așteaptă finalul operației."
		return
	if int(map.game.state.chests.wood) < 1 and not map.game.add_chests("wood",1):
		result(false)
		return
	var before: Dictionary = map.game.state.duplicate(true)
	var receipt: Dictionary = map.game.open_chest("wood")
	if receipt.is_empty():
		status.text = map.game.error if not map.game.error.is_empty() else "Deschidere refuzată."
		return
	var again: Dictionary = map.game.open_chest("wood")
	map.game.acknowledge_open(int(receipt.id))
	var report: Dictionary = map.game.verify_cards_saved()
	chest_report.text = "Cufăr de lemn deschis · %s\nCufere lemn: %d → %d\nA doua deschidere imediată refuzată: %s\nMemorie = disc: %s · unice %d/%d · exemplare %d/%d · deschideri %d/%d" % [
		Cards.describe(receipt),int(before.chests.wood),int(map.game.state.chests.wood),str(again.is_empty()),str(report.identical),
		int(report.unique),int(report.unique_disk),int(report.copies),int(report.copies_disk),int(report.opened),int(report.opened_disk)]
	result(true)

func test_card_recovery() -> void:
	if map.game.busy or map.wheel_open() or map.chest_screen.is_open() or simulation != null or not map.game.pending_open().is_empty():
		status.text = "Așteaptă finalul operației."
		return
	if int(map.game.state.chests.silver) < 1 and not map.game.add_chests("silver",1):
		result(false)
		return
	var before: Dictionary = map.game.state.duplicate(true)
	var receipt: Dictionary = map.game.open_chest("silver")
	if receipt.is_empty():
		status.text = map.game.error if not map.game.error.is_empty() else "Deschidere refuzată."
		return
	card_probe = {"receipt":receipt,"cards_before":before.cards.duplicate(),"chests_before":before.chests.duplicate(),"copies_before":Cards.total_copies(before)}
	_switch.call_deferred(true,false)

func _add_chest(kind: String) -> bool:
	return map.game.add_chests(kind,1)

func test_recovery() -> void:
	if map.game.busy or map.wheel_open() or simulation != null:
		status.text = "Așteaptă finalul operației."
		return
	if not map.game.charge_crystal("blue"):
		status.text = "MAGIE nu a putut fi setată."
		return
	var before: Dictionary = map.game.state.duplicate(true)
	var receipt: Dictionary = map.game.spin_wheel(-1,"blue")
	if receipt.is_empty():
		status.text = map.game.error if not map.game.error.is_empty() else "Rotire refuzată."
		return
	recovery_probe = {"receipt":receipt,"energy_before":int(before.energy),"chests_before":before.chests}
	_switch.call_deferred(true,false)

func _events(col: Node) -> void:
	label(col,"Evenimente · profilul DEBUG. Punctele se acordă numai la aterizare; trecerea peste o căsuță nu dă nimic.")
	event_status = label(col,"")
	event_menu = OptionButton.new()
	for def: Dictionary in Events.definitions():
		event_menu.add_item(str(def.name))
	event_menu.custom_minimum_size.y = 58
	event_menu.add_theme_font_size_override("font_size",21)
	col.add_child(event_menu)
	button(col,"Pornește evenimentul de test",func() -> void:
		var id: String = str(Events.definitions()[event_menu.selected].id)
		result(map.game.start_event(id)))
	var stops := row(col)
	button(stops,"Oprește",func() -> void: result(map.game.stop_event(false)))
	button(stops,"Resetează tot",func() -> void: result(map.game.stop_event(true)))
	label(col,"Setează manual punctele")
	var points_row := row(col)
	var points := number(points_row,1000000,0)
	button(points_row,"Setează",func() -> void: result(map.game.set_event_points(int(points.value))))
	label(col,"Simulează aterizarea pe categorie (fără mutare, fără premiul căsuței)")
	var kinds := row(col)
	for kind in ["crystal","construction","magic","coin","quest"]:
		button(kinds,{"crystal":"Cristal","construction":"Constr.","magic":"Magie","coin":"Monede","quest":"Jetoane"}[kind],func() -> void:
			var gained: int = map.game.simulate_event_landing(kind)
			result(gained >= 0)
			event_report.text = "Aterizare simulată pe «%s»: +%d puncte" % [kind,gained])
	label(col,"Forțează pragul de recompensă (setează punctele la prag)")
	var thresholds := row(col)
	for def: Dictionary in Events.definitions():
		for item: Dictionary in def.milestones:
			button(thresholds,str(int(item.points)),func() -> void: result(map.game.force_milestone(str(item.id))))
		break
	label(col,"Simulează expirarea")
	var expire := row(col)
	button(expire,"Început revendicare",func() -> void: result(map.game.expire_event("claiming")))
	button(expire,"Închis complet",func() -> void:
		result(map.game.expire_event("closed"))
		map.game.close_expired_events()
		sync_map())
	label(col,"Verifică revendicările duplicate (copie izolată, pentru fiecare prag)")
	button(col,"Rulează testul",func() -> void:
		var lines := PackedStringArray()
		if map.game.state.event.is_empty():
			event_report.text = "Pornește mai întâi un eveniment."
			return
		for item: Dictionary in Events.definition(str(map.game.state.event.id)).milestones:
			var report: Dictionary = map.game.duplicate_claim_test(str(item.id))
			lines.append("%s: prima=%s · a doua refuzată=%s · stare neschimbată=%s · energie +%d" % [item.id,report.first_granted,report.second_refused,report.state_unchanged_by_second,int(report.energy_gain)])
		event_report.text = "\n".join(lines))
	event_report = text_area(col,260)

func _visual(col: Node) -> void:
	label(col,"Efecte vizuale · numai pentru verificare. Nu modifică economia, salvarea sau probabilitățile.")
	visual_status = label(col,"")
	for entry in [["Efecte ambientale (licurici, praf, frunze, sclipiri)","ambient"],["Efecte speciale (inele, particule, emoții)","special"],["Bloom și grad de culoare","post"]]:
		var toggle := CheckButton.new()
		toggle.text = entry[0]
		toggle.custom_minimum_size.y = 58
		toggle.add_theme_font_size_override("font_size",20)
		toggle.button_pressed = bool(map.polish.get(entry[1] + "_on"))
		toggle.toggled.connect(func(on: bool) -> void:
			map.polish.set_toggle(entry[1],on)
			refresh_data())
		col.add_child(toggle)
	var sparks := CheckButton.new()
	sparks.text = "Scântei pe butoane și contoare"
	sparks.custom_minimum_size.y = 58
	sparks.add_theme_font_size_override("font_size",20)
	sparks.button_pressed = map.hud.sparks_enabled
	sparks.toggled.connect(func(on: bool) -> void: map.hud.sparks_enabled = on)
	col.add_child(sparks)
	label(col,"Calitate efecte (numai în această sesiune)")
	var tiers := OptionButton.new()
	for title in ["Redusă","Medie","Ridicată"]:
		tiers.add_item(title)
	tiers.select(map.hud.prefs.quality)
	tiers.custom_minimum_size.y = 58
	tiers.add_theme_font_size_override("font_size",21)
	tiers.item_selected.connect(func(index: int) -> void:
		map.hud.prefs.quality = index
		map.apply_preferences()
		refresh_data())
	col.add_child(tiers)
	label(col,"Ruletă Magică")
	visual_prize = OptionButton.new()
	visual_prize.add_item("Roata Albastră · premiu aleatoriu")
	for wheel_item: Dictionary in Crystal.wheels():
		for item: Dictionary in wheel_item.categories:
			visual_prize.add_item("%s · %s" % [str(wheel_item.name).replace("Roata ",""),item.label])
	visual_prize.custom_minimum_size.y = 58
	visual_prize.add_theme_font_size_override("font_size",21)
	col.add_child(visual_prize)
	button(col,"Testează ruleta cu premiul ales",func() -> void:
		if map.game.busy or not map.game.pending_spin().is_empty() or map.chest_screen.is_open():
			status.text = "Așteaptă finalul operației."
			return
		var pairs := [["blue",""]]
		for wheel_item: Dictionary in Crystal.wheels():
			for item: Dictionary in wheel_item.categories:
				pairs.append([str(wheel_item.id),str(item.id)])
		var pick: Array = pairs[maxi(0,visual_prize.selected)]
		if not map.game.force_prize(pick[0],pick[1]) or not map.game.charge_crystal(pick[0]):
			result(false)
			return
		map.wheel.selected = pick[0]
		sync_map()
		close_panel()
		map.open_crystal())
	label(col,"Cufere")
	var chest_row := row(col)
	for kind in ["wood","silver","gold"]:
		button(chest_row,{"wood":"Lemn","silver":"Argint","gold":"Aur"}[kind],func() -> void:
			if map.game.busy or not map.game.pending_open().is_empty():
				status.text = "Așteaptă finalul operației."
				return
			if int(map.game.state.chests[kind]) < 1 and not map.game.add_chests(kind,1):
				result(false)
				return
			close_panel()
			sync_map()
			map.open_chest(kind))
	label(col,"DEMONSTRAȚIE VIZUALĂ · câștig resurse. Nu modifică soldul; pentru valori reale folosește «Resurse».")
	var gains := row(col)
	for entry in [["Monede","coins",125],["Cristale","fragments",8],["Energie","energy",10],["Puncte","build_points",5]]:
		button(gains,entry[0],func() -> void:
			close_panel()
			map.debug_gain(entry[1],entry[2]))
	label(col,"Alte efecte")
	var misc := row(col)
	button(misc,"Aterizare",func() -> void:
		close_panel()
		map.debug_landing_effect(false))
	button(misc,"Aterizare rară",func() -> void:
		close_panel()
		map.debug_landing_effect(true))
	var misc2 := row(col)
	button(misc2,"START",func() -> void:
		close_panel()
		map.debug_start_effect())
	button(misc2,"Upgrade",func() -> void:
		close_panel()
		map.debug_upgrade_effect(0))
	var crystal_row := row(col)
	button(crystal_row,"Puls cristal",func() -> void:
		close_panel()
		map.debug_crystal_pulse(false))
	button(crystal_row,"Cristal gata",func() -> void:
		close_panel()
		map.debug_crystal_pulse(true))

## Etapa 4.2: every animation and the three WOW moments on demand, plus presentation switches.
## Effects are visual; actions that need a real transaction (roll, wheel, chest) use this DEBUG profile.
func _moments(col: Node) -> void:
	label(col,"Animații și momente · numai profilul DEBUG. Aruncarea, ruleta și cuferele folosesc tranzacțiile reale ale acestui profil.")
	label(col,"Comutatoare de prezentare")
	for entry in [["Animații ambientale (vânt, apă, fum, păsări, licurici)","ambient"],["Particule și efecte speciale","special"],
		["Efecte de lumină (bloom, grad de culoare)","post"]]:
		var toggle := CheckButton.new()
		toggle.text = entry[0]
		toggle.custom_minimum_size.y = 58
		toggle.add_theme_font_size_override("font_size",20)
		toggle.button_pressed = bool(map.polish.get(entry[1] + "_on"))
		toggle.toggled.connect(func(on: bool) -> void: map.set_presentation(entry[1],on))
		col.add_child(toggle)
	var camera_toggle := CheckButton.new()
	camera_toggle.text = "Mișcare cinematică a camerei"
	camera_toggle.custom_minimum_size.y = 58
	camera_toggle.add_theme_font_size_override("font_size",20)
	camera_toggle.button_pressed = map.camera.motion < 2
	camera_toggle.toggled.connect(func(on: bool) -> void: map.set_presentation("camera",on))
	col.add_child(camera_toggle)
	var sound_toggle := CheckButton.new()
	sound_toggle.text = "Sunete"
	sound_toggle.custom_minimum_size.y = 58
	sound_toggle.add_theme_font_size_override("font_size",20)
	sound_toggle.button_pressed = map.sounds.effects_enabled
	sound_toggle.toggled.connect(func(on: bool) -> void: map.set_presentation("sound",on))
	col.add_child(sound_toggle)
	var tiers := row(col)
	for i in range(3):
		button(tiers,["Low","Medium","High"][i],func() -> void:
			map.hud.prefs.quality = i
			map.apply_preferences()
			refresh_data())
	label(col,"Secvența de aruncare")
	var dice_row := row(col)
	button(dice_row,"Zaruri (numai vizual)",func() -> void:
		close_panel()
		map.debug_dice())
	button(dice_row,"Aruncare + urmărire",play_roll)
	var land_row := row(col)
	button(land_row,"Aterizare",func() -> void:
		close_panel()
		map.debug_landing_effect(false))
	button(land_row,"Premiu obișnuit",func() -> void:
		close_panel()
		map.debug_gain("coins",100))
	button(land_row,"Premiu special",func() -> void:
		close_panel()
		map.debug_gain("coins",150)
		map.debug_landing_effect(true))
	var start_row := row(col)
	button(start_row,"Bonus START",func() -> void:
		close_panel()
		map.debug_start_effect())
	button(start_row,"Upgrade + Pongo",func() -> void:
		close_panel()
		map.debug_upgrade_effect(2)
		map.pongo_cameo(2))
	label(col,"Lerik")
	var clips := row(col)
	for clip in ["surprise","confused","wobble"]:
		button(clips,clip,func() -> void:
			close_panel()
			map.animator.play(clip))
	var clips2 := row(col)
	for clip in ["goggles","stretch","land_big"]:
		button(clips2,clip,func() -> void:
			close_panel()
			map.animator.play(clip))
	# Etapa 4.7.1: the bandana replaces the old backpack fidget.
	var clips3 := row(col)
	for clip in ["adjust_scarf","look_around","land"]:
		button(clips3,clip,func() -> void:
			close_panel()
			map.animator.play(clip))
	# Etapa 4.7.1 (Meshy): switch the model on the board for this session only (presentation;
	# the default is the project setting "lerion/lerik_model").
	var models := row(col)
	button(models,"Lerik Meshy",func() -> void:
		close_panel()
		map.use_lerik("meshy"))
	button(models,"Lerik procedural (rezervă)",func() -> void:
		close_panel()
		map.use_lerik("procedural"))
	button(col,"Pufi strănută lângă Lerik",func() -> void:
		close_panel()
		map.pufi_cameo())
	label(col,"Super Cristal, ruletă, cufere")
	var crystal_row := row(col)
	button(crystal_row,"Cristal încărcat",func() -> void:
		close_panel()
		map.debug_crystal_pulse(true))
	button(crystal_row,"Activare cristal",func() -> void:
		if map.game.busy or not map.game.pending_spin().is_empty():
			return
		if map.game.charge_crystal():
			sync_map()
			close_panel()
			map.open_crystal())
	var prizes := row(col)
	for entry in [["Energie","energy_30"],["Lemn","chest_wood"],["Argint","chest_silver"],["Aur","chest_gold"]]:
		button(prizes,entry[0],func() -> void:
			if map.game.busy or not map.game.pending_spin().is_empty():
				return
			if map.game.force_prize(entry[1]) and map.game.charge_crystal():
				sync_map()
				close_panel()
				map.open_crystal())
	var opens := row(col)
	for kind in ["wood","silver","gold"]:
		button(opens,"Deschide " + {"wood":"lemn","silver":"argint","gold":"aur"}[kind],func() -> void:
			if map.game.busy or not map.game.pending_open().is_empty():
				return
			if int(map.game.state.chests[kind]) < 1:
				map.game.add_chests(kind,1)
			close_panel()
			sync_map()
			map.open_chest(kind))
	button(col,"Carte rară (cufăr de aur, rarități forțate)",func() -> void:
		if map.game.busy or not map.game.pending_open().is_empty():
			return
		map.game.force_rarity("rare")
		if int(map.game.state.chests.gold) < 1:
			map.game.add_chests("gold",1)
		close_panel()
		sync_map()
		map.open_chest("gold"))
	label(col,"Momentele WOW")
	button(col,"1 · Trezirea regatului",func() -> void:
		close_panel()
		map.awaken())
	button(col,"2 · Scufundarea în cristal (spre ruletă)",func() -> void:
		if map.game.busy or not map.game.pending_spin().is_empty():
			return
		if map.game.charge_crystal():
			sync_map()
			close_panel()
			map.open_crystal())
	button(col,"3 · Ceremonia cufărului de aur",func() -> void:
		if map.game.busy or not map.game.pending_open().is_empty():
			return
		if int(map.game.state.chests.gold) < 1:
			map.game.add_chests("gold",1)
		close_panel()
		sync_map()
		map.open_chest("gold")
		map.chest_screen.open_button.pressed.emit())

func _confirmed_reset() -> void:
	if pending_part.is_empty():
		result(map.game.reset_profile(true))
	else:
		var part := pending_part
		pending_part = ""
		result(map.game.reset_part(part,true))

func text_area(parent: Node, height: float) -> TextEdit:
	var item := TextEdit.new()
	item.editable = false
	item.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	item.custom_minimum_size.y = height
	item.add_theme_font_size_override("font_size",19)
	parent.add_child(item)
	return item

func _diagnostics(col: Node) -> void:
	button(col,"Salvează profilul DEBUG",func() -> void: result(map.game.save_manual()))
	button(col,"Încarcă profilul DEBUG",func() -> void:
		if map.game.busy:
			return
		var loaded := Profile.new()
		if loaded.state.is_empty():
			status.text = loaded.error
			return
		map.game = loaded
		result(true))
	button(col,"Snapshot DEBUG · salvează starea",func() -> void: result(map.game.checkpoint()))
	button(col,"Snapshot DEBUG · restaurează",func() -> void: result(map.game.restore_checkpoint()))
	button(col,"Exportă diagnostic JSON",func() -> void:
		var ok: bool = map.game.write_json("diagnostic.json",{"state":map.game.state,"simulation":last_simulation,
			"super_crystal_implemented":true,"engine":Engine.get_version_info(),"profile":"local_debug"})
		status.text = "Exportat în "+ProjectSettings.globalize_path(Profile.ROOT+"diagnostic.json") if ok else "Exportul a eșuat.")
	button(col,"Resetează tot profilul DEBUG…",func() -> void:
		pending_part = ""
		confirmation.title = "Resetare profil DEBUG"
		confirmation.dialog_text = "Resetezi resursele, nivelurile și poziția profilului local de dezvoltare?"
		confirmation.popup_centered())
	label(col,"Resetare selectivă (cu confirmare, numai profilul DEBUG)")
	reset_part_menu = OptionButton.new()
	for key: String in Profile.RESET_PARTS:
		reset_part_menu.add_item(Profile.RESET_PARTS[key])
	reset_part_menu.custom_minimum_size.y = 58
	reset_part_menu.add_theme_font_size_override("font_size",21)
	col.add_child(reset_part_menu)
	button(col,"Resetează partea aleasă…",func() -> void:
		pending_part = Profile.RESET_PARTS.keys()[reset_part_menu.selected]
		confirmation.title = "Resetare selectivă"
		confirmation.dialog_text = "Resetezi «%s» în profilul DEBUG? Restul rămâne neschimbat." % Profile.RESET_PARTS[pending_part]
		confirmation.popup_centered())
	label(col,"Istoricul ultimelor tranzacții")
	history_view = text_area(col,300)
	label(col,"Starea completă (JSON)")
	diagnostic = text_area(col,460)

func _simulations(col: Node) -> void:
	label(col,"Simulări izolate, aceleași zaruri și tranzacții. Compară nivelurile curente cu nivelul 0 folosind aceeași sămânță. Energia se reumple cu 100 numai la epuizare și este raportată separat.")
	for count in [100,1000,10000]:
		button(col,"Simulează %d aruncări" % count,start_simulation.bind(count))
	button(col,"Oprește simularea",func() -> void:
		if simulation != null:
			simulation.cancelled = true)
	sim_result = text_area(col,420)

func start_simulation(count: int) -> void:
	if simulation != null or map.game.busy:
		status.text = "O operație este deja în curs."
		return
	simulation = Simulation.new()
	status.text = "Simulare în curs…"
	last_simulation = await simulation.run(map.game.state.duplicate(true),count,get_tree())
	simulation = null
	sim_result.text = JSON.stringify(last_simulation,"  ")
	if is_instance_valid(travel_sim):
		travel_sim.text = sim_result.text
	status.text = "Simulare încheiată. Rezultatul poate fi exportat din Diagnostic."

func refresh_data() -> void:
	if active and is_instance_valid(crystal_status):
		var s: Dictionary = map.game.state
		crystal_status.text = "MAGIE %d/%d · prag %s · roți disponibile: %s · rotiri %d · scuturi %d · Moara +%d%%" % [Crystal.magic(s),Crystal.magic_cap(),
			Crystal.tier(s).name,", ".join(Crystal.available(s)) if Crystal.is_ready(s) else "niciuna",int(s.crystal_activations),int(s.get("shields",0)),map.game.mill_percent()]
		if not s.last_spin.is_empty():
			crystal_status.text += "\nUltima rotire #%d · %s · %s" % [int(s.last_spin.id),Crystal.describe(s.last_spin),"afișată" if s.last_spin.presented else "neafișată"]
		chest_status.text = "Lemn %d · Argint %d · Aur %d · Legendar %d · Bani %d" % [int(s.chests.wood),int(s.chests.silver),int(s.chests.gold),int(s.chests.get("legendary",0)),map.game.money_chest_count()]
		if not recovery_probe.is_empty():
			var probe: Dictionary = recovery_probe
			chest_status.text += "\nTest recuperare #%d · energie înainte %d, acum %d · cufere înainte %s" % [int(probe.receipt.id),int(probe.energy_before),int(s.energy),str(probe.chests_before)]
	if active and is_instance_valid(visual_status):
		visual_status.text = "FPS %d · efecte active %d · calitate %d · ambient %s · speciale %s · bloom %s" % [Engine.get_frames_per_second(),map.polish.active_effects(),
			map.polish.tier,"da" if map.polish.ambient_active() else "nu","da" if map.polish.special_active() else "nu","da" if map.polish.environment != null and map.polish.environment.glow_enabled else "nu"]
	if active and is_instance_valid(card_status):
		card_status.text = map.game.cards_summary()
		if not card_probe.is_empty():
			var copies_now := Cards.total_copies(map.game.state)
			card_status.text += "\nTest restart #%d · exemplare înainte %d, acum %d (așteptat +%d) · cufere argint înainte %d, acum %d" % [int(card_probe.receipt.id),
				int(card_probe.copies_before),copies_now,Cards.chest_size("silver"),int(card_probe.chests_before.silver),int(map.game.state.chests.silver)]
	if active and is_instance_valid(energy_status):
		_refresh_live()
		charge_value.value = Crystal.magic(map.game.state)
		spin_history_view.text = map.game.spin_history_text()
		history_view.text = map.game.history_text()
	if active and is_instance_valid(diagnostic):
		diagnostic.text = JSON.stringify(map.game.state,"  ")
	if active:
		for slot: int in building_labels:
			var g = map.game
			building_labels[slot].text = "Construit %d/%d · avarii %d · funcțional %d · bonus: %s%s" % [int(g.state.levels[slot]),g.max_level(slot),g.damage(slot),
				g.functional_level(slot),g.ECONOMY.bonus_text(g.building_id(slot),g.functional_level(slot)),
				"" if g.damage(slot) == 0 else " · reparare completă %d monede" % g.repair_price(slot)]
		for key: String in balance_labels:
			balance_labels[key].text = "Sold actual: %d" % (int(map.game.state.get("shields",0)) if key == "shields" else int(map.game.state.wallet.get(key,0)))
		_refresh_raids()
		status.text = "DEBUG · căsuța %d · energie %d · niveluri %s" % [map.game.state.board_position_index,map.game.state.energy,str(map.game.state.levels)]

## Energy and event read-outs, refreshed twice a second while the panel is open.
func _refresh_live() -> void:
	var info: Dictionary = map.game.regen_info()
	var next_text := "suspendată (energie ≥ %d)" % Energy.capacity() if int(info.to_next) < 0 else "+1 în %s" % map.event_screen.time_text(int(info.to_next))
	energy_status.text = "Energie %d/%d · regenerare %s · %s · plin în %s · ceas simulat %+d s" % [info.energy,Energy.capacity(),
		"ACTIVĂ" if info.enabled else "OPRITĂ",next_text,map.event_screen.time_text(int(info.to_full)),int(info.skew)]
	var ev: Dictionary = map.game.state.event
	var now: int = map.game.clock()
	if ev.is_empty():
		event_status.text = "Niciun eveniment activ. Arhivă: %d." % map.game.state.event_history.size()
	else:
		var def := Events.definition(str(ev.id))
		var upcoming := Events.next_milestone(ev)
		event_status.text = "%s · %s · puncte %d · timp rămas %s · revendicate %s · următorul prag %s · Moara +%d%%" % [def.name,Events.status(ev,now),
			int(ev.points),map.event_screen.time_text(Events.remaining(ev,now)),str(ev.claimed),
			"—" if upcoming.is_empty() else str(int(upcoming.points)),map.game.mill_percent()]

func _process(delta: float) -> void:
	if not active or not cover.visible or not is_instance_valid(energy_status):
		return
	live_age += delta
	if live_age >= 0.5:
		live_age = 0.0
		_refresh_live()

func _exit_tree() -> void:
	if simulation != null:
		simulation.cancelled = true


# ---- Etapa 4.7: attacks, heists and fictional villages ------------------------------------------
# Every test uses the real transactions on the DEBUG profile. Forced results exist only here.

func _raids(col: Node) -> void:
	label(col,"ATAC (Pongo, din Etapa 4.7.4: ciocanul uriaș) și JAF (Pufi, din 4.7.3: castelul și slotul cu trei tamburi) pe sate FICTIVE locale. Rezultatele forțate există numai în profilul DEBUG; în Release panoul nu există.")
	raid_status = label(col,"")
	raid_status.add_theme_color_override("font_color",Color("#b7f5e8"))
	label(col,"Multiplicator pentru testele de mai jos")
	var mult := flow(col)
	for m in [1,2,5,10]:
		button(mult,"x%d" % m,func() -> void:
			raid_multiplier = m
			confirm(true,"Multiplicator teste: x%d." % m))
	label(col,"Aterizare reală (zaruri + animație completă)")
	var land := flow(col)
	button(land,"Aterizare pe ATAC",func() -> void:
		map.hud.select_multiplier(raid_multiplier)
		land_on_kind("attack"))
	button(land,"Aterizare pe JAF",func() -> void:
		map.hud.select_multiplier(raid_multiplier)
		land_on_kind("heist"))
	var instant := flow(col)
	button(instant,"ATAC instant",func() -> void: _raid_open("attack"))
	button(instant,"JAF instant",func() -> void: _raid_open("heist"))
	label(col,"Sate fictive")
	var villages := flow(col)
	raid_village_menu = OptionButton.new()
	raid_village_menu.custom_minimum_size = Vector2(260,52)
	raid_village_menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	raid_village_menu.clip_text = true
	villages.add_child(raid_village_menu)
	button(villages,"Creează satele",func() -> void:
		result(map.game.ensure_villages_now(),"%d sate fictive în profilul DEBUG." % map.game.state.get("villages",[]).size()))
	button(villages,"Alege satul",func() -> void:
		var id := _raid_village_id()
		result(map.game.choose_village(id),"Acțiunea în așteptare țintește acum %s." % id))
	var edit := flow(col)
	chip_label(edit,"Scuturi")
	raid_shields = number(edit,3,0)
	button(edit,"Setează",func() -> void: result(map.game.set_village(_raid_village_id(),"shields",int(raid_shields.value)),"Scuturi sat: %d." % int(raid_shields.value)))
	chip_label(edit,"Monede")
	raid_coins = number(edit,100000,5000)
	button(edit,"Setează",func() -> void: result(map.game.set_village(_raid_village_id(),"coins",int(raid_coins.value)),"Monede sat: %d." % int(raid_coins.value)))
	var hurt := flow(col)
	raid_slot = OptionButton.new()
	for slot in range(6):
		raid_slot.add_item(str(map.game.cfg.buildings.positions[slot].building))
	hurt.add_child(raid_slot)
	raid_damage = number(hurt,2,0)
	button(hurt,"Setează avarii",func() -> void:
		result(map.game.set_village(_raid_village_id(),"damage",int(raid_damage.value),raid_slot.selected),"Avarii sat: %d." % int(raid_damage.value)))
	label(col,"Rezultat de jaf forțat (numai DEBUG) · tamburii slotului")
	var force := flow(col)
	for item in [["Aleator",""],["3 lingouri (JACKPOT)","jackpot"],["3 saci","big"],["3 monede","medium"],["Două la fel","small"],["Toate diferite","none"]]:
		button(force,item[0],func() -> void: result(map.game.force_heist(item[1]),"Jaf forțat: %s." % (item[0])))
	label(col,"JAF cu Pufi · faze direct (pregătește un jaf real x multiplicatorul de mai sus)")
	var phases := flow(col)
	for item in [["Alegerea satului","selection"],["Plecarea lui Pufi","departure"],["Satul advers + intrarea","approach"],
			["Interiorul (slot)","slot"],["Ieșirea și întoarcerea","exit"]]:
		button(phases,item[0],_heist_phase.bind(item[1]))
	button(phases,"Închidere după tragere + reluare",_heist_restart_after_pull)
	label(col,"ATAC cu Pongo · faze direct (pregătește un atac real x multiplicatorul de mai sus, pe primul sat oferit)")
	var pongo_row := flow(col)
	for item in [["Patrula lui Pongo","patrol"],["Alegerea adversarului","picker"],["Satul adversarului","village"],["Selecția clădirii","select"],
			["Atac reușit","hit"],["Atac blocat de scut","blocked"],["Reacția de amețeală","dizzy"],["Atac asupra Minei","mine"],
			["Clădire cu 2 avarii","two"],["Întoarcerea în sat","back"],["Continuă jocul","play"]]:
		button(pongo_row,item[0],_pongo_phase.bind(item[1]))
	label(col,"Teste instant pe tranzacțiile reale (fără animație)")
	var tests := [["Atac blocat",_test_attack.bind("blocked")],["Atac reușit",_test_attack.bind("damaged")],
		["Mina protejată",_test_mine.bind(false)],["Mina deblocată",_test_mine.bind(true)],["Clădire cu 2 avarii",_test_two_damages],
		["Atac x10",_test_attack_x10],["Jaf mic",_test_heist.bind("small",-1)],["Jaf mare",_test_heist.bind("big",-1)],
		["Jaf jackpot",_test_heist.bind("jackpot",-1)],["Victimă fără destule monede",_test_heist.bind("big",300)],
		["Bonus Han · toate nivelurile",_test_inn],["Repetă aceeași acțiune",_test_repeat],["Repornire în timpul acțiunii",_test_restart],
		["Întrerupe animația",_test_interrupt],["Anulează acțiunea (DEBUG)",func() -> void: result(map.game.cancel_action(),"Acțiunea în așteptare a fost anulată, fără recompensă.")],
		["Distribuție 10 000 jafuri",_test_distribution]]
	var line := flow(col)
	for item: Array in tests:
		button(line,item[0],item[1])
	label(col,"Jurnalul satului (cel mai nou primul). [TEST] = atac de test din «Clădiri» asupra satului tău; [SAT FICTIV] = acțiunile tale.")
	raid_log = text_area(col,260)


## A one-line caption inside a flowing row (no autowrap, so it never collapses to one letter wide).
func chip_label(parent: Node, text: String) -> Label:
	var item := label(parent,text)
	item.autowrap_mode = TextServer.AUTOWRAP_OFF
	item.size_flags_horizontal = Control.SIZE_FILL
	item.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return item


## A row that wraps its buttons onto new lines on narrow screens (Etapa 4.7 page).
func flow(parent: Node) -> HFlowContainer:
	var item := HFlowContainer.new()
	item.add_theme_constant_override("h_separation",8)
	item.add_theme_constant_override("v_separation",8)
	item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(item)
	return item


func _raid_village_id() -> String:
	var list: Array = map.game.state.get("villages",[])
	if list.is_empty():
		map.game.ensure_villages_now()
		list = map.game.state.villages
	var index := clampi(raid_village_menu.selected,0,list.size() - 1)
	return str(list[index].id)


func _refresh_raids() -> void:
	if not is_instance_valid(raid_status):
		return
	var g = map.game
	var pending: Dictionary = g.pending_action()
	var text := "Acțiune în așteptare: %s" % ("niciuna" if pending.is_empty() else "%s #%d · x%d · %s" % [pending.kind,int(pending.id),int(pending.multiplier),str(g.action_village().get("name",""))])
	var done: Dictionary = g.state.get("last_action",{})
	if not done.is_empty():
		text += "\nUltima: #%d %s · %s · %s · +%d monede (Han +%d) · %s" % [int(done.id),done.kind,str(done.village_name),str(done.result),int(done.total),int(done.inn_bonus),"afișată" if done.presented else "NEAFIȘATĂ"]
	text += "\nJaf forțat: %s · multiplicator teste x%d" % [g.forced_heist if not g.forced_heist.is_empty() else "aleator",raid_multiplier]
	raid_status.text = text
	var list: Array = g.state.get("villages",[])
	if raid_village_menu.item_count != list.size() or (list.size() > 0 and raid_village_menu.get_item_text(0).get_slice(" ·",0) != str(list[0].name)):
		var keep := raid_village_menu.selected
		raid_village_menu.clear()
		for v: Dictionary in list:
			raid_village_menu.add_item("%s · scuturi %d · monede %d" % [v.name,int(v.shields),int(v.coins)])
		if keep >= 0 and keep < list.size():
			raid_village_menu.select(keep)
	else:
		for i in range(list.size()):
			raid_village_menu.set_item_text(i,"%s · scuturi %d · monede %d" % [list[i].name,int(list[i].shields),int(list[i].coins)])
	raid_log.text = g.raid_log_text()


## Prepares a pending action of `kind` (one real roll on its tile), with no animation.
func _raid_prepare(kind: String) -> bool:
	var g = map.game
	if g.busy or map.raid_active():
		confirm(false,"Așteaptă terminarea animației sau închide satul advers.")
		return false
	if not g.pending_action().is_empty():
		g.cancel_action()
	if g.prepare_action(kind,raid_multiplier).is_empty():
		confirm(false,"Pregătire refuzată: %s" % g.last_refusal)
		return false
	return true


## Etapa 4.7.4: Pongo's attack, step by step on the DEBUG profile. Each button prepares a REAL attack (one
## roll on its tile, saved), sets the first offered village as the test needs it and goes to `step`.
func _pongo_phase(step: String) -> void:
	var g = map.game
	match step:
		"patrol":
			var d: Dictionary = map.patrol.debug_state()
			confirm(true,"Pongo: %s (%s) la (%.1f, %.1f) · %d celule accesibile · %d locuri de privit clădirile · %s" % [str(d.state),str(map.patrol.pongo.action),
				float(d.position.x),float(d.position.z),int(d.reachable),map.patrol.building_spots.size(),"împrumutat atacului" if map.patrol.is_suspended() else "se plimbă"])
			return
		"back":
			if map.raid_stage.active or map.attack_flow.active():
				map._raid_later()
				confirm(true,"Înapoi în satul tău: Pongo reia plimbarea, camera revine, acțiunea rămâne salvată.")
			else:
				confirm(false,"Nu e deschis niciun sat advers.")
			return
		"play":
			close_panel()
			return
	if not _raid_prepare("attack"):
		return
	var id := str(g.action_candidates()[0].id)
	if step == "picker":
		sync_map()
		close_panel()
		map.open_raid()
		return
	g.choose_action_village(id)
	var slot := 0
	match step:
		"hit", "village", "select":
			g.set_village(id,"shields",0)
			slot = int(g.action_targets(g.action_village(),"attack")[0])
		"blocked", "dizzy":
			g.set_village(id,"shields",2)
			slot = int(g.action_targets(g.action_village(),"attack")[0])
		"mine":
			g.set_village(id,"shields",0)
			slot = g.building_slot("left_top")
			g.set_village(id,"level",1,slot)
			for other in range(6):
				if other != slot:
					g.set_village(id,"level",maxi(1,int(g.action_village().levels[other])),other)
					g.set_village(id,"damage",1,other)
			g.set_village(id,"damage",0,slot)
		"two":
			g.set_village(id,"shields",0)
			slot = int(g.action_targets(g.action_village(),"attack")[0])
			g.set_village(id,"damage",1,slot)
	sync_map()
	close_panel()
	map.open_raid()
	if step == "village":
		return
	map.raid_screen.choose(slot)
	if step != "select":
		map.raid_screen._confirm()


## Etapa 4.7.3: prepares a real heist and starts Pufi's sequence directly at `step`.
func _heist_phase(step: String) -> void:
	if not _raid_prepare("heist"):
		return
	sync_map()
	close_panel()
	if not map.heist.debug_start(step):
		confirm(false,"Faza nu a putut porni: %s" % map.game.last_refusal)


## The result is saved by the pull; the app "closes" before the reels stop; the restart shows the
## same result and pays it once.
func _heist_restart_after_pull() -> void:
	if not _raid_prepare("heist"):
		return
	var g = map.game
	g.choose_heist_village(str(g.heist_candidates()[0].id))
	var spin: Dictionary = g.spin_heist()
	if spin.is_empty():
		confirm(false,"Tragerea nu a putut fi salvată.")
		return
	var copy = load("res://scripts/developer/dev_profile.gd").new()
	var same: bool = copy.pending_action().get("spin",{}) == g.pending_action().get("spin",{})
	confirm(same,"Tragerea salvată (%s: %s) se regăsește identic după repornire; reluarea o arată și o plătește o dată." % [str(spin.outcome),", ".join(spin.reels)])
	sync_map()
	close_panel()
	map._recover_raid()


func _raid_open(kind: String) -> void:
	if not _raid_prepare(kind):
		return
	sync_map()
	close_panel()
	map.open_raid()


## Runs one real resolve on the pending village after `setup` changes it. Returns the receipt.
func _raid_run(kind: String, setup: Callable, slot := -1) -> Dictionary:
	if not _raid_prepare(kind):
		return {}
	var g = map.game
	var id := str(g.pending_action().village_id)
	setup.call(id)
	var village: Dictionary = g.action_village()
	if slot < 0:
		var targets: PackedInt32Array = g.action_targets(village,kind)
		if targets.is_empty():
			confirm(false,"Nicio clădire eligibilă în satul pregătit.")
			return {}
		slot = targets[0]
	var receipt: Dictionary = g.resolve_action(slot)
	if not receipt.is_empty():
		g.acknowledge_action(int(receipt.id))
	sync_map()
	return receipt


func _test_attack(expected: String) -> void:
	var g = map.game
	var receipt := _raid_run("attack",func(id: String) -> void:
		g.set_village(id,"shields",1 if expected == "blocked" else 0))
	if receipt.is_empty():
		return
	var ok: bool = str(receipt.result) == expected and int(receipt.coins) == Raids.attack_coins(expected == "blocked",raid_multiplier)
	confirm(ok,"%s · %s · scuturi %d → %d · avarii %d → %d · +%d (+%d Han)." % ["ATAC BLOCAT" if expected == "blocked" else "ATAC REUȘIT",str(receipt.building),
		int(receipt.shields_before),int(receipt.shields_after),int(receipt.damage_before),int(receipt.damage_after),int(receipt.coins),int(receipt.inn_bonus)])


func _test_mine(unlocked: bool) -> void:
	var g = map.game
	if not _raid_prepare("attack"):
		return
	var id := str(g.pending_action().village_id)
	g.set_village(id,"shields",0)
	g.set_village(id,"level",1,0)
	for slot in range(1,6):
		g.set_village(id,"level",maxi(1,int(g.action_village().levels[slot])),slot)
		g.set_village(id,"damage",1 if unlocked else 0,slot)
	g.set_village(id,"damage",0,0)
	var before: Dictionary = g.state.duplicate(true)
	var receipt: Dictionary = g.resolve_action(0)
	if unlocked:
		var ok := not receipt.is_empty() and str(receipt.result) == "damaged" and int(receipt.damage_after) == 1
		if ok:
			g.acknowledge_action(int(receipt.id))
		confirm(ok,"Mina deblocată (toate cele 5 au avarii): atacul reușește, avaria Minei 0 → 1. Fără cristale din atac.")
	else:
		confirm(receipt.is_empty() and g.state == before,"Mina protejată: refuz «%s», nimic consumat." % g.last_refusal)
	sync_map()


func _test_two_damages() -> void:
	var g = map.game
	if not _raid_prepare("attack"):
		return
	var id := str(g.pending_action().village_id)
	g.set_village(id,"shields",2)
	g.set_village(id,"level",3,2)
	g.set_village(id,"damage",2,2)
	var before: Dictionary = g.state.duplicate(true)
	var receipt: Dictionary = g.resolve_action(2)
	confirm(receipt.is_empty() and g.state == before and int(g.action_village().shields) == 2,"Clădire cu 2 avarii: refuz «%s»; scutul NU s-a consumat." % g.last_refusal)
	sync_map()


func _test_attack_x10() -> void:
	var keep := raid_multiplier
	raid_multiplier = 10
	_test_attack("damaged")
	raid_multiplier = keep


func _test_heist(outcome: String, coins: int) -> void:
	var g = map.game
	var keep: String = g.forced_heist
	g.force_heist(outcome)
	var receipt := _raid_run("heist",func(id: String) -> void:
		if coins >= 0:
			g.set_village(id,"coins",coins))
	g.force_heist(keep)
	if receipt.is_empty():
		return
	var base := Raids.heist_coins(outcome,raid_multiplier)
	var ok: bool = str(receipt.result) == outcome and int(receipt.stolen) == mini(base,int(receipt.victim_coins_before)) and int(receipt.total) == int(receipt.stolen) + int(receipt.inn_bonus)
	confirm(ok,"Jaf %s x%d: furate %d (din %d posibile; satul avea %d) · Bonus Han %d · TOTAL %d." % [outcome,raid_multiplier,int(receipt.stolen),base,
		int(receipt.victim_coins_before),int(receipt.inn_bonus),int(receipt.total)])


func _test_inn() -> void:
	var lines := PackedStringArray()
	for level in range(6):
		lines.append("Han %d (+%d%%): atac reușit 350 → %d · jaf mare 600 → %d (victima pierde 600)" % [level,ECONOMY.inn_percent(level),
			350 + Raids.inn_bonus(350,level),600 + Raids.inn_bonus(600,level)])
	lines.append("Exemplu: atac reușit x5 cu Han 5 → 1750 + %d = %d" % [Raids.inn_bonus(1750,5),1750 + Raids.inn_bonus(1750,5)])
	raid_log.text = "\n".join(lines)
	confirm(Raids.inn_bonus(1750,5) == 875,"Bonus Han calculat pentru nivelurile 0–5 (vezi jurnalul de mai jos).")


func _test_repeat() -> void:
	var g = map.game
	var receipt := _raid_run("attack",func(_id: String) -> void: pass)
	if receipt.is_empty():
		return
	var before: Dictionary = g.state.duplicate(true)
	var again: Dictionary = g.resolve_action(int(receipt.slot))
	confirm(again.is_empty() and g.state == before,"A doua rezolvare a aceleiași acțiuni este refuzată; monedele nu se dublează.")


func _test_restart() -> void:
	var g = map.game
	if not _raid_prepare("heist"):
		return
	var pending: Dictionary = g.pending_action().duplicate(true)
	var reopened = Profile.new()
	var same_pending: bool = reopened.pending_action() == pending
	# The reopened game refuses a new roll while the action waits (nothing is written).
	var no_roll: bool = reopened.roll().is_empty()
	var receipt: Dictionary = g.resolve_action(g.action_targets(g.action_village(),"heist")[0])
	reopened = Profile.new()
	var same_receipt: bool = not receipt.is_empty() and reopened.unpresented_action() == receipt and int(reopened.state.wallet.coins) == int(g.state.wallet.coins)
	sync_map()
	confirm(same_pending and same_receipt and no_roll,"Repornire: acțiunea în așteptare se redeschide identic (fără aruncare nouă); după rezultat, chitanța și monedele se păstrează și se afișează la pornire.")


func _test_interrupt() -> void:
	if not _raid_prepare("attack"):
		return
	map.game.choose_action_village(str(map.game.action_candidates()[0].id))
	sync_map()
	close_panel()
	map.open_raid()
	var g = map.game
	var slot: int = g.action_targets(g.action_village(),"attack")[0]
	map.raid_screen.choose(slot)
	map.raid_screen._confirm()
	get_tree().create_timer(0.6).timeout.connect(func() -> void:
		if map.raid_active():
			map.raid_stage.skip())


func _test_distribution() -> void:
	var seen: Dictionary = map.game.simulate_heists(10000,47)
	var lines := PackedStringArray()
	for item: Dictionary in Raids.heist_outcomes():
		lines.append("%s: %d (%.1f%%, configurat %d%%)" % [item.id,int(seen[item.id]),float(seen[item.id])/100.0,int(item.weight)])
	raid_log.text = "\n".join(lines)
	confirm(true,"10 000 de extrageri reale de jaf (sămânță 47), nimic salvat.")
