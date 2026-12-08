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
