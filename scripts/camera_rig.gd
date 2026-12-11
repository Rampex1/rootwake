extends Node3D
## Tabletop camera. WASD/arrows or right-drag to pan, wheel/pinch to zoom, Q/E to rotate.
## Zoomed in = flatter angle; the tilt-shift focus follows the zoom.

@export var pan_speed := 14.0
@export var zoom_range := Vector2(5.0, 30.0)
@export var pitch_range := Vector2(35.0, 60.0)  # degrees, near..far
@export var bounds := 14.0
@export var smoothing := 10.0

var _target_pos := Vector3.ZERO
var _zoom := 18.0
var _target_zoom := 18.0
var _yaw := 0.0
var _target_yaw := 0.0

@onready var cam: Camera3D = $Camera3D


func _ready() -> void:
	_apply()


func _process(dt: float) -> void:
	var move := Vector2(
		_key(KEY_D, KEY_RIGHT) - _key(KEY_A, KEY_LEFT),
		_key(KEY_S, KEY_DOWN) - _key(KEY_W, KEY_UP))
	_pan(move * pan_speed * dt * _zoom / 18.0)
	_target_yaw += (_key(KEY_E, KEY_E) - _key(KEY_Q, KEY_Q)) * dt * 1.5
	var k := 1.0 - exp(-smoothing * dt)
	position = position.lerp(_target_pos, k)
	_yaw = lerpf(_yaw, _target_yaw, k)
	_zoom = lerpf(_zoom, _target_zoom, k)
	_apply()


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_by(0.9)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_by(1.1)
	elif e is InputEventMouseMotion and e.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
		_pan(-e.relative * _zoom * 0.0022)
	elif e is InputEventMagnifyGesture:  # trackpad pinch
		_zoom_by(1.0 / e.factor)
	elif e is InputEventPanGesture:  # trackpad two-finger scroll
		_pan(e.delta * _zoom * 0.02)


func _key(a: Key, b: Key) -> float:
	return 1.0 if Input.is_key_pressed(a) or Input.is_key_pressed(b) else 0.0


## Jump to a zoom level with no smoothing (used by the perf harness).
func snap_zoom(z: float) -> void:
	_zoom = clampf(z, zoom_range.x, zoom_range.y)
	_target_zoom = _zoom
	_apply()


## Turns the view by `rad` (the menu's slow spin).
func turn(rad: float) -> void:
	_target_yaw += rad


## Glides to look at `p` (kept within bounds) from `zoom` away.
func focus(p: Vector3, zoom: float) -> void:
	_target_pos = Vector3(p.x, 0, p.z).limit_length(bounds)
	_target_zoom = clampf(zoom, zoom_range.x, zoom_range.y)


func _zoom_by(f: float) -> void:
	_target_zoom = clampf(_target_zoom * f, zoom_range.x, zoom_range.y)


func _pan(v: Vector2) -> void:
	_target_pos = (_target_pos + Vector3(v.x, 0, v.y).rotated(Vector3.UP, _yaw)).limit_length(bounds)


func _apply() -> void:
	rotation.y = _yaw
	var pitch := deg_to_rad(lerpf(pitch_range.x, pitch_range.y, inverse_lerp(zoom_range.x, zoom_range.y, _zoom)))
	cam.position = Vector3(0, sin(pitch), cos(pitch)) * _zoom
	cam.look_at(global_position)
	var attr := cam.attributes as CameraAttributesPractical
	if attr:
		attr.dof_blur_far_distance = _zoom * 1.3
		attr.dof_blur_far_transition = _zoom
		attr.dof_blur_near_distance = _zoom * 0.6
		attr.dof_blur_near_transition = _zoom * 0.3
