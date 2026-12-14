extends Node3D
## Markers for game mode: roots, each town's next action, telegraphed landings, from the
## preview the hexes about to scar, and rings on an armed card's targets. View only: decides nothing.

const Hex = preload("res://scripts/hex.gd")
const MapData = preload("res://scripts/map_data.gd")
const GameState = preload("res://scripts/game_state.gd")
const Rules = preload("res://scripts/rules.gd")

const LIFT := 0.06  # above the ground
const LABEL_LIFT := 0.7

var _root_mesh := CylinderMesh.new()
var _root_mat := StandardMaterial3D.new()
var _line_mat := StandardMaterial3D.new()
var _ring_mesh := TorusMesh.new()
var _ring_mat := StandardMaterial3D.new()
var _guard_mesh := TorusMesh.new()  # around a root settlers can't clear (Moss's Deep roots)
var _guard_mat := StandardMaterial3D.new()


func _init() -> void:
	_root_mesh.top_radius = 0.16
	_root_mesh.bottom_radius = 0.16
	_root_mesh.height = 0.04
	_ring_mesh.inner_radius = 0.6
	_ring_mesh.outer_radius = 0.68
	_ring_mesh.rings = 32
	_guard_mesh.inner_radius = 0.24
	_guard_mesh.outer_radius = 0.3
	for m in [_root_mat, _line_mat, _ring_mat, _guard_mat]:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.no_depth_test = true
		m.render_priority = 1
	_root_mat.albedo_color = Color("3fd65a")
	_line_mat.albedo_color = Color("ffd34d")
	_ring_mat.albedo_color = Color("ffe066")
	_guard_mat.albedo_color = Color("1f8a3a")


## Redraws every marker from the live state and its preview (null hides the preview markers);
## `intents` false hides the towns' next actions (stale while the settlers' turn plays back).
func show_state(s: GameState, preview: GameState, terrain, intents := true) -> void:
	clear()
	for c in s.roots:
		var mi := MeshInstance3D.new()
		mi.mesh = _root_mesh
		mi.material_override = _root_mat
		mi.position = _ground(terrain, c, LIFT)
		add_child(mi)
	for c in Rules.protected(s):
		var g := MeshInstance3D.new()
		g.mesh = _guard_mesh
		g.material_override = _guard_mat
		g.position = _ground(terrain, c, LIFT)
		g.set_meta("part", "protected")
		add_child(g)
	for t in s.towns:
		if intents and t.alive and t.intent.target != null:
			_label(terrain, t.intent.target, t.intent.kind, Color("ffd34d"))
			_line(_ground(terrain, t.home, 0.3), _ground(terrain, t.intent.target, 0.3))
	for l in s.landings:  # Undertow: a shaken landing in sea blue
		_label(terrain, l.hex, "shaken landing" if l.has("resolve") else "landing", Color("4aa8e8") if l.has("resolve") else Color("ff9a3c"))
	if preview != null:
		for c in preview.map.surface:
			if preview.map.surface[c] == MapData.Surface.SCARRED and s.map.surface[c] != MapData.Surface.SCARRED:
				_label(terrain, c, "scar", Color("ff5a4d"), LABEL_LIFT, true)


## Adds a ring on each hex an armed card can target (show_state clears them), and labels the ones
## in `names` (Wisp: the town that would follow).
func show_targets(hexes: Array[Vector2i], terrain, names := {}) -> void:
	for c in names:  # under any intent word already on the hex
		_label(terrain, c, names[c], Color("dff4ff"), LABEL_LIFT, true)
	for c in hexes:
		var mi := MeshInstance3D.new()
		mi.mesh = _ring_mesh
		mi.material_override = _ring_mat
		mi.position = _ground(terrain, c, LIFT)
		add_child(mi)


func clear() -> void:
	for n in get_children():
		n.free()


func _ground(terrain, c: Vector2i, lift: float) -> Vector3:
	var p := Hex.to_world(c)
	return Vector3(p.x, terrain.height_at(Vector2(p.x, p.z)) + lift, p.z)


func _label(terrain, c: Vector2i, text: String, color: Color, lift := LABEL_LIFT, below := false) -> void:
	var l := Label3D.new()
	l.text = text
	l.modulate = color
	l.font_size = 26
	l.outline_size = 10
	l.fixed_size = true  # same size on screen at every zoom
	l.pixel_size = 0.0007
	if below:
		l.offset = Vector2(0, -34)  # under an intent word on the same hex
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.position = _ground(terrain, c, lift)
	add_child(l)


func _line(a: Vector3, b: Vector3) -> void:
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES, _line_mat)
	im.surface_add_vertex(a)
	im.surface_add_vertex(b)
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	add_child(mi)
