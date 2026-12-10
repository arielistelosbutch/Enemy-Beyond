class_name AlienAim
extends RefCounted
## (2026-11-30, Ari: „všem vyšším rasám bych upravil animace držení a střelby, jako u vojáků")
## Ari's afk aliens with a two-handed gun (Ještěřan, its commander, the Bijec) hold the gun as their
## movement holds it - the barrel goes wherever the clip points, over the target's head or into the
## ground, and a shot only plays the clip. Like the soldiers (player._shoulder_gun): in a fight the
## gun turns to the target about the right shoulder (the chest bends a part of the way), both hands
## follow it (two-bone IK on the afk bones), and each shot kicks it back into the shoulder; out of a
## fight the gun sits a little lower, ready (the clip's own carry, pointed slightly down ahead).
## One-handed floaters (Levit, Mysloděj): the right arm reaches the gun out to the target.
## Only the picture: every computer does it itself from the synchronized alert/target.

const TWO_HAND := ["jestetan", "jestetan_velitel", "bijec"]
const ONE_HAND := ["levit", "levit_velitel", "myslodej"]
## (2026-11-30, Ari: „Dej jim na všechny zbraně co umí držení jednou rukou, jsou to přeci jen obrovská
## hovada") - the Bijec holds every gun in its right hand only: out of a fight it hangs at its side,
## in a fight a minigun / cannon fires from the hip, the rocket tube rests on the shoulder, a rifle
## goes out at arm's length; the left arm hangs free and swings with the walk.
const BIG_ONE := ["bijec"]
const BIG_SWING := 0.14       # the free left hand's swing ahead/back at a walk (× shoulder unit)
## (2026-11-30, 3rd round, Ari: „zbraň jim prochází tělem… Bijec je velký, překvapivě rychlý drsňák,
## který zvedne obouruční zbraň v jedné ruce a pálí. Ještěřan je masivní, pomalý, ale velký") - the
## guns are bigger in these hands (GUN_K), they stay out of the body (the Ještěřan's huge chest: the
## stock under the right arm, outside the ribs, the gun at the belly; the Bijec's: out at the right
## side, clear of the thigh and the pauldron), the Ještěřan raises it slowly and barely kicks, the
## Bijec snaps it up and the shot jolts its arm. Test: alholdshot "in N/depth" (gun samples inside
## the body, CPU-skinned).
const GUN_K := {"jestetan": 1.3, "jestetan_velitel": 1.3, "bijec": 1.25}
const RACE_IN := {"jestetan": 0.45, "jestetan_velitel": 0.42, "bijec": 0.1}     # s to bring it up
const RACE_KICK := {"jestetan": 0.55, "jestetan_velitel": 0.55, "bijec": 1.5}
const LIZARD := ["jestetan", "jestetan_velitel"]
const BEND := 0.4             # of the aim's pitch, the chest takes this much
const READY_DOWN := 0.22      # out of a fight: the barrel this much below ahead (rad)
const IN_TIME := 0.18         # s to bring the gun up
const KICK_BACK := 0.07       # m into the shoulder per shot (× size)
const KICK_UP := 0.09         # rad
## The butt behind the right-hand grip (m, the gun models' own length behind the grip, Blender -Y).
const SHOULDER := {"a_rifle": 0.19}
const SHOULDER_IN := 0.07     # the pocket: a little in from the shoulder joint and below it
const SHOULDER_DOWN := 0.05
const NO_AIM := ["attack", "attack_2", "attack_3", "roar", "turn", "turn_l", "turn_r", "psi"]

static func off() -> bool:
	return Game.cmd_arg("noalaim", "") == "1"

## (2026-11-30, 2nd round, Ari: „Udělej to držení zbraní a palbu svou jako u vojáků") - the gun is
## always held by this code, not by the clip (as player._shoulder_gun / _carry_on): the clip only
## moves the body, the gun sits in a fixed hold about the right shoulder and both hands are put on
## it (two-bone IK) with one grip taken from the calm standing (so the hands do not swim with the
## walk). Out of a fight: low ready - a rifle's butt in the shoulder, the barrel down and across the
## body; a heavy gun at the hip, the barrel ahead and a little down; the rocket tube low across the
## belly. In a fight: the barrel to the target (a rifle and the tube up at the shoulder, the heavy
## ones from the hip, their pitch limited), each shot kicks. --oldalhold=1 = the 1st round (the clip
## carries it out of a fight).
const MODE := {"a_rifle": "rifle", "a_mg": "rifle", "a_pistol": "rifle", "a_rocket": "tube",
	"a_heavy": "hip", "a_minigun": "hip", "a_cannon": "hip"}
## [down at a walk, down at a run, across to the left] out of a fight (rad)
const CARRY := {"rifle": [0.32, 0.45, 0.24], "tube": [0.2, 0.28, 0.12], "hip": [0.12, 0.2, 0.06], "one": [0.4, 0.5, 0.05],
	"big_hip": [0.3, 0.42, 0.0], "big_tube": [0.3, 0.42, 0.0], "big_one": [0.4, 0.52, 0.0],
	"lz": [0.3, 0.38, -0.2], "lzh": [0.08, 0.14, -0.22], "lz_tube": [0.3, 0.38, 0.1]}
const HIP_PITCH := 0.45       # the heavy guns from the hip: how far up/down they follow the target
const UNIT := 0.36            # the soldier's shoulder width: the offsets below are in these
const PROC_IN := 0.2          # s to take the gun from the clip (after a blow, a roar...)
const CALM := ["idle", "aim"]

static func old_hold() -> bool:
	return Game.cmd_arg("oldalhold", "") == "1"

const ALT_BONE := {"upperarm_r": "arm_1_r", "lowerarm_r": "arm_2_r", "upperarm_l": "arm_1_l", "lowerarm_l": "arm_2_l", "spine_03": "spine_2"}
static func _bones(rig: Skeleton3D) -> Dictionary:
	if rig.has_meta("eb_aim_bones"):
		return rig.get_meta("eb_aim_bones")
	var d := {}
	for n in ["hand_r", "hand_l", "upperarm_r", "lowerarm_r", "upperarm_l", "lowerarm_l", "spine_03"]:
		d[n] = rig.find_bone(n)
		if d[n] < 0 and ALT_BONE.has(n):      # (the Levit's / Mysloděj's own skeleton)
			d[n] = rig.find_bone(ALT_BONE[n])
	rig.set_meta("eb_aim_bones", d)
	return d

## The gun's length behind the grip (the holder's +Z), in the holder's space.
static func _butt(a: Node) -> float:
	if a.has_meta("aim_butt"):
		return a.get_meta("aim_butt")
	var back := 0.0
	var front := 0.0
	if a.hand_gun:
		var inv: Transform3D = a.hand_gun.global_transform.affine_inverse()
		for mi in a.hand_gun.find_children("*", "MeshInstance3D", true, false):
			var bb: AABB = (inv * (mi as MeshInstance3D).global_transform) * (mi as MeshInstance3D).get_aabb()
			back = maxf(back, bb.end.z)
			front = minf(front, bb.position.z)
	var b := clampf(back, 0.05, 0.6)
	a.set_meta("aim_butt", b)
	a.set_meta("aim_front", -front)
	return b

## Called after the frame's pose (alien._afk_gun_pose). Returns the gun's transform, or null = the old way.
static func pose(a: Node, rig: Skeleton3D, delta: float):
	jaw(a, rig, delta)
	if off() or a.dead:
		a.set_meta("aim_p", 0.0)
		return null
	if old_hold():
		return _pose_old(a, rig, delta)
	var race: String = a.race
	var two: bool = race in TWO_HAND
	if not two and not race in ONE_HAND:
		return null
	var B := _bones(rig)
	var ri: int = B["hand_r"]
	var li: int = B["hand_l"]
	var ui: int = B["upperarm_r"]
	var fi: int = B["lowerarm_r"]
	var uli: int = B["upperarm_l"]
	var fli: int = B["lowerarm_l"]
	var si: int = B["spine_03"]
	if ri < 0 or ui < 0 or fi < 0:
		return null
	var cur: String = String(a.anim.current_animation) if a.anim else ""
	var busy: bool = cur in NO_AIM or cur.begins_with("hit") or cur.begins_with("death") or a._tele_anim_t > 0.0
	var fighting: bool = a.alert and is_instance_valid(a.target) and not busy
	var k: float = move_toward(a.get_meta("aim_k", 0.0), 1.0 if fighting else 0.0, delta / float(RACE_IN.get(race, IN_TIME)))
	a.set_meta("aim_k", k)
	var pk: float = move_toward(a.get_meta("aim_p", 0.0), 0.0 if busy else 1.0, delta / PROC_IN)
	a.set_meta("aim_p", pk)
	var kick: float = maxf(0.0, a.get_meta("aim_kick", 0.0) - delta * 7.0)
	a.set_meta("aim_kick", kick)
	var X := rig.global_transform
	var facing: Basis = (a as Node3D).global_transform.basis
	var sc: Vector3 = a.body.global_transform.basis.get_scale()
	var clip: Transform3D = a.afk_hold_xform(rig, race, facing, sc, null)
	if pk <= 0.0:
		return null
	var gid := String(a._hand_gun_id)
	var big: bool = race in BIG_ONE
	var mode: String = MODE.get(gid, "rifle") if two else "one"
	if big:
		mode = "big_hip"      # (Ari: every gun at the waist, the arm hanging down onto the grip, fired from there)
	elif race in LIZARD:
		mode = "lz" if mode == "rifle" else "lzh"      # (a tube on its shoulder hits the long snout: from under the arm too)
	var gk: float = GUN_K.get(race, 1.0)
	# the grip of both hands on the gun, from the calm standing (once): the clip's hands relative to
	# its own gun; until then this frame's
	var grip = a.get_meta("aim_grip") if a.has_meta("aim_grip") else null
	var hr_l := clip.affine_inverse() * (X * rig.get_bone_global_pose(ri))
	var hl_l := clip.affine_inverse() * (X * rig.get_bone_global_pose(li)) if li >= 0 else Transform3D()
	if grip == null and cur in CALM:
		grip = [hr_l, hl_l]
		a.set_meta("aim_grip", grip)
	if grip != null:
		hr_l = grip[0]
		hl_l = grip[1]
	var ahead := -facing.z.normalized()
	var right := facing.x.normalized()
	var up := Vector3.UP
	var sh0 := X * rig.get_bone_global_pose(ui).origin
	var u := UNIT
	if uli >= 0:
		u = maxf(0.12, sh0.distance_to(X * rig.get_bone_global_pose(uli).origin))
	u /= UNIT
	# where it should point in a fight
	var tdir := ahead
	var has_t := false
	var tpos := Vector3.ZERO
	if fighting:
		var tp: Vector3 = a.target.global_position + Vector3(0, 1.15, 0)
		if a.target.has_method("peek_point"):
			tp = a.target.peek_point()
		tpos = tp
		var to := tp - sh0
		if to.length() > 0.6 and to.normalized().dot(ahead) > 0.2:
			tdir = to.normalized()
			has_t = true
	if (mode == "hip" or mode == "big_hip") and has_t:
		var hp := HIP_PITCH * (1.6 if big else 1.0)     # (the Bijec swings its whole arm: more up/down)
		var pit := clampf(asin(clampf(tdir.y, -0.99, 0.99)), -hp, hp)
		var fl := Vector3(tdir.x, 0, tdir.z).normalized()
		tdir = (fl * cos(pit) + up * sin(pit)).normalized()
	# the chest bends a part of the aim's pitch (the shoulder goes with it)
	if si >= 0 and k > 0.0 and has_t and mode != "hip" and mode != "big_hip":
		var pitch := asin(clampf(tdir.y, -0.9, 0.9))
		var axis := (X.basis.inverse() * right).normalized()
		var g := rig.get_bone_global_pose(si)
		var nb := Basis(Quaternion(axis, -pitch * BEND * k)) * g.basis
		var pg := rig.get_bone_global_pose(rig.get_bone_parent(si))
		rig.set_bone_pose_rotation(si, (pg.basis.inverse() * nb).get_rotation_quaternion())
	var S := X * rig.get_bone_global_pose(ui).origin
	var run: bool = float(a._speed) > 2.4
	var cv: Array = CARRY[mode]
	var down: float = cv[1] if run else cv[0]
	var flat := ahead
	var rdir: Vector3 = (flat.rotated(up, float(cv[2])) * cos(down) + Vector3.DOWN * sin(down)).normalized()
	var butt := _butt(a) * sc.x * gk
	var ready := _hold(mode, false, S, rdir, right, ahead, u, butt, sc)
	if mode in HANG:
		# hanging in the right hand: the hand straight down along this direction at the arm's length,
		# the gun where that hand holds it
		var arm := (X * rig.get_bone_global_pose(fi).origin).distance_to(S) + (X * rig.get_bone_global_pose(ri).origin).distance_to(X * rig.get_bone_global_pose(fi).origin)
		var hv := _tv("lzlow", LZ_LOW) if mode.begins_with("lz") else (_tv("onelow", ONE_LOW) if mode == "one" else _tv("biglow", BIG_LOW))
		var hd: Vector3 = (right * hv[0] + Vector3.DOWN * hv[1] + ahead * hv[2]).normalized()
		var H := S + hd * arm * 0.94
		ready.origin = H - ready.basis.orthonormalized().scaled(sc * gk) * hr_l.origin
	var aimx := _hold(mode, true, S, tdir, right, ahead, u, butt, sc) if has_t else ready
	if (mode == "big_hip" or mode == "one") and has_t:
		# the Bijec fires from the waist: the arm hangs down onto the grip, the barrel to the target
		# (the Levit and Mysloděj: the hand ahead of the hip, elbow bent, not the arm rigid at the face)
		var one := mode == "one"
		var arm2 := (X * rig.get_bone_global_pose(fi).origin).distance_to(S) + (X * rig.get_bone_global_pose(ri).origin).distance_to(X * rig.get_bone_global_pose(fi).origin)
		var ha := _tv("oneaim", ONE_AIM) if one else _tv("bigaim", BIG_AIM)
		var hd2: Vector3 = (right * ha[0] + Vector3.DOWN * ha[1] + ahead * ha[2]).normalized()
		var H2 := S + hd2 * arm2 * 0.94
		# (from the waist: point the barrel from the hand to the target, not parallel to the shoulder's line)
		var td2 := (tpos - H2).normalized()
		if td2.dot(ahead) > 0.2:
			var hp2 := ONE_PITCH if one else HIP_PITCH * 1.6
			var pit2 := clampf(asin(clampf(td2.y, -0.99, 0.99)), -hp2, hp2)
			var fl2 := Vector3(td2.x, 0, td2.z).normalized()
			td2 = (fl2 * cos(pit2) + up * sin(pit2)).normalized()
			aimx.basis = Basis.looking_at(td2, Vector3.UP)
		aimx.origin = H2 - aimx.basis.orthonormalized().scaled(sc * gk) * hr_l.origin
	if mode.begins_with("lz") and has_t:      # the right hand on the place, the gun wherever its grip puts it
		aimx.origin -= aimx.basis.orthonormalized().scaled(sc * gk) * hr_l.origin
	var gun := Transform3D(ready.basis.slerp(aimx.basis, k), ready.origin.lerp(aimx.origin, k))
	if kick > 0.0:
		var kk := kick * (0.5 if mode == "hip" or mode == "big_hip" else 1.0) * float(RACE_KICK.get(race, 1.0))
		gun.origin -= (-gun.basis.z.normalized()) * KICK_BACK * kk * u
		gun.basis = Basis(gun.basis.x.normalized(), KICK_UP * kk) * gun.basis
	if pk < 1.0:
		var g2 := Transform3D(clip.basis.orthonormalized().slerp(gun.basis.orthonormalized(), pk), clip.origin.lerp(gun.origin, pk))
		gun = g2
	gun.basis = gun.basis.orthonormalized().scaled(sc * gk)
	# the hands onto it; the left one slides back along the barrel when the arm is too short
	var rw := gun * hr_l
	if Game.cmd_arg("aimgeo", "") == "1" and Engine.get_process_frames() % 60 == 0:
		var la := (X * rig.get_bone_global_pose(fi).origin).distance_to(S) + (X * rig.get_bone_global_pose(ri).origin).distance_to(X * rig.get_bone_global_pose(fi).origin)
		var lsx := X * rig.get_bone_global_pose(uli).origin if uli >= 0 else S
		print("AIMGEO %s mode %s u %.2f arm %.2f grip_r %.2f grip_l_from_lsh %.2f hr_l %s hl_l %s butt %.2f" % [race, mode, u * UNIT, la, rw.origin.distance_to(S), (gun * hl_l).origin.distance_to(lsx), hr_l.origin, hl_l.origin, butt])
	var hip := mode == "hip" or mode == "big_hip" or mode.begins_with("lz") or (mode == "tube" or mode == "lz_tube" or big) and k < 0.5
	_reach(rig, ui, fi, ri, rw, right * 0.5 + Vector3.DOWN + (-ahead * 0.6 if hip else Vector3.ZERO))
	if (big or mode == "one") and li >= 0 and uli >= 0 and fli >= 0:
		# (Ari: the left arm hangs loose at its side and swings with the steps, off the gun)
		if Game.cmd_arg("bigleft", "") == "free":
			_free_left(a, rig, uli, fli, li, right, ahead, u, pk, delta)
		else:
			_swing_left(a, rig, uli, fli, li, right, ahead, pk, delta)
	elif two and li >= 0 and uli >= 0 and fli >= 0:
		var lw := gun * hl_l
		var ls := X * rig.get_bone_global_pose(uli).origin
		var reach := (X * rig.get_bone_global_pose(fli).origin).distance_to(ls) + (X * rig.get_bone_global_pose(li).origin).distance_to(X * rig.get_bone_global_pose(fli).origin)
		var over := lw.origin.distance_to(ls) - reach * 0.97
		if over > 0.0:
			# (the Ještěřan's short arms: its left hand takes the gun as near the grip as it must)
			var cap := 0.25 * u if not race in LIZARD else maxf(0.0, (gun * hl_l).origin.distance_to(rw.origin) - 0.12)
			lw.origin -= (-gun.basis.z.normalized()) * minf(over * 1.2, cap)
		if race in LIZARD:
			# out of a fight the Ještěřan carries the gun in its right hand at its side, the left arm
			# swinging; the left hand comes onto the gun as it slowly raises it
			var ks := smoothstep(0.25, 0.85, k)
			if ks < 1.0:
				var fw := _free_left_xf(a, rig, uli, li, right, ahead, u, 1.0, delta)
				# (2026-12-10: the hand's pose carries the model's scale - slerp wants pure rotations)
				lw = Transform3D(fw.basis.orthonormalized().slerp(lw.basis.orthonormalized(), ks), fw.origin.lerp(lw.origin, ks))
		_reach(rig, uli, fli, li, lw, -right * 0.6 + Vector3.DOWN)
	if Game.cmd_arg("aimdbg", "") == "1":
		var rh := X * rig.get_bone_global_pose(ri).origin
		var lh := (X * rig.get_bone_global_pose(li).origin) if li >= 0 else Vector3.ZERO
		a.set_meta("aim_dbg", [rad_to_deg((-gun.basis.z).angle_to(tdir)), rh.distance_to(rw.origin),
			lh.distance_to((gun * hl_l).origin) if two and not big else 0.0, k, fighting, mode])
	return gun

## The gun's place (unscaled basis): grip origin, barrel along -Z toward `dir`.
static func _hold(mode: String, aim: bool, S: Vector3, dir: Vector3, right: Vector3, ahead: Vector3, u: float, butt: float, sc: Vector3) -> Transform3D:
	var inward := -right
	var o := S
	match mode:
		"rifle":
			# the butt in the pocket a little in from the shoulder joint, below it
			o = S + inward * SHOULDER_IN * u + Vector3.DOWN * SHOULDER_DOWN * u + dir * butt
		"tube":
			if aim:     # on the shoulder: the tube's axis over it, the right hand ahead of it
				o = S + Vector3.UP * 0.07 * u + inward * 0.02 * u + dir * 0.24 * u
			else:       # low across the belly
				o = S + Vector3.DOWN * 0.36 * u + ahead * 0.22 * u + inward * 0.06 * u
		"hip":
			o = S + Vector3.DOWN * 0.44 * u + ahead * 0.16 * u + right * 0.02 * u
		"lz", "lzh", "lz_tube":
			if mode == "lz_tube" and aim:     # the tube on the shoulder, out past the neck frill
				var lt := _tv("lztube", LZ_TUBE)
				o = S + Vector3.UP * lt[1] * u + right * lt[0] * u + dir * lt[2] * u
			elif not aim:     # carried in the right hand at its side
				var ll := _tv("lzlow", LZ_LOW)
				o = S + Vector3.DOWN * ll[1] * u + ahead * ll[2] * u + right * ll[0] * u
			else:       # the stock under the right arm, outside the ribs; the barrel from there
				var lp := _tv("lzp", LZ_POCKET)
				o = S + right * lp[0] * u + Vector3.DOWN * lp[1] * u + ahead * lp[2] * u + dir * LZ_REACH * u
		"big_hip":
			if aim:     # from the hip, the forearm under it
				o = S + Vector3.DOWN * 0.38 * u + ahead * 0.3 * u + right * 0.07 * u
			else:
				o = _big_low(S, right, ahead, u)
		"big_tube":
			if aim:     # one-handed out at the right, chest high, clear of the pauldron
				var bt := _tv("bigtube", BIG_TUBE)
				o = S + right * bt[0] * u + Vector3.DOWN * bt[1] * u + dir * bt[2] * u
			else:
				o = _big_low(S, right, ahead, u)
		"big_one":
			if aim:     # at arm's length, like a pistol
				o = S + dir * 0.45 * u + Vector3.DOWN * 0.2 * u + right * 0.1 * u
			else:
				o = _big_low(S, right, ahead, u)
		"one":
			if aim:     # the arm out to the target
				o = S + dir * 0.62 * u + Vector3.DOWN * 0.04 * u
			else:
				o = S + Vector3.DOWN * 0.34 * u + ahead * 0.26 * u
	var upv := Vector3.UP
	if absf(dir.dot(upv)) > 0.95:
		upv = ahead
	return Transform3D(Basis.looking_at(dir, upv), o)

## The Ještěřan's stock pocket from its right shoulder joint (× shoulder unit): out, down, ahead.
const LZ_POCKET := [0.08, 0.12, 0.15]
const LZ_REACH := 0.2     # the right hand this far along the barrel from the pocket (the gun placed by its grip)
const LZ_TUBE := [0.25, 0.12, 0.2]
const LZ_LOW := [0.6, 1.0, 0.15]       # out of a fight, the right hand at its side: out, down, ahead (a direction)
const HANG := ["lz", "lzh", "lz_tube", "big_hip", "big_tube", "big_one", "one"]      # out, up, along the tube
## The Bijec: the gun hanging at its side, out, down, ahead (× shoulder unit).
const BIG_LOW := [0.4, 1.0, 0.42]      # (a direction, as LZ_LOW)
static func _big_low(S: Vector3, right: Vector3, ahead: Vector3, u: float) -> Vector3:
	var bl := _tv("biglow", BIG_LOW)
	return S + Vector3.DOWN * bl[1] * u + ahead * bl[2] * u + right * bl[0] * u

## The Levit / Mysloděj (one-handed rifle): out of a fight hanging at the right side, in a fight the
## hand ahead of the hip with the elbow bent (a direction from the shoulder: out, down, ahead).
const ONE_LOW := [0.35, 1.0, 0.25]
const ONE_AIM := [0.3, 0.75, 0.85]
const ONE_PITCH := 0.8
const BIG_AIM := [0.5, 1.0, 0.45]      # the Bijec firing: the right hand at the waist (a direction from the shoulder)
const BIG_TUBE := [0.3, -0.1, 0.45]    # the Bijec's tube in a fight: out, down, along
## Tests may override a tuple: --lzp=0.3,0.45,0.25
static var TUNE := {}
static func _tv(key: String, d: Array) -> Array:
	if TUNE.has(key):
		return TUNE[key]
	var v := Game.cmd_arg(key, "")
	if v == "" or Game.autotest() == "":
		return d
	var r := []
	for x in v.split(","):
		r.append(float(x))
	return r

## The Bijec's free left arm: hangs at its side, swinging against the walk (blended with the clip by pk).
static func _free_left(a: Node, rig: Skeleton3D, uli: int, fli: int, li: int, right: Vector3, ahead: Vector3, u: float, pk: float, delta: float) -> void:
	var lw := _free_left_xf(a, rig, uli, li, right, ahead, u, pk, delta)
	_reach(rig, uli, fli, li, lw, -right * 0.4 - ahead + Vector3.DOWN * 0.2)
	if pk > 0.0:     # a straight wrist (the rest's turn against the forearm)
		var rest: Quaternion = rig.get_bone_rest(li).basis.get_rotation_quaternion()
		rig.set_bone_pose_rotation(li, rig.get_bone_pose_rotation(li).slerp(rest, pk))

## The Bijec's left arm hanging loose: the upper arm down beside the body, swung against the left
## leg of the walk clip (so it keeps the rhythm of the steps), the elbow a little bent, more on the
## forward swing. Pure rotations (FK), the hand stays as the clip has it against the forearm.
const SWING_GAIN := 1.1       # the arm's swing (rad) per the left thigh's forward lean (its sine)
const SWING_MAX := 0.45
const SWING_REST := 0.06      # at rest the arm hangs a touch forward
const SWING_OUT := 0.2        # the arm off the side (rad): clear of the bulky hip and the thigh
const SWING_ELBOW := [0.22, 0.55]    # the bend at rest, + per forward swing
static func _swing_left(a: Node, rig: Skeleton3D, uli: int, fli: int, li: int, right: Vector3, ahead: Vector3, pk: float, delta: float) -> void:
	if pk <= 0.0:
		return
	var X := rig.global_transform
	var Bi := X.basis.inverse()
	# the stride: how far the left thigh is ahead of the right one (the crouch leans both alike)
	var lean := 0.0
	for side in [["thigh_l", "calf_l", 1.0], ["thigh_r", "calf_r", -1.0]]:
		var ti := rig.find_bone(side[0])
		var ci := rig.find_bone(side[1])
		if ti >= 0 and ci >= 0:
			var leg: Vector3 = X.basis * (rig.get_bone_global_pose(ci).origin - rig.get_bone_global_pose(ti).origin)
			if leg.length() > 0.001:
				lean += float(side[2]) * 0.5 * leg.normalized().dot(ahead)
	var legs := rig.find_bone("thigh_l") >= 0
	if not legs:     # (the floaters: a slow drift of the arm with the speed, no steps to follow)
		var ph: float = fmod(a.get_meta("aim_drift", 0.0) + delta * (1.4 + float(a._speed) * 0.8), TAU)
		a.set_meta("aim_drift", ph)
		lean = -sin(ph) * clampf(0.12 + float(a._speed) * 0.08, 0.0, 0.3) / SWING_GAIN
	var want_sw := clampf(SWING_REST - lean * SWING_GAIN, -SWING_MAX, SWING_MAX)
	var sw: float = a.get_meta("aim_lswing", want_sw)
	sw = lerpf(sw, want_sw, clampf(delta * 14.0, 0.0, 1.0))
	a.set_meta("aim_lswing", sw)
	if Game.cmd_arg("aimgeo", "") == "1" and Engine.get_process_frames() % 6 == 0:
		print("LSWING sw %.2f stride %.2f spd %.1f" % [sw, lean, float(a._speed)])
	var left := -right.normalized()
	var arm := (Vector3.DOWN * cos(SWING_OUT) + left * sin(SWING_OUT)).normalized()
	arm = (arm * cos(sw) + ahead * sin(sw)).normalized()      # + = forward
	var bend := float(SWING_ELBOW[0]) + maxf(0.0, sw) * float(SWING_ELBOW[1])
	var fw := (ahead - arm * ahead.dot(arm)).normalized()
	var fore := (arm * cos(bend) + fw * sin(bend)).normalized()
	var su := rig.get_bone_global_pose(uli)
	var sf := rig.get_bone_global_pose(fli)
	var cur_u := sf.origin - su.origin
	var want_u := cur_u.normalized().slerp((Bi * arm).normalized(), pk)
	_turn(rig, uli, cur_u, want_u)
	sf = rig.get_bone_global_pose(fli)
	var sh := rig.get_bone_global_pose(li)
	var cur_f := sh.origin - sf.origin
	var want_f := cur_f.normalized().slerp((Bi * fore).normalized(), pk)
	_turn(rig, fli, cur_f, want_f)

## Where the free left hand hangs this frame (the swing phase advances).
static func _free_left_xf(a: Node, rig: Skeleton3D, uli: int, li: int, right: Vector3, ahead: Vector3, u: float, pk: float, delta: float) -> Transform3D:
	var X := rig.global_transform
	var spd: float = float(a._speed)
	var ph: float = fmod(a.get_meta("aim_swing", 0.0) + delta * spd * 2.4, TAU)
	a.set_meta("aim_swing", ph)
	var amp := clampf(spd / 2.0, 0.0, 1.4) * BIG_SWING * u
	var ls := X * rig.get_bone_global_pose(uli).origin
	var hang: float = 0.56 if not a.race in LIZARD else 0.4
	var want := ls + Vector3.DOWN * hang * u - right * 0.1 * u + ahead * (0.04 * u + sin(ph) * amp)
	var cur := X * rig.get_bone_global_pose(li)
	return Transform3D(cur.basis, cur.origin.lerp(want, pk))

## The 1st round (out of a fight the clip carries the gun) - kept for A/B (--oldalhold=1).
static func _pose_old(a: Node, rig: Skeleton3D, delta: float):

	var race: String = a.race
	var two: bool = race in TWO_HAND
	if not two and not race in ONE_HAND:
		return null
	var cur: String = String(a.anim.current_animation) if a.anim else ""
	var busy: bool = cur in NO_AIM or cur.begins_with("hit") or cur.begins_with("death") or a._tele_anim_t > 0.0
	var fighting: bool = a.alert and is_instance_valid(a.target) and not busy
	var want := 1.0 if fighting else 0.0
	var k: float = a.get_meta("aim_k", 0.0)
	k = move_toward(k, want, delta / IN_TIME)
	a.set_meta("aim_k", k)
	var kick: float = maxf(0.0, a.get_meta("aim_kick", 0.0) - delta * 7.0)
	a.set_meta("aim_kick", kick)
	if busy:
		return null
	var ri := rig.find_bone("hand_r")
	var li := rig.find_bone("hand_l")
	var ui := rig.find_bone("upperarm_r")
	var fi := rig.find_bone("lowerarm_r")
	var uli := rig.find_bone("upperarm_l")
	var fli := rig.find_bone("lowerarm_l")
	var si := rig.find_bone("spine_03")
	if ri < 0 or ui < 0 or fi < 0:
		return null
	var X := rig.global_transform
	var facing: Basis = (a as Node3D).global_transform.basis
	var sc: Vector3 = a.body.global_transform.basis.get_scale()
	var clip: Transform3D = a.afk_hold_xform(rig, race, facing, sc, null)
	var ahead := -facing.z.normalized()
	# the way the gun should point
	var dir := ahead
	if fighting:
		var tp: Vector3 = a.target.global_position + Vector3(0, 1.15, 0)
		if a.target.has_method("peek_point"):
			tp = a.target.peek_point()
		var sh := X * rig.get_bone_global_pose(ui).origin
		var to := tp - sh
		if to.length() > 0.6:
			dir = to.normalized()
		if dir.dot(ahead) < 0.2:            # (behind: it turns its body first)
			dir = ahead
	else:
		var cb: Vector3 = -clip.basis.z.normalized()
		var flat := Vector3(cb.x, 0, cb.z)
		if flat.length() < 0.2 or flat.normalized().dot(ahead) < 0.3:
			return null                     # the clip carries it some other way: leave it
		dir = (flat.normalized() * cos(READY_DOWN) + Vector3.DOWN * sin(READY_DOWN)).normalized()
	# the chest takes a part of the pitch
	if si >= 0 and k > 0.0:
		var pitch := asin(clampf(dir.y, -0.9, 0.9)) - asin(clampf((-clip.basis.z.normalized()).y, -0.9, 0.9))
		var axis := (X.basis.inverse() * facing.x).normalized()
		var g := rig.get_bone_global_pose(si)
		var nb := Basis(Quaternion(axis, -pitch * BEND * k)) * g.basis
		var pg := rig.get_bone_global_pose(rig.get_bone_parent(si))
		rig.set_bone_pose_rotation(si, (pg.basis.inverse() * nb).get_rotation_quaternion())
		clip = a.afk_hold_xform(rig, race, facing, sc, null)
	var hand_r_local := clip.affine_inverse() * (X * rig.get_bone_global_pose(ri))
	var hand_l_local := clip.affine_inverse() * (X * rig.get_bone_global_pose(li)) if li >= 0 else Transform3D()
	var cb2: Vector3 = -clip.basis.z.normalized()
	var amt := k if fighting else 1.0
	var q := Quaternion(cb2, dir).slerp(Quaternion(), 1.0 - amt) if cb2.dot(dir) > -0.99 else Quaternion()
	var pivot := X * rig.get_bone_global_pose(ui).origin
	var gun := Transform3D(Basis(q) * clip.basis, pivot + Basis(q) * (clip.origin - pivot))
	# a rifle goes into the shoulder (its butt against the right shoulder); the heavy plasma, the
	# minigun, the cannon stay at the hip where the clip carries them, only turned to the target
	if two and fighting and SHOULDER.has(String(a._hand_gun_id)):
		var size := sc.x
		var bar := -gun.basis.z.normalized()
		var inward := -facing.x.normalized()
		var sh_pt := pivot + inward * SHOULDER_IN * size + Vector3.DOWN * SHOULDER_DOWN * size
		var want_o := sh_pt + bar * float(SHOULDER[String(a._hand_gun_id)]) * size
		gun.origin = gun.origin.lerp(want_o, k)
	if kick > 0.0:
		var size := sc.x
		gun.origin -= (-gun.basis.z.normalized()) * KICK_BACK * kick * size
		gun.basis = Basis(gun.basis.x.normalized(), KICK_UP * kick) * gun.basis
	# the left hand must reach the fore grip: pulled in along the barrel when the arm is too short
	if two and li >= 0 and uli >= 0 and fli >= 0:
		var ls := X * rig.get_bone_global_pose(uli).origin
		var reach := (X * rig.get_bone_global_pose(fli).origin).distance_to(ls) + (X * rig.get_bone_global_pose(li).origin).distance_to(X * rig.get_bone_global_pose(fli).origin)
		var over := (gun * hand_l_local).origin.distance_to(ls) - reach * 0.97
		if over > 0.0:
			gun.origin -= (-gun.basis.z.normalized()) * minf(over * 1.3, 0.16)
	# the hands onto it
	var rw := gun * hand_r_local
	_reach(rig, ui, fi, ri, rw, facing.x * 0.5 + Vector3.DOWN)
	if two and li >= 0 and uli >= 0 and fli >= 0:
		var lw := gun * hand_l_local
		_reach(rig, uli, fli, li, lw, -facing.x * 0.6 + Vector3.DOWN)
	if Game.cmd_arg("aimdbg", "") == "1":
		var rh := X * rig.get_bone_global_pose(ri).origin
		var lh := (X * rig.get_bone_global_pose(li).origin) if li >= 0 else Vector3.ZERO
		a.set_meta("aim_dbg", [rad_to_deg((-gun.basis.z).angle_to(dir)), rh.distance_to(rw.origin),
			lh.distance_to((gun * hand_l_local).origin) if two else 0.0, k, fighting])
	return gun

static func shot(a: Node) -> void:
	a.set_meta("aim_kick", 1.0)
	a.set_meta("jaw_t", 1.2)

## (2026-11-30, Ari: „Může ten ještěřan zavírat tlamu, když není v bojovém módu?") The afk Ještěřan's
## jaws are modelled open; tools/blender/afk_jaw.py gives it a bone "jaw" at the hinge (rest = open).
## Out of a fight the mouth shuts; in a fight, a blow, a roar, a hit, a shot or dying it opens.
const JAW_OPEN := 0.5         # rad between the modelled (open) jaw and a shut one
const JAW_TIME := 0.25        # s to open / shut
const JAW_ROAR := ["attack", "attack_2", "attack_3", "roar"]
static func jaw(a: Node, rig: Skeleton3D, delta: float) -> void:
	var j: int
	if rig.has_meta("eb_jaw"):
		j = rig.get_meta("eb_jaw")
	else:
		j = rig.find_bone("jaw")
		rig.set_meta("eb_jaw", j)
	if j < 0:
		return
	var cur: String = String(a.anim.current_animation) if a.anim else ""
	var t: float = maxf(0.0, a.get_meta("jaw_t", 0.0) - delta)
	a.set_meta("jaw_t", t)
	var open: bool = a.dead or t > 0.0 or cur in JAW_ROAR or cur.begins_with("hit") or cur.begins_with("death") \
		or (a.alert and is_instance_valid(a.target))
	var shut: float = move_toward(a.get_meta("jaw_shut", 1.0), 0.0 if open else 1.0, delta / JAW_TIME)
	a.set_meta("jaw_shut", shut)
	var rest: Quaternion = rig.get_bone_rest(j).basis.get_rotation_quaternion()
	rig.set_bone_pose_rotation(j, rest * Quaternion(Vector3.RIGHT, -JAW_OPEN * shut))

## Two-bone reach on bones of any orientation: the upper arm and forearm turn their child onto the
## solved elbow / the wrist, then the hand takes the wanted world basis.
static func _reach(sk: Skeleton3D, u: int, f: int, h: int, want: Transform3D, pole: Vector3) -> void:
	var X := sk.global_transform
	var inv := X.affine_inverse()
	var su := sk.get_bone_global_pose(u)
	var sf := sk.get_bone_global_pose(f)
	var sh := sk.get_bone_global_pose(h)
	var s := su.origin
	var la := s.distance_to(sf.origin)
	var lb := sf.origin.distance_to(sh.origin)
	var t := inv * want.origin
	var d := t - s
	var dl := clampf(d.length(), absf(la - lb) + 0.001, (la + lb) * 0.999)
	var dn := d.normalized()
	var pl := (inv.basis * pole).normalized()
	var side := (pl - dn * pl.dot(dn))
	if side.length() < 0.001:
		side = (sf.origin - s) - dn * (sf.origin - s).dot(dn)
	side = side.normalized()
	var ca := clampf((la * la + dl * dl - lb * lb) / (2.0 * la * dl), -1.0, 1.0)
	var elbow := s + dn * la * ca + side * la * sqrt(1.0 - ca * ca)
	_turn(sk, u, sf.origin - s, elbow - s)
	sf = sk.get_bone_global_pose(f)
	sh = sk.get_bone_global_pose(h)
	_turn(sk, f, sh.origin - sf.origin, (s + dn * dl) - sf.origin)
	var hb := (inv.basis * want.basis).orthonormalized()
	var pg := sk.get_bone_global_pose(f)
	sk.set_bone_pose_rotation(h, (pg.basis.orthonormalized().inverse() * hb).get_rotation_quaternion())

static func _turn(sk: Skeleton3D, i: int, cur: Vector3, want: Vector3) -> void:
	if cur.length() < 0.0001 or want.length() < 0.0001:
		return
	var g := sk.get_bone_global_pose(i)
	var c := cur.normalized()
	var w := want.normalized()
	if c.dot(w) < -0.9999:
		return
	var nb := Basis(Quaternion(c, w)) * g.basis
	var p := sk.get_bone_parent(i)
	var pg := sk.get_bone_global_pose(p) if p >= 0 else Transform3D()
	sk.set_bone_pose_rotation(i, (pg.basis.inverse() * nb).get_rotation_quaternion())
