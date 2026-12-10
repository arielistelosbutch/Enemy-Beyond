extends Node
## (2026-12-10, Ari: „všechno teď vypadá tak hrozně hezky a čistě, vyžehleně, jenže realita taková
## není, co takhle nějaké random špíny na budovy, taková špinavost prostředí“) EnvGrime: the dirt of the
## years on the town and the village - only a look, nothing over the network (every machine builds the
## same from the same map). The world shaders draw it (grime_on in world.gdshader and world_metal.gdshader):
##  - outside walls: rising damp and splashed mud at the foot, rain streaks running down from the wall
##    tops and eaves, a run-off stain under the roof, big weathered patches, moss in the damp;
##  - what faces up: stains and old puddle marks on pavements, yards and flat roofs, moss and lichen on
##    the tiles; dust laid over everything in the desert and the dry steppe;
##  - inside: only a light grime, darker low on the walls.
## Outside or inside is told by a map of the sky (the height of the highest solid thing over every half
## metre - the same rays as SnowCover's, on a snow map its map is taken). Each material says how much it
## takes (GRIME: plaster a lot, wallpaper little, the alien ships and nature nothing). The colours by
## the climate (damp and green in the temperate, sandy dust in the desert, dark in the snow).
## FPS: a few texture reads more in the world shader; the map is built during the briefing.
## --oldgrime=1: none of it (A/B).

const CELL := 0.5
const ROWS_PER_FRAME := 24

## The textures of the world (Game.mat, meta "tex") and how much grime each takes.
const GRIME := {
	"plaster": 1.0, "brick": 0.85, "concrete": 0.95, "planks": 0.7, "barn": 0.7, "corrugated": 0.85,
	"roof": 0.8, "asphalt": 0.55, "tiles": 0.45, "wallpaper": 0.45, "metal": 0.6, "fence": 0.55,
	"container_blue": 0.8, "container_green": 0.8, "container_red": 0.8,
}
## The materials of the models (by their name in the .glb, Game._restyle) - a copy of the colour
## material with grime, so the same colour on a person stays clean.
const GRIME_MODEL := {
	"VPlaster": 1.0, "VPlasterDirty": 1.0, "VBrick": 0.85, "VRoofTile": 0.8, "VRoofTileDark": 0.8,
	"VStone": 0.6, "VStoneDark": 0.6, "VWood": 0.6, "VDarkWood": 0.6, "VGreyWood": 0.6, "WOldWood": 0.6,
	"VMetal": 0.55, "VMetalDark": 0.5, "VIron": 0.55, "VRust": 0.4, "WWhitePaint": 0.7,
	"WConcrete": 0.9, "WConcreteDark": 0.8, "VRedPaint": 0.6, "VGreenPaint": 0.6, "VBluePaint": 0.6,
	"VCarBeige": 0.45, "VCarBlue": 0.45, "VCarRed": 0.45, "VGalvanized": 0.6,
}
const METALS := ["metal", "corrugated", "container_blue", "container_green", "container_red"]

## The colours by the climate: [dark (multiply), moss (multiply), dust (laid over), moss k, dust k, strength]
const CLIMATE := {
	"temperate": [Color(0.46, 0.45, 0.4), Color(0.62, 0.72, 0.46), Color(0.55, 0.5, 0.42), 1.0, 0.25, 1.0],
	"tropic": [Color(0.42, 0.46, 0.38), Color(0.55, 0.72, 0.42), Color(0.5, 0.46, 0.36), 1.4, 0.2, 1.1],
	"dry": [Color(0.58, 0.52, 0.44), Color(0.8, 0.8, 0.6), Color(0.78, 0.66, 0.48), 0.35, 0.8, 0.9],
	"desert": [Color(0.62, 0.55, 0.45), Color(1.0, 1.0, 1.0), Color(0.84, 0.72, 0.52), 0.0, 1.0, 0.9],
	"snow": [Color(0.44, 0.44, 0.46), Color(0.7, 0.76, 0.62), Color(0.5, 0.48, 0.45), 0.6, 0.15, 0.9],
}

var m: Node
var mroot: Node3D
var size := 84.0
var nx := 0
var nz := 0
var top := PackedFloat32Array()
var ready_done := false
var build_ms := 0.0
var n_mats := 0
var _tex: Texture2D
var _mats: Array = []
var _rect := Vector4()
var _clim: Array = CLIMATE["temperate"]

static func wanted(mission: Node) -> bool:
	if Game.cmd_arg("oldgrime", "") == "1":
		return false
	var t := String(Net.mission_params.get("type", Game.cmd_arg("mtype", "")))
	if t in ["mars", "home", "alienbase", "base"] or Net.mission_params.has("base"):
		return false
	return String(mission.map.get("terrain", "")) != "mars"

func setup(mission: Node) -> void:
	m = mission
	name = "EnvGrime"
	mroot = m.find_child("Nav", true, false) as Node3D
	size = float(m.map.get("size", 84.0))
	nx = int(ceil(size / CELL)) + 1
	nz = nx
	var terr := String(m.map.get("terrain", "temperate"))
	_clim = CLIMATE.get(terr, CLIMATE["temperate"])
	_rect = Vector4(-CELL / 2.0, -CELL / 2.0, 1.0 / (nx * CELL), 1.0 / (nz * CELL))
	_build.call_deferred()

func _build() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	if mroot == null:
		return
	var t0 := Time.get_ticks_usec()
	var spent := 0.0
	# on a snow map SnowCover casts the same rays: wait for its map and take it
	var sc = m.get("snow")
	if sc != null and is_instance_valid(sc):
		while not sc.ready_done:
			await get_tree().process_frame
			if not is_instance_valid(sc) or not is_instance_valid(mroot):
				return
		t0 = Time.get_ticks_usec()
		_tex = sc._tex
		nx = sc.nx
		nz = sc.nz
		_rect = Vector4(-CELL / 2.0, -CELL / 2.0, 1.0 / (nx * CELL), 1.0 / (nz * CELL))
	else:
		var space := mroot.get_world_3d().direct_space_state
		var ex: Array[RID] = []
		for g in ["players", "aliens", "civilians"]:
			for n in get_tree().get_nodes_in_group(g):
				if n is CollisionObject3D:
					ex.append((n as CollisionObject3D).get_rid())
		top.resize(nx * nz)
		var q := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.ZERO, Game.WORLD)
		q.exclude = ex
		for iz in nz:
			for ix in nx:
				q.from = Vector3(ix * CELL, 60.0, iz * CELL)
				q.to = Vector3(ix * CELL, -2.0, iz * CELL)
				var hit := space.intersect_ray(q)
				top[iz * nx + ix] = (hit["position"] as Vector3).y if not hit.is_empty() else -1.0
			if iz % ROWS_PER_FRAME == ROWS_PER_FRAME - 1:
				spent += (Time.get_ticks_usec() - t0) / 1000.0
				await get_tree().process_frame
				if not is_instance_valid(mroot):
					return
				t0 = Time.get_ticks_usec()
		var img := Image.create_from_data(nx, nz, false, Image.FORMAT_RF, top.to_byte_array())
		_tex = ImageTexture.create_from_image(img)
	_set_mats(mroot)
	spent += (Time.get_ticks_usec() - t0) / 1000.0
	build_ms = spent
	ready_done = true
	if Game.autotest() != "":
		print("[GRIME] built in %.0f ms, %d materials, climate %s" % [build_ms, n_mats, String(m.map.get("terrain", ""))])

## How much grime a material takes (0 = none).
static func weight_of(sm: ShaderMaterial) -> float:
	if sm.has_meta("grime"):
		return float(sm.get_meta("grime"))
	return float(GRIME.get(String(sm.get_meta("tex", "")), 0.0))

## The plain colour boxes of the map (plinths, doors, fences, sheds): a copy with the grime, once per
## material and mission - the same colour on a person or an alien ship stays clean.
const BOX_GRIME := 0.55
var _dup := {}

func _box_copy(sm: ShaderMaterial, gi: GeometryInstance3D) -> ShaderMaterial:
	if sm.has_meta("grime") or sm.has_meta("tex") or sm.has_meta("model") or not sm.has_meta("spec"):
		return null
	var bb := gi.get_aabb()
	if bb.size.length() < 30.0 and minf(bb.size.x, minf(bb.size.y, bb.size.z)) * gi.global_transform.basis.get_scale().x < 0.05:
		return null      # laundry, cloth, thin trims: stay clean
	if sm.shader != Game.WORLD_SHADER and sm.shader != Game.METAL_SHADER:
		return null
	if float(sm.get_shader_parameter("emission_energy") if sm.get_shader_parameter("emission_energy") != null else 0.0) > 0.0:
		return null
	var c = sm.get_shader_parameter("albedo")
	if not (c is Color) or (c as Color).a < 0.99:
		return null
	var col := c as Color
	if col.g > col.r * 1.15 and col.g > col.b * 1.15:
		return null      # hedges, leaves, grass: no
	if _near_ufo(gi):
		return null
	if _dup.has(sm):
		return _dup[sm]
	var d := sm.duplicate() as ShaderMaterial
	d.set_meta("grime", BOX_GRIME)
	_dup[sm] = d
	return d

var _ufo := Vector3.ZERO
var _ufo_r := 0.0
func _near_ufo(gi: GeometryInstance3D) -> bool:
	if _ufo_r <= 0.0:
		return false
	var bb := gi.get_aabb()
	if bb.size.length() > 30.0:
		return false     # a merged mesh of the whole quarter
	var p := gi.global_transform * bb.get_center()
	return Vector2(p.x - _ufo.x, p.z - _ufo.z).length() < _ufo_r

func _set_mats(root: Node) -> void:
	var found := {}
	var list: Array = root.find_children("*", "GeometryInstance3D", true, false)
	if root is GeometryInstance3D:
		list.append(root)
	var u = m.map.get("ufo", Vector3.ZERO)
	if u is Vector3 and u != Vector3.ZERO:
		_ufo = u
		_ufo_r = float(m.map.get("ufo_r", 8.0)) + 4.0
	for n in list:
		var gi := n as GeometryInstance3D
		if gi.material_override is ShaderMaterial:
			var d := _box_copy(gi.material_override as ShaderMaterial, gi)
			if d != null:
				gi.material_override = d
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mi0 := n as MeshInstance3D
			for i in mi0.mesh.get_surface_count():
				var cur := mi0.get_surface_override_material(i)
				if cur == null:
					cur = mi0.mesh.surface_get_material(i)
				if cur is ShaderMaterial:
					var d2 := _box_copy(cur as ShaderMaterial, mi0)
					if d2 != null:
						mi0.set_surface_override_material(i, d2)
		var mats: Array = [(n as GeometryInstance3D).material_override]
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var mi := n as MeshInstance3D
			for i in mi.mesh.get_surface_count():
				mats.append(mi.get_surface_override_material(i))
				mats.append(mi.mesh.surface_get_material(i))
		for mt in mats:
			if mt is ShaderMaterial and ((mt as ShaderMaterial).shader == Game.WORLD_SHADER or (mt as ShaderMaterial).shader == Game.METAL_SHADER):
				found[mt] = true
	var seed := float((Net.mission_seed * 31 + 7) % 997) / 97.0
	for mt in found:
		var sm := mt as ShaderMaterial
		var w := weight_of(sm)
		if w <= 0.0 or sm.get_shader_parameter("grime_map") == _tex:
			continue
		sm.set_shader_parameter("grime", w * float(_clim[5]))
		sm.set_shader_parameter("grime_map", _tex)
		sm.set_shader_parameter("grime_rect", _rect)
		sm.set_shader_parameter("grime_seed", seed)
		sm.set_shader_parameter("grime_dark", _clim[0])
		var metal := String(sm.get_meta("tex", "")) in METALS or sm.shader == Game.METAL_SHADER
		# on metal the "moss" is rust running down
		sm.set_shader_parameter("grime_moss", Color(0.9, 0.62, 0.45) if metal else _clim[1])
		sm.set_shader_parameter("grime_moss_k", 1.0 if metal else float(_clim[3]))
		sm.set_shader_parameter("grime_dust", _clim[2])
		sm.set_shader_parameter("grime_dust_k", float(_clim[4]))
		_mats.append(sm)
		n_mats += 1

## Pieces built after the grime with materials nobody had yet (fire, wrecks).
func flag(n: Node) -> void:
	if ready_done:
		_set_mats(n)

func _exit_tree() -> void:
	# the materials are shared by every mission: the base and the menus stay clean
	for mt in _mats:
		if is_instance_valid(mt):
			(mt as ShaderMaterial).set_shader_parameter("grime", 0.0)
