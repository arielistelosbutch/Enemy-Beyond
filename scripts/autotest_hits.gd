extends RefCounted
## hitmarkshot: --autotest=hitmarkshot --mtype=terror --biome=town --day=1 --seed=3 [--tag=new] [--oldhits=1]
##   Stopy zásahů (10. 12.): skutečný efekt výstřelu (player._pl_shot_fx) do zdi, dřeva, auta (plech
##   i boční sklo), země a balíku sena. S oknem snímky user://hits_<tag>_<scéna>_<fx|rest>.png zblízka.
##   Nakonec 400 ran z kulometu do jednoho místa a do zdi kolem: počet obtisků drží strop, čas na ránu.
##   RESULT hitmarks hole N wood N dent N divot N crack N skipped [..] cap true ms X
const HM := preload("res://scripts/hit_marks.gd")

static func run(at: Node, p: Node) -> void:
	if p == null: return
	at._skip_brief()
	if at.step > 0 or not at.m().started(): return
	at.step = 1
	var m: Node = at.m()
	p.hp = 1.0e6
	Game.hud_hidden = true
	for a in m.aliens():
		a.set_physics_process(false)
		a.visible = false
		a.global_position += Vector3(0, -200, 0)
	for c in m.get("civilians") if m.get("civilians") is Array else []:
		if is_instance_valid(c): c.visible = false
	await at.get_tree().create_timer(3.0).timeout
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var tag := Game.cmd_arg("tag", "new")
	var shots := _scenes(m, p, space)
	var skipped := []
	var cam := Camera3D.new()
	cam.fov = 55.0
	m.add_child(cam)
	for s in shots:
		if s["from"] == null:
			skipped.append(s["name"])
			continue
		var from: Vector3 = s["from"]
		var aim: Vector3 = s["to"]
		var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + (aim - from).normalized() * 40.0, Game.WORLD | Game.GLASS | 2 | 4 | 8))
		if h.is_empty():
			skipped.append(s["name"])
			continue
		var to: Vector3 = h["position"]
		var nrm: Vector3 = h["normal"]
		var view: Vector3 = to + nrm * float(s.get("dist", 0.8)) + Vector3(0, 0.12, 0) + nrm.cross(Vector3.UP).normalized() * 0.15
		cam.global_position = view
		cam.look_at(to, Vector3.UP if absf(nrm.y) < 0.95 else Vector3.FORWARD)
		cam.current = true
		var spread: Array = s.get("spread", [Vector3.ZERO])
		for o in spread:
			var tt: Vector3 = to + o - nrm * nrm.dot(o)
			p._pl_shot_fx(from, tt + (tt - from).normalized() * 0.01, s.get("snd", "rifle"))
		if DisplayServer.get_name() != "headless":
			await at.get_tree().process_frame
			await RenderingServer.frame_post_draw
			at._snap("hits_%s_%s_fx" % [tag, s["name"]])
			await at.get_tree().create_timer(1.2).timeout
			await RenderingServer.frame_post_draw
			at._snap("hits_%s_%s_rest" % [tag, s["name"]])
		else:
			await at.get_tree().process_frame
	# okno domu / výloha: rozbije se první ranou, v rámu zůstanou střepy
	var panes := 0
	var bl: Array = m.map.get("breakables", [])
	var pane_i := -1
	var best := 1.0e9
	for i in bl.size():
		var b = bl[i]
		if not is_instance_valid(b) or String(b.get_meta("break_kind", "")) != "glass" or b.has_meta("lamp"):
			continue
		var d: float = (b as Node3D).global_position.distance_to(p.global_position)
		if d < best:
			best = d
			pane_i = i
	if pane_i >= 0:
		var b: Node3D = bl[pane_i]
		var bs := Vector3.ONE
		for c in b.get_children():
			if c is MeshInstance3D and c.mesh is BoxMesh: bs = (c.mesh as BoxMesh).size
		var thin := 0
		for i in 3:
			if bs[i] < bs[thin]: thin = i
		var nn: Vector3 = b.global_transform.basis[thin].normalized()
		var ctr: Vector3 = b.global_position
		cam.global_position = ctr + nn * 1.6 + Vector3(0, 0.15, 0) + nn.cross(Vector3.UP).normalized() * 0.4
		cam.look_at(ctr, Vector3.UP)
		cam.current = true
		m._pl_break(pane_i)
		for i in 4:
			await at.get_tree().process_frame
		if DisplayServer.get_name() != "headless":
			await at.get_tree().create_timer(1.8).timeout
			await RenderingServer.frame_post_draw
			at._snap("hits_%s_window_rest" % tag)
	for q in m.get_meta("hm_panes", []):
		if is_instance_valid(q): panes += 1
	if pane_i < 0: skipped.append("window")
	# počty podle druhu
	var cnt := {"hole": 0, "wood": 0, "dent": 0, "divot": 0}
	for d in m.get_meta("hit_marks", []):
		if not is_instance_valid(d): continue
		for k in cnt:
			if HM._tex.has(k) and (d as Decal).texture_albedo == HM._tex[k][0]:
				cnt[k] += 1
	var cracks := 0
	for q in m.get_meta("hm_cracks", []):
		if is_instance_valid(q): cracks += 1
	# zátěž: 400 ran kulometu do zdi
	var ms := 0.0
	var wall = shots[0]
	if wall["from"] != null:
		var t0 := Time.get_ticks_usec()
		var rng := RandomNumberGenerator.new()
		rng.seed = 3
		var side: Vector3 = (wall["to"] - wall["from"]).cross(Vector3.UP).normalized()
		for i in 400:
			var tt: Vector3 = wall["to"] + side * rng.randf_range(-1.5, 1.5) + Vector3(0, rng.randf_range(-0.8, 0.8), 0)
			p._pl_shot_fx(wall["from"], tt + (tt - wall["from"]).normalized() * 0.3, "minigun")
		ms = (Time.get_ticks_usec() - t0) / 1000.0 / 400.0
	var fxs := []
	var pools: Dictionary = m.get_meta("hm_fx", {})
	for k in pools:
		fxs.append("%s:%d" % [k, pools[k].size()])
	at.out("[HITS] fx " + " ".join(fxs))
	var cap: bool = m.get_meta("hit_marks", []).size() <= HM.MAX_MARKS
	at.out("RESULT hitmarks hole %d wood %d dent %d divot %d crack %d pane %d skipped %s cap %s ms %.3f" % [cnt["hole"], cnt["wood"], cnt["dent"], cnt["divot"], cracks, panes, str(skipped), str(cap), ms])
	at.get_tree().quit()

## Scény: [{name, from, to, snd, spread, dist}] – from null, když se na mapě nenašly.
static func _scenes(m: Node, p: Node, space: PhysicsDirectSpaceState3D) -> Array:
	var out := []
	var home: Vector3 = p.global_position
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	# zeď (omítka/cihla, ne rozbitelná ze skla)
	var wall := {"name": "wall", "from": null, "to": null}
	for k in 800:
		var t := home + Vector3(rng.randf_range(-70, 70), 0, rng.randf_range(-70, 70))
		var g := space.intersect_ray(PhysicsRayQueryParameters3D.create(t + Vector3(0, 30, 0), t + Vector3(0, -10, 0), Game.WORLD))
		if g.is_empty() or (g["normal"] as Vector3).y < 0.9:
			continue
		var cg: Vector3 = g["position"] + Vector3(0, 1.4, 0)
		var dir := Vector3(0, 0, -1).rotated(Vector3.UP, rng.randf() * TAU)
		var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(cg, cg + dir * 4.0, Game.WORLD))
		if h.is_empty() or absf((h["normal"] as Vector3).y) > 0.2 or (h["position"] as Vector3).distance_to(cg) < 2.0:
			continue
		var c: Object = h["collider"]
		var r: Array = HM._surf_of(c as Node, h, m) if not c.has_meta("break_kind") else ["hard" if String(c.get_meta("break_kind")) == "brick" else "x", ""]
		if r[0] != "hard" or c.has_meta("wreck"):
			continue
		wall = {"name": "wall", "from": cg, "to": h["position"], "spread": [Vector3.ZERO, Vector3(0.22, 0.1, 0).rotated(Vector3.UP, dir.angle_to(Vector3.FORWARD)), Vector3(-0.15, -0.2, 0.0)]}
		break
	out.append(wall)
	# dřevo: rozbitelný dřevěný kus (prkna, plot, bedna) – kolmo na jeho nejtenčí stranu
	var wood := {"name": "wood", "from": null, "to": null}
	for b in m.map.get("breakables", []):
		if not is_instance_valid(b) or not (String(b.get_meta("break_kind", "")) in ["wood", "crate"]):
			continue
		var cs: CollisionShape3D = null
		for ch in b.get_children():
			if ch is CollisionShape3D and ch.shape is BoxShape3D:
				cs = ch
		if cs == null:
			continue
		var sz: Vector3 = (cs.shape as BoxShape3D).size
		var xf: Transform3D = cs.global_transform
		var ax := 0
		for i in 3:
			if sz[i] < sz[ax]: ax = i
		var nn: Vector3 = xf.basis[ax].normalized()
		if absf(nn.y) > 0.3 or sz[(ax + 1) % 3] < 0.4 or sz[(ax + 2) % 3] < 0.4:
			continue
		var ctr: Vector3 = xf.origin
		for sgn in [1.0, -1.0]:
			var fr: Vector3 = ctr + nn * sgn * 2.5
			var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(fr, ctr, Game.WORLD | Game.GLASS))
			if not h.is_empty() and h["collider"] == b:
				wood = {"name": "wood", "from": fr, "to": ctr, "spread": [Vector3.ZERO, Vector3(0, 0.18, 0)]}
				break
		if wood["from"] != null:
			break
	if wood["from"] == null and m.get("wreck"):
		var w = m.wreck
		for i in w.kind.size():
			if w.kind[i] == "tree" and w.nodes[i] != null:
				var bs: Vector3 = w.base[i] + Vector3(0, 1.2, 0)
				for k in 8:
					var fr: Vector3 = bs + Vector3(2.5, 0, 0).rotated(Vector3.UP, k * TAU / 8)
					var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(fr, bs, Game.WORLD))
					if not h.is_empty() and h["collider"].has_meta("wreck"):
						wood = {"name": "wood", "from": fr, "to": bs, "dist": 0.6}
						break
				if wood["from"] != null:
					break
	out.append(wood)
	# auto: plech a boční sklo
	var car := {"name": "car", "from": null, "to": null}
	var glass := {"name": "carglass", "from": null, "to": null}
	if m.get("wreck"):
		var w = m.wreck
		for i in w.kind.size():
			if w.kind[i] != "car" or w.nodes[i] == null:
				continue
			var n: Node3D = w.nodes[i]
			var bx: Vector3 = n.global_transform.basis.x.normalized()
			var ctr: Vector3 = w.base[i] + Vector3(0, 0.55, 0)
			for sgn in [1.0, -1.0]:
				var fr: Vector3 = ctr + bx * sgn * 3.0
				var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(fr, ctr, Game.WORLD))
				if not h.is_empty() and h["collider"].has_meta("wreck"):
					car = {"name": "car", "from": fr, "to": ctr, "spread": [Vector3.ZERO, Vector3(0.0, 0.12, 0.25)]}
					break
			for mi in n.find_children("*", "MeshInstance3D", true, false):
				var tris: PackedVector3Array = HM._glass_of((mi as MeshInstance3D).mesh)
				var xf: Transform3D = (mi as MeshInstance3D).global_transform
				for t in range(0, tris.size(), 3):
					var a: Vector3 = xf * tris[t]
					var b2: Vector3 = xf * tris[t + 1]
					var c2: Vector3 = xf * tris[t + 2]
					var nn := (b2 - a).cross(c2 - a)
					if nn.length() < 0.02: continue      # malý trojúhelník
					nn = nn.normalized()
					if absf(nn.y) > 0.5 or absf(nn.dot(bx)) < 0.7: continue      # boční okno
					var ctg := (a + b2 + c2) / 3.0
					for sgn in [1.0, -1.0]:
						var fr: Vector3 = ctg + nn * sgn * 2.5 + Vector3(0, 0.3, 0)
						if (fr - w.base[i]).length() < (ctg - w.base[i]).length():
							continue
						glass = {"name": "carglass", "from": fr, "to": ctg, "dist": 0.7}
						break
					if glass["from"] != null: break
				if glass["from"] != null: break
			if car["from"] != null and glass["from"] != null:
				break
	out.append(car)
	out.append(glass)
	# země před vojákem
	var gfr: Vector3 = home + Vector3(0, 1.6, 0)
	var gto: Vector3 = home + Vector3(0, 0, -4.0).rotated(Vector3.UP, p.rotation.y)
	out.append({"name": "ground", "from": gfr, "to": gto, "dist": 0.9, "spread": [Vector3.ZERO, Vector3(0.3, 0, 0.2)]})
	# brokovnice do zdi
	if wall["from"] != null:
		out.append({"name": "shotgun", "from": wall["from"], "to": wall["to"] + Vector3(0, 0.5, 0), "snd": "shotgun", "dist": 1.0,
			"spread": [Vector3.ZERO, Vector3(0.08, 0.05, 0), Vector3(-0.06, 0.09, 0), Vector3(0.03, -0.08, 0)]})
	return out
