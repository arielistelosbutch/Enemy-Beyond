extends Node
## (2026-12-10, Ari: "ten pás z minigunu co vede na záda do batohu… když ho sundá na záda, pás se
## stáhne"; jen balistický minigun, laserový a plazmový ne) The ballistic minigun's ammo belt:
## an ammo can on the soldier's back (mg_pack.glb) and a belt of rounds (mg_link.glb, one MultiMesh)
## hanging from its feed throat to the box on the gun. Each shot moves the rounds one link towards
## the gun; the soldier's own belt shows how many rounds are left (the end of the belt comes out
## of the can). Slung on the back, the belt winds back into the can; drawn, it runs out again.
## Seen from outside by everybody, and in the eyes' view by the soldier himself (the belt rising
## from below into the gun). Every machine draws it from the synchronised held / held_back and
## the shot effect - nothing new over the network. A/B: --oldbelt=1 = no belt (player.gd).

const GUN := "minigun"
const PITCH := 0.0125                       # link to link (mg_link.glb)
const MAX_TP := 120
const MAX_FP := 56
const SAMPLES := 28
const FEED := Vector3(-0.12, -0.07, 0.13)    # the gun model: the rear face of its ammo box
const FEED_DIR := Vector3(0.1, -0.55, 1.0)   # the belt leaves it backwards and down
const EXIT := Vector3(0.19, -0.135, 0.1)     # the pack: the feed throat, low on the wearer's right
const EXIT_DIR := Vector3(1.0, -0.45, -0.25)
const PACK_AT := Vector3(0.0, 1.15, 0.125)   # body space: on the back, between the shoulder blades
const BACK_OUT := 0.16                       # the gun slung on the back sits over the can
const WIND := 0.35                           # seconds to wind the belt in / out
const FP_FROM := Vector3(0.16, -0.95, 0.05)  # the eyes' view: where the belt comes up from (camera)
const FP_DIR := Vector3(-0.15, 1.0, -0.55)
## (Ari: "jde skrz nohu, nemůže jít podél nohy kolem těla?") Outside the body the belt runs down
## from the can along the outside of the hip (past the hip joint, clear of the thigh) and only
## then forward to the gun. HIP_OUT/HIP_BACK/HIP_DOWN = the bend point from the hip joint.
const HIP_OUT := 0.2
const HIP_BACK := 0.05
const HIP_DOWN := 0.02
const HIP_OUT2 := 0.17                       # the second bend: out and in front of the thigh,
const HIP_FRONT := 0.17                      # so the belt comes to the gun from outside
const HIP_DOWN2 := 0.06
const LEG_R := 0.1                           # the test: a link nearer the leg bones is "in the leg"

var p: Node              # the soldier (player.gd)
var pack: Node3D
var tp: MultiMeshInstance3D
var fp: MultiMeshInstance3D
var ext := 0.0           # 0 = wound in, 1 = out to the gun
var _end_l := Vector3()  # pack space: where the belt end was when the gun was last in the hands
var _end_dl := Vector3(0, -1, 0)
var _fwd_l := Vector3(0, 0, -1)
var _shots := 0
var _fed := 0.0
var _on := false
var _bb0 := Transform3D()
var _bb_off := Vector3()
var _bb_moved := false
var _pts := PackedVector3Array()
var _len := PackedFloat32Array()
var _w2 := Vector3()

func _ready() -> void:
	name = "MgBelt"
	p = get_parent()
	var sk: Skeleton3D = p.get("_sk")
	var holder := Node3D.new()
	holder.name = "MgPack"
	var flip := Basis.from_scale(Vector3(-1, 1, 1))     # the body model is mirrored: undo it
	if sk and sk.find_bone("spine") >= 0:
		var att := BoneAttachment3D.new()
		att.bone_name = "spine"
		sk.add_child(att)
		att.add_child(holder)
		var rs := sk.get_bone_global_rest(sk.find_bone("spine"))
		holder.transform = rs.affine_inverse() * Transform3D(flip, PACK_AT)
		var bb: Node3D = p.get("body_back")
		if bb:
			_bb0 = bb.transform
			_bb_off = rs.basis.inverse() * Vector3(0, 0, BACK_OUT)
	else:
		p.body.add_child(holder)
		holder.position = PACK_AT
	pack = holder
	pack.add_child(Game.model("mg_pack"))
	pack.visible = false
	var link := _link_mesh()
	tp = _multi(link, MAX_TP)
	tp.name = "MgBeltTP"
	p.body.add_child(tp)          # (under the body: the own soldier's shadow-only marking takes it too)
	if p.is_multiplayer_authority():
		var fl: Mesh = link.duplicate()
		for i in fl.get_surface_count():
			if Game.cmd_arg("oldvm", "") != "1":
				fl.surface_set_material(i, p.call("zclip_mat", fl.surface_get_material(i)))
		fp = _multi(fl, MAX_FP)
		fp.name = "MgBeltFP"
		fp.layers = 1 << 19      # player.FP_LAYER
		fp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p.add_child.call_deferred(fp)

func _link_mesh() -> Mesh:
	var n := Game.model("mg_link")
	var mi: MeshInstance3D = n.find_children("*", "MeshInstance3D", true, false)[0]
	var m: Mesh = mi.mesh
	n.free()
	return m

func _multi(mesh: Mesh, count: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = count
	mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.top_level = true
	mmi.visible = false
	return mmi

## A round went through the gun (player._pl_shot_fx, every machine).
func shot() -> void:
	_shots += 1

## How many rounds the belt still holds (the own soldier knows; the others see a full belt).
func _rounds() -> int:
	if not p.is_multiplayer_authority():
		return 100000
	var w: Dictionary = p.item_in("rh")
	if w.get("id", "") != GUN:
		return 100000
	var n := int(w.get("loaded", 0))
	if Game.belt_fed(p.inv):     # the rest of the belt still waits in the can's containers
		for s in Game.pack_slots() + ["b0", "b1", "b2", "b3"]:
			if p.item_in(s).get("id", "") == Game.BELT_AMMO:
				n += int(Game.ITEMS[Game.BELT_AMMO]["rounds"])
	return n

func _process(delta: float) -> void:
	var held: String = p.held
	var in_hand: bool = held == GUN
	var on_body: bool = in_hand or p.held_back == GUN
	if on_body != _on:
		_on = on_body
		pack.visible = on_body
		if not on_body:
			p._apply_gear()      # the rucksack back
	if not on_body:
		tp.visible = false
		if fp:
			fp.visible = false
		_back_slung(false)
		return
	var bp: Node3D = p.get("_gear_nodes").get("Gear_Backpack")
	if bp and bp.visible:
		bp.visible = false       # the ammo can takes the rucksack's place
	_back_slung(p.held_back == GUN)
	_fed = move_toward(_fed, float(_shots), delta * 40.0)
	if _shots - _fed > 8.0:
		_fed = _shots - 8.0
	var phase := fposmod(_fed, 1.0) * PITCH
	var px := pack.global_transform
	var p0 := px * EXIT
	var d0 := (px.basis * EXIT_DIR).normalized()
	var gm: Node3D = null
	var bg: Node3D = p.get("body_gun")
	if in_hand and bg and bg.get_child_count() > 0:
		gm = bg.get_child(0)
	ext = move_toward(ext, 1.0 if gm else 0.0, delta / WIND)
	var e: Vector3
	var de: Vector3
	var fwd: Vector3
	if gm:
		var gx := gm.global_transform
		e = gx * FEED
		de = (gx.basis * FEED_DIR).normalized()
		fwd = -gx.basis.z.normalized()
		var inv := px.affine_inverse()
		_end_l = inv * e
		_end_dl = (inv.basis * de).normalized()
		_fwd_l = (inv.basis * fwd).normalized()
	else:
		e = px * _end_l
		de = (px.basis * _end_dl).normalized()
		fwd = (px.basis * _fwd_l).normalized()
	var k := ext * ext * (3.0 - 2.0 * ext)
	if k <= 0.002:
		tp.visible = false
	else:
		e = p0.lerp(e, k)
		var bb: Basis = p.body.global_transform.basis
		var back_fwd := -bb.z.normalized()
		var w := _hip_point(p0, bb)
		if Game.cmd_arg("oldbeltpath", "") == "1" or w == Vector3.INF:
			_lay(tp, p0, d0, e, de, back_fwd, fwd, phase, MAX_TP, _rounds())
		else:
			_lay(tp, p0, d0, e, de, back_fwd, fwd, phase, MAX_TP, _rounds(), p0.lerp(w, k), p0.lerp(_w2, k))
	_eyes(in_hand, phase)

## The bend point beside the hip on the can's side (Vector3.INF = no skeleton).
func _hip_point(p0: Vector3, bb: Basis) -> Vector3:
	var sk: Skeleton3D = p.get("_sk")
	if sk == null:
		return Vector3.INF
	var side := bb.x.normalized()
	var best := Vector3.INF
	for nm in ["thigh.L", "thigh.R"]:
		var bi := sk.find_bone(nm)
		if bi < 0:
			continue
		var q := sk.global_transform * sk.get_bone_global_pose(bi).origin
		if best == Vector3.INF or q.distance_to(p0) < best.distance_to(p0):
			best = q      # the thigh on the can's (gun's) side
	if best == Vector3.INF:
		return best
	var out := side if (best - sk.global_transform.origin).dot(side) >= 0.0 else -side
	var bz := bb.z.normalized()
	var by := bb.y.normalized()
	_w2 = best + out * HIP_OUT2 - bz * HIP_FRONT - by * HIP_DOWN2
	return best + out * HIP_OUT + bz * HIP_BACK - by * HIP_DOWN

## Test: how many laid links lie inside a leg (nearer than LEG_R to thigh/shin/foot bones).
func leg_hits() -> int:
	var sk: Skeleton3D = p.get("_sk")
	if sk == null or not tp.visible:
		return 0
	var segs := []
	for s in ["L", "R"]:
		var ch := []
		for nm in ["thigh." + s, "shin." + s, "foot." + s]:
			var bi := sk.find_bone(nm)
			if bi >= 0:
				ch.append(sk.global_transform * sk.get_bone_global_pose(bi).origin)
		for i in ch.size() - 1:
			segs.append([ch[i], ch[i + 1]])
		if ch.size() >= 2:
			segs.append([ch[-1], ch[-1] + (ch[-1] - ch[-2]).normalized() * 0.05])
	var mm := tp.multimesh
	var n := 0
	for i in mm.visible_instance_count:
		var q: Vector3 = tp.global_transform * mm.get_instance_transform(i).origin
		for sg in segs:
			var a: Vector3 = sg[0]
			var b: Vector3 = sg[1]
			var t := clampf((q - a).dot(b - a) / maxf((b - a).length_squared(), 1e-6), 0.0, 1.0)
			if q.distance_to(a.lerp(b, t)) < LEG_R:
				if Game.cmd_arg("beltdbg", "") == "1":
					var inv: Transform3D = p.body.global_transform.affine_inverse()
					print("[LEG] link ", i, " at ", inv * q, " seg ", inv * a, " -> ", inv * b, " d ", q.distance_to(a.lerp(b, t)))
				n += 1
				break
	return n

## The gun slung on the back sits out over the can.
func _back_slung(on: bool) -> void:
	var bb: Node3D = p.get("body_back")
	if bb == null or _bb_off == Vector3.ZERO or on == _bb_moved:
		return
	_bb_moved = on
	bb.transform = _bb0.translated(_bb_off) if on else _bb0

## The eyes' view: the belt comes up from below into the gun's box.
func _eyes(in_hand: bool, phase: float) -> void:
	if fp == null:
		return
	var g: Node3D = p.get("gun")
	var wm: Node3D = g.get_node_or_null("Weapon") if g else null
	if not in_hand or wm == null or not g.visible or p.dead or p.get("_self_full") or not wm.is_visible_in_tree():
		fp.visible = false
		return
	var cx: Transform3D = p.cam.global_transform
	var gx := wm.global_transform
	var e := gx * FEED
	var de := (gx.basis * FEED_DIR).normalized()
	var p0 := cx * FP_FROM
	var d0 := (cx.basis * FP_DIR).normalized()
	var fwd := -gx.basis.z.normalized()
	_lay(fp, p0, d0, e, de, fwd, fwd, phase, MAX_FP, _rounds())

## One hanging cubic from a (leaving along da) to b (arriving against db) into _pts[from..from+n].
func _curve(a: Vector3, da: Vector3, b: Vector3, db: Vector3, from: int, n: int, sag_k: float) -> void:
	var dist := a.distance_to(b)
	var c1 := a + da * dist * 0.45
	var c2 := b + db * dist * 0.45
	var sag := dist * sag_k
	for i in n + 1:
		var t := float(i) / n
		var u := 1.0 - t
		var q := a * (u * u * u) + c1 * (3.0 * u * u * t) + c2 * (3.0 * u * t * t) + b * (t * t * t)
		_pts[from + i] = q + Vector3.DOWN * sag * 4.0 * t * u

## Lays the links along a hanging curve from a (the can, leaving along da) to b (the gun,
## the belt arriving against db), counted from the gun: the next round first.
func _lay(mmi: MultiMeshInstance3D, a: Vector3, da: Vector3, b: Vector3, db: Vector3, fa: Vector3, fb: Vector3, phase: float, most: int, rounds: int, w := Vector3.INF, w2 := Vector3.INF) -> void:
	_pts.resize(SAMPLES + 1)
	_len.resize(SAMPLES + 1)
	if w == Vector3.INF:
		_curve(a, da, b, db, 0, SAMPLES, 0.16)
	else:
		# down the outside of the hip, round the front of the thigh, then into the gun
		var t1 := (w2 - a).normalized()
		var t2 := (b - w).normalized()
		var n1 := SAMPLES * 2 / 5
		var n2 := SAMPLES * 3 / 10
		_curve(a, da, w, -t1, 0, n1, 0.04)
		_curve(w, t1, w2, -t2, n1, n2, 0.02)
		_curve(w2, t2, b, db, n1 + n2, SAMPLES - n1 - n2, 0.03)
	var total := 0.0
	for i in SAMPLES + 1:
		if i > 0:
			total += _pts[i].distance_to(_pts[i - 1])
		_len[i] = total
	var mm := mmi.multimesh
	var n := 0
	var j := SAMPLES
	while n < most and n < rounds:
		var s := total - (float(n) + 1.0) * PITCH + phase     # arc length from the can
		if s < 0.0:
			break
		while j > 1 and _len[j - 1] > s:
			j -= 1
		var seg := maxf(_len[j] - _len[j - 1], 0.0001)
		var f := clampf((s - _len[j - 1]) / seg, 0.0, 1.0)
		var pos := _pts[j - 1].lerp(_pts[j], f)
		var tg := (_pts[j] - _pts[j - 1]).normalized()
		var r := fa.lerp(fb, s / maxf(total, 0.001))
		var x := (r - tg * r.dot(tg)).normalized()
		if x.length_squared() < 0.5:
			x = tg.cross(Vector3.UP).normalized()
		var z := -tg
		var y := z.cross(x)
		mm.set_instance_transform(n, Transform3D(Basis(x, y, z), pos))
		n += 1
	mm.visible_instance_count = n
	mmi.visible = n > 0
