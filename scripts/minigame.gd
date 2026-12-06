extends Control
class_name MiniGame
## (Ari 2026-11-30: „minihry v laboratoři nebo dílně… budou tak pomáhat s výrobou nebo výzkumem, aby
## se měli jak zabavit a nemuseli jen čekat na hostitele") two small games on the home base:
##  - "research" Analýza vzorku (laboratory): a marker sweeps over the spectrum, Space / click stops it
##    in the lit band; 6 samples, the band narrows. Laborant: the band is half again as wide.
##  - "workshop" Kalibrace (workshop): the needle drifts, hold A/D (or the mouse buttons) to keep it in
##    the green for 15 s. Mechanik: the green is 40 % wider.
## A finished round goes to the host (Net.mini_work) as a quality 0..1; the host gives the work into the
## same half of the project as the paid overtime, and each player only so much per game day.
##
## (Ari 2026-12-06, co-op 3 hráči: „hráči se s tím trochu trápili a dost to blbne se synchronizací")
##  - Kalibrace had an inertial needle (pushes added speed, the needle overshot, the drift was random
##    per frame = stronger at a low FPS): now A/D move the needle directly at a set pace and the drift
##    is a smooth wave the same at any FPS.
##  - Analýza: a little slower and wider, the edge of the band counts half (dřív 40 %).
##  - Space / Enter start both games (Kalibrace could only be started with the mouse).
##  - Co-op: a window hides the HUD messages, so a player in a minigame never saw "Hostitel čeká na
##    tým" nor the radar alarm - the screen now shows the latest message and has its own PŘIPRAVEN;
##    the texts follow the host's snapshots (Net.base_changed); the host says WHY no work was given
##    (Campaign.mini_why); no answer in 6 s = the work did not reach the host.

const TEXT := UiSkin.TEXT
const ACC := UiSkin.ACC
const SAMPLES := 6
const CAL_TIME := 15.0
const CAL_PUSH := 0.5          # how fast A/D move the needle (scale per second)
const CAL_ZONE := 0.2          # width of the green (Mechanik x1.4)
const ANSWER_WAIT := 6.0       # s without the host's answer = it did not get there

var kind := "research"
var on_close: Callable
var status_lbl: Label
var info_lbl: Label
var result_lbl: Label
var notice_lbl: Label
var ready_btn: Button
var start_btn: Button
var board: Control
var running := false
var _t := 0.0
var _wait := -1.0            # waiting for the host's answer
var _sent_q := 0.0
# analysis
var _pos := 0.0              # marker 0..1
var _dir := 1.0
var _speed := 0.45
var _band := 0.5             # band centre
var _width := 0.2
var _sample := 0
var _score := 0.0
var _marks := []             # [pos, quality]
var _last_mark := ""
# calibration
var _needle := 0.5
var _push := 0.0
var _zone := 0.5
var _zone_w := CAL_ZONE
var _inside := 0.0
var _ph := [0.0, 0.0, 0.0, 0.0]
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
	var keys := [["Mezerník / LTM", "zastavit značku"], ["Enter", "začít"], ["Esc", "zpět"]] if kind == "research" \
		else [["A / D nebo LTM / PTM", "posunout ručku"], ["Mezerník / Enter", "začít"], ["Esc", "zpět"]]
	var sc := UiSkin.screen(self, ["Základna", "Laboratoř" if kind == "research" else "Dílna", title], "", keys, 0.95)
	status_lbl = sc["status"]
	var body: VBoxContainer = sc["body"]
	# co-op: what the HUD would say (host waits for the team, radar) - the window hides the HUD
	var nrow := HBoxContainer.new()
	nrow.add_theme_constant_override("separation", 6)
	body.add_child(nrow)
	notice_lbl = _lbl(nrow, "", UiSkin.WARN, 8)
	notice_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ready_btn = Button.new()
	ready_btn.name = "MiniReady"
	ready_btn.add_theme_font_size_override("font_size", 8)
	ready_btn.focus_mode = Control.FOCUS_NONE
	UiSkin.primary(ready_btn)
	ready_btn.pressed.connect(func(): Net.set_ready(not Net.is_ready(Net.my_id())))
	nrow.add_child(ready_btn)
	info_lbl = _lbl(body, "", UiSkin.DIM, 8)
	board = Control.new()
	board.custom_minimum_size = Vector2(0, 130)
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	board.draw.connect(_draw_board)
	body.add_child(board)
	result_lbl = _lbl(body, "", TEXT, 8)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	body.add_child(row)
	start_btn = Button.new()
	start_btn.name = "MiniStart"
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
	Net.base_changed.connect(_refresh)
	_refresh()
	_notice()

func _lbl(parent: Node, s: String, col: Color, size: int) -> Label:
	var l := Label.new()
	l.text = s
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	l.add_theme_color_override("font_color", col)
	l.add_theme_font_size_override("font_size", size)
	parent.add_child(l)
	return l

func _hours(d: float) -> String:
	return "%d h" % int(round(d * 24.0))

## What is being worked on and how much this player may still do today (from the local copy of the
## campaign - in co-op the host's snapshot; the host decides).
func _refresh() -> void:
	if not is_instance_valid(info_lbl):
		return
	# (2026-12-06) a co-op client has the host's campaign as a read-only copy (viewer, not active):
	# it read "nothing to work on, 0 h left" while the host gave the work all the same
	var camp := (Campaign.active or Campaign.viewer) and not Campaign.data.is_empty()
	var what := Campaign.mini_project(kind) if camp else ""
	var today := Campaign.mini_today(Game.merc) if camp else 0.0
	status_lbl.text = "Dnes můžeš pomoct ještě %s" % _hours(today)
	var why := Campaign.mini_why(kind, Game.merc) if camp else "Teď tu není na čem pracovat."
	var per := Campaign.MINI_ROUND * (Campaign.MINI_SKILL if _skill() else 1.0)
	if why != "":
		info_lbl.text = why + " Můžeš si zahrát, ale práce se nikam nepřipíše."
	else:
		info_lbl.text = ("Pomáháš vědcům s projektem %s. Zastav značku v rozsvíceném pásu spektra, %d vzorků." % [what, SAMPLES]) \
			if kind == "research" else ("Pomáháš technikům: %s. Drž ručku v zeleném poli %d s." % [what, int(CAL_TIME)])
		info_lbl.text += " Čisté kolo = +%s práce." % _hours(per)
	if _skill():
		info_lbl.text += "  (" + ("Laborant" if kind == "research" else "Mechanik") + ": snazší a víc práce)"

## Co-op: the host waiting for the team (with our own PŘIPRAVEN), else the HUD's latest message.
func _notice() -> void:
	var waits := Net.is_online() and Net.ready_wait != ""
	var me_ready := waits and Net.is_ready(Net.my_id())
	ready_btn.visible = waits
	ready_btn.text = "[X] PŘIPRAVEN" if me_ready else "[ ] PŘIPRAVEN"
	var t := ""
	if waits:
		t = ("Hostitel čeká na tým: %s." % Net.ready_wait) if not me_ready else "Jsi připravený. Hostitel čeká na ostatní."
	else:
		var hud := get_parent()
		if hud and "msg_time" in hud and float(hud.get("msg_time")) > 0.0 and hud.get("msg_label"):
			t = String((hud.get("msg_label") as Label).text)
	if notice_lbl.text != t:
		notice_lbl.text = t
	notice_lbl.visible = t != ""

func _start() -> void:
	if running:
		return
	running = true
	start_btn.disabled = true
	result_lbl.text = ""
	_last_mark = ""
	_t = 0.0
	if kind == "research":
		_sample = 0
		_score = 0.0
		_marks.clear()
		_next_sample()
	else:
		_needle = 0.5
		_push = 0.0
		_inside = 0.0
		_zone_w = CAL_ZONE * (1.4 if _skill() else 1.0)
		_zone = 0.5
		for i in _ph.size():
			_ph[i] = _rng.randf() * TAU

func _next_sample() -> void:
	_pos = _rng.randf()
	_dir = 1.0 if _rng.randf() < 0.5 else -1.0
	_speed = 0.42 + 0.07 * _sample
	_width = (0.2 - 0.016 * _sample) * (1.5 if _skill() else 1.0)
	_band = _rng.randf_range(0.12, 0.88)

## Quality of a stop: 1 in the middle of the band, 0.5 at its edge, 0 outside.
static func stop_quality(pos: float, band: float, width: float) -> float:
	var off := absf(pos - band) / (width * 0.5)
	return clampf(1.0 - off * off * 0.5, 0.0, 1.0) if off <= 1.0 else 0.0

func _stop_marker() -> void:
	var q := stop_quality(_pos, _band, _width)
	_score += q
	_marks.append([_pos, q])
	_last_mark = "Přesně!" if q >= 0.85 else ("Dobře." if q > 0.0 else "Vedle.")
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
	_sent_q = q
	result_lbl.add_theme_color_override("font_color", TEXT)
	if q > 0.05:
		result_lbl.text = "Výsledek %d %%. Posílám…" % int(round(q * 100.0))
		_wait = ANSWER_WAIT
		Net.mini_work(kind, q)
	else:
		result_lbl.text = "Výsledek %d %% - tohle %s nepomohlo." % [int(round(q * 100.0)), "vědcům" if kind == "research" else "technikům"]
	board.queue_redraw()

func _on_result(k: String, days: float, text: String) -> void:
	if k != kind or not is_instance_valid(result_lbl):
		return
	_wait = -1.0
	result_lbl.text = "Výsledek %d %%. %s" % [int(round(_sent_q * 100.0)), text]
	result_lbl.add_theme_color_override("font_color", UiSkin.OK if days > 0.0 else UiSkin.WARN)
	_refresh()

func _process(dt: float) -> void:
	_notice()
	if _wait > 0.0:
		_wait -= dt
		if _wait <= 0.0:
			result_lbl.text = "Výsledek %d %%. Hostitel neodpověděl - práce se nepřipsala." % int(round(_sent_q * 100.0))
			result_lbl.add_theme_color_override("font_color", UiSkin.WARN)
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
		_needle = clampf(_needle + (cal_drift(_t, _ph) + clampf(push, -1.0, 1.0) * CAL_PUSH) * dt, 0.0, 1.0)
		_zone = cal_zone(_t)
		if absf(_needle - _zone) <= _zone_w * 0.5:
			_inside += dt
		if _t >= CAL_TIME:
			_finish(clampf(_inside / CAL_TIME * 1.15, 0.0, 1.0))
	board.queue_redraw()

## The needle's own drift (scale per second): smooth waves, the same at any frame rate, always
## slower than the player's push (CAL_PUSH).
static func cal_drift(t: float, ph: Array) -> float:
	return 0.16 * sin(t * 1.1 + float(ph[0])) + 0.1 * sin(t * 2.3 + float(ph[1])) \
		+ 0.06 * sin(t * 4.1 + float(ph[2])) + 0.03 * sin(t * 7.3 + float(ph[3]))

## Where the green is (it moves slowly).
static func cal_zone(t: float) -> float:
	return 0.5 + sin(t * 0.4) * 0.2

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
		for i in SAMPLES:
			var p := Vector2(r.position.x + 10 + i * 12, r.end.y - 8)
			if i < _marks.size():
				var q: float = float(_marks[i][1])
				board.draw_circle(p, 3.0, UiSkin.OK if q >= 0.85 else (UiSkin.WARN if q > 0.0 else UiSkin.BAD))
			else:
				board.draw_arc(p, 3.0, 0.0, TAU, 12, UiSkin.EDGE, 1.0)
		if _last_mark != "":
			board.draw_string(get_theme_default_font(), Vector2(r.position.x + 10 + SAMPLES * 12 + 4, r.end.y - 5),
				_last_mark, HORIZONTAL_ALIGNMENT_LEFT, -1, 8, TEXT)
	else:
		# the gauge: a half circle, the green arc, the needle
		var c := Vector2(r.get_center().x, r.end.y - 8)
		var rad := minf(r.size.x * 0.45, r.size.y - 16)
		board.draw_arc(c, rad, PI, TAU, 48, UiSkin.EDGE, 2.0)
		var a0 := PI + (_zone - _zone_w * 0.5) * PI
		var a1 := PI + (_zone + _zone_w * 0.5) * PI
		var inside := absf(_needle - _zone) <= _zone_w * 0.5
		board.draw_arc(c, rad - 4, a0, a1, 16, UiSkin.OK if running else Color(UiSkin.OK, 0.4), 6.0)
		var an := PI + _needle * PI
		board.draw_line(c, c + Vector2(cos(an), sin(an)) * (rad - 2), (UiSkin.OK if inside else ACC) if running else UiSkin.DIM, 2.0)
		board.draw_circle(c, 3.0, TEXT)
		if running:
			var w := r.size.x * 0.25
			var bar := Rect2(Vector2(r.position.x + 8, r.position.y + 8), Vector2(w, 3))
			board.draw_rect(bar, Color(1, 1, 1, 0.08))
			board.draw_rect(Rect2(bar.position, Vector2(w * clampf(_t / CAL_TIME, 0.0, 1.0), 3)), ACC)
			# how much of the time so far was in the green
			var bar2 := Rect2(Vector2(r.end.x - 8 - w, r.position.y + 8), Vector2(w, 3))
			board.draw_rect(bar2, Color(1, 1, 1, 0.08))
			board.draw_rect(Rect2(bar2.position, Vector2(w * clampf(_inside / CAL_TIME * 1.15, 0.0, 1.0), 3)), UiSkin.OK)
			var f := get_theme_default_font()
			board.draw_string(f, bar.position + Vector2(0, 13), "čas", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, UiSkin.DIM)
			board.draw_string(f, bar2.position + Vector2(0, 13), "výsledek %d %%" % int(round(clampf(_inside / CAL_TIME * 1.15, 0.0, 1.0) * 100.0)),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 7, UiSkin.DIM)

func close() -> void:
	if Net.mini_result.is_connected(_on_result):
		Net.mini_result.disconnect(_on_result)
	if Net.base_changed.is_connected(_refresh):
		Net.base_changed.disconnect(_refresh)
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
		elif k == KEY_SPACE and kind == "research" and running:
			get_viewport().set_input_as_handled()
			_stop_marker()
		elif (k == KEY_SPACE or k == KEY_ENTER or k == KEY_KP_ENTER) and not running:
			get_viewport().set_input_as_handled()
			_start()
