class_name UfoSite
extends Node3D
## 2026-12-09 okolí UFO (Ari: „atmosféra, žádné nové mechaniky, hlídat FPS“). Jen vzhled kolem lodi:
## havárie – roztřepené ožehnutí místo černého kotouče, rozrytá brázda s valy hlíny po stranách
## a hroudami, kouř z vraku (vidět zdaleka, nese ho vítr), jiskry z utrženého vedení, doutnající
## oheň na začátku brázdy; přistání – v trávě/sněhu/písku vyválený vír od trysek a fialový prach
## ve světle pod lodí; obří lodi – ožehnutí pod trupem, kouř ze dvou požárů.
## Vše se staví na každém počítači stejně z mapy, nic po síti, žádné nové zvuky. Částice bez stínu
## (mise je vypíná sama), dohromady ~6 kreslení. `--oldufo=1` = jak to bylo.

static var _texs := {}
static var _smoke_pm: ParticleProcessMaterial
var _sparks: Array = []         # [GPUParticles3D, next time]
var _t := 0.0
var _wind_t := 0.0

static func old() -> bool:
	return Game.cmd_arg("oldufo", "") == "1"

## The node that keeps the site alive (sparks now and then, smoke leaning with the wind).
static func node_of(mg) -> UfoSite:
	var n: UfoSite = mg.root.get_node_or_null("UfoSite")
	if n == null:
		n = UfoSite.new()
		n.name = "UfoSite"
		mg.root.add_child(n)
	return n

# ---- what the map builder calls ---------------------------------------------------------------
## A small ship shot down: @a r its radius. The furrow runs from it towards +z.
static func crash_small(mg, c: Vector3, r: float) -> void:
	var k := node_of(mg)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(c)) ^ 0x5F17E
	k._decal(mg, c, Vector2(r + 7.0, r + 7.0) * 2.0, _tex("soot"), Color(0.34, 0.32, 0.3, 1.0), rng.randf() * TAU)
	# the furrow: churned earth from under the hull out to ~17 m, banks of thrown-up soil either side
	var fz0 := r * 0.4
	var fz1 := 17.5
	k._decal(mg, c + Vector3(0, 0, (fz0 + fz1) / 2.0), Vector2(5.4, fz1 - fz0 + 2.0), _tex("furrow"), _dirt_col(mg), 0.0)
	for s in [-1.0, 1.0]:
		k._bank(mg, c, s, r * 0.85, fz1 - 0.5, rng, r + 0.9)
	k._clods(mg, c, r, fz1, rng)
	# it smoulders where it first dug in, the wreck smokes, a torn conduit spits sparks
	var fp: Vector3 = c + Vector3(2.5, 0.0, r + 2.5)
	mg._flame_fx(fp + Vector3(0, 0.1, 0), 16)
	k._smoke(mg, fp + Vector3(0, 0.6, 0), 0.7)
	var top := {"scout": 2.6, "raider": 2.9, "harvester": 3.6}.get(mg.ufo_kind, 3.0) as float
	k._smoke(mg, c + Vector3(rng.randf_range(-1.0, 1.0), top, r * 0.35), 1.0)
	var a := rng.randf_range(0.6, 2.4) * (1.0 if rng.randf() < 0.5 else -1.0)   # a side, not the ramp (-z)
	k._spark_spot(mg, c + Vector3(sin(a), 0, cos(a)) * (r * 0.92) + Vector3(0, 1.1, 0), rng)

## A small ship landed: the grass (snow, sand) pressed into a swirl by its jets, dust in its light.
static func landed_small(mg, c: Vector3, r: float) -> void:
	var k := node_of(mg)
	k._decal(mg, c, Vector2(r + 4.5, r + 4.5) * 2.0, _tex("swirl"), _press_col(mg), 0.0)
	k._motes(mg, c, r)

## A giant: the scorched (or pressed) ground under it, smoke from the fires along the skirt.
static func giant(mg, c: Vector3, fires: Array) -> void:
	var k := node_of(mg)
	if mg.mtype == "crash":
		k._decal(mg, c, Vector2(66, 66), _tex("soot"), Color(0.34, 0.32, 0.3, 0.95), 0.4)
		for i in mini(2, fires.size()):
			k._smoke(mg, (fires[i] as Vector3) + Vector3(0, 0.8, 0), 1.3)
	else:
		k._decal(mg, c, Vector2(64, 64), _tex("swirl"), _press_col(mg), 0.0)

# ---- pieces -----------------------------------------------------------------------------------
func _decal(mg, p: Vector3, sz: Vector2, tex: Texture2D, col: Color, yaw: float) -> Decal:
	var d := Decal.new()
	d.size = Vector3(sz.x, 1.2, sz.y)
	d.texture_albedo = tex
	d.modulate = col
	d.albedo_mix = 1.0
	d.normal_fade = 0.5             # walls, the hull and the banks' sides stay clean
	d.upper_fade = 0.2
	d.lower_fade = 0.2
	d.cull_mask = 1
	d.distance_fade_enabled = true
	d.distance_fade_begin = 90.0
	d.distance_fade_length = 20.0
	mg.root.add_child(d)
	d.position = p + Vector3(0, 0.1, 0)
	d.rotation.y = yaw
	return d

static func _dirt_col(mg) -> Color:
	match String(mg.terrain):
		"snow": return Color(0.34, 0.27, 0.2, 0.95)       # soil thrown up through the snow
		"desert", "dry": return Color(0.55, 0.42, 0.27, 0.9)
		"mars": return Color(0.36, 0.14, 0.08, 0.9)
	return Color(0.4, 0.29, 0.18, 0.95)

static func _press_col(mg) -> Color:
	match String(mg.terrain):
		"snow": return Color(0.78, 0.84, 0.95, 0.75)      # glazed, packed snow
		"desert", "dry": return Color(0.55, 0.43, 0.27, 0.55)
		"mars": return Color(0.3, 0.12, 0.07, 0.6)
	if String(mg.biome) in ["industrial", "base"]:
		return Color(0.25, 0.25, 0.25, 0.45)
	return Color(0.62, 0.6, 0.32, 0.7)                     # flattened grass, paler and straw-ish

## A bank of thrown-up soil along the furrow, side @a s (-1 left, +1 right): low, wavy, walkable
## (a collision like the ground's - it would look odd to sink into it).
func _bank(mg, c: Vector3, s: float, z0: float, z1: float, rng: RandomNumberGenerator, solid_from := -INF) -> void:
	var n := FastNoiseLite.new()
	n.seed = rng.randi()
	n.frequency = 0.35
	var rows := 18
	# (2026-12-10: rises from the ground where it turns solid - no open end to get under)
	var cols := 5
	var pts := []
	for i in rows + 1:
		var z: float = lerpf(z0, z1, float(i) / rows)
		var grow: float = clampf((z - maxf(z0, solid_from)) / 2.5, 0.0, 1.0) * clampf((z1 - z) / 4.0, 0.0, 1.0)
		var h: float = (0.22 + 0.14 * n.get_noise_1d(z * 3.0)) * grow + 0.02
		var x0: float = 2.0 + 0.5 * grow + 0.25 * n.get_noise_1d(z * 2.0 + 40.0)
		var w: float = 1.0 + 0.5 * grow
		var row := []
		for j in cols + 1:
			var u := float(j) / cols
			var y: float = h * sin(u * PI) * (0.9 + 0.2 * n.get_noise_2d(z * 4.0, u * 9.0))
			if j == 0 or j == cols:
				y = -0.03
			row.append(c + Vector3(s * (x0 + u * w), y, z))
		pts.append(row)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := PackedVector3Array()
	for i in rows:
		for j in cols:
			var q := [pts[i][j], pts[i][j + 1], pts[i + 1][j + 1], pts[i + 1][j]]
			for tri in [[q[0], q[1], q[2]], [q[0], q[2], q[3]]]:
				var a: Vector3 = tri[0]
				var b: Vector3 = tri[1]
				var d: Vector3 = tri[2]
				if (b - a).cross(d - a).y < 0.0:
					tri = [a, d, b]
				for v in tri:
					st.set_uv(Vector2((v as Vector3).x, (v as Vector3).z) * 0.25)
					st.add_vertex(v)
					if pts[i][0].z - c.z >= solid_from:       # (2026-12-10: not in the gap under the hull - a body got wedged there)
						faces.append(v)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = Game.mat(_bank_tex(mg))
	mi.name = "UfoBank"
	mg.root.add_child(mi, true)
	var sb := StaticBody3D.new()
	sb.name = "UfoBankBody"
	sb.collision_layer = 1
	sb.set_meta("surf", "dirt")
	var cs := CollisionShape3D.new()
	var sh := ConcavePolygonShape3D.new()
	sh.set_faces(faces)
	cs.shape = sh
	sb.add_child(cs)
	mg.root.add_child(sb, true)

static func _bank_tex(mg) -> String:
	match String(mg.terrain):
		"desert", "dry": return "sand"
		"mars": return "mars"
	return "dirt"

## Clods of earth and turf flung out along the furrow (one MultiMesh, no collision - ankle-high).
func _clods(mg, c: Vector3, r: float, z1: float, rng: RandomNumberGenerator) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 0.7
	sm.radial_segments = 6
	sm.rings = 3
	mm.mesh = sm
	var n := 46
	mm.instance_count = n
	for i in n:
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		var z := rng.randf_range(r * 0.7, z1 + 3.0)
		var x := side * rng.randf_range(1.2, 5.2)
		var s := rng.randf_range(0.08, 0.26)
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * rng.randf_range(1.0, 1.6), s * 0.7, s))
		mm.set_instance_transform(i, Transform3D(b, c + Vector3(x, s * 0.15, z)))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.material_override = Game.mat(_bank_tex(mg))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = 60.0
	mi.name = "UfoClods"
	mg.root.add_child(mi, true)

## A column of smoke (seen from far off, the wind takes it). @a k size.
func _smoke(mg, p: Vector3, k: float) -> void:
	var ps := GPUParticles3D.new()
	ps.amount = int(26 * k) + 8
	ps.lifetime = 13.0 * clampf(k, 0.7, 1.2)
	ps.preprocess = 12.0            # already rising when the team lands
	ps.fixed_fps = 30
	ps.visibility_aabb = AABB(Vector3(-18, -2, -18), Vector3(36, 40, 36))
	ps.process_material = _smoke_mat()
	var q := QuadMesh.new()
	q.size = Vector2(1.6, 1.6) * k
	q.material = _smoke_draw()
	ps.draw_pass_1 = q
	ps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ps.name = "UfoSmoke"
	mg.root.add_child(ps, true)
	ps.position = p

static func _smoke_mat() -> ParticleProcessMaterial:
	if _smoke_pm == null:
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.5
		pm.direction = Vector3.UP
		pm.spread = 8.0
		pm.initial_velocity_min = 1.0
		pm.initial_velocity_max = 1.8
		pm.gravity = Vector3(0, 0.12, 0)
		pm.damping_min = 0.05
		pm.damping_max = 0.12
		pm.angle_min = 0.0
		pm.angle_max = 360.0
		pm.angular_velocity_min = -8.0
		pm.angular_velocity_max = 8.0
		pm.scale_min = 0.8
		pm.scale_max = 1.3
		var sc := Curve.new()
		sc.add_point(Vector2(0, 0.6))
		sc.add_point(Vector2(1, 4.5))
		var sct := CurveTexture.new()
		sct.curve = sc
		pm.scale_curve = sct
		var g := Gradient.new()
		g.set_color(0, Color(0.16, 0.15, 0.14, 0.0))
		g.set_color(1, Color(0.42, 0.41, 0.4, 0.0))
		g.add_point(0.08, Color(0.13, 0.12, 0.11, 0.62))
		g.add_point(0.55, Color(0.3, 0.29, 0.28, 0.32))
		var gt := GradientTexture1D.new()
		gt.gradient = g
		pm.color_ramp = gt
		_smoke_pm = pm
	return _smoke_pm

static var _smoke_dm: StandardMaterial3D
static func _smoke_draw() -> StandardMaterial3D:
	if _smoke_dm == null:
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX     # lit by the fires and the moon, cheap
		m.vertex_color_use_as_albedo = true
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.albedo_texture = _tex("puff")
		m.disable_receive_shadows = true
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_smoke_dm = m
	return _smoke_dm

## A torn conduit on the hull: a short shower of sparks every few seconds.
func _spark_spot(mg, p: Vector3, rng: RandomNumberGenerator) -> void:
	var ps := GPUParticles3D.new()
	ps.amount = 22
	ps.lifetime = 0.8
	ps.one_shot = true
	ps.explosiveness = 0.85
	ps.emitting = false
	ps.fixed_fps = 60
	ps.visibility_aabb = AABB(Vector3(-3, -3, -3), Vector3(6, 6, 6))
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0.3, 0) + (p - Vector3(mg.info["ufo"])).normalized()
	pm.spread = 35.0
	pm.initial_velocity_min = 1.5
	pm.initial_velocity_max = 4.0
	pm.gravity = Vector3(0, -9.0, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.0
	var g := Gradient.new()
	g.set_color(0, Color(1.0, 0.95, 0.75, 1.0))
	g.set_color(1, Color(1.0, 0.35, 0.05, 0.0))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	ps.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.035, 0.035)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	q.material = m
	ps.draw_pass_1 = q
	ps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ps.name = "UfoSparks"
	mg.root.add_child(ps, true)
	ps.position = p
	_sparks.append([ps, rng.randf_range(1.0, 3.0)])

## Fine violet dust hanging in the light under a landed ship.
func _motes(mg, c: Vector3, r: float) -> void:
	var ps := GPUParticles3D.new()
	ps.amount = 60
	ps.lifetime = 9.0
	ps.preprocess = 9.0
	ps.fixed_fps = 30
	ps.visibility_aabb = AABB(Vector3(-r, -1, -r), Vector3(2 * r, 6, 2 * r))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = r * 0.55
	pm.emission_ring_inner_radius = 0.5
	pm.emission_ring_height = 2.8
	pm.direction = Vector3.UP
	pm.spread = 60.0
	pm.initial_velocity_min = 0.03
	pm.initial_velocity_max = 0.15
	pm.gravity = Vector3(0, 0.02, 0)
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.4
	pm.turbulence_noise_speed_random = 0.3
	var g := Gradient.new()
	g.set_color(0, Color(0.75, 0.55, 1.0, 0.0))
	g.set_color(1, Color(0.75, 0.55, 1.0, 0.0))
	g.add_point(0.3, Color(0.8, 0.6, 1.0, 0.55))
	g.add_point(0.75, Color(0.8, 0.6, 1.0, 0.4))
	var gt := GradientTexture1D.new()
	gt.gradient = g
	pm.color_ramp = gt
	ps.process_material = pm
	var q := QuadMesh.new()
	q.size = Vector2(0.03, 0.03)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_texture = _tex("puff")
	q.material = m
	ps.draw_pass_1 = q
	ps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ps.name = "UfoMotes"
	mg.root.add_child(ps, true)
	ps.position = c + Vector3(0, 0.3, 0)

func _process(delta: float) -> void:
	_t += delta
	for s in _sparks:
		if _t >= float(s[1]) and is_instance_valid(s[0]):
			(s[0] as GPUParticles3D).restart()
			s[1] = _t + randf_range(1.6, 5.0) * (0.35 if randf() < 0.25 else 1.0)   # sometimes two in a row
	_wind_t -= delta
	if _wind_t <= 0.0 and _smoke_pm != null:
		_wind_t = 1.0
		var m := get_parent().get_parent()
		var w: Vector3 = m.wind_now() if m != null and m.has_method("wind_now") else Vector3.ZERO
		_smoke_pm.gravity = Vector3(w.x * 0.35, 0.12, w.z * 0.35)

func _exit_tree() -> void:
	if _smoke_pm != null:
		_smoke_pm.gravity = Vector3(0, 0.12, 0)

# ---- pictures, made once in code --------------------------------------------------------------
static func _tex(kind: String) -> ImageTexture:
	if _texs.has(kind):
		return _texs[kind]
	var S := 256 if kind != "puff" else 64
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	var n := FastNoiseLite.new()
	n.seed = 1990 + kind.length()
	n.frequency = 0.03
	n.fractal_octaves = 4
	var n2 := FastNoiseLite.new()
	n2.seed = 77
	n2.frequency = 0.12
	for y in S:
		for x in S:
			var u := (x + 0.5) / S * 2.0 - 1.0
			var v := (y + 0.5) / S * 2.0 - 1.0
			var rr := Vector2(u, v).length()
			var col := Color(1, 1, 1, 0)
			match kind:
				"soot":
					# black char in the middle, ragged ash-grey edge, embers of lighter ash
					var edge: float = 0.82 + 0.16 * n.get_noise_2d(x, y)
					var a: float = clampf((edge - rr) / 0.18, 0.0, 1.0)
					var shade: float = 0.02 + 0.6 * pow(clampf((rr - 0.66) / maxf(edge - 0.66, 0.05), 0.0, 1.0), 1.8) + 0.1 * n2.get_noise_2d(x, y)
					col = Color(shade, shade, shade, a * (0.94 + 0.06 * n2.get_noise_2d(x + 99, y)))
				"furrow":
					# u across, v along: a dark wet trench in the middle, churned lighter earth to the sides
					var across: float = absf(u + 0.12 * n.get_noise_2d(0, y * 2.0))
					var ends: float = clampf((1.0 - absf(v)) / 0.12, 0.0, 1.0)
					var a2: float = clampf((0.95 - across) / 0.25, 0.0, 1.0) * ends
					var streak: float = 0.5 + 0.5 * n2.get_noise_2d(x * 3.0, y * 0.25)
					var shade2: float = lerpf(0.45, 1.2, clampf(across / 0.8, 0.0, 1.0)) * (0.75 + 0.35 * streak)
					col = Color(shade2, shade2, shade2, a2 * 0.95)
				"swirl":
					# grass laid flat in a spiral by the jets, a bare ring where the hull's heat sat
					var th := atan2(v, u)
					var s: float = th * 3.0 + log(maxf(rr, 0.02)) * 7.0
					var band: float = 0.5 + 0.5 * sin(s * 4.0 + 2.0 * n2.get_noise_2d(x, y))
					var edge3: float = 0.9 + 0.08 * n.get_noise_2d(x, y)
					var a3: float = clampf((edge3 - rr) / 0.14, 0.0, 1.0) * (0.45 + 0.55 * band)
					var shade3: float = 0.75 + 0.35 * band
					col = Color(shade3, shade3, shade3, a3)
				"puff":
					var a4: float = clampf(1.0 - rr, 0.0, 1.0)
					a4 = a4 * a4 * (0.7 + 0.3 * n.get_noise_2d(x * 4.0, y * 4.0))
					col = Color(1, 1, 1, a4)
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	_texs[kind] = t
	return t
