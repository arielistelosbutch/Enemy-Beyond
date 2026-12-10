extends SceneTree
## Rigování modelu přes afk.ai bez klikání v editoru (používá addons/afk_ai/afk_client.gd).
##   godot --headless --path . -s tools/afk_rig.gd -- --src=animace/Maximo/postavy/ohar_v3.glb
##       [--type=human|fox|horse|...] [--anims=all|none] [--facing=auto|0|90|180|270] [--out=<soubor.glb>]
##       [--account=1]  (jen vypíše plán / zbývající rigy, nic neriguje)
## Přihlášení: jednou v editoru v panelu AFK AI (token je v %APPDATA%\Godot\afk_ai.json, mimo projekt;
## jinde --store=<cesta>). Token se nikdy nevypisuje.
## Výstup smí jen tam, kam git nesahá (animace/Maximo/, animace/afk_*.glb) nebo mimo projekt –
## afk.ai modely a pohyby patří jen do .pck. Nic nepřepíše: bez --out vznikne <zdroj>_rigged[_N].glb.
## Dodělávky po rigu (podle rasy, jako po exportu z webu): tools/blender/afk_hands.py, afk_jaw.py,
## afk_springs.py, afk_borrow.py, pak tools/test/afk_install.gd (viz CLAUDE.md).

const CLIENT := "res://addons/afk_ai/afk_client.gd"

var _args := {}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--"):
			var eq := a.find("=")
			if eq < 0:
				_args[a.substr(2)] = "1"
			else:
				_args[a.substr(2, eq - 2)] = a.substr(eq + 1)
	_run.call_deferred()


func _store_path() -> String:
	if _args.has("store"):
		return str(_args.store)
	var appdata := OS.get_environment("APPDATA")
	if appdata != "":
		return appdata.path_join("Godot").path_join("afk_ai.json")
	return OS.get_environment("HOME").path_join(".config/godot/afk_ai.json")


func _abs(p: String) -> String:
	if p.begins_with("res://") or p.begins_with("user://"):
		return ProjectSettings.globalize_path(p)
	if p.is_absolute_path():
		return p.replace("\\", "/")
	return ProjectSettings.globalize_path("res://" + p)


## true = soubor do gitu nepůjde (animace/Maximo/, animace/afk_*.glb, nebo mimo projekt).
func _safe_out(path: String) -> bool:
	var root := ProjectSettings.globalize_path("res://").replace("\\", "/").to_lower()
	var p := path.replace("\\", "/").to_lower()
	if not p.begins_with(root):
		return true
	var rel := p.substr(root.length())
	return rel.begins_with("animace/maximo/") \
		or (rel.begins_with("animace/afk_") and rel.ends_with(".glb") and rel.count("/") == 1)


func _done(code: int, text: String) -> void:
	print(text)
	quit(code)


func _run() -> void:
	if not ResourceLoader.exists(CLIENT) and not FileAccess.file_exists(CLIENT):
		_done(1, "RESULT afkrig fail: chybí addons/afk_ai (plugin afk.ai)")
		return
	var client: Node = load(CLIENT).new()
	client.store_path = _store_path()
	root.add_child(client)
	client.load_session()
	if not client.is_signed_in():
		_done(1, "RESULT afkrig fail: nejsi přihlášený – přihlas se jednou v editoru (panel AFK AI)")
		return
	if _args.has("account"):
		var acc: Dictionary = await client.get_account()
		if not acc.ok:
			_done(1, "RESULT afkrig fail %s: %s" % [acc.code, acc.message])
		else:
			_done(0, "RESULT afkrig account plan %s rigs %s" % [acc.get("plan", "?"), JSON.stringify(acc.get("rigs", {}))])
		return
	if not _args.has("src"):
		_done(1, "RESULT afkrig fail: chybí --src=<model.glb|fbx|gltf>")
		return
	var src := _abs(str(_args.src))
	if not FileAccess.file_exists(src):
		_done(1, "RESULT afkrig fail: zdroj neexistuje: " + src)
		return
	var out := _abs(str(_args.out)) if _args.has("out") else ""
	if out != "" and FileAccess.file_exists(out):
		_done(1, "RESULT afkrig fail: výstup už existuje (nepřepisuji): " + out)
		return
	var target := out if out != "" else src.get_base_dir().path_join(src.get_file().get_basename() + "_rigged.glb")
	if not _safe_out(target):
		_done(1, "RESULT afkrig fail: výstup by šel do gitu (%s) – dej zdroj nebo --out do animace/Maximo/" % target)
		return
	var opts := {"type": str(_args.get("type", "human")), "animations": str(_args.get("anims", "all")),
		"facing": str(_args.get("facing", "auto"))}
	if opts.type not in client.BODY_TYPES or opts.animations not in ["all", "none"] or opts.facing not in client.FACINGS:
		_done(1, "RESULT afkrig fail: špatné volby %s (type: %s)" % [JSON.stringify(opts), ", ".join(client.BODY_TYPES)])
		return
	client.progress.connect(func(t: String) -> void: print("[afkrig] ", t))
	var t0 := Time.get_ticks_msec()
	var r: Dictionary = await client.rig_file(src, opts)
	if not r.ok:
		_done(1, "RESULT afkrig fail %s: %s" % [r.code, r.message])
		return
	var saved := ""
	if out != "":
		DirAccess.make_dir_recursive_absolute(out.get_base_dir())
		var f := FileAccess.open(out, FileAccess.WRITE)
		if f:
			f.store_buffer(r.glb)
			f.close()
			client.write_loop_import_settings(out, client.glb_animation_names(r.glb))
			saved = out
	else:
		saved = client.save_result(r.glb, src)
	if saved == "":
		_done(1, "RESULT afkrig fail: nepodařilo se uložit výsledek")
		return
	var names: PackedStringArray = client.glb_animation_names(r.glb)
	print("[afkrig] pohyby: ", ", ".join(names))
	_done(0, "RESULT afkrig ok %s %.1f MB anims %d time %.0f s" % [saved, r.glb.size() / 1048576.0, names.size(),
		(Time.get_ticks_msec() - t0) / 1000.0])
