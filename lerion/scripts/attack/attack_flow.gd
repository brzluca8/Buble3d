extends Node
## Etapa 4.7.4 · the first steps of Pongo's attack, before the opposing village opens: the window with the
## three fictional villages saved with the attack ("ALEGE SATUL PE CARE VREI SĂ-L ATACI": name, avatar,
## level, castle, shields, ATACĂ) and the transition to the chosen village (a short fade). The choice is a
## save transaction (choose_action_village); the window and the fade only present it.
signal chosen_village
signal later

const Picker := preload("res://scripts/heist/heist_target_picker.gd")

var map: Node
var game: RefCounted
var picker: Picker
var fade_layer := CanvasLayer.new()
var fade := ColorRect.new()
var running := false
var speed := 1.0


func setup(board: Node) -> void:
	map = board
	game = board.game
	picker = Picker.new()
	picker.name = "AlegeSatulDeAtacat"
	picker.shield_max = int(board.Raids.village_rules().shields_max)
	add_child(picker)
	picker.chosen.connect(_on_chosen)
	picker.later.connect(_on_later)
	fade_layer.layer = 60
	add_child(fade_layer)
	fade.color = Color("#1b0f2e")
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade.modulate.a = 0.0
	fade.visible = false
	fade_layer.add_child(fade)


## True while the window is open or the transition runs.
func active() -> bool:
	return picker.visible or running


func begin() -> void:
	var pending: Dictionary = game.pending_action()
	if pending.is_empty() or str(pending.kind) != "attack":
		return
	picker.open(game.action_candidates(),int(pending.multiplier),"attack")


func close() -> void:
	picker.close()
	fade.visible = false
	running = false


func _on_chosen(id: String) -> void:
	if not game.choose_action_village(id):
		map.message.text = game.last_refusal if not game.last_refusal.is_empty() else "Nu s-a putut salva alegerea."
		picker.open(game.action_candidates(),int(game.pending_action().get("multiplier",1)),"attack")
		return
	picker.close()
	transition(func() -> void: chosen_village.emit())


func _on_later() -> void:
	picker.close()
	later.emit()


## Fade out, run `middle` (the village opens behind the dark), fade in.
func transition(middle: Callable, tint := Color("#1b0f2e")) -> void:
	running = true
	fade.color = tint
	fade.visible = true
	var s := maxf(speed,0.1)
	var t := create_tween()
	t.tween_property(fade,"modulate:a",1.0,0.3/s)
	t.tween_callback(middle)
	t.tween_property(fade,"modulate:a",0.0,0.4/s)
	t.tween_callback(func() -> void:
		fade.visible = false
		running = false)
