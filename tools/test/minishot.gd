extends SceneTree
## (2026-12-06) snímky obou miniher (xvfb-run … -s tools/test/minishot.gd) -> user://mini_research.png, mini_workshop.png
func _initialize() -> void:
	await process_frame
	var C = root.get_node("Campaign")
	C.new_campaign("normal")
	for k in C.RESEARCH:
		if not k in C.data["research"]["done"]:
			C.data["research"]["current"] = k
			break
	var gs := GDScript.new()
	gs.source_code = "extends Control\nvar msg_time := 5.0\nvar msg_label := Label.new()\n"
	gs.reload()
	for kind in ["research", "workshop"]:
		var host := Control.new()
		host.set_script(gs)
		host.msg_label.text = "RADAR: neznámý objekt nad Brnem. Do velínu!"
		host.size = Vector2(640, 360)
		root.add_child(host)
		var mg = load("res://scripts/minigame.gd").open(host, kind)
		mg._start()
		for i in 90:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("user://mini_%s.png" % kind)
		host.queue_free()
		await process_frame
	quit()
