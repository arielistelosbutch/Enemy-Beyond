extends RefCounted
## towntest (2026-12-09, Ari: „benzínky a parkoviště musí mít vždycky napojení na tu hlavní silnici…
## domy by měli mít chodníky napojené na tu hlavní cestu“, „ve městě se pořád nachází boudičky se
## dřevem… na předměstí budiž“, „bučení krav jenom na venkově“).
## Each house, petrol station and car park of the town has a street side; at a petrol station / car
## park the pavement in front of it is broken (a ray down hits the asphalt, not the kerb), and the way
## from the house door / the plot over the verge to the pavement is free (nothing solid in it at knee
## and chest height). Firewood only on the edge of the town. No cow, no moo.
## RESULT towntest plots P lonely L drives D kerb_in_drive K paths H blocked B woodpiles W inner I cows C

const B := 12.0
const MG := preload("res://scripts/map_gen.gd")

static func _free(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3, skip: Array) -> bool:
	for y in [0.5, 1.3]:
		var rq := PhysicsRayQueryParameters3D.create(a + Vector3(0, y, 0), b + Vector3(0, y, 0), Game.WORLD)
		rq.exclude = skip
		var h := space.intersect_ray(rq)
		if not h.is_empty():
			print("[TOWN] blocked %s -> %s at %s by %s %s" % [str(a), str(b), str(h.position), str((h.collider as Node).get_path()), str((h.collider as Node).get_parent().get_children().map(func(c): return c.name).slice(0, 6))])
			var cn := h.collider as Node
			for ch in cn.get_children():
				if ch is CollisionShape3D and (ch as CollisionShape3D).shape is BoxShape3D:
					print("[TOWN]   box ", (ch as CollisionShape3D).global_position, " size ", ((ch as CollisionShape3D).shape as BoxShape3D).size, " meta ", cn.get_meta_list())
			for mv in Engine.get_main_loop().root.get_node("Mission").map.get("untangle_moves", []):
				if (mv[2] as Vector3).distance_to(h.position) < 3.0:
					print("[TOWN]   moved here: ", mv[0], " from ", mv[1], " to ", mv[2])
			return false
	return true

static func run(at: Node, p: Node) -> void:
	if p == null: return
	at._skip_brief()
	if at.step > 0 or not at.m().started(): return
	at.step = 1
	p.hp = 1.0e6
	await at.get_tree().create_timer(0.5).timeout
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var skip := [p.get_rid()]
	var info: Dictionary = at.m().map
	var n := int(roundf(float(info.get("size", 0.0)) / B)) if info.has("size") else 0
	var plots: Array = info.get("town_plots", [])
	var lonely := 0
	var drives := 0
	var kerb := 0
	var paths := 0
	var blocked := 0
	for pl in plots:
		var kind: String = pl[0]
		var cell: Vector2i = pl[1]
		var side: String = pl[2]
		if side == "":
			lonely += 1
			at.out("[TOWN] no street: %s %s" % [kind, str(cell)])
			continue
		var o := Vector3(cell.x * B, 0, cell.y * B)
		if kind in ["fuel", "parking"]:
			drives += 1
			var rng: Array = MG.DRIVE[kind][side]
			var mid: float = (rng[0] + rng[1]) / 2.0
			# the pavement's middle line, 3.4 m off the street's axis = 2.6 m into the street block
			var at_kerb: Vector3
			var inner: Vector3
			match side:
				"n": at_kerb = o + Vector3(mid, 0, -2.6); inner = o + Vector3(mid, 0, 2.0)
				"s": at_kerb = o + Vector3(mid, 0, B + 2.6); inner = o + Vector3(mid, 0, B - 2.0)
				"w": at_kerb = o + Vector3(-2.6, 0, mid); inner = o + Vector3(2.0, 0, mid)
				"e": at_kerb = o + Vector3(B + 2.6, 0, mid); inner = o + Vector3(B - 2.0, 0, mid)
			var rq := PhysicsRayQueryParameters3D.create(at_kerb + Vector3(0, 3, 0), at_kerb + Vector3(0, -1, 0), Game.WORLD)
			rq.exclude = skip
			var h := space.intersect_ray(rq)
			if not h.is_empty() and (h.position as Vector3).y > 0.1:
				kerb += 1
				at.out("[TOWN] kerb in the driveway of %s %s y %.2f" % [kind, str(cell), (h.position as Vector3).y])
			if not _free(space, inner, at_kerb, skip):
				blocked += 1
		else:
			paths += 1
			var pts: Array = MG.PATH_PTS[kind][side]
			for i in pts.size() - 1:
				var a: Vector2 = pts[i]
				var b2: Vector2 = pts[i + 1]
				# from just outside the door (0.4 m off the wall) to the pavement
				var a3 := o + Vector3(a.x, 0, a.y)
				var b3 := o + Vector3(b2.x, 0, b2.y)
				if i == 0:
					a3 = a3.move_toward(b3, 0.4)
				if not _free(space, a3, b3, skip):
					blocked += 1
					break
	var wood := 0
	var inner_wood := 0
	for w in info.get("woodpiles", []):
		wood += 1
		var c: Vector2i = w[0]
		if n > 0 and c.x > 0 and c.y > 0 and c.x < n - 1 and c.y < n - 1:
			inner_wood += 1
			at.out("[TOWN] firewood inside the town at %s" % str(c))
	var cows: int = info.get("cows", []).size() + info.get("cows_alive", []).size()
	at.out("RESULT towntest plots %d lonely %d drives %d kerb_in_drive %d paths %d blocked %d woodpiles %d inner %d cows %d" % [plots.size(), lonely, drives, kerb, paths, blocked, wood, inner_wood, cows])
	at.get_tree().quit()
