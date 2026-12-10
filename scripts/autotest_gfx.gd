extends RefCounted
## (2026-12-09) gfxbench: co stojí obrazové efekty GfxFx. Voják stojí na jednom místě (nesmrtelný,
## vetřelci zastavení), kolem hoří ohně a dýmá kouř (--fires=N, --smoke=N), a test projde sady:
## vše vypnuto, každý efekt zvlášť, vše zapnuté. Pro každou sadu: snímek (průměr, 99 %), čas GPU
## a CPU na kreslení, draw cally. --spot=ufo|lz|inside (kam se postaví), --look=ufo|fire|out,
## --gfxsets=base,vol,... (vlastní sady), --snap=<cesta> (snímek každé sady), --frames=N (měření).
##   godot --path . -- --autotest=gfxbench --mtype=crash --biome=farm --weather=rain --hour=23 --seed=3
static var _sets := []
static var _i := -1
static var _n := 0
static var _acc := []
static var _dts := []
static var _last_us := 0
static var _res := []
static var _yaw := 0.0
static var _spot := Vector3.ZERO

static func _frames() -> int:
	return int(Game.cmd_arg("frames", "40"))

static func run(at: Node, p: Node) -> void:
	if p == null:
		return
	at._skip_brief()
	p.hp = 1.0e6
	var now := Time.get_ticks_usec()
	var dt := float(now - _last_us) / 1000.0 if _last_us > 0 else 0.0
	_last_us = now
	if at.t < 4.0:
		return
	var m: Node = at.m()
	var gfx = m.get("gfx")
	if gfx == null:
		at.out("RESULT gfxbench FAIL no GfxFx")
		at.get_tree().quit()
		return
	if _sets.is_empty():
		_setup(at, m, p)
		var arg := Game.cmd_arg("gfxsets", "")
		if arg != "":
			for s in arg.split(",", false):
				_sets.append(s)
		else:
			_sets = ["base", "vol", "wet", "gi", "haze", "wind", "film", "mid", "all"]
		RenderingServer.viewport_set_measure_render_time(at.get_viewport().get_viewport_rid(), true)
		at.out("[GFX] %s | %s %s %s | fires %d smokes %d | env vfog %s ssr %s ssao %s ssil %s | renderer %s" % [
			_where(m), m.mtype(), m.weather, m.phase(), m.fires.size(), m.smokes.size(),
			m.env.volumetric_fog_enabled, m.env.ssr_enabled, m.env.ssao_enabled, m.env.ssil_enabled,
			RenderingServer.get_current_rendering_method()])
		_i = -1
	if _n <= 0:
		if _i >= 0:
			_report(at, m)
		_i += 1
		if _i >= _sets.size():
			_summary(at)
			at.get_tree().quit()
			return
		_apply(gfx, String(_sets[_i]))
		_keep_alive(m)
		_n = 25 + _frames()
		_acc = [0.0, 0.0, 0.0, 0, 0]
		_dts = []
		return
	# a slow look around so the numbers are not from one frozen picture
	p.global_position = _spot
	p.velocity = Vector3.ZERO
	p.rotation.y = _yaw + 0.25 * sin(float(_n) * 0.08)
	_n -= 1
	if _n < _frames():
		var vp: RID = at.get_viewport().get_viewport_rid()
		_dts.append(dt)
		_acc[0] += dt
		_acc[1] += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		_acc[2] += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
		_acc[3] += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		_acc[4] += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	if _n == 1 and Game.cmd_arg("snap", "") != "" and DisplayServer.get_name() != "headless":
		at.get_viewport().get_texture().get_image().save_png(Game.cmd_arg("snap", "") + "_%s.png" % _sets[_i])

static func _apply(gfx: Node, s: String) -> void:
	var want := {}
	for f in GfxFx.ALL:
		match s:
			"base": want[f] = false
			"all": want[f] = true
			"mid": want[f] = f != "gi"
			_: want[f] = f == s
	for f in GfxFx.ALL:
		gfx.set_on(f, want[f])

static func _setup(at: Node, m: Node, p: Node) -> void:
	for a in m.aliens():
		a.process_mode = Node.PROCESS_MODE_DISABLED
	var info: Dictionary = m.map
	var ufo: Vector3 = info.get("ufo", Vector3.ZERO)
	var spot := String(Game.cmd_arg("spot", "lz"))
	_spot = p.global_position
	if spot == "ufo" and info.has("ufo"):
		var dir: Vector3 = (_spot - ufo)
		dir.y = 0
		_spot = ufo + dir.normalized() * 16.0
	elif spot == "inside":
		var vs: Array = info.get("vip_spots", [])
		if not vs.is_empty():
			_spot = vs[0]
	var lamp_at := Vector3.INF
	if spot == "lamp":
		# a street lamp 30-ish m from the landing zone, stand 9 m off it
		var best := INF
		for l in info.get("elec_lights", []):
			if not is_instance_valid(l):
				continue
			var lp: Vector3 = (l as Node3D).global_position
			var dd := absf(lp.distance_to(_spot) - 30.0)
			if lp.y < 6.0 and dd < best:
				best = dd
				lamp_at = lp
		if lamp_at != Vector3.INF:
			var away := _spot - lamp_at
			away.y = 0
			_spot = lamp_at + (away.normalized() if away.length() > 0.1 else Vector3(1, 0, 0)) * 9.0
	var hit: Dictionary = m.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(_spot + Vector3(0, 2.5 if spot == "inside" else 40.0, 0), _spot - Vector3(0, 10, 0), 1))
	if hit:
		_spot = hit["position"] + Vector3(0, 0.2, 0)
	p.global_position = _spot
	var look := String(Game.cmd_arg("look", "ufo"))
	var tgt: Vector3 = ufo if info.has("ufo") and look == "ufo" else _spot + Vector3(0, 0, -10)
	if lamp_at != Vector3.INF:
		tgt = lamp_at
	# fires and smoke around (a burning farm)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var nf := int(Game.cmd_arg("fires", "6"))
	var fwd := (tgt - _spot)
	fwd.y = 0
	fwd = fwd.normalized() if fwd.length() > 0.1 else Vector3(0, 0, -1)
	for i in nf:
		var a := rng.randf_range(-0.7, 0.7)
		m.ignite(_spot + fwd.rotated(Vector3.UP, a) * rng.randf_range(7.0, 18.0), rng.randf_range(0.8, 1.6))
	for i in int(Game.cmd_arg("smoke", "2")):
		m.add_smoke(_spot + fwd.rotated(Vector3.UP, rng.randf_range(-0.5, 0.5)) * rng.randf_range(8.0, 14.0))
	if look == "fire" and not m.fires.is_empty():
		tgt = (m.fires.values()[0] as Dictionary)["pos"]
	if look == "far" or spot == "inside":
		# pick the view: outside the longest open line, inside a wall about 6 m off (a room, not a corner)
		var ss: PhysicsDirectSpaceState3D = m.get_world_3d().direct_space_state
		var eye := _spot + Vector3(0, 1.6, 0)
		var best := -INF
		for i in 24:
			var dir := Vector3(0, 0, -1).rotated(Vector3.UP, TAU * float(i) / 24.0)
			var q := PhysicsRayQueryParameters3D.create(eye, eye + dir * 40.0, 1)
			var h: Dictionary = ss.intersect_ray(q)
			var dist: float = eye.distance_to(h["position"]) if h else 40.0
			var score := -absf(dist - 6.0) if spot == "inside" else dist
			if score > best:
				best = score
				tgt = _spot + dir * 10.0
	if Game.cmd_arg("light", "1") == "0" and "light_on" in p:
		p.light_on = false
	var d := tgt - _spot
	_yaw = atan2(-d.x, -d.z)
	p.rotation.y = _yaw
	p.pitch = -0.12 if lamp_at != Vector3.INF else 0.05

static func _keep_alive(m: Node) -> void:
	for f in m.fires.values():
		f["until"] = maxf(float(f.get("until", 0.0)), m.t + 60.0)
	for sm in m.smokes:
		sm["until"] = maxf(float(sm.get("until", 0.0)), m.t + 40.0)

static func _where(m: Node) -> String:
	return "%s/%s" % [Net.mission_params.get("biome", Game.cmd_arg("biome", "?")), Game.cmd_arg("spot", "lz")]

static func _report(at: Node, m: Node) -> void:
	var n := float(maxi(_dts.size(), 1))
	var s := _dts.duplicate()
	s.sort()
	var p99: float = s[mini(s.size() - 1, int(s.size() * 0.99))] if not s.is_empty() else 0.0
	var r := [String(_sets[_i]), _acc[0] / n, p99, _acc[1] / n, _acc[2] / n, int(_acc[3] / n), int(_acc[4] / n)]
	_res.append(r)
	at.out("[GFX] %-5s snimek %6.1f ms  p99 %6.1f  GPU %6.2f ms  CPU kresl %5.2f ms  draw %5d  prim %7d" % r)

static func _summary(at: Node) -> void:
	var base: Array = _res[0] if not _res.is_empty() else []
	var line := "RESULT gfxbench"
	for r in _res:
		var dg: float = r[3] - (base[3] if not base.is_empty() else 0.0)
		line += " | %s %.1fms gpu%+.2f draw%+d" % [r[0], r[1], dg, r[5] - (base[5] if not base.is_empty() else 0)]
	at.out(line)
