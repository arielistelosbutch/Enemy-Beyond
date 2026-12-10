class_name Casings
extends Node3D
## Vystřelené nábojnice (2026-12-09, Ari: „možná i vystřelené nábojnice ze zbraní“, „hlídej FPS“).
## Všechny nábojnice v misi jsou JEDNO kreslení: MultiMesh s kruhem MAX míst (nejstarší ležící
## zmizí, když vyletí nová). Letí jen pár desítek naráz (jednoduchá balistika, jeden paprsek dolů
## při vyhození = výška země, jeden odraz, pak leží). Bez stínu, vyhazují se jen do 35 m od kamery.
## Každý počítač kreslí sám z _shot_fx (nic po síti). Plazma a lasery nábojnice nemají,
## revolver je nechává v bubínku.

const MAX := 240
const SHOW_R := 35.0          # vyhazuje se jen u kamery blíž než tohle
## zbraň -> [poloměr, délka, barva, vzad od ústí, pozdě (pumpa / závěr)]
const KIND := {
	"rifle": [0.0065, 0.052, Color(0.85, 0.62, 0.28), 0.45, 0.0],
	"pistol": [0.0055, 0.024, Color(0.86, 0.66, 0.30), 0.10, 0.0],
	"sniper": [0.0065, 0.068, Color(0.84, 0.60, 0.26), 0.55, 0.55],
	"minigun": [0.0065, 0.052, Color(0.80, 0.58, 0.26), 0.35, 0.0],
	"autocannon": [0.0130, 0.105, Color(0.78, 0.55, 0.24), 0.55, 0.0],
	"shotgun": [0.0105, 0.060, Color(0.62, 0.10, 0.08), 0.42, 0.38],
}

var mm: MultiMesh
var _next := 0
var _fly := []        # [index, pos, vel, spin_axis, angle, ground, bounces, xf_scale]
var _ejects := 0
var last := Vector3.ZERO     # kde naposled dopadla (test)

static func of(mission: Node) -> Casings:
	if mission == null or not mission.is_inside_tree():
		return null
	var c := mission.get_node_or_null("Casings") as Casings
	if c == null:
		c = Casings.new()
		c.name = "Casings"
		mission.add_child(c)
	return c

static var _mesh: CylinderMesh

static func _shared_mesh() -> CylinderMesh:
	if _mesh == null:
		_mesh = CylinderMesh.new()
		_mesh.top_radius = 1.0
		_mesh.bottom_radius = 1.0
		_mesh.height = 1.0
		_mesh.radial_segments = 6
		_mesh.rings = 0
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.metallic = 0.75
		mat.roughness = 0.35
		_mesh.material = mat
	return _mesh

## Předehřátí (pod načítací obrazovkou): jedna nábojnice před kamerou na 0,4 s, ať se shader
## MultiMeshe přeloží teď a ne při prvním výstřelu (na RTX 3060 zásek 154 ms u kulometu).
static func warm(holder: Node3D) -> void:
	var w := MultiMesh.new()
	w.transform_format = MultiMesh.TRANSFORM_3D
	w.use_colors = true
	w.mesh = _shared_mesh()
	w.instance_count = 1
	w.set_instance_transform(0, Transform3D(Basis.from_scale(Vector3(0.006, 0.05, 0.006)), Vector3.ZERO))
	w.set_instance_color(0, Color(0.85, 0.62, 0.28))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = w
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(mi)
	mi.create_tween().tween_callback(mi.queue_free).set_delay(0.4)

func _ready() -> void:
	var mesh := _shared_mesh()
	mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = MAX
	mm.visible_instance_count = 0
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	set_process(false)

## Vyhoď nábojnici zbraně gun z výstřelu from -> to (from = ústí). Pozdní (pumpa, závěr) až po chvíli.
static func eject(mission: Node, gun: String, from: Vector3, to: Vector3, shooter_vel := Vector3.ZERO) -> void:
	if not KIND.has(gun):
		return
	var c := of(mission)
	if c == null:
		return
	var cam := c.get_viewport().get_camera_3d()
	if cam == null or cam.global_position.distance_to(from) > SHOW_R:
		return
	c._ejects += 1
	if gun == "minigun" and c._ejects % 2 == 1:
		return            # kulomet 20 ran za s: stačí každá druhá (v dávce to nikdo nespočítá)
	var k: Array = KIND[gun]
	var d := (to - from)
	d = d.normalized() if d.length() > 0.01 else Vector3.FORWARD
	var right := d.cross(Vector3.UP)
	right = right.normalized() if right.length() > 0.05 else Vector3.RIGHT
	var p := from - d * float(k[3]) + right * 0.05 + Vector3(0, 0.02, 0)
	var v := right * randf_range(1.8, 2.8) + Vector3.UP * randf_range(1.2, 2.0) - d * randf_range(0.2, 0.7) + shooter_vel * 0.8
	if gun == "minigun":
		v = right * randf_range(0.4, 1.0) + Vector3.DOWN * randf_range(0.5, 1.2)
	if float(k[4]) > 0.0:
		c.create_tween().tween_callback(c._add.bind(p, v, k)).set_delay(float(k[4]))
	else:
		c._add(p, v, k)

func _add(p: Vector3, v: Vector3, k: Array) -> void:
	var g := p.y - 3.0
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 3.0, Game.WORLD))
	if not hit.is_empty():
		g = hit.position.y
	var i := _next
	_next = (_next + 1) % MAX
	for f in _fly:
		if f[0] == i:
			_fly.erase(f)
			break
	mm.visible_instance_count = maxi(mm.visible_instance_count, i + 1)
	mm.set_instance_color(i, k[2])
	var sc := Vector3(float(k[0]), float(k[1]), float(k[0]))
	_fly.append([i, p, v, Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5).normalized(), randf() * TAU, g, 0, sc])
	_put(i, p, Basis(), sc)
	set_process(true)

func _put(i: int, p: Vector3, b: Basis, sc: Vector3) -> void:
	mm.set_instance_transform(i, Transform3D(b * Basis.from_scale(sc), p))

func _process(dt: float) -> void:
	dt = minf(dt, 0.05)
	var n := _fly.size() - 1
	while n >= 0:
		var f: Array = _fly[n]
		var v: Vector3 = f[2]
		v.y -= 9.8 * dt
		var p: Vector3 = f[1] + v * dt
		var ang: float = f[4] + dt * 28.0
		var r: float = float(f[7].x)
		if p.y <= float(f[5]) + r:
			p.y = float(f[5]) + r
			if int(f[6]) == 0 and v.length() > 1.0:
				v = Vector3(v.x * 0.35, -v.y * 0.3, v.z * 0.35)
				f[6] = 1
			else:
				# leží na boku, náhodně natočená
				var b := Basis(Vector3.UP, randf() * TAU) * Basis(Vector3.RIGHT, PI / 2)
				_put(int(f[0]), p, b, f[7])
				last = p
				_fly.remove_at(n)
				n -= 1
				continue
		f[1] = p
		f[2] = v
		f[4] = ang
		_put(int(f[0]), p, Basis(f[3], ang), f[7])
		n -= 1
	if _fly.is_empty():
		set_process(false)
