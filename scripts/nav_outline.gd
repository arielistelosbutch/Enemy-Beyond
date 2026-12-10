extends RefCounted
## (2026-12-10, Ari: „rozhodně nechci, aby se vetřelci někde zasekávali o objekty“) The outline of a
## solid prop cut out of the paths. The paths are baked from the surfaces of the collisions in steps of
## 20 cm: a car's bumper (0.45 m), boot (0.7), bonnet (1.0) and roof (1.4) made a staircase, so did a
## heap of rubble, a wreck, crates - the paths led OVER them, no alien can climb that, and it leaned on
## the car until it gave up. Each cluster of pieces higher than a step gets the convex outline of its
## footprint as a NavigationObstacle3D: the paths go round it. It is a child of the prop's own body, so
## a car that blew up or a fence shot to pieces takes its outline with it.
## `--oldoutline=1` = as before (A/B).

## Things one walks on or into: ships, roofs, mounds, the chapel's inside.
const SKIP := ["dropship", "heli", "pelikan", "sokol", "mars_hq", "v_house_roof", "v_crater", "v_dune", "v_chapel", "v_ab_lift", "v_ab_cage"]
const STEP := 0.42           # m: up to here everybody steps over it (alien StepUp.ALIEN)
const REACH := 1.2           # m: pieces that start higher (a shelter's roof, branches) do not count
const THIN := 0.45           # m: posts, trunks, planks - nothing to stand on, the paths go round anyway

static var _cache := {}

static func old() -> bool:
	return Game.cmd_arg("oldoutline", "") == "1"

## Outlines of all props under @a root (called just before the paths are baked). Returns how many.
static func add_all(root: Node3D) -> int:
	if old():
		return 0
	var n_ob := 0
	for n in root.find_children("*", "Node3D", true, false):
		if n.has_meta("model") and not n.has_meta("stone"):
			n_ob += add(n)
	return n_ob

## Seats, tables, shelves built from boxes (also in the saved tiles): thin slabs floating 0.3-1.1 m over
## the floor. The paths took a chair for a step up to the table and led across the pub's tables.
const FLOORS := [0.0, 3.0]
static func add_slabs(root: Node3D) -> int:
	if old():
		return 0
	var n_ob := 0
	for b in root.get_children():
		if not b is StaticBody3D or b.has_meta("under_ramp") or b.has_meta("model") or (b as StaticBody3D).collision_layer & 1 == 0:
			continue
		for c in b.get_children():
			if not c is CollisionShape3D or not (c as CollisionShape3D).shape is BoxShape3D:
				continue
			var s: Vector3 = ((c as CollisionShape3D).shape as BoxShape3D).size
			# a low bank (snow, a kerb of a bed) a bit higher than a step: 0.5 m looks like one to the bake
			var bank := s.y > 0.3 and minf(s.x, s.z) >= THIN and maxf(s.x, s.z) < 6.0
			if not bank and (s.y > 0.15 or minf(s.x, s.z) < 0.3 or maxf(s.x, s.z) > 2.6):
				break
			var xf: Transform3D = (c as CollisionShape3D).global_transform
			if xf.basis.y.normalized().y < 0.98:
				break
			var lo: float = xf.origin.y - s.y / 2.0
			var fl := -1.0
			for f in FLOORS:
				if bank:
					if lo < f + 0.2 and minf(s.y, lo + s.y - f) > STEP and lo + s.y < f + 0.66:      # (a bed stands on the 10 cm floor: one step)
						fl = f
				elif lo > f + 0.3 and lo < f + 1.1:
					fl = f
			if fl < 0.0:
				break
			var ob := NavigationObstacle3D.new()
			ob.name = "Outline"
			ob.avoidance_enabled = false
			ob.affect_navigation_mesh = true
			ob.height = lo - fl + s.y + 0.2
			var v3 := PackedVector3Array()
			for k in [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)]:
				var w: Vector3 = xf.basis * Vector3(k.x * s.x / 2.0, 0, k.z * s.z / 2.0)
				v3.append(Vector3(w.x, 0, w.z))
			ob.vertices = v3
			ob.top_level = true
			b.add_child(ob)
			ob.global_transform = Transform3D(Basis(), Vector3(xf.origin.x, fl, xf.origin.z))
			n_ob += 1
			break
	return n_ob

## Little islands of the paths nobody can walk to (inside a closed container, between stacked drums, on
## top of a crate): an alien sent "to the nearest point of the paths" by a hiding place ended up looking
## for a way into a steel box. Pieces on the ground under ISLAND m2 that nothing joins to the rest go.
## (also the sealed hollow under a giant ship's skirt, 490 m2: the nearest point of the paths was in there)
const ISLAND := 2000.0
## @a under: the team's own base passes 30 (Nav's meta "island"): there the biggest piece is the strip of
## earth round it, not the rooms.
static func prune(nm: NavigationMesh, keep := PackedVector3Array(), under := ISLAND) -> int:
	if old() or nm == null:
		return 0
	var vs := nm.get_vertices()
	var n := nm.get_polygon_count()
	if n < 2:
		return 0
	var par := PackedInt32Array()
	par.resize(n)
	var polys := []
	for i in n:
		par[i] = i
		polys.append(nm.get_polygon(i))
	var at := {}          # corner -> a polygon that has it (touching at a corner is enough: rather keep than cut)
	for i in n:
		for j in polys[i]:
			var v: Vector3 = vs[j]
			var key := Vector3i(roundi(v.x * 10.0), roundi(v.y * 2.0), roundi(v.z * 10.0))
			for dy in [0, -1, 1]:
				var k2: Vector3i = key + Vector3i(0, dy, 0)
				if at.has(k2):
					var a := i
					while par[a] != a: a = par[a]
					var b: int = at[k2]
					while par[b] != b: b = par[b]
					par[a] = b
					par[i] = b
			at[key] = i
	var area := {}
	var low := {}
	var linked := {}
	for i in n:
		var r := i
		while par[r] != r: r = par[r]
		par[i] = r
		var pg: PackedInt32Array = polys[i]
		var ar := 0.0
		for j in range(2, pg.size()):
			ar += (vs[pg[j - 1]] - vs[pg[0]]).cross(vs[pg[j]] - vs[pg[0]]).length() / 2.0
		area[r] = float(area.get(r, 0.0)) + ar
		low[r] = minf(float(low.get(r, 99.0)), vs[pg[0]].y)
	for q in keep:         # the piece each end of a ladder or a jump really stands on
		var best := 1.5
		var who := -1
		for i in n:
			var pg: PackedInt32Array = polys[i]
			if absf(vs[pg[0]].y - q.y) < 1.5 and vs[pg[0]].distance_squared_to(q) < 900.0:
				var d := _gap(vs, pg, q)
				if d < best:
					best = d
					who = par[i]
		if who >= 0:
			linked[who] = true
	var main := -1        # the biggest piece on the ground always stays
	for r in area:
		if low[r] < 1.3 and (main < 0 or area[r] > area[main]):
			main = r
	var gone := 0
	var left := []
	for i in n:
		var r: int = par[i]
		if r != main and area[r] < under and low[r] < 1.3 and not linked.has(r):
			gone += 1
		else:
			left.append(polys[i])
	if gone > 0:
		nm.clear_polygons()
		for pg in left:
			nm.add_polygon(pg)
	return gone

## How far (seen from above) is @a p from a piece of the paths; 0 = on it.
static func _gap(vs: PackedVector3Array, pg: PackedInt32Array, p: Vector3) -> float:
	var q := Vector2(p.x, p.z)
	var pts := PackedVector2Array()
	for j in pg:
		pts.append(Vector2(vs[j].x, vs[j].z))
	if Geometry2D.is_point_in_polygon(q, pts):
		return 0.0
	var best := INF
	for j in pts.size():
		best = minf(best, q.distance_to(Geometry2D.get_closest_point_to_segment(q, pts[j], pts[(j + 1) % pts.size()])))
	return best

## Hiding places nobody fits into (between two parked cars, inside a container, behind stacked drums):
## an alien that chose one stopped at the nearest point of the paths and stood there in the open.
## Takes them out of @a cover (metres from the paths > @a far). Returns how many.
static func prune_cover(nm: NavigationMesh, cover: Array, far := 2.0) -> int:
	if old() or nm == null or cover.is_empty():
		return 0
	const CELL := 6.0
	var vs := nm.get_vertices()
	var grid := {}
	for i in nm.get_polygon_count():
		var pg := nm.get_polygon(i)
		var r := Rect2(Vector2(vs[pg[0]].x, vs[pg[0]].z), Vector2.ZERO)
		for j in pg:
			r = r.expand(Vector2(vs[j].x, vs[j].z))
		r = r.grow(far)
		for x in range(floori(r.position.x / CELL), floori(r.end.x / CELL) + 1):
			for z in range(floori(r.position.y / CELL), floori(r.end.y / CELL) + 1):
				var k := Vector2i(x, z)
				if not grid.has(k): grid[k] = []
				(grid[k] as Array).append(pg)
	var gone := 0
	for c in range(cover.size() - 1, -1, -1):
		var p: Vector3 = cover[c]
		var ok := false
		for pg in grid.get(Vector2i(floori(p.x / CELL), floori(p.z / CELL)), []):
			var lo := INF
			var hi := -INF
			for j in pg:
				lo = minf(lo, vs[j].y)
				hi = maxf(hi, vs[j].y)
			if p.y > lo - 1.5 and p.y < hi + 1.0 and _gap(vs, pg, p) <= far:
				ok = true
				break
		if not ok:
			cover.remove_at(c)
			gone += 1
	return gone

## Ends of ladders and jumps in the paths: their pieces stay.
static func link_ends(root: Node3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	for l in root.find_children("*", "NavigationLink3D", true, false):
		out.append((l as NavigationLink3D).get_global_start_position())
		out.append((l as NavigationLink3D).get_global_end_position())
	return out

## The outline(s) of one prop instance.
static func add(n: Node3D) -> int:
	var key := String(n.get_meta("model", ""))
	if old() or key == "" or key in SKIP or key.begins_with("ufo") or n.has_meta("nocol"):
		return 0
	var bodies: Array = n.find_children("*", "StaticBody3D", true, false)
	if bodies.is_empty():
		return 0
	var plan: Array
	if n.has_meta("break") or bodies.any(func(b): return b.has_meta("break")):
		plan = _build(n, bodies)       # (may have lost a piece already)
	else:
		if not _cache.has(key):
			_cache[key] = _build(n, bodies)
		plan = _cache[key]
	var made := 0
	for e in plan:
		var pts := PackedVector2Array()
		for q in e["hull"]:
			var w: Vector3 = n.global_transform * Vector3(q.x, 0, q.y)
			pts.append(Vector2(w.x, w.z))
		var hull := Geometry2D.convex_hull(pts)
		if hull.size() < 4:
			continue
		var base := n.global_position
		var ob := NavigationObstacle3D.new()
		ob.name = "Outline"
		ob.avoidance_enabled = false
		ob.affect_navigation_mesh = true
		var ky: float = n.global_transform.basis.get_scale().y
		ob.height = float(e["top"]) * ky + 0.3
		var v3 := PackedVector3Array()
		for q in hull:
			v3.append(Vector3(q.x - base.x, 0, q.y - base.z))
		ob.vertices = v3
		ob.top_level = true
		(bodies[int(e["b"])] as Node).add_child(ob)
		ob.global_transform = Transform3D(Basis(), base)
		made += 1
	return made

## [{hull: PackedVector2Array in the prop's space, top, b: body index}]
static func _build(n: Node3D, bodies: Array) -> Array:
	var inv := n.global_transform.affine_inverse()
	var parts := []        # [Rect2, points, top, body]
	for bi in bodies.size():
		var sb: StaticBody3D = bodies[bi]
		if sb.collision_layer & 1 == 0:
			continue
		for c in sb.get_children():
			if not c is CollisionShape3D or (c as CollisionShape3D).shape == null or (c as CollisionShape3D).disabled:
				continue
			var xf: Transform3D = inv * (c as CollisionShape3D).global_transform
			var sh: Shape3D = (c as CollisionShape3D).shape
			var vs := PackedVector3Array()
			if sh is ConvexPolygonShape3D:
				vs = (sh as ConvexPolygonShape3D).points
			elif sh is ConcavePolygonShape3D:
				vs = (sh as ConcavePolygonShape3D).get_faces()
			else:
				vs = sh.get_debug_mesh().surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var r := Rect2()
			var lo := INF
			var hi := -INF
			var p2 := PackedVector2Array()
			for i in vs.size():
				var v: Vector3 = xf * vs[i]
				lo = minf(lo, v.y)
				hi = maxf(hi, v.y)
				var q := Vector2(v.x, v.z)
				p2.append(q)
				r = Rect2(q, Vector2.ZERO) if i == 0 else r.expand(q)
			if p2.is_empty() or hi <= STEP or lo > REACH:
				continue
			parts.append([r, p2, hi, bi])
	# pieces that touch from above are one cluster
	var out := []
	while not parts.is_empty():
		var cur: Array = parts.pop_back()
		var rects := [cur[0]]
		var pts: PackedVector2Array = cur[1]
		var top: float = cur[2]
		var again := true
		while again:
			again = false
			for i in range(parts.size() - 1, -1, -1):
				var hit := false
				for r in rects:
					if (r as Rect2).grow(0.06).intersects(parts[i][0], true):
						hit = true
						break
				if hit:
					rects.append(parts[i][0])
					pts.append_array(parts[i][1])
					top = maxf(top, parts[i][2])
					parts.remove_at(i)
					again = true
		var hull := Geometry2D.convex_hull(pts)
		if hull.size() < 4:
			continue
		# a thin thing: nothing to climb on
		var thin := INF
		for i in hull.size() - 1:
			var d := (hull[i + 1] - hull[i]).normalized()
			var a := INF
			var b := -INF
			for q in hull:
				var t := d.cross(q - hull[i])
				a = minf(a, t)
				b = maxf(b, t)
			thin = minf(thin, b - a)
		if thin < THIN:
			continue
		out.append({"hull": hull, "top": top, "b": cur[3]})
	return out
