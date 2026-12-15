extends Node3D
## Sandbox (demo island: hover and select tiles) and, after N (or P: a playtest), game mode: a rules-engine game
## played with the card HUD (hud.gd) or keys 1-9, Backspace, Enter (design: research/design/rules-engine.md §5.6).
## Screenshot mode for automated checks: godot --path . -- --shot=/abs/out.png [--zoom=9]
##   [--game=SEED] starts game mode on that seed; [--auto=N] then plays N turns (Awaken on the first
##   two, then Gather; End turn), instantly;
##   [--arm=ID] then arms card ID; [--hover=ID] shows card ID enlarged;
##   [--cast=ID] then plays card ID on its first legal target (the shot catches its effect);
##   [--end-turn] then starts an animated End turn (the shot catches it mid-playback).
## Perf check (windowed, not headless): godot --path . --disable-vsync -- --perf=33
##   fullscreen, average frame ms at farthest and closest zoom; exits 1 if over budget
##   or if building the map takes longer than BUILD_BUDGET_MS; exits 2 if the window was hidden.

const MapData = preload("res://scripts/map_data.gd")
const Island = preload("res://scripts/island.gd")
const Game = preload("res://scripts/game.gd")
const GameState = preload("res://scripts/game_state.gd")
const Rules = preload("res://scripts/rules.gd")
const Hex = preload("res://scripts/hex.gd")
const MarkerView = preload("res://scripts/marker_view.gd")
const Hud = preload("res://scripts/hud.gd")
const EffectsView = preload("res://scripts/effects_view.gd")
const LingerView = preload("res://scripts/linger_view.gd")
const Sound = preload("res://scripts/sound.gd")
const Menu = preload("res://scripts/menu.gd")
const SANDBOX_HELP := "WASD / right-drag: pan    Wheel / pinch: zoom    Q / E: rotate    Click: select    G: grid    R: new island    N: new game    P: playtest    M: mute"

const RADIUS := 9
const STEP_SECONDS := 0.8  # each settler step's beat at 1× (steps that change nothing are skipped)
const SETTINGS := "user://settings.cfg"
const BUILD_BUDGET_MS := 1200.0
const PLAYTEST_ZOOM := 12.0

var map: MapData
var _seed := 7
var _hovered: Variant = null
var _selected: Variant = null
var _build_ms := 0.0
var _grid := true
var game: Game  # null in the sandbox
var markers := MarkerView.new()
var hud := Hud.new()
var effects := EffectsView.new()
var linger := LingerView.new()  # Mist's fog and Flood's water, for as long as they last
var sound := Sound.new()
var menu := Menu.new()
var island_panel := preload("res://scripts/island_panel.gd").new()
var profile := preload("res://scripts/island_profile.gd").new()
var _reported := false
## The autosave file; off ("") in headless runs, so tests never touch a real save (they set it).
var save_path := "" if DisplayServer.get_name() == "headless" else "user://save.json"
var _cheated := false  # F9 was used in this game: it no longer autosaves
var _saved := ""  # the save text last written, so unchanged states aren't rewritten
const MENU_SPIN := 0.05  # rad/s, the island turning behind the main menu
const DEBUG_FLAGS := ["--game=", "--shot=", "--perf="]  # these skip the menu
var _music := 0.6  # volume levels, linear 0..1
var _sfx := 0.8
var _muted := false
var _saved_spirit := "moss"  # settings.cfg: the spirit last begun
var _debug := false  # debug flags: the saved spirit is never written
var _test_run := false  # debug flags or headless: Moss unless --spirit
var _spirit := "moss"  # the spirit New game offers first and R / N / P start with (debug and headless runs: Moss or --spirit)
var _armed := ""  # the card waiting for a target hex ("" for none)
var _right_from := Vector2.ZERO  # where the right button went down (a click, not a drag, cancels)
var _speed := 0  # Hud.SPEEDS index: 1×, 2×, Instant
var _reduced := false  # reduced motion: no grow / shrink
var _skip := false  # finish the settlers' turn at once
var _abandon := false  # the turn is finished only to start another game: no closing sound
var _landings: Array[Dictionary] = []  # cards still in flight: {tw, changed}

@onready var _tabletop_specular: float = $Sun.light_specular
@onready var board = $Board
@onready var rig = $CameraRig
@onready var cam: Camera3D = $CameraRig/Camera3D
@onready var info: Label = $UI/Info
@onready var help: Label = $UI/Help


func _ready() -> void:
	add_child(markers)
	add_child(hud)
	add_child(effects)
	add_child(linger)
	effects.cam = cam
	hud.played.connect(_card)
	hud.picked.connect(_pick)
	hud.end_turn.connect(_end_turn)
	hud.undo.connect(_undo)
	hud.settings_changed.connect(_settings)
	add_child(sound)
	hud.cue.connect(sound.cue)
	add_child(menu)
	add_child(island_panel)
	island_panel.menu = menu
	island_panel.player = profile
	menu.player = profile
	menu.records.connect(func(): island_panel.show_records(profile))
	menu.settings.connect(func(): island_panel.show_preferences(_music, _sfx, _muted, _speed, _reduced))
	island_panel.preferences.connect(func(music, sfx, muted, speed, reduced):
		_muted = muted
		_music = music
		_sfx = sfx
		sound.set_levels(music, sfx, muted)
		hud.show_levels(music, sfx, muted)
		hud.show_settings(speed, reduced)
		_settings(speed, reduced))
	island_panel.visibility_changed.connect(func():
		menu.visible = not island_panel.visible
		if menu.visible:
			menu.restore_focus())
	menu.expedition.connect(func(): _open_setup(1))
	menu.journal.connect(func(): island_panel.show_journal(profile))
	menu.awakening.connect(func(): _open_setup(0))
	island_panel.launch.connect(func(config, island): _begin_spirit(island_panel.chosen, config, island))
	island_panel.home.connect(_to_menu)
	hud.evolve_button.pressed.connect(func():
		if game != null and not game.resolving:
			_flush_landings()
			_disarm()
			if Rules.Expedition.pending(game.state):
				island_panel.results(game.state, Rules.scar_land(game.state).x, "", game.event_branch)
			else:
				island_panel.show_evolution(game.state))
	island_panel.evolve.connect(func(action):
		if game != null and game.act(action):
			sound.cue("click")
			_after())
	island_panel.checkpoint.connect(func(branch):
		if game != null and Rules.Expedition.pending(game.state):
			game.event_branch = branch
			_autosave())
	island_panel.travel.connect(func(branch, decision):
		var route := Rules.Expedition.advance(game.state, branch, decision)
		if not route.is_empty():
			_start_game(route.seed, false, _spirit, route.setup, _cheated))
	island_panel.replay.connect(func():
		if Rules.Expedition.active(game.state):
			var origin := Rules.Expedition.restart(game.state)
			_start_game(origin.seed, false, _spirit, origin.setup)
		else:
			_start_game(_seed, false, _spirit, game.state.setup))
	menu.cue.connect(sound.cue)
	menu.new_game.connect(_new_game)
	menu.begin.connect(_begin_spirit)
	menu.load_game.connect(_load_game)
	menu.playtest.connect(_playtest)
	menu.quit.connect(func(): get_tree().quit())
	menu.resume.connect(_resume)
	menu.to_menu.connect(_to_menu)
	hud.menu.connect(func(): if game != null and not game.resolving: menu.show_pause(_saving()))
	var debug := Array(OS.get_cmdline_user_args()).any(func(a): return DEBUG_FLAGS.any(func(f): return a.begins_with(f)))
	if debug:
		save_path = ""  # screenshot and perf runs must never touch the real save
	elif DisplayServer.get_name() != "headless":
		_seed = randi_range(1, 99999)  # a new island behind the menu at each launch
	hud.levels_changed.connect(_levels)
	var cf := ConfigFile.new()
	if cf.load(SETTINGS) == OK:
		_speed = int(clampf(_number(cf, "playback", "speed", 0), 0, Hud.SPEEDS.size() - 1))
		_reduced = _number(cf, "playback", "reduced_motion", 0) != 0
		_music = clampf(_number(cf, "audio", "music", _music), 0.0, 1.0)
		_sfx = clampf(_number(cf, "audio", "sfx", _sfx), 0.0, 1.0)
		_muted = _number(cf, "audio", "muted", 0) != 0
		var sp: Variant = cf.get_value("game", "spirit", "moss")
		_saved_spirit = sp if sp is String and Rules.SPIRITS.has(sp) else "moss"
	if save_path != "":
		profile.load_file(save_path.get_base_dir().path_join("island_profile.json"))
	_debug = debug
	_test_run = debug or DisplayServer.get_name() == "headless"
	_spirit = "moss" if _test_run else _saved_spirit  # screenshots and tests don't depend on the last click
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--spirit="):
			if Rules.SPIRITS.has(a.trim_prefix("--spirit=")):
				_spirit = a.trim_prefix("--spirit=")
			else:
				push_warning("--spirit: no spirit %s (%s)" % [a.trim_prefix("--spirit="), Rules.SPIRITS.keys()])
	menu.reduced = _reduced
	hud.show_settings(_speed, _reduced)
	hud.show_levels(_music, _sfx, _muted)
	sound.set_levels(_music, _sfx, _muted)
	for l in [info, help]:
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		l.add_theme_constant_override("outline_size", 6)
	_generate(_seed)
	if not debug:
		_show_menu()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--game="):
			_start_game(a.trim_prefix("--game=").to_int(), false, _spirit)
		if a == "--select":
			_new_game()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--auto=") and game != null:
			for i in a.trim_prefix("--auto=").to_int():  # instant: no flights or effects
				var o := Rules.offer(game.state)
				game.act({"type": "growth", "option": "awaken", "pick": o[0]} if i < 2 and not o.is_empty() else {"type": "growth", "option": "gather"})
				_end_turn_now(false)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--arm=") and game != null and a.trim_prefix("--arm=") in Hud.IDS:
			_card(a.trim_prefix("--arm="))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--cast=") and game != null and a.trim_prefix("--cast=") in Hud.IDS:
			game.grant(a.trim_prefix("--cast="))  # debug: own the power to cast
			var act := Hud.action(a.trim_prefix("--cast="))
			if act.get("option") == "awaken":  # the first offer
				var o := Rules.offer(game.state)
				if not o.is_empty():
					act.pick = o[0]
			elif not act.get("option", "") in Hud.INSTANT:
				var ts := Rules.targets(game.state, act)
				act.target = ts[0] if not ts.is_empty() else null
				if ts.is_empty():
					push_warning("--cast: %s has no legal target now" % a.trim_prefix("--cast="))
			_play(act)
	for a in OS.get_cmdline_user_args():
		if a == "--end-turn" and game != null:
			_play_settlers()  # not awaited: the shot is taken while it plays
	await get_tree().process_frame  # the hand's layout, so a hovered card's zoom sits above it
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--hover=") and game != null and a.trim_prefix("--hover=") in Hud.IDS:
			hud.hover(a.trim_prefix("--hover="))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--zoom="):
			rig.snap_zoom(a.trim_prefix("--zoom=").to_float())
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			for i in 30:
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--shot="))
			get_tree().quit()
		elif a.begins_with("--perf="):
			_perf(a.trim_prefix("--perf=").to_float())


func _generate(seed: int) -> void:
	_flush_landings()
	effects.clear()
	linger.clear()
	var t0 := Time.get_ticks_usec()
	_seed = seed
	game = null
	_armed = ""
	markers.clear()
	hud.visible = false
	info.visible = true
	help.visible = true
	help.text = SANDBOX_HELP
	map = MapData.generate(seed, RADIUS)
	board.build(map)
	_build_ms = (Time.get_ticks_usec() - t0) / 1000.0
	_hovered = null
	_selected = null
	_update_info()


## Game mode: a new game on `seed`; the board shows its map (one full build). `playtest`: a
## prepared mid-game position where every card can be tried (Game.start_playtest).
func _start_game(seed: int, playtest := false, spirit := "moss", setup := {}, practice := false) -> void:
	var g := Game.new()
	if playtest:
		g.start_playtest(seed, spirit)
	else:
		g.start(seed, spirit, setup)
	_begin(g, practice)
	if playtest:
		rig.focus(Hex.to_world(game.playtest_focus), PLAYTEST_ZOOM)  # the town every power can reach


## Shows game `g` (new or loaded): builds its board and the HUD.
func _begin(g: Game, practice := false) -> void:
	rig.leave_title()
	$Sun.light_specular = _tabletop_specular
	_flush_landings()
	effects.clear()
	linger.clear()
	menu.hide_all()
	var t0 := Time.get_ticks_usec()
	game = g
	_reported = false
	island_panel.hide()
	_cheated = practice
	_seed = g.state.seed  # a playtest may settle on a later seed: N then stays on this island
	map = game.state.map
	board.build(map)
	_build_ms = (Time.get_ticks_usec() - t0) / 1000.0
	_hovered = null
	_selected = null
	_armed = ""
	hud.visible = true
	info.visible = false  # the HUD's status panel replaces it
	help.visible = false
	_after()


## Plays an action. It applies at once (HUD, markers, undo); the card then flies to its target and,
## when it lands, the board changes and the effects play (Reduced motion: no flight, no delay).
func _play(action: Dictionary) -> void:
	var before := game.state.clone()
	if not game.act(action):
		_after()
		return
	_armed = ""
	var changed := game.changed.duplicate()
	var moved := game.moved.duplicate()
	game.changed = []  # refreshed when the card lands
	var fx := EffectsView.plan(before, game.state, action)
	sound.cue("fly")
	if before.result == GameState.Result.NONE and game.state.result != GameState.Result.NONE:
		fx.append({"kind": "result", "result": game.state.result})  # the play ended the game: its sound on landing
	if _reduced or _speed == Hud.SPEEDS.size() - 1:  # no flight
		_land(changed, moved, fx, action)
	else:
		var c: Variant = action.get("target")
		var to := hud.energy_point() if c == null else cam.unproject_position(EffectsView.ground(board.terrain, c))
		var secs := Hud.FLY_SECONDS / (2.0 if _speed == 1 else 1.0)  # 2x: a quicker cast
		var l := {"changed": changed, "at": game.log.size() - 1, "card": hud.fly(action.get("option", action.get("id", "")), to, secs)}
		var tw := create_tween()
		tw.tween_interval(secs)
		tw.tween_callback(func():
			_landings.erase(l)
			_land(changed, moved, fx, action))
		l.tw = tw
		_landings.append(l)
	_after()


## The played card has landed: refresh what it changed (reading the live map), growing / shrinking
## only the hexes it really changed, and play its effects.
func _land(changed: Array, moved: Array, fx: Array, action: Dictionary) -> void:
	var animate := not _reduced
	for c in changed:
		board.refresh(c, animate and c in moved)
	var cues := []
	for e in fx:
		if e.kind == "result":
			cues.append(Sound.for_result(e.result))
			continue
		effects.play(e, board.terrain, _reduced)
		var n := Sound.for_effect(e)
		if n != "" and not n in cues:  # one sound per kind: five bursts of motes are one chime
			cues.append(n)
	for n in cues:
		sound.cue(n)
	_linger()
	if action.get("id") == "tremor" and animate and not action.target in moved:  # a replaced village grows instead
		board.improvement_view.jolt(action.target)


## Cards still in flight land at once, without effects or animation (before an undo, End turn or a
## new game), so the board never shows a play that was taken back.
func _flush_landings() -> void:
	for l in _landings:
		l.tw.kill()
		if is_instance_valid(l.card):  # its flight (and the flash it would end in) stops too
			l.card.queue_free()
		for c in l.changed:
			board.refresh(c)
	_landings.clear()


## A card was clicked (or its key pressed): Gather plays at once, Awaken opens its picker, the rest
## wait for a hex.
func _card(id: String) -> void:
	var r := Hud.click(game.state, _armed, id)
	game.refusal = r.refusal
	if r.play == null and r.armed != _armed:
		sound.cue("pick" if r.armed != "" else "cancel")
	_armed = r.armed
	if r.play != null:
		_play(r.play)
	else:
		_after()


## A power was chosen in Awaken's picker.
func _pick(id: String) -> void:
	_play({"type": "growth", "option": "awaken", "pick": id})


func _end_turn() -> void:
	if game.resolving:
		return
	_flush_landings()
	if _speed == Hud.SPEEDS.size() - 1:  # Instant
		_end_turn_now()
	else:
		_play_settlers()


func _end_turn_now(cue := true) -> void:
	if game.end_turn():
		_armed = ""
		if cue:
			_turn_over_cue()
	_after()


## The sound that closes a settlers' turn: the game's result if it just ended, else the new turn's bell.
func _turn_over_cue() -> void:
	var r := Sound.for_result(game.state.result)
	sound.cue(r if r != "" else "bell")


## End turn played back one settler step at a time: each step's buildings grow in / shrink away
## together, then a beat (STEP_SECONDS, faster at 2×). Space or a click on the map skips to the end.
func _play_settlers() -> void:
	if not game.begin_end_turn():
		_after()
		return
	var g := game
	_armed = ""
	_skip = false
	Engine.time_scale = 2.0 if _speed == 1 else 1.0
	sound.cue("click")
	sound.set_tense(true)
	var closed := false  # the turn's closing sound (bell or result) has played
	while g == game and g.resolving:
		var r := g.next_step()
		if not _skip:
			for n in Sound.for_step(r.step, r.events, g.state.result):
				sound.cue(n)
				closed = closed or n in ["bell", "win", "lose"]
		for c in r.changed:
			board.refresh(c, not (_skip or _reduced) and c in r.hexes)
		g.changed = []  # refreshed above
		_after()
		if g.resolving and not _skip and not (r.events.is_empty() and r.hexes.is_empty()):
			var tw := create_tween()
			tw.tween_interval(STEP_SECONDS)
			await tw.finished
	Engine.time_scale = 1.0
	sound.set_tense(false)
	if g == game and not closed and not _abandon:  # skipped: no step sounds, but the turn still closes with one
		_turn_over_cue()
	_abandon = false


## Finishes every running animation and the settlers' turn without further beats.
func _skip_playback() -> void:
	_skip = true
	for tw in get_tree().get_processed_tweens():
		tw.custom_step(60.0)


func _settings(speed: int, reduced: bool) -> void:
	menu.reduced = reduced
	menu.backdrop.still = reduced
	_speed = speed
	_reduced = reduced
	if game != null:
		_linger()  # Reduced motion holds the fog and water still
	if game != null and game.resolving:  # applies to the turn playing now
		Engine.time_scale = 2.0 if speed == 1 else 1.0
		if speed == Hud.SPEEDS.size() - 1:
			_skip_playback()
	_save_settings()


## Volume sliders (linear 0..1).
func _levels(music: float, sfx: float) -> void:
	_music = music
	_sfx = sfx
	sound.set_levels(_music, _sfx, _muted)
	_save_settings()


## A settings.cfg number or flag; the fallback for any other type (a hand-edited file) or NaN.
static func _number(cf: ConfigFile, section: String, key: String, fallback: float) -> float:
	var v: Variant = cf.get_value(section, key, fallback)
	return float(v) if (v is bool or v is int or v is float) and not is_nan(float(v)) else fallback


func _save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("playback", "speed", _speed)
	cf.set_value("playback", "reduced_motion", _reduced)
	cf.set_value("audio", "music", _music)
	cf.set_value("audio", "sfx", _sfx)
	cf.set_value("audio", "muted", _muted)
	cf.set_value("game", "spirit", _saved_spirit)
	cf.save(SETTINGS)


func _undo() -> void:
	_flush_landings()
	var ok := game.undo()
	game.refusal = "" if ok else "nothing to undo this turn"
	if ok:
		sound.cue("undo")
	_armed = ""
	_after()


## New game: choose a spirit first (Begin starts it).
func _open_setup(length_index: int) -> void:
	var id: String = menu.selected if menu.select_visible() else _spirit
	island_panel.configure(id, _seed, profile.unlocked(id), profile.mastery(id), length_index)


func _new_game() -> void:
	menu.show_select(_classic_spirit())


func _classic_spirit() -> String:
	return Rules.A.EXTRA[_spirit].requires if Rules.A.EXTRA.has(_spirit) else _spirit


func _begin_spirit(spirit: String, setup := {}, island := _seed) -> void:
	_spirit = spirit
	if Rules.SPIRITS.has(spirit) and spirit != _saved_spirit and not _debug:  # only a new choice writes settings.cfg; debug runs never do
		_saved_spirit = spirit
		_save_settings()
	_start_game(island, false, spirit, setup)


func _playtest() -> void:
	_start_game(_seed, true, _classic_spirit())


func _has_save() -> bool:
	return save_path != "" and FileAccess.file_exists(save_path)


func _load_game() -> void:
	if not _has_save():
		_show_menu()
		return
	var g: Game = Game.from_save(Game.decode(FileAccess.get_file_as_string(save_path)))
	if g == null:  # damaged, or from an older version of the rules: kept aside, not deleted
		var p := ProjectSettings.globalize_path(save_path)
		DirAccess.rename_absolute(p, p.get_basename() + ".bad.json")
		push_warning("the saved game can't be loaded; moved to %s" % (p.get_basename() + ".bad.json"))
		_show_menu("The saved game couldn't be loaded (it was set aside).")
		return
	_saved = Game.encode(g.to_save())
	_spirit = g.state.spirit  # R / N / P go on with the loaded spirit
	_begin(g)


## The main menu over the island; the island screen's own labels hide under it.
func _show_menu(note := "") -> void:
	# Dawn supplies its own reflection. The tabletop sun otherwise sweeps a
	# second, disconnected specular hotspot across the water during orbit.
	$Sun.light_specular = 0.0
	rig.present(map.terrain)
	var caption := ""
	if _has_save():
		# The full move replay and validation belong to Load, not the title screen.
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(save_path))
		if data is Dictionary and data.get("spirit") is String and data.get("turn") is float:
			var setup: Variant = data.get("setup", {})
			if setup is Dictionary and (Rules.SPIRITS.has(data.spirit) or Rules.A.EXTRA.has(data.spirit)):
				var mode := "Classic" if setup.is_empty() else ("Expedition" if setup.has("voyage") else "Awakening")
				caption = "%s   /   %s   /   Turn %d" % [data.spirit.capitalize(), mode, data.turn]
	menu.show_main(_has_save(), note, caption)
	info.visible = false
	help.visible = false


func _resume() -> void:
	menu.hide_all()


## Back to the island behind the main menu (the game is already saved).
func _to_menu() -> void:
	if game != null and game.resolving:
		_abandon = true
		_skip_playback()
	_flush_landings()
	if not _test_run:
		_seed = randi_range(1, 99999)  # a game started from the menu gets a new island
	_generate(_seed)
	_show_menu()


## Writes the game to save_path when it changed; a finished game's save is removed. Playtests never save.
func _autosave() -> void:
	if not _saving() or game.resolving:
		return
	if game.state.phase == GameState.Phase.OVER and not Rules.Expedition.pending(game.state):
		_saved = ""
		if FileAccess.file_exists(save_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
		return
	if game.past.is_empty() and game.log.is_empty() and not (Rules.Expedition.active(game.state) and Rules.Expedition.stage(game.state) > 1):
		return  # nothing played yet: an existing save stays until the first move
	var text := Game.encode(game.to_save())
	if text == _saved:
		return
	var tmp := save_path + ".tmp"  # written whole, then swapped in: a crash mid-write can't damage the save
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null or not f.store_string(text):
		push_warning("couldn't write the save: %s" % error_string(FileAccess.get_open_error() if f == null else f.get_error()))
		return
	f.close()
	if DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(save_path)) != OK:
		push_warning("couldn't replace the save")
		return
	_saved = text


## Whether this game autosaves: not a playtest, not after the F9 cheat (its energy isn't in the
## record, so the save wouldn't replay), and not with saving off (headless, debug flags).
func _saving() -> bool:
	return save_path != "" and game != null and not game.playtest and not _cheated


func _process(dt: float) -> void:
	if rig.presenting and menu.visible and menu.main_visible():
		if not _reduced:
			rig.orbit += MENU_SPIN * dt * 0.54
		rig.compose(menu.backdrop.clock, _reduced)


## Refreshes the hexes the last call changed, the markers and the label.
func _after() -> void:
	for c in game.changed:
		board.refresh(c)
	_linger()
	if game.resolving:  # mid playback: intents are stale and there is no preview yet
		markers.show_state(game.state, null, board.terrain, false)
		hud.set_armed("")
		hud.show_game(game)
		return
	var over := game.state.phase == GameState.Phase.OVER
	markers.show_state(game.state, null if over else game.preview(), board.terrain)
	if _armed != "" and _armed != "awaken":  # Awaken waits for a pick, not a hex
		markers.show_targets(Rules.targets(game.state, Hud.action(_armed)), board.terrain)
	hud.set_armed(_armed)
	hud.show_game(game)
	_update_info()
	_autosave()
	if not over:
		_reported = false
	elif not _reported and not _abandon and not _test_run and not game.playtest:
		_reported = true
		var scars := Rules.scar_land(game.state).x
		var note := "Practice game   ·   Records disabled"
		if _saving():
			note = profile.finish(game.state, scars, save_path.get_base_dir().path_join("island_profile.json"))
		island_panel.results(game.state, scars, note, game.event_branch)


## What this turn's landed plays leave on the island: Mist's fog until the towns act, Flood's water
## until the turn ends (a card still in flight hasn't landed yet).
func _linger() -> void:
	var flying := _landings.map(func(l): return l.at)  # cards land out of order when the speed changes
	var landed: Array = []
	for i in game.log.size():
		if not i in flying:
			landed.append(game.log[i])
	linger.present(EffectsView.linger(game.state, landed, game.step, game.resolving), board.terrain, _reduced)


func _perf(budget_ms: float) -> void:
	# A window launched from a terminal may never come to the front; macOS then skips drawing it and
	# frames look impossibly fast. Bring it forward and reject any run where it couldn't draw.
	DisplayServer.window_move_to_foreground()
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	var start_size := get_viewport().get_visible_rect().size
	for i in 180:  # macOS animates into fullscreen; wait for the size to change (max ~3 s)
		await get_tree().process_frame
		if get_viewport().get_visible_rect().size != start_size:
			break
	for i in 10:
		await get_tree().process_frame
	print("PERF viewport %s  driver %s" % [get_viewport().get_visible_rect().size, RenderingServer.get_current_rendering_driver_name()])
	print("PERF build_ms %.1f (budget %.0f)" % [_build_ms, BUILD_BUDGET_MS])
	var ok := _build_ms <= BUILD_BUDGET_MS
	print("PERF waiting for the game window to draw (click it if it isn't in front)...")
	var drawn := 0
	var waited := 0
	while drawn < 60:  # one second of uninterrupted drawing before timing starts
		await get_tree().process_frame
		drawn = drawn + 1 if DisplayServer.window_can_draw() else 0
		waited += 1
		if waited > 60 * 60:  # a frame never drawn is fast, so this is roughly a minute or less
			print("PERF INVALID: the game window never came to the front")
			get_tree().quit(2)
			return
	for z in [rig.zoom_range.y, rig.zoom_range.x]:  # farthest, closest
		rig.snap_zoom(z)
		for i in 60:
			await get_tree().process_frame
		var t0 := Time.get_ticks_usec()
		var hidden := 0
		for i in 300:
			await get_tree().process_frame
			if not DisplayServer.window_can_draw():
				hidden += 1
		var ms := (Time.get_ticks_usec() - t0) / 1000.0 / 300.0
		if hidden > 0:
			print("PERF INVALID: window not drawn for %d of 300 frames; click the game window when it opens, then rerun" % hidden)
			get_tree().quit(2)
			return
		print("PERF zoom %.0f  frame_ms %.2f  draw_calls %d  primitives %d  objects %d" % [z, ms,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)])
		ok = ok and ms <= budget_ms
	print("PERF ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)


func _unhandled_input(e: InputEvent) -> void:
	if island_panel.visible:
		if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
			island_panel.back()
		return
	if menu.main_visible() or menu.pause_visible() or menu.select_visible():  # the board takes no clicks under a menu
		if e is InputEventKey and e.pressed and not e.echo:
			if menu.pause_visible():
				if e.keycode == KEY_ESCAPE:
					_resume()
			elif menu.select_visible():
				if e.keycode == KEY_ESCAPE:
					_show_menu()  # back to the main menu
			else:
				_key(e.keycode)
				if menu.main_visible() and e.keycode == KEY_R:
					_show_menu()  # R makes a new island: its labels stay hidden under the menu
		return
	if e is InputEventMouseMotion:
		var c: Variant = board.pick(cam.project_ray_origin(e.position), cam.project_ray_normal(e.position))
		if c != _hovered:
			_hovered = c
			board.set_hover(c)
			_update_info()
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT and game != null and game.resolving:
		_skip_playback()
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		_selected = _hovered
		board.set_selected(_selected)
		if game != null and _armed != "" and _hovered != null:
			var a := Hud.action(_armed)
			a.target = _hovered
			_play(a)
		_update_info()
	elif e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_RIGHT and game != null:
		if e.pressed:
			_right_from = e.position
		elif _armed != "" and e.position.distance_to(_right_from) < 6.0:
			_disarm()
	elif e is InputEventKey and e.pressed and not e.echo:
		_key(e.keycode)


func _key(k: Key) -> void:
	if game != null and Rules.Expedition.active(game.state) and k in [KEY_R, KEY_N]:
		if not game.resolving:
			game.refusal = "Use the menu to leave this expedition."
			_after()
		return
	if game != null and game.resolving:  # Space / Esc / Enter skip the settlers' turn; R / N first finish it
		if k in [KEY_SPACE, KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER, KEY_R, KEY_N, KEY_P]:
			_abandon = k in [KEY_R, KEY_N, KEY_P]
			_skip_playback()
		if not k in [KEY_R, KEY_N, KEY_P, KEY_G, KEY_M]:
			return
	match k:
		KEY_R:
			if game == null:
				_generate(randi())
			else:
				_start_game(randi(), false, _spirit, game.state.setup)
		KEY_G:
			_grid = not _grid
			board.set_grid(_grid)
		KEY_M:
			_muted = not _muted
			sound.set_levels(_music, _sfx, _muted)
			hud.show_levels(_music, _sfx, _muted)
			_save_settings()
		KEY_N:
			_start_game(_seed, false, _spirit if game != null else _classic_spirit(), game.state.setup if game != null else {})
		KEY_P:
			_start_game(_seed, true, _classic_spirit())
	if game == null:
		return
	match k:
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9:
			if _armed == "awaken":  # the picker is open: keys choose among its cards
				var o := Rules.offer(game.state)
				if k - KEY_1 < o.size():
					_pick(o[k - KEY_1])
			else:
				var id := Hud.for_key(game.state, k)
				if id != "":
					_card(id)
		KEY_ESCAPE:
			if _armed != "":
				_disarm()
			else:
				menu.show_pause(_saving())
		KEY_BACKSPACE:
			_undo()
		KEY_ENTER, KEY_KP_ENTER:
			_end_turn()
		KEY_F9:
			_cheated = true
			game.add_energy(5)
			_after()


func _update_info() -> void:
	var lines := ["%s seed %d" % ["Game" if game != null else "Island", _seed]]
	for pair in [["Hover", _hovered], ["Selected", _selected]]:
		if pair[1] != null:
			lines.append("%s: %s  (%d, %d)" % [pair[0], Island.NAMES[map.terrain[pair[1]]], pair[1].x, pair[1].y])
	info.text = "\n".join(lines)


func _disarm() -> void:
	if _armed != "":
		_armed = ""
		sound.cue("cancel")
		_after()
