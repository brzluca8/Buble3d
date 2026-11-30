extends Node
## Etapa 4.7.4 · Pongo's attack on the chosen building, from the saved receipt (never decides anything):
##   RUN        Pongo comes running into the frame from the front of the village, straight at the building
##   BRAKE      a skid and a puff of dust
##   EQUIP      the giant hammer appears in both hands
##   ANTICIPATE down a little, up and back above the head, a trembling hold
##   SMASH      the violent blow (hit-stop at the contact)
## then, from the receipt:
##   "damaged"  the building shakes, a big cartoon dust cloud, planks / stones / tiles and a few tools fly
##              out, light and ring, camera shake, the saved damage appears; Pongo straightens up, puts the
##              hammer away and cheers
##   "blocked"  a blue shield appears at the contact, the hammer bounces back and hits Pongo's snout, he is
##              thrown back, sits down dazed with stars circling his head, then gets up; the building
##              is untouched and the shield breaks (one shield spent, as saved)
## Pongo is the one instance lent by the village patrol. Speed (x1 / x2) multiplies every clock; skip
## runs the same sequence in a few milliseconds (so the end state is exactly the played one).
signal impact(receipt: Dictionary)
signal finished(receipt: Dictionary)

const Effects := preload("res://scripts/attack/attack_effects.gd")
const RUN_SPEED := 3.6
const START_DISTANCE := 10.0

var stage: Node3D
var map: Node3D
var pongo: Node3D
var effects: Node3D
var camera: Camera3D
var village: Node3D
var polish: Node
var receipt := {}
var phase := "idle"
var speed := 1.0
var reduced := false
var slot := 0
var base := Vector3.ZERO
var toward := Vector3.BACK
var contact := Vector3.ZERO
var yaw := 0.0
var box := AABB()
var route: Array[Vector3] = []
var route_length := 1.0
var route_at := 0.0
var shake := 0.0
var shake_age := 0.0
var shake_clock := 0.0
var dizzy_left := 0.0
var shake_model: Node3D
var model_rest := Vector3.ZERO
var model_scale := Vector3.ONE
var squash_age := -1.0
var done := false
var camera_hold := 0.0
var landed := false
var damage_in := -1.0


func setup(owner_stage: Node3D, character: Node3D, fx: Node3D) -> void:
	stage = owner_stage
	map = stage.map
	village = stage.village
	polish = stage.polish
	camera = stage.camera
	pongo = character
	effects = fx
	if not pongo.event.is_connected(_on_event):
		pongo.event.connect(_on_event)
		pongo.action_finished.connect(_on_action)


func active() -> bool:
	return phase != "idle" and not done


## ---- Start ---------------------------------------------------------------------------------------------------------

func start(confirmed: Dictionary, quick := false) -> void:
	receipt = confirmed
	reduced = quick
	slot = int(receipt.slot)
	done = false
	landed = false
	var model: Node3D = village.models[slot]
	shake_model = model
	model_rest = stage.rest_positions[slot]
	model_scale = model.scale
	base = model.global_position
	box = _bounds(model)
	var side := signf(base.x) if absf(base.x) > 0.1 else 1.0
	toward = Vector3(-side*0.35,0.0,1.0).normalized()
	var front := absf(toward.x)*box.size.x*0.5 + absf(toward.z)*box.size.z*0.5
	contact = Vector3(base.x,base.y,base.z) + toward*(front + 0.05)
	yaw = atan2(-toward.x,-toward.z)
	var spot: Vector3 = contact - Basis(Vector3.UP,yaw)*(pongo.impact_offset() as Vector3)
	spot.y = base.y
	var from: Vector3 = spot + toward*START_DISTANCE + Vector3(-toward.z,0.0,toward.x)*side*1.6
	route = [from,from.lerp(spot,0.4) + Vector3(-toward.z,0.0,toward.x)*side*1.1,spot + toward*3.2,spot]
	route_length = _curve_length()
	route_at = 0.0
	pongo.visible = true
	pongo.scale = Vector3.ONE
	pongo.position = from
	pongo.rotation.y = atan2(-toward.x,-toward.z)
	pongo.show_hammer(false,false)
	pongo.put_hammer_away()
	pongo.speed = speed
	effects.speed = speed
	effects.reduced = reduced
	phase = "run"
	pongo.play("run",0.0)
	pongo.set_locomotion(RUN_SPEED)
	_frame_camera(1.0)
	set_process(true)


func _bounds(model: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for part: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		if part.has_meta("decor") or not part.is_visible_in_tree():
			continue
		var b := part.global_transform*part.get_aabb()
		out = b if first else out.merge(b)
		first = false
	return out


func _bezier(t: float) -> Vector3:
	var u := 1.0 - t
	return route[0]*u*u*u + route[1]*3.0*u*u*t + route[2]*3.0*u*t*t + route[3]*t*t*t


func _curve_length() -> float:
	var total := 0.0
	var last := _bezier(0.0)
	for i in range(1,21):
		var p := _bezier(float(i)/20.0)
		total += p.distance_to(last)
		last = p
	return total


## Camera: first the village with the building, closing in as Pongo arrives and winds up.
## The camera looks from the village side of the building, a little from the side, so Pongo is seen
## in profile (the hammer's blow and the snout hit read from the side, not from behind).
func _cam_yaw() -> float:
	var side := signf(base.x) if absf(base.x) > 0.1 else 1.0
	return -side*0.8


func _frame_camera(stage_value: float) -> void:
	var focus := base + Vector3(0.0,1.0,0.0) + toward*1.2
	var radius := lerpf(15.0,9.6,stage_value)
	var pitch := lerpf(38.0,27.0,stage_value)
	camera.frame_raid(focus,radius,pitch,_cam_yaw())


## ---- Frame ---------------------------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not active():
		return
	step(delta)


func step(delta: float) -> void:
	var dt := delta*speed
	match phase:
		"run":
			route_at = minf(route_length,route_at + RUN_SPEED*dt)
			var t := route_at/route_length
			var here := _bezier(t)
			var ahead := _bezier(minf(1.0,t + 0.03))
			var flat := ahead - here
			if flat.length() > 0.001:
				pongo.rotation.y = lerp_angle(pongo.rotation.y,atan2(flat.x,flat.z),clampf(dt*9.0,0.0,1.0))
			pongo.position = here
			if t > 0.35:
				_frame_camera(clampf((t - 0.35)/0.5,0.0,1.0))
			if route_at >= route_length:
				phase = "brake"
				pongo.rotation.y = yaw
				pongo.set_locomotion(0.0)
				pongo.play("brake",0.1)
				polish.dust_puff(pongo.position + Vector3.UP*0.05,1.0)
				map.sounds.play_event("dice_settle")
		"dizzy":
			dizzy_left -= dt
			if dizzy_left <= 0.0:
				phase = "get_up"
				pongo.play("get_up",0.2)
	pongo.speed = speed
	effects.speed = speed
	pongo.advance(delta)
	_update_building(dt)
	_update_shake(dt)


## ---- Events --------------------------------------------------------------------------------------------------------

func _on_action(name: String) -> void:
	if not active():
		return
	match name:
		"brake":
			phase = "equip"
			pongo.play("equip",0.2)
		"equip":
			phase = "anticipate"
			_frame_camera(1.0)
			camera.frame_raid(base + Vector3(0.0,1.2,0.0) + toward*1.0,8.6,25.0,_cam_yaw())
			pongo.play("anticipate",0.0,{"duration": 1.1,"hold": 0.4})
		"anticipate":
			phase = "smash"
			pongo.play("smash",0.0)
		"smash":
			if str(receipt.result) != "blocked":
				phase = "recover"
				pongo.play("recover",0.3)
		"recover":
			phase = "victory"
			pongo.play("victory",0.3)
		"victory":
			_finish()
		"recoil":
			phase = "dizzy"
			dizzy_left = 1.8 if not reduced else 0.8
		"get_up":
			_finish()


func _on_event(name: String, at: Vector3) -> void:
	if not active():
		return
	match name:
		"hammer_appear":
			polish.sparkle_burst(at + Vector3.UP*0.3,Color("#ffe27a"),0.7)
			polish.ring_burst(Vector3(at.x,base.y,at.z),Color("#ffe27a"),1.2,0.4)
			map.sounds.play_event("hud_pop")
		"anticipation_peak":
			map.sounds.play_event("crystal_pulse")
		"impact":
			if str(receipt.result) == "blocked":
				_hit_shield(at)
			else:
				_hit_building(at)
		"hammer_hit":
			effects.pop("BONK!",at + Vector3(0.0,0.5,0.0),Color("#ffb84a"),1.1)
			polish.sparkle_burst(at,Color("#fff0a8"),1.0)
			polish.ring_burst(Vector3(at.x,at.y - 0.3,at.z),Color("#ffd35a"),1.0,0.35)
			_shake(0.45)
			map.sounds.play_event("hammer")
		"flung":
			effects.shield_break()
			polish._particles(base + Vector3(0.0,1.2,0.0),Color("#bfe8ff"),22,3.4,0.8,0.22,false,polish.star_texture)
			polish.ring_burst(Vector3(base.x,base.y,base.z),Color("#9fd4ff"),2.8,0.6)
			stage.show_shields(int(receipt.get("shields_after",0)))
			camera.frame_raid(base + Vector3(0.0,1.0,0.0) + toward*1.8,10.8,29.0,_cam_yaw())
		"land":
			polish.dust_puff(Vector3(at.x,base.y + 0.05,at.z),1.1)
			_shake(0.25)
			map.sounds.play_event("dice_settle")
		"dizzy_start":
			map.sounds.play_event("sneeze")
		"victory_jump":
			map.sounds.play_event("cheer")
		"victory_land":
			polish.dust_puff(Vector3(at.x,base.y + 0.05,at.z),0.7)


func _hit_building(point: Vector3) -> void:
	var centre := base + Vector3.UP*1.1
	effects.dust(Vector3(contact.x,base.y,contact.z),maxf(box.size.x,box.size.z)*0.55,1.0)
	effects.debris(box,contact + Vector3.UP*0.2,24)
	effects.tools(base + Vector3(0.0,1.3,0.0))
	effects.pop("BUM!",contact + Vector3(0.0,2.3,0.0) + toward*0.4,Color("#ffd23a"),1.3)
	polish.ring_burst(Vector3(contact.x,base.y,contact.z),Color("#ffb46a"),3.0,0.55)
	polish.ring_burst(Vector3(contact.x,base.y,contact.z),Color("#fff0b0"),1.7,0.35)
	polish.sparkle_burst(contact + Vector3(0.0,0.8,0.0),Color("#ffd35a"),1.5)
	polish._particles(centre + toward*0.6,Color(0.38,0.34,0.36,0.8),16,2.2,1.0,0.5,true)
	_shake(0.9)
	squash_age = 0.0
	map.sounds.play_event("hammer_big")
	camera_hold = 0.0
	# The saved damage appears a moment after the blow.
	damage_in = 0.22
	impact.emit(receipt)


func _hit_shield(point: Vector3) -> void:
	effects.shield_on(base)
	effects.shield_hit(contact + Vector3(0.0,0.5,0.0))
	effects.pop("CLONC!",contact + Vector3(0.0,2.4,0.0) + toward*0.4,Color("#a9deff"),1.2)
	polish.ring_burst(Vector3(contact.x,base.y,contact.z),Color("#9fd8ff"),2.6,0.5)
	polish.sparkle_burst(contact + Vector3(0.0,0.7,0.0),Color("#d8f4ff"),1.2)
	_shake(0.55)
	map.sounds.play_event("hud_pop")
	pongo.play("recoil",0.0)
	phase = "recoil"
	impact.emit(receipt)


## ---- Small motions -------------------------------------------------------------------------------------------------

func _shake(amount: float) -> void:
	shake = maxf(shake,amount)
	shake_age = 0.0


func _update_shake(dt: float) -> void:
	if shake <= 0.001 or camera.still():
		shake = 0.0
		return
	shake_age += dt
	shake = maxf(0.0,shake - dt*1.9)
	var t := shake_age*60.0
	camera.position += Vector3(sin(t*1.7),cos(t*2.3),sin(t*1.1))*shake*0.14


func _update_building(dt: float) -> void:
	if damage_in >= 0.0:
		damage_in -= dt
		if damage_in < 0.0:
			village.set_damage(slot,int(receipt.get("damage_after",0)))
	if shake_model == null or not is_instance_valid(shake_model):
		return
	if squash_age < 0.0:
		return
	squash_age += dt
	var u := clampf(squash_age/0.5,0.0,1.0)
	var decay := (1.0 - u)
	var k := sin(squash_age*52.0)*decay
	shake_model.position = model_rest + Vector3(0.1*k,0.0,0.06*sin(squash_age*41.0)*decay)
	shake_model.scale = model_scale*Vector3(1.0 + 0.03*k,1.0 - 0.05*sin(PI*minf(1.0,squash_age/0.18))*decay,1.0 + 0.03*k)
	if u >= 1.0:
		squash_age = -1.0
		shake_model.position = model_rest
		shake_model.scale = model_scale


func _finish() -> void:
	if done:
		return
	done = true
	phase = "done"
	set_process(false)
	pongo.speed = 1.0
	effects.speed = 1.0
	finished.emit(receipt)


## Runs the rest of the sequence at once (Sari peste): the same events, the same end state.
func fast_forward() -> void:
	var guard := 0
	while active() and guard < 4000:
		step(1.0/30.0)
		guard += 1
	if active():
		_finish()
	_settle()


## The end state, whatever happened on the way (also after a skip): the building at rest with its saved
## damage, no fragments in the air, the shield gone, Pongo standing.
func _settle() -> void:
	if shake_model and is_instance_valid(shake_model):
		shake_model.position = model_rest
		shake_model.scale = model_scale
	squash_age = -1.0
	if str(receipt.get("result","")) != "blocked":
		village.set_damage(slot,int(receipt.get("damage_after",0)))
	effects.clear_all()
	pongo.put_hammer_away()
	pongo.play("idle",0.0)
	pongo.advance(0.0)
	stage.show_shields(int(receipt.get("shields_after",0)))


func stop() -> void:
	done = true
	phase = "idle"
	set_process(false)
	if effects:
		effects.clear_all()
