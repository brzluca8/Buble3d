extends CanvasLayer
## Etapa 4.7.3 · "ALEGE SATUL PE CARE VREI SĂ-L JEFUIEȘTI": the three fictional villages saved with the
## heist, each with a name, an emblem (avatar), its level, a small castle in its colours, what is left
## in its treasury, and a JEFUIEȘTE button. Clearly marked as fictional villages (no real players).
## Ready for real friends later: an entry with kind "real" would show its own badge.
signal chosen(village_id: String)
signal later

const BANNERS := [Color("#ffd35a"), Color("#ff9f6a"), Color("#7fd6ff"), Color("#c49cff"), Color("#8fe39a"), Color("#ff8fae")]

var dim := ColorRect.new()
var panel := PanelContainer.new()
var list := VBoxContainer.new()
var title := Label.new()
var cards: Array[Control] = []
var buttons: Array[Button] = []
var multiplier := 1
## "heist" (Pufi, treasury) or "attack" (Etapa 4.7.4, Pongo: shields and buildings that can be hit).
var mode := "heist"
var note: Label
var shield_max := 3


func _ready() -> void:
	layer = 45
	visible = false
	dim.color = Color(0.06,0.03,0.12,0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.13,0.09,0.22,0.97)
	box.border_color = Color("#f2c14e")
	box.set_border_width_all(4)
	box.set_corner_radius_all(28)
	box.content_margin_left = 22
	box.content_margin_right = 22
	box.content_margin_top = 20
	box.content_margin_bottom = 20
	box.shadow_size = 14
	box.shadow_color = Color(0,0,0,0.4)
	panel.add_theme_stylebox_override("panel",box)
	add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation",14)
	panel.add_child(col)
	title.text = "ALEGE SATUL PE CARE VREI SĂ-L JEFUIEȘTI"
	title.add_theme_font_size_override("font_size",34)
	title.add_theme_color_override("font_color",Color("#ffe39a"))
	title.add_theme_color_override("font_outline_color",Color("#2a1430"))
	title.add_theme_constant_override("outline_size",8)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(title)
	note = Label.new()
	note.text = "Sate fictive ale jocului · Pufi intră în castel și trage de maneta comorilor"
	note.add_theme_font_size_override("font_size",22)
	note.add_theme_color_override("font_color",Color("#cdbfe8"))
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(note)
	list.add_theme_constant_override("separation",12)
	col.add_child(list)
	var wait := Button.new()
	wait.text = "Mai târziu"
	wait.custom_minimum_size = Vector2(0,64)
	wait.add_theme_font_size_override("font_size",26)
	wait.pressed.connect(func() -> void: later.emit())
	col.add_child(wait)
	get_viewport().size_changed.connect(_fit)


func _fit() -> void:
	var screen := get_viewport().get_visible_rect().size
	var width := minf(screen.x - 32.0,640.0)
	panel.custom_minimum_size = Vector2(width,0)
	panel.size = Vector2(width,0)
	panel.reset_size()
	panel.position = Vector2((screen.x - panel.size.x)*0.5,maxf(24.0,(screen.y - panel.size.y)*0.5))


## Shows the offered villages. `villages`: dictionaries from the save (fictional or, later, real).
func open(villages: Array, mult: int, kind := "heist") -> void:
	multiplier = mult
	mode = kind
	if mode == "attack":
		title.text = "ALEGE SATUL PE CARE VREI SĂ-L ATACI"
		note.text = "Sate fictive ale jocului · Pongo intră în sat cu ciocanul uriaș"
	else:
		title.text = "ALEGE SATUL PE CARE VREI SĂ-L JEFUIEȘTI"
		note.text = "Sate fictive ale jocului · Pufi intră în castel și trage de maneta comorilor"
	for child in list.get_children():
		child.queue_free()
	cards.clear()
	buttons.clear()
	for village: Dictionary in villages:
		_card(village)
	visible = true
	_fit.call_deferred()


func close() -> void:
	visible = false


func _card(village: Dictionary) -> void:
	var tint := int(village.get("tint",0)) % BANNERS.size()
	var card := PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.2,0.15,0.32,1.0)
	box.border_color = BANNERS[tint].darkened(0.1)
	box.set_border_width_all(3)
	box.set_corner_radius_all(20)
	box.content_margin_left = 14
	box.content_margin_right = 14
	box.content_margin_top = 12
	box.content_margin_bottom = 12
	card.add_theme_stylebox_override("panel",box)
	list.add_child(card)
	cards.append(card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",14)
	card.add_child(row)
	var art := Emblem.new()
	art.tint = BANNERS[tint]
	# The emblem carries the village's initial (the name after "Satul / Valea / ..." when there is one).
	var words := str(village.get("name","?")).split(" ")
	art.glyph = words[-1].substr(0,1).to_upper() if words.size() > 0 else "?"
	art.custom_minimum_size = Vector2(150,118)
	row.add_child(art)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation",2)
	row.add_child(info)
	var name_label := Label.new()
	name_label.text = str(village.get("name","?"))
	name_label.add_theme_font_size_override("font_size",30)
	name_label.add_theme_color_override("font_color",Color("#fff4dc"))
	name_label.clip_text = true
	info.add_child(name_label)
	var level := 0
	for l: Variant in village.get("levels",[]):
		level += int(l)
	var badge := "Sat fictiv" if str(village.get("kind","fictional")) == "fictional" else "Prieten"
	var meta := Label.new()
	meta.text = "%s · nivel %d" % [badge,level]
	meta.add_theme_font_size_override("font_size",24)
	meta.add_theme_color_override("font_color",Color("#cdbfe8"))
	info.add_child(meta)
	var treasury := Label.new()
	if mode == "attack":
		var marks := ""
		var shields := int(village.get("shields",0))
		for i in range(shield_max):
			marks += "◆" if i < shields else "◇"
		treasury.text = "Scuturi %s %d/%d" % [marks,shields,shield_max]
	else:
		treasury.text = "Vistierie: %d monede" % int(village.get("coins",0))
	treasury.add_theme_font_size_override("font_size",24)
	treasury.add_theme_color_override("font_color",Color("#ffd35a"))
	info.add_child(treasury)
	var go := Button.new()
	go.text = "ATACĂ" if mode == "attack" else "JEFUIEȘTE"
	go.custom_minimum_size = Vector2(170,72)
	go.add_theme_font_size_override("font_size",26)
	var green := StyleBoxFlat.new()
	green.bg_color = Color("#5cc23a")
	green.border_color = Color("#2f7a1e")
	green.set_border_width_all(4)
	green.set_corner_radius_all(22)
	for state_name in ["normal","hover","pressed","focus"]:
		go.add_theme_stylebox_override(state_name,green)
	go.add_theme_color_override("font_color",Color.WHITE)
	go.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var id := str(village.get("id",""))
	go.pressed.connect(func() -> void:
		for b in buttons:
			b.disabled = true
		chosen.emit(id))
	row.add_child(go)
	buttons.append(go)


## Avatar of a village: a round emblem with its sign, and its castle in its banner colour.
class Emblem extends Control:
	var tint := Color.WHITE
	var glyph := "★"

	func _draw() -> void:
		var h := size.y
		# Emblem (avatar)
		var c := Vector2(h*0.36,h*0.36)
		draw_circle(c,h*0.34,tint.darkened(0.45))
		draw_circle(c,h*0.3,tint)
		var font := get_theme_default_font()
		draw_string(font,c + Vector2(-h*0.2,h*0.12),glyph,HORIZONTAL_ALIGNMENT_CENTER,h*0.4,int(h*0.32))
		# Castle thumbnail in the village colours
		var base := Vector2(h*0.62,h*0.98)
		var wall := Color("#e8c48a")
		var roof := Color("#3f63c8").lerp(tint,0.35)
		draw_rect(Rect2(base + Vector2(0,-h*0.34),Vector2(h*0.62,h*0.34)),wall)
		for t: float in [0.0,0.42]:
			var x := base.x + h*t
			draw_rect(Rect2(Vector2(x,base.y - h*0.5),Vector2(h*0.2,h*0.5)),wall.darkened(0.08))
			draw_colored_polygon(PackedVector2Array([Vector2(x - h*0.03,base.y - h*0.5),Vector2(x + h*0.23,base.y - h*0.5),Vector2(x + h*0.1,base.y - h*0.72)]),roof)
		draw_rect(Rect2(Vector2(base.x + h*0.24,base.y - h*0.17),Vector2(h*0.14,h*0.17)),Color("#7a3b1f"))
		draw_line(Vector2(base.x + h*0.1,base.y - h*0.72),Vector2(base.x + h*0.1,base.y - h*0.86),Color("#6b4a2a"),2.0)
		draw_rect(Rect2(Vector2(base.x + h*0.1,base.y - h*0.86),Vector2(h*0.12,h*0.07)),tint)
