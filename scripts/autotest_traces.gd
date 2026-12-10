extends RefCounted
## tracesshot (2026-12-09, Ari: „stopy po civilistech“, „soumrak a noc“):
## --autotest=tracesshot --mtype=terror --biome=town --seed=3 [--day=1 | --hour=19 | --hour=23] [--tag=x]
##   [--oldtraces=1 --oldnight=1 = jak to bylo; pohledy se vezmou z posledního běhu bez nich]
## Vypíše, co na mapě po civilistech zůstalo (otevřená auta, nákupy, kola, rozbitá okna), kolik oken
## svítí a jestli svítí UFO; změří čas snímku a s oknem uloží snímky traces_<tag>_<n>.png
## (auto, nákup, kolo, výloha, ulice s okny, UFO zdáli).
## RESULT tracesshot cars N bags N bikes N panes N broken_ok B lit N glow B frame_ms X
static func run(at: Node, p: Node) -> void:
	if p == null or at.step > 0:
		return
	at._skip_brief()
	var m: Node = at.m()
	if not m.go:
		return
	at.step = 1
	p.hp = 1.0e6
	for a in m.aliens():
		a.set_physics_process(false)
		a.global_position = Vector3(0, -80, 0)
	for c in m.get_tree().get_nodes_in_group("civilians"):
		(c as Node3D).global_position = Vector3(0, -80, 0)
	for f in 30:
		await at.get_tree().process_frame
	var tr: Dictionary = m.map.get("traces", {"cars": [], "bags": [], "bikes": [], "panes": []})
	var cnt := {}
	for k in ["cars", "bags", "bikes", "panes"]:
		cnt[k] = (tr.get(k, []) as Array).filter(func(n): return is_instance_valid(n)).size()
	# a broken pane lets the bullets through and does not break again
	var broken_ok := true
	for b in tr.get("panes", []):
		if is_instance_valid(b) and ((b as CollisionObject3D).collision_layer != 0 or not b.get_meta("broken", false)):
			broken_ok = false
	var glow = m.map.get("ufo_glow")
	var glow_on := is_instance_valid(glow) and (glow as Light3D).visible
	var heads_on := 0
	for hl in m.map.get("headlights", []):
		if is_instance_valid(hl) and (hl as Light3D).visible:
			heads_on += 1
	var lit_on := 0
	for l in m.map.get("elec_lights", []):
		if is_instance_valid(l) and (l as Node).has_meta("lens") and (l as Node).has_meta("lit_window") and (l as Node3D).visible:
			lit_on += 1
	# the views: found on a run with the traces, reused by the "before" run (--oldtraces)
	var vf := "user://traces_views_%s_%s_%s.json" % [Game.cmd_arg("mtype", ""), Game.cmd_arg("biome", ""), Game.cmd_arg("seed", "")]
	var views := []
	if Game.cmd_arg("oldtraces", "") == "1" and FileAccess.file_exists(vf):
		var j = JSON.parse_string(FileAccess.get_file_as_string(vf))
		for v in j:
			views.append([Vector3(v[0], v[1], v[2]), Vector3(v[3], v[4], v[5])])
	else:
		for c in tr.get("cars", []):
			if is_instance_valid(c):
				var n3 := c as Node3D
				var g := n3.global_position
				var side := -n3.global_transform.basis.x.normalized()
				var fwd := -n3.global_transform.basis.z.normalized()
				views.append([g + side * 4.2 + fwd * 2.6 + Vector3(0, 1.7, 0), g + side * 0.6 + Vector3(0, 0.7, 0)])
				views.append([g + fwd * 9.0 + side * 3.0 + Vector3(0, 1.6, 0), g + Vector3(0, 0.6, 0)])
				break
		for k in ["bags", "bikes"]:
			for c in tr.get(k, []):
				if is_instance_valid(c):
					var g2 := (c as Node3D).global_position
					views.append([_clear_eye(m, g2 + Vector3(0, 0.15, 0), 2.3, 1.3), g2 + Vector3(0, 0.1, 0)])
					break
		for b in tr.get("panes", []):
			if is_instance_valid(b):
				var bb := b as Node3D
				var g3 := Vector3(bb.global_position.x, 0, bb.global_position.z)
				var sh: Node3D = null
				var best := INF
				for n in m.find_child("Nav", true, false).get_children():
					if n is Node3D and String(n.get_meta("trace", "")) == "shards":
						var d := (n as Node3D).global_position.distance_to(g3)
						if d < best:
							best = d
							sh = n
				var out := (sh.global_position - g3).normalized() if sh != null and best > 0.01 else Vector3(0, 0, 1)
				out.y = 0
				out = out.normalized() if out.length() > 0.1 else Vector3(0, 0, 1)
				views.append([_clear_eye(m, Vector3(bb.global_position.x, bb.global_position.y, bb.global_position.z) + out * 0.3, 3.2, 0.4, out), bb.global_position - out * 0.2])
				break
		# a street with lit windows: the nearest lit house seen from 14 m away
		for l in m.map.get("elec_lights", []):
			if is_instance_valid(l) and (l as Node).has_meta("lit_window"):
				var lp := (l as Node3D).global_position
				var mid := Vector3(float(m.map.get("size", 84.0)) / 2.0, 0, float(m.map.get("size", 84.0)) / 2.0)
				var dir := (Vector3(lp.x, 0, lp.z) - Vector3((l.get_meta("lens") as Node3D).get_child(0).global_position.x, 0, (l.get_meta("lens") as Node3D).get_child(0).global_position.z)).normalized()
				if dir.length() < 0.1:
					dir = (mid - lp).normalized()
				views.append([_clear_eye(m, Vector3(lp.x, 1.8, lp.z), 11.0, 1.0, dir), Vector3(lp.x, 1.8, lp.z)])
				break
		var u: Vector3 = m.map.get("ufo", Vector3.ZERO)
		if u != Vector3.ZERO:
			views.append([u + Vector3(18, 7, 22), u + Vector3(0, 1.5, 0)])
		var arr := []
		for v in views:
			arr.append([v[0].x, v[0].y, v[0].z, v[1].x, v[1].y, v[1].z])
		var f := FileAccess.open(vf, FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify(arr))
	var tag := Game.cmd_arg("tag", "")
	var win := DisplayServer.get_name() != "headless"
	var cam := Camera3D.new()
	m.add_child(cam)
	cam.fov = 62.0
	m.hud.visible = false
	p.set_physics_process(false)
	p.global_position += Vector3(0, -60, 0)
	var ms := 0.0
	var frames := 0
	for i in views.size():
		cam.global_position = views[i][0]
		cam.look_at(views[i][1], Vector3.UP)
		cam.make_current()
		for f2 in 14:
			await at.get_tree().process_frame
		var t0 := Time.get_ticks_usec()
		for f2 in 20:
			await at.get_tree().process_frame
		ms += (Time.get_ticks_usec() - t0) / 1000.0
		frames += 20
		if win:
			at._snap("traces_%s_%d" % [tag if tag != "" else "x", i])
	at.out("RESULT tracesshot cars %d bags %d bikes %d panes %d broken_ok %s lit %d glow %s views %d frame_ms %.1f phase %s heads %d" % [
		cnt["cars"], cnt["bags"], cnt["bikes"], cnt["panes"], str(broken_ok), lit_on, str(glow_on), views.size(), ms / maxi(frames, 1), m.phase(), heads_on])
	at.get_tree().quit()

## A place for the camera @a dist from @a target that sees it (no wall between), preferring @a pref.
static func _clear_eye(m: Node, target: Vector3, dist: float, up: float, pref := Vector3.ZERO) -> Vector3:
	var space: PhysicsDirectSpaceState3D = m.get_world_3d().direct_space_state
	var best := target + Vector3(dist, up, 0)
	var best_s := -INF
	for i in 16:
		var a := TAU * i / 16.0
		var d := Vector3(cos(a), 0, sin(a))
		var eye := target + d * dist + Vector3(0, up, 0)
		var q := PhysicsRayQueryParameters3D.create(target, eye, 1 | 2)
		var hit := space.intersect_ray(q)
		var free := 1.0 if hit.is_empty() else target.distance_to(hit["position"]) / target.distance_to(eye)
		var s := free * 10.0 + (d.dot(pref) * 2.0 if pref != Vector3.ZERO else 0.0)
		var q2 := PhysicsRayQueryParameters3D.create(eye + Vector3(0, 3, 0), eye - Vector3(0, 0.5, 0), 1)
		var h2 := space.intersect_ray(q2)
		if not h2.is_empty() and (h2["position"] as Vector3).y > eye.y - 0.3:
			s -= 20.0       # inside something / under a roof
		if s > best_s:
			best_s = s
			best = eye
	return best
