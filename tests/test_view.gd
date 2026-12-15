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
var _offer_missing := false
var _begin_missing := false  # D2a: Menu.begin is missing (reported once)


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
	_test_action_bar()
	_test_action_bar_review(board)
	_finish(board)  # awaits tweens and frames, so it ends the run itself


func _finish(board) -> void:
	await _test_settler_playback(board)
	await _test_settler_playback_review(board)
	await _test_card_effects(board)
	await _test_card_effects_review(board)
	await _test_playtest_main()
	await _test_awaken_main()
	await _test_picker_main()
	await _test_hand()
	await _test_sound()
	await _test_menu()
	await _test_menu_main()
	await _test_menu_review()
	await _test_card_art()
	await _test_card_art_review()
	await _test_cast(board)
	await _test_realfx(board)
	await _test_linger_view(board)
	await _test_spirits_view(board)
	await _test_menu_select()
	await _test_spirit_main()
	await _test_starters_view(board)
	await _test_spirit_art()
	await _test_d4_view(board)
	await _test_d5_view(board)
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


# --- Action bar: Hud.card (pure card model) and the Hud view (cards, End turn, Undo, signals) ---

const HUD_PATH := "res://scripts/hud.gd"
const AB_IDS := ["gather", "awaken", "spread", "tremor", "overgrow", "mist", "flood", "thicket", "undertow", "rockslide",
	"wisp", "dread", "regrow", "windseed", "quake", "squall", "wellspring"]  # D5: 17
const AB_GROWTH := ["gather", "awaken", "spread"]
const AB_POWERS := ["tremor", "overgrow", "mist", "flood", "thicket", "undertow", "rockslide", "wisp", "dread", "regrow", "windseed",
	"quake", "squall", "wellspring"]  # D5: the 14
var _ab_missing := {}  # card id -> reported missing from Hud.CARDS / Rules.POWERS


## Rules.offer(s), reached by name so this file compiles before it exists ([] and one failure if missing).
func _offer(s: GameState) -> Array:
	var R: Script = Rules
	if not R.has_method("offer"):
		if not _offer_missing:
			check(false, "Rules.offer(s) exists")
		_offer_missing = true
		return []
	return R.call("offer", s)


## The --auto growth of turn i (0-based): Awaken the first offer on the first two, then Gather.
func _auto_growth(s: GameState, i: int) -> Dictionary:
	var o := _offer(s)
	if i < 2 and not o.is_empty():
		return {"type": "growth", "option": "awaken", "pick": o[0]}
	return {"type": "growth", "option": "gather"}


## scripts/hud.gd, loaded by path so this file compiles before it exists (null if missing).
func _ab_hud() -> Variant:
	return load(HUD_PATH) if ResourceLoader.exists(HUD_PATH) else null


func _test_action_bar() -> void:
	var H: Variant = _ab_hud()
	check(H != null, "scripts/hud.gd exists")
	if H == null:
		return
	check(H.IDS == AB_IDS, "Hud.IDS is the card order (got %s)" % [H.IDS])
	_ab_cards_growth(H)
	_ab_cards_powers(H)
	_ab_cards_refusals(H)
	_ab_cards_over(H)
	_ab_cards_text(H)
	_ab_view(H)


## The spec of Rules.targets by brute force (keeps these checks independent of it).
func _ab_has_targets(s: GameState, a: Dictionary) -> bool:
	for c in s.map.terrain:
		var b := a.duplicate()
		b["target"] = c
		if Rules.legal(s, b) == "":
			return true
	return false


func _ab_card(H: Variant, s: GameState, id: String) -> Dictionary:
	if not _ab_known(H, id):
		return {"title": "", "cost": -2, "type": "", "text": "", "flavor": "", "usable": false, "reason": "no card %s" % id}
	var c: Dictionary = H.card(s, id)
	for k in ["title", "cost", "type", "text", "flavor", "usable", "reason"]:
		check(c.has(k), "card %s has key %s" % [id, k])
	check(c.get("title") is String and c.get("type") is String and c.get("text") is String and c.get("flavor") is String \
		and c.get("reason") is String, "card %s: title, type, text, flavor, reason are Strings" % id)
	check(c.get("cost") is int and c.get("usable") is bool, "card %s: cost is an int, usable a bool" % id)
	check(c.get("title") == id.capitalize(), "card %s: title %s" % [id, c.get("title")])
	check(c.get("cost") == (Rules.cost(s, id) if id in AB_POWERS else -1), "card %s: cost %s" % [id, c.get("cost")])
	check((c.get("reason") == "") == (c.get("usable") == true), "card %s: reason is empty iff usable (reason '%s')" % [id, c.get("reason")])
	return c


## Card id has a Hud.CARDS row and (a power) a Rules.POWERS row, so Hud.card can read it (one FAIL per missing id).
func _ab_known(H: Variant, id: String) -> bool:
	var cards: Variant = (H as Script).get_script_constant_map().get("CARDS")
	if cards is Dictionary and cards.has(id) and (id in AB_GROWTH or Rules.POWERS.has(id)):
		return true
	if not _ab_missing.has(id):
		_ab_missing[id] = true
		check(false, "D2b: Hud.CARDS and Rules.POWERS have %s (its card checks need them)" % id)
	return false


# 1. a fresh game, GROWTH: growth cards usable, powers refused with the phase reason
func _ab_cards_growth(H: Variant) -> void:
	var g: Game = Game.new()
	g.start(7)
	var s := g.state
	check(Rules.legal(s, {"type": "growth", "option": "awaken"}) == "choose a power to awaken",
		"fixture: a pick-less Awaken is refused with NEED_PICK (got '%s')" % Rules.legal(s, {"type": "growth", "option": "awaken"}))
	for id in ["gather", "awaken"]:
		var c := _ab_card(H, s, id)
		check(c.usable and c.reason == "", "GROWTH: %s usable, no reason (NEED_PICK counts as usable)" % id)
	check(_ab_has_targets(s, {"type": "growth", "option": "spread"}), "fixture: spread has targets at game start")
	var sp := _ab_card(H, s, "spread")
	check(sp.usable and sp.reason == "", "GROWTH: spread usable (it has targets), no reason")
	for id in AB_POWERS:
		var c := _ab_card(H, s, id)
		check(not c.usable and c.reason == "choose growth first", "GROWTH: %s refused 'choose growth first' (got '%s')" % [id, c.reason])
	var d := s.digest()
	for id in AB_IDS:
		if _ab_known(H, id):
			H.card(s, id)
	check(s.digest() == d, "Hud.card leaves the state unchanged")


# 2. after Gather, POWERS: growth cards refused with the phase reason; tremor usable iff it has targets
func _ab_cards_powers(H: Variant) -> void:
	var g: Game = Game.new()
	g.start(7)
	g.state.powers.assign(["tremor", "overgrow"])  # D2b: granted (Moss starts with Overgrow and Thicket)
	g.snapshot = g.state.clone()
	check(g.act({"type": "growth", "option": "gather"}), "fixture: gather")
	var s := g.state
	for id in AB_GROWTH:
		var c := _ab_card(H, s, id)
		check(not c.usable and c.reason == "growth is already chosen this turn", "POWERS: %s refused with the phase reason (got '%s')" % [id, c.reason])
	for id in ["tremor", "overgrow"]:
		var c := _ab_card(H, s, id)
		check(c.usable == _ab_has_targets(s, {"type": "power", "id": id}), "POWERS: %s usable iff it has targets" % id)
		if not c.usable:
			check(c.reason != "", "POWERS: %s without targets gives a reason" % id)
	for id in ["mist", "flood"]:
		var c := _ab_card(H, s, id)
		check(not c.usable and "not awakened" in c.reason, "POWERS: %s refused as not awakened (got '%s')" % [id, c.reason])
	# a town in range of a root: tremor usable; an idle town: mist owned but without targets
	var x: Variant = null
	var keys: Array = s.map.terrain.keys()
	keys.sort()
	for c in keys:
		if s.map.terrain[c] == T.MEADOW and not s.roots.has(c) and s.roots.keys().any(func(r): return Hex.distance(r, c) <= Rules.RANGE):
			x = c
			break
	check(x != null, "fixture: a meadow in range of a root (seed 7)")
	if x == null:
		return
	var t: Dictionary = Rules.new_town(s, x)
	s.powers.append("mist")
	var tr := _ab_card(H, s, "tremor")
	check(tr.usable and tr.reason == "", "a town in range: tremor usable (reason '%s')" % tr.reason)
	t.intent = {"kind": Rules.IDLE, "target": null}
	var mi := _ab_card(H, s, "mist")
	check(not mi.usable and mi.reason != "", "mist owned, energy enough, no acting town: unusable with a reason")
	t.intent = {"kind": Rules.FARM, "target": x}
	check(_ab_card(H, s, "mist").usable, "mist on a town about to act: usable")
	# reuse raises the cost shown
	s.used.append("tremor")
	var re := _ab_card(H, s, "tremor")
	check(re.cost == Rules.POWERS["tremor"].cost + Rules.REUSE_COST, "tremor used once: cost %d (got %s)" % [Rules.POWERS["tremor"].cost + Rules.REUSE_COST, re.cost])
	# not enough energy
	s.energy = 0
	for id in ["tremor", "overgrow", "mist"]:
		var c := _ab_card(H, s, id)
		check(not c.usable and c.reason == "not enough energy", "energy 0: %s refused 'not enough energy' (got '%s')" % [id, c.reason])
	check("not awakened" in _ab_card(H, s, "flood").reason, "energy 0: flood still 'not awakened' (checked before energy)")


# 3. awaken with every power owned; spread with no reachable hex
func _ab_cards_refusals(H: Variant) -> void:
	var g: Game = Game.new()
	g.start(7)
	var s := g.state
	s.powers.assign(Rules.POWERS.keys())
	var aw := _ab_card(H, s, "awaken")
	check(not aw.usable and aw.reason == "no powers left to awaken", "every power owned: awaken refused (got '%s')" % aw.reason)
	s.roots.clear()
	var sp := _ab_card(H, s, "spread")
	check(not sp.usable and sp.reason != "", "no roots, no spread targets: spread unusable with a reason")
	check(_ab_card(H, s, "gather").usable, "gather is still usable")


# 4. OVER: nothing usable; every card says the game is over
func _ab_cards_over(H: Variant) -> void:
	var g: Game = Game.new()
	g.start(7)
	g.state.phase = GameState.Phase.OVER
	g.state.powers.assign(AB_POWERS)
	g.state.energy = 20
	for id in AB_IDS:
		var c := _ab_card(H, g.state, id)
		check(not c.usable and c.reason == "the game is over", "OVER: %s refused 'the game is over' (got '%s')" % [id, c.reason])


# 5. rules text numbers come from the Rules consts; awaken names each power on offer
func _ab_cards_text(H: Variant) -> void:
	var g: Game = Game.new()
	g.start(7)
	var s := g.state
	check(str(Rules.GATHER_ENERGY) in H.card(s, "gather").text, "gather text has GATHER_ENERGY")
	var aw: Dictionary = H.card(s, "awaken")
	check(str(Rules.AWAKEN_ENERGY) in aw.text, "awaken text has AWAKEN_ENERGY")
	var o := _offer(s)
	check(o.size() == 3, "fixture: a fresh game offers three powers (got %s)" % [o])
	for p in o:
		check(p.capitalize() in aw.text, "awaken text names the offered %s (got '%s')" % [p.capitalize(), aw.text])
	var e := s.clone()
	e.powers.clear()
	var o3 := _offer(e)
	check(o3.size() == 3, "fixture: nothing owned, three on offer (got %s)" % [o3])
	var t3: String = H.card(e, "awaken").text
	for p in o3:
		check(p.capitalize() in t3, "awaken text names each of three offered: %s (got '%s')" % [p.capitalize(), t3])
	s.powers.assign(Rules.POWERS.keys().filter(func(p): return p != "flood"))  # D2b: every power but Flood owned
	check(_offer(s) == ["flood"], "fixture: every power but Flood owned (Mist too), Flood alone on offer (got %s)" % [_offer(s)])
	var fl: String = H.card(s, "awaken").text
	check("Flood" in fl and not "Mist" in fl, "awaken text follows the offer: Flood, not Mist (got '%s')" % fl)
	var sp: Dictionary = H.card(s, "spread")
	check(str(Rules.SPREAD_REACH) in sp.text + sp.type, "spread text or type has SPREAD_REACH")
	for id in AB_POWERS:
		if not _ab_known(H, id):
			continue
		var reach: Variant = Rules.POWERS[id].get("reach")
		if reach == Rules.RANGE:
			check(str(Rules.RANGE) in H.card(s, id).type, "%s type has RANGE" % id)
		check(reach is int and str(reach) in H.card(s, id).type, "%s type has its reach %s (got '%s')" % [id, reach, H.card(s, id).type])
	check(str(Rules.TREMOR_DAMAGE) in H.card(s, "tremor").text, "tremor text has TREMOR_DAMAGE")
	check(str(Rules.OVERGROW_DAMAGE) in H.card(s, "overgrow").text, "overgrow text has OVERGROW_DAMAGE")
	check(str(Rules.FLOOD_DAMAGE) in H.card(s, "flood").text, "flood text has FLOOD_DAMAGE")


## Every card button's disabled state is the card model's.
func _ab_synced(H: Variant, hud: Variant, s: GameState, label: String) -> void:
	for id in H.IDS:  # (the IDS == AB_IDS check is separate; this keeps a missing card from stopping the run)
		var b: Button = hud.cards[id]
		check(b.disabled == not H.card(s, id).usable, "%s: card %s disabled = not usable" % [label, id])


# 6. the view: cards with art, End turn / Undo enablement, signals
func _ab_view(H: Variant) -> void:
	var hud: Variant = H.new()
	check(hud is CanvasLayer, "Hud is a CanvasLayer")
	var cards: Variant = hud.get("cards")
	check(cards is Dictionary and cards.size() == AB_IDS.size(), "Hud.cards has %d cards (got %s)" % [AB_IDS.size(), cards.size() if cards is Dictionary else cards])
	if not cards is Dictionary:
		hud.free()
		return
	for id in AB_IDS:
		var b: Variant = cards.get(id)
		check(b is Button, "card %s is a Button" % id)
		if not b is Button:
			continue
		var art := (b as Button).get_node_or_null("Art") as TextureRect
		check(art != null, "card %s has a TextureRect child 'Art'" % id)
	check(hud.get("end_button") is Button and hud.get("undo_button") is Button, "Hud has end_button and undo_button")
	for sig in ["played", "end_turn", "undo"]:
		check(hud.has_signal(sig), "Hud has signal %s" % sig)
	if not (hud.get("end_button") is Button and hud.get("undo_button") is Button and hud.has_signal("played") \
			and hud.has_signal("end_turn") and hud.has_signal("undo")):
		hud.free()
		return
	var g: Game = Game.new()
	g.start(7)
	hud.show_game(g)
	for id in AB_IDS:  # D3: the art is the game's spirit's
		var art: TextureRect = (cards[id] as Button).get_node_or_null("Art") if cards.get(id) is Button else null
		if art != null:
			var want := "res://assets/cards/%s/%s.png" % [g.state.spirit, id]
			check(art.texture != null and art.texture == load(want), "card %s art is %s" % [id, want])
	check(hud.end_button.disabled, "GROWTH: End turn disabled")
	check(hud.undo_button.disabled, "empty log: Undo disabled")
	check(not hud.cards["gather"].disabled, "GROWTH: Gather enabled")
	_ab_synced(H, hud, g.state, "GROWTH")
	check(g.act({"type": "growth", "option": "gather"}), "fixture: gather")
	hud.show_game(g)
	check(not hud.end_button.disabled, "POWERS: End turn enabled")
	check(not hud.undo_button.disabled, "a play in the log: Undo enabled")
	for id in AB_GROWTH:
		check(hud.cards[id].disabled, "POWERS: %s disabled" % id)
	_ab_synced(H, hud, g.state, "POWERS")
	check(g.undo(), "fixture: undo")
	hud.show_game(g)
	check(hud.undo_button.disabled and hud.end_button.disabled, "after undo: Undo and End turn disabled again")
	g.act({"type": "growth", "option": "gather"})
	check(g.end_turn(), "fixture: end turn")
	hud.show_game(g)
	check(hud.end_button.disabled and hud.undo_button.disabled, "next turn: End turn and Undo disabled")
	g.state.phase = GameState.Phase.OVER
	hud.show_game(g)
	check(hud.end_button.disabled, "OVER: End turn disabled")
	_ab_synced(H, hud, g.state, "OVER")
	# signals
	var played := []
	var ends := [0]
	var undos := [0]
	hud.played.connect(func(id): played.append(id))
	hud.end_turn.connect(func(): ends[0] += 1)
	hud.undo.connect(func(): undos[0] += 1)
	for id in H.IDS:
		hud.cards[id].pressed.emit()
	check(played == AB_IDS, "pressing each card emits played(id) (got %s)" % [played])
	hud.end_button.pressed.emit()
	check(ends[0] == 1 and undos[0] == 0, "pressing End turn emits end_turn once")
	hud.undo_button.pressed.emit()
	check(undos[0] == 1 and ends[0] == 1, "pressing Undo emits undo once")
	hud.free()


# --- Action bar review: click handling, keys, hover/arm visuals, status lines, rings ---

const MarkerView = preload("res://scripts/marker_view.gd")


func _test_action_bar_review(board) -> void:
	var H = load(HUD_PATH)
	var g := Game.new()
	g.start(7)
	var s: GameState = g.state
	# click: instant cards play, the rest arm / toggle, refused cards keep the armed card
	var r: Dictionary = H.click(s, "", "gather")
	check(r.play == {"type": "growth", "option": "gather"} and r.armed == "" and r.refusal == "", "click gather plays it (%s)" % [r])
	r = H.click(s, "", "spread")
	check(r.play == null and r.armed == "spread" and r.refusal == "", "click spread arms it")
	r = H.click(s, "spread", "spread")
	check(r.play == null and r.armed == "", "click the armed card again disarms it")
	r = H.click(s, "spread", "tremor")
	check(r.play == null and r.armed == "spread" and r.refusal == "choose growth first", "a refused click keeps the armed card (%s)" % [r])
	r = H.click(s, "spread", "awaken")
	check(r.play == null and r.armed == "awaken" and r.refusal == "", "D1b: click awaken with spread armed arms awaken (its picker) instead (%s)" % [r])
	r = H.click(s, "", "awaken")
	check(r.play == null and r.armed == "awaken" and r.refusal == "", "D1b: click awaken arms it: the picker opens, nothing played (%s)" % [r])
	r = H.click(s, "awaken", "awaken")
	check(r.play == null and r.armed == "", "D1b: click awaken again closes its picker (%s)" % [r])
	r = H.click(s, "awaken", "gather")
	check(r.play == {"type": "growth", "option": "gather"} and r.armed == "" and r.refusal == "", "D1b: click gather with the picker open plays gather and disarms (%s)" % [r])
	var instant: Variant = (H as Script).get_script_constant_map().get("INSTANT")
	check(instant == ["gather"], "D1b: Hud.INSTANT is [\"gather\"] (got %s)" % [instant])
	var every := s.clone()
	every.powers.assign(Rules.POWERS.keys())
	r = H.click(every, "", "awaken")
	check(r.play == null and r.armed == "" and r.refusal == "no powers left to awaken", "D1b: every power owned: click awaken is refused (%s)" % [r])
	# number keys: the hand on show (D1b: for_key(s, k))
	if _d1b_has(H, "for_key", 2):
		var keys := {KEY_1: "gather", KEY_2: "awaken", KEY_3: "spread", KEY_4: ""}
		for k in keys:
			check(H.for_key(s, k) == keys[k], "D1b: growth phase: key %s is '%s' (got '%s')" % [OS.get_keycode_string(k), keys[k], H.for_key(s, k)])
		var pw := s.clone()
		pw.powers.assign(["tremor", "overgrow"])  # D2b: granted (Moss starts with Overgrow and Thicket)
		Rules.apply(pw, {"type": "growth", "option": "gather"})
		check(pw.phase == GameState.Phase.POWERS and pw.powers == ["tremor", "overgrow"], "fixture: after gather, powers phase with tremor and overgrow")
		keys = {KEY_1: "tremor", KEY_2: "overgrow", KEY_3: ""}
		for k in keys:
			check(H.for_key(pw, k) == keys[k], "D1b: powers phase (tremor, overgrow owned): key %s is '%s' (got '%s')" % [OS.get_keycode_string(k), keys[k], H.for_key(pw, k)])
		var ten := s.clone()
		ten.phase = GameState.Phase.POWERS
		ten.powers.assign(range(10).map(func(i): return "p%d" % i))
		check(H.for_key(ten, KEY_9) == "p8", "D1b: ten owned: key 9 is the ninth (got '%s')" % H.for_key(ten, KEY_9))
		check(H.for_key(ten, KEY_0) == "" and H.for_key(ten, KEY_A) == "", "D1b: keys 0 and A are no card")

	var hud = H.new()
	hud.show_game(g)
	var tremor: Button = hud.cards["tremor"]
	var gather: Button = hud.cards["gather"]
	check(gather.modulate == Color.WHITE and tremor.modulate != Color.WHITE, "unusable cards are greyed, usable ones aren't")
	check(tremor.position.y == gather.position.y, "no card lifted at rest")
	hud.hover("tremor")
	check(tremor.position.y < gather.position.y, "the hovered card lifts")
	check(hud._zoom.visible, "hovering shows the enlarged card")
	var art := hud._zoom.get_node_or_null("Art") as TextureRect
	check(art != null and art.texture == load("res://assets/cards/%s/tremor.png" % g.state.spirit), "the enlarged card shows the hovered card's art")
	check(hud._zoom_note.text.begins_with("Can't play") and "choose growth first" in hud._zoom_note.text, "the enlarged card says why it can't be played (%s)" % hud._zoom_note.text)
	hud.hover("gather")
	check(hud._zoom_note.text == "Click to play", "a usable instant card says click to play")
	check(hud._zoom_note.grow_vertical == Control.GROW_DIRECTION_BEGIN, "a wrapped hover note grows away from the card")
	hud.hover("")
	check(not hud._zoom.visible and tremor.position.y == gather.position.y, "leaving the hand hides the enlarged card and drops the lift")
	hud.set_armed("spread")
	check(hud._banner.visible and "Spread" in hud._banner.text, "arming shows the banner")
	check(hud.cards["spread"].position.y < gather.position.y, "the armed card stays lifted")
	hud.set_armed("")
	check(not hud._banner.visible and hud.cards["spread"].position.y == gather.position.y, "disarming hides the banner and drops the card")
	# status lines
	g.refusal = "zz refused zz"
	hud.show_game(g)
	check("zz refused zz" in hud._status.text, "the status panel shows a refusal")
	check(not s.landings.is_empty() and "Settlers land" in hud._status.text, "the status panel warns of landings")
	check("GAME OVER" not in hud._status.text, "no game-over line mid-game")
	s.phase = GameState.Phase.OVER
	g.refusal = ""
	hud.show_game(g)
	check("GAME OVER" in hud._status.text, "the status panel shows game over")
	hud.free()

	# rings: one per target hex, on top of the other markers
	var m = MarkerView.new()
	var hexes: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1)]
	m.show_targets(hexes, board.terrain)
	check(m.get_child_count() == 3, "show_targets adds a ring per hex (got %d)" % m.get_child_count())
	m.free()


# --- Settler playback: the HUD during a step-by-step End turn, its settings, animated refresh ---

const SP_SPEEDS := ["Speed: 1×", "Speed: 2×", "Speed: Instant"]


func _test_settler_playback(board) -> void:
	var H: Variant = _ab_hud()
	if H != null:
		_sp_hud_resolving(H)
		_sp_hud_settings(H)
	await _sp_animate(board)


## Game.begin_end_turn / next_step / resolving / step all exist (by name: this file compiles before they do).
func _sp_game_ok() -> bool:
	var g := Game.new()
	g.start(7)
	var ok: bool = g.has_method("begin_end_turn") and g.has_method("next_step") and g.get("resolving") is bool and g.get("step") is int
	check(ok, "Game has begin_end_turn, next_step, resolving and step")
	return ok


# 1. mid-resolution: every card and both buttons disabled, the banner names the step; afterwards as before
func _sp_hud_resolving(H: Variant) -> void:
	var titles: Variant = (H as Script).get_script_constant_map().get("STEP_TITLES")
	check(titles == ["Towns act", "Fields wear out", "Scars spread", "Towns recover", "Ships land", "The island decides", "New plans"],
		"Hud.STEP_TITLES (got %s)" % [titles])
	if not titles is Array or titles.size() != 7 or not _sp_game_ok():
		return
	var g := Game.new()
	g.start(7)
	check(g.act({"type": "growth", "option": "gather"}), "fixture: gather")
	var hud: Variant = H.new()
	hud.set_armed("")
	check(g.call("begin_end_turn"), "fixture: begin_end_turn")
	var seen := []
	for _i in 10:
		var r: Dictionary = g.call("next_step")
		if r.is_empty() or not g.get("resolving"):
			break
		var st: int = g.get("step")
		seen.append(st)
		hud.show_game(g)
		for id in H.IDS:
			check(hud.cards[id].disabled, "step %d: card %s disabled" % [st, id])
		check(hud.end_button.disabled and hud.undo_button.disabled, "step %d: End turn and Undo disabled" % st)
		check(hud._banner.visible, "step %d: the banner shows" % st)
		check("Settlers' turn" in hud._banner.text, "step %d: the banner says Settlers' turn (got '%s')" % [st, hud._banner.text])
		check(titles[st - 1] in hud._banner.text, "step %d: the banner names '%s' (got '%s')" % [st, titles[st - 1], hud._banner.text])
	check(seen == [1, 2, 3, 4, 5, 6], "fixture: the HUD was shown at steps 1-6 while resolving (got %s)" % [seen])
	check(not g.get("resolving"), "fixture: the turn finished")
	hud.show_game(g)
	_ab_synced(H, hud, g.state, "after the settlers' turn")
	check(hud.end_button.disabled and hud.undo_button.disabled, "after the settlers' turn: GROWTH, empty log: End turn and Undo disabled")
	check(not hud._banner.visible, "after the settlers' turn: the banner is hidden")
	check(g.act({"type": "growth", "option": "gather"}), "fixture: gather on the next turn")
	hud.show_game(g)
	check(not hud.end_button.disabled and not hud.undo_button.disabled, "the next turn's play: End turn and Undo enabled again")
	_ab_synced(H, hud, g.state, "the next turn's play")
	hud.free()


# 2. settings: the speed button cycles 1×, 2×, Instant; reduced motion; show_settings doesn't emit
func _sp_hud_settings(H: Variant) -> void:
	var hud: Variant = H.new()
	check(hud.get("speed_button") is Button, "Hud.speed_button is a Button")
	check(hud.get("motion_check") is CheckButton, "Hud.motion_check is a CheckButton")
	check(hud.has_signal("settings_changed"), "Hud has signal settings_changed")
	check(hud.has_method("show_settings"), "Hud.show_settings exists")
	if not (hud.get("speed_button") is Button and hud.get("motion_check") is CheckButton and hud.has_signal("settings_changed") \
			and hud.has_method("show_settings")):
		hud.free()
		return
	var sb: Button = hud.speed_button
	var mc: CheckButton = hud.motion_check
	check(sb.text == SP_SPEEDS[0], "speed starts at '%s' (got '%s')" % [SP_SPEEDS[0], sb.text])
	check(not mc.button_pressed, "reduced motion starts off")
	check("Reduced motion" in mc.text, "motion_check reads 'Reduced motion' (got '%s')" % mc.text)
	var got := []
	hud.settings_changed.connect(func(speed, reduced): got.append([speed, reduced]))
	for want in [1, 2, 0]:
		got.clear()
		sb.pressed.emit()
		check(sb.text == SP_SPEEDS[want], "press: '%s' (got '%s')" % [SP_SPEEDS[want], sb.text])
		check(got == [[want, false]], "press: settings_changed(%d, false) once (got %s)" % [want, got])
	got.clear()
	mc.button_pressed = true
	check(got == [[0, true]], "reduced motion on: settings_changed(0, true) once (got %s)" % [got])
	got.clear()
	mc.button_pressed = false
	check(got == [[0, false]], "reduced motion off: settings_changed(0, false) once (got %s)" % [got])
	got.clear()
	hud.show_settings(2, true)
	check(sb.text == SP_SPEEDS[2], "show_settings(2, true): '%s' (got '%s')" % [SP_SPEEDS[2], sb.text])
	check(mc.button_pressed, "show_settings(2, true): reduced motion on")
	check(got.is_empty(), "show_settings doesn't emit settings_changed (got %s)" % [got])
	sb.pressed.emit()
	check(sb.text == SP_SPEEDS[0] and got == [[0, true]], "a press after show_settings(2, true) cycles from Instant: settings_changed(0, true) (got '%s', %s)" % [sb.text, got])
	got.clear()
	hud.show_settings(0, false)
	check(sb.text == SP_SPEEDS[0] and not mc.button_pressed and got.is_empty(), "show_settings(0, false): 1×, motion off, no emit")
	hud.free()


## Runs every live tween to its end (this script is the SceneTree).
func _sp_finish_tweens() -> void:
	for tw in get_processed_tweens():
		tw.custom_step(10.0)


func _sp_small(n: Node3D) -> bool:
	return n.scale.x < 0.1 and n.scale.y < 0.1 and n.scale.z < 0.1


# 3. improvement_view.refresh(c, animate): new buildings grow from nothing, old ones leave on a tween
func _sp_animate(board) -> void:
	var iv = board.improvement_view
	var ok: bool = board.get_method_argument_count("refresh") == 2 and iv.get_method_argument_count("refresh") == 2
	check(ok, "BoardView.refresh and ImprovementView.refresh take (c, animate)")
	if not ok:
		return
	var m := MapData.generate(7, 9, false)
	board.build(m)
	await process_frame  # the tree (root included) is only live once the main loop runs
	root.add_child(board)  # tweens only run inside the tree
	check(board.is_inside_tree(), "fixture: the board is inside the tree")
	var keys: Array = m.terrain.keys()
	keys.sort()
	var hexes := keys.filter(func(h): return m.terrain[h] == T.MEADOW and not m.improvements.has(h))
	var c: Vector2i = hexes[0]
	var village := func(state: int): m.set_improvement(c, MapData.Improvement.new(MapData.Kind.VILLAGE, state))

	# instant (no animate): as before
	village.call(MapData.State.COMPLETE)
	board.refresh(c)
	var n0: Node3D = iv.nodes.get(c)
	check(n0 != null and n0.scale.is_equal_approx(Vector3.ONE), "refresh(c): the new node is at scale 1 at once")
	m.clear_improvement(c, MapData.Surface.NATURAL)
	board.refresh(c)
	check(not iv.nodes.has(c), "refresh(c) after removal: no node for c")
	check(not is_instance_valid(n0), "refresh(c) after removal: the old node is freed at once")

	# animated add: grows from < 0.1 to 1
	village.call(MapData.State.COMPLETE)
	board.refresh(c, true)
	var n1: Node3D = iv.nodes.get(c)
	check(n1 != null, "refresh(c, true): a node for the new improvement")
	if n1 == null:
		root.remove_child(board)
		return
	check(_sp_small(n1), "refresh(c, true): the new node starts small (scale %s)" % n1.scale)
	_sp_finish_tweens()
	check(n1.scale.is_equal_approx(Vector3.ONE), "refresh(c, true): the new node reaches scale 1 (scale %s)" % n1.scale)

	# animated replace: the new node grows, the old one stays a child until its tween ends
	village.call(MapData.State.RUINED)
	board.refresh(c, true)
	var n2: Node3D = iv.nodes.get(c)
	check(n2 != null and n2 != n1, "replace: a new node for c")
	check(is_instance_valid(n1) and n1.get_parent() == iv, "replace: the old node is still a child")
	check(not n1 in iv.nodes.values(), "replace: the old node is no longer in nodes")
	if n2 != null:
		check(_sp_small(n2), "replace: the new node starts small (scale %s)" % n2.scale)
	_sp_finish_tweens()
	await process_frame
	check(not is_instance_valid(n1), "replace: the old node is freed once its tween ends")
	if n2 != null:
		check(is_instance_valid(n2) and n2.scale.is_equal_approx(Vector3.ONE), "replace: the new node reaches scale 1")

	# animated removal
	m.clear_improvement(c, MapData.Surface.NATURAL)
	board.refresh(c, true)
	check(not iv.nodes.has(c), "remove: c is no longer in nodes")
	check(n2 != null and is_instance_valid(n2) and n2.get_parent() == iv, "remove: the old node is still a child right after")
	_sp_finish_tweens()
	await process_frame
	check(n2 == null or not is_instance_valid(n2), "remove: the old node is freed once its tween ends")
	root.remove_child(board)


# --- Settler playback review: pivots and final transforms, the HUD mid-turn, markers' intents flag ---

func _test_settler_playback_review(board) -> void:
	var H = load(HUD_PATH)
	var g: Game = null
	var usable := ""  # a card that is playable mid-turn, so greying it is visible
	for sd in 40:  # the first game where, after Gather on turn 3, a power is playable
		g = Game.new()
		g.start(sd)
		for i in 2:
			g.act({"type": "growth", "option": "gather"})
			g.end_turn()
		g.act({"type": "growth", "option": "gather"})
		var ids: Array = H.IDS.filter(func(id): return H.card(g.state, id).usable)
		if not ids.is_empty():
			usable = ids[0]
			break
	check(usable != "", "review fixture: a game with a playable card on turn 3")
	check(g.begin_end_turn() and not g.next_step().is_empty() and g.resolving, "review fixture: mid-turn")
	var hud = H.new()
	hud.show_game(g)
	check(g._preview == null, "mid-turn show_game computes no preview")
	check(not "next turn" in hud._status.text, "mid-turn: no '+N next turn' (got %s)" % hud._status.text)
	for id in H.IDS:
		check(hud.cards[id].modulate != Color.WHITE, "mid-turn: card %s greyed" % id)
	hud.hover("tremor")
	check("settlers are still moving" in hud._zoom_note.text, "mid-turn hover says the settlers are moving (%s)" % hud._zoom_note.text)
	hud.free()

	# markers: intents false hides the towns' next actions only
	var mk := MarkerView.new()
	var live := g.state.towns.filter(func(t): return t.alive and t.intent.target != null).size()
	check(live > 0, "review fixture: a town with a target")
	mk.show_state(g.state, null, board.terrain, true)
	var with_intents := mk.get_child_count()
	mk.show_state(g.state, null, board.terrain, false)
	check(with_intents - mk.get_child_count() == 2 * live, "intents false drops a label and a line per town (%d vs %d, %d towns)" % [with_intents, mk.get_child_count(), live])
	mk.free()

	# grow / shrink about the hex: buildings start and end on their hex, and the node ends at identity
	var m := MapData.generate(7, 9, false)
	board.build(m)
	root.add_child(board)
	var iv = board.improvement_view
	var keys: Array = m.terrain.keys()
	keys.sort()
	var far := keys.filter(func(h): return m.terrain[h] == T.MEADOW and not m.improvements.has(h) and Hex.distance(h, Vector2i.ZERO) >= 4)
	check(not far.is_empty(), "review fixture: a meadow 4+ hexes from the centre")
	if far.is_empty():
		root.remove_child(board)
		return
	var c: Vector2i = far[0]
	m.set_improvement(c, MapData.Improvement.new(MapData.Kind.VILLAGE, MapData.State.COMPLETE))
	board.refresh(c, true)
	var n: Node3D = iv.nodes[c]
	check(_sp_near(n, c), "grow: the buildings start on their hex")
	_sp_finish_tweens()
	check(n.transform.is_equal_approx(Transform3D.IDENTITY), "grow: the node ends at identity (%s)" % n.transform)
	m.clear_improvement(c, MapData.Surface.NATURAL)
	board.refresh(c, true)
	for tw in get_processed_tweens():
		tw.custom_step(Improvements.GROW_SECONDS * 0.99)
	check(is_instance_valid(n) and _sp_near(n, c), "shrink: the buildings end on their hex")
	_sp_finish_tweens()
	await process_frame
	root.remove_child(board)


## Every child of n is within one hex of c's centre (in the ground plane).
func _sp_near(n: Node3D, c: Vector2i) -> bool:
	var at := Hex.to_world(c)
	for ch in n.get_children():
		var p: Vector3 = ch.global_position
		if Vector2(p.x - at.x, p.z - at.z).length() > Hex.SIZE:
			return false
	return n.get_child_count() > 0


# --- Card effects: EffectsView.play / shake, ImprovementView.jolt, Scatter sprouts, Hud.fly ---

const CE_PATH := "res://scripts/effects_view.gd"
const CE_KINDS := ["motes", "ring", "tremor", "sprout", "mist", "flood", "text", "thicket", "undertow", "rockslide",
	"wisp", "dread", "regrow", "windseed", "quake", "squall", "wellspring"]  # D4: + 4; D5: + 3


func _test_card_effects(board) -> void:
	var m := MapData.generate(7, 9)  # demo: villages, farms (empty scatter plans) and forests
	board.build(m)
	root.add_child(board)
	await process_frame
	var fx: Variant = _ce_view()
	if fx != null:
		await _ce_play(board, fx)
		await _ce_shake(board, fx)
		fx.queue_free()
	await _ce_jolt(board)
	await _ce_scatter(board, m)
	await _ce_hud()
	_sp_finish_tweens()
	await process_frame
	root.remove_child(board)


## Lets every tween end, then the queue_frees run.
func _ce_settle() -> void:
	_sp_finish_tweens()
	await process_frame
	await process_frame


## An EffectsView in the tree, or null (one FAIL per missing member).
func _ce_view() -> Variant:
	var E: Variant = load(CE_PATH) if ResourceLoader.exists(CE_PATH) else null
	check(E != null, "scripts/effects_view.gd exists")
	if E == null:
		return null
	var fx: Variant = E.new()
	check(fx is Node3D, "EffectsView is a Node3D")
	var ok: bool = fx is Node3D
	for f in ["play", "shake"]:
		check(fx.has_method(f), "EffectsView.%s exists" % f)
		ok = ok and fx.has_method(f)
	var has_cam: bool = fx.get_property_list().any(func(p): return p.name == "cam")
	check(has_cam, "EffectsView.cam exists")
	if not ok or not has_cam:
		fx.free()
		return null
	root.add_child(fx)
	return fx


func _ce_entry(kind: String, c: Vector2i) -> Dictionary:
	var e := {"kind": kind, "hex": c, "hexes": [], "text": "", "color": Color(0.8, 1.0, 0.6)}
	match kind:
		"motes":
			e.hex = null
			e.hexes = [c, c + Vector2i(1, 0)]
		"flood", "rockslide":
			var hs: Array = [c] + Hex.neighbors(c)
			hs.sort()
			e.hexes = hs
		"undertow":
			e.text = "shaken"
		"text":
			e.text = "−2"
		"wisp":  # D4: from the old target to the new one
			e.hexes = [c + Vector2i(-1, 0), c]
			e.text = "follows"
		"dread":
			e.hexes = [c]
			e.text = "flees"
		"regrow":
			var hs: Array = [c] + Hex.neighbors(c)
			hs.sort()
			e.hexes = hs
		"windseed":
			e.hexes = [c]
		"quake":  # D5: the hit towns' homes
			e.hexes = [c + Vector2i(1, 0), c + Vector2i(-1, 0)]
		"squall":  # D5: from the old landing hex to the new one
			e.hexes = [c + Vector2i(-1, 0), c + Vector2i(1, 0)]
	return e


# 1. every kind adds a child; each frees itself once its tween ends
func _ce_play(board, fx: Variant) -> void:
	for kind in CE_KINDS:
		var n: int = fx.get_child_count()
		fx.play(_ce_entry(kind, Vector2i(0, 0)), board.terrain, false)
		check(fx.get_child_count() > n, "play %s: adds a child (%d -> %d)" % [kind, n, fx.get_child_count()])
		await _ce_settle()
		check(fx.get_child_count() == 0, "play %s: its children are freed after the tweens (%d left)" % [kind, fx.get_child_count()])


## Steps every tween in small slices; true if cam was ever off centre on the way.
func _ce_moved(cam: Camera3D) -> bool:
	var moved := false
	for i in 40:
		for tw in get_processed_tweens():
			tw.custom_step(0.01)
		moved = moved or cam.h_offset != 0.0 or cam.v_offset != 0.0
	return moved


# 2. tremor shakes the camera (and settles exactly at 0); reduced motion never touches it; shake() itself
func _ce_shake(board, fx: Variant) -> void:
	var cam := Camera3D.new()
	root.add_child(cam)
	fx.cam = cam
	fx.play(_ce_entry("tremor", Vector2i(0, 0)), board.terrain, false)
	check(_ce_moved(cam), "tremor: the camera offsets leave 0 partway")
	await _ce_settle()
	check(cam.h_offset == 0.0 and cam.v_offset == 0.0, "tremor: the camera offsets end at exactly 0 (%f, %f)" % [cam.h_offset, cam.v_offset])

	var n: int = fx.get_child_count()
	fx.play(_ce_entry("tremor", Vector2i(0, 0)), board.terrain, true)
	check(fx.get_child_count() > n, "reduced tremor: still adds a child")
	var still := true
	for i in 40:
		for tw in get_processed_tweens():
			tw.custom_step(0.01)
		still = still and cam.h_offset == 0.0 and cam.v_offset == 0.0
	await _ce_settle()
	check(still and cam.h_offset == 0.0 and cam.v_offset == 0.0, "reduced tremor: the camera offsets stay 0 throughout")

	fx.shake(cam)
	check(_ce_moved(cam), "shake: the camera offsets leave 0 partway")
	await _ce_settle()
	check(cam.h_offset == 0.0 and cam.v_offset == 0.0, "shake: the camera offsets end at exactly 0 (%f, %f)" % [cam.h_offset, cam.v_offset])
	fx.cam = null
	cam.queue_free()


# 3. jolt: the hex's buildings hop up and land back exactly; a hex without buildings is a no-op
func _ce_jolt(board) -> void:
	var iv = board.improvement_view
	check(iv.has_method("jolt"), "ImprovementView.jolt exists")
	if not iv.has_method("jolt"):
		return
	var keys: Array = iv.nodes.keys()
	keys.sort()
	check(not keys.is_empty(), "jolt fixture: an improvement node")
	if keys.is_empty():
		return
	var n: Node3D = iv.nodes[keys[0]]
	var start := n.transform
	iv.jolt(keys[0])
	var top := start.origin.y
	for i in 40:
		for tw in get_processed_tweens():
			tw.custom_step(0.01)
		top = maxf(top, n.position.y)
	check(top > start.origin.y, "jolt: the node rises partway (top %f, start %f)" % [top, start.origin.y])
	await _ce_settle()
	check(is_instance_valid(n) and n.transform == start, "jolt: the node ends exactly where it started (%s)" % n.transform)
	var kids: int = iv.get_child_count()
	var tweens := get_processed_tweens().size()
	iv.jolt(Vector2i(9999, 9999))
	check(iv.get_child_count() == kids and get_processed_tweens().size() == tweens, "jolt on a hex without buildings does nothing")


## The largest axis scale of a basis.
func _ce_scale(b: Basis) -> float:
	var v := b.get_scale()
	return maxf(absf(v.x), maxf(absf(v.y), absf(v.z)))


# 4. scatter: refresh(c, true) grows a hex's props from stand-ins, then rebuilds its chunk once
func _ce_scatter(board, m: MapData) -> void:
	var sc = board.scatter
	var two: bool = sc.get_method_argument_count("refresh") == 2
	check(two, "Scatter.refresh takes (c, animate)")
	var has_sprouts: bool = sc.get("sprouts") is Dictionary
	check(has_sprouts, "Scatter.sprouts exists (a Dictionary)")
	if not two or not has_sprouts:
		return
	var tm = board.terrain
	var keys: Array = m.terrain.keys()
	keys.sort()
	var forest := keys.filter(func(h): return m.terrain[h] == T.FOREST and not Scatter.plan(m, tm, h).is_empty())
	var bare := keys.filter(func(h): return m.terrain[h] != T.OCEAN and Scatter.plan(m, tm, h).is_empty())
	check(not forest.is_empty() and not bare.is_empty(), "scatter fixture: a forest hex with props and a land hex without")
	if forest.is_empty() or bare.is_empty():
		return
	var f: Vector2i = forest[0]
	var k := Scatter.chunk_of(f)
	var plan := Scatter.plan(m, tm, f)

	# animate, props: stand-ins start tiny, no rebuild until the tweens end, then exactly one
	var n0: int = sc.rebuilds[k]
	sc.refresh(f, true)
	var holder: Variant = sc.sprouts.get(f)
	check(holder is Node3D and holder.get_parent() == sc, "refresh(c, true): sprouts[c] is a Node3D child of the scatter")
	check(sc.rebuilds[k] == n0, "refresh(c, true): the chunk is not rebuilt yet (%d -> %d)" % [n0, sc.rebuilds[k]])
	if holder is Node3D:
		check(holder.get_child_count() == plan.size(), "refresh(c, true): one stand-in per prop (%d, plan %d)" % [holder.get_child_count(), plan.size()])
		var tiny := true
		for i in mini(holder.get_child_count(), plan.size()):
			var ch: Node = holder.get_child(i)
			if not ch is MultiMeshInstance3D:
				tiny = false
				continue
			var mmi := ch as MultiMeshInstance3D
			# instance transforms read back as identity under --headless, so the node's scale is what shows
			var s := _ce_scale(mmi.global_transform.basis)
			if mmi.multimesh != null and mmi.multimesh.instance_count > 0:
				s *= _ce_scale(mmi.multimesh.get_instance_transform(0).basis)
			tiny = tiny and s < 0.1 * _ce_scale(plan[i].xform.basis)
		check(tiny, "refresh(c, true): every stand-in is a MultiMeshInstance3D starting below 10% of its prop's scale")
	await _ce_settle()
	check(holder == null or not is_instance_valid(holder), "after the tweens: the sprout holder is freed")
	check(not sc.sprouts.has(f), "after the tweens: sprouts no longer has c")
	check(sc.rebuilds[k] == n0 + 1, "after the tweens: the chunk was rebuilt exactly once (%d -> %d)" % [n0, sc.rebuilds[k]])

	# animate, empty plan: rebuilt at once, no sprout, nothing more later
	var b: Vector2i = bare[0]
	var kb := Scatter.chunk_of(b)
	var nb: int = sc.rebuilds[kb]
	sc.refresh(b, true)
	check(sc.rebuilds[kb] == nb + 1 and not sc.sprouts.has(b), "refresh(c, true) with no props: rebuilt at once, no sprout")
	await _ce_settle()
	check(sc.rebuilds[kb] == nb + 1, "refresh(c, true) with no props: no further rebuild (%d -> %d)" % [nb, sc.rebuilds[kb]])

	# an instant refresh cancels a pending sprout: one rebuild in all
	sc.refresh(f, true)
	var pending: Variant = sc.sprouts.get(f)
	var n1: int = sc.rebuilds[k]
	sc.refresh(f)
	check(sc.rebuilds[k] == n1 + 1, "refresh(c) over a sprout: rebuilt at once")
	check(not sc.sprouts.has(f), "refresh(c) over a sprout: the sprout entry is erased")
	await _ce_settle()
	check(pending == null or not is_instance_valid(pending), "refresh(c) over a sprout: its holder is freed")
	check(sc.rebuilds[k] == n1 + 1, "refresh(c) over a sprout: no extra rebuild when its tweens end (%d -> %d)" % [n1, sc.rebuilds[k]])

	# BoardView.refresh passes animate on to the scatter
	board.refresh(f, true)
	check(sc.sprouts.has(f), "BoardView.refresh(c, true) sprouts the scatter too")
	await _ce_settle()
	check(not sc.sprouts.has(f), "BoardView.refresh(c, true): the sprout finishes")


# 5. HUD: fly a copy of a card face (freed after its tween); energy_point lies in the status panel
func _ce_hud() -> void:
	var H: Variant = _ab_hud()
	if H == null:
		return
	var secs: Variant = (H as Script).get_script_constant_map().get("FLY_SECONDS")
	check(secs is float and is_equal_approx(secs, 0.55), "Hud.FLY_SECONDS is 0.55 (got %s)" % [secs])
	var hud: Variant = H.new()
	var ok := true
	for f in ["fly", "energy_point"]:
		check(hud.has_method(f), "Hud.%s exists" % f)
		ok = ok and hud.has_method(f)
	if not ok:
		hud.free()
		return
	var g := Game.new()
	g.start(7)
	hud.show_game(g)  # the status panel has text, so a size
	root.add_child(hud)
	await process_frame
	var c: Variant = hud.fly("tremor", Vector2(400, 300))
	check(c is Control and is_instance_valid(c) and hud.is_ancestor_of(c), "fly returns a Control inside the HUD")
	if c is Control:
		var art := (c as Control).find_child("Art", true, false) as TextureRect
		check(art != null and art.texture == load("res://assets/cards/%s/tremor.png" % g.state.spirit), "fly: the copy shows the card's art")
	await _ce_settle()
	check(not is_instance_valid(c), "fly: the copy is freed once its tween ends")
	var p: Vector2 = hud.energy_point()
	var r: Rect2 = hud._status.get_global_rect()
	check(r.size.x > 0.0 and r.has_point(p), "energy_point %s lies inside the status panel %s" % [p, r])
	hud.queue_free()


# --- Card effects review: the chunk skips sprouting hexes, build() drops sprouts, the flying card
# ignores the mouse, effects live their time, and main: what lands, undo / End turn / new game ---

const HudR = preload("res://scripts/hud.gd")


func _ce_instances(sc, k: Vector2i) -> int:
	var n := 0
	for mmi in sc._chunk_nodes[k].get_children():
		n += mmi.multimesh.instance_count
	return n


func _test_card_effects_review(board) -> void:
	var m := MapData.generate(7, 9)
	board.build(m)
	root.add_child(board)
	await process_frame
	var sc = board.scatter
	var tm = board.terrain
	var keys: Array = m.terrain.keys()
	keys.sort()
	var f: Vector2i = keys.filter(func(h): return m.terrain[h] == T.FOREST and not Scatter.plan(m, tm, h).is_empty())[0]
	var k := Scatter.chunk_of(f)
	var others: Array = sc._chunk_hexes[k].filter(func(h): return h != f)
	var all := 0
	for h in sc._chunk_hexes[k]:
		all += Scatter.plan(m, tm, h).size()
	var mine := Scatter.plan(m, tm, f).size()
	sc.refresh(f, true)
	sc.refresh(others[0])
	check(_ce_instances(sc, k) == all - mine, "a chunk rebuilt while c sprouts leaves c's plants out (%d, want %d)" % [_ce_instances(sc, k), all - mine])
	await _ce_settle()
	check(_ce_instances(sc, k) == all, "after the sprout the chunk has c's plants again (%d, want %d)" % [_ce_instances(sc, k), all])
	sc.refresh(f, true)
	var h: Node = sc.sprouts[f]
	board.build(m)
	check(sc.sprouts.is_empty() and not is_instance_valid(h), "build() frees pending sprouts")
	root.remove_child(board)

	# the flying card never takes the mouse; an effect lives its time
	var hud = load(HUD_PATH).new()
	var g := Game.new()
	g.start(7)
	hud.show_game(g)
	root.add_child(hud)
	await process_frame
	var c: Control = hud.fly("tremor", Vector2(400, 300))
	var ignore := c.mouse_filter == Control.MOUSE_FILTER_IGNORE
	for n in c.find_children("*", "Control", true, false):  # hidden ones (the text's scrollbar) get no input
		ignore = ignore and (n.mouse_filter == Control.MOUSE_FILTER_IGNORE or not n.visible)
	check(ignore, "the flying card and all its visible parts ignore the mouse")
	hud.queue_free()
	var fx = load(CE_PATH).new()
	root.add_child(fx)
	fx.play(_ce_entry("motes", Vector2i(0, 0)), board.terrain, false)
	for tw in get_processed_tweens():
		tw.custom_step(0.3)
	await process_frame
	check(fx.get_child_count() > 0, "a burst is still there 0.3 s in")
	fx.queue_free()
	await _ce_settle()
	await _ce_main()


## main.tscn headless: a Game state where Overgrow hits a farm next to another farm, or null.
func _ce_overgrow_fixture() -> Array:
	for sd in 60:
		var g := Game.new()
		g.start(sd)
		for i in 4:
			g.act(_auto_growth(g.state, i))
			g.end_turn()
		if g.state.phase == GameState.Phase.OVER or not g.act({"type": "growth", "option": "gather"}):
			continue
		for t in Rules.targets(g.state, {"type": "power", "id": "overgrow"}):
			var probe := Game.new()
			probe.start(sd)
			for i in 4:
				probe.act(_auto_growth(probe.state, i))
				probe.end_turn()
			probe.act({"type": "growth", "option": "gather"})
			probe.act({"type": "power", "id": "overgrow", "target": t})
			if probe.changed.any(func(c): return not c in probe.moved and probe.state.map.improvements.has(c)):
				return [sd, t]
	return []


func _ce_turns(main, sd: int) -> void:
	main._start_game(sd)
	for i in 4:
		main.game.act(_auto_growth(main.game.state, i))
		main._end_turn_now()
	main._play({"type": "growth", "option": "gather"})
	main._flush_landings()


func _ce_main() -> void:
	var fixture := _ce_overgrow_fixture()
	check(not fixture.is_empty(), "main fixture: Overgrow on a farm with a farm nearby")
	if fixture.is_empty():
		return
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._speed = 0
	main._reduced = false
	var iv = main.board.improvement_view
	var t: Vector2i = fixture[1]
	var og := {"type": "power", "id": "overgrow", "target": t}

	# the card lands: only the hexes it really changed grow / shrink
	_ce_turns(main, fixture[0])
	main._play(og)
	var changed: Array = main._landings[0].changed if not main._landings.is_empty() else []
	check(not main._landings.is_empty(), "a played card is in flight")
	for tw in get_processed_tweens():
		tw.custom_step(HudR.FLY_SECONDS + 0.01)
	var still := true
	for c in changed:
		if not c in main.game.moved and iv.nodes.has(c):
			still = still and iv.nodes[c].transform.is_equal_approx(Transform3D.IDENTITY)
	check(still, "landing: farms the play didn't change don't shrink and regrow")
	check(main.effects.get_child_count() > 0, "landing: the effects play")
	await _ce_settle()

	# undo before the card lands: no effects, nothing sprouting, the board as before the play
	_ce_turns(main, fixture[0])
	main._play(og)
	check(not main._landings.is_empty(), "undo fixture: the card is in flight")
	main._undo()
	for tw in get_processed_tweens():
		tw.custom_step(HudR.FLY_SECONDS + 0.01)
	check(main.effects.get_child_count() == 0 and main.board.scatter.sprouts.is_empty(), "undo in flight: the undone play shows nothing")
	check(main._landings.is_empty(), "undo in flight: no card left in flight")
	await _ce_settle()

	# Instant speed: no flight, effects at once; a new game clears them
	main._speed = HudR.SPEEDS.size() - 1
	main._play(og)
	check(main._landings.is_empty() and main.effects.get_child_count() > 0, "Instant: the play lands at once")
	main._start_game(fixture[0])
	check(main.effects.get_child_count() == 0, "a new game clears running effects")
	main._speed = 0

	# End turn with a card in flight: it lands at once, without effects
	_ce_turns(main, fixture[0])
	main._play(og)
	main._end_turn()
	check(main._landings.is_empty() and main.effects.get_child_count() == 0, "End turn in flight: the card lands at once, no effects")
	main._skip_playback()
	await _ce_settle()

	# a Tremor that breaks a town: its ruin grows in place, no jolt left behind
	var broke := false
	for sd in 40:
		main._start_game(sd)
		for i in 3:
			main.game.act(_auto_growth(main.game.state, i))
			main._end_turn_now()
		if main.game.state.phase == GameState.Phase.OVER or not main.game.act({"type": "growth", "option": "gather"}):
			continue
		main.game.grant("tremor")  # D5: with 14 powers Tremor is rarely Awakened in 3 turns; the debug grant (no save here)
		var ts := Rules.targets(main.game.state, {"type": "power", "id": "tremor"})
		if ts.is_empty():
			continue
		var home: Vector2i = ts[0]
		for town in main.game.state.towns:
			if town.home == home:
				town.resolve = Rules.TREMOR_DAMAGE
		main._play({"type": "power", "id": "tremor", "target": home})
		await _ce_settle()  # the card lands; its landing starts the grow tweens
		await _ce_settle()
		check(not iv.nodes.has(home) or iv.nodes[home].transform.is_equal_approx(Transform3D.IDENTITY), "tremor that breaks a town: the ruin ends in place (%s)" % (iv.nodes[home].transform if iv.nodes.has(home) else "none"))
		broke = true
		break
	check(broke, "main fixture: a Tremor target")
	Engine.time_scale = 1.0
	main.queue_free()
	await process_frame


# --- Playtest mode in main: P starts a playtest on the current seed, N a normal game ---

func _pt_status(main) -> String:
	return main.hud._status.get_parsed_text()


## The digest of a fresh playtest on seed, or 0 when Game has no start_playtest yet.
func _pt_digest(sd: int) -> int:
	var g := Game.new()
	if not g.has_method("start_playtest"):
		return 0
	g.call("start_playtest", sd)
	return g.state.digest()


# --- D1a: main's Awaken card keeps the power picked (D1b: through the picker) ---

func _test_awaken_main() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._reduced = false
	main._speed = HudR.SPEEDS.size() - 1  # Instant: the play lands at once
	for sd in [7, 3]:
		main._start_game(sd)
		var o := _offer(main.game.state)
		check(o.size() == 3, "awaken main fixture: seed %d offers three powers (got %s)" % [sd, o])
		if o.is_empty():
			continue
		var want: String = o[0]
		var had: Array = main.game.state.powers.duplicate()
		main._card("awaken")
		check(main.hud.has_signal("picked"), "awaken main: Hud has signal picked (seed %d)" % sd)
		if main.hud.has_signal("picked") and main.game.log.is_empty():
			main.hud.emit_signal("picked", want)
		await process_frame
		check(main.game.state.powers == had + [want], "picking offer[0] %s in Awaken's picker adds it (seed %d, powers %s, refusal '%s')" % [want, sd, main.game.state.powers, main.game.refusal])
		check(main.game.log.size() == 1 and main.game.log[0].get("pick") == want, "the played Awaken carries its pick %s (seed %d, log %s)" % [want, sd, main.game.log])
		var texts: Array = main.effects.get_children().filter(func(n): return n is Label3D and n.get_meta("part", "") == "text").map(func(n): return n.text)
		check("%s awakens" % want.capitalize() in texts, "the Awaken effect says '%s awakens' (seed %d, texts %s)" % [want.capitalize(), sd, texts])
		check(main.game.undo() and main.game.state.powers == had, "undo takes the awakened power back (seed %d)" % sd)
		check(_offer(main.game.state) == o, "after undo the offer is the same (seed %d)" % sd)
		await _ce_settle()
	main._speed = 0
	main.queue_free()
	await process_frame


func _test_playtest_main() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._speed = HudR.SPEEDS.size() - 1  # Instant: no cards in flight
	var sd: int = main._seed
	var want := _pt_digest(sd)
	check(want != 0, "playtest main: Game.start_playtest exists")
	check(main.game == null, "playtest main: starts on the demo island")

	# a normal game's status starts with SEED, so the PLAYTEST check below means something
	main._key(KEY_N)
	await process_frame
	check(main.game != null and main.game.get("playtest") == false, "N starts a normal game (playtest false)")
	check(_pt_status(main).begins_with("SEED"), "normal game: status starts with SEED (got %s)" % _pt_status(main).left(20))

	# P from the demo island
	main._generate(sd)
	main._key(KEY_P)
	await process_frame
	check(main.game != null and main.game.get("playtest") == true, "P on the demo island starts a playtest")
	check(main.game != null and main.game.state.digest() == want, "P on the demo island: the playtest of the current seed")
	check(main.game != null and _pt_status(main).begins_with("PLAYTEST"), "playtest: status starts with PLAYTEST (got %s)" % (_pt_status(main).left(20) if main.game != null else "no game"))
	if main.game != null:  # the camera goes to the town every power can reach
		var f: Vector2i = main.game.playtest_focus
		var at := Hex.to_world(f)
		check(main.game.state.towns.any(func(t): return t.alive and t.home == f), "playtest focus is a live town's home (%s)" % f)
		check(main.rig._target_pos.distance_to(Vector3(at.x, 0, at.z).limit_length(main.rig.bounds)) < 0.01, "playtest: the camera heads for that town (%s, town at %s)" % [main.rig._target_pos, at])

	# P from a running playtest: a fresh one
	if main.game != null:
		main.game.act({"type": "growth", "option": "gather"})
	main._key(KEY_P)
	await process_frame
	check(main.game != null and main.game.get("playtest") == true and main.game.state.digest() == want, "P in a playtest starts a fresh playtest")

	# N from a playtest: a normal game
	main._key(KEY_N)
	await process_frame
	check(main.game != null and main.game.get("playtest") == false, "N after a playtest starts a normal game")
	check(_pt_status(main).begins_with("SEED"), "N after a playtest: status starts with SEED again (got %s)" % _pt_status(main).left(20))

	# P from a running normal game
	main._key(KEY_P)
	await process_frame
	check(main.game != null and main.game.get("playtest") == true and main.game.state.digest() == want, "P in a normal game starts a playtest of the current seed")
	check(_pt_status(main).begins_with("PLAYTEST"), "P in a normal game: status starts with PLAYTEST (got %s)" % _pt_status(main).left(20))

	# P while the settlers' turn plays: it finishes, then a fresh playtest
	main._speed = 0
	main._key(KEY_N)
	main.game.act({"type": "growth", "option": "gather"})
	main._end_turn()
	check(main.game.resolving, "P-in-playback fixture: the settlers' turn is playing")
	var old = main.game
	main._key(KEY_P)
	await process_frame
	check(main.game != old and main.game.get("playtest") == true and not main.game.resolving, "P during the settlers' turn: finishes it, then a playtest")
	main.queue_free()
	await process_frame


# --- Sound: cues for effects, settler steps and results; buses, tense music, levels; HUD and main ---

const SND_PATH := "res://scripts/sound.gd"
const SND_SETTINGS := "user://settings.cfg"  # main.SETTINGS
const SND_EFFECT := {"motes": "chime", "ring": "root", "tremor": "rumble", "sprout": "leaves", "mist": "wind", "flood": "water",
	"thicket": "thicket", "undertow": "undertow", "rockslide": "rockslide",  # D2b: each new kind has its own cue
	"wisp": "wisp", "dread": "dread", "regrow": "regrow", "windseed": "windseed",  # D4: and each of these
	"quake": "quake", "squall": "squall", "wellspring": "wellspring"}  # D5: and these


func _test_sound() -> void:
	await _snd_hud()
	var S: Variant = load(SND_PATH) if ResourceLoader.exists(SND_PATH) else null
	check(S != null, "scripts/sound.gd exists")
	if S != null:
		_snd_data(S)
		_snd_for_effect(S)
		_snd_for_step(S)
		await _snd_node(S)
	await _snd_main()


func _snd_near(a: float, b: float, eps := 0.1) -> bool:
	return absf(a - b) <= eps


func _snd_cues(S: Variant) -> Dictionary:
	var v: Variant = (S as Script).get_script_constant_map().get("CUES")
	return v if v is Dictionary else {}


# buses, CUES / MUSIC load as AudioStreams
func _snd_data(S: Variant) -> void:
	for b in ["Music", "Sfx"]:
		check(AudioServer.get_bus_index(b) != -1, "audio bus %s exists (default_bus_layout.tres)" % b)
	var consts: Dictionary = (S as Script).get_script_constant_map()
	check(consts.get("CUES") is Dictionary and not consts.CUES.is_empty(), "Sound.CUES is a non-empty Dictionary")
	var music: Variant = consts.get("MUSIC")
	check(music is String and ResourceLoader.exists(music) and load(music) is AudioStream, "Sound.MUSIC loads as an AudioStream (%s)" % [music])
	for k in _snd_cues(S):
		var paths: Variant = _snd_cues(S)[k]
		check(paths is Array and not paths.is_empty(), "Sound.CUES.%s is a non-empty Array" % k)
		if paths is Array:
			for p in paths:
				check(p is String and p.begins_with("res://") and ResourceLoader.exists(p) and load(p) is AudioStream, "Sound.CUES.%s: %s loads as an AudioStream" % [k, p])


func _snd_for_effect(S: Variant) -> void:
	var cues := _snd_cues(S)
	for kind in SND_EFFECT:
		var got: String = S.for_effect(_ce_entry(kind, Vector2i(0, 0)))
		check(got == SND_EFFECT[kind], "for_effect %s -> %s (got '%s')" % [kind, SND_EFFECT[kind], got])
	var texts := {"−2": "thud", "−1": "thud", "Town 1 leaves!": "leave", "Town 0 leaves!": "leave", "Mist awakens": "awaken",
			"Flood awakens": "awaken", "+3 energy": "", "loses its way": "", "": "", "2": "", "-2": ""}
	for t in texts:
		var e := _ce_entry("text", Vector2i(0, 0))
		e.text = t
		var got: String = S.for_effect(e)
		check(got == texts[t], "for_effect text '%s' -> '%s' (got '%s')" % [t, texts[t], got])
	# real entries: a Gather plan is motes + "+N energy"
	var E: Variant = load(CE_PATH)
	var g := Game.new()
	g.start(7)
	var before := g.state.clone()
	var a := {"type": "growth", "option": "gather"}
	g.act(a)
	var got_plan: Array = []
	for e in E.plan(before, g.state, a):
		got_plan.append(S.for_effect(e))
	check(got_plan == ["chime", ""], "for_effect over a Gather plan: ['chime', ''] (got %s)" % [got_plan])
	for c in SND_EFFECT.values() + ["thud", "leave", "awaken", "win", "lose"]:
		check(cues.has(c), "Sound.CUES has cue '%s'" % c)
	check(S.for_result(GameState.Result.WIN) == "win", "for_result WIN -> win")
	check(S.for_result(GameState.Result.LOSE) == "lose", "for_result LOSE -> lose")
	check(S.for_result(GameState.Result.NONE) == "", "for_result NONE -> ''")


func _snd_for_step(S: Variant) -> void:
	var NONE := GameState.Result.NONE
	var cases := [  # [step, events, result, want]
		[1, [], NONE, []],
		[1, ["town 1 farms (2, 3)"], NONE, ["chop"]],
		[1, ["town 0 clears (4, -1)", "town 1 farms (2, 3)"], NONE, ["chop"]],
		[1, ["root torn at (2, 3)"], NONE, []],
		[2, ["overworked field scars at (1, 1)"], NONE, ["crack"]],
		[2, [], NONE, []],
		[3, ["scar spreads to (0, 2)"], NONE, ["crack"]],
		[3, [], NONE, []],
		[4, ["town 1 recovers: resolve 3"], NONE, []],
		[5, ["town 2 lands at (5, 0)"], NONE, ["waves"]],
		[5, ["landing at (5, 0) skipped: nowhere to land"], NONE, []],
		[5, [], NONE, []],
		[6, ["game over: the settlers give up"], GameState.Result.WIN, ["win"]],
		[6, ["game over: the island is lost"], GameState.Result.LOSE, ["lose"]],
		[6, ["town 0 leaves"], NONE, []],
		[6, [], NONE, []],
		[7, ["town 0 next: farm (1, 2)"], NONE, ["bell"]],
		[7, ["settlers will land at (5, 0)"], NONE, ["bell"]],
		[7, [], NONE, []],
	]
	var cues := _snd_cues(S)
	for c in cases:
		var got: Variant = S.for_step(c[0], c[1], c[2])
		check(got is Array and got == c[3], "for_step(%d, %s, %d) -> %s (got %s)" % [c[0], c[1], c[2], c[3], got])
		if got is Array:
			for n in got:
				check(cues.has(n), "for_step cue '%s' is in CUES" % n)


func _snd_bus_db(b: String) -> float:
	var i := AudioServer.get_bus_index(b)
	return AudioServer.get_bus_volume_db(i) if i != -1 else INF


func _snd_cutoff() -> float:
	var i := AudioServer.get_bus_index("Music")
	if i == -1 or AudioServer.get_bus_effect_count(i) == 0:
		return -1.0
	var f := AudioServer.get_bus_effect(i, 0) as AudioEffectLowPassFilter
	return f.cutoff_hz if f != null else -1.0


# a Sound node: cue, set_levels, set_tense
func _snd_node(S: Variant) -> void:
	var snd: Variant = S.new()
	check(snd is Node, "Sound is a Node")
	if not snd is Node:
		return
	var ok := true
	for f in ["cue", "set_tense", "set_levels"]:
		check(snd.has_method(f), "Sound.%s exists" % f)
		ok = ok and snd.has_method(f)
	check(snd.get("played") is Array, "Sound.played is an Array")
	check(snd.get("tense") is bool, "Sound.tense is a bool")
	if not ok or not snd.get("played") is Array:
		snd.free()
		return
	root.add_child(snd)
	await process_frame

	snd.played.clear()
	snd.cue("no_such_cue")
	check(snd.played.is_empty(), "cue with an unknown name plays nothing (played %s)" % [snd.played])
	snd.cue("chime")
	check(snd.played == ["chime"], "cue('chime') is logged in played (got %s)" % [snd.played])
	var players: Array = snd.find_children("*", "AudioStreamPlayer", true, false)
	check(players.any(func(p): return p.bus == "Sfx" and p.stream != null), "cue('chime'): an AudioStreamPlayer on bus Sfx has a stream")
	snd.cue("chime")
	snd.cue("water")
	check(snd.played == ["chime", "chime", "water"], "every played cue is logged (got %s)" % [snd.played])

	# levels: linear 0..1 onto the Music / Sfx buses; muted mutes Master
	snd.set_levels(0.5, 0.25, false)
	check(_snd_near(_snd_bus_db("Music"), linear_to_db(0.5)), "set_levels: Music bus %.2f dB (got %.2f)" % [linear_to_db(0.5), _snd_bus_db("Music")])
	check(_snd_near(_snd_bus_db("Sfx"), linear_to_db(0.25)), "set_levels: Sfx bus %.2f dB (got %.2f)" % [linear_to_db(0.25), _snd_bus_db("Sfx")])
	check(not AudioServer.is_bus_mute(0), "set_levels(muted false): Master not muted")
	snd.set_levels(0.5, 0.25, true)
	check(AudioServer.is_bus_mute(0), "set_levels(muted true): Master muted")
	snd.set_levels(0.5, 0.25, false)
	check(not AudioServer.is_bus_mute(0), "set_levels(muted false) after muting: Master unmuted")

	# tense: Music bus 6 dB down, low-pass 20000 -> 1200 Hz; and back
	snd.set_levels(1.0, 1.0, false)
	snd.set_tense(true)
	check(snd.tense, "set_tense(true): tense is true")
	for tw in get_processed_tweens():
		tw.custom_step(5.0)
	await process_frame
	check(_snd_near(_snd_bus_db("Music"), -6.0), "tense: Music bus at -6 dB (got %.2f)" % _snd_bus_db("Music"))
	check(_snd_near(_snd_cutoff(), 1200.0, 1.0), "tense: Music low-pass at 1200 Hz (got %.1f)" % _snd_cutoff())
	snd.set_tense(false)
	check(not snd.tense, "set_tense(false): tense is false")
	for tw in get_processed_tweens():
		tw.custom_step(5.0)
	await process_frame
	check(_snd_near(_snd_bus_db("Music"), 0.0), "not tense: Music bus back at 0 dB (got %.2f)" % _snd_bus_db("Music"))
	check(_snd_near(_snd_cutoff(), 20000.0, 1.0), "not tense: Music low-pass back at 20000 Hz (got %.1f)" % _snd_cutoff())
	snd.queue_free()
	await process_frame


# HUD: cue("hover") on a card hover; levels_changed from the sliders; show_levels sets them silently
func _snd_hud() -> void:
	var hud: Variant = HudR.new()
	var g := Game.new()
	g.start(7)
	hud.show_game(g)
	root.add_child(hud)
	await process_frame
	check(hud.has_signal("cue"), "Hud has signal cue")
	if hud.has_signal("cue"):
		var cues := []
		hud.connect("cue", func(n): cues.append(n))
		hud.hover("gather")
		check(cues == ["hover"], "hover('gather') emits cue('hover') once (got %s)" % [cues])
		cues.clear()
		hud.hover("")
		check(cues.is_empty(), "hover('') emits no cue (got %s)" % [cues])
	var ms: Variant = hud.get("music_slider")
	var ss: Variant = hud.get("sound_slider")
	check(ms is HSlider and ss is HSlider, "Hud.music_slider and Hud.sound_slider are HSliders")
	check(hud.has_signal("levels_changed"), "Hud has signal levels_changed")
	check(hud.has_method("show_levels"), "Hud.show_levels exists")
	if ms is HSlider and ss is HSlider and hud.has_signal("levels_changed") and hud.has_method("show_levels"):
		var got := []
		hud.connect("levels_changed", func(m, s): got.append([m, s]))
		hud.show_levels(0.2, 0.7)
		check(_snd_near(ms.value, 0.2, 0.011) and _snd_near(ss.value, 0.7, 0.011), "show_levels(0.2, 0.7) sets the sliders (got %s, %s)" % [ms.value, ss.value])
		check(got.is_empty(), "show_levels doesn't emit levels_changed (got %s)" % [got])
		ms.value = 0.4
		check(got.size() == 1 and _snd_near(got[0][0], 0.4, 0.011) and _snd_near(got[0][1], 0.7, 0.011), "music slider to 0.4: levels_changed(0.4, 0.7) once (got %s)" % [got])
		got.clear()
		ss.value = 0.9
		check(got.size() == 1 and _snd_near(got[0][0], 0.4, 0.011) and _snd_near(got[0][1], 0.9, 0.011), "sound slider to 0.9: levels_changed(0.4, 0.9) once (got %s)" % [got])
	hud.queue_free()
	await process_frame


# main: a Sound node; Flood plays "water" once; tense during the settlers' turn; M mutes; levels persist
func _snd_main() -> void:
	var orig := ConfigFile.new()
	var had_file := orig.load(SND_SETTINGS) == OK
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var mi := AudioServer.get_bus_index("Music")
	var si := AudioServer.get_bus_index("Sfx")
	var music0: float = db_to_linear(AudioServer.get_bus_volume_db(mi)) if mi != -1 else 1.0
	var sfx0: float = db_to_linear(AudioServer.get_bus_volume_db(si)) if si != -1 else 1.0
	var snd: Variant = main.get("sound")
	check(snd is Node and snd.is_inside_tree(), "main.sound is a node in the tree")
	if not snd is Node or not snd.get("played") is Array:
		snd = null

	main._speed = HudR.SPEEDS.size() - 1  # Instant
	main._key(KEY_P)
	await process_frame
	main._play({"type": "growth", "option": "gather"})
	var ts := Rules.targets(main.game.state, {"type": "power", "id": "flood"})
	check(not ts.is_empty(), "sound main fixture: Flood has a target in the playtest")
	if snd != null and not ts.is_empty():
		snd.played.clear()
		main._play({"type": "power", "id": "flood", "target": ts[0]})
		await process_frame
		check(snd.played.count("water") == 1, "main: Flood plays 'water' once (played %s)" % [snd.played])

	# tense while the settlers' turn plays, relaxed after
	main._speed = 0
	main._end_turn()
	check(main.game.resolving, "sound main fixture: the settlers' turn is playing")
	if snd != null:
		check(snd.get("tense") == true, "main: music is tense during the settlers' turn")
	main._skip_playback()
	for i in 300:
		if not main.game.resolving:
			break
		await process_frame
	check(not main.game.resolving, "sound main fixture: the settlers' turn ends after a skip")
	if snd != null:
		check(snd.get("tense") == false, "main: music relaxes after the settlers' turn")

	# M toggles mute (Master bus); start unmuted whatever the user's settings file says
	main._muted = false
	AudioServer.set_bus_mute(0, false)
	main._key(KEY_M)
	check(main.get("_muted") == true and AudioServer.is_bus_mute(0), "M mutes (main._muted %s, Master mute %s)" % [main.get("_muted"), AudioServer.is_bus_mute(0)])
	main._key(KEY_M)
	check(main.get("_muted") == false and not AudioServer.is_bus_mute(0), "M again unmutes (main._muted %s, Master mute %s)" % [main.get("_muted"), AudioServer.is_bus_mute(0)])

	# levels persist in the settings file
	check(main.has_method("_levels"), "main._levels exists")
	if main.has_method("_levels"):
		main._levels(0.3, 0.6)
		var cf := ConfigFile.new()
		check(cf.load(main.SETTINGS) == OK, "main._levels saves %s" % SND_SETTINGS)
		check(_snd_near(float(cf.get_value("audio", "music", -1.0)), 0.3, 0.001), "settings: audio/music 0.3 (got %s)" % [cf.get_value("audio", "music", null)])
		check(_snd_near(float(cf.get_value("audio", "sfx", -1.0)), 0.6, 0.001), "settings: audio/sfx 0.6 (got %s)" % [cf.get_value("audio", "sfx", null)])
		check(cf.has_section_key("audio", "muted"), "settings: audio/muted is saved")
		var again = load("res://main.tscn").instantiate()  # a reload reads them back
		root.add_child(again)
		await process_frame
		for tw in get_processed_tweens():  # the first game's music ramps share the bus: finish them
			tw.custom_step(5.0)
		again.sound.set_levels(again._music, again._sfx, again._muted)
		check(_snd_near(again._music, 0.3, 0.001) and _snd_near(again._sfx, 0.6, 0.001) and again._muted == main._muted,
			"settings reload: levels %s / %s, muted %s" % [again._music, again._sfx, again._muted])
		check(_snd_near(AudioServer.get_bus_volume_db(mi), linear_to_db(0.3), 0.01), "settings reload: Music bus at the saved level (%s dB)" % AudioServer.get_bus_volume_db(mi))
		again.queue_free()
		await process_frame
		main._levels(music0, sfx0)
	if snd != null:
		await _snd_review(main, snd)

	# restore: mute off, the settings file as it was
	AudioServer.set_bus_mute(0, false)
	if had_file:
		orig.save(SND_SETTINGS)
	elif FileAccess.file_exists(SND_SETTINGS):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SND_SETTINGS))
	main.queue_free()
	await process_frame


## Review follow-ups: which cues fire when, and the tense level with a moving slider.
func _snd_review(main, snd) -> void:
	var settle := func():
		main._skip_playback()
		for i in 300:
			if not main.game.resolving:
				break
			await process_frame
	# a skipped settlers' turn: no step sounds, one closing bell
	main._key(KEY_N)
	main._speed = 0
	main.game.act({"type": "growth", "option": "gather"})
	main._end_turn()  # plays up to the first step with something to show (steps with nothing don't wait)
	snd.played.clear()
	main._skip_playback()
	await settle.call()
	check(snd.played == ["bell"], "skipped settlers' turn: after the skip no step sounds, one bell (played %s)" % [snd.played])
	# Instant End turn: just the bell
	main._speed = HudR.SPEEDS.size() - 1
	main.game.act({"type": "growth", "option": "gather"})
	snd.played.clear()
	main._end_turn()
	check(snd.played == ["bell"], "Instant End turn: only the bell (played %s)" % [snd.played])
	# M works while the settlers move; N during playback starts a game without the old turn's bell
	main._speed = 0
	main.game.act({"type": "growth", "option": "gather"})
	main._end_turn()
	main._key(KEY_M)
	check(main._muted and AudioServer.is_bus_mute(0) and main.game.resolving, "M during the settlers' turn mutes (and doesn't end the turn)")
	main._key(KEY_M)
	snd.played.clear()
	main._key(KEY_N)
	await process_frame
	check(not snd.played.has("bell"),
		"N during the settlers' turn: no bell for the abandoned turn (played %s)" % [snd.played])
	check(snd.tense == false, "N during the settlers' turn: the music relaxes")
	# pick, cancel, undo
	main._speed = HudR.SPEEDS.size() - 1
	main._key(KEY_P)
	await process_frame
	main._play({"type": "growth", "option": "gather"})
	snd.played.clear()
	main._card("tremor")
	main._disarm()
	main._undo()
	check(snd.played == ["pick", "cancel", "undo"], "pick, cancel, undo cues (played %s)" % [snd.played])
	# one cue per kind on landing; a game-ending play gets its result
	snd.played.clear()
	var hit := _ce_entry("text", Vector2i(0, 0))
	hit.text = "−2"
	var hit2 := hit.duplicate()
	hit2.hex = Vector2i(1, 0)
	main._land([], [], [hit, hit2, {"kind": "result", "result": GameState.Result.WIN}], {})
	check(snd.played == ["thud", "win"], "landing: one thud for two hits, then win (played %s)" % [snd.played])
	# two cues at once use two voices
	for c in snd.get_children():
		if c is AudioStreamPlayer and c.bus == &"Sfx":
			c.stop()
	snd.cue("chime")
	snd.cue("thud")
	var busy: int = snd.get_children().filter(func(c): return c is AudioStreamPlayer and c.bus == &"Sfx" and c.playing).size()
	check(busy == 2, "two cues play on two voices (%d busy)" % busy)
	# a level set while tense keeps the dip; level 0 never makes the bus NaN
	var mi := AudioServer.get_bus_index("Music")
	snd.set_tense(true)
	snd.set_levels(0.0, 1.0, false)
	for tw in get_processed_tweens():
		tw.custom_step(0.5)
	check(not is_nan(AudioServer.get_bus_volume_db(mi)), "Music at 0 mid-ramp: bus volume is a number (%s)" % AudioServer.get_bus_volume_db(mi))
	snd.set_levels(0.5, 1.0, false)
	for tw in get_processed_tweens():
		tw.custom_step(5.0)
	await process_frame
	check(_snd_near(AudioServer.get_bus_volume_db(mi), linear_to_db(0.5) - 6.0, 0.01), "a level set mid-ramp is kept, 6 dB under while tense (%s)" % AudioServer.get_bus_volume_db(mi))
	snd.set_tense(false)
	for tw in get_processed_tweens():
		tw.custom_step(5.0)
	await process_frame
	check(_snd_near(AudioServer.get_bus_volume_db(mi), linear_to_db(0.5), 0.01), "relaxed: back at the level (%s)" % AudioServer.get_bus_volume_db(mi))


# --- Menu: main and pause panels (menu.gd), the HUD's menu button; main's menus and autosave ---

const MENU_PATH := "res://scripts/menu.gd"
const MENU_SAVE := "user://test_save.json"  # main.save_path in these tests (never the user's real save)
const MENU_BUTTONS := {"new_button": "new_game", "load_button": "load_game", "playtest_button": "playtest",
	"quit_button": "quit", "resume_button": "resume", "menu_button": "to_menu", "quit_pause_button": "quit"}
const MENU_SIGNALS := ["new_game", "load_game", "playtest", "quit", "resume", "to_menu"]


func _test_menu() -> void:
	await _menu_hud()
	var M: Variant = load(MENU_PATH) if ResourceLoader.exists(MENU_PATH) else null
	check(M != null, "scripts/menu.gd exists")
	if M == null:
		return
	var menu: Variant = M.new()
	check(menu is CanvasLayer, "Menu is a CanvasLayer")
	if not menu is Node:
		return
	root.add_child(menu)
	await process_frame
	var ok := true
	for f in ["show_main", "show_pause", "hide_all", "main_visible", "pause_visible"]:
		if not menu.has_method(f):
			check(false, "Menu.%s exists" % f)
			ok = false
	for s in MENU_SIGNALS:
		if not menu.has_signal(s):
			check(false, "Menu has signal %s" % s)
			ok = false
	for b in MENU_BUTTONS:
		if not menu.get(b) is Button:
			check(false, "Menu.%s is a Button" % b)
			ok = false
	if ok:
		_menu_panels(menu)
		_menu_signals(menu)
	menu.queue_free()
	await process_frame


func _menu_panels(menu: Variant) -> void:
	menu.show_main(true)
	check(menu.main_visible(), "show_main(true): main panel visible")
	check(not menu.load_button.disabled, "show_main(true): Load enabled")
	menu.show_main(false)
	check(menu.main_visible(), "show_main(false): main panel visible")
	check(menu.load_button.disabled, "show_main(false): Load disabled (no save)")
	menu.hide_all()
	check(not menu.main_visible() and not menu.pause_visible(), "hide_all after show_main: nothing visible")
	menu.show_pause()
	check(menu.pause_visible(), "show_pause: pause panel visible")
	menu.hide_all()
	check(not menu.main_visible() and not menu.pause_visible(), "hide_all after show_pause: nothing visible")


# each button emits its signal, once, and nothing else
func _menu_signals(menu: Variant) -> void:
	var got := []
	for s in MENU_SIGNALS:
		menu.connect(s, func(): got.append(s))
	for b in MENU_BUTTONS:
		got.clear()
		menu.get(b).pressed.emit()
		check(got == [MENU_BUTTONS[b]], "pressing %s emits %s (got %s)" % [b, MENU_BUTTONS[b], got])


# the HUD's menu button emits menu
func _menu_hud() -> void:
	var hud: Variant = HudR.new()
	var g := Game.new()
	g.start(7)
	hud.show_game(g)
	root.add_child(hud)
	await process_frame
	var mb: Variant = hud.get("menu_button")
	check(mb is Button, "Hud.menu_button is a Button")
	check(hud.has_signal("menu"), "Hud has signal menu")
	if mb is Button and hud.has_signal("menu"):
		var n := [0]
		hud.connect("menu", func(): n[0] += 1)
		mb.pressed.emit()
		check(n[0] == 1, "pressing Hud.menu_button emits menu once (got %d)" % n[0])
	hud.queue_free()
	await process_frame


## Game.from_save(Game.decode(text)), or null when Game has no save functions yet.
func _menu_load_text(text: String) -> Variant:
	var S: Script = load("res://scripts/game.gd")
	var names := S.get_script_method_list().map(func(m): return m.name)
	if not "from_save" in names or not "decode" in names:
		return null
	return S.call("from_save", S.call("decode", text))


func _menu_main_click(main) -> void:
	main._hovered = Vector2i(0, 0)
	main._selected = null
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	main._unhandled_input(ev)
	check(main._selected == null, "a left click on the board while the main menu is open doesn't select (got %s)" % [main._selected])


## D2a: New game opens the spirit select panel; this presses Begin on it (menu.begin(spirit)).
## Reports a missing begin signal once.
func _sel_begin(main, spirit := "moss") -> void:
	var menu: Variant = main.get("menu")
	if menu is Node and menu.has_signal("begin"):
		menu.emit_signal("begin", spirit)
	elif not _begin_missing:
		_begin_missing = true
		check(false, "D2a: Menu has signal begin(spirit) (main's New game flow presses Begin)")


func _test_menu_main() -> void:
	var orig := ConfigFile.new()  # Begin can write settings.cfg: keep the user's
	var had_file := orig.load(SND_SETTINGS) == OK
	DirAccess.remove_absolute(MENU_SAVE)
	var main = load("res://main.tscn").instantiate()
	var has_path: bool = "save_path" in main
	check(has_path and main.get("save_path") == "", "main.save_path is '' under --headless (autosave off; got %s)" % [main.get("save_path")])
	main.set("save_path", MENU_SAVE)
	root.add_child(main)
	await process_frame
	await process_frame
	main._speed = HudR.SPEEDS.size() - 1  # Instant: no cards in flight
	var sd: int = main._seed
	check(main.game == null, "launch: no game yet")
	_menu_main_click(main)
	var menu: Variant = main.get("menu")
	check(menu is Node and menu.has_method("main_visible") and menu.has_method("pause_visible") and menu.has_signal("resume"),
		"main.menu is the Menu node")
	var ok: bool = has_path and menu is Node and menu.has_method("main_visible") and menu.has_method("pause_visible") and menu.has_signal("resume")
	for f in ["_new_game", "_to_menu", "_load_game", "_playtest"]:
		if not main.has_method(f):
			check(false, "main.%s exists" % f)
			ok = false
	if ok:
		await _menu_main_flow(main, menu, sd)
	if had_file:
		orig.save(SND_SETTINGS)
	elif FileAccess.file_exists(SND_SETTINGS):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SND_SETTINGS))
	main.queue_free()
	await process_frame
	DirAccess.remove_absolute(MENU_SAVE)


func _menu_main_flow(main, menu: Variant, sd: int) -> void:
	var gather := {"type": "growth", "option": "gather"}
	check(menu.main_visible(), "launch: the main menu is shown")

	# New game -> the spirit select panel; Begin -> a game on the current seed; a play autosaves it
	main._new_game()
	_sel_begin(main)
	await process_frame
	check(main.game != null and main.game.get("playtest") == false and main.game.state.seed == sd, "New game: a normal game on main._seed (%d)" % sd)
	check(not menu.main_visible() and not menu.pause_visible(), "New game: the menu is hidden")
	if main.game == null:
		return
	main._play(gather)
	var digest: int = main.game.state.digest()
	check(FileAccess.file_exists(MENU_SAVE), "a play autosaves to main.save_path")
	var saved: Variant = _menu_load_text(FileAccess.get_file_as_string(MENU_SAVE))
	check(saved != null and saved.state.digest() == digest, "the autosave loads as the game being played")

	# Menu -> main menu, Load enabled; Load -> the saved game
	main._to_menu()
	await process_frame
	check(menu.main_visible(), "to menu: the main menu is shown")
	check(main.game == null, "to menu: no game")
	check(menu.get("load_button") is Button and not menu.load_button.disabled, "to menu with a save: Load is enabled")
	main._load_game()
	await process_frame
	check(main.game != null and main.game.state.digest() == digest, "Load: the saved game")
	check(not menu.main_visible() and not menu.pause_visible(), "Load: the menu is hidden")
	if main.game == null:
		return

	# Esc with nothing armed pauses; resume hides it; the HUD's menu button pauses too
	check(main._armed == "" and not main.game.resolving, "pause fixture: nothing armed, not resolving")
	main._key(KEY_ESCAPE)
	check(menu.pause_visible(), "Esc in a game with nothing armed: the pause menu")
	menu.resume.emit()
	check(not menu.pause_visible(), "resume hides the pause menu")
	var mb: Variant = main.hud.get("menu_button")
	if mb is Button:
		mb.pressed.emit()
		check(menu.pause_visible(), "the HUD's menu button opens the pause menu")
		menu.resume.emit()
		check(not menu.pause_visible(), "resume again hides the pause menu")

	# Playtest: never autosaved; Esc with a card armed cancels it and doesn't pause
	var text := FileAccess.get_file_as_string(MENU_SAVE)
	main._playtest()
	await process_frame
	check(main.game != null and main.game.get("playtest") == true, "Playtest: a playtest")
	check(not menu.main_visible() and not menu.pause_visible(), "Playtest: the menu is hidden")
	if main.game == null:
		return
	main._play(gather)
	main._card("tremor")
	check(main._armed == "tremor", "armed fixture: Tremor armed after Gather in a playtest")
	main._key(KEY_ESCAPE)
	check(main._armed == "", "Esc with a card armed cancels it")
	check(not menu.pause_visible(), "Esc with a card armed doesn't pause")
	check(FileAccess.get_file_as_string(MENU_SAVE) == text, "a playtest leaves the save unchanged")

	# game over deletes the save
	main._new_game()
	_sel_begin(main)
	await process_frame
	main._play(gather)
	check(FileAccess.file_exists(MENU_SAVE), "game-over fixture: a save exists")
	for i in Rules.LAST_TURN + 2:
		if main.game.state.phase == GameState.Phase.OVER:
			break
		main.game.act(gather)
		main._end_turn_now()
	check(main.game.state.phase == GameState.Phase.OVER, "game-over fixture: the game ended (turn %d)" % main.game.state.turn)
	main._after()
	check(not FileAccess.file_exists(MENU_SAVE), "game over deletes the save")
	main._to_menu()
	check(menu.get("load_button") is Button and menu.load_button.disabled, "to menu with no save: Load is disabled")


## Review fixes: starting a game doesn't overwrite the save before a move; F9 stops autosave;
## the Menu button is ignored while the settlers move; the pause menu blocks board clicks;
## a save that won't load is set aside, not deleted.
func _test_menu_review() -> void:
	var orig := ConfigFile.new()  # Begin can write settings.cfg: keep the user's
	var had_file := orig.load(SND_SETTINGS) == OK
	DirAccess.remove_absolute(MENU_SAVE)
	var bad := MENU_SAVE.get_basename() + ".bad.json"
	DirAccess.remove_absolute(bad)
	var main = load("res://main.tscn").instantiate()
	main.save_path = MENU_SAVE
	root.add_child(main)
	await process_frame
	await process_frame
	main._speed = HudR.SPEEDS.size() - 1
	var gather := {"type": "growth", "option": "gather"}
	main._new_game()
	_sel_begin(main)
	main._play(gather)
	var text := FileAccess.get_file_as_string(MENU_SAVE)
	check(text != "", "review: a play saves")
	main._to_menu()
	main._new_game()
	_sel_begin(main)
	check(FileAccess.get_file_as_string(MENU_SAVE) == text, "review: New game leaves the save alone until its first move")
	main._key(KEY_R)  # a new game on a new island, still no move
	check(FileAccess.get_file_as_string(MENU_SAVE) == text, "review: R leaves the save alone until a move")
	main._key(KEY_F9)
	main._play(gather)
	check(FileAccess.get_file_as_string(MENU_SAVE) == text, "review: after F9 the game no longer autosaves")
	main._new_game()
	_sel_begin(main)
	main._play(gather)
	check(FileAccess.get_file_as_string(MENU_SAVE) != text, "review: a new game after F9 saves again")
	# the Menu button during the settlers' turn
	main._speed = 0
	main._end_turn()
	if main.game.resolving:
		main.hud.menu_button.pressed.emit()
		check(not main.menu.pause_visible(), "review: the Menu button is ignored while the settlers move")
		main._skip_playback()
	main._speed = HudR.SPEEDS.size() - 1
	# the pause menu blocks board clicks
	main.menu.show_pause()
	main._selected = null
	main._hovered = Vector2i(0, 0)
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	main._unhandled_input(ev)
	check(main._selected == null, "review: a click under the pause menu doesn't select")
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	main._unhandled_input(esc)
	check(not main.menu.pause_visible(), "review: Esc in the pause menu resumes")
	# a damaged save is set aside and the menu says so
	main._to_menu()
	var f := FileAccess.open(MENU_SAVE, FileAccess.WRITE)
	f.store_string("{not a save")
	f.close()
	main._load_game()
	check(main.game == null and main.menu.main_visible(), "review: a damaged save doesn't load")
	check(not FileAccess.file_exists(MENU_SAVE) and FileAccess.file_exists(bad), "review: a damaged save is set aside, not deleted")
	check(main.menu._main_note.visible, "review: the menu says the save couldn't be loaded")
	if had_file:
		orig.save(SND_SETTINGS)
	elif FileAccess.file_exists(SND_SETTINGS):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SND_SETTINGS))
	main.queue_free()
	await process_frame
	DirAccess.remove_absolute(MENU_SAVE)
	DirAccess.remove_absolute(bad)


# --- Card art: one frame per element, numbered cards, the art window, holo foil on the enlarged card ---

const CA_ELEMENTS := ["growth", "stone", "bloom", "mist", "water"]
const CA_ELEMENT := {"gather": "growth", "awaken": "growth", "spread": "growth", "tremor": "stone",
	"overgrow": "bloom", "mist": "mist", "flood": "water", "thicket": "bloom", "undertow": "water", "rockslide": "stone",
	"wisp": "mist", "dread": "mist", "regrow": "bloom", "windseed": "bloom",  # D4: + 4
	"quake": "stone", "squall": "water", "wellspring": "water"}  # D5: + 3


func _test_card_art() -> void:
	var hud_script: Script = HudR
	var consts: Dictionary = hud_script.get_script_constant_map()
	var ids: Array = consts.IDS
	# the element table (D1b: CARDS[id].element; ELEMENT and FLAVOR are gone)
	var cards: Variant = consts.get("CARDS")
	check(cards is Dictionary, "card art: Hud has const CARDS")
	if cards is Dictionary:
		var got := {}
		for id in cards:
			got[id] = cards[id].get("element") if cards[id] is Dictionary else null
		check(got == CA_ELEMENT, "card art: CARDS[id].element is the agreed table (got %s)" % [got])
		for id in ids:
			check(got.get(id) in CA_ELEMENTS, "card art: CARDS[%s].element is one of the five elements (got %s)" % [id, got.get(id)])
	check(consts.get("ELEMENT") == null, "card art: Hud.ELEMENT is gone (CARDS replaces it)")
	check(consts.get("FLAVOR") == null, "card art: Hud.FLAVOR is gone (CARDS replaces it)")
	var el: Dictionary = CA_ELEMENT  # the frames follow the agreed table
	# frames per element, the old frame gone, sizes
	for e in CA_ELEMENTS:
		var path := "res://assets/cards/frame_%s.png" % e
		check(ResourceLoader.exists(path), "card art: %s exists" % path)
		if ResourceLoader.exists(path):
			var sz: Vector2 = (load(path) as Texture2D).get_size()
			check(sz == Vector2(600, 840), "card art: %s is 600x840 (got %s)" % [path, sz])
	var old := "res://assets/cards/frame.png"
	check(not ResourceLoader.exists(old) and not FileAccess.file_exists(old), "card art: frame.png is gone")
	for id in ids:
		var path := "res://assets/cards/moss/%s.png" % id
		var sz: Vector2 = (load(path) as Texture2D).get_size() if ResourceLoader.exists(path) else Vector2.ZERO
		check(sz == Vector2(528, 416), "card art: %s is 528x416 (got %s)" % [path, sz])
	# the art window
	var art_rect: Variant = consts.get("ART")
	check(art_rect == Rect2(18, 56, 264, 208), "card art: ART is Rect2(18, 56, 264, 208) (got %s)" % [art_rect])
	# hand cards: element frame, art in the window, number, no holo
	var hud: Variant = HudR.new()
	var g := Game.new()
	g.start(7)
	hud.show_game(g)
	var no_frame := []
	var no_number := []
	for id in ids:
		var b: Button = hud.cards[id]
		var frame := b.get_node_or_null("Frame") as TextureRect
		if frame == null:
			no_frame.append(id)
		if frame != null and el.has(id):
			var want := "res://assets/cards/frame_%s.png" % el[id]
			check(ResourceLoader.exists(want) and frame.texture == load(want), "card art: card %s frame is %s" % [id, want])
		var art := b.get_node_or_null("Art") as TextureRect
		check(art != null, "card art: card %s has 'Art'" % id)
		if art != null:
			check(art.position == Rect2(art_rect).position and art.size == Rect2(art_rect).size,
				"card art: card %s art sits in ART (got %s %s)" % [id, art.position, art.size])
			check(art.material == null, "card art: hand card %s art has no material" % id)
		var num := b.get_node_or_null("Number") as Label
		if num == null:
			no_number.append(id)
		if num != null:
			var want_num := "%d / %d" % [ids.find(id) + 1, ids.size()]
			check(num.text == want_num, "card art: card %s number is '%s' (got '%s')" % [id, want_num, num.text])
	check(no_frame.is_empty(), "card art: hand cards have a TextureRect child 'Frame' (missing on %s)" % [no_frame])
	check(no_number.is_empty(), "card art: hand cards have a Label child 'Number' (missing on %s)" % [no_number])
	# the enlarged card follows the hovered card's art and frame
	hud.hover("tremor")
	var zart := hud._zoom.get_node_or_null("Art") as TextureRect
	var zframe := hud._zoom.get_node_or_null("Frame") as TextureRect
	check(zframe != null, "card art: the enlarged card has 'Frame'")
	check(zart != null and zart.texture == load("res://assets/cards/%s/tremor.png" % g.state.spirit), "card art: zoom shows %s/tremor.png" % g.state.spirit)
	if zframe != null:
		var p := "res://assets/cards/frame_stone.png"
		check(ResourceLoader.exists(p) and zframe.texture == load(p), "card art: zoom on tremor shows frame_stone.png")
	hud.hover("flood")
	check(zart != null and zart.texture == load("res://assets/cards/%s/flood.png" % g.state.spirit), "card art: zoom shows %s/flood.png after hovering flood" % g.state.spirit)
	if zframe != null:
		var p := "res://assets/cards/frame_water.png"
		check(ResourceLoader.exists(p) and zframe.texture == load(p), "card art: zoom on flood shows frame_water.png")
	# holo foil on the enlarged card, still under Reduced motion
	var mat: Variant = zart.material if zart != null else null
	check(mat is ShaderMaterial and mat.shader != null and mat.shader.resource_path == "res://shaders/holo.gdshader",
		"card art: the enlarged card's art uses shaders/holo.gdshader")
	if mat is ShaderMaterial:
		hud.show_settings(0, true)
		var sp: Variant = mat.get_shader_parameter("speed")
		check(sp is float and sp == 0.0, "card art: Reduced motion sets holo speed 0 (got %s)" % [sp])
		hud.show_settings(0, false)
		sp = mat.get_shader_parameter("speed")
		check(sp is float and sp > 0.0, "card art: motion on sets holo speed > 0 (got %s)" % [sp])
	hud.free()
	await process_frame


## Review fixes: toggling Reduced motion in a game stops the holo at once; frames keep mipmaps (drawn at
## 0.5 in the hand); every card's rules text fits its box; the flying copy wears its element's frame.
func _test_card_art_review() -> void:
	var hud = HudR.new()
	root.add_child(hud)
	var g = load("res://scripts/game.gd").new()
	g.start(5)
	hud.show_game(g)
	hud.show_settings(0, false)
	hud.hover("flood")
	await process_frame
	var mat: ShaderMaterial = hud._zoom.get_node("Art").material
	hud.motion_check.button_pressed = true
	check(mat.get_shader_parameter("speed") == 0.0, "card art review: ticking Reduced motion stills the holo")
	hud.motion_check.button_pressed = false
	check(mat.get_shader_parameter("speed") > 0.0, "card art review: unticking it starts the holo again")
	for e in ["growth", "stone", "bloom", "mist", "water"]:
		var t: Texture2D = load("res://assets/cards/frame_%s.png" % e)
		check(t.get_image().has_mipmaps(), "card art review: frame_%s has mipmaps" % e)
	for id in HudR.IDS:
		var text: RichTextLabel = hud.cards[id].get_node("Text")
		await process_frame
		check(text.get_content_height() <= text.size.y, "card art review: %s's rules text fits (%d > %d)" % [id, text.get_content_height(), text.size.y])
	var copy: Control = hud.fly("tremor", Vector2(400, 300))
	check(copy.get_node("Frame").texture == load("res://assets/cards/frame_stone.png"), "card art review: the flying copy wears its element's frame")
	var number := "4 / %d" % AB_IDS.size()  # D4: 4 / 14
	check(copy.get_node("Number").text == number, "card art review: the flying copy has its number %s (got '%s')" % [number, copy.get_node("Number").text])
	hud.queue_free()
	await process_frame


# --- Cast: the card's flight (lift, arc, impact), 2× in main, and the richer board effects ---

const CAST_ELEMENTS := ["growth", "stone", "bloom", "mist", "water"]


func _test_cast(board) -> void:
	await _cast_fly()
	await _cast_main()
	var m := MapData.generate(7, 9)
	board.build(m)
	root.add_child(board)
	await process_frame
	var fx: Variant = _ce_view()
	if fx != null:
		await _cast_effects(board, fx, m)
		fx.queue_free()
	await _ce_settle()
	root.remove_child(board)


## Steps every live tween by `seconds`, in slices of at most dt (tweens started on the way get stepped too).
func _cast_step(seconds: float, dt := 0.02) -> void:
	var left := seconds
	while left > 1e-6:
		var s := minf(dt, left)
		for tw in get_processed_tweens():
			tw.custom_step(s)
		left -= s


func _cast_rgb(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.02 and absf(a.g - b.g) < 0.02 and absf(a.b - b.b) < 0.02


## The flying copy's centre (it pivots at its centre, so scale and rotation don't move it).
func _cast_centre(c: Control) -> Vector2:
	return c.position + HudR.FACE / 2.0


## The copy of card id has a "Glow" and a "Trail" in colour col.
func _cast_colors(c: Control, id: String, col: Color) -> void:
	var gl := c.find_child("Glow", true, false)
	check(gl is CanvasItem, "cast fly %s: the copy has a Glow (CanvasItem)" % id)
	if gl is CanvasItem:
		check(_cast_rgb(gl.modulate, col), "cast fly %s: the Glow's modulate is GLOW's %s (got %s)" % [id, col, gl.modulate])
	var tr := c.find_child("Trail", true, false)
	check(tr is CPUParticles2D, "cast fly %s: the copy has a Trail (CPUParticles2D)" % id)
	if tr is CPUParticles2D:
		check(_cast_rgb(tr.color, col), "cast fly %s: the Trail's colour is GLOW's %s (got %s)" % [id, col, tr.color])


# 1. Hud.fly: lift (up and bigger), arc (tilted), landing at `to`, an Impact there; GLOW colours; `seconds`
func _cast_fly() -> void:
	var s: Script = HudR
	var glow: Variant = s.get_script_constant_map().get("GLOW")
	var has_glow: bool = glow is Dictionary and CAST_ELEMENTS.all(func(k): return glow.get(k) is Color)
	check(has_glow, "cast: Hud.GLOW maps growth, stone, bloom, mist and water to Colors (got %s)" % [glow])
	var hud = HudR.new()
	var g := Game.new()
	g.start(7)
	hud.show_game(g)
	root.add_child(hud)
	await process_frame
	var secs: float = HudR.FLY_SECONDS
	var to: Vector2 = hud.cards["tremor"].get_global_rect().get_center() + Vector2(-400, -350)  # up and to the left
	var c: Control = hud.fly("tremor", to)
	check(c.pivot_offset == HudR.FACE / 2.0, "cast fly: the copy pivots at its centre (pivot_offset %s)" % c.pivot_offset)
	if has_glow:
		_cast_colors(c, "tremor", glow[_d1b_element("tremor")])
	var c0 := _cast_centre(c)
	_cast_step(0.1)
	check(_cast_centre(c).y < c0.y and c.scale.x > HudR.HAND_SCALE,
		"cast lift: at 0.1 s the copy is above its start and bigger than HAND_SCALE (centre %s from %s, scale %s)" % [_cast_centre(c), c0, c.scale])
	_cast_step(secs * 0.6 - 0.1)
	check(is_instance_valid(c) and absf(c.rotation) > 0.01, "cast arc: at 0.6 × FLY_SECONDS the copy tilts (rotation %s)" % (c.rotation if is_instance_valid(c) else "freed"))
	_cast_step(secs * 0.4 + 0.01)
	var d: float = _cast_centre(c).distance_to(to) if is_instance_valid(c) else INF
	check(d < 10.0, "cast landing: at FLY_SECONDS the copy's centre is within 10 px of to (%.1f px)" % d)
	var impact: Node = hud.get_node_or_null("Impact")
	check(impact is Control, "cast impact: on landing the HUD has an Impact (Control)")
	if impact is Control:
		var at: Vector2 = (impact as Control).get_global_rect().get_center()
		check(at.distance_to(to) < 20.0, "cast impact: its centre %s is within 20 px of to %s" % [at, to])
	_sp_finish_tweens()
	await process_frame
	await process_frame
	if impact != null:
		check(not is_instance_valid(impact), "cast impact: freed after it settles")

	var f: Control = hud.fly("flood", to)
	if has_glow:
		_cast_colors(f, "flood", glow[_d1b_element("flood")])
	await _ce_settle()

	var q: Control = hud.fly("tremor", to, 0.2)
	_cast_step(0.21)
	d = _cast_centre(q).distance_to(to) if is_instance_valid(q) else INF
	check(d < 10.0, "cast fly(id, to, 0.2): at 0.21 s the copy's centre is within 10 px of to (%.1f px)" % d)
	hud.queue_free()
	await _ce_settle()


# 2. main at 2×: a play lands after FLY_SECONDS / 2 (+0.01) and its effects are playing
func _cast_main() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._reduced = false
	main._start_game(main._seed, true)
	check(main.game.act({"type": "growth", "option": "gather"}), "cast main fixture: Gather in a playtest")
	main._speed = 1
	var ts := Rules.targets(main.game.state, {"type": "power", "id": "tremor"})
	check(not ts.is_empty(), "cast main fixture: a Tremor target")
	if not ts.is_empty():
		main._play({"type": "power", "id": "tremor", "target": ts[0]})
		check(not main._landings.is_empty() and main.effects.get_child_count() == 0, "cast main 2×: the card is in flight, no effects yet")
		for tw in get_processed_tweens():
			tw.custom_step(HudR.FLY_SECONDS / 2.0 + 0.01)
		check(main._landings.is_empty(), "cast main 2×: the card has landed after FLY_SECONDS / 2 + 0.01")
		check(main.effects.get_child_count() > 0, "cast main 2×: the effects play after FLY_SECONDS / 2 + 0.01")
		# review: a flight cut short (undo, End turn, new game) frees the flying card, so no Impact follows
		for tw in get_processed_tweens():
			tw.custom_step(1.0)
		await process_frame
		var ms := Rules.targets(main.game.state, {"type": "power", "id": "mist"})
		if not ms.is_empty():
			main._play({"type": "power", "id": "mist", "target": ms[0]})
			var card: Variant = main._landings[0].get("card") if not main._landings.is_empty() else null
			check(card is Control, "cast flush: the landing keeps its flying card")
			main._flush_landings()
			await process_frame
			check(not is_instance_valid(card), "cast flush: the flying card is freed")
			for tw in get_processed_tweens():
				tw.custom_step(1.0)
			await process_frame
			check(main.hud.get_node_or_null("Impact") == null, "cast flush: no Impact after a flight cut short")
	main._speed = 0
	main.queue_free()
	await _ce_settle()


## fx's direct children tagged part `name`.
func _cast_parts(fx: Node, name: String) -> Array:
	return fx.get_children().filter(func(n): return n.get_meta("part", "") == name)


## The ground at hex h is land (above 0.02) and level within 0.15 at 0.6 from its centre.
func _cast_flat(tm, h: Vector2i) -> bool:
	var p := Hex.to_world(h)
	var y: float = tm.height_at(Vector2(p.x, p.z))
	if y <= 0.02:
		return false
	for i in 6:
		var o := Vector2(p.x, p.z) + Vector2.from_angle(TAU * i / 6.0) * 0.6
		if absf(tm.height_at(o) - y) > 0.15:
			return false
	return true


## The horizontal distance of the node's children from its origin, on average.
func _cast_spread(holder: Node3D) -> float:
	var sum := 0.0
	for p in holder.get_children():
		sum += Vector2(p.position.x, p.position.z).length()
	return sum / maxi(holder.get_child_count(), 1)


# 3. EffectsView.play: a light flash per play (not text), each kind's parts, and nothing after 2.6 s
func _cast_effects(board, fx: Variant, m: MapData) -> void:
	var tm = board.terrain
	var keys: Array = m.terrain.keys()
	keys.sort()
	var flat := keys.filter(func(h): return _cast_flat(tm, h) and Hex.neighbors(h).all(func(n): return _cast_flat(tm, n)))
	check(not flat.is_empty(), "cast fixture: a level land hex with level land all round")
	if flat.is_empty():
		return
	var c: Vector2i = flat[0]
	var from := c + Vector2i(-2, 0)
	for kind in CE_KINDS:
		await _ce_settle()
		var e := _ce_entry(kind, c)
		if kind == "ring":
			e["from"] = from
		fx.play(e, tm, false)
		var t := 0.0  # seconds stepped since the play
		var flashes := _cast_parts(fx, "flash")
		if kind == "text":
			check(flashes.is_empty(), "cast text: no flash")
		else:
			check(flashes.size() == 1 and flashes[0] is OmniLight3D, "cast %s: one flash, an OmniLight3D (%d)" % [kind, flashes.size()])
		match kind:
			"motes":
				var n: int = e.hexes.size()
				var cols := _cast_parts(fx, "column").size()
				var rings := _cast_parts(fx, "ring").size()
				check(cols == n and rings == n, "cast motes: one column and one ring per hex (%d, %d for %d hexes)" % [cols, rings, n])
			"ring":
				_cast_beads(fx, from)
			"tremor":
				var cracks := _cast_parts(fx, "crack").size()
				var waves := _cast_parts(fx, "shockwave").size()
				check(cracks >= 5, "cast tremor: at least 5 cracks (%d)" % cracks)
				check(waves == 1, "cast tremor: one shockwave (%d)" % waves)
			"sprout":
				check(_cast_parts(fx, "vine").size() >= 1, "cast sprout: a vine")
				check(_cast_parts(fx, "bloom").size() >= 1, "cast sprout: a bloom")
			"mist":
				var holders := _cast_parts(fx, "mist")
				check(holders.size() == 1 and holders[0] is Node3D and holders[0].get_child_count() > 0, "cast mist: one mist holder with puffs (%d)" % holders.size())
				if holders.size() == 1 and holders[0] is Node3D:
					var h: Node3D = holders[0]
					var r0 := _cast_spread(h)
					_cast_step(1.2, 0.05)
					t += 1.2
					var r1 := _cast_spread(h) if is_instance_valid(h) else INF
					check(r0 > r1, "cast mist: the puffs roll in (mean distance %.2f at 0 s, %.2f at 1.2 s)" % [r0, r1])
			"flood":
				_cast_water(fx, c)
			"text":
				var labels := _cast_parts(fx, "text").filter(func(n): return n is Label3D)
				check(labels.size() == 1, "cast text: one Label3D tagged text (%d)" % labels.size())
				if labels.size() == 1:
					var l: Label3D = labels[0]
					check(l.scale.x < 1.0, "cast text: pops in from smaller than 1 (scale %s)" % l.scale.x)
					_cast_step(0.5, 0.05)
					t += 0.5
					check(is_instance_valid(l) and absf(l.scale.x - 1.0) < 0.02, "cast text: scale 1 after 0.5 s (%s)" % (l.scale.x if is_instance_valid(l) else "freed"))
		_cast_step(2.6 - t, 0.05)
		await process_frame
		await process_frame
		check(fx.get_child_count() == 0, "cast %s: nothing left 2.6 s after the play (%d children)" % [kind, fx.get_child_count()])


## Ring: 4+ beads, each with a float delay, never later for a bead nearer `from`.
func _cast_beads(fx: Node, from: Vector2i) -> void:
	var beads := _cast_parts(fx, "bead")
	check(beads.size() >= 4, "cast ring: at least 4 beads (%d)" % beads.size())
	if beads.is_empty():
		return
	var timed := beads.all(func(b): return b.get_meta("delay", null) is float)
	check(timed, "cast ring: every bead has a float delay")
	if not timed:
		return
	var o := Hex.to_world(from)
	var ok := true
	for a in beads:
		for b in beads:
			var da := Vector2(a.global_position.x - o.x, a.global_position.z - o.z).length()
			var db := Vector2(b.global_position.x - o.x, b.global_position.z - o.z).length()
			if da < db - 1e-3 and a.get_meta("delay") > b.get_meta("delay"):
				ok = false
	check(ok, "cast ring: a bead nearer from never starts later than one farther")


## Flood: water parts with float delays; the one on the target hex starts strictly first.
func _cast_water(fx: Node, c: Vector2i) -> void:
	var water := _cast_parts(fx, "water")
	check(water.size() >= 2, "cast flood: water on the target and its neighbours (%d)" % water.size())
	if water.is_empty():
		return
	var timed := water.all(func(w): return w.get_meta("delay", null) is float)
	check(timed, "cast flood: every water has a float delay")
	if not timed:
		return
	var o := Hex.to_world(c)
	var mid := water.filter(func(w): return Vector2(w.global_position.x - o.x, w.global_position.z - o.z).length() < 0.3)
	check(mid.size() == 1, "cast flood: one water on the target hex (%d)" % mid.size())
	if mid.size() != 1:
		return
	var first: float = mid[0].get_meta("delay")
	check(water.all(func(w): return w == mid[0] or w.get_meta("delay") > first), "cast flood: the target's water starts before every neighbour's")


# --- Realistic effects: shaped particles (fx_shape), Tremor's fog-shader dust and debris, Spread's growing root, Overgrow's leaves ---

const RF_SHAPE := "res://shaders/fx_shape.gdshader"
const RF_FOG := "res://shaders/fog.gdshader"


func _test_realfx(board) -> void:
	var m := MapData.generate(7, 9)
	board.build(m)
	root.add_child(board)
	await process_frame
	var fx: Variant = _ce_view()
	if fx != null:
		await _rf_effects(board, fx, m)
		fx.queue_free()
	await _ce_settle()
	root.remove_child(board)


## n and every node under it.
func _rf_tree(n: Node) -> Array:
	var out: Array = [n]
	for k in n.get_children():
		out.append_array(_rf_tree(k))
	return out


## The materials on n itself: its overrides and its mesh's (MeshInstance3D, CPUParticles3D, MultiMeshInstance3D).
func _rf_mats(n: Node) -> Array:
	var out: Array = []
	if n is GeometryInstance3D:
		out.append(n.material_override)
		out.append(n.material_overlay)
	var mesh: Mesh = null
	if n is MeshInstance3D or n is CPUParticles3D:
		mesh = n.mesh
	elif n is MultiMeshInstance3D and n.multimesh != null:
		mesh = n.multimesh.mesh
	if mesh != null:
		for i in mesh.get_surface_count():
			if n is MeshInstance3D:
				out.append(n.get_surface_override_material(i))
			out.append(mesh.surface_get_material(i))
		if mesh is PrimitiveMesh:
			out.append(mesh.material)
	return out.filter(func(x): return x != null)


## The ShaderMaterial's shader file ("" for anything else).
func _rf_shader(mat: Variant) -> String:
	return mat.shader.resource_path if mat is ShaderMaterial and mat.shader != null else ""


## A shader parameter: the value set on the material, else the uniform's default in the shader code; null if neither.
func _rf_param(mat: ShaderMaterial, p: String) -> Variant:
	var v: Variant = mat.get_shader_parameter(p)
	if v != null or mat.shader == null:
		return v
	var hit := RegEx.create_from_string("uniform\\s+\\w+\\s+" + p + "\\b[^=;]*=\\s*([-0-9.]+)").search(mat.shader.code)
	return hit.get_string(1).to_float() if hit != null else null


## The shader has a uniform p (set on the material or declared in its code).
func _rf_declares(mat: ShaderMaterial, p: String) -> bool:
	return mat.get_shader_parameter(p) != null or (mat.shader != null
		and RegEx.create_from_string("uniform\\s+\\w+\\s+" + p + "\\b").search(mat.shader.code) != null)


## A number, or -1.0 for anything else (a missing parameter).
func _rf_num(v: Variant) -> float:
	return float(v) if v is float or v is int else -1.0


# 1. every kind: no sphere particles, every particle a QuadMesh with fx_shape; Tremor's dust (fog shader) and debris;
#    Spread's one growing root; Overgrow's leaves
func _rf_effects(board, fx: Variant, m: MapData) -> void:
	var tm = board.terrain
	var keys: Array = m.terrain.keys()
	keys.sort()
	var flat := keys.filter(func(h): return _cast_flat(tm, h) and Hex.neighbors(h).all(func(n): return _cast_flat(tm, n)))
	check(not flat.is_empty(), "realfx fixture: a level land hex with level land all round")
	if flat.is_empty():
		return
	var c: Vector2i = flat[0]
	for kind in CE_KINDS:
		await _ce_settle()
		var e := _ce_entry(kind, c)
		if kind == "ring":
			e["from"] = c + Vector2i(-2, 0)  # 2 hexes away: a root to grow
		fx.play(e, tm, false)
		var parts := _rf_tree(fx).filter(func(n): return n is CPUParticles3D)
		var balls := parts.filter(func(p): return p.mesh is SphereMesh)
		check(balls.is_empty(), "realfx %s: no particles are SphereMesh balls (%d of %d)" % [kind, balls.size(), parts.size()])
		var unshaped := parts.filter(func(p): return not (p.mesh is QuadMesh and _rf_mats(p).any(func(x): return _rf_shader(x) == RF_SHAPE)))
		check(unshaped.is_empty(), "realfx %s: every particle is a QuadMesh with a ShaderMaterial of %s (%d of %d aren't: %s)" % [kind, RF_SHAPE,
			unshaped.size(), parts.size(), unshaped.map(func(p): return [p.get_meta("part", ""), p.mesh])])
		match kind:
			"tremor":
				var dust := _cast_parts(fx, "dust")
				check(dust.size() >= 1, "realfx tremor: at least one dust part (%d)" % dust.size())
				var fog := dust.filter(func(d): return _rf_tree(d).any(func(n): return _rf_mats(n).any(func(x): return _rf_shader(x) == RF_FOG)))
				check(not fog.is_empty(), "realfx tremor: the dust uses a ShaderMaterial of %s" % RF_FOG)
				var debris := _cast_parts(fx, "debris")
				check(debris.size() >= 1 and debris.all(func(d): return d is MeshInstance3D or d is CPUParticles3D),
					"realfx tremor: at least one debris part, each a MeshInstance3D or CPUParticles3D (%s)" % [debris])
			"ring":
				var roots := _cast_parts(fx, "root")
				check(roots.size() == 1 and roots[0] is MeshInstance3D, "realfx ring: exactly one root, a MeshInstance3D (%s)" % [roots])
				if roots.size() == 1:
					check(_rf_mats(roots[0]).any(func(x): return x is ShaderMaterial and _rf_declares(x, "grow")),
						"realfx ring: the root's material is a ShaderMaterial with a grow parameter")
			"sprout":
				check(_cast_parts(fx, "leaf").size() >= 1, "realfx sprout: at least one leaf part (%d)" % _cast_parts(fx, "leaf").size())


# --- LingerView: fog on misted towns and water on flooded hexes, until the settlers act ---

const LV_PATH := "res://scripts/linger_view.gd"
const LV_SAVE := "user://test_linger_save.json"  # main.save_path in the load test (never the user's real save)


func _test_linger_view(board) -> void:
	var m := MapData.generate(7, 9)
	board.build(m)
	root.add_child(board)
	await process_frame
	await _lv_view(board, m)
	await _ce_settle()
	await _lv_fog_thin(board, m)
	await _ce_settle()
	await _lv_rocks_vines(board, m)
	await _ce_settle()
	root.remove_child(board)
	await _lv_main()


## A LingerView in the tree, or null (one FAIL per missing member).
func _lv_new() -> Variant:
	var L: Variant = load(LV_PATH) if ResourceLoader.exists(LV_PATH) else null
	check(L != null, "scripts/linger_view.gd exists")
	if L == null:
		return null
	var lv: Variant = L.new()
	var ok: bool = lv is Node3D
	check(ok, "LingerView is a Node3D")
	for f in ["present", "clear"]:
		check(lv.has_method(f), "LingerView.%s exists" % f)
		ok = ok and lv.has_method(f)
	if not ok:
		if lv is Node:
			lv.free()
		return null
	root.add_child(lv)
	return lv


## n has meta hex == c (a Vector2i).
func _lv_at(n: Node, c: Vector2i) -> bool:
	var h: Variant = n.get_meta("hex", null)
	return h is Vector2i and h == c


## Every ShaderMaterial under lv's fog and flood parts.
func _lv_shader_mats(lv: Node) -> Array:
	var out: Array = []
	for p in lv.get_children().filter(func(n): return n.get_meta("part", "") in ["fog", "flood"]):
		for n in _rf_tree(p):
			for x in _rf_mats(n):
				if x is ShaderMaterial and not x in out:
					out.append(x)
	return out


# 1. present: one fog per misted town, one water sheet per flood; repeat changes nothing; removal lifts / drains;
#    skipped tweens never free them; Reduced motion holds the shaders still; clear empties it
func _lv_view(board, m: MapData) -> void:
	var tm = board.terrain
	var keys: Array = m.terrain.keys()
	keys.sort()
	var flat := keys.filter(func(h): return _cast_flat(tm, h) and Hex.neighbors(h).all(func(n): return _cast_flat(tm, n)))
	check(flat.size() >= 2, "linger view fixture: two level land hexes with level land all round")
	if flat.size() < 2:
		return
	var c: Vector2i = flat[0]
	var f: Vector2i = flat[flat.size() - 1]
	var fh: Array = ([f] + Hex.neighbors(f)).filter(func(h): return m.terrain.get(h, T.OCEAN) != T.OCEAN)
	fh.sort()
	var d := {"mist": [c], "flood": [{"hex": f, "hexes": fh}]}
	var lv: Variant = _lv_new()
	if lv == null:
		return

	lv.present(d, tm, false)
	var fog := _cast_parts(lv, "fog")
	var water := _cast_parts(lv, "flood")
	check(fog.size() == 1 and _lv_at(fog[0], c), "linger view: one fog, meta hex %s (%d fogs)" % [c, fog.size()])
	check(water.size() == 1 and _lv_at(water[0], f), "linger view: one flood, meta hex %s (%d floods)" % [f, water.size()])
	if fog.size() != 1 or water.size() != 1:
		lv.queue_free()
		return
	var n: int = lv.get_child_count()
	lv.present(d.duplicate(true), tm, false)
	check(lv.get_child_count() == n, "linger view: present with the same d again adds nothing (%d -> %d)" % [n, lv.get_child_count()])
	check(_cast_parts(lv, "fog") == fog and _cast_parts(lv, "flood") == water, "linger view: the same d keeps the same fog and water")

	# skipping every tween (60 s) leaves them in place
	await process_frame
	for tw in get_processed_tweens():
		tw.custom_step(60.0)
	await process_frame
	await process_frame
	check(is_instance_valid(fog[0]) and fog[0].get_parent() == lv, "linger view: the fog survives tweens stepped 60 s")
	check(is_instance_valid(water[0]) and water[0].get_parent() == lv, "linger view: the water survives tweens stepped 60 s")

	# shaders drift unless Reduced motion
	var moving: Array = _lv_shader_mats(lv).map(func(x): return _rf_num(_rf_param(x, "speed")))
	check(moving.any(func(v): return v > 0.0), "linger view: without Reduced motion a ShaderMaterial has speed > 0 (speeds %s)" % [moving])

	# the Mist taken away: its fog lifts, then is freed; the water stays
	lv.present({"mist": [], "flood": d.flood.duplicate(true)}, tm, false)
	check(is_instance_valid(fog[0]) and fog[0].get_parent() == lv, "linger view: a fog no longer in d lifts first (still there at once)")
	await _ce_settle()
	check(_cast_parts(lv, "fog").is_empty() and not is_instance_valid(fog[0]), "linger view: without the Mist, the fog is freed after its tweens")
	check(_cast_parts(lv, "flood") == water, "linger view: without the Mist, the water stays")
	lv.present(d, tm, false)
	check(_cast_parts(lv, "fog").size() == 1, "linger view: the Mist back, its fog is back")

	# the Flood taken away: the water drains, then is freed
	lv.present({"mist": [c], "flood": []}, tm, false)
	check(is_instance_valid(water[0]) and water[0].get_parent() == lv, "linger view: water no longer in d drains first (still there at once)")
	await _ce_settle()
	check(_cast_parts(lv, "flood").is_empty() and not is_instance_valid(water[0]), "linger view: without the Flood, the water is freed after its tweens")
	check(_cast_parts(lv, "fog").size() == 1, "linger view: without the Flood, the fog stays")

	# clear: nothing left
	lv.present(d, tm, false)
	lv.clear()
	await process_frame
	check(lv.get_child_count() == 0, "linger view: clear() leaves no children (%d)" % lv.get_child_count())
	lv.queue_free()

	# Reduced motion: every shader holds still
	var lr: Variant = _lv_new()
	if lr == null:
		return
	lr.present(d, tm, true)
	var still: Array = _lv_shader_mats(lr).map(func(x): return _rf_num(_rf_param(x, "speed")))
	check(not still.is_empty(), "linger view: the fog and water use ShaderMaterials")
	check(still.all(func(v): return v == 0.0), "linger view: under Reduced motion every ShaderMaterial has speed 0 (speeds %s)" % [still])
	lr.queue_free()
	await process_frame


## Level land hexes with level land all round, sorted.
func _lv_flat(tm, m: MapData) -> Array:
	var keys: Array = m.terrain.keys()
	keys.sort()
	return keys.filter(func(h): return _cast_flat(tm, h) and Hex.neighbors(h).all(func(n): return _cast_flat(tm, n)))


## The instance "fade" of every child of a fog holder (null where unset).
func _lv_fades(holder: Node) -> Array:
	return holder.get_children().map(func(q): return q.get_instance_shader_parameter("fade") if q is GeometryInstance3D else null)


## Every fade a number in (lo, hi].
func _lv_fades_in(fades: Array, lo: float, hi: float) -> bool:
	return not fades.is_empty() and fades.all(func(v): return (v is float or v is int) and v > lo and v <= hi)


# 1b. the fog rolls in, then thins out once it has arrived, so the town shows through
func _lv_fog_thin(board, m: MapData) -> void:
	var tm = board.terrain
	var flat := _lv_flat(tm, m)
	if flat.is_empty():
		return  # _lv_view already failed on it
	var lv: Variant = _lv_new()
	if lv == null:
		return
	lv.present({"mist": [flat[0]]}, tm, false)
	var fog := _cast_parts(lv, "fog")
	check(fog.size() == 1, "linger view fog thins fixture: one fog (%d)" % fog.size())
	if fog.size() != 1:
		lv.queue_free()
		return
	await process_frame
	for tw in get_processed_tweens():
		tw.custom_step(0.5)
	var early := _lv_fades(fog[0])
	check(_lv_fades_in(early, 0.0, INF), "linger view: 0.5 s after it arrives the fog shows (fade > 0; fades %s)" % [early])
	for tw in get_processed_tweens():
		tw.custom_step(60.0)
	await process_frame
	await process_frame
	check(is_instance_valid(fog[0]) and fog[0].get_parent() == lv, "linger view: the thinning fog survives tweens stepped 60 s")
	var late := _lv_fades(fog[0]) if is_instance_valid(fog[0]) else []
	check(_lv_fades_in(late, 0.0, 0.5), "linger view: once settled the fog has thinned to a fade in (0, 0.5] so the town shows (fades %s)" % [late])
	lv.queue_free()
	await process_frame


## GeometryInstance3D nodes under n that are visible in the tree.
func _lv_visible_geo(n: Node) -> int:
	return _rf_tree(n).filter(func(x): return x is GeometryInstance3D and x.is_visible_in_tree()).size()


# 1c. Tremor's rocks and Overgrow's vines stay like the fog and water: one part per hex, kept by a repeat, they
#     survive skipped tweens, fade then free when gone from d, clear empties them
func _lv_rocks_vines(board, m: MapData) -> void:
	var tm = board.terrain
	var flat := _lv_flat(tm, m)
	if flat.size() < 2:
		return  # _lv_view already failed on it
	var c: Vector2i = flat[0]
	var o: Vector2i = flat[flat.size() - 1]
	var d := {"tremor": [c], "overgrow": [o]}
	var lv: Variant = _lv_new()
	if lv == null:
		return
	lv.present(d, tm, false)
	var rocks := _cast_parts(lv, "tremor")
	var vines := _cast_parts(lv, "overgrow")
	check(rocks.size() == 1 and _lv_at(rocks[0], c), "linger view: one tremor part, meta hex %s (%d)" % [c, rocks.size()])
	check(vines.size() == 1 and _lv_at(vines[0], o), "linger view: one overgrow part, meta hex %s (%d)" % [o, vines.size()])
	if rocks.size() != 1 or vines.size() != 1:
		lv.queue_free()
		return
	var n: int = lv.get_child_count()
	lv.present(d.duplicate(true), tm, false)
	check(lv.get_child_count() == n, "linger view: the same tremor and overgrow again add nothing (%d -> %d)" % [n, lv.get_child_count()])
	check(_cast_parts(lv, "tremor") == rocks and _cast_parts(lv, "overgrow") == vines, "linger view: the same d keeps the same rocks and vines")

	await process_frame
	for tw in get_processed_tweens():
		tw.custom_step(60.0)
	await process_frame
	await process_frame
	check(is_instance_valid(rocks[0]) and rocks[0].get_parent() == lv, "linger view: the tremor part survives tweens stepped 60 s")
	check(is_instance_valid(vines[0]) and vines[0].get_parent() == lv, "linger view: the overgrow part survives tweens stepped 60 s")
	if not is_instance_valid(rocks[0]) or not is_instance_valid(vines[0]):
		lv.queue_free()
		return
	check(_lv_visible_geo(rocks[0]) > 0, "linger view: the tremor part shows something (visible GeometryInstance3D under it)")
	check(_lv_visible_geo(vines[0]) > 0, "linger view: the overgrow part shows something (visible GeometryInstance3D under it)")

	# the Tremor taken away: still there at once, then freed; the vines stay
	lv.present({"overgrow": [o]}, tm, false)
	check(is_instance_valid(rocks[0]) and rocks[0].get_parent() == lv, "linger view: a tremor part no longer in d fades first (still there at once)")
	await _ce_settle()
	check(_cast_parts(lv, "tremor").is_empty() and not is_instance_valid(rocks[0]), "linger view: without the Tremor, its part is freed after its tweens")
	check(_cast_parts(lv, "overgrow") == vines, "linger view: without the Tremor, the vines stay")

	# the Overgrow taken away: still there at once, then freed; the rocks (back) stay
	lv.present(d, tm, false)
	rocks = _cast_parts(lv, "tremor")
	check(rocks.size() == 1, "linger view: the Tremor back, its part is back")
	lv.present({"tremor": [c]}, tm, false)
	check(is_instance_valid(vines[0]) and vines[0].get_parent() == lv, "linger view: an overgrow part no longer in d fades first (still there at once)")
	await _ce_settle()
	check(_cast_parts(lv, "overgrow").is_empty() and not is_instance_valid(vines[0]), "linger view: without the Overgrow, its part is freed after its tweens")
	check(_cast_parts(lv, "tremor") == rocks, "linger view: without the Overgrow, the rocks stay")

	lv.present(d, tm, false)
	lv.clear()
	await process_frame
	check(lv.get_child_count() == 0, "linger view: clear() leaves no tremor or overgrow parts (%d children)" % lv.get_child_count())
	lv.queue_free()
	await process_frame


# 2. main: the fog arrives with the card and leaves with undo; Instant; End turn lifts the fog at step 1 and drains
#    the water when the turn ends; a new game clears it; a loaded game shows it
func _lv_main() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._reduced = false
	main._speed = 0
	var lv: Variant = main.get("linger")
	var ok: bool = lv is Node3D and lv.has_method("present") and lv.has_method("clear")
	check(ok, "main.linger is the LingerView (got %s)" % [lv])
	if ok:
		await _lv_main_tremor(main, lv)
		await _lv_main_flow(main, lv)
		await _lv_main_load(main, lv)
	main._speed = 0
	main.save_path = ""
	Engine.time_scale = 1.0
	main.queue_free()
	await _ce_settle()
	for p in [LV_SAVE, LV_SAVE + ".tmp", LV_SAVE.get_basename() + ".bad.json"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


func _lv_main_flow(main, lv: Variant) -> void:
	var instant: int = HudR.SPEEDS.size() - 1
	main._start_game(main._seed, true)
	check(main.game.act({"type": "growth", "option": "gather"}), "linger main fixture: Gather in a playtest")
	var ms := Rules.targets(main.game.state, {"type": "power", "id": "mist"})
	check(not ms.is_empty(), "linger main fixture: a Mist target")
	if ms.is_empty():
		return
	var mist := {"type": "power", "id": "mist", "target": ms[0]}

	# in flight: no fog yet; landed: fog on its town; undo: gone
	main._play(mist)
	check(not main._landings.is_empty() and _cast_parts(lv, "fog").is_empty(), "linger main: while the Mist card flies, no fog yet")
	for tw in get_processed_tweens():
		tw.custom_step(HudR.FLY_SECONDS + 0.01)
	var fog := _cast_parts(lv, "fog")
	check(main._landings.is_empty() and fog.size() == 1 and _lv_at(fog[0], ms[0]),
		"linger main: once the Mist lands, one fog on its town %s (%d fogs, %d in flight)" % [ms[0], fog.size(), main._landings.size()])
	await _ce_settle()
	check(_cast_parts(lv, "fog").size() == 1, "linger main: the fog stays after its tweens")
	main._undo()
	await _ce_settle()
	check(_cast_parts(lv, "fog").is_empty(), "linger main: undo takes the fog away")

	# Instant: the fog at once; then a Flood
	main._speed = instant
	main._play(mist)
	fog = _cast_parts(lv, "fog")
	check(main._landings.is_empty() and fog.size() == 1 and _lv_at(fog[0], ms[0]), "linger main Instant: the fog shows at once (%d fogs)" % fog.size())
	var fs := Rules.targets(main.game.state, {"type": "power", "id": "flood"})
	check(not fs.is_empty(), "linger main fixture: a Flood target")
	if fs.is_empty():
		return
	main._play({"type": "power", "id": "flood", "target": fs[0]})
	var water := _cast_parts(lv, "flood")
	check(water.size() == 1 and _lv_at(water[0], fs[0]), "linger main: the Flood's water on %s (%d floods)" % [fs[0], water.size()])
	var ts := Rules.targets(main.game.state, {"type": "power", "id": "tremor"})
	check(not ts.is_empty(), "linger main fixture: a Tremor target after the Flood")
	if ts.is_empty():
		return
	main._play({"type": "power", "id": "tremor", "target": ts[0]})
	var rocks := _cast_parts(lv, "tremor")
	check(rocks.size() == 1 and _lv_at(rocks[0], ts[0]), "linger main Instant: the Tremor's part on %s at once (%d)" % [ts[0], rocks.size()])

	# End turn, step by step as main plays it back (next_step, then _after)
	main._speed = 0
	check(main.game.begin_end_turn(), "linger main fixture: begin End turn")
	main._after()
	await _ce_settle()
	check(_cast_parts(lv, "fog").size() == 1 and _cast_parts(lv, "flood").size() == 1, "linger main: End turn begun (step 0): fog and water stay")
	for i in 50:
		if not main.game.resolving:
			break
		main.game.next_step()
		main._after()
		await _ce_settle()
		if main.game.resolving:
			check(_cast_parts(lv, "fog").is_empty(), "linger main: after step %d the fog has lifted" % main.game.step)
			check(_cast_parts(lv, "flood").size() == 1, "linger main: after step %d the water stays" % main.game.step)
			check(_cast_parts(lv, "tremor").size() == 1, "linger main: after step %d the Tremor's part stays" % main.game.step)
	check(not main.game.resolving, "linger main fixture: the settlers' turn finished")
	check(lv.get_child_count() == 0, "linger main: the turn over, the water has drained and nothing is left (%d children)" % lv.get_child_count())

	# a new game clears what lingers
	main._speed = instant
	main._start_game(main._seed, true)
	main.game.act({"type": "growth", "option": "gather"})
	ms = Rules.targets(main.game.state, {"type": "power", "id": "mist"})
	if not ms.is_empty():
		main._play({"type": "power", "id": "mist", "target": ms[0]})
	check(_cast_parts(lv, "fog").size() == 1, "linger main fixture: fog before a new game")
	main._start_game(main._seed)
	await process_frame
	check(lv.get_child_count() == 0, "linger main: a new game leaves nothing lingering (%d children)" % lv.get_child_count())
	main._speed = 0


# 2b. main: a Tremor's part arrives with the card, stays after its tweens, and leaves with undo
func _lv_main_tremor(main, lv: Variant) -> void:
	main._speed = 0
	main._start_game(main._seed, true)
	check(main.game.act({"type": "growth", "option": "gather"}), "linger main tremor fixture: Gather in a playtest")
	var ts := Rules.targets(main.game.state, {"type": "power", "id": "tremor"})
	check(not ts.is_empty(), "linger main fixture: a Tremor target")
	if ts.is_empty():
		return
	main._play({"type": "power", "id": "tremor", "target": ts[0]})
	check(not main._landings.is_empty() and _cast_parts(lv, "tremor").is_empty(), "linger main: while the Tremor card flies, no tremor part yet")
	for tw in get_processed_tweens():
		tw.custom_step(HudR.FLY_SECONDS + 0.01)
	await _ce_settle()
	var rocks := _cast_parts(lv, "tremor")
	check(main._landings.is_empty() and rocks.size() == 1 and _lv_at(rocks[0], ts[0]),
		"linger main: once the Tremor lands and its tweens end, one tremor part on %s (%d, %d in flight)" % [ts[0], rocks.size(), main._landings.size()])
	main._undo()
	await _ce_settle()
	check(_cast_parts(lv, "tremor").is_empty(), "linger main: undo takes the Tremor's part away")


## A normal game (it saves) with a Mist played this turn: [game, its town], or [].
func _lv_mist_game() -> Array:
	for sd in 40:  # D4: Mist granted by Awakening it when offered (a recorded move, so the save replays it), not by luck of the offer
		var g := Game.new()
		g.start(sd)
		for turn in Rules.LAST_TURN:
			if g.state.phase == GameState.Phase.OVER:
				break
			var grow := {"type": "growth", "option": "gather"}
			if not "mist" in g.state.powers and "mist" in _offer(g.state):
				grow = {"type": "growth", "option": "awaken", "pick": "mist"}
			if not g.act(grow):
				break
			if turn >= 3 and "mist" in g.state.powers:
				var ms := Rules.targets(g.state, {"type": "power", "id": "mist"})
				if not ms.is_empty() and g.act({"type": "power", "id": "mist", "target": ms[0]}):
					return [g, ms[0]]
			g.end_turn()
	return []


# 3. load: a saved game with a Mist play shows its fog
func _lv_main_load(main, lv: Variant) -> void:
	var found := _lv_mist_game()
	check(not found.is_empty(), "linger load fixture: a game with a Mist played this turn")
	if found.is_empty():
		return
	var g: Game = found[0]
	DirAccess.remove_absolute(ProjectSettings.globalize_path(LV_SAVE))
	var fh := FileAccess.open(LV_SAVE, FileAccess.WRITE)
	fh.store_string(Game.encode(g.to_save()))
	fh.close()
	main.save_path = LV_SAVE
	check(lv.get_child_count() == 0, "linger load fixture: nothing lingers before the load")
	main._load_game()
	await process_frame
	check(main.game != null and main.game.state.digest() == g.state.digest(), "linger load fixture: the saved game loads")
	var fog := _cast_parts(lv, "fog")
	check(fog.size() == 1 and _lv_at(fog[0], found[1]), "linger load: the loaded game shows the fog on %s (%d fogs)" % [found[1], fog.size()])
	main.save_path = ""
	DirAccess.remove_absolute(ProjectSettings.globalize_path(LV_SAVE))


# --- D1b: the hand follows the phase (growth cards, then your powers), Awaken's picker ---

const D1B_GROWTH_SCALE := 0.8
const D1B_PILE_SCALE := 0.25
## card(s, id) before D1b (seed 7, growth and powers phase alike): [title, type, text, flavor]; CARDS must keep it word for word.
const D1B_SNAP := {
	"gather": ["Gather", "GROWTH", "Gain [b]3 energy[/b].", "“Every leaf remembers the light.”"],
	"awaken": ["Awaken", "GROWTH", "Learn a power: [b]Flood[/b] or [b]Mist[/b]. Gain [b]1 energy[/b].", "“The old wood opens its eyes.”"],
	"spread": ["Spread", "GROWTH · REACH 2", "Grow a root in untouched forest, meadow or hills within [b]2[/b] of a root.", "“Where one root drinks, another follows.”"],
	"tremor": ["Tremor", "POWER · A TOWN · RANGE 2", "The town loses [b]2 resolve[/b]. At 0 it leaves; its land falls to ruin.", "“The island turns over in its sleep.”"],
	"overgrow": ["Overgrow", "POWER · WORKED LAND · RANGE 2", "Cleared, farmed or scarred land grows wild. Its town loses [b]1 resolve[/b].", "“Fences are only suggestions.”"],
	"mist": ["Mist", "POWER · A TOWN · RANGE 2", "A town about to act does [b]nothing[/b] this turn.", "“They woke, and the world was gone.”"],
	"flood": ["Flood", "POWER · BY A RIVER · RANGE 2", "Farms and camps on the hex and around it are ruined. Each town that lost one loses [b]2 resolve[/b].", "“The river remembers its old bed.”"],
	# D2b: the plan's type and text; flavour any non-empty String ("" here)
	"thicket": ["Thicket", "POWER · WILD LAND · RANGE 2", "Brambles: settlers can't clear, farm or land here until next turn ends.", ""],
	"undertow": ["Undertow", "POWER · A LANDING · RANGE 4", "Those landing here arrive with only [b]3 resolve[/b].", ""],
	"rockslide": ["Rockslide", "POWER · HILLS · RANGE 2", "Farms and camps on the hex and around it are ruined. Each town that lost one loses [b]1 resolve[/b].", ""],
	# D4: the plan's type and text (Dread's {dread} filled with DREAD_AT); flavour any non-empty String
	"wisp": ["Wisp", "POWER · A TOWN'S NEXT LAND · RANGE 2", "A town about to work other land goes here instead.", ""],
	"dread": ["Dread", "POWER · A SHAKEN TOWN · RANGE 2", "A town at [b]3 resolve[/b] or less flees.", ""],
	"regrow": ["Regrow", "POWER · SCARRED LAND · RANGE 2", "This scar and every scar beside it grow wild again.", ""],
	"windseed": ["Windseed", "POWER · WILD LAND · RANGE 3", "A new root takes hold here.", ""],
	# D5: the plan's type and text (Quake's {quake_range} and {quake}, Wellspring's {wellspring} filled); flavour any non-empty String
	"quake": ["Quake", "POWER · ANY LAND · RANGE 2", "Every town within [b]2[/b] loses [b]1 resolve[/b].", ""],
	"squall": ["Squall", "POWER · A LANDING · RANGE 4", "The landing is blown to the shore farthest from your roots.", ""],
	"wellspring": ["Wellspring", "POWER · A ROOT BY A RIVER · RANGE 2", "Gain [b]3 energy[/b]. Once a turn.", ""],
}


## Whether Hud has static func f taking argc arguments (one FAIL if not), so calls stay safe before it exists.
func _d1b_has(H: Script, f: String, argc: int) -> bool:
	for m in H.get_script_method_list():
		if m.name == f and m.args.size() == argc:
			return true
	check(false, "D1b: Hud.%s takes %d argument(s)" % [f, argc])
	return false


## Card id's element: Hud.CARDS[id].element, read by name (the agreed table while CARDS is missing).
func _d1b_element(id: String) -> String:
	var cards: Variant = (HudR as Script).get_script_constant_map().get("CARDS")
	if cards is Dictionary and cards.get(id) is Dictionary:
		return cards[id].get("element", CA_ELEMENT[id])
	return CA_ELEMENT[id]


func _test_hand() -> void:
	var H: Variant = _ab_hud()
	if H == null:
		return
	_hd_cards(H)
	_hd_hand(H)
	_hd_spacing(H)
	await _hd_layout(H)
	await _hd_picker(H)


# 1. CARDS: one row per card, every power has one, card() text unchanged
func _hd_cards(H: Variant) -> void:
	var consts: Dictionary = (H as Script).get_script_constant_map()
	var cards: Variant = consts.get("CARDS")
	check(cards is Dictionary, "D1b: Hud has const CARDS")
	check(consts.get("IDS") == AB_IDS, "D1b: Hud.IDS stays the literal card list (got %s)" % [consts.get("IDS")])
	if cards is Dictionary:
		var keys: Array = cards.keys()
		keys.sort()
		var want: Array = AB_IDS.duplicate()
		want.sort()
		check(keys == want, "D1b: CARDS has a row for exactly the cards in IDS (got %s)" % [cards.keys()])
		var glow: Dictionary = consts.get("GLOW", {})
		for id in cards:
			var row: Variant = cards[id]
			check(row is Dictionary and row.get("element") in glow, "D1b: CARDS[%s].element is a key of GLOW (got %s)" % [id, row])
			for k in ["flavor", "type", "text"]:
				var v: Variant = row.get(k) if row is Dictionary else null
				check(v is String and v != "", "D1b: CARDS[%s].%s is a non-empty String (got %s)" % [id, k, v])
	for p in Rules.POWERS:
		check(p in consts.get("IDS", []), "D1b: power %s is in IDS" % p)
	var g := Game.new()
	g.start(7)
	for phase in ["growth", "powers"]:
		if phase == "powers":
			check(g.act({"type": "growth", "option": "gather"}), "fixture: gather")
		for id in AB_IDS:
			if not _ab_known(H, id):
				continue
			var c: Dictionary = H.card(g.state, id)
			var got := [c.get("title"), c.get("type"), c.get("text"), c.get("flavor")]
			var want: Array = D1B_SNAP[id].duplicate()
			if id == "awaken":  # D2b: the offer it names comes from Rules.offer (3 of the 9 Moss doesn't own)
				var names := _offer(g.state).map(func(p): return "[b]%s[/b]" % p.capitalize())
				want[2] = "Learn a power: %s. Gain [b]%d energy[/b]." % [" or ".join(names), Rules.AWAKEN_ENERGY]
			if want[3] == "":  # D2b's new cards: any flavour
				check(got[3] is String and got[3] != "", "D2b: card(s, %s) has a flavour (got %s)" % [id, got[3]])
				got[3] = ""
			check(got == want, "D1b: card(s, %s) in the %s phase reads as before (got %s, want %s)" % [id, phase, got, want])


# 2. hand(s): the growth cards in the growth phase, else the powers owned, in owned order
func _hd_hand(H: Variant) -> void:
	if not _d1b_has(H, "hand", 1):
		return
	var g := Game.new()
	g.start(7)
	check(H.hand(g.state) == AB_GROWTH, "D1b: hand of a fresh game is the growth cards (got %s)" % [H.hand(g.state)])
	check(g.act({"type": "growth", "option": "gather"}), "fixture: gather")
	check(H.hand(g.state) == ["overgrow", "thicket"], "D1b: after Gather the hand is the powers owned, Moss's overgrow and thicket (got %s)" % [H.hand(g.state)])
	var a := Game.new()
	a.start(7)
	var o := _offer(a.state)
	var pick: String = o[0] if not o.is_empty() else "flood"
	check(a.act({"type": "growth", "option": "awaken", "pick": pick}), "fixture: awaken the first offer %s" % pick)
	check(H.hand(a.state) == ["overgrow", "thicket", pick], "D1b: after Awaken (%s) the hand is overgrow, thicket, %s (got %s)" % [pick, pick, H.hand(a.state)])
	a.state.phase = GameState.Phase.OVER
	check(H.hand(a.state) == a.state.powers, "D1b: game over: the hand is the powers owned (got %s)" % [H.hand(a.state)])


# 3. spacing(n): cards side by side up to 7; more overlap to keep the 7-card width
func _hd_spacing(H: Variant) -> void:
	var consts: Dictionary = (H as Script).get_script_constant_map()
	check(consts.get("GROWTH_SCALE") is float and is_equal_approx(consts.get("GROWTH_SCALE"), D1B_GROWTH_SCALE), "D1b: Hud.GROWTH_SCALE is 0.8 (got %s)" % [consts.get("GROWTH_SCALE")])
	check(consts.get("PILE_SCALE") is float and is_equal_approx(consts.get("PILE_SCALE"), D1B_PILE_SCALE), "D1b: Hud.PILE_SCALE is 0.25 (got %s)" % [consts.get("PILE_SCALE")])
	check(is_equal_approx(consts.get("HAND_SCALE", 0.0), 0.5), "D1b: Hud.HAND_SCALE stays 0.5")
	if not _d1b_has(H, "spacing", 1):
		return
	var w: float = HudR.FACE.x * 0.5
	for n in range(1, 8):
		check(is_equal_approx(H.spacing(n), w + 8.0), "D1b: spacing(%d) is W + 8 = %.1f (got %s)" % [n, w + 8.0, H.spacing(n)])
	var full := 6.0 * (w + 8.0) + w
	for n in range(8, 15):
		var width: float = H.spacing(n) * (n - 1) + w
		check(absf(width - full) < 0.01, "D1b: %d cards keep the 7-card width %.1f (got %.2f)" % [n, full, width])
	for n in range(7, 14):
		check(H.spacing(n + 1) < H.spacing(n), "D1b: spacing(%d) < spacing(%d)" % [n + 1, n])
	check(H.spacing(14) < w, "D1b: 14 cards overlap (spacing %s < W %s)" % [H.spacing(14), w])


func _hd_shown(hud: Variant, id: String) -> bool:
	return (hud.cards[id] as Control).is_visible_in_tree()


func _hd_rect(hud: Variant, id: String) -> Rect2:
	return (hud.cards[id] as Control).get_global_rect()


## The ids shown left to right at scale sc, in the order given (one FAIL each otherwise).
func _hd_row(hud: Variant, ids: Array, sc: float, label: String) -> void:
	for i in ids.size():
		var b: Button = hud.cards[ids[i]]
		check(_hd_shown(hud, ids[i]), "D1b %s: %s is shown" % [label, ids[i]])
		check(is_equal_approx(b.scale.x, sc), "D1b %s: %s at scale %s (got %s)" % [label, ids[i], sc, b.scale.x])
		if i > 0:
			check(_hd_rect(hud, ids[i - 1]).position.x < _hd_rect(hud, ids[i]).position.x,
				"D1b %s: %s left of %s (x %s, %s)" % [label, ids[i - 1], ids[i], _hd_rect(hud, ids[i - 1]).position.x, _hd_rect(hud, ids[i]).position.x])


## Every card in `left` ends before any card in `right` starts.
func _hd_left_of(hud: Variant, left: Array, right: Array, label: String) -> void:
	for a in left:
		for b in right:
			check(_hd_rect(hud, a).end.x <= _hd_rect(hud, b).position.x + 0.5,
				"D1b %s: %s ends (x %s) before %s starts (x %s)" % [label, a, _hd_rect(hud, a).end.x, b, _hd_rect(hud, b).position.x])


func _hd_show(hud: Variant, g: Game) -> void:
	hud.show_game(g)
	await process_frame
	await process_frame


# 4. the layout follows the phase (Reduced motion: it snaps)
func _hd_layout(H: Variant) -> void:
	var hud: Variant = H.new()
	hud.show_settings(0, true)
	root.add_child(hud)
	var g := Game.new()
	g.start(7)
	g.state.powers.assign(["tremor", "overgrow"])  # D2b: granted (Moss starts with Overgrow and Thicket)
	g.snapshot = g.state.clone()
	await _hd_show(hud, g)
	# growth: the three growth cards big, captioned; the powers owned in a small pile to the right
	_hd_row(hud, AB_GROWTH, D1B_GROWTH_SCALE, "growth")
	var cap: Variant = hud.get("_caption")
	check(cap is Label, "D1b: Hud has a _caption Label")
	if cap is Label:
		check(cap.is_visible_in_tree() and "GROWTH" in cap.text, "D1b growth: the caption shows and says GROWTH (shown %s, '%s')" % [cap.is_visible_in_tree(), cap.text])
	for id in ["tremor", "overgrow"]:
		check(_hd_shown(hud, id) and is_equal_approx(hud.cards[id].scale.x, D1B_PILE_SCALE), "D1b growth: owned %s shown at PILE_SCALE (shown %s, scale %s)" % [id, _hd_shown(hud, id), hud.cards[id].scale.x])
	_hd_left_of(hud, AB_GROWTH, ["tremor", "overgrow"], "growth")
	for id in ["mist", "flood"]:
		check(not _hd_shown(hud, id), "D1b growth: unowned %s is hidden" % id)
	hud.hover("gather")
	check(hud.cards["gather"].position.y < hud.cards["spread"].position.y, "D1b growth: the hovered gather lifts")
	check(hud._zoom.position.y + HudR.FACE.y <= _hd_rect(hud, "gather").position.y, "D1b growth: the zoom (bottom %s) sits above the hovered gather (top %s)" % [hud._zoom.position.y + HudR.FACE.y, _hd_rect(hud, "gather").position.y])
	hud.hover("")
	# fly: the copy starts at the card's own scale
	var c: Variant = hud.fly("gather", Vector2(400, 300))
	if c is Control:
		check(is_equal_approx(c.scale.x, hud.cards["gather"].scale.x) and is_equal_approx(c.scale.x, D1B_GROWTH_SCALE),
			"D1b: fly(gather) in the growth phase starts at the card's GROWTH_SCALE (copy %s, card %s)" % [c.scale.x, hud.cards["gather"].scale.x])
	await _ce_settle()
	# powers: the powers owned in a row at HAND_SCALE, spacing(n) apart; growth cards piled to the left
	check(g.act({"type": "growth", "option": "gather"}), "fixture: gather")
	await _hd_show(hud, g)
	_hd_row(hud, ["tremor", "overgrow"], HudR.HAND_SCALE, "powers")
	if H.has_method("spacing"):
		var step: float = _hd_rect(hud, "overgrow").position.x - _hd_rect(hud, "tremor").position.x
		check(absf(step - H.spacing(2)) < 1.0, "D1b powers: two powers sit spacing(2) = %s apart (got %s)" % [H.spacing(2), step])
	for id in AB_GROWTH:
		check(_hd_shown(hud, id) and is_equal_approx(hud.cards[id].scale.x, D1B_PILE_SCALE), "D1b powers: %s shown at PILE_SCALE (shown %s, scale %s)" % [id, _hd_shown(hud, id), hud.cards[id].scale.x])
	_hd_left_of(hud, AB_GROWTH, ["tremor", "overgrow"], "powers")
	for id in ["mist", "flood"]:
		check(not _hd_shown(hud, id), "D1b powers: unowned %s is hidden" % id)
	if cap is Label:
		check(not cap.is_visible_in_tree(), "D1b powers: the caption is hidden")
	hud.hover("tremor")
	check(hud.cards["tremor"].position.y < hud.cards["overgrow"].position.y, "D1b powers: the hovered tremor lifts")
	check(hud._zoom.position.y + HudR.FACE.y <= _hd_rect(hud, "tremor").position.y, "D1b powers: the zoom (bottom %s) sits above the hovered tremor (top %s)" % [hud._zoom.position.y + HudR.FACE.y, _hd_rect(hud, "tremor").position.y])
	hud.hover("")
	hud.set_armed("overgrow")
	check(hud.cards["overgrow"].position.y < hud.cards["tremor"].position.y, "D1b powers: the armed overgrow stays lifted")
	hud.set_armed("")
	# a playtest: every power owned
	var p := Game.new()
	p.start_playtest(7)
	await _hd_show(hud, p)
	for id in AB_POWERS:  # every power (D4: 11)
		check(id in p.state.powers, "D1b playtest: owns %s" % id)
		if hud.cards.has(id):
			check(_hd_shown(hud, id) and is_equal_approx(hud.cards[id].scale.x, D1B_PILE_SCALE), "D1b playtest growth: %s shown at PILE_SCALE" % id)
	check(p.act({"type": "growth", "option": "gather"}), "fixture: playtest gather")
	await _hd_show(hud, p)
	_hd_row(hud, p.state.powers, HudR.HAND_SCALE, "playtest powers")
	if H.has_method("spacing"):
		var step: float = _hd_rect(hud, p.state.powers[1]).position.x - _hd_rect(hud, p.state.powers[0]).position.x
		var n: int = p.state.powers.size()
		check(absf(step - H.spacing(n)) < 1.0, "D1b playtest: the %d powers sit spacing(%d) = %s apart (got %s)" % [n, n, H.spacing(n), step])
	hud.queue_free()
	await process_frame


## The picker's card faces: its Button descendants with a "Title" Label, in tree order.
func _hd_faces(picker: Control) -> Array:
	return picker.find_children("*", "Button", true, false).filter(func(b): return b.get_node_or_null("Title") is Label)


func _hd_open(hud: Variant) -> bool:
	var p: Variant = hud.get("_picker")
	return p is Control and p.is_visible_in_tree()


# 5. Awaken's picker: one face per power on offer; a face emits picked(id), the backdrop cancels
func _hd_picker(H: Variant) -> void:
	var hud: Variant = H.new()
	hud.show_settings(0, true)
	root.add_child(hud)
	var g := Game.new()
	g.start(7)
	await _hd_show(hud, g)
	var o := _offer(g.state)
	check(o.size() == 3, "fixture: seed 7 offers three powers (got %s)" % [o])
	hud.hover("awaken")
	check(hud._zoom_note.text == "Click to choose a power", "D1b: hovering Awaken says 'Click to choose a power' (got '%s')" % hud._zoom_note.text)
	hud.hover("")
	check(hud.has_signal("picked"), "D1b: Hud has signal picked")
	var p: Variant = hud.get("_picker")
	check(p is Control, "D1b: Hud has a _picker Control")
	if not p is Control:
		hud.queue_free()
		await process_frame
		return
	check(not _hd_open(hud), "D1b: the picker is closed at rest")
	hud.set_armed("awaken")
	await process_frame
	check(_hd_open(hud), "D1b: arming Awaken opens the picker")
	check(not hud._banner.visible, "D1b: the armed banner hides while the picker is open")
	var faces := _hd_faces(p)
	var titles := faces.map(func(b): return (b.get_node("Title") as Label).text)
	check(titles == o.map(func(x): return x.capitalize()), "D1b: the picker shows the offer %s in order (got %s)" % [o, titles])
	var picked := []
	var played := []
	if hud.has_signal("picked"):
		hud.connect("picked", func(id): picked.append(id))
	hud.played.connect(func(id): played.append(id))
	if faces.size() == o.size() and o.size() >= 2:
		faces[1].pressed.emit()
		check(picked == [o[1]], "D1b: pressing the second face emits picked(%s) (got %s)" % [o[1], picked])
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	var bd: Variant = p.get_node_or_null("Backdrop")
	(bd if bd is Control else p).gui_input.emit(ev)
	check(played == ["awaken"], "D1b: a click on the picker's backdrop emits played(awaken) (got %s)" % [played])
	hud.set_armed("")
	check(not _hd_open(hud), "D1b: disarming closes the picker")
	hud.queue_free()
	await process_frame


# 6. main: Awaken opens the picker; a pick plays it; Esc closes it; keys follow the hand
func _test_picker_main() -> void:
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._reduced = false
	main._speed = HudR.SPEEDS.size() - 1  # Instant: the play lands at once
	var has_picked: bool = main.hud.has_signal("picked")
	check(has_picked, "picker main: Hud has signal picked")
	for sd in [7, 3]:
		main._start_game(sd)
		var o := _offer(main.game.state)
		check(o.size() == 3, "picker main fixture: seed %d offers three powers (got %s)" % [sd, o])
		if o.size() < 2:
			continue
		var had: Array = main.game.state.powers.duplicate()
		# clicking Awaken opens the picker and plays nothing
		main._card("awaken")
		check(main._armed == "awaken" and _hd_open(main.hud), "picker main: clicking Awaken opens the picker (seed %d, armed '%s')" % [sd, main._armed])
		check(main.game.log.is_empty() and main.game.state.powers == had, "picker main: clicking Awaken plays nothing yet (seed %d, log %s)" % [sd, main.game.log])
		# the second offer, picked
		if has_picked and main.game.log.is_empty():
			main.hud.emit_signal("picked", o[1])
		await process_frame
		check(main.game.state.powers == had + [o[1]], "picker main: picking %s adds it (seed %d, powers %s, refusal '%s')" % [o[1], sd, main.game.state.powers, main.game.refusal])
		check(main.game.log.size() == 1 and main.game.log[0].get("pick") == o[1], "picker main: the Awaken carries pick %s (seed %d, log %s)" % [o[1], sd, main.game.log])
		var texts: Array = main.effects.get_children().filter(func(n): return n is Label3D and n.get_meta("part", "") == "text").map(func(n): return n.text)
		check("%s awakens" % o[1].capitalize() in texts, "picker main: the effect says '%s awakens' (seed %d, texts %s)" % [o[1].capitalize(), sd, texts])
		check(main._armed == "" and not _hd_open(main.hud), "picker main: a pick closes the picker (seed %d)" % sd)
		main._undo()
		check(main.game.state.powers == had and main.game.log.is_empty(), "picker main: undo takes %s back (seed %d)" % [o[1], sd])
		check(_offer(main.game.state) == o, "picker main: after undo the offer is the same (seed %d)" % sd)
		await _ce_settle()
		# Esc closes the picker, not the game
		main._start_game(sd)
		main._card("awaken")
		main._key(KEY_ESCAPE)
		check(main._armed == "" and not _hd_open(main.hud), "picker main: Esc closes the picker (seed %d)" % sd)
		check(not main.menu.pause_visible(), "picker main: Esc with the picker open doesn't open the pause menu (seed %d)" % sd)
		main.menu.hide_all()
		# key 2 with the picker open picks the second power
		main._start_game(sd)
		main._card("awaken")
		main._key(KEY_2)
		await process_frame
		check(main.game.log.size() == 1 and main.game.log[0].get("pick") == o[1] and main.game.state.powers == had + [o[1]],
			"picker main: key 2 in the picker picks %s (seed %d, log %s)" % [o[1], sd, main.game.log])
		await _ce_settle()
		# keys follow the hand: growth key 2 is Awaken (its picker); after Gather key 1 is the first power
		main._start_game(sd)
		main._key(KEY_2)
		check(main._armed == "awaken" and _hd_open(main.hud) and main.game.log.is_empty(), "picker main: key 2 in the growth phase opens Awaken's picker (seed %d, armed '%s', log %s)" % [sd, main._armed, main.game.log])
		main.menu.hide_all()
		main._start_game(sd, true)  # a playtest: a root by every town, so Tremor has a target
		main._card("gather")
		check(main.game.state.phase == GameState.Phase.POWERS, "picker main fixture: gather (seed %d)" % sd)
		main._key(KEY_1)
		check(main._armed == "tremor", "picker main: after Gather key 1 arms tremor (seed %d, armed '%s')" % [sd, main._armed])
		main._disarm()
		main.menu.hide_all()
		await _ce_settle()
	main._speed = 0
	main.queue_free()
	await process_frame


# --- D2a: three spirits (the trait in the status panel, Aftershock's effect and sound, Moss's
# protected-forest rings, the spirit select panel, main's New game flow) ---

const D2A_SPIRITS := ["moss", "tide", "cairn"]
const D2A_ROW := ["name", "epithet", "trait", "text", "plays"]


## A hand-built map (rows inside an OCEAN ring, all NATURAL, no rivers) in a state on turn 1 with
## no roots, towns or landings, every wave past (as test_rules' _tiny).
func _d2a_tiny(rows: Dictionary) -> GameState:
	var m := MapData.new()
	m.seed = 1
	m.terrain = rows.duplicate()
	for c in rows:
		for n in Hex.neighbors(c):
			if not rows.has(n):
				m.terrain[n] = T.OCEAN
	m.radius = 0
	for c in m.terrain:
		m.radius = maxi(m.radius, Hex.distance(c, Vector2i.ZERO))
		m.surface[c] = MapData.Surface.NATURAL
	m.rivers = MapData.RiverData.new()
	var s := GameState.new()
	s.seed = 1
	s.map = m
	s.turn = 1
	s.next_wave = Rules.WAVES.size()
	return s


func _d2a_has_spirits() -> bool:
	var sp: Variant = (Rules as Script).get_script_constant_map().get("SPIRITS")
	return sp is Dictionary and sp.has("tide") and sp.has("cairn")


func _test_spirits_view(board) -> void:
	_d2a_hud_table()
	_d2a_status()
	_d2a_plan()
	_d2a_sound()
	_d2a_markers(board)
	await _d2a_play(board)


# Hud.SPIRITS: a row per Rules.SPIRITS key with name, epithet, trait, text, plays; the text's
# placeholders take the Rules consts
func _d2a_hud_table() -> void:
	var tab: Variant = (HudR as Script).get_script_constant_map().get("SPIRITS")
	check(tab is Dictionary, "D2a: Hud.SPIRITS is a Dictionary (got %s)" % [tab])
	if not tab is Dictionary:
		return
	var rs: Variant = (Rules as Script).get_script_constant_map().get("SPIRITS")
	var want: Array = rs.keys() if rs is Dictionary else []
	check(tab.keys() == want, "Hud.SPIRITS has one row per Rules.SPIRITS key (got %s, want %s)" % [tab.keys(), want])
	for id in tab:
		var row: Variant = tab[id]
		for k in D2A_ROW:
			check(row is Dictionary and row.get(k) is String and row.get(k) != "", "Hud.SPIRITS.%s.%s is a non-empty String (got %s)" % [id, k, row.get(k) if row is Dictionary else row])
	var consts: Dictionary = (Rules as Script).get_script_constant_map()
	var fill := {"range": consts.get("AFTERSHOCK_RANGE"), "damage": consts.get("AFTERSHOCK_DAMAGE"), "reach": consts.get("RIVER_REACH")}
	var tide: String = str(tab.get("tide", {}).get("text", "")).format(fill)
	var cairn: String = str(tab.get("cairn", {}).get("text", "")).format(fill)
	check("4" in tide and not "{" in tide, "Hud.SPIRITS.tide.text, filled, names reach 4 (got '%s')" % tide)
	check("3" in cairn and "2" in cairn and not "{" in cairn, "Hud.SPIRITS.cairn.text, filled, names range 3 and damage 2 (got '%s')" % cairn)


# the status panel names the trait
func _d2a_status() -> void:
	var traits := {"moss": "Deep roots", "tide": "River reach", "cairn": "Aftershock"}
	for id in traits:
		if id != "moss" and not _d2a_has_spirits():
			check(false, "D2a status: Rules.SPIRITS has %s" % id)
			continue
		var g := Game.new()
		g.start(7, id)
		var hud: Variant = HudR.new()
		hud.show_game(g)
		var text: String = hud._status.text
		check(traits[id] in text, "status panel of a %s game says '%s' (got %s)" % [id, traits[id], text.left(160).replace("\n", " | ")])
		hud.free()


## Meadows (0, 0)..(7, 0) and (2, -1), the root on (2, -1); town 0 at (2, 0) with resolve 2,
## town 1 at (5, 0) (3 away) with resolve 5. Phase POWERS, Tremor owned, energy 10.
func _d2a_shock_state(spirit: String) -> GameState:
	var rows := {Vector2i(2, -1): T.MEADOW}
	for q in 8:
		rows[Vector2i(q, 0)] = T.MEADOW
	var s := _d2a_tiny(rows)
	s.spirit = spirit
	s.roots[Vector2i(2, -1)] = true
	Rules.new_town(s, Vector2i(2, 0))
	Rules.new_town(s, Vector2i(5, 0))
	s.towns[0]["resolve"] = 2
	s.phase = GameState.Phase.POWERS
	s.energy = 10
	s.powers.assign(["tremor"])
	return s


# plan(): a Cairn Tremor that breaks a town lists an "aftershock" at the neighbour's home; Moss doesn't
func _d2a_plan() -> void:
	var E: Variant = load(CE_PATH)
	var a := {"type": "power", "id": "tremor", "target": Vector2i(2, 0)}
	for spirit in ["cairn", "moss"]:
		var s := _d2a_shock_state(spirit)
		var before := s.clone()
		check(Rules.legal(s, a) == "", "aftershock plan fixture (%s): Tremor legal" % spirit)
		Rules.apply(s, a)
		var shocks: Array = E.plan(before, s, a).filter(func(e): return e.get("kind") == "aftershock")
		if spirit == "cairn":
			check(shocks.size() == 1 and shocks[0].get("hex") == Vector2i(5, 0), "plan: a Cairn Tremor breaking town 0 lists one aftershock at town 1's home (5, 0) (got %s)" % [shocks])
		else:
			check(shocks.is_empty(), "plan: the same Tremor under moss lists no aftershock (got %s)" % [shocks])


func _d2a_sound() -> void:
	var S: Variant = load(SND_PATH)
	var e := {"kind": "aftershock", "hex": Vector2i.ZERO, "hexes": [], "text": "", "color": Color.WHITE}
	var got: String = S.for_effect(e)
	check(got == "aftershock", "for_effect aftershock -> aftershock (got '%s')" % got)
	var cues := _snd_cues(S)
	var files: Variant = cues.get("aftershock")
	check(files is Array and not files.is_empty(), "Sound.CUES has aftershock (got %s)" % [files])
	if files is Array:
		for f in files:
			check(f is String and ResourceLoader.exists(f), "Sound.CUES.aftershock: %s exists" % [f])


# markers: a "protected" ring per Moss rooted forest; none for Tide
func _d2a_markers(board) -> void:
	var s: GameState = Rules.new_game(7)
	var keys: Array = s.map.terrain.keys()
	keys.sort()
	var added := 0
	for c in keys:
		if added < 2 and s.map.terrain[c] == T.FOREST and not s.roots.has(c) and not s.map.improvements.has(c):
			s.roots[c] = true
			added += 1
	for c in keys:
		if s.map.terrain[c] == T.MEADOW and not s.roots.has(c):
			s.roots[c] = true  # a rooted meadow: not protected
			break
	var want := s.roots.keys().filter(func(c): return s.map.terrain[c] == T.FOREST).size()
	check(added == 2 and want >= 2, "markers fixture: rooted forests on seed 7 (%d)" % want)
	var R: Script = Rules
	if R.get_script_method_list().any(func(f): return f.name == "protected"):
		check(R.call("protected", s).size() == want, "markers fixture: Rules.protected agrees (%d)" % want)
	var mv = MarkerView.new()
	mv.show_state(s, null, board.terrain)
	var n: int = mv.get_children().filter(func(c): return c.get_meta("part", "") == "protected").size()
	check(n == want, "show_state (moss): one 'protected' part per rooted forest (%d, got %d)" % [want, n])
	var t := s.clone()
	t.spirit = "tide"
	mv.show_state(t, null, board.terrain)
	n = mv.get_children().filter(func(c): return c.get_meta("part", "") == "protected").size()
	check(n == 0, "show_state (tide): no 'protected' parts (got %d)" % n)
	mv.free()


# play(): an aftershock adds parts that free themselves within 2.5 s
func _d2a_play(board) -> void:
	var m := MapData.generate(7, 9)
	board.build(m)
	root.add_child(board)
	await process_frame
	var fx: Variant = _ce_view()
	if fx != null:
		await _ce_settle()
		var e := {"kind": "aftershock", "hex": Vector2i(0, 0), "hexes": [], "text": "", "color": Color("ffb347")}
		fx.play(e, board.terrain, false)
		var parts: Array = fx.get_children().filter(func(c): return c.get_meta("part", "") != "")
		check(not parts.is_empty(), "play aftershock: adds parts tagged 'part' (%d children)" % fx.get_child_count())
		_cast_step(2.6, 0.05)
		await process_frame
		await process_frame
		check(fx.get_child_count() == 0, "play aftershock: nothing left 2.6 s after the play (%d children)" % fx.get_child_count())
		fx.queue_free()
	await _ce_settle()
	root.remove_child(board)


func _d2a_rects(n: Node, out: Array) -> Array:
	for c in n.get_children():
		if c is TextureRect:
			out.append(c)
		_d2a_rects(c, out)
	return out


# the select panel: a card per spirit with its portrait; a click selects; Begin emits begin(spirit); Back
func _test_menu_select() -> void:
	var menu: Variant = load(MENU_PATH).new()
	root.add_child(menu)
	await process_frame
	var ok := true
	for f in ["show_select", "select_visible"]:
		if not menu.has_method(f):
			check(false, "D2a: Menu.%s exists" % f)
			ok = false
	if not menu.has_signal("begin"):
		check(false, "D2a: Menu has signal begin(spirit)")
		ok = false
	for b in ["begin_button", "back_button"]:
		if not menu.get(b) is Button:
			check(false, "D2a: Menu.%s is a Button" % b)
			ok = false
	if not menu.get("spirit_cards") is Dictionary:
		check(false, "D2a: Menu.spirit_cards is a Dictionary (spirit id -> Button)")
		ok = false
	if ok:
		menu.show_select("tide")
		check(menu.select_visible(), "show_select(tide): the select panel is visible")
		check(not menu.main_visible() and not menu.pause_visible(), "show_select(tide): the main and pause panels are hidden")
		check(menu.get("selected") == "tide", "show_select(tide): tide is selected (got %s)" % [menu.get("selected")])
		var cards: Dictionary = menu.spirit_cards
		var ids: Array = cards.keys()
		ids.sort()
		var want := D2A_SPIRITS.duplicate()
		want.sort()
		check(ids == want, "the select panel has a card per spirit (got %s)" % [ids])
		for id in cards:
			check(cards[id] is Button, "spirit card %s is a Button" % id)
			if not cards[id] is Node:
				continue
			var tex: Texture2D = load("res://assets/spirits/%s.png" % id)
			var rects := _d2a_rects(cards[id], [])
			check(rects.any(func(r): return r.texture == tex), "spirit card %s shows its portrait assets/spirits/%s.png (%d TextureRects)" % [id, id, rects.size()])
		if cards.get("cairn") is Button:
			cards.cairn.pressed.emit()
			check(menu.get("selected") == "cairn", "pressing Cairn's card selects cairn (got %s)" % [menu.get("selected")])
		var got := []
		menu.connect("begin", func(sp): got.append(sp))
		menu.begin_button.pressed.emit()
		check(got == ["cairn"], "Begin emits begin(\"cairn\") once (got %s)" % [got])
		menu.back_button.pressed.emit()
		check(menu.main_visible() and not menu.select_visible(), "Back shows the main menu (main %s, select %s)" % [menu.main_visible(), menu.select_visible()])
	menu.queue_free()
	await process_frame


# main: New game opens the select panel; Begin starts that spirit and remembers it; N keeps it; Esc
# on the panel goes back; headless runs start on Moss whatever settings.cfg says
func _test_spirit_main() -> void:
	var orig := ConfigFile.new()
	var had_file := orig.load(SND_SETTINGS) == OK
	var pre := ConfigFile.new()
	pre.load(SND_SETTINGS)
	pre.set_value("game", "spirit", "cairn")  # not tide: begin(tide) must write it
	pre.save(SND_SETTINGS)
	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._speed = HudR.SPEEDS.size() - 1  # Instant
	check(main.get("_spirit") == "moss", "headless: main._spirit is moss though settings.cfg says cairn (got %s)" % [main.get("_spirit")])
	var menu: Variant = main.menu
	var ok: bool = menu.has_method("show_select") and menu.has_method("select_visible") and menu.has_signal("begin")
	check(ok, "D2a main: the Menu has show_select, select_visible and begin")
	if ok:
		check(main.game == null, "spirit main fixture: no game at launch")
		main._new_game()
		await process_frame
		check(menu.select_visible(), "New game opens the select panel")
		check(main.game == null, "New game starts no game before Begin")
		menu.emit_signal("begin", "tide")
		await process_frame
		check(main.game != null and main.game.state.spirit == "tide", "begin(tide) starts a Tide game (spirit %s)" % [main.game.state.spirit if main.game != null else null])
		check(not menu.main_visible() and not menu.pause_visible() and not menu.select_visible(), "begin(tide): every menu is hidden")
		var cf := ConfigFile.new()
		check(cf.load(SND_SETTINGS) == OK and cf.get_value("game", "spirit", "") == "tide", "begin(tide) saves [game] spirit=tide (got %s)" % [cf.get_value("game", "spirit", null)])
		if main.game != null:
			var first: Variant = main.game
			main._key(KEY_N)
			await process_frame
			check(main.game != null and main.game != first and main.game.state.spirit == "tide", "N then starts a new Tide game (spirit %s)" % [main.game.state.spirit if main.game != null else null])
		main._to_menu()
		await process_frame
		main._new_game()
		await process_frame
		check(menu.select_visible() and menu.get("selected") == "tide", "New game again: the panel opens on the last spirit, tide (got %s)" % [menu.get("selected")])
		var esc := InputEventKey.new()
		esc.keycode = KEY_ESCAPE
		esc.pressed = true
		main._unhandled_input(esc)
		check(menu.main_visible() and not menu.select_visible(), "Esc on the select panel returns to the main menu (main %s, select %s)" % [menu.main_visible(), menu.select_visible()])
	if had_file:
		orig.save(SND_SETTINGS)
	elif FileAccess.file_exists(SND_SETTINGS):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SND_SETTINGS))
	main.queue_free()
	await process_frame


# --- D2b: the real starter kits and their three new powers (Thicket, Undertow, Rockslide): cards, effects,
# what lingers, the shaken landing's marker and status line, sounds, each spirit's hand ---

const D2B_NEW := ["thicket", "undertow", "rockslide"]
const D2B_KITS := {"moss": ["overgrow", "thicket"], "tide": ["flood", "undertow"], "cairn": ["tremor", "rockslide"]}
const D2B_ELEMENT := {"thicket": "bloom", "undertow": "water", "rockslide": "stone"}


func _test_starters_view(board) -> void:
	await _d2b_cards()
	_d2b_plan()
	await _d2b_play(board)
	_d2b_linger()
	await _d2b_present(board)
	_d2b_markers(board)
	_d2b_status()
	_d2b_hand()


## A Game whose state and turn-start snapshot are s (on the Game's own map object).
func _d2b_game(s: GameState) -> Game:
	var g := Game.new()
	g.start(0)
	g.state.copy_from(s)
	g.snapshot = g.state.clone()
	return g


## s, phase POWERS with `powers` owned and 10 energy.
func _d2b_ready(s: GameState, powers: Array) -> GameState:
	s.phase = GameState.Phase.POWERS
	s.energy = 10
	s.powers.assign(powers)
	return s


# cards: in IDS and CARDS with their elements; art 528x416; card() fills Undertow's 3 and Rockslide's 1; the text fits
func _d2b_cards() -> void:
	var consts: Dictionary = (HudR as Script).get_script_constant_map()
	var cards: Variant = consts.get("CARDS")
	for id in D2B_NEW:
		check(id in consts.get("IDS", []), "D2b: Hud.IDS has %s (got %s)" % [id, consts.get("IDS")])
		var row: Variant = cards.get(id) if cards is Dictionary else null
		check(row is Dictionary and row.get("element") == D2B_ELEMENT[id], "D2b: Hud.CARDS.%s.element is %s (got %s)" % [id, D2B_ELEMENT[id], row])
		var path := "res://assets/cards/moss/%s.png" % id
		check(ResourceLoader.exists(path), "D2b: %s exists" % path)
		if ResourceLoader.exists(path):
			var sz: Vector2 = (load(path) as Texture2D).get_size()
			check(sz == Vector2(528, 416), "D2b: %s is 528x416 (got %s)" % [path, sz])
	var s: GameState = Rules.new_game(7)
	if _ab_known(HudR, "undertow"):
		var t: String = HudR.card(s, "undertow").text
		check("[b]3 resolve[/b]" in t and not "{" in t, "D2b: Undertow's text names [b]3 resolve[/b] (got '%s')" % t)
	if _ab_known(HudR, "rockslide"):
		var t: String = HudR.card(s, "rockslide").text
		check("[b]1 resolve[/b]" in t and not "{" in t, "D2b: Rockslide's text names [b]1 resolve[/b] (got '%s')" % t)
	if _ab_known(HudR, "thicket"):
		var t: String = HudR.card(s, "thicket").text
		check(t != "" and not "{" in t, "D2b: Thicket's text has no placeholder left (got '%s')" % t)
	var hud = HudR.new()
	root.add_child(hud)
	var g := Game.new()
	g.start(7)
	hud.show_game(g)
	await process_frame
	for id in D2B_NEW:
		var b: Variant = hud.cards.get(id)
		var text: Variant = b.get_node_or_null("Text") if b is Node else null
		check(text is RichTextLabel, "D2b: the %s card has its rules text" % id)
		if text is RichTextLabel:
			check(text.get_content_height() <= text.size.y, "D2b: %s's rules text fits its box (%d > %d)" % [id, text.get_content_height(), text.size.y])
	hud.queue_free()
	await process_frame


## The plan of a legal play on s (applied), or [] (one FAIL) if it isn't legal.
func _d2b_run(s: GameState, a: Dictionary, tag := "D2b") -> Array:
	var why := Rules.legal(s, a)
	check(why == "", "%s: plan fixture: %s is legal (got '%s')" % [tag, a, why])
	if why != "":
		return []
	var before := s.clone()
	Rules.apply(s, a)
	var got: Variant = load(CE_PATH).plan(before, s, a)
	return got if got is Array else []


# plan(): thicket at the target; undertow at the landing, saying "shaken"; rockslide over the hills and the land around
func _d2b_plan() -> void:
	for id in D2B_NEW:
		if not Rules.POWERS.has(id):
			check(false, "D2b plan: Rules.POWERS has %s" % id)
			return
	var th := _d2a_tiny({Vector2i(0, 0): T.FOREST, Vector2i(1, 0): T.MEADOW})
	th.roots[Vector2i(0, 0)] = true
	th.next_wave = Rules.WAVES.size() - 1  # a wave to come: no win
	var got := _d2b_run(_d2b_ready(th, ["thicket"]), {"type": "power", "id": "thicket", "target": Vector2i(1, 0)})
	check(got.size() == 1 and got[0].get("kind") == "thicket" and got[0].get("hex") == Vector2i(1, 0) and got[0].get("color") is Color,
		"D2b: plan of a Thicket on (1, 0) is one 'thicket' entry there (got %s)" % [got])

	var ut := _d2a_tiny({Vector2i(0, 0): T.FOREST, Vector2i(1, 0): T.MEADOW, Vector2i(2, 0): T.MEADOW, Vector2i(3, 0): T.MEADOW})
	ut.roots[Vector2i(0, 0)] = true
	ut.next_wave = Rules.WAVES.size() - 1
	ut.landings.append({"hex": Vector2i(3, 0)})
	got = _d2b_run(_d2b_ready(ut, ["undertow"]), {"type": "power", "id": "undertow", "target": Vector2i(3, 0)})
	var u: Array = got.filter(func(e): return e.get("kind") == "undertow")
	check(u.size() == 1 and u[0].get("hex") == Vector2i(3, 0), "D2b: plan of an Undertow lists one 'undertow' entry at the landing (3, 0) (got %s)" % [got])
	var said := got.any(func(e): return e.get("hex") == Vector2i(3, 0) and e.get("text") == "shaken" and e.get("kind") in ["undertow", "text"])
	check(said, "D2b: the Undertow's plan says 'shaken' at the landing (got %s)" % [got])
	check(not got.any(func(e): return str(e.get("text")).begins_with("−")), "D2b: an Undertow costs no town resolve in its plan (got %s)" % [got])

	# rockslide on hills (1, 0), every neighbour land; town 0 at (3, -1) owns a farm on (2, 0)
	var rows := {Vector2i(1, 0): T.HILLS, Vector2i(3, -1): T.MEADOW}
	for n in Hex.neighbors(Vector2i(1, 0)):
		rows[n] = T.MEADOW
	rows[Vector2i(0, 0)] = T.FOREST
	var rs := _d2a_tiny(rows)
	rs.roots[Vector2i(0, 0)] = true
	Rules.new_town(rs, Vector2i(3, -1))
	rs.map.set_improvement(Vector2i(2, 0), MapData.Improvement.new(MapData.Kind.FARM, MapData.State.COMPLETE))
	rs.owner[Vector2i(2, 0)] = 0
	rs.worked[Vector2i(2, 0)] = 0
	var hexes: Array = [Vector2i(1, 0)] + Hex.neighbors(Vector2i(1, 0))
	hexes.sort()
	got = _d2b_run(_d2b_ready(rs, ["rockslide"]), {"type": "power", "id": "rockslide", "target": Vector2i(1, 0)})
	var first: Variant = got[0] if not got.is_empty() else {}
	check(first is Dictionary and first.get("kind") == "rockslide" and first.get("hex") == Vector2i(1, 0) and first.get("hexes") == hexes,
		"D2b: a Rockslide's plan starts with 'rockslide' at (1, 0) over it and its land neighbours %s (got %s)" % [hexes, got])
	var loss: Array = got.filter(func(e): return e.get("kind") == "text" and e.get("text") == "−1" and e.get("hex") == Vector2i(3, -1))
	check(loss.size() == 1, "D2b: a Rockslide's plan shows '−1' once at the town that lost a field (got %s)" % [got])


# play(): each new kind adds its own tagged parts besides one flash, no SphereMesh; nothing after 2.6 s; Rockslide shakes
# the camera unless Reduced motion
func _d2b_play(board) -> void:
	var m := MapData.generate(7, 9)
	board.build(m)
	root.add_child(board)
	await process_frame
	var fx: Variant = _ce_view()
	if fx != null:
		var tm = board.terrain
		var flat := _lv_flat(tm, m)
		var c: Vector2i = flat[0] if not flat.is_empty() else Vector2i.ZERO
		for kind in D2B_NEW:
			await _ce_settle()
			fx.play(_ce_entry(kind, c), tm, false)
			var tagged: Array = fx.get_children().filter(func(n): return n.get_meta("part", "") != "")
			var own: Array = tagged.filter(func(n): return n.get_meta("part", "") != "flash")
			check(not own.is_empty(), "D2b: play %s adds its own tagged parts besides the flash (parts %s)" % [kind, tagged.map(func(n): return n.get_meta("part", ""))])
			check(_cast_parts(fx, "flash").size() == 1, "D2b: play %s casts one flash (%d)" % [kind, _cast_parts(fx, "flash").size()])
			var balls := _rf_tree(fx).filter(func(n): return n is CPUParticles3D and n.mesh is SphereMesh)
			check(balls.is_empty(), "D2b: play %s uses no SphereMesh particles (%d)" % [kind, balls.size()])
			_cast_step(2.6, 0.05)
			await process_frame
			await process_frame
			check(fx.get_child_count() == 0, "D2b: play %s leaves nothing 2.6 s after the play (%d children)" % [kind, fx.get_child_count()])
		await _ce_settle()
		var cam := Camera3D.new()
		root.add_child(cam)
		fx.cam = cam
		fx.play(_ce_entry("rockslide", c), tm, false)
		check(_ce_moved(cam), "D2b: a Rockslide shakes the camera")
		await _ce_settle()
		fx.play(_ce_entry("rockslide", c), tm, true)
		var still := true
		for i in 40:
			for tw in get_processed_tweens():
				tw.custom_step(0.01)
			still = still and cam.h_offset == 0.0 and cam.v_offset == 0.0
		check(still, "D2b: under Reduced motion a Rockslide leaves the camera still")
		await _ce_settle()
		fx.cam = null
		cam.queue_free()
		fx.queue_free()
	await _ce_settle()
	root.remove_child(board)


## Town 0 at (0, 0) MEADOW; (1, 0) MEADOW and (-1, 0) FOREST beside it; the only root on (0, -1) FOREST; (1, -1) HILLS.
## Phase POWERS, Thicket and Rockslide owned, energy 10.
func _d2b_linger_state() -> GameState:
	var s := _d2a_tiny({Vector2i(0, 0): T.MEADOW, Vector2i(1, 0): T.MEADOW, Vector2i(-1, 0): T.FOREST,
		Vector2i(0, -1): T.FOREST, Vector2i(1, -1): T.HILLS})
	Rules.new_town(s, Vector2i(0, 0))
	s.roots[Vector2i(0, -1)] = true
	return _d2b_ready(s, ["thicket", "rockslide"])


## EffectsView.linger(...)[key], or [Vector2i(9999, 9999)] if it isn't an Array (so "empty" and "equal" checks fail too).
func _d2b_lg(s: GameState, log: Array, step: int, resolving: bool, key: String) -> Array:
	var got: Variant = load(CE_PATH).linger(s, log, step, resolving)
	var v: Variant = got.get(key) if got is Dictionary else null
	return v if v is Array else [Vector2i(9999, 9999)]


# linger(): "thicket" from s.thickets (it outlasts the turn's log), gone once it expires; "rockslide" from landed plays
func _d2b_linger() -> void:
	if not Rules.POWERS.has("thicket") or not Rules.POWERS.has("rockslide"):
		check(false, "D2b linger: Rules.POWERS has thicket and rockslide")
		return
	var g := _d2b_game(_d2b_linger_state())
	var th := Vector2i(1, 0)
	var hl := Vector2i(1, -1)
	check(_d2b_lg(g.state, g.log, 0, false, "thicket").is_empty(), "D2b: linger has an empty 'thicket' before any Thicket")
	check(g.act({"type": "power", "id": "thicket", "target": th}), "D2b linger fixture: Thicket (%s)" % g.refusal)
	check(_d2b_lg(g.state, g.log, 0, false, "thicket") == [th], "D2b: linger 'thicket' is [%s] after a Thicket (got %s)" % [th, _d2b_lg(g.state, g.log, 0, false, "thicket")])
	check(_d2b_lg(g.state, [], 0, false, "thicket") == [th], "D2b: linger 'thicket' comes from the state, not the log (got %s)" % [_d2b_lg(g.state, [], 0, false, "thicket")])
	check(g.act({"type": "power", "id": "rockslide", "target": hl}), "D2b linger fixture: Rockslide (%s)" % g.refusal)
	check(_d2b_lg(g.state, g.log, 0, false, "rockslide") == [hl], "D2b: linger 'rockslide' is [%s] from the landed play (got %s)" % [hl, _d2b_lg(g.state, g.log, 0, false, "rockslide")])
	check(_d2b_lg(g.state, g.log.slice(0, 1), 0, false, "rockslide").is_empty(), "D2b: a Rockslide not landed yet lingers nowhere")
	check(g.end_turn(), "D2b linger fixture: End turn 1")
	check(_d2b_lg(g.state, g.log, 0, false, "thicket") == [th], "D2b: after End turn the thicket still lingers (got %s)" % [_d2b_lg(g.state, g.log, 0, false, "thicket")])
	check(_d2b_lg(g.state, g.log, 0, false, "rockslide").is_empty(), "D2b: after End turn the Rockslide's rubble is gone (got %s)" % [_d2b_lg(g.state, g.log, 0, false, "rockslide")])
	check(g.act({"type": "growth", "option": "gather"}) and g.end_turn(), "D2b linger fixture: Gather, End turn 2")
	check(_d2b_lg(g.state, g.log, 0, false, "thicket").is_empty(), "D2b: once the thicket expires it lingers no more (got %s)" % [_d2b_lg(g.state, g.log, 0, false, "thicket")])


# present(): one bramble part per thicket and one rubble part per rockslide; kept by a repeat; they survive skipped
# tweens; gone from d, they fade then free; clear empties them
func _d2b_present(board) -> void:
	var m := MapData.generate(7, 9)
	board.build(m)
	root.add_child(board)
	await process_frame
	var tm = board.terrain
	var flat := _lv_flat(tm, m)
	var lv: Variant = _lv_new() if flat.size() >= 2 else null
	if lv != null:
		var c: Vector2i = flat[0]
		var h: Vector2i = flat[flat.size() - 1]
		var d := {"thicket": [c], "rockslide": [h]}
		lv.present(d, tm, false)
		var br := _cast_parts(lv, "thicket")
		var rb := _cast_parts(lv, "rockslide")
		check(br.size() == 1 and _lv_at(br[0], c), "D2b: present builds one 'thicket' part, meta hex %s (%d)" % [c, br.size()])
		check(rb.size() == 1 and _lv_at(rb[0], h), "D2b: present builds one 'rockslide' part, meta hex %s (%d)" % [h, rb.size()])
		if br.size() == 1 and rb.size() == 1:
			var n: int = lv.get_child_count()
			lv.present(d.duplicate(true), tm, false)
			check(lv.get_child_count() == n and _cast_parts(lv, "thicket") == br, "D2b: the same thicket and rockslide again add nothing")
			await process_frame
			for tw in get_processed_tweens():
				tw.custom_step(60.0)
			await process_frame
			await process_frame
			check(is_instance_valid(br[0]) and _lv_visible_geo(br[0]) > 0, "D2b: the brambles stay and show after tweens stepped 60 s")
			check(is_instance_valid(rb[0]) and _lv_visible_geo(rb[0]) > 0, "D2b: the rubble stays and shows after tweens stepped 60 s")
			lv.present({"rockslide": [h]}, tm, false)
			check(is_instance_valid(br[0]) and br[0].get_parent() == lv, "D2b: brambles no longer in d fade first (still there at once)")
			await _ce_settle()
			check(_cast_parts(lv, "thicket").is_empty(), "D2b: without the thicket its brambles are freed after their tweens")
			check(_cast_parts(lv, "rockslide") == rb, "D2b: without the thicket the rubble stays")
			lv.present({}, tm, false)
			await _ce_settle()
			check(_cast_parts(lv, "rockslide").is_empty(), "D2b: without the Rockslide its rubble is freed after its tweens")
		lv.present(d, tm, false)
		lv.clear()
		await process_frame
		check(lv.get_child_count() == 0, "D2b: clear() leaves no brambles or rubble (%d children)" % lv.get_child_count())
		lv.queue_free()
	await _ce_settle()
	root.remove_child(board)


# markers: a shaken landing is labelled "shaken landing", in sea blue; a plain one "landing"
func _d2b_markers(board) -> void:
	var s: GameState = Rules.new_game(7)
	var plain: Vector2i = s.landings[0].hex
	var keys: Array = s.map.terrain.keys()
	keys.sort()
	var other: Variant = null
	for c in keys:
		if c != plain and Rules.legal_landing(s, c) and Hex.distance(c, plain) >= 3:
			other = c
			break
	check(other != null, "D2b markers fixture: a second landing hex on seed 7")
	if other == null:
		return
	s.landings.append({"hex": other, "resolve": 3})
	var mv = MarkerView.new()
	mv.show_state(s, null, board.terrain)
	var labels: Array = mv.get_children().filter(func(n): return n is Label3D)
	var shaken := labels.filter(func(l): return l.text == "shaken landing")
	var land := labels.filter(func(l): return l.text == "landing")
	check(shaken.size() == 1, "D2b: a shaken landing is labelled 'shaken landing' once (labels %s)" % [labels.map(func(l): return l.text)])
	check(land.size() == 1, "D2b: the plain landing keeps its 'landing' label (labels %s)" % [labels.map(func(l): return l.text)])
	if shaken.size() == 1:
		var col: Color = shaken[0].modulate
		check(col.b > col.r and col.b > 0.5, "D2b: the 'shaken landing' label is sea blue (got %s)" % col)
	mv.free()


# the status panel marks a shaken landing "(shaken)"
func _d2b_status() -> void:
	var g := Game.new()
	g.start(7)
	var hud: Variant = HudR.new()
	hud.show_game(g)
	check("Settlers land" in hud._status.text and not "(shaken)" in hud._status.text, "D2b status fixture: a plain landing shows no '(shaken)'")
	g.state.landings[0]["resolve"] = 3
	hud.show_game(g)
	var line: Array = Array(hud._status.text.split("\n")).filter(func(x): return "Settlers land" in x)
	check(line.size() == 1 and "(shaken)" in line[0], "D2b: the status line of a shaken landing says '(shaken)' (got %s)" % [line])
	hud.free()


# each spirit's hand after Gather is its kit
func _d2b_hand() -> void:
	for id in D2B_KITS:
		var g := Game.new()
		g.start(7, id)
		check(g.act({"type": "growth", "option": "gather"}), "D2b hand fixture: Gather (%s)" % id)
		check(HudR.hand(g.state) == D2B_KITS[id], "D2b: a fresh %s game's hand after Gather is %s (got %s)" % [id, D2B_KITS[id], HudR.hand(g.state)])


# --- D3: each spirit's card art (assets/cards/<spirit>/<id>.png) and final portraits ---

func _test_spirit_art() -> void:
	_d3_files()
	_d3_hud()
	_d3_hud_reused()
	_d3_portraits()


# every spirit x every card: 528x416 with mipmaps, the three spirits' art differ; no flat art left
func _d3_files() -> void:
	for id in HudR.IDS:
		var bytes := {}
		for sp in D2A_SPIRITS:
			var path := "res://assets/cards/%s/%s.png" % [sp, id]
			check(ResourceLoader.exists(path), "D3: %s exists" % path)
			if ResourceLoader.exists(path):
				var tex: Texture2D = load(path)
				check(tex != null and tex.get_size() == Vector2(528, 416), "D3: %s is 528x416 (got %s)" % [path, tex.get_size() if tex else null])
			var imp := FileAccess.get_file_as_string(path + ".import")
			check("mipmaps/generate=true" in imp, "D3: %s.import has mipmaps/generate=true" % path)
			bytes[sp] = FileAccess.get_file_as_bytes(path)
		check(not bytes.moss.is_empty() and bytes.moss != bytes.tide and bytes.moss != bytes.cairn and bytes.tide != bytes.cairn,
			"D3: %s's moss, tide and cairn art differ byte for byte (sizes %s)" % [id, D2A_SPIRITS.map(func(sp): return bytes[sp].size())])
		var flat := "res://assets/cards/%s.png" % id
		check(not FileAccess.file_exists(flat), "D3: the flat %s is gone" % flat)


# a Tide and a Cairn game: the hand's art and the enlarged card's art are that spirit's
func _d3_hud() -> void:
	for sp in ["tide", "cairn"]:
		var hud: Variant = HudR.new()
		var g := Game.new()
		g.start(7, sp)
		check(g.state.spirit == sp, "D3 fixture: a %s game (got %s)" % [sp, g.state.spirit])
		hud.show_game(g)
		for id in HudR.IDS:
			var art := (hud.cards[id] as Button).get_node_or_null("Art") as TextureRect
			var want := "res://assets/cards/%s/%s.png" % [sp, id]
			check(art != null and art.texture != null and art.texture == load(want), "D3: %s game: hand card %s art is %s (got %s)"
				% [sp, id, want, art.texture.resource_path if art != null and art.texture != null else null])
		for id in ["tremor", "flood"]:
			hud.hover(id)
			var zart := hud._zoom.get_node_or_null("Art") as TextureRect  # built on the first hover
			var want := "res://assets/cards/%s/%s.png" % [sp, id]
			check(zart != null and zart.texture != null and zart.texture == load(want), "D3: %s game: the enlarged %s shows %s (got %s)"
				% [sp, id, want, zart.texture.resource_path if zart != null and zart.texture != null else null])
		hud.free()


# review: one HUD across games of each spirit (as main reuses it): the hand, the zoom and Awaken's
# picker show the current game's spirit, never the last one's
func _d3_hud_reused() -> void:
	var hud: Variant = HudR.new()
	for sp in D2A_SPIRITS + Rules.A.EXTRA.keys():
		var figure: String = Rules.A.EXTRA.get(sp, {}).get("requires", sp)
		var g := Game.new()
		g.start(7, sp, {"balance": 2, "level": 0, "relics": ["Amber", "Wind Seed"],
			"faction": "Homesteaders", "forecast": false} if sp in Rules.A.EXTRA else {})
		g.act({"type": "growth", "option": "gather"})
		g.state.phase = GameState.Phase.GROWTH  # back to growth with every power but mist: Awaken offers mist only
		g.state.powers.assign(Rules.POWERS.keys().filter(func(p): return p != "mist"))
		hud.show_game(g)
		var hand := (hud.cards["flood"] as Button).get_node("Art") as TextureRect
		check(hand.texture == load("res://assets/cards/%s/flood.png" % figure), "D3 review: reused HUD, %s game: hand art is %s's" % [sp, figure])
		hud.hover("flood")
		var zart := hud._zoom.get_node_or_null("Art") as TextureRect
		check(zart != null and zart.texture == load("res://assets/cards/%s/flood.png" % figure), "D3 review: reused HUD, %s game: zoom art is %s's" % [sp, figure])
		hud.hover("")
		hud.set_armed("awaken")
		var faces: Array = hud._picker_row.get_children()
		var part: Variant = faces[0].get_node_or_null("Art") if faces.size() == 1 else null
		check(part != null and part.texture == load("res://assets/cards/%s/mist.png" % figure),
			"D3 review: reused HUD, %s game: Awaken's picker shows %s's mist (got %s)" % [sp, figure, part.texture.resource_path if part != null and part.texture != null else faces.size()])
		hud.set_armed("")
	hud.free()


# the spirit-select portraits: 720x400, three different images
func _d3_portraits() -> void:
	var bytes := {}
	for sp in D2A_SPIRITS:
		var path := "res://assets/spirits/%s.png" % sp
		check(ResourceLoader.exists(path), "D3: %s exists" % path)
		if ResourceLoader.exists(path):
			var sz: Vector2 = (load(path) as Texture2D).get_size()
			check(sz == Vector2(720, 400), "D3: %s is 720x400 (got %s)" % [path, sz])
		bytes[sp] = FileAccess.get_file_as_bytes(path)
	check(not bytes.moss.is_empty() and bytes.moss != bytes.tide and bytes.moss != bytes.cairn and bytes.tide != bytes.cairn,
		"D3: the moss, tide and cairn portraits differ byte for byte")


# --- D4: Wisp, Dread, Regrow and Windseed: cards, plan, play, Wisp's target labels (research/plans/draft-d4.md) ---
# (each card's art for all three spirits: D3's loops over Hud.IDS; each kind's cue: SND_EFFECT)

const D4_NEW := ["wisp", "dread", "regrow", "windseed"]


func _test_d4_view(board) -> void:
	await _d4_cards()
	_d4_plan()
	await _d4_play(board)
	await _d4_play_short(board)
	_d4_markers(board)


# cards: in IDS and CARDS with their elements; Dread's number filled from DREAD_AT; the text fits
func _d4_cards() -> void:
	var consts: Dictionary = (HudR as Script).get_script_constant_map()
	var cards: Variant = consts.get("CARDS")
	for id in D4_NEW:
		check(id in consts.get("IDS", []), "D4: Hud.IDS has %s (got %s)" % [id, consts.get("IDS")])
		var row: Variant = cards.get(id) if cards is Dictionary else null
		check(row is Dictionary and row.get("element") == CA_ELEMENT[id], "D4: Hud.CARDS.%s.element is %s (got %s)" % [id, CA_ELEMENT[id], row])
	var s: GameState = Rules.new_game(7)
	if _ab_known(HudR, "dread"):
		var n: Variant = (Rules as Script).get_script_constant_map().get("DREAD_AT")
		var t: String = HudR.card(s, "dread").text
		check(n == 3 and ("[b]%s resolve[/b]" % n) in t and not "{" in t, "D4: Dread's text names [b]DREAD_AT resolve[/b], DREAD_AT 3 (DREAD_AT %s, got '%s')" % [n, t])
	for id in D4_NEW:
		if _ab_known(HudR, id):
			var c: Dictionary = HudR.card(s, id)
			check(not "{" in c.text and not "{" in c.type, "D4: card(s, %s) has no placeholder left (got '%s', '%s')" % [id, c.type, c.text])
	var hud = HudR.new()
	root.add_child(hud)
	var g := Game.new()
	g.start(7)
	hud.show_game(g)
	await process_frame
	for id in D4_NEW:
		var b: Variant = hud.cards.get(id)
		var text: Variant = b.get_node_or_null("Text") if b is Node else null
		check(text is RichTextLabel, "D4: the %s card has its rules text" % id)
		if text is RichTextLabel:
			check(text.get_content_height() <= text.size.y, "D4: %s's rules text fits its box (%d > %d)" % [id, text.get_content_height(), text.size.y])
	hud.queue_free()
	await process_frame


## Entry e marks hex c: its hex is c, or its hexes are [c].
func _d4_at(e: Dictionary, c: Vector2i) -> bool:
	return e.get("hex") == c or e.get("hexes") == [c]


# plan(): wisp over the old target and the new one, "follows"; dread at the town, "flees"; regrow over the regrown hexes,
# sorted, no text; windseed at the target, no text
func _d4_plan() -> void:
	for id in D4_NEW:
		if not Rules.POWERS.has(id):
			check(false, "D4: plan: Rules.POWERS has %s" % id)
			return
	# wisp: town 0 at (2, 0) farms (2, -1) next; Wisp leads it to (1, 0)
	var w := _d2a_tiny({Vector2i(0, 0): T.FOREST, Vector2i(1, 0): T.MEADOW, Vector2i(2, 0): T.MEADOW, Vector2i(2, -1): T.MEADOW})
	w.roots[Vector2i(0, 0)] = true
	Rules.new_town(w, Vector2i(2, 0))
	w.towns[0]["intent"] = {"kind": Rules.FARM, "target": Vector2i(2, -1)}
	var got := _d2b_run(_d2b_ready(w, ["wisp"]), {"type": "power", "id": "wisp", "target": Vector2i(1, 0)}, "D4")
	var e: Array = got.filter(func(x): return x.get("kind") == "wisp")
	check(e.size() == 1 and e[0].get("hexes") == [Vector2i(2, -1), Vector2i(1, 0)] and e[0].get("color") is Color,
		"D4: plan of a Wisp is one 'wisp' entry over the old target (2, -1) then the new (1, 0) (got %s)" % [got])
	check(got.any(func(x): return x.get("text") == "follows" and x.get("kind") in ["wisp", "text"]), "D4: the Wisp's plan says 'follows' (got %s)" % [got])
	check(not got.any(func(x): return str(x.get("text")).begins_with("−")), "D4: a Wisp costs no town resolve in its plan (got %s)" % [got])

	# dread: town 0 at (1, 0), resolve 3
	var d := _d2a_tiny({Vector2i(0, 0): T.FOREST, Vector2i(1, 0): T.MEADOW})
	d.roots[Vector2i(0, 0)] = true
	d.next_wave = Rules.WAVES.size() - 1  # a wave to come: no win
	Rules.new_town(d, Vector2i(1, 0))
	d.towns[0]["resolve"] = 3
	got = _d2b_run(_d2b_ready(d, ["dread"]), {"type": "power", "id": "dread", "target": Vector2i(1, 0)}, "D4")
	e = got.filter(func(x): return x.get("kind") == "dread")
	check(e.size() == 1 and _d4_at(e[0], Vector2i(1, 0)) and e[0].get("color") is Color, "D4: plan of a Dread is one 'dread' entry at the town (1, 0) (got %s)" % [got])
	check(got.any(func(x): return x.get("text") == "flees" and x.get("kind") in ["dread", "text"]), "D4: the Dread's plan says 'flees' (got %s)" % [got])
	check(got.any(func(x): return x.get("kind") == "text" and x.get("text") == "Town 0 leaves!"), "D4: the Dread's plan shows 'Town 0 leaves!' (got %s)" % [got])

	# regrow: scars on (1, 0) and its neighbour (2, 0), and on (3, 0) beside (2, 0) only; spare meadows so the scars don't lose
	var rows := {Vector2i(0, 0): T.FOREST, Vector2i(1, 0): T.MEADOW, Vector2i(2, 0): T.MEADOW, Vector2i(1, 1): T.MEADOW, Vector2i(3, 0): T.MEADOW}
	for q in range(-7, -4):
		for r in [0, 1]:
			rows[Vector2i(q, r)] = T.MEADOW
	var rg := _d2a_tiny(rows)
	rg.roots[Vector2i(0, 0)] = true
	for c in [Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0)]:
		rg.map.surface[c] = MapData.Surface.SCARRED
	got = _d2b_run(_d2b_ready(rg, ["regrow"]), {"type": "power", "id": "regrow", "target": Vector2i(1, 0)}, "D4")
	e = got.filter(func(x): return x.get("kind") == "regrow")
	check(e.size() == 1 and e[0].get("hexes") == [Vector2i(1, 0), Vector2i(2, 0)] and e[0].get("text") == "" and e[0].get("color") is Color,
		"D4: plan of a Regrow is one 'regrow' entry over the regrown (1, 0), (2, 0), sorted, with no text (got %s)" % [got])
	check(not got.any(func(x): return str(x.get("text")).begins_with("−")), "D4: a Regrow costs no town resolve in its plan (got %s)" % [got])

	# windseed: a root on (1, 0)
	var ws := _d2a_tiny({Vector2i(0, 0): T.FOREST, Vector2i(1, 0): T.MEADOW})
	ws.roots[Vector2i(0, 0)] = true
	got = _d2b_run(_d2b_ready(ws, ["windseed"]), {"type": "power", "id": "windseed", "target": Vector2i(1, 0)}, "D4")
	e = got.filter(func(x): return x.get("kind") == "windseed")
	check(e.size() == 1 and _d4_at(e[0], Vector2i(1, 0)) and e[0].get("text") == "" and e[0].get("color") is Color,
		"D4: plan of a Windseed is one 'windseed' entry at the target (1, 0), no text (got %s)" % [got])


# play(): each new kind adds its own tagged parts besides one flash, no SphereMesh; nothing after 2.6 s
func _d4_play(board) -> void:
	var m := MapData.generate(7, 9)
	board.build(m)
	root.add_child(board)
	await process_frame
	var fx: Variant = _ce_view()
	if fx != null:
		var tm = board.terrain
		var flat := _lv_flat(tm, m)
		var c: Vector2i = flat[0] if not flat.is_empty() else Vector2i.ZERO
		for kind in D4_NEW:
			await _ce_settle()
			fx.play(_ce_entry(kind, c), tm, false)
			var tagged: Array = fx.get_children().filter(func(n): return n.get_meta("part", "") != "")
			var own: Array = tagged.filter(func(n): return n.get_meta("part", "") != "flash")
			check(not own.is_empty(), "D4: play %s adds its own tagged parts besides the flash (parts %s)" % [kind, tagged.map(func(n): return n.get_meta("part", ""))])
			check(_cast_parts(fx, "flash").size() == 1, "D4: play %s casts one flash (%d)" % [kind, _cast_parts(fx, "flash").size()])
			var balls := _rf_tree(fx).filter(func(n): return n is CPUParticles3D and n.mesh is SphereMesh)
			check(balls.is_empty(), "D4: play %s uses no SphereMesh particles (%d)" % [kind, balls.size()])
			_cast_step(2.6, 0.05)
			await process_frame
			await process_frame
			check(fx.get_child_count() == 0, "D4: play %s leaves nothing 2.6 s after the play (%d children)" % [kind, fx.get_child_count()])
		fx.queue_free()
	await _ce_settle()
	root.remove_child(board)


# review: a Wisp entry with no old target (hexes empty) still plays, from and to its hex
func _d4_play_short(board) -> void:
	var m := MapData.generate(7, 9)
	board.build(m)
	root.add_child(board)
	await process_frame
	var fx: Variant = _ce_view()
	if fx != null:
		var e := _ce_entry("wisp", Vector2i.ZERO)
		e.hexes = []
		fx.play(e, board.terrain, false)
		check(fx.get_children().any(func(n): return n.get_meta("part", "") == "wisp"), "D4 review: a Wisp entry with empty hexes still plays its light")
		_cast_step(2.6, 0.05)
		await process_frame
		await process_frame
		check(fx.get_child_count() == 0, "D4 review: ...and leaves nothing after 2.6 s (%d)" % fx.get_child_count())
		fx.queue_free()
	await _ce_settle()
	root.remove_child(board)


# Wisp's targets: show_targets(hexes, terrain, names) labels each ring with its name ("town N"); without names, no labels
func _d4_markers(board) -> void:
	var takes := (MarkerView as Script).get_script_method_list().any(func(f): return f.name == "show_targets" and f.args.size() >= 3)
	check(takes, "D4: MarkerView.show_targets(hexes, terrain, names) takes the names")
	var a := Vector2i(0, 0)
	var b := Vector2i(2, 0)
	var hexes: Array[Vector2i] = [a, b]
	var mv = MarkerView.new()
	mv.show_targets(hexes, board.terrain)
	var labels: Array = mv.get_children().filter(func(n): return n is Label3D)
	var rings: Array = mv.get_children().filter(func(n): return n is MeshInstance3D)
	check(labels.is_empty() and rings.size() == 2, "D4: show_targets without names: two rings, no labels (labels %d, rings %d)" % [labels.size(), rings.size()])
	mv.clear()
	if takes:
		mv.call("show_targets", hexes, board.terrain, {a: "town 0", b: "town 1"})
		labels = mv.get_children().filter(func(n): return n is Label3D)
		rings = mv.get_children().filter(func(n): return n is MeshInstance3D)
		var texts: Array = labels.map(func(l): return l.text)
		texts.sort()
		check(texts == ["town 0", "town 1"], "D4: show_targets with names labels the rings 'town 0' and 'town 1' (got %s)" % [texts])
		check(rings.size() == 2, "D4: show_targets with names still draws two rings (%d)" % rings.size())
		for l in labels:
			var want: Vector2i = a if l.text == "town 0" else b
			var other: Vector2i = b if want == a else a
			var p := Vector2(l.position.x, l.position.z)
			var pw := Vector2(Hex.to_world(want).x, Hex.to_world(want).z)
			var po := Vector2(Hex.to_world(other).x, Hex.to_world(other).z)
			check(p.distance_to(pw) < p.distance_to(po), "D4: the '%s' label sits over its ring %s (at %s)" % [l.text, want, l.position])
	mv.free()


# --- D5: Quake, Squall, Wellspring: cards, art, plan, play; difficulty on the select panel (research/plans/draft-d5.md) ---
# (each kind's cue: SND_EFFECT; the card table: AB_IDS, CA_ELEMENT, D1B_SNAP)

const D5_NEW := ["quake", "squall", "wellspring"]
const D5_TYPE := {"quake": "ANY LAND", "squall": "A LANDING", "wellspring": "A ROOT BY A RIVER"}
const D5_DIFFICULTIES := ["easy", "medium", "tricky"]


func _test_d5_view(board) -> void:
	await _d5_cards()
	_d5_art()
	_d5_plan()
	await _d5_play(board)
	await _d5_play_short(board)
	_d5_review()
	await _d5_difficulty()


# cards: in IDS and CARDS with their elements and type lines; card() fills Quake's and Wellspring's numbers; no placeholder left
# in any card; the text fits
func _d5_cards() -> void:
	var consts: Dictionary = (HudR as Script).get_script_constant_map()
	var cards: Variant = consts.get("CARDS")
	for id in D5_NEW:
		check(id in consts.get("IDS", []), "D5: Hud.IDS has %s (got %s)" % [id, consts.get("IDS")])
		var row: Variant = cards.get(id) if cards is Dictionary else null
		check(row is Dictionary and row.get("element") == CA_ELEMENT[id], "D5: Hud.CARDS.%s.element is %s (got %s)" % [id, CA_ELEMENT[id], row])
	var s: GameState = Rules.new_game(7)
	var rc: Dictionary = (Rules as Script).get_script_constant_map()
	for id in D5_NEW:
		if _ab_known(HudR, id):
			var c: Dictionary = HudR.card(s, id)
			check(D5_TYPE[id] in c.type, "D5: %s's type line has '%s' (got '%s')" % [id, D5_TYPE[id], c.type])
	if _ab_known(HudR, "quake"):
		var t: String = HudR.card(s, "quake").text
		var r: Variant = rc.get("QUAKE_RANGE")
		check(r == 2 and ("[b]%s[/b]" % r) in t and "1 resolve" in t, "D5: Quake's text names QUAKE_RANGE (2) and '1 resolve' (QUAKE_RANGE %s, got '%s')" % [r, t])
	if _ab_known(HudR, "wellspring"):
		var t: String = HudR.card(s, "wellspring").text
		check("3 energy" in t and "Once a turn" in t, "D5: Wellspring's text names '3 energy' and 'Once a turn' (got '%s')" % t)
	for id in consts.get("IDS", []):
		if _ab_known(HudR, id):
			var c: Dictionary = HudR.card(s, id)
			check(not "{" in c.text and not "{" in c.type, "D5: card(s, %s) has no placeholder left (got '%s', '%s')" % [id, c.type, c.text])
	var hud = HudR.new()
	root.add_child(hud)
	var g := Game.new()
	g.start(7)
	hud.show_game(g)
	await process_frame
	for id in D5_NEW:
		var b: Variant = hud.cards.get(id)
		var text: Variant = b.get_node_or_null("Text") if b is Node else null
		check(text is RichTextLabel, "D5: the %s card has its rules text" % id)
		if text is RichTextLabel:
			check(text.get_content_height() <= text.size.y, "D5: %s's rules text fits its box (%d > %d)" % [id, text.get_content_height(), text.size.y])
	hud.queue_free()
	await process_frame


# art: each new card for each spirit, 528x416, mipmaps on
func _d5_art() -> void:
	for id in D5_NEW:
		for sp in D2A_SPIRITS:
			var path := "res://assets/cards/%s/%s.png" % [sp, id]
			check(ResourceLoader.exists(path), "D5: %s exists" % path)
			if ResourceLoader.exists(path):
				var tex: Texture2D = load(path)
				check(tex != null and tex.get_size() == Vector2(528, 416), "D5: %s is 528x416 (got %s)" % [path, tex.get_size() if tex else null])
			var imp := FileAccess.get_file_as_string(path + ".import")
			check("mipmaps/generate=true" in imp, "D5: %s.import has mipmaps/generate=true" % path)


# plan(): quake at the target over the hit towns' homes in id order; squall from the old landing hex to the new, "blown away";
# wellspring at the root, "+3 energy"
func _d5_plan() -> void:
	for id in D5_NEW:
		if not Rules.POWERS.has(id):
			check(false, "D5: plan: Rules.POWERS has %s" % id)
			return
	# quake on (1, 0): town 0 at (3, 0) and town 1 at (-1, 0), both 2 away, are hit; town 2 at (4, 0), 3 away, isn't
	var rows := {}
	for q in range(-2, 5):
		rows[Vector2i(q, 0)] = T.MEADOW
	rows[Vector2i(0, 0)] = T.FOREST
	var qk := _d2a_tiny(rows)
	qk.roots[Vector2i(0, 0)] = true
	for h in [Vector2i(3, 0), Vector2i(-1, 0), Vector2i(4, 0)]:
		Rules.new_town(qk, h)
	var got := _d2b_run(_d2b_ready(qk, ["quake"]), {"type": "power", "id": "quake", "target": Vector2i(1, 0)}, "D5")
	var e: Array = got.filter(func(x): return x.get("kind") == "quake")
	check(e.size() == 1 and e[0].get("hex") == Vector2i(1, 0) and e[0].get("hexes") == [Vector2i(3, 0), Vector2i(-1, 0)] and e[0].get("color") is Color,
		"D5: plan of a Quake is one 'quake' entry at the target (1, 0) over the hit towns' homes in id order, (3, 0) then (-1, 0) (got %s)" % [got])

	# squall: the landing on (2, 0) is blown to (6, 0), the meadow farthest from the root
	rows = {}
	for q in range(0, 7):
		rows[Vector2i(q, 0)] = T.MEADOW
	rows[Vector2i(0, 0)] = T.FOREST
	var sq := _d2a_tiny(rows)
	sq.roots[Vector2i(0, 0)] = true
	sq.landings.append({"hex": Vector2i(2, 0)})
	got = _d2b_run(_d2b_ready(sq, ["squall"]), {"type": "power", "id": "squall", "target": Vector2i(2, 0)}, "D5")
	e = got.filter(func(x): return x.get("kind") == "squall")
	check(e.size() == 1 and e[0].get("hexes") == [Vector2i(2, 0), Vector2i(6, 0)] and e[0].get("color") is Color,
		"D5: plan of a Squall is one 'squall' entry from the old landing hex (2, 0) to the new (6, 0) (got %s)" % [got])
	check(got.any(func(x): return x.get("kind") == "text" and x.get("text") == "blown away"), "D5: the Squall's plan has a text entry 'blown away' (got %s)" % [got])

	# wellspring on the root (0, 0), a river on its edge with (0, -1)
	var ws := _d2a_tiny({Vector2i(0, 0): T.FOREST, Vector2i(1, 0): T.MEADOW})
	ws.roots[Vector2i(0, 0)] = true
	ws.map.rivers.edges[Hex.edge_between(Vector2i(0, 0), Vector2i(0, -1))] = 0
	got = _d2b_run(_d2b_ready(ws, ["wellspring"]), {"type": "power", "id": "wellspring", "target": Vector2i(0, 0)}, "D5")
	e = got.filter(func(x): return x.get("kind") == "wellspring")
	check(e.size() == 1 and _d4_at(e[0], Vector2i(0, 0)) and e[0].get("color") is Color, "D5: plan of a Wellspring is one 'wellspring' entry at the root (0, 0) (got %s)" % [got])
	check(got.any(func(x): return x.get("kind") == "text" and x.get("text") == "+3 energy"), "D5: the Wellspring's plan has a text entry '+3 energy' (got %s)" % [got])


# play(): each new kind adds its own tagged parts besides one flash, no SphereMesh; nothing after 2.6 s
func _d5_play(board) -> void:
	var m := MapData.generate(7, 9)
	board.build(m)
	root.add_child(board)
	await process_frame
	var fx: Variant = _ce_view()
	if fx != null:
		var tm = board.terrain
		var flat := _lv_flat(tm, m)
		var c: Vector2i = flat[0] if not flat.is_empty() else Vector2i.ZERO
		for kind in D5_NEW:
			await _ce_settle()
			fx.play(_ce_entry(kind, c), tm, false)
			var tagged: Array = fx.get_children().filter(func(n): return n.get_meta("part", "") != "")
			var own: Array = tagged.filter(func(n): return n.get_meta("part", "") != "flash")
			check(not own.is_empty(), "D5: play %s adds its own tagged parts besides the flash (parts %s)" % [kind, tagged.map(func(n): return n.get_meta("part", ""))])
			check(_cast_parts(fx, "flash").size() == 1, "D5: play %s casts one flash (%d)" % [kind, _cast_parts(fx, "flash").size()])
			var balls := _rf_tree(fx).filter(func(n): return n is CPUParticles3D and n.mesh is SphereMesh)
			check(balls.is_empty(), "D5: play %s uses no SphereMesh particles (%d)" % [kind, balls.size()])
			_cast_step(2.6, 0.05)
			await process_frame
			await process_frame
			check(fx.get_child_count() == 0, "D5: play %s leaves nothing 2.6 s after the play (%d children)" % [kind, fx.get_child_count()])
		fx.queue_free()
	await _ce_settle()
	root.remove_child(board)


# play() with empty hexes (a Quake that hits no town, a Squall entry with no path): still plays its own parts, leaves nothing
# review: a used Wellspring keeps its cost on the card; a Cairn Quake's plan lists only the towns Quake itself hit
func _d5_review() -> void:
	var done := [false, false]
	for sd in 40:
		var g := Game.new()
		g.start_playtest(sd)
		if not g.act({"type": "growth", "option": "gather"}):
			continue
		var ws := Rules.targets(g.state, {"type": "power", "id": "wellspring"})
		if not done[0] and not ws.is_empty() and g.act({"type": "power", "id": "wellspring", "target": ws[0]}):
			var c: Dictionary = HudR.card(g.state, "wellspring")
			check(c.cost == Rules.POWERS.wellspring.cost and c.reason == "once a turn", "D5 review: a used Wellspring shows cost %d, 'once a turn' (got %d, '%s')" % [Rules.POWERS.wellspring.cost, c.cost, c.reason])
			done[0] = true
		var s: GameState = g.state
		s.spirit = "cairn"
		for t in Rules.targets(s, {"type": "power", "id": "quake"}):
			var near: Array = s.towns.filter(func(x): return x.alive and Hex.distance(x.home, t) <= Rules.QUAKE_RANGE)
			if done[1] or near.size() < 2 or Hex.distance(near[0].home, near[1].home) > Rules.AFTERSHOCK_RANGE:
				continue
			near[0].resolve = 1
			near[1].resolve = 2
			var b := s.clone()
			var a := s.clone()
			Rules.apply(a, {"type": "power", "id": "quake", "target": t})
			var q: Array = load(CE_PATH).plan(b, a, {"type": "power", "id": "quake", "target": t}).filter(func(e): return e.kind == "quake")
			check(q.size() == 1 and q[0].hexes == [near[0].home], "D5 review: Cairn Quake where Aftershock breaks town %d first: the quake entry lists only %s (got %s)" % [near[1].id, near[0].home, q[0].hexes if q.size() == 1 else q])
			done[1] = true
		if done[0] and done[1]:
			break
	check(done[0] and done[1], "D5 review fixtures found (%s)" % [done])


func _d5_play_short(board) -> void:
	var m := MapData.generate(7, 9)
	board.build(m)
	root.add_child(board)
	await process_frame
	var fx: Variant = _ce_view()
	if fx != null:
		for kind in D5_NEW:
			await _ce_settle()
			var e := _ce_entry(kind, Vector2i.ZERO)
			e.hexes = []
			fx.play(e, board.terrain, false)
			var own: Array = fx.get_children().filter(func(n): return not n.get_meta("part", "") in ["", "flash"])
			check(not own.is_empty(), "D5: a %s entry with empty hexes still plays its own parts" % kind)
			_cast_step(2.6, 0.05)
			await process_frame
			await process_frame
			check(fx.get_child_count() == 0, "D5: ...and the %s leaves nothing after 2.6 s (%d)" % [kind, fx.get_child_count()])
		fx.queue_free()
	await _ce_settle()
	root.remove_child(board)


# difficulty: Hud.SPIRITS[id].difficulty is easy, medium or tricky; the select panel's card shows "DIFFICULTY" and it in upper case
func _d5_difficulty() -> void:
	var tab: Variant = (HudR as Script).get_script_constant_map().get("SPIRITS")
	for id in D2A_SPIRITS:
		var row: Variant = tab.get(id) if tab is Dictionary else null
		var d: Variant = row.get("difficulty") if row is Dictionary else null
		check(d in D5_DIFFICULTIES, "D5: Hud.SPIRITS.%s.difficulty is one of %s (got %s)" % [id, D5_DIFFICULTIES, d])
	var menu: Variant = load(MENU_PATH).new()
	root.add_child(menu)
	await process_frame
	if menu.has_method("show_select") and menu.get("spirit_cards") is Dictionary:
		for id in D2A_SPIRITS:
			menu.show_select(id)
			await process_frame
			var card: Variant = menu.spirit_cards.get(id)
			var texts: Array = card.find_children("*", "Label", true, false).map(func(l): return l.text) if card is Node else []
			var all := " | ".join(texts)
			var d: Variant = tab.get(id, {}).get("difficulty") if tab is Dictionary else null
			check("DIFFICULTY" in all, "D5: the select panel's %s card shows 'DIFFICULTY' (labels %s)" % [id, texts])
			check(d is String and d != "" and d.to_upper() in all, "D5: the select panel's %s card shows its difficulty %s in upper case (labels %s)" % [id, str(d).to_upper(), texts])
	menu.queue_free()
	await process_frame
