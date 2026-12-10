class_name GunWear
extends Node
## (2026-12-10, Ari: „Ty první tři zní parádně“) a barrel that gets hot in a long burst: the end of the
## barrel glows dull red to orange, slowly cools; every shot leaves a little soot at the muzzle that
## stays for the mission. After a burst a thin smoke curls from the muzzle (steam when it rains on a
## hot barrel). Only a look: every machine sees every shot (rpc _shot_fx), so each one heats the
## guns itself; nothing goes over the net. The look is a material_overlay (shaders/gun_wear.gdshader)
## on the gun in the eyes' view and on the one in the hands seen from outside, put on only while there
## is something to show. `--oldgun=1` = off.

const SHADER := preload("res://shaders/gun_wear.gdshader")
const COOL := 20.0              # s: heat falls to a third
const GLOW_FROM := 0.5          # heat where the barrel starts to glow
## heat per shot by the shot's sound (what the gun is), the rest by the start of the name
const HEAT := {"minigun": 0.011, "pistol": 0.03, "magnum": 0.05, "rifle": 0.034, "shotgun": 0.07,
	"sniper": 0.09, "autocannon": 0.12, "plasma": 0.045, "plasma_p": 0.035, "plasma_mg": 0.012,
	"plasma_cannon": 0.16, "laser": 0.04, "laser_p": 0.03, "laser_mg": 0.012, "laser_cannon": 0.2,
	"plasma_amg": 0.012, "plasma_amk": 0.02}
## soot per shot (powder burns black; plasma and lasers only scorch a little)
const SOOT_POWDER := 0.022
const SOOT_ENERGY := 0.008
## the glow's colour by what heats it: steel red-orange, plasma emitter green, laser a cold violet
const GLOW := {"powder": Color(1.0, 0.32, 0.08), "plasma": Color(0.45, 1.0, 0.4), "laser": Color(0.75, 0.45, 1.0)}

var heat := {}                  # weapon id -> 0..1
var soot := {}                  # weapon id -> 0..1 (the mission)
var kind := {}                  # weapon id -> powder / plasma / laser
var _p: Node3D
var _wisp: CPUParticles3D
var _wisp_t := 0.0
var _off := false
static var _wisp_mat: ShaderMaterial

func _ready() -> void:
	name = "GunWear"
	_p = get_parent()
	_off = Game.cmd_arg("oldgun", "") == "1"
	set_process(not _off)

func _weapon() -> String:
	return String(_p.get("held"))

## A shot left the gun in the right hand (every machine, every soldier).
func shot(snd: String) -> void:
	if _off:
		return
	var id := _weapon()
	if id == "" or not Game.ITEMS.has(id):
		return
	var h := float(HEAT.get(snd, 0.0))
	if h <= 0.0:
		if snd.begins_with("plasma"):
			h = 0.04
		elif snd.begins_with("laser"):
			h = 0.035
		else:
			h = 0.03
	var k := "plasma" if snd.begins_with("plasma") else ("laser" if snd.begins_with("laser") else "powder")
	kind[id] = k
	heat[id] = minf(1.0, float(heat.get(id, 0.0)) + h)
	soot[id] = minf(1.0, float(soot.get(id, 0.0)) + (SOOT_POWDER if k == "powder" else SOOT_ENERGY) * (0.6 + h * 10.0))

func _process(delta: float) -> void:
	var wet := _rained_on()
	var fall := exp(-delta / (COOL * (0.55 if wet else 1.0)))
	for id in heat.keys():
		heat[id] = float(heat[id]) * fall
		if heat[id] < 0.004:
			heat.erase(id)
	var id := _weapon()
	var h := float(heat.get(id, 0.0))
	var s := float(soot.get(id, 0.0))
	var guns: Array = []
	var fp: Node3D = _p.get("gun")
	if fp and is_instance_valid(fp):
		var wm := fp.get_node_or_null("Weapon") as Node3D
		if wm and wm.is_visible_in_tree():
			guns.append([wm, true])
	var bg: Node3D = _p.get("body_gun")
	if bg and is_instance_valid(bg) and bg.get_child_count() > 0:
		var tm := bg.get_child(0) as Node3D
		if tm and tm.is_visible_in_tree():
			guns.append([tm, false])
	var on_show: Node3D = null
	for g in guns:
		var wm: Node3D = g[0]
		var mat := _mat_of(wm, g[1], h > 0.01 or s > 0.01)
		if mat == null:
			continue
		var tip: Variant = _p.call("_barrel_tip", wm)
		if tip == null:
			continue
		var tip_w: Vector3 = wm.global_transform * (tip as Vector3)
		var axis: Vector3 = -wm.global_basis.z.normalized()
		var sc := wm.global_basis.get_scale().x
		mat.set_shader_parameter("heat", h)
		mat.set_shader_parameter("soot", s)
		mat.set_shader_parameter("tip", tip_w)
		mat.set_shader_parameter("axis", axis)
		mat.set_shader_parameter("reach", _reach(id) * sc)
		mat.set_shader_parameter("glow_col", GLOW.get(kind.get(id, "powder"), GLOW["powder"]))
		if on_show == null or g[1]:
			on_show = wm
			_wisp_at(tip_w, axis)
	_wisp_tick(delta, h, wet, on_show != null)

## How far back from the muzzle the heat and the soot reach (a pistol's barrel is short).
func _reach(id: String) -> float:
	var it: Dictionary = Game.ITEMS.get(id, {})
	if it.get("hands", 2) == 1 or id.contains("pistol") or id == "magnum":
		return 0.09
	if id in ["minigun", "plasma_mg", "laser_mg", "autocannon", "plasma_cannon", "laser_cannon"]:
		return 0.34
	return 0.24

## The overlay of this gun model (made when there is something to show; z_clip like the eyes' gun).
func _mat_of(wm: Node3D, fp: bool, want: bool) -> ShaderMaterial:
	if wm.has_meta("gun_wear"):
		return wm.get_meta("gun_wear")
	if not want:
		return null
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.render_priority = 1
	var jit := 1.0
	for mi in wm.find_children("*", "MeshInstance3D", true, false):
		var src: Material = (mi as MeshInstance3D).get_active_material(0) if (mi as MeshInstance3D).mesh else null
		if src is ShaderMaterial:
			var j: Variant = (src as ShaderMaterial).get_shader_parameter("jitter")
			if j != null:
				jit = float(j)
				break
	mat.set_shader_parameter("jitter", jit)
	mat.set_shader_parameter("z_clip", float(_p.get_script().get_script_constant_map().get("Z_CLIP", 0.18)) if fp else 1.0)
	for mi in wm.find_children("*", "MeshInstance3D", true, false):
		if (mi as MeshInstance3D).material_overlay == null:
			(mi as MeshInstance3D).material_overlay = mat
	wm.set_meta("gun_wear", mat)
	return mat

## Rain falling on this soldier (it cools the barrel faster and steams off it).
func _rained_on() -> bool:
	var m: Node = _p.get("mission")
	if m == null or not m.has_method("wx_base") or not (m.wx_base() in ["rain", "storm"]):
		return false
	var ud := _p.get_node_or_null("UniformDirt")
	if ud:
		return bool(ud.get("_open_sky"))
	return not bool(m.get("under_roof"))

func _wisp_at(p: Vector3, axis: Vector3) -> void:
	if _wisp == null:
		_wisp = CPUParticles3D.new()
		_wisp.name = "BarrelWisp"
		_wisp.emitting = false
		_wisp.amount = 10
		_wisp.lifetime = 1.6
		_wisp.local_coords = false
		_wisp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_wisp.direction = Vector3.UP
		_wisp.spread = 12.0
		_wisp.gravity = Vector3(0, 0.25, 0)
		_wisp.initial_velocity_min = 0.08
		_wisp.initial_velocity_max = 0.22
		_wisp.scale_amount_min = 0.5
		_wisp.scale_amount_max = 1.0
		var curve := Curve.new()
		curve.add_point(Vector2(0, 0.35))
		curve.add_point(Vector2(1, 1.6))
		_wisp.scale_amount_curve = curve
		var grad := Gradient.new()
		grad.set_color(0, Color(1, 1, 1, 0.0))
		grad.set_color(1, Color(1, 1, 1, 0.0))
		grad.add_point(0.15, Color(1, 1, 1, 0.22))
		_wisp.color_ramp = grad
		var q := QuadMesh.new()
		q.size = Vector2(0.07, 0.07)
		q.material = wisp_mat()
		_wisp.mesh = q
		add_child(_wisp)
	_wisp.global_position = p + axis * 0.01

static func wisp_mat() -> ShaderMaterial:
	# a soft round puff (a plain quad with vertex colour drew a hard-edged square in Vulkan)
	if _wisp_mat == null:
		_wisp_mat = ShaderMaterial.new()
		_wisp_mat.shader = preload("res://shaders/barrel_wisp.gdshader")
	return _wisp_mat

## A thin smoke while the barrel is hot and not firing (steam, whiter, in the rain).
func _wisp_tick(delta: float, h: float, wet: bool, shown: bool) -> void:
	if _wisp == null:
		return
	_wisp_t += delta
	var since := Time.get_ticks_msec() / 1000.0 - float(_p.get("_fired_at"))
	var on := shown and h > 0.32 and since > 0.35
	if on != _wisp.emitting:
		_wisp.emitting = on
	if on:
		var k := clampf((h - 0.32) * 2.2, 0.25, 1.0)
		_wisp.color = Color(1.0, 1.0, 1.0, k) if wet else Color(0.55, 0.55, 0.53, k)

## The state for a copy of the soldier (nothing: the transport shows clean guns).
func state() -> Dictionary:
	return {"heat": heat.duplicate(), "soot": soot.duplicate()}
