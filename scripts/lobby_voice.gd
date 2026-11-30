extends Node
## Voice outside the mission: in the lobby and on the globe the team can plan.
## Plain voice (no distance, no radio), same 11 kHz mu-law stream as in the mission.
## Also the microphone test: your own voice played back a moment later, and the level.

const Voice := preload("res://scripts/voice.gd")
const DSP := preload("res://scripts/voice_dsp.gd")
var mic: AudioStreamPlayer
var capture: AudioEffectCapture
var dsp := DSP.new()       # (0.62) filters, noise floor, level, voice activation, pre-roll
var _acc := PackedFloat32Array()
var _chan := {}            # peer -> {player, rx, last}
var testing := false       # microphone test: hear yourself
var _echo: AudioStreamPlayer
var _echo_pb: AudioStreamGeneratorPlayback
var _echo_up: DSP.Up
var talking := false
var _mission_feed := PackedFloat32Array()   # what the mission's Voice takes each frame
# diagnostics for the settings screen: is the microphone delivering, is anything going out / coming in
var frames_in := 0          # raw microphone frames in the last second
var _frames_acc := 0
var _stat_t := 0.0
var sent := 0
var received := 0
var opened_at := 0
var _retries := 0
var _since_open := 0
var dbg_rx := PackedFloat32Array()
# (2026-11-28) diagnostics for the performance log (is it the line, the game, or the microphone?)
var _cap_last_ms := 0       # last time the microphone delivered anything
var _cap_gap := 0           # longest wait for the microphone since the last report (ms)
var _snap := {}             # peer -> stats at the last report
var _sent_snap := 0
var _disc_snap := 0
var _no_game := false

func _ready() -> void:
	name = "LobbyVoice"

## In a real mission the mission's own Voice takes the microphone. A co-op client walking our
## base alone (an offline copy) still talks to the team on the globe through the lobby voice.
func _in_mission() -> bool:
	var sc := get_tree().current_scene
	return sc != null and sc.name == "Mission" and not (sc.has_method("local") and sc.local())

## One reader of the microphone for the whole game (menu test, lobby, globe and the mission).
func _want_mic() -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	if testing:
		return true
	if (Game.voice_mode == "off" and not Game.mic_live) or (Game.autotest() != "" and not Game.autotest().begins_with("mic")):
		return false
	return Net.is_online() or _in_mission()

## The mission's Voice: everything heard since the last call (already resampled and levelled).
func take_for_mission() -> PackedFloat32Array:
	var out := _mission_feed
	_mission_feed = PackedFloat32Array()
	return out

## (2026-11-26) Když se hra nenačte celá (Game se nezkompiluje, např. chybí PerfLog v cache tříd
## při spuštění bez importu), Game je null a tenhle _process plnil log chybou každý snímek (1 GB).
func _process(delta: float) -> void:
	if Game == null:
		if not _no_game:
			_no_game = true
			push_error("LobbyVoice: autoload Game se nenačetl, hlas vypnutý")
		return
	_pump(delta)
	var want := _want_mic()
	if want and mic == null:
		_open()
	elif not want and mic != null:
		if Game.autotest() != "":
			print("[MIC] closing: online=%s mission=%s mode=%s scene=%s" % [Net.is_online(), _in_mission(), Game.voice_mode, get_tree().current_scene.name if get_tree().current_scene else "-"])
		mic.queue_free()
		mic = null
		capture = null
		_acc.clear()
	if mic == null:
		Game.mic_level = lerpf(Game.mic_level, 0.0, 0.2)
		return
	var fresh := PackedFloat32Array()
	var n := capture.get_frames_available() if capture else 0
	_frames_acc += n
	var now_ms := Time.get_ticks_msec()
	if n > 0:
		if _cap_last_ms > 0:
			_cap_gap = maxi(_cap_gap, now_ms - _cap_last_ms)
		_cap_last_ms = now_ms
	# Windows sometimes opens the device silently dead: try again a few times
	_since_open += n
	if _since_open == 0 and Time.get_ticks_msec() - opened_at > 2500 and _retries < 3:
		_retries += 1
		reopen()
		return
	_stat_t += delta
	if _stat_t >= 1.0:
		frames_in = int(_frames_acc / _stat_t)
		_frames_acc = 0
		_stat_t = 0.0
	if n > 0:
		fresh = dsp.process(capture.get_buffer(n), AudioServer.get_mix_rate(), Game.mic_gain, Game.mic_clean, Game.mic_gate)
	if fresh.size() > 0:
		Game.mic_level = lerpf(Game.mic_level, dsp.level, 0.5)
	if testing:
		_play_echo(fresh)
	if _in_mission():
		_mission_feed.append_array(fresh)
		if _mission_feed.size() > Voice.RATE:      # nobody took it (no Voice node): keep a second at most
			_mission_feed = _mission_feed.slice(_mission_feed.size() - Voice.RATE)
		return
	if not Net.is_online() or multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	var out := transmit(fresh, Input.is_action_pressed("talk") or Input.is_action_pressed("radio_talk"), Game.voice_mode == "open" or Game.mic_live, delta)
	if out.is_empty():
		_acc.clear()
		return
	_acc.append_array(out)
	var chunk := int(Voice.RATE * Voice.CHUNK)
	while _acc.size() >= chunk:
		var part := _acc.slice(0, chunk)
		_acc = _acc.slice(chunk)
		_lobby_voice.rpc(dsp.packet(part), false, false)
		sent += 1

## (0.62) Push-to-talk / voice activation with pre-roll and tail; what to send now.
## The mission's Voice calls this too (only one of them reads the microphone at a time).
func transmit(fresh: PackedFloat32Array, ptt: bool, open: bool, delta: float) -> PackedFloat32Array:
	var out := dsp.transmit(fresh, ptt, open, delta)
	talking = dsp.talking
	return out

## The microphone the player picked in the settings (or the system default).
static func apply_device() -> void:
	var want: String = Game.mic_device
	if want != "" and want in AudioServer.get_input_device_list():
		AudioServer.input_device = want
	else:
		AudioServer.input_device = "Default"

## Close and reopen (after choosing another device).
func reopen() -> void:
	if mic:
		mic.queue_free()
		mic = null
		capture = null

func _open() -> void:
	apply_device()
	opened_at = Time.get_ticks_msec()
	_since_open = 0
	capture = DSP.mic_bus()
	mic = AudioStreamPlayer.new()
	mic.stream = AudioStreamMicrophone.new()
	mic.bus = "Mic"
	add_child(mic)
	mic.play()

## The microphone test: what you say comes back about half a second later.
func _play_echo(fresh: PackedFloat32Array) -> void:
	if _echo == null:
		_echo = AudioStreamPlayer.new()
		var g := DSP.generator()
		g.buffer_length = 1.0
		_echo.stream = g
		_echo_up = DSP.Up.new()
		add_child(_echo)
		_echo.play()
		_echo_pb = _echo.get_stream_playback()
		# half a second of silence first, so you hear yourself after you speak
		var pad := PackedVector2Array()
		pad.resize(int(g.mix_rate * 0.5))
		_echo_pb.push_buffer(pad)
	var d := DSP.decode(DSP.encode(fresh))     # exactly what the others will hear
	var fr := _echo_up.run(d)
	if _echo_pb.can_push_buffer(fr.size()):
		_echo_pb.push_buffer(fr)

func stop_test() -> void:
	testing = false
	if _echo:
		_echo.queue_free()
		_echo = null

## (0.70) The one voice channel of the whole game: lobby, globe, soldier creation, the transporter
## and the mission all send and hear through here, so two players in different parts of the game
## still hear each other. In a mission the mission's Voice plays it from the speaker's head (and
## over the radio); anybody it cannot place (not in my mission) is heard plainly.
## Unreliable (not ordered): the jitter buffer puts late and swapped packets back in order itself.
@rpc("any_peer", "unreliable", "call_remote", 3)
func _lobby_voice(pkt: PackedByteArray, radio: bool, may_mimic: bool) -> void:
	if pkt.size() < 2:
		return
	var from := multiplayer.get_remote_sender_id()
	received += 1
	var vm := _mission_voice()
	if vm and vm.on_packet(from, pkt, radio, may_mimic):
		return
	var ch := _flat(from)
	(ch["player"] as AudioStreamPlayer).volume_db = linear_to_db(maxf(0.001, Game.peer_volume(Net.roster.get(from, {}).get("name", ""))))
	ch["last"] = Time.get_ticks_msec()
	var smp := DSP.decode(pkt.slice(1))
	if Game.autotest().begins_with("mic"):
		dbg_rx.append_array(smp)
	(ch["rx"] as DSP.Rx).push(pkt[0], smp)

## The mission's Voice node, when I am in a real (shared) mission.
func _mission_voice() -> Node:
	if not _in_mission():
		return null
	return get_tree().current_scene.get_node_or_null("Voice")

## A plain (not positional) playback channel for one teammate.
func _flat(from: int) -> Dictionary:
	if _chan.has(from) and is_instance_valid(_chan[from]["player"]):
		return _chan[from]
	var ap := AudioStreamPlayer.new()
	ap.stream = DSP.generator()       # (0.71) 48 kHz, upsampled by us
	ap.bus = "Voice"
	add_child(ap)
	ap.play()
	var pb0 := ap.get_stream_playback()
	_chan[from] = {"player": ap, "rx": DSP.Rx.new(pb0, pb0.get_frames_available(), DSP.UP), "last": 0}
	return _chan[from]

## Every frame: feed the plain channels' sound buffers (jitter buffer, fill-ins, fade-outs).
func _pump(delta: float) -> void:
	for k in _chan.keys():
		var ch: Dictionary = _chan[k]
		if not is_instance_valid(ch["player"]):
			_chan.erase(k)
			continue
		(ch["rx"] as DSP.Rx).pump(delta)

## (2026-11-28) Lines for the performance log's 30 s summary: my microphone (does it deliver
## the full mix rate, did the capture overflow, longest wait for data) and for every teammate
## what came in and how it played (lost on the line, came too late, the sound card ran dry =
## audible holes, the cushion and the measured jitter). Network loss/jitter from ENet too.
func voice_report() -> PackedStringArray:
	var out := PackedStringArray()
	if not Net.is_online():
		return out
	var mix := AudioServer.get_mix_rate()
	var disc := capture.get_discarded_frames() if capture else 0
	if mic != null:
		out.append("    hlas – můj mikrofon: %d / %d vzorků za s%s, přetečení %d, nejdelší čekání %d ms, odesláno %d paketů, režim %s" % [
			frames_in, int(mix), " (MÁLO – mikrofon nestíhá, zkus ve Windows nastavit 48 kHz)" if frames_in > 0 and frames_in < mix * 0.97 else "",
			disc - _disc_snap, _cap_gap, sent - _sent_snap, "otevřený" if Game.voice_mode == "open" or Game.mic_live else ("Tab" if Game.voice_mode != "off" else "vypnutý")])
	else:
		out.append("    hlas – můj mikrofon zavřený, odesláno %d paketů" % (sent - _sent_snap))
	_disc_snap = disc
	_sent_snap = sent
	_cap_gap = 0
	var vm := _mission_voice()
	var peers := {}
	for k in _chan:
		peers[k] = _chan[k]["rx"]
	if vm:
		for k in vm._chan:
			peers[k] = vm._chan[k]["rx_near"]
	for k in peers:
		var rx: DSP.Rx = peers[k]
		var cur := {"r": rx.received, "l": rx.lost, "late": rx.late, "g": rx.gaps, "d": rx.dropped, "u": rx.underruns}
		var old: Dictionary = _snap.get(k, {"r": 0, "l": 0, "late": 0, "g": 0, "d": 0, "u": 0})
		if rx.received < int(old["r"]):
			old = {"r": 0, "l": 0, "late": 0, "g": 0, "d": 0, "u": 0}    # a new channel (new mission)
		_snap[k] = cur
		var got: int = cur["r"] - int(old["r"])
		if got <= 0:
			continue
		var line: Dictionary = Net.line_of(k) if multiplayer.is_server() else Net.line_of(1)
		out.append("    hlas od %s: přišlo %d paketů (%.0f s řeči), ztracených %d, pozdě %d, vyschlo %d, přeskočeno %d → slyšitelných děr %d | polštář %d ms, kolísání hlasu %d ms, nejhorší snímek %d ms | síť k hostiteli: ping %d ms ±%s ms, ztráty %s" % [
			str(Net.roster.get(k, {}).get("name", k)), got, got * Voice.CHUNK, cur["l"] - int(old["l"]), cur["late"] - int(old["late"]),
			cur["u"] - int(old["u"]), cur["d"] - int(old["d"]), cur["g"] - int(old["g"]) + cur["l"] - int(old["l"]),
			int(rx.target() * 1000.0), int(rx.jitter * 1000.0), int(DSP.Rx.worst * 1000.0),
			Net.ping_of(k if multiplayer.is_server() else Net.my_id()), str(line.get("var", "?")), ("%.1f %%" % (float(line["loss"]) * 100.0)) if line.has("loss") else "?"])
	return out

## (0.70) Line quality towards each teammate's voice: lost / late / ran dry, and the cushion.
func quality(peer: int) -> Dictionary:
	var rx: DSP.Rx = null
	if _chan.has(peer):
		rx = _chan[peer]["rx"]
	var vm := _mission_voice()
	if vm and vm._chan.has(peer):
		rx = vm._chan[peer]["rx_near"]
	if rx == null or rx.received == 0:
		return {}
	return {"loss": float(rx.lost) / maxf(1.0, rx.received + rx.lost), "jitter": rx.jitter, "target": rx.target(), "dry": rx.underruns}

## Who is speaking right now (for the lobby list).
func speaking(peer: int) -> bool:
	if peer == Net.my_id():
		return talking
	return _chan.has(peer) and Time.get_ticks_msec() - int(_chan[peer]["last"]) < 300

## (0.61) For the lobby list: is my microphone off, on Tab, open, or open but silent (a dead device).
func mic_state() -> String:
	if Game.voice_mode == "off" and not Game.mic_live:
		return "off"
	if mic != null and Time.get_ticks_msec() - opened_at > 3000 and frames_in == 0:
		return "dead"
	return "open" if Game.voice_mode == "open" or Game.mic_live else "ptt"

## (0.71) The host's alien mimicry and a dead man's radio for one machine; played only if that
## machine is still in the mission (it may already be in the transporter or the menu).
@rpc("authority", "call_remote", "reliable")
func _voice_fx(method: String, args: Array) -> void:
	var vm := _mission_voice()
	if vm and method in ["_mimic", "_dead_radio"]:
		vm.callv(method, args)
