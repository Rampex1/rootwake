extends RefCounted
## Procedural island terrain. Pure data: no nodes, no rendering.

const Hex = preload("res://scripts/hex.gd")

enum T { OCEAN, BEACH, MEADOW, FOREST, MARSH, HILLS, MOUNTAIN }
const NAMES := ["Ocean", "Beach", "Meadow", "Forest", "Marsh", "Hills", "Mountain"]


## Returns { Vector2i: T } for every hex within `radius`. Same seed, same island.
static func generate(seed: int, radius: int) -> Dictionary:
	var elev := FastNoiseLite.new()
	elev.seed = seed
	elev.frequency = 0.09
	elev.fractal_octaves = 3
	var moist := FastNoiseLite.new()
	moist.seed = seed + 1
	moist.frequency = 0.14

	var out := {}
	for c in Hex.spiral(Vector2i.ZERO, radius):
		var p := Hex.to_world(c)
		var d := float(Hex.distance(c, Vector2i.ZERO)) / radius
		var e := elev.get_noise_2d(p.x, p.z) + 0.75 - d * d
		var m := moist.get_noise_2d(p.x, p.z) * 0.5 + 0.5
		out[c] = T.OCEAN if d >= 1.0 else _terrain(e, m)
	return out


static func _terrain(e: float, m: float) -> T:
	if e < 0.32: return T.OCEAN
	if e < 0.42: return T.BEACH
	if e > 0.92: return T.MOUNTAIN
	if e > 0.78: return T.HILLS
	if m > 0.62 and e < 0.6: return T.MARSH
	if m > 0.48: return T.FOREST
	return T.MEADOW
