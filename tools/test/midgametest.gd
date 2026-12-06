extends SceneTree
## (Ari 2026-11-30, střed a konec hry) 1) rasy přicházejí po dnech a nejnovější skupina vládne obloze,
## 2) přesčasy ve výzkumu a dílně ze žoldu, 3) Vyzvednout padlé i po neúspěchu, kde nepadl celý tým.
## godot --headless --path . -s tools/test/midgametest.gd   (zálohuje a vrací merc.cfg / campaign.cfg)
const FILES := ["user://merc.cfg", "user://campaign.cfg"]
var bak := {}

func _initialize() -> void:
	await process_frame
	for f in FILES:
		bak[f] = FileAccess.get_file_as_bytes(f) if FileAccess.file_exists(f) else null
	var ok := true
	var G = root.get_node("Game")
	var C = root.get_node("Campaign")
	var N = root.get_node("Net")
	C.new_campaign("normal")
	# 1) group weights by day
	var MS = load("res://scripts/mission.gd")
	var w := {}
	for day in [10.0, 30.0, 55.0, 80.0, 110.0, 150.0]:
		var row := {}
		for g in MS.GROUPS:
			row[g] = snappedf(MS.group_weight(g, day), 0.01)
		w[day] = row
		print("[MID] day %d weights %s" % [int(day), row])
	var t1: bool = w[10.0]["levite"] == 0.0 and w[30.0]["levite"] > w[30.0]["sedaci"] and w[55.0]["jestetani"] > w[55.0]["levite"] \
		and w[80.0]["bijci"] > w[80.0]["jestetani"] and w[110.0]["myslodejove"] > w[110.0]["bijci"] and w[150.0]["sedaci"] >= MS.GROUP_MIN - 0.001
	print("[MID] groups by day: %s" % t1)
	ok = ok and t1
	var AL = load("res://scripts/alien.gd")
	var t1b: bool = is_equal_approx(AL.race_start("jestetan"), 42.0) and is_equal_approx(AL.race_start("grey"), 15.0)
	print("[MID] race_start in days: %s" % t1b)
	ok = ok and t1b
	# 2) overtime
	var a: Dictionary = G.new_merc("Alfa")
	a["uid"] = "u_alfa"
	a["money"] = 5000
	G.mercs = [a]
	G.active = 0
	G.merc = a
	C.data["credits"] = 50000
	C.data["research"]["done"].append("rozbor_plazma")
	var started: bool = C.start_research("laser")
	var price: int = C.invest_price("research")
	var left0: int = C.invest_left("research")
	N._req_invest("research", 3)
	var prog := float(C.data["research"]["progress"])
	var money1 := int(G.merc["money"])
	var t2: bool = started and price > 0 and is_equal_approx(prog, 1.5) and money1 == 5000 - 3 * price \
		and C.invest_left("research") == left0 - 3
	print("[MID] research overtime: %s (price %d, left %d, progress %.2f, money %d)" % [t2, price, left0, prog, money1])
	ok = ok and t2
	N._req_invest("research", 20)
	var cap := float(C.data["research"].get("paid", 0.0))
	var t2b: bool = cap <= C.research_days("laser") * C.INVEST_MAX + 0.001 and C.invest_left("research") == 0
	print("[MID] research overtime cap: %s (paid %.2f of %.2f days)" % [t2b, cap, C.research_days("laser")])
	ok = ok and t2b
	G.merc["money"] = 30
	var before_p := float(C.data["research"]["progress"])
	N._req_invest("research", 1)
	ok = ok and is_equal_approx(before_p, float(C.data["research"]["progress"]))
	# workshop
	G.merc["money"] = 5000
	# (0.72.9) a workshop item (LOCKED_BY) - big enough that half of it is more than one overtime step
	if not "tezke" in C.data["research"]["done"]:
		C.data["research"]["done"].append("tezke")
	C.data["armory"].erase("autocannon")
	var made: bool = C.make("autocannon")
	var wp: int = C.invest_price("workshop")
	var steps := 0
	while C.invest_left("workshop") > 0 and steps < 20:
		N._req_invest("workshop", 1)
		steps += 1
	var t3: bool = made and wp > 0 and steps > 0 and int(G.merc["money"]) == 5000 - steps * wp \
		and (int(C.data["armory"].get("autocannon", 0)) == 0) and float(C._made_orders()[0]["work"]) > 0.0
	print("[MID] workshop overtime: %s (price %d, steps %d, left work %.2f)" % [t3, wp, steps, float(C._made_orders()[0]["work"]) if not C._made_orders().is_empty() else -1.0])
	ok = ok and t3
	# 3) recovery after a failed mission where only one man fell
	var m: Dictionary = C.generate_mission(Vector2(49.4, 15.6), "crash")
	C.data["missions"].append(m)
	var site := {"bodies": [{"uid": "u_alfa", "name": "Alfa", "look": {}, "pos": [1.0, 0.0, 2.0], "armory": {"rifle": 1}, "locker": {}, "mods": {}}],
		"survivors": ["grey"]}
	C.mission_done(int(m["id"]), false, 0, 0, 1, 0, 0, ["grey"], {}, false, {}, 1.0, {}, {}, site)
	var t4: bool = C.data["missions"].any(func(x): return String(x["type"]) == "recovery")
	print("[MID] recovery after a failed mission, team not wiped: %s" % t4)
	ok = ok and t4
	var m2: Dictionary = C.generate_mission(Vector2(49.4, 15.6), "crash")
	C.data["missions"].append(m2)
	var nrec := (C.data["missions"] as Array).filter(func(x): return String(x["type"]) == "recovery").size()
	C.mission_done(int(m2["id"]), false, 0, 0, 0, 0, 0, ["grey"], {}, false, {}, 1.0, {}, {}, {"bodies": [], "survivors": ["grey"]})
	var t4b: bool = (C.data["missions"] as Array).filter(func(x): return String(x["type"]) == "recovery").size() == nrec
	print("[MID] nobody fell -> no recovery: %s" % t4b)
	ok = ok and t4b
	# 4) minigames: shared half-project pool, daily allowance, talents, Vedoucí směny
	C.data["research"]["current"] = ""
	var rid := ""
	for k in C.RESEARCH:
		if not k in C.data["research"]["done"] and C.research_days(k) >= 2.0:
			rid = k
			break
	C.data["research"]["current"] = rid
	C.data["research"]["progress"] = 0.0
	C.data["research"]["paid"] = 0.0
	C.data["mini"] = {}
	G.merc["talents"] = []
	var mm: Dictionary = G.merc
	var got := 0.0
	for i in 20:
		got += float(C.mini_work("research", 1.0, mm)["days"])
	var cap_ok: bool = absf(got - minf(C.MINI_DAY, C.research_days(rid) * C.INVEST_MAX)) < 0.01 and C.mini_today(mm) < 0.01
	var paid_ok: bool = absf(float(C.data["research"]["paid"]) - got) < 0.01 and absf(float(C.data["research"]["progress"]) - got) < 0.01
	print("[MID] minigame research: got %.2f d, cap %s, paid %s" % [got, cap_ok, paid_ok])
	ok = ok and cap_ok and paid_ok
	C.data["mini"] = {}
	C.data["research"]["progress"] = 0.0
	C.data["research"]["paid"] = 0.0
	mm["talents"] = ["pracant", "laborant"]
	var one: float = float(C.mini_work("research", 1.0, mm)["days"])
	var big := one
	for i in 30:
		big += float(C.mini_work("research", 1.0, mm)["days"])
	var t5: bool = absf(one - C.MINI_ROUND * C.MINI_SKILL) < 0.001 and (absf(big - C.MINI_DAY * 1.5) < 0.01 or C.overtime_room("research") < 0.01)
	print("[MID] laborant round %.3f, pracant day %.2f: %s" % [one, big, t5])
	ok = ok and t5
	mm["talents"] = []
	C.data["mercs"] = {}
	var k0: float = C.crew_k()
	mm["talents"] = ["vedouci_smeny"]
	var k1: float = C.crew_k()
	C.data["mercs"] = {"a": {"uid": "a", "talents": ["vedouci_smeny"]}, "b": {"uid": "b", "talents": ["vedouci_smeny"]}, "c": {"uid": "c", "talents": ["vedouci_smeny"], "gone": true}}
	var k2: float = C.crew_k()
	var t6: bool = is_equal_approx(k0, 1.0) and is_equal_approx(k1, 1.1) and is_equal_approx(k2, 1.2)
	print("[MID] crew_k %.2f %.2f %.2f: %s" % [k0, k1, k2, t6])
	ok = ok and t6
	mm["talents"] = []
	C.data["mini"] = {}
	var heard := []
	N.mini_result.connect(func(k, d, t): heard.append([k, d, t]))
	N.mini_work("research", 0.5)
	var t7: bool = heard.size() == 1 and float(heard[0][1]) > 0.0
	print("[MID] Net.mini_work offline: %s %s" % [t7, heard])
	ok = ok and t7
	# 5) (2026-12-06) the minigame screen: a co-op client (viewer copy, not active) sees the project and
	#    the hours left (it read "nothing to work on, 0 h"), precise reasons, a bot plays Kalibrace
	C.data["mini"] = {}
	C.data["research"]["progress"] = 0.0
	C.data["research"]["paid"] = 0.0
	var MG = load("res://scripts/minigame.gd")
	C.active = false
	C.viewer = true
	var host := Control.new()
	root.add_child(host)
	var mg = MG.open(host, "research")
	await process_frame
	var t9: bool = not String(mg.info_lbl.text).begins_with("Vědci teď") and String(mg.status_lbl.text).ends_with("18 h")
	print("[MID] viewer minigame: '%s' | '%s': %s" % [mg.status_lbl.text, mg.info_lbl.text, t9])
	mg.close()
	C.active = true
	C.viewer = false
	var why0: String = C.mini_why("research", mm)
	C.data["mini"] = {C._mini_key(mm): [int(floor(float(C.data["day"]))), C.MINI_DAY]}
	var why1: String = C.mini_why("research", mm)
	C.data["mini"] = {}
	var cur_r: String = C.data["research"]["current"]
	C.data["research"]["current"] = ""
	var why2: String = C.mini_why("research", mm)
	C.data["research"]["current"] = cur_r
	var t10: bool = why0 == "" and why1.begins_with("Dnes už") and why2.begins_with("Vědci teď")
	print("[MID] mini_why '%s' '%s' '%s': %s" % [why0, why1, why2, t10])
	# a bot with a 0.25 s reaction on Kalibrace, the same at 30 and 144 FPS
	var scores := []
	for fps in [30.0, 144.0]:
		var dt: float = 1.0 / fps
		var ph := [0.3, 1.9, 4.0, 2.2]
		var n := 0.5
		var ins := 0.0
		var hist := []
		var t := 0.0
		while t < MG.CAL_TIME:
			var z: float = MG.cal_zone(t)
			hist.append([n, z])
			var o: Array = hist[maxi(0, hist.size() - 1 - int(0.25 * fps))]
			var push := -1.0 if o[0] > o[1] + 0.03 else (1.0 if o[0] < o[1] - 0.03 else 0.0)
			n = clampf(n + (MG.cal_drift(t, ph) + push * MG.CAL_PUSH) * dt, 0.0, 1.0)
			if absf(n - z) <= MG.CAL_ZONE * 0.5:
				ins += dt
			t += dt
		scores.append(snappedf(minf(1.0, ins / MG.CAL_TIME * 1.15), 0.01))
	var t11: bool = scores[0] > 0.7 and scores[1] > 0.7 and absf(scores[0] - scores[1]) < 0.1 \
		and is_equal_approx(MG.stop_quality(0.5, 0.5, 0.2), 1.0) and is_equal_approx(MG.stop_quality(0.6, 0.5, 0.2), 0.5) and MG.stop_quality(0.61, 0.5, 0.2) == 0.0
	print("[MID] kalibrace bot %s, stop quality: %s" % [scores, t11])
	ok = ok and t9 and t10 and t11
	host.queue_free()
	var t8: bool = G.TALENT_TREE.size() == 5 and G.TALENT_TREE[4][0] == "Podpora"
	for t in G.TALENT_TREE[4][1]:
		t8 = t8 and G.TALENTS.has(t)
	print("[MID] talent branch Podpora: %s" % t8)
	ok = ok and t8
	for f in FILES:
		if bak[f] == null:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
		else:
			var fa := FileAccess.open(f, FileAccess.WRITE)
			fa.store_buffer(bak[f])
			fa.close()
	print("RESULT midgame %s" % ("ok" if ok else "FAIL"))
	quit(0 if ok else 1)
