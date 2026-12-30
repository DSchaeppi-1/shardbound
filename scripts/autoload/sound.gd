extends Node
## Procedural audio. Every sound is synthesised at startup into an
## AudioStreamWAV (no audio files: no CC0 audio host is reachable from the
## build environment). Deterministic (fixed seed), mono 16-bit 22.05 kHz.
##   Sound.play(name, pos)      one-shot (3D when pos is given) on the SFX bus
##   Sound.call_for(creature)    species call: body type sets the voice, size the pitch
##   ambience                    per-biome loop on the Ambience bus, crossfades on district change
## Sounds can be replaced by real recordings later: drop a WAV/OGG at
## res://assets/audio/<name>.(wav|ogg) and it wins over the synthesised one.

const RATE := 22050
const AUDIO_DIR := "res://assets/audio/"
const POOL := 16

var streams: Dictionary = {}      # name -> AudioStream
var ambience_name := ""
var night_level := 0.0
var night_name := ""              # current night loop stream key ("" = silent)
var _night: AudioStreamPlayer
var _rng := RandomNumberGenerator.new()
var _pool: Array = []
var _pool_i := 0
var _amb: Array = []              # two AudioStreamPlayer for crossfading
var _amb_i := 0


func _ready() -> void:
	_rng.seed = 1729
	_build_all()
	for i in POOL:
		var p := AudioStreamPlayer3D.new()
		p.bus = "SFX"
		p.unit_size = 8.0
		p.max_distance = 120.0
		add_child(p)
		_pool.append(p)
	for i in 2:
		var a := AudioStreamPlayer.new()
		a.bus = "Ambience"
		a.volume_db = -80.0
		add_child(a)
		_amb.append(a)
	Events.district_entered.connect(func(g: Dictionary): set_ambience(g.get("biome", "plaza") if not g.is_empty() else "plaza"))
	Events.district_entered.connect(func(g: Dictionary): set_music(g.get("biome", "plaza") if not g.is_empty() else "plaza"))
	_setup_mix()


## Release every stream at shutdown so no AudioStreamWAV outlives the engine.
func _exit_tree() -> void:
	shutdown()


# ------------------------------------------------------------------ music / mix

## Music layer: a procedural pad per biome (data/music.json) crossfaded on
## district change, plus a combat pulse that swells in with `set_combat()`.
## Pads are synthesised on a worker thread the first time a biome is heard.
## Stings duck the Music and Ambience buses; the Undercroft turns on reverb.
var music_cfg: Dictionary = {}
var music_name := ""             # biome whose pad is (or is about to be) playing
var combat_level := 0.0          # 0..1 target, eased
var _combat_now := 0.0
var _mus: Array = []             # two pad players (crossfade)
var _mus_i := 0
var _combat_player: AudioStreamPlayer = null
var _pads: Dictionary = {}       # biome -> AudioStreamWAV
var _pad_jobs: Dictionary = {}   # biome -> WorkerThreadPool task id
var _pad_out: Dictionary = {}    # biome -> PackedFloat32Array (filled by the worker)
var _pad_mutex := Mutex.new()
var _duck_amp: Array = []        # AudioEffectAmplify on Music / Ambience
var _reverb_idx := -1
var reverb_on := false
var ducked_until := 0


func _setup_mix() -> void:
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/music.json"))
	music_cfg = d if d is Dictionary else {"rate": 11025, "biomes": {}, "combat": {}, "music_db": -14.0, "combat_db": -10.0, "duck_db": -12.0}
	for i in 2:
		var m := AudioStreamPlayer.new()
		m.bus = "Music"
		m.volume_db = -80.0
		add_child(m)
		_mus.append(m)
	_combat_player = AudioStreamPlayer.new()
	_combat_player.bus = "Music"
	_combat_player.volume_db = -80.0
	add_child(_combat_player)
	for b in ["Music", "Ambience"]:
		var bi := AudioServer.get_bus_index(b)
		if bi < 0:
			continue
		var amp := AudioEffectAmplify.new()
		AudioServer.add_bus_effect(bi, amp, 0)
		_duck_amp.append(amp)
	var si := AudioServer.get_bus_index("SFX")
	if si >= 0:
		var rv := AudioEffectReverb.new()
		rv.room_size = 0.85
		rv.damping = 0.35
		rv.wet = 0.38
		rv.dry = 0.9
		rv.predelay_msec = 60.0
		AudioServer.add_bus_effect(si, rv)
		_reverb_idx = AudioServer.get_bus_effect_count(si) - 1
		AudioServer.set_bus_effect_enabled(si, _reverb_idx, false)


## Crossfade the music pad to `biome` (synthesised in the background if new).
func set_music(biome: String) -> void:
	if not (music_cfg.get("biomes", {}) as Dictionary).has(biome):
		biome = "plaza"
	if biome == music_name:
		return
	music_name = biome
	if _pads.has(biome):
		_start_pad(biome)
	elif not _pad_jobs.has(biome):
		var spec: Dictionary = music_cfg["biomes"][biome]
		_pad_jobs[biome] = WorkerThreadPool.add_task(_pad_job.bind(biome, spec, int(music_cfg.get("rate", 11025))))


func _pad_job(biome: String, spec: Dictionary, rate: int) -> void:
	var out := pad_samples(spec, rate, hash(biome))
	_pad_mutex.lock()
	_pad_out[biome] = out
	_pad_mutex.unlock()


func _start_pad(biome: String) -> void:
	var old: AudioStreamPlayer = _mus[_mus_i]
	_mus_i = 1 - _mus_i
	var nw: AudioStreamPlayer = _mus[_mus_i]
	nw.stream = _pads[biome]
	nw.volume_db = -40.0
	nw.play()
	var tw := create_tween().set_parallel(true)
	tw.tween_property(nw, "volume_db", float(music_cfg.get("music_db", -14.0)), 4.0)
	tw.tween_property(old, "volume_db", -80.0, 4.0)


## 0 = calm, 1 = boss fight. Eased in _process.
func set_combat(level: float) -> void:
	combat_level = clampf(level, 0.0, 1.0)
	if combat_level > 0.0 and _combat_player.stream == null:
		_combat_player.stream = _wav_rate(combat_samples(music_cfg.get("combat", {}), int(music_cfg.get("rate", 11025))), true, int(music_cfg.get("rate", 11025)))
		_combat_player.play()


## Duck Music + Ambience by duck_db for `secs` (stings, big moments).
func duck(secs: float) -> void:
	ducked_until = Time.get_ticks_msec() + int(secs * 1000.0)


func set_reverb(on: bool) -> void:
	reverb_on = on
	var si := AudioServer.get_bus_index("SFX")
	if si >= 0 and _reverb_idx >= 0:
		AudioServer.set_bus_effect_enabled(si, _reverb_idx, on)


func duck_db() -> float:
	return _duck_amp[0].volume_db if not _duck_amp.is_empty() else 0.0


func _process(dt: float) -> void:
	if _synth_task >= 0:
		_join_synth()
	if not _pad_jobs.is_empty():
		for b in _pad_jobs.keys():
			if WorkerThreadPool.is_task_completed(_pad_jobs[b]):
				WorkerThreadPool.wait_for_task_completion(_pad_jobs[b])
				_pad_jobs.erase(b)
				_pad_mutex.lock()
				var smp: PackedFloat32Array = _pad_out.get(b, PackedFloat32Array())
				_pad_out.erase(b)
				_pad_mutex.unlock()
				_pads[b] = _wav_rate(smp, true, int(music_cfg.get("rate", 11025)))
				if b == music_name:
					_start_pad(b)
	_combat_now = move_toward(_combat_now, combat_level, dt * (0.5 if combat_level > _combat_now else 0.25))
	if _combat_player:
		_combat_player.volume_db = -80.0 if _combat_now <= 0.01 else float(music_cfg.get("combat_db", -10.0)) + linear_to_db(_combat_now)
	var want := float(music_cfg.get("duck_db", -12.0)) if Time.get_ticks_msec() < ducked_until else 0.0
	for amp: AudioEffectAmplify in _duck_amp:
		amp.volume_db = move_toward(amp.volume_db, want, dt * (60.0 if want < amp.volume_db else 8.0))


## Pad: each bar's chord swells in and out (overlapping), detuned voice pairs,
## slow tremolo and a little breathy noise. Loops seamlessly (bars wrap).
static func pad_samples(spec: Dictionary, rate: int, seed_v: int) -> PackedFloat32Array:
	var chords: Array = spec.get("chords", [[0, 4, 7]])
	var bar := float(spec.get("bar", 3.0))
	var root := float(spec.get("root", 220.0))
	var wave := str(spec.get("wave", "sine"))
	var air := float(spec.get("air", 0.04))
	var nb := chords.size()
	var dur := bar * nb
	var n := int(dur * rate)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	for c in nb:
		var notes: Array = chords[c]
		var freqs: Array = []
		for st in notes:
			freqs.append(root * pow(2.0, float(st) / 12.0))
		var start := (float(c) - 0.35) * bar       # swell starts before the bar line
		var length := bar * 1.7
		var i0 := int(start * rate)
		var len_n := int(length * rate)
		for j in len_n:
			var t := float(j) / rate
			var env := sin(PI * t / length)
			env *= env
			var v := 0.0
			for k in freqs.size():
				var f: float = freqs[k]
				v += _osc(wave, f * t) + _osc(wave, f * 1.004 * t + 0.3)
			var idx := posmod(i0 + j, n)
			out[idx] += v * env * 0.045 / maxf(1.0, freqs.size() * 0.5)
	var y := 0.0
	for i in n:
		var t := float(i) / rate
		y += 0.05 * (rng.randf_range(-1.0, 1.0) - y)
		out[i] = out[i] * (0.85 + 0.15 * sin(TAU * t / dur * 4.0)) + y * air
	return out


## Combat layer: a low pulsing bass on the beat with off-beat ticks.
static func combat_samples(spec: Dictionary, rate: int) -> PackedFloat32Array:
	var bpm := float(spec.get("bpm", 120))
	var bars := int(spec.get("bars", 4))
	var root := float(spec.get("root", 55.0))
	var beat := 60.0 / bpm
	var n := int(beat * 4.0 * bars * rate)
	var out := PackedFloat32Array()
	out.resize(n)
	var notes := [0, 0, 3, -2]
	for i in n:
		var t := float(i) / rate
		var b := int(t / beat)
		var tb := t - b * beat
		var f := root * pow(2.0, float(notes[(b / 4) % notes.size()]) / 12.0)
		var kick := sin(TAU * (50.0 + 60.0 * exp(-tb * 30.0)) * tb) * exp(-tb * 9.0) * 0.6
		var bass := _osc("saw", f * t) * exp(-tb * 4.0) * 0.18
		var tick := 0.0
		var th := fposmod(t - beat * 0.5, beat)
		if th < 0.03:
			tick = sin(TAU * 3000.0 * th) * (1.0 - th / 0.03) * 0.08
		out[i] = kick + bass + tick
	return out


func _wav_rate(samples: PackedFloat32Array, loop: bool, rate: int) -> AudioStreamWAV:
	var w := _wav(samples, loop)
	w.mix_rate = rate
	return w


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		shutdown()   # before the scene tree is torn down


func shutdown() -> void:
	if _synth_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_synth_task)
		_synth_task = -1
		_synth_out = {}
	if _rain:
		_rain.stop()
		_rain.stream = null
	for jb in _pad_jobs.values():
		WorkerThreadPool.wait_for_task_completion(jb)
	_pad_jobs.clear()
	_pads.clear()
	if _combat_player:
		_combat_player.stop()
		_combat_player.stream = null
	for pl in _pool + _amb + _mus:
		if is_instance_valid(pl):
			pl.stop()
			pl.stream = null
	for ch in get_children():
		if ch is AudioStreamPlayer and not _amb.has(ch):
			ch.stop()
			ch.stream = null
	streams.clear()


# ------------------------------------------------------------------ playback

## Before the world scene is reloaded (quit to title): take the pooled 3D
## players back so they are not freed with the old scene.
func reclaim_pool() -> void:
	for p in _pool:
		if is_instance_valid(p) and p.get_parent() != self:
			p.stop()
			p.get_parent().remove_child(p)
			add_child(p)


func has_sound(n: String) -> bool:
	return streams.has(n)


## M20 subtitles: what a sound means, shown by the HUD when the option is on.
const CAPTIONS := {"boom": "[thunder]", "sting_boss": "[ominous horns - a guardian rises]", "call_quad": "[a beast growls]",
	"call_flyer": "[shrill calls overhead]", "call_biped": "[a deep hoot]", "tame": "[a creature settles - tamed]",
	"level_up": "[level up]", "chime": "[a soft chime]", "nova": "[a burst of power]", "land": "[heavy thud]"}
var _caption_ms: Dictionary = {}
var captions_sent := 0


func play(n: String, pos = null, pitch: float = 1.0, vol_db: float = 0.0) -> Node:
	var st: AudioStream = streams.get(n)
	if st == null:
		return null
	if CAPTIONS.has(n) and bool(Settings.get_value("subtitles")):
		var now := Time.get_ticks_msec()
		if now - int(_caption_ms.get(n, -10000)) > 2500:     # don't spam the same caption
			_caption_ms[n] = now
			captions_sent += 1
			var hud := get_tree().get_first_node_in_group("hud")
			if hud and hud.has_method("caption"):
				hud.caption(str(CAPTIONS[n]), pos)
	if n.begins_with("sting"):
		duck(st.get_length())
	if pos is Vector3 and get_tree().current_scene is Node3D:
		var p: AudioStreamPlayer3D = _pool[_pool_i]
		_pool_i = (_pool_i + 1) % POOL
		if p.get_parent() == null:
			add_child(p)
		if p.get_parent() != get_tree().current_scene:
			p.get_parent().remove_child(p)
			get_tree().current_scene.add_child(p)
		p.stream = st
		p.pitch_scale = pitch
		p.volume_db = vol_db
		p.global_position = pos
		p.play()
		return p
	var ui := AudioStreamPlayer.new()
	ui.bus = "SFX"
	ui.stream = st
	ui.pitch_scale = pitch
	ui.volume_db = vol_db
	add_child(ui)
	ui.finished.connect(ui.queue_free)
	ui.play()
	return ui


## FX events map onto sounds (FX.play calls this).
func for_fx(fx_name: String, where: Vector3, scale: float) -> void:
	var map := {"hit": "hit", "build": "build", "tame": "tame", "heart": "chime", "light_nova": "nova"}
	if map.has(fx_name):
		play(map[fx_name], where, clampf(1.15 - scale * 0.12, 0.6, 1.3))


## Creature voice: quad = growl, flyer = chirp, biped = hoot. Bigger = deeper.
func call_for(c: Node3D, kind: String = "call") -> Node:
	var def: Dictionary = c.get("def") if c.get("def") is Dictionary else {}
	var body: String = def.get("body", "quad")
	var voice := "call_" + (body if body in ["quad", "flyer", "biped"] else "quad")
	var size := float(def.get("size", 1.0))
	var pitch := clampf(1.5 / sqrt(maxf(size, 0.2)), 0.35, 2.0) * randf_range(0.93, 1.07)   # not _rng: the synth worker owns it
	if kind == "aggro":
		pitch *= 0.85
	return play(voice, c.global_position + Vector3.UP, pitch, -2.0 if kind == "call" else 2.0)


var _rain: AudioStreamPlayer = null
var rain_level := 0.0


## Weather rain loop, 0 = off .. 1 = downpour.
func set_rain(v: float) -> void:
	rain_level = clampf(v, 0.0, 1.0)
	if _rain == null:
		if not streams.has("amb_rain"):
			return
		_rain = AudioStreamPlayer.new()
		_rain.bus = "Ambience"
		_rain.stream = streams["amb_rain"]
		add_child(_rain)
	if rain_level <= 0.01:
		if _rain.playing:
			_rain.stop()
		return
	if not _rain.playing:
		_rain.play()
	_rain.volume_db = linear_to_db(rain_level) - 2.0


## Night layer: 0 (day) .. 1 (deep night); its loop follows the district.
func set_night(v: float) -> void:
	night_level = clampf(v, 0.0, 1.0)
	var key := "night_" + ambience_name.trim_prefix("amb_")
	if not streams.has(key):
		key = ""
	if _night == null:
		_night = AudioStreamPlayer.new()
		_night.bus = "Ambience"
		_night.volume_db = -80.0
		add_child(_night)
	if key == "" or night_level <= 0.02:
		if _night.playing:
			_night.stop()
		night_name = ""
		return
	if night_name != key:
		night_name = key
		_night.stream = streams[key]
		_night.play()
	elif not _night.playing:
		_night.play()
	_night.volume_db = linear_to_db(night_level) - 4.0


func set_ambience(biome: String) -> void:
	if not loops_ready:
		_want_ambience = biome
		return
	var n := "amb_" + biome
	if not streams.has(n):
		n = "amb_plaza"
	if n == ambience_name:
		return
	ambience_name = n
	if night_level > 0.02:
		set_night(night_level)   # swap the night loop with the district
	var old: AudioStreamPlayer = _amb[_amb_i]
	_amb_i = 1 - _amb_i
	var new: AudioStreamPlayer = _amb[_amb_i]
	new.stream = streams[n]
	new.volume_db = -40.0
	new.play()
	var tw := create_tween().set_parallel(true)
	tw.tween_property(new, "volume_db", -6.0, 2.5)
	tw.tween_property(old, "volume_db", -80.0, 2.5)


# ------------------------------------------------------------------ synthesis

func _build_all() -> void:
	streams["hit"] = _wav(_env_noise(0.18, 25.0, 0.6, 900.0), false)
	streams["harvest_wood"] = _wav(_mix(_tone(0.16, 180.0, 28.0, "sine"), _env_noise(0.12, 40.0, 0.35, 1500.0)), false)
	streams["harvest_stone"] = _wav(_mix(_tone(0.1, 900.0, 45.0, "tri"), _env_noise(0.1, 50.0, 0.5, 4000.0)), false)
	streams["build"] = _wav(_mix(_tone(0.22, 120.0, 18.0, "sine"), _env_noise(0.2, 22.0, 0.4, 700.0)), false)
	streams["ui_click"] = _wav(_tone(0.05, 1400.0, 60.0, "sine"), false)
	streams["ui_open"] = _wav(_sweep(0.14, 500.0, 900.0, 18.0, "sine", 0.35), false)
	streams["ui_hover"] = _wav(_tone(0.04, 1900.0, 80.0, "sine"), false)
	streams["ui_confirm"] = _wav(_mix(_tone(0.25, 660.0, 12.0, "sine"), _tone(0.25, 990.0, 14.0, "sine")), false)
	streams["chime"] = _wav(_mix(_tone(0.6, 880.0, 5.0, "sine"), _tone(0.6, 1320.0, 6.0, "sine")), false)
	streams["coin"] = _wav(_mix(_tone(0.22, 2350.0, 16.0, "sine"), _arp([1760.0, 2640.0], 0.05, "tri")), false)
	streams["tame"] = _wav(_arp([523.0, 659.0, 784.0, 1046.0], 0.11, "tri"), false)
	streams["level_up"] = _wav(_arp([392.0, 523.0, 659.0, 784.0, 1046.0], 0.1, "sine"), false)
	streams["cast"] = _wav(_sweep(0.35, 300.0, 1200.0, 7.0, "saw", 0.3), false)
	streams["nova"] = _wav(_mix(_sweep(0.6, 1500.0, 200.0, 4.0, "sine", 0.4), _env_noise(0.6, 5.0, 0.3, 2500.0)), false)
	streams["boom"] = _wav(_mix(_sweep(0.9, 90.0, 30.0, 3.5, "sine", 0.9), _env_noise(0.9, 4.0, 0.5, 300.0)), false)
	streams["call_quad"] = _wav(_growl(0.7, 110.0), false)
	streams["call_flyer"] = _wav(_chirps(0.5, 1800.0, 3), false)
	streams["call_biped"] = _wav(_hoot(0.6, 330.0), false)
	streams["amb_rain"] = _wav(_rain_loop(5.0), true)
	streams["step_grass"] = _wav(_env_noise(0.12, 32.0, 0.35, 1800.0), false)
	streams["step_stone"] = _wav(_mix(_env_noise(0.07, 60.0, 0.45, 3500.0), _tone(0.06, 420.0, 70.0, "tri")), false)
	streams["step_sand"] = _wav(_mix(_env_noise(0.14, 28.0, 0.3, 5000.0), _env_noise(0.1, 40.0, 0.2, 600.0)), false)
	streams["step_wood"] = _wav(_mix(_tone(0.1, 160.0, 40.0, "sine"), _env_noise(0.06, 70.0, 0.25, 1200.0)), false)
	streams["step_snow"] = _wav(_env_noise(0.16, 22.0, 0.32, 900.0), false)
	streams["step_water"] = _wav(_mix(_sweep(0.18, 900.0, 300.0, 20.0, "sine", 0.18), _env_noise(0.2, 16.0, 0.4, 2800.0)), false)
	streams["sting_boss"] = _wav(_sting(2.6), false)
	streams["land"] = _wav(_mix(_tone(0.2, 70.0, 18.0, "sine"), _env_noise(0.18, 20.0, 0.5, 700.0)), false)
	# M23 creature abilities.
	streams["breath_fire"] = _wav(_mix(_env_noise(1.0, 2.2, 0.7, 1100.0), _sweep(1.0, 150.0, 55.0, 2.5, "saw", 0.22)), false)
	streams["breath_spark"] = _wav(_mix(_env_noise(0.8, 3.0, 0.5, 6500.0), _sweep(0.8, 2400.0, 900.0, 4.0, "saw", 0.12)), false)
	streams["breath_hiss"] = _wav(_env_noise(0.7, 3.5, 0.45, 4200.0), false)
	streams["ping"] = _wav(_mix(_sweep(0.45, 500.0, 1500.0, 7.0, "sine", 0.35), _tone(1.1, 1500.0, 3.5, "sine")), false)
	streams["shimmer"] = _wav(_mix(_sweep(0.7, 900.0, 2600.0, 4.5, "sine", 0.25), _env_noise(0.7, 5.0, 0.12, 7000.0)), false)
	var thump := _mix(_tone(0.16, 52.0, 26.0, "sine"), _env_noise(0.08, 60.0, 0.25, 220.0))
	var beat := PackedFloat32Array()
	beat.append_array(thump)
	beat.resize(int(RATE * 0.24))
	beat.append_array(thump)
	streams["heartbeat"] = _wav(beat, false)
	# The long loops (~0.8 s of synthesis) are built on a worker thread so the
	# first frame is not held up; they join `streams` in _process.
	_synth_task = WorkerThreadPool.add_task(_synth_loops)
	_load_overrides()


var _synth_task := -1
var _synth_out: Dictionary = {}       # name -> PackedFloat32Array (worker -> main)
var _want_ambience := ""              # requested before the loops were ready
var loops_ready := false


func _synth_loops() -> void:
	var out := {}
	for biome in ["plaza", "city", "jungle", "swamp", "volcanic", "undercroft"]:
		out["amb_" + biome] = _ambience(biome, 6.0)
	for biome in ["plaza", "city", "jungle", "swamp", "volcanic"]:
		out["night_" + biome] = _night_layer(biome, 5.0)
	_synth_out = out


## Main thread: adopt the worker's loops once it is done (returns true then).
## block = wait for it (tests, shutdown).
func _join_synth(block: bool = false) -> bool:
	if _synth_task < 0:
		return loops_ready
	if not block and not WorkerThreadPool.is_task_completed(_synth_task):
		return false
	WorkerThreadPool.wait_for_task_completion(_synth_task)
	_synth_task = -1
	for k in _synth_out:
		if not streams.has(k):      # a real recording dropped in assets/audio wins
			streams[k] = _wav(_synth_out[k], true)
	_synth_out = {}
	loops_ready = true
	if _want_ambience != "":
		var w := _want_ambience
		_want_ambience = ""
		set_ambience(w)
	return true


func wait_loops() -> void:
	_join_synth(true)


func _load_overrides() -> void:
	for n in streams.keys():
		for ext in ["ogg", "wav"]:
			var path: String = AUDIO_DIR + n + "." + ext
			if ResourceLoader.exists(path):
				streams[n] = load(path)
				break


func _wav(samples: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = samples.size()
	return w


static func _osc(kind: String, ph: float) -> float:
	match kind:
		"saw": return 2.0 * fposmod(ph, 1.0) - 1.0
		"tri": return 1.0 - 4.0 * absf(fposmod(ph, 1.0) - 0.5)
		"square": return 1.0 if fposmod(ph, 1.0) < 0.5 else -1.0
	return sin(ph * TAU)


func _tone(dur: float, freq: float, decay: float, kind: String) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		out[i] = _osc(kind, freq * t) * exp(-decay * t) * 0.6 * minf(1.0, t * 400.0)
	return out


func _sweep(dur: float, f0: float, f1: float, decay: float, kind: String, amp: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		ph += lerpf(f0, f1, t / dur) / RATE
		out[i] = _osc(kind, ph) * exp(-decay * t) * amp * minf(1.0, t * 200.0)
	return out


## White noise through a one-pole low-pass at `cutoff` Hz, exponential decay.
func _env_noise(dur: float, decay: float, amp: float, cutoff: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var a := clampf(TAU * cutoff / RATE, 0.0, 1.0)
	var y := 0.0
	for i in n:
		var t := float(i) / RATE
		y += a * (_rng.randf_range(-1.0, 1.0) - y)
		out[i] = y * exp(-decay * t) * amp * 3.0
	return out


func _mix(a: PackedFloat32Array, b: PackedFloat32Array) -> PackedFloat32Array:
	var out := a.duplicate() if a.size() >= b.size() else b.duplicate()
	var other := b if a.size() >= b.size() else a
	for i in other.size():
		out[i] += other[i]
	return out


func _arp(freqs: Array, step: float, kind: String) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int((freqs.size() * step + 0.4) * RATE))
	for k in freqs.size():
		var note := _tone(0.4, freqs[k], 7.0, kind)
		var off := int(k * step * RATE)
		for i in note.size():
			if off + i < out.size():
				out[off + i] += note[i] * 0.7
	return out


## Growl: saw with slow vibrato and a rough amplitude flutter.
func _growl(dur: float, freq: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var y := 0.0
	for i in n:
		var t := float(i) / RATE
		var env := sin(PI * t / dur)
		ph += freq * (1.0 + 0.08 * sin(TAU * 5.0 * t) - 0.25 * t / dur) / RATE
		var flutter := 0.7 + 0.3 * sin(TAU * 31.0 * t)
		y += 0.25 * (_osc("saw", ph) - y)      # soften the saw
		out[i] = y * env * flutter * 0.7
	return out


func _chirps(dur: float, freq: float, count: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(dur * RATE))
	var seg := dur / count
	for k in count:
		var c := _sweep(seg * 0.7, freq * 0.8, freq * 1.3, 9.0, "sine", 0.45)
		var off := int(k * seg * RATE)
		for i in c.size():
			if off + i < out.size():
				out[off + i] += c[i]
	return out


func _hoot(dur: float, freq: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		var env := sin(PI * minf(t / (dur * 0.45), 1.0)) if t < dur * 0.45 else sin(PI * (t - dur * 0.5) / (dur * 0.5)) * float(t > dur * 0.5)
		out[i] = sin(TAU * freq * t * (1.0 - 0.1 * t)) * env * 0.5
	return out


## Seamless-ish loops: filtered wind bed plus a biome layer. The last 0.25 s
## crossfades into the start so the loop point does not click.
func _ambience(biome: String, dur: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var y := 0.0
	var y2 := 0.0
	for i in n:
		var t := float(i) / RATE
		var gust := 0.6 + 0.4 * sin(TAU * t / dur * 2.0) * sin(TAU * t / dur * 3.0)
		y += 0.02 * (_rng.randf_range(-1.0, 1.0) - y)
		out[i] = y * 2.2 * gust
	match biome:
		"jungle":
			for k in 10:
				_stamp(out, _chirps(0.25, _rng.randf_range(2200.0, 3600.0), 2), _rng.randf_range(0.0, dur - 0.3), 0.35)
		"swamp":
			for k in 9:
				_stamp(out, _tone(0.18, _rng.randf_range(140.0, 220.0), 14.0, "square"), _rng.randf_range(0.0, dur - 0.2), 0.18)
		"volcanic":
			for i in n:
				var t := float(i) / RATE
				y2 += 0.004 * (_rng.randf_range(-1.0, 1.0) - y2)
				out[i] += y2 * 6.0 + sin(TAU * 38.0 * t) * 0.05
		"city":
			for i in n:
				out[i] += sin(TAU * 60.0 * float(i) / RATE) * 0.03
			for k in 2:
				_stamp(out, _mix(_tone(1.5, 523.0, 2.0, "sine"), _tone(1.5, 1046.0, 2.5, "sine")), _rng.randf_range(0.0, dur - 1.6), 0.12)
		"undercroft":
			for k in 7:
				_stamp(out, _tone(0.3, _rng.randf_range(1800.0, 2600.0), 18.0, "sine"), _rng.randf_range(0.0, dur - 0.35), 0.25)   # drips
	var xf := int(0.25 * RATE)
	for i in xf:
		var w := float(i) / xf
		out[i] = out[i] * w + out[n - xf + i] * (1.0 - w)
	out.resize(n - xf)
	return out


## Night loops: crickets everywhere but the lava fields, plus per-district
## voices - tree frogs + katydids (jungle), a croaking chorus (swamp), ember
## crackle and a deep vent rumble (volcanic), a far owl (plaza / city).
func _night_layer(biome: String, dur: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	if biome != "volcanic":
		var voices := 3 if biome == "jungle" or biome == "swamp" else 2
		for v in voices:
			var f := _rng.randf_range(3800.0, 5200.0)
			var pulse := _rng.randf_range(24.0, 34.0)      # wing strokes per second
			var chirp := _rng.randf_range(1.2, 2.4)         # chirp groups per second
			var ph := _rng.randf()
			var g := 0.05 if biome == "city" else 0.08
			for i in n:
				var t := float(i) / RATE
				var grp := maxf(0.0, sin(TAU * (chirp * t + ph)))
				var stroke := maxf(0.0, sin(TAU * pulse * t))
				out[i] += sin(TAU * f * t) * stroke * stroke * grp * g
	match biome:
		"jungle":
			for k in 14:
				_stamp(out, _chirps(0.18, _rng.randf_range(1400.0, 2200.0), 2), _rng.randf_range(0.0, dur - 0.25), 0.22)   # tree frogs
			for i in n:
				var t := float(i) / RATE
				out[i] += sin(TAU * 6500.0 * t) * maxf(0.0, sin(TAU * 3.0 * t)) * 0.025   # katydid buzz
		"swamp":
			for k in 26:
				var f0 := _rng.randf_range(90.0, 170.0)
				_stamp(out, _mix(_tone(0.22, f0, 11.0, "square"), _tone(0.22, f0 * 1.5, 14.0, "tri")), _rng.randf_range(0.0, dur - 0.25), 0.16)
		"volcanic":
			var y := 0.0
			for i in n:
				var t := float(i) / RATE
				y += 0.002 * (_rng.randf_range(-1.0, 1.0) - y)
				out[i] += y * 7.0 + sin(TAU * 31.0 * t) * 0.03
			for k in 90:
				_stamp(out, _env_noise(0.015, 260.0, 0.5, 7000.0), _rng.randf_range(0.0, dur - 0.03), _rng.randf_range(0.08, 0.3))   # ember pops
		"plaza", "city":
			_stamp(out, _hoot(0.6, 300.0), _rng.randf_range(0.5, dur - 1.6), 0.12)
			_stamp(out, _hoot(0.6, 300.0), _rng.randf_range(0.5, dur - 1.6), 0.09)
	var xf := int(0.25 * RATE)
	for i in xf:
		var w := float(i) / xf
		out[i] = out[i] * w + out[n - xf + i] * (1.0 - w)
	out.resize(n - xf)
	return out


## Boss sting: a low minor brass-like chord swelling in with a timpani hit.
func _sting(dur: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var freqs := [73.4, 87.3, 110.0, 146.8]   # D minor-ish stack
	var ys := [0.0, 0.0, 0.0, 0.0]
	var ph := [0.0, 0.0, 0.0, 0.0]
	for i in n:
		var t := float(i) / RATE
		var env := smoothstep(0.0, 0.9, t) * (1.0 - smoothstep(dur - 0.8, dur, t))
		var v := 0.0
		for k in 4:
			ph[k] += freqs[k] * (1.0 + 0.003 * sin(TAU * 5.0 * t + k)) / RATE
			ys[k] += (0.06 + 0.12 * env) * (_osc("saw", ph[k]) - ys[k])   # brighter as it swells
			v += ys[k]
		out[i] = v * 0.22 * env
	_stamp(out, _mix(_sweep(0.6, 90.0, 45.0, 6.0, "sine", 0.9), _env_noise(0.5, 9.0, 0.4, 400.0)), 0.0, 0.8)
	return out


## Rain: bright filtered noise hiss plus dense random drop ticks; crossfaded loop.
func _rain_loop(dur: float) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var y := 0.0
	var y2 := 0.0
	for i in n:
		var w := _rng.randf_range(-1.0, 1.0)
		y += 0.35 * (w - y)          # hiss
		y2 += 0.05 * (w - y2)        # body
		out[i] = (y - y2) * 0.55 + y2 * 0.6
	for k in 260:
		_stamp(out, _tone(0.02, _rng.randf_range(2500.0, 6000.0), 120.0, "sine"), _rng.randf_range(0.0, dur - 0.05), 0.12)
	var xf := int(0.25 * RATE)
	for i in xf:
		var t := float(i) / xf
		out[i] = out[i] * t + out[n - xf + i] * (1.0 - t)
	out.resize(n - xf)
	return out


func _stamp(dst: PackedFloat32Array, src: PackedFloat32Array, at: float, gain: float) -> void:
	var off := int(at * RATE)
	for i in src.size():
		if off + i < dst.size():
			dst[off + i] += src[i] * gain
