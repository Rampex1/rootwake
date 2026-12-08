extends SceneTree
## Run: godot --headless --path . --script res://tests/test_view.gd
## View-side checks on CPU state only (mesh data, picking); visuals are checked by screenshot.

const Hex = preload("res://scripts/hex.gd")
const Island = preload("res://scripts/island.gd")
const MapData = preload("res://scripts/map_data.gd")
const BoardView = preload("res://scripts/board_view.gd")
const Scatter = preload("res://scripts/scatter.gd")
const Improvements = preload("res://scripts/improvement_view.gd")
const TerrainMesh = preload("res://scripts/terrain_mesh.gd")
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
		var want: int = BoardView.SURFACE_LAYER[map.surface[c]] if BoardView.SURFACE_LAYER.has(map.surface[c]) else BoardView.TERRAIN_LAYER[map.terrain[c]]
		check(layer == want, "layer texel %s" % c)

	# refresh: one hex's layer changes, nothing else, and the mesh is not rebuilt
	var c := Vector2i(0, 0)
	for h in map.terrain:
		if map.terrain[h] == T.MEADOW and not map.improvements.has(h):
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

	# scatter refresh: only the chunk that owns the hex is rebuilt; CLEARED shows stumps
	var sc = board.scatter
	var counts: Dictionary = sc.rebuilds.duplicate()
	map.surface[c] = MapData.Surface.CLEARED
	board.refresh(c)
	var own: Vector2i = Scatter.chunk_of(c)
	for key in counts:
		check(sc.rebuilds[key] == counts[key] + (1 if key == own else 0), "chunk %s rebuild count" % key)
	var stumps := Scatter.plan(map, tm, c).filter(func(p): return p.model in Scatter.FAMILY["stump"][0])
	check(stumps.size() >= 1, "a CLEARED hex has stumps")
	map.surface[c] = MapData.Surface.NATURAL
	board.refresh(c)

	# scatter over seeds 0-29: deterministic, dense forests, land not bare, every prop on its own
	# hex's drawn terrain and above the shoreline
	var trees := 0
	var forests := 0
	var props := 0
	var land := 0
	var bad := 0
	var tree_models: Array = Scatter.FAMILY["tree"][0]
	var river_bad := 0
	var river_pts := 0
	for s in 30:
		var m := MapData.generate(s, 9)
		var t2 = TerrainMesh.new()
		t2.build(m)
		# drawn rivers: one line per path; water never rises; carved ground lies under the water
		check(t2.rivers.size() == m.rivers.paths.size(), "one drawn river per path (seed %d)" % s)
		for line in t2.rivers:
			for j in line.size():
				if j > 0 and line[j].y > line[j - 1].y + 1e-5:
					river_bad += 1
				if line[j].y >= 0.0:
					river_pts += 1
					if t2.height_at(Vector2(line[j].x, line[j].z)) > line[j].y - 0.02:
						river_bad += 1
		for h in m.terrain:
			if m.terrain[h] == T.OCEAN:
				continue
			var a := Scatter.plan(m, t2, h)
			var b := Scatter.plan(m, t2, h)
			check(a.size() == b.size() and (a.is_empty() or a[-1].xform == b[-1].xform), "scatter deterministic %d %s" % [s, h])
			land += 1
			props += a.size()
			for p in a:
				var xz := Vector2(p.xform.origin.x, p.xform.origin.z)
				if t2.look_owner(xz) != h or t2.height_at(xz) < Scatter.MIN_H or t2.in_channel(xz):
					bad += 1
			if m.terrain[h] == T.FOREST:
				forests += 1
				trees += a.filter(func(p): return p.model in tree_models).size()
	print("scatter: %.1f trees per forest hex, %.1f props per land hex" % [float(trees) / forests, float(props) / land])
	check(float(trees) / forests >= 8.0, "forest hexes average >= 8 trees")
	check(float(props) / land >= 3.0, "land hexes average >= 3 props")
	print("rivers: %d water points checked" % river_pts)
	check(river_bad == 0, "%d river points rise downstream or lie above the carved ground" % river_bad)
	check(bad == 0, "%d props in a river channel, off their hex's drawn terrain or below the shoreline" % bad)

	# improvement refresh: only that hex's node is replaced
	var iv = board.improvement_view
	check(iv.nodes.size() == map.improvements.size(), "one node per improvement")
	var before_nodes: Dictionary = iv.nodes.duplicate()
	var vc: Vector2i = map.improvements.keys()[0]
	map.improvements[vc].state = MapData.State.RUINED
	board.refresh(vc)
	for k in before_nodes:
		check((iv.nodes[k] == before_nodes[k]) == (k != vc), "refresh replaced only %s (checked %s)" % [vc, k])
	check(Improvements.place(map, tm, vc).size() == 1, "a RUINED improvement shows its ruin only")

	# slots over seeds 0-29: every placed footprint corner on its own drawn terrain, above the
	# shoreline and clear of rivers; the main building always shows
	var slot_bad := 0
	var placed := 0
	for s in 30:
		var m := MapData.generate(s, 9)
		var t2 = TerrainMesh.new()
		t2.build(m)
		for h in m.improvements:
			var parts := Improvements.place(m, t2, h)
			check(not parts.is_empty(), "improvement %s shows its main building (seed %d)" % [h, s])
			for i in parts.size():
				placed += 1
				for q in parts[i].corners:
					if t2.look_owner(q) != h or t2.height_at(q) < Improvements.MIN_H or Improvements.river_distance(m, h, q) < Improvements.RIVER_GAP:
						slot_bad += 1
						if i == 0:
							print("main slot corner off: seed %d hex %s" % [s, h])
	print("improvements: %d models placed, %d bad footprint corners" % [placed, slot_bad])
	check(slot_bad == 0, "%d footprint corners off their hex, at the shoreline or by a river" % slot_bad)

	board.free()
	print("view tests: %d failure(s)" % fails)
	quit(1 if fails else 0)
