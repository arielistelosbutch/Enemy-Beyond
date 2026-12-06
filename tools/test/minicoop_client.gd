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
	G.merc["uid"] = "client_uid"; G.merc["name"] = "Klient"
	await create_timer(1.0).timeout
	N.join("127.0.0.1", 7911)
	var t := 0.0
	while not C.viewer and t < 15.0:
		await create_timer(0.2).timeout
		t += 0.2
	var host := Control.new(); root.add_child(host)
	var mg = load("res://scripts/minigame.gd").open(host, "research")
	await process_frame
	print("CLIENT active %s viewer %s | %s | %s" % [C.active, C.viewer, mg.status_lbl.text, mg.info_lbl.text])
	mg._sent_q = 1.0
	N.mini_work("research", 1.0)
	mg._wait = 6.0
	await create_timer(2.0).timeout
	print("CLIENT result: %s | status %s" % [mg.result_lbl.text, mg.status_lbl.text])
	for f in FILES:
		if bak[f] == null:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(f)
		else:
			var fa := FileAccess.open(f, FileAccess.WRITE)
			fa.store_buffer(bak[f])
	quit()
