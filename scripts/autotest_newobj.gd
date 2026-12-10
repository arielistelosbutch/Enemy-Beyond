extends RefCounted
## newobj (2026-12-10, Ari: „rozhodně nechci, aby se vetřelci někde zasekávali o nové objekty ve hře“)
## --autotest=newobj --mtype= --biome= --terrain= --seed= [--ufo=] [--shots=1 (s oknem: snímky nobj_*.png)]
##   Všechny nové věci na mapě (otevřená auta, nákupy, kola, střepy, dřevo, silo, most, valy u vraku,
##   ohořelé stromy, suť…): mají kolizi, kolik místa zaberou, jde je obejít (12 míst kolem, protější
##   dvojice: cesta / vzdušná čára), stojí u dveří? A síť cest: ostrůvky odříznuté od zbytku mapy a
##   úkryty (info["cover"]), ke kterým se nedá dojít.
##   RESULT newobj objects N solid N boxed N detour N door N islands N (X m2) cover N bad N area X
## --autotest=newfight [--races=…] [--rounds=4] [--secs=30]: skutečný boj na několika místech mapy,
##   měří, kdo se zasekl (tlačí a nehýbe se), kdo chodí v kruhu, kdo stojí na očích a nestřílí.
##   RESULT newfight stuck X% worst X s circle X% idle X% first X s shots N dmg X | podle rasy

const TR := preload("res://scripts/autotest_traces.gd")
const SCAR_KINDS := ["rubble", "debris", "car_burnt", "truck_wreck", "mil_crates", "crater", "dead_tree", "broken_fence", "barbed_fence", "fallen_signal", "humvee_wreck"]

static func _solid_boxes(n: Node) -> Array:
	var out := []
	for cs in n.find_children("*", "CollisionShape3D", true, false):
		var c := cs as CollisionShape3D
		if c.shape == null or c.disabled or not c.get_parent() is StaticBody3D or (c.get_parent() as StaticBody3D).collision_layer == 0:
			continue
		out.append(c.global_transform * c.shape.get_debug_mesh().get_aabb())
	return out

static func _look_box(n: Node) -> AABB:
	var bb := AABB()
	var first := true
	for mi in [n] + n.find_children("*", "MeshInstance3D", true, false):
		if mi is MeshInstance3D and (mi as MeshInstance3D).mesh != null:
			var a: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
			bb = a if first else bb.merge(a)
			first = false
	return bb

## [{kind, c, box (solid, or the look when not solid), solid}]
static func objects(m: Node) -> Array:
	var out := []
	var root: Node = m.get_node_or_null("Nav")
	if root == null:
		root = m.find_child("Nav", true, false)
	for n in root.get_children():
		if not n is Node3D or n.is_queued_for_deletion():
			continue
		var kind := ""
		var prop := String(n.get_meta("prop", ""))
		if n.has_meta("trace"):
			kind = String(n.get_meta("trace"))
		elif prop.ends_with("_open"):
			kind = "car_open"
		elif prop in ["woodpile", "silo"] or prop in SCAR_KINDS:
			kind = prop
		elif String(n.name).begins_with("UfoBankBody"):
			kind = "ufo_bank"
		if kind == "":
			continue
		out.append(_entry(kind, n))
	for c in m.map.get("bridges", []):
		out.append({"kind": "bridge", "node": null, "c": c, "solid": true, "box": AABB((c as Vector3) - Vector3(2.4, 0, 2.4), Vector3(4.8, 1.0, 4.8))})
	for b in m.map.get("traces", {}).get("panes", []):
		if is_instance_valid(b):
			out.append({"kind": "pane", "node": b, "c": (b as Node3D).global_position, "solid": (b as CollisionObject3D).collision_layer != 0, "box": _look_box(b)})
	return out

static func _entry(kind: String, n: Node3D) -> Dictionary:
	var sb: Array = [(n as Node3D)] if false else _solid_boxes(n)
	if n is StaticBody3D and sb.is_empty():
		for cs in n.get_children():
			if cs is CollisionShape3D and (cs as CollisionShape3D).shape != null:
				sb.append((cs as CollisionShape3D).global_transform * (cs as CollisionShape3D).shape.get_debug_mesh().get_aabb())
	var box := _look_box(n)
	if not sb.is_empty():
		box = sb[0]
		for x in sb:
			box = box.merge(x)
	return {"kind": kind, "node": n, "c": Vector3(box.get_center().x, 0, box.get_center().z), "solid": not sb.is_empty(), "box": box}

static func _near(nm: RID, p: Vector3, d := 0.5, dy := 0.8) -> Vector3:
	var q: Vector3 = NavigationServer3D.map_get_closest_point(nm, p)
	return q if Vector2(q.x - p.x, q.z - p.z).length() < d and absf(q.y - p.y) < dy else Vector3.INF

static func _len(path: PackedVector3Array) -> float:
	var L := 0.0
	for k in range(1, path.size()):
		L += path[k].distance_to(path[k - 1])
	return L

## Routes past every solid new object: from 5 m on one side to 5 m on the other (for squeeze --sqzobj=1).
static func routes(m: Node, nm: RID, per_kind := 2) -> Array:
	var out := []
	var cnt := {}
	for o in objects(m):
		var kn: String = o["kind"]
		if (not o["solid"] and kn in ["shards", "pane"]) or int(cnt.get(kn, 0)) >= per_kind:
			continue
		var c: Vector3 = o["c"]
		var bx: AABB = o["box"]
		var best := []
		for k in 8:
			var a := PI * k / 8.0
			var d := Vector3(cos(a), 0, sin(a))
			var r: float = maxf(bx.size.x, bx.size.z) / 2.0 + 2.5
			var s := _near(nm, c + d * r, 1.0)
			var t := _near(nm, c - d * r, 1.0)
			if s == Vector3.INF or t == Vector3.INF:
				continue
			var path := NavigationServer3D.map_get_path(nm, s, t, true)
			if path.size() < 2 or path[path.size() - 1].distance_to(t) > 0.8:
				continue
			var L := _len(path)
			if L < 24.0 and (best.is_empty() or L > float(best[2])):      # (the way that really has to go round it)
				best = [s, t, L, kn]
		if not best.is_empty():
			out.append(best)
			cnt[kn] = int(cnt.get(kn, 0)) + 1
	return out

## The baked paths as connected pieces: [[area, centre, lowest y], ...], the biggest first.
static func islands(nmesh: NavigationMesh) -> Array:
	var vs := nmesh.get_vertices()
	var par := []
	var edge := {}
	var n := nmesh.get_polygon_count()
	for i in n:
		par.append(i)
	var find := func(x: int) -> int:
		while par[x] != x:
			par[x] = par[par[x]]
			x = par[x]
		return x
	for i in n:
		var pg := nmesh.get_polygon(i)
		for j in pg.size():
			var a := Vector3i((vs[pg[j]] * 20.0).round())
			var b := Vector3i((vs[pg[(j + 1) % pg.size()]] * 20.0).round())
			var key := [a, b] if a < b else [b, a]
			if edge.has(key):
				par[find.call(i)] = find.call(int(edge[key]))
			else:
				edge[key] = i
	var comp := {}
	for i in n:
		var pg := nmesh.get_polygon(i)
		var ar := 0.0
		var c := Vector3.ZERO
		for j in pg.size():
			c += vs[pg[j]]
			if j >= 2:
				ar += (vs[pg[j - 1]] - vs[pg[0]]).cross(vs[pg[j]] - vs[pg[0]]).length() / 2.0
		c /= pg.size()
		var r: int = find.call(i)
		if not comp.has(r):
			comp[r] = [0.0, Vector3.ZERO, 99.0, c, 0.0]
		comp[r][0] += ar
		comp[r][1] += c * ar
		comp[r][2] = minf(comp[r][2], c.y)
		if ar > comp[r][4]:
			comp[r][4] = ar
			comp[r][3] = c
	var out := []
	for r in comp:
		out.append([comp[r][0], comp[r][1] / maxf(comp[r][0], 0.0001), comp[r][2], comp[r][3]])
	out.sort_custom(func(a, b): return a[0] > b[0])
	return out

## A point of the biggest piece that lies on the ground (an underground base has a bigger one on its roof).
static func main_of(isl: Array) -> Vector3:
	for e in isl:
		if e[2] < 2.0:
			return e[3]
	return isl[0][3]

static func run(at: Node, p: Node) -> void:
	if p == null or at.step > 0:
		return
	at._skip_brief()
	var m: Node = at.m()
	if not m.started():
		return
	at.step = 1
	p.hp = 1.0e6
	for a in m.aliens():
		a.set_physics_process(false)
		a.global_position = Vector3(0, -80, 0)
	for f in 20:
		await at.get_tree().process_frame
	var nm: RID = p.get_world_3d().navigation_map
	var nav: NavigationRegion3D = m.find_child("Nav", true, false)
	var isl := islands(nav.navigation_mesh)
	var main := main_of(isl)
	for i in mini(8, isl.size()):
		at.out("[NOBJ-PIECE] %.0f m2 low %.1f centre %s" % [isl[i][0], isl[i][2], (isl[i][3] as Vector3).snapped(Vector3.ONE * 0.1)])
	var objs := objects(m)
	var by := {}
	var boxed := 0
	var detour := 0
	var door := 0
	var solid := 0
	for o in objs:
		var c: Vector3 = o["c"]
		var bx: AABB = o["box"]
		var kn: String = o["kind"]
		if not by.has(kn):
			by[kn] = [0, 0, Vector3.ZERO]
		by[kn][0] += 1
		by[kn][2] = by[kn][2].max(bx.size)
		if not o["solid"]:
			continue
		solid += 1
		by[kn][1] += 1
		if bx.end.y < 0.45:
			continue          # (a step for everybody)
		var ring := []
		for k in 12:
			var a := TAU * k / 12.0
			var d := Vector3(cos(a), 0, sin(a))
			var ex := minf((bx.size.x / 2 + 0.75) / maxf(absf(d.x), 0.001), (bx.size.z / 2 + 0.75) / maxf(absf(d.z), 0.001))
			ring.append(_near(nm, Vector3(bx.get_center().x, 0.1, bx.get_center().z) + d * ex, 0.45))
		var open := ring.filter(func(x): return x != Vector3.INF).size()
		var worst := 0.0
		var cut := 0
		for k in 6:
			if ring[k] == Vector3.INF or ring[k + 6] == Vector3.INF:
				continue
			var path := NavigationServer3D.map_get_path(nm, ring[k], ring[k + 6], true)
			if path.size() < 2 or path[path.size() - 1].distance_to(ring[k + 6]) > 0.8:
				cut += 1
				continue
			worst = maxf(worst, _len(path) / maxf(1.0, (ring[k] as Vector3).distance_to(ring[k + 6])))
		var why := ""
		if cut > 0:
			boxed += 1
			why += " CUT %d" % cut
		if worst > 4.0:
			detour += 1
			why += " DETOUR x%.1f" % worst
		for dr in m.map.get("doors", []):
			var dc: Vector3 = dr["c"]
			if absf(dc.y - bx.position.y) < 1.5 and bx.grow(0.0).end.y > 0.45 and Vector2(maxf(absf(bx.get_center().x - dc.x) - bx.size.x / 2, 0), maxf(absf(bx.get_center().z - dc.z) - bx.size.z / 2, 0)).length() < 1.2:
				door += 1
				why += " DOOR %s" % dc.snapped(Vector3.ONE * 0.1)
		if why != "" or Game.cmd_arg("all", "") == "1":
			at.out("[NOBJ] %s at %s size %s ring %d/12 worst x%.1f%s" % [kn, c.snapped(Vector3.ONE * 0.1), bx.size.snapped(Vector3.ONE * 0.1), open, worst, why])
	for kn in by:
		at.out("[NOBJ-KIND] %s count %d solid %d max %s" % [kn, by[kn][0], by[kn][1], by[kn][2].snapped(Vector3.ONE * 0.1)])
	# islands on the ground, with the nearest new thing
	var isn := 0
	var isa := 0.0
	for i in range(1, isl.size()):
		var e: Array = isl[i]
		if e[0] < 1.0 or e[2] > 1.2:
			continue
		# (pieces the bake did not join by a shared edge but the server does are no islands)
		var path := NavigationServer3D.map_get_path(nm, main, e[3], true)
		if path.size() > 1 and path[path.size() - 1].distance_to(e[3]) < 0.8:
			continue
		isn += 1
		isa += e[0]
		var best := ""
		var bd := 4.0
		for o in objs:
			var d := Vector2((o["c"] as Vector3).x - e[1].x, (o["c"] as Vector3).z - e[1].z).length()
			if d < bd:
				bd = d
				best = "%s %.1f m" % [o["kind"], d]
		at.out("[NOBJ-ISLAND] %.1f m2 at %s near %s cell %s" % [e[0], (e[1] as Vector3).snapped(Vector3.ONE * 0.1), best, m.map["cells"][clampi(int(e[1].x / 12.0), 0, m.map["cells"].size() - 1)][clampi(int(e[1].z / 12.0), 0, m.map["cells"].size() - 1)] if m.map.has("cells") else ""])
	# hiding places they can walk to
	var cov: Array = m.map.get("cover", [])
	var cbad := 0
	for c in cov:
		if (c as Vector3).y > 1.0:
			continue
		var q: Vector3 = NavigationServer3D.map_get_closest_point(nm, c)
		var ok := q.distance_to(c) < 2.0
		if ok:
			var path := NavigationServer3D.map_get_path(nm, main, q, true)
			ok = path.size() > 1 and path[path.size() - 1].distance_to(q) < 0.8
		if not ok:
			cbad += 1
			if Game.cmd_arg("all", "") == "1":
				at.out("[NOBJ-COVER] %s nearest path %.1f m" % [(c as Vector3).snapped(Vector3.ONE * 0.1), q.distance_to(c)])
	if Game.cmd_arg("shots", "") == "1":
		await _shots(at, p, m, objs)
	at.out("RESULT newobj objects %d solid %d boxed %d detour %d door %d islands %d (%.0f m2) cover %d bad %d area %.0f" % [objs.size(), solid, boxed, detour, door, isn, isa, cov.size(), cbad, isl[0][0]])
	at.get_tree().quit()

static func _shots(at: Node, p: Node, m: Node, objs: Array) -> void:
	var cam := Camera3D.new()
	m.add_child(cam)
	cam.fov = 60.0
	m.hud.visible = false
	p.set_physics_process(false)
	p.global_position += Vector3(0, -60, 0)
	var cnt := {}
	for o in objs:
		var kn: String = o["kind"]
		if int(cnt.get(kn, 0)) >= int(Game.cmd_arg("perkind", "1")):
			continue
		var bx: AABB = o["box"]
		var big: float = maxf(maxf(bx.size.x, bx.size.z), bx.size.y * 1.2)
		var mid := bx.get_center()
		var eye: Vector3 = TR._clear_eye(m, Vector3(mid.x, bx.end.y + 0.15, mid.z), clampf(big * 1.25 + 1.2, 2.2, 14.0), 0.0)
		eye.y = 1.65
		cam.global_position = eye
		cam.look_at(Vector3(mid.x, minf(mid.y, 2.5), mid.z), Vector3.UP)
		cam.make_current()
		for f in 24:
			await at.get_tree().process_frame
		at._snap("nobj_%s_%d" % [kn, int(cnt.get(kn, 0))])
		cnt[kn] = int(cnt.get(kn, 0)) + 1
	# the ways in: a driveway to a petrol station / a car park, a footpath to a house
	var seen := {}
	for pl in m.map.get("town_plots", []):
		var g: String = pl[0]
		var sd: String = pl[2]
		if sd == "" or seen.has(g):
			continue
		seen[g] = true
		var o := Vector3((pl[1].x + 0.5) * 12.0, 0, (pl[1].y + 0.5) * 12.0)
		var out: Vector3 = {"n": Vector3(0, 0, -1), "s": Vector3(0, 0, 1), "w": Vector3(-1, 0, 0), "e": Vector3(1, 0, 0)}[sd]
		cam.global_position = o + out * 12.5 + out.cross(Vector3.UP) * 3.5 + Vector3(0, 1.9, 0)
		cam.look_at(o + out * 4.5 + Vector3(0, 0.6, 0), Vector3.UP)
		cam.make_current()
		for f in 24:
			await at.get_tree().process_frame
		at._snap("nobj_cesta_%s" % g)

# ---- the fight -------------------------------------------------------------------------------------
static func fight(at: Node, p: Node) -> void:
	if p == null or at.step > 0:
		return
	at._skip_brief()
	var m: Node = at.m()
	if not m.started():
		return
	at.step = 1
	p.hp = 1.0e6
	p.max_hp = 1.0e6
	m.hud.inventory_open = false
	seed(int(Game.cmd_arg("seed", "3")) * 77 + 5)
	for a in m.aliens():
		a.queue_free()
	for c in m.civilians():
		c.queue_free()
	await at.get_tree().create_timer(0.5).timeout
	var nm: RID = p.get_world_3d().navigation_map
	var races: PackedStringArray = Game.cmd_arg("races", "jestetan,jestetan,bijec,bijec,lihnoun,lihnoun,grey").split(",")
	var rounds := int(Game.cmd_arg("rounds", "4"))
	var secs := float(Game.cmd_arg("secs", "30"))
	var ss: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	# the soldier's stands: outdoor waypoints, the ones in the middle of things
	var wps := []
	for w in m.map.get("waypoints", []):
		var q := _near(nm, w, 1.0, 0.6)
		var sz: float = m.map["size"]
		if q != Vector3.INF and q.y < 0.7 and q.x > 15 and q.z > 15 and q.x < sz - 15 and q.z < sz - 15:
			wps.append(q)
	var rg := RandomNumberGenerator.new()
	rg.seed = int(Game.cmd_arg("seed", "3"))
	for i in range(wps.size() - 1, 0, -1):
		var j := rg.randi() % (i + 1)
		var t0 = wps[i]
		wps[i] = wps[j]
		wps[j] = t0
	var st := {}        # race -> [samples, push, circle, idle, worst push, first contact sum, n, fails]
	var shots := 0
	var fr := PackedFloat32Array()
	var last_us := Time.get_ticks_usec()
	var hp0: float = p.hp
	var events := []
	for r in mini(rounds, wps.size()):
		var c: Vector3 = wps[r]
		p.global_position = c + Vector3(0, 0.1, 0)
		p.velocity = Vector3.ZERO
		await at.get_tree().create_timer(0.3).timeout
		var before: Array = m.aliens()
		for rc in races:
			for tr in 60:
				var ang := rg.randf() * TAU
				var s := _near(nm, c + Vector3(cos(ang), 0, sin(ang)) * rg.randf_range(18.0, 30.0), 1.0, 0.7)
				if s == Vector3.INF or s.y > 0.8:
					continue
				var pa := NavigationServer3D.map_get_path(nm, s, c, true)
				if pa.size() < 2 or pa[pa.size() - 1].distance_to(c) > 0.8 or _len(pa) > 45.0:
					continue
				m.spawn_alien(rc, s + Vector3(0, 0.2, 0))
				break
		await at.get_tree().create_timer(0.3).timeout
		var al := []
		for a in m.aliens():
			if not a in before:
				al.append(a)
		var info := {}
		for a in al:
			a.react = -1.0
			a.target = p
			a.last_seen = c
			a._enter_combat(p)
			info[a] = {"tr": [], "push": 0.0, "shots": int(a.shots_fired), "ls": 0.0, "first": -1.0, "ev": false}
		var t := 0.0
		var el := 0.0
		last_us = Time.get_ticks_usec()
		while t < secs:
			await at.get_tree().process_frame
			var now := Time.get_ticks_usec()
			var dt := float(now - last_us) / 1.0e6
			last_us = now
			fr.append(dt * 1000.0)
			el += at.get_process_delta_time()
			if el < 0.25:
				continue
			el = 0.0
			t += 0.25
			if int(t * 4) % 8 == 0:
				m.noise(p.global_position, 60.0)
				var tg: Node = null
				for a in al:
					if is_instance_valid(a) and not a.dead and a.visible_to(p) and (tg == null or a.global_position.distance_to(c) < tg.global_position.distance_to(c)):
						tg = a
				if tg:
					p.rotation.y = atan2(p.global_position.x - tg.global_position.x, p.global_position.z - tg.global_position.z)
					tg.damage(4.0, p.global_position + Vector3(0, 1.4, 0), p)
			for a in al:
				if not is_instance_valid(a) or a.dead:
					continue
				var rc := String(a.race)
				if not st.has(rc):
					st[rc] = [0, 0, 0, 0, 0.0, 0.0, 0, 0]
				var e: Dictionary = info[a]
				var tl: Array = e["tr"]
				var ap: Vector3 = a.global_position
				tl.append(ap)
				if tl.size() > 17:
					tl.pop_front()
				st[rc][0] += 1
				var d: float = ap.distance_to(p.global_position)
				if a.shots_fired > int(e["shots"]):
					shots += int(a.shots_fired) - int(e["shots"])
					e["shots"] = int(a.shots_fired)
					e["ls"] = t
					if e["first"] < 0.0:
						e["first"] = t
				if a.R.has("melee") and d < 2.8 and e["first"] < 0.0:
					e["first"] = t
				var hv := Vector2(a.velocity.x, a.velocity.z).length()
				if hv > 0.5 and tl.size() >= 5 and (tl[tl.size() - 5] as Vector3).distance_to(ap) < 0.35 and d > 2.8:
					st[rc][1] += 1
					e["push"] += 0.25
					st[rc][4] = maxf(st[rc][4], e["push"])
					if e["push"] >= 1.5 and not e["ev"]:
						e["ev"] = true
						events.append([rc, ap, a.goal, a.state])
				else:
					e["push"] = 0.0
					e["ev"] = false
				if tl.size() >= 17 and d > 4.0:
					var walk := 0.0
					for k in range(1, tl.size()):
						walk += (tl[k] as Vector3).distance_to(tl[k - 1])
					var net: float = (tl[0] as Vector3).distance_to(ap)
					if walk > 4.0 and net < 1.0:
						st[rc][2] += 1
					if walk < 0.5 and t - float(e["ls"]) > 4.0 and a.visible_to(p) and a.phase != "duck":
						st[rc][3] += 1
		for a in al:
			if is_instance_valid(a):
				var rc := String(a.race)
				if st.has(rc):
					if info[a]["first"] >= 0.0:
						st[rc][5] += info[a]["first"]
						st[rc][6] += 1
					else:
						st[rc][7] += 1
				a.queue_free()
		await at.get_tree().create_timer(0.3).timeout
	var objs := objects(m)
	for ev in events:
		var best := "-"
		var bd := 3.5
		for o in objs:
			var bx: AABB = o["box"]
			var d := Vector2(maxf(absf(bx.get_center().x - ev[1].x) - bx.size.x / 2, 0), maxf(absf(bx.get_center().z - ev[1].z) - bx.size.z / 2, 0)).length()
			if d < bd:
				bd = d
				best = "%s %.1f m" % [o["kind"], d]
		at.out("[FIGHT] stuck %s at %s goal %s state %d near %s" % [ev[0], (ev[1] as Vector3).snapped(Vector3.ONE * 0.1), (ev[2] as Vector3).snapped(Vector3.ONE * 0.1), ev[3], best])
	var tot := [0, 0, 0, 0]
	var worst := 0.0
	var txt := ""
	var fs := 0.0
	var fnn := 0
	var none := 0
	for rc in st:
		var s: Array = st[rc]
		for i in 4:
			tot[i] += s[i]
		worst = maxf(worst, s[4])
		fs += s[5]
		fnn += s[6]
		none += s[7]
		txt += " | %s stuck %.1f%% worst %.1f circle %.1f%% idle %.1f%% first %.1f s none %d" % [rc, 100.0 * s[1] / maxf(1, s[0]), s[4], 100.0 * s[2] / maxf(1, s[0]), 100.0 * s[3] / maxf(1, s[0]), s[5] / maxf(1, s[6]), s[7]]
	fr.sort()
	var sum := 0.0
	for x in fr:
		sum += x
	at.out("[FIGHT] frame avg %.1f ms p99 %.1f max %.1f (%d frames)" % [sum / maxf(1, fr.size()), fr[int(fr.size() * 0.99)] if fr.size() else 0.0, fr[fr.size() - 1] if fr.size() else 0.0, fr.size()])
	if Game.cmd_arg("snap", "") == "1":
		at._snap("newfight")
	at.out("RESULT newfight stuck %.2f%% worst %.1f s circle %.2f%% idle %.2f%% first %.1f s none %d shots %d dmg %.0f%s" % [100.0 * tot[1] / maxf(1, tot[0]), worst, 100.0 * tot[2] / maxf(1, tot[0]), 100.0 * tot[3] / maxf(1, tot[0]), fs / maxf(1, fnn), none, shots, hp0 - p.hp, txt])
	at.get_tree().quit()
