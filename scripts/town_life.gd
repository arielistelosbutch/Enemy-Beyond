extends Node3D
const _GEO = preload("res://scripts/geo_data.gd")
## (2026-12-10, Ari: "vlající prádlo a vlajky ve větru, zvířený papír a listí, hmyz u lamp, ptáci, kteří
## vzlétnou při výstřelu") The living town - only to look at:
##  - laundry and flags wave with the mission's wind (shaders/cloth.gdshader, WeatherFx.wind),
##  - scraps of paper (towns) and leaves / dry grass (the country) blow along the ground with the wind,
##  - moths with beating wings and a cloud of gnats round every lit lamp (moths(), mission._moths),
##  - pigeons on the roofs and the streets, crows in the fields; a shot, a blast or anyone coming close
##    sends a flock up, it circles off and some time later lands somewhere else.
## Nothing here has a collision, a navigation obstacle, a noise or a network message: the aliens do not
## see it and it never stands in anybody's way. Every machine runs its own copy from the mission seed (the
## flags and the first flocks sit in the same places; shots and blasts are sent to all, so a flock goes up
## for everybody). --oldlife=1 = none of it (A/B), the old moths.

const CLOTH := preload("res://shaders/cloth.gdshader")
const MAX_FLAGS := 4
const FLAG_AT := 3.05            # height of the bracket on the wall (m over the ground)
const FLAG_HOIST := 1.0          # the flag along the pole (m)
const FLAG_FLY := 1.5            # ...and away from it
const POLE_UP := 0.6109          # 35 deg (tools/blender/town_life.py)
const FLAG_KINDS := ["shop", "pub", "fuel", "barracks", "hangar", "warehouse", "radar", "house2"]
const BIRD_FLUSH_SHOT := 45.0    # a gunshot within this sends a flock up (a muffled one: QUIET_FLUSH)
const QUIET_FLUSH := 7.0
const BLAST_FLUSH := 85.0
const NEAR_WALK := 6.0           # somebody walking this close (running: NEAR_RUN)
const NEAR_RUN := 11.0
const BIRD_FAR := 120.0          # a flying bird this far from the camera is gone
const WIND_SET := 0.25

var m: Node
var off := false
var flags: Array = []            # [mount Node3D, cloth MeshInstance3D]
var _cloth_mats: Array = []      # every cloth material (the wind direction goes into them)
var _paper: GPUParticles3D
var _leaves: GPUParticles3D
var _field: GPUParticlesCollisionHeightField3D
var _wind_t := 0.0
var _setup_frames := 0
var flocks: Array = []           # {"birds": [...], "center", "state", "kind", "t"}
var _perches: Array = []         # [pos, roof bool]
var _rng := RandomNumberGenerator.new()
var _near_t := 0.0
var _land_t := 40.0
var _bird_kind := "pigeon"
var _calm_t := 0.0               # seconds since the last shot near (no landing while it shoots)
var flushes := 0                 # (tests) flocks sent up
var stats := {"laundry": 0, "flags": 0, "paper": false, "leaves": false, "birds": 0, "perches": 0}

func setup(mission: Node) -> void:
	m = mission
	name = "TownLife"
	off = Game.cmd_arg("oldlife", "") == "1" or m.indoor() or m.mtype() in ["alienbase", "mars"]
	if off:
		return
	_rng.seed = Net.mission_seed * 61 + 917
	_laundry()
	_particles()
	set_process(true)

func _process(delta: float) -> void:
	if off:
		return
	_setup_frames += 1
	if _setup_frames == 3:
		# the map's bodies are in the physics space by now: rays for the flags and the perches
		_flags()
		_birds_start()
	_wind_t -= delta
	if _wind_t <= 0.0:
		_wind_t = WIND_SET
		_wind_tick()
	_follow_cam()
	_calm_t += delta
	_birds_tick(delta)

# ---- the wind into the cloth and the blowing bits ------------------------------------------------------
func _wind() -> Vector3:
	return m.wind_now() if m.has_method("wind_now") else Vector3(1, 0, 0)

func _wind_tick() -> void:
	var w := _wind()
	var d := Vector2(w.x, w.z)
	d = d.normalized() if d.length() > 0.01 else Vector2(1, 0)
	var wet := 0.0
	if m.get("wx") and m.wx.get("wet") != null:
		wet = float(m.wx.wet)
	for mt in _cloth_mats:
		(mt as ShaderMaterial).set_shader_parameter("wind_dir", d)
		(mt as ShaderMaterial).set_shader_parameter("wet", wet)
	var s := w.length()
	for g in [_paper, _leaves]:
		if g == null:
			continue
		var pm := (g as GPUParticles3D).process_material as ParticleProcessMaterial
		# blown along the ground, now and then lifted by a gust (turbulence); calm = a few lie still
		pm.gravity = Vector3(w.x * 1.6, -2.4, w.z * 1.6)
		pm.direction = Vector3(d.x, 0.25, d.y)
		pm.initial_velocity_min = 0.3 + s * 0.6
		pm.initial_velocity_max = 0.8 + s * 1.6
		var rain_k := 0.45 if m.wx_base() in ["rain", "snow"] else 1.0
		(g as GPUParticles3D).amount_ratio = clampf((s - 0.15) / 1.6, 0.0, 1.0) * rain_k
		(g as GPUParticles3D).emitting = (g as GPUParticles3D).amount_ratio > 0.02

func _cam_feet() -> Vector3:
	var cam := get_viewport().get_camera_3d()
	var me = m.local_player()
	if me and (cam == null or cam.global_position.distance_to(me.global_position) < 4.0):
		return me.global_position
	if cam:
		return cam.global_position - Vector3(0, 1.6, 0)
	return Vector3.ZERO

func _follow_cam() -> void:
	var f := _cam_feet()
	for g in [_paper, _leaves]:
		if g:
			(g as GPUParticles3D).global_position = f + Vector3(0, 0.2, 0)

# ---- laundry ------------------------------------------------------------------------------------------
func _laundry() -> void:
	var cache := {}
	for n in m.find_children("Laundry", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		stats["laundry"] += 1
		for s in mi.mesh.get_surface_count():
			var wm := mi.get_active_material(s) as ShaderMaterial
			if wm == null:
				continue
			var a = wm.get_shader_parameter("albedo")
			var c: Color = a if a is Color else Color(0.8, 0.8, 0.8)
			if (c.r + c.g + c.b) / 3.0 < 0.45:
				continue          # the posts and the pegs stay as they are
			var key := c.to_html()
			if not cache.has(key):
				var cm := ShaderMaterial.new()
				cm.shader = CLOTH
				cm.set_shader_parameter("albedo", Color(c.r, c.g, c.b) * 0.95)
				cm.set_shader_parameter("mode", 0.0)
				_copy_snap(wm, cm)
				cache[key] = cm
				_cloth_mats.append(cm)
			mi.set_surface_override_material(s, cache[key])

func _copy_snap(from: ShaderMaterial, to: ShaderMaterial) -> void:
	for p in ["jitter", "snap_res"]:
		var v = from.get_shader_parameter(p)
		if v != null:
			to.set_shader_parameter(p, v)

# ---- flags --------------------------------------------------------------------------------------------
## The flag of the country the mission is in, as it was in 1990 (Czechoslovakia for both halves; no flag
## for the Soviet republics and Yugoslavia - their 1990 flags are not in Game.FLAGS). "" = no flags.
static func flag_code(lat: float, lon: float) -> String:
	var i: int = Campaign.country_at(lat, lon)
	if i < 0 or i >= _GEO.COUNTRIES.size():
		return ""
	var c := String(_GEO.COUNTRIES[i][1]).to_lower()
	c = {"sk": "cz", "gb": "gb"}.get(c, c)
	if c in ["hr", "ua", "lt", "lv", "ee", "si", "ba", "rs", "by", "md"]:
		return ""
	return c if Game.flag_index(c) > 0 else ""

## A small pixel picture of a flag (48 x 32, x = from the pole, y = from the top), drawn from Game.FLAGS.
static func flag_image(code: String) -> Image:
	var f: Array = Game.FLAGS[Game.flag_index(code)]
	var lay := String(f[2])
	var col: Array = f[3]
	var W := 48
	var H := 32
	var img := Image.create(W, H, false, Image.FORMAT_RGB8)
	var c0: Color = col[0]
	img.fill(c0)
	for y in H:
		for x in W:
			var c := c0
			var u := (x + 0.5) / W
			var v := (y + 0.5) / H
			match lay:
				"h2": c = col[0] if v < 0.5 else col[1]
				"h3": c = col[0] if v < 1.0 / 3 else (col[1] if v < 2.0 / 3 else col[2])
				"v3": c = col[0] if u < 1.0 / 3 else (col[1] if u < 2.0 / 3 else col[2])
				"cz":
					c = col[0] if v < 0.5 else col[1]
					if u < 0.5 * (1.0 - absf(v - 0.5) * 2.0):
						c = col[2]
				"nordic", "nordic3":
					var cx := absf(u - 0.36) < 0.09 or absf(v - 0.5) < 0.12
					c = col[1] if cx else col[0]
					if lay == "nordic3" and (absf(u - 0.36) < 0.045 or absf(v - 0.5) < 0.06):
						c = col[2]
				"cross": c = col[1] if (absf(u - 0.5) < 0.08 or absf(v - 0.5) < 0.12) else col[0]
				"swiss":
					c = col[0]
					if (absf(u - 0.5) < 0.06 and absf(v - 0.5) < 0.3) or (absf(u - 0.5) < 0.2 and absf(v - 0.5) < 0.09):
						c = col[1]
				"jp":
					c = col[0]
					if Vector2((u - 0.5) * 1.5, v - 0.5).length() < 0.3:
						c = col[1]
				"us":
					c = col[1] if int(v * 13.0) % 2 == 1 else col[0]
					if u < 0.4 and v < 7.0 / 13.0:
						c = col[2]
						if (x % 4 == 1) and (y % 3 == 1):
							c = col[1]
				"uk":
					c = col[2]
					var d1 := absf((u - 0.5) * 1.5 - (v - 0.5))
					var d2 := absf((u - 0.5) * 1.5 + (v - 0.5))
					if d1 < 0.1 or d2 < 0.1:
						c = col[0]
					if d1 < 0.04 or d2 < 0.04:
						c = col[1]
					if absf(u - 0.5) < 0.1 or absf(v - 0.5) < 0.17:
						c = col[0]
					if absf(u - 0.5) < 0.055 or absf(v - 0.5) < 0.1:
						c = col[1]
			img.set_pixel(x, y, c)
	return img

## The cloth: a grid hanging from the pole (the shader moves it). Model space of v_flag_mount.
static func flag_mesh() -> ArrayMesh:
	var axis := Vector3(0, sin(POLE_UP), -cos(POLE_UP))
	var hang := Vector3(0, -cos(POLE_UP), -sin(POLE_UP))
	var s0 := Vector3(0, -0.03, -0.03)
	var nu := 12
	var ns := 7
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in ns + 1:
		for i in nu + 1:
			var v := float(i) / nu
			var s := float(j) / ns
			# UV.y = 0 at the clip near the pole's tip (the flag's top edge), 1 at the inner clip
			var along := 1.85 - s * FLAG_HOIST
			st.set_uv(Vector2(v, s))
			st.set_normal(Vector3(1, 0, 0))
			st.add_vertex(s0 + axis * along + hang * (v * FLAG_FLY))
	for j in ns:
		for i in nu:
			var a := j * (nu + 1) + i
			st.add_index(a); st.add_index(a + 1); st.add_index(a + nu + 1)
			st.add_index(a + 1); st.add_index(a + nu + 2); st.add_index(a + nu + 1)
	var me := st.commit()
	me.custom_aabb = AABB(Vector3(-2, -2.5, -3), Vector3(4, 5, 4))     # the wind moves it out of the rest box
	return me

func _flags() -> void:
	var mp: Dictionary = Net.mission_params
	# a quick mission without a place on the globe: the country of the base
	var code := flag_code(float(mp.get("lat", Campaign.base_lat())), float(mp.get("lon", Campaign.base_lon())))
	if code == "":
		return
	var tex := ImageTexture.create_from_image(flag_image(code))
	var mat := ShaderMaterial.new()
	mat.shader = CLOTH
	mat.set_shader_parameter("use_flag", true)
	mat.set_shader_parameter("flag_tex", tex)
	mat.set_shader_parameter("mode", 1.0)
	mat.set_shader_parameter("hang", Vector3(0, -cos(POLE_UP), -sin(POLE_UP)))
	mat.set_shader_parameter("pole_axis", Vector3(0, sin(POLE_UP), -cos(POLE_UP)))
	mat.set_shader_parameter("side", Vector3(1, 0, 0))
	mat.set_shader_parameter("fly_len", FLAG_FLY)
	_cloth_mats.append(mat)
	var mesh := flag_mesh()
	var r := RandomNumberGenerator.new()
	r.seed = Net.mission_seed * 29 + 5
	var lms: Array = (m.map.get("landmarks", []) as Array).filter(func(l): return String(l[0]) in FLAG_KINDS)
	# shops, pubs and the like first, then a few houses
	lms.sort_custom(func(a, b): return FLAG_KINDS.find(String(a[0])) < FLAG_KINDS.find(String(b[0])))
	for lm in lms:
		if flags.size() >= MAX_FLAGS:
			break
		if String(lm[0]) == "house2" and r.randf() < 0.5:
			continue
		var spot := _flag_spot(lm[1] as Vector3)
		if spot.is_empty():
			continue
		var mount: Node3D = Game.model("v_flag_mount")
		add_child(mount)
		var n: Vector3 = spot["n"]
		mount.global_position = spot["p"]
		mount.look_at(spot["p"] + n, Vector3.UP)        # the pole (model -Z) out of the wall
		var cl := MeshInstance3D.new()
		cl.name = "Flag"
		cl.mesh = mesh
		cl.material_override = mat
		cl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mount.add_child(cl)
		flags.append([mount, cl])
	stats["flags"] = flags.size()

## A wall of the building on this block that looks out over open ground, high enough for a bracket.
func _flag_spot(o: Vector3) -> Dictionary:
	var B: float = 12.0
	var c := o + Vector3(B / 2, 0, B / 2)
	var ss := get_world_3d().direct_space_state
	var best := {}
	var best_free := 0.0
	for k in 4:
		var out := Vector3(sin(k * PI / 2), 0, cos(k * PI / 2))
		var a := c + out * (B / 2 + 1.5)
		var gy := _ground_y(a)
		if gy < -50.0:
			continue
		var y := gy + FLAG_AT
		var hit := ss.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(a.x, y, a.z), Vector3(c.x, y, c.z), Game.WORLD))
		if hit.is_empty():
			continue
		var n: Vector3 = hit["normal"]
		if absf(n.y) > 0.15 or n.dot(out) < 0.8 or _is_plant(hit["collider"]):
			continue
		var p: Vector3 = hit["position"]
		# the wall goes on up past the bracket (not a fence, not the eaves of a low shed)
		var hi := ss.intersect_ray(PhysicsRayQueryParameters3D.create(p + n * 0.6 + Vector3(0, 0.45, 0), p - n * 0.4 + Vector3(0, 0.45, 0), Game.WORLD))
		if hi.is_empty() or absf((hi["position"] as Vector3).distance_to(p + Vector3(0, 0.45, 0))) > 0.25:
			continue
		var pole := (n * cos(POLE_UP) + Vector3.UP * sin(POLE_UP)).normalized()
		var m0 := p + n * 0.03
		if not ss.intersect_ray(PhysicsRayQueryParameters3D.create(m0, m0 + pole * 2.2, Game.WORLD)).is_empty():
			continue          # the eaves or a balcony over it
		# room for the cloth (from under the pole down to 2.2 m) and open ground in front
		var mid := m0 + pole * 1.3
		if not ss.intersect_ray(PhysicsRayQueryParameters3D.create(mid, Vector3(mid.x, gy + 2.1, mid.z), Game.WORLD)).is_empty():
			continue
		var free := 6.0
		var fr := ss.intersect_ray(PhysicsRayQueryParameters3D.create(p + n * 0.1 + Vector3(0, -1.0, 0), p + n * 6.0 + Vector3(0, -1.0, 0), Game.WORLD))
		if not fr.is_empty():
			free = (fr["position"] as Vector3).distance_to(p + Vector3(0, -1.0, 0))
		if free > best_free + 0.5:
			best_free = free
			best = {"p": p, "n": n}
	return best if best_free >= 2.5 else {}

func _ground_y(p: Vector3) -> float:
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(p.x, 2.0, p.z), Vector3(p.x, -6.0, p.z), Game.WORLD))
	return (hit["position"] as Vector3).y if not hit.is_empty() else -99.0

func _is_plant(col: Object) -> bool:
	var n = col
	for i in 4:
		if n == null or not (n is Node):
			return false
		if (n as Node).has_meta("wreck") or String((n as Node).get_meta("prop", "")).begins_with("tree"):
			return true
		n = (n as Node).get_parent()
	return false

# ---- paper and leaves on the wind -----------------------------------------------------------------------
func _season_leaves() -> float:
	var mp: Dictionary = Net.mission_params
	var doy := fposmod(114.0 + float(mp.get("day", 150.0)), 365.0)
	if float(mp.get("lat", 50.0)) < 0.0:
		doy = fposmod(doy + 182.0, 365.0)
	if doy >= 244.0 and doy < 335.0:
		return 1.0           # autumn: the trees let go
	if doy >= 335.0 or doy < 60.0:
		return 0.35          # winter: last year's dry leaves
	return 0.3               # spring, summer: a few

func _particles() -> void:
	if RenderingServer.get_current_rendering_method() == "gl_compatibility" or Game.cmd_arg("nopaper", "") == "1":
		return
	var biome := String(Net.mission_params.get("biome", "farm"))
	var terr := String(m.map.get("terrain", "temperate"))
	var town := biome in ["town", "industrial", "base"]
	if terr in ["mars"]:
		return
	if town:
		_paper = _make_bits("paper", 34)
	if terr == "snow":
		pass                 # under snow nothing lies loose (paper in a town still blows)
	elif terr == "desert":
		_leaves = _make_bits("grass", 26)
	else:
		var k := _season_leaves() if terr != "tropic" else 0.6
		if terr == "dry":
			_leaves = _make_bits("grass", 30)
		else:
			_leaves = _make_bits("leaf", int(70 * k) if not town else int(28 * k))
	stats["paper"] = _paper != null
	stats["leaves"] = _leaves != null
	# what the bits land on: the rain's height field when it rains, else our own, coarser one
	if (_paper or _leaves) and m.get("rain_field") == null:
		_field = GPUParticlesCollisionHeightField3D.new()
		_field.size = Vector3(44, 60, 44)
		_field.resolution = GPUParticlesCollisionHeightField3D.RESOLUTION_256
		_field.update_mode = GPUParticlesCollisionHeightField3D.UPDATE_MODE_WHEN_MOVED
		_field.follow_camera_enabled = true
		_field.heightfield_mask = 0xFFFFF & ~((1 << 19) | (1 << 18))    # player FP_LAYER | SHIELD_LAYER
		add_child(_field)
	_wind_tick()

## A tiny picture for one kind of bit (alpha cut out): newsprint, a leaf (grey - the colour comes from
## the particle), a blade of dry grass.
static func bit_texture(kind: String) -> ImageTexture:
	var img: Image
	match kind:
		"paper":
			img = Image.create(12, 16, false, Image.FORMAT_RGBA8)
			img.fill(Color(0.86, 0.85, 0.8, 1))
			for y in range(2, 15, 2):
				for x in range(1, 11):
					if (x * 7 + y * 3) % 5 != 0:
						img.set_pixel(x, y, Color(0.55, 0.55, 0.55, 1))
			img.set_pixel(11, 0, Color(0, 0, 0, 0)); img.set_pixel(10, 0, Color(0, 0, 0, 0)); img.set_pixel(11, 1, Color(0, 0, 0, 0))
			img.set_pixel(0, 15, Color(0, 0, 0, 0))
		"grass":
			img = Image.create(4, 16, false, Image.FORMAT_RGBA8)
			img.fill(Color(0, 0, 0, 0))
			for y in 16:
				img.set_pixel(1 + int(y > 8), y, Color(1, 1, 1, 1))
		_:
			img = Image.create(12, 12, false, Image.FORMAT_RGBA8)
			img.fill(Color(0, 0, 0, 0))
			for y in 12:
				for x in 12:
					var u := (x + 0.5) / 12.0 - 0.5
					var v := (y + 0.5) / 12.0
					var w := 0.42 * sin(v * PI) * (1.0 - 0.25 * v)
					if absf(u) < w:
						img.set_pixel(x, y, Color(0.8, 0.8, 0.8, 1) if absf(u) < 0.05 else Color(1, 1, 1, 1))
			img.set_pixel(6, 11, Color(0.6, 0.6, 0.6, 1))      # the stalk
	return ImageTexture.create_from_image(img)

func _make_bits(kind: String, amount: int) -> GPUParticles3D:
	if amount < 4:
		return null
	var g := GPUParticles3D.new()
	g.name = "Bits_" + kind
	g.amount = amount
	g.lifetime = 7.0
	g.preprocess = 4.0
	g.fixed_fps = 30
	g.interpolate = true
	g.local_coords = false
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.visibility_aabb = AABB(Vector3(-24, -6, -24), Vector3(48, 20, 48))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(15, 0.4, 15)
	pm.spread = 35.0
	pm.damping_min = 0.8
	pm.damping_max = 1.8
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -260.0 if kind != "grass" else -120.0
	pm.angular_velocity_max = 260.0 if kind != "grass" else 120.0
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 2.2 if kind == "paper" else 1.6
	pm.turbulence_noise_scale = 5.0
	pm.turbulence_influence_min = 0.05
	pm.turbulence_influence_max = 0.18
	pm.collision_mode = ParticleProcessMaterial.COLLISION_RIGID
	pm.collision_friction = 0.55
	pm.collision_bounce = 0.12
	pm.collision_use_scale = true
	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 0.0)); sc.add_point(Vector2(0.08, 1.0)); sc.add_point(Vector2(0.85, 1.0)); sc.add_point(Vector2(1.0, 0.0))
	var sct := CurveTexture.new()
	sct.curve = sc
	pm.scale_curve = sct
	pm.scale_min = 0.7
	pm.scale_max = 1.25
	var ramp := Gradient.new()
	match kind:
		"paper":
			ramp.set_color(0, Color(0.95, 0.95, 0.92)); ramp.set_color(1, Color(0.78, 0.76, 0.68))
		"grass":
			ramp.set_color(0, Color(0.72, 0.62, 0.38)); ramp.set_color(1, Color(0.55, 0.45, 0.25))
		_:
			ramp.set_color(0, Color(0.62, 0.42, 0.12)); ramp.set_color(1, Color(0.36, 0.22, 0.1))
			ramp.add_point(0.4, Color(0.75, 0.6, 0.15))
			ramp.add_point(0.75, Color(0.4, 0.42, 0.15))
	var rt := GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_initial_ramp = rt
	g.process_material = pm
	var qm := QuadMesh.new()
	qm.size = {"paper": Vector2(0.13, 0.17), "grass": Vector2(0.03, 0.14)}.get(kind, Vector2(0.075, 0.075))
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = bit_texture(kind)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = 0.5
	mat.vertex_color_use_as_albedo = true
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 1.0
	qm.material = mat
	g.draw_pass_1 = qm
	add_child(g)
	return g

# ---- moths and gnats round the lamps (mission._moths) --------------------------------------------------
static var _moth_mesh: ArrayMesh
static var _moth_mat: ShaderMaterial
static var _gnat_mesh: QuadMesh

const MOTH_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec4 col : source_color = vec4(0.78, 0.72, 0.6, 1.0);
void vertex() {
	// the wings (|x| > the body) beat about the body's axis (Y: the particle flies along it)
	float s = sign(VERTEX.x);
	float a = sin(TIME * 34.0 + float(INSTANCE_ID) * 2.3) * 0.95 + 0.2;
	if (abs(VERTEX.x) > 0.002) {
		float r = abs(VERTEX.x);
		VERTEX.x = s * r * cos(a);
		VERTEX.z += r * sin(a);
	}
}
void fragment() {
	ALBEDO = col.rgb * (0.8 + 0.2 * UV.x);
}
"""

static func _moth_parts() -> void:
	if _moth_mesh != null:
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# body along +Y, two wings each a fore- and a hindwing (body 2.4 cm, span 4.4 cm)
	var pts := [
		[Vector3(-0.0025, -0.012, 0), Vector3(0.0025, -0.012, 0), Vector3(0.002, 0.012, 0)],
		[Vector3(-0.0025, -0.012, 0), Vector3(0.002, 0.012, 0), Vector3(-0.002, 0.012, 0)]]
	for sx in [-1.0, 1.0]:
		pts.append([Vector3(0, 0.008, 0), Vector3(sx * 0.022, 0.01, 0), Vector3(sx * 0.018, -0.004, 0)])
		pts.append([Vector3(0, 0.008, 0), Vector3(sx * 0.018, -0.004, 0), Vector3(0, -0.002, 0)])
		pts.append([Vector3(0, -0.001, 0), Vector3(sx * 0.014, -0.006, 0), Vector3(sx * 0.008, -0.014, 0)])
		pts.append([Vector3(0, -0.001, 0), Vector3(sx * 0.008, -0.014, 0), Vector3(0, -0.01, 0)])
	for tri in pts:
		for v in tri:
			st.set_uv(Vector2(absf(v.x) / 0.022, 0))
			st.add_vertex(v)
	_moth_mesh = st.commit()
	var sh := Shader.new()
	sh.code = MOTH_SHADER
	_moth_mat = ShaderMaterial.new()
	_moth_mat.shader = sh
	_moth_mesh.surface_set_material(0, _moth_mat)
	_gnat_mesh = QuadMesh.new()
	_gnat_mesh.size = Vector2(0.007, 0.007)
	var gm := StandardMaterial3D.new()
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	gm.albedo_color = Color(0.06, 0.05, 0.04)
	_gnat_mesh.material = gm

## Moths flapping round the light, a cloud of gnats dancing under it. One node (shown / hidden with the lamp).
static func moths(l: Light3D) -> Node3D:
	_moth_parts()
	var root := Node3D.new()
	root.name = "Moths"
	var p := CPUParticles3D.new()
	p.amount = 11
	p.lifetime = 3.0
	p.preprocess = 3.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.55
	p.gravity = Vector3.ZERO
	p.orbit_velocity_min = 0.5
	p.orbit_velocity_max = 1.3
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 0.9
	p.direction = Vector3(0, 1, 0)
	p.spread = 180.0
	p.radial_accel_min = -1.6
	p.radial_accel_max = -0.5
	p.tangential_accel_min = 1.0
	p.tangential_accel_max = 3.2
	p.particle_flag_align_y = true          # the body along the way it flies
	p.mesh = _moth_mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(p)
	var g := CPUParticles3D.new()
	g.amount = 22
	g.lifetime = 1.6
	g.preprocess = 1.6
	g.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	g.emission_sphere_radius = 0.3
	g.gravity = Vector3.ZERO
	g.initial_velocity_min = 0.05
	g.initial_velocity_max = 0.25
	g.spread = 180.0
	g.radial_accel_min = -0.9
	g.radial_accel_max = 0.4
	g.tangential_accel_min = -2.5
	g.tangential_accel_max = 2.5
	g.orbit_velocity_min = -0.8
	g.orbit_velocity_max = 0.8
	g.mesh = _gnat_mesh
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(g)
	g.position = Vector3(0, -0.45, 0)
	l.add_child(root)
	root.position = Vector3(0, -0.3, 0)
	return root

# ---- birds ------------------------------------------------------------------------------------------------
func _birds_ok() -> bool:
	if m.phase() == "noc":
		return false                           # they sleep
	if m.weather in ["storm", "downpour", "blizzard", "sandstorm"]:
		return false
	return Game.cmd_arg("nobirds", "") != "1"

func _birds_start() -> void:
	var biome := String(Net.mission_params.get("biome", "farm"))
	var terr := String(m.map.get("terrain", "temperate"))
	_bird_kind = "pigeon" if biome in ["town", "industrial", "base"] or terr == "desert" else "crow"
	_find_perches()
	stats["perches"] = _perches.size()
	if not _birds_ok():
		return
	var nf := 4 if _bird_kind == "pigeon" else 3
	if m.wx_base() in ["rain", "snow"]:
		nf = 2
	if m.phase() != "den":
		nf = maxi(1, nf - 1)
	for i in nf:
		if _perches.is_empty():
			break
		var k := _rng.randi() % _perches.size()
		_sit_flock(_perches[k])
		_perches.remove_at(k)

## Roof ridges (the pigeons' place) and open ground away from where the team and the aliens start.
func _find_perches() -> void:
	var size: float = float(m.map.get("size", 96.0))
	var ss := get_world_3d().direct_space_state
	var avoid: Array = []
	# from the map (the same on every computer in co-op), not from where the bodies happen to stand
	for p in m.map.get("player_spawns", []):
		avoid.append([p, 26.0])
	for a in m.map.get("alien_spawns", []):
		avoid.append([a, 14.0])
	var ufo = m.map.get("ufo", Vector3.ZERO)
	if ufo is Vector3 and ufo != Vector3.ZERO:
		avoid.append([ufo, 26.0])
	var tries := 0
	while _perches.size() < 14 and tries < 160:
		tries += 1
		var x := _rng.randf_range(6.0, size - 6.0)
		var z := _rng.randf_range(6.0, size - 6.0)
		var hit := ss.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, 40, z), Vector3(x, -5, z), Game.WORLD | Game.GLASS))
		if hit.is_empty():
			continue
		var p: Vector3 = hit["position"]
		var n: Vector3 = hit["normal"]
		var bad := false
		for av in avoid:
			if Vector2(p.x - av[0].x, p.z - av[0].z).length() < float(av[1]):
				bad = true
				break
		if bad or _is_plant(hit["collider"]):
			continue
		var roof := p.y > 2.6
		if roof and (n.y < 0.5 or _bird_kind != "pigeon" and _rng.randf() < 0.7):
			continue
		if not roof and (n.y < 0.9 or p.y > 0.8):
			continue
		_perches.append([p, roof])

func _sit_flock(perch: Array) -> void:
	var c: Vector3 = perch[0]
	var roof: bool = perch[1]
	var n := _rng.randi_range(4, 9) if not roof else _rng.randi_range(3, 6)
	var f := {"birds": [], "center": c, "roof": roof}
	var ss := get_world_3d().direct_space_state
	for i in n:
		var p := c
		if i > 0:
			var off := Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)) * (1.2 if roof else 2.6)
			var hit := ss.intersect_ray(PhysicsRayQueryParameters3D.create(c + off + Vector3(0, 1.5, 0), c + off - Vector3(0, 2.5, 0), Game.WORLD | Game.GLASS))
			if hit.is_empty() or absf((hit["position"] as Vector3).y - c.y) > 0.6 or (hit["normal"] as Vector3).y < 0.45:
				continue
			p = hit["position"]
		var b := _make_bird(p, _rng.randf() * TAU)
		f["birds"].append(b)
	if f["birds"].is_empty():
		return
	flocks.append(f)
	stats["birds"] = int(stats["birds"]) + (f["birds"] as Array).size()

func _make_bird(p: Vector3, yaw: float) -> Dictionary:
	var kind := _bird_kind
	if kind == "pigeon" and _rng.randf() < 0.12:
		kind = "crow"
	var root: Node3D = Game.model("v_bird_" + kind)
	add_child(root)
	root.global_position = p
	root.rotation.y = yaw
	var wl: Node3D = root.get_node_or_null("Wing_L")
	var wr: Node3D = root.get_node_or_null("Wing_R")
	for w in [wl, wr]:
		if w:
			w.visible = false
			(w as Node3D).set_meta("rest", (w as Node3D).position)
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var body: Node3D = root.get_node_or_null("Body")
	return {"n": root, "body": body, "wl": wl, "wr": wr, "state": "sit", "t": _rng.randf_range(0.3, 2.5), "act": "",
		"act_t": 0.0, "vel": Vector3.ZERO, "flap": _rng.randf() * TAU, "life": 0.0, "climb": 0.0, "turn": 0.0,
		"yaw": yaw, "delay": 0.0, "home": Vector3.ZERO}

## A gunshot / a blast / a footstep at p: every sitting flock whose middle is within r goes up.
func disturb(p: Vector3, r: float) -> void:
	if off:
		return
	if r >= QUIET_FLUSH + 1.0:
		_calm_t = 0.0
	for f in flocks:
		if f.get("up", false):
			continue
		if (f["center"] as Vector3).distance_to(p) < r:
			_flush(f, p)

func _flush(f: Dictionary, from: Vector3) -> void:
	f["up"] = true
	flushes += 1
	var c: Vector3 = f["center"]
	var away := Vector3(c.x - from.x, 0, c.z - from.z)
	away = away.normalized() if away.length() > 0.5 else Vector3(1, 0, 0).rotated(Vector3.UP, _rng.randf() * TAU)
	# a way out not straight into a wall
	var ss := get_world_3d().direct_space_state
	var best := away
	for k in 7:
		var d := away.rotated(Vector3.UP, (k - 3) * 0.45)
		var o := c + Vector3(0, 1.5, 0)
		if ss.intersect_ray(PhysicsRayQueryParameters3D.create(o, o + d * 9.0 + Vector3(0, 4, 0), Game.WORLD)).is_empty():
			best = d
			break
	for b in f["birds"]:
		b["state"] = "up"
		b["delay"] = _rng.randf_range(0.0, 0.35)
		var d: Vector3 = best.rotated(Vector3.UP, _rng.randf_range(-0.5, 0.5))
		b["vel"] = d * _rng.randf_range(2.0, 3.5) + Vector3(0, _rng.randf_range(3.8, 5.2), 0)
		b["climb"] = (f["center"] as Vector3).y + _rng.randf_range(12.0, 24.0)
		b["turn"] = _rng.randf_range(-0.35, 0.35)
		b["life"] = 0.0

func _birds_tick(delta: float) -> void:
	if flocks.is_empty() and _perches.is_empty():
		return
	var cam := get_viewport().get_camera_3d()
	var cp: Vector3 = cam.global_position if cam else _cam_feet()
	_near_t -= delta
	if _near_t <= 0.0:
		_near_t = 0.2
		_near_check()
	var gone: Array = []
	for f in flocks:
		var alive := false
		for b in f["birds"]:
			if b["state"] == "gone":
				continue
			alive = true
			if b["state"] == "sit":
				if (b["n"] as Node3D).global_position.distance_squared_to(cp) < 90.0 * 90.0:
					_sit_tick(b, delta)
			else:
				_fly_tick(b, delta, cp)
		if not alive:
			gone.append(f)
	for f in gone:
		flocks.erase(f)
		_perches.append([f["center"], f["roof"]])
	# some time after a flock left, another one comes down somewhere quiet
	_land_t -= delta
	if _land_t <= 0.0:
		_land_t = _rng.randf_range(35.0, 70.0)
		if flocks.size() < 3 and _calm_t > 25.0 and _birds_ok() and not _perches.is_empty():
			_land_flock(cp)

func _near_check() -> void:
	var movers: Array = []
	for p in m.players():
		if not p.get("dead"):
			movers.append(p)
	for a in m.aliens():
		if not a.dead:
			movers.append(a)
	for f in flocks:
		if f.get("up", false):
			continue
		var c: Vector3 = f["center"]
		for mv in movers:
			var p: Vector3 = (mv as Node3D).global_position
			var d := Vector2(p.x - c.x, p.z - c.z).length()
			if d > NEAR_RUN or absf(p.y - c.y) > 4.0:
				continue
			var v = mv.get("velocity")
			var sp: float = (v as Vector3).length() if v is Vector3 else 0.0
			if d < NEAR_WALK or (sp > 3.0 and d < NEAR_RUN):
				_flush(f, p)
				break

func _sit_tick(b: Dictionary, delta: float) -> void:
	var body: Node3D = b["body"]
	b["t"] -= delta
	if b["act"] == "":
		if b["t"] <= 0.0:
			b["act"] = ["peck", "peck", "look", "turn", "hop"][_rng.randi() % 5]
			b["act_t"] = 0.0
		return
	b["act_t"] += delta
	var t: float = b["act_t"]
	var n: Node3D = b["n"]
	match b["act"]:
		"peck":
			if body:
				body.rotation.x = -0.55 * sin(clampf(t / 0.32, 0.0, 1.0) * PI)
			if t > 0.32:
				_act_done(b)
		"look":
			if body:
				body.rotation.y = 0.5 * sin(clampf(t / 0.8, 0.0, 1.0) * TAU) * (1.0 if int(b["flap"] * 10) % 2 == 0 else -1.0)
			if t > 0.8:
				_act_done(b)
		"turn":
			n.rotation.y = lerp_angle(float(b["yaw"]), float(b["yaw"]) + 0.9, clampf(t / 0.25, 0.0, 1.0))
			if t > 0.25:
				b["yaw"] = n.rotation.y
				_act_done(b)
		"hop":
			if t < delta * 1.5:
				b["from"] = n.global_position
			var fwd := -n.global_transform.basis.z
			var k := clampf(t / 0.22, 0.0, 1.0)
			var to: Vector3 = b["from"] + fwd * 0.18
			var p := (b["from"] as Vector3).lerp(to, k) + Vector3(0, 0.07 * sin(k * PI), 0)
			n.global_position = p
			if t > 0.22:
				_act_done(b)

func _act_done(b: Dictionary) -> void:
	b["act"] = ""
	b["t"] = _rng.randf_range(0.4, 2.8)
	if b["body"]:
		(b["body"] as Node3D).rotation = Vector3.ZERO

func _fly_tick(b: Dictionary, delta: float, cp: Vector3) -> void:
	var n: Node3D = b["n"]
	if b["delay"] > 0.0:
		b["delay"] -= delta
		return
	b["life"] += delta
	var life: float = b["life"]
	var v: Vector3 = b["vel"]
	var wl: Node3D = b["wl"]
	var wr: Node3D = b["wr"]
	if b["state"] == "up":
		if wl: wl.visible = true
		if wr: wr.visible = true
		if b["body"]: (b["body"] as Node3D).rotation = Vector3.ZERO
		b["state"] = "fly"
	if b["state"] == "fly":
		# climb hard at first, then fly off and circle wide, gaining height
		var hs := Vector3(v.x, 0, v.z)
		var want := 9.5 if life > 0.8 else 6.0
		if hs.length() < want:
			hs = hs.normalized() * minf(want, hs.length() + 7.0 * delta) if hs.length() > 0.1 else Vector3(1, 0, 0)
		hs = hs.rotated(Vector3.UP, float(b["turn"]) * delta)
		var vy := v.y
		var below := float(b["climb"]) - n.global_position.y
		vy = move_toward(vy, clampf(below * 0.6, -1.0, 4.5), 5.0 * delta)
		v = Vector3(hs.x, vy, hs.z)
		if Vector2(n.global_position.x - cp.x, n.global_position.z - cp.z).length() > BIRD_FAR or life > 40.0:
			b["state"] = "gone"
			n.queue_free()
			return
	elif b["state"] == "land":
		var to: Vector3 = b["home"]
		var d := to - n.global_position
		var hd := Vector2(d.x, d.z).length()
		var sp := clampf(hd * 0.9, 1.5, 9.0)
		var dir := d.normalized()
		v = v.lerp(dir * sp, clampf(2.5 * delta, 0.0, 1.0))
		if d.length() < 0.25:
			n.global_position = to
			b["state"] = "sit"
			b["vel"] = Vector3.ZERO
			if wl: wl.visible = false
			if wr: wr.visible = false
			n.rotation = Vector3(0, n.rotation.y, 0)
			b["yaw"] = n.rotation.y
			return
	b["vel"] = v
	n.global_position += v * delta
	# the body along the way it flies, banked into the turn
	var hv := Vector2(v.x, v.z)
	if hv.length() > 0.3:
		var yaw := atan2(-v.x, -v.z)
		n.rotation.y = lerp_angle(n.rotation.y, yaw, clampf(8.0 * delta, 0.0, 1.0))
	n.rotation.x = lerpf(n.rotation.x, clampf(v.y * 0.08, -0.4, 0.5), clampf(6.0 * delta, 0.0, 1.0))
	n.rotation.z = lerpf(n.rotation.z, -float(b["turn"]) * 0.9, clampf(3.0 * delta, 0.0, 1.0))
	# the wings: fast beats on the way up, then beats and glides
	var rate := 13.0 if (life < 1.2 or b["state"] == "land") else 7.5
	var glide: bool = b["state"] == "fly" and life > 2.0 and fmod(life, 2.6) > 1.7
	b["flap"] += delta * rate * TAU * (0.0 if glide else 1.0)
	var a := 0.15 if glide else sin(b["flap"]) * 1.05 + 0.15
	var grow := clampf(life / 0.15, 0.3, 1.0) if b["state"] == "fly" else 1.0
	if wr:
		wr.rotation = Vector3(0, 0, a)
		wr.scale = Vector3.ONE * grow
	if wl:
		wl.rotation = Vector3(0, 0, -a)
		wl.scale = Vector3.ONE * grow

## A flock flies in from far away and sits down on a free perch nobody stands near.
func _land_flock(cp: Vector3) -> void:
	var cand: Array = []
	for pr in _perches:
		var p: Vector3 = pr[0]
		var ok := true
		for pl in m.players():
			if (pl as Node3D).global_position.distance_to(p) < 22.0:
				ok = false
		for a in m.aliens():
			if not a.dead and (a as Node3D).global_position.distance_to(p) < 12.0:
				ok = false
		if ok:
			cand.append(pr)
	if cand.is_empty():
		return
	var pr: Array = cand[_rng.randi() % cand.size()]
	_perches.erase(pr)
	_sit_flock(pr)
	var f: Dictionary = flocks[flocks.size() - 1]
	var from_dir := Vector3(1, 0, 0).rotated(Vector3.UP, _rng.randf() * TAU)
	for b in f["birds"]:
		var n: Node3D = b["n"]
		b["home"] = n.global_position
		n.global_position = b["home"] + from_dir * _rng.randf_range(45.0, 60.0) + Vector3(0, _rng.randf_range(14.0, 22.0), 0)
		b["state"] = "land"
		b["life"] = 0.0
		b["vel"] = -from_dir * 8.0
		if b["wl"]: (b["wl"] as Node3D).visible = true
		if b["wr"]: (b["wr"] as Node3D).visible = true
