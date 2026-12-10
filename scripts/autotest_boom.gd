extends RefCounted
## blastshot (2026-12-09, Ari: „větší výbuch třeba pro ty majáky“): snímky výbuchů v čase.
##   --autotest=blastshot --mtype=crash --biome=farm --day=1 --seed=3 [--tag=old|new] [--hour=23]
##   Voják stojí 16 m od místa, postupně: malý výbuch (Claymore, malá raketa), velký (granát, raketa,
##   auto), maják (náložka sabotáže). Snímky user://boom_<tag>_<druh>_<n>.png v časech TIMES.
##   RESULT blastshot kinds 3 nodes_after N (uzly efektů, které po 8 s zůstaly = má být 0)
const TIMES := [0.06, 0.2, 0.45, 0.9, 1.8, 3.5]

static func run(at: Node, p: Node) -> void:
	if p == null: return
	at._skip_brief()
	if at.step > 0 or not at.m().started(): return
	at.step = 1
	var m: Node = at.m()
	p.hp = 1.0e6
	for a in m.aliens():
		a.set_physics_process(false)
		a.visible = false
		a.global_position += Vector3(0, -200, 0)
	var tag := Game.cmd_arg("tag", "new")
	Game.hud_hidden = true
	# an open spot under the sky, away from the transport: the soldier stands there, the blast 16 m off
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var home: Vector3 = p.global_position
	var c := home
	var spot := home
	for k in 400:
		var t := home + Vector3(rng.randf_range(-60, 60), 0, rng.randf_range(-60, 60))
		if t.distance_to(home) < 14.0:
			continue
		var g := space.intersect_ray(PhysicsRayQueryParameters3D.create(t + Vector3(0, 40, 0), t + Vector3(0, -10, 0), Game.WORLD))
		if g.is_empty() or (g["normal"] as Vector3).y < 0.9:
			continue
		var cg: Vector3 = g["position"]
		if cg.y > home.y + 1.5 or cg.y < home.y - 1.5:
			continue
		var dir := Vector3(0, 0, -1).rotated(Vector3.UP, rng.randf() * TAU)
		var s2 := cg + dir * 12.0
		var q := PhysicsRayQueryParameters3D.create(cg + Vector3(0, 1.5, 0), s2 + Vector3(0, 1.5, 0), Game.WORLD)
		if not space.intersect_ray(q).is_empty():
			continue
		var g2 := space.intersect_ray(PhysicsRayQueryParameters3D.create(s2 + Vector3(0, 40, 0), s2 + Vector3(0, -10, 0), Game.WORLD))
		if g2.is_empty() or (g2["normal"] as Vector3).y < 0.9:
			continue
		c = cg
		spot = g2["position"]
		break
	p.global_position = c + Vector3(0, 0.1, 0)
	await at.get_tree().create_timer(3.0).timeout
	var n0 := m.get_child_count()
	for kind in ["small", "big", "beacon"]:
		p.velocity = Vector3.ZERO
		at._aim_at(p, spot + Vector3(0, 3.2, 0))
		await at.get_tree().create_timer(1.0).timeout
		var prev := 0.0
		match kind:
			"small": m._boom(spot + Vector3(0, 0.2, 0), false)
			"big": m._boom(spot + Vector3(0, 0.5, 0), true)
			"beacon":
				if m.has_method("_beacon_fx"):
					m._beacon_fx(spot + Vector3(0, 0.8, 0))
				else:
					m._boom(spot + Vector3(0, 0.8, 0), true)
		for i in TIMES.size():
			await at.get_tree().create_timer(TIMES[i] - prev).timeout
			prev = TIMES[i]
			if DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				at._snap("boom_%s_%s_%d" % [tag, kind, i])
		await at.get_tree().create_timer(5.0).timeout
	await at.get_tree().create_timer(12.0).timeout      # (sloup kouře majáku žije ~14 s)
	var left := 0
	for ch in m.get_children():
		if ch is GPUParticles3D or ch is CPUParticles3D or (ch is OmniLight3D and String(ch.name) != "Lamp") or (ch is MeshInstance3D and String(ch.name).begins_with("Blast")):
			left += 1
			at.out("[LEFT] %s %s" % [ch.name, ch.get_class()])
	at.out("RESULT blastshot kinds 3 children %d -> %d fx_left %d" % [n0, m.get_child_count(), left])
	at.get_tree().quit()

## burnshot: --autotest=burnshot --mtype=terror --biome=town --day=1 --seed=3 [--tag=new]
##   Propálená místa: voják stojí 4 m od zdi domu, do zdi a do země dopadne laser, plazma, kanón.
##   Snímky user://burn_<tag>_<n>.png (hned, po 1 s, po 4 s). RESULT burnshot marks N (kolik obtisků).
static func burns(at: Node, p: Node) -> void:
	if p == null: return
	at._skip_brief()
	if at.step > 0 or not at.m().started(): return
	at.step = 1
	var m: Node = at.m()
	p.hp = 1.0e6
	Game.hud_hidden = true
	for a in m.aliens():
		a.set_physics_process(false)
		a.visible = false
		a.global_position += Vector3(0, -200, 0)
	await at.get_tree().create_timer(3.0).timeout
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var home: Vector3 = p.global_position
	var c := home
	var wall := Vector3.ZERO
	var nrm := Vector3.ZERO
	for k in 600:
		var t := home + Vector3(rng.randf_range(-70, 70), 0, rng.randf_range(-70, 70))
		var g := space.intersect_ray(PhysicsRayQueryParameters3D.create(t + Vector3(0, 30, 0), t + Vector3(0, -10, 0), Game.WORLD))
		if g.is_empty() or (g["normal"] as Vector3).y < 0.9 or absf((g["position"] as Vector3).y - home.y) > 1.0:
			continue
		var cg: Vector3 = g["position"]
		var dir := Vector3(0, 0, -1).rotated(Vector3.UP, rng.randf() * TAU)
		var h := space.intersect_ray(PhysicsRayQueryParameters3D.create(cg + Vector3(0, 1.4, 0), cg + Vector3(0, 1.4, 0) + dir * 6.0, Game.WORLD))
		if h.is_empty() or not (h["collider"] is StaticBody3D) or absf((h["normal"] as Vector3).y) > 0.2:
			continue
		if (h["position"] as Vector3).distance_to(cg + Vector3(0, 1.4, 0)) < 3.5:
			continue
		c = cg
		wall = h["position"]
		nrm = h["normal"]
		break
	if wall == Vector3.ZERO:
		at.out("RESULT burnshot no wall")
		at.get_tree().quit()
		return
	p.global_position = c + Vector3(0, 0.1, 0)
	at._aim_at(p, wall + Vector3(0, -0.6, 0))
	await at.get_tree().create_timer(1.0).timeout
	var eye: Vector3 = c + Vector3(0, 1.6, 0)
	var side := nrm.cross(Vector3.UP).normalized()
	var shots := [["laser", side * -0.9 + Vector3(0, 0.3, 0)], ["laser", side * -0.6 + Vector3(0, -0.1, 0)], ["laser", side * -0.75 + Vector3(0, 0.6, 0)],
		["plasma", Vector3(0, 0.25, 0)], ["plasma", side * 0.25 + Vector3(0, -0.3, 0)],
		["cannon", side * 0.95 + Vector3(0, 0.1, 0)], ["lcannon", side * -0.2 + Vector3(0, -0.9, 0)]]
	for s in shots:
		var tgt: Vector3 = wall + s[1]
		BlastFx.burn(m, eye, tgt + (tgt - eye).normalized() * 0.05, s[0])
	# the ground between the soldier and the wall
	var gp: Vector3 = c.lerp(Vector3(wall.x, c.y, wall.z), 0.55)
	BlastFx.burn(m, eye, gp + side * 0.6, "plasma")
	BlastFx.burn(m, eye, gp - side * 0.4, "laser")
	var tag := Game.cmd_arg("tag", "new")
	var prev := 0.0
	for tm in [0.1, 1.0, 4.0]:
		await at.get_tree().create_timer(tm - prev).timeout
		prev = tm
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			at._snap("burn_%s_%d" % [tag, int(tm * 10)])
	at.out("RESULT burnshot marks %d" % m.get_meta("burn_marks", []).size())
	at.get_tree().quit()

## casingshot: --autotest=casingshot --mtype=crash --biome=farm --day=1 --seed=3 [--tag=new]
##   Nábojnice: voják vystřelí z pušky, pistole, odstřelovačky, brokovnice, kanónu a kulometu, kamera
##   z boku. Snímky user://casing_<tag>_<zbraň>_<fly|rest>.png. Nakonec 600 ran z kulometu naráz
##   a změří čas kroku. RESULT casingshot shown N flying_after M ms_per_frame X
static func casings(at: Node, p: Node) -> void:
	if p == null: return
	at._skip_brief()
	if at.step > 0 or not at.m().started(): return
	at.step = 1
	var m: Node = at.m()
	p.hp = 1.0e6
	Game.hud_hidden = true
	for a in m.aliens():
		a.set_physics_process(false)
		a.visible = false
		a.global_position += Vector3(0, -200, 0)
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var home: Vector3 = p.global_position
	for k in 400:
		var t := home + Vector3(rng.randf_range(-50, 50), 0, rng.randf_range(-50, 50))
		if t.distance_to(home) < 14.0:
			continue
		var g := space.intersect_ray(PhysicsRayQueryParameters3D.create(t + Vector3(0, 40, 0), t + Vector3(0, -10, 0), Game.WORLD))
		if g.is_empty() or (g["normal"] as Vector3).y < 0.95 or absf((g["position"] as Vector3).y - home.y) > 1.5:
			continue
		var cg: Vector3 = g["position"]
		var clear := true
		for d in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
			if not space.intersect_ray(PhysicsRayQueryParameters3D.create(cg + Vector3(0, 1.4, 0), cg + Vector3(0, 1.4, 0) + d * 4.0, Game.WORLD)).is_empty():
				clear = false
		if clear:
			p.global_position = cg + Vector3(0, 0.1, 0)
			break
	await at.get_tree().create_timer(3.0).timeout
	var tag := Game.cmd_arg("tag", "new")
	var fwd: Vector3 = -p.global_transform.basis.z
	fwd.y = 0
	fwd = fwd.normalized()
	var right := fwd.cross(Vector3.UP).normalized()
	var cam := Camera3D.new()
	m.add_child(cam)
	cam.fov = 50
	for gun in ["rifle", "pistol", "sniper", "shotgun", "autocannon", "minigun"]:
		var eye: Vector3 = p.global_position + Vector3(0, 1.45, 0)
		var muzzle: Vector3 = eye + fwd * (0.75 if gun != "pistol" else 0.45) + right * 0.15 - Vector3(0, 0.15, 0)
		cam.global_position = muzzle + right * 0.9 + fwd * 1.3 + Vector3(0, 0.15, 0)
		cam.look_at(muzzle + right * 0.6 - fwd * 0.2 - Vector3(0, 0.25, 0), Vector3.UP)
		cam.current = true
		var n := 6 if gun == "minigun" else 1
		for i in n:
			p._pl_shot_fx(muzzle, muzzle + fwd * 40.0, gun)
			await at.get_tree().create_timer(0.05).timeout
		await at.get_tree().create_timer(0.12 + (0.4 if gun in ["shotgun", "sniper"] else 0.0)).timeout
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			at._snap("casing_%s_%s_fly" % [tag, gun])
		await at.get_tree().create_timer(1.6).timeout
		var lp: Vector3 = Casings.of(m).last
		cam.global_position = lp + fwd * 0.9 + right * 0.3 + Vector3(0, 0.7, 0)
		cam.look_at(lp, Vector3.UP)
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			at._snap("casing_%s_%s_rest" % [tag, gun])
	# z očí: dávka z pušky, pohled lehce doprava dolů
	cam.current = false
	p.cam.current = true
	at._aim_at(p, p.global_position + fwd * 6.0 + right * 2.5 - Vector3(0, 0.4, 0))
	await at.get_tree().create_timer(0.5).timeout
	for i in 5:
		var mz: Vector3 = p.cam.global_position + (-p.cam.global_transform.basis.z) * 0.7 + p.cam.global_transform.basis.x * 0.15 - p.cam.global_transform.basis.y * 0.15
		p._pl_shot_fx(mz, mz + (-p.cam.global_transform.basis.z) * 40.0, "rifle")
		await at.get_tree().create_timer(0.1).timeout
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		at._snap("casing_%s_fp" % tag)
	# load: 600 minigun rounds in 30 s worth, all at once
	var c := Casings.of(m)
	var t0 := Time.get_ticks_usec()
	var eye2: Vector3 = p.global_position + Vector3(0, 1.45, 0)
	for i in 600:
		Casings.eject(m, "minigun", eye2 + fwd * 0.8, eye2 + fwd * 40.0)
	var t_spawn := (Time.get_ticks_usec() - t0) / 1000.0
	var fr := 0
	var t1 := Time.get_ticks_usec()
	var worst := 0.0
	while c._fly.size() > 0 and fr < 200:
		var a := Time.get_ticks_usec()
		await at.get_tree().process_frame
		worst = maxf(worst, (Time.get_ticks_usec() - a) / 1000.0)
		fr += 1
	at.out("RESULT casingshot shown %d flying_after %d spawn300_ms %.2f frames %d avg_frame_ms %.2f" % [c.mm.visible_instance_count, c._fly.size(), t_spawn, fr, (Time.get_ticks_usec() - t1) / 1000.0 / maxf(fr, 1)])
	at.get_tree().quit()
