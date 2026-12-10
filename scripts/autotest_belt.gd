extends RefCounted
## beltshot (2026-12-10, Ari: „pás z minigunu, co vede na záda do batohu… když ho sundá na záda, pás se
## stáhne“): --autotest=beltshot --mtype=crash --biome=farm --seed=3 --day=1 [--tag=x] [--oldbelt=1]
## Kamarád (vzdálený hráč) s minigunem: zboku, zezadu, zepředu, při střelbě, pak ho dá na záda
## (pás se navine do bedny) a znovu vytáhne; laserový a plazmový minigun pás nemají. Pak vlastní
## voják z očí: plný pás a 25 nábojů (konec pásu). Snímky belt_<tag>_*.png (s oknem),
## RESULT beltshot pack B links N wound N back_pack B laser N fp N fp_low N ms X legs N (links inside a leg)
static func run(at: Node, p: Node) -> void:
	if p == null: return
	at._skip_brief()
	if at.step > 0 or not at.m().started(): return
	at.step = 1
	var m: Node = at.m()
	m.hud.inventory_open = false
	p.hp = 1.0e6
	for a in m.aliens():
		a.set_physics_process(false)
		a.visible = false
		a.global_position += Vector3(0, -200, 0)
	var tag := Game.cmd_arg("tag", "new")
	var win := DisplayServer.get_name() != "headless"
	var start: Vector3 = m.free_spot(m.map["evac"] + Vector3(6, 0.3, -6))
	p.global_position = start + Vector3(0, 0, 30)
	var data := {"kind": "player", "peer": 7, "pos": start, "yaw": 0.0,
		"merc": m.roster()[p.get_multiplayer_authority()]["merc"], "name": "Kamarad"}
	var mate: Node = m._spawn(data)
	m.actors.add_child(mate)
	mate.set_physics_process(false)
	var cam := Camera3D.new()
	m.add_child(cam)
	cam.fov = 40.0
	cam.current = true
	var belt: Node = mate.get_node_or_null("MgBelt")
	var tick := func(secs: float, fire: bool) -> void:
		var t := 0.0
		while t < secs:
			var dt: float = at.get_physics_process_delta_time()
			await at.get_tree().physics_frame
			t += dt
			if fire and belt and fmod(t, 0.05) < dt:
				mate._fired_at = Time.get_ticks_msec() / 1000.0
				belt.shot()
			mate._remote_visuals()
	var shoot := func(nm: String) -> void:
		if not win:
			return
		var c: Vector3 = mate.global_position + Vector3(0, 1.15, 0)
		var fw: Vector3 = -mate.global_transform.basis.z
		var rt: Vector3 = mate.global_transform.basis.x
		for view in ["side", "back", "front", "close"]:
			if view == "side":
				cam.global_position = c + rt * 2.4 + fw * 0.1
			elif view == "back":
				cam.global_position = c - fw * 2.2 + rt * 1.0 + Vector3(0, 0.3, 0)
			elif view == "front":
				cam.global_position = c + fw * 2.4 + rt * 0.6 + Vector3(0, 0.15, 0)
			else:
				cam.global_position = c - fw * 0.9 + rt * 0.9 + Vector3(0, 0.05, 0)
			cam.look_at(c - Vector3(0, 0.15, 0), Vector3.UP)
			await RenderingServer.frame_post_draw
			at._snap("belt_%s_%s_%s" % [tag, nm, view])
	var links := func() -> int:
		var tp: MultiMeshInstance3D = mate.body.get_node_or_null("MgBeltTP")
		return tp.multimesh.visible_instance_count if tp and tp.visible else 0
	mate.held = "minigun"
	await tick.call(3.0, false)
	for i in 400:
		at._skip_brief()
		if m.hud._brief_t < 0:
			break
		await at.get_tree().process_frame
	var pack_on: bool = belt != null and belt.pack.visible
	var n_links: int = links.call()
	await shoot.call("idle")
	var legs: int = belt.leg_hits()
	mate.aiming = true
	await tick.call(1.0, true)
	await shoot.call("fire")
	legs = maxi(legs, belt.leg_hits())
	# slung on the back: the belt winds in
	mate.aiming = false
	mate.held = ""
	mate.held_back = "minigun"
	await tick.call(0.12, false)
	await shoot.call("winding")
	await tick.call(0.6, false)
	var wound: int = links.call()
	var back_pack: bool = belt != null and belt.pack.visible
	await shoot.call("back")
	mate.held_back = ""
	mate.held = "laser_minigun"
	await tick.call(0.6, false)
	var laser: int = links.call() + (1 if belt and belt.pack.visible else 0)
	await shoot.call("laser")
	# cost: one soldier's belt, per frame
	mate.held = "minigun"
	await tick.call(0.6, false)
	var t0 := Time.get_ticks_usec()
	for i in 200:
		belt._process(0.016)
	var ms := (Time.get_ticks_usec() - t0) / 200.0 / 1000.0 if belt else 0.0
	# the eyes' view
	mate.global_position += Vector3(0, -50, 0)
	p.global_position = start
	p.inv["rh"] = {"id": "minigun", "loaded": 300}
	p._update_held()
	p.cam.current = true
	for i in 40:
		await at.get_tree().process_frame
	var own: Node = p.get_node_or_null("MgBelt")
	var fpn: MultiMeshInstance3D = own.fp if own else null
	var fp: int = fpn.multimesh.visible_instance_count if fpn and fpn.visible else 0
	if fpn and Game.cmd_arg("beltdbg", "") == "1":
		var ci: Transform3D = p.cam.global_transform.affine_inverse()
		at.out("FPDBG cam %s fpglob %s gun %s" % [p.cam.global_position, fpn.global_transform, p.gun.get_node("Weapon").global_position])
		at.out("FPDBG intree %s vis %s layers %d cammask %d" % [fpn.is_inside_tree(), fpn.is_visible_in_tree(), fpn.layers, p.cam.cull_mask])
		for i in [0, 10, 25, 40, fp - 1]:
			if i >= 0 and i < fp:
				at.out("FPDBG %d %s %s" % [i, ci * fpn.multimesh.get_instance_transform(i).origin, fpn.multimesh.get_instance_transform(i).origin])
	if win:
		await RenderingServer.frame_post_draw
		at._snap("belt_%s_fp_full" % tag)
		p.pitch = -0.5
		for i in 10:
			await at.get_tree().process_frame
		await RenderingServer.frame_post_draw
		at._snap("belt_%s_fp_down" % tag)
		p.pitch = 0.0
	p.inv["rh"]["loaded"] = 25
	for i in 10:
		await at.get_tree().process_frame
	var fp_low: int = fpn.multimesh.visible_instance_count if fpn and fpn.visible else 0
	if win:
		p.pitch = -0.5
		for i in 10:
			await at.get_tree().process_frame
		await RenderingServer.frame_post_draw
		at._snap("belt_%s_fp_low" % tag)
	at.out("RESULT beltshot pack %s links %d wound %d back_pack %s laser %d fp %d fp_low %d ms %.3f legs %d" % [pack_on, n_links, wound, back_pack, laser, fp, fp_low, ms, legs])
	at.get_tree().quit()

## beltfeed (2026-12-10, Ari: „nebude třeba přebíjet minigun… bude to střílet, dokud bude mít munici;
## batoh jen opasek a dvě místa“): --autotest=beltfeed --mtype=crash --biome=farm --seed=3
## Minigun v ruce, 2 kontejnery v bedně a 1 na opasku: střílí 4 × 300 ran bez přebíjení, pak prázdná
## bedna; R nic nespustí; do bedny (p2+) jen kontejnery MG; s laserovým minigunem je batoh normální.
## RESULT beltfeed shots N left N busy B refuse B free_ok B can_ok B laser_free B hud B
static func feed(at: Node, p: Node) -> void:
	if p == null: return
	at._skip_brief()
	if at.step > 0 or not at.m().started(): return
	at.step = 1
	var m: Node = at.m()
	p.hp = 1.0e6
	for k in p.inv.keys():
		if k != "armor":
			p.inv.erase(k)
	p.inv["rh"] = {"id": "minigun", "loaded": 300}
	p.inv["p0"] = {"id": "grenade"}
	p.inv["p2"] = {"id": "minigun_belt"}
	p.inv["p3"] = {"id": "minigun_belt"}
	p.inv["b0"] = {"id": "minigun_belt"}
	p._update_held()
	var wp: Dictionary = p.inv["rh"]
	var rule: Dictionary = Game.ITEMS["minigun"]
	var shots := 0
	for i in 2000:
		if int(wp.get("loaded", 0)) <= 0 and not p._belt_feed(wp):
			break
		p._pl_shoot("rh", wp, rule)
		shots += 1
	var left := 0
	for s in p.inv:
		if p.inv[s].get("id", "") == "minigun_belt":
			left += 1
	p._reload(wp, rule)
	var busy: bool = p.busy > 0.0
	var refuse: bool = Game.slot_refuse("p3", "grenade", p.inv) != ""
	var can_ok: bool = Game.slot_refuse("p3", "minigun_belt", p.inv) == ""
	var free_ok: bool = Game.slot_refuse("p1", "grenade", p.inv) == ""
	p.inv["p2"] = {"id": "minigun_belt"}     # one full container back in the can for the picture
	m.hud.inventory_open = true
	await at.get_tree().process_frame
	m.hud._refresh_inventory()
	if DisplayServer.get_name() != "headless":
		for i in 400:
			at._skip_brief()
			if m.hud._brief_t < 0:
				break
			await at.get_tree().process_frame
		m.hud._open_inventory()
		for i in 30:
			await at.get_tree().process_frame
		await RenderingServer.frame_post_draw
		at._snap("beltfeed_inv")
	var hud_ok: bool = m.hud.inv_buttons.has("p4") and "bedna" in String(m.hud.inv_buttons["p4"].tooltip_text)
	p.inv["rh"] = {"id": "laser_minigun", "loaded": 1}
	var laser_free: bool = Game.slot_refuse("p3", "grenade", p.inv) == "" and not Game.belt_fed(p.inv)
	at.out("RESULT beltfeed shots %d left %d busy %s refuse %s free_ok %s can_ok %s laser_free %s hud %s" % [shots, left, busy, refuse, free_ok, can_ok, laser_free, hud_ok])
	at.get_tree().quit()
