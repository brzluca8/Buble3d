extends RefCounted
## Device preferences live outside the player's economy and journal.
var music := true
var sfx := true
var reduced := false
var quality := 1
## Camera movement: 0 full cinematic, 1 gentle, 2 fixed.
var camera_motion := 0
## Etapa 4.4: last roll multiplier chosen by the player (x1 by default). A UI choice only:
## the multiplier actually used is stored in each roll receipt.
var multiplier := 1
var path := "user://lerion_presentation.cfg"

func read() -> void:
	var config := ConfigFile.new()
	if config.load(path) == OK:
		music = config.get_value("audio","music",true) == true
		sfx = config.get_value("audio","sfx",true) == true
		reduced = config.get_value("screen","reduced",false) == true
		var tier: Variant = config.get_value("screen","quality",1)
		quality = clampi(tier,0,2) if tier is int else 1
		var motion: Variant = config.get_value("screen","camera_motion",0)
		camera_motion = clampi(motion,0,2) if motion is int else 0
		var chosen: Variant = config.get_value("play","multiplier",1)
		multiplier = chosen if chosen is int and preload("res://assets/board/rules.tres").valid_multiplier(chosen) else 1

func write() -> Error:
	var config := ConfigFile.new()
	config.set_value("audio","music",music)
	config.set_value("audio","sfx",sfx)
	config.set_value("screen","reduced",reduced)
	config.set_value("screen","quality",quality)
	config.set_value("screen","camera_motion",camera_motion)
	config.set_value("play","multiplier",multiplier)
	return config.save(path)
