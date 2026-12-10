class_name BlastFx
extends RefCounted
## Výbuchy (2026-12-09, Ari: „větší výbuch třeba pro ty majáky… vizuální věci, ale hlídej FPS“).
## Dřív: oranžová koule, která se za 0,4 s smrštila. Teď vrstvy, všechny jako GPU částice
## (jeden uzel = jedno kreslení, nic se nepočítá na CPU), bez stínů:
##   záblesk -> ohnivý mrak (měkké chomáče s šumem) -> jiskry po drahách -> hroudy hlíny
##   -> prachový prstenec po zemi -> kouř stoupá a řídne; velký/maják navíc saze na zemi.
## Druhy: "small" (Claymore, malá raketa, granát vetřelce u nohou…), "big" (granát, raketa, auto,
## Kolos, plazmový granát), "huge" (náložka na majáku: hřib a sloup kouře, který chvíli zůstane).
## Materiály a procesy částic se staví jednou (static), takže druhý výbuch nic nekompiluje;
## mission.warm_fx je předehřeje pod načítací obrazovkou. Každý počítač kreslí sám (nic po síti).
## Výkon: počty částic × Game.detail (blízko 0,6 / střední 1 / daleko 1,25), daleko od kamery
## (> 90 m) jen záblesk, světlo a kouř. Saze z výbuchů: nejvýš MARKS_MAX na mapě, nejstarší zmizí.

const MARKS_MAX := 48
static var _mats := {}
static var _procs := {}
static var _meshes := {}

## Výbuch v p. size ~ poloměr ohně v metrech / 2 (granát 1,25, raketa 1, maják 2,4).
static func spawn(parent: Node, p: Vector3, size: float, kind := "big") -> Node3D:
	var root := Node3D.new()
	root.name = "BlastFx"
	parent.add_child(root)
	root.global_position = p
	var q: float = [0.6, 1.0, 1.25][clampi(int(Game.detail), 0, 2)]
	var cam := parent.get_viewport().get_camera_3d() if parent.is_inside_tree() else null
	var far := cam != null and cam.global_position.distance_to(p) > 90.0
	var s := size
	var huge := kind == "huge"
	var small := kind == "small"
	# 1) flash + light (no shadow: a shadow from a light this short only costs)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.62, 0.28)
	l.light_energy = 6.0 if small else (16.0 if huge else 11.0)
	l.omni_range = (7.0 if small else 13.0) * s + 3.0
	l.omni_attenuation = 1.6
	l.shadow_enabled = false
	root.add_child(l)
	l.position = Vector3(0, 0.8 * s, 0)
	_emit(root, "flash", 1, 0.12, Vector3.ZERO, s)
	# 2) the fireball
	_emit(root, "fire", int((6 if small else 16) * q) + (10 if huge else 0), 0.55 if small else (1.25 if huge else 0.85), Vector3(0, 0.2 * s, 0), s)
	if not far:
		# 3) sparks on arcs, 4) clods of earth, 5) a ring of dust along the ground
		_emit(root, "spark", int((12 if small else 30) * q) + (20 if huge else 0), 1.3, Vector3(0, 0.3, 0), s)
		if not small:
			_emit(root, "clod", int(14 * q) + (10 if huge else 0), 1.4, Vector3(0, 0.2, 0), s)
		_emit(root, "dust", int((8 if small else 16) * q), 2.2 if small else 3.0, Vector3(0, 0.15, 0), s)
	# 6) smoke: rises, grows, thins out
	_emit(root, "smoke", int((6 if small else 15) * q) + (8 if huge else 0), 3.5 if small else 6.5, Vector3(0, 0.6 * s, 0), s)
	var life := 6.0
	if huge:
		# the beacon: a mushroom - a slower, taller column that keeps feeding for a while
		var col := _emit(root, "column", int(34 * q), 9.0, Vector3(0, 1.2, 0), s)
		col.one_shot = false
		col.explosiveness = 0.0
		col.create_tween().tween_property(col, "emitting", false, 0.0).set_delay(3.2)
		life = 13.5
	var tw := root.create_tween()
	tw.tween_property(l, "light_energy", l.light_energy * 0.35, 0.08)
	tw.tween_property(l, "light_energy", 0.0, 0.55 if small else 0.9)
	root.create_tween().tween_callback(root.queue_free).set_delay(life)
	return root

## Saze z výbuchu na zemi (Decal jako u ohně). Drží nejvýš MARKS_MAX, nejstarší zmizí.
static func mark(m: Node, p: Vector3, size: float) -> void:
	if not m.has_method("scorch_at"):
		return
	var space := (m as Node3D).get_world_3d().direct_space_state
	var g := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.5, 0), p + Vector3(0, -2.0, 0), Game.WORLD))
	if g.is_empty():
		return
	var d: Decal = m.scorch_at(g["position"], size)
	keep_mark(m, d)

static func keep_mark(m: Node, d: Node) -> void:
	var list: Array = m.get_meta("blast_marks", [])
	list.append(d)
	while list.size() > MARKS_MAX:
		var o = list.pop_front()
		if is_instance_valid(o):
			o.queue_free()
	m.set_meta("blast_marks", list)

## Předehřátí (mission.warm_fx): jeden drobný výbuch každého druhu pod načítací obrazovkou.
static func warm(holder: Node3D) -> void:
	var r := spawn(holder, holder.global_position, 0.05, "huge")
	r.scale = Vector3.ONE * 0.05
	r.create_tween().tween_callback(r.queue_free).set_delay(0.4)
	# propálenina (Decal s vlastními texturami) a nábojnice: ať se nic nepřekládá při prvním výstřelu
	if _burn_tex == null:
		_make_burn()
	var d := Decal.new()
	d.size = Vector3(0.05, 0.05, 0.05)
	d.texture_albedo = _burn_tex
	d.texture_emission = _burn_glow
	d.emission_energy = 3.0
	holder.add_child(d)
	d.create_tween().tween_callback(d.queue_free).set_delay(0.4)
	Casings.warm(holder)
	preload("res://scripts/hit_marks.gd").warm(holder)      # (10. 12.) stopy zásahů

# ---- částice ----------------------------------------------------------------------------------
static func _emit(root: Node3D, what: String, n: int, life: float, at: Vector3, s: float) -> GPUParticles3D:
	var g := GPUParticles3D.new()
	g.amount = maxi(1, n)
	g.lifetime = life
	g.one_shot = true
	g.explosiveness = 0.92 if what != "smoke" else 0.75
	g.randomness = 0.4
	g.fixed_fps = 0
	g.interpolate = false
	g.local_coords = false
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.process_material = _proc(what, s)
	g.draw_pass_1 = _mesh(what)
	var r := 14.0 * s + 6.0
	g.visibility_aabb = AABB(Vector3(-r, -2.0, -r), Vector3(r * 2.0, r * 2.2, r * 2.0))
	g.speed_scale = 1.0
	root.add_child(g)
	g.position = at
	g.emitting = true
	return g

static func _curve(pts: Array) -> CurveTexture:
	var c := Curve.new()
	for pt in pts:
		c.add_point(Vector2(pt[0], pt[1]))
	var t := CurveTexture.new()
	t.curve = c
	return t

static func _ramp(cols: Array) -> GradientTexture1D:
	var gr := Gradient.new()
	var offs := PackedFloat32Array()
	var cs := PackedColorArray()
	for c in cols:
		offs.append(c[0])
		cs.append(c[1])
	gr.offsets = offs
	gr.colors = cs
	var t := GradientTexture1D.new()
	t.gradient = gr
	return t

## Proces podle druhu a velikosti (velikost zaokrouhlená na 0,05: pár variant, každá jednou).
static func _proc(what: String, size: float) -> ParticleProcessMaterial:
	var sz := snappedf(maxf(size, 0.05), 0.05)
	var key := "%s@%.2f" % [what, sz]
	if _procs.has(key):
		return _procs[key]
	var m := _proc_base(what)
	var sv := sqrt(sz)
	if what not in ["spark", "clod"]:
		m.scale_min *= sz; m.scale_max *= sz
	m.initial_velocity_min *= sv; m.initial_velocity_max *= sv
	if m.emission_shape == ParticleProcessMaterial.EMISSION_SHAPE_SPHERE:
		m.emission_sphere_radius *= sz
	elif m.emission_shape == ParticleProcessMaterial.EMISSION_SHAPE_RING:
		m.emission_ring_radius *= sz
		m.emission_ring_inner_radius *= sz
	_procs[key] = m
	return m

static func _proc_base(what: String) -> ParticleProcessMaterial:
	var m := ParticleProcessMaterial.new()
	m.angle_min = -180.0
	m.angle_max = 180.0
	match what:
		"flash":
			m.gravity = Vector3.ZERO
			m.scale_min = 5.0; m.scale_max = 5.0
			m.scale_curve = _curve([[0.0, 0.4], [0.25, 1.0], [1.0, 0.2]])
			m.color_ramp = _ramp([[0.0, Color(1, 0.95, 0.8, 1)], [1.0, Color(1, 0.6, 0.2, 0)]])
		"fire":
			m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			m.emission_sphere_radius = 0.35
			m.direction = Vector3(0, 1, 0)
			m.spread = 180.0
			m.initial_velocity_min = 1.2; m.initial_velocity_max = 3.6
			m.damping_min = 4.0; m.damping_max = 6.0
			m.gravity = Vector3(0, 2.2, 0)
			m.scale_min = 2.0; m.scale_max = 3.1
			m.scale_curve = _curve([[0.0, 0.3], [0.18, 1.0], [1.0, 1.5]])
			m.angular_velocity_min = -40.0; m.angular_velocity_max = 40.0
			m.color_ramp = _ramp([[0.0, Color(1.0, 0.97, 0.85, 1)], [0.12, Color(1.0, 0.78, 0.3, 1)],
				[0.4, Color(0.95, 0.38, 0.08, 0.95)], [0.75, Color(0.35, 0.1, 0.03, 0.6)], [1.0, Color(0.08, 0.06, 0.05, 0)]])
		"spark":
			m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			m.emission_sphere_radius = 0.3
			m.direction = Vector3(0, 1, 0)
			m.spread = 75.0
			m.initial_velocity_min = 7.0; m.initial_velocity_max = 17.0
			m.gravity = Vector3(0, -14.0, 0)
			m.damping_min = 0.5; m.damping_max = 1.5
			m.particle_flag_align_y = true
			m.angle_min = 0.0; m.angle_max = 0.0
			m.scale_min = 0.6; m.scale_max = 1.3
			m.scale_curve = _curve([[0.0, 1.0], [0.7, 0.8], [1.0, 0.0]])
			m.color_ramp = _ramp([[0.0, Color(1, 0.95, 0.7, 1)], [0.5, Color(1, 0.6, 0.15, 1)], [1.0, Color(0.6, 0.15, 0.03, 1)]])
		"clod":
			m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			m.emission_sphere_radius = 0.4
			m.direction = Vector3(0, 1, 0)
			m.spread = 55.0
			m.initial_velocity_min = 5.0; m.initial_velocity_max = 11.0
			m.gravity = Vector3(0, -16.0, 0)
			m.angular_velocity_min = -300.0; m.angular_velocity_max = 300.0
			m.scale_min = 0.5; m.scale_max = 1.6
			m.scale_curve = _curve([[0.0, 1.0], [0.8, 1.0], [1.0, 0.0]])
		"dust":
			m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
			m.emission_ring_axis = Vector3(0, 1, 0)
			m.emission_ring_radius = 0.8
			m.emission_ring_inner_radius = 0.4
			m.emission_ring_height = 0.1
			m.direction = Vector3(1, 0, 0)
			m.spread = 180.0
			m.flatness = 1.0
			m.initial_velocity_min = 6.0; m.initial_velocity_max = 10.0
			m.damping_min = 5.0; m.damping_max = 7.0
			m.gravity = Vector3(0, 0.25, 0)
			m.scale_min = 1.6; m.scale_max = 2.6
			m.scale_curve = _curve([[0.0, 0.4], [0.3, 1.0], [1.0, 1.7]])
			m.color_ramp = _ramp([[0.0, Color(0.4, 0.35, 0.28, 0.0)], [0.1, Color(0.4, 0.35, 0.28, 0.5)], [1.0, Color(0.48, 0.45, 0.4, 0.0)]])
		"smoke":
			m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			m.emission_sphere_radius = 0.6
			m.direction = Vector3(0, 1, 0)
			m.spread = 30.0
			m.initial_velocity_min = 1.0; m.initial_velocity_max = 2.6
			m.damping_min = 0.5; m.damping_max = 0.9
			m.gravity = Vector3(0.15, 0.55, 0)
			m.scale_min = 3.0; m.scale_max = 4.2
			m.scale_curve = _curve([[0.0, 0.45], [1.0, 2.4]])
			m.angular_velocity_min = -12.0; m.angular_velocity_max = 12.0
			m.color_ramp = _ramp([[0.0, Color(0.12, 0.1, 0.09, 0.0)], [0.07, Color(0.12, 0.1, 0.09, 0.85)],
				[0.45, Color(0.24, 0.23, 0.22, 0.6)], [1.0, Color(0.38, 0.38, 0.38, 0.0)]])
		"column":
			m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			m.emission_sphere_radius = 0.45
			m.direction = Vector3(0, 1, 0)
			m.spread = 9.0
			m.initial_velocity_min = 3.2; m.initial_velocity_max = 4.6
			m.damping_min = 0.25; m.damping_max = 0.4
			m.gravity = Vector3(0.3, 0.25, 0)
			m.scale_min = 1.5; m.scale_max = 2.3
			m.scale_curve = _curve([[0.0, 0.5], [0.6, 1.6], [1.0, 2.6]])
			m.angular_velocity_min = -10.0; m.angular_velocity_max = 10.0
			m.color_ramp = _ramp([[0.0, Color(0.9, 0.4, 0.1, 0.0)], [0.04, Color(0.7, 0.28, 0.08, 0.85)], [0.14, Color(0.14, 0.12, 0.11, 0.85)],
				[0.6, Color(0.27, 0.26, 0.25, 0.5)], [1.0, Color(0.4, 0.4, 0.4, 0.0)]])
	return m

static func _mesh(what: String) -> Mesh:
	if _meshes.has(what):
		return _meshes[what]
	var mesh: Mesh
	match what:
		"spark":
			var b := BoxMesh.new()
			b.size = Vector3(0.035, 0.32, 0.035)
			b.material = _mat("hot")
			mesh = b
		"clod":
			var b2 := BoxMesh.new()
			b2.size = Vector3(0.13, 0.09, 0.11)
			b2.material = _mat("clod")
			mesh = b2
		_:
			var qm := QuadMesh.new()
			qm.size = Vector2(1, 1)
			qm.material = _mat("fire" if what in ["fire", "flash"] else "smoke")
			mesh = qm
	_meshes[what] = mesh
	return mesh

const SHADER_PUFF := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, %s, specular_disabled, shadows_disabled;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform float glow = 0.0;
varying float v_seed;
varying float v_age;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) { return vnoise(p) * 0.55 + vnoise(p * 2.1 + 3.1) * 0.3 + vnoise(p * 4.3 + 7.7) * 0.15; }
void vertex() {
	mat4 w = mat4(normalize(INV_VIEW_MATRIX[0]), normalize(INV_VIEW_MATRIX[1]), normalize(INV_VIEW_MATRIX[2]), MODEL_MATRIX[3]);
	float a = INSTANCE_CUSTOM.x;
	w = w * mat4(vec4(cos(a), -sin(a), 0.0, 0.0), vec4(sin(a), cos(a), 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_MATRIX = VIEW_MATRIX * w;
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0), vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0), vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	v_seed = float(INSTANCE_ID) * 1.618;
	v_age = INSTANCE_CUSTOM.y;
}
void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	float n = fbm(uv * 2.2 + vec2(v_seed, v_seed * 0.7) + v_age * 1.3);
	float r = length(uv) + (n - 0.5) * 0.75;
	float shape = smoothstep(1.0, 0.3, r);
	// soft edge where the puff meets the ground or a wall
	float d = texture(depth_tex, SCREEN_UV).r;
	vec4 wp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	float scene_z = -wp.z / wp.w;
	float soft = clamp((scene_z + VERTEX.z) / 0.8, 0.0, 1.0);
	vec3 col = COLOR.rgb;
	if (glow > 0.0) {
		float core = smoothstep(0.75, 0.0, r);
		col = mix(col, col * 1.6 + vec3(0.25, 0.15, 0.05), core) * glow;
		ALBEDO = col;
	} else {
		ALBEDO = col * (0.75 + 0.5 * n);
	}
	ALPHA = clamp(shape * COLOR.a * soft, 0.0, 1.0);
}
"""

static func _mat(what: String) -> Material:
	if _mats.has(what):
		return _mats[what]
	var m: Material
	match what:
		"fire":
			var sh := Shader.new()
			sh.code = SHADER_PUFF % "unshaded"
			var sm := ShaderMaterial.new()
			sm.shader = sh
			sm.set_shader_parameter("glow", 2.2)
			m = sm
		"smoke":
			var sh2 := Shader.new()
			sh2.code = SHADER_PUFF % "diffuse_lambert_wrap"
			var sm2 := ShaderMaterial.new()
			sm2.shader = sh2
			sm2.set_shader_parameter("glow", 0.0)
			m = sm2
		"hot":
			var st := StandardMaterial3D.new()
			st.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			st.vertex_color_use_as_albedo = true
			st.albedo_color = Color(2.2, 1.6, 1.0)
			m = st
		"clod":
			var st2 := StandardMaterial3D.new()
			st2.albedo_color = Color(0.17, 0.13, 0.1)
			st2.roughness = 1.0
			m = st2
	_mats[what] = m
	return m

# ---- propálená místa (2026-12-09, Ari: „opálená místa po zásahu plazmou nebo laserem“) ----------
## Malý obtisk (Decal) tam, kam plazma nebo laser trefí zeď, zem, auto: černý střed, žhnoucí okraj,
## který za ~2,5 s vychladne (zelený u plazmy, oranžový u laseru). Jen na pevné mapě, ne na postavách.
## Nejvýš BURNS_MAX na mapě (nejstarší zmizí), dva zásahy blíž než 12 cm = jen jeden obtisk.
const BURNS_MAX := 72
static var _burn_tex: ImageTexture
static var _burn_glow: ImageTexture

## kind: "plasma" | "laser" | "cannon" (plazmový kanón, laserový kanón).
static func burn(m: Node, from: Vector3, to: Vector3, kind: String) -> void:
	if not (m is Node3D) or not m.is_inside_tree():
		return
	var dir := to - from
	if dir.length() < 0.05:
		return
	dir = dir.normalized()
	var space := (m as Node3D).get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(to - dir * 0.35, to + dir * 0.35, Game.WORLD)
	var hit := space.intersect_ray(q)
	if hit.is_empty() or not (hit["collider"] is StaticBody3D):
		return
	var p: Vector3 = hit["position"]
	var nrm: Vector3 = hit["normal"]
	var list: Array = m.get_meta("burn_marks", [])
	for i in range(list.size() - 1, maxi(-1, list.size() - 10), -1):
		var o = list[i]
		if is_instance_valid(o) and (o as Node3D).global_position.distance_to(p) < 0.12:
			return
	if _burn_tex == null:
		_make_burn()
	var r: float = {"plasma": 0.3, "laser": 0.2, "cannon": 0.6, "lcannon": 0.5}.get(kind, 0.2) * randf_range(0.85, 1.15)
	var d := Decal.new()
	d.name = "Burn"
	d.size = Vector3(r * 2.0, 0.24, r * 2.0)
	d.texture_albedo = _burn_tex
	d.texture_emission = _burn_glow
	d.modulate = Color(1, 1, 1, 0.92)
	d.emission_energy = 3.0
	d.albedo_mix = 1.0
	d.normal_fade = 0.2
	d.upper_fade = 0.15
	d.lower_fade = 0.15
	d.cull_mask = 1
	d.distance_fade_enabled = true
	d.distance_fade_begin = 35.0
	d.distance_fade_length = 8.0
	m.add_child(d)
	# Decal kreslí podél své osi -Y: osa Y = normála povrchu
	var up := nrm
	var side := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	var b := Basis(side, up, side.cross(up)).rotated(up, randf() * TAU)
	d.global_transform = Transform3D(b, p + nrm * 0.02)
	var glow: Color = {"plasma": Color(0.45, 1.0, 0.5), "laser": Color(1.0, 0.45, 0.15), "cannon": Color(0.5, 1.0, 0.55), "lcannon": Color(1.0, 0.5, 0.2)}.get(kind, Color(1, 0.5, 0.2))
	d.modulate = Color(glow.r, glow.g, glow.b, 0.92)
	var tw := d.create_tween()
	tw.tween_property(d, "emission_energy", 0.0, 2.6).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(d, "modulate", Color(1, 1, 1, 0.92), 0.01)
	list.append(d)
	while list.size() > BURNS_MAX:
		var old = list.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	m.set_meta("burn_marks", list)

static func _make_burn() -> void:
	var n := FastNoiseLite.new()
	n.seed = 2026
	n.frequency = 0.09
	n.fractal_octaves = 3
	var S := 64
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	var glow := Image.create(S, S, false, Image.FORMAT_RGBA8)
	for y in S:
		for x in S:
			var u := (x + 0.5) / S * 2.0 - 1.0
			var v := (y + 0.5) / S * 2.0 - 1.0
			var r := sqrt(u * u + v * v)
			var nz := n.get_noise_2d(x, y) * 0.5 + 0.5
			var rr := r + (0.5 - nz) * 0.35
			var a := clampf(1.0 - smoothstep(0.35, 0.95, rr), 0.0, 1.0)
			# black glassy core, sooty halo
			var g := lerpf(0.03, 0.16, smoothstep(0.0, 0.8, rr)) + 0.05 * nz
			img.set_pixel(x, y, Color(g, g * 0.95, g * 0.9, a * (0.75 + 0.25 * nz)))
			# hot ring just inside the edge of the core (white; Decal.modulate colours it)
			var ring := exp(-pow((rr - 0.32) / 0.13, 2.0)) * (0.6 + 0.4 * nz)
			glow.set_pixel(x, y, Color(ring, ring, ring, 1.0))
	img.generate_mipmaps()
	glow.generate_mipmaps()
	_burn_tex = ImageTexture.create_from_image(img)
	_burn_glow = ImageTexture.create_from_image(glow)
