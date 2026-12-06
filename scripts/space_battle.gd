extends "res://scripts/escort.gd"
## (2026-11-29, Ari: "lehká vesmírná bitva před odletem na Mars - poslední bitva stíhaček a
## Pelikánu, který má nahoře automatickou věž") The last fight before the landing on Mars: the
## Pelikán flies out into space and the UFOs left round Mars jump it. The Sokols that are ready
## fly along (players, the rest as wingmen), the Pelikán's own turret on its back shoots by itself.
## Hold out or drive them off and the Pelikán goes straight on down to the velín; if it is shot
## to pieces it turns back for the Earth (repairs 24 h, the mission stays on the globe).
##
## Everything else is the escort (escort.gd): the attackers, the wing, the jets, the network.
## Host: the turret's aim and its hits; the others see its bursts (_turret_fx).

const TURRET_RANGE := 650.0
const TURRET_TURN := 2.6        # rad/s
const TURRET_DMG := 2.0
const TURRET_GAP := 0.14        # between two rounds of a burst
const TURRET_BURST := 6
const TURRET_REST := 0.8        # between two bursts
const TURRET_SPREAD := 0.03
const SPACE_LIMIT := 110.0
const SUN_DIR := Vector3(-0.62, 0.38, 0.55)    # towards the sun: behind the Pelikán, up left
const MARS_DIR := Vector3(0.16, 0.1, -1.0)      # ahead
const EARTH_DIR := Vector3(0.18, -0.62, 0.85)   # behind and below

var turret: Node3D            # yaw (on the Pelikán's back)
var turret_head: Node3D       # pitch + the barrels
var _tur_dir := Vector3(0, 0, -1)    # where the barrels look (world)
var _tur_cd := 1.5
var _tur_left := TURRET_BURST
var _tur_target := -1
var turret_shots := 0
var turret_kills := 0
var turret_seen := 0          # (client) bursts seen from the host
var _tur_fx_t := 0.0
var _rocks: Array = []        # [node, spin axis, speed]
var _sky_mat: ShaderMaterial
var _sky_t := 0.0
var _wait_t := 0.0            # client: waiting for the host to start the landing

func _ready() -> void:
	super._ready()
	tr_hit = 2.0
	tr_r = 11.0
	tr_label = "PELIKÁN"
	limit = SPACE_LIMIT
	cam.far = 8000.0
	_build_turret()
	if flying_transport:
		_say("POSLEDNÍ BLOKÁDA! Řídíš Pelikán k Marsu - uhýbej (A/D), Shift forsáž. Věž na hřbetě střílí sama.", 7.0)
	elif not down:
		_say("POSLEDNÍ BLOKÁDA PŘED MARSEM! UFO jdou po Pelikánu. Kryj ho - věž na hřbetě pomáhá.", 7.0)
		_mag_say()
	else:
		_say("POSLEDNÍ BLOKÁDA PŘED MARSEM! Sedíš v Pelikánu, věž na hřbetě se otáčí k UFO.", 7.0)

func _swarm_size(esc: int) -> int:
	# a light battle: five scouts, one more for every other pilot
	return 5 + maxi(0, pilots.size() - 1) + (1 if esc >= 3 else 0)

# ---- space ----------------------------------------------------------------------------------
func _world() -> void:
	night = true
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var ssh := Shader.new()
	ssh.code = """shader_type sky;
uniform vec3 sun_dir;
uniform vec3 mars_dir;
uniform float mars_r;
uniform vec3 earth_dir;
uniform float earth_r;
float h3(vec3 p){ return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453); }
float n3(vec3 p){ vec3 i = floor(p); vec3 f = fract(p); f = f*f*(3.0-2.0*f);
	return mix(mix(mix(h3(i), h3(i+vec3(1,0,0)), f.x), mix(h3(i+vec3(0,1,0)), h3(i+vec3(1,1,0)), f.x), f.y),
		mix(mix(h3(i+vec3(0,0,1)), h3(i+vec3(1,0,1)), f.x), mix(h3(i+vec3(0,1,1)), h3(i+vec3(1,1,1)), f.x), f.y), f.z); }
float fbm(vec3 p){ return n3(p) * 0.5 + n3(p * 2.1) * 0.25 + n3(p * 4.3) * 0.15 + n3(p * 8.7) * 0.1; }
// a planet as a disc of the sky: returns the sphere's normal (w = 1 inside, 0 outside) and the rim
vec4 planet(vec3 e, vec3 d, float r, out float rim){
	float c = dot(e, d);
	rim = 0.0;
	float s = sin(r);
	vec3 t = normalize(cross(d, abs(d.y) < 0.9 ? vec3(0, 1, 0) : vec3(1, 0, 0)));
	vec3 b = cross(t, d);
	vec2 p = vec2(dot(e, t), dot(e, b)) / s;
	float l = dot(p, p);
	rim = smoothstep(1.25, 1.0, sqrt(l)) * step(0.0, c);
	if (c < cos(r) || l > 1.0) return vec4(0.0);
	float z = sqrt(1.0 - l);
	return vec4(normalize(t * p.x + b * p.y - d * z), 1.0);
}
void sky(){
	vec3 e = EYEDIR;
	vec3 L = normalize(sun_dir);
	// deep space, a faint band of the galaxy, stars in two sizes
	vec3 col = vec3(0.004, 0.005, 0.012);
	vec3 gal = normalize(vec3(0.3, 0.85, -0.42));
	float band = exp(-pow(dot(e, gal), 2.0) * 18.0);
	col += vec3(0.05, 0.045, 0.07) * band * (0.5 + fbm(e * 6.0));
	float st = h3(floor(e * 420.0));
	if (st > 0.9965) col += vec3(0.75, 0.8, 1.0) * (0.4 + 0.6 * fract(st * 917.0));
	float st2 = h3(floor(e * 160.0) + 7.0);
	if (st2 > 0.9993) col += vec3(1.0, 0.93, 0.82) * 1.4;
	// the sun
	float sd = dot(e, L);
	col += vec3(1.0, 0.96, 0.86) * smoothstep(0.99955, 0.9998, sd) * 6.0;
	col += vec3(0.55, 0.45, 0.3) * pow(max(sd, 0.0), 260.0) * 1.5;
	// the Earth behind and below: seas, land, clouds, the blue rim; city lights on the night side
	float erim;
	vec4 en = planet(e, normalize(earth_dir), earth_r, erim);
	if (en.w > 0.5) {
		vec3 n = en.xyz;
		float land = fbm(n * 3.2 + 4.0);
		vec3 ec = land > 0.52 ? mix(vec3(0.17, 0.27, 0.12), vec3(0.42, 0.36, 0.22), smoothstep(0.55, 0.7, land)) : vec3(0.04, 0.12, 0.3);
		if (abs(dot(n, normalize(vec3(0.9, 0.1, 0.4)))) > 0.93) ec = vec3(0.85, 0.88, 0.92);
		float cl = smoothstep(0.5, 0.68, fbm(n * 5.0 + vec3(0.0)));
		ec = mix(ec, vec3(0.9, 0.92, 0.95), cl * 0.85);
		float lit = max(dot(n, L), 0.0);
		col = ec * (0.03 + lit * 1.1);
		if (land > 0.52 && lit < 0.05 && cl < 0.3) col += vec3(1.0, 0.65, 0.3) * step(0.985, h3(floor(n * 260.0))) * 0.6;
		col += vec3(0.25, 0.5, 1.0) * pow(1.0 - abs(dot(n, -normalize(earth_dir))), 3.0) * (0.15 + lit);
	} else {
		col += vec3(0.25, 0.5, 1.0) * erim * erim * 0.35 * max(dot(normalize(e - normalize(earth_dir)), L) + 0.3, 0.0);
	}
	// Mars ahead: rust, dark plains, a white cap; it grows as the Pelikán closes in
	float mrim;
	vec4 mn = planet(e, normalize(mars_dir), mars_r, mrim);
	if (mn.w > 0.5) {
		vec3 n = mn.xyz;
		float f = fbm(n * 4.0 + 11.0);
		vec3 mc = mix(vec3(0.62, 0.27, 0.12), vec3(0.78, 0.45, 0.24), smoothstep(0.4, 0.7, f));
		mc = mix(mc, vec3(0.28, 0.14, 0.09), smoothstep(0.55, 0.62, fbm(n * 2.2 + 3.0)) * 0.7);
		mc *= 0.85 + 0.3 * n3(n * 30.0);
		if (n.y > 0.9) mc = mix(mc, vec3(0.92, 0.9, 0.88), smoothstep(0.9, 0.94, n.y));
		float lit = max(dot(n, L), 0.0);
		col = mc * (0.02 + lit * 1.15);
		col += vec3(1.0, 0.55, 0.35) * pow(1.0 - abs(dot(n, -normalize(mars_dir))), 4.0) * 0.12 * (0.2 + lit);
	} else {
		col += vec3(1.0, 0.5, 0.3) * mrim * mrim * 0.08;
	}
	COLOR = col;
}
"""
	_sky_mat = ShaderMaterial.new()
	_sky_mat.shader = ssh
	_sky_mat.set_shader_parameter("sun_dir", SUN_DIR.normalized())
	_sky_mat.set_shader_parameter("mars_dir", MARS_DIR.normalized())
	_sky_mat.set_shader_parameter("mars_r", 0.09)
	_sky_mat.set_shader_parameter("earth_dir", EARTH_DIR.normalized())
	_sky_mat.set_shader_parameter("earth_r", 0.42)
	sky.sky_material = _sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	env.sky = sky
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.32, 0.34, 0.45)
	env.ambient_light_energy = 0.45
	env.fog_enabled = false
	env.glow_enabled = true
	env.glow_intensity = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	# the sun: hard white light from one side (space has no air to soften it)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.97, 0.9)
	sun.light_energy = 1.6
	add_child(sun)
	sun.look_at_from_position(Vector3.ZERO, -SUN_DIR.normalized(), Vector3.UP)
	# a faint red fill from Mars ahead
	var fill := DirectionalLight3D.new()
	fill.light_color = Color(1.0, 0.55, 0.35)
	fill.light_energy = 0.18
	add_child(fill)
	fill.look_at_from_position(Vector3.ZERO, -MARS_DIR.normalized(), Vector3.UP)
	# debris and stones along the way: something to see the speed against
	var rng := RandomNumberGenerator.new()
	rng.seed = 1990
	var rock_mat := StandardMaterial3D.new()
	rock_mat.albedo_color = Color(0.32, 0.28, 0.26)
	rock_mat.roughness = 1.0
	for i in 90:
		var r := Game.model("mars_rock%d" % (i % 3))
		add_child(r)
		r.position = Vector3(rng.randf_range(-900, 900), rng.randf_range(650, 1250), rng.randf_range(600, -8500))
		r.scale = Vector3.ONE * rng.randf_range(3.0, 22.0)
		r.rotation = Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)
		for mi in r.find_children("*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).material_override = rock_mat
		_rocks.append([r, Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized(), rng.randf_range(0.05, 0.4)])

## Mars grows as the Pelikán closes in; the stones turn slowly (the sky follows the camera itself).
func _sky_follow() -> void:
	var d := get_physics_process_delta_time()
	for rk in _rocks:
		(rk[0] as Node3D).rotate(rk[1], float(rk[2]) * d)
	_sky_t -= d
	if _sky_t <= 0.0 and _sky_mat != null:
		_sky_t = 0.5
		_sky_mat.set_shader_parameter("mars_r", lerpf(0.09, 0.2, clampf(t / SPACE_LIMIT, 0.0, 1.0)))

# ---- the turret on the Pelikán's back -------------------------------------------------------
func _build_turret() -> void:
	var bb := AABB()
	var first := true
	for m in tr_node.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		var a: AABB = tr_node.global_transform.affine_inverse() * mi.global_transform * mi.get_aabb()
		bb = a if first else bb.merge(a)
		first = false
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.3, 0.33, 0.31)
	steel.metallic = 0.6
	steel.roughness = 0.45
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.1, 0.1, 0.11)
	dark.metallic = 0.7
	dark.roughness = 0.4
	turret = Node3D.new()
	turret.name = "Turret"
	tr_node.add_child(turret)
	# on the spine, a little behind the middle (clear of the cockpit)
	turret.position = Vector3(bb.get_center().x, bb.end.y - 0.35, bb.get_center().z + bb.size.z * 0.12)
	var ring := MeshInstance3D.new()
	var cy := CylinderMesh.new()
	cy.top_radius = 0.75
	cy.bottom_radius = 0.95
	cy.height = 0.45
	ring.mesh = cy
	ring.material_override = steel
	ring.position.y = 0.22
	turret.add_child(ring)
	turret_head = Node3D.new()
	turret_head.position.y = 0.62
	turret.add_child(turret_head)
	var dome := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.55
	sm.height = 0.8
	dome.mesh = sm
	dome.material_override = steel
	turret_head.add_child(dome)
	for side in [-0.2, 0.2]:
		var bar := MeshInstance3D.new()
		var bm := CylinderMesh.new()
		bm.top_radius = 0.07
		bm.bottom_radius = 0.09
		bm.height = 1.7
		bar.mesh = bm
		bar.material_override = dark
		bar.rotation.x = -PI / 2
		bar.position = Vector3(side, 0.05, -0.95)
		turret_head.add_child(bar)
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.75, 0.4)
	lamp.light_energy = 0.0
	lamp.omni_range = 9.0
	lamp.name = "Flash"
	lamp.position = Vector3(0, 0.05, -1.9)
	turret_head.add_child(lamp)

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if turret == null:
		return
	_tur_fx_t -= delta
	var fl := turret_head.get_node("Flash") as OmniLight3D
	fl.light_energy = 3.0 if _tur_fx_t > 0.0 else 0.0
	if outcome == "":
		if multiplayer.is_server() or not net:
			_turret_ai(delta)
		_turret_pose(delta)
	elif outcome != "" and not (multiplayer.is_server() or not net):
		_client_wait(delta)

## Host: the nearest attacker above the Pelikán's belly, lead on it, short bursts when lined up.
func _turret_ai(delta: float) -> void:
	var from := turret_head.global_position
	var up := tr_node.global_transform.basis.y
	var best := -1
	var bd := TURRET_RANGE
	for i in swarm.size():
		var s: Dictionary = swarm[i]
		if not s["alive"]:
			continue
		var p: Vector3 = (s["node"] as Node3D).global_position
		var d := p.distance_to(from)
		if d < bd and (p - from).normalized().dot(up) > -0.25:
			bd = d
			best = i
	_tur_target = best
	_tur_cd -= delta
	if best < 0:
		return
	var s2: Dictionary = swarm[best]
	var tp: Vector3 = (s2["node"] as Node3D).global_position
	var lead := tp + ((s2["vel"] as Vector3) - tr_vel) * (bd / 900.0)
	var want := (lead - from).normalized()
	_tur_dir = _slerp_dir(_tur_dir, want, TURRET_TURN * delta)
	if _tur_cd <= 0.0 and _tur_dir.angle_to(want) < deg_to_rad(5.0):
		var dir := (_tur_dir + Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * TURRET_SPREAD).normalized()
		var muzzle := from + _tur_dir * 1.9
		_tur_tracer(muzzle, dir, false)
		turret_shots += 1
		if net:
			_turret_fx.rpc(muzzle, dir)
		_tur_left -= 1
		_tur_cd = TURRET_GAP
		if _tur_left <= 0:
			_tur_left = TURRET_BURST
			_tur_cd = TURRET_REST

func _slerp_dir(a: Vector3, b: Vector3, max_ang: float) -> Vector3:
	var ang := a.angle_to(b)
	if ang < 0.0001:
		return b
	return a.slerp(b, minf(1.0, max_ang / ang)).normalized()

## the turret turns its ring (yaw) and the head (pitch) along _tur_dir
func _turret_pose(_delta: float) -> void:
	var local: Vector3 = tr_node.global_transform.basis.inverse() * _tur_dir
	turret.rotation = Vector3(0, atan2(-local.x, -local.z), 0)
	turret_head.rotation = Vector3(atan2(local.y, Vector2(local.x, local.z).length()), 0, 0)

func _tur_tracer(from: Vector3, dir: Vector3, fake: bool) -> void:
	var gi: Dictionary = GUN_INFO["cannon"]
	var n := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.18, 0.18, 6.0)
	n.mesh = bm
	n.material_override = Game.color_mat(gi["color"], true)
	add_child(n)
	n.global_position = from
	n.look_at(from + dir, Vector3.UP)
	tracers.append({"node": n, "vel": dir * float(gi["speed"]) + tr_vel, "life": 1.0, "fake": fake, "dmg": TURRET_DMG, "armour": 1.0})
	_tur_fx_t = 0.05
	if _tur_left == TURRET_BURST:
		_far_sound("cannon_jet", from, -8.0)

@rpc("authority", "unreliable")
func _turret_fx(from: Vector3, dir: Vector3) -> void:
	turret_seen += 1
	_tur_dir = dir
	_tur_tracer(from, dir, true)

func _ufo_gone(i: int) -> void:
	var was: bool = swarm[i]["alive"]
	super._ufo_gone(i)
	if was and i == _tur_target:
		turret_kills += 1

# ---- outcome ------------------------------------------------------------------------------
func _end(o: String) -> void:
	super._end(o)
	match o:
		"repelled":
			_say("BLOKÁDA PROLOMENA. Pelikán míří dolů k Marsu.", 6.0)
		"escaped":
			_say("UFO se stáhla. Pelikán míří dolů k Marsu.", 6.0)
		"transport_down":
			_say("PELIKÁN TĚŽCE ZASAŽEN! Pilot otáčí zpátky k Zemi - výsadek se odkládá.", 6.0)
	print("[SPACE] outcome=%s tr_hp=%.0f turret_shots=%d turret_kills=%d" % [o, tr_hp, turret_shots, turret_kills])

func _finish() -> void:
	if _finished:
		return
	_finished = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var ok := outcome != "transport_down"
	if net and not multiplayer.is_server():
		if not ok and not Net.scene_ordered():
			Net.mission_params = {}
			get_tree().change_scene_to_file("res://scenes/Main.tscn")
		return            # (the host starts the landing: Net._start takes us down)
	var mars_id := int(params.get("mars_id", -1))
	Net.mission_params = {}
	Campaign.spend_plasma(plasma_total())
	Net.last_result = Campaign.space_done(outcome, lost_jets)
	if Game.autotest() == "spacego":
		print("RESULT spacego %s retry %d" % [outcome, ceili(Campaign.mars_retry_hours())])
		Game.get_tree().create_timer(4.0).timeout.connect(func():
			print("RESULT spacego scene %s type %s biome %s" % [Game.get_tree().current_scene.name, String(Net.mission_params.get("type", "")), String(Net.mission_params.get("biome", ""))])
			Game.get_tree().quit())
	if ok:
		var m := {}
		for mm in Campaign.data.get("missions", []):
			if int(mm.get("id", -2)) == mars_id:
				m = mm
		if not m.is_empty():
			Campaign.save()
			if not Net.is_online():
				Net.play_solo()
			if Net.start_mission(Campaign.mission_params(m)):
				return
	Game.load_scene("res://scenes/Geoscape.tscn")

## A client after the fight: the host's landing should take him down; if it never comes, back to the lobby.
func _client_wait(delta: float) -> void:
	_wait_t += delta
	if _wait_t > 30.0 and not Net.scene_ordered():
		set_physics_process(false)
		Net.mission_params = {}
		get_tree().change_scene_to_file("res://scenes/Main.tscn")

# ---- test ------------------------------------------------------------------------------------------
var _snap_i := 0
var _said_c := false
func _process(_d: float) -> void:
	if not Game.autotest() in ["space", "spacehost", "spaceclient", "spacego"]:
		return
	var pics := DisplayServer.get_name() != "headless"
	if pics and _snap_i < 3 and t > [2.0, 12.0, 30.0][_snap_i]:
		get_viewport().get_texture().get_image().save_png("user://space_%d.png" % _snap_i)
		_snap_i += 1
	var go := Game.cmd_arg("spacego", "") == "1"
	if outcome != "" and end_t > 1.5 and not go and Game.autotest() != "spacego":
		print("RESULT space %s outcome %s tr_hp %d alive %d turret_shots %d turret_seen %d t %d" % [Game.autotest(), outcome, int(tr_hp), _alive().size(), turret_shots, turret_seen, int(t)])
		if pics: get_viewport().get_texture().get_image().save_png("user://space_end.png")
		get_tree().quit()
		return
	if pics and Game.cmd_arg("turretshot", "") == "1" and _snap_i == 1 and t > 6.0:
		_snap_i = 2
		# a look at the turret on the Pelikán's back
		var c2 := Camera3D.new()
		add_child(c2)
		c2.global_position = tr_node.global_transform * Vector3(7.0, 5.5, 9.0)
		c2.look_at(turret.global_position, Vector3.UP)
		c2.make_current()
		await get_tree().process_frame
		await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("user://space_turret.png")
		c2.queue_free()
		cam.make_current()
	if Game.cmd_arg("spacelose", "") == "1" and outcome == "" and (multiplayer.is_server() or not net):
		tr_hp = minf(tr_hp, 1.0) - 0.01
	if Game.autotest() == "spaceclient" and outcome == "" and not _said_c and t > 1.0:
		_said_c = true
		print("RESULT spaceclient swarm %d pelikan %s turret %s" % [swarm.size(), tr_kind, turret != null])
	if down or flying_transport or ufo == null:
		return
	var to := ufo.global_position - jet.global_position
	var lp: Vector3 = jet.global_transform.basis.inverse() * to
	aim = Vector2(clamp(lp.x / 60.0, -1, 1), clamp(lp.y / 60.0, -1, 1))
	_mouse = Vector2.ZERO
	var line := (-jet.global_transform.basis.z).angle_to(to) < deg_to_rad(4)
	if line and to.length() < 600: Input.action_press("fire")
	else: Input.action_release("fire")
	if heavy == "missiles":
		if lock >= 1.0 and missiles > 0: Input.action_press("aim")
		else: Input.action_release("aim")
	elif line and to.length() < 900: Input.action_press("aim")
	else: Input.action_release("aim")
