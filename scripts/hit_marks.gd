extends RefCounted
## (2026-12-10, Ari: „Ty první tři zní parádně“ – stopy zásahů do prostředí)
## Kulka (i brokovnice, kulomet, tlumič) nechá stopu podle toho, do čeho vletí:
##   omítka, beton, cihly, kámen  -> díra s odprýsklým okrajem a vlasovými prasklinami + obláček prachu a úlomky
##   dřevo (prkna, ploty, bedny, kmeny stromů) -> roztříštěná díra podél letokruhů + třísky
##   kov (auta, kontejnery, plech, trup UFO) -> důlek s lesklým okrajem + jiskry
##   sklo auta -> pavučinka prasklin kolem dírky (okna domů se rozbijí, ta nepraskají)
##   zem -> obláček podle povrchu (hlína, písek, sníh, tráva), v hlíně a písku malý důlek; voda cákne
##   balík sena -> obláček slámy
## Jen obraz: každý počítač si to kreslí sám ze stejné stopy výstřelu (player._pl_shot_fx), takže
## je to v co-opu u všech stejně a po síti nic nového. Obtisky na rozbitelných kusech, autech a
## stromech visí na nich (zmizí/padnou s nimi). Nejvýš MAX_MARKS obtisků na mapě (nejstarší zmizí),
## částice jsou z malé zásoby emitorů bez stínu. `--oldhits=1` vypne.
const MAX_MARKS := 140
const MAX_CRACKS := 40
const CRACKS_PER_CAR := 7
const SAME := 0.05                 # dva zásahy blíž = jen jeden obtisk
const FX_RANGE := 45.0             # částice jen do téhle vzdálenosti od kamery
const POOL := 6                    # emitorů od každého druhu
const MARK_FADE := [32.0, 8.0]     # obtisky mizí od 32 m

# druh obtisku podle povrchu
const MARK_OF := {"hard": "hole", "wood": "wood", "metal": "dent", "alien": "dent", "dirt": "divot", "sand": "divot"}
const PUFF := {   # barva prachu
	"hard": Color(0.66, 0.63, 0.58), "wood": Color(0.45, 0.37, 0.27), "metal": Color(0.5, 0.5, 0.5),
	"dirt": Color(0.36, 0.28, 0.2), "grass": Color(0.33, 0.29, 0.21), "sand": Color(0.82, 0.72, 0.52),
	"snow": Color(0.96, 0.97, 1.0), "straw": Color(0.86, 0.75, 0.42), "alien": Color(0.35, 0.38, 0.4)}
const CHIP := {"hard": Color(0.58, 0.56, 0.52), "wood": Color(0.55, 0.42, 0.26), "straw": Color(0.8, 0.68, 0.38)}
const TEX_TINT := {"brick": Color(0.9, 0.7, 0.62), "concrete": Color(0.85, 0.85, 0.85), "asphalt": Color(0.45, 0.45, 0.45),
	"rock": Color(0.75, 0.74, 0.72), "alien_rock": Color(0.55, 0.6, 0.62), "roof": Color(0.8, 0.62, 0.55)}

static var _tex := {}              # druh -> [albedo, normal, orm]
static var _crack_tex: ImageTexture
static var _glass_tris := {}       # Mesh -> PackedVector3Array (trojúhelníky skla auta)
static var _mats := {}

static func off() -> bool:
	return Game.cmd_arg("oldhits", "") == "1"

## Volá player._pl_shot_fx u kulek (ne plazma ani laser - ty mají propáleniny). snd = zvuk zbraně.
static func bullet(m: Node, from: Vector3, to: Vector3, snd: String) -> void:
	if off() or not (m is Node3D) or not m.is_inside_tree():
		return
	var dir := to - from
	if dir.length() < 0.05:
		return
	dir = dir.normalized()
	var space := (m as Node3D).get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(to - dir * 0.4, to + dir * 0.4, Game.WORLD | Game.GLASS | 2 | 4 | 8)
	var hit := space.intersect_ray(q)
	if hit.is_empty() or hit["collider"] == null:
		return
	var c: Object = hit["collider"]
	if c.has_method("is_alien") or c.has_method("is_player") or c.has_method("is_civilian"):
		return
	var p: Vector3 = hit["position"]
	var nrm: Vector3 = hit["normal"]
	if nrm.length() < 0.5:
		nrm = -dir
	var big: float = {"shotgun": 0.6, "sniper": 1.35, "magnum": 1.2, "autocannon": 1.8}.get(snd, 1.0)
	var cam := (m as Node3D).get_viewport().get_camera_3d()
	var near := cam == null or cam.global_position.distance_to(p) < FX_RANGE
	var holder: Node3D = m as Node3D
	var surf := ""
	var tex := ""
	var glanced := false
	# --- co to je ---
	if c.has_meta("break_kind"):
		var bk := String(c.get_meta("break_kind"))
		if bk == "glass":
			return                    # okno domu se rozbije (mission._break), stopa netřeba
		surf = {"metal": "metal", "wood": "wood", "crate": "wood", "brick": "hard"}.get(bk, "hard")
		if bk == "brick":
			tex = "brick"
		glanced = bk == "metal"         # jiskry už dělá player._glance
		holder = c as Node3D
	elif c.has_meta("wreck") and m.get("wreck"):
		var i := int(c.get_meta("wreck"))
		var w = m.wreck
		if i < 0 or i >= w.kind.size() or w.nodes[i] == null:
			return
		var wk := String(w.kind[i])
		holder = w.nodes[i]
		match wk:
			"car":
				if _car_glass(m, holder, to - dir * 0.6, dir, p, big, near):
					return
				surf = "metal"
			"tree":
				surf = "wood"
			"hay":
				if near:
					_fx(m, "dust", p, nrm, PUFF["straw"], 1.0)
					_fx(m, "chips", p, nrm, CHIP["straw"], 0.8)
				return
			_:
				return                # krávy, keře: bez stopy
	else:
		var r := _surf_of(c as Node, hit, m)
		surf = r[0]
		tex = r[1]
	if surf == "":
		return
	# --- obtisk ---
	var mk: String = MARK_OF.get(surf, "")
	if mk == "divot" and surf == "dirt" and nrm.y < 0.6:
		mk = "hole"                    # hliněná/skalní stěna
	if mk != "":
		_mark(m, holder, mk, p, nrm, big, tex, surf)
	# --- částice ---
	if not near:
		return
	match surf:
		"hard":
			_fx(m, "dust", p, nrm, PUFF["hard"] * TEX_TINT.get(tex, Color(1, 1, 1)), big)
			_fx(m, "chips", p, nrm, CHIP["hard"] * TEX_TINT.get(tex, Color(1, 1, 1)), big)
		"wood":
			_fx(m, "chips", p, nrm, CHIP["wood"], big)
			_fx(m, "dust", p, nrm, PUFF["wood"], big * 0.6)
		"metal", "alien":
			if not glanced:
				_fx(m, "sparks", p, nrm, Color(1.0, 0.75, 0.35), big)
		"water":
			_fx(m, "splash", p, Vector3.UP, Color(0.85, 0.9, 0.95), big)
		_:
			_fx(m, "dust", p, nrm, PUFF.get(surf, PUFF["dirt"]), big)

## [povrch, textura] z kolize (jako Game.impact_kind)
static func _surf_of(c: Node, hit: Dictionary, m: Node) -> Array:
	var n: Node = c
	for k in 3:
		if n == null:
			break
		if n.has_meta("surf"):
			return [String(n.get_meta("surf")), ""]
		if n.get_child_count() > 40:
			break
		for ch in n.get_children():
			if ch is MeshInstance3D and ch.material_override and ch.material_override.has_meta("tex"):
				var t := String(ch.material_override.get_meta("tex"))
				var sf: String = Game.TEX_SURFACE.get(t, "")
				if sf != "":
					return [sf, t]
		n = n.get_parent()
	if (hit["normal"] as Vector3).y > 0.6:
		return [Game.surface_at(m as Node3D, hit["position"], m.get("map") if m.get("map") is Dictionary else {}), ""]
	return ["hard", ""]

# ---- obtisky ----------------------------------------------------------------------------------
static func _mark(m: Node, holder: Node3D, mk: String, p: Vector3, nrm: Vector3, big: float, tex: String, surf: String) -> void:
	var list: Array = m.get_meta("hit_marks", [])
	for i in range(list.size() - 1, maxi(-1, list.size() - 12), -1):
		var o = list[i]
		if is_instance_valid(o) and (o as Node3D).global_position.distance_to(p) < SAME * big:
			return
	var t: Array = _textures(mk)
	var r: float = {"hole": 0.075, "wood": 0.09, "dent": 0.065, "divot": 0.11}[mk] * big * randf_range(0.85, 1.15)
	var d: Decal = null
	if list.size() >= MAX_MARKS:
		var old = list.pop_front()
		if is_instance_valid(old):
			d = old
			d.get_parent().remove_child(d)
	if d == null:
		d = Decal.new()
		d.name = "HitMark"
		d.cull_mask = 1
		d.distance_fade_enabled = true
		d.distance_fade_begin = MARK_FADE[0]
		d.distance_fade_length = MARK_FADE[1]
		d.upper_fade = 0.1
		d.lower_fade = 0.2
		d.normal_fade = 0.35
	d.size = Vector3(r * 2.0, 0.12, r * 2.0)
	d.texture_albedo = t[0]
	d.texture_normal = t[1]
	d.texture_orm = t[2]
	d.albedo_mix = 1.0
	var tint: Color = Color(1, 1, 1)
	if mk == "hole":
		tint = TEX_TINT.get(tex, Color(1, 1, 1))
	elif mk == "divot":
		tint = {"sand": Color(1.6, 1.4, 1.1)}.get(surf, Color(1, 1, 1))
	elif mk == "dent" and surf == "alien":
		tint = Color(0.6, 0.72, 0.75)
	d.modulate = Color(tint.r, tint.g, tint.b, 1.0)
	holder.add_child(d)
	var up := nrm.normalized()
	var side := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.9 else Vector3.RIGHT).normalized()
	var b := Basis(side, up, side.cross(up))
	if mk == "wood":
		# třísky podél letokruhů: svisle na stěně/kmeni, na podlaze podle prken (osa x)
		var grain := Vector3.UP if absf(up.y) < 0.7 else Vector3.RIGHT
		var z := grain - up * grain.dot(up)
		if z.length() > 0.1:
			z = z.normalized()
			var x := up.cross(z).normalized()
			b = Basis(x, up, z).rotated(up, randf_range(-0.15, 0.15))
		else:
			b = b.rotated(up, randf() * TAU)
	else:
		b = b.rotated(up, randf() * TAU)
	d.global_transform = Transform3D(b, p + up * 0.015)
	list.append(d)
	m.set_meta("hit_marks", list)

static func _textures(mk: String) -> Array:
	if not _tex.has(mk):
		match mk:
			"hole": _tex[mk] = _make_hole(11)
			"wood": _tex[mk] = _make_wood(23)
			"dent": _tex[mk] = _make_dent(37)
			_: _tex[mk] = _make_divot(41)
	return _tex[mk]

## výška -> normálová mapa (RGB, osa Y nahoru jako OpenGL)
static func _normals(h: PackedFloat32Array, S: int, k: float) -> ImageTexture:
	var img := Image.create(S, S, false, Image.FORMAT_RGB8)
	for y in S:
		for x in S:
			var hl := h[y * S + maxi(x - 1, 0)]
			var hr := h[y * S + mini(x + 1, S - 1)]
			var hu := h[maxi(y - 1, 0) * S + x]
			var hd := h[mini(y + 1, S - 1) * S + x]
			var nv := Vector3((hl - hr) * k, (hd - hu) * k, 1.0).normalized()
			img.set_pixel(x, y, Color(nv.x * 0.5 + 0.5, nv.y * 0.5 + 0.5, nv.z * 0.5 + 0.5))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _orm(S: int, f: Callable) -> ImageTexture:
	var img := Image.create(S, S, false, Image.FORMAT_RGB8)
	for y in S:
		for x in S:
			img.set_pixel(x, y, f.call(x, y))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

static func _noise(sd: int, fr: float) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = sd
	n.frequency = fr
	n.fractal_octaves = 3
	return n

## díra v omítce/betonu: tmavý střed, odprýsklý světlejší kráter, vlasové praskliny, prach kolem
static func _make_hole(sd: int) -> Array:
	var S := 64
	var n := _noise(sd, 0.12)
	var rng := RandomNumberGenerator.new()
	rng.seed = sd
	var cracks := []
	for k in rng.randi_range(2, 4):
		cracks.append([rng.randf() * TAU, rng.randf_range(0.55, 0.95)])
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	var h := PackedFloat32Array()
	h.resize(S * S)
	for y in S:
		for x in S:
			var u := (x + 0.5) / S * 2.0 - 1.0
			var v := (y + 0.5) / S * 2.0 - 1.0
			var r := sqrt(u * u + v * v)
			var nz := n.get_noise_2d(x, y) * 0.5 + 0.5
			var rr := r + (nz - 0.5) * 0.3
			var col := Color(0, 0, 0, 0)
			var hh := 0.0
			if rr < 0.15:
				col = Color(0.04, 0.035, 0.03, 1.0)
				hh = -1.0
			elif rr < 0.4:
				var g := lerpf(0.4, 0.74, smoothstep(0.15, 0.38, rr)) + (nz - 0.5) * 0.14
				col = Color(g, g * 0.97, g * 0.92, 0.92 * (1.0 - smoothstep(0.3, 0.4, rr) * 0.5))
				hh = -lerpf(0.85, 0.0, smoothstep(0.15, 0.4, rr))
			else:
				var a := (1.0 - smoothstep(0.4, 1.0, rr)) * 0.2 * nz
				col = Color(0.2, 0.19, 0.18, a)
			var ang := atan2(v, u)
			for cr in cracks:
				var da := absf(wrapf(ang - cr[0] + sin(r * 9.0 + cr[0]) * 0.12, -PI, PI))
				if r > 0.3 and r < cr[1] and da * r < 0.014:
					var ca: float = 0.5 * (1.0 - r / float(cr[1]))
					col = Color(0.08, 0.075, 0.07, maxf(col.a, ca))
					hh = minf(hh, -0.25)
			img.set_pixel(x, y, col)
			h[y * S + x] = hh
	img.generate_mipmaps()
	var alb := ImageTexture.create_from_image(img)
	return [alb, _normals(h, S, 3.0), _orm(S, func(x, y): return Color(1.0, 0.95, 0.0))]

## díra ve dřevě: protáhlá podél letokruhů (osa z obtisku), kolem rozštípnuté světlé třísky
static func _make_wood(sd: int) -> Array:
	var S := 64
	var n := _noise(sd, 0.09)
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	var h := PackedFloat32Array()
	h.resize(S * S)
	for y in S:
		for x in S:
			var u := (x + 0.5) / S * 2.0 - 1.0
			var v := (y + 0.5) / S * 2.0 - 1.0
			var e := sqrt(u * u * 4.0 + v * v * 0.9)
			var nz := n.get_noise_2d(x * 3.0 + 17.0, y * 0.35 + 5.0) * 0.5 + 0.5      # vlákna podél v
			var col := Color(0, 0, 0, 0)
			var hh := 0.0
			if e < 0.2 + (nz - 0.5) * 0.08:
				col = Color(0.05, 0.035, 0.02, 1.0)
				hh = -1.0
			else:
				var reach := 0.42 + nz * 0.45 + (0.12 if v > 0.0 else -0.05)
				if e < reach and nz > 0.42:
					var g := 0.38 + nz * 0.3
					col = Color(g, g * 0.8, g * 0.55, 0.88 * (1.0 - smoothstep(reach - 0.2, reach, e)))
					hh = 0.35 * nz
				elif e < 0.75:
					col = Color(0.15, 0.1, 0.06, 0.25 * (1.0 - e / 0.75))
			img.set_pixel(x, y, col)
			h[y * S + x] = hh
	img.generate_mipmaps()
	return [ImageTexture.create_from_image(img), _normals(h, S, 2.5), _orm(S, func(x, y): return Color(1.0, 0.9, 0.0))]

## důlek v kovu: díra, kolem lesklý odřený kov bez barvy, slabě začouzený okraj
static func _make_dent(sd: int) -> Array:
	var S := 64
	var n := _noise(sd, 0.15)
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	var orm := Image.create(S, S, false, Image.FORMAT_RGB8)
	var h := PackedFloat32Array()
	h.resize(S * S)
	for y in S:
		for x in S:
			var u := (x + 0.5) / S * 2.0 - 1.0
			var v := (y + 0.5) / S * 2.0 - 1.0
			var r := sqrt(u * u + v * v)
			var nz := n.get_noise_2d(x, y) * 0.5 + 0.5
			var rr := r + (nz - 0.5) * 0.18
			var col := Color(0, 0, 0, 0)
			var o := Color(1.0, 0.6, 0.0)
			var hh := 0.0
			if rr < 0.2:
				col = Color(0.03, 0.03, 0.03, 1.0)
				hh = -1.0
			elif rr < 0.56:
				var g := 0.8 + (nz - 0.5) * 0.15
				col = Color(g, g, g * 1.02, 0.97)
				o = Color(1.0, 0.35, 0.55)
				hh = -lerpf(0.9, 0.0, smoothstep(0.2, 0.5, rr)) + 0.25 * exp(-pow((rr - 0.46) / 0.05, 2.0))
			else:
				col = Color(0.08, 0.07, 0.06, 0.35 * (1.0 - smoothstep(0.5, 1.0, rr)) * nz)
			img.set_pixel(x, y, col)
			orm.set_pixel(x, y, o)
			h[y * S + x] = hh
	img.generate_mipmaps()
	orm.generate_mipmaps()
	return [ImageTexture.create_from_image(img), _normals(h, S, 3.0), ImageTexture.create_from_image(orm)]

## důlek v hlíně/písku: rozhozená tmavší hlína
static func _make_divot(sd: int) -> Array:
	var S := 64
	var n := _noise(sd, 0.2)
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	var h := PackedFloat32Array()
	h.resize(S * S)
	for y in S:
		for x in S:
			var u := (x + 0.5) / S * 2.0 - 1.0
			var v := (y + 0.5) / S * 2.0 - 1.0
			var r := sqrt(u * u + v * v)
			var nz := n.get_noise_2d(x, y) * 0.5 + 0.5
			var a := 0.0
			if r < 0.3:
				a = 0.85
			else:
				a = clampf((nz - 0.45) * 3.0, 0.0, 1.0) * (1.0 - smoothstep(0.3, 1.0, r))
			img.set_pixel(x, y, Color(0.16, 0.12, 0.09, a))
			h[y * S + x] = -0.6 * (1.0 - smoothstep(0.0, 0.35, r)) + 0.2 * exp(-pow((r - 0.42) / 0.1, 2.0))
	img.generate_mipmaps()
	return [ImageTexture.create_from_image(img), _normals(h, S, 2.0), _orm(S, func(x, y): return Color(1.0, 1.0, 0.0))]

# ---- sklo aut --------------------------------------------------------------------------------
## Pavučinka prasklin: Decal se na průhledné sklo nekreslí, takže je to vlastní čtverec na skle.
static func _car_glass(m: Node, car: Node3D, a: Vector3, dir: Vector3, hitp: Vector3, big: float, near: bool) -> bool:
	var best := INF
	var bp := Vector3.ZERO
	var bn := Vector3.ZERO
	var bmi: MeshInstance3D = null
	var lim := a.distance_to(hitp) + 0.35
	for mi in car.find_children("*", "MeshInstance3D", true, false):
		var tris := _glass_of((mi as MeshInstance3D).mesh)
		if tris.is_empty():
			continue
		var inv: Transform3D = (mi as MeshInstance3D).global_transform.affine_inverse()
		var la := inv * a
		var ld := (inv.basis * dir).normalized()
		for t in range(0, tris.size(), 3):
			var r = Geometry3D.ray_intersects_triangle(la, ld, tris[t], tris[t + 1], tris[t + 2])
			if r == null:
				continue
			var gp: Vector3 = (mi as MeshInstance3D).global_transform * (r as Vector3)
			var dd := a.distance_to(gp)
			if dd < best and dd < lim:
				best = dd
				bp = gp
				var tn := (tris[t + 1] - tris[t]).cross(tris[t + 2] - tris[t])
				bn = ((mi as MeshInstance3D).global_transform.basis * tn).normalized()
				bmi = mi
	if bmi == null:
		return false
	if bn.dot(dir) > 0.0:
		bn = -bn
	var mine: Array = car.get_meta("hm_cracks", [])
	for o in mine:
		if is_instance_valid(o) and (o as Node3D).global_position.distance_to(bp) < 0.07:
			return true
	if mine.size() >= CRACKS_PER_CAR:
		var o0 = mine.pop_front()
		if is_instance_valid(o0):
			o0.queue_free()
	var all: Array = m.get_meta("hm_cracks", [])
	all = all.filter(func(o): return is_instance_valid(o))
	if all.size() >= MAX_CRACKS:
		var o1 = all.pop_front()
		if is_instance_valid(o1):
			o1.queue_free()
	var q := MeshInstance3D.new()
	q.name = "GlassCrack"
	var qm := QuadMesh.new()
	var s := 0.34 * clampf(big, 0.7, 1.4) * randf_range(0.85, 1.2)
	qm.size = Vector2(s, s)
	q.mesh = qm
	q.material_override = _crack_mat()
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	q.layers = 1
	bmi.add_child(q)
	var z := bn
	var x := z.cross(Vector3.UP if absf(z.y) < 0.9 else Vector3.RIGHT).normalized()
	var b := Basis(x, z.cross(x), z).rotated(z, randf() * TAU)
	q.global_transform = Transform3D(b, bp + bn * 0.004)
	mine.append(q)
	all.append(q)
	car.set_meta("hm_cracks", mine)
	m.set_meta("hm_cracks", all)
	if near:
		_fx(m, "glass", bp, bn, Color(0.85, 0.92, 1.0), 0.8)
	return true

## trojúhelníky povrchů s materiálem VCarGlass (v souřadnicích sítě), cache na síť
static func _glass_of(mesh: Mesh) -> PackedVector3Array:
	if mesh == null:
		return PackedVector3Array()
	if _glass_tris.has(mesh):
		return _glass_tris[mesh]
	var out := PackedVector3Array()
	for si in mesh.get_surface_count():
		var mat := mesh.surface_get_material(si)
		if mat == null or mat.resource_name != "VCarGlass":
			continue
		var arr := mesh.surface_get_arrays(si)
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ix = arr[Mesh.ARRAY_INDEX]
		if ix is PackedInt32Array and ix.size() > 0:
			for k in ix:
				out.append(vs[k])
		else:
			out.append_array(vs)
	_glass_tris[mesh] = out
	return out

static func _crack_mat() -> StandardMaterial3D:
	if _mats.has("crack"):
		return _mats["crack"]
	if _crack_tex == null:
		_crack_tex = _make_crack(53)
	var mt := StandardMaterial3D.new()
	mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mt.albedo_texture = _crack_tex
	mt.albedo_color = Color(0.92, 0.95, 1.0, 1.0)
	mt.roughness = 0.15
	mt.metallic_specular = 0.8
	mt.cull_mode = BaseMaterial3D.CULL_DISABLED
	mt.disable_receive_shadows = true
	_mats["crack"] = mt
	return mt

static func _line(img: Image, a: Vector2, b: Vector2, al: float) -> void:
	var n := int(maxf(absf(b.x - a.x), absf(b.y - a.y))) + 1
	var S := img.get_width()
	for i in n + 1:
		var p := a.lerp(b, float(i) / n)
		var x := int(p.x)
		var y := int(p.y)
		if x < 0 or y < 0 or x >= S or y >= S:
			continue
		var c := img.get_pixel(x, y)
		img.set_pixel(x, y, Color(1, 1, 1, maxf(c.a, al)))

static func _make_crack(sd: int) -> ImageTexture:
	var S := 128
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = sd
	var c := Vector2(S / 2.0, S / 2.0)
	# rozdrcený kroužek kolem dírky, dírka sama tmavá
	for y in S:
		for x in S:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
			if d < 2.5:
				img.set_pixel(x, y, Color(0.1, 0.1, 0.12, 0.9))
			elif d < 8.0 and rng.randf() < 0.75 - d * 0.06:
				img.set_pixel(x, y, Color(1, 1, 1, rng.randf_range(0.45, 0.85)))
	# paprsky
	var rays := []
	var k := rng.randi_range(9, 12)
	for i in k:
		var ang := TAU * (i + rng.randf_range(-0.3, 0.3)) / k
		var ln := rng.randf_range(34.0, 62.0)
		var pts := [c + Vector2.from_angle(ang) * 5.0]
		var r := 5.0
		while r < ln:
			r += rng.randf_range(4.0, 9.0)
			pts.append(c + Vector2.from_angle(ang + rng.randf_range(-0.07, 0.07)) * minf(r, ln))
		for j in pts.size() - 1:
			_line(img, pts[j], pts[j + 1], 0.75 * (1.0 - float(j) / pts.size() * 0.5))
		rays.append([ang, ln])
	# soustředné praskliny mezi paprsky
	for ring in [rng.randf_range(14.0, 19.0), rng.randf_range(27.0, 34.0)]:
		for i in k:
			if rng.randf() < 0.3:
				continue
			var a0: float = rays[i][0]
			var a1: float = rays[(i + 1) % k][0]
			if a1 < a0:
				a1 += TAU
			if ring > minf(rays[i][1], rays[(i + 1) % k][1]):
				continue
			var p0: Vector2 = c + Vector2.from_angle(a0) * ring * rng.randf_range(0.9, 1.1)
			var p1: Vector2 = c + Vector2.from_angle(a1) * ring * rng.randf_range(0.9, 1.1)
			var mid: Vector2 = c + Vector2.from_angle((a0 + a1) * 0.5) * ring * rng.randf_range(0.85, 1.05)
			_line(img, p0, mid, 0.5)
			_line(img, mid, p1, 0.5)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

# ---- částice ---------------------------------------------------------------------------------
## Zásoba emitorů na misi (meta "hm_fx"): druh -> [CPUParticles3D…], pouští se dokola.
static func _fx(m: Node, what: String, p: Vector3, nrm: Vector3, col: Color, s: float) -> void:
	var pools: Dictionary = m.get_meta("hm_fx", {})
	if not pools.has(what):
		pools[what] = []
		m.set_meta("hm_fx", pools)
	var arr: Array = pools[what]
	var idx: int = int(m.get_meta("hm_i_" + what, 0))
	var e: CPUParticles3D = null
	if arr.size() < POOL:
		e = _emitter(what)
		m.add_child(e)
		arr.append(e)
		idx = arr.size() - 1
	else:
		idx = (idx + 1) % arr.size()
		e = arr[idx]
		if not is_instance_valid(e):
			e = _emitter(what)
			m.add_child(e)
			arr[idx] = e
	m.set_meta("hm_i_" + what, idx)
	e.global_position = p + nrm * 0.03
	e.direction = nrm
	e.color = col
	e.scale_amount_min = 0.7 * s
	e.scale_amount_max = 1.2 * s
	e.restart()
	e.emitting = true

static func _emitter(what: String) -> CPUParticles3D:
	var e := CPUParticles3D.new()
	e.name = "HitFx_" + what
	e.one_shot = true
	e.emitting = false
	e.local_coords = false
	e.explosiveness = 0.95
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	e.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	e.emission_sphere_radius = 0.02
	match what:
		"dust":
			e.amount = 9
			e.lifetime = 0.9
			e.spread = 40.0
			e.initial_velocity_min = 0.6
			e.initial_velocity_max = 2.4
			e.gravity = Vector3(0, -0.6, 0)
			e.damping_min = 2.5
			e.damping_max = 4.0
			e.mesh = _quad(0.14)
			(e.mesh as QuadMesh).material = _mat("dust")
			e.scale_amount_curve = _curve([Vector2(0, 0.4), Vector2(0.3, 1.0), Vector2(1, 1.6)])
			e.color_ramp = _fade([0.55, 0.3, 0.0])
		"chips":
			e.amount = 6
			e.lifetime = 0.8
			e.spread = 50.0
			e.initial_velocity_min = 2.0
			e.initial_velocity_max = 4.5
			e.gravity = Vector3(0, -9.8, 0)
			e.angular_velocity_min = -720.0
			e.angular_velocity_max = 720.0
			var bm := BoxMesh.new()
			bm.size = Vector3(0.018, 0.008, 0.03)
			bm.material = _mat("chips")
			e.mesh = bm
		"sparks":
			e.amount = 10
			e.lifetime = 0.28
			e.spread = 55.0
			e.initial_velocity_min = 3.5
			e.initial_velocity_max = 8.0
			e.gravity = Vector3(0, -9.8, 0)
			e.particle_flag_align_y = true
			var sm := BoxMesh.new()
			sm.size = Vector3(0.006, 0.07, 0.006)
			sm.material = _mat("sparks")
			e.mesh = sm
			e.color_ramp = _fade([1.0, 0.8, 0.0])
		"splash":
			e.amount = 12
			e.lifetime = 0.6
			e.spread = 18.0
			e.initial_velocity_min = 1.8
			e.initial_velocity_max = 3.8
			e.gravity = Vector3(0, -9.8, 0)
			e.mesh = _quad(0.05)
			(e.mesh as QuadMesh).material = _mat("dust")
			e.color_ramp = _fade([0.8, 0.6, 0.0])
		"glass":
			e.amount = 7
			e.lifetime = 0.6
			e.spread = 45.0
			e.initial_velocity_min = 1.0
			e.initial_velocity_max = 2.6
			e.gravity = Vector3(0, -9.8, 0)
			e.angular_velocity_min = -900.0
			e.angular_velocity_max = 900.0
			var gm := BoxMesh.new()
			gm.size = Vector3(0.012, 0.002, 0.012)
			gm.material = _mat("shard")
			e.mesh = gm
	return e

static func _quad(s: float) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(s, s)
	return q

static func _curve(pts: Array) -> Curve:
	var c := Curve.new()
	c.max_value = 2.0
	for pt in pts:
		c.add_point(pt)
	return c

static func _fade(al: Array) -> Gradient:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, al[0]))
	g.set_color(1, Color(1, 1, 1, al[2]))
	g.add_point(0.4, Color(1, 1, 1, al[1]))
	return g

static func _mat(what: String) -> StandardMaterial3D:
	if _mats.has(what):
		return _mats[what]
	var mt := StandardMaterial3D.new()
	mt.vertex_color_use_as_albedo = true
	match what:
		"dust":
			mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mt.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			mt.albedo_texture = _soft_dot()
			mt.roughness = 1.0
			mt.disable_receive_shadows = true
		"chips":
			mt.roughness = 0.9
		"sparks":
			mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mt.albedo_color = Color(2.4, 1.7, 0.9)
			mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		"shard":
			mt.vertex_color_use_as_albedo = false
			mt.albedo_color = Color(0.8, 0.9, 1.0, 0.6)
			mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mt.roughness = 0.05
			mt.metallic_specular = 1.0
	_mats[what] = mt
	return mt

static func _soft_dot() -> ImageTexture:
	var S := 32
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	var n := _noise(5, 0.25)
	for y in S:
		for x in S:
			var u := (x + 0.5) / S * 2.0 - 1.0
			var v := (y + 0.5) / S * 2.0 - 1.0
			var r := sqrt(u * u + v * v)
			var a := clampf(1.0 - r, 0.0, 1.0)
			a = a * a * (0.6 + 0.4 * (n.get_noise_2d(x, y) * 0.5 + 0.5))
			img.set_pixel(x, y, Color(1, 1, 1, a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

## Pod načítací obrazovkou: textury, materiály a shadery, ať první výstřel nesekne.
static func warm(holder: Node3D) -> void:
	if off():
		return
	for mk in ["hole", "wood", "dent", "divot"]:
		var t: Array = _textures(mk)
		var d := Decal.new()
		d.size = Vector3(0.05, 0.05, 0.05)
		d.texture_albedo = t[0]
		d.texture_normal = t[1]
		d.texture_orm = t[2]
		holder.add_child(d)
		d.create_tween().tween_callback(d.queue_free).set_delay(0.4)
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.02, 0.02)
	q.mesh = qm
	q.material_override = _crack_mat()
	holder.add_child(q)
	q.create_tween().tween_callback(q.queue_free).set_delay(0.4)
	for w in ["dust", "chips", "sparks", "splash", "glass"]:
		var e := _emitter(w)
		holder.add_child(e)
		e.scale_amount_min = 0.05
		e.scale_amount_max = 0.05
		e.emitting = true
		e.create_tween().tween_callback(e.queue_free).set_delay(0.5)

# ---- rozbité okno: střepy zůstanou v rámu ---------------------------------------------------------
## (10. 12.) Sklo oken a výloh se rozbije první ranou (je to kryt a výhled, to se nemění). Aby bylo
## vidět, že tu sklo bylo, zůstanou po obvodu rámu zubaté střepy s prasklinami. Jen vzhled, bez
## kolize, každý počítač si je vymyslí sám (volá mission._pl_break z rpc _break).
const MAX_PANES := 90
const SHARD_STEP := [0.07, 0.17]   # rozestup zubů po obvodu (m)

static func pane_broke(m: Node, n: Node3D, sz: Vector3, mat: Material) -> void:
	if off() or n == null or not is_instance_valid(n):
		return
	# tenká osa = normála skla; u = delší ze zbylých dvou, v = kratší
	var ax := [Vector3.RIGHT, Vector3.UP, Vector3.BACK]
	var dims := [sz.x, sz.y, sz.z]
	var thin := 0
	for i in 3:
		if dims[i] < dims[thin]:
			thin = i
	var rest := [0, 1, 2]
	rest.erase(thin)
	var ui: int = rest[0]
	var vi: int = rest[1]
	var hu: float = dims[ui] / 2.0
	var hv: float = dims[vi] / 2.0
	if hu < 0.12 or hv < 0.12:
		return
	var U: Vector3 = ax[ui]
	var V: Vector3 = ax[vi]
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var deep := minf(hu, hv)
	# obvod po směru: dolní hrana, pravá, horní, levá (v rovině u/v)
	var corners := [Vector2(-hu, -hv), Vector2(hu, -hv), Vector2(hu, hv), Vector2(-hu, hv)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lines := SurfaceTool.new()
	lines.begin(Mesh.PRIMITIVE_LINES)
	var tri := 0
	for e in 4:
		var a: Vector2 = corners[e]
		var b: Vector2 = corners[(e + 1) % 4]
		var inward: Vector2 = (-(a + b) / 2.0).normalized()
		inward = Vector2(signf(inward.x) if absf(inward.x) > 0.5 else 0.0, signf(inward.y) if absf(inward.y) > 0.5 else 0.0)
		var ln := a.distance_to(b)
		# vnitřní lomená čára: souvislý zubatý okraj střepů, v rozích hlubší, občas dlouhý hrot
		var t := 0.0
		var pe := a
		var pin := a + inward * (0.05 + deep * 0.28)
		while t < ln - 0.01:
			t = minf(ln, t + rng.randf_range(SHARD_STEP[0], SHARD_STEP[1]))
			var ne := a.lerp(b, t / ln)
			var corner_k := 1.0 - minf(t, ln - t) / maxf(ln * 0.5, 0.01)
			var d := 0.02 + deep * (rng.randf_range(0.02, 0.22) + corner_k * corner_k * corner_k * 0.3)
			var nin := ne + inward * d
			if t >= ln - 0.01:
				nin = ne + inward * (0.05 + deep * 0.28)
			# pás mezi hranou rámu a zubatou čárou
			for q in [pe, ne, nin, pe, nin, pin]:
				st.add_vertex(U * q.x + V * q.y)
			tri += 2
			# občas dlouhý hrot do otvoru
			if rng.randf() < 0.16:
				var mid := pin.lerp(nin, 0.5)
				var tip := mid + inward * deep * rng.randf_range(0.25, 0.55) + (nin - pin).normalized() * rng.randf_range(-0.05, 0.05)
				for q in [pin, nin, tip]:
					st.add_vertex(U * q.x + V * q.y)
				tri += 1
				lines.add_vertex(U * pin.x + V * pin.y); lines.add_vertex(U * tip.x + V * tip.y)
				lines.add_vertex(U * tip.x + V * tip.y); lines.add_vertex(U * nin.x + V * nin.y)
			else:
				lines.add_vertex(U * pin.x + V * pin.y); lines.add_vertex(U * nin.x + V * nin.y)
			# prasklina od zubu k rámu
			if rng.randf() < 0.3:
				lines.add_vertex(U * nin.x + V * nin.y)
				var ed := pe.lerp(ne, rng.randf())
				lines.add_vertex(U * ed.x + V * ed.y)
			pe = ne
			pin = nin
	if tri == 0:
		return
	st.generate_normals()
	var mesh := st.commit()
	var root := Node3D.new()
	root.name = "Shards"
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _shard_mat(mat)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)
	var lm := MeshInstance3D.new()
	lm.mesh = lines.commit()
	lm.material_override = _shard_line_mat()
	lm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(lm)
	m.add_child(root)
	root.global_transform = n.global_transform
	mi.visibility_range_end = 60.0
	lm.visibility_range_end = 40.0
	var list: Array = m.get_meta("hm_panes") if m.has_meta("hm_panes") else []
	list.append(root)
	while list.size() > MAX_PANES:
		var o = list.pop_front()
		if is_instance_valid(o):
			(o as Node).queue_free()
	m.set_meta("hm_panes", list)

static func _shard_mat(base: Material) -> Material:
	if _mats.has("shard"):
		return _mats["shard"]
	var s := StandardMaterial3D.new()
	s.albedo_color = Color(0.62, 0.74, 0.82, 0.34)
	if base is BaseMaterial3D:
		var c: Color = (base as BaseMaterial3D).albedo_color
		s.albedo_color = Color(c.r * 0.9, c.g * 0.95, c.b, clampf(c.a + 0.3, 0.5, 0.62))
	s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	s.cull_mode = BaseMaterial3D.CULL_DISABLED
	s.roughness = 0.05
	s.metallic_specular = 0.9
	_mats["shard"] = s
	return s

static func _shard_line_mat() -> Material:
	if _mats.has("shard_line"):
		return _mats["shard_line"]
	var s := StandardMaterial3D.new()
	s.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	s.albedo_color = Color(0.78, 0.86, 0.9, 0.38)
	s.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mats["shard_line"] = s
	return s
