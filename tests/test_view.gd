extends SceneTree
## Run: godot --headless --path . --script res://tests/test_view.gd
## View-side checks on CPU state only (mesh data, picking); visuals are checked by screenshot.

const Hex = preload("res://scripts/hex.gd")
const Island = preload("res://scripts/island.gd")
const MapData = preload("res://scripts/map_data.gd")
const BoardView = preload("res://scripts/board_view.gd")
const T = Island.T

var fails := 0


func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		printerr("FAIL: ", msg)


func _init() -> void:
	var map := MapData.generate(7, 9)
	var board = BoardView.new()
	board.build(map)
	var tm = board.terrain

	# exact sampling: height_at is the rendered surface
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var worst := 0.0
	for i in 1000:
		var xz := Vector2(rng.randf_range(-17.5, 17.5), rng.randf_range(-15.5, 15.5))
		var hit: Dictionary = tm.tri.intersect_ray(Vector3(xz.x, 50, xz.y), Vector3.DOWN)
		worst = maxf(worst, absf(hit.position.y - tm.height_at(xz)))
	check(worst < 1e-3, "height_at matches the mesh (worst %.5f)" % worst)

	# deterministic view
	var again = BoardView.new()
	again.build(MapData.generate(7, 9))
	check(again.terrain._h == tm._h and again.surface_image.get_data() == board.surface_image.get_data(),
		"same seed, same mesh and layers")
	again.free()

	# oblique picks from camera-like angles: the aimed hex, unless a peak in front hides it
	var total := 0
	var exact := 0
	for c in map.terrain:
		if map.terrain[c] == T.OCEAN:
			continue
		var w := Hex.to_world(c)
		var s := Vector3(w.x, maxf(tm.height_at(Vector2(w.x, w.z)), 0.0), w.z)
		for pitch in [35.0, 60.0]:
			for yaw in [0.0, 90.0, 180.0, 270.0]:
				var off := Vector3(0, sin(deg_to_rad(pitch)), cos(deg_to_rad(pitch))).rotated(Vector3.UP, deg_to_rad(yaw)) * 20.0
				var from := s + off
				var dir := -off.normalized()
				var got: Variant = board.pick(from, dir)
				total += 1
				if got == c:
					exact += 1
				else:
					var p: Variant = tm.ray(from, dir)
					check(p != null and from.distance_to(p) < 20.0 - 0.01,
						"pick %s at pitch %d yaw %d gave %s without occlusion" % [c, pitch, yaw, got])
	check(exact >= total * 0.9, "oblique picks hit the aimed hex %d/%d" % [exact, total])
	print("oblique picks: %d/%d hit the aimed hex" % [exact, total])

	# coast: drawn beach inside a true ocean hex picks that ocean hex
	var coast := 0
	for ix in range(-140, 141, 2):
		for iz in range(-120, 121, 2):
			var xz := Vector2(ix * 0.12, iz * 0.12)
			var true_hex := Hex.from_world(Vector3(xz.x, 0, xz.y))
			if Hex.distance(true_hex, Vector2i.ZERO) > 9 or map.terrain[true_hex] != T.OCEAN:
				continue
			var drawn: int = map.terrain.get(tm.look_owner(xz), T.OCEAN)
			var h: float = tm.height_at(xz)
			if drawn == T.OCEAN or h < 0.05 or coast >= 40:
				continue
			coast += 1
			var s := Vector3(xz.x, h, xz.y)
			var from := s + Vector3(0, 0.866, 0.5) * 20.0
			var got: Variant = board.pick(from, (s - from).normalized())
			var p: Variant = tm.ray(from, (s - from).normalized())
			check(got == true_hex or from.distance_to(p) < 20.0 - 0.01,
				"coast point %s picks ocean hex %s (got %s)" % [xz, true_hex, got])
	check(coast >= 10, "found coast points where beach is drawn in an ocean hex (%d)" % coast)
	print("coast points checked: %d" % coast)

	check(board.pick(Vector3(500, 20, 0), Vector3.DOWN) == null, "pick off-map is null")
	check(Hex.distance(Hex.from_world(Vector3(17.5, 0, 0)), Vector2i.ZERO) == 10, "test point is outside radius 9")
	check(board.pick(Vector3(17.5, 20, 0), Vector3.DOWN) == null, "pick beyond map radius is null")
	check(board.pick(Vector3(0, 20, 0), Vector3.UP) == null, "pick away from the map is null")

	# layer texture: one texel per hex
	for c in map.terrain:
		var layer := int(round(board.surface_image.get_pixel(c.x + 12, c.y + 12).r * 255.0))
		check(layer == BoardView.TERRAIN_LAYER[map.terrain[c]], "layer texel %s" % c)

	# refresh: one hex's layer changes, nothing else, and the mesh is not rebuilt
	var c := Vector2i(0, 0)
	for h in map.terrain:
		if map.terrain[h] == T.MEADOW:
			c = h
			break
	var before: PackedByteArray = board.surface_image.get_data()
	var mesh_before = tm.mesh
	map.surface[c] = MapData.Surface.FARMLAND
	board.refresh(c)
	var after: PackedByteArray = board.surface_image.get_data()
	var changed := 0
	for i in before.size():
		if before[i] != after[i]:
			changed += 1
	check(changed == 1, "refresh changed %d texels, expected 1" % changed)
	check(int(round(board.surface_image.get_pixel(c.x + 12, c.y + 12).r * 255.0)) == BoardView.SURFACE_LAYER[MapData.Surface.FARMLAND],
		"refreshed texel is the farmland layer")
	check(tm.mesh == mesh_before, "refresh did not rebuild the mesh")
	map.surface[c] = MapData.Surface.NATURAL
	board.refresh(c)
	check(board.surface_image.get_data() == before, "refresh back to NATURAL restores the texel")

	# painted layers: one texture array layer per layer index
	var arr: Texture2DArray = preload("res://scripts/assets.gd").ground_array()
	check(arr.get_layers() == BoardView.LAYER_COLOR.size(), "ground array has %d layers" % arr.get_layers())

	board.free()
	print("view tests: %d failure(s)" % fails)
	quit(1 if fails else 0)
