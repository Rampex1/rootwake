extends SceneTree
## Run: godot --headless --path . --script res://tests/test_island.gd

const Hex = preload("res://scripts/hex.gd")
const Island = preload("res://scripts/island.gd")
const MapData = preload("res://scripts/map_data.gd")

var fails := 0


func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		printerr("FAIL: ", msg)


func _imps(m: MapData) -> Array:
	var out := []
	for c in m.improvements:
		var i = m.improvements[c]
		out.append([c, i.kind, i.state, i.turn])
	return out


func _init() -> void:
	for c in Hex.spiral(Vector2i.ZERO, 6):
		check(Hex.from_world(Hex.to_world(c)) == c, "world round-trip %s" % c)
		# points near the edge of a hex still map to it
		check(Hex.from_world(Hex.to_world(c) + Vector3(0.7, 0, 0.3)) == c, "inside hex %s" % c)
	check(Hex.spiral(Vector2i.ZERO, 2).size() == 19, "spiral count")
	check(Hex.distance(Vector2i(0, 0), Vector2i(3, -1)) == 3, "distance")
	for n in Hex.neighbors(Vector2i(2, -1)):
		check(Hex.distance(n, Vector2i(2, -1)) == 1, "neighbor distance")

	check(Island.generate(42, 9) == Island.generate(42, 9), "deterministic")
	for seed in 30:
		var tiles := Island.generate(seed, 9)
		var land := 0
		for c in tiles:
			if tiles[c] != Island.T.OCEAN:
				land += 1
			if Hex.distance(c, Vector2i.ZERO) == 9:
				check(tiles[c] == Island.T.OCEAN, "edge is ocean (seed %d)" % seed)
		check(land >= 60 and land <= 220, "land count %d (seed %d)" % [land, seed])

	# MapData: deterministic, wraps today's terrain, heights from one source
	for seed in 30:
		var a := MapData.generate(seed, 9)
		var b := MapData.generate(seed, 9)
		check(a.terrain == b.terrain and a.surface == b.surface and a._height == b._height and a.rivers.edges == b.rivers.edges
			and _imps(a) == _imps(b),
			"MapData deterministic (seed %d)" % seed)
		check(a.terrain == Island.generate(seed, 9), "MapData terrain = Island (seed %d)" % seed)
		check(a.surface.size() == a.terrain.size(), "every hex has a surface (seed %d)" % seed)
		# settlements: allowed terrain, ground under each, a coastal village with adjacent farms
		var villages := 0
		for c in a.improvements:
			var imp = a.improvements[c]
			check(a.terrain[c] in MapData.ALLOWED[imp.kind], "improvement on allowed terrain %s (seed %d)" % [c, seed])
			check(a.surface[c] == MapData.GROUND[imp.kind], "ground under improvement %s (seed %d)" % [c, seed])
			if imp.kind == MapData.Kind.VILLAGE and imp.state == MapData.State.COMPLETE:
				villages += 1
				check(Hex.neighbors(c).any(func(n): return a.terrain.get(n, Island.T.OCEAN) == Island.T.OCEAN), "village is coastal (seed %d)" % seed)
			if imp.kind == MapData.Kind.FARM and imp.state == MapData.State.COMPLETE:
				check(Hex.neighbors(c).any(func(n): return a.improvements.has(n) and a.improvements[n].kind == MapData.Kind.VILLAGE),
					"farm next to a village (seed %d)" % seed)
		check(villages == 1, "one complete village (seed %d)" % seed)
		for c in a.surface:
			if not a.improvements.has(c):
				check(a.surface[c] == MapData.Surface.NATURAL, "unimproved hexes are NATURAL (seed %d)" % seed)
		for c in Hex.spiral(Vector2i.ZERO, MapData.HEIGHT_RADIUS):
			var t: int = a.terrain.get(c, Island.T.OCEAN)
			var h := a.base_height(c)
			if t != Island.T.OCEAN:
				check(h == MapData.BASE_H[t], "land height %s (seed %d)" % [c, seed])
			else:
				check(h <= -0.3 and h >= MapData.FLOOR, "ocean height %s (seed %d)" % [c, seed])
	var m := MapData.generate(7, 9)
	check(m.base_height(Vector2i(40, 0)) == MapData.FLOOR, "height beyond radius 12 is the floor")
	for c in m.terrain:  # ocean right next to land is the shallowest shelf
		if m.terrain[c] == Island.T.OCEAN:
			for n in Hex.neighbors(c):
				if m.terrain.get(n, Island.T.OCEAN) != Island.T.OCEAN:
					check(is_equal_approx(m.base_height(c), -0.3), "shelf next to land %s" % c)
					break

	# corners and edges
	for c in Hex.spiral(Vector2i.ZERO, 3):
		for n in 2:
			var k := Vector3i(c.x, c.y, n)
			for h in Hex.corner_hexes(k):
				check(is_equal_approx(Hex.corner_pos(k).distance_to(Hex.to_world(h)), Hex.SIZE), "corner %s touches hex %s" % [k, h])
			for nb in Hex.corner_neighbors(k):
				check(is_equal_approx(Hex.corner_pos(k).distance_to(Hex.corner_pos(nb)), Hex.SIZE), "corner neighbor %s %s" % [k, nb])
				check(k in Hex.corner_neighbors(nb), "corner neighbors symmetric %s %s" % [k, nb])
				var e := Hex.corner_edge(k, nb)
				check(e == Hex.corner_edge(nb, k), "corner_edge symmetric")
				var mid_hexes := (Hex.to_world(Vector2i(e.x, e.y)) + Hex.to_world(Vector2i(e.x, e.y) + Hex.DIRS[e.z])) / 2.0
				check(mid_hexes.is_equal_approx((Hex.corner_pos(k) + Hex.corner_pos(nb)) / 2.0), "edge %s lies between corners %s %s" % [e, k, nb])
		for d in 6:
			check(Hex.edge(c, d) == Hex.edge(c + Hex.DIRS[d], (d + 3) % 6), "edge key symmetric %s %d" % [c, d])
			check(Hex.edge(c, d).z in [0, 1, 2], "edge key canonical")
	check(Hex.edge_between(Vector2i(0, 0), Vector2i(2, 0)) == null, "edge_between non-adjacent")

	# between / touches against a hand-built river
	var rd := MapData.RiverData.new()
	rd.edges[Hex.edge(Vector2i(0, 0), 0)] = 0
	check(rd.between(Vector2i(0, 0), Vector2i(1, 0)) and rd.between(Vector2i(1, 0), Vector2i(0, 0)), "between both ways")
	check(not rd.between(Vector2i(0, 0), Vector2i(0, 1)) and not rd.between(Vector2i(0, 0), Vector2i(2, 0)), "between other edges")
	check(rd.touches(Vector2i(0, 0)) and rd.touches(Vector2i(1, 0)) and not rd.touches(Vector2i(0, 1)), "touches")

	# river invariants over seeds 0-29
	var with_rivers := 0
	var n_paths := 0
	for seed in 30:
		var a := MapData.generate(seed, 9)
		var b := MapData.generate(seed, 9)
		var r = a.rivers
		check(r.edges == b.rivers.edges and r.paths == b.rivers.paths, "rivers deterministic (seed %d)" % seed)
		with_rivers += 1 if r.paths.size() > 0 else 0
		n_paths += r.paths.size()
		var path_edges := 0
		var seen := {}
		for i in r.paths.size():
			var p: Array = r.paths[i]
			var lv: Array = r.levels[i]
			path_edges += p.size() - 1
			check(p.size() - 1 >= 4, "path has >= 4 edges (seed %d)" % seed)
			for j in p.size() - 1:
				check(lv[j + 1] <= lv[j], "water level never rises (seed %d path %d)" % [seed, i])
			var end: Vector3i = p[-1]
			var coastal := Hex.corner_hexes(end).any(func(h): return a.terrain.get(h, Island.T.OCEAN) == Island.T.OCEAN)
			check(coastal or seen.has(end), "path %d ends at the coast or joins an earlier river (seed %d)" % [i, seed])
			for k in p:
				seen[k] = true
		check(r.edges.size() == path_edges, "paths share no edge (seed %d)" % seed)
		for e in r.edges:
			var h1 := Vector2i(e.x, e.y)
			for h in [h1, h1 + Hex.DIRS[e.z]]:
				check(a.terrain.get(h, Island.T.OCEAN) != Island.T.OCEAN, "river edge %s has land both sides (seed %d)" % [e, seed])
		for c in a.terrain:
			var any := false
			for d in 6:
				check(r.between(c, c + Hex.DIRS[d]) == r.edges.has(Hex.edge(c, d)), "between matches edges")
				any = any or r.edges.has(Hex.edge(c, d))
			check(r.touches(c) == any, "touches matches edges")
	print("rivers: %d of 30 seeds have rivers, %.1f paths per seed" % [with_rivers, n_paths / 30.0])
	check(with_rivers >= 27, "at least 1 river on >= 27 of 30 seeds")

	# an all-forest map has no coastal meadow: no village, nothing else, no errors
	var wood := MapData.new()
	wood.seed = 1
	wood.radius = 3
	for c in Hex.spiral(Vector2i.ZERO, 3):
		wood.terrain[c] = Island.T.FOREST
		wood.surface[c] = MapData.Surface.NATURAL
	MapData.Settlements.fill(wood)
	check(wood.improvements.is_empty(), "all-forest map gets no settlements")

	print("tests: %d failure(s)" % fails)
	quit(1 if fails else 0)
