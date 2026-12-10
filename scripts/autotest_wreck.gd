extends RefCounted
## wrecktest (2026-11-27, Ari: „zničitelné stromy, co hoří po laseru a plazmě; kanón přepůlí kmen;
## auta, co začnou hořet a pak vybuchnou“). Mise s auty i stromy (teror ve městě / havárie na farmě).
##  1) auto: střelba z pušky (skutečné výstřely) -> kouř, oheň, za 8-14 s výbuch, vrak; auto
##     postavené vedle dostane od výbuchu ránu (řetěz)
##  2) strom: laserová puška (skutečné výstřely) -> hoří (oheň u paty)
##  3) strom: autokanón do kmene (skutečné výstřely) -> padne, leží (osa nahoru je vodorovně), pařez
##  4) výbuch granátu u kmene -> strom padne
## Výsledek: RESULT wrecktest trees T cars C car_smoke S car_burn B car_boom X wreck W chain K
##           tree_burn TB tree_fall F lying L stump P blast_fall G

static func _arm(p: Node, w: String) -> void:
	p.inv["rh"] = {"id": w, "loaded": 999}
	p._update_held()
	p.spread_bloom = 0.0

static func _fire(at: Node, p: Node, w: String, target: Vector3, n: int, gap := 0.25) -> void:
	_arm(p, w)
	for k in n:
		at._aim_at(p, target)
		p.spread_bloom = 0.0
		p.fire_cd = 0.0
		var rule: Dictionary = Game.ITEMS[w]
		if rule.get("laser", false):
			p.inv["rh"]["loaded"] = 1
			p.inv["rh"].erase("drained")
		p._pl_shoot("rh", p.inv["rh"], rule)
		await at.get_tree().create_timer(gap).timeout

## místo u věci @a at_p ve vzdálenosti @a dist, odkud je na ni vidět (zkusí 8 směrů)
static func _stand(p: Node, target: Vector3, dist: float, own: Node) -> bool:
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	for k in 8:
		var a := k * TAU / 8.0
		var spot := target + Vector3(sin(a), 0, cos(a)) * dist
		var dq := PhysicsRayQueryParameters3D.create(spot + Vector3(0, 3, 0), spot + Vector3(0, -3, 0), Game.WORLD)
		var dh := space.intersect_ray(dq)
		if dh.is_empty():
			continue
		spot.y = (dh.position as Vector3).y
		var q := PhysicsRayQueryParameters3D.create(spot + Vector3(0, 1.6, 0), target, Game.WORLD | Game.GLASS)
		q.exclude = [p.get_rid()]
		var h := space.intersect_ray(q)
		if (own != null and (h.collider == own or own.is_ancestor_of(h.collider))):
			p.global_position = spot + Vector3(0, 0.05, 0)
			p.velocity = Vector3.ZERO
			return true
	return false

## --stress=1: naráz hoří 10 stromů a 6 aut, pak auta vybuchnou; měří čas snímků (klid / požár / výbuchy).
static func _frames(at: Node, secs: float) -> Array:
	var ts := []
	var t0 := Time.get_ticks_usec()
	var last := t0
	while Time.get_ticks_usec() - t0 < int(secs * 1.0e6):
		await at.get_tree().process_frame
		var now := Time.get_ticks_usec()
		ts.append((now - last) / 1000.0)
		last = now
	ts.sort()
	var sum := 0.0
	for x in ts: sum += x
	return [sum / maxf(ts.size(), 1), ts[int(ts.size() * 0.99)] if ts.size() > 0 else 0.0, ts.back() if ts.size() > 0 else 0.0]

static func stress(at: Node, p: Node) -> void:
	var m: Node = at.m()
	var W: Node = m.wreck
	await at.get_tree().create_timer(1.0).timeout
	var calm: Array = await _frames(at, 6.0)
	var lit := 0
	var cars := 0
	for i in W.count():
		if W.kind[i] == "tree" and lit < 10 and W.state[i] == W.OK:
			W.hit(i, 200.0, "plasma", true, W.base[i] + Vector3(5, 0, 0))
			lit += 1
	for i in W.count():
		if W.kind[i] == "car" and cars < 6 and W.state[i] == W.OK:
			W.hit(i, 250.0, "plasma", true, W.base[i] + Vector3(5, 0, 0))
			cars += 1
	await at.get_tree().create_timer(0.5).timeout
	var fire: Array = await _frames(at, 7.0)
	var boom: Array = await _frames(at, 9.0)
	var gone := 0
	for i in W.count():
		if W.kind[i] == "car" and W.state[i] == W.GONE: gone += 1
	at.out("RESULT wreckstress lit %d cars %d gone %d fires %d klid %.1f ms (99 %% %.0f, max %.0f) pozar %.1f ms (99 %% %.0f, max %.0f) vybuchy %.1f ms (99 %% %.0f, max %.0f)" % [lit, cars, gone, m.fires.size(), calm[0], calm[1], calm[2], fire[0], fire[1], fire[2], boom[0], boom[1], boom[2]])
	at.get_tree().quit()

## --haycow=1 (2026-12-06, Ari: „zapálit a nechat hořet balíky sena“, „zabíjetelnost kraviček“):
##  1) balík sena puškou (skutečné výstřely) chytne po pár ranách, 2) jiný balík laserem hned,
##  3) dohoření (zkrácené) = černá hromádka nižší než balík, 4) živá kráva puškou padne na bok,
##  přestane bučet (map cows_alive), zbytek mapy beze změny.
## RESULT haycow hay H cows C hay_rifle .. shots N hay_laser .. hay_ash .. cow_dead .. cow_lying .. moo_gone ..
static func haycow(at: Node, p: Node) -> void:
	var m: Node = at.m()
	var W: Node = m.wreck
	var hay := []
	var cows := []
	for i in W.count():
		if W.kind[i] == "hay": hay.append(i)
		elif W.kind[i] == "cow": cows.append(i)
	var res := {"hay_rifle": false, "shots": 0, "hay_laser": false, "hay_ash": false, "cow_dead": false, "cow_lying": false, "moo_gone": false}
	if hay.size() >= 1:
		var hi: int = hay[0]
		var hp_: Vector3 = W.base[hi] + Vector3(0, 0.5, 0)
		_stand(p, hp_, 8.0, W.nodes[hi])
		for k in 20:
			await _fire(at, p, "rifle", hp_, 1, 0.2)
			res["shots"] = k + 1
			if W.state[hi] == W.BURN: break
		res["hay_rifle"] = W.state[hi] == W.BURN
		at.out("[HAYCOW] balík puškou: stav %d žár %.0f po %d ranách, ohňů %d" % [W.state[hi], W.heat[hi], res["shots"], m.fires.size()])
		var hj := -1
		for i in hay:
			if W.state[i] == W.OK and W.base[i].distance_to(W.base[hi]) > 6.0:
				hj = i
				break
		if hj >= 0:
			var hq: Vector3 = W.base[hj] + Vector3(0, 0.5, 0)
			_stand(p, hq, 8.0, W.nodes[hj])
			for k in 3:
				await _fire(at, p, "laser_rifle", hq, 1, 0.25)
				if W.state[hj] == W.BURN: break
			res["hay_laser"] = W.state[hj] == W.BURN
		# dohoření zkrátit
		var bale: Node3D = W.nodes[hi]
		var y0 := bale.scale.y
		W._until[hi] = W._t + 1.5
		await at.get_tree().create_timer(3.0).timeout
		res["hay_ash"] = W.state[hi] == W.GONE and is_instance_valid(bale) and bale.scale.y < y0 * 0.5
		at.out("[HAYCOW] dohořelo: stav %d výška %.2f -> %.2f" % [W.state[hi], y0, bale.scale.y if is_instance_valid(bale) else -1.0])
	if cows.size() >= 1:
		var ci: int = cows[0]
		var cow: Node3D = W.nodes[ci]
		var body: Node3D = cow if String(cow.get_meta("model", "")) == "cow" else cow.get_child(0)
		var alive0: int = (m.map.get("cows_alive", []) as Array).size()
		var cp: Vector3 = W.base[ci] + Vector3(0, 0.9, 0)
		p.global_position = cp + Vector3(0, 0, 30)
		_stand(p, cp, 7.0, cow)
		for k in 12:
			await _fire(at, p, "rifle", cp, 1, 0.2)
			if W.state[ci] == W.DOWN: break
		res["cow_dead"] = W.state[ci] == W.DOWN
		await at.get_tree().create_timer(2.0).timeout
		res["cow_lying"] = absf(body.global_transform.basis.y.normalized().dot(Vector3.UP)) < 0.35
		res["moo_gone"] = (m.map.get("cows_alive", []) as Array).size() == alive0 - 1
		at.out("[HAYCOW] kráva: stav %d hp %.0f, živých krav %d -> %d" % [W.state[ci], W.hp[ci], alive0, (m.map.get("cows_alive", []) as Array).size()])
	var r := "RESULT haycow hay %d cows %d" % [hay.size(), cows.size()]
	for k in res:
		r += " %s %s" % [k, str(res[k])]
	at.out(r)
	at.get_tree().quit()

## --bush=1 (2026-12-10, Ari: „zničitelnost křoví - průstřely skrze křoví a po chvilce shořelo na
## rovinu"): keře (v_bush, v_bush2, v_bush_jungle) nemají kolizi, střela jimi projde.
##  1) puška 6 ran skrz keř (skutečné výstřely přes _pl_shoot -> _shot_fx) -> průstřely v jeho
##     vlastním materiálu, keř pořád stojí; kulka nekončí v keři (paprsek ho nezná)
##  2) laserová puška skrz jiný keř -> hoří; zkrácené dohoření -> strniště (výška < 20 %) a saze
##  3) výbuch u třetího keře -> rozervaný (výška < 50 %)
##  4) oheň vedle čtvrtého keře -> chytne do 6 s
##  5) střela vetřelců keřem (Bolt.bolt_pass) -> jeden průstřel za průlet
## --bush=shots (s oknem) uloží snímky user://bush_<n>.png; --bush=stress měří snímky: klid,
## 20 s kulomet do keřů, 12 hořících keřů.
## RESULT bushtest bushes B holes H standing S pass P laser_burn L stubble T scorch C torn R fire_spread F bolt O
static func _bush_spot(p: Node, c: Vector3, dist: float) -> bool:
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	for k in 12:
		var a := k * TAU / 12.0
		var spot := c + Vector3(sin(a), 0, cos(a)) * dist
		var dq := PhysicsRayQueryParameters3D.create(spot + Vector3(0, 4, 0), spot + Vector3(0, -4, 0), Game.WORLD)
		var dh := space.intersect_ray(dq)
		if dh.is_empty():
			continue
		spot.y = (dh.position as Vector3).y
		var q := PhysicsRayQueryParameters3D.create(spot + Vector3(0, 1.6, 0), c, Game.WORLD | Game.GLASS)
		q.exclude = [p.get_rid()]
		if not space.intersect_ray(q).is_empty():
			continue
		p.global_position = spot + Vector3(0, 0.05, 0)
		p.velocity = Vector3.ZERO
		return true
	return false

static func _snap(at: Node, name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	at.get_viewport().get_texture().get_image().save_png("user://bush_%s.png" % name)

static func bush(at: Node, p: Node) -> void:
	var m: Node = at.m()
	var W: Node = m.wreck
	var mode := Game.cmd_arg("bush", "1")
	var bl := []
	for i in W.count():
		if W.kind[i] == "bush": bl.append(i)
	at.out("[BUSH] keřů %d" % bl.size())
	if mode == "stress":
		await bush_stress(at, p, bl)
		return
	if mode == "hedge":
		await hedge(at, p)
		return
	var res := {"holes": 0, "standing": false, "pass": false, "laser_burn": false, "stubble": false, "scorch": false, "torn": false, "fire_spread": false, "bolt": false}
	var used := []
	var pick := func(min_d: float) -> int:
		for i in bl:
			if i in used or W.state[i] != W.OK: continue
			var far := true
			for j in used:
				if W.base[i].distance_to(W.base[j]) < min_d: far = false
			if far and _bush_spot(p, W._bush_c[W._bushes.find(i)], 6.0):
				used.append(i)
				return i
		return -1
	# 1) puška
	var b1: int = pick.call(0.0)
	if b1 >= 0:
		var c: Vector3 = W._bush_c[W._bushes.find(b1)]
		await at.get_tree().create_timer(1.2).timeout
		await _snap(at, "0_pred")
		await _fire(at, p, "rifle", c, 6, 0.2)
		await at.get_tree().create_timer(0.4).timeout
		res["holes"] = (W._holes.get(b1, []) as Array).size()
		res["standing"] = W.state[b1] == W.OK
		var q := PhysicsRayQueryParameters3D.create(p.cam.global_position, c, Game.WORLD | Game.GLASS | 4)
		q.exclude = [p.get_rid()]
		var h: Dictionary = (p as Node3D).get_world_3d().direct_space_state.intersect_ray(q)
		res["pass"] = h.is_empty() or not (h.collider as Node).has_meta("wreck")
		await _snap(at, "1_prustrely")
		at.out("[BUSH] puška: průstřelů %d, stav %d, materiálů %d" % [res["holes"], W.state[b1], (W._bmats.get(b1, []) as Array).size()])
	# 2) laser
	var b2: int = pick.call(8.0)
	if b2 >= 0:
		var c2: Vector3 = W._bush_c[W._bushes.find(b2)]
		var w2: Node3D = W.nodes[b2]
		var y0 := w2.scale.y
		for k in 4:
			await _fire(at, p, "laser_rifle", c2, 1, 0.25)
			if W.state[b2] == W.BURN: break
		res["laser_burn"] = W.state[b2] == W.BURN
		await at.get_tree().create_timer(3.0).timeout
		await _snap(at, "2_hori")
		W._until[b2] = W._t + 0.5
		await at.get_tree().create_timer(2.0).timeout
		res["stubble"] = W.state[b2] == W.GONE and is_instance_valid(w2) and w2.scale.y < y0 * 0.2
		var dec := 0
		for d in m.find_children("*", "Decal", true, false):
			if (d as Node3D).global_position.distance_to(W.base[b2]) < 1.0: dec += 1
		res["scorch"] = dec > 0
		await _snap(at, "3_strniste")
		at.out("[BUSH] laser: stav %d výška %.2f -> %.2f saze %d" % [W.state[b2], y0, w2.scale.y if is_instance_valid(w2) else -1.0, dec])
	# 3) výbuch
	var b3: int = pick.call(8.0)
	if b3 >= 0:
		var w3: Node3D = W.nodes[b3]
		var y3 := w3.scale.y
		m.explode(W.base[b3] + Vector3(0.8, 0.2, 0), 6.5, 100.0, "-", false)
		await at.get_tree().create_timer(0.8).timeout
		res["torn"] = W.state[b3] != W.OK and w3.scale.y < y3 * 0.5
		at.out("[BUSH] výbuch: stav %d výška %.2f -> %.2f" % [W.state[b3], y3, w3.scale.y])
	# 4) oheň vedle
	var b4: int = pick.call(10.0)
	if b4 >= 0:
		var nf: int = m.fires.size()
		m.ignite(W.base[b4] + Vector3(1.5, 0, 0), 1.0)
		var t0 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < 10000 and W.state[b4] != W.BURN:
			await at.get_tree().create_timer(0.25).timeout
		res["fire_spread"] = W.state[b4] == W.BURN
		at.out("[BUSH] oheň vedle: ohňů %d -> %d, žár %.0f, stav %d za %.1f s" % [nf, m.fires.size(), W.heat[b4], W.state[b4], (Time.get_ticks_msec() - t0) / 1000.0])
	# 5) střela vetřelců
	var b5: int = pick.call(4.0)
	if b5 >= 0:
		var c5: Vector3 = W._bush_c[W._bushes.find(b5)]
		var done := {}
		var a := c5 + Vector3(-4, 0, 0)
		for k in 16:
			W.bolt_pass(a + Vector3(0.5 * k, 0, 0), a + Vector3(0.5 * (k + 1), 0, 0), false, 10.0, a, done)
		res["bolt"] = (W._holes.get(b5, []) as Array).size() == 1
	var r := "RESULT bushtest bushes %d" % bl.size()
	for k in res:
		r += " %s %s" % [k, str(res[k])]
	at.out(r)
	at.get_tree().quit()

## (10. 12., Ari: „myslel jsem i ty dlouhé živé ploty“) --bush=hedge: úseky živého plotu a okraj mapy.
static func hedge(at: Node, p: Node) -> void:
	var m: Node = at.m()
	var W: Node = m.wreck
	var hl := []
	var edges := []
	for i in W.count():
		if W.kind[i] == "hedge": hl.append(i)
		elif W.kind[i] == "edge": edges.append(i)
	at.out("[HEDGE] úseků %d, okrajů %d, krytů %d" % [hl.size(), edges.size(), (m.map["cover"] as Array).size()])
	var res := {"holes": 0, "blocks": false, "laser_burn": false, "stubble": false, "open": false, "scorch": false, "torn": false, "torn_open": false, "fire_spread": false, "cover_gone": false, "edge_holes": 0, "edge_ok": false}
	var used := []
	var space: PhysicsDirectSpaceState3D = (p as Node3D).get_world_3d().direct_space_state
	var ctr := func(i: int) -> Vector3:
		return W._hb_c[W._hedges.find(i)]
	var body := func(i: int) -> Node:
		if W.nodes[i] is StaticBody3D:
			return W.nodes[i]
		for sb in (W.nodes[i] as Node).find_children("*", "StaticBody3D", true, false):
			return sb
		var hn := W.nodes[i] as Node
		var b = hn.get_meta("hedge_body") if hn.has_meta("hedge_body") else null
		return b if b != null and is_instance_valid(b) else null
	var pick := func(min_d: float) -> int:
		for i in hl:
			if i in used or W.state[i] != W.OK: continue
			var far := true
			for j in used:
				if W.base[i].distance_to(W.base[j]) < min_d: far = false
			if far and _stand(p, ctr.call(i) + Vector3(0, -0.2, 0), 6.0, W.nodes[i]):
				used.append(i)
				return i
		return -1
	var cov0: int = (m.map["cover"] as Array).size()
	# 1) puška do plotu: díry, plot dál stojí a kryje
	var h1: int = pick.call(0.0)
	if h1 >= 0:
		var c: Vector3 = ctr.call(h1) + Vector3(0, -0.2, 0)
		await at.get_tree().create_timer(1.2).timeout
		await _fire(at, p, "rifle", c, 6, 0.2)
		await at.get_tree().create_timer(0.4).timeout
		res["holes"] = (W._holes.get(h1, []) as Array).size()
		var q := PhysicsRayQueryParameters3D.create(p.cam.global_position, c, Game.WORLD | Game.GLASS)
		q.exclude = [p.get_rid()]
		var h := space.intersect_ray(q)
		res["blocks"] = W.state[h1] == W.OK and not h.is_empty() and (h.collider as Node).has_meta("wreck") and int(h.collider.get_meta("wreck")) == h1
		await _snap(at, "h1_prustrely")
		at.out("[HEDGE] puška: děr %d, stav %d, kryje %s" % [res["holes"], W.state[h1], str(res["blocks"])])
	# 2) laser: hoří, pak strniště, cesta volná, kryt pryč
	var h2: int = pick.call(6.0)
	if h2 >= 0:
		var w2: Node3D = W.nodes[h2]
		var c2: Vector3 = ctr.call(h2) + Vector3(0, -0.2, 0)
		for k in 5:
			await _fire(at, p, "laser_rifle", c2, 1, 0.25)
			if W.state[h2] == W.BURN: break
		res["laser_burn"] = W.state[h2] == W.BURN
		await at.get_tree().create_timer(3.0).timeout
		await _snap(at, "h2_hori")
		W._until[h2] = W._t + 0.5
		await at.get_tree().create_timer(2.0).timeout
		res["stubble"] = W.state[h2] == W.GONE and is_instance_valid(w2) and w2.scale.y < 0.2
		res["open"] = body.call(h2) == null
		var dec := 0
		for d in m.find_children("*", "Decal", true, false):
			if W._dist(h2, (d as Node3D).global_position) < 0.5: dec += 1
		res["scorch"] = dec > 0
		var near_cov := 0
		for cp in m.map["cover"]:
			if W._dist(h2, cp) < 1.25: near_cov += 1
		res["cover_gone"] = near_cov == 0 and (m.map["cover"] as Array).size() < cov0
		await _snap(at, "h3_strniste")
		at.out("[HEDGE] laser: stav %d výška %.2f tělo %s saze %d krytů %d -> %d" % [W.state[h2], w2.scale.y, str(body.call(h2)), dec, cov0, (m.map["cover"] as Array).size()])
	# 3) výbuch: rozervaný a průchozí
	var h3: int = pick.call(6.0)
	if h3 >= 0:
		var w3: Node3D = W.nodes[h3]
		m.explode(W.base[h3] + Vector3(0, 0.3, 0) + (Vector3(0, 0, 1.0) if W._hb_h[W._hedges.find(h3)].x > W._hb_h[W._hedges.find(h3)].z else Vector3(1.0, 0, 0)), 6.5, 100.0, "-", false)
		await at.get_tree().create_timer(0.8).timeout
		res["torn"] = W.state[h3] != W.OK and w3.scale.y < 0.5
		res["torn_open"] = body.call(h3) == null
		at.out("[HEDGE] výbuch: stav %d výška %.2f tělo %s" % [W.state[h3], w3.scale.y, str(body.call(h3))])
	# 4) oheň u konce úseku
	var h4: int = pick.call(8.0)
	if h4 >= 0:
		var hh: Vector3 = W._hb_h[W._hedges.find(h4)]
		var end: Vector3 = W.base[h4] + (Vector3(hh.x + 1.2, 0, 0) if hh.x > hh.z else Vector3(0, 0, hh.z + 1.2))
		m.ignite(end, 1.0)
		var t0 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < 10000 and W.state[h4] != W.BURN:
			await at.get_tree().create_timer(0.25).timeout
		res["fire_spread"] = W.state[h4] == W.BURN
		at.out("[HEDGE] oheň u konce: žár %.0f stav %d za %.1f s" % [W.heat[h4], W.state[h4], (Time.get_ticks_msec() - t0) / 1000.0])
	# 5) okraj mapy: průstřely, nic jiného
	if not edges.is_empty():
		var e: int = edges[0]
		var ec: Vector3 = W._hb_c[W._hedges.find(e)]
		var eh: Vector3 = W._hb_h[W._hedges.find(e)]
		var inward := Vector3(0, 0, 1) if eh.x > eh.z and ec.z < 1.0 else (Vector3(0, 0, -1) if eh.x > eh.z else (Vector3(1, 0, 0) if ec.x < 1.0 else Vector3(-1, 0, 0)))
		var aim: Vector3 = Vector3(m.map["size"] * 0.5 if eh.x > eh.z else ec.x, 1.4, ec.z if eh.x > eh.z else m.map["size"] * 0.5) + inward * (eh.z if eh.x > eh.z else eh.x)
		var spot: Vector3 = aim + inward * 7.0
		var dq := PhysicsRayQueryParameters3D.create(spot + Vector3(0, 4, 0), spot + Vector3(0, -4, 0), Game.WORLD)
		var dh := space.intersect_ray(dq)
		if not dh.is_empty():
			p.global_position = (dh.position as Vector3) + Vector3(0, 0.05, 0)
		await _fire(at, p, "rifle", aim, 4, 0.2)
		m.explode(aim, 6.5, 100.0, "-", false)
		await at.get_tree().create_timer(0.5).timeout
		res["edge_holes"] = (W._holes.get(e, []) as Array).size()
		res["edge_ok"] = W.state[e] == W.OK and body.call(e) != null
	var r := "RESULT hedgetest hedges %d" % hl.size()
	for k in res:
		r += " %s %s" % [k, str(res[k])]
	at.out(r)
	at.get_tree().quit()

static func bush_stress(at: Node, p: Node, bl: Array) -> void:
	var m: Node = at.m()
	var W: Node = m.wreck
	await at.get_tree().create_timer(1.0).timeout
	var calm: Array = await _frames(at, 6.0)
	# kulomet do nejbližších keřů
	var shoot := []
	for i in bl:
		if shoot.size() < 4 and _bush_spot(p, W._bush_c[W._bushes.find(i)], 7.0):
			shoot.append(i)
	var t0 := Time.get_ticks_msec()
	var fire_fr := []
	var k := 0
	while Time.get_ticks_msec() - t0 < 20000 and not shoot.is_empty():
		var i: int = shoot[k % shoot.size()]
		var c: Vector3 = W._bush_c[W._bushes.find(i)]
		_bush_spot(p, c, 7.0)
		var t1 := Time.get_ticks_usec()
		await _fire(at, p, "minigun", c, 10, 0.05)
		fire_fr.append((Time.get_ticks_usec() - t1) / 10000.0)
		k += 1
	var shot: Array = await _frames(at, 2.0)
	var lit := 0
	for i in bl:
		if lit < 12 and W.state[i] == W.OK:
			W.hit(i, 200.0, "plasma", true, W.base[i] + Vector3(5, 0, 0))
			lit += 1
	var burn: Array = await _frames(at, 12.0)
	var holes := 0
	for i in W._holes: holes += (W._holes[i] as Array).size()
	at.out("RESULT bushstress bushes %d lit %d holes %d calm %.1f/%.1f/%.1f burn %.1f/%.1f/%.1f (průměr/99 %%/max ms)" % [bl.size(), lit, holes, calm[0], calm[1], calm[2], burn[0], burn[1], burn[2]])
	at.get_tree().quit()

## wreckhost + wreckclient: klient střílí (zásah jde hostiteli), na konci oba vypíšou stav
## všech stromů a aut - musí být stejný (a strom u klienta leží).
static func coop(at: Node, p: Node) -> void:
	var m: Node = at.m()
	var W: Node = m.wreck
	var host := String(at.mode).ends_with("host")
	var res := ""
	if not host:
		var ci := -1
		var tf := -1
		for i in W.count():
			if W.kind[i] == "car" and ci < 0: ci = i
			if W.kind[i] == "tree" and tf < 0: tf = i
		if ci >= 0:
			var cp: Vector3 = W.base[ci] + Vector3(0, 0.8, 0)
			_stand(p, cp, 9.0, W.nodes[ci])
			for k in 40:
				await _fire(at, p, "rifle", cp, 1, 0.15)
				if W.state[ci] >= W.BURN: break
		if tf >= 0:
			var fp: Vector3 = W.base[tf] + Vector3(0, 0.6, 0)
			var tree: Node3D = W.nodes[tf]
			_stand(p, fp, 10.0, tree)
			for k in 12:
				await _fire(at, p, "autocannon", fp, 1, 0.35)
				if W.state[tf] == W.DOWN: break
			await at.get_tree().create_timer(2.6).timeout
			res = " lying %s" % str(is_instance_valid(tree) and absf(tree.global_transform.basis.y.normalized().dot(Vector3.UP)) < 0.35)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < (28000 if host else 18000):
		await at.get_tree().create_timer(0.5).timeout
	var sig := ""
	var cnt := [0, 0, 0, 0, 0]
	for i in W.count():
		sig += str(W.state[i])
		cnt[W.state[i]] += 1
	at.out("RESULT wreckcoop %s states %s hash %d%s" % [at.mode, str(cnt), sig.hash(), res])
	if host:
		await at.get_tree().create_timer(2.0).timeout
	at.get_tree().quit()

static func run(at: Node, p: Node) -> void:
	if p == null: return
	at._skip_brief()
	if at.step > 0 or not at.m().started(): return
	if String(at.mode) != "wrecktest":
		if at.m().players().size() < 2: return
		at.step = 1
		p.hp = 1.0e6
		for a in at.m().aliens():
			a.global_position += Vector3(0, -300, 0)
			a.set_physics_process(false)
		await at.get_tree().create_timer(1.0).timeout
		await coop(at, p)
		return
	at.step = 1
	var m: Node = at.m()
	p.hp = 1.0e6
	for a in m.aliens():
		a.global_position += Vector3(0, -300, 0)      # (ať nikdo neruší)
		a.set_physics_process(false)
	await at.get_tree().create_timer(0.5).timeout
	if Game.cmd_arg("haycow", "") == "1":
		await haycow(at, p)
		return
	if Game.cmd_arg("bush", "") != "":
		await bush(at, p)
		return
	if Game.cmd_arg("stress", "") == "1":
		p.global_position += Vector3(0, 0, 0)
		await stress(at, p)
		return
	var W: Node = m.wreck
	var trees := []
	var cars := []
	for i in W.count():
		if W.kind[i] == "tree": trees.append(i)
		elif W.kind[i] == "car": cars.append(i)
	var res := {"car_smoke": false, "car_burn": false, "car_boom": false, "wreck": false, "chain": -1.0,
		"tree_burn": false, "tree_fall": false, "lying": false, "stump": false, "blast_fall": false}
	var t0 := Time.get_ticks_msec()
	# 1) auto
	if cars.size() >= 1:
		var ci: int = cars[0]
		var car: Node3D = W.nodes[ci]
		var cp: Vector3 = W.base[ci]
		# druhé auto vedle (3,5 m): řetěz
		var cj := -1
		if cars.size() >= 2:
			cj = cars[1]
			var car2: Node3D = W.nodes[cj]
			car2.global_position = cp + car.global_transform.basis.x * 3.6
			W.moved(cj)
		_stand(p, cp + Vector3(0, 0.8, 0), 9.0, car)
		var hp2: float = W.hp[cj] if cj >= 0 else 0.0
		for k in 40:
			await _fire(at, p, "rifle", cp + Vector3(0, 0.8, 0), 1, 0.15)
			if W.state[ci] == W.SMOKE: res["car_smoke"] = true
			if W.state[ci] >= W.BURN: break
		res["car_smoke"] = res["car_smoke"] or W.state[ci] >= W.BURN
		res["car_burn"] = W.state[ci] == W.BURN
		at.out("[WRECK] auto po %d ms: stav %d hp %.0f, ohňů %d" % [Time.get_ticks_msec() - t0, W.state[ci], W.hp[ci], m.fires.size()])
		p.global_position = cp + Vector3(0, 0, 25)      # (od výbuchu)
		var t1 := Time.get_ticks_msec()
		while W.state[ci] != W.GONE and Time.get_ticks_msec() - t1 < 17000:
			await at.get_tree().create_timer(0.25).timeout
		res["car_boom"] = W.state[ci] == W.GONE
		await at.get_tree().create_timer(0.3).timeout
		res["wreck"] = not m.find_children("*", "Node3D", true, false).filter(func(n): return String(n.get_meta("model", "")) == "v_car_burnt").is_empty()
		if cj >= 0:
			res["chain"] = hp2 - float(W.hp[cj])
		at.out("[WRECK] výbuch za %.1f s, druhé auto -%.0f hp (stav %d)" % [(Time.get_ticks_msec() - t1) / 1000.0, float(res["chain"]), W.state[cj] if cj >= 0 else -1])
	# 2) strom hoří od laseru
	var ti := -1
	var tf := -1
	var tb := -1
	for i in trees:
		if W.state[i] != W.OK: continue
		if ti < 0: ti = i
		elif tf < 0 and W.base[i].distance_to(W.base[ti]) > 12.0: tf = i
		elif tb < 0 and tf >= 0 and W.base[i].distance_to(W.base[ti]) > 12.0 and W.base[i].distance_to(W.base[tf]) > 12.0: tb = i
	if ti >= 0:
		var tp: Vector3 = W.base[ti] + Vector3(0, 0.7, 0)
		_stand(p, tp, 8.0, W.nodes[ti])
		for k in 12:
			await _fire(at, p, "laser_rifle", tp, 1, 0.2)
			if W.state[ti] == W.BURN: break
		res["tree_burn"] = W.state[ti] == W.BURN
		at.out("[WRECK] strom (laser): stav %d žár %.0f, ohňů %d" % [W.state[ti], W.heat[ti], m.fires.size()])
	# 3) autokanón do kmene
	if tf >= 0:
		var fp: Vector3 = W.base[tf] + Vector3(0, 0.6, 0)
		var tree: Node3D = W.nodes[tf]
		_stand(p, fp, 10.0, tree)
		for k in 12:
			await _fire(at, p, "autocannon", fp, 1, 0.3)
			if W.state[tf] == W.DOWN: break
		res["tree_fall"] = W.state[tf] == W.DOWN
		await at.get_tree().create_timer(2.6).timeout
		if is_instance_valid(tree):
			res["lying"] = absf(tree.global_transform.basis.y.normalized().dot(Vector3.UP)) < 0.35
		for n in m.find_children("*", "Node3D", true, false):
			if String(n.get_meta("model", "")) == "v_stump" and (n as Node3D).global_position.distance_to(W.base[tf]) < 0.5:
				res["stump"] = true
		at.out("[WRECK] strom (kanón) %s: stav %d hp %.0f, leží %s, pařez %s" % [W.nodes[tf].get_meta("model", "") if is_instance_valid(W.nodes[tf]) else "-", W.state[tf], W.hp[tf], str(res["lying"]), str(res["stump"])])
	# 4) granát u kmene
	at.out("[WRECK] stromy %d / %d / %d" % [ti, tf, tb])
	if tb >= 0:
		m.explode(W.base[tb] + Vector3(0.6, 0.2, 0), 6.5, 100.0, String(p.name), false)
		await at.get_tree().create_timer(0.2).timeout
		res["blast_fall"] = W.state[tb] == W.DOWN
	await at.get_tree().create_timer(0.5).timeout
	var r := "RESULT wrecktest trees %d cars %d" % [trees.size(), cars.size()]
	for k in res:
		r += " %s %s" % [k, ("%.0f" % res[k]) if res[k] is float else str(res[k])]
	at.out(r)
	at.get_tree().quit()
