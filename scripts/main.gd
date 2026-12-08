extends Node3D
## Phase 1 sandbox: generate an island, hover and select tiles.
## Screenshot mode for automated checks: godot --path . -- --shot=/abs/out.png
## Perf check (windowed, not headless): godot --path . --disable-vsync -- --perf=12
##   fullscreen, average frame ms at farthest and closest zoom; exits 1 if over budget
##   or if building the map takes longer than BUILD_BUDGET_MS.

const MapData = preload("res://scripts/map_data.gd")
const Island = preload("res://scripts/island.gd")

const RADIUS := 9
const BUILD_BUDGET_MS := 1200.0

var map: MapData
var _seed := 7
var _hovered: Variant = null
var _selected: Variant = null
var _build_ms := 0.0

@onready var board = $Board
@onready var rig = $CameraRig
@onready var cam: Camera3D = $CameraRig/Camera3D
@onready var info: Label = $UI/Info


func _ready() -> void:
	_generate(_seed)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			for i in 30:
				await get_tree().process_frame
			get_viewport().get_texture().get_image().save_png(a.trim_prefix("--shot="))
			get_tree().quit()
		elif a.begins_with("--perf="):
			_perf(a.trim_prefix("--perf=").to_float())


func _generate(seed: int) -> void:
	var t0 := Time.get_ticks_usec()
	_seed = seed
	map = MapData.generate(seed, RADIUS)
	board.build(map.terrain, map.seed)
	_build_ms = (Time.get_ticks_usec() - t0) / 1000.0
	_hovered = null
	_selected = null
	_update_info()


func _perf(budget_ms: float) -> void:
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
	for z in [rig.zoom_range.y, rig.zoom_range.x]:  # farthest, closest
		rig.snap_zoom(z)
		for i in 60:
			await get_tree().process_frame
		var t0 := Time.get_ticks_usec()
		for i in 300:
			await get_tree().process_frame
		var ms := (Time.get_ticks_usec() - t0) / 1000.0 / 300.0
		print("PERF zoom %.0f  frame_ms %.2f  draw_calls %d  primitives %d  objects %d" % [z, ms,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)])
		ok = ok and ms <= budget_ms
	print("PERF ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		var c: Variant = board.pick(cam.project_ray_origin(e.position), cam.project_ray_normal(e.position))
		if c != _hovered:
			_hovered = c
			board.set_hover(c)
			_update_info()
	elif e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		_selected = _hovered
		board.set_selected(_selected)
		_update_info()
	elif e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_R:
		_generate(randi())


func _update_info() -> void:
	var lines := ["Island seed %d" % _seed]
	for pair in [["Hover", _hovered], ["Selected", _selected]]:
		if pair[1] != null:
			lines.append("%s: %s  (%d, %d)" % [pair[0], Island.NAMES[map.terrain[pair[1]]], pair[1].x, pair[1].y])
	info.text = "\n".join(lines)
