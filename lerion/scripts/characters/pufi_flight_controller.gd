extends Node
## Etapa 4.7.2 · Pufi's ambient flight: follows a closed 3D path (PufiFlightPath) with three states:
##   FLYING    follows the path; the speed breathes slowly
##   HOVERING  slows down, hangs in the air for a moment, keeps flapping, bobs, then goes on
##   TURNING   while flying, turns the body a little towards the village and back (a look round)
## The heading follows the direction of travel with a limited turn rate (never backwards, never a
## sudden 180°); the body banks into the curves. Presentation only: no physics, no collision, no
## input, nothing saved, nothing the game waits for. Start/stop at any time; the Pufi scene and the
## path are given by the owner, so the same controller works around any other castle later.
## Off screen, the updates are thinned out (every 4th frame) and stay continuous in time.
signal state_changed(state: int)
enum State { FLYING, HOVERING, TURNING }

## Cruise speed along the path (m/s, board units).
@export var cruise_speed := 2.4
## Relative slow breathing of the speed while flying (0.15 = ±15%).
@export var speed_variation := 0.15
## Seconds between hovers / looks (random within the range, seeded).
@export var calm_range := Vector2(7.0, 13.0)
@export var hover_range := Vector2(1.6, 2.8)
@export var turn_range := Vector2(1.8, 2.6)
## Largest bank (radians) and fastest heading change (rad/s).
@export var max_bank := 0.42
@export var max_turn_rate := 2.0
## Off-screen: update every N frames.
@export var offscreen_stride := 4

var pufi: Node3D
var path: Path3D
var curve: Curve3D
var running := false
var state := State.FLYING
var state_time := 0.0
var state_length := 8.0
var distance := 0.0
var speed := 0.0
var heading := 0.0
var bank := 0.0
var look := 0.0
var look_target := 0.0
var age := 0.0
var rng := RandomNumberGenerator.new()
var notifier: VisibleOnScreenNotifier3D
var pending := 0.0
var frames := 0
## Updates actually done (tests, documentation of the off-screen thinning).
var updates := 0
var suppressed := false


## `pufi`: an instance of scenes/characters/pufi.tscn; `flight_path`: a Path3D with a closed curve.
func setup(target: Node3D, flight_path: Path3D, seed_value := 472) -> void:
	pufi = target
	path = flight_path
	curve = path.curve
	rng.seed = seed_value
	pufi.set_meta("driven",true)
	notifier = VisibleOnScreenNotifier3D.new()
	notifier.aabb = AABB(Vector3(-1.0,0.0,-1.0),Vector3(2.0,1.8,2.0))
	pufi.add_child(notifier)
	distance = rng.randf()*curve.get_baked_length()
	speed = cruise_speed
	var ahead := _point(distance + 0.5) - _point(distance)
	heading = atan2(ahead.x,ahead.z)
	_enter(State.FLYING)
	_place(0.0)


func start() -> void:
	running = true
	pufi.visible = not suppressed


func stop() -> void:
	running = false


func is_running() -> bool:
	return running


## Hidden while another Pufi is on stage (the cameos of the previous model): one Pufi at a time.
func set_suppressed(on: bool) -> void:
	suppressed = on
	if pufi:
		pufi.visible = not on


func _enter(next: State) -> void:
	state = next
	state_time = 0.0
	match next:
		State.FLYING:
			state_length = rng.randf_range(calm_range.x,calm_range.y)
		State.HOVERING:
			state_length = rng.randf_range(hover_range.x,hover_range.y)
		State.TURNING:
			state_length = rng.randf_range(turn_range.x,turn_range.y)
			# Look towards the inside of the loop (the village side), never more than 40°.
			look_target = clampf(0.7*signf(_curvature_sign()),-0.7,0.7)
	state_changed.emit(next)


func _point(at: float) -> Vector3:
	var length := curve.get_baked_length()
	return path.global_transform*curve.sample_baked(fposmod(at,length),true)


func _curvature_sign() -> float:
	var a := _point(distance) - _point(distance - 1.0)
	var b := _point(distance + 1.0) - _point(distance)
	return signf(a.cross(b).y)


## Other Pufi presentations (cameos of the previous model) join this group while on stage.
const ON_STAGE := "pufi_on_stage"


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
	# State machine: FLYING -> (HOVERING | TURNING) -> FLYING, with smooth speed changes.
	if state_time >= state_length:
		if state == State.FLYING:
			_enter(State.HOVERING if rng.randf() < 0.5 else State.TURNING)
		else:
			look_target = 0.0
			_enter(State.FLYING)
	var wanted := cruise_speed*(1.0 + speed_variation*sin(age*0.37) + 0.5*speed_variation*sin(age*0.91 + 1.3))
	if state == State.HOVERING:
		# Slow down to a near standstill in the middle of the hover, then pick up again.
		var u := state_time/maxf(0.01,state_length)
		wanted = cruise_speed*lerpf(0.06,1.0,absf(2.0*u - 1.0)*absf(2.0*u - 1.0))
	elif state == State.TURNING:
		wanted *= 0.8
	speed = lerpf(speed,wanted,1.0 - exp(-delta*2.5))
	distance += speed*delta
	_place(delta)


func _place(delta: float) -> void:
	var here := _point(distance)
	var ahead := _point(distance + maxf(0.6,speed*0.45)) - here
	var want_heading := atan2(ahead.x,ahead.z) if Vector2(ahead.x,ahead.z).length() > 0.001 else heading
	var diff := angle_difference(heading,want_heading)
	var turn_rate := 0.0
	if delta > 0.0:
		var step := clampf(diff,-max_turn_rate*delta,max_turn_rate*delta)
		heading = wrapf(heading + step,-PI,PI)
		turn_rate = step/delta
	else:
		heading = want_heading
	look = lerpf(look,look_target,1.0 - exp(-delta*2.0)) if delta > 0.0 else look_target
	var bank_target := clampf(turn_rate*0.32*(speed/maxf(0.1,cruise_speed)),-max_bank,max_bank) + (0.12*look if state == State.TURNING else 0.0)
	bank = lerpf(bank,bank_target,1.0 - exp(-delta*3.0)) if delta > 0.0 else bank_target
	var climb := (_point(distance + 1.0).y - _point(distance - 1.0).y)/2.0
	pufi.global_position = here
	# Yaw on the root (looking where he flies, plus the look of TURNING); bank and pitch on the pivot,
	# about the body centre. Banking right (turning right) = right wing down.
	pufi.global_rotation = Vector3(0.0,heading + look,0.0)
	var pivot: Node3D = pufi.get_node("Pivot")
	pivot.rotation = Vector3(clampf(-climb*0.35,-0.25,0.25) + (0.14 if state == State.FLYING else 0.04),0.0,-bank)
	var work := 1.0 + clampf(climb,-0.5,0.5) + (0.25 if state == State.HOVERING else 0.0) - (0.15 if state == State.TURNING else 0.0)
	pufi.set_flight(work,bank,turn_rate)
	pufi.advance(delta)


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
	var curve := Curve3D.new()
	for i in range(points + 1):
		var p := ring[i % points]
		var prev := ring[(i - 1 + points) % points]
		var next := ring[(i + 1) % points]
		# Catmull-Rom tangents -> Bézier handles: smooth everywhere, including the closing point.
		var tangent := (next - prev)/6.0
		curve.add_point(p,-tangent,tangent)
	curve.bake_interval = 0.1
	return curve
