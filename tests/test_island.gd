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
		check(a.terrain == b.terrain and a.surface == b.surface and a._height == b._height,
			"MapData deterministic (seed %d)" % seed)
		check(a.terrain == Island.generate(seed, 9), "MapData terrain = Island (seed %d)" % seed)
		check(a.surface.size() == a.terrain.size() and a.improvements.is_empty(), "MapData defaults (seed %d)" % seed)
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

	# picking: a ray straight down onto each land tile hits that tile
	var board = preload("res://scripts/board_view.gd").new()
	var tiles := Island.generate(7, 9)
	board.build(tiles, 7)
	for c in board.tops:
		var above: Vector3 = Hex.to_world(c) + Vector3(0.2, 20, -0.1)
		check(board.pick(above, Vector3.DOWN) == c, "pick %s" % c)
	check(board.pick(Vector3(500, 20, 0), Vector3.DOWN) == null, "pick off-map is null")
	board.free()

	print("tests: %d failure(s)" % fails)
	quit(1 if fails else 0)
