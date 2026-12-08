extends RefCounted
## Rivers along hex edges (design §5.5, findings/rivers.md). Pure data.
## Priority-flood over hex corners from the coast gives every land corner a downhill pointer
## that reaches the sea without loops; 2-4 sources high inland walk it, merging into the
## first river they meet.

const Hex = preload("res://scripts/hex.gd")
const Island = preload("res://scripts/island.gd")
const T = Island.T

const MOUNTAIN_BONUS := 0.6  # corner height adds 0.6/3 per mountain hex (as the approved render)
const MIN_EDGES := 4
const SOURCE_SPACING := 4    # hex distance between sources' first hexes
const SOURCE_TOP := 0.3      # sources come from the highest 30% of inland corners


## Fills m.rivers (edges, paths) for MapData m. Seeded seed + 2, independent of the global RNG.
static func fill(m) -> void:
	var height := {}
	var coastal := {}
	for c in Hex.spiral(Vector2i.ZERO, m.radius):
		for n in 2:
			var k := Vector3i(c.x, c.y, n)
			var h := 0.0
			var sea := false
			for hx in Hex.corner_hexes(k):
				var t: int = m.terrain.get(hx, T.OCEAN)
				sea = sea or t == T.OCEAN
				h += m.base_height(hx) + (MOUNTAIN_BONUS if t == T.MOUNTAIN else 0.0)
			height[k] = h / 3.0
			coastal[k] = sea

	# priority-flood from the coast: filled height never drops going upstream
	var down := {}
	var filled := {}
	var open: Array[Vector3i] = []
	for k in height:
		if coastal[k]:
			down[k] = k
			filled[k] = height[k]
			open.append(k)
	while not open.is_empty():
		var bi := 0
		for i in open.size():  # ponytail: linear min-scan, ~540 corners; a heap if maps grow
			if filled[open[i]] < filled[open[bi]]:
				bi = i
		var cur: Vector3i = open[bi]
		open.remove_at(bi)
		for nb in Hex.corner_neighbors(cur):
			if height.has(nb) and not down.has(nb):
				down[nb] = cur
				filled[nb] = maxf(height[nb], filled[cur])
				open.append(nb)

	# sources: shuffled among the highest inland corners, spaced apart
	var inland: Array = down.keys().filter(func(k): return not coastal[k])
	inland.sort_custom(func(a, b): return filled[a] > filled[b] or (filled[a] == filled[b] and _less(a, b)))
	var cands := inland.slice(0, ceili(inland.size() * SOURCE_TOP))
	var rng := RandomNumberGenerator.new()
	rng.seed = m.seed + 2
	for i in range(cands.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = cands[i]
		cands[i] = cands[j]
		cands[j] = tmp
	var want := rng.randi_range(2, 4)

	var used := {}
	var firsts: Array[Vector2i] = []
	for src in cands:
		if m.rivers.paths.size() >= want:
			break
		var first := Vector2i(src.x, src.y)
		if used.has(src) or firsts.any(func(f): return Hex.distance(f, first) < SOURCE_SPACING):
			continue
		var path: Array[Vector3i] = [src]
		var v: Vector3i = src
		while down[v] != v and not used.has(v):
			v = down[v]
			path.append(v)
		if path.size() - 1 < MIN_EDGES:
			continue
		var idx: int = m.rivers.paths.size()
		for i in path.size() - 1:
			m.rivers.edges[Hex.corner_edge(path[i], path[i + 1])] = idx
		for k in path:
			used[k] = true
		firsts.append(first)
		m.rivers.paths.append(path)
		m.rivers.levels.append(path.map(func(k): return filled[k]))


static func _less(a: Vector3i, b: Vector3i) -> bool:
	return a.x < b.x or (a.x == b.x and (a.y < b.y or (a.y == b.y and a.z < b.z)))
