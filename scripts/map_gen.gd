extends RefCounted
const WreckScript := preload("res://scripts/wreck.gd")
## Builds a random night map from 12 m blocks, like UFO's map blocks: fields,
## pastures, a farmhouse, a barn, woods, a road, the crashed UFO and the
## Kondor (dropship). Same seed = same map on every machine.

const BLOCK := 12.0
const FitCollision := preload("res://scripts/fit_collision.gd")
const ZFix := preload("res://scripts/zfix.gd")
var N := 7                 # blocks per side: see SIZES
const SIZES := {"small": 8, "medium": 10, "large": 12, "huge": 15, "colossal": 18}
const SIZE_NAMES := {"small": "malá", "medium": "střední", "large": "velká", "huge": "obrovská", "colossal": "kolosální"}
var terrain := "temperate"   # temperate / snow (loud steps, snowfall) / desert

var rng := RandomNumberGenerator.new()
var root: Node3D
var nav: NavigationRegion3D
var info := {
	"player_spawns": [], "alien_spawns": [], "waypoints": [], "cover": [],
	"evac": Vector3.ZERO, "ufo": Vector3.ZERO, "lights": [], "surfaces": [], "size": BLOCK * N,
	"elec_lights": [], "sounds": [], "barn": Vector3.ZERO, "house": Vector3.ZERO,
	"windows": [], "roofs": [], "doors": [], "cows": [], "cows_alive": [], "circle": Vector3.ZERO, "truck": Vector3.ZERO, "breakables": [], "landmarks": [], "vip_spots": [], "town_plots": [], "woodpiles": [],
}
var us := 2                # how many blocks the ship takes on a side
var _sky_x := -9           # the Kondor's column (roads keep off it)
## (0.7x nové mise) what lies where the UFO would: "" = the UFO, "convoy" = a stranded convoy on the
## road, "jet" = the wreck of our Sokol, "none" = nothing (the quarantined village)
var site := ""
var _circle_done := false

var biome := "farm"
var capturing := false        # (MapPieces.capture: the editor takes a block down into data)
## (2026-11-30, Ari: „ve dveřích je převrácená židle, která blokuje chození“) while true, box() and
## cyl() build without collision: small knocked-over clutter must not stop a merc or a civilian.
var _no_collide := false
var _into: Node3D = null      # box() / cyl() build into this node instead of the map (a table knocked over as one)
static var _box_meshes := {}
var _cap_calls: Array = []
var mtype := "crash"
var ufo_kind := "scout"

var _t0 := 0
var _seed := 0
func build(parent: Node3D, map_seed: int, params := {}) -> Dictionary:
	_t0 = Time.get_ticks_msec()
	rng.seed = map_seed
	_seed = map_seed
	biome = params.get("biome", "farm")
	mtype = params.get("type", "crash")
	if mtype == "recovery":
		mtype = String(params.get("of_type", "crash"))     # (the same place as the mission where the team fell)
	N = int(SIZES.get(params.get("size", "medium"), 7))
	# which ship: given (air war, quick missions), else by mission type and map size
	ufo_kind = params.get("ufo", "")
	if not ufo_kind in ["scout", "raider", "harvester", "battleship", "supply"]:
		match mtype:
			"crash": ufo_kind = "scout" if rng.randf() < 0.6 else "raider"
			"landed", "bug":
				ufo_kind = "harvester" if params.get("size", "") in ["large", "huge", "colossal"] else "raider"
				# later in the war the giants come down: a battleship or a supply ship
				if params.get("late", false) and params.get("size", "") in ["huge", "colossal"] and rng.randf() < 0.55:
					ufo_kind = "battleship" if rng.randf() < 0.5 else "supply"
			_: ufo_kind = "raider"
	if ufo_kind in ["battleship", "supply"] and N < 12:
		N = 12
	if ufo_kind == "harvester" and N < 8:
		N = 8          # a big ship needs room around it
	terrain = params.get("terrain", "temperate")
	if biome == "polar":
		terrain = "snow"
	info["size"] = BLOCK * N
	info["terrain"] = terrain
	# (Ari 27. 11.) the trees of the place: the Americas have cacti in the deserts, the Old World palms
	var lon := float(params.get("lon", 0.0))
	match terrain:
		"desert": flora = "desert_am" if lon < -30.0 else "desert"
		"dry": flora = "dry_am" if lon < -30.0 else "dry"
		"tropic": flora = "tropic"
		_: flora = ""
	if Game.cmd_arg("oldflora", "") == "1":
		flora = ""
	if mtype == "mars":
		N = 8
		terrain = "mars"
		info["size"] = BLOCK * N
		info["terrain"] = "mars"
	nav = NavigationRegion3D.new()
	nav.name = "Nav"
	var nm := NavigationMesh.new()
	# fine enough that 1.2 m doorways and stairs stay open after the agent margin
	nm.agent_radius = 0.4
	nm.agent_height = 1.6
	nm.agent_max_climb = 0.4
	nm.agent_max_slope = 46.0
	nm.cell_size = 0.2
	nm.cell_height = 0.2
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 0xFFFFFFFF & ~(64 | 128)     # doors open, glass breaks: not walls for the paths
	nav.navigation_mesh = nm
	parent.add_child(nav)
	var nmap: RID = parent.get_world_3d().navigation_map
	NavigationServer3D.map_set_cell_size(nmap, 0.2)
	NavigationServer3D.map_set_cell_height(nmap, 0.2)
	NavigationServer3D.map_set_link_connection_radius(nmap, 1.6)
	root = nav

	if mtype == "mars":
		_mars()
		_borders()
		_stone_obstacles()
		Game.load_step(Game.BUILD_TILES_TO)
		_zfix()
		Game.load_step(Game.BUILD_TILES_TO + 0.10)
		nav.bake_navigation_mesh(false)
		_prune_paths()
		Game.load_step(Game.BUILD_MAP_TO)
		return info
	# layout: UFO 2x2 somewhere in the middle, the Kondor at an edge block
	var grid := []
	for x in N:
		grid.append([])
		for z in N:
			grid[x].append("")
	us = 4 if ufo_kind in ["battleship", "supply"] else 2
	var ux := rng.randi_range(N / 2 - us / 2, N / 2 - us / 2 + 1)
	var uz := rng.randi_range(N / 2 - us / 2, N / 2 - us / 2 + 1)
	if biome == "base":
		uz = N - us           # they landed at the far end of the ravine
	site = String({"convoy": "convoy", "pilot": "jet", "quarantine": "none"}.get(mtype, ""))
	if site == "":
		for dx in us:
			for dz in us:
				grid[ux + dx][uz + dz] = "ufo"
		info["ufo"] = Vector3((ux + us / 2.0) * BLOCK, 0, (uz + us / 2.0) * BLOCK)
	elif site == "convoy":
		# two blocks of one road column: the trucks stand on it, the road runs on to both edges
		grid[ux][uz] = "convoy"
		grid[ux][uz + 1] = "convoy"
		info["convoy_at"] = Vector3(ux * BLOCK + BLOCK / 2, 0, (uz + 1) * BLOCK)
	elif site == "jet":
		for dx in 2:
			for dz in 2:
				grid[ux + dx][uz + dz] = "jet"
		info["jet"] = Vector3((ux + 1) * BLOCK, 0, (uz + 1) * BLOCK)
	# the Kondor: one block in from the edge, an open block in front of its nose and beside its wings
	# (it used to stand with its nose against the edge of the world)
	var sx := rng.randi_range(1, N - 2)
	for k in 30:
		if site != "convoy" or absi(sx - ux) >= 2:
			break
		sx = rng.randi_range(1, N - 2)     # (the convoy's road keeps clear of the landing place)
	# (2026-11-26 Ari: the Kondor sometimes landed with its ramp straight at the UFO - its crew outside
	# saw the team the moment the ramp fell and five Ještěřani shot down the ramp) the ramp looks into
	# the map (+z): not in the UFO's own columns, but off to the side, the far side when there is room
	if site == "" and Game.cmd_arg("oldlz", "") == "":
		var uc := ux + us / 2.0
		if absf(sx + 0.5 - uc) < 2.0:
			var far_x := 1 if uc > N / 2.0 else N - 2
			if absf(far_x + 0.5 - uc) >= 2.0 and grid[far_x][1] == "":
				sx = far_x
	grid[sx][1] = "sky"
	for dx in [-1, 0, 1]:
		for dz in [0, 1]:
			if grid[sx + dx][dz] == "":
				grid[sx + dx][dz] = "open"
	_sky_x = sx
	if site == "convoy":
		for z in N:
			if grid[ux][z] == "":
				grid[ux][z] = ("street" if biome in ["town", "industrial", "base"] else "road") + "_ns"
	_lay_roads(grid, ux, uz)
	if Game.cmd_arg("oldstream", "") == "":
		_lay_stream(grid, ux, uz)
	# the landmarks of each kind of place first, then the fill around them
	var extra := maxi(0, (N * N - 49) / 12)     # bigger maps: more of everything
	var farm := ["house", "barn", "house2", "garden", "ruin" if rng.randf() < 0.5 else "orchard"]
	if rng.randf() < 0.5:
		farm.append("fuel")
	for i in extra:
		farm.append(["house", "house2", "garden", "orchard", "ruin"][i % 5])
	match biome:
		"town":
			farm = ["chapel", "fuel", "shop", "pub", "park", "parking", "house2", "house2", "house", "house", "house2", "house", "garden", "ruin", "house2"]     # (2026-11-30, Ari: a barn makes no sense in a town)
			for i in maxi(0, (N * N - 49) / 5):      # bigger towns: more houses
				farm.append(["house", "house2", "garden", "shop", "ruin", "parking", "pub", "park"][i % 8])
		"polar":
			farm = ["icelake", "icelake", "icespires", "icespires", "polarhut", "rocks"]
			for i in extra:
				farm.append(["icelake", "icespires", "rocks"][i % 3])
		"forest":
			farm = ["rocks", "cabin" if rng.randf() < 0.7 else "ruin"]     # (2026-12-09: the creek is a line, _lay_stream)
			if rng.randf() < 0.5:
				farm.append("house")
			for i in extra:
				farm.append(["rocks", "rocks", "ruin"][i % 3])
		"mountain":
			farm = ["cabin", "rocks", "rocks", "cabin" if rng.randf() < 0.5 else "ruin"]
			for i in extra:
				farm.append(["rocks", "cabin", "rocks"][i % 3])
		"base":
			farm = ["hangar", "hangar", "barracks", "barracks", "radar", "house2", "sandbags", "sandbags", "containers", "tanks", "yard"]
			for i in extra:
				farm.append(["sandbags", "barracks", "yard"][i % 3])
		"desert":
			farm = ["ruin", "rocks", "rocks", "cabin" if rng.randf() < 0.6 else "ruin"]
			if rng.randf() < 0.5:
				farm.append("fuel")
			for i in extra:
				farm.append(["rocks", "ruin", "dunes"][i % 3])
		"industrial":
			farm = ["warehouse", "warehouse", "containers", "containers", "tanks", "yard", "yard", "fuel"]
			for i in maxi(0, (N * N - 49) / 6):
				farm.append(["warehouse", "containers", "yard", "tanks", "ruin"][i % 5])
	var town := biome == "town" and Game.cmd_arg("oldtown", "") == ""
	var rural_fuel := not town and biome in ["farm", "desert"] and Game.cmd_arg("oldfuel", "") == ""
	for f in farm:
		var need := _needs_street(f) if town else (3 if rural_fuel and f == "fuel" else 0)
		var pre := "road" if need == 3 else "street"
		var done := false
		for tries in 50:
			var x := rng.randi_range(0, N - 1)
			var z := rng.randi_range(1, N - 1)
			if grid[x][z] == "" and (need == 0 or _street_side(grid, x, z, need == 2, pre) != ""):
				grid[x][z] = f
				done = true
				break
		if not done and need > 0:
			# (a town: by a street or not at all - look through every free plot by a street)
			var spots := []
			for x in N:
				for z in range(1, N):
					if grid[x][z] == "" and _street_side(grid, x, z, need == 2, pre) != "":
						spots.append(Vector2i(x, z))
			if not spots.is_empty():
				var sp: Vector2i = spots[rng.randi() % spots.size()]
				grid[sp.x][sp.y] = f
	# the fill: only what belongs to this kind of place (no single road pieces - roads are lines)
	var fill := ["field", "field", "pasture", "pasture", "forest", "forest", "orchard", "garden", "meadow", "meadow", "meadow"]
	match biome:
		"forest": fill = ["forest", "forest", "forest", "forest", "forest", "rocks", "pasture", "meadow", "meadow"]
		"town": fill = ["garden", "house", "house2", "parking", "garden", "meadow", "house2"]
		"mountain": fill = ["forest", "forest", "rocks", "rocks", "pasture", "meadow", "meadow"]
		"industrial": fill = ["yard", "yard", "containers", "parking", "yard"]
		"base": fill = ["yard", "sandbags", "pasture", "rocks", "forest"]
		"polar": fill = ["pasture", "pasture", "icespires", "rocks", "icelake"]
		"desert": fill = ["dunes", "dunes", "dunes", "rocks"]
	if terrain == "desert":
		# sand: no fields, meadows, gardens or woods
		for i in fill.size():
			if fill[i] in ["field", "pasture", "forest", "orchard", "garden"]:
				fill[i] = "dunes"
	for x in N:
		for z in N:
			if grid[x][z] == "":
				var f: String = fill[rng.randi() % fill.size()]
				if town and _needs_street(f) > 0 and _street_side(grid, x, z, _needs_street(f) == 2) == "":
					f = "garden" if rng.randf() < 0.6 else "meadow"      # (back plots: gardens)
				grid[x][z] = f
	if town:
		_plan_fronts(grid)
	elif rural_fuel:
		_plan_fronts(grid, "road")

	for x in N:
		for z in N:
			Game.load_step(Game.BUILD_MAP_FROM + (Game.BUILD_TILES_TO - Game.BUILD_MAP_FROM) * float(x * N + z) / float(N * N))     # 0.72: the loading bar moves
			var o := Vector3(x * BLOCK, 0, z * BLOCK)
			_cell = Vector2i(x, z)
			var dsg: Dictionary = {} if grid[x][z] in ["sky", "ufo", "convoy", "jet"] or (grid[x][z] == "pasture" and biome == "polar") else MapPieces.pick(self, grid[x][z])      # (2026-11-30: the saved pasture is green grass and a hay trough - in the snow the generator's open snow field)
			if not dsg.is_empty():
				if grid[x][z] in ["house2", "ruin", "garden", "orchard", "stream", "rocks", "cabin", "warehouse", "containers", "tanks", "yard", "fuel", "hangar", "barracks", "radar", "sandbags", "shop", "pub", "park", "parking", "icelake", "icespires", "polarhut"]:
					info["landmarks"].append([grid[x][z], o])
				MapPieces.build(self, dsg, o)
				continue
			if grid[x][z] in ["house2", "ruin", "garden", "orchard", "stream", "rocks", "cabin", "warehouse", "containers", "tanks", "yard", "fuel", "hangar", "barracks", "radar", "sandbags", "shop", "pub", "park", "parking", "icelake", "icespires", "polarhut"]:
				info["landmarks"].append([grid[x][z], o])
			match grid[x][z]:
				"field": _field(o)
				"dunes": _dunes(o)
				"meadow": _meadow(o)
				"road_ns": _road(o, false)
				"road_ew": _road(o, true)
				"road_x": _road(o, false, true)
				"street_ns": _street(o, false)
				"street_ew": _street(o, true)
				"street_x": _street(o, false, true)
				"pasture": _pasture(o)
				"forest": _forest(o)
				"road": _road(o, false)
				"street": _street(o, false)
				"house": _house(o)
				"barn": _barn(o)
				"chapel": _chapel(o)
				"house2": _house2(o)
				"ruin": _ruin(o)
				"garden": _garden(o)
				"orchard": _orchard(o)
				"stream": _stream(o)
				"stream_ns": _creek_cell(o, false)
				"stream_ew": _creek_cell(o, true)
				"bridge_ns": _bridge(o, false)
				"bridge_ew": _bridge(o, true)
				"rocks": _rocks(o)
				"cabin": _cabin(o)
				"warehouse": _warehouse(o)
				"containers": _containers(o)
				"tanks": _tanks(o)
				"yard": _yard(o)
				"fuel": _fuel(o)
				"hangar": _hangar(o)
				"barracks": _barracks(o)
				"radar": _radar_tower(o)
				"sandbags": _sandbags(o)
				"shop": _shop(o)
				"pub": _pub(o)
				"park": _park(o)
				"parking": _parking(o)
				"icelake": _icelake(o)
				"icespires": _icespires(o)
				"polarhut": _polar_hut(o)
				"sky": _skyranger(o)
				"convoy": _road(o, false)
				"jet":
					_ground(o, "grass")
				"open": _open(o)
				"ufo":
					_ground(o, "concrete" if biome == "industrial" else "grass")
					if biome != "industrial" and biome != "base":
						_grass(o, 700, "dry", 0.5, 1.1)
	if Game.autotest() != "": print("[MAP] tiles done %d ms" % (Time.get_ticks_msec() - _t0))
	Game.load_step(Game.BUILD_TILES_TO)
	if site == "convoy":
		_convoy(info["convoy_at"])
	elif site == "jet":
		_jet_wreck(info["jet"])
	elif site == "none":
		pass
	elif us > 2:
		_big_ufo(Vector3((ux + us / 2.0) * BLOCK, 0, (uz + us / 2.0) * BLOCK))
	else:
		_ufo(Vector3((ux + 1) * BLOCK, 0, (uz + 1) * BLOCK))
	if site != "":
		_site_spawns()
	else:
		_lawn_off()
	if site == "" and info["ufo"] != Vector3.ZERO:
		_ufo_glow(info["ufo"], float(info.get("ufo_r", 24.0)))
	if Game.autotest() != "": print("[MAP] ufo done")
	Game.load_step(Game.BUILD_TILES_TO + 0.03)
	_war_scars(grid, params)
	_blood_trail()
	if Game.autotest() != "": print("[MAP] trail done")
	_borders()
	_clear_doors()
	_untangle()
	_civ_traces()
	_lit_windows()
	_wrecks()
	_shootable_lamps()
	Game.load_step(Game.BUILD_TILES_TO + 0.05)
	_civ_glow()
	_zfix()
	Game.load_step(Game.BUILD_TILES_TO + 0.10)
	if Game.autotest() != "zfight" and Game.cmd_arg("nomerge", "") != "all":
		_merge_static()
	_stone_obstacles()
	Game.load_step(Game.BUILD_TILES_TO + 0.12)
	nav.bake_navigation_mesh(false)
	_prune_paths()
	Game.load_step(Game.BUILD_MAP_TO)
	if Game.autotest() != "": print("[MAP] nav done %d ms" % (Time.get_ticks_msec() - _t0))
	info["cells"] = grid.duplicate(true)      # (2026-12-09) co stojí ve kterém bloku 12 m – bučení jen mimo zástavbu
	return info

# ---- 2026-12-09 (Ari: „soumrak a noc“) ------------------------------------------------------------------
## Lit windows at night: in some houses the people left the lights on - a warm curtain glows behind the
## glass and a little light falls out onto the wall and the ground. One light (no shadow) per house,
## the curtains of that house are its "lens": Mission._electric switches them off by day, in a black-out
## and lets them flicker when the aliens come near, like the street lamps. Own rng (the map stays the same).
## `--oldnight=1` = as before.
const LIT_HOUSES := 8
static var _curtain_mats: Array = []
func _lit_windows() -> void:
	info["lit_windows"] = 0
	if capturing or Game.cmd_arg("oldnight", "") == "1" or mtype == "base" or mtype == "mars":
		return
	if not biome in ["town", "farm", "industrial", "forest", "mountain", "desert"] or terrain == "mars":
		return
	var tr := RandomNumberGenerator.new()
	tr.seed = hash([_seed, "lit_windows"])
	var houses := {}       # cell (6 m) of a house -> its windows (with the inside side)
	for w in info["windows"]:
		var c: Vector3 = w["c"]
		var n: Vector3 = w["n"]
		if float(w["w"]) < 0.6:
			continue
		var in_a := _indoors([Rect2(c.x + n.x * 1.0, c.z + n.z * 1.0, 0, 0)], _ut_roofs)
		var in_b := _indoors([Rect2(c.x - n.x * 1.0, c.z - n.z * 1.0, 0, 0)], _ut_roofs)
		if in_a == in_b:
			continue        # both sides inside (an inner window) or no roof at all (a ruin, a fence)
		var inward := n if in_a else -n
		var k := Vector2i(int(floor(c.x / 9.0)), int(floor(c.z / 9.0)))
		if not houses.has(k): houses[k] = []
		houses[k].append([w, inward])
	var keys := houses.keys()
	keys.sort()
	_shuffle(keys, tr)
	var lit := 0
	var on := 0
	for k in keys:
		if lit >= LIT_HOUSES:
			break
		if tr.randf() > 0.55:
			continue
		var holder := Node3D.new()
		holder.name = "LitWindows"
		root.add_child(holder)
		var best: Array = []
		for e in houses[k]:
			if tr.randf() > 0.75:
				continue
			var w: Dictionary = e[0]
			var inward: Vector3 = e[1]
			var sill := float(w["sill"])
			var top := 2.0
			var c: Vector3 = w["c"]
			var q := MeshInstance3D.new()
			var qm := QuadMesh.new()
			qm.size = Vector2(float(w["w"]) + 0.14, top - sill + 0.14)
			q.mesh = qm
			q.material_override = _curtain_mat(tr.randi() % 4)
			q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			holder.add_child(q)
			q.position = c + Vector3(0, (sill + top) / 2.0, 0) + inward * 0.2
			q.rotation.y = atan2(-inward.x, -inward.z)        # its face (+z) looks out of the house
			on += 1
			if best.is_empty():
				best = [c + Vector3(0, sill + 0.7, 0) - inward * 0.7]
		if best.is_empty():
			holder.free()
			continue
		var l := OmniLight3D.new()
		l.name = "WindowLight"
		l.light_color = Color(1.0, 0.78, 0.5)
		l.light_energy = 0.7
		l.omni_range = 4.5
		l.omni_attenuation = 1.6
		l.shadow_enabled = false
		l.distance_fade_enabled = true
		l.distance_fade_begin = 45.0
		l.distance_fade_length = 12.0
		root.add_child(l)
		l.position = best[0]
		l.set_meta("base", 0.7)
		l.set_meta("lens", holder)
		l.set_meta("lit_window", true)
		info["elec_lights"].append(l)
		lit += 1
	info["lit_windows"] = on
	if Game.autotest() != "": print("[MAP] lit windows %d in %d houses" % [on, lit])

## A warm curtain lit from behind (4 kinds: yellow bulb, orange lamp, a TV's blue flicker, a dim room).
func _curtain_mat(i: int) -> Material:
	if _curtain_mats.is_empty():
		var sh := Shader.new()
		sh.code = """shader_type spatial;
render_mode unshaded, cull_back;
uniform vec3 warm = vec3(1.0, 0.75, 0.4);
uniform float power = 1.0;
uniform float tv = 0.0;
uniform float seed = 0.0;
void fragment() {
	vec2 u = UV;
	float folds = 0.8 + 0.2 * sin(u.x * 70.0 + seed) * sin(u.x * 23.0 + seed * 2.0);
	float drape = smoothstep(0.0, 0.26, u.x) * smoothstep(1.0, 0.74, u.x);      // the curtains drawn to the sides
	float gap = mix(0.45 * folds, 1.0, drape);
	float lamp = 1.0 - 0.45 * length((u - vec2(0.5, 0.35)) * vec2(1.2, 1.6));   // brighter where the lamp is
	float frame = step(0.04, u.x) * step(u.x, 0.96) * step(0.03, u.y) * step(u.y, 0.97);
	float cross = 1.0 - 0.75 * (1.0 - step(0.012, abs(u.x - 0.5))) * step(0.5, u.y);  // a mullion in the upper half
	vec3 col = warm * gap * clamp(lamp, 0.35, 1.0) * frame * cross;
	if (tv > 0.0) {
		float f = 0.75 + 0.25 * sin(TIME * 9.0 + seed) * sin(TIME * 3.7);
		col = mix(col, vec3(0.45, 0.6, 1.0) * gap * f, tv);
	}
	ALBEDO = col * power;
}
"""
		for spec in [[Color(1.0, 0.74, 0.38), 1.1, 0.0], [Color(1.0, 0.55, 0.25), 0.9, 0.0], [Color(1.0, 0.72, 0.42), 0.9, 0.55], [Color(0.95, 0.7, 0.45), 0.55, 0.0]]:
			var m := ShaderMaterial.new()
			m.shader = sh
			var cc: Color = spec[0]
			m.set_shader_parameter("warm", Vector3(cc.r, cc.g, cc.b))
			m.set_shader_parameter("power", spec[1])
			m.set_shader_parameter("tv", spec[2])
			m.set_shader_parameter("seed", float(_curtain_mats.size()) * 1.7)
			_curtain_mats.append(m)
	return _curtain_mats[i % _curtain_mats.size()]

## (2026-12-10) The open car's door is a thin skin: one-sided shadows on it were jagged up close by day.
func _shadow_both(n: Node) -> void:
	if n is GeometryInstance3D and (n as GeometryInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
		(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
	for c in n.get_children():
		_shadow_both(c)

## The ship's own glow at night: a broad violet light round the hull (no shadow), Mission pulses it
## slowly and hides it by day.
func _ufo_glow(center: Vector3, r: float) -> void:
	if capturing or Game.cmd_arg("oldnight", "") == "1":
		return
	var g := OmniLight3D.new()
	g.name = "UfoGlow"
	g.light_color = Color(0.62, 0.42, 1.0)
	g.light_energy = 3.0
	g.omni_range = r + 22.0
	g.omni_attenuation = 0.75
	g.shadow_enabled = false
	g.light_specular = 0.2
	root.add_child(g)
	g.position = center + Vector3(0, 2.2, 0)
	info["ufo_glow"] = g

# ---- 2026-12-09 (Ari: „stopy po civilistech… ať jsou ty modely pěkné“) ---------------------------------
## Traces of the people who ran: shopping spilt on the pavement, a bike thrown down, a car left with
## the door open and the lights on, a shop window smashed (the glass lies outside). Only the look:
## no collision on the small things, the broken pane lets bullets and eyes through like an empty
## window. Own rng from the map seed, so the rest of the map and every co-op machine stay the same.
## `--oldtraces=1` = as before.
var _ut_grid := {}
var _ut_roofs := {}
var _slabs := {}
const TRACE_SETS := {      # mission type: [chance, cars, bags, bikes, panes] (pairs = from, to)
	"terror": [1.0, [1, 2], [2, 4], [1, 2], [2, 4]],
	"quarantine": [1.0, [1, 2], [2, 3], [1, 2], [1, 3]],
	"abduction": [0.85, [0, 1], [1, 2], [0, 1], [0, 2]],
	"rescue": [0.6, [0, 1], [1, 2], [0, 1], [0, 1]],
}
const TRACE_LIGHTS := 2       # cars with real headlights (a spot without shadow each)
func _civ_traces() -> void:
	info["traces"] = {"cars": [], "bags": [], "bikes": [], "panes": []}
	info["headlights"] = []
	info["car_lamps"] = []
	if capturing or Game.cmd_arg("oldtraces", "") == "1" or mtype == "base" or mtype == "mars":
		return
	if not biome in ["town", "farm", "industrial"] or terrain == "mars":
		return
	var tr := RandomNumberGenerator.new()
	tr.seed = hash([_seed, "civ_traces"])
	var set: Array = TRACE_SETS.get(mtype, [0.35, [0, 0], [0, 1], [0, 1], [0, 0]])
	if tr.randf() >= float(set[0]):
		return
	var t0 := Time.get_ticks_msec()
	_slab_scan()
	var n_cars := tr.randi_range(set[1][0], set[1][1])
	var n_bags := tr.randi_range(set[2][0], set[2][1])
	var n_bikes := tr.randi_range(set[3][0], set[3][1])
	var n_panes := tr.randi_range(set[4][0], set[4][1])
	# 1. a parked car left open (the driver ran): the closed model swapped for the open one in place
	var cars := []
	for n in root.get_children():
		if n is Node3D and not (n as Node).is_queued_for_deletion():
			var m := String(n.get_meta("model", ""))
			if m in ["v_car_red", "v_car_blue", "v_car_beige"]:
				cars.append(n)
	_shuffle(cars, tr)
	var lit := 0
	for c in cars:
		if info["traces"]["cars"].size() >= n_cars:
			break
		var car: Node3D = c
		# the open door is on the car's left (-x): it needs a metre of room there
		var side := car.global_transform.basis.x.normalized() * -1.0
		var door_at := car.global_position + side * 1.5
		if _ut_hit(Rect2(door_at.x - 0.5, door_at.z - 0.5, 1.0, 1.0)):
			continue
		var om := Game.model(String(car.get_meta("model")) + "_open")
		root.add_child(om)
		om.transform = car.transform
		om.set_meta("prop", String(car.get_meta("prop", "car")) + "_open")
		FitCollision.fit(om)
		_shadow_both(om)
		for mi in om.find_children("*", "MeshInstance3D", true, false):
			for si in ((mi as MeshInstance3D).mesh.get_surface_count() if (mi as MeshInstance3D).mesh != null else 0):
				var lm = (mi as MeshInstance3D).get_surface_override_material(si)
				if lm is ShaderMaterial and float((lm as ShaderMaterial).get_shader_parameter("emission_energy") if (lm as ShaderMaterial).get_shader_parameter("emission_energy") != null else 0.0) > 0.0 \
						and not lm in info["car_lamps"]:
					info["car_lamps"].append(lm)
		var idx := _loose.find(car)
		if idx >= 0: _loose[idx] = om
		_cars.erase(car)
		_cars.append(om)
		car.free()
		if lit < TRACE_LIGHTS:
			lit += 1
			var sp := SpotLight3D.new()
			sp.name = "Headlights"
			sp.light_color = Color(1.0, 0.9, 0.7)
			sp.light_energy = 3.0
			sp.spot_range = 17.0
			sp.spot_angle = 30.0
			sp.spot_attenuation = 1.4
			sp.shadow_enabled = false
			sp.distance_fade_enabled = true
			sp.distance_fade_begin = 50.0
			sp.distance_fade_length = 15.0
			om.add_child(sp)
			sp.position = Vector3(0, 0.62, -2.05)
			sp.rotation.x = -0.09
			# (2026-12-10) by day the lights are not seen: Mission hides them with the street lamps
			info["headlights"].append(sp)
		info["traces"]["cars"].append(om)
		# the shopping fell out by the open door
		if info["traces"]["bags"].size() < n_bags and tr.randf() < 0.7:
			var bp := om.global_position + side * 1.9 + om.global_transform.basis.z * tr.randf_range(-0.4, 0.6)
			_trace_put("bag", bp, tr.randf() * TAU, Vector2(1.6, 1.0))
	# 2. shopping and bikes: on the way from the doors, on the pavements, on the road
	var spots := []
	for d in info["doors"]:
		spots.append(d["c"])
	for kc in _keep_clear:
		var r: Rect2 = kc
		spots.append(Vector3(r.get_center().x, 0, r.get_center().y))
	for w in info.get("town_plots", []):
		if w is Vector3: spots.append(w)
	if spots.is_empty():
		spots.append(Vector3(info["size"] / 2.0, 0, info["size"] / 2.0))
	var tries := 0
	while info["traces"]["bags"].size() < n_bags and tries < 40:
		tries += 1
		var c0: Vector3 = spots[tr.randi() % spots.size()]
		var p := _trace_near(c0, 1.8, 6.0, Vector2(1.6, 1.0), tr)
		if p.x > -900.0:
			_trace_put("bag", p, tr.randf() * TAU, Vector2(1.6, 1.0))
	tries = 0
	while info["traces"]["bikes"].size() < n_bikes and tries < 40:
		tries += 1
		var c1: Vector3 = spots[tr.randi() % spots.size()]
		var p2 := _trace_near(c1, 2.0, 8.0, Vector2(2.0, 1.2), tr)
		if p2.x > -900.0:
			_trace_put("bike", p2, tr.randf() * TAU, Vector2(2.0, 1.2))
	# 3. windows smashed: shop windows first (wide), then house windows; glass lies outside
	var panes := []
	for b in info["breakables"]:
		if not is_instance_valid(b) or String(b.get_meta("break_kind", "")) != "glass" or b.has_meta("lamp"):
			continue
		var bs := _pane_size(b)
		if bs == Vector3.ZERO or bs.y < 0.6 or maxf(bs.x, bs.z) < 0.7:
			continue
		panes.append([maxf(bs.x, bs.z) + tr.randf() * 1.5, b])
	panes.sort_custom(func(a, b): return a[0] > b[0])
	for e in panes:
		if info["traces"]["panes"].size() >= n_panes:
			break
		_smash_pane(e[1], tr)
	if Game.autotest() != "":
		print("[MAP] traces cars %d bags %d bikes %d panes %d (%d ms)" % [info["traces"]["cars"].size(),
			info["traces"]["bags"].size(), info["traces"]["bikes"].size(), info["traces"]["panes"].size(), Time.get_ticks_msec() - t0])

func _shuffle(a: Array, tr: RandomNumberGenerator) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := tr.randi_range(0, i)
		var t = a[i]
		a[i] = a[j]
		a[j] = t

func _ut_hit(r: Rect2) -> bool:
	return _hits([r], _ut_grid, 0.0)

## A free outdoor spot @a rmin..@a rmax from @a c (not in a wall, a car, a doorway, a house; not at
## the Kondor), or x = -999.
func _trace_near(c: Vector3, rmin: float, rmax: float, sz: Vector2, tr: RandomNumberGenerator) -> Vector3:
	var size: float = info["size"]
	var evac: Vector3 = info["evac"]
	for t in 10:
		var a := tr.randf() * TAU
		var d := tr.randf_range(rmin, rmax)
		var p := c + Vector3(cos(a) * d, 0, sin(a) * d)
		if p.x < 2.5 or p.z < 2.5 or p.x > size - 2.5 or p.z > size - 2.5:
			continue
		if Vector2(p.x - evac.x, p.z - evac.z).length() < 9.0:
			continue
		var r := Rect2(p.x - sz.x / 2.0, p.z - sz.x / 2.0, sz.x, sz.x)      # (any turn of it)
		if _ut_hit(r) or _indoors([r], _ut_roofs):
			continue
		var clash := false
		for k in ["bags", "bikes"]:
			for o in info["traces"][k]:
				if is_instance_valid(o) and Vector2((o as Node3D).position.x - p.x, (o as Node3D).position.z - p.z).length() < 2.2:
					clash = true
		if clash:
			continue
		return p
	return Vector3(-999, 0, -999)

func _trace_put(kind: String, p: Vector3, yaw: float, sz: Vector2) -> void:
	var n := Game.model("v_trace_" + kind)
	root.add_child(n)
	n.position = Vector3(p.x, _slab_top(p), p.z)
	n.rotation.y = yaw
	n.set_meta("trace", kind)
	info["traces"][kind + "s"].append(n)
	_bucket_add(_ut_grid, Rect2(p.x - sz.x / 2.0, p.z - sz.x / 2.0, sz.x, sz.x))

## Low walkable slabs (pavements, steps, floors 5-45 cm): a thing on the pavement lies on top of it.
func _slab_scan() -> void:
	_slabs = {}
	for sb in root.find_children("*", "StaticBody3D", true, false):
		for cs in (sb as Node).find_children("*", "CollisionShape3D", true, false):
			var c := cs as CollisionShape3D
			if c.shape == null or c.disabled or not c.shape is BoxShape3D:
				continue
			var a: AABB = c.global_transform * AABB(-(c.shape as BoxShape3D).size / 2.0, (c.shape as BoxShape3D).size)
			if a.position.y > 0.08 or a.end.y < 0.04 or a.end.y > 0.46:
				continue
			var r := Rect2(a.position.x, a.position.z, a.size.x, a.size.z)
			for gx in range(int(floor(r.position.x / _CELL)), int(floor(r.end.x / _CELL)) + 1):
				for gz in range(int(floor(r.position.y / _CELL)), int(floor(r.end.y / _CELL)) + 1):
					var k := Vector2i(gx, gz)
					if not _slabs.has(k): _slabs[k] = []
					_slabs[k].append([r, a.end.y])
func _slab_top(p: Vector3) -> float:
	var top := 0.0
	for e in _slabs.get(Vector2i(int(floor(p.x / _CELL)), int(floor(p.z / _CELL))), []):
		if (e[0] as Rect2).grow(-0.05).has_point(Vector2(p.x, p.z)):
			top = maxf(top, float(e[1]))
	return top

## The size of a window pane (its box), world-axis aligned.
func _pane_size(b: Node) -> Vector3:
	for c in b.get_children():
		if c is MeshInstance3D and (c as MeshInstance3D).mesh is BoxMesh:
			return ((c as MeshInstance3D).mesh as BoxMesh).size
	return Vector3.ZERO

## Broken glass must read as glass that is broken: the jagged pane a little milkier than a whole one,
## the cracks white, the shards on the ground glinting (the game's clear glass would hide all of it).
static var _bg_mats := {}
func _trace_glass(n: Node) -> void:
	if _bg_mats.is_empty():
		var pane := StandardMaterial3D.new()
		pane.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		pane.albedo_color = Color(0.74, 0.84, 0.9, 0.34)
		pane.roughness = 0.04
		pane.metallic_specular = 1.0
		pane.cull_mode = BaseMaterial3D.CULL_DISABLED
		var crack := StandardMaterial3D.new()
		crack.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		crack.albedo_color = Color(0.92, 0.96, 1.0, 0.8)
		crack.roughness = 0.2
		crack.cull_mode = BaseMaterial3D.CULL_DISABLED
		var bits := StandardMaterial3D.new()
		bits.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bits.albedo_color = Color(0.8, 0.9, 0.96, 0.72)
		bits.roughness = 0.02
		bits.metallic = 0.35
		bits.metallic_specular = 1.0
		bits.cull_mode = BaseMaterial3D.CULL_DISABLED
		_bg_mats = {"pane": pane, "crack": crack, "bits": bits}
	var shards := n.has_meta("trace")
	for mi0 in [n] + n.find_children("*", "MeshInstance3D", true, false):
		if not mi0 is MeshInstance3D:
			continue
		var mi := mi0 as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i)
			var nm := src.resource_name if src else ""
			mi.set_surface_override_material(i, _bg_mats["bits"] if shards else (_bg_mats["crack"] if "Crack" in nm else _bg_mats["pane"]))

## A pane already broken when the team lands: jagged teeth in the frame, shards on the ground
## outside. The body stays in the list of breakables (the index is the same on every machine) but
## it is "broken": shots and eyes go through, nothing more breaks.
func _smash_pane(b: Node3D, tr: RandomNumberGenerator) -> void:
	var sz := _pane_size(b)
	var along_x := sz.x >= sz.z
	var w := maxf(sz.x, sz.z)
	var nrm := Vector3(0, 0, 1) if along_x else Vector3(1, 0, 0)
	var at := b.global_position
	var base := Vector3(at.x, 0, at.z)
	var out := nrm
	var in_a := _indoors([Rect2(base.x + nrm.x * 1.2, base.z + nrm.z * 1.2, 0, 0)], _ut_roofs)
	var in_b := _indoors([Rect2(base.x - nrm.x * 1.2, base.z - nrm.z * 1.2, 0, 0)], _ut_roofs)
	if in_a and in_b:
		return        # an inside window: nobody smashed it from the street
	if in_a:
		out = -nrm
	elif not in_b:
		out = nrm if tr.randf() < 0.5 else -nrm
	for c in b.get_children():
		if c is MeshInstance3D:
			(c as MeshInstance3D).visible = false
	b.set_meta("broken", true)
	(b as CollisionObject3D).collision_layer = 0
	var jag := Game.model("v_trace_pane")
	b.add_child(jag)
	jag.rotation.y = 0.0 if along_x else PI / 2.0
	jag.scale = Vector3(w, sz.y, 1.0)
	_trace_glass(jag)
	if tr.randf() < 0.5:
		jag.scale.x = -w          # (not every window broke the same way)
	var sh := Game.model("v_trace_shards")
	root.add_child(sh)
	var gp := base + out * 0.06
	sh.position = Vector3(gp.x, _slab_top(gp + out * 0.6), gp.z)
	sh.rotation.y = atan2(-out.x, -out.z)
	sh.scale = Vector3(clampf(w / 1.6, 0.6, 2.2), 1.0, clampf(0.7 + w * 0.15, 0.8, 1.3))
	sh.set_meta("trace", "shards")
	_trace_glass(sh)
	info["traces"]["panes"].append(b)

## (Ari 27. 11.) Stromy a auta, které jde zapálit, pokácet a vyhodit do vzduchu (Wreck v misi);
## (6. 12.) i balíky sena (hoří) a živé krávy (jde je zastřelit):
## seznam v pořadí potomků mapy (na všech počítačích stejný), každé tělo kolize dostane index.
func _wrecks() -> void:
	info["wrecks"] = []
	if capturing or Game.cmd_arg("nowreck", "") == "1":
		return
	for n in root.get_children():
		if not n is Node3D or (n as Node).is_queued_for_deletion():
			continue
		if WreckScript.kind_node(n) == "":
			continue
		WreckScript.tag(n, info["wrecks"].size())
		info["wrecks"].append(n)

## (Ari 17. 11.) Street lamps and bulbs can be shot out: a small glass body round each lens
## (Mission._break turns the light off for good - on every machine, the break is an rpc).
## No mesh of its own (the lens stays what it was), so the merging leaves it alone.
func _shootable_lamps() -> void:
	if capturing or Game.cmd_arg("oldlamps", "") == "1":
		return
	for l in info["elec_lights"]:
		if not is_instance_valid(l) or not (l as Node).has_meta("lens"):
			continue
		var lens = l.get_meta("lens")
		if not is_instance_valid(lens) or not lens is MeshInstance3D or (lens as MeshInstance3D).mesh == null:
			continue
		var mi: MeshInstance3D = lens
		var ab := mi.mesh.get_aabb()
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = (ab.size + Vector3(0.06, 0.06, 0.06)).clamp(Vector3(0.12, 0.08, 0.12), Vector3(2.2, 0.4, 2.2))
		cs.shape = sh
		sb.add_child(cs)
		root.add_child(sb)
		sb.global_transform = mi.global_transform * Transform3D(Basis(), ab.get_center())
		sb.collision_layer = Game.GLASS      # bullets stop on it, the paths and the walkers do not see it
		sb.collision_mask = 0
		sb.set_meta("lamp", l)
		_breakable(sb, "glass")
		l.set_meta("lamp_body", sb)

## 0.61: faces of two blocks lying in one plane flicker - the smaller block steps out of it (scripts/zfix.gd).
## `--nozfix=1` leaves them as they were (for comparing with `--autotest=zfight`).
func _zfix() -> void:
	if Game.cmd_arg("nozfix", "0") == "1":
		return
	var t0 := Time.get_ticks_msec()
	var n := ZFix.fix(root)
	if Game.autotest() != "": print("[MAP] zfix moved %d faces (%d ms)" % [n, Time.get_ticks_msec() - t0])
	if Game.autotest() != "": print("[MAP] solid roofs %d" % solid_roofs)

## 0.55: the blocks that only decorate (frames, plinths, boards, the small parts of furniture: they
## stop nothing and never change) are joined into one mesh per material and per 24 m square - far
## fewer things for the graphics card to draw. Anything the game still looks for stays as it is.
func _merge_static() -> void:
	var t0 := Time.get_ticks_msec()
	var keep := {}
	for l in info["elec_lights"] + info["lights"]:
		if is_instance_valid(l) and (l as Node).has_meta("lens"):
			keep[l.get_meta("lens")] = true
	for r in info.get("wood_roofs", []):
		keep[r["node"]] = true
	var groups := {}
	var before := 0
	# 0.62 výkon: i pevné kusy (zdi domů, plot, schody, nábytek): tělo s kolizí zůstává, jen jeho
	# viditelná krabice jde do společné sítě. Co se dá rozbít, na co hra odkazuje (info) nebo co
	# má značku, zůstává samostatné.
	var refs := {}
	_collect_refs(info, refs)
	var cand := []
	for n in root.get_children():
		if n is MeshInstance3D:
			cand.append([n, (n as MeshInstance3D).transform])
		elif n is StaticBody3D and Game.cmd_arg("nomerge", "") != "1" and not refs.has(n) and n.get_meta_list().is_empty() and n.get_child_count() == 2:
			var sm: MeshInstance3D = null
			var ok := true
			for c in n.get_children():
				if c is MeshInstance3D and sm == null: sm = c
				elif not c is CollisionShape3D: ok = false
			if ok and sm and not refs.has(sm) and sm.get_child_count() == 0:
				cand.append([sm, (n as Node3D).transform * sm.transform])
	for cd in cand:
		var mi := cd[0] as MeshInstance3D
		if not (mi.mesh is BoxMesh or mi.mesh is SphereMesh or mi.mesh is CylinderMesh) or not mi.visible or keep.has(mi) or not mi.get_meta_list().is_empty() or mi.material_override == null:
			continue
		if mi.material_override is BaseMaterial3D and (mi.material_override as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			continue
		var xf: Transform3D = cd[1]
		var key := "%d|%d|%d" % [int(floor(xf.origin.x / 24.0)), int(floor(xf.origin.z / 24.0)), mi.material_override.get_instance_id()]
		if not groups.has(key):
			groups[key] = []
		groups[key].append(cd)
		before += 1
	var after := 0
	for key in groups:
		var lst: Array = groups[key]
		if lst.size() < 2:
			after += 1
			continue
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for cd in lst:
			st.append_from((cd[0] as MeshInstance3D).mesh, 0, cd[1])
		var out := MeshInstance3D.new()
		out.mesh = st.commit()
		out.material_override = (lst[0][0] as MeshInstance3D).material_override
		out.name = "Merged"
		root.add_child(out)
		for cd in lst:
			# 0.62: the body that stays keeps what it sounds like underfoot (its mesh is gone,
			# Game.surface_at would not find the material any more - the steps rang like metal)
			var par: Node = (cd[0] as Node).get_parent()
			if par is StaticBody3D and not par.has_meta("surf"):
				var sf: String = Game.TEX_SURFACE.get(String((cd[0] as MeshInstance3D).material_override.get_meta("tex", "")), "")
				if sf != "":
					par.set_meta("surf", sf)
			(cd[0] as Node).free()
		after += 1
	if Game.autotest() != "": print("[MAP] merged %d decorations into %d meshes (%d ms)" % [before, after, Time.get_ticks_msec() - t0])
	Game.load_step(-1.0)
	if Game.cmd_arg("nomerge", "") != "1":
		_merge_breakable()

## 0.62 výkon: zdi, které jdou rozbít, a rámy oken na nich jsou ve městě většina všech kousků
## (přes 1 000 samostatných kreslení). Jejich krabice se kreslí sloučené po čtvercích 24 m a
## materiálech; samy zůstávají (kolize, rozbití, úlomky) jen neviditelné. Když se kus rozbije,
## Mission._break přestaví jen jeho sloučenou síť (Mission.merge_dirty) - bez kusu, který zmizel.
func _merge_breakable() -> void:
	var t0 := Time.get_ticks_msec()
	var refs := {}
	for k in info:
		if k != "breakables":
			_collect_refs(info[k], refs)
	var groups := {}
	var add := func(mi: MeshInstance3D, xf: Transform3D) -> void:
		if not (mi.mesh is BoxMesh or mi.mesh is SphereMesh or mi.mesh is CylinderMesh) or not mi.visible or mi.material_override == null or refs.has(mi):
			return
		if mi.material_override is BaseMaterial3D and (mi.material_override as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			return
		var key := "%d|%d|%d" % [int(floor(xf.origin.x / 24.0)), int(floor(xf.origin.z / 24.0)), mi.material_override.get_instance_id()]
		if not groups.has(key):
			groups[key] = []
		groups[key].append([mi, xf])
	for b in info["breakables"]:
		if not is_instance_valid(b) or not b is StaticBody3D or (b as Node).get_parent() != root or refs.has(b):
			continue
		var extra := false
		for m in (b as Node).get_meta_list():
			if not m in [&"break", &"break_kind", &"hp", &"deco"]: extra = true
		if extra:
			continue
		var sm: MeshInstance3D = null
		var ok := true
		for c in (b as Node).get_children():
			if c is MeshInstance3D and sm == null: sm = c
			elif not c is CollisionShape3D: ok = false
		if ok and sm and sm.get_child_count() == 0 and sm.get_meta_list().is_empty():
			add.call(sm, (b as Node3D).transform * sm.transform)
	for n in root.get_children():
		if n is MeshInstance3D and n.get_child_count() == 0 and n.get_meta_list().size() == 1 and n.has_meta("deco_of"):
			add.call(n, (n as Node3D).transform)
	var cnt := 0
	for key in groups:
		var lst: Array = groups[key]
		if lst.size() < 2:
			continue
		var out := MeshInstance3D.new()
		out.name = "MergedB"
		out.material_override = (lst[0][0] as MeshInstance3D).material_override
		out.set_meta("parts", lst)
		root.add_child(out)
		for cd in lst:
			(cd[0] as MeshInstance3D).visible = false
			(cd[0] as Node).set_meta("mg", out)
			cnt += 1
		merge_build(out)
	if Game.autotest() != "": print("[MAP] merged %d breakable parts into %d meshes (%d ms)" % [cnt, groups.size(), Time.get_ticks_msec() - t0])

## Sloučená síť z kusů, které ještě stojí (i za hry po rozbití, volá Mission).
static func merge_build(out: MeshInstance3D) -> void:
	# (0.72.5 výkon, Ari: propady ve městě) dřív SurfaceTool.append_from po kusech: 25-65 ms při
	# každém rozbitém kusu zdi (záznamník: „přestavba sloučené zdi"). Teď má každý kus jednou
	# spočítané trojúhelníky už ve světě (_part_arrays, při stavbě mapy) a přestavba je jen
	# spojení polí, co ještě stojí.
	var vv := PackedVector3Array()
	var nn := PackedVector3Array()
	var tt := PackedFloat32Array()
	var uu := PackedVector2Array()
	var tan_ok := true
	for cd in out.get_meta("parts", []):
		var mi = cd[0]
		if not is_instance_valid(mi) or (mi as Node).is_queued_for_deletion():
			continue
		var par: Node = (mi as Node).get_parent()
		if par and (par.is_queued_for_deletion() or par.get_meta("broken", false)):
			continue
		if cd.size() < 3:
			cd.append(_part_arrays(mi as MeshInstance3D, cd[1]))
		var pa: Array = cd[2]
		vv.append_array(pa[0])
		nn.append_array(pa[1])
		uu.append_array(pa[3])
		if (pa[2] as PackedFloat32Array).size() == (pa[0] as PackedVector3Array).size() * 4:
			tt.append_array(pa[2])
		else:
			tan_ok = false
	if vv.is_empty():
		out.mesh = null
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = vv
	arr[Mesh.ARRAY_NORMAL] = nn
	if tan_ok and tt.size() == vv.size() * 4:
		arr[Mesh.ARRAY_TANGENT] = tt
	if uu.size() == vv.size():
		arr[Mesh.ARRAY_TEX_UV] = uu
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	out.mesh = am

## Trojúhelníky jednoho kusu ve světě (bez indexů, aby se daly jen připojit za sebe).
static func _part_arrays(mi: MeshInstance3D, xf: Transform3D) -> Array:
	var a: Array = (mi.mesh as PrimitiveMesh).get_mesh_arrays()
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL] if a[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
	var t: PackedFloat32Array = a[Mesh.ARRAY_TANGENT] if a[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
	var u: PackedVector2Array = a[Mesh.ARRAY_TEX_UV] if a[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if idx.is_empty():
		idx.resize(v.size())
		for i in v.size(): idx[i] = i
	var nb := xf.basis.inverse().transposed()
	var flip := xf.basis.determinant() < 0.0
	var ov := PackedVector3Array(); ov.resize(idx.size())
	var on := PackedVector3Array(); on.resize(idx.size())
	var ou := PackedVector2Array(); ou.resize(idx.size() if u.size() == v.size() else 0)
	var ot := PackedFloat32Array(); ot.resize(idx.size() * 4 if t.size() == v.size() * 4 else 0)
	for k in idx.size():
		var j := k
		if flip:
			j = k - k % 3 + (2 - k % 3)      # mirrored: keep the faces facing out
		var i: int = idx[j]
		ov[k] = xf * v[i]
		on[k] = (nb * n[i]).normalized() if n.size() == v.size() else Vector3.UP
		if not ou.is_empty():
			ou[k] = u[i]
		if not ot.is_empty():
			var tv := (xf.basis * Vector3(t[i * 4], t[i * 4 + 1], t[i * 4 + 2])).normalized()
			ot[k * 4] = tv.x; ot[k * 4 + 1] = tv.y; ot[k * 4 + 2] = tv.z; ot[k * 4 + 3] = t[i * 4 + 3]
	return [ov, on, ot, ou]

func _collect_refs(v, out: Dictionary) -> void:
	if typeof(v) == TYPE_OBJECT and not is_instance_valid(v):
		return
	if v is Node:
		out[v] = true
	elif v is Array:
		for x in v: _collect_refs(x, out)
	elif v is Dictionary:
		for k in v:
			_collect_refs(k, out)
			_collect_refs(v[k], out)

# ---- primitives ----------------------------------------------------------------
## 0.62 (Ari: „vetřelci občas propadnou do země, když je chodník vyšší“): chodníky (16 cm), podlahy
## obchodu a hospody (10 cm), schůdek u dveří ap. byly jen vidět, bez kolize - vojáci i vetřelci
## stáli na zemi pod nimi a nohy jim v nich mizely. Nízká plochá deska ležící na zemi, na kterou
## se dá stoupnout, teď kolizi dostane vždy (i z uložených dílků); přes obrubník pak tělo
## přenese krok nahoru (scripts/step_up.gd). Tenké nátěry (asfalt, spáleniště, koberce pod 6 cm),
## obilí, voda a schody (mají vlastní rampu) zůstávají bez kolize.
var _stairs_on := false
func _walk_slab(pos: Vector3, size: Vector3) -> bool:
	var bot := pos.y - size.y / 2.0
	var top := pos.y + size.y / 2.0
	if bot > 0.05 or bot < -0.6 or top < 0.06 or top > 0.45 or minf(size.x, size.z) < 0.5:
		return false
	return not _stairs_on

## A flat slab overhead big enough to stand on (the fuel station canopy, ceilings, porch roofs):
## underside above head height, thin, at least 1.5 m across and 4 m2. Without a collision a merc who
## climbed up fell through it, and one below could jump up through it. Glass and lights stay as they are.
var solid_roofs := 0
func _roof_slab(pos: Vector3, size: Vector3, material: Material) -> bool:
	if pos.y - size.y / 2.0 < 2.2 or size.y < 0.03 or size.y > 0.6:
		return false
	if minf(size.x, size.z) < 1.5 or size.x * size.z < 4.0:
		return false
	if material is BaseMaterial3D and ((material as BaseMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or (material as BaseMaterial3D).emission_enabled):
		return false
	return true

func box(pos: Vector3, size: Vector3, material: Material, collide := true, rot_y := 0.0) -> Node3D:
	if _no_collide:
		collide = false      # (2026-11-30) small clutter knocked over: you walk through it
	if material == Game.mat("roof", 1.0):
		collide = true       # roofs can be climbed onto
	if material == Game.mat("roof", 1.0) and size.y < 0.2 and minf(size.x, size.z) >= 2.5 and rot_y == 0.0 and not capturing:
		# a flat roof: a perch for the flying ones
		var top := pos + Vector3(0, size.y / 2, 0)
		info["roofs"].append(top)
		if maxf(size.x, size.z) > 6.0:
			var ax := Vector3(size.x / 2 - 1.2, 0, 0) if size.x > size.z else Vector3(0, 0, size.z / 2 - 1.2)
			info["roofs"].append(top + ax)
			info["roofs"].append(top - ax)
	if not collide and _walk_slab(pos, size):
		collide = true       # 0.62: a pavement, a raised floor, a step: you walk ON it, not in it
	var roof_forced := false
	if not capturing and _roof_slab(pos, size, material):
		if not collide and Game.cmd_arg("oldroofs", "") != "1":
			collide = true       # (Ari 17. 11.) a canopy, a ceiling, a flat roof: you could jump through it
			solid_roofs += 1
			roof_forced = true
		if rot_y == 0.0:
			if not info.has("roof_slabs"):
				info["roof_slabs"] = []
			info["roof_slabs"].append([pos + Vector3(0, size.y / 2.0, 0), size])     # (for --autotest=rooftest)
	if maxf(size.x, size.z) < 3.0 and size.y >= 0.15 and size.y < 3.0 and pos.y + size.y / 2.0 > 0.3:
		_small.append(Vector3(pos.x, maxf(size.x, size.z) / 2.0, pos.z))   # (x, radius, z): crates, pallets...
	var mi := MeshInstance3D.new()
	var bm: BoxMesh
	if material == Game.mat("wheat", 1.0):
		bm = BoxMesh.new()
		bm.size = size
		bm.subdivide_depth = int(size.z)
		bm.subdivide_width = int(size.x)
	else:
		# one mesh for all the blocks of the same size (thousands of window frames, planks...)
		var bk := "%.3f|%.3f|%.3f" % [size.x, size.y, size.z]
		if not _box_meshes.has(bk):
			var nb := BoxMesh.new()
			nb.size = size
			_box_meshes[bk] = nb
		bm = _box_meshes[bk]
	mi.mesh = bm
	mi.material_override = material
	var par: Node3D = _into if _into else root
	if collide:
		var sb := StaticBody3D.new()
		sb.collision_layer = 1
		var cs := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		cs.shape = shape
		sb.add_child(cs)
		sb.add_child(mi)
		par.add_child(sb)
		sb.position = pos
		sb.rotation.y = rot_y
		if roof_forced:
			sb.set_meta("roof_slab", true)     # (interiors test: not a room ceiling of the old map)
		return sb
	par.add_child(mi)
	mi.position = pos
	mi.rotation.y = rot_y
	# a thin floor you walk on without colliding (road, path, floorboards): remember its sound
	if size.y <= 0.12 and pos.y < 0.4 and material.has_meta("tex") and size.x * size.z > 1.0:
		var sf: String = Game.TEX_SURFACE.get(String(material.get_meta("tex")), "")
		if sf != "":
			info["surfaces"].append([Transform3D(Basis(Vector3.UP, rot_y), pos), Vector2(size.x / 2, size.z / 2), sf, pos.y + 0.5])
	return mi

func cyl(pos: Vector3, r_top: float, r_bot: float, h: float, material: Material, collide := true, sides := 8) -> Node3D:
	if _no_collide:
		collide = false
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = sides
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = material
	var par: Node3D = _into if _into else root
	if collide:
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = max(r_top, r_bot)
		shape.height = h
		cs.shape = shape
		sb.add_child(cs)
		sb.add_child(mi)
		par.add_child(sb)
		sb.position = pos
		return sb
	par.add_child(mi)
	mi.position = pos
	return mi

## A decoration that belongs to a breakable part (a window frame on the wall around it): when
## any of @a hosts breaks, it goes with it (Mission._break).
func _deco(n: Node3D, hosts: Array) -> void:
	var hs := []
	for h in hosts:
		if h is StaticBody3D and is_instance_valid(h):
			hs.append(h)
			var lst: Array = h.get_meta("deco", [])
			lst.append(n)
			h.set_meta("deco", lst)
	if not hs.is_empty():
		n.set_meta("deco_of", hs)

func _ground(o: Vector3, tex: String) -> void:
	if terrain == "mars":
		tex = "mars"
	elif terrain == "snow" and tex in ["grass", "dirt", "hay"]:
		tex = "snow"
	elif terrain == "desert" and tex in ["grass", "dirt"]:
		tex = "sand"
	elif terrain == "dry" and tex == "grass":
		tex = "grass_dry"
	elif terrain == "tropic" and tex == "grass":
		tex = "grass_jungle"
	box(o + Vector3(BLOCK / 2, -0.25, BLOCK / 2), Vector3(BLOCK, 0.5, BLOCK), Game.mat(tex, 0.5))

# ---- grass: thousands of small blades that sway in the wind ----------------------------------
const GRASS_SHADER := preload("res://shaders/grass.gdshader")
static var _blade: ArrayMesh
static var _grass_mats := {}

static func _blade_mesh() -> ArrayMesh:
	if _blade:
		return _blade
	# a tapered blade: 2 quads + a tip, ~0.5 m tall (scaled per instance)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := [0.035, 0.026, 0.012]
	var y := [0.0, 0.22, 0.4]
	for i in 2:
		var a0 := Vector3(-w[i], y[i], 0); var b0 := Vector3(w[i], y[i], 0)
		var a1 := Vector3(-w[i + 1], y[i + 1], 0.02 * (i + 1)); var b1 := Vector3(w[i + 1], y[i + 1], 0.02 * (i + 1))
		for v in [a0, b0, b1, a0, b1, a1]:
			st.set_normal(Vector3.BACK)
			st.add_vertex(v)
	for v in [Vector3(-w[2], y[2], 0.04), Vector3(w[2], y[2], 0.04), Vector3(0, 0.5, 0.08)]:
		st.set_normal(Vector3.BACK)
		st.add_vertex(v)
	_blade = st.commit()
	return _blade

static func _grass_mat(kind: String) -> ShaderMaterial:
	if _grass_mats.has(kind):
		return _grass_mats[kind]
	var m := ShaderMaterial.new()
	m.shader = GRASS_SHADER
	match kind:
		"wheat":
			m.set_shader_parameter("root_color", Color(0.22, 0.18, 0.08))
			m.set_shader_parameter("tip_color", Color(0.62, 0.52, 0.26))
			m.set_shader_parameter("sway", 0.32)
		"dry":
			m.set_shader_parameter("root_color", Color(0.12, 0.13, 0.07))
			m.set_shader_parameter("tip_color", Color(0.36, 0.36, 0.2))
		_:
			pass
	_grass_mats[kind] = m
	return m

## 2026-11-27 (Ari: „v některých UFO je pořád uvnitř trávník“): bloky pod lodí („ufo“) dostanou trávu
## přes celý blok a loď se postaví až na ni – stébla 0,5–1,1 m trčela podlahou (0,1 m) místností,
## u obřích lodí ve všech halách. Po postavení lodi se vyhodí stébla pod jejím půdorysem: malé lodě
## podle sítě „Hull“ do výšky 1,2 m (sukně, ne křídla nahoře), obří podle tvaru trupu (zaoblený
## čtverec), k tomu spálená / udusaná zem kolem (havárie 8,5 m, přistání 6,5 m, obří 28 m) a 0,6 m
## okraj. Mapa je ze semínka, takže stejně na všech počítačích; `--oldlawn=1` = postaru.
## 2026-11-27 (Ari: „při Blackoutu dál svítí televize, osvětlení benzinky…“): které svítící materiály
## patří lidem a při výpadku proudu zhasnou (pruhy a displeje benzinky, cedule a lednice obchodu,
## okénko a automat parkoviště, světla pod stropem skladu a hangáru, žárovky a čočky lamp – i z dílků).
## Spočítá se před slučováním sítí (každý kus má ještě svou polohu). Zůstává, co svítí loď vetřelců
## (model i haly obří lodi do 34 m od středu), náš transportér, radarová věž a auta (Ari: světla aut
## nechat). Materiály jsou sdílené (Game.color_mat), takže stačí jim stáhnout emission_energy.
func _civ_glow() -> void:
	var keep := {}
	var dark := {}
	var u: Node = info.get("ufo_node")
	var uc: Vector3 = info.get("ufo", Vector3.ZERO)
	var ur := 34.0 if us > 2 else 14.0
	var radar := []
	for lm in info["landmarks"]:
		if lm[0] == "radar":
			radar.append(lm[1] + Vector3(BLOCK / 2, 0, BLOCK / 2))
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var mats := []
		if mi.material_override != null:
			mats.append(mi.material_override)
		for i in (mi.mesh.get_surface_count() if mi.mesh != null else 0):
			var sm := mi.get_surface_override_material(i)
			if sm != null:
				mats.append(sm)
		var glow := []
		for mt in mats:
			if mt is ShaderMaterial:
				var ee = (mt as ShaderMaterial).get_shader_parameter("emission_energy")
				if ee != null and float(ee) > 0.0:
					glow.append(mt)
		if glow.is_empty():
			continue
		var p := mi.position          # (in root's space: the map may not be in the tree yet)
		var up_n: Node = mi.get_parent()
		while up_n != null and up_n != root and up_n is Node3D:
			p = (up_n as Node3D).transform * p
			up_n = up_n.get_parent()
		var ours := (u != null and u.is_ancestor_of(mi)) or (uc != Vector3.ZERO and Vector2(p.x - uc.x, p.z - uc.z).length() < ur)
		var host: Node = mi
		while host != null and host != root and not ours:
			if host.is_in_group("our_ship") or String(host.get_meta("model", "")).begins_with("v_car") \
					or String(host.get_meta("model", "")) in ["dropship", "heli", "pelican", "sokol"]:
				ours = true
			host = host.get_parent()
		if not ours and _sky_x >= 0 and Vector2(p.x - (_sky_x + 0.5) * BLOCK, p.z - 1.5 * BLOCK).length() < 10.0:
			ours = true
		for rp in radar:
			if Vector2(p.x - rp.x, p.z - rp.z).length() < 9.0:
				ours = true
		for mt in glow:
			if ours:
				keep[mt] = true
			else:
				dark[mt] = true
	var out := []
	for mt in dark:
		if not keep.has(mt):
			out.append(mt)
	info["civ_glow"] = out

const LAWN_BINS := 72
## 2026-12-09 okolí UFO: the ship ploughed through - no tree, bush or stump left standing in its furrow.
## (Ari 9. 12.: "všechno, čím proletělo, by mělo být spálené nebo smazané") The ship ploughed in
## along +z: whatever stood in its path - trees, bushes, hedges, fences, carts, crates - is gone or
## thrown aside, the trees along the edge of the swath are burnt to bare trunks.
## Runs before the paths are baked and the meshes merged; uses no rng (the map stays the same otherwise).
const FURROW_LEN := 21.0
const FURROW_BURN := 2.6        # m beyond the swath: trees there stand burnt
const FURROW_KEEP := ["house_roof", "window"]
const FURROW_TREES := ["tree", "bush", "stump", "log", "cactus", "hay", "dead_tree", "reed", "flower"]

func _furrow_clear(c: Vector3, r: float) -> void:
	var w := r * 0.85 + 1.4         # the hull plus the banks it threw up
	var refs := {}
	for k in info:
		if k != "breakables":
			_collect_refs(info[k], refs)
	var u: Node = info.get("ufo_node")
	var gone := 0
	var burnt := 0
	var moved := 0
	for n in root.get_children():
		if not n is Node3D or n == u or not is_instance_valid(n):
			continue
		var nd := n as Node3D
		var q: Vector3 = nd.position - c
		if q.z < 0.0 or q.z > FURROW_LEN + 1.0 or absf(q.x) > w + FURROW_BURN + 1.0:
			continue
		var prop := String(nd.get_meta("prop", ""))
		if prop != "":
			if prop in FURROW_KEEP:
				continue
			var green := false
			for t in FURROW_TREES:
				if prop.begins_with(t):
					green = true
			if absf(q.x) < w and q.z <= FURROW_LEN:
				_loose.erase(nd)
				_cars.erase(nd)
				_crosses.erase(nd)
				nd.free()
				gone += 1
			elif green and prop.begins_with("tree") and absf(q.x) < w + FURROW_BURN and q.z <= FURROW_LEN:
				var d: Node3D = Game.model("v_dead_tree")
				root.add_child(d)
				d.position = nd.position
				d.rotation.y = nd.rotation.y
				d.set_meta("prop", "dead_tree")
				FitCollision.fit(d)
				_loose.erase(nd)
				_loose.append(d)
				nd.free()
				burnt += 1
			elif green and absf(q.x) < w + FURROW_BURN and q.z <= FURROW_LEN:
				_loose.erase(nd)
				nd.free()       # a bush at the edge: burnt away
				gone += 1
			continue
		if absf(q.x) >= w or q.z > FURROW_LEN or refs.has(nd):
			continue
		if nd is Light3D or nd is MultiMeshInstance3D or nd is GPUParticles3D or nd is CPUParticles3D \
				or nd is Decal or String(nd.name).begins_with("Ufo"):
			continue
		# a low, small thing standing on the ground: hedge, fence, bed, cart, crate
		var bb := AABB()
		var first := true
		var inv := root.global_transform.affine_inverse()
		var mis: Array = nd.find_children("*", "MeshInstance3D", true, false)
		if nd is MeshInstance3D:
			mis.append(nd)
		for mi in mis:
			var a2: AABB = inv * (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
			bb = a2 if first else bb.merge(a2)
			first = false
		if first or bb.position.y < -0.05 or bb.end.y > 2.0 or maxf(bb.size.x, bb.size.z) > 4.5:
			continue
		if nd.has_meta("break"):
			# breakables keep their index (it travels over the network): thrown out of the swath
			var side := 1.0 if q.x >= 0.0 else -1.0
			nd.position.x = c.x + side * (w + 0.8 + absf(q.x) * 0.3)
			moved += 1
			continue
		nd.free()
		gone += 1
	info["furrow_cleared"] = [gone, burnt, moved]

func _lawn_off() -> void:
	var c: Vector3 = info.get("ufo", Vector3.ZERO)
	if c == Vector3.ZERO or Game.cmd_arg("oldlawn", "") != "":
		return
	var bins := PackedFloat32Array()
	bins.resize(LAWN_BINS)
	var ground := 28.0 if us > 2 else ((8.5 if UfoSite.old() else 10.0) if mtype == "crash" else 6.5)
	for i in LAWN_BINS:
		var a := TAU * i / LAWN_BINS
		var d := Vector3(sin(a), 0, cos(a))
		bins[i] = ground
		if us > 2:
			bins[i] = maxf(bins[i], 23.0 / pow(pow(absf(d.x), 4.0) + pow(absf(d.z), 4.0), 0.25) * 1.04)
	var u: Node3D = info.get("ufo_node")
	if us <= 2 and u != null:
		var hull := u.get_node_or_null("Hull") as MeshInstance3D
		if hull != null and hull.mesh != null:
			var xf := u.transform * hull.transform
			var hb := PackedFloat32Array()
			hb.resize(LAWN_BINS)
			for v in hull.mesh.get_faces():
				var w: Vector3 = xf * v
				if w.y > 1.2:
					continue
				var dx := w.x - c.x
				var dz := w.z - c.z
				var i := int(fposmod(atan2(dx, dz), TAU) / TAU * LAWN_BINS) % LAWN_BINS
				hb[i] = maxf(hb[i], Vector2(dx, dz).length())
			for i in LAWN_BINS:      # neighbours too (a long edge between two vertices leaves a bin empty)
				var m := maxf(hb[i], maxf(hb[(i + 1) % LAWN_BINS], hb[(i + LAWN_BINS - 1) % LAWN_BINS]))
				bins[i] = maxf(bins[i], m)
	var far := 0.0
	for b in bins:
		far = maxf(far, b)
	far += 0.6
	var furrow := us <= 2 and mtype == "crash" and not UfoSite.old()     # (the furrow's banks and clods)
	if furrow:
		far = maxf(far, 20.0)
		_furrow_clear(c, info.get("ufo_r", 5.0))
	var cut := 0
	for n in root.get_children():
		var mi := n as MultiMeshInstance3D
		if mi == null or mi.multimesh == null or not (mi.material_override is ShaderMaterial) \
				or (mi.material_override as ShaderMaterial).shader != GRASS_SHADER:
			continue
		var o: Vector3 = mi.position
		var nx := clampf(c.x, o.x, o.x + BLOCK)
		var nz := clampf(c.z, o.z, o.z + BLOCK)
		if Vector2(nx - c.x, nz - c.z).length() > far:
			continue
		var mm := mi.multimesh
		var xs: Array[Transform3D] = []
		var cd: Array[Color] = []
		for k in mm.instance_count:
			var t := mm.get_instance_transform(k)
			var dx: float = o.x + t.origin.x - c.x
			var dz: float = o.z + t.origin.z - c.z
			var i := int(fposmod(atan2(dx, dz), TAU) / TAU * LAWN_BINS) % LAWN_BINS
			if Vector2(dx, dz).length() < bins[i] + 0.6 or (furrow and absf(dx) < 4.2 and dz > 0.0 and dz < 19.0):
				cut += 1
				continue
			xs.append(t)
			cd.append(mm.get_instance_custom_data(k))
		if xs.size() == mm.instance_count:
			continue
		mm.instance_count = xs.size()
		for k in xs.size():
			mm.set_instance_transform(k, xs[k])
			mm.set_instance_custom_data(k, cd[k])
	info["lawn_cut"] = cut

## Scatters blades over a block. `keep` filters positions (e.g. not on the road).
func _grass(o: Vector3, count: int, kind := "grass", min_h := 0.6, max_h := 1.3, keep := Callable()) -> void:
	if capturing:
		_cap_calls.append(["grass", o, count, kind, min_h, max_h])
	if not Game.grass or terrain == "snow" or terrain == "mars":
		return
	if terrain == "desert":
		count = count / 5
		kind = "dry"
	elif terrain == "dry":
		count = count * 2 / 3
		kind = "dry"
	elif terrain == "tropic":
		count = count * 4 / 3
		max_h *= 1.25
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = _blade_mesh()
	var xs: Array[Transform3D] = []
	var tries := 0
	while xs.size() < count and tries < count * 3:
		tries += 1
		var lp := Vector3(rng.randf() * BLOCK, 0, rng.randf() * BLOCK)
		if keep.is_valid() and not keep.call(lp):
			continue
		var sc := rng.randf_range(min_h, max_h)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(1.0 + rng.randf() * 0.6, sc, 1.0))
		b = Basis(Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.0, 0.25)) * b
		xs.append(Transform3D(b, lp))
	mm.instance_count = xs.size()
	for i in xs.size():
		mm.set_instance_transform(i, xs[i])
		mm.set_instance_custom_data(i, Color(rng.randf(), 0, 0, 0))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = _grass_mat(kind)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = o
	mi.custom_aabb = AABB(Vector3(-1, -1, -1), Vector3(BLOCK + 2, 3, BLOCK + 2))
	root.add_child(mi)

## A village prop (model with its own collision) at p, turned by yaw; adds a cover point.
## A wooden building's roof: when enough of the walls under it burn or break, it comes down.
func _wood_roof(n: Node3D, c: Vector3, w: float, d: float) -> void:
	if not info.has("wood_roofs"):
		info["wood_roofs"] = []
	info["wood_roofs"].append({"node": n, "rect": Rect2(c.x - 0.3, c.z - 0.3, w + 0.6, d + 0.6)})

## Swaps a model's materials by their names (e.g. tiles for shingles on a cabin).
func _retexture(n: Node, swap: Dictionary) -> void:
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m: MeshInstance3D = mi
		for i in m.mesh.get_surface_count():
			var src := m.mesh.surface_get_material(i)
			if src and swap.has(src.resource_name):
				m.set_surface_override_material(i, swap[src.resource_name])
	var keep: Dictionary = n.get_meta("retex", {})
	for key in swap:
		keep[key] = MapPieces.mat_spec(swap[key])
	n.set_meta("retex", keep)

var _cars: Array = []
var _small: Array = []
var _loose: Array = []        # free-standing props: checked at the end so nothing stands inside anything else

# ---- 0.50: nothing may stand inside anything else -------------------------------------------------
var _shape_aabb := {}
## The floor plan (x, z) of everything solid under a node, in world space.
## (2026-11-27 overlaptest) low parts that still count: the forks of a forklift, a door torn off a
## wreck and lying by it - a car or a drum used to be pushed onto them.
const LOW_PARTS := ["v_forklift", "v_truck_wreck", "v_humvee_wreck", "v_car_burnt", "v_tractor", "v_snowmobile_wreck"]
const VIS_PARTS := ["v_car_blue", "v_car_red", "v_car_beige", "v_car_blue_open", "v_car_red_open", "v_car_beige_open", "v_radio_tower", "v_cross", "v_mil_crates", "v_stump", "v_scarecrow", "v_hay_bale", "v_drum_blue", "v_truck_wreck", "v_humvee_wreck", "v_car_burnt", "v_forklift", "v_snowmobile_wreck", "v_well", "v_coop"]
var _vis_aabb := {}

## The visible outline of a model on the ground (its meshes up to 2 m; _hits shrinks it a little).
func _vis_rect(m: Node3D) -> Rect2:
	var key := String(m.get_meta("model"))
	if not _vis_aabb.has(key):
		var box := AABB()
		var first := true
		var inv := m.global_transform.affine_inverse()
		for mi in m.find_children("*", "MeshInstance3D", true, false):
			var a: AABB = inv * (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
			if a.position.y > 2.0:
				continue
			box = a if first else box.merge(a)
			first = false
		_vis_aabb[key] = box
	var b: AABB = _vis_aabb[key]
	if b.size == Vector3.ZERO:
		return Rect2()
	var w: AABB = m.global_transform * b
	return Rect2(w.position.x, w.position.z, w.size.x, w.size.z)
func _rects(n: Node) -> Array:
	var out := []
	var keep_low := false
	var up: Node = n
	for i in 4:
		if up == null or up == root:
			break
		if up.has_meta("model"):
			keep_low = String(up.get_meta("model")) in LOW_PARTS
			break
		up = up.get_parent()
	if up != null and up != root and up.has_meta("model") and String(up.get_meta("model")) in VIS_PARTS:
		# (overlaptest 27. 11.: crates into a stump, a hay bale into the scarecrow) these models look wider
		# than their collision (FitCollision keeps only the old box) - the visible outline counts too
		var vr := _vis_rect(up as Node3D)
		if vr.size != Vector2.ZERO:
			out.append(vr)
	for cs in n.find_children("*", "CollisionShape3D", true, false):
		var c := cs as CollisionShape3D
		if c.shape == null or c.disabled:
			continue
		if not _shape_aabb.has(c.shape):
			var dm := c.shape.get_debug_mesh()
			_shape_aabb[c.shape] = dm.get_aabb() if dm else AABB()
		var a: AABB = c.global_transform * (_shape_aabb[c.shape] as AABB)
		if (a.end.y < 0.3 and not keep_low) or a.size.x * a.size.z < 0.01:
			continue          # ground, floors, kerbs: you can stand there
		if a.position.y > 2.0:
			continue          # (0.72.3) overhead: a ceiling or a roof slab - since roof slabs are solid (_roof_slab) they pushed every bench and drum out of the hangar
		out.append(Rect2(a.position.x, a.position.z, a.size.x, a.size.z))
	return out

const _CELL := 4.0
func _bucket_add(grid: Dictionary, r: Rect2) -> void:
	for gx in range(int(floor(r.position.x / _CELL)), int(floor(r.end.x / _CELL)) + 1):
		for gz in range(int(floor(r.position.y / _CELL)), int(floor(r.end.y / _CELL)) + 1):
			var k := Vector2i(gx, gz)
			if not grid.has(k):
				grid[k] = []
			grid[k].append(r)

func _hits(rs: Array, grid: Dictionary, shrink := 0.12) -> bool:
	for r0 in rs:
		var r: Rect2 = r0
		var a := r.grow(-shrink) if minf(r.size.x, r.size.y) > shrink * 2.5 else r
		for gx in range(int(floor(a.position.x / _CELL)), int(floor(a.end.x / _CELL)) + 1):
			for gz in range(int(floor(a.position.y / _CELL)), int(floor(a.end.y / _CELL)) + 1):
				for o in grid.get(Vector2i(gx, gz), []):
					if a.intersects(o):
						return true
	return false

## Roofs and ceilings of a static body (high and wide, not a lamp arm): their ground plan.
func _roof_rects(n: Node) -> Array:
	var out := []
	for cs in n.find_children("*", "CollisionShape3D", true, false):
		var c := cs as CollisionShape3D
		if c.shape == null or c.disabled:
			continue
		if not _shape_aabb.has(c.shape):
			var dm := c.shape.get_debug_mesh()
			_shape_aabb[c.shape] = dm.get_aabb() if dm else AABB()
		var a: AABB = c.global_transform * (_shape_aabb[c.shape] as AABB)
		if a.position.y < 2.0 or a.size.x < 2.0 or a.size.z < 2.0:
			continue
		out.append(Rect2(a.position.x, a.position.z, a.size.x, a.size.z))
	return out

## Is any corner (or the centre) of these rects under a roof, more than the eaves (0.8 m) in?
func _indoors(rs: Array, roofs: Dictionary) -> bool:
	for r0 in rs:
		var r: Rect2 = r0
		var pts := [r.get_center()]
		if r.size.x > 0.0:
			pts += [r.position, r.end, Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.position.y)]
		for pt in pts:
			var k := Vector2i(int(floor(pt.x / _CELL)), int(floor(pt.y / _CELL)))
			for o in roofs.get(k, []):
				if (o as Rect2).grow(-0.8).has_point(pt):
					return true
	return false

## Every free-standing prop that ended up inside a wall, a car, a tree or another prop is moved a
## little; when there is no room, it goes (better nothing than a tractor in the kitchen).
func _untangle() -> void:
	var moved := 0
	var gone := 0
	info["untangle_moves"] = []
	var static_rects := {}           # node -> its rects, for everything that is not a loose prop
	var loose_set := {}
	for n in _loose:
		if is_instance_valid(n):
			loose_set[n] = true
	for sb in root.find_children("*", "StaticBody3D", true, false):
		var owner_n: Node = sb
		var p := sb.get_parent()
		while p and p != root:
			if loose_set.has(p):
				owner_n = null
				break
			p = p.get_parent()
		if owner_n == null:
			continue
		static_rects[sb] = _rects(sb)
	var grid := {}
	for rl in static_rects.values():
		for r in rl:
			_bucket_add(grid, r)
	# 2026-11-26 (Ari: „dřevo u schodů“): roofs and ceilings - a thing from the yard must not be
	# pushed into a house (an empty room has nothing on the floor to bump into)
	var roofs := {}
	for sb in static_rects.keys():
		for r in _roof_rects(sb):
			_bucket_add(roofs, r)
	for d in info["doors"]:
		var c: Vector3 = d["c"]
		_bucket_add(grid, Rect2(c.x - 1.0, c.z - 1.0, 2.0, 2.0))     # keep the doorways clear (2026-11-27: 1.4 m let a rock stand in a door)
	for kc in _keep_clear:
		_bucket_add(grid, kc)      # (2026-12-09: and the town's footpaths and driveways)
	var size: float = info["size"]
	# (Ari 27. 11., overlaptest: a hen-house in the hedge round the map) the edge of the map: the
	# hedge / fence along it has no collision of its own (the border wall behind it holds)
	for er in [Rect2(-2, -2, size + 4, 3.1), Rect2(-2, size - 1.1, size + 4, 3.1), Rect2(-2, -2, 3.1, size + 4), Rect2(size - 1.1, -2, 3.1, size + 4)]:      # (the hedge is 1 m thick)
		_bucket_add(grid, er)
	for n in _loose:
		if not is_instance_valid(n):
			continue
		var rs := _rects(n)
		if rs.is_empty():
			continue
		if not _hits(rs, grid):
			for r in rs:
				_bucket_add(grid, r)
			continue
		var home: Vector3 = n.position
		var outside := not _indoors([Rect2(home.x, home.z, 0, 0)], roofs)
		var is_car := _cars.has(n)
		var is_wood := String(n.get_meta("prop", "")) == "woodpile"
		var ok := false
		for t in 14:
			var step := 1.0 + t * 0.35
			var off := Vector3(rng.randf_range(-step, step), 0, rng.randf_range(-step, step))
			var np := home + off
			if np.x < 1.5 or np.z < 1.5 or np.x > size - 1.5 or np.z > size - 1.5:
				continue
			n.position = np
			rs = _rects(n)
			if outside and _indoors(rs + [Rect2(np.x, np.z, 0, 0)], roofs):
				continue      # (a woodpile in the hall by the stairs)
			if is_wood and _by_door(np, 3.0):
				continue      # (2026-12-10 passcheck town seed 1: the woodpile shoved across the front door)
			if is_car and _by_door(np, 4.0):
				continue      # (passcheck 2026-11-27: a car shoved in front of a door - _clear_doors tows only before this)
			if not _hits(rs, grid):
				ok = true
				break
		if ok:
			moved += 1
			info["untangle_moves"].append([String(n.name), home, n.position, n])
			for r in rs:
				_bucket_add(grid, r)
		else:
			n.position = home
			_cars.erase(n)
			if Game.autotest() != "": print("[MAP] untangle removed %s at %s" % [String(n.get_meta("model", n.name)), str(home.snapped(Vector3.ONE * 0.1))])
			n.free()
			gone += 1
	if Game.autotest() != "": print("[MAP] untangled: moved %d, removed %d of %d" % [moved, gone, _loose.size()])
	info["untangled"] = [moved, gone]
	_ut_grid = grid
	_ut_roofs = roofs
## A parked car right in front of a door, or with crates and pallets stuck in it: towed away
## (the streets are laid before the houses and the yards).
func _by_door(p: Vector3, r: float) -> bool:
	for dd in info["doors"]:
		var c: Vector3 = dd["c"]
		if Vector2(p.x - c.x, p.z - c.z).length() < r:
			return true
	return false

func _clear_doors() -> void:
	var towed := 0
	for car in _cars:
		if not is_instance_valid(car):
			continue
		for s in _small:
			if Vector2(car.position.x - s.x, car.position.z - s.z).length() < 2.3 + s.y:
				car.free()
				towed += 1
				break
		if not is_instance_valid(car):
			continue
		for dd in info["doors"]:
			var c: Vector3 = dd["c"]
			if Vector2(car.position.x - c.x, car.position.z - c.z).length() < 4.0:
				car.free()      # now, before the paths are baked
				break
	if Game.autotest() != "": print("[MAP] cars %d, towed for crates %d" % [_cars.size(), towed])

func _prop(name: String, p: Vector3, yaw := 0.0, cover := true) -> Node3D:
	if not capturing:
		name = _flora(name, p)
		if name == "house_roof" and _flat_roofs():
			return _flat_roof(p, cover)
	var n: Node3D = Game.model("v_" + name)
	root.add_child(n)
	n.position = p
	n.rotation.y = yaw
	n.set_meta("prop", name)
	if name.begins_with("rock_"):
		_solid_stone(n)
	elif name == "dune" and Game.cmd_arg("oldoutline", "") == "":
		_solid_dune(n)
	elif not name in ["house_roof", "window"]:
		FitCollision.fit(n)      # 0.61: hit what you see (no walls of thin air round the props)
	if name.begins_with("car"):
		_cars.append(n)
	if name == "cross":
		_crosses.append(n)      # (the saved road tile has one too: the wrecks keep off them)
	if not name in ["house_roof", "window"]:
		_loose.append(n)
	if name == "house_roof":
		# solid: a merc who climbs up stands on the tiles (and they stop bullets from above)
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			if Game.cmd_arg("oldroofcol", "") == "1":
				(mi as MeshInstance3D).create_trimesh_collision()
			else:
				_roof_shell(mi as MeshInstance3D)
	if name == "house_roof" and not capturing:
		# a pitched roof over the flat slab: the flier sits on the ridge instead (height found later)
		info["roofs"] = info["roofs"].filter(func(r): return Vector2(r.x - p.x, r.z - p.z).length() > 5.5 or absf(r.y - p.y) > 0.6)
		info["roofs"].append(p + Vector3(0, -100.0, 0))     # y < -50: "ask the ray"
	if cover:
		_cover(p + Vector3(sin(yaw + PI / 2), 0, cos(yaw + PI / 2)) * 1.3)
	return n

var _cross_done := false
var _cross_at := Vector3(-999, 0, -999)
var _crosses: Array = []
func _near_cross(p: Vector3, r: float) -> bool:
	for cr in _crosses:
		if is_instance_valid(cr) and Vector2((cr as Node3D).position.x - p.x, (cr as Node3D).position.z - p.z).length() < r:
			return true
	return false
var _stop_done := false
# 2026-12-09 (Ari: „benzínky a parkoviště musí mít vždycky napojení na tu hlavní silnici… domy by měli
# mít chodníky napojené na tu hlavní cestu“): in a town every house, petrol station and car park stands
# by a street and is joined to it. _front[cell] = which side the street is on ("n" = -z, "s" = +z,
# "w" = -x, "e" = +x); _drives[street cell] = [[sx, from, to, kind]] = a gap in that street's
# pavement for a driveway ("drive") or where a footpath meets it ("path").
var _front := {}
var _drives := {}
var _cell := Vector2i(-1, -1)
var _main_cols: Array = []
var _main_rows: Array = []
var _keep_clear: Array = []      # Rect2 (x, z) of the town's footpaths and driveways: _untangle shoves nothing there

# ---- (Ari 27. 11.: „Sahara, teror a byl tam trávník a domečky“, „klidně přidej další biomy“) ------
## The trees and bushes of the place: palms and cacti in the deserts, acacias on the dry steppe and
## savanna, jungle trees and palms in the tropics. Picked by the spot (not by rng: the rest of the
## map stays the same as before, every computer in co-op gets the same tree).
const FLORA := {
	"desert": [["tree_palm", "tree_palm2", "tree_palm", "dead_tree"], ["bush2", "bush", "dead_tree"]],
	"desert_am": [["cactus", "cactus", "cactus2", "dead_tree"], ["cactus2", "bush2", "cactus2"]],
	"dry": [["tree_acacia", "tree_acacia2", "tree_acacia", "tree_oak2", "tree_acacia2"], ["bush", "bush2"]],
	"dry_am": [["tree_oak2", "cactus", "tree_acacia2", "dead_tree", "cactus2"], ["bush2", "cactus2", "bush"]],
	"tropic": [["tree_jungle", "tree_palm", "tree_jungle", "tree_palm2", "tree_oak"], ["bush_jungle", "bush_jungle", "bush"]],
}
var flora := ""
func _flora(name: String, p: Vector3) -> String:
	if flora == "" or not (name.begins_with("tree_") or name in ["bush", "bush2"]):
		return name
	var pool: Array = FLORA[flora][0 if name.begins_with("tree_") else 1]
	if name == "tree_fruit":
		return name           # (an orchard stays an orchard)
	var h := absi(int(floor(p.x * 7.3)) * 73856093 ^ int(floor(p.z * 7.3)) * 19349663 ^ rng.seed)
	return String(pool[h % pool.size()])

## (Ari 27. 11.) in the deserts the houses are plastered (no red brick)
func _hot_wall(tex: String) -> String:
	return "plaster" if terrain == "desert" and tex == "brick" else tex

## Flat roofs on the houses of the hot dry lands (a parapet round a terrace, no tiles).
func _flat_roofs() -> bool:
	return terrain in ["desert", "dry"] and biome != "mountain"

## In place of the pitched roof model (8 x 6 m at scale 1, the callers scale it to the house): a
## concrete slab with a low parapet; solid, so the team stands on it and it stops shots from above.
func _flat_roof(p: Vector3, _cover := false) -> Node3D:
	var n := Node3D.new()
	n.name = "FlatRoof"
	root.add_child(n)
	n.position = p
	var m := Game.mat("plaster", 1.0)
	var parts := [[Vector3(0, 0.12, 0), Vector3(8.3, 0.24, 6.3)],
		[Vector3(0, 0.45, -3.08), Vector3(8.3, 0.5, 0.16)], [Vector3(0, 0.45, 3.08), Vector3(8.3, 0.5, 0.16)],
		[Vector3(-4.08, 0.45, 0), Vector3(0.16, 0.5, 6.0)], [Vector3(4.08, 0.45, 0), Vector3(0.16, 0.5, 6.0)]]
	var sb := StaticBody3D.new()
	sb.name = "Flat_col"           # (kept by _roof_no_slab)
	n.add_child(sb)
	for pt in parts:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = pt[1]
		mi.mesh = bm
		mi.material_override = m
		mi.position = pt[0]
		n.add_child(mi)
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = pt[1]
		cs.shape = sh
		cs.position = pt[0]
		sb.add_child(cs)
	n.set_meta("flat_roof", true)
	if not capturing:
		info["roofs"] = info["roofs"].filter(func(r): return Vector2(r.x - p.x, r.z - p.z).length() > 5.5 or absf(r.y - p.y) > 0.6)
		info["roofs"].append(p + Vector3(0, 0.25, 0))
	return n

func _cover(p: Vector3) -> void:
	info["cover"].append(p)

func _jit(o: Vector3, margin := 1.5) -> Vector3:
	return o + Vector3(rng.randf_range(margin, BLOCK - margin), 0, rng.randf_range(margin, BLOCK - margin))

# ---- blocks ------------------------------------------------------------------------
func _field(o: Vector3) -> void:
	if terrain != "temperate":
		_pasture(o)      # no wheat under snow or in the desert
		return
	if rng.randf() < 0.45:
		_prop("scarecrow", o + Vector3(rng.randf_range(2, 10), 0, rng.randf_range(2, 10)), rng.randf() * TAU, false)
	elif rng.randf() < 0.3:
		_prop("tractor", o + Vector3(rng.randf_range(3, 9), 0, rng.randf_range(3, 9)), rng.randf() * TAU)
	_ground(o, "dirt")
	# a burnt crop circle: perfect geometry in the middle of a field
	var circle := not _circle_done and rng.randf() < 0.45
	var cc := o + Vector3(BLOCK / 2, 0, BLOCK / 2)
	if circle:
		_circle_done = true
		info["circle"] = cc
		cyl(cc + Vector3(0, 0.03, 0), 4.6, 4.6, 0.04, Game.mat("hay", 0.8), false, 24)
		cyl(cc + Vector3(0, 0.05, 0), 3.6, 3.6, 0.04, Game.mat("scorch"), false, 24)
		cyl(cc + Vector3(0, 0.07, 0), 2.8, 2.8, 0.04, Game.mat("hay", 0.8), false, 24)
		cyl(cc + Vector3(0, 0.09, 0), 0.6, 0.6, 0.04, Game.mat("scorch"), false, 12)
		for k in 3:
			var a := TAU * k / 3.0
			cyl(cc + Vector3(sin(a) * 4.0, 0.06, cos(a) * 4.0), 0.5, 0.5, 0.04, Game.mat("scorch"), false, 10)
		info["waypoints"].append(cc)
	# rows of wheat: knee-high, hide nothing but look the part
	for i in range(1, 12, 2):
		if not circle:
			box(o + Vector3(i, 0.35, BLOCK / 2), Vector3(0.8, 0.7, BLOCK - 1), Game.mat("wheat", 1.0), false)
			continue
		var zz := 0.5
		while zz < BLOCK - 0.5:
			var p := o + Vector3(i, 0.35, zz + 0.5)
			if Vector2(p.x - cc.x, p.z - cc.z).length() > 4.8:
				box(p, Vector3(0.8, 0.7, 1.0), Game.mat("wheat", 1.0), false)
			zz += 1.0
	# loose stalks over the rows (left out of the burnt circle)
	_grass(o, 1400, "wheat", 1.6, 2.4, func(lp: Vector3) -> bool:
		var on_row := fmod(lp.x, 2.0) > 0.45 and fmod(lp.x, 2.0) < 1.55
		return on_row and lp.x > 0.5 and lp.x < 11.5 and (not circle or Vector2(o.x + lp.x - cc.x, o.z + lp.z - cc.z).length() > 4.8))
	if rng.randf() < 0.6:
		_hay(_jit(o))
	info["waypoints"].append(o + Vector3(BLOCK / 2, 0, BLOCK / 2))

func _hay(p: Vector3) -> void:
	_prop("hay_bale", p, rng.randf() * TAU, false)
	_cover(p + Vector3(1.2, 0, 0)); _cover(p + Vector3(-1.2, 0, 0))

func _pasture(o: Vector3) -> void:
	if terrain == "desert":
		_dunes(o)      # no meadows, cows or trees in the sand
		return
	if biome == "polar":
		# open snow: a few stones, a snow drift
		_ground(o, "snow")
		for i in rng.randi_range(1, 3):
			var r := rng.randf_range(0.3, 0.8)
			_rock(_jit(o, 1.5), r, r > 0.5)
		box(_jit(o, 3.0) + Vector3(0, 0.25, 0), Vector3(rng.randf_range(2, 4), 0.5, 1.2), Game.mat("snow", 0.5), true, rng.randf() * PI)
		info["waypoints"].append(o + Vector3(BLOCK / 2, 0, BLOCK / 2))
		return
	_ground(o, "grass")
	_grass(o, 1300)
	var side := rng.randi() % 4
	for i in 6:
		var p: Vector3
		match side:
			0: p = o + Vector3(1 + i * 2, 0.5, 0.5)
			1: p = o + Vector3(1 + i * 2, 0.5, BLOCK - 0.5)
			2: p = o + Vector3(0.5, 0.5, 1 + i * 2)
			_: p = o + Vector3(BLOCK - 0.5, 0.5, 1 + i * 2)
		box(p, Vector3(0.13, 1.0, 0.13), Game.mat("fence"))
		box(p + Vector3(0, 0.52, 0), Vector3(0.17, 0.04, 0.17), Game.mat("fence"), false)       # the post's cap
		var horiz := side < 2
		for ry in [-0.15, 0.3]:
			box(p + Vector3(1 if horiz else 0, ry, 0 if horiz else 1), Vector3(2.02 if horiz else 0.06, 0.09, 0.06 if horiz else 2.02), Game.mat("fence"), false)
	for i in rng.randi_range(1, 3):
		_hay(_jit(o, 2.5))
	if rng.randf() < 0.6:
		_prop("trough", _jit(o, 2.5), rng.randf() * TAU)
	for i in rng.randi_range(0, 2):
		var cp := _jit(o, 2.5)
		var dead := rng.randf() < 0.75       # (the rng draws stay, so a seed builds the same map)
		if cows_ok():
			_cow(cp, dead)
	info["waypoints"].append(o + Vector3(BLOCK / 2, 0, BLOCK / 2))

## (2026-11-30, Ari: „krav je hodně a všude, jsou průchozí, dá se skrze ně střílet, nemají animace -
## jen jako ambient na pozadí farmy“) cows only on a farm map, at most COW_MAX of them, solid.
const COW_MAX := 2
func cows_ok() -> bool:
	return biome == "farm" and terrain != "desert" and (info["cows"] as Array).size() < COW_MAX

## The cow's collision in the model's own space (cow.glb has none): body and head, so a bullet
## stops on it and nobody walks through it.
func _cow_solid(body: Node3D) -> void:
	var sb := StaticBody3D.new()
	sb.collision_layer = 1
	for part in [[Vector3(0, 0.78, -0.08), Vector3(0.72, 1.0, 1.95)], [Vector3(0, 1.18, -1.05), Vector3(0.36, 0.42, 0.42)]]:
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = part[1]
		cs.shape = sh
		cs.position = part[0]
		sb.add_child(cs)
	body.add_child(sb)

## A cow from a saved block (MapPieces): only where cows_ok(), solid. null = none here.
func piece_cow(p: Vector3, r_deg: Vector3) -> Node3D:
	if not cows_ok():
		return null
	var n := Game.model("cow")
	root.add_child(n)
	n.position = p
	n.rotation_degrees = r_deg
	_cow_solid(n)
	info["cows"].append(p)
	if absf(r_deg.z) < 30.0 and absf(r_deg.x) < 30.0:
		info["cows_alive"].append(p)
		n.set_meta("cow_alive", true)       # (2026-12-06) živou krávu jde zastřelit (Wreck)
	return n

## Cows. Most of them dead - lying on their side, some of them cut open with
## surgical precision. Sometimes one stands, perfectly still, facing the UFO.
func _cow(p: Vector3, dead: bool) -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	holder.position = p
	info["cows"].append(p)
	if not dead:
		info["cows_alive"].append(p)
		holder.set_meta("cow_alive", true)       # (2026-12-06) živou krávu jde zastřelit (Wreck)
	holder.rotation.y = rng.randf() * TAU
	var body := Game.model("cow")
	holder.add_child(body)
	if dead:
		body.rotation.z = PI / 2
		body.position = Vector3(0.98, 0.31, 0)
		if rng.randf() < 0.6:
			# the cut: a clean dark wound, no blood around it
			var cut := MeshInstance3D.new()
			var cm := BoxMesh.new()
			cm.size = Vector3(0.62, 0.05, 0.9)
			cut.mesh = cm
			cut.material_override = Game.color_mat(Color(0.25, 0.02, 0.03))
			body.add_child(cut)
			cut.position = Vector3(0, 1.36, 0.05)
	else:
		holder.look_at(Vector3(info["ufo"].x, p.y, info["ufo"].z) if info["ufo"] != Vector3.ZERO else p + Vector3(0, 0, -1), Vector3.UP)
	_cow_solid(body)       # (2026-11-30: was a hidden box at the middle; the head and the rump were air)
	_cover(p + Vector3(1.3, 0, 0))


# ---- 0.56: nature as models (trees, bushes, rocks...) -----------------------------------------
## Snow on the needles and the moss, sand in the desert (the models' own materials swapped by name).
func _nature_skin(n: Node3D) -> void:
	match terrain:
		"snow":
			_retexture(n, {"VNeedles": Game.color_mat(Color(0.78, 0.82, 0.85)), "VLeaves": Game.color_mat(Color(0.75, 0.78, 0.8)),
				"VMoss": Game.color_mat(Color(0.85, 0.88, 0.9)), "VBush": Game.color_mat(Color(0.7, 0.74, 0.76))})
		"desert":
			_retexture(n, {"VMoss": Game.color_mat(Color(0.6, 0.5, 0.32)), "VRock": Game.color_mat(Color(0.5, 0.4, 0.3)),
				"VBush": Game.color_mat(Color(0.36, 0.33, 0.18))})
		"dry":
			# (Ari 27. 11.) steppe and savanna: dusty olive leaves, yellow-brown moss
			_retexture(n, {"VLeaves": Game.color_mat(Color(0.3, 0.32, 0.12)), "VLeavesDark": Game.color_mat(Color(0.22, 0.25, 0.1)),
				"VBush": Game.color_mat(Color(0.3, 0.29, 0.13)), "VMoss": Game.color_mat(Color(0.45, 0.4, 0.22)),
				"VNeedles": Game.color_mat(Color(0.12, 0.18, 0.08))})
		"tropic":
			_retexture(n, {"VLeaves": Game.color_mat(Color(0.1, 0.3, 0.07)), "VLeavesDark": Game.color_mat(Color(0.06, 0.2, 0.05)),
				"VBush": Game.color_mat(Color(0.08, 0.26, 0.06))})
		"mars":
			_retexture(n, {"VMoss": Game.color_mat(Color(0.45, 0.2, 0.12)), "VRock": Game.color_mat(Color(0.42, 0.2, 0.13))})

## A tree at p: @a kinds the ones that fit here ("" = by the place: spruces in the mountains).
func _tree(p: Vector3, kinds: Array = []) -> Node3D:
	var pool: Array = kinds
	if pool.is_empty():
		pool = ["tree_spruce", "tree_spruce2", "tree_pine"] if biome in ["mountain", "polar"] or terrain == "snow" else \
			["tree_spruce", "tree_spruce2", "tree_pine", "tree_oak", "tree_oak2", "tree_birch", "tree_spruce"]
	var n := _prop(String(pool[rng.randi() % pool.size()]), p, rng.randf() * TAU, false)
	var k := rng.randf_range(0.8, 1.2)
	n.scale = Vector3.ONE * k
	_nature_skin(n)
	return n

func _rock(p: Vector3, size := 1.0, solid := true) -> Node3D:
	var nm: String = ["rock_a", "rock_b", "rock_c", "rock_d"][rng.randi() % 4] if size > 0.5 else "rock_d"
	var base := {"rock_a": 1.0, "rock_b": 0.75, "rock_c": 1.5, "rock_d": 0.45}
	var n := _prop(nm, p, rng.randf() * TAU, false)
	n.scale = Vector3.ONE * clampf(size / float(base[nm]), 0.3, 3.0)
	# 0.60: only real pebbles (under a shin high) stay walk-through - nobody wades through a stone
	if not solid and ROCK_TOP[nm] * n.scale.y < 0.3:
		for sb in n.find_children("*", "StaticBody3D", true, false):
			sb.free()
		n.set_meta("nocol", true)
	_nature_skin(n)
	return n

## How high the stones' models reach above the ground (m, before scaling).
const ROCK_TOP := {"rock_a": 1.16, "rock_b": 0.99, "rock_c": 2.17, "rock_d": 0.63}   # (0.72 new stones)

## 0.60: a stone is solid in its real shape. The models came with a box as a hollow trimesh,
## smaller than the stone: mercs and aliens walked into it (and once inside, through it).
## Now one convex hull of the stone's own mesh (cached per model); the paths are baked from
## it too (static colliders). Called for every stone: generated, from a saved piece, on Mars.
var _hulls := {}
func _solid_stone(n: Node3D) -> void:
	var key := String(n.get_meta("model", n.name))
	n.set_meta("stone", true)
	if not _hulls.has(key):
		var pts := PackedVector3Array()
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			var xf: Transform3D = _rel_xform(mi, n)
			var mesh: Mesh = (mi as MeshInstance3D).mesh
			for sf in mesh.get_surface_count():
				for v in mesh.surface_get_arrays(sf)[Mesh.ARRAY_VERTEX]:
					pts.append(xf * v)
		var hull := ConvexPolygonShape3D.new()
		hull.points = pts      # (the physics takes the hull of the points itself)
		_hulls[key] = hull
	var bodies := n.find_children("*", "StaticBody3D", true, false)
	if bodies.is_empty():
		var nb := StaticBody3D.new()
		n.add_child(nb)
		bodies = [nb]
	for i in bodies.size():
		var sb: StaticBody3D = bodies[i]
		for c in sb.get_children():
			if c is CollisionShape3D:
				sb.remove_child(c)
				c.free()
		if i > 0:
			continue
		var cs := CollisionShape3D.new()
		cs.shape = _hulls[key]
		cs.transform = _rel_xform(sb, n).affine_inverse()
		sb.add_child(cs)

## The paths are baked from surfaces only: under a big stone (its bottom is below the ground)
## the ground stayed "walkable", an island inside the stone, and its flat top too. An outline
## of each stone (from the knee up, where you cannot step over it) cuts both out of the paths.
## Called just before the paths are baked, when the stones stand where they stay.
func _stone_obstacles() -> void:
	var n_ob := 0
	for n in root.find_children("*", "Node3D", true, false):
		if not n.has_meta("stone") or n.has_meta("nocol") or n.find_children("*", "StaticBody3D", true, false).is_empty():
			continue
		var base: Vector3 = (n as Node3D).global_position
		var pts := PackedVector2Array()
		var top := base.y
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			var gx: Transform3D = (mi as MeshInstance3D).global_transform
			var mesh: Mesh = (mi as MeshInstance3D).mesh
			for sf in mesh.get_surface_count():
				for v in mesh.surface_get_arrays(sf)[Mesh.ARRAY_VERTEX]:
					var w: Vector3 = gx * v
					top = maxf(top, w.y)
					if w.y > base.y + 0.3:
						pts.append(Vector2(w.x - base.x, w.z - base.z))
		if top - base.y < 0.4 or pts.size() < 3:
			continue        # (a stone you step over: the paths go across it)
		var hull := Geometry2D.convex_hull(pts)
		if hull.size() < 4:
			continue
		var ob := NavigationObstacle3D.new()
		ob.name = "StoneOut"
		ob.avoidance_enabled = false
		ob.affect_navigation_mesh = true
		ob.height = top - base.y + 0.2
		var v3 := PackedVector3Array()
		for q in hull:
			v3.append(Vector3(q.x, 0, q.y))
		ob.vertices = v3
		root.add_child(ob)
		ob.global_position = base
		n_ob += 1
	# (2026-12-10) and every other prop higher than a step: the paths used to lead over the cars' roofs
	var t_o := Time.get_ticks_msec()
	var n_pr: int = NavOutline.add_all(root) + NavOutline.add_slabs(root)
	if Game.autotest() != "": print("[MAP] stones cut out of the paths: %d, props %d (%d ms)" % [n_ob, n_pr, Time.get_ticks_msec() - t_o])

func _rel_xform(a: Node3D, top: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var x: Node = a
	while x != null and x != top:
		if x is Node3D:
			xf = (x as Node3D).transform * xf
		x = x.get_parent()
	return xf

## A model whose collision can be shot to pieces (a railing, a fence panel): the model goes with it.
func _breakable_model(n: Node3D, kind: String) -> void:
	for sb in n.find_children("*", "StaticBody3D", true, false):
		_breakable(sb, kind)
		_deco(n, [sb])
		return

func _drum(p: Vector3) -> Node3D:
	var n := _prop("drum_red" if rng.randf() < 0.5 else "drum_blue", p, rng.randf() * TAU, false)
	return n

## A shipping container's steel: corner posts, the door rods (closed ones), seen from outside.
func _container_trim(c: Vector3, size: Vector3) -> void:
	var dark := Game.color_mat(Color(0.12, 0.12, 0.13), false, 0.5, 0.6)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			box(c + Vector3(sx * (size.x / 2 - 0.06), 0, sz * (size.z / 2 - 0.06)), Vector3(0.14, size.y - 0.012, 0.14), dark, false)
	for k in 4:
		box(c + Vector3(-0.85 + k * 0.57, 0, -size.z / 2 - 0.03), Vector3(0.04, size.y - 0.3, 0.04), Game.color_mat(Color(0.6, 0.6, 0.6), false, 0.6, 0.4), false)

func _bush(p: Vector3) -> Node3D:
	var n := _prop("bush" if rng.randf() < 0.55 else "bush2", p, rng.randf() * TAU, false)
	n.scale = Vector3.ONE * rng.randf_range(0.8, 1.3)
	_nature_skin(n)
	return n

func _forest(o: Vector3) -> void:
	if terrain == "desert":
		_dunes(o)      # no meadows, cows or trees in the sand
		return
	_ground(o, "grass")
	for i in rng.randi_range(5, 9):
		var p := _jit(o, 1.0)
		_tree(p)
		_cover(p + Vector3(0.7, 0, 0.7))
	for i in rng.randi_range(2, 4):
		_bush(_jit(o, 0.8))
	if rng.randf() < 0.5:
		_prop("stump", _jit(o, 1.5), rng.randf() * TAU, true)
	if rng.randf() < 0.4:
		_prop("log", _jit(o, 2.5), rng.randf() * TAU, true)
	if rng.randf() < 0.4:
		_rock(_jit(o, 1.5), rng.randf_range(0.4, 0.9))
	_grass(o, 900, "dry", 0.5, 1.2)
	info["waypoints"].append(o + Vector3(BLOCK / 2, 0, BLOCK / 2))

## Town street: asphalt, a pavement, street lamps that die when they come close.
## Roads are laid as whole lines across the map (like the old game's road pieces): each piece knows
## which way it runs (ew = east-west) and a crossing has both.
func _lay_roads(grid: Array, ux: int, uz: int) -> void:
	var kind := "street" if biome in ["town", "industrial", "base"] else "road"
	var cols := 0
	var rows := 0
	match biome:
		"town": cols = 2 if N >= 9 else 1; rows = 1
		"industrial": cols = 1; rows = 1
		"base": cols = 1
		"polar": cols = 0
		"desert": cols = 1 if rng.randf() < 0.6 else 0
		_: cols = 1 if rng.randf() < 0.5 else 0; rows = 1 - cols if rng.randf() < 0.85 else 0
	var used_c := []
	for i in cols:
		for t in 20:
			var c := rng.randi_range(0, N - 1)
			if (c >= ux and c < ux + us) or c in used_c or (c - 1) in used_c or (c + 1) in used_c or absi(c - _sky_x) <= 1:
				continue
			used_c.append(c)
			_main_cols.append(c)
			for z in N:
				if grid[c][z] == "":
					grid[c][z] = kind + "_ns"
			break
	for i in rows:
		for t in 20:
			var r := rng.randi_range(2, N - 1)       # (rows 0-1: the Kondor's landing place)
			if r >= uz and r < uz + us:
				continue
			_main_rows.append(r)
			_ew_line(grid, r, kind)
			break
	# a town: side streets every third row off the main one, so the houses inside have a street too
	if biome == "town" and not _main_rows.is_empty() and Game.cmd_arg("oldtown", "") == "":
		var r0: int = _main_rows[0]
		for r in range(r0 % 3, N):
			if r < 2 or r > N - 2 or absi(r - r0) < 3 or (r - r0) % 3 != 0 or (r >= uz and r < uz + us):
				continue
			_ew_line(grid, r, kind)

## How a town plot must lie: 2 = by a main street (petrol station, car park), 1 = by any street (a house).
func _needs_street(kind: String) -> int:
	if kind in ["fuel", "parking"]:
		return 2
	return 1 if kind in ["house", "house2"] else 0

## Which side of the plot has a street running along it ("" = none). A crossing does not count
## (its corners are pavement, nowhere to join). n/s need an east-west street, w/e a north-south one.
func _street_side(grid: Array, x: int, z: int, main := false, prefix := "street") -> String:
	for side in ["n", "w", "e", "s"]:
		var d: Vector2i = {"n": Vector2i(0, -1), "s": Vector2i(0, 1), "w": Vector2i(-1, 0), "e": Vector2i(1, 0)}[side]
		var nx := x + d.x
		var nz := z + d.y
		if nx < 0 or nz < 0 or nx >= N or nz >= N:
			continue
		var g := String(grid[nx][nz])
		if not g.begins_with(prefix):
			continue
		if side in ["n", "s"] and not g.ends_with("_ew"):
			continue
		if side in ["w", "e"] and not g.ends_with("_ns"):
			continue
		if main and not (nx in _main_cols if side in ["w", "e"] else nz in _main_rows):
			continue
		return side
	return ""

## The town's plan: each house, petrol station and car park gets its street side, and the street
## learns where its pavement opens for a driveway or meets a footpath.
## Along a street: an east-west one runs along x (the plot's own x), a north-south one along z.
## sx: which pavement (see _street) - north-south street: -1 west, +1 east; east-west: -1 south, +1 north.
const DRIVE := {"fuel": {"n": [1.0, 7.0], "s": [2.0, 7.5], "w": [3.5, 9.0], "e": [6.0, 11.0]},
	"parking": {"n": [2.8, 7.2], "s": [2.8, 7.2], "w": [4.2, 7.8], "e": [4.2, 7.8]}}
## A footpath's last point on the plot's edge: [along, side] for each house kind and street side.
const PATH_AT := {"house": {"n": 5.6, "s": 4.1, "w": 6.0, "e": 1.5}, "house2": {"n": 5.4, "s": 3.85, "w": 0.35, "e": 0.35}}
func _plan_fronts(grid: Array, prefix := "street") -> void:
	for x in N:
		for z in N:
			var g := String(grid[x][z])
			var need := _needs_street(g) if prefix == "street" else (2 if g == "fuel" else 0)
			if need == 0:
				continue
			var side := _street_side(grid, x, z, need == 2 and prefix == "street", prefix)
			if prefix == "street":
				info["town_plots"].append([g, Vector2i(x, z), side])     # (for the towntest)
			else:
				info["fuel_front"] = side       # (the farmtest: a country petrol station joins its dirt road)
			if side == "":
				continue
			_front[Vector2i(x, z)] = side
			var d: Vector2i = {"n": Vector2i(0, -1), "s": Vector2i(0, 1), "w": Vector2i(-1, 0), "e": Vector2i(1, 0)}[side]
			var sc := Vector2i(x, z) + d
			var sx: int = {"n": -1, "s": 1, "w": 1, "e": -1}[side]
			var gap: Array
			var o := Vector2(x * BLOCK, z * BLOCK)
			if g in DRIVE:
				gap = [sx] + Array(DRIVE[g][side]) + ["drive"]
				var a0: float = DRIVE[g][side][0]
				var a1: float = DRIVE[g][side][1]
				match side:
					"n": _keep_clear.append(Rect2(o.x + a0, o.y - 3.4, a1 - a0, 5.4))
					"s": _keep_clear.append(Rect2(o.x + a0, o.y + BLOCK - 2.0, a1 - a0, 5.4))
					"w": _keep_clear.append(Rect2(o.x - 3.4, o.y + a0, 5.4, a1 - a0))
					"e": _keep_clear.append(Rect2(o.x + BLOCK - 2.0, o.y + a0, 5.4, a1 - a0))
			else:
				var pts: Array = PATH_PTS[g][side]
				for i in pts.size() - 1:
					var pa: Vector2 = o + pts[i]
					var pb: Vector2 = o + pts[i + 1]
					_keep_clear.append(Rect2(minf(pa.x, pb.x) - 0.6, minf(pa.y, pb.y) - 0.6, absf(pa.x - pb.x) + 1.2, absf(pa.y - pb.y) + 1.2))
				var a: float = PATH_AT[g][side]
				gap = [sx, a - 0.6, a + 0.6, "path"]
			if not _drives.has(sc):
				_drives[sc] = []
			_drives[sc].append(gap)

func _ew_line(grid: Array, r: int, kind: String) -> void:
	for x in N:
		if grid[x][r] == "":
			grid[x][r] = kind + "_ew"
		elif String(grid[x][r]).ends_with("_ns"):
			grid[x][r] = kind + "_x"

## A point of a north-south road piece, turned for an east-west one.
func _rp(o: Vector3, lp: Vector3, ew: bool) -> Vector3:
	return o + (Vector3(lp.z, lp.y, BLOCK - lp.x) if ew else lp)

func _rs(sz: Vector3, ew: bool) -> Vector3:
	return Vector3(sz.z, sz.y, sz.x) if ew else sz

func _street(o: Vector3, ew := false, cross := false) -> void:
	_ground(o, "dirt")
	var asph := Game.color_mat(Color(0.1, 0.1, 0.11))
	asph.set_meta("snow", 0.3)      # (a driven road in the snow is slush: SnowCover)
	for dir in ([false, true] if cross else [ew]):
		box(_rp(o, Vector3(BLOCK / 2, 0.01, BLOCK / 2), dir), _rs(Vector3(5.0, 0.04, BLOCK), dir), asph, false)
		if not cross:
			box(_rp(o, Vector3(BLOCK / 2, 0.04, BLOCK / 2), dir), _rs(Vector3(0.15, 0.01, BLOCK), dir), _line_mat(), false)
	# pavements: along both sides, or the four corners at a crossing
	if cross:
		for cx in [1.2, BLOCK - 1.2]:
			for cz in [1.2, BLOCK - 1.2]:
				box(o + Vector3(cx, 0.08, cz), Vector3(2.4, 0.16, 2.4), Game.mat("plaster", 1.0), false)
	var gaps: Array = [] if cross else _drives.get(Vector2i(int(roundf(o.x / BLOCK)), int(roundf(o.z / BLOCK))), [])
	if not cross:
		for sx in [-1, 1]:
			# the pavement, broken where a driveway crosses it to a petrol station or a car park
			var cuts := []
			for gp in gaps:
				if gp[0] == sx and gp[3] == "drive":
					cuts.append([gp[1], gp[2]])
					# the driveway: asphalt from the road over the pavement and the verge to the plot
					var a0: float = gp[1]
					var a1: float = gp[2]
					box(_rp(o, Vector3(BLOCK / 2 + sx * 4.25, 0.012, (a0 + a1) / 2), ew), _rs(Vector3(3.5, 0.04, a1 - a0), ew), asph, false)
			cuts.sort_custom(func(p, q): return p[0] < q[0])
			var at := 0.0
			for ct in cuts + [[BLOCK, BLOCK]]:
				if ct[0] - at > 0.05:
					box(_rp(o, Vector3(BLOCK / 2 + sx * 3.4, 0.08, (at + ct[0]) / 2), ew), _rs(Vector3(1.6, 0.16, ct[0] - at), ew), Game.mat("plaster", 1.0), false)
				at = maxf(at, ct[1])
	for z in ([2.5, 9.5] if not cross else [1.2]):
		if not cross and _in_gap(gaps, 1 if z < 5 else -1, z, 0.5):
			continue      # (no lamp in a driveway)
		var lp := _rp(o, Vector3(BLOCK / 2 + (3.9 if z < 5 else -3.9), 0, z), ew) if not cross else o + Vector3(1.2, 0, 1.2)
		cyl(lp + Vector3(0, 2.0, 0), 0.06, 0.08, 4.0, Game.color_mat(Color(0.15, 0.16, 0.17)), true, 6)
		var lens := box(lp + Vector3(0, 4.0, 0), Vector3(0.4, 0.1, 0.25), Game.color_mat(Color(1.0, 0.85, 0.55), true), false)
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.75, 0.45)
		l.light_energy = 1.4
		l.omni_range = 9.0
		root.add_child(l)
		l.position = lp + Vector3(0, 3.8, 0)
		l.set_meta("base", 1.4)
		l.set_meta("lens", lens)
		info["elec_lights"].append(l)
	# a parked car, along the street
	if not cross and rng.randf() < 0.6 and gaps.is_empty():       # (not across a driveway or a garden gate)
		var c := _rp(o, Vector3(BLOCK / 2 + 1.4, 0, rng.randf_range(3, 9)), ew)
		var car := _prop(["car_blue", "car_red", "car_beige"][rng.randi() % 3], c, (PI if rng.randf() < 0.5 else 0.0) + (PI / 2 if ew else 0.0))
		car.rotation.y += rng.randf_range(-0.15, 0.15)
	if not cross and not _stop_done and rng.randf() < 0.5 and not _in_gap(gaps, -1, 6.0, 2.5):
		_stop_done = true
		_prop("bus_stop", _rp(o, Vector3(BLOCK / 2 - 4.6, 0, 6.0), ew), -PI / 2 + (PI / 2 if ew else 0.0))
	info["waypoints"].append(o + Vector3(BLOCK / 2, 0, BLOCK / 2))

func _in_gap(gaps: Array, sx: int, along: float, pad: float) -> bool:
	for gp in gaps:
		if gp[0] == sx and along > gp[1] - pad and along < gp[2] + pad:
			return true
	return false

## A footpath from a house door to the street: thin concrete flags (no step, nothing to trip on),
## through the given points (plot-local), out over the verge to the pavement.
func _footpath(o: Vector3, pts: Array) -> void:
	var m := Game.mat("concrete", 0.5)
	for i in pts.size() - 1:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var mid := (a + b) / 2
		var ln := a.distance_to(b) + 1.1
		var size := Vector3(ln, 0.03, 1.1) if absf(a.x - b.x) > absf(a.y - b.y) else Vector3(1.1, 0.03, ln)
		box(o + Vector3(mid.x, 0.015, mid.y), size, m, false)

const PATH_PTS := {
	"house": {"n": [Vector2(5.6, 3.0), Vector2(5.6, -1.9)], "s": [Vector2(4.1, 9.0), Vector2(4.1, 13.9)],
		"w": [Vector2(2.0, 6.0), Vector2(-1.9, 6.0)], "e": [Vector2(5.6, 3.0), Vector2(5.6, 1.5), Vector2(13.9, 1.5)]},
	"house2": {"n": [Vector2(5.4, 2.2), Vector2(5.4, -1.9)], "s": [Vector2(3.85, 10.2), Vector2(3.85, 13.9)],
		"w": [Vector2(5.4, 2.2), Vector2(5.4, 0.35), Vector2(-1.9, 0.35)], "e": [Vector2(5.4, 2.2), Vector2(5.4, 0.35), Vector2(13.9, 0.35)]},     # (along the front clear of the open door)
}
## Firewood by the house: in the country, and in a town only on its edge (2026-12-09 Ari: „ve městě
## se navíc pořád nachází ty boudičky se dřevem… na předměstí budiž“), never where the path runs.
func _woodpile_ok() -> bool:
	if biome != "town":
		return true
	if _front.get(_cell, "") == "e":
		return false
	return _cell.x <= 0 or _cell.y <= 0 or _cell.x >= N - 1 or _cell.y >= N - 1

## (2026-12-10, squeeze) The last column: on that side the hedge of the map's edge runs, so the pile
## never fitted there and _untangle shoved it at random - into the only way round the house, where
## nobody got through. There it stands by the house's other side wall.
func _woodpile(o: Vector3, east_x: float, west_x: float) -> void:
	var east := _cell.x < N - 1
	info["woodpiles"].append([_cell, _prop("woodpile", o + Vector3(east_x if east else west_x, 0, 3.2 if east else 3.55), PI / 2 if east else -PI / 2)])      # (3.55: behind the kennel / rabbit hutch in the corner)

static func _line_mat() -> ShaderMaterial:
	var lm := Game.color_mat(Color(0.6, 0.6, 0.5))
	lm.set_meta("snow", 0.3)
	return lm

func _road(o: Vector3, ew := false, cross := false, bridge := false) -> void:
	_ground(o, "grass")
	for dir in ([false, true] if cross else [ew]):
		box(_rp(o, Vector3(BLOCK / 2, 0.01, BLOCK / 2), dir), _rs(Vector3(3.5, 0.04, BLOCK), dir), Game.mat("dirt", 0.5), false)
	var gaps: Array = [] if cross else _drives.get(Vector2i(int(roundf(o.x / BLOCK)), int(roundf(o.z / BLOCK))), [])
	for gp in gaps:
		# a country petrol station: a gravel driveway from the dirt road over the verge to its forecourt
		var a0: float = gp[1]
		var a1: float = gp[2]
		box(_rp(o, Vector3(BLOCK / 2 + gp[0] * 3.875, 0.012, (a0 + a1) / 2), ew), _rs(Vector3(4.25, 0.04, a1 - a0), ew), Game.mat("dirt", 0.5), false)
	if not cross:
		for z in [2.0, 8.0]:
			if bridge or _in_gap(gaps, -1, z, 0.6):
				continue          # (no pole in the creek or in the driveway)
			_prop("pole", _rp(o, Vector3(BLOCK / 2 - 2.6, 0, z), ew), PI / 2 + (PI / 2 if ew else 0.0), false)
		if not _cross_done and rng.randf() < 0.6 and not bridge and not _in_gap(gaps, 1, BLOCK / 2 + 3.5, 1.2):
			_cross_done = true
			# (not by the stranded convoy: the lorries stand on the road and reach 3 m to the side)
			if site != "convoy":
				_cross_at = _rp(o, Vector3(BLOCK / 2 + 3.0, 0, BLOCK / 2 + 3.5), ew)
				_prop("cross", _cross_at, PI / 2 + (PI / 2 if ew else 0.0))
	info["waypoints"].append(o + Vector3(BLOCK / 2, 0, BLOCK / 2))

## Nothing much: open grass (snow, sand) - room to breathe, and nowhere to hide.
func _meadow(o: Vector3) -> void:
	if terrain == "desert":
		_dunes(o)
		return
	_ground(o, "grass")
	if terrain != "snow":
		_grass(o, rng.randi_range(250, 600), "grass", 0.5, 1.1)
	if rng.randf() < 0.25:
		_rock(_jit(o, 2.0), 0.6)
	if rng.randf() < 0.35:
		_bush(_jit(o, 2.0))
	if rng.randf() < 0.2:
		_tree(_jit(o, 3.0), ["tree_oak", "tree_oak2", "tree_birch"])
	info["waypoints"].append(o + Vector3(BLOCK / 2, 0, BLOCK / 2))

# ---- 0.50: the war has been here (after Ari's pictures) ------------------------------------------
## Burnt-out cars on the roads, craters, debris, dead trees, broken fences, abandoned supply dumps,
## masts and dishes - and around the ship, their violet growth. More of it the longer the war lasts.
const SCARS := {
	"farm": ["car_burnt", "crater", "debris", "dead_tree", "broken_fence", "broken_fence", "mil_crates", "crater"],
	"forest": ["crater", "dead_tree", "dead_tree", "debris", "mil_crates", "car_burnt"],
	"mountain": ["crater", "dead_tree", "mil_crates", "debris"],
	"town": ["rubble", "rubble", "car_burnt", "debris", "crater", "fallen_signal", "mil_crates", "barbed_fence"],
	"industrial": ["rubble", "car_burnt", "truck_wreck", "crater", "mil_crates", "barbed_fence", "debris"],
	"desert": ["humvee_wreck", "crater", "crater", "mil_crates", "barbed_fence", "dead_tree"],
	"polar": ["snowmobile_wreck", "crater", "mil_crates", "dead_tree"],
	"base": ["mil_crates", "crater", "barbed_fence"],
}
const ONE_OFF := {"farm": ["silo", "radio_tower"], "town": ["radio_tower"], "industrial": ["radio_tower", "radar_dish"],
	"desert": ["radar_dish", "radio_tower"], "polar": ["radar_dish", "radio_tower"], "mountain": ["radio_tower"], "forest": ["radio_tower"]}
## The silo stands by the farmstead (2026-12-09 Ari: „silo by určitě nestálo uprostřed pole"): in
## a plot right next to the barn (or a farmhouse), close to the shared edge - or nowhere.
func _farm_silo(grid: Array) -> int:
	var spots := []
	for pass_i in 2:
		for x in N:
			for z in range(2, N):
				if not grid[x][z] in ["meadow", "pasture", "field", "garden"]:
					continue
				for d in [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)]:
					var n: Vector2i = Vector2i(x, z) + d
					if n.x < 0 or n.y < 0 or n.x >= N or n.y >= N:
						continue
					var g := String(grid[n.x][n.y])
					if g == "barn" or (pass_i == 1 and g in ["house", "house2"]):
						spots.append([Vector2i(x, z), d])
		if not spots.is_empty():
			break
	if spots.is_empty():
		return 0
	# a meadow or a pasture first, a field only if there is nothing else
	var best := []
	for sp in spots:
		if grid[sp[0].x][sp[0].y] != "field":
			best.append(sp)
	if best.is_empty():
		best = spots
	var start := rng.randi() % best.size()
	var c := Vector2i(-1, -1)
	var d2 := Vector2i.ZERO
	var p := Vector3.ZERO
	for k in best.size():
		var pick: Array = best[(start + k) % best.size()]
		for slide in [0.0, -3.0, 3.0]:
			var cd: Vector2i = pick[1]
			var q: Vector3 = Vector3(pick[0].x * BLOCK + BLOCK / 2, 0, pick[0].y * BLOCK + BLOCK / 2) + Vector3(cd.x, 0, cd.y) * (BLOCK / 2 - 3.4) + Vector3(cd.y, 0, cd.x) * slide
			if _clear_of_props(q, 3.6):
				c = pick[0]
				d2 = cd
				p = q
				break
		if c.x >= 0:
			break
	if c.x < 0:
		return 0
	_prop("silo", p, rng.randf() * TAU)
	info["silo"] = [p, c, c + d2]
	grid[c.x][c.y] = "landmark"
	return 1

## Nothing already standing within r of p (a tractor parked off the barn's side door, a tree...).
func _clear_of_props(p: Vector3, r: float) -> bool:
	for n in _loose:
		if is_instance_valid(n) and Vector2((n as Node3D).position.x - p.x, (n as Node3D).position.z - p.z).length() < r + (1.6 if String((n as Node3D).get_meta("prop", "")) in ["tractor", "car_blue", "car_red", "car_beige", "truck_wreck", "car_burnt"] else 0.4):
			return false
	return true

func _war_scars(grid: Array, params: Dictionary) -> void:
	if biome == "base" and mtype == "base":
		return
	var late := clampf((float(params.get("day", 0.0)) - 15.0) / 90.0, 0.0, 1.0)
	if Game.cmd_arg("late", "") != "":
		late = float(Game.cmd_arg("late", "0"))
	var kinds: Array = SCARS.get(biome, SCARS["farm"])
	var evac: Vector3 = info["evac"]
	var placed := 0
	for x in N:
		for z in N:
			var g: String = grid[x][z]
			var o := Vector3(x * BLOCK, 0, z * BLOCK)
			if (o + Vector3(BLOCK / 2, 0, BLOCK / 2)).distance_to(evac) < 16.0:
				continue
			if g.begins_with("road") or g.begins_with("street"):
				# a wreck left on the road (not on a crossing)
				if not g.ends_with("_x") and rng.randf() < 0.18 + late * 0.25:
					var ew := g.ends_with("_ew")
					var wreck: String = ["car_burnt", "car_burnt", "truck_wreck" if biome != "polar" else "snowmobile_wreck"][rng.randi() % 3]
					if biome == "desert":
						wreck = "humvee_wreck"
					var lp := Vector3(BLOCK / 2 + rng.randf_range(-0.8, 0.8), 0, rng.randf_range(3.0, 9.0))
					var wyaw := (PI / 2 if ew else 0.0) + rng.randf_range(-0.5, 0.5)
					if _rp(o, lp, ew).distance_to(_cross_at) < 6.0 or _near_cross(_rp(o, lp, ew), 6.0):
						# (overlaptest: a lorry wreck across the wayside cross) - not on the cross's side
						lp.z = 2.5
						wyaw = (PI / 2 if ew else 0.0) + clampf(wyaw - (PI / 2 if ew else 0.0), -0.15, 0.15)
					var wp := _rp(o, lp, ew)
					var by_car := false
					for car in _cars:
						# (overlaptest: a burnt-out wreck rammed into a car parked in the street)
						if is_instance_valid(car) and Vector2((car as Node3D).position.x - wp.x, (car as Node3D).position.z - wp.z).length() < 5.5:
							by_car = true
							break
					if by_car:
						rng.randf()         # (the same draws as with the wreck: the rest of the map stays)
						continue
					_prop(wreck, wp, wyaw)
					if rng.randf() < 0.5:
						_smolder(_rp(o, lp + Vector3(0, 0.6, 0.6), ew))
					placed += 1
				continue
			if not g in ["field", "pasture", "meadow", "dunes", "rocks", "forest", "yard", "garden", "orchard", "icelake", "parking", "park"]:
				continue
			var n := 0
			var chance := 0.22 + late * 0.35
			while rng.randf() < chance and n < 2:
				var k: String = kinds[rng.randi() % kinds.size()]
				var p := _jit(o, 2.5)
				var kyaw := rng.randf() * TAU
				if g == "garden" and k in ["rubble", "debris"]:
					# (2026-12-10, squeeze: a 4 m heap across the allotment's beds, between the shed and
					# the hedge, shut the way through - there is no room for it here; the same draws)
					if k == "debris":
						rng.randf()
					n += 1
					chance *= 0.5
					continue
				_prop(k, p, kyaw, k != "crater")
				if k in ["car_burnt", "debris", "truck_wreck"] and rng.randf() < 0.35:
					_smolder(p + Vector3(0, 0.2, 0))
				n += 1
				placed += 1
				chance *= 0.5
	# a landmark or two: a silo, a mast, a tracking dish (once each, if there is room)
	for k in ONE_OFF.get(biome, []):
		if rng.randf() < 0.55:
			if k == "silo" and Game.cmd_arg("oldsilo", "") == "":
				placed += _farm_silo(grid)
				continue
			for t in 20:
				var x := rng.randi_range(0, N - 1)
				var z := rng.randi_range(2, N - 1)
				if grid[x][z] in ["field", "pasture", "meadow", "dunes", "rocks", "yard", "icelake"]:
					_prop(k, Vector3(x * BLOCK + BLOCK / 2, 0, z * BLOCK + BLOCK / 2), rng.randf() * TAU)
					grid[x][z] = "landmark"
					placed += 1
					break
	# a crashed ship leaks its fuel: violet veins in the ground close round the wreck and along the
	# furrow it dug on the way down (only at a crash - landed ships and terror sites stay clean)
	if mtype == "crash" and info["ufo"] != Vector3.ZERO:
		var u: Vector3 = info["ufo"]
		var big := us > 2                # the battleship / supply hull sits on a 28 m scorch, no furrow
		var ur: float = 28.0 if big else {"scout": 5.0, "raider": 7.0, "harvester": 10.0}.get(ufo_kind, 6.0)
		var door: Vector3 = info.get("ufo_door", Vector3.ZERO)
		var door_a := atan2(door.x - u.x, door.z - u.z) if door != Vector3.ZERO else INF
		for i in 3 + int(late * 2):
			var a := rng.randf() * TAU
			if door_a != INF and absf(wrapf(a - door_a, -PI, PI)) < 0.5:
				a += PI * 0.4            # not over the ramp
			var p := u + Vector3(sin(a), 0, cos(a)) * rng.randf_range(ur + 0.5, ur + 3.0)
			if p.distance_to(evac) > 14.0:
				_prop("alien_veins", p, rng.randf() * TAU, false)
		# the furrow runs from the wreck towards +z (see _ufo), torn plates in it
		var fz := ur + 1.5
		while not big and fz < 17.5:
			var p := u + Vector3(rng.randf_range(-1.2, 1.2), 0, fz)
			if p.distance_to(evac) > 14.0:
				_prop("alien_veins", p, rng.randf() * TAU, false)
			fz += rng.randf_range(3.5, 5.0)
	if Game.autotest() != "": print("[MAP] war scars %d (late %.2f)" % [placed, late])

## Something still smoulders there: low flames, a flickering orange light, a crackle.
func _smolder(fp: Vector3) -> void:
	var fire := OmniLight3D.new()
	fire.light_color = Color(1.0, 0.45, 0.12)
	fire.light_energy = 1.6
	fire.omni_range = 5.0
	fire.set_meta("flicker", true)
	root.add_child(fire)
	fire.position = fp + Vector3(0, 0.6, 0)
	info["lights"].append(fire)
	_flame_fx(fp, 20)
	info["sounds"].append({"name": "fire", "pos": fp, "db": -18.0})

## Flames (the light and the sound are separate).
func _flame_fx(fp: Vector3, amount := 20) -> Node3D:
	var fl := CPUParticles3D.new()
	fl.amount = amount
	fl.lifetime = 0.9
	fl.direction = Vector3.UP
	fl.spread = 15.0
	fl.initial_velocity_min = 0.6
	fl.initial_velocity_max = 1.4
	fl.gravity = Vector3(0, 0.5, 0)
	fl.scale_amount_min = 0.6
	fl.scale_amount_max = 1.2
	var fq := QuadMesh.new()
	fq.size = Vector2(0.3, 0.4)
	var fmat := StandardMaterial3D.new()
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.albedo_color = Color(1.0, 0.55, 0.15, 0.8)
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	fq.material = fmat
	fl.mesh = fq
	root.add_child(fl)
	fl.position = fp
	return fl

## Room around the Kondor: bare ground and a little grass, nothing to fly into.
func _open(o: Vector3) -> void:
	_ground(o, "concrete" if biome in ["industrial", "base"] else "grass")
	if terrain == "temperate" and not biome in ["industrial", "base"]:
		_grass(o, 250, "grass", 0.4, 0.8)
	info["waypoints"].append(o + Vector3(BLOCK / 2, 0, BLOCK / 2))

## Desert: sand in long low dunes, a few stones, dry tufts, sometimes a bleached wreck.
func _dunes(o: Vector3) -> void:
	_ground(o, "sand")
	for i in rng.randi_range(2, 4):
		var p := _jit(o, 2.0)
		var d := _prop("dune", p, rng.randf() * PI, false)
		var k := rng.randf_range(0.7, 1.3)
		d.scale = Vector3(k, 1.0, rng.randf_range(0.8, 1.2))
	for i in rng.randi_range(1, 3):
		_rock(_jit(o, 1.0), rng.randf_range(0.3, 0.9))
	if rng.randf() < 0.4:
		_prop("dead_tree", _jit(o, 2.0), rng.randf() * TAU, false)
	if rng.randf() < 0.15:
		_prop(["car_beige", "car_red"][rng.randi() % 2], _jit(o, 3.0), rng.randf() * TAU)
	_grass(o, 160, "dry", 0.3, 0.7)
	info["waypoints"].append(o + Vector3(BLOCK / 2, 0, BLOCK / 2))

## The farmer's pickup: engine dead, headlights still on, driver's door open,
## the radio hissing to nobody.
## Walls with openings: segments along an axis; gaps are [from, to] in metres.
## Gaps are [from, to] (a doorway) or [from, to, sill] (a window: wall below the sill).
## Returns the wall pieces (each can be broken - see _breakable).
func _wall(start: Vector3, length: float, along_x: bool, h: float, material: Material, gaps := [], kind := "") -> Array:
	var out := []
	# doorways at least 1.5 m: narrower ones close up in the navigation mesh (aliens and
	# the people you rescue could not get through)
	var g2 := []
	for g in gaps:
		var gg: Array = g.duplicate()
		if gg.size() == 2 and gg[1] - gg[0] < 1.5:
			var mid0: float = (gg[0] + gg[1]) / 2.0
			gg[0] = clampf(mid0 - 0.75, 0.3, length - 1.8)
			gg[1] = gg[0] + 1.5
		g2.append(gg)
	gaps = g2
	gaps.sort_custom(func(x, y): return x[0] < y[0])
	var cuts := [0.0]
	for g in gaps:
		cuts.append(g[0]); cuts.append(g[1])
	cuts.append(length)
	var along := Vector3(1, 0, 0) if along_x else Vector3(0, 0, 1)
	var at := func(u: float, y: float) -> Vector3: return start + along * u + Vector3(0, y, 0)
	var sz := func(u: float, y: float, t: float) -> Vector3: return Vector3(u, y, t) if along_x else Vector3(t, y, u)
	var left_of := {}       # gap start -> the wall piece that ends there
	var right_of := {}      # gap end -> the piece that starts there
	for i in range(0, cuts.size(), 2):
		var a: float = cuts[i]
		var b: float = cuts[i + 1]
		if b - a < 0.05:
			continue
		# breakable walls come in pieces about 2 m wide: a blast makes a hole, not a missing wall
		var pieces := maxi(1, ceili((b - a) / 2.2)) if kind != "" else 1
		var pw := (b - a) / pieces
		for k in pieces:
			var mid := a + pw * (k + 0.5)
			var piece := box(at.call(mid, h / 2), sz.call(pw, h, 0.25), material)
			out.append(piece)
			if k == pieces - 1:
				left_of[snappedf(b, 0.001)] = piece
			if k == 0:
				right_of[snappedf(a, 0.001)] = piece
	# doors in the doorways of houses (the mission hangs them after the paths are baked)
	if kind != "":
		for g in gaps:
			if g.size() == 2 and g[1] - g[0] <= 1.65 and rng.randf() < 0.8:
				var md: float = (g[0] + g[1]) / 2.0
				var dc: Vector3 = start + (Vector3(md, 0, 0) if along_x else Vector3(0, 0, md))
				var lim := float(info.get("size", BLOCK * N))
				if minf(minf(dc.x, dc.z), minf(lim - dc.x, lim - dc.z)) < 1.8:
					continue    # a door onto the map's edge would only open into the fence
				info["doors"].append({"c": start + (Vector3(md, 0, 0) if along_x else Vector3(0, 0, md)), "along_x": along_x,
					"w": float(g[1] - g[0]), "h": minf(2.15, h - 0.05), "open": rng.randf() < 0.3})
	# glass in the windows of houses: sight goes through, a shot or a stone breaks it
	var panes := {}
	if kind != "":
		for g in gaps:
			if g.size() > 2:
				var mg: float = (g[0] + g[1]) / 2.0
				var gw2: float = g[1] - g[0]
				var top := minf(2.0, h - 0.05)
				var gp := start + (Vector3(mg, (g[2] + top) / 2.0, 0) if along_x else Vector3(0, (g[2] + top) / 2.0, mg))
				if rng.randf() < 0.85:
					var pane := box(gp, Vector3(gw2, top - g[2], 0.04) if along_x else Vector3(0.04, top - g[2], gw2), _glass_mat())
					pane.collision_layer = 128
					_breakable(pane, "glass")
					panes[snappedf(float(g[0]), 0.001)] = pane
	# windows: firing positions for the aliens (both sides), and cover beside them
	for g in gaps:
		if g.size() > 2 and g[1] - g[0] >= 0.7:
			var midw: float = (g[0] + g[1]) / 2.0
			var cw := start + (Vector3(midw, 0, 0) if along_x else Vector3(0, 0, midw))
			var nrm := Vector3(0, 0, 1) if along_x else Vector3(1, 0, 0)
			var alongv := Vector3(1, 0, 0) if along_x else Vector3(0, 0, 1)
			info["windows"].append({"c": cw, "n": nrm, "sill": float(g[2]), "w": float(g[1] - g[0])})
			var off: float = (g[1] - g[0]) / 2.0 + 0.55
			for sd in [-1.0, 1.0]:
				_cover(cw + nrm * 0.55 * sd + alongv * off)
				_cover(cw + nrm * 0.55 * sd - alongv * off)
	# lintels above door/window gaps, sills below windows
	var lintel_of := {}
	var sill_of := {}
	for g in gaps:
		var mid2: float = (g[0] + g[1]) / 2.0
		var w: float = g[1] - g[0]
		var sill: float = g[2] if g.size() > 2 else 0.0
		var top := 2.0 if sill > 0.0 else 2.2
		if h > top + 0.05:
			var pos2 := start + (Vector3(mid2, (top + h) / 2, 0) if along_x else Vector3(0, (top + h) / 2, mid2))
			var ln := box(pos2, Vector3(w, h - top, 0.25) if along_x else Vector3(0.25, h - top, w), material)
			out.append(ln)
			lintel_of[snappedf(float(g[0]), 0.001)] = ln
		if sill > 0.0:
			var pos3 := start + (Vector3(mid2, sill / 2, 0) if along_x else Vector3(0, sill / 2, mid2))
			var sn := box(pos3, Vector3(w, sill, 0.25) if along_x else Vector3(0.25, sill, w), material)
			out.append(sn)
			sill_of[snappedf(float(g[0]), 0.001)] = sn
	if kind != "":
		for b in out:
			_breakable(b, kind)
	# 0.55: frames round the windows and doors, a ledge under each window, the window cross, and a
	# plinth along the foot of house walls (decoration: it does not stop anything)
	if kind != "" and h >= 2.0:
		var white := kind == "brick" or String(material.get_meta("tex", "")) == "barn"
		var frame_m: Material = Game.color_mat(Color(0.84, 0.83, 0.78)) if white else (Game.color_mat(Color(0.28, 0.19, 0.12)) if kind == "wood" else Game.color_mat(Color(0.36, 0.38, 0.41), false, 0.4, 0.6))
		var fw := 0.08
		var dep := 0.31
		for g in gaps:
			var g0: float = g[0]
			var g1: float = g[1]
			var k0 := snappedf(g0, 0.001)
			var lp = left_of.get(k0, null)
			var rp = right_of.get(snappedf(g1, 0.001), null)
			var lt = lintel_of.get(k0, null)
			if g.size() > 2:
				var s0: float = g[2]
				var t0 := minf(2.0, h - 0.05)
				var hh := t0 - s0
				_deco(box(at.call(g0 + fw / 2 - 0.005, s0 + hh / 2), sz.call(fw, hh, dep), frame_m, false), [lp])
				_deco(box(at.call(g1 - fw / 2 + 0.005, s0 + hh / 2), sz.call(fw, hh, dep), frame_m, false), [rp])
				_deco(box(at.call((g0 + g1) / 2, t0 - fw / 2 + 0.005), sz.call(g1 - g0 - 2 * fw + 0.02, fw, dep - 0.01), frame_m, false), [lt])
				# the ledge: a little wider than the window, sticking out on both sides
				_deco(box(at.call((g0 + g1) / 2, s0 + 0.02), sz.call(g1 - g0 + 0.16, 0.05, 0.43), frame_m, false), [sill_of.get(k0, null)])
				# the cross in the glass (it goes when the pane breaks)
				var pane = panes.get(k0, null)
				if pane != null and g1 - g0 >= 0.75:
					_deco(box(at.call((g0 + g1) / 2, s0 + hh / 2), sz.call(0.045, hh - 0.04, 0.06), frame_m, false), [pane])
					_deco(box(at.call((g0 + g1) / 2, s0 + hh * 0.62), sz.call(g1 - g0 - 2 * fw + 0.02, 0.045, 0.055), frame_m, false), [pane])
			else:
				var t1 := minf(2.2, h - 0.05)
				# the door frame round the opening, on the wall (not in the way of the door)
				_deco(box(at.call(g0 - fw / 2 + 0.005, t1 / 2), sz.call(fw, t1, 0.32), frame_m, false), [lp])
				_deco(box(at.call(g1 + fw / 2 - 0.005, t1 / 2), sz.call(fw, t1, 0.32), frame_m, false), [rp])
				if h > t1 + fw:
					_deco(box(at.call((g0 + g1) / 2, t1 + fw / 2 - 0.005), sz.call(g1 - g0 + 2 * fw - 0.01, fw, 0.30), frame_m, false), [lt])
		if kind == "brick":
			# the plinth: in runs between the doors (it stays when the wall above it breaks: a foundation)
			var pm := Game.color_mat(Color(0.4, 0.38, 0.35))     # (inside the same band reads as a skirting)
			var ph := 0.36 if along_x else 0.35
			var pd := 0.31 if along_x else 0.33
			var ext := 0.16 if along_x else 0.15
			var runs := [[0.0, length]]
			for g in gaps:
				if g.size() == 2:
					var nr := []
					for r in runs:
						if g[1] <= r[0] or g[0] >= r[1]:
							nr.append(r)
						else:
							if g[0] > r[0]: nr.append([r[0], g[0] - 0.01])
							if g[1] < r[1]: nr.append([g[1] + 0.01, r[1]])
					runs = nr
			for r in runs:
				var ra: float = r[0] - (ext if r[0] <= 0.001 else 0.0)
				var rb: float = r[1] + (ext if r[1] >= length - 0.001 else 0.0)
				if rb - ra > 0.1:
					box(at.call((ra + rb) / 2, ph / 2 + 0.006), sz.call(rb - ra, ph, pd), pm, false)
	return out

## 0.55: the outside of a box-shaped building (c the corner, w x d, walls h high): boards on the
## corners, a band where the walls meet the roof, and per style a little more (decoration only).
func _exterior(c: Vector3, w: float, d: float, h: float, style: String, front_gaps := [], back_gaps := []) -> void:
	var trim: Material
	match style:
		"barn", "hut": trim = Game.color_mat(Color(0.86, 0.85, 0.8))
		"metal": trim = Game.color_mat(Color(0.3, 0.32, 0.34), false, 0.5, 0.5)
		_: trim = Game.color_mat(Color(0.55, 0.55, 0.52))
	# corner boards (a little thicker than the walls: no faces in the same plane)
	for cx in [0.0, w]:
		for cz in [0.0, d]:
			box(c + Vector3(cx, (h - 0.012) / 2 + 0.006, cz), Vector3(0.36, h - 0.024, 0.37), trim, false)
	# the band under the roof
	box(c + Vector3(w / 2, h - 0.128, 0), Vector3(w + 0.02, 0.24, 0.34), trim, false)
	box(c + Vector3(w / 2, h - 0.128, d), Vector3(w + 0.02, 0.24, 0.34), trim, false)
	box(c + Vector3(0, h - 0.138, d / 2), Vector3(0.35, 0.22, d + 0.02), trim, false)
	box(c + Vector3(w, h - 0.138, d / 2), Vector3(0.35, 0.22, d + 0.02), trim, false)
	match style:
		"metal":
			# downpipes at the front corners, a dark kick plate along the foot
			for cx in [0.35, w - 0.35]:
				cyl(c + Vector3(cx, h / 2, -0.24), 0.06, 0.06, h, trim, false, 6)
				box(c + Vector3(cx, 0.12, -0.36), Vector3(0.14, 0.08, 0.3), trim, false)
			box(c + Vector3(w / 2, 0.2, 0), Vector3(w - 0.4, 0.4, 0.3), Game.mat("concrete", 1.0), false)
			box(c + Vector3(w / 2, 0.2, d), Vector3(w - 0.4, 0.4, 0.3), Game.mat("concrete", 1.0), false)
			box(c + Vector3(0, 0.19, d / 2), Vector3(0.31, 0.38, d - 0.4), Game.mat("concrete", 1.0), false)
			box(c + Vector3(w, 0.19, d / 2), Vector3(0.31, 0.38, d - 0.4), Game.mat("concrete", 1.0), false)
		"barn":
			# a white band halfway up, like the boards of an old barn - broken off at the doorways
			# (it used to run straight across them as a white plank over the door)
			for side in [[0.0, front_gaps], [d, back_gaps]]:
				var cuts := [0.2]
				for g in side[1]:
					cuts.append(float(g[0])); cuts.append(float(g[1]))
				cuts.append(w - 0.2)
				for i in range(0, cuts.size(), 2):
					if cuts[i + 1] - cuts[i] > 0.05:
						box(c + Vector3((cuts[i] + cuts[i + 1]) / 2, 1.2, side[0]), Vector3(cuts[i + 1] - cuts[i], 0.12, 0.3), trim, false)

static var _glass: StandardMaterial3D
func _glass_mat() -> Material:
	if _glass == null:
		_glass = StandardMaterial3D.new()
		_glass.albedo_color = Color(0.55, 0.7, 0.8, 0.22)
		_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glass.roughness = 0.05
		_glass.metallic_specular = 0.9
		_glass.set_meta("spec", ["glass"])
	return _glass

## Something that shots or blasts can break (see Mission.hit_breakable). The map is the same
## on every machine, so the index is the same too.
const BREAK_HP := {"wood": 70.0, "glass": 5.0, "brick": 140.0, "metal": 190.0, "crate": 45.0}
func _breakable(n: Node3D, kind: String) -> void:
	if not n is StaticBody3D:
		return
	n.set_meta("break", info["breakables"].size())
	n.set_meta("break_kind", kind)
	n.set_meta("hp", BREAK_HP.get(kind, 100.0))
	info["breakables"].append(n)

## A walkable slope (invisible) from @a a (bottom) to @a b (top), @a width wide.
func _ramp(a: Vector3, b: Vector3, width: float) -> void:
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	var d := b - a
	sh.size = Vector3(width, 0.12, d.length())
	cs.shape = sh
	sb.add_child(cs)
	root.add_child(sb)
	sb.position = (a + b) / 2 - Vector3(0, 0.06, 0)
	sb.look_at_from_position(sb.position, sb.position + d, Vector3.UP)
	_under_ramp(sb, sh.size)

## 2026-11-13 (Ari: interiéry domů): schody jsou jen vidět a chodí se po tenké rampě - pod vyšším
## koncem schodů se dalo vejít do schodů zboku (hlava se vešla pod rampu) a stát v nich. Pod rampou
## jsou teď pevné kvádry po 0,3 m, jejich vršek je 0,2 m pod povrchem rampy (chůze nahoru se nemění).
## Volá se i pro rampy z uložených dílků (MapPieces "solid"); tile editor je při ukládání vynechá.
func _under_ramp(sb: Node3D, size: Vector3) -> void:
	var bz := sb.global_transform.basis.z.normalized() if sb.is_inside_tree() else sb.transform.basis.z.normalized()
	var ctr := sb.global_position if sb.is_inside_tree() else sb.position
	var e0 := ctr + bz * size.z / 2.0
	var e1 := ctr - bz * size.z / 2.0
	var lo := e0 if e0.y < e1.y else e1
	var hi := e1 if e0.y < e1.y else e0
	var rise := hi.y - lo.y
	var flat := Vector3(hi.x - lo.x, 0, hi.z - lo.z)
	if rise < 1.0 or flat.length() < 0.5:
		return
	var yaw := atan2(flat.x, flat.z)
	var n := ceili(flat.length() / 0.3)
	var floor_y := lo.y - 0.04
	for k in n:
		var t0 := float(k) / n
		var top := lo.y + 0.06 + rise * t0 - 0.2       # the ramp's surface at the low edge of the slice, less a margin
		if top - floor_y < 0.45:
			continue                                  # (low down the slope stops you anyway)
		var mid := lo + flat * ((k + 0.5) / n)
		var fb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(size.x, top - floor_y, flat.length() / n)
		cs.shape = bs
		fb.add_child(cs)
		fb.set_meta("under_ramp", true)
		root.add_child(fb)
		fb.position = Vector3(mid.x, (floor_y + top) / 2.0, mid.z)
		fb.rotation.y = yaw
	# (2026-12-10: a Bijec stood 8 s by the stairs in a house) the bake steps over half a metre, so the
	# paths climbed onto the flight from its side, where it is too high for anybody. A thin strip along
	# both sides of the lower part keeps them off: one goes up from the foot of the stairs.
	if NavOutline.old():
		return
	var dir := flat.normalized()
	var across := Vector3(dir.z, 0, -dir.x)
	var d0 := flat.length() * clampf(0.28 / rise, 0.0, 1.0)
	var d1 := flat.length() * clampf(1.2 / rise, 0.0, 1.0)
	for sd in [-1.0, 1.0]:
		var ob := NavigationObstacle3D.new()
		ob.name = "Outline"
		ob.avoidance_enabled = false
		ob.affect_navigation_mesh = true
		ob.carve_navigation_mesh = true
		ob.height = 1.8
		var in_: Vector3 = across * sd * (size.x / 2.0 - 0.08)
		var out_: Vector3 = across * sd * (size.x / 2.0 + 0.24)
		var ring := PackedVector3Array([dir * d0 + in_, dir * d1 + in_, dir * d1 + out_, dir * d0 + out_])
		if sd < 0.0:
			ring.reverse()
		ob.vertices = ring
		ob.set_meta("under_ramp", true)
		root.add_child(ob)
		ob.position = Vector3(lo.x, floor_y - 0.1, lo.z)

## 0.72.5 (Ari: „když vylezu na střechu, začne to hrozně padat v FPS“): the roof used to collide
## with its whole mesh - 8 000 triangles of overlapping tiles. A merc standing on it touched dozens
## of tiles at once and every physics step of every merc up there cost milliseconds (it spiralled
## into 100-200 ms frames). Now the tiles are two smooth slabs lying on top of them (worked out from
## the tile vertices, so any roof model fits), plus the gable ends and the chimney: ~60 triangles,
## the same surface to stand on and to stop bullets. (--oldroofcol=1 = the old trimesh)
func _roof_shell(mi: MeshInstance3D) -> void:
	var m := mi.mesh
	if m == null:
		return
	var tiles := PackedVector3Array()
	var chim := AABB()
	var has_chim := false
	var gable := AABB()
	var has_gable := false
	for si in m.get_surface_count():
		var mat := m.surface_get_material(si)
		var nm := mat.resource_name if mat else ""
		var v: PackedVector3Array = m.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
		if v.is_empty():
			continue
		if nm.begins_with("VRoofTile") or nm == "VDarkWood":
			tiles.append_array(v)
		elif nm in ["VBrick", "VStoneDark", "VStone"]:
			for p in v:
				if not has_chim:
					chim = AABB(p, Vector3.ZERO)
					has_chim = true
				chim = chim.expand(p)
		elif nm == "VPlaster":
			for p in v:
				if not has_gable:
					gable = AABB(p, Vector3.ZERO)
					has_gable = true
				gable = gable.expand(p)
	if tiles.size() < 8:
		mi.create_trimesh_collision()       # some other roof: as before
		return
	var x0 := INF
	var x1 := -INF
	var zmax := 0.0
	for p in tiles:
		x0 = minf(x0, p.x)
		x1 = maxf(x1, p.x)
		zmax = maxf(zmax, absf(p.z))
	var faces := PackedVector3Array()
	const TH := 0.16
	for side in [-1.0, 1.0]:
		# the slope: through the highest tile point near the eave and near the ridge, lifted so no
		# tile sticks out over it
		# (the ridge caps along the top are left out: a bump the feet step over)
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
		var top_r := Vector3(0, c, 0)
		var top_e := Vector3(0, c + k * zmax, side * zmax)
		var dn := Vector3(0, -TH, 0)
		_box_faces(faces, [
			Vector3(x0, top_r.y, 0), Vector3(x1, top_r.y, 0), Vector3(x1, top_e.y, top_e.z), Vector3(x0, top_e.y, top_e.z),
			Vector3(x0, top_r.y, 0) + dn, Vector3(x1, top_r.y, 0) + dn, Vector3(x1, top_e.y, top_e.z) + dn, Vector3(x0, top_e.y, top_e.z) + dn])
	if has_gable:
		# the gable ends: plaster triangles over the end walls
		var gz := gable.size.z / 2.0
		var gy0 := gable.position.y
		var gy1 := gable.end.y
		var gc := gable.get_center().z
		for gx in [gable.position.x, gable.end.x]:
			var inner: float = gx + (0.2 if gx < gable.get_center().x else -0.2)
			var a := Vector3(gx, gy0, gc - gz)
			var b := Vector3(gx, gy0, gc + gz)
			var t := Vector3(gx, gy1, gc)
			var a2 := Vector3(inner, gy0, gc - gz)
			var b2 := Vector3(inner, gy0, gc + gz)
			var t2 := Vector3(inner, gy1, gc)
			faces.append_array([a, b, t, a2, t2, b2, a, a2, b2, a, b2, b, a, t, t2, a, t2, a2, b, b2, t2, b, t2, t])
	if has_chim:
		var q := chim.position
		var e := chim.end
		_box_faces(faces, [Vector3(q.x, e.y, q.z), Vector3(e.x, e.y, q.z), Vector3(e.x, e.y, e.z), Vector3(q.x, e.y, e.z),
			Vector3(q.x, q.y, q.z), Vector3(e.x, q.y, q.z), Vector3(e.x, q.y, e.z), Vector3(q.x, q.y, e.z)])
	var sh := ConcavePolygonShape3D.new()
	sh.backface_collision = true
	sh.set_faces(faces)
	var sb := StaticBody3D.new()
	sb.name = String(mi.name) + "_col"
	var cs := CollisionShape3D.new()
	cs.shape = sh
	sb.add_child(cs)
	mi.add_child(sb)

## A closed box from 8 corners: 0-3 the top (in order round), 4-7 the bottom under them.
static func _box_faces(f: PackedVector3Array, c: Array) -> void:
	for q in [[0, 1, 2, 3], [7, 6, 5, 4], [0, 4, 5, 1], [1, 5, 6, 2], [2, 6, 7, 3], [3, 7, 4, 0]]:
		f.append_array([c[q[0]], c[q[1]], c[q[2]], c[q[0]], c[q[2]], c[q[3]]])

## The village roof model carries a flat collision slab (the "-colonly" body "Roof", half a metre
## over its base) - fine over a ceiling, but under it nothing can stand: a loft right under the roof
## (the cabin) loses it. The tiles keep their own collision (the trimesh "*_col").
func _roof_no_slab(rf: Node) -> void:
	for sb in rf.find_children("*", "StaticBody3D", true, false):
		if not String(sb.name).ends_with("_col"):       # (the "-colonly" import, not the tiles' trimesh)
			sb.free()
	rf.set_meta("noslab", true)

## Stairs: wooden steps you see and a slope you walk on.
func _stairs(a: Vector3, b: Vector3, width: float, mat: Material) -> void:
	_ramp(a, b, width)
	var d := b - a
	# the navigation mesh does not always take a steep narrow ramp: a link from the foot
	# to the top tells the aliens the way up (they still walk the ramp physically)
	var flat0 := Vector3(d.x, 0, d.z).normalized()
	var link := NavigationLink3D.new()
	link.bidirectional = true
	link.start_position = a - flat0 * 0.7 + Vector3(0, 0.05, 0)
	link.end_position = b + flat0 * 0.7 + Vector3(0, 0.05, 0)
	root.add_child(link)
	var steps := maxi(4, int(round(d.y / 0.2)))
	var flat := Vector3(d.x, 0, d.z)
	var yaw := atan2(flat.x, flat.z)
	_stairs_on = true      # (the steps are only seen: you walk the ramp)
	for i in steps:
		var k := (i + 0.5) / steps
		var p := a + Vector3(flat.x * k, 0, flat.z * k)
		var top := d.y * (i + 1) / steps
		var st := box(p + Vector3(0, top / 2, 0), Vector3(width, top, flat.length() / steps + 0.02), mat, false, yaw)
		if st:
			st.set_meta("stair_step", true)     # (0.72.13) seen only - the leak test leaves them out
	_stairs_on = false

func _house(o: Vector3) -> void:
	_ground(o, "grass")
	var c := o + Vector3(2, 0, 3)
	var w := 8.0
	var d := 6.0
	var h := 3.0
	var m := Game.mat("plaster")
	box(c + Vector3(w / 2, 0.05, d / 2), Vector3(w, 0.1, d), Game.mat("planks", 0.5), false)
	_wall(c, w, true, h, m, [[3.0, 4.2], [0.9, 1.9, 0.9], [6.1, 7.1, 0.9]], "brick")
	_wall(c + Vector3(0, 0, d), w, true, h, m, [[1.5, 2.7], [5.5, 6.5, 0.9], [3.6, 4.6, 0.9]], "brick")
	_wall(c, d, false, h, m, [[2.5, 3.5]], "brick")
	_wall(c + Vector3(w, 0, 0), d, false, h, m, [[3.5, 4.5, 0.9]], "brick")
	_wall(c + Vector3(4.6, 0, 0), d, false, h, Game.mat("wallpaper", 1.0), [[2.0, 3.2]], "wood")
	box(c + Vector3(w / 2, h + 0.05, d / 2), Vector3(w, 0.1, d), Game.mat("planks", 0.5), false)    # ceiling
	_prop("house_roof", c + Vector3(w / 2, h, d / 2), 0.0, false)
	# the living room: sofa, the TV still on, a bookshelf, a rug; the kitchen across the wall
	_rug(c + Vector3(6.3, 0, 3.0), Vector2(2.4, 1.8), Color(0.5, 0.15, 0.12))
	box(c + Vector3(6.3, 0.25, 3.0), Vector3(1.0, 0.5, 0.6), Game.mat("planks", 1.0), false)
	_sofa(c + Vector3(6.3, 0.1, 4.9), 0.0, Color(0.55, 0.3, 0.35))
	_tv_unit(c + Vector3(6.3, 0.1, 0.45), PI)
	_bookshelf(c + Vector3(7.6, 0.1, 2.2), PI / 2)
	_kitchen(c + Vector3(0.45, 0.1, 4.4), false, 1.2)
	# the yard: a well, firewood, washing on the line or the hen house
	var well_yaw := rng.randf() * TAU
	if biome not in ["town", "industrial", "base"]:          # (0.72.3) a well only in the country, not in a town street
		_prop("well", o + Vector3(1.0, 0, 10.9), well_yaw)
	if _woodpile_ok():
		_woodpile(o, 11.45, 0.85)     # (0.70: off the middle - it is solid now and stood in the next house's side door; 0.72.1 a bit further, its loose logs reached the door; 2026-11-26 the chopping block and chips reached into the wall, so the map shifted it - sometimes into the house)
	# (0.72.3: hens only in the country - no hen house in a town or an army base)
	if rng.randf() < 0.5 or biome in ["town", "industrial", "base"]:
		_prop("laundry", o + Vector3(6.5, 0, 10.9), 0.0, false)
	else:
		_prop("coop", o + Vector3(6.5, 0, 10.8), PI)
	# the kitchen: table knocked over, a chair in the doorway, the lamp still on
	var tipped := Node3D.new()
	root.add_child(tipped)
	tipped.position = c + Vector3(2.0, 0.6, 2.6)
	tipped.rotation = Vector3(PI / 2, 0.4, 0)
	_into = tipped
	_table(Vector3.ZERO, Vector2(1.6, 1.0))
	var fallen := Node3D.new()
	root.add_child(fallen)
	fallen.position = c + Vector3(2.2, 0.31, 1.3)     # (2026-11-30: it lay in the front door x 3.0-4.2 and blocked it; now beside the table)
	fallen.rotation = Vector3(1.5, 0.7, 0)
	_into = fallen
	_no_collide = true
	_house_chair(Vector3.ZERO)
	_no_collide = false
	_into = null
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.78, 0.5)
	lamp.light_energy = 1.1
	lamp.omni_range = 5.5
	lamp.shadow_enabled = true
	root.add_child(lamp)
	lamp.position = c + Vector3(2.0, 2.5, 3.0)
	lamp.set_meta("base", 1.1)
	info["elec_lights"].append(lamp)
	var bulb := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.08; sm.height = 0.16
	bulb.mesh = sm
	bulb.material_override = Game.color_mat(Color(1.0, 0.85, 0.6), true)
	root.add_child(bulb)
	bulb.position = lamp.position
	lamp.set_meta("lens", bulb)
	info["house"] = c + Vector3(3.6, 0, -1.5)
	# outside: an empty kennel and a snapped chain
	var k := c + Vector3(-1.2, 0, -1.6)
	box(k + Vector3(0, 0.45, 0), Vector3(0.9, 0.9, 1.1), Game.mat("planks", 1.0))
	box(k + Vector3(0, 0.93, 0.05), Vector3(1.1, 0.06, 1.3), Game.mat("roof", 1.0), false)
	box(k + Vector3(0, 0.25, -0.56), Vector3(0.4, 0.5, 0.02), Game.color_mat(Color(0.02, 0.02, 0.02)), false)
	box(k + Vector3(0.3, 0.03, -1.1), Vector3(0.04, 0.04, 0.9), Game.color_mat(Color(0.4, 0.4, 0.42)), false, 0.3)
	_cover(c + Vector3(3.6, 0, -1.0)); _cover(c + Vector3(1.0, 0, 1.0)); _cover(c + Vector3(6.5, 0, 4.5))
	info["waypoints"].append(c + Vector3(2, 0, 3))
	info["waypoints"].append(c + Vector3(6, 0, 1.5))
	info["vip_spots"].append(c + Vector3(5.4, 0.3, 3.9))      # by the sofa, not in it
	if _front.has(_cell):
		_footpath(o, PATH_PTS["house"][_front[_cell]])

## The village green: the chapel, a lamp, the bus stop, a cross.
func _chapel(o: Vector3) -> void:
	_ground(o, "grass")
	_grass(o, 500)
	_prop("chapel", o + Vector3(BLOCK / 2, 0, BLOCK / 2 + 1.0), 0.0)
	_prop("cross", o + Vector3(2.0, 0, 2.5), 0.3)
	var lp := o + Vector3(BLOCK - 2.0, 0, 2.0)
	cyl(lp + Vector3(0, 2.0, 0), 0.06, 0.08, 4.0, Game.color_mat(Color(0.15, 0.16, 0.17)), true, 6)
	var lens := box(lp + Vector3(0, 4.0, 0), Vector3(0.4, 0.1, 0.25), Game.color_mat(Color(1.0, 0.85, 0.55), true), false)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.75, 0.45)
	l.light_energy = 1.4
	l.omni_range = 9.0
	root.add_child(l)
	l.position = lp + Vector3(0, 3.8, 0)
	l.set_meta("base", 1.4)
	l.set_meta("lens", lens)
	info["elec_lights"].append(l)
	# the bell rings by itself now and then
	info["sounds"].append({"name": "creak", "pos": o + Vector3(BLOCK / 2, 5.0, BLOCK / 2), "db": -16.0})
	info["waypoints"].append(o + Vector3(BLOCK / 2, 0, 2.0))

func _barn(o: Vector3) -> void:
	_ground(o, "dirt")
	var c := o + Vector3(1, 0, 2)
	var w := 10.0
	var d := 8.0
	var h := 4.5
	var m := Game.mat("barn")
	_wall(c, w, true, h, m, [[3.5, 6.5]], "wood")
	_wall(c + Vector3(0, 0, d), w, true, h, m, [[4.0, 5.2]], "wood")
	_wall(c, d, false, h, m, [], "wood")
	_wall(c + Vector3(w, 0, 0), d, false, h, m, [[3.0, 4.2]], "wood")
	var bceil := box(c + Vector3(w / 2, h + 0.05, d / 2), Vector3(w, 0.1, d), Game.mat("planks", 0.5), false)
	_exterior(c, w, d, h, "barn", [[3.5, 6.5]], [[3.85, 5.35]])    # the back door widens to 1.5 m in _wall
	# the two halves of the big sliding door, pushed open along the front wall: red boards in a
	# white frame with the cross brace
	for side in [-1.0, 1.0]:
		var dx := 3.5 - 0.8 if side < 0 else 6.5 + 0.8
		var dp := c + Vector3(dx, 0, -0.24)
		box(dp + Vector3(0, 1.75, 0), Vector3(1.5, 3.5, 0.1), m, false)
		for fy in [0.07, 3.43]:
			box(dp + Vector3(0, fy, -0.02), Vector3(1.48, 0.12, 0.12), Game.color_mat(Color(0.86, 0.85, 0.8)), false)
		for fx in [-0.685, 0.685]:
			box(dp + Vector3(fx, 1.75, -0.025), Vector3(0.12, 3.24, 0.11), Game.color_mat(Color(0.86, 0.85, 0.8)), false)
		var brace := Node3D.new()
		root.add_child(brace)
		brace.position = dp + Vector3(0, 1.75, -0.03)
		brace.rotation.z = atan2(3.3, 1.3) * side
		_into = brace
		box(Vector3.ZERO, Vector3(0.11, 3.45, 0.1), Game.color_mat(Color(0.86, 0.85, 0.8)), false)
		_into = null
	box(c + Vector3(5.0, 3.62, -0.3), Vector3(4.6, 0.14, 0.14), Game.color_mat(Color(0.25, 0.25, 0.27), false, 0.6, 0.5), false)    # the rail
	var br := _prop("house_roof", c + Vector3(w / 2, h, d / 2), 0.0, false)
	br.scale = Vector3(w / 8.0, 1.2, d / 6.0)
	_wood_roof(br, c, w, d)
	_wood_roof(bceil, c, w, d)
	if rng.randf() < 0.6:
		_prop("tractor", c + Vector3(w + 2.4, 0, d - 0.6), rng.randf_range(-0.3, 0.3))    # off the side door
	for i in 3:
		box(c + Vector3([1.2, 2.7, w - 1.3][i], 0.6, d - 1.5), Vector3(1.4, 1.2, 1.4), Game.mat("hay", 1.0))    # by the walls, not in the doorway
	_cover(c + Vector3(3.0, 0, d - 3.0)); _cover(c + Vector3(7.5, 0, 2.0))
	info["waypoints"].append(c + Vector3(w / 2, 0, d / 2))
	# (0.72.3: the handheld radio on the floor and its hiss are gone - Ari: it has no business there any more)
	info["barn"] = c + Vector3(6.5, 0, 5.0)

# ---- new tiles (0.23): two floors, ruins, gardens, creeks, industry, mountains, a fuel station ----
func _lamp(p: Vector3, energy := 1.1, rng_ := 5.5, col := Color(1.0, 0.78, 0.5)) -> void:
	var lamp := OmniLight3D.new()
	lamp.light_color = col
	lamp.light_energy = energy
	lamp.omni_range = rng_
	lamp.shadow_enabled = true
	root.add_child(lamp)
	lamp.position = p
	lamp.set_meta("base", energy)
	info["elec_lights"].append(lamp)
	var bulb := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.08; sm.height = 0.16
	bulb.mesh = sm
	bulb.material_override = Game.color_mat(Color(1.0, 0.85, 0.6), true)
	root.add_child(bulb)
	bulb.position = p
	lamp.set_meta("lens", bulb)

## A forklift (0.72, Ari: „ještěrka má divná kolečka"): the model v_forklift (street.py: round tyres,
## mast, carriage, forks lowered, overhead guard), solid as it looks (FitCollision.WHOLE); now and then
## a pallet on the forks. (The two rng draws stay as before, so a seed builds the same map.)
func _forklift(fp: Vector3, yaw: float) -> void:
	info["forklift"] = fp
	_prop("forklift", fp, yaw, false)
	var _lift := rng.randf_range(0.1, 0.9)
	if rng.randf() < 0.5:
		_prop("pallet", fp + Vector3(0, 0, -1.33).rotated(Vector3.UP, yaw), yaw + PI / 2, false)

func _crate(p: Vector3, sz := 1.0, yaw := 0.0) -> void:
	sz = maxf(sz, 0.85)
	var b := box(p + Vector3(0, sz / 2, 0), Vector3(sz, sz, sz), Game.mat("planks", 1.0), true, yaw)
	_breakable(b, "crate")

func _hedge(a: Vector3, length: float, along_x: bool) -> void:
	var m := Game.mat("leaves", 0.5)
	var seg := 0.0
	while seg < length - 0.5:
		var l := minf(rng.randf_range(2.0, 4.0), length - seg)
		var mid := seg + l / 2
		var h := rng.randf_range(1.3, 1.8)
		var p := a + (Vector3(mid, h / 2, 0) if along_x else Vector3(0, h / 2, mid))
		var bsize := Vector3(l, h, 0.9) if along_x else Vector3(0.9, h, l)
		# (Ari 10. 12.: „myslel jsem i ty dlouhé živé ploty“) each stretch of the hedge is one thing that
		# can be shot through, torn and burnt (Wreck "hedge"): its block and lumps under one node at
		# its foot (the rng draws as before, the map stays the same)
		var hold: Node3D = null
		if not capturing:
			hold = Node3D.new()
			hold.name = "Hedge"
			root.add_child(hold)
			hold.position = Vector3(p.x, a.y, p.z)
			hold.set_meta("hedge", bsize)
			_into = hold
		box(p - hold.position if hold else p, bsize, m)
		_into = null
		# a lumpy top and sides: the hedge is not cut quite straight
		var n := maxi(2, int(l / 0.8))
		for k in n:
			var u := seg + (k + 0.5) * l / n
			var bm := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = rng.randf_range(0.42, 0.55)
			sm.height = sm.radius * 1.2
			sm.radial_segments = 7
			sm.rings = 4
			bm.mesh = sm
			bm.material_override = m
			var lp := a + (Vector3(u, h - 0.1, rng.randf_range(-0.12, 0.12)) if along_x else Vector3(rng.randf_range(-0.12, 0.12), h - 0.1, u))
			if hold:
				hold.add_child(bm)
				bm.position = lp - hold.position
			else:
				root.add_child(bm)
				bm.position = lp
		seg += l + (rng.randf_range(0.9, 1.5) if rng.randf() < 0.35 else 0.0)    # gaps to slip through
		_cover(p + (Vector3(0, -h / 2, 1.0) if along_x else Vector3(1.0, -h / 2, 0)))

## Two floors: kitchen and living room below, bedrooms above; the stairs run along the
## right wall. Upstairs windows look far over the fields.
func _house2(o: Vector3) -> void:
	_ground(o, "grass")
	var c := o + Vector3(1.8, 0, 2.2)
	var w := 8.4
	var d := 8.0
	var h := 3.0
	var m := Game.mat(_hot_wall("brick" if rng.randf() < 0.5 else "plaster"), 0.5 if rng.randf() < 0.5 else 1.0)
	var fl := Game.mat("planks", 0.5)
	box(c + Vector3(w / 2, 0.05, d / 2), Vector3(w, 0.1, d), fl, false)
	# ground floor
	_wall(c, w, true, h, m, [[3.0, 4.2], [1.0, 2.0, 0.9], [5.6, 6.6, 0.9]], "brick")
	# (the back window used to sit half behind the partition at x 4.6)
	_wall(c + Vector3(0, 0, d), w, true, h, m, [[1.5, 2.6], [5.2, 6.2, 0.9]], "brick")
	_wall(c, d, false, h, m, [[2.5, 3.5, 0.9]], "brick")
	_wall(c + Vector3(w, 0, 0), d, false, h, m, [], "brick")
	_wall(c + Vector3(4.6, 0, 0), d, false, h, Game.mat("wallpaper", 1.0), [[2.0, 3.5]], "wood")
	# upper floor: slab with a stairwell along the right wall
	var sw := 1.95          # wide enough that the aliens find their way up too
	var z0 := 1.7
	var run := h / 0.62
	# (thick slabs: the navigation voxels lose floors thinner than a voxel)
	box(c + Vector3((w - sw) / 2, h - 0.05, d / 2), Vector3(w - sw, 0.3, d), fl)
	# (no floor over the foot of the stair any more: walled into the stairwell it was a ledge nobody could reach)
	box(c + Vector3(w - sw / 2, h - 0.05, (z0 + run + d) / 2), Vector3(sw, 0.3, d - z0 - run), fl)
	_stairs(c + Vector3(w - sw / 2 - 0.1, 0.0, z0), c + Vector3(w - sw / 2 - 0.1, h + 0.1, z0 + run), sw - 0.2, Game.mat("planks", 1.0))
	var up := c + Vector3(0, h, 0)
	_wall(up, w, true, h, m, [[1.0, 2.0, 0.9], [3.2, 4.2, 0.9], [5.6, 6.6, 0.9]], "brick")
	_wall(up + Vector3(0, 0, d), w, true, h, m, [[1.5, 2.5, 0.9], [4.5, 5.5, 0.9]], "brick")
	_wall(up, d, false, h, m, [[2.5, 3.5, 0.9]], "brick")
	_wall(up + Vector3(w, 0, 0), d, false, h, m, [[3.5, 4.5, 0.9]], "brick")
	# 2026-11-13 (Ari: „patro není od schodů odděleno, stěna vede do zábradlí“): the stairwell is
	# walled off upstairs along its whole length (it used to be open to both rooms with a low
	# banister, and the wall between the bedrooms ran into the banister); the stair comes up at
	# the back onto the landing, which opens into the back bedroom
	_wall(up + Vector3(w - sw - 0.125, 0, 0), z0 + run, false, h, Game.mat("wallpaper", 1.0), [], "wood")
	_wall(up + Vector3(0, 0, 3.6), w - sw - 0.25, true, h, Game.mat("wallpaper", 1.0), [[2.0, 3.4]], "wood")
	box(c + Vector3(w / 2, 2 * h + 0.05, d / 2), Vector3(w, 0.1, d), fl, false)
	var rf := _prop("house_roof", c + Vector3(w / 2, 2 * h, d / 2), 0.0, false)
	rf.scale = Vector3(w / 8.0, 1.0, d / 6.0)
	# furniture: kitchen table, sofa, wardrobe and beds upstairs
	_table(c + Vector3(2.0, 0.1, 2.2), Vector2(1.6, 1.0))
	# (2026-11-27 interiors: the third chair stood between the table and the front wall and shut off
	# the corner by the window - now it is on the far side of the table)
	for ch in [[Vector3(1.0, 0.1, 2.2), -PI / 2], [Vector3(3.0, 0.1, 2.2), PI / 2], [Vector3(2.0, 0.1, 3.0), 0.0]]:
		_house_chair(c + (ch[0] as Vector3), float(ch[1]))
	# the sofa stands against the partition in the big room (it used to stand behind the top of the
	# stairs, half hidden and walled in by the steps)
	_sofa(c + Vector3(4.6 - 0.125 - 0.46, 0.1, 5.7), PI / 2, Color(0.32, 0.2, 0.16))
	_wardrobe(up + Vector3(0.45, 0.1, 1.8), -PI / 2)
	_bed(up + Vector3(2.4, 0.1, 1.2), 0.0, Color(0.5, 0.48, 0.42), false)
	_bed(up + Vector3(3.0, 0.1, d - 1.4), PI / 2, Color(0.45, 0.4, 0.45), false)
	_lamp(c + Vector3(2.0, 2.5, 3.0))
	_lamp(up + Vector3(3.0, 2.5, 5.0), 0.8)
	_kitchen(c + Vector3(0.45, 0.1, 5.0), false, 2.0)
	_rug(c + Vector3(2.0, 0, 2.2), Vector2(2.6, 1.8), Color(0.25, 0.3, 0.5))
	_rug(up + Vector3(3.0, 0.0, 5.8), Vector2(2.0, 1.4), Color(0.5, 0.35, 0.2))
	if _woodpile_ok():
		_woodpile(o, 11.7, 0.7)     # (0.70: off the middle; 2026-11-26 Ari „dřevo u schodů“: at 11.2 the chopping block reached through the wall by the stairs, the map shifted the pile and it could land in the hall by the stairs)
	_cover(c + Vector3(3.6, 0, -1.0)); _cover(c + Vector3(1.0, 0, 1.0)); _cover(up + Vector3(2.0, 0.1, 1.0)); _cover(up + Vector3(6.0, 0.1, 5.5))
	info["waypoints"].append(c + Vector3(2, 0, 3))
	info["waypoints"].append(up + Vector3(3, 0.1, 5.5))
	info["alien_spawns"].append(up + Vector3(2.0, 0.3, 5.5))
	info["vip_spots"].append(up + Vector3(1.5, 0.3, d - 1.2))
	if info["house"] == Vector3.ZERO:
		info["house"] = c + Vector3(3.6, 0, -1.5)
	if _front.has(_cell):
		_footpath(o, PATH_PTS["house2"][_front[_cell]])

## A burnt-out house: broken walls of every height, rubble, no roof. Good cover, bad memories.
func _ruin(o: Vector3) -> void:
	_ground(o, "dirt")
	_grass(o, 400, "dry", 0.4, 1.0)
	var c := o + Vector3(2, 0, 2.5)
	var m := Game.mat(_hot_wall("brick" if rng.randf() < 0.5 else "plaster"), 1.0)
	var w := 8.0
	var d := 7.0
	for side in 4:
		var n := rng.randi_range(2, 4)
		var length := w if side < 2 else d
		for k in n:
			var a := length * k / n
			var l := length / n * rng.randf_range(0.5, 1.0)
			var hh := rng.randf_range(0.8, 2.8)
			if rng.randf() < 0.2:
				continue
			var st := c + (Vector3(a, 0, 0 if side == 0 else d) if side < 2 else Vector3(0 if side == 2 else w, 0, a))
			_wall(st, l, side < 2, hh, m, [], "brick")
	# 0.56: heaps of rubble and charred debris (models) instead of loose blocks
	var soot := Game.color_mat(Color(0.16, 0.13, 0.11))
	for i in 6:
		var p := c + Vector3(rng.randf_range(1.0, w - 1.0), 0, rng.randf_range(1.0, d - 1.0))
		var rb := _prop("rubble" if i < 3 else "debris", p, rng.randf() * TAU, i < 3)
		if i < 3:
			rb.scale = Vector3.ONE * rng.randf_range(0.5, 0.75)
			_retexture(rb, {"WConcrete": m, "WConcreteDark": soot, "WWhitePaint": m})
	# a fallen roof beam
	var bm := box(c + Vector3(w / 2, 0.9, d / 2), Vector3(0.3, 0.3, 6.0), Game.mat("scorch", 1.0), true, rng.randf_range(-0.6, 0.6))
	bm.rotation.x = 0.28
	box(c + Vector3(w / 2, 0.03, d / 2), Vector3(w, 0.03, d), Game.mat("scorch", 0.6), false)
	# it still burns in places
	for f in rng.randi_range(1, 2):
		var fp := c + Vector3(rng.randf_range(1.0, w - 1.0), 0.2, rng.randf_range(1.0, d - 1.0))
		var fire := OmniLight3D.new()
		fire.light_color = Color(1.0, 0.45, 0.12)
		fire.light_energy = 1.8
		fire.omni_range = 5.0
		fire.set_meta("flicker", true)
		root.add_child(fire)
		fire.position = fp + Vector3(0, 0.5, 0)
		info["lights"].append(fire)
		_flame_fx(fp, 24)
		info["sounds"].append({"name": "fire", "pos": fp, "db": -16.0})
	if rng.randf() < 0.6:
		# a burnt-out car in front
		_prop("car_burnt", o + Vector3(rng.randf_range(3, 9), 0, 10.6), PI / 2 + rng.randf_range(-0.3, 0.3))
	_cover(c + Vector3(1.0, 0, 1.0)); _cover(c + Vector3(w - 1.0, 0, d - 1.0)); _cover(c + Vector3(w / 2, 0, -0.8))
	info["vip_spots"].append(c + Vector3(1.2, 0.3, d - 1.2))
	info["waypoints"].append(c + Vector3(w / 2, 0, d / 2))

## (2026-12-09) An empty vegetable bed in winter: three ridges of dug soil (the snow settles on them,
## SnowCover) and a few dry stalks and stumps of the cabbages. Its own random numbers, so the map's stay.
func _winter_bed(bp: Vector3, i: int) -> void:
	var wr := RandomNumberGenerator.new()
	wr.seed = hash(Vector3i(roundi(bp.x * 10.0), i, roundi(bp.z * 10.0)))
	var soil := Game.mat("dirt", 1.0)
	for r in 3:
		var rz := -0.45 + r * 0.45
		# a ridge: a low rounded hump of earth along the bed (two boxes, the top one narrower)
		_deco(box(bp + Vector3(0, 0.33, rz), Vector3(1.86, 0.07, 0.3), soil, false), [])
		_deco(box(bp + Vector3(0, 0.38, rz), Vector3(1.8, 0.05, 0.17), soil, false), [])
	var dry := [Game.color_mat(Color(0.33, 0.27, 0.18)), Game.color_mat(Color(0.25, 0.21, 0.15)), Game.color_mat(Color(0.4, 0.34, 0.24))]
	for k in wr.randi_range(3, 6):
		var sp := bp + Vector3(wr.randf_range(-0.85, 0.85), 0.36, -0.45 + wr.randi_range(0, 2) * 0.45 + wr.randf_range(-0.06, 0.06))
		var tall := wr.randf_range(0.12, 0.34)
		var st := box(sp + Vector3(0, tall / 2, 0), Vector3(0.022, tall, 0.022), dry[k % 3], false, wr.randf() * PI)
		st.rotation.x = wr.randf_range(-0.35, 0.35)
		st.rotation.z = wr.randf_range(-0.35, 0.35)
		if wr.randf() < 0.45:
			# an old cabbage stump: a squat dark knob
			box(sp + Vector3(0.05, 0.04, 0.0), Vector3(0.07, 0.08, 0.07), dry[1], false, wr.randf() * PI)

## A garden: shed, vegetable beds, a hedge and a picket fence.
func _garden(o: Vector3) -> void:
	if terrain == "desert":
		_dunes(o)      # no meadows, cows or trees in the sand
		return
	_ground(o, "grass")
	_grass(o, 500)
	var s := o + Vector3(1.0, 0, 1.0)
	var pl := Game.mat("planks", 1.0)
	# (2026-12-10) in the first row the shed's door looked at the edge of the map from 1 m away: nobody
	# got in (a hiding place and a piece of the paths cut off) - there the door is on the garden's side
	var back_door := _cell.y == 0 and not capturing
	_wall(s, 3.2, true, 2.3, pl, [] if back_door else [[1.1, 2.0]], "wood")
	_wall(s + Vector3(0, 0, 2.6), 3.2, true, 2.3, pl, [[1.1, 2.0]] if back_door else [], "wood")
	_wall(s, 2.6, false, 2.3, pl, [], "wood")
	_wall(s + Vector3(3.2, 0, 0), 2.6, false, 2.3, pl, [[0.8, 1.6, 1.0]], "wood")
	box(s + Vector3(1.6, 2.35, 1.3), Vector3(3.6, 0.1, 3.0), Game.mat("roof", 1.0), false)
	var veg := [Color(0.2, 0.38, 0.12), Color(0.3, 0.42, 0.15), Color(0.15, 0.3, 0.12)]
	for i in 4:
		var bp := o + Vector3(6.0 + (i % 2) * 2.8, 0, 2.0 + (i / 2) * 3.0)
		box(bp + Vector3(0, 0.15, 0), Vector3(2.0, 0.3, 1.4), Game.mat("dirt", 1.0), false)
		for sx in [-1.0, 1.0]:
			box(bp + Vector3(sx * 1.02, 0.17, 0), Vector3(0.05, 0.34, 1.46), Game.mat("planks", 1.0), false)
		if terrain == "snow" and Game.cmd_arg("oldsnow", "") != "1":
			# (2026-12-09, Ari: „záhony budou prázdné, když je sníh“) winter: the beds are dug over and
			# empty - ridges of frozen soil under the snow, a few dry stalks left from the autumn
			for r in 3:
				for k in 5:
					rng.randf_range(0.1, 0.17)      # (the same draws: the rest of the map stays as it was)
			_winter_bed(bp, i)
			continue
		for r in 3:
			for k in 5:
				var pm := MeshInstance3D.new()
				var sm := SphereMesh.new()
				sm.radius = rng.randf_range(0.1, 0.17)
				sm.height = sm.radius * 1.4
				sm.radial_segments = 6
				sm.rings = 3
				pm.mesh = sm
				pm.material_override = Game.color_mat(veg[(i + r) % 3])
				root.add_child(pm)
				pm.position = bp + Vector3(-0.75 + k * 0.38, 0.36, -0.45 + r * 0.45)
	_hedge(o + Vector3(0.6, 0, 9.8), 11.0, true)
	var f := Game.mat("fence", 1.0)
	for k in 5:
		if k == 2:
			continue
		var fb := box(o + Vector3(11.4, 0.45, 1.2 + k * 1.9), Vector3(0.06, 0.9, 1.8), f)
		fb.visible = false        # (the solid panel; you see the pickets)
		_breakable(fb, "wood")
		for j in 9:
			_deco(box(o + Vector3(11.4, 0.5, 0.4 + k * 1.9 + j * 0.2), Vector3(0.03, 1.0, 0.11), Game.color_mat(Color(0.8, 0.78, 0.72)), false), [fb])
		for ry in [0.25, 0.75]:
			_deco(box(o + Vector3(11.37, ry, 1.2 + k * 1.9), Vector3(0.04, 0.07, 1.8), Game.color_mat(Color(0.75, 0.73, 0.67)), false), [fb])
	_crate(o + Vector3(4.7, 0, 1.4), 0.8)
	_cover(s + Vector3(1.6, 0, -0.8)); _cover(o + Vector3(8.0, 0, 6.0))
	info["vip_spots"].append(s + Vector3(0.8, 0.3, 1.8))
	info["waypoints"].append(o + Vector3(7, 0, 6))

## Orchard: rows of low fruit trees, a ladder against one, crates of apples.
func _orchard(o: Vector3) -> void:
	if terrain == "desert":
		_dunes(o)      # no meadows, cows or trees in the sand
		return
	_ground(o, "grass")
	_grass(o, 700, "dry", 0.4, 0.9)
	for ix in 3:
		for iz in 3:
			var p := o + Vector3(2.2 + ix * 3.8 + rng.randf_range(-0.4, 0.4), 0, 2.2 + iz * 3.8 + rng.randf_range(-0.4, 0.4))
			_tree(p, ["tree_fruit"])
	for i in 3:
		_crate(_jit(o, 1.0), 0.6, rng.randf() * PI)
	if rng.randf() < 0.5:
		_hedge(o + Vector3(0.3, 0, 0.4), 11.4, true)
	info["waypoints"].append(o + Vector3(BLOCK / 2, 0, BLOCK / 2))

## The creek (2026-12-09 Ari: „občas jsou na mapě potůčky… přes každý vede most a nedává to smysl,
## měl by stejně jako silnice vést od okraje k okraji mapy a most jen tam, kde dává smysl. Může se na
## něj napojovat prašná cesta"): one line of water from edge to edge, across the dirt road; a bridge
## only where the road crosses it (a road is laid if there is none, so there is a way over).
const STREAM_CHANCE := {"forest": 0.85, "mountain": 0.7, "farm": 0.4}
func _lay_stream(grid: Array, ux: int, uz: int) -> void:
	if terrain == "desert" or not STREAM_CHANCE.has(biome) or site == "convoy":
		return
	if rng.randf() >= float(STREAM_CHANCE[biome]):
		return
	# across the road: a road running north-south → the creek runs east-west (a row), and back
	var ew := not _main_cols.is_empty() or (_main_rows.is_empty() and rng.randf() < 0.5)
	var lines := []
	for i in N:
		if ew:
			if i < 2 or (i >= uz and i < uz + us) or i in _main_rows or (i - 1) in _main_rows or (i + 1) in _main_rows:
				continue
		else:
			if (i >= ux and i < ux + us) or absi(i - _sky_x) <= 1 or i in _main_cols or (i - 1) in _main_cols or (i + 1) in _main_cols:
				continue
		var ok := true
		for j in N:
			var g := String(grid[j][i] if ew else grid[i][j])
			if g != "" and g != ("road_ns" if ew else "road_ew"):
				ok = false
				break
		if ok:
			lines.append(i)
	if lines.is_empty():
		return
	var at: int = lines[rng.randi() % lines.size()]
	var crossed := false
	for j in N:
		var cell := Vector2i(j, at) if ew else Vector2i(at, j)
		if String(grid[cell.x][cell.y]).begins_with("road"):
			grid[cell.x][cell.y] = "bridge_ns" if ew else "bridge_ew"
			crossed = true
		else:
			grid[cell.x][cell.y] = "stream_ew" if ew else "stream_ns"
	info["stream"] = [ew, at]
	if crossed:
		return
	# no road over it yet: a dirt road from edge to edge, crossing it on a bridge
	var roads := []
	for i in N:
		if ew:
			if (i >= ux and i < ux + us) or absi(i - _sky_x) <= 1:
				continue
		else:
			if i < 2 or (i >= uz and i < uz + us) or absi(i - at) <= 1:
				continue
		var ok2 := true
		for j in N:
			var g2 := String(grid[i][j] if ew else grid[j][i])
			if not g2 in ["", "stream_ew", "stream_ns"]:
				ok2 = false
				break
		if ok2:
			roads.append(i)
	if roads.is_empty():
		return
	var r: int = roads[rng.randi() % roads.size()]
	for j in N:
		var cell2 := Vector2i(r, j) if ew else Vector2i(j, r)
		var g3 := String(grid[cell2.x][cell2.y])
		if g3.begins_with("stream"):
			grid[cell2.x][cell2.y] = "bridge_ns" if ew else "bridge_ew"
		else:
			grid[cell2.x][cell2.y] = "road_ns" if ew else "road_ew"
	if ew:
		_main_cols.append(r)
	else:
		_main_rows.append(r)

## A block of the creek line: grass, the water through the middle (so the blocks join), stones,
## reeds, now and then a tree on the bank.
func _creek_cell(o: Vector3, along_x: bool) -> void:
	_ground(o, "grass")
	_creek(o, along_x, false)
	if rng.randf() < 0.45:
		_tree(o + (Vector3(rng.randf_range(1, 11), 0, BLOCK / 2 + (4.0 if rng.randf() < 0.5 else -4.0)) if along_x else Vector3(BLOCK / 2 + (4.0 if rng.randf() < 0.5 else -4.0), 0, rng.randf_range(1, 11))), ["tree_birch", "tree_oak2"])
	if terrain != "snow":
		_grass(o, 700, "dry", 0.8, 1.6)
	info["waypoints"].append(o + (Vector3(BLOCK / 2, 0, BLOCK / 2 + 3.5) if along_x else Vector3(BLOCK / 2 + 3.5, 0, BLOCK / 2)))

func _creek(o: Vector3, along_x: bool, road: bool) -> void:
	var mid := BLOCK / 2
	var wpos := o + (Vector3(BLOCK / 2, 0.035, mid) if along_x else Vector3(mid, 0.035, BLOCK / 2))
	box(wpos, Vector3(BLOCK, 0.02, 2.6) if along_x else Vector3(2.6, 0.02, BLOCK), Game.mat("water", 0.4, Color(0.02, 0.05, 0.06)), false)
	box(wpos - Vector3(0, 0.02, 0), Vector3(BLOCK, 0.02, 3.4) if along_x else Vector3(3.4, 0.02, BLOCK), Game.mat("dirt", 0.5), false)
	for i in (5 if road else 9):
		var t := rng.randf_range(0.5, BLOCK - 0.5)
		if road and absf(t - BLOCK / 2) < 3.2:
			t = BLOCK / 2 + signf(t - BLOCK / 2 + 0.01) * rng.randf_range(3.4, 5.5)      # (off the road and the bridge)
		var side := 1.6 if rng.randf() < 0.5 else -1.6
		var p := o + (Vector3(t, 0, mid + side) if along_x else Vector3(mid + side, 0, t))
		var r := rng.randf_range(0.2, 0.6)
		_rock(p, r, r > 0.4)
	for i in rng.randi_range(2, 4):
		var t2 := rng.randf_range(0.8, BLOCK - 0.8)
		if road and absf(t2 - BLOCK / 2) < 3.2:
			continue
		var side2 := 1.45 if rng.randf() < 0.5 else -1.45
		_prop("reeds", o + (Vector3(t2, 0, mid + side2) if along_x else Vector3(mid + side2, 0, t2)), rng.randf() * TAU, false)
	# the murmur: on every other block of the line (ZVUK: "creek" when Ari has it - till then soft rain)
	var c := Vector2i(int(roundf(o.x / BLOCK)), int(roundf(o.z / BLOCK)))
	if (c.x + c.y) % 2 == 0 or road:
		info["sounds"].append({"name": "creek" if ResourceLoader.exists("res://assets/sounds/creek.wav") else "rain", "pos": wpos, "db": -26.0})

## Where the dirt road meets the creek: a wooden road bridge (low, no step to trip on) with rails.
func _bridge(o: Vector3, road_ew: bool) -> void:
	_road(o, road_ew, false, true)
	_creek(o, not road_ew, true)
	# the road runs along z (north-south road) or x; the deck spans the water across it
	var c := o + Vector3(BLOCK / 2, 0, BLOCK / 2)
	var span := 4.6         # along the road (2.6 m of water + the banks)
	var wide := 4.0
	var pl := Game.mat("planks", 1.0)
	box(c + Vector3(0, 0.085, 0), Vector3(wide, 0.17, span) if not road_ew else Vector3(span, 0.17, wide), pl)
	for k in 2:
		# the ramps on and off: a thin board each end, so the deck has no edge
		var e := (span / 2 + 0.35) * (1 if k == 0 else -1)
		box(c + (Vector3(0, 0.04, e) if not road_ew else Vector3(e, 0.04, 0)), Vector3(wide, 0.08, 0.7) if not road_ew else Vector3(0.7, 0.08, wide), pl)
	for sd in [-1.0, 1.0]:
		var rp := Vector3(sd * (wide / 2 - 0.08), 0, 0) if not road_ew else Vector3(0, 0, sd * (wide / 2 - 0.08))
		box(c + rp + Vector3(0, 0.95, 0), Vector3(0.1, 0.1, span) if not road_ew else Vector3(span, 0.1, 0.1), pl)
		for q in [-1.0, 0.0, 1.0]:
			var pp := Vector3(0, 0, q * (span / 2 - 0.1)) if not road_ew else Vector3(q * (span / 2 - 0.1), 0, 0)
			box(c + rp + pp + Vector3(0, 0.55, 0), Vector3(0.12, 0.8, 0.12), pl)
	info["bridges"] = info.get("bridges", []) + [c]

## A creek across the block: dark water, stones on the banks, reeds, a plank footbridge.
func _stream(o: Vector3) -> void:
	_ground(o, "grass")
	var along_x := rng.randf() < 0.5
	var mid := BLOCK / 2 + rng.randf_range(-1.5, 1.5)
	var wpos := o + (Vector3(BLOCK / 2, 0.035, mid) if along_x else Vector3(mid, 0.035, BLOCK / 2))
	box(wpos, Vector3(BLOCK, 0.02, 2.6) if along_x else Vector3(2.6, 0.02, BLOCK), Game.mat("water", 0.4, Color(0.02, 0.05, 0.06)), false)
	box(wpos - Vector3(0, 0.02, 0), Vector3(BLOCK, 0.02, 3.4) if along_x else Vector3(3.4, 0.02, BLOCK), Game.mat("dirt", 0.5), false)
	for i in 10:
		var t := rng.randf_range(0.5, BLOCK - 0.5)
		var side := 1.6 if rng.randf() < 0.5 else -1.6
		var p := o + (Vector3(t, 0, mid + side) if along_x else Vector3(mid + side, 0, t))
		var r := rng.randf_range(0.2, 0.6)
		_rock(p, r, r > 0.4)
	for i in rng.randi_range(3, 5):
		var t2 := rng.randf_range(0.8, BLOCK - 0.8)
		var side2 := 1.45 if rng.randf() < 0.5 else -1.45
		_prop("reeds", o + (Vector3(t2, 0, mid + side2) if along_x else Vector3(mid + side2, 0, t2)), rng.randf() * TAU, false)
	if rng.randf() < 0.6:
		_tree(o + (Vector3(rng.randf_range(1, 11), 0, mid + (4.0 if rng.randf() < 0.5 else -4.0)) if along_x else Vector3(mid + (4.0 if rng.randf() < 0.5 else -4.0), 0, rng.randf_range(1, 11))), ["tree_birch", "tree_oak2"])
	_grass(o, 900, "dry", 0.8, 1.6)
	# footbridge
	var bp := o + (Vector3(rng.randf_range(3, 9), 0.12, mid) if along_x else Vector3(mid, 0.12, rng.randf_range(3, 9)))
	box(bp, Vector3(1.4, 0.1, 4.2) if along_x else Vector3(4.2, 0.1, 1.4), Game.mat("planks", 1.0))
	for sd in [-0.7, 0.7]:
		box(bp + (Vector3(sd, 0.5, 0) if along_x else Vector3(0, 0.5, sd)), Vector3(0.06, 0.06, 4.2) if along_x else Vector3(4.2, 0.06, 0.06), Game.mat("planks", 1.0), false)
	info["sounds"].append({"name": "rain", "pos": wpos, "db": -26.0})
	info["waypoints"].append(bp)

## A cluster of boulders between the pines.
func _rocks(o: Vector3) -> void:
	_ground(o, "grass")
	for i in rng.randi_range(4, 7):
		var p := _jit(o, 1.2)
		var r := rng.randf_range(0.6, 1.8)
		_rock(p, r)
		_cover(p + Vector3(r + 0.6, 0, 0)); _cover(p + Vector3(-r - 0.6, 0, 0))
	for i in rng.randi_range(2, 5):
		_rock(_jit(o, 0.8), rng.randf_range(0.25, 0.45), false)
	for i in (0 if terrain == "desert" else rng.randi_range(2, 4)):
		_tree(_jit(o, 1.0), ["tree_spruce", "tree_spruce2", "tree_pine", "tree_birch"])
	if terrain != "desert":
		for i in rng.randi_range(1, 2):
			_bush(_jit(o, 1.0))
	_grass(o, 600, "dry", 0.4, 1.0)
	info["waypoints"].append(o + Vector3(BLOCK / 2, 0, BLOCK / 2))

## A mountain cabin: log walls, a porch, a sleeping loft up a ladder-steep stair.
func _cabin(o: Vector3) -> void:
	_ground(o, "grass")
	var c := o + Vector3(1.2, 0, 2.5)
	var w := 8.0
	var d := 7.0
	# 2026-11-13: the loft (2.6 m) lay right under the roof, whose flat collision slab sat 0.4 m over
	# the loft floor - nobody could stand up there, the stair ran head first into the roof. The log
	# walls are taller now (knee walls of the loft), the roof sits on them
	var lh := 2.6
	var h := 3.4
	var m := Game.mat("bark", 0.6)
	box(c + Vector3(w / 2, 0.05, d / 2), Vector3(w, 0.1, d), Game.mat("planks", 0.5), false)
	_wall(c, w, true, h, m, [[2.6, 4.0], [0.8, 1.7, 0.9], [5.0, 6.0, 0.9]], "wood")
	_wall(c + Vector3(0, 0, d), w, true, h, m, [[3.0, 4.0, 0.9]], "wood")
	_wall(c, d, false, h, m, [[2.5, 3.4, 0.9]], "wood")
	_wall(c + Vector3(w, 0, 0), d, false, h, m, [[1.0, 2.4]], "wood")
	# loft over the back half
	box(c + Vector3(w / 2, lh - 0.05, d * 0.75), Vector3(w, 0.3, d / 2), Game.mat("planks", 0.5))
	# stairs along the loft edge, a landing at the top
	var run := (lh + 0.1) / 0.62
	_stairs(c + Vector3(1.7, 0, d / 2 - 0.9), c + Vector3(1.7 + run, lh + 0.1, d / 2 - 0.9), 1.7, Game.mat("planks", 1.0))
	box(c + Vector3((1.7 + run + w) / 2, lh - 0.05, d / 2 - 0.9), Vector3(w - 1.7 - run, 0.3, 1.8), Game.mat("planks", 0.5))
	# a rail along the open side of the loft (the front half is open up to the roof)
	# rails: along the loft's open edge beside the stair and on the front of the landing
	box(c + Vector3((1.7 + run) / 2, lh + 0.55, d / 2 + 0.04), Vector3(1.7 + run - 0.1, 0.9, 0.08), Game.mat("planks", 1.0))
	box(c + Vector3((1.7 + run + w) / 2, lh + 0.55, d / 2 - 1.76), Vector3(w - 1.7 - run - 0.2, 0.9, 0.08), Game.mat("planks", 1.0))
	# a gable roof over the whole cabin (the loft sits under it) - it used to be a flat slab
	# on half-height walls at the back, hanging over the front half with nothing under it
	var up := c + Vector3(0, lh, 0)
	var cr := _prop("house_roof", c + Vector3(w / 2, h, d / 2), 0.0, false)
	cr.scale = Vector3(w / 8.0, 1.0, d / 6.0)
	_roof_no_slab(cr)
	# a log cabin: wooden shingles and log gables, not the village house's tiles and plaster
	_retexture(cr, {"VRoofTile": Game.mat("planks", 1.0), "VPlaster": Game.mat("bark", 0.6)})
	_wood_roof(cr, c, w, d)
	# porch
	box(c + Vector3(w / 2, 0.15, -1.0), Vector3(w, 0.1, 1.8), Game.mat("planks", 1.0))
	for px in [0.3, w - 0.3]:
		cyl(c + Vector3(px, 1.2, -1.8), 0.08, 0.08, 2.4, Game.mat("bark", 1.0), true, 6)
	box(c + Vector3(w / 2, 2.45, -1.0), Vector3(w + 0.4, 0.1, 2.2), Game.mat("roof", 1.0), false)
	box(c + Vector3(w - 1.0, 0.45, d - 1.0), Vector3(1.2, 0.9, 0.8), Game.mat("planks", 1.0))
	_lamp(c + Vector3(w / 2, 2.2, 2.0), 0.9)
	_prop("woodpile", c + Vector3(w + 1.2, 0, 5.4), PI / 2)     # (along the wall behind the side door, not in front of it)
	_cover(c + Vector3(w / 2, 0, -2.4)); _cover(up + Vector3(3.0, 0.1, d / 2 + 0.6))
	info["waypoints"].append(c + Vector3(w / 2, 0, 2.0))
	info["waypoints"].append(up + Vector3(4.0, 0.1, d / 2 + 0.6))
	# the one to rescue waits downstairs in the back corner (under the gable roof the loft is low
	# by the walls: standing there, the head went through the roof)
	info["vip_spots"].append(c + Vector3(1.0, 0.3, d - 1.0))

## A warehouse: a tall hall of corrugated sheet, crates and shelves inside, a gallery along
## the back wall up a steel stair.
func _warehouse(o: Vector3) -> void:
	_ground(o, "concrete")
	var c := o + Vector3(0.5, 0, 1.5)
	var w := 11.0
	var d := 9.0
	var h := 6.0
	var m := Game.mat("corrugated", 0.5)
	_wall(c, w, true, h, m, [[3.5, 7.5], [9.0, 10.0]], "metal")
	_wall(c + Vector3(0, 0, d), w, true, h, m, [[1.0, 2.5]], "metal")
	_wall(c, d, false, h, m, [], "metal")      # (half a metre from the next block: a door here led into its wall)
	_wall(c + Vector3(w, 0, 0), d, false, h, m, [[5.0, 6.0, 1.6]], "metal")
	box(c + Vector3(w / 2, h + 0.05, d / 2), Vector3(w + 0.4, 0.1, d + 0.4), m, false)
	_exterior(c, w, d, h, "metal")
	# the roller shutter's drum over the big door, a sign board, a lamp over the side door
	box(c + Vector3(5.5, 2.45, -0.33), Vector3(4.3, 0.42, 0.4), Game.color_mat(Color(0.3, 0.32, 0.34), false, 0.5, 0.5), false)
	box(c + Vector3(5.5, 4.4, -0.17), Vector3(4.0, 0.9, 0.06), Game.color_mat(Color(0.12, 0.25, 0.45)), false)
	box(c + Vector3(5.5, 4.4, -0.205), Vector3(3.2, 0.25, 0.02), Game.color_mat(Color(0.85, 0.85, 0.8)), false)
	_lamp(c + Vector3(9.5, 2.6, -0.35), 0.7, 4.0, Color(1.0, 0.85, 0.6))
	_trusses(c, w, d, h)
	# gallery at 3 m along the back wall
	var gy := 3.0
	var gd := 2.4
	box(c + Vector3(w / 2, gy - 0.09, d - gd / 2), Vector3(w - 0.3, 0.3, gd), Game.mat("metal", 0.5))
	# the rail runs the whole gallery edge up to the top of the stair (2026-11-13: both ends were open, a 3 m drop)
	box(c + Vector3((0.2 + w - 2.05) / 2, gy + 0.55, d - gd), Vector3(w - 2.25, 1.0, 0.06), Game.mat("metal", 0.5))
	_stairs(c + Vector3(w - 1.1, 0, d - gd - 4.6), c + Vector3(w - 1.1, gy + 0.06, d - gd), 1.8, Game.mat("metal", 0.5))
	for ix in 3:
		cyl(c + Vector3(1.5 + ix * 4.0, gy / 2, d - gd), 0.1, 0.1, gy, Game.mat("metal", 0.5), true, 6)
	# crates, pallets, shelves
	# crates on the left, a clear lane from the big door to the stairs on the right
	for i in 6:
		var p := c + Vector3(rng.randf_range(2.3, 3.4), 0, rng.randf_range(1.8, d - gd - 0.8))    # clear of the side door
		_crate(p, rng.randf_range(0.8, 1.2), rng.randf() * 0.5)
		if rng.randf() < 0.4:
			_crate(p + Vector3(0, 1.0, 0), 0.8)
	for i in 3:
		_crate(c + Vector3(rng.randf_range(4.5, 7.5), 0, rng.randf_range(3.5, 5.5)), 0.9, rng.randf() * 0.5)
	box(c + Vector3(0.5, 1.4, 6.6), Vector3(0.7, 2.8, 3.2), Game.mat("metal", 0.5))    # the shelf beside the side door, not in it
	_crate(c + Vector3(0.7, gy + 0.06, d - 0.7), 0.8)
	for lx in [3.0, 8.0]:
		_lamp(c + Vector3(lx, h - 0.6, d / 2), 1.6, 9.0, Color(0.85, 0.9, 1.0))
	_cover(c + Vector3(5.5, 0, -1.0)); _cover(c + Vector3(3.0, 0, 3.0)); _cover(c + Vector3(7.5, 0, 4.0)); _cover(c + Vector3(5.0, gy + 0.06, d - 1.2))
	info["waypoints"].append(c + Vector3(w / 2, 0, 3.0))
	info["waypoints"].append(c + Vector3(3.0, gy + 0.06, d - 1.2))
	info["alien_spawns"].append(c + Vector3(6.0, gy + 0.3, d - 1.2))
	info["vip_spots"].append(c + Vector3(2.5, gy + 0.3, d - 0.9))

## Shipping containers in rows and stacks; one stands open.
func _containers(o: Vector3) -> void:
	_ground(o, "concrete")
	var cols := ["container_red", "container_blue", "container_green"]
	for i in 3:
		var p := o + Vector3(1.8 + i * 3.6, 0, rng.randf_range(2.0, 4.0))
		var m := Game.mat(cols[rng.randi() % 3], 0.5)
		if i == 1:
			# open one: you can walk in
			box(p + Vector3(-1.2, 1.3, 3.0), Vector3(0.1, 2.6, 6.0), m)
			box(p + Vector3(1.2, 1.3, 3.0), Vector3(0.1, 2.6, 6.0), m)
			box(p + Vector3(0, 2.55, 3.0), Vector3(2.5, 0.1, 6.0), m)
			box(p + Vector3(0, 1.3, 6.0), Vector3(2.5, 2.6, 0.1), m)
			box(p + Vector3(0, 0.05, 3.0), Vector3(2.4, 0.1, 6.0), Game.mat("planks", 1.0), false)
			box(p + Vector3(-1.6, 1.3, -0.3), Vector3(0.08, 2.5, 1.1), m, true, 0.6)     # (the open door: steel, 0.70 solid)
			_crate(p + Vector3(0.3, 0, 4.6), 0.9)
			info["waypoints"].append(p + Vector3(0, 0, 3.0))
		else:
			box(p + Vector3(0, 1.3, 3.0), Vector3(2.5, 2.6, 6.0), m)
			_container_trim(p + Vector3(0, 1.3, 3.0), Vector3(2.5, 2.6, 6.0))
			if rng.randf() < 0.6:
				var zo := rng.randf_range(-0.3, 0.3)
				box(p + Vector3(0, 3.9, 3.0 + zo), Vector3(2.5, 2.6, 6.0), Game.mat(cols[rng.randi() % 3], 0.5))
				_container_trim(p + Vector3(0, 3.9, 3.0 + zo), Vector3(2.5, 2.6, 6.0))
		_cover(p + Vector3(1.9, 0, 1.0)); _cover(p + Vector3(-1.9, 0, 5.0))
	for i in 5:
		var dp := _jit(o, 1.0)
		if dp.z > o.z + 9.0:
			_drum(dp)
	info["waypoints"].append(o + Vector3(BLOCK / 2, 0, 10.0))

## Fuel tanks with a pump house and pipes.
func _tanks(o: Vector3) -> void:
	_ground(o, "concrete")
	for i in 2:
		var p := o + Vector3(3.2 + i * 5.6, 0, 4.0)
		cyl(p + Vector3(0, 3.0, 0), 2.1, 2.1, 6.0, Game.mat("metal", 0.4), true, 14)
		cyl(p + Vector3(0, 6.1, 0), 0.6, 2.1, 0.4, Game.mat("metal", 0.4), false, 14)
		var steel := Game.color_mat(Color(0.3, 0.31, 0.33), false, 0.5, 0.5)
		for sz in [-0.22, 0.22]:
			box(p + Vector3(2.2, 3.15, sz), Vector3(0.05, 6.3, 0.05), steel, false)        # the ladder's rails
		for k in 20:
			box(p + Vector3(2.2, 0.3 + k * 0.3, 0), Vector3(0.04, 0.03, 0.44), steel, false)
		for k in 3:
			box(p + Vector3(2.42, 3.6 + k * 0.9, 0), Vector3(0.03, 0.03, 0.7), steel, false)   # the cage hoops (front bar)
		for k in 12:
			var a := TAU * k / 12.0
			box(p + Vector3(cos(a) * 1.9, 6.7, sin(a) * 1.9), Vector3(0.04, 0.9, 0.04), steel, false)     # railing posts on the roof
		for k in 12:
			var a0 := TAU * (k + 0.5) / 12.0
			box(p + Vector3(cos(a0) * 1.9, 7.12, sin(a0) * 1.9), Vector3(1.0, 0.04, 0.04), steel, false, -a0 + PI / 2)
		for k in 6:
			box(p + Vector3(0, 0.35 + k * 1.0, 0) + Vector3(0, 0, 0), Vector3(4.24, 0.03, 0.03), Game.color_mat(Color(0.22, 0.22, 0.23)), false)   # weld seams
		cyl(p + Vector3(-1.5, 0.6, 1.5), 0.12, 0.12, 0.5, steel, false, 8)
		cyl(p + Vector3(-1.5, 0.9, 1.5), 0.22, 0.22, 0.05, Game.color_mat(Color(0.6, 0.12, 0.08)), false, 10)     # the valve wheel
		_cover(p + Vector3(0, 0, 2.8)); _cover(p + Vector3(0, 0, -2.8))
	box(o + Vector3(3.75, 0.6, 7.5), Vector3(6.5, 0.3, 0.3), Game.mat("metal", 0.5))    # the pipe ends at the pump house wall, the door stays free
	var ph := o + Vector3(7.0, 0, 8.5)
	_wall(ph, 3.4, true, 2.5, Game.mat("concrete", 0.5), [[1.2, 2.1]], "brick")
	_wall(ph + Vector3(0, 0, 2.8), 3.4, true, 2.5, Game.mat("concrete", 0.5), [], "brick")
	_wall(ph, 2.8, false, 2.5, Game.mat("concrete", 0.5), [], "brick")
	_wall(ph + Vector3(3.4, 0, 0), 2.8, false, 2.5, Game.mat("concrete", 0.5), [[1.0, 1.8, 1.0]], "brick")
	box(ph + Vector3(1.7, 2.55, 1.4), Vector3(3.8, 0.1, 3.2), Game.mat("corrugated", 0.5), false)
	_lamp(ph + Vector3(1.7, 2.2, 1.4), 0.8, 4.0, Color(0.85, 0.95, 1.0))
	info["waypoints"].append(o + Vector3(3.0, 0, 9.5))

## The yard: chain-link fence, pallets, a forklift, oil drums, an abandoned car.
func _yard(o: Vector3) -> void:
	_ground(o, "concrete")
	var f := Game.mat("fence", 1.0)
	for k in 6:
		if k == 2 or k == 3:
			continue
		_breakable_model(_prop("wire_fence", o + Vector3(0.3, 0, 1.0 + k * 2.0), PI / 2, false), "wood")
	for i in 4:
		var p := _jit(o, 2.0)
		_prop("pallet", p, rng.randf() * 0.4, false)
		if rng.randf() < 0.6:
			_crate(p + Vector3(0, 0.15, 0), 0.9)
	# forklift
	var fp := o + Vector3(rng.randf_range(4, 8), 0, rng.randf_range(4, 8))
	var yaw := rng.randf() * TAU
	_forklift(fp, yaw)
	_cover(fp + Vector3(1.5, 0, 0))
	for i in 4:
		_drum(_jit(o, 1.0))
	if rng.randf() < 0.6:
		_prop(["car_blue", "car_red", "car_beige"][rng.randi() % 3], _jit(o, 3.0), rng.randf() * TAU)
	_lamp(o + Vector3(BLOCK - 1.0, 4.0, 1.0), 1.3, 10.0, Color(1.0, 0.8, 0.5))
	cyl(o + Vector3(BLOCK - 1.0, 2.0, 1.0), 0.07, 0.09, 4.0, Game.color_mat(Color(0.15, 0.16, 0.17)), true, 6)
	info["waypoints"].append(o + Vector3(BLOCK / 2, 0, BLOCK / 2))

## A fuel station by the road: canopy, two pumps, a little shop with a glass front.
func _fuel(o: Vector3) -> void:
	_ground(o, "asphalt")
	var cp := o + Vector3(4.0, 0, 6.0)
	box(cp + Vector3(0, 4.2, 0), Vector3(7.0, 0.35, 5.0), Game.color_mat(Color(0.85, 0.85, 0.8)), false)
	var red_glow := Game.color_mat(Color(0.8, 0.15, 0.1), true)
	box(cp + Vector3(0, 4.0, 2.52), Vector3(7.0, 0.3, 0.05), red_glow, false)
	box(cp + Vector3(0, 4.0, -2.52), Vector3(7.0, 0.3, 0.05), red_glow, false)
	box(cp + Vector3(3.52, 4.0, 0), Vector3(0.05, 0.3, 4.9), red_glow, false)
	box(cp + Vector3(-3.52, 4.0, 0), Vector3(0.05, 0.3, 4.9), red_glow, false)
	for px in [-3.0, 3.0]:
		for pz in [-2.0, 2.0]:
			box(cp + Vector3(px, 2.0, pz), Vector3(0.3, 4.0, 0.3), Game.color_mat(Color(0.8, 0.8, 0.78)))
			box(cp + Vector3(px, 0.4, pz), Vector3(0.34, 0.8, 0.34), Game.color_mat(Color(0.75, 0.12, 0.1)), false)     # the red foot
	for px2 in [-1.2, 1.2]:
		box(cp + Vector3(px2, 0.15, 0), Vector3(1.0, 0.3, 2.6), Game.mat("concrete", 0.5))
		box(cp + Vector3(px2, 0.32, 0), Vector3(1.04, 0.04, 2.64), Game.color_mat(Color(0.85, 0.75, 0.1)), false)      # yellow kerb edge
		box(cp + Vector3(px2, 1.0, 0), Vector3(0.6, 1.6, 0.4), Game.color_mat(Color(0.75, 0.12, 0.1)))
		for side in [-1.0, 1.0]:
			# the dial (still lit), the nozzle in its holster, the hose hanging down
			box(cp + Vector3(px2, 1.45, 0.205 * side), Vector3(0.44, 0.3, 0.02), Game.color_mat(Color(0.15, 0.35, 0.2), true), false)
			box(cp + Vector3(px2, 1.05, 0.21 * side), Vector3(0.46, 0.04, 0.02), Game.color_mat(Color(0.9, 0.9, 0.88)), false)
			box(cp + Vector3(px2 + 0.31 * side, 0.95, 0), Vector3(0.06, 0.22, 0.12), Game.color_mat(Color(0.12, 0.12, 0.12)), false)
			cyl(cp + Vector3(px2 + 0.34 * side, 0.6, 0.04), 0.02, 0.02, 0.6, Game.color_mat(Color(0.08, 0.08, 0.08)), false, 5)
		_cover(cp + Vector3(px2, 0, 1.6))
	# the price board on its pole by the road
	cyl(o + Vector3(1.0, 2.0, 11.2), 0.08, 0.08, 4.0, Game.color_mat(Color(0.6, 0.6, 0.6), false, 0.5, 0.5), false, 6)
	box(o + Vector3(1.0, 3.6, 11.2), Vector3(1.3, 1.4, 0.12), Game.color_mat(Color(0.85, 0.85, 0.8)), false)
	for k in 3:
		box(o + Vector3(1.0, 3.95 - k * 0.38, 11.13), Vector3(1.0, 0.24, 0.02), Game.color_mat(Color(0.1, 0.1, 0.1)), false)
	var lt := SpotLight3D.new()
	lt.light_color = Color(0.95, 0.97, 1.0)
	lt.light_energy = 2.0
	lt.spot_range = 7.0
	lt.spot_angle = 60.0
	root.add_child(lt)
	lt.position = cp + Vector3(0, 4.0, 0)
	lt.rotation.x = -PI / 2
	lt.set_meta("base", 2.0)
	lt.set_meta("lens", box(cp + Vector3(0, 4.0, 0), Vector3(2.0, 0.04, 0.3), Game.color_mat(Color(0.95, 0.97, 1.0), true), false))
	info["elec_lights"].append(lt)
	# the shop
	var s := o + Vector3(8.0, 0, 1.0)
	var m := Game.mat("plaster", 1.0)
	box(s + Vector3(1.8, 0.05, 2.0), Vector3(3.6, 0.1, 4.0), Game.mat("tiles", 0.5), false)
	_wall(s, 3.6, true, 3.0, m, [], "brick")
	_wall(s + Vector3(0, 0, 4.0), 3.6, true, 3.0, m, [], "brick")
	_wall(s, 4.0, false, 3.0, m, [[0.3, 1.3, 0.6], [1.8, 2.8]], "brick")    # the door clear of the canopy pillar
	_wall(s + Vector3(3.6, 0, 0), 4.0, false, 3.0, m, [], "brick")
	box(s + Vector3(1.8, 3.05, 2.0), Vector3(3.8, 0.1, 4.2), Game.mat("roof", 1.0), false)
	box(s + Vector3(1.4, 0.5, 1.2), Vector3(0.6, 1.0, 1.8), Game.mat("planks", 1.0))
	box(s + Vector3(2.2, 0.9, 3.65), Vector3(2.2, 1.8, 0.4), Game.mat("metal", 0.5))
	_lamp(s + Vector3(1.8, 2.7, 2.0), 0.9, 4.5, Color(0.9, 0.95, 1.0))
	_cover(s + Vector3(-1.0, 0, 3.8)); _cover(s + Vector3(1.4, 0, 2.4))
	info["vip_spots"].append(s + Vector3(2.6, 0.3, 0.8))
	info["waypoints"].append(cp)
	info["waypoints"].append(s + Vector3(2.6, 0, 1.6))

# ---- our base in the ravine (base defence missions) -------------------------------------------
## Steel roof trusses: a top and bottom chord with zig-zag struts, every few metres.
func _trusses(c: Vector3, w: float, d: float, h: float) -> void:
	var st := Game.color_mat(Color(0.18, 0.19, 0.21))
	var n := int(d / 2.5)
	for i in n:
		var z := (i + 0.5) * d / n
		box(c + Vector3(w / 2, h - 0.12, z), Vector3(w, 0.12, 0.12), st, false)
		box(c + Vector3(w / 2, h - 0.95, z), Vector3(w, 0.1, 0.1), st, false)
		var segs := int(w / 1.2)
		for k in segs:
			var x := (k + 0.5) * w / segs
			var strut := box(c + Vector3(x, h - 0.53, z), Vector3(0.08, 1.0, 0.08), st, false)
			strut.rotation.z = 0.75 if k % 2 == 0 else -0.75
	# skylights: pale strips of sky in the roof
	for i in 2:
		box(c + Vector3(w * (0.3 + i * 0.4), h - 0.02, d / 2), Vector3(1.2, 0.03, d * 0.7), Game.color_mat(Color(0.35, 0.4, 0.5), true), false)

## The hangar: a wide open gate, an empty floor, workbenches and fuel drums.
func _hangar(o: Vector3) -> void:
	_ground(o, "concrete")
	var c := o + Vector3(0.4, 0, 1.0)
	var w := 11.2
	var d := 10.0
	var h := 6.5
	var m := Game.mat("corrugated", 0.5)
	_wall(c, w, true, h, m, [[1.2, 10.0]], "metal")
	_wall(c + Vector3(0, 0, d), w, true, h, m, [[4.8, 6.4]], "metal")
	_wall(c, d, false, h, m, [[4.0, 5.4]], "metal")
	_wall(c + Vector3(w, 0, 0), d, false, h, m, [], "metal")
	box(c + Vector3(w / 2, h + 0.05, d / 2), Vector3(w + 0.4, 0.1, d + 0.4), m, false)
	box(c + Vector3(w / 2, 0.03, d / 2), Vector3(w - 0.4, 0.02, d - 0.4), Game.color_mat(Color(0.75, 0.62, 0.1)), false)   # stripes
	_exterior(c, w, d, h, "metal")
	# the gate's frame in yellow and black, a number over it
	for k in 9:
		box(c + Vector3(1.2 + k * 1.1 + 0.55, 2.35, -0.17), Vector3(0.55, 0.22, 0.04), Game.color_mat(Color(0.85, 0.7, 0.1)) if k % 2 == 0 else Game.color_mat(Color(0.08, 0.08, 0.08)), false)
	box(c + Vector3(w / 2, 4.5, -0.17), Vector3(1.6, 1.0, 0.04), Game.color_mat(Color(0.85, 0.85, 0.8)), false)
	_trusses(c, w, d, h)
	# (0.72.3: no Sokol any more - Ari: it did not fit, its nose stuck out of the back door, and the
	# workbenches and drums, pushed off its outline by _untangle, ended up outside the walls. Empty.)
	for i in 3:
		_prop("workbench", c + Vector3(0.75, 0, 2.5 + i * 2.4), -PI / 2, false)
	for i in 4:
		_drum(c + Vector3(w - 0.8, 0, 1.5 + i * 0.75))
	for lx in [3.0, 8.0]:
		_lamp(c + Vector3(lx, h - 0.6, d / 2), 1.6, 10.0, Color(0.85, 0.9, 1.0))
	_cover(c + Vector3(2.0, 0, 4.0))
	info["waypoints"].append(c + Vector3(w / 2, 0, 2.0))
	info["waypoints"].append(c + Vector3(3.0, 0, d - 1.5))

## Barracks: a long low building, bunks, lockers, a light left on.
func _barracks(o: Vector3) -> void:
	_ground(o, "concrete")
	var c := o + Vector3(0.8, 0, 3.0)
	var w := 10.4
	var d := 5.6
	var h := 3.0
	var m := Game.mat("concrete", 0.5)
	box(c + Vector3(w / 2, 0.05, d / 2), Vector3(w, 0.1, d), Game.mat("tiles", 0.5), false)
	_wall(c, w, true, h, m, [[1.0, 2.0, 0.9], [4.5, 5.9], [8.0, 9.0, 0.9]], "brick")
	_wall(c + Vector3(0, 0, d), w, true, h, m, [[1.5, 2.5, 0.9], [5.0, 6.0, 0.9], [8.0, 9.0, 0.9]], "brick")
	_wall(c, d, false, h, m, [[2.0, 3.4]], "brick")
	_wall(c + Vector3(w, 0, 0), d, false, h, m, [], "brick")
	box(c + Vector3(w / 2, h + 0.05, d / 2), Vector3(w + 0.3, 0.1, d + 0.3), Game.mat("roof", 1.0), false)
	_exterior(c, w, d, h, "concrete")
	# a little roof over the door, a lamp under it, a step
	box(c + Vector3(5.2, 2.55, -0.7), Vector3(2.2, 0.1, 1.2), Game.mat("roof", 1.0), false)
	for px in [4.25, 6.15]:
		box(c + Vector3(px, 1.25, -1.2), Vector3(0.1, 2.5, 0.1), Game.color_mat(Color(0.3, 0.32, 0.34), false, 0.5, 0.5), false)
	_lamp(c + Vector3(5.2, 2.35, -0.5), 0.6, 4.0, Color(0.9, 0.95, 1.0))
	for i in 4:
		box(c + Vector3([1.2, 3.7, 6.2, 8.6][i], 0.6, d - 1.0), Vector3(0.9, 1.2, 1.9), Game.color_mat(Color(0.3, 0.33, 0.28)))    # (the last one off the wall: the corner by it was too narrow)
		box(c + Vector3(1.2 + i * 2.6, 0.9, 0.5), Vector3(0.8, 1.8, 0.45), Game.mat("metal", 0.5))
	_lamp(c + Vector3(w / 2, 2.7, d / 2), 0.9, 6.0, Color(0.9, 0.95, 1.0))
	_cover(c + Vector3(5.2, 0, -1.0)); _cover(c + Vector3(3.0, 0, 2.6))
	info["waypoints"].append(c + Vector3(w / 2, 0, d / 2))
	info["vip_spots"].append(c + Vector3(9.65, 0.3, d - 1.0))

## The radar: a steel lattice tower with the dish and a hut at its foot.
func _radar_tower(o: Vector3) -> void:
	_ground(o, "concrete")
	var b := o + Vector3(BLOCK / 2, 0, BLOCK / 2)
	var st := Game.color_mat(Color(0.35, 0.37, 0.4))
	for sx in [-1.2, 1.2]:
		for sz in [-1.2, 1.2]:
			box(b + Vector3(sx, 4.0, sz), Vector3(0.18, 8.0, 0.18), st)
	for k in 4:
		box(b + Vector3(0, 1.5 + k * 2.0, 0), Vector3(2.6, 0.1, 2.6), st, false)
	box(b + Vector3(0, 8.1, 0), Vector3(3.0, 0.2, 3.0), st)
	var dish := cyl(b + Vector3(0, 9.4, 0), 2.6, 0.5, 1.0, Game.color_mat(Color(0.85, 0.86, 0.88)), false, 16)
	dish.rotation.x = 0.6
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.1, 0.1)
	lamp.light_energy = 1.2
	lamp.omni_range = 4.0
	lamp.set_meta("flicker", true)
	root.add_child(lamp)
	lamp.position = b + Vector3(0, 10.2, 0)
	info["lights"].append(lamp)
	var hut := o + Vector3(1.0, 0, 1.0)
	_wall(hut, 3.0, true, 2.6, Game.mat("concrete", 0.5), [[1.0, 2.2]], "brick")
	_wall(hut + Vector3(0, 0, 2.6), 3.0, true, 2.6, Game.mat("concrete", 0.5), [], "brick")
	_wall(hut, 2.6, false, 2.6, Game.mat("concrete", 0.5), [], "brick")
	_wall(hut + Vector3(3.0, 0, 0), 2.6, false, 2.6, Game.mat("concrete", 0.5), [[1.0, 1.8, 1.0]], "brick")
	box(hut + Vector3(1.5, 2.65, 1.3), Vector3(3.4, 0.1, 3.0), Game.mat("corrugated", 0.5), false)
	box(hut + Vector3(1.5, 0.5, 2.0), Vector3(2.0, 1.0, 0.6), Game.mat("metal", 0.5))
	_cover(b + Vector3(2.2, 0, 0)); _cover(b + Vector3(-2.2, 0, 0))
	info["waypoints"].append(b + Vector3(0, 0, 3.0))
	# (0.7x Radarová stanice) the console in the hut switches the radar back on; the dish turns then
	if not info.has("radar_switch"):
		info["radar_switch"] = hut + Vector3(1.5, 0.3, 1.25)
		info["radar_dish"] = dish

## Sandbags and a gun position at the edge of the base.
func _sandbags(o: Vector3) -> void:
	_ground(o, "dirt")
	for i in 3:
		var p := _jit(o, 2.0)
		var yaw := rng.randf() * TAU
		_prop("sandbags", p, yaw, false)
		if rng.randf() < 0.5:
			# a corner: a second wall at a right angle
			_prop("sandbags", p + Vector3(cos(yaw), 0, -sin(yaw)) * 1.7 + Vector3(sin(yaw), 0, cos(yaw)) * 1.3, yaw + PI / 2, false)
		_cover(p + Vector3(cos(yaw + PI / 2), 0, -sin(yaw + PI / 2)) * 1.0)
	_crate(_jit(o, 2.0), 0.9)
	if rng.randf() < 0.6:
		_drum(_jit(o, 1.5))
	info["waypoints"].append(o + Vector3(BLOCK / 2, 0, BLOCK / 2))

# ---- furniture (own pieces; boxes with a little detail) -----------------------------------------
## Furniture (0.55: made of more than one block each): @a p the middle of the foot, @a yaw turns it.
func _at(p: Vector3, yaw: float, l: Vector3) -> Vector3:
	return p + Basis(Vector3.UP, yaw) * l

func _sofa(p: Vector3, yaw: float, col: Color) -> void:
	var m := Game.color_mat(col)
	var m2 := Game.color_mat(col.lightened(0.12))
	var dark := Game.color_mat(col.darkened(0.45))
	box(_at(p, yaw, Vector3(0, 0.23, 0)), Vector3(1.96, 0.3, 0.86), m, true, yaw)            # the frame (solid)
	box(_at(p, yaw, Vector3(0, 0.04, 0)), Vector3(1.86, 0.08, 0.76), dark, false, yaw)       # the dark gap under it
	for sx in [-0.43, 0.43]:
		box(_at(p, yaw, Vector3(sx, 0.45, -0.07)), Vector3(0.84, 0.15, 0.64), m2, false, yaw)    # seat cushions
		box(_at(p, yaw, Vector3(sx, 0.68, 0.2)), Vector3(0.82, 0.42, 0.16), m2, false, yaw)      # back cushions
	box(_at(p, yaw, Vector3(0, 0.62, 0.35)), Vector3(1.96, 0.5, 0.16), m, true, yaw)           # the back (0.70: solid)
	for sx in [-0.9, 0.9]:
		box(_at(p, yaw, Vector3(sx, 0.55, 0)), Vector3(0.16, 0.36, 0.86), m, false, yaw)        # arms

func _tv_unit(p: Vector3, yaw: float) -> void:
	var wood := Game.mat("planks", 1.0)
	var dark := Game.color_mat(Color(0.12, 0.1, 0.09))
	# a low sideboard with two doors, the old box television on it
	box(_at(p, yaw, Vector3(0, 0.3, 0)), Vector3(1.6, 0.6, 0.45), wood, true, yaw)
	box(_at(p, yaw, Vector3(0, 0.3, -0.226)), Vector3(0.012, 0.5, 0.01), dark, false, yaw)
	for sx in [-0.08, 0.08]:
		box(_at(p, yaw, Vector3(sx, 0.42, -0.235)), Vector3(0.03, 0.08, 0.03), Game.color_mat(Color(0.7, 0.65, 0.5), false, 0.6, 0.4), false, yaw)
	box(_at(p, yaw, Vector3(0.15, 0.85, 0.02)), Vector3(0.66, 0.5, 0.42), Game.color_mat(Color(0.16, 0.15, 0.14)), true, yaw)      # the set
	var tv := box(_at(p, yaw, Vector3(0.12, 0.86, -0.195)), Vector3(0.5, 0.38, 0.02), Game.color_mat(Color(0.05, 0.08, 0.1)), false, yaw)
	tv.set_meta("screen", true)
	box(_at(p, yaw, Vector3(0.4, 0.75, -0.195)), Vector3(0.06, 0.18, 0.02), Game.color_mat(Color(0.3, 0.3, 0.3)), false, yaw)     # knobs
	cyl(_at(p, yaw, Vector3(-0.5, 0.75, 0.0)), 0.07, 0.1, 0.3, Game.color_mat(Color(0.6, 0.5, 0.3)), false, 8)                    # a vase
	var glow := OmniLight3D.new()
	glow.light_color = Color(0.5, 0.65, 1.0)
	glow.light_energy = 0.5
	glow.omni_range = 3.0
	glow.set_meta("flicker", true)
	glow.set_meta("tv", true)       # (2026-11-27: zhasne při výpadku proudu)
	root.add_child(glow)
	glow.position = _at(p, yaw, Vector3(0.12, 0.9, -0.6))
	info["lights"].append(glow)

func _bookshelf(p: Vector3, yaw: float) -> void:
	var wood := Game.mat("planks", 1.0)
	box(_at(p, yaw, Vector3(0, 1.0, 0.08)), Vector3(1.6, 2.0, 0.19), wood, true, yaw)        # the back half (solid)
	for sx in [-0.78, 0.78]:
		box(_at(p, yaw, Vector3(sx, 1.0, -0.09)), Vector3(0.04, 2.0, 0.17), wood, false, yaw)
	var cols := [Color(0.5, 0.15, 0.12), Color(0.15, 0.25, 0.45), Color(0.6, 0.55, 0.3), Color(0.2, 0.35, 0.2), Color(0.35, 0.28, 0.22)]
	for k in 4:
		var y0 := 0.14 + k * 0.46
		box(_at(p, yaw, Vector3(0, y0, -0.09)), Vector3(1.52, 0.035, 0.17), wood, false, yaw)
		# books: a few blocks of different heights and colours on each shelf
		var x := -0.72
		var j := 0
		while x < 0.66:
			var bw := rng.randf_range(0.18, 0.42)
			var bh := rng.randf_range(0.24, 0.36)
			if x + bw > 0.74:
				bw = 0.74 - x
			if rng.randf() < 0.82:
				box(_at(p, yaw, Vector3(x + bw / 2, y0 + 0.018 + bh / 2, -0.07)), Vector3(bw - 0.01, bh, 0.14), Game.color_mat(cols[(k + j) % cols.size()]), false, yaw)
			x += bw
			j += 1
	box(_at(p, yaw, Vector3(0, 1.985, -0.09)), Vector3(1.52, 0.03, 0.17), wood, false, yaw)

func _kitchen(p: Vector3, along_x: bool, length: float) -> void:
	# a counter along a wall (doors, handles, a sink, a stove with its rings), a tall fridge at its end
	var top := Game.color_mat(Color(0.75, 0.72, 0.65))
	var cab := Game.mat("planks", 1.0)
	var dark := Game.color_mat(Color(0.1, 0.1, 0.1))
	var steel := Game.color_mat(Color(0.7, 0.72, 0.74), false, 0.7, 0.35)
	var u := Vector3(1, 0, 0) if along_x else Vector3(0, 0, 1)
	var sz := Vector3(length, 0.86, 0.6) if along_x else Vector3(0.6, 0.86, length)
	box(p + Vector3(0, 0.43, 0), sz, cab)
	box(p + Vector3(0, 0.89, 0), sz + Vector3(0.04, -0.82, 0.04), top, false)
	box(p + Vector3(0, 0.07, 0), (Vector3(length - 0.02, 0.12, 0.62) if along_x else Vector3(0.62, 0.12, length - 0.02)), dark, false)       # the plinth under it
	# door lines and handles on both long sides (the wall hides one of them)
	var doors := maxi(1, int(length / 0.6))
	for i in doors:
		var cu := -length / 2 + (i + 0.5) * length / doors
		for side in [-1.0, 1.0]:
			var face := (Vector3(0, 0, 0.301 * side) if along_x else Vector3(0.301 * side, 0, 0))
			if i > 0:
				box(p + u * (cu - length / doors / 2) + face + Vector3(0, 0.48, 0), (Vector3(0.012, 0.7, 0.01) if along_x else Vector3(0.01, 0.7, 0.012)), dark, false)
			box(p + u * (cu + 0.18) + face * 1.03 + Vector3(0, 0.74, 0), (Vector3(0.12, 0.025, 0.02) if along_x else Vector3(0.02, 0.025, 0.12)), steel, false)
	# the sink with its tap, the stove with four rings
	var sk := p + u * (length / 4)
	box(sk + Vector3(0, 0.9, 0), Vector3(0.44, 0.04, 0.36) if along_x else Vector3(0.36, 0.04, 0.44), steel, false)
	box(sk + Vector3(0, 0.905, 0), Vector3(0.36, 0.04, 0.28) if along_x else Vector3(0.28, 0.04, 0.36), dark, false)
	cyl(sk + Vector3(0, 1.0, 0) + (Vector3(0, 0, 0.2) if along_x else Vector3(0.2, 0, 0)), 0.015, 0.015, 0.2, steel, false, 6)
	var st := p - u * (length / 4)
	box(st + Vector3(0, 0.9, 0), Vector3(0.5, 0.03, 0.5), dark, false)
	for rx in [-0.11, 0.11]:
		for rz in [-0.11, 0.11]:
			cyl(st + Vector3(rx, 0.92, rz), 0.07, 0.07, 0.01, Game.color_mat(Color(0.25, 0.25, 0.25)), false, 10)
	var end := p + u * (length / 2 + 0.4)
	box(end + Vector3(0, 0.95, 0), Vector3(0.7, 1.9, 0.65), Game.color_mat(Color(0.88, 0.88, 0.84)))     # fridge
	for side in [-1.0, 1.0]:
		var fface := (Vector3(0, 0, 0.326 * side) if along_x else Vector3(0.326 * side, 0, 0))
		box(end + fface + Vector3(0, 1.25, 0), (Vector3(0.66, 0.012, 0.01) if along_x else Vector3(0.01, 0.012, 0.66)), Game.color_mat(Color(0.55, 0.55, 0.52)), false)
		box(end + fface * 1.04 + u * 0.24 + Vector3(0, 1.0, 0), (Vector3(0.025, 0.3, 0.025)), steel, false)

## A table: the top on four legs (the top stops you, the legs do not).
func _table(p: Vector3, size: Vector2, yaw := 0.0, mat: Material = null, hgt := 0.76) -> void:
	var m: Material = mat if mat else Game.mat("planks", 1.0)
	box(_at(p, yaw, Vector3(0, hgt - 0.03, 0)), Vector3(size.x, 0.06, size.y), m, true, yaw)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			box(_at(p, yaw, Vector3(sx * (size.x / 2 - 0.07), (hgt - 0.06) / 2, sz * (size.y / 2 - 0.07))), Vector3(0.06, hgt - 0.06, 0.06), m, false, yaw)

## A chair facing @a yaw (its back behind it).
func _house_chair(p: Vector3, yaw := 0.0, mat: Material = null) -> void:
	var m: Material = mat if mat else Game.mat("planks", 1.0)
	box(_at(p, yaw, Vector3(0, 0.44, 0)), Vector3(0.42, 0.05, 0.42), m, true, yaw)
	for sx in [-0.18, 0.18]:
		for sz in [-0.18, 0.18]:
			box(_at(p, yaw, Vector3(sx, 0.21, sz)), Vector3(0.04, 0.42, 0.04), m, false, yaw)
	box(_at(p, yaw, Vector3(0, 0.72, 0.19)), Vector3(0.42, 0.5, 0.04), m, true, yaw)

## A bed: the frame, the mattress, a pillow, a blanket over two thirds, the headboard.
func _bed(p: Vector3, yaw: float, col: Color, single := true) -> void:
	var wood := Game.mat("planks", 1.0)
	var w := 1.0 if single else 1.6
	box(_at(p, yaw, Vector3(0, 0.17, 0)), Vector3(w, 0.34, 2.0), wood, true, yaw)
	box(_at(p, yaw, Vector3(0, 0.42, 0)), Vector3(w - 0.08, 0.16, 1.92), Game.color_mat(Color(0.82, 0.8, 0.74)), false, yaw)
	box(_at(p, yaw, Vector3(0, 0.52, 0.32)), Vector3(w - 0.04, 0.06, 1.3), Game.color_mat(col), false, yaw)
	for k in (1 if single else 2):
		var px := 0.0 if single else (-0.38 + k * 0.76)
		box(_at(p, yaw, Vector3(px, 0.55, -0.72)), Vector3(0.55, 0.1, 0.32), Game.color_mat(Color(0.9, 0.88, 0.84)), false, yaw)
	box(_at(p, yaw, Vector3(0, 0.55, -1.02)), Vector3(w + 0.04, 1.1, 0.06), wood, false, yaw)

## A wardrobe: two doors, two handles.
func _wardrobe(p: Vector3, yaw: float) -> void:
	var wood := Game.mat("planks", 1.0)
	var dark := Game.color_mat(Color(0.12, 0.1, 0.09))
	box(_at(p, yaw, Vector3(0, 1.0, 0)), Vector3(1.4, 2.0, 0.6), wood, true, yaw)
	box(_at(p, yaw, Vector3(0, 1.02, -0.301)), Vector3(0.012, 1.84, 0.01), dark, false, yaw)
	for sx in [-0.06, 0.06]:
		box(_at(p, yaw, Vector3(sx, 1.05, -0.315)), Vector3(0.025, 0.16, 0.03), Game.color_mat(Color(0.7, 0.65, 0.5), false, 0.6, 0.4), false, yaw)
	box(_at(p, yaw, Vector3(0, 2.02, 0)), Vector3(1.46, 0.05, 0.64), wood, false, yaw)

func _rug(p: Vector3, size: Vector2, col: Color) -> void:
	box(p + Vector3(0, 0.115, 0), Vector3(size.x, 0.01, size.y), Game.color_mat(col), false)

# ---- town: a shop, the pub, a park, a car park -----------------------------------------------
## The corner shop: a glass front, aisles of shelves, the till, a store room with a stair to the roof.
func _shop(o: Vector3) -> void:
	_ground(o, "concrete")
	var c := o + Vector3(0.6, 0, 1.5)
	var w := 10.8
	var d := 9.0
	var h := 3.4
	var m := Game.mat("plaster", 1.0)
	box(c + Vector3(w / 2, 0.05, d / 2), Vector3(w, 0.1, d), Game.mat("tiles", 0.5), false)
	_wall(c, w, true, h, m, [[0.6, 3.2, 0.5], [3.8, 5.4], [6.0, 9.6, 0.5]], "brick")
	# the back door leads into the store room (0.57: it was at the top of the roof stair)
	_wall(c + Vector3(0, 0, d), w, true, h, m, [[6.0, 7.5]], "brick")
	_wall(c, d, false, h, m, [[1.5, 3.0, 1.0]], "brick")
	_wall(c + Vector3(w, 0, 0), d, false, h, m, [], "brick")
	_wall(c + Vector3(0, 0, 6.4), w - 2.4, true, h, m, [[3.6, 5.1]], "brick")      # store room behind
	# roof with a hole for the stair, a low parapet up there
	var rh := h + 0.1
	box(c + Vector3((w - 2.2) / 2, h - 0.05, d / 2), Vector3(w - 2.2, 0.3, d), Game.mat("concrete", 0.5))
	box(c + Vector3(w - 1.1, h - 0.05, 0.9), Vector3(2.2, 0.3, 1.8), Game.mat("concrete", 0.5))
	_stairs(c + Vector3(w - 1.1, 0, d - 0.4 - 5.6), c + Vector3(w - 1.1, rh, d - 0.4), 1.9, Game.mat("concrete", 0.5))
	for side in [[Vector3(w / 2, rh + 0.4, -0.05), Vector3(w, 0.8, 0.15)], [Vector3(w / 2, rh + 0.4, d + 0.05), Vector3(w, 0.8, 0.15)], [Vector3(-0.05, rh + 0.4, d / 2), Vector3(0.15, 0.8, d)], [Vector3(w + 0.05, rh + 0.4, d / 2), Vector3(0.15, 0.8, d)]]:
		box(c + side[0], side[1], Game.mat("concrete", 0.5))
	_shop_rail(c, w, d, rh)
	# aisles
	var goods := [Color(0.8, 0.2, 0.15), Color(0.2, 0.5, 0.8), Color(0.9, 0.75, 0.2), Color(0.3, 0.6, 0.3)]
	var shelf_m := Game.color_mat(Color(0.7, 0.72, 0.74), false, 0.4, 0.5)
	for k in 3:
		var ax := c + Vector3(1.8 + k * 2.4, 0.1, 3.4)
		# 0.61: the back panel and the plinth end inside the end boards (they used to end flush with
		# their outer face and the two surfaces flickered), the end boards are a touch wider than the plinth
		box(ax + Vector3(0, 0.8, 0), Vector3(0.36, 1.6, 3.1), Game.mat("metal", 0.5))          # the back panel (solid)
		box(ax + Vector3(0, 0.06, 0), Vector3(0.72, 0.12, 3.1), Game.color_mat(Color(0.2, 0.2, 0.22)), false)
		for zz in [-1.58, 1.58]:
			box(ax + Vector3(0, 0.82, zz), Vector3(0.76, 1.64, 0.04), shelf_m, true)         # the ends (0.70: solid)
		for lv in 4:
			var ly := 0.14 + lv * 0.44
			box(ax + Vector3(0, ly, 0), Vector3(0.74, 0.025, 3.12), shelf_m, false)
			# goods: packets and tins of different sizes, a few gaps where they were taken
			for sd in [-1.0, 1.0]:
				var zz := -1.5
				var j := 0
				while zz < 1.45:
					var gw := rng.randf_range(0.18, 0.4)
					var gh := rng.randf_range(0.14, 0.3)
					if zz + gw > 1.54:
						gw = 1.54 - zz          # the last packet stays on the shelf, not through the end board
					if rng.randf() < 0.85 and lv < 4 and gw > 0.1:
						box(ax + Vector3(sd * 0.27, ly + 0.012 + gh / 2, zz + gw / 2), Vector3(0.16, gh, gw - 0.02), Game.color_mat(goods[(k + lv + j) % 4].darkened(rng.randf() * 0.3)), false)
					zz += gw
					j += 1
		_cover(ax + Vector3(0.9, 0, 0))
	box(c + Vector3(w - 2.0, 0.55, 1.2), Vector3(1.6, 0.9, 0.7), Game.mat("planks", 1.0))      # till
	box(c + Vector3(w - 2.0, 1.02, 1.2), Vector3(1.7, 0.04, 0.8), Game.color_mat(Color(0.75, 0.72, 0.65)), false)
	box(c + Vector3(w - 2.4, 1.15, 1.25), Vector3(0.4, 0.2, 0.35), Game.color_mat(Color(0.2, 0.2, 0.22)), false)          # the register
	box(c + Vector3(w - 2.4, 1.32, 1.35), Vector3(0.28, 0.16, 0.04), Game.color_mat(Color(0.2, 0.45, 0.3), true), false)
	# the drinks fridge along the side wall by the till (not on the foot of the stair), its glass still lit
	box(c + Vector3(w - 0.5, 1.0, 1.35), Vector3(0.7, 1.9, 2.4), Game.color_mat(Color(0.85, 0.85, 0.85)))
	box(c + Vector3(w - 0.87, 1.05, 1.35), Vector3(0.02, 1.5, 2.2), Game.color_mat(Color(0.6, 0.75, 0.8), true), false)
	# the sign over the shop window
	box(c + Vector3(w / 2, 2.8, -0.2), Vector3(6.0, 0.7, 0.08), Game.color_mat(Color(0.12, 0.3, 0.5)), false)
	box(c + Vector3(w / 2, 2.8, -0.245), Vector3(4.4, 0.24, 0.02), Game.color_mat(Color(0.9, 0.85, 0.6), true), false)
	# (Ari 30. 11.) the third crate sat in the storeroom doorway - it goes on top of the middle one
	_crate(c + Vector3(1.0, 0, 7.6), 0.9)
	_crate(c + Vector3(2.3, 0, 7.6), 0.9)
	_crate(c + Vector3(2.3, 0.9, 7.6), 0.8)
	_lamp(c + Vector3(3.0, h - 0.4, 3.0), 1.0, 7.0, Color(0.95, 0.98, 1.0))
	_lamp(c + Vector3(7.0, h - 0.4, 3.0), 1.0, 7.0, Color(0.95, 0.98, 1.0))
	info["waypoints"].append(c + Vector3(4.5, 0, 1.5))
	info["waypoints"].append(c + Vector3(3.0, 0, 7.6))
	info["waypoints"].append(c + Vector3(4.0, rh, 3.0))
	info["vip_spots"].append(c + Vector3(1.0, 0.3, 8.2))

## 2026-11-13: the stair hole in the shop roof had no rail (from the roof you fell 3.4 m down the
## stairwell) and the roof had no parapet on the side of the stair. A low parapet round the hole,
## open at the top of the stair (you step off it sideways onto the roof). The saved shop tile
## (dilky/shop/shop.json) has the same rail and parapet as its own boxes.
func _shop_rail(c: Vector3, w: float, d: float, rh: float) -> void:
	# a low concrete parapet like the one round the roof's edge
	var cm := Game.mat("concrete", 0.5)
	var hx := w - 2.2
	var z_top := d - 2.1          # from here to the back wall the side stays open: the way off the stair
	box(c + Vector3(hx - 0.075, rh + 0.4, (1.8 + z_top) / 2), Vector3(0.15, 0.8, z_top - 1.8), cm)
	box(c + Vector3(hx + 1.1, rh + 0.4, 1.8 - 0.075), Vector3(2.2, 0.8, 0.15), cm)

## The pub: tables and chairs, the bar, a kitchen behind it, a beer garden with benches outside.
func _pub(o: Vector3) -> void:
	_ground(o, "grass")
	var c := o + Vector3(0.8, 0, 0.8)
	var w := 10.4
	var d := 7.4
	var h := 3.2
	var m := Game.mat("plaster", 0.5)
	box(c + Vector3(w / 2, 0.05, d / 2), Vector3(w, 0.1, d), Game.mat("planks", 0.5), false)
	_wall(c, w, true, h, m, [[0.8, 2.2, 0.9], [3.2, 4.7], [6.0, 7.5, 0.9]], "brick")
	_wall(c + Vector3(0, 0, d), w, true, h, m, [[1.5, 2.5, 0.9], [8.2, 9.7]], "brick")
	_wall(c, d, false, h, m, [[2.5, 4.0, 0.9]], "brick")
	_wall(c + Vector3(w, 0, 0), d, false, h, m, [[2.0, 3.5, 0.9]], "brick")
	_wall(c + Vector3(7.6, 0, 0), d, false, h, Game.mat("tiles", 0.5), [[4.6, 6.1]], "brick")    # kitchen
	box(c + Vector3(w / 2, h + 0.05, d / 2), Vector3(w + 0.3, 0.1, d + 0.3), Game.mat("roof", 1.0), false)
	var rf := _prop("house_roof", c + Vector3(w / 2, h, d / 2), 0.0, false)
	rf.scale = Vector3(w / 8.0, 0.9, d / 6.0)
	# the bar
	box(c + Vector3(6.6, 0.55, 3.2), Vector3(0.7, 1.1, 4.0), Game.mat("planks", 1.0))
	for k in 3:
		cyl(c + Vector3(7.25, 1.3, 1.6 + k * 0.5), 0.05, 0.05, 0.5, Game.color_mat(Color(0.75, 0.7, 0.6)), false, 6)
	# tables
	for ix in 2:
		for iz in 2:
			var tp := c + Vector3(1.6 + ix * 2.6, 0.1, 1.8 + iz * 2.8)
			_table(tp, Vector2(1.2, 0.8))
			for sx in [-0.8, 0.8]:
				_house_chair(tp + Vector3(sx, 0, 0), -PI / 2 if sx < 0 else PI / 2)
	_kitchen(c + Vector3(9.8, 0.1, 2.4), false, 2.6)
	# beer garden
	for i in 2:
		var bp := o + Vector3(2.5 + i * 5.0, 0, 10.4)
		box(bp + Vector3(0, 0.75, 0), Vector3(2.0, 0.06, 0.7), Game.mat("planks", 1.0))
		for sz in [-0.6, 0.6]:
			box(bp + Vector3(0, 0.45, sz), Vector3(2.0, 0.06, 0.3), Game.mat("planks", 1.0))    # 0.72.6: solid, it used to float
		# 0.72.6: the legs (the set used to hang in the air): a board under each end of the table,
		# a rail between them, two legs under each bench
		for sx in [-0.8, 0.8]:
			box(bp + Vector3(sx, 0.36, 0), Vector3(0.06, 0.72, 0.56), Game.mat("planks", 1.0), false)
			for sz in [-0.6, 0.6]:
				box(bp + Vector3(sx, 0.21, sz), Vector3(0.06, 0.42, 0.24), Game.mat("planks", 1.0), false)
		box(bp + Vector3(0, 0.22, 0), Vector3(1.54, 0.06, 0.08), Game.mat("planks", 1.0), false)
		cyl(bp + Vector3(0, 1.2, 0), 0.03, 0.03, 2.4, Game.color_mat(Color(0.8, 0.8, 0.8)), false, 6)
		cyl(bp + Vector3(0, 2.4, 0), 0.0, 1.4, 0.5, Game.color_mat(Color(0.75, 0.15, 0.12)), false, 8)
	_lamp(c + Vector3(3.5, 2.8, 3.5), 1.0, 6.5)
	_lamp(c + Vector3(9.0, 2.8, 3.0), 0.7, 4.0, Color(0.95, 0.98, 1.0))
	info["sounds"].append({"name": "static", "pos": c + Vector3(6.6, 1.4, 1.5), "db": -22.0})    # the radio behind the bar
	_cover(c + Vector3(6.0, 0, 3.2)); _cover(c + Vector3(1.6, 0, 1.0)); _cover(o + Vector3(2.5, 0, 11.4))
	info["waypoints"].append(c + Vector3(3.0, 0, 3.5))
	info["vip_spots"].append(c + Vector3(9.4, 0.3, 6.2))

## A town park: crossing paths, flower beds, trees, benches, an iron railing, a dry fountain.
func _park(o: Vector3) -> void:
	_ground(o, "grass")
	_grass(o, 500, "grass", 0.3, 0.6)
	box(o + Vector3(BLOCK / 2, 0.02, BLOCK / 2), Vector3(2.2, 0.03, BLOCK), Game.mat("dirt", 0.5), false)
	box(o + Vector3(BLOCK / 2, 0.025, BLOCK / 2), Vector3(BLOCK, 0.03, 2.2), Game.mat("dirt", 0.5), false)
	# the dry fountain: a basin, the column, the bowl at the top
	cyl(o + Vector3(BLOCK / 2, 0.35, BLOCK / 2), 1.6, 1.7, 0.7, Game.mat("concrete", 0.5), true, 12)
	cyl(o + Vector3(BLOCK / 2, 0.72, BLOCK / 2), 1.3, 1.3, 0.04, Game.mat("water", 0.4), false, 12)
	cyl(o + Vector3(BLOCK / 2, 1.2, BLOCK / 2), 0.18, 0.28, 1.0, Game.mat("concrete", 0.5), false, 8)
	cyl(o + Vector3(BLOCK / 2, 1.75, BLOCK / 2), 0.55, 0.2, 0.2, Game.mat("concrete", 0.5), false, 10)
	for q in 4:
		var qp := o + Vector3(3.0 if q % 2 == 0 else 9.0, 0, 3.0 if q < 2 else 9.0)
		_prop("flower_bed", qp, (q % 2) * PI / 2, false)
		var tp := qp + Vector3(1.8 if q % 2 == 0 else -1.8, 0, -1.8 if q < 2 else 1.8)
		var t := _tree(tp, ["tree_oak", "tree_oak2", "tree_birch", "tree_oak"])
		t.scale *= 0.8
	# benches along the paths between the flower beds, the seat facing the path
	# (the bench model sits facing -z; 0.57: they used to stand in the fountain)
	for b in [[Vector3(4.62, 0, 2.9), -PI / 2], [Vector3(7.38, 0, 9.1), PI / 2], [Vector3(9.1, 0, 4.62), PI], [Vector3(2.9, 0, 7.38), 0.0]]:
		_prop("bench", o + (b[0] as Vector3), float(b[1]), false)
	_prop("litter_bin", o + Vector3(4.7, 0, 4.0), -PI / 2, false)
	_prop("litter_bin", o + Vector3(7.3, 0, 8.0), PI / 2, false)
	for lp in [Vector3(4.6, 0, 4.6), Vector3(7.4, 0, 7.4)]:
		cyl(o + lp + Vector3(0, 1.6, 0), 0.05, 0.07, 3.2, Game.color_mat(Color(0.12, 0.12, 0.13)), true, 6)
		_lamp(o + lp + Vector3(0, 3.25, 0), 0.9, 6.0, Color(1.0, 0.85, 0.6))
	# the railing along two sides, gaps at the paths
	for side in 2:
		for k in 5:
			var t := 0.4 + k * 2.4
			if t > 4.5 and t < 7.5:
				continue
			var fp := o + (Vector3(t + 1.0, 0, 0.15) if side == 0 else Vector3(0.15, 0, t + 1.0))
			_breakable_model(_prop("railing", fp, 0.0 if side == 0 else PI / 2, false), "wood")
	_cover(o + Vector3(BLOCK / 2 + 2.2, 0, BLOCK / 2)); _cover(o + Vector3(BLOCK / 2 - 2.2, 0, BLOCK / 2))
	info["waypoints"].append(o + Vector3(BLOCK / 2, 0, 2.0))

## A car park: painted bays, two rows of cars, lamp posts, a ticket kiosk.
func _parking(o: Vector3) -> void:
	_ground(o, "asphalt")
	var line := Game.color_mat(Color(0.85, 0.85, 0.8))
	var fr: String = _front.get(_cell, "")      # (2026-12-09: the way in from the main street)
	var open_row := 1.8 if fr == "n" else (10.2 if fr == "s" else -1.0)
	for row in [1.8, 10.2]:
		for k in 6:
			var gate: bool = row == open_row and k in [1, 2]
			if not (row == open_row and k == 2):
				box(o + Vector3(0.6 + k * 2.2, 0.04, row), Vector3(0.1, 0.01, 3.4), line, false)
			if gate:
				continue
			if k < 5 and rng.randf() < 0.6:
				var cp := o + Vector3(1.7 + k * 2.2, 0, row)
				_prop(["car_blue", "car_red", "car_beige"][rng.randi() % 3], cp, (0.0 if row < 5 else PI) + rng.randf_range(-0.08, 0.08))
	for lp in [Vector3(1.0, 0, 6.0), Vector3(11.0, 0, 6.0)]:
		if (fr == "w" and lp.x < 5) or (fr == "e" and lp.x > 5):
			continue
		cyl(o + lp + Vector3(0, 2.5, 0), 0.07, 0.09, 5.0, Game.color_mat(Color(0.2, 0.2, 0.22)), true, 6)
		var lens := box(o + lp + Vector3(0, 5.0, 0), Vector3(0.6, 0.1, 0.3), Game.color_mat(Color(1.0, 0.9, 0.7), true), false)
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.8, 0.55)
		l.light_energy = 1.5
		l.omni_range = 10.0
		root.add_child(l)
		l.position = o + lp + Vector3(0, 4.8, 0)
		l.set_meta("base", 1.5)
		l.set_meta("lens", lens)
		info["elec_lights"].append(l)
	box(o + Vector3(6.0, 1.1, 6.0), Vector3(1.4, 2.2, 1.4), Game.color_mat(Color(0.75, 0.75, 0.7)))
	box(o + Vector3(6.0, 2.27, 6.0), Vector3(1.7, 0.12, 1.7), Game.color_mat(Color(0.25, 0.3, 0.4)), false)      # the booth's roof
	box(o + Vector3(6.0, 1.45, 5.29), Vector3(1.0, 0.6, 0.02), Game.color_mat(Color(0.3, 0.4, 0.45), true), false)   # its lit window
	box(o + Vector3(7.0, 0.6, 5.6), Vector3(0.3, 1.2, 0.25), Game.color_mat(Color(0.7, 0.55, 0.1)))          # the ticket machine (overlaptest 27. 11.: by the booth, out of the cars' bumpers)
	box(o + Vector3(7.0, 1.0, 5.47), Vector3(0.2, 0.12, 0.02), Game.color_mat(Color(0.2, 0.6, 0.3), true), false)
	for row in [1.8, 10.2]:
		for k in 5:
			if row == open_row and k in [1, 2]:
				continue
			box(o + Vector3(1.7 + k * 2.2, 0.06, row + (1.4 if row < 5 else -1.4)), Vector3(1.0, 0.12, 0.2), Game.mat("concrete", 0.5), false)   # wheel stops
	info["waypoints"].append(o + Vector3(6.0, 0, 4.0))
	info["waypoints"].append(o + Vector3(6.0, 0, 8.0))

# ---- polar waste: frozen lakes, ice spires, buried rocks ---------------------------------------
func _icelake(o: Vector3) -> void:
	_ground(o, "snow")
	var c := o + Vector3(BLOCK / 2 + rng.randf_range(-1.5, 1.5), 0, BLOCK / 2 + rng.randf_range(-1.5, 1.5))
	var ice := Game.color_mat(Color(0.55, 0.7, 0.85))
	cyl(c + Vector3(0, 0.03, 0), 4.2, 4.2, 0.03, ice, false, 14)
	cyl(c + Vector3(2.5, 0.031, 1.2), 2.4, 2.4, 0.03, ice, false, 12)
	for k in 5:
		var a := rng.randf() * TAU
		box(c + Vector3(cos(a) * 1.5, 0.05, sin(a) * 1.5), Vector3(rng.randf_range(1.5, 3.0), 0.005, 0.04), Game.color_mat(Color(0.85, 0.92, 1.0)), false, rng.randf() * PI)
	for k in 6:
		var a2 := TAU * k / 6.0 + rng.randf_range(-0.3, 0.3)
		var p := c + Vector3(cos(a2) * 4.8, 0, sin(a2) * 4.8)
		var r := rng.randf_range(0.3, 0.7)
		_rock(p, r, r > 0.5)
	if rng.randf() < 0.6:
		var sp := _prop("ice_shard", c + Vector3(rng.randf_range(-3, 3), 0, 5.2), rng.randf() * TAU, true)
		sp.scale = Vector3.ONE * rng.randf_range(0.7, 1.1)
	info["waypoints"].append(c + Vector3(5.5, 0, 0))

func _icespires(o: Vector3) -> void:
	_ground(o, "snow")
	for i in rng.randi_range(3, 5):
		var p := _jit(o, 2.0)
		var k := rng.randf_range(1.2, 2.2)
		var sp := _prop("ice_shard", p, rng.randf() * TAU, false)
		sp.scale = Vector3(k, k * rng.randf_range(0.9, 1.4), k)
		var r := 0.7 * k
		_cover(p + Vector3(r + 0.7, 0, 0)); _cover(p + Vector3(-r - 0.7, 0, 0))
	for i in 3:
		_rock(_jit(o, 1.0), rng.randf_range(0.5, 1.2))
	info["waypoints"].append(o + Vector3(BLOCK / 2, 0, BLOCK / 2))

## A research hut on the ice: someone was here before us.
func _polar_hut(o: Vector3) -> void:
	_ground(o, "snow")
	var c := o + Vector3(3.0, 0, 3.0)
	var m := Game.color_mat(Color(0.75, 0.25, 0.15))
	box(c + Vector3(3.0, 0.15, 2.5), Vector3(6.0, 0.3, 5.0), Game.mat("planks", 0.5))
	var up := c + Vector3(0, 0.3, 0)
	_wall(up, 6.0, true, 2.6, m, [[2.2, 3.7]], "metal")
	_wall(up + Vector3(0, 0, 5.0), 6.0, true, 2.6, m, [[1.0, 2.0, 0.9], [4.0, 5.0, 0.9]], "metal")
	_wall(up, 5.0, false, 2.6, m, [], "metal")
	_wall(up + Vector3(6.0, 0, 0), 5.0, false, 2.6, m, [[2.0, 3.0, 0.9]], "metal")
	box(c + Vector3(3.0, 3.0, 2.5), Vector3(6.4, 0.15, 5.4), Game.color_mat(Color(0.85, 0.85, 0.85)), false)
	_exterior(up, 6.0, 5.0, 2.6, "hut")
	box(c + Vector3(2.95, 0.08, -0.4), Vector3(1.8, 0.16, 0.6), Game.mat("planks", 1.0), false)     # the step to the door
	box(c + Vector3(2.95, 2.75, -0.55), Vector3(2.0, 0.08, 0.9), Game.color_mat(Color(0.85, 0.85, 0.85)), false)    # over the door
	box(up + Vector3(1.0, 0.5, 4.2), Vector3(1.6, 1.0, 0.7), Game.mat("metal", 0.5))
	cyl(c + Vector3(7.0, 2.5, 4.5), 0.05, 0.05, 5.0, Game.color_mat(Color(0.3, 0.3, 0.3)), false, 6)
	_lamp(up + Vector3(3.0, 2.3, 2.5), 0.8, 5.0, Color(0.95, 0.98, 1.0))
	info["waypoints"].append(up + Vector3(3.0, 0, 2.5))
	info["vip_spots"].append(up + Vector3(5.0, 0.3, 4.0))

## Hides the box meshes (the collision stays) when a real model replaces them.
func _hide_mesh(n: Node3D) -> void:
	if n is MeshInstance3D:
		n.visible = false
	for c in n.get_children():
		if c is MeshInstance3D:
			c.visible = false

func _skyranger(o: Vector3) -> void:
	_ground(o, "grass")
	var c := o + Vector3(BLOCK / 2, 0, 5.0)
	var m := Game.mat("skyranger", 0.5)
	# the team's ride: the Kondor, or before its research the old twin-rotor Čáp
	var heli := String(Net.mission_params.get("transport", "kondor")) == "heli"
	var ship := Game.model("heli" if heli else ("pelikan" if mtype == "mars" else "dropship"))      # 0.57: Mars only by Pelikán
	root.add_child(ship)
	ship.position = c
	ship.add_to_group("our_ship")
	Game.ship_ramp(ship, 0.0)       # (0.7x) shut while landing / the prep inside; mission opens it
	# idling blades: a slow, endless turn (the Čáp's rotors, the Kondor's proprotors - nacelles up)
	for rn in ["RotorF", "RotorR", "PropL", "PropR"]:
		var r: Node3D = ship.find_child(rn, true, false)
		if r:
			var tw := (Engine.get_main_loop() as SceneTree).create_tween().bind_node(r).set_loops()
			tw.tween_property(r, "rotation:y", TAU if rn != "PropL" else -TAU, 2.6 if rn in ["RotorF", "PropL"] else 2.9).as_relative()
	if not heli:
		_ship_shell(ship)
	var first := root.get_child_count()
	# fuselage pointing away from the map (nose at -z), ramp open towards +z
	# (2026-12-06) the side walls have the side doors in them (z -3.42..-2.42, up to 2.15 m,
	# tools/blender/side_door.py); mission._build_door shuts them until the ramp opens
	var side := ship.find_child("SideDoorR", true, false) != null      # (the Pelikán has none)
	for sx in [-1.6, 1.6]:
		if side:
			box(c + Vector3(sx, 1.4, -3.71), Vector3(0.3, 2.8, 0.58), m)
			box(c + Vector3(sx, 1.4, 0.79), Vector3(0.3, 2.8, 6.42), m)
			box(c + Vector3(sx, 2.475, -2.92), Vector3(0.3, 0.65, 1.0), m)
			box(c + Vector3(signf(sx) * 1.97, 0.06, -2.92), Vector3(0.44, 0.12, 0.7), m)      # the fold-down step
		else:
			box(c + Vector3(sx, 1.4, 0), Vector3(0.3, 2.8, 8), m)
	if side:
		info["side_doors"] = [c + Vector3(-1.88, 0.2, -2.92), c + Vector3(1.88, 0.2, -2.92)]
	box(c + Vector3(0, 2.9, 0), Vector3(3.5, 0.3, 8), m)
	box(c + Vector3(0, 1.4, -4.0), Vector3(3.5, 2.8, 0.3), m)
	box(c + Vector3(0, 0.1, 0), Vector3(3.2, 0.2, 8), Game.mat("metal"), false)
	box(c + Vector3(-4.0, 2.0, -1.0), Vector3(5.0, 0.2, 3.0), m, false)
	box(c + Vector3(4.0, 2.0, -1.0), Vector3(5.0, 0.2, 3.0), m, false)
	var ramp := box(c + Vector3(0, 0.25, 5.0), Vector3(3.0, 0.15, 2.4), Game.mat("metal"), false)
	ramp.rotation.x = 0.18
	for i in range(first, root.get_child_count()):
		_hide_mesh(root.get_child(i))
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.85, 0.6)
	lamp.light_energy = 1.2
	lamp.omni_range = 7.0
	root.add_child(lamp)
	lamp.position = c + Vector3(0, 2.4, 1.0)
	info["evac"] = c + Vector3(0, 0, 1.0)
	info["door"] = c + Vector3(0, 0.15, 4.0)      # hinge of the rear ramp (closed until the prep is over)
	for i in 4:
		info["player_spawns"].append(c + Vector3(-0.8 + (i % 2) * 1.6, 0.3, 1.5 + (i / 2) * 1.6))

## 0.70: solid exactly as you see it, from both sides (the Mars HQ, the jet in the hangar).
func _solid_mesh(n: Node3D) -> void:
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		if not (mi as MeshInstance3D).visible or (mi as MeshInstance3D).mesh == null:
			continue
		(mi as MeshInstance3D).create_trimesh_collision()
		for cs in (mi as Node).find_children("*", "CollisionShape3D", true, false):
			if (cs as CollisionShape3D).shape is ConcavePolygonShape3D:
				((cs as CollisionShape3D).shape as ConcavePolygonShape3D).backface_collision = true

const NavOutline := preload("res://scripts/nav_outline.gd")
func _prune_paths() -> void:
	var t0 := Time.get_ticks_msec()
	var nmesh: NavigationMesh = nav.navigation_mesh
	var gone: int = NavOutline.prune(nmesh, NavOutline.link_ends(root), float(nav.get_meta("island", NavOutline.ISLAND)))
	if gone > 0:
		nav.navigation_mesh = null
		nav.navigation_mesh = nmesh
	var shut: int = NavOutline.prune_cover(nmesh, info["cover"])
	if Game.autotest() != "": print("[MAP] islands of the paths: %d pieces gone of %d, hiding places nobody fits into: %d (%d ms)" % [gone, nmesh.get_polygon_count() + gone, shut, Time.get_ticks_msec() - t0])

## (2026-12-10) A dune is solid just as you see it, a slope to walk up. The fitted pieces were slices
## with upright edges 30-40 cm high: aliens (and the merc) ran into a wall nobody could see.
func _solid_dune(n: Node3D) -> void:
	for sb in n.find_children("*", "StaticBody3D", true, false):
		sb.free()
	_solid_mesh(n)

## 0.70 (Ari: „protékají dílky“): the transport's outside is solid as you see it - the boxes only
## made the cabin, you walked into the nose, the wings' roots and the engine pods. Every
## triangle of the hull except those of the cabin (the boxes and the open ramp side stay as they
## were, so the team still stands and spawns inside), one concave shape, hit from both sides.
func _ship_shell(ship: Node3D) -> void:
	var cabin := AABB(Vector3(-1.75, -0.3, -4.2), Vector3(3.5, 3.4, 11.5))
	for nm in ["Kondor", "Pelikan"]:
		var mi := ship.find_child(nm, true, false) as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var xf: Transform3D = FitCollision.rel(mi, ship)
		var faces := PackedVector3Array()
		var tri := mi.mesh.get_faces()
		for t in range(0, tri.size() - 2, 3):
			var a: Vector3 = xf * tri[t]
			var b: Vector3 = xf * tri[t + 1]
			var cc: Vector3 = xf * tri[t + 2]
			if cabin.has_point((a + b + cc) / 3.0):
				continue
			faces.append_array([a, b, cc])
		if faces.is_empty():
			continue
		var sh := ConcavePolygonShape3D.new()
		sh.set_faces(faces)
		sh.backface_collision = true
		var sb := StaticBody3D.new()
		sb.name = "Shell"
		var cs := CollisionShape3D.new()
		cs.shape = sh
		sb.add_child(cs)
		ship.add_child(sb)

func _ufo(center: Vector3) -> void:
	info["ufo"] = center
	var crashed := mtype == "crash"
	if crashed:
		# scorched crash furrow (2026-12-09: UfoSite draws it - ragged scorch, banks of earth, smoke)
		if UfoSite.old():
			box(center + Vector3(0, 0.03, 7), Vector3(5, 0.04, 14), Game.mat("scorch"), false)
			cyl(center + Vector3(0, 0.01, 0), 8.5, 8.5, 0.02, Game.mat("scorch"), false, 12)
		# plates torn off on the way down, stuck in the furrow
		for k in 4:
			var pz := rng.randf_range(10.0, 18.0)
			box(center + Vector3(rng.randf_range(-2.0, 2.0), 0.3, pz), Vector3(rng.randf_range(0.8, 1.6), 0.08, rng.randf_range(1.0, 2.0)), Game.mat("ufo_hull", 0.5), true, rng.randf() * PI).rotation.x = rng.randf_range(0.3, 0.55)   # (0.62: not steeper than you can stand on)
	else:
		# landed: pressed ground under a violet landing light
		if UfoSite.old():
			cyl(center + Vector3(0, 0.02, 0), 6.5, 6.5, 0.04, Game.mat("hay", 0.8), false, 16)
		var down := SpotLight3D.new()
		down.light_color = Color(0.7, 0.5, 1.0)
		down.light_energy = 3.0
		down.spot_range = 8.0
		down.spot_angle = 50.0
		root.add_child(down)
		down.position = center + Vector3(0, 3.6, 0)
		down.rotation.x = -PI / 2
	# the ship itself: a detailed saucer you can walk into (scout / raider / harvester)
	var kind: String = ufo_kind
	var u: Node3D = Game.model("ufo_g_" + kind)
	root.add_child(u)
	info["ufo_node"] = u          # (0.7x Štěnice: the ship can lift off)
	for sb in u.find_children("*", "StaticBody3D", true, false):
		sb.set_meta("surf", "metal")
	var yaw := rng.randf_range(-0.5, 0.5)
	# the ship stands level (a tilted floor sank into the ground and the doorway with it);
	# the crash shows in the furrow, the scorch, torn plates and the flickering lights
	u.position = center
	u.rotation = Vector3(0.0, yaw, 0.0)
	var r: float = {"scout": 5.0, "raider": 7.0, "harvester": 10.0}[kind]
	info["ufo_r"] = r
	_ufo_shell(u, kind, r)
	if not UfoSite.old():
		if crashed:
			UfoSite.crash_small(self, center, r)
		else:
			UfoSite.landed_small(self, center, r)
	var xf: Transform3D = u.transform
	for c in u.get_children():
		var nm := String(c.name)
		if nm.begins_with("Spawn_"):
			info["alien_spawns"].append(xf * c.position + Vector3(0, 0.2, 0))
		elif nm.begins_with("Way_"):
			info["waypoints"].append(xf * c.position)
			if kind == "harvester":
				info["ufo_inside"] = (info.get("ufo_inside", []) as Array) + [xf * c.position]
		elif nm.begins_with("Light_"):
			var ul := OmniLight3D.new()
			ul.light_color = Color(0.65, 0.35, 1.0)
			ul.light_energy = 1.6
			ul.omni_range = 7.0
			ul.shadow_enabled = false
			root.add_child(ul)
			ul.position = xf * c.position
			if crashed:
				ul.set_meta("flicker", true)
				info["lights"].append(ul)
		elif nm == "Core":
			var cl := OmniLight3D.new()
			cl.light_color = Color(0.4, 1.0, 0.5)
			cl.light_energy = 1.4
			cl.omni_range = 5.0
			root.add_child(cl)
			cl.position = xf * c.position
	var door := xf * Vector3(0, 0, -(r + 2.6))
	# crashed: torn hull plates around; landed: their cargo pods stacked outside
	var hull := Game.mat("ufo_hull", 0.5) if crashed else Game.mat("ufo_wall", 0.5, Color(0.12, 0.05, 0.2))
	var door_a := atan2(door.x - center.x, door.z - center.z)
	for i in 6:
		var a2 := rng.randf() * TAU
		if absf(wrapf(a2 - door_a, -PI, PI)) < 0.6:
			a2 += PI * 0.5            # keep the way to the ramp clear
		var dist := rng.randf_range(r + 2.5, r + 6.0)
		var p2 := center + Vector3(sin(a2) * dist, 0.4, cos(a2) * dist)
		box(p2, Vector3(rng.randf_range(1.0, 2.2), 0.8, rng.randf_range(0.4, 1.0)), hull, true, rng.randf() * PI)
		_cover(p2 + Vector3(0.9, 0, 0.9))
	var fire := OmniLight3D.new()
	if not crashed:
		fire.visible = false
	fire.light_color = Color(1.0, 0.45, 0.15)
	fire.light_energy = 1.6
	fire.omni_range = 6.0
	fire.set_meta("flicker", true)
	root.add_child(fire)
	fire.position = center + Vector3(2.5, 0.8, r + 2.5)
	info["lights"].append(fire)
	info["ufo_door"] = door
	info["ufo_kind"] = kind
	info["waypoints"].append(door)
	for i in 6:
		var a4 := TAU * i / 6.0
		var wp := center + Vector3(sin(a4) * (r + 4.5), 0, cos(a4) * (r + 4.5))
		info["waypoints"].append(wp)
		info["alien_spawns"].append(wp + Vector3(0, 0.2, 0))

## 0.69 oprava (Ari: „stříleli nás skrz obrys lodě“): kolize lodi byly jen stěny místností (do 2,6 m)
## a podlaha - plášť kolem (sukně dolů k zemi, okraj, horní trup, kopule, strop, křídla, motory,
## nohy) byl jen vidět. Vojáka natisknutého na loď měl hlavu uvnitř sukně, vetřelec ho trefil a
## viděl skrz ni, stejně přes horní trup a strop. Teď plášť dostane kolizi podle tvaru (trimesh
## z viditelné sítě „Hull“): jen trojúhelníky vně stěn nebo nad nimi, výš než 0,3 m (rampa a
## patky noh mají svoje), takže vnitřek (konzole, sedačky) a dveře zůstávají jako dřív.
## Vrstva 1 = blokuje střely, výhled, pohyb i cesty vetřelců. Stejně na všech počítačích (mapa
## se staví z téhož semínka), nic po síti.
static var _shells := {}
const SHELL_ROOM_H := {"scout": 2.5, "raider": 2.6, "harvester": 2.8}
func _ufo_shell(u: Node3D, kind: String, r: float) -> void:
	var hull := u.get_node_or_null("Hull") as MeshInstance3D
	if hull == null or hull.mesh == null:
		return
	var key := "%s|%d" % [kind, hull.mesh.get_instance_id()]
	if not _shells.has(key):
		var top: float = 0.12 + float(SHELL_ROOM_H.get(kind, 2.5)) + 0.02
		var src := hull.mesh.get_faces()
		var keep := PackedVector3Array()
		for i in range(0, src.size(), 3):
			var c := (src[i] + src[i + 1] + src[i + 2]) / 3.0
			if c.y < 0.3:
				continue
			if Vector2(c.x, c.z).length() > r + 0.12 or c.y > top:
				keep.append(src[i]); keep.append(src[i + 1]); keep.append(src[i + 2])
		var sh := ConcavePolygonShape3D.new()
		sh.set_faces(keep)
		sh.backface_collision = true
		_shells[key] = sh
	var sb := StaticBody3D.new()
	sb.name = "HullShell"
	sb.collision_layer = 1
	sb.set_meta("surf", "metal")
	var cs := CollisionShape3D.new()
	cs.shape = _shells[key]
	sb.add_child(cs)
	u.add_child(sb)
	sb.transform = hull.transform
	info["ufo_shell"] = [hull]

# ---- the giants: a ship of octagonal halls joined by short passages (late in the war) ----------
## Battleship: command bridge in the middle, power core, lab with tanks, quarters, cargo with cages and
## teleports. Supply ship: mostly cargo and specimen tanks. Shoot the power core and it blows.
const SEC_R := 6.5
const SEC_S := 15.0
func _big_ufo(center: Vector3) -> void:
	info["ufo"] = center
	info["ufo_kind"] = ufo_kind
	var plan: Dictionary
	var upper: Dictionary          # 0.56: a second deck over some halls, reached from the hub's gallery
	if ufo_kind == "battleship":
		plan = {Vector2i(0, -1): "entry", Vector2i(0, 0): "command", Vector2i(-1, 0): "power", Vector2i(1, 0): "lab",
			Vector2i(0, 1): "quarters", Vector2i(-1, 1): "cargo", Vector2i(1, 1): "teleport", Vector2i(-1, -1): "quarters", Vector2i(1, -1): "cargo"}
		upper = {Vector2i(-1, 0): "quarters", Vector2i(1, 0): "lab", Vector2i(0, 1): "command"}
	else:
		plan = {Vector2i(0, -1): "entry", Vector2i(0, 0): "cargo", Vector2i(-1, 0): "lab", Vector2i(1, 0): "cargo",
			Vector2i(0, 1): "power", Vector2i(-1, 1): "lab", Vector2i(1, 1): "teleport"}
		upper = {Vector2i(-1, 0): "cargo", Vector2i(1, 0): "lab"}
	# the hull's shadow on the ground, scorched grass around
	if UfoSite.old():
		cyl(center + Vector3(0, 0.01, 0), 28.0, 28.0, 0.02, Game.mat("scorch"), false, 24)
	for k in plan:
		var cp := center + Vector3(k.x * SEC_S, 0, k.y * SEC_S)
		var open := []
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if plan.has(k + d):
				open.append(d)
		if plan[k] == "entry":
			open.append(Vector2i(0, -1))       # the ramp out
		if k == Vector2i(0, 0):
			_section(cp, open, String(plan[k]), upper.keys(), true)
		else:
			_section(cp, open, String(plan[k]))
		for d in open:
			if plan.has(k + d) and (d.x > 0 or d.y > 0):
				_passage(cp + Vector3(d.x, 0, d.y) * SEC_R, Vector3(d.x, 0, d.y))
	# the second deck: halls on the roofs, each joined to the hub's gallery by a passage
	var up_y := Vector3(0, SEC_H + 0.3, 0)
	for k in upper:
		var cp2 := center + Vector3(k.x * SEC_S, 0, k.y * SEC_S) + up_y
		_section(cp2, [-k], String(upper[k]))
		var hub_door := center + up_y + Vector3(k.x, 0, k.y) * SEC_R
		_passage(hub_door, Vector3(k.x, 0, k.y))
	_giant_hull(center, upper)
	var fires := []
	if mtype == "crash":
		# shot down (0.56: the giants fly now): fires along the skirt, torn plates, the lights inside flicker
		for i in 6:
			var a := TAU * (i + rng.randf_range(0.2, 0.8)) / 6.0
			if absf(wrapf(a - PI, -PI, PI)) < 0.45:
				a += 0.6                   # not at the ramp (it faces -z)
			# (0.62) outside the skirt: the hull is a rounded square, 27 m out on its corners - a fire
			# and a plate at a fixed 25-27.5 m sat against the hidden wall on the corners, and a steep
			# plate leant on it was a V a merc could not get out of (Ari stuck); plates lie low now
			var dir := Vector3(sin(a), 0, cos(a))
			var hull_r := 23.0 / pow(pow(absf(dir.x), 4.0) + pow(absf(dir.z), 4.0), 0.25) * 1.04
			var fp := center + dir * (hull_r + rng.randf_range(2.5, 4.5))
			_crash_fire(fp)
			fires.append(fp)
			var side := Vector3(dir.z, 0, -dir.x)
			box(fp + dir * rng.randf_range(0.8, 2.5) + side * rng.randf_range(-2, 2) + Vector3(0, 0.3, 0), Vector3(rng.randf_range(1.2, 2.4), 0.1, rng.randf_range(1.0, 2.0)),
				Game.mat("ufo_hull", 0.5), true, rng.randf() * PI).rotation.x = rng.randf_range(0.25, 0.5)
		for l in root.get_children():
			if l is OmniLight3D and (l as Node3D).position.distance_to(center) < 30.0 and rng.randf() < 0.5:
				l.set_meta("flicker", true)
				info["lights"].append(l)
	if not UfoSite.old():
		UfoSite.giant(self, center, fires)
	var door := center + Vector3(0, 0, -SEC_S - SEC_R - 1.5)
	info["ufo_door"] = door
	info["waypoints"].append(door)
	for i in 8:
		var a4 := TAU * i / 8.0
		info["waypoints"].append(center + Vector3(sin(a4), 0, cos(a4)) * 30.0)

const SEC_H := 4.5
func _section(c: Vector3, open: Array, role: String, up_open: Array = [], hub := false) -> void:
	var H2 := SEC_H
	var HH := 2.0 * SEC_H + 0.3          # a hub: two decks high
	var wall := Game.mat("ufo_wall", 0.5)
	var side := 2.0 * SEC_R * tan(PI / 8.0)
	cyl(c + Vector3(0, 0.05, 0), SEC_R / cos(PI / 8.0), SEC_R / cos(PI / 8.0), 0.1, Game.mat("ufo_floor", 0.5), true, 8).rotation.y = PI / 8.0
	cyl(c + Vector3(0, (HH if hub else H2) + 0.15, 0), SEC_R / cos(PI / 8.0) + 0.3, SEC_R / cos(PI / 8.0) + 0.3, 0.3, Game.mat("ufo_hull", 0.5), true, 8).rotation.y = PI / 8.0
	for k in 8:
		var ang := k * PI / 4.0           # side k faces this direction (0 = +x, 2 = +z ...)
		var nrm := Vector3(cos(ang), 0, sin(ang))
		var mid := c + nrm * SEC_R
		var yaw := -ang + PI / 2.0
		var gap := false
		for d in open:
			if Vector3(d.x, 0, d.y).dot(nrm) > 0.99:
				gap = true
		if gap:
			# two pieces either side of a 3 m opening, a lintel over it
			var tang := Vector3(-nrm.z, 0, nrm.x)
			for sd in [-1.0, 1.0]:
				box(mid + tang * sd * (side / 2.0 + 1.5) / 2.0 + Vector3(0, H2 / 2, 0), Vector3((side - 3.0) / 2.0, H2, 0.35), wall, true, yaw)
			box(mid + Vector3(0, H2 - 0.6, 0), Vector3(3.0, 1.2, 0.35), wall, true, yaw)
		else:
			box(mid + Vector3(0, H2 / 2, 0), Vector3(side + 0.1, H2, 0.35), wall, true, yaw)
		if hub:
			# the upper deck's wall: a doorway to each hall on the roofs
			var ugap := false
			for d in up_open:
				if Vector3(d.x, 0, d.y).dot(nrm) > 0.99:
					ugap = true
			var top := HH - H2
			if ugap:
				var tang2 := Vector3(-nrm.z, 0, nrm.x)
				for sd in [-1.0, 1.0]:
					box(mid + tang2 * sd * (side / 2.0 + 1.5) / 2.0 + Vector3(0, H2 + top / 2, 0), Vector3((side - 3.0) / 2.0, top, 0.35), wall, true, yaw)
				box(mid + Vector3(0, H2 + 0.15, 0), Vector3(3.0, 0.3, 0.35), wall, true, yaw)
				box(mid + Vector3(0, H2 + 0.3 + 3.4 + (top - 3.7) / 2, 0), Vector3(3.0, top - 3.7, 0.35), wall, true, yaw)
			else:
				box(mid + Vector3(0, H2 + top / 2, 0), Vector3(side + 0.1, top, 0.35), wall, true, yaw)
			# the gallery round the walls (alternate heights: no faces in the same plane)
			var gy := H2 + 0.15 - (0.004 if k % 2 else 0.0)
			box(c + nrm * (SEC_R - 1.15) + Vector3(0, gy, 0), Vector3(side + 0.9, 0.3, 2.0), Game.mat("ufo_floor", 0.5), true, yaw)
			if k != 1:
				box(c + nrm * (SEC_R - 2.12) + Vector3(0, H2 + 0.8, 0), Vector3(side * 0.95, 1.0, 0.12), Game.mat("ufo_wall", 0.5), true, yaw)    # its railing
			box(mid - nrm * 0.2 + Vector3(0, HH - 0.3, 0), Vector3(side * 0.8, 0.08, 0.05), Game.color_mat(Color(0.7, 0.4, 1.0), true), false, yaw)
		# a strip of violet light along the top of every wall
		box(mid - nrm * 0.2 + Vector3(0, H2 - 0.3, 0), Vector3(side * 0.8, 0.08, 0.05), Game.color_mat(Color(0.7, 0.4, 1.0), true), false, yaw)
	var l := OmniLight3D.new()
	l.light_color = Color(0.65, 0.4, 1.0) if role != "power" else Color(1.0, 0.55, 0.2)
	l.light_energy = 1.4
	l.omni_range = 10.0
	root.add_child(l)
	l.position = c + Vector3(0, H2 - 0.6, 0)
	if hub:
		# the ramp up to the gallery, a light up there, aliens waiting on it
		_stairs(c + Vector3(-4.6, 0.0, 3.0), c + Vector3(4.6, H2 + 0.3, 3.0), 1.8, Game.mat("ufo_floor", 0.5))
		var l2 := OmniLight3D.new()
		l2.light_color = Color(0.65, 0.4, 1.0)
		l2.light_energy = 1.2
		l2.omni_range = 10.0
		root.add_child(l2)
		l2.position = c + Vector3(0, HH - 0.8, 0)
		for k in [0, 4, 6]:
			var gp := c + Vector3(cos(k * PI / 4.0), 0, sin(k * PI / 4.0)) * (SEC_R - 1.2) + Vector3(0, H2 + 0.5, 0)
			info["alien_spawns"].append(gp)
			_cover(gp + Vector3(0, -0.2, 0))
		info["waypoints"].append(c + Vector3(-5.2, H2 + 0.35, 0))
	info["waypoints"].append(c)
	info["alien_spawns"].append(c + Vector3(1.5, 0.2, 1.5))
	_cover(c + Vector3(SEC_R - 1.2, 0, 0)); _cover(c + Vector3(-SEC_R + 1.2, 0, 0)); _cover(c + Vector3(0, 0, SEC_R - 1.2))
	var pink := Game.color_mat(Color(0.85, 0.55, 0.85))
	var chair_c := Game.color_mat(Color(0.35, 0.5, 0.85))
	match role:
		"command":
			# a ring of consoles round the middle, chairs, green screens on the walls
			for k in 2:
				var tc := c + Vector3((k - 0.5) * 4.5, 0, 0)
				cyl(tc + Vector3(0, 0.5, 0), 1.0, 0.8, 1.0, pink, true, 8)
				box(tc + Vector3(0, 1.05, 0), Vector3(1.0, 0.04, 0.6), Game.color_mat(Color(0.3, 1.0, 0.5), true), false)
				for j in 4:
					var aa := j * TAU / 4.0 + PI / 4.0
					cyl(tc + Vector3(cos(aa), 0, sin(aa)) * 1.7 + Vector3(0, 0.4, 0), 0.32, 0.25, 0.8, chair_c, true, 8)
			for k in (0 if hub else 4):
				var aa2 := PI * 1.25 + k * 0.5
				var sp := c + Vector3(cos(aa2), 0, sin(aa2)) * (SEC_R - 0.3) + Vector3(0, 2.0, 0)
				box(sp, Vector3(1.0, 0.7, 0.06), Game.color_mat(Color(0.2, 0.9, 0.4), true), false, -aa2 + PI / 2.0)
			if not hub:
				_low_walls(c, [[Vector3(-3.2, 0, 3.0), Vector3(3.2, 0, 3.0)]])
		"power":
			# the core: a column of molten orange light on a dark plinth - and a bomb if you hit it
			cyl(c + Vector3(0, 0.4, 0), 1.6, 1.8, 0.8, Game.color_mat(Color(0.12, 0.1, 0.14)), true, 10)
			var core := cyl(c + Vector3(0, 2.2, 0), 0.7, 0.7, 2.8, Game.color_mat(Color(1.0, 0.55, 0.1), true), true, 10)
			_breakable(core, "metal")
			core.set_meta("hp", 260.0)
			core.set_meta("explode", [7.0, 140.0])
			var cl := OmniLight3D.new()
			cl.light_color = Color(1.0, 0.5, 0.1)
			cl.light_energy = 3.0
			cl.omni_range = 9.0
			root.add_child(cl)
			cl.position = c + Vector3(0, 2.2, 0)
			for k in 6:
				var aa3 := k * TAU / 6.0
				box(c + Vector3(cos(aa3), 0, sin(aa3)) * (SEC_R - 0.5) + Vector3(0, 1.6, 0), Vector3(0.12, 3.2, 1.2), Game.color_mat(Color(0.3, 0.2, 0.35)), false, -aa3 + PI / 2.0)
		"lab":
			# specimen tanks round the walls; an operating table with jointed arms in the middle
			for k in 7:
				var aa4 := PI * 0.6 + k * TAU / 9.0
				_tank(c + Vector3(cos(aa4), 0, sin(aa4)) * (SEC_R - 1.2))
			box(c + Vector3(0, 0.85, 0), Vector3(2.2, 0.12, 1.0), Game.color_mat(Color(0.9, 0.88, 0.92)), true)
			box(c + Vector3(0, 0.4, 0), Vector3(0.6, 0.8, 0.5), Game.color_mat(Color(0.5, 0.45, 0.55)), false)
			box(c + Vector3(0.1, 1.05, 0), Vector3(1.4, 0.25, 0.5), Game.color_mat(Color(0.55, 0.35, 0.25)), false)    # what lies on it
			for sd in [-1.0, 1.0]:
				box(c + Vector3(sd * 0.7, 2.4, 0.9), Vector3(0.08, 1.2, 0.08), Game.color_mat(Color(0.3, 0.4, 0.8)), false)
				box(c + Vector3(sd * 0.5, 1.8, 0.6), Vector3(0.06, 0.06, 0.7), Game.color_mat(Color(0.3, 0.4, 0.8)), false)
			box(c + Vector3(0, H2 - 0.1, 0.9), Vector3(1.8, 0.2, 0.2), Game.color_mat(Color(0.25, 0.25, 0.3)), false)
		"quarters":
			# violet glowing floor squares, chairs on them
			for x in 3:
				for z in 3:
					var fp := c + Vector3((x - 1) * 2.2, 0.11, (z - 1) * 2.2)
					box(fp, Vector3(2.0, 0.02, 2.0), Game.color_mat(Color(0.55, 0.2, 0.75), true) if (x + z) % 2 == 0 else Game.color_mat(Color(0.35, 0.15, 0.5)), false)
					if (x + z) % 2 == 1:
						cyl(fp + Vector3(0, 0.4, 0), 0.32, 0.25, 0.8, chair_c, true, 8)
		"cargo":
			# cages of bone spikes round the walls, crates of their stores, a red teleport square
			for k in 4:
				var aa5 := k * TAU / 4.0 + PI / 4.0
				_cage(c + Vector3(cos(aa5), 0, sin(aa5)) * (SEC_R - 2.0))
			box(c + Vector3(0, 0.12, 0), Vector3(2.0, 0.04, 2.0), Game.color_mat(Color(0.9, 0.12, 0.1), true), false)
			_low_walls(c, [[Vector3(-2.0, 0, -2.5), Vector3(2.0, 0, -2.5)]])
			if hub:
				for k in 2:
					_cage(c + Vector3((k - 0.5) * 5.0, 0, -0.5))
		"teleport":
			for k in 4:
				var tp := c + Vector3((k % 2 - 0.5) * 4.0, 0.12, (k / 2 - 0.5) * 4.0)
				box(tp, Vector3(1.8, 0.04, 1.8), Game.color_mat(Color(0.9, 0.12, 0.1), true), false)
			for k in 3:
				var aa6 := PI * 0.8 + k * 0.6
				_tank(c + Vector3(cos(aa6), 0, sin(aa6)) * (SEC_R - 1.2))
		"entry":
			# the ramp down to the ground on the south side
			box(c + Vector3(0, 0.05, -SEC_R - 1.2), Vector3(3.0, 0.1, 2.6), Game.mat("ufo_floor", 0.5))

## 0.56: the giant's hull round its halls, after the ships in the air: a skirt down to the ground
## (solid: you go in by the ramp), a rim of violet lights, a deck over the roofs with glowing seams,
## a dark dome over the hub and landing legs. A rounded square, so it stays inside its 4 x 4 blocks.
func _giant_hull(center: Vector3, upper: Dictionary) -> void:
	var n := 72
	var HS := 23.0
	var supply := ufo_kind == "supply"
	var door_x := 2.4
	# (0.72.6 oprava, Ari: „u sestřelené bitevní lodi nebyl vchod“) obrys má body přesně na krajích
	# dveří: dřív byl nejbližší bod obrysu 6,6 m od osy, střed žádného dílu sukně ani skryté krabice
	# nepadl do dveří, takže sukně (od 0.69 pevná) i krabice vchod zavřely
	var angles := []
	for i in n:
		angles.append(TAU * i / n)
	var da := asin(pow(door_x / HS, 2.0))
	angles.append(PI * 1.5 - da)
	angles.append(PI * 1.5 + da)
	angles.sort()
	n = angles.size()
	var outline := []
	for a in angles:
		var ca := cos(a)
		var sa := sin(a)
		outline.append(Vector3(signf(ca) * HS * pow(absf(ca), 0.5), 0, signf(sa) * HS * pow(absf(sa), 0.5)))
	var hullm := Game.mat("ufo_hull", 0.5)
	var dark := Game.color_mat(Color(0.07, 0.06, 0.08), false, 0.5, 0.5)
	var glow := Game.color_mat(Color(0.85, 0.3, 1.0) if not supply else Color(1.0, 0.55, 0.2), true)
	var in_door := func(p: Vector3) -> bool: return absf(p.x) < door_x and p.z < 0.0
	# the skirt: sloping out from the ground to the rim; solid boxes behind it (not over the door)
	var lo := []
	var hi := []
	var rim := []
	for p in outline:
		lo.append(center + p * 0.97 + Vector3(0, 0.0, 0))
		hi.append(center + p * 1.04 + Vector3(0, 4.25, 0))
		rim.append(center + p * 1.02 + Vector3(0, 4.75, 0))
	# (0.69 oprava) sukně, okraj i paluba jsou pevné podle tvaru (dřív jen krabice u země:
	# sukně se rozšiřuje nahoru, hlava vojáka u lodi byla uvnitř pláště a šlo se střílet skrz)
	var shell := []
	shell.append(_strip(lo, hi, hullm, in_door, true))
	shell.append(_strip(hi, rim, dark, Callable(), true))
	for i in n:
		var a: Vector3 = lo[i]
		var b: Vector3 = lo[(i + 1) % n]
		var mid := (a + b) / 2.0
		if in_door.call(mid - center):
			continue
		var d := b - a
		var col := box(mid + Vector3(0, 2.1, 0), Vector3(d.length() + 0.15, 4.2, 0.4), dark, true, atan2(-d.z, d.x))
		col.visible = false
	# the deck over the roofs (a hole over the hub, which rises above it)
	var inner := []
	var outer := []
	for i in n:
		var a2: float = angles[i]
		inner.append(center + Vector3(cos(a2) * 7.0, 4.6, sin(a2) * 7.0))
		outer.append(rim[i] + Vector3(0, -0.15, 0))
	shell.append(_strip(inner, outer, hullm, Callable(), true))
	info["ufo_shell"] = shell
	# lights all round the rim, seams across the deck, the dome, the legs
	for i in range(0, n, 2):
		var p: Vector3 = rim[i]
		var t: Vector3 = (rim[(i + 1) % n] as Vector3) - p
		box(p + Vector3(0, -0.25, 0) + (p - center).normalized() * 0.05, Vector3(0.9, 0.12, 0.08), glow if (i / 2) % 2 == 0 else dark, false, atan2(-t.z, t.x))
	for i in range(0, n, 6):
		var p2: Vector3 = outer[i]
		var q: Vector3 = inner[i]
		var dd := p2 - q
		var m2 := (p2 + q) / 2.0 + Vector3(0, 0.06, 0)
		var seam := box(m2, Vector3(0.12, 0.05, dd.length()), glow, false)
		seam.look_at(m2 + dd, Vector3.UP)
	var top := center + Vector3(0, 2.0 * SEC_H + 0.6, 0)
	cyl(top + Vector3(0, 0.7, 0), 2.0, 6.2, 1.4, dark, true, 16)
	cyl(top + Vector3(0, 1.7, 0), 0.4, 2.0, 0.7, dark, true, 16)
	cyl(top + Vector3(0, 2.4, 0), 0.05, 0.25, 0.8, glow, false, 6)
	for k in 8:
		var a3 := TAU * (k + 0.5) / 8.0
		box(top + Vector3(cos(a3) * 4.2, 0.75, sin(a3) * 4.2), Vector3(0.12, 0.3, 1.2), glow, false, -a3)
	for k in 6:
		var a4 := TAU * (k + 0.5) / 6.0
		var foot := center + Vector3(cos(a4), 0, sin(a4)) * 25.2
		var at := center + Vector3(cos(a4), 0, sin(a4)) * 22.0 + Vector3(0, 3.0, 0)
		var leg := box((foot + at) / 2.0, Vector3(0.35, foot.distance_to(at), 0.35), dark, true)
		leg.look_at((foot + at) / 2.0 + (at - foot), Vector3.UP)
		leg.rotate_object_local(Vector3.RIGHT, PI / 2.0)
		cyl(foot + Vector3(0, 0.08, 0), 0.8, 0.9, 0.16, dark, false, 10)
	# the door: two ribs and a glowing lintel in the skirt
	for sx in [-1.0, 1.0]:
		box(center + Vector3(sx * (door_x + 0.2), 2.2, -HS * 0.99), Vector3(0.45, 4.4, 0.6), dark, true)
	box(center + Vector3(0, 4.0, -HS * 1.0), Vector3(door_x * 2.0 + 0.8, 0.12, 0.2), glow, false)
	if supply:
		# the supply ship: cargo pods along the deck
		for k in 6:
			var pp := center + Vector3((k % 3 - 1) * 7.0, 5.2, (1 if k < 3 else -1) * 17.0)
			box(pp, Vector3(4.0, 1.2, 2.4), hullm, true)
			box(pp + Vector3(0, 0.62, 0), Vector3(3.2, 0.05, 0.1), glow, false)

func _crash_fire(fp: Vector3) -> void:
	_flame_fx(fp + Vector3(0, 0.1, 0), 28)
	var fire := OmniLight3D.new()
	fire.light_color = Color(1.0, 0.45, 0.15)
	fire.light_energy = 1.8
	fire.omni_range = 7.0
	fire.set_meta("flicker", true)
	root.add_child(fire)
	fire.position = fp + Vector3(0, 1.0, 0)
	info["lights"].append(fire)

## Quads between two loops of points (both sides drawn); @a skip(mid) leaves a quad out.
## @a solid (0.69): the same quads as a collision (layer 1: bullets, sight, bodies, paths).
func _strip(a: Array, b: Array, mat: Material, skip: Callable, solid := false) -> MeshInstance3D:
	var faces := PackedVector3Array()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := a.size()
	for i in n:
		var j := (i + 1) % n
		var p0: Vector3 = a[i]
		var p1: Vector3 = a[j]
		var q0: Vector3 = b[i]
		var q1: Vector3 = b[j]
		if skip.is_valid() and skip.call(((p0 + p1) / 2.0) - (info["ufo"] as Vector3)):
			continue
		if solid:
			faces.append_array(PackedVector3Array([p0, p1, q1, p0, q1, q0]))
		for tri in [[p0, p1, q1], [p0, q1, q0], [p0, q1, p1], [p0, q0, q1]]:
			var nrm := ((tri[1] as Vector3) - (tri[0] as Vector3)).cross((tri[2] as Vector3) - (tri[0] as Vector3)).normalized()
			for v in tri:
				st.set_normal(nrm)
				st.set_uv(Vector2((v as Vector3).x, (v as Vector3).z) * 0.25 + Vector2(0, (v as Vector3).y * 0.25))
				st.add_vertex(v)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	root.add_child(mi)
	if solid and not faces.is_empty():
		var sh := ConcavePolygonShape3D.new()
		sh.set_faces(faces)
		sh.backface_collision = true
		var sb := StaticBody3D.new()
		sb.collision_layer = 1
		sb.set_meta("surf", "metal")
		var cs := CollisionShape3D.new()
		cs.shape = sh
		sb.add_child(cs)
		root.add_child(sb)
	return mi

## A short covered passage from one hall's doorway to the next (2 m, 3 m wide).
func _passage(a: Vector3, d: Vector3) -> void:
	var L := SEC_S - SEC_R * 2.0 + 0.4
	var c := a + d * (L / 2.0 - 0.2)
	# both hatches of the passage hiss as someone goes through (mission._hatch_tick)
	if not info.has("ship_doors"):
		info["ship_doors"] = []
	info["ship_doors"].append(a + d * 0.3)
	info["ship_doors"].append(a + d * (L - 0.7))
	var along_x := absf(d.x) > 0.5
	var wall := Game.mat("ufo_wall", 0.5)
	box(c + Vector3(0, 0.05, 0), Vector3(L, 0.1, 3.0) if along_x else Vector3(3.0, 0.1, L), Game.mat("ufo_floor", 0.5))
	box(c + Vector3(0, 3.5, 0), Vector3(L, 0.3, 3.6) if along_x else Vector3(3.6, 0.3, L), Game.mat("ufo_hull", 0.5))
	for sd in [-1.0, 1.0]:
		var off := Vector3(0, 0, sd * 1.65) if along_x else Vector3(sd * 1.65, 0, 0)
		box(c + off + Vector3(0, 1.7, 0), Vector3(L, 3.4, 0.3) if along_x else Vector3(0.3, 3.4, L), wall)

## A low partition (head-high to a grey, waist-high to us).
func _low_walls(c: Vector3, segs: Array) -> void:
	for sg in segs:
		var a: Vector3 = c + sg[0]
		var b: Vector3 = c + sg[1]
		var d := b - a
		box((a + b) / 2.0 + Vector3(0, 1.1, 0), Vector3(d.length(), 2.2, 0.25), Game.mat("ufo_wall", 0.5), true, atan2(d.x, d.z) - PI / 2.0)

## A specimen tank: glass, blue liquid, something floating in it.
func _tank(p: Vector3) -> void:
	cyl(p + Vector3(0, 0.15, 0), 0.6, 0.65, 0.3, Game.color_mat(Color(0.75, 0.72, 0.7)), true, 10)
	cyl(p + Vector3(0, 2.25, 0), 0.6, 0.6, 0.3, Game.color_mat(Color(0.75, 0.72, 0.7)), false, 10)
	var liquid := StandardMaterial3D.new()
	liquid.albedo_color = Color(0.3, 0.6, 1.0, 0.45)
	liquid.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	liquid.emission_enabled = true
	liquid.emission = Color(0.1, 0.25, 0.5)
	cyl(p + Vector3(0, 1.2, 0), 0.55, 0.55, 1.8, liquid, true, 10)
	var what := rng.randi() % 3
	var col: Color = [Color(0.55, 0.2, 0.15), Color(0.85, 0.7, 0.6), Color(0.35, 0.25, 0.2)][what]
	box(p + Vector3(0, 1.2, 0), Vector3(0.35, 0.6 if what != 1 else 0.9, 0.3), Game.color_mat(col), false, rng.randf() * PI)

## A cage of curved bone spikes standing in a ring.
func _cage(p: Vector3) -> void:
	cyl(p + Vector3(0, 0.08, 0), 1.0, 1.0, 0.16, Game.color_mat(Color(0.3, 0.12, 0.1)), true, 10)
	for k in 9:
		var a := k * TAU / 9.0
		var sp := cyl(p + Vector3(cos(a), 0, sin(a)) * 0.9 + Vector3(0, 0.9, 0), 0.02, 0.07, 1.8, Game.color_mat(Color(0.75, 0.5, 0.3)), false, 5)
		sp.rotation = Vector3(sin(a) * 0.15, 0, -cos(a) * 0.15)
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var cy := CylinderShape3D.new()
	cy.radius = 1.0
	cy.height = 2.0
	cs.shape = cy
	sb.add_child(cs)
	root.add_child(sb)
	sb.position = p + Vector3(0, 1.0, 0)

## The last mission: red rock, bone spires, the Velín sunk into a crater; the Kondor
## lands on the plain in front of its tunnel.
func _mars() -> void:
	var size: float = BLOCK * N
	var center := Vector3(size / 2, 0, size / 2 + 6.0)
	var hq: Node3D = Game.model("mars_hq")
	root.add_child(hq)
	hq.position = center
	hq.rotation.y = PI            # the tunnel faces the landing site (-Z)
	_solid_mesh(hq)     # 0.70: the dome's sloping foot ran 4 m outside the wall boxes
	info["ufo"] = center
	info["pylons"] = []
	info["portals"] = []
	var xf: Transform3D = hq.transform
	# (2026-11-29) the covered way down to the Brain's lair leaves the ground slab through a trench (Hole_0/1)
	var hole := Rect2()
	var hc := []
	for c in hq.get_children():
		if String(c.name).begins_with("Hole_"):
			hc.append(xf * (c as Node3D).position)
	if hc.size() == 2:
		hole = Rect2(Vector2(minf(hc[0].x, hc[1].x), minf(hc[0].z, hc[1].z)), Vector2(absf(hc[0].x - hc[1].x), absf(hc[0].z - hc[1].z)))
	info["lair_hole"] = hole
	for x in N:
		for z in N:
			_ground_cut(Rect2(x * BLOCK, z * BLOCK, BLOCK, BLOCK), hole)
	for c in hq.get_children():
		var nm := String(c.name)
		var gp: Vector3 = xf * c.position
		if nm == "Brain":
			info["brain"] = gp
		elif nm.begins_with("Portal_"):
			info["portals"].append(gp)
		elif nm.begins_with("Pylon_"):
			info["pylons"].append(gp)
		elif nm.begins_with("Spawn_"):
			info["alien_spawns"].append(gp + Vector3(0, 0.2, 0))
		elif nm.begins_with("Way_"):
			info["waypoints"].append(gp)
		elif nm.begins_with("Light_"):
			var l := OmniLight3D.new()
			l.light_color = Color(0.9, 0.35, 0.6)
			l.light_energy = 1.8
			l.omni_range = 11.0
			root.add_child(l)
			l.position = gp
	info["ufo_door"] = xf * Vector3(0, 0, -24.0)
	# the landing site
	_skyranger(Vector3(size / 2 - BLOCK / 2, 0, 0))
	# rocks and spires everywhere outside the crater
	for i in 46:
		var p := Vector3(rng.randf_range(2, size - 2), 0, rng.randf_range(2, size - 2))
		if p.distance_to(center) < 20.0 or p.distance_to(info["evac"]) < 8.0 or absf(p.x - size / 2) < 3.0 and p.z < center.z:
			continue
		if hole.has_area() and hole.grow(3.5).has_point(Vector2(p.x, p.z)):
			continue          # (not on the covered ramp going down)
		if rng.randf() < 0.25:
			_prop_m("mars_spire", p, rng.randf() * TAU, rng.randf_range(0.7, 1.4))
		else:
			_prop_m("mars_rock%d" % (rng.randi() % 3), p, rng.randf() * TAU, rng.randf_range(0.6, 1.6))
			_cover(p + Vector3(1.6, 0, 0))
		if rng.randf() < 0.3:
			info["waypoints"].append(p + Vector3(2.5, 0, 0))
			info["alien_spawns"].append(p + Vector3(2.5, 0.2, 0))

## A block of the Martian ground slab, with the trench of the lair's ramp cut out of it (up to four boxes
## round the hole).
func _ground_cut(r: Rect2, hole: Rect2) -> void:
	var parts := [r]
	if hole.has_area() and r.intersects(hole):
		var h := r.intersection(hole)
		parts = [Rect2(r.position.x, r.position.y, r.size.x, h.position.y - r.position.y),
			Rect2(r.position.x, h.end.y, r.size.x, r.end.y - h.end.y),
			Rect2(r.position.x, h.position.y, h.position.x - r.position.x, h.size.y),
			Rect2(h.end.x, h.position.y, r.end.x - h.end.x, h.size.y)]
	for q in parts:
		var rq: Rect2 = q
		if rq.size.x > 0.01 and rq.size.y > 0.01:
			box(Vector3(rq.get_center().x, -0.25, rq.get_center().y), Vector3(rq.size.x, 0.5, rq.size.y), Game.mat("mars", 0.5))

func _prop_m(model: String, p: Vector3, yaw: float, sc: float) -> void:
	var n: Node3D = Game.model(model)
	root.add_child(n)
	n.position = p
	n.rotation.y = yaw
	n.scale = Vector3.ONE * sc
	if model.begins_with("mars_rock"):
		_solid_stone(n)
	else:
		FitCollision.fit(n)

## (0.72) The old drag trail of dark-red boxes from the farmhouse door is gone (Ari: "obdélníky na zemi,
## co kdysi bývala krev"). The rng draws stay, so a map with the same seed is the same as before.
func _blood_trail() -> void:
	if info["house"] == Vector3.ZERO or info["ufo"] == Vector3.ZERO:
		return
	var dir: Vector3 = info["ufo"] - info["house"]
	dir.y = 0
	var steps := int(min(dir.length() * 0.55, 22.0) / 0.7)
	for i in steps:
		rng.randf_range(0.25, 0.5)
		rng.randf_range(-0.3, 0.3)

func _borders() -> void:
	var s := BLOCK * N
	var m := Game.mat("leaves", 0.4)
	if biome == "polar" or terrain == "snow":
		m = Game.mat("snow", 0.3)
	elif terrain == "mars":
		m = Game.mat("mars", 0.3)
	elif terrain == "desert":
		m = Game.mat("sand", 0.3)
	for p in [[Vector3(s / 2, 2, -0.5), Vector3(s, 4, 1)], [Vector3(s / 2, 2, s + 0.5), Vector3(s, 4, 1)],
			[Vector3(-0.5, 2, s / 2), Vector3(1, 4, s)], [Vector3(s + 0.5, 2, s / 2), Vector3(1, 4, s)]]:
		# (0.69: the edge of the map - nobody climbs on top of it and walks out; player.mantle_spot)
		var bd := box(p[0], p[1], m)
		bd.set_meta("border", true)
		if m == Game.mat("leaves", 0.4) and not capturing:
			bd.set_meta("edge_hedge", p[1])     # (10. 12.) the hedge round the map: shot holes only (Wreck "edge")


# ---- 0.7x nové typy misí: what lies in the middle instead of the UFO --------------------------
## The stranded convoy (a column of the road through two blocks): a humvee at the head, two lorries,
## the cargo crates by them - the cover the team holds. info["cargo"] = where the cargo is (the
## aliens go there to break it open, Mission._convoy_tick).
func _convoy(c: Vector3) -> void:
	info["cargo"] = []
	info["cargo_nodes"] = []
	var lead := "humvee_wreck"
	var lorry := "truck_wreck"
	if terrain == "snow":
		lead = "snowmobile_wreck"
	# (2026-11-27: the lorries are 8.6 m long - farther apart, so they do not go into each other)
	var rows := [[lead, -12.0], [lorry, -2.0], [lorry, 8.5]]
	for cr in _crosses:
		# a wayside cross on the road tiles the column stands on (the saved road tile has one)
		if is_instance_valid(cr) and absf((cr as Node3D).position.x - c.x) < 6.0 and absf((cr as Node3D).position.z - c.z) < 22.0:
			(cr as Node3D).free()
	for i in rows.size():
		var z: float = rows[i][1] + rng.randf_range(-0.6, 0.6)
		var p := c + Vector3(rng.randf_range(-0.4, 0.4), 0, z)
		_prop(rows[i][0], p, rng.randf_range(-0.18, 0.18) + (PI if i == 0 and rng.randf() < 0.3 else 0.0))
		if i > 0:
			# the load: army crates stacked by the lorry (what we came for)
			# (on the left: the lorry model has its own spilled load on its right side)
			var cp := p + Vector3(-4.0, 0, rng.randf_range(-1.0, 1.0))
			var crate := _prop("mil_crates", cp, rng.randf() * TAU)
			crate.add_to_group("cargo_crate")
			info["cargo_nodes"].append(crate)       # (kept out of the merging: the Čáp takes them away)
			info["cargo"].append(p)
			info["cargo"].append(cp)
		if i == 0:
			_smolder(p + Vector3(0, 0.7, 0.8))      # the head of the column took the first hit
	for k in 3:
		_prop("crater", c + Vector3(rng.randf_range(-6, 6), 0, rng.randf_range(-11, 11)), rng.randf() * TAU, false)

## Our Sokol came down here: the jet broken in two, burning, a scorched furrow behind it.
func _jet_wreck(c: Vector3) -> void:
	var yaw := rng.randf() * TAU
	var jet: Node3D = Game.model("sokol")
	root.add_child(jet)
	jet.position = c + Vector3(0, 0.35, 0)
	jet.rotation = Vector3(rng.randf_range(-0.12, -0.05), yaw, rng.randf_range(0.25, 0.4))
	_solid_mesh(jet)
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	_cover(c + fwd.cross(Vector3.UP) * 2.4)
	_cover(c - fwd.cross(Vector3.UP) * 2.4)
	_smolder(c + Vector3(0, 0.4, 0) - fwd * 2.0)
	_smolder(c + fwd * 1.5 + Vector3(0, 0.3, 0))
	for k in 4:
		_prop("debris", c - fwd * (5.0 + k * 3.5) + fwd.cross(Vector3.UP) * rng.randf_range(-1.5, 1.5), rng.randf() * TAU)
	_prop("crater", c - fwd * 3.0, yaw, false)
	info["jet_fwd"] = fwd

## No ship to come out of: the aliens start out where the team is not (away from the Kondor and
## from the convoy / the wreck).
func _site_spawns() -> void:
	if not info["alien_spawns"].is_empty():
		return
	var avoid: Vector3 = info.get("convoy_at", info.get("jet", info["evac"]))
	var s: float = BLOCK * N
	var cand := []
	for wp in info["waypoints"]:
		var p: Vector3 = wp
		if p.distance_to(info["evac"]) > 35.0 and p.distance_to(avoid) > 30.0 and p.x > 6.0 and p.z > 6.0 and p.x < s - 6.0 and p.z < s - 6.0:
			cand.append(p + Vector3(0, 0.3, 0))
	if cand.is_empty():
		cand.append(Vector3(s / 2, 0.3, s - 8.0))
	for i in mini(8, cand.size()):
		info["alien_spawns"].append(cand[rng.randi() % cand.size()])
