extends SceneTree
## (0.72.9) Hlasy vojáků a civilistů: výběr hlasu, náhradní hlas, střídání variant.
## godot --headless --path . -s tools/test/voicetest.gd
func _init() -> void:
	await process_frame
	var G = root.get_node("Game")
	var bad := 0
	# voják bez nahrávek nového hlasu mluví dřívějším hlasem 0
	for f in [false, true]:
		for v in 4:
			var s: String = G.merc_line("contact", {"female": f, "voice": v})
			if s == "":
				bad += 1; print("[VOICE] CHYBA: voják female=%s v%d nemá hlášku" % [f, v])
			elif not s.contains("female" if f else "male"):
				bad += 1; print("[VOICE] CHYBA: voják female=%s dostal %s" % [f, s])
		for v in 4:
			if G.civ_line("help", f, v) == "":
				bad += 1; print("[VOICE] CHYBA: civilista female=%s v%d nemá hlášku" % [f, v])
	# výběr hlasu je ve jménech a voice_i ořízne nesmysl
	if G.voice_names(false).size() < 4 or G.voice_names(true).size() < 4:
		bad += 1; print("[VOICE] CHYBA: méně než 4 hlasy na pohlaví")
	if G.voice_i({"voice": 99}) != G.voice_names(false).size() - 1 or G.voice_i({}) != 0:
		bad += 1; print("[VOICE] CHYBA: voice_i")
	# varianty se nikdy neopakují dvakrát po sobě
	G._voice_takes["test_takes"] = 3
	var last := ""
	var seen := {}
	for i in 200:
		var t: String = G.pick_take("test_takes")
		if t == last:
			bad += 1; print("[VOICE] CHYBA: stejná varianta dvakrát po sobě"); break
		last = t; seen[t] = true
	if seen.size() != 3:
		bad += 1; print("[VOICE] CHYBA: nepoužité varianty %s" % [seen.keys()])
	G._voice_takes["test_one"] = 1
	if G.pick_take("test_one") != "test_one_0" or G.pick_take("test_one") != "test_one_0":
		bad += 1; print("[VOICE] CHYBA: jediná varianta")
	# náhodný vzhled má hlas, Komando Štír taky
	var r := RandomNumberGenerator.new(); r.seed = 5
	if not G.random_look(false, r).has("voice"):
		bad += 1; print("[VOICE] CHYBA: random_look bez hlasu")
	for q in G.SQUAD:
		if not q["look"].has("voice"):
			bad += 1; print("[VOICE] CHYBA: %s bez hlasu" % q["name"])
	# (2026-12-06) hlášky v nebezpečí: každý hlas má aspoň 2 záběry
	var races := ["ohar","bijec","jestetan","grey","levit","lihnoun","myslodej","zombie","nador","ohnivec","diskoll","kolos","drtic"]
	var mlines := ["swear","dry_rough","dry","dying","kill_brag","no_bleed","bleed","nade_in","what","downed","treat","thanks","lost","clear","set","overheat","follow"]
	for rc in races: mlines.append("race_" + rc)
	for f in [false, true]:
		var sx := "female" if f else "male"
		for v in 4:
			for l in mlines:
				if G._takes("merc_%s_%s_v%d" % [l, sx, v]) < 2:
					bad += 1; print("[VOICE] CHYBA: merc %s %s v%d" % [l, sx, v])
			for l in ["who","refuse","agree","spot","wait","sick"]:
				if G._takes("civ_%s_%s_v%d" % [l, sx, v]) < 2:
					bad += 1; print("[VOICE] CHYBA: civ %s %s v%d" % [l, sx, v])
	print("RESULT voicetest %s (%d chyb)" % ["ok" if bad == 0 else "FAIL", bad])
	quit(1 if bad else 0)
