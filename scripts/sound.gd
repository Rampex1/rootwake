extends Node
## Music and sound effects. View only: main and the HUD say what happened (a cue name); the
## pure maps below turn card effects (EffectsView.plan) and settler steps into cues. Files are
## baked by tools/bake_audio.sh (sources: assets/LICENSES.md); swap a sound by editing its row.

const GameState = preload("res://scripts/game_state.gd")

const MUSIC := "res://assets/audio/music/forest_whisper.ogg"
const SFX := "res://assets/audio/sfx/"
const CUES := {  # cue -> its variants (one is picked at random)
	# interface
	"hover": [SFX + "hover_1.ogg"], "pick": [SFX + "pick_1.ogg", SFX + "pick_2.ogg"], "cancel": [SFX + "cancel_1.ogg"], "click": [SFX + "click_1.ogg"],
	"undo": [SFX + "undo_1.ogg"], "fly": [SFX + "fly_1.ogg", SFX + "fly_2.ogg", SFX + "fly_3.ogg"],
	# card effects
	"chime": [SFX + "chime_1.ogg", SFX + "chime_2.ogg", SFX + "chime_3.ogg"], "awaken": [SFX + "awaken_1.ogg"], "root": [SFX + "root_1.ogg", SFX + "root_2.ogg"],
	"rumble": [SFX + "rumble_1.ogg", SFX + "rumble_2.ogg", SFX + "rumble_3.ogg"], "leaves": [SFX + "leaves_1.ogg", SFX + "leaves_2.ogg"],
	"wind": [SFX + "wind_1.ogg"], "water": [SFX + "water_1.ogg", SFX + "water_2.ogg", SFX + "water_3.ogg"],
	"thud": [SFX + "thud_1.ogg", SFX + "thud_2.ogg"], "leave": [SFX + "leave_1.ogg"], "aftershock": [SFX + "aftershock_1.ogg"],
	"thicket": [SFX + "thicket_1.ogg"], "undertow": [SFX + "undertow_1.ogg"], "rockslide": [SFX + "rockslide_1.ogg"],
	"wisp": [SFX + "wisp_1.ogg"], "dread": [SFX + "dread_1.ogg"], "regrow": [SFX + "regrow_1.ogg"], "windseed": [SFX + "windseed_1.ogg"],
	"quake": [SFX + "quake_1.ogg"], "squall": [SFX + "squall_1.ogg"], "wellspring": [SFX + "wellspring_1.ogg"],
	# the settlers' turn and game over
	"chop": [SFX + "chop_1.ogg", SFX + "chop_2.ogg", SFX + "chop_3.ogg"], "crack": [SFX + "crack_1.ogg", SFX + "crack_2.ogg", SFX + "crack_3.ogg"],
	"waves": [SFX + "waves_1.ogg"], "bell": [SFX + "bell_1.ogg"], "win": [SFX + "win_1.ogg"], "lose": [SFX + "lose_1.ogg"],
}
const EFFECT_CUES := {"aftershock": "aftershock", "thicket": "thicket", "undertow": "undertow", "rockslide": "rockslide",
	"wisp": "wisp", "dread": "dread", "regrow": "regrow", "windseed": "windseed", "quake": "quake", "squall": "squall", "wellspring": "wellspring", "motes": "chime", "ring": "root", "tremor": "rumble", "sprout": "leaves",
	"mist": "wind", "flood": "water"}
const VOICES := 8
const TENSE_DB := -6.0
const TENSE_HZ := 1200.0
const OPEN_HZ := 20000.0
const TENSE_SECONDS := 1.0

var played: Array[String] = []  # the last PLAYED_KEPT cues played, in order (tests read it)
const PLAYED_KEPT := 64
const FLOOR_DB := -80.0  # a level of 0 (linear_to_db: -inf) would make the tense ramp NaN
var tense := false
var _voices: Array[AudioStreamPlayer] = []
var _streams := {}  # path -> AudioStream
var _music := AudioStreamPlayer.new()
var _music_db := 0.0  # the Music level set by set_levels; tense dips below it
var _tense_amt := 0.0  # 0 calm .. 1 tense; the Music bus is _music_db + _tense_amt * TENSE_DB
var _tween: Tween


func _ready() -> void:
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = &"Sfx"
		add_child(p)
		_voices.append(p)
	var m: AudioStreamOggVorbis = load(MUSIC)
	m.loop = true
	_music.stream = m
	_music.bus = &"Music"
	add_child(_music)
	_music.play()


## The cue for one EffectsView.plan entry ("" for none).
static func for_effect(e: Dictionary) -> String:
	if e.kind == "text":
		var t: String = e.get("text", "")
		if t.begins_with("−"):
			return "thud"
		if t.ends_with("leaves!"):
			return "leave"
		if t.ends_with(" awakens"):
			return "awaken"
		return ""
	return EFFECT_CUES.get(e.kind, "")


static func for_result(result: int) -> String:
	match result:
		GameState.Result.WIN:
			return "win"
		GameState.Result.LOSE:
			return "lose"
	return ""


## The cues for one settlers' step (Rules.settle's numbering) with its events.
static func for_step(step: int, events: Array, result: int) -> Array:
	var has := func(s: String) -> bool: return events.any(func(e): return s in e)
	match step:
		1:
			if has.call(" farms ") or has.call(" clears "):
				return ["chop"]
		2:
			if has.call("scars at"):
				return ["crack"]
		3:
			if has.call("scar spreads"):
				return ["crack"]
		5:
			if has.call(" lands at "):
				return ["waves"]
		6:
			if result != GameState.Result.NONE:
				return [for_result(result)]
		7:
			if not events.is_empty():
				return ["bell"]
	return []


func cue(name: String) -> void:
	if not CUES.has(name):
		return
	var file: String = CUES[name].pick_random()
	if not _streams.has(file):
		_streams[file] = load(file)
	var p := _voices[0]
	for v in _voices:  # a free voice, else the one that started first
		if not v.playing:
			p = v
			break
	_voices.erase(p)
	_voices.append(p)
	p.stream = _streams[file]
	p.pitch_scale = randf_range(0.95, 1.05)
	p.play()
	played.append(name)
	if played.size() > PLAYED_KEPT:
		played.pop_front()


## The settlers' turn: the music dips and loses its high notes; false brings it back.
func set_tense(on: bool) -> void:
	tense = on
	if _tween != null:
		_tween.kill()
	var lp := AudioServer.get_bus_effect(AudioServer.get_bus_index(&"Music"), 0) as AudioEffectLowPassFilter
	_tween = create_tween().set_parallel()
	_tween.tween_method(_set_tense_amt, _tense_amt, 1.0 if on else 0.0, TENSE_SECONDS)
	_tween.tween_property(lp, "cutoff_hz", TENSE_HZ if on else OPEN_HZ, TENSE_SECONDS)


## The volume follows the live level, so a slider moved mid-ramp is kept.
func _set_tense_amt(a: float) -> void:
	_tense_amt = a
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(&"Music"), _music_db + a * TENSE_DB)


## Linear levels 0..1 for the Music and Sfx buses; muted silences everything (Master).
func set_levels(music: float, sfx: float, muted: bool) -> void:
	_music_db = maxf(linear_to_db(music), FLOOR_DB)
	_set_tense_amt(_tense_amt)
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index(&"Sfx"), maxf(linear_to_db(sfx), FLOOR_DB))
	AudioServer.set_bus_mute(0, muted)
