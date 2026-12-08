extends SceneTree
## Run: godot --headless --path . --script res://tests/test_rules.gd

const Hex = preload("res://scripts/hex.gd")
const Island = preload("res://scripts/island.gd")
const MapData = preload("res://scripts/map_data.gd")
const GameState = preload("res://scripts/game_state.gd")
const Rules = preload("res://scripts/rules.gd")

const SOIL := [Island.T.FOREST, Island.T.MEADOW, Island.T.HILLS]

var fails := 0


func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		printerr("FAIL: ", msg)


## Improvements by value: {c: [kind, state, turn]}.
func _imp_vals(m: MapData) -> Dictionary:
	var out := {}
	for c in m.improvements:
		var i = m.improvements[c]
		out[c] = [i.kind, i.state, i.turn]
	return out


## Every field of a state by value, independent of digest().
func _snap(s: GameState) -> Array:
	return [s.seed, s.turn, s.phase, s.result, s.reason, s.roots.duplicate(true), s.energy,
		s.powers.duplicate(), s.used.duplicate(), s.draft.duplicate(), s.towns.duplicate(true),
		s.owner.duplicate(true), s.worked.duplicate(true), s.next_wave, s.landings.duplicate(true),
		s.events.duplicate(), s.map.surface.duplicate(), _imp_vals(s.map)]


func _soil(m: MapData, c: Vector2i) -> bool:
	return m.terrain.get(c, Island.T.OCEAN) in SOIL


func _coastal(m: MapData, c: Vector2i) -> bool:
	return Hex.neighbors(c).any(func(n): return m.terrain.get(n, Island.T.OCEAN) == Island.T.OCEAN)


## Hex steps from the nearest OCEAN hex, over hexes in the map.
func _ocean_dist(m: MapData) -> Dictionary:
	var dist := {}
	var queue: Array[Vector2i] = []
	for c in m.terrain:
		if m.terrain[c] == Island.T.OCEAN:
			dist[c] = 0
			queue.append(c)
	var i := 0
	while i < queue.size():
		var c := queue[i]
		i += 1
		for n in Hex.neighbors(c):
			if m.terrain.has(n) and not dist.has(n):
				dist[n] = dist[c] + 1
				queue.append(n)
	return dist


func _lex_min(hexes: Array) -> Vector2i:
	var best: Vector2i = hexes[0]
	for c in hexes:
		if c.x < best.x or (c.x == best.x and c.y < best.y):
			best = c
	return best


func _town(home: Vector2i, target: Vector2i) -> Dictionary:
	return {"id": 0, "home": home, "resolve": 3, "hit": false, "alive": true, "intent": {"kind": "build", "target": target}}


## First hex of terrain t with no improvement and no root.
func _find(s: GameState, t: int) -> Variant:
	for c in s.map.terrain:
		if s.map.terrain[c] == t and not s.map.improvements.has(c) and not s.roots.has(c):
			return c
	return null


func _init() -> void:
	# constants
	check(Rules.LAST_TURN == 12, "LAST_TURN")
	check(Rules.START_ENERGY == 2, "START_ENERGY")
	check(Rules.START_POWERS == ["tremor", "overgrow"], "START_POWERS")
	check(Rules.DRAFT == ["mist", "flood"], "DRAFT")
	check(Rules.WAVES == [[1, 1], [3, 1], [5, 1], [8, 1]], "WAVES")
	check(Rules.LANDING_SPACING == 3, "LANDING_SPACING")
	check(Rules.MAX_RESOLVE == 6, "MAX_RESOLVE")

	# 1. bare maps: no settlements, same terrain as the demo map
	for s in 10:
		var bare := MapData.generate(s, 9, false)
		var demo := MapData.generate(s, 9)
		check(bare.improvements.is_empty(), "bare map has no improvements (seed %d)" % s)
		check(bare.surface.values().all(func(v): return v == MapData.Surface.NATURAL), "bare map all NATURAL (seed %d)" % s)
		check(bare.surface.size() == bare.terrain.size(), "bare map surface per hex (seed %d)" % s)
		check(bare.terrain == demo.terrain, "bare terrain = demo terrain (seed %d)" % s)
	check(not MapData.generate(7, 9).improvements.is_empty(), "demo map still has improvements")

	# 2. new_game deterministic, digests vary by seed
	var digests := {}
	for s in 30:
		var a: GameState = Rules.new_game(s)
		var b: GameState = Rules.new_game(s)
		check(a.digest() == b.digest(), "new_game deterministic digest (seed %d)" % s)
		check(_snap(a) == _snap(b), "new_game deterministic fields (seed %d)" % s)
		digests[a.digest()] = true
	check(digests.size() >= 25, "seeds 0-29 give >= 25 distinct digests (got %d)" % digests.size())

	# 3. start state
	for s in [7, 0, 1, 42]:
		var st: GameState = Rules.new_game(s)
		check(st.seed == s, "start seed (seed %d)" % s)
		check(st.turn == 1, "start turn 1 (seed %d)" % s)
		check(st.phase == GameState.Phase.GROWTH, "start phase GROWTH (seed %d)" % s)
		check(st.result == GameState.Result.NONE, "start result NONE (seed %d)" % s)
		check(st.energy == 2, "start energy 2 (seed %d)" % s)
		check(st.powers == ["tremor", "overgrow"], "start powers (seed %d)" % s)
		check(st.used.is_empty(), "start used empty (seed %d)" % s)
		check(st.draft == ["mist", "flood"], "start draft (seed %d)" % s)
		check(st.next_wave == 0, "start next_wave 0 (seed %d)" % s)
		check(st.towns.is_empty(), "start no towns (seed %d)" % s)
		check(st.reason == "" and st.owner.is_empty() and st.worked.is_empty() and st.events.is_empty(),
			"start reason, owner, worked, events empty (seed %d)" % s)
		check(st.map.seed == s and st.map.radius == 9, "start map seed/radius (seed %d)" % s)
		check(st.map.terrain == Island.generate(s, 9), "start map terrain (seed %d)" % s)
		check(st.map.improvements.is_empty(), "start map bare (seed %d)" % s)
		check(st.map.surface.values().all(func(v): return v == MapData.Surface.NATURAL), "start map NATURAL (seed %d)" % s)

	# is_soil / is_coastal agree with the definitions
	var m7 := MapData.generate(7, 9, false)
	for c in m7.terrain:
		check(Rules.is_soil(m7, c) == _soil(m7, c), "is_soil %s" % c)
		check(Rules.is_coastal(m7, c) == _coastal(m7, c), "is_coastal %s" % c)

	# 4. roots: deepest soil hex (lowest (q, r) on ties) + its lowest soil neighbor
	var two_roots := 0
	for s in 100:
		var st: GameState = Rules.new_game(s)
		var m: MapData = st.map
		var n_roots: int = st.roots.size()
		check(n_roots == 1 or n_roots == 2, "1 or 2 roots (seed %d, got %d)" % [s, n_roots])
		if n_roots == 0:
			continue
		two_roots += 1 if n_roots == 2 else 0
		for c in st.roots:
			check(_soil(m, c), "root %s is soil (seed %d)" % [c, s])
			check(m.surface.get(c, -1) == MapData.Surface.NATURAL, "root %s NATURAL (seed %d)" % [c, s])
			check(not m.improvements.has(c), "root %s unimproved (seed %d)" % [c, s])
		var dist := _ocean_dist(m)
		var best := -1
		for c in m.terrain:
			if _soil(m, c):
				best = maxi(best, dist[c])
		var deepest: Array = m.terrain.keys().filter(func(c): return _soil(m, c) and dist[c] == best)
		check(st.roots.keys().any(func(c): return dist.get(c, -1) == best), "a root has max ocean distance %d (seed %d)" % [best, s])
		var main := _lex_min(deepest)
		check(st.roots.has(main), "main root is the lowest (q, r) deepest soil %s (seed %d)" % [main, s])
		var soil_nb: Array = Hex.neighbors(main).filter(func(n): return _soil(m, n))
		var want := {main: true}
		if not soil_nb.is_empty():
			want[_lex_min(soil_nb)] = true
		check(st.roots == want, "roots = %s, got %s (seed %d)" % [want.keys(), st.roots.keys(), s])
		if n_roots == 2:
			var ks: Array = st.roots.keys()
			check(Hex.distance(ks[0], ks[1]) == 1, "two roots are neighbors (seed %d)" % s)
	print("roots: %d of 100 seeds have 2 roots" % two_roots)

	# 5. first landing
	for s in 100:
		var st: GameState = Rules.new_game(s)
		var m: MapData = st.map
		check(st.landings.size() == 1, "exactly 1 landing (seed %d)" % s)
		if st.landings.size() != 1:
			continue
		var h: Vector2i = st.landings[0]["hex"]
		check(m.terrain.get(h, -1) == Island.T.MEADOW, "landing %s is MEADOW (seed %d)" % [h, s])
		check(m.surface.get(h, -1) == MapData.Surface.NATURAL, "landing NATURAL (seed %d)" % s)
		check(not m.improvements.has(h), "landing unimproved (seed %d)" % s)
		check(not st.roots.has(h), "landing not a root (seed %d)" % s)
		check(_coastal(m, h), "landing coastal (seed %d)" % s)
		check(Rules.legal_landing(st, h), "landing is legal (seed %d)" % s)

	var st7: GameState = Rules.new_game(7)
	var land7: Vector2i = st7.landings[0]["hex"]
	var inland: Variant = null
	var inland_state: GameState = null
	for s in 100:
		var st: GameState = Rules.new_game(s)
		for c in st.map.terrain:
			if st.map.terrain[c] == Island.T.MEADOW and not _coastal(st.map, c) and not st.roots.has(c):
				inland = c
				inland_state = st
				break
		if inland != null:
			break
	check(inland != null, "found a non-coastal meadow in seeds 0-99")
	if inland != null:
		check(not Rules.legal_landing(inland_state, inland), "non-coastal meadow not legal")
	var beach: Variant = _find(st7, Island.T.BEACH)
	check(beach != null, "seed 7 has a beach")
	if beach != null:
		check(not Rules.legal_landing(st7, beach), "beach not legal")
	var rooted: GameState = st7.clone()
	rooted.roots[land7] = true
	check(not Rules.legal_landing(rooted, land7), "rooted hex not legal")
	var improved: GameState = st7.clone()
	improved.map.set_improvement(land7, MapData.Improvement.new(MapData.Kind.VILLAGE, MapData.State.COMPLETE))
	check(not Rules.legal_landing(improved, land7), "improved hex not legal")
	check(Rules.legal_landing(st7, land7), "original still legal after editing clones")

	# 6. MapData.clone isolation
	var dm := MapData.generate(7, 9)
	var surf0 := dm.surface.duplicate()
	var imps0 := _imp_vals(dm)
	var k: MapData = dm.clone()
	var improved_hexes: Array = dm.improvements.keys()
	var c0: Vector2i = improved_hexes[0]
	var c1: Vector2i = improved_hexes[1]
	check(is_same(k.terrain, dm.terrain), "clone shares terrain")
	check(is_same(k.rivers, dm.rivers), "clone shares rivers")
	check(is_same(k._height, dm._height), "clone shares heights")
	check(k.seed == dm.seed and k.radius == dm.radius, "clone seed/radius")
	check(not is_same(k.surface, dm.surface), "clone owns surface")
	check(not is_same(k.improvements, dm.improvements), "clone owns improvements")
	check(k.surface == dm.surface, "clone surface equal")
	check(_imp_vals(k) == imps0, "clone improvements equal by value")
	check(not is_same(k.improvements[c0], dm.improvements[c0]), "clone improvement is a new object")
	var free_meadow: Variant = null
	var natural: Variant = null
	for c in dm.terrain:
		if dm.improvements.has(c):
			continue
		if natural == null and dm.terrain[c] != Island.T.OCEAN:
			natural = c
		if free_meadow == null and dm.terrain[c] == Island.T.MEADOW and c != natural:
			free_meadow = c
	k.surface[natural] = MapData.Surface.SCARRED
	k.improvements[c0].state = MapData.State.RUINED
	k.set_improvement(free_meadow, MapData.Improvement.new(MapData.Kind.FARM, MapData.State.COMPLETE))
	k.improvements.erase(c1)
	check(dm.surface == surf0, "original surface unchanged after clone edits")
	check(_imp_vals(dm) == imps0, "original improvements unchanged after clone edits")

	# 7. MapData.copy_from
	var src := MapData.generate(7, 9)
	var dst := MapData.generate(7, 9, false)
	var dst_ref := dst
	dst.copy_from(src)
	check(is_same(dst, dst_ref), "copy_from keeps the object")
	check(dst.surface == src.surface, "copy_from surface")
	check(_imp_vals(dst) == _imp_vals(src), "copy_from improvements by value")
	check(not is_same(dst.improvements[c0], src.improvements[c0]), "copy_from makes new improvement objects")
	var src_surf := src.surface.duplicate()
	var src_imps := _imp_vals(src)
	dst.surface[natural] = MapData.Surface.SCARRED
	dst.improvements[c0].state = MapData.State.RUINED
	dst.improvements.erase(c1)
	dst.set_improvement(free_meadow, MapData.Improvement.new(MapData.Kind.FARM, MapData.State.COMPLETE))
	check(src.surface == src_surf and _imp_vals(src) == src_imps, "editing copy leaves source unchanged")
	var dst_surf := dst.surface.duplicate()
	var dst_imps := _imp_vals(dst)
	src.surface[natural] = MapData.Surface.CLEARED
	src.improvements[c0].turn = 5
	src.improvements.erase(c1)
	check(dst.surface == dst_surf and _imp_vals(dst) == dst_imps, "editing source leaves copy unchanged")

	# 8. GameState.clone isolation
	var orig: GameState = Rules.new_game(7)
	var d0: int = orig.digest()
	var snap0 := _snap(orig)
	var cl: GameState = orig.clone()
	check(cl.digest() == d0, "clone has the same digest")
	check(_snap(cl) == snap0, "clone has the same fields")
	check(not is_same(orig.map, cl.map), "clone has its own map")
	var root0: Vector2i = orig.roots.keys()[0]
	var far := Vector2i(0, 0) if land7 != Vector2i(0, 0) else Vector2i(1, 0)
	cl.roots[land7] = true
	cl.energy += 3
	cl.powers.append("mist")
	cl.used.append("tremor")
	cl.draft.append("extra")
	cl.towns.append(_town(land7, root0))
	cl.towns[0]["intent"]["target"] = far
	cl.owner[land7] = 0
	cl.worked[root0] = 0
	cl.landings[0]["hex"] = far
	cl.events.append("event")
	cl.turn = 5
	cl.phase = GameState.Phase.POWERS
	cl.map.surface[land7] = MapData.Surface.SCARRED
	cl.map.set_improvement(land7, MapData.Improvement.new(MapData.Kind.FARM, MapData.State.COMPLETE))
	check(orig.digest() == d0, "original digest unchanged after clone edits")
	check(_snap(orig) == snap0, "original fields unchanged after clone edits")
	# nested town dicts and improvement objects present before cloning are deep-copied
	var orig2: GameState = Rules.new_game(7)
	orig2.towns.append(_town(land7, root0))
	orig2.map.set_improvement(land7, MapData.Improvement.new(MapData.Kind.FARM, MapData.State.COMPLETE))
	var d2: int = orig2.digest()
	var snap2 := _snap(orig2)
	var cl2: GameState = orig2.clone()
	cl2.towns[0]["intent"]["target"] = far
	cl2.towns[0]["resolve"] = 1
	cl2.map.improvements[land7].state = MapData.State.RUINED
	check(orig2.digest() == d2, "original digest unchanged after nested clone edits")
	check(_snap(orig2) == snap2, "original town/improvement unchanged after nested clone edits")

	# 9. GameState.copy_from
	var target: GameState = Rules.new_game(7)
	var tmap: MapData = target.map
	var source: GameState = target.clone()
	source.turn = 3
	source.energy = 5
	source.phase = GameState.Phase.POWERS
	source.powers.append("mist")
	source.draft.erase("mist")
	source.roots[land7] = true
	source.towns.append(_town(land7, root0))
	source.owner[land7] = 0
	source.worked[root0] = 0
	source.landings[0]["hex"] = far
	source.events.append("landed")
	source.next_wave = 1
	source.map.surface[far] = MapData.Surface.SCARRED
	target.copy_from(source)
	check(is_same(target.map, tmap), "copy_from keeps the map object")
	check(target.digest() == source.digest(), "copy_from digest equal")
	check(_snap(target) == _snap(source), "copy_from fields equal")
	var sd: int = source.digest()
	var ssnap := _snap(source)
	target.towns[0]["intent"]["target"] = root0
	target.roots[far] = true
	target.powers.append("flood")
	target.landings[0]["hex"] = land7
	target.map.surface[root0] = MapData.Surface.CLEARED
	check(source.digest() == sd, "editing target leaves source digest unchanged")
	check(_snap(source) == ssnap, "editing target leaves source fields unchanged")
	var td: int = target.digest()
	var tsnap := _snap(target)
	source.towns[0]["resolve"] = 0
	source.events.append("more")
	source.map.surface[land7] = MapData.Surface.DIRT
	check(target.digest() == td and _snap(target) == tsnap, "editing source leaves target unchanged")

	# 10. digest is canonical, and sensitive to every field
	var base: GameState = Rules.new_game(7)
	base.roots[land7] = true
	base.roots[far] = true
	base.owner[land7] = 0
	base.owner[far] = 1
	base.map.set_improvement(land7, MapData.Improvement.new(MapData.Kind.FARM, MapData.State.COMPLETE))
	var a: GameState = base.clone()
	var b: GameState = base.clone()
	var keys: Array = a.roots.keys()
	keys.reverse()
	a.roots = {}
	for c in keys:
		a.roots[c] = true
	var okeys: Array = a.owner.keys()
	okeys.reverse()
	var owner2 := {}
	for c in okeys:
		owner2[c] = b.owner[c]
	a.owner = owner2
	a.towns.append({"id": 0, "home": land7, "resolve": 3, "hit": false, "alive": true, "intent": {"kind": "build", "target": far}})
	b.towns.append({"intent": {"target": far, "kind": "build"}, "alive": true, "hit": false, "resolve": 3, "home": land7, "id": 0})
	check(a.digest() == b.digest(), "digest ignores dictionary insertion order")
	var changes := [
		["turn", func(s: GameState): s.turn += 1],
		["energy", func(s: GameState): s.energy += 1],
		["phase", func(s: GameState): s.phase = GameState.Phase.POWERS],
		["result", func(s: GameState): s.result = GameState.Result.WIN],
		["reason", func(s: GameState): s.reason = "drowned"],
		["roots", func(s: GameState): s.roots.erase(far)],
		["powers", func(s: GameState): s.powers.append("mist")],
		["used", func(s: GameState): s.used.append("tremor")],
		["draft", func(s: GameState): s.draft.erase("flood")],
		["towns (append)", func(s: GameState): s.towns.append(_town(far, land7))],
		["towns (resolve)", func(s: GameState): s.towns[0]["resolve"] = 2],
		["towns (intent)", func(s: GameState): s.towns[0]["intent"]["target"] = root0],
		["owner", func(s: GameState): s.owner[root0] = 0],
		["worked", func(s: GameState): s.worked[root0] = 0],
		["next_wave", func(s: GameState): s.next_wave += 1],
		["landings", func(s: GameState): s.landings[0]["hex"] = root0],
		["events", func(s: GameState): s.events.append("event")],
		["map surface", func(s: GameState): s.map.surface[root0] = MapData.Surface.SCARRED],
		["map improvement state", func(s: GameState): s.map.improvements[land7].state = MapData.State.RUINED],
		["map improvement turn", func(s: GameState): s.map.improvements[land7].turn += 1],
		["map improvement kind", func(s: GameState): s.map.improvements[land7].kind = MapData.Kind.LUMBER_CAMP],
		["map improvement erased", func(s: GameState): s.map.clear_improvement(land7, MapData.Surface.DIRT)],
		["map improvement added", func(s: GameState): s.map.set_improvement(_find(s, Island.T.FOREST), MapData.Improvement.new(MapData.Kind.LUMBER_CAMP, MapData.State.COMPLETE))],
		["seed", func(s: GameState): s.seed += 1],
	]
	var da: int = a.digest()
	for ch in changes:
		var x: GameState = a.clone()
		check(x.digest() == da, "clone digest equal before changing %s" % ch[0])
		ch[1].call(x)
		check(x.digest() != da, "changing %s changes the digest" % ch[0])

	# 11. clear_improvement
	var mc := MapData.generate(7, 9)
	var ci: Vector2i = mc.improvements.keys()[0]
	mc.clear_improvement(ci, MapData.Surface.SCARRED)
	check(not mc.improvements.has(ci), "clear_improvement removes it")
	check(mc.surface[ci] == MapData.Surface.SCARRED, "clear_improvement sets the surface")

	# 12. FARM on FOREST
	check(Island.T.FOREST in MapData.ALLOWED[MapData.Kind.FARM], "FARM allowed on FOREST")
	var mf := MapData.generate(7, 9, false)
	var forest: Variant = null
	for c in mf.terrain:
		if mf.terrain[c] == Island.T.FOREST:
			forest = c
			break
	check(forest != null, "seed 7 has a forest")
	if forest != null:
		mf.set_improvement(forest, MapData.Improvement.new(MapData.Kind.FARM, MapData.State.COMPLETE))
		check(mf.improvements.has(forest) and mf.improvements[forest].kind == MapData.Kind.FARM, "farm on forest placed")
		check(mf.surface[forest] == MapData.Surface.FARMLAND, "farm on forest is FARMLAND")

	# 13. Rules.rng
	var r1: RandomNumberGenerator = Rules.rng(7, 3, "landing", 0)
	var r2: RandomNumberGenerator = Rules.rng(7, 3, "landing", 0)
	var same := true
	for i in 5:
		same = same and r1.randi() == r2.randi()
	check(same, "rng same args -> same sequence")
	var first: int = Rules.rng(7, 3, "landing", 0).randi()
	check(Rules.rng(7, 3, "intent", 0).randi() != first, "rng differs by purpose")
	check(Rules.rng(7, 3, "landing", 1).randi() != first, "rng differs by id")
	check(Rules.rng(7, 4, "landing", 0).randi() != first, "rng differs by turn")
	check(Rules.rng(8, 3, "landing", 0).randi() != first, "rng differs by seed")
	check(Rules.rng(7, 3, "landing", 2).randi() != Rules.rng(7, 3, "landing", 1).randi(), "rng differs by id (1 vs 2)")

	# 14. timing (no check)
	var tm := MapData.generate(7, 9)
	var t0 := Time.get_ticks_usec()
	for i in 100:
		tm.clone()
	var map_ms := (Time.get_ticks_usec() - t0) / 100000.0
	var ts: GameState = Rules.new_game(7)
	t0 = Time.get_ticks_usec()
	for i in 100:
		ts.clone()
	var state_ms := (Time.get_ticks_usec() - t0) / 100000.0
	print("timing: MapData.clone %.3f ms, GameState.clone %.3f ms (avg of 100)" % [map_ms, state_ms])

	# roll_landings beyond wave 1 (review G1-M1): due check, once per turn, spacing, dead towns,
	# fallback, skip, exact pick
	var g: GameState = Rules.new_game(7)
	var legal7: Array = g.map.terrain.keys().filter(func(c): return Rules.legal_landing(g, c))
	legal7.sort()
	var want: Vector2i = legal7[Rules.rng(7, 1, "landing", 0).randi_range(0, legal7.size() - 1)]
	check(g.landings.size() == 1 and g.landings[0].hex == want, "wave-1 landing is the RNG pick from the sorted legal hexes")
	Rules.roll_landings(g)
	check(g.landings.size() == 1, "roll_landings again on the same turn adds nothing")
	var h: GameState = g.clone()
	h.landings.clear()
	h.turn = 2
	Rules.roll_landings(h)
	check(h.landings.is_empty(), "no wave due on turn 2")
	h.next_wave = Rules.WAVES.size()
	h.turn = 3
	Rules.roll_landings(h)
	check(h.landings.is_empty(), "no wave after the last one")
	# a live town: wave 2 lands >= LANDING_SPACING away, on every seed tried
	var spaced_ok := true
	var dead_near := false
	for sd2 in 20:
		var w: GameState = Rules.new_game(sd2)
		var home: Vector2i = w.landings[0].hex
		w.landings.clear()
		w.towns.append({"id": 0, "home": home, "resolve": 6, "hit": false, "alive": true, "intent": {}})
		w.map.set_improvement(home, MapData.Improvement.new(MapData.Kind.VILLAGE, MapData.State.COMPLETE))
		w.turn = 3
		w.next_wave = 1
		var dead: GameState = w.clone()
		Rules.roll_landings(w)
		if w.landings.size() != 1 or Hex.distance(w.landings[0].hex, home) < Rules.LANDING_SPACING:
			spaced_ok = false
		# the same town dead: hexes near it are candidates again; with only near hexes legal, one is picked
		dead.towns[0].alive = false
		for c in dead.map.terrain:
			if Rules.legal_landing(dead, c) and Hex.distance(c, home) >= Rules.LANDING_SPACING:
				dead.roots[c] = true
		Rules.roll_landings(dead)
		if dead.landings.size() == 1:
			dead_near = true
			check(Hex.distance(dead.landings[0].hex, home) < Rules.LANDING_SPACING, "only near hexes left: landing near the dead town (seed %d)" % sd2)
	check(spaced_ok, "with a live town, wave 2 lands at least LANDING_SPACING away (seeds 0-19)")
	check(dead_near, "a dead town's neighborhood is open for landing (some seed 0-19 had a near legal hex)")
	# fallback: every legal hex within 2 of a live town -> still lands; skip: no legal hex -> no landing
	var fb: GameState = Rules.new_game(7)
	var fb_home: Vector2i = fb.landings[0].hex
	fb.landings.clear()
	fb.towns.append({"id": 0, "home": fb_home, "resolve": 6, "hit": false, "alive": true, "intent": {}})
	fb.turn = 3
	fb.next_wave = 1
	var near_legal := 0
	for c in fb.map.terrain:
		if Rules.legal_landing(fb, c) and c != fb_home:
			if Hex.distance(c, fb_home) >= Rules.LANDING_SPACING:
				fb.roots[c] = true
			else:
				near_legal += 1
	var sk: GameState = fb.clone()
	Rules.roll_landings(fb)
	if near_legal > 0:
		check(fb.landings.size() == 1 and fb.landings[0].hex != fb_home, "no spaced hex: the landing falls back to a near one")
	for c in sk.map.terrain:
		if Rules.legal_landing(sk, c):
			sk.roots[c] = true
	Rules.roll_landings(sk)
	check(sk.landings.is_empty(), "no legal hex: the landing is skipped")
	# a dead town's home is open again: make it the only legal hex
	var dh: GameState = Rules.new_game(7)
	var dhome: Vector2i = dh.landings[0].hex
	dh.landings.clear()
	dh.towns.append({"id": 0, "home": dhome, "resolve": 0, "hit": false, "alive": false, "intent": {}})
	dh.turn = 3
	dh.next_wave = 1
	for c in dh.map.terrain:
		if c != dhome and Rules.legal_landing(dh, c):
			dh.roots[c] = true
	Rules.roll_landings(dh)
	check(dh.landings.size() == 1 and dh.landings[0].hex == dhome, "a dead town's home hex can take a landing")

	# copy_from(self) keeps everything
	var me: GameState = Rules.new_game(7)
	me.map.set_improvement(me.landings[0].hex, MapData.Improvement.new(MapData.Kind.VILLAGE, MapData.State.COMPLETE))
	var me_d: int = me.digest()
	me.copy_from(me)
	check(me.digest() == me_d, "copy_from(self) changes nothing")

	print("rules tests: %d failure(s)" % fails)
	quit(1 if fails else 0)
