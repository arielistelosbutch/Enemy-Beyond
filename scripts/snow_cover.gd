extends Node
## (2026-12-09, Ari: „Můžeme přidat navátý sníh na budovy? … Dej si s tím hodně práce, ať ty modely
## vypadají dobře“) Snow that the wind has laid on the town, on a snow map only. Nothing over the network:
## every machine builds the same snow from the same map and the same wind (the mission seed).
##  1. A map of the sky: over every half metre of the map the height of the highest solid thing
##     (rays from above, a few rows a frame, during the briefing). The world shaders whiten what faces the
##     sky where the sky sees it (world.gdshader snow_on: roofs, ledges, wall tops, car roofs, crowns of
##     trees) - only the topmost surface of each spot, so not the people or their guns.
##  2. Caps on the pitched roofs: a cushion of snow 10-20 cm thick on each slope, thicker on the lee side,
##     a rounded roll hanging over the eaves, thin at the gables and round the chimney, a cornice at the
##     ridge on the lee side, sastrugi ripples from the wind, icicles under the eaves. One mesh per roof,
##     a child of the roof (if the roof goes, its snow goes with it).
##  3. Cushions on flat roofs (sheds, porches, canopies) and on the window ledges on the outside.
##  4. Drifts at the foot of walls, hedges, fences, cars: one height-field mesh for the whole map, highest
##     in the lee of the wind, not in doorways, not round the ships.
## FPS: the shader adds one texture read; caps, cushions and drifts are a few meshes (one per roof, one
## for the ledges and cushions, one for the drifts). --oldsnow=1: none of it.

const CELL := 0.5               # the sky map's step (m)
const ROWS_PER_FRAME := 24      # rays: rows of the sky map cast per frame
const DRIFT_R := 2.4            # how far from a wall a drift reaches (m)
const DRIFT_H := 0.55           # the highest drift in the lee of a tall wall (m)
const CAP_T := 0.15             # the snow on a roof slope (m, before wind)
const SNOW_COL := Color(0.86, 0.88, 0.92)
const ICE_COL := Color(0.78, 0.88, 0.97)

var m: Node
var mroot: Node3D
var size := 84.0
var nx := 0
var nz := 0
var top := PackedFloat32Array()
var wind := Vector3.FORWARD
var ready_done := false
var build_ms := 0.0
var _stats := {"caps": 0, "drifts": 0, "sills": 0, "icicles": 0, "slabs": 0, "beds": 0}
var _mats: Array = []
var _tex: ImageTexture
var _rng := RandomNumberGenerator.new()

static func wanted(mission: Node) -> bool:
	return String(mission.map.get("terrain", "")) == "snow" and Game.cmd_arg("oldsnow", "") != "1"

func setup(mission: Node) -> void:
	m = mission
	name = "SnowCover"
	mroot = m.find_child("Nav", true, false) as Node3D
	size = float(m.map.get("size", 84.0))
	nx = int(ceil(size / CELL)) + 1
	nz = nx
	wind = Vector3.FORWARD.rotated(Vector3.UP, m._wx_dir_angle())
	_rng.seed = Net.mission_seed * 97 + 5
	_build.call_deferred()

func stats() -> Dictionary:
	var s := _stats.duplicate()
	s["ms"] = build_ms
	return s

# ---- 1. the sky map ----------------------------------------------------------------------
func _build() -> void:
	# the ground of a fresh map is in the physics only after a physics step
	await get_tree().physics_frame
	await get_tree().physics_frame
	if mroot == null:
		return
	var t0 := Time.get_ticks_usec()
	var space := mroot.get_world_3d().direct_space_state
	var ex: Array[RID] = []
	for g in ["players", "aliens", "civilians"]:
		for n in get_tree().get_nodes_in_group(g):
			if n is CollisionObject3D:
				ex.append((n as CollisionObject3D).get_rid())
	top.resize(nx * nz)
	var q := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.ZERO, Game.WORLD)
	q.exclude = ex
	var spent := 0.0
	for iz in nz:
		for ix in nx:
			var x := ix * CELL
			var z := iz * CELL
			q.from = Vector3(x, 60.0, z)
			q.to = Vector3(x, -2.0, z)
			var hit := space.intersect_ray(q)
			top[iz * nx + ix] = (hit["position"] as Vector3).y if not hit.is_empty() else -1.0
		if iz % ROWS_PER_FRAME == ROWS_PER_FRAME - 1:
			spent += (Time.get_ticks_usec() - t0) / 1000.0
			await get_tree().process_frame
			if not is_instance_valid(mroot):
				return
			t0 = Time.get_ticks_usec()
	_ships_off()
	var t1 := Time.get_ticks_usec()
	_make_texture()
	_flag_map()
	var tp := Time.get_ticks_usec()
	await get_tree().process_frame
	if not is_instance_valid(mroot):
		return
	_roof_caps()
	_stats["ms_caps"] = (Time.get_ticks_usec() - tp) / 1000.0
	tp = Time.get_ticks_usec()
	_cushions()
	_stats["ms_cushions"] = (Time.get_ticks_usec() - tp) / 1000.0
	await get_tree().process_frame
	if not is_instance_valid(mroot):
		return
	tp = Time.get_ticks_usec()
	_drifts()
	_stats["ms_drifts"] = (Time.get_ticks_usec() - tp) / 1000.0
	_flower_beds()
	_stats["ms_rays"] = (t1 - t0) / 1000.0
	spent += (Time.get_ticks_usec() - t1) / 1000.0 + (t1 - t0) / 1000.0
	build_ms = spent
	ready_done = true
	if Game.autotest() != "":
		print("[SNOW] built in %.0f ms: caps %d drifts %d sills %d slabs %d icicles %d beds %d" % [build_ms,
			_stats["caps"], _stats["drifts"], _stats["sills"], _stats["slabs"], _stats["icicles"], _stats["beds"]])

func top_at(p: Vector3) -> float:
	var ix := clampi(roundi(p.x / CELL), 0, nx - 1)
	var iz := clampi(roundi(p.z / CELL), 0, nz - 1)
	return top[iz * nx + ix]

## The ships (ours just landed, theirs hot from the crash): no snow on them, no drifts round them.
var _nodrift := PackedByteArray()
func _ships_off() -> void:
	_nodrift.resize(nx * nz)
	_nodrift.fill(0)
	var boxes: Array = []
	for s in get_tree().get_nodes_in_group("our_ship"):
		if s is Node3D:
			boxes.append(_world_aabb(s as Node3D))
	var un = m.map.get("ufo_node", null)
	if un is Node3D and is_instance_valid(un):
		boxes.append(_world_aabb(un as Node3D))
	for b in boxes:
		var bb: AABB = (b as AABB).grow(1.2)
		for iz in range(maxi(0, int(bb.position.z / CELL)), mini(nz, int(bb.end.z / CELL) + 2)):
			for ix in range(maxi(0, int(bb.position.x / CELL)), mini(nx, int(bb.end.x / CELL) + 2)):
				_nodrift[iz * nx + ix] = 1
				if top[iz * nx + ix] > 0.4:
					top[iz * nx + ix] = 999.0
	for d in m.map.get("doors", []):
		var c: Vector3 = d["c"]
		for iz in range(maxi(0, int((c.z - 1.5) / CELL)), mini(nz, int((c.z + 1.5) / CELL) + 2)):
			for ix in range(maxi(0, int((c.x - 1.5) / CELL)), mini(nx, int((c.x + 1.5) / CELL) + 2)):
				if Vector2(ix * CELL - c.x, iz * CELL - c.z).length() < 1.45:
					_nodrift[iz * nx + ix] = 1

func _world_aabb(n: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var g := mi as MeshInstance3D
		if g.mesh == null:
			continue
		var bb: AABB = g.global_transform * g.get_aabb()
		if first:
			out = bb
			first = false
		else:
			out = out.merge(bb)
	if first:
		out = AABB(n.global_position - Vector3(4, 0, 4), Vector3(8, 4, 8))
	return out

func _make_texture() -> void:
	var img := Image.create_from_data(nx, nz, false, Image.FORMAT_RF, top.to_byte_array())
	_tex = ImageTexture.create_from_image(img)

## Every material of the map's geometry gets the sky map. The shader whitens only the topmost surface
## of each spot (no instance flags: those run out of buffer with thousands of pieces), so people and
## their guns stay clean - at most the tops of the boots get a little.
func _flag_map() -> void:
	_set_mats(mroot)

func _set_mats(root: Node) -> void:
	var rect := Vector4(-CELL / 2.0, -CELL / 2.0, 1.0 / (nx * CELL), 1.0 / (nz * CELL))
	var found := {}
	var list: Array = root.find_children("*", "GeometryInstance3D", true, false)
	if root is GeometryInstance3D:
		list.append(root)
	for n in list:
		var mats: Array = [(n as GeometryInstance3D).material_override]
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mi := n as MeshInstance3D
			for i in mi.mesh.get_surface_count():
				mats.append(mi.get_surface_override_material(i))
				mats.append(mi.mesh.surface_get_material(i))
		for mt in mats:
			if mt is ShaderMaterial and ((mt as ShaderMaterial).shader == Game.WORLD_SHADER or (mt as ShaderMaterial).shader == Game.METAL_SHADER):
				found[mt] = true
	for mt in found:
		var sm := mt as ShaderMaterial
		if sm.get_shader_parameter("snow_map") == _tex:
			continue
		sm.set_shader_parameter("snow", float(sm.get_meta("snow", TEX_SNOW.get(String(sm.get_meta("tex", "")), 1.0))))
		sm.set_shader_parameter("snow_map", _tex)
		sm.set_shader_parameter("snow_rect", rect)
		_mats.append(sm)

## How much a surface keeps: the roads are driven to slush, the tiles of a pitched roof are under
## the modelled cap (only their red edge shows below it).
const TEX_SNOW := {"asphalt": 0.3, "dirt": 0.62}

## Pieces built after the snow with materials nobody had yet.
func flag(n: Node) -> void:
	if ready_done:
		_set_mats(n)

func _exit_tree() -> void:
	# the materials are shared by every mission: the next one (in the summer) starts without snow
	for mt in _mats:
		if is_instance_valid(mt):
			(mt as ShaderMaterial).set_shader_parameter("snow", 0.0)

# ---- helpers: a sheet of snow over a grid ------------------------------------------------
## Steps from 0 to @a len: dense at the ends (the rounded edges), about @a step in the middle.
static func _steps(len: float, step: float, edge: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for e in edge:
		if float(e) < len * 0.5:
			out.append(float(e))
	var a: float = out[out.size() - 1] if out.size() > 0 else 0.0
	var b: float = len - a
	var n := maxi(1, int(ceil((b - a) / step)))
	for i in range(1, n):
		out.append(a + (b - a) * i / n)
	for i in range(edge.size() - 1, -1, -1):
		if float(edge[i]) < len * 0.5:
			out.append(len - float(edge[i]))
	return out

func _noise(x: float, y: float) -> float:
	# a smooth value noise from the mission seed (cheap; same on every machine)
	var ix := floori(x)
	var iy := floori(y)
	var fx := x - ix
	var fy := y - iy
	fx = fx * fx * (3.0 - 2.0 * fx)
	fy = fy * fy * (3.0 - 2.0 * fy)
	var a := _h(ix, iy)
	var b := _h(ix + 1, iy)
	var c := _h(ix, iy + 1)
	var d := _h(ix + 1, iy + 1)
	return lerpf(lerpf(a, b, fx), lerpf(c, d, fx), fy)

func _h(x: int, y: int) -> float:
	var n := (x * 374761393 + y * 668265263 + Net.mission_seed * 69069) & 0x7fffffff
	n = ((n ^ (n >> 13)) * 1274126177) & 0x7fffffff
	return float(n & 0xffff) / 65535.0

static var _snow_m: Material
static func snow_mat() -> Material:
	return Game.mat("snow", 0.5)

static func ice_mat() -> Material:
	return Game.color_mat(ICE_COL)

# ---- 2. the pitched roofs ----------------------------------------------------------------
func _roof_caps() -> void:
	for n in mroot.get_children():
		if not n is Node3D or String((n as Node3D).get_meta("prop", "")) != "house_roof":
			continue
		for mi in (n as Node3D).find_children("*", "MeshInstance3D", true, false):
			_roof_cap(mi as MeshInstance3D)
		Game.load_step(-1.0)      # (keep the loading screen alive)

## (the roof model is the same in every house: read its tiles once)
static var _roof_info := {}

func _roof_cap(mi: MeshInstance3D) -> void:
	var mesh := mi.mesh
	if mesh == null:
		return
	if not _roof_info.has(mesh):
		var tl := PackedVector3Array()
		var ch := AABB()
		var hc := false
		var surfs := []
		for si in mesh.get_surface_count():
			var mat := mesh.surface_get_material(si)
			var nm: String = mat.resource_name if mat else ""
			if nm.begins_with("VRoofTile"):
				tl.append_array(mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX])
				surfs.append(si)
			elif nm in ["VBrick", "VStoneDark", "VStone", "VSoot"]:
				for p in mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]:
					if not hc:
						ch = AABB(p, Vector3.ZERO)
						hc = true
					ch = ch.expand(p)
		_roof_info[mesh] = [tl, ch, hc, surfs]
	var info: Array = _roof_info[mesh]
	var tiles: PackedVector3Array = info[0]
	var chim: AABB = info[1]
	var has_chim: bool = info[2]
	for si in info[3]:
		var act := mi.get_active_material(si)
		if act is ShaderMaterial:
			(act as ShaderMaterial).set_shader_parameter("snow", 0.0)
	if tiles.size() < 8:
		return
	var x0 := INF
	var x1 := -INF
	var zmax := 0.0
	for p in tiles:
		x0 = minf(x0, p.x)
		x1 = maxf(x1, p.x)
		zmax = maxf(zmax, absf(p.z))
	var sc: Vector3 = mi.global_transform.basis.get_scale()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ice := SurfaceTool.new()
	ice.begin(Mesh.PRIMITIVE_TRIANGLES)
	var icicles := 0
	for side in [-1.0, 1.0]:
		# the slope through the tops of the tiles (as _roof_shell: the collision)
		var ye := -INF
		var yr := -INF
		for p in tiles:
			if p.z * side < 0.0:
				continue
			var az := absf(p.z)
			if az > zmax - 0.25: ye = maxf(ye, p.y)
			if az > 0.35 and az < 0.6: yr = maxf(yr, p.y)
		if ye == -INF or yr == -INF:
			continue
		var k := (ye - yr) / maxf(zmax - 0.475, 0.01)
		var c := -INF
		for p in tiles:
			if p.z * side >= 0.0 and absf(p.z) > 0.3:
				c = maxf(c, p.y - k * absf(p.z))
		# which way the wind blows over this slope: the lee side gets the heap, the windward side less
		var out_w: Vector3 = (mi.global_transform.basis * Vector3(0, 0, side)).normalized()
		var lee := clampf(out_w.dot(wind), -1.0, 1.0)
		var t_side := CAP_T * (1.0 + 0.32 * lee)
		var ridge := Vector3(0, c + 0.005, 0)
		var eave := Vector3(0, c + k * zmax + 0.005, side * zmax)
		var a := (eave - ridge)
		var slope_len := a.length()
		a = a / slope_len
		var nrm: Vector3 = Vector3(0, absf(a.z), -a.y * signf(a.z)).normalized()
		if nrm.y < 0.0:
			nrm = -nrm
		# thickness in the model's own units (the roof is scaled to the house)
		var ty := 1.0 / maxf(sc.y, 0.2)
		var lip := 0.09 / maxf(sc.z, 0.2)
		var s_steps := _steps(slope_len, 0.28, [0.0, 0.04, 0.12, 0.25])
		var v_steps := _steps(x1 - x0 - 0.04, 0.32, [0.0, 0.015, 0.05, 0.11, 0.2])
		var rows := []
		for s in s_steps:
			var row := []
			for vv in v_steps:
				var x: float = x0 + 0.02 + vv
				var p := ridge + a * s + Vector3(x, 0, 0)
				var d_edge := minf(x - x0 - 0.02, x1 - 0.02 - x)
				var e_g := sqrt(clampf(d_edge / 0.22, 0.0, 1.0))
				var u: float = s / slope_len
				# the ridge: blown clean on the windward side, a cornice on the lee side
				var e_r: float = smoothstep(0.0, 0.22, u) if lee < 0.2 else 0.55 + 0.45 * smoothstep(0.0, 0.18, u) + 0.35 * maxf(lee, 0.0) * (1.0 - smoothstep(0.0, 0.16, u))
				var gx: Vector3 = mi.global_transform * p
				var wav := _noise(gx.x * 0.7, gx.z * 0.7) * 0.3 + _noise(gx.x * 2.1 + 7.0, gx.z * 2.1) * 0.12
				var rip := 0.05 * sin((gx.x * wind.x + gx.z * wind.z) * 7.0 + _noise(gx.x, gx.z) * 3.0)
				var t := t_side * e_g * e_r * (0.85 + wav + rip)
				# round the chimney: none right at it, a little heap on its lee side
				if has_chim:
					var cd := _box_dist(chim, Vector2(p.x, p.z))
					if cd < 0.0:
						t = -0.06 * ty
					else:
						var cc := chim.get_center()
						var back := Vector3(p.x - cc.x, 0, p.z - cc.z)
						var lee_c := (mi.global_transform.basis * back).normalized().dot(wind)
						t *= smoothstep(0.0, 0.25, cd)
						t += 0.07 * maxf(lee_c, 0.0) * (1.0 - smoothstep(0.0, 0.7, cd)) * smoothstep(0.0, 0.1, cd)
				row.append([p, t * ty, e_g])
			rows.append(row)
		# the sheet
		var base := 0
		var verts := PackedVector3Array()
		var cols := v_steps.size()
		for r in rows.size():
			for col in cols:
				var e: Array = rows[r][col]
				verts.append((e[0] as Vector3) + nrm * (e[1] as float) - nrm * 0.012 * ty)
		# the roll over the eave: a half round from the top of the snow over the edge and under it
		var last: Array = rows[rows.size() - 1]
		var roll_n := 6
		for j in range(1, roll_n + 1):
			var th := PI * j / roll_n
			for col in cols:
				var e: Array = last[col]
				var t2: float = maxf(e[1], 0.0)
				var half := t2 * 0.5 + 0.012 * ty
				var cen: Vector3 = (e[0] as Vector3) + nrm * (t2 * 0.5 - 0.012 * ty)
				var droop := Vector3(0, -0.035 * ty * sin(th * 0.5) * float(e[2]), 0)
				verts.append(cen + nrm * half * cos(th) + a * lip * float(e[2]) * sin(th) + droop)
		var total_rows := rows.size() + roll_n
		for r in total_rows - 1:
			for col in cols - 1:
				var i0 := base + r * cols + col
				var i1 := i0 + 1
				var i2 := i0 + cols
				var i3 := i2 + 1
				# (wind the triangles so they face up out of the slope on both sides)
				# (Godot: front faces are clockwise)
				if side > 0.0:
					_tri(st, verts[i0], verts[i1], verts[i2])
					_tri(st, verts[i1], verts[i3], verts[i2])
				else:
					_tri(st, verts[i0], verts[i2], verts[i1])
					_tri(st, verts[i1], verts[i2], verts[i3])
		# the gable ends of the roll and the sheet: close them where the sheet is thick
		# (thickness goes to nothing at the gables, so the edge is a soft round already)
		# icicles under the eave, from the bottom of the roll
		var bottom_row := rows.size() + roll_n - 1
		var xs := x0 + 0.15
		while xs < x1 - 0.15:
			var gx2: Vector3 = mi.global_transform * Vector3(xs, eave.y, eave.z)
			var nn := _noise(gx2.x * 1.7, gx2.z * 1.7)
			if nn > 0.32:
				var col2 := clampi(int(round((xs - x0 - 0.02) / maxf(x1 - x0 - 0.04, 0.01) * (cols - 1))), 0, cols - 1)
				var tip: Vector3 = verts[base + bottom_row * cols + col2]
				tip = Vector3(xs, tip.y + 0.01 * ty, tip.z - a.z * 0.01)
				var ln := (0.04 + pow(_rng.randf(), 2.6) * (0.38 if lee > 0.0 else 0.22)) * (nn + 0.3)
				_icicle(ice, tip, ln, sc)
				icicles += 1
			xs += _rng.randf_range(0.07, 0.3) / maxf(sc.x, 0.2)
	var am: ArrayMesh = st.commit()
	st.clear()
	# (generate_normals needs indexed geometry: index and smooth)
	var st2 := SurfaceTool.new()
	st2.create_from(am, 0)
	st2.index()
	st2.generate_normals()
	var out := st2.commit()
	out.surface_set_material(0, snow_mat())
	if icicles > 0:
		ice.generate_normals()
		ice.commit(out)
		out.surface_set_material(1, ice_mat())
	var cap := MeshInstance3D.new()
	cap.name = "SnowCap"
	cap.mesh = out
	cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	mi.add_child(cap)
	_stats["caps"] += 1
	_stats["icicles"] += icicles

static func _box_dist(b: AABB, p: Vector2) -> float:
	var dx := maxf(b.position.x - p.x, p.x - b.end.x)
	var dz := maxf(b.position.z - p.y, p.y - b.end.z)
	if dx < 0.0 and dz < 0.0:
		return maxf(dx, dz)
	return Vector2(maxf(dx, 0.0), maxf(dz, 0.0)).length()

static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)

## A hanging icicle: a thin six-sided cone pointing down (in the roof's scaled space: keep it round).
func _icicle(st: SurfaceTool, at: Vector3, ln: float, sc: Vector3) -> void:
	var r := (0.012 + ln * 0.07)
	var tip := at + Vector3(_rng.randf_range(-0.01, 0.01) / sc.x, -ln / sc.y, 0)
	var ring := []
	for i in 6:
		var an := TAU * i / 6.0
		ring.append(at + Vector3(cos(an) * r / sc.x, 0, sin(an) * r / sc.z))
	for i in 6:
		var p0: Vector3 = ring[i]
		var p1: Vector3 = ring[(i + 1) % 6]
		st.add_vertex(p0)
		st.add_vertex(tip)
		st.add_vertex(p1)

# ---- 3. flat roofs and the window ledges -------------------------------------------------
func _cushions() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any := false
	# flat roofs under open sky (a ceiling under a pitched roof is not)
	for rs in m.map.get("roof_slabs", []):
		var c: Vector3 = rs[0]
		var sz: Vector3 = rs[1]
		if absf(top_at(c) - c.y) > 0.2 or minf(sz.x, sz.z) < 1.0:
			continue
		_pillow(st, c, Vector2(sz.x + 0.06, sz.z + 0.06), 0.13 + _noise(c.x, c.z) * 0.06, 0.1)
		_stats["slabs"] += 1
		any = true
	# the ledges under the windows, on the outside (the side with less over it)
	for w in m.map.get("windows", []):
		var c0: Vector3 = w["c"]
		var n: Vector3 = w["n"]
		var sill: float = w["sill"]
		var ww: float = w["w"]
		var ta := top_at(c0 + n * 0.75)
		var tb := top_at(c0 - n * 0.75)
		if absf(ta - tb) < 0.3:
			continue      # (a wall inside the house: both sides under the same roof)
		var out_n: Vector3 = n if ta < tb else -n
		if minf(ta, tb) > c0.y + 6.0:
			continue
		var along := Vector3(n.z, 0, n.x)
		# the ledge sticks out 0.09 m from the 0.25 m wall; the snow from the glass to its edge
		var cen := c0 + out_n * (0.125 + 0.05) + Vector3(0, sill + 0.045, 0)
		var size2: Vector2 = Vector2(ww + 0.1, 0.12) if absf(along.x) > 0.5 else Vector2(0.12, ww + 0.1)
		_pillow(st, cen, size2, 0.055 + 0.03 * _noise(cen.x * 3.0, cen.z * 3.0), 0.035)
		_stats["sills"] += 1
		any = true
	if not any:
		return
	st.index()
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "SnowCushions"
	mi.mesh = st.commit()
	mi.material_override = snow_mat()
	mroot.add_child(mi)

## A cushion of snow on a flat top: centre @a c (the top surface), @a sz across, @a t thick, rounded
## over the edges in @a edge (m), a little lumpy.
func _pillow(st: SurfaceTool, c: Vector3, sz: Vector2, t: float, edge: float) -> void:
	var xs := _steps(sz.x, 0.3, [0.0, edge * 0.15, edge * 0.45, edge])
	var zs := _steps(sz.y, 0.3, [0.0, edge * 0.15, edge * 0.45, edge])
	var verts := []
	for z in zs:
		var row := []
		for x in xs:
			var d := minf(minf(x, sz.x - x), minf(z, sz.y - z))
			var e := sqrt(clampf(d / edge, 0.0, 1.0))
			var p := c + Vector3(x - sz.x / 2.0, 0, z - sz.y / 2.0)
			var h := t * e * (0.9 + 0.2 * _noise(p.x * 1.3, p.z * 1.3)) - 0.012
			row.append(p + Vector3(0, h, 0))
		verts.append(row)
	for r in zs.size() - 1:
		for k in xs.size() - 1:
			var a: Vector3 = verts[r][k]
			var b: Vector3 = verts[r][k + 1]
			var cc: Vector3 = verts[r + 1][k]
			var d2: Vector3 = verts[r + 1][k + 1]
			_tri(st, a, b, cc)
			_tri(st, b, d2, cc)

# ---- 4. the drifts at the foot of the walls ----------------------------------------------
func _drifts() -> void:
	var n := nx * nz
	# ground: what the sky sees at the ground (a pavement, a kerb); tall: walls, hedges, cars, fences
	var ground := PackedByteArray()
	ground.resize(n)
	var src_h := PackedFloat32Array()
	src_h.resize(n)
	var dist := PackedFloat32Array()
	dist.resize(n)
	var dirx := PackedFloat32Array()
	dirx.resize(n)
	var dirz := PackedFloat32Array()
	dirz.resize(n)
	dist.fill(99.0)
	for i in n:
		var t := top[i]
		ground[i] = 1 if t > -0.5 and t < 0.3 and _nodrift[i] == 0 else 0
		if t >= 0.75 and t < 900.0:
			dist[i] = 0.0
			src_h[i] = t
	# a distance map (two passes, each cell remembers its wall: chamfer with the source's offset)
	var sx := PackedInt32Array()
	sx.resize(n)
	var sz := PackedInt32Array()
	sz.resize(n)
	for i in n:
		sx[i] = i % nx
		sz[i] = i / nx
	var lim := DRIFT_R / CELL + 1.5
	for pass_i in 2:
		var zr: Array = range(nz) if pass_i == 0 else range(nz - 1, -1, -1)
		var xr: Array = range(nx) if pass_i == 0 else range(nx - 1, -1, -1)
		var dd: int = -1 if pass_i == 0 else 1
		for iz in zr:
			for ix in xr:
				var i: int = iz * nx + ix
				if dist[i] == 0.0:
					continue
				for o in [[dd, 0], [0, dd], [dd, dd], [-dd, dd]]:
					var jx: int = ix + int(o[0])
					var jz: int = iz + int(o[1])
					if jx < 0 or jz < 0 or jx >= nx or jz >= nz:
						continue
					var j: int = jz * nx + jx
					if dist[j] > lim:
						continue
					var ox := sx[j]
					var oz := sz[j]
					var dv := Vector2(ix - ox, iz - oz).length()
					if dv < dist[i]:
						dist[i] = dv
						sx[i] = ox
						sz[i] = oz
						src_h[i] = src_h[oz * nx + ox]
	# the height of the drift over each cell
	var hgt := PackedFloat32Array()
	hgt.resize(n)
	var cells_r := DRIFT_R / CELL
	for i in n:
		if ground[i] == 0 or dist[i] > cells_r:
			continue
		var ix := i % nx
		var iz := i / nx
		var away := Vector3(ix - sx[i], 0, iz - sz[i])
		var lee: float = away.normalized().dot(wind) if away.length() > 0.01 else 0.0
		var tall := clampf((src_h[i] - 0.3) / 2.2, 0.15, 1.0)
		var reach := clampf(0.45 + 0.55 * tall + 0.25 * lee, 0.3, 1.25)
		var f := 1.0 - clampf((dist[i] - 0.5) / (cells_r * reach), 0.0, 1.0)
		f = f * f * (3.0 - 2.0 * f)
		var x := ix * CELL
		var z := iz * CELL
		var wav := 0.75 + 0.5 * _noise(x * 0.45, z * 0.45)
		hgt[i] = DRIFT_H * tall * (0.55 + 0.45 * lee) * f * wav
	# the mesh: cells that are ground, the wall cells next to them are pulled to the wall's face
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var space := mroot.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.ZERO, Game.WORLD)
	var vpos := {}
	var tris := 0
	for iz in nz - 1:
		Game.load_step(-1.0)
		for ix in nx - 1:
			var ids := [iz * nx + ix, iz * nx + ix + 1, (iz + 1) * nx + ix, (iz + 1) * nx + ix + 1]
			var g := 0
			var hmax := 0.0
			for id in ids:
				g += ground[id]
				hmax = maxf(hmax, hgt[id])
			if g == 0 or hmax < 0.02:
				continue
			var ok := true
			var ps := []
			for id in ids:
				var p = _drift_vertex(id, ground, hgt, dist, space, q, vpos)
				if p == null:
					ok = false
					break
				ps.append(p)
			if not ok:
				continue
			_tri(st, ps[0], ps[1], ps[2])
			_tri(st, ps[1], ps[3], ps[2])
			tris += 2
	if tris == 0:
		return
	st.index()
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "SnowDrifts"
	mi.mesh = st.commit()
	mi.material_override = snow_mat()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mroot.add_child(mi)
	_stats["drifts"] = tris / 2

## Where a corner of the drift mesh sits: on the ground at its height, or (a wall cell next to the
## ground) against the face of the wall; null = inside a house (no drift there).
func _drift_vertex(id: int, ground: PackedByteArray, hgt: PackedFloat32Array, dist: PackedFloat32Array, space: PhysicsDirectSpaceState3D, q: PhysicsRayQueryParameters3D, cache: Dictionary):
	if cache.has(id):
		return cache[id]
	var ix := id % nx
	var iz := id / nx
	var p := Vector3(ix * CELL, 0.0, iz * CELL)
	var out = null
	if ground[id] == 1:
		out = p + Vector3(0, maxf(top[id], 0.0) + hgt[id] - 0.03, 0)
	elif dist[id] == 0.0 or top[id] > 0.3:
		# a wall (or under the eaves): find a ground neighbour and the wall's face from it
		var best_h := -1.0
		var from := Vector3.ZERO
		for o in [[1, 0], [-1, 0], [0, 1], [0, -1]]:
			var jx: int = ix + int(o[0])
			var jz: int = iz + int(o[1])
			if jx < 0 or jz < 0 or jx >= nx or jz >= nz:
				continue
			var j := jz * nx + jx
			if ground[j] == 1 and hgt[j] > best_h:
				best_h = hgt[j]
				from = Vector3(jx * CELL, 0.0, jz * CELL)
		if best_h >= 0.0:
			var hy := maxf(best_h * 0.5, 0.12)
			q.from = from + Vector3(0, hy, 0)
			q.to = p + Vector3(0, hy, 0)
			var hit := space.intersect_ray(q)
			var face: Vector3 = (hit["position"] as Vector3) if not hit.is_empty() else p
			var dirv := (p - from).normalized()
			out = Vector3(face.x, 0.0, face.z) + dirv * 0.06 + Vector3(0, best_h * 1.08 - 0.03, 0)
	cache[id] = out
	return out

# ---- the flower beds of the park: in the winter only the stone rim and the soil ---------
static var _winter_beds := {}
func _flower_beds() -> void:
	for n in mroot.find_children("*", "Node3D", true, false):
		if String((n as Node3D).get_meta("prop", "")) != "flower_bed" and not String(n.name).begins_with("FlowerBed"):
			continue
		for g in (n as Node3D).find_children("*", "MeshInstance3D", true, false) + ([n] if n is MeshInstance3D else []):
			var mi := g as MeshInstance3D
			if mi.mesh == null or mi.has_meta("winter"):
				continue
			for i in mi.mesh.get_surface_count():
				var mt := mi.mesh.surface_get_material(i)
				var nm: String = mt.resource_name if mt else ""
				if nm == "VLeaves" or nm.begins_with("VFlower"):
					mi.set_surface_override_material(i, _hidden_mat())
			mi.set_meta("winter", true)
			_stats["beds"] += 1

static var _hid: StandardMaterial3D
static func _hidden_mat() -> StandardMaterial3D:
	if _hid == null:
		_hid = StandardMaterial3D.new()
		_hid.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_hid.albedo_color = Color(0, 0, 0, 0)
		_hid.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return _hid
