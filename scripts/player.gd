extends CharacterBody3D
## A mercenary. The machine that owns him moves him and decides what he does;
## damage comes from the host; everybody else sees the synchronized state.

const WALK := 2.6
const CROUCH := 1.3
const SPRINT := 4.4
const GRAVITY := 18.0
const BLEED_OUT := 60.0

# ---- synchronized state ----
var pitch := 0.0
var crouching := false
var light_on := true
# (0.70 Ari) náklon za roh: Q vlevo, E vpravo (držet). -1..1, synchronizuje se - hlava, kamera,
# svítilna i výstřel jdou s ní, ostatní vidí nakloněný trup, vetřelci vidí a střílí na to, co vykouklo
var lean := 0.0
const LEAN_OFF := 0.36         # m do strany (hlava) ve stoje; v kleku o něco méně
const LEAN_ROLL := 0.2         # rad, náklon pohledu
const LEAN_SPEED := 4.5        # za sekundu (celý náklon ~0,22 s)
var _lean_cs: CollisionShape3D  # hlava, která vykoukla za rohem - dá se do ní trefit
var _lean_room := 1.0
var hp := 30.0
var max_hp := 30.0
var downed := false
var dead := false
var wounded := false
var bleed_left := BLEED_OUT
var carried_by := 0
var wants_evac := false
var evac_hold := 0.0
var plant_hold := 0.0
var kills := 0
var display_name := ""
var held := ""            # item id in the right hand (for others to see)
var held_l := ""
var held_back := ""
var prone := false
var sprinting := false
var captures := 0
var revives := 0
var breath := 0.0         # 0..1 how out of breath (aim wanders)
var spin := 0.0           # minigun spin-up
var busy_total := 0.0
var busy_stand := false   # digging in the backpack: no moving
const SELF_HEAL_SLOW := 0.45   # (Ari 2026-11-11) bandaging yourself: a slow walk (talent Polní ošetření: normal walk)
var kick_mult := 1.0
var _swing_left := false
var _swing_kind := 0       # 0 stab/slash (knife), 1 overhead, 2 right-to-left diagonal, 3 left-to-right
var _swing_speed := 3.5
var bracing := false
var _breath_ph := 0.0
var _breath_snd := 0.0
var panic := ""           # "", "flee", "drop", "berserk" (X-COM style panic)
var ir_on := false        # the night-vision's infrared illuminator: the eye does not see it, their sensors do
var infected := false     # a Líhavec's seed: bleed out with it and you rise again
var radio_button := false
var _winded := false      # ran out of stamina: sprint locked until it recovers # holding the mouse button of the hand with the radio

# ---- local only ----
var merc := {}
var inv := {}             # slot -> {"id":..., "loaded":..., "uses":...}
var stamina := 100.0
## (0.69, Ari: "strach roste hrozně rychle") every rise of fear is a third smaller - the
## creeping fear in _stress, a hit, a bolt past the head, a roar, a dead mate; it fades as before.
const STRESS_GAIN := 0.67
var stress := 0.0:
	set(v):
		if v > stress:
			v = stress + (v - stress) * STRESS_GAIN
		stress = clampf(v, 0.0, 100.0)
var bleeding := 0.0
var spread_bloom := 0.0
var fire_cd := 0.0
var busy := 0.0           # reloading / healing / throwing
var busy_text := ""
var busy_done: Callable
var aiming := false
var step_t := 0.0
var _mouse := Vector2.ZERO
var _sway := Vector2.ZERO
var _hb := 0.0

var head: Node3D
var cam: Camera3D
var flash: SpotLight3D
var body: Node3D
var gun: Node3D
var label: Label3D
var sync: MultiplayerSynchronizer
var mission: Node

func is_player() -> bool:
	return true

func setup(data: Dictionary) -> void:
	merc = data["merc"]
	display_name = data["name"]
	max_hp = float(merc.get("health", 30)) + (12.0 if Game.has_talent(merc, "houzevnaty") else 0.0)
	hp = max_hp
	bleed_left = bleed_time()
	if Game.veteran():
		# old wounds come along to the next mission
		hp = max(max_hp * 0.4, max_hp - Game.injury_now(merc))
		wounded = hp < max_hp
	position = data["pos"]
	rotation.y = float(data.get("yaw", PI))     # out of the Kondor, down the ramp
	collision_layer = 2
	collision_mask = 1 | 2 | 64 | 128
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	cs.shape = cap
	cs.position.y = 0.9
	add_child(cs)
	_body_cs = cs
	_body_cap = cap
	_lean_cs = CollisionShape3D.new()
	var hs := SphereShape3D.new()
	hs.radius = 0.17
	_lean_cs.shape = hs
	_lean_cs.disabled = true
	add_child(_lean_cs)
	head = Node3D.new()
	head.position.y = 1.6
	add_child(head)
	flash = SpotLight3D.new()
	flash.light_energy = 3.0
	flash.light_volumetric_fog_energy = 1.6
	flash.spot_range = 22.0
	flash.spot_angle = 16.0
	flash.light_color = Color(1.0, 0.95, 0.8)
	flash.shadow_enabled = true
	flash.light_cull_mask = 0xFFFFF & ~SHIELD_LAYER
	head.add_child(flash)
	flash.position = Vector3(0.1, -0.15, -0.7)
	# body for the others
	body = Node3D.new()
	add_child(body)
	_build_body(data)
	label = Label3D.new()
	label.text = display_name
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position.y = 2.1
	label.font_size = 24
	label.pixel_size = 0.006
	label.modulate = Color(0.6, 0.85, 1.0)
	label.no_depth_test = true
	label.visible = not Game.veteran()     # hardcore: no names over heads - who is who, you learn by voice
	add_child(label)
	# what everybody needs to see
	sync = MultiplayerSynchronizer.new()
	sync.name = "Sync"
	var cfg := SceneReplicationConfig.new()
	for prop in [":position", ":rotation", ":pitch", ":crouching", ":light_on", ":hp", ":downed", ":dead", ":wounded",
			":bleed_left", ":carried_by", ":wants_evac", ":kills", ":held", ":panic", ":gear",
			":held_l", ":held_back", ":prone", ":sprinting", ":captures", ":infected", ":ir_on", ":act", ":emote", ":bleeding", ":aiming", ":shield_up",
			":revives", ":salvage", ":lean"]:
		cfg.add_property(NodePath("." + prop))
		cfg.property_set_replication_mode(NodePath("." + prop), SceneReplicationConfig.REPLICATION_MODE_ALWAYS)
	sync.replication_config = cfg
	sync.root_path = NodePath("..")
	# (0.70) 30x a second for the movement, the rest only when it changes; the picture glides
	NetSmooth.setup(sync, cfg, ["position", "rotation", "pitch"])
	add_child(sync)
	sync.set_multiplayer_authority(get_multiplayer_authority())
	NetSmooth.attach(self, sync, body, true)

func _part(parent: Node3D, pos: Vector3, size: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	parent.add_child(mi)
	mi.position = pos
	return mi

func _ready() -> void:
	mission = get_tree().current_scene
	if is_multiplayer_authority():
		inv = Game.default_loadout()
		if inv.has("rh"):
			inv["rh"]["home"] = "back"
		for hs in ["side", "b0", "b1", "b2", "b3"]:
			if inv.has(hs):
				inv[hs]["home"] = hs
		armor = String(Game.valid_loadout(Game.veteran()).get("armor", ""))
		_solo_strip()
		light_on = Game.light_start   # (0.72.9) volba v Nastavení: začít misi se zhasnutou svítilnou
		if mission.has_method("home") and mission.home() and inv.has("rh") and not inv.has("back"):
			# at home: the rifle hangs on the back, hands free (1 / Q takes it down - the range)
			inv["back"] = inv["rh"]
			inv.erase("rh")
		var ids := _kit_ids()
		(func(): mission.report_kit.rpc_id(1, ids, _from_locker(ids))).call_deferred()
		cam = Camera3D.new()
		cam.fov = Game.fov
		cam.near = 0.05
		head.add_child(cam)
		cam.current = true
		label.visible = false
		_self_shadow_init()
		_build_viewmodel()
		_update_held()
		_warm_shot.call_deferred()

## (2026-11-27, živý test na Ariho PC) První výstřel kompiloval shader stopy a záblesku u ústí
## (zásek ~140 ms). Při načítání mise (pod načítací obrazovkou) se stopa a světlo na pár snímků
## ukáží před kamerou, takže se shadery připraví předem. Jen u vlastního vojáka, nic po síti.
func _warm_shot() -> void:
	if not is_instance_valid(cam) or mission == null:
		return
	var holder := Node3D.new()
	holder.name = "WarmShot"
	cam.add_child(holder)
	holder.position = Vector3(0, 0, -1.5)
	if _tracer_mesh == null:
		_tracer_mesh = BoxMesh.new()
		_tracer_mesh.size = Vector3(0.02, 0.02, 1.0)
	for col in [Color(1.0, 0.85, 0.4), Color(0.35, 1.0, 0.45)]:
		var t := MeshInstance3D.new()
		t.mesh = _tracer_mesh
		t.material_override = Game.color_mat(col, true)
		holder.add_child(t)
	var fl := OmniLight3D.new()
	fl.light_color = Color(1.0, 0.8, 0.4)
	fl.light_energy = 0.01
	fl.omni_range = 2.0
	holder.add_child(fl)
	# (2026-12-10) the hot barrel's overlay and its smoke (GunWear), so the first long burst does not stutter
	var gw := MeshInstance3D.new()
	gw.mesh = _tracer_mesh
	gw.material_override = Game.color_mat(Color(0.2, 0.2, 0.2))
	var gwm := ShaderMaterial.new()
	gwm.shader = GunWear.SHADER
	gwm.set_shader_parameter("heat", 1.0)
	gwm.set_shader_parameter("soot", 1.0)
	gwm.set_shader_parameter("tip", holder.global_position)
	gw.material_overlay = gwm
	holder.add_child(gw)
	var gq := MeshInstance3D.new()
	gq.mesh = QuadMesh.new()
	gq.material_override = GunWear.wisp_mat()
	holder.add_child(gq)
	if mission.has_method("warm_fx"):
		mission.warm_fx(holder)       # (2026-11-27: i plameny, kouř a úlomky - první požár sekal)
	if mission.get("wreck"):
		mission.wreck.warm(holder)      # (27. 11.) plameny hořících stromů a aut
	for i in 4:
		await get_tree().process_frame
	if is_instance_valid(holder):
		holder.queue_free()

var body_gun: Node3D
var _wear: Node                  # (2026-12-10) GunWear: hot and sooty barrels
var _shown_gun := "-"
var gear := 0              # synced bitmask: which equipment is visible on the body
var merc_model: Node3D
var _sk: Skeleton3D
var _hand_r := -1
var body_anim: AnimationPlayer
var _gear_nodes := {}
var _last_body_pos := Vector3.ZERO
var _body_speed := 0.0
const GEAR_BITS := ["Gear_Belt0", "Gear_Belt1", "Gear_Belt2", "Gear_Belt3", "Gear_Backpack", "Gear_Grenade",
	"Gear_Flare", "Gear_Medkit", "Gear_Holster", "Gear_Scanner", "Gear_Vest", "Gear_Plate", "Gear_Suit"]
var armor := ""        # worn armour id (vesta / pancir), from the loadout
var _body_cs: CollisionShape3D
var _body_cap: CapsuleShape3D

## The body's hit and collision shape follows the stance on every machine: standing 1.8 m,
## crouched 1.2 m, lying (prone, down, dead) a low 0.7 m - you can shoot over a fallen friend.
func _fit_body_shape() -> void:
	var _pt := PerfLog.t0()
	_pl_fit_body_shape()
	PerfLog.took("voják._fit_body_shape", _pt)

func _pl_fit_body_shape() -> void:
	if _body_cap == null:
		return
	var h := 0.7 if (prone or downed or dead) else (1.25 if crouching else 1.8)
	if absf(_body_cap.height - h) > 0.01:
		_body_cap.height = h
		_body_cs.position.y = h / 2.0
const TEAM_COLORS := [Color(0.22, 0.24, 0.17), Color(0.18, 0.2, 0.24), Color(0.26, 0.22, 0.17), Color(0.17, 0.17, 0.17)]
const PATCH_COLORS := [Color(0.85, 0.65, 0.15), Color(0.2, 0.6, 0.95), Color(0.9, 0.25, 0.2), Color(0.4, 0.9, 0.4)]

## The mercenary as others see him: a rigged model whose gear matches his inventory.
func _build_body(data: Dictionary) -> void:
	merc_model = Game.model("merc")
	# the rig's ".R" arm is the model's anatomical left: mirrored, the gun hand is the right one
	merc_model.scale = Vector3(-1, 1, 1)
	body.add_child(merc_model)
	body_anim = merc_model.find_child("AnimationPlayer", true, false)
	if body_anim:
		for an in body_anim.get_animation_list():
			body_anim.get_animation(an).loop_mode = Animation.LOOP_NONE if an == "dead" else Animation.LOOP_LINEAR
		body_anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		body_anim.play("idle")
	var idx: int = abs(int(data["peer"])) % 4 if int(data["peer"]) != 1 else 0
	var h := display_name.hash()
	for mi in merc_model.find_children("*", "MeshInstance3D", true, false):
		_gear_nodes[String(mi.name)] = mi
		for i in mi.mesh.get_surface_count():
			var src: Material = mi.mesh.surface_get_material(i)
			if src and src.resource_name == "Uniform" and Game.camo == "":
				# (in camouflage everybody wears the pattern; the shoulder patch still tells who is who)
				mi.set_surface_override_material(i, Game.color_mat(TEAM_COLORS[idx]))
			elif src and src.resource_name == "Patch":
				mi.set_surface_override_material(i, Game.color_mat(PATCH_COLORS[idx]))
	# face, hair, beard, headgear: chosen by the player (the merc dict travels with the spawn)
	Game.apply_look(merc_model, data.get("merc", {}).get("look", {}))
	# the weapon follows the torso's turn and lean; its position is put in the right hand each frame
	var sk: Skeleton3D = merc_model.find_child("Skeleton3D", true, false)
	_sk = sk
	_hand_r = sk.find_bone("hand.R") if sk else -1
	body_gun = Node3D.new()
	if sk and sk.find_bone("spine") >= 0:
		var att := BoneAttachment3D.new()
		att.bone_name = "spine"
		sk.add_child(att)
		att.add_child(body_gun)
		var rest := sk.get_bone_global_rest(sk.find_bone("spine"))
		body_gun.transform = rest.affine_inverse() * Transform3D(Basis(), Vector3(-0.1, 1.2, -0.3))
	else:
		body.add_child(body_gun)
		body_gun.position = Vector3(-0.1, 1.2, -0.3)
	_gun_local = body_gun.transform
	body_l = Node3D.new()
	body_back = Node3D.new()
	if sk and sk.find_bone("hand.L") >= 0:
		var al := BoneAttachment3D.new()
		al.bone_name = "hand.L"
		sk.add_child(al)
		al.add_child(body_l)
		var rl := sk.get_bone_global_rest(sk.find_bone("hand.L"))
		body_l.transform = rl.affine_inverse() * Transform3D(Basis(), Vector3(0.24, 0.82, -0.04))
		var ab := BoneAttachment3D.new()
		ab.bone_name = "spine"
		sk.add_child(ab)
		ab.add_child(body_back)
		var rs := sk.get_bone_global_rest(sk.find_bone("spine"))
		# slung diagonally across the back, muzzle up
		body_back.transform = rs.affine_inverse() * Transform3D(Basis.from_euler(Vector3(-PI / 2 + 0.3, 0, 0.6)), Vector3(0.0, 1.2, 0.2))
	else:
		body.add_child(body_l)
		body.add_child(body_back)
	# (2026-12-10, Ari) the radio rides clipped on the belt at the left hip - with or without a vest
	# across the chest when there is no vest; it leaves for the hand while talking and goes once the
	# helmet radios are researched
	if sk and sk.find_bone("spine") >= 0:
		var av := BoneAttachment3D.new()
		av.bone_name = "spine"
		sk.add_child(av)
		_vest_radio = Game.model("radio")
		av.add_child(_vest_radio)
		var rv := sk.get_bone_global_rest(sk.find_bone("spine"))
		_vest_radio.transform = rv.affine_inverse() * Transform3D(Basis.from_euler(VEST_RADIO_ROT), VEST_RADIO_AT)
	_apply_gear()
	# (0.70) mud and blood on the clothes - every machine for itself
	add_child(preload("res://scripts/uniform_dirt.gd").new())
	# (2026-12-10) the ballistic minigun's belt from the ammo can on the back (mg_belt.gd)
	if Game.cmd_arg("oldbelt", "") != "1":
		add_child(preload("res://scripts/mg_belt.gd").new())
	# (2026-12-10) a hot, sooty barrel after a long burst - every machine for itself
	_wear = GunWear.new()
	add_child(_wear)

## First-person hands: sway with steps, kick on shots, swing when sprinting,
## a proper reload motion, and the slow settling of breath after a run.
## (0.68+, Ari: "the soldiers are in action") The camera itself moves with the body: a dip on every
## footfall, the weight swaying from foot to foot with a little roll, a nod in a sprint, the chest
## heaving when out of breath (and a faint breath all the time), a dip on landing. Only the eye
## moves (cam inside head): the aim, the body and what others see stay as they were. Down the
## sights only a quarter of it; Game.cam_bob (Nastavení, 0 = off) scales it all.
const BOB_STEP := 1.6        # m per step (as the footstep sounds)
var _bob_ph := 0.0
var _bob_amt := 0.0
var _bob_land := 0.0         # landing dip (m), springs back
var _bob_vy := 0.0           # fall speed last frame (for the landing)
var _bob_air := false
var _bob_idle := 0.0
## (0.70) Q/E: vykouknout za roh. Jen pohled a hlava (žádný nový pohyb nohou): hlava jde do strany
## a pohled se nakloní; zeď vedle náklon zkrátí (hlava ani hlaveň do ní nevlezou).
func _lean_tick(delta: float, inv_open: bool) -> void:
	var _pt := PerfLog.t0()
	_pl_lean_tick(delta, inv_open)
	PerfLog.took("voják._lean_tick", _pt)

func _pl_lean_tick(delta: float, inv_open: bool) -> void:
	var want := 0.0
	if not (inv_open or prone or downed or dead or sprinting or panic != "" or _mantle_t >= 0.0 or emote != 0):
		want = (1.0 if Input.is_action_pressed("lean_right") else 0.0) - (1.0 if Input.is_action_pressed("lean_left") else 0.0)
	_lean_room = 1.0
	if want != 0.0 or absf(lean) > 0.01:
		var side := signf(want if want != 0.0 else lean)
		var hy: float = head.position.y
		var from := global_position + Vector3(0, hy, 0)
		var to := from + global_transform.basis.x * side * (_lean_off() + 0.24)
		var q := PhysicsRayQueryParameters3D.create(from, to, Game.WORLD | Game.GLASS)
		q.exclude = [get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			_lean_room = clampf((from.distance_to(hit["position"]) - 0.24) / _lean_off(), 0.0, 1.0)
	lean = move_toward(lean, want * _lean_room, delta * LEAN_SPEED)
	lean = clampf(lean, -_lean_room, _lean_room)
	_lean_apply()

func _lean_off() -> float:
	return LEAN_OFF * (0.8 if crouching else 1.0)

## Kam se hlava naklonila (svět, vůči středu postavy).
func lean_offset() -> Vector3:
	return global_transform.basis.x * lean * _lean_off()

## Hlava vojáka i s náklonem (na to se dívají a míří vetřelci, když vykoukne).
func peek_point() -> Vector3:
	return global_position + Vector3(0, 1.0 if crouching else 1.5, 0) + lean_offset()

func _lean_apply() -> void:
	head.position.x = lean * _lean_off()
	head.rotation.z = -lean * LEAN_ROLL
	if _lean_cs:
		var on := absf(lean) > 0.15 and not (prone or downed or dead)
		_lean_cs.disabled = not on
		_lean_cs.position = Vector3(lean * _lean_off(), (1.0 if crouching else 1.6) - 0.08, 0.0)

## Ostatní vidí náklon na těle: trup se nakloní v páteři, hlava zůstane rovněji (jen kosti, bez klipu).
func _lean_overlay() -> void:
	if _sk == null or absf(lean) < 0.01 or dead or downed or prone:
		return
	var fwd := -body.global_transform.basis.z
	var axis := (_sk.global_transform.basis.inverse() * fwd).normalized()
	var sgn := signf(_sk.global_transform.basis.determinant())
	for pair in [["spine", 0.42], ["neck", -0.18]]:
		var i := _bone(pair[0])
		if i < 0:
			continue
		var par := _sk.get_bone_parent(i)
		var pg := _sk.get_bone_global_pose(par).basis.get_rotation_quaternion() if par >= 0 else Quaternion()
		var r := Quaternion(axis, lean * float(pair[1]) * sgn)
		_sk.set_bone_pose_rotation(i, (pg.inverse() * r * pg) * _sk.get_bone_pose_rotation(i))

func _cam_bob(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_cam_bob(delta)
	PerfLog.took("voják._cam_bob", _pt)

func _pl_cam_bob(delta: float) -> void:
	if cam == null:
		return
	var k := float(Game.cam_bob)
	var hs := Vector2(velocity.x, velocity.z).length()
	var floor_ := is_on_floor() and _mantle_t < 0.0
	# how much of the walk shows: 0 standing, 1 walking, more running; crouched/prone/crawling less
	var want := clampf(hs / WALK, 0.0, 1.7) if floor_ else 0.0
	if prone or downed:
		want *= 0.6
	elif crouching:
		want *= 0.75
	_bob_amt = lerpf(_bob_amt, want, clampf(delta * 6.0, 0.0, 1.0))
	_bob_ph = fmod(_bob_ph + delta * hs / BOB_STEP * PI, TAU * 2.0) if floor_ else _bob_ph
	# landing: the knees take it
	if floor_ and _bob_air and _bob_vy < -2.0:
		_bob_land = minf(0.12, (-_bob_vy - 1.5) * 0.028)
	_bob_air = not is_on_floor()
	_bob_vy = velocity.y
	_bob_land = move_toward(_bob_land, 0.0, delta * 0.45)
	var run := 1.0 + (0.6 if sprinting else 0.0)
	var a := _bob_amt * run
	var sv := sin(_bob_ph)
	var pos := Vector3(
		sv * 0.018 * a,                                        # the weight from foot to foot
		-(1.0 - absf(cos(_bob_ph))) * 0.03 * a,                # down on each footfall
		0.0)
	var rot := Vector3(
		-absf(cos(_bob_ph)) * 0.012 * a * (1.5 if sprinting else 0.6),    # a nod with each step
		0.0,
		-sv * 0.011 * a)                                       # a roll with the weight
	# breathing: always a little, hard after a run (the chest heaves, the head with it)
	_bob_idle += delta * lerpf(1.6, 3.4, breath)
	var bh := 0.004 + breath * 0.022
	pos.y += sin(_bob_idle) * bh
	rot.x += sin(_bob_idle - 0.6) * (0.003 + breath * 0.012)
	pos.y -= _bob_land
	rot.x -= _bob_land * 0.5
	var sight := aiming and not bracing
	var m := k * (0.25 if sight else 1.0)
	cam.position = cam.position.lerp(pos * m, clampf(delta * 18.0, 0.0, 1.0))
	cam.rotation = cam.rotation.lerp(rot * m, clampf(delta * 18.0, 0.0, 1.0))

var _vm_t := 0.0
var _conv := Vector2.ZERO      # (2026-11-26) pitch/yaw the gun in the eyes' view turns to aim its barrel at the crosshair
var _conv_d := 25.0            # how far the crosshair's point is (smoothed)
const CONV_MAX := 0.2          # rad, at most
const CONV_NEAR := 2.5         # m: closer than this the barrel aims at this distance
const CONV_FAR := 120.0
var _vm_kick := 0.0
var _swing := 0.0            # melee swing timer
var _fp_strike_vr := false   # (0.62) the swing is Ari's VR blow (fp_strike_<item>)
var _strike_seg := Vector3.ZERO   # (0.62) the part of the VR clip this blow plays: start, end, hit (s)
var _strike_last := -1            # (which of the recorded blows went last - never twice in a row)
var _quick_id := ""               # (0.62) the blade from the belt in the hand for one quick cut (V)
const VM_R := {"rifle": Vector3(0.17, -0.18, -0.4), "sniper": Vector3(0.17, -0.19, -0.42), "plasma_rifle": Vector3(0.17, -0.18, -0.4), "shotgun": Vector3(0.17, -0.19, -0.42), "autocannon": Vector3(0.2, -0.24, -0.48),
	"minigun": Vector3(0.21, -0.3, -0.42), "laser_minigun": Vector3(0.21, -0.3, -0.42), "plasma_minigun": Vector3(0.21, -0.3, -0.42), "rocket_launcher": Vector3(0.21, -0.1, -0.3),
	"a_minigun": Vector3(0.21, -0.3, -0.42), "a_cannon": Vector3(0.21, -0.3, -0.42), "a_rocket": Vector3(0.21, -0.1, -0.3), "a_mg": Vector3(0.19, -0.24, -0.42)}
const VM_ONE_R := Vector3(0.2, -0.2, -0.36)
const VM_ONE_L := Vector3(-0.2, -0.2, -0.36)
## (2026-11-26) Turns the gun in the eyes' view so that its barrel's axis goes through the point the
## crosshair is on (a ray from the camera, smoothed), as long as the gun is held ready (not through a
## sight - that has its own line -, sprinting, reloading, swinging...). Measured on the gun as it is
## now, so Ari's own correction from the Dílna (fp/<gun>) stays, only the aim of the barrel follows.
## Returns the pitch and yaw to add; outside the ready pose it goes back to nothing.
func _barrel_converge(delta: float, rid: String, ready_: bool) -> Vector2:
	var wm: Node3D = gun.get_node_or_null("Weapon") if gun else null
	var item: Dictionary = Game.ITEMS.get(rid, {})
	var on: bool = ready_ and wm != null and item.get("type", "") == "weapon" and not item.get("blunt", false) \
		and not item.get("melee", false) and item.has("damage") and _vm_kick < 0.05
	if not on:
		_conv = _conv.move_toward(Vector2.ZERO, delta * 0.8)
		return _conv
	var tipv: Variant = _barrel_tip(wm)
	if tipv == null:
		return _conv
	# how far the crosshair's point is
	var cxf := cam.global_transform
	var q := PhysicsRayQueryParameters3D.create(cxf.origin, cxf.origin - cxf.basis.z * CONV_FAR, Game.WORLD | Game.GLASS | 4)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var dist := CONV_FAR
	if hit:
		dist = cxf.origin.distance_to(hit.position)
	_conv_d = lerpf(_conv_d, clampf(dist, CONV_NEAR, CONV_FAR), clampf(delta * 10.0, 0.0, 1.0))
	# in the camera's space: the barrel as it is now
	var gx := gun.transform * wm.transform
	var p: Vector3 = gx * (tipv as Vector3)
	var d: Vector3 = (gx.basis * Vector3(0, 0, -1)).normalized()
	var want := (Vector3(0, 0, -_conv_d) - p).normalized()
	var dy := atan2(-want.x, -want.z) - atan2(-d.x, -d.z)
	var dp := asin(clampf(want.y, -1.0, 1.0)) - asin(clampf(d.y, -1.0, 1.0))
	var k := clampf(delta * 8.0, 0.0, 1.0)
	_conv.x = clampf(_conv.x + dp * k, -CONV_MAX, CONV_MAX)
	_conv.y = clampf(_conv.y + dy * k, -CONV_MAX, CONV_MAX)
	return _conv

func _viewmodel_motion(delta: float, speed: float) -> void:
	if gun == null:
		return
	_vm_t += delta * speed * (2.6 if sprinting else 2.2)
	_vm_kick = max(0.0, _vm_kick - delta * 7.0)
	_swing = max(0.0, _swing - delta * _swing_speed)
	if _swing <= 0 and _quick_id != "":
		_quick_id = ""
		_update_held()          # (the quick cut is over: the gun is back in the hand)
	if _swing <= 0 and _swing_holder and is_instance_valid(_swing_holder):
		_swing_holder.position -= _swing_off
		_swing_off = Vector3.ZERO
		_swing_holder = null
	# (0.57) parts on the gun: a heavy scope or a long suppressor come up to the eye slower
	var k: float = clamp(delta * 12.0 * Game.part_mult(item_in("rh").get("id", ""), "ads", merc), 0.0, 1.0)
	var bob: Vector3 = Vector3(sin(_vm_t) * 0.012, -abs(cos(_vm_t)) * 0.01, 0) * clamp(speed / 2.6, 0.0, 1.6)
	var r := item_in("rh")
	var rid: String = r.get("id", "")
	var two := Game.two_handed(rid)
	var base: Vector3 = VM_R.get(rid, VM_ONE_R)
	var rot := Vector3(0.02, 0.06, 0)
	if Game.ITEMS.get(rid, {}).get("blunt", false) or Game.ITEMS.get(rid, {}).get("sabre", false):
		# club (and the sabre): low on the right, tip leaning out to the right
		base = Vector3(0.25, -0.27, -0.46)
		rot = Vector3(-0.1, 0.1, -0.3)
	var sl := _sight_line() if aiming and (two or pistol_grip()) else {}
	if not sl.is_empty():
		base = sl["pos"]
		rot = sl["rot"]
		bob *= 0.25           # the eye stays behind the sight: only a little of the walk shows
	elif aiming and two:
		base = Vector3(0.0, -0.165, -0.3) if not rid in ["rocket_launcher", "a_rocket"] else Vector3(0.12, -0.09, -0.22)
		rot = Vector3(0, 0, 0)
	elif aiming and pistol_grip():
		base = Vector3(0.0, -0.105, -0.34)      # both hands, sights in front of the eye
		rot = Vector3(0, 0, 0)
	elif pistol_grip():
		base = Vector3(0.1, -0.17, -0.38)       # both hands, low ready, a little to the right
	if bracing:
		# braced against the hip, pulled in and a bit to the centre
		base = Vector3(base.x * 0.55, base.y - 0.03, base.z + 0.08)
		rot = Vector3(0.0, 0.02, 0.0)
	if sprinting:
		# weapon swung low across the body, swinging with the stride
		base = Vector3(0.12, -0.32, -0.32) + Vector3(sin(_vm_t) * 0.04, -abs(cos(_vm_t)) * 0.04, 0)
		rot = Vector3(0.35 + sin(_vm_t) * 0.06, 0.9, 0.45)
	# (2026-11-16, Ari: „třetí ruka“) after the sprint's pose: before, sprinting put the gun with
	# both hands back in view while the left hand already held the radio
	if _radio_lower > 0.01:
		# the left hand lets go, the gun sinks in the right hand out of sight
		base = base.lerp(Vector3(0.32, -0.8, -0.3), _radio_lower)
		rot = rot.lerp(Vector3(1.0, 0.55, 0.35), _radio_lower)
	# reload: tilt in, hold, back up (the magazine drops at a quarter)
	var rl := 0.0
	var reloading := busy > 0 and busy_total > 0 and busy_text.begins_with("Přebíj")
	# pistol and revolver: full hand-made reloads (after Ari's videos)
	_vm_base_now = base
	var ra := _reload_anim(delta, rid, reloading)
	base += ra[0]
	rot += ra[1]
	if _fp_vr:
		k = 1.0
	# which right-hand grip shows: both hands on the gun, or the right hand alone (the left
	# is busy reloading, or holds something)
	var busy_l := (reloading and rid in ["pistol", "magnum", "shotgun"]) or _rev_open > 0.05 or _fp_hand_busy or held_l == "radio" or _radio_lower > 0.3
	var g2 := gun.get_node_or_null("GripTwo")
	var g1 := gun.get_node_or_null("GripOne")
	if g2 and g1:
		g2.visible = (pistol_grip() or Game.two_handed(rid)) and not busy_l
		g1.visible = not g2.visible
	_lower_left = busy_l and inv.has("lh")
	# digging in the backpack: hands drop out of view
	var dig := 1.0 if (busy > 0 and busy_stand and not _fp_vr) else 0.0
	var target: Vector3 = base + bob + Vector3(0.0, -0.1 * rl - 0.4 * dig, 0.05 * _vm_kick)
	gun.position = gun.position.lerp(target, k)
	# the eye is behind the sight once the gun has come up and settled
	# (it stays there through the recoil of a shot: the kick throws the gun back a few cm, the
	# eye does not leave the sight - before, the scope's picture went out after every shot)
	# (2026-11-13) "settled" = within 2 cm / 2.3 degrees: before (6 mm / 1.1 degrees) the eye often
	# never got there while walking, after a sprint or with a slow frame rate, and the eye looked at
	# the dark back of the sight's housing instead of through it (the "black flap")
	var settled := gun.position.distance_to(base) < SIGHT_SNAP and absf(gun.rotation.x - rot.x) < 0.04
	_sight_on = not sl.is_empty() and rl <= 0.0 and (settled or (_sight_on and gun.position.distance_to(base) < 0.09))
	_scope_tick(sl)
	# (2026-11-26, Ari: „laser jde jiným směrem, než míří hlaveň, jako by křivo“) the barrel points
	# at what the crosshair is on: before, the hip pose (yaw 0.06, the gun on the right) crossed the
	# line of sight about 3 m out and the beam/tracer from the muzzle to the hit left it at an angle
	var conv := _barrel_converge(delta, rid, sl.is_empty() and not sprinting and rl <= 0.0 and ra[0] == Vector3.ZERO \
		and _radio_lower <= 0.01 and _swing <= 0.0 and not _fp_vr and dig <= 0.0 and busy <= 0.0)
	rot.x += conv.x
	rot.y += conv.y
	gun.rotation.x = lerp(gun.rotation.x, rot.x + _vm_kick * 0.12 * kick_mult - rl * 0.5, k)
	gun.rotation.y = lerp(gun.rotation.y, rot.y, k)
	gun.rotation.z = lerp(gun.rotation.z, rot.z + rl * 0.7, k)
	_fp_hand_snap()
	if gun_l:
		# the left hand puts its thing down while it helps reload the right gun
		_lower_l_t = move_toward(_lower_l_t, 1.0 if _lower_left else 0.0, delta * 4.0)
		var lt: Vector3 = VM_ONE_L + Vector3(-bob.x, bob.y, 0) + Vector3(0, -0.4 * dig - 0.45 * _lower_l_t, 0)
		if sprinting:
			lt += Vector3(0, -0.15, 0.05)
		if Game.is_shield(item_in("lh").get("id", "")):
			# low and to the side; up to the face (its window before the eyes) on the right button
			_shield_k = move_toward(_shield_k, 1.0 if shield_up else 0.0, delta * 3.5)
			lt += Vector3(0.0, -0.38, 0.06).lerp(Vector3(0.2, -0.06, 0.02), _shield_k)
		gun_l.position = gun_l.position.lerp(lt, k)
	# melee swing
	if _swing > 0 and not _fp_strike_vr:
		var holder: Node3D = gun_l if _swing_left else gun
		var side := -1.0 if _swing_left else 1.0
		var ph := 1.0 - _swing
		var sid: String = item_in("lh" if _swing_left else "rh").get("id", "")
		var sclip := AnimClips.find("fp", "strike", sid)
		if _swing_kind == 6:
			# bayonet: back a hand's width, then the lunge, and slowly back on target
			var back6 := smoothstep(0.0, 0.25, ph) * (1.0 - smoothstep(0.25, 0.4, ph))
			var out6 := smoothstep(0.25, 0.42, ph) * (1.0 - smoothstep(0.6, 1.0, ph))
			holder.rotation = Vector3(0.12, -0.05, 0.0) * back6 + Vector3(-0.06, 0.1, 0.0) * out6
			_swing_shift(holder, Vector3(0.02, -0.02, 0.1) * back6 + Vector3(-0.06, 0.03, -0.3) * out6)
		elif not sclip.is_empty():
			# a blow made in the editor (Animace, Z očí: Úder)
			var st := ph * float(sclip.get("delka", 1.0))
			for e in AnimClips.events_between(sclip, _sw_last if _sw_last <= st else -1.0, st):
				if String(e).begins_with("zvuk:"):
					Game.play_ui(self, String(e).substr(5), -4)
			_sw_last = st
			var g := AnimClips.xform(sclip, "zbran", st)
			var e3 := g.basis.get_euler()
			holder.rotation = Vector3(e3.x, e3.y * side, e3.z * side)
			_swing_shift(holder, Vector3(g.origin.x * side, g.origin.y, g.origin.z))
		elif _swing_kind == 0:
			# knife: a quick thrust forward
			var sw := sin(ph * PI)
			holder.rotation = Vector3(-0.9 * sw, 0.6 * sw * side, 0.4 * sw)
			_swing_shift(holder, Vector3(-0.15 * sw * side, 0.05 * sw, -0.12 * sw))
		elif _swing_kind == 4:
			# knife: up high, point down - then a hard stab down and forward
			var up4 := smoothstep(0.0, 0.35, ph) * (1.0 - smoothstep(0.35, 0.55, ph))
			var dn4 := smoothstep(0.35, 0.55, ph) * (1.0 - smoothstep(0.7, 1.0, ph))
			holder.rotation = Vector3(1.6, 0.2, 0.3) * up4 + Vector3(-1.2, 0.1, 0.2) * dn4
			_swing_shift(holder, Vector3(-0.05, 0.22, 0.05) * up4 + Vector3(-0.08, -0.06, -0.18) * dn4)
		elif _swing_kind == 5:
			# knife: a wide slash from the right shoulder across to the left hip
			var a5 := smoothstep(0.0, 0.3, ph) * (1.0 - smoothstep(0.3, 0.45, ph))
			var b5 := smoothstep(0.3, 0.5, ph) * (1.0 - smoothstep(0.7, 1.0, ph))
			holder.rotation = Vector3(0.6, -0.5, -0.9) * a5 + Vector3(-0.7, 0.9, 1.0) * b5
			_swing_shift(holder, Vector3(0.1, 0.12, 0.02) * a5 + Vector3(-0.28, -0.1, -0.12) * b5)
		else:
			# club: raise it back (wind-up), bring it down hard, recover
			var up := smoothstep(0.0, 0.3, ph) * (1.0 - smoothstep(0.3, 0.45, ph))
			var down := smoothstep(0.3, 0.45, ph) * (1.0 - smoothstep(0.6, 1.0, ph))
			var dx := 0.0     # sideways travel: + = from right to left
			match _swing_kind:
				2: dx = 1.0
				3: dx = -1.0
			dx *= side if _swing_left else 1.0
			# wind-up: club tilted back over the shoulder, start corner of the diagonal
			var rot_up := Vector3(0.9, 0.25 * dx, -0.55 * dx)
			var pos_up := Vector3(0.08 * dx, 0.14, -0.04)
			# strike: club swept forward and down through the target to the opposite corner
			var rot_dn := Vector3(-1.5, -0.3 * dx, 0.55 * dx)
			var pos_dn := Vector3(-0.14 * dx, -0.1, -0.14)
			holder.rotation = rot_up * up + rot_dn * down
			_swing_shift(holder, pos_up * up + pos_dn * down)
	elif gun_l:
		gun_l.rotation = gun_l.rotation.lerp(Vector3(0.02, -0.06, 0), k)
	# minigun barrels spin
	if rid in ["minigun", "laser_minigun", "plasma_minigun"]:
		var b: Node3D = gun.find_child("MinigunBarrels", true, false)
		if b:
			b.rotate_object_local(Vector3(0, 0, 1), spin * delta * 40.0)

# ---- minigun sound: the barrels spin up, the gun roars in a loop, then winds down ---------
var _mg_last := -10.0
var _casing_n := 0
var _mg_loop: AudioStreamPlayer3D
var _mg_firing := false
func _mg_tick() -> void:
	var _pt := PerfLog.t0()
	_pl_mg_tick()
	PerfLog.took("voják._mg_tick", _pt)

func _pl_mg_tick() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var firing := now - _mg_last < 0.15
	if firing and not _mg_firing:
		if _mg_loop == null:
			_mg_loop = AudioStreamPlayer3D.new()
			var st: AudioStreamWAV = (Game.sound("minigun_fire") as AudioStreamWAV).duplicate()
			st.loop_mode = AudioStreamWAV.LOOP_FORWARD
			st.loop_begin = 0
			st.loop_end = int(st.get_length() * st.mix_rate)
			_mg_loop.stream = st
			_mg_loop.unit_size = 6.0
			_mg_loop.max_distance = 90.0
			_mg_loop.bus = "SFX"
			_mg_loop.volume_db = -1.0
			add_child(_mg_loop)
			_mg_loop.position = Vector3(0, 1.2, 0)
		_mg_loop.play()
	elif not firing and _mg_firing:
		if _mg_loop:
			_mg_loop.stop()
		Game.play_at(mission, "minigun_stop", global_position + Vector3.UP, -2)
	_mg_firing = firing

@rpc("any_peer", "call_local", "unreliable")
func _mg_spinup() -> void:
	Game.play_at(mission, "minigun_spin", global_position + Vector3.UP, -2)

## Moves the swinging hand by @a off from where it would be (no drift frame to frame).
var _swing_off := Vector3.ZERO
var _sw_last := -1.0
var _swing_holder: Node3D
func _swing_shift(holder: Node3D, off: Vector3) -> void:
	if _swing_holder == holder:
		holder.position -= _swing_off
	holder.position += off
	_swing_off = off
	_swing_holder = holder

func _gear_mask() -> int:
	var m := 0
	for i in 4:
		if inv.has("b%d" % i): m |= 1 << i
	for s in Game.pack_slots():
		if inv.has(s): m |= 1 << 4
	for s in inv:
		var id: String = inv[s]["id"]
		if id == "grenade": m |= 1 << 5
		if id == "flare": m |= 1 << 6
		if id == "medkit": m |= 1 << 7
		if (id == "pistol" or id == "magnum") and s != "rh" and s != "lh": m |= 1 << 8
	if armor == "vesta" or armor == "pancir": m |= 1 << 10      # (ARM-02 is a vest too)
	if armor == "oblek": m |= 1 << 12      # (2026-11-27) ARM-03, the alloy suit over the camouflage
	return m

func _apply_gear() -> void:
	for i in GEAR_BITS.size():
		var n: Node3D = _gear_nodes.get(GEAR_BITS[i])
		if n:
			n.visible = (gear >> i) & 1 == 1
	# 0.57: the vest chosen for looks gives way to real armour (ballistic vest, alloy plates)
	var suit := (gear >> 12) & 1 == 1
	var armoured := (gear >> 10) & 1 == 1 or (gear >> 11) & 1 == 1 or suit
	for nm in ["Look_VestHarness", "Look_VestCarrier", "Look_VestRig", "Look_VestBandolier", "Look_VestWeb"]:
		var v: Node3D = _gear_nodes.get(nm)
		if v:
			v.visible = v.get_meta("look_on", nm == "Look_VestHarness") and not armoured
	# (2026-11-27) under the ARM-03 suit's thigh and knee plates: no cargo pockets, no knee pads
	for nm in ["Look_PantsCargo", "Look_KneePads"]:
		var v2: Node3D = _gear_nodes.get(nm)
		if v2:
			v2.visible = v2.get_meta("look_on", false) and not suit

func _animate_body(delta: float) -> void:
	if body_anim == null:
		return
	var moved := global_position - _last_body_pos
	moved.y = 0
	_last_body_pos = global_position
	_body_speed = lerp(_body_speed, moved.length() / max(delta, 0.001), 0.2)
	var want := "idle"
	var has := func(n: String) -> bool: return not AnimClips.get_clip("tp_body_" + n).is_empty()
	# how fast he turns on the spot (0.56: the feet step round with him)
	var yaw := global_rotation.y
	_turn_rate = lerpf(_turn_rate, wrapf(yaw - _last_yaw, -PI, PI) / maxf(delta, 0.001), 0.15)
	_last_yaw = yaw
	if dead:
		want = "dead"
		if _body_want in ["dead", "dead_crouch"]:
			want = _body_want             # chosen as he fell
		elif (_body_want.begins_with("crawl") or _body_want.begins_with("crouch")) and has.call("dead_crouch"):
			want = "dead_crouch"          # from his knees
	elif downed and carried_by > 0 and has.call("dragged"):
		want = "dragged"          # (Ari's afk) sitting, pulled along by the shoulders
	elif downed:
		# wounded: on hands and knees, crawling when moving
		want = "crawl_hurt" if _body_speed > 0.15 else "crawl_idle"
	elif _dragging() and has.call("drag"):
		want = "drag"             # (Ari's afk) facing the one he drags, going backwards
	elif prone:
		want = "prone_crawl" if _body_speed > 0.2 else "prone"
		if act == 1 and has.call("prone_reload"):
			want = "prone_reload"
	elif act == 7 and has.call("climb"):
		want = "climb"
	elif act == 8 and _air_t > 0.8 and has.call("fall"):
		want = "fall"             # a long drop (0.57, afk)
	elif act == 8 and has.call("jump"):
		want = "jump"
	elif panic == "drop" and has.call("panic"):
		want = "panic"
	elif act == 3 and _body_speed < 0.3 and has.call("dig"):
		want = "dig"
	elif sprinting:
		want = "sprint"
	elif crouching or ((act == 3 or act == 4) and _body_speed < 0.3):
		want = "crouch_walk" if _body_speed > 0.3 else "crouch"
		if want == "crouch" and absf(_turn_rate) > TURN_STEP and has.call("crouch_turn_left"):
			want = "crouch_turn_left" if _turn_rate > 0.0 else "crouch_turn_right"
		elif want == "crouch" and aiming and has.call("crouch_aim"):
			want = "crouch_aim"
	elif _body_speed > 3.2:
		want = "run"
	elif _body_speed > 0.3:
		want = "walk"
	elif absf(_turn_rate) > TURN_STEP and has.call("turn_left"):
		want = "turn_left" if _turn_rate > 0.0 else "turn_right"
	elif aiming and has.call("idle_aim"):
		want = "idle_aim"
	# 0.57 (afk): shooting - the gun kicks in his hands, standing, walking or running
	if Time.get_ticks_msec() / 1000.0 - _fired_at < 0.35:
		var fw: String = {"idle": "fire", "idle_aim": "fire", "walk": "fire_walk", "run": "fire_run", "crouch": "crouch_fire", "crouch_aim": "crouch_fire", "crouch_walk": "crouch_fire_walk"}.get(want, "")
		if fw != "" and has.call(fw):
			want = fw
	_body_want = want
	# the model's own movement under it (a movement made only in the editor stands on its nearest one)
	var play := want
	if not body_anim.has_animation(play):
		play = {"prone_reload": "prone", "climb": "crouch", "jump": "idle", "fall": "idle", "fire": "idle", "fire_walk": "walk", "fire_run": "run", "crouch_fire": "crouch", "crouch_fire_walk": "crouch_walk", "panic": "crouch", "dig": "crouch",
			"idle_aim": "idle", "crouch_aim": "crouch", "turn_left": "idle", "turn_right": "idle", "crouch_turn_left": "crouch",
			"crouch_turn_right": "crouch"}.get(want, "downed" if dead or downed else "idle")
		if not body_anim.has_animation(play):
			play = "idle"
	if body_anim.current_animation != play:
		body_anim.play(play, 0.25)
	body_anim.advance(0.0 if dead and body_anim.current_animation_position > 0.3 else delta)
	_body_clip(delta, moved)
	# dead: on the back. wounded: upright on all fours. prone: on the belly, arms ahead.
	var rx := PI / 2 if dead else (-PI / 2 if prone and not downed else 0.0)
	var lay := dead or (prone and not downed)
	if bool(AnimClips.get_clip(_bclip_id if _bclip_id != "" else "tp_body_" + String(body_anim.current_animation)).get("vlastni_poloha", false)):
		# a movement (from Mixamo) that lies down or falls by itself
		rx = 0.0
		lay = false
	merc_model.rotation.x = lerp_angle(merc_model.rotation.x, rx, delta * 6.0)
	# dragging (Ari): the one who drags looks where his camera looks - over the helmet of the one he
	# holds by the jacket in front of him, and goes backwards; the one dragged sits with his back to him
	var ry := 0.0
	if _body_want == "dragged":
		var c: Node3D = mission.actors.get_node_or_null("P%d" % carried_by)
		if c:
			ry = wrapf(c.global_rotation.y - body.global_rotation.y, -PI, PI)
	merc_model.rotation.y = lerp_angle(merc_model.rotation.y, ry, delta * 8.0)
	merc_model.position.y = lerp(merc_model.position.y, 0.18 if lay else 0.0, delta * 6.0)
	merc_model.position.z = lerp(merc_model.position.z, (-0.9 if dead else 0.9) if lay else 0.0, delta * 6.0)
	if not (dead or downed or prone or sprinting) and not _body_want in FULL_BODY:
		_hold_pose(delta)
		_emote_pose(delta)
	elif prone and not (dead or downed) and act == 5:
		_prone_throw(delta)
	_pose_fade(delta)
	if _body_want == "drag":
		_drag_hand()
	elif is_instance_valid(_drag_ex):
		remove_collision_exception_with(_drag_ex)
		_drag_ex.remove_collision_exception_with(self)
		_drag_ex = null
	_hit_overlay(delta)
	_lean_overlay()
	# (2026-11-16) aiming or shooting: the long gun goes up into the shoulder (_shoulder_gun)
	_sh_k = move_toward(_sh_k, 1.0 if _shoulder_ok() else 0.0, delta / SHOULDER_IN)
	# (2026-11-26) not aiming and not shooting: the rifle stays in the shoulder, muzzle down (low ready)
	_carry_k = move_toward(_carry_k, 1.0 if _carry_on() else 0.0, delta / CARRY_IN)
	if _sh_k > 0.001:
		_aim_bend()
	# the long gun sits in the right hand (follows the arms in every pose), not on the belly
	if _sk and _hand_r >= 0 and body_gun:
		var hand := _sk.global_transform * _sk.get_bone_global_pose(_hand_r)
		var posed := not (dead or downed or prone or sprinting) and emote == 0
		var mx := posed and _mixamo_hold()
		if mx:
			_mixamo_gun(hand)
		elif act != 0 and posed and _lock_item == held and bool(Game.tweaks.get("lock/" + held, true)):
			# locked in the hand (Animace): the thing turns with the hand in every movement - taken
			# into the hand as the action starts (its first moment), where the game would hold it
			if _lock_act != act:
				_lock_act = act
				var si2 := _bone("spine")
				if si2 >= 0 and body_gun.get_parent() is BoneAttachment3D:
					var w2: Transform3D = _sk.global_transform * _sk.get_bone_global_pose(si2) * _gun_local
					w2.origin = hand.origin + hand.basis.y.normalized() * -0.05
					_lock_rel = hand.affine_inverse() * w2
			_gun_to(hand * _lock_rel)
		else:
			if body_gun.transform.basis != _gun_local.basis:
				body_gun.transform = _gun_local
			body_gun.global_position = hand.origin + hand.basis.y.normalized() * -0.05
			_lock_act = 0
			if act == 0 and posed and held != "":
				# how it sits in the hand while just holding it (this frame's spine, not the lagging attachment)
				var si := _bone("spine")
				var w := _gun_local
				if si >= 0 and body_gun.get_parent() is BoneAttachment3D:
					w = _sk.global_transform * _sk.get_bone_global_pose(si) * _gun_local
				else:
					w = body_gun.global_transform
				w.origin = hand.origin + hand.basis.y.normalized() * -0.05
				_lock_rel = hand.affine_inverse() * w
				_lock_item = held
		if not (dead or downed or prone or sprinting) and emote == 0 and not mx:
			_left_hand_ik()
	# fallen: the hands are empty (the gun lies by him), only the slung one stays on the back
	if body_gun:
		body_gun.visible = not (dead or downed or emote != 0)
	if body_l:
		body_l.visible = not (dead or downed)

## 0.57 (reset after Ari): a long gun is simply carried by the Mixamo movement's own hands - the
## right hand holds the grip, the barrel points at the left hand. No pose of our own over the
## arms, no pulling of the left hand: what Mixamo does, the gun does with it. During an action
## (the reload from Mixamo, a throw...) it stays locked in the right hand as it last sat.
func _mixamo_hold() -> bool:
	if has_meta("old_hold") or held == "" or held_l != "":
		return false
	if Game.ITEMS.get(held, {}).get("type", "") != "weapon":
		return false
	return String(AnimClips.get_clip(_bclip_id).get("zdroj", "")) in ["Mixamo", "afk"]

var _grip_cal := {}
func _mixamo_gun(hand: Transform3D) -> void:
	var origin := hand.origin + hand.basis.y.normalized() * -0.05
	if act != 0 and _lock_item == held:
		_gun_to(hand * _lock_rel)
		return
	var li := _bone("hand.L")
	var si := _bone("spine")
	if li < 0 or si < 0 or body_gun.get_child_count() == 0:
		return
	var m: Node3D = body_gun.get_child(0)
	var lh: Vector3 = (_sk.global_transform * _sk.get_bone_global_pose(li)).origin
	var up := Vector3.UP.lerp((_sk.global_transform.basis * _sk.get_bone_global_pose(si).basis).y.normalized(), 0.0)      # (world up: the gun stays upright)
	var to_l := lh - origin
	if to_l.length() < 0.08 or to_l.length() > 0.75:
		# the left hand is off the gun (one-handed, or busy): it stays as it sat in the right hand
		if _lock_item == held:
			_gun_to(hand * _lock_rel)
		else:
			body_gun.transform = _gun_local
			body_gun.global_position = origin
		# a handgun: Ari's correction for this movement (Dílna, "tpa/<gun>@<movement>", in the gun's frame)
		var adj := Game.tweak_xform("tpa/%s@%s" % [held, _bclip_id.trim_suffix("_heavy").trim_suffix("_pistol")])
		if adj != Transform3D():
			body_gun.transform = body_gun.transform * adj
		if _sh_k > 0.001:
			_gun_to(_shoulder_gun(body_gun.global_transform, hand.origin, lh, m))
		return
	# the roll: standing still (both hands calmly on the gun) the trunk's "up" is the gun's up, and
	# how that sits in the wrist is remembered; in every other movement the gun turns with the wrist
	# (the trunk alone flips it over when the gun is carried low or across the chest)
	var dir := to_l.normalized()
	var calm := _bclip_id.begins_with("tp_body_idle") or _bclip_id == "tp_body_crouch"
	var hb := hand.basis.orthonormalized()
	if not calm and _grip_cal.has(held):
		up = (hb * (_grip_cal[held] as Basis)).y.normalized()
	if absf(dir.dot(up)) > 0.97:
		up = Vector3.UP if absf(dir.y) < 0.9 else -(_sk.global_transform.basis * _sk.get_bone_global_pose(si).basis).z.normalized()
	var B := Basis.looking_at(dir, up)
	if calm:
		_grip_cal[held] = hb.inverse() * B
	var sc := body_gun.global_transform.basis.get_scale().abs()      # (a mirrored parent reports a negative scale: that would turn the gun inside out)
	var w := afk_gun_xform(B, origin, m, sc, held, _bclip_id)
	if _sh_k > 0.001:
		_gun_to(_shoulder_gun(w, hand.origin, lh, m))
	else:
		_gun_to(w)
	_lock_rel = hand.affine_inverse() * w
	_lock_item = held

## ---- (2026-11-16, Ari: „vojáci to vůbec nemají opřené o rameno a při střelbě to taky nevypadá
## nejlépe“) The afk movements carry the gun low across the chest. Aiming (synced `aiming`) or
## shooting (`_fired_at`, every machine), a long gun now goes up into the right shoulder: the butt
## into the pocket under the shoulder joint, the barrel along his look (pitch too - the trunk and
## the neck bend with it), both arms reach it by IK and the hands turn with the gun. Each shot kicks
## it back into the shoulder and the muzzle up (with the gun's own `kick`). Only the picture: nothing
## new goes over the net, the movements themselves stay as they are.
const SHOULDER_IN := 0.16          # s to bring it up (and down again)
const SHOULDER_HOLD := 0.9         # s after the last shot it stays up without aiming
const SHOULDER_POCKET := Vector3(-0.05, -0.04, 0.03)      # from the shoulder joint: x right, y up, z forward (along the look)
const SHOULDER_BEND := [["spine", 0.45], ["neck", 0.3]]   # how much of the look up/down each bone takes
const MODE_BEND := {"hip": [["spine", 0.2], ["neck", 0.5]], "pistol": [["spine", 0.35], ["neck", 0.35]]}
const TUBE_POCKET := Vector3(0.08, 0.11, 0.0)       # the tube's axis over the shoulder, beside the head
const TUBE_REST := 0.42                             # (old: where along the tube it lay on the shoulder)
const TUBE_GRIP := 0.24                             # m the right-hand grip is in front of the shoulder (on the shoulder)
const HIP_POCKET := Vector3(0.2, 0.12, 0.3)         # the right hand's grip from the hips (x right, y up, z forward)
const HIP_PITCH := 0.45                             # from the hip the barrel follows the look only this far up/down
const PISTOL_POCKET := Vector3(0.03, 0.1, 0.38)     # the grip from the neck: out in front, the sights at the eyes
const KICK_BACK := 0.035           # m into the shoulder per shot (x the gun's kick, capped)
const KICK_RISE := 0.07            # rad the muzzle rises per shot
const KICK_TIME := 0.075           # s the kick dies away
var _sh_k := 0.0
## ---- (2026-11-26, Ari: „vojáci pořád drží divně pušky při chůzi a běhu“) The afk rifle walks and
## runs carry the gun low across the belly with stiff arms (Rifle_Walk: the right arm has 2 keys).
## Now a long gun stays in the shoulder ALWAYS (standing, walking, running, crouched - not in a sprint,
## an action, an emote, lying), only when he neither aims nor shoots it is in the "low ready": the butt
## in the shoulder, the muzzle down in front of him and a little to the left. Aiming / shooting it
## comes up along the look as before (16. 11.). Only the picture: nothing new over the net.
const CARRY_IN := 0.22             # s to go from the low ready to the aim (and back)
const CARRY_DOWN := 0.3            # rad the muzzle is down standing / walking
const CARRY_DOWN_RUN := 0.42       # ... running
const CARRY_YAW := 0.22             # rad the muzzle turns in front of the body (to his left)
const CARRY_LOOK := 0.3            # how much of the look up/down the lowered muzzle still follows
const CARRY_HOLD := 1.6            # s after the last shot the gun stays up (then it goes down)
var _carry_k := 0.0
static var _NO_SHOULDER := Game.cmd_arg("noshoulder", "") == "1"      # (A/B: as the movements hold it)

func _shoulder_ok() -> bool:
	if _sk == null or held == "" or held_l != "" or act != 0 or sprinting or prone or downed or dead or emote != 0 or panic != "":
		return false
	if _body_want in FULL_BODY or not _mixamo_hold() or _NO_SHOULDER or _hold_mode() == "":
		return false
	if Game.tweaks.get("shoulder/" + held, true) == false:
		return false      # (a gun can be left as the movement holds it: tweak "shoulder/<gun>": false)
	if not _NO_CARRY:
		return true      # (2026-11-26 rifles, 2026-11-27 heavies and pistols: always held - lowered when not aiming)
	return aiming or Time.get_ticks_msec() / 1000.0 - _fired_at < SHOULDER_HOLD
static var _NO_CARRY := Game.cmd_arg("nocarry", "") == "1"      # (A/B: the walks and runs as the movements carry it)

## Low ready (no aiming, no shot for a while) - every hold mode.
func _carry_on() -> bool:
	if _hold_mode() == "" or _NO_CARRY:
		return false
	return not aiming and Time.get_ticks_msec() / 1000.0 - _fired_at >= CARRY_HOLD

## ---- (2026-11-27, Ari: těžké zbraně a pistole zvenku „drží divně“) The low ready of the other
## modes, after the real carries: a minigun / cannon on a sling at the hip, muzzle forward and a
## little down ("hip carry"); the rocket tube held low across the front (only aiming / firing on the
## shoulder, as an AT4 or an RPG gunner does); a pistol in both hands close to the chest, muzzle down
## in front ("compressed ready"), aiming = both arms out under the eyes (isosceles stance).
## [down standing/walking, down running, turn to his left] in rad
const CARRY_MODE := {"rifle": [0.3, 0.42, 0.22], "hip": [0.28, 0.36, 0.1], "tube": [0.2, 0.28, 0.3], "pistol": [0.35, 0.5, 0.05]}
const TUBE_LOW := Vector3(0.16, 0.02, 0.2)           # the tube's right-hand grip carried low: from the hips (x right, y up, z forward)
const PISTOL_LOW := Vector3(0.02, -0.2, 0.2)        # the pistol's grip at the compressed ready (in front of the chest, elbows in): from the neck (flat: x right, y up, z forward)

## How far the chest is turned from the calm stand (about up, rad; skeleton space - the clips twist
## the body: the rifle walk 18 degrees, the run swings with the stride).
const CARRY_TWIST := 0.8          # (how much of it; the angle from the spine bone is the other way round)
var _twist_ref := INF
var _twist_sm := 0.0
func _torso_twist() -> float:
	var si := _bone("spine")
	if si < 0:
		return 0.0
	var v := _sk.get_bone_global_pose(si).basis * Vector3.FORWARD
	var a := atan2(v.x, v.z)
	if _twist_ref == INF or (_bclip_id == "tp_body_idle" and _fade_from.is_empty()):
		_twist_ref = a
	var d := wrapf(a - _twist_ref, -PI, PI)
	_twist_sm = lerpf(_twist_sm, d, clampf(get_process_delta_time() * 10.0, 0.0, 1.0))
	return _twist_sm

## Where the barrel points in the low ready (world).
func _carry_dir(look: Vector3) -> Vector3:
	var fl := Vector3(look.x, 0.0, look.z)
	if fl.length() < 0.05:
		fl = -body.global_transform.basis.z
	fl = fl.normalized()
	var runk := clampf((_body_speed - 2.0) / 1.6, 0.0, 1.0)
	var cm: Array = CARRY_MODE.get(_hold_mode(), [CARRY_DOWN, CARRY_DOWN_RUN, CARRY_YAW])
	var dn := lerpf(cm[0], cm[1], runk)
	var lp := asin(clampf(look.y, -1.0, 1.0)) * CARRY_LOOK
	fl = Basis(Vector3.UP, float(cm[2])) * fl      # (+ about up = to his left)
	var p := lp - dn
	return (fl * cos(p) + Vector3.UP * sin(p)).normalized()

## How the gun in the hand is brought up (2026-11-16): "rifle" butt in the shoulder, "tube" the
## rocket launcher lying on the shoulder, "hip" the braced heavies (cannons, miniguns) from the hip,
## "pistol" a handgun in both outstretched hands under the eyes; "" = as the movement holds it.
func _hold_mode() -> String:
	if Game.ITEMS.get(held, {}).get("type", "") != "weapon":
		return ""
	if held == "rocket_launcher" or held == "a_rocket":
		return "tube"
	if held in HEAVY:
		return "hip"
	if Game.two_handed(held):
		return "rifle"
	if held in PISTOLS:
		return "pistol"      # (2026-11-27: back, with the compressed ready and a closer two-hand aim)
	return ""
const PISTOLS := ["pistol", "magnum", "laser_pistol", "plasma_pistol"]

## Column by column (the bases may be mirrored - no slerp; the users orthonormalize them).
static func _basis_mix(a: Basis, b: Basis, k: float) -> Basis:
	return Basis(a.x.lerp(b.x, k), a.y.lerp(b.y, k), a.z.lerp(b.z, k))

## The calm stand (not its idle_2.. fidgets, in any set): where the hands' grip is taken from.
func _calm_stand() -> bool:
	return _bclip_id.trim_suffix("_heavy").trim_suffix("_pistol") == "tp_body_idle" and _fade_from.is_empty()

## 0..1: how much of the last shot's kick is still in the gun
func _kick_now() -> float:
	var since := Time.get_ticks_msec() / 1000.0 - _fired_at
	if since < 0.0 or since > 0.5:
		return 0.0
	var up := clampf(since / 0.018, 0.0, 1.0)      # (in at once, out slowly)
	return up * exp(-since / KICK_TIME)

## The trunk and the neck follow the look up and down (and lean back a little in the kick).
func _aim_bend() -> void:
	if _sk == null:
		return
	var right := body.global_transform.basis.x.normalized()
	var axis := (_sk.global_transform.basis.inverse() * right).normalized()
	var sgn := signf(_sk.global_transform.basis.determinant())
	var kick := _kick_now() * clampf(float(Game.ITEMS.get(held, {}).get("kick", 1.0)), 0.5, 2.0)
	var bend: Array = MODE_BEND.get(_hold_mode(), SHOULDER_BEND)
	for pair in bend:
		var i := _bone(pair[0])
		if i < 0:
			continue
		var a: float = clampf(pitch, -1.0, 1.0) * float(pair[1]) * _sh_k * (1.0 - 0.7 * _carry_k)
		if pair[0] == "spine":
			a += 0.035 * kick * _sh_k
		var par := _sk.get_bone_parent(i)
		var pg := _sk.get_bone_global_pose(par).basis.get_rotation_quaternion() if par >= 0 else Quaternion()
		var r := Quaternion(axis, a * sgn)
		_sk.set_bone_pose_rotation(i, (pg.inverse() * r * pg) * _sk.get_bone_pose_rotation(i))

## Where the gun goes in the shoulder (world), blended with how the movement holds it (@a w) by
## _sh_k; the arms are brought to it. @a rh / @a lh: the hands' bones now (world).
func _shoulder_gun(w: Transform3D, rh: Vector3, lh: Vector3, m: Node3D) -> Transform3D:
	var ui := _bone("upperarm.R")
	var mode := _hold_mode()
	if ui < 0 or mode == "":
		return w
	var skt := _sk.global_transform
	var sh := (skt * _sk.get_bone_global_pose(ui)).origin
	var D := aim_dir()
	var hr := _hand_r
	var hl := _bone("hand.L")
	var old_r := _sk.get_bone_global_pose(hr).basis.orthonormalized()
	var old_l := _sk.get_bone_global_pose(hl).basis.orthonormalized() if hl >= 0 else Basis()
	var sb := skt.basis
	# (2026-11-26 rifles, 2026-11-27 all) the hands sit on the gun as the calm stand holds it (taken
	# once per gun): each movement's own grip differs a little, and switching stand / walk / run made
	# the hands jump
	var idle := _calm_stand()      # (not the idle_2.. fidgets)
	var calm := not _grip_rel.has(held) or (idle and not bool((_grip_rel[held] as Array)[4]))
	if calm:
		var wi := w.affine_inverse()
		var wb := w.basis.orthonormalized().inverse()
		var arms := {}
		for bn in ARM_BONES:
			var bi := _bone(bn)
			if bi >= 0:
				arms[bi] = _sk.get_bone_pose_rotation(bi)
		var fresh := [wi * rh, wi * lh, wb * (sb * old_r), wb * (sb * old_l), idle, arms, 0]
		if _grip_rel.has(held) and idle:
			# (2026-11-27) the first grip was taken outside the calm stand: go over to the calm one in
			# ~12 frames, not in one jump (blendtest: the right hand jumped 22 degrees)
			var o: Array = _grip_rel[held]
			var n := int(o[6]) + 1 if o.size() > 6 else 1
			var k := clampf(n / 12.0, 0.0, 1.0)
			fresh = [(o[0] as Vector3).lerp(fresh[0], k), (o[1] as Vector3).lerp(fresh[1], k),
				_basis_mix(o[2], fresh[2], k), _basis_mix(o[3], fresh[3], k), k >= 1.0, arms, n]
			if k < 1.0:
				fresh[5] = o[5]
		_grip_rel[held] = fresh
	var gr: Array = _grip_rel[held]
	if _carry_k > 0.001:
		var cd := _carry_dir(D)
		var tw := _torso_twist()
		if absf(tw) > 0.0001 and mode == "rifle":
			cd = Basis(Vector3.UP, -tw * CARRY_TWIST) * cd      # (the lowered gun turns a little with the chest; the others stay straight ahead - Ari: running they went to the side)
		D = D.slerp(cd, _carry_k).normalized()
	if mode == "hip":
		var fl := Vector3(D.x, 0.0, D.z).normalized()
		var p := clampf(asin(clampf(D.y, -1.0, 1.0)), -HIP_PITCH, HIP_PITCH)
		D = (fl * cos(p) + Vector3.UP * sin(p)).normalized()
	var right := D.cross(Vector3.UP)
	if right.length() < 0.05:
		right = body.global_transform.basis.x
	right = right.normalized()
	var up := right.cross(D).normalized()
	var flat := Vector3(D.x, 0.0, D.z).normalized()
	if not _stock_box.has(held):
		_stock_box[held] = ArmIK._aabb(m)
	var box: AABB = _stock_box[held]
	# which point of the gun goes where
	var anchor: Vector3      # (in the holder's space)
	var pocket: Vector3
	var extra := Game._v3(Game.tweaks.get("shoulder_at/" + held, null), Vector3.ZERO)
	match mode:
		"tube":
			# (2026-11-27) the axis over the shoulder where the right hand's grip is along it, that grip
			# TUBE_GRIP in front of the shoulder (before: the rest point fixed on the tube - the hands
			# reached back behind the shoulder)
			var rm: Vector3 = m.transform.affine_inverse() * (gr[0] as Vector3)
			anchor = m.transform * Vector3(box.get_center().x, box.position.y + box.size.y * 0.62, rm.z)      # (the axis: the grips hang under it)
			var pk := TUBE_POCKET + extra
			pocket = sh + right * pk.x + Vector3.UP * pk.y + D * (pk.z + TUBE_GRIP)
			if _carry_k > 0.001:
				# (2026-11-27) carried low across the front: the right hand's grip by the hips
				var hi := _bone("hips")
				var hp: Vector3 = (skt * _sk.get_bone_global_pose(hi)).origin if hi >= 0 else global_position + Vector3.UP
				var fr := Vector3(right.x, 0.0, right.z).normalized()
				anchor = anchor.lerp(gr[0] as Vector3, _carry_k)
				pocket = pocket.lerp(hp + fr * TUBE_LOW.x + Vector3.UP * TUBE_LOW.y + flat * TUBE_LOW.z, _carry_k)
		"hip":
			anchor = gr[0]
			var hi := _bone("hips")
			var hp: Vector3 = (skt * _sk.get_bone_global_pose(hi)).origin if hi >= 0 else global_position + Vector3.UP
			var pk := HIP_POCKET + extra
			pocket = hp + right * pk.x + Vector3.UP * pk.y + flat * pk.z
		"pistol":
			anchor = gr[0]
			var ni := _bone("neck")
			var nk: Vector3 = (skt * _sk.get_bone_global_pose(ni)).origin if ni >= 0 else sh
			var pk := PISTOL_POCKET + extra
			pocket = nk + right * pk.x + up * pk.y + D * pk.z
			if _carry_k > 0.001:
				# (2026-11-27) the compressed ready: both hands close to the chest, the muzzle down
				var fr := Vector3(right.x, 0.0, right.z).normalized()
				pocket = pocket.lerp(nk + fr * PISTOL_LOW.x + Vector3.UP * PISTOL_LOW.y + flat * PISTOL_LOW.z, _carry_k)
		_:
			anchor = m.transform * Vector3(box.get_center().x, box.position.y + box.size.y * 0.55, box.end.z)
			var pk := SHOULDER_POCKET + extra
			pocket = sh + right * pk.x + up * pk.y + D * pk.z
	# the gun's own frame now (barrel, its up) -> the look
	var gb := (w.basis * m.transform.basis).orthonormalized()
	var R := Basis.looking_at(D, up) * Basis.looking_at(-gb.z, gb.y).inverse()
	var W := Transform3D(R * w.basis, w.origin)
	W.origin = pocket - W.basis * anchor
	# the kick: back into the shoulder, the muzzle up (turning about the butt)
	var kick := _kick_now() * clampf(float(Game.ITEMS.get(held, {}).get("kick", 1.0)), 0.5, 2.0)
	if mode == "hip":
		kick *= 0.5        # (the weight of it takes most of the kick)
	if kick > 0.001:
		W.origin -= D * KICK_BACK * kick
		var piv := pocket - D * KICK_BACK * kick
		W = Transform3D(Basis(right, KICK_RISE * kick), piv - Basis(right, KICK_RISE * kick) * piv) * W
	var F := w.interpolate_with(W, _sh_k)
	F.basis = F.basis.orthonormalized().scaled(w.basis.get_scale())
	# the hands where they held it, on the moved gun; the elbows bend as the movement had them
	var to_f := F * w.affine_inverse()
	var r_at := to_f * rh
	var l_at := to_f * lh
	# the hands on the gun as the calm stand held them (taken above)
	r_at = F * (gr[0] as Vector3)
	l_at = F * (gr[1] as Vector3)
	var fb := F.basis.orthonormalized()
	var g_r := (sb.inverse() * fb * (gr[2] as Basis)).orthonormalized()
	var g_l := (sb.inverse() * fb * (gr[3] as Basis)).orthonormalized()
	var fixed := true
	if mode != "rifle":
		# the heavies and the handguns: the left hand on the gun's own fore grip (Dílna "grip/<gun>")
		var g := ArmIK.grips(held, m)
		if g.has("l"):
			l_at = F * (m.transform * (g["l"] as Vector3))
	# (2026-11-26) the arms as the movement has them: going in / out of the shoulder they blend over
	# (the IK elbow is not the movement's elbow - without this they jumped as it switched on and off)
	var arm_was := {}
	if _sh_k < 0.999:
		for bn in ARM_BONES:
			var bi := _bone(bn)
			if bi >= 0:
				arm_was[bi] = _sk.get_bone_pose_rotation(bi)
	var er := _bone("forearm.R")
	var el := _bone("forearm.L")
	var r_pole := Vector3.DOWN * 0.25 + right * 0.1
	if mode == "pistol":
		r_pole = Vector3.DOWN * 0.3 + right * 0.15
	var r_hint: Vector3 = (skt * _sk.get_bone_global_pose(er)).origin + r_pole if er >= 0 else Vector3.ZERO
	var l_hint: Vector3 = (skt * _sk.get_bone_global_pose(el)).origin + Vector3.DOWN * 0.3 - right * (0.1 if mode == "pistol" else 0.0) if el >= 0 else Vector3.ZERO
	# (2026-11-26 rifle, 2026-11-27 all) the elbows from the body, not from the movement's own
	# elbows: those jump between the clips (stand / walk / run), and the arm with them
	var flat_r := Vector3(right.x, 0.0, right.z).normalized()
	match mode:
		"rifle":      # right elbow down and out, left elbow down under the fore-end
			r_hint = sh + Vector3.DOWN * 0.45 + flat_r * 0.22
			l_hint = l_at + Vector3.DOWN * 0.4 - flat_r * 0.05
		"hip", "tube":      # the gun low: both elbows back and out, by the body
			r_hint = sh + Vector3.DOWN * 0.4 + flat_r * 0.25 - flat * 0.2
			l_hint = l_at + Vector3.DOWN * 0.3 - flat_r * 0.2 - flat * 0.15
		"pistol":      # isosceles: the elbows down, a little out to each side
			r_hint = sh + Vector3.DOWN * 0.45 + flat_r * 0.18
			l_hint = l_at + Vector3.DOWN * 0.35 - flat_r * 0.3 - flat * 0.1
	if fixed and _grip_rel[held].size() > 5:
		# (the IK starts from the calm stand's arms: from each movement's own arms the bones twisted
		# along as the movement changed - the stand / walk / run arms differ by up to 60 degrees)
		var arms: Dictionary = _grip_rel[held][5]
		for bi in arms:
			_sk.set_bone_pose_rotation(bi, arms[bi])
	if er >= 0:
		ArmIK.solve(_sk, "R", r_at, r_hint)
	if el >= 0 and hl >= 0:
		ArmIK.solve(_sk, "L", l_at, l_hint)
	# the hands turn with the gun
	var rs := (sb.inverse() * to_f.basis.orthonormalized() * sb).orthonormalized()
	_hand_turn(hr, _hand_smooth(hr, g_r if fixed else rs * old_r))
	if hl >= 0 and mode != "pistol":
		_hand_turn(hl, _hand_smooth(hl, g_l))
	for bi in arm_was:
		_sk.set_bone_pose_rotation(bi, (arm_was[bi] as Quaternion).slerp(_sk.get_bone_pose_rotation(bi), _sh_k))
	return F

## (2026-11-26) The hands on the shouldered gun turn smoothly: when the movement changes (stand ->
## walk -> run) its own wrists jump between the clips' grips, the hand on the gun should not.
var _hand_sm := {}
var _grip_rel := {}      # gun -> [right hand, left hand (in the holder's space), their turns]
var _hand_sm_f := -1
func _hand_smooth(i: int, g: Basis) -> Basis:
	var q := g.orthonormalized().get_rotation_quaternion()
	var f := Engine.get_process_frames()
	if _hand_sm.has(i) and f - _hand_sm_f <= 2:
		q = (_hand_sm[i] as Quaternion).slerp(q, clampf(get_process_delta_time() * 14.0, 0.0, 1.0))
	_hand_sm[i] = q
	if i == _hand_r:
		_hand_sm_f = f
	return Basis(q)

## Sets bone @a i so its pose in the skeleton is @a g (rotation only).
func _hand_turn(i: int, g: Basis) -> void:
	var par := _sk.get_bone_parent(i)
	var pg := _sk.get_bone_global_pose(par).basis.orthonormalized() if par >= 0 else Basis()
	_sk.set_bone_pose_rotation(i, (pg.inverse() * g).get_rotation_quaternion())

## Where a long gun goes (its holder, world): the right hand holds the grip at @a origin, the model's
## own barrel (its -Z) along @a B (towards the left hand, B's +Y up). Then Ari's correction from the
## Dílna ("tpa/<gun>": shift / turn / size in that grip frame: x right, y up, z back along the
## barrel). Shared with the Dílna, so what he sets there is what the game does.
## Plus, on top, its correction for this one movement ("tpa/<gun>@<movement>", e.g. @tp_body_walk:
## the heavy and handgun versions share the plain movement's name).
static func afk_gun_xform(B: Basis, origin: Vector3, m: Node3D, sc: Vector3, item: String, clip := "") -> Transform3D:
	var A := Basis.looking_at((m.transform.basis * Vector3(0, 0, -1)).normalized(), (m.transform.basis * Vector3.UP).normalized())
	var w := Transform3D((B * A.inverse()).scaled(sc), origin)
	if Game.model_point(item, "Grip") != null:
		# the model knows where it is held: that point goes into the hand
		w = w * Transform3D(Basis(), -(m.transform * (Game.model_point(item, "Grip") as Vector3)))
	var adj := Game.tweak_xform("tpa/" + item)
	if clip != "":
		adj = adj * Game.tweak_xform("tpa/%s@%s" % [item, clip.trim_suffix("_heavy").trim_suffix("_pistol")])
	if adj == Transform3D():
		return w
	var grip := Transform3D(B, origin)
	return grip * adj * grip.affine_inverse() * w

## (2026-11-16) The butt of a long gun (world): the back end of its outline, a little under the middle.
func stock_point(m: Node3D) -> Vector3:
	if not _stock_box.has(held):
		_stock_box[held] = ArmIK._aabb(m)
	var box: AABB = _stock_box[held]
	return m.global_transform * Vector3(box.get_center().x, box.position.y + box.size.y * 0.55, box.end.z)
var _stock_box := {}

## Where he looks (world): the head turns with the pitch, the body with the yaw.
func aim_dir() -> Vector3:
	return -head.global_transform.basis.z.normalized()

## The held thing: where it is locked to the hand, and how it sat when it was put there.
var _lock_rel := Transform3D()
var _lock_item := "?"
var _lock_act := 0
var _gun_local := Transform3D()

## Puts the held thing at a world transform, against this frame's pose of the trunk.
func _gun_to(w: Transform3D) -> void:
	var si := _bone("spine")
	if si >= 0 and body_gun.get_parent() is BoneAttachment3D:
		body_gun.transform = (_sk.global_transform * _sk.get_bone_global_pose(si)).affine_inverse() * w
	else:
		body_gun.global_transform = w

## A body movement changed in the editor (Animace, tp_body_<name>) wins over the model's own.
## Walking may have its own movement for going back and to the sides (tp_body_walk_back, _left,
## _right), a movement may have variants (tp_body_dead_2, _3...: one picked at random each time),
## and a movement that knows its own pace ("rychlost", from Mixamo) is played as fast as he goes.
var _bclip_name := ""
var _turn_rate := 0.0
var _last_yaw := 0.0
const TURN_STEP := 1.1          # rad/s: slower than this he just twists at the waist
var _bclip_id := ""
var _bclip_t := 0.0
var _bclip_dir := ""
var _bclip_gun := ""
var _bclip_hurt := false
var _fired_at := -10.0
## Heavy guns (cannons, miniguns, the rocket launcher): their own movements (Ari's afk heavy pack).
const HEAVY := ["minigun", "laser_minigun", "plasma_minigun", "plasma_cannon", "autocannon", "a_heavy", "rocket_launcher", "laser_cannon", "a_minigun", "a_cannon", "a_rocket", "a_mg"]
## A handgun in the hand (pistol, revolver, laser / plasma pistol, theirs): the pistol pack's movements.
func _pistol_body() -> bool:
	if held == "" or held_l != "" or Game.two_handed(held):
		return false
	return Game.ITEMS.get(held, {}).get("type", "") == "weapon"
const FULL_BODY := ["climb", "panic", "dig", "prone_reload", "drag"]      # movements of the whole man (the hands too)
var _body_want := ""
func _body_clip(delta: float, moved: Vector3) -> void:
	var cur := _body_want if _body_want != "" else String(body_anim.current_animation)
	# which way he goes, seen from himself (forward is -Z)
	var dir := ""
	if cur in ["walk", "run", "crouch_walk", "fire_walk", "fire_run", "crouch_fire_walk"] and moved.length() > 0.001:
		var loc := global_transform.basis.inverse() * moved
		if absf(loc.x) > absf(loc.z) * 1.2:
			dir = "_left" if loc.x < 0.0 else "_right"
		elif loc.z > 0.0:
			dir = "_back"
	var gun_kind := "_pistol" if _pistol_body() else ("_heavy" if held in HEAVY else "")
	# firing while going sideways or back, or with a gun that has no firing movement: the plain one
	if cur.contains("fire") and (dir != "" or (gun_kind != "" and AnimClips.get_clip("tp_body_" + cur + gun_kind).is_empty())):
		cur = {"fire": "idle", "fire_walk": "walk", "fire_run": "run", "crouch_fire": "crouch", "crouch_fire_walk": "crouch_walk"}.get(cur, "idle")
	# 0.57 (afk): badly hurt, standing or going straight on he stoops and limps
	var hurt := cur in ["idle", "walk", "run"] and dir == "" and gun_kind == "" and hp < max_hp * 0.35 and hp > 0.0 \
		and not AnimClips.get_clip("tp_body_%s_hurt" % cur).is_empty()
	if cur != _bclip_name or dir != _bclip_dir or gun_kind != _bclip_gun or hurt != _bclip_hurt:
		var keep_t := cur == _bclip_name
		_bclip_name = cur
		_bclip_dir = dir
		_bclip_gun = gun_kind
		_bclip_hurt = hurt
		_bclip_id = "tp_body_" + cur
		if dir != "" and not AnimClips.get_clip(_bclip_id + dir).is_empty():
			_bclip_id += dir
		if gun_kind != "" and not AnimClips.get_clip(_bclip_id + gun_kind).is_empty():
			_bclip_id += gun_kind      # the pistol pack: the same movement with a handgun
		if hurt:
			_bclip_id = "tp_body_%s_hurt" % cur
		elif _bclip_id == "tp_body_" + cur:
			# variants (deaths, standing about...): only of the plain movement, not of the pistol / sideways ones
			var variants := [_bclip_id]
			for k in range(2, 10):
				if AnimClips.get_clip("tp_body_%s_%d" % [cur, k]).is_empty():
					break
				variants.append("tp_body_%s_%d" % [cur, k])
			_bclip_id = variants[randi() % variants.size()]
		if not keep_t:
			_bclip_t = 0.0
	var clip := AnimClips.get_clip(_bclip_id)
	var rate := 1.0
	var pace := float(clip.get("rychlost", 0.0))
	if pace > 0.1 and _body_speed > 0.1:
		rate = clampf(_body_speed / pace, 0.6, 1.8)
	if cur == "drag" and _body_speed < 0.15:
		rate = 0.0      # standing still with him: holds the pull
	if clip.get("natahnout", false) and cur == "climb":
		rate = float(clip.get("delka", 1.0)) / MANTLE_TIME      # over the pull-up's own time
	elif clip.get("natahnout", false) and cur == "prone_reload":
		rate = float(clip.get("delka", 1.0)) / maxf(0.5, float(Game.ITEMS.get(held, {}).get("reload", 2.0)))
	_bclip_t += delta * rate
	if clip.is_empty() or _sk == null:
		return
	var t := AnimClips.clip_time(clip, _bclip_t)
	var p := AnimClips.pose(clip, t)
	for bn in p:
		var i := _bone(bn)
		if i >= 0:
			var rest: Quaternion = _sk.get_bone_rest(i).basis.get_rotation_quaternion()
			_sk.set_bone_pose_rotation(i, rest * Quaternion.from_euler(p[bn]))
	if AnimClips.has_track(clip, "root@pos"):
		var ri := _bone("root")
		if ri >= 0:
			var v := AnimClips.sample(clip, "root@pos", t)
			_sk.set_bone_pose_position(ri, _sk.get_bone_rest(ri).origin + Vector3(float(v[0]), float(v[1]), float(v[2])))

## 0.57: no jumps between movements. Whenever what poses the body changes (another movement, its
## direction or variant, an action of the hands, an emote, lying down...), the whole skeleton slides
## from the pose it had over POSE_FADE seconds into the new one, instead of snapping to it.
const POSE_FADE := 0.2
var _fade_key := ""
var _fade_from: Array = []      # bone -> Quaternion at the moment of the change ([] = no fade)
var _fade_root := Vector3.ZERO
var _fade_t := 0.0
var _fade_last: Array = []      # the pose shown last frame
var _fade_last_root := Vector3.ZERO
func _pose_fade(delta: float) -> void:
	if _sk == null or has_meta("no_fade"):
		return
	var n := _sk.get_bone_count()
	var ri := _bone("root")
	var key := "%s|%d|%d|%d%d%d%d|%s" % [_bclip_id, act, emote, int(dead), int(downed), int(prone), int(sprinting), _body_want in FULL_BODY]
	if key != _fade_key:
		if _fade_key != "" and _fade_last.size() == n:
			_fade_from = _fade_last.duplicate()
			_fade_root = _fade_last_root
			_fade_t = 0.0
		_fade_key = key
	if not _fade_from.is_empty():
		_fade_t += delta
		var k := clampf(_fade_t / POSE_FADE, 0.0, 1.0)
		k = k * k * (3.0 - 2.0 * k)
		if k >= 1.0:
			_fade_from = []
		else:
			for i in n:
				_sk.set_bone_pose_rotation(i, (_fade_from[i] as Quaternion).slerp(_sk.get_bone_pose_rotation(i), k))
			if ri >= 0:
				_sk.set_bone_pose_position(ri, _fade_root.lerp(_sk.get_bone_pose_position(ri), k))
	_fade_last.resize(n)
	for i in n:
		_fade_last[i] = _sk.get_bone_pose_rotation(i)
	if ri >= 0:
		_fade_last_root = _sk.get_bone_pose_position(ri)

## The left hand takes hold of the gun's fore-end (or the pistol grip) wherever the gun is:
## move the gun or the right arm and the left arm follows.
func _left_hand_ik() -> void:
	if act != 0 or held == "" or held_l != "" or body_gun.get_child_count() == 0:
		return
	var rule: Dictionary = Game.ITEMS.get(held, {})
	if rule.get("type", "") != "weapon":
		return
	var m: Node3D = body_gun.get_child(0)
	var g := ArmIK.grips(held, m)
	if not g.has("l"):
		return
	var world_grip: Vector3 = body_gun.global_transform * m.transform * g["l"]
	var ie := _bone("forearm.L")
	if ie < 0:
		return
	var elbow := _sk.global_transform * _sk.get_bone_global_pose(ie).origin
	ArmIK.solve(_sk, "L", world_grip, elbow + Vector3.DOWN * 0.3)

# ---- how the others see you hold things: the arms are posed over the walk cycle -----------
## what the hands are doing right now (synced): 0 nothing special, 1 reloading, 2 striking
var act := 0
var _act_t := 0.0
var _bone_ix := {}

func _bone(n: String) -> int:
	if not _bone_ix.has(n):
		_bone_ix[n] = _sk.find_bone(n) if _sk else -1
	return _bone_ix[n]

## Arm poses (bone: euler as in the model's rig: +X swings a limb forward).
const POSE_RIFLE := {"upperarm.R": Vector3(0.5, 0, -0.25), "forearm.R": Vector3(1.3, 0, 0), "upperarm.L": Vector3(0.95, 0, 0.45), "forearm.L": Vector3(0.75, 0, 0)}
const POSE_HIP := {"upperarm.R": Vector3(0.2, 0, -0.25), "forearm.R": Vector3(1.05, 0, 0), "upperarm.L": Vector3(0.6, 0, 0.4), "forearm.L": Vector3(0.95, 0, 0)}
const POSE_SHOULDER := {"upperarm.R": Vector3(1.0, 0, -0.55), "forearm.R": Vector3(1.9, 0, 0), "upperarm.L": Vector3(1.25, 0, 0.35), "forearm.L": Vector3(0.8, 0, 0)}
const POSE_PISTOL := {"upperarm.R": Vector3(0.55, 0, -0.1), "forearm.R": Vector3(0.6, 0, 0)}
const POSE_PISTOL2 := {"upperarm.R": Vector3(0.7, 0, -0.1), "forearm.R": Vector3(0.6, 0, 0), "upperarm.L": Vector3(0.9, 0, 0.45), "forearm.L": Vector3(0.75, 0, 0)}
const POSE_SIDE_R := {"upperarm.R": Vector3(0.1, 0, -0.12), "forearm.R": Vector3(0.45, 0, 0)}
const POSE_LOOSE_R := {"upperarm.R": Vector3(0.05, 0, -0.1), "forearm.R": Vector3(0.15, 0, 0)}
const POSE_LOOSE_L := {"upperarm.L": Vector3(0.05, 0, 0.1), "forearm.L": Vector3(0.15, 0, 0)}
const POSE_ITEM_R := {"upperarm.R": Vector3(0.35, 0, -0.1), "forearm.R": Vector3(1.0, 0, 0)}
const POSE_ITEM_L := {"upperarm.L": Vector3(0.35, 0, 0.1), "forearm.L": Vector3(1.0, 0, 0)}
const POSE_RADIO_L := {"upperarm.L": Vector3(0.9, 0, 0.55), "forearm.L": Vector3(2.1, 0, 0)}

## The arms (and spine) for what is in the hands - pure, so the workshop can show it too.
## act: 1 reload, 2 melee strike, 3 digging in the pack, 4 treating; t: time in that act.
static func hold_want(r: String, l: String, act: int, _act_t: float) -> Dictionary:
	var want := {}
	var rule: Dictionary = Game.ITEMS.get(r, {})
	var two := Game.two_handed(r)
	if r == "":
		want.merge(POSE_LOOSE_R)
	elif rule.get("type", "") == "weapon":
		if r in ["shotgun"]:
			want.merge(POSE_HIP)
			if act == 1:
				# one shell after another: the left hand from the belt up under the gun
				# (the gun turned over a little), then the pump
				var k := 0.5 + 0.5 * sin(_act_t * 6.0)
				want["upperarm.R"] = Vector3(0.25, 0, -0.3)
				want["forearm.R"] = Vector3(1.15, 0, 0)
				want["upperarm.L"] = Vector3(0.1 + 0.5 * k, 0, 0.1 + 0.35 * k)
				want["forearm.L"] = Vector3(0.6 + 0.45 * k, 0, 0)
		elif r in ["minigun", "laser_minigun", "plasma_minigun", "plasma_cannon", "autocannon", "a_heavy", "a_minigun", "a_cannon", "a_mg"]:
			want.merge(POSE_HIP)
			want["upperarm.R"] = Vector3(0.1, 0, -0.35)
		elif r == "rocket_launcher" or r == "a_rocket":
			want.merge(POSE_SHOULDER)
		elif two:
			want.merge(POSE_RIFLE)
			if act == 1:
				# reload: the gun dips, the left hand goes to the magazine and back
				var k2 := sin(_act_t * 3.0)
				want["upperarm.R"] = Vector3(0.3, 0, -0.25)
				want["forearm.R"] = Vector3(1.25, 0, 0)
				want["upperarm.L"] = Vector3(0.45 + 0.15 * k2, 0, 0.3)
				want["forearm.L"] = Vector3(1.2 + 0.2 * k2, 0, 0)
		elif l == "":
			want.merge(POSE_PISTOL2)
			if act == 1:
				# pistol / revolver reload: the gun comes in to the chest, muzzle down,
				# the left hand works at it (after Ari's videos)
				var k3 := sin(_act_t * 5.0)
				want["upperarm.R"] = Vector3(0.3, 0, -0.35)
				want["forearm.R"] = Vector3(1.75, 0, 0)
				want["hand.R"] = Vector3(-0.6, 0, 0)
				want["upperarm.L"] = Vector3(0.45, 0, 0.45)
				want["forearm.L"] = Vector3(1.55 + 0.2 * k3, 0, 0)
		else:
			want.merge(POSE_PISTOL)
	elif rule.get("type", "") == "melee":
		if rule.get("blunt", false) or rule.get("sabre", false):
			want.merge(POSE_LOOSE_R)       # the club hangs along the arm
			if act == 2:
				var ph := clampf(_act_t / 0.45, 0.0, 1.0)
				var up := smoothstep(0.0, 0.35, ph) * (1.0 - smoothstep(0.35, 0.6, ph))
				var dn := smoothstep(0.35, 0.6, ph) * (1.0 - smoothstep(0.75, 1.0, ph))
				want["upperarm.R"] = Vector3(0.05 + 2.4 * up + 0.9 * dn, 0, -0.1 - 0.3 * up)
				want["forearm.R"] = Vector3(0.15 + 0.9 * up + 0.1 * dn, 0, 0)
		else:
			want.merge(POSE_SIDE_R)        # knife low at the hip
			if act == 2:
				# a fighter's stance: the free hand up in front as a guard, the knife cuts
				var ph2 := clampf(_act_t / 0.4, 0.0, 1.0)
				var th := sin(ph2 * PI)
				want["upperarm.R"] = Vector3(0.6 + 1.0 * th, 0, -0.3 + 0.6 * th)
				want["forearm.R"] = Vector3(1.2 - 0.8 * th, 0, 0)
				want["upperarm.L"] = Vector3(1.0, 0, 0.35)
				want["forearm.L"] = Vector3(1.0, 0, 0)
	else:
		want.merge(POSE_ITEM_R)
	if not two:
		if l == "radio":
			want.merge(POSE_RADIO_L, true)
		elif l != "":
			want.merge(POSE_ITEM_L, true)
		elif not (rule.get("type", "") == "weapon" and l == "" and not two) and not (act == 2 and rule.get("type", "") == "melee" and not rule.get("blunt", false) and not rule.get("sabre", false)):
			want.merge(POSE_LOOSE_L, true)
	elif l == "radio":
		# talking on the radio with a long gun: lowered in the right hand
		want.merge(POSE_RADIO_L, true)
		want["upperarm.R"] = Vector3(0.15, 0, -0.2)
		want["forearm.R"] = Vector3(0.5, 0, 0)
	if act == 3 or act == 4:
		# down on one knee at the pack / over the wounded: both hands low in front, working
		var w := sin(_act_t * (6.0 if act == 3 else 7.0))
		want["upperarm.R"] = Vector3(0.9 + 0.15 * w, 0, -0.15)
		want["forearm.R"] = Vector3(0.5 + 0.2 * w, 0, 0)
		want["upperarm.L"] = Vector3(0.9 - 0.15 * w, 0, 0.15)
		want["forearm.L"] = Vector3(0.5 - 0.2 * w, 0, 0)
		want["spine"] = Vector3(-0.35, 0, 0)
	return want

## The Mixamo walks, runs, idles and crouches come from the rifle packs: the arms in them already
## carry a long gun, so with one in the hands they are left to move (the hold pose only for the rest,
## and the left hand still takes hold of the gun's fore-end by IK).
const ARM_BONES := ["upperarm.L", "forearm.L", "hand.L", "upperarm.R", "forearm.R", "hand.R"]
const OWN_HOLD := ["minigun", "laser_minigun", "plasma_minigun", "plasma_cannon", "autocannon", "a_heavy", "rocket_launcher", "a_minigun", "a_cannon", "a_rocket", "a_mg"]
func _body_arms_carry() -> bool:
	# 0.57 (reset after Ari): while the body plays a Mixamo movement, the arms are Mixamo's -
	# whatever is in the hands. Only an action (reload, blow, throw...) or an emote poses them.
	if has_meta("old_hold"):
		return false      # (autotest tpwalk: the old way, for comparison)
	if act != 0 or emote != 0:
		return false
	return String(AnimClips.get_clip(_bclip_id).get("zdroj", "")) in ["Mixamo", "afk"]

func _hold_pose(delta: float) -> void:
	if _sk == null:
		return
	_act_t += delta
	var free_arms := _body_arms_carry()
	var want := hold_want(held, held_l, act, _act_t)
	want = Game.tweak_pose("hold/" + (held if held != "" else "nic"), want)
	# an animation made in the Dílna (Animace) for this action and item wins
	var ca: String = {1: "reload", 2: "strike", 3: "dig", 4: "heal", 5: "throw", 6: "use", 9: "draw", 10: "drawp"}.get(act, "hold")
	var clip := {}
	if crouching and act != 0:
		clip = AnimClips.find("tp", ca + "_crouch", held)      # its own movement down on one knee, if there is one
	if clip.is_empty():
		clip = AnimClips.find("tp", ca, _tp_like(ca))
	if not clip.is_empty():
		var ct := _act_t
		if clip.get("natahnout", false) and act != 0:
			# over the action's own time: the reload of this gun, the blow, the throw
			var rule: Dictionary = Game.ITEMS.get(held, {})
			var d: float = {9: (busy_total if busy_total > 0.0 else 0.9), 10: (busy_total if busy_total > 0.0 else 0.8), 1: float(rule.get("reload", 1.6)), 2: (maxf(0.35, float(rule.get("rate", 0.5)) * 0.75) if rule.get("blunt", false) or rule.get("sabre", false) else 0.36), 5: 0.6, 6: 0.8}.get(act, float(clip.get("delka", 1.0)))
			ct = _act_t * float(clip.get("delka", 1.0)) / maxf(0.1, d)
		want.merge(AnimClips.pose(clip, AnimClips.clip_time(clip, ct)), true)
	if free_arms:
		want = {}         # the Mixamo movement's own arms carry whatever is in the hand
	for bn in want:
		var i := _bone(bn)
		if i >= 0:
			var rest: Quaternion = _sk.get_bone_rest(i).basis.get_rotation_quaternion()
			_sk.set_bone_pose_rotation(i, rest * Quaternion.from_euler(want[bn]))
	_body_pack(act == 3)

## (0.80) An item without its own third-person movement borrows one: the sabre cuts like the baton.
const TP_LIKE := {"savle": "stun_baton"}
func _tp_like(ca: String) -> String:
	if TP_LIKE.has(held) and AnimClips.get_clip("tp_%s_%s" % [ca, held]).is_empty():
		return String(TP_LIKE[held])
	return held

## Lying down and throwing (0.56, Mixamo): the arms and the trunk only - he stays on his belly.
func _prone_throw(delta: float) -> void:
	_act_t += delta
	var clip := AnimClips.find("tp", "throw_prone", held)
	if clip.is_empty() or _sk == null:
		return
	var ct := _act_t * float(clip.get("delka", 1.0)) / 0.6 if clip.get("natahnout", false) else _act_t
	var want := AnimClips.pose(clip, AnimClips.clip_time(clip, ct))
	for bn in want:
		var i := _bone(bn)
		if i >= 0:
			var rest: Quaternion = _sk.get_bone_rest(i).basis.get_rotation_quaternion()
			_sk.set_bone_pose_rotation(i, rest * Quaternion.from_euler(want[bn]))

## Others see the pack on the ground in front while he digs in it.
var _ground_pack: Node3D
func _body_pack(on: bool) -> void:
	if not on:
		if _ground_pack:
			_ground_pack.visible = false
		return
	if _ground_pack == null:
		_ground_pack = Node3D.new()
		for part in [[Vector3(0.36, 0.26, 0.14), Vector3(0, 0.13, 0), Color(0.2, 0.21, 0.18)], [Vector3(0.33, 0.02, 0.12), Vector3(0, 0.26, 0), Color(0.55, 0.55, 0.5)]]:
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = part[0]
			mi.mesh = bm
			mi.material_override = Game.color_mat(part[2])
			mi.position = part[1]
			_ground_pack.add_child(mi)
		merc_model.add_child(_ground_pack)
		_ground_pack.position = Vector3(0, 0, -0.55)
	_ground_pack.visible = true

# ---- emotes and idling (after Ari's videos): J salute, U at ease; empty hands at rest go
# to the hips and the head looks around -------------------------------------------------------
## 0 nothing, 1 salute, 2 at ease (synced)
var emote := 0
var _emote_t := 0.0
var _emote_seen := 0
var _emote_clock := 0.0
var _idle_t := 0.0
const POSE_SALUTE := {"upperarm.R": Vector3(0.1, 0, 1.35), "forearm.R": Vector3(0, 0, 2.6),
	"upperarm.L": Vector3(0.0, 0, 0.05), "forearm.L": Vector3(0.05, 0, 0)}
const POSE_ATEASE := {"upperarm.R": Vector3(-0.3, 3.1, 0.1), "forearm.R": Vector3(1.5, 0, 0), "upperarm.L": Vector3(-0.3, -3.1, -0.1), "forearm.L": Vector3(1.5, 0, 0),
	"thigh.L": Vector3(0, 0, -0.1), "thigh.R": Vector3(0, 0, 0.1), "shin.L": Vector3(0, 0, 0.1), "shin.R": Vector3(0, 0, -0.1)}
const POSE_HIPS := {"upperarm.R": Vector3(-0.1, 0, 0.8), "forearm.R": Vector3(0, 0, -2.0), "upperarm.L": Vector3(-0.1, 0, -0.8), "forearm.L": Vector3(0, 0, 2.0)}

## 0.57 (Ari): the emote wheel. emote = index in EMOTES + 1 (synced); the first two are the old
## J salute and U at ease. [id, label in the wheel ("" = not in it), clip, loops]
const EMOTES := [
	["salute", "Pozdrav", "tp_salute_vse", false], ["atease", "Pohov", "tp_atease_vse", true],
	["yes", "Ano", "tp_emote_yes", false], ["no", "Ne", "tp_emote_no", false],
	["wave", "Hlásím se", "tp_emote_wave", false], ["question", "Otázka", "tp_emote_question", false],
	["talk", "Vysvětluje", "tp_emote_talk", true], ["phone", "Vysílačka", "tp_emote_phone", true],
	["help", "Pomoc!", "tp_emote_help", false], ["fist", "Pěst", "tp_emote_fist", false],
	["bow", "Úklona", "tp_emote_bow", false], ["stretch", "Protažení", "tp_emote_stretch", false],
	["eat", "Jídlo", "tp_emote_eat", false], ["cold", "Zima", "tp_emote_cold", true],
	["tired", "Únava", "tp_emote_tired", true], ["pushup", "Kliky", "tp_emote_pushup", true],
	["jacks", "Rozcvička", "tp_emote_jacks", true], ["dance", "Tanec", "tp_emote_dance", true],
	["dance2", "Tanec 2", "tp_emote_dance2", true], ["sit", "Sednout", "tp_emote_sit", true],
	["sit_out", "", "tp_emote_sit_out", false]]
const EMOTE_SIT := 20
const EMOTE_SIT_OUT := 21
const _WHEEL := preload("res://scripts/emote_wheel.gd")
const StepUp := preload("res://scripts/step_up.gd")
const HitMarks := preload("res://scripts/hit_marks.gd")
var _wheel: Control
var _wheel_hold := -1.0
var _wheel_ids := []

func _emote_len(e: int) -> float:
	if e < 1 or e > EMOTES.size():
		return 0.0
	return float(AnimClips.get_clip(EMOTES[e - 1][2]).get("delka", 2.4))

## Starts an emote (from the wheel, J or U): not while busy, down or lying.
func _start_emote(e: int) -> void:
	if e < 1 or e > EMOTES.size() or busy > 0 or crouching or prone or downed or dead:
		return
	if e > 2 and AnimClips.get_clip(EMOTES[e - 1][2]).is_empty():
		return
	emote = e
	_emote_t = 9999.0 if bool(EMOTES[e - 1][3]) else maxf(1.0, _emote_len(e))

func _seated() -> bool:
	return emote == EMOTE_SIT or emote == EMOTE_SIT_OUT

func _emote_input(delta: float) -> void:
	# J: a tap salutes, held a moment it opens the wheel - let go over an emote to do it
	if Input.is_action_just_pressed("salute"):
		_wheel_hold = 0.0
	if _wheel_hold >= 0.0:
		if Input.is_action_pressed("salute"):
			_wheel_hold += delta
			if _wheel_hold > 0.25 and _wheel == null and mission.hud and not mission.hud.inventory_open:
				var labels := []
				_wheel_ids = []
				for i in EMOTES.size():
					if String(EMOTES[i][1]) != "" and (i < 2 or not AnimClips.get_clip(EMOTES[i][2]).is_empty()):
						labels.append(EMOTES[i][1])
						_wheel_ids.append(i + 1)
				_wheel = _WHEEL.new(labels)
				mission.hud.add_child(_wheel)
		else:
			if _wheel:
				var k: int = _wheel.pick
				_wheel.queue_free()
				_wheel = null
				if k >= 0:
					_start_emote(_wheel_ids[k])
			else:
				_start_emote(1)
			_wheel_hold = -1.0
	if Input.is_action_just_pressed("atease"):
		if emote == 2:
			emote = 0
		else:
			_start_emote(2)
	if emote != 0:
		_emote_t -= delta
		var moving := Vector2(velocity.x, velocity.z).length() > 0.6
		if _seated():
			# sitting: a move key (or anything else) and he gets up first
			var go := Input.get_vector("move_left", "move_right", "move_forward", "move_back").length() > 0.1
			if emote == EMOTE_SIT and (go or Input.is_action_just_pressed("fire") or Input.is_action_just_pressed("jump") or busy > 0 or downed):
				emote = EMOTE_SIT_OUT
				_emote_t = maxf(0.5, _emote_len(EMOTE_SIT_OUT))
			elif emote == EMOTE_SIT_OUT and (_emote_t <= 0.0 or downed):
				emote = 0
		elif _emote_t <= 0.0 or moving or Input.is_action_just_pressed("fire") or busy > 0 or crouching or prone or downed:
			emote = 0

func _emote_pose(delta: float) -> void:
	if _sk == null:
		return
	var want := {}
	# the emote's own clock (on every machine: the others see it from its start too)
	if emote != _emote_seen:
		_emote_seen = emote
		_emote_clock = 0.0
	_emote_clock += delta
	if emote == 1:
		want = Game.tweak_pose("emote/salute", POSE_SALUTE)
		want.merge(_emote_clip("salute", _emote_clock), true)
	elif emote == 2:
		want = Game.tweak_pose("emote/atease", POSE_ATEASE)
		want.merge(_emote_clip("atease", _emote_clock), true)
	elif emote > 2 and emote <= EMOTES.size():
		# the wheel's emotes: the whole man (sitting: down first, then sat)
		var clip := AnimClips.get_clip(EMOTES[emote - 1][2])
		var t := _emote_clock
		if emote == EMOTE_SIT:
			var sin_c := AnimClips.get_clip("tp_emote_sit_in")
			var ld := float(sin_c.get("delka", 0.0))
			if t < ld:
				clip = sin_c
			else:
				t -= ld
		if not clip.is_empty():
			want = AnimClips.pose(clip, AnimClips.clip_time(clip, t))
			if AnimClips.has_track(clip, "root@pos"):
				var ri := _bone("root")
				if ri >= 0:
					var v := AnimClips.sample(clip, "root@pos", AnimClips.clip_time(clip, t))
					_sk.set_bone_pose_position(ri, _sk.get_bone_rest(ri).origin + Vector3(float(v[0]), float(v[1]), float(v[2])))
	if _body_speed < 0.15 and not crouching:
		_idle_t += delta
	else:
		_idle_t = 0.0
	# standing about with empty hands: hands on the hips
	if want.is_empty() and held == "" and held_l == "" and _idle_t > 4.0:
		want = Game.tweak_pose("emote/hips", POSE_HIPS)
		want.merge(_emote_clip("hips", _idle_t - 4.0), true)
	for bn in want:
		var i := _bone(bn)
		if i >= 0:
			var rest: Quaternion = _sk.get_bone_rest(i).basis.get_rotation_quaternion()
			_sk.set_bone_pose_rotation(i, rest * Quaternion.from_euler(want[bn]))
	# a long wait: the head turns, looks around now and then
	if _idle_t > 3.0 and emote != 1:
		var hi := _bone("head")
		if hi >= 0:
			var look := sin(_idle_t * 0.45) * 0.5 * smoothstep(3.0, 5.0, _idle_t) + sin(_idle_t * 1.3) * 0.05
			var rest2: Quaternion = _sk.get_bone_rest(hi).basis.get_rotation_quaternion()
			_sk.set_bone_pose_rotation(hi, rest2 * Quaternion.from_euler(Vector3(-0.08 * sin(_idle_t * 0.3), look, 0)))

## How long the salute lasts: its movement's own length (afk), else the old 2.4 s.
func _salute_len() -> float:
	return clampf(float(AnimClips.get_clip("tp_salute_vse").get("delka", 2.4)), 1.0, 5.0)

func _emote_clip(what: String, t: float) -> Dictionary:
	var clip := AnimClips.get_clip("tp_%s_vse" % what)
	if clip.is_empty():
		return {}
	return AnimClips.pose(clip, AnimClips.clip_time(clip, maxf(0.0, t)))

var _draw_id := ""           # what is being drawn ("Beru: ..."): a long gun or a handgun
var _use_t := 0.0            # a door, a terminal, a hand to a friend: the arm reaches out
var _air_t := 0.0            # how long off the ground (a jump, a fall)
## Owner: what the hands are doing, for the others to see.
## 0 nothing, 1 reloading, 2 a blow, 3 digging in the pack, 4 healing, 5 throwing, 6 using
## (a door...), 7 climbing up a ledge, 8 in the air, 9 drawing a long gun, 10 drawing a handgun
func _act_tick() -> void:
	var _pt := PerfLog.t0()
	_pl_act_tick()
	PerfLog.took("voják._act_tick", _pt)

func _pl_act_tick() -> void:
	var a := 0
	if busy > 0 and busy_total > 0 and busy_text.begins_with("Přebíj"):
		a = 1
	elif busy > 0 and busy_text.begins_with("Beru"):
		a = 9 if Game.two_handed(_draw_id) else 10      # drawing a weapon: off the back / from the hip
	elif _swing > 0.0:
		a = 2
	elif busy > 0 and busy_stand and busy_text.begins_with("Hrabu"):
		a = 3
	elif busy > 0 and (busy_text.begins_with("Ošetřuji") or busy_text.begins_with("Obvazuji") or busy_text.begins_with("Vyřezávám")):
		a = 4
	elif busy > 0 and busy_text.begins_with("Házím"):
		a = 5
	elif _mantle_t >= 0.0:
		a = 7
	elif _use_t > 0.0:
		a = 6
	elif _air_t > 0.18:
		a = 8
	var dt := get_physics_process_delta_time()
	_use_t = maxf(0.0, _use_t - dt)
	_air_t = (_air_t + dt) if not is_on_floor() and _mantle_t < 0.0 and _wedge_t <= WEDGE_T else 0.0
	if a != act:
		act = a
		_act_t = 0.0

func _build_viewmodel() -> void:
	gun = Node3D.new()
	cam.add_child(gun)
	gun.position = Vector3(0.2, -0.21, -0.36)
	gun_l = Node3D.new()
	cam.add_child(gun_l)
	gun_l.position = VM_ONE_L

var gun_l: Node3D
var body_l: Node3D
var body_back: Node3D
var _shown := "-"

## Models in the hands (first person) and on the body (others): right hand,
## left hand and the weapon slung on the back.
## (2026-12-10) the radio on the belt (left hip): rest pose position (model space, faces -Z, left = +X)
const VEST_RADIO_AT := Vector3(0.215, 0.93, -0.03)
const VEST_RADIO_ROT := Vector3(PI / 2, PI / 2, 0.0)
var _vest_radio: Node3D = null
func _show_items(r: String, l: String, back: String) -> void:
	var key := r + "|" + l + "|" + back + "|" + str(Game.fitted(r, merc)) + str(Game.fitted(back, merc))
	if key == _shown:
		return
	_shown = key
	if _vest_radio:
		_vest_radio.visible = l != "radio" and not Game.has_research("vysilacky")
	for holder in [gun, gun_l, body_gun, body_l, body_back]:
		if holder == null:
			continue
		for c in holder.get_children():
			holder.remove_child(c)      # (now: the new model takes the name "Weapon")
			c.queue_free()
	var two := Game.two_handed(r)
	if r != "":
		if gun:
			var wm := _held_model(r)
			wm.name = "Weapon"
			Game.dress_gun(wm, r, merc, true)      # (in the eyes' view the magazine is a piece of its own)
			gun.add_child(wm)
			if two:
				var both2 := Game.model("hands_" + r)
				both2.name = "GripTwo"
				gun.add_child(both2)
				Game.apply_left_hand(both2, r)
				var one2 := Game.model("hand_r")      # (the left hand busy reloading: the right one alone)
				one2.name = "GripOne"
				one2.visible = false
				gun.add_child(one2)
			else:
				var one := Game.model("hand_r")
				one.name = "GripOne"
				gun.add_child(one)
				if Game.ITEMS[r]["type"] == "weapon" and ResourceLoader.exists("res://assets/models/hands_%s.glb" % r):
					var both := Game.model("hands_" + r)
					both.name = "GripTwo"
					both.visible = false
					gun.add_child(both)
					Game.apply_left_hand(both, r)
		if body_gun:
			var tm := _held_model(r, true)
			Game.dress_gun(tm, r, merc)
			body_gun.add_child(tm)
	if l != "" and (not two or l == "radio"):
		if gun_l:
			var lm := _held_model(l)
			if Game.is_shield(l):
				lm.position = Vector3(0.05, -0.05, -0.15)
				lm.name = "FpShield"
			gun_l.add_child(lm)
			gun_l.add_child(Game.model("hand_l"))
		if body_l:
			body_l.add_child(_held_model(l, true))
	for holder in [gun, gun_l]:
		if holder:
			_fp_layer(holder)
			Game.dress_hands(holder, merc.get("look", {}))       # (0.57: bare arms = skin-coloured sleeve)
	_scope_lens_setup()
	var fps: Node = gun_l.get_node_or_null("FpShield") if gun_l else null
	if fps:
		_shield_fp(fps)
	for holder in [gun, gun_l]:
		if holder:
			_fp_all(holder)          # (2026-12-09) in front of walls, no shadow of its own
	if _self_shadow:
		for holder in [body_gun, body_l, body_back]:
			if holder:
				_self_mark(holder, not _self_full)
	if back != "" and body_back:
		var bk := Game.model(back)
		Game.dress_gun(bk, back, merc)
		Game.apply_item_tweak(bk, "back/" + Game.tweak_id(back))
		body_back.add_child(bk)

## (0.57) What is held in first person lives on its own render layer: the camera of a scope
## (looking out of the eyepiece) must not see the gun around it.
const FP_LAYER := 1 << 19
const SELF_LAYER := 1 << 16       # (2026-12-09) the own body seen only as a shadow

## (2026-12-09, Ari: "zbraně prochází stěnou… jako moderní hry, aby ta zbraň byla mimo scénu")
## Everything in the first-person view (gun, hands, shield, the hand that reloads, the backpack)
## is drawn squeezed towards the camera (BaseMaterial3D z_clip_scale): the depth test puts it in
## front of a wall it pokes into, its light and size stay where it really is. The materials are
## copies (the 3rd-person guns share the same ones), made once per source material.
## A/B: --oldvm=1 = as before (the gun goes into the wall).
const Z_CLIP := 0.18
static var _zclip_mats := {}
static func zclip_mat(m: Material) -> Material:
	if m == null or _zclip_src.has(m):
		return m
	if m is ShaderMaterial:
		# the game's own world shaders (world.gdshader, world_metal.gdshader) have a z_clip uniform
		var sh: Shader = (m as ShaderMaterial).shader
		if sh == null or not sh.code.contains("uniform float z_clip"):
			return m
	elif not (m is BaseMaterial3D):
		return m
	if not _zclip_mats.has(m):
		var d: Material = m.duplicate()
		if d is ShaderMaterial:
			(d as ShaderMaterial).set_shader_parameter("z_clip", Z_CLIP)
		else:
			(d as BaseMaterial3D).use_z_clip_scale = true
			(d as BaseMaterial3D).z_clip_scale = Z_CLIP
		_zclip_mats[m] = d
		_zclip_src[d] = m
	return _zclip_mats[m]
static var _zclip_src := {}
## The world's own material back (a copy of a first-person part dropped into the scene).
static func unclip(m: Material) -> Material:
	return _zclip_src.get(m, m)

static func zclip_on() -> bool:
	return Game.cmd_arg("oldvm", "") != "1"

## The first-person mesh: no shadow of its own (the own soldier's whole body casts it now) and,
## unless --oldvm=1, drawn in front of walls.
func _fp_mesh(mi: GeometryInstance3D) -> void:
	if Game.cmd_arg("oldself", "") != "1":
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if not zclip_on():
		return
	if mi is MeshInstance3D:
		var m3 := mi as MeshInstance3D
		if m3.material_override:
			m3.material_override = zclip_mat(m3.material_override)
		elif m3.mesh:
			for i in m3.mesh.get_surface_count():
				var cur: Material = m3.get_surface_override_material(i)
				if cur == null:
					cur = m3.mesh.surface_get_material(i)
				var z := zclip_mat(cur)
				if z != cur:
					m3.set_surface_override_material(i, z)
	elif mi.material_override:
		mi.material_override = zclip_mat(mi.material_override)

## Everything under n (added to the eyes' view outside _show_items: the reloading hand, the pack).
func _fp_all(n: Node) -> void:
	if n is GeometryInstance3D:
		_fp_mesh(n)
	for c in n.get_children():
		_fp_all(c)

## (2026-12-09, Ari: "hráč sám vidí svůj stín jen jako ty ruce… ať vidí stín, co vidí jeho
## spoluhráči") The own soldier's body (the one the others see, animated the same way) stays
## in the scene as a shadow only, on SELF_LAYER: the camera never draws it, the own lamp neither
## lights it nor lets it cast (it sits in the head). The first-person gun and hands cast none.
## A/B: --oldself=1 = as before (the body hidden, the hands cast the shadow).
var _self_shadow := false
var _self_mark_t := 0.0
var _self_dt := 0.0
var _self_odd := false
var _self_gear := -1
var _self_full := false            # seen by another camera (a test shot, a cutscene): the whole body
func _self_shadow_init() -> void:
	flash.light_cull_mask = 0xFFFFF & ~SHIELD_LAYER & ~SELF_LAYER
	flash.shadow_caster_mask = 0xFFFFF & ~SHIELD_LAYER & ~SELF_LAYER
	if Game.cmd_arg("oldself", "") == "1":
		body.visible = false
		return
	body.visible = true
	_self_shadow = true
	_self_mark(body, true)

## true = the own body as a shadow only, false = drawn whole (dead and watched by the spectator
## camera, the test room's outside view).
func show_self_body(whole: bool) -> void:
	if not is_multiplayer_authority():
		body.visible = whole
		return
	if whole:
		body.visible = true
		if _self_shadow:
			_self_shadow = false
			_self_mark(body, false)
	elif Game.cmd_arg("oldself", "") == "1":
		body.visible = false
	else:
		body.visible = true
		_self_shadow = true
		_self_full = false
		_self_mark(body, true)

func _self_mark(n: Node, shadow: bool) -> void:
	if n is GeometryInstance3D and not (n is Label3D):
		var g := n as GeometryInstance3D
		if not g.has_meta("cs0"):
			g.set_meta("cs0", g.cast_shadow)
			g.set_meta("ly0", g.layers)
		if shadow:
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			g.layers = SELF_LAYER
		else:
			g.cast_shadow = g.get_meta("cs0")
			g.layers = g.get_meta("ly0")
	for c in n.get_children():
		_self_mark(c, shadow)

## Each physics frame of the own soldier: the shadow body moves like the others see it.
func _self_visuals(delta: float) -> void:
	if not _self_shadow or body == null or not body.visible:
		return
	# (výkon) jen stín: pohyby těla stačí každý druhý krok fyziky (30×/s), výbava jen při změně
	_self_dt += delta
	_self_odd = not _self_odd
	if _self_odd and not _self_full:
		return
	var _pt := PerfLog.t0()
	if gear != _self_gear:
		_self_gear = gear
		_apply_gear()
	_animate_body(_self_dt)
	_self_mark_t -= _self_dt
	_self_dt = 0.0
	PerfLog.took("voják._self_visuals", _pt)
	if _self_mark_t <= 0.0:
		_self_mark_t = 1.0            # (anything hung on the body later: worn gear, dirt…)
		_self_mark(body, not _self_full)

## Own body for another camera than the eyes (autotest shots, the test room mirror camera…):
## drawn whole there, as a shadow only while the eyes look.
func _process(_d: float) -> void:
	if not _self_shadow or body == null:
		return
	var full := body.visible and get_viewport().get_camera_3d() != cam
	if full != _self_full:
		_self_full = full
		_self_mark(body, not full)
const SHIELD_LAYER := 1 << 18     # the shield from the eyes: the own flashlight does not light it

## The shield before the eyes: the own lamp (on the helmet or on the gun, a hand's width behind
## it) neither lights its window (a white glare over the whole view) nor casts its shadow
## forward (the beam stopped by its own shield - dark ahead). Other lights still show it.
func _shield_fp(n: Node) -> void:
	if n is GeometryInstance3D:
		(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		(n as VisualInstance3D).layers = SHIELD_LAYER
	for c in n.get_children():
		_shield_fp(c)
func _fp_layer(n: Node) -> void:
	if n is VisualInstance3D:
		(n as VisualInstance3D).layers = FP_LAYER
	if n is MeshInstance3D:
		# (2026-11-13) the glass of a sight right in front of the eye: clear, no tint and no glare
		# (the tinted window glass went dark against the light and at night)
		var mi: MeshInstance3D = n
		# (2026-11-15) recognised by the model's own material too ("LensGlass"), not only by the
		# override, so no lens in front of the eye is ever left tinted
		for i in mi.get_surface_override_material_count():
			var src: Material = mi.mesh.surface_get_material(i) if mi.mesh else null
			if mi.get_surface_override_material(i) == Game.glass_mat() or (src != null and src.resource_name.ends_with("Glass")):
				mi.set_surface_override_material(i, Game.sight_glass_mat())
	for c in n.get_children():
		_fp_layer(c)

## A held item's model. Clubs (baton) are held upright, ready to come down.
## Knife: blade up in the fist. Radio: upright, antenna up.
func _held_model(id: String, third := false) -> Node3D:
	return Game.held_model(id, third)


# ---- inventory helpers --------------------------------------------------------------
func item_in(slot: String) -> Dictionary:
	return inv.get(slot, {})

## The gun in a hand (empty if that hand holds no firearm).
func gun_in(slot: String) -> Dictionary:
	var it := item_in(slot)
	if it.is_empty() or Game.ITEMS[it["id"]]["type"] != "weapon":
		return {}
	return it

func weapon() -> Dictionary:
	var w := gun_in("rh")
	return w if not w.is_empty() else gun_in("lh")

func has_scanner() -> bool:
	if drone_radar():
		return true
	# 0.72 (Ari): with the helmet display (research) a detector on the belt is enough
	var slots := ["rh", "lh", "b0", "b1", "b2", "b3"] if Game.has_research("detektor_opasek") else ["rh", "lh"]
	for s in slots:
		var it := item_in(s)
		if not it.is_empty() and it["id"] == "scanner":
			return true
	return false

## 0.66 (Ari): alone on a mission the helper drone (Strážce) lends its motion radar - always on in the
## corner of the HUD, as if in hand. The lone mercenary needs no detector nor radio in the kit (co-op unchanged).
func drone_radar() -> bool:
	return mission != null and mission.has_method("solo") and mission.solo() and not mission.home() and not mission.local() and not bool(mission.get("finished"))

## 0.66: alone on a mission the detector and the radio stay in the armoury (the drone does both).
const SOLO_SPARE := ["scanner", "radio"]
func _solo_strip() -> void:
	# (2026-12-10) the radio lives on the belt: an old kit with one in a slot loses it everywhere
	for s in inv.keys():
		if String(inv[s].get("id", "")) == "radio":
			inv.erase(s)
	if not drone_radar():
		return
	for s in inv.keys():
		if String(inv[s].get("id", "")) in SOLO_SPARE:
			inv.erase(s)

## (2026-11-29) kilograms, parts on the guns included (Game.gun_weight); was rounded to whole kilograms,
## so a 0,3 kg part added nothing.
const OVER_MIN := 0.35       # (2026-11-29) the slowest an overloaded soldier gets
var _overloaded := false
func carried_weight() -> float:
	var w := float(Game.ITEMS[armor]["weight"]) if armor != "" else 0.0
	for s in inv:
		w += Game.gun_weight(inv[s]["id"], merc)
	return w

## Finds an item; belt before backpack (like UFO, the backpack is slow to reach).
func find_item(pred: Callable) -> String:
	for s in ["lh", "rh", "b0", "b1", "b2", "b3"] + Game.pack_slots():
		var it := item_in(s)
		if not it.is_empty() and pred.call(it):
			return s
	return ""

func _update_held() -> void:
	var _pt := PerfLog.t0()
	_pl_update_held()
	PerfLog.took("voják._update_held", _pt)

func _pl_update_held() -> void:
	held = item_in("rh").get("id", "")
	held_l = item_in("lh").get("id", "")
	held_back = item_in("back").get("id", "")
	_show_items(held, held_l, held_back)
	if is_multiplayer_authority():
		gear = _gear_mask()

## (0.57) Nobody crawls with an autocannon. A heavy gun with a bipod lies on its legs and stays.
func _prone_heavy(id: String) -> bool:
	return id != "" and Game.ITEMS.get(id, {}).has("heavy") and not Game.has_mod(id, "dvojnozka", merc)

const PRONE_HEAVY_MSG := "Vleže těžkou zbraň neudržíš - nejdřív vstaň."

## The heavy gun leaves the hands: on the back (or down next to you).
func _stow_heavy() -> void:
	var hv := item_in("rh")
	if hv.is_empty():
		return
	if not inv.has("back"):
		inv["back"] = hv
		hv["home"] = "back"
	else:
		mission.drop_item(hv, global_position + Vector3(0, 0.2, 0) - global_transform.basis.z * 0.6)
	inv.erase("rh")
	_update_held()
	mission.hud.message("S těžkou zbraní se plazit nedá - %s jde %s." % [Game.ITEMS[hv["id"]]["short"], "na záda" if item_in("back") == hv else "k zemi"], 3.0)

## Moves an item between two slots, taking time like in UFO: the belt is quick,
## the backpack is a dig (and you stand still while digging).
func timed_move(a: String, b: String) -> bool:
	if a == b or not inv.has(a):
		return false
	var ia: Dictionary = inv[a]
	var ib = inv.get(b)
	# what would the hands hold afterwards?
	var after := inv.duplicate()
	after.erase(a); after.erase(b)
	after[b] = ia
	if ib != null: after[a] = ib
	for sl in after:
		if sl in ["rh", "lh", "back", "side"] or Game.can_slot(sl, after):
			var why := Game.slot_refuse(sl, after[sl]["id"], after)
			if why != "":
				mission.hud.message(why, 2.0)
				return false
	var r: Dictionary = after.get("rh", {})
	var l: Dictionary = after.get("lh", {})
	if prone and not r.is_empty() and r != inv.get("rh") and _prone_heavy(r["id"]):
		mission.hud.message(PRONE_HEAVY_MSG, 2.0)
		return false
	if not r.is_empty() and Game.two_handed(r["id"]) and not l.is_empty():
		mission.hud.message("Obouruční zbraň potřebuje obě ruce - štít nejdřív odlož.", 2.0)
		return false
	var t: float = Game.fetch_time(ia["id"], a, merc)
	if ib != null:
		t = max(t, Game.fetch_time(ib["id"], b, merc))
	t *= 0.65 if Game.has_talent(merc, "rychle_prebiti") else 1.0
	var dig := a.begins_with("p") or b.begins_with("p")
	busy_stand = dig
	if dig:
		_pack_sounds()
	_start_busy(t, ("Hrabu se v batohu" if dig else "Beru") + ": " + Game.ITEMS[ia["id"]]["short"], func():
		busy_stand = false
		if inv.get(a) != ia:
			return
		inv.erase(a); inv.erase(b)
		inv[b] = ia
		if ib != null: inv[a] = ib
		for hs in [a, b]:
			if inv.has(hs) and hs in ["back", "side", "b0", "b1", "b2", "b3"]:
				inv[hs]["home"] = hs
		_update_held()
		Game.play_ui(self, "reload", -16))
	return true

## Where an item taken out by a shortcut came from (medkit by H).
var _came_from := {}
## Q: the slot of what the hands held before Q brought the primary out (Q again brings it back).
var _q_prev := ""

## One thing in the hands at a time. 1 = primary weapon, 2 = secondary, 3-6 = belt; what the
## hands held goes back where it came from (its home), else to the slot it is swapped with,
## else to a free belt/pack slot. Belt and holsters are quick, the backpack is a dig.
func draw_slot(src: String) -> void:
	if busy > 0 or not inv.has(src) or src == "rh":
		return
	var it: Dictionary = inv[src]
	if Game.is_shield(it["id"]):
		_draw_shield(src)
		return
	var why := Game.slot_refuse("rh", it["id"])
	if why == "" and prone and _prone_heavy(it["id"]):
		why = PRONE_HEAVY_MSG
	if why != "":
		mission.hud.message(why, 2.0)
		return
	var cur := item_in("rh")
	var put := ""
	if not cur.is_empty():
		var home: String = cur.get("home", "")
		if home != "" and home != src and not inv.has(home) and Game.slot_refuse(home, cur["id"]) == "":
			put = home
		elif Game.slot_refuse(src, cur["id"]) == "":
			put = src          # straight swap
		else:
			put = _free_slot([src])
		if put == "":
			mission.hud.message("Není kam uklidit %s." % Game.ITEMS[cur["id"]]["short"], 1.5)
			return
	# a long gun and the shield do not go together: the shield goes off the arm
	var shield_to := ""
	if Game.two_handed(it["id"]) and inv.has("lh"):
		shield_to = _free_slot([src, put])
		if shield_to == "":
			mission.hud.message("S dlouhou zbraní štít neudržíš a není kam ho dát.", 2.0)
			return
	var t: float = Game.fetch_time(it["id"], src, merc)
	_draw_id = it["id"]
	if put != "":
		t += Game.fetch_time(cur["id"], put, merc) * 0.6
	t *= 0.65 if Game.has_talent(merc, "rychle_prebiti") else 1.0
	var dig := src.begins_with("p") or put.begins_with("p")
	busy_stand = dig
	if dig:
		_pack_sounds()
	if src in ["back", "side", "b0", "b1", "b2", "b3"]:
		it["home"] = src
	_start_busy(t, ("Hrabu se v batohu" if dig else "Beru") + ": " + Game.ITEMS[it["id"]]["short"], func():
		busy_stand = false
		if inv.get(src) != it or (not cur.is_empty() and inv.get("rh") != cur):
			return
		inv.erase(src)
		if not cur.is_empty():
			inv.erase("rh")
			inv[put] = cur
			if put in ["back", "side", "b0", "b1", "b2", "b3"]:
				cur["home"] = put
		if shield_to != "":
			inv[shield_to] = inv["lh"]
			inv.erase("lh")
		inv["rh"] = it
		_update_held()
		Game.play_ui(self, "reload", -16))

## A shield from the belt/backpack (hotbar key) goes onto the LEFT arm, not into the hands.
## A long gun in the hands goes away first (it needs both hands); a one-handed weapon
## (pistol, knife, sabre) stays. A shield already on the arm swaps into the shield's slot.
func _draw_shield(src: String) -> void:
	var it: Dictionary = inv[src]
	var old := item_in("lh")
	var rh := item_in("rh")
	var put := ""
	if not rh.is_empty() and Game.two_handed(rh["id"]):
		var home: String = rh.get("home", "")
		if home != "" and home != src and not inv.has(home) and Game.slot_refuse(home, rh["id"]) == "":
			put = home
		elif not inv.has("back") and Game.slot_refuse("back", rh["id"]) == "":
			put = "back"               # a long gun goes on the back (slot 1)
		elif old.is_empty() and Game.slot_refuse(src, rh["id"]) == "":
			put = src
		else:
			put = _free_slot([src])
		if put == "":
			mission.hud.message("Dlouhá zbraň potřebuje obě ruce a není kam ji uklidit - štít nejde nasadit.", 2.0)
			return
	var t: float = Game.fetch_time(it["id"], src, merc)
	if put != "":
		t += Game.fetch_time(rh["id"], put, merc) * 0.6
	t *= 0.65 if Game.has_talent(merc, "rychle_prebiti") else 1.0
	var dig := src.begins_with("p") or put.begins_with("p")
	busy_stand = dig
	if dig:
		_pack_sounds()
	if src.begins_with("b"):
		it["home"] = src
	_start_busy(t, ("Hrabu se v batohu" if dig else "Beru") + ": " + Game.ITEMS[it["id"]]["short"], func():
		busy_stand = false
		if inv.get(src) != it or inv.get("lh", {}) != old or (not rh.is_empty() and inv.get("rh") != rh):
			return
		inv.erase(src)
		if not old.is_empty():
			inv[src] = old
			if src.begins_with("b"):
				old["home"] = src
		if put != "":
			inv.erase("rh")
			inv[put] = rh
			if put in ["back", "side", "b0", "b1", "b2", "b3"]:
				rh["home"] = put
		inv["lh"] = it
		_update_held()
		Game.play_ui(self, "reload", -16))

## The shield's own belt key again: the shield goes off the arm back to that slot.
func _stow_shield(slot: String) -> void:
	timed_move("lh", slot)

## Puts what the hands hold away (home, else a free slot) - hands empty.
func holster() -> void:
	var cur := item_in("rh")
	if cur.is_empty() or busy > 0:
		return
	var home: String = cur.get("home", "")
	var to := home if home != "" and not inv.has(home) else _free_slot([])
	if to == "":
		mission.hud.message("Není kam to uklidit.", 1.5)
		return
	timed_move("rh", to)

## Q: the primary weapon into the hands; Q again brings back what the hands held before.
func _q_swap(_two: bool) -> void:
	var rh := item_in("rh")
	if not rh.is_empty() and rh.get("home", "") == "back":
		if _q_prev != "" and inv.has(_q_prev):
			draw_slot(_q_prev)
		else:
			holster()
		_q_prev = ""
		return
	if not inv.has("back"):
		mission.hud.message("Nemáš primární zbraň (slot 1).", 1.5)
		return
	_q_prev = String(rh.get("home", "")) if not rh.is_empty() else ""
	draw_slot("back")

## Keys 1 and 2: primary / secondary weapon. Pressed again with it in the hands: put it away.
func _weapon_key(slot: String) -> void:
	var rh := item_in("rh")
	if not rh.is_empty() and rh.get("home", "") == slot:
		holster()
		return
	if not inv.has(slot):
		mission.hud.message("Ve slotu %s nic není." % ("1 (primární zbraň)" if slot == "back" else "2 (sekundární zbraň)"), 1.5)
		return
	draw_slot(slot)

func _free_slot(skip: Array) -> String:
	for sl in ["b0", "b1", "b2", "b3"] + Game.pack_slots():
		if not inv.has(sl) and not sl in skip:
			return sl
	return ""

## Throws a thing from the inventory on the ground in front (anyone can pick it up).
func drop_slot(slot: String) -> void:
	if not inv.has(slot) or busy > 0:
		return
	var it: Dictionary = inv[slot]
	inv.erase(slot)
	_update_held()
	mission.drop_item(it, global_position + Vector3(0, 0.3, 0) - global_transform.basis.z * 0.9)
	mission.hud.message("Zahozeno: %s" % Game.ITEMS[it["id"]]["short"], 1.5)

# ---- T: the radio. On the belt it is at hand at once, from the pack it takes a moment.
# Whatever is in the hands goes down first (the left hand lets go, the gun sinks out of
# sight in the right), then the radio comes up; let go of T and the gun comes back up.
# With radios in the helmets (research) nothing of this is needed.
var radio_up := false
var _radio_fetch := 0.0
var _radio_lower := 0.0
var _radio_have := false

var _radio_snd := false
func _radio_tick(delta: float) -> void:
	var held_t := Input.is_action_pressed("radio_talk") and not downed and not dead
	var on := held_t and (radio_up or Game.has_research("vysilacky"))
	if on != _radio_snd:
		_radio_snd = on
		Game.play_at(mission, "radio_click", global_position + Vector3.UP * 1.5, -8)
	if not held_t:
		if radio_up or _radio_fetch > 0.0 or _radio_have:
			radio_up = false
			_radio_have = false
			_radio_fetch = 0.0
			_update_held()
		_radio_lower = move_toward(_radio_lower, 1.0 if emote != 0 else 0.0, delta * 3.5)
		return
	if Game.has_research("vysilacky"):
		return     # in the helmet: no hands needed
	# (2026-12-10, Ari) the radio is clipped to the belt: always at hand, no fetching from the pack
	_radio_have = true
	if held == "radio":
		radio_up = true      # the radio itself is in the hands
		return
	# the hands are busy with something: down with it first, then the radio
	var needs_down := held != ""
	_radio_lower = move_toward(_radio_lower, 1.0 if needs_down else 0.0, delta * 3.5)
	if not radio_up and (not needs_down or _radio_lower >= 0.98):
		radio_up = true
		held_l = "radio"
		_show_items(held, "radio", held_back)

## Keys 3-6: a belt slot into the hands (ammunition on the belt reloads instead).
## An empty belt slot takes what the hands hold.
func _belt_key(i: int) -> void:
	var slot := "b%d" % i
	if not inv.has(slot):
		var lh := item_in("lh")
		if not lh.is_empty() and lh.get("home", "") == slot and busy <= 0:
			_stow_shield(slot)
		elif inv.has("rh"):
			timed_move("rh", slot)
		return
	var id: String = inv[slot]["id"]
	if Game.ITEMS[id]["type"] == "ammo":
		var g := gun_in("rh")
		if not g.is_empty() and id in Game.ammo_types(g["id"]):
			if id != String(Game.ITEMS[g["id"]]["ammo"]) or g.has("sel"):
				g["sel"] = id
			_reload(g, Game.ITEMS[g["id"]])
			return
		mission.hud.message("%s - do ruky se nebere, nabíjí se klávesou R." % Game.ITEMS[id]["short"], 2.0)
		return
	var rh := item_in("rh")
	if not rh.is_empty() and rh.get("home", "") == slot:
		holster()
		return
	draw_slot(slot)

# ---- input (owner only) ------------------------------------------------------------
func _unhandled_input(event: InputEvent) -> void:
	if not is_multiplayer_authority() or mission.finished:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		# screen pixels, not the low-res viewport: same feel at any window size
		_mouse += event.screen_relative

## 0.62 (Ari: "vydrží běžet sotva 4 sekundy, dal bych to alespoň na 8 v základu"): seconds of a full
## sprint from a full breath - 8 s with the lowest Výdrž (50), about 13 s with the highest (85);
## the Sprinter talent lasts 1.67x as long (it used to be 2.6-3.3 s, Sprinter 4.3-5.5 s).
func sprint_time() -> float:
	var secs := 1.0 + float(merc.get("stamina", 60)) * 0.14
	return secs / (0.6 if Game.has_talent(merc, "sprinter") else 1.0)

## 0.62 talent Zadržet dech: aiming, Shift held = the breath is held, the gun almost still for up to
## HOLD_BREATH s; let go (or out of breath) and the hands shake more for a while, then it is ready again.
const HOLD_BREATH := 4.0
var _breath_left := HOLD_BREATH
var _breath_after := 0.0
var breath_held := false
func _hold_breath(delta: float) -> float:
	var _pt := PerfLog.t0()
	var _pr = _pl_hold_breath(delta)
	PerfLog.took("voják._hold_breath", _pt)
	return _pr

func _pl_hold_breath(delta: float) -> float:
	breath_held = false
	if not Game.has_talent(merc, "zadrzet_dech"):
		return 1.0
	if _breath_after > 0.0:
		_breath_after -= delta
		if _breath_after <= 0.0:
			_breath_left = HOLD_BREATH
		return 1.6
	if aiming and Input.is_action_pressed("sprint") and _breath_left > 0.0 and not downed:
		_breath_left -= delta
		breath_held = true
		if _breath_left <= 0.0:
			_breath_after = 2.5
		return 0.12
	if _breath_left < HOLD_BREATH:
		# let go early: a shorter gasp, as long as the breath was held
		_breath_after = 0.5 + 2.0 * (HOLD_BREATH - _breath_left) / HOLD_BREATH
	return 1.0

## 0.62 talent Opora týmu: a teammate with it within 10 m - the fear grows a quarter slower.
func _backed() -> float:
	for p in mission.players():
		if p != self and not p.dead and not p.downed and Game.has_talent(p.merc, "opora_tymu") and p.global_position.distance_to(global_position) < 10.0:
			return 0.75
	return 1.0

func _physics_process(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_physics_process(delta)
	PerfLog.took("vojáci: snímek", _pt)

func _pl_physics_process(delta: float) -> void:
	_blood_watch(delta)
	_mg_tick()
	_drag_sound(delta)
	if not is_multiplayer_authority():
		_remote_visuals()
		return
	_illusion_tick(delta)
	_contact_tick(delta)
	_fit_body_shape()
	if dead or mission.finished:
		velocity = Vector3.ZERO
		if dead:
			_spectate(delta)
		return
	var inv_open: bool = mission.hud.inventory_open
	# look
	var sens := 0.0012 * Game.mouse_sens * ((0.22 if scoped() or (sight_mode() == "scope" and float(Game.sight_of(weapon().get("id", ""), merc).get("zoom", 1.0)) >= 3.0) else 0.6) if aiming else 1.0)
	rotation.y -= _mouse.x * sens
	pitch = clamp(pitch - _mouse.y * sens * (-1.0 if Game.invert_y else 1.0), -1.4, 1.4)
	_mouse = Vector2.ZERO
	# sway: steady hands come from reactions; stress shakes them
	var shake := (0.25 + stress / 90.0) * (1.6 - float(merc.get("reactions", 45)) / 100.0)
	if Game.has_talent(merc, "pevna_ruka"): shake *= 0.65
	if prone: shake *= 0.5
	var wid: String = weapon().get("id", "")
	if aiming and Game.has_mod(wid, "optika", merc): shake *= 0.6      # the scope steadies the picture
	shake *= Game.mod_sway(wid, merc)      # (0.57) a bayonet or a suppressor make the front heavy, a grip steadies (2026-11-29: one function with the Úpravy zbraní screen)
	var held := _hold_breath(delta)      # (0.62) talent Zadržet dech
	shake *= held
	_sway = _sway.lerp(Vector2(randf_range(-1, 1), randf_range(-1, 1)) * shake * 0.02, delta * 2.0)
	# breathing after a run: the sights rise and fall, slower as it calms down
	_breath_ph += delta * lerp(1.2, 3.2, breath)
	var bsw := Vector2(sin(_breath_ph * 0.5) * 0.4, sin(_breath_ph)) * breath * 0.035 * (0.6 if aiming else 1.0) * (0.15 if held < 1.0 else 1.0)
	head.rotation.x = pitch + _sway.y + bsw.y
	head.rotation.y = _sway.x + bsw.x
	_cam_bob(delta)      # (0.68+) the head moves with the steps and the breath
	_lean_tick(delta, inv_open)
	if _mantle_t >= 0.0:
		_mantle_tick(delta)
		return
	# in the air with Space held, a ledge in reach in front: grab it and pull up
	if not is_on_floor() and Input.is_action_pressed("jump") and not downed and _mantle_cd <= 0.0 and _mantle_try(MANTLE_JUMP):
		return
	_mantle_cd = maxf(0.0, _mantle_cd - delta)
	# stance
	if downed:
		if panic != "":
			panic = ""
			_daze_end()
		_downed(delta)
		return
	if panic != "":
		_panic_tick(delta)
		_stress(delta)
		_bleed(delta)
		_flicker(delta)
		return
	if Input.is_action_just_pressed("crouch") and not inv_open:
		crouching = not crouching
		prone = false
	if Input.is_action_just_pressed("prone") and not inv_open:
		prone = not prone
		crouching = false
		Game.play_at(mission, "prone", global_position, -6 if prone else -10)
		_start_busy(0.8, "Lehám si" if prone else "Vstávám", func(): pass)
	# (2026-11-27) not only when lying down: whatever brings a heavy gun into the hands while
	# prone (keys 1-6, wheel, inventory, pick-up, debug...) ends up here the same frame
	if prone and _prone_heavy(item_in("rh").get("id", "")):
		_stow_heavy()
	head.position.y = lerp(head.position.y, 0.35 if prone else (1.0 if crouching else 1.6), delta * 6.0)
	var rh := item_in("rh")
	var two := not rh.is_empty() and Game.two_handed(rh["id"])
	var brace_w: bool = two and Game.ITEMS[rh["id"]].get("brace", false)
	# heavy guns are not aimed down a sight: they are pulled in tight to the body
	bracing = brace_w and Input.is_action_pressed("aim") and not inv_open and not sprinting and busy <= 0
	_shield_knock = maxf(0.0, _shield_knock - delta)
	# holding it up is hard work: out of breath, the arm drops it
	shield_up = Game.is_shield(item_in("lh").get("id", "")) and Input.is_action_pressed("aim") and not inv_open and busy <= 0 and not prone and not _winded and _shield_knock <= 0.0
	# the window cracks with every hit the shield takes
	var _shmax := shield_max(item_in("lh").get("id", ""))
	mission.hud.visor(clampf((0.75 - float(item_in("lh").get("hp", _shmax)) / _shmax) / 0.75, 0.0, 1.0) if shield_up else 0.0)
	aiming = (two and not brace_w or pistol_grip()) and Input.is_action_pressed("aim") and not inv_open and not sprinting and busy <= 0 and not shield_up
	if cam:
		var scoped: bool = aiming and Game.ITEMS[rh["id"]].get("scope", false)
		var zoom := 0.2 if scoped else (0.45 if Game.has_mod(rh.get("id", ""), "optika", merc) else 0.7)
		var sg := Game.sight_of(rh.get("id", ""), merc) if two or pistol_grip() else {}
		if not sg.is_empty():
			scoped = false      # (a built-in scope too: its picture is in the eyepiece now)
			zoom = float(sg["fov"])       # (0.57) looking through the sight: the scope magnifies in its eyepiece
		cam.fov = lerp(cam.fov, Game.fov * zoom if aiming else Game.fov, delta * (14.0 if scoped else 8.0) * (1.5 if Game.has_talent(merc, "pevna_ruka") else 1.0) * Game.part_mult(rh.get("id", ""), "ads", merc))
		if gun:
			gun.visible = not (scoped and cam.fov < Game.fov * 0.4)
	# move
	var dir := Vector3.ZERO
	if not inv_open and not _seated():
		var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		dir = (transform.basis * Vector3(iv.x, 0, iv.y)).normalized()
	# out of breath: no sprint until the stamina is back over a quarter AND Shift is pressed again
	# (otherwise the regen of a single frame flips sprint on and off - the gun twitches)
	if stamina <= 1.0:
		_winded = true
	if _winded and stamina > 25.0 and not Input.is_action_pressed("sprint"):
		_winded = false
	var sprint := Input.is_action_pressed("sprint") and not _winded and not crouching and not prone and not aiming and not shield_up and dir.length() > 0.1 and not busy_stand and not _self_healing() and not _heal_still()
	if _winded and Input.is_action_just_pressed("sprint"):
		mission.hud.message("Nemáš dech.", 1.0)
	sprinting = sprint
	var speed := 0.7 if prone else (CROUCH if crouching else (SPRINT if sprint else WALK))
	if aiming:
		speed *= 0.6
	if shield_up:
		speed *= 0.3              # behind the shield: a step at a time
	if bracing:
		speed *= 0.55
	if _self_healing() and not Game.has_talent(merc, "polni_osetreni"):
		speed *= SELF_HEAL_SLOW
	if busy_stand or _heal_still():
		speed = 0.0
	# heavy weapons slow you down
	var heavy: float = Game.mod_heavy(rh["id"], merc) if not rh.is_empty() else 1.0      # (nosný systém: Game.mod_heavy)
	if Game.has_talent(merc, "tezka_vaha"): heavy = 1.0 - (1.0 - heavy) * 0.5
	speed *= heavy
	var w := carried_weight()
	var strength := Game.carry_cap(merc)
	# (2026-11-29, Ari: "když je postava přetížená, není to znát") - the speed falls with the square
	# of the overload (20 % over = 0,69×, 50 % over = 0,44×, at worst 0,35×), sprint drains faster,
	# stamina comes back slower, and the soldier is told once when it starts
	var over := w / maxf(strength, 1.0)
	if over > 1.0:
		speed *= maxf(OVER_MIN, 1.0 / (over * over))
	if (over > 1.0) != _overloaded:
		_overloaded = over > 1.0
		if _overloaded and is_multiplayer_authority() and mission and mission.hud:
			mission.hud.message("Jsi přetížený (%s / %s kg): jdeš pomaleji a rychleji se zadýcháš." % [Game.kg_text(w), Game.kg_text(strength)], 3.0)
	if Game.veteran() and hp < max_hp * 0.6:
		speed *= 0.6 + 0.4 * hp / (max_hp * 0.6)   # limping
	var drain := 100.0 / sprint_time() * maxf(1.0, over)
	if sprint:
		stamina = max(0.0, stamina - delta * drain)
		breath = min(1.0, breath + delta * 0.22)
	elif shield_up:
		stamina = max(0.0, stamina - delta * drain * 0.12)      # (six kilos at arm's length)
	else:
		stamina = min(100.0, stamina + delta * 9.0 / maxf(1.0, over))
		# breath calms slowly (faster when standing still, crouched or prone)
		var calm := 0.09 * (1.6 if dir.length() < 0.1 else 1.0) * (1.4 if crouching or prone else 1.0)
		if Game.has_talent(merc, "sprinter"): calm *= 1.5
		breath = max(0.0, breath - delta * calm)
	if breath > 0.35:
		_breath_snd -= delta
		if _breath_snd <= 0:
			_breath_snd = lerp(2.6, 1.1, breath)
			# (0.61) a woman breathes with her own recording (breath_female...), a man with the common one
			var bs := Game.voice_of("breath_scared" if stress > 60.0 else "breath", merc.get("look", {}).get("female", false))
			if bs != "":
				Game.play_ui(self, bs, -22 + breath * 12.0)
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	# 0.62: wedged between two slopes too steep to stand on (a torn plate against a wall, stones in a
	# V): not on the floor, yet not falling either - Space still jumps out (Ari got stuck for good)
	var footing := is_on_floor() or _wedge_t > WEDGE_T
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	if footing and Input.is_action_just_pressed("jump") and not crouching and not prone and not inv_open and not busy_stand and not _self_healing() and not _heal_still():
		if not _mantle_try(MANTLE_STAND) and not _unstuck_try():
			velocity.y = 4.2
			_wedge_t = 0.0
	var stepped := StepUp.climb(self, delta, StepUp.MAN)     # (0.62: up a kerb without a jump)
	if stepped > 0.0:
		head.position.y -= stepped     # (2026-11-22) the eyes follow up smoothly (the head lerps back), no hop in the view
	var y_before := global_position.y
	move_and_slide()
	if not is_on_floor() and get_slide_collision_count() > 0 and global_position.y - y_before > -0.004 and velocity.y <= 0.5:
		_wedge_t += delta
	else:
		_wedge_t = 0.0
	# footsteps: what you sound like is what the aliens hear
	if is_on_floor() and dir.length() > 0.1:
		step_t -= delta * speed
		if step_t <= 0:
			step_t = 1.6
			var quiet := 0.5 if Game.has_talent(merc, "kocici_krok") else 1.0
			var surf := Game.surface_at(self, global_position, mission.map)
			if "wx" in mission and mission.wx and mission.wx.puddle_at(global_position):
				surf = "water"       # (2026-11-17) a splash in a puddle
			Game.play_at(self, "step_%s%d" % [surf, randi() % 4], global_position, (-24 if prone else (-19 if crouching else (-7 if sprint else -13))) + float(Game.STEP_DB.get(surf, 0.0)) - (4.0 if quiet < 1.0 else 0.0))
			if sprint and randf() < 0.5:
				Game.play_at(self, "gear", global_position + Vector3.UP, -12)   # the kit rattles when you run
			mission.noise(global_position, (1.0 if prone else (2.0 if crouching else (14.0 if sprint else 6.0))) * quiet * mission.step_noise())
	# actions
	fire_cd -= delta
	_pulse_tick(delta)
	spread_bloom = max(0.0, spread_bloom - delta * 3.0)
	spin = max(0.0, spin - delta * 0.8)
	_act_tick()
	if busy > 0:
		_heal_release()
	if busy > 0:
		busy -= delta
		if busy <= 0 and busy_done.is_valid():
			busy_done.call()
		elif Input.is_action_just_pressed("fire") and busy_text.begins_with("Přebíjím po"):
			busy = 0.0       # interrupt single-round reloading to shoot
	elif not inv_open:
		_actions(delta)
	if inv_open:
		_click_lock = true      # a click in a menu must not fire the gun when the menu closes
	_stress(delta)
	_bleed(delta)
	healed_t = maxf(0.0, healed_t - delta)
	_laser_charge(delta)
	_edge_tick(delta)
	_lc_hum_tick()
	_mg_cool(delta)
	_kit_tick(delta)
	_laser_dot()
	if Input.is_action_just_pressed("flashlight"):
		light_on = not light_on
	if not _eyes_done:
		_eyes_done = true
		if Game.has_talent(merc, "nocni_oko"):
			mission.night_eyes()
	if Input.is_action_just_pressed("firemode") and not inv_open:
		# the selector on the rifles (0.57, after the AR-01's entry): bursts or single, aimed shots
		var fw := weapon()
		if not fw.is_empty() and Game.ITEMS[fw["id"]].has("ammo_alt"):
			var kinds := Game.ammo_types(fw["id"])
			var cur := kinds.find(String(fw.get("sel", kinds[0])))
			fw["sel"] = kinds[(cur + 1) % kinds.size()]
			Game.play_ui(self, "clink", -6)
			mission.hud.message("Nabíjíš: %s." % Game.ITEMS[fw["sel"]]["short"], 1.2)
		elif not fw.is_empty() and Game.ITEMS[fw["id"]].has("bursts"):
			# PM-01: short (5), long (10) or the whole PL-MAG in one go
			var bl: Array = Game.ITEMS[fw["id"]]["bursts"]
			fw["burst"] = (int(fw.get("burst", 0)) + 1) % bl.size()
			Game.play_ui(self, "clink", -6)
			mission.hud.message(burst_name(fw) + ".", 1.2)
		elif not fw.is_empty() and Game.ITEMS[fw["id"]].get("modes", false):
			semi = not semi
			Game.play_ui(self, "clink", -6)
			mission.hud.message("Jednotlivé rány." if semi else "Dávky.", 1.2)
		elif not fw.is_empty() and Game.ITEMS[fw["id"]].has("pulses"):
			# (0.72.3 Ari) LR-01: one full pulse, or the cell split into a short burst of weaker pulses
			fw["pulse"] = not fw.get("pulse", false)
			Game.play_ui(self, "clink", -6)
			mission.hud.message(pulse_name(fw) + ".", 1.2)
		elif not fw.is_empty():
			# (0.72.3 Ari: "B nepřepíná") a gun without a selector says so instead of doing nothing
			Game.play_ui(self, "clink", -12)
			mission.hud.message(firemode_none(fw["id"]), 1.6)
	_nvg_battery(delta)
	# (0.80 Ari) MD-01 "podporuje omezení hlasitosti, při kterém zůstává aktivní vizuální signalizace"
	if Input.is_action_just_pressed("scan_mute") and not inv_open and has_scanner() and not drone_radar():
		Game.scan_muted = not Game.scan_muted
		Game.save_settings()
		Game.play_ui(self, "clink", -12)
		mission.hud.message("Detektor ztlumen, jen displej." if Game.scan_muted else "Detektor pípá.", 1.6)
	if Input.is_action_just_pressed("nvg") and not inv_open:
		var nv := find_item(func(it): return it["id"] == "nvg")
		if nv != "" and float(item_in(nv).get("batt", NVG_BATT)) <= 0.0 and not mission.nvg_on:
			mission.hud.message("Noktovizor nejde zapnout, baterie je vybitá.", 2.0)
			Game.play_ui(self, "clink", -8)
		elif nv != "":
			# up -> down (passive, it needs a little light) -> down with the IR illuminator -> up
			if not mission.nvg_on:
				ir_on = false
				mission.set_nvg(true, false)
				mission.hud.message("Noktovizor sklopen.", 1.5)
			elif not ir_on:
				ir_on = true
				mission.set_nvg(true, true)
				mission.hud.message("Přísvit zapnut.", 1.5)
			else:
				ir_on = false
				mission.set_nvg(false)
				mission.hud.message("Noktovizor nahoru.", 1.5)
			Game.play_ui(self, "clink", -8)
		else:
			mission.hud.message("Nemáš noktovizor (kup ho ve výzbroji).", 2.0)
	if mission.nvg_on and (downed or find_item(func(it): return it["id"] == "nvg") == ""):
		mission.set_nvg(false)
	if ir_on and not mission.nvg_on:
		ir_on = false
	flash.visible = light_on
	_place_flash()
	_flicker(delta)
	# evac: E at the Kondor
	gear = _gear_mask()
	_viewmodel_motion(delta, Vector2(velocity.x, velocity.z).length())
	_self_visuals(delta)
	# evac: hold E for two seconds (no accidental take-offs)
	# once you have held E for 2 s you stay "on board" until you step out (others can take their time)
	var at_ship: bool = global_position.distance_to(mission.map["evac"]) < 3.5
	# sabotage: hold E at a beacon to plant a charge
	var bi: int = mission.beacon_near(global_position)
	if bi >= 0 and Input.is_action_pressed("use") and not inv_open and not downed:
		plant_hold += delta
		if plant_hold >= 3.0:
			plant_hold = 0.0
			mission.plant.rpc_id(1, bi)
	else:
		plant_hold = 0.0
	_evac_input(at_ship, inv_open)

## Enter in the ship: "ready to take off" (again = not yet). The wounded on the floor can
## do it too; the dead cannot. Leaving the ship takes it back.
func _evac_input(at_ship: bool, inv_open: bool) -> void:
	# the job is done: Enter anywhere calls the transport (no walk back needed)
	if not at_ship and not mission.objective_done():
		wants_evac = false
		return
	if not mission.started() or inv_open or dead:
		return
	if Input.is_action_just_pressed("ready"):
		wants_evac = not wants_evac
		mission.hud.message("PŘIPRAVEN K ODLETU - čeká se na ostatní (Enter = ještě ne)." if wants_evac else "Ještě neodlétáme.", 2.5)
		Game.play_ui(self, "clink", -10)

## Fire selector of the rifles: true = single shots.
var semi := false
var _burst_n := 0      # pulses in the current PM-01 burst
var _pulled := false    # the trigger was pulled anew and no shot has come of it yet (the spin-up guns)

## B on a gun with nothing to switch: what it says (lasers fire single charged pulses by design).
static func firemode_none(id: String) -> String:
	var r: Dictionary = Game.ITEMS[id]
	if r.get("laser", false):
		return "%s nemá přepínač: střílí jednotlivé pulzy, mezi nimi se dobíjí článek." % r["short"]
	return "%s nemá přepínač režimu střelby." % r["short"]

## LR-01's selector: "Jednotlivé rány" / "Dávka (5 pulzů)".
func pulse_name(it: Dictionary) -> String:
	if it.get("pulse", false):
		var n := int(Game.ITEMS[it["id"]]["pulses"])
		return "Dávka (%d %s)" % [n, "pulzy" if n < 5 else "pulzů"]
	return "Jednotlivé rány"

func burst_name(it: Dictionary) -> String:
	var bl: Array = Game.ITEMS[it["id"]].get("bursts", [0])
	var n: int = int(bl[int(it.get("burst", 0)) % bl.size()])
	return {5: "Krátká dávka (5)", 10: "Prodloužená dávka (10)"}.get(n, "Úplná dávka")

## Laser sight: a red dot where the gun points (only while the gun is up, not sprinting).
## (0.57) A dot dancing on an alien's chest tells it where the shooter is.
var _dot: MeshInstance3D
var _dot_tell := 0.0
func _laser_dot() -> void:
	var _pt := PerfLog.t0()
	_pl_laser_dot()
	PerfLog.took("voják._laser_dot", _pt)

func _pl_laser_dot() -> void:
	var w := weapon()
	var on: bool = not w.is_empty() and Game.has_mod(w["id"], "laser", merc) and not sprinting and not mission.hud.inventory_open and not downed
	if _dot == null:
		if not on:
			return
		_dot = MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.025
		sm.height = 0.05
		sm.radial_segments = 6
		sm.rings = 3
		_dot.mesh = sm
		_dot.material_override = Game.color_mat(Color(1.0, 0.05, 0.02), true)
		_dot.top_level = true
		add_child(_dot)
	_dot.visible = on
	if not on:
		return
	var from := cam.global_position
	var to := from - cam.global_transform.basis.z * 60.0
	var q := PhysicsRayQueryParameters3D.create(from, to, Game.WORLD | 4 | Game.GLASS)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	_dot.visible = not hit.is_empty()
	if not hit.is_empty():
		_dot.global_position = hit["position"]
		var c: Object = hit.get("collider")
		_dot_tell -= get_physics_process_delta_time()
		if c and c.has_method("is_alien") and not c.dead and _dot_tell <= 0.0 and from.distance_to(hit["position"]) < 30.0:
			_dot_tell = 1.0
			_laser_seen.rpc_id(1, String(c.name))

## HC-01's round: after the hit the incendiary charge burns for a moment (fire damage on the
## alien, a chance to set what burns alight). Host.
@rpc("any_peer", "call_local", "reliable")
func _incendiary(alien_name: String, at: Vector3) -> void:
	if not multiplayer.is_server():
		return
	if mission._flammable_near(at, 1.5) and randf() < 0.5:
		mission.ignite(at, 0.6)
	if alien_name == "":
		return
	for k in 2:
		get_tree().create_timer(0.4 + k * 0.5).timeout.connect(func():
			var a: Node = mission.actors.get_node_or_null(alien_name) if is_instance_valid(mission) else null
			if a and not a.dead:
				mission.hit_kind = "fire"
				a.damage(9.0, at, self)
				mission.hit_kind = "")

@rpc("any_peer", "call_local", "reliable")
func _laser_seen(alien_name: String) -> void:
	if not multiplayer.is_server():
		return
	var a: Node = mission.actors.get_node_or_null(alien_name)
	if a == null or a.dead or a.state == a.S.COMBAT:
		return
	a.alert = true
	a._know(self, 4.0)
	a.hear(global_position, 999.0)

## The minigun's barrels heat up with every round and cool when it rests (0.57, MG-01's entry);
## full heat locks the trigger until they have cooled to a safe level.
var mg_heat := 0.0
var _mg_hot := false
func _mg_cool(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_mg_cool(delta)
	PerfLog.took("voják._mg_cool", _pt)

func _pl_mg_cool(delta: float) -> void:
	if mg_heat <= 0.0:
		return
	if _since_shot > 0.2:
		mg_heat = maxf(0.0, mg_heat - delta * 0.3)
	if _mg_hot and mg_heat < 0.4:
		_mg_hot = false
		Game.play_ui(self, "clink", -10)

## Laser cells refill by themselves once the trigger has rested for a moment.
var _since_shot := 9.0
const PC_FOLLOW := 5.0      # PC-01: a second pulse within this many seconds hits a weakened plate
const PLASMA_CYCLE := 0.5      # PP-01 incident: a spent PL-MAG is not a dead gun - the swap waits this long after a shot
var _laser_hold := false      # a laser charged while the trigger was down: no shot until it is pulled again
## (0.72.3) LR-01 burst: one charge split into PULSES weaker pulses fired PULSE_GAP apart
const PULSE_GAP := 0.09
const PULSE_DMG := 0.26       # of a full shot, per pulse (5 x 0.26 = 1.3 if every pulse hits)
const PULSE_SPREAD := 1.5     # each pulse scatters more (and the kicks add up)
const PULSE_HEAT := 0.35      # emitter heat per pulse, of a full shot (a burst heats 1.75x)
const PULSE_KICK := 0.6
var _pulse_left := 0
var _pulse_t := 0.0
var _pulse_slot := ""
var _pulse_k := 1.0           # 1 = a normal shot; PULSE_DMG while a burst fires (read in _shoot)

## Fires the next pulse of a running LR-01 burst (the cell is spent only by the last one).
func _pulse_tick(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_pulse_tick(delta)
	PerfLog.took("voják._pulse_tick", _pt)

func _pl_pulse_tick(delta: float) -> void:
	if _pulse_left <= 0:
		return
	var w := item_in(_pulse_slot)
	if w.is_empty() or downed or dead or not w.get("pulse", false) or int(w.get("loaded", 0)) <= 0 or _mg_hot:
		_pulse_left = 0
		return
	_pulse_t -= delta
	if _pulse_t > 0.0:
		return
	_pulse_t = PULSE_GAP
	_pulse_left -= 1
	_fire_pulse(_pulse_slot, w, Game.ITEMS[w["id"]], _pulse_left == 0)

var pulses_fired := 0         # (autotest) LR-01 burst pulses so far

func _fire_pulse(slot: String, w: Dictionary, rule: Dictionary, last: bool) -> void:
	pulses_fired += 1
	_pulse_k = PULSE_DMG
	_shoot(slot, w, rule)
	_pulse_k = 1.0
	if not last:
		w["loaded"] = int(w["loaded"]) + 1      # only the last pulse empties the cell
		w.erase("drained")
		fire_cd = PULSE_GAP * float(_pulse_left + 1)
	else:
		fire_cd = float(rule["rate"])

func _laser_charge(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_laser_charge(delta)
	PerfLog.took("voják._laser_charge", _pt)

func _pl_laser_charge(delta: float) -> void:
	_since_shot += delta
	for s in ["rh", "lh"]:
		var w := gun_in(s)
		if w.is_empty():
			continue
		var r: Dictionary = Game.ITEMS[w["id"]]
		if not r.get("laser", false):
			continue
		var cap := Game.mag_size(w["id"], merc)
		# X-WEP-001: a one-shot cell starts charging at once; a pulse reserve (the minigun) after a pause
		if cap > 1 and _since_shot < 0.7:
			continue
		var c: float = float(w.get("charge", 0.0)) + float(r["recharge"]) * Game.part_mult(w["id"], "charge", merc) * delta
		while c >= 1.0 and int(w["loaded"]) < cap:
			w["loaded"] = int(w["loaded"]) + 1
			c -= 1.0
		w["charge"] = c if int(w["loaded"]) < cap else 0.0
		if int(w["loaded"]) >= cap and w.get("drained", false):
			w.erase("drained")
			_laser_hold = true      # (a new pull of the trigger is needed - the X-WEP-001 incident)
			Game.play_ui(self, "ping", -12 if cap > 1 else -20)

## What he carries (ids, with the armour): the host keeps track, for what comes home and what is lost.
func _kit_ids() -> Array:
	var ids := []
	for sl in inv:
		ids.append(inv[sl]["id"])
	if armor != "":
		ids.append(armor)
	return ids

## Of the kit, the pieces that come from his own locker (they go first, then the base's armory).
func _from_locker(ids: Array) -> Dictionary:
	var allot: Dictionary = Net.mission_params.get("allot", {})
	var lk: Dictionary = Game.merc.get("locker", {})
	var cnt := {}
	for i in ids:
		cnt[i] = int(cnt.get(i, 0)) + 1
	var out := {}
	for i in cnt:
		var over := maxi(0, int(cnt[i]) - int(allot.get(i, 0)))
		var mine := mini(over, int(lk.get(i, 0)))
		if mine > 0:
			out[i] = mine
	return out

var _kit_t := 3.0
func _kit_tick(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_kit_tick(delta)
	PerfLog.took("voják._kit_tick", _pt)

func _pl_kit_tick(delta: float) -> void:
	if not is_multiplayer_authority() or Net.mission_params.is_empty():
		return
	_kit_t -= delta
	if _kit_t > 0.0:
		return
	# (2026-11-27) twice a second, but sent only when it changed: a grenade thrown or a gun picked
	# up just before the take-off still counts (before: once in 3 s, the last change could be missed)
	_kit_t = 0.5
	var ids := _kit_ids()
	ids.sort()
	if ids == _kit_sent and _kit_resend > 0:
		_kit_resend -= 1
		return
	_kit_sent = ids
	_kit_resend = 10
	mission.report_kit_now.rpc_id(1, ids)      # (2026-11-26: the dead keep it too - a won mission takes it home)
var _kit_sent := []
var _kit_resend := 0

## Host: more of something was taken than the base has - it stays in the armory.
@rpc("any_peer", "call_local", "reliable")
func kit_strip(items: Dictionary) -> void:
	if not is_multiplayer_authority():
		return
	var l := []
	for it in items:
		for k in int(items[it]):
			for sl in inv.keys():
				if inv[sl]["id"] == it:
					inv.erase(sl)
					break
			if armor == it:
				armor = ""
		l.append("%s %dx" % [Game.ITEMS[it]["short"], int(items[it])])
	_update_held()
	mission.hud.message("Ve skladu nezbylo: %s (vzali to ostatní)." % ", ".join(l), 5.0)

@rpc("any_peer", "call_local", "reliable")
func hunted_note() -> void:
	if is_multiplayer_authority() and mission.hud:
		pass

## Host, at the end: what he lost out of his own locker.
@rpc("any_peer", "call_local", "reliable")
func locker_lost(items: Dictionary) -> void:
	if not is_multiplayer_authority():
		return
	var lk: Dictionary = Game.merc.get("locker", {})
	for it in items:
		lk[it] = maxi(0, int(lk.get(it, 0)) - int(items[it]))
		if int(lk[it]) <= 0:
			lk.erase(it)
	Game.merc["locker"] = lk
	Game.save_merc()
	Net.update_merc()      # (0.7x) the host's copy of this merc must not bring the used pieces back

var _click_lock := false
## The shield: carried low (out of the way), or held up to the face on the right button -
## then you look through its window, move very slowly and can still fire a pistol.
var shield_up := false

## The shield held up between us and @from (every machine: a plasma bolt bursts on its face).
func shield_covers(from: Vector3) -> bool:
	if not Game.is_shield(held_l) or not shield_up or dead or downed:
		return false
	var to: Vector3 = from - global_position
	to.y = 0
	return to.length() > 1.5 and (-global_transform.basis.z).dot(to.normalized()) > 0.35

## Where the raised shield's face is (out in front, at the chest).
func shield_face(_from: Vector3) -> Vector3:
	var fw: Vector3 = -global_transform.basis.z
	return global_position + Vector3(0, 1.3 if not crouching else 0.9, 0) + fw * 0.55
var _shield_k := 0.0
const FLOOR_PAUSE := 8.0
var _floored_t := -99.0
var _shield_knock := 0.0     # knocked aside by a blow: it cannot come back up for a moment
const SHIELD_HP := 420.0

## How much a shield takes before it falls apart (BSH-01 420, the alloy BSH-02 more).
static func shield_max(id: String) -> float:
	return float(Game.ITEMS.get(id, {}).get("hp", SHIELD_HP))
func _actions(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_actions(delta)
	PerfLog.took("voják._actions", _pt)

func _pl_actions(delta: float) -> void:
	radio_button = false
	_talk_tick(delta)
	var rh := item_in("rh")
	var lh := item_in("lh")
	var two := not rh.is_empty() and Game.two_handed(rh["id"])
	if (Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and Game.autotest() == "") or Time.get_ticks_msec() < mission.hud.fire_block_until:
		_click_lock = true      # just back from a menu / the window had no mouse: that click was not a shot
	elif _click_lock and not Input.is_action_pressed("fire") and not Input.is_action_pressed("aim"):
		_click_lock = false
	if not sprinting and not _click_lock and not radio_up and _radio_lower < 0.05:
		# one thing in the hands: left button uses it, right button aims
		_use_hand("rh", Input.is_action_pressed("fire"), Input.is_action_just_pressed("fire"), delta)
	if Input.is_action_just_pressed("reload"):
		var g := gun_in("rh")
		# (0.68+) the show-off twirl of a full revolver is gone (Ari: it kept misbehaving)
		if not g.is_empty():
			_reload(g, Game.ITEMS[g["id"]])
		elif item_in("rh").get("id", "") == "energo_nuz":
			_edge_switch(item_in("rh"))
	if Input.is_action_just_pressed("swap") and busy <= 0 and not mission.hud.inventory_open:
		_q_swap(two)
	_radio_tick(delta)
	if Input.is_action_just_pressed("drop") and not mission.hud.inventory_open:
		drop_slot("lh" if inv.has("lh") and not inv.has("rh") else "rh")
	_emote_input(delta)
	if Input.is_action_just_pressed("primary") and busy <= 0:
		_weapon_key("back")
	if Input.is_action_just_pressed("secondary") and busy <= 0:
		_weapon_key("side")
	for i in 4:
		if Input.is_action_just_pressed("belt%d" % (i + 1)):
			_belt_key(i)
	if Input.is_action_just_pressed("grenade"):
		_throw_belt_grenade()
	if Input.is_action_just_pressed("smoke"):
		_throw("smoke_grenade")
	if Input.is_action_just_pressed("mine"):
		_throw("mine")
	if Input.is_action_just_pressed("flare"):
		_throw("flare")
	if Input.is_action_just_pressed("sentry") and busy <= 0:
		_place_sentry()
	if Input.is_action_just_pressed("melee"):
		_quick_melee()
	if Input.is_action_just_pressed("heal"):
		_medkit()
		_hold_heal("heal")
	if Input.is_action_just_pressed("use"):
		_use_t = 0.8
		var tm: Dictionary = mission.terminal_near(global_position) if mission.home() else {}
		if not tm.is_empty():
			mission.use_terminal(tm)
		elif _use_teammate() or _use_civilian():
			pass
		elif mission.sentry_near(global_position) and busy <= 0:
			_use_sentry(mission.sentry_near(global_position))
		elif mission.door_near(global_position) >= 0 and _door_first():
			mission.use_door.rpc_id(1, mission.door_near(global_position), global_position)
		else:
			_pick_up()

## E at a door with something lying by it: the door, unless the thing is nearer (0.60: a weapon
## dropped in the doorway kept the door from shutting).
func _door_first() -> bool:
	var pk: Dictionary = mission.nearest_pickup(global_position)
	if pk.is_empty():
		return true
	var d: Dictionary = mission.doors[mission.door_near(global_position)]
	var dd: float = (d["c"] as Vector3).distance_to(Vector3(global_position.x, (d["c"] as Vector3).y, global_position.z))
	return dd < (mission.pickups[pk["pid"]]["node"] as Node3D).global_position.distance_to(global_position)

## What a hand does with its item when its button is pressed.
func _use_hand(slot: String, pressed: bool, just: bool, delta: float) -> void:
	var it := item_in(slot)
	if it.is_empty():
		return
	var rule: Dictionary = Game.ITEMS[it["id"]]
	match rule["type"]:
		"sentry":
			if just and busy <= 0:
				_place_sentry()
		"weapon":
			# a pull counts from the moment it is made, even while the rotor still spins up
			if just:
				_pulled = true
			if not pressed:
				_pulled = false
				_burst_n = 0      # (before the spin-up check: a release while the rotor runs down ends the burst too)
			var fresh := just or (_pulled and rule.has("spinup"))
			if rule.has("spinup"):
				if pressed:
					if spin <= 0.05 and not _mg_firing:
						_mg_spinup.rpc()
					spin = min(1.0, spin + delta / (float(rule["spinup"]) * Game.part_mult(it["id"], "spin", merc)) + delta * 0.8)
				if spin < 1.0:
					return
			var trigger := pressed if (rule["auto"] and not (semi and rule.get("modes", false))) else fresh
			if rule.has("bursts"):
				var lim: int = int((rule["bursts"] as Array)[int(it.get("burst", 0)) % (rule["bursts"] as Array).size()])
				if lim > 0 and _burst_n >= lim:
					trigger = false      # the burst is done: a new pull for the next one
			if trigger and fire_cd <= 0 and rule.has("heat") and _mg_hot:
				if rule.has("bursts"):
					spin = 0.0      # X-WEP-012: the control stops the rotor at once - it must spin up again
				if fresh:
					Game.play_at(self, "empty", global_position, -6)      # the barrels are too hot: nothing
					_pulled = false
			elif trigger and fire_cd <= 0:
				if it.get("drained", false):
					# a laser shot dry must charge all the way before it fires again
					if fresh:
						_pulled = false
						Game.play_at(self, "empty", global_position, -6)
						if Game.mag_size(it["id"], merc) > 1:
							mission.hud.message("Laser je vybitý - nabíjí se doplna (%d/%d)" % [int(it.get("loaded", 0)), Game.mag_size(it["id"], merc)], 1.5)
				elif rule.get("laser", false) and _laser_hold and not fresh:
					pass      # charged while the trigger was held: it waits for a new pull
				elif int(it.get("loaded", 0)) > 0 and it.get("pulse", false) and rule.has("pulses"):
					if _pulse_left <= 0:
						_pulse_slot = slot
						_pulse_left = int(rule["pulses"]) - 1
						_pulse_t = PULSE_GAP
						_fire_pulse(slot, it, rule, _pulse_left == 0)
					_pulled = false
				elif int(it.get("loaded", 0)) > 0 or _belt_feed(it):
					_shoot(slot, it, rule)
					_burst_n += 1
					_pulled = false
				elif fresh:
					_pulled = false
					Game.play_at(self, "empty", global_position, -6)
					mission.hud.message("Bedna je prázdná - došly kontejnery MG." if _belt_gun(it) else "Prázdná zbraň - R přebije", 1.5)
		"melee":
			if just and fire_cd <= 0:
				_melee(slot, rule)
		"grenade", "flare":
			if just:
				_throw(it["id"], slot)
		"medkit":
			if just:
				_medkit()
				_hold_heal("fire")
		"radio":
			# hold the button of the hand with the radio = talk on the radio
			if pressed:
				radio_button = true

# ---- shooting ---------------------------------------------------------------------------
## A one-handed gun in the right hand and nothing in the left: held in both hands, aimed like a rifle.
func pistol_grip() -> bool:
	var r := item_in("rh")
	return not r.is_empty() and not inv.has("lh") and Game.ITEMS[r["id"]]["type"] == "weapon" and not Game.two_handed(r["id"])

# ---- (0.57) looking through the sight of a gun: the eye on its line, a scope magnifies ---------
var _sight_on := false
const SIGHT_SNAP := 0.02     # how close to the eye the sight must come for the eye to be behind it
var _scope_vp: SubViewport
var _scope_cam: Camera3D
var scope_r := 0.0           # the eyepiece's radius on the screen (HUD pixels)
var _scope_canvas: Control

## The scope's picture cut to the round eyepiece in the middle of the screen.
func _draw_scope() -> void:
	var tex := scope_texture()
	if tex == null or scope_r < 4.0:
		return
	var mid := _scope_canvas.size * 0.5
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	for i in 40:
		var a := TAU * i / 40.0
		var d := Vector2(cos(a), sin(a))
		pts.append(mid + d * scope_r)
		uvs.append(Vector2(0.5, 0.5) + d * 0.5)
	_scope_canvas.draw_polygon(pts, PackedColorArray([Color(1, 1, 1)]), uvs, tex)

## Where the gun's holder goes for the eye to look along the mounted sight: {"pos", "rot"}, or {}
## when the gun has no sight line (then the old way: pulled up in front of the face).
func _sight_line() -> Dictionary:
	var rid: String = item_in("rh").get("id", "")
	var sg := Game.sight_of(rid, merc)
	var wm: Node3D = gun.get_node_or_null("Weapon") if gun else null
	if sg.is_empty() or wm == null:
		return {}
	var p: Vector3 = wm.transform * (sg["at"] as Vector3)
	var d: Vector3 = wm.transform.basis * Vector3(0, 0, -1)
	var u: Vector3 = wm.transform.basis * Vector3(0, 1, 0)
	var b := Basis.looking_at(d, u).inverse()
	return {"pos": -(b * p) + Vector3(0, 0, -float(sg["relief"])), "rot": b.get_euler(), "sight": sg}

## The gun in the hands is aimed along a sight line (its picture waits until it is at the eye).
func has_sight_line() -> bool:
	var rid: String = item_in("rh").get("id", "")
	return (Game.two_handed(rid) or pistol_grip()) and not Game.sight_of(rid, merc).is_empty()

## "dot" (a red dot in the window), "scope" (the magnified picture in the eyepiece), "iron" or "" - what
## the eye sees through the sight right now.
func sight_mode() -> String:
	if not _sight_on or not aiming or dead:
		return ""
	return String(Game.sight_of(item_in("rh").get("id", ""), merc).get("kind", ""))

## The scope's picture (only while looking through one).
func scope_texture() -> Texture2D:
	return _scope_vp.get_texture() if _scope_vp and sight_mode() == "scope" else null

## Keeps the scope's own camera in the eyepiece: it looks where the eye looks, as many times
## closer as the scope magnifies (the eyepiece covers scope_r pixels of the screen).
func _scope_tick(sl: Dictionary) -> void:
	var on := _sight_on and not sl.is_empty() and String(sl["sight"].get("kind", "")) == "scope"
	if not on:
		if _scope_vp and scope_r > 0.0:
			_scope_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
			_scope_canvas.queue_redraw()
		scope_r = 0.0
		_scope_lens_tick(false)
		return
	_scope_lens_tick(true)
	var sg: Dictionary = sl["sight"]
	_scope_make()
	_scope_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_scope_canvas.queue_redraw()
	_scope_cam.global_transform = cam.global_transform
	# the eyepiece's size on the screen from where it sits when the gun is settled at the eye
	# (relief in front of it), not from the gun itself - the recoil would make it pump
	var h := get_viewport().get_visible_rect().size.y
	scope_r = float(sg["r"]) / float(sg["relief"]) / tan(deg_to_rad(cam.fov) * 0.5) * h * 0.5
	var t := (scope_r / (h * 0.5)) * tan(deg_to_rad(cam.fov) * 0.5) / float(sg["zoom"])
	_scope_cam.fov = rad_to_deg(2.0 * atan(t))

## The scope's own camera and picture (made once).
func _scope_make() -> void:
	if _scope_vp == null:
		_scope_vp = SubViewport.new()
		_scope_vp.size = Vector2i(384, 384)
		_scope_vp.msaa_3d = Viewport.MSAA_2X
		add_child(_scope_vp)
		_scope_cam = Camera3D.new()
		_scope_cam.cull_mask = 0xFFFFF & ~FP_LAYER & ~SHIELD_LAYER
		_scope_cam.near = 0.1
		_scope_cam.far = cam.far
		_scope_vp.add_child(_scope_cam)
		_scope_cam.current = true
		# the picture goes under the night-vision and screen filters (they work in the scope too);
		# the HUD draws the rim and the crosshairs over it
		var cl := CanvasLayer.new()
		cl.layer = 0
		add_child(cl)
		_scope_canvas = Control.new()
		_scope_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
		_scope_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cl.add_child(_scope_canvas)
		_scope_canvas.draw.connect(_draw_scope)

## (2026-11-26, Ari: "puška, optika, pořád ten černý bordel") The eyepiece of a scope in the hands
## shows the scope's picture (shaders/scope_lens.gdshader) - at the hip, coming up to the eye and
## at the eye - instead of the black back of the eyepiece. Set on the gun's eye-lens glass ("...Glass")
## whenever the gun in the hand has a scope.
var _lens_mat: ShaderMaterial
var _lens_sg := {}
func _scope_lens_setup() -> void:
	_lens_sg = {}
	if gun == null or not is_multiplayer_authority():
		return
	var rid: String = item_in("rh").get("id", "")
	var sg := Game.sight_of(rid, merc)
	var wm: Node3D = gun.get_node_or_null("Weapon")
	if String(sg.get("kind", "")) != "scope" or wm == null:
		return
	if _lens_mat == null:
		_lens_mat = ShaderMaterial.new()
		_lens_mat.shader = load("res://shaders/scope_lens.gdshader")
	# a disc of the eyepiece's size LENS_BACK behind the eye lens (on the back face of the
	# eyecup / the closed back of the tube, which was the black disc)
	var q := QuadMesh.new()
	q.size = Vector2.ONE * float(sg["r"]) * 2.0
	var mi := MeshInstance3D.new()
	mi.name = "ScopeLens"
	mi.mesh = q
	mi.material_override = _lens_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.layers = FP_LAYER
	mi.position = (sg["at"] as Vector3) + Vector3(0, 0, LENS_BACK)
	_lens_mat.set_shader_parameter("z_clip", Z_CLIP if zclip_on() else 1.0)
	wm.add_child(mi)
	_lens_sg = sg
const LENS_BACK := 0.005

## The eyepiece shows the scope's picture now (tests).
func scope_lens_on() -> bool:
	return not _lens_sg.is_empty() and _lens_mat != null and float(_lens_mat.get_shader_parameter("live")) > 0.5

## Each frame: where the eyepiece is, and the scope's camera looking along the scope (when the eye
## is not settled behind it - then _scope_tick puts it where the eye looks, as before).
func _scope_lens_tick(eye_on: bool) -> void:
	if _lens_sg.is_empty() or _lens_mat == null:
		return
	var wm: Node3D = gun.get_node_or_null("Weapon") if gun else null
	if wm == null or not wm.is_visible_in_tree():
		_lens_mat.set_shader_parameter("live", 0.0)
		return
	var gx := wm.global_transform
	var ec: Vector3 = gx * (_lens_sg["at"] as Vector3)
	var f: Vector3 = (gx.basis * Vector3(0, 0, -1)).normalized()
	var u: Vector3 = (gx.basis * Vector3(0, 1, 0)).normalized()
	var r: Vector3 = f.cross(u).normalized()
	u = r.cross(f).normalized()
	_lens_mat.set_shader_parameter("eye_c", ec)
	_lens_mat.set_shader_parameter("fwd", f)
	_lens_mat.set_shader_parameter("t1", r)
	_lens_mat.set_shader_parameter("t2", u)
	_lens_mat.set_shader_parameter("relief", float(_lens_sg["relief"]))
	# drawn only while the eyepiece is on the screen
	var seen := cam != null and cam.is_position_in_frustum(ec)
	if not seen and not eye_on:
		if _scope_vp:
			_scope_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_lens_mat.set_shader_parameter("live", 0.0)
		return
	_scope_make()
	_lens_mat.set_shader_parameter("pic", _scope_vp.get_texture())
	_lens_mat.set_shader_parameter("live", 1.0)
	_scope_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if not eye_on:
		_scope_cam.global_transform = Transform3D(Basis.looking_at(f, u), ec)
		var t := float(_lens_sg["r"]) / float(_lens_sg["relief"]) / float(_lens_sg["zoom"])
		_scope_cam.fov = rad_to_deg(2.0 * atan(t))

## Looking through a rifle scope right now (zoomed in).
func scoped() -> bool:
	return aiming and cam != null and Game.ITEMS.get(item_in("rh").get("id", ""), {}).get("scope", false) and cam.fov < Game.fov * 0.4

func current_spread() -> float:
	var wp := gun_in("rh")
	if wp.is_empty():
		wp = gun_in("lh")
	if wp.is_empty():
		return 3.0
	var rule: Dictionary = Game.ITEMS[wp["id"]]
	var s: float = rule["spread"] * (1.7 - float(merc.get("accuracy", 50)) / 100.0) * (2.2 if Game.alien_unknown(wp["id"]) else 1.0)
	if prone: s *= 0.4
	elif crouching: s *= 0.6
	if aiming: s *= 0.5
	elif rule.has("hip"): s *= float(rule["hip"])      # a scoped rifle from the hip goes anywhere
	# (2026-11-29) the parts (laser, optic, bipod standing still, rangefinder, red dot, focuser) - Game.mod_spread
	s *= Game.mod_spread(wp["id"], merc, aiming, bracing, Vector2(velocity.x, velocity.z).length() < 0.3)
	if semi and rule.get("modes", false): s *= 0.75       # single shots: steadier than a burst
	if rule.has("heat"): s *= 1.0 + mg_heat * 0.5       # hot barrels throw the rounds wider
	if bracing: s *= 0.55
	if Vector2(velocity.x, velocity.z).length() > 0.5: s *= 1.8
	if not gun_in("rh").is_empty() and not gun_in("lh").is_empty(): s *= 1.35    # two guns at once
	if Game.has_talent(merc, "strelec"): s *= 0.75
	s *= 1.0 + stress / 120.0 + breath * 0.6
	return s + spread_bloom

func _muzzle(slot: String, rule: Dictionary) -> Vector3:
	var holder: Node3D = gun if slot == "rh" else gun_l
	if holder == null:
		return cam.global_position
	# (0.57, Ari) the shot leaves the end of the barrel as you see it (with a suppressor or a
	# lens on it too, and wherever the Dílna has turned the gun) - before, it was a point ahead
	# of the hand along the view, which after a tweak hung above the barrel
	var wm := holder.get_node_or_null("Weapon") as Node3D
	if wm and wm.is_visible_in_tree():
		var tip: Variant = _barrel_tip(wm)
		if tip != null:
			return wm.global_transform * (tip as Vector3)
	var b := cam.global_transform.basis
	return holder.global_position + (-b.z) * float(rule.get("muzzle", 0.3)) + b.y * 0.035

## The middle of the barrel's mouth in the gun model's own space: the frontmost slice of its
## meshes (a bayonet left out), worked out once per dressed model.
func _barrel_tip(wm: Node3D) -> Variant:
	if wm.has_meta("tip"):
		return wm.get_meta("tip")
	var inv := wm.global_transform.affine_inverse()
	var pts := PackedVector3Array()
	var list: Array = [wm]
	while not list.is_empty():
		var c: Node = list.pop_back()
		if String(c.name).begins_with("Part_bajonet"):
			continue
		list.append_array(c.get_children())
		if c is MeshInstance3D and (c as MeshInstance3D).mesh and (c as MeshInstance3D).visible:
			var mi := c as MeshInstance3D
			var xf := inv * mi.global_transform
			for si in mi.mesh.get_surface_count():
				var arr := mi.mesh.surface_get_arrays(si)
				for v in (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array):
					pts.append(xf * v)
	var tip: Variant = null
	if not pts.is_empty():
		var zmin := INF
		for v in pts:
			zmin = minf(zmin, v.z)
		var sum := Vector3.ZERO
		var n := 0
		for v in pts:
			if v.z < zmin + 0.012:
				sum += v
				n += 1
		tip = sum / n
	wm.set_meta("tip", tip)
	return tip

## The shotgun's tube: what is loaded, in order (the last one in is the next one out).
func _tube(wp: Dictionary) -> Array:
	var t: Array = wp.get("tube", [])
	var n := int(wp.get("loaded", 0))
	var base := String(Game.ITEMS[wp["id"]].get("ammo", ""))
	while t.size() < n:
		t.push_front(base)
	while t.size() > n:
		t.pop_front()
	wp["tube"] = t
	return t

func _shoot(slot: String, wp: Dictionary, rule: Dictionary) -> void:
	var _pt := PerfLog.t0()
	_pl_shoot(slot, wp, rule)
	PerfLog.took("výstřel", _pt)

const WRECK_CANNON := ["autocannon", "plasma_cannon", "laser_cannon"]     # (27. 11.) tyhle přepůlí kmen

func _pl_shoot(slot: String, wp: Dictionary, rule: Dictionary) -> void:
	var shell := ""
	if rule.has("ammo_alt"):
		var tb := _tube(wp)
		shell = String(tb.pop_back()) if not tb.is_empty() else ""
	wp["loaded"] = int(wp["loaded"]) - 1
	if int(wp["loaded"]) <= 0:
		_belt_feed(wp)      # the belt runs on from the next container in the can
	_laser_hold = false
	if rule.get("laser", false) and int(wp["loaded"]) <= 0:
		wp["drained"] = true
	_since_shot = 0.0
	fire_cd = rule["rate"] / (2.0 if slot == "lh" and not gun_in("rh").is_empty() else 1.0)
	_vm_kick = 1.0
	kick_mult = float(rule.get("kick", 1.0)) * (PULSE_KICK if _pulse_k < 1.0 else 1.0)
	var spread := deg_to_rad(current_spread()) * (PULSE_SPREAD if _pulse_k < 1.0 else 1.0)
	kick_mult *= Game.mod_kick(wp["id"], merc)
	spread_bloom = min(5.0, spread_bloom + 0.7 * float(rule.get("kick", 1.0)) * (PULSE_KICK if _pulse_k < 1.0 else 1.0) * Game.mod_bloom(wp["id"], merc))
	if rule.has("heat"):
		mg_heat += float(rule["heat"]) * (PULSE_HEAT if _pulse_k < 1.0 else 1.0) * Game.mod_heat(wp["id"], merc)
		if mg_heat >= 1.0 and not _mg_hot:
			_mg_hot = true
			Game.play_cut(self, String(VENT_SOUND[0]), global_position + Vector3.UP, float(VENT_SOUND[1]) - 4.0, float(VENT_SOUND[2]), float(VENT_SOUND[3]))      # (not the lizard's "hiss")
			mission.hud.message("Emitor přehřátý." if rule.get("laser", false) else ("Plazmová komora přehřátá - regulace blokuje výstřel." if String(wp["id"]).begins_with("plasma_") else "Hlavně přehřáté."), 1.5)
			say("overheat", 0.5)
	pitch += (0.012 + randf() * 0.01) * kick_mult * (0.5 if prone else 1.0)
	var from := cam.global_position
	var basis_ := cam.global_transform.basis
	var muzzle := _muzzle(slot, rule)
	var quiet := Game.has_mod(wp["id"], "tlumic", merc)
	mission.noise(global_position, float(rule["noise"]) * Game.mod_noise(wp["id"], merc))
	if rule.get("projectile", false):
		var rs := spread      # (the targeting computer is in Game.mod_spread)
		var d := (-basis_.z).rotated(basis_.x, randf_range(-rs, rs) * 0.3).rotated(basis_.y, randf_range(-rs, rs) * 0.3).normalized()
		mission.fire_rocket.rpc(muzzle, d, name, shell if shell != "" else String(rule.get("rocket_kind", rule["ammo"])))
		Game.play_at(mission, rule["sound"], muzzle, 2)
		return
	if wp["id"] in ["rifle", "pistol", "sniper", "autocannon", "minigun"]:
		_casing_n += 1
		if not rule.get("auto", false) or _casing_n % 3 == 0:
			var cpos := global_position + global_transform.basis.x * 0.4
			get_tree().create_timer(randf_range(0.35, 0.6)).timeout.connect(func(): if is_instance_valid(self): Game.play_at(mission, "casing", cpos, -16))
	var tracers := []
	var pellets := int(rule.get("pellets", 1))
	var base_dmg := float(rule.get("damage", 0)) * Game.part_mult(wp["id"], "dmg", merc) * _pulse_k
	if shell == "slugs":
		pellets = 1            # one heavy lead slug: goes where you aim, and deep
		base_dmg = 95.0
		spread *= 0.4
	elif shell == "beanbag":
		pellets = 1            # a bag of shot: it knocks the wind out, it does not kill (usually)
		base_dmg = 0.0
		spread *= 0.6
	# shotgun: the mercenary's aim wanders a little, the pellets spread in a fixed cone around it
	var aim_dir := -basis_.z
	var cone := spread
	if pellets > 1:
		var aim_err := spread * 0.3
		aim_dir = aim_dir.rotated(basis_.x, randf_range(-aim_err, aim_err)).rotated(basis_.y, randf_range(-aim_err, aim_err))
		cone = deg_to_rad(float(rule.get("choke", 3.0)))
	for i in pellets:
		var a1 := randf() * TAU
		var r1 := sqrt(randf()) * cone
		var dir := aim_dir.rotated(basis_.x, sin(a1) * r1).rotated(basis_.y, cos(a1) * r1).normalized() if pellets > 1 \
			else aim_dir.rotated(basis_.x, randf_range(-spread, spread)).rotated(basis_.y, randf_range(-spread, spread)).normalized()
		# friendly fire (host's setting): your bullets do not know who is who
		var q := PhysicsRayQueryParameters3D.create(from, from + dir * 120.0, ((Game.WORLD | Game.GLASS | 4 | 2 | 8) if (Net.friendly_fire or Game.veteran()) else (Game.WORLD | Game.GLASS | 4)) | (8 if mission.mtype() == "quarantine" else 0))   # (Karanténa: people can be shot)
		q.exclude = [get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(q)
		var to := from + dir * 120.0
		if hit:
			to = hit.position
			var c: Object = hit.collider
			if c and c.has_method("is_alien"):
				var dmg: float = base_dmg * randf_range(0.6, 1.4) * (0.45 if Game.alien_unknown(wp["id"]) else 1.0)
				if rule.get("laser", false):
					# X-WEP-001/003: smoke and dust scatter the beam; a small emitter loses power further out
					if mission.smoke_blocks(from, to):
						dmg *= 0.5
					if rule.has("falloff"):
						var fo: Array = rule["falloff"]
						dmg *= lerpf(1.0, 0.6, clampf((from.distance_to(to) - float(fo[0])) / (float(fo[1]) - float(fo[0])), 0.0, 1.0))
				if shell == "beanbag":
					mission.hud.hitmarker()
					_melee_alien.rpc_id(1, c.name, 4.0, randf_range(12.0, 34.0))
					tracers.append(to)
					continue
				var weak: bool = c.has_method("weak_spot") and c.weak_spot(hit.position)
				if weak:
					dmg *= 1.5           # a weak point: the Levit's organ, a grey's neck, the Kolos's joints... (0.57)
				mission.hud.hitmarker()
				_hit_alien.rpc_id(1, c.name, dmg, "plasma" if String(wp["id"]).begins_with("plasma_") or rule.get("alien", false) else ("laser" if Game.ITEMS[wp["id"]].get("laser", false) else ("slug" if shell == "slugs" or rule.get("ap", false) else "bullet")), weak, hit.position, quiet)
				if rule.get("lc", false):
					# LC-01 (the test-chamber incident): what the pulse burns off flies - hot shards round the hit
					for x in mission.aliens():
						if x != c and not x.dead and x.global_position.distance_to(to) < 2.4:
							_hit_alien.rpc_id(1, x.name, dmg * 0.22, "laser", false, x.global_position + Vector3(0, 0.9, 0))
				if rule.get("pc", false):
					# PC-01 (X-WEP-011 incident): the second pulse into the same weakened plate tears it apart;
					# and what the pulse burns off flies round the hit
					var now := Time.get_ticks_msec() / 1000.0
					if c.has_meta("pc_t") and now - float(c.get_meta("pc_t")) < PC_FOLLOW:
						_hit_alien.rpc_id(1, c.name, dmg * 0.4, "plasma", false, hit.position)
					c.set_meta("pc_t", now)
					for x in mission.aliens():
						if x != c and not x.dead and x.global_position.distance_to(to) < 1.8:
							_hit_alien.rpc_id(1, x.name, dmg * 0.15, "plasma", false, x.global_position + Vector3(0, 0.9, 0))
				if rule.get("incendiary", false):
					_incendiary.rpc_id(1, c.name, hit.position)
			elif c and c.has_method("is_player") and not c.dead:
				c.hurt.rpc_id(c.get_multiplayer_authority(), maxf(base_dmg, 6.0) * randf_range(0.5, 1.0), global_position)
				c.shot_by.rpc_id(c.get_multiplayer_authority(), display_name)
				mission.hud.message("Zasáhl jsi spoluhráče %s!" % c.display_name, 2.0)
			elif c and c.has_method("is_civilian") and not c.dead:
				mission.shoot_civ.rpc_id(1, c.name)
			elif c and c.has_meta("wreck") and mission.wreck:
				# (27. 11.) strom / auto: kanón kácí, laser a plazma pálí, kulky auto jen prostřílí
				var wid := String(wp["id"])
				var laser_: bool = Game.ITEMS[wid].get("laser", false)
				var plasma_: bool = wid.begins_with("plasma_") or rule.get("alien", false)
				var wk := "cannon" if wid in WRECK_CANNON else ("laser" if laser_ else ("plasma" if plasma_ else "bullet"))
				mission.wreck.hit_rpc.rpc_id(1, int(c.get_meta("wreck")), base_dmg, wk, laser_ or plasma_ or rule.get("incendiary", false), global_position)
			elif c and c.has_meta("break"):
				var bkind := "explosion" if rule.get("incendiary", false) else ("plasma" if String(wp["id"]).begins_with("plasma_") or Game.ITEMS[wp["id"]].get("laser", false) else "bullet")
				mission.hit_breakable.rpc_id(1, int(c.get_meta("break")), base_dmg, bkind)
				if bkind == "bullet" and String(c.get_meta("break_kind", "")) == "metal":
					_glance(hit.position, hit.normal)
			if rule.get("incendiary", false) and not (c and (c.has_method("is_alien") or c.has_method("is_player"))):
				_incendiary.rpc_id(1, "", hit.position)
			if rule.has("splash"):
				mission.explode.rpc_id(1, to, float(rule["splash"]), float(rule["damage"]) * 0.6, name, false)
		if mission.get("wreck"):
			# (10. 12.) horká střela skrz keř: žár / rána hostiteli (průstřely si kreslí každý sám z _shot_fx)
			var bwid := String(wp["id"])
			var b_laser: bool = Game.ITEMS[bwid].get("laser", false)
			var b_plasma: bool = bwid.begins_with("plasma_") or rule.get("alien", false)
			mission.wreck.bush_hot(from, to, base_dmg, "cannon" if bwid in WRECK_CANNON else ("laser" if b_laser else ("plasma" if b_plasma else "bullet")),
				b_laser or b_plasma or rule.get("incendiary", false))
		if i < 4:
			tracers.append(to)
	for to in tracers:
		_shot_fx.rpc(muzzle, to, (QUIET_MARK if quiet else "") + (String(rule["sound"]) if to == tracers[0] else ""))

## Knife and baton. The knife from behind is deadly, the baton knocks out
## (a living alien is worth more).
func _melee(slot: String, rule: Dictionary) -> void:
	fire_cd = rule["rate"] * (0.8 if rule.get("blunt", false) and Game.has_mod("stun_baton", "lehky", merc) else 1.0)
	if rule.get("sabre", false):
		fire_cd *= Game.part_mult("savle", "rate", merc)      # (2026-11-27) Vyvážená čepel
	if Game.has_talent(merc, "rvac"): fire_cd /= 1.5      # (0.62) talent Rváč: a quicker blow
	_swing = 1.0
	_sw_last = -1.0
	_swing_left = slot == "lh"
	if not _swing_left and not rule.get("bayonet", false) and _vr_strike(rule):
		return
	var blunt: bool = rule.get("blunt", false) or rule.get("sabre", false)
	if blunt:
		# overhead, right-to-left, left-to-right - never the same twice in a row (the sabre cuts the same)
		var k := randi_range(1, 3)
		if k == _swing_kind:
			k = k % 3 + 1
		_swing_kind = k
		_swing_speed = 1.0 / max(0.35, float(rule["rate"]) * 0.75)
		Game.play_at(self, "swish", global_position + Vector3.UP, -8)
		# the blow lands when the club comes down
		get_tree().create_timer(0.14 / (_swing_speed / 2.2)).timeout.connect(func(): if is_instance_valid(self) and not dead: _melee_hit(rule))
		return
	if rule.get("bayonet", false):
		# (0.57) bayonet: the gun drawn back a little, then a long lunge straight ahead
		_swing_kind = 6
		_swing_speed = 2.4
		Game.play_at(self, "swish", global_position + Vector3.UP, -10)
		get_tree().create_timer(0.17).timeout.connect(func(): if is_instance_valid(self) and not dead: _melee_hit(rule))
		return
	# knife: a thrust, an overhead stab, a slash across - never the same twice in a row
	var kk: int = [0, 4, 5][randi() % 3]
	if kk == _swing_kind:
		kk = {0: 4, 4: 5, 5: 0}[kk]
	_swing_kind = kk
	_swing_speed = 3.5 if kk == 0 else 2.6
	Game.play_at(self, "swish", global_position + Vector3.UP, -12)
	if kk == 0:
		_melee_hit(rule)
	else:
		get_tree().create_timer(0.16).timeout.connect(func(): if is_instance_valid(self) and not dead: _melee_hit(rule))

## 0.62 (Ari): a blow recorded in the VR recorder (fp_strike_<item>). A gun's clip is one butt
## stroke; a blade's or a baton's holds several blows one after another (each a swing of its own,
## never the same twice in a row). The blow takes about Ari's own time, within the weapon's pace,
## and lands where the clip reaches out the furthest.
func _vr_strike(rule: Dictionary) -> bool:
	var rid: String = _strike_item()
	var clip := _strike_clip(rid)
	if clip.get("zdroj", "") != "vr":
		return false
	var melee: bool = Game.ITEMS.get(rid, {}).get("type", "") == "melee"
	var info := _strike_info(clip, melee)
	var segs: Array = info["segs"]
	if segs.is_empty():
		return false
	var i := randi() % segs.size()
	if segs.size() > 1 and i == _strike_last:
		i = (i + 1) % segs.size()
	_strike_last = i
	_strike_seg = segs[i]
	var span: float = _strike_seg.y - _strike_seg.x
	if melee:
		span *= 0.8        # (a blade's or a baton's blow is a quick one)
	var pace: float = maxf(float(rule.get("rate", 0.9)), 0.45)
	var dur: float = clampf(span / STRIKE_FASTER, 0.3, pace * (1.15 if melee else 1.0))
	_swing_kind = 7
	_swing_speed = 1.0 / dur
	Game.play_at(self, "swish", global_position + Vector3.UP, -10)
	var at: float = clampf((_strike_seg.z - _strike_seg.x) / maxf(span, 0.01), 0.25, 0.75) * dur
	get_tree().create_timer(at).timeout.connect(func(): if is_instance_valid(self) and not dead: _melee_hit(rule))
	return true

## What the right hand strikes with: the gun in it, or the blade just drawn from the belt.
func _strike_item() -> String:
	return _quick_id if _quick_id != "" else String(item_in("rh").get("id", ""))

## (Ari) both knives cut the same way: the energy knife takes the knife's blow.
const STRIKE_LIKE := {"energo_nuz": "knife"}
## (0.80) ...and until the sabre has its own VR blow (fp_strike_savle), it swings the baton's.
const STRIKE_ELSE := {"savle": "stun_baton"}
func _strike_clip(rid: String) -> Dictionary:
	var c := _fp_find("strike", String(STRIKE_LIKE.get(rid, rid)))
	if c.get("zdroj", "") != "vr":
		c = _fp_find("strike", rid)
	if c.get("zdroj", "") != "vr" and STRIKE_ELSE.has(rid):
		c = _fp_find("strike", String(STRIKE_ELSE[rid]))
	return c

const STRIKE_FASTER := 1.25     # (Ari's moves played a little faster than in the headset)
const STRIKE_PUSH := Vector3(0.0, 0.04, -0.24)   # (a butt stroke reaches out from the body this much more)
const STRIKE_NEAR := 0.35       # (how much of a draw back towards the eye stays)
static var _strike_cache := {}
## Where the blows are in a VR strike clip: segments [start, end, hit] in seconds (x, y, z), and
## how far the clip reaches out (for the push of the butt strokes). The "reach" of a moment is how
## far the gun is from its rest (metres, plus a little for the turn).
static func _strike_info(clip: Dictionary, many := false) -> Dictionary:
	var key := "%s|%s|%d|%s" % [clip.get("nazev", ""), clip.get("delka", 0.0), AnimClips.track(clip, "zbran").size(), many]
	if _strike_cache.has(key):
		return _strike_cache[key]
	var dl: float = float(clip.get("delka", 1.0))
	var n := maxi(2, int(dl * 60.0))
	var d := PackedFloat32Array()
	var sp := PackedFloat32Array()     # how fast the gun moves (the blow lands where it is fastest)
	var prev := Transform3D()
	for k in n + 1:
		var g := AnimClips.xform(clip, "zbran", dl * k / n)
		d.append(_strike_reach(g))
		sp.append(0.0 if k == 0 else (g.origin.distance_to(prev.origin) + 0.3 * (prev.basis.get_rotation_quaternion().angle_to(g.basis.get_rotation_quaternion()))) * n / dl)
		prev = g
	var peak := 0.001
	for v in d:
		peak = maxf(peak, v)
	# the still start and end (before the hand moves, after it is back) are cut off
	var a := 0
	while a < n and d[a] < peak * 0.08:
		a += 1
	var b := n
	while b > a and d[b] < peak * 0.08:
		b -= 1
	a = maxi(0, a - 3)
	b = mini(n, b + 3)
	var cuts: Array = [a]
	# blades and batons: a new blow starts where the hand comes back closest to rest between two
	# reaches (a clear dip, at least 0.3 s from the last cut)
	if many:
		var w := 6
		for k in range(a + w, b - w):
			var lo := true
			for j in range(k - w, k + w + 1):
				if d[j] < d[k]:
					lo = false
					break
			if not lo:
				continue
			var left := 0.0
			var right := 0.0
			for j in range(cuts[-1], k):
				left = maxf(left, d[j])
			for j in range(k, b):
				right = maxf(right, d[j])
			if d[k] < 0.7 * minf(left, right) and (k - int(cuts[-1])) > int(0.3 * n / dl) and (b - k) > int(0.3 * n / dl):
				cuts.append(k)
	cuts.append(b)
	if many:
		# (Ari) of the blows swung one after another only one: the hardest one from above down
		var ov := _strike_overhead(clip, a, b, n, dl)
		var info1 := {"segs": [ov], "peak": peak}
		_strike_cache[key] = info1
		return info1
	var segs := []
	for c in range(cuts.size() - 1):
		var s0: int = cuts[c]
		var s1: int = cuts[c + 1]
		var hi := s0 + (s1 - s0) / 4
		for j in range(s0 + (s1 - s0) / 4, s0 + (s1 - s0) * 3 / 4 + 1):
			if sp[j] > sp[hi]:
				hi = j
		segs.append(Vector3(dl * s0 / n, dl * s1 / n, dl * hi / n))
	var info := {"segs": segs, "peak": peak}
	_strike_cache[key] = info
	return info

## The overhead blow in a blade's clip: the biggest fall of the hand within half a second (a little
## less where it also swings far to the side), with the raise before it and a moment after.
static func _strike_overhead(clip: Dictionary, a: int, b: int, n: int, dl: float) -> Vector3:
	var ys := PackedFloat32Array()
	var xs := PackedFloat32Array()
	for k in n + 1:
		var o := AnimClips.xform(clip, "zbran", dl * k / n).origin
		ys.append(o.y)
		xs.append(o.x)
	var win := int(0.5 * n / dl)
	var best := -1.0
	var top := a
	var low := b
	for i in range(a, b):
		for j in range(i + 1, mini(b, i + win) + 1):
			var sc := ys[i] - ys[j] - 0.5 * absf(xs[i] - xs[j])
			if sc > best:
				best = sc
				top = i
				low = j
	# the raise before the top (back while the hand still went up), at most 0.45 s
	var s0 := top
	while s0 > a and ys[s0 - 1] < ys[s0] and (top - s0) < int(0.45 * n / dl):
		s0 -= 1
	var s1 := mini(b, low + int(0.25 * n / dl))
	# the blow lands where the hand falls fastest
	var hit := top
	var fall := 0.0
	for k in range(top, low):
		if ys[k] - ys[k + 1] > fall:
			fall = ys[k] - ys[k + 1]
			hit = k
	return Vector3(dl * s0 / n, dl * s1 / n, dl * hit / n)

static func _strike_reach(g: Transform3D) -> float:
	return g.origin.length() + g.basis.get_rotation_quaternion().get_angle() * 0.12

func _melee_hit(rule: Dictionary) -> void:
	Game.play_at(self, rule.get("sound", "swish"), global_position + Vector3.UP, -6)
	var from := cam.global_position
	var dir := -cam.global_transform.basis.z
	# (0.57) the knife's ergonomic grip: a surer, a little longer cut
	var ergo: bool = (rule == Game.ITEMS["knife"] and Game.has_mod("knife", "ergo", merc)) \
		or (rule.get("sabre", false) and Game.has_mod("savle", "ergo", merc))
	if ergo:
		rule = rule.duplicate()
		rule["reach"] = float(rule["reach"]) + 0.25
		rule["damage"] = float(rule["damage"]) * 1.15
	if rule.get("sabre", false) and Game.has_mod("savle", "brus", merc):
		# (2026-11-27) Výbrus ostří: through more of their armour, a hair weaker
		rule = rule.duplicate()
		rule["cut"] = minf(0.9, float(rule.get("cut", 0.0)) + float(Game.MODS["brus"]["cut"]))
		rule["damage"] = float(rule["damage"]) * float(Game.MODS["brus"]["dmg"])
	if Game.has_talent(merc, "rvac"):
		rule = rule.duplicate()
		rule["damage"] = float(rule["damage"]) * 1.5      # (0.62) talent Rváč: a harder blow
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * float(rule["reach"]), Game.WORLD | Game.GLASS | 4)
	q.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not (Game.has_talent(merc, "tichy_zabijak") and rule.has("backstab")):
		mission.noise(global_position, 3.0)
	if hit and hit.collider and hit.collider.has_meta("break"):
		mission.hit_breakable.rpc_id(1, int(hit.collider.get_meta("break")), float(rule["damage"]) * 0.6, "melee")
	var a: Node = hit.collider if hit and hit.collider and hit.collider.has_method("is_alien") else null
	if a == null:
		# a swing is wide: anything in a narrow cone in front within reach is hit too
		var best := 1e9
		for x in mission.aliens():
			if x.dead:
				continue
			var to: Vector3 = x.global_position + Vector3(0, 0.8, 0) - from
			if to.length() < float(rule["reach"]) + 0.5 and to.normalized().dot(dir) > 0.8 and to.length() < best:
				best = to.length()
				a = x
		if a:
			hit = {"position": a.global_position + Vector3(0, 0.9, 0)}
	if a:
		var behind: bool = (-a.global_transform.basis.z).dot((a.global_position - global_position).normalized()) > 0.3
		var base: float = float(rule["damage"])
		if rule.has("edge"):
			base = _edge_strike(base, float(rule["edge"]))
		var dmg: float = base * (float(rule.get("backstab", 1.0)) if behind else 1.0)
		if behind and Game.has_talent(merc, "tichy_zabijak") and rule.has("backstab"):
			dmg = 999.0
		var stun: float = float(rule.get("stun", 0.0)) * (1.5 if Game.has_talent(merc, "tichy_zabijak") else 1.0)
		if rule.has("stun") and not _baton_charge():
			stun = 0.0                # the cell is flat: only a dull blow
		if behind:
			stun *= 1.5          # from behind it never saw it coming
		mission.hud.hitmarker()
		Game.play_at(mission, "baton_hit" if rule.get("blunt", false) else "knife_stab", hit.position, -2)
		_melee_alien.rpc_id(1, a.name, dmg, stun, float(rule.get("cut", 0.0)))

@rpc("any_peer", "call_local", "reliable")
func _melee_alien(alien_name: String, dmg: float, stun: float, cut := 0.0) -> void:
	if not multiplayer.is_server():
		return
	var a: Node = mission.actors.get_node_or_null(alien_name)
	if a and not a.dead:
		mission.hit_quiet = true      # (0.72.5) a blade or a baton makes no bang: who it was, only it can see
		if stun > 0:
			a.stun(stun, global_position, self)
		if dmg > 0 and not a.dead:
			# (0.80) the alloy sabre RZ-94 cuts through part of their armour (alien.taken)
			mission.hit_cut = cut
			a.damage(dmg, global_position, self)
			mission.hit_cut = 0.0
		mission.hit_quiet = false

## EN-01 (X-WEP-002): a few strikes with the hot edge, then a few seconds of charging when it is only
## a knife; charged, the edge waits switched off until R turns it on (the test-chamber incident).
const EDGE_CAP := 3
const EDGE_RECHARGE := 5.0
func _edge_knife() -> Dictionary:
	var s := find_item(func(it): return it["id"] == "energo_nuz")
	return inv[s] if s != "" else {}

func _edge_tick(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_edge_tick(delta)
	PerfLog.took("voják._edge_tick", _pt)

func _pl_edge_tick(delta: float) -> void:
	var it := _edge_knife()
	if it.is_empty() or int(it.get("edge", EDGE_CAP)) > 0:
		return
	it["edge_t"] = float(it.get("edge_t", EDGE_RECHARGE)) - delta
	if float(it["edge_t"]) <= 0.0:
		it["edge"] = EDGE_CAP
		it["edge_off"] = true
		it.erase("edge_t")
		Game.play_ui(self, "ping", -16)

func _edge_switch(it: Dictionary) -> void:
	if int(it.get("edge", EDGE_CAP)) <= 0:
		Game.play_at(self, "empty", global_position + Vector3.UP, -8)
		return
	it["edge_off"] = not it.get("edge_off", false)
	Game.play_at(self, "zap" if not it["edge_off"] else "empty", global_position + Vector3.UP, -10)

## A hit: with charge left and the edge on it burns (and is seen and heard further); otherwise a plain knife.
func _edge_strike(plain: float, hot: float) -> float:
	var it := _edge_knife()
	if it.is_empty() or it.get("edge_off", false) or int(it.get("edge", EDGE_CAP)) <= 0:
		return plain
	it["edge"] = int(it.get("edge", EDGE_CAP)) - 1
	if int(it["edge"]) <= 0:
		it["edge_t"] = EDGE_RECHARGE
	Game.play_at(self, "zap", global_position + Vector3.UP, -8)
	mission.noise(global_position, 6.0)
	return hot

## ST-01's cell (0.57): a fixed number of discharges per mission (more with the big cell).
const BATON_CHARGES := 12
func baton_cap() -> int:
	return BATON_CHARGES + (8 if Game.has_mod("stun_baton", "akumulator", merc) else 0)
func _baton_charge() -> bool:
	var s := find_item(func(it): return it["id"] == "stun_baton")
	if s == "":
		return true
	var it: Dictionary = inv[s]
	var left := int(it.get("energy", baton_cap()))
	if left <= 0:
		Game.play_at(self, "empty", global_position + Vector3.UP, -6)
		return false
	it["energy"] = left - 1
	Game.play_at(self, "zap", global_position + Vector3.UP, -10)
	return true

const BAYONET := {"damage": 46, "reach": 2.05, "rate": 0.75, "sound": "swish", "backstab": 2.0, "bayonet": true}

## V: quick melee with whatever blade/baton is in a hand or on the belt.
func _quick_melee() -> void:
	for s in ["rh", "lh"]:
		var it := item_in(s)
		if not it.is_empty() and Game.ITEMS[it["id"]]["type"] == "melee":
			_melee(s, Game.ITEMS[it["id"]])
			return
	# (0.57) a bayonet on the gun in the hands: a long thrust, no drawing
	var rg := item_in("rh")
	if not rg.is_empty() and Game.has_mod(rg["id"], "bajonet", merc):
		_melee("rh", BAYONET)
		return
	# (0.62, Ari) V: a knife (or a baton) on the belt comes out and cuts at once - no "Tasím";
	# the gun stays in the hand meanwhile and is back once the cut is done. Without one on the
	# belt the gun in the hand strikes at once.
	var b := find_item(func(it): return it["id"] in ["knife", "energo_nuz"])
	if not b.begins_with("b"):
		b = find_item(func(it): return Game.ITEMS[it["id"]]["type"] == "melee")
		if not b.begins_with("b"):
			b = ""
	if b != "":
		_quick_id = String(inv[b]["id"])
		held = _quick_id
		_show_items(_quick_id, held_l, held_back)
		_melee("rh", Game.ITEMS[_quick_id])
	else:
		# rifle butt
		_melee("rh", {"damage": 12, "reach": 1.6, "rate": 0.9, "sound": "swish"})

# ---- climbing: grab a ledge (a wall's top, a crate, a car, a roof's edge) and pull yourself up -----
const MANTLE_STAND := 2.3     # from the ground: a ledge this high (feet to ledge)
const MANTLE_JUMP := 3.6      # with a jump (Space held in the air): the hands reach the eaves
var _mantle_t := -1.0
var _mantle_from := Vector3.ZERO
var _mantle_to := Vector3.ZERO
var _mantle_cd := 0.0
var _wedge_t := 0.0          # (0.62) how long stuck in a V without floor
const WEDGE_T := 0.2
const MANTLE_TIME := 0.85

## The top of a ledge in front within @a reach (feet to top), with room to stand on it; or INF.
func mantle_spot(reach: float) -> Vector3:
	var space := get_world_3d().direct_space_state
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var feet := global_position
	# something solid in front (chest or knees high)
	var wall_d := -1.0
	for hgt in [1.2, 0.6, 1.8]:
		var q := PhysicsRayQueryParameters3D.create(feet + Vector3(0, hgt, 0), feet + Vector3(0, hgt, 0) + fwd * 0.9, Game.WORLD)
		q.exclude = [get_rid()]
		var h := space.intersect_ray(q)
		if not h.is_empty():
			wall_d = (h.position - (feet + Vector3(0, hgt, 0))).length()
			break
	if wall_d < 0.0:
		return Vector3.INF
	# its top: straight down from above, a little past the face (0.62: and further on, for a face
	# that leans back - a slab or a rock too steep to stand on, whose flat top lies beyond)
	for past in [0.4, 0.9, 1.4]:
		var spot := _mantle_top(space, feet, fwd, wall_d + past, reach)
		if spot != Vector3.INF:
			return spot
	return Vector3.INF

func _mantle_top(space: PhysicsDirectSpaceState3D, feet: Vector3, fwd: Vector3, dist: float, reach: float) -> Vector3:
	var over := feet + fwd * dist
	var q2 := PhysicsRayQueryParameters3D.create(over + Vector3(0, reach + 0.6, 0), over + Vector3(0, 0.5, 0), Game.WORLD)
	q2.exclude = [get_rid()]
	var top := space.intersect_ray(q2)
	if top.is_empty() or (top.normal as Vector3).y < 0.65:
		return Vector3.INF
	if top.collider is Node and (top.collider as Node).has_meta("border"):
		return Vector3.INF      # 0.69: the edge of the map (on top of it and out, under the map)
	var lift: float = (top.position as Vector3).y - feet.y
	if lift < 0.7 or lift > reach:
		return Vector3.INF
	# room up there (crouched) and nothing in the way of the hands over the edge
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.1
	var q3 := PhysicsShapeQueryParameters3D.new()
	q3.shape = cap
	q3.collision_mask = Game.WORLD
	q3.exclude = [get_rid()]
	var stand: Vector3 = (top.position as Vector3) + Vector3(0, 0.6, 0)
	q3.transform = Transform3D(Basis(), stand)
	if not space.intersect_shape(q3, 1).is_empty():
		return Vector3.INF
	# 0.69 (Ari: „kluci proskočili stropem budovy“): the body first rises straight up where it
	# stands (_mantle_tick moves it without collisions) - under a ceiling or a roof there is no
	# ledge to pull up to, whatever lies on the far side of the wall (it used to find the roof's
	# top over the room and carry the merc through the ceiling)
	var qv := PhysicsRayQueryParameters3D.create(feet + Vector3(0, 1.0, 0), feet + Vector3(0, lift + 0.4, 0), Game.WORLD)
	qv.exclude = [get_rid()]
	if not space.intersect_ray(qv).is_empty():
		return Vector3.INF
	var q4 := PhysicsRayQueryParameters3D.create(feet + Vector3(0, lift + 0.4, 0), stand, Game.WORLD)
	q4.exclude = [get_rid()]
	if not space.intersect_ray(q4).is_empty():
		return Vector3.INF
	return top.position

## 0.62: the third jump on the same spot (a V of a wall and a steep slab, stones): climb out to the
## nearest place you can stand on, facing side first - the way out is never a dead end.
var _stuck_at := Vector3.INF
var _stuck_n := 0
func _unstuck_try() -> bool:
	var _pt := PerfLog.t0()
	var _pr = _pl_unstuck_try()
	PerfLog.took("voják._unstuck_try", _pt)
	return _pr

func _pl_unstuck_try() -> bool:
	if _stuck_at.distance_to(global_position) < 0.4:
		_stuck_n += 1
	else:
		_stuck_at = global_position
		_stuck_n = 1
	if _stuck_n < 3 or busy_stand or prone or downed or carried_by != 0:
		return false
	var space := get_world_3d().direct_space_state
	var feet := global_position
	var fwd := -global_transform.basis.z
	var a0 := atan2(fwd.x, fwd.z)
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.1
	var q3 := PhysicsShapeQueryParameters3D.new()
	q3.shape = cap
	q3.collision_mask = Game.WORLD
	q3.exclude = [get_rid()]
	for r in [0.9, 1.3, 1.7, 2.2]:
		for k in 12:
			var a: float = a0 + (TAU * ((k + 1) / 2) / 12.0) * (1.0 if k % 2 == 0 else -1.0)
			var at: Vector3 = feet + Vector3(sin(a), 0, cos(a)) * r
			var q := PhysicsRayQueryParameters3D.create(at + Vector3(0, 2.6, 0), at + Vector3(0, -1.0, 0), Game.WORLD)
			q.exclude = [get_rid()]
			var h := space.intersect_ray(q)
			if h.is_empty() or (h.normal as Vector3).y < 0.75 or (h.position as Vector3).y - feet.y > MANTLE_JUMP:
				continue
			q3.transform = Transform3D(Basis(), (h.position as Vector3) + Vector3(0, 0.6, 0))
			if not space.intersect_shape(q3, 1).is_empty():
				continue
			# over the top, not through a wall: up, across, down must all be clear
			var to: Vector3 = h.position
			var hy := maxf(feet.y, to.y) + 1.6
			var path := [feet + Vector3(0, 0.9, 0), Vector3(feet.x, hy, feet.z), Vector3(to.x, hy, to.z), to + Vector3(0, 0.9, 0)]
			var clear := true
			for j in 3:
				var qq := PhysicsRayQueryParameters3D.create(path[j], path[j + 1], Game.WORLD)
				qq.exclude = [get_rid()]
				if not space.intersect_ray(qq).is_empty():
					clear = false
					break
			if not clear:
				continue
			_stuck_n = 0
			_mantle_from = global_position
			_mantle_to = (h.position as Vector3) + Vector3(0, 0.05, 0)
			_mantle_t = 0.0
			velocity = Vector3.ZERO
			crouching = true
			Game.play_at(mission, "gear", global_position + Vector3.UP, -8)
			mission.noise(global_position, 6.0)
			return true
	return false

func _mantle_try(reach: float) -> bool:
	var _pt := PerfLog.t0()
	var _pr = _pl_mantle_try(reach)
	PerfLog.took("voják._mantle_try", _pt)
	return _pr

func _pl_mantle_try(reach: float) -> bool:
	if busy_stand or prone or downed or carried_by != 0 or Game.is_shield(held_l):
		return false
	var spot := mantle_spot(reach)
	if spot == Vector3.INF:
		return false
	_mantle_from = global_position
	_mantle_to = spot + Vector3(0, 0.05, 0)
	_mantle_t = 0.0
	velocity = Vector3.ZERO
	crouching = true
	Game.play_at(mission, "gear", global_position + Vector3.UP, -8)
	mission.noise(global_position, 6.0)
	return true

## Pulling up: first the body rises along the wall, then it rolls over the edge.
func _mantle_tick(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_mantle_tick(delta)
	PerfLog.took("voják._mantle_tick", _pt)

func _pl_mantle_tick(delta: float) -> void:
	_mantle_t += delta / MANTLE_TIME
	var k := clampf(_mantle_t, 0.0, 1.0)
	var up := clampf(k / 0.65, 0.0, 1.0)
	var over := clampf((k - 0.5) / 0.5, 0.0, 1.0)
	var p := _mantle_from
	p.y = lerpf(_mantle_from.y, _mantle_to.y, 1.0 - pow(1.0 - up, 2.0))
	p.x = lerpf(_mantle_from.x, _mantle_to.x, over * over)
	p.z = lerpf(_mantle_from.z, _mantle_to.z, over * over)
	global_position = p
	velocity = Vector3.ZERO
	head.rotation.x = pitch - 0.25 * sin(k * PI)       # the look dips over the edge
	if _mantle_t >= 1.0:
		_mantle_t = -1.0
		_mantle_cd = 0.4
		# up on your feet again if there is room for it
		var q := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.5, global_position + Vector3.UP * 1.95, Game.WORLD)
		q.exclude = [get_rid()]
		if get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			crouching = false
		Game.play_at(mission, "step_wood0", global_position, -10)

func _start_busy(time: float, text: String, done: Callable) -> void:
	_heal_hold = ""
	_heal_patient = null
	busy_total = time
	busy = time
	busy_text = text
	busy_done = done

@rpc("any_peer", "call_local", "reliable")
func _hit_alien(alien_name: String, dmg: float, kind := "bullet", weak := false, at := Vector3.INF, quiet := false) -> void:
	var _pt := PerfLog.t0()
	_pl_hit_alien(alien_name, dmg, kind, weak, at, quiet)
	PerfLog.took("zásah vetřelce", _pt)

func _pl_hit_alien(alien_name: String, dmg: float, kind := "bullet", weak := false, at := Vector3.INF, quiet := false) -> void:
	if not multiplayer.is_server():
		return
	var a: Node = mission.actors.get_node_or_null(alien_name)
	if a and not a.dead:
		if weak and a.has_method("weak_hit"):
			a.weak_hit(at if at != Vector3.INF else a.global_position)
		mission.hit_kind = kind
		mission.hit_quiet = quiet
		a.damage(dmg, global_position, self)
		mission.hit_kind = ""
		mission.hit_quiet = false

## (0.72.5) A silenced shot: the sound is quiet and higher (`<sound>_silenced` when Ari records one),
## the flash is small, the bullet's crack gives away only roughly where it came from.
const QUIET_MARK := "~"
var quiet_shots := 0          # (for the test: how many shots this machine played silenced)
const QUIET_DB := -17.0
const QUIET_PITCH := 1.35
const QUIET_CUT := 0.35

## (0.72.5) A bullet on what bullets cannot hurt (the alien core, steel doors): it glances off in sparks
## with a ring of metal - no text, the eye and ear tell that this is not the way. Every machine sees it.
const GLANCE_GAP := 0.07       # a minigun: not a spark burst per bullet
var _glance_t := 0.0
var _glance_snd_t := 0.0

func _glance(at: Vector3, normal: Vector3) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - _glance_t < GLANCE_GAP:
		return
	_glance_t = now
	_glance_fx.rpc(at, normal)

@rpc("any_peer", "call_local", "unreliable")
func _glance_fx(at: Vector3, normal: Vector3) -> void:
	if mission == null or not is_instance_valid(mission):
		return
	set_meta("glances", int(get_meta("glances", 0)) + 1)      # (autotest)
	var n := normal.normalized() if normal.length() > 0.1 else Vector3.UP
	var sp := CPUParticles3D.new()
	sp.one_shot = true
	sp.amount = 14
	sp.lifetime = 0.35
	sp.explosiveness = 1.0
	sp.direction = Vector3(0, 0, 1)
	sp.spread = 55.0
	sp.initial_velocity_min = 3.0
	sp.initial_velocity_max = 7.5
	sp.gravity = Vector3(0, -9.8, 0)
	sp.scale_amount_min = 0.5
	sp.scale_amount_max = 1.0
	var q := BoxMesh.new()
	q.size = Vector3(0.02, 0.02, 0.1)
	q.material = Game.color_mat(Color(1.0, 0.78, 0.35), true)
	sp.mesh = q
	sp.particle_flag_align_y = false
	mission.add_child(sp)
	sp.global_position = at + n * 0.02
	if absf(n.dot(Vector3.UP)) < 0.98:
		sp.look_at(sp.global_position - n, Vector3.UP)
	else:
		sp.look_at(sp.global_position - n, Vector3.FORWARD)
	sp.emitting = true
	var lt := OmniLight3D.new()
	lt.light_color = Color(1.0, 0.75, 0.4)
	lt.light_energy = 1.4
	lt.omni_range = 1.6
	mission.add_child(lt)
	lt.global_position = at + n * 0.1
	get_tree().create_timer(0.06).timeout.connect(func(): if is_instance_valid(lt): lt.queue_free())
	get_tree().create_timer(0.8).timeout.connect(func(): if is_instance_valid(sp): sp.queue_free())
	var now := Time.get_ticks_msec() / 1000.0
	if now - _glance_snd_t > 0.12:
		_glance_snd_t = now
		Game.play_at(mission, "clink", at, -6, randf_range(1.3, 1.7))       # Ari's own ricochet when he records one

## (2026-11-26, Ari: laser „jako by křivo“) Where the shot is seen to leave from on this machine. The
## shooter sends the muzzle of the gun in HIS eyes' view (a hand's width in front of his face); everyone
## else sees him from outside, so the beam/tracer/pulse starts at the mouth of the gun in his hands
## there (the model on his body), as long as that is shown and not far from the sent point.
func _fx_muzzle(sent: Vector3) -> Vector3:
	if is_multiplayer_authority() or body_gun == null or not body_gun.is_visible_in_tree():
		return sent
	for c in body_gun.get_children():
		var wm := c as Node3D
		if wm == null or not wm.is_visible_in_tree():
			continue
		var tip: Variant = _barrel_tip(wm)
		if tip == null:
			return sent
		var p: Vector3 = wm.global_transform * (tip as Vector3)
		return p if p.distance_to(sent) < 2.5 else sent
	return sent

static var _tracer_mesh: BoxMesh
var _muzzle_fl: OmniLight3D
var _muzzle_n := 0
@rpc("any_peer", "call_local", "unreliable")
func _shot_fx(from: Vector3, to: Vector3, snd: String) -> void:
	var _pt := PerfLog.t0()
	_pl_shot_fx(from, to, snd)
	PerfLog.took("efekt výstřelu", _pt)

func _pl_shot_fx(from: Vector3, to: Vector3, snd: String) -> void:
	_fired_at = Time.get_ticks_msec() / 1000.0      # (every machine: the body's firing movement)
	if mission and mission.get("wreck"):
		# (10. 12.) průstřely keřů: každý počítač sám ze stejné stopy, takže u všech stejné
		var bs := snd.trim_prefix(QUIET_MARK)
		mission.wreck.bush_tracer(from, to, "plasma" if bs.begins_with("plasma") else ("laser" if bs.begins_with("laser") else ("pellet" if bs == "shotgun" else "bullet")))
	from = _fx_muzzle(from)
	if _wear:
		_wear.shot(snd.trim_prefix(QUIET_MARK))
	var quiet := snd.begins_with(QUIET_MARK)
	if quiet:
		snd = snd.substr(QUIET_MARK.length())
	if mission and mission.get("life"):
		mission.life.disturb(from, 7.0 if quiet else 45.0)     # (2026-12-10) ptáci vzlétnou
	if mission and Casings.KIND.has(snd) and Game.cmd_arg("oldblast", "") != "1":
		Casings.eject(mission, snd, from, to, velocity)      # (2026-12-09) nábojnice, jedno kreslení na misi
	var hm_snd := snd      # (10. 12.) zbraň pro stopy zásahů (snd se níž maže)
	var green := snd.begins_with("plasma")      # plasma, plasma_p, plasma_mg, plasma_cannon, plasma_heavy
	if mission and mission.nvg_on:
		mission.nvg_flash(from, (0.04 if quiet else 0.15) if is_multiplayer_authority() else (0.08 if quiet else 0.35))    # (0.72) a muzzle flash in the tube
	if quiet and snd != "":
		quiet_shots += 1
		if ResourceLoader.exists("res://assets/sounds/%s_silenced.wav" % snd):
			Game.play_at(mission, snd + "_silenced", from, -6)
		else:
			var pk: float = float(Game.PITCHED[snd][1]) if Game.PITCHED.has(snd) else 1.0
			Game.play_cut(mission, snd, from, QUIET_DB, QUIET_PITCH * pk, QUIET_CUT)
		snd = ""
	# (2026-12-09) propálené místo, kam trefí plazma nebo laser (každý počítač sám, viz BlastFx.burn)
	if snd.begins_with("plasma") or snd.begins_with("laser"):
		var bk := "plasma"
		if snd == "plasma_cannon" or snd == "plasma_heavy":
			bk = "cannon"
		elif snd == "laser_cannon":
			bk = "lcannon"
		elif snd.begins_with("laser"):
			bk = "laser"
		BlastFx.burn(mission, from, to, bk)
	if snd == "laser_cannon":
		_lc_fx(from, to)
		return
	if snd == "laser_mg":
		snd = ""
		Game.play_at(mission, "laser", from, -7, randf_range(1.3, 1.5))
	elif snd == "plasma_mg":
		snd = ""
		Game.play_at(mission, "plasma", from, -6, randf_range(1.2, 1.4))
	if snd == "minigun":
		_mg_last = Time.get_ticks_msec() / 1000.0      # the firing loop runs while bullets fly
		var belt := get_node_or_null("MgBelt")
		if belt:
			belt.shot()      # (2026-12-10) the belt moves a link towards the gun
	elif snd != "":
		Game.play_at(mission, snd, from, -2)
		if snd == "shotgun":
			get_tree().create_timer(0.38).timeout.connect(func(): if is_instance_valid(self): Game.play_at(mission, "shotgun_pump", global_position + Vector3.UP, -6))
			get_tree().create_timer(0.3).timeout.connect(func(): if is_instance_valid(self): _sg_pump_t = SG_PUMP)
		elif snd == "sniper":
			get_tree().create_timer(0.55).timeout.connect(func(): if is_instance_valid(self): Game.play_at(mission, "sniper_bolt", global_position + Vector3.UP, -6))
	if multiplayer.is_server() and mission and mission.started():
		var dir := to - from
		var L := dir.length()
		if L > 0.5:
			for a in mission.aliens():
				if a.dead:
					continue
				var rel: Vector3 = a.global_position + Vector3(0, 1.0, 0) - from
				var along := clampf(rel.dot(dir / L), 0.0, L + 3.0)
				if (rel - dir / L * along).length() < 2.5:
					a.suppressed(from, quiet)
	if green:
		_plasma_pulse(from, to)
		return
	if mission:
		# (0.65, 26. 11. 2026) dopad kulky podle povrchu a kulka, která prosviští kolem hlavy
		Game.play_impact(mission, from, to, mission.map, -8.0 if quiet else -6.0)
		if not (hm_snd.begins_with("laser") or hm_snd.begins_with("plasma")):
			HitMarks.bullet(mission, from, to, hm_snd)      # (10. 12.) díry, třísky, jiskry, pavučinka na skle aut
		if not is_multiplayer_authority():
			_whiz_check(from, to)
	# (0.72.5 výkon) stopa a záblesk: jedna sdílená síť (délka měřítkem) a jedno světlo u ústí
	# na vojáka, které se jen rozsvítí - dřív nová síť a nové světlo při každé ráně (kulomet 14× za s)
	var tracer := MeshInstance3D.new()
	if _tracer_mesh == null:
		_tracer_mesh = BoxMesh.new()
		_tracer_mesh.size = Vector3(0.02, 0.02, 1.0)
	var len := from.distance_to(to)
	tracer.mesh = _tracer_mesh
	tracer.material_override = Game.color_mat(Color(1.0, 0.85, 0.4), true)
	mission.add_child(tracer)
	tracer.global_position = (from + to) / 2
	if len > 0.01:
		tracer.look_at(to, Vector3.UP if abs((to - from).normalized().y) < 0.99 else Vector3.RIGHT)
	tracer.scale = Vector3(1, 1, maxf(len, 0.01))
	if not is_instance_valid(_muzzle_fl):
		_muzzle_fl = OmniLight3D.new()
		_muzzle_fl.light_color = Color(1.0, 0.8, 0.4)
		_muzzle_fl.light_energy = 3.0
		_muzzle_fl.omni_range = 6.0
		mission.add_child(_muzzle_fl)
	_muzzle_fl.global_position = from
	_muzzle_fl.light_energy = 0.5 if quiet else 3.0     # (a silencer swallows the flash)
	_muzzle_fl.omni_range = 1.5 if quiet else 6.0
	_muzzle_fl.visible = true
	_muzzle_n += 1
	var n := _muzzle_n
	get_tree().create_timer(0.05).timeout.connect(func():
		if is_instance_valid(tracer):
			tracer.queue_free()
		if is_instance_valid(_muzzle_fl) and _muzzle_n == n:
			_muzzle_fl.visible = false)

## (0.65, 26. 11. 2026) Hlášky vojáka - Ariho nahrávky merc_<hláška>_male / _female
## (reload, contact, grenade, hit, kill, help). Slyší je všichni kolem; ne víc než jedna za pár sekund.
## (2026-12-06) Ari: hlášky ať zazní, když je potřeba, ne pořád. Voják mluví nejvýš jednou za
## SAY_GAP s, stejnou hlášku zopakuje až po SAY_REPEAT s (výjimky v SAY_REPEAT_OF) a z toho, co
## by šlo říct, řekne jen podíl SAY_CHANCE (důležité varování a volání o pomoc vždy).
const SAY_GAP := 9.0
const SAY_REPEAT := 45.0
const SAY_REPEAT_OF := {"help": 8.0, "nade_in": 6.0, "dying": 20.0, "bleed": 30.0, "downed": 20.0}
const SAY_ALWAYS := ["help", "nade_in", "dying", "downed"]
const SAY_CHANCE := 0.6
const SAY_HEARD := 3.0   # u posluchače: když právě mluvil někdo jiný, další hláška se nepřekřikuje
var _say_t := -100.0
var _said := {}
static var _heard_t := -100.0
func say(line: String, chance := 1.0) -> void:
	if not is_multiplayer_authority() or dead:
		return
	if not line in SAY_ALWAYS:
		chance *= SAY_CHANCE
	if randf() > chance:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - _say_t < SAY_GAP and not line in SAY_ALWAYS:
		return
	if now - float(_said.get(line, -1000.0)) < float(SAY_REPEAT_OF.get(line, SAY_REPEAT)):
		return
	_say_t = now
	_said[line] = now
	_say_fx.rpc(line)

@rpc("any_peer", "call_local", "unreliable")
func _say_fx(line: String) -> void:
	if mission == null:
		return
	# (0.73) každý slyší podle svého nastavení hlášek; plné hlášení občas vezme drsnější znění
	var base: String = Game.CALLOUT_BASE.get(line, "")
	if not Game.callout_ok(line):
		line = base
		if line == "" or not Game.callout_ok(line):
			return
	var look: Dictionary = merc.get("look", {})
	var s := ""
	var sw: Array = Game.CALLOUT_SWAP.get(line, [])
	if Game.callouts >= 2 and not sw.is_empty() and randf() < float(sw[1]):
		s = Game.merc_line(String(sw[0]), look)
	if s == "":
		s = Game.merc_line(line, look)
	if s == "" and base != "":
		s = Game.merc_line(base, look)
	if s == "":
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - _heard_t < SAY_HEARD and not line in SAY_ALWAYS:
		return
	_heard_t = now
	Game.play_at(mission, s, global_position + Vector3(0, 1.6, 0), -1.0)

## Vetřelec do 40 m nablízku (pro hlášku „Přebíjím!“ - v klidu na základně se nekřičí).
func _in_fight() -> bool:
	for a in mission.aliens():
		if not a.dead and a.global_position.distance_to(global_position) < 40.0:
			return true
	return false

## „Kontakt!“: voják uvidí vetřelce poprvé po delší době klidu (před sebou, nic mezi nimi).
var _contact_cd := 0.0
var _contact_quiet := 99.0
var _races_called := {}
func _contact_tick(delta: float) -> void:
	_contact_cd -= delta
	_contact_quiet += delta
	if _contact_cd > 0.0 or mission == null or not mission.started():
		return
	_contact_cd = 0.5
	_mates_tick()
	var eye := cam.global_position
	var fwd := -cam.global_transform.basis.z
	for a in mission.aliens():
		if a.dead or a.cloak:
			continue
		var at: Vector3 = a.global_position + Vector3(0, 1.0, 0)
		var d := eye.distance_to(at)
		if d > 40.0 or fwd.dot((at - eye) / maxf(d, 0.01)) < 0.6:
			continue
		var q := PhysicsRayQueryParameters3D.create(eye, at, Game.WORLD)
		if get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			if _contact_quiet > 25.0:
				# (0.73) poprvé za misi uvidí tuhle rasu: jméno (po pitvě) nebo „Co to sakra je?!“
				var rk := String(a.race).trim_suffix("_velitel")
				if not _races_called.has(rk) and Game.callouts >= 1:
					_races_called[rk] = true
					say(Game.race_call(rk), 0.9)
				else:
					say("contact", 0.85)
			_contact_quiet = 0.0
			return

## (0.73) Hlášky o spolubojovnících (jen vlastní voják): kamarád padl poblíž → „Máme raněného!“,
## zemřel → „Ztratili jsme ho…“. Raněný, kterému dochází čas → „Do hajzlu, hrozně to bolí…“.
var _mate_state := {}
var _dying_said := false
func _mates_tick() -> void:
	if downed and not dead and bleed_left < 20.0 and not _dying_said:
		_dying_said = true
		say("dying")
	elif not downed:
		_dying_said = false
	for p in mission.players():
		if p == self or not is_instance_valid(p):
			continue
		var stt := 2 if p.dead else (1 if p.downed else 0)
		var was: int = _mate_state.get(p.name, 0)
		_mate_state[p.name] = stt
		if stt > was and not downed and p.global_position.distance_to(global_position) < 25.0:
			say("lost" if stt == 2 else "downed", 0.85)

## (0.65) Cizí kulka (spoluhráč při přátelské palbě) letí těsně kolem mé hlavy: zasviští.
var _whiz_t := 0.0
func _whiz_check(from: Vector3, to: Vector3) -> void:
	var me: Node = mission.local_player()
	if me == null or me == self or me.dead:
		return
	var head: Vector3 = me.global_position + Vector3(0, 1.5, 0)
	var d := to - from
	var L := d.length()
	if L < 2.0:
		return
	var along := clampf((head - from).dot(d / L), 0.0, L)
	if along < 3.0 or along > L - 0.5:
		return
	var p := from + d / L * along
	if p.distance_to(head) > 1.6:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - _whiz_t < 0.15:
		return
	_whiz_t = now
	Game.play_at(mission, "bullet_whiz", p, -2.0, randf_range(0.9, 1.1))

## Our plasma (PP-01 and the rest): a green pulse you can watch fly - far slower than a laser.
const PLASMA_PULSE_SPEED := 120.0
func _plasma_pulse(from: Vector3, to: Vector3) -> void:
	var col := Color(0.35, 1.0, 0.45)
	var fl := OmniLight3D.new()
	fl.light_color = col
	fl.light_energy = 3.5
	fl.omni_range = 5.0
	mission.add_child(fl)
	fl.global_position = from
	get_tree().create_timer(0.06).timeout.connect(func(): fl.queue_free())
	var ball := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.13
	sm.height = 0.5
	sm.radial_segments = 16
	sm.rings = 8
	ball.mesh = sm
	ball.material_override = Game.color_mat(col, true)
	var glow := OmniLight3D.new()
	glow.light_color = col
	glow.light_energy = 2.2
	glow.omni_range = 3.0
	ball.add_child(glow)
	mission.add_child(ball)
	# (Ari) it is born at the mouth of the barrel, small, and grows as it leaves - before, the
	# whole capsule appeared round the muzzle at once and hid the end of the gun under a blob
	var dir := (to - from).normalized() if from.distance_to(to) > 0.01 else Vector3.FORWARD
	ball.global_position = from + dir * 0.08
	if from.distance_to(to) > 0.01:
		ball.look_at(to, Vector3.UP if abs(dir.y) < 0.99 else Vector3.RIGHT)
		ball.rotate_object_local(Vector3.RIGHT, PI / 2)      # the capsule lies along the flight
	ball.scale = Vector3.ONE * 0.25
	var t := maxf(0.04, from.distance_to(to) / PLASMA_PULSE_SPEED)
	var tw := ball.create_tween()
	tw.tween_property(ball, "global_position", to, t)
	tw.tween_callback(ball.queue_free)
	var tg := ball.create_tween()
	tg.tween_property(ball, "scale", Vector3.ONE, minf(t, 0.05))
	# a short green flash in the mouth itself
	var fm := MeshInstance3D.new()
	var fs := SphereMesh.new()
	fs.radius = 0.035
	fs.height = 0.07
	fm.mesh = fs
	fm.material_override = Game.color_mat(Color(0.7, 1.0, 0.75), true)
	mission.add_child(fm)
	fm.global_position = from
	get_tree().create_timer(0.05).timeout.connect(func(): fm.queue_free())

## LC-01: what the player must notice at once - a deep crack, the world flashing white, a thick
## beam, the hit glowing and shedding sparks, and a moment later the cooling vents with a hiss and steam.
## (0.72.5, Ari: "after every LC-01 shot an alien is heard") the culprit was the vents' "hiss" 0.35 s
## after the shot - that recording is a lizard's hiss; now the smoke grenade's gas, cut short. Also the
## shot and its charge are no longer pitched far down (the laser zap at 0.55 and the charge whine at 0.6
## groaned too). Checked by tools/test/lcsound.gd (no creature sound, no pitch under LC_MIN_PITCH).
const LC_SHOT := [["laser", 4.0, 1.0], ["autocannon", -4.0, 0.9]]       # [sound, dB, pitch]
const LC_HUM := ["laser_charge", -14.0, 1.0]                            # the charging whine, once per charge
const LC_MIN_PITCH := 0.85
const VENT_SOUND := ["smoke_pop", -2.0, 1.1, 0.7]     # [sound, dB, pitch, seconds]: steam from the vents / an overheated barrel
func _lc_fx(from: Vector3, to: Vector3) -> void:
	for s in LC_SHOT:
		Game.play_at(mission, String(s[0]), from, float(s[1]), float(s[2]))
	if is_multiplayer_authority():
		mission.hud.shot_flash()
	var beam := MeshInstance3D.new()
	var bm := BoxMesh.new()
	var len := from.distance_to(to)
	bm.size = Vector3(0.11, 0.11, len)
	beam.mesh = bm
	beam.material_override = Game.color_mat(Color(1.0, 0.75, 0.7), true)
	mission.add_child(beam)
	beam.global_position = (from + to) / 2
	if len > 0.01:
		beam.look_at(to, Vector3.UP if abs((to - from).normalized().y) < 0.99 else Vector3.RIGHT)
	var core := MeshInstance3D.new()
	var cm := BoxMesh.new()
	cm.size = Vector3(0.28, 0.28, len)
	core.mesh = cm
	core.material_override = Game.color_mat(Color(1.0, 0.25, 0.15), true)
	core.transparency = 0.6
	mission.add_child(core)
	core.global_transform = beam.global_transform
	for at in [[from, 14.0, 16.0], [to, 10.0, 10.0]]:
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.55, 0.45)
		l.light_energy = float(at[1])
		l.omni_range = float(at[2])
		mission.add_child(l)
		l.global_position = at[0]
		var tw := l.create_tween()
		tw.tween_property(l, "light_energy", 0.0, 0.5 if at[0] == to else 0.2)
		tw.tween_callback(l.queue_free)
	var tb := beam.create_tween()
	tb.tween_property(core, "transparency", 1.0, 0.18)
	tb.tween_callback(func(): beam.queue_free(); core.queue_free())
	# shards and sparks off the hit
	for i in 7:
		var sp := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(0.05, 0.05, 0.05)
		sp.mesh = sm
		sp.material_override = Game.color_mat(Color(1.0, 0.6, 0.25), true)
		mission.add_child(sp)
		sp.global_position = to
		var d := Vector3(randf_range(-1, 1), randf_range(0.2, 1.2), randf_range(-1, 1)).normalized() * randf_range(0.8, 2.2)
		var ts := sp.create_tween()
		ts.tween_property(sp, "global_position", to + d, 0.45).set_ease(Tween.EASE_OUT)
		ts.tween_callback(sp.queue_free)
	# the vents: a hiss and a puff of steam from the gun
	get_tree().create_timer(0.35).timeout.connect(func():
		if not is_instance_valid(self):
			return
		# (the vents sit on the gun's flank: the steam rises beside it, not into the sights)
		var at: Vector3 = global_position + Vector3(0, 1.05, 0) + global_transform.basis.x * 0.45 - global_transform.basis.z * 0.5
		Game.play_cut(mission, String(VENT_SOUND[0]), at, float(VENT_SOUND[1]), float(VENT_SOUND[2]), float(VENT_SOUND[3]))
		for k in 6:
			var puff := MeshInstance3D.new()
			var pm := SphereMesh.new()
			pm.radius = 0.06
			pm.height = 0.12
			puff.mesh = pm
			var mat := StandardMaterial3D.new()
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color = Color(0.9, 0.92, 0.95, 0.35)
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			puff.material_override = mat
			mission.add_child(puff)
			puff.global_position = at + Vector3(randf_range(-0.15, 0.15), 0, randf_range(-0.15, 0.15))
			var tp := puff.create_tween().set_parallel(true)
			tp.tween_property(puff, "global_position", puff.global_position + global_transform.basis.x * randf_range(0.1, 0.4) + Vector3(0, randf_range(0.5, 0.9), 0), 1.4)
			tp.tween_property(puff, "scale", Vector3.ONE * 2.5, 1.4)
			tp.tween_property(mat, "albedo_color:a", 0.0, 1.4)
			tp.chain().tween_callback(puff.queue_free))

## LC-01's charging: a deep hum that rises as the cell fills.
var _lc_hum: AudioStreamPlayer3D
var _lc_hum_on := false
func _lc_hum_tick() -> void:
	var _pt := PerfLog.t0()
	_pl_lc_hum_tick()
	PerfLog.took("voják._lc_hum_tick", _pt)

func _pl_lc_hum_tick() -> void:
	var w := gun_in("rh")
	var charging: bool = not w.is_empty() and Game.ITEMS[w["id"]].get("lc", false) and int(w.get("loaded", 1)) == 0 and not dead
	if not charging:
		_lc_hum_on = false
		if _lc_hum and _lc_hum.playing:
			_lc_hum.stop()
		return
	if _lc_hum == null:
		_lc_hum = AudioStreamPlayer3D.new()
		# (0.62) its own laser whine - the UFO core's hum it used made it sound like an alien after every shot;
		# (0.72.5) at its own pitch and once per charge (slowed down and looped it still groaned)
		_lc_hum.stream = Game.sound(String(LC_HUM[0]))
		_lc_hum.bus = "SFX"
		_lc_hum.unit_size = 4.0
		_lc_hum.volume_db = float(LC_HUM[1])
		_lc_hum.pitch_scale = float(LC_HUM[2])
		add_child(_lc_hum)
	if not _lc_hum_on:
		_lc_hum_on = true
		_lc_hum.play()

## The belt-fed minigun (Game.belt_fed): is this the gun?
func _belt_gun(wp: Dictionary) -> bool:
	return String(wp.get("id", "")) == Game.BELT_GUN and Game.belt_fed(inv)

## The belt-fed minigun takes the next MG container from the can (or the belt) as it fires -
## no reload. True = the belt has rounds again.
func _belt_feed(wp: Dictionary) -> bool:
	if not _belt_gun(wp) or int(wp.get("loaded", 0)) > 0:
		return false
	for s2 in Game.pack_slots() + ["b0", "b1", "b2", "b3"]:
		var box: Dictionary = item_in(s2)
		if box.get("id", "") == Game.BELT_AMMO:
			inv.erase(s2)
			wp["loaded"] = Game.mag_size(wp["id"], merc)
			Game.play_at(self, "reload", global_position + Vector3.UP, -20)
			return true
	return false

func _reload(wp: Dictionary, rule: Dictionary) -> void:
	if _belt_gun(wp):
		if int(wp.get("loaded", 0)) <= 0 and not _belt_feed(wp):
			mission.hud.message("Bedna je prázdná - došly kontejnery MG.", 2.0)
		else:
			mission.hud.message("Minigun bere náboje z bedny na zádech sám - přebíjet netřeba.", 2.0)
		return
	var cap := Game.mag_size(wp["id"], merc)
	if int(wp.get("loaded", 0)) >= cap:
		return
	if rule.get("laser", false):
		pass
		return
	if rule.get("alien", false):
		if int(wp.get("cells", 0)) <= 0:
			mission.hud.message("%s: žádný článek už nezbývá." % rule["short"], 2.5)
			return
		var unknown := Game.alien_unknown(wp["id"])
		var ta: float = float(rule["reload"]) * (3.5 if unknown else 1.0) * (0.65 if Game.has_talent(merc, "rychle_prebiti") else 1.0)
		Game.play_at(self, "laser_charge", global_position, -8)
		_start_busy(ta, "Zkouším, jak se to nabíjí" if unknown else "Nabíjím článek", func():
			if not is_instance_valid(self) or dead:
				return
			wp["cells"] = int(wp.get("cells", 0)) - 1
			wp["loaded"] = Game.mag_size(wp["id"], merc)
			Game.play_ui(self, "ping", -12))
		return
	var am := String(rule["ammo"])
	var slot := ""
	var kinds := Game.ammo_types(wp["id"])
	var want := String(wp.get("sel", am))
	kinds.erase(want)
	kinds.push_front(want)
	for k in kinds:
		for s2 in ["b0", "b1", "b2", "b3"] + Game.pack_slots():
			if item_in(s2).get("id", "") == k:
				slot = s2
				am = k
				break
		if slot != "":
			break
	if slot == "":
		mission.hud.message("Nemáš náboje do: %s" % rule["name"], 2.0)
		if _in_fight():
			say("dry", 0.8)
		return
	if _in_fight():
		say("reload", 0.6)
	var fast := 0.65 if Game.has_talent(merc, "rychle_prebiti") else 1.0
	var dig := slot.begins_with("p")
	if rule.has("single"):
		# shotgun / revolver: one round at a time (fire interrupts)
		var t: float = float(rule["single"]) * fast * Game.mod_reload(wp["id"], merc) + (Game.fetch_time(am, slot) * 0.5 if dig else 0.0)
		if wp == item_in("rh") and inv.has("lh") and _rev_open < 0.05:
			t += 0.5
		Game.play_at(self, "reload", global_position, -12)
		_start_busy(t, "Přebíjím po náboji", func():
			if not inv.has(slot):
				return
			var box: Dictionary = inv[slot]
			box["left"] = int(box.get("left", Game.ITEMS[am]["rounds"])) - 1
			if int(box["left"]) <= 0:
				inv.erase(slot)
			if rule.has("ammo_alt"):
				_tube(wp).push_back(am)
			wp["loaded"] = int(wp["loaded"]) + 1
			Game.play_ui(self, "reload", -18)
			if int(wp["loaded"]) < cap:
				_reload(wp, rule))
		return
	var t2: float = float(rule.get("reload", 1.5)) * fast * Game.mod_reload(wp["id"], merc) + (Game.fetch_time(am, slot) if dig else 0.0)
	var cycle := 0.0
	if String(wp["id"]).begins_with("plasma_") and _since_shot < PLASMA_CYCLE:
		cycle = PLASMA_CYCLE - _since_shot      # X-WEP-008: the interlock holds the magazine until the shot cycle dies down
		t2 += cycle
	if wp == item_in("rh") and inv.has("lh") and not Game.two_handed(wp["id"]):
		t2 += 0.6      # the left hand has to put its thing away and take it back
	busy_stand = dig
	# (0.57, Ari) from the pack: first the hands dig in it, then the reload itself
	_rl_pack_frac = clampf(Game.fetch_time(am, slot) / t2, 0.0, 0.8) if dig else 0.0
	# (an animation from the Dílna or VR with its own magazine events and sounds does it itself -
	# before, the magazine fell out and clicked twice)
	var fcl := _fp_find("reload", String(wp["id"])) if wp == item_in("rh") else {}
	var fev: Array = []
	for e in fcl.get("udalosti", []):
		fev.append(String(e["typ"]))
	if not "zvuk:mag_out" in fev:
		Game.play_at(self, "mag_out", global_position + Vector3.UP, -4)
	if not "vyhodit:zasobnik" in fev:
		get_tree().create_timer(t2 * 0.25).timeout.connect(func(): _drop_mag())
	if not "zvuk:mag_in" in fev:
		get_tree().create_timer(t2 * 0.62).timeout.connect(func(): if is_instance_valid(self) and busy > 0: Game.play_at(mission, "mag_in", global_position + Vector3.UP, -4))
	_start_busy(t2, ("Přebíjím (pojistka: doznívá výstřelový cyklus)" if cycle > 0.0 else "Přebíjím") + (" (z batohu)" if dig else ""), func():
		busy_stand = false
		if inv.has(slot):
			inv.erase(slot)
			wp["loaded"] = cap
			if rule.has("ammo_alt"):
				var tb: Array = []
				for i in cap:
					tb.append(am)
				wp["tube"] = tb
			Game.play_ui(self, "reload", -18))

# ---- reload animations, after Ari's videos ------------------------------------------------
# Pistol: tilt the gun in, magazine drops out, the left hand brings a new one up and slaps it
# in, the gun rolls on its side and the hand racks the slide, back on target.
# Revolver (top-break): muzzle up, the barrel tips down, empties fall out, the left hand
# feeds the rounds one by one, a flick of the wrist snaps it shut.
var _rl_hand: Node3D
var _rl_carry := ""
var _sg_roll := 0.0
var _sg_was := false
var _rev_open := 0.0
var _rev_was := false
var _rev_closing := 0.0
var _rl_last := 0.0
var _lower_left := false
var _lower_l_t := 0.0

func _vm_part(n: String) -> Node3D:
	if gun == null:
		return null
	for c in gun.get_children():
		var f := c.find_child(n, true, false)
		if f:
			if not f.has_meta("rest"):
				f.set_meta("rest", f.transform)
			return f
	return null

## What the free hand carries while reloading or working (also shown in the Dílna).
static func make_carry(carry: String) -> Node3D:
	if carry == "bandage":
		# a white roll, a loose end trailing from it
		var bd := MeshInstance3D.new()
		var bc := CylinderMesh.new()
		bc.top_radius = 0.022
		bc.bottom_radius = 0.022
		bc.height = 0.06
		bc.radial_segments = 10
		bd.mesh = bc
		bd.material_override = Game.color_mat(Color(0.92, 0.9, 0.85))
		bd.name = "Carry"
		bd.position = Vector3(0, 0.03, -0.04)
		bd.rotation = Vector3(0, 0, PI / 2)
		var tail := MeshInstance3D.new()
		var tm := BoxMesh.new()
		tm.size = Vector3(0.05, 0.18, 0.004)
		tail.mesh = tm
		tail.material_override = bd.material_override
		tail.position = Vector3(0, -0.1, 0.02)
		bd.add_child(tail)
		return bd
	elif carry == "shell":
		# a red shotgun shell with a brass base
		var sh := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.0105
		cm.bottom_radius = 0.0105
		cm.height = 0.065
		cm.radial_segments = 8
		sh.mesh = cm
		sh.material_override = Game.color_mat(Color(0.7, 0.12, 0.08))
		sh.name = "Carry"
		sh.position = Vector3(0, 0.02, -0.04)
		sh.rotation = Vector3(PI / 2, 0, 0)
		var base := MeshInstance3D.new()
		var bm := CylinderMesh.new()
		bm.top_radius = 0.011
		bm.bottom_radius = 0.011
		bm.height = 0.015
		bm.radial_segments = 8
		base.mesh = bm
		base.material_override = Game.color_mat(Color(0.75, 0.6, 0.25))
		base.position = Vector3(0, -0.035, 0)
		sh.add_child(base)
		return sh
	elif carry != "":
		var m := Game.model(carry)
		m.name = "Carry"
		return m
	return null

func _reload_hand(carry: String) -> Node3D:
	if _rl_hand == null:
		_rl_hand = Game.model("hand_l")
		Game.dress_hands(_rl_hand, merc.get("look", {}))
		_rl_hand.top_level = true
		cam.add_child(_rl_hand)
		_fp_all(_rl_hand)
	if carry != _rl_carry:
		_rl_carry = carry
		for c in _rl_hand.get_children():
			if c.name.begins_with("Carry"):
				c.queue_free()
		var cm0 := make_carry(carry)
		if cm0:
			_rl_hand.add_child(cm0)
			# (0.57) the gun's own magazine in the hand, where its box model sits
			var gmag := _vm_part("Mag") as MeshInstance3D
			if gmag and gmag.mesh and carry == String(Game.ITEMS.get(item_in("rh").get("id", ""), {}).get("ammo", "-")):
				var c0 := _mesh_center(cm0)
				var mm := MeshInstance3D.new()
				mm.name = "CarryMag"
				mm.mesh = gmag.mesh
				for si in gmag.get_surface_override_material_count():
					mm.set_surface_override_material(si, gmag.get_surface_override_material(si))
				var sc := gmag.global_transform.basis.get_scale()
				var hb := _rl_hand.global_transform
				var b0 := (hb.basis.inverse() * cm0.global_transform.basis).orthonormalized().scaled(sc)
				var local_c := hb.affine_inverse() * c0 if c0 != Vector3.INF else Vector3.ZERO
				mm.transform = Transform3D(b0, local_c - b0 * gmag.get_aabb().get_center())
				_rl_hand.add_child(mm)
				cm0.queue_free()
		_fp_all(_rl_hand)
	return _rl_hand

## Zip open, then the hand rummages.
func _pack_sounds() -> void:
	Game.play_at(mission, "backpack_zip", global_position + Vector3.UP, -6)
	get_tree().create_timer(0.5).timeout.connect(func(): if is_instance_valid(self) and busy > 0: Game.play_at(mission, "backpack_rummage", global_position + Vector3.UP, -6))

## The backpack swung round to the front while digging in it (first person).
var _pack_node: Node3D
var _pack_t := 0.0
func _vm_pack(on: bool, delta: float) -> void:
	_pack_t = move_toward(_pack_t, 1.0 if on else 0.0, delta * 4.0)
	if _pack_t <= 0.0:
		if _pack_node:
			_pack_node.visible = false
		return
	if _pack_node == null:
		_pack_node = Node3D.new()
		var dark := Game.color_mat(Color(0.2, 0.21, 0.18))
		var inner := Game.color_mat(Color(0.55, 0.55, 0.5))
		for part in [[Vector3(0.36, 0.13, 0.26), Vector3.ZERO, dark], [Vector3(0.33, 0.01, 0.23), Vector3(0, 0.066, 0), inner],
				[Vector3(0.36, 0.25, 0.02), Vector3(0, 0.18, 0.13), dark], [Vector3(0.33, 0.23, 0.01), Vector3(0, 0.18, 0.118), inner]]:
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = part[0]
			mi.mesh = bm
			mi.material_override = part[2]
			mi.position = part[1]
			_pack_node.add_child(mi)
		cam.add_child(_pack_node)
		_fp_all(_pack_node)
	_pack_node.visible = true
	var k := smoothstep(0.0, 1.0, _pack_t)
	_pack_node.position = Vector3(0.0, -0.75, -0.3).lerp(Vector3(0.0, -0.29, -0.42), k)
	_pack_node.rotation = Vector3(0.75, 0, 0)

## Returns [position offset, rotation offset] for the gun, and moves slide, magazine,
## barrel and the reloading hand.
var _fp_dip := 0.0
var _fp_vr := false
var _fp_hidden := false
var _rl_pack_frac := 0.0      # a reload from the pack: the share of its time spent digging
var _fp_pack_phase := -1
var _vm_base_now := Vector3.ZERO
func _reload_anim(delta: float, rid: String, reloading: bool) -> Array:
	_sg_pump_tick(delta, rid, reloading)
	if _fp_hidden:
		# (a "hands only" clip hid the gun last frame: back, unless it goes on below)
		_fp_hidden = false
		var wn0 := gun.get_node_or_null("Weapon") as Node3D
		if wn0:
			wn0.visible = true
	var dp := Vector3.ZERO
	var dr := Vector3.ZERO
	var hand_on := false
	var hand_at := Vector3.ZERO
	var hand_rot := Vector3(0.7, 0.0, 0.0)
	var ph := 1.0 - busy / busy_total if busy_total > 0 else 0.0
	# an animation made in the Dílna (Animace z očí) for this gun wins over the hand-written ones
	var fact := ""
	if reloading:
		fact = "reload1" if busy_text.begins_with("Přebíjím po") else "reload"
	elif busy > 0 and busy_stand and busy_text.begins_with("Hrabu"):
		fact = "dig"
	elif busy > 0 and (busy_text.begins_with("Ošetřuji") or busy_text.begins_with("Obvazuji")):
		fact = "heal"
	elif busy > 0 and busy_text.begins_with("Házím"):
		fact = "throw"
	# (0.57) a reload Ari recorded in VR (tools/vr_nahravani.bat, "zdroj": "vr") plays as it was
	# moved - the gun follows it exactly, without the usual smoothing
	# (reloads, digging in the backpack, the medkit, a grenade: anything recorded there)
	_fp_vr = false
	if reloading and fact == "reload" and _rl_pack_frac > 0.0:
		var dclip := _fp_find("dig", rid)
		var rclip := _fp_find("reload", rid)
		if dclip.get("zdroj", "") == "vr" and rclip.get("zdroj", "") == "vr":
			_fp_dip = 0.0
			_fp_vr = true
			if ph < _rl_pack_frac:
				_vm_pack(true, delta)
				if _fp_pack_phase != 0:
					_fp_pack_phase = 0
					_fp_last = -1.0
				return _fp_clip_anim(dclip, ph / _rl_pack_frac)
			_vm_pack(false, delta)
			if _fp_pack_phase != 1:
				_fp_pack_phase = 1
				_fp_last = -1.0
			_fp_find("reload", rid)      # (the borrowed clip's ammo swap, again)
			return _fp_clip_anim(rclip, (ph - _rl_pack_frac) / (1.0 - _rl_pack_frac))
	if not reloading:
		_rl_pack_frac = 0.0
		_fp_pack_phase = -1
	# 0.62: a blow from the eyes recorded in VR (fp_strike_<item>): the whole swing as it was moved,
	# within the blow's own time (the hand-written swings below stay for what has none)
	_fp_strike_vr = false
	if fact == "" and _swing > 0.0 and not _swing_left and _swing_kind == 7:
		var srid := _strike_item()
		var sclip := _strike_clip(srid)
		if sclip.get("zdroj", "") == "vr":
			_fp_dip = 0.0
			_fp_vr = true
			_fp_strike_vr = true
			if _swing >= 0.999:
				_fp_last = -1.0
			# only this blow's part of the clip; a blow from the middle of a blade's clip eases out
			# of the rest pose and back into it
			var sph := 1.0 - _swing
			var st: float = lerpf(_strike_seg.x, _strike_seg.y, sph)
			var res := _fp_clip_anim(sclip, st / maxf(float(sclip.get("delka", 1.0)), 0.01))
			var melee: bool = Game.ITEMS.get(srid, {}).get("type", "") == "melee"
			var info := _strike_info(sclip, melee)
			var env := 1.0
			if melee:
				env = smoothstep(0.0, 0.18, sph) * (1.0 - smoothstep(0.82, 1.0, sph))
			# (Ari) the left hand stays where it holds the gun (a pistol: both hands on it); with a
			# blade it stays out of the picture (in the headset it wandered up to the face)
			_fp_hand_busy = false
			if _rl_hand:
				_rl_hand.visible = false
			res[0] *= env
			res[1] *= env
			# (Ari) in the headset the hand drew back close to the face - on the screen that fills
			# the view: towards the eye the gun comes only a third as far
			var o: Vector3 = res[0]
			if o.z > 0.0:
				o.z *= STRIKE_NEAR
			res[0] = o
			# (Ari) a butt stroke goes further out from the body than it felt in the headset (a blade a
			# little less: its raise came right up to the face)
			var reach := _strike_reach(AnimClips.xform(sclip, "zbran", st)) / float(info["peak"])
			res[0] += STRIKE_PUSH * (0.8 if melee else 1.0) * smoothstep(0.0, 1.0, clampf(reach, 0.0, 1.0))
			return res
	if fact != "":
		var vclip := _fp_find(fact, rid)
		if vclip.get("zdroj", "") == "vr":
			_fp_dip = 0.0
			_fp_vr = true
			_vm_pack(fact == "dig", delta)
			return _fp_clip_anim(vclip, ph)
	# 0.57 (reset after Ari): every reload in the eyes' view is the gun lowered out of sight and
	# back up - the reload itself the others see from outside (Mixamo)
	_fp_dip = move_toward(_fp_dip, 1.0 if reloading and (busy > 0.22 or busy_text.begins_with("Přebíjím po")) else 0.0, delta * 4.5)
	if _fp_dip > 0.0 or reloading:
		_vm_pack(false, delta)
		_fp_hand_busy = false
		for pn in _fp_parts:
			var pp0 := _vm_part(pn)
			if pp0:
				pp0.transform = pp0.get_meta("rest")
				pp0.visible = true
		_fp_parts.clear()
		_fp_last = -1.0
		if _rl_hand:
			_rl_hand.visible = false
		var kd := smoothstep(0.0, 1.0, _fp_dip)
		return [(Vector3(0.22, -0.75, -0.28) - _vm_base_now) * kd, Vector3(-0.9, 0.35, 0.25) * kd]
	var fclip := _fp_find(fact, rid) if fact != "" else {}
	if not fclip.is_empty():
		_vm_pack(fact == "dig", delta)
		return _fp_clip_anim(fclip, ph)
	_fp_hand_busy = false
	if not _fp_parts.is_empty():
		for pn in _fp_parts:
			var pp := _vm_part(pn)
			if pp:
				pp.transform = pp.get_meta("rest")
				pp.visible = true
		_fp_parts.clear()
		_fp_last = -1.0
	if rid == "pistol":
		var slide := _vm_part("Slide")
		var mag := _vm_part("Mag")
		var down := Vector3(0, -0.969, 0.247)      # along the grip, out of the gun
		var mag_off := 0.0
		var slide_back := _vm_kick * 0.02          # the slide also kicks back on every shot
		if reloading:
			var tilt := smoothstep(0.0, 0.12, ph) * (1.0 - smoothstep(0.55, 0.64, ph))
			var side := smoothstep(0.55, 0.66, ph) * (1.0 - smoothstep(0.86, 0.98, ph))
			dp = Vector3(-0.13, 0.17, -0.06) * tilt + Vector3(-0.12, 0.12, -0.1) * side
			dr = Vector3(0.12, 0.3, 0.45) * tilt + Vector3(0.05, -0.1, 0.95) * side
			# old magazine drops (0.12-0.25), gun empty, the new one goes in (0.38-0.55)
			if ph < 0.12: mag_off = 0.0
			elif ph < 0.25: mag_off = smoothstep(0.12, 0.25, ph) * 0.18
			elif ph < 0.38: mag_off = 1.0
			elif ph < 0.55: mag_off = 0.11 * (1.0 - smoothstep(0.42, 0.55, ph))
			if mag:
				mag.visible = mag_off < 0.9
			# the left hand: up from below with the spare (0.22-0.38), pushes it in, then racks
			if ph > 0.2 and ph < 0.58 and mag and slide:
				hand_on = true
				var mrest: Transform3D = mag.get_meta("rest")
				var bottom: Vector3 = gun.global_transform * (mrest.origin + down * (0.05 + maxf(mag_off, 0.11 if ph < 0.38 else mag_off)))
				var from_below: Vector3 = cam.global_transform * Vector3(-0.08, -0.5, -0.35)
				hand_at = from_below.lerp(bottom, smoothstep(0.2, 0.36, ph))
				_reload_hand("pistol_mag" if ph < 0.38 else "")
			elif ph > 0.62 and ph < 0.92 and slide:
				hand_on = true
				var top: Vector3 = slide.global_transform * Vector3(0, 0.03, -0.01)
				var from_side: Vector3 = cam.global_transform * Vector3(-0.3, -0.3, -0.3)
				hand_at = from_side.lerp(top, smoothstep(0.62, 0.7, ph)).lerp(from_side, smoothstep(0.84, 0.92, ph))
				hand_rot = Vector3(0.0, -0.3, 0.2)
				_reload_hand("")
				slide_back = 0.04 * smoothstep(0.7, 0.78, ph) * (1.0 - smoothstep(0.8, 0.82, ph))
			# sounds on the beats of the video: magazine seated, slide released
			if _rl_last < 0.52 and ph >= 0.52:
				pass      # (the magazine sounds come from the reload itself)
			if _rl_last < 0.8 and ph >= 0.8:
				Game.play_ui(self, "pistol_slide", -4)
			_rl_last = ph
		elif mag:
			mag.visible = true
			_rl_last = 0.0
		if mag:
			var r0: Transform3D = mag.get_meta("rest")
			mag.position = r0.origin + down * clampf(mag_off, 0.0, 0.2)
		if slide:
			var s0: Transform3D = slide.get_meta("rest")
			slide.position = s0.origin + Vector3(0, 0, slide_back)
	elif rid == "shotgun":
		var single2 := reloading and busy_text.begins_with("Přebíjím po")
		_sg_roll = move_toward(_sg_roll, 1.0 if single2 else 0.0, delta * 5.0)
		var o2 := smoothstep(0.0, 1.0, _sg_roll)
		# the gun rolls onto its side (loading port up to the hand), muzzle a little down
		dp = Vector3(-0.06, 0.03, 0.02) * o2
		dr = Vector3(-0.15, 0.25, 1.1) * o2
		if single2 and _sg_roll > 0.6:
			hand_on = true
			var port: Vector3 = gun.global_transform * Vector3(0.0, -0.06, -0.12)
			var from_belt: Vector3 = cam.global_transform * Vector3(-0.12, -0.5, -0.25)
			hand_at = from_belt.lerp(port, smoothstep(0.05, 0.5, ph)).lerp(from_belt, smoothstep(0.75, 1.0, ph))
			hand_rot = Vector3(0.9, -0.3, 1.0)
			_reload_hand("shell" if ph < 0.65 else "")
			if _rl_last < 0.55 and ph >= 0.55:
				Game.play_ui(self, "shell_insert", -6)
			_rl_last = ph
			if ph < 0.05:
				_rl_last = 0.0
		elif _sg_was and not single2:
			Game.play_ui(self, "shotgun_pump", -4)     # the pump racked at the end
		_sg_was = single2
	elif rid == "magnum":
		var barrel := _vm_part("Barrel")
		var single := reloading and busy_text.begins_with("Přebíjím po")
		if single and not _rev_was:
			_rev_was = true
			_eject_empties()
		if single:
			_rev_open = minf(1.0, _rev_open + delta * 4.0)
			_rev_closing = 0.0
		elif _rev_was:
			_rev_was = false
			_rev_closing = 0.35
			Game.play_ui(self, "revolver_close", -2)      # snapped shut
		if _rev_closing > 0.0:
			_rev_closing -= delta
			_rev_open = maxf(0.0, _rev_open - delta * 6.0)
		var o := smoothstep(0.0, 1.0, _rev_open)
		dp = Vector3(-0.1, 0.08, -0.07) * o
		dr = Vector3(0.75, 0.35, 0.25) * o + Vector3(0.25, 0, 0) * (_rev_closing / 0.35 if _rev_closing > 0 else 0.0)
		if barrel:
			var b0: Transform3D = barrel.get_meta("rest")
			barrel.transform = b0 * Transform3D(Basis(Vector3.RIGHT, -1.1 * o), Vector3.ZERO)
			if single and _rev_open >= 1.0:
				# one round: the hand brings it from the belt and pushes it into a chamber
				hand_on = true
				var chamber: Vector3 = barrel.global_transform * Vector3(0.012, 0.019, 0.07) + cam.global_transform.basis * Vector3(-0.03, -0.045, 0.03)
				var from_low: Vector3 = cam.global_transform * Vector3(-0.15, -0.45, -0.3)
				hand_at = from_low.lerp(chamber, smoothstep(0.0, 0.55, ph)).lerp(from_low, smoothstep(0.85, 1.0, ph))
				hand_rot = Vector3(0.4, -0.2, 0.0)
				_reload_hand("round" if ph < 0.8 else "")
	# digging in the backpack (it comes round to the front, the hand rummages in it) and
	# bandaging (a roll of bandage wound round and round) - after Ari's videos
	var digging := busy > 0 and busy_stand and busy_text.begins_with("Hrabu")
	var wrapping := busy > 0 and (busy_text.begins_with("Ošetřuji") or busy_text.begins_with("Obvazuji"))
	_vm_pack(digging, delta)
	if digging and _pack_node:
		hand_on = true
		var tt := Time.get_ticks_msec() / 1000.0
		hand_at = _pack_node.global_transform * Vector3(sin(tt * 5.0) * 0.07, 0.06 + absf(sin(tt * 3.3)) * 0.06, cos(tt * 4.1) * 0.04)
		hand_rot = Vector3(1.3, 0.2, 0.3)
		_reload_hand("medkit" if ph > 0.75 else "")
	elif wrapping:
		hand_on = true
		var tw := Time.get_ticks_msec() / 1000.0 * 6.5
		hand_at = cam.global_transform * Vector3(-0.02 + cos(tw) * 0.07, -0.26 + sin(tw) * 0.05, -0.36)
		hand_rot = Vector3(0.6, 0.3 * sin(tw), 0.8)
		_reload_hand("bandage")
	if _rl_hand:
		_rl_hand.visible = hand_on
		if hand_on:
			_rl_hand.global_position = hand_at
			_rl_hand.global_transform.basis = cam.global_transform.basis * Basis.from_euler(hand_rot)
	return [dp, dr]

## A Dílna animation in the eyes view: the gun's offset, its parts, the free hand, sounds.
var _fp_parts := {}
var _fp_last := -1.0
var _fp_hand_busy := false
func _fp_clip_anim(clip: Dictionary, ph: float) -> Array:
	var t := clampf(ph, 0.0, 1.0) * float(clip.get("delka", 1.0))
	if t < _fp_last:
		_fp_last = -1.0
	for e in AnimClips.events_between(clip, _fp_last, t):
		var ev := String(e)
		if ev.begins_with("zvuk:"):
			Game.play_ui(self, ev.substr(5), -4)
		elif ev == "vyhodit:zasobnik":
			_drop_mag()
		elif ev == "vyhodit:nabojnice":
			_eject_empties()
	_fp_last = t
	if clip.get("jen_ruce", false):
		# (VR, "hands only": bandaging, the backpack - the gun goes out of the picture, the right
		# hand alone follows the gun's track, the left one its own)
		var wn := gun.get_node_or_null("Weapon") as Node3D
		if wn:
			wn.visible = false
			_fp_hidden = true
	if busy_text.begins_with("Házím") and Game.ITEMS.get(item_in("rh").get("id", ""), {}).get("type", "") != "weapon":
		# (Ari) a grenade held in the right hand: once the left hand has taken it to throw, the
		# right one has it no more
		var took := false
		for e in clip.get("udalosti", []):
			if float(e["t"]) <= t and String(e["typ"]).begins_with("drzi:") and String(e["typ"]) != "drzi:":
				took = true
		var wn2 := gun.get_node_or_null("Weapon") as Node3D
		if took and wn2:
			wn2.visible = false
			_fp_hidden = true
	var g := AnimClips.xform(clip, "zbran", t)
	for name in clip.get("stopy", {}):
		if name == "zbran" or name == "ruka":
			continue
		var part := _vm_part(name)
		if part:
			part.transform = (part.get_meta("rest") as Transform3D) * AnimClips.xform(clip, name, t)
			_fp_parts[name] = true
	var mag := _vm_part("Mag")
	if mag:
		var vis := true
		for e in clip.get("udalosti", []):
			if float(e["t"]) <= t + 0.0001:
				if String(e["typ"]) == "skryt:Mag": vis = false
				elif String(e["typ"]) == "ukazat:Mag": vis = true
		mag.visible = vis
		_fp_parts["Mag"] = true
		var xm := _vm_part("Part_zasobnik")      # (the longer magazine, a part: it goes with it)
		if xm:
			xm.visible = vis
			_fp_parts["Part_zasobnik"] = true
	_fp_hand_busy = AnimClips.hand_free(clip, t)
	_fp_snap_clip = clip
	_fp_snap_t = t
	if _fp_hand_busy:
		var h := AnimClips.xform(clip, "ruka", t)
		var cr := String(AnimClips.last_event(clip, "drzi", t))
		_reload_hand(String(_fp_carry_swap.get(cr, cr)))
		_rl_hand.visible = true
		_rl_hand.global_transform = Transform3D(cam.global_transform.basis * h.basis, cam.global_transform * h.origin)
	elif _rl_hand:
		_rl_hand.visible = false
	return [g.origin, g.basis.get_euler()]

## (0.57, Ari) The shotgun's pump: after the shells are in (and after a shot), the left hand racks
## the forend back and forth - the "Pump" piece of the gun and the hand together.
var _sg_pump_t := 0.0
var _sg_loading := false
var _sg_after := 0.0
const SG_PUMP := 0.42       # s
const SG_PUMP_LEN := 0.075  # m
func _sg_pump_tick(delta: float, rid: String, reloading: bool) -> void:
	if rid != "shotgun":
		_sg_loading = false
		_sg_pump_t = 0.0
		return
	var loading := reloading and busy_text.begins_with("Přebíjím po")
	# (between two shells the loading stops for a moment: the pump only once it stays stopped)
	if loading:
		_sg_loading = true
		_sg_after = 0.0
	elif _sg_loading:
		_sg_after += delta
		if _sg_after > 0.12:
			_sg_loading = false
			if _sg_pump_t <= 0.0:
				_sg_pump_t = SG_PUMP
				Game.play_ui(self, "shotgun_pump", -4)
	var off := 0.0
	if _sg_pump_t > 0.0:
		_sg_pump_t = maxf(0.0, _sg_pump_t - delta)
		off = SG_PUMP_LEN * sin(PI * (1.0 - _sg_pump_t / SG_PUMP))
	var pump := _vm_part("Pump")
	if pump:
		pump.position = (pump.get_meta("rest") as Transform3D).origin + Vector3(0, 0, off)
	var g2 := gun.get_node_or_null("GripTwo")
	if g2:
		var hl := g2.find_child("HandL", true, false) as Node3D
		if hl and hl.has_meta("tuned"):
			hl.transform = Transform3D(Basis(), Vector3(0, 0, off)) * (hl.get_meta("tuned") as Transform3D)

## (0.57) A gun without its own eyes'-view animation borrows one from a gun handled the same way
## (the plasma pistol reloads like the pistol); what the hand brings is then this gun's own ammo.
const FP_CLIP_LIKE := {"plasma_pistol": "pistol"}
var _fp_carry_swap := {}
func _fp_find(fact: String, rid: String) -> Dictionary:
	var c := AnimClips.find("fp", fact, rid)
	_fp_carry_swap = {}
	if c.is_empty() and FP_CLIP_LIKE.has(rid):
		var other: String = FP_CLIP_LIKE[rid]
		c = AnimClips.find("fp", fact, other)
		if not c.is_empty():
			_fp_carry_swap = {String(Game.ITEMS[other].get("ammo", "")): String(Game.ITEMS[rid].get("ammo", ""))}
	return c

## (0.57) The free hand meets the magazine well: around the moment the old magazine comes out
## and the new one goes in, the hand is pulled so the magazine it holds sits where the gun's
## own magazine is (in VR there is nothing to feel, so the recorded hand misses by a few cm).
var _fp_snap_clip := {}
var _fp_snap_t := 0.0
const SNAP_IN := 0.6       # clip seconds the hand is drawn in before the moment
const SNAP_OUT := 0.35     # and let go after it
func _fp_hand_snap() -> void:
	var clip := _fp_snap_clip
	_fp_snap_clip = {}
	if clip.is_empty() or not _fp_hand_busy or _rl_hand == null or not _rl_hand.visible:
		return
	var mag := _vm_part("Mag")
	if mag == null:
		return
	var t := _fp_snap_t
	var w := 0.0
	for e in clip.get("udalosti", []):
		var ty := String(e["typ"])
		if ty != "skryt:Mag" and ty != "ukazat:Mag":
			continue
		var ta := float(e["t"])
		var we := smoothstep(ta - SNAP_IN, ta, t) if t <= ta else 1.0 - smoothstep(ta, ta + SNAP_OUT, t)
		w = maxf(w, we)
	if w <= 0.0:
		return
	var carry: Node3D = null
	for c in _rl_hand.get_children():
		if c.name.begins_with("Carry") and not c.is_queued_for_deletion():
			carry = c
	var want := _mesh_center(mag)
	var have := Vector3.INF
	if carry:
		have = _mesh_center(carry)
	else:
		# reaching for the magazine still in the gun: where the hand will hold it
		var nc := String(AnimClips.last_event(clip, "drzi", t + SNAP_IN))
		have = _rl_hand.global_transform * _carry_center(String(_fp_carry_swap.get(nc, nc)))
	if want == Vector3.INF or have == Vector3.INF:
		return
	_rl_hand.global_position += (want - have) * w

## Where a carried thing's middle sits in the free hand (hand space); worked out once per thing.
var _carry_c := {}
func _carry_center(carry: String) -> Vector3:
	if carry == "":
		return Vector3(0.0, 0.0, -0.06)
	if not _carry_c.has(carry):
		var cm := make_carry(carry)
		var c := Vector3(0.0, 0.0, -0.06)
		if cm:
			var holder := Node3D.new()
			add_child(holder)
			holder.add_child(cm)
			holder.global_transform = Transform3D()
			var mc := _mesh_center(cm)
			if mc != Vector3.INF:
				c = mc
			holder.queue_free()
		_carry_c[carry] = c
	return _carry_c[carry]

## The middle of what a node shows (its meshes' boxes), in the world; INF if nothing.
static func _mesh_center(n: Node3D) -> Vector3:
	var box := AABB()
	var any := false
	var list: Array = [n]
	while not list.is_empty():
		var c: Node = list.pop_back()
		list.append_array(c.get_children())
		if c is MeshInstance3D and (c as MeshInstance3D).mesh:
			var mi := c as MeshInstance3D
			var b := mi.global_transform * mi.get_aabb()
			box = b if not any else box.merge(b)
			any = true
	return box.get_center() if any else Vector3.INF

## The revolver breaks open: the empties fall out.
func _eject_empties() -> void:
	var barrel := _vm_part("Barrel")
	if barrel == null or not is_inside_tree():
		return
	Game.play_at(mission, "revolver_open", global_position + Vector3.UP, -2)
	get_tree().create_timer(0.25).timeout.connect(func(): if is_instance_valid(self): Game.play_at(mission, "casings", global_position, -6))
	for i in 5:
		var b := RigidBody3D.new()
		b.collision_layer = 0
		b.collision_mask = 1
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(0.01, 0.01, 0.03)
		cs.shape = sh
		b.add_child(cs)
		b.add_child(Game.model("round"))
		mission.add_child(b)
		b.global_position = barrel.global_transform * Vector3(randf_range(-0.01, 0.01), 0.02, 0.05)
		b.linear_velocity = velocity + Vector3(randf_range(-0.4, 0.4), -0.5, randf_range(-0.2, 0.4))
		b.angular_velocity = Vector3(randf_range(-8, 8), randf_range(-8, 8), 0)
		get_tree().create_timer(12.0).timeout.connect(b.queue_free)

func _drop_mag() -> void:
	if gun == null or not is_inside_tree():
		return
	var m := RigidBody3D.new()
	m.collision_layer = 0
	m.collision_mask = 1
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(0.03, 0.12, 0.05)
	cs.shape = sh
	m.add_child(cs)
	# (0.57) the gun's own magazine falls (a copy of it), not a black box
	var gmag := _vm_part("Mag") as MeshInstance3D
	var at := gun.global_transform * Transform3D(Basis(), Vector3(0, -0.1, 0))
	if gmag and gmag.mesh:
		var mi := MeshInstance3D.new()
		mi.mesh = gmag.mesh
		mi.material_override = unclip(gmag.material_override)
		for si in gmag.get_surface_override_material_count():
			mi.set_surface_override_material(si, unclip(gmag.get_surface_override_material(si)))
		mi.layers = 1
		m.add_child(mi)
		at = gmag.global_transform
		var sc := at.basis.get_scale()
		mi.transform = Transform3D(Basis.from_scale(sc), -gmag.get_aabb().get_center() * sc)
	else:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = sh.size
		mi.mesh = bm
		mi.material_override = Game.color_mat(Color(0.06, 0.06, 0.065))
		m.add_child(mi)
	mission.add_child(m)
	m.global_transform = Transform3D(at.basis.orthonormalized(), at.origin if not (gmag and gmag.mesh) else gmag.global_transform * gmag.get_aabb().get_center())
	m.linear_velocity = velocity + Vector3(0, -1, 0)
	get_tree().create_timer(20.0).timeout.connect(m.queue_free)
	Game.play_at(mission, "clink", m.global_position, -10)

# ---- grenades and flares -----------------------------------------------------------------
func _throw(kind: String, from_slot := "") -> void:
	var slot := from_slot
	if slot == "":
		slot = find_item(func(it): return it["id"] == kind)
	if slot == "":
		mission.hud.message("Nemáš: %s" % Game.ITEMS[kind]["name"], 1.5)
		return
	var t := 0.4 if (slot == "lh" or slot == "rh") else Game.fetch_time(kind, slot) + 0.3
	if kind == "mine":
		t += 1.4 * Game.part_mult("mine", "build", merc)      # (0.80) the Claymore: legs into the ground, aim it, run the tripwire out (Rychloupínací nožky: faster)
	busy_stand = slot.begins_with("p")
	_start_busy(t, "Házím" if kind != "mine" else "Stavím Claymore", func():
		busy_stand = false
		if not inv.has(slot):
			return
		inv.erase(slot)
		_update_held()
		var dir := -cam.global_transform.basis.z
		var from := cam.global_position + dir * 0.5
		var v := dir * 13.0 + Vector3.UP * 3.0
		if Game.has_talent(merc, "granatnik"):
			v = dir * 19.0 + Vector3.UP * 4.0
		if kind == "mine":
			v = Vector3(dir.x, 0, dir.z).normalized() * 1.6 + Vector3.UP * 0.6
		if kind in ["grenade", "plasma_grenade"]:
			say("grenade", 0.8)
		_spawn_throwable.rpc(kind, from, v, name))

## (debug mode) everything back to full: health, stamina, fear, bleeding, every magazine in hand.
func debug_refill() -> void:
	hp = max_hp
	wounded = false
	stamina = 100.0
	stress = 0.0
	bleeding = 0.0
	for s in inv:
		var it: Dictionary = inv[s]
		if it.has("loaded") and Game.ITEMS.get(it["id"], {}).get("type", "") == "weapon":
			it["loaded"] = Game.mag_size(it["id"], merc)
			it.erase("drained")

## (0.80) 9: set the ST-01 down a step in front, facing where you look (it guards ±60° from there).
func _place_sentry() -> void:
	var slot := find_item(func(it): return it["id"] == "sentry")
	if slot == "":
		mission.hud.message("Nemáš: %s" % Game.ITEMS["sentry"]["name"], 1.5)
		return
	if prone or downed:
		return
	busy_stand = true
	_start_busy(Game.fetch_time("sentry", slot) + 2.2, "Stavím věž", func():
		busy_stand = false
		if not inv.has(slot) or inv[slot].get("id", "") != "sentry":
			return
		var it: Dictionary = inv[slot]
		var dir := -cam.global_transform.basis.z
		dir = Vector3(dir.x, 0, dir.z)
		if dir.length() < 0.01:
			dir = -global_transform.basis.z
		dir = dir.normalized()
		var at := global_position + dir * 0.9
		# not into a wall: then right at the feet
		var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 0.5, 0), at + Vector3(0, 0.5, 0), Game.WORLD)
		q.exclude = [get_rid()]
		if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			at = global_position + dir * 0.35
		inv.erase(slot)
		_update_held()
		mission.req_sentry.rpc_id(1, at, dir, String(name), int(it.get("rounds", -1)), String(it.get("kind", "rifle")))
		say("set", 0.7))

## F at a turret: top it up with what it fires, or (full / nothing to top it up with) fold it up.
func sentry_action(s: Node) -> String:
	var am: String = s.ammo_item()
	if am != "" and s.ammo < s.ammo_max() and find_item(func(it): return it["id"] == am) != "":
		return "reload"
	return "fold"

func _use_sentry(s: Node) -> void:
	if sentry_action(s) == "reload":
		var am: String = s.ammo_item()
		var slot := find_item(func(it): return it["id"] == am)
		_start_busy(1.6, "Doplňuji věž", func():
			if not inv.has(slot) or inv[slot].get("id", "") != am or not is_instance_valid(s):
				return
			var r := int(inv[slot].get("rounds", Game.ITEMS[am].get("rounds", 20)))
			inv.erase(slot)
			_update_held()
			s.req_reload.rpc_id(1, r))
		return
	_start_busy(2.0, "Skládám věž", func():
		if is_instance_valid(s):
			s.req_pickup.rpc_id(1, String(name)))

## Host -> owner: something handed back (a folded turret): into the pack, or on the ground.
@rpc("any_peer", "call_local", "reliable")
func _got_item(item: Dictionary) -> void:
	if not multiplayer.get_remote_sender_id() in [0, 1]:
		return
	var pid: String = item["id"]
	for s in ["back", "side", "b0", "b1", "b2", "b3"] + Game.pack_slots():
		if not inv.has(s) and Game.slot_refuse(s, pid, inv) == "":
			inv[s] = item
			if not s.begins_with("p"):
				item["home"] = s
			_update_held()
			mission.hud.message("Věž složená: %s." % Game.ITEMS[pid]["name"], 1.5)
			return
	mission.drop_item(item, global_position + Vector3(0, 0.3, 0))
	mission.hud.message("Nemáš kam věž dát - leží na zemi.", 1.8)

## G: the grenade at hand - in the hand, then on the belt (left to right: a frag or a smoke one,
## whichever is there), only then one dug out of the pack. H: always a smoke one.
func _throw_belt_grenade() -> void:
	for slot in ["rh", "lh", "b0", "b1", "b2", "b3"]:
		var id: String = item_in(slot).get("id", "")
		if id == "grenade" or id == "smoke_grenade" or id == "plasma_grenade":
			_throw(id, slot)
			return
	for id in ["grenade", "plasma_grenade", "smoke_grenade"]:
		if find_item(func(it): return it["id"] == id) != "":
			_throw(id)
			return
	mission.hud.message("Nemáš granát", 1.5)

@rpc("any_peer", "call_local", "reliable")
func _spawn_throwable(kind: String, from: Vector3, vel: Vector3, thrower: String) -> void:
	var rb := RigidBody3D.new()
	rb.collision_layer = 8
	rb.collision_mask = 1
	rb.mass = 0.5
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.08
	cs.shape = sh
	rb.add_child(cs)
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.08; sm.height = 0.16
	mi.mesh = sm
	rb.add_child(mi)
	# (Ari 2026-11-13: the flare "burned out like a firecracker") - an 8 cm ball thrown at 13 m/s
	# went through a thin floor in one physics step and fell under the map (in the base test 4.8 km
	# down in a minute); on open ground it rolled on for 15-20 m. Now continuous collision, a guard
	# that catches it on the surface it passed through, and the flare (a stick, it does not roll)
	# stops where it lands - at the same spot for everybody in co-op (the thrower sends it).
	_throw_n += 1
	rb.name = "Thrown_%s_%d" % [thrower, _throw_n]
	rb.continuous_cd = true
	if kind == "flare":
		var pm := PhysicsMaterial.new()
		pm.friction = 1.0
		pm.bounce = 0.1
		rb.physics_material_override = pm
		rb.linear_damp = 0.8
		rb.angular_damp = 6.0
	mission.add_child(rb)
	rb.global_position = from
	rb.linear_velocity = vel
	_guard_throwable(rb, kind)
	if kind == "smoke_grenade":
		mi.material_override = Game.color_mat(Color(0.45, 0.46, 0.44))
		get_tree().create_timer(1.5).timeout.connect(func():
			if is_instance_valid(rb):
				Game.play_at(mission, "smoke_pop", rb.global_position, -2)
				mission.add_smoke(rb.global_position)
				get_tree().create_timer(2.0).timeout.connect(rb.queue_free))
		return
	if kind == "mine":
		mi.visible = false
		var mm := Game.model("mine")
		rb.add_child(mm)
		mm.position.y = -0.05
		mm.rotation.y = atan2(-vel.x, -vel.z)
		get_tree().create_timer(1.2).timeout.connect(func():
			if is_instance_valid(rb):
				var p := rb.global_position
				rb.queue_free()
				mission.add_mine(p, thrower, vel)
				say("set", 0.7))
		return
	if kind == "flare":
		rb.add_to_group("flare")      # (a Ještěřan close to it is dazzled)
		mi.material_override = Game.color_mat(Color(1.0, 0.62, 0.3), true)
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.78, 0.5)       # (FL-01: white-yellow to orange)
		l.light_energy = 2.5
		l.omni_range = 11.0
		rb.add_child(l)
		# struck, then it fizzes and burns as long as it lies there
		Game.play_at(mission, "flare_strike", from, -4)
		get_tree().create_timer(0.3).timeout.connect(func():
			if is_instance_valid(rb):
				mission.nvg_glare(rb.global_position, 12.0, 0.55))
		var burn := AudioStreamPlayer3D.new()
		var bst: AudioStreamWAV = (Game.sound("flare_burn") as AudioStreamWAV).duplicate()
		bst.loop_mode = AudioStreamWAV.LOOP_FORWARD
		bst.loop_begin = 0
		bst.loop_end = int(bst.get_length() * bst.mix_rate)
		burn.stream = bst
		burn.unit_size = 3.0
		burn.max_distance = 30.0
		burn.volume_db = -8.0
		burn.bus = "Ambient"
		rb.add_child(burn)
		get_tree().create_timer(1.2).timeout.connect(func(): if is_instance_valid(burn): burn.play())
		get_tree().create_timer(60.0).timeout.connect(func():
			if not is_instance_valid(rb):
				return
			# eyes used to the flare: when it dies the dark around it is darker for a while
			var me: Node3D = mission.hud.me() if mission and mission.hud else null
			if me and mission.phase() != "den" and me.global_position.distance_to(rb.global_position) < 7.0 and not mission.nvg_on:
				mission.hud.night_blind()
			rb.queue_free())
	else:
		# a frag grenade - or the plasma one (X-WEP-010): a PL-MAG burst in one go, a hotter, wider ball
		var pg := kind == "plasma_grenade"
		# (frag 0.72: 6.5 m instead of 5 m, a bigger fireball and it sets things alight more often)
		var R := 5.5 if pg else FRAG_R
		mi.material_override = Game.color_mat(Color(0.3, 0.9, 0.45), true) if pg else Game.color_mat(Color(0.25, 0.3, 0.2))
		rb.add_to_group("live_nade")      # (the aliens near by may see it and get out of the way)
		get_tree().create_timer(2.5).timeout.connect(func():
			if not is_instance_valid(rb):
				return
			var p := rb.global_position
			rb.queue_free()
			_explosion_fx(p, 1.0 if pg else 1.25)
			if pg:
				_plasma_burst_fx(p)
			if multiplayer.is_server():
				mission.noise(p, 40.0 if pg else 45.0)
				mission.blast_shock(p, 10.0 if pg else 12.0)
				mission.blast_breakables(p, 4.0 if pg else 5.5, 220.0 if pg else 160.0)
				if pg:
					mission.plasma_burst(p)
				else:
					# wood and crates around catch fire (each 40 %, at most 2), and the spot itself
					# often does too - nearly always by something that burns, now and then on bare ground
					var lit: int = mission.ignite_around(p, R, FRAG_FIRE_NEAR, 2)
					if randf() < (FRAG_FIRE_WOOD if lit > 0 or mission._flammable_near(p, R) else FRAG_FIRE_BARE):
						mission.ignite(p, 0.9)
				for a in mission.aliens():
					var d: float = a.global_position.distance_to(p)
					if pg:
						d = (a.global_position + Vector3(0, 0.9, 0)).distance_to(p + Vector3(0, 0.4, 0))
					if d < R and not a.dead:
						mission.hit_kind = "plasma" if pg else "explosion"
						if pg:
							# PG-01: the ball burns hardest at its heart and fades fast; a wall in the way takes most of it
							var dmg := 180.0 * pow(1.0 - d / R, 1.6) + 10.0
							if mission.blocked_from(p + Vector3(0, 0.4, 0), a.global_position + Vector3(0, 0.9, 0)):
								dmg *= 0.35
							a.damage(dmg, p, mission.actors.get_node_or_null(thrower))
							if a.dead:
								a.seared = true      # what the ball kills is cooked: no autopsy, its gun melted
						else:
							a.damage(90.0 * (1.0 - d / R) + 10.0, p, mission.actors.get_node_or_null(thrower))
						mission.hit_kind = ""
				for pl in mission.players():
					var d2: float = pl.global_position.distance_to(p)
					if d2 < R:
						var hurt := (80.0 if pg else 60.0) * (1.0 - d2 / R)
						if pg:
							hurt = 95.0 * pow(1.0 - d2 / R, 1.6)
							if mission.blocked_from(p + Vector3(0, 0.4, 0), pl.global_position + Vector3(0, 1.0, 0)):
								hurt *= 0.35
						pl.hurt.rpc_id(pl.get_multiplayer_authority(), hurt, p, false, "plasma" if pg else "blast"))

const FRAG_R := 6.5             # frag grenade blast radius (5.0 before 0.72)
const FRAG_FIRE_NEAR := 0.4     # each piece of wood/crate within the radius catches fire
const FRAG_FIRE_WOOD := 0.85    # a fire on the spot when something burnable is near (explode(): 0.75)
const FRAG_FIRE_BARE := 0.3     # ... and on bare ground (explode(): 0.12)

## A thrown thing that passed through a floor or a wall in one physics step goes back onto that
## surface (bounced off it, slower). A flare that has come to rest (or after 4 s) stays put: the
## thrower's game sends where it lies, the others put theirs there too.
func _guard_throwable(rb: RigidBody3D, kind: String) -> void:
	var prev := rb.global_position
	var still := 0.0
	var t := 0.0
	while is_instance_valid(rb) and not rb.freeze:
		await get_tree().physics_frame
		if not is_instance_valid(rb) or rb.freeze or not rb.is_inside_tree():
			return
		var dt := get_physics_process_delta_time()
		t += dt
		var cur := rb.global_position
		var q := PhysicsRayQueryParameters3D.create(prev, cur, rb.collision_mask, [rb.get_rid()])
		var hit := rb.get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			var n: Vector3 = hit["normal"]
			var v := rb.linear_velocity
			rb.global_position = hit["position"] + n * 0.1
			rb.linear_velocity = (v - 2.0 * v.dot(n) * n) * 0.3
			cur = rb.global_position
		prev = cur
		if kind != "flare":
			continue
		still = still + dt if rb.linear_velocity.length() < 0.3 else 0.0
		if is_multiplayer_authority() and (still > 0.25 or t > 4.0):
			_settle_throwable.rpc(String(rb.name), rb.global_position)
			return
		if t > 8.0:      # (the thrower left the game before it landed)
			_settle_throwable(String(rb.name), rb.global_position)
			return

@rpc("any_peer", "call_local", "reliable")
func _settle_throwable(rb_name: String, pos: Vector3) -> void:
	var rb := mission.get_node_or_null(NodePath(rb_name)) as RigidBody3D if mission else null
	if rb == null:
		return
	rb.freeze = true
	rb.linear_velocity = Vector3.ZERO
	rb.angular_velocity = Vector3.ZERO
	rb.global_position = pos

## The plasma grenade's ball: a green flash over the explosion.
func _plasma_burst_fx(p: Vector3) -> void:
	var l := OmniLight3D.new()
	l.light_color = Color(0.35, 1.0, 0.45)
	l.light_energy = 12.0
	l.omni_range = 12.0
	mission.add_child(l)
	l.global_position = p + Vector3(0, 0.5, 0)
	var ball := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.6
	sm.height = 1.2
	ball.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.4, 1.0, 0.5, 0.7)
	ball.material_override = mat
	mission.add_child(ball)
	ball.global_position = p + Vector3(0, 0.4, 0)
	var tw := ball.create_tween().set_parallel(true)
	tw.tween_property(ball, "scale", Vector3.ONE * 7.0, 0.35)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.35)
	tw.tween_property(l, "light_energy", 0.0, 0.6)
	tw.chain().tween_callback(func(): ball.queue_free(); l.queue_free())

func _explosion_fx(p: Vector3, size := 1.0) -> void:
	Game.play_at(mission, "explosion_big", p, 4)
	if Game.cmd_arg("oldblast", "") != "1":
		# (2026-12-09) vrstvený výbuch z GPU částic, viz blast_fx.gd
		BlastFx.spawn(mission, p, size, "big")
		BlastFx.mark(mission, p, 1.3 * size)
		return
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.6, 0.2)
	l.light_energy = 8.0
	l.omni_range = 14.0 * size
	mission.add_child(l)
	l.global_position = p + Vector3.UP
	var ball := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.8 * size; sm.height = 3.6 * size; sm.radial_segments = 8; sm.rings = 4
	ball.mesh = sm
	ball.material_override = Game.color_mat(Color(1.0, 0.55, 0.15), true)
	ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF      # (2026-11-27 výkon: ohnivá koule nevrhá stín)
	mission.add_child(ball)
	ball.global_position = p + Vector3.UP * 0.5
	var tw := create_tween()
	tw.tween_property(l, "light_energy", 0.0, 0.6)
	tw.parallel().tween_property(ball, "scale", Vector3(0.1, 0.1, 0.1), 0.4)
	tw.tween_callback(func(): l.queue_free(); ball.queue_free())

# ---- wounds ---------------------------------------------------------------------------------
@rpc("any_peer", "call_local", "reliable")
func shot_by(who: String) -> void:
	mission.hud.message("Trefil tě %s!" % who, 2.5)

var vest_wear := 0.0       # ARM-02 plates burnt by plasma this mission (0..0.6)

@rpc("any_peer", "call_local", "reliable")
func hurt(dmg: float, from: Vector3, acid := false, kind := "") -> void:
	if not is_multiplayer_authority() or dead or safe_out():
		return
	if Game.debug_god():
		return          # (debug mode: nothing hurts)
	if Game.easy():
		dmg *= 0.7
	if downed:
		bleed_left -= dmg * 0.5
		return
	if mission.t < stim_until:
		dmg *= 0.5          # (0.60) right after being stood up the stimulant dulls the pain
	if armor != "":
		# (the Nádor's acid eats through the vest: the armour helps only a third as much)
		var pr := float(Game.ITEMS[armor].get("protect", 1.0))
		if armor == "vesta":
			# ARM-01 is aramid against bullets and fragments: plasma and fire burn through it,
			# a claw finds the gaps; the ceramic plates (research) make it stop more
			if Game.has_research("vesta"):
				pr -= 0.1
			pr = lerpf(pr, 1.0, {"plasma": 0.7, "laser": 0.35, "heat": 0.75, "claw": 0.6, "blow": 0.4, "blast": -0.5}.get(kind, 0.0))
		elif armor == "pancir":
			# ARM-02: the alloy plates stop far more and take some of the heat - not all of it.
			# A hard blow still hurts through an unbroken plate; repeated plasma on the same
			# segments burns their strength away (for the rest of the mission).
			pr = lerpf(pr, 1.0, {"plasma": 0.45, "laser": 0.15, "heat": 0.35, "claw": 0.25, "blow": 0.35, "blast": -0.3}.get(kind, 0.0))
			pr = lerpf(pr, 1.0, vest_wear)
			if kind in ["plasma", "heat"]:
				vest_wear = minf(0.6, vest_wear + 0.07)
		elif armor == "oblek":
			# (Ari 2026-11-27) ARM-03: the whole body in alloy plates (the vest guards the chest only) -
			# more of every kind of hit, claws and blows find fewer gaps; plasma burns it slower
			pr = lerpf(pr, 1.0, {"plasma": 0.35, "laser": 0.1, "heat": 0.25, "claw": 0.12, "blow": 0.25, "blast": -0.25}.get(kind, 0.0))
			pr = lerpf(pr, 1.0, vest_wear)
			if kind in ["plasma", "heat"]:
				vest_wear = minf(0.45, vest_wear + 0.04)
		dmg *= lerpf(pr, 1.0, 0.67) if acid else pr
	# a shield in the left hand stops most of what comes from the front
	var sh := item_in("lh")
	if Game.is_shield(sh.get("id", "")) and from.distance_to(global_position) > 1.5:
		var to: Vector3 = (from - global_position)
		to.y = 0
		if to.length() > 0.1 and (-global_transform.basis.z).dot(to.normalized()) > (0.35 if shield_up else 0.55):
			# BSH-01 is built against bullets and fragments: up it stops nearly everything of that,
			# low it covers the body, not the head. Plasma (0.60: they have it from the first day,
			# so the shield takes most of it) and heat go partly through it, a blast
			# comes round it, tentacles reach past it.
			var cover: float = {"plasma": 0.8, "laser": 0.85, "heat": 0.4, "blast": 0.35, "claw": 0.45, "blow": 0.75}.get(kind, 0.9)
			var sit: Dictionary = Game.ITEMS.get(String(sh.get("id", "")), {})
			if sit.has("cover"):
				# BSH-02 (alloy): its own numbers, "" = bullets and fragments
				cover = float(sit["cover"].get(kind, sit["cover"].get("", cover)))
			var sh_max := shield_max(String(sh.get("id", "")))
			var kept := dmg * cover * (1.0 if shield_up else 0.55)
			var raw := dmg
			dmg -= kept
			Game.play_at(self, "clink", global_position + Vector3.UP, -2)
			# it holds as long as it lasts: acid eats it, plasma and fire burn it
			var wear: float = 2.2 if acid else {"plasma": 2.0, "heat": 2.6}.get(kind, 1.4)
			if sit.has("wear"):
				wear = float(sit["wear"].get("acid" if acid else kind, sit["wear"].get("", wear)))
			var hp_left := float(sh.get("hp", sh_max)) - kept * wear
			if kind == "blow" and raw > 25.0:
				# a blow on the shield goes into the arm: knocked aside, out of breath - or off your feet
				_shield_knock = 1.2
				stamina = maxf(0.0, stamina - 25.0)
				_vm_kick = 1.0
				if raw > 40.0 and randf() < 0.35 and not prone and mission.t >= _floored_t:
					_floored_t = mission.t + FLOOR_PAUSE      # (not knocked flat again the moment he is up)
					prone = true
					crouching = false
					Game.play_at(mission, "prone", global_position, -4)
			sh["hp"] = hp_left
			if hp_left <= 0.0:
				inv.erase("lh")
				_update_held()
				Game.play_at(self, "glass_break", global_position + Vector3.UP, 0)
				mission.hud.message("ŠTÍT SE ROZPADL!", 2.5)
			elif hp_left < sh_max * 0.3 and hp_left + kept * wear >= sh_max * 0.3:
				mission.hud.message("Štít je prožraný - dlouho nevydrží (%d %%)." % int(100.0 * hp_left / sh_max), 2.5)
	hp -= dmg
	wounded = true
	stress = min(100.0, stress + dmg * (1.4 - float(merc.get("bravery", 40)) / 100.0) * 1.3 * _backed())
	if dmg > 6.0:
		bleeding += 0.25
	Game.play_ui(self, Game.voice_of("hurt", merc.get("look", {}).get("female", false)), -4)
	mission.hud.damage_flash(from)
	if hp > 0 and dmg > 12.0:
		# (0.73) kdo už krvácí, ví, že tu může chcípnout; kdo ne, „nemá čas krvácet“
		if bleeding > 0.3:
			say("bleed", 0.6)
		elif randf() < 0.3:
			say("no_bleed", 0.5)
		else:
			say("hit", 0.5)
	if hp <= 0:
		hp = 0
		downed = true
		bleed_left = bleed_time() if not infected else minf(bleed_time(), 22.0)     # (the seed does not wait)
		crouching = true
		light_on = false
		mission.hud.message("PADL JSI! Krvácíš.", 6.0)
		if Game.has_talent(merc, "druhy_dech") and not _second_wind_used:
			_second_wind_used = true
			get_tree().create_timer(6.0).timeout.connect(func():
				if is_instance_valid(self) and downed and not dead and not ko and not infected:
					revived("Druhý dech")
					mission.hud.message("DRUHÝ DECH - zvedl ses sám.", 4.0))
		Game.play_ui(self, Game.voice_of("death", merc.get("look", {}).get("female", false)), -6)
		get_tree().create_timer(2.5).timeout.connect(func(): if is_instance_valid(self) and downed and not dead: say("help"))

## (0.69, Ari: they kept shooting him while the transport left) once the mission is over for this
## player - the team flew off, he walked out, the result/transport/loading screen is up - nothing
## in the mission hurts him any more: his fate was written down at the end.
func safe_out() -> bool:
	return mission == null or not is_instance_valid(mission) or mission.finished or mission.is_out(self)

## How long a downed merc bleeds before he dies (tough mercs and research make it longer).
var _second_wind_used := false
var _eyes_done := false
func bleed_time() -> float:
	return BLEED_OUT + (45.0 if Game.has_talent(merc, "houzevnaty") else 0.0) + (20.0 if Game.has_research("medicina") else 0.0)

func _bleed(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_bleed(delta)
	PerfLog.took("voják._bleed", _pt)

func _pl_bleed(delta: float) -> void:
	if safe_out() or Game.debug_god():
		return
	if bleeding > 0 and not downed and healed_t <= 0.0:      # (a hand pressing on the wound stops it)
		hp -= bleeding * delta
		if hp <= 0:
			hurt(0.1, global_position)

func _downed(delta: float) -> void:
	head.position.y = lerp(head.position.y, 0.35, delta * 4.0)
	healed_t = maxf(0.0, healed_t - delta)
	if healed_t <= 0.0 and not safe_out():
		bleed_left -= delta      # while a medic works on you, you do not bleed out
	if bleed_left <= 0:
		dead = true
		wants_evac = false
		if ko:
			ko = false
			mission.hud.ko_dark(false)
		mission.hud.message("Vykrvácel jsi.", 8.0)
		return
	_evac_input(global_position.distance_to(mission.map["evac"]) < 3.5, mission.hud.inventory_open)
	# being dragged by a teammate
	if carried_by > 0:
		var c: Node = mission.actors.get_node_or_null("P%d" % carried_by)
		if c and not c.downed:
			var target: Vector3 = c.global_position - c.global_transform.basis.z * DRAG_GAP
			global_position = global_position.lerp(target, delta * 6.0)
			return
		carried_by = 0
	elif carried_by < 0:
		# something is dragging you into the dark
		var a: Node = mission.actors.get_node_or_null("A%d" % (-carried_by - 1))
		if a and not a.dead:
			var target: Vector3 = a.global_position + a.global_transform.basis.z * 0.9
			global_position = global_position.lerp(target, delta * 6.0)
			return
		carried_by = 0
	if ko:
		# out cold: no crawling
		velocity = Vector3(0, velocity.y - GRAVITY * delta, 0)
		move_and_slide()
		return
	# crawl
	var iv := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var dir := (transform.basis * Vector3(iv.x, 0, iv.y)).normalized()
	velocity = dir * 0.5
	velocity.y -= GRAVITY * delta
	move_and_slide()

@rpc("any_peer", "call_local", "reliable")
func revived(by: String) -> void:
	if not is_multiplayer_authority() or dead:
		return
	downed = false
	carried_by = 0
	healed_t = 0.0      # (MED-01 stands you up - whatever the Líhavec left inside stays there)
	if ko:
		ko = false
		mission.hud.ko_dark(false)
	hp = max(8.0, max_hp * 0.3)
	bleeding = 0
	crouching = true
	stim_until = mission.t + STIM_TIME
	_ko_free_t = mission.t + (KO_IMMUNE_SOLO if _solo() else KO_IMMUNE)
	mission.hud.message("%s tě ošetřil. Jsi zraněný, ale na nohou." % by, 4.0)
	if by != "Druhý dech":
		get_tree().create_timer(1.0).timeout.connect(func(): if is_instance_valid(self) and not downed and not dead: say("thanks", 0.7))

## (0.60) Stood up again (the Strážce, MED-01, a teammate): for a few seconds the stimulant
## halves what hits him - time to crawl into cover, not a shield to fight from.
const STIM_TIME := 4.0
var stim_until := -1.0
## (2026-11-17) after being stood up, a knock-out (Ještěřan's blow, Levit's tentacles) cannot put
## him down again for a while - otherwise two of them take turns and he never gets up.
const KO_IMMUNE := 15.0
const KO_IMMUNE_SOLO := 25.0
var _ko_free_t := -99.0

## How far in front of the one who drags the dragged one sits (his jacket in the other's hands).
const DRAG_GAP := 0.5
## Is this merc dragging a downed teammate (whose carried_by is his peer)?
func _dragging() -> bool:
	return _dragged_mate() != null

## The downed teammate this merc drags (or null).
func _dragged_mate() -> Node:
	if downed or dead or mission == null:
		return null
	var me := get_multiplayer_authority()
	for p in mission.players():
		if p != self and p.downed and not p.dead and p.carried_by == me:
			return p
	return null

## (Ari) the left hand really holds him: by the collar of the jacket, just under his neck.
## The two bodies do not push each other apart meanwhile (he sits right at his feet).
var _drag_ex: Node = null
func _drag_hand() -> void:
	var mate: Node = _dragged_mate()
	if mate == null or _sk == null or mate._sk == null:
		return
	if _drag_ex != mate:
		if is_instance_valid(_drag_ex):
			remove_collision_exception_with(_drag_ex)
			_drag_ex.remove_collision_exception_with(self)
		add_collision_exception_with(mate)
		mate.add_collision_exception_with(self)
		_drag_ex = mate
	var ni: int = mate._sk.find_bone("neck")
	if ni < 0:
		return
	var neck: Vector3 = mate._sk.global_transform * mate._sk.get_bone_global_pose(ni).origin
	var back: Vector3 = global_transform.basis.z      # from him towards the one who drags
	var collar := neck + back * 0.12 + Vector3.DOWN * 0.04
	var ie := _bone("forearm.L")
	if ie < 0:
		return
	var elbow := _sk.global_transform * _sk.get_bone_global_pose(ie).origin
	ArmIK.solve(_sk, "L", collar, elbow + Vector3.DOWN * 0.3 - global_transform.basis.x * 0.2)

@rpc("any_peer", "call_local", "reliable")
func set_carried(by_peer: int) -> void:
	if is_multiplayer_authority() and downed:
		carried_by = by_peer

## H (or the hand's button): the medkit must be in a hand. A teammate in reach is treated
## first (bandage the hurt, bring the downed back), otherwise yourself. Not in a hand: H takes it.
func _medkit() -> void:
	var slot := ""
	for s in ["lh", "rh"]:
		if item_in(s).get("id", "") == "medkit" and int(item_in(s).get("uses", 1)) > 0:
			slot = s
	if slot == "":
		var from := find_item(func(it): return it["id"] == "medkit" and int(it.get("uses", 1)) > 0)
		if from == "":
			mission.hud.message("Nemáš lékárničku.", 1.5)
			return
		mission.hud.message("Beru lékárničku do rukou - X ošetří, kolečko myši vrátí zbraň.", 2.5)
		_came_from["medkit"] = from
		_q_prev = ""
		draw_slot(from)
		return
	if heal_target() != null:
		_treat_teammate(slot)
	else:
		_heal_self()

## Bandaging yourself ("Ošetřuji se"): you may walk, slowly.
func _self_healing() -> bool:
	return busy > 0 and busy_text == "Ošetřuji se"

## Treating a teammate, or a teammate treating you: stand still.
func _heal_still() -> bool:
	if healed_t > 0.0:
		return true
	return busy > 0 and (busy_text.begins_with("Obvazuji ") or (busy_text.begins_with("Ošetřuji ") and busy_text != "Ošetřuji se"))

## (Ari 2026-11-13) Bandaging lasts only while the button that started it is held (H or the
## mouse button of the hand with the medkit); let go = it stops (e.g. to run away). Nothing is used up.
var _heal_hold := ""          # the input action that must stay pressed, "" = none (autotests, VR...)
var _heal_patient: Node = null  # the teammate being treated (told when it stops)
func _hold_heal(action: String) -> void:
	if busy > 0 and (_self_healing() or busy_text.begins_with("Obvazuji ") or busy_text.begins_with("Ošetřuji ")):
		_heal_hold = action
		if not _self_healing():
			_heal_patient = heal_target()

func _heal_release() -> void:
	if _heal_hold == "" or Input.is_action_pressed(_heal_hold):
		return
	if not (_self_healing() or busy_text.begins_with("Obvazuji ") or busy_text.begins_with("Ošetřuji ")):
		_heal_hold = ""
		return
	if is_instance_valid(_heal_patient) and not _heal_patient.dead:
		_heal_patient.being_healed.rpc_id(_heal_patient.get_multiplayer_authority(), display_name, 0.0)   # he may move again
	busy = 0.0
	busy_done = Callable()
	_heal_hold = ""
	_heal_patient = null
	mission.hud.message("Ošetřování přerušeno.", 1.5)

func _heal_self() -> void:
	var slot := find_item(func(it): return it["id"] == "medkit" and int(it.get("uses", 0)) > 0)
	if slot == "":
		mission.hud.message("Nemáš lékárničku.", 1.5)
		return
	if hp >= max_hp and bleeding <= 0:
		return
	Game.play_ui(self, "bandage", -6)
	_start_busy(3.0, "Ošetřuji se", func():
		if not inv.has(slot): return
		inv[slot]["uses"] = int(inv[slot]["uses"]) - 1
		if int(inv[slot]["uses"]) <= 0: inv.erase(slot)
		hp = min(max_hp, hp + (20.0 if Game.has_talent(merc, "felcar") else 10.0))
		bleeding = 0.0
		mission.hud.message("Obvázáno. Krvácení zastaveno.", 2.0))

## The teammate E would help right now: down (first) or hurt, within reach.
func heal_target() -> Node:
	var best: Node = null
	var bd := 2.8
	for p in mission.players():
		if p == self or p.dead:
			continue
		var d := Vector2(p.global_position.x - global_position.x, p.global_position.z - global_position.z).length()
		if absf(p.global_position.y - global_position.y) > 1.5:
			continue
		var need: bool = p.downed or p.hp < p.max_hp - 1.0
		if need and (d < bd or (p.downed and best and not best.downed and d < 2.8)):
			if best == null or p.downed or not best.downed:
				bd = d
				best = p
	return best

func has_medkit() -> bool:
	return find_item(func(it): return it["id"] == "medkit" and int(it.get("uses", 1)) > 0) != ""

## E next to a downed teammate: drag him (treating is H with the medkit in hand).
func _use_teammate() -> bool:
	var best := heal_target()
	if best == null or not best.downed:
		return false
	var me := get_multiplayer_authority()
	best.set_carried.rpc_id(best.get_multiplayer_authority(), 0 if best.carried_by == me else me)
	mission.hud.message("Táhneš %s (k lodi, nebo ošetři: lékárnička do ruky a X)" % best.display_name if best.carried_by != me else "Pustil jsi %s" % best.display_name, 2.5)
	return true

func _treat_teammate(slot: String) -> void:
	var best := heal_target()
	if true:
		var target := best
		var heal_time := 2.0 if Game.has_talent(merc, "felcar") else 3.0
		if Game.is_shield(item_in("lh").get("id", "")):
			heal_time *= 1.6     # the shield on the arm: one hand short
		var verb := "Ošetřuji %s" if best.downed else "Obvazuji %s"
		if best.downed:
			say("treat", 0.8)
		target.being_healed.rpc_id(target.get_multiplayer_authority(), display_name, heal_time)
		Game.play_at(mission, "bandage", global_position + Vector3.UP, -6)
		_start_busy(heal_time, verb % best.display_name, func():
			_heal_patient = null
			if not is_instance_valid(target) or target.dead:
				return
			if Vector2(target.global_position.x - global_position.x, target.global_position.z - global_position.z).length() > 3.6:
				mission.hud.message("%s je moc daleko." % target.display_name, 2.0)
				return
			if inv.has(slot):
				inv[slot]["uses"] = int(inv[slot].get("uses", 1)) - 1
				if int(inv[slot]["uses"]) <= 0: inv.erase(slot)
			revives += 1
			if target.downed:
				target.revived.rpc_id(target.get_multiplayer_authority(), display_name)
			else:
				target.patched.rpc_id(target.get_multiplayer_authority(), display_name, 20.0 if Game.has_talent(merc, "felcar") else 10.0))

## A teammate has started treating you (shown on your screen).
var healed_by := ""
var healed_t := 0.0
var healed_total := 1.0
@rpc("any_peer", "call_local", "reliable")
func being_healed(by: String, secs: float) -> void:
	if not is_multiplayer_authority():
		return
	healed_by = by
	healed_t = secs
	healed_total = secs

## A teammate bandaged you (not down, just hurt).
@rpc("any_peer", "call_local", "reliable")
func patched(by: String, amount: float) -> void:
	if not is_multiplayer_authority() or dead:
		return
	hp = min(max_hp, hp + amount)
	bleeding = 0.0
	healed_t = 0.0
	mission.hud.message("%s tě obvázal. Krvácení zastaveno." % by, 2.5)

# ---- radio ------------------------------------------------------------------------------------
## Hears the radio: a handheld anywhere on you, or the helmet set (research).
## (2026-12-10, Ari) every soldier has the handheld clipped to the vest.
func has_radio() -> bool:
	return true

## Can talk on the radio right now: the handheld must be in a hand.
func radio_tx() -> bool:
	if dead:
		return false
	if Game.has_research("vysilacky"):
		return true
	if radio_up:
		return true
	for s in ["rh", "lh"]:
		if item_in(s).get("id", "") == "radio":
			return true
	return false

## (0.72, Ari) NVG-01 runs on its battery: about 20 minutes (Ari: keep the balance - it should rarely bite) with the tube down, the IR illuminator
## eats it half as fast again. It is charged at the base before every mission (the count starts with
## this soldier in this mission); a dropped one keeps what it has left. Near the end the picture dims
## and stutters; then it goes dark and stays dark.
const NVG_BATT := 1200.0
const NVG_LOW := 75.0
var _nvg_fresh := false
func _nvg_battery(delta: float) -> void:
	if not _nvg_fresh:
		_nvg_fresh = true
		for s in inv:
			if item_in(s).get("id", "") == "nvg":
				item_in(s)["batt"] = NVG_BATT
	if not mission.nvg_on:
		mission.nvg_flick = 1.0
		return
	var nv := find_item(func(it): return it["id"] == "nvg")
	if nv == "":
		return
	var it := item_in(nv)
	var left := float(it.get("batt", NVG_BATT)) - delta * (1.5 if ir_on else 1.0)
	it["batt"] = left
	if left <= 0.0:
		it["batt"] = 0.0
		mission.set_nvg(false)
		ir_on = false
		mission.nvg_flick = 1.0
		mission.hud.message("Noktovizor zhasl. Baterie je vybitá.", 2.5)
		Game.play_ui(self, "clink", -8)
	elif left < NVG_LOW:
		var k := left / NVG_LOW
		var stutter := 0.35 if randf() < (1.0 - k) * 0.08 else 1.0
		mission.nvg_flick = lerpf(mission.nvg_flick, (0.55 + 0.45 * k) * stutter, 0.5)
	else:
		mission.nvg_flick = 1.0

## E next to a frightened civilian: "come with me" - he follows you to the Kondor. (0.72) One out of
## his mind with fear has to be talked round first: hold E by him (the more scared, the longer;
## let go or step away and you start again). Whether he goes at last is the host's word.
func _use_civilian() -> bool:
	for c in mission.civilians():
		if not c.dead and not c.saved and c.global_position.distance_to(global_position) < 2.4:
			var lq := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, 1.2, 0), c.global_position + Vector3(0, 0.9, 0), Game.WORLD | 64)
			if not get_world_3d().direct_space_state.intersect_ray(lq).is_empty():
				continue            # (through a wall or a locked door: knock first)
			var need: float = c.talk_time() if c.has_method("talk_time") else 0.0
			if need <= 0.0:
				mission.calm_civ.rpc_id(1, c.name, name)
				mission.hud.message("\"Pojďte za mnou, dovedu vás k lodi.\"", 2.5)
				say("follow", 0.8)
			else:
				_talk_civ = c
				_talk_t = 0.0
				_talk_need = need
				mission.hud.message(TALK_LINES[0], 1.6)
			return true
	return false

const TALK_LINES := ["\"Klid, jsme vojáci. Jste v pořádku?\"", "\"Dívejte se na mě. Dýchejte.\"",
	"\"Nic se vám nestane, půjdete hned za mnou.\"", "\"Pojďte, dovedu vás k lodi.\""]
var _talk_civ: Node = null
var _talk_t := 0.0
var _talk_need := 0.0
func _talk_tick(delta: float) -> void:
	if _talk_civ == null:
		return
	if not is_instance_valid(_talk_civ) or _talk_civ.dead or _talk_civ.saved or downed or dead \
			or not Input.is_action_pressed("use") or _talk_civ.global_position.distance_to(global_position) > 2.9:
		if is_instance_valid(_talk_civ) and not _talk_civ.dead and not _talk_civ.saved and _talk_t > 0.4:
			mission.hud.message("Civilista se zase schoulil.", 1.5)
		_talk_civ = null
		return
	var before := int(_talk_t / _talk_need * 3.0)
	_talk_t += delta
	var now := int(_talk_t / _talk_need * 3.0)
	if _talk_t >= _talk_need:
		mission.calm_civ.rpc_id(1, _talk_civ.name, name)
		mission.hud.message(TALK_LINES[3], 2.5)
		_talk_civ = null
	elif now != before:
		mission.hud.message(TALK_LINES[clampi(now, 0, 2)], 1.6)

## A Líhavec's claw leaves something inside (only matters once you are down).
@rpc("any_peer", "call_local", "reliable")
func implant() -> void:
	if not is_multiplayer_authority() or dead:
		return
	if not infected:
		infected = true
	if downed:
		# it grows fast: much less time for the medic
		bleed_left = min(bleed_left, 22.0)
		mission.hud.message("Něco se ti hýbe pod kůží.", 6.0)

## Kněz reaches into your mind. Brave mercenaries shrug it off; others panic,
## and the weakest lose their hands to it for a few seconds.
@rpc("any_peer", "call_local", "reliable")
func psi_attack(roll: float) -> void:
	if not is_multiplayer_authority() or dead or downed:
		return
	var brave := float(merc.get("bravery", 40)) / 100.0
	stress = min(100.0, stress + 30.0 * (1.3 - brave) * (0.5 if _psi_shield() > 0.0 else 1.0))
	if Game.autotest() != "": print("[PSI] roll %.2f brave %.2f" % [roll, brave])
	Game.play_ui(self, "psi", -2)
	mission.hud.psi_flash()
	var resist := brave * 0.8 + (0.3 if Game.has_talent(merc, "zelezne_nervy") else 0.0) + (0.15 if Game.has_research("vyslech") else 0.0) + (0.3 if Game.has_research("psi_clona") else 0.0) + _psi_shield()
	if home_ground():
		resist += DAZE_HOME_RESIST * 0.6      # (our own walls, our own lights: easier to hold on)
	if roll < resist or panic != "" or not daze_ok():
		mission.hud.message("Cizí hlas v hlavě. Odolal jsi.", 3.0)
		return
	var k := daze_k()
	if roll > 0.75 and not weapon().is_empty():
		panic = "berserk"
		panic_t = 5.0 * k
		mission.hud.message("NĚCO TI OVLÁDÁ RUCE!", 4.0)
	else:
		panic = "flee"
		panic_t = 4.0 * k
		_panic_dir = Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
		mission.hud.message("Hlas ti šeptá: UTEČ.", 3.0)
	Game.play_ui(self, "heartbeat", 0)

## The Mysloděj that held him was hit hard: its grip is gone (0.57).
@rpc("any_peer", "call_local", "reliable")
func psi_free() -> void:
	if not is_multiplayer_authority() or dead:
		return
	if panic in ["berserk", "flee"]:
		panic = ""
		panic_t = 0.0
		stress = minf(stress, 55.0)
		panic_cd = 25.0
		_daze_end()
		mission.hud.message("Vzpamatoval ses.", 2.0)

## A Líhavec in sight, close: the fear grows before it even touches you.
var _dread_note := -99.0
@rpc("any_peer", "call_local", "reliable")
func dread(amount: float) -> void:
	if not is_multiplayer_authority() or dead or downed:
		return
	var brave := float(merc.get("bravery", 40)) / 100.0
	stress = min(100.0, stress + amount * (1.3 - brave) * (0.5 if Game.has_talent(merc, "zelezne_nervy") else 1.0))
	if mission.t - _dread_note > 40.0:
		_dread_note = mission.t
		mission.hud.message("Víš, co ta věc dělá s lidmi. Ruce se ti třesou.", 3.0)

## An Ohař roars as it breaks from cover: fear, and the green ones freeze for a moment.
@rpc("any_peer", "call_local", "reliable")
func ohar_roar(roll: float) -> void:
	if not is_multiplayer_authority() or dead or downed:
		return
	var brave := float(merc.get("bravery", 40)) / 100.0
	var seasoned := minf(1.0, float(merc.get("missions", 0)) / 8.0)
	stress = min(100.0, stress + 22.0 * (1.3 - brave))
	var resist := brave * 0.5 + seasoned * 0.4 + (0.3 if Game.has_talent(merc, "zelezne_nervy") else 0.0) + (DAZE_HOME_RESIST if home_ground() else 0.0)
	if roll < resist or panic != "" or not daze_ok():
		mission.hud.message("Řev ti projel až do morku. Ustál jsi to.", 2.0)
		return
	panic = "drop"
	panic_t = randf_range(1.4, 2.2) * daze_k()
	mission.hud.message("ŘEV TĚ OCHROMIL!", 2.0)
	Game.play_ui(self, "heartbeat", 0)

## The grey officer's illusion: for a while one teammate looks like a grey to you.
## You can see something is wrong (the violet haze) - but not what.
var _illusion_t := 0.0
const ILLUSION_PAUSE := 20.0
var _illusion_free_t := -99.0
var _illusion_of: Node = null
var _illusion_m: Node3D
var _illusion_anim: AnimationPlayer
@rpc("any_peer", "call_local", "reliable")
func psi_illusion(ally: String, secs: float, roll: float) -> void:
	if not is_multiplayer_authority() or dead or downed:
		return
	var brave := float(merc.get("bravery", 40)) / 100.0
	var resist := brave * 0.5 + (0.3 if Game.has_talent(merc, "zelezne_nervy") else 0.0) + (0.3 if Game.has_research("psi_clona") else 0.0) + _psi_shield()
	Game.play_ui(self, "psi_illusion", -4)
	# (2026-11-17) one illusion at a time, and a pause after it - no endless violet haze
	if roll < resist or _illusion_t > 0.0 or mission.t < _illusion_free_t:
		mission.hud.psi_flash()
		mission.hud.message("Něco se ti snažilo vlézt do hlavy. Odolal jsi.", 3.0)
		return
	var a: Node = mission.actors.get_node_or_null(ally)
	if a == null or a == self:
		return
	_end_illusion()
	_illusion_of = a
	_illusion_t = secs
	_illusion_m = Game.model("grey")
	a.add_child(_illusion_m)
	_illusion_m.scale = Vector3.ONE * 1.3
	_illusion_anim = _illusion_m.find_child("AnimationPlayer", true, false)
	if _illusion_anim:
		for an in _illusion_anim.get_animation_list():
			_illusion_anim.get_animation(an).loop_mode = Animation.LOOP_LINEAR
		_illusion_anim.play("aim")
	a.body.visible = false
	a.label.visible = false
	stress = min(100.0, stress + 15.0)
	mission.hud.psi_haze(secs)
	Game.play_ui(self, "whisper", -6)

func _illusion_tick(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_illusion_tick(delta)
	PerfLog.took("voják._illusion_tick", _pt)

func _pl_illusion_tick(delta: float) -> void:
	if _illusion_t <= 0.0:
		return
	_illusion_t -= delta
	if _illusion_t <= 0.0 or not is_instance_valid(_illusion_of) or _illusion_of.dead or dead:
		_end_illusion()
		_illusion_free_t = mission.t + ILLUSION_PAUSE
		return
	if _illusion_anim:
		var sp := Vector2(_illusion_of.velocity.x, _illusion_of.velocity.z).length()
		var want := "run" if sp > 3.0 else ("walk" if sp > 0.3 else "aim")
		if _illusion_anim.current_animation != want and _illusion_anim.has_animation(want):
			_illusion_anim.play(want, 0.2)

func _end_illusion() -> void:
	_illusion_t = 0.0
	if is_instance_valid(_illusion_m):
		_illusion_m.queue_free()
	_illusion_m = null
	if is_instance_valid(_illusion_of):
		_illusion_of.body.visible = true
		_illusion_of.label.visible = not Game.veteran()
	_illusion_of = null

## Ještěřan officer: a blow to the back of the head - out cold (no bleeding yet, but helpless).
## A Levit's tentacles took him: the message the victim sees (the knock-out does the rest).
@rpc("any_peer", "call_local", "reliable")
func abducted_note() -> void:
	if mission and mission.hud:
		mission.hud.message("CHAPADLA TĚ ZVEDLA ZE ZEMĚ!", 6.0)

var ko := false
@rpc("any_peer", "call_local", "reliable")
func knock_out() -> void:
	if not is_multiplayer_authority() or dead or downed or safe_out():
		return
	if Game.debug_god():
		return
	if mission and mission.t < _ko_free_t:
		# (Ari 2026-11-17) just stood up again: the blow only staggers him - he is not put down
		# again before he could crawl anywhere (and a Strážce's dose is not thrown away)
		stamina = maxf(0.0, stamina - 30.0)
		stress = minf(100.0, stress + 15.0)
		_vm_kick = 1.0
		Game.play_ui(self, "ko_hit", -6)
		mission.hud.message("Rána tě srazila do kolen, ale ustál jsi ji.", 3.0)
		return
	hp = 0
	downed = true
	ko = true
	bleed_left = BLEED_OUT * 3.0
	crouching = true
	light_on = false
	Game.play_ui(self, "ko_hit", 0)
	mission.hud.ko_dark(true)
	mission.hud.message("Ránu do týla jsi neviděl přicházet... Tma. Někdo tě musí ošetřit.", 6.0)

## The big shields (not the helmet ones): the stationary PSF-01 at our own base (built and powered),
## the Pelikán's CPS-01 on Mars (X-PSI-002 - without it nobody lands there at all).
func _psi_shield() -> float:
	var t := String(Net.mission_params.get("type", ""))
	if t == "mars" and Game.has_research("psi_ochrana"):
		return 0.35
	if t in ["home", "base"]:
		for c in Net.mission_params.get("base", []):
			if c is Dictionary and String(c.get("type", "")) == "psi_gen" and float(c.get("days", 0.0)) <= 0.0:
				return 0.4
	return 0.0

## Mysloděj tears at your mind: real pain, blood from the nose.
@rpc("any_peer", "call_local", "reliable")
func psi_blast(dmg: float) -> void:
	if not is_multiplayer_authority() or dead or downed:
		return
	if Game.has_research("psi_clona"):
		dmg *= 0.6
	if Game.has_research("pitva_myslodej"):
		dmg *= 0.75
	if _psi_shield() > 0.0:
		dmg *= 0.6
	mission.hud.psi_flash()
	Game.play_ui(self, "psi", 0)
	mission.hud.message("Hlava ti třeští. Teče ti krev z nosu.", 3.0)
	hurt(dmg, global_position + Vector3(0, 1, 0))

# ---- fear ---------------------------------------------------------------------------------------
func _stress(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_stress(delta)
	PerfLog.took("voják._stress", _pt)

func _pl_stress(delta: float) -> void:
	var gain := 0.0
	for a in mission.aliens():
		if a.dead:
			continue
		var d: float = a.global_position.distance_to(global_position)
		if d < 13.0:
			gain += (13.0 - d) * 0.22 * (DAZE_HOME_DREAD if home_ground() else 1.0)      # you cannot see it, but you feel it
		if d < 16.0 and a.visible_to(self):
			gain += (16.0 - d) * 0.38      # (0.60: gentler - it used to freeze you at once)
	for p in mission.players():
		if p != self and p.downed and p.global_position.distance_to(global_position) < 20.0:
			gain += 2.0
	if not light_on:
		gain += 0.4
	gain *= 1.3 - float(merc.get("bravery", 40)) / 100.0
	if Game.has_talent(merc, "zelezne_nervy"): gain *= 0.6
	gain *= _backed()
	stress = clamp(stress + (gain - 3.5) * delta, 0.0, 100.0)
	if stress > 45:
		_hb -= delta
		if _hb <= 0:
			_hb = 1.1 - stress / 200.0
			Game.play_ui(self, "heartbeat", -18 + stress / 8.0)
	_panic_check(delta)

# ---- panic (like X-COM: the soldier stops obeying) -----------------------------------------
## (Ari 2026-11-15, co-op base defence: "too much stun, we could hardly move") after any freeze
## (an Ohař's roar, a psi panic, a fear panic) the merc keeps his head for a while: the next roar or
## psi push only frightens him. At our own base (defence, walk) the freezes are rarer and shorter:
## home ground, own walls and lights - and in its corridors the aliens are always close.
const DAZE_IMMUNE := 9.0
const DAZE_HOME_IMMUNE := 14.0
const DAZE_HOME_RESIST := 0.25
const DAZE_HOME_TIME := 0.6
const DAZE_HOME_DREAD := 0.5     # the unseen "you feel it" fear through the base's walls
var _daze_free_t := -99.0
func daze_ok() -> bool:
	return mission == null or mission.t >= _daze_free_t
func daze_immune() -> float:
	return (DAZE_HOME_IMMUNE if home_ground() else DAZE_IMMUNE) + (DAZE_SOLO_IMMUNE if _solo() else 0.0)

## (Ari 2026-11-17, "no perma-stun, nothing that stacks - alone it would be mad") every way the
## merc stops obeying goes through here: a freeze never adds to another (a new one cannot start
## while one runs, nor in the pause after it), one freeze lasts at most DAZE_MAX, and freezes that
## come one after another (within DAZE_CHAIN s of the last) give an ever longer pause - so even
## under a pack of Ohaři and a Mysloděj the merc plays most of the time. Alone (nobody to pull you
## out) the freezes are shorter and the pause longer.
const DAZE_MAX := 5.0
const DAZE_CHAIN := 45.0
const DAZE_CHAIN_STEP := 0.5     # each freeze in a row: +50 % pause ...
const DAZE_CHAIN_MAX := 3        # ... up to 2.5x
const DAZE_SOLO_TIME := 0.75
const DAZE_SOLO_IMMUNE := 4.0
var _daze_chain := 0
var _daze_end_t := -999.0
## How long a freeze lasts against its base time (home ground, alone; `home` false = a fear panic,
## which is the merc's own nerves - the base does not soften that, being alone does).
func daze_k(home := true) -> float:
	return (DAZE_HOME_TIME if home and home_ground() else 1.0) * (DAZE_SOLO_TIME if _solo() else 1.0)
func _solo() -> bool:
	return mission != null and mission.has_method("solo") and mission.solo()
## A freeze is over: the pause before the next one may take him (longer for a chain).
func _daze_end() -> void:
	var t: float = mission.t if mission else 0.0
	_daze_chain = mini(_daze_chain + 1, DAZE_CHAIN_MAX) if t - _daze_end_t < DAZE_CHAIN else 0
	_daze_end_t = t
	_daze_free_t = t + daze_immune() * (1.0 + DAZE_CHAIN_STEP * _daze_chain)
func home_ground() -> bool:
	return String(Net.mission_params.get("type", "")) in ["base", "home"]

var panic_t := 0.0
var panic_cd := 25.0
var _panic_dir := Vector3.ZERO

func _panic_check(delta: float) -> void:
	panic_cd -= delta
	if panic != "" or panic_cd > 0 or downed or not daze_ok():
		return
	var limit := 85.0 if Game.veteran() else 98.0
	if stress < limit:
		return
	var chance := (1.25 - float(merc.get("bravery", 40)) / 100.0) * (0.25 if Game.veteran() else 0.1)
	if randf() > chance * delta:
		return
	var r := randf()
	if Game.veteran() and r < 0.2 and not weapon().is_empty():
		panic = "berserk"
		panic_t = 3.0 * daze_k(false)
		mission.hud.message("ŠÍLÍŠ! Střílíš naslepo!", 3.0)
	elif r < 0.6 and not item_in("rh").is_empty():
		panic = "drop"
		panic_t = 3.0 * daze_k(false)
		var it: Dictionary = inv["rh"]
		inv.erase("rh")
		_update_held()
		mission.drop_item(it, global_position + Vector3(0, 0.2, 0) - global_transform.basis.z * 0.6)
		mission.hud.message("PANIKA! Zbraň ti vypadla z rukou. (F ji zvedne)", 3.5)
	else:
		panic = "flee"
		panic_t = 4.0 * daze_k(false)
		_panic_dir = Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)).normalized()
		var near: Node = null
		for a in mission.aliens():
			if not a.dead and (near == null or a.global_position.distance_to(global_position) < near.global_position.distance_to(global_position)):
				near = a
		if near:
			_panic_dir = global_position - near.global_position
			_panic_dir.y = 0
			_panic_dir = _panic_dir.normalized()
		mission.hud.message("PANIKA! Utíkáš!", 3.0)
	Game.play_ui(self, "heartbeat", 0)

func _panic_tick(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_panic_tick(delta)
	PerfLog.took("voják._panic_tick", _pt)

func _pl_panic_tick(delta: float) -> void:
	panic_t = minf(panic_t, DAZE_MAX) - delta
	crouching = panic == "drop"
	head.position.y = lerp(head.position.y, 1.0 if crouching else 1.6, delta * 8.0)
	velocity.x = 0; velocity.z = 0
	match panic:
		"flee":
			velocity.x = _panic_dir.x * SPRINT
			velocity.z = _panic_dir.z * SPRINT
			rotation.y = lerp_angle(rotation.y, atan2(-_panic_dir.x, -_panic_dir.z), delta * 5.0)
			mission.noise(global_position, 14.0)
		"berserk":
			rotation.y += randf_range(-3.0, 3.0) * delta
			pitch = clamp(pitch + randf_range(-1.5, 1.5) * delta, -0.4, 0.4)
			fire_cd -= delta
			var wp := weapon()
			if not wp.is_empty() and fire_cd <= 0 and int(wp.get("loaded", 0)) > 0:
				_shoot("rh", wp, Game.ITEMS[wp["id"]])
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	move_and_slide()
	if panic_t <= 0:
		panic = ""
		stress = 55.0
		panic_cd = 25.0
		_daze_end()
		mission.hud.message("Vzpamatoval ses.", 2.0)

## Money for what the mercenary found (alien packs), paid with his share after the mission.
var salvage := 0

func _pick_up() -> void:
	var it: Dictionary = mission.nearest_pickup(global_position)
	if it.is_empty():
		return
	var iid := String(it["item"]["id"])
	if iid != "fallen_kit" and Game.ITEMS[iid]["type"] != "salvage" and _pickup_slot(iid) == "":
		mission.hud.message("Nemáš kam to dát.", 1.5)
		return
	# (Ari 2026-11-27) the host hands it out (see mission.req_pickup) - two at once no longer both get it
	mission.req_pickup.rpc_id(1, it["pid"])

func _pickup_slot(pid: String) -> String:
	for s in ["rh", "back", "side", "lh", "b0", "b1", "b2", "b3"] + Game.pack_slots():
		if not inv.has(s) and Game.slot_refuse(s, pid, inv) == "" and not (s == "rh" and inv.has("lh") and Game.two_handed(pid)) and not (s == "rh" and prone and _prone_heavy(pid)):
			return s
	return ""

## The host gave me what I picked up (mission.req_pickup).
@rpc("any_peer", "call_local", "reliable")
func got_pickup(item: Dictionary) -> void:
	if not multiplayer.get_remote_sender_id() in [0, 1] or not is_multiplayer_authority():
		return
	if String(item["id"]) == "fallen_kit":
		# (Ari 2026-11-26) a fallen friend's kit: it goes home with whoever carries it to the transport
		mission._kit_taken.rpc_id(1, int(item.get("rec", -1)), multiplayer.get_unique_id())
		mission.hud.message("Vzal jsi výstroj padlého (%s). Domů se vrátí, jen když ji doneseš do transportu živý." % String(item.get("name", "?")), 4.0)
		Game.play_ui(mission, "pickup", -6)
		return
	if Game.ITEMS[item["id"]]["type"] == "salvage":
		# an alien's pack: tools, alloy offcuts, a strange device - worth money to the right people
		var v := int(item.get("value", 100))
		salvage += v
		mission.hud.message("Batoh vetřelce: %s. +%d kr do společné hromádky týmu." % [item.get("what", "cizí technologie"), v], 3.0)
		Game.play_ui(self, "ping", -8)
		return
	var slot := _pickup_slot(String(item["id"]))
	if slot == "":
		# (the hands filled up meanwhile) it goes back down
		mission.drop_item(item, global_position + Vector3(0, 0.3, 0))
		mission.hud.message("Nemáš kam to dát.", 1.5)
		return
	inv[slot] = item
	if slot != "rh" and not slot.begins_with("p"):
		item["home"] = slot
	_update_held()
	mission.hud.message("Sebral jsi: %s" % Game.ITEMS[item["id"]]["name"], 1.5)
	Game.play_ui(mission, "pickup", -6)

## How far an alien can spot this mercenary (light gives you away).
## 0 = nobody has noticed me, 1 = they have me (sent by the host, shown as the eye).
var watched := 0.0
@rpc("any_peer", "call_local", "unreliable")
func set_watched(v: float) -> void:
	if multiplayer.get_remote_sender_id() in [0, 1]:
		watched = v

func visibility_range() -> float:
	if downed:
		return 6.0
	# (0.72.5: by the synced `held`, so the host sees a co-op mate's gun light the same as he does)
	var r := (48.0 if Game.has_mod(held if held != "" else String(weapon().get("id", "")), "svitilna", merc) else 40.0) if light_on else 13.0
	# (the stronger weapon light shows you from further off too) - by day (and at dusk) the dark does not hide you
	# standing in a flare's light: it shows you to everything out there in the dark
	if mission and mission.phase() != "den":
		for f in get_tree().get_nodes_in_group("flare"):
			if f is Node3D and (f as Node3D).global_position.distance_to(global_position) < 9.0:
				r = maxf(r, 38.0)
				break
	match mission.phase() if mission else "noc":
		"den": r = maxf(r, 70.0)
		"svitani", "soumrak": r = maxf(r, 30.0)
	if prone:
		r *= 0.4
	elif crouching:
		r *= 0.65
	return r

## (0.57, Ari) Where the light comes from: the torch mounted on the gun (its part, in the eyes'
## view), otherwise the lamp on the helmet - before, it shone from a point in the air in front
## of the face and lit up the barrel.
const HELMET_LAMP := Vector3(0.0, 0.11, -0.17)
func _place_flash() -> void:
	if flash == null or head == null:
		return
	if is_multiplayer_authority() and gun and gun.is_visible_in_tree():
		var tl := gun.find_child("Part_svitilna", true, false) as Node3D
		if tl and tl.is_visible_in_tree():
			var c := _mesh_center(tl)
			if c != Vector3.INF:
				var hb := head.global_transform.basis.orthonormalized()
				flash.global_transform = Transform3D(hb, c - hb.z * 0.05)
				return
	flash.transform = Transform3D(Basis(), HELMET_LAMP)

## The UFO crew's presence disturbs electronics: the flashlight stutters
## when one of them is near. Often the only warning you get.
var _flick_t := 0.0
func _flicker(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_flicker(delta)
	PerfLog.took("voják._flicker", _pt)

func _pl_flicker(delta: float) -> void:
	_flick_t -= delta
	if _flick_t > 0:
		return
	_flick_t = 0.07
	var near := 99.0
	for a in mission.aliens():
		if not a.dead:
			near = min(near, a.global_position.distance_to(global_position))
	var k := clampf((13.0 - near) / 9.0, 0.0, 1.0)
	# a torch on the gun: stronger, longer beam
	var lit := Game.has_mod(weapon().get("id", ""), "svitilna", merc)
	var base_e := 4.6 if lit else 3.0
	flash.spot_range = 34.0 if lit else 22.0
	flash.spot_angle = 19.0 if lit else 16.0
	if k > 0 and randf() < 0.15 + k * 0.5:
		flash.light_energy = base_e * randf_range(0.0, 0.6)
	else:
		flash.light_energy = base_e

## A downed body scraping over the ground while a teammate (or something else) drags it.
var _drag_ap: AudioStreamPlayer3D
var _drag_last := Vector3.INF
func _drag_sound(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_drag_sound(delta)
	PerfLog.took("voják._drag_sound", _pt)

func _pl_drag_sound(delta: float) -> void:
	var moving := false
	if downed and carried_by != 0 and _drag_last != Vector3.INF and delta > 0.0:
		moving = Vector2(global_position.x - _drag_last.x, global_position.z - _drag_last.z).length() / delta > 0.4
	_drag_last = global_position
	if moving and _drag_ap == null:
		_drag_ap = AudioStreamPlayer3D.new()
		_drag_ap.stream = Game.loop_stream("body_drag")
		_drag_ap.volume_db = -6.0
		_drag_ap.unit_size = 5.0
		_drag_ap.max_distance = 40.0
		_drag_ap.bus = "SFX"
		add_child(_drag_ap)
	if _drag_ap:
		if moving and not _drag_ap.playing:
			_drag_ap.play()
		elif not moving and _drag_ap.playing:
			_drag_ap.stop()

# ---- others' view ------------------------------------------------------------------------------
var _rs_last := Vector3.INF
var _rs_acc := 0.0
## Teammates' footsteps (their own machine plays them only for themselves).
func _remote_steps() -> void:
	if _rs_last == Vector3.INF or downed or dead:
		_rs_last = global_position
		return
	var d := Vector2(global_position.x - _rs_last.x, global_position.z - _rs_last.z).length()
	_rs_last = global_position
	if d > 2.0 or absf(velocity.y) > 1.0:
		return               # teleport or jump
	_rs_acc += d
	var stride := 0.6 if prone else (0.65 if crouching else 0.8)
	if _rs_acc >= stride:
		_rs_acc = 0.0
		var surf := Game.surface_at(self, global_position, mission.map)
		if "wx" in mission and mission.wx and mission.wx.puddle_at(global_position):
			surf = "water"
		Game.play_at(self, "step_%s%d" % [surf, randi() % 4], global_position, (-24 if prone else (-19 if crouching else -12)) + float(Game.STEP_DB.get(surf, 0.0)))

var _act_seen := 0
# ---- wounds the others can see: blood soaking through clothes and armour, cuts on the face ----
## absolute rest positions of the model (front is -Z), size, health share below which it shows
const WOUNDS := [
	["spine", Vector3(-0.06, 1.3, -0.176), Vector3(0.11, 0.09, 0.01), 0.8],
	["upperarm.R", Vector3(-0.215, 1.25, -0.062), Vector3(0.07, 0.08, 0.01), 0.65],
	["head", Vector3(0.05, 1.655, -0.121), Vector3(0.032, 0.045, 0.008), 0.5],
	["thigh.L", Vector3(0.1, 0.78, -0.082), Vector3(0.09, 0.12, 0.01), 0.4],
	["spine", Vector3(0.07, 1.1, -0.176), Vector3(0.09, 0.1, 0.01), 0.25],
	["head", Vector3(-0.02, 1.6, -0.118), Vector3(0.045, 0.025, 0.008), 0.15],
]
var _wound_nodes: Array = []
func _wounds() -> void:
	if _sk == null:
		return
	if _wound_nodes.is_empty():
		var mat := Game.color_mat(Color(0.3, 0.015, 0.015))
		for w in WOUNDS:
			var bi := _sk.find_bone(w[0])
			if bi < 0:
				_wound_nodes.append(null)
				continue
			var att := BoneAttachment3D.new()
			att.bone_name = w[0]
			_sk.add_child(att)
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = w[2]
			mi.mesh = bm
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			att.add_child(mi)
			mi.transform = _sk.get_bone_global_rest(bi).affine_inverse() * Transform3D(Basis(), w[1])
			mi.visible = false
			_wound_nodes.append(mi)
	var f := hp / maxf(max_hp, 1.0)
	for i in WOUNDS.size():
		var n = _wound_nodes[i]
		if n:
			n.visible = dead or downed and i < 3 or f < float(WOUNDS[i][3])

## When the health drops (seen on every machine, health is synced) a little red falls on the ground.
var _blood_hp := -1.0
var _blood_t := 0.0
func _blood_watch(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_blood_watch(delta)
	PerfLog.took("voják._blood_watch", _pt)

func _pl_blood_watch(delta: float) -> void:
	if mission == null:
		return
	if _blood_hp < 0.0:
		_blood_hp = hp
	if hp < _blood_hp - 0.5:
		Game.blood_splat(mission, global_position + Vector3(randf_range(-0.25, 0.25), 0.6, randf_range(-0.25, 0.25)),
			Color(0.35, 0.02, 0.02), clampf((_blood_hp - hp) * 0.05, 0.2, 0.6))
	_blood_hp = hp
	# bleeding or down: a drop now and then (a bandaged wound does not drip, however bad)
	if (downed or bleeding > 0.0) and not dead:
		_blood_t -= delta
		if _blood_t <= 0.0:
			_blood_t = randf_range(0.6, 1.4)
			Game.blood_splat(mission, global_position + Vector3(0, 0.5, 0), Color(0.3, 0.02, 0.02), randf_range(0.08, 0.15))

## Hit: the trunk and the head jerk (tp_hit_1, _2...: one at random), on top of whatever he does.
var _hit_id := ""
var _throw_n := 0      # thrown things, for the same name on every peer
var _hit_t := 0.0
var _hp_seen := -1.0
func _hit_overlay(delta: float) -> void:
	if _hit_id == "" or _sk == null:
		return
	var clip := AnimClips.get_clip(_hit_id)
	_hit_t += delta
	if clip.is_empty() or _hit_t >= float(clip.get("delka", 0.6)) or dead:
		_hit_id = ""
		return
	var p0 := AnimClips.pose(clip, 0.0)
	var pt := AnimClips.pose(clip, _hit_t)
	for bn in pt:
		var i := _bone(bn)
		if i >= 0 and p0.has(bn):
			var add := Quaternion.from_euler(p0[bn]).inverse() * Quaternion.from_euler(pt[bn])
			_sk.set_bone_pose_rotation(i, _sk.get_bone_pose_rotation(i) * add)

## (0.70+) Ari: dead in a co-op mission - watch the living teammates (scripts/spectator.gd).
## Meanwhile the own body lies where he fell (others see it there too).
var spectator: Node = null
var _aim_dropped := false

## (2026-11-26, Ari: died while aiming through a scope - the eyepiece circle with the own see-through
## gun stayed in the middle of the spectator view) Death ends the aiming: no sight, no scope
## picture, no first-person gun or hands. Once, the first frame dead.
func _drop_aim() -> void:
	if _aim_dropped:
		return
	_aim_dropped = true
	aiming = false
	bracing = false
	_sight_on = false
	scope_r = 0.0
	if _scope_vp:
		_scope_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if _scope_canvas:
		_scope_canvas.queue_redraw()
	if cam:
		cam.fov = Game.fov
	for h in [gun, gun_l]:
		if h:
			h.visible = false
func _spectate(delta: float) -> void:
	_drop_aim()
	if spectator == null and not mission.finished and Game.cmd_arg("nospect", "") == "" \
			and not (mission.has_method("home") and mission.home()) and Spectator.wanted(mission, self):
		spectator = Spectator.new()
		spectator.me = self
		spectator.mission = mission
		mission.add_child(spectator)
	if spectator != null and is_instance_valid(spectator) and spectator.active():
		if not body.visible or _self_shadow:
			show_self_body(true)
			_apply_gear()
		_animate_body(delta)

func _remote_visuals() -> void:
	var _pt := PerfLog.t0()
	_pl_remote_visuals()
	PerfLog.took("voják._remote_visuals", _pt)

func _pl_remote_visuals() -> void:
	if _hp_seen >= 0.0 and hp < _hp_seen - 0.5 and not dead and not downed:
		var ids := []
		for k in range(1, 9):
			if AnimClips.get_clip("tp_hit_%d_vse" % k).is_empty():
				break
			ids.append("tp_hit_%d_vse" % k)
		if not ids.is_empty():
			_hit_id = ids[randi() % ids.size()]
			_hit_t = 0.0
	_hp_seen = hp
	if act != _act_seen:
		_act_seen = act
		_act_t = 0.0
	_fit_body_shape()
	_remote_steps()
	_show_items(held, held_l, held_back)
	head.rotation.x = pitch
	_lean_apply()
	flash.visible = light_on and not downed
	# 0.62 výkon: baterka spoluhráče svítí, ale stín (scéna znovu za každého hráče) jen na vysoké stíny
	if flash.shadow_enabled != (Game.shadows >= 2):
		flash.shadow_enabled = Game.shadows >= 2
	_place_flash()
	_flicker(get_physics_process_delta_time())
	_apply_gear()
	_animate_body(get_physics_process_delta_time())
	_wounds()
	label.text = display_name + (" [!]" if downed else (" [PANIKA]" if panic != "" else ""))
	label.modulate = Color(1, 0.4, 0.3) if downed else Color(0.6, 0.85, 1.0)
