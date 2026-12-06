extends RefCounted
## sidedoor (2026-12-06, Ari: „boční východ u transportérů“): Kondor a Čáp mají na obou bocích
## posuvné dveře (tools/blender/side_door.py). V přípravě v lodi jsou zavřené (voják jimi neprojde),
## s rampou odjedou dopředu a voják jimi vyjde ven i zpátky dovnitř, na obou bocích.
## --autotest=sidedoor --prep=1 [--transport=heli]

static func run(at: Node, p: Node) -> void:
	if p == null or at.step != 0 or at.t < 0.6: return
	at.step = 1
	_go(at, p)

static func _doors(ship: Node) -> Array:
	return [ship.find_child("SideDoorL", true, false), ship.find_child("SideDoorR", true, false)]

static func _walk(at: Node, p: Node, from: Vector3, dir: Vector3, frames := 150) -> Vector3:
	p.global_position = from
	p.velocity = Vector3.ZERO
	p.rotation.y = atan2(-dir.x, -dir.z)
	for f in 4: await at.get_tree().physics_frame
	Input.action_press("move_forward")
	for f in frames:
		await at.get_tree().physics_frame
		if Game.cmd_arg("sddbg", "") == "1" and f % 15 == 0: at.out("[SIDE] f%d %s" % [f, p.global_position.snapped(Vector3.ONE * 0.01)])
	Input.action_release("move_forward")
	for f in 4: await at.get_tree().physics_frame
	return p.global_position

static func _go(at: Node, p: Node) -> void:
	var m: Node = at.m()
	var ship: Node = m._ship_ramp()
	var sd: Array = m.map.get("side_doors", [])
	if ship == null or sd.size() != 2 or _doors(ship).has(null):
		at.out("RESULT sidedoor FAIL model %s doors %d" % [ship.get_meta("model", "?") if ship else "-", sd.size()])
		at.get_tree().quit(); return
	p.hp = 1.0e6
	for a in m.aliens():
		a.global_position = Vector3(-80, 0.2, -80)
		a.set_physics_process(false)
	var cx: float = ((sd[0] as Vector3).x + (sd[1] as Vector3).x) / 2.0
	var dz: float = (sd[0] as Vector3).z
	var y0: float = (sd[0] as Vector3).y + 0.15
	var p0: Array = []
	for d in _doors(ship):
		p0.append((d as Node3D).position)
	# 1) the prep: shut, you don't get out
	var shut_ok: bool = m.prep_left > 0.0 and m._side_shut.size() == 2
	var blocked := 0
	for s in [-1.0, 1.0]:
		var end: Vector3 = await _walk(at, p, Vector3(cx + 0.6 * s, y0, dz), Vector3(s, 0, 0), 90)
		if absf(end.x - cx) < 1.6: blocked += 1
	at.out("[SIDE] prep: shut %s blocked %d/2" % [shut_ok, blocked])
	# 2) the ramp falls open: the doors slide forward, out and back in on both sides
	m.i_am_ready()
	for f in 900:
		at._skip_brief()
		await at.get_tree().physics_frame
		if m.started() and m._ramp_done: break
	for f in 30: await at.get_tree().physics_frame
	var slid := 0
	var ds := _doors(ship)
	for i in 2:
		var dp: Vector3 = (ds[i] as Node3D).position - (p0[i] as Vector3)
		if absf(dp.z + Game.SIDE_DOOR_SLIDE) < 0.02 and absf(dp.x) < 0.01: slid += 1
	var out_n := 0
	var in_n := 0
	for s in [-1.0, 1.0]:
		var end: Vector3 = await _walk(at, p, Vector3(cx + 0.6 * s, y0, dz), Vector3(s, 0, 0))
		if absf(end.x - cx) > 2.6: out_n += 1
		else: at.out("[SIDE] out stuck %s" % [end.snapped(Vector3.ONE * 0.01)])
		end = await _walk(at, p, Vector3(cx + 3.2 * s, y0 - 0.15, dz), Vector3(-s, 0, 0), 72)
		if absf(end.x - cx) < 1.3 and end.y > 0.15: in_n += 1
		else: at.out("[SIDE] in stuck %s" % [end.snapped(Vector3.ONE * 0.01)])
	at.out("RESULT sidedoor %s shut %s blocked %d slid %d out %d in %d" % [ship.get_meta("model", "?"), shut_ok, blocked, slid, out_n, in_n])
	at.get_tree().quit()
