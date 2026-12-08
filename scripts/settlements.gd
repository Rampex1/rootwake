extends RefCounted
## Demo settlements for the sandbox (design §5.6). Pure data; ties broken by lowest (q, r).
## A step with no candidate is skipped; without a village, everything after it is skipped.

const Hex = preload("res://scripts/hex.gd")
const Island = preload("res://scripts/island.gd")
const T = Island.T


static func fill(m) -> void:
	var K = m.Kind
	var S = m.State
	var rng := RandomNumberGenerator.new()
	rng.seed = m.seed + 3
	var hexes: Array = m.terrain.keys()
	hexes.sort_custom(_less)

	# 1. village: coastal meadow with the most meadow neighbors, preferring hexes no river touches
	var village: Variant = null
	var best := []
	for c in hexes:
		if m.terrain[c] != T.MEADOW or not Hex.neighbors(c).any(func(n): return _t(m, n) == T.OCEAN):
			continue
		var key := [1 if m.rivers.touches(c) else 0, -Hex.neighbors(c).filter(func(n): return _t(m, n) == T.MEADOW).size()]
		if village == null or key < best:
			village = c
			best = key
	if village == null:
		return
	m.set_improvement(village, m.Improvement.new(K.VILLAGE, S.COMPLETE, rng.randi_range(0, 5)))

	# 2. up to 3 adjacent farms
	var nb := Hex.neighbors(village)
	nb.sort_custom(_less)
	var farms := 0
	for n in nb:
		if farms < 3 and _t(m, n) in [T.MEADOW, T.HILLS] and not m.improvements.has(n):
			m.set_improvement(n, m.Improvement.new(K.FARM, S.COMPLETE, rng.randi_range(0, 5)))
			farms += 1

	# 3. lumber camp: the nearest forest
	var forest: Variant = _nearest(m, hexes, village, func(c): return m.terrain[c] == T.FOREST)
	if forest != null:
		m.set_improvement(forest, m.Improvement.new(K.LUMBER_CAMP, S.COMPLETE, rng.randi_range(0, 5)))

	# 4. a village under construction, at least 4 hexes away
	var site: Variant = _nearest(m, hexes, village, func(c): return m.terrain[c] == T.MEADOW and Hex.distance(c, village) >= 4)
	if site != null:
		m.set_improvement(site, m.Improvement.new(K.VILLAGE, S.BUILDING, rng.randi_range(0, 5)))

	# 5. a ruined farm, at least 4 hexes from both villages
	var ruin: Variant = _nearest(m, hexes, village, func(c): return m.terrain[c] == T.MEADOW and Hex.distance(c, village) >= 4 \
		and (site == null or Hex.distance(c, site) >= 4))
	if ruin != null:
		m.set_improvement(ruin, m.Improvement.new(K.FARM, S.RUINED, rng.randi_range(0, 5)))


## Nearest unimproved hex to `from` that passes `ok`, preferring hexes no river touches (room for
## buildings). Hexes are pre-sorted, so ties go to lowest (q, r).
static func _nearest(m, hexes: Array, from: Vector2i, ok: Callable) -> Variant:
	for dry in [true, false]:
		var found: Variant = null
		for c in hexes:
			if not m.improvements.has(c) and ok.call(c) and not (dry and m.rivers.touches(c)) \
					and (found == null or Hex.distance(c, from) < Hex.distance(found, from)):
				found = c
		if found != null:
			return found
	return null


static func _t(m, c: Vector2i) -> int:
	return m.terrain.get(c, T.OCEAN)


static func _less(a: Vector2i, b: Vector2i) -> bool:
	return a.x < b.x or (a.x == b.x and a.y < b.y)
