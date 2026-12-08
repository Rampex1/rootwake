extends Node3D
## Phase 1 sandbox: generate an island, hover and select tiles.
## Screenshot mode for automated checks: godot --path . -- --shot=/abs/out.png

const Island = preload("res://scripts/island.gd")

const RADIUS := 9

var _tiles := {}
var _seed := 7
var _hovered: Variant = null
var _selected: Variant = null

@onready var board = $Board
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


func _generate(seed: int) -> void:
	_seed = seed
	_tiles = Island.generate(seed, RADIUS)
	board.build(_tiles, seed)
	_hovered = null
	_selected = null
	_update_info()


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
			lines.append("%s: %s  (%d, %d)" % [pair[0], Island.NAMES[_tiles[pair[1]]], pair[1].x, pair[1].y])
	info.text = "\n".join(lines)
