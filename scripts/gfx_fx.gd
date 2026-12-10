extends Node
class_name GfxFx
## (2026-12-09) Graphic polish of a mission - only the look, no new mechanics, nothing over the net.
## Each machine does it for itself, from what the mission already knows:
##   vol   light you can see in the air: lamps and UFO lights draw cones in the fog, rain and smoke
##         (fog volumes in grenade smoke and the smoke of fires)
##   wet   wet ground shines: asphalt, roofs and earth mirror lamps and the glow of the ship (SSR)
##   gi    light in rooms: ambient occlusion in corners and a bounce of lamp light (SSAO + SSIL)
##   haze  the air shimmers over fires, burning wrecks (and behind the jets in the air fight)
##   wind  a storm bends trees and grass with the wind and makes the leaves flutter
##   film  fine grain, a tone of the place, the edges smear when you sprint
##   visor (2026-12-10) rain drops and snowflakes on the eyes' view outdoors, mist at the edges after
##         coming in from the cold (WeatherFx.lens_fog)
## Each can be switched off for A/B: --oldgfx=1 (all off), --nogfx=vol,wet,... ; the quality
## comes from Settings -> Graphics (Game.fx: 0 off, 1 medium, 2 high).

const ALL := ["vol", "wet", "gi", "haze", "wind", "film", "visor"]
const VISOR_MAX := 24
const VISOR_RATE := {"storm": 1.1, "rain": 0.55, "downpour": 1.9, "snow": 0.45, "blizzard": 1.4}
const HAZE_MAX := 6           # shimmering quads at once (the nearest fires)
const HAZE_RANGE := 45.0
const FOGVOL_MAX := 8         # fog volumes in smoke at once
const LAMP_VOL := 2.2         # how much a street lamp shows in the mist (1.0 = Godot default)
const UFO_VOL := 3.0          # the ship's own lights
const DOWN_VOL := 7.0         # the violet light under a landed ship
const FLASH_VOL := 2.4        # the soldiers' flashlights (was 1.6)

var m: Node                    # the mission
var on := {}                   # feature -> bool
var _t := 0.0
var _vols := {}                # key -> FogVolume
var _hazes := []               # MeshInstance3D pool
var _haze_mat: ShaderMaterial
var _film_layer: CanvasLayer
var _film_mat: ShaderMaterial
var _visor_layer: CanvasLayer
var _visor_mat: ShaderMaterial
var _visor_drops: Array = []       # {p: uv, r, life, max, snow}
var _visor_acc := 0.0
var _sprint_k := 0.0
var _wet_shader: Shader
var _wet_swapped := []         # [material, old shader]
var _wind_mats := []           # materials that sway (leaves, wheat, grass)
var _lights := []              # [light, old volumetric energy, new]
var _env_old := {}

static func level() -> int:
	if Game.cmd_arg("oldgfx", "") == "1":
		return 0
	var a := Game.cmd_arg("gfx", "")
	if a != "":
		return int(a)
	return Game.fx

## What a quality level turns on (the expensive things only on "high").
static func wanted(lvl: int) -> Dictionary:
	var d := {}
	for f in ALL:
		d[f] = lvl >= 1
	if lvl < 2:
		d["gi"] = false       # SSIL is the dear one
	var off := Game.cmd_arg("nogfx", "")
	for f in off.split(",", false):
		d[f] = false
	var only := Game.cmd_arg("onlygfx", "")
	if only != "":
		for f in ALL:
			d[f] = f in only.split(",", false)
	return d

func setup(mission: Node) -> void:
	m = mission
	name = "GfxFx"
	process_priority = 50          # after the mission has set the wind for the frame
	var w := wanted(level())
	for f in ALL:
		set_on(f, w[f])

## Settings -> Graphics changed the level: turn the features on/off right away.
func apply_level() -> void:
	var w := wanted(level())
	for f in ALL:
		set_on(f, w[f])

func forward_plus() -> bool:
	return RenderingServer.get_current_rendering_method() == "forward_plus"

## Switch one feature on/off at run time (Settings, the A/B test).
func set_on(f: String, yes: bool) -> void:
	if bool(on.get(f, false)) == yes and on.has(f):
		return
	on[f] = yes
	match f:
		"vol": _vol(yes)
		"wet": _wet(yes)
		"gi": _gi(yes)
		"haze": _haze(yes)
		"wind": _wind(yes)
		"film": _film(yes)
		"visor": _visor(yes)

# ---- vol ---------------------------------------------------------------------------------
func _vol(yes: bool) -> void:
	if _lights.is_empty() and yes:
		var info: Dictionary = m.map if m.map is Dictionary else {}
		var lamps: Array = info.get("elec_lights", [])
		var ufo: Vector3 = info.get("ufo", Vector3(1e9, 0, 1e9))
		for l in m.find_children("*", "Light3D", true, false):
			if l is DirectionalLight3D or l.has_meta("lit_window") or l == info.get("ufo_glow"):
				continue    # windows and the UFO glow belong to the night thread, leave them be
			var v := (l as Light3D).light_volumetric_fog_energy
			var nv := v
			var c := (l as Light3D).light_color
			var near_ufo := (l as Node3D).global_position.distance_to(ufo) < 30.0
			if l in lamps:
				nv = LAMP_VOL
			elif l is SpotLight3D and near_ufo:
				nv = DOWN_VOL
			elif near_ufo and (c.b > c.g + 0.2 or c.g > c.r + 0.3):
				nv = UFO_VOL
			if nv != v:
				_lights.append([l, v, nv])
	for e in _lights:
		if is_instance_valid(e[0]):
			(e[0] as Light3D).light_volumetric_fog_energy = e[2] if yes else e[1]
	_flash_vol()
	if not yes:
		for k in _vols:
			if is_instance_valid(_vols[k]):
				_vols[k].queue_free()
		_vols.clear()

func _flash_vol() -> void:
	for p in get_tree().get_nodes_in_group("players"):
		var fl = p.get("flash")
		if fl is SpotLight3D:
			(fl as SpotLight3D).light_volumetric_fog_energy = FLASH_VOL if on.get("vol", false) else 1.6

## Fog volumes in the smoke: the flashlight's cone and a lamp's light stand in it.
func _vol_tick() -> void:
	if not forward_plus() or m.env == null or not m.env.volumetric_fog_enabled:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var want := []
	for sm in m.smokes:
		if float(sm.get("until", 0.0)) < m.t:
			continue
		var plume: bool = sm.get("plume", false)
		var p: Vector3 = m.smoke_at(sm) if m.has_method("smoke_at") else sm["pos"]
		want.append([p, plume, sm])
	want.sort_custom(func(a, b): return (a[0] as Vector3).distance_squared_to(cam.global_position) < (b[0] as Vector3).distance_squared_to(cam.global_position))
	var keep := {}
	for i in mini(want.size(), FOGVOL_MAX):
		var e: Array = want[i]
		var key: int = (e[2] as Dictionary).get_or_add("gfx_id", randi())
		keep[key] = true
		var fv: FogVolume = _vols.get(key)
		if fv == null or not is_instance_valid(fv):
			fv = _new_fogvol(e[1])
			_vols[key] = fv
		var left: float = float(e[2]["until"]) - m.t
		var born: float = float(e[2].get("born", m.t - 5.0))
		var k := clampf((m.t - born) / 2.5, 0.0, 1.0) * clampf(left / 6.0, 0.0, 1.0)
		(fv.material as FogMaterial).density = (0.22 if e[1] else 0.55) * k
		fv.global_position = e[0] + (Vector3(0, 3.5, 0) if e[1] else Vector3(0, 1.3, 0))
	for key in _vols.keys():
		if not keep.has(key):
			if is_instance_valid(_vols[key]):
				_vols[key].queue_free()
			_vols.erase(key)

func _new_fogvol(plume: bool) -> FogVolume:
	var fv := FogVolume.new()
	fv.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
	fv.size = Vector3(3.5, 7.0, 3.5) if plume else Vector3(7.0, 3.6, 7.0)
	var fm := FogMaterial.new()
	fm.albedo = Color(0.5, 0.5, 0.52) if plume else Color(0.7, 0.71, 0.73)
	fm.edge_fade = 0.6
	fm.height_falloff = 0.0
	fm.density = 0.0
	fv.material = fm
	add_child(fv)
	return fv

# ---- wet ---------------------------------------------------------------------------------
## The wet ground gets a shine of its own: the same world shader with GGX specular, smooth in
## proportion to how wet it is (dry ground keeps the old shader - not one pixel changes).
func _wet(yes: bool) -> void:
	if yes:
		_wet_tick(true)
	else:
		for e in _wet_swapped:
			if is_instance_valid(e[0]):
				(e[0] as ShaderMaterial).shader = e[1]
		_wet_swapped.clear()
		if m.env and _env_old.has("ssr"):
			m.env.ssr_enabled = _env_old["ssr"]

static var _wet_cache: Shader
static func wet_shader() -> Shader:
	if _wet_cache:
		return _wet_cache
	var src: String = (load("res://shaders/world.gdshader") as Shader).code
	if not src.contains("specular_disabled") or not src.contains("ROUGHNESS = 1.0;"):
		return null
	src = src.replace("specular_disabled", "specular_schlick_ggx")
	src = src.replace("ROUGHNESS = 1.0;", "float gfx_wk = clamp(wet, 0.0, 1.0) * smoothstep(0.6, 0.95, w_nrm.y) * (1.0 - clamp(snow, 0.0, 1.0));\n\tROUGHNESS = mix(1.0, 0.16, gfx_wk);\n\tSPECULAR = 0.55 * gfx_wk;")
	var sh := Shader.new()
	sh.code = src
	_wet_cache = sh
	return sh

func _wet_tick(force := false) -> void:
	var wx = m.wx
	if wx == null:
		return
	var wet: float = wx.wet
	var mats: Array = wx.get("_wet_mats") if wx.get("_wet_mats") != null else []
	if wet > 0.05 and _wet_swapped.is_empty() and not mats.is_empty():
		var sh := wet_shader()
		if sh == null:
			return
		for e in mats:
			var mt = e[0]
			if mt is ShaderMaterial and is_instance_valid(mt) and (mt as ShaderMaterial).shader != sh:
				_wet_swapped.append([mt, (mt as ShaderMaterial).shader])
				(mt as ShaderMaterial).shader = sh
	elif wet <= 0.02 and not _wet_swapped.is_empty():
		for e in _wet_swapped:
			if is_instance_valid(e[0]):
				(e[0] as ShaderMaterial).shader = e[1]
		_wet_swapped.clear()
	if m.env and forward_plus():
		if not _env_old.has("ssr"):
			_env_old["ssr"] = m.env.ssr_enabled
		var ssr := wet > 0.2 and level() >= 2    # mirror reflections only on high (+15-20 % GPU in tests)
		if m.env.ssr_enabled != ssr:
			m.env.ssr_enabled = ssr
			m.env.ssr_max_steps = 48
			m.env.ssr_fade_in = 0.15
			m.env.ssr_fade_out = 2.0
			m.env.ssr_depth_tolerance = 0.3

# ---- gi ----------------------------------------------------------------------------------
func _gi(yes: bool) -> void:
	if m.env == null or not forward_plus():
		return
	var e: Environment = m.env
	if not _env_old.has("ssao"):
		_env_old["ssao"] = e.ssao_enabled
		_env_old["ssil"] = e.ssil_enabled
	if yes:
		e.ssao_enabled = true
		e.ssao_radius = 1.1
		e.ssao_intensity = 1.6
		e.ssao_power = 1.4
		e.ssao_detail = 0.4
		e.ssao_light_affect = 0.15
		e.ssil_enabled = true
		e.ssil_radius = 4.0
		e.ssil_intensity = 0.9
		e.ssil_sharpness = 0.9
		e.ssil_normal_rejection = 1.0
	else:
		e.ssao_enabled = _env_old["ssao"]
		e.ssil_enabled = _env_old["ssil"]

# ---- haze --------------------------------------------------------------------------------
const HAZE_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
uniform sampler2D scr : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform float strength = 0.010;
float hh(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float nz(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hh(i), hh(i + vec2(1.0, 0.0)), f.x), mix(hh(i + vec2(0.0, 1.0)), hh(i + vec2(1.0, 1.0)), f.x), f.y);
}
void vertex() {
	// stands upright, turns to the camera
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(normalize(cross(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[2].xyz)), 0.0),
		vec4(0.0, 1.0, 0.0, 0.0), vec4(normalize(cross(INV_VIEW_MATRIX[0].xyz, vec3(0.0, 1.0, 0.0))), 0.0), MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}
void fragment() {
	vec2 uv = UV;
	float side = 1.0 - abs(uv.x * 2.0 - 1.0);
	float mask = smoothstep(0.0, 0.45, side) * smoothstep(1.0, 0.75, uv.y) * smoothstep(0.0, 0.45, uv.y);
	vec2 p = vec2(uv.x * 5.0, uv.y * 4.0 + TIME * 2.2);
	vec2 off = vec2(nz(p) - 0.5, nz(p + 17.3) - 0.5) * strength * mask;
	off /= max(1.0, -VERTEX.z * 0.12);
	ALBEDO = textureLod(scr, SCREEN_UV + off, 0.0).rgb;
	ALPHA = mask;
}
"""

func _haze(yes: bool) -> void:
	if not yes:
		for h in _hazes:
			if is_instance_valid(h):
				h.queue_free()
		_hazes.clear()

func _haze_quad() -> MeshInstance3D:
	if _haze_mat == null:
		var sh := Shader.new()
		sh.code = HAZE_SHADER
		_haze_mat = ShaderMaterial.new()
		_haze_mat.shader = sh
		# 2026-12-10 oprava: vlnění bere obraz ze screen texture, kde ještě není průhledný kouř -
		# kreslilo se po kouři a v hustém dýmu dělalo čtverec („díru“). Teď se kreslí
		# jako první z průhledných věcí, kouř a plameny jdou přes něj.
		_haze_mat.render_priority = Material.RENDER_PRIORITY_MIN
	var q := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(1, 1)
	q.mesh = qm
	q.material_override = _haze_mat
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	q.extra_cull_margin = 2.0
	add_child(q)
	return q

func _haze_tick() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var list := []
	for id in m.fires:
		var f: Dictionary = m.fires[id]
		var p: Vector3 = f["pos"]
		var d := p.distance_to(cam.global_position)
		if d < HAZE_RANGE:
			list.append([d, p, float(f.get("size", 1.0))])
	list.sort_custom(func(a, b): return a[0] < b[0])
	var n := mini(list.size(), HAZE_MAX)
	while _hazes.size() < n:
		_hazes.append(_haze_quad())
	for i in _hazes.size():
		var h: MeshInstance3D = _hazes[i]
		h.visible = i < n
		if i < n:
			var s: float = clampf(list[i][2], 0.6, 2.5)
			h.scale = Vector3(1.6 * s + 0.6, 3.2 * s + 0.8, 1.0)
			h.global_position = list[i][1] + Vector3(0, 1.2 * s + h.scale.y * 0.5, 0)

# ---- wind --------------------------------------------------------------------------------
## The storm: leaves and grass lean with the wind and flutter (the shaders' `storm`/`wind_dir`).
func _wind(yes: bool) -> void:
	if _wind_mats.is_empty() and yes:
		var seen := {}
		for n in m.find_children("*", "GeometryInstance3D", true, false):
			var mats := []
			if n is MeshInstance3D:
				var mi := n as MeshInstance3D
				if mi.material_override:
					mats.append(mi.material_override)
				if mi.mesh:
					for s in mi.mesh.get_surface_count():
						mats.append(mi.get_active_material(s))
			elif n is MultiMeshInstance3D:
				var mm := n as MultiMeshInstance3D
				if mm.material_override:
					mats.append(mm.material_override)
				if mm.multimesh and mm.multimesh.mesh:
					for s in mm.multimesh.mesh.get_surface_count():
						mats.append(mm.multimesh.mesh.surface_get_material(s))
			for mt in mats:
				if mt is ShaderMaterial and not seen.has(mt):
					seen[mt] = true
					var sm := mt as ShaderMaterial
					var path := sm.shader.resource_path if sm.shader else ""
					if path.ends_with("grass.gdshader") or float(sm.get_shader_parameter("wind") if sm.get_shader_parameter("wind") != null else 0.0) > 0.0:
						_wind_mats.append(sm)
	if not yes:
		for sm in _wind_mats:
			if is_instance_valid(sm):
				sm.set_shader_parameter("storm", 0.0)

func _wind_tick() -> void:
	var w: Vector3 = m.wind_now() if m.has_method("wind_now") else Vector3.ZERO
	var base: float = float(m.get("_wind_base")) if m.get("_wind_base") != null else 0.3
	# only a strong wind does it (a calm day sways as before)
	var k := clampf((base - 0.9) / 1.2, 0.0, 1.0)
	var dir := Vector2(w.x, w.z).normalized() if w.length() > 0.01 else Vector2(1, 0)
	for sm in _wind_mats:
		if is_instance_valid(sm):
			sm.set_shader_parameter("storm", k)
			sm.set_shader_parameter("wind_dir", dir)

# ---- film --------------------------------------------------------------------------------
func _film(yes: bool) -> void:
	if yes and _film_layer == null:
		_film_layer = CanvasLayer.new()
		_film_layer.layer = 1
		_film_layer.name = "FilmFx"
		var cr := ColorRect.new()
		cr.set_anchors_preset(Control.PRESET_FULL_RECT)
		cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_film_mat = ShaderMaterial.new()
		_film_mat.shader = preload("res://shaders/film.gdshader")
		cr.material = _film_mat
		_film_layer.add_child(cr)
		add_child(_film_layer)
		_film_mat.set_shader_parameter("tint", tint_for())
	if _film_layer:
		_film_layer.visible = yes

## The tone of the place: warm sodium in a town at night, cold snow, red Mars, a green tinge in
## the alien base and inside a ship.
func tint_for() -> Color:
	var mp: Dictionary = Net.mission_params
	var terr := String(mp.get("terrain", Game.cmd_arg("terrain", "")))
	var biome := String(mp.get("biome", Game.cmd_arg("biome", "farm")))
	var mt: String = m.mtype() if m.has_method("mtype") else ""
	var night: bool = m.phase() == "noc" if m.has_method("phase") else false
	var c := Color(1, 1, 1)
	if mt == "mars" or biome == "mars":
		c = Color(1.07, 0.96, 0.88)
	elif mt == "alienbase":
		c = Color(0.95, 1.05, 0.97)
	elif terr == "snow":
		c = Color(0.96, 1.0, 1.05)
	elif terr in ["desert", "dry"]:
		c = Color(1.06, 1.0, 0.9)
	elif terr == "tropic":
		c = Color(1.0, 1.04, 0.95)
	elif m.indoor() if m.has_method("indoor") else false:
		c = Color(0.99, 1.0, 1.02)
	elif biome in ["town", "industrial"] and night:
		c = Color(1.05, 0.99, 0.9)
	elif night:
		c = Color(0.94, 0.98, 1.06)
	if String(m.get("weather")) in ["rain", "storm", "downpour", "fog", "overcast"]:
		c = c.lerp(Color(0.96, 0.99, 1.02), 0.5)
	return c

func _film_tick(delta: float) -> void:
	if _film_mat == null:
		return
	var me = m.local_player() if m.has_method("local_player") else null
	var sp := 0.0
	if me and me.get("sprinting") and not me.get("dead"):
		sp = 1.0
	_sprint_k = move_toward(_sprint_k, sp, delta * (3.0 if sp > _sprint_k else 2.0))
	_film_mat.set_shader_parameter("edge_blur", _sprint_k)

# ---- visor -------------------------------------------------------------------------------
func _visor(yes: bool) -> void:
	if yes and _visor_layer == null:
		_visor_layer = CanvasLayer.new()
		_visor_layer.layer = 1
		_visor_layer.name = "VisorFx"
		var cr := ColorRect.new()
		cr.set_anchors_preset(Control.PRESET_FULL_RECT)
		cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_visor_mat = ShaderMaterial.new()
		_visor_mat.shader = preload("res://shaders/visor.gdshader")
		cr.material = _visor_mat
		_visor_layer.add_child(cr)
		add_child(_visor_layer)
		_visor_layer.visible = true      # (drawn empty once under the loading screen: the shader compiles there)
	if _visor_layer and not yes:
		_visor_layer.visible = false
		_visor_drops.clear()

## Drops land on the view while the soldier is out in the rain or snow (more when he looks up into it),
## run down and dry off; under a roof they go fast. The edge mist is WeatherFx's (the sights use it too).
func _visor_tick(delta: float) -> void:
	if _visor_mat == null:
		return
	var me = m.local_player() if m.has_method("local_player") else null
	var fog := 0.0
	if me == null or me.get("dead") or not m.get("wx"):
		_visor_drops.clear()
	else:
		var under: bool = m.under_roof
		fog = float(m.wx.lens_fog)
		var rate := 0.0
		if not under:
			var up := clampf(float(me.get("pitch")) * 1.6, -0.6, 1.0)
			rate = float(VISOR_RATE.get(String(m.weather), 0.0)) * (0.55 + 0.75 * up)
		_visor_acc += maxf(rate, 0.0) * delta
		var snow: bool = m.wx_base() == "snow"
		while _visor_acc >= 1.0:
			_visor_acc -= 1.0
			if _visor_drops.size() >= VISOR_MAX:
				_visor_drops.pop_front()
			# mostly towards the edges: the middle of the view stays clear for aiming
			var a := randf() * TAU
			var d := 0.3 + 0.62 * sqrt(randf())
			var life := randf_range(2.5, 6.0) if not snow else randf_range(1.5, 3.5)
			_visor_drops.append({"p": Vector2(0.5 + cos(a) * d * 0.5, 0.5 + sin(a) * d * 0.5), "r": randf_range(0.008, 0.024) * (0.8 if snow else 1.0),
				"life": life, "max": life, "snow": snow})
		for dr in _visor_drops.duplicate():
			dr["life"] = float(dr["life"]) - delta * (3.0 if under else 1.0)
			if not dr["snow"] and float(dr["r"]) > 0.017:
				dr["p"] = (dr["p"] as Vector2) + Vector2(0, delta * 0.03)      # a big one runs down
			if float(dr["life"]) <= 0.0 or (dr["p"] as Vector2).y > 1.05:
				_visor_drops.erase(dr)
	var show := fog > 0.01 or not _visor_drops.is_empty()
	_visor_layer.visible = show
	if not show:
		return
	var arr: Array = []
	var sn: Array = []
	for i in VISOR_MAX:
		if i < _visor_drops.size():
			var dr: Dictionary = _visor_drops[i]
			var k := clampf(float(dr["life"]) / float(dr["max"]) * 3.0, 0.0, 1.0)
			var pp: Vector2 = dr["p"]
			arr.append(Vector4(pp.x, pp.y, float(dr["r"]), k))
			sn.append(1.0 if dr["snow"] else 0.0)
		else:
			arr.append(Vector4.ZERO)
			sn.append(0.0)
	var vs := get_viewport().get_visible_rect().size
	_visor_mat.set_shader_parameter("drops", arr)
	_visor_mat.set_shader_parameter("snowy", sn)
	_visor_mat.set_shader_parameter("count", _visor_drops.size())
	_visor_mat.set_shader_parameter("fog", fog)
	_visor_mat.set_shader_parameter("aspect", vs.x / maxf(1.0, vs.y))

## (for the test) how many drops are on the view and how misty it is
func visor_state() -> Dictionary:
	return {"drops": _visor_drops.size(), "shown": _visor_layer != null and _visor_layer.visible,
		"fog": float(_visor_mat.get_shader_parameter("fog")) if _visor_mat and _visor_mat.get_shader_parameter("fog") != null else 0.0}

# ------------------------------------------------------------------------------------------
func _process(delta: float) -> void:
	if m == null or not is_instance_valid(m):
		return
	_t -= delta
	if on.get("film", false):
		_film_tick(delta)
	if on.get("visor", false):
		_visor_tick(delta)
	if _t > 0.0:
		return
	_t = 0.25
	if on.get("vol", false):
		_vol_tick()
		_flash_vol()
	if on.get("wet", false):
		_wet_tick()
	if on.get("haze", false):
		_haze_tick()
	if on.get("wind", false):
		_wind_tick()

## Shaders compiled under the loading screen (the first fire must not stutter).
func warm(holder: Node3D) -> void:
	if on.get("haze", false):
		var q := _haze_quad()
		q.reparent(holder, false)
		q.position = Vector3(0, 0, -2)
		get_tree().create_timer(0.3).timeout.connect(func(): if is_instance_valid(q): q.queue_free())
