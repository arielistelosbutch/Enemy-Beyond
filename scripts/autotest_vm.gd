extends RefCounted
## vmshot (2026-12-09, Ari: „zbraně prochází stěnou… a hráč vidí jen stín rukou, ať vidí stín vojáka“):
## --autotest=vmshot --mtype=terror --biome=town --day=1 --seed=3 [--tag=x] [--oldvm=1] [--oldself=1]
## Voják se postaví čelem ke zdi (0,2 m) a do rohu, změří, kolik pixelů zbraně z očí je vidět
## (snímek s a bez zbraně), pak venku zády ke slunci změří stín na zemi (s a bez vlastního těla)
## a čas snímku. S oknem uloží vm_<tag>_wall.png, vm_<tag>_shadow.png, vm_<tag>_shadow_up.png.
## RESULT vmshot zclip B self B gun_px N shadow_px N body_cast N fp_cast N frame_ms X
static func run(at: Node, p: Node) -> void:
	if p == null or at.step > 0:
		return
	at._skip_brief()
	var m: Node = at.m()
	if not m.go:
		return
	at.step = 1
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	p.hp = 1.0e6
	for a in m.aliens():
		a.set_physics_process(false)
		a.global_position = Vector3(0, -80, 0)
	for c in m.get_tree().get_nodes_in_group("civilians"):
		(c as Node3D).global_position = Vector3(0, -80, 0)
	var tag := Game.cmd_arg("tag", "new")
	var win := DisplayServer.get_name() != "headless"
	for f in 30:
		await at.get_tree().process_frame
	# casters
	var body_cast := 0
	for g in p.body.find_children("*", "GeometryInstance3D", true, false):
		var gi := g as GeometryInstance3D
		if gi.is_visible_in_tree() and gi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and not (gi is Label3D):
			body_cast += 1
	var fp_cast := 0
	var fp_clip := 0
	for h in [p.gun, p.gun_l]:
		for g in (h as Node).find_children("*", "GeometryInstance3D", true, false):
			var gi := g as GeometryInstance3D
			if gi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and gi.is_visible_in_tree():
				fp_cast += 1
			if gi is MeshInstance3D and (gi as MeshInstance3D).mesh:
				var mm := gi as MeshInstance3D
				var mat: Material = mm.material_override if mm.material_override else mm.get_active_material(0)
				if Game.cmd_arg("vmdbg", "") == "1":
					at.out("FP %s %s" % [mm.name, mat])
				if (mat is BaseMaterial3D and (mat as BaseMaterial3D).use_z_clip_scale) or (mat is ShaderMaterial and (mat as ShaderMaterial).get_shader_parameter("z_clip") is float and float((mat as ShaderMaterial).get_shader_parameter("z_clip")) < 1.0):
					fp_clip += 1
	# a wall: the nearest one around, in 16 directions from a few spots
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var best := {}
	var from0: Vector3 = p.global_position
	for tries in 40:
		var o := from0 + Vector3(rng.randf_range(-30, 30), 0, rng.randf_range(-30, 30)) if tries > 0 else from0
		var down := PhysicsRayQueryParameters3D.create(o + Vector3(0, 10, 0), o + Vector3(0, -5, 0), Game.WORLD)
		var g := space.intersect_ray(down)
		if g.is_empty() or g["position"].y > from0.y + 1.0:
			continue
		var base: Vector3 = g["position"] + Vector3(0, 1.4, 0)
		for k in 16:
			var d := Vector3(sin(k * TAU / 16), 0, cos(k * TAU / 16))
			var q := PhysicsRayQueryParameters3D.create(base, base + d * 4.0, Game.WORLD)
			var r := space.intersect_ray(q)
			if r.is_empty() or absf((r["normal"] as Vector3).y) > 0.2:
				continue
			var dist := base.distance_to(r["position"])
			if dist > 1.0 and (best.is_empty() or dist < best["d"]):
				best = {"d": dist, "at": r["position"], "n": r["normal"], "base": base}
		if not best.is_empty() and tries > 3:
			break
	var gun_px := -1
	if not best.is_empty():
		var n: Vector3 = best["n"]
		var stand: Vector3 = best["at"] + n * 0.35
		stand.y = (best["base"] as Vector3).y - 1.4 + 0.05
		p.global_position = stand
		p.velocity = Vector3.ZERO
		p.rotation.y = atan2(n.x, n.z)       # facing the wall (-z forward)
		p.pitch = -0.05
		for f in 25:
			await at.get_tree().process_frame
		if win:
			var with_gun := at.get_viewport().get_texture().get_image()
			with_gun.save_png("user://vm_%s_wall.png" % tag)
			p.gun.visible = false
			p.gun_l.visible = false
			for f in 3:
				await at.get_tree().process_frame
			var no_gun := at.get_viewport().get_texture().get_image()
			p.gun.visible = true
			p.gun_l.visible = true
			gun_px = _diff(with_gun, no_gun)
	# outside, back to the sun, looking at the ground ahead: the own shadow
	var sun: DirectionalLight3D = m.moon
	var shadow_px := -1
	var fms := 0.0
	if sun:
		# an open spot: nothing above, flat ground, nothing within 3 m around (the shadow lies free)
		var out_at := from0
		for tries in 80:
			var o := from0 + Vector3(rng.randf_range(-35, 35), 0, rng.randf_range(-35, 35))
			var g := space.intersect_ray(PhysicsRayQueryParameters3D.create(o + Vector3(0, 30, 0), o + Vector3(0, -8, 0), Game.WORLD))
			if g.is_empty() or (g["normal"] as Vector3).y < 0.97 or absf(g["position"].y - from0.y) > 1.5:
				continue
			var gp: Vector3 = g["position"]
			var clear := true
			for k in 8:
				var d := Vector3(sin(k * TAU / 8), 0, cos(k * TAU / 8))
				if not space.intersect_ray(PhysicsRayQueryParameters3D.create(gp + Vector3(0, 0.6, 0), gp + Vector3(0, 0.6, 0) + d * 3.5, Game.WORLD)).is_empty():
					clear = false
					break
			if clear:
				out_at = gp + Vector3(0, 0.05, 0)
				break
		p.global_position = out_at
		p.velocity = Vector3.ZERO
		var sd: Vector3 = -sun.global_transform.basis.z       # where the light goes
		p.rotation.y = atan2(-sd.x, -sd.z)
		p.pitch = -0.85
		for f in 30:
			await at.get_tree().process_frame
		var t0 := Time.get_ticks_usec()
		for f in 90:
			await at.get_tree().process_frame
		fms = (Time.get_ticks_usec() - t0) / 90000.0
		if win:
			var a := at.get_viewport().get_texture().get_image()
			a.save_png("user://vm_%s_shadow.png" % tag)
			var hid: bool = p.body.visible
			p.body.visible = false
			p.gun.visible = false
			p.gun_l.visible = false
			for f in 3:
				await at.get_tree().process_frame
			var b := at.get_viewport().get_texture().get_image()
			p.body.visible = hid
			p.gun.visible = true
			p.gun_l.visible = true
			shadow_px = _diff(a, b)
			p.pitch = -0.2
			for f in 10:
				await at.get_tree().process_frame
			at.get_viewport().get_texture().get_image().save_png("user://vm_%s_shadow_up.png" % tag)
	at.out("RESULT vmshot zclip %s self %s wall %.2f gun_px %d shadow_px %d body_cast %d fp_cast %d fp_clip %d frame_ms %.2f" % [
		str(p.zclip_on()), str(p._self_shadow), best.get("d", -1.0), gun_px, shadow_px, body_cast, fp_cast, fp_clip, fms])
	at.get_tree().quit()

## Pixels that differ noticeably between two shots.
static func _diff(a: Image, b: Image) -> int:
	var n := 0
	for y in range(0, a.get_height(), 2):
		for x in range(0, a.get_width(), 2):
			var ca := a.get_pixel(x, y)
			var cb := b.get_pixel(x, y)
			if absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b) > 0.08:
				n += 1
	return n * 4
