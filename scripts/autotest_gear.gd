extends RefCounted
## gearwear (2026-12-10, Ari: „Ty první tři zní parádně“): the soldier's gear by the ground, a hot and
## sooty barrel, drops and mist on the eyes' view.
## --autotest=gearwear --mtype=crash --biome=forest|farm [--terrain=snow|desert] [--weather=rain|storm|snow]
##   --day=1 --seed=3 [--tag=x] [--oldgear=1] [--oldgun=1]
## 1) walks and crouches 14 s, lies 4 s on the ground of the map; prints what stuck (snow, dust, mud,
##    shine of wet mud, rain in the cloth) and that the transport's copy is the same;
## 2) fires 40 rifle shots in 4 s: heat, soot, the overlay on the gun in the eyes and in the hands; 25 s
##    later the heat is down;
## 3) out in the weather looking up: drops on the view; mist after coming in from the cold.
## With a window: gear_<tag>_legs.png, gear_<tag>_gun_hot.png, gear_<tag>_gun_cold.png, gear_<tag>_visor.png.
## RESULT gearwear snow S dust D low L slick K soak W copy B | heat H soot S overlay_fp N overlay_tp N cooled C |
##   drops N fog F frame_ms X
static func run(at: Node, p: Node) -> void:
	if p == null or at.step > 0:
		return
	at._skip_brief()
	var m: Node = at.m()
	if not m.go:
		return
	at.step = 1
	p.hp = 1.0e6
	for a in m.aliens():
		a.set_physics_process(false)
		a.global_position = Vector3(0, -80, 0)
	var tag := Game.cmd_arg("tag", "new")
	for f in 20:
		await at.get_tree().process_frame
	at._skip_brief()
	m.hud.inventory_open = false
	var ud: Node = p.get_node_or_null("UniformDirt")
	# 1) the ground: an open spot near the landing
	var start: Vector3 = m.free_spot(m.map["evac"] + Vector3(8, 0.3, -8))
	p.global_position = start
	var kinds := {}
	var t := 0.0
	while t < 18.0:
		await at.get_tree().physics_frame
		var d: float = at.get_physics_process_delta_time()
		t += d
		p.crouching = t > 8.0 and t < 14.0
		p.prone = t >= 14.0
		if t < 14.0:
			var dir := Vector3(sin(t * 0.4), 0, cos(t * 0.4))
			p.global_position += dir * (2.0 if not p.crouching else 0.9) * d
		if ud:
			kinds[String(ud.get("_kind"))] = true
	p.prone = false
	p.crouching = false
	var copy_ok := false
	if ud:
		var copy: Node3D = m._body_copy(p)
		if copy:
			for mi in copy.find_children("*", "MeshInstance3D", true, false):
				if mi.material_overlay is ShaderMaterial and mi.material_overlay.get_shader_parameter("snow") is Vector2:
					var sv: Vector2 = mi.material_overlay.get_shader_parameter("snow")
					var dv: Vector2 = mi.material_overlay.get_shader_parameter("dust")
					copy_ok = absf(sv.x - float(ud.snow_low)) < 0.001 and absf(dv.x - float(ud.dust_low)) < 0.001
					break
			copy.free()
	if DisplayServer.get_name() != "headless":
		var cam := Camera3D.new()
		m.add_child(cam)
		cam.fov = 40.0
		var f: Vector3 = -p.global_transform.basis.z
		cam.global_position = p.global_position + f * 2.0 + f.cross(Vector3.UP) * 0.7 + Vector3(0, 0.9, 0)
		cam.look_at(p.global_position + Vector3(0, 0.6, 0), Vector3.UP)
		cam.current = true
		p.body.visible = true
		m.hud.visible = false
		await at.get_tree().create_timer(0.4).timeout
		_shot(at, "gear_%s_legs" % tag)
		cam.current = false
		p.cam.current = true
		cam.queue_free()
		m.hud.visible = true
	var line1 := "snow %.2f/%.2f dust %.2f/%.2f low %.2f dirt %.2f slick %.2f soak %.2f kinds %s copy %s" % [
		float(ud.snow_low) if ud else 0.0, float(ud.snow_all) if ud else 0.0, float(ud.dust_low) if ud else 0.0,
		float(ud.dust_all) if ud else 0.0, float(ud.low) if ud else 0.0, float(ud.dirt) if ud else 0.0,
		float(ud.slick) if ud else 0.0, float(ud.soak) if ud else 0.0, ",".join(kinds.keys()), copy_ok]
	at.out("[GEAR] " + line1)
	# 2) the barrel
	var gw: Node = p.get_node_or_null("GunWear")
	p.pitch = 0.0
	for f in 10:
		await at.get_tree().process_frame
	var t0 := Time.get_ticks_usec()
	var frames := 0
	for i in 40:
		var from: Vector3 = p.cam.global_position
		var to: Vector3 = from - p.cam.global_basis.z * 30.0
		p._pl_shot_fx(from, to, "rifle")
		await at.get_tree().create_timer(0.1).timeout
		frames += 1
	var fire_ms := (Time.get_ticks_usec() - t0) / 1000.0 / maxf(1.0, frames)
	var id := String(p.held)
	var heat := float(gw.heat.get(id, 0.0)) if gw else 0.0
	var soot := float(gw.soot.get(id, 0.0)) if gw else 0.0
	var ov_fp := 0
	var ov_tp := 0
	var wm: Node = p.gun.get_node_or_null("Weapon") if p.gun else null
	if wm:
		for mi in wm.find_children("*", "MeshInstance3D", true, false):
			if mi.material_overlay is ShaderMaterial and (mi.material_overlay as ShaderMaterial).shader == GunWear.SHADER:
				ov_fp += 1
	if p.body_gun and p.body_gun.get_child_count() > 0:
		for mi in p.body_gun.get_child(0).find_children("*", "MeshInstance3D", true, false):
			if mi.material_overlay is ShaderMaterial and (mi.material_overlay as ShaderMaterial).shader == GunWear.SHADER:
				ov_tp += 1
	await at.get_tree().create_timer(0.5).timeout
	_shot(at, "gear_%s_gun_hot" % tag)
	await at.get_tree().create_timer(25.0).timeout
	var cooled := float(gw.heat.get(id, 0.0)) if gw else 0.0
	_shot(at, "gear_%s_gun_cold" % tag)
	at.out("[GEAR] gun %s heat %.2f soot %.2f overlay_fp %d overlay_tp %d cooled %.2f shot_ms %.1f" % [id, heat, soot, ov_fp, ov_tp, cooled, fire_ms])
	# 3) the view
	var gfx: Node = m.get("gfx")
	var drops := 0
	var fog := 0.0
	if gfx and gfx.has_method("visor_state"):
		p.pitch = 0.6
		m.under_roof = false
		await at.get_tree().create_timer(5.0).timeout
		drops = int(gfx.visor_state()["drops"])
		_shot(at, "gear_%s_visor" % tag)
		m.wx.lens_fog = 0.8
		await at.get_tree().create_timer(0.3).timeout
		fog = float(gfx.visor_state()["fog"])
		_shot(at, "gear_%s_mist" % tag)
	# frame time with everything on
	var ft := 0.0
	for f in 60:
		var a := Time.get_ticks_usec()
		await at.get_tree().process_frame
		ft += (Time.get_ticks_usec() - a) / 1000.0
	at.out("RESULT gearwear %s | heat %.2f soot %.2f overlay_fp %d overlay_tp %d cooled %.2f | drops %d fog %.2f frame_ms %.1f" % [
		line1, heat, soot, ov_fp, ov_tp, cooled, drops, fog, ft / 60.0])
	at.get_tree().quit()

static func _shot(at: Node, name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var img: Image = at.get_viewport().get_texture().get_image()
	if img != null:
		img.save_png("user://%s.png" % name)
