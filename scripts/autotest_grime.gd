extends RefCounted
## grimeshot (2026-12-10, Ari: „random špíny na budovy, taková špinavost prostředí“):
## --autotest=grimeshot --mtype=terror --biome=town --day=1 --seed=3 [--tag=x] [--oldgrime=1]
## Vypíše, kolik materiálů dostalo špínu a jak dlouho se stavěla mapa nebe, změří čas snímku
## a s oknem uloží snímky grime_<tag>_<n>.png (dům zepředu, pata zdi, střecha, druhá strana, ulice, zdáli).
## RESULT grimeshot terrain T mats N build_ms X frame_ms Y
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
	var gr: Node = m.get("grime")
	for f in 600:
		await at.get_tree().process_frame
		if f > 30 and (gr == null or gr.ready_done):
			break
	var mroot: Node3D = m.find_child("Nav", true, false) as Node3D
	var mid := Vector3(float(m.map.get("size", 84.0)) / 2.0, 0, float(m.map.get("size", 84.0)) / 2.0)
	var roof: Node3D = null
	var best := INF
	var off := int(Game.cmd_arg("house", "0"))
	var roofs := []
	for n in mroot.get_children():
		if n is Node3D and String((n as Node3D).get_meta("prop", "")) == "house_roof":
			roofs.append(n)
	roofs.sort_custom(func(a, b): return (a as Node3D).global_position.distance_to(mid) < (b as Node3D).global_position.distance_to(mid))
	if not roofs.is_empty():
		roof = roofs[mini(off, roofs.size() - 1)]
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
		views.append([g + fz * 13.0 + fx * 6.0 + Vector3(0, 3.0, 0), g + Vector3(0, r.y * 0.5, 0)])     # the house
		views.append([g + fz * 5.0 - fx * 1.0 + Vector3(0, 1.2, 0), g + fz * 2.5 + fx * 1.5 + Vector3(0, 0.6, 0)])     # wall foot
		views.append([g + fz * 6.0 + fx * 4.5 + Vector3(0, r.y + 2.2, 0), g + Vector3(0, r.y + 0.6, 0)])   # the roof close
		views.append([g - fx * 12.0 - fz * 6.0 + Vector3(0, 2.5, 0), g + Vector3(0, r.y * 0.5, 0)])   # the other side
	views.append([mid + Vector3(6, 1.7, 14), mid + Vector3(-4, 1.0, -6)])     # street level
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
			at._snap("grime_%s_%d" % [tag if tag != "" else "x", i])
	var mats := 0
	var bms := 0.0
	if gr != null:
		mats = gr.n_mats
		bms = gr.build_ms
	at.out("RESULT grimeshot terrain %s mats %d build_ms %.0f frame_ms %.1f" % [m.map.get("terrain", ""), mats, bms, ms / maxi(frames, 1)])
	at.get_tree().quit()
