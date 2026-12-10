extends RefCounted
## obstacles (2026-12-10, Ari: „Můžeš to vzít do testu se všemi objekty na mapě. Potřebuju aby cizáci
## fungovali dobře.“): every kind of thing on the map (models, the generator's boxes, the saved tiles).
## --autotest=obstacles --mtype= --biome= --terrain= --seed= [--ufo=] [--secs=60] [--walkers=24]
##  1. doors: a man's capsule goes through every doorway - what kind of thing is in the way
##  2. cover: what each hiding place (info["cover"]) hides behind; the useless and unreachable ones
##  3. roam: --walkers creatures of all races walk about the map at once (they do not bump into each
##     other), half of them to the far side of some object near by; whoever pushes and does not move for
##     1.5 s is "stuck" - on what (the thing it collides with), how long, "hard" = more than 6 s
##  [KIND] lines = one row per kind: kind|count|stuck events|stuck s|hard|door|cover|useless|example
##  RESULT obstacles routes N stuck N (X s) hard N doors N cover N useless N unreachable N
## Run with --fixed-fps 60 in front of "--": as fast as the machine can.
## --roam=x,z;x,z : extra goals to walk to (a place to check).

const NO := preload("res://scripts/autotest_newobj.gd")
const RACES := ["bijec", "jestetan", "lihnoun", "ohar", "kolos", "ohnivec", "myslodej", "nador", "diskoll", "grey", "zombie", "levit"]

## What is this body? its model, or for a box of the generator its size and the kind of block.
static func kind_of(m: Node, body: Node) -> String:
	if body == null or not is_instance_valid(body):
		return "?"
	if body is CharacterBody3D:
		return "tvor"
	if body is RigidBody3D:
		return "volna vec"
	if body.has_meta("border"):
		return "okraj mapy"
	var up := body
	while up != null and up != m:
		if up.has_meta("model"):
			var s := String(up.get_meta("model"))
			return s if not s.begins_with("ufo") else "lod " + s
		if String(up.name).begins_with("Ufo"):
			return "lod " + String(up.name).rstrip("0123456789")
		up = up.get_parent()
	for d in m.doors:
		if is_instance_valid(d.get("body")) and d["body"] == body:
			return "dvere"
	var cell := ""
	if m.map.has("cells") and body is Node3D:
		var g: Array = m.map["cells"]
		var p: Vector3 = (body as Node3D).global_position
		for c in body.get_children():
			if c is CollisionShape3D:
				p = (c as Node3D).global_position
				break
		cell = String(g[clampi(int(p.x / 12.0), 0, g.size() - 1)][clampi(int(p.z / 12.0), 0, g.size() - 1)])
	var sz := ""
	for c in body.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape is BoxShape3D:
			var b: Vector3 = ((c as CollisionShape3D).shape as BoxShape3D).size
			var l := maxf(b.x, b.z)
			sz = "%s %.1fx%.1fx%.1f" % ["deska" if b.y < 0.45 and l > 1.0 else ("stena" if b.y > 1.8 and l > 1.0 else "kvadr"), l, b.y, minf(b.x, b.z)]
			if l > 1.2:
				sz = sz.split(" ")[0] + " v %.1f" % b.y
			break
		if c is CollisionShape3D and (c as CollisionShape3D).shape != null:
			sz = (c as CollisionShape3D).shape.get_class().replace("Shape3D", "")
	return "%s/%s" % [cell, sz if sz != "" else String(body.name).rstrip("0123456789@")]

static func run(at: Node, p: Node) -> void:
	if p == null or at.step > 0:
		return
	at._skip_brief()
	var m: Node = at.m()
	if not m.started():
		return
	at.step = 1
	p.hp = 1.0e6
	p.max_hp = 1.0e6
	p.set_meta("ghost", true)
	m.hud.inventory_open = false
	for a in m.aliens():
		a.queue_free()
	for c in m.civilians():
		c.queue_free()
	await at.get_tree().create_timer(0.6).timeout
	var nm: RID = p.get_world_3d().navigation_map
	var nav: NavigationRegion3D = m.find_child("Nav", true, false)
	var isl: Array = NO.islands(nav.navigation_mesh)
	var main: Vector3 = NO.main_of(isl)
	var ss: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var rows := {}        # kind -> [count, events, secs, hard, door, cover, useless, example]
	var row := func(k: String) -> Array:
		if not rows.has(k):
			rows[k] = [0, 0, 0.0, 0, 0, 0, 0, ""]
		return rows[k]
	# ---- the inventory
	var things := []       # [centre, half size] of what a body has to go round
	for sb in nav.find_children("*", "StaticBody3D", true, false):
		if (sb as StaticBody3D).collision_layer == 0:
			continue
		var bb := AABB()
		var first := true
		for c in sb.get_children():
			if c is CollisionShape3D and (c as CollisionShape3D).shape != null and not (c as CollisionShape3D).disabled:
				var b: AABB = (c as CollisionShape3D).global_transform * (c as CollisionShape3D).shape.get_debug_mesh().get_aabb()
				bb = b if first else bb.merge(b)
				first = false
		if first:
			continue
		row.call(kind_of(m, sb))[0] += 1
		if bb.end.y > 0.45 and bb.position.y < 1.0 and maxf(bb.size.x, bb.size.z) < 9.0:
			things.append([bb.get_center(), maxf(bb.size.x, bb.size.z) / 2.0])
	# ---- 1. doors
	var cap := CapsuleShape3D.new()
	cap.radius = 0.33
	cap.height = 1.6
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.collision_mask = 1
	var bad_doors := 0
	for i in m.doors.size():
		var d: Dictionary = m.doors[i]
		var c: Vector3 = d["c"]
		var n := Vector3(0, 0, 1).rotated(Vector3.UP, float(d["base"]))
		var sd := n.cross(Vector3.UP)
		var ok := false
		var hits := {}
		var ex: Array[RID] = []
		for d2 in m.doors:
			if is_instance_valid(d2.get("body")):
				ex.append((d2["body"] as CollisionObject3D).get_rid())
		q.exclude = ex
		for off in [0.0, -0.2, 0.2]:
			var clear := true
			for k in 10:
				q.transform = Transform3D(Basis(), c + n * (-0.9 + k * 0.2) + sd * off + Vector3(0, 0.42 + 0.8, 0))
				for h in ss.intersect_shape(q, 4):
					clear = false
					if off == 0.0:
						hits[kind_of(m, h["collider"])] = true
			if clear:
				ok = true
				break
		if not ok:
			bad_doors += 1
			for k in hits:
				var r: Array = row.call(k)
				r[4] += 1
				if r[7] == "": r[7] = "dvere %s" % c.snapped(Vector3.ONE * 0.1)
	# ---- 2. cover
	var useless := 0
	var unreach := 0
	var cov: Array = m.map.get("cover", [])
	for c0 in cov:
		var c: Vector3 = c0
		var nq: Vector3 = NavigationServer3D.map_get_closest_point(nm, c)
		var path := NavigationServer3D.map_get_path(nm, main, nq, true)
		var can := nq.distance_to(c) < 2.0 and path.size() > 1 and path[path.size() - 1].distance_to(nq) < 0.8
		if not can:
			unreach += 1
			if unreach <= 40:
				at.out("[OB-FAR] cover %s nearest path %s end %s" % [c.snapped(Vector3.ONE * 0.1), nq.snapped(Vector3.ONE * 0.1), (path[path.size() - 1] if path.size() > 0 else Vector3.ZERO).snapped(Vector3.ONE * 0.1)])
		var st := nq if can else c
		st.y = c.y
		var behind := {}
		for k in 12:
			var a := TAU * k / 12.0
			var to := st + Vector3(cos(a) * 12.0, 1.5, sin(a) * 12.0)
			var r1 := ss.intersect_ray(PhysicsRayQueryParameters3D.create(st + Vector3(0, 0.75, 0), to, 1))
			if not r1.is_empty() and (r1["position"] as Vector3).distance_to(st) < 2.4:
				var kd := kind_of(m, r1["collider"])
				behind[kd] = int(behind.get(kd, 0)) + 1
		if behind.is_empty():
			useless += 1
			# whose fault: what lies nearest
			var near := "(nic)"
			var sp := SphereShape3D.new()
			sp.radius = 1.6
			var sq := PhysicsShapeQueryParameters3D.new()
			sq.shape = sp
			sq.collision_mask = 1
			sq.transform = Transform3D(Basis(), st + Vector3(0, 1.7, 0))
			for h in ss.intersect_shape(sq, 8):
				near = kind_of(m, h["collider"])
				break
			var r2: Array = row.call(near)
			r2[6] += 1
			if r2[7] == "": r2[7] = "kryt %s" % c.snapped(Vector3.ONE * 0.1)
		else:
			var bk := ""
			for kd in behind:
				if bk == "" or behind[kd] > behind[bk]:
					bk = kd
			row.call(bk)[5] += 1
	# ---- 3. everybody walks about
	var rng := RandomNumberGenerator.new()
	rng.seed = int(Game.cmd_arg("seed", "3")) * 131 + 11
	var nw := int(Game.cmd_arg("walkers", "24"))
	var secs := float(Game.cmd_arg("secs", "60"))
	var size: float = m.map["size"]
	var races: Array = Array(Game.cmd_arg("races", ",".join(RACES)).split(","))
	var spot := func() -> Vector3:
		for k in 60:
			var s: Vector3 = NavigationServer3D.map_get_closest_point(nm, Vector3(rng.randf_range(4, size - 4), 0.3, rng.randf_range(4, size - 4)))
			var pa := NavigationServer3D.map_get_path(nm, main, s, true)
			if s.y < 0.9 and pa.size() > 1 and pa[pa.size() - 1].distance_to(s) < 0.8:
				return s
		return main
	var extra := []
	for e in Game.cmd_arg("roam", "").split(";", false):
		extra.append(Vector3(float(e.split(",")[0]), 0.3, float(e.split(",")[1])))
	var goal_for := func(from: Vector3) -> Vector3:
		for k in 30:
			var g := Vector3.ZERO
			if not extra.is_empty() and k < 4:
				g = extra[rng.randi() % extra.size()] + Vector3(rng.randf_range(-4, 4), 0, rng.randf_range(-4, 4))
			elif rng.randf() < 0.6 and not things.is_empty():
				var t: Array = things[rng.randi() % things.size()]
				var tc: Vector3 = t[0]
				var d := Vector2(tc.x - from.x, tc.z - from.z)
				if d.length() > 16.0 or d.length() < 1.0:
					continue
				d = d.normalized() * (float(t[1]) + rng.randf_range(0.8, 2.5))
				g = Vector3(tc.x + d.x, 0.3, tc.z + d.y)
			else:
				var a := rng.randf() * TAU
				g = from + Vector3(cos(a), 0, sin(a)) * rng.randf_range(6, 20)
				g.y = 0.3 if rng.randf() < 0.85 else 3.3
			var s: Vector3 = NavigationServer3D.map_get_closest_point(nm, g)
			var pa := NavigationServer3D.map_get_path(nm, from, s, true)
			if pa.size() < 2 or pa[pa.size() - 1].distance_to(s) > 0.8 or s.distance_to(from) < 2.5:
				continue
			if NO._len(pa) < 45.0:
				return s
		return Vector3.INF
	var al := []
	for i in nw:
		var before: Array = m.aliens()
		m.spawn_alien(races[i % races.size()], (spot.call() as Vector3) + Vector3(0, 0.15, 0))
		await at.get_tree().physics_frame
		for x in m.aliens():
			if not x in before:
				al.append(x)
	await at.get_tree().physics_frame
	for a in al:
		for b in al:
			if a != b:
				a.add_collision_exception_with(b)
	var st := {}
	for a in al:
		a.react = -1.0
		st[a] = {"goal": Vector3.INF, "tr": [], "stuck": 0.0, "who": {}, "t": 0.0}
	var routes := 0
	var lost := 0
	var tot_ev := 0
	var tot_s := 0.0
	var tot_h := 0
	var by_race := {}
	var ev_lines := []
	var t := 0.0
	while t < secs:
		for f in 6:
			await at.get_tree().physics_frame
			for a in al:      # what it leans on (every tick: the contact flickers)
				if is_instance_valid(a):
					for k in a.get_slide_collision_count():
						var kc: KinematicCollision3D = a.get_slide_collision(k)
						if kc.get_normal().y < 0.6 and kc.get_collider() != null:
							var e0: Dictionary = st[a]
							var id: Object = kc.get_collider()
							e0["who"][id] = int(e0["who"].get(id, 0)) + 1
		t += 0.1
		for a in al:
			if not is_instance_valid(a) or a.dead:
				continue
			var e: Dictionary = st[a]
			var ap: Vector3 = a.global_position
			if a.state != a.S.LURK:
				a.state = a.S.LURK
			a.alert = false
			a.target = null
			a.wait = 9999.0
			a.activity = 0
			var g: Vector3 = e["goal"]
			e["t"] += 0.1
			var flat := Vector2(ap.x - g.x, ap.z - g.z).length() if g != Vector3.INF else 0.0
			if g == Vector3.INF or (flat < 1.5 and absf(ap.y - g.y) < 1.5) or e["t"] > 60.0:
				if g != Vector3.INF:
					routes += 1
				var ng: Vector3 = goal_for.call(NavigationServer3D.map_get_closest_point(nm, ap))
				if ng == Vector3.INF:
					lost += 1
					if lost < 12:
						ev_lines.append("[OB-LOST] %s at %s has nowhere to go" % [a.race, ap.snapped(Vector3.ONE * 0.1)])
					a.global_position = (spot.call() as Vector3) + Vector3(0, 0.1, 0)
				else:
					a._go(ng)
				e["goal"] = ng
				e["t"] = 0.0
				e["tr"] = []
				e["who"] = {}
				e["stuck"] = 0.0
				continue
			if a._arrived() and flat >= 1.5:
				a._go(g)
			var tl: Array = e["tr"]
			tl.append(ap)
			if tl.size() > 15:
				tl.pop_front()
			if tl.size() == 15 and (tl[0] as Vector3).distance_to(ap) < 0.35:
				if e["stuck"] == 0.0:
					e["stuck"] = 1.5
					tot_ev += 1
					var r: Array = row.call(_top(m, e["who"]))
					r[1] += 1
				e["stuck"] += 0.1
				if e["stuck"] > 6.0:
					var kd := _top(m, e["who"])
					var r3: Array = row.call(kd)
					r3[3] += 1
					r3[2] += e["stuck"]
					tot_s += e["stuck"]
					tot_h += 1
					by_race[a.race] = int(by_race.get(a.race, 0)) + 1
					if r3[7] == "" or not String(r3[7]).begins_with("uvazl"): r3[7] = "uvazl %s %s" % [a.race, ap.snapped(Vector3.ONE * 0.1)]
					ev_lines.append("[OB-HARD] %s at %s to %s on %s%s" % [a.race, ap.snapped(Vector3.ONE * 0.1), g.snapped(Vector3.ONE * 0.1), kd, _diag(m, a)])
					e["goal"] = Vector3.INF
					e["tr"] = []
					e["who"] = {}
					e["stuck"] = 0.0
					a.global_position = (spot.call() as Vector3) + Vector3(0, 0.1, 0)
			else:
				if e["stuck"] > 0.0:
					var kd2 := _top(m, e["who"])
					var r4: Array = row.call(kd2)
					r4[2] += e["stuck"]
					tot_s += e["stuck"]
					if r4[7] == "": r4[7] = "zdrzel %s %s" % [a.race, ap.snapped(Vector3.ONE * 0.1)]
					if e["stuck"] > 3.0:
						ev_lines.append("[OB-SLOW] %s %.1f s at %s to %s on %s" % [a.race, e["stuck"], ap.snapped(Vector3.ONE * 0.1), g.snapped(Vector3.ONE * 0.1), kd2])
				e["stuck"] = 0.0
				if int(e["t"] * 10) % 10 == 0:
					e["who"] = {}
	for l in ev_lines:
		at.out(l)
	var ks := rows.keys()
	ks.sort_custom(func(a, b): return float(rows[a][2]) + rows[a][4] * 3.0 + rows[a][6] * 0.2 > float(rows[b][2]) + rows[b][4] * 3.0 + rows[b][6] * 0.2)
	for k in ks:
		var r: Array = rows[k]
		if Game.cmd_arg("all", "") == "" and r[1] + r[4] + r[6] == 0 and r[2] == 0.0 and not String(k).begins_with("v_"):
			continue
		at.out("[KIND] %s|%d|%d|%.1f|%d|%d|%d|%d|%s" % [k, r[0], r[1], r[2], r[3], r[4], r[5], r[6], r[7]])
	at.out("RESULT obstacles routes %d stuck %d (%.0f s of %.0f) hard %d lost %d doors %d of %d cover %d useless %d unreachable %d races %s" % [routes, tot_ev, tot_s, secs * al.size(), tot_h, lost, bad_doors, m.doors.size(), cov.size(), useless, unreach, by_race])
	at.get_tree().quit()

static func _diag(m: Node, a: Node) -> String:
	var sl := []
	for k in a.get_slide_collision_count():
		var kc: KinematicCollision3D = a.get_slide_collision(k)
		sl.append("%s n%s y%.2f" % [kind_of(m, kc.get_collider() as Node), kc.get_normal().snapped(Vector3.ONE * 0.1), kc.get_position().y])
	var nx: Vector3 = a.agent.get_next_path_position()
	return " | vel %s real %s flr %s air %s act %d sqz %s det %s(%d) push %.1f pin %.1f goal %s next %s fin %s %s" % [a.velocity.snapped(Vector3.ONE * 0.1), a.get_real_velocity().snapped(Vector3.ONE * 0.1), a.is_on_floor(),
		a.airborne or a.flying, a.activity, a.squeezed, a._resume_goal != Vector3.INF, a._detour_n, a._push_t, a._pin_t, a.goal.snapped(Vector3.ONE * 0.1), nx.snapped(Vector3.ONE * 0.1), a.agent.is_navigation_finished(), sl]

static func _top(m: Node, who: Dictionary) -> String:
	var best: Object = null
	var n := 0
	for k in who:
		if int(who[k]) > n and is_instance_valid(k):
			n = int(who[k])
			best = k
	return kind_of(m, best as Node) if best != null else "(nic - cesta)"
