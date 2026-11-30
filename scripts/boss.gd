extends "res://scripts/alien.gd"
## The last mission on Mars: the Great Brain ("Mozek") and its three shield pylons.
## The Brain does not move. While any pylon stands, nothing touches it (a violet shield).
## It reaches into minds of those who come down into its lair (panic, pain, taking hands),
## and calls its guards through the bone portals in the lair's wall.
## Pylons only stand and hum - shoot them down to open the shield.
##
## (2026-11-29, Ari: "mozek je dost silný i na snadnou… víc do podzemí, nemusí tak často volat
## posily a ty se random spawnuly kde chtěly") The Brain sits in a cave 9 m under the hall now
## (mars.py lair()); the pylons stay up in the hall. Its psi reaches only into the lair, its guards
## come only through the portals (they open with light and sound a moment before), not as often,
## a few at a time and never more than a handful alive. Its health no longer grows with the war.

const PSI_REACH := 19.0         # horizontally from the Brain ...
const PSI_DEPTH := 4.5          # ... and no higher above it than this (= inside the lair)
const CALL_FIRST := 30.0
const CALL_CALM := [45.0, 60.0]
const CALL_ANGRY := [32.0, 42.0]
const PORTAL_OPEN := 1.4        # the portal glows this long before the first guard steps out
const GUARD_GAP := 0.7          # between two guards
const PORTAL_HOLD := 4.5        # how long the portal stays open in all
## base health (normal), the war does not add to it; co-op: + per extra mercenary
const BRAIN_HP := {"easy": 1200.0, "normal": 1800.0, "veteran": 2400.0}
const PYLON_HP := {"easy": 200.0, "normal": 260.0, "veteran": 320.0}
const COOP_HP := 0.12

var _psi_t := 9.0
var _call_t := CALL_FIRST
var _shield: MeshInstance3D
var _pulse := 0.0
var guards := []                # the guards it called (host)
var calls := 0
var spawn_log: Array = []     # where each guard stepped out (tests)

static func _diff() -> String:
	return "easy" if Game.easy() else ("veteran" if Game.veteran() else "normal")

func setup(data: Dictionary) -> void:
	super.setup(data)
	var coop := float(threat(race)["coop"])
	if race == "mozek":
		hp = float(BRAIN_HP[_diff()]) * (1.0 + COOP_HP * (0.5 if Game.easy() else 1.0) * coop)
	elif race == "pylon":
		hp = float(PYLON_HP[_diff()]) * (1.0 + COOP_HP * 0.5 * coop)
	if race == "mozek":
		_shield = MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 2.4
		sm.height = 4.0
		_shield.mesh = sm
		var mt := StandardMaterial3D.new()
		mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mt.albedo_color = Color(0.6, 0.3, 1.0, 0.18)
		mt.cull_mode = BaseMaterial3D.CULL_DISABLED
		_shield.material_override = mt
		add_child(_shield)
		_shield.position = Vector3(0, 1.4, 0)
		var l := OmniLight3D.new()
		l.light_color = Color(0.8, 0.4, 1.0)
		l.light_energy = 2.0
		l.omni_range = 10.0
		add_child(l)
		l.position = Vector3(0, 3.0, 0)

func pylons_up() -> int:
	var n := 0
	for a in mission.aliens():
		if a.race == "pylon" and not a.dead:
			n += 1
	return n

## While the pylons stand, the Brain takes no harm.
func taken(dmg: float) -> float:
	if race == "mozek" and pylons_up() > 0:
		if mission and mission.local_player():
			mission.hud.message("Štít drží!", 1.5)
		return 0.0
	return super.taken(dmg)

func _physics_process(delta: float) -> void:
	_pulse += delta
	if race == "mozek" and body:
		var s := 1.0 + sin(_pulse * (2.0 if pylons_up() == 0 else 1.2)) * 0.03
		body.scale = Vector3(s, s, s)
		if _shield:
			_shield.visible = not dead and pylons_up() > 0
	elif race == "pylon" and body and not dead:
		body.rotation.y += delta * 0.6
	if dead:
		if race == "pylon" and body:
			body.position.y = lerp(body.position.y, -0.6, delta * 2.0)
			body.rotation.z = lerp(body.rotation.z, 0.5, delta * 2.0)
		return
	if not multiplayer.is_server() or (mission and not mission.started()):
		return
	if race == "mozek":
		_brain_think(delta)

## Is this mercenary down in the lair (where the Brain reaches)?
func in_lair(p: Node3D) -> bool:
	var d: Vector3 = p.global_position - global_position
	return d.y < PSI_DEPTH and Vector2(d.x, d.z).length() < PSI_REACH

func _brain_think(delta: float) -> void:
	alert = true
	var angry := pylons_up() == 0
	var near := []
	for p in mission.players():
		if not p.dead and not p.downed and in_lair(p):
			near.append(p)
	var easy := Game.easy()
	# the mind: only those who came down to it
	_psi_t -= delta
	if _psi_t <= 0:
		_psi_t = (rng.randf_range(5.0, 8.0) if angry else rng.randf_range(8.0, 12.0)) * (1.35 if easy else 1.0)
		if not near.is_empty():
			var t: Node = near[rng.randi() % near.size()]
			_psi_fx.rpc()
			if rng.randf() < 0.5:
				var dmg := rng.randf_range(7.0, 12.0) * (1.3 if angry else 1.0) * (0.7 if easy else (1.2 if Game.veteran() else 1.0))
				t.psi_blast.rpc_id(t.get_multiplayer_authority(), dmg)
			else:
				t.psi_attack.rpc_id(t.get_multiplayer_authority(), 0.4 + rng.randf() * 0.6)
	# the guards: only when somebody is down here or the shield has fallen, a few at a time, through the portals
	if near.is_empty() and not angry:
		return
	_call_t -= delta
	if _call_t > 0:
		return
	var span: Array = CALL_ANGRY if angry else CALL_CALM
	_call_t = rng.randf_range(span[0], span[1]) * (1.3 if easy else (0.8 if Game.veteran() else 1.0))
	guards = guards.filter(func(g): return is_instance_valid(g) and not g.dead and not g.captured)
	var players: int = maxi(1, mission.roster().size())
	var cap := (1 if easy else 2) + players - 1 + (1 if angry else 0)
	var n := mini(1 + (1 if angry and not easy else 0) + (1 if players >= 3 else 0), cap - guards.size())
	if n <= 0:
		return
	var races := ["myslodej", "bijec"]
	if Game.veteran() or (angry and not easy):
		races.append("bijec_velitel")
	var who := []
	for i in n:
		who.append(races[rng.randi() % races.size()])
	_call(who)

## Host: open a portal (the one nobody stands at, if it can) and let the guards step out of it.
func _call(who: Array) -> void:
	var portals: Array = mission.map.get("portals", [])
	if portals.is_empty():
		portals = mission.map["alien_spawns"]     # (an old model without the lair)
	var best := -1
	var best_d := -1.0
	for i in portals.size():
		var pp: Vector3 = portals[i]
		var dmin := 999.0
		for p in mission.players():
			if not p.dead:
				dmin = minf(dmin, (p as Node3D).global_position.distance_to(pp))
		dmin += rng.randf_range(0.0, 3.0)
		if dmin > best_d:
			best_d = dmin
			best = i
	var at: Vector3 = portals[best]
	calls += 1
	_portal_fx.rpc(at, global_position)
	for i in who.size():
		var race_i: String = who[i]
		var side := Vector3(rng.randf_range(-0.8, 0.8), 0, rng.randf_range(-0.8, 0.8))
		get_tree().create_timer(PORTAL_OPEN + GUARD_GAP * i).timeout.connect(_guard_in.bind(race_i, at + side, at))

## One guard steps out of the portal (a method, not a lambda: when the Brain dies first, the timer just drops it).
func _guard_in(race_i: String, pos: Vector3, at: Vector3) -> void:
	if dead or not is_instance_valid(mission) or mission.finished:
		return
	var before: int = mission.next_alien_id
	mission.spawn_alien(race_i, pos)
	var g: Node = mission.get_node_or_null("Actors/A%d" % before)
	if g == null:
		for a in mission.aliens():
			if a.name == "A%d" % before:
				g = a
	if g == null:
		return
	guards.append(g)
	spawn_log.append(pos)
	# the Brain shows them who came down to it (they are its hands - no guessing)
	var best_p: Node = null
	for p in mission.players():
		if not p.dead and (best_p == null or (p as Node3D).global_position.distance_to(at) < (best_p as Node3D).global_position.distance_to(at)):
			best_p = p
	if best_p:
		g.call_deferred("_know", best_p, 20.0)

## Everybody: the portal wakes - its skin glows green and violet, a light, a hum; it closes again.
@rpc("authority", "call_local", "reliable")
func _portal_fx(at: Vector3, brain: Vector3) -> void:
	if mission == null:
		return
	var root := Node3D.new()
	root.name = "PortalFx"
	mission.add_child(root)
	# the skin hangs in the wall a little behind the spawn point, facing the Brain
	var out := brain - at
	out.y = 0
	out = out.normalized() if out.length() > 0.1 else Vector3.FORWARD
	root.global_position = at - out * 1.75 + Vector3(0, 1.25, 0)
	root.look_at(root.global_position + out, Vector3.UP)
	var disc := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.3
	cm.bottom_radius = 1.3
	cm.height = 0.04
	cm.radial_segments = 32
	disc.mesh = cm
	disc.rotation.x = PI / 2.0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(0.4, 1.0, 0.55, 0.0)
	disc.material_override = mat
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	disc.scale = Vector3(0.05, 1.0, 0.05)
	root.add_child(disc)
	var core := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	core.mesh = sm
	var mat2 := mat.duplicate() as StandardMaterial3D
	mat2.albedo_color = Color(0.75, 0.4, 1.0, 0.0)
	core.material_override = mat2
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.scale = Vector3(1.0, 1.0, 0.15)
	root.add_child(core)
	var l := OmniLight3D.new()
	l.light_color = Color(0.45, 1.0, 0.6)
	l.light_energy = 0.0
	l.omni_range = 9.0
	l.shadow_enabled = false
	root.add_child(l)
	l.position = Vector3(0, 0, -0.8)
	Game.play_at(mission, "cloak_off", root.global_position, 4.0, 0.7)
	Game.play_at(mission, "core_hum", root.global_position, 2.0, 1.4)
	var tw := root.create_tween()
	tw.set_parallel(true)
	tw.tween_property(disc, "scale", Vector3.ONE, PORTAL_OPEN * 0.8).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.75, PORTAL_OPEN * 0.8)
	tw.tween_property(mat2, "albedo_color:a", 0.6, PORTAL_OPEN)
	tw.tween_property(l, "light_energy", 4.0, PORTAL_OPEN * 0.6)
	tw.chain().tween_interval(maxf(0.1, PORTAL_HOLD - PORTAL_OPEN - 0.9))
	tw.chain().set_parallel(true)
	tw.tween_property(disc, "scale", Vector3(0.05, 1.0, 0.05), 0.9)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.9)
	tw.tween_property(mat2, "albedo_color:a", 0.0, 0.9)
	tw.tween_property(l, "light_energy", 0.0, 0.9)
	tw.chain().tween_callback(root.queue_free)
	# the core swirls while it is open
	var spin := root.create_tween().set_loops(int(PORTAL_HOLD / 0.5))
	spin.tween_property(core, "rotation:z", TAU, 0.5).from(0.0)
