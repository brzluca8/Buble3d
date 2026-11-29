extends "res://scripts/board/part_rig.gd"
## Lerik's rig, Etapa 4.7.1A (rebuilt model, no backpack). Rigid parts, no skeleton: every part is a
## node of assets/board/lerik.glb pivoted about its joint (model space, before the board's 1.2 scale).
## Pose keys (radians unless noted; missing keys are neutral):
##   lift, lean, roll, twist, squash, shift_x, shift_z      root (part_rig.gd)
##   head_yaw, head_pitch, head_roll                         head: ears, face and goggles follow
##   arm_l, arm_r (swing), raise_l, raise_r                  shoulders
##   cross_l, cross_r                                        turn the arm towards the chest
##   reach_l, reach_r (0..1)                                  cartoon arm stretch (+0.36 m at 1) for
##                                                            reaching the goggles / bandana with the big head
##   leg_l, leg_r                                            hips
##   ear_l, ear_r, ear_back                                  ear flick (sideways) and fold back
##   blink (0..1), lid (0..1, half-closed focus), eye_wide (0..1)
##   look_x, look_y (-1..1)                                  pupils
##   brow_l, brow_r (-1..1 down/up), brow_tilt (-1 sad .. 1 frown)
##   mouth_open (0..1)                                       open mouth with tongue (0 = smile line)
##   goggles (0..1 over the eyes)
##   tail_pitch, tail_yaw, scarf                             tail and bandana point (secondary motion)
##   lantern (0/1)                                           optional lantern in the right glove
const NECK := Vector3(0,0.78,0)
const ELBOW_DROP := 0.165
const REACH := 0.36
const SHOULDER := Vector3(0.25,0.66,0.0)
const HIP := Vector3(0.115,0.34,0)
const EAR := Vector3(0.19,1.25,-0.01)
const EYES := Vector3(0,1.055,0.3)
const LID_TOP := Vector3(0,1.165,0.25)
const BROW := Vector3(0.133,1.182,0.266)
const MOUTH := Vector3(0,0.93,0.29)
const LENS := Vector3(0,1.322,0.234)
const GOGGLES_DOWN := Vector3(0,-0.267,0.136)
const STRAP_DOWN := Vector3(0,-0.2,0.0)
const TAIL := Vector3(0,0.33,-0.14)
const SCARF := Vector3(0,0.74,0.2)
## Resting upper lid (0 = eyes fully open).
const REST_LID := 0.06
const HEAD_PARTS := ["Cap","Ochi","Pupile","Pleoape","SprancenaStanga","SprancenaDreapta","Gura","GuraDeschisa","Ochelari","CureaOchelari","UrecheStanga","UrecheDreapta"]
@onready var head: Node3D = find_child("Cap",true,false)


func apply(pose: Dictionary) -> void:
	apply_root(pose)
	var arms := []
	for i in range(2):
		var side := -1.0 if i == 0 else 1.0
		var tag := "_l" if i == 0 else "_r"
		var lift := Basis(Vector3.BACK,side*(0.1 + v(pose,"raise" + tag)))
		var shoulder := SHOULDER*Vector3(side,1,1)
		# cross turns the arm towards the chest (hands on the bandana / together in front).
		var cross := Basis(Vector3.UP,-side*v(pose,"cross" + tag))
		var arm := hinge(shoulder,cross*lift*Basis(Vector3.RIGHT,v(pose,"arm" + tag)))
		# Reach stretches only the upper-arm tube; the hand slides out by the same length.
		var extra := REACH*clampf(v(pose,"reach" + tag),0.0,1.0)
		var stretch := Basis.from_scale(Vector3(1.0,1.0 + extra/ELBOW_DROP,1.0))
		set_part(["BratStang","BratDrept"][i],arm*Transform3D(stretch,shoulder - stretch*shoulder))
		var hand := arm.translated_local(Vector3(0,-extra,0))
		arms.append(hand)
		set_part(["ManaStanga","ManaDreapta"][i],hand)
		set_part(["PiciorStang","PiciorDrept"][i],hinge(HIP*Vector3(side,1,1),Basis(Vector3.RIGHT,v(pose,"leg" + tag))))
	var turn := Basis(Vector3.UP,v(pose,"head_yaw"))*Basis(Vector3.RIGHT,v(pose,"head_pitch"))*Basis(Vector3.BACK,v(pose,"head_roll"))
	var skull := hinge(NECK,turn)
	set_part("Cap",skull)
	for i in range(2):
		var side := -1.0 if i == 0 else 1.0
		var flick := v(pose,"ear_l" if i == 0 else "ear_r")
		var ear_turn := Basis(Vector3.BACK,-side*flick)*Basis(Vector3.RIGHT,-v(pose,"ear_back"))
		set_part(["UrecheStanga","UrecheDreapta"][i],skull*hinge(EAR*Vector3(side,1,1),ear_turn))
	# Eyes: a wide-open look scales the whole eye about its centre; lids close from the brow down.
	var wide := 1.0 + 0.16*clampf(v(pose,"eye_wide"),0.0,1.0)
	var eye_scale := Transform3D(Basis.from_scale(Vector3(wide,wide,1.0)),EYES - Basis.from_scale(Vector3(wide,wide,1.0))*EYES)
	set_part("Ochi",skull*eye_scale)
	var look := Vector3(0.024*clampf(v(pose,"look_x"),-1.0,1.0),0.02*clampf(v(pose,"look_y"),-1.0,1.0),0.0)
	set_part("Pupile",skull*eye_scale.translated(look))
	var closed := clampf(maxf(maxf(v(pose,"blink"),REST_LID + 0.6*v(pose,"lid")),0.0),0.02,1.0)
	var lid := Transform3D(Basis.from_scale(Vector3(1.0,closed,1.0)),LID_TOP - Basis.from_scale(Vector3(1.0,closed,1.0))*LID_TOP)
	set_part("Pleoape",skull*eye_scale*lid)
	for i in range(2):
		var side := -1.0 if i == 0 else 1.0
		var raise := clampf(v(pose,"brow_l" if i == 0 else "brow_r"),-1.0,1.0)
		var pivot := BROW*Vector3(side,1,1)
		var tilt := Basis(Vector3.BACK,side*0.38*clampf(v(pose,"brow_tilt"),-1.0,1.0))
		set_part(["SprancenaStanga","SprancenaDreapta"][i],skull*hinge(pivot,tilt).translated(Vector3(0,0.03*raise + 0.012*(wide - 1.0)/0.16,0)))
	set_part("Gura",skull)
	var open := clampf(v(pose,"mouth_open"),0.0,1.0)
	var mouth := Basis.from_scale(Vector3(0.6 + 0.4*open,maxf(0.001,open),maxf(0.001,open)))
	set_part("GuraDeschisa",skull*Transform3D(mouth,MOUTH - mouth*MOUTH))
	var down := clampf(v(pose,"goggles"),0.0,1.0)
	# goggles = 1 pulls the lenses down over the eyes (adventurer mode), 0 rests them on the forehead.
	set_part("Ochelari",skull*hinge(LENS,Basis(Vector3.RIGHT,0.5236*down)).translated(GOGGLES_DOWN*down))
	set_part("CureaOchelari",skull.translated(STRAP_DOWN*down) if down > 0.0 else skull)
	set_part("Coada",hinge(TAIL,Basis(Vector3.UP,v(pose,"tail_yaw"))*Basis(Vector3.RIGHT,v(pose,"tail_pitch"))))
	set_part("CapatEsarfa",hinge(SCARF,Basis(Vector3.RIGHT,-v(pose,"scarf"))*Basis(Vector3.BACK,0.25*v(pose,"scarf"))))
	var lantern := part("Felinar")
	if lantern:
		lantern.visible = v(pose,"lantern") > 0.5
		if lantern.visible:
			# Hangs from the right glove and keeps hanging straight down while the arm swings.
			var hand: Transform3D = arms[1]*Transform3D(Basis.IDENTITY,Vector3(0.3,0.355,0.06))
			lantern.transform = Transform3D(Basis.IDENTITY,hand.origin - Vector3(0.3,0.355,0.06))


## Compatibility with the Etapa 2 API (stride, crouch, cheer, glance), used by older tests and tools.
func pose(stride: float, crouch: float, cheer: float, glance := 0.0) -> void:
	apply({"lift": position.y - rest_position.y, "lean": rotation.x, "roll": rotation.z, "twist": rotation.y,
		"squash": 1.0 - scale.y/maxf(0.001,rest_scale.y),
		"arm_l": -stride*0.93 - 0.24*crouch, "arm_r": stride*0.93 - 0.24*crouch, "raise_l": cheer*2.0, "raise_r": cheer*2.0,
		"leg_l": stride*0.78 + crouch*0.33, "leg_r": -stride*0.78 + crouch*0.33,
		"head_yaw": glance, "head_pitch": crouch*0.20 - cheer*0.19, "head_roll": stride*0.07 + cheer*0.09,
		"mouth_open": cheer*0.7, "eye_wide": cheer*0.5})


## Simple breathing idle (kept for tools); the game uses LerikAnimator.
func idle(age: float) -> void:
	var breath := sin(age*2.35)
	var look := sin(age*0.83)*smoothstep(0.12,0.88,sin(age*0.49))
	apply({"lift": 0.004 + 0.015*breath, "lean": 0.012*breath, "twist": 0.025*look,
		"arm_l": -0.04*breath - 0.01, "arm_r": 0.04*breath - 0.01, "leg_l": 0.035*breath, "leg_r": -0.035*breath,
		"head_yaw": 0.27*look, "head_pitch": 0.009*(breath + 1.0), "head_roll": 0.003*breath, "look_x": 0.5*look})
