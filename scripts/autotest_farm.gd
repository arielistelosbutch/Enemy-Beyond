extends RefCounted
## farmtest (2026-11-30, Ari: „ve dveřích domů je převrácená židle, která blokuje chození“;
## „stodola ve městě nemá smysl“; „krav je hodně a všude, jsou průchozí, dá se skrze ně střílet“;
## „nesmyslně je slyšet krávu“).
## Checks the mission map:
##  - doorways: nothing solid (layer WORLD) in the doorway and 0.6 m to each side, above a step (0.37-0.87 m)
##  - a barn in a town = bad
##  - cows only on a farm, at most MapGen.COW_MAX, each one stops a bullet (ray through its middle)
##  - the cow you can hear: mission.cow_near() only finds a live cow of this map (none in a town)
## RESULT farmtest doors N blocked B barn X cows C alive A solid S moo M

static func run(at: Node, p: Node) -> void:
	if p == null: return
	at._skip_brief()
	if at.step > 0 or not at.m().started(): return
	at.step = 1
	p.hp = 1.0e6
	await at.get_tree().create_timer(0.5).timeout
	var ms: Node = at.m()
	var map: Dictionary = ms.map
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var blocked := 0
	var skip := [p.get_rid()]
	for d in ms.doors:
		skip.append((d["body"] as CollisionObject3D).get_rid())      # (the door leaves themselves)
	var doors: Array = map.get("doors", [])
	for spec in doors:
		var c: Vector3 = spec["c"]
		var w: float = spec["w"]
		var ax := Vector3(1, 0, 0) if spec["along_x"] else Vector3(0, 0, 1)
		var nrm := Vector3(0, 0, 1) if spec["along_x"] else Vector3(1, 0, 0)
		var sh := BoxShape3D.new()
		var free_w := clampf(w - 0.6, 0.3, 0.6)
		sh.size = Vector3(free_w, 0.5, 0.5) if spec["along_x"] else Vector3(0.5, 0.5, free_w)
		for side in [-1.0, 0.0, 1.0]:
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = sh
			q.collision_mask = Game.WORLD
			q.transform = Transform3D(Basis(), Vector3(c.x, 0.0, c.z) + nrm * side * 0.6 + Vector3(0, 0.62, 0))
			q.exclude = skip
			var hits := space.intersect_shape(q, 4)
			if not hits.is_empty():
				blocked += 1
				var col := hits[0]["collider"] as Node3D
				var info := ""
				for ch in col.get_children():
					if ch is CollisionShape3D and (ch as CollisionShape3D).shape is BoxShape3D:
						info += " box%s@%s" % [str(((ch as CollisionShape3D).shape as BoxShape3D).size), str((ch as Node3D).global_position)]
					elif ch is CollisionShape3D:
						info += " shape@%s" % str((ch as Node3D).global_position)
					elif ch is MeshInstance3D and (ch as MeshInstance3D).mesh:
						info += " mesh:%s" % (ch as MeshInstance3D).mesh.resource_name
				var par := col.get_parent()
				print("[FARM] door %s side %d blocked by %s par %s%s meta %s" % [str(c), int(side), str(col.get_path()).right(70), par.name, info, str(col.get_meta_list())])
				break
	var biome := String(Net.mission_params.get("biome", "farm"))
	var barn: bool = map.get("barn", Vector3.ZERO) != Vector3.ZERO
	var cows: Array = map.get("cows", [])
	var alive: Array = map.get("cows_alive", [])
	var solid := 0
	for cp in cows:
		var v: Vector3 = cp
		var hit := false
		for dirv in [Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0.7, 0, 0.7), Vector3(0.7, 0, -0.7)]:
			for hy in [0.35, 0.8]:
				var rq := PhysicsRayQueryParameters3D.create(v + Vector3(0, hy, 0) - dirv * 3.0, v + Vector3(0, hy, 0) + dirv * 3.0, Game.WORLD)
				rq.exclude = [p.get_rid()]
				var h := space.intersect_ray(rq)
				if not h.is_empty() and (h["position"] as Vector3).distance_to(v + Vector3(0, hy, 0)) < 1.4:
					hit = true
		if hit:
			solid += 1
	# what the mission would moo from (the whole map)
	var moo: Array = ms.cow_near(1.0e5, Vector3(map["size"] / 2.0, 0, map["size"] / 2.0)) if ms.has_method("cow_near") else [-1]
	# (2026-12-09) bučení slyšet z pastviny, ale nikdy ze zástavby (domy, ulice, náves)
	var in_built := 0
	var heard := 0
	var cells: Array = map.get("cells", [])
	for x in cells.size():
		for z in (cells[x] as Array).size():
			for off in [Vector3(6, 0, 6), Vector3(1, 0, 1), Vector3(11, 0, 11)]:
				var q: Vector3 = Vector3(x * 12.0, 0, z * 12.0) + off
				if not ms.has_method("built_up"):
					continue
				var hear: bool = not ms.cow_near(ms.COW_HEAR, q).is_empty()
				if ms.built_up(q):
					in_built += int(hear)
				else:
					heard += int(hear)
	print("[FARM] bučení v zástavbě %d, mimo ni %d míst" % [in_built, heard])
	# (2026-12-09) the creek runs edge to edge as one line, a bridge only where a road crosses it and
	# the road goes on both sides; the silo by the barn / a farmhouse; a country petrol station by a road
	var creek := 0
	var bridges := 0
	var badbridge := 0
	var nn := cells.size()
	for x in nn:
		for z in nn:
			var g := String(cells[x][z])
			if g.begins_with("stream") or g.begins_with("bridge"):
				creek += 1
			if g.begins_with("bridge"):
				bridges += 1
				var d := Vector2i(0, 1) if g.ends_with("_ns") else Vector2i(1, 0)
				for sd in [-1, 1]:
					var n: Vector2i = Vector2i(x, z) + d * sd
					if n.x < 0 or n.y < 0 or n.x >= nn or n.y >= nn:
						continue
					if not String(cells[n.x][n.y]).begins_with("road") and not String(cells[n.x][n.y]) in ["sky", "open"]:
						badbridge += 1
				# a walker can cross: the deck is there under the road's middle
				var c := Vector3(x * 12.0 + 6.0, 0, z * 12.0 + 6.0)
				var rq := PhysicsRayQueryParameters3D.create(c + Vector3(0, 2, 0), c + Vector3(0, -1, 0), Game.WORLD)
				var h := space.intersect_ray(rq)
				if h.is_empty() or (h["position"] as Vector3).y < 0.1:
					badbridge += 1
	if creek > 0 and creek != nn:
		badbridge += 100           # (not one line from edge to edge)
	var silo := "none"
	if map.has("silo"):
		var sc: Vector2i = map["silo"][2]
		silo = String(cells[sc.x][sc.y])
	var fuel := "none"
	for x in nn:
		for z in nn:
			if String(cells[x][z]) == "fuel" and biome != "town":
				fuel = String(map.get("fuel_front", ""))
				if fuel == "":
					fuel = "noroad"
	print("[FARM] potok %d bloků, mostů %d, špatně %d; silo u %s; benzinka %s" % [creek, bridges, badbridge, silo, fuel])
	print("RESULT farmtest %s doors %d blocked %d barn %s cows %d alive %d solid %d moo %d mooin %d creek %d bridges %d badbridge %d silo %s fuel %s" % [
		biome, doors.size(), blocked, str(barn), cows.size(), alive.size(), solid, moo.size(), in_built, creek, bridges, badbridge, silo, fuel])
	at.get_tree().quit()
