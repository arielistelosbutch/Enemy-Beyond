extends Node3D
## One mission: builds the night, the random map, spawns the team and the
## aliens (the host decides, everybody sees the same), judges the end.

const PlayerScript := preload("res://scripts/player.gd")
const AlienScript := preload("res://scripts/alien.gd")
const MeleeScript := preload("res://scripts/melee_alien.gd")
const DroneScript := preload("res://scripts/drone_alien.gd")
const HitMarks := preload("res://scripts/hit_marks.gd")
const BossScript := preload("res://scripts/boss.gd")
const AL := preload("res://scripts/alien_last.gd")     # (2026-11-27: the last alien does not hide for ever)
const AD := preload("res://scripts/ai_director.gd")     # (0.64: tension instead of fixed times; the players' styles)
const CivScript := preload("res://scripts/civilian.gd")
const MapGen := preload("res://scripts/map_gen.gd")
const Hud := preload("res://scripts/hud.gd")

var map := {}
var actors: Node3D
var spawner: MultiplayerSpawner
var hud: CanvasLayer
var voice: Node
var music: AudioStreamPlayer
var _ready_peers := {}
var _spawned := false
var finished := false
var aliens_total := 0
var next_alien_id := 0
var civs_total := 0
var crew_names := []
var crew_group := ""
var hit_cut := 0.0          # (0.80) the hit right now cuts through this share of the armour (alloy sabre RZ-94)
var hit_quiet := false      # (0.72.5) the hit right now is silent: a silenced shot, a knife, a baton
var hit_kind := ""          # what is hitting an alien right now: bullet / plasma / explosion        # races on this mission (for the result / archive)
var t := 0.0
var combat_t := -100.0     # last time an alien fired
var _amb_t := 14.0
var _stalk_t := 80.0
var _cows := 2
const CALM_TIME := 60.0
var env: Environment
var moon: DirectionalLight3D
var _flash_t := 0.0          # lightning
var _storm_t := 35.0
var _radio_done := {}
var _power_out := false
var rain: GeometryInstance3D     # GPUParticles3D (Forward+/Mobile) or CPUParticles3D (Compatibility)
var rain_gpu := false             # GPU rain: never switched off, a roof stops the drops (height field)
var rain_field: GPUParticlesCollisionHeightField3D
var _phantom: Node3D
var _phantom_t := 0.0
var _hallu_t := 20.0

## Weather: chosen from the mission seed (every machine picks the same) unless the
## mission says. storm = rain + lightning, rain, fog, overcast, clear (moonlit).
## (2026-11-27) The briefing said "jasno, svítí měsíc" / "zataženo, tma" even at noon: by the time of day.
func weather_name() -> String:
	var ph := phase()
	if ph == "noc" or not WEATHER_DAY.has(weather):
		return WEATHER_NAMES.get(weather, weather)
	return WEATHER_DAY[weather] if ph == "den" else WEATHER_DUSK.get(weather, WEATHER_DAY[weather])

const WEATHER_DAY := {"clear": "jasno", "overcast": "zataženo"}
const WEATHER_DUSK := {"clear": "jasno, slunce nízko nad obzorem", "overcast": "zataženo, šero"}
const WEATHER_NAMES := {"snow": "sněží", "storm": "bouřka", "rain": "déšť", "fog": "hustá mlha", "overcast": "zataženo, tma", "clear": "jasno, svítí měsíc",
	"downpour": "liják", "blizzard": "vánice", "sandstorm": "písečná bouře"}
## (2026-12-09, Ari: „tam kde to dává smysl déšť, liják a bouřky, sníh, vánice, mlha“) the heavier
## kinds behave like their base for everything that is not the look and the sound (wet ground, NVG,
## tracks, what the aliens hear...): a downpour is rain, a blizzard is snow, a sandstorm is a mist.
const WX_BASE := {"downpour": "rain", "blizzard": "snow", "sandstorm": "fog"}
static func base_of(w: String) -> String:
	return WX_BASE.get(w, w)
func wx_base() -> String:
	return base_of(weather)
## The weather of the place: chances by the ground of the mission (its climate) - [kind, weight].
## Temperate: rain, storms, mist; tropics: downpours and storms; ice: snow and blizzards;
## desert: clear, now and then a sandstorm; dry steppe: mostly clear, dust, a rare storm.
const WX_CLIMATE := {
	"temperate": [["storm", 0.16], ["downpour", 0.06], ["rain", 0.2], ["fog", 0.2], ["overcast", 0.16], ["clear", 0.22]],
	"tropic": [["storm", 0.28], ["downpour", 0.24], ["rain", 0.14], ["fog", 0.1], ["overcast", 0.1], ["clear", 0.14]],
	"snow": [["snow", 0.34], ["blizzard", 0.2], ["fog", 0.14], ["overcast", 0.14], ["clear", 0.18]],
	"desert": [["clear", 0.56], ["overcast", 0.14], ["sandstorm", 0.24], ["storm", 0.06]],
	"dry": [["clear", 0.46], ["overcast", 0.2], ["sandstorm", 0.1], ["rain", 0.08], ["storm", 0.08], ["fog", 0.08]],
}
static func climate_pick(terr: String, x: float) -> String:
	var tab: Array = WX_CLIMATE.get(terr, WX_CLIMATE["temperate"])
	var sum := 0.0
	for e in tab:
		sum += float(e[1])
	var acc := 0.0
	for e in tab:
		acc += float(e[1]) / sum
		if x < acc:
			return e[0]
	return tab[-1][0]
var weather := "storm"
var _moon_base := 0.12
var _amb_base := 0.2
var _fog_base := 0.07
var _bg_base := Color(0.015, 0.02, 0.045)
var _wind_base := 1.0

func _pick_weather() -> void:
	var w: String = Net.mission_params.get("weather", Game.cmd_arg("weather", ""))
	if w == "" or not WEATHER_NAMES.has(w):
		var r := RandomNumberGenerator.new()
		r.seed = Net.mission_seed * 31 + 7
		var x := r.randf()
		if Game.cmd_arg("oldwx", "") != "":
			w = "storm" if x < 0.28 else ("rain" if x < 0.46 else ("fog" if x < 0.66 else ("overcast" if x < 0.82 else "clear")))
		else:
			w = climate_pick(String(Net.mission_params.get("terrain", Game.cmd_arg("terrain", "temperate"))), x)
	# snow country: rain falls as snow
	var terr := String(Net.mission_params.get("terrain", Game.cmd_arg("terrain", "")))
	if terr == "snow" and base_of(w) in ["rain", "storm"]:
		w = "blizzard" if w in ["storm", "downpour"] else "snow"
	elif terr == "desert" and w in ["rain", "fog", "downpour"]:
		w = "clear"
	elif terr != "snow" and base_of(w) == "snow":
		w = "downpour" if w == "blizzard" else "rain"
	elif not terr in ["desert", "dry"] and w == "sandstorm":
		w = "fog"
	if Net.mission_params.get("type", "") in ["mars", "home", "alienbase"] or Net.mission_params.has("base"):
		w = "clear"
	weather = w

# ---- ready check: after the briefing everyone confirms; the night starts together ----------
var go := false
var ready_ids := {}

## Called when this player presses Enter in the ship.
var _me_ready := false
func i_am_ready() -> void:
	if _me_ready:
		return
	_me_ready = true
	_set_ready.rpc_id(1)

## The local briefing has been read: into the ship (the ramp stays shut until all are ready).
func brief_done() -> void:
	go = true
	if mtype() == "base" and indoor():
		Game.play_ui(self, "fuse_out", -2)    # the fuses go: a clunk, a dying hum, the dark
	if Game.autotest() != "":
		i_am_ready()

@rpc("any_peer", "call_local", "reliable")
func _set_ready() -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	ready_ids[id if id != 0 else 1] = true
	_ready_state()

func _ready_state() -> void:
	var need: Array = roster().keys() if not roster().is_empty() else [1]
	var n := 0
	for id in need:
		if ready_ids.has(id):
			n += 1
	_ready_sync.rpc(n, need.size(), n >= need.size())

## After the briefing: a few seconds inside the Kondor with the ramp closed (check the gear),
## then the ramp drops and the night begins. The aliens wait for the ramp too.
const PREP_TIME := 10.0
var prep_left := PREP_TIME      # > 0 = the ramp is shut (it opens when everyone pressed Enter)
var _prep_note := 0.0
var _door: Node3D
var _side_shut: Array = []      # (2026-12-06) bodies holding the side doors shut in the prep

func started() -> bool:
	return go and prep_left <= 0.0

func _build_door() -> void:
	if not map.has("door"):
		prep_left = 0.0
		return
	_door = Node3D.new()
	_door.name = "KondorDoor"
	add_child(_door)
	_door.global_position = map["door"]
	var body := StaticBody3D.new()
	_door.add_child(body)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(3.2, 2.8, 0.14)
	cs.shape = bs
	cs.position = Vector3(0, 1.4, 0)
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(3.0, 2.7, 0.12)
	mi.mesh = bm
	mi.material_override = Game.mat("skyranger", 0.5)
	mi.position = Vector3(0, 1.35, 0)
	_door.add_child(mi)
	# (0.7x) the transport's own ramp is the door now (the box only when a model has none)
	mi.visible = _ship_ramp() == null
	# the side doors (a ship model that has them): shut like the ramp, gone when it is down
	for sp in map.get("side_doors", []):
		var sb := StaticBody3D.new()
		sb.name = "SideDoorShut"
		var scs := CollisionShape3D.new()
		var sbs := BoxShape3D.new()
		sbs.size = Vector3(0.14, 2.0, 1.04)
		scs.shape = sbs
		scs.position = Vector3(0, 1.0, 0)
		sb.add_child(scs)
		add_child(sb)
		sb.global_position = sp
		_side_shut.append(sb)
	# a red lamp above the ramp: red while closed, green when open
	var lamp := OmniLight3D.new()
	lamp.name = "Lamp"
	lamp.light_color = Color(1.0, 0.15, 0.1)
	lamp.light_energy = 1.4
	lamp.omni_range = 4.0
	add_child(lamp)
	lamp.global_position = map["door"] + Vector3(0, 2.5, -0.6)
	if Game.autotest() != "" and Game.cmd_arg("prep", "") == "":
		prep_left = 0.0

## (0.7x) Our transport on the landing site with a ramp of its own (null = no model / no ramp).
var _ramp_ship: Node3D
var _ramp_done := false
func _ship_ramp() -> Node3D:
	if _ramp_ship == null:
		for s in get_tree().get_nodes_in_group("our_ship"):
			if s.find_child("Ramp", true, false):
				_ramp_ship = s
	return _ramp_ship

## The ramp goes with the door: shut in the prep, falls open with it, then stays down.
func _ramp_tick() -> void:
	if _ramp_done or _ship_ramp() == null:
		return
	var open := 0.0
	if _door:
		open = _door.rotation.x / (PI / 2 + 0.18)
	elif prep_left <= 0.0:
		open = 1.0
		_ramp_done = true
	Game.ship_ramp(_ramp_ship, open)

func _prep_tick(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_prep_tick(delta)
	PerfLog.took("mise._prep_tick", _pt)

func _pl_prep_tick(delta: float) -> void:
	_ramp_tick()
	if not go or prep_left <= 0.0 and _door == null:
		return
	if prep_left > 0.0:
		if Input.is_action_just_pressed("ready") and not hud.inventory_open:
			i_am_ready()
			Game.play_ui(self, "clink", -10)
		_prep_note -= delta
		if _prep_note <= 0.0 and hud:
			_prep_note = 1.0
			var cnt := " (připraveno %d/%d)" % [hud.ready_n, hud.ready_total] if hud.ready_total > 1 else ""
			hud.message(("PŘIPRAVEN - čeká se na ostatní%s." % cnt) if _me_ready else ("V LODI: vybav se (I), domluvte se. ENTER = připraven%s." % cnt), 1.3)
		return
	if _door:
		# the ramp falls outwards and becomes the walkway
		_door.rotation.x = minf(_door.rotation.x + delta * 1.6, PI / 2 + 0.18)
		var lamp: OmniLight3D = get_node_or_null("Lamp")
		if lamp:
			# (2026-11-27, živý test) zelená jen jako kontrolka: dřív 1,4 / 4 m zbarvila celou kabinu
			lamp.light_color = Color(0.2, 1.0, 0.3)
			lamp.light_energy = 0.35
			lamp.omni_range = 2.2
		if _door.rotation.x >= PI / 2 + 0.17:
			_door.queue_free()
			_door = null
		if _door == null or _door.rotation.x > 0.6:
			for sb in _side_shut:
				if is_instance_valid(sb):
					(sb as Node).queue_free()
			_side_shut.clear()

@rpc("authority", "call_local", "reliable")
func _ready_sync(n: int, total: int, all: bool) -> void:
	if hud:
		hud.ready_count(n, total)
	if all and prep_left > 0.0:
		go = true
		prep_left = 0.0
		if hud:
			hud.brief_go()
			hud.message("Rampa dole. Hodně štěstí.", 2.0)
		Game.play_ui(self, "ramp", -2)

## How much louder footsteps are on this ground (snow crunches).
func step_noise() -> float:
	return 1.6 if map.get("terrain", "") == "snow" else 1.0

## Rain drowns what the aliens do: their sounds are quieter for the team.
func alien_db() -> float:
	return {"rain": -7.0, "storm": -10.0, "snow": -3.0, "downpour": -12.0, "blizzard": -8.0, "sandstorm": -6.0}.get(weather, 0.0)

## Solo: the helper drone (made when the lone mercenary is on the ground).
var guard_drone: Node = null
func _guard_drone_tick() -> void:
	var _pt := PerfLog.t0()
	_pl_guard_drone_tick()
	PerfLog.took("mise._guard_drone_tick", _pt)

func _pl_guard_drone_tick() -> void:
	if guard_drone != null or not solo() or home() or local() or finished:
		return
	if local_player() == null:
		return
	guard_drone = preload("res://scripts/guard_drone.gd").new()
	guard_drone.mission = self
	add_child(guard_drone)
	guard_drone.global_position = local_player().global_position + Vector3(0, 2.0, 0)

## The first moments after landing: nobody waits at the ramp. Aliens do not notice a man
## near the ship for the first SAFE_LANDING seconds.
const SAFE_LANDING := 45.0
const LZ_CLEAR := 40.0
func landing_safe(p: Node3D) -> bool:
	if mtype() == "base":
		return t < BASE_WAKE      # our base: they have only just broken in, the team is still waking up
	# (2026-11-26 Ari: shot down the ramp at once) 30 m round the ship, on easy a quarter minute longer
	return t < SAFE_LANDING + (15.0 if Game.easy() else 0.0) and map.get("evac", Vector3.ZERO) != Vector3.ZERO and p.global_position.distance_to(map["evac"]) < SAFE_LZ_R and not mtype() in ["base", "home"]
const SAFE_LZ_R := 30.0
## Our base attacked: for the first seconds the aliens are still coming in and have not found anyone.
const BASE_WAKE := 15.0

## (tests) A solid block in the world.
func map_box(pos: Vector3, size: Vector3) -> StaticBody3D:
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	sb.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	sb.add_child(mi)
	add_child(sb)
	sb.global_position = pos
	return sb

## Played alone (nobody to drag you back up): the aliens go a little easier. Co-op gets it all.
func solo() -> bool:
	return roster().size() <= 1

func calm() -> bool:
	return t < CALM_TIME

func _ready() -> void:
	name = "Mission"
	if not _oldfx():
		get_tree().node_added.connect(_fx_no_shadow)
	_local = bool(Net.mission_params.get("local", false))
	if not _local:
		# (a left-over offline branch from a base walk must never swallow a real mission)
		get_tree().set_multiplayer(null, get_path())
	if local():
		# a base walk of one's own while the host is busy on the globe: this branch runs offline
		# (the connection to the host stays alive above it)
		var api := SceneMultiplayer.new()
		api.multiplayer_peer = OfflineMultiplayerPeer.new()
		get_tree().set_multiplayer(api, get_path())
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Game.camo = Game.camo_for(Net.mission_params if not Net.mission_params.is_empty() else {"type": "crash"})
	_pick_weather()
	_environment()
	Game.load_step(0.03)        # 0.72: the loading bar (the map reports on from here)
	if mtype() == "alienbase":
		map = preload("res://scripts/alien_base_gen.gd").new().build(self, Net.mission_seed, Net.mission_params)
		_underground_env()
	else:
		map = (preload("res://scripts/base_gen.gd").new() if indoor() else MapGen.new()).build(self, Net.mission_seed, Net.mission_params)
	if indoor():
		_home_env()
	_hang_doors()
	_core_hums()
	if home():
		_base_people()
	Game.load_step(Game.BUILD_MAP_TO)
	if multiplayer.is_server():
		_nav_prime()
	Game.load_step(0.92)
	# 0.62 výkon: stíny lamp jen blízko kamery, měsíc ve 2 pásmech (Game.shadow_light / shadow_sun)
	for l in find_children("*", "Light3D", true, false):
		if l is DirectionalLight3D:
			Game.shadow_sun(l)
		else:
			Game.shadow_light(l)
	# 0.62 výkon: drobnosti a tráva se kreslí jen do vzdálenosti podle velikosti (Game.far_cull)
	if Game.cmd_arg("detail", "") != "":
		Game.detail = int(Game.cmd_arg("detail", "1"))
	if Game.cmd_arg("lod", "") != "off":
		Game.far_cull(find_child("Nav", true, false))
	actors = Node3D.new()
	actors.name = "Actors"
	add_child(actors)
	if Net.mission_params.get("testroom", false) and OS.has_feature("editor"):
		var tr := Node.new()
		tr.set_script(load("res://scripts/test_room.gd"))
		tr.name = "TestRoom"
		add_child(tr)
	spawner = MultiplayerSpawner.new()
	spawner.name = "Spawner"
	add_child(spawner)
	spawner.spawn_path = spawner.get_path_to(actors)
	spawner.spawn_function = _spawn
	Game.load_step(0.95)
	hud = Hud.new()
	add_child(hud)
	voice = preload("res://scripts/voice.gd").new()
	add_child(voice)
	# 0.70 Facelift II: the echo of the place (a reverb on the sounds the game has, no new sounds)
	add_child(preload("res://scripts/room_echo.gd").new())

	# no music: wind, silence and what moves in it
	music = AudioStreamPlayer.new()
	music.stream = Game.loop_stream(_wind_name())
	music.volume_db = -12
	music.bus = "Wind"
	add_child(music)
	music.play()
	var bed := _ambient_bed()
	if bed != "":
		_loop_player(AudioStreamPlayer.new(), bed, -16.0)
	if weather == "storm" or wx_base() == "rain":
		# the rain is loud (it hides your steps - and theirs); under a roof it drums on the roof instead
		_rain_out = AudioStreamPlayer.new()
		_loop_player(_rain_out, rain_loop(weather), RAIN_DB)
		_rain_roof = AudioStreamPlayer.new()
		_loop_player(_rain_roof, "rain_roof", -60.0)
		music.volume_db = -16
	for snd in map["sounds"]:
		var ap := AudioStreamPlayer3D.new()
		ap.unit_size = 2.0
		ap.max_distance = 25.0
		add_child(ap)
		ap.global_position = snd["pos"]
		_loop_player(ap, snd["name"], snd["db"])
	if wx_base() == "snow" or weather == "storm" or wx_base() == "rain" or weather == "sandstorm":
		_build_rain(wx_base() == "snow", rain_amount(weather), weather)
	_wind_loop(weather, false)
	wx = WX.new()
	wx.raw_env = _env_raw
	add_child(wx)
	wx.setup(self)
	if SNOWC.wanted(self):
		snow = SNOWC.new()
		add_child(snow)
		snow.setup(self)
	# (2026-12-10) špína prostředí: mapy, zatékání, mech, prach (EnvGrime) - jen vzhled
	if GRIME.wanted(self):
		grime = GRIME.new()
		add_child(grime)
		grime.setup(self)
	wreck = WreckScript.new()
	add_child(wreck)
	wreck.setup(self)
	# (2026-12-09) obrazové efekty: světlo v mlze, lesk mokra, světlo v místnostech, vlnění vzduchu, vítr v bouřce, film (GfxFx)
	gfx = GfxFx.new()
	add_child(gfx)
	gfx.setup(self)
	# (2026-12-10) živé město: prádlo a vlajky ve větru, papír a listí, ptáci, hmyz u lamp (jen vzhled, bez kolizí)
	life = TownLifeScript.new()
	add_child(life)
	life.setup(self)
	_build_door()
	_ufo_ambience()
	_ship_engine()
	_drone = AudioStreamPlayer.new()
	_drone.stream = Game.loop_stream("low_drone")
	_drone.volume_db = -60.0
	_drone.bus = "Ambient"
	add_child(_drone)
	_drone.play()
	_build_beacons()
	if mtype() == "rescue":
		var vr := RandomNumberGenerator.new()
		vr.seed = Net.mission_seed + 7
		vip_name = VIP_NAMES[vr.randi() % VIP_NAMES.size()]
	if mtype() == "pilot":
		var pr := RandomNumberGenerator.new()
		pr.seed = Net.mission_seed + 7
		vip_name = "Pilot " + PILOT_NAMES[pr.randi() % PILOT_NAMES.size()]
		_pilot_trail()
	if home():
		# (0.7x, Ari: "pořád funguje jako samostatná mise") no briefing, no waiting: out of the lift
		# and walking. A short word on the way back up instead.
		brief_done()
		_home_hello()
	else:
		hud.briefing(_briefing_text() + "\nPočasí: " + weather_name() + ".")
	multiplayer.peer_disconnected.connect(_on_peer_left)
	Net.note.connect(_on_note)
	multiplayer.server_disconnected.connect(func(): _leave("Spojení s hostitelem bylo ztraceno."))
	if Game.autotest() != "":
		var at := Node.new()
		at.set_script(load("res://scripts/autotest.gd"))
		at.mode = Game.autotest()
		at.name = "AutoTest"
		add_child(at)
	if multiplayer.is_server():
		_ready_peers[1] = true
		_maybe_spawn()
		if not _spawned and Net.is_online():
			get_tree().create_timer(float(Game.cmd_arg("loadwait", str(LOAD_WAIT)))).timeout.connect(_load_wait_tick)
	else:
		if Game.autotest() != "" and Game.cmd_arg("readydelay", "") != "":
			await get_tree().create_timer(float(Game.cmd_arg("readydelay", "0"))).timeout    # (test: a slow loader)
		_client_ready.rpc_id(1)
		# the host may still be loading (his Mission not there yet - the message is lost and he
		# would wait for us forever: a black screen). Say it again until we are spawned.
		var tm := Timer.new()
		tm.wait_time = 1.0
		tm.autostart = true
		tm.timeout.connect(func():
			if local_player() != null or finished:
				tm.queue_free()
				return
			_client_ready.rpc_id(1))
		add_child(tm)

## Which wind blows here: forest rustle, polar gale, the thin Martian air...
func _wind_name() -> String:
	if indoor():
		return "base_interior"      # our base is under the ground: no wind, no night outside
	var biome := String(Net.mission_params.get("biome", "farm"))
	match String(map.get("terrain", "")):
		"alienbase": return "cave_ambience"
		"snow": return "polar"
		"mars": return "mars"
		"desert": return "night_silence"
	if biome == "forest":
		return "wind_forest"
	if biome == "mountain":
		return "mountain"
	return "wind"

## What lives under the wind: crickets over the fields, a distant town, humming machines.
func _ambient_bed() -> String:
	if indoor():
		return ""                   # (the base's own hum is the bed already - no crickets in here)
	if mtype() == "base":
		return "base_interior" if indoor() else "ufo_interior"
	if mtype() == "alienbase":
		return "ufo_interior"
	if map.get("terrain", "") in ["mars", "snow"]:
		return ""
	match String(Net.mission_params.get("biome", "farm")):
		"farm": return "night_field"
		"town": return "town_night"
		"industrial": return "industrial"
		"base": return "base_interior"
	return ""

## Animals only outside on Earth: not under the ground, not inside a base, not on Mars.
func critters_here() -> bool:
	return not indoor() and not mtype() in ["base", "alienbase", "home", "mars"] and map.get("terrain", "") != "mars"

## Now and then something out there: a dog in the village, an owl, a cow in the barn.
var _critter_t := 25.0
func _critters(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_critters(delta)
	PerfLog.took("mise._critters", _pt)

func _pl_critters(delta: float) -> void:
	_critter_t -= delta
	if _critter_t > 0.0:
		return
	_critter_t = randf_range(35.0, 80.0)
	if not critters_here() or weather in ["storm", "downpour", "blizzard", "sandstorm"]:
		return
	var biome := String(Net.mission_params.get("biome", "farm"))
	var pool := ["owl"]
	if biome in ["farm", "town"]:
		pool += ["dog", "dog"]
	# (2026-11-30, Ari: „chce to mít opravdu logický podnět toho, co se dá slyšet“) a cow moos only
	# from a live cow standing on this map - from where it stands (see _cow_voice)
	if not cow_near(COW_HEAR).is_empty():
		pool += ["cow"]
	if biome == "forest":
		pool += ["owl"]
	if mtype() == "terror" or biome == "town":
		pool += ["distant_scream"]
	var s: String = pool[randi() % pool.size()]
	var a := randf() * TAU
	var me: Node3D = local_player()
	var c: Vector3 = me.global_position if me else Vector3(map["size"] / 2.0, 0, map["size"] / 2.0)
	if s == "cow":
		var cw: Array = cow_near(COW_HEAR)
		if not cw.is_empty():
			Game.play_at(self, s, (cw[0] as Vector3) + Vector3(0, 1.2, 0), -6)
		return
	Game.play_at(self, s, c + Vector3(cos(a), 0.2, sin(a)) * randf_range(30.0, 55.0), -6)

## (2026-12-09, Ari: „bučení se musí odizolovat od toho, co je ve městě a co dává smysl“) kráva je
## slyšet jen do COW_HEAR m a jen tomu, kdo nestojí v zástavbě (dům, obchod, hospoda, ulice, benzinka,
## parkoviště ani blok hned vedle nich) - mezi domy vesnice ani ve městě nebučí nic.
const COW_HEAR := 40.0
const BUILT := ["house", "house2", "shop", "pub", "fuel", "parking", "warehouse", "barracks", "hangar", "yard", "containers", "tanks", "radar", "park"]
func built_up(p: Vector3) -> bool:
	if String(Net.mission_params.get("biome", map.get("biome", "farm"))) != "farm":
		return true
	var cells: Array = map.get("cells", [])
	if cells.is_empty():
		return false
	var bx := int(floor(p.x / MapGen.BLOCK))
	var bz := int(floor(p.z / MapGen.BLOCK))
	var near := 0
	for dx in [-1, 0, 1]:
		for dz in [-1, 0, 1]:
			var x: int = bx + dx
			var z: int = bz + dz
			if x < 0 or z < 0 or x >= cells.size() or z >= (cells[x] as Array).size():
				continue
			var k := String(cells[x][z])
			if k in BUILT or k.begins_with("street"):
				if dx == 0 and dz == 0:
					return true       # stojí přímo v zástavbě
				near += 1
	return near >= 3                  # obklopený domy = náves, ne pastvina

## A live (standing) cow of this map within @a r m of the local player, as [position], or [].
## Nikdy, když ten, kdo poslouchá, stojí v zástavbě (built_up).
func cow_near(r: float, from := Vector3.INF) -> Array:
	if from == Vector3.INF:
		var me: Node3D = local_player()
		if me == null:
			return []
		from = me.global_position
	if built_up(from):
		return []
	var best := []
	var bd := r
	for cp in map.get("cows_alive", []):
		var d: float = (cp as Vector3).distance_to(from)
		if d < bd:
			bd = d
			best = [cp]
	return best

## The UFO's hatch and the hatches between the halls of a big ship hiss open as someone
## (one of us or one of them) steps through: you hear where they come from.
var _hatch_t := 0.0
var _hatch_busy := {}
func _hatch_tick(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_hatch_tick(delta)
	PerfLog.took("mise._hatch_tick", _pt)

func _pl_hatch_tick(delta: float) -> void:
	_hatch_t -= delta
	if _hatch_t > 0.0:
		return
	_hatch_t = 0.15
	var pts: Array = map.get("ship_doors", []).duplicate()
	if map.get("ufo_door", Vector3.ZERO) != Vector3.ZERO and map.get("ufo", Vector3.ZERO) != Vector3.ZERO and not mtype() in ["base", "mars"]:
		pts.append(map["ufo_door"])
	if pts.is_empty():
		return
	var me: Node3D = local_player()
	var bodies: Array = []
	for p in players():
		if not p.dead:
			bodies.append(p)
	for a in aliens():
		if not a.dead and (me == null or a.global_position.distance_to(me.global_position) < 45.0):
			bodies.append(a)
	for i in pts.size():
		var d: Vector3 = pts[i]
		var near := false
		for b in bodies:
			var bp: Vector3 = (b as Node3D).global_position
			if absf(bp.y - d.y) < 2.5 and Vector2(bp.x - d.x, bp.z - d.z).length() < 1.5:
				near = true
				break
		if near and not _hatch_busy.get(i, false):
			Game.play_at(self, "ufo_door", d + Vector3(0, 1.4, 0), -6.0, randf_range(0.95, 1.05))
		_hatch_busy[i] = near

## Our transport waits at the landing zone with the engines idling: you can find it by ear.
func _ship_engine() -> void:
	if map.get("evac", Vector3.ZERO) == Vector3.ZERO or mtype() in ["base", "alienbase"]:
		return
	var heli := String(Net.mission_params.get("transport", "kondor")) == "heli"
	var ap := AudioStreamPlayer3D.new()
	ap.unit_size = 4.0
	ap.max_distance = 45.0
	add_child(ap)
	ap.global_position = map["evac"] + Vector3(0, 2.0, 0)
	_loop_player(ap, "heli_flight" if heli else "dropship_engine", -14.0 if heli else -10.0)

## Dread: a low drone swells when something is close and you cannot see it.
var _drone: AudioStreamPlayer
var _drone_t := 0.0
func _drone_tick(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_drone_tick(delta)
	PerfLog.took("mise._drone_tick", _pt)

func _pl_drone_tick(delta: float) -> void:
	_drone_t -= delta
	if _drone == null or _drone_t > 0.0:
		return
	_drone_t = 0.25
	var me: Node3D = local_player()
	var want := -60.0
	if me and not me.dead:
		var near := 1e9
		for a in aliens():
			if not a.dead:
				near = minf(near, a.global_position.distance_to(me.global_position))
		if near < 28.0:
			want = lerpf(-6.0, -26.0, clampf((near - 6.0) / 22.0, 0.0, 1.0))
	_drone.volume_db = lerpf(_drone.volume_db, want, 0.15)

## The landed (or crashed) ship hums in the dark: you hear it before you see it.
func _ufo_ambience() -> void:
	if not map.has("ufo") or map["ufo"] == Vector3.ZERO or mtype() in ["base", "mars"]:
		return
	var ap := AudioStreamPlayer3D.new()
	ap.unit_size = 5.0
	ap.max_distance = 45.0
	add_child(ap)
	ap.global_position = map["ufo"] + Vector3(0, 1.5, 0)
	_loop_player(ap, "ufo_hum", -6.0)
	# inside the hull it sounds different: a close, breathing machine
	var ins := AudioStreamPlayer3D.new()
	ins.unit_size = 2.0
	ins.max_distance = 9.0
	add_child(ins)
	ins.global_position = map["ufo"] + Vector3(0, 1.2, 0)
	_loop_player(ins, "ufo_interior", -4.0)
	if String(map.get("ufo_kind", "")) in ["battleship", "supply"]:
		# a whole ship around you: the big hull breathes everywhere inside
		var big := AudioStreamPlayer3D.new()
		big.unit_size = 10.0
		big.max_distance = 40.0
		add_child(big)
		big.global_position = map["ufo"] + Vector3(0, 2.0, 0)
		_loop_player(big, "ufo_ship_ambience", -6.0)

const RAIN_DB := -7.0
## The rain loop for a weather (a downpour: the heavy one; "rain_heavy" when Ari records it).
func rain_loop(w: String) -> String:
	if w == "downpour":
		return "rain_heavy" if ResourceLoader.exists("res://assets/sounds/rain_heavy.wav") else "storm"
	return "storm" if w == "storm" else "rain"
## How many drops/flakes/grains (the box around the camera; GPU particles, no shadows).
static func rain_amount(w: String) -> int:
	return {"rain": 380, "storm": 700, "downpour": 1100, "snow": 900, "blizzard": 1400, "sandstorm": 1000}.get(w, 700)
## The wind of a blizzard or a sandstorm: its own loop ("blizzard" / "sandstorm" when recorded,
## till then the wind we have). The player fades with a weather change.
var _wind_out: AudioStreamPlayer
func _wind_loop(w: String, fade: bool) -> void:
	var want := w in ["blizzard", "sandstorm"]
	if not want:
		if _wind_out != null:
			var old := _wind_out
			_wind_out = null
			var tw := create_tween()
			tw.tween_property(old, "volume_db", -60.0, 8.0 if fade else 0.1)
			tw.tween_callback(old.queue_free)
		return
	var snd := w if ResourceLoader.exists("res://assets/sounds/%s.wav" % w) else "wind"
	if _wind_out == null:
		_wind_out = AudioStreamPlayer.new()
		_loop_player(_wind_out, snd, -60.0 if fade else WIND_DB)
		if fade:
			create_tween().tween_property(_wind_out, "volume_db", WIND_DB, 20.0)
	else:
		_loop_player(_wind_out, snd, _wind_out.volume_db)
const WIND_DB := -6.0
func rain_db() -> float:
	return RAIN_DB
## (2026-11-17) Weather that lives through the mission: changes, wet ground, wind, tracks (scripts/weather_fx.gd).
const WX := preload("res://scripts/weather_fx.gd")
var wx: Node
const SNOWC := preload("res://scripts/snow_cover.gd")
var snow: Node
const GRIME := preload("res://scripts/env_grime.gd")
var grime: Node
const WreckScript := preload("res://scripts/wreck.gd")
var life: Node             # (2026-12-10) TownLife - jen vzhled, bez kolizí, každý počítač sám
const TownLifeScript := preload("res://scripts/town_life.gd")
var gfx: Node              # (2026-12-09) GfxFx - jen vzhled, každý počítač sám
var wreck: Node            # (27. 11.) stromy a auta: hoří, padají, vybuchují
var under_roof := false      # the local camera is under a roof (rain drums on it, the sights fog up)
var _env_raw := {}
var _rain_out: AudioStreamPlayer
var _rain_roof: AudioStreamPlayer

func _loop_player(ap: Node, sname: String, db: float) -> void:
	ap.stream = Game.loop_stream(sname)
	ap.volume_db = db
	ap.bus = "Ambient"
	if not ap.is_inside_tree():
		add_child(ap)
	ap.play()

func _briefing_text() -> String:
	var mp: Dictionary = Net.mission_params
	if not mp.is_empty():
		var h: float = float(mp.get("hour", 2.0))
		var flavor := {
			"crash": "UFO se po zásahu zřítilo do krajiny. Část posádky mohla pád přežít a bude hledat úkryt. Postupujte od vraku, prohledejte okolí a každého vetřelce, kterého najdete, zneškodněte.",
			"landed": "Radar hlásí neporušenou loď na zemi. Posádka se pohybuje venku a o nás zatím neví. Využijte překvapení: přiblížit se potichu, zaujmout pozice a udeřit naráz.",
			"abduction": "Z usedlostí v okolí zmizeli lidé, místní hlásí světla nad krajinou. Nepřítel je pořád v oblasti. Prohledejte ji dům po domu a každého vetřelce zneškodněte. Možná ještě není pozdě.",
			"mars": "Tohle je konec cesty. Pelikán přistál na Marsu u vstupu do jejich velína. Uvnitř je Velký mozek, který řídí celou invazi. Kryje ho štít ze tří pylonů: nejdřív pylony, pak mozek. Ústup není. Hodně štěstí, vojáci.",
			"rescue": "Z oblasti, kde přistálo UFO, vysílá nouzový maják. Vysílá ho člověk, který o nepříteli ví víc, než je zdrávo - a oni po něm jdou. Musíme ho najít dřív než oni. Směr a vzdálenost k signálu ukazuje ukazatel nahoře na obrazovce.",
			"alienbase": "Výslech zajatce nám dal polohu jejich základny: jeskyně vykopané hluboko ve skále. Sjedete šachtou dolů. Někde v hloubce je velitelské centrum s řídicím jádrem - to musí být zničeno. Podle výslechu drží v líhni zajaté lidi. Kdo z nich žije, jde domů s námi.",
			"sabotage": "Nepřítel rozmístil v krajině tři majáky, kterými navádí své lodě. Dokud stojí, budou přicházet posily. Najděte je, zničte všechny tři a okamžitě se stáhněte.",
			"base": "Poplach! Nepřítel přistál přímo nad námi a vyřadil pojistky, svítí jen nouzové osvětlení. Pronikají dovnitř hangárem a šachtou výtahu, ve vlnách. Ústup není kam. Držte chodby, kryjte se navzájem a zničte každého, kdo projde." if Net.mission_params.has("base") else "Poplach! Nepřítel přistál u základny v rokli. Kondor zůstává na ploše, evakuace nebude. Útočí ve vlnách od okraje rokle. Zaujměte obranu a zničte každého, kdo se přiblíží.",
			"radar": "Spojenecká radarová stanice přestala vysílat. U areálu přistálo UFO a jeho posádka vyřadila proud. Areál napájejí tři rozvodny, každá svou část. Obnovte proud ve všech třech a pak zapněte radar z pultu v domku pod věží. Bez radaru je nebe nad celou oblastí slepé.",
			"pilot": "Náš Sokol byl sestřelen. Pilot se katapultoval, ale vysílačku nemá - maják zůstal ve vraku. Je zraněný a nejspíš se ukryl nedaleko místa pádu. Nepřítel ho hledá také. Najděte ho dřív než oni, nikoho tam nenecháme.",
			"quarantine": "Armáda uzavřela městečko kvůli nákaze neznámého původu. Zdroj je podle všeho v jednom z domů a musí být zničen. Zdravé obyvatele evakuujte Kondorem. Pozor: ne každý, kdo vypadá zdravě, zdravý je.",
			"bug": "Neporušená loď přistála a posádka je venku. Tentokrát ji nezničíme - chceme vědět, kam poletí. Technici připravili štěnici, která se přichytí na trup. Připevněte ji tak, aby si vás nikdo nevšiml. Jakmile vás odhalí, loď odstartuje a příležitost je pryč.",
			"convoy": "Vojenský konvoj s nákladem pro Projekt X zastavil nepřítel na silnici. Čelo kolony hoří, o řidičích nemáme zprávy. Pro náklad je na cestě vrtulník. Do jeho příletu náklad udržte za každou cenu.",
			"recovery": "Tady padl náš tým. Těla leží tam, kde boj skončil, a s nimi jejich výstroj. Nepřítel odsud neodešel celý a počítá s tím, že se vrátíme. Pro padlé jdeme my. Postupujte opatrně a nikoho dalšího neztraťte.",
			"terror": "Nepřítel napadl městečko, spojení s místními je přerušené. Musíme najít a zachránit co nejvíc civilistů. Každého vetřelce, kterého najdete, zneškodněte.",
		}
		var terr: String = {"snow": "\nTerén: sníh.", "desert": "\nTerén: poušť.", "dry": "\nTerén: vyprahlá step.", "tropic": "\nTerén: tropy."}.get(mp.get("terrain", ""), "")
		var task := "ÚKOL: zneškodnit posádku a vrátit se do Kondoru.\nOmráčení vetřelci mají pro výzkum velkou cenu. Co vetřelci upustí, posbíráme při odletu."
		match String(mp.get("type", "")):
			"mars": task = "ÚKOL: zničit tři pylony štítu a Velký mozek. Návrat není."
			"rescue": task = "ÚKOL: najít a přivést do Kondoru živého - ostatní vetřelci jsou až na druhém místě (F u něj = půjde za tebou)."
			"sabotage": task = "ÚKOL: zničit všechny tři majáky (drž F 3 s u majáku, nálož bouchne za 8 sekund) a vrátit se do Kondoru."
			"terror": task = "ÚKOL: zachránit co nejvíc civilistů (F u vyděšeného civilisty = půjde za tebou do Kondoru) a zneškodnit všechny vetřelce."
			"radar": task = "ÚKOL: obnovit proud ve třech rozvodnách (drž F 3 s u skříně) a pak v domku pod věží zapnout radar. Posádka lodi je rozlezlá po areálu."
			"alienbase": task = "ÚKOL: najít velitelské centrum, zničit řídicí jádro (výbuch!) a vrátit se k šachtě. Zajatce z líhně vezměte s sebou (F u nich)."
			"pilot": task = "ÚKOL: najít pilota a přivést ho do Kondoru živého (F u něj = půjde za tebou). Začněte u vraku."
			"quarantine": task = "ÚKOL: najít zdroj nákazy a zničit ho (drž F 3 s, nálož bouchne za 8 sekund). Zdravé lidi vezměte do Kondoru (F u nich). Nakažené ne."
			"bug": task = "ÚKOL: potichu dojít k lodi a připevnit štěnici na trup (drž F 3 s u trupu). Pak odlet. Boj s posádkou není potřeba - spíš naopak."
			"convoy": task = "ÚKOL: udržet náklad konvoje, dokud pro něj nepřiletí vrtulník (pilot se hlásí vysílačkou). Pak odlet. Zabít všechny vetřelce není potřeba."
			"base": task = "ÚKOL: ubránit základnu - přežít všechny vlny. Prohra znamená vyrabovanou základnu."
			"recovery": task = "ÚKOL: najít padlé (F u těla = vezmeš jeho výstroj) a odletět. Domů se vrátí jen výstroj toho, kdo ji donese do Kondoru živý. Druhá šance už nebude."
		var learned := ""
		var hb: Dictionary = mp.get("habits", {})
		for who in hb:
			var parts := []
			for it in hb[who]:
				if Campaign.HABIT_TEXT.has(it) and parts.size() < 2:      # two per man: the briefing has to fit
					parts.append(Campaign.HABIT_TEXT[it])
			if not parts.is_empty():
				learned += "\n%s pořád nosí %s." % [who, "; ".join(parts)]
		# (0.57, Ari: no hand-holding - they still learn, nobody tells you how)
		learned = ""
		if Game.camo != "":
			task += "\n\nMaskáče: %s vzor." % Game.CAMO_NAMES.get(Game.camo, Game.camo)
		return "%s\nOblast: %s, místní čas %02d:%02d (%s), mapa %s%s\n\n%s\n\n" % [
			String(mp.get("type_name", "Mise")).to_upper(), mp.get("place", "?"), int(h), int(fmod(h, 1.0) * 60),
			PHASE_NAMES.get(phase(), "noc"), MapGen.SIZE_NAMES.get(mp.get("size", "medium"), "střední"), terr, flavor.get(mp.get("type", "crash"), "")] + task
	var r := RandomNumberGenerator.new()
	r.seed = Net.mission_seed
	var day := r.randi_range(24, 30)
	var hh := r.randi_range(1, 3)
	var mm := r.randi_range(0, 59)
	var places := ["u Telče", "nad Kamenicí", "u Pelhřimova", "pod Javořicí", "u Nové Bystřice"]
	return "%d. dubna 1990, %02d:%02d\nVysočina, samota %s.\n\nRadar zachytil pád neznámého objektu. Od 23:40 nekomunikuje farma Horákových.\nPolicejní hlídka, která sem jela, se nevrátila.\n\nÚKOL: zneškodnit posádku UFO a vrátit se do Kondoru.\nPilot čeká se zapnutými motory." % [day, hh, mm, places[r.randi() % places.size()]]

func volumetric_on() -> bool:
	return Game.volumetric and RenderingServer.get_current_rendering_method() == "forward_plus"

func _post_filter() -> void:
	var cl := CanvasLayer.new()
	cl.layer = 1
	cl.name = "RetroFilter"
	var cr := ColorRect.new()
	cr.set_anchors_preset(Control.PRESET_FULL_RECT)
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://shaders/post.gdshader")
	cr.material = sm
	cl.add_child(cr)
	add_child(cl)
	cl.visible = Game.retro

## Night vision, only on this machine: the picture goes through the tube shader, and the
## world gets a little light of its own (an intensifier sees what the eye does not).
var nvg_on := false
var nvg_ir := false
var _nvg_layer: CanvasLayer
var _nvg_mat: ShaderMaterial
var _nvg_amb := 0.0
var _eyes_amb := 0.0      # (the Night Eye talent's share of the ambient light)

## (2026-11-27) What this machine adds to the weather's ambient light (the tube, the Night Eye):
## a weather change has to carry it over, otherwise turning the NVG off leaves the night pitch black.
func light_extra() -> float:
	return _nvg_amb + _eyes_amb
func set_nvg(on: bool, ir := false) -> void:
	if on == nvg_on and (ir and on) == nvg_ir:
		return
	nvg_on = on
	nvg_ir = ir and on
	if _nvg_layer == null:
		_nvg_layer = CanvasLayer.new()
		_nvg_layer.layer = 1
		_nvg_layer.name = "NvgFilter"
		var cr := ColorRect.new()
		cr.set_anchors_preset(Control.PRESET_FULL_RECT)
		cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sm := ShaderMaterial.new()
		sm.shader = preload("res://shaders/nvg.gdshader")
		var me := local_player()
		if me and Game.has_talent(me.merc, "nocni_oko"):
			sm.set_shader_parameter("grain", 0.035)
		cr.material = sm
		_nvg_mat = sm
		_nvg_layer.add_child(cr)
		add_child(_nvg_layer)
	_nvg_layer.visible = on
	# brighter by the darkness of the hour: at noon it only washes out
	var add := 0.0
	if on:
		add = {"noc": 0.55, "soumrak": 0.25, "svitani": 0.25}.get(phase(), 0.05)
		if nvg_ir:
			add += 0.2 if phase() == "noc" else 0.05
	# NVG-01 only amplifies what light there is: under clouds on a starless night the passive
	# picture is murky and noisy (the illuminator fixes that); in fog the IR comes back off the haze
	var gain := 5.0
	var grain := 0.035 if (local_player() and Game.has_talent(local_player().merc, "nocni_oko")) else 0.1
	if on and not nvg_ir and phase() == "noc" and wx_base() in ["overcast", "rain", "storm"]:
		gain = 2.4
		grain += 0.07
	elif on and nvg_ir and wx_base() == "fog":
		gain = 3.6
		grain += 0.05
	_nvg_mat.set_shader_parameter("gain", gain)
	_nvg_mat.set_shader_parameter("grain", grain)
	_nvg_gain = gain
	_amb_base += add - _nvg_amb
	env.ambient_light_energy += add - _nvg_amb
	_nvg_amb = add

## A bright flash in front of the tube: the gain cannot drop fast enough, the picture burns out green.
func nvg_glare(at: Vector3, reach: float, k: float) -> void:
	if not nvg_on:
		return
	var me := local_player()
	if me == null or me.dead or me.cam == null:
		return
	var d: float = me.cam.global_position.distance_to(at)
	if d > reach:
		return
	var fwd: Vector3 = -me.cam.global_transform.basis.z
	if fwd.dot((at - me.cam.global_position).normalized()) < 0.2:
		return          # (behind you: the tube does not see it)
	var q := PhysicsRayQueryParameters3D.create(at + Vector3(0, 0.3, 0), me.cam.global_position, Game.WORLD)
	if not get_world_3d().direct_space_state.intersect_ray(q).is_empty():
		return
	hud.nvg_overload(clampf(k * (1.3 - d / reach), 0.25, 1.0))

## (0.72, Ari) Bright light in front of the tube. Lamps, fires, a mate's torch in the face, muzzle
## flashes: the intensifier cannot take it and the picture burns out pale - look into a lit street
## lamp and you are blind until you look away (the tube's protection then brings the gain back
## slowly). Your own torch on with the tube down washes out what is near. Day burns it out.
## Only on this machine (each one sees through his own tube).
var nvg_wash := 0.0
var nvg_flick := 1.0           # the battery (player.gd sets it)
var _nvg_gain := 5.0
var _nvg_kick := 0.0
var _nvg_want := 0.0
var _nvg_lights: Array = []
var _nvg_scan := 0.0
var _nvg_eval := 0.0
func _nvg_tick(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_nvg_tick(delta)
	PerfLog.took("mise._nvg_tick", _pt)

func _pl_nvg_tick(delta: float) -> void:
	if not nvg_on or _nvg_mat == null:
		nvg_wash = 0.0
		_nvg_kick = 0.0
		return
	var me := local_player()
	if me == null or me.cam == null:
		return
	_nvg_scan -= delta
	if _nvg_scan <= 0.0:
		_nvg_scan = 2.0
		_nvg_lights = find_children("*", "Light3D", true, false).filter(func(l): return not (l is DirectionalLight3D))
	_nvg_eval -= delta
	if _nvg_eval <= 0.0:
		_nvg_eval = 0.1
		_nvg_want = nvg_light_load(me)
	var want := clampf(_nvg_want + _nvg_kick, 0.0, 0.95)
	_nvg_kick = maxf(0.0, _nvg_kick - delta * 2.2)     # (after: a flash shows even on a long frame)
	# up at once, back down slowly
	nvg_wash = want if want > nvg_wash else maxf(want, nvg_wash - delta * 0.7)
	_nvg_mat.set_shader_parameter("wash", nvg_wash)
	_nvg_mat.set_shader_parameter("gain", _nvg_gain * (1.0 - 0.5 * nvg_wash))
	_nvg_mat.set_shader_parameter("flick", nvg_flick)

## How hard the light in view hits the tube (0 dark .. ~1 blinding).
func nvg_light_load(me: Node) -> float:
	var cam: Camera3D = me.cam
	var eye := cam.global_position
	var fwd := -cam.global_transform.basis.z
	var ss := get_world_3d().direct_space_state
	var sum := 0.0
	var rays := 0
	for l in _nvg_lights:
		if not is_instance_valid(l) or not l.is_visible_in_tree() or l.light_energy < 0.3:
			continue
		if l == me.get("flash") or me.is_ancestor_of(l):
			continue
		var lp: Vector3 = l.global_position
		var to := lp - eye
		var d := to.length()
		var reach: float = (l.omni_range if l is OmniLight3D else l.spot_range) * 2.5
		if d > reach or d < 0.05:
			continue
		var look := fwd.dot(to / d)
		if look < 0.82:
			continue
		var k: float = l.light_energy * (1.0 - d / reach) * smoothstep(0.82, 0.985, look)
		if l is SpotLight3D:
			# a torch only blinds from inside its beam
			var aim: float = (-l.global_transform.basis.z).dot(-to / d)
			if aim < cos(deg_to_rad(l.spot_angle * 1.3)):
				continue
			k *= 2.0
		if k < 0.05:
			continue
		if rays < 8:
			rays += 1
			var q := PhysicsRayQueryParameters3D.create(eye, lp, Game.WORLD)
			q.exclude = [me.get_rid()]
			var hit := ss.intersect_ray(q)
			if not hit.is_empty() and (hit.position as Vector3).distance_to(lp) > 0.4:
				continue
		sum += k
	var burn := sum * 0.35
	# your own torch with the tube down: what it lights near you burns out
	if me.get("light_on"):
		var q2 := PhysicsRayQueryParameters3D.create(eye, eye + fwd * 6.0, Game.WORLD)
		q2.exclude = [me.get_rid()]
		var h2 := ss.intersect_ray(q2)
		burn += 0.3 + (0.45 * (1.0 - eye.distance_to(h2.position) / 6.0) if not h2.is_empty() else 0.0)
	# daylight: the whole picture, unless there is a roof over you
	if phase() == "den":
		var q3 := PhysicsRayQueryParameters3D.create(eye, eye + Vector3(0, 12.0, 0), Game.WORLD)
		burn += 0.15 if not ss.intersect_ray(q3).is_empty() else 0.7
	elif phase() != "noc":
		burn += 0.12
	return clampf(burn, 0.0, 0.95)

## A short flash (a shot) in front of the tube: a jolt of white that fades in a moment.
func nvg_flash(at: Vector3, k: float) -> void:
	if not nvg_on:
		return
	var me := local_player()
	if me == null or me.cam == null:
		return
	var to: Vector3 = at - me.cam.global_position
	var d := to.length()
	if d > 25.0:
		return
	if d > 1.5 and (-me.cam.global_transform.basis.z).dot(to / d) < 0.5:
		return
	_nvg_kick = minf(0.8, _nvg_kick + k * clampf(1.2 - d / 25.0, 0.2, 1.0))

## The Night Eye talent: the eyes get used to the dark (only on this machine).
func night_eyes() -> void:
	var add: float = {"noc": 0.18, "soumrak": 0.08, "svitani": 0.08}.get(phase(), 0.0)
	_eyes_amb += add
	_amb_base += add
	env.ambient_light_energy += add

func set_retro(on: bool) -> void:
	var f := get_node_or_null("RetroFilter")
	if f:
		f.visible = on

func is_day() -> bool:
	return phase() != "noc"

## The local hour of the mission (the globe's clock; quick missions pick it in the menu).
func hour() -> float:
	var mp: Dictionary = Net.mission_params
	if mp.is_empty():
		return 23.0
	return float(mp.get("hour", 23.0 if mp.get("night", true) else 14.0))

## (0.62) How high the sun stands over the mission, in degrees. A campaign mission carries the real
## sun over its place ("sun", Campaign.sun_at - the same sun that lights the globe); a quick mission
## or a test only has the hour: dawn 5:00-7:30, day until 18:00, dusk until 20:30 as before.
func sun_elev() -> float:
	var mp: Dictionary = Net.mission_params
	if mp.is_empty():
		return -30.0
	if mp.has("sun"):
		return float(mp["sun"])
	if not mp.has("hour"):
		return -30.0 if mp.get("night", true) else 40.0
	var h := hour()
	if h >= 5.0 and h < 7.5: return lerpf(Campaign.SUN_NIGHT, Campaign.SUN_DAY, (h - 5.0) / 2.5)
	if h >= 7.5 and h < 18.0: return Campaign.SUN_DAY + 52.0 * sin(PI * (h - 7.5) / 10.5)
	if h >= 18.0 and h < 20.5: return lerpf(Campaign.SUN_DAY, Campaign.SUN_NIGHT, (h - 18.0) / 2.5)
	return -30.0

## Where the sun stands (degrees, 0 north, 90 east): east in the morning, south at noon, west at dusk.
func sun_az() -> float:
	var mp: Dictionary = Net.mission_params
	if mp.has("sun_az"):
		return float(mp["sun_az"])
	return 180.0 + lerpf(-80.0, 80.0, clampf((hour() - 5.0) / 15.5, 0.0, 1.0))

## Night, dawn, day or dusk - from the height of the sun (Campaign.phase_of: the globe agrees).
func phase() -> String:
	if Net.mission_params.is_empty():
		return "noc"
	return Campaign.phase_of(sun_elev(), hour())

## 0 at the edge of the night .. 1 at full day: how far into the light a dawn or a dusk is.
func twilight() -> float:
	return clampf((sun_elev() - Campaign.SUN_NIGHT) / (Campaign.SUN_DAY - Campaign.SUN_NIGHT), 0.0, 1.0)

const PHASE_NAMES := {"noc": "noc", "svitani": "svítání", "den": "den", "soumrak": "soumrak"}

## The sun (or the moon) by the hour: it rises in the east, stands high at noon, sets in the west;
## at dawn and dusk it hangs low and long shadows fall. The moon at night stands still.
func _sky_light() -> void:
	var ph := phase()
	if ph == "noc":
		moon.rotation_degrees = Vector3(-38, 40, 0)
		return
	# (0.62) the real sun over the place (world: -X east, -Z north, +Y up); a sun just under the
	# horizon still lights from a few degrees up, otherwise everything would be in shadow
	var el := deg_to_rad(clampf(sun_elev(), 6.0, 85.0))
	var az := deg_to_rad(sun_az())
	var to_sun := Vector3(-sin(az) * cos(el), sin(el), -cos(az) * cos(el))
	moon.basis = Basis.looking_at(-to_sun, Vector3.UP)

func _environment() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.015, 0.02, 0.045)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.12, 0.14, 0.22)
	env.ambient_light_energy = 0.2
	env.fog_enabled = true
	env.fog_light_color = Color(0.03, 0.04, 0.08)
	env.fog_density = 0.07
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	if volumetric_on():
		# light you can see: the torch beam in the rain, the UFO's glow in the mist
		env.volumetric_fog_enabled = true
		env.volumetric_fog_density = 0.028
		env.volumetric_fog_albedo = Color(0.55, 0.6, 0.7)
		env.volumetric_fog_emission = Color(0.006, 0.008, 0.016)
		env.volumetric_fog_anisotropy = 0.7
		env.volumetric_fog_length = 48.0
		env.volumetric_fog_ambient_inject = 0.15
		env.fog_density = 0.02
		env.glow_enabled = true
		env.glow_intensity = 0.6
		env.glow_bloom = 0.05
		env.glow_hdr_threshold = 1.2
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	moon = DirectionalLight3D.new()
	moon.light_color = Color(0.55, 0.62, 0.9)
	moon.light_energy = 0.12
	moon.shadow_enabled = true
	# the mist must not turn the moon into a second sun (a white disc in the fog)
	moon.light_volumetric_fog_energy = 0.12
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.85
	# (0.62) the night values: a dawn or a dusk near the night edge fades back towards them below
	var nv := [env.background_color, env.ambient_light_color, env.ambient_light_energy, env.fog_light_color,
		env.fog_density, env.volumetric_fog_density, moon.light_color, moon.light_energy, moon.light_volumetric_fog_energy]
	match phase():
		"den":
			# overcast daylight: grey, flat, still uneasy
			env.background_color = Color(0.42, 0.45, 0.5)
			env.ambient_light_color = Color(0.55, 0.58, 0.62)
			env.ambient_light_energy = 0.9
			env.fog_light_color = Color(0.5, 0.52, 0.56)
			env.fog_density = 0.025
			env.volumetric_fog_density = 0.01
			moon.light_color = Color(0.9, 0.9, 0.85)
			moon.light_energy = 0.9
			env.adjustment_saturation = 0.9
		"svitani":
			# dawn: cold lilac sky, a pale pink sun low over the fields, mist still lying
			env.background_color = Color(0.33, 0.3, 0.4)
			env.ambient_light_color = Color(0.45, 0.45, 0.58)
			env.ambient_light_energy = 0.55
			env.fog_light_color = Color(0.4, 0.36, 0.44)
			env.fog_density = 0.035
			env.volumetric_fog_density = 0.02
			moon.light_color = Color(1.0, 0.72, 0.6)
			moon.light_energy = 0.55
			moon.light_volumetric_fog_energy = 0.25
			env.adjustment_saturation = 0.95
		"soumrak":
			# dusk: the sun goes down red behind the trees, the shadows grow long, the east is dark already
			env.background_color = Color(0.3, 0.17, 0.13)
			env.ambient_light_color = Color(0.5, 0.36, 0.34)
			env.ambient_light_energy = 0.45
			env.fog_light_color = Color(0.34, 0.21, 0.16)
			env.fog_density = 0.03
			env.volumetric_fog_density = 0.018
			moon.light_color = Color(1.0, 0.5, 0.25)
			moon.light_energy = 0.75
			moon.light_volumetric_fog_energy = 0.25
			env.adjustment_saturation = 1.1
			env.adjustment_contrast = 1.05
	if phase() in ["svitani", "soumrak"]:
		# (0.62, Ari: "noc, ale svítí jako slunce") the sun just over the horizon lights like the dusk,
		# just under it only a glow is left - continuously, as the globe darkens
		var w := smoothstep(0.0, 1.0, twilight())
		env.background_color = (nv[0] as Color).lerp(env.background_color, w)
		env.ambient_light_color = (nv[1] as Color).lerp(env.ambient_light_color, w)
		env.ambient_light_energy = lerpf(nv[2], env.ambient_light_energy, w)
		env.fog_light_color = (nv[3] as Color).lerp(env.fog_light_color, w)
		env.fog_density = lerpf(nv[4], env.fog_density, w)
		env.volumetric_fog_density = lerpf(nv[5], env.volumetric_fog_density, w)
		moon.light_color = (nv[6] as Color).lerp(moon.light_color, w)
		moon.light_energy = lerpf(nv[7], moon.light_energy, w)
		moon.light_volumetric_fog_energy = lerpf(nv[8], moon.light_volumetric_fog_energy, w)
	_sky_light()
	add_child(moon)
	_env_raw = WX.snap(env, moon)
	_weather_env()

const MOON_CLEAR := 0.22     # the moon on a clear night (was 0.35)
const AMB_CLEAR := 0.22      # the sky's light on a clear night (was 0.3)

## Light, fog and wind by the weather (night values; day keeps its flat grey light).
func _weather_env() -> void:
	var vol := volumetric_on()
	var day := is_day()
	# (0.62) how much of the night look the weather still adds: all at night, fading out through a dawn or dusk
	var nw := 0.0 if phase() == "den" else (1.0 if not day else 1.0 - smoothstep(0.0, 1.0, twilight()))
	match wx_base():
		"clear":
			# a cold moon: you see further - and so do they
			# (2026-11-27, Ari: "měsíc svítil až přehnaně jasně") 0.35 / 0.3 read as a grey day with
			# sharp shadows; a clear night is still a night: you see shapes, not colours
			if nw > 0.0:
				moon.light_energy = lerpf(moon.light_energy, MOON_CLEAR, nw)
				env.ambient_light_energy = lerpf(env.ambient_light_energy, AMB_CLEAR, nw)
				moon.light_volumetric_fog_energy = lerpf(moon.light_volumetric_fog_energy, 0.05, nw)
				env.background_color = env.background_color.lerp(Color(0.03, 0.045, 0.09), nw)
			env.fog_density = 0.006 if vol else 0.03
			env.volumetric_fog_density = 0.008
			_wind_base = 0.6
		"fog":
			# the torch only lights a grey wall
			env.fog_density = 0.05 if vol else 0.14
			env.volumetric_fog_density = 0.07
			env.fog_light_color = Color(0.08, 0.09, 0.1) if not day else env.fog_light_color.lerp(Color(0.6, 0.62, 0.64), 0.5 if phase() == "den" else 0.25)
			_day_mist(day, nw, 0.95)
			_wind_base = 0.25
		"overcast":
			if day and phase() != "den":
				moon.light_energy *= 0.5       # the low sun hidden in the clouds
			if nw > 0.0:
				moon.light_energy = lerpf(moon.light_energy, 0.05, nw)
				env.ambient_light_energy = lerpf(env.ambient_light_energy, 0.14, nw)
				env.background_color = env.background_color.lerp(Color(0.008, 0.01, 0.02), nw)
			_wind_base = 0.9
		"rain":
			_wind_base = 1.1
		"snow":
			# snow throws the little light back: brighter, but the falling flakes close the distance
			env.ambient_light_energy *= 1.6
			env.fog_density = 0.035 if vol else 0.07
			env.fog_light_color = Color(0.25, 0.27, 0.32)
			_wind_base = 0.7
		"storm":
			_wind_base = 1.5
	_weather_heavy(vol, day, nw)
	if Net.mission_params.get("type", "") == "mars":
		# Mars: a rust-red night, dust hanging in the air, a small cold sun gone down
		env.background_color = Color(0.09, 0.03, 0.02)
		env.ambient_light_color = Color(0.45, 0.2, 0.15)
		env.ambient_light_energy = 0.35
		env.fog_light_color = Color(0.25, 0.08, 0.05)
		env.fog_density = 0.02 if vol else 0.045
		moon.light_color = Color(1.0, 0.6, 0.45)
		moon.light_energy = 0.25
		_wind_base = 0.3
	_moon_base = moon.light_energy
	_amb_base = env.ambient_light_energy
	_fog_base = env.fog_density
	_bg_base = env.background_color

## (2026-12-10) Thick volumetric mist swallowed the daylight sky: a foggy noon had a black sky. By day
## the mist leaves the sky alone and carries a little light of its own (the glow: how much); the night
## keeps its look, a dawn or dusk lies between.
func _day_mist(day: bool, nw: float, glow: float) -> void:
	if not day or nw >= 1.0:
		return
	var d := 1.0 - nw
	env.volumetric_fog_sky_affect = lerpf(env.volumetric_fog_sky_affect, 0.0, d)
	env.volumetric_fog_emission = env.volumetric_fog_emission.lerp(env.fog_light_color * glow, d)
	env.background_color = env.background_color.lerp(env.fog_light_color, 0.9 * d)

## (2026-12-09) The heavy kinds on top of their base: a downpour closes the distance with grey
## water, a blizzard is a white wall that moves, a sandstorm turns the air the colour of the ground.
func _weather_heavy(vol: bool, day: bool, nw: float) -> void:
	match weather:
		"downpour":
			env.fog_density += 0.014 if vol else 0.045
			env.volumetric_fog_density = maxf(env.volumetric_fog_density, 0.035)
			env.ambient_light_energy *= 0.85
			if day:
				env.fog_light_color = env.fog_light_color.lerp(Color(0.33, 0.35, 0.39), 0.6)
			_day_mist(day, nw, 0.9)
			_wind_base = 1.6
		"blizzard":
			env.fog_density = 0.07 if vol else 0.15
			env.volumetric_fog_density = 0.06
			env.fog_light_color = Color(0.3, 0.32, 0.38) if nw > 0.5 else Color(0.78, 0.81, 0.87)
			env.background_color = env.background_color.lerp(env.fog_light_color * 0.85, 0.9)   # a whiteout: no sky, only snow
			# the air itself glows white: the volumetric mist covers the sky, so it carries the whiteout
			env.volumetric_fog_albedo = Color(0.95, 0.97, 1.0)
			env.volumetric_fog_emission = Color(0.015, 0.016, 0.02) if nw > 0.5 else Color(0.09, 0.095, 0.11)
			env.volumetric_fog_sky_affect = 0.0     # the volumetric mist would darken it again
			_day_mist(day, nw, 0.9)      # (the far ground by day: white, not black)
			_wind_base = 2.4
		"sandstorm":
			# not as thick as a mist (you still see shapes), but brown-yellow, and it never stands still
			var sand := Color(0.62, 0.46, 0.27) if nw < 0.5 else Color(0.14, 0.1, 0.06)
			env.fog_density = 0.035 if vol else 0.09
			env.volumetric_fog_density = 0.045
			env.volumetric_fog_albedo = Color(0.9, 0.72, 0.5)
			env.volumetric_fog_emission = sand * (0.04 if nw > 0.5 else 0.12)
			env.volumetric_fog_sky_affect = 0.0
			env.fog_light_color = sand
			env.background_color = env.background_color.lerp(sand * 0.85, 0.9)
			env.ambient_light_color = env.ambient_light_color.lerp(Color(0.85, 0.7, 0.5), 0.35)
			_day_mist(day, nw, 0.9)
			moon.light_energy *= 0.55
			_wind_base = 2.6

# ---- spawning (host decides, MultiplayerSpawner replicates) -------------------
@rpc("any_peer", "reliable")
func _client_ready() -> void:
	var id := multiplayer.get_remote_sender_id()
	var again := _ready_peers.has(id)
	_ready_peers[id] = true
	if _spawned and not again and _left_out.has(id) and not finished:
		_late_spawn(id)
		return
	_maybe_spawn()

## (0.72.x) Host: how long the others wait for a friend whose game is still loading the mission.
## Then the team goes without him (he is out of the mission's roster on every machine) - when his
## loading does finish, he is put down by the transport after all (_late_spawn).
const LOAD_WAIT := 90.0
var _left_out := {}
func _load_wait_tick() -> void:
	if not multiplayer.is_server() or _spawned or finished:
		return
	var drop := []
	for id in roster():
		if not _ready_peers.has(id):
			drop.append(id)
	if drop.is_empty():
		return
	var names := []
	for id in drop:
		_left_out[id] = roster()[id].duplicate(true)
		names.append(String(roster()[id].get("name", "?")))
	Net._mission_drop.rpc(drop)
	Net._note.rpc("%s se nenačetl - mise začíná bez něj." % ", ".join(names))
	for id in drop:
		ready_ids.erase(id)
	_ready_state()
	_maybe_spawn()

func _late_spawn(id: int) -> void:
	if not multiplayer.get_peers().has(id):
		return
	var entry: Dictionary = _left_out[id]
	_left_out.erase(id)
	Net._mission_add.rpc(id, entry)
	var sp: Vector3 = map["player_spawns"][roster().size() % map["player_spawns"].size()]
	spawner.spawn({"kind": "player", "peer": id, "pos": sp, "yaw": float(map.get("spawn_yaw", PI)), "merc": entry["merc"], "name": entry["name"]})
	if not go:
		_ready_state()
	Net._note.rpc("%s dorazil na misi." % String(entry.get("name", "?")))

func _maybe_spawn() -> void:
	if _spawned:
		return
	for id in roster():
		if not _ready_peers.has(id):
			return
	_spawned = true
	var i := 0
	for id in roster():
		var sp: Vector3 = map["player_spawns"][i % map["player_spawns"].size()]
		spawner.spawn({"kind": "player", "peer": id, "pos": sp, "yaw": float(map.get("spawn_yaw", PI)), "merc": roster()[id]["merc"], "name": roster()[id]["name"]})
		i += 1
	if home():
		return          # nobody else down here
	var rng := RandomNumberGenerator.new()
	rng.seed = Net.mission_seed + 99
	var spawns: Array = map["alien_spawns"].duplicate()
	if mtype() == "base":
		spawns = _base_entries_far(map["player_spawns"], spawns, false)    # (the walls are not in the physics yet: distance only)
	var count := (1 if roster().size() <= 1 else 2) + roster().size() + (5 if String(map.get("ufo_kind", "")) in ["battleship", "supply"] else 0) + int(Net.mission_params.get("extra_aliens", 0)) + (1 if Game.veteran() else (-1 if Game.easy() else 0)) + int({"large": 1, "huge": 2, "colossal": 4}.get(Net.mission_params.get("size", ""), 0))
	# co-op: every mercenary beyond the first brings more of them (on top of the one above)
	count += maxi(0, roster().size() - 1)
	# 0.63 (Ari): a ship carries the crew it has room for - the players only add a few, never past its size
	# (campaign crash / landed missions carry "crew_of" = the ship that flew; quick missions and tests as before)
	var kind := String(Net.mission_params.get("crew_of", ""))
	_crew_cap = 0
	if SHIP_CREW.has(kind) and mtype() in ["crash", "landed", "bug"]:
		var sc: Array = SHIP_CREW[kind]
		count = int(ceil(float(sc[0]) + float(sc[1]) * maxi(0, roster().size() - 1) - 0.001)) + (1 if mtype() in ["landed", "bug"] else 0) + (1 if Game.veteran() else (-1 if Game.easy() else 0))
		_crew_cap = int(sc[2])
	# (Ari 2026-11-13: the defence was brutal - 7 + waves solo, ~30 in four) our base: a raiding party
	# of 3 (+1 for every other mercenary) plus what the war adds (extra_aliens 0-3), then BASE_WAVES
	if mtype() == "base":
		var extra := int(Net.mission_params.get("extra_aliens", 0))
		count = int(ceil(float(BASE_CREW[0]) + float(BASE_CREW[1]) * maxi(0, roster().size() - 1) - 0.001)) + extra + (1 if Game.veteran() else (-1 if Game.easy() else 0))
		_crew_cap = int(BASE_CREW[2]) + extra
	# (0.7x nové mise) no ship on the map: a small party, the rest comes in waves (SITE_CREW)
	if SITE_CREW.has(mtype()) or (mtype() == "sabotage" and Game.easy()):
		var scc: Array = SITE_CREW.get(mtype(), SABOTAGE_EASY)
		count = int(ceil(float(scc[0]) + float(scc[1]) * maxi(0, roster().size() - 1) - 0.001)) + int(Net.mission_params.get("extra_aliens", 0)) / 2 + (1 if Game.veteran() else (-1 if Game.easy() else 0))
		_crew_cap = int(scc[2])
	var crew := _crew(count, rng)
	if mtype() == "quarantine":
		# (0.7x Karanténa) the town's own dead, and the swollen thing that keeps the brood
		crew = ["nador"]
		for k in maxi(1, count - 1):
			crew.append("zombie")
	for k in crew.size():
		var p: Vector3 = spawns[k % spawns.size()] + Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1))
		if map.get("evac", Vector3.ZERO) != Vector3.ZERO and p.distance_to(map["evac"]) < LZ_CLEAR and not mtype() in ["base", "home", "alienbase"]:
			p = _far_point(rng, LZ_CLEAR)      # nobody waits at the ramp (2026-11-26: 40 m, was 35)
		if mtype() == "radar" and k % 2 == 1:
			p = _far_point(rng, 30.0)      # (spread over the station, not all by their ship)
		if crew[k] in ["lihnoun", "ohar", "nador", "ohnivec"]:
			# these do not stay by the ship: somewhere out in the dark
			var wp: Array = map["waypoints"]
			if not wp.is_empty():
				p = _far_point(rng, 25.0)
		if mtype() == "quarantine" and k == 0:
			p = free_spot(nest_spot() + Vector3(0, 0.3, 0))
		if mtype() == "recovery" and k % 2 == 0 and not (Net.mission_params.get("bodies", []) as Array).is_empty():
			# (they know where the bodies lie - and that somebody will come for them)
			var bl: Array = Net.mission_params["bodies"]
			var bp: Array = bl[(k / 2) % bl.size()].get("pos", [0, 0, 0])
			var ang := rng.randf() * TAU
			p = free_spot(Vector3(float(bp[0]), float(bp[1]) + 0.3, float(bp[2])) + Vector3(cos(ang), 0, sin(ang)) * rng.randf_range(8.0, 15.0))
		spawner.spawn({"kind": "alien", "id": next_alien_id, "pos": p, "race": crew[k]})
		next_alien_id += 1
		if not crew[k] in crew_names:
			crew_names.append(crew[k])
	aliens_total = crew.size()
	# Mars: the Great Brain on its dais and the three pylons of its shield
	if map.has("brain"):
		spawner.spawn({"kind": "alien", "id": next_alien_id, "pos": map["brain"], "race": "mozek"})
		next_alien_id += 1
		for pp in map["pylons"]:
			spawner.spawn({"kind": "alien", "id": next_alien_id, "pos": pp, "race": "pylon"})
			next_alien_id += 1
	# civilians (terror and abduction)
	var mt: String = Net.mission_params.get("type", "")
	var nciv := 0
	var carriers := {}
	if mt == "quarantine":
		nciv = mini(14, 8 + 2 * maxi(0, roster().size() - 1))
		var nc := maxi(2, int(round(nciv * QUAR_CARRIERS)))
		while carriers.size() < nc:
			carriers[rng.randi() % nciv] = true
	if mt == "terror":
		nciv = rng.randi_range(5, 8)
	elif mt == "abduction":
		nciv = rng.randi_range(1, 3)
	var cpos: Array = map.get("captives", [])
	if mt == "alienbase":
		nciv = cpos.size()
	elif mt in ["crash", "landed"] and String(map.get("ufo_kind", "")) == "harvester" and not (map.get("ufo_inside", []) as Array).is_empty():
		# a Sklízeč: people from the last farm still locked in its holds
		var inside: Array = map["ufo_inside"]
		nciv = mini(rng.randi_range(1, 3), inside.size())
		cpos = []
		for hi in nciv:
			cpos.append(inside[(hi * 2) % inside.size()] + Vector3(0, 0.1, 0))
		# their commander waits by the core
		if map.has("command") and not crew.is_empty():
			var off: String = GROUPS.get(crew_group, {}).get("officer", "grey_velitel")
			spawner.spawn({"kind": "alien", "id": next_alien_id, "pos": map["command"], "race": off})
			next_alien_id += 1
			aliens_total += 1
	for ci in nciv:
		spawner.spawn({"kind": "civ", "id": ci, "pos": cpos[ci] if ci < cpos.size() else civ_spawn_point(rng), "carrier": carriers.has(ci)})
	civs_total = nciv
	if Game.autotest() != "" and nciv > 0:
		print("[CIV] %d civilians (%s)" % [nciv, "aboard the ship" if mt in ["crash", "landed"] else mt])
	_spawn_objectives(rng)

## A random walkable point at least @a min_d from the team's landing spot.
## (0.72, Ari: a villager stuck in a wall) a civilian's place at the start: a waypoint with a little
## scatter, then pushed out of walls and things (the scatter used to put some inside a house wall).
func civ_spawn_point(rng: RandomNumberGenerator) -> Vector3:
	return free_spot(_far_point(rng, 12.0))

func _far_point(rng: RandomNumberGenerator, min_d: float) -> Vector3:
	var wp: Array = map["waypoints"]
	for i in 30:
		var p: Vector3 = wp[rng.randi() % wp.size()] + Vector3(rng.randf_range(-3, 3), 0, rng.randf_range(-3, 3))
		if p.distance_to(map["evac"]) > min_d:
			return p   # (the nav map is not synced yet at spawn time)
	return wp[0]

## The alien groups, as in the old game: who serves with whom, and the terror
## creature each group brings. "from": campaign month from which the group appears (0.61, Ari: the war
## opens with the Šediváci alone, the Levité come in the 2nd month, Ještěřani 3rd, Bijci and Myslodějové 4th).
## (Ari 2026-11-30: „dlouho byli Šediváci, pak na chvíli Ještěřani a bum, chvíli na to Bijci.
## Skoro jsme si neužili Levity, Nádory, Ohnivce.") "from" = the campaign DAY a group joins the war
## (was the month: Levité and Ještěřani each had a month, Bijci and Myslodějové came together).
## Each new group rules the sky for a while (`group_weight`), the older ones fade but never go.
const GROUPS := {
	"sedaci": {"name": "Šediváci", "soldier": "grey", "officer": "grey_velitel", "beast": "diskoll", "terror": "diskoll", "from": 0},
	"levite": {"name": "Levité", "soldier": "levit", "officer": "levit_velitel", "beast": "ohar", "terror": "ohar", "from": 18},
	"jestetani": {"name": "Ještěřani", "soldier": "jestetan", "officer": "jestetan_velitel", "beast": "lihnoun", "terror": "lihnoun", "from": 42},
	"bijci": {"name": "Bijci", "soldier": "bijec", "officer": "bijec_velitel", "beast": "nador", "terror": "ohnivec", "from": 68},
	"myslodejove": {"name": "Myslodějové", "soldier": "bijec", "officer": "myslodej", "beast": "kolos", "terror": "kolos", "from": 92},
}

var crew_style := ""
## 0.63: crew by ship (crash / landed) - [alone, each further mercenary, most it carries]
const SHIP_CREW := {"scout": [2, 0.67, 4], "raider": [3, 1.0, 6], "harvester": [4, 1.34, 9], "supply": [7, 1.67, 13], "battleship": [8, 2.0, 15]}
var _crew_cap := 0
## Our base attacked: [first party solo, + per other mercenary, most], waves after it and a wave's
## size (1 + mercenaries; veteran +1 wave and +1 alien), a breather before a wave once all are down.
const BASE_CREW := [3, 1.0, 7]
## (0.7x) the new missions without a ship on the map: [solo, + per other mercenary, most]
const SITE_CREW := {"convoy": [2, 0.67, 5], "pilot": [2, 0.67, 5], "quarantine": [3, 1.0, 7]}
## (2026-11-22 Ari: na lehké nás Ještěřani na sabotáži s majáky drtí) the sabotage on easy: a small
## party like the new missions (3 players day 60: 5-6 instead of 12-13), and the beacons call only once
const SABOTAGE_EASY := [3, 1.0, 7]
const BASE_WAVES := 1
const RECOVERY_MOST := 2        # survivors on a recovery mission: at most 2 + one per mercenary
const WAVE_BREATHER := 30.0
## The campaign day for the crews (outside a campaign: late war, everybody comes).
func war_day() -> float:
	if Campaign.active:
		return float(Net.mission_params.get("day", Campaign.data.get("day", 0.0)))
	return 999.0

## How often a group comes, `day` days into the war: the newest one rules the sky for its first
## month (x2), then it shares it, and every group fades slowly to a third (never gone).
const GROUP_FRESH := 30.0
const GROUP_FADE := 100.0
const GROUP_MIN := 0.3
static func group_weight(g: String, day: float) -> float:
	var age := day - float(GROUPS[g]["from"])
	if age < 0.0:
		return 0.0
	if age < GROUP_FRESH:
		return 2.0
	return maxf(GROUP_MIN, 1.0 - (age - GROUP_FRESH) / GROUP_FADE)

static func pick_weighted(pool: Dictionary, rng: RandomNumberGenerator) -> String:
	var sum := 0.0
	for k in pool:
		sum += float(pool[k])
	var x := rng.randf() * sum
	for k in pool:
		x -= float(pool[k])
		if x <= 0.0:
			return String(k)
	return String(pool.keys()[0])

## Who is on board: one group per ship, soldiers, an officer on bigger ships,
## their beasts or machines; on terror missions their terror creatures.
func _crew(count: int, rng: RandomNumberGenerator) -> Array:
	var forced := Game.cmd_arg("crew", "")
	if forced != "":
		return forced.split(",")
	var mp: Dictionary = Net.mission_params
	var mt: String = mp.get("type", "crash")
	if mt == "recovery" and not (mp.get("survivors", []) as Array).is_empty():
		# who killed the team is still out there - most of them (some flew off with the ship)
		var sv: Array = (mp["survivors"] as Array).duplicate()
		var keep := mini(sv.size(), RECOVERY_MOST + roster().size())
		crew_group = String(mp.get("group", ""))
		return sv.slice(0, keep)
	var day := war_day()
	var gid: String = mp.get("group", "")
	if gid == "" or not GROUPS.has(gid):
		var pool := {}
		for g in GROUPS:
			if float(GROUPS[g]["from"]) <= day:
				pool[g] = group_weight(g, day)
		if mt == "terror" and pool.has("jestetani"):
			pool["jestetani"] = float(pool["jestetani"]) * 1.6     # the lizards and their hatchlings love a town
		gid = pick_weighted(pool, rng)
	var g: Dictionary = GROUPS[gid]
	var out := []
	var big: bool = count >= 5 or mt in ["landed", "bug"] or String(mp.get("ufo", "")) == "harvester"
	if mt == "terror":
		var nt := clampi(1 + count / 3, 1, 3)
		for i in nt:
			out.append(g["terror"])
		if gid == "bijci":
			out.append("nador")
	else:
		# the make-up of the crew changes from ship to ship - you never know what waits inside:
		# the usual crew, a pack (more beasts than soldiers), a strike team (no beasts),
		# or guests from another race on board
		count = maxi(2, count + [-1, 0, 0, 0, 1][rng.randi() % 5])
		if _crew_cap > 0:
			count = mini(count, _crew_cap)
		var r := rng.randf()
		crew_style = "posádka"
		if r < 0.22:
			crew_style = "smečka"
			var nb := clampi(int(round(count * rng.randf_range(0.5, 0.65))), 1, count - 1)    # (one of them still a soldier)
			for i in nb:
				out.append(g["beast"])
			if big:
				out.append(g["officer"])
		elif r < 0.37:
			crew_style = "úderka"
			out.append(g["officer"])
		elif r < 0.5 and (not Campaign.active or day >= 18.0):
			crew_style = "hosté"
			var others := []
			for og in GROUPS:
				if og != gid and float(GROUPS[og]["from"]) <= day:
					others.append(og)
			if not others.is_empty():
				var o: Dictionary = GROUPS[others[rng.randi() % others.size()]]
				for i in clampi(rng.randi_range(1, 2), 1, count - 1):
					out.append(o["soldier"] if rng.randf() < 0.6 else o["beast"])
			if big and out.size() < count - 1:
				out.append(g["officer"])
		else:
			if big or rng.randf() < 0.3:
				out.append(g["officer"])
			for i in (rng.randi_range(1, 2) if count >= 4 else (1 if rng.randf() < 0.5 else 0)):
				out.append(g["beast"])
		# (2026-11-30) the Bijci bring their fire-beast more often (it was almost never seen)
		if gid == "bijci" and not "ohnivec" in out and (count >= 6 or (count >= 3 and rng.randf() < 0.5)):
			out.append("ohnivec")
	while out.size() < count:
		out.append(g["soldier"])
	if gid == "bijci":
		# (2026-11-30, Ari: „typ bijce se zbraní zblízka, co prostě běží na tělo") - every third
		# Bijec of the ship is a Drtič: no gun, it charges and beats
		var nd := 0
		for i in out.size():
			if out[i] == "bijec" and rng.randf() < 0.33 and nd < 3:
				out[i] = "drtic"
				nd += 1
	if Game.autotest() != "": print("[CREW] %s %s: %s" % [gid, crew_style, out])
	crew_group = gid
	if _crew_cap > 0:
		return out.slice(0, mini(max(count + 1, 1), _crew_cap))
	return out.slice(0, max(count + 1, 1))

## Host: brings a new alien into the mission (a Líhavec hatching, a victim rising).
func spawn_alien(race: String, pos: Vector3) -> void:
	if not multiplayer.is_server():
		return
	spawner.spawn({"kind": "alien", "id": next_alien_id, "pos": pos, "race": race})
	next_alien_id += 1
	aliens_total += 1
	if not race in crew_names:
		crew_names.append(race)

## (2026-11-27, trhání v co-opu) The first alien of a race built in a mission loads its model, its
## guns and makes its clips - 30-60 ms, a stall when it came only with reinforcements (its officer,
## a Líhavec hatching). So while the mission still loads (each machine for itself, behind the
## loading screen / briefing), every race of the crew's group is made ready once; the scenes are held
## for the whole mission so they are not unloaded and loaded again between two drops.
var _warmed := {}
var _warm_keep := []
func _warm_group(race: String) -> void:
	if _warmed.has(race):
		return
	var todo := [race]
	for g: Dictionary in GROUPS.values():
		var rs := [g["soldier"], g["officer"], g["beast"], g["terror"]]
		if race in rs:
			todo.append_array(rs)
	if "lihnoun" in todo or mtype() == "quarantine":
		todo.append("lihnoun")          # (hatching from a victim / a carrier)
	if "nador" in todo or "zombie" in todo:
		todo.append("zombie")           # (a victim rising)
	if "bijec" in todo:
		todo.append("drtic")            # (the Bijec's melee caste)
	for r: String in todo:
		_warm_race(r)

func _warm_race(r: String) -> void:
	if _warmed.has(r) or not AlienScript.RACES.has(r):
		return
	_warmed[r] = true
	var _pt := PerfLog.t0()
	var R: Dictionary = AlienScript.RACES[r]
	var ap := AlienScript.afk_path(r)
	if ap != "":
		_warm_keep.append(load(ap))
		var h: Node = AlienScript.afk_scene(r)
		if h:
			h.free()
	elif R.has("model"):
		Game.model(String(R["model"])).free()
	var guns: Array = (R.get("guns", []) as Array) + (AlienScript.GUNS_LATE.get(r, []) as Array)
	for gid in guns:
		var it := AlienScript.gun_item(r, String(gid))
		if it != "" and ResourceLoader.exists("res://assets/models/%s.glb" % it):
			Game.model(it).free()
	PerfLog.took("příprava rasy", _pt)

func _spawn(data: Variant) -> Node:
	var _pt := PerfLog.t0()
	var _pr = _pl_spawn(data)
	PerfLog.took("vznik postavy", _pt)
	return _pr

func _pl_spawn(data: Variant) -> Node:
	if data["kind"] == "player":
		var p := CharacterBody3D.new()
		p.set_script(PlayerScript)
		p.name = "P%d" % data["peer"]
		p.set_multiplayer_authority(data["peer"])
		p.setup(data)
		return p
	if data["kind"] == "civ":
		var c := CharacterBody3D.new()
		c.set_script(CivScript)
		c.name = "C%d" % data["id"]
		c.setup(data)
		return c
	var a := CharacterBody3D.new()
	var race: String = data.get("race", "grey")
	if not started() or _warmed.is_empty():
		_warm_group(race)      # (a client gets its first aliens only as the mission starts)
	if race in ["lihnoun", "zombie", "ohar", "drtic"]:
		a.set_script(MeleeScript)
	elif race == "diskoll" or race == "kolos":
		a.set_script(DroneScript)
	elif race == "mozek" or race == "pylon":
		a.set_script(BossScript)
	else:
		a.set_script(AlienScript)
	a.name = "A%d" % data["id"]
	a.setup(data)
	return a

# ---- queries used by players and aliens -----------------------------------------
func players() -> Array:
	var out := []
	for c in actors.get_children():
		if c.has_method("is_player") and not is_out(c):
			out.append(c)
	return out

## (0.69) Host: a co-op player who walked out of the mission. His body stays in the scene until he
## reaches the lobby (his machine still sends it), but for the mission he is gone: no alien sees,
## targets or hurts him, he is not counted among the living.
var _out_peers := {}
func is_out(p: Node) -> bool:
	return not _out_peers.is_empty() and _out_peers.has(p.get_multiplayer_authority())

func aliens() -> Array:
	var out := []
	if actors == null:      # doors hang in _ready before the actors exist
		return out
	for c in actors.get_children():
		if c.has_method("is_alien"):
			out.append(c)
	return out

func civilians() -> Array:
	var out := []
	for c in actors.get_children():
		if c.has_method("is_civilian"):
			out.append(c)
	return out

## A mercenary pressed E by a civilian (sent to the host).
@rpc("any_peer", "call_local", "reliable")
func calm_civ(civ_name: String, player_name: String) -> void:
	if not multiplayer.is_server():
		return
	var c := actors.get_node_or_null(civ_name)
	var p := actors.get_node_or_null(player_name)
	if c and p:
		if not c.calm_by(p):
			var who := multiplayer.get_remote_sender_id()
			_say_to.rpc_id(who if who > 0 else 1, "\"Ne! Nikam nejdu, je to tam venku!\"", 2.5)
			c._say.rpc("refuse")

## (0.72) A line meant for one soldier only (a civilian's answer, a locked door).
@rpc("authority", "call_local", "reliable")
func _say_to(text: String, dur: float) -> void:
	if hud:
		hud.message(text, dur)

@rpc("any_peer", "call_local", "reliable")
func shoot_civ(civ_name: String) -> void:
	var c := actors.get_node_or_null(civ_name)
	if multiplayer.is_server() and c and not c.dead:
		c.killed_by("bullet")

## Blood spray where a claw or a maw hit (every machine).
func blood_fx(p: Vector3) -> void:
	var cp := CPUParticles3D.new()
	cp.one_shot = true
	cp.emitting = true
	cp.amount = 24
	cp.lifetime = 0.7
	cp.explosiveness = 0.95
	cp.direction = Vector3(0, 0.5, 0)
	cp.spread = 70.0
	cp.initial_velocity_min = 1.5
	cp.initial_velocity_max = 4.0
	cp.gravity = Vector3(0, -9.8, 0)
	var qm := QuadMesh.new()
	qm.size = Vector2(0.05, 0.05)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_color = Color(0.35, 0.02, 0.02)
	qm.material = m
	cp.mesh = qm
	add_child(cp)
	cp.global_position = p
	get_tree().create_timer(1.5).timeout.connect(cp.queue_free)

## Acid or lava splashing where a spit landed (every machine).
func splash_fx(p: Vector3, kind: String) -> void:
	var cp := CPUParticles3D.new()
	cp.one_shot = true
	cp.emitting = true
	cp.amount = 20
	cp.lifetime = 0.8
	cp.explosiveness = 0.9
	cp.direction = Vector3(0, 1, 0)
	cp.spread = 60.0
	cp.initial_velocity_min = 1.0
	cp.initial_velocity_max = 3.0
	cp.gravity = Vector3(0, -9.8, 0)
	var qm := QuadMesh.new()
	qm.size = Vector2(0.06, 0.06)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_color = Color(0.65, 0.95, 0.15) if kind == "acid" else Color(1.0, 0.45, 0.05)
	qm.material = m
	cp.mesh = qm
	add_child(cp)
	cp.global_position = p
	var l := OmniLight3D.new()
	l.light_color = m.albedo_color
	l.light_energy = 2.0
	l.omni_range = 3.0
	add_child(l)
	l.global_position = p + Vector3(0, 0.3, 0)
	Game.play_at(self, "slash", p, -6)
	var tw := create_tween()
	tw.tween_property(l, "light_energy", 0.0, 2.5 if kind == "lava" else 1.0)
	tw.tween_callback(func(): l.queue_free(); cp.queue_free())

## A violet shimmer around an alien a Mysloděj strengthened (every machine).
func psi_glow(n: Node3D) -> void:
	var l := OmniLight3D.new()
	l.light_color = Color(0.7, 0.3, 1.0)
	l.light_energy = 3.0
	l.omni_range = 4.0
	n.add_child(l)
	l.position = Vector3(0, 1.2, 0)
	var tw := create_tween()
	tw.tween_property(l, "light_energy", 0.0, 1.5)
	tw.tween_callback(l.queue_free)

## A Líhavec tearing its way out of a body.
@rpc("authority", "call_local", "reliable")
func burst_fx(p: Vector3, hatch := false) -> void:
	blood_fx(p)
	blood_fx(p + Vector3(0, 0.3, 0))
	Game.play_at(self, "burst", p, 2)
	if hatch:
		Game.play_at(self, "egg_burst", p, 0)      # the brood tearing its way out
	var me := local_player()
	if me and me.global_position.distance_to(p) < 20.0:
		me.stress = min(100.0, me.stress + 25.0)
		hud.message("Z těla se něco prodírá ven...", 3.0)

func local_player() -> Node:
	for p in players():
		if p.is_multiplayer_authority():
			return p
	return null

## A sound the aliens may hear (any machine may report; the host decides).
func noise(pos: Vector3, radius: float) -> void:
	var _pt := PerfLog.t0()
	_pl_noise(pos, radius)
	PerfLog.took("hluk (slyší vetřelci a civilisté)", _pt)

func _pl_noise(pos: Vector3, radius: float) -> void:
	if multiplayer.is_server():
		for a in aliens():
			a.hear(pos, radius)
		for c in civilians():
			c.hear(pos, radius)
	else:
		_noise.rpc_id(1, pos, radius)

@rpc("any_peer", "unreliable")
func _noise(pos: Vector3, radius: float) -> void:
	noise(pos, radius)

# ---- the end ------------------------------------------------------------------------
func _process(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_process(delta)
	PerfLog.took("_process mission", _pt)

func _pl_process(delta: float) -> void:
	_prep_tick(delta)
	_nav_tick(delta)
	if home():
		_home_tick(delta)
		_mines_tick()
		return
	if indoor():
		_home_tick(delta)
	if started():
		t += delta
		_critters(delta)
		_hatch_tick(delta)
		_drone_tick(delta)
		_guard_drone_tick()
		_late_tick(delta)
	for l in map.get("lights", []):
		if is_instance_valid(l):
			l.light_energy = 1.4 + sin(t * 13.0) * 0.25 + sin(t * 7.3) * 0.2
	_electric(delta)
	if wx and started() and multiplayer.is_server() and wx.shift_at >= 0.0 and t >= wx.shift_at:
		wx.shift_at = -1.0
		_weather_shift.rpc(wx.shift_to)
	_fires_tick(delta)
	_mines_tick()
	_nvg_tick(delta)
	_storm_fx(delta)
	_hallucinate(delta)
	if multiplayer.is_server() and _spawned and not finished:
		_doors_tick(delta)
		_watch_tick(delta)
		_objectives_tick(delta)
		_judge()
		_director(delta)
		_risen()

## Host: a mercenary who bled out with a Líhavec's seed inside does not stay down.
func _risen() -> void:
	for p in players():
		if p.dead and p.infected and not p.has_meta("risen"):
			p.set_meta("risen", true)
			var at: Vector3 = p.global_position
			get_tree().create_timer(6.0).timeout.connect(func():
				if not finished and is_instance_valid(p):
					_hide_body.rpc(p.name)
					burst_fx.rpc(at + Vector3(0, 0.6, 0))
					spawn_alien("zombie", at))

@rpc("authority", "call_local", "reliable")
func _hide_body(pname: String) -> void:
	var p := actors.get_node_or_null(pname)
	if p:
		p.body.visible = false
		if p.is_multiplayer_authority():
			hud.message("Tvé tělo vstává. Už to nejsi ty.", 6.0)

# ---- the farm's electricity: dies when they come close ------------------------------------
## Moths circling a lamp - small grey specks, only while the light burns.
func _moths(l: Light3D) -> Node3D:
	if Game.cmd_arg("oldlife", "") != "1":
		return TownLifeScript.moths(l)
	var p := CPUParticles3D.new()
	p.amount = 14
	p.lifetime = 3.0
	p.preprocess = 3.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.6
	p.gravity = Vector3.ZERO
	p.orbit_velocity_min = 0.6
	p.orbit_velocity_max = 1.4
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 0.8
	p.direction = Vector3(0, 1, 0)
	p.spread = 180.0
	p.radial_accel_min = -1.5
	p.radial_accel_max = -0.6
	p.tangential_accel_min = 1.0
	p.tangential_accel_max = 3.0
	p.particle_flag_rotate_y = false
	var qm := QuadMesh.new()
	qm.size = Vector2(0.035, 0.035)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_color = Color(0.75, 0.7, 0.6)
	qm.material = m
	p.mesh = qm
	l.add_child(p)
	p.position = Vector3(0, -0.3, 0)
	return p

var _elec_t := 0.0
func _electric(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_electric(delta)
	PerfLog.took("mise._electric", _pt)

var _moths_made := 0
func _pl_electric(delta: float) -> void:
	_elec_t -= delta
	if _elec_t > 0:
		return
	_elec_t = 0.07
	_moths_made = 0
	# (2026-11-17, Ari) by day nobody leaves the lamps on: street lamps, lights in houses, the
	# bulbs and the moths around them stay dark (dawn and dusk: on while it is still dim)
	var daylight := phase() == "den" or (phase() != "noc" and twilight() > 0.6)
	# (2026-12-09) okna domů a svit lodi se rozsvítí dřív než pouliční lampy (při soumraku už je
	# v domech šero), plně až v noci
	var dim_day := phase() == "den" or (phase() != "noc" and twilight() > 0.92)
	# (2026-12-09, Ari: noc) the ship's violet glow: only in the dark, breathing slowly
	var ug = map.get("ufo_glow")
	if is_instance_valid(ug):
		(ug as Light3D).visible = not dim_day
		if not dim_day:
			(ug as Light3D).light_energy = 3.0 * (0.8 + 0.2 * sin(t * 0.9) * sin(t * 0.37 + 1.0)) * (1.0 if phase() == "noc" else 0.5)
	# (2026-12-10) headlights of the abandoned cars: like the windows, only at dusk and night
	for hl in map.get("headlights", []):
		if is_instance_valid(hl):
			(hl as Light3D).visible = not dim_day
	# ...and the lamps' own glass (shared materials of the open cars; back after the mission)
	for lm in map.get("car_lamps", []):
		if not is_instance_valid(lm):
			continue
		if not _car_lamp_e.has(lm):
			_car_lamp_e[lm] = (lm as ShaderMaterial).get_shader_parameter("emission_energy")
		(lm as ShaderMaterial).set_shader_parameter("emission_energy", 0.0 if dim_day else _car_lamp_e[lm])
	# (2026-11-27) poloha živých vetřelců jednou za krok, ne znovu u každé lampy (1,5-2 ms v noci)
	var alien_at: Array = []
	if not daylight:
		for a in aliens():
			if not a.dead:
				alien_at.append(a.global_position)
	for l in map.get("elec_lights", []):
		if not is_instance_valid(l) or l.get_meta("shot", false):
			continue
		if (dim_day if l.get_meta("lit_window", false) else daylight):
			if l.visible:
				l.visible = false
				var dl = (l.get_meta("lens") if l.has_meta("lens") else null)
				if is_instance_valid(dl):
					dl.visible = false
				var dm = (l.get_meta("moths") if l.has_meta("moths") else null)
				if is_instance_valid(dm):
					dm.visible = false
			continue
		if not l.visible:
			l.visible = true
		var base: float = l.get_meta("base", 1.0)
		var near := 99.0
		var lp: Vector3 = l.global_position
		for ap in alien_at:
			near = min(near, lp.distance_to(ap))
		var e := base
		if _power_out and not l.get_meta("powered", false):
			e = 0.0
		elif near < 14.0 and randf() < 0.25 + (14.0 - near) / 14.0 * 0.6:
			e = base * randf_range(0.0, 0.4)
		elif randf() < 0.01:
			e = base * 0.3     # a tired battery, an old wire
		l.light_energy = e
		if not l.has_meta("moths") and _moths_made < 2:      # (0.72.5) nejvýš 2 roje za krok, ne všechny lampy naráz
			_moths_made += 1
			var made = _moths(l)
			l.set_meta("moths", made if made != null else false)     # (null would erase the meta: no moths here)
		var mo = l.get_meta("moths", false)
		if is_instance_valid(mo) and mo is Node3D:
			mo.visible = e > base * 0.5
		var lens = (l.get_meta("lens") if l.has_meta("lens") else null)
		if is_instance_valid(lens):
			lens.visible = e > base * 0.2

# ---- storm: lightning shows for a blink what stands in the field ----------------------------
## Rain (or snow) around the camera. Forward+/Mobile: GPU particles that run all the time and die
## on contact with a height field of the scene seen from above (it follows the camera), so under a
## roof no drop falls, but through a window or a door you see it raining outside - and when you step
## out it is already raining, it does not start again from nothing. Compatibility (GL) has no particle
## collision: CPU particles as before, hidden under a roof.
## The way the wind blows (the same as WeatherFx.wind_dir, from the same seed - wx is not there yet).
func _wx_dir_angle() -> float:
	var r := RandomNumberGenerator.new()
	r.seed = Net.mission_seed * 53 + 11
	return r.randf() * TAU
const RAIN_BOX := 14.0          # half-width of the box the drops are born in (m); was 9
const RAIN_UP := 7.0            # the box above the camera's feet
func _build_rain(snow: bool, amount := 700, style := "") -> void:
	rain_gpu = RenderingServer.get_current_rendering_method() != "gl_compatibility" and Game.cmd_arg("cpurain", "") != "1"
	var area := 1.0 if not rain_gpu else (RAIN_BOX * RAIN_BOX) / 81.0   # same density in a bigger box
	# (2026-12-09) a blizzard and a sandstorm fly flat with the wind; sand is a fine brown grain
	var flat := style in ["blizzard", "sandstorm"]
	if style == "sandstorm":
		snow = true
	var n := int((amount if (not snow or flat) else 900) * area)
	var dir := Vector3(0.3, -1, 0.1) if snow else Vector3(0.15, -1, 0.05)
	if flat:
		var wd: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, _wx_dir_angle())
		dir = Vector3(wd.x, -0.25 if style == "blizzard" else -0.08, wd.z)
	var qm := QuadMesh.new()
	qm.size = Vector2(0.04, 0.04) if snow else Vector2(0.015, 0.35)
	if style == "blizzard":
		qm.size = Vector2(0.05, 0.05)
	elif style == "sandstorm":
		qm.size = Vector2(0.035, 0.035)
	elif style == "downpour":
		qm.size = Vector2(0.018, 0.45)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.85, 0.88, 0.95, 0.8) if snow else Color(0.55, 0.6, 0.7, 0.35)
	if style == "sandstorm":
		mat.albedo_color = Color(0.7, 0.55, 0.36, 0.7)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.material = mat
	if rain_gpu:
		var g := GPUParticles3D.new()
		g.amount = n
		g.lifetime = 4.0 if snow else 0.9
		g.preprocess = g.lifetime
		# steps of 1/60 s even when the game runs slower: a drop never jumps through a roof in one frame
		g.fixed_fps = 60
		g.interpolate = true
		g.local_coords = false
		g.draw_order = GPUParticles3D.DRAW_ORDER_INDEX
		# snow faces the camera, a raindrop is a streak along its fall
		g.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD if snow else GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
		g.visibility_aabb = AABB(Vector3(-RAIN_BOX - 4, -RAIN_UP - 26, -RAIN_BOX - 4), Vector3(RAIN_BOX * 2 + 8, RAIN_UP + 30, RAIN_BOX * 2 + 8))
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		pm.emission_box_extents = Vector3(RAIN_BOX, 0.5, RAIN_BOX)
		pm.direction = dir
		pm.spread = 25.0 if snow else 3.0
		pm.gravity = Vector3(0, -0.6, 0) if snow else Vector3(0, -9, 0)
		pm.initial_velocity_min = 0.6 if snow else 14.0
		pm.initial_velocity_max = 1.4 if snow else 17.0
		if flat:
			# from the upwind side of the box across it (a gust carries them past the camera)
			g.lifetime = 2.2
			g.preprocess = g.lifetime
			pm.spread = 12.0
			pm.gravity = Vector3(0, -0.3 if style == "blizzard" else -0.05, 0)
			pm.initial_velocity_min = 9.0 if style == "blizzard" else 11.0
			pm.initial_velocity_max = 14.0 if style == "blizzard" else 16.0
			pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
			pm.emission_box_extents = Vector3(RAIN_BOX, 2.6, RAIN_BOX)
			pm.emission_shape_offset = Vector3(0, 2.6 - RAIN_UP, 0)       # from the knees to over the head
			pm.turbulence_enabled = true
			pm.turbulence_noise_strength = 1.2
			pm.turbulence_noise_scale = 6.0
		elif style == "downpour":
			pm.initial_velocity_min = 17.0
			pm.initial_velocity_max = 21.0
		pm.collision_mode = ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT
		pm.collision_use_scale = false
		g.process_material = pm
		g.draw_pass_1 = qm
		rain = g
		add_child(rain)
		# what stops the drops: the scene from above (roofs, ceilings, trees, the ground) around the camera
		rain_field = GPUParticlesCollisionHeightField3D.new()
		rain_field.size = Vector3(RAIN_BOX * 2 + 16, 80, RAIN_BOX * 2 + 16)
		rain_field.resolution = GPUParticlesCollisionHeightField3D.RESOLUTION_512
		rain_field.update_mode = GPUParticlesCollisionHeightField3D.UPDATE_MODE_WHEN_MOVED
		rain_field.follow_camera_enabled = true
		# not the soldiers' own FP hands/gun or HUD-only layers: only the world (layer 1) and props
		rain_field.heightfield_mask = 0xFFFFF & ~(PlayerScript.FP_LAYER | PlayerScript.SHIELD_LAYER)
		add_child(rain_field)
		return
	var c := CPUParticles3D.new()
	c.amount = n
	c.lifetime = 4.0 if snow else 0.9
	c.preprocess = 1.0
	c.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	c.emission_box_extents = Vector3(9, 0.5, 9)
	c.direction = dir
	c.spread = 25.0 if snow else 3.0
	c.gravity = Vector3(0, -0.6, 0) if snow else Vector3(0, -9, 0)
	c.initial_velocity_min = 0.6 if snow else 14.0
	c.initial_velocity_max = 1.4 if snow else 17.0
	c.local_coords = false
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED if snow else BaseMaterial3D.BILLBOARD_FIXED_Y
	c.mesh = qm
	rain = c
	add_child(rain)

var _roof_t := 0.0
func _storm_fx(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_storm_fx(delta)
	PerfLog.took("mise._storm_fx", _pt)

func _pl_storm_fx(delta: float) -> void:
	# wind for trees, wheat and grass: a slow swell, a shove with every lightning
	var ws := (1.0 + 0.45 * sin(t * 0.13) + 0.25 * sin(t * 0.41 + 1.0)) * _wind_base + (0.8 if _flash_t > 0 else 0.0)
	RenderingServer.global_shader_parameter_set("wind_strength", ws)
	var me := local_player()
	var cam := get_viewport().get_camera_3d()
	if me:
		# around the camera (also when a dead soldier watches a mate), ahead of where you are going
		var feet: Vector3 = me.global_position
		var vel: Vector3 = me.velocity
		if cam and cam.global_position.distance_to(me.global_position) > 4.0:
			feet = cam.global_position - Vector3(0, 1.6, 0)
			vel = Vector3.ZERO
		if rain:
			rain.global_position = feet + Vector3(0, RAIN_UP, 0) + vel * 0.4
		# under a roof (a house, a barn, inside their ship) it drums on the roof
		_roof_t -= delta
		if _roof_t <= 0.0:
			_roof_t = 0.3
			var q := PhysicsRayQueryParameters3D.create(feet + Vector3(0, 1.8, 0), feet + Vector3(0, 30, 0), 1)
			var under := not get_world_3d().direct_space_state.intersect_ray(q).is_empty()
			under_roof = under
			# GPU rain runs all the time (the roof stops the drops); CPU rain cannot, so it hides
			if rain and not rain_gpu:
				rain.visible = not under
			if _rain_out and not (wx and wx.blending()):
				var tw := create_tween().set_parallel()
				tw.tween_property(_rain_out, "volume_db", RAIN_DB - (12.0 if under else 0.0), 0.5)
				tw.tween_property(_rain_roof, "volume_db", -9.0 if under else -60.0, 0.5)
	if _flash_t > 0:
		_flash_t -= delta
		# a double flash: bright, dark, bright
		var on := _flash_t > 0.28 or (_flash_t > 0.06 and _flash_t < 0.16)
		moon.light_energy = 2.6 if on else _moon_base
		env.ambient_light_energy = 1.3 if on else _amb_base
		env.background_color = Color(0.35, 0.38, 0.5) if on else _bg_base
		env.fog_density = _fog_base * 0.5 if on else _fog_base
		if _flash_t <= 0:
			moon.light_energy = _moon_base
			env.ambient_light_energy = _amb_base
			env.background_color = _bg_base
			env.fog_density = _fog_base

## (2026-11-17) The host: the weather turns (rain comes, a mist rises, the storm passes...). Every
## machine fades it in itself (WeatherFx.shift) - nobody is told, they see and hear it.
@rpc("authority", "call_local", "reliable")
func _weather_shift(to: String) -> void:
	var _pt := PerfLog.t0()
	_pl_weather_shift(to)
	PerfLog.took("změna počasí", _pt)

func _pl_weather_shift(to: String) -> void:
	if wx and WEATHER_NAMES.has(to):
		wx.shift(to)

@rpc("authority", "call_local", "reliable")
func _lightning(thunder_delay: float) -> void:
	_flash_t = 0.4
	get_tree().create_timer(thunder_delay).timeout.connect(func(): Game.play_ui(self, "thunder", -3))

# ---- radio: the pilot, and something else on the frequency ----------------------------------
@rpc("authority", "call_local", "reliable")
func _radio(text: String, secs: float) -> void:
	Game.play_ui(self, "radio", -8)
	if Game.autotest() != "": print("[RADIO] t=%.0f %s" % [t, text])
	hud.message("[RÁDIO] " + text, secs)

func _radio_once(key: String, text: String, secs := 5.0) -> void:
	if _radio_done.has(key):
		return
	_radio_done[key] = true
	_radio.rpc(text, secs)

@rpc("authority", "call_local", "reliable")
func _knock() -> void:
	Game.play_at(self, "knock", map["evac"] + Vector3(0, 1.5, -2.0), 4.0)

@rpc("authority", "call_local", "reliable")
func _blackout() -> void:
	_power_out = true
	Game.play_ui(self, "creak", -6)
	if mtype() != "radar":
		_lights_out()

## 2026-11-27 (Ari: „při Blackoutu dál svítí televize, osvětlení benzinky… ať to má grády“): výpadek
## proudu zhasne i televize a všechno, co ve městě svítí samo (MapGen._civ_glow: benzinka, obchod,
## parkoviště, sklady, žárovky lamp). Loď vetřelců, náš transportér, radar, auta, svítilny a zbraně
## svítí dál. Materiály jsou sdílené, po misi se vrátí (`_exit_tree`). Radarová mise má vlastní proud.
var _glow_saved := {}
func _lights_out() -> void:
	for mt in map.get("civ_glow", []):
		if mt is ShaderMaterial and not _glow_saved.has(mt):
			_glow_saved[mt] = (mt as ShaderMaterial).get_shader_parameter("emission_energy")
			(mt as ShaderMaterial).set_shader_parameter("emission_energy", 0.0)
	for l in map.get("lights", []):
		if is_instance_valid(l) and l.get_meta("tv", false):
			l.visible = false

var _car_lamp_e := {}
func _glow_back() -> void:
	for lm in _car_lamp_e:
		if is_instance_valid(lm):
			(lm as ShaderMaterial).set_shader_parameter("emission_energy", _car_lamp_e[lm])
	_car_lamp_e.clear()
	for mt in _glow_saved:
		if is_instance_valid(mt):
			(mt as ShaderMaterial).set_shader_parameter("emission_energy", _glow_saved[mt])
	_glow_saved.clear()

## Things only a frightened mercenary sees and hears. Local, never synced.
func _hallucinate(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_hallucinate(delta)
	PerfLog.took("mise._hallucinate", _pt)

func _pl_hallucinate(delta: float) -> void:
	var p := local_player()
	if p == null or p.dead or p.downed or p.cam == null:
		return
	if _phantom:
		_phantom_t -= delta
		var to: Vector3 = _phantom.global_position + Vector3(0, 1.0, 0) - p.cam.global_position
		var look: float = (-p.cam.global_transform.basis.z).dot(to.normalized())
		if _phantom_t <= 0 or look > 0.995 or to.length() < 6.0:
			_phantom.queue_free()
			_phantom = null
		return
	_hallu_t -= delta
	if _hallu_t > 0 or p.stress < 55.0:
		return
	_hallu_t = randf_range(12.0, 30.0) * (1.6 - p.stress / 100.0)
	var r := randf()
	if r < 0.45:
		# a figure at the very edge of the light
		var side := 1.0 if randf() < 0.5 else -1.0
		var dir: Vector3 = (-p.cam.global_transform.basis.z).rotated(Vector3.UP, side * randf_range(0.26, 0.36))
		dir.y = 0
		var pos: Vector3 = p.global_position + dir.normalized() * randf_range(9.0, 15.0)
		_phantom = Node3D.new()
		add_child(_phantom)
		_phantom.global_position = pos
		_phantom.look_at(p.global_position, Vector3.UP)
		var dark := Game.color_mat(Color(0.09, 0.09, 0.1))
		for part in [[Vector3(0, 0.6, 0), Vector3(0.34, 0.6, 0.22)], [Vector3(0, 0.15, 0), Vector3(0.28, 0.3, 0.2)]]:
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = part[1]
			mi.mesh = bm
			mi.material_override = dark
			_phantom.add_child(mi)
			mi.position = part[0]
		var head := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.24; sm.height = 0.55
		head.mesh = sm
		head.material_override = dark
		_phantom.add_child(head)
		head.position = Vector3(0, 1.15, 0)
		_phantom_t = randf_range(1.0, 2.5)
	elif r < 0.75:
		# footsteps right behind you
		var back: Vector3 = p.global_transform.basis.z * 2.5
		for i in 3:
			get_tree().create_timer(i * 0.45).timeout.connect(func(): if is_instance_valid(p): Game.play_at(self, "step_%s%d" % [Game.surface_at(self, p.global_position, map), i], p.global_position + back, -8))
	else:
		var back2: Vector3 = p.global_transform.basis.z.rotated(Vector3.UP, randf_range(-1, 1)) * 3.0
		Game.play_at(self, "whisper", p.global_position + back2 + Vector3(0, 1.5, 0), -4)

# ---- the director: builds tension instead of throwing enemies at you ----------------
func _director(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_director(delta)
	PerfLog.took("mise._director", _pt)

func _pl_director(delta: float) -> void:
	var ps := []
	for p in players():
		if not p.dead:
			ps.append(p)
	if ps.is_empty():
		return
	if not AD.off():
		AD.tick(self, delta, ps)
	_story(ps)
	# the storm: sometimes the flash comes exactly when one of them is close
	_storm_t -= delta
	var reveal := false
	if _storm_t < 15.0 and not calm():
		for a in aliens():
			if a.dead: continue
			for p in ps:
				var d: float = a.global_position.distance_to(p.global_position)
				if d < 22.0 and d > 7.0 and not a.visible_to(p):
					reveal = randf() < 0.02
	if (_storm_t <= 0 or reveal) and weather == "storm":
		_storm_t = randf_range(30.0, 75.0)
		_lightning.rpc(randf_range(0.8, 3.0))
	elif _storm_t <= 0:
		_storm_t = randf_range(60.0, 120.0)
		if wx_base() == "rain":
			# far away thunder, no flash
			Game.play_ui(self, "thunder", -16)
	# sounds from the dark, mostly behind somebody
	_amb_t -= delta
	if _amb_t <= 0:
		_amb_t = randf_range(14.0, 32.0)
		var p: Node = ps[randi() % ps.size()]
		var behind: Vector3 = p.global_transform.basis.z.rotated(Vector3.UP, randf_range(-1.0, 1.0))
		var pos: Vector3 = p.global_position + behind * randf_range(10.0, 25.0) + Vector3(0, 0.5, 0)
		var pick := ["rustle", "rustle", "creak", "creak"]
		var cw: Array = cow_near(COW_HEAR, p.global_position)
		if _cows > 0 and t > 30.0 and randf() < 0.3 and not cw.is_empty():
			pick = ["cow"]       # (2026-11-30: only a live cow on the map moos, from where it stands - no cows in a town)
			_cows -= 1
			pos = (cw[0] as Vector3) + Vector3(0, 1.2, 0)
		var sname: String = pick[randi() % pick.size()]
		_ambient.rpc(sname, pos, -2.0 if sname != "distant" else 2.0)
	# after the quiet start, now and then one of them goes hunting a lone merc
	_stalk_t -= delta
	if _stalk_t <= 0 and not calm():
		_stalk_t = randf_range(35.0, 60.0)
		# (0.72.13) a test "ghost" merc nobody notices is nobody's prey either
		ps = ps.filter(func(q): return not q.has_meta("ghost"))
		if ps.is_empty():
			pass
		elif not AD.off():
			# (0.64) only in a quiet build-up, and only a man they know is out alone - where they last had him
			var lk: Array = AD.lone_known(self, ps) if AD.phase(self) == "build" and AD.quiet(self) > 25.0 else []
			if not lk.is_empty():
				var hunter2: Node = null
				for a in aliens():
					if not a.dead and a.state == a.S.LURK and (hunter2 == null or a.global_position.distance_to(lk[1]) < hunter2.global_position.distance_to(lk[1])):
						hunter2 = a
				if hunter2:
					hunter2._tlog("director hunt %s" % lk[0].name)
					hunter2.stalk(lk[0], lk[1])
		elif t - combat_t > 20.0:
			var prey: Node = null
			var best := -1.0
			for p in ps:
				if p.downed: continue
				var dmin := 1e9
				for o in ps:
					if o != p: dmin = min(dmin, o.global_position.distance_to(p.global_position))
				if dmin > best:
					best = dmin
					prey = p
			var hunter: Node = null
			for a in aliens():
				if prey == null:      # (0.72.13) everybody down: no prey (prey.global_position crashed)
					break
				if not a.dead and a.state == a.S.LURK and (hunter == null or a.global_position.distance_to(prey.global_position) < hunter.global_position.distance_to(prey.global_position)):
					hunter = a
			if prey and hunter:
				hunter.stalk(prey)

## The mercenaries' part of a mission reward (split between them); the rest goes to the base.
const MERC_SHARE := 0.4
## (0.70) Pay for each civilian brought out alive, into the team's pot (the base gets its own 60 kr).
const CIV_PAY := 30

## (0.70, Ari: "ať někdo nemá velký štěstí, ať to víc pobízí ke spolupráci") Everything the
## mercenaries earn on a mission goes into one pot: each one's pay (30/100 kr + 30 a kill, 80 a capture,
## 25 a revive), the mercs' part of the reward, CIV_PAY for every civilian saved - all × the mission
## rating - and the alien packs picked up (as found). The pot is split evenly between everyone who
## was in the team at the end (the fallen too: their part goes to the recruit who takes over their
## savings). Counted on every machine from synced numbers (kills, captures, revives, salvage), the
## same way as quality(). Who walks out of a co-op mission alone (only) gets only his own part.
## Experience stays personal.
var my_pot := {}
func team_pot(success: bool, q: float, only: Node = null) -> Dictionary:
	var ps: Array = [only] if only else players()
	var n := maxi(1, ps.size())
	var work := 0
	var found := 0
	for p in ps:
		work += (100 if success else 30) + int(p.kills) * 30 + int(p.captures) * 80 + int(p.get("revives")) * 25
		found += int(p.get("salvage"))
	var civ := 0
	if only == null:
		for c in civilians():
			if c.saved:
				civ += 1
	var reward := int(int(Net.mission_params.get("reward", 0)) * MERC_SHARE) if success else 0
	if only:
		reward = int(reward / float(maxi(1, players().size())))
	var total := int((work + reward + civ * CIV_PAY) * q) + found
	return {"total": total, "share": int(floor(total / float(n))), "n": n, "found": found, "civ": civ * CIV_PAY,
		"reward": reward}

func pot_text(pot: Dictionary) -> String:
	var parts := []
	if int(pot["found"]) > 0:
		parts.append("nálezy %d kr" % int(pot["found"]))
	if int(pot["civ"]) > 0:
		parts.append("civilisté %d kr" % int(pot["civ"]))
	return "Společná hromádka týmu %d kr%s, děleno %d = %d kr každému" % [int(pot["total"]),
		(" (z toho " + ", ".join(parts) + ")") if not parts.is_empty() else "", int(pot["n"]), int(pot["share"])]

## Quiet beats (no radio chatter any more): a knock on the hull, a lure in the barn, the
## power going out. And when the job is done, the banner at the top says so.
var done_banner := false

func _story(ps: Array) -> void:
	if not AD.off():
		# (0.64) the beats wait for a quiet moment: never in a fight, never right after one
		if t > 60.0 and not _radio_done.has("knock_snd") and AD.beat_ok(self, 40.0, 0.0):
			_radio_done["knock_snd"] = true
			_knock.rpc()
		elif t > 100.0 and map["barn"] != Vector3.ZERO and not _radio_done.has("lure") and _radio_done.has("knock_snd") and AD.beat_ok(self, 30.0):
			_radio_done["lure"] = true
			for a in aliens():
				if not a.dead and a.state == a.S.LURK:
					a.lurk_at(map["barn"])
					break
		elif t > 150.0 and not _radio_done.has("power") and _radio_done.has("knock_snd") and AD.beat_ok(self, 35.0):
			_radio_done["power"] = true
			_blackout.rpc()
		_done_check()
		return
	if t > 95.0 and not _radio_done.has("knock_snd"):
		_radio_done["knock_snd"] = true
		_knock.rpc()
	if t > 150.0 and map["barn"] != Vector3.ZERO and not _radio_done.has("lure"):
		_radio_done["lure"] = true
		for a in aliens():
			if not a.dead and a.state == a.S.LURK:
				a.lurk_at(map["barn"])
				break
	if t > 210.0 and not _radio_done.has("power"):
		_radio_done["power"] = true
		_blackout.rpc()
	_done_check()

## Is the task of this mission fulfilled (the team may fly home with a success)?
func _objective_met() -> bool:
	match mtype():
		"rescue", "pilot":
			var v := vip()
			return v != null and v.saved
		"sabotage":
			return not beacons.is_empty() and beacons_left() == 0
		"base", "mars":
			return false
		"alienbase":
			return core_down()
		"convoy":
			return convoy_saved
		"radar":
			return radar_on
		"bug":
			return bug_tagged
		"quarantine":
			return not beacons.is_empty() and beacons_left() == 0
		"recovery":
			return _spawned and kits_left() == 0
	return _spawned and aliens_total > 0 and alive_aliens() == 0

## Host: the objective met -> the banner (Enter = fly home at once); (0.69, Ari) reinforcements
## landing after it ("kill them all" missions) take it away until they are down too.
func _done_check() -> void:
	if not done_banner and _objective_met():
		_show_done.rpc(next_alien_id)
	elif done_banner and _kill_all() and alive_aliens() > 0:
		_hide_done.rpc()

## Missions whose task is "the crew down" (not a rescue, beacons, a core...).
func _kill_all() -> bool:
	return not mtype() in ["rescue", "sabotage", "base", "mars", "alienbase", "convoy", "pilot", "radar", "bug", "quarantine", "recovery"]

@rpc("authority", "call_local", "reliable")
func _hide_done() -> void:
	done_banner = false
	Game.play_ui(self, "warning_alarm", -8)
	if hud:
		hud.message("POSILY! Úkol ještě není splněný - zneškodněte i je (nebo odleťte z místa výsadku bez splněné mise).", 8.0)

## (0.69) The job was done once (reinforcements may have come since); aliens numbered from
## _reinf_from on came after it (no loot from them when the team leaves before they are down).
var _done_once := false
var _reinf_from := -1
func _is_reinf(a: Node) -> bool:
	return _reinf_from >= 0 and String(a.name).begins_with("A") and int(String(a.name).substr(1)) >= _reinf_from

@rpc("authority", "call_local", "reliable")
func _show_done(first_reinf := -1) -> void:
	done_banner = true
	if not _done_once:
		_done_once = true
		_reinf_from = first_reinf
		var me: Node = local_player()
		if me and not me.dead and not me.downed:
			me.say("clear", 0.9)      # (0.73) „Čisto. Prostor zajištěn.“
	Game.play_ui(self, "ping", -6)
	if hud:
		hud.message("ÚKOL SPLNĚN. Enter = odletět hned, transport vás vyzvedne (k lodi se vracet nemusíte).", 8.0)

# ---- rockets, explosions, smoke and mines --------------------------------------------------
@rpc("any_peer", "call_local", "reliable")
func fire_rocket(from: Vector3, dir: Vector3, shooter: String, kind := "rocket") -> void:
	var r := Node3D.new()
	r.set_script(preload("res://scripts/rocket.gd"))
	r.kind = kind
	r.dir = dir
	r.shooter = shooter
	r.mission = self
	add_child(r)
	r.global_position = from

## A blast's bang (0.57): the beasts that hunt by ear are deafened by it (Pitva Ohaře).
func blast_shock(p: Vector3, radius: float) -> void:
	for a in aliens():
		if not a.dead and a.global_position.distance_to(p) < radius:
			a.blast_near(p)

## Host: damage around a point (rockets, autocannon shells, mines).
@rpc("any_peer", "call_local", "reliable")
func explode(p: Vector3, radius: float, dmg: float, by: String, big: bool) -> void:
	var _pt := PerfLog.t0()
	_pl_explode(p, radius, dmg, by, big)
	PerfLog.took("výbuch", _pt)

func _pl_explode(p: Vector3, radius: float, dmg: float, by: String, big: bool) -> void:
	if not multiplayer.is_server():
		return
	_boom.rpc(p, big)
	noise(p, 50.0 if big else 30.0)
	blast_shock(p, 14.0 if big else 10.0)
	blast_breakables(p, radius, dmg)
	if wreck: wreck.blast(p, radius, dmg, by)
	_cargo_blast(p, radius, dmg)
	# a blast near anything that burns may set it alight
	if randf() < (0.75 if _flammable_near(p, radius + 1.0) else 0.12):
		ignite(p)
	var shooter: Node = actors.get_node_or_null(by)
	for a in aliens():
		var d: float = a.global_position.distance_to(p)
		if d < radius and not a.dead:
			hit_kind = "explosion"
			a.damage(dmg * (1.0 - d / radius) + 8.0, p, shooter)
			hit_kind = ""
	for pl in players():
		var d2: float = pl.global_position.distance_to(p)
		if d2 < radius * 0.9 and not pl.dead:
			pl.hurt.rpc_id(pl.get_multiplayer_authority(), dmg * 0.6 * (1.0 - d2 / radius), p, false, "blast")
	for st in sentries():
		var d3: float = (st as Node3D).global_position.distance_to(p)
		if d3 < radius:
			st.sentry_hit(dmg * (1.0 - d3 / radius) + 8.0)

# ---- destruction: planks, fences, crates and windows break; brick and sheet metal only to
# explosives and plasma (like the old game, the ground itself stays) ------------------------------
const BREAK_MULT := {
	"bullet": {"wood": 1.0, "crate": 1.0, "glass": 1.0, "brick": 0.0, "metal": 0.0},
	"melee": {"wood": 0.5, "crate": 2.0, "glass": 1.0, "brick": 0.0, "metal": 0.0},
	"plasma": {"wood": 2.5, "crate": 2.5, "glass": 1.0, "brick": 0.6, "metal": 0.4},
	"explosion": {"wood": 3.0, "crate": 3.0, "glass": 1.0, "brick": 1.0, "metal": 0.7},
	"fire": {"wood": 1.0, "crate": 1.2, "glass": 0.6, "brick": 0.0, "metal": 0.0},
	"melt": {"wood": 3.0, "crate": 3.0, "glass": 3.0, "brick": 2.0, "metal": 1.6}}     # the Ohnivec's heat: nothing holds
var _nav_dirty := 0.0

@rpc("any_peer", "call_local", "reliable")
func hit_breakable(i: int, dmg: float, kind: String) -> void:
	var _pt := PerfLog.t0()
	_pl_hit_breakable(i, dmg, kind)
	PerfLog.took("zásah zdi", _pt)

func _pl_hit_breakable(i: int, dmg: float, kind: String) -> void:
	if not multiplayer.is_server() or i < 0 or i >= map.get("breakables", []).size():
		return
	var n0 = map["breakables"][i]
	if not is_instance_valid(n0) or n0.get_meta("broken", false):
		return
	var n: Node3D = n0
	var k: float = BREAK_MULT.get(kind, BREAK_MULT["bullet"]).get(String(n.get_meta("break_kind")), 0.0)
	if k <= 0.0:
		return
	var hp: float = float(n.get_meta("hp")) - dmg * k
	n.set_meta("hp", hp)
	if hp <= 0.0:
		_break.rpc(i)

## A wooden building whose walls are mostly gone loses its roof (it does not hang in the air).
func _roofs_check() -> void:
	var _pt := PerfLog.t0()
	_pl_roofs_check()
	PerfLog.took("kontrola střech", _pt)

func _pl_roofs_check() -> void:
	var arr: Array = map.get("breakables", [])
	for r in map.get("wood_roofs", []):
		if not is_instance_valid(r["node"]):
			continue      # (a typed var cannot take a freed node - fireshot)
		var n: Node3D = r["node"]
		if n.has_meta("falling"):
			continue
		var rect: Rect2 = r["rect"]
		# (0.72.5 výkon) které dřevěné kusy pod střechou stojí, se spočítá jednou (dřív se při každém
		# rozbitém prkně procházely všechny kusy mapy pro každou střechu: 3–9 ms na kus ve městě)
		if not r.has("walls"):
			var ws := []
			for i in arr.size():
				var b = arr[i]
				if not is_instance_valid(b) or String(b.get_meta("break_kind", "")) != "wood":
					continue
				var bp: Vector3 = (b as Node3D).global_position
				if bp.y > n.global_position.y + 0.5 or not rect.has_point(Vector2(bp.x, bp.z)):
					continue
				ws.append(i)
			r["walls"] = ws
		var total := 0
		var gone := 0
		for i in r["walls"]:
			var b = arr[i]
			if not is_instance_valid(b):
				continue        # (stejně jako dřív: už uklizený kus se nepočítá)
			total += 1
			if b.get_meta("broken", false):
				gone += 1
		if total > 0 and float(gone) / total >= 0.4:
			n.set_meta("falling", true)
			Game.play_at(self, "wood_collapse", n.global_position, 4)
			var tw := create_tween()
			tw.tween_property(n, "position:y", n.position.y - 2.4, 0.9).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.parallel().tween_property(n, "rotation:z", randf_range(-0.25, 0.25), 0.9)
			tw.tween_callback(func(): if _nav_cache: _nav_cache.touch(n))     # (0.72.5: spadlá střecha je jinde)
			tw.tween_interval(6.0)
			tw.tween_callback(n.queue_free)
			tw.tween_callback(func(): _nav_dirty = 1.0)     # (0.70) the paths learn the fallen roof is gone
			# dust and sparks where it hit
			var parts := CPUParticles3D.new()
			parts.one_shot = true
			parts.amount = 40
			parts.lifetime = 2.0
			parts.explosiveness = 0.8
			parts.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
			parts.emission_box_extents = Vector3(rect.size.x * 0.4, 0.3, rect.size.y * 0.4)
			parts.direction = Vector3.UP
			parts.initial_velocity_min = 1.0
			parts.initial_velocity_max = 3.0
			parts.color = Color(0.25, 0.22, 0.2)
			var pm := BoxMesh.new()
			pm.size = Vector3(0.15, 0.15, 0.15)
			parts.mesh = pm
			add_child(parts)
			parts.global_position = Vector3(rect.get_center().x, n.global_position.y - 1.5, rect.get_center().y)
			parts.emitting = true
			get_tree().create_timer(3.0).timeout.connect(parts.queue_free)

## Host: a blast breaks what is around it.
func blast_breakables(p: Vector3, radius: float, dmg: float) -> void:
	if not multiplayer.is_server():
		return
	var arr: Array = map.get("breakables", [])
	for i in breakables_near(p, radius + 1.0):
		var n = arr[i]
		if is_instance_valid(n) and not n.get_meta("broken", false):
			var d: float = n.global_position.distance_to(p)
			if d < radius + 1.0:
				hit_breakable(i, dmg * clampf(1.2 - d / (radius + 1.0), 0.2, 1.0), "explosion")

@rpc("authority", "call_local", "reliable")
func _break(i: int) -> void:
	var _pt := PerfLog.t0()
	_pl_break(i)
	PerfLog.took("rozbití kusu", _pt)

func _pl_break(i: int) -> void:
	var n0 = map["breakables"][i]
	if not is_instance_valid(n0) or n0.get_meta("broken", false):
		return
	var n: Node3D = n0
	n.set_meta("broken", true)
	var kind := String(n.get_meta("break_kind"))
	var at := n.global_position
	if n.has_meta("lamp"):
		_lamp_out(n)
		return
	if n == map.get("core") and multiplayer.is_server():
		hud_note.rpc("ŘÍDICÍ JÁDRO ZNIČENO! Zpět k šachtě.")
	if n.has_meta("explode") and multiplayer.is_server():
		# the power core of a big ship: it goes up
		var ex: Array = n.get_meta("explode")
		get_tree().create_timer(0.4).timeout.connect(func(): explode(at, float(ex[0]), float(ex[1]), "-", true))
	var sz := Vector3.ONE
	var mat: Material = null
	for c in n.get_children():
		if c is MeshInstance3D and c.mesh is BoxMesh:
			sz = (c.mesh as BoxMesh).size
			mat = c.material_override
	# debris: a burst of chunks of the same stuff, a cloud of dust, a crack
	var parts := CPUParticles3D.new()
	parts.one_shot = true
	parts.amount = clampi(int(sz.x * sz.y * sz.z * 14.0) + 8, 8, 60)
	parts.lifetime = 1.6
	parts.explosiveness = 0.95
	parts.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	parts.emission_box_extents = sz * 0.5
	parts.direction = Vector3(0, 1, 0)
	parts.spread = 70.0
	parts.initial_velocity_min = 1.5
	parts.initial_velocity_max = 4.5
	parts.gravity = Vector3(0, -12, 0)
	parts.angular_velocity_min = -300
	parts.angular_velocity_max = 300
	var chunk := BoxMesh.new()
	chunk.size = Vector3(0.18, 0.1, 0.14) if kind != "glass" else Vector3(0.06, 0.06, 0.01)
	chunk.material = mat
	parts.mesh = chunk
	add_child(parts)
	parts.global_transform = n.global_transform
	parts.emitting = true
	get_tree().create_timer(2.5).timeout.connect(parts.queue_free)
	if kind == "glass":
		HitMarks.pane_broke(self, n, sz, mat)      # (10. 12.) střepy zůstanou v rámu
	# some rubble stays (knee-high at most, so it does not block the way)
	if kind in ["brick", "wood", "crate"]:
		var rub := MeshInstance3D.new()
		var rb := BoxMesh.new()
		rb.size = Vector3(maxf(sz.x, 0.4) * 0.9, 0.18, maxf(sz.z, 0.4) * 0.9)
		rub.mesh = rb
		rub.material_override = mat
		add_child(rub)
		rub.global_position = Vector3(at.x, 0.09 + (at.y - sz.y / 2 if at.y - sz.y / 2 > 0.5 else 0.0), at.z)
		rub.rotation.y = n.global_rotation.y
	if kind == "wood" and fires.values().any(func(f): return (f["pos"] as Vector3).distance_to(at) < 5.0):
		Game.play_at(self, "wood_collapse", at, 0)
	if kind == "wood":
		_roofs_check()
	if n.has_meta("explode") or n == map.get("core"):
		Game.play_at(self, "core_explode", at, 8)
		for c in n.get_children():
			if c is AudioStreamPlayer3D: c.stop()
	Game.play_at(self, "wood_break" if kind == "wood" or kind == "crate" else ("glass_break" if kind == "glass" else "explosion"), at, -4 if kind != "brick" else -10)
	for dn in n.get_meta("deco", []):
		if is_instance_valid(dn):
			(dn as Node).queue_free()       # the window frame on a wall piece that is gone
			if (dn as Node).has_meta("mg"): merge_dirty(dn.get_meta("mg"))
	for c in n.get_children():
		if c.has_meta("mg"): merge_dirty(c.get_meta("mg"))
	n.queue_free()
	_nav_dirty = 2.0

## (Ari 17. 11.) A shot-out lamp: the light, the lens and the moths go dark for good, a pop of glass and
## a few sparks. Runs on every machine (from the rpc _break), so the street is dark for everyone.
func _lamp_out(n: Node3D) -> void:
	var l = n.get_meta("lamp")
	var at := n.global_position
	if is_instance_valid(l):
		l.set_meta("shot", true)
		l.visible = false
		for k in ["lens", "moths"]:
			var o = l.get_meta(k) if l.has_meta(k) else null     # (get_meta s výchozím null hlásí chybu do logu)
			if is_instance_valid(o):
				(o as Node3D).visible = false
	var parts := CPUParticles3D.new()
	parts.one_shot = true
	parts.amount = 18
	parts.lifetime = 1.0
	parts.explosiveness = 1.0
	parts.direction = Vector3(0, -1, 0)
	parts.spread = 80.0
	parts.initial_velocity_min = 1.0
	parts.initial_velocity_max = 3.0
	parts.gravity = Vector3(0, -12, 0)
	var chip := BoxMesh.new()
	chip.size = Vector3(0.04, 0.04, 0.008)
	var cm := StandardMaterial3D.new()
	cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cm.albedo_color = Color(1.0, 0.85, 0.5)
	chip.material = cm
	parts.mesh = chip
	add_child(parts)
	parts.global_position = at
	parts.emitting = true
	get_tree().create_timer(1.5).timeout.connect(func(): if is_instance_valid(parts): parts.queue_free())
	Game.play_at(self, "glass_break", at, -6)
	n.queue_free()

## 0.62 výkon: rozbitý kus zmizí i ze sloučené sítě své zdi (map_gen._merge_breakable); přestaví se
## jednou na konci snímku, i když výbuch rozbije víc kusů naráz.
var _mg_dirty := {}
func merge_dirty(g) -> void:
	if not is_instance_valid(g):
		return
	if _mg_dirty.is_empty():
		_merge_flush.call_deferred()
	_mg_dirty[g] = true

func _merge_flush() -> void:
	var _pt := PerfLog.t0()
	_pl_merge_flush()
	PerfLog.took("přestavba sloučené zdi", _pt)

func _pl_merge_flush() -> void:
	for g in _mg_dirty:
		if is_instance_valid(g):
			preload("res://scripts/map_gen.gd").merge_build(g)
	_mg_dirty.clear()

## Host: after things broke, the aliens learn the new ways through (rebuilt in the background).
func _nav_tick(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_nav_tick(delta)
	PerfLog.took("mise._nav_tick", _pt)

func _pl_nav_tick(delta: float) -> void:
	if _nav_dirty <= 0.0:
		return
	_nav_dirty -= delta
	if _nav_dirty <= 0.0 and multiplayer.is_server():
		# 0.62 výkon: jen změněné čtverce mapy, pečení ve vlákně (dřív zásek ~180 ms, viz nav_cache.gd)
		if _nav_cache == null:
			_nav_prime()
		if _nav_cache:
			_nav_cache.rebake()

## 0.62 výkon: paměť geometrie cest po čtvercích (hostitel; hned při načtení mise, ne až při prvním rozbití).
var _nav_cache: RefCounted
func _nav_prime() -> void:
	var nav := find_child("Nav", true, false) as NavigationRegion3D
	if nav and nav.navigation_mesh:
		_nav_cache = preload("res://scripts/nav_cache.gd").new(nav)
		var t0 := Time.get_ticks_msec()
		_nav_cache.prime()
		if Game.autotest() != "": print("[NAV] cache %d ms" % (Time.get_ticks_msec() - t0))

@rpc("authority", "call_local", "reliable")
func _boom(p: Vector3, big: bool) -> void:
	if life and life.has_method("disturb"):
		life.disturb(p, 85.0 if big else 50.0)
	nvg_glare(p, 30.0 if big else 18.0, 1.0 if big else 0.7)
	var pl := local_player()
	if pl == null and not players().is_empty():
		pl = players()[0]
	if Game.cmd_arg("oldblast", "") == "1":
		if big:
			if pl: pl._explosion_fx(p)
		else:
			Game.play_at(self, "explosion", p, -6)
			var l0 := OmniLight3D.new()
			l0.light_color = Color(1.0, 0.6, 0.25)
			l0.light_energy = 4.0
			l0.omni_range = 5.0
			add_child(l0)
			l0.global_position = p
			get_tree().create_timer(0.08).timeout.connect(l0.queue_free)
		return
	# (2026-12-09) a planted charge on a beacon: the big one (the beacon goes right after, _beacon_gone)
	if big and _planted_beacon_near(p):
		_beacon_fx(p)
	elif big:
		if pl: pl._explosion_fx(p)
	else:
		Game.play_at(self, "explosion", p, -6)
		BlastFx.spawn(self, p, 0.55, "small")
		BlastFx.mark(self, p, 0.6)

func _planted_beacon_near(p: Vector3) -> bool:
	for b in beacons:
		if b["planted"] and not b["gone"] and (b["pos"] as Vector3).distance_to(p) < 1.6:
			return true
	return false

## (2026-12-09, Ari: „větší výbuch pro majáky“) hřib ohně, sloup kouře, velké saze. Jen obraz, každý počítač sám.
func _beacon_fx(p: Vector3) -> void:
	Game.play_at(self, "explosion_big", p, 6)
	BlastFx.spawn(self, p, 2.4, "huge")
	BlastFx.mark(self, p, 2.6)

var smokes := []     # [{pos, until}]
const SMOKE_R := 4.5

func add_smoke(p: Vector3) -> void:
	var _pt := PerfLog.t0()
	_pl_add_smoke(p)
	PerfLog.took("kouř", _pt)

func _pl_add_smoke(p: Vector3) -> void:
	var c := CPUParticles3D.new()
	smokes.append({"pos": p, "until": t + 28.0, "born": t, "node": c})
	c.amount = 90
	c.lifetime = 6.0
	c.preprocess = 2.0
	c.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	c.emission_sphere_radius = 2.5
	c.gravity = Vector3(0, 0.05, 0) + wind_now() * 0.12     # (2026-11-17) the wind takes it away
	c.initial_velocity_min = 0.1
	c.initial_velocity_max = 0.4
	c.scale_amount_min = 2.0
	c.scale_amount_max = 4.0
	c.mesh = _smoke_quad(Color(0.55, 0.56, 0.58, 0.55), 1.6)
	_smoke_fade(c)
	add_child(c)
	c.global_position = p + Vector3(0, 1.2, 0)
	get_tree().create_timer(28.0).timeout.connect(func(): if is_instance_valid(c): c.emitting = false)
	get_tree().create_timer(35.0).timeout.connect(c.queue_free)

# ---- fire: it spreads over wood and crates, burns buildings down, hurts, and smokes ------------
## Host decides; every machine shows the flames, the light, the roar and the black smoke column
## (the smoke is a wall for the eyes - the aliens' and ours).
var fires := {}            # id -> {pos, node, light, sound, until, size}
var _fire_id := 0
var _fire_t := 0.0
const FIRE_MAX := 24

func _flammable_near(p: Vector3, r: float) -> bool:
	var arr: Array = map.get("breakables", [])
	for i in breakables_near(p, r):
		var b = arr[i]
		if is_instance_valid(b) and not b.get_meta("broken", false) and String(b.get_meta("break_kind", "")) in ["wood", "crate"] \
				and (b as Node3D).global_position.distance_to(p) < r:
			return true
	return false

## Host: a blast sets alight the wood and crates around it (each with @a chance, at most @a most
## fires; broken pieces burn too). Returns how many caught.
func ignite_around(p: Vector3, r: float, chance: float, most: int) -> int:
	if not multiplayer.is_server():
		return 0
	var lit := 0
	var near: Array = []
	var arr: Array = map.get("breakables", [])
	for i in breakables_near(p, r):
		var b = arr[i]
		if is_instance_valid(b) and String(b.get_meta("break_kind", "")) in ["wood", "crate"] \
				and (b as Node3D).global_position.distance_to(p) < r:
			near.append(b)
	near.shuffle()
	for b in near:
		if lit >= most:
			break
		if randf() < chance:
			var bp: Vector3 = (b as Node3D).global_position
			var n0 := fires.size()
			ignite(Vector3(bp.x, p.y + 0.3, bp.z), 0.9)
			if fires.size() > n0:
				lit += 1
	return lit

## Host: sets a fire at @a p (if none burns right there yet).
func ignite(p: Vector3, size := 1.0) -> void:
	if not multiplayer.is_server() or fires.size() >= FIRE_MAX:
		return
	for f in fires.values():
		if (f["pos"] as Vector3).distance_to(p) < 2.2:
			return
	_fire_id += 1
	var gp := p
	var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.5, 0), p + Vector3(0, -3.0, 0), 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		gp = hit.position
	_fire_on.rpc(_fire_id, gp, size, randf_range(35.0, 60.0))

@rpc("authority", "call_local", "reliable")
func _fire_on(id: int, p: Vector3, size: float, life: float) -> void:
	var _pt := PerfLog.t0()
	_pl_fire_on(id, p, size, life)
	PerfLog.took("oheň", _pt)

func _pl_fire_on(id: int, p: Vector3, size: float, life: float) -> void:
	var n := Node3D.new()
	add_child(n)
	n.global_position = p
	# (2026-11-27 výkon) ohně těsně u sebe (hořící dům) kreslí jeden společný sloup kouře:
	# 24 sloupů po 50 průhledných čtvercích až 9 m velkých se kreslily přes sebe (přes celou obrazovku)
	var crowd := 0
	if not _oldfx():
		for f0 in fires.values():
			if (f0["pos"] as Vector3).distance_to(p) < FIRE_PLUME_GAP:
				crowd += 1
	var fl := CPUParticles3D.new()
	fl.amount = int(36 * size)
	fl.lifetime = 0.9
	fl.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	fl.emission_box_extents = Vector3(0.7, 0.1, 0.7) * size
	fl.direction = Vector3(0, 1, 0)
	fl.spread = 12.0
	fl.gravity = Vector3(0, 2.5, 0) + wind_now() * 0.9       # (2026-11-17) the flames lean with the wind
	fl.initial_velocity_min = 0.6
	fl.initial_velocity_max = 1.6
	fl.scale_amount_min = 0.6
	fl.scale_amount_max = 1.4
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.85, 0.3, 1.0))
	grad.set_color(1, Color(0.7, 0.1, 0.02, 0.0))
	grad.add_point(0.4, Color(1.0, 0.45, 0.08, 0.9))
	fl.color_ramp = grad
	var qm := QuadMesh.new()
	qm.size = Vector2(0.55, 0.75) * size
	qm.material = _flame_mat()
	fl.mesh = qm
	n.add_child(fl)
	# black smoke: a tall, wide column
	var sm := CPUParticles3D.new()
	sm.amount = 50 if crowd == 0 else (FIRE_PLUME_THIN if crowd < 3 else 6)
	sm.lifetime = 7.0
	sm.preprocess = 3.0
	sm.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	sm.emission_sphere_radius = 1.2 * size
	sm.direction = Vector3(0, 1, 0)
	sm.spread = 25.0
	sm.gravity = Vector3(0, 0.6, 0) + wind_now() * 0.5
	sm.initial_velocity_min = 0.6
	sm.initial_velocity_max = 1.2
	sm.scale_amount_min = 2.5
	sm.scale_amount_max = 5.0
	sm.mesh = _smoke_quad(Color(0.09, 0.085, 0.08, 0.6))
	_smoke_fade(sm)
	n.add_child(sm)
	sm.position = Vector3(0, 1.6, 0)
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.5, 0.15)
	l.light_energy = 2.5
	l.omni_range = 9.0 * size
	l.shadow_enabled = true
	Game.shadow_light(l)
	if not _oldfx():
		l.shadow_enabled = false          # (stín dostanou jen nejbližší ohně, _fire_shadows)
		_fire_shadow_t = 0.0
	n.add_child(l)
	l.position = Vector3(0, 1.0, 0)
	var snd := AudioStreamPlayer3D.new()
	snd.name = "Crackle"
	snd.stream = Game.loop_stream("fire_crackle")
	snd.unit_size = 4.0
	snd.max_distance = 40.0
	snd.volume_db = -4.0
	snd.bus = "SFX"
	n.add_child(snd)
	snd.play()
	Game.play_at(self, "fire_ignite", p + Vector3.UP * 0.5, -2)
	fires[id] = {"pos": p, "node": n, "light": l, "until": t + life, "size": size, "flames": fl, "smoke": sm}
	# the smoke blocks sight like a smoke grenade, a little above the flames
	smokes.append({"pos": p + Vector3(0, 0.6, 0), "until": t + life + 8.0, "plume": true})

@rpc("authority", "call_local", "reliable")
func _fire_off(id: int) -> void:
	if not fires.has(id):
		return
	var f: Dictionary = fires[id]
	fires.erase(id)
	(f["flames"] as CPUParticles3D).emitting = false
	(f["smoke"] as CPUParticles3D).emitting = false
	(f["light"] as OmniLight3D).queue_free()
	var n: Node3D = f["node"]
	get_tree().create_timer(8.0).timeout.connect(func(): if is_instance_valid(n): n.queue_free())
	# soot where it burned (2026-11-22, Ari: „černé fleky na zemi“ - dřív plný černý kotouč 2,8 m,
	# který ležel přes podlahu a podlézal zdi a prahy; teď obtisk s roztřepeným okrajem, jen na zemi)
	scorch_at(f["pos"] as Vector3, float(f["size"]))

static var _soot_tex: ImageTexture = null

# ---- (2026-11-27, Ari: „lagy při větším požáru domů a více efektech") ---------------------------
## Stresový test firelag (24 ohňů a granát každých 1,5 s) ukázal, že procesor drží (7 ms), brzdí
## kreslení: (1) žádné částice (plameny, kouř, úlomky, jiskry) neměly vypnutý stín - každý
## pohybující se čtvereček se každý snímek kreslil do stínu měsíce/slunce a do stínu každé lampy
## a ohně v dosahu, a protože se hýbou, stíny všech těch světel se přepočítávaly každý snímek;
## (2) každý oheň měl světlo se stínem (bodové světlo = 6 pohledů na scénu); teď stín jen nejbližší
## FIRE_SHADOWS ohně u kamery; (3) ohně u sebe kreslily každý svůj sloup kouře; (4) každý oheň měl
## vlastní materiál (žádné sdílení); (5) výbuch a šíření ohně procházely všechny rozbitelné kusy mapy
## (ve městě 2 400) - teď mřížka po 8 m. --oldfire=1 = postaru (A/B). Nic se nemění po síti.
static var _old_fx := -1
static func _oldfx() -> bool:
	if _old_fx < 0:
		_old_fx = 1 if Game.cmd_arg("oldfire", "") == "1" else 0
	return _old_fx == 1
const FIRE_PLUME_GAP := 5.0      # oheň blíž než tohle k jinému = jen slabý dým navíc
const FIRE_PLUME_THIN := 14
const FIRE_SHADOWS := [0, 2, 4]   # podle Nastavení → Stíny (nízké / střední / vysoké)
var _fire_shadow_t := 0.0
static var _fx_mats := {}

func _fx_no_shadow(n: Node) -> void:
	if n is CPUParticles3D or n is GPUParticles3D:
		(n as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func _flame_mat() -> StandardMaterial3D:
	if _fx_mats.has("flame2") and not _oldfx():
		return _fx_mats["flame2"]
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.vertex_color_use_as_albedo = true
	fm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	if not _oldfx():
		fm.albedo_texture = flame_tex()      # (2026-12-10) kulatý plamínek místo obdélníku
	_fx_mats["flame2"] = fm
	return fm

## (2026-12-10, Ari: šedé čtverce kouře) měkký kulatý obláček místo plného čtverce
static var _puff_tex: GradientTexture2D = null
static func puff_tex() -> GradientTexture2D:
	if _puff_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.35, Color(1, 1, 1, 0.75))
		_puff_tex = GradientTexture2D.new()
		_puff_tex.gradient = g
		_puff_tex.fill = GradientTexture2D.FILL_RADIAL
		_puff_tex.fill_from = Vector2(0.5, 0.5)
		_puff_tex.fill_to = Vector2(1.0, 0.5)
		_puff_tex.width = 64
		_puff_tex.height = 64
	return _puff_tex

## (2026-12-10) plamen: stejný kulatý okraj, ale plnější střed – s puff_tex by oheň (sčítané světlo) zeslábl
static var _flame_tex: GradientTexture2D = null
static func flame_tex() -> GradientTexture2D:
	if _flame_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.5, Color(1, 1, 1, 0.9))
		_flame_tex = puff_tex().duplicate()
		_flame_tex.gradient = g
	return _flame_tex

static func _smoke_quad(col: Color, sz := 1.8) -> QuadMesh:
	var key := "smoke3_%s_%.2f" % [col.to_html(), sz]
	if _fx_mats.has(key) and not _oldfx():
		return _fx_mats[key]
	var sq := QuadMesh.new()
	sq.size = Vector2(sz, sz)
	var smat := StandardMaterial3D.new()
	smat.albedo_color = col
	smat.vertex_color_use_as_albedo = true      # (barva částice ji jen násobí – _smoke_fade)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	smat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if not _oldfx():
		smat.albedo_texture = puff_tex()
	sq.material = smat
	_fx_mats[key] = sq
	return sq

## (2026-12-10, Ari: tmavé čtverce po ohni) Obláček kouře se na začátku rozplyne do plné síly a ke
## konci života plynule vybledne – dřív zůstal plně tmavý a naráz zmizel.
static var _smoke_ramp_g: Gradient = null
static func _smoke_fade(c: CPUParticles3D) -> void:
	if _oldfx():
		return
	if _smoke_ramp_g == null:
		_smoke_ramp_g = Gradient.new()
		_smoke_ramp_g.set_color(0, Color(1, 1, 1, 0))
		_smoke_ramp_g.set_color(1, Color(1, 1, 1, 0))
		_smoke_ramp_g.add_point(0.12, Color(1, 1, 1, 1))
		_smoke_ramp_g.add_point(0.55, Color(1, 1, 1, 0.85))
	c.color_ramp = _smoke_ramp_g

## (pod načítací obrazovkou) Plameny, kouř a úlomky se na pár snímků ukážou před kamerou, ať se
## jejich shadery připraví předem - první oheň nebo rozbitá zeď jinak sekla (kompilace).
func warm_fx(holder: Node3D) -> void:
	if gfx and gfx.has_method("warm"):
		gfx.warm(holder)
	if _oldfx():
		return
	var meshes := [null, _smoke_quad(Color(0.09, 0.085, 0.08, 0.6)), _smoke_quad(Color(0.55, 0.56, 0.58, 0.55), 1.6), null]
	var fq := QuadMesh.new()
	fq.size = Vector2(0.5, 0.7)
	fq.material = _flame_mat()
	meshes[0] = fq
	var chunk := BoxMesh.new()
	chunk.size = Vector3(0.18, 0.1, 0.14)
	chunk.material = Game.color_mat(Color(0.4, 0.3, 0.2))
	meshes[3] = chunk
	for i in meshes.size():
		var c := CPUParticles3D.new()
		c.amount = 2
		c.lifetime = 0.5
		c.mesh = meshes[i]
		if i == 0:
			var grad := Gradient.new()
			grad.set_color(0, Color(1.0, 0.85, 0.3, 1.0))
			grad.set_color(1, Color(0.7, 0.1, 0.02, 0.0))
			c.color_ramp = grad
		elif i < 3:
			_smoke_fade(c)
		holder.add_child(c)
		c.position = Vector3(-0.3 + 0.2 * i, 0, 0)
		c.scale = Vector3.ONE * 0.05
	BlastFx.warm(holder)
	var d := scorch_at(holder.global_position, 0.2)
	get_tree().create_timer(0.3).timeout.connect(func(): if is_instance_valid(d): d.queue_free())

## Stín vrhá jen pár ohňů nejblíž kameře (ostatní svítí bez stínu; daleké stíny stejně mizí).
func _fire_shadows() -> void:
	var cam := get_viewport().get_camera_3d()
	var budget: int = FIRE_SHADOWS[clampi(Game.shadows, 0, 2)]
	var order := []
	for f in fires.values():
		if is_instance_valid(f["light"]):
			order.append([(f["pos"] as Vector3).distance_squared_to(cam.global_position) if cam else 0.0, f["light"]])
	order.sort_custom(func(x, y): return x[0] < y[0])
	for i in order.size():
		var l: OmniLight3D = order[i][1]
		var on := i < budget
		if l.shadow_enabled != on:
			l.shadow_enabled = on
			if on:
				Game.shadow_light(l)

## Mřížka rozbitelných kusů (8 m): výbuch, oheň a jeho šíření hledají jen kusy kolem sebe.
## Staví se znovu, když se změní počet kusů, a nejpozději po 5 s (spadlé střechy se hýbou).
const BK_CELL := 8.0
var _bk_grid := {}
var _bk_n := -1
var _bk_at := 0
func breakables_near(p: Vector3, r: float) -> PackedInt32Array:
	var arr: Array = map.get("breakables", [])
	if _oldfx():
		var all := PackedInt32Array()
		all.resize(arr.size())
		for i in arr.size(): all[i] = i
		return all
	var now := Time.get_ticks_msec()
	if _bk_n != arr.size() or now - _bk_at > 5000:
		_bk_n = arr.size()
		_bk_at = now
		_bk_grid.clear()
		for i in arr.size():
			var b = arr[i]
			if not is_instance_valid(b):
				continue
			if not (b as Node3D).is_inside_tree():
				_bk_n = -1      # (map still being built - positions not valid yet, build again next time)
				continue
			var bp: Vector3 = (b as Node3D).global_position
			var k := Vector2i(floori(bp.x / BK_CELL), floori(bp.z / BK_CELL))
			if not _bk_grid.has(k):
				_bk_grid[k] = []      # (Array, ne PackedInt32Array: to je hodnota a append by šel do kopie)
			(_bk_grid[k] as Array).append(i)
	var out := PackedInt32Array()
	var x0 := floori((p.x - r) / BK_CELL)
	var x1 := floori((p.x + r) / BK_CELL)
	var z0 := floori((p.z - r) / BK_CELL)
	var z1 := floori((p.z + r) / BK_CELL)
	for x in range(x0, x1 + 1):
		for z in range(z0, z1 + 1):
			var c = _bk_grid.get(Vector2i(x, z))
			if c != null:
				out.append_array(PackedInt32Array(c))
	return out

## Soot on the ground at @a p (a Decal: it lies on whatever floor is there, fades on walls, ragged edge).
func scorch_at(p: Vector3, size: float) -> Decal:
	if _soot_tex == null:
		_soot_tex = _make_soot()
	var d := Decal.new()
	var r := 1.05 * size
	d.size = Vector3(r * 2.0, 0.6, r * 2.0)
	d.texture_albedo = _soot_tex
	d.modulate = Color(0.08, 0.07, 0.06, 0.9)
	d.albedo_mix = 1.0
	d.normal_fade = 0.45           # walls and door frames get next to nothing
	d.upper_fade = 0.1
	d.lower_fade = 0.1
	d.cull_mask = 1                # the map only - not the soldiers, the guns in hand, the aliens' bodies
	d.distance_fade_enabled = true
	d.distance_fade_begin = 45.0
	d.distance_fade_length = 10.0
	d.name = "Scorch"
	add_child(d)
	d.global_position = p + Vector3(0, 0.05, 0)
	d.rotation.y = randf() * TAU
	return d

static func _make_soot() -> ImageTexture:
	var n := FastNoiseLite.new()
	n.seed = 1990
	n.frequency = 0.045
	n.fractal_octaves = 4
	var S := 128
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	for y in S:
		for x in S:
			var u := (x + 0.5) / S * 2.0 - 1.0
			var v := (y + 0.5) / S * 2.0 - 1.0
			var r := sqrt(u * u + v * v)
			var nz := n.get_noise_2d(x, y) * 0.5 + 0.5          # 0..1
			# ragged rim: the noise eats into the edge; darker in the middle, ash streaks
			var edge := 1.0 - smoothstep(0.45 + nz * 0.35, 0.95, r + (0.5 - nz) * 0.25)
			var a := clampf(edge * (0.7 + 0.5 * nz) * (1.0 - 0.25 * r), 0.0, 1.0)
			var g := 0.25 + 0.35 * nz
			img.set_pixel(x, y, Color(g, g * 0.92, g * 0.85, a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

## Every machine: the flames flicker. The host: burns, spreads, ends.
func _fires_tick(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_fires_tick(delta)
	PerfLog.took("mise._fires_tick", _pt)

func _pl_fires_tick(delta: float) -> void:
	_smoke_tick()
	if not _oldfx() and not fires.is_empty():
		_fire_shadow_t -= delta
		if _fire_shadow_t <= 0.0:
			_fire_shadow_t = 0.5
			_fire_shadows()
	var wn := wind_now()
	for f in fires.values():
		var l: OmniLight3D = f["light"]
		if is_instance_valid(l):
			l.light_energy = 2.0 + randf() * 1.4
		if is_instance_valid(f["flames"]):
			(f["flames"] as CPUParticles3D).gravity = Vector3(0, 2.5, 0) + wn * 0.9
			(f["smoke"] as CPUParticles3D).gravity = Vector3(0, 0.6, 0) + wn * 0.5
	if not multiplayer.is_server() or fires.is_empty():
		return
	_fire_t -= delta
	if _fire_t > 0.0:
		return
	_fire_t = 0.5
	for id in fires.keys():
		var f: Dictionary = fires[id]
		var p: Vector3 = f["pos"]
		var r: float = 1.4 * float(f["size"])
		for pl in players():
			if not pl.dead and pl.global_position.distance_to(p) < r:
				pl.hurt.rpc_id(pl.get_multiplayer_authority(), 4.0, p, false, "heat")
		for a in aliens():
			if not a.dead and a.race != "ohnivec" and a.global_position.distance_to(p) < r:
				hit_kind = "fire"
				a.damage(5.0, p, null)
				hit_kind = ""
		# wood and crates nearby char and give way; the fire creeps onto them
		# (0.72.5 výkon) dřív každý oheň každých 0,5 s procházel všechny rozbitelné kusy mapy
		# (ve městě tisíce, 15-30 ms na snímek při pár ohních); hořlavé kusy v dosahu se teď
		# najdou jednou, když oheň vzplane, a dál se prochází jen ty.
		var arr: Array = map.get("breakables", [])
		if not f.has("near"):
			f["near"] = _fire_near(p, arr)
		for i in f["near"]:
			var b = arr[i] if i < arr.size() else null
			if not is_instance_valid(b) or b.get_meta("broken", false):
				continue
			var kind := String(b.get_meta("break_kind", ""))
			var bp: Vector3 = (b as Node3D).global_position
			var d := Vector2(bp.x - p.x, bp.z - p.z).length()
			if d < 2.6:
				hit_breakable(i, 3.5, "fire")       # (it burned through a wall in seconds - slower now)
			if kind != "glass" and d < 4.8 and d > 1.5 and randf() < 0.05 * _downwind(p, bp):
				ignite(Vector3(bp.x, p.y, bp.z), clampf(float(f["size"]) * randf_range(0.8, 1.1), 0.7, 1.4))
		if t > float(f["until"]):
			_fire_off.rpc(id)

## Indexy hořlavých kusů (dřevo, bedny, sklo) do 4,8 m od ohně - jednou za život ohně.
func _fire_near(p: Vector3, arr: Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in breakables_near(p, 4.8):
		var b = arr[i]
		if not is_instance_valid(b):
			continue
		if not String(b.get_meta("break_kind", "")) in ["wood", "crate", "glass"]:
			continue
		var bp: Vector3 = (b as Node3D).global_position
		if Vector2(bp.x - p.x, bp.z - p.z).length() < 4.8:
			out.append(i)
	return out

## (2026-11-17) The wind of the mission (WeatherFx: one direction from the seed, the weather gives the
## strength): it carries the smoke, bends the flames and spreads a fire downwind.
func wind_now() -> Vector3:
	return wx.wind if wx else Vector3.ZERO

const SMOKE_DRIFT := 0.22          # m/s of drift per unit of wind
## Where a smoke cloud is now: grenade smoke drifts off with the wind (a fire's column leans away).
func smoke_at(sm: Dictionary) -> Vector3:
	var age: float = clampf(t - float(sm.get("born", t)), 0.0, 30.0)
	if sm.get("plume", false):
		return sm["pos"] + wind_now() * 1.4
	return sm["pos"] + wind_now() * SMOKE_DRIFT * age

## Every machine: the smoke's emitters drift as the clouds do.
func _smoke_tick() -> void:
	for sm in smokes:
		var n = sm.get("node")
		if n != null and is_instance_valid(n) and float(sm["until"]) > t - 8.0:
			(n as Node3D).global_position = smoke_at(sm) + Vector3(0, 1.2, 0)
			(n as CPUParticles3D).gravity = Vector3(0, 0.05, 0) + wind_now() * 0.12

## A fire creeps downwind more readily than against it (×0.3 .. ×2.2 in a gale).
func _downwind(from: Vector3, to: Vector3) -> float:
	var w := wind_now()
	var d := Vector3(to.x - from.x, 0, to.z - from.z)
	if w.length() < 0.05 or d.length() < 0.01:
		return 1.0
	return clampf(1.0 + 0.9 * d.normalized().dot(w.normalized()) * minf(w.length(), 1.4), 0.3, 2.2)

## True when a line of sight crosses a smoke cloud.
func smoke_blocks(a: Vector3, b: Vector3) -> bool:
	for sm in smokes:
		if sm["until"] < t:
			continue
		var c: Vector3 = smoke_at(sm) + Vector3(0, 1.2, 0)
		var ab := b - a
		var k := clampf((c - a).dot(ab) / max(ab.length_squared(), 0.001), 0.0, 1.0)
		if (a + ab * k).distance_to(c) < SMOKE_R:
			return true
	return false

var mines := []      # [{node, pos, by, armed_at, led, dir, a, b}]
## (0.80 Ari: miny nahradit tím, co v roce 1990 opravdu bylo) MC-18, směrová mina typu Claymore:
## postaví se čelem tam, kam voják kouká, nástražný drát vede napříč 1,6 m před ní (2,8 m dlouhý,
## u země). Kdo přes něj přejde - vetřelec, voják, civilista - ji odpálí; co se vznáší (Levit,
## Diskoll...), přeletí drát bez dotyku. Výbuch letí dopředu v klínu (střepiny, i do výšky, takže
## zasáhnou i vznášející se), za a vedle miny jen blízko. Kdo neví, kde drát je, nevidí ho.
const CLAY_WIRE := 1.6       # drát před minou (m)
const CLAY_HALF := 1.4       # půlka délky drátu
const CLAY_R := 16.0         # dosah střepin vpředu
const CLAY_CONE := 0.79      # cos(~38°) plný účinek, do cos(60°) slábne
const CLAY_BACK := 3.0       # zpět a do stran jen tlaková vlna
func add_mine(p: Vector3, by: String, face := Vector3.ZERO) -> void:
	var m := Game.model("mine")
	add_child(m)
	var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.5, 0), p + Vector3(0, -3, 0), 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	m.global_position = hit.position if hit else p
	var dir := Vector3(face.x, 0, face.z)
	if dir.length() < 0.01:
		dir = Vector3(0, 0, -1)
	dir = dir.normalized()
	m.rotation.y = atan2(-dir.x, -dir.z)
	var led := OmniLight3D.new()
	led.light_color = Color(1, 0.1, 0.05)
	led.light_energy = 0.3
	led.omni_range = 0.6
	m.add_child(led)
	led.position.y = 0.16
	var side := Vector3(-dir.z, 0, dir.x)
	var mid: Vector3 = m.global_position + dir * CLAY_WIRE
	# (2026-11-27) parts on the setter's Claymore (Game.MOD_FITS["mine"])
	var setter: Node = actors.get_node_or_null(by)
	var sm: Dictionary = setter.merc if setter != null and setter.get("merc") is Dictionary else {}
	var half: float = CLAY_HALF * Game.part_mult("mine", "wire", sm)
	var a: Vector3 = mid - side * half
	var b: Vector3 = mid + side * half
	# the wire itself: a dark thread 12 cm above the ground, from the mine out to the two pegs
	var wire_mat := Game.color_mat(Color(0.05, 0.05, 0.04))
	for seg in [[m.global_position + Vector3(0, 0.15, 0), a], [a, b]]:
		var w := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var from: Vector3 = seg[0] if seg[0] != a else a + Vector3(0, 0.12, 0)
		var to: Vector3 = seg[1] + Vector3(0, 0.12, 0)
		bm.size = Vector3(0.004, 0.004, from.distance_to(to))
		w.mesh = bm
		w.material_override = wire_mat
		w.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.add_child(w)
		w.global_position = (from + to) / 2.0
		if from.distance_to(to) > 0.01:
			w.look_at_from_position(w.global_position, to, Vector3.UP if absf((to - from).normalized().y) < 0.95 else Vector3.RIGHT)
		for peg in ([a, b] if seg[0] == a else []):
			var pg := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.008; cm.bottom_radius = 0.004; cm.height = 0.2
			pg.mesh = cm
			pg.material_override = wire_mat
			m.add_child(pg)
			pg.global_position = peg + Vector3(0, 0.08, 0)
	mines.append({"node": m, "pos": m.global_position, "by": by, "armed_at": t + 2.0, "led": led, "dir": dir, "a": a, "b": b})

func _on_wire(mn: Dictionary, pos: Vector3, r: float) -> bool:
	var a: Vector3 = mn["a"]; var b: Vector3 = mn["b"]
	if absf(pos.y - a.y) > 1.2:
		return false
	var p2 := Vector2(pos.x, pos.z); var a2 := Vector2(a.x, a.z); var b2 := Vector2(b.x, b.z)
	var ab := b2 - a2
	var k := clampf((p2 - a2).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return (a2 + ab * k).distance_to(p2) < r

func _mines_tick() -> void:
	var _pt := PerfLog.t0()
	_pl_mines_tick()
	PerfLog.took("mise._mines_tick", _pt)

func _pl_mines_tick() -> void:
	for mn in mines.duplicate():
		if not is_instance_valid(mn["node"]):
			mines.erase(mn)
			continue
		mn["led"].visible = fmod(t, 1.0) < 0.15 and t > mn["armed_at"]
		if not multiplayer.is_server() or t < mn["armed_at"]:
			continue
		# a foot (or a claw) catches the wire; what floats over it passes, and it does not ask whose foot it is
		var hit := false
		for a in aliens():
			if not a.dead and not a.R.has("hover") and not a.airborne and not a.flying \
					and _on_wire(mn, a.global_position, 0.25 + float(a.R.get("r", 0.4)) * 0.5):
				hit = true
				break
		if not hit:
			for pl in players() + civilians():
				if not pl.dead and _on_wire(mn, pl.global_position, 0.3):
					hit = true
					break
		if hit:
			_mine_gone.rpc(mines.find(mn))
			claymore_blast(mn["pos"], mn["dir"], mn["by"])

## Host: the MC-18 goes off - a wedge of steel balls forward, a short blast round it.
func claymore_blast(p: Vector3, dir: Vector3, by: String) -> void:
	var c := p + Vector3(0, 0.15, 0)
	_boom.rpc(c, false)
	noise(c, 40.0)
	blast_shock(c, 8.0)
	blast_breakables(c, CLAY_BACK, 90.0)
	blast_breakables(c + dir * 4.0, 3.0, 70.0)
	if randf() < (0.4 if _flammable_near(c, 3.0) else 0.08):
		ignite(c)
	var shooter: Node = actors.get_node_or_null(by)
	var space := get_world_3d().direct_space_state
	# (2026-11-27) Wolframové kuličky on the setter's Claymore: harder and further
	var sm: Dictionary = shooter.merc if shooter != null and shooter.get("merc") is Dictionary else {}
	var kd: float = Game.part_mult("mine", "dmg", sm)
	var rr: float = CLAY_R * Game.part_mult("mine", "reach", sm)
	var hurt := func(at: Vector3) -> float:
		var to: Vector3 = at - c
		var d := to.length()
		var dmg := 0.0
		if d < CLAY_BACK:
			dmg = 70.0 * (1.0 - d / CLAY_BACK)
		var flat := Vector3(to.x, 0, to.z)
		if d < rr and flat.length() > 0.05:
			var cs: float = flat.normalized().dot(dir)
			if cs > 0.5 and absf(to.y) < 1.0 + d * 0.25:
				var cone := clampf((cs - 0.5) / (CLAY_CONE - 0.5), 0.0, 1.0)
				# (the steel fans out upward too: a bump in the ground does not stop it all - two rays)
				var o := c + Vector3(0, 0.2, 0)
				if space.intersect_ray(PhysicsRayQueryParameters3D.create(o, at, Game.WORLD)).is_empty() \
						or space.intersect_ray(PhysicsRayQueryParameters3D.create(o, at + Vector3(0, 0.6, 0), Game.WORLD)).is_empty():
					dmg = maxf(dmg, (150.0 * (1.0 - d / rr) + 25.0) * cone * kd)
		return dmg
	for a in aliens():
		if a.dead:
			continue
		var dm: float = hurt.call(a.global_position + Vector3(0, 0.8, 0))
		if dm > 0.0:
			hit_kind = "explosion"
			a.damage(dm, c, shooter)
			hit_kind = ""
	for pl in players():
		if pl.dead:
			continue
		var dm2: float = hurt.call(pl.global_position + Vector3(0, 0.8, 0))
		if dm2 > 0.0:
			pl.hurt.rpc_id(pl.get_multiplayer_authority(), dm2 * 0.6, c, false, "blast")

# ---- (0.80) ST-01, strážní věž (scripts/sentry.gd) ----------------------------------------
const SentryScript := preload("res://scripts/sentry.gd")
var _sentry_n := 0
## Host: a player has set a turret down; research decides what it carries.
@rpc("any_peer", "call_local", "reliable")
func req_sentry(pos: Vector3, face: Vector3, by: String, rounds: int, was: String) -> void:
	if not multiplayer.is_server():
		return
	var k := "rifle"
	if Game.has_research("vez_plazma"):
		k = "plasma"
	elif Game.has_research("vez_laser"):
		k = "laser"
	if was != k:
		rounds = -1          # (a turret folded up before the new barrel came: it starts afresh)
	_sentry_n += 1
	_sentry_add.rpc("Sentry_%d" % _sentry_n, pos, face, k, by, rounds)

@rpc("authority", "call_local", "reliable")
func _sentry_add(nm: String, pos: Vector3, face: Vector3, k: String, by: String, rounds: int) -> void:
	if has_node(nm):
		return
	var s := SentryScript.new()
	s.name = nm
	add_child(s)
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3(0, 0.6, 0), pos + Vector3(0, -3, 0), Game.WORLD)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	s.global_position = hit.position if hit else pos
	s.setup(self, k, by, face, rounds)
	Game.play_at(self, "clink", s.global_position + Vector3(0, 0.4, 0), -6)

func sentries() -> Array:
	return get_tree().get_nodes_in_group("sentry").filter(func(n): return is_instance_valid(n) and not n.is_queued_for_deletion() and not n._gone)

## Host, at the end: {peer: n} turrets standing (not destroyed) that the team takes home - only
## when the mission was won. The owner is the player who set it down ("P<peer>").
func sentries_home(success: bool) -> Dictionary:
	var out := {}
	if not success:
		return out
	for s in sentries():
		var nm := String(s.owner_name)
		if nm.begins_with("P") and nm.substr(1).is_valid_int():
			var peer := int(nm.substr(1))
			out[peer] = int(out.get(peer, 0)) + 1
	return out

func sentry_near(pos: Vector3) -> Node:
	for s in sentries():
		if (s as Node3D).global_position.distance_to(pos) < 1.6:
			return s
	return null

@rpc("authority", "call_local", "reliable")
func _mine_gone(i: int) -> void:
	if i >= 0 and i < mines.size():
		if is_instance_valid(mines[i]["node"]):
			mines[i]["node"].queue_free()
		mines.remove_at(i)

# ---- items lying on the ground (a weapon dropped in panic...) ---------------------------
var pickups := {}     # pid -> {"node": Node3D, "item": Dictionary}
var _pid := 0

func drop_item(item: Dictionary, pos: Vector3) -> void:
	_pid += 1
	_add_pickup.rpc("%d_%d" % [multiplayer.get_unique_id(), _pid], item, pos)

@rpc("any_peer", "call_local", "reliable")
func _add_pickup(pid: String, item: Dictionary, pos: Vector3) -> void:
	var n: Node3D
	if item["id"] == "fallen_kit":
		n = _fallen_body(item)
	elif ResourceLoader.exists("res://assets/models/%s.glb" % item["id"]):
		# the thing itself, lying on its side; alien guns still glow a little
		n = Game.model(item["id"])
		n.rotation.z = PI / 2
		if Game.ITEMS[item["id"]].get("alien", false):
			var gl := OmniLight3D.new()
			gl.light_color = Color(0.7, 0.4, 1.0)
			gl.light_energy = 0.6
			gl.omni_range = 1.6
			n.add_child(gl)
	elif item["id"] == "a_pack":
		var pk := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.22; sm.height = 0.3; sm.radial_segments = 8; sm.rings = 4
		pk.mesh = sm
		pk.material_override = Game.color_mat(Color(0.18, 0.15, 0.2))
		var clasp := MeshInstance3D.new()
		var cb := BoxMesh.new()
		cb.size = Vector3(0.1, 0.04, 0.06)
		clasp.mesh = cb
		clasp.material_override = Game.color_mat(Color(0.7, 0.4, 1.0), true)
		pk.add_child(clasp)
		clasp.position = Vector3(0, 0.12, 0.12)
		n = pk
	else:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.12, 0.08, 0.55) if Game.ITEMS[item["id"]]["type"] == "weapon" else Vector3(0.18, 0.1, 0.18)
		mi.mesh = bm
		mi.material_override = Game.color_mat(Color(0.12, 0.12, 0.13))
		n = mi
	add_child(n)
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3(0, 0.5, 0), pos + Vector3(0, -3, 0), 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	n.global_position = (hit.position + Vector3(0, 0.05, 0)) if hit else pos
	n.rotation.y = randf() * TAU if item["id"] != "fallen_kit" else float(absi(hash(pid)) % 628) / 100.0
	pickups[pid] = {"node": n, "item": item}

@rpc("any_peer", "call_local", "reliable")
func take_pickup(pid: String) -> void:
	if pickups.has(pid):
		pickups[pid]["node"].queue_free()
		pickups.erase(pid)

## (Ari 2026-11-27, co-op) The host decides who gets a thing lying on the ground: before, every
## machine took it by itself, so two players pressing F at once both had it (and the armory got
## one more after the mission). The one whose request comes first gets it, the others nothing.
@rpc("any_peer", "call_local", "reliable")
func req_pickup(pid: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	id = id if id != 0 else 1
	if not pickups.has(pid):
		return
	var pl: Node = actors.get_node_or_null("P%d" % id)
	if pl == null or pl.dead:
		return
	var item: Dictionary = pickups[pid]["item"]
	take_pickup.rpc(pid)
	pl.got_pickup.rpc_id(id, item)

func nearest_pickup(pos: Vector3) -> Dictionary:
	for pid in pickups:
		if pickups[pid]["node"].global_position.distance_to(pos) < 1.8:
			return {"pid": pid, "item": pickups[pid]["item"]}
	return {}

@rpc("authority", "call_local", "unreliable")
func _ambient(sname: String, pos: Vector3, db: float) -> void:
	Game.play_at(self, sname, pos, db)

func alive_aliens() -> int:
	var n := 0
	for a in aliens():
		if not a.dead and not a.husk:       # (a fallen Nádor does not hold up the mission - but it may get up)
			n += 1
	return n + _drops_pending          # (the ones still coming down the beam count already)

func _judge() -> void:
	var _pt := PerfLog.t0()
	_pl_judge()
	PerfLog.took("mise._judge", _pt)

func _pl_judge() -> void:
	var ps := players()
	if ps.is_empty():
		return
	var standing := 0
	var living := 0
	var at_evac := 0
	var done := objective_done()
	for p in ps:
		if not p.dead:
			living += 1
			if p.wants_evac and (done or p.global_position.distance_to(map["evac"]) < 3.5):
				at_evac += 1
			elif done and p.downed:
				at_evac += 1          # the transport picks up the wounded too
		if not p.dead and (not p.downed or (guard_drone != null and guard_drone.can_rescue(p))):
			standing += 1       # (the drone is about to bring him back)
	if map.has("brain"):
		for a in aliens():
			if a.race == "mozek" and a.dead and not finished:
				_end.rpc(true, "VELKÝ MOZEK JE MRTVÝ. Jejich velín na Marsu utichl - a s ním každá loď, každý Šedivák, každý hlas v hlavě. Je konec.")
				return
	var mt := mtype()
	if mt in ["rescue", "pilot"]:
		var v := vip()
		if v and v.dead and not finished:
			_end.rpc(false, "%s nepřežil. Mise selhala." % vip_name)
			return
	if mt == "convoy" and cargo_hp <= 0.0 and not finished:
		_end.rpc(false, "Vetřelci rozbili náklad konvoje. Mise selhala.")
		return
	if mt == "base" and waves_left <= 0 and alive_aliens() == 0 and standing > 0:
		_end.rpc(true, "Základna ubráněna. Poslední vetřelec leží u plotu.")
		return
	if standing == 0:
		_end.rpc(false, "Celý tým padl." if mt != "base" else "Celý tým padl. Základna je v rukou vetřelců.")
	elif at_evac == living and mt != "base":
		# (0.69, Ari) reinforcements after the job was done take the banner away again (_done_check);
		# who flies off from the ship before they are down still did the job - a worse rating
		# (quality), nothing from the reinforcements comes home (_loot)
		var won := alive_aliens() == 0 or (_done_once and _kill_all())
		var why := "Posádka UFO zneškodněna." if alive_aliens() == 0 else ("Úkol splněn, ale tým odletěl před posilami." if won else "Tým se stáhl z mise.")
		match mt:
			"rescue", "pilot":
				var v2 := vip()
				won = v2 != null and v2.saved
				why = ("%s je v bezpečí na palubě." % vip_name) if won else ("Odlet bez %s. Mise selhala." % vip_name)
			"sabotage":
				won = beacons_left() == 0
				why = "Všechny majáky zničeny." if won else "Majáky dál volají posily. Mise selhala."
			"radar":
				won = radar_on
				why = "Radar stanice znovu běží. Nebe nad oblastí je zase vidět." if won else "Stanice zůstala potmě. Radar v oblasti je slepý."
			"quarantine":
				won = beacons_left() == 0
				why = "Zdroj nákazy shořel. Město zůstane v karanténě, ale už se nešíří." if won else "Zdroj nákazy dál žije. Karanténa nevydrží."
			"bug":
				won = bug_tagged
				why = "Štěnice sedí na trupu. Až loď odletí, radar ji povede až k nim." if won else ("Loď odstartovala bez štěnice. Radar ji ještě chvíli uvidí - je čas na stíhačku." if bug_gone else "Tým se stáhl a štěnice zůstala v batohu.")
			"convoy":
				won = convoy_saved
				why = "Náklad konvoje je na cestě domů." if won else "Tým se stáhl dřív, než přiletěl vrtulník. Náklad zůstal vetřelcům."
			"alienbase":
				won = core_down()
				why = "Řídicí jádro jejich základny je zničené. Bez něj jsou slepí a hluší." if won else "Jádro dál stojí. Základna vetřelců přežila."
			"recovery":
				var nb: int = (Net.mission_params.get("bodies", []) as Array).size()
				won = _spawned and kits_left() == 0
				why = "Výstroj všech padlých je na palubě." if won else ("Tým odletěl s výstrojí %d z %d padlých." % [nb - kits_left(), nb] if kits_left() < nb else "Tým odletěl bez výstroje padlých.")
		_end.rpc(won, why, done)

## Is the job done? Then Enter anywhere ends the mission - the transport comes for everybody.
## Every machine knows it from the host's banner (_show_done), so the client's Enter works too.
var _airlift := false
## (0.57) The mission was given up from the pause menu: who is not at the evac point stays out there.
var _abandoned := false
## Host: co-op players who walked out of it through the menu (their mercs count as lost).
var _deserters := 0
func objective_done() -> bool:
	return done_banner

## Is there solid world between two points (walls, rocks - not bodies)?
func blocked_from(a: Vector3, b: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(a, b, 1)
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()

## Host: a PG-01 went off here. The ground smoulders (X-WEP-010: what it touches may burn),
## and near the UFO it cooks part of what we wanted to take home.
var salvage_burn := 0.0
func plasma_burst(p: Vector3) -> void:
	if not multiplayer.is_server():
		return
	ignite(p, 0.7)
	if map.has("ufo") and (map["ufo"] as Vector3).distance_to(p) < 12.0:
		salvage_burn = minf(0.5, salvage_burn + 0.1)

## Won missions: everything the aliens dropped is picked up on the way out (no carrying needed).
func _loot(success: bool) -> Dictionary:
	var out := {}
	if not success:
		return out
	var r := RandomNumberGenerator.new()
	r.seed = Net.mission_seed + 77
	var early := alive_aliens() > 0      # (flown off before the reinforcements were down)
	for a in aliens():
		if early and _is_reinf(a):
			continue
		# the bodies (and the living) go home on the Kondor for the laboratory
		if a.captured:
			var lr: String = "bijec" if a.race == "drtic" else a.race
			out["live_" + lr] = int(out.get("live_" + lr, 0)) + 1
		elif a.dead and a.race in Campaign.WRECKS:
			# a blown-up machine: only scraps - the Diskolls one load a mission, every Kolos its own
			out["trosky_" + a.race] = int(out.get("trosky_" + a.race, 0)) + 1 if a.race == "kolos" else 1
		elif a.dead and not a.seared:
			var cr: String = "bijec" if a.race == "drtic" else a.race     # (the Drtič is a Bijec on the table)
			out["corpse_" + cr] = int(out.get("corpse_" + cr, 0)) + 1
	# (2026-11-27) the alien guns still lying out there: the team takes most of them on the way out
	# (the ones a soldier carries to the transport count all, see gear_lost / gear_found). Before:
	# 60 % for every dead alien, so a gun carried home counted twice and one lying there anyway.
	var pk := pickups.keys()
	pk.sort()
	for pid in pk:
		var w := String((pickups[pid]["item"] as Dictionary).get("id", ""))
		if Game.ITEMS.has(w) and Game.ITEMS[w].get("alien", false) and r.randf() < 0.6:
			out[w] = int(out.get(w, 0)) + 1
	var mt: String = Net.mission_params.get("type", "")
	var mk: Array = {"crash": [25, 50], "landed": [50, 100], "abduction": [30, 60], "terror": [10, 25], "rescue": [10, 30], "pilot": [5, 15], "bug": [0, 0], "quarantine": [10, 25], "radar": [30, 60], "sabotage": [30, 60], "base": [40, 80], "convoy": [40, 80]}.get(mt, [0, 0])
	var al: Array = {"crash": [6, 14], "landed": [10, 20], "abduction": [6, 12], "terror": [0, 3], "rescue": [2, 6], "pilot": [1, 4], "bug": [0, 3], "quarantine": [0, 3], "radar": [6, 12], "sabotage": [6, 12], "base": [8, 16], "convoy": [8, 16]}.get(mt, [0, 0])
	out["moskovium"] = int(r.randi_range(mk[0], mk[1]) * (1.0 - salvage_burn))
	out["slitiny"] = int(r.randi_range(al[0], al[1]) * (1.0 - salvage_burn))
	if mt == "convoy":
		# what the convoy carried and the aliens did not break open
		var keep := clampf(cargo_hp / CARGO_HP, 0.2, 1.0)
		out["moskovium"] = int(out["moskovium"] * keep)
		out["slitiny"] = int(out["slitiny"] * keep)
	if mt == "bug" and bug_tagged:
		out["bug_tag"] = 1          # (Campaign.mission_done: the radar follows it home)
	# a ship we shot down: the wreck goes to the hangar for the technicians
	if mt == "crash" and String(Net.mission_params.get("ufo", "")) != "":
		out["vrak_" + String(Net.mission_params["ufo"])] = 1
	return out

@rpc("authority", "call_local", "reliable")
func _end(success: bool, why: String, airlift := false, abandoned := false) -> void:
	if finished:
		return
	_airlift = airlift
	_abandoned = abandoned
	finished = true
	if Game.autotest() != "":
		print("[END] success=%s why=%s" % [success, why])
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var me := local_player()
	var fate := "zdráv"
	var xp_text := ""
	var q := quality(success)
	var campaign := Net.mission_params.has("cid")
	var my_pay := 0
	var my_xp := 0
	if me and not campaign:
		# a quick mission: a try-out, nothing is kept (pay, experience, wounds, death)
		fate = "rychlá mise - nic se nepočítá, tvůj voják z kampaně zůstal doma beze změny"
	elif me:
		Game.on_mission = ""        # (0.57) he came to the end of it (saved with him below)
		Game.merc["missions"] = int(Game.merc.get("missions", 0)) + 1
		Game.merc["kills"] = int(Game.merc.get("kills", 0)) + me.kills
		# (2026-11-22) a captive counts for the soldier who stunned it once it is on the way to the
		# cell: the mission is won (a failure leaves the captives behind). The host credits the stun
		# (alien._credit_capture), so in co-op it is the right player's number.
		if success:
			Game.merc["captures"] = int(Game.merc.get("captures", 0)) + me.captures
		# (0.70) the pay: one pot for the whole team (pay, kills, captures, revives, civilians saved,
		# the packs found), split evenly - see team_pot
		var pot := team_pot(success, q, me if _walked_out else null)
		var pay: int = int(pot["share"])
		my_pay = pay
		my_pot = pot
		var purse := int(Game.merc.get("money", 0)) + pay
		if pay > 0:
			xp_text += "\nTvůj žold: +%d kr (máš %d kr)" % [pay, purse]
			if int(pot["n"]) > 1:
				xp_text += "\n" + pot_text(pot)
		var aboard: bool = _airlift or me.global_position.distance_to(map["evac"]) < 3.5
		if left_behind(me) and not me.dead and not me.downed:
			# (0.57) the mission given up from the menu: nobody comes for him
			purse = maxi(0, purse - 250)
			fate = "NEZVĚSTNÝ - mise opuštěna a on nestál u místa výsadku; zůstal na místě (odškodné rodině -250 kr; úspory převzal nový voják)"
			Game.merc = Game.lost_merc()
		elif left_behind(me):
			# the family is paid off: less when the body came home with the team
			var cost := 80 if aboard else 250
			purse = maxi(0, purse - cost)
			fate = "PADL - voják je mrtvý (%s, odškodné rodině -%d kr; úspory převzal nový voják)" % ["tělo jste přivezli domů" if aboard else "tělo zůstalo na místě", cost]
			Game.merc = Game.lost_merc()      # the same slot gets a fresh recruit
		else:
			# experience: only the living learn
			var xp: int = 40 + (120 if success else 0) + me.kills * 25 + me.captures * 60 + me.revives * 30
			var gained: Array = Game.add_xp(xp)
			my_xp = xp
			xp_text = "\nZkušenosti +%d  (%s)" % [xp, Game.rank_name(Game.merc)]
			for g in gained:
				xp_text += "\n" + g
			if me.wounded or me.downed or me.hp < me.max_hp - 0.5:
				fate = "zraněn"
				# campaign missions: off to the sick bay for some days of game time; pulled out
				# half-dead (carried aboard on the floor) means a long stay
				if Net.mission_params.has("cid"):
					var lost_hp: float = me.max_hp * 0.8 if me.downed else me.max_hp - me.hp
					var days := Game.wound(Game.merc, lost_hp, str(Net.mission_params["cid"]), float(Net.mission_params.get("day", 0.0)))
					if me.downed:
						Game.merc["heal_days"] = float(Game.merc.get("heal_days", 0.0)) + 3.0
						days += 3.0
					if days > 0.0:
						fate = "zraněn - na marodce %d %s herního času (mezitím můžeš hrát za jiného vojáka)" % [int(days), "den" if days < 2 else ("dny" if days < 5 else "dní")]
			if me.infected and Net.mission_params.has("cid"):
				# the seed came home inside him: only the sick bay (or what the Líhavec autopsy taught us) gets it out
				var bay := bool(Net.mission_params.get("osetrovna", false))
				if bay or Game.has_research("pitva_lihnoun"):
					var op := 3.0 if bay else 6.0
					if float(Game.merc.get("heal_days", 0.0)) <= 0.0:
						Game.merc["heal_cid"] = str(Net.mission_params["cid"])
						Game.merc["heal_seen"] = float(Net.mission_params.get("day", 0.0))
					Game.merc["heal_days"] = float(Game.merc.get("heal_days", 0.0)) + op
					Game.merc["injury"] = maxf(float(Game.merc.get("injury", 0.0)), me.max_hp * 0.5)
					var dd := int(ceilf(float(Game.merc["heal_days"])))
					fate = "zárodek vyříznut%s - na marodce %d %s herního času" % [" na ošetřovně" if bay else "", dd, "den" if dd < 2 else ("dny" if dd < 5 else "dní")]
				else:
					purse = maxi(0, purse - 250)
					fate = "PADL - zárodek se v něm vylíhl cestou domů (odškodné rodině -250 kr; úspory převzal nový voják)"
					Game.merc = Game.lost_merc()
		Game.merc["money"] = purse
		Game.save_merc()
		# the campaign record lives with the host
		if multiplayer.is_server() and Campaign.active:
			Campaign.keep_merc(Game.merc)
		else:
			Net.update_merc()
	var lines := []
	for p in players():
		lines.append("%s - zabití %d, zajato %d - %s" % [p.display_name, p.kills, p.captures, "mrtev" if p.dead else ("v bezvědomí" if p.downed else ("zraněn" if p.wounded else "v pořádku"))])
	var civ_saved := 0
	var civ_dead := 0
	var civ_sick := 0
	for c in civilians():
		if c.saved:
			civ_saved += 1
		elif c.carrier:
			civ_sick += 1          # (Karanténa) lost before the team came - not counted as our dead
		elif c.dead:
			civ_dead += 1
	if civs_total > 0:
		lines.append("Civilisté: zachráněno %d, mrtvých %d, ztraceno ve tmě %d" % [civ_saved, civ_dead, civs_total - civ_saved - civ_dead - civ_sick] + ((", nakažených %d" % civ_sick) if civ_sick > 0 else ""))
	var camp := ""
	if not Net.mission_params.is_empty() and multiplayer.is_server() and Campaign.active:
		var tk := 0
		var tc := 0
		var lost := 0
		for p in players():
			tk += p.kills
			tc += p.captures
			if left_behind(p):
				lost += 1
		lost += _deserters
		if not officer_killers.is_empty():
			Campaign.mark_nemesis(officer_killers)
		# (2026-11-27) the host's own man: what he holds this very moment (the others report twice a second)
		var hp1: Node = actors.get_node_or_null("P1")
		if hp1 != null and hp1.is_multiplayer_authority() and not hp1.dead and kits.has(1):
			kits_now[1] = hp1._kit_ids()
		var gl := gear_lost(success)
		Campaign.add_fallen(fallen_list())       # (0.70: the wall of the fallen; before mission_done saves)
		for p in players():
			if left_behind(p) and p.get("merc") is Dictionary:
				Campaign.merc_gone(p.merc)       # (0.7x: his record is never handed out again)
		Campaign.learn_styles(AD.style_out(self), lost, players().size())     # (0.64: before mission_done saves)
		var kb := {}       # (0.7x: the end-of-campaign screen counts the dead aliens by race)
		for a in aliens():
			if a.dead and not a.captured:
				kb[a.race] = int(kb.get(a.race, 0)) + 1
		Campaign.count_kills(kb)
		var wiped: bool = lost >= players().size() + _deserters and not _abandoned
		# (2026-11-27) found out there and carried home: alien guns are loot, our own things the armory
		var lt := _loot(success)
		var to_armory := {}
		for it in gear_found:
			if Game.ITEMS[it].get("alien", false):
				lt[it] = int(lt.get(it, 0)) + int(gear_found[it])
			else:
				to_armory[it] = int(gear_found[it])
		camp = Campaign.mission_done(int(Net.mission_params.get("id", -1)), success, tk, tc, lost, civ_saved, civ_dead, crew_names, lt, wiped, kits, q, gl, kits_locker, _fallen_site(not success, gl, success))  # (2026-11-30: any failed mission with fallen men, not only a wiped team)
		camp += Campaign.gear_brought(to_armory)
		# what came out of their own lockers: each one crosses it off his own list
		for peer in gl:
			var ll := Campaign.locker_part(kits.get(peer, []), gl[peer], kits_locker.get(peer, {}))
			var pl2: Node = actors.get_node_or_null("P%d" % peer)
			if pl2 and not ll.is_empty():
				pl2.locker_lost.rpc_id(peer, ll)
		# (2026-11-26) the host's own fallen soldier's kit came home on a recovery mission
		var rt := Game.claim_returns(Campaign.data)
		if rt != "":
			Campaign.keep_merc(Game.merc)
			Net.update_merc()
			camp += "\n" + rt
		Net.last_result = camp
	if campaign:
		lines.append("Hodnocení mise: %s (odměny ×%.2f)" % [quality_name(q), q])
	# 0.66: a mission won and he flies home - the look into the transport with his own numbers
	if success and me and not left_behind(me) and not home() and not local() and (Game.autotest() == "" or Game.autotest() == "transport" or Game.autotest().begins_with("coopevac")):
		_show_transport(me, campaign, q, my_pay, my_xp, fate, camp, civ_saved, civ_dead)
		return
	# 0.72 (návrh A): the result screen gets the numbers apart, not only one long text
	var team := []
	var tk2 := 0
	var tc2 := 0
	for p in players():
		tk2 += p.kills
		tc2 += p.captures
		team.append([String(p.display_name), p.kills, p.captures, "mrtev" if p.dead else ("v bezvědomí" if p.downed else ("zraněn" if p.wounded else "v pořádku"))])
	var info := {"why": why, "team": team, "kills": tk2, "caps": tc2, "fate": fate, "more": xp_text.strip_edges(), "camp": camp,
		"civ": [civ_saved, civ_dead] if civs_total > 0 else [], "quality": quality_name(q) if campaign else ""}
	hud.show_result(("MISE SPLNĚNA" if success else ("ZÁKLADNA PADLA" if mtype() == "base" and campaign else "MISE NEÚSPĚŠNÁ")), why + "\n\n" + "\n".join(lines) + "\n\nTvůj voják: " + fate + xp_text + ("\n\n" + camp if camp != "" else ""), info)
	if Game.autotest() != "": print("[END] result shown, leaving in a moment")
	get_tree().create_timer(8.0 if Game.autotest() != "campaign" else 2.0).timeout.connect(func(): _leave(""))

## 0.66 Facelift I: the team in the transport on the way home (see transport.gd). Everyone who flies
## home is there in his own look (a copy of his body); under it only this player's numbers.
const TransportScene := preload("res://scripts/transport.gd")
var transport: CanvasLayer
func _show_transport(me: Node, campaign: bool, q: float, pay: int, xp: int, fate: String, camp: String, civ_saved: int, civ_dead: int) -> void:
	Game.play_music("debriefing", false)
	Game.play_ui(hud, "mission_complete", -2)
	hud.visible = false
	var team := []
	var hurt := 0
	for p in players():
		if left_behind(p):
			continue
		var st := "down" if p.downed else ("hurt" if p.wounded or p.hp < p.max_hp * 0.6 else "ok")
		if p.downed or p.wounded or p.hp < p.max_hp - 0.5:
			hurt += 1
		team.append({"model": _body_copy(p), "state": st, "me": p == me})
	var loot := _loot(true)
	var bodies := 0
	var live := 0
	var guns := 0
	for k in loot:
		if String(k).begins_with("corpse_") or String(k).begins_with("trosky_"):
			bodies += int(loot[k])
		elif String(k).begins_with("live_"):
			live += int(loot[k])
		elif Campaign.RACE_WEAPON.values().has(k) or Game.ITEMS.get(k, {}).get("alien", false):
			guns += int(loot[k])
	var stats := [["Zabití", str(me.kills)], ["Zajatí živí", str(me.captures)],
		["Oživil jsi", str(me.revives)], ["Zranění v týmu", "%d z %d" % [hurt, players().size()]],
		["Hromádka týmu", ("%d kr / %d" % [int(my_pot.get("total", 0)), int(my_pot.get("n", 1))]) if campaign else "-"], ["Tvůj díl", ("+%d kr" % pay) if campaign else "-"],
		["Zkušenosti", ("+%d" % xp) if campaign and xp > 0 else "-"], ["Hodnocení", quality_name(q) if campaign else "-"],
		["Kořist: těla", str(bodies)], ["zajatci", str(live)], ["zbraně", str(guns)], ["moskovium", str(int(loot.get("moskovium", 0)))]]
	if civs_total > 0:
		stats.append_array([["Civilisté zachránění", str(civ_saved)], ["mrtví", str(civ_dead)]])
	var report := "Tvůj voják: " + fate + (("\n" + pot_text(my_pot)) if campaign and not my_pot.is_empty() else "") + ("\n\n" + camp if camp != "" else "")
	var heli := String(Net.mission_params.get("transport", "kondor")) == "heli"
	transport = TransportScene.new()
	add_child(transport)
	transport.setup(team, "CESTA DOMŮ - " + String(Net.mission_params.get("type_name", "mise")).to_upper(), stats, report, heli)
	transport.closed.connect(func(): _leave(""))
	if Game.autotest() != "":
		print("[END] transport shown, %d aboard" % team.size())

## A soldier's body as it is now (look, camouflage, armour), without the gun: built new from the
## model like player._build_body, then every part shown or hidden as on him.
func _body_copy(p: Node) -> Node3D:
	var src: Node3D = p.get("merc_model")
	var c: Node3D = Game.model("merc")
	if c == null:
		return null
	c.scale = Vector3(-1, 1, 1)
	var ix: int = abs(int(p.get_multiplayer_authority())) % 4 if int(p.get_multiplayer_authority()) != 1 else 0
	for mi in c.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var sm: Material = mi.mesh.surface_get_material(i)
			if sm and sm.resource_name == "Uniform" and Game.camo == "":
				mi.set_surface_override_material(i, Game.color_mat(p.TEAM_COLORS[ix]))
			elif sm and sm.resource_name == "Patch":
				mi.set_surface_override_material(i, Game.color_mat(p.PATCH_COLORS[ix]))
	Game.apply_look(c, p.merc.get("look", {}) if p.get("merc") is Dictionary else {})
	if src:
		var shown := {}
		for mi in src.find_children("*", "MeshInstance3D", true, false):
			shown[String(mi.name)] = mi.visible
		for mi in c.find_children("*", "MeshInstance3D", true, false):
			if shown.has(String(mi.name)):
				mi.visible = shown[String(mi.name)]
	# (0.70) as dirty and bloody as he came out of it
	var ud: Node = p.get_node_or_null("UniformDirt")
	if ud:
		preload("res://scripts/uniform_dirt.gd").copy_onto(c, ud.state())
	var ap: Node = c.find_child("AnimationPlayer", true, false)
	if ap:
		ap.get_parent().remove_child(ap)
		ap.free()
	return c

## How well it went (the same on every machine: it is counted from what everybody sees):
## success, civilians saved or lost, mercenaries lost, aliens taken alive. Scales all rewards.
func quality(success: bool) -> float:
	var q := 1.0 if success else 0.35
	var lost := 0
	var caps := 0
	for p in players():
		caps += p.captures
		if left_behind(p):
			lost += 1
	lost += _deserters
	q -= 0.25 * float(lost) / maxf(1.0, float(players().size() + _deserters))
	for c in civilians():
		if c.saved: q += 0.06
		elif c.dead: q -= 0.05
	q += 0.08 * mini(caps, 3)
	if success and _done_once and _kill_all() and alive_aliens() > 0:
		q -= 0.35         # (0.69, Ari) the job done, but the reinforcements were left standing
	if success:
		q -= 0.2 * mini(escaped, 2)   # (2026-11-27) the last one got away aboard its ship
	return clampf(q, 0.25, 1.5)

static func quality_name(q: float) -> String:
	if q >= 1.25: return "VÝBORNĚ"
	if q >= 0.95: return "dobře"
	if q >= 0.6: return "ucházející"
	return "špatně"

## Does this one stay out there? Dead; down and not carried aboard; or (the mission given up from
## the menu) simply not standing at the evac point when the transport went.
## (0.70) Who of the team stays here, for the wall of the fallen: name, flag, mission, kills; mia = left
## behind alive (missing), not seen dead.
func fallen_list() -> Array:
	var out := []
	var where := String(Net.mission_params.get("place", ""))
	var what := String(Net.mission_params.get("type_name", ""))
	for p in players():
		if not left_behind(p):
			continue
		var mm: Dictionary = p.merc if p.get("merc") is Dictionary else {}
		out.append({"n": String(p.display_name), "f": String(mm.get("look", {}).get("flag", "")), "m": what + (" - " + where if where != "" else ""),
			"k": int(p.kills), "c": int(p.captures), "mia": not p.dead})
	return out

## (Ari 2026-11-26: "když lehne celý tým, hráči přijdou o celou techniku") Host, at the end:
## the whole team fell -> where each one lies and what he carried (Campaign makes the recovery
## mission of it); a recovery mission -> the bodies whose kit somebody brought to the transport.
func _fallen_site(wiped: bool, gl: Dictionary, success := false) -> Dictionary:
	if mtype() == "recovery":
		var brought := []
		var bl: Array = Net.mission_params.get("bodies", [])
		for i in bl.size():
			if not _kit_carry.has(i):
				continue
			var cp := int(_kit_carry[i])
			var pl: Node = actors.get_node_or_null("P%d" % cp)
			if (pl != null and not left_behind(pl)) or _out_safe.has(cp):
				brought.append(bl[i])
		return {"brought": brought}
	if success:
		# (Ari 2026-11-26: "když někdo umře, ale zbytek týmu to odehraje, jeho věci se vezmou se
		# splněnou hrou, tělo není třeba dotáhnout") nothing of his kit was lost (gear_lost), only
		# the parts on his guns are left to hand back to whoever the player plays next
		var home := []
		for p in players():
			if not left_behind(p):
				continue
			var mm: Dictionary = p.merc if p.get("merc") is Dictionary else {}
			home.append({"uid": String(mm.get("uid", "")), "name": String(p.display_name), "armory": {}, "locker": {},
				"mods": (mm.get("mods", {}) as Dictionary).duplicate(true)})
		return {"brought": home}
	if not wiped:
		return {}
	var bodies := []
	for p in players():
		if not left_behind(p):
			continue
		var peer := int(p.get_multiplayer_authority())
		var kit: Array = kits.get(peer, [])
		var lost: Dictionary = gl.get(peer, {})
		var mm: Dictionary = p.merc if p.get("merc") is Dictionary else {}
		var gp: Vector3 = p.global_position
		bodies.append({"uid": String(mm.get("uid", "")), "name": String(p.display_name), "look": (mm.get("look", {}) as Dictionary).duplicate(true),
			"pos": [gp.x, gp.y, gp.z], "armory": Campaign.armory_part(kit, lost, kits_locker.get(peer, {})),
			"locker": Campaign.locker_part(kit, lost, kits_locker.get(peer, {})), "mods": (mm.get("mods", {}) as Dictionary).duplicate(true)})
	var surv := []
	for a in aliens():
		if not a.dead and not a.captured and not a.race in ["mozek", "pylon"]:
			surv.append(String(a.race))
	return {"bodies": bodies, "survivors": surv}

## Recovery mission: who picked up which fallen man's kit (host: body index -> peer).
var _kit_carry := {}
@rpc("any_peer", "call_local", "reliable")
func _kit_taken(i: int, peer: int) -> void:
	if multiplayer.is_server():
		_kit_carry[i] = peer

func kits_left() -> int:
	var n := 0
	for pid in pickups:
		if String(pickups[pid]["item"].get("id", "")) == "fallen_kit":
			n += 1
	return n

## What a thing lying on the ground is called (the F prompt).
func pickup_name(item: Dictionary) -> String:
	if String(item.get("id", "")) == "fallen_kit":
		return "výstroj padlého (%s)" % String(item.get("name", "?"))
	return String(Game.ITEMS[item["id"]]["name"]) if Game.ITEMS.has(item["id"]) else String(item["id"])

## Host, at the start of a recovery: the fallen lie where they fell, with what they carried.
func _lay_fallen() -> void:
	var bodies: Array = Net.mission_params.get("bodies", [])
	for i in bodies.size():
		var b: Dictionary = bodies[i]
		var pp: Array = b.get("pos", [0, 0, 0])
		_add_pickup.rpc("fk_%d" % i, {"id": "fallen_kit", "rec": i, "name": String(b.get("name", "?")), "look": b.get("look", {})},
			Vector3(float(pp[0]), float(pp[1]), float(pp[2])))

func _fallen_body(item: Dictionary) -> Node3D:
	var c: Node3D = Game.model("merc")
	if c == null:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.5, 0.25, 1.7)
		mi.mesh = bm
		mi.material_override = Game.color_mat(Color(0.2, 0.22, 0.16))
		return mi
	c.scale = Vector3(-1, 1, 1)
	Game.apply_look(c, item.get("look", {}))
	preload("res://scripts/civ_look.gd").lie_dead(c, absi(hash(String(item.get("name", "")))))
	var root := Node3D.new()
	root.add_child(c)
	return root

func left_behind(p: Node) -> bool:
	if p.dead:
		return true
	var aboard: bool = _airlift or p.global_position.distance_to(map["evac"]) < 3.5
	return not aboard and (p.downed or _abandoned)

## (0.57) Hardcore: "Opustit misi" in the pause menu (alive, down or dead) is not a way out of a
## mission going badly - it was possible to walk out and fly straight back in from the globe.
## Alone or the host: the mission ends as a FAILURE for the whole team (the globe drops it like
## any lost mission); who does not stand at the evac point is left behind (X-COM's abort).
## A co-op client: only he walks out - his merc is lost unless he stands at the evac point,
## the others play on and he counts among the lost at their end.
func leave_from_menu() -> void:
	if home() or local():
		up_to_globe()
		return
	if finished:
		Net.after_mission()
		return
	if multiplayer.is_server():
		_end.rpc(false, "Mise opuštěna. Transport odletěl jen s tím, kdo stál u místa výsadku.", false, true)
		return
	# his own end, only on this machine (the result screen, his merc's fate, then out to the lobby;
	# the host takes his body out of the game as he goes - see _leave)
	_walked_out = true
	_end(false, "Opustil jsi misi. Tým pokračuje bez tebe.", false, true)
	if Net.is_online():
		_walking_out.rpc_id(1)      # (0.69) at once - not after the result screen and the loading

var _walked_out := false
var _out_safe := {}       # host: co-op players who walked out standing at the transport

## Host: a co-op player walked out of the mission (he is in the lobby now, still connected).
@rpc("any_peer", "call_remote", "reliable")
func _deserted() -> void:
	if not multiplayer.is_server() or finished:
		return
	var id := multiplayer.get_remote_sender_id()
	var n := actors.get_node_or_null("P%d" % id)
	if n == null:
		return
	if not _out_peers.has(id):
		_deserters += 1
		hud_note.rpc("%s opustil misi." % String(n.display_name))
	n.queue_free()

## (0.69, Ari: they kept shooting him on the result and loading screens) Host: a co-op player
## pressed "Opustit misi" - from this moment he is out of the fight (is_out), his body goes
## away once he is in the lobby (_deserted).
@rpc("any_peer", "call_remote", "reliable")
func _walking_out() -> void:
	if not multiplayer.is_server() or finished:
		return
	var id := multiplayer.get_remote_sender_id()
	var n := actors.get_node_or_null("P%d" % id)
	if n == null or _out_peers.has(id):
		return
	_out_peers[id] = true
	_deserters += 1
	if not left_behind(n):
		_out_safe[id] = true     # he walked out from the transport: his kit goes home with him
	hud_note.rpc("%s opustil misi." % String(n.display_name))
	for a in aliens():
		if is_instance_valid(a.get("target")) and a.target == n:
			a.target = null

func _leave(why: String) -> void:
	if Game.autotest() != "": print("[END] leave '%s'" % why)
	if Game.autotest() != "" and Game.autotest() != "campaign" and not Game.autotest().begins_with("coopwipe") and not Game.autotest().begins_with("coopevac"):
		return
	if why != "":
		# the host went away (his game, his connection): not this player's doing - his merc lives
		if Game.on_mission != "":
			Game.mission_out(false)
		Net.close()
		Net.back_to_menu()
		return
	if _walked_out and Net.is_online() and not multiplayer.is_server():
		_deserted.rpc_id(1)
	Net.after_mission()

## Host: how close each mercenary is to being spotted (the eye on his HUD).
var _watch_t := 0.0
func _watch_tick(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_watch_tick(delta)
	PerfLog.took("mise._watch_tick", _pt)

func _pl_watch_tick(delta: float) -> void:
	_watch_t -= delta
	if _watch_t > 0:
		return
	_watch_t = 0.2
	for p in players():
		var v := 0.0
		for a in aliens():
			if a.dead:
				continue
			if a.state == a.S.COMBAT and is_instance_valid(a.target) and a.target == p:
				v = 1.0
				break
			v = maxf(v, float(a.sus.get(String(p.name), 0.0)))
		var who: int = p.get_multiplayer_authority()
		if who == multiplayer.get_unique_id() or who in multiplayer.get_peers():
			p.set_watched.rpc_id(who, v)

# ---- objectives (0.23): rescue a VIP, sabotage three beacons, defend the base ------------------
const VIP_NAMES := ["Dr. Kateřina Hronová", "pilot Sokola Jan Vrba", "Ing. Pavel Mráček", "Dr. Ilona Šebestová", "kpt. Radek Holub"]
var vip_name := ""
var beacons := []          # every machine: [{node, pos, planted, gone}]
var _plant_t := {}         # host: beacon index -> seconds to blast
var _reinf_t := BEACON_FIRST
## (0.72, Ari) the beacons called one alien every 85 s for as long as they stood - far too many.
## Now they call twice at most (their calls count against REINF_MAX like any other reinforcements):
## first after BEACON_FIRST s, the second BEACON_NEXT s later; one alien (two with 3+ players).
const BEACON_FIRST := 150.0
const BEACON_NEXT := 180.0
var _beacon_calls := 0
var beacon_called := []      # host: the races the beacons brought (for the tests)

## Who a beacon call brings: exactly bn of the mission's own group (soldiers, now and then one of
## its beasts; never the officer). (_crew() made at least 2, could add the officer, and picked a
## random group again when the mission had none set.)
func beacon_party(bn: int, rr: RandomNumberGenerator) -> Array:
	var g: Dictionary = GROUPS.get(crew_group, GROUPS["sedaci"])
	var out := []
	for i in bn:
		out.append(String(g["beast"]) if rr.randf() < 0.25 else String(g["soldier"]))
	return out
var waves_left := 0
var _wave_t := 0.0

func mtype() -> String:
	return String(Net.mission_params.get("type", ""))

## Walking round our own base between missions (no aliens, no night - lights and terminals).
func home() -> bool:
	return mtype() == "home"

func core_down() -> bool:
	if not map.has("core"):
		return false
	var c = map["core"]
	return not is_instance_valid(c) or c.get_meta("broken", false)

## Their base underground: violet gloom, close air.
func _underground_env() -> void:
	env.background_color = Color(0.01, 0.005, 0.02)
	env.ambient_light_color = Color(0.5, 0.35, 0.7)
	env.ambient_light_energy = 0.12
	env.fog_light_color = Color(0.08, 0.04, 0.12)
	env.fog_density = 0.03
	moon.light_energy = 0.0
	moon.visible = false

## Our own copy of the base (a co-op client walking round while the host plays the globe).
## A base walk of one's own (a co-op client while the host is on the globe): this mission runs
## on its own offline branch. Remembered at the start - Net.mission_params is replaced the moment
## the host starts a real mission, and the branch must still be taken down on the way out.
var _local := false
func local() -> bool:
	return _local

var _local_roster := {}
func roster() -> Dictionary:
	if not local():
		# (0.72.x) who went into this mission, not who sits in the lobby now (a late joiner waits for the next one)
		return Net.mission_roster if not Net.mission_roster.is_empty() and Game.cmd_arg("oldroster", "") == "" else Net.roster
	if _local_roster.is_empty():
		var me: Dictionary = Net.roster.get(Net.multiplayer.get_unique_id(), {}) if Net.is_online() else {}
		_local_roster = {1: {"merc": me.get("merc", Game.merc), "name": me.get("name", String(Game.merc.get("name", "Voják")))}}
	return _local_roster

func _exit_tree() -> void:
	_glow_back()
	if _nav_cache:
		_nav_cache.finish()      # (0.62: pečení cest ve vlákně musí doběhnout)
	if _local:
		get_tree().set_multiplayer(null, get_path())

## Inside our base: walking round it, or defending it.
func indoor() -> bool:
	return home() or (mtype() == "base" and Net.mission_params.has("base"))

func _home_env() -> void:
	env.background_color = Color(0.02, 0.015, 0.01)
	env.ambient_light_color = Color(0.6, 0.55, 0.5)
	env.ambient_light_energy = 0.35
	env.fog_density = 0.004
	env.volumetric_fog_enabled = false
	moon.light_energy = 0.0
	moon.visible = false
	if not home():
		# under attack: the fuses are gone - darkness and the red emergency lamps
		env.ambient_light_energy = 0.06
		env.ambient_light_color = Color(0.5, 0.35, 0.35)

var _term_note := 0.0
func _home_tick(delta: float) -> void:
	for g in map.get("spinners", []):
		if is_instance_valid(g):
			if g.has_meta("scan"):
				g.position.y = fmod(Time.get_ticks_msec() * 0.0008, 2.4) - 1.2
			else:
				g.rotation.y += delta * float(g.get_meta("spin", 0.2))
	_alarm_tick(delta)
	_workers_tick(delta)
	if not home():
		return
	# the campaign clock keeps going down here (slowly): the radar may see something
	if multiplayer.is_server() and Campaign.active and not Campaign.viewer and started():
		_clock_t += delta
		if _clock_t >= 1.0:
			_clock_t = 0.0
			Campaign.advance(HOME_CLOCK)
		# (0.7x) the host walks round his own copy: the others' globes keep turning with this clock
		if local() and Net.is_online():
			_geo_t -= delta
			if _geo_t <= 0.0:
				_geo_t = 0.25
				Net.send_geo_live(HOME_CLOCK)
	_ready_call(delta)
	var me := local_player()
	_term_note -= delta
	if me and _term_note <= 0.0 and hud and not hud.inventory_open:
		var tm := terminal_near(me.global_position)
		if not tm.is_empty():
			_term_note = 1.0
			hud.message("F: " + String(tm["label"]), 1.1)

## (0.7x) A co-op player down in his own base while the host waits for the team on the globe:
## a reminder now and then (PŘIPRAVEN is in the Esc menu; a started drop pulls him up anyway).
var _ready_t := 0.0
func _ready_call(delta: float) -> void:
	if not local() or not Net.is_online() or Net.ready_wait == "" or Net.is_ready(Net.my_id()) or hud == null:
		_ready_t = 0.0
		return
	_ready_t -= delta
	if _ready_t <= 0.0:
		_ready_t = 8.0
		hud.message("Hostitel čeká na tým: %s. Esc - PŘIPRAVEN." % Net.ready_wait, 5.0)
		Game.play_ui(self, "radar_ping", -10)

# ---- alarms: orange beacons and a siren when the radar sees a UFO; red blinking when attacked ----
const HOME_CLOCK := 5.0 / 1440.0     # days the campaign moves on per second down in the base
var _geo_t := 0.0
var _clock_t := 0.0
var _orange_t := 0.0
var _siren: AudioStreamPlayer
var _red_t := 0.0
var _home_hooked := false

func _hook_radar() -> void:
	if _home_hooked or not home() or not multiplayer.is_server() or not Campaign.active:
		return
	_home_hooked = true
	Campaign.flight_found.connect(func(f): _radar_alarm.rpc("RADAR: neznámý objekt nad %s. Do velínu!" % Campaign.nearest_place(float(f.get("lat", 0)), float(f.get("lon", 0)))))
	Campaign.mission_found.connect(func(m): _radar_alarm.rpc("RADAR: %s - %s. Do velínu!" % [String(Campaign.MTYPES[m["type"]]["name"]), String(m.get("place", ""))]))
	Campaign.research_done.connect(func(id): hud_note.rpc("Laboratoř hlásí: dokončen výzkum %s." % Campaign.RESEARCH[id]["name"]))

@rpc("authority", "call_local", "reliable")
func _radar_alarm(text: String) -> void:
	_orange_t = 25.0
	hud.message(text, 6.0)
	if _siren == null:
		_siren = AudioStreamPlayer.new()
		_siren.stream = Game.loop_stream("base_siren")
		_siren.volume_db = -8.0
		_siren.bus = "SFX"
		add_child(_siren)
	_siren.play()

func _alarm_tick(delta: float) -> void:
	_hook_radar()
	if _orange_t > 0.0:
		_orange_t -= delta
		var k := 1.0 if _orange_t > 1.0 else _orange_t
		for b in map.get("alarm_orange", []):
			if is_instance_valid(b):
				b.light_energy = 3.0 * k
				b.rotation = Vector3(-0.5, Time.get_ticks_msec() * 0.006, 0)
		if _orange_t <= 0.0 and _siren:
			_siren.stop()
	if not home():
		# the base under attack: red lamps blink - on for a moment, then darkness again
		_red_t += delta
		var on := fmod(_red_t, 2.4) < 0.7
		for r in map.get("alarm_red", []):
			if is_instance_valid(r):
				r.light_energy = move_toward(r.light_energy, 2.2 if on else 0.0, delta * 9.0)

## A worker's machine noise: one looping player, on while the tool works.
func _work_loop(wk: Dictionary, sname: String, on: bool, db: float) -> void:
	var ap: AudioStreamPlayer3D = wk.get("snd")
	if ap == null:
		ap = AudioStreamPlayer3D.new()
		ap.stream = Game.loop_stream(sname)
		ap.volume_db = db
		ap.unit_size = 3.0
		ap.max_distance = 30.0
		ap.bus = "SFX"
		add_child(ap)
		ap.global_position = wk["pos"]
		wk["snd"] = ap
	if on and not ap.playing:
		ap.play(randf() * 2.0)
	elif not on and ap.playing:
		ap.stop()

## 0.66 Facelift I: the scientists and technicians at the base (scenery, see base_npc.gd): two or three
## per room, never more than there are places to work. Not while the base is attacked (no posts then).
const BaseNpc := preload("res://scripts/base_npc.gd")
func _base_people() -> void:
	if AnimClips.get_clip("tp_npc_walk").is_empty() and not Game.autotest() in ["npcshot", "sitshot", "baseshot"]:
		return       # (Ari's movements are only in the game's .pck: without them nobody walks the base)
	var rng := RandomNumberGenerator.new()
	rng.seed = Net.mission_seed + 404
	var crews: Dictionary = map.get("npc_posts", {})
	for crew in crews:
		var c: Dictionary = crews[crew]
		var posts: Array = c["posts"]
		var busy := {}
		var n := mini(posts.size() - 2, 2 + int(rng.randf() < 0.5))
		for k in maxi(1, n):
			var npc := Node3D.new()
			npc.set_script(BaseNpc)
			add_child(npc)
			npc.setup(String(c["role"]), posts, busy, rng.randi(), rng.randf() < 0.3)
	# (0.69, Ari: the builders are the base's technicians, not villagers) one at each job, staying put
	for wk in map.get("workers", []):
		if not wk.has("npc"):
			continue
		var npc := Node3D.new()
		npc.set_script(BaseNpc)
		add_child(npc)
		var q: Dictionary = wk["npc"]
		npc.setup("tech", [{"pos": q["pos"], "yaw": q["yaw"], "act": q["act"]}], {}, rng.randi(), false, true)

## The builders behind the tape: welding flicker and crackle, hammer blows, the jackhammer's rattle.
var _work_t := {}
func _workers_tick(delta: float) -> void:
	for wk in map.get("workers", []):
		var k := String(wk["kind"])
		var t: float = _work_t.get(wk, 0.0) - delta
		var node: Node3D = wk["node"]
		match k:
			"weld":
				var on := fmod(Time.get_ticks_msec() * 0.001 + 0.3, 4.0) < 2.6
				var l: OmniLight3D = wk["light"]
				l.light_energy = (randf_range(0.6, 2.4) if on else 0.0)
				(wk["sparks"] as CPUParticles3D).emitting = on
				_work_loop(wk, "weld_loop", on, -8.0)
				if on and t <= 0.0:
					t = randf_range(0.25, 0.5)
					Game.play_at(self, "zap", wk["pos"], -22)
			"hammer":
				if t <= 0.0:
					t = 0.7 if randf() < 0.8 else 2.5
					Game.play_at(self, "hammer", wk["pos"], -6)
					if node:
						node.rotation.x = 0.12
				if node:
					node.rotation.x = move_toward(node.rotation.x, 0.0, delta * 0.6)
			"drill":
				var burst := fmod(Time.get_ticks_msec() * 0.001, 5.0) < 2.2
				_work_loop(wk, "jackhammer", burst, -6.0)
				if node:
					if not wk.has("y0"):
						wk["y0"] = node.position.y
					node.position.y = (randf_range(0.0, 0.025) if burst else 0.0) + float(wk["y0"])
		_work_t[wk] = t

# ---- doors: E opens and shuts them; the aliens shove them open; a shot or a blast breaks them ----
var doors: Array = []        # [{pivot, body, open, spec}]
func _hang_doors() -> void:
	for spec in map.get("doors", []):
		var c: Vector3 = spec["c"]
		var w: float = spec["w"]
		var h: float = spec["h"]
		var ax := Vector3(1, 0, 0) if spec["along_x"] else Vector3(0, 0, 1)
		var pivot := Node3D.new()
		add_child(pivot)
		pivot.global_position = c - ax * (w / 2.0)
		pivot.rotation.y = 0.0 if spec["along_x"] else -PI / 2
		var sb := StaticBody3D.new()
		sb.collision_layer = 64
		sb.collision_mask = 0
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(w - 0.04, h, 0.06)
		cs.shape = bs
		sb.add_child(cs)
		var blast := String(spec.get("kind", "")) == "blast"
		if blast:
			bs.size.z = 0.12
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = bs.size
		mi.mesh = bm
		mi.material_override = Game.mat("planks", 1.0) if not blast else Game.mat("metal", 0.5)
		sb.add_child(mi)
		if blast:
			_blast_look(sb, w, h)
		else:
			var knob := MeshInstance3D.new()
			var km := SphereMesh.new()
			km.radius = 0.035; km.height = 0.07
			knob.mesh = km
			knob.material_override = Game.color_mat(Color(0.7, 0.6, 0.3))
			sb.add_child(knob)
			knob.position = Vector3(w / 2 - 0.12, -h / 2 + 1.0, 0.05)
		pivot.add_child(sb)
		sb.position = Vector3(w / 2, h / 2, 0)
		# it breaks like a plank wall (the base's steel only to plasma and blasts)
		sb.set_meta("break", map["breakables"].size())
		sb.set_meta("break_kind", "wood" if not blast else "metal")
		sb.set_meta("hp", 120.0 if not blast else BLAST_HP)
		map["breakables"].append(sb)
		var d := {"pivot": pivot, "body": sb, "open": false, "c": c, "base": pivot.rotation.y}
		if blast:
			d["slide"] = pivot.global_position     # it slides along itself into the wall
			d["ax"] = ax
		doors.append(d)
		if spec.get("open", false):
			_swing(d, 1.0, true)

## 0.60 blast door of the base: steel plate with a frame of ribs, yellow-black stripes at the
## bottom edge and a small window (looks the same from both sides).
const BLAST_HP := 360.0           # metal: plasma x0.4, blast x0.7 (~12 plasma rifle hits, 3 grenades)
const LOCK_PRY := 1.8            # (0.72) a wooden door a civilian locked: a few blows, the whole street hears
const BLAST_PRY := 3.2            # seconds of an alien prying it before it gives (a Bijec or more aliens faster)
func _blast_look(sb: Node3D, w: float, h: float) -> void:
	var dark := Game.color_mat(Color(0.2, 0.21, 0.22))
	var yel := Game.color_mat(Color(0.85, 0.7, 0.1))
	var blk := Game.color_mat(Color(0.08, 0.08, 0.08))
	var add := func(pos: Vector3, size: Vector3, m: Material) -> void:
		var mm := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = size
		mm.mesh = b
		mm.material_override = m
		sb.add_child(mm)
		mm.position = pos
	for zs in [-1.0, 1.0]:
		var z: float = zs * 0.07
		# ribs round the edge and across the middle
		add.call(Vector3(0, h / 2 - 0.06, z), Vector3(w - 0.04, 0.1, 0.03), dark)
		add.call(Vector3(-w / 2 + 0.06, 0, z), Vector3(0.1, h - 0.04, 0.03), dark)
		add.call(Vector3(w / 2 - 0.06, 0, z), Vector3(0.1, h - 0.04, 0.03), dark)
		add.call(Vector3(0, 0.1, z), Vector3(w - 0.2, 0.08, 0.03), dark)
		# the stripes at the bottom
		var n := 8
		for k in n:
			add.call(Vector3(-w / 2 + (k + 0.5) * w / n, -h / 2 + 0.17, z), Vector3(w / n, 0.22, 0.02), yel if k % 2 == 0 else blk)
		# a small window, a handle
		add.call(Vector3(0, h / 2 - 0.55, z), Vector3(0.5, 0.25, 0.02), Game.color_mat(Color(0.25, 0.4, 0.45)))
		add.call(Vector3(w / 2 - 0.3, -0.15, z * 1.3), Vector3(0.06, 0.4, 0.05), blk)

## Power cores (big ship, alien base) hum until somebody breaks them.
func _core_hums() -> void:
	for b in map.get("breakables", []):
		if is_instance_valid(b) and (b.has_meta("explode") or b == map.get("core")):
			var ap := AudioStreamPlayer3D.new()
			ap.stream = Game.loop_stream("core_hum")
			ap.volume_db = -2.0
			ap.unit_size = 4.0
			ap.max_distance = 35.0
			ap.bus = "SFX"
			b.add_child(ap)
			ap.play()

func _swing(d: Dictionary, side: float, instant := false) -> void:
	d["open"] = side != 0.0
	# (2026-11-27) an open door is not in the paths (map_gen bakes doors out): its leaf, standing a metre
	# into the room by the doorway, does not catch the aliens either - a shut one stops them as before
	if is_instance_valid(d["body"]) and Game.cmd_arg("oldsqz", "") != "1":
		for a in aliens():
			if is_instance_valid(a) and a is PhysicsBody3D:
				if d["open"]:
					a.add_collision_exception_with(d["body"])
				else:
					a.remove_collision_exception_with(d["body"])
	if d.has("tween") and (d["tween"] as Tween).is_valid():
		(d["tween"] as Tween).kill()       # a new push wins over a swing still going
	if d.has("slide"):
		# the blast door: along itself into the corridor wall (0.1 m of it stays in sight, a handle)
		var w: float = ((d["body"] as Node3D).get_child(0).shape as BoxShape3D).size.x
		var to: Vector3 = (d["slide"] as Vector3) + (d["ax"] as Vector3) * (w - 0.1 if d["open"] else 0.0)
		if instant:
			(d["pivot"] as Node3D).global_position = to
			return
		var tws := create_tween()
		d["tween"] = tws
		tws.tween_property(d["pivot"], "global_position", to, 0.9).set_trans(Tween.TRANS_SINE)
		return
	var want: float = float(d["base"]) + side * 1.65
	if instant:
		(d["pivot"] as Node3D).rotation.y = want
		return
	var tw := create_tween()
	d["tween"] = tw
	tw.tween_property(d["pivot"], "rotation:y", want, 0.45).set_trans(Tween.TRANS_SINE)

## The door nearest to @a p (within reach), or -1.
func door_near(p: Vector3, reach := 1.8) -> int:
	var best := -1
	var bd := reach
	for i in doors.size():
		var d: Dictionary = doors[i]
		if not is_instance_valid(d["body"]):
			continue
		var dd: float = (d["c"] as Vector3).distance_to(Vector3(p.x, (d["c"] as Vector3).y, p.z))
		if dd < bd:
			bd = dd
			best = i
	return best

@rpc("any_peer", "call_local", "reliable")
func use_door(i: int, from: Vector3) -> void:
	if not multiplayer.is_server() or i < 0 or i >= doors.size():
		return
	var d: Dictionary = doors[i]
	if not is_instance_valid(d["body"]):
		return
	if String(d.get("locked", "")) != "" and not d["open"]:
		# (0.72) somebody has locked himself in: a soldier can only knock (or break it)
		_door_knock.rpc(i)
		var who := multiplayer.get_remote_sender_id()
		_say_to.rpc_id(who if who > 0 else 1, "Zamčeno.", 1.5)
		var c := actors.get_node_or_null(String(d["locked"]))
		if c and c.has_method("knocked"):
			c.knocked(i)
		return
	var side := 0.0
	if not d["open"]:
		# it opens away from whoever pushes it
		var normal := Vector3(0, 0, 1).rotated(Vector3.UP, float(d["base"]))
		side = 1.0 if normal.dot(from - (d["c"] as Vector3)) > 0.0 else -1.0
	_door_state.rpc(i, side, false)
	noise(d["c"], 7.0)

## (0.72) Host: a civilian opens a shut (not locked) door in his way, quietly.
func open_door(i: int, from: Vector3) -> void:
	if i < 0 or i >= doors.size() or doors[i]["open"] or not is_instance_valid(doors[i]["body"]):
		return
	if String(doors[i].get("locked", "")) != "":
		return
	var normal := Vector3(0, 0, 1).rotated(Vector3.UP, float(doors[i]["base"]))
	_door_state.rpc(i, 1.0 if normal.dot(from - (doors[i]["c"] as Vector3)) > 0.0 else -1.0, false)

## (0.72) Panic in a terror: a civilian runs into a house, shuts the doors and locks them. The doors
## of the house = doors up to 10 m from the room whose way to the room stays under the roof (never
## the neighbour's front door). Host only; the lock goes to everybody (sound, and the state).
var civ_hides := {}             # index of map vip_spots -> people hidden there
var _house_doors := {}
func house_doors(sp: Vector3) -> Array:
	var key := Vector3i(roundi(sp.x * 4.0), roundi(sp.y * 4.0), roundi(sp.z * 4.0))
	if _house_doors.has(key):
		return _house_doors[key]
	var out := []
	var ss := get_world_3d().direct_space_state
	var nm := get_world_3d().navigation_map
	var roofed := func(pt: Vector3) -> bool:
		var q := PhysicsRayQueryParameters3D.create(pt + Vector3(0, 0.5, 0), pt + Vector3(0, 9.0, 0), Game.WORLD)
		return not ss.intersect_ray(q).is_empty()
	for i in doors.size():
		var d: Dictionary = doors[i]
		if d.has("slide") or not is_instance_valid(d["body"]):
			continue
		var c: Vector3 = d["c"]
		if Vector2(c.x - sp.x, c.z - sp.z).length() > 10.0 or absf(c.y - sp.y) > 3.0:
			continue
		var normal := Vector3(0, 0, 1).rotated(Vector3.UP, float(d["base"]))
		var inside := Vector3.INF
		for sd in [1.0, -1.0]:
			var pt: Vector3 = c + normal * sd * 0.8
			if roofed.call(pt):
				inside = pt
				break
		if inside == Vector3.INF:
			continue
		var path := NavigationServer3D.map_get_path(nm, sp, inside, true)
		if path.size() < 2 or (path[path.size() - 1] as Vector3).distance_to(inside) > 1.2:
			continue
		var ok := true
		var L := 0.0
		for k in range(1, path.size()):
			L += (path[k] as Vector3).distance_to(path[k - 1])
			var mid: Vector3 = ((path[k] as Vector3) + (path[k - 1] as Vector3)) * 0.5
			if not roofed.call(mid):
				ok = false
				break
		if ok and L < 16.0:
			out.append(i)
	_house_doors[key] = out
	return out

func lock_door(i: int, by: String) -> void:
	var d: Dictionary = doors[i]
	if not is_instance_valid(d["body"]) or String(d.get("locked", "")) != "":
		return
	if d["open"]:
		_door_state.rpc(i, 0.0, false)
	_door_lock.rpc(i, by)

func unlock_door(i: int, by: String, open_it := false) -> void:
	var d: Dictionary = doors[i]
	if String(d.get("locked", "")) != by:
		return
	_door_lock.rpc(i, "")
	if open_it and is_instance_valid(d["body"]):
		var c := actors.get_node_or_null(by)
		open_door(i, c.global_position if c else (d["c"] as Vector3))

func door_locked(i: int) -> bool:
	return i >= 0 and i < doors.size() and String(doors[i].get("locked", "")) != ""

@rpc("authority", "call_local", "reliable")
func _door_lock(i: int, by: String) -> void:
	if i < 0 or i >= doors.size():
		return
	doors[i]["locked"] = by
	if is_instance_valid(doors[i]["body"]):
		Game.play_at(self, "clink", (doors[i]["c"] as Vector3) + Vector3(0, 1.0, 0), -10)     # the key, the bolt

@rpc("authority", "call_local", "reliable")
func _door_knock(i: int) -> void:
	if i >= 0 and i < doors.size():
		Game.play_at(self, "knock", (doors[i]["c"] as Vector3) + Vector3(0, 1.2, 0), -2)

@rpc("authority", "call_local", "reliable")
func _door_state(i: int, side: float, slam: bool) -> void:
	var d: Dictionary = doors[i]
	if not is_instance_valid(d["body"]):
		return
	_swing(d, side)
	if d.has("slide"):
		# steel on rails: the old hatch of the ship's hull is the closest we have (Ari records his own later)
		Game.play_at(self, "door_bash" if slam else "ufo_door", d["c"] + Vector3(0, 1.2, 0), 0 if slam else -4)
	elif slam:
		Game.play_at(self, "door_bash", d["c"] + Vector3(0, 1.2, 0), 0)
	else:
		Game.play_at(self, "door_open" if side != 0.0 else "door_close", d["c"] + Vector3(0, 1.2, 0), -3)
		if side != 0.0 and randf() < 0.35:
			Game.play_at(self, "door_creak", d["c"] + Vector3(0, 1.4, 0), -8)     # old hinges

## Host: an alien at a shut door shoves it open (loudly). A blast door of the base it has to pry
## for a while (BLAST_PRY; a Bijec or several of them faster), with blows the whole corridor hears.
var _door_t := 0.0
func _doors_tick(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_doors_tick(delta)
	PerfLog.took("mise._doors_tick", _pt)

func _pl_doors_tick(delta: float) -> void:
	_door_t -= delta
	if _door_t > 0.0 or doors.is_empty():
		return
	_door_t = 0.3
	var pried := {}
	for a in aliens():
		if a.dead or a.husk:
			continue
		var i := door_near(a.global_position, 1.4)
		if i < 0 or doors[i]["open"]:
			continue
		if doors[i].has("slide") or door_locked(i):
			pried[i] = float(pried.get(i, 0.0)) + (2.0 if String(a.race).begins_with("bijec") or String(a.race).begins_with("kolos") else 1.0)
			continue
		var normal := Vector3(0, 0, 1).rotated(Vector3.UP, float(doors[i]["base"]))
		_door_state.rpc(i, 1.0 if normal.dot(a.global_position - (doors[i]["c"] as Vector3)) > 0.0 else -1.0, true)
	for i in doors.size():
		var d: Dictionary = doors[i]
		if not d.has("slide") and not door_locked(i):
			continue
		if not pried.has(i):
			d["pry"] = maxf(0.0, float(d.get("pry", 0.0)) - 0.3 * 0.5)     # it does not heal at once
			continue
		var before := float(d.get("pry", 0.0))
		d["pry"] = before + 0.3 * float(pried[i])
		if int(before / 0.9) != int(float(d["pry"]) / 0.9):
			_door_blow.rpc(i)
			noise(d["c"], 14.0)
		if float(d["pry"]) >= (BLAST_PRY if d.has("slide") else LOCK_PRY):
			d["pry"] = 0.0
			if door_locked(i):
				_door_lock.rpc(i, "")      # the bolt gives
			_door_state.rpc(i, 1.0, true)

@rpc("authority", "call_local", "unreliable")
func _door_blow(i: int) -> void:
	if i < 0 or i >= doors.size() or not is_instance_valid(doors[i]["body"]):
		return
	Game.play_at(self, "door_bash", doors[i]["c"] + Vector3(0, 1.2, 0), -2)
	var b: Node3D = doors[i]["body"]
	var tw := create_tween()
	tw.tween_property(b, "rotation:x", 0.025, 0.06)
	tw.tween_property(b, "rotation:x", 0.0, 0.15)

func terminal_near(p: Vector3) -> Dictionary:
	for tm in map.get("terminals", []):
		if (tm["pos"] as Vector3).distance_to(p) < 1.6:
			return tm
	return {}

## (0.7x) Into the base: a word on where we are and how to get back up, once the loading is gone.
func _home_hello() -> void:
	while Game.loading_busy():
		await get_tree().process_frame
	if not is_instance_valid(hud):
		return
	var where := String(Net.mission_params.get("where", "Vysočina"))
	hud.message(("Základna v rokli na Vysočině." if where == "Vysočina" else "Základna, oblast %s." % where) + " Zpět na glóbus: terminál ve velínu (E) nebo Esc.", 6.0)

## (0.7x) Up the lift, straight back to the globe: one's own copy of the base (the co-op connection
## stayed alive above it), or a solo walk. Never the lobby - the campaign goes on up there.
func up_to_globe() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if local():
		Game.camo = ""
		Net.mission_params = {}
		if Campaign.viewer or Campaign.active:
			Game.load_scene("res://scenes/Geoscape.tscn")
		else:
			get_tree().change_scene_to_file("res://scenes/Main.tscn")
		return
	Net.after_mission()

## The local player pressed E at a terminal.
func use_terminal(tm: Dictionary) -> void:
	Game.play_ui(self, "ui_click", -6)
	match String(tm["kind"]):
		"globe":
			if local():
				up_to_globe()
				return
			if not multiplayer.is_server():
				hud.message("Velín ovládá hostitel.", 2.5)
				return
			_go_home_globe.rpc()
		"research":
			hud.open_screen(ResearchScreen.open(hud))
		"ency":
			hud.open_screen(Encyclopedia.open(hud))
		"lab_game", "ws_game":
			# 2026-11-30 (Ari): minigames that add work to the research / the workshop
			if not home():
				hud.message("Teď není čas - základna je pod útokem.", 2.5)
				return
			hud.open_screen(MiniGame.open(hud, "research" if String(tm["kind"]) == "lab_game" else "workshop"))
		"ammo":
			var me := local_player()
			var got := []
			for slot in ["rh", "lh", "back", "side"]:
				var it: Dictionary = me.item_in(slot)
				var am := String(Game.ITEMS.get(String(it.get("id", "")), {}).get("ammo", ""))
				if am != "" and not am in got:
					got.append(am)
					for n in 2:
						drop_item({"id": am}, me.global_position + Vector3(0, 0.3, 0) - me.global_transform.basis.z * 0.7 + Vector3(n * 0.2, 0, 0))
			hud.message("Zásobníky leží u bedny (F sebrat)." if not got.is_empty() else "Nemáš zbraň, do které by šly náboje.", 2.5)

@rpc("authority", "call_local", "reliable")
func _go_home_globe() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Net.after_mission()

## The person to rescue (a civilian marked as VIP), or null.
func vip() -> Node:
	for c in civilians():
		if c.vip:
			return c
	return null

## A spot where a person fits (not inside a crate or a wall): the spot itself, or the nearest
## free one around it (rings of 0.35 m up to 1.4 m).
func free_spot(at: Vector3) -> Vector3:
	var space := get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.27
	cap.height = 1.6
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.collision_mask = 1 | 64 | 128
	for r in [0.0, 0.35, 0.7, 1.05, 1.4]:
		for i in (1 if r == 0.0 else 12):
			var p: Vector3 = at + Vector3(cos(TAU * i / 12.0), 0, sin(TAU * i / 12.0)) * r
			q.transform = Transform3D(Basis(), p + Vector3(0, 0.65, 0))
			if space.intersect_shape(q, 1).is_empty():
				return p
	return at

## Host, at spawn: what each kind of mission needs on the map.
func _spawn_objectives(rng: RandomNumberGenerator) -> void:
	match mtype():
		"recovery":
			_lay_fallen()
		"rescue":
			var spots: Array = map.get("vip_spots", []).duplicate()
			var best: Vector3 = _far_point(rng, 40.0)
			var bd := 0.0
			for sp in spots:
				var d: float = (sp as Vector3).distance_to(map["evac"])
				if d > bd and d > 25.0:
					bd = d
					best = sp
			# (onto the walkable ground nearest the spot: never inside furniture or a roof)
			var nm := get_world_3d().navigation_map
			if NavigationServer3D.map_get_iteration_id(nm) > 0:
				var snap := NavigationServer3D.map_get_closest_point(nm, best)
				if snap.distance_to(best) < 3.0:
					best = snap + Vector3(0, 0.3, 0)
			best = free_spot(best)
			spawner.spawn({"kind": "civ", "id": 50, "pos": best, "vip": true})
			# hunters already near the beacon
			for k in 2:
				spawn_alien(_crew(1, rng)[0], best + Vector3(rng.randf_range(-12, 12), 0.3, rng.randf_range(-12, 12)))
		"base":
			waves_left = BASE_WAVES + (1 if Game.veteran() else 0)
			_wave_t = 90.0
		"convoy":
			_convoy_setup()
		"pilot":
			spawner.spawn({"kind": "civ", "id": 50, "pos": free_spot(pilot_spot()), "vip": true})
		"radar":
			_blackout.rpc()
		"bug":
			_bug_t = 0.0

## Every machine builds the beacons from the map (same seed = same places).
func _build_beacons() -> void:
	if mtype() == "radar":
		_build_substations()
		return
	if mtype() == "bug":
		_build_bug_spot()
		return
	if mtype() == "quarantine":
		_build_nest()
		return
	if mtype() != "sabotage":
		return
	var r := RandomNumberGenerator.new()
	r.seed = Net.mission_seed + 313
	var wp: Array = map["waypoints"].duplicate()
	var picked := []
	for tries in 400:
		if picked.size() >= 3 or wp.is_empty():
			break
		var p: Vector3 = wp[r.randi() % wp.size()]
		if p.y > 1.0 or p.distance_to(map["evac"]) < 30.0 or p.distance_to(map["ufo"]) < 14.0:
			continue
		var ok := true
		for q in picked:
			if p.distance_to(q) < 28.0 - tries * 0.05:
				ok = false
		if ok:
			picked.append(p)
	for i in picked.size():
		var n: Node3D = Game.model("pylon")
		n.scale = Vector3.ONE * 0.6
		add_child(n)
		n.global_position = picked[i] + Vector3(1.5, 0, 1.5)
		var l := OmniLight3D.new()
		l.light_color = Color(0.4, 1.0, 0.6)
		l.light_energy = 2.0
		l.omni_range = 6.0
		n.add_child(l)
		l.position = Vector3(0, 2.5, 0)
		var ap := AudioStreamPlayer3D.new()
		ap.unit_size = 2.0
		ap.max_distance = 30.0
		n.add_child(ap)
		_loop_player(ap, "hum", -12.0)
		ap.pitch_scale = 1.6
		beacons.append({"node": n, "pos": n.global_position, "planted": false, "gone": false, "light": l})

func beacons_left() -> int:
	var k := 0
	for b in beacons:
		if not b["gone"]:
			k += 1
	return k

## The beacon a mercenary stands at (-1 = none).
func beacon_near(p: Vector3) -> int:
	for i in beacons.size():
		if not beacons[i]["gone"] and not beacons[i]["planted"] and not beacons[i].get("locked", false) and p.distance_to(beacons[i]["pos"]) < 2.6:
			return i
	return -1

@rpc("any_peer", "call_local", "reliable")
func plant(i: int) -> void:
	if not multiplayer.is_server() or i < 0 or i >= beacons.size() or beacons[i]["planted"]:
		return
	if mtype() == "bug":
		if not bug_tagged:
			_bug_placed.rpc(_bug_hull_point(beacons[i]["pos"]))
			_done_check()
		return
	if mtype() == "radar":
		if not beacons[i].get("locked", false):
			_power_on.rpc(i)
			noise(beacons[i]["pos"], 40.0)       # (the hum and the lights going up: they hear it, they see it)
			_done_check()
		return
	_plant_t[i] = 8.0
	_armed.rpc(i)

@rpc("authority", "call_local", "reliable")
func _armed(i: int) -> void:
	beacons[i]["planted"] = true
	(beacons[i]["light"] as OmniLight3D).light_color = Color(1.0, 0.15, 0.1)
	Game.play_at(self, "ping", beacons[i]["pos"], -2)
	if hud:
		hud.message("NÁLOŽ POLOŽENA - 8 sekund, pryč od majáku!", 3.0)

@rpc("authority", "call_local", "reliable")
func _beacon_gone(i: int) -> void:
	beacons[i]["gone"] = true
	if is_instance_valid(beacons[i]["node"]):
		beacons[i]["node"].queue_free()
	if hud:
		var left := beacons_left()
		if mtype() == "quarantine":
			hud.message("Zdroj nákazy je zničený. Zdravé lidi do Kondoru - pak odlet (Enter).", 4.0)
		else:
			hud.message(("Maják zničen. Zbývá %d." % left) if left > 0 else "Všechny majáky zničeny. Zpátky do Kondoru!", 3.5)

## Host, every frame: timers of the objectives.
func _objectives_tick(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_objectives_tick(delta)
	PerfLog.took("mise._objectives_tick", _pt)

func _pl_objectives_tick(delta: float) -> void:
	if not started():
		return
	for i in _plant_t.keys():
		_plant_t[i] -= delta
		if _plant_t[i] <= 0.0:
			_plant_t.erase(i)
			explode(beacons[i]["pos"] + Vector3(0, 0.8, 0), 6.0, 160.0, "", true)
			_beacon_gone.rpc(i)
	if mtype() == "sabotage" and beacons_left() > 0:
		# the beacons call for help
		_reinf_t -= delta
		if _reinf_t <= 0.0 and _beacon_calls < (1 if Game.easy() else 2) and reinf_take("beacon"):
			_reinf_t = BEACON_NEXT
			_beacon_calls += 1
			var rr := RandomNumberGenerator.new()
			rr.randomize()
			var bn := 2 if roster().size() >= 3 else 1
			# (2026-11-22) _crew() makes at least 2 and may add an officer - the beacon sends exactly bn
			for k in beacon_party(bn, rr):
				beacon_called.append(k)
				spawn_alien(k, _edge_point(rr))
			hud_note.rpc("Maják vysílá - z temnoty přichází další vetřelec." if bn == 1 else "Maják vysílá - z temnoty přichází další vetřelci.")
	if mtype() == "convoy":
		_convoy_tick(delta)
	if mtype() == "pilot":
		_pilot_tick(delta)
	if mtype() == "bug":
		_bug_tick(delta)
	if mtype() == "base" and waves_left > 0:
		_wave_t -= delta
		if alive_aliens() == 0 and _wave_t > WAVE_BREATHER:
			# all of them down: a breather to patch up and reload before the next ship sets down
			_wave_t = WAVE_BREATHER
			hud_note.rpc("Další loď nad roklí. Přistane asi za %d s." % int(WAVE_BREATHER))
		if _wave_t <= 0.0:
			waves_left -= 1
			_wave_t = 100.0
			var rr2 := RandomNumberGenerator.new()
			rr2.randomize()
			var n := 1 + roster().size() + (1 if Game.veteran() else 0)
			if int(Net.mission_params.get("base_def", 0)) > 0:
				n = maxi(1, n - 1)       # (the towers pick one of them off on the way down)
			var crew := _crew(n, rr2)
			var from := _edge_point(rr2)
			for k in crew.size():
				spawn_alien(crew[k], _spawn_beside(from, 3.0, rr2))
			hud_note.rpc(("DALŠÍ VLNA! Lezou dovnitř hangárem nebo šachtou výtahu (%d)." if indoor() else "DALŠÍ VLNA! Útočí od okraje rokle (%d).") % crew.size())

# ---- 0.7x Radarová stanice: three substations (the sabotage's beacons turned round) and the radar --
var radar_on := false

## Every machine: the substations (grey cabinets with a red lamp) and the radar's console - kept in
## `beacons` (hold F 3 s as at a beacon; the console is locked until all three run).
func _build_substations() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = Net.mission_seed + 313
	var wp: Array = map["waypoints"].duplicate()
	var sw: Vector3 = map.get("radar_switch", Vector3.INF)
	var picked := []
	for tries in 600:
		if picked.size() >= 3 or wp.is_empty():
			break
		var p: Vector3 = wp[r.randi() % wp.size()]
		if p.y > 1.0 or p.distance_to(map["evac"]) < 22.0 or (map["ufo"] != Vector3.ZERO and p.distance_to(map["ufo"]) < 14.0):
			continue
		if sw != Vector3.INF and p.distance_to(sw) < 12.0:
			continue
		var ok := true
		for q in picked:
			if p.distance_to(q) < 30.0 - tries * 0.04:
				ok = false
		if ok:
			picked.append(p)
	for i in picked.size():
		var at: Vector3 = picked[i] + Vector3(1.6, 0, 1.6)
		var n := Node3D.new()
		add_child(n)
		n.global_position = at
		n.rotation.y = r.randf() * TAU
		_cabinet(n)
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.2, 0.1)
		l.light_energy = 1.2
		l.omni_range = 3.5
		n.add_child(l)
		l.position = Vector3(0, 2.0, 0.4)
		beacons.append({"node": n, "pos": at, "planted": false, "gone": false, "light": l, "sub": true})
	if sw != Vector3.INF:
		var ln := OmniLight3D.new()
		ln.light_color = Color(1.0, 0.6, 0.15)
		ln.light_energy = 0.0
		ln.omni_range = 3.0
		add_child(ln)
		ln.global_position = sw + Vector3(0, 1.2, 0.3)
		beacons.append({"node": null, "pos": sw, "planted": false, "gone": false, "light": ln, "locked": true, "console": true})
	# the station's lamps: each belongs to the nearest substation (it comes on with it)
	for lt in map.get("elec_lights", []):
		if not is_instance_valid(lt):
			continue
		var best := -1
		var bd := 1e9
		for i in picked.size():
			var d: float = (lt as Node3D).global_position.distance_to(picked[i])
			if d < bd:
				bd = d
				best = i
		lt.set_meta("sub", best)

## A substation cabinet: plain boxes in the colours of the base (no new model needed).
func _cabinet(n: Node3D) -> void:
	var grey := StandardMaterial3D.new()
	grey.albedo_color = Color(0.42, 0.45, 0.43)
	grey.roughness = 0.7
	grey.metallic = 0.3
	var yel := StandardMaterial3D.new()
	yel.albedo_color = Color(0.85, 0.7, 0.1)
	for part in [[Vector3(0, 0.9, 0), Vector3(1.4, 1.8, 0.6), grey], [Vector3(0, 1.84, 0), Vector3(1.5, 0.08, 0.7), grey],
			[Vector3(0, 1.45, 0.31), Vector3(0.36, 0.3, 0.02), yel], [Vector3(-0.35, 0.9, 0.31), Vector3(0.04, 1.4, 0.02), grey]]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = part[1]
		mi.mesh = bm
		mi.material_override = part[2]
		n.add_child(mi)
		mi.position = part[0]
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(1.4, 1.8, 0.6)
	cs.shape = sh
	sb.add_child(cs)
	n.add_child(sb)
	sb.position = Vector3(0, 0.9, 0)

@rpc("authority", "call_local", "reliable")
func _power_on(i: int) -> void:
	var b: Dictionary = beacons[i]
	b["planted"] = true
	b["gone"] = true
	if b.get("console", false):
		radar_on = true
		var dish = map.get("radar_dish")
		if is_instance_valid(dish):
			var tw := create_tween().bind_node(dish).set_loops()
			tw.tween_property(dish, "rotation:y", TAU, 6.0).as_relative()
		(b["light"] as OmniLight3D).light_energy = 1.5
		Game.play_at(self, "radar_ping", b["pos"], 0.0)
		if hud:
			hud.message("RADAR BĚŽÍ. Úkol splněn - Enter = odlet.", 5.0)
		return
	(b["light"] as OmniLight3D).light_color = Color(0.3, 1.0, 0.4)
	Game.play_at(self, "hum", b["pos"], -2.0)
	for lt in map.get("elec_lights", []):
		if is_instance_valid(lt) and int(lt.get_meta("sub", -1)) == i:
			lt.set_meta("powered", true)
	var left := 0
	for bb in beacons:
		if bb.get("sub", false) and not bb["gone"]:
			left += 1
	if left == 0:
		for bb in beacons:
			if bb.get("console", false):
				bb["locked"] = false
				(bb["light"] as OmniLight3D).light_energy = 0.8
	if hud:
		hud.message(("Rozvodna běží - část areálu se rozsvítila. Zbývají %d." % left) if left > 0 else "Proud je zpátky v celém areálu. Teď radar - pult v domku pod věží.", 4.0)

# ---- 0.7x Karanténa (pozdní mise): a town where the dead rise, and not every living one is well ------
## Ari: "z každého takhle padlého se zrodí líhňák" - every carrier who falls (or turns on the way to
## the Kondor) lets a Líhavec out; that is why it comes only late in the war (Campaign). The source is
## a growth in one of the houses, destroyed like a sabotage beacon (hold F, a charge, 8 s).
const QUAR_CARRIERS := 0.35

## Every machine: the house with the growth - the hiding place furthest from the Kondor (seeded).
func nest_spot() -> Vector3:
	var spots: Array = map.get("vip_spots", []).duplicate()
	if spots.is_empty():
		return _far_point_seeded(Net.mission_seed + 515, 40.0)
	var r := RandomNumberGenerator.new()
	r.seed = Net.mission_seed + 515
	var best: Vector3 = spots[0]
	var bd := -1e9
	for sp in spots:
		var sc: float = (sp as Vector3).distance_to(map["evac"]) + r.randf_range(0.0, 12.0)
		if sc > bd:
			bd = sc
			best = sp
	return best

func _far_point_seeded(sd: int, min_d: float) -> Vector3:
	var r := RandomNumberGenerator.new()
	r.seed = sd
	return _far_point(r, min_d)

func _build_nest() -> void:
	var at := nest_spot()
	at.y = maxf(0.0, at.y - 0.3)
	var n := Node3D.new()
	add_child(n)
	n.global_position = at
	var g: Node3D = Game.model("v_ab_bulbs")
	if g:
		n.add_child(g)
		g.scale = Vector3.ONE * 0.9
	var l := OmniLight3D.new()
	l.light_color = Color(0.55, 1.0, 0.35)
	l.light_energy = 1.4
	l.omni_range = 5.0
	l.shadow_enabled = false
	n.add_child(l)
	l.position = Vector3(0, 0.8, 0)
	var tw := create_tween().bind_node(l).set_loops()
	tw.tween_property(l, "light_energy", 0.6, 1.4).set_trans(Tween.TRANS_SINE)
	tw.tween_property(l, "light_energy", 1.4, 1.4).set_trans(Tween.TRANS_SINE)
	var ap := AudioStreamPlayer3D.new()
	ap.unit_size = 2.0
	ap.max_distance = 18.0
	n.add_child(ap)
	_loop_player(ap, "hum", -16.0)
	ap.pitch_scale = 0.55
	beacons.append({"node": n, "pos": at, "planted": false, "gone": false, "light": l, "nest": true})

## Host: a Líhavec out of a carrier (dead or turning) - his body stays down.
func hatch_from(c: Node) -> void:
	var _pt := PerfLog.t0()
	_pl_hatch_from(c)
	PerfLog.took("vylíhnutí z civilisty", _pt)

func _pl_hatch_from(c: Node) -> void:
	if not multiplayer.is_server() or finished or not is_instance_valid(c) or c.has_meta("hatched"):
		return
	c.set_meta("hatched", true)
	var at: Vector3 = c.global_position
	burst_fx.rpc(at + Vector3(0, 0.6, 0), true)
	spawn_alien("lihnoun", at + Vector3(0, 0.3, 0))

# ---- 0.7x Štěnice na lodi (zkušební): a tracker on the hull of a landed ship ----------------------
## Ari: "hráč musí potichu umístit štěnici na ufo, pokud se to nepovede, bude mít šanci jej
## sestřelit ještě ve vzduchu". No new mechanics: the tracker is planted like a sabotage charge
## (hold F 3 s at the hull), "seen" = the aliens' own combat state. Once they know about the team
## (or after BUG_TIME on their own - nobody shows a clock) the ship warms up and lifts off with
## whoever is aboard; outside crew stays. The campaign turns a miss into a ship in flight.
const BUG_TIME := 540.0       # (veteran 450, easy 660) the ship's job here is done
const BUG_WARM := 25.0        # from "they know" to the lift-off
var bug_tagged := false
var bug_gone := false
var _bug_t := -1.0
var _bug_warm := -1.0

func _bug_limit() -> float:
	var t := float(Game.cmd_arg("bugtime", "0"))
	if t > 0.0:
		return t
	return BUG_TIME + (-90.0 if Game.veteran() else (120.0 if Game.easy() else 0.0))

## The ship's rough radius (as map_gen builds it).
func _ship_r() -> float:
	return float({"scout": 5.0, "raider": 7.0, "harvester": 10.0}.get(String(map.get("ufo_kind", "raider")), 7.0))

## Every machine: one spot at the foot of the hull, away from the ramp side where the crew mills.
func _build_bug_spot() -> void:
	var c: Vector3 = map.get("ufo", Vector3.ZERO)
	if c == Vector3.ZERO:
		return
	var r := RandomNumberGenerator.new()
	r.seed = Net.mission_seed + 414
	var best := Vector3.INF
	var bd := -1e9
	# the side facing the Kondor is the one the team comes from - the one away from the doors
	for k in 8:
		var ang := float(k) / 8.0 * TAU + r.randf_range(-0.2, 0.2)
		var p := c + Vector3(cos(ang), 0.0, sin(ang)) * (_ship_r() + 0.6)
		p.y = 0.0
		var score := -p.distance_to(map["evac"]) + r.randf_range(0.0, 6.0)
		if score > bd:
			bd = score
			best = p
	beacons.append({"node": null, "pos": best, "planted": false, "gone": false, "bug": true})

## Host: where on the hull the tracker sticks (a ray from outside towards the middle).
func _bug_hull_point(at: Vector3) -> Vector3:
	var c: Vector3 = map.get("ufo", at)
	var dir := Vector3(c.x - at.x, 0.0, c.z - at.z).normalized()
	var space := get_world_3d().direct_space_state
	for h in [1.0, 1.4, 0.7, 1.9]:
		var from := at - dir * 1.5 + Vector3(0, h, 0)
		var q := PhysicsRayQueryParameters3D.create(from, from + dir * 6.0, Game.WORLD)
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			return hit["position"] - dir * 0.04
	return at + Vector3(0, 1.0, 0)

@rpc("authority", "call_local", "reliable")
func _bug_placed(at: Vector3) -> void:
	bug_tagged = true
	for b in beacons:
		if b.get("bug", false):
			b["planted"] = true
			b["gone"] = true
	# the tracker: a small dark box with a slow green lamp (no new model needed)
	var n := Node3D.new()
	add_child(n)
	n.global_position = at
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.14, 0.09, 0.14)
	mi.mesh = bm
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.12, 0.13, 0.12)
	dark.metallic = 0.5
	dark.roughness = 0.5
	mi.material_override = dark
	n.add_child(mi)
	var led := OmniLight3D.new()
	led.light_color = Color(0.3, 1.0, 0.4)
	led.light_energy = 0.0
	led.omni_range = 0.8
	led.shadow_enabled = false
	n.add_child(led)
	led.position = Vector3(0, 0.08, 0)
	var tw := create_tween().bind_node(led).set_loops()
	tw.tween_property(led, "light_energy", 0.6, 0.1)
	tw.tween_property(led, "light_energy", 0.0, 0.2)
	tw.tween_interval(2.2)
	# the ship carries it away when it goes
	var ship = map.get("ufo_node")
	if is_instance_valid(ship):
		n.reparent(ship, true)
	if hud:
		hud.message("ŠTĚNICE SEDÍ. Úkol splněn - Enter = odlet.", 5.0)

## Host, every frame.
func _bug_tick(delta: float) -> void:
	if _bug_t < 0.0 or bug_gone or finished:
		return
	_bug_t += delta
	if _bug_warm < 0.0:
		var seen := false
		for a in aliens():
			if not a.dead and a.state == a.S.COMBAT:
				seen = true
				break
		var lim := _bug_limit()
		if not seen and not bug_tagged and _bug_t > lim - 120.0 and lim > 150.0:
			_radio_once("bug_late", "Kondor: Z lodi je slyšet motory. Moc času nezbývá.", 5.0)
		if seen or _bug_t > lim:
			_bug_warm = BUG_WARM
			if not bug_tagged:
				_radio_once("bug_seen", "Kondor: Loď se zahřívá ke startu! Jestli tu štěnici chcete dostat na trup, je to teď." if seen else "Kondor: Loď se chystá ke startu!", 6.0)
			_ambient.rpc("ufo_engine", map["ufo"] + Vector3(0, 2.0, 0), 6.0)
		return
	_bug_warm -= delta
	if _bug_warm <= 0.0:
		# who is aboard (or right at the hull and not fighting) goes with it
		var c: Vector3 = map["ufo"]
		for a in aliens():
			if a.dead or a.captured:
				continue
			var d := Vector2(a.global_position.x - c.x, a.global_position.z - c.z).length()
			if d < _ship_r() * 0.8 or (d < _ship_r() + 1.5 and a.state != a.S.COMBAT):
				a.queue_free()
		_bug_lift.rpc()
		_nav_dirty = 1.5
		_done_check()

@rpc("authority", "call_local", "reliable")
func _bug_lift() -> void:
	bug_gone = true
	var ship = map.get("ufo_node")
	Game.play_at(self, "ufo_engine", map["ufo"] + Vector3(0, 3.0, 0), 8.0)
	if hud:
		hud.message("UFO odstartovalo." if bug_tagged else "UFO odstartovalo - bez štěnice.", 4.0)
	if not is_instance_valid(ship):
		return
	var n: Node3D = ship
	var tw := create_tween().bind_node(n)
	tw.tween_property(n, "position:y", n.position.y + 6.0, 3.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.parallel().tween_property(n, "rotation:y", n.rotation.y + 1.2, 3.0)
	tw.tween_property(n, "position", n.position + Vector3(0, 160.0, -60.0), 5.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(n.queue_free)

# ---- 0.7x Sestřelený pilot: the Záchrana's VIP, without the beacon -----------------------------
const PILOT_NAMES := ["Jan Vrba", "Tomáš Kříž", "Petra Malá", "Ondřej Sýkora", "Lucie Horká", "Marek Dvořák"]
## The longer the team looks, the closer the aliens get: at these seconds one of them is sent to
## search round where he hides (from far, then nearer).
const PILOT_HUNT := [[90.0, 30.0], [180.0, 18.0], [270.0, 9.0]]
var _pilot_at := Vector3.INF
var _hunt_i := 0

## Where the pilot crawled to: the same on every machine (the seed and the map's cover) - 14 to
## 34 m from the wreck, away from the Kondor.
func pilot_spot() -> Vector3:
	if _pilot_at != Vector3.INF:
		return _pilot_at
	var jet: Vector3 = map.get("jet", map["evac"])
	var r := RandomNumberGenerator.new()
	r.seed = Net.mission_seed + 211
	var cand := []
	for c in map.get("cover", []):
		var d: float = (c as Vector3).distance_to(jet)
		if d > 14.0 and d < 34.0 and (c as Vector3).distance_to(map["evac"]) > 25.0 and (c as Vector3).y < 1.0:
			cand.append(c)
	if cand.is_empty():
		var a := r.randf() * TAU
		_pilot_at = jet + Vector3(sin(a), 0, cos(a)) * 18.0 + Vector3(0, 0.3, 0)
	else:
		_pilot_at = (cand[r.randi() % cand.size()] as Vector3) + Vector3(0, 0.3, 0)
	return _pilot_at

## Every machine: drops of blood from the wreck towards him - they fade out halfway (no marker).
func _pilot_trail() -> void:
	var a: Vector3 = map.get("jet", map["evac"]) + Vector3(0, 0, 0)
	var b := pilot_spot()
	var dir := b - a
	dir.y = 0
	var r := RandomNumberGenerator.new()
	r.seed = Net.mission_seed + 212
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.16, 0.01, 0.015)
	m.roughness = 0.6
	var n := int(dir.length() * 0.6 / 0.9)
	for i in n:
		if r.randf() < 0.35:
			continue          # (now and then a gap - he pressed the wound)
		var p := a + dir.normalized() * (2.5 + 0.9 * i) + Vector3(r.randf_range(-0.3, 0.3), 0.04, r.randf_range(-0.3, 0.3))
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var sz := r.randf_range(0.12, 0.3)
		bm.size = Vector3(sz, 0.01, sz * 1.4)
		mi.mesh = bm
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		mi.global_position = p
		mi.rotation.y = atan2(dir.x, dir.z) + r.randf_range(-0.4, 0.4)

## Host: the hunt closes in.
func _pilot_tick(_delta: float) -> void:
	var v := vip()
	if v == null or v.saved or v.dead or _hunt_i >= PILOT_HUNT.size():
		return
	if t < float(PILOT_HUNT[_hunt_i][0]):
		return
	var rad: float = PILOT_HUNT[_hunt_i][1]
	_hunt_i += 1
	var best: Node = null
	var bd := 1e9
	for a in aliens():
		if a.dead or a.husk or a.state == a.S.COMBAT or a.state == a.S.DRAG:
			continue
		var d: float = a.global_position.distance_to(v.global_position)
		if d < bd:
			bd = d
			best = a
	if best:
		var ang := randf() * TAU
		best.lurk_at(v.global_position + Vector3(sin(ang), 0, cos(ang)) * rad)
		if Game.autotest() != "": print("[PILOT] hunt %d: %s to %.0f m of him" % [_hunt_i, best.race, rad])

# ---- 0.7x Uvízlý konvoj: hold the cargo until the helicopter comes for it ---------------------
## (Ari 17. 11.: a time limit only in the players' favour - they hold out, nobody races a clock.
## No countdown on the screen: the pilot says on the radio how far he is.)
const CARGO_HP := 100.0
const CONVOY_HOLD := 360.0            # seconds from the start (veteran +60, easy -60)
const CONVOY_WAVES := 3               # +1 veteran
const CONVOY_WAVE_GAP := 85.0
const CARGO_PRY := 1.6                # cargo per second one alien at the trucks breaks (Bijec, Kolos x2)
const CARGO_WORDS := ["nepoškozený", "poškozený", "těžce poškozený", "zničený"]
var cargo_hp := CARGO_HP
var cargo_level := 0                  # every machine: what the HUD line says (from the host)
var convoy_saved := false
var _hold := CONVOY_HOLD
var _cargo_send := 0.0
var _cargo_blow_t := 0.0

func cargo_spots() -> Array:
	return map.get("cargo", [])

## Host, at spawn.
func _convoy_setup() -> void:
	_hold = CONVOY_HOLD + (60.0 if Game.veteran() else (-60.0 if Game.easy() else 0.0))
	if Game.cmd_arg("hold", "") != "":
		_hold = float(Game.cmd_arg("hold", "360"))
	waves_left = CONVOY_WAVES + (1 if Game.veteran() else 0)
	_wave_t = 70.0
	reinf_count = REINF_MAX         # (the waves are the reinforcements here - nothing on top of them)
	# the ambushers: they are at the trucks already, the team lands among them
	var rr := RandomNumberGenerator.new()
	rr.seed = Net.mission_seed + 41
	var c: Vector3 = map.get("convoy_at", map["evac"])
	for a in aliens():
		if rr.randf() < 0.5:
			a.lurk_at(c + Vector3(rr.randf_range(-6, 6), 0, rr.randf_range(-12, 12)))

## Host, every frame of the mission.
func _convoy_tick(delta: float) -> void:
	if convoy_saved or finished:
		return
	var left := _hold - t
	var mins := int(round(_hold / 60.0))
	for m in [[_hold - 1.0, "start", "Čáp pro náklad startuje. Budu u vás asi za %s. Držte ty náklaďáky." % ("minutu" if mins <= 1 else ("%d minuty" % mins if mins <= 4 else "%d minut" % mins))],
			[180.0, "m3", "Čáp: tři minuty. Vidím na obzoru světla, jste to vy?"],
			[60.0, "m1", "Čáp: minuta. Připravte náklad, spouštím háky."],
			[15.0, "s15", "Čáp: jsem nad lesem. Držte jim hlavy dole!"]]:
		if left <= float(m[0]) and (String(m[1]) == "start" or float(m[0]) < _hold - 20.0):
			_radio_once(String(m[1]), String(m[2]), 6.0)
	# waves from the dark (a breather when all are down, as at the base)
	if waves_left > 0 and left > 40.0:
		_wave_t -= delta
		if alive_aliens() == 0 and _wave_t > WAVE_BREATHER:
			_wave_t = WAVE_BREATHER
		if _wave_t <= 0.0:
			waves_left -= 1
			_wave_t = CONVOY_WAVE_GAP
			var rr := RandomNumberGenerator.new()
			rr.randomize()
			var n := 2 + maxi(0, roster().size() - 1) + (1 if Game.veteran() else (-1 if Game.easy() else 0))
			var from := _convoy_edge(rr)
			var crew := _crew(maxi(1, n), rr)
			for k in crew.size():
				spawn_alien(crew[k], _spawn_beside(from, 4.0, rr))
			hud_note.rpc("Z temnoty se ozývá další skupina.")
			_cargo_send = 0.0
	# they go for the cargo: whoever is not fighting walks to the trucks and breaks it open
	_cargo_send -= delta
	if _cargo_send <= 0.0:
		_cargo_send = 4.0
		var spots := cargo_spots()
		if not spots.is_empty():
			for a in aliens():
				if a.dead or a.husk or a.state == a.S.COMBAT or a.state == a.S.DRAG:
					continue
				var sp: Vector3 = spots[(int(String(a.name).hash()) & 0xffff) % spots.size()]
				if a.global_position.distance_to(sp) > 3.0:
					a.lurk_at(sp)
	var rate := 0.0
	var at := Vector3.ZERO
	for a in aliens():
		if a.dead or a.husk or a.state == a.S.COMBAT:
			continue
		for sp in cargo_spots():
			if a.global_position.distance_to(sp) < 3.4:
				rate += CARGO_PRY * (2.0 if String(a.race).begins_with("bijec") or a.race == "kolos" else 1.0)
				at = sp
				break
	if rate > 0.0:
		_cargo_hurt(rate * delta)
		_cargo_blow_t -= delta
		if _cargo_blow_t <= 0.0:
			_cargo_blow_t = 0.9
			_ambient.rpc("door_bash", at + Vector3(0, 1.0, 0), -4.0)
			noise(at, 18.0)
	if left <= 0.0:
		convoy_saved = true
		_cargo_lift.rpc()
		_radio_once("lift", "Čáp: náklad je na hácích, odlétám. Díky, chlapi. Teď zmizte i vy.", 7.0)
		_done_check()

## Host: a blast by the trucks hurts the cargo too.
func _cargo_blast(p: Vector3, radius: float, dmg: float) -> void:
	if mtype() != "convoy" or convoy_saved:
		return
	for sp in cargo_spots():
		var d: float = (sp as Vector3).distance_to(p)
		if d < radius + 1.5:
			_cargo_hurt(dmg * 0.12 * clampf(1.2 - d / (radius + 1.5), 0.2, 1.0))
			return

func _cargo_hurt(d: float) -> void:
	cargo_hp = maxf(0.0, cargo_hp - d)
	var lv := 0 if cargo_hp > 75.0 else (1 if cargo_hp > 40.0 else (2 if cargo_hp > 0.0 else 3))
	if lv != cargo_level:
		_cargo_state.rpc(lv)

@rpc("authority", "call_local", "reliable")
func _cargo_state(lv: int) -> void:
	var was := cargo_level
	cargo_level = lv
	if hud and lv > was and lv < 3:
		hud.message("Vetřelci se dostali k náklaďákům - náklad je %s!" % CARGO_WORDS[lv], 4.0)

## A point at the edge of the map, away from the convoy (the waves come from the woods).
func _convoy_edge(rr: RandomNumberGenerator) -> Vector3:
	var c: Vector3 = map.get("convoy_at", map["evac"])
	var s: float = map["size"]
	var best := Vector3(s / 2, 0.3, s - 4.0)
	var bd := -1.0
	for k in 10:
		var t2 := rr.randf_range(6.0, s - 6.0)
		var p: Vector3 = [Vector3(t2, 0.3, 5.0), Vector3(t2, 0.3, s - 5.0), Vector3(5.0, 0.3, t2), Vector3(s - 5.0, 0.3, t2)][rr.randi() % 4]
		var d := p.distance_to(c)
		for pl in players():
			d = minf(d, pl.global_position.distance_to(p) + 10.0)
		d += rr.randf_range(0.0, 15.0)        # (not always the same side)
		if d > bd:
			bd = d
			best = p
	return best

## Every machine: the Čáp comes in low over the convoy, hangs there and takes the cargo away.
@rpc("authority", "call_local", "reliable")
func _cargo_lift() -> void:
	convoy_saved = true
	var c: Vector3 = map.get("convoy_at", map["evac"])
	var h: Node3D = Game.model("heli")
	add_child(h)
	Game.ship_ramp(h, 0.0)
	var s: float = map["size"]
	h.global_position = Vector3(c.x, 40.0, -40.0)
	h.look_at(Vector3(c.x, 40.0, c.z), Vector3.UP)
	for rn in ["RotorF", "RotorR"]:
		var r: Node3D = h.find_child(rn, true, false)
		if r:
			var rt := create_tween().bind_node(r).set_loops()
			rt.tween_property(r, "rotation:y", TAU, 0.35).as_relative()
	var lamp := SpotLight3D.new()
	lamp.light_energy = 6.0
	lamp.spot_range = 40.0
	lamp.spot_angle = 22.0
	h.add_child(lamp)
	lamp.rotation.x = -PI / 2
	var ap := AudioStreamPlayer3D.new()
	ap.max_distance = 140.0
	ap.unit_size = 12.0
	h.add_child(ap)
	_loop_player(ap, "heli_flight", 0.0)
	var tw := create_tween()
	tw.tween_property(h, "global_position", c + Vector3(0, 13.0, 0), 7.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_interval(5.0)
	tw.tween_callback(func():
		for n in get_tree().get_nodes_in_group("cargo_crate"):
			if is_instance_valid(n):
				n.queue_free())
	tw.tween_property(h, "global_position", Vector3(c.x, 45.0, s + 60.0), 9.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_callback(h.queue_free)

## A place for one of a wave near the way in @e - only where it can really stand: on the floor,
## on the same side of the walls as the way in (a hatch is in a corner: up to 3 m off it put them
## behind the wall, out of reach - Ari had to climb over the rooms to get at them).
func _spawn_beside(e: Vector3, spread: float, rr: RandomNumberGenerator) -> Vector3:
	var ss := get_world_3d().direct_space_state
	var nm := get_world_3d().navigation_map
	for k in 12:
		var c := e + Vector3(rr.randf_range(-spread, spread), 0.3, rr.randf_range(-spread, spread))
		var up := Vector3(0, 0.9, 0)
		var q := PhysicsRayQueryParameters3D.create(e + up, c + up, Game.WORLD | Game.GLASS)
		if not ss.intersect_ray(q).is_empty():
			continue          # a wall (or a barrel) between it and the way in
		var qd := PhysicsRayQueryParameters3D.create(c + up, c + Vector3(0, -1.5, 0), Game.WORLD)
		if ss.intersect_ray(qd).is_empty():
			continue          # no floor under it
		var ball := SphereShape3D.new()
		ball.radius = 0.55
		var qp := PhysicsShapeQueryParameters3D.new()
		qp.shape = ball
		qp.transform = Transform3D(Basis(), c + up)
		qp.collision_mask = Game.WORLD | Game.GLASS | 4
		if not ss.intersect_shape(qp, 1).is_empty():
			continue          # too close to a wall, a barrel or another of them (pushed apart, one would go through the wall)
		var on := NavigationServer3D.map_get_closest_point(nm, c)
		if on != Vector3.ZERO and Vector2(on.x - c.x, on.z - c.z).length() > 0.8:
			continue          # off the paths: a nook nobody walks to
		return c
	return e + Vector3(rr.randf_range(-0.3, 0.3), 0.3, rr.randf_range(-0.3, 0.3))

## Our base attacked: the ways in (hangar hatch, lift shaft) that are far from the team. Not the
## one in the room they woke in, nor one they can see - nobody is shot in the back the moment the
## mission starts. (None far enough: the farthest one.)
const BASE_ENTRY_FAR := 20.0
func _base_entries_far(team: Array, entries: Array, los := true) -> Array:
	if entries.is_empty() or team.is_empty():
		return entries
	var ss := get_world_3d().direct_space_state
	var ok: Array = []
	var best: Vector3 = entries[0]
	var bd := -1.0
	for e in entries:
		var near := 1e9
		var seen := false
		for tp in team:
			var pos: Vector3 = tp.global_position if tp is Node3D else tp
			near = minf(near, pos.distance_to(e))
			var q := PhysicsRayQueryParameters3D.create(e + Vector3(0, 1.4, 0), pos + Vector3(0, 1.4, 0), Game.WORLD)
			if los and ss.intersect_ray(q).is_empty():
				seen = true
		if Game.autotest() != "": print("[BASE]   entry %s: %.1f m%s" % [str(e), near, " seen" if seen else ""])
		if near > bd:
			bd = near
			best = e
		if near >= BASE_ENTRY_FAR and not seen:
			ok.append(e)
	if Game.autotest() != "": print("[BASE] alien entries %d of %d far from the team (farthest %.1f m)" % [ok.size(), entries.size(), bd])
	return ok if not ok.is_empty() else [best]

## A point at the edge of the map, far from the team.
func _edge_point(rr: RandomNumberGenerator) -> Vector3:
	if not map.get("entries", []).is_empty():
		# inside our base: through the hangar hatch or down the lift shaft - one far from us
		var far := _base_entries_far(players().filter(func(pl): return not pl.downed), map["entries"])
		return far[rr.randi() % far.size()]
	var s: float = map["size"]
	var best := Vector3(s / 2, 0.3, s - 4)
	var bd := 0.0
	for k in 8:
		var e := rr.randi() % 4
		var t2 := rr.randf_range(6.0, s - 6.0)
		var p: Vector3 = [Vector3(t2, 0.3, 4.0), Vector3(t2, 0.3, s - 4.0), Vector3(4.0, 0.3, t2), Vector3(s - 4.0, 0.3, t2)][e]
		var near := 999.0
		for pl in players():
			near = minf(near, pl.global_position.distance_to(p))
		if near > bd:
			bd = near
			best = p
	return best

## Mission text for the HUD's objective line.
func objective_text() -> String:
	match mtype():
		"recovery":
			var nb: int = (Net.mission_params.get("bodies", []) as Array).size()
			if kits_left() == 0:
				return "Výstroj všech padlých máte. Odlet: Enter."
			return "Výstroj padlých: %d/%d (F u těla), pak do Kondoru." % [nb - kits_left(), nb]
		"rescue":
			var v := vip()
			if v == null:
				return ""
			if v.dead:
				return "%s je mrtvý." % vip_name
			if v.saved:
				return "%s je v Kondoru. Odlet: všichni Enter v lodi." % vip_name
			if v.st == v.C.FOLLOW:
				return "%s jde za tebou (zdraví %d/3) - do Kondoru!" % [vip_name, v.vip_hp]
			return "Najdi: %s (nouzový maják)" % vip_name
		"pilot":
			var v := vip()
			if v == null:
				return ""
			if v.dead:
				return "%s je mrtvý." % vip_name
			if v.saved:
				return "%s je v Kondoru. Odlet: všichni Enter v lodi." % vip_name
			if v.st == v.C.FOLLOW:
				return "%s jde za tebou (zdraví %d/3) - do Kondoru!" % [vip_name, v.vip_hp]
			return "Najdi pilota Sokola (spadl u vraku, maják nemá)."
		"sabotage":
			return "Majáky: zničeno %d/%d (drž F u majáku 3 s)" % [beacons.size() - beacons_left(), beacons.size()]
		"base":
			return "Obrana základny: vln zbývá %d, vetřelců %d" % [waves_left, alive_aliens()]
		"radar":
			if radar_on:
				return "Radar běží. Odlet: Enter."
			var lit := 0
			for b in beacons:
				if b.get("sub", false) and b["gone"]:
					lit += 1
			return ("Rozvodny: %d/3 (drž F 3 s u skříně)" % lit) if lit < 3 else "Proud je zpátky - zapni radar v domku pod věží."
		"quarantine":
			if beacons_left() == 0:
				return "Zdroj je zničený. Zdravé lidi do Kondoru, pak odlet (Enter)."
			return "Najdi zdroj nákazy v některém z domů a znič ho (drž F 3 s)."
		"bug":
			if bug_tagged:
				return "Štěnice je na trupu. Odlet: Enter."
			if bug_gone:
				return "Loď je pryč. Zpátky do Kondoru."
			return "Připevni štěnici na trup lodi (drž F 3 s u trupu). Nenech se vidět."
		"convoy":
			if convoy_saved:
				return "Náklad je pryč. Odlet: Enter."
			return "Konvoj: drž náklad do příletu vrtulníku. Náklad %s." % CARGO_WORDS[clampi(cargo_level, 0, CARGO_WORDS.size() - 1)]
	return ""

## Host: who killed one of their commanders this mission (they will remember him).
var officer_killers := []

# ---- the late war: night packs and reinforcements -------------------------------------------------
var _pack_t := 60.0
var _late_reinf_t := 0.0
var _reinf_waves := 0
## (0.72, Ari: "na velkých mapách hledat jednoho je peklo") reinforcements of any kind - the late ship,
## the terror supply ship, a Bijec officer's call, the sabotage beacons - land at most REINF_MAX times
## per mission. Host only (only the host spawns aliens), so the same for every player in co-op.
const REINF_MAX := 2
var reinf_count := 0
func reinf_ok() -> bool:
	return reinf_count < REINF_MAX
## Host: one more arrival of reinforcements, if any are left (false = none, do not spawn).
func reinf_take(what := "") -> bool:
	if reinf_count >= REINF_MAX:
		return false
	reinf_count += 1
	if Game.autotest() != "": print("[REINF] %s (%d/%d)" % [what, reinf_count, REINF_MAX])
	return true
var _supply_drops := 0
var _nem_done := false
## Host, every frame of a running mission.
func _late_tick(delta: float) -> void:
	var _pt := PerfLog.t0()
	_pl_late_tick(delta)
	PerfLog.took("mise._late_tick", _pt)

func _pl_late_tick(delta: float) -> void:
	if not multiplayer.is_server() or not started() or home() or mtype() in ["base", "mars"]:
		return
	if not _nem_done and t > 4.0:
		_nem_done = true
		_nemesis_start()
	AL.tick(self, delta)
	var late := clampf((float(Net.mission_params.get("day", 0.0)) - 15.0) / 90.0, 0.0, 1.0)
	if Game.cmd_arg("late", "") != "":
		late = float(Game.cmd_arg("late", "0"))
	# at night they hunt in packs: a few of the waiting ones close in on one mercenary together
	if phase() == "noc":
		_pack_t -= delta
		if _pack_t <= 0.0:
			_pack_t = randf_range(lerpf(110.0, 55.0, late), lerpf(160.0, 85.0, late))
			var ps := players().filter(func(p): return not p.dead and not p.downed)
			if not ps.is_empty():
				var prey: Node = ps[randi() % ps.size()]
				var n := 0
				var want := 2 + int(round(late * 2.0)) + maxi(0, roster().size() - 1)
				var near := aliens().filter(func(a): return not a.dead and not a.husk and a.state != a.S.COMBAT and a.state != a.S.DRAG \
					and a.global_position.distance_to(prey.global_position) < 70.0)
				near.sort_custom(func(a, b): return a.global_position.distance_to(prey.global_position) < b.global_position.distance_to(prey.global_position))
				for a in near:
					if n >= want:
						break
					a.stalk(prey)
					n += 1
				if n >= 2 and Game.autotest() != "": print("[LATE] night pack of %d after %s" % [n, prey.display_name])
	# terror: the supply ship over the town makes good their losses - while its holds last
	if mtype() == "terror" and _supply_drops < 2 and aliens_total > 0 and alive_aliens() <= aliens_total / 2 and reinf_take("supply"):
		_supply_drops += 1
		var g2: Dictionary = GROUPS.get(crew_group, GROUPS.values()[0])
		var rng2 := RandomNumberGenerator.new()
		rng2.seed = Net.mission_seed + 700 + _supply_drops
		var at2: Vector3 = _far_point(rng2, 35.0)
		var n2 := 2 + maxi(0, roster().size() - 1)
		var who2 := []
		for i2 in n2:
			who2.append(String(g2["soldier"]))
		reinf_drop(at2, who2, rng2)
		if Game.autotest() != "": print("[TERROR] supply drop %d (%d)" % [_supply_drops, n2])
	# took too long: another ship drops more of them (the later in the war, the sooner)
	_late_reinf_t += delta
	var first := lerpf(600.0, 360.0, late)
	if _reinf_waves < REINF_MAX and _late_reinf_t >= first + _reinf_waves * lerpf(300.0, 200.0, late) and reinf_take("ship"):
		_reinf_waves += 1
		var g: Dictionary = GROUPS.get(crew_group, GROUPS.values()[0])
		# (2026-11-26) how far the war is for this race (a race that came late sends no officer at once)
		var rl := late if Game.cmd_arg("late", "") != "" else float(AlienScript.threat(String(g["soldier"]))["late"])
		var cnt := 2 + int(round(rl)) + maxi(0, roster().size() - 1)
		var rng := RandomNumberGenerator.new()
		rng.seed = Net.mission_seed + 500 + _reinf_waves
		var at: Vector3 = _far_point(rng, 40.0)
		var who := []
		for i in cnt:
			who.append(String(g["officer"] if i == 0 and rl > 0.5 else g["soldier"]))
		reinf_drop(at, who, rng)
		hud_note.rpc("RADAR: další loď shazuje posily (%d). Zdržujete se - pospěšte!" % cnt)
		if Game.autotest() != "": print("[LATE] reinforcements %d (wave %d)" % [cnt, _reinf_waves])

# ---- (2026-11-26 Ari) reinforcements you can see coming: a ship flies in, a long beam of light
# down to the ground, they come down it, the ship flies off. Everyone sees the same (rpc).
const DROP_IN := 5.0          # the ship flies in
const DROP_BEAM := 1.2        # the beam lights up ... and after this long they stand on the ground
const DROP_HOLD := 3.0        # the beam stays on
const DROP_OUT := 5.0         # the ship flies off
const DROP_ALT := 30.0
var _drops_pending := 0
var drops_seen := 0           # (tests) drop effects played on this machine

## Host: send @a races down a beam at @a at (they appear when the beam has reached the ground).
func reinf_drop(at: Vector3, races: Array, rng: RandomNumberGenerator) -> void:
	if not multiplayer.is_server():
		return
	at = free_spot(at)
	var spots := []
	for r in races:
		spots.append(free_spot(at + Vector3(rng.randf_range(-2.5, 2.5), 0.3, rng.randf_range(-2.5, 2.5))))
	var from := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized()
	if from == Vector3.ZERO:
		from = Vector3.FORWARD
	_drop_fx.rpc(at, from)
	_drops_pending += races.size()
	get_tree().create_timer(DROP_IN + DROP_BEAM).timeout.connect(func():
		if not is_instance_valid(self):
			return
		if finished:
			_drops_pending = maxi(0, _drops_pending - races.size())
			return
		# (2026-11-27) one after another down the beam, not all in one frame: every alien built costs
		# each machine 10-25 ms, five at once made the stall everybody saw when the ship landed
		_drop_one(races, spots, 0))

func _drop_one(races: Array, spots: Array, i: int) -> void:
	if not is_instance_valid(self) or i >= races.size():
		return
	_drops_pending = maxi(0, _drops_pending - 1)     # (it counts as alive till it is here)
	if finished:
		_drops_pending = maxi(0, _drops_pending - (races.size() - i - 1))
		return
	spawn_alien(String(races[i]), spots[i])
	if i + 1 < races.size():
		get_tree().create_timer(DROP_STAGGER).timeout.connect(func():
			if is_instance_valid(self):
				_drop_one(races, spots, i + 1))
const DROP_STAGGER := 0.18

@rpc("authority", "call_local", "reliable")
func _drop_fx(at: Vector3, from: Vector3) -> void:
	drops_seen += 1
	var root := Node3D.new()
	root.name = "ReinfDrop"
	add_child(root)
	var ship := Node3D.new()
	root.add_child(ship)
	var m: Node3D = Game.model("ufo_scout")
	if m:
		ship.add_child(m)
		m.scale = Vector3.ONE * 1.4
	var hover := at + Vector3(0, DROP_ALT, 0)
	var start := hover + from * 260.0 + Vector3(0, 40.0, 0)
	ship.global_position = start
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(0.6, 1.0, 0.7)
	lamp.light_energy = 3.0
	lamp.omni_range = 18.0
	lamp.shadow_enabled = false
	ship.add_child(lamp)
	lamp.position = Vector3(0, -2.0, 0)
	var snd := AudioStreamPlayer3D.new()
	snd.stream = load("res://assets/sounds/ufo_engine.wav") if ResourceLoader.exists("res://assets/sounds/ufo_engine.wav") else null
	snd.unit_size = 40.0
	snd.max_distance = 400.0
	snd.volume_db = 6.0
	ship.add_child(snd)
	if snd.stream:
		snd.play()
	# the beam: a long cone of light from the belly to the ground
	var beam := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.1
	cm.bottom_radius = 3.4
	cm.height = DROP_ALT - 1.5
	cm.radial_segments = 24
	cm.cap_top = false
	cm.cap_bottom = false
	beam.mesh = cm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_fog = true
	mat.albedo_color = Color(0.45, 1.0, 0.6, 0.0)
	beam.material_override = mat
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(beam)
	beam.global_position = at + Vector3(0, (DROP_ALT - 1.5) / 2.0, 0)
	var spot := SpotLight3D.new()
	spot.light_color = Color(0.55, 1.0, 0.65)
	spot.light_energy = 0.0
	spot.spot_range = DROP_ALT + 6.0
	spot.spot_angle = 9.0
	spot.shadow_enabled = false
	root.add_child(spot)
	spot.global_position = hover + Vector3(0, -1.0, 0)
	spot.rotation = Vector3(-PI / 2.0, 0, 0)
	var tw := create_tween().bind_node(root)
	tw.tween_property(ship, "global_position", hover, DROP_IN).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.33, 0.5)
	tw.parallel().tween_property(spot, "light_energy", 6.0, 0.5)
	tw.tween_interval(DROP_BEAM - 0.5 + DROP_HOLD)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.6)
	tw.parallel().tween_property(spot, "light_energy", 0.0, 0.6)
	tw.tween_property(ship, "global_position", hover - from * 300.0 + Vector3(0, 90.0, 0), DROP_OUT).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_callback(root.queue_free)

# ---- (2026-11-27, Ari) the ship that comes for the last alien (alien_last.gd): it flies in, hangs
# over the spot with its beam down and the engine going, until the host sends it off. Every machine.
var escaped := 0              # aliens that got away aboard (every machine: quality() counts them)
var _pick_root: Node3D = null
var pickups_seen := 0         # (tests)

@rpc("authority", "call_local", "reliable")
func _pickup_fx(at: Vector3, from: Vector3) -> void:
	pickups_seen += 1
	if is_instance_valid(_pick_root):
		_pick_root.queue_free()
	var root := Node3D.new()
	root.name = "LastPickup"
	add_child(root)
	_pick_root = root
	var ship := Node3D.new()
	ship.name = "Ship"
	root.add_child(ship)
	var m: Node3D = Game.model("ufo_scout")
	if m:
		ship.add_child(m)
		m.scale = Vector3.ONE * 1.4
	var hover := at + Vector3(0, DROP_ALT, 0)
	ship.global_position = hover + from * 260.0 + Vector3(0, 40.0, 0)
	root.set_meta("hover", hover)
	root.set_meta("from", from)
	var lamp := OmniLight3D.new()
	lamp.light_color = Color(0.6, 1.0, 0.7)
	lamp.light_energy = 3.0
	lamp.omni_range = 18.0
	lamp.shadow_enabled = false
	ship.add_child(lamp)
	lamp.position = Vector3(0, -2.0, 0)
	var snd := AudioStreamPlayer3D.new()
	snd.stream = Game.sound("ufo_engine")
	snd.unit_size = 40.0
	snd.max_distance = 400.0
	snd.volume_db = 6.0
	snd.bus = "SFX"
	ship.add_child(snd)
	if snd.stream:
		snd.play()
		snd.finished.connect(func(): if is_instance_valid(snd) and snd.is_inside_tree(): snd.play())
	var beam := MeshInstance3D.new()
	beam.name = "Beam"
	var cm := CylinderMesh.new()
	cm.top_radius = 1.1
	cm.bottom_radius = 3.4
	cm.height = DROP_ALT - 1.5
	cm.radial_segments = 24
	cm.cap_top = false
	cm.cap_bottom = false
	beam.mesh = cm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_fog = true
	mat.albedo_color = Color(0.45, 1.0, 0.6, 0.0)
	beam.material_override = mat
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(beam)
	beam.global_position = at + Vector3(0, (DROP_ALT - 1.5) / 2.0, 0)
	var spot := SpotLight3D.new()
	spot.light_color = Color(0.55, 1.0, 0.65)
	spot.light_energy = 0.0
	spot.spot_range = DROP_ALT + 6.0
	spot.spot_angle = 9.0
	spot.shadow_enabled = false
	root.add_child(spot)
	spot.global_position = hover + Vector3(0, -1.0, 0)
	spot.rotation = Vector3(-PI / 2.0, 0, 0)
	root.set_meta("mat", mat)
	root.set_meta("spot", spot)
	var tw := create_tween().bind_node(root)
	tw.tween_property(ship, "global_position", hover, DROP_IN).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.33, 0.5)
	tw.parallel().tween_property(spot, "light_energy", 6.0, 0.5)

## Every machine: the ship flies over to a new spot (its alien got stuck on the way), the beam goes with it.
@rpc("authority", "call_local", "reliable")
func _pickup_move(at: Vector3) -> void:
	var root := _pick_root
	if not is_instance_valid(root):
		return
	var ship: Node3D = root.get_node_or_null("Ship")
	var beam: Node3D = root.get_node_or_null("Beam")
	var mat: StandardMaterial3D = root.get_meta("mat")
	var spot: SpotLight3D = root.get_meta("spot")
	var hover := at + Vector3(0, DROP_ALT, 0)
	root.set_meta("hover", hover)
	var tw := create_tween().bind_node(root)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.4)
	tw.parallel().tween_property(spot, "light_energy", 0.0, 0.4)
	if ship:
		tw.tween_property(ship, "global_position", hover, 3.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func():
		if beam:
			beam.global_position = at + Vector3(0, (DROP_ALT - 1.5) / 2.0, 0)
		spot.global_position = hover + Vector3(0, -1.0, 0))
	tw.tween_property(mat, "albedo_color:a", 0.33, 0.5)
	tw.parallel().tween_property(spot, "light_energy", 6.0, 0.5)

## Every machine: the ship flies off (with the alien aboard, or without it).
@rpc("authority", "call_local", "reliable")
func _pickup_leave() -> void:
	var root := _pick_root
	_pick_root = null
	if not is_instance_valid(root):
		return
	var ship: Node3D = root.get_node_or_null("Ship")
	var mat: StandardMaterial3D = root.get_meta("mat")
	var spot: SpotLight3D = root.get_meta("spot")
	var hover: Vector3 = root.get_meta("hover")
	var from: Vector3 = root.get_meta("from")
	var tw := create_tween().bind_node(root)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.6)
	tw.parallel().tween_property(spot, "light_energy", 0.0, 0.6)
	if ship:
		tw.tween_property(ship, "global_position", hover - from * 300.0 + Vector3(0, 90.0, 0), DROP_OUT).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_callback(root.queue_free)

## Every machine: the last alien got away aboard (a fact the team saw - no hint).
@rpc("authority", "call_local", "reliable")
func _escaped_fx(_race: String) -> void:
	escaped += 1
	if hud:
		hud.message("Poslední vetřelec unikl paprskem na palubu lodi.", 5.0)

## Host, at the start: the marked ones learn they are hunted; some aliens go straight for them.
func _nemesis_start() -> void:
	var names: Array = Net.mission_params.get("nemesis", [])
	if names.is_empty():
		return
	for p in players():
		if p.display_name in names:
			p.hunted_note.rpc_id(p.get_multiplayer_authority())
			var hunters := aliens().filter(func(a): return not a.dead and (a.R.has("guns") or a.tac in ["grey", "levit", "soldier", "hunter"]))
			hunters.shuffle()
			for a in hunters.slice(0, 1 + int(hunters.size() / 3)):
				a.nemesis = p

## Host: what each mercenary took on board (lost with the Kondor if the whole team falls).
var kits := {}
var kits_now := {}        # host: what each one carries now (reported every few seconds)
var kits_locker := {}     # host: how much of each kit came from the merc's own locker
var _claimed := {}        # host: armory pieces already taken by the team
@rpc("any_peer", "call_local", "reliable")
func report_kit(ids: Array, from_locker := {}) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	id = id if id != 0 else 1
	# the armory is one for the whole team: what is over its stock stays at the base
	var allot: Dictionary = Net.mission_params.get("allot", {})
	var armory: Dictionary = Net.mission_params.get("armory", {})
	var cnt := {}
	for i in ids:
		cnt[i] = int(cnt.get(i, 0)) + 1
	var strip := {}
	if Net.mission_params.has("allot"):
		for i in cnt:
			var need := maxi(0, int(cnt[i]) - int(allot.get(i, 0)) - int(from_locker.get(i, 0)))
			var free := maxi(0, int(armory.get(i, 0)) - int(_claimed.get(i, 0)))
			var take := mini(need, free)
			_claimed[i] = int(_claimed.get(i, 0)) + take
			if need > take:
				strip[i] = need - take
	var kept := ids.duplicate()
	for i in strip:
		for k in int(strip[i]):
			kept.erase(i)
	kits[id] = kept
	kits_now[id] = kept
	kits_locker[id] = from_locker
	if not strip.is_empty():
		var pl: Node = actors.get_node_or_null("P%d" % id)
		if pl:
			pl.kit_strip.rpc_id(id, strip)

@rpc("any_peer", "call_local", "reliable")
func report_kit_now(ids: Array) -> void:
	if multiplayer.is_server():
		var id := multiplayer.get_remote_sender_id()
		kits_now[id if id != 0 else 1] = ids

## Host, at the end: what each one lost - {peer: {item: n}}. Home alive (won or not): what he used
## up or left lying; left behind (dead, down outside): everything he took (it stays out there).
func gear_lost(success: bool) -> Dictionary:
	var out := {}
	var spare := {}
	# (Ari 2026-11-27) a mission won: turrets still standing go home with whoever set them down;
	# failed (fled or wiped): they stay out there and are lost. A destroyed one is lost either way.
	var standing := sentries_home(success)
	for peer in kits:
		var pl: Node = actors.get_node_or_null("P%d" % peer)
		# (0.7x, Ari: "odletí bez úspěchu a věci se vytratí") who flies home alive brings back what
		# he still carries, won or lost; only who stays out there (dead, left lying) loses it all
		var home: bool = (pl != null and not left_behind(pl)) or _out_safe.has(peer)
		# (Ari 2026-11-26) a mission won: who fell there loses nothing either - the team takes his
		# kit home (what he carried when he fell; a deserter's body is gone, so not his)
		if success and pl != null and left_behind(pl):
			home = true
		var now: Array = []
		if home:
			now = (kits_now.get(peer, []) as Array).duplicate()
			for k in int(standing.get(peer, 0)):
				now.append("sentry")
		var lost := {}
		for i in kits[peer]:
			if i in now:
				now.erase(i)
			else:
				lost[i] = int(lost.get(i, 0)) + 1
		out[peer] = lost
		# (0.72.8, Ari: "zásobníky mizí a objevují se") what he carries home on top of his own kit -
		# a magazine a teammate passed him, or one picked up off the ground - is not lost to the team
		for i in now:
			if Game.ITEMS.has(i):
				spare[i] = int(spare.get(i, 0)) + 1
	# (Ari 2026-11-27: "přepis předmětů po misi funguje divně") a won mission: our own things lying
	# on the ground (a rifle dropped in panic at the Ohař's roar, a gun put down) are picked up on the
	# way to the transport - the field is ours. Alien guns on the ground: _loot; packs: the pot.
	if success:
		for pid in pickups:
			var iid := String((pickups[pid]["item"] as Dictionary).get("id", ""))
			if iid == "" or iid == "fallen_kit" or not Game.ITEMS.has(iid):
				continue
			if Game.ITEMS[iid]["type"] == "salvage" or Game.ITEMS[iid].get("alien", false):
				continue
			spare[iid] = int(spare.get(iid, 0)) + 1
	# the spares cover the same things missing from someone else's kit (a hand-over is no loss)
	for peer in out:
		var lost: Dictionary = out[peer]
		for i in lost.keys():
			var cover := mini(int(lost[i]), int(spare.get(i, 0)))
			if cover > 0:
				spare[i] = int(spare[i]) - cover
				lost[i] = int(lost[i]) - cover
				if int(lost[i]) <= 0:
					lost.erase(i)
	# (2026-11-27) what is still over: found out there - an alien gun carried home is loot (for the
	# laboratory / the market, see _end), anything else of ours goes to the armory
	gear_found = {}
	for i in spare:
		if int(spare[i]) > 0:
			gear_found[i] = int(spare[i])
	return out
var gear_found := {}      # host: {item: n} brought home over the team's kits (gear_lost)

## A short line for everybody (the Brain calling its guards...).
@rpc("authority", "call_local", "reliable")
func hud_note(t: String) -> void:
	if hud:
		hud.message(t, 3.0)

func _on_note(t: String) -> void:
	if hud:
		hud.message(t, 3.0)

func _on_peer_left(id: int) -> void:
	if multiplayer.is_server() and not go:
		ready_ids.erase(id)
		_ready_state.call_deferred()
	var n := actors.get_node_or_null("P%d" % id)
	if n and multiplayer.is_server():
		n.queue_free()
	hud.message("Hráč se odpojil.", 3.0)
