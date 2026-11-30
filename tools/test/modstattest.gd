extends SceneTree
## (2026-11-29) Every part on every gun: it adds its weight and changes at least one number in the
## Úpravy zbraní table (Game.mod_rows = the same functions player.gd uses). Also the kit weight
## counts the parts and the overload rule. Run: godot --headless --path . -s tools/test/modstattest.gd

func _init() -> void:
	await process_frame
	var Game: Node = root.get_node("Game")
	var bad := 0
	var n := 0
	for w in Game.MOD_FITS:
		for mid in Game.MOD_FITS[w]:
			if Game.MODS[mid].get("stock", false):
				continue
			n += 1
			var fake := {"mods": {w: [mid]}, "fit": {w: {Game.mod_slot(mid): mid}}}
			var bare := {"mods": {}, "fit": {w: {}}}
			var dw: float = Game.gun_weight(w, fake) - Game.gun_weight(w, bare)
			if absf(dw - float(Game.MODS[mid].get("w", 0.0))) > 0.001:
				print("[MODSTAT] BAD weight %s/%s %.2f" % [w, mid, dw]); bad += 1
			var changed := []
			for r in Game.part_rows(w, mid):
				if int(r[2]) != 0:
					changed.append("%s %s" % [r[0], r[1]])
			# parts whose gain is not a number (light, sight picture, bayonet stab, battery display)
			var only_look: bool = mid in ["svitilna", "bajonet", "diagnostika", "kolimator_t"]
			if changed.size() <= (1 if absf(dw) > 0.001 else 0) and not only_look:
				print("[MODSTAT] BAD nothing shown %s/%s" % [w, mid]); bad += 1
			print("[MODSTAT] %s/%s: %s" % [w, mid, ", ".join(changed)])
	# kit weight with parts, tenths kept
	var m := {"strength": 30, "mods": {"rifle": ["rukojet"]}, "fit": {"rifle": {"spodek": "rukojet", "optika": "kolimator_t"}}}
	var kw: float = Game.kit_weight({"p": "rifle"}, m)
	var want: float = float(Game.ITEMS["rifle"]["weight"]) + 0.3 + 0.3
	if absf(kw - want) > 0.001:
		print("[MODSTAT] BAD kit %.2f want %.2f" % [kw, want]); bad += 1
	print("RESULT modstat parts %d bad %d kit %.2f" % [n, bad, kw])
	quit(1 if bad > 0 else 0)
