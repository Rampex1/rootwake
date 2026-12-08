extends Node3D
## Renders island data as low-poly hex tiles with props. Owns no game rules.

const Hex = preload("res://scripts/hex.gd")
const Island = preload("res://scripts/island.gd")
const T = Island.T

const BASE := -2.6  # bottom of every prism, below the sea floor
const HEIGHT := {
	T.BEACH: 0.1, T.MARSH: 0.14, T.MEADOW: 0.26, T.FOREST: 0.28,
	T.HILLS: 0.5, T.MOUNTAIN: 0.7,
}
const COLOR := {
	T.OCEAN: Color("7d8a66"), T.BEACH: Color("e3c97f"), T.MEADOW: Color("82b13f"),
	T.FOREST: Color("4c8636"), T.MARSH: Color("6e8f55"), T.HILLS: Color("a89c48"),
	T.MOUNTAIN: Color("847c70"),
}

var tops := {}  # Vector2i -> top y of land tiles (used for picking)
var _tiles: Node3D
var _mats := {}
var _prism := _flat(_cyl(0.985, 0.985, 1.0, 6))
var _cone := _flat(_cyl(0.0, 1.0, 1.0, 6))
var _peak := _flat(_cyl(0.0, 1.0, 1.0, 5))
var _blob := _flat(_sphere())
var _hover := _highlight(Color(1, 1, 1, 0.28))
var _select := _highlight(Color(1, 0.85, 0.3, 0.5))


func build(tiles: Dictionary, seed: int) -> void:
	if _tiles:
		_tiles.queue_free()
	_tiles = Node3D.new()
	add_child(_tiles)
	tops.clear()
	set_hover(null)
	set_selected(null)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed

	var land: Array[Vector2i] = []
	for c in tiles:
		if tiles[c] != T.OCEAN:
			land.append(c)

	for c in tiles:
		var t: T = tiles[c]
		var top: float
		if t == T.OCEAN:
			# sea floor shelves down away from the coast
			# ponytail: O(ocean*land) scan, fine for ~300 tiles; BFS if maps get big
			var shore := 99
			for l in land:
				shore = mini(shore, Hex.distance(c, l))
			top = clampf(-0.3 - 0.45 * (shore - 1), -2.4, -0.3)
		else:
			top = HEIGHT[t] + rng.randf_range(-0.03, 0.03)
			tops[c] = top
		var p := Hex.to_world(c)
		_add(_prism, t, Vector3(p.x, (top + BASE) / 2.0, p.z), Vector3(1, top - BASE, 1))
		_decorate(t, Vector3(p.x, top, p.z), rng)


## Closest land hex whose top face the ray hits, or null.
func pick(from: Vector3, dir: Vector3) -> Variant:
	if absf(dir.y) < 1e-4:
		return null
	var best: Variant = null
	var best_t := INF
	for c in tops:
		var t: float = (tops[c] - from.y) / dir.y
		if t > 0.0 and t < best_t and Hex.from_world(from + dir * t) == c:
			best = c
			best_t = t
	return best


func set_hover(c: Variant) -> void:
	_place(_hover, c)


func set_selected(c: Variant) -> void:
	_place(_select, c)


func _place(h: MeshInstance3D, c: Variant) -> void:
	h.visible = c != null and tops.has(c)
	if h.visible:
		h.position = Hex.to_world(c) + Vector3(0, tops[c] + 0.02, 0)


func _decorate(t: T, at: Vector3, rng: RandomNumberGenerator) -> void:
	match t:
		T.FOREST:
			for i in rng.randi_range(3, 5):
				_tree(at + _scatter(rng, 0.55), rng.randf_range(0.8, 1.25), Color("285f2c"))
		T.MEADOW:
			if rng.randf() < 0.3:
				_tree(at + _scatter(rng, 0.5), rng.randf_range(0.7, 1.0), Color("35722f"))
		T.HILLS:
			for i in 2:
				var s := rng.randf_range(0.3, 0.42)
				_add(_blob, Color("968b3f"), at + _scatter(rng, 0.35), Vector3(s, s * 0.55, s))
		T.MARSH:
			for i in rng.randi_range(2, 3):
				_add(_prism, Color("5f8fa0"), at + _scatter(rng, 0.45) + Vector3(0, 0.005, 0),
					Vector3(0.2, 0.02, 0.2))
		T.MOUNTAIN:
			var h := rng.randf_range(0.9, 1.3)
			var yaw := rng.randf() * TAU
			_add(_peak, Color("7d776e"), at + Vector3(0, h / 2, 0), Vector3(0.8, h, 0.8), yaw)
			# snow cap: same cone shape, top 30% of the peak, slightly inflated
			_add(_peak, Color("f2f2ee"), at + Vector3(0, h * 0.85, 0), Vector3(0.25, h * 0.3, 0.25), yaw)


func _tree(at: Vector3, s: float, color: Color) -> void:
	_add(_prism, Color("6b4a2f"), at + Vector3(0, 0.05 * s, 0), Vector3(0.05, 0.1, 0.05) * s)
	_add(_cone, color, at + Vector3(0, 0.33 * s, 0), Vector3(0.2, 0.5, 0.2) * s)


func _scatter(rng: RandomNumberGenerator, r: float) -> Vector3:
	var a := rng.randf() * TAU
	var d := sqrt(rng.randf()) * r
	return Vector3(cos(a) * d, 0, sin(a) * d)


func _add(mesh: Mesh, key: Variant, pos: Vector3, scl: Vector3, yaw := 0.0) -> void:
	# ponytail: one node per prop (~1k nodes); switch to MultiMesh if fps drops
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat(COLOR[key] if key is int else key)
	mi.position = pos
	mi.rotation.y = yaw
	mi.scale = scl
	_tiles.add_child(mi)


func _mat(c: Color) -> StandardMaterial3D:
	if not _mats.has(c):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.85
		_mats[c] = m
	return _mats[c]


func _highlight(c: Color) -> MeshInstance3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var mi := MeshInstance3D.new()
	mi.mesh = _prism
	mi.material_override = m
	mi.scale = Vector3(0.95, 0.03, 0.95)
	mi.visible = false
	add_child(mi)
	return mi


static func _cyl(top: float, bottom: float, h: float, sides: int) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top
	m.bottom_radius = bottom
	m.height = h
	m.radial_segments = sides
	m.rings = 0
	return m


static func _sphere() -> SphereMesh:
	var m := SphereMesh.new()
	m.radial_segments = 8
	m.rings = 4
	return m


## Re-emit a mesh with per-face normals for the faceted low-poly look.
static func _flat(src: Mesh) -> ArrayMesh:
	var a := src.surface_get_arrays(0)
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for i: int in a[Mesh.ARRAY_INDEX]:
		st.add_vertex(v[i])
	st.generate_normals()
	return st.commit()
