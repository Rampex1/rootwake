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

	_test_g5(board)

	board.free()
	print("view tests: %d failure(s)" % fails)
	quit(1 if fails else 0)


# --- G5: a board driven by a Game (refresh each of game.changed), windmills, ruined camps ---

const Game = preload("res://scripts/game.gd")
const GameState = preload("res://scripts/game_state.gd")
const Rules = preload("res://scripts/rules.gd")
const Assets = preload("res://scripts/assets.gd")


func _test_g5(board) -> void:
	_g5_texel_undo(board)
	_g5_windmill(board)
	_g5_ruined_camp()


## g.changed, read by name so this file compiles before Game.changed exists (an off-map hex if missing).
func _g5_changed(g: Game) -> Array:
	var v: Variant = g.get("changed")
	check(v is Array, "Game.changed exists and is an Array")
	if v is Array:
		return v
	return [Vector2i(9999, 9999)]


func _g5_refresh(board, g: Game) -> void:
	for c in _g5_changed(g):
		board.refresh(c)


func _g5_texel(board, c: Vector2i) -> int:
	return int(round(board.surface_image.get_pixel(c.x + BoardView.LAYER_RADIUS, c.y + BoardView.LAYER_RADIUS).r * 255.0))


## A started game (seeds 0-19) with a MEADOW hex x in range of a root and a MEADOW/BEACH hex v next to it,
## neither rooted nor a pending landing: {game, x, v}, or {} if none.
func _g5_find(want_x: Array) -> Dictionary:
	for sd in 20:
		var g: Game = Game.new()
		g.start(sd)
		var s: GameState = g.state
		var pending: Array = s.landings.map(func(l): return l.hex)
		var keys: Array = s.map.terrain.keys()
		keys.sort()
		for x in keys:
			if s.map.terrain[x] not in want_x or s.roots.has(x) or x in pending \
					or not s.roots.keys().any(func(r): return Hex.distance(r, x) <= Rules.RANGE):
				continue
			for v in Hex.neighbors(x):
				if s.map.terrain.get(v, T.OCEAN) in [T.MEADOW, T.BEACH] and not s.roots.has(v) and not v in pending:
					return {"game": g, "x": x, "v": v}
	return {}


# 8. overgrow a farm, refresh changed: the texel changes; undo, refresh changed: the layers are back
func _g5_texel_undo(board) -> void:
	var f := _g5_find([T.MEADOW])
	check(not f.is_empty(), "found a meadow in range of a root with a village spot next to it")
	if f.is_empty():
		return
	var g: Game = f.game
	var x: Vector2i = f.x
	var s: GameState = g.state
	var t: Dictionary = Rules.new_town(s, f.v)
	s.map.set_improvement(x, MapData.Improvement.new(MapData.Kind.FARM, MapData.State.COMPLETE, Rules.layout_turn(s, x)))
	s.owner[x] = t.id
	s.worked[x] = 0
	s.phase = GameState.Phase.POWERS
	s.energy = 10
	g.snapshot = s.clone()
	board.build(s.map)
	var texel := _g5_texel(board, x)
	check(texel == BoardView.SURFACE_LAYER[MapData.Surface.FARMLAND], "fixture: the farm's texel is the farmland layer")
	var data: PackedByteArray = board.surface_image.get_data()
	check(g.act({"type": "power", "id": "overgrow", "target": x}), "fixture: overgrow the farm at %s" % x)
	_g5_refresh(board, g)
	check(_g5_texel(board, x) != texel, "overgrow + refresh changed: the farm's texel changed")
	check(_g5_texel(board, x) == BoardView.TERRAIN_LAYER[T.MEADOW], "overgrow + refresh changed: the texel is the meadow layer")
	check(not board.improvement_view.nodes.has(x), "overgrow + refresh changed: the farm's buildings are gone")
	check(g.undo(), "fixture: undo")
	_g5_refresh(board, g)
	check(_g5_texel(board, x) == texel, "undo + refresh changed: the farm's texel is back")
	check(board.surface_image.get_data() == data, "undo + refresh changed: the whole layer image is as before the act")
	check(board.improvement_view.nodes.has(x), "undo + refresh changed: the farm's buildings are back")


## Does node show exactly parts (place's models and transforms, in order)?
func _g5_node_matches(node: Node3D, parts: Array) -> bool:
	if node == null or node.get_child_count() != parts.size():
		return false
	for i in parts.size():
		var mi := node.get_child(i) as MeshInstance3D
		if mi == null or mi.mesh != Assets.model_mesh(parts[i].model) or not mi.transform.is_equal_approx(parts[i].xform):
			return false
	return true


# 9. a second farm next to a village (End turn + refresh changed): exactly one windmill, and the view
# shows it where place() says (the old first farm is rebuilt too)
func _g5_windmill(board) -> void:
	var g: Game = null
	var home := Vector2i.ZERO
	var first := Vector2i.ZERO  # the farm already there: the highest (q, r) farmable neighbour
	var second := Vector2i.ZERO  # the town's Farm target: the lowest, so the windmill moves to it
	for sd in 20:
		var gs: Game = Game.new()
		gs.start(sd)
		var s: GameState = gs.state
		var keys: Array = s.map.terrain.keys()
		keys.sort()
		for v in keys:
			if s.map.terrain[v] != T.MEADOW or s.roots.has(v):
				continue
			var nb: Array = Hex.neighbors(v).filter(func(n): return s.map.terrain.get(n, T.OCEAN) in [T.MEADOW, T.HILLS] and not s.roots.has(n))
			if nb.size() >= 2:
				nb.sort()
				g = gs
				home = v
				first = nb[-1]
				second = nb[0]
				break
		if g != null:
			break
	check(g != null, "found a meadow with two farmable neighbours")
	if g == null:
		return
	var st: GameState = g.state
	st.landings.clear()  # no other village nearby
	st.next_wave = Rules.WAVES.size()
	var t: Dictionary = Rules.new_town(st, home)
	st.map.set_improvement(first, MapData.Improvement.new(MapData.Kind.FARM, MapData.State.COMPLETE, Rules.layout_turn(st, first)))
	st.owner[first] = t.id
	st.worked[first] = 0
	st.towns[t.id]["intent"] = {"kind": Rules.FARM, "target": second}
	st.phase = GameState.Phase.POWERS
	g.snapshot = st.clone()
	board.build(st.map)
	var tm = board.terrain
	var iv = board.improvement_view
	check(Improvements.place(st.map, tm, first)[0].model == Improvements.WINDMILL, "fixture: the only farm has the windmill")
	check(g.end_turn(), "fixture: end turn")
	var imp: Variant = st.map.improvements.get(second)
	check(imp != null and imp.kind == MapData.Kind.FARM and imp.state == MapData.State.COMPLETE, "fixture: the town farmed %s" % second)
	var ch := _g5_changed(g)
	_g5_refresh(board, g)
	check(second in ch, "end turn: the new farm is in changed")
	check(first in ch, "end turn: the village's other farm (its windmill moves) is in changed")
	var farms: Array = Hex.neighbors(home).filter(func(n):
		var i: Variant = st.map.improvements.get(n)
		return i != null and i.kind == MapData.Kind.FARM and i.state == MapData.State.COMPLETE)
	check(farms.size() == 2, "fixture: the village has 2 farms (got %d)" % farms.size())
	var mills := 0
	for fm in farms:
		if Improvements.place(st.map, tm, fm)[0].model == Improvements.WINDMILL:
			mills += 1
		check(_g5_node_matches(iv.nodes.get(fm), Improvements.place(st.map, tm, fm)), "farm %s: the view node shows what place() gives" % fm)
	check(mills == 1, "exactly one of the village's farms has a windmill (got %d)" % mills)
	check(Improvements.place(st.map, tm, second)[0].model == Improvements.WINDMILL, "the windmill moved to the lowest (q, r) farm")


# 10. a RUINED lumber camp shows stumps but no lumber pile; a COMPLETE one shows both
func _g5_ruined_camp() -> void:
	var m := MapData.generate(7, 9, false)
	var t2 = TerrainMesh.new()
	t2.build(m)
	var stumps: Array = Scatter.FAMILY["stump"][0]
	var lumber: Array = Scatter.FAMILY["lumber"][0]
	var complete_both := 0
	var ruined_stumps := 0
	var ruined_lumber := 0
	for c in m.terrain:
		if m.terrain[c] != T.FOREST:
			continue
		m.set_improvement(c, MapData.Improvement.new(MapData.Kind.LUMBER_CAMP, MapData.State.COMPLETE))
		var a := Scatter.plan(m, t2, c)
		if a.any(func(p): return p.model in stumps) and a.any(func(p): return p.model in lumber):
			complete_both += 1
		m.set_improvement(c, MapData.Improvement.new(MapData.Kind.LUMBER_CAMP, MapData.State.RUINED))
		var b := Scatter.plan(m, t2, c)
		if b.any(func(p): return p.model in stumps):
			ruined_stumps += 1
		ruined_lumber += b.filter(func(p): return p.model in lumber).size()
	check(complete_both >= 1, "a COMPLETE lumber camp shows stumps and lumber (%d hexes)" % complete_both)
	check(ruined_stumps >= 1, "a RUINED lumber camp shows stumps (%d hexes)" % ruined_stumps)
	check(ruined_lumber == 0, "a RUINED lumber camp shows no lumber (%d lumber props)" % ruined_lumber)
