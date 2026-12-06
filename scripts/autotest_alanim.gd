extends RefCounted
## (2026-11-30, Ari: „ještěřanům vždycky trčí ocas do vzduchu, když umřou“)
## taildeath: every afk death of the race is played on one creature (the same one, one after another);
## 3 s after the fall the tail bones are measured - how high the tip is above the ground and above
## the pelvis. "up" = the tip higher than 0.45 m above the ground (a tail sticking into the air).
##   --race=jestetan|jestetan_velitel   (snapshots tail_<race>_<death>.png with a window)

static func _wait(at: Node, s: float) -> void:
	await at.get_tree().create_timer(s).timeout

static func _tail_sk(a: Node) -> Skeleton3D:
	for k: Skeleton3D in a.body.find_children("*", "Skeleton3D", true, false):
		if k.find_bone("tail.6") >= 0 or k.find_bone("tailx_tip") >= 0:
			return k
	return null

static func _bone_y(k: Skeleton3D, bn: String) -> float:
	var i := k.find_bone(bn)
	if i < 0:
		return NAN
	return (k.global_transform * k.get_bone_global_pose(i)).origin.y

static func taildeath(at: Node, p: Node) -> void:
	if p == null: return
	at._skip_brief()
	if at.step > 0 or not at.m().started(): return
	var race := Game.cmd_arg("race", "jestetan")
	var bs: Array = at.m().aliens().filter(func(x): return x.race == race and not x.dead)
	if bs.is_empty():
		if not at.has_meta("tail_spawned"):
			at.set_meta("tail_spawned", true)
			at.m().spawn_alien(race, p.global_position + Vector3(0, 0.3, 14))
		return
	at.step = 1
	p.hp = 99999.0
	for x in at.m().aliens():
		if x != bs[0]:
			x.global_position += Vector3(0, -60, 0)
			x.set_physics_process(false)
			x.set_process(false)
	await _wait(at, 1.0)
	var deaths: Array = (bs[0]._afk_deaths as Array).duplicate()
	if bs[0].anim and bs[0].anim.has_animation("death_crouch"):
		deaths.append("death_crouch")
	var shots := DisplayServer.get_name() != "headless"
	var spot: Vector3 = at.m().free_spot(at.m().map["evac"] + Vector3(6, 0.3, -6))
	var ups := 0
	var worst := 0.0
	var res: Array = []
	for d in deaths:
		at.m().spawn_alien(race, spot + Vector3(0, 0.3, 0))
		await _wait(at, 0.6)
		var cand: Array = at.m().aliens().filter(func(x): return x.race == race and not x.dead and x.global_position.distance_to(spot) < 3.0)
		if cand.is_empty():
			continue
		var a: Node = cand[0]
		a.set_physics_process(true)
		p.global_position = spot + Vector3(0, 0.3, 4.5)
		at._aim_at(p, spot + Vector3(0, 0.6, 0))
		a.global_position = spot
		a.look_at(a.global_position + Vector3(1, 0, 0), Vector3.UP)
		a._afk_deaths = [d] if d != "death_crouch" else a._afk_deaths
		a.lurking = d == "death_crouch"
		a.damage(99999.0, p.global_position, p)
		await _wait(at, 3.2)
		var k := _tail_sk(a)
		var gy: float = a.global_position.y
		var tip := NAN
		var mid := NAN
		var pel := NAN
		if k:
			tip = _bone_y(k, "tail.6") - gy if k.find_bone("tail.6") >= 0 else _bone_y(k, "tailx_tip") - gy
			mid = _bone_y(k, "tail.3") - gy if k.find_bone("tail.3") >= 0 else NAN
		var rig: Skeleton3D = a._rig
		if rig:
			pel = _bone_y(rig, a._bn("pelvis") if a.has_method("_bn") else "pelvis") - gy
		var up := tip > 0.45
		if up:
			ups += 1
		worst = maxf(worst, tip)
		res.append("%s tip %.2f mid %.2f pelvis %.2f%s" % [d, tip, mid, pel, " UP" if up else ""])
		at.out("[TAIL] %s %s tip %.2f mid %.2f pelvis %.2f" % [race, d, tip, mid, pel])
		if shots:
			at.get_viewport().get_texture().get_image().save_png("user://tail_%s_%s.png" % [race, d])
		a.global_position += Vector3(0, -80, 0)
		a.set_physics_process(false)
		a.set_process(false)
	at.out("RESULT taildeath %s deaths %d up %d worst %.2f" % [race, res.size(), ups, worst])
	at.get_tree().quit()

## alaimshot: one alien of --race fights the (undying) soldier 14 m away; each frame while it is
## alert on him: the angle between its gun's barrel and the line to his chest, and how far its right
## hand is from the grip. --noalaim=1 = the old holding (A/B). Snapshots alaim_<race>_N.png with a window.
static func alaimshot(at: Node, p: Node) -> void:
	if p == null: return
	at._skip_brief()
	if at.step > 0 or not at.m().started(): return
	at.step = 1
	var race := Game.cmd_arg("race", "jestetan")
	p.hp = 99999.0
	for x in at.m().aliens():
		x.global_position += Vector3(0, -60, 0)
		x.set_physics_process(false)
		x.set_process(false)
	var spot: Vector3 = at.m().free_spot(at.m().map["evac"] + Vector3(6, 0.3, -6))
	p.global_position = spot + Vector3(0, 0.3, 14)
	at.m().spawn_alien(race, spot + Vector3(0, 0.3, 0))
	await _wait(at, 0.8)
	var cand: Array = at.m().aliens().filter(func(x): return x.race == race and not x.dead and x.global_position.distance_to(spot) < 4.0)
	if cand.is_empty():
		at.out("RESULT alaimshot %s none" % race)
		at.get_tree().quit()
		return
	var a: Node = cand[0]
	a.set_physics_process(true)
	a.set_process(true)
	var shots := DisplayServer.get_name() != "headless"
	var n := 0
	var sum := 0.0
	var worst := 0.0
	var hand := 0.0
	var snap := 0
	var t := 0.0
	while t < 9.0:
		await at.get_tree().process_frame
		t += at.get_process_delta_time()
		at._aim_at(p, a.global_position + Vector3(0, 1.2, 0))
		if not a.dead:
			a.alert = true
			a.target = p
			if Game.cmd_arg("hold", "1") == "1":
				a.global_position = spot
				var fl: Vector3 = p.global_position - spot
				fl.y = 0.0
				a.look_at(spot + fl, Vector3.UP)
		if a.dead or a.hand_gun == null or not a.alert or a.target != p:
			continue
		var g: Transform3D = a.hand_gun.global_transform
		var bar: Vector3 = -g.basis.z.normalized()      # (the holder: the muzzle along -Z)
		var to: Vector3 = (p.peek_point() - g.origin).normalized()
		var ang := rad_to_deg(bar.angle_to(to))
		var fa: Vector3 = -(a as Node3D).global_transform.basis.z
		if Vector2(fa.x, fa.z).normalized().dot(Vector2(to.x, to.z).normalized()) < 0.5:
			continue           # (turned away: it turns its body first, the gun does not chase behind it)
		var cur := String(a.anim.current_animation) if a.anim else ""
		if cur.begins_with("attack") or cur.begins_with("hit") or cur.begins_with("turn") or cur == "roar":
			continue
		n += 1
		if Game.cmd_arg("aimdbg", "") == "1" and n % 60 == 1:
			at.out("[AIMDBG] %s ang %.1f k %.2f anim %s inner %s" % [race, ang, float(a.get_meta("aim_k", -1.0)), cur, str(a.get_meta("aim_dbg", []))])
		sum += ang
		worst = maxf(worst, ang)
		if a._rig:
			var ri: int = a._rig.find_bone("hand_r")
			if ri >= 0:
				hand = maxf(hand, (a._rig.global_transform * a._rig.get_bone_global_pose(ri)).origin.distance_to(g.origin))
		if shots and n % 90 == 30 and snap < 4:
			var cam := Camera3D.new()
			at.m().add_child(cam)
			var side: Vector3 = a.global_transform.basis.x
			var fwd: Vector3 = -a.global_transform.basis.z
			var hgt := float(a.R.get("h", 2.0))
			cam.global_position = a.global_position + (side * (1.0 if snap % 2 == 0 else -1.0) + fwd * 0.6).normalized() * hgt * 1.25 + Vector3(0, hgt * 0.62, 0)
			cam.look_at(a.global_position + Vector3(0, hgt * 0.55, 0) + fwd * 0.3, Vector3.UP)
			cam.current = true
			await at.get_tree().process_frame
			await at.get_tree().process_frame
			at.get_viewport().get_texture().get_image().save_png("user://alaim_%s_%d.png" % [race, snap])
			cam.queue_free()
			snap += 1
	at.out("RESULT alaimshot %s frames %d mean %.1f worst %.1f hand %.2f" % [race, n, sum / maxf(n, 1), worst, hand])
	at.get_tree().quit()

## alholdshot (2026-11-30, 2nd round): the gun held by code in every state - idle, walk, run (out of a
## fight, low ready), aim and fire, fire while walking. The alien is moved by the test (its own AI
## overridden every frame). Each state: how far the right hand is from the grip, the left from its
## grip, how much the gun shakes against the body frame to frame, the barrel's angle to the soldier
## (aim/fire). Snapshots alhold_<race>_<state>_<side|front>.png with a window.
static func alholdshot(at: Node, p: Node) -> void:
	if p == null: return
	at._skip_brief()
	if at.step > 0 or not at.m().started(): return
	at.step = 1
	var race := Game.cmd_arg("race", "jestetan")
	p.hp = 99999.0
	for x in at.m().aliens():
		x.global_position += Vector3(0, -60, 0)
		x.set_physics_process(false)
		x.set_process(false)
	var spot: Vector3 = at.m().free_spot(at.m().map["evac"] + Vector3(6, 0.3, -6))
	var far: Vector3 = p.global_position
	at.m().spawn_alien(race, spot + Vector3(0, 0.3, 0))
	await _wait(at, 0.8)
	var cand: Array = at.m().aliens().filter(func(x): return x.race == race and not x.dead and x.global_position.distance_to(spot) < 4.0)
	if cand.is_empty():
		at.out("RESULT alholdshot %s none" % race)
		at.get_tree().quit()
		return
	var a: Node = cand[0]
	a.set_physics_process(false)      # (the test moves and animates it: _animate by hand, no AI)
	a.set_process(true)
	var shots := DisplayServer.get_name() != "headless"
	var states := [["idle", false, 0.0], ["walk", false, 1.3], ["run", false, 3.6], ["aim", true, 0.0], ["fire", true, 0.0], ["walkfire", true, 1.3]]
	var line := ""
	var worst_r := 0.0
	var worst_shake := 0.0
	var worst_in := 0.0
	for st in states:
		var nm: String = st[0]
		var fight: bool = st[1]
		var spd: float = st[2]
		var t := 0.0
		var off := 0.0
		var last = null
		var shake := 0.0
		var rmax := 0.0
		var lmax := 0.0
		var ang := 0.0
		var na := 0
		var fire_t := 0.0
		var snapped := 0
		var clipd := []
		while t < 2.6:
			await at.get_tree().process_frame
			var dt: float = at.get_process_delta_time()
			t += dt
			var meas: bool = t >= 1.0 and a.hand_gun != null and a._rig != null
			if meas:
				var rig: Skeleton3D = a._rig
				var g: Transform3D = a.hand_gun.global_transform
				var rel := (a as Node3D).global_transform.affine_inverse() * g
				if last != null and not nm.ends_with("fire"):
					shake = maxf(shake, (rel.origin - (last as Transform3D).origin).length())
				last = rel
				var grip = a.get_meta("aim_grip") if a.has_meta("aim_grip") else null
				if grip != null:
					var hr: Transform3D = a._rig.global_transform * rig.get_bone_global_pose(rig.find_bone("hand_r"))
					rmax = maxf(rmax, hr.origin.distance_to((g * (grip[0] as Transform3D)).origin))
					var li := rig.find_bone("hand_l")
					if li >= 0 and race in AlienAim.TWO_HAND and not race in AlienAim.BIG_ONE and (not race in AlienAim.LIZARD or float(a.get_meta("aim_k", 0.0)) > 0.85):
						var hl: Transform3D = a._rig.global_transform * rig.get_bone_global_pose(li)
						lmax = maxf(lmax, _on_gun(hl.origin, g, grip))
				if fight:
					ang += rad_to_deg((-g.basis.z.normalized()).angle_to((p.peek_point() - g.origin).normalized()))
					na += 1
			if meas and clipd.is_empty() and t > 1.9:
				clipd = gun_in_body(a)
			if meas and shots and snapped < 2 and t > 1.4 + snapped * 0.5:
				var cam := Camera3D.new()
				at.m().add_child(cam)
				var side: Vector3 = a.global_transform.basis.x
				var fwd: Vector3 = -a.global_transform.basis.z
				var hgt: float = float(a.R.get("h", 2.0)) * a.body.global_transform.basis.get_scale().x
				var view: Vector3 = side if snapped == 0 else (fwd * 0.9 + side * 0.45)
				cam.fov = 45
				var chest: Vector3 = a._rig.global_transform * a._rig.get_bone_global_pose(maxi(0, a._rig.find_bone("upperarm_r"))).origin
				var mid := Vector3(a.global_position.x, (a.hand_gun.global_position.y + chest.y) * 0.5, a.global_position.z)
				if race in AlienAim.ONE_HAND:
					mid = a.hand_gun.global_position
					hgt = maxf(hgt, 2.6)
				if Game.cmd_arg("snaphead", "") == "1":
					mid = a._rig.global_transform * a._rig.get_bone_global_pose(maxi(0, a._rig.find_bone("head"))).origin + (-a.global_transform.basis.z) * 0.15
					hgt = 0.45
				cam.global_position = mid + view.normalized() * hgt * 1.5 + Vector3(0, hgt * 0.05, 0)
				cam.look_at(mid, Vector3.UP)
				cam.current = true
				var hidden: Array = []
				for cl in at.get_tree().root.find_children("*", "CanvasLayer", true, false):
					if (cl as CanvasLayer).visible:
						(cl as CanvasLayer).visible = false
						hidden.append(cl)
				await at.get_tree().process_frame
				await at.get_tree().process_frame
				var tag := "old" if AlienAim.old_hold() else "new"
				at.get_viewport().get_texture().get_image().save_png("user://alhold_%s_%s_%s_%s_%s.png" % [race, a._hand_gun_id, tag, nm, "side" if snapped == 0 else "front"])
				for cl in hidden:
					(cl as CanvasLayer).visible = true
				cam.queue_free()
				snapped += 1
				last = null
			off = fmod(off + spd * dt, 6.0)
			var pos: Vector3 = spot + Vector3(0, 0, -off)
			a.global_position = pos
			a.look_at(pos + Vector3(0, 0, -1), Vector3.UP)
			if fight:
				p.global_position = pos + Vector3(-3.0, 0.3, -12.0)
				at._aim_at(p, a.global_position + Vector3(0, 1.2, 0))
				a.alert = true
				a.target = p
			else:
				p.global_position = far + Vector3(0, 0, 0)
				a.alert = false
				a.target = null
			if nm.ends_with("fire"):
				fire_t -= dt
				if fire_t <= 0.0:
					fire_t = 0.55
					a._fire_anim_t = 0.45
					AlienAim.shot(a)
			a._animate(dt)
		worst_r = maxf(worst_r, rmax)
		worst_shake = maxf(worst_shake, shake)
		worst_in = maxf(worst_in, float(clipd[1]) if clipd.size() > 1 else 0.0)
		line += " %s r%.2f l%.2f sh%.3f%s%s%s" % [nm, rmax, lmax, shake, (" in%d/%.2f%s" % [clipd[0], clipd[1], clipd[2]]) if clipd.size() > 2 else "", (" ang%.1f" % (ang / maxf(na, 1))) if fight else "",
			(" jaw%.1f" % float(a.get_meta("jaw_shut"))) if a.has_meta("jaw_shut") and a._rig.find_bone("jaw") >= 0 else ""]
	at.out("RESULT alholdshot %s gun %s%s hand %.2f shake %.3f body %.2f" % [race, a._hand_gun_id, line, worst_r, worst_shake, worst_in])
	at.get_tree().quit()


## (2026-11-30, Ari: „zbraň jim prochází tělem") How deep the gun sits inside the body: the body's
## meshes skinned on the CPU (this frame's pose), each sample of the gun tested against the nearest
## body vertex's normal (behind it = inside). Hands and fingers are left out (they hold it).
## Returns [inside samples, deepest m, the body parts hit "torso,arm..."].
static func gun_in_body(a: Node) -> Array:
	var rig: Skeleton3D = a._rig
	if rig == null or a.hand_gun == null:
		return []
	var X := rig.global_transform
	var cell := 0.12
	var hash := {}
	var part_of := {}
	for mi in (a.body as Node).find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.skin == null or m.mesh == null or a.hand_gun.is_ancestor_of(m):
			continue
		var sk: Skin = m.skin
		var bones := PackedInt32Array()
		var mats: Array[Transform3D] = []
		for bi in sk.get_bind_count():
			var b := sk.get_bind_bone(bi)
			if b < 0:
				b = rig.find_bone(sk.get_bind_name(bi))
			bones.append(b)
			mats.append(X * rig.get_bone_global_pose(maxi(b, 0)) * sk.get_bind_pose(bi))
		for si in m.mesh.get_surface_count():
			var arr: Array = m.mesh.surface_get_arrays(si)
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var bs = arr[Mesh.ARRAY_BONES]
			var ws = arr[Mesh.ARRAY_WEIGHTS]
			if bs == null or ws == null or vs.is_empty():
				continue
			var per: int = (bs as Array).size() / vs.size() if bs is Array else (bs as PackedInt32Array).size() / vs.size()
			for vi in range(0, vs.size()):
				var p := Vector3.ZERO
				var n := Vector3.ZERO
				var best := -1.0
				var top := 0
				for j in per:
					var w: float = ws[vi * per + j]
					if w <= 0.0:
						continue
					var bi: int = bs[vi * per + j]
					var t: Transform3D = mats[bi]
					p += t * vs[vi] * w
					n += t.basis * ns[vi] * w
					if w > best:
						best = w
						top = bones[bi]
				var bn := rig.get_bone_name(maxi(top, 0)).to_lower()
				if bn.begins_with("hand") or bn.begins_with("bf") or bn.begins_with("bth") or bn.contains("finger") \
						or bn.contains("thumb") or bn.contains("index") or bn.contains("middle") or bn.contains("ring") or bn.contains("pinky"):
					continue
				var part := "torso"
				if bn.contains("lowerarm") or bn.contains("forearm"):
					part = "fore"
				elif bn.contains("arm") or bn.contains("clavicle"):
					part = "arm"
				elif bn.contains("thigh") or bn.contains("calf") or bn.contains("foot") or bn.contains("ball"):
					part = "leg"
				elif bn.contains("head") or bn.contains("neck") or bn.contains("jaw"):
					part = "head"
				var key := Vector3i(floori(p.x / cell), floori(p.y / cell), floori(p.z / cell))
				if not hash.has(key):
					hash[key] = []
				hash[key].append([p, n.normalized(), part])
	var count := 0
	var deep := 0.0
	var parts := {}
	for gm in a.hand_gun.find_children("*", "MeshInstance3D", true, false):
		var g := gm as MeshInstance3D
		if g.mesh == null or not g.is_visible_in_tree():
			continue
		var gx := g.global_transform
		for si in g.mesh.get_surface_count():
			var vs: PackedVector3Array = g.mesh.surface_get_arrays(si)[Mesh.ARRAY_VERTEX]
			var step := maxi(1, vs.size() / 300)
			for vi in range(0, vs.size(), step):
				var q := gx * vs[vi]
				var k0 := Vector3i(floori(q.x / cell), floori(q.y / cell), floori(q.z / cell))
				var nd := 1e9
				var nv = null
				for dx in range(-2, 3):
					for dy in range(-2, 3):
						for dz in range(-2, 3):
							var lst = hash.get(k0 + Vector3i(dx, dy, dz))
							if lst == null:
								continue
							for e in lst:
								var d: float = (e[0] as Vector3).distance_squared_to(q)
								if d < nd:
									nd = d
									nv = e
				if nv == null:
					continue
				var depth: float = -(q - (nv[0] as Vector3)).dot(nv[1])
				if depth > 0.015:
					if nv[2] != "fore":
						count += 1
						deep = maxf(deep, depth)
					parts[nv[2]] = int(parts.get(nv[2], 0)) + 1
	var txt := ""
	for k in parts:
		txt += ",%s%d" % [k, parts[k]]
	return [count, deep, (":" + txt.substr(1)) if txt != "" else ""]


## altune (2026-11-30): searches the hold offsets (AlienAim._tv key --tkey=lzp|biglow|bigtube|lztube)
## for the one that keeps the gun out of the body with the hands on it. --fight=1 = aiming at a soldier,
## --walk=1.3 = moving. Prints each candidate and the best.
static func altune(at: Node, p: Node) -> void:
	if p == null: return
	at._skip_brief()
	if at.step > 0 or not at.m().started(): return
	at.step = 1
	var race := Game.cmd_arg("race", "jestetan")
	var key := Game.cmd_arg("tkey", "lzp")
	var fight := Game.cmd_arg("fight", "") == "1"
	var spd := float(Game.cmd_arg("walk", "0"))
	p.hp = 99999.0
	for x in at.m().aliens():
		x.global_position += Vector3(0, -60, 0)
		x.set_physics_process(false)
		x.set_process(false)
	var spot: Vector3 = at.m().free_spot(at.m().map["evac"] + Vector3(6, 0.3, -6))
	at.m().spawn_alien(race, spot + Vector3(0, 0.3, 0))
	await _wait(at, 0.8)
	var cand: Array = at.m().aliens().filter(func(x): return x.race == race and not x.dead and x.global_position.distance_to(spot) < 4.0)
	if cand.is_empty():
		at.out("RESULT altune none")
		at.get_tree().quit()
		return
	var a: Node = cand[0]
	a.set_physics_process(false)
	a.set_process(true)
	var xs := Game.cmd_arg("xs", "0.1,0.2,0.3,0.4").split(",")
	var ys := Game.cmd_arg("ys", "0.15,0.3,0.45").split(",")
	var zs := Game.cmd_arg("zs", "0.1,0.25,0.4").split(",")
	var best := []
	var best_s := 1e9
	var off := 0.0
	var w0 := 0.0
	while w0 < 0.8:      # the calm standing first (the grip is taken from it)
		await at.get_tree().process_frame
		w0 += at.get_process_delta_time()
		a.alert = false
		a.target = null
		a._animate(at.get_process_delta_time())
	for x in xs:
		for y in ys:
			for z in zs:
				AlienAim.TUNE[key] = [float(x), float(y), float(z)]
				var t := 0.0
				var rr := 0.0
				var ll := 0.0
				var inn := []
				while t < 0.9:
					await at.get_tree().process_frame
					var dt: float = at.get_process_delta_time()
					t += dt
					off = fmod(off + spd * dt, 6.0)
					var pos: Vector3 = spot + Vector3(0, 0, -off)
					a.global_position = pos
					a.look_at(pos + Vector3(0, 0, -1), Vector3.UP)
					if fight:
						p.global_position = pos + Vector3(-3.0, 0.3, -12.0)
						a.alert = true
						a.target = p
					else:
						a.alert = false
						a.target = null
					if t > 0.6 and a.has_meta("aim_grip"):
						var rig: Skeleton3D = a._rig
						var g: Transform3D = a.hand_gun.global_transform
						var grip: Array = a.get_meta("aim_grip")
						var hr: Vector3 = (rig.global_transform * rig.get_bone_global_pose(rig.find_bone("hand_r"))).origin
						rr = maxf(rr, hr.distance_to((g * (grip[0] as Transform3D)).origin))
						if not race in AlienAim.BIG_ONE and (not race in AlienAim.LIZARD or float(a.get_meta("aim_k", 0.0)) > 0.85):
							var hl: Vector3 = (rig.global_transform * rig.get_bone_global_pose(rig.find_bone("hand_l"))).origin
							ll = maxf(ll, _on_gun(hl, g, grip))
						if inn.is_empty() and t > 0.8:
							inn = gun_in_body(a)
					a._animate(dt)
				var sc: float = float(inn[0]) * 0.002 + float(inn[1]) * 10.0 + rr * 6.0 + ll * 4.0 if inn.size() > 1 else 99.0
				print("TUNE %s %s %s,%s,%s in%d/%.2f r%.2f l%.2f score %.2f %s" % [race, key, x, y, z, inn[0] if inn.size() > 1 else -1, inn[1] if inn.size() > 1 else 0.0, rr, ll, sc, inn[2] if inn.size() > 2 else ""])
				if sc < best_s:
					best_s = sc
					best = [x, y, z, rr, ll, inn]
	at.out("RESULT altune %s %s best %s" % [race, key, str(best)])
	at.get_tree().quit()


## The left hand's distance from its grip - or, a Ještěřan (its hand slides along), from the gun
## between the right grip and the left one.
static func _on_gun(hl: Vector3, g: Transform3D, grip: Array) -> float:
	var a0: Vector3 = (g * (grip[0] as Transform3D)).origin
	var a1: Vector3 = (g * (grip[1] as Transform3D)).origin
	var d := hl.distance_to(a1)
	var ab := a1 - a0
	if ab.length_squared() > 0.0001:
		var t := clampf((hl - a0).dot(ab) / ab.length_squared(), 0.0, 1.0)
		d = minf(d, hl.distance_to(a0 + ab * t))
	return d
