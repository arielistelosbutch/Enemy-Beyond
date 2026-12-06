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
	print("RESULT farmtest %s doors %d blocked %d barn %s cows %d alive %d solid %d moo %d" % [
		biome, doors.size(), blocked, str(barn), cows.size(), alive.size(), solid, moo.size()])
	at.get_tree().quit()
