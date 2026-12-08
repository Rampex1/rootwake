extends RefCounted
## One continuous heightfield mesh for the whole map (view side; reads MapData, never writes it).
## Each vertex blends its hex's base height with its neighbors, adds mountain/hill relief and small
## bumps. A domain warp roughens *which terrain is drawn* (coasts, borders); picking, the grid and
## rivers use the true hex grid. Per-vertex heights and warp offsets are kept so height_at() and
## look_owner() match the rendered mesh and the shader exactly (same triangles, same interpolation).

const Hex = preload("res://scripts/hex.gd")
const Island = preload("res://scripts/island.gd")
const T = Island.T

const STEP := 0.12
const X0 := -18.0
const Z0 := -16.0
const NX := 300  # cells along x (36 units)
const NZ := 266  # cells along z (31.92 units)
const WARP := 0.45
const PAD := 20  # lookup tables cover hexes with |q|, |r| <= PAD (warped owners reach ~16, neighbors ~17)
const SIDE := 2 * PAD + 1
const FLOOR := -2.2
const NQ := [0, 1, 1, 0, -1, -1, 0]  # self + Hex.DIRS
const NR := [0, 0, -1, -1, 0, 1, 1]

var mesh: ArrayMesh
var tri: TriangleMesh
var _h := PackedFloat32Array()  # per-vertex height
var _wx := PackedFloat32Array()  # per-vertex warp offset
var _wz := PackedFloat32Array()
var stage_ms := {}  # build timings, printed by board_view
static var _indices := PackedInt32Array()


func build(map) -> void:
	var t0 := Time.get_ticks_usec()
	var noise := FastNoiseLite.new()  # relief and bumps
	noise.seed = map.seed
	noise.frequency = 1.1
	var patch := FastNoiseLite.new()  # warp and large-scale color variation
	patch.seed = map.seed + 1001
	patch.frequency = 0.35

	# Per-hex lookup tables: index (q + PAD) * SIDE + (r + PAD).
	var base := PackedFloat32Array()
	base.resize(SIDE * SIDE)
	base.fill(FLOOR)
	var kind := PackedByteArray()
	kind.resize(SIDE * SIDE)
	kind.fill(T.OCEAN)
	for c in Hex.spiral(Vector2i.ZERO, PAD):
		if absi(c.x) <= PAD and absi(c.y) <= PAD:
			var i := (c.x + PAD) * SIDE + c.y + PAD
			base[i] = map.base_height(c)
			kind[i] = map.terrain.get(c, T.OCEAN)

	var n := (NX + 1) * (NZ + 1)
	_h.resize(n)
	_wx.resize(n)
	_wz.resize(n)
	var custom := PackedFloat32Array()  # CUSTOM0: warped x, warped z, rock weight, color variation
	custom.resize(n * 4)
	var v := 0
	for iz in NZ + 1:
		var z: float = Z0 + iz * STEP
		for ix in NX + 1:
			var x: float = X0 + ix * STEP
			var wx: float = patch.get_noise_2d(x * 2.0, z * 2.0) * WARP
			var wz: float = patch.get_noise_2d(x * 2.0 + 50.0, z * 2.0 + 50.0) * WARP
			var px := x + wx
			var pz := z + wz
			var o := Hex.from_world(Vector3(px, 0.0, pz))
			var hs := 0.0
			var ws := 0.0
			var rel := 0.0
			var rock := 0.0
			var peak_noise := INF
			for k in 7:
				var q: int = o.x + NQ[k]
				var r: int = o.y + NR[k]
				var dx := px - Hex.SQRT3 * (q + r * 0.5)
				var dz := pz - 1.5 * r
				var d := sqrt(dx * dx + dz * dz)
				var a := 1.25 - d
				if a <= 0.0:
					continue
				var i := (q + PAD) * SIDE + r + PAD
				var w := a * a * a
				hs += w * base[i]
				ws += w
				var t := kind[i]
				if t == T.MOUNTAIN and d < 1.1:
					if peak_noise == INF:
						peak_noise = noise.get_noise_2d(px * 2.0, pz * 2.0)
					var rr := pow(1.0 - d / 1.1, 1.5) * (1.15 + 0.35 * peak_noise)
					rel += rr
					rock = maxf(rock, rr * 1.6)
				elif t == T.HILLS and d < 0.85:
					var f := 1.0 - d / 0.85
					rel += f * f * 0.22
			var h := hs / ws
			var land := clampf(h * 10.0, 0.0, 1.0)
			if land > 0.0:
				h += land * noise.get_noise_2d(px, pz) * 0.04
			h += rel
			_h[v] = h
			_wx[v] = wx
			_wz[v] = wz
			custom[v * 4] = px
			custom[v * 4 + 1] = pz
			custom[v * 4 + 2] = minf(rock, 1.0)
			custom[v * 4 + 3] = patch.get_noise_2d(px, pz) * 0.12
			v += 1
	var t1 := Time.get_ticks_usec()

	var verts := PackedVector3Array()
	verts.resize(n)
	var normals := PackedVector3Array()
	normals.resize(n)
	var row := NX + 1
	for iz in NZ + 1:
		for ix in NX + 1:
			var i := iz * row + ix
			verts[i] = Vector3(X0 + ix * STEP, _h[i], Z0 + iz * STEP)
			var hl := _h[i - 1] if ix > 0 else _h[i]
			var hr := _h[i + 1] if ix < NX else _h[i]
			var hu := _h[i - row] if iz > 0 else _h[i]
			var hd := _h[i + row] if iz < NZ else _h[i]
			normals[i] = Vector3(hl - hr, 2.0 * STEP, hu - hd).normalized()
	if _indices.is_empty():
		_indices.resize(NX * NZ * 6)
		var j := 0
		for iz in NZ:
			for ix in NX:
				var i := iz * row + ix
				_indices[j] = i; _indices[j + 1] = i + 1; _indices[j + 2] = i + row
				_indices[j + 3] = i + 1; _indices[j + 4] = i + row + 1; _indices[j + 5] = i + row
				j += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_CUSTOM0] = custom
	arrays[Mesh.ARRAY_INDEX] = _indices
	mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
		Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	var t2 := Time.get_ticks_usec()
	tri = mesh.generate_triangle_mesh()
	var t3 := Time.get_ticks_usec()
	stage_ms = {"heights": (t1 - t0) / 1000.0, "mesh": (t2 - t1) / 1000.0, "trimesh": (t3 - t2) / 1000.0}


## Height of the rendered surface at xz (same triangles and interpolation as the mesh).
func height_at(xz: Vector2) -> float:
	var b := _bary(xz)
	return _h[b[0]] * b[3] + _h[b[1]] * b[4] + _h[b[2]] * b[5]


## Which hex's terrain is drawn at xz (warped; matches the shader). Not the picked hex.
func look_owner(xz: Vector2) -> Vector2i:
	var b := _bary(xz)
	var wx: float = _wx[b[0]] * b[3] + _wx[b[1]] * b[4] + _wx[b[2]] * b[5]
	var wz: float = _wz[b[0]] * b[3] + _wz[b[1]] * b[4] + _wz[b[2]] * b[5]
	return Hex.from_world(Vector3(xz.x + wx, 0.0, xz.y + wz))


## First point the ray hits: the terrain, or the water surface (y = 0) if that comes first. Or null.
func ray(from: Vector3, dir: Vector3) -> Variant:
	var hit := tri.intersect_ray(from, dir)
	var p: Variant = hit.get("position")
	if dir.y < 0.0 and from.y > 0.0 and (p == null or p.y < 0.0):
		p = from + dir * (-from.y / dir.y)
	return p


## Vertex indices and barycentric weights of the mesh triangle under xz (clamped to the grid).
func _bary(xz: Vector2) -> Array:
	var gx := clampf((xz.x - X0) / STEP, 0.0, NX - 1e-4)
	var gz := clampf((xz.y - Z0) / STEP, 0.0, NZ - 1e-4)
	var ix := int(gx)
	var iz := int(gz)
	var fx := gx - ix
	var fz := gz - iz
	var i := iz * (NX + 1) + ix
	var row := NX + 1
	if fx + fz <= 1.0:  # triangle (i, i+1, i+row)
		return [i, i + 1, i + row, 1.0 - fx - fz, fx, fz]
	# triangle (i+1, i+row+1, i+row)
	return [i + 1, i + row + 1, i + row, 1.0 - fz, fx + fz - 1.0, 1.0 - fx]
