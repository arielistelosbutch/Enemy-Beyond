extends SceneTree
## (2026-12-06) minihra v co-opu: hostitel + klient (port 7911). Spustit host i klienta naráz:
## godot --headless --path . -s tools/test/minicoop_host.gd  &  godot --headless --path . -s tools/test/minicoop_client.gd
## Klient (jen kopie kampaně, viewer) musí vidět projekt a hodiny a dostat +2 h; hostitel zapíše práci klientovi.
const FILES := ["user://merc.cfg", "user://campaign.cfg"]
var bak := {}

func _initialize() -> void:
	await process_frame
	for f in FILES:
		bak[f] = FileAccess.get_file_as_bytes(f) if FileAccess.file_exists(f) else null
	var C = root.get_node("Campaign"); var N = root.get_node("Net"); var G = root.get_node("Game")
	G.merc["uid"] = "host_uid"
	C.new_campaign("normal")
	C.data["base_pick"] = false
	for k in C.RESEARCH:
		if not k in C.data["research"]["done"] and C.research_days(k) >= 2.0:
			C.data["research"]["current"] = k
			break
	N.host(7911)
	var t := 0.0
	while N.roster.size() < 2 and t < 20.0:
		await create_timer(0.2).timeout
		t += 0.2
	await create_timer(0.5).timeout
	N.broadcast_team()
	await create_timer(6.0).timeout
	print("HOST progress %.3f paid %.3f mini %s" % [C.data["research"]["progress"], C.data["research"].get("paid", 0.0), C.data.get("mini", {})])
	for f in FILES:
		if bak[f] == null:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(f)
		else:
			var fa := FileAccess.open(f, FileAccess.WRITE)
			fa.store_buffer(bak[f])
	quit()
