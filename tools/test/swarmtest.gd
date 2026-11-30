extends SceneTree
## (2026-11-29) Who attacks a transport: the mix by war stage, difficulty and escort.
## godot --headless --path . -s tools/test/swarmtest.gd
func _init() -> void:
	await process_frame
	var C = root.get_node("Campaign")
	var keep: Dictionary = C.data.duplicate(true)
	var ok := true
	var rng := RandomNumberGenerator.new()
	for diff in ["easy", "normal", "veteran"]:
		for day in [2, 30, 60, 110]:
			for esc in [0, 1, 3]:
				C.data["day"] = float(day)
				C.data["difficulty"] = diff
				rng.seed = 7
				var cnt := {"scout": 0, "raider": 0, "harvester": 0}
				var only_scouts := 0
				for i in 400:
					var sw: Array = C.escort_swarm(esc, rng)
					for k in sw:
						cnt[k] += 1
					if not ("raider" in sw or "harvester" in sw):
						only_scouts += 1
					if esc == 0 and "harvester" in sw:
						ok = false
					if sw.size() < 1:
						ok = false
				if only_scouts > 0:
					ok = false
				print("[SWARM] %s day %d esc %d  scout %.2f raider %.2f harvester %.2f  e.g. %s" % [diff, day, esc, cnt["scout"] / 400.0, cnt["raider"] / 400.0, cnt["harvester"] / 400.0, C.swarm_text(C.escort_swarm(esc, rng))])
	C.data = keep
	print("RESULT swarmtest %s" % ("ok" if ok else "FAIL"))
	quit()
