extends Node
## Networking: one player hosts (ENet), up to three join. Solo play uses the
## same code with the offline peer (we are the "server" then).

signal roster_changed
signal connected_ok
signal connection_failed(reason: String)
signal mission_started
signal blocked(why: String)

const PORT := 7777
const MAX_PLAYERS := 4

## peer id -> {"name": ..., "merc": {...}}
var roster := {}
## (0.72.x, Ari: "když se někdo opožděně připojí na misi, hra ho vezme, jako by tam byl") who went
## into the running mission: the roster frozen at _start on every machine. A friend who joins the
## lobby while the others are already out there is in `roster` (next mission), not in this one.
var mission_roster := {}
var mission_seed := 0
var mission_difficulty := "normal"

func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func(): connection_failed.emit("Nepodařilo se připojit."))
	# (0.61) only the same version of the game plays together: the players say their versions
	# before anything else goes over the line (see _auth)
	var sm := multiplayer as SceneMultiplayer
	sm.auth_callback = _auth
	sm.auth_timeout = 8.0
	sm.peer_authenticating.connect(_on_authenticating)
	sm.peer_authentication_failed.connect(_on_auth_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)
	add_child(preload("res://scripts/lobby_voice.gd").new())
	var tm := Timer.new()
	tm.wait_time = 2.0
	tm.autostart = true
	tm.timeout.connect(func():
		_watch_link()
		# (0.72.13) the peer has dropped but is not closed yet (the host quit): is_server() would error every 2 s
		if is_online() and multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
			return
		var sc := get_tree().current_scene
		if multiplayer.is_server() and is_online() and Campaign.active and sc and (sc.name != "Mission" or in_own_base()):
			broadcast_team()
		report_claim())
	add_child(tm)
	# (0.7x) the armory changed on the host (a purchase, a delivery, the workshop, the end of a mission):
	# the others get it at once, not up to two seconds later
	Campaign.changed.connect(_stock_dirty)
	var lt := Timer.new()
	lt.wait_time = 1.0
	lt.autostart = true
	lt.timeout.connect(_link_tick)
	add_child(lt)

## A client whose connection died without a word (a long load, a hiccup on the line): ENet stays
## "not connected" and every message fails - thousands of errors and a broken game. Notice it and
## go back to the menu properly.
func _watch_link() -> void:
	var peer := multiplayer.multiplayer_peer
	# (0.72.13) status first: is_server() on a dropped peer errors; a hosting peer never reports
	# DISCONNECTED, so this is a client whose host went away
	if peer is ENetMultiplayerPeer and not roster.is_empty() and peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
		_on_server_gone()
		back_to_menu()

## Long scene loads (building a map, the first shaders) must not cut a friend off: generous timeouts.
func _patient(peer: ENetMultiplayerPeer, id: int) -> void:
	var p := peer.get_peer(id)
	if p:
		p.set_timeout(64, 30000, 90000)
		# (0.70) ENet "throttles" a line whose round trip wobbles by throwing away unreliable
		# packets at random - over Radmin / Wi-Fi that was the voice breaking up and other players
		# jumping. The game sends little now (30 updates a second), so never throttle.
		if Game.cmd_arg("throttle", "") == "":
			p.throttle_configure(5000, 32, 0)

## The version check (0.61). Different versions of the game do not understand each other's
## messages (the calls are numbered by the scripts, the synced values listed by them): with
## a mismatch the host got thousands of broken packets and games fell. So before a peer counts as
## connected (no call, no sync yet), both say "EB <version>" and go on only if it is the same.
## An older host or client that does not know this says nothing: the wait runs out and the
## connection is closed with a word on why.
func _ver() -> String:
	return Game.cmd_arg("fakever", Game.VERSION_NUM) if Game.autotest() != "" else Game.VERSION_NUM     # (the test plays an other version)

func _on_authenticating(id: int) -> void:
	(multiplayer as SceneMultiplayer).send_auth(id, ("EB " + _ver()).to_utf8_buffer())

func _auth(id: int, data: PackedByteArray) -> void:
	var sm := multiplayer as SceneMultiplayer
	var said := data.get_string_from_utf8()
	var theirs := said.substr(3) if said.begins_with("EB ") else "?"
	if theirs == _ver():
		sm.complete_auth(id)
		return
	if multiplayer.is_server():
		_ver_refused[id] = true
		note.emit("Hráč s jinou verzí hry (%s) se nemohl připojit - ty máš %s." % [theirs, _ver()])
		if Game.autotest() != "": print("[NET] refused version %s (mine %s)" % [theirs, _ver()])
		# (a moment for it to read our version and say why itself)
		get_tree().create_timer(1.5).timeout.connect(func():
			if sm.get_authenticating_peers().has(id):
				sm.disconnect_peer(id))
	else:
		_version_why = "Hostitel má jinou verzi hry (%s), ty máš %s. Spolu hrát jde jen se stejnou verzí - aktualizujte hru oba na nejnovější." % [theirs, _ver()]
		_version_fail.call_deferred()

var _version_why := ""
var _ver_refused := {}       # host: peers already told off for their version (one note is enough)
func _on_auth_failed(id: int) -> void:
	if multiplayer.is_server():
		if _ver_refused.erase(id):
			return
		note.emit("Hráč se nepřipojil: nejspíš má starší verzi hry (ty máš %s)." % _ver())
		if Game.autotest() != "": print("[NET] peer %d gave no version (mine %s)" % [id, _ver()])
		return
	if _version_why == "":
		_version_why = "Hostitel neodpověděl na kontrolu verze - nejspíš má starší verzi hry (ty máš %s). Spolu hrát jde jen se stejnou verzí - aktualizujte hru oba na nejnovější." % _ver()
	_version_fail.call_deferred()

func _version_fail() -> void:
	if _version_why == "":
		return
	var why := _version_why
	_version_why = ""
	if Game.autotest() != "": print("[NET] version refused: %s" % why)
	close()
	var sc := get_tree().current_scene
	if sc == null or sc.name == "Main":
		connection_failed.emit(why)
	else:
		drop_reason = why
		back_to_menu()

## Host: is the team out on a mission right now (not a base walk of one's own)?
func in_battle() -> bool:
	var sc := get_tree().current_scene
	return sc != null and sc.name == "Mission" and sc.has_method("local") and not sc.local() and not bool(sc.get("finished"))

## (0.72.x) Host: these did not make it into the mission (never loaded it): out of its roster everywhere.
@rpc("authority", "call_local", "reliable")
func _mission_drop(ids: Array) -> void:
	for id in ids:
		mission_roster.erase(int(id))

## (0.72.x) Host: one who was left out because his loading took too long is in after all.
@rpc("authority", "call_local", "reliable")
func _mission_add(id: int, entry: Dictionary) -> void:
	mission_roster[id] = entry

func is_online() -> bool:
	if multiplayer == null:   # (0.72.9) the tree is already going away (perf log summary at exit)
		return false
	return not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)

func play_solo() -> void:
	close()
	roster = {1: {"name": Game.merc["name"], "merc": Game.merc}}

func host(port := PORT) -> String:
	close()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PLAYERS - 1)
	if err != OK:
		return "Port %d je obsazený nebo blokovaný." % port
	multiplayer.multiplayer_peer = peer
	roster = {1: {"name": Game.merc["name"], "merc": Game.merc}}
	roster_changed.emit()
	return ""

func join(ip: String, port := PORT) -> String:
	close()
	_kick_why = ""
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, port)
	if err != OK:
		return "Nelze se připojit na %s." % ip
	multiplayer.multiplayer_peer = peer
	return ""

func close() -> void:
	if multiplayer.multiplayer_peer and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	scene_cmd = ""
	roster = {}
	mission_roster = {}
	wallets = {}
	link = {}
	ready_peers = {}
	ready_wait = ""
	claims = {}
	_claim_sent = {}
	if Campaign.viewer:
		Campaign.viewer = false
		Campaign.data = {}

func _on_connected() -> void:
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		_patient(multiplayer.multiplayer_peer, 1)
	Game.merc["sick"] = Game.heal_days_left(Game.merc)
	_register.rpc_id(1, Game.merc)
	connected_ok.emit()

func _on_peer_connected(id: int) -> void:
	if multiplayer.is_server() and multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		_patient(multiplayer.multiplayer_peer, id)
		# sent away a moment ago: not back in so soon
		var addr := _addr(id)
		if _banned.has(addr) and Time.get_ticks_msec() < int(_banned[addr]):
			_refused[id] = true
			var mins := ceili((int(_banned[addr]) - Time.get_ticks_msec()) / 60000.0)
			_kicked.rpc_id(id, "Hostitel tě před chvílí vyhodil. Znovu se připojit můžeš za %d min." % mins)
			_cut.call_deferred(id)

func _on_peer_disconnected(id: int) -> void:
	_refused.erase(id)
	if multiplayer.is_server() and claims.erase(id):
		_claims.rpc(claims)
	link.erase(id)
	if multiplayer.is_server() and ready_peers.erase(id):
		_ready_state.rpc(ready_peers, ready_wait)
	if multiplayer.is_server() and roster.has(id):
		_note.rpc("%s odešel ze hry." % roster[id]["name"])
	mission_roster.erase(id)
	if roster.erase(id):
		roster_changed.emit()
		if multiplayer.is_server():
			_set_roster.rpc(roster)

func _on_server_gone() -> void:
	var why := _kick_why if _kick_why != "" else "Hostitel ukončil hru."
	_kick_why = ""
	close()
	var sc := get_tree().current_scene
	if sc == null or sc.name == "Main":
		connection_failed.emit(why)
	else:
		# on the host's globe or walking our base copy: back to the menu, which says why
		drop_reason = why
		back_to_menu()

@rpc("any_peer", "reliable")
func _register(merc: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if _refused.has(id):
		return
	var fresh := not roster.has(id)
	if Campaign.active:
		# the campaign's mercenaries are kept by the host: an older copy on the client is replaced,
		# and his own locker is the one of this campaign (Game.gear_to)
		var kept := Campaign.keep_merc(merc)
		if kept != merc:
			_adopt_merc.rpc_id(id, kept, adopt_why(merc, kept))
			merc = kept
	roster[id] = {"name": str(merc.get("name", "Voják")), "merc": merc}
	if fresh:
		_note.rpc("%s se připojil ke hře (%d/%d)." % [roster[id]["name"], roster.size(), MAX_PLAYERS])
		if in_battle():
			_note.rpc_id(id, "Tým je právě na misi. Přidáš se k další - počkej, až se vrátí.")
	wallets[id] = int(merc.get("money", 0))
	_set_roster.rpc(roster)
	roster_changed.emit()
	broadcast_team()

## What the client is told when the host's record of his soldier differs from his own copy.
static func adopt_why(mine: Dictionary, kept: Dictionary) -> String:
	var who := str(kept.get("name", "?"))
	if int(mine.get("missions", 0)) != int(kept.get("missions", 0)) or int(mine.get("xp", 0)) != int(kept.get("xp", 0)):
		return "Hostitel má v kampani novější záznam o vojákovi %s - používáš ten." % who
	if mine.get("locker", {}) != kept.get("locker", {}):
		return "Osobní sklad vojáka %s patří ke kampani: tady má jen věci koupené v této kampani, ostatní na něj čekají v jeho kampaních." % who
	return ""

## Client: the host's campaign has a newer record of this mercenary - play that one.
@rpc("authority", "reliable")
func _adopt_merc(m: Dictionary, why := "") -> void:
	m["money"] = int(Game.merc.get("money", m.get("money", 0)))    # (the purse stays ours)
	Game.merc = m
	Game.save_merc()
	if why != "":
		note.emit(why)

## (0.7x) Host: the campaign has just been loaded or founded while friends are connected (they joined
## before it ran - their own copies were taken as they were): check every soldier against the record now.
func recheck_mercs() -> void:
	if not multiplayer.is_server() or not Campaign.active or not is_online():
		return
	for id in roster.keys():
		if id == 1:
			continue
		var m: Dictionary = roster[id].get("merc", {})
		if m.is_empty():
			continue
		var kept := Campaign.keep_merc(m)
		if kept != m:
			roster[id]["merc"] = kept
			_adopt_merc.rpc_id(id, kept, adopt_why(m, kept))
	if roster.has(1):
		roster[1] = {"name": Game.merc["name"], "merc": Game.merc}
		Campaign.keep_merc(Game.merc)
	_set_roster.rpc(roster)

@rpc("authority", "call_local", "reliable")
func _set_roster(r: Dictionary) -> void:
	roster = r
	roster_changed.emit()

var mission_params := {}   # campaign mission (type, biome, night, stash...) or empty for a quick mission
var last_result := ""      # shown on the globe when the team comes back

## Host: everybody into the mission (same seed = same random map everywhere).
func start_mission(params := {}) -> bool:
	if not multiplayer.is_server():
		return false
	if params.has("cid"):
		var sick := sick_in_team()
		if not sick.is_empty():
			blocked.emit("Na marodce: %s.\nZraněný voják nemůže na misi, dokud neuplyne doba léčení (herní čas). Hráč si může vybrat jiného ze svých vojáků v \"Můj voják\"." % ", ".join(sick))
			return false
	var s := Game.seed_override if Game.seed_override >= 0 else randi() % 1000000
	if params.has("seed") and Game.seed_override < 0:
		s = int(params["seed"])
	var diff: String = Campaign.difficulty() if Campaign.active and params.has("cid") else Game.difficulty
	if Game.autotest() != "": print("[NET] start_mission -> _start.rpc to %s" % [multiplayer.get_peers()])
	_start.rpc(s, diff, params, Game.friendly_fire)
	return true

var friendly_fire := true
@rpc("authority", "call_local", "reliable")
func _start(s: int, diff := "normal", params := {}, ff := true) -> void:
	_ready_reset()
	if not params.has("local") and String(params.get("type", "")) != "home":
		claims = {}
		_claim_sent = {}
	if Game.autotest() != "": print("[NET] _start received (server %s)" % multiplayer.is_server())
	friendly_fire = ff
	mission_seed = s
	mission_difficulty = diff
	mission_params = params
	if not params.has("local"):
		mission_roster = roster.duplicate(true)
	var real := params.has("cid") and String(params.get("type", "")) != "home"
	if real and multiplayer.is_server() and Campaign.active:
		Campaign.mission_begun(int(params.get("id", -1)))
	if real and not Game.skirmish and Game.autotest() == "":
		Game.mission_out(true)      # (0.57) until the mission's end: a crash on the way counts as missing
	mission_started.emit()
	if String(params.get("type", "")) == "home":
		_scene_cmd("res://scenes/Mission.tscn", "Výtah do základny", true)
	else:
		_scene_cmd("res://scenes/Mission.tscn")

## (2026-12-06, Ari: "hostitel byl už v boji se stíhačkou a my byli na globusu pořád") the scene the host
## has just sent everybody into. Until it is loaded no local way back (the end of the last air fight
## with its crash camera, the menu, the globe) may take its place: the old fight's _finish used to wipe
## the new params and change to Main after the host's start had arrived, and the client stayed behind.
var scene_cmd := ""
var scene_cmd_ms := 0
func _scene_cmd(path: String, what := "", short := false) -> void:
	scene_cmd = path
	scene_cmd_ms = Time.get_ticks_msec()
	Game.load_scene(path, what, short)

## Is a scene ordered by the host still on its way here? (a stale order counts 60 s at most)
func scene_ordered() -> bool:
	if Game.cmd_arg("noorder", "0") == "1":
		return false
	if scene_cmd != "" and Time.get_ticks_msec() - scene_cmd_ms > 60000:
		scene_cmd = ""
	return scene_cmd != ""

func race_result(want: String) -> void:
	var sc := get_tree().current_scene
	print("RESULT escrace want %s scene %s loads %s" % [want, sc.name if sc else "-", ",".join(Game.loads_done)])
	get_tree().quit()

## Host: everybody into the air fight (pilots fly, the rest watch from the host's wing).
func start_intercept(params: Dictionary) -> void:
	if multiplayer.is_server():
		_start_intercept.rpc(params)

@rpc("authority", "call_local", "reliable")
func _start_intercept(params: Dictionary) -> void:
	_ready_reset()
	mission_params = params
	_scene_cmd("res://scenes/Intercept.tscn")

## Host: everybody into the escort fight (the transport was jumped on the way).
func start_escort(params: Dictionary) -> void:
	if multiplayer.is_server():
		_start_escort.rpc(params)

@rpc("authority", "call_local", "reliable")
func _start_escort(params: Dictionary) -> void:
	_ready_reset()
	mission_params = params
	# (2026-11-29) the space battle before Mars is an escort in its own scene
	_scene_cmd(String(params.get("scene", "res://scenes/Escort.tscn")))

## Down into the base alone (own copy, offline branch) while the others stay on the globe.
## (0.7x, Ari: "z glóbu, aby kluci mohli ven i dovnitř, mezitím co budou čekat") the host too: the
## campaign keeps running under him (mission._home_tick sends the globe to the others), anybody may
## go down and back up as he likes, and a drop started by the host pulls everybody out (_start).
func start_local_base(params: Dictionary) -> void:
	mission_params = params.duplicate()
	mission_params["local"] = true
	mission_seed = randi() % 100000
	Game.load_scene("res://scenes/Mission.tscn", "Výtah do základny", true)

## Is this machine walking round its own copy of the base right now?
func in_own_base() -> bool:
	var sc := get_tree().current_scene
	return sc != null and sc.name == "Mission" and sc.has_method("local") and sc.local()

func back_to_menu() -> void:
	get_tree().change_scene_to_file("res://scenes/Main.tscn")

## After a mission: the campaign host returns to the globe (co-op stays
## connected), clients go back to the lobby, quick missions to the menu.
func after_mission() -> void:
	Game.end_skirmish()       # a quick mission's merc goes back in the drawer
	Game.camo = ""
	var campaign := not mission_params.is_empty()
	mission_params = {}
	mission_roster = {}
	if campaign and multiplayer.is_server() and Campaign.active:
		if not is_online():
			close()
		Game.load_scene("res://scenes/Geoscape.tscn")
	elif is_online() and not multiplayer.is_server():
		if not scene_ordered():       # the host already sent us on (next fight / mission)
			get_tree().change_scene_to_file("res://scenes/Main.tscn")
	else:
		close()
		if Game.autotest() == "":
			Game.open_screen = "quick"      # 0.66: back to the quick mission screen, one level up (not the main menu)
		get_tree().change_scene_to_file("res://scenes/Main.tscn")

# ---- team economy: personal money, gifts, buying for the host's base -----------------------
## Peer id -> money. The host's purse is the campaign treasury (or his own money in quick games).
var wallets := {}
signal wallets_changed
signal base_changed

func my_id() -> int:
	return multiplayer.get_unique_id() if is_online() else 1

func my_money() -> int:
	if multiplayer.is_server():
		return _host_purse()
	return int(Game.merc.get("money", 0))

## Everyone, the host too, has his own mercenary's money; the base has its own budget.
func _host_purse() -> int:
	return int(Game.merc.get("money", 0))

func _add_money(id: int, amount: int) -> void:
	if id == 1:
		Game.merc["money"] = int(Game.merc.get("money", 0)) + amount
		Game.save_merc()
	wallets[id] = int(wallets.get(id, 0)) + amount

## Put own money into the base budget (anyone, the host included).
func donate(amount: int) -> void:
	_req_donate.rpc_id(1, amount)

@rpc("any_peer", "call_local", "reliable")
func _req_donate(amount: int) -> void:
	if not multiplayer.is_server() or not Campaign.active:
		return
	var from := multiplayer.get_remote_sender_id()
	if from == 0:
		from = 1
	wallets[1] = _host_purse()
	if amount <= 0 or int(wallets.get(from, 0)) < amount:
		return
	_add_money(from, -amount)
	Campaign.data["credits"] = int(Campaign.data["credits"]) + amount
	Campaign.save()
	Campaign.changed.emit()
	_note.rpc("%s přispěl do rozpočtu základny %d kr." % [roster.get(from, {}).get("name", "?"), amount])
	broadcast_team()

## (Ari 2026-11-30) Overtime for the laboratory / workshop out of one's own pay (Campaign.invest):
## anyone, the host included; the host checks the purse, takes the money and runs the work.
func invest(kind: String, steps := 1) -> void:
	_req_invest.rpc_id(1, kind, steps)

@rpc("any_peer", "call_local", "reliable")
func _req_invest(kind: String, steps: int) -> void:
	if not multiplayer.is_server() or not Campaign.active or not kind in ["research", "workshop"]:
		return
	var from := multiplayer.get_remote_sender_id()
	if from == 0:
		from = 1
	wallets[1] = _host_purse()
	var price: int = Campaign.invest_price(kind)
	steps = mini(clampi(steps, 1, 20), Campaign.invest_left(kind))
	if price > 0:
		steps = mini(steps, int(wallets.get(from, 0)) / price)
	if steps <= 0:
		return
	_add_money(from, -price * steps)
	var who := String(roster.get(from, {}).get("name", Game.merc.get("name", "?")))
	var txt := Campaign.invest(kind, steps, who)
	if txt == "":
		_add_money(from, price * steps)
		return
	if is_online():
		_note.rpc(txt)
		broadcast_team()

## (Ari 2026-11-30) A round of the lab / workshop minigame (scripts/minigame.gd): the host gives the
## work (Campaign.mini_work, with the player's own talents and daily allowance) and answers the player.
signal mini_result(kind: String, days: float, text: String)

func mini_work(kind: String, quality: float) -> void:
	if not is_online() or multiplayer.is_server():
		_req_mini(kind, quality)
	else:
		_req_mini.rpc_id(1, kind, quality)

@rpc("any_peer", "call_local", "reliable")
func _req_mini(kind: String, quality: float) -> void:
	if is_online() and not multiplayer.is_server():
		return
	var from := multiplayer.get_remote_sender_id() if is_online() else 1
	if from == 0:
		from = 1
	var m: Dictionary = Game.merc if from == 1 else roster.get(from, {}).get("merc", {})
	var out := {"days": 0.0, "txt": "", "find": ""}
	if Campaign.active and not m.is_empty():
		out = Campaign.mini_work(kind, quality, m)
	var txt := String(out["txt"])
	if txt == "":
		txt = Campaign.mini_why(kind, m) if Campaign.active and not m.is_empty() else ""
		if txt == "":
			txt = "Teď tu není na čem pracovat."
	elif String(out["find"]) != "":
		txt += "  " + String(out["find"])
	if from == 1:
		mini_result.emit(kind, float(out["days"]), txt)
	else:
		_mini_res.rpc_id(from, kind, float(out["days"]), txt)
	if is_online() and float(out["days"]) > 0.0:
		broadcast_team()

@rpc("authority", "call_remote", "reliable")
func _mini_res(kind: String, days: float, text: String) -> void:
	mini_result.emit(kind, days, text)

## Host: refresh everybody's view of the purses (and of the base, if a campaign runs).
func broadcast_team() -> void:
	if not multiplayer.is_server() or not is_online():
		return
	wallets[1] = _host_purse()
	_wallets.rpc(wallets)
	if Campaign.active:
		_base_snapshot.rpc(Campaign.data)
		_claims.rpc(claims)
	_stock_push = false

# ---- (0.7x) one armory for the whole team, seen the same by everybody --------------------------
## Ari: "občas jsme neviděli to co je ve skutečnosti na skladu a obráceně". The armory is one, but
## everybody picked his kit against the whole stock (two players each saw the same 6 magazines and
## at the start of the mission one of them lost his), and the stock reached the others only every
## two seconds, the open screens never redrew. Now: each player's planned kit claims what it takes
## from the armory (beyond the free allotment and his own locker), the host keeps the claims and
## sends them with the snapshot, and Game.stash_for leaves out what the others have claimed.
var claims := {}            # peer -> {item: n} taken from the base armory by his planned kit
var _claim_sent := {}
var _stock_push := false
signal stock_changed

func _stock_dirty() -> void:
	if not multiplayer.is_server() or not is_online() or not Campaign.active or _stock_push:
		return
	_stock_push = true
	await get_tree().create_timer(0.25).timeout      # (a batch of changes goes in one snapshot)
	if not _stock_push:
		return
	var sc := get_tree().current_scene
	if sc and (sc.name != "Mission" or in_own_base()):
		broadcast_team()
	_stock_push = false

## What my planned kit takes from the base armory (after the free allotment and my own locker).
func my_claim() -> Dictionary:
	if not (Campaign.active or Campaign.viewer) or Campaign.data.is_empty() or Game.skirmish:
		return {}
	var cnt := {}
	for slot in Game.loadout:
		var id := String(Game.loadout[slot])
		if id != "" and Game.ITEMS.has(id):
			cnt[id] = int(cnt.get(id, 0)) + 1
	var allot: Dictionary = Campaign.allot()
	var lk: Dictionary = Game.merc.get("locker", {})
	var out := {}
	for id in cnt:
		var n := int(cnt[id]) - int(allot.get(id, 0)) - int(lk.get(id, 0))
		if n > 0:
			out[id] = n
	return out

## Tell the host what my kit takes (only when it changed). Not in a mission: there report_kit decides.
func report_claim() -> void:
	if not is_online() or not (Campaign.active or Campaign.viewer) or mission_params.has("stash"):
		return
	var c := my_claim()
	if c == _claim_sent:
		return
	_claim_sent = c.duplicate()
	if multiplayer.is_server():
		_set_claim(c)
	else:
		_req_claim.rpc_id(1, c)

@rpc("any_peer", "call_remote", "reliable")
func _req_claim(c: Dictionary) -> void:
	if multiplayer.is_server():
		_set_claim(c, multiplayer.get_remote_sender_id())

func _set_claim(c: Dictionary, id := 1) -> void:
	var clean := {}
	for k in c:
		if Game.ITEMS.has(String(k)) and int(c[k]) > 0:
			clean[String(k)] = clampi(int(c[k]), 0, 99)
	if clean.is_empty():
		claims.erase(id)
	else:
		claims[id] = clean
	_claims.rpc(claims)
	stock_changed.emit()

@rpc("authority", "call_remote", "reliable")
func _claims(c: Dictionary) -> void:
	claims = c
	stock_changed.emit()

## The others' claims together (what I cannot take any more).
func others_claim() -> Dictionary:
	var me := my_id()
	var out := {}
	for peer in claims:
		if int(peer) == me:
			continue
		for k in claims[peer]:
			out[k] = int(out.get(k, 0)) + int(claims[peer][k])
	return out

## Who has claimed this item (for the screens): "Petr 2, Jana 1".
func claim_names(item: String) -> String:
	var me := my_id()
	var l := []
	for peer in claims:
		if int(peer) == me or int(claims[peer].get(item, 0)) <= 0:
			continue
		l.append("%s %d" % [roster.get(int(peer), {}).get("name", "?"), int(claims[peer][item])])
	return ", ".join(l)

@rpc("authority", "call_local", "reliable")
func _wallets(w: Dictionary) -> void:
	wallets = w
	var me := my_id()
	if not multiplayer.is_server() and wallets.has(me) and int(Game.merc.get("money", 0)) != int(wallets[me]):
		Game.merc["money"] = int(wallets[me])
		Game.save_merc()        # (only when it changed: this came every 2 s, and a disk write each time)
	stock_changed.emit()
	wallets_changed.emit()

## Host on the globe: four times a second the moving parts (clock, UFOs, our crafts, reports)
## go to everybody, so their globe turns and the crafts fly as on the host's screen.
## (Lost packets do not matter - the next one is a quarter of a second away.)
var geo_speed := 0.0          # days per second on the host's globe (clients run the clock on)
func send_geo_live(spd: float) -> void:
	if not multiplayer.is_server() or not is_online() or not Campaign.active:
		return
	_geo_live.rpc({"day": Campaign.data["day"], "missions": Campaign.data["missions"], "flights": Campaign.data.get("flights", []),
		"crafts": Campaign.data.get("crafts", []), "speed": spd})

@rpc("authority", "unreliable_ordered")
func _geo_live(d: Dictionary) -> void:
	if not Campaign.viewer:
		return
	for k in ["missions", "flights", "crafts"]:
		Campaign.data[k] = d[k]
	geo_speed = float(d.get("speed", 0.0))
	_geo_heard(float(d["day"]))

## (2026-12-06, Ari: "pořád problikává glóbus") the host's clock as the client last heard it.
## The client's globe does not jump to each packet any more (the packets come late and out of
## step with the snapshots, and in his base the host moves the clock a whole second at a time):
## geoscape runs its own day towards this estimate and never back while the host's clock runs.
var geo_day := -1.0           # the host's day in the last packet
var geo_rx := 0               # when it came (msec)
const GEO_SNAP := 0.05        # further than this (over an hour): just jump

func _geo_heard(day: float) -> void:
	geo_day = day
	geo_rx = Time.get_ticks_msec()
	var cur := float(Campaign.data.get("day", -1.0))
	if cur < 0.0 or absf(cur - day) > GEO_SNAP:
		Campaign.data["day"] = day

## The host's day now (his last packet run on at his speed).
func geo_day_now() -> float:
	if geo_day < 0.0:
		return float(Campaign.data.get("day", 0.0))
	return geo_day + geo_speed * float(Time.get_ticks_msec() - geo_rx) / 1000.0

## Clients: a read-only copy of the host's campaign (globe, base, research, armory).
@rpc("authority", "reliable")
func _base_snapshot(d: Dictionary) -> void:
	var was_viewer := Campaign.viewer
	var my_day := float(Campaign.data.get("day", -1.0))
	Campaign.data = d
	Campaign.viewer = true
	if was_viewer and my_day >= 0.0:
		Campaign.data["day"] = my_day      # (the clock goes on smoothly: _geo_heard sets it right)
	_geo_heard(float(d.get("day", 0.0)))
	if d.has("difficulty"):
		Game.difficulty = String(d["difficulty"])     # the host's campaign decides
	# days passed on the host's globe: our wounds heal - tell him when we are fit again
	var was := float(Game.merc.get("sick", 0.0))
	if was > 0.0 and Game.heal_days_left(Game.merc) <= 0.0:
		Game.save_merc()
		reregister()
	# (2026-11-26) the kit of our fallen soldier came home on a recovery mission
	var rt := Game.claim_returns(d)
	if rt != "":
		update_merc()
		note.emit(rt)
	base_changed.emit()
	stock_changed.emit()

func give_money(to: int, amount: int) -> void:
	_req_give.rpc_id(1, to, amount)

@rpc("any_peer", "call_local", "reliable")
func _req_give(to: int, amount: int) -> void:
	if not multiplayer.is_server():
		return
	var from := multiplayer.get_remote_sender_id()
	if from == 0:
		from = 1
	wallets[1] = _host_purse()
	if amount <= 0 or to == from or not roster.has(to) or int(wallets.get(from, 0)) < amount:
		return
	_add_money(from, -amount)
	_add_money(to, amount)
	_note.rpc("%s poslal %d kr hráči %s." % [roster.get(from, {}).get("name", "?"), amount, roster.get(to, {}).get("name", "?")])
	broadcast_team()

## A client buys for the host's base with his own money (only what the base can buy).
func buy_for_base(item: String) -> void:
	_req_buy.rpc_id(1, item)

@rpc("any_peer", "call_local", "reliable")
func _req_buy(item: String) -> void:
	if not multiplayer.is_server() or not Campaign.active or not Campaign.SHOP.has(item):
		return
	var from := multiplayer.get_remote_sender_id()
	if from == 0 or from == 1:
		Campaign.buy(item)
		broadcast_team()
		return
	var price: int = Campaign.price(item)
	if not Campaign.unlocked(item) or Campaign.workshop_item(item) or int(wallets.get(from, 0)) < price:
		return
	_add_money(from, -price)
	Campaign.data["moskovium"] = Campaign.moskovium() - int(Campaign.SHOP_MK.get(item, 0))
	Campaign.order(item)
	Campaign.save()
	Campaign.changed.emit()
	_note.rpc("%s koupil pro základnu: %s." % [roster.get(from, {}).get("name", "?"), Game.ITEMS[item]["name"]])
	broadcast_team()

## (0.7x) The armory basket: a client buys several things for the host's base with his own money,
## one request and one note for everyone (not one per piece).
func buy_cart_for_base(cart: Dictionary) -> void:
	if is_online() and not multiplayer.is_server():
		_req_buy_cart.rpc_id(1, cart)
	else:
		Campaign.buy_many(cart)

@rpc("any_peer", "call_remote", "reliable")
func _req_buy_cart(cart: Dictionary) -> void:
	if not multiplayer.is_server() or not Campaign.active:
		return
	var from := multiplayer.get_remote_sender_id()
	if from <= 1:
		return
	var got := {}
	var spent := 0
	for item in cart:
		var it := String(item)
		if not Campaign.SHOP.has(it) or not Game.ITEMS.has(it) or not Campaign.unlocked(it) or Campaign.workshop_item(it):
			continue
		for i in clampi(int(cart[item]), 0, 99):
			var price: int = Campaign.price(it)
			if int(wallets.get(from, 0)) < price:
				break
			_add_money(from, -price)
			spent += price
			Campaign.order(it)
			got[it] = int(got.get(it, 0)) + 1
	if got.is_empty():
		return
	Campaign.save()
	Campaign.changed.emit()
	var names := []
	for it in got:
		names.append("%d× %s" % [int(got[it]), Game.ITEMS[it]["short"]])
	_note.rpc("%s koupil pro základnu (%d kr): %s." % [roster.get(from, {}).get("name", "?"), spent, ", ".join(names)])
	broadcast_team()

## (0.7x) Anyone (the host too) buys a Sokol for the hangar from his own money.
func buy_jet_mine() -> void:
	if is_online():
		_req_jet.rpc_id(1)
	else:
		_req_jet()

@rpc("any_peer", "call_local", "reliable")
func _req_jet() -> void:
	if is_online() and not multiplayer.is_server():
		return
	if not Campaign.active or not Campaign.jet_room():
		return
	var from := multiplayer.get_remote_sender_id() if is_online() else 1
	if from == 0:
		from = 1
	wallets[1] = _host_purse()
	var price := Campaign.jet_price()
	if int(wallets.get(from, 0) if from != 1 else _host_purse()) < price:
		return
	_add_money(from, -price)
	if from == 1:
		Game.save_merc()
	var who := String(roster.get(from, {}).get("name", Game.merc.get("name", "?")))
	Campaign.order_jet(who)
	if is_online():
		_note.rpc("%s koupil ze svých peněz stíhačku Sokol (v hangáru zítra)." % who)
		broadcast_team()

## (Ari 2026-11-29) The base budget buys a Sokol the same way (host / solo only) - the team hears it too.
func buy_jet_base() -> bool:
	if is_online() and not multiplayer.is_server():
		return false
	if not Campaign.buy_jet():
		return false
	if is_online():
		_note.rpc("%s koupil z rozpočtu základny stíhačku Sokol (v hangáru zítra)." % Game.merc.get("name", "?"))
		broadcast_team()
	return true

signal note(text: String)
@rpc("authority", "call_local", "reliable")
func _note(t: String) -> void:
	note.emit(t)

## The player picked another mercenary (or his wounds changed): the host gets the new one.
func reregister() -> void:
	Game.tick_injury(Game.merc)
	Game.merc["sick"] = Game.heal_days_left(Game.merc)
	if not is_online() or multiplayer.is_server():
		if roster.has(1) or not is_online():
			roster[1] = {"name": Game.merc["name"], "merc": Game.merc}
			if is_online():
				_set_roster.rpc(roster)
			roster_changed.emit()
	else:
		_register.rpc_id(1, Game.merc)

## Who cannot go: mercenaries still on the sick bay (game time).
func sick_in_team() -> Array:
	var out := []
	Game.merc["sick"] = Game.heal_days_left(Game.merc)
	for id in roster:
		var m: Dictionary = Game.merc if id == 1 else roster[id].get("merc", {})
		if float(m.get("sick", 0.0)) > 0.0:
			out.append(str(m.get("name", "?")))
	return out

## A client changed his mercenary (talent, looks): tell the host.
func update_merc() -> void:
	if is_online() and not multiplayer.is_server():
		_register.rpc_id(1, Game.merc)
	elif is_online() and multiplayer.is_server() and roster.has(1):
		# (0.57) the host changed his own (parts on a gun): the campaign keeps it, the others see it
		roster[1] = {"name": Game.merc["name"], "merc": Game.merc}
		if Campaign.active:
			Campaign.keep_merc(Game.merc)
		_set_roster.rpc(roster)

# ---- (0.61) the lobby: everyone's ping and microphone, the host can send a player away -----
## peer -> {"ping": ms to the host, "mic": "off" | "ptt" | "open" | "dead"}. The host measures
## the pings and collects the microphones; everyone gets the table once a second.
var link := {}
var drop_reason := ""      # why the connection ended, for the menu after a scene change
const KICK_BAN_MS := 5 * 60 * 1000   # a kicked player may come back after five minutes
var _banned := {}          # host: address -> until (msec)
var _refused := {}         # host: peers being shown the door (their messages are ignored)
var _kick_why := ""        # client: the host said why he is cutting us off

func _addr(id: int) -> String:
	var p := multiplayer.multiplayer_peer
	if p is ENetMultiplayerPeer and (p as ENetMultiplayerPeer).get_peer(id):
		return (p as ENetMultiplayerPeer).get_peer(id).get_remote_address()
	return ""

## Round trip to the host in milliseconds (the host to a client, a client to the host); -1 = unknown.
func _rtt(id: int) -> int:
	var p := multiplayer.multiplayer_peer
	if not (p is ENetMultiplayerPeer):
		return -1
	var pp := (p as ENetMultiplayerPeer).get_peer(id)
	if pp == null or not pp.is_active():     # (just disconnected)
		return -1
	return int(pp.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))

## (0.70) Line quality to a peer: jitter (ms, how much the round trip wobbles) and packet loss (0..1).
func _line(id: int) -> Dictionary:
	var p := multiplayer.multiplayer_peer
	if not (p is ENetMultiplayerPeer):
		return {}
	var pp := (p as ENetMultiplayerPeer).get_peer(id)
	if pp == null or not pp.is_active():
		return {}
	return {"var": int(pp.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME_VARIANCE)),
		"loss": pp.get_statistic(ENetPacketPeer.PEER_PACKET_LOSS) / float(ENetPacketPeer.PACKET_LOSS_SCALE)}

## The lobby: jitter and loss between a player and the host ({} = unknown / the host himself).
func line_of(id: int) -> Dictionary:
	if id == 1:
		return {}
	if not multiplayer.is_server() and id == my_id():
		return _line(1)
	if multiplayer.is_server():
		return _line(id)
	var l: Dictionary = link.get(id, {})
	return {"var": int(l["var"]), "loss": float(l["loss"])} if l.has("var") else {}

## What the lobby shows by a player: his ping to the host (the host himself 0).
func ping_of(id: int) -> int:
	if id == 1:
		return 0
	if not multiplayer.is_server() and id == my_id():
		return _rtt(1)
	if multiplayer.is_server():
		return _rtt(id)
	return int(link.get(id, {}).get("ping", -1))

func mic_of(id: int) -> String:
	if id == my_id():
		return get_node("LobbyVoice").mic_state()
	return str(link.get(id, {}).get("mic", ""))

func _link_tick() -> void:
	if not is_online() or multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	var sc := get_tree().current_scene
	if sc and sc.name == "Mission":
		return      # the lobby table is not needed in a mission (keep the line for the game)
	var mine: String = get_node("LobbyVoice").mic_state()
	if multiplayer.is_server():
		for id in roster:
			if not link.has(id):
				link[id] = {}
			link[id]["ping"] = 0 if id == 1 else _rtt(id)
			var ln := _line(id) if id != 1 else {}
			if not ln.is_empty():
				link[id]["var"] = ln["var"]
				link[id]["loss"] = snappedf(float(ln["loss"]), 0.001)
		link[1]["mic"] = mine
		for id in link.keys():
			if not roster.has(id):
				link.erase(id)
		_set_link.rpc(link)
	else:
		_mic_report.rpc_id(1, mine)

@rpc("any_peer", "unreliable_ordered")
func _mic_report(state: String) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not multiplayer.is_server() or not roster.has(id) or not state in ["off", "ptt", "open", "dead"]:
		return
	if not link.has(id):
		link[id] = {}
	link[id]["mic"] = state

@rpc("authority", "unreliable_ordered")
func _set_link(l: Dictionary) -> void:
	link = l

## The host sends a player away (from the lobby). He hears why and may come back in five minutes.
func kick(id: int) -> void:
	if not multiplayer.is_server() or not is_online() or id == 1 or not roster.has(id):
		return
	var who := str(roster[id]["name"])
	var addr := _addr(id)
	if addr != "":
		_banned[addr] = Time.get_ticks_msec() + KICK_BAN_MS
	_refused[id] = true
	_kicked.rpc_id(id, "Hostitel tě vyhodil ze hry.")
	roster.erase(id)
	wallets.erase(id)
	link.erase(id)
	_set_roster.rpc(roster)
	roster_changed.emit()
	_note.rpc("%s byl vyhozen ze hry." % who)
	_cut.call_deferred(id)

## Let the last word reach him first, then cut the line.
func _cut(id: int) -> void:
	await get_tree().create_timer(0.4).timeout
	var p := multiplayer.multiplayer_peer
	if p is ENetMultiplayerPeer and (p as ENetMultiplayerPeer).get_peer(id):
		(p as ENetMultiplayerPeer).disconnect_peer(id)

@rpc("authority", "reliable")
func _kicked(why: String) -> void:
	_kick_why = why

# ---- (0.7x) "Připraven" on the globe -------------------------------------------------------------
## Co-op: before a drop (or a fight in the air, or going down into the base) every player says he is
## ready; the host's start waits until all are (the host can start anyway). The host keeps the list
## and sends it to everybody; a start (_start, _start_intercept, _start_escort) clears it everywhere.
signal ready_changed
var ready_peers := {}     # peer id -> true
var ready_wait := ""      # what the host's start is waiting for ("" = nothing waits)

func is_ready(id: int) -> bool:
	return ready_peers.has(id)

## Me: ready / not ready (the button on the globe).
func set_ready(on: bool) -> void:
	if not is_online():
		return
	if multiplayer.is_server():
		_apply_ready(1, on)
	else:
		_req_ready.rpc_id(1, on)

@rpc("any_peer", "reliable")
func _req_ready(on: bool) -> void:
	if multiplayer.is_server():
		_apply_ready(multiplayer.get_remote_sender_id(), on)

func _apply_ready(id: int, on: bool) -> void:
	if not roster.has(id):
		return
	if on == ready_peers.has(id):
		return
	if on:
		ready_peers[id] = true
	else:
		ready_peers.erase(id)
	_ready_state.rpc(ready_peers, ready_wait)

## Names of the players who are not ready yet.
func not_ready() -> Array:
	var out := []
	for id in roster:
		if not ready_peers.has(int(id)):
			out.append(str(roster[id].get("name", "?")))
	return out

func all_ready() -> bool:
	return is_online() and not roster.is_empty() and not_ready().is_empty()

## Host: a start waits for the team (what = shown to everybody); the host himself is ready by asking.
func ask_ready(what: String) -> void:
	if not is_online() or not multiplayer.is_server():
		return
	ready_wait = what
	ready_peers[1] = true
	_ready_state.rpc(ready_peers, ready_wait)

## Host: nothing waits any more (cancelled); who is ready stays ready.
func stop_waiting() -> void:
	if is_online() and multiplayer.is_server() and ready_wait != "":
		ready_wait = ""
		_ready_state.rpc(ready_peers, ready_wait)

func _ready_reset() -> void:
	ready_peers = {}
	ready_wait = ""
	ready_changed.emit()

@rpc("authority", "call_local", "reliable")
func _ready_state(r: Dictionary, wait: String) -> void:
	var was := ready_wait
	ready_peers = r
	ready_wait = wait
	ready_changed.emit()
	if wait != "" and was == "" and not multiplayer.is_server():
		note.emit("Hostitel čeká, až budou všichni připraveni: %s" % wait)
