extends Node
## Etapa 4.7.4 · Pongo (Meshy) wanders through the main village while Lerik plays: he walks between
## places on the meadow, stops, looks around, stretches, scratches his head, gets startled, goes to
## look at a building. Ambient only: no input, nothing saved, never on the 36 tiles.
##
## Where he may walk is computed from the real scene, once: a grid of 0.5 m cells over the meadow where
## a cell is closed when it is near the loop of the 36 tiles (the path is sampled densely), inside a
## building's plot, under the castle, on the fountain or where the player's camera does not show him
## clearly (top bar, dock, screen edges). The largest connected area is his: on the real board it is
## the grass inside the loop, in the middle of the screen, which the path itself closes off (he never
## steps on a tile). From there he looks at each building. He walks along a route found on that grid (8 neighbours, no corner cutting, then shortened
## where the way is clear), turning with a limited rate and slowing down in turns, so there are no
## teleports and no collisions. The same instance is lent to the attack (take / give_back).
const PongoScene := preload("res://scenes/characters/pongo_meshy.tscn")
const CELL := 0.5
const MIN_X := -9.0
const MAX_X := 9.0
const MIN_Z := -10.0
const MAX_Z := 14.6
## Clearances (metres from the object's edge / centre line): Pongo's own radius is included.
const PATH_CLEAR := 1.0
const BUILDING_CLEAR := 0.55
const CASTLE_CLEAR := 0.6
const WALK_SPEED := 0.85
const TURN_RATE := 4.2
const BUILDING_HALF := Vector2(1.4,1.5)
const SCREEN_ASPECT := 720.0/1280.0
const SCREEN_BOTTOM := -0.5
const SCREEN_TOP := 0.7

var map: Node3D
var pongo: Node3D
var cols := 0
var rows := 0
var blocked := PackedByteArray()
var reach := PackedByteArray()
var reachable_cells: Array[Vector2i] = []
var building_spots: Array[Vector3] = []
var building_faces: Array[float] = []
var rng := RandomNumberGenerator.new()
var route: Array[Vector3] = []
var step := 0
var state := "wait"
var wait_left := 1.5
var heading := 0.0
var speed_now := 0.0
var spot_kind := ""
var spot_face := 0.0
var suspended := false
var home := Vector3.ZERO
var home_heading := 0.0
var work_target := -1
var building_boxes: Array[Rect2] = []
var castle_box := Rect2()
var fountain_at := Vector2.ZERO
var path_points := PackedVector2Array()
var visits := 0
var side_bias := -1.0


func setup(board: Node3D) -> void:
	map = board
	rng.seed = 47401
	_scan_world()
	_flood()
	pongo = PongoScene.instantiate()
	pongo.name = "PongoAmbient"
	map.add_child(pongo)
	pongo.reactions_enabled = true
	pongo.event.connect(_on_event)
	var start := _spot_near(Vector2(0.0,4.0))
	pongo.position = start
	heading = PI*0.35
	pongo.rotation.y = heading
	home = start
	home_heading = heading
	_new_wait(2.0)


## ---- The walkable world -----------------------------------------------------------------------------------

func _scan_world() -> void:
	cols = int(round((MAX_X - MIN_X)/CELL))
	rows = int(round((MAX_Z - MIN_Z)/CELL))
	building_boxes.clear()
	for model: Node3D in map.village.models:
		var c := Vector2(model.global_position.x,model.global_position.z)
		building_boxes.append(Rect2(c - BUILDING_HALF - Vector2.ONE*BUILDING_CLEAR,(BUILDING_HALF + Vector2.ONE*BUILDING_CLEAR)*2.0))
	var castle := AABB()
	var first := true
	for mesh: MeshInstance3D in map.get_node("Castel").find_children("*","MeshInstance3D",true,false):
		var box := mesh.global_transform*mesh.get_aabb()
		castle = box if first else castle.merge(box)
		first = false
	castle_box = Rect2(Vector2(castle.position.x,castle.position.z) - Vector2.ONE*CASTLE_CLEAR,Vector2(castle.size.x,castle.size.z) + Vector2.ONE*CASTLE_CLEAR*2.0)
	fountain_at = Vector2(map.get_node("Fantana").global_position.x,map.get_node("Fantana").global_position.z)
	path_points.clear()
	var steps := int(map.path.centers.size())*4
	for i in range(steps):
		var p: Vector3 = map.path.at_step(float(i)/4.0)
		path_points.append(Vector2(p.x,p.z))
	blocked.resize(cols*rows)
	for gz in range(rows):
		for gx in range(cols):
			blocked[gz*cols + gx] = 1 if _closed(_cell_centre(Vector2i(gx,gz))) else 0


func _cell_centre(cell: Vector2i) -> Vector2:
	return Vector2(MIN_X + (cell.x + 0.5)*CELL,MIN_Z + (cell.y + 0.5)*CELL)


func _cell_of(p: Vector2) -> Vector2i:
	return Vector2i(clampi(int(floor((p.x - MIN_X)/CELL)),0,cols - 1),clampi(int(floor((p.y - MIN_Z)/CELL)),0,rows - 1))


## The village as the player's camera frames it, in the design size (720 x 1280): Pongo only goes where
## he is seen, clear of the top bar and the dock (checked at his feet and at the top of his helmet).
func _on_screen(p: Vector2) -> bool:
	var cam: Camera3D = map.camera
	var half := tan(deg_to_rad(cam.fov)*0.5)
	for height in [0.0,1.5]:
		var local: Vector3 = cam.global_transform.affine_inverse()*Vector3(p.x,height,p.y)
		if local.z >= -0.1:
			return false
		var nx := local.x/(-local.z*half*SCREEN_ASPECT)
		var ny := local.y/(-local.z*half)
		if absf(nx) > 0.84 or ny < SCREEN_BOTTOM or ny > SCREEN_TOP:
			return false
	return true


func _closed(p: Vector2) -> bool:
	if not _on_screen(p):
		return true
	if p.x < MIN_X + 0.4 or p.x > MAX_X - 0.4 or p.y < MIN_Z + 0.4 or p.y > MAX_Z - 0.4:
		return true
	for box in building_boxes:
		if box.has_point(p):
			return true
	if castle_box.has_point(p):
		return true
	if p.distance_to(fountain_at) < 2.3:
		return true
	return _path_distance(p) < PATH_CLEAR


func _path_distance(p: Vector2) -> float:
	var best := INF
	var n := path_points.size()
	for i in range(n):
		var a := path_points[i]
		var b := path_points[(i + 1) % n]
		var ab := b - a
		var t := clampf((p - a).dot(ab)/maxf(ab.length_squared(),0.0001),0.0,1.0)
		best = minf(best,p.distance_to(a + ab*t))
	return best


func _free(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < cols and cell.y < rows and blocked[cell.y*cols + cell.x] == 0


func _flood() -> void:
	reach.resize(cols*rows)
	reach.fill(0)
	reachable_cells.clear()
	# Every connected area of free cells; the largest one is where Pongo lives.
	var seen := PackedByteArray()
	seen.resize(cols*rows)
	var largest: Array[Vector2i] = []
	for gz in range(rows):
		for gx in range(cols):
			var first := Vector2i(gx,gz)
			if not _free(first) or seen[gz*cols + gx] == 1:
				continue
			var queue: Array[Vector2i] = [first]
			seen[gz*cols + gx] = 1
			var head := 0
			while head < queue.size():
				var cell: Vector2i = queue[head]
				head += 1
				for dir in [Vector2i(1,0),Vector2i(-1,0),Vector2i(0,1),Vector2i(0,-1)]:
					var next: Vector2i = cell + dir
					if _free(next) and seen[next.y*cols + next.x] == 0:
						seen[next.y*cols + next.x] = 1
						queue.append(next)
			if queue.size() > largest.size():
				largest = queue
	for cell in largest:
		reach[cell.y*cols + cell.x] = 1
		reachable_cells.append(cell)
	# A place for each building: the reachable cell closest to it, from where he looks at it.
	building_spots.clear()
	building_faces.clear()
	for i in range(building_boxes.size()):
		var centre := building_boxes[i].get_center()
		var best := reachable_cells[0]
		var best_d := INF
		for cell in reachable_cells:
			var d := _cell_centre(cell).distance_to(centre)
			if d < best_d:
				best_d = d
				best = cell
		var at := _cell_centre(best)
		building_spots.append(Vector3(at.x,0.0,at.y))
		building_faces.append(atan2(centre.x - at.x,centre.y - at.y))


func is_reachable(p: Vector3) -> bool:
	var cell := _cell_of(Vector2(p.x,p.z))
	return _free(cell) and reach[cell.y*cols + cell.x] == 1


func _spot_near(p: Vector2) -> Vector3:
	var best := reachable_cells[0]
	var best_d := INF
	for cell in reachable_cells:
		var d := _cell_centre(cell).distance_to(p)
		if d < best_d:
			best_d = d
			best = cell
	var at := _cell_centre(best)
	return Vector3(at.x,0.0,at.y)


## ---- Routes -------------------------------------------------------------------------------------------------

func _route_to(from: Vector3, to: Vector3) -> Array[Vector3]:
	var start := _cell_of(Vector2(from.x,from.z))
	var goal := _cell_of(Vector2(to.x,to.z))
	if not _free(start):
		start = _cell_of(Vector2(_spot_near(Vector2(from.x,from.z)).x,_spot_near(Vector2(from.x,from.z)).z))
	var open: Array[Vector2i] = [start]
	var cost := {start: 0.0}
	var came := {}
	var closed := {}
	while not open.is_empty():
		var best_i := 0
		var best_f := INF
		for i in range(open.size()):
			var cell: Vector2i = open[i]
			var f := float(cost[cell]) + Vector2(cell - goal).length()
			if f < best_f:
				best_f = f
				best_i = i
		var current: Vector2i = open[best_i]
		open.remove_at(best_i)
		if current == goal:
			break
		closed[current] = true
		for dx in range(-1,2):
			for dz in range(-1,2):
				if dx == 0 and dz == 0:
					continue
				var next := current + Vector2i(dx,dz)
				if not _free(next) or closed.has(next):
					continue
				if dx != 0 and dz != 0 and (not _free(current + Vector2i(dx,0)) or not _free(current + Vector2i(0,dz))):
					continue
				var c := float(cost[current]) + (1.414 if dx != 0 and dz != 0 else 1.0)
				if not cost.has(next) or c < float(cost[next]):
					cost[next] = c
					came[next] = current
					if not open.has(next):
						open.append(next)
	var cells: Array[Vector2i] = []
	var walk := goal
	if not came.has(goal) and goal != start:
		return []
	while walk != start:
		cells.push_front(walk)
		walk = came[walk]
	var points: Array[Vector3] = []
	for cell in cells:
		var p := _cell_centre(cell)
		points.append(Vector3(p.x,0.0,p.y))
	return _shorten(Vector3(from.x,0.0,from.z),points)


## Drops the intermediate points where the straight way is clear of closed cells.
func _shorten(from: Vector3, points: Array[Vector3]) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var anchor := from
	var i := 0
	while i < points.size():
		var far := i
		for j in range(points.size() - 1,i - 1,-1):
			if _clear_line(anchor,points[j]):
				far = j
				break
		out.append(points[far])
		anchor = points[far]
		i = far + 1
	return out


func _clear_line(a: Vector3, b: Vector3) -> bool:
	var length := a.distance_to(b)
	var n := maxi(1,int(ceil(length/(CELL*0.5))))
	for k in range(n + 1):
		var p := a.lerp(b,float(k)/float(n))
		if not _free(_cell_of(Vector2(p.x,p.z))):
			return false
	return true


## ---- Behaviour --------------------------------------------------------------------------------------------

func _new_wait(seconds: float) -> void:
	state = "wait"
	wait_left = seconds
	speed_now = 0.0
	pongo.set_locomotion(0.0)
	pongo.play("idle",0.3)


func _pick_destination() -> Vector3:
	visits += 1
	# Every third stop is at a building (he inspects it); the others are free spots on the meadow.
	if visits % 3 == 0:
		var i := rng.randi() % building_spots.size()
		spot_kind = "building"
		spot_face = building_faces[i]
		return building_spots[i]
	spot_kind = "meadow"
	spot_face = rng.randf_range(-PI,PI)
	var here := pongo.position
	for attempt in range(40):
		var cell: Vector2i = reachable_cells[rng.randi() % reachable_cells.size()]
		var p := _cell_centre(cell)
		var d := p.distance_to(Vector2(here.x,here.z))
		# Mostly stays on the side he is on; sometimes crosses the meadow in front of the village.
		var same_side := (p.x < 0.0) == (here.x < 0.0)
		if d > 2.5 and d < 11.0 and (same_side or rng.randf() < 0.12):
			return Vector3(p.x,0.0,p.y)
	return building_spots[0]


func _start_walk() -> void:
	var goal := _pick_destination()
	route = _route_to(pongo.position,goal)
	if route.is_empty():
		_new_wait(1.0)
		return
	step = 0
	state = "walk"
	pongo.play("walk",0.25)


func _process(delta: float) -> void:
	if suspended or pongo == null or not pongo.is_inside_tree():
		return
	match state:
		"wait":
			wait_left -= delta
			heading = _turn_to(heading,spot_face if spot_kind != "" else heading,delta*0.6)
			if wait_left <= 0.0 and not pongo.is_busy():
				_start_walk()
		"walk":
			_walk(delta)
		"work":
			work_clock += delta
			if work_clock >= work_length:
				_next_work()
	pongo.rotation.y = heading
	pongo.advance(delta)


func _turn_to(current: float, wanted: float, max_step: float) -> float:
	var diff := wrapf(wanted - current,-PI,PI)
	return current + clampf(diff,-max_step*TURN_RATE,max_step*TURN_RATE)


func _walk(delta: float) -> void:
	if step >= route.size():
		_arrive()
		return
	var target := route[step]
	var flat := Vector3(target.x - pongo.position.x,0.0,target.z - pongo.position.z)
	var dist := flat.length()
	if dist < 0.12:
		step += 1
		return
	var want := atan2(flat.x,flat.z)
	var diff := absf(wrapf(want - heading,-PI,PI))
	heading = _turn_to(heading,want,delta)
	var speed_goal := WALK_SPEED*clampf(1.0 - diff/1.6,0.0,1.0)
	# Slows into the last point so he stops, not skids.
	if step == route.size() - 1:
		speed_goal = minf(speed_goal,maxf(0.25,dist*1.4))
	speed_now = move_toward(speed_now,speed_goal,2.0*delta)
	pongo.position += Vector3(sin(heading),0.0,cos(heading))*speed_now*delta
	pongo.set_locomotion(speed_now)


func _arrive() -> void:
	if working:
		heading = spot_face
		pongo.rotation.y = heading
		_begin_work()
		return
	state = "wait"
	speed_now = 0.0
	pongo.set_locomotion(0.0)
	pongo.play("idle",0.3)
	home = pongo.position
	wait_left = rng.randf_range(1.8,4.2)
	if spot_kind == "building":
		pongo.play("inspect",0.3)
		wait_left = 3.0
	elif rng.randf() < 0.5:
		pongo.play(["stretch","scratch","startle"][rng.randi() % 3],0.3)
		wait_left = 3.0
	pongo.reactions_enabled = true


func _on_event(name: String, at: Vector3) -> void:
	match name:
		"victory_land", "land":
			if map.polish:
				map.polish.dust_puff(Vector3(at.x,0.05,at.z),0.45)
		"impact":
			if state == "work" and map.polish:
				map.polish.dust_puff(Vector3(at.x,0.05,at.z),0.8)
				map.sounds.play_event("hammer")
		"hammer_appear":
			if map.polish:
				map.polish.sparkle_burst(at,Color("#ffe27a"),0.5)


## ---- Lending Pongo (the attack) -----------------------------------------------------------------------------

## The attack takes the one Pongo: the patrol stops and remembers where he was.
func take() -> Node3D:
	suspended = true
	home = pongo.position
	home_heading = heading
	pongo.reactions_enabled = false
	pongo.set_locomotion(0.0)
	return pongo


## Back in the village at the place he left (or the nearest free place), idle, then walking again.
func give_back() -> void:
	if pongo.get_parent() != map:
		if pongo.get_parent():
			pongo.get_parent().remove_child(pongo)
		map.add_child(pongo)
	pongo.show_hammer(false,false)
	pongo.put_hammer_away()
	pongo.position = _spot_near(Vector2(home.x,home.z))
	heading = home_heading
	pongo.rotation.y = heading
	pongo.scale = Vector3.ONE
	pongo.visible = true
	pongo.reactions_enabled = true
	suspended = false
	spot_kind = ""
	_new_wait(2.0)


func is_suspended() -> bool:
	return suspended


## The upgrade cameo: Pongo goes to the building, hammers the ground beside it twice and overdoes the
## last blow, then cheers and goes back to wandering. Only if he is free (not lent to an attack).
func work_at(slot: int) -> void:
	if suspended or pongo == null or slot < 0 or slot >= building_spots.size():
		return
	route = _route_to(pongo.position,building_spots[slot])
	if route.is_empty() and pongo.position.distance_to(building_spots[slot]) > 0.6:
		return
	step = 0
	spot_kind = "building"
	spot_face = building_faces[slot]
	state = "walk"
	working = true
	pongo.reactions_enabled = false
	pongo.play("walk",0.25)


var working := false
var work_queue: Array = []
var work_clock := 0.0
var work_length := 0.0


func _begin_work() -> void:
	state = "work"
	working = false
	pongo.set_locomotion(0.0)
	work_queue = [
		["equip",{},1.0],
		["anticipate",{"duration": 0.7,"hold": 0.1},0.8],["smash",{},0.62],
		["anticipate",{"duration": 0.7,"hold": 0.1},0.8],["smash",{},0.62],
		["anticipate",{"duration": 1.0,"hold": 0.5},1.5],["smash",{"down": 0.2,"stop": 0.3},0.75],
		["recover",{},1.0],["victory",{},1.9]]
	_next_work()


func _next_work() -> void:
	if work_queue.is_empty():
		_new_wait(2.5)
		pongo.reactions_enabled = true
		return
	var item: Array = work_queue.pop_front()
	pongo.play(str(item[0]),0.3 if str(item[0]) != "smash" else 0.0,item[1])
	work_length = float(item[2])
	work_clock = 0.0


func debug_state() -> Dictionary:
	return {"state": state, "kind": spot_kind, "position": pongo.position if pongo else Vector3.ZERO, "route": route.size(), "reachable": reachable_cells.size()}
