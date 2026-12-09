extends Node3D
## Renders MapData: continuous terrain, vegetation, rivers, improvements, hex grid, hover/select. Owns no game rules and never
## writes MapData. Picking uses the true hex grid (the grid lines the player sees).

const Hex = preload("res://scripts/hex.gd")
const Island = preload("res://scripts/island.gd")
const MapData = preload("res://scripts/map_data.gd")
const TerrainMesh = preload("res://scripts/terrain_mesh.gd")
const Assets = preload("res://scripts/assets.gd")
const Scatter = preload("res://scripts/scatter.gd")
const RiverView = preload("res://scripts/river_view.gd")
const ImprovementView = preload("res://scripts/improvement_view.gd")
const T = Island.T

const NONE := Vector2i(9999, 9999)  # "no hex" for the hover/select shader globals
const LAYER_RADIUS := 12  # layer texture covers |q|, |r| <= 12
const TERRAIN_LAYER := {
	T.OCEAN: 0, T.BEACH: 1, T.MEADOW: 2, T.FOREST: 3, T.MARSH: 4, T.HILLS: 5, T.MOUNTAIN: 6,
}
const SURFACE_LAYER := {
	MapData.Surface.DIRT: 8, MapData.Surface.FARMLAND: 9,
	MapData.Surface.CLEARED: 10, MapData.Surface.SCARRED: 11,
}
## Per-layer tint colors (sRGB); the shader tints each painted layer 25% toward its color.
const LAYER_COLOR := [
	Color("b9a77a"), Color("e6cf8c"), Color("86b443"), Color("5a8f3c"), Color("6f8c52"), Color("a7a352"),
	Color("8b8070"), Color("f4f3ee"), Color("9a7650"), Color("b59a4e"), Color("94a05a"), Color("5e5a4c"),
]

var map: MapData
var terrain := TerrainMesh.new()
var surface_image: Image  # one R8 texel per hex: layer index (test seam)
var _layers_tex: ImageTexture
var _ground: MeshInstance3D
var _mat := ShaderMaterial.new()
var scatter := Scatter.new()
var river_view := RiverView.new()
var improvement_view := ImprovementView.new()


func _init() -> void:
	_mat.shader = preload("res://shaders/ground.gdshader")
	var colors := PackedVector3Array()
	for c in LAYER_COLOR:
		var l: Color = c.srgb_to_linear()
		colors.append(Vector3(l.r, l.g, l.b))
	_mat.set_shader_parameter("layer_color", colors)
	_mat.set_shader_parameter("ground_tex", Assets.ground_array())
	_ground = MeshInstance3D.new()
	_ground.material_override = _mat
	add_child(_ground)
	add_child(scatter)
	add_child(river_view)
	add_child(improvement_view)


func build(m: MapData) -> void:
	map = m
	var t0 := Time.get_ticks_usec()
	terrain.build(m)
	_ground.mesh = terrain.mesh
	river_view.build(terrain.rivers)
	var side := 2 * LAYER_RADIUS + 1
	surface_image = Image.create_empty(side, side, false, Image.FORMAT_R8)
	for q in range(-LAYER_RADIUS, LAYER_RADIUS + 1):
		for r in range(-LAYER_RADIUS, LAYER_RADIUS + 1):
			_write_layer(Vector2i(q, r))
	_layers_tex = ImageTexture.create_from_image(surface_image)
	_mat.set_shader_parameter("layers_tex", _layers_tex)
	var t1 := Time.get_ticks_usec()
	scatter.build(m, terrain)
	terrain.stage_ms["scatter"] = (Time.get_ticks_usec() - t1) / 1000.0
	var t2 := Time.get_ticks_usec()
	improvement_view.build(m, terrain)
	terrain.stage_ms["improvements"] = (Time.get_ticks_usec() - t2) / 1000.0
	set_hover(null)
	set_selected(null)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	print("BUILD board %.0f ms  %s" % [ms, terrain.stage_ms])


## Hex under the ray (any map hex, ocean included), or null on a miss / outside the map.
func pick(from: Vector3, dir: Vector3) -> Variant:
	var p: Variant = terrain.ray(from, dir)
	if p == null:
		return null
	var c := Hex.from_world(p)
	return c if Hex.distance(c, Vector2i.ZERO) <= map.radius else null


func set_hover(c: Variant) -> void:
	RenderingServer.global_shader_parameter_set("hover_hex", NONE if c == null else c)


func set_selected(c: Variant) -> void:
	RenderingServer.global_shader_parameter_set("selected_hex", NONE if c == null else c)


## Re-read hex c from the map after game code changed it. Never rebuilds the mesh.
## `animate`: its buildings grow in / shrink away (ground and trees still change at once).
func refresh(c: Vector2i, animate := false) -> void:
	if absi(c.x) <= LAYER_RADIUS and absi(c.y) <= LAYER_RADIUS:
		_write_layer(c)
		_layers_tex.update(surface_image)
	scatter.refresh(c, animate)
	improvement_view.refresh(c, animate)


func set_grid(on: bool) -> void:
	_mat.set_shader_parameter("show_grid", on)


func _write_layer(c: Vector2i) -> void:
	var s: int = map.surface.get(c, MapData.Surface.NATURAL)
	var layer: int = SURFACE_LAYER[s] if SURFACE_LAYER.has(s) else TERRAIN_LAYER[map.terrain.get(c, T.OCEAN)]
	surface_image.set_pixel(c.x + LAYER_RADIUS, c.y + LAYER_RADIUS, Color(layer / 255.0, 0, 0))
