extends SceneTree
## Bijec hands up close (afk_hands.py + alien.finger_pose): T pose, open / grip / fist.
## godot --path . -s tools/test/handshot.gd -- [--model=animace/afk_bijec.glb] -> user://hands_<k>.png
func _init() -> void:
	await process_frame
	var path := "res://animace/afk_bijec.glb"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--model="):
			path = "res://" + a.substr(8)
	var m: Node3D = (load(path) as PackedScene).instantiate()
	root.add_child(m)
	var ap: AnimationPlayer = m.find_child("AnimationPlayer", true, false)
	if ap:
		ap.stop()
	var sk: Skeleton3D = m.find_child("Skeleton3D", true, false)
	sk.reset_bone_poses()
	var env := WorldEnvironment.new(); env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.3, 0.32, 0.35)
	env.environment.ambient_light_color = Color(0.6, 0.6, 0.65); env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	root.add_child(env)
	var sun := DirectionalLight3D.new(); root.add_child(sun); sun.rotation = Vector3(-0.8, 0.6, 0)
	var cam := Camera3D.new(); root.add_child(cam); cam.current = true; cam.fov = 40
	var AL = load("res://scripts/alien.gd")
	var hp: Vector3 = (sk.global_transform * sk.get_bone_global_pose(sk.find_bone("hand_r"))).origin
	var gun_id := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--gun="):
			gun_id = a.substr(6)
	var gun: Node3D = null
	if gun_id != "":
		gun = Node3D.new()
		root.add_child(gun)
		var gm: Node3D = root.get_node("/root/Game").model(gun_id)
		gun.add_child(gm)
		gm.transform = load("res://scripts/alien.gd").gun_anchor("bijec", gun_id)
	var n := 0
	for k in [-1.0, 0.0, 1.0]:
		for v in [Vector3(-0.2, 0.35, 0.75), Vector3(-0.3, -0.35, 0.6)]:
			if k >= 0.0:
				AL.finger_pose(sk, k)
			if gun:
				gun.global_transform = AL.afk_hold_xform(sk, "bijec", Basis(Vector3.UP, PI), Vector3.ONE, null)
			cam.global_position = hp + v.normalized() * 0.7 + Vector3(-0.15, 0, 0)
			cam.look_at(hp + Vector3(-0.15, 0, 0), Vector3.UP)
			for i in 3:
				await process_frame
			root.get_viewport().get_texture().get_image().save_png("user://hands_%d.png" % n)
			n += 1
	print("RESULT handshot %d" % n)
	quit()
