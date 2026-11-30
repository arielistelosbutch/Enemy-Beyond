extends SceneTree
## (Ari, 2026-11-29) "Nakupování ze své kapsy u stíhačky a z rozpočtu základny je rozdílné": a Sokol
## costs the same, follows the same rules and arrives the same way, whichever purse pays.
## godot --headless --path . -s tools/test/jetbuytest.gd   (backs up and restores campaign.cfg, merc.cfg)
const FILES := ["user://campaign.cfg", "user://merc.cfg"]

func _initialize() -> void:
	await process_frame
	var bak := {}
	for f in FILES:
		bak[f] = FileAccess.get_file_as_bytes(f) if FileAccess.file_exists(f) else null
	var C = root.get_node("Campaign")
	var G = root.get_node("Game")
	var N = root.get_node("Net")
	C.new_campaign()
	C.data["orders"] = []
	C.data["jets"] = 1
	var price: int = C.jet_price()
	# the same price and the same rule for both purses
	C.data["credits"] = price * 3
	G.merc["money"] = price * 3
	var same_why: bool = C.jet_why(price - 1) == C.jet_why(price - 1) and C.jet_why(price - 1) != "" and C.jet_why(price) == ""
	# own money
	var cr0 := int(C.data["credits"])
	N.buy_jet_mine()
	var mine_ok: bool = int(G.merc["money"]) == price * 2 and int(C.data["credits"]) == cr0 and C.hulls_coming() == 1 \
		and String((C.data["log"] as Array)[-1]).contains("ze svých peněz")
	# the base budget
	var my0 := int(G.merc["money"])
	var base_ok: bool = N.buy_jet_base() and int(C.data["credits"]) == cr0 - price and int(G.merc["money"]) == my0 \
		and C.hulls_coming() == 2 and String((C.data["log"] as Array)[-1]).contains("rozpočtu základny")
	var orders_same: bool = (C.data["orders"] as Array).size() == 2 and C.data["orders"][0]["item"] == C.data["orders"][1]["item"] \
		and absf(float(C.data["orders"][0]["at"]) - float(C.data["orders"][1]["at"])) < 0.001
	# a full hangar stops both
	C.data["jets"] = C.MAX_JETS - 2
	var full_why: String = C.jet_why(price * 10)
	var m1 := int(G.merc["money"])
	var c1 := int(C.data["credits"])
	N.buy_jet_mine()
	var full_ok: bool = full_why != "" and not N.buy_jet_base() and int(G.merc["money"]) == m1 and int(C.data["credits"]) == c1
	print("[JETBUY] price %d, same rule %s, own money %s, budget %s, same order %s, full hangar both %s" % [price, same_why, mine_ok, base_ok, orders_same, full_ok])
	for f in FILES:
		if bak[f] == null:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
		else:
			var fa := FileAccess.open(f, FileAccess.WRITE)
			fa.store_buffer(bak[f])
			fa.close()
	print("RESULT jetbuytest %s" % ("ok" if same_why and mine_ok and base_ok and orders_same and full_ok else "FAIL"))
	quit()
