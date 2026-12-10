extends RefCounted
## snowshot (2026-12-09, Ari: „navátý sníh na budovy, záhony prázdné, když je sníh“):
## --autotest=snowshot --mtype=terror --biome=town --terrain=snow --day=1 --seed=3 [--tag=x] [--oldsnow=1]
## Vypíše, kolik je čepic na střechách, závějí, sněhu na parapetech, rampouchů a jestli jsou záhony
## prázdné; změří čas snímku s výhledem na dům a s oknem uloží snimky snow_<tag>_<n>.png
## (dům zepředu, střecha zblízka, okno, pata zdi, zahrada, ulice zdáli).
## RESULT snowshot terrain T caps N drifts N sills N icicles N veg N frame_ms X build_ms Y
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
	for c in m.get_tree().get_nodes_in_group("civilians"):
		(c as Node3D).global_position = Vector3(0, -80, 0)
	for f in 30:
		await at.get_tree().process_frame
	var mroot: Node3D = m.find_child("Nav", true, false) as Node3D
	var sc: Node = m.get("snow")
	var cnt := {"caps": 0, "drifts": 0, "sills": 0, "icicles": 0}
	if sc != null:
		cnt = sc.stats()
	# the gardens: green lumps left in the beds?
	var veg := 0
	var gardens := []
	var cells: Array = m.map.get("cells", [])
	for x in cells.size():
		for z in (cells[x] as Array).size():
			if cells[x][z] == "garden":
				gardens.append(Vector3(x * 12.0, 0, z * 12.0))
	for n in mroot.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh is SphereMesh and mi.visible:
			var mt := mi.material_override
			if mt is ShaderMaterial and not (mt as ShaderMaterial).get_shader_parameter("use_tex"):
				var cv: Variant = (mt as ShaderMaterial).get_shader_parameter("albedo")
				if not (cv is Color):
					continue      # (0.72.11: a shader without a plain colour - smoke, glass)
				var col: Color = cv
				if col.g > col.r * 1.3 and col.g > col.b * 1.5:
					veg += 1
	# a house roof to look at
	var roof: Node3D = null
	var best := INF
	var mid := Vector3(float(m.map.get("size", 84.0)) / 2.0, 0, float(m.map.get("size", 84.0)) / 2.0)
	for n in mroot.get_children():
		if n is Node3D and String((n as Node3D).get_meta("prop", "")) == "house_roof":
			var d := (n as Node3D).global_position.distance_to(mid)
			if d < best:
				best = d
				roof = n
	var tag := Game.cmd_arg("tag", "")
	var win := DisplayServer.get_name() != "headless"
	var cam := Camera3D.new()
	m.add_child(cam)
	cam.fov = 60.0
	m.hud.visible = false
	p.set_physics_process(false)
	p.global_position += Vector3(0, -60, 0)
	var views := []
	if roof != null:
		var r: Vector3 = roof.global_position
		var fz: Vector3 = roof.global_transform.basis.z.normalized()
		var fx: Vector3 = roof.global_transform.basis.x.normalized()
		var g := Vector3(r.x, 0, r.z)
		views.append([g + fz * 13.0 + fx * 6.0 + Vector3(0, 4.5, 0), g + Vector3(0, r.y * 0.6, 0)])     # the house
		views.append([g + fz * 6.0 + fx * 4.5 + Vector3(0, r.y + 2.2, 0), g + Vector3(0, r.y + 0.6, 0)])   # the roof close
		views.append([g + fz * 5.5 - fx * 1.5 + Vector3(0, 1.6, 0), g + fz * 3.0 + Vector3(0, 1.0, 0)])     # wall foot and windows
		views.append([g - fx * 12.0 - fz * 6.0 + Vector3(0, 3.0, 0), g + Vector3(0, r.y * 0.5, 0)])   # the other side (lee)
	if not gardens.is_empty():
		var o: Vector3 = gardens[0]
		views.append([o + Vector3(7.4, 3.2, 9.4), o + Vector3(7.4, 0.2, 3.5)])
	views.append([mid + Vector3(-30, 14, 30), mid + Vector3(0, 2, 0)])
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
			at._snap("snow_%s_%d" % [tag if tag != "" else "x", i])
	at.out("RESULT snowshot terrain %s caps %d drifts %d sills %d icicles %d veg %d gardens %d frame_ms %.1f build_ms %.0f" % [
		m.map.get("terrain", ""), cnt["caps"], cnt["drifts"], cnt["sills"], cnt["icicles"], veg, gardens.size(), ms / maxi(frames, 1), float(cnt.get("ms", 0.0))])
	at.out("[SNOW] %s" % str(cnt))
	at.get_tree().quit()
