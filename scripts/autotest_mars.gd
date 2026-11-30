extends RefCounted
## marsdeep (2026-11-29, Ari: „mozek je dost silný… víc do podzemí, nemusí tak často volat posily
## a ty se random spawnuly kde chtěly"). Mise na Marsu: Mozek musí sedět v jeskyni pod velínem,
## cesta od Pelikána k němu musí vést (navigace i vetřelec, který tam dojde pěšky), psi dosáhne
## jen dolů do jeskyně, stráže chodí jen portály (vidět je předem) a nikdy jich není víc než strop.
## RESULT marsdeep depth <m> portals <n> path <bool> walk <bool> psi_up <bool> psi_down <bool>
##   quiet_calls <n> calls <n> guards <n> cap <n> at_portal <bool> hp <brain hp>

static func run(at: Node, p: Node) -> void:
	if p == null: return
	at._skip_brief()
	var m: Node = at.m()
	if at.step > 0 or not m.started(): return
	at.step = 1
	m.hud.inventory_open = false
	p.hp = 50000.0
	await at.get_tree().create_timer(1.0).timeout
	var brain: Node = null
	for a in m.aliens():
		if a.race == "mozek":
			brain = a
		elif a.race != "pylon":
			m.hit_kind = "explosion"
			a.damage(99999.0, a.global_position + Vector3(0, 5, 0), null)
			m.hit_kind = ""
	if brain == null:
		at.out("RESULT marsdeep no brain")
		at.get_tree().quit()
		return
	var bp: Vector3 = brain.global_position
	var depth: float = m.map["evac"].y - bp.y
	var portals: Array = m.map.get("portals", [])
	# 1) the way down: a path from the landing to the lair, and an alien that walks it
	var nmap: RID = at.get_viewport().world_3d.navigation_map
	var goal: Vector3 = portals[0] if not portals.is_empty() else bp
	var path: PackedVector3Array = NavigationServer3D.map_get_path(nmap, m.map["evac"], goal, true)
	var path_ok := path.size() > 1 and path[path.size() - 1].distance_to(goal) < 1.5
	var plen := 0.0
	for i in range(1, path.size()):
		plen += path[i].distance_to(path[i - 1])
	var start: Vector3 = m.map["ufo"] + Vector3(0, 0.3, 0)
	var before: Array = m.aliens()
	m.spawn_alien("grey", start)
	await at.get_tree().physics_frame
	var walker: Node = null
	for x in m.aliens():
		if not x in before:
			walker = x
	var walk := false
	if walker:
		await at.get_tree().physics_frame
		walker.react = -1.0
		walker.state = walker.S.LURK
		walker.alert = false
		walker.wait = 9999.0
		walker.activity = 0
		walker._go(goal)
		var el := 0.0
		while el < 90.0:
			await at.get_tree().create_timer(0.5).timeout
			el += 0.5
			if not is_instance_valid(walker) or walker.dead:
				break
			if walker.state != walker.S.LURK:
				walker.state = walker.S.LURK
			var wp: Vector3 = walker.global_position
			if Vector2(wp.x - goal.x, wp.z - goal.z).length() < 2.0 and absf(wp.y - goal.y) < 1.5:
				walk = true
				break
			if walker._arrived():
				walker._go(goal)
		at.out("[MARS] portals %s brain %s" % [portals, bp])
		at.out("[MARS] walker %s in %.1f s at %s" % [walk, el, walker.global_position if is_instance_valid(walker) else "-"])
		if is_instance_valid(walker):
			walker.queue_free()
	# 2) the mind reaches only into the lair
	p.global_position = m.map["ufo"] + Vector3(3, 0.3, 0)
	await at.get_tree().physics_frame
	var psi_up: bool = brain.in_lair(p)
	# up in the hall nobody is called while the shield stands
	brain._call_t = 0.0
	for i in 30:
		await at.get_tree().physics_frame
	var quiet_calls: int = brain.calls
	p.global_position = bp + Vector3(5.0, 0.4, -3.0)
	await at.get_tree().physics_frame
	var psi_down: bool = brain.in_lair(p)
	# 3) the guards: through the portals, a few at a time, never more than the cap
	var seen := []
	var at_portal := true
	for k in 6:
		brain._call_t = 0.0
		await at.get_tree().create_timer(3.6).timeout
		pass
	for sp in brain.spawn_log:
		seen.append(sp)
		var near := 99.0
		for pp in portals:
			near = minf(near, (sp as Vector3).distance_to(pp))
		if near > 1.5:
			at_portal = false
			at.out("[MARS] guard came out %.1f m from a portal" % near)
	var alive := 0
	for g in brain.guards:
		if is_instance_valid(g) and not g.dead:
			alive += 1
	var players: int = maxi(1, m.roster().size())
	var cap := (1 if Game.easy() else 2) + players - 1
	if Game.cmd_arg("shots", "") != "":
		# pictures: the lair from the mouth of the lower passage, a portal open
		m.env.ambient_light_energy = 0.6
		p.global_position = bp + Vector3(0, 0.4, -8.5)
		at._aim_at(p, bp + Vector3(0, 1.0, 0))
		await at.get_tree().create_timer(1.0).timeout
		at.get_viewport().get_texture().get_image().save_png("user://marsdeep_lair.png")
		brain._call_t = 0.0
		for g in brain.guards:
			if is_instance_valid(g):
				g.queue_free()
		brain.guards.clear()
		await at.get_tree().create_timer(0.3).timeout
		var pp: Vector3 = portals[0]
		for q in portals:
			if (q as Vector3).distance_to(p.global_position) > pp.distance_to(p.global_position):
				pp = q
		await at.get_tree().create_timer(1.0).timeout
		at.get_viewport().get_texture().get_image().save_png("user://marsdeep_portal.png")
		p.global_position = m.map["ufo"] + Vector3(0, 0.3, 0)
		at._aim_at(p, m.map["ufo"] + Vector3(0, 0.3, -14.0))
		await at.get_tree().create_timer(1.0).timeout
		at.get_viewport().get_texture().get_image().save_png("user://marsdeep_hall.png")
		var dn: Vector3 = m.map["ufo"] + Vector3(0, 0.3, -16.0)
		p.global_position = dn
		at._aim_at(p, dn + Vector3(0, -3.0, -8.0))
		await at.get_tree().create_timer(1.0).timeout
		at.get_viewport().get_texture().get_image().save_png("user://marsdeep_ramp.png")
	at.out("RESULT marsdeep depth %.1f portals %d path %s len %.0f walk %s psi_up %s psi_down %s quiet_calls %d calls %d guards %d alive %d cap %d at_portal %s hp %.0f" % [
		depth, portals.size(), path_ok, plen, walk, psi_up, psi_down, quiet_calls, brain.calls, seen.size(), alive, cap, at_portal, brain.hp])
	at.get_tree().quit()
