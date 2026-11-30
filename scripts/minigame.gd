extends Control
class_name MiniGame
## (Ari 2026-11-30: „minihry v laboratoři nebo dílně… budou tak pomáhat s výrobou nebo výzkumem, aby
## se měli jak zabavit a nemuseli jen čekat na hostitele") two small games on the home base:
##  - "research" Analýza vzorku (laboratory): a marker sweeps over the spectrum, Space / click stops it
##    in the lit band; 6 samples, the band narrows. Laborant: the band is half again as wide.
##  - "workshop" Kalibrace (workshop): a needle drifts, hold A/D (or the mouse buttons) to keep it in the
##    green for 15 s. Mechanik: the green is 40 % wider.
## A finished round goes to the host (Net.mini_work) as a quality 0..1; the host gives the work into the
## same half of the project as the paid overtime, and each player only so much per game day.

const TEXT := UiSkin.TEXT
const ACC := UiSkin.ACC
const SAMPLES := 6
const CAL_TIME := 15.0

var kind := "research"
var on_close: Callable
var status_lbl: Label
var info_lbl: Label
var result_lbl: Label
var start_btn: Button
var board: Control
var running := false
var _t := 0.0
# analysis
var _pos := 0.0              # marker 0..1
var _dir := 1.0
var _speed := 0.55
var _band := 0.5             # band centre
var _width := 0.16
var _sample := 0
var _score := 0.0
var _marks := []             # [pos, hit]
# calibration
var _needle := 0.5
var _vel := 0.0
var _push := 0.0
var _zone := 0.5
var _zone_w := 0.18
var _inside := 0.0
var _rng := RandomNumberGenerator.new()

static func open(parent: Node, k: String) -> MiniGame:
	var s := MiniGame.new()
	s.kind = k
	parent.add_child(s)
	s.build()
	return s

func _skill() -> bool:
	return Game.has_talent(Game.merc, "laborant" if kind == "research" else "mechanik")

func build() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_rng.randomize()
	var title := "Analýza vzorku" if kind == "research" else "Kalibrace"
	var keys := [["Mezerník / LTM", "zastavit značku"], ["Esc", "zpět"]] if kind == "research" \
		else [["A / D", "LTM / PTM - doladit ručku"], ["Esc", "zpět"]]
	var sc := UiSkin.screen(self, ["Základna", "Laboratoř" if kind == "research" else "Dílna", title], "", keys, 0.95)
	status_lbl = sc["status"]
	var body: VBoxContainer = sc["body"]
	info_lbl = _lbl(body, "", UiSkin.DIM, 8)
	board = Control.new()
	board.custom_minimum_size = Vector2(0, 150)
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board.draw.connect(_draw_board)
	body.add_child(board)
	result_lbl = _lbl(body, "", TEXT, 8)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	body.add_child(row)
	start_btn = Button.new()
	start_btn.text = "ZAČÍT"
	start_btn.add_theme_font_size_override("font_size", 8)
	start_btn.focus_mode = Control.FOCUS_NONE
	UiSkin.primary(start_btn)
	start_btn.pressed.connect(_start)
	row.add_child(start_btn)
	var back := Button.new()
	back.text = "Zpět"
	back.add_theme_font_size_override("font_size", 8)
	back.focus_mode = Control.FOCUS_NONE
	UiSkin.ghost(back)
	back.pressed.connect(close)
	row.add_child(back)
	Net.mini_result.connect(_on_result)
	_refresh()

func _lbl(parent: Node, s: String, col: Color, size: int) -> Label:
	var l := Label.new()
	l.text = s
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.add_theme_color_override("font_color", col)
	l.add_theme_font_size_override("font_size", size)
	parent.add_child(l)
	return l

## What is being worked on and how much this player may still do today (from the local copy of the
## campaign; the host decides).
func _refresh() -> void:
	var what := ""
	if Campaign.active:
		if kind == "research":
			var cur := String(Campaign.data["research"]["current"])
			what = Campaign.RESEARCH[cur]["name"] if cur != "" else ""
		else:
			var made: Array = Campaign._made_orders()
			what = Campaign.queue_name(String(made[0]["item"])) if not made.is_empty() else ""
	var today := Campaign.mini_today(Game.merc) if Campaign.active else 0.0
	var room := Campaign.overtime_room(kind) if Campaign.active else 0.0
	status_lbl.text = "Dnes můžeš pomoct ještě %d h" % int(round(today * 24.0))
	if what == "":
		info_lbl.text = ("Vědci teď na ničem nepracují." if kind == "research" else "Dílna teď nic nevyrábí.") \
			+ " Můžeš si zahrát, ale práce se nikam nepřipíše."
	elif room <= 0.005:
		info_lbl.text = "%s: polovina projektu je už hotová navíc (přesčasy a pomoc). Zbytek musí udělat %s." % [what, "laboratoře" if kind == "research" else "dílna"]
	else:
		info_lbl.text = ("Pomáháš vědcům s projektem %s. Zastav značku v rozsvíceném pásu spektra, %d vzorků." % [what, SAMPLES]) \
			if kind == "research" else ("Pomáháš technikům: %s. Drž ručku v zeleném poli %d s." % [what, int(CAL_TIME)])
	if _skill():
		info_lbl.text += "  (" + ("Laborant" if kind == "research" else "Mechanik") + ": snazší a víc práce)"

func _start() -> void:
	running = true
	start_btn.disabled = true
	result_lbl.text = ""
	_t = 0.0
	if kind == "research":
		_sample = 0
		_score = 0.0
		_marks.clear()
		_next_sample()
	else:
		_needle = 0.5
		_vel = 0.0
		_inside = 0.0
		_zone_w = 0.18 * (1.4 if _skill() else 1.0)
		_zone = 0.5

func _next_sample() -> void:
	_pos = _rng.randf()
	_dir = 1.0 if _rng.randf() < 0.5 else -1.0
	_speed = 0.5 + 0.12 * _sample
	_width = (0.17 - 0.017 * _sample) * (1.5 if _skill() else 1.0)
	_band = _rng.randf_range(0.12, 0.88)

func _stop_marker() -> void:
	var off := absf(_pos - _band) / (_width * 0.5)
	var q := clampf(1.0 - off * off * 0.6, 0.0, 1.0) if off <= 1.0 else 0.0
	_score += q
	_marks.append([_pos, q > 0.0])
	Game.play_ui(self, "ui_confirm" if q > 0.0 else "ui_deny", -8)
	_sample += 1
	if _sample >= SAMPLES:
		_finish(_score / float(SAMPLES))
	else:
		_next_sample()

func _finish(q: float) -> void:
	running = false
	start_btn.disabled = false
	start_btn.text = "ZNOVU"
	result_lbl.text = "Výsledek %d %%. Posílám…" % int(round(q * 100.0))
	result_lbl.add_theme_color_override("font_color", TEXT)
	if q > 0.05:
		Net.mini_work(kind, q)
	else:
		result_lbl.text = "Výsledek %d %% - tohle vědcům nepomohlo." % int(round(q * 100.0))
	board.queue_redraw()

func _on_result(k: String, days: float, text: String) -> void:
	if k != kind or not is_instance_valid(result_lbl):
		return
	result_lbl.text = (result_lbl.text.split(".")[0] + ". " if result_lbl.text != "" else "") + text
	result_lbl.add_theme_color_override("font_color", UiSkin.OK if days > 0.0 else UiSkin.WARN)
	_refresh()

func _process(dt: float) -> void:
	if not running:
		return
	_t += dt
	if kind == "research":
		_pos += _dir * _speed * dt
		if _pos > 1.0:
			_pos = 2.0 - _pos
			_dir = -1.0
		elif _pos < 0.0:
			_pos = -_pos
			_dir = 1.0
	else:
		var push := _push
		if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
			push -= 1.0
		if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
			push += 1.0
		# the needle wanders (a slow drift plus kicks), the player pushes it back
		_vel += (_rng.randf_range(-1.0, 1.0) * 2.4 + sin(_t * 1.7) * 0.6) * dt
		_vel += clampf(push, -1.0, 1.0) * 1.6 * dt
		_vel *= exp(-1.2 * dt)
		_needle = clampf(_needle + _vel * dt, 0.0, 1.0)
		if _needle <= 0.0 or _needle >= 1.0:
			_vel *= -0.3
		_zone = 0.5 + sin(_t * 0.45) * 0.22       # the right pressure moves too
		if absf(_needle - _zone) <= _zone_w * 0.5:
			_inside += dt
		if _t >= CAL_TIME:
			_finish(clampf(_inside / CAL_TIME * 1.15, 0.0, 1.0))
	board.queue_redraw()

func _draw_board() -> void:
	var r := Rect2(Vector2(8, 10), Vector2(board.size.x - 16, board.size.y - 20))
	board.draw_rect(r, Color(1, 1, 1, 0.03))
	board.draw_rect(r, UiSkin.LINE, false, 1.0)
	if kind == "research":
		# the spectrum: a noisy line, the lit band, the marker
		var y0 := r.position.y + r.size.y * 0.7
		var pts := PackedVector2Array()
		for i in 81:
			var x := float(i) / 80.0
			var h := 0.15 + 0.1 * sin(x * 31.0 + _sample) + 0.08 * sin(x * 77.0)
			if running and absf(x - _band) < _width * 0.5:
				h += 0.45 * (1.0 - absf(x - _band) / (_width * 0.5))
			pts.append(Vector2(r.position.x + x * r.size.x, y0 - h * r.size.y * 0.55))
		board.draw_polyline(pts, UiSkin.DIM, 1.0)
		if running:
			var bx := r.position.x + (_band - _width * 0.5) * r.size.x
			board.draw_rect(Rect2(Vector2(bx, r.position.y + 2), Vector2(_width * r.size.x, r.size.y - 4)), Color(ACC, 0.18))
			var mx := r.position.x + _pos * r.size.x
			board.draw_line(Vector2(mx, r.position.y + 2), Vector2(mx, r.end.y - 2), TEXT, 1.5)
		for i in _marks.size():
			var mk: Array = _marks[i]
			var c: Color = UiSkin.OK if mk[1] else UiSkin.BAD
			board.draw_circle(Vector2(r.position.x + 10 + i * 12, r.end.y - 8), 3.0, c)
	else:
		# the gauge: a half circle, the green arc, the needle
		var c := Vector2(r.get_center().x, r.end.y - 8)
		var rad := minf(r.size.x * 0.45, r.size.y - 16)
		board.draw_arc(c, rad, PI, TAU, 48, UiSkin.EDGE, 2.0)
		var a0 := PI + (_zone - _zone_w * 0.5) * PI
		var a1 := PI + (_zone + _zone_w * 0.5) * PI
		board.draw_arc(c, rad - 4, a0, a1, 16, UiSkin.OK if running else Color(UiSkin.OK, 0.4), 6.0)
		var an := PI + _needle * PI
		board.draw_line(c, c + Vector2(cos(an), sin(an)) * (rad - 2), ACC if running else UiSkin.DIM, 2.0)
		board.draw_circle(c, 3.0, TEXT)
		if running:
			var w := r.size.x * 0.4
			var bar := Rect2(Vector2(r.position.x + 8, r.position.y + 8), Vector2(w, 3))
			board.draw_rect(bar, Color(1, 1, 1, 0.08))
			board.draw_rect(Rect2(bar.position, Vector2(w * clampf(_t / CAL_TIME, 0.0, 1.0), 3)), ACC)

func close() -> void:
	if Net.mini_result.is_connected(_on_result):
		Net.mini_result.disconnect(_on_result)
	if on_close.is_valid():
		on_close.call()
	queue_free()

## Mouse in _input: the panels of the screen stop clicks before they would reach this node.
func _input(ev: InputEvent) -> void:
	if not (ev is InputEventMouseButton) or not is_visible_in_tree():
		return
	var mb := ev as InputEventMouseButton
	var on_board := board.get_global_rect().has_point(board.get_global_mouse_position())
	if kind == "workshop":
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if not mb.pressed or (running and on_board):
				_push = -1.0 if mb.pressed else 0.0
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if not mb.pressed or (running and on_board):
				_push = 1.0 if mb.pressed else 0.0
	elif running and on_board and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		get_viewport().set_input_as_handled()
		_stop_marker()

func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and not ev.echo:
		var k := (ev as InputEventKey).keycode
		if k == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			close()
		elif k == KEY_SPACE and kind == "research":
			get_viewport().set_input_as_handled()
			if running:
				_stop_marker()
			else:
				_start()
