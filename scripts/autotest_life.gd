extends RefCounted
## lifetest (2026-12-10, Ari: „vlající prádlo a vlajky ve větru, zvířený papír a listí, hmyz u lamp, ptáci,
## kteří vzlétnou při výstřelu“). Only looks: nothing of it may touch the aliens, the paths or movement.
## Checks the mission's TownLife:
##  - what is there (laundry sheets in the cloth shader, flags on walls, paper / leaves, birds, perches)
##  - no collision anywhere under TownLife (not in the paths, not in the way of a body or a bullet)
##  - a muffled shot 20 m from a flock does nothing, a loud one sends it up and the birds climb
##  - at night (--hour=23) the lamps have moths and gnats, no birds sit
## RESULT lifetest laundry L flags F code C paper P leaves V birds B perches N bodies 0 quiet Q flush X climb Y moths M

static func run(at: Node, p: Node) -> void:
	if p == null: return
	at._skip_brief()
	if at.step > 0 or not at.m().started(): return
	if String(at.mode) != "lifetest":
		if at.m().players().size() < 2: return
		at.step = 1
		p.hp = 1.0e6
		await coop(at, p)
		return
	at.step = 1
	p.hp = 1.0e6
	await at.get_tree().create_timer(1.5).timeout
	var ms: Node = at.m()
	var life: Node = ms.get("life")
	if life == null:
		print("RESULT lifetest none")
		at.get_tree().quit()
		return
	var st: Dictionary = life.stats
	var bodies := 0
	for n in life.find_children("*", "CollisionObject3D", true, false):
		bodies += 1
	for n in life.find_children("*", "CollisionShape3D", true, false):
		bodies += 1
	var code: String = life.flag_code(float(Net.mission_params.get("lat", 49.5)), float(Net.mission_params.get("lon", 15.5)))
	var moths := 0
	for n in ms.find_children("Moths", "Node3D", true, false):
		if (n as Node3D).is_visible_in_tree():
			moths += 1
	var tag := Game.cmd_arg("lifesnap", "")
	if tag != "":
		await _shots(at, ms, life, tag)
	# the shots: walk the soldier 20 m from a sitting flock
	var quiet := -1
	var flush := -1
	var climb := 0.0
	var f: Dictionary = {}
	for fl in life.flocks:
		if not fl.get("up", false):
			f = fl
			break
	if not f.is_empty():
		var c: Vector3 = f["center"]
		var dir := Vector3(1, 0, 0)
		var ss: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
		for k in 8:
			var d := Vector3(1, 0, 0).rotated(Vector3.UP, k * TAU / 8.0)
			var q := Vector3(c.x, 0, c.z) + d * 20.0
			var hit := ss.intersect_ray(PhysicsRayQueryParameters3D.create(q + Vector3(0, 30, 0), q - Vector3(0, 5, 0), Game.WORLD))
			if not hit.is_empty() and (hit["position"] as Vector3).y < 0.8:
				dir = d
				break
		var stand := Vector3(c.x, 0, c.z) + dir * 20.0
		p.global_position = stand + Vector3(0, 0.2, 0)
		p.velocity = Vector3.ZERO
		await at.get_tree().create_timer(0.5).timeout
		var y0: float = (f["birds"][0]["n"] as Node3D).global_position.y
		var n0: int = life.flushes
		p._pl_shot_fx(p.global_position + Vector3(0, 1.5, 0), c, p.QUIET_MARK + "pistol")
		await at.get_tree().create_timer(0.6).timeout
		quiet = life.flushes - n0
		p._pl_shot_fx(p.global_position + Vector3(0, 1.5, 0), c + Vector3(0, 8, 0), "rifle")
		if tag != "":
			await at.get_tree().create_timer(0.9).timeout
			await _look(at, ms, c + Vector3(dir.x, 0, dir.z) * 11.0 + Vector3(0, 1.4, 0), c + Vector3(0, 4.0, 0), "%s_flushed" % tag)
		await at.get_tree().create_timer(2.5).timeout
		flush = life.flushes - n0 - quiet
		for b in f["birds"]:
			if is_instance_valid(b["n"]):
				climb = maxf(climb, (b["n"] as Node3D).global_position.y - y0)
	if at.has_method("snap"):
		pass
	print("RESULT lifetest laundry %d flags %d code %s paper %s leaves %s birds %d perches %d bodies %d quiet %d flush %d climb %.1f moths %d" % [
		int(st["laundry"]), int(st["flags"]), code if code != "" else "-", str(st["paper"]), str(st["leaves"]),
		int(st["birds"]), int(st["perches"]), bodies, quiet, flush, climb, moths])
	at.get_tree().quit()

static func _look(at: Node, ms: Node, eye: Vector3, target: Vector3, name: String, fov := 55.0) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var cam: Camera3D = ms.get_node_or_null("LifeCam")
	if cam == null:
		cam = Camera3D.new()
		cam.name = "LifeCam"
		ms.add_child(cam)
	cam.fov = fov
	cam.global_position = eye
	cam.look_at(target, Vector3.UP)
	cam.make_current()
	for k in 6:
		await RenderingServer.frame_post_draw
	at.get_viewport().get_texture().get_image().save_png("user://life_%s.png" % name)
	print("[LIFE] snap life_%s.png" % name)

## An eye dist from target with a clear view of it (16 directions; prefer = the side to try first).
static func _frame(ms: Node, target: Vector3, dist: float, h: float, prefer := Vector3.ZERO) -> Vector3:
	var ss: PhysicsDirectSpaceState3D = ms.get_world_3d().direct_space_state
	var a0 := atan2(prefer.x, prefer.z) if prefer != Vector3.ZERO else 0.0
	for k in 16:
		var a := a0 + (k / 2) * 0.39 * (1 if k % 2 == 0 else -1)
		var eye := target + Vector3(sin(a), 0, cos(a)) * dist + Vector3(0, h, 0)
		if not ss.intersect_ray(PhysicsRayQueryParameters3D.create(eye, target, Game.WORLD | Game.GLASS)).is_empty():
			continue
		if not ss.intersect_ray(PhysicsRayQueryParameters3D.create(target, eye, Game.WORLD | Game.GLASS)).is_empty():
			continue
		return eye
	return target + Vector3(dist, h, 0)

static func _shots(at: Node, ms: Node, life: Node, tag: String) -> void:
	var hud = ms.get("hud")
	if hud and hud is CanvasLayer:
		(hud as CanvasLayer).visible = false
	var lines: Array = ms.find_children("Laundry", "MeshInstance3D", true, false)
	if not lines.is_empty():
		var l: MeshInstance3D = lines[0]
		var c := l.global_transform * l.get_aabb().get_center()
		var side := l.global_transform.basis.z.normalized()
		await _look(at, ms, _frame(ms, c, 5.0, 0.2, side + l.global_transform.basis.x * 0.4), c, "%s_laundry" % tag)
	if not life.flags.is_empty():
		var mt: Node3D = life.flags[0][0]
		var out := -mt.global_transform.basis.z
		var c := mt.global_position + out * 1.0 + Vector3(0, -0.2, 0)
		await _look(at, ms, _frame(ms, c, 6.5, -1.2, out + mt.global_transform.basis.x * 0.6), c, "%s_flag" % tag)
	for f in life.flocks:
		if not f.get("up", false):
			var c: Vector3 = f["center"]
			var t := c + Vector3(0, 0.2, 0)
			await _look(at, ms, _frame(ms, t, 5.0, 1.4), t, "%s_flock" % tag, 40.0)
			break
	var moths: Array = ms.find_children("Moths", "Node3D", true, false)
	for mo in moths:
		if (mo as Node3D).is_visible_in_tree():
			var c := (mo as Node3D).global_position
			var t := c + Vector3(0, -0.2, 0)
			await _look(at, ms, _frame(ms, t, 3.0, -0.8), t, "%s_moths" % tag)
			break
	var pl: Node3D = ms.local_player()
	if pl:
		var c := pl.global_position + Vector3(0, 1.6, 0)
		await _look(at, ms, c, c + Vector3(8, -0.8, 8), "%s_street" % tag, 70.0)
	var cam: Camera3D = ms.get_node_or_null("LifeCam")
	if cam:
		cam.queue_free()
	if hud and hud is CanvasLayer:
		(hud as CanvasLayer).visible = true

## lifehost + lifeclient: both build the same flags and flocks; the client's shot (rpc) sends the flock up on both.
static func coop(at: Node, p: Node) -> void:
	var ms: Node = at.m()
	var life: Node = ms.life
	var host := String(at.mode).ends_with("host")
	await at.get_tree().create_timer(2.0).timeout
	var sig := ""
	for f in life.flags:
		sig += str(((f[0] as Node3D).global_position * 10.0).round())
	var fl: Array = []
	for f in life.flocks:
		fl.append([(f["center"] as Vector3).round(), (f["birds"] as Array).size()])
	sig += str(fl)
	var n0: int = life.flushes
	if not host and not life.flocks.is_empty():
		var c: Vector3 = life.flocks[0]["center"]
		p._shot_fx.rpc(c + Vector3(15, 1.5, 0), c + Vector3(0, 6, 0), "rifle")
	await at.get_tree().create_timer(3.0).timeout
	at.out("RESULT lifecoop %s flags %d flocks %d hash %d flushed %d" % [at.mode, life.flags.size(), life.flocks.size(), sig.hash(), life.flushes - n0])
	if host:
		await at.get_tree().create_timer(2.0).timeout
	at.get_tree().quit()
