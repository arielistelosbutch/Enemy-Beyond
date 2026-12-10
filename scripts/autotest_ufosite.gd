extends RefCounted
## ufosite (2026-12-09, okolí UFO): --autotest=ufosite --mtype=crash|landed [--ufo=<loď>] [--tag=x] [--oldufo=1]
## Vypíše, co kolem lodi je (ožehnutí, brázda, valy, kouř, jiskry, prach), změří čas snímku
## s výhledem na loď a s oknem uloží snímky ufosite_<tag>_<n>.png (zdáli, brázda, zblízka).
## RESULT ufosite <loď> <typ> decals N banks N smoke N sparks N motes N clods N frame_ms X
static func site(at: Node, p: Node) -> void:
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
	var c: Vector3 = m.map.get("ufo", Vector3.ZERO)
	var kind := String(m.map.get("ufo_kind", "?"))
	var cnt := {"decals": 0, "banks": 0, "smoke": 0, "sparks": 0, "motes": 0, "clods": 0}
	var s: Node = m.find_child("UfoSite", true, false)
	if s != null:
		for n in s.get_parent().get_children():
			var nm := String(n.name)
			if n is Decal: cnt["decals"] += 1
			elif nm.contains("UfoBankBody"): pass
			elif nm.contains("UfoBank"): cnt["banks"] += 1
			elif nm.contains("UfoSmoke"): cnt["smoke"] += 1
			elif nm.contains("UfoSparks"): cnt["sparks"] += 1
			elif nm.contains("UfoMotes"): cnt["motes"] += 1
			elif nm.contains("UfoClods"): cnt["clods"] += 1
	# what still stands in the crash furrow (should be nothing green)
	var left := []
	if Game.cmd_arg("mtype", "") == "crash":
		var fr: float = m.map.get("ufo_r", 5.0) * 0.85 + 1.4
		var mroot: Node3D = m.find_child("Nav", true, false) as Node3D
		if mroot != null:
			for n in mroot.get_children():
				if not (n is Node3D) or String(n.name).begins_with("Ufo") or n is Light3D \
						or n is MultiMeshInstance3D or n is Decal or n is GPUParticles3D or n is CPUParticles3D:
					continue
				var q: Vector3 = (n as Node3D).position - c
				if q.z < 0.5 or q.z > 21.0 or absf(q.x) > fr or (n as Node3D).position.y > 1.5:
					continue
				if n == m.map.get("ufo_node"):
					continue
				var info2 := ""
				for mi in n.find_children("*", "MeshInstance3D", true, false):
					var am: AABB = (mi as MeshInstance3D).get_aabb()
					var mt: Material = (mi as MeshInstance3D).material_override
					if mt == null and (mi as MeshInstance3D).mesh != null and (mi as MeshInstance3D).mesh.get_surface_count() > 0:
						mt = (mi as MeshInstance3D).mesh.surface_get_material(0)
					info2 = "%s/%s/%.1fx%.1fx%.1f" % [mi.name, mt.resource_name if mt != null else "-", am.size.x, am.size.y, am.size.z]
					break
				left.append("%s@%.1f,%.1f[%s]" % [n.name, q.x, q.z, info2])
	at.out("[UFOSITE] furrow %s left %d %s" % [str(m.map.get("furrow_cleared", [])), left.size(), " ".join(left.slice(0, 12))])
	var r: float = {"scout": 5.0, "raider": 7.0, "harvester": 10.0}.get(kind, 26.0)
	var tag := Game.cmd_arg("tag", "")
	var win := DisplayServer.get_name() != "headless"
	var cam := Camera3D.new()
	m.add_child(cam)
	cam.fov = 62.0
	m.hud.visible = false
	p.set_physics_process(false)
	p.global_position += Vector3(0, -60, 0)
	var views := [
		[c + Vector3(r + 14.0, 20.0, r + 26.0), c + Vector3(0, 0.0, 7.0)],
		[c + Vector3(-1.5, 6.0, r + 24.0), c + Vector3(0, 0.5, r * 0.5)],
		[c + Vector3(r * 0.7 + 5.0, 1.7, -r * 0.3 - 4.0), c + Vector3(0, 1.4, 0)],
		[c + Vector3(-r - 45.0, 4.0, r + 40.0), c + Vector3(0, 6.0, 0)],
	]
	var ms := 0.0
	var frames := 0
	for i in views.size():
		cam.global_position = views[i][0]
		cam.look_at(views[i][1], Vector3.UP)
		cam.make_current()
		for f in 12:
			await at.get_tree().process_frame
		var t0 := Time.get_ticks_usec()
		for f in 20:
			await at.get_tree().process_frame
		ms += (Time.get_ticks_usec() - t0) / 1000.0
		frames += 20
		if win:
			at._snap("ufosite_%s_%d" % [tag if tag != "" else kind, i])
	at.out("RESULT ufosite %s %s decals %d banks %d smoke %d sparks %d motes %d clods %d frame_ms %.1f" % [
		kind, m.map.get("terrain", ""), cnt["decals"], cnt["banks"], cnt["smoke"], cnt["sparks"], cnt["motes"], cnt["clods"], ms / maxi(frames, 1)])
	at.get_tree().quit()
