extends Node
## Headless/xvfb test driver. Added by the mission when --autotest=... is given.
## solo: plays a short fight as the local player and goes home.
## shot: takes screenshots from a few places.  host/client: checks the sync.

var mode := ""
var t := 0.0
var step := 0
var log_t := 0.0
var shots := 0
const AIT := preload("res://scripts/autotest_ai.gd")    # (the aliens' AI tests)
const PERF := preload("res://scripts/autotest_perf.gd")    # (výkon, propady FPS)
const FL2 := preload("res://scripts/autotest_facelift2.gd")   # (0.70 facelift II: ozvěna, špína, zeď padlých, intro)
const GT := preload("res://scripts/autotest_ground.gd")    # (vetřelci a zem: chodníky, schody)
const KERB := preload("res://scripts/autotest_kerb.gd")
const SIDEDOOR := preload("res://scripts/autotest_sidedoor.gd")    # (2026-12-06: boční dveře transportérů)    # (2026-11-22: obrubníky bez skoku)
const RAIN := preload("res://scripts/autotest_rain.gd")
const WEATHER := preload("res://scripts/autotest_weather.gd")   # (2026-11-17: nápady z deště)    # (2026-11-17: déšť vidět z budov)
const CEIL := preload("res://scripts/autotest_ceil.gd")    # (0.69: proskakování stropem budov)
const INTERIOR := preload("res://scripts/autotest_interior.gd")    # (2026-11-13: interiéry domů)
const FL := preload("res://scripts/autotest_facelift.gd")   # (0.66 facelift: radar, transportér, načítání, lidé na základně)

func m() -> Node:
	return get_parent()

func out(s: String) -> void:
	print("[AT %5.1f] %s" % [t, s])

var _ns_t := 0.0
var _lj_t9 := false
var _ns_f := 0
## Network traffic of this machine (ENet host totals), every 2 s: kB/s out and in, packets/s, FPS.
func _netstat(delta: float) -> void:
	_ns_t += delta
	_ns_f += 1
	if _ns_t < 2.0:
		return
	var mp = multiplayer.multiplayer_peer
	if mp is ENetMultiplayerPeer and mp.host:
		var h: ENetConnection = mp.host
		var so := h.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
		var ri := h.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA)
		var sp := h.pop_statistic(ENetConnection.HOST_TOTAL_SENT_PACKETS)
		var rp := h.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_PACKETS)
		out("NET out %.1f kB/s (%d pkt/s) in %.1f kB/s (%d pkt/s) fps %d aliens %d" % [so / 1024.0 / _ns_t, int(sp / _ns_t), ri / 1024.0 / _ns_t, int(rp / _ns_t), int(_ns_f / _ns_t), m().aliens().size()])
	_ns_t = 0.0
	_ns_f = 0

func _process(delta: float) -> void:
	t += delta
	var p: Node = m().local_player()
	log_t -= delta
	if log_t <= 0:
		log_t = 2.0
		var al: Array = m().aliens()
		var states := []
		for a in al:
			states.append("%s%s" % ["x" if a.dead else ("!" if a.alert else "."), "" ])
		out("blk=%s vet=%s players=%d aliens=%d alive=%d %s me=%s" % [m().hud.inventory_open, Game.veteran(), m().players().size(), al.size(), m().alive_aliens(), "".join(states),
			("hp %.0f pos %s kills %d ammo %s busy %s rh %s lock %s inv %s spr %s" % [p.hp, p.global_position.snapped(Vector3.ONE * 0.1), p.kills, p.weapon().get("loaded", -1), p.busy_text if p.busy > 0 else "", p.item_in("rh").get("id", "-"), p._click_lock, m().hud.inventory_open, p.sprinting]) if p else "-"])
	if Game.cmd_arg("netstat", "") != "":
		_netstat(delta)
	if Game.cmd_arg("healtest", "") == "1" and multiplayer.is_server() and p:
		_heal_test(p)
	if Game.cmd_arg("speak", "") == "1" and step < 900 and t > 5.0 and not has_meta("spoke"):
		set_meta("spoke", true)
		var smp := PackedFloat32Array()
		for i in 18000:
			var x := float(i) / 11025.0
			smp.append(sin(TAU * 150.0 * x) * maxf(0.0, sin(TAU * 3.0 * x)) * 0.4)
		for i in 6000:
			smp.append(0.0)
		m().voice.test_speak(smp)
		out("client speaks")
	match mode:
		"solo", "campaign": _solo(p)
		"perf": PERF.run(self, p)
		"gunlag": PERF.gunlag(self, p)
		"cperfhost", "cperfclient": PERF.cperf(self, p)
		"deadcost": PERF.deadcost(self, p)
		"firelag", "firehost", "fireclient": preload("res://scripts/autotest_fire.gd").run(self, p)
		"groundtest": GT.run(self, p)
		"kerbtest": KERB.run(self, p)
		"sidedoor": SIDEDOOR.run(self, p)
		"rainshot": RAIN.run(self, p)
		"lamptest": WEATHER.lamps(self, p)
		"wxtest": WEATHER.shift(self, p)
		"wxshot": WEATHER.shots(self, p)
		"pudcheck": WEATHER.pudcheck(self, p)
		"scorchshot": WEATHER.scorch(self, p)
		"blastshot": preload("res://scripts/autotest_boom.gd").run(self, p)
		"burnshot": preload("res://scripts/autotest_boom.gd").burns(self, p)
		"hitmarkshot": preload("res://scripts/autotest_hits.gd").run(self, p)
		"casingshot": preload("res://scripts/autotest_boom.gd").casings(self, p)
		"tracktest": WEATHER.tracks(self, p)
		"ufosite": preload("res://scripts/autotest_ufosite.gd").site(self, p)
		"snowshot": preload("res://scripts/autotest_snow.gd").run(self, p)
		"grimeshot": preload("res://scripts/autotest_grime.gd").run(self, p)
		"vmshot": preload("res://scripts/autotest_vm.gd").run(self, p)
		"gearwear": preload("res://scripts/autotest_gear.gd").run(self, p)
		"tracesshot": preload("res://scripts/autotest_traces.gd").run(self, p)
		"lensshot": WEATHER.lens(self, p)
		"ceiltest": CEIL.run(self, p)
		"interiors": INTERIOR.run(self, p)
		"yardtest": preload("res://scripts/autotest_yard.gd").run(self, p)
		"towntest": preload("res://scripts/autotest_town.gd").run(self, p)
		"farmtest": preload("res://scripts/autotest_farm.gd").run(self, p)
		"lifetest", "lifehost", "lifeclient": preload("res://scripts/autotest_life.gd").run(self, p)
		"overlaptest": preload("res://scripts/autotest_overlap.gd").run(self, p)
		"wrecktest", "wreckhost", "wreckclient": preload("res://scripts/autotest_wreck.gd").run(self, p)
		"spectate": preload("res://scripts/autotest_spectate.gd").run(self, p)
		"alnadetest", "alnadehost", "alnadeclient": preload("res://scripts/autotest_alnade.gd").run(self, p)
		"lasttest", "lasthost", "lastclient": preload("res://scripts/autotest_last.gd").run(self, p)
		"marsdeep": preload("res://scripts/autotest_mars.gd").run(self, p)
		"taildeath": preload("res://scripts/autotest_alanim.gd").taildeath(self, p)
		"alaimshot": preload("res://scripts/autotest_alanim.gd").alaimshot(self, p)
		"alholdshot": preload("res://scripts/autotest_alanim.gd").alholdshot(self, p)
		"altune": preload("res://scripts/autotest_alanim.gd").altune(self, p)
		"shouldershot": preload("res://scripts/autotest_shoulder.gd").run(self, p)
		"beltshot": preload("res://scripts/autotest_belt.gd").run(self, p)
		"beltfeed": preload("res://scripts/autotest_belt.gd").feed(self, p)
		"radiosprint": preload("res://scripts/autotest_shoulder.gd").radio(self, p)
		"dazetest", "dazebase": preload("res://scripts/autotest_daze.gd").run(self, p)
		"quiettest": preload("res://scripts/autotest_quiet.gd").run(self, p)
		"sabretest": preload("res://scripts/autotest_sabre.gd").run(self, p)
		"shielddraw": preload("res://scripts/autotest_sabre.gd").draw(self, p)
		"scantest": preload("res://scripts/autotest_scan.gd").run(self, p)
		"debugkeys": preload("res://scripts/autotest_debugkeys.gd").run(self, p)
		"quiethost", "quietclient": preload("res://scripts/autotest_quiet.gd").pair(self, p)
		"convoytest": preload("res://scripts/autotest_missions.gd").convoy(self, p)
		"bugtest": preload("res://scripts/autotest_missions.gd").bug(self, p)
		"quartest": preload("res://scripts/autotest_missions.gd").quar(self, p)
		"chaintest", "chainbase": preload("res://scripts/autotest_daze.gd").chain(self, p)
		"civpanic": preload("res://scripts/autotest_civnvg.gd").civpanic(self, p)
		"nvgtest": preload("res://scripts/autotest_civnvg.gd").nvgtest(self, p)
		"civstuck": preload("res://scripts/autotest_civnvg.gd").civstuck(self, p)
		"squeeze": preload("res://scripts/autotest_squeeze.gd").run(self, p)
		"obstacles": preload("res://scripts/autotest_obstacles.gd").run(self, p)
		"newobj": preload("res://scripts/autotest_newobj.gd").run(self, p)
		"newfight": preload("res://scripts/autotest_newobj.gd").fight(self, p)
		"civlooks": preload("res://scripts/autotest_civnvg.gd").civlooks(self, p)
		"radartest": FL.radar(self, p)
		"tasktest": preload("res://scripts/autotest_task.gd").run(self, p)
		"transport": FL.transport(self, p)
		"echotest", "echobase": FL2.echo(self, p)
		"dirtshot": FL2.dirt(self, p)
		"wallshot": FL2.wall(self, p)
		"uifit": FL.uifit(self, p)
		"npcshot": FL.npcshot(self, p)
		"sitshot": FL.sitshot(self, p)
		"baseshot": FL.baseshot(self, p)
		"loadshots": FL.loadshots(self, p)
		"navcache": PERF.navcache(self, p)
		"farview": PERF.farview(self, p)
		"gfxbench": preload("res://scripts/autotest_gfx.gd").run(self, p)
		"mergeshot": PERF.mergeshot(self, p)
		"evac":
			if p and m().go and step == 0:
				step = 1
				p.global_position = m().map["evac"] + Vector3(0, 0.3, 0)
				p.wants_evac = true
				out("at the Kondor, holding E")
			if step == 1 and m().finished:
				out("RESULT evac finished ok")
				get_tree().quit()
		"shot": _shot(p)
		"ai": _ai(p)
		"arsenal": _arsenal(p)
		"town": _town(p)
		"zoo": _zoo(p)
		"tactics": _tactics(p)
		"basewalk": _basewalk(p)
		"basenade": _basenade(p)
		"flaretest": _flaretest(p)
		"fragtest": _fragtest(p)
		"claytest": _claytest(p)
		"sentrytest": _sentrytest(p)
		"basefly": _basefly(p)
		"coophealhost", "coophealclient": _coopheal(p)
		"pothost", "potclient": _potcoop(p)
		"safeend": _safeend(p)
		"failkit": _failkit(p)
		"newmods": _newmods(p)
		"suitwear": _suitwear(p)
		"sentryhome": _sentryhome(p)
		"sentryrange": _sentryrange(p)
		"recoverymission": _recoverymission(p)
		"coopevachost", "coopevacclient": _coopevac(p)
		"safeouthost", "safeoutclient": _safeout(p)
		"coopwipehost", "coopwipeclient":
			_skip_brief()
			if p and m().started() and step == 0:
				step = 1
				out("[WIPE] %s in mission, players %d" % [mode, m().players().size()])
				if mode == "coopwipehost":
					await get_tree().create_timer(3.0).timeout
					for q in m().players():
						q.hurt.rpc_id(q.get_multiplayer_authority(), 999.0, q.global_position + Vector3(0, 0, 2))
					out("[WIPE] everybody shot down")
		"nmradarhost", "nmradarclient", "nmbughost", "nmbugclient":
			_skip_brief()
			if p and m().started() and step == 0 and m().players().size() >= 2:
				step = 1
				p.hp = 5000.0
				var host := mode.ends_with("host")
				if host:
					for a in m().aliens():
						a.set_physics_process(false)
					await get_tree().create_timer(2.0).timeout
					for i in m().beacons.size():
						m().plant(i)
						await get_tree().create_timer(0.5).timeout
					if mode == "nmbughost":
						m()._bug_warm = 0.5
					await get_tree().create_timer(4.0).timeout
					out("RESULT nm %s radar %s bug %s gone %s banner %s" % [mode, m().radar_on, m().bug_tagged, m().bug_gone, m().done_banner])
					await get_tree().create_timer(6.0).timeout
					get_tree().quit()
					return
				for s in 40:
					await get_tree().create_timer(0.5).timeout
					if (mode == "nmradarclient" and m().radar_on) or (mode == "nmbugclient" and m().bug_gone):
						break
				var lit: int = m().map.get("elec_lights", []).filter(func(l): return is_instance_valid(l) and l.get_meta("powered", false)).size()
				out("RESULT nm %s radar %s lit %d bug %s gone %s banner %s" % [mode, m().radar_on, lit, m().bug_tagged, m().bug_gone, m().done_banner])
				get_tree().quit()
		"sentryhost", "sentryclient":
			# (0.80) the client sets a turret down: the host has it too; the client folds it, gets it back
			_skip_brief()
			if p and m().started() and step == 0 and m().players().size() >= 2:
				step = 1
				p.hp = 5000.0
				var host := mode == "sentryhost"
				await get_tree().create_timer(3.0).timeout
				if not host:
					p.inv["p0"] = {"id": "sentry", "rounds": 33, "kind": "rifle"}
					p._place_sentry()
				var seen := false
				var ammo := -1
				for k in 14:
					await get_tree().create_timer(0.5).timeout
					if not m().sentries().is_empty():
						seen = true
						ammo = m().sentries()[0].ammo
						break
				await get_tree().create_timer(1.0).timeout
				var gone := false
				var back := false
				if not host and seen:
					var st: Node = m().sentries()[0]
					p.global_position = st.global_position + Vector3(0.8, 0.3, 0)
					for k2 in p.inv.keys():
						if String(p.inv[k2].get("id", "")) == "rifle_clip":
							p.inv.erase(k2)
					p._use_sentry(st)
				for k in 12:
					await get_tree().create_timer(0.5).timeout
					if seen and m().sentries().is_empty():
						gone = true
						break
				await get_tree().create_timer(0.5).timeout
				var sl: String = p.find_item(func(it): return it["id"] == "sentry")
				back = sl != "" and int(p.inv[sl].get("rounds", -1)) == 33
				out("RESULT coopsentry %s seen %s ammo %d folded %s back %s" % [mode, seen, ammo, gone, back])
				if host:
					await get_tree().create_timer(2.0).timeout
				get_tree().quit()
		"nadehost", "nadeclient", "flarehost", "flareclient":
			_skip_brief()
			if p and m().started() and step == 0 and m().players().size() >= 2:
				step = 1
				p.hp = 5000.0
				var host := mode == "nadehost" or mode == "flarehost"
				if Game.cmd_arg("kind", "") == "flare" or mode.begins_with("flare"):
					# (Ari 2026-11-13: in co-op the flare burned out at once) - the client throws, both watch it
					await get_tree().create_timer(4.0).timeout
					if not host:
						p.inv["rh"] = {"id": "flare"}
						p._update_held()
						await get_tree().process_frame
						p._throw("flare", "rh")
					var seen := 0.0
					var pos := Vector3.ZERO
					for s in 66:
						await get_tree().create_timer(1.0).timeout
						var g := get_tree().get_nodes_in_group("flare")
						if g.size() > 0:
							seen = s + 1
							pos = (g[0] as Node3D).global_position
							if s % 10 == 0:
								out("[FLARE] %s t %d pos %s" % [mode, s, str(pos.snapped(Vector3.ONE * 0.01))])
					out("RESULT coopflare %s seen %.0f pos %s" % [mode, seen, str(pos.snapped(Vector3.ONE * 0.1))])
					if host:
						await get_tree().create_timer(4.0).timeout
					get_tree().quit()
					return
				await get_tree().create_timer(1.0 if not host else 6.0).timeout
				for i in 3:
					p.inv["rh"] = {"id": "grenade"}
					p._update_held()
					await get_tree().process_frame
					out("[NADE] %s throws at %s" % [mode, p.global_position])
					p._throw("grenade", "rh")
					await get_tree().create_timer(3.5).timeout
					out("[NADE] %s after %d: hp %.0f players %d" % [mode, i, p.hp, m().players().size()])
				await get_tree().create_timer(8.0 if not host else 2.0).timeout
				out("RESULT nade %s ok" % mode)
				get_tree().quit()
		"hbhost", "hbclient":
			if p and m().local() and step == 0 and t > 1.0:
				# the host alone in his own copy; the campaign clock moves on and the client's globe with it
				step = 1
				var d0 := float(Campaign.data["day"])
				await get_tree().create_timer(6.0).timeout
				out("RESULT hbhost local true players %d go %s brief %s day +%.4f leave '%s'" % [m().players().size(), m().go, m().hud._brief_t >= 0, float(Campaign.data["day"]) - d0, m().hud._leave_text()])
				m().leave_from_menu()
			elif p and m().started() and not m().local() and step == 0:
				step = 1
				out("[HB] %s in the drop: players %d" % [mode, m().players().size()])
				await get_tree().create_timer(3.0).timeout
				out("RESULT hb drop %s players %d" % [mode, m().players().size()])
				get_tree().quit()
		"lbhost", "lbclient":
			_skip_brief()
			if t > 2.0 and int(t) % 5 == 0 and int(t * 10) % 50 == 0:
				out("[LB] %s t=%.0f scene mission local=%s go=%s players=%d p=%s" % [mode, t, m().local(), m().go, m().players().size(), p != null])
			if p and m().local() and Game.cmd_arg("nade", "") == "1" and step == 0 and m().go:
				# (Ari 2026-11-10: a frag grenade thrown in the velín in co-op closed the game)
				step = 1
				p.hp = 5000.0
				for i in 3:
					p.inv["rh"] = {"id": "grenade"}
					p._update_held()
					await get_tree().process_frame
					out("[LB] local base: throw a grenade at %s" % p.global_position)
					p._throw("grenade", "rh")
					await get_tree().create_timer(3.5).timeout
					out("[LB] after the grenade %d: hp %.0f" % [i, p.hp])
				out("RESULT lb nade ok")
				get_tree().quit()
			if p and m().started() and not m().local() and step == 0:
				step = 1
				var n0: int = m().players().size()
				out("[LB] %s in the real mission: players %d, local %s" % [mode, n0, m().local()])
				await get_tree().create_timer(6.0 if mode == "lbhost" else 2.0).timeout
				out("RESULT lb %s players %d" % [mode, n0])
				get_tree().quit()
		"basepass": _passcheck(p)
		"doorshot": _doorshot(p)
		"blastdoor": _blastdoor(p)
		"rampcheck": _rampcheck(p)
		"passcheck": _passcheck(p)
		"camoshot": _camoshot(p)
		"lookshot": _lookshot(p)
		"squadshot": _squadshot(p)
		"soundcheck": _soundcheck(p)
		"dronetest":
			if Game.cmd_arg("shots", "") == "1":     # (0.70) the new model from close by
				preload("res://scripts/autotest_drone.gd").run(self, p)
			else:
				_dronetest(p)
		"dronereal": _dronereal(p)
		"airdeath": _airdeath(p)
		"vipcheck": _vipcheck(p)
		"climb": _climb(p)
		"rooftest": preload("res://scripts/autotest_roof.gd").run(self, p)
		"rocktest": _rocktest(p)
		"hitbox": _hitbox(p)
		"ufohull", "hullhost", "hullclient": preload("res://scripts/autotest_hull.gd").run(self, p)
		"ufoentry": preload("res://scripts/autotest_entry.gd").run(self, p)
		"lawntest": preload("res://scripts/autotest_entry.gd").lawn(self, p)
		"darktest": preload("res://scripts/autotest_entry.gd").dark(self, p)
		"leaktest", "leakmap", "leakhost", "leakclient": preload("res://scripts/autotest_leak.gd").run(self, p)
		"pockettest": _pockettest(p)
		"wedgetest": _wedgetest(p)
		"leantest": _leantest(p)
		"leaveany": _leaveany(p)
		"skyshot": _skyshot(p)
		"daynight", "dnhost", "dnclient": preload("res://scripts/autotest_daynight.gd").run(self, p)
		"zfight": _zfight(p)
		"suittest": _suittest(p)
		"levgrab": _levgrab(p)
		"mirotest": _mirotest(p)
		"bijtest": _bijtest(p)
		"bijanim": _bijanim(p)
		"afkalien": _afkalien(p)
		"softparts": _softparts(p)
		"fpmocap": _fpmocap(p)
		"vrplay": _vrplay(p)
		"vrstrike": _vrstrike(p)
		"strikeshot": _strikeshot(p)
		"fpreload": _fpreload(p)
		"quickcut": _quickcut(p)
		"pronetest": _pronetest(p)
		"civanim": _civanim(p)
		"civdeath": _civdeath(p)
		"tpwalk": _tpwalk(p)
		"blendtest": _blendtest(p)
		"talenttest": _talenttest(p)
		"dragshot": _dragshot(p)
		"testroom": _testroom(p)
		"weaktest": _weaktest(p)
		"sgtest": _sgtest(p)
		"kanontest": _kanontest(p)
		"mgheat": _mgheat(p)
		"seedtest": _seedtest(p)
		"supplytest": _supplytest(p)
		"rockettest": _rockettest(p)
		"bvtest": _bvtest(p)
		"nadtest": _nadtest(p)
		"ohntest": _ohntest(p)
		"mystest": _mystest(p)
		"koltest": _koltest(p)
		"lasertest": _lasertest(p)
		"lcshot": _lcshot(p)
		"ppshot": _ppshot(p)
		"plasmatest": _plasmatest(p)
		"aitest": _aitest(p)
		"aimphost", "aimpclient", "nadetest", "searchtest", "feartest", "squadtest", "packtest", "heattest", "tunetest", "styletest", "dirtest", "nemtest", "civtest": AIT.run(self, p)
		"latetest": _latetest(p)
		"reinfcap": _reinfcap(p)
		"dropshot": _dropshot(p)
		"lzcheck": _lzcheck(p)
		"gunshots": _gunshots(p)
		"topshot": _topshot(p)
		"shieldtest": _shieldtest(p)
		"shieldshot": _shieldshot(p)
		"locktest": _locktest(p)
		"mocapgame": _mocapgame(p)
		"beltthrow": _beltthrow(p)
		"fireshot": _fireshot(p)
		"abase": _abase(p)
		"cloakshot": _cloakshot(p)
		"voice": _voice_test(p)
		"club": _club(p)
		"uimission": _ui_mission(p)
		"stance": _stance(p)
		"wshot": _wshot(p)
		"sightshot": _sightshot(p)
		"scopelens": _scopelens(p)
		"muzzleshot": _muzzleshot(p)
		"pose": _pose(p)
		"invtest": _invtest(p)
		"rlanim": _rlanim(p)
		"ufoshot": _ufoshot(p)
		"actshot": _actshot(p)
		"stuntest": _stuntest(p)
		"mapshot": _mapshot(p)
		"objtest": _objtest(p)
		"breaktest": _breaktest(p)
		"armstest": _armstest(p)
		"terror": _terror(p)
		"panic":
			if p and step == 0 and t > 3:
				step = 1
				var it: Dictionary = p.inv["rh"]; p.inv.erase("rh"); p._update_held()
				m().drop_item(it, p.global_position)
				out("dropped -> rh=%s pickups=%d" % [p.item_in("rh").get("id", "-"), m().pickups.size()])
			if p and step == 1 and t > 4:
				step = 2
				p._pick_up()
				out("picked up -> rh=%s pickups=%d gun visible %s" % [p.item_in("rh").get("id", "-"), m().pickups.size(), p.gun.visible])
			if p and p.panic == "" and t < 40: p.stress = 100.0
			if p and p.panic != "" and log_t > 1.95:
				out("PANIC %s rh=%s pickups=%d pos %s" % [p.panic, p.item_in("rh").get("id", "-"), m().pickups.size(), p.global_position.snapped(Vector3.ONE * 0.1)])
			if p and t > 29.5 and t < 29.6 and p.panic == "" and not m().pickups.is_empty():
				p.global_position = m().pickups.values()[0]["node"].global_position
				p._pick_up()
				out("picked up -> rh=%s pickups=%d" % [p.item_in("rh").get("id", "-"), m().pickups.size()])
			if t > 33: get_tree().quit()
		"latehost", "latemate", "slowhost", "slowmate":
			# (0.72.x) the mission's roster is who went in: a late joiner / a friend who never loaded
			# does not hold the ramp shut, and the slow one is put down when he does load
			if mode == "slowhost" and not _lj_t9 and t > 9.0:
				_lj_t9 = true
				out("RESULT slowhost t9 roster %d players %d" % [m().roster().size(), m().players().size()])
			if mode in ["latehost", "slowhost"] and step == 0 and t > 15.0:
				step = 1
				out("RESULT %s t12 roster %d lobby %d ramp %s players %d solo %s" % [mode, m().roster().size(), Net.roster.size(), m().prep_left <= 0.0, m().players().size(), m().solo()])
			# (slow: the host stays until the mate has had his look - a host gone first sends him to the menu)
			var end_t := 24.0 if mode.begins_with("late") else (30.0 if mode == "slowhost" else 33.0)
			if step < 2 and t > end_t:
				step = 2
				out("RESULT %s end roster %d lobby %d ramp %s players %d" % [mode, m().roster().size(), Net.roster.size(), m().prep_left <= 0.0, m().players().size()])
				if mode != "slowhost":
					get_tree().quit()
			if t > 37.0:
				get_tree().quit()
		"host", "client":
			if mode == "client" and p and m().go and step < 10 and t > 12.0:
				step = 10
				Input.action_press("radio_talk")
				var smp := PackedFloat32Array()
				for i in 24000:
					smp.append(sin(i * 0.12) * 0.05 * (1.0 + sin(i * 0.001)))
				m().voice.test_speak(smp)
				out("client speaks on the radio (radio_tx %s)" % p.radio_tx())
			if mode == "client" and step != 10:
				_solo(p)
			if t > 25.0:
				out("RESULT players=%d aliens=%d" % [m().players().size(), m().aliens().size()])
				get_tree().quit()
	if t > (float(Game.cmd_arg("timeout", "1500")) if mode in ["squeeze", "newobj", "newfight", "obstacles"] else 300.0 if mode in ["sightshot", "scopelens", "lasttest", "lasthost", "lastclient", "marsdeep"] else 120.0) and mode != "campaign" and mode != "tactics" and mode != "dirtest":
		out("TIMEOUT")
		get_tree().quit()

func _aim_at(p: Node, pos: Vector3) -> void:
	var d: Vector3 = pos - (p.global_position + Vector3(0, 1.6, 0))
	p.rotation.y = atan2(-d.x, -d.z)
	p.pitch = atan2(d.y, Vector2(d.x, d.z).length())

func _nearest(p: Node) -> Node:
	var best: Node = null
	for a in m().aliens():
		if a.dead: continue
		if best == null or a.global_position.distance_to(p.global_position) < best.global_position.distance_to(p.global_position):
			best = a
	return best

func _solo(p: Node) -> void:
	if p == null: return
	if step == 0 and t > 3.0:
		step = 1
		p._click_lock = false
		out("teleport to the UFO, start the fight")
	if step == 1:
		var a := _nearest(p)
		if a == null:
			step = 2
			out("all aliens dead, going home")
			return
		# stand 6 m from the alien and shoot (a cheat: the test checks the rules, not the aim)
		if p.global_position.distance_to(a.global_position) > 7.0:
			var dir: Vector3 = (p.global_position - a.global_position)
			dir.y = 0
			p.global_position = a.global_position + dir.normalized() * 6.0 + Vector3(0, 0.3, 0)
		_aim_at(p, a.global_position + Vector3(0, 0.9, 0))
		if p._click_lock:
			Input.action_release("fire")    # let go once, like a hand after closing a menu
			Input.action_release("aim")
			return
		Input.action_press("fire")
		Input.action_press("aim")
		if p.weapon().is_empty() or int(p.weapon().get("loaded", 0)) == 0:
			Input.action_release("fire")
			# tap R (a held key only counts once)
			if Engine.get_physics_frames() % 4 < 2:
				Input.action_press("reload")
			else:
				Input.action_release("reload")
		else:
			Input.action_release("reload")
		if p.downed:
			out("RESULT downed in the fight, kills %d" % p.kills)
			if mode == "solo": get_tree().quit()
		if t > 90.0 and mode == "solo":
			out("RESULT timeout in fight, alive %d kills %d" % [m().alive_aliens(), p.kills])
			get_tree().quit()
	if step == 2:
		Input.action_release("fire")
		Input.action_release("aim")
		p.global_position = m().map["evac"] + Vector3(0, 0.3, 0)
		p.wants_evac = true      # Enter in the ship
		step = 3
	if step == 3 and m().finished and mode == "solo":
		out("RESULT finished, kills %d merc missions %d" % [p.kills, Game.merc["missions"]])
		get_tree().quit()

func _snap(name: String) -> void:
	var img := get_viewport().get_texture().get_image()
	img.save_png("user://" + name + ".png")
	out("screenshot " + ProjectSettings.globalize_path("user://" + name + ".png"))

func _shot(p: Node) -> void:
	if p == null: return
	p.hp = max(p.hp, 25.0)      # the camera must survive the photo session
	p.bleeding = 0.0
	var mp: Dictionary = m().map
	var plan := [
		[2.5, "01_briefing", func(): pass],
		[12.0, "02_skyranger", func(): pass],
		[16.0, "03_truck", func():
			out("truck at %s" % mp["truck"])
			if mp["truck"] != Vector3.ZERO:
				p.global_position = mp["truck"] + Vector3(6.5, 0.3, -3.0)
				_aim_at(p, mp["truck"] + Vector3(0, 0.8, 0))],
		[20.0, "04_house", func():
			if mp["house"] != Vector3.ZERO:
				p.global_position = mp["house"] + Vector3(0, 0.3, -2.5)
				_aim_at(p, mp["house"] + Vector3(-1.0, 1.0, 3.5))],
		[24.0, "05_cow", func():
			if not mp["cows"].is_empty():
				var c: Vector3 = mp["cows"][0]
				p.global_position = c + Vector3(3.5, 0.3, 3.5)
				_aim_at(p, c + Vector3(0, 0.4, 0))
			elif mp["circle"] != Vector3.ZERO:
				p.global_position = mp["circle"] + Vector3(0, 0.3, 7)
				_aim_at(p, mp["circle"])],
		[28.0, "06_lightning", func():
			var u: Vector3 = mp["ufo"]
			p.global_position = u + Vector3(-6, 0.3, 16)
			_aim_at(p, u + Vector3(0, 1.0, 0))
			m()._flash_t = 1.0],
		[32.0, "07_alien", func():
			var a := _nearest(p)
			if a:
				var fwd: Vector3 = -a.global_transform.basis.z
				p.global_position = a.global_position + fwd * 3.2 + Vector3(0, 0.3, 0)
				_aim_at(p, a.global_position + Vector3(0, 0.9, 0))
				p.light_on = true],
		[34.0, "07b_alien_flash", func():
			m()._flash_t = 1.0],
		[38.0, "09_ship", func():
			p.global_position = mp["evac"] + Vector3(5, 0.3, 13)
			_aim_at(p, mp["evac"] + Vector3(0, 1.0, -1))
			m()._flash_t = 1.0],
		[44.0, "10_mercs", func():
			# a look at two mercs and a grey, under the dropship lamp
			var ev: Vector3 = mp["evac"]
			var poses := [["idle", Vector3(-0.6, 0, 3.0), 0.3], ["crouch", Vector3(0.7, 0, 2.6), -0.4], ["prone", Vector3(0.0, 0, 1.0), 0.0]]
			for ps in poses:
				var mm := Game.model("merc")
				Game.apply_look(mm, {})
				m().add_child(mm)
				mm.global_position = ev + ps[1]
				mm.rotation.y = PI + ps[2]
				var ap: AnimationPlayer = mm.find_child("AnimationPlayer", true, false)
				ap.play(ps[0])
				if ps[0] == "prone":
					mm.rotation.x = PI / 2
					mm.position.y += 0.18
				for g in mm.find_children("Gear_Cap", "MeshInstance3D", true, false): g.visible = false
			p.global_position = ev + Vector3(0, 0.3, 5.6)
			_aim_at(p, ev + Vector3(0, 1.0, 2.6))
			p.light_on = true],
		[46.0, "11_reload", func():
			p.inv["rh"]["loaded"] = 0
			p._reload(p.inv["rh"], Game.ITEMS["rifle"])],
		[50.0, "12_dual", func():
			p.inv.erase("rh")
			p.inv["rh"] = {"id": "magnum", "loaded": 6}
			p.inv["lh"] = {"id": "scanner"}
			p._update_held()],
		[53.0, "13_knife_flare", func():
			p.inv["rh"] = {"id": "knife"}
			p.inv["lh"] = {"id": "flare"}
			p._update_held()],
		[56.0, "14_minigun", func():
			p.inv.erase("lh")
			p.inv["rh"] = {"id": "minigun", "loaded": 150}
			p._update_held()],
		[59.0, "15_sprint", func():
			p.inv["rh"] = {"id": "shotgun", "loaded": 6}
			p._update_held()
			Input.action_press("sprint")
			Input.action_press("move_forward")],
		[62.0, "16_autocannon", func():
			Input.action_release("sprint")
			Input.action_release("move_forward")
			p.inv["rh"] = {"id": "autocannon", "loaded": 8}
			p._update_held()],
		[65.0, "17_rocket", func():
			p.inv["rh"] = {"id": "rocket_launcher", "loaded": 1}
			p._update_held()],
		[68.0, "08_phantom", func():
			p.stress = 90.0
			m()._hallu_t = 0.0],
	]
	if step < plan.size():
		var e: Array = plan[step]
		if t > e[0] - (0.6 if e[1] in ["06_lightning", "07b_alien_flash", "09_ship"] else 2.5) and shots == step:
			e[2].call()
			shots += 1
		if t > e[0]:
			_snap(e[1])
			step += 1
	elif t > 69.0:
		out("phantom seen: %s" % (m()._phantom != null))
		get_tree().quit()

## Watch the aliens' brains: the merc stands still near the UFO.
var _ai_log := 0.0
func _ai(p: Node) -> void:
	if p == null: return
	if step == 0 and t > 1.0:
		step = 1
		p.global_position = m().map["ufo"] + Vector3(0, 0.3, 18)
		if Game.cmd_arg("skip", "") != "":
			m().t += float(Game.cmd_arg("skip", "0"))
			p.global_position = m().map["evac"] + Vector3(0, 0.3, 0)
			p.hp = 9999.0
	if p.downed and step < 3:
		pass
	if step == 1 and t > 40.0 and Game.veteran() and p.stress < 90:
		p.stress = 100.0   # force a panic test
	if step == 1 and t > 85.0:
		step = 2
		out("forcing the merc down to see if they drag him")
		p.hurt(999.0, p.global_position)
	_ai_log -= get_process_delta_time()
	if _ai_log <= 0:
		_ai_log = 3.0
		var l := []
		for a in m().aliens():
			l.append("%s:%s/%s d%.0f%s" % [a.name, a.S.keys()[a.state], a.phase, a.global_position.distance_to(p.global_position), " L" if a.lurking else ""])
		out("  vet=%s panic=%s pickups=%d calm=%s hp=%.0f carried=%d stress=%.0f | %s" % [Game.veteran(), p.panic, m().pickups.size(), m().calm(), p.hp, p.carried_by, p.stress, ", ".join(l)])
	if t > 115.0:
		out("RESULT ai watch done hp %.0f downed %s carried %d" % [p.hp, p.downed, p.carried_by])
		get_tree().quit()

## Tries every weapon on the nearest alien, then the baton, smoke, a mine.
var _ars_i := 0
var _ars_t := 0.0
const ARS := ["rocket_launcher", "magnum", "autocannon", "minigun", "shotgun", "knife", "stun_baton"]
var _ars_last := ""
func _arsenal(p: Node) -> void:
	if p == null or t < 3.0: return
	for al in m().aliens():
		var st := "%s:%s%.0f/%.0f" % [al.name, "C" if al.captured else ("X" if al.dead else ""), al.hp, al.stun_dmg]
		if not (st in _ars_last):
			pass
	var snap := ""
	for al in m().aliens():
		snap += "%s:%s%.0f/%.0f " % [al.name, "C" if al.captured else ("X" if al.dead else ""), al.hp, al.stun_dmg]
	if snap != _ars_last:
		_ars_last = snap
		out("  aliens " + snap)
	m().hud.inventory_open = false
	p.hp = max(p.hp, 30.0)
	_ars_t -= get_process_delta_time()
	var a := _nearest(p)
	if a == null:
		out("RESULT arsenal: all aliens down, kills %d captures %d" % [p.kills, p.captures])
		get_tree().quit()
		return
	if _ars_t <= 0:
		_ars_t = 2.5
		if _ars_i < ARS.size():
			var id: String = ARS[_ars_i]
			p.inv.erase("lh")
			p.inv["rh"] = {"id": id, "loaded": Game.mag_size(id)} if Game.ITEMS[id]["type"] == "weapon" else {"id": id}
			p._update_held()
			out("weapon %s, alien %s hp %.0f stun %.0f" % [id, a.name, a.hp, a.stun_dmg])
			_ars_i += 1
		elif _ars_i == ARS.size():
			m().add_smoke(a.global_position)
			out("smoke blocks: %s" % m().smoke_blocks(p.global_position + Vector3.UP, a.global_position + Vector3.UP))
			m().add_mine(a.global_position + Vector3(0, 0, 1.6), p.name, Vector3(0, 0, -1))      # (0.80 Claymore: the wire under him)
			_ars_i += 1
	var id2: String = p.item_in("rh").get("id", "")
	var reach := 1.2 if Game.ITEMS.get(id2, {}).get("type", "") == "melee" else 7.0
	var dir: Vector3 = (p.global_position - a.global_position)
	dir.y = 0
	if Game.ITEMS.get(id2, {}).get("type", "") == "melee":
		# from behind for the knife
		dir = a.global_transform.basis.z
	p.global_position = a.global_position + dir.normalized() * reach + Vector3(0, 0.3, 0)
	_aim_at(p, a.global_position + Vector3(0, 0.9, 0))
	p.spin = 1.0
	if Game.ITEMS.get(id2, {}).get("type", "") == "melee":
		p._melee("rh", Game.ITEMS[id2]) if p.fire_cd <= 0 else null
	else:
		var w: Dictionary = p.gun_in("rh")
		if not w.is_empty() and p.fire_cd <= 0 and int(w.get("loaded", 0)) > 0:
			p._shoot("rh", w, Game.ITEMS[id2])
	if t > 60.0:
		out("RESULT arsenal timeout kills %d captures %d" % [p.kills, p.captures])
		get_tree().quit()

## A look around a generated map (biome/time from the command line).
func _town(p: Node) -> void:
	if p == null: return
	p.hp = max(p.hp, 25.0)
	m().hud.inventory_open = false
	var mp: Dictionary = m().map
	var shots := [[11.0, "30_a", Vector3(36, 1.6, 30), Vector3(30, 1.4, 40)], [13.0, "31_b", mp["ufo"] + Vector3(-10, 1.5, 14), mp["ufo"] + Vector3(0, 1.5, 0)],
		[15.0, "32_c", mp["evac"] + Vector3(4, 1.6, 14), mp["evac"] + Vector3(4, 1.4, 30)]]
	if step < shots.size():
		var e: Array = shots[step]
		if t > e[0] - 1.5:
			p.global_position = e[2] - Vector3(0, 1.3, 0)
			_aim_at(p, e[3])
		if t > e[0]:
			_snap(e[1])
			step += 1
	elif t > 16.0:
		get_tree().quit()

## Line-up of the whole roster for screenshots (frozen, lit).
## --zoo=levit,ohar: only these.
func _zoo_list() -> Array:
	var only := Game.cmd_arg("zoo", "")
	return ZOO if only == "" else Array(only.split(","))

const ZOO := ["grey", "grey_velitel", "diskoll", "levit", "levit_velitel", "ohar", "jestetan", "jestetan_velitel", "lihnoun", "bijec", "bijec_velitel", "nador", "ohnivec", "myslodej", "kolos"]
## Fake speech into the voice system: snippets get stored, an alien plays one back.
var _vt := 0.0
func _voice_test(p: Node) -> void:
	if p == null: return
	_skip_brief()
	p.hp = 999.0
	var v: Node = m().voice
	if step == 0 and t > 1.0:
		step = 1
		m().t += 70.0
		v.mimic_t = 6.0
		var a0: Node = m().aliens()[0]
		a0.global_position = p.global_position + Vector3(14, 0, 0)
	_vt -= get_process_delta_time()
	if step == 1 and _vt <= 0:
		_vt = 3.0
		var smp := PackedFloat32Array()
		var dur := randf_range(1.0, 2.2)
		for i in int(dur * 11025):
			var x := float(i) / 11025.0
			var syl := maxf(0.0, sin(TAU * 3.5 * x))
			var f0 := 130.0 + 20.0 * sin(TAU * 0.8 * x)
			var w := sin(TAU * f0 * x) * 0.5 + sin(TAU * f0 * 2.0 * x) * 0.3 + sin(TAU * 700.0 * x) * 0.15
			smp.append(w * syl * 0.4)
		for i in 6000:
			smp.append(0.0)
		v.test_speak(smp)
		out("spoke %.1f s, talking=%s radio=%s" % [dur, v.talking, v.on_radio])
	if t > 60.0:
		out("RESULT voice: snippets %s" % [v.snippets.keys()])
		get_tree().quit()

## Baton held upright + three swing variants (screenshots mid-swing); ammo on the belt key.
func _club(p: Node) -> void:
	if p == null: return
	if p._swing > 0 and p.gun:
		out("  swing %.2f kind %d rot %s pos %s" % [1.0 - p._swing, p._swing_kind, p.gun.rotation.snapped(Vector3.ONE * 0.01), p.gun.position.snapped(Vector3.ONE * 0.01)])
	_skip_brief()
	p.hp = 999.0
	m().hud.inventory_open = false
	if step == 0 and t > 2.0:
		step = 1
		p.inv["rh"] = {"id": "stun_baton"}
		p.inv["b2"] = {"id": "shells"}
		p._update_held()
		p.light_on = true
	if step == 1 and t > 3.0:
		_snap("60_club_hold")
		step = 2
	for k in 3:
		var t0 := 4.0 + k * 1.5
		if step == 2 + k * 2 and t > t0:
			p._melee("rh", Game.ITEMS["stun_baton"])
			out("swing kind %d" % p._swing_kind)
			step += 1
		if step == 3 + k * 2 and t > t0 + float(Game.cmd_arg("swingt", "0.27")):
			_snap("61_club_swing_%d" % k)
			step += 1
	if step == 8 and t > 9.0:
		p.inv["rh"] = {"id": "shotgun", "loaded": 2}
		p._update_held()
		p._belt_key(2)
		out("belt key on shells: busy=%s rh=%s" % [p.busy_text, p.item_in("rh").get("id", "")])
		step = 9
	if step == 9 and t > 12.0:
		out("RESULT club: rh=%s loaded=%s" % [p.item_in("rh").get("id", ""), p.item_in("rh").get("loaded", -1)])
		get_tree().quit()

## Every HUD window with the longest texts it can get, checked for overflow.
var _uim_busy := false
func _ui_mission(p: Node) -> void:
	if p == null or _uim_busy or step > 0:
		return
	_uim_busy = true
	step = 1
	var h: Node = m().hud
	await get_tree().create_timer(1.0).timeout
	await _uic("m_briefing")
	m().hud._brief_t = float(m().hud._brief_len) / 40.0 - 0.05   # the whole text at once (the fade follows)
	m().hud._brief_lbl.visible_characters = -1
	await get_tree().process_frame
	await get_tree().process_frame
	await _uic("m_briefing_full")
	out("BRIEF len %d vis %d text %s" % [m().hud._brief_len, m().hud._brief_lbl.visible_characters, m().hud._brief_lbl.text.replace("\n", " | ")])
	# the same with the place on the map (a campaign mission has lat/lon)
	var keep_bg: Node = h._brief_bg
	keep_bg.visible = false
	Net.mission_params["lat"] = 49.4
	Net.mission_params["lon"] = 15.6
	Net.mission_params["type_name"] = "Teroristický útok"
	h.briefing(m()._briefing_text() + "\nPočasí: hustá mlha.")
	h._brief_lbl.visible_characters = -1
	await get_tree().process_frame
	await _uic("m_briefing_map")
	h._brief_bg.queue_free()
	h._brief_bg = keep_bg
	keep_bg.visible = true
	Net.mission_params.erase("lat")
	Net.mission_params.erase("lon")
	_skip_brief()
	await get_tree().create_timer(3.0).timeout
	h.message("[RÁDIO] Pilot: Ztrácím signál od Vendula Sokolová! Někdo k ní běžte, než ji něco odtáhne do tmy. Opakuji, ztrácím signál!", 5.0)
	h.radio_from("Zdeněk Kopecký")
	p.inv["rh"] = {"id": "stun_baton"}
	p.inv["lh"] = {"id": "magnum", "loaded": 6}
	p._update_held()
	await _uic("m_hud")
	h._open_inventory()
	await _uic("m_inventory")
	h._close_inventory()
	h._pause()
	await _uic("m_pause")
	for pg in ["set", "keys", "voice"]:
		h._pause_page(pg)
		await _uic("m_pause_" + pg)
	h._leave_pressed()
	await _uic("m_pause_leave")
	h._resume()
	h.pause_panel.visible = false
	h.paused = false
	var lines := []
	for i in 4:
		lines.append("Bořek Krejčí %d - zabití 12, zajato 3 - v bezvědomí" % i)
	lines.append("Civilisté: zachráněno 3, mrtvých 4, ztraceno ve tmě 1")
	h.show_result("MISE NEÚSPĚŠNÁ", "Tým se stáhl z mise.\n\n" + "\n".join(lines) + "\n\nTvůj voják: zraněn - uzdraví se za 120 min\nZkušenosti +345  (Desátník)\nPOVÝŠEN: Desátník! Přesnost +3, Odvaha +2. Vyber si talent v menu Můj voják.\n\nTeror (Městečko u Jihlavy): neúspěch. Odměna 120 kr, důvěra -14. Padlí: 2. Civilisté: zachráněno 3, mrtvých 4.")
	await _uic("m_result_text")
	h.result_panel.queue_free()
	var team := []
	for i in 4:
		team.append(["Bořek Krejčí-Novotný %d" % i, 12, 3, "v bezvědomí" if i == 1 else "v pořádku"])
	h.show_result("MISE NEÚSPĚŠNÁ", "x", {"why": "Tým se stáhl z mise.", "team": team, "kills": 48, "caps": 12, "civ": [3, 4],
		"fate": "zraněn - uzdraví se za 120 min", "more": "Zkušenosti +345  (Desátník)\nPOVÝŠEN: Desátník! Přesnost +3, Odvaha +2. Vyber si talent v menu Můj voják.\nTvůj žold: +120 kr (máš 1 340 kr)",
		"camp": "Teror (Městečko u Jihlavy): neúspěch. Odměna 120 kr, důvěra -14. Padlí: 2. Civilisté: zachráněno 3, mrtvých 4. Ztracená výstroj: 2× Zás. puška, Granát, Lékárnička, Plazmová puška.", "quality": "Slabé"})
	await _uic("m_result")
	get_tree().quit()

## Stance icons and the out-of-breath sprint lock.
func _stance(p: Node) -> void:
	if p == null or step > 0:
		return
	step = 1
	_skip_brief()
	await get_tree().create_timer(3.5).timeout
	m().hud.inventory_open = false
	for e in [["stand", false, false], ["crouch", true, false], ["prone", false, true]]:
		p.crouching = e[1]
		p.prone = e[2]
		await get_tree().create_timer(0.4).timeout
		p.crouching = e[1]
		p.prone = e[2]
		get_viewport().get_texture().get_image().save_png("user://stance_%s.png" % e[0])
	p.crouching = false
	p.prone = false
	# sprint until out of breath: count how often sprint flips while Shift stays held
	Input.action_press("sprint")
	Input.action_press("move_forward")
	var flips := 0
	var last: bool = p.sprinting
	for i in 600:
		await get_tree().physics_frame
		if p.sprinting != last:
			flips += 1
			last = p.sprinting
		if i == 300:
			get_viewport().get_texture().get_image().save_png("user://stance_sprint.png")
	out("stamina %.1f winded %s flips %d" % [p.stamina, p._winded, flips])
	get_viewport().get_texture().get_image().save_png("user://stance_winded.png")
	Input.action_release("sprint")
	for i in 300:
		await get_tree().physics_frame
	Input.action_press("sprint")
	await get_tree().physics_frame
	await get_tree().physics_frame
	out("RESULT stance: after rest stamina %.1f sprinting again %s" % [p.stamina, p.sprinting])
	get_tree().quit()

## One weapon in the hands: 1 / 2 / belt / Q / radio, checked step by step.
func _invtest(p: Node) -> void:
	if p == null or step > 0:
		return
	step = 1
	_skip_brief()
	await get_tree().create_timer(3.0).timeout
	m().hud.inventory_open = false
	m().set_process(false)
	for a in m().aliens():
		a.queue_free()
	var show := func(tag: String) -> void:
		var d := {}
		for sl in ["rh", "lh", "back", "side", "b0", "b1", "b2", "b3"]:
			d[sl] = p.item_in(sl).get("id", "-")
		out("%s  rh=%s back=%s side=%s belt=%s,%s,%s,%s home=%s" % [tag, d.rh, d.back, d.side, d.b0, d.b1, d.b2, d.b3, p.item_in("rh").get("home", "")])
	var wait := func() -> void:
		await get_tree().process_frame
		while p.busy > 0:
			await get_tree().process_frame
		await get_tree().process_frame
	show.call("start")
	p._weapon_key("side"); await wait.call(); show.call("key2")
	p._weapon_key("back"); await wait.call(); show.call("key1")
	var bi := -1
	for i in 4:
		var it: Dictionary = p.item_in("b%d" % i)
		if not it.is_empty() and Game.ITEMS[it["id"]]["type"] != "ammo":
			bi = i
			break
	if bi >= 0:
		p._belt_key(bi); await wait.call(); show.call("belt%d" % (bi + 3))
	p._q_swap(false); await wait.call(); show.call("Q")
	p._q_swap(false); await wait.call(); show.call("Q again")
	p._weapon_key("back"); await wait.call(); show.call("key1")
	p._weapon_key("back"); await wait.call(); show.call("key1 again (holster)")
	p._q_swap(false); await wait.call(); show.call("Q")
	# digging in the pack and bandaging, first person
	var ps := ""
	for sl in ["p0", "p1", "p2", "p3", "p4", "p5"]:
		if not p.item_in(sl).is_empty():
			ps = sl
			break
	if ps != "":
		p.draw_slot(ps)
		for i in 6:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("user://fp_dig.png")
		await wait.call()
	p.hp = p.max_hp - 5.0
	p.bleeding = 1.0
	p._heal_self()
	for i in 8:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("user://fp_bandage.png")
	out("act during bandage: %d busy=%s" % [p.act, p.busy_text])
	await wait.call()
	# radio with the rifle: the gun goes down first, then the radio comes up
	Input.action_press("radio_talk")
	var t0 := Time.get_ticks_msec()
	while not p.radio_up and Time.get_ticks_msec() - t0 < 3000:
		await get_tree().process_frame
	out("radio up after %d ms, lowered %.2f, left=%s, tx=%s" % [Time.get_ticks_msec() - t0, p._radio_lower, p.held_l, p.radio_tx()])
	Input.action_release("radio_talk")
	for i in 30:
		await get_tree().process_frame
	out("radio down: up=%s lowered %.2f left=%s" % [p.radio_up, p._radio_lower, p.held_l])
	# the loadout rules
	out("refuse lh rifle: " + Game.slot_refuse("lh", "rifle"))
	out("refuse side rifle: " + Game.slot_refuse("side", "rifle"))
	out("RESULT invtest done")
	get_tree().quit()

## Third-person look at our own mercenary in every stance (gun in the hands, prone on the belly).
func _pose(p: Node) -> void:
	if p == null or step > 0:
		return
	step = 1
	_skip_brief()
	await get_tree().create_timer(3.5).timeout
	m().hud.inventory_open = false
	m().hud.visible = false
	m().set_process(false)          # no judging: a lone downed mercenary would end the mission
	p.global_position = m().map["evac"] + Vector3(0, 40.3, 0)
	var fl := MeshInstance3D.new()
	var fm := BoxMesh.new()
	fm.size = Vector3(10, 0.2, 10)
	fl.mesh = fm
	fl.material_override = Game.mat("grass", 0.5)
	m().add_child(fl)
	fl.global_position = p.global_position + Vector3(0, -0.4, 0)
	var fsb := StaticBody3D.new()
	var fcs := CollisionShape3D.new()
	var fbs := BoxShape3D.new()
	fbs.size = fm.size
	fcs.shape = fbs
	fsb.add_child(fcs)
	fl.add_child(fsb)
	p.body.visible = true
	var cam := Camera3D.new()
	m().add_child(cam)
	cam.global_position = p.global_position + Vector3(2.2, 1.0, -1.6)
	cam.look_at(p.global_position + Vector3(0, 0.75, 0))
	cam.make_current()
	var l := OmniLight3D.new()
	l.light_energy = 4.0
	l.omni_range = 8.0
	m().add_child(l)
	l.global_position = p.global_position + Vector3(2, 2.5, -1)
	p.set_physics_process(false)
	for a in m().aliens():
		a.queue_free()
	p.gun.visible = false
	p.gun_l.visible = false
	if Game.cmd_arg("kit", "") != "":
		# the full kit on show: armour, backpack, belt, medkit, helmet; the camera all round
		p.armor = "vesta"
		p.inv["b0"] = {"id": "rifle_clip"}
		p.inv["b1"] = {"id": "rifle_clip"}
		p.inv[Game.pack_slots()[0]] = {"id": "medkit"}
		p.inv["p0"] = {"id": "medkit"}
		p.gear = p._gear_mask()
		p._apply_gear()
		Game.apply_look(p.merc_model, {"gear": "helmet", "hair": "buzz"})
		for e2 in [["kit_front", Vector3(0.9, 1.0, -2.4)], ["kit_side", Vector3(2.6, 1.0, 0.0)], ["kit_back", Vector3(-0.6, 1.0, 2.5)]]:
			cam.global_position = p.global_position + e2[1]
			cam.look_at(p.global_position + Vector3(0, 0.9, 0))
			for i in 20:
				p._animate_body(1.0 / 30.0)
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png("user://pose_%s.png" % e2[0])
		get_tree().quit()
		return
	var shots := [["stand", false, false, false, false], ["crouch", true, false, false, false], ["prone", false, true, false, false]]
	var only := Game.cmd_arg("only", "")
	if only != "":
		shots = []
	for e in shots:
		p.crouching = e[1]; p.prone = e[2]; p.downed = e[3]; p.dead = e[4]
		for i in 40:
			p._animate_body(1.0 / 30.0)
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("user://pose_%s.png" % e[0])
	p.prone = false
	for id in (Game.cmd_arg("items", "knife,shotgun").split(",") if only == "" else []):
		p.inv["rh"] = {"id": id, "loaded": 5}
		p.inv.erase("lh")
		p._update_held()
		p.act = 0
		for i in 20:
			p._animate_body(1.0 / 30.0)
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("user://pose_item_%s.png" % id)
		if Game.ITEMS[id]["type"] == "melee" or id == "shotgun":
			p.act = 2 if id != "shotgun" else 1
			p._act_t = 0.0
			for i in 6:
				p._animate_body(1.0 / 30.0)
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png("user://pose_item_%s_act.png" % id)
			p.act = 0
	# talking on the radio with a long gun
	p.inv["rh"] = {"id": "rifle", "loaded": 5}
	p._update_held()
	p.held_l = "radio"
	p._show_items(p.held, "radio", p.held_back)
	for i in 20:
		p._animate_body(1.0 / 30.0)
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("user://pose_item_zradio.png")
	# emotes and idling (salute, at ease, hands on the hips), reloads seen from outside
	p.held_l = ""
	var fwd0: Vector3 = -p.merc_model.global_transform.basis.z.normalized()
	cam.global_position = p.global_position + fwd0 * 2.4 + fwd0.cross(Vector3.UP) * 0.9 + Vector3(0, 1.2, 0)
	cam.look_at(p.global_position + Vector3(0, 1.0, 0))
	for em in [["zsalute", 1], ["zatease", 2], ["zhips", 0]]:
		p.inv.erase("rh")
		p._update_held()
		p.emote = em[1]
		p._idle_t = 0.0
		if Game.cmd_arg("quick", "") != "" and em[0] != "zsalute":
			pass
		for i in (160 if em[1] == 0 else 30):
			p._animate_body(1.0 / 30.0)
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("user://pose_%s.png" % em[0])
	p.emote = 0
	for rl in ["pistol", "shotgun", "rifle"]:
		p.inv["rh"] = {"id": rl, "loaded": 1}
		p._update_held()
		p.act = 1
		p._act_t = 0.0
		for i in 12:
			p._animate_body(1.0 / 30.0)
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("user://pose_zreload_%s.png" % rl)
	p.act = 0
	p.inv.erase("rh")
	p._update_held()
	cam.global_position = p.global_position + Vector3(2.2, 1.0, -1.6)
	cam.look_at(p.global_position + Vector3(0, 0.75, 0))
	# wounds through the armour + blood of a few races on the floor
	p.held_l = ""
	p._show_items("", "", p.held_back)
	p.hp = p.max_hp * 0.1
	p._wounds()
	var cols := [Color(0.35, 1.0, 0.45), Color(0.5, 0.45, 1.0), Color(1.0, 0.55, 0.12), Color(0.2, 0.95, 1.0), Color(0.35, 0.02, 0.02)]
	for k in cols.size():
		Game.blood_splat(m(), p.global_position + Vector3(0.9 - k * 0.45, 0.5, -0.9), cols[k], 0.4, k < 4)
	for i in 10:
		p._animate_body(1.0 / 30.0)
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("user://pose_zwound.png")
	var fwd: Vector3 = -p.merc_model.global_transform.basis.z.normalized()
	cam.global_position = p.global_position + fwd * 0.8 + Vector3(0, 1.62, 0) + fwd.cross(Vector3.UP) * 0.25
	cam.look_at(p.global_position + Vector3(0, 1.4, 0))
	await get_tree().process_frame
	await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("user://pose_zwound_face.png")
	cam.global_position = p.global_position + Vector3(2.2, 1.0, -1.6)
	cam.look_at(p.global_position + Vector3(0, 0.75, 0))
	for e2 in [["zdowned", true, false], ["zdead", false, true]]:
		p.downed = e2[1]; p.dead = e2[2]
		for i in 40:
			p._last_body_pos -= Vector3(0, 0, 0.02)     # make the crawl move
			p._animate_body(1.0 / 30.0)
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("user://pose_%s.png" % e2[0])
	get_tree().quit()

func _rlanim(p: Node) -> void:
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	m().hud.inventory_open = false
	p.set_physics_process(false)
	p.global_position = m().map["evac"] + Vector3(0, 40, 8)     # up in the sky: nothing in the way
	p.rotation.y = PI
	p.pitch = 0.0
	p.flash.visible = false
	for id in Game.cmd_arg("rlguns", "pistol,magnum").split(","):
		p.inv["rh"] = {"id": id.trim_suffix("2"), "loaded": 0}
		p.inv.erase("lh")
		if id.ends_with("2"):
			p.inv["lh"] = {"id": "pistol", "loaded": 12}
		if id == "aim":
			p.inv["rh"] = {"id": "pistol", "loaded": 12}
			p._update_held()
			for a in 2:
				p.aiming = a == 1
				for k in 25:
					p._viewmodel_motion(0.05, 0.0)
				await get_tree().process_frame
				await get_tree().process_frame
				get_viewport().get_texture().get_image().save_png("user://rl_aim_%d.png" % a)
			continue
		id = id.trim_suffix("2") if not id.ends_with("2") else id
		p._update_held()
		await get_tree().process_frame
		var phs := [0.0, 0.18, 0.3, 0.45, 0.68, 0.76, 1.0] if id.begins_with("pistol") else [0.0, 0.2, 0.5, 0.7, -1.0]
		if Game.cmd_arg("dense", "") == "1":
			phs = []
			var n := 34 if id == "pistol" else 14
			for j in n:
				phs.append(float(j) / (n - 1))
			if id == "magnum":
				phs += [0.0, 0.3, 0.6, 0.9, -1.0, -1.0, -1.0]
		for i in phs.size():
			var ph: float = phs[i]
			if ph < 0:
				p.busy = 0.0
				p.busy_text = ""
				for k in 3:
					p._viewmodel_motion(0.05, 0.0)
			else:
				p.busy_total = 1.7 if id.begins_with("pistol") else 0.7
				p.busy = p.busy_total * (1.0 - ph) + 0.0001
				p.busy_text = "Přebíjím" if id.begins_with("pistol") else "Přebíjím po náboji"
				for k in (25 if Game.cmd_arg("dense", "") != "1" else 4):
					p._viewmodel_motion(0.05, 0.0)
			await get_tree().process_frame
			await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png("user://rl_%s_%d.png" % [id, i])
	get_tree().quit()

func _ufoshot(p: Node) -> void:
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	m().hud.inventory_open = false
	p.set_physics_process(false)
	var races := []
	for a in m().aliens():
		races.append(a.race)
		if Game.cmd_arg("keep", "") == "" or not a.race in ["mozek", "pylon"]:
			a.queue_free()
	out("RACES %s brain=%s" % [races, m().map.get("brain", "-")])
	var u: Vector3 = m().map["ufo"]
	var door: Vector3 = m().map["ufo_door"]
	var out := (door - u)
	out.y = 0
	out = out.normalized()
	var shots := [["out", u + out * (40.0 if m().map.has("brain") else 26.0) + Vector3(6, 4.5, 0), u + Vector3(0, 1.5, 0)],
		["door", door + out * 2.5 + Vector3(0, 0.3, 0), u],
		["in", door - out * 2.6 + Vector3(0, 0.3, 0), u - out * 3.0]]
	if String(m().map.get("ufo_kind", "")) in ["battleship", "supply"]:
		shots = [["out", u + Vector3(-34, 14, -40), u + Vector3(0, 3, 0)], ["door", door + Vector3(0, 0.3, -6.0), u],
			["gallery", u + Vector3(3.5, 4.9, -4.0), u + Vector3(-2.0, 5.5, 3.0)], ["up", u + Vector3(-15.0 + 3.5, 4.9, -4.0), u + Vector3(-16.0, 5.8, 1.0)]]
		for k in [[0, 0], [-1, 0], [1, 0], [0, 1], [-1, 1], [1, 1]]:
			var sc: Vector3 = u + Vector3(k[0] * 15.0, 0, k[1] * 15.0)
			shots.append(["sec%d_%d" % [k[0] + 1, k[1]], sc + Vector3(3.5, 0.3, -4.5), sc + Vector3(-1.0, 1.0, 1.0)])
	if m().map.has("brain"):
		shots = [shots[0], ["door", u + out * 16.0 + Vector3(0, 0.3, 0), u],
			["in", u + out * 9.0 + Vector3(2, 0.3, 0), m().map["brain"] + Vector3(0, 1.2, 0)]]
	for e in shots:
		p.global_position = e[1]
		_aim_at(p, e[2])
		p.flash.visible = true
		m().env.ambient_light_energy = 0.6 if e[0] != "out" else 2.0
		m().env.fog_enabled = e[0] != "out"
		m().env.volumetric_fog_enabled = false
		await get_tree().create_timer(1.5).timeout
		get_viewport().get_texture().get_image().save_png("user://ufo_%s_%s.png" % [m().map.get("ufo_kind", "?"), e[0]])
	get_tree().quit()

## Overview pictures of a whole map (daylight helps to see the tiles).
func _mapshot(p: Node) -> void:
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	m().hud.visible = false
	var size: float = m().map["size"]
	var cam := Camera3D.new()
	cam.far = 400
	m().add_child(cam)
	var c := Vector3(size / 2, 0, size / 2)
	m().env.fog_density = 0.0015
	m().env.volumetric_fog_enabled = false
	for i in 4:
		var pos: Vector3 = [c + Vector3(-size * 0.55, size * 0.55, size * 0.75), c + Vector3(size * 0.6, size * 0.45, -size * 0.5), c + Vector3(0, size * 0.25, size * 0.2), c + Vector3(0, size * 1.05, 0.01)][i]
		cam.global_position = pos
		cam.look_at(c if i != 2 else Vector3(m().map["ufo"]), Vector3.UP)
		cam.make_current()
		await get_tree().create_timer(1.0).timeout
		get_viewport().get_texture().get_image().save_png("user://map_%s_%d.png" % [Game.cmd_arg("biome", "farm"), i])
	var nmap0: RID = m().get_world_3d().navigation_map
	for lk in m().find_children("*", "NavigationLink3D", true, false):
		var sp: Vector3 = lk.global_transform * lk.start_position
		var ep: Vector3 = lk.global_transform * lk.end_position
		var cs := NavigationServer3D.map_get_closest_point(nmap0, sp)
		var ce := NavigationServer3D.map_get_closest_point(nmap0, ep)
		out("LINK start %s near %s (%.2f)  end %s near %s (%.2f) map_ok=%s links_on_map=%d radius=%.2f" % [sp, cs, cs.distance_to(sp), ep, ce, ce.distance_to(ep), lk.get_navigation_map() == nmap0, NavigationServer3D.map_get_links(nmap0).size(), NavigationServer3D.map_get_link_connection_radius(nmap0)])
		var lp := NavigationServer3D.map_get_path(nmap0, cs, ce, false)
		out("LINK path %s" % [lp])
	# close-ups of the new places, from eye height at a corner of their block
	var seen := {}
	var k := 0
	for lm in m().map.get("landmarks", []):
		if seen.has(lm[0]) or k >= 6:
			continue
		seen[lm[0]] = true
		var o: Vector3 = lm[1]
		var mid := o + Vector3(6, 0, 6)
		var toc := (c - mid)
		toc.y = 0
		toc = toc.normalized() if toc.length() > 0.1 else Vector3(1, 0, 0)
		cam.global_position = mid + toc * 9.5 + Vector3(0, 2.4, 0)
		cam.look_at(mid + Vector3(0, 1.2, 0), Vector3.UP)
		await get_tree().create_timer(0.8).timeout
		get_viewport().get_texture().get_image().save_png("user://lm_%s_%s.png" % [Game.cmd_arg("biome", "farm"), lm[0]])
		k += 1
		if lm[0] in ["house2", "cabin", "warehouse"]:
			# can they walk upstairs? (navigation path from the yard to the upper floor)
			var up: Vector3 = {"house2": o + Vector3(3.8, 3.1, 7.2), "cabin": o + Vector3(5.2, 2.7, 8.0), "warehouse": o + Vector3(3.5, 3.06, 9.3)}[lm[0]]
			var nmap: RID = m().get_world_3d().navigation_map
			var path := NavigationServer3D.map_get_path(nmap, NavigationServer3D.map_get_closest_point(nmap, o + Vector3(6, 0, 0.5)), NavigationServer3D.map_get_closest_point(nmap, up), true)
			out("NAVUP %s: path %d points, end y %.2f (want %.2f)  start %s target %s closest %s path %s" % [lm[0], path.size(), path[path.size() - 1].y if path.size() > 0 else -1.0, up.y, o + Vector3(6, 0, 0.5), up, NavigationServer3D.map_get_closest_point(nmap, up), path])
			var nm: NavigationMesh = m().get_node("Nav").navigation_mesh if m().has_node("Nav") else null
			if nm == null:
				for ch in m().find_children("*", "NavigationRegion3D", true, false):
					nm = ch.navigation_mesh
			var hi := 0
			var near_up := 99.0
			for v in nm.get_vertices():
				if v.y > 1.5:
					hi += 1
					near_up = minf(near_up, Vector2(v.x - up.x, v.z - up.z).length())
			out("NAVUP verts above 1.5 m: %d, nearest to target %.1f m, closest point %s" % [hi, near_up, NavigationServer3D.map_get_closest_point(nmap, up)])
			if lm[0] == "house2":
				var cc := o + Vector3(1.8, 0, 2.2)
				var pts := {"door_out": cc + Vector3(3.6, 0, -1.0), "inside": cc + Vector3(3.6, 0, 1.5), "right_room": cc + Vector3(5.5, 0, 4.0), "ramp_foot": cc + Vector3(7.3, 0, 0.8), "ramp_mid": cc + Vector3(7.3, 1.55, 3.6), "landing": cc + Vector3(7.3, 3.1, 7.4), "upstairs": cc + Vector3(3.0, 3.1, 5.0)}
				var cnt := 0
				for v in nm.get_vertices():
					var lv: Vector3 = v - cc
					if lv.x > 6.3 and lv.x < 8.4 and lv.z > 0 and lv.z < 8 and v.y > 0.6 and v.y < 3.0:
						cnt += 1
						if cnt < 12: out("RAMPV %s" % lv)
				out("RAMPV count %d" % cnt)
				var names := pts.keys()
				for a in names.size() - 1:
					var pa: Vector3 = NavigationServer3D.map_get_closest_point(nmap, pts[names[a]])
					var pb: Vector3 = NavigationServer3D.map_get_closest_point(nmap, pts[names[a + 1]])
					var pp := NavigationServer3D.map_get_path(nmap, pa, pb, true)
					out("SEG %s %s -> %s %s : end %s ok=%s" % [names[a], pa, names[a + 1], pb, pp[pp.size() - 1] if pp.size() else "-", pp.size() > 0 and pp[pp.size() - 1].distance_to(pb) < 0.5])
			# and a look from up there
			cam.global_position = up + Vector3(0, 1.6, 0)
			cam.look_at(up + Vector3(-3, 1.2, -3), Vector3.UP)
			await get_tree().create_timer(0.8).timeout
			get_viewport().get_texture().get_image().save_png("user://lm_%s_%s_up.png" % [Game.cmd_arg("biome", "farm"), lm[0]])
	get_tree().quit()

func _wshot(p: Node) -> void:
	if p == null or step > 0:
		return
	step = 1
	_skip_brief()
	await get_tree().create_timer(3.5).timeout
	m().hud.inventory_open = false
	p.global_position = m().map["ufo"] + Vector3(4, 0.3, 16)
	_aim_at(p, m().map["ufo"] + Vector3(0, 1.0, 0))
	if Game.cmd_arg("lh", "") != "":
		# what is in the hands (e.g. --lh=stit --rh=pistol: the view through the shield)
		p.inv["rh"] = {"id": Game.cmd_arg("rh", "pistol"), "loaded": 10}
		p.inv["lh"] = {"id": Game.cmd_arg("lh", "")}
		p._update_held()
		if Game.cmd_arg("up", "") != "":
			Input.action_press("aim")
	await get_tree().create_timer(1.5).timeout
	get_viewport().get_texture().get_image().save_png("user://weather_%s.png" % m().weather)
	get_tree().quit()

## 0.57: the rifle with parts, through its sights: user://sight_<name>.png - from the hip, aimed
## with the factory red dot, aimed through the 2x scope (+ the scope's own picture), with a bayonet
## and a stab on V. RESULT line: the eye on the sight line, scope radius, weight and times.
## (2026-11-26) Scopes seen from behind (Ari: "rifle, scope V2, still that black mess"): the
## eyepiece must show the scope's picture at the hip, while coming up to the eye and at the eye,
## never a black disc. Pictures user://scopelens_<gun>_<hip|rise|eye>.png, a line per gun:
## lens = the eyepiece glass got the picture material, dark = share of near-black pixels in the
## middle of the screen.
func _scopelens(p: Node) -> void:
	if p == null or step > 0 or not m().started():
		return
	step = 1
	_skip_brief()
	await get_tree().create_timer(3.0).timeout
	m().hud.inventory_open = false
	p.global_position = m().map["ufo"] + Vector3(4, 0.3, 16)
	_aim_at(p, m().map["ufo"] + Vector3(0, 1.0, 0))
	if Game.cmd_arg("inside", "") != "":
		p.global_position = m().map["ufo"] + Vector3(0, 0.3, 0)
		_aim_at(p, m().map["ufo"] + Vector3(6, 1.2, 0))
	p.inv.erase("lh")
	p.merc = p.merc.duplicate(true)
	for a in m().aliens():
		a.queue_free()
	var bad := 0
	for setup in [["rifle", {"optika": "optika"}], ["sniper", {}], ["rocket_launcher", {"optika": "optika"}]]:
		var fit: Dictionary = p.merc.get("fit", {})
		fit[setup[0]] = setup[1]
		p.merc["fit"] = fit
		p.inv["rh"] = {"id": setup[0], "loaded": 5}
		p._shown = "-"
		p._update_held()
		await get_tree().create_timer(1.2).timeout
		var lens: bool = p.scope_lens_on()
		var line := "%s lens=%s" % [setup[0], lens]
		for st in ["hip", "rise", "eye"]:
			if st == "rise":
				# slowed down: the gun half way up to the eye, the eye not yet behind the scope
				Engine.time_scale = 0.2
				Input.action_press("aim")
				for f in 12:
					await get_tree().process_frame
					if f % 3 == 2 and f < 11:
						get_viewport().get_texture().get_image().save_png("user://scopelens_%s_rise%d.png" % [setup[0], f / 3])
				# the eyepiece must show the picture while the gun comes up
				if not p.scope_lens_on():
					bad += 1
				line += " settled=%s" % p._sight_on
			elif st == "eye":
				Engine.time_scale = 1.0
				await get_tree().create_timer(1.4).timeout
			var img := get_viewport().get_texture().get_image()
			img.save_png("user://scopelens_%s_%s.png" % [setup[0], st])
			# near-black share in the middle third of the screen
			var w := img.get_width()
			var h := img.get_height()
			var n := 0
			var dk := 0
			for y in range(h / 3, h * 2 / 3, 4):
				for x in range(w / 3, w * 2 / 3, 4):
					var c := img.get_pixel(x, y)
					n += 1
					if c.r + c.g + c.b < 0.12:
						dk += 1
			var share := float(dk) / maxf(1.0, float(n))
			line += " %s dark=%.2f" % [st, share]
			if share > 0.25 and st != "eye":
				bad += 1
		Input.action_release("aim")
		await get_tree().create_timer(0.6).timeout
		if not lens:
			bad += 1
		out("[SCOPELENS] " + line)
	out("RESULT scopelens bad %d" % bad)
	get_tree().quit()

func _sightshot(p: Node) -> void:
	if p == null or step > 0 or not m().started():
		return
	step = 1
	_skip_brief()
	await get_tree().create_timer(3.0).timeout
	m().hud.inventory_open = false
	p.global_position = m().map["ufo"] + Vector3(4, 0.3, 16)
	_aim_at(p, m().map["ufo"] + Vector3(0, 1.0, 0))
	if Game.cmd_arg("inside", "") != "":
		# (a dark room: the glass of the sight must not show as a haze)
		p.global_position = m().map["ufo"] + Vector3(0, 0.3, 0)
		_aim_at(p, m().map["ufo"] + Vector3(6, 1.2, 0))
	p.inv.erase("lh")
	p.inv["rh"] = {"id": "rifle", "loaded": 30}
	p.merc = p.merc.duplicate(true)      # (the test's parts never reach the saved soldier)
	for a in m().aliens():
		a.queue_free()      # (the long run through every gun: nobody shoots the tester)
	var res := []
	for setup in [["hip", {"optika": "kolimator_t"}, false], ["dot", {"optika": "kolimator_t", "spodek": "rukojet", "bok_l": "svitilna"}, true],
			["scope", {"optika": "optika", "hlaven": "tlumic", "bok_p": "laser"}, true], ["bayonet", {"optika": "kolimator_t", "hlaven": "bajonet"}, false]]:
		var fit: Dictionary = p.merc.get("fit", {})
		fit["rifle"] = setup[1]
		p.merc["fit"] = fit
		p._shown = "-"
		p._update_held()
		if setup[2]:
			await get_tree().create_timer(0.8).timeout
			Input.action_press("aim")
			if Game.cmd_arg("rise", "") != "":
				# the gun coming up to the eye, frame by frame (user://rise_<name>_N.png)
				for f in 30:
					await get_tree().process_frame
					if f % 3 == 0:
						get_viewport().get_texture().get_image().save_png("user://rise_%s_%d.png" % [setup[0], f / 3])
		await get_tree().create_timer(1.6).timeout
		get_viewport().get_texture().get_image().save_png("user://sight_%s.png" % setup[0])
		for mi in p.gun.find_children("*", "MeshInstance3D", true, false):
			for i in mi.get_surface_override_material_count():
				var om = mi.get_surface_override_material(i)
				if om == Game.glass_mat() or om == Game.sight_glass_mat():
					out("[GLASS] %s %s/%s surf %d -> %s visible %s" % [setup[0], mi.get_parent().name, mi.name, i, "sight" if om == Game.sight_glass_mat() else "WINDOW", mi.is_visible_in_tree()])
		if setup[0] == "dot":
			# walking about with the red dot at the eye: the eye must stay on the sight
			var doff := 0
			var saved := false
			var p0: Vector3 = p.global_position
			for mv in ["move_back", "move_left", "move_right"]:
				Input.action_press(mv)
				for f in 45:
					await get_tree().process_frame
					if not p._sight_on:
						doff += 1
						if not saved:
							saved = true
							get_viewport().get_texture().get_image().save_png("user://sight_dot_off.png")
				Input.action_release(mv)
			res.append("dot_walk off_frames=%d moved=%.1f" % [doff, p.global_position.distance_to(p0)])
			out("[SIGHT] " + res[-1])
		if setup[0] == "scope" and p.scope_texture():
			p.scope_texture().get_image().save_png("user://sight_scope_view.png")
		res.append("%s mode=%s on=%s r=%.0f fov=%.1f kg=%d ads=%.2f" % [setup[0], p.sight_mode(), p._sight_on, p.scope_r, p.cam.fov, p.carried_weight(), Game.part_mult("rifle", "ads", p.merc)])
		if setup[0] == "scope":
			# firing through the scope: the eye stays in the eyepiece through the recoil (the picture must not go out)
			var wp: Dictionary = p.gun_in("rh")
			var shots0: int = int(wp.get("loaded", 0))
			var off := 0
			var r0: float = p.scope_r
			var rmax := 0.0
			Input.action_press("fire")
			for f in 40:
				await get_tree().process_frame
				if not p._sight_on:
					off += 1
				rmax = maxf(rmax, absf(p.scope_r - r0))
			Input.action_release("fire")
			res.append("scope_fire shots=%d off_frames=%d r_jump=%.1f" % [shots0 - int(wp.get("loaded", 0)), off, rmax])
			# walking with the scope at the eye: the picture must stay (else the black inside of the tube shows)
			var woff := 0
			Input.action_release("aim")
			Input.action_press("move_forward")
			await get_tree().create_timer(0.5).timeout
			Input.action_press("aim")
			await get_tree().create_timer(1.0).timeout
			for f in 90:
				await get_tree().process_frame
				if not p._sight_on:
					woff += 1
				if f == 60:
					get_viewport().get_texture().get_image().save_png("user://sight_scope_walk.png")
			Input.action_release("move_forward")
			res.append("scope_walk off_frames=%d" % woff)
		Input.action_release("aim")
		await get_tree().create_timer(0.6).timeout
	# the bayonet on V: a thrust
	p._quick_melee()
	await get_tree().create_timer(0.25).timeout
	get_viewport().get_texture().get_image().save_png("user://sight_stab.png")
	# 0.57: the basic guns, their own sights and the small red dot
	var basic := [["pistol", {}], ["pistol_dot", {"optika": "kolimator", "hlaven": "tlumic", "bok_l": "svitilna", "bok_p": "laser"}],
			["magnum", {}], ["magnum_dot", {"optika": "kolimator", "bok_p": "laser"}], ["shotgun", {}],
			["shotgun_dot", {"optika": "kolimator", "bok_l": "svitilna", "bok_p": "laser"}], ["sniper", {}]]
	if Game.cmd_arg("guns", "") == "laser":
		basic = [["laser_pistol", {}], ["laser_pistol_dot", {"optika": "holo", "clanek": "clanek", "hlaven": "cocka", "bok_l": "svitilna", "bok_p": "laser"}],
			["laser_rifle", {}], ["laser_rifle_dot", {"optika": "holo", "clanek": "clanek", "hlaven": "cocka", "chladic": "chladic", "bok_l": "svitilna", "bok_p": "laser", "spodek": "rukojet"}],
			["laser_cannon", {"clanek": "clanek", "hlaven": "cocka", "bok_l": "svitilna"}]]
	elif Game.cmd_arg("guns", "") == "all":
		basic = [["sniper", {"spodek": "dvojnozka", "dalkomer": "dalkomer", "hlaven": "brzda", "zasobnik": "zasobnik"}],
			["rocket_launcher_scope", {"optika": "optika", "dalkomer": "dalkomer", "pocitac": "pocitac", "nosny": "nosny"}],
			["plasma_pistol_dot", {"optika": "holo", "hlaven": "fokus", "zasobnik": "zasobnik", "chladic": "chladic"}],
			["plasma_rifle_dot", {"optika": "holo", "hlaven": "fokus", "zasobnik": "zasobnik", "chladic": "chladic", "bok_l": "svitilna", "bok_p": "laser"}],
			["plasma_cannon", {"hlaven": "fokus", "chladic": "chladic", "zasobnik": "zasobnik", "nosny": "nosny"}],
			["minigun", {"nosny": "nosny", "zasobnik": "zasobnik", "stabilizator": "stabilizator", "chladic": "chladic", "optika": "zamerovac"}],
			["autocannon", {"optika": "zamerovac", "spodek": "dvojnozka", "tlumeni": "tlumeni", "nosny": "nosny"}],
			["shotgun_dot", {"optika": "kolimator", "nosic": "nosic", "pazba": "pazba"}], ["magnum_dot", {"optika": "kolimator", "ergo": "ergo", "hlaven": "kompenzator"}]]
	for setup in basic:
		for a in m().aliens():
			a.queue_free()
		p.hp = maxf(p.hp, 30.0)
		var gid := String(setup[0]).trim_suffix("_dot").trim_suffix("_scope")
		p.inv["rh"] = {"id": gid, "loaded": 5}
		var fit: Dictionary = p.merc.get("fit", {})
		fit[gid] = setup[1]
		p.merc["fit"] = fit
		p._shown = "-"
		p._update_held()
		await get_tree().create_timer(0.8).timeout
		Input.action_press("aim")
		# how long the eye takes to get behind the sight (frames), and how often it falls off it walking
		var t_on := -1
		var fast := Game.cmd_arg("fast", "") != ""      # (fulltest: fewer frames, the software renderer is slow)
		for f in (20 if fast else 60):
			await get_tree().process_frame
			if p._sight_on and t_on < 0:
				t_on = f
			if Game.cmd_arg("rise", "") != "" and f % 3 == 0 and f < 30:
				get_viewport().get_texture().get_image().save_png("user://rise_%s_%d.png" % [setup[0], f / 3])
		var w_off := 0
		for mv in ["move_back", "move_left", "move_right"]:
			Input.action_press(mv)
			for f in (10 if fast else 30):
				await get_tree().process_frame
				if not p._sight_on and p.has_sight_line():
					w_off += 1
			Input.action_release(mv)
		await get_tree().create_timer(0.6).timeout
		get_viewport().get_texture().get_image().save_png("user://sight_%s.png" % setup[0])
		res.append("%s on_after=%d walk_off=%d" % [setup[0], t_on, w_off])
		out("[SIGHT] " + res[-1])
		if p.sight_mode() == "scope" and p.scope_texture():
			p.scope_texture().get_image().save_png("user://sight_%s_view.png" % setup[0])
		res.append("%s mode=%s on=%s fov=%.1f" % [setup[0], p.sight_mode(), p._sight_on, p.cam.fov])
		Input.action_release("aim")
		await get_tree().create_timer(0.6).timeout
	out("RESULT sightshot " + " | ".join(res))
	get_tree().quit()

## 0.50: the whole map from straight above (orthographic), to check the layout: user://top_<biome>_<seed>.png
func _topshot(p: Node) -> void:
	if p == null or step > 0 or not m().started():
		return
	step = 1
	_skip_brief()
	m().hud.visible = false
	var size: float = m().map["size"]
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = size * 1.02
	cam.far = 300
	m().add_child(cam)
	cam.global_position = Vector3(size / 2, 120, size / 2)
	cam.rotation = Vector3(-PI / 2, 0, 0)
	cam.make_current()
	m().env.fog_enabled = false
	m().env.volumetric_fog_enabled = false
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.2
	sun.rotation = Vector3(-1.1, 0.4, 0)
	m().add_child(sun)
	await get_tree().create_timer(1.5).timeout
	get_viewport().get_texture().get_image().save_png("user://top_%s_%s.png" % [Game.cmd_arg("biome", "farm"), Game.cmd_arg("seed", "0")])
	out("RESULT topshot untangled %s evac %s size %.0f" % [m().map.get("untangled", []), m().map["evac"], size])
	get_tree().quit()

## 0.50: every gun in the hands, one picture each (user://gun_<id>.png).
func _gunshots(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	_skip_brief()
	await get_tree().create_timer(2.0).timeout
	m().hud.inventory_open = false
	p.hp = 9999.0
	for a in m().aliens():
		a.queue_free()
	p.global_position = m().free_spot(m().map["evac"] + Vector3(6, 0.3, -6))
	_aim_at(p, m().map["ufo"] + Vector3(0, 1.5, 0))
	var ids := Game.cmd_arg("guns", "rifle,pistol,shotgun,magnum,sniper,autocannon,minigun,rocket_launcher,plasma_rifle,laser_pistol,laser_rifle,laser_cannon").split(",")
	for id in ids:
		p.inv["rh"] = {"id": id, "loaded": 5}
		p.inv.erase("lh")
		p._update_held()
		if Game.cmd_arg("aim", "") != "":
			Input.action_press("aim")
		await get_tree().create_timer(1.4).timeout
		get_viewport().get_texture().get_image().save_png("user://gun_%s.png" % id)
		Input.action_release("aim")
	out("RESULT gunshots %d" % ids.size())
	get_tree().quit()

func _uic(tag: String) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	Game.ui_audit(m().hud, tag)
	if DisplayServer.get_name() != "headless":
		get_viewport().get_texture().get_image().save_png("user://ui_%s.png" % tag)

var _ht := 0
func _heal_test(p: Node) -> void:
	var other: Node = null
	for o in m().players():
		if o != p:
			other = o
	if other == null:
		return
	p.hp = 999.0
	if _ht == 0 and t > 6.0:
		_ht = 1
		other.hurt.rpc_id(other.get_multiplayer_authority(), 999.0, other.global_position)
		out("HEAL: downing %s" % other.name)
	elif _ht == 1 and t > 7.5:
		_ht = 2
		p.global_position = other.global_position + Vector3(1.2, 0.0, 0.5)
		m().hud.inventory_open = false
		out("HEAL: target=%s downed=%s medkit=%s" % [p.heal_target(), other.downed, p.has_medkit()])
		p._medkit()
		out("HEAL: (take in hand) busy %s %.1f" % [p.busy_text, p.busy])
	elif _ht == 2 and t > 10.0:
		_ht = 3
		p._medkit()
		out("HEAL: busy %s %.1f lh=%s" % [p.busy_text, p.busy, p.item_in("lh").get("id", "-")])
	elif _ht == 3 and t > 15.0:
		_ht = 4
		out("HEAL RESULT: other downed=%s dead=%s hp=%.0f revives=%d busy=%s" % [other.downed, other.dead, other.hp, p.revives, p.busy_text])

## The new mission types, played through by a bot (rescue / sabotage / base).
func _objtest(p: Node) -> void:
	if p == null:
		return
	_skip_brief()
	if not m().started():
		return
	p.hp = 9999.0
	p.max_hp = 9999.0
	if m().finished:
		if step < 900:
			step = 900
			out("OBJ RESULT finished: %s" % str(m().hud.result_panel != null))
			await get_tree().create_timer(1.0).timeout
			get_tree().quit()
		return
	match m().mtype():
		"rescue", "pilot":
			var v: Node = m().vip()
			if v == null:
				return
			if step == 0:
				step = 1
				out("OBJ vip %s at %s (evac %s)" % [m().vip_name, v.global_position, m().map["evac"]])
				if m().map.has("jet"):
					out("OBJ pilot %.1f m from the wreck" % v.global_position.distance_to(m().map["jet"]))
				# how much of the map can be reached from the Kondor?
				var nmap: RID = m().get_world_3d().navigation_map
				var ev: Vector3 = NavigationServer3D.map_get_closest_point(nmap, m().map["evac"] + Vector3(0, 0, 3))
				var bad := []
				for wp in m().map["waypoints"]:
					var pp := NavigationServer3D.map_get_path(nmap, ev, NavigationServer3D.map_get_closest_point(nmap, wp), true)
					if pp.is_empty() or pp[pp.size() - 1].distance_to(NavigationServer3D.map_get_closest_point(nmap, wp)) > 1.0:
						bad.append(wp)
				out("OBJ reach: %d of %d waypoints unreachable: %s" % [bad.size(), m().map["waypoints"].size(), bad])
				for lm in m().map.get("landmarks", []):
					out("OBJ landmark %s at %s" % lm)
				p.global_position = v.global_position + Vector3(1.0, 0.2, 0)
			elif step == 1 and t > 1.0:
				step = 2
				out("OBJ use civilian: %s" % p._use_civilian())
			elif step == 2:
				await get_tree().create_timer(1.0).timeout
				out("OBJ vip state %d (follow=%d)" % [v.st, v.C.FOLLOW])
				for a in m().aliens():
					a.set_physics_process(false)
				p.global_position = m().map["evac"] + Vector3(0, 0.3, 2.5)
				step = 3
			elif step == 3:
				if v.saved:
					out("OBJ vip saved")
					p.global_position = m().map["evac"] + Vector3(0, 0.3, 0)
					p.wants_evac = true
					step = 4
				elif log_t > 1.9:
					out("OBJ vip walking %s dist %.1f next %s path %s fin %s" % [v.global_position, v.global_position.distance_to(m().map["evac"]), v.agent.get_next_path_position(), v.agent.get_current_navigation_path(), v.agent.is_navigation_finished()])
					if t > 90.0:
						v.global_position = m().map["evac"] + Vector3(0, 0.3, 1.0)
		"sabotage", "radar":
			if step == 0:
				step = 1
				out("OBJ beacons %d" % m().beacons.size())
				for a in m().aliens():
					a.set_physics_process(false)
			if step >= 1 and step <= m().beacons.size():
				var b: Dictionary = m().beacons[step - 1]
				p.global_position = b["pos"] + Vector3(2.0, 0.3, 0)
				out("OBJ near beacon %d: %d" % [step - 1, m().beacon_near(p.global_position)])
				m().plant(step - 1)
				step += 1
				p.global_position = m().map["evac"] + Vector3(0, 0.3, 0)
			elif m().mtype() == "radar" and step == m().beacons.size() + 1:
				var lit: int = m().map.get("elec_lights", []).filter(func(l): return is_instance_valid(l) and l.get_meta("powered", false)).size()
				out("OBJ radar on %s powered lights %d of %d banner %s" % [m().radar_on, lit, m().map.get("elec_lights", []).size(), m().done_banner])
				p.wants_evac = true
				step = 99
			elif step == m().beacons.size() + 1 and m().beacons_left() == 0:
				out("OBJ all beacons gone")
				p.wants_evac = true
				step = 99
		"base":
			if log_t > 1.9:
				out("OBJ waves %d alive %d" % [m().waves_left, m().alive_aliens()])
			for a in m().aliens():
				if not a.dead:
					a.damage(5000.0, a.global_position, null)

## Destruction: a house wall before and after a blast, a fence shot to pieces.
func _breaktest(p: Node) -> void:
	if p == null or step > 0 or not m().started():
		return
	step = 1
	m().hud.visible = false
	m().env.fog_density = 0.002
	var arr: Array = m().map["breakables"]
	out("BREAK breakables: %d" % arr.size())
	var target: Node3D = null
	for n in arr:
		if n.get_meta("break_kind") == "brick" and n.global_position.y < 2.0 and n.global_position.distance_to(m().map["evac"]) > 15.0:
			target = n
			break
	if target == null:
		get_tree().quit()
		return
	var cam := Camera3D.new()
	m().add_child(cam)
	var tp := target.global_position
	cam.global_position = tp + Vector3(5, 1.2, 5)
	cam.look_at(tp, Vector3.UP)
	cam.make_current()
	await get_tree().create_timer(1.0).timeout
	_snap("70_before")
	m().explode(tp + Vector3(0.6, 0.5, 0.6), 4.5, 160.0, "", true)
	await get_tree().create_timer(0.3).timeout
	_snap("71_blast")
	await get_tree().create_timer(2.5).timeout
	_snap("72_after")
	var broken := 0
	for n in arr:
		if not is_instance_valid(n):
			broken += 1
	out("BREAK broken pieces: %d" % broken)
	get_tree().quit()

## Alien guns: one dies, the gun lies there, the mercenary takes it, fires, re-primes.
func _armstest(p: Node) -> void:
	if p == null or step > 0 or not m().started():
		return
	step = 1
	for a in m().aliens():
		a.set_physics_process(false)
	var target: Node = null
	for a in m().aliens():
		if Campaign.RACE_WEAPON.has(a.race):
			target = a
			break
	if target == null:
		out("ARMS no armed alien (crew %s)" % [m().aliens().map(func(x): return x.race)])
		get_tree().quit()
		return
	p.inv.erase("rh")
	p.inv.erase("back")
	p._update_held()
	target.damage(99999.0, target.global_position, p)
	await get_tree().create_timer(0.5).timeout
	out("ARMS pickups after the kill: %d" % m().pickups.size())
	p.global_position = target.global_position + Vector3(0.5, 0.3, 0)
	await get_tree().create_timer(0.3).timeout
	p._pick_up()
	var rh: Dictionary = p.item_in("rh")
	out("ARMS in hand: %s unknown=%s" % [rh, Game.alien_unknown(rh.get("id", ""))])
	if rh.is_empty():
		get_tree().quit()
		return
	rh["loaded"] = 0
	var t0 := t
	p._reload(rh, Game.ITEMS[rh["id"]])
	out("ARMS re-priming: %s (%.1f s)" % [p.busy_text, p.busy_total])
	await get_tree().create_timer(p.busy_total + 0.5).timeout
	out("ARMS after: loaded %d cells %d spread %.2f" % [int(rh["loaded"]), int(rh.get("cells", 0)), p.current_spread()])
	# lying bodies are low: shots go over them
	p.prone = true
	await get_tree().create_timer(0.2).timeout
	out("ARMS prone capsule height %.2f" % p._body_cap.height)
	get_tree().quit()

func _skip_brief() -> void:
	var h: Node = m().hud
	if h._brief_t >= 0 and h._brief_t < float(h._brief_len) / 40.0 + 1.0:
		h._brief_t = float(h._brief_len) / 40.0 + 1.0

func _zoo(p: Node) -> void:
	if p == null: return
	_skip_brief()
	m().hud.inventory_open = false
	p.hp = 999.0
	var al: Array = m().aliens()
	if step == 0 and t > 1.5 and not has_meta("zoo_spawned"):
		set_meta("zoo_spawned", true)
		for a in al:
			a.queue_free()
		for i in _zoo_list().size():
			m().spawn_alien(_zoo_list()[i], m().map["ufo"] + Vector3(i * 2.0 - _zoo_list().size(), 0.3, 20))
		return
	al = al.filter(func(a): return is_instance_valid(a) and not a.is_queued_for_deletion())
	if step == 0 and t > 2.5 and al.size() >= _zoo_list().size():
		step = 1
		var base: Vector3 = m().map["ufo"] + Vector3(0, 0, 13)
		if Game.cmd_arg("stage", "") != "":
			# a clean stage up in the sky (no walls in the way): a floor and a light
			base = Vector3(0, 80, 0)
			var fl := MeshInstance3D.new()
			var fm := BoxMesh.new()
			fm.size = Vector3(40, 0.2, 30)
			fl.mesh = fm
			fl.material_override = Game.mat("grass", 0.5)
			m().add_child(fl)
			fl.global_position = base + Vector3(0, -0.1, 0)
			var sb := StaticBody3D.new()
			var cs := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = fm.size
			cs.shape = bs
			sb.add_child(cs)
			fl.add_child(sb)
			p.set_physics_process(false)
		var right := Vector3(1, 0, 0)
		for i in al.size():
			var a: Node = al[i]
			a.set_physics_process(false)
			a.global_position = base + right * (i - al.size() / 2.0 + 0.5) * 2.2
			a.rotation.y = 0.0
			if a.anim:
				a.anim.play("idle")
		var l := OmniLight3D.new()
		l.light_energy = 3.0
		l.omni_range = 16.0
		m().add_child(l)
		l.global_position = base + Vector3(0, 4, 4)
		m().env.fog_density = 0.002
		p.global_position = base + Vector3(0, 0, 9)
		_aim_at(p, base + Vector3(0, 1.0, 0))
	if step == 1 and t > 4.5 and Game.cmd_arg("die", "") != "":
		# death test: everyone falls at once; pictures during and after, from the side
		step = 100
		# a clean stage up in the sky: a floor, a light, nothing else in the way
		var base2 := Vector3(0, 80, 0)
		var fl := MeshInstance3D.new()
		var fm := BoxMesh.new()
		fm.size = Vector3(40, 0.2, 20)
		fl.mesh = fm
		fl.material_override = Game.mat("grass", 0.5)
		m().add_child(fl)
		fl.global_position = base2 + Vector3(0, -0.1, 0)
		var sl := OmniLight3D.new()
		sl.light_energy = 4.0
		sl.omni_range = 30.0
		m().add_child(sl)
		sl.global_position = base2 + Vector3(0, 6, 6)
		p.set_physics_process(false)
		for i in al.size():
			al[i].global_position = base2 + Vector3((i - al.size() / 2.0 + 0.5) * 2.4, 0, 0)
		p.global_position = base2 + Vector3(0, 2.5, 9.0)
		_aim_at(p, base2 + Vector3(0, 0.3, 0))
		await get_tree().create_timer(0.6).timeout
		_snap("60_alive")
		for a in al:
			a.dead = true
			a.collision_layer = 0
			a.set_physics_process(true)
		await get_tree().create_timer(0.35).timeout
		_snap("61_falling")
		await get_tree().create_timer(1.5).timeout
		_snap("62_dead")
		p.global_position = base2 + Vector3(-al.size() * 1.1 - 3.0, 1.0, 1.5)
		_aim_at(p, base2 + Vector3(0, 0.2, 0))
		await get_tree().create_timer(0.6).timeout
		_snap("63_dead_front")
		get_tree().quit()
	if step == 1 and t > 4.5:
		_snap("50_zoo")
		step = 2
	if step >= 2 and step < 2 + al.size() and t > 4.5 + (step - 1) * 1.2:
		var a: Node = al[step - 2]
		var f: Vector3 = a.global_position
		p.global_position = f + (Vector3(3.4, 0, 1.2) if Game.cmd_arg("side", "") != "" else Vector3(0.6, 0, -3.2))
		_aim_at(p, f + Vector3(0, 1.0, 0))
		if Game.cmd_arg("side", "") != "":
			for c in p.cam.get_children():
				if c is MeshInstance3D or (c is Node3D and not c is Light3D):
					c.visible = false
		if a.anim and a.anim.has_animation("attack"):
			a.anim.play("aim" if a.race in ["grey", "hlidac", "meduza"] else "attack")
		step += 1
		await get_tree().create_timer(0.9).timeout
		_snap("51_%s" % a.race)
	if step >= 2 + al.size() and t > 6.0 + al.size() * 1.2 + 1.0:
		get_tree().quit()

## Terror mission watch: god-mode merc, logs what the hunters and the civilians do.
var _ter_log := 0.0
var _ter_shot := 0
func _terror(p: Node) -> void:
	if p == null: return
	_skip_brief()
	m().hud.inventory_open = false
	p.hp = max(p.hp, 25.0)
	if p.downed:
		p.revived("test")
	if step == 0 and t > 1.0:
		step = 1
		m().t += 70.0     # skip the calm minute
	_ter_log -= get_process_delta_time()
	if _ter_log <= 0:
		_ter_log = 4.0
		var l := []
		for a in m().aliens():
			l.append("%s:%s:%s%s d%.0f v%.1f%s" % [a.name, a.race, "X" if a.dead else ("HUSK" if a.husk else a.S.keys()[a.state]), "*" if a.striking else "", a.global_position.distance_to(p.global_position), Vector2(a.velocity.x, a.velocity.z).length(), "F" if a.agent.is_navigation_finished() else ""])
		var c := []
		for cv in m().civilians():
			c.append("%s:%s" % [cv.name, "dead" + ("+" if cv.infected else "") if cv.dead else ("saved" if cv.saved else ["wander", "flee", "cower", "follow", "safe"][cv.st])])
		out("  hp=%.0f stress=%.0f | %s | civ %s" % [p.hp, p.stress, ", ".join(l), ", ".join(c)])
	# a few screenshots of whatever comes close
	if _ter_shot < 3 and t > 10.0:
		for a in m().aliens():
			if not a.dead and a.race in ["lihnoun", "zombie", "ohar"] and a.global_position.distance_to(p.global_position) < 9.0:
				_aim_at(p, a.global_position + Vector3(0, 1.0, 0))
				_ter_shot += 1
				_snap("52_terror_%d" % _ter_shot)
				break
	if t > float(Game.cmd_arg("secs", "120")):
		var z := 0
		var lh := 0
		for a in m().aliens():
			if a.race == "zombie": z += 1
			if a.race == "lihnoun": lh += 1
		out("RESULT terror: aliens %d (zombies %d, lihnoun %d), civ dead %d" % [m().aliens().size(), z, lh, m().civilians().filter(func(cv): return cv.dead).size()])
		get_tree().quit()

## Aliens at their jobs: let them walk to them, then photograph each one from close by.
func _actshot(p: Node) -> void:
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	m().hud.inventory_open = false
	p.set_meta("ghost", true)     # nobody to notice: they stay at their jobs
	p.hp = 1000.0
	p.set_physics_process(false)
	p.global_position = Vector3(2, 0.3, 2)
	Engine.time_scale = 6.0
	await get_tree().create_timer(70.0).timeout
	Engine.time_scale = 1.0
	var n := 0
	for a in m().aliens():
		var act: String = a.ACTS[a.activity] if a.activity < a.ACTS.size() else "?"
		out("ALIEN %s act=%s speed=%.2f w=%.2f at %s" % [a.race, act, a._speed, a._act_w, a.global_position])
	for a in m().aliens():
		if n >= 6 or a.dead:
			continue
		if a.activity == 0 and a.race != "zombie":
			continue
		var fwd: Vector3 = -a.global_transform.basis.z
		var side: Vector3 = a.global_transform.basis.x
		p.global_position = a.global_position + fwd * 2.6 + side * 1.6 - Vector3(0, 0.6, 0)
		_aim_at(p, a.global_position + Vector3(0, 0.7, 0))
		for f in 8:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("user://act_%d_%s.png" % [n, a.ACTS[a.activity] if a.activity > 0 else "sway"])
		n += 1
	out("RESULT actshot %d" % n)
	get_tree().quit()

## The stun baton: three blows must knock a grey out.
func _stuntest(p: Node) -> void:
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	m().hud.inventory_open = false
	var a: Node = null
	for x in m().aliens():
		if x.race.begins_with("grey"):
			a = x
			break
	if a == null:
		out("RESULT no grey"); get_tree().quit(); return
	p.inv["rh"] = {"id": "stun_baton"}
	p._update_held()
	for i in 6:
		a.set_physics_process(false)
		p.global_position = a.global_position - a.global_transform.basis.z * 1.1
		_aim_at(p, a.global_position + Vector3(0, 0.9, 0))
		await get_tree().process_frame
		p._melee("rh", Game.ITEMS["stun_baton"])
		await get_tree().create_timer(0.9).timeout
		out("blow %d: stun %.0f hp %.0f captured %s dead %s" % [i, a.stun_dmg, a.hp, a.captured, a.dead])
		if a.dead:
			break
	out("RESULT stuntest captured=%s" % a.captured)
	get_tree().quit()

## AI tactics: the merc snipes from the Kondor's ramp; the aliens must answer (cover, return
## fire, flanking, their race's tricks). Logs [TAC] events from the aliens.
var _tac_t := 0.0
var _tac_hp := 0.0
var _snipes := 0
func _tactics(p: Node) -> void:
	if p == null or not m().go or m().hud._brief_t >= 0:
		return
	if step == 0:
		step = 1
		m().hud.inventory_open = false
		p.hp = 5000.0
		_tac_hp = p.hp
		p.set_physics_process(false)
		p.global_position = m().map["evac"] + Vector3(0, 0.3, 0)
		if Game.cmd_arg("spot", "") == "open":
			p.global_position = NavigationServer3D.map_get_closest_point(p.get_world_3d().navigation_map, m().map["ufo"] + (m().map["evac"] - m().map["ufo"]) * 0.5) + Vector3(0, 0.3, 0)
		if Game.cmd_arg("spot", "") == "ufo":
			p.global_position = NavigationServer3D.map_get_closest_point(p.get_world_3d().navigation_map, m().map["ufo"] + (m().map["evac"] - m().map["ufo"]).normalized() * 22.0) + Vector3(0, 0.3, 0)
		m().t += 70.0       # past the quiet start
		Engine.time_scale = float(Game.cmd_arg("ts", "3"))
		out("TAC start at %s" % p.global_position)
	_tac_t -= get_process_delta_time()
	if _tac_t <= 0.0 and step == 1:
		_tac_t = 4.0
		var eye: Vector3 = p.global_position + Vector3(0, 1.5, 0)
		var best: Node = null
		for a in m().aliens():
			if a.dead or a.husk:
				continue
			var d: float = a.global_position.distance_to(p.global_position)
			if d > 80.0:
				continue
			var q := PhysicsRayQueryParameters3D.create(eye, a.global_position + Vector3(0, 1.0, 0), 1)
			if p.get_world_3d().direct_space_state.intersect_ray(q).is_empty() and (best == null or d < best.global_position.distance_to(p.global_position)):
				best = a
		if best and _snipes < int(Game.cmd_arg("snipes", "999")):
			_snipes += 1
			_aim_at(p, best.global_position + Vector3(0, 1.0, 0))
			m().noise(p.global_position, 60.0)
			best.damage(12.0, p.global_position + Vector3(0, 1.5, 0), p)
			out("TAC snipe %s %s d%.0f hp %.0f" % [best.name, best.race, best.global_position.distance_to(p.global_position), best.hp])
		var st := []
		for a in m().aliens():
			st.append("%s:%s/%s d%.0f sh%d%s%s" % [a.name, a.S.keys()[a.state], a.phase, a.global_position.distance_to(p.global_position), a.shots_fired, " x" if a.dead else "", " K" if a.has_method("_knows") and a._knows(p) else ""])
		out("   " + ", ".join(st) + " | php %.0f started %s" % [p.hp, m().started()])
	if t > float(Game.cmd_arg("secs", "150")):
		var fired := 0
		var lines := []
		for a in m().aliens():
			fired += a.shots_fired
			lines.append("%s %s %s/%s d%.0f shots %d%s%s" % [a.name, a.race, a.S.keys()[a.state], a.phase, a.global_position.distance_to(p.global_position), a.shots_fired, " DEAD" if a.dead else "", " AIR" if a.airborne else ""])
		for l in lines:
			out("  " + l)
		out("RESULT tactics shots %d player lost %.0f hp downed %s" % [fired, _tac_hp - p.hp, p.downed])
		Engine.time_scale = 1.0
		get_tree().quit()

## Pictures: a lizard officer cloaked / uncloaked, a Levit officer up on its jets.
func _cloakshot(p: Node) -> void:
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	m().hud.inventory_open = false
	p.set_meta("ghost", true)
	p.hp = 1000.0
	p.set_physics_process(false)
	var shots := 0
	for a in m().aliens():
		a.set_physics_process(false)
		var fwd: Vector3 = -a.global_transform.basis.z
		p.global_position = a.global_position + fwd * 3.2 - Vector3(0, 0.0, 0)
		_aim_at(p, a.global_position + Vector3(0, float(a.R["h"]) * 0.7, 0))
		for k in [0.0, 1.0]:
			a.cloak = k > 0.5
			a._cloak_k = 1.0 - k
			for f in 90:
				a._cloak_tick(0.05)
				a._jet_tick(0.05)
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png("user://cloak_%s_%d.png" % [a.race, int(k)])
			shots += 1
	out("RESULT cloakshot %d" % shots)
	get_tree().quit()

## Our base: a picture of every room (ghost walk), then the terminals answer.
## Throwables at the home base (Ari: the grenade there crashed the game): each kind thrown
## by the player, the game must keep running after the blast.
func _basenade(p: Node) -> void:
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	m().hud.inventory_open = false
	p.hp = 5000.0
	for kind in ["grenade", "plasma_grenade", "smoke_grenade", "flare", "mine"]:
		p.inv["rh"] = {"id": kind}
		p._update_held()
		await get_tree().process_frame
		out("throw %s" % kind)
		p._throw(kind, "rh")
		await get_tree().create_timer(4.0).timeout
		out("after %s ok, hp %.0f" % [kind, p.hp])
	# then a frag grenade dropped in every room, next to the player (he gets hurt too)
	var cells: Array = Net.mission_params["base"]
	var gw := int(Net.mission_params["grid_w"])
	for i in cells.size():
		if String(cells[i]["type"]) == "":
			continue
		var o := Vector3((i % gw) * 12.0, 0, (i / gw) * 12.0)
		p.hp = 5000.0
		p.global_position = o + Vector3(6.0, 0.3, 6.0)
		await get_tree().create_timer(0.3).timeout
		out("room %s: grenade at the feet" % cells[i]["type"])
		p._spawn_throwable.rpc("grenade", p.global_position + Vector3(1.5, 0.5, 0), Vector3.ZERO, p.name)
		await get_tree().create_timer(3.2).timeout
		out("room %s ok, hp %.0f" % [cells[i]["type"], p.hp])
	var br: Array = m().map.get("breakables", [])
	out("breakables %d broken %d" % [br.size(), br.filter(func(b): return not is_instance_valid(b) or b.get_meta("broken", false)).size()])
	out("RESULT basenade ok")
## Frag grenade (0.72, Ari: "a bigger blast and more chance to set things alight"): grenades
## dropped by wood/crates and on bare ground, how often a fire starts; an alien 6 m away is hurt.
## (0.80) Claymore MC-18: the soldier sets it facing where he looks, the wire runs across 1.6 m in
## front; a hovering Levit floats over the wire, a Šedivák walking on it sets it off; who stands in
## the wedge is hit hard, who stands behind the mine 6 m away is not.
func _claytest(p: Node) -> void:
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	m().hud.inventory_open = false
	p.hp = 5000.0
	var greys: Array = []
	var lev: Node = null
	for a in m().aliens():
		if a.race == "levit" and lev == null:
			lev = a
		elif a.race == "grey" and greys.size() < 2:
			greys.append(a)
		else:
			a.queue_free()
	for a in greys + [lev]:
		if a:
			a.set_physics_process(false)
			a.global_position = p.global_position + Vector3(0, -200, 40 + randf() * 5)
	p.inv["b0"] = {"id": "mine"}
	# face a way with 12 m of open ground (the crash site has fences and wreckage round it)
	var ss: PhysicsDirectSpaceState3D = m().get_world_3d().direct_space_state
	p.rotation.y = 0.0
	for k in 16:
		var yaw := k * TAU / 16.0
		var fw := Vector3(-sin(yaw), 0, -cos(yaw))
		var o: Vector3 = p.global_position + Vector3(0, 0.6, 0)
		if ss.intersect_ray(PhysicsRayQueryParameters3D.create(o, o + fw * 12.0, Game.WORLD)).is_empty() \
				and ss.intersect_ray(PhysicsRayQueryParameters3D.create(o + Vector3(0, 0.5, 0), o + fw * 12.0 + Vector3(0, 0.5, 0), Game.WORLD)).is_empty():
			p.rotation.y = yaw
			break
	p.head.rotation.x = -0.2
	await get_tree().physics_frame
	p._throw("mine", "b0")
	await get_tree().create_timer(4.5).timeout
	var n: int = m().mines.size()
	if n == 0:
		out("RESULT claytest placed 0")
		get_tree().quit()
		return
	var mn: Dictionary = m().mines[0]
	var fwd: Vector3 = -p.global_transform.basis.z
	fwd.y = 0
	var faces: bool = (mn["dir"] as Vector3).dot(fwd.normalized()) > 0.95
	var mid: Vector3 = (mn["a"] + mn["b"]) / 2.0
	p.global_position = mn["pos"] - (mn["dir"] as Vector3) * 9.0 + Vector3(0, 0.3, 0) + Vector3(-(mn["dir"] as Vector3).z, 0, (mn["dir"] as Vector3).x) * 4.0
	var lev_over := "-"
	if lev:
		lev.global_position = mid + Vector3(0, 0.1, 0)
		await get_tree().create_timer(1.0).timeout
		lev_over = str(m().mines.size() == 1)
		lev.global_position = mn["pos"] + (mn["dir"] as Vector3) * 7.0 + Vector3(0, 0.2, 0)
	var behind: Node = greys[1] if greys.size() > 1 else null
	if behind:
		behind.global_position = mn["pos"] - (mn["dir"] as Vector3) * 6.0 + Vector3(0, 0.2, 0)
	var h_b: float = behind.hp if behind else 0.0
	var h_l: float = lev.hp if lev else 0.0
	var walker: Node = greys[0]
	walker.global_position = mid + Vector3(0, 0.2, 0)
	await get_tree().create_timer(1.0).timeout
	var gone: bool = m().mines.is_empty()
	var w_dead: bool = walker.dead or walker.hp < 30.0
	var b_hurt: float = (h_b - behind.hp) if behind and not behind.dead else (999.0 if behind else -1.0)
	var l_hurt: float = (h_l - lev.hp) if lev and not lev.dead else (999.0 if lev else -1.0)
	out("RESULT claytest placed %d faces %s levit_over %s fired %s walker_hit %s levit_in_wedge %.0f behind_6m %.0f" % [n, faces, lev_over, gone, w_dead, l_hurt, b_hurt])
	get_tree().quit()

## (0.80) ST-01: set down, motion sensor (a still alien is safe, a moving one is shot), the arc,
## no shooting through a friend, top-up with a magazine, fold up (back in the pack with its
## rounds), a blast wrecks it. --tier=laser|plasma = with that research.
func _sentrytest(p: Node) -> void:
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	m().hud.inventory_open = false
	p.hp = 5000.0
	var tier := Game.cmd_arg("tier", "")
	if tier != "":
		Net.mission_params["research"] = Net.mission_params.get("research", []) + (["strazni_vez", "vez_laser"] if tier == "laser" else ["strazni_vez", "vez_laser", "vez_plazma"])
	var greys: Array = []
	for a in m().aliens():
		if a.race == "grey" and greys.size() < 2:
			greys.append(a)
		else:
			a.queue_free()
	for a in greys:
		a.set_physics_process(false)
		a._speed = 0.0
		a.global_position = p.global_position + Vector3(0, -200, 40 + randf() * 5)
	p.inv["p0"] = {"id": "sentry"}
	var ss: PhysicsDirectSpaceState3D = m().get_world_3d().direct_space_state
	p.rotation.y = 0.0
	for k in 16:
		var yaw := k * TAU / 16.0
		var fw := Vector3(-sin(yaw), 0, -cos(yaw))
		var o: Vector3 = p.global_position + Vector3(0, 0.9, 0)
		if ss.intersect_ray(PhysicsRayQueryParameters3D.create(o, o + fw * 14.0, Game.WORLD)).is_empty() \
				and ss.intersect_ray(PhysicsRayQueryParameters3D.create(o + Vector3(0, 0.5, 0), o + fw * 14.0 + Vector3(0, 0.5, 0), Game.WORLD)).is_empty():
			p.rotation.y = yaw
			break
	p.head.rotation.x = 0.0
	await get_tree().physics_frame
	p._place_sentry()
	await get_tree().create_timer(6.5).timeout
	var st: Array = m().sentries()
	if st.is_empty():
		out("RESULT sentrytest placed 0")
		get_tree().quit()
		return
	var s: Node = st[0]
	var kind: String = s.kind
	var fwd: Vector3 = -p.global_transform.basis.z
	fwd.y = 0
	fwd = fwd.normalized()
	var faces: bool = (-s.global_transform.basis.z).dot(fwd) > 0.95
	var side := Vector3(-fwd.z, 0, fwd.x)
	# out of the way, behind and to the side
	p.global_position = s.global_position - fwd * 3.0 + side * 3.0 + Vector3(0, 0.3, 0)
	var g: Node = greys[0]
	g.global_position = s.global_position + fwd * 10.0 + Vector3(0, 0.1, 0)
	var a0: int = s.fired
	await get_tree().create_timer(2.0).timeout
	var still_shots: int = s.fired - a0
	# the one behind it moves - outside the arc
	var bk: Node = greys[1] if greys.size() > 1 else null
	if bk:
		bk.global_position = s.global_position - fwd * 8.0 + Vector3(0, 0.1, 0)
		bk._speed = 1.5
	var hb: float = bk.hp if bk else 0.0
	g._speed = 1.5
	var h0: float = g.hp
	await get_tree().create_timer(4.0).timeout
	var shots: int = s.fired - a0
	var dealt: float = (h0 - g.hp) if not g.dead else 999.0
	var behind_hit: float = (hb - bk.hp) if bk and not bk.dead else (999.0 if bk else -1.0)
	var kills: int = p.kills
	# a friend in the line of fire: it holds
	var friendly := -1
	var fr: Node = g if not g.dead else bk
	if fr and not fr.dead:
		fr.hp = 5000.0
		fr._speed = 1.5
		fr.global_position = s.global_position + fwd * 10.0 + Vector3(0, 0.1, 0)
		p.global_position = s.global_position + fwd * 5.0 + Vector3(0, 0.3, 0)
		await get_tree().create_timer(0.6).timeout
		var a1: int = s.fired
		await get_tree().create_timer(2.0).timeout
		friendly = s.fired - a1
	g.global_position = s.global_position + Vector3(0, -200, 0)
	if bk:
		bk.global_position = s.global_position + Vector3(0, -200, 0)
	await get_tree().create_timer(0.5).timeout
	# top up / fold up
	p.global_position = s.global_position - fwd * 1.0 + Vector3(0, 0.3, 0)
	var am: String = s.ammo_item()
	var before: int = s.ammo
	var topped := -1
	if am != "":
		p.inv["p1"] = {"id": am}
		p._use_sentry(s)
		await get_tree().create_timer(2.2).timeout
		topped = s.ammo - before
	var left: int = s.ammo
	for k in p.inv.keys():
		if String(p.inv[k].get("id", "")) == am:
			p.inv.erase(k)
	p._use_sentry(s)
	await get_tree().create_timer(2.6).timeout
	var slot: String = p.find_item(func(it): return it["id"] == "sentry")
	var folded: bool = m().sentries().is_empty() and slot != ""
	var kept: int = int(p.inv[slot].get("rounds", -1)) if slot != "" else -2
	# again, and a blast wrecks it
	p._place_sentry()
	await get_tree().create_timer(6.5).timeout
	var wrecked := false
	if not m().sentries().is_empty():
		var s2: Node = m().sentries()[0]
		m().explode(s2.global_position + Vector3(0.5, 0.3, 0), 4.0, 260.0, "-", true)
		await get_tree().create_timer(0.5).timeout
		wrecked = m().sentries().is_empty()
	out("RESULT sentrytest kind %s placed 1 faces %s still_shots %d shots %d dealt %.0f kills %d behind %.0f friendly %d topped %d folded %s kept %s left %d wrecked %s" % [kind, faces, still_shots, shots, dealt, kills, behind_hit, friendly, topped, folded, kept == left, left, wrecked])
	get_tree().quit()

func _fragtest(p: Node) -> void:
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	m().hud.inventory_open = false
	p.hp = 5000.0
	var al: Array = m().aliens()
	var dummy: Node3D = null
	for a in al:
		if dummy == null and not a.dead:
			dummy = a
		else:
			a.queue_free()
	var wood: Array = []
	var bare: Array = []
	var br: Array = m().map.get("breakables", []).filter(func(b): return is_instance_valid(b) and String(b.get_meta("break_kind", "")) in ["wood", "crate"])
	for b in br:
		var bp: Vector3 = (b as Node3D).global_position
		if wood.size() < 8 and wood.all(func(w): return w.distance_to(bp) > 12.0):
			wood.append(Vector3(bp.x + 1.2, bp.y, bp.z))
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var msz := float(m().map.get("size", 60.0))
	for i in 400:
		if bare.size() >= 8:
			break
		var c := Vector3(rng.randf_range(msz * 0.1, msz * 0.9), 0.3, rng.randf_range(msz * 0.1, msz * 0.9))
		if br.all(func(b): return (b as Node3D).global_position.distance_to(c) > 9.0) \
				and bare.all(func(w): return w.distance_to(c) > 12.0) and wood.all(func(w): return w.distance_to(c) > 12.0):
			bare.append(c)
	# (on the ground under each spot - the farm is not flat)
	var ss: PhysicsDirectSpaceState3D = m().get_world_3d().direct_space_state
	for arr in [wood, bare]:
		for i in arr.size():
			var c: Vector3 = arr[i]
			var hit: Dictionary = ss.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(c.x, c.y + 3.0, c.z), Vector3(c.x, c.y - 30.0, c.z), Game.WORLD))
			if arr == bare:
				hit = ss.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(c.x, 40.0, c.z), Vector3(c.x, -30.0, c.z), Game.WORLD))
			if not hit.is_empty():
				arr[i] = hit["position"] + Vector3(0, 0.05, 0)
			else:      # (no ground there: the nearest walkable point)
				arr[i] = NavigationServer3D.map_get_closest_point(m().get_world_3d().navigation_map, c) + Vector3(0, 0.1, 0)
	var res := {}
	for set_name in ["wood", "bare"]:
		var lit := 0
		var spots: Array = wood if set_name == "wood" else bare
		for at in spots:
			var n0: int = m().fires.size()
			p._spawn_throwable.rpc("grenade", at + Vector3(0, 0.4, 0), Vector3.ZERO, p.name)
			await get_tree().create_timer(2.9).timeout
			if m().fires.size() > n0:
				lit += 1
		res[set_name] = "%d/%d" % [lit, spots.size()]
	# an alien 6 m from the blast takes some of it (outside the old 5 m)
	var hurt := -1.0
	if is_instance_valid(dummy):
		var at: Vector3 = bare[0] if bare.size() > 0 else p.global_position + Vector3(8, 0, 0)
		dummy.global_position = at + Vector3(6.0, 0.2, 0)
		dummy.set_physics_process(false)
		await get_tree().create_timer(0.3).timeout
		var h0: float = dummy.hp
		p.global_position = at + Vector3(-15.0, 0.3, 0)
		p._spawn_throwable.rpc("grenade", at + Vector3(0, 0.4, 0), Vector3.ZERO, p.name)
		var nd: Node3D = null
		for c in m().get_children():
			if String(c.name).begins_with("Thrown_"):
				nd = c
		var hold: Vector3 = dummy.global_position
		for k in 140:      # (keep it standing there until the blast)
			await get_tree().physics_frame
			if is_instance_valid(dummy):
				dummy.global_position = hold
		if is_instance_valid(nd) and is_instance_valid(dummy):
			out("frag dist %.2f nade %s alien %s at %s" % [nd.global_position.distance_to(dummy.global_position), nd.global_position, dummy.global_position, at])
		await get_tree().create_timer(0.5).timeout
		hurt = h0 - dummy.hp if is_instance_valid(dummy) else -2.0
	out("frag dummy %s dead %s" % [dummy.race if is_instance_valid(dummy) else "-", str(dummy.dead) if is_instance_valid(dummy) else "-"])
	out("RESULT fragtest wood %s bare %s hurt6m %.0f fires %d" % [res["wood"], res["bare"], hurt, m().fires.size()])

## A thrown flare (Ari: "it burned out like a firecracker"): it must land, lie still and keep
## burning for its whole time where it fell.
func _flaretest(p: Node) -> void:
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	m().hud.inventory_open = false
	p.hp = 5000.0
	for a in m().aliens():
		a.queue_free()
	p.inv["rh"] = {"id": "flare"}
	p._update_held()
	await get_tree().process_frame
	var t0 := Time.get_ticks_msec()
	p._throw("flare", "rh")
	var fl: Node3D = null
	for i in 120:
		await get_tree().physics_frame
		var g := get_tree().get_nodes_in_group("flare")
		if g.size() > 0:
			fl = g[0]
			break
	if fl == null:
		out("RESULT flaretest none")
		return
	var last := fl.global_position
	var life := 0.0
	var moved_late := 0.0
	var lit := true
	for s in 70:
		await get_tree().create_timer(1.0).timeout
		if not is_instance_valid(fl):
			break
		life = (Time.get_ticks_msec() - t0) / 1000.0
		var pos := fl.global_position
		if s >= 4:
			moved_late = maxf(moved_late, pos.distance_to(last))
		last = pos
		var l: OmniLight3D = null
		for c in fl.get_children():
			if c is OmniLight3D:
				l = c
		if l == null or not l.visible or l.light_energy < 0.5:
			lit = false
		if s % 5 == 0:
			out("[FLARE] t %.0f pos %s vel %.2f light %s" % [life, str(pos.snapped(Vector3.ONE * 0.01)), (fl as RigidBody3D).linear_velocity.length() if fl is RigidBody3D else 0.0, str(l.light_energy) if l else "none"])
	out("RESULT flaretest life %.0f lit %s moved %.2f" % [life, str(lit), moved_late])
	get_tree().quit()

## Our base attacked: where the aliens come in (far from the team), and the Levits on their jets
## never pass through a wall or the ceiling (rooms are H = 3.4 m high, the hangar 7 m).
func _basefly(p: Node) -> void:
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	p.hp = 50000.0
	var near := 1e9
	for a in m().aliens():
		near = minf(near, a.global_position.distance_to(p.global_position))
	out("[FLY] start: nearest alien %.1f m from the team" % near)
	# every alien of the waves must be where the team can walk to (not behind a wall)
	m().waves_left = 9
	var lost := 0
	var seen_ids := {}
	var nm: RID = p.get_world_3d().navigation_map
	for w in 6:
		m()._wave_t = 0.0
		for f in 3:
			await get_tree().physics_frame
		for a in m().aliens():
			if seen_ids.has(a.name) or a.dead:
				continue
			seen_ids[a.name] = true
			var path := NavigationServer3D.map_get_path(nm, p.global_position, a.global_position, true)
			var end: Vector3 = path[path.size() - 1] if path.size() > 0 else Vector3(1e6, 0, 0)
			if Vector2(end.x - a.global_position.x, end.z - a.global_position.z).length() > 1.2:
				lost += 1
				out("[FLY] out of reach: %s at %s (path ends %s)" % [a.name, str(a.global_position.snapped(Vector3.ONE * 0.1)), str(end.snapped(Vector3.ONE * 0.1))])
	out("[FLY] reach: %d aliens, %d out of reach" % [seen_ids.size(), lost])
	m().waves_left = 0
	var top := 0.0
	var inside := 0
	var above := 0
	var flights := 0
	var was := {}
	var ss: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	for f in 60 * 70:
		await get_tree().physics_frame
		p.hp = 50000.0
		if f % 300 == 0 and m().t > 16.0:
			for a in m().aliens():
				if not a.dead:
					a.hear(p.global_position, 80.0)
		for a in m().aliens():
			if a.dead or not String(a.race).begins_with("levit"):
				continue
			if a.flying and not was.get(a.name, false):
				flights += 1
			was[a.name] = a.flying
			# (0.80) the big hangar is 10 m tall: flying high in it is fine, over the base's roof is not
			if a.global_position.y > 2.5:
				var rq := PhysicsRayQueryParameters3D.create(a.global_position + Vector3(0, 0.5, 0), a.global_position + Vector3(0, 40, 0), Game.WORLD)
				if ss.intersect_ray(rq).is_empty():
					above += 1
					if above == 1:
						out("[FLY] over the roof: %s at %s jet %s" % [a.name, str(a.global_position.snapped(Vector3.ONE * 0.1)), str(a._jet)])
			top = maxf(top, a.global_position.y)
			var q := PhysicsPointQueryParameters3D.new()
			q.position = a.global_position + Vector3(0, 1.0, 0)
			q.collision_mask = Game.WORLD
			if not ss.intersect_point(q, 1).is_empty():
				inside += 1
	out("RESULT basefly top %.2f above %d inside %d flights %d hp %.0f unreachable %d" % [top, above, inside, flights, p.hp, lost])
	get_tree().quit()

func _basewalk(p: Node) -> void:
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	m().hud.inventory_open = false
	p.set_physics_process(false)
	p.set_meta("ghost", true)
	p.hp = 5000.0
	if Game.cmd_arg("attack", "") == "1":
		p.light_on = true
		await get_tree().create_timer(1.0).timeout
	if m().home():
		m()._radar_alarm("RADAR: test")
	var cells: Array = Net.mission_params["base"]
	var gw := int(Net.mission_params["grid_w"])
	var n := 0
	for i in cells.size():
		if String(cells[i]["type"]) == "":
			continue
		var o := Vector3((i % gw) * 12.0, 0, (i / gw) * 12.0)
		p.global_position = o + Vector3(2.0, 0.3, 10.0)
		_aim_at(p, o + Vector3(8.0, 1.2, 3.0))
		for f in 10:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("user://base%s_%d_%s.png" % ["A" if not m().home() else "", n, cells[i]["type"]])
		n += 1
	# the room still being built (cell 14), seen from the infirmary next door
	p.global_position = Vector3(24.0 - 3.0, 0.3, 24.0 + 6.2)
	_aim_at(p, Vector3(24.0 + 3.0, 1.2, 24.0 + 6.0))
	for f in 40:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("user://base%s_build.png" % ["A" if not m().home() else ""])
	out("terminals %d: %s" % [m().map["terminals"].size(), m().map["terminals"].map(func(t): return t["kind"])])
	var tm: Dictionary = m().map["terminals"][0]
	p.global_position = tm["pos"] + Vector3(0, 0.3, 0)
	out("near %s" % m().terminal_near(p.global_position).get("kind", "-"))
	out("RESULT basewalk %d rooms" % n)
	get_tree().quit()

## (0.70) Co-op: one pot for the team. Each one earns something different on his own machine
## (host: 2 kills and an alien pack; client: a capture and a revive); both must count the same pot
## and the same share, a walk-out only his own part.
func _potcoop(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started() or m().players().size() < 2:
		return
	step = 1
	var host := Game.autotest() == "pothost"
	if host:
		p.kills = 2
		p.salvage = 150
	else:
		p.captures = 1
		p.revives = 1
	await get_tree().create_timer(3.0).timeout
	var pot: Dictionary = m().team_pot(true, 1.0)
	var own: Dictionary = m().team_pot(true, 1.0, p)
	out("[POT] %s total %d share %d n %d found %d | alone %d" % [Game.autotest(), pot["total"], pot["share"], pot["n"], pot["found"], own["share"]])
	out("RESULT pot %s total %d share %d n %d" % [Game.autotest(), pot["total"], pot["share"], pot["n"]])
	out(m().pot_text(pot))
	# the real end of the mission: each machine pays its own merc his share
	var money0 := int(Game.merc.get("money", 0))
	await get_tree().create_timer(1.0).timeout
	if host:
		m()._end.rpc(true, "Test hromádky.")
	for i in 20:
		await get_tree().create_timer(0.25).timeout
		if m().finished:
			break
	await get_tree().create_timer(0.5).timeout
	out("RESULT potpaid %s paid %d money +%d" % [Game.autotest(), int(m().my_pot.get("share", -1)), int(Game.merc.get("money", 0)) - money0])
	await get_tree().create_timer(2.0).timeout
	get_tree().quit()

## Co-op bandaging: the client is hit (bleeding), the host bandages him; then the host is hit
## and treats himself. Both log their health for a while after: it must stop dropping.
func _coopheal(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	for a in m().aliens():
		a.set_physics_process(false)
		a.global_position += Vector3(0, -200, 0)
	var host := Game.autotest() == "coophealhost"
	await get_tree().create_timer(2.0).timeout
	if host:
		var other: Node = null
		for q in m().players():
			if q != p:
				other = q
		if other == null:
			out("RESULT coopheal no client"); get_tree().quit(); return
		other.hurt.rpc_id(other.get_multiplayer_authority(), 9.0, other.global_position + Vector3(0, 0, 3))
		other.hurt.rpc_id(other.get_multiplayer_authority(), 9.0, other.global_position + Vector3(0, 0, 3))
		await get_tree().create_timer(1.5).timeout
		p.global_position = other.global_position + Vector3(1.0, 0, 0)
		p.inv["rh"] = {"id": "medkit", "uses": 4}
		p._update_held()
		await get_tree().create_timer(0.5).timeout
		out("host treats: target %s" % (p.heal_target().display_name if p.heal_target() else "-"))
		p._treat_teammate("rh")
		await get_tree().create_timer(4.0).timeout
		# now himself
		p.hurt(9.0, p.global_position + Vector3(0, 0, 3))
		p.hurt(9.0, p.global_position + Vector3(0, 0, 3))
		out("host hurt: hp %.1f bleeding %.2f" % [p.hp, p.bleeding])
		p.inv["rh"] = {"id": "medkit", "uses": 4}
		p._heal_self()
		await get_tree().create_timer(3.6).timeout
		var h0: float = p.hp
		await get_tree().create_timer(5.0).timeout
		out("host after self-bandage: hp %.1f -> %.1f bleeding %.2f" % [h0, p.hp, p.bleeding])
		out("RESULT coopheal host %s" % ("ok" if p.hp >= h0 - 0.05 else "PORAD KRVACI"))
		await get_tree().create_timer(3.0).timeout
		get_tree().quit()
	else:
		for k in 16:
			await get_tree().create_timer(1.0).timeout
			out("client t=%d hp %.1f bleeding %.2f healed_t %.1f" % [k, p.hp, p.bleeding, p.healed_t])
		get_tree().quit()

## (0.69) Alone at the Kondor: after the end (transport / loading screen) nothing hurts him any
## more, the aliens hold their fire; and fear rises a third slower (STRESS_GAIN).
func _safeend(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.stress = 0.0
	p.stress = 30.0
	var rise: float = p.stress
	p.stress = 10.0
	var fall: float = p.stress
	p.global_position = m().map["evac"] + Vector3(0, 0.3, 0)
	p.wants_evac = true
	for i in 40:
		await get_tree().create_timer(0.25).timeout
		if m().finished:
			break
	var hp0: float = p.hp
	p.hurt(20.0, p.global_position + Vector3(0, 0, 3), false, "plasma")
	p.bleeding = 2.0
	var shots := 0
	for a in m().aliens():
		if a.dead or not a.has_method("_fire"):
			continue
		var before := m().get_child_count()
		a._fire(p)
		shots += m().get_child_count() - before
	await get_tree().create_timer(1.0).timeout
	out("RESULT safeend finished %s hp %.1f -> %.1f shots %d stress_rise %.1f fall %.1f" % [m().finished, hp0, p.hp, shots, rise, fall])
	get_tree().quit()

## (Ari 2026-11-27) ARM-03, the alloy suit over the camouflage: seen on the body (the vest of the look
## and the cargo pockets go), synced in the gear mask, and how much of a hit it stops next to the vests.
func _suitwear(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 5000.0
	p.max_hp = 5000.0
	var got := {}
	for ar in ["", "vesta", "pancir", "oblek"]:
		for kind in ["", "plasma", "claw"]:
			p.armor = ar
			p.vest_wear = 0.0
			p.stim_until = -1.0
			var h0: float = p.hp
			p.hurt(100.0, p.global_position + Vector3(0, 0, -20), false, kind)
			got["%s/%s" % [ar if ar != "" else "none", kind if kind != "" else "bullet"]] = h0 - p.hp
	p.armor = "oblek"
	p.gear = p._gear_mask()
	p._apply_gear()
	var sn: Node3D = p._gear_nodes.get("Gear_Suit")
	var vest: Node3D = p._gear_nodes.get("Look_VestHarness")
	var line := ""
	for k in got:
		line += " %s %.0f" % [k, got[k]]
	out("RESULT suitwear bit %s visible %s vest_hidden %s icon %s research %s shop %s%s" % [(p.gear >> 12) & 1 == 1, sn != null and sn.visible,
		vest == null or not vest.visible, ResourceLoader.exists("res://assets/icons/oblek.png"), Campaign.RESEARCH.has("oblek"), Campaign.SHOP.has("oblek") and Campaign.SHOP_AL.has("oblek"), line])
	get_tree().quit()

## (Ari 2026-11-27) parts on the RZ-94 sabre, the Claymore and the ST-01 turret: without and with.
func _newmods(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	for a in m().aliens():
		a.queue_free()
	var mc: Dictionary = p.merc
	mc["mods"] = {}
	mc["fit"] = {}
	# the sabre: a swing's cool-down, the cut
	var rule: Dictionary = Game.ITEMS["savle"]
	p._melee("rh", rule)
	var cd0: float = p.fire_cd
	mc["mods"]["savle"] = ["vyvazeni", "brus", "ergo", "pouzdro"]
	mc["fit"]["savle"] = {"vyvazeni": "vyvazeni", "brus": "brus", "ergo": "ergo", "pouzdro": "pouzdro"}
	p._melee("rh", rule)
	var cd1: float = p.fire_cd
	var draw: float = Game.fetch_time("savle", "side", mc) / Game.fetch_time("savle", "side", {})
	# the Claymore: the wire's half-length, the blast at 10 m in front
	var at: Vector3 = p.global_position + Vector3(0, 0, -3)
	m().add_mine(at, String(p.name), Vector3(0, 0, -1))
	var mn0: Dictionary = m().mines[-1]
	var w0: float = (mn0["a"] as Vector3).distance_to(mn0["b"])
	mc["mods"]["mine"] = ["kulicky", "drat", "nozky"]
	mc["fit"]["mine"] = {"kulicky": "kulicky", "drat": "drat", "nozky": "nozky"}
	m().add_mine(at + Vector3(4, 0, 0), String(p.name), Vector3(0, 0, -1))
	var mn1: Dictionary = m().mines[-1]
	var w1: float = (mn1["a"] as Vector3).distance_to(mn1["b"])
	# the turret: ammo, hp, turning, reach
	m().req_sentry(p.global_position + Vector3(3, 0, 3), Vector3(0, 0, -1), String(p.name), -1, "rifle")
	mc["mods"]["sentry"] = ["zasobnik", "servo", "plechy", "cidlo"]
	mc["fit"]["sentry"] = {"zasobnik": "zasobnik", "servo": "servo", "plechy": "plechy", "cidlo": "cidlo"}
	m().req_sentry(p.global_position + Vector3(-3, 0, 3), Vector3(0, 0, -1), String(p.name), -1, "rifle")
	await get_tree().create_timer(0.3).timeout
	var st: Array = m().sentries()
	var s0: Node = st[0]
	var s1: Node = st[1]
	out("RESULT newmods sabre_cd %.2f->%.2f draw %.2f wire %.1f->%.1f turret_ammo %d->%d hp %.0f->%.0f turn %.1f range %.1f ui_guns %s" % [cd0, cd1, draw, w0, w1, s0.ammo_max(), s1.ammo_max(), s0.hp, s1.hp, s1.k_turn, s1.k_range,
		Game.MOD_FITS.has("savle") and Game.MOD_FITS.has("mine") and Game.MOD_FITS.has("sentry")])
	get_tree().quit()

## (0.7x, Ari: "odletí z mise bez úspěchu a věci se vytratí") a failed mission: who stands at the
## transport keeps what he still carries, who stays out there (down, dead) loses all he took.
func _failkit(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	var kit := ["rifle", "rifle_clip", "rifle_clip", "grenade", "vesta"]
	var now := ["rifle", "rifle_clip", "vesta"]          # one clip and the grenade used up
	m().kits[1] = kit.duplicate()
	m().kits_now[1] = now.duplicate()
	m().kits[77] = kit.duplicate()                       # a co-op player who walked out at the transport
	m().kits_now[77] = now.duplicate()
	m()._out_safe[77] = true
	m().kits[78] = kit.duplicate()                       # ... and one who walked out in the field
	m().kits_now[78] = now.duplicate()
	p.global_position = m().map["evac"] + Vector3(0, 0.3, 0)
	await get_tree().create_timer(0.3).timeout
	var a: Dictionary = m().gear_lost(false)
	var aboard: bool = int(a[1].get("rifle_clip", 0)) == 1 and int(a[1].get("grenade", 0)) == 1 and not a[1].has("rifle") and not a[1].has("vesta")
	var walk_safe: bool = not a[77].has("rifle") and int(a[77].get("grenade", 0)) == 1
	var walk_field: bool = int(a[78].get("rifle", 0)) == 1 and int(a[78].get("rifle_clip", 0)) == 2
	var won: Dictionary = m().gear_lost(true)
	var same_won: bool = won[1] == a[1]
	# down far from the transport when it flies off: all of it stays there
	p.global_position = m().map["evac"] + Vector3(40, 0.3, 0)
	p.downed = true
	m()._abandoned = true
	var b: Dictionary = m().gear_lost(false)
	var left: bool = int(b[1].get("rifle", 0)) == 1 and int(b[1].get("rifle_clip", 0)) == 2 and int(b[1].get("vesta", 0)) == 1
	# (Ari 2026-11-26) the same man fell, but the team won: his kit goes home with them, only what
	# he used up is gone; who walked out in the field (his body gone) still loses all
	var bw: Dictionary = m().gear_lost(true)
	var site: Dictionary = m()._fallen_site(false, bw, true)
	var fell_won: bool = bw[1] == a[1] and int(bw[78].get("rifle", 0)) == 1 and (site.get("brought", []) as Array).size() == 1 \
		and (site["brought"][0]["armory"] as Dictionary).is_empty() and site["brought"][0].has("mods")
	# (Ari 2026-11-27) a rifle dropped in panic and left lying: a won mission takes it home, a failed
	# one does not; a friend who carried it home makes up for it; an alien gun carried home is found
	p.global_position = m().map["evac"] + Vector3(0, 0.3, 0)
	p.downed = false
	m()._abandoned = false
	m().kits.erase(78)
	m().kits_now.erase(78)
	m().kits_now[1] = ["rifle_clip", "vesta", "a_rifle"]           # no rifle in hand, an alien gun
	m().drop_item({"id": "rifle"}, p.global_position + Vector3(2, 0, 0))
	await get_tree().create_timer(0.2).timeout
	var gw: Dictionary = m().gear_lost(true)
	var ground_won: bool = not gw[1].has("rifle") and int(m().gear_found.get("a_rifle", 0)) == 1
	var gf: Dictionary = m().gear_lost(false)
	var ground_fail: bool = int(gf[1].get("rifle", 0)) == 1
	for pid in m().pickups.keys():
		m().take_pickup(pid)
	m().kits_now[77] = ["rifle", "rifle", "rifle_clip", "vesta"]    # the friend picked it up
	var gm: Dictionary = m().gear_lost(false)
	var friend: bool = not gm[1].has("rifle") and not gm[77].has("rifle") and not m().gear_found.has("rifle")
	# the host hands out what lies on the ground: one request = one piece (two at once: one gets it)
	p.inv.erase("lh")
	var held: int = p.inv.size()
	m().drop_item({"id": "grenade"}, p.global_position)
	await get_tree().create_timer(0.2).timeout
	var gpid: String = m().pickups.keys()[0]
	m().req_pickup(gpid)
	m().req_pickup(gpid)
	var once: bool = p.inv.size() == held + 1 and m().pickups.is_empty()
	out("RESULT failkit aboard %s walk_safe %s walk_field %s same_as_won %s left_behind %s fell_won %s ground_won %s ground_fail %s friend %s pickup_once %s" % [aboard, walk_safe, walk_field, same_won, left, fell_won, ground_won, ground_fail, friend, once])
	get_tree().quit()

## (Ari 2026-11-27) the turret's reach is 50 m (was 25) and it turns onto a target before firing:
## an alien moving 40 m away gets shot; the first shot comes only after the head is on it.
func _sentryrange(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 5000.0
	var g: Node = null
	for a in m().aliens():
		if g == null and a.race == "grey":
			g = a
		else:
			a.queue_free()
	g.set_physics_process(false)
	g.global_position = p.global_position + Vector3(0, -200, 0)
	p.inv["p0"] = {"id": "sentry"}
	var ss: PhysicsDirectSpaceState3D = m().get_world_3d().direct_space_state
	var dist := 40.0
	for k in 32:
		var yaw := k * TAU / 32.0
		var fw := Vector3(-sin(yaw), 0, -cos(yaw))
		var o: Vector3 = p.global_position + Vector3(0, 1.0, 0)
		if ss.intersect_ray(PhysicsRayQueryParameters3D.create(o, o + fw * (dist + 3.0), Game.WORLD | Game.GLASS)).is_empty():
			p.rotation.y = yaw
			break
	p.head.rotation.x = 0.0
	await get_tree().physics_frame
	p._place_sentry()
	await get_tree().create_timer(6.5).timeout
	var st: Array = m().sentries()
	if st.is_empty():
		out("RESULT sentryrange placed 0")
		get_tree().quit()
		return
	var s: Node = st[0]
	var fwd: Vector3 = -s.global_transform.basis.z
	fwd.y = 0
	fwd = fwd.normalized()
	var side := Vector3(-fwd.z, 0, fwd.x)
	p.global_position = s.global_position - fwd * 3.0 + side * 2.0 + Vector3(0, 0.3, 0)
	# off to the side of its arc (0.9 rad) at 40 m: the head has to turn there first
	# the widest angle in its arc (up to 0.95 rad, either side) where it can see 40 m out
	var spot := Vector3.INF
	for k in 20:
		var ang: float = (0.95 - (k / 2) * 0.05) * (1.0 if k % 2 == 0 else -1.0)
		var at: Vector3 = s.global_position + (fwd * cos(ang) + side * sin(ang)) * dist
		var gh := ss.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3(0, 6, 0), at + Vector3(0, -6, 0), Game.WORLD))
		if gh.is_empty():
			continue
		g.global_position = gh.position + Vector3(0, 0.1, 0)
		if s._sees(g):
			spot = g.global_position
			break
	if spot == Vector3.INF:
		out("RESULT sentryrange nospot")
		get_tree().quit()
		return
	g.hp = 5000.0
	g._speed = 1.5
	var yaw0: float = s.yaw
	var t0 := Time.get_ticks_msec()
	var first_ms := -1
	var yaw_at_first := 0.0
	var a0: int = s.fired
	for i in 200:
		await get_tree().physics_frame
		if s.fired > a0 and first_ms < 0:
			first_ms = Time.get_ticks_msec() - t0
			yaw_at_first = s.yaw
	var shots: int = s.fired - a0
	var turned: float = absf(yaw_at_first - yaw0)
	if shots == 0:
		out("[SR] watch %s moving %s sees %s target %s" % [s._watchable(g), s._moving(g), s._sees(g), s._target])
	out("RESULT sentryrange dist %.0f shots %d first_ms %d turned %.2f range %.0f" % [g.global_position.distance_to(s.global_position), shots, first_ms, turned, s.RANGE])
	get_tree().quit()

## (Ari 2026-11-27) a turret set down on the mission: won -> it comes home (not lost), failed (fled,
## wiped) -> it stays there and is lost; a destroyed one is lost either way. Real placement, real
## kit reports; a second turret of a co-op player (P77, walked out at the transport) the same.
func _sentryhome(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 5000.0
	for a in m().aliens():
		a.set_physics_process(false)
		a.global_position += Vector3(0, -200, 0)
	p.inv["p0"] = {"id": "sentry"}
	m().kits[1] = ["sentry"]
	m().kits_now[1] = ["sentry"]
	p.head.rotation.x = 0.0
	await get_tree().physics_frame
	p._place_sentry()
	await get_tree().create_timer(6.5).timeout
	var placed: int = m().sentries().size()
	await get_tree().create_timer(4.0).timeout      # (the kit is reported every 3 s - without the turret)
	var carried: bool = "sentry" in (m().kits_now.get(1, []) as Array)
	# a co-op player's turret
	m().kits[77] = ["sentry", "rifle"]
	m().kits_now[77] = ["rifle"]
	m()._out_safe[77] = true
	m()._sentry_add("Sentry_test77", p.global_position + Vector3(9, 0, 0), Vector3(0, 0, -1), "rifle", "P77", -1)
	await get_tree().create_timer(0.3).timeout
	var won: Dictionary = m().gear_lost(true)
	var lost: Dictionary = m().gear_lost(false)
	var won_ok: bool = not won[1].has("sentry") and not won[77].has("sentry")
	var lost_ok: bool = int(lost[1].get("sentry", 0)) == 1 and int(lost[77].get("sentry", 0)) == 1
	# a wrecked turret: lost even when the mission is won
	var s: Node = m().get_node_or_null("Sentry_test77")
	if s:
		m().explode(s.global_position + Vector3(0.5, 0.3, 0), 3.0, 400.0, "-", true)
	await get_tree().create_timer(0.5).timeout
	var won2: Dictionary = m().gear_lost(true)
	var wreck_ok: bool = int(won2[77].get("sentry", 0)) == 1 and not won2[1].has("sentry")
	out("RESULT sentryhome placed %d carried %s won_back %s failed_lost %s wrecked_lost %s" % [placed, carried, won_ok, lost_ok, wreck_ok])
	get_tree().quit()

## (Ari 2026-11-26) "Vyzvednout padlé": the site of a wiped team - same map, the bodies with their
## kit, the survivors around. Pick up both kits (F), the banner, and at the transport both go home.
func _recoverymission(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 5000.0
	await get_tree().create_timer(1.0).timeout
	var bodies: Array = Net.mission_params.get("bodies", [])
	var crew: int = m().aliens().size()
	var near := 0
	for a in m().aliens():
		for b in bodies:
			var bp := Vector3(float(b["pos"][0]), float(b["pos"][1]), float(b["pos"][2]))
			if a.global_position.distance_to(bp) < 17.0:
				near += 1
				break
		a.set_physics_process(false)
	var ufo: bool = m().map.get("ufo", Vector3.ZERO) != Vector3.ZERO
	var kits0: int = m().kits_left()
	var txt0: String = m().objective_text()
	var names := []
	for pid in m().pickups:
		names.append(m().pickup_name(m().pickups[pid]["item"]))
	out("[REC] ufo %s crew %d near %d kits %d text '%s' names %s" % [ufo, crew, near, kits0, txt0, names])
	if DisplayServer.get_name() != "headless":
		var bn: Node3D = m().pickups.values()[0]["node"]
		var cam := Camera3D.new()
		m().add_child(cam)
		cam.global_position = bn.global_position + Vector3(2.2, 1.6, 2.2)
		cam.look_at(bn.global_position + Vector3(0, 0.3, 0))
		cam.current = true
		await get_tree().create_timer(0.6).timeout
		get_viewport().get_texture().get_image().save_png("user://recovery_body.png")
		cam.queue_free()
	for k in kits0:
		var pid: String = m().pickups.keys().filter(func(x): return String(m().pickups[x]["item"].get("id", "")) == "fallen_kit")[0]
		p.global_position = (m().pickups[pid]["node"] as Node3D).global_position + Vector3(0.3, 0.4, 0)
		await get_tree().create_timer(0.3).timeout
		p._pick_up()
		await get_tree().create_timer(0.4).timeout
	await get_tree().create_timer(2.5).timeout
	var done: bool = m().objective_done()
	p.global_position = m().map["evac"] + Vector3(0, 0.3, 0)
	await get_tree().create_timer(0.3).timeout
	var site: Dictionary = m()._fallen_site(false, {})
	# who carried them falls out there: nothing goes home
	p.dead = true
	var lost_site: Dictionary = m()._fallen_site(false, {})
	p.dead = false
	out("RESULT recoverymission ufo %s crew %d near %s kits %d left %d carried %d done %s brought %d dead_brings %d" % [ufo, crew, near > 0, kits0, m().kits_left(), m()._kit_carry.size(), done, (site.get("brought", []) as Array).size(), (lost_site.get("brought", []) as Array).size()])
	get_tree().quit()

## (0.69, Ari: the game crashed flying home) a co-op mission won: the aliens gone, everyone at the
## Kondor, the transport for each, then out (each closes it after his own few seconds).
func _coopevac(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started() or Net.roster.size() < int(Game.cmd_arg("players", "2")):
		return
	step = 1
	p.hp = 5000.0
	await get_tree().create_timer(2.0).timeout
	if not multiplayer.is_server() and Game.cmd_arg("walkout", "0") == "1":
		# he leaves alone first; the host plays on and flies home later
		out("[EVAC] client walks out")
		m().leave_from_menu()
		return
	if multiplayer.is_server() and Game.cmd_arg("walkout", "0") == "1":
		await get_tree().create_timer(12.0).timeout
	if multiplayer.is_server() and Game.cmd_arg("fail", "0") != "1":
		for a in m().aliens():
			if not a.dead:
				a.damage(9999.0, a.global_position + Vector3(0, 0, 1), p)
		await get_tree().create_timer(1.0).timeout
		if Game.cmd_arg("reinf", "1") != "0":
			# (Ari) the job done, then reinforcements land - flying off now is still a success
			for i in 20:
				if m().objective_done():
					break
				await get_tree().create_timer(0.25).timeout
			var was: bool = m().objective_done()
			m().spawn_alien("grey", m().free_spot(m().map["evac"] + Vector3(30, 0.3, 30)))
			for i in 12:
				await get_tree().create_timer(0.25).timeout
				if not m().objective_done():
					break
			var hidden: bool = was and not m().objective_done()
			out("[EVAC] reinforcements: done %s alive %d" % [m().objective_done(), m().alive_aliens()])
			if Game.cmd_arg("reinf", "1") == "early":
				# off they fly with the reinforcements standing: success, a worse rating
				out("[EVAC] early: quality %.2f won-rating %.2f" % [m().quality(true), 1.0])
				for a in m().aliens():
					a.set_physics_process(false)
				p.global_position = m().map["evac"] + Vector3(0, 0.3, 0)
				p.wants_evac = true
				for i in 40:
					await get_tree().create_timer(0.25).timeout
					if m().finished:
						break
				out("[EVAC] early end finished %s" % m().finished)
				get_tree().quit()
				return
			for a in m().aliens():
				if not a.dead:
					a.damage(9999.0, a.global_position + Vector3(0, 0, 1), p)
			for i in 20:
				await get_tree().create_timer(0.25).timeout
				if m().objective_done():
					break
			out("[EVAC] reinf cleared: hidden %s back %s" % [hidden, m().objective_done()])
	p.global_position = m().map["evac"] + Vector3(randf_range(-1, 1), 0.3, randf_range(-1, 1))
	p.wants_evac = true
	out("[EVAC] %s at the Kondor" % mode)
	if Game.cmd_arg("fail", "0") == "1":
		p.hp = 5000.0
		for a in m().aliens():
			a.set_physics_process(false)      # (they must not end it first)
	if multiplayer.is_server() and Game.cmd_arg("fail", "0") == "1":
		# (0.7x, Ari) a failed mission, everybody aboard with all his kit: nothing may be lost
		await get_tree().create_timer(4.0).timeout      # (each reports what he carries every 3 s)
		var gl: Dictionary = m().gear_lost(false)
		var n_lost := 0
		var n_kit := 0
		for peer in m().kits:
			n_kit += (m().kits[peer] as Array).size()
			for it in gl.get(peer, {}):
				n_lost += int(gl[peer][it])
		out("[EVAC] fail kit players %d items %d lost %d" % [m().kits.size(), n_kit, n_lost])
		if not m().finished:
			m().leave_from_menu()
	for i in 80:
		await get_tree().create_timer(0.25).timeout
		if m().finished:
			break
	out("[EVAC] %s finished %s transport %s" % [mode, m().finished, is_instance_valid(m().transport)])
	await get_tree().create_timer(float(Game.cmd_arg("hold", "3.0"))).timeout
	if is_instance_valid(m().transport):
		m().transport.finish()
	out("[EVAC] %s closed the transport" % mode)

## (0.69) A co-op client walks out ("Opustit misi"): from that moment the host's aliens drop him
## and nothing they do hurts him on his result / loading screen.
func _safeout(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started() or m().players().size() < 2:
		return
	step = 1
	p.hp = maxf(p.hp, 30.0)
	for a in m().aliens():
		a.set_physics_process(false)
	if mode == "safeoutclient":
		await get_tree().create_timer(2.0).timeout
		m().leave_from_menu()
		var hp0: float = p.hp
		await get_tree().create_timer(5.0).timeout
		out("RESULT safeout client finished %s hp %.1f -> %.1f" % [m().finished, hp0, p.hp])
		get_tree().quit()
		return
	var other: Node = null
	for q in m().players():
		if q != p:
			other = q
	for i in 30:
		await get_tree().create_timer(0.25).timeout
		if m().is_out(other):
			break
	var g: Node = null
	for a in m().aliens():
		if not a.dead and a.has_method("_fire"):
			g = a
			break
	var shots := 0
	if g:
		g.target = other
		var before := m().get_child_count()
		g._fire(other)
		shots = m().get_child_count() - before
	other.hurt.rpc_id(other.get_multiplayer_authority(), 25.0, other.global_position + Vector3(0, 0, 3))
	await get_tree().create_timer(1.0).timeout
	out("RESULT safeout host out %s players %d shots %d finished %s" % [m().is_out(other), m().players().size(), shots, m().finished])
	await get_tree().create_timer(4.0).timeout
	get_tree().quit()

## Climbing: a 2 m block (from the ground), a 2.9 m block (jump + Space held), then a house roof.
## A Levit takes a lone merc with its tentacles and carries him off.
func _levgrab(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	var ls: Array = m().aliens().filter(func(a): return a.race == "levit")
	if ls.is_empty():
		return
	step = 1
	for a in m().aliens():
		if not a in ls:
			a.queue_free()
	var l: Node = ls[0]
	for o in ls.slice(1):
		o.queue_free()
	p.hp = 999.0
	l.global_position = m().free_spot(p.global_position + Vector3(0, 0.3, 6))     # (behind the ramp - not on a wing)
	l.target = p
	l.last_seen = p.global_position
	l._enter_combat(null)
	l._grab_cd = 0.0
	l.phase = "grab"
	for i in 40:
		await get_tree().create_timer(0.25).timeout
		if i % 4 == 0: out("lev %s phase %s state %s" % [l.global_position, l.phase, l.state])
		if p.ko:
			break
	await get_tree().create_timer(3.0).timeout
	out("RESULT levgrab ko %s carried %s state %s phase %s dist %.1f lpos %s" % [p.ko, p.carried_by != 0, l.state, l.phase, l.global_position.distance_to(p.global_position), l.global_position])
	get_tree().quit()

## A Šedivák hit hard: his suit fails (slower, worse aim).
func _suittest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	var gs: Array = m().aliens().filter(func(a): return a.tac == "grey")
	if gs.is_empty():
		return
	step = 1
	var g: Node = gs[0]
	var r0: float = g.run_spd
	g.state = g.S.COMBAT
	g.damage(float(g.R["hp"]) * 0.65, g.global_position + Vector3(0, 1, 2), null)
	await get_tree().create_timer(0.3).timeout
	out("RESULT suittest down %s run %.1f -> %.1f alive %s" % [g.suit_down, r0, g.run_spd, not g.dead])
	get_tree().quit()

## The shield: low it stops half from the front, up nearly all; acid wears it out until it breaks.
## Pictures through the raised shield's window: with the flashlight off and on (Ari: the light
## used to make the window glow, nothing could be seen through it).
func _shieldshot(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 9999.0
	for a in m().aliens():
		a.set_physics_process(false)
	p.inv["rh"] = {"id": "pistol", "loaded": 10}
	p.inv["lh"] = {"id": "stit"}
	p._update_held()
	m().hud.inventory_open = false
	var n := 0
	for lit in [false, true]:
		p.light_on = lit
		for up in [false, true]:
			if up:
				Input.action_press("aim")
			else:
				Input.action_release("aim")
			await get_tree().create_timer(1.0).timeout
			get_viewport().get_texture().get_image().save_png("user://shield_%s_%s.png" % ["light" if lit else "dark", "up" if up else "low"])
			n += 1
	# (0.60) a plasma bolt from the front on the raised shield: it bursts on its face
	Input.action_press("aim")
	await get_tree().create_timer(0.5).timeout
	var fw: Vector3 = -p.global_transform.basis.z
	var from: Vector3 = p.global_position + fw * 9.0 + Vector3(0, 1.3, 0)
	var bolt := Node3D.new()
	bolt.set_script(load("res://scripts/bolt.gd"))
	bolt.kind = "plasma"
	bolt.dir = (p.global_position + Vector3(0, 1.3, 0) - from).normalized()
	bolt.shooter_pos = from
	bolt.mission = m()
	m().add_child(bolt)
	bolt.global_position = from
	var h0: float = p.hp
	for f in 40:
		await get_tree().physics_frame
		if not is_instance_valid(bolt):
			break
	await get_tree().create_timer(0.08).timeout
	get_viewport().get_texture().get_image().save_png("user://shield_burst.png")
	await get_tree().create_timer(0.5).timeout
	out("shield burst %d hurt %.1f" % [int(m().get_meta("shield_bursts", 0)), h0 - p.hp])
	Input.action_release("aim")
	out("RESULT shieldshot %d" % n)
	get_tree().quit()

func _shieldtest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	var sid := Game.cmd_arg("shield", "stit")      # (0.80) --shield=stit_x: the alloy BSH-02
	p.hp = 9999.0
	p.armor = ""
	p.inv["rh"] = {"id": "pistol", "loaded": 10}
	p.inv["lh"] = {"id": sid}
	p._update_held()
	m().hud.inventory_open = false
	await get_tree().create_timer(0.3).timeout
	var front: Vector3 = p.global_position - p.global_transform.basis.z * 10.0
	var h0: float = p.hp
	p.hurt(20.0, front)
	var low: float = h0 - p.hp
	Input.action_press("aim")
	await get_tree().create_timer(0.3).timeout
	var h1: float = p.hp
	p.hurt(20.0, front)
	var up: float = h1 - p.hp
	var n := 0
	while p.item_in("lh").get("id", "") == sid and n < 200:
		p.hurt(30.0, front, true)
		n += 1
	var broke: bool = p.item_in("lh").is_empty()
	# 0.57: BSH-01 against plasma, and a heavy blow knocks it aside
	p.inv["lh"] = {"id": sid}
	p._update_held()
	p.stamina = 100.0
	await get_tree().create_timer(0.3).timeout
	var h2: float = p.hp
	p.hurt(20.0, front, false, "plasma")
	var pl: float = h2 - p.hp
	p.hurt(35.0, front, false, "blow")
	await get_tree().physics_frame
	await get_tree().physics_frame
	var knocked: bool = p._shield_knock > 0.0 and not p.shield_up
	Input.action_release("aim")
	# ARM-02 against ARM-01: more stopped; plasma on the same plates wears them down
	p.inv.erase("lh")
	p._update_held()
	var vd := {}
	for av in ["vesta", "pancir"]:
		p.armor = av
		var hv: float = p.hp
		p.hurt(20.0, front)
		vd[av] = hv - p.hp
	var hp0: float = p.hp
	p.hurt(20.0, front, false, "plasma")
	var first: float = hp0 - p.hp
	for i in 8:
		p.hurt(20.0, front, false, "plasma")
	var hp9: float = p.hp
	p.hurt(20.0, front, false, "plasma")
	var worn: bool = hp9 - p.hp > first + 2.0
	out("RESULT shieldtest %s low %.0f up %.0f broke %s after %d plasma %.0f knock %s vest %.0f/%.0f worn %s" % [sid, low, up, broke, n, pl, knocked, vd["vesta"], vd["pancir"], worn])
	get_tree().quit()

## Editor animations in the game (0.52): a knife locked to the hand turns with it in a blow, a body
## movement changed in the editor replaces the model's own, a blow made in the eyes view moves the knife.
func _locktest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 9999.0
	p.inv["rh"] = {"id": "knife"}
	p.inv.erase("lh")
	p._update_held()
	m().hud.inventory_open = false
	await get_tree().create_timer(0.6).timeout
	var still := func():
		p._last_body_pos = p.global_position
		p._body_speed = 0.0
		p._animate_body(0.016)      # (his own body is animated only for the others; standing still)
	for i in 10:
		still.call()
	var sk: Skeleton3D = p._sk
	var hand_of := func() -> Transform3D: return sk.global_transform * sk.get_bone_global_pose(sk.find_bone("hand.R"))
	# where the knife is this frame (the bone attachment catches up only after the skeleton updates)
	var gun_of := func() -> Transform3D: return sk.global_transform * sk.get_bone_global_pose(sk.find_bone("spine")) * p.body_gun.transform
	var rel0 := Transform3D()
	var b0: Basis = gun_of.call().basis
	# a blow: the knife follows the hand (its place in the hand stays, the knife itself turns)
	p._melee("rh", Game.ITEMS["knife"])
	p.act = 2
	p._act_t = 0.0
	var worst := 0.0
	var turned := 0.0
	for i in 12:
		await get_tree().process_frame
		await get_tree().process_frame
		p.act = 2
		still.call()
		var rel: Transform3D = hand_of.call().affine_inverse() * gun_of.call()
		if i == 0:
			rel0 = p._lock_rel      # (taken into the hand as the blow starts)
		worst = maxf(worst, rel.origin.distance_to(rel0.origin))
		turned = maxf(turned, gun_of.call().basis.get_rotation_quaternion().angle_to(b0.get_rotation_quaternion()))
	p.act = 0
	# a body movement from the editor
	var clip := AnimClips.new_clip("tp", "test")
	AnimClips.set_key(clip, "spine", 0.0, [0.0, 0.0, 40.0])
	AnimClips.set_key(clip, "root@pos", 0.0, [0.0, 0.3, 0.0])
	clip["delka"] = 1.0
	clip["smycka"] = true
	still.call()
	var bid := "tp_body_" + String(p.body_anim.current_animation)
	var had := AnimClips.get_clip(bid).duplicate(true)      # (an installed one comes back afterwards)
	AnimClips.save_clip(bid, clip)
	p._bclip_name = ""
	await get_tree().create_timer(0.5).timeout
	for i in 20:      # (past the 0.2 s fade between movements, player._pose_fade)
		still.call()
	var si := sk.find_bone("spine")
	var rq: Quaternion = sk.get_bone_rest(si).basis.get_rotation_quaternion()
	var off: Vector3 = Basis(rq.inverse() * sk.get_bone_pose_rotation(si)).get_euler() * (180.0 / PI)
	var ri := sk.find_bone("root")
	var up: float = sk.get_bone_pose_position(ri).y - sk.get_bone_rest(ri).origin.y
	AnimClips.delete_clip(bid)
	if not had.is_empty():
		AnimClips.save_clip(bid, had)
	# a blow from the eyes-view editor
	var fc := AnimClips.new_clip("fp", "test")
	AnimClips.set_key(fc, "zbran", 0.0, [0, 0, 0, 0, 0, 0])
	AnimClips.set_key(fc, "zbran", 0.25, [0.0, 0.2, 0.0, 0.0, 0.0, 0.0])
	AnimClips.set_key(fc, "zbran", 0.5, [0, 0, 0, 0, 0, 0])
	fc["delka"] = 0.5
	var had_knife: Dictionary = AnimClips.get_clip("fp_strike_knife").duplicate(true)   # Ari's VR clip - put it back after
	AnimClips.save_clip("fp_strike_knife", fc)
	p.fire_cd = 0.0
	var y0: float = p.gun.position.y
	p._melee("rh", Game.ITEMS["knife"])
	var ymax := y0
	for i in 20:
		await get_tree().process_frame
		ymax = maxf(ymax, p.gun.position.y)
	AnimClips.delete_clip("fp_strike_knife")
	if not had_knife.is_empty():
		AnimClips.save_clip("fp_strike_knife", had_knife)
	out("RESULT locktest follows %s turned %s body %s root %s fp %s" % [worst < 0.02, turned > 0.3, absf(off.z - 40.0) < 2.0, absf(up - 0.3) < 0.02, ymax - y0 > 0.08])
	get_tree().quit()

## G throws the grenade on the belt (here a smoke one), not one from the pack.
func _beltthrow(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	for s in p.inv.keys():
		if String(s).begins_with("b") or String(s).begins_with("p"):
			p.inv.erase(s)
	p.inv["b1"] = {"id": "smoke_grenade"}
	p.inv["p0"] = {"id": "grenade"}
	p._throw_belt_grenade()
	var started: bool = p.busy > 0.0 and String(p.busy_text).begins_with("Házím")
	await get_tree().create_timer(1.5).timeout
	out("RESULT beltthrow started %s belt_used %s pack_kept %s" % [started, not p.inv.has("b1"), p.inv.has("p0")])
	get_tree().quit()

## The Mixamo movements in the game, seen from outside: walking each way, crouching, lying,
## crawling wounded, dying. Pictures user://mocap_<n>.png; checks that the body follows the clips.
func _mocapgame(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 9999.0
	for a in m().aliens():
		a.set_physics_process(false)
	p.body.visible = true
	p.set_physics_process(false)
	var cam := Camera3D.new()
	m().add_child(cam)
	if m().hud is CanvasItem:
		(m().hud as CanvasItem).visible = false
	elif m().hud.has_method("hide"):
		m().hud.hide()
	# out of the ship, on open ground
	var base: Vector3 = p.global_position + p.global_transform.basis * Vector3(0, 0, -9.0)
	var hit: Dictionary = p.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(base + Vector3.UP * 20.0, base + Vector3.DOWN * 20.0))
	if not hit.is_empty():
		base = hit["position"]
	cam.global_position = base + p.global_transform.basis * Vector3(1.6, 1.5, -3.4)
	cam.look_at(base + Vector3(0, 0.8, 0))
	cam.make_current()
	var shots := [["chuze", Vector3(0, 0, -2.6), {}], ["vzad", Vector3(0, 0, 2.6), {}], ["vlevo", Vector3(-2.6, 0, 0), {}],
		["podrep", Vector3(0, 0, -1.3), {"crouching": true}], ["plazeni", Vector3(0, 0, -0.7), {"prone": true}],
		["smrt", Vector3.ZERO, {"dead": true}], ["raneny", Vector3(0, 0, -0.5), {"downed": true}], ["smrt_z_kleku", Vector3.ZERO, {"dead": true}],
		["otoceni", Vector3.ZERO, {"turn": 2.0}], ["otoceni_podrep", Vector3.ZERO, {"crouching": true, "turn": -2.0}],
		["hod_vleze", Vector3.ZERO, {"prone": true, "act": 5}],
		["skok", Vector3.ZERO, {"act": 8}], ["splhani", Vector3.ZERO, {"act": 7}], ["panika", Vector3.ZERO, {"panic": "drop"}],
		["batoh", Vector3.ZERO, {"act": 3}], ["prebijeni_vleze", Vector3.ZERO, {"prone": true, "act": 1}],
		["mireni", Vector3.ZERO, {"aiming": true}], ["dvere", Vector3.ZERO, {"act": 6}], ["zasah", Vector3.ZERO, {"hit": true}]]
	var ok := 0
	for i in shots.size():
		var e: Array = shots[i]
		for k in ["crouching", "prone", "downed", "dead", "aiming"]:
			p.set(k, bool((e[2] as Dictionary).get(k, false)))
		p.act = int((e[2] as Dictionary).get("act", 0))
		p.panic = String((e[2] as Dictionary).get("panic", ""))
		if (e[2] as Dictionary).get("hit", false):
			p._hit_id = "tp_hit_1_vse"
			p._hit_t = 0.0
		p.held = "rifle"
		p.global_position = base
		p._last_body_pos = base
		var vel: Vector3 = p.global_transform.basis * (e[1] as Vector3)
		var turn := float((e[2] as Dictionary).get("turn", 0.0))
		if not (e[2] as Dictionary).get("dead", false):
			p._body_want = ""
		for f in 75:
			p.global_position += vel / 60.0
			p.rotation.y += turn / 60.0
			p._animate_body(1.0 / 60.0)
			p.global_position -= vel / 60.0      # (on the spot, the camera stays on him)
			p._last_body_pos = p.global_position
		cam.make_current()
		for f in 3:
			await get_tree().process_frame
			p.global_position += vel / 60.0
			p.rotation.y += turn / 60.0
			p._animate_body(1.0 / 60.0)
			p.global_position -= vel / 60.0
			p._last_body_pos = p.global_position
		if DisplayServer.get_name() != "headless":
			get_viewport().get_texture().get_image().save_png("user://mocap_%d_%s.png" % [i, e[0]])
		print("[MOCAP] %s: body %s at %.2f s, hit %s" % [e[0], p._bclip_id, p._bclip_t, p._hit_id])
		if p._bclip_id.begins_with("tp_body_") or (e[2] as Dictionary).has("act") or (e[2] as Dictionary).has("hit"):
			ok += 1
	out("RESULT mocapgame %d of %d use the movements" % [ok, shots.size()])
	get_tree().quit()

## A firefight to measure them: a squad against a merc who cannot die, standing at a house corner.
## How much damage reaches him in 45 s, and what they did (from the [TAC] lines).
func _aitest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	var race := Game.cmd_arg("race", "jestetan")
	for a in m().aliens():
		a.queue_free()
	await get_tree().create_timer(0.3).timeout
	p.hp = 99999.0
	var ss: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	# an open spot for him: one that sees far in most directions
	var bestp: Vector3 = p.global_position
	var bestn := -1
	for wp in m().map.get("waypoints", []):
		var c: Vector3 = wp
		var n := 0
		for k in 8:
			var a := k * TAU / 8.0
			var q0 := PhysicsRayQueryParameters3D.create(c + Vector3(0, 1.4, 0), c + Vector3(sin(a) * 25.0, 1.4, cos(a) * 25.0), Game.WORLD)
			if ss.intersect_ray(q0).is_empty():
				n += 1
		if n > bestn:
			bestn = n
			bestp = c
	p.global_position = bestp + Vector3(0, 0.1, 0)
	await get_tree().create_timer(0.3).timeout
	var at: Vector3 = p.global_position
	var placed := 0
	for k in 200:
		if placed >= int(Game.cmd_arg("n", "4")):
			break
		var a := randf() * TAU
		var pt: Vector3 = m().free_spot(at + Vector3(sin(a), 0, cos(a)) * randf_range(18.0, 30.0) + Vector3(0, 0.3, 0))
		var q := PhysicsRayQueryParameters3D.create(pt + Vector3(0, 1.6, 0), at + Vector3(0, 1.4, 0), Game.WORLD)
		var fq := PhysicsRayQueryParameters3D.create(pt + Vector3(0, 1.0, 0), pt + Vector3(0, -1.0, 0), Game.WORLD)
		var fh := ss.intersect_ray(fq)
		if fh.is_empty() or absf(fh.position.y - at.y) > 0.6:
			continue          # (off the map, or into a cellar)
		if ss.intersect_ray(q).is_empty() or k > 150:
			m().spawn_alien(race, pt)
			placed += 1
	await get_tree().create_timer(0.5).timeout
	for a in m().aliens():
		a.target = p
		a.last_seen = p.global_position
		a._enter_combat(p)
		out("  %s gun %s nades %s mines %d traps %d hp %.0f at %s me %s" % [a.race, a.gun, a.has_nades, a.mines_left, a.traps_left, a.hp, a.global_position, p.global_position])
	var hp0: float = p.hp
	for i in 90:
		await get_tree().create_timer(0.5).timeout
		if i % 6 == 0:
			var line := ""
			for a in m().aliens():
				line += "%s:%s/%s d%.0f los%s vis%s react%.1f arr%s | " % [a.name, a.state, a.phase, a.global_position.distance_to(p.global_position), int(a._los(p.global_position + Vector3(0, 1.4, 0))), int(a.visible_to(p)), a.react, int(a._arrived())]
			out(line)
	var shots := 0
	for a in m().aliens():
		shots += a.shots_fired
		out("  %s state %s phase %s shots %d dist %.0f los %s" % [a.name, a.state, a.phase, a.shots_fired, a.global_position.distance_to(p.global_position), a._los(p.global_position + Vector3(0, 1.4, 0))])
	out("RESULT aitest %s late %s dmg %.0f shots %d" % [race, Game.cmd_arg("late", "0"), hp0 - p.hp, shots])
	get_tree().quit()

## X-WEP-007: one PL-MAG-01 for every plasma gun - each takes what it takes; the plasma grenade burns one.
func _plasmatest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started() or m().aliens().size() < 1:
		return
	step = 1
	p.hp = 9999.0
	m().hud.inventory_open = false
	for sl in ["b0", "b1", "b2", "b3"]:
		p.inv[sl] = {"id": "plasma_cell"}
	p.inv["rh"] = {"id": "plasma_pistol", "loaded": 0}
	p._update_held()
	var pr: Dictionary = Game.ITEMS["plasma_pistol"]
	p._reload(p.inv["rh"], pr)
	await get_tree().create_timer(float(pr["reload"]) + 0.6).timeout
	var pistol := int(p.inv["rh"]["loaded"])
	# PP-01: ten quick shots heat the chamber; a swap right after the last one waits for the interlock
	for i in pistol:
		p._shoot("rh", p.inv["rh"], pr)
	var hot: bool = p._mg_hot
	p._reload(p.inv["rh"], pr)
	await get_tree().create_timer(float(pr["reload"]) + 0.15).timeout
	var early := int(p.inv["rh"]["loaded"])
	await get_tree().create_timer(0.8).timeout
	var interlock := early == 0 and int(p.inv["rh"]["loaded"]) == pistol
	p.inv["rh"] = {"id": "plasma_cannon", "loaded": 0}
	p._update_held()
	p._reload(p.inv["rh"], Game.ITEMS["plasma_cannon"])
	await get_tree().create_timer(float(Game.ITEMS["plasma_cannon"]["reload"]) + 0.8).timeout
	var cannon := int(p.inv["rh"]["loaded"])
	# PM-01: a short burst stops after 5 pulses, the selector goes on to 10
	p.inv["rh"] = {"id": "plasma_minigun", "loaded": 20}
	p._update_held()
	var mg: Dictionary = Game.ITEMS["plasma_minigun"]
	p._burst_n = 0
	p._mg_hot = false      # (the pistol's twenty shots above heated the chamber)
	p.mg_heat = 0.0
	p.spin = 1.0
	Input.action_press("fire")
	await get_tree().create_timer(1.6).timeout       # held long enough for 20 pulses - the short burst stops at 5
	Input.action_release("fire")
	await get_tree().create_timer(0.3).timeout       # the rotor runs down a little: the next pull still fires
	Input.action_press("fire")
	await get_tree().create_timer(2.0).timeout
	Input.action_release("fire")
	await get_tree().create_timer(0.2).timeout
	var short_ok: bool = int(p.inv["rh"]["loaded"]) == 10 and p.burst_name(p.inv["rh"]).begins_with("Krátká")
	if not short_ok:
		out("PM-01 loaded %d" % int(p.inv["rh"]["loaded"]))
	p.inv["rh"]["burst"] = 1
	short_ok = short_ok and p.burst_name(p.inv["rh"]).begins_with("Prodloužená")
	p._mg_hot = false
	p.mg_heat = 0.0
	p.inv["rh"] = {"id": "plasma_rifle", "loaded": 0}
	p._update_held()
	p._reload(p.inv["rh"], Game.ITEMS["plasma_rifle"])
	await get_tree().create_timer(float(Game.ITEMS["plasma_rifle"]["reload"]) + 0.8).timeout
	var rifle := int(p.inv["rh"]["loaded"])
	var a: Node = m().aliens().filter(func(x): return not x.dead)[0]
	a.set_physics_process(false)
	a.hp = 2000.0
	var h0: float = a.hp
	# a second one, weak, right next to it: the ball kills it and leaves nothing for the lab
	var rest: Array = m().aliens().filter(func(x): return not x.dead and x != a and not x.R.has("hover"))
	if rest.is_empty():
		rest = m().aliens().filter(func(x): return not x.dead and x != a)
	var b: Node = rest[0] if rest.size() > 0 else null
	if b:
		b.set_physics_process(false)
		b.global_position = a.global_position + Vector3(1.6, 0, 0)
		b.hp = 5.0
	p._spawn_throwable("plasma_grenade", a.global_position + Vector3(1.0, 0.5, 0), Vector3.ZERO, p.name)
	await get_tree().create_timer(3.2).timeout
	var seared: bool = b != null and b.dead and b.seared
	if not seared:
		out("seared? b %s dead %s hp %s pos %s a %s" % [b.race if b else "-", b.dead if b else "-", b.hp if b else "-", b.global_position if b else "-", a.global_position])
	out("RESULT plasmatest pistol %d hot %s interlock %s cannon %d minigun %s rifle %d grenade %s seared %s mags_left %d" % [pistol, hot, interlock, cannon, short_ok, rifle, a.hp < h0 - 60.0, seared, ["b0", "b1", "b2", "b3"].filter(func(sl): return p.inv.has(sl)).size()])
	get_tree().quit()

## PP-01: the green pulse in flight (screenshot only).
func _ppshot(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 9999.0
	m().hud.inventory_open = false
	for a in m().aliens():
		a.queue_free()
	await get_tree().create_timer(2.0).timeout
	_skip_brief()
	p.global_position = m().free_spot(m().map["evac"] + Vector3(6, 0.3, -6))
	var away: Vector3 = (p.global_position - m().map["ufo"]) * Vector3(1, 0, 1)
	_aim_at(p, p.global_position + away.normalized() * 60.0 + Vector3(0, 14.0, 0))
	p.inv["rh"] = {"id": "plasma_pistol", "loaded": 10}
	p.inv.erase("lh")
	p._update_held()
	await get_tree().create_timer(1.4).timeout
	var shots := DisplayServer.get_name() != "headless"
	if shots:
		get_viewport().get_texture().get_image().save_png("user://pp_a.png")
	p._shoot("rh", p.inv["rh"], Game.ITEMS["plasma_pistol"])
	for i in 3:
		await get_tree().create_timer(0.05).timeout
		if shots:
			get_viewport().get_texture().get_image().save_png("user://pp_%d.png" % i)
	out("RESULT ppshot ok")
	get_tree().quit()

## LC-01: one huge shot, hot shards hurt what stands next to the target, then a long charge (with the hum).
func _lcshot(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started() or m().aliens().size() < 2:
		return
	step = 1
	p.hp = 9999.0
	m().hud.inventory_open = false
	var al: Array = m().aliens().filter(func(a): return not a.dead)
	var a0: Node = al[0]
	var a1: Node = al[1]
	for a in al:
		a.set_physics_process(false)
	var spot: Vector3 = p.global_position - p.global_transform.basis.z * 7.0
	a0.global_position = spot
	a1.global_position = spot + p.global_transform.basis.x * 1.2
	a0.hp = 2000.0
	a1.hp = 2000.0
	await get_tree().create_timer(0.3).timeout
	_aim_at(p, a0.global_position + Vector3(0, 1.0, 0))
	p.inv["rh"] = {"id": "laser_cannon", "loaded": 1}
	p._update_held()
	await get_tree().create_timer(2.0).timeout
	var h0: float = a0.hp
	var h1: float = a1.hp
	p._shoot("rh", p.inv["rh"], Game.ITEMS["laser_cannon"])
	await get_tree().create_timer(0.03).timeout
	if DisplayServer.get_name() != "headless":
		get_viewport().get_texture().get_image().save_png("user://lc_0.png")
	await get_tree().create_timer(0.7).timeout
	if DisplayServer.get_name() != "headless":
		get_viewport().get_texture().get_image().save_png("user://lc_1.png")
	print("[LC] shot done hp %.0f %.0f" % [a0.hp, a1.hp])
	var hit: bool = a0.hp < h0 - 100.0
	var shards: bool = a1.hp < h1 and a1.hp > h1 - 100.0
	var humming: bool = p._lc_hum != null and p._lc_hum.playing
	await get_tree().create_timer(1.0 / float(Game.ITEMS["laser_cannon"]["recharge"])).timeout
	var ready: bool = int(p.inv["rh"]["loaded"]) == 1 and not p._lc_hum.playing
	out("RESULT lcshot hit %s shards %s hum %s ready %s" % [hit, shards, humming, ready])
	get_tree().quit()

const EDGE_WAIT := 5.6
## Laser (X-WEP-001): after a shot the cell charges and the gun will not fire until it is ready;
## the laser minigun fires a reserve of pulses and, shot dry, charges all the way.
func _lasertest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.inv["rh"] = {"id": "laser_rifle", "loaded": 1}
	p._update_held()
	var r: Dictionary = Game.ITEMS["laser_rifle"]
	p._shoot("rh", p.inv["rh"], r)
	var drained: bool = p.inv["rh"].get("drained", false)
	await get_tree().create_timer(0.25).timeout
	var waiting: bool = int(p.inv["rh"]["loaded"]) == 0
	await get_tree().create_timer(1.0 / float(r["recharge"]) + 0.3).timeout
	var ready: bool = int(p.inv["rh"]["loaded"]) == 1 and not p.inv["rh"].get("drained", false)
	# (0.72.3 Ari) B switches LR-01 to a burst: one pull = 5 pulses, the cell empty after the last
	Input.action_press("firemode")
	await get_tree().process_frame
	await get_tree().process_frame
	Input.action_release("firemode")
	var sel: bool = p.inv["rh"].get("pulse", false)
	var heat0: float = p.mg_heat
	p.pulses_fired = 0
	Input.action_press("fire")
	await get_tree().create_timer(0.7).timeout
	Input.action_release("fire")
	var n_p: int = p.pulses_fired
	var burst: bool = sel and n_p == int(r["pulses"]) and int(p.inv["rh"]["loaded"]) == 0 and p.inv["rh"].get("drained", false) and p.mg_heat > heat0
	out("[LASER] burst sel %s pulses %d loaded %d" % [sel, n_p, int(p.inv["rh"]["loaded"])])
	var mr: Dictionary = Game.ITEMS["laser_minigun"]
	p.inv["rh"] = {"id": "laser_minigun", "loaded": Game.mag_size("laser_minigun")}
	p._update_held()
	for i in Game.mag_size("laser_minigun"):
		p._shoot("rh", p.inv["rh"], mr)
	var mg_dry: bool = p.inv["rh"].get("drained", false)
	await get_tree().create_timer(float(Game.mag_size("laser_minigun")) / float(mr["recharge"]) + 1.5).timeout
	var mg_full: bool = int(p.inv["rh"]["loaded"]) >= Game.mag_size("laser_minigun") and not p.inv["rh"].get("drained", false)
	# charged full, the rotor stopped: a pull spins it up and then it fires (the pull is not lost in the spin-up)
	p.spin = 0.0
	p._mg_hot = false
	p.mg_heat = 0.0
	Input.action_press("fire")
	await get_tree().create_timer(1.2).timeout
	Input.action_release("fire")
	mg_full = mg_full and int(p.inv["rh"]["loaded"]) < Game.mag_size("laser_minigun")
	if int(p.inv["rh"]["loaded"]) >= Game.mag_size("laser_minigun"):
		out("LM-01 did not fire after spin-up")
	# EN-01: three hot strikes, then a plain knife; charged again it waits switched off until R
	p.inv["rh"] = {"id": "energo_nuz"}
	p._update_held()
	var hits := []
	for i in 4:
		hits.append(p._edge_strike(38.0, 66.0))
	await get_tree().create_timer(EDGE_WAIT).timeout
	var kn: Dictionary = p.inv["rh"]
	var off: bool = kn.get("edge_off", false) and p._edge_strike(38.0, 66.0) == 38.0
	p._edge_switch(kn)
	var edge: bool = hits == [66.0, 66.0, 66.0, 38.0] and off and p._edge_strike(38.0, 66.0) == 66.0
	# (0.72.3 Ari: "pušky mají vystřílet celý zásobník") PR-01: held trigger empties the PL-MAG
	# without overheating, single shots on B
	p.inv["rh"] = {"id": "plasma_rifle", "loaded": Game.mag_size("plasma_rifle")}
	p._update_held()
	p.semi = false
	p._mg_hot = false
	p.mg_heat = 0.0
	p.fire_cd = 0.0
	Input.action_press("fire")
	await get_tree().create_timer(0.3 + Game.mag_size("plasma_rifle") * 0.23).timeout
	Input.action_release("fire")
	var pr_left := int(p.inv["rh"]["loaded"])
	var pr_hot: bool = p._mg_hot
	p.inv["rh"]["loaded"] = Game.mag_size("plasma_rifle")
	p.semi = true
	p.mg_heat = 0.0
	Input.action_press("fire")
	await get_tree().create_timer(0.8).timeout
	Input.action_release("fire")
	var pr_semi: int = Game.mag_size("plasma_rifle") - int(p.inv["rh"]["loaded"])
	p.semi = false
	out("[LASER] PR-01 auto left %d hot %s, semi shots %d" % [pr_left, pr_hot, pr_semi])
	var pr_auto: bool = pr_left == 0 and not pr_hot and pr_semi == 1
	out("RESULT lasertest drained %s waiting %s ready %s burst %s pr_auto %s mg_dry %s mg_full %s edge %s" % [drained, waiting, ready, burst, pr_auto, mg_dry, mg_full, edge])
	get_tree().quit()

## (0.72, Ari) reinforcements at most twice per mission: beacons, the late ship and a Bijec officer
## all pushed to call over and over; only REINF_MAX lots may land.
## (2026-11-26 Ari: the Kondor landed ramp-first at the UFO, its crew shot down the ramp) where the
## transport stands against the UFO, how near the closest alien starts, and that the first moments
## by the ship are quiet. --autotest=lzcheck --mtype=crash --biome=farm --seed=N [--oldlz=1]
func _lzcheck(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	var ev: Vector3 = m().map["evac"]
	var uf: Vector3 = m().map["ufo"]
	var side := absf(ev.x - uf.x)
	var near := 999.0
	for a in m().aliens():
		near = minf(near, a.global_position.distance_to(ev))
	var safe_ok: bool = m().landing_safe(p)
	out("RESULT lzcheck side %.0f ahead %s near %.0f safe %s" % [side, side < 18.0, near, safe_ok])
	get_tree().quit()

## (2026-11-26 Ari) reinforcements come by ship: it flies in, a beam to the ground, they appear at its
## foot only once it reached the ground (they count as alive already), the ship flies off.
## --autotest=dropshot --mtype=crash --biome=farm --day=1 (xvfb: snapshots drop_0..3.png)
func _dropshot(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 9999.0
	await get_tree().create_timer(1.0).timeout
	var cam: Camera3D = get_viewport().get_camera_3d()
	var fwd: Vector3 = -p.global_transform.basis.z
	fwd.y = 0
	fwd = fwd.normalized() if fwd.length() > 0.1 else Vector3.FORWARD
	var at: Vector3 = m().free_spot(p.global_position + fwd * 26.0)
	var n0: int = m().aliens().filter(func(a): return not a.dead).size()
	var alive0: int = m().alive_aliens()
	var rr := RandomNumberGenerator.new()
	rr.seed = 7
	m().reinf_drop(at, ["grey", "grey"], rr)
	var pend: int = m()._drops_pending
	var shots := [[1.5, 0], [m().DROP_IN + 0.6, 1], [m().DROP_IN + m().DROP_BEAM + 0.4, 2], [m().DROP_IN + m().DROP_BEAM + m().DROP_HOLD + 2.0, 3]]
	var t0 := 0.0
	var early := -1
	for sh in shots:
		await get_tree().create_timer(float(sh[0]) - t0).timeout
		t0 = float(sh[0])
		if int(sh[1]) == 1:
			early = m().aliens().filter(func(a): return not a.dead).size() - n0
		if cam and DisplayServer.get_name() != "headless":
			cam.look_at(at + Vector3(0, 12.0, 0))
			await get_tree().process_frame
			_snap("drop_%d" % int(sh[1]))
	var landed: int = m().aliens().filter(func(a): return not a.dead).size() - n0
	await get_tree().create_timer(m().DROP_OUT + 0.5).timeout
	var gone: bool = m().get_node_or_null("ReinfDrop") == null
	out("RESULT dropshot fx %d pending %d alive_counts %s early %d landed %d gone %s" % [m().drops_seen, pend, m().alive_aliens() >= alive0 + 2 or landed == 2, early, landed, gone])
	get_tree().quit()

func _reinfcap(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 9999.0
	await get_tree().create_timer(1.0).timeout
	var n0: int = m().aliens().size()
	for i in 40:
		m()._reinf_t = 0.0
		m()._late_reinf_t = 100000.0
		await get_tree().process_frame
	var mid: int = m().aliens().size() + m()._drops_pending
	# (2026-11-22) a beacon call brings exactly its number of the crew's rank and file, no officer;
	# on easy the sabotage starts with a small party and the beacons call once
	var called: Array = m().beacon_called
	out("RESULT sabcrew start %d bcalls %d called %s officer_in_call %d" % [n0, m()._beacon_calls, called, called.filter(func(r): return String(r).ends_with("_velitel")).size()])
	# a Bijec officer who would call now: nothing may come any more
	m().spawn_alien("bijec_velitel", m().free_spot(p.global_position + Vector3(40, 0.3, 40)))
	await get_tree().create_timer(0.3).timeout
	var offs: Array = m().aliens().filter(func(a): return a.race == "bijec_velitel" and not a.dead)
	var off: Node = offs[-1] if not offs.is_empty() else null
	var before_off: int = m().aliens().size() + m()._drops_pending
	if off:
		off.state = off.S.COMBAT
		off._reinf_t = 999.0
		off._reinf_tick(0.1)
	await get_tree().create_timer(0.5).timeout
	var off_added: int = m().aliens().size() + m()._drops_pending - before_off
	out("RESULT reinfcap calls %d max %d added %d officer %d waves %d" % [m().reinf_count, m().REINF_MAX, mid - n0, off_added, m()._reinf_waves])
	get_tree().quit()

## The late war: a night pack, the nemesis, an officer's killer remembered, reinforcements; the campaign side.
func _latetest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started() or m().aliens().size() < 3:
		return
	step = 1
	p.hp = 9999.0
	m()._nem_done = true
	await get_tree().create_timer(1.0).timeout
	var S = m().aliens()[0].S
	# 1) a night pack: bring them within reach and let the timer run out
	for a in m().aliens():
		a.global_position = m().free_spot(p.global_position + Vector3(randf_range(-30, 30), 0.3, randf_range(25, 45)))
		a.state = S.LURK
	m()._pack_t = 0.0
	await get_tree().process_frame
	await get_tree().process_frame
	var stalkers: int = m().aliens().filter(func(a): return a.state == S.STALK).size()
	# 2) the nemesis
	Net.mission_params["nemesis"] = [p.display_name]
	m()._nemesis_start()
	var hunters: int = m().aliens().filter(func(a): return a.nemesis == p).size()
	# 3) an officer's killer
	var off: String = String(m().GROUPS.get(m().crew_group, m().GROUPS["sedaci"])["officer"])
	m().spawn_alien(off, m().free_spot(p.global_position + Vector3(0, 0.3, 6)))
	await get_tree().create_timer(0.6).timeout
	var o = m().aliens().filter(func(a): return a.race == off and not a.dead)
	if not o.is_empty():
		o[0].damage(99999.0, p.global_position, p)
	await get_tree().create_timer(0.3).timeout
	var marked: bool = p.display_name in m().officer_killers
	# 4) reinforcements: pretend they took far too long
	var before: int = m().aliens().filter(func(a): return not a.dead).size()
	m()._late_reinf_t = 100000.0
	for i in 5:
		await get_tree().process_frame
	await get_tree().create_timer(1.0).timeout
	var after: int = m().aliens().filter(func(a): return not a.dead).size() + m()._drops_pending   # (2026-11-26: still coming down the beam)
	# 5) the campaign side
	var d0 = Campaign.data.duplicate(true)
	Campaign.data["day"] = 105.0
	Campaign.data["nemesis"] = {}
	Campaign.data["log"] = []
	var ws: float = Campaign.war_stage()
	Campaign.mark_nemesis(["Testovic"])
	var left := []
	for i in 3:
		Campaign._nemesis_tick()
		left.append(Campaign.data["nemesis"].size())
	Campaign.data = d0
	out("RESULT latetest pack %d nemesis %d marked %s waves %d added %d war %.2f nem %s" % [stalkers, hunters, marked, m()._reinf_waves, after - before, ws, left])
	get_tree().quit()

## Kolos: up a wall onto a roof, then down again.
func _koltest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	var ks: Array = m().aliens().filter(func(a): return a.race == "kolos")
	if ks.is_empty():
		if not has_meta("kol_spawned"):
			set_meta("kol_spawned", true)
			m().spawn_alien("kolos", m().free_spot(p.global_position + Vector3(0, 0.3, 8)))
		return
	step = 1
	p.hp = 9999.0
	for a in m().aliens():
		if not a in ks:
			a.queue_free()
	var k: Node = ks[0]
	await get_tree().create_timer(0.5).timeout
	var ok := false
	var tries := 0
	# walk it round the houses until one has a wall it can go up
	for r in m().map.get("roofs", []):
		var rp: Vector3 = r
		if rp.y < -50.0:
			rp.y = 5.0
		if rp.y > 14.0:
			continue
		tries += 1
		k.global_position = m().free_spot(Vector3(rp.x + 10.0, 0.3, rp.z))
		await get_tree().create_timer(0.2).timeout
		if k._climb_up(Vector3(rp.x + 14.0, 0.0, rp.z)):
			ok = true
			break
		if tries > 12:
			break
	var top := 0.0
	for i in 60:
		await get_tree().create_timer(0.25).timeout
		top = maxf(top, k.global_position.y)
		if Game.cmd_arg("shot", "") != "" and i == 7:
			# a picture of it on the wall
			p.global_position = Vector3(k.global_position.x, 0.2, k.global_position.z) + (k._wall_base - k._wall_top).normalized() * 0.0 + Vector3(k._wall_base.x - k._wall_top.x, 0, k._wall_base.z - k._wall_top.z).normalized() * 10.0 + Vector3(4, 0, 0)
			_aim_at(p, k.global_position + Vector3(0, 1.0, 0))
			await get_tree().create_timer(0.3).timeout
			_snap("52_kolos_climb")
		if not k.flying:
			break
	if Game.cmd_arg("shot", "") != "":
		_aim_at(p, k.global_position + Vector3(0, 1.0, 0))
		await get_tree().create_timer(0.3).timeout
		_snap("53_kolos_roof")
	var perched: bool = k.airborne and k.global_position.y > 2.0
	k._climb_down()
	for i in 60:
		await get_tree().create_timer(0.25).timeout
		if not k.flying:
			break
	out("RESULT koltest found %s up %s top %.1f down %s" % [ok, perched, top, k.global_position.y < 1.0 and not k.airborne])
	get_tree().quit()

## Mysloděj: shot, it is gone - somewhere else, out of the shooter's sight.
func _mystest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	var ms: Array = m().aliens().filter(func(a): return a.race == "myslodej")
	if ms.is_empty():
		if not has_meta("mys_spawned"):
			set_meta("mys_spawned", true)
			m().spawn_alien("myslodej", p.global_position + Vector3(0, 0.3, 10))
		return
	step = 1
	await get_tree().create_timer(0.5).timeout
	var a: Node = ms[0]
	var at0: Vector3 = a.global_position
	a.damage(20.0, p.global_position, p)
	var moved: float = a.global_position.distance_to(at0)
	var at1: Vector3 = a.global_position
	a.damage(20.0, p.global_position, p)      # (too soon: it stays)
	out("RESULT mystest moved %s again %s alive %s" % [moved > 8.0, a.global_position.distance_to(at1) > 1.0, not a.dead])
	get_tree().quit()

## Ohnivec: it finds you through the ground, glows up and lets go a beam of heat.
func _ohntest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	var os_: Array = m().aliens().filter(func(a): return a.race == "ohnivec")
	if os_.is_empty():
		if not has_meta("ohn_spawned"):
			set_meta("ohn_spawned", true)
			m().spawn_alien("ohnivec", p.global_position + Vector3(0, 0.3, 6))
		return
	step = 1
	for a in m().aliens():
		if not a in os_:
			a.queue_free()
	var o: Node = os_[0]
	o.global_position = p.global_position + Vector3(0, 0.2, 6)
	p.crouching = true
	var hp0: float = p.hp
	o.target = p
	o._enter_combat(null)
	o._heat_cd = 0.0
	var knew := false
	var charged := false
	for i in 40:
		await get_tree().create_timer(0.2).timeout
		knew = knew or o._knows(p)
		charged = charged or o._charge > 0.0
		if p.hp < hp0 - 20.0:
			break
	out("RESULT ohntest knows %s charged %s hurt %s" % [knew, charged, p.hp < hp0 - 20.0])
	get_tree().quit()

## Nádor: bullets only knock it down (and then do nothing); a blast tears it apart for good.
func _nadtest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	var ns: Array = m().aliens().filter(func(a): return a.race == "nador")
	if ns.size() < 2:
		if not has_meta("nad_spawned"):
			set_meta("nad_spawned", true)
			for i in 2 - ns.size():
				m().spawn_alien("nador", p.global_position + Vector3(i * 6.0, 0.3, 16))
		return
	step = 1
	await get_tree().create_timer(0.5).timeout
	var a: Node = ns[0]
	var b: Node = ns[1]
	a.damage(999.0, a.global_position + Vector3(0, 0, 2), null)        # bullets: down, not dead
	var husk1: bool = a.husk and not a.dead
	for i in 5:
		a.damage(999.0, a.global_position + Vector3(0, 0, 2), null)    # still bullets: nothing
	var still: bool = a.husk and not a.dead
	m().hit_kind = "explosion"
	a.damage(60.0, a.global_position, null)                            # a grenade finishes it
	b.damage(999.0, b.global_position, null)                           # and one caught standing is torn apart at once
	m().hit_kind = ""
	out("RESULT nadtest husk %s still %s blast %s direct %s" % [husk1, still, a.dead, b.dead and not b.husk])
	get_tree().quit()

## Bijec officer: left alone in a fight it calls reinforcements; a shot into the forearm module stops that.
func _bvtest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	var vs: Array = m().aliens().filter(func(a): return a.race == "bijec_velitel")
	if vs.size() < 2:
		if not has_meta("bv_spawned"):
			set_meta("bv_spawned", true)
			for i in 2 - vs.size():
				m().spawn_alien("bijec_velitel", p.global_position + Vector3(i * 4.0, 0.3, 14))
		return
	step = 1
	p.hp = 9999.0
	await get_tree().create_timer(0.5).timeout
	var a: Node = vs[0]
	var b: Node = vs[1]
	# the module, where the weak spot is
	var sk: Skeleton3D = b._rig
	var bi := sk.find_bone("forearm.L")
	var bp: Vector3 = (sk.global_transform * sk.get_bone_global_pose(bi)).origin
	var tip: Vector3 = (sk.global_transform * sk.get_bone_global_pose(sk.find_bone("hand.L"))).origin
	var spot: Vector3 = bp.lerp(tip, 0.45)
	var weak: bool = b.weak_spot(spot)
	var not_weak: bool = not b.weak_spot(b.global_position + Vector3(0, 1.0, 0))
	b.module_hit()
	var n0: int = m().aliens().size()
	a.state = a.S.COMBAT
	b.state = b.S.COMBAT
	a._reinf_t = 999.0
	b._reinf_t = 999.0
	a._reinf_tick(0.1)
	b._reinf_tick(0.1)
	await get_tree().create_timer(1.0).timeout
	out("RESULT bvtest weak %s body %s module %s reinf %d" % [weak, not_weak, b.module_ok, m().aliens().size() + m()._drops_pending - n0])
	get_tree().quit()

## 0.57: RL-01's warheads - the armour-piercing one into a Bijec, the incendiary one into the ground.
func _rockettest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	if not has_meta("rk_spawned"):
		set_meta("rk_spawned", true)
		m().spawn_alien("bijec", p.global_position + Vector3(0, 0.3, 30))
		return
	var bs: Array = m().aliens().filter(func(a): return a.race == "bijec")
	if bs.is_empty():
		return
	step = 1
	p.hp = 9999.0
	var rule: Dictionary = Game.ITEMS["rocket_launcher"]
	p.global_position = m().free_spot(p.global_position + Vector3(0, 0.3, 16))
	await get_tree().physics_frame
	p.inv["rh"] = {"id": "rocket_launcher", "loaded": 0, "sel": "rocket_ap"}
	p.inv["b0"] = {"id": "rocket_ap"}
	p.inv["b1"] = {"id": "rocket_inc"}
	p._update_held()
	p._reload(p.inv["rh"], rule)
	await get_tree().create_timer(3.6).timeout
	var tube := str(p.inv["rh"].get("tube", []))
	var b: Node = bs[0]
	b.state = b.S.LURK
	# 0.72.6: the Kondor now lands away from the UFO, so the map in front of it differs - face a clear line
	for k in 16:
		var cq := PhysicsRayQueryParameters3D.create(p.cam.global_position, p.cam.global_position - p.cam.global_transform.basis.z * 9.0, Game.WORLD | Game.GLASS)
		cq.exclude = [p.get_rid()]
		if p.get_world_3d().direct_space_state.intersect_ray(cq).is_empty():
			break
		p.rotation.y += TAU / 16.0
		await get_tree().physics_frame
	var fwd: Vector3 = -p.cam.global_transform.basis.z
	fwd.y = 0
	b.global_position = p.cam.global_position + fwd.normalized() * 9.0 - Vector3(0, 1.3, 0)
	b.velocity = Vector3.ZERO
	await get_tree().physics_frame
	p.pitch = 0.0
	p.aiming = true
	var hp0: float = b.hp
	p._shoot("rh", p.inv["rh"], rule)
	await get_tree().create_timer(1.0).timeout
	var ap_dmg: float = hp0 - b.hp
	# the incendiary one: down at the feet, something must burn there
	var fires0: int = m().get_tree().get_nodes_in_group("fire").size()
	p.inv["rh"]["sel"] = "rocket_inc"
	p._reload(p.inv["rh"], rule)
	await get_tree().create_timer(3.6).timeout
	p.pitch = -1.2
	p._shoot("rh", p.inv["rh"], rule)
	await get_tree().create_timer(1.0).timeout
	out("RESULT rockettest tube %s ap %s inc %s" % [tube, ap_dmg > 150.0 or b.dead, str(p.inv["rh"].get("tube", "?"))])
	get_tree().quit()

## 0.57: the minigun heats up, locks, cools down; 300 rounds in the container.
## 0.57: Zásobovací loď - in a terror mission it makes good the losses, twice at most.
func _supplytest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started() or m().aliens().is_empty():
		return
	step = 1
	p.hp = 9999.0
	var before: int = m().aliens_total
	# 0.72.6: the supply ship now flies in and beams its crew down (mission.reinf_drop, ~7 s), so wait for it
	for round in 60:
		for a in m().aliens():
			if not a.dead and a.race != "pylon":
				a.damage(9999.0, a.global_position + Vector3.UP, null)
		await get_tree().create_timer(0.6).timeout
		if m()._supply_drops >= 2 and m().alive_aliens() == 0:
			break
	out("RESULT supplytest drops %d total %d->%d" % [m()._supply_drops, before, m().aliens_total])
	get_tree().quit()

## 0.57: MED-01 stands an infected soldier up but the seed stays; NVG-01 cycles off/passive/IR.
func _seedtest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.implant()
	p.hurt(p.hp + 5.0, p.global_position + Vector3(0, 0, 2))
	var bl: float = p.bleed_left
	p.revived("Test")
	var still: bool = p.infected and not p.downed
	p.stress = 0.0
	p.panic = ""
	await get_tree().create_timer(0.3 if DisplayServer.get_name() == "headless" else 6.0).timeout
	p.inv["p5"] = {"id": "nvg"}
	m().hud.inventory_open = false
	var states := []
	for i in 3:
		Input.action_press("nvg")
		await get_tree().physics_frame
		await get_tree().physics_frame
		Input.action_release("nvg")
		await get_tree().physics_frame
		states.append("%s/%s" % [m().nvg_on, p.ir_on])
		if DisplayServer.get_name() != "headless":
			await get_tree().create_timer(0.4).timeout
			_snap("seed_nvg_%d" % i)
	m().set_nvg(true, true)
	m().nvg_glare(p.cam.global_position - p.cam.global_transform.basis.z * 4.0, 18.0, 0.7)
	await get_tree().create_timer(0.5).timeout
	if DisplayServer.get_name() != "headless":
		_snap("seed_nvg_glare")
	out("RESULT seedtest bleed %s seed %s nvg %s" % [bl <= 22.0, still, " ".join(states)])
	get_tree().quit()

func _mgheat(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	var rule: Dictionary = Game.ITEMS["minigun"]
	p.inv["rh"] = {"id": "minigun", "loaded": 300}
	p._update_held()
	var n := 0
	while not p._mg_hot and n < 400:
		p._shoot("rh", p.inv["rh"], rule)
		n += 1
	var hot: bool = p._mg_hot
	await get_tree().create_timer(2.6).timeout
	out("RESULT mgheat shots %d hot %s cooled %s mag %d" % [n, hot, not p._mg_hot, Game.mag_size("minigun")])
	get_tree().quit()

## 0.57: HC-01 - one armour-piercing round, then the incendiary charge burns on.
func _kanontest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	if not has_meta("kn_spawned"):
		set_meta("kn_spawned", true)
		m().spawn_alien("bijec", p.global_position + Vector3(0, 0.3, 30))
		return
	var bs: Array = m().aliens().filter(func(a): return a.race == "bijec")
	if bs.is_empty():
		return
	step = 1
	p.hp = 9999.0
	var rule: Dictionary = Game.ITEMS["autocannon"]
	p.global_position = m().free_spot(p.global_position + Vector3(0, 0.3, 16))     # out of the Kondor
	await get_tree().physics_frame
	p.inv["rh"] = {"id": "autocannon", "loaded": 5}
	p._update_held()
	var b: Node = bs[0]
	b.state = b.S.LURK
	# 0.72.6: the Kondor now lands away from the UFO, so the map in front of it differs - face a clear line
	for k in 16:
		var cq := PhysicsRayQueryParameters3D.create(p.cam.global_position, p.cam.global_position - p.cam.global_transform.basis.z * 9.0, Game.WORLD | Game.GLASS)
		cq.exclude = [p.get_rid()]
		if p.get_world_3d().direct_space_state.intersect_ray(cq).is_empty():
			break
		p.rotation.y += TAU / 16.0
		await get_tree().physics_frame
	var fwd: Vector3 = -p.cam.global_transform.basis.z
	fwd.y = 0
	b.global_position = p.cam.global_position + fwd.normalized() * 6.0 - Vector3(0, 1.3, 0)
	b.velocity = Vector3.ZERO
	await get_tree().physics_frame
	await get_tree().physics_frame
	p.pitch = 0.0
	p.bracing = true
	var q := PhysicsRayQueryParameters3D.create(p.cam.global_position, p.cam.global_position - p.cam.global_transform.basis.z * 50.0, Game.WORLD | Game.GLASS | 4)
	q.exclude = [p.get_rid()]
	var hh: Dictionary = p.get_world_3d().direct_space_state.intersect_ray(q)
	print("kanon ray ", hh.get("collider"), " at ", hh.get("position"), " b ", b.global_position, " cam ", p.cam.global_position, " spread ", p.current_spread())
	var hp0: float = b.hp
	p._shoot("rh", p.inv["rh"], rule)
	await get_tree().create_timer(0.2).timeout
	var hit1: float = hp0 - b.hp
	await get_tree().create_timer(1.5).timeout
	print("kanon hit ", hit1, " total ", hp0 - b.hp)
	out("RESULT kanontest hit %s burn %s cycle %s mag %d" % [hit1 > 60.0, hp0 - b.hp > hit1 + 5.0, p.fire_cd > 0.0, Game.mag_size("autocannon")])
	get_tree().quit()

## 0.57: the shotgun's loads - slugs, less-lethal, shells - picked with L, loaded shell by shell.
func _sgtest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	if not has_meta("sg_spawned"):
		set_meta("sg_spawned", true)
		m().spawn_alien("bijec", p.global_position + Vector3(0, 0.3, 30))
		return
	var bs: Array = m().aliens().filter(func(a): return a.race == "bijec")
	if bs.is_empty():
		return
	step = 1
	p.hp = 9999.0
	var rule: Dictionary = Game.ITEMS["shotgun"]
	p.inv["rh"] = {"id": "shotgun", "loaded": 0, "sel": "slugs"}
	p.inv["b0"] = {"id": "shells"}
	p.inv["b1"] = {"id": "slugs"}
	p.inv["b2"] = {"id": "beanbag"}
	p._update_held()
	var wp: Dictionary = p.inv["rh"]
	p._reload(wp, rule)
	await get_tree().create_timer(6.0).timeout
	var full := "%d %s" % [int(wp["loaded"]), str(p._tube(wp).count("slugs"))]
	# two out, then two less-lethal in on top
	wp["loaded"] = 5
	wp["sel"] = "beanbag"
	p._reload(wp, rule)
	await get_tree().create_timer(2.5).timeout
	var tb: Array = p._tube(wp).duplicate()
	# fire at the Bijec: first the less-lethal, then a slug
	var b: Node = bs[0]
	b.state = b.S.LURK
	b._tele_cd = 9999.0
	var fwd: Vector3 = -p.cam.global_transform.basis.z
	fwd.y = 0
	b.global_position = p.cam.global_position + fwd.normalized() * 5.0 - Vector3(0, 1.3, 0)
	b.velocity = Vector3.ZERO
	await get_tree().physics_frame
	await get_tree().physics_frame
	p.pitch = 0.0
	p.aiming = true
	var hp0: float = b.hp
	p._shoot("rh", wp, rule)
	await get_tree().create_timer(0.3).timeout
	var after_bean := [hp0 - b.hp, b.stun_dmg]
	p._shoot("rh", wp, rule)
	p._shoot("rh", wp, rule)
	await get_tree().create_timer(0.3).timeout
	out("RESULT sgtest full %s tube %s bean dmg %.0f stun %s slug dmg %s loaded %d" % [full, ",".join(tb.slice(4)), after_bean[0], after_bean[1] > 0.0, hp0 - b.hp - after_bean[0] > 50.0, int(wp["loaded"])])
	get_tree().quit()

## 0.57: the autopsies' weak points, working without any research.
const WEAK_ZOO := ["grey", "diskoll", "kolos", "ohar", "jestetan", "lihnoun", "bijec", "myslodej"]
func _weaktest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	if not has_meta("wk_spawned"):
		set_meta("wk_spawned", true)
		for i in WEAK_ZOO.size():
			m().spawn_alien(WEAK_ZOO[i], p.global_position + Vector3(-21.0 + i * 6.0, 0.3, 30))
		return
	var got := {}
	for a in m().aliens():
		if a.race in WEAK_ZOO and not got.has(a.race):
			got[a.race] = a
	if got.size() < WEAK_ZOO.size():
		return
	step = 1
	p.hp = 9999.0
	await get_tree().create_timer(1.0).timeout
	var r := []
	# Šedivák: the neck
	var g: Node = got["grey"]
	var neck: float = g._bone_y("neck", 0.95)
	r.append("grey %s/%s" % [g.weak_spot(Vector3(g.global_position.x, neck + 0.04, g.global_position.z + 0.3)), not g.weak_spot(g.global_position + Vector3(0, 0.6, 0.3))])
	g.weak_hit(g.global_position)
	r.append("suit %s" % g.suit_down)
	# Diskoll: the mast
	var dk: Node = got["diskoll"]
	r.append("mast %s/%s" % [dk.weak_spot(dk.to_global(Vector3(0.27, 1.65, 0.13))), not dk.weak_spot(dk.to_global(Vector3(0, 1.4, -0.6)))])
	dk.weak_hit(dk.global_position)
	r.append("antenna %s" % (not dk.antenna_ok))
	# Kolos: legs and the sensor eye
	var k: Node = got["kolos"]
	var sp0: float = k.walk_spd
	r.append("kolos %s/%s/%s" % [k.weak_spot(k.to_global(Vector3(0.6, 0.5, 0))), k.weak_spot(k.to_global(Vector3(0, 2.0, -0.85))), not k.weak_spot(k.to_global(Vector3(0.8, 1.8, 0.3)))])
	for i in 4:
		k.weak_hit(k.to_global(Vector3(0.6, 0.5, 0)))
	for i in 2:
		k.weak_hit(k.to_global(Vector3(0, 2.0, -0.85)))
	r.append("legs %s %.1f eye %d" % [k.legs_hurt, k.walk_spd / sp0, k._sensor_hits])
	# Ohař: a blast deafens it, a long sprint winds it
	var o: Node = got["ohar"]
	m().blast_shock(o.global_position + Vector3(2, 0, 0), 10.0)
	var deaf: bool = o._deaf_t > 0.0
	o._deaf_t = 0.0
	for i in 14:
		o._tire(0.5, o.run_spd * 1.5)
	r.append("ohar deaf %s winded %s belly %s" % [deaf, o._winded_t > 0.0, o.weak_spot(o.to_global(Vector3(0, 0.25, 0.4)))])
	# Ještěřan: a flare in its face, fire and blasts
	var j: Node = got["jestetan"]
	var fl := Node3D.new()
	fl.add_to_group("flare")
	m().add_child(fl)
	fl.global_position = j.eye() + (-j.global_transform.basis.z) * 1.5
	j._blind_cd = 0.0
	j._light_t = 0.0
	j._light_tick(0.1)
	fl.queue_free()
	m().hit_kind = "fire"
	var jf: float = j.taken(10.0)
	m().hit_kind = ""
	var jb: float = j.taken(10.0)
	r.append("jest blind %s fire %.1f bullet %.1f" % [j._blind_t > 0.0, jf, jb])
	# Líhavec: from behind
	var l: Node = got["lihnoun"]
	r.append("lih back %s front %s" % [l.weak_spot(l.to_global(Vector3(0, 1.0, 0.3))), not l.weak_spot(l.to_global(Vector3(0, 1.0, -0.3)))])
	# Bijec: energy through the joints
	var b: Node = got["bijec"]
	m().hit_kind = "laser"
	var bl: float = b.taken(10.0)
	m().hit_kind = ""
	r.append("bijec laser %.2f bullet %.2f" % [bl, b.taken(10.0)])
	# Mysloděj: a hard hit lets the man go
	var my: Node = got["myslodej"]
	my._tele_cd = 9999.0
	p.panic = "flee"
	p.panic_t = 4.0
	my._psi_held[String(p.name)] = m().t + 5.0
	my.psi_cd = 0.0
	my.damage(40.0, my.global_position + Vector3(0, 1, 3), null)
	await get_tree().create_timer(0.5).timeout
	r.append("mys free %s cd %s" % [p.panic == "", my.psi_cd >= 8.0])
	# mines: a tripwire - the floating disc passes over, the Bijec's foot sets it off
	dk.set_physics_process(false)
	b.set_physics_process(false)
	for oa in m().aliens():
		if oa != dk and oa != b and not oa.dead:
			oa.global_position += Vector3(0, -300, 0)      # (the others away: one came to look at the bodies and stepped on the disc's mine)
			oa.set_physics_process(false)
	# (0.80) Claymore: the tripwire runs 1.6 m in front of the mine, under each of them
	m().add_mine(dk.global_position + Vector3(0, 0, 1.6), p.name, Vector3(0, 0, -1))
	m().add_mine(b.global_position + Vector3(0, 0, 1.6), p.name, Vector3(0, 0, -1))
	var n0: int = m().mines.size()
	await get_tree().create_timer(2.8).timeout
	r.append("mines %d->%d" % [n0, m().mines.size()])
	out("RESULT weaktest " + " | ".join(r))
	get_tree().quit()

## Bijec: no flinch from pain; hit hard, the armour fails and the bullets bite more.
## The test room (editor only): the mirror copies the player, the aliens stand in a row.
func _testroom(p: Node) -> void:
	if p == null or step > 0:
		return
	var tr: Node = m().get_node_or_null("TestRoom")
	if tr == null or not tr._ready_done or tr.aliens.is_empty():
		return
	step = 1
	var shots := DisplayServer.get_name() != "headless"
	await get_tree().create_timer(1.0).timeout
	if shots:
		get_viewport().get_texture().get_image().save_png("user://testroom_0.png")
	# --emotes=1: the emote wheel and each emote, from outside (O)
	if Game.cmd_arg("emotes", "") == "1":
		p.global_position = tr.base + Vector3(0, 0.3, 0.6)
		var ev3 := InputEventKey.new()
		ev3.keycode = KEY_O
		ev3.pressed = true
		tr._unhandled_input(ev3)
		await get_tree().create_timer(0.6).timeout
		var wh: Control = p._WHEEL.new(["Pozdrav", "Pohov", "Ano", "Ne", "Hlásím se", "Otázka", "Vysvětluje", "Vysílačka", "Pomoc!", "Pěst", "Úklona", "Protažení", "Jídlo", "Zima", "Únava", "Kliky", "Rozcvička", "Tanec", "Tanec 2", "Sednout"])
		m().hud.add_child(wh)
		wh.pick = 4
		wh._aim = Vector2(60, -40)
		wh.queue_redraw()
		await get_tree().process_frame
		await get_tree().process_frame
		if shots:
			get_viewport().get_texture().get_image().save_png("user://emote_wheel.png")
		wh.queue_free()
		var only := Game.cmd_arg("only", "")
		for e in range(1, p.EMOTES.size()):
			if only != "" and not String(p.EMOTES[e - 1][0]) in only.split(","):
				continue
			p.emote = 0
			await get_tree().create_timer(0.3).timeout
			p._start_emote(e)
			await get_tree().create_timer(float(Game.cmd_arg("at", "1.0"))).timeout
			if shots:
				get_viewport().get_texture().get_image().save_png("user://emote_%02d_%s.png" % [e, p.EMOTES[e - 1][0]])
			print("[EMOTE] %s emote %d clip %s" % [p.EMOTES[e - 1][0], p.emote, p.EMOTES[e - 1][2]])
		# drawing a weapon
		p.emote = 0
		out("RESULT testroom emotes")
		get_tree().quit()
		return
	# --guns=a,b,..: the mirror copy with each gun, close up (standing, then walking)
	if Game.cmd_arg("guns", "") != "":
		p.global_position = tr.base + Vector3(0, 0.3, 0.6)
		p.rotation.y = 0.0
		p.pitch = -0.12
		var side := Camera3D.new()
		side.fov = 40.0
		m().add_child(side)
		var snap := func(fname: String) -> void:
			for who in [tr.puppet, p]:
				if who.body_gun and who.body_gun.get_child_count() > 0:
					var gm: Node3D = who.body_gun.get_child(0)
					var hr: Vector3 = (who._sk.global_transform * who._sk.get_bone_global_pose(who._hand_r)).origin
					var hl: Vector3 = (who._sk.global_transform * who._sk.get_bone_global_pose(who._bone("hand.L"))).origin
					print("[ROLL] %s %s up·Y %.2f barrel(-Z)·toL %.2f clip %s" % [fname, who.name, gm.global_transform.basis.y.normalized().dot(Vector3.UP), -gm.global_transform.basis.z.normalized().dot((hl - hr).normalized()), who._bclip_id])
			if not shots:
				return
			var pp: Vector3 = tr.puppet.global_position
			side.global_position = pp + Vector3(-1.5, 1.35, 1.6)
			side.look_at(pp + Vector3(-0.1, 1.1, 0.2), Vector3.UP)
			side.current = true
			await get_tree().process_frame
			await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png("user://" + fname + ".png")
			p.cam.current = true
			await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png("user://" + fname + "_fp.png")
		for g: String in Game.cmd_arg("guns", "").split(","):
			tr._give(p, g)
			await get_tree().create_timer(1.2).timeout
			await snap.call("tr_gun_%s" % g)
			print("[GUN] %s held %s free_arms %s clip %s" % [g, tr.puppet.held, tr.puppet._body_arms_carry(), tr.puppet._bclip_id])
			if Game.cmd_arg("gunmove", "") == "1" and g != "":
				var it: Dictionary = p.inv["rh"]
				it["loaded"] = 0
				p._reload(it, Game.ITEMS[g])
				for k in 3:
					await get_tree().create_timer(0.55).timeout
					await snap.call("tr_gun_%s_r%d" % [g, k])
				await get_tree().create_timer(2.5).timeout
				for k in 30:
					p.velocity = Vector3(0, 0, -1.6)
					p.global_position += Vector3(0, 0, -0.02)
					await get_tree().physics_frame
				await snap.call("tr_gun_%s_w" % g)
				for k in 30:
					p.velocity = Vector3(0, 0, -4.8)
					p.global_position += Vector3(0, 0, -0.08)
					await get_tree().physics_frame
				await snap.call("tr_gun_%s_run" % g)
				p.sprinting = true
				for k in 20:
					p.velocity = Vector3(0, 0, 6.5)
					p.global_position += Vector3(0, 0, 0.11)
					await get_tree().physics_frame
				await snap.call("tr_gun_%s_sprint" % g)
				p.sprinting = false
				# your own body from outside (O), standing and walking
				if shots and Game.cmd_arg("outside", "") == "1":
					var ev2 := InputEventKey.new()
					ev2.keycode = KEY_O
					ev2.pressed = true
					tr._unhandled_input(ev2)
					await get_tree().create_timer(0.8).timeout
					get_viewport().get_texture().get_image().save_png("user://tr_gun_%s_O.png" % g)
					for k in 30:
						p.velocity = Vector3(0, 0, -1.6)
						p.global_position += Vector3(0, 0, -0.02)
						await get_tree().physics_frame
					get_viewport().get_texture().get_image().save_png("user://tr_gun_%s_Ow.png" % g)
					tr._unhandled_input(ev2)
				p.global_position = tr.base + Vector3(0, 0.3, 0.6)
		out("RESULT testroom guns")
		get_tree().quit()
		return
	# walk towards the mirror with the rifle: the copy should come the other way
	var z0: float = tr.puppet.global_position.z
	for i in 40:
		p.global_position += Vector3(0, 0, -0.04)
		await get_tree().physics_frame
	var came: bool = tr.puppet.global_position.z > z0 + 0.5
	var ev := InputEventKey.new()
	ev.keycode = KEY_T
	ev.pressed = true
	tr._unhandled_input(ev)
	ev.keycode = KEY_K
	tr._unhandled_input(ev)
	ev.keycode = KEY_O
	tr._unhandled_input(ev)
	await get_tree().create_timer(1.0).timeout
	if shots:
		get_viewport().get_texture().get_image().save_png("user://testroom_1.png")
	out("RESULT testroom mirror %s held %s aliens %d" % [came, tr.puppet.held, tr.aliens.size()])
	get_tree().quit()

## How the others see you walk with a rifle: the Mixamo walk with its own arms (now) and with the
## arms locked in the hold pose (before) - stills from outside.
func _tpwalk(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 9999.0
	for x in m().aliens():
		x.global_position += Vector3(0, -60, 0)
		x.set_physics_process(false)
	await get_tree().create_timer(1.5).timeout
	_skip_brief()
	m().hud.inventory_open = false
	var start: Vector3 = m().free_spot(m().map["evac"] + Vector3(6, 0.3, -6))
	p.inv["rh"] = {"id": "rifle", "loaded": 20}
	p.inv.erase("lh")
	p._update_held()
	var lamp := OmniLight3D.new()
	lamp.omni_range = 10.0
	lamp.light_energy = 2.4
	m().add_child(lamp)
	var shots := DisplayServer.get_name() != "headless"
	p.body.visible = true
	var ok := true
	var pistol_clip := ""
	for mode: String in ["old", "new", "pistol"]:
		if mode == "old":
			p.set_meta("old_hold", true)
		else:
			p.remove_meta("old_hold")
		if mode == "pistol":
			p.inv["rh"] = {"id": "pistol", "loaded": 15}
			p._update_held()
		p.global_position = start
		await get_tree().physics_frame
		var fw: Vector3 = -p.global_transform.basis.z
		var sd: Vector3 = p.global_transform.basis.x
		var cam2 := Camera3D.new()
		m().add_child(cam2)
		cam2.fov = 45.0
		cam2.current = true
		var t := 0.0
		var k := 0
		var arm0 := Vector3.ZERO
		var swing := 0.0
		while t < 2.4:
			var dt := get_physics_process_delta_time()
			await get_tree().physics_frame
			t += dt
			p.global_position += fw * 1.5 * dt
			p._remote_visuals()
			var mid: Vector3 = p.global_position + Vector3(0, 1.0, 0)
			cam2.global_position = mid + sd * 3.2 + fw * 0.6 + Vector3(0, 0.3, 0)
			cam2.look_at(mid, Vector3.UP)
			lamp.global_position = mid + sd * 1.5 + Vector3(0, 1.5, 0)
			var ua: Vector3 = p._sk.get_bone_pose_rotation(p._sk.find_bone("upperarm.R")).get_euler()
			if arm0 == Vector3.ZERO:
				arm0 = ua
			swing = maxf(swing, ua.distance_to(arm0))
			if shots and t > 1.0 + k * 0.25 and k < 4:
				get_viewport().get_texture().get_image().save_png("user://tpwalk_%s_%d.png" % [mode, k])
				k += 1
		out("tpwalk %s arm swing %.3f clip %s free %s" % [mode, swing, p._bclip_id, p._body_arms_carry()])
		if mode == "pistol":
			pistol_clip = p._bclip_id + (" free" if p._body_arms_carry() else "")
		if mode == "new":
			ok = swing > 0.05
		cam2.queue_free()
		p.cam.current = true
	out("RESULT tpwalk arms move %s pistol %s" % [ok, pistol_clip])
	get_tree().quit()

## Movements change without jumps (player._pose_fade): the soldier seen from outside stands, walks,
## runs, sidesteps and stands again; the biggest turn of any bone in one frame, without and with the fade.
## 0.62: talents and the base numbers Ari asked for - a full sprint lasts >= 8 s (and the Sprinter
## longer), the plain rifle reloads in ~2.4 s (Rychlé ruce ~1.6 s), Zadržet dech holds 4 s.
func _talenttest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 9999.0
	for x in m().aliens():
		x.global_position += Vector3(0, -60, 0)
		x.set_physics_process(false)
	await get_tree().create_timer(1.0).timeout
	_skip_brief()
	m().hud.inventory_open = false
	p.merc["stamina"] = 50
	p.merc["talents"] = []
	var res := {}
	for who: String in ["plain", "sprinter"]:
		p.merc["talents"] = ["sprinter"] if who == "sprinter" else []
		p.stamina = 100.0
		p._winded = false
		p.global_position = m().free_spot(m().map["evac"] + Vector3(6, 0.3, -6))
		Input.action_press("move_forward")
		Input.action_press("sprint")
		var t := 0.0
		while not p._winded and t < 30.0:
			var dt := get_physics_process_delta_time()
			await get_tree().physics_frame
			t += dt
			p.global_position.y = maxf(p.global_position.y, -5.0)
		Input.action_release("sprint")
		Input.action_release("move_forward")
		res[who] = t
		await get_tree().create_timer(0.3).timeout
	# reload time of the plain rifle, without and with Rychlé ruce
	for who: String in ["plain", "fast"]:
		p.merc["talents"] = ["rychle_prebiti"] if who == "fast" else []
		p.inv["rh"] = {"id": "rifle", "loaded": 0}
		p.inv["b0"] = {"id": "rifle_clip", "loaded": 30}
		p._update_held()
		p.busy = 0.0
		await get_tree().physics_frame
		p._reload(p.inv["rh"], Game.ITEMS["rifle"])
		res["reload_" + who] = p.busy
		p.busy = 0.0
		await get_tree().create_timer(0.2).timeout
	# Zadržet dech: aiming, Shift held
	p.merc["talents"] = ["zadrzet_dech"]
	p.inv["rh"] = {"id": "rifle", "loaded": 20}
	p._update_held()
	p.busy = 0.0
	Input.action_press("aim")
	await get_tree().create_timer(0.6).timeout
	Input.action_press("sprint")
	var held := 0.0
	var t2 := 0.0
	while t2 < 6.0:
		var dt := get_physics_process_delta_time()
		await get_tree().physics_frame
		t2 += dt
		if p.breath_held:
			held += dt
	Input.action_release("sprint")
	Input.action_release("aim")
	var ok: bool = res["plain"] >= 7.9 and res["sprinter"] > res["plain"] * 1.5 and absf(res["reload_plain"] - 2.4) < 0.15 and res["reload_fast"] < 1.7 and absf(held - 4.0) < 0.3
	print("RESULT talenttest sprint %.1f sprinter %.1f reload %.2f fast %.2f breath %.1f ok %s" % [res["plain"], res["sprinter"], res["reload_plain"], res["reload_fast"], held, ok])
	get_tree().quit()

func _blendtest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 9999.0
	for x in m().aliens():
		x.global_position += Vector3(0, -60, 0)
		x.set_physics_process(false)
	await get_tree().create_timer(1.5).timeout
	_skip_brief()
	m().hud.inventory_open = false
	var start: Vector3 = m().free_spot(m().map["evac"] + Vector3(6, 0.3, -6))
	p.inv["rh"] = {"id": "rifle", "loaded": 20}
	p._update_held()
	p.body.visible = true
	var res := []
	for mode: String in ["off", "on"]:
		if mode == "off":
			p.set_meta("no_fade", true)
		else:
			p.remove_meta("no_fade")
		p.global_position = start
		await get_tree().physics_frame
		for _i in 30:      # (2026-11-26: settle after the jump back to the start - not a movement change)
			await get_tree().physics_frame
			p._remote_visuals()
		var fw: Vector3 = -p.global_transform.basis.z
		var sd: Vector3 = p.global_transform.basis.x
		var plan := [[Vector3.ZERO, 0.8], [fw * 1.5, 0.9], [fw * 4.5, 0.9], [sd * 1.5, 0.9], [Vector3.ZERO, 0.8]]
		var last: Array = []
		var worst := 0.0
		var w_at := ""
		var clips := []
		for st: Array in plan:
			var t := 0.0
			while t < float(st[1]):
				var dt := get_physics_process_delta_time()
				await get_tree().physics_frame
				t += dt
				p.global_position += (st[0] as Vector3) * dt
				p._remote_visuals()
				if not p._bclip_id in clips:
					clips.append(p._bclip_id)
				var now: Array = []
				for i in p._sk.get_bone_count():
					now.append(p._sk.get_bone_pose_rotation(i))
				if last.size() == now.size():
					for i in now.size():
						var dg := rad_to_deg((last[i] as Quaternion).angle_to(now[i]))
						if dg > worst:
							worst = dg
							w_at = "%s in %s (+%.2f s)" % [p._sk.get_bone_name(i), p._bclip_id, t]
				last = now
		out("blendtest %s worst %.1f deg/frame at %s clips %s" % [mode, worst, w_at, clips])
		res.append(worst)
	out("RESULT blendtest off %.1f on %.1f smoother %s" % [res[0], res[1], res[1] < res[0] or res[0] < 1.0])
	get_tree().quit()

## Dragging a downed teammate (Ari's afk Solider-drag): a second merc lies downed, this one drags
## him (his carried_by = our peer) - stills from the side, standing and walking (drag_N.png).
func _dragshot(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 9999.0
	for x in m().aliens():
		x.global_position += Vector3(0, -60, 0)
		x.set_physics_process(false)
	await get_tree().create_timer(1.5).timeout
	_skip_brief()
	m().hud.inventory_open = false
	var start: Vector3 = m().free_spot(m().map["evac"] + Vector3(6, 0.3, -6))
	p.global_position = start
	p.body.visible = true
	var data := {"kind": "player", "peer": 7, "pos": start - p.global_transform.basis.z * 0.6, "yaw": 0.0, "merc": m().roster()[p.get_multiplayer_authority()]["merc"], "name": "Kamarád"}
	var mate: Node = m()._spawn(data)
	m().actors.add_child(mate)
	await get_tree().physics_frame
	mate.downed = true
	mate.carried_by = p.get_multiplayer_authority()
	var cam2 := Camera3D.new()
	m().add_child(cam2)
	cam2.fov = 50.0
	cam2.current = true
	var k := 0
	var t := 0.0
	var clips := []
	while t < 3.6:
		var dt := get_physics_process_delta_time()
		await get_tree().physics_frame
		t += dt
		if t > 1.2 and t < 2.6:
			p.global_position += p.global_transform.basis.z * 1.6 * dt      # backwards, facing him
		var target: Vector3 = p.global_position - p.global_transform.basis.z * p.DRAG_GAP
		mate.global_position = mate.global_position.lerp(target, dt * 6.0)
		p._remote_visuals()
		var fw: Vector3 = -p.global_transform.basis.z
		var mid: Vector3 = (p.global_position + mate.global_position) * 0.5 + Vector3(0, 0.7, 0)
		if k % 2 == 0:
			cam2.global_position = mid + p.global_transform.basis.x * 3.0 + fw * 0.3 + Vector3(0, 0.3, 0)
			cam2.look_at(mid, Vector3.UP)
		else:
			# over his shoulder, the way he looks
			cam2.global_position = p.global_position - fw * 2.4 + p.global_transform.basis.x * 0.7 + Vector3(0, 2.4, 0)
			cam2.look_at(mate.global_position + Vector3(0, 0.5, 0), Vector3.UP)
		for who in [p._bclip_id, mate._bclip_id]:
			if not who in clips:
				clips.append(who)
		if t > 0.9 + k * 0.6 and k < 5:
			await RenderingServer.frame_post_draw
			_snap("drag_%d" % k)
			k += 1
	var fwd: Vector3 = -p.global_transform.basis.z
	var hl: Vector3 = (p._sk.global_transform * p._sk.get_bone_global_pose(p._sk.find_bone("hand.L"))).origin
	var nk: Vector3 = (mate._sk.global_transform * mate._sk.get_bone_global_pose(mate._sk.find_bone("neck"))).origin
	out("dragshot hand_to_neck %.2f mate origin ahead %.2f dy %.2f model z %.2f" % [hl.distance_to(nk), (mate.global_position - p.global_position).dot(fwd), mate.global_position.y - p.global_position.y, mate.merc_model.position.z])
	out("RESULT dragshot dragging %s clips %s gap %.2f" % [p._dragging(), clips, p.global_position.distance_to(mate.global_position)])
	get_tree().quit()

## "Z mocapu do očí": the eyes' reload made from the Mixamo reload seen from outside (FpFromTp),
## then the same reload shot from outside and through the eyes, for the rifle and the pistol.
const FPM_PHASES := [0.08, 0.25, 0.42, 0.58, 0.75, 0.92]
func _fpmocap(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 9999.0
	for x in m().aliens():
		x.global_position += Vector3(0, -60, 0)
		x.set_physics_process(false)
	await get_tree().create_timer(1.5).timeout
	_skip_brief()
	m().hud.inventory_open = false
	p.global_position = m().free_spot(m().map["evac"] + Vector3(6, 0.3, -6))
	var lamp := OmniLight3D.new()
	lamp.omni_range = 8.0
	lamp.light_energy = 2.2
	m().add_child(lamp)
	lamp.global_position = p.global_position + Vector3(0, 2.4, 0)
	var shots := DisplayServer.get_name() != "headless"
	var made := {}
	for kind: String in ["rifle", "pistol"]:
		var ammo: String = Game.ITEMS[kind]["ammo"]
		p.inv["rh"] = {"id": kind, "loaded": 0}
		p.inv.erase("lh")
		for sl in ["b0", "b1", "b2", "b3", "p0", "p1"]:
			p.inv[sl] = {"id": ammo}
		p._update_held()
		await get_tree().create_timer(0.6).timeout
		var rule: Dictionary = Game.ITEMS[kind]
		# 1) record: the body plays its reload (as the others see it)
		var sk: Skeleton3D = p._sk
		var samples := []
		p.inv["rh"]["loaded"] = 0
		p._reload(p.inv["rh"], rule)
		while p.busy > 0.0:
			await get_tree().physics_frame
			p._remote_visuals()      # the body as the others see it (only puppets do it themselves)
			if p.body_gun == null or p.body_gun.get_child_count() == 0 or p.busy_total <= 0.0:
				continue
			var gm: Node3D = p.body_gun.get_child(0)
			var head := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("head"))
			var eye := Transform3D(p.global_transform.basis, head.origin + p.global_transform.basis * Vector3(0, 0.07, -0.09))
			var magn: Node3D = gm.find_child("Mag", true, false)
			var box := ArmIK._aabb(gm)
			var magp: Vector3 = magn.global_position if magn else gm.global_transform * (box.get_center() + Vector3(0, -box.size.y * 0.45, -box.size.z * 0.1))
			var gr: Dictionary = ArmIK.grips(kind, gm)
			var gripw: Vector3 = gm.global_transform * Vector3(gr.get("l", box.get_center()))
			samples.append({"ph": 1.0 - p.busy / p.busy_total, "spine": sk.global_transform * sk.get_bone_global_pose(sk.find_bone("spine")),
				"eye": eye, "gun": gm.global_transform, "hand": sk.global_transform * sk.get_bone_global_pose(sk.find_bone("hand.L")), "mag": magp,
				"grip": gripw})
		var clip := FpFromTp.build(samples, kind, ("Puška" if kind == "rifle" else "Pistole") + " - z mocapu (Mixamo Reloading)", float(rule.get("reload", 1.5)))
		made[kind] = clip
		var id := "fp_reload_" + kind
		AnimClips._cache[id] = clip
		AnimClips._seen[id] = Time.get_ticks_msec() + 100000000
		var f := FileAccess.open("user://fp_reload_%s_mocap.json" % kind, FileAccess.WRITE)
		f.store_string(JSON.stringify(clip, " ", false))
		f.close()
		out("fpmocap %s: %d samples, %d gun keys, %d hand keys, events %s" % [kind, samples.size(), AnimClips.track(clip, "zbran").size(), AnimClips.track(clip, "ruka").size(), str(clip["udalosti"].map(func(e): return "%s@%s" % [e["typ"], e["t"]]))])
		# 2) through the eyes, 3) from outside - the same reload, stills at the same moments
		for view: String in ["fp", "tp"]:
			var cam2: Camera3D = null
			if view == "tp":
				p.body.visible = true
				cam2 = Camera3D.new()
				m().add_child(cam2)
				var fw: Vector3 = -p.global_transform.basis.z
				var sd: Vector3 = p.global_transform.basis.x
				cam2.global_position = p.global_position + fw * 2.4 + sd * 1.1 + Vector3(0, 1.6, 0)
				cam2.look_at(p.global_position + Vector3(0, 1.2, 0), Vector3.UP)
				cam2.fov = 50.0
				cam2.current = true
			p.inv["rh"]["loaded"] = 0
			p._reload(p.inv["rh"], rule)
			var k := 0
			while p.busy > 0.0 and k < FPM_PHASES.size():
				await get_tree().process_frame
				if view == "tp":
					p._remote_visuals()
				if p.busy_total > 0.0 and 1.0 - p.busy / p.busy_total >= float(FPM_PHASES[k]):
					if shots:
						get_viewport().get_texture().get_image().save_png("user://fpm_%s_%s_%d.png" % [kind, view, k])
					k += 1
			while p.busy > 0.0:
				await get_tree().process_frame
			if cam2:
				cam2.queue_free()
				p.cam.current = true
				p.body.visible = false
			await get_tree().create_timer(0.4).timeout
	out("RESULT fpmocap rifle %s pistol %s" % [AnimClips.track(made["rifle"], "ruka").size() > 3, AnimClips.track(made["pistol"], "ruka").size() > 3])
	get_tree().quit()

## (0.57) A reload recorded in VR (scenes/VrRecord.tscn, test take user://vrtest/fp_reload_rifle.json
## from --vrtest): the game plays it in the eyes' view instead of lowering the gun. Stills fp_vr_N.png.
## 0.62: the civilians move with Ari's afk movements (al_civ_*): which of their clips are his, and
## what a frightened one plays (cowering = Terrified).
func _civanim(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	var cs: Array = m().civilians()
	if cs.is_empty():
		return
	step = 1
	await get_tree().create_timer(1.0).timeout
	var c: Node = cs[0]
	var mine := []
	for cn in ["idle", "walk", "run", "lurk"]:
		var id := "al_%s_%s" % [c.model_name, cn]
		if c._civ_cache.has(id) and not (c._civ_cache[id] as Array).is_empty() and c.anim.get_animation(cn) == c._civ_cache[id][0]:
			mine.append(cn)
	c.set_physics_process(false)
	c.cowering = true
	c._speed = 0.0
	c._last = c.global_position
	c._animate(1.0 / 60.0)
	if DisplayServer.get_name() != "headless":
		p.global_position = c.global_position + Vector3(0, 0.3, 3.0)
		_aim_at(p, c.global_position + Vector3(0, 0.9, 0))
		await get_tree().create_timer(0.5).timeout
		get_viewport().get_texture().get_image().save_png("user://civ_cower.png")
	out("RESULT civanim %d civilians afk %s cower %s" % [cs.size(), ",".join(mine), c.anim.current_animation])
	get_tree().quit()

## A civilian dies with Ari's afk deaths (al_civ_*_death_N; from the fear crouch death_crouch):
## each death in turn on the first civilian, where his hips and head end up (on the ground, not in it).
## Stills civ_death_N.png when there is a window. --clip=death_3 plays only that one.
func _civdeath(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	var cs: Array = m().civilians()
	if cs.is_empty():
		return
	step = 1
	await get_tree().create_timer(1.0).timeout
	var c: Node = cs[0]
	for a in m().aliens():
		a.queue_free()
	c.set_physics_process(false)
	var sk: Skeleton3D = c.body.find_child("Skeleton3D", true, false)
	var clips: Array = c._deaths.duplicate()
	if c.anim.has_animation("death_crouch"):
		clips.append("death_crouch")
	if Game.cmd_arg("clip", "") != "":
		clips = [Game.cmd_arg("clip", "")]
	var bad := 0
	var rep := []
	for i in clips.size():
		var cn: String = clips[i]
		c.dead = false
		c._dying = false
		c._death_done = false
		c.body.rotation = Vector3.ZERO
		c.body.position = Vector3.ZERO
		c.anim.play("lurk" if cn == "death_crouch" else "idle")
		c.anim.advance(0.5)
		c._deaths = [cn] if cn != "death_crouch" else c._deaths
		c.cowering = cn == "death_crouch"
		c._die(false)
		if c.anim.current_animation != cn:
			bad += 1
		var t := 0.0
		while t < c.anim.current_animation_length + 0.3:
			c._physics_process(1.0 / 30.0)
			c.anim.advance(1.0 / 30.0)
			t += 1.0 / 30.0
		var y0: float = c.global_position.y
		var hips: float = (sk.global_transform * sk.get_bone_global_pose(sk.find_bone("hips"))).origin.y - y0
		var head: float = (sk.global_transform * sk.get_bone_global_pose(sk.find_bone("head"))).origin.y - y0
		var ok := hips < 0.45 and hips > -0.05 and head < 0.5 and head > -0.05
		if not ok:
			bad += 1
		rep.append("%s hips %.2f head %.2f%s" % [cn, hips, head, "" if ok else " BAD"])
		if DisplayServer.get_name() != "headless":
			var side: Vector3 = c.global_transform.basis.x.normalized()
			p.global_position = c.global_position + side * 2.6 + Vector3(0, 0.6, 0)
			_aim_at(p, c.global_position + Vector3(0, 0.25, 0))
			await get_tree().create_timer(0.4).timeout
			get_viewport().get_texture().get_image().save_png("user://civ_death_%d.png" % i)
	out("civdeath " + "; ".join(rep))
	out("RESULT civdeath %d deaths bad %d" % [clips.size(), bad])
	get_tree().quit()

## 0.62: a blow from the eyes recorded in VR (fp_strike_<gun>) plays instead of the written swing.
## Without a recorded one yet, the rifle's VR reload stands in for it (only in this test).
## Snapshots of the VR blows from the eyes (--guns=rifle,knife,...): the swing frozen at 8 phases,
## frames user://strike_<item>_N.png, plus where the hit lands in the clip.
func _strikeshot(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 9999.0
	for x in m().aliens():
		x.global_position += Vector3(0, -60, 0)
		x.set_physics_process(false)
	await get_tree().create_timer(1.5).timeout
	_skip_brief()
	m().hud.inventory_open = false
	var guns: PackedStringArray = Game.cmd_arg("guns", "rifle,pistol,knife,stun_baton").split(",")
	for g in guns:
		p.inv["rh"] = {"id": g, "loaded": 5}
		p.inv.erase("lh")
		p._update_held()
		await get_tree().create_timer(0.6).timeout
		var rule: Dictionary = Game.ITEMS[g] if Game.ITEMS[g]["type"] == "melee" else {"damage": 12, "reach": 1.6, "rate": 0.9, "sound": "swish"}
		p._melee("rh", rule)
		var info: Dictionary = p._strike_info(AnimClips.find("fp", "strike", g), Game.ITEMS[g]["type"] == "melee")
		out("strike %s info %s speed %.2f" % [g, info, p._swing_speed])
		var spd: float = p._swing_speed
		for k in 8:
			p._swing_speed = 0.0
			p._swing = 1.0 - float(k) / 8.0
			for f in 3:
				await get_tree().process_frame
			if DisplayServer.get_name() != "headless":
				get_viewport().get_texture().get_image().save_png("user://strike_%s_%d.png" % [g, k])
		p._swing_speed = spd
		p._swing = 0.0
		await get_tree().create_timer(0.4).timeout
	out("RESULT strikeshot done")
	get_tree().quit()

## The reload from the eyes of each gun (--guns=...): does Ari's VR clip play (and how far the gun goes)?
func _fpreload(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 9999.0
	for x in m().aliens():
		x.global_position += Vector3(0, -60, 0)
		x.set_physics_process(false)
	await get_tree().create_timer(1.5).timeout
	_skip_brief()
	m().hud.inventory_open = false
	var guns: PackedStringArray = Game.cmd_arg("guns", "pistol,plasma_pistol,plasma_rifle,rifle").split(",")
	var res := []
	for g in guns:
		p.inv["rh"] = {"id": g, "loaded": 0}
		p.inv.erase("lh")
		p.inv["b0"] = {"id": String(Game.ITEMS[g].get("ammo", "")), "rounds": 50}
		p._update_held()
		await get_tree().create_timer(0.6).timeout
		var rest: Vector3 = p.gun.position
		p._since_shot = 0.1      # (Ari) R right after the last shot - plasma waits on its interlock, the hands still move
		p._reload(p.inv["rh"], Game.ITEMS[g])
		var vr := false
		var moved := 0.0
		var k := 0
		var txt: String = p.busy_text
		var shot := 0
		while p.busy > 0.0 and k < 3000:
			await get_tree().process_frame
			vr = vr or p._fp_vr
			moved = maxf(moved, p.gun.position.distance_to(rest))
			if p.busy_total > 0 and (1.0 - p.busy / p.busy_total) >= shot / 6.0 and shot < 6 and DisplayServer.get_name() != "headless":
				get_viewport().get_texture().get_image().save_png("user://fpreload_%s_%d.png" % [g, shot])
				shot += 1
			k += 1
		res.append("%s:%s vr=%s moved=%.2f loaded=%d" % [g, txt, vr, moved, int(p.inv["rh"].get("loaded", 0))])
		await get_tree().create_timer(0.3).timeout
	out("RESULT fpreload " + " | ".join(res))
	get_tree().quit()

## V with a knife on the belt and a rifle in the hands: no "Tasím", the knife out and the cut at
## once, the rifle back afterwards; without a knife the rifle strikes at once.
func _quickcut(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 9999.0
	for x in m().aliens():
		x.global_position += Vector3(0, -60, 0)
		x.set_physics_process(false)
	await get_tree().create_timer(1.5).timeout
	_skip_brief()
	m().hud.inventory_open = false
	p.inv["rh"] = {"id": "rifle", "loaded": 20}
	p.inv.erase("lh")
	for sl in ["b0", "b1", "b2", "b3"]:
		p.inv.erase(sl)
	p.inv["b1"] = {"id": "knife"}
	p._update_held()
	await get_tree().create_timer(0.5).timeout
	p.fire_cd = 0.0
	p._quick_melee()
	var busy0: float = p.busy
	var during: String = p.held
	var k := 0
	var shot := 0
	while p._swing > 0.0 and k < 3000:
		if DisplayServer.get_name() != "headless" and (1.0 - p._swing) >= shot / 5.0 and shot < 5:
			get_viewport().get_texture().get_image().save_png("user://quickcut_%d.png" % shot)
			shot += 1
		await get_tree().process_frame
		k += 1
	await get_tree().process_frame
	var after: String = p.held
	p.inv.erase("b1")
	p._update_held()
	await get_tree().create_timer(1.0).timeout
	p.fire_cd = 0.0
	p._quick_melee()
	var butt: bool = p._swing > 0.0 and p.held == "rifle" and p.busy <= 0.0
	var seg: Vector3 = p._strike_seg
	out("RESULT quickcut busy %.2f during %s after %s butt %s seg %s" % [busy0, during, after, butt, seg])
	get_tree().quit()

func _vrstrike(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 9999.0
	for x in m().aliens():
		x.global_position += Vector3(0, -60, 0)
		x.set_physics_process(false)
	await get_tree().create_timer(1.5).timeout
	_skip_brief()
	m().hud.inventory_open = false
	var own := AnimClips.find("fp", "strike", "rifle")
	if own.get("zdroj", "") != "vr":
		var stand: Dictionary = AnimClips.get_clip("fp_reload_rifle").duplicate(true)
		stand["delka"] = 0.6
		AnimClips._cache["fp_strike_rifle"] = stand
		AnimClips._seen["fp_strike_rifle"] = Time.get_ticks_msec() + 100000000
	p.inv["rh"] = {"id": "rifle", "loaded": 20}
	p.inv.erase("lh")
	p._update_held()
	await get_tree().create_timer(0.6).timeout
	var rest: Vector3 = p.gun.position
	p._melee("rh", {"damage": 12, "reach": 1.6, "rate": 0.9, "sound": "swish"})     # (V with the rifle: the butt)
	var seen := false
	var moved := 0.0
	var k := 0
	while p._swing > 0.0 and k < 300:
		await get_tree().process_frame
		seen = seen or p._fp_strike_vr
		moved = maxf(moved, p.gun.position.distance_to(rest))
		k += 1
	await get_tree().create_timer(0.5).timeout
	out("RESULT vrstrike vr %s own %s moved %.2f back %.2f" % [seen, own.get("zdroj", "") == "vr", moved, p.gun.position.distance_to(rest)])
	get_tree().quit()

func _vrplay(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 9999.0
	for x in m().aliens():
		x.global_position += Vector3(0, -60, 0)
		x.set_physics_process(false)
	await get_tree().create_timer(1.5).timeout
	_skip_brief()
	m().hud.inventory_open = false
	var src := Game.cmd_arg("vrsrc", "user://vrtest/fp_reload_rifle.json")
	var clip: Variant = JSON.parse_string(FileAccess.get_file_as_string(src)) if FileAccess.file_exists(src) else null
	if not clip is Dictionary:
		out("RESULT vrplay false (no %s - run VrRecord.tscn -- --vrtest first)" % src)
		get_tree().quit()
		return
	AnimClips._cache["fp_reload_rifle"] = clip
	AnimClips._seen["fp_reload_rifle"] = Time.get_ticks_msec() + 100000000
	p.inv["rh"] = {"id": "rifle", "loaded": 0}
	p.inv.erase("lh")
	for sl in ["b0", "b1", "b2"]:
		p.inv[sl] = {"id": "rifle_clip"}
	p._update_held()
	await get_tree().create_timer(0.6).timeout
	p._reload(p.inv["rh"], Game.ITEMS["rifle"])
	var k := 0
	var vr_seen := false
	var free_seen := false
	while p.busy > 0.0:
		await get_tree().process_frame
		vr_seen = vr_seen or p._fp_vr
		free_seen = free_seen or p._fp_hand_busy
		if k < FPM_PHASES.size() and p.busy_total > 0.0 and 1.0 - p.busy / p.busy_total >= float(FPM_PHASES[k]):
			if DisplayServer.get_name() != "headless":
				get_viewport().get_texture().get_image().save_png("user://fp_vr_%d.png" % k)
			k += 1
	out("RESULT vrplay vr %s hand %s dip %.2f gun_back %s" % [vr_seen, free_seen, p._fp_dip, p.gun.get_node("Weapon").visible])
	get_tree().quit()

## The commander's cape on spring bones and the swaying tentacles (Levit, Nádor): stills while they move.
func _softparts(p: Node) -> void:
	_skip_brief()
	if p == null or not m().started():
		return
	if step == 0:
		step = 1
		p.hp = 9999.0
		for x in m().aliens():
			x.global_position += Vector3(0, -60, 0)
			x.set_physics_process(false)
		p.global_position = m().free_spot(m().map["evac"] + Vector3(6, 0.3, -6))
		var f: Vector3 = -p.global_transform.basis.z
		var sd: Vector3 = p.global_transform.basis.x
		m().spawn_alien("bijec_velitel", p.global_position + f * 4.5 - sd * 1.6)
		m().spawn_alien("levit", p.global_position + f * 4.5 + sd * 0.4)
		m().spawn_alien("nador", p.global_position + f * 4.5 + sd * 2.2)
		return
	if step != 1:
		return
	step = 2
	await get_tree().create_timer(1.0).timeout
	_skip_brief()
	var who: Array = m().aliens().filter(func(x): return x.race in ["bijec_velitel", "levit", "nador"])
	var lamp := OmniLight3D.new()
	lamp.omni_range = 12.0
	lamp.light_energy = 2.5
	m().add_child(lamp)
	lamp.global_position = p.global_position + Vector3(0, 2.8, 0) - p.global_transform.basis.z * 2.0
	_aim_at(p, p.global_position - p.global_transform.basis.z * 4.5 + Vector3(0, 0.9, 0))
	p.inv["rh"] = {"id": "knife"}
	p._update_held()
	var homes := {}
	var faces := {}
	for a in who:
		a.set_physics_process(false)
		homes[a] = a.global_position
	var vel: Node = who.filter(func(x): return x.race == "bijec_velitel")[0] if who.any(func(x): return x.race == "bijec_velitel") else null
	var sk: Skeleton3D = vel.body.find_child("Skeleton3D", true, false) if vel else null
	var bi: int = sk.find_bone("cape.L.3") if sk else -1
	var cape0 := sk.get_bone_global_pose(bi).origin if bi >= 0 else Vector3.ZERO
	var max_off := 0.0
	var shots := DisplayServer.get_name() != "headless"
	var t := 0.0
	var k := 0
	while t < 3.0:
		var dt := get_process_delta_time()
		t += dt
		# they pace sideways and back: the cloth should trail and swing
		for a in who:
			var h: Vector3 = homes[a]
			a.global_position = h + p.global_transform.basis.x * sin(t * 2.2) * 1.2
			a.look_at(a.global_position + p.global_transform.basis.x * (1.0 if cos(t * 2.2) > 0 else -1.0), Vector3.UP)
			if a.anim:
				a.anim.play("walk")
			a._animate(dt)
		if bi >= 0:
			max_off = maxf(max_off, sk.get_bone_global_pose(bi).origin.distance_to(cape0))
		if shots and t > 0.6 * (k + 1) and k < 4:
			get_viewport().get_texture().get_image().save_png("user://soft_%d.png" % k)
			k += 1
		await get_tree().process_frame
	var springs: bool = sk != null and sk.find_child("Cape", false, false) != null
	var tent: bool = who.filter(func(x): return x.race in ["levit", "nador"]).all(func(x): return not x._tent_meshes.is_empty())
	out("RESULT softparts springs %s swings %s tentacles %s" % [springs, max_off > 0.08, tent])
	get_tree().quit()

## Bijec with the Mixamo clips (animace/mixamo_bijec.glb): stills of each clip, and the war cry plays "roar".
func _bijanim(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	var bs: Array = m().aliens().filter(func(x): return x.race.begins_with("bijec") and not x.dead)
	if bs.is_empty():
		return
	step = 1
	p.hp = 9999.0
	m().hud.inventory_open = false
	await get_tree().create_timer(1.5).timeout
	_skip_brief()
	var a: Node = bs[0]
	for x in m().aliens():
		x.set_physics_process(false)
		x.set_process(false)
		if x != a:
			x.global_position += Vector3(0, -50, 0)
	p.global_position = m().free_spot(m().map["evac"] + Vector3(6, 0.3, -6))
	var side: Vector3 = p.global_transform.basis.x
	a.global_position = p.global_position - p.global_transform.basis.z * 4.2 + Vector3(0, -0.3, 0)
	a.look_at(a.global_position + side, Vector3.UP)
	_aim_at(p, a.global_position + Vector3(0, 1.1, 0))
	var lamp := OmniLight3D.new()
	lamp.omni_range = 9.0
	lamp.light_energy = 2.5
	m().add_child(lamp)
	lamp.global_position = p.global_position + Vector3(0, 2.6, 0) - p.global_transform.basis.z * 1.5
	p.inv["rh"] = {"id": "knife"}
	p._update_held()
	var mx: bool = a.anim.get_animation("walk").find_track(NodePath("KolRig/Skeleton3D:hips"), Animation.TYPE_POSITION_3D) >= 0
	var shots := DisplayServer.get_name() != "headless"
	for clip in ["idle", "walk", "run", "roar"]:
		a.anim.play(clip, 0.0)
		var L: float = a.anim.get_animation(clip).length
		for i in 3:
			a.anim.seek(L * (0.15 + i * 0.3), true)
			await get_tree().create_timer(0.15).timeout
			if shots:
				get_viewport().get_texture().get_image().save_png("user://bij_%s_%d.png" % [clip, i])
	a._warcry_fx()
	var roar: bool = a._cry_anim_t > 2.0
	out("RESULT bijanim mixamo %s roar %s" % [mx, roar])
	get_tree().quit()

## 0.57: Ari's afk movements on an alien (--race=grey --group=sedaci): its clips standing, walking,
## running, aiming, hiding, then it is shot and dies by its own death movement.
func _afkalien(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	var race := Game.cmd_arg("race", "grey")
	var bs: Array = m().aliens().filter(func(x): return x.race == race and not x.dead)
	if bs.is_empty():
		if not has_meta("afk_spawned"):
			set_meta("afk_spawned", true)      # (this crew has none: one comes)
			m().spawn_alien(race, p.global_position + Vector3(0, 0.3, 14))
		return
	step = 1
	p.hp = 9999.0
	m().hud.inventory_open = false
	await get_tree().create_timer(1.5).timeout
	_skip_brief()
	var a: Node = bs[0]
	for x in m().aliens():
		x.set_physics_process(false)
		x.set_process(false)
		if x != a:
			x.global_position += Vector3(0, -50, 0)
	p.global_position = m().free_spot(m().map["evac"] + Vector3(6, 0.3, -6))
	var side: Vector3 = p.global_transform.basis.x
	a.global_position = p.global_position - p.global_transform.basis.z * 3.2 + Vector3(0, -0.3, 0)
	a.look_at(a.global_position + side, Vector3.UP)
	_aim_at(p, a.global_position + Vector3(0, 0.8, 0))
	var lamp := OmniLight3D.new()
	lamp.omni_range = 9.0
	lamp.light_energy = 2.5
	m().add_child(lamp)
	lamp.global_position = p.global_position + Vector3(0, 2.6, 0) - p.global_transform.basis.z * 1.5
	var shots := DisplayServer.get_name() != "headless"
	var have := []
	for clip in ["idle", "walk", "run", "aim", "lurk", "lurk_walk", "attack", "attack_2", "pounce", "fire", "roar",
			"hit", "hit_2", "hit_front", "hit_back", "hit_left", "hit_right", "turn", "turn_l", "turn_r", "stunned", "pant", "sniff", "sniff_idle", "spook"]:
		if not a.anim.has_animation(clip):
			continue
		have.append(clip)
		a.anim.play(clip, 0.0)
		var L: float = a.anim.get_animation(clip).length
		a.anim.seek(L * 0.4, true)
		await get_tree().create_timer(0.15).timeout
		if shots:
			get_viewport().get_texture().get_image().save_png("user://afk_%s_%s.png" % [race, clip])
	# a clip that moves no bone of this model (its tracks name another skeleton) = a T-pose
	var dead_clips := []
	var asr: Node = a.anim.get_node(a.anim.root_node)
	for clip in a.anim.get_animation_list():
		var an: Animation = a.anim.get_animation(clip)
		var bones := 0
		var ok := 0
		for t in an.get_track_count():
			if not an.track_get_type(t) in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D]:
				continue
			bones += 1
			var tp := an.track_get_path(t)
			var nd: Node = asr.get_node_or_null(NodePath(String(tp).split(":")[0])) if asr else null
			if nd is Skeleton3D and (nd as Skeleton3D).find_bone(String(tp.get_concatenated_subnames())) >= 0:
				ok += 1
		if bones - ok >= 5:      # (several bones of another skeleton; the rest only held at rest)
			dead_clips.append(String(clip))
	out("[AFK] %s clips moving no bone: %s" % [race, ",".join(dead_clips) if dead_clips else "none"])
	var leap := ""
	if a.anim.has_animation("pounce"):
		# the real run-in: from 14 m it creeps, dashes, springs and lands its claws
		a.anim.play("idle", 0.0)
		var spot: Vector3 = p.global_position - p.global_transform.basis.z * 12.0 + Vector3(0, 0.3, 0)
		a.global_position = spot
		a.prey = p
		a.state = a.S.COMBAT
		a.alert = true
		a._leapt = false
		a._charging = false
		a.retreat_t = 0.0
		a.windup = 0.0
		a.strike_cd = 0.0
		a.striking = false
		out("leaptest start %.1f m at %s" % [a.global_position.distance_to(p.global_position), spot])
		a.set_physics_process(true)
		a.set_process(true)
		var hp0: float = p.hp
		var seen := false
		var leap_d := -1.0
		var k := 0
		var k2 := 0
		while k2 < 900:
			await get_tree().process_frame
			if not seen and a.windup <= 0.0:
				a.prey = p          # (the test wants this run-in, not a passer-by)
				a.state = a.S.COMBAT
				a.retreat_t = 0.0
			if a.leaping and not seen:
				seen = true
				leap_d = a.global_position.distance_to(p.global_position)
			if seen and a.leaping and shots and k < 4 and a.anim.current_animation == "pounce":
				if int(a.anim.current_animation_position * 10.0) >= [3, 6, 10, 14][k]:
					get_viewport().get_texture().get_image().save_png("user://afk_%s_leap_%d.png" % [race, k])
					k += 1
			if seen and not a.leaping:
				break
			k2 += 1
		leap = " leap %s from %.1f hit %s end %.1f" % [seen, leap_d, p.hp < hp0, a.global_position.distance_to(p.global_position)]
		a.set_process(false)
	# 0.62: the reactions as the game picks them - a hit from the front, a turn on the spot, the moods
	var react := ""
	a.set_process(false)
	a.set_physics_process(false)
	a._speed = 0.0
	a._hit_anim_t = 0.0
	a._last_anim_pos = a.global_position
	a._flinch(p.global_position)
	for i in 4:
		a._last_anim_pos = a.global_position
		a._animate(1.0 / 60.0)
	react += " hitplay %s" % (a.anim.current_animation if a.anim.current_animation.begins_with("hit") else "-")
	if shots and a.anim.current_animation.begins_with("hit"):
		a.anim.advance(0.15)
		get_viewport().get_texture().get_image().save_png("user://afk_%s_hitplay.png" % race)
	a._hit_anim_t = 0.0
	a._speed = 0.0
	for i in 30:
		a.rotation.y += 2.5 / 60.0
		a._last_anim_pos = a.global_position
		a._animate(1.0 / 60.0)
	react += " turnplay %s" % (a.anim.current_animation if a.anim.current_animation.begins_with("turn") else "-")
	a._turn_hold = 0.0
	a._turn_rate = 0.0
	a._yaw_last = a.rotation.y
	for md in [1, 2, 3]:
		a.mood = md
		for i in 3:
			a._last_anim_pos = a.global_position
			a._animate(1.0 / 60.0)
		react += " mood%d %s" % [md, a.anim.current_animation]
	a.mood = 0
	a.set_process(true)
	a.set_physics_process(true)
	a.damage(99999.0, p.global_position, p)
	for i in (8 if race in ["kolos", "diskoll"] else 4):      # (the machines: until the wreck lies on the ground)
		await get_tree().create_timer(0.7).timeout
		if shots:
			get_viewport().get_texture().get_image().save_png("user://afk_%s_death_%d.png" % [race, i])
	out("RESULT afkalien %s clips %s deaths %d dying %s dead %s husk %s body_y %.2f" % [race, ",".join(have), a._afk_deaths.size(), a._afk_dying, a.dead, a.husk, a.body.position.y] + leap + react + " deadclips %s" % (",".join(dead_clips) if dead_clips else "none"))
	get_tree().quit()

func _bijtest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	var bs: Array = m().aliens().filter(func(a): return a.race == "bijec")
	if bs.is_empty():
		if not has_meta("bij_spawned"):
			set_meta("bij_spawned", true)
			m().spawn_alien("bijec", p.global_position + Vector3(0, 0.3, 14))
		return
	step = 1
	var b: Node = bs[0]
	b.state = b.S.COMBAT
	var t0: float = b.taken(10.0)
	b.damage(float(b.R["hp"]) * 0.7 / float(b.R["armor"]), b.global_position + Vector3(0, 1, 2), null)
	await get_tree().create_timer(0.3).timeout
	out("RESULT bijtest broken %s flinch %s taken %.1f -> %.1f alive %s" % [b.armor_broken, b._flinch_t > 0.0, t0, b.taken(10.0), not b.dead])
	get_tree().quit()

## Levit Mírotvůrce: the Levits near it go berserk; badly hurt it pulls back and heals.
func _mirotest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	var ms: Array = m().aliens().filter(func(a): return a.race == "levit_velitel")
	var ls: Array = m().aliens().filter(func(a): return a.race == "levit")
	if ms.is_empty() or ls.is_empty():
		# (not every crew has both: bring in what is missing, once)
		if not has_meta("miro_spawned"):
			set_meta("miro_spawned", true)
			var at: Vector3 = p.global_position + Vector3(0, 0.3, 14)
			if ms.is_empty():
				m().spawn_alien("levit_velitel", at)
			if ls.is_empty():
				m().spawn_alien("levit", at + Vector3(3, 0, 0))
		return
	step = 1
	p.hp = 999.0
	var mv: Node = ms[0]
	var lv: Node = ls[0]
	lv.global_position = mv.global_position + Vector3(3, 0, 0)
	var r0: float = lv.run_spd
	mv._enter_combat(null)
	lv._enter_combat(null)
	await get_tree().create_timer(2.5).timeout
	var fr: bool = lv._frenzy
	var r1: float = lv.run_spd
	mv.damage(float(mv.R["hp"]) * 0.7 / float(mv.R["armor"]), mv.global_position + Vector3(0, 1, 2), null)
	var hp0: float = mv.hp
	var mending: bool = mv._mending
	await get_tree().create_timer(9.0).timeout
	out("RESULT mirotest frenzy %s run %.1f -> %.1f mending %s hp %.0f -> %.0f healed %s" % [fr, r0, r1, mending, hp0, mv.hp, mv.hp > hp0 + 10.0])
	get_tree().quit()

## Flickering surfaces: two boxes whose faces lie in the same plane and overlap (z-fighting).
## Lists them with sizes and materials, so the map code can be fixed.
func _zfight(p: Node) -> void:
	if p == null or step > 0:
		return
	step = 1
	var boxes := []
	for mi in m().find_children("*", "MeshInstance3D", true, false):
		var mm := mi as MeshInstance3D
		if not mm.is_visible_in_tree() or mm.mesh == null:
			continue
		if not (mm.mesh is BoxMesh or mm.mesh is PlaneMesh or mm.mesh is QuadMesh or mm.mesh is CylinderMesh):
			continue
		var yaw := fposmod(mm.global_rotation.y, PI / 2.0)
		if minf(yaw, PI / 2.0 - yaw) > 0.01 or absf(mm.global_rotation.x) > 0.01 or absf(mm.global_rotation.z) > 0.01:
			continue
		var bb: AABB = mm.global_transform * mm.get_aabb()
		var mat_name := ""
		var mat: Material = mm.material_override if mm.material_override else (mm.mesh.surface_get_material(0) if mm.mesh.get_surface_count() > 0 else null)
		if mat: mat_name = mat.resource_name if mat.resource_name != "" else str(mat.get_instance_id())
		boxes.append([bb, mm, mat_name])
	var cell := {}
	for i in boxes.size():
		var bb: AABB = boxes[i][0]
		for cx in range(int(floor(bb.position.x / 8.0)), int(floor(bb.end.x / 8.0)) + 1):
			for cz in range(int(floor(bb.position.z / 8.0)), int(floor(bb.end.z / 8.0)) + 1):
				var k := Vector2i(cx, cz)
				if not cell.has(k): cell[k] = []
				cell[k].append(i)
	var seen := {}
	var hits := []
	var E := 0.004
	for k in cell:
		var lst: Array = cell[k]
		for ai in lst.size():
			for bi in range(ai + 1, lst.size()):
				var a: int = lst[ai]
				var b: int = lst[bi]
				var key := Vector2i(mini(a, b), maxi(a, b))
				if seen.has(key): continue
				seen[key] = true
				var A: AABB = boxes[a][0]
				var B: AABB = boxes[b][0]
				var why := ""
				# same top face (both seen from above)
				if absf(A.end.y - B.end.y) < E and _ov(A.position.x, A.end.x, B.position.x, B.end.x) * _ov(A.position.z, A.end.z, B.position.z, B.end.z) > 0.02:
					why = "vrch"
				elif absf(A.position.y - B.position.y) < E and A.position.y > 0.05 and _ov(A.position.x, A.end.x, B.position.x, B.end.x) * _ov(A.position.z, A.end.z, B.position.z, B.end.z) > 0.02:
					why = "spodek"
				else:
					var oy := _ov(A.position.y, A.end.y, B.position.y, B.end.y)
					for pr in [[A.position.x, B.position.x, "x"], [A.end.x, B.end.x, "x"], [A.position.z, B.position.z, "z"], [A.end.z, B.end.z, "z"]]:
						if absf(pr[0] - pr[1]) < E:
							var o2: float = _ov(A.position.z, A.end.z, B.position.z, B.end.z) if pr[2] == "x" else _ov(A.position.x, A.end.x, B.position.x, B.end.x)
							if oy * o2 > 0.05:
								why = "bok " + pr[2]
								break
				if why != "" and boxes[a][2] != boxes[b][2]:
					hits.append("%s @%s: %s %s [%s] / %s %s [%s]" % [why, str(A.get_center().snapped(Vector3.ONE * 0.1)),
						(boxes[a][1] as Node).get_parent().name, str(A.size.snapped(Vector3.ONE * 0.01)), boxes[a][2], (boxes[b][1] as Node).get_parent().name, str(B.size.snapped(Vector3.ONE * 0.01)), boxes[b][2]])
	var kinds := {}
	for h in hits:
		var sig: String = h.split(": ")[1].replace(h.split(": ")[1].split(" ")[0], "")
		kinds[sig] = kinds.get(sig, 0) + 1
	for h in hits.slice(0, 40):
		out("[Z] " + h)
	out("RESULT zfight %d boxes, %d flicker pairs" % [boxes.size(), hits.size()])
	get_tree().quit()

func _ov(a0: float, a1: float, b0: float, b1: float) -> float:
	return maxf(0.0, minf(a1, b1) - maxf(a0, b0))

## Time of day: one look towards the sun/moon, one away from it.
func _skyshot(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	m().hud.inventory_open = false
	for a in m().aliens():
		a.set_physics_process(false)
	p.hp = 999.0
	p.light_on = Game.cmd_arg("light", "0") == "1"
	var ev: Vector3 = m().map["evac"]
	var nav_map: RID = m().get_world_3d().navigation_map
	p.global_position = NavigationServer3D.map_get_closest_point(nav_map, ev + Vector3(float(Game.cmd_arg("ox", "14")), 0, float(Game.cmd_arg("oz", "-14")))) + Vector3(0, 0.3, 0)
	var look := Game.cmd_arg("look", "")
	if look != "" and m().map.has(look):
		var tp: Vector3 = m().map[look]
		var off := Vector3(float(Game.cmd_arg("lx", "7")), 0, float(Game.cmd_arg("lz", "6")))
		p.global_position = NavigationServer3D.map_get_closest_point(nav_map, tp + off) + Vector3(0, 0.3, 0)
		for i in 40:
			await get_tree().create_timer(0.1).timeout
			if m().hud._brief_t < 0:
				break
		await get_tree().create_timer(0.5).timeout
		_aim_at(p, tp + Vector3(0, 0.8, 0))
		await get_tree().create_timer(0.8).timeout
		if DisplayServer.get_name() != "headless":
			_snap("look_" + look)
		out("RESULT look %s at %s" % [look, tp])
		get_tree().quit()
		return
	await get_tree().create_timer(2.5).timeout
	var tag := "%s_%s" % [m().phase(), m().weather]
	var to_light: Vector3 = m().moon.global_transform.basis.z      # towards the light source
	_aim_at(p, p.global_position + Vector3(0, 1.6, 0) + Vector3(to_light.x, maxf(to_light.y, 0.25), to_light.z) * 20.0)
	await get_tree().create_timer(0.6).timeout
	if DisplayServer.get_name() != "headless":
		_snap("sky_%s_sun" % tag)
	_aim_at(p, p.global_position + Vector3(0, 1.2, 0) - Vector3(to_light.x, 0, to_light.z) * 20.0)
	await get_tree().create_timer(0.6).timeout
	if DisplayServer.get_name() != "headless":
		_snap("sky_%s_away" % tag)
	if Game.cmd_arg("nvg", "0") == "1":
		p.inv["p5"] = {"id": "nvg"}
		Input.action_press("nvg")
		await get_tree().physics_frame
		await get_tree().physics_frame
		Input.action_release("nvg")
		await get_tree().create_timer(0.6).timeout
		out("nvg on %s" % m().nvg_on)
		if DisplayServer.get_name() != "headless":
			_snap("sky_%s_nvg" % tag)
		out("RESULT skyshot %s hour %.1f light %.2f" % [tag, m().hour(), m().moon.light_energy])
	get_tree().quit()

## Job done -> Enter anywhere ends the mission (no walk back to the ship).
func _leaveany(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	m().hud.inventory_open = false
	for i in 40:
		await get_tree().create_timer(0.25).timeout
		if m().aliens_total > 0:
			break
	var ev: Vector3 = m().map["evac"]
	var nav_map: RID = m().get_world_3d().navigation_map
	var spot: Vector3 = NavigationServer3D.map_get_closest_point(nav_map, ev + Vector3(25, 0, 25))
	p.global_position = spot + Vector3(0, 0.3, 0)
	p.velocity = Vector3.ZERO
	await get_tree().create_timer(0.5).timeout
	var far: float = p.global_position.distance_to(ev)
	Input.action_press("ready")
	await get_tree().physics_frame
	Input.action_release("ready")
	await get_tree().create_timer(0.5).timeout
	out("before: done %s, wants_evac %s (should be false), %.0f m from the ship" % [m().objective_done(), p.wants_evac, far])
	var early: bool = p.wants_evac
	for i in 160:   # 0.72.6: reinforcements beam down from a ship (~7 s each), so give them time to land
		for a in m().aliens():
			if not a.dead:
				a.damage(9999.0, a.global_position + Vector3(0, 0, 1), p)
		await get_tree().create_timer(0.25).timeout
		if m().objective_done():
			break
	out("aliens dead (%d alive, %d total, type %s), done %s" % [m().alive_aliens(), m().aliens_total, m().mtype(), m().objective_done()])
	Input.action_press("ready")
	await get_tree().physics_frame
	Input.action_release("ready")
	for i in 20:
		await get_tree().create_timer(0.25).timeout
		if m().finished:
			break
	out("RESULT leaveany early_block %s done %s finished %s far %.0f" % [not early, m().objective_done(), m().finished, far])
	get_tree().quit()

func _climb(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	m().hud.inventory_open = false
	for a in m().aliens():
		a.set_physics_process(false)
	var results := []
	for hgt in [2.0, 2.9]:
		var base: Vector3 = p.global_position + Vector3(0, 30, 0)     # up in the sky: nothing else around
		var floor_b: Node = m().map_box(base + Vector3(0, -0.5, 0), Vector3(12, 1, 12))
		var blk: Node = m().map_box(base + Vector3(0, hgt / 2.0, -2.0), Vector3(4, hgt, 2))
		p.global_position = base + Vector3(0, 0.05, -0.6)
		p.rotation.y = 0.0
		p.velocity = Vector3.ZERO
		for f in 6: await get_tree().physics_frame
		if hgt < 2.5:
			Input.action_press("jump")
			await get_tree().physics_frame
			Input.action_release("jump")
		else:
			Input.action_press("jump")
			for f in 40: await get_tree().physics_frame
			Input.action_release("jump")
		await get_tree().create_timer(1.2).timeout
		var up: float = p.global_position.y - base.y
		results.append(up)
		out("climb %.1f m block: feet now %.2f m up" % [hgt, up])
		floor_b.queue_free()
		blk.queue_free()
		await get_tree().physics_frame
	# a house: under the eaves, jump and hold Space - onto the roof
	var roof_ok := true
	var hv: Vector3 = m().map.get("house", Vector3.ZERO)
	if hv != Vector3.ZERO:
		var c := hv - Vector3(3.6, 0, -1.5)     # the house's corner (map_gen: house = c + (3.6, 0, -1.5))
		p.global_position = c + Vector3(6.0, 0.3, -0.45)
		p.rotation.y = PI                      # facing +z, the long north wall
		p.velocity = Vector3.ZERO
		for f in 40: await get_tree().physics_frame
		var y0: float = p.global_position.y
		Input.action_press("jump")
		for f in 40: await get_tree().physics_frame
		Input.action_release("jump")
		await get_tree().create_timer(1.2).timeout
		out("house roof: feet %.2f m up (from %.2f)" % [p.global_position.y - y0, y0])
		roof_ok = p.global_position.y - y0 > 2.6
		get_viewport().get_texture().get_image().save_png("user://climb_roof.png") if DisplayServer.get_name() != "headless" else null
	out("RESULT climb %s" % ("ok" if absf(results[0] - 2.0) < 0.3 and absf(results[1] - 2.9) < 0.3 and roof_ok else "FAIL"))
	get_tree().quit()

## 0.60: stones are solid. Every stone with collision must be solid inside (not a hollow box),
## a merc walking straight at a big one stops at its face (not inside, not through it), and
## the aliens' paths go round it (no navigation mesh inside the stone).
func _rocktest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	m().hud.inventory_open = false
	for a in m().aliens():
		a.set_physics_process(false)
	await get_tree().create_timer(2.0).timeout      # (the paths' map takes a few frames to sync)
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var nmap: RID = p.get_world_3d().navigation_map
	var rocks := []
	for n in m().find_children("*", "Node3D", true, false):
		var mn := String(n.get_meta("model", ""))
		if (mn.begins_with("v_rock_") or mn.begins_with("mars_rock")) and not n.find_children("*", "StaticBody3D", true, false).is_empty():
			var bb := AABB()
			var first := true
			for mi in n.find_children("*", "MeshInstance3D", true, false):
				var b: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
				bb = b if first else bb.merge(b)
				first = false
			rocks.append([n, bb])
	var hollow := 0
	var nav_in := 0
	var big := []
	var pt := SphereShape3D.new()
	pt.radius = 0.05
	for r in rocks:
		var n: Node3D = r[0]
		var bb: AABB = r[1]
		var c := n.global_position
		var gy := c.y
		var hgt := bb.end.y - gy
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = pt
		q.collision_mask = 1
		q.transform = Transform3D(Basis.IDENTITY, Vector3(c.x, gy + minf(0.25, hgt * 0.5), c.z))
		if space.intersect_shape(q, 4).filter(func(h): return (h["collider"] as Node).is_ancestor_of(n) or n.is_ancestor_of(h["collider"])).is_empty():
			hollow += 1
		var half := minf(bb.size.x, bb.size.z) / 2.0
		if half > 0.75:
			var np := NavigationServer3D.map_get_closest_point(nmap, Vector3(c.x, gy, c.z))
			if Vector2(np.x - c.x, np.z - c.z).length() < half * 0.35 and absf(np.y - gy) < 0.5:
				nav_in += 1
				out("nav inside %s at %s (h %.1f, half %.1f): path point %s" % [n.get_meta("model", ""), c.snapped(Vector3.ONE * 0.1), hgt, half, np.snapped(Vector3.ONE * 0.01)])
		if hgt > 0.7 and half > 0.45:
			big.append(r)
	big.sort_custom(func(a, b): return a[1].size.x * a[1].size.z > b[1].size.x * b[1].size.z)
	var walked := 0
	var bad := 0
	for r in big.slice(0, 12):
		var n: Node3D = r[0]
		var bb: AABB = r[1]
		var c := Vector3(n.global_position.x, n.global_position.y, n.global_position.z)
		var reach := maxf(bb.size.x, bb.size.z) / 2.0 + 1.2
		var start := Vector3.ZERO
		var found := false
		for k in 8:
			var a := TAU * k / 8.0
			var s0 := c + Vector3(sin(a), 0, cos(a)) * reach
			var q2 := PhysicsShapeQueryParameters3D.new()
			var cap := CapsuleShape3D.new()
			cap.radius = 0.4
			cap.height = 1.8
			q2.shape = cap
			q2.collision_mask = 1 | 64 | 128
			q2.transform = Transform3D(Basis.IDENTITY, s0 + Vector3(0, 1.0, 0))
			if space.intersect_shape(q2, 1).is_empty():
				start = s0
				found = true
				break
		if not found:
			continue
		var d := (c - start)
		d.y = 0
		d = d.normalized()
		p.global_position = start + Vector3(0, 0.1, 0)
		p.rotation.y = atan2(-d.x, -d.z)
		p.velocity = Vector3.ZERO
		for f in 10: await get_tree().physics_frame
		Input.action_press("move_forward")
		# the stone's visible surface: its vertices from the knee to the head
		var vs := PackedVector3Array()
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			var gx: Transform3D = (mi as MeshInstance3D).global_transform
			for v in (mi as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
				var w: Vector3 = gx * v
				if w.y > c.y + 0.2 and w.y < c.y + 1.6:
					vs.append(w)
		var overlap := 0     # frames the merc's body (a bit slimmer than his own) was in the stone
		var deep := 0.0      # how far the merc's body went into the stone he can see
		for f in 150:
			await get_tree().physics_frame
			var pc: Vector3 = p.global_position
			var to := Vector2(pc.x - c.x, pc.z - c.z)
			if to.length() < 0.01 or vs.is_empty():
				deep = 9.0
				continue
			var dir2 := to.normalized()
			var ext := 0.0
			for w in vs:
				ext = maxf(ext, Vector2(w.x - c.x, w.z - c.z).dot(dir2))
			deep = maxf(deep, ext + 0.35 - to.length())
			var qc := PhysicsShapeQueryParameters3D.new()
			var cap2 := CapsuleShape3D.new()
			cap2.radius = 0.3
			cap2.height = 1.6
			qc.shape = cap2
			qc.collision_mask = 1
			qc.transform = Transform3D(Basis.IDENTITY, pc + Vector3(0, 0.9, 0))
			for h in space.intersect_shape(qc, 6):
				if n.is_ancestor_of(h["collider"]):
					overlap += 1
		Input.action_release("move_forward")
		for f in 5: await get_tree().physics_frame
		walked += 1
		if overlap > 0:
			bad += 1
		out("rock %s at %s: overlap %d frames, visual depth %.2f m" % [n.get_meta("model", ""), c.snapped(Vector3.ONE * 0.1), overlap, deep])
		if walked == 1 and DisplayServer.get_name() != "headless":
			await get_tree().create_timer(0.3).timeout
			get_viewport().get_texture().get_image().save_png("user://rock_wall.png")
	out("RESULT rocktest %d stones, %d hollow, %d nav inside, walked %d, %d bad" % [rocks.size(), hollow, nav_in, walked, bad])
	get_tree().quit()

## 0.61: what stops a bullet is what you see. Every prop model on the map: rays from all round
## at it; a "phantom" is a ray stopped by the collision more than 15 cm before the visible
## surface (or with nothing visible behind it at all). The visible surface is a temporary copy
## of the meshes on a layer of its own.
func _hitbox(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	for a in m().aliens():
		a.set_physics_process(false)
	var props := []
	for n in m().find_children("*", "Node3D", true, false):
		var mn := String(n.get_meta("model", ""))
		if (mn.begins_with("v_") or mn.begins_with("mars_")) and not mn in ["v_house_roof", "v_window"] and not n.has_meta("nocol") \
				and not n.find_children("*", "CollisionShape3D", true, false).is_empty():
			props.append(n)
	var vb := StaticBody3D.new()
	vb.collision_layer = 1 << 20
	vb.collision_mask = 0
	m().add_child(vb)
	for n in props:
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			if not (mi as MeshInstance3D).is_visible_in_tree():
				continue
			var sh: ConcavePolygonShape3D = (mi as MeshInstance3D).mesh.create_trimesh_shape()
			if sh == null:
				continue
			sh.backface_collision = true
			var cs := CollisionShape3D.new()
			cs.shape = sh
			vb.add_child(cs)
			cs.global_transform = (mi as MeshInstance3D).global_transform
	for f in 3: await get_tree().physics_frame
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var per := {}
	var rays := 0
	var ph := 0
	for n in props:
		var mn := String(n.get_meta("model", ""))
		var bb := AABB()
		var first := true
		for mi in n.find_children("*", "MeshInstance3D", true, false):
			var b: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
			bb = b if first else bb.merge(b)
			first = false
		var c := bb.get_center()
		var rad := Vector2(bb.size.x, bb.size.z).length() / 2.0 + 0.6
		for k in 12:
			var a := TAU * k / 12.0
			for hy in [0.25, 0.6, 1.0, 1.4]:
				var y: float = n.global_position.y + hy
				if y > bb.end.y:
					continue
				var from := Vector3(c.x + sin(a) * rad, y, c.z + cos(a) * rad)
				var to := Vector3(c.x - sin(a) * rad, y, c.z - cos(a) * rad)
				var q := PhysicsRayQueryParameters3D.create(from, to, Game.WORLD)
				var hc := space.intersect_ray(q)
				if hc.is_empty() or not (n.is_ancestor_of(hc["collider"])):
					continue
				var qv := PhysicsRayQueryParameters3D.create(from, to, 1 << 20)
				var hv := space.intersect_ray(qv)
				rays += 1
				if not per.has(mn):
					per[mn] = [0, 0]
				per[mn][0] += 1
				var gap := 9.0 if hv.is_empty() else (Vector3(hv["position"]) - from).length() - (Vector3(hc["position"]) - from).length()
				if gap > 0.15:
					ph += 1
					per[mn][1] += 1
	for mn in per:
		if per[mn][1] * 5 > per[mn][0]:
			out("hitbox %s: %d of %d rays stopped in thin air" % [mn, per[mn][1], per[mn][0]])
	vb.queue_free()
	out("RESULT hitbox %d props, %d rays, phantom %.1f %%" % [props.size(), rays, 100.0 * ph / maxf(rays, 1)])
	get_tree().quit()

## Rescue spots: a person standing there must fit - nothing solid in the body, no roof through the head.
func _vipcheck(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().go:
		return
	step = 1
	await get_tree().physics_frame
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.25
	cap.height = 1.6
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.collision_mask = 1 | 64 | 128
	var roofs := []
	for mi in m().find_children("*", "MeshInstance3D", true, false):
		var n := String(mi.name).to_lower() + String(mi.get_parent().name).to_lower()
		if "roof" in n and mi.is_visible_in_tree():
			var bb0: AABB = (mi as MeshInstance3D).global_transform * (mi as MeshInstance3D).get_aabb()
			# the eaves are at the roof's origin (a downpipe may hang lower, that is not the roof)
			var eaves: float = (mi.get_parent() as Node3D).global_position.y - 0.3 if mi.get_parent() is Node3D else bb0.position.y
			if bb0.position.y < eaves:
				bb0 = AABB(Vector3(bb0.position.x, eaves, bb0.position.z), Vector3(bb0.size.x, bb0.end.y - eaves, bb0.size.z))
			roofs.append(bb0)
	var bad := 0
	var spots: Array = m().map.get("vip_spots", [])
	var nm: RID = p.get_world_3d().navigation_map
	for sp0 in spots:
		var errs := []
		# (as the game does at spawn: onto the nearest walkable ground)
		var sp: Vector3 = sp0
		var snap := NavigationServer3D.map_get_closest_point(nm, sp0)
		if snap.distance_to(sp0) < 3.0:
			sp = snap + Vector3(0, 0.3, 0)
		sp = m().free_spot(sp)
		q.transform = Transform3D(Basis(), (sp as Vector3) + Vector3(0, 0.65, 0))   # (sp is 0.3 above the floor)
		for h in space.intersect_shape(q, 4):
			var cn: Node = h["collider"]
			var sz := ""
			for ch in cn.get_children():
				if ch is CollisionShape3D and (ch as CollisionShape3D).shape is BoxShape3D:
					sz = str(((ch as CollisionShape3D).shape as BoxShape3D).size)
			errs.append("v těle: %s %s @%s" % [cn.name, sz, str(snapped((cn as Node3D).global_position, Vector3(0.1, 0.1, 0.1)))])
		for rb in roofs:
			var bb: AABB = rb
			# standing at the eaves' height or higher, inside the roof's footprint: in the roof
			var inside := Rect2(bb.position.x + 0.2, bb.position.z + 0.2, bb.size.x - 0.4, bb.size.z - 0.4).has_point(Vector2(sp.x, sp.z))
			if inside and sp.y > bb.position.y - 0.4 and sp.y < bb.end.y:
				errs.append("hlava ve střeše")
				break
		if not errs.is_empty():
			bad += 1
			out("[VIP] %s: %s" % [str(snapped(sp, Vector3(0.1, 0.1, 0.1))), errs])
	out("RESULT vipcheck %d spots, %d bad" % [spots.size(), bad])
	get_tree().quit()

## A Levit shot out of the air falls to the ground (and does not hang up there).
func _airdeath(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	p.set_physics_process(false)
	p.hp = 5000.0
	var lv: Node = null
	for a in m().aliens():
		if String(a.race).begins_with("levit"):
			lv = a
			break
	if lv == null:
		out("RESULT airdeath no levit"); get_tree().quit(); return
	lv._jet_to(lv.global_position + Vector3(30, 0, 0))
	await get_tree().create_timer(1.2).timeout
	var y0: float = lv.global_position.y
	lv.damage(9999.0, lv.global_position + Vector3(0, 0, 3), p)
	for k in 8:
		await get_tree().create_timer(0.5).timeout
		out("  y %.2f vel %.2f floor %s flying %s airborne %s" % [lv.global_position.y, lv.velocity.y, lv.is_on_floor(), lv.flying, lv.airborne])
	var q := PhysicsRayQueryParameters3D.create(lv.global_position + Vector3.UP * 0.5, lv.global_position + Vector3.DOWN * 40.0, 1)
	var hit: Dictionary = lv.get_world_3d().direct_space_state.intersect_ray(q)
	var gap: float = lv.global_position.y - (hit.position.y if not hit.is_empty() else 0.0)
	out("levit died at y %.1f, 4 s later %.1f above the ground (dead %s)" % [y0, gap, lv.dead])
	out("RESULT airdeath %s" % ("ok" if gap < 0.6 else "VISÍ"))
	get_tree().quit()

## Solo helper drone: it is there, it heals to half, it brings the man back once - and only once;
## the aliens do not notice anybody by the ship in the first moments.
func _dronetest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	m().hud.inventory_open = false
	for a in m().aliens():
		a.set_physics_process(false)
	await get_tree().create_timer(1.0).timeout
	var d: Node = m().guard_drone
	out("drone %s solo %s safe-at-ship %s" % [d != null, m().solo(), m().landing_safe(p)])
	# a look at it from the side
	var cam := Camera3D.new()
	m().add_child(cam)
	cam.global_position = p.global_position + p.global_transform.basis * Vector3(2.2, 2.3, -1.6)
	cam.look_at(d.global_position if d else p.global_position + Vector3.UP * 2.0)
	cam.make_current()
	for f in 20: await get_tree().process_frame
	if DisplayServer.get_name() != "headless":
		get_viewport().get_texture().get_image().save_png("user://drone_0.png")
	cam.queue_free()
	p.cam.make_current()
	p.hp = 3.0
	await get_tree().create_timer(4.0).timeout
	out("heal 3 -> %.1f (cap %.1f)" % [p.hp, p.max_hp * 0.5])
	p.hp = 0.0
	p.downed = true
	# (0.60) an alien standing over him: the drone waits; once it is gone, smoke + stimulant
	var al: Node3D = null
	for a in m().aliens():
		if not a.dead:
			al = a
			break
	var keep_at := Vector3.ZERO
	if al:
		keep_at = al.global_position
		al.global_position = p.global_position + Vector3(3.0, 0.0, 0.0)
		await get_tree().create_timer(5.0).timeout
		out("alien near: downed %s (waits) charge %d" % [p.downed, d.charge])
		al.global_position = keep_at
	var smokes0: int = m().smokes.size()
	await get_tree().create_timer(5.0).timeout
	out("first fall: downed %s hp %.1f finished %s charge %d" % [p.downed, p.hp, m().finished, d.charge])
	out("cover: smoke %s stim %s react %.2f" % [m().smokes.size() > smokes0, m().t < p.stim_until, al.react if al else -9.0])
	var hp0: float = p.hp
	p.hurt(10.0, p.global_position + Vector3(0, 1, 5))
	out("stim hit 10 -> lost %.1f" % (hp0 - p.hp))
	p.hp = 0.0
	p.downed = true
	await get_tree().create_timer(3.0).timeout
	out("second fall: finished %s" % m().finished)
	out("RESULT dronetest")
	get_tree().quit()

## The sound of every kind of place: what plays as wind, what as the bed, whether animals call.
## Rules: indoors (our base, the alien base) no wind, no crickets, no owls; Mars and snow no
## crickets; outdoor missions have their wind.
func _soundcheck(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().go:
		return
	step = 1
	var keep_params: Dictionary = Net.mission_params
	var keep_terr = m().map.get("terrain", "")
	var outdoor := ["wind", "wind_forest", "mountain", "polar", "mars", "night_silence", "night_field", "town_night", "industrial"]
	var cases := [
		["základna (procházka)", {"type": "home", "base": []}, "base"],
		["útok na základnu", {"type": "base", "base": [], "biome": "base"}, "base"],
		["obrana (rychlá mise)", {"type": "base", "biome": "base"}, "temperate"],
		["základna vetřelců", {"type": "alienbase", "biome": "alienbase"}, "alienbase"],
		["statek", {"type": "crash", "biome": "farm"}, "temperate"],
		["městečko", {"type": "terror", "biome": "town"}, "temperate"],
		["les", {"type": "landed", "biome": "forest"}, "temperate"],
		["hory se sněhem", {"type": "rescue", "biome": "mountain"}, "snow"],
		["průmysl", {"type": "sabotage", "biome": "industrial"}, "temperate"],
		["poušť", {"type": "landed", "biome": "desert"}, "desert"],
		["polár", {"type": "sabotage", "biome": "polar"}, "snow"],
		["Mars", {"type": "mars", "biome": "mars"}, "mars"],
	]
	var bad := 0
	for c in cases:
		Net.mission_params = c[1]
		m().map["terrain"] = c[2]
		var wind: String = m()._wind_name()
		var bed: String = m()._ambient_bed()
		var crit: bool = m().critters_here()
		var inside: bool = m().indoor() or String(c[1]["type"]) == "alienbase"
		var errs := []
		if inside and wind in outdoor and wind != "base_interior": errs.append("venkovní vítr uvnitř")
		if inside and bed in ["night_field", "town_night"]: errs.append("cvrčci/město uvnitř")
		if inside and crit: errs.append("zvířata uvnitř")
		if c[2] in ["mars", "snow"] and bed == "night_field": errs.append("cvrčci na sněhu/Marsu")
		if c[2] == "mars" and crit: errs.append("zvířata na Marsu")
		if not inside and wind == "base_interior": errs.append("venku hučí základna")
		for snd in [wind, bed]:
			if snd != "" and not ResourceLoader.exists("res://assets/sounds/%s.wav" % snd): errs.append("chybí zvuk " + snd)
		if not errs.is_empty(): bad += 1
		out("[SND] %-22s vítr=%-14s podklad=%-14s zvířata=%s %s" % [c[0], wind, bed if bed != "" else "-", "ano" if crit else "ne", ("CHYBA: " + ", ".join(errs)) if not errs.is_empty() else "ok"])
	# every sound the weapons, footsteps and cries of the aliens ask for must be there
	var AL = load("res://scripts/alien.gd")
	var names := {}
	for id in Game.ITEMS:
		if Game.ITEMS[id].has("sound"): names[String(Game.ITEMS[id]["sound"])] = "zbraň " + id
	for r in AL.STEPS:
		var st: String = AL.STEPS[r][0]
		names[{"step_alien": "step_alien0", "surface": "step_dirt0"}.get(st, st)] = "kroky " + r
	for r in AL.HURT: names[String(AL.HURT[r][0])] = "zásah " + r
	names["ufo_door"] = "dveře UFO"
	# (0.65) dopady kulek, průlety a hlášky vojáků / civilistů (Ariho zvuky z 26. 11. 2026)
	for k in ["concrete", "metal", "dirt", "wood", "flesh", "alien", "alien_big"]:
		for i in int(Game.VARIANTS["impact_" + k]): names["impact_%s_%d" % [k, i]] = "dopad kulky"
	for i in int(Game.VARIANTS["bullet_whiz"]): names["bullet_whiz_%d" % i] = "průlet kulky"
	for k in ["jestetan_hurt", "jestetan_death", "bijec_hurt", "bijec_death"]:
		for i in int(Game.VARIANTS[k]): names["%s_%d" % [k, i]] = "hlas vetřelce"
	names["plasma_flyby"] = "průlet plazmy"
	for sx in ["male", "female"]:
		for l in ["reload", "contact", "grenade", "hit", "kill", "help"]: names["merc_%s_%s" % [l, sx]] = "hláška vojáka"
		for l in ["help", "here", "thanks", "cry"]: names["civ_%s_%s" % [l, sx]] = "hláška civilisty"
	# (0.72.9) hlasy na výběr: má-li hlas nahrávky, musí je mít ke každé hlášce
	for sx in ["male", "female"]:
		for v in 4:
			var lines := {"merc": ["reload", "contact", "grenade", "hit", "kill", "help"], "civ": ["help", "here", "thanks", "cry"]}
			for who in lines:
				var have: Array = lines[who].filter(func(l): return Game._takes("%s_%s_%s_v%d" % [who, l, sx, v]) > 0)
				if have.size() > 0 and have.size() < lines[who].size():
					bad += 1
					out("[SND] CHYBA: hlas %s %s v%d má jen hlášky %s" % [who, sx, v, have])
	# impact_kind: povrchy z mapy musí dát známý dopad
	for sf in Game.TEX_SURFACE.values():
		if not Game.IMPACT_SURF.has(sf):
			bad += 1
			out("[SND] CHYBA: povrch %s nemá zvuk dopadu" % sf)
	for n in names:
		var f: String = Game.PITCHED[n][0] if Game.PITCHED.has(n) else n
		if Game.VARIANTS.has(f): f = "%s_0" % f
		if f in ["laser_cannon", "laser_mg", "plasma_mg"]: continue      # (made in player._shot_fx)
		if not ResourceLoader.exists("res://assets/sounds/%s.wav" % f):
			bad += 1
			out("[SND] CHYBA: chybí zvuk %s (%s)" % [f, names[n]])
	out("[SND] zbraně, kroky a zásahy vetřelců: %d zvuků zkontrolováno" % names.size())
	Net.mission_params = keep_params
	m().map["terrain"] = keep_terr
	out("RESULT soundcheck %d chyb" % bad)
	get_tree().quit()

## Camouflage: a mercenary in each pattern in front of the camera (and the hands in view).
func _camoshot(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	m().hud.inventory_open = false
	p.set_physics_process(false)
	p.hp = 5000.0
	var cam: Camera3D = p.cam
	for sch in ["woodland", "desert", "snow", "urban", "mars", "night"]:
		Game.camo = sch
		var row := Node3D.new()
		m().add_child(row)
		var fwd := -cam.global_transform.basis.z
		fwd.y = 0
		fwd = fwd.normalized()
		var side := fwd.cross(Vector3.UP)
		for k in 2:
			var mm: Node3D = Game.model("merc")
			Game.apply_look(mm, Game.merc.get("look", {}))
			row.add_child(mm)
			mm.global_position = p.global_position + fwd * 2.6 + side * (k - 0.5) * 1.1 - Vector3(0, 0.0, 0)
			mm.look_at(p.global_position, Vector3.UP)
			mm.rotate_y(PI if k == 0 else PI * 0.6)
		for f in 12: await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("user://camo_%s.png" % sch)
		row.queue_free()
	out("RESULT camoshot")
	get_tree().quit()

## 0.57 facelift: soldiers in the new clothes (front and back), the hands in view with bare arms,
## and the check that the looks did not touch the skeleton (same bones as the afk movements and the grips).
## Pictures user://vzhled_*.png.  Run: --autotest=lookshot
func _lookshot(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	m().hud.inventory_open = false
	p.set_physics_process(false)
	p.hp = 5000.0
	var bad := 0
	# the skeleton: exactly the bones the movements (afk, Mixamo) and the weapon anchors use
	var want := ["root", "hips", "spine", "neck", "head", "thigh.L", "shin.L", "upperarm.L", "forearm.L", "hand.L",
		"thigh.R", "shin.R", "upperarm.R", "forearm.R", "hand.R"]
	var probe: Node3D = Game.model("merc")
	var sk: Skeleton3D = probe.find_child("Skeleton3D", true, false)
	var have := []
	for i in sk.get_bone_count():
		have.append(sk.get_bone_name(i))
	for b in want:
		if not b in have:
			bad += 1
			out("[LOOK] CHYBA: chybí kost " + b)
	if have.size() != want.size():
		bad += 1
		out("[LOOK] CHYBA: kostí je %d (má být %d): %s" % [have.size(), want.size(), have])
	var pieces := 0
	for mi in probe.find_children("*", "MeshInstance3D", true, false):
		if String(mi.name).begins_with("Look_") or String(mi.name).begins_with("Gear_"):
			pieces += 1
	for need in ["Look_TopJacket", "Look_TopRolled", "Look_TopTee", "Look_TopTank", "Look_VestHarness", "Look_VestCarrier",
			"Look_VestRig", "Gear_Beret", "Gear_Boonie", "Gear_Bandana", "Gear_Headset", "Look_Flag_cz", "Look_TatSkull", "Look_PaintFull",
			"Look_TopCutoff", "Look_VestBandolier", "Look_VestWeb", "Look_GlassAviator", "Gear_Headband"]:
		if probe.find_child(need, true, false) == null:
			bad += 1
			out("[LOOK] CHYBA: v merc.glb chybí díl " + need)
	for ti in range(6, Game.TATTOOS.size()):         # 0.72: nová tetování (Look_Tat_<id>)
		if probe.find_child("Look_Tat_" + str(Game.TATTOOS[ti][0]), true, false) == null:
			bad += 1
			out("[LOOK] CHYBA: v merc.glb chybí tetování Look_Tat_" + str(Game.TATTOOS[ti][0]))
	probe.free()
	out("[LOOK] kosti %d, dílů vzhledu a výstroje %d" % [have.size(), pieces])
	var looks := [
		{"top": 0, "vest": 0, "pants": 0, "headgear": 3, "beret_color": 0, "flag": "cz", "hair": "short"},
		{"top": 1, "vest": 1, "pants": 1, "headgear": 3, "beret_color": 1, "tattoo": 1, "paint": 2, "glasses": 1, "hair": "buzz", "beard": 1},
		{"top": 2, "vest": 2, "pants": 2, "headgear": 4, "tattoo": 5, "paint": 4, "neck": 3, "flag": "gb", "hair": "none", "skin": 3},
		{"top": 3, "vest": 0, "pants": 3, "headgear": 5, "beret_color": 2, "tattoo": 4, "paint": 3, "mouth": 1, "hair": "mohawk", "beard": 4},
		{"female": true, "top": 3, "vest": 3, "pants": 1, "headgear": 6, "tattoo": 3, "glasses": 2, "neck": 2, "hair": "pony", "hair_color": 4},
		{"female": true, "top": 2, "vest": 1, "pants": 0, "headgear": 3, "beret_color": 3, "paint": 1, "neck": 1, "flag": "us", "hair": "bun"},
	]
	var cam: Camera3D = p.cam
	var fwd := -cam.global_transform.basis.z
	fwd.y = 0
	fwd = fwd.normalized()
	var side := fwd.cross(Vector3.UP)
	for sch in ["", "desert"]:
		Game.camo = sch
		for turn in [0, 1]:
			var row := Node3D.new()
			m().add_child(row)
			for k in looks.size():
				var mm: Node3D = Game.model("merc")
				Game.apply_look(mm, looks[k])
				row.add_child(mm)
				mm.global_position = p.global_position + fwd * 4.2 + side * (k - (looks.size() - 1) / 2.0) * 0.85 + Vector3(0, -1.0, 0)
				mm.look_at(p.global_position - Vector3(0, 1.0, 0), Vector3.UP)
				mm.rotate_y(0.0 if turn == 0 else PI)
			for f in 12: await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png("user://vzhled_%s_%s.png" % [sch if sch != "" else "zakladna", "zepredu" if turn == 0 else "zezadu"])
			row.queue_free()
	# 0.72: every new tattoo close up from the right side (T-shirt), own camera high above the map:
	# user://vzhled_tetovani_<id>.png
	var hidden_ui: Array = []
	for cl in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if cl.visible:
			cl.visible = false
			hidden_ui.append(cl)
	var stage := Node3D.new()
	m().add_child(stage)
	stage.global_position = p.global_position + Vector3(0, 60, 0)
	var tcam := Camera3D.new()
	tcam.fov = 40
	stage.add_child(tcam)
	var lamp := DirectionalLight3D.new()
	stage.add_child(lamp)
	lamp.look_at_from_position(Vector3.ZERO, Vector3(1, -0.6, -0.4), Vector3.UP)
	lamp.light_energy = 1.4
	for ti in range(6, Game.TATTOOS.size()):
		var tid := str(Game.TATTOOS[ti][0])
		var mm: Node3D = Game.model("merc")
		Game.apply_look(mm, {"top": 2, "vest": 3, "tattoo": ti, "skin": 1})
		stage.add_child(mm)
		var on := 0
		for mi in mm.find_children("Look_Tat*", "MeshInstance3D", true, false):
			on += int(mi.visible)
		if on != 1:
			bad += 1
			out("[LOOK] CHYBA: tetování %s ukazuje %d dílů" % [tid, on])
		var tm := mm.find_child("Look_Tat_" + tid, true, false) as MeshInstance3D
		if tm != null:
			var c: Vector3 = tm.global_transform * tm.get_aabb().get_center()
			var out_dir: Vector3 = -mm.global_transform.basis.x.normalized()
			tcam.look_at_from_position(c + out_dir * 0.42 + Vector3(0, 0.02, 0), c, Vector3.UP)
			tcam.current = true
		for f in 6: await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("user://vzhled_tetovani_%s.png" % tid)
		mm.free()
	stage.queue_free()
	for cl in hidden_ui:
		cl.visible = true
	cam.current = true
	# the hands in view: each top once (the sleeve turns to skin on bare arms; the grips do not move)
	for k in 4:
		p.merc["look"] = {"top": k, "skin": 2}
		p._shown = ""
		p._show_items("rifle", "", "")
		for f in 8: await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("user://vzhled_ruce_%d.png" % k)
	Game.camo = ""
	out("RESULT lookshot %d chyb" % bad)
	get_tree().quit()

## 0.72.7: the ready-made squad (Game.SQUAD) - all together and each one close up, on an own stage
## (own world, the creator's light and stance tp_npc_idle when it is there).
## Pictures user://parta_spolu_<zepredu|zezadu>.png, user://parta_<n>.png.  Run: --autotest=squadshot
func _squadshot(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	p.set_physics_process(false)
	p.hp = 5000.0
	var bad := 0
	for cl in get_tree().root.find_children("*", "CanvasLayer", true, false):
		cl.visible = false
	var vp := SubViewport.new()
	vp.size = Vector2i(1600, 900)
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.043, 0.055, 0.071)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.55, 0.65)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.3
	sun.rotation = Vector3(-0.6, 0.6 + PI, 0)
	sun.shadow_enabled = true
	vp.add_child(sun)
	var floor_ := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(30, 30)
	floor_.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.09, 0.1, 0.11)
	floor_.material_override = fm
	vp.add_child(floor_)
	var cam := Camera3D.new()
	cam.fov = 30
	vp.add_child(cam)
	cam.current = true
	var clip: Dictionary = {}
	for id in ["tp_npc_idle", "tp_atease_vse"]:
		clip = AnimClips.get_clip(id)
		if not clip.is_empty():
			break
	var n: int = Game.SQUAD.size()
	var men: Array = []
	for k in n:
		var mm: Node3D = Game.model("merc")
		mm.scale = Vector3(-1, 1, 1)
		vp.add_child(mm)
		for mi in mm.find_children("Gear_*", "MeshInstance3D", true, false):
			if not String(mi.name) in ["Gear_Helmet", "Gear_Cap", "Gear_Torch"]:
				mi.visible = String(mi.name) in ["Gear_Belt0", "Gear_Belt1", "Gear_Holster"]
		Game.apply_look(mm, Game.SQUAD[k]["look"])
		mm.position = Vector3(-(k - (n - 1) / 2.0) * 0.95, 0, abs(k - (n - 1) / 2.0) * 0.25)
		var an: AnimationPlayer = mm.find_child("AnimationPlayer", true, false)
		var sk: Skeleton3D = mm.find_child("Skeleton3D", true, false)
		if an:
			an.stop()
		if not clip.is_empty() and sk:
			var t := 0.3 + 0.37 * k
			var po := AnimClips.pose(clip, fmod(t, maxf(0.2, float(clip.get("delka", 1.0)) - 0.1)))
			for bn in po:
				var i := sk.find_bone(bn)
				if i >= 0:
					sk.set_bone_pose_rotation(i, sk.get_bone_rest(i).basis.get_rotation_quaternion() * Quaternion.from_euler(po[bn]))
		elif an:
			an.play("idle")
		men.append(mm)
		if String(Game.SQUAD[k]["name"]).find("„") < 0:
			bad += 1
	out("[SQUAD] postoj: %s" % ("afk" if not clip.is_empty() else "idle z modelu"))
	for turn in [0, 1]:
		var z := -8.2 if turn == 0 else 8.2
		cam.look_at_from_position(Vector3(0, 1.25, z), Vector3(0, 0.92, 0), Vector3.UP)
		for f in 10: await get_tree().process_frame
		vp.get_texture().get_image().save_png("user://parta_spolu_%s.png" % ("zepredu" if turn == 0 else "zezadu"))
	vp.size = Vector2i(900, 1100)
	cam.fov = 28
	for k in n:
		var mm: Node3D = men[k]
		for o in men:
			o.visible = o == mm
		var c: Vector3 = mm.position + Vector3(0, 1.05, 0)
		cam.look_at_from_position(c + Vector3(-0.9, 0.25, -3.3), c, Vector3.UP)
		for f in 8: await get_tree().process_frame
		vp.get_texture().get_image().save_png("user://parta_%d.png" % (k + 1))
		cam.look_at_from_position(c + Vector3(-0.25, 0.62, -1.15), c + Vector3(0, 0.6, 0), Vector3.UP)
		for f in 6: await get_tree().process_frame
		vp.get_texture().get_image().save_png("user://parta_%d_tvar.png" % (k + 1))
	# the name generator: some names have a nickname, none is empty
	var r := RandomNumberGenerator.new()
	r.seed = 7
	var nick := 0
	for i in 400:
		var nm := Game.random_name(i % 3 == 0, r)
		if nm.strip_edges() == "":
			bad += 1
		if nm.find("„") >= 0:
			nick += 1
	if nick < 50 or nick > 160:
		bad += 1
	out("RESULT squadshot %d clenu, prezdivek %d/400, %d chyb" % [n, nick, bad])
	get_tree().quit()

## Can a man walk through? Every door opened, every base doorway: a player-sized capsule swept
## from 0.9 m before to 0.9 m behind; anything it bumps into is reported (with the culprit's name).
func _passcheck(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().go:
		return
	step = 1
	p.set_physics_process(false)
	p.global_position = Vector3(0, -50, 0)
	for a in m().aliens():
		a.set_physics_process(false)       # (nobody shoves a door while we measure)
	await get_tree().create_timer(1.0).timeout
	var ways: Array = []
	for i in m().doors.size():
		var d: Dictionary = m().doors[i]
		m()._swing(d, 1.0, true)
		ways.append({"c": d["c"], "n": Vector3(0, 0, 1).rotated(Vector3.UP, float(d["base"])), "what": "dveře %d" % i, "w": float(m().map["doors"][i]["w"])})
	for ps in m().map.get("passages", []):
		ways.append({"c": ps["c"], "n": ps["n"], "what": "průchod", "w": 2.4})
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.33
	cap.height = 1.7
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.collision_mask = 1 | 64 | 128
	var bad := 0
	for wy in ways:
		var c: Vector3 = wy["c"]
		var nrm: Vector3 = wy["n"]
		var side := nrm.cross(Vector3.UP)
		var ok := false
		var hits := {}
		# a man can sidestep: try the middle and a little to each side
		for off in [0.0, -0.2, 0.2, -0.4, 0.4]:
			if absf(off) > float(wy["w"]) / 2.0 - 0.3:
				continue
			var clear := true
			for k in 10:
				var t := -0.9 + k * 0.2
				q.transform = Transform3D(Basis(), c + nrm * t + side * off + Vector3(0, 0.25 + 0.85 + 0.05, 0))
				var r := space.intersect_shape(q, 4)
				if not r.is_empty():
					clear = false
					for h in r:
						var o: Object = h["collider"]
						var nm := String(o.name)
						if o is Node and (o as Node).get_parent(): nm += "<" + String((o as Node).get_parent().name) + ("[%s]" % (o as Node).get_parent().get_meta("model") if (o as Node).get_parent().has_meta("model") else "")
						for ch in (o as Node).get_children(): nm += "," + String(ch.name)
						if o is Node and (o as Node).get_child_count() > 0 and (o as Node).get_child(-1) is MeshInstance3D:
							var mi: MeshInstance3D = (o as Node).get_child(-1)
							if mi.mesh is BoxMesh: nm += " box%s" % str((mi.mesh as BoxMesh).size)
						hits[nm + " @" + str(snapped((o as Node3D).global_position, Vector3(0.1, 0.1, 0.1)))] = true
					break
			if clear:
				ok = true
				break
		if not ok:
			bad += 1
			out("BLOCKED %s at %s: %s" % [wy["what"], str(snapped(c, Vector3(0.1, 0.1, 0.1))), hits.keys()])
			if String(wy["what"]).begins_with("dveře"):
				var di := int(String(wy["what"]).substr(6))
				var dd: Dictionary = m().doors[di]
				out("   door: base %.2f now %.2f pivot %s spec %s" % [float(dd["base"]), (dd["pivot"] as Node3D).rotation.y, str(snapped((dd["pivot"] as Node3D).global_position, Vector3(0.1, 0.1, 0.1))), str(m().map["doors"][di])])
	out("RESULT passcheck %d ways, %d blocked" % [ways.size(), bad])
	get_tree().quit()

## 0.60 blast doors of the base: E shuts one (it blocks a ray through the doorway), a grey at it
## pries it open in about BLAST_PRY s, a Bijec twice as fast; E by a dropped item still shuts it.
## (0.7x) The transport's ramp: shut in the prep inside the ship, down once everyone is ready.
## Run with --prep=1 (otherwise the autotest skips the prep). --tr=heli for the Čáp.
func _rampcheck(p: Node) -> void:
	var ship: Node = m()._ship_ramp()
	if step == 0 and t > 0.5:
		if ship == null:
			out("RESULT rampcheck FAIL no ramp"); get_tree().quit(); return
		var r: Node3D = ship.find_child("Ramp", true, false)
		set_meta("shut", r.rotation.x)
		out("ship %s ramp in prep %.2f rams %s" % [ship.get_meta("model", "?"), r.rotation.x, ship.find_child("RampRams", true, false).visible if ship.find_child("RampRams", true, false) else "-"])
		step = 1
	if step == 1:
		_skip_brief()
		if m().started():
			step = 2
			set_meta("t_open", t)
	if step == 2 and t > float(get_meta("t_open")) + 2.5:
		var r: Node3D = ship.find_child("Ramp", true, false)
		var shut: float = get_meta("shut")
		out("RESULT rampcheck shut %s open %s (%.2f -> %.2f)" % [absf(shut - Game.RAMP_SHUT) < 0.01, absf(r.rotation.x) < 0.01, shut, r.rotation.x])
		get_tree().quit()

func _blastdoor(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().go:
		return
	step = 1
	p.set_meta("ghost", true)
	p.hp = 5000.0
	for a in m().aliens():
		a.queue_free()
	var bl: Array = m().doors.filter(func(d): return d.has("slide"))
	out("blast doors %d (of %d), open at start %d" % [bl.size(), m().doors.size(), bl.filter(func(d): return d["open"]).size()])
	if bl.is_empty():
		out("RESULT blastdoor FAIL no doors"); get_tree().quit(); return
	var d: Dictionary = bl[0]
	var i: int = m().doors.find(d)
	var c: Vector3 = d["c"]
	var nrm := Vector3(0, 0, 1).rotated(Vector3.UP, float(d["base"]))
	# a dropped item between the player and the door: E still shuts it (the door is nearer)
	p.global_position = c + nrm * 0.9 + Vector3(0, 0.1, 0)
	m().drop_item({"id": "medkit"}, c + nrm * 2.4)
	await get_tree().create_timer(0.5).timeout
	var first: bool = p._door_first()
	m().use_door(i, p.global_position)
	await get_tree().create_timer(1.2).timeout
	var ray := PhysicsRayQueryParameters3D.create(c + nrm * 1.5 + Vector3(0, 1.2, 0), c - nrm * 1.5 + Vector3(0, 1.2, 0), 64)
	var hit: Dictionary = p.get_world_3d().direct_space_state.intersect_ray(ray)
	var blocks: bool = not hit.is_empty() and hit["collider"] == d["body"]
	out("shut %s blocks %s door_first %s" % [not d["open"], blocks, first])
	if DisplayServer.get_name() != "headless":
		p.global_position = c + nrm * 3.0 + Vector3(0, 0.3, 0)
		p.light_on = true
		_aim_at(p, c + Vector3(0, 1.2, 0))
		for f in 20: await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("user://blast_0.png")
		m().use_door(i, p.global_position)
		await get_tree().create_timer(0.45).timeout
		get_viewport().get_texture().get_image().save_png("user://blast_1.png")
		await get_tree().create_timer(0.8).timeout
		get_viewport().get_texture().get_image().save_png("user://blast_2.png")
		m().use_door(i, p.global_position)
		await get_tree().create_timer(1.2).timeout
	p.global_position = c + nrm * 6.0 + Vector3(0, 0.3, 0)
	var times := []
	for race in ["grey", "bijec"]:
		if d["open"]:
			m().use_door(i, p.global_position)
			await get_tree().create_timer(1.0).timeout
		m().spawn_alien(race, c - nrm * 0.75 + Vector3(0, 0.3, 0))
		await get_tree().create_timer(0.2).timeout
		var al = m().aliens().filter(func(a): return a.race == race and not a.dead)
		if al.is_empty():
			out("RESULT blastdoor FAIL no %s" % race); get_tree().quit(); return
		al[0].set_physics_process(false)
		al[0].global_position = c - nrm * 0.75 + Vector3(0, 0.3, 0)
		var waited := 0      # in game time (a slow machine renders fewer frames, the timers stay true)
		while not d["open"] and waited < 120:
			await get_tree().create_timer(0.1).timeout
			waited += 1
		times.append(waited / 10.0)
		out("%s pried it open %s after %.1f s" % [race, d["open"], times[-1]])
		al[0].queue_free()
		await get_tree().create_timer(0.3).timeout
	var ok: bool = first and blocks and times.size() == 2 and times[0] > 2.0 and times[0] < 5.0 and times[1] < times[0] and d["open"]
	out("RESULT blastdoor %s" % ("OK" if ok else "FAIL"))
	get_tree().quit()

## Doors and glass: a closed door, the same door opened by E, a window before and after a shot.
func _doorshot(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	m().hud.inventory_open = false
	p.set_meta("ghost", true)
	p.hp = 5000.0
	p.set_physics_process(false)
	p.light_on = true
	m().env.ambient_light_energy = 1.0
	out("doors %d glass %d" % [m().doors.size(), m().map["breakables"].filter(func(b): return is_instance_valid(b) and String(b.get_meta("break_kind", "")) == "glass").size()])
	if m().doors.is_empty():
		out("RESULT doorshot no doors"); get_tree().quit(); return
	var d: Dictionary = m().doors[0]
	for dd in m().doors:
		if not dd["open"]:
			d = dd
			break
	var c: Vector3 = d["c"]
	var nrm := Vector3(0, 0, 1).rotated(Vector3.UP, float(d["base"]))
	p.global_position = c + nrm * 2.5 + Vector3(0, 0.3, 0)
	_aim_at(p, c + Vector3(0, 1.1, 0))
	for f in 20: await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("user://door_0.png")
	m().use_door(m().doors.find(d), p.global_position)
	await get_tree().create_timer(0.8).timeout
	get_viewport().get_texture().get_image().save_png("user://door_1.png")
	out("door open %s" % d["open"])
	var panes: Array = m().map["breakables"].filter(func(b): return is_instance_valid(b) and String(b.get_meta("break_kind", "")) == "glass")
	if not panes.is_empty():
		var g: Node3D = panes[0]
		var gn := Vector3(1, 0, 0) if absf(g.global_transform.basis.x.x) < 0.5 else Vector3(0, 0, 1)
		var sz: Vector3 = (g.get_child(0).shape as BoxShape3D).size
		gn = Vector3(1, 0, 0) if sz.x < sz.z else Vector3(0, 0, 1)
		p.global_position = g.global_position + gn * 3.0 - Vector3(0, g.global_position.y - 0.3, 0)
		_aim_at(p, g.global_position)
		for f in 20: await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("user://glass_0.png")
		m().hit_breakable(int(g.get_meta("break")), 30.0, "bullet")
		await get_tree().create_timer(0.6).timeout
		get_viewport().get_texture().get_image().save_png("user://glass_1.png")
		out("glass broken %s" % (not is_instance_valid(g)))
	out("RESULT doorshot")
	get_tree().quit()

## Fire: light a wooden building, watch it spread and smoke, count what burned.
func _fireshot(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	m().hud.inventory_open = false
	p.set_meta("ghost", true)
	p.hp = 5000.0
	p.set_physics_process(false)
	var woods: Array = m().map["breakables"].filter(func(b): return is_instance_valid(b) and String(b.get_meta("break_kind", "")) == "wood")
	out("wood pieces %d" % woods.size())
	if woods.is_empty():
		out("RESULT fireshot no wood"); get_tree().quit(); return
	# the wooden piece with the most wood around it
	var best: Node3D = woods[0]
	var bn := 0
	for w in woods:
		var n := 0
		for w2 in woods:
			if (w as Node3D).global_position.distance_to(w2.global_position) < 5.0:
				n += 1
		if n > bn:
			bn = n
			best = w
	var at := best.global_position
	m().explode(at + Vector3(0, 0.5, 0), 3.0, 40.0, "-", false)
	m().ignite(at)
	var before := woods.size()
	p.global_position = at + Vector3(9, 0.3, 9)
	_aim_at(p, at + Vector3(0, 1.5, 0))
	Engine.time_scale = 3.0
	for k in 3:
		await get_tree().create_timer(15.0).timeout
		get_viewport().get_texture().get_image().save_png("user://fire_%d.png" % k)
		var left: int = m().map["breakables"].filter(func(b): return is_instance_valid(b) and String(b.get_meta("break_kind", "")) == "wood").size()
		out("t%d fires %d wood left %d of %d smoke-blocks %s" % [k, m().fires.size(), left, before, m().smoke_blocks(p.global_position + Vector3(0, 1.5, 0), at + Vector3(0, 1.0, 0))])
	Engine.time_scale = 1.0
	out("RESULT fireshot")
	get_tree().quit()

## Their base: pictures of the cells, the captives, the core blown up, the objective.
func _abase(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().go or m().hud._brief_t >= 0:
		return
	step = 1
	m().hud.inventory_open = false
	p.set_meta("ghost", true)
	p.hp = 5000.0
	p.set_physics_process(false)
	p.light_on = true
	out("captives %d civs %d aliens %d core %s" % [m().map["captives"].size(), m().civilians().size(), m().aliens().size(), m().map.has("core")])
	for a in m().aliens():
		a.set_physics_process(false)
	var shots := 0
	var gen = m().map
	var wps: Array = gen["waypoints"]
	for i in range(0, wps.size(), maxi(1, wps.size() / 6)):
		var c: Vector3 = wps[i]
		p.global_position = c + Vector3(-4.5, 0.3, -4.5)
		_aim_at(p, c + Vector3(0, 1.0, 0))
		for f in 15: await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("user://abase_%d.png" % shots)
		shots += 1
	var cmd: Vector3 = gen["command"]
	p.global_position = cmd + Vector3(3.5, 0.1, -3.0)
	_aim_at(p, cmd + Vector3(0, 1.5, 3.0))
	for f in 15: await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("user://abase_command.png")
	var core: Node3D = gen["core"]
	out("core idx %d kind %s hp %s same %s" % [int(core.get_meta("break")), core.get_meta("break_kind"), core.get_meta("hp"), m().map["breakables"][int(core.get_meta("break"))] == core])
	# (0.72.5) bullets glance off the core in sparks and take nothing; plasma takes a little
	var hp0 := float(core.get_meta("hp"))
	p.inv["rh"] = {"id": "rifle", "loaded": 30}
	p._update_held()
	var cpos: Vector3 = core.global_position
	p.global_position = cpos + Vector3(3.0, -1.9, -1.0)
	_aim_at(p, cpos)
	p.head.rotation.x = p.pitch
	for f in 3: await get_tree().process_frame
	for k in 6:
		p._glance_t = 0.0
		p._shoot("rh", p.inv["rh"], Game.ITEMS["rifle"])
		for f in 4: await get_tree().process_frame
		if k == 0:
			get_viewport().get_texture().get_image().save_png("user://abase_glance.png")
	await get_tree().create_timer(0.3).timeout
	var hp1 := float(core.get_meta("hp"))
	m().hit_breakable(int(core.get_meta("break")), 50.0, "plasma")
	out("core glance %d hp_bullets %s->%s plasma_hp %s" % [int(p.get_meta("glances", 0)), hp0, hp1, core.get_meta("hp")])
	out("RESULT coreglance %s" % (int(p.get_meta("glances", 0)) >= 3 and hp1 == hp0 and float(core.get_meta("hp")) < hp1))
	m().hit_breakable(int(core.get_meta("break")), 999.0, "explosion")
	out("after hp %s broken %s" % [core.get_meta("hp") if is_instance_valid(core) else "freed", core.get_meta("broken", false) if is_instance_valid(core) else true])
	await get_tree().create_timer(1.0).timeout
	out("core down %s objective %s" % [m().core_down(), m()._objective_met()])
	out("RESULT abase %d" % shots)
	get_tree().quit()

## Where the shot leaves the gun, seen from the eyes: the barrel's mouth and the first frames of the
## shot, per gun (--guns=plasma_cannon,...; snímky muzzle_<gun>_<n>.png).
func _muzzleshot(p: Node) -> void:
	if p == null or step > 0 or not m().started():
		return
	step = 1
	_skip_brief()
	await get_tree().create_timer(3.0).timeout
	m().hud.inventory_open = false
	p.hp = 9999.0
	p.global_position = m().map["ufo"] + Vector3(4, 0.3, 16)
	_aim_at(p, m().map["ufo"] + Vector3(0, 1.0, 0))
	p.inv.erase("lh")
	var res := []
	for g in Game.cmd_arg("guns", "plasma_cannon").split(","):
		p.inv["rh"] = {"id": g, "loaded": Game.mag_size(g)}
		p._shown = "-"
		p._update_held()
		p._mg_hot = false
		p.mg_heat = 0.0
		await get_tree().create_timer(1.5).timeout
		var mz: Vector3 = p._muzzle("rh", Game.ITEMS[g])
		var sp: Vector2 = p.cam.unproject_position(mz)
		# (2026-11-26) how far off the crosshair's point the barrel aims (degrees)
		var off := -1.0
		var wmg: Node3D = p.gun.get_node_or_null("Weapon")
		if wmg:
			var cx: Transform3D = p.cam.global_transform
			var q := PhysicsRayQueryParameters3D.create(cx.origin, cx.origin - cx.basis.z * 120.0, Game.WORLD | Game.GLASS | 4)
			q.exclude = [p.get_rid()]
			var h: Dictionary = p.get_world_3d().direct_space_state.intersect_ray(q)
			var aimp: Vector3 = h.position if h else cx.origin - cx.basis.z * 120.0
			var bd: Vector3 = (wmg.global_transform.basis * Vector3(0, 0, -1)).normalized()
			off = rad_to_deg(bd.angle_to((aimp - mz).normalized()))
		get_viewport().get_texture().get_image().save_png("user://muzzle_%s_0.png" % g)
		p.spin = 1.0
		p.fire_cd = 0.0
		Input.action_press("fire")
		Engine.time_scale = 0.08      # slowly: the pulse can be seen leaving the barrel
		for f in 12:
			await get_tree().process_frame
			if f % 3 == 2:
				get_viewport().get_texture().get_image().save_png("user://muzzle_%s_%d.png" % [g, f / 3 + 1])
		Input.action_release("fire")
		Engine.time_scale = 1.0
		res.append("%s muzzle screen (%.0f, %.0f) barrel_off %.1f" % [g, sp.x, sp.y, off])
		await get_tree().create_timer(1.0).timeout
	out("RESULT muzzleshot " + " | ".join(res))
	get_tree().quit()

## 0.61: wedged between two stones (a V, no floor under the feet): the merc must get out.
## Up in the sky: a floor, two blocks leaning into a V; dropped into it, then Space + forward.
func _wedgetest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	m().hud.inventory_open = false
	for a in m().aliens():
		a.set_physics_process(false)
	var results := []
	# a V of two steep blocks (gap 0.2 / 0.45) and the crash case (gap -1): a 4.2 m wall (the giant's
	# hidden skirt) with a torn plate leant on it at the old 0.8 rad
	for gap in [0.2, 0.45, -1.0]:
		var base: Vector3 = p.global_position + Vector3(0, 40, 0)
		var fl: Node3D = m().map_box(base + Vector3(0, -0.5, 0), Vector3(40, 1, 40))
		var l: Node3D
		var r: Node3D
		if gap < 0.0:
			l = m().map_box(base + Vector3(-0.6, 2.1, 0), Vector3(0.4, 4.2, 6))
			r = m().map_box(base + Vector3(0.2, 0.7, 0), Vector3(2.0, 0.1, 2.0))     # (falls towards the wall: a 44 deg V)
			r.rotation.z = 0.8
		else:
			l = m().map_box(base + Vector3(-1.6 - gap / 2.0, 0.6, 0), Vector3(3, 3, 6))
			r = m().map_box(base + Vector3(1.6 + gap / 2.0, 0.6, 0), Vector3(3, 3, 6))
			l.rotation.z = -PI / 4 - 0.2
			r.rotation.z = PI / 4 + 0.2
		p.global_position = base + Vector3(0, 3.5, 0)
		p.rotation.y = PI / 2 if gap >= 0.0 else -PI / 2      # facing the left block (-x) / up the plate (+x)
		p.velocity = Vector3.ZERO
		for f in 90: await get_tree().physics_frame
		var y0: float = p.global_position.y - base.y
		var x0: float = p.global_position.x - base.x
		var wedged: bool = not p.is_on_floor()
		Input.action_press("move_forward")
		for k in 4:
			Input.action_press("jump")
			for f in 20:
				await get_tree().physics_frame
				if f < 6 and k == 0 and Game.cmd_arg("wdebug", "") == "1":
					out("  f%d floor %s wall %s vel %s pos %s crouch %s busy %s" % [f, p.is_on_floor(), p.is_on_wall(), p.velocity.snapped(Vector3.ONE * 0.01), (p.global_position - base).snapped(Vector3.ONE * 0.01), p.crouching, p.busy_stand])
			Input.action_release("jump")
			for f in 25: await get_tree().physics_frame
		Input.action_release("move_forward")
		for f in 30: await get_tree().physics_frame
		var moved: float = Vector2(p.global_position.x - base.x - x0, 0).length()
		var out_ok: bool = absf(p.global_position.x - base.x) > 1.2 or p.global_position.y - base.y > y0 + 0.6
		out("wedge gap %.2f: stuck at y %.2f x %.2f floor %s -> now %s (moved %.2f) out %s" % [gap, y0, x0, not wedged, (p.global_position - base).snapped(Vector3.ONE * 0.01), moved, out_ok])
		results.append(out_ok)
		fl.queue_free(); l.queue_free(); r.queue_free()
		await get_tree().physics_frame
	out("RESULT wedgetest %s" % ("ok" if not results.has(false) else "FAIL"))
	get_tree().quit()

## 0.61: a ring of big stones round the merc (the hole Ari fell into): he must climb out.
## Space held + forward, a turn after each try.
func _pockettest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	m().hud.inventory_open = false
	for a in m().aliens():
		a.set_physics_process(false)
	var res := []
	for ring in [[8, 1.6, 1.4], [8, 2.0, 1.8], [7, 1.4, 1.1], [9, 2.4, 1.8]]:
		var base: Vector3 = p.global_position + Vector3(0, 40, 0)
		var holder := Node3D.new()
		m().add_child(holder)
		holder.global_position = base
		var fl: Node3D = m().map_box(base + Vector3(0, -0.5, 0), Vector3(30, 1, 30))
		var mg = preload("res://scripts/map_gen.gd").new()
		mg.root = holder
		mg.info = {"cover": [], "roofs": []}
		mg.rng.seed = 5
		for k in int(ring[0]):
			var a := TAU * k / float(ring[0])
			mg._rock(Vector3(sin(a), 0, cos(a)) * float(ring[1]), float(ring[2]))
		p.global_position = base + Vector3(0, 0.1, 0)
		p.velocity = Vector3.ZERO
		for f in 20: await get_tree().physics_frame
		var got := false
		var tries := 0
		for k in 12:
			p.rotation.y = TAU * k / 12.0 + 0.2
			Input.action_press("move_forward")
			Input.action_press("jump")
			for f in 50: await get_tree().physics_frame
			Input.action_release("jump")
			for f in 40: await get_tree().physics_frame
			Input.action_release("move_forward")
			tries += 1
			if Vector2(p.global_position.x - base.x, p.global_position.z - base.z).length() > float(ring[1]) + float(ring[2]) + 0.2:
				got = true
				break
			# (back to the middle for the next try only if still inside)
		out("pocket %s: out %s after %d tries, at %s" % [ring, got, tries, (p.global_position - base).snapped(Vector3.ONE * 0.01)])
		res.append(got)
		holder.queue_free(); fl.queue_free()
		await get_tree().physics_frame
	out("RESULT pockettest %s" % ("ok" if not res.has(false) else "FAIL"))
	get_tree().quit()


## (0.68) The Strážce in a real fight: aliens move freely, the merc goes down near them.
func _dronereal(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	m().hud.inventory_open = false
	var race := Game.cmd_arg("race", "grey")
	for a in m().aliens():
		a.queue_free()
	await get_tree().create_timer(0.3).timeout
	var far: Vector3 = p.global_position
	for wp in m().map.get("waypoints", []):
		if (wp as Vector3).distance_to(m().map["evac"]) > far.distance_to(m().map["evac"]):
			far = wp
	p.global_position = far + Vector3(0, 0.2, 0)
	await get_tree().create_timer(0.3).timeout
	var placed := 0
	for wp in m().map.get("waypoints", []):
		var dd: float = (wp as Vector3).distance_to(p.global_position)
		if dd > 10.0 and dd < 22.0 and placed < int(Game.cmd_arg("n", "3")):
			m().spawn_alien(race, wp)
			placed += 1
	await get_tree().create_timer(0.5).timeout
	for a in m().aliens():
		a.hear(p.global_position, 80.0)
	await get_tree().create_timer(5.0).timeout
	var d: Node = m().guard_drone
	out("drone %s aliens %d race %s t %.0f" % [d != null, m().aliens().size(), race, m().t])
	if not p.downed:
		p.hurt(999.0, p.global_position + Vector3(0, 1, 3))
	for k in 45:
		await get_tree().create_timer(2.0).timeout
		var near := 1e9
		var who := ""
		for a in m().aliens():
			if not a.dead:
				var dd: float = a.global_position.distance_to(p.global_position)
				if dd < near:
					near = dd
					who = "%s st%s drag%s" % [a.name, a.state, a.get("dragging") == p]
		out("t%d downed %s dead %s bleed %.0f hp %.0f wait %s rt %.1f charge %d near %.1f %s fin %s" % [k * 2, p.downed, p.dead, p.bleed_left, p.hp, d._waiting, d._rescue_t, d.charge, near, who, m().finished])
		if p.dead or m().finished:
			break
	out("RESULT dronereal")
	get_tree().quit()

## (0.70) Náklon Q/E: hlava a kamera do strany, zeď vedle náklon zkrátí, vetřelec uvidí, co vykouklo
## za rohem; spolubojovník vidí nakloněný trup (snímky lean_*.png).
func _leantest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 9999.0
	m().hud.inventory_open = false
	var al: Array = m().aliens()
	for x in al:
		x.set_physics_process(false)
		x.global_position += Vector3(0, -80, 0)
	await get_tree().create_timer(1.0).timeout
	_skip_brief()
	m().hud.inventory_open = false
	var base: Vector3 = p.global_position + Vector3(0, 40, 0)
	var fl: Node3D = m().map_box(base + Vector3(0, -0.5, 0), Vector3(30, 1, 30))
	var wall: Node3D = m().map_box(base + Vector3(0.75, 1.5, 0), Vector3(0.5, 3, 4))
	p.global_position = base + Vector3(0, 0.1, 0)
	p.rotation.y = 0.0
	p.pitch = 0.0
	p.velocity = Vector3.ZERO
	for f in 40: await get_tree().physics_frame
	var right: Vector3 = p.global_transform.basis.x
	Input.action_press("lean_left")
	for f in 30: await get_tree().physics_frame
	var l_lean: float = p.lean
	var l_cam: float = (p.cam.global_position - p.global_position).dot(right)
	await RenderingServer.frame_post_draw
	_snap("lean_fp_left")
	Input.action_release("lean_left")
	for f in 30: await get_tree().physics_frame
	var back: float = p.lean
	Input.action_press("lean_right")
	for f in 30: await get_tree().physics_frame
	var r_lean: float = p.lean
	var r_cam: float = (p.cam.global_position - p.global_position).dot(right)
	Input.action_release("lean_right")
	for f in 30: await get_tree().physics_frame
	out("lean left %.2f cam %.2f | back %.2f | right by the wall %.2f cam %.2f (wall at 0.50)" % [l_lean, l_cam, back, r_lean, r_cam])
	var ok_l: bool = l_lean < -0.95 and l_cam < -0.3
	var ok_r: bool = r_lean > 0.2 and r_lean < 0.9 and r_cam < 0.42
	wall.queue_free()
	# the corner: a wall in front, its edge just right of him; the alien ahead and to the right
	var cw: Node3D = m().map_box(base + Vector3(-1.15, 1.5, -0.75), Vector3(3.8, 3, 0.3))
	var a: Node = null
	for x in al:
		if is_instance_valid(x) and not x.dead and x.has_method("visible_to"):
			a = x
			break
	var seen0 := false
	var seen1 := false
	var tgt_ok := false
	if a:
		a.global_position = base + Vector3(8, 0, -10)
		var to_p: Vector3 = p.global_position - a.global_position
		a.rotation.y = atan2(-to_p.x, -to_p.z)
		a.alert = true
		await get_tree().physics_frame
		seen0 = a.visible_to(p)
		Input.action_press("lean_right")
		for f in 30: await get_tree().physics_frame
		seen1 = a.visible_to(p)
		var pk: Vector3 = p.peek_point()
		var q := PhysicsRayQueryParameters3D.create(a.eye(), pk, Game.WORLD)
		tgt_ok = p.get_world_3d().direct_space_state.intersect_ray(q).is_empty()
		cw.visible = true
		await RenderingServer.frame_post_draw
		_snap("lean_fp_corner")
		Input.action_release("lean_right")
		for f in 30: await get_tree().physics_frame
	out("corner: alien sees him upright %s, leaning out %s, head in his sight %s (eye %s)" % [seen0, seen1, tgt_ok, (a.eye() - base).snapped(Vector3.ONE * 0.01) if a else null])
	# how a mate sees it: his trunk leans (bones only)
	var data := {"kind": "player", "peer": 7, "pos": base + Vector3(-5, 0.1, 5), "yaw": 0.0, "merc": m().roster()[p.get_multiplayer_authority()]["merc"], "name": "Kamarád"}
	var mate: Node = m()._spawn(data)
	m().actors.add_child(mate)
	var cam2 := Camera3D.new()
	m().add_child(cam2)
	cam2.fov = 45.0
	cam2.current = true
	var tilt := {}
	for side in [0.0, 1.0, -1.0]:
		mate.lean = side
		for f in 20: await get_tree().physics_frame
		var hd: Vector3 = (mate._sk.global_transform * mate._sk.get_bone_global_pose(mate._sk.find_bone("head"))).origin
		tilt[side] = (hd - mate.global_position).dot(mate.global_transform.basis.x)
		cam2.global_position = mate.global_position + mate.global_transform.basis.z * 3.2 + Vector3(0, 1.4, 0)
		cam2.look_at(mate.global_position + Vector3(0, 1.1, 0), Vector3.UP)
		await RenderingServer.frame_post_draw
		_snap("lean_body_%s" % {0.0: "0", 1.0: "r", -1.0: "l"}[side])
	out("mate head sideways: upright %.2f, right %.2f, left %.2f" % [tilt[0.0], tilt[1.0], tilt[-1.0]])
	var ok_b: bool = tilt[1.0] - tilt[0.0] > 0.1 and tilt[0.0] - tilt[-1.0] > 0.1
	out("RESULT leantest %s" % ("ok" if ok_l and ok_r and absf(back) < 0.05 and (a == null or (not seen0 and seen1 and tgt_ok)) and ok_b else "FAIL"))
	get_tree().quit()


## (2026-11-27) A heavy gun cannot be held lying down - not even when the player takes it back
## into the hands himself (key, inventory, pick-up). With a bipod it stays.
func _pronetest(p: Node) -> void:
	_skip_brief()
	if p == null or step > 0 or not m().started():
		return
	step = 1
	p.hp = 9999.0
	for x in m().aliens():
		x.global_position += Vector3(0, -60, 0)
		x.set_physics_process(false)
	await get_tree().create_timer(1.5).timeout
	_skip_brief()
	m().hud.inventory_open = false
	for sl in ["rh", "lh", "back", "side", "b0", "b1", "b2", "b3"]:
		p.inv.erase(sl)
	p.inv["rh"] = {"id": "minigun", "loaded": 100}
	p._update_held()
	await get_tree().create_timer(0.3).timeout
	# lie down: it goes on the back
	Input.action_press("prone")
	await get_tree().physics_frame
	await get_tree().physics_frame
	Input.action_release("prone")
	await get_tree().create_timer(1.2).timeout
	var stowed: bool = p.prone and p.held == "" and p.item_in("back").get("id", "") == "minigun"
	# 1) key: draw it from the back
	p.busy = 0.0
	p.draw_slot("back")
	await get_tree().create_timer(2.5).timeout
	var by_key: String = p.held
	# 2) inventory drag
	p.busy = 0.0
	p.timed_move("back", "rh")
	await get_tree().create_timer(2.5).timeout
	var by_inv: String = p.held
	# 3) forced into the hands (debug, any other path): put away the same frame
	p.inv["rh"] = p.inv["back"]
	p.inv.erase("back")
	p._update_held()
	await get_tree().physics_frame
	await get_tree().physics_frame
	var forced: String = p.held
	var back_ok: bool = p.item_in("back").get("id", "") == "minigun"
	# a rifle is fine lying down
	p.busy = 0.0
	p.inv["side"] = {"id": "pistol", "loaded": 12}
	p.draw_slot("side")
	await get_tree().create_timer(2.0).timeout
	var pistol: String = p.held
	# 4) standing up: it can be taken again
	p.prone = false
	await get_tree().physics_frame
	p.busy = 0.0
	p.draw_slot("back")
	await get_tree().create_timer(3.0).timeout
	var standing: String = p.held
	out("RESULT pronetest stowed %s key %s inv %s forced %s back %s pistol %s standing %s" % [stowed, by_key == "", by_inv == "", forced == "", back_ok, pistol == "pistol", standing == "minigun"])
	get_tree().quit()
