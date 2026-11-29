extends Node
## Etapa 4.7.2B · Pufi's flight controller (ambient flight round a castle, and the moves the future
## raids will reuse). It owns the position (on the Pufi root), the heading (HeadingPivot) and the
## bank / climb it hands to the character; the character owns the posture and the skeleton.
## States:
##   GROUND_IDLE  standing, GROUND_POSE (the imported pose), wings folded
##   TAKEOFF      beats hard, rises, turns progressively from upright to horizontal, joins the loop
##   FLYING       follows the loop, body almost horizontal, steady beat
##   GLIDING      short glides, wings held spread, little beat
##   HOVERING     slows almost to a stop, quicker shorter beat, body slightly raised, bob
##   TURNING      entered by the loop's own curves: banks into the turn, interpolated, beat goes on
##   LANDING      slows, descends on a curve to a spot, back to upright, wings fold, legs down
## Presentation only: no physics, no collision, no input, nothing saved, nothing the game waits for.
## Off screen, the updates are thinned out (every Nth frame) and stay continuous in time.
signal state_changed(state: int)
signal landed
enum State { GROUND_IDLE, TAKEOFF, FLYING, GLIDING, HOVERING, TURNING, LANDING }
const STATE_NAMES := ["GROUND_IDLE", "TAKEOFF", "FLYING", "GLIDING", "HOVERING", "TURNING", "LANDING"]
const Character := preload("res://scripts/characters/pufi_character.gd")
## Other Pufi presentations (cameos of the previous model) join this group while on stage.
const ON_STAGE := "pufi_on_stage"

## Cruise speed along the loop (m/s, board units).
@export var cruise_speed := 2.4
## Slow breathing of the speed while flying (0.15 = ±15%).
@export var speed_variation := 0.15
## Seconds of steady flight between a glide or a hover (random within the range, seeded).
@export var calm_range := Vector2(6.0, 11.0)
@export var glide_range := Vector2(2.0, 3.5)
@export var hover_range := Vector2(1.6, 2.6)
## Turn rate (rad/s) above which the loop's curve counts as a turn, and below which it ends.
@export var turn_enter := 0.7
@export var turn_exit := 0.45
## Largest bank (radians) and fastest heading change (rad/s).
@export var max_bank := 0.5
@export var max_turn_rate := 2.0
## Seconds for the upright <-> horizontal change in TAKEOFF and LANDING.
@export var posture_time := 1.4
## Off-screen: update every N frames.
@export var offscreen_stride := 4

var pufi: Node3D
var path: Path3D
var curve: Curve3D
var running := false
var state := State.GROUND_IDLE
var state_time := 0.0
var state_length := 8.0
var calm_left := 8.0
var distance := 0.0
var speed := 0.0
var heading := 0.0
var bank := 0.0
var turn_rate := 0.0
var climb := 0.0
var age := 0.0
var rng := RandomNumberGenerator.new()
var notifier: VisibleOnScreenNotifier3D
var pending := 0.0
var frames := 0
## Updates actually done (tests, documentation of the off-screen thinning).
var updates := 0
var suppressed := false
# TAKEOFF / LANDING curve: start, control, end, duration.
var move_from := Vector3.ZERO
var move_via := Vector3.ZERO
var move_to := Vector3.ZERO
var move_time := 1.0
## Compatibility (Etapa 4.7.2): the old TURNING "look"; the turn is now the bank itself.
var look := 0.0


## `target`: an instance of scenes/characters/pufi.tscn; `flight_path`: a Path3D with a closed
## curve (any loop: the castle here, another castle later). Pufi starts flying on it.
func setup(target: Node3D, flight_path: Path3D, seed_value := 472) -> void:
	pufi = target
	pufi.set_meta("driven",true)
	set_path(flight_path)
	rng.seed = seed_value
	notifier = VisibleOnScreenNotifier3D.new()
	notifier.aabb = AABB(Vector3(-1.2,-0.6,-1.4),Vector3(2.4,2.4,2.8))
	pufi.add_child(notifier)
	distance = rng.randf()*curve.get_baked_length()
	speed = cruise_speed
	var ahead := _point(distance + 0.5) - _point(distance)
	heading = atan2(ahead.x,ahead.z)
	enter_flight_mode(true)
	_place(0.0)


func set_path(flight_path: Path3D) -> void:
	path = flight_path
	curve = path.curve


# ---- API (ambient flight now, raids later) ------------------------------------------------------

func start() -> void:
	running = true
	pufi.visible = not suppressed


func stop() -> void:
	running = false


func is_running() -> bool:
	return running


func pause_ambient_flight() -> void:
	stop()


func resume_ambient_flight() -> void:
	start()


func set_flight_speed(metres_per_second: float) -> void:
	cruise_speed = maxf(0.2,metres_per_second)


## Straight into FLYING on the loop (instant = posture switched at once, e.g. at game start).
func enter_flight_mode(instant := false) -> void:
	pufi.enter_flight_mode(0.0 if instant else posture_time)
	_enter(State.FLYING)


## Straight into GROUND_IDLE where Pufi is (instant or over posture_time).
func enter_ground_mode(instant := false) -> void:
	pufi.enter_ground_mode(0.0 if instant else posture_time)
	speed = 0.0
	_enter(State.GROUND_IDLE)


## From the ground at `from` (or where he stands) up to the loop, joining it at its nearest point.
func play_takeoff(from := Vector3.INF) -> void:
	var start_at := _root_position() if from == Vector3.INF else from
	distance = _nearest(start_at)
	move_from = start_at
	move_to = _point(distance)
	move_via = Vector3(start_at.x,lerpf(start_at.y,move_to.y,0.85),start_at.z)
	move_time = clampf(move_from.distance_to(move_to)/2.2,1.6,4.0)
	pufi.set_posture(0.0,0.0)
	pufi.set_wings(Character.Wings.HOVER)
	_enter(State.TAKEOFF)


## From the air down to the spot `at` (feet on it), ending in GROUND_IDLE (signal `landed`).
func play_landing(at: Vector3) -> void:
	# Start from the body centre (where the loop held him), end with the feet on `at`.
	move_from = _root_position() + _centre_offset()
	move_to = at
	var forward := Vector3(sin(heading),0.0,cos(heading))
	move_via = move_from + forward*minf(3.0,move_from.distance_to(at)*0.5) + Vector3(0.0,-0.3,0.0)
	move_time = clampf(move_from.distance_to(at)/1.8,2.0,5.0)
	pufi.set_wings(Character.Wings.HOVER)
	_enter(State.LANDING)


func state_name() -> String:
	return STATE_NAMES[state]


## Hidden while another Pufi is on stage (the cameos of the previous model): one Pufi at a time.
func set_suppressed(on: bool) -> void:
	suppressed = on
	if pufi:
		pufi.visible = not on


# ---- Internals ----------------------------------------------------------------------------------

func _enter(next: State) -> void:
	state = next
	state_time = 0.0
	match next:
		State.FLYING:
			if calm_left <= 0.0:
				calm_left = rng.randf_range(calm_range.x,calm_range.y)
			pufi.set_wings(Character.Wings.FLAP)
			pufi.set_posture(1.0,posture_time*0.6)
		State.GLIDING:
			state_length = rng.randf_range(glide_range.x,glide_range.y)
			pufi.set_wings(Character.Wings.GLIDE)
		State.HOVERING:
			state_length = rng.randf_range(hover_range.x,hover_range.y)
			pufi.set_wings(Character.Wings.HOVER)
			# Hovering, the body rises a little (not upright).
			pufi.set_posture(0.82,0.8)
		State.TURNING:
			pufi.set_wings(Character.Wings.FLAP)
	state_changed.emit(next)


## The root sits under the body centre; positions on the loop are body-centre positions.
func _centre_offset() -> Vector3:
	return pufi.heading_pivot.global_basis*Character.CENTRE


func _root_position() -> Vector3:
	return pufi.global_position


func _point(at: float) -> Vector3:
	var length := curve.get_baked_length()
	return path.global_transform*curve.sample_baked(fposmod(at,length),true)


func _nearest(world: Vector3) -> float:
	return curve.get_closest_offset(path.global_transform.affine_inverse()*world)


func _process(delta: float) -> void:
	if pufi == null:
		return
	var busy := not get_tree().get_nodes_in_group(ON_STAGE).is_empty()
	if busy != suppressed:
		set_suppressed(busy)
	if not running or suppressed:
		return
	frames += 1
	pending += delta
	var on_screen := notifier == null or notifier.is_on_screen()
	if not on_screen and frames % maxi(1,offscreen_stride) != 0:
		return
	var step := minf(pending,0.25)
	pending = 0.0
	advance(step)


## One update of `delta` seconds (the showcase and the tests may call it directly).
func advance(delta: float) -> void:
	updates += 1
	age += delta
	state_time += delta
	match state:
		State.GROUND_IDLE:
			_ground(delta)
		State.TAKEOFF:
			_takeoff(delta)
		State.LANDING:
			_landing(delta)
		_:
			_loop(delta)


func _ground(delta: float) -> void:
	bank = lerpf(bank,0.0,1.0 - exp(-delta*4.0))
	pufi.heading_pivot.rotation.y = heading - pufi.global_rotation.y
	pufi.set_flight(1.0,bank,0.0,0.0)
	pufi.advance(delta)


func _curve_point(u: float) -> Vector3:
	var a := move_from.lerp(move_via,u)
	var b := move_via.lerp(move_to,u)
	return a.lerp(b,u)


func _takeoff(delta: float) -> void:
	var u := clampf(state_time/move_time,0.0,1.0)
	# Rise first (wings beating hard), level out on the way, the posture following with easing.
	var eased := u*u*(3.0 - 2.0*u)
	var before := _curve_point(maxf(0.0,eased - 0.02))
	var here := _curve_point(eased)
	if u > 0.25:
		pufi.set_posture(1.0,posture_time)
		pufi.set_wings(Character.Wings.FLAP if u > 0.6 else Character.Wings.HOVER)
	_face(_point(distance + 1.0) - here if u > 0.5 else here - before,delta)
	climb = clampf((here.y - before.y)/maxf(0.001,delta*cruise_speed),-1.0,1.0) if delta > 0.0 else 0.0
	# Feet on the start spot at first; the loop holds the body centre once airborne.
	_put(here,delta,smoothstep(0.0,0.4,u))
	if u >= 1.0:
		speed = cruise_speed*0.7
		calm_left = rng.randf_range(calm_range.x,calm_range.y)
		_enter(State.FLYING)


func _landing(delta: float) -> void:
	var u := clampf(state_time/move_time,0.0,1.0)
	var eased := 1.0 - (1.0 - u)*(1.0 - u)
	var before := _curve_point(maxf(0.0,eased - 0.02))
	var here := _curve_point(eased)
	speed = lerpf(cruise_speed*0.6,0.0,u)
	if u > 0.35:
		# The last part: back to upright, feet down, wings folding.
		pufi.set_posture(0.0,posture_time)
	if u > 0.8:
		pufi.set_wings(Character.Wings.FOLD)
	var horizontal := Vector3(here.x - before.x,0.0,here.z - before.z)
	if horizontal.length() > 0.001:
		_face(horizontal,delta)
	climb = 0.0
	# During landing the loop position is the body centre until the posture is upright again.
	_put(here,delta,1.0 - smoothstep(0.6,1.0,u))
	if u >= 1.0 and pufi.in_ground_pose():
		_enter(State.GROUND_IDLE)
		landed.emit()


func _loop(delta: float) -> void:
	# Random glide / hover between calm stretches; TURNING follows the loop's curves.
	calm_left -= delta if state in [State.FLYING, State.TURNING] else 0.0
	match state:
		State.FLYING, State.TURNING:
			if calm_left <= 0.0:
				_enter(State.GLIDING if rng.randf() < 0.55 else State.HOVERING)
			elif state == State.FLYING and absf(turn_rate) > turn_enter:
				_enter(State.TURNING)
			elif state == State.TURNING and absf(turn_rate) < turn_exit and state_time > 0.6:
				_enter(State.FLYING)
		State.GLIDING, State.HOVERING:
			if state_time >= state_length:
				calm_left = rng.randf_range(calm_range.x,calm_range.y)
				_enter(State.FLYING)
	var wanted := cruise_speed*(1.0 + speed_variation*sin(age*0.37) + 0.5*speed_variation*sin(age*0.91 + 1.3))
	match state:
		State.HOVERING:
			var u := state_time/maxf(0.01,state_length)
			wanted = cruise_speed*lerpf(0.06,1.0,absf(2.0*u - 1.0)*absf(2.0*u - 1.0))
		State.GLIDING:
			wanted *= 1.1
		State.TURNING:
			wanted *= 0.9
	speed = lerpf(speed,wanted,1.0 - exp(-delta*2.5))
	distance += speed*delta
	var here := _point(distance)
	_face(_point(distance + maxf(0.6,speed*0.45)) - here,delta)
	climb = clampf((_point(distance + 1.0).y - _point(distance - 1.0).y)*0.6,-1.0,1.0)
	_put(here,delta)


## Heading towards `direction` with a limited turn rate (never a sudden 180°).
func _face(direction: Vector3, delta: float) -> void:
	var flat := Vector2(direction.x,direction.z)
	if flat.length() < 0.001:
		turn_rate = 0.0
		return
	var want := atan2(direction.x,direction.z)
	var diff := angle_difference(heading,want)
	if delta > 0.0:
		var step := clampf(diff,-max_turn_rate*delta,max_turn_rate*delta)
		heading = wrapf(heading + step,-PI,PI)
		turn_rate = lerpf(turn_rate,step/delta,1.0 - exp(-delta*6.0))
	else:
		heading = want
		turn_rate = 0.0


## Places Pufi with the body centre (or, when `centred` < 1, partly the feet) on `point`.
func _put(point: Vector3, delta: float, centred := 1.0) -> void:
	var bank_target := clampf(turn_rate*0.3*(speed/maxf(0.1,cruise_speed)),-max_bank,max_bank)
	bank = lerpf(bank,bank_target,1.0 - exp(-delta*3.0)) if delta > 0.0 else bank_target
	pufi.heading_pivot.rotation.y = heading - pufi.global_rotation.y
	pufi.global_position = point - _centre_offset()*centred
	var work := 1.0 + clampf(climb,-0.5,0.5) + (0.25 if state in [State.HOVERING, State.TAKEOFF] else 0.0)
	pufi.set_flight(work,bank,turn_rate,climb)
	pufi.advance(delta)


func _place(delta: float) -> void:
	_put(_point(distance),delta)


## A closed, smooth loop around a castle, computed from its real bounds: in every direction the
## loop keeps `clearance` metres outside the castle's footprint (plus an outward-only wobble, so it
## is no perfect circle), between `low` and `high` × the castle's height. Returns a Curve3D whose
## last point equals the first with the same tangent, so the loop closes without a jump.
static func path_around(bounds: AABB, clearance := 1.9, low := 0.62, high := 0.88, points := 20) -> Curve3D:
	var centre := bounds.get_center()
	var half := Vector2(bounds.size.x*0.5,bounds.size.z*0.5)
	var top := bounds.size.y
	var ring: Array[Vector3] = []
	for i in range(points):
		var a := TAU*i/points
		var dir := Vector2(sin(a),cos(a))
		# Distance from the centre to the footprint's edge in this direction.
		var edge := minf(half.x/maxf(absf(dir.x),1e-4),half.y/maxf(absf(dir.y),1e-4))
		var wobble := clearance*(0.25 + 0.25*sin(3.0*a + 0.7) + 0.15*cos(2.0*a))
		var r := edge + clearance + maxf(wobble,0.0)
		var height := lerpf(low,high,0.5 + 0.5*sin(2.0*a + 0.4))*top
		ring.append(Vector3(centre.x + dir.x*r,bounds.position.y + height,centre.z + dir.y*r))
	var loop := Curve3D.new()
	for i in range(points + 1):
		var p := ring[i % points]
		var prev := ring[(i - 1 + points) % points]
		var next := ring[(i + 1) % points]
		# Catmull-Rom tangents -> Bézier handles: smooth everywhere, including the closing point.
		var tangent := (next - prev)/6.0
		loop.add_point(p,-tangent,tangent)
	loop.bake_interval = 0.1
	return loop
