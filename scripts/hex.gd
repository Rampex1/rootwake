extends RefCounted
## Hex grid math. Axial coords stored as Vector2i(q, r), pointy-top layout.
## World space: hexes lie on the XZ plane, SIZE = corner radius.

const SIZE := 1.0
const SQRT3 := 1.7320508
const DIRS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1),
	Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1),
]


static func to_world(c: Vector2i) -> Vector3:
	return Vector3(SIZE * SQRT3 * (c.x + c.y * 0.5), 0.0, SIZE * 1.5 * c.y)


static func from_world(p: Vector3) -> Vector2i:
	var q := (SQRT3 / 3.0 * p.x - p.z / 3.0) / SIZE
	var r := (2.0 / 3.0 * p.z) / SIZE
	var s := -q - r
	var rq := roundf(q)
	var rr := roundf(r)
	var rs := roundf(s)
	var dq := absf(rq - q)
	var dr := absf(rr - r)
	var ds := absf(rs - s)
	if dq > dr and dq > ds:
		rq = -rr - rs
	elif dr > ds:
		rr = -rq - rs
	return Vector2i(int(rq), int(rr))


static func distance(a: Vector2i, b: Vector2i) -> int:
	var d := a - b
	return (absi(d.x) + absi(d.y) + absi(d.x + d.y)) / 2


static func neighbors(c: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for d in DIRS:
		out.append(c + d)
	return out


## Every hex within `radius` of `center`.
static func spiral(center: Vector2i, radius: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for q in range(-radius, radius + 1):
		for r in range(maxi(-radius, -q - radius), mini(radius, -q + radius) + 1):
			out.append(center + Vector2i(q, r))
	return out


# --- Corners and edges (Red Blob "grid parts"). Pointy-top: each hex owns corners N (z = 0) and
# S (z = 1), and edges d = 0..2 (toward DIRS[d]). Corner key Vector3i(q, r, 0|1); edge key Vector3i(q, r, d).

static func corner_pos(k: Vector3i) -> Vector3:
	return to_world(Vector2i(k.x, k.y)) + Vector3(0.0, 0.0, -SIZE if k.z == 0 else SIZE)


## The 3 hexes that meet at corner k.
static func corner_hexes(k: Vector3i) -> Array[Vector2i]:
	var c := Vector2i(k.x, k.y)
	if k.z == 0:
		return [c, c + Vector2i(1, -1), c + Vector2i(0, -1)]
	return [c, c + Vector2i(0, 1), c + Vector2i(-1, 1)]


## The 3 corners one edge away from corner k.
static func corner_neighbors(k: Vector3i) -> Array[Vector3i]:
	if k.z == 0:
		return [Vector3i(k.x + 1, k.y - 2, 1), Vector3i(k.x, k.y - 1, 1), Vector3i(k.x + 1, k.y - 1, 1)]
	return [Vector3i(k.x, k.y + 1, 0), Vector3i(k.x - 1, k.y + 1, 0), Vector3i(k.x - 1, k.y + 2, 0)]


## Canonical key of the edge of hex c toward DIRS[d]; directions 3..5 use the neighbor's key.
static func edge(c: Vector2i, d: int) -> Vector3i:
	if d < 3:
		return Vector3i(c.x, c.y, d)
	var n := c + DIRS[d]
	return Vector3i(n.x, n.y, d - 3)


## Key of the edge between adjacent hexes a and b, or null if they aren't adjacent.
static func edge_between(a: Vector2i, b: Vector2i) -> Variant:
	var d := DIRS.find(b - a)
	return null if d < 0 else edge(a, d)


## Key of the edge joining adjacent corners a and b (the edge between the two hexes they share).
static func corner_edge(a: Vector3i, b: Vector3i) -> Vector3i:
	var shared: Array[Vector2i] = []
	var hb := corner_hexes(b)
	for h in corner_hexes(a):
		if h in hb:
			shared.append(h)
	assert(shared.size() == 2, "corners %s and %s are not adjacent" % [a, b])
	return edge_between(shared[0], shared[1])
