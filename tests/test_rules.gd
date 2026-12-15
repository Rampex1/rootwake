extends SceneTree
## Run: godot --headless --path . --script res://tests/test_rules.gd

const Hex = preload("res://scripts/hex.gd")
const Island = preload("res://scripts/island.gd")
const MapData = preload("res://scripts/map_data.gd")
const GameState = preload("res://scripts/game_state.gd")
const Rules = preload("res://scripts/rules.gd")

const SOIL := [Island.T.FOREST, Island.T.MEADOW, Island.T.HILLS]

var fails := 0
var _offer_missing := false

const MOSS_START := ["overgrow", "thicket"]  # Rules.SPIRITS.moss.start (D2b)
const SPIRIT_IDS := ["moss", "tide", "cairn"]  # D2a: Rules.SPIRITS keys, in order
const SPIRIT_STARTS := {"moss": ["overgrow", "thicket"], "tide": ["flood", "undertow"], "cairn": ["tremor", "rockslide"]}  # D2b kits
const TREMOR_OVERGROW := ["tremor", "overgrow"]  # fixtures that play Tremor and Overgrow get them explicitly (not a spirit's kit)
## D4: every power, in Rules.POWERS order, with its cost and reach (D2b's 7, then Wisp, Dread, Regrow, Windseed; D5: then Quake, Squall, Wellspring).
const D4_POWERS := {"tremor": {"cost": 1, "reach": 2}, "overgrow": {"cost": 2, "reach": 2}, "mist": {"cost": 1, "reach": 2},
	"flood": {"cost": 3, "reach": 2}, "thicket": {"cost": 1, "reach": 2}, "undertow": {"cost": 1, "reach": 4},
	"rockslide": {"cost": 2, "reach": 2}, "wisp": {"cost": 1, "reach": 2}, "dread": {"cost": 2, "reach": 2},
	"regrow": {"cost": 2, "reach": 2}, "windseed": {"cost": 2, "reach": 3},
	"quake": {"cost": 2, "reach": 2}, "squall": {"cost": 2, "reach": 4}, "wellspring": {"cost": 1, "reach": 2, "once": true}}
const NEED_PICK := "choose a power to awaken"  # Rules.NEED_PICK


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
		s.powers.duplicate(), s.used.duplicate(), s.get("spirit"), s.towns.duplicate(true),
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
	var sp: Variant = _rc("SPIRITS")
	check(sp is Dictionary and sp.keys() == SPIRIT_IDS, "D2a: SPIRITS keys are moss, tide, cairn in that order (got %s)" % [sp])
	for id in SPIRIT_STARTS:
		check(sp is Dictionary and sp.get(id) is Dictionary and sp[id].get("start") == SPIRIT_STARTS[id],
			"D2b: SPIRITS.%s.start is %s (got %s)" % [id, SPIRIT_STARTS[id], sp.get(id) if sp is Dictionary else sp])
	check(_rc("OFFER") == 3, "OFFER (got %s)" % [_rc("OFFER")])
	check(_rc("NEED_PICK") == NEED_PICK, "NEED_PICK (got %s)" % [_rc("NEED_PICK")])
	check(_rc("START_POWERS") == null and _rc("DRAFT") == null, "START_POWERS and DRAFT are gone")
	check(Rules.WAVES == [[1, 1], [3, 1], [5, 1], [8, 1]], "WAVES")
	check(Rules.LANDING_SPACING == 3, "LANDING_SPACING")
	check(Rules.MAX_RESOLVE == 5, "MAX_RESOLVE")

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
		check(st.powers == MOSS_START, "start powers are Moss's kit %s (seed %d, got %s)" % [MOSS_START, s, st.powers])
		check(st.used.is_empty(), "start used empty (seed %d)" % s)
		check(st.get("spirit") == "moss", "start spirit moss (seed %d, got %s)" % [s, st.get("spirit")])
		check(not "draft" in st, "a GameState has no draft (seed %d)" % s)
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
	cl.set("spirit", "tide")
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
	source.set("spirit", "tide")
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
		["spirit", func(s: GameState): s.set("spirit", "tide")],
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
		w.towns.append({"id": 0, "home": home, "resolve": Rules.MAX_RESOLVE, "hit": false, "alive": true, "intent": {}})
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
	fb.towns.append({"id": 0, "home": fb_home, "resolve": Rules.MAX_RESOLVE, "hit": false, "alive": true, "intent": {}})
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

	_test_g2()
	_test_g3()
	_test_g4()
	_test_g5()
	_test_action_bar()
	_test_settler_playback()
	_test_settler_playback_review()
	_test_card_effects()
	_test_card_effects_review()
	_test_cast_plan()
	_test_linger()
	_test_playtest()
	_test_save()
	_test_draft_replay()
	_test_draft_relics()
	_test_draft()
	_test_spirits()
	_test_starters()
	_test_d4()
	_test_d5()

	print("rules tests: %d failure(s)" % fails)
	quit(1 if fails else 0)


# --- G2: the settlers phase (intents, towns act, overwork, spread, recovery, landings, next turn) ---

const MEADOW := Island.T.MEADOW
const FOREST := Island.T.FOREST
const HILLS := Island.T.HILLS
const BEACH := Island.T.BEACH
const HOME := Vector2i(0, 0)


func _test_g2() -> void:
	_g2_consts()
	_g2_new_town()
	_g2_intent_kind()
	_g2_candidates()
	_g2_town_land()
	_g2_rooted_only()
	_g2_exact_pick()
	_g2_clear()
	_g2_farm()
	_g2_fizzle()
	_g2_overwork()
	_g2_scar()
	_g2_spread()
	_g2_recovery()
	_g2_landing()
	_g2_landing_moved()
	_g2_next_turn()
	_g2_determinism()
	_g2_real_maps()
	_g2_review()


## A hand-built map: rows {Vector2i: Island.T} inside an OCEAN ring, all NATURAL, no rivers;
## in a state on turn 1 with no roots, towns or landings, and every wave already past.
func _tiny(rows: Dictionary, map_seed := 1) -> GameState:
	var m := MapData.new()
	m.seed = map_seed
	m.terrain = rows.duplicate()
	for c in rows:
		for n in Hex.neighbors(c):
			if not rows.has(n):
				m.terrain[n] = Island.T.OCEAN
	m.radius = 0
	for c in m.terrain:
		m.radius = maxi(m.radius, Hex.distance(c, Vector2i.ZERO))
		m.surface[c] = MapData.Surface.NATURAL
	m.rivers = MapData.RiverData.new()
	var s := GameState.new()
	s.seed = map_seed
	s.map = m
	s.turn = 1
	s.next_wave = Rules.WAVES.size()
	return s


func _put(s: GameState, c: Vector2i, kind: int, state: int = MapData.State.COMPLETE) -> void:
	s.map.set_improvement(c, MapData.Improvement.new(kind, state))


## A live farm of town id (built this turn: worked 0).
func _farm(s: GameState, c: Vector2i, id: int) -> void:
	_put(s, c, MapData.Kind.FARM)
	s.owner[c] = id
	s.worked[c] = 0


func _camp(s: GameState, c: Vector2i, id: int) -> void:
	_put(s, c, MapData.Kind.LUMBER_CAMP)
	s.owner[c] = id


func _set_intent(s: GameState, id: int, kind: String, target: Variant) -> void:
	s.towns[id]["intent"] = {"kind": kind, "target": target}


func _has_imp(s: GameState, c: Vector2i, kind: int) -> bool:
	return s.map.improvements.has(c) and s.map.improvements[c].kind == kind \
		and s.map.improvements[c].state == MapData.State.COMPLETE


func _mentions(s: GameState, c: Vector2i) -> bool:
	return s.events.any(func(e): return str(c) in e)


## Every root on NATURAL, unimproved soil.
func _roots_ok(s: GameState) -> bool:
	for c in s.roots:
		if not _soil(s.map, c) or s.map.surface.get(c, -1) != MapData.Surface.NATURAL or s.map.improvements.has(c):
			return false
	return true


func _ring(center: Vector2i, rows: Dictionary, t: int) -> void:
	rows[center] = MEADOW
	for n in Hex.neighbors(center):
		rows[n] = t


func _g2_consts() -> void:
	check(Rules.FARM == "farm" and Rules.CLEAR == "clear" and Rules.IDLE == "idle", "intent kinds farm/clear/idle")
	check(Rules.OVERWORK_TURNS == 3, "OVERWORK_TURNS")
	check(Rules.FARMS_WANTED == 2, "FARMS_WANTED")
	var s := _tiny({HOME: MEADOW})
	var turns := {}
	for sd in [0, 1, 7, 42]:
		s.seed = sd
		for c in Hex.spiral(HOME, 2):
			var lt: int = Rules.layout_turn(s, c)
			check(lt == posmod(hash([sd, c.x, c.y]), 6), "layout_turn = hash([seed, q, r]) %% 6 (seed %d, %s)" % [sd, c])
			turns[lt] = true
	check(turns.size() >= 3, "layout turns vary (got %d distinct)" % turns.size())


func _g2_new_town() -> void:
	var s := _tiny({HOME: MEADOW, Vector2i(3, 0): BEACH}, 4)
	var t: Dictionary = Rules.new_town(s, HOME)
	var want := {"id": 0, "home": HOME, "resolve": Rules.MAX_RESOLVE, "hit": false, "alive": true, "intent": {"kind": "idle", "target": null}}
	check(t == want, "new_town returns a fresh town (got %s)" % t)
	check(s.towns.size() == 1 and s.towns[0] == want, "new_town appends it")
	check(_has_imp(s, HOME, MapData.Kind.VILLAGE), "new_town places a COMPLETE village")
	check(s.map.surface[HOME] == MapData.Surface.DIRT, "village ground is DIRT")
	check(s.map.improvements.has(HOME) and s.map.improvements[HOME].turn == Rules.layout_turn(s, HOME), "village turn = layout_turn")
	var t2: Dictionary = Rules.new_town(s, Vector2i(3, 0))
	check(t2.id == 1 and s.towns.size() == 2 and s.towns[1].home == Vector2i(3, 0), "second town gets id 1")


# 1. intent kind
func _g2_intent_kind() -> void:
	var s := _tiny({HOME: MEADOW, Vector2i(1, 0): MEADOW})
	var t: Dictionary = Rules.new_town(s, HOME)
	check(Rules.pick_intent(s, t) == {"kind": Rules.FARM, "target": Vector2i(1, 0)}, "0 farms + a meadow neighbor -> Farm it")

	s = _tiny({HOME: MEADOW, Vector2i(1, 0): FOREST, Vector2i(0, 1): MEADOW})
	t = Rules.new_town(s, HOME)
	check(Rules.pick_intent(s, t) == {"kind": Rules.FARM, "target": Vector2i(0, 1)}, "0 farms: Farm beats Clear")

	var farms2 := {HOME: MEADOW, Vector2i(1, 0): MEADOW, Vector2i(-1, 0): MEADOW, Vector2i(0, 1): FOREST, Vector2i(0, -1): MEADOW}
	s = _tiny(farms2)
	t = Rules.new_town(s, HOME)
	_farm(s, Vector2i(1, 0), 0)
	check(Rules.pick_intent(s, t) == {"kind": Rules.FARM, "target": Vector2i(0, -1)}, "1 live farm: still Farm")
	_farm(s, Vector2i(-1, 0), 0)
	check(Rules.pick_intent(s, t) == {"kind": Rules.CLEAR, "target": Vector2i(0, 1)}, "2 live farms + a forest -> Clear it")

	# a RUINED farm is not live: 1 live farm -> Farm
	s = _tiny(farms2)
	t = Rules.new_town(s, HOME)
	_farm(s, Vector2i(1, 0), 0)
	_put(s, Vector2i(-1, 0), MapData.Kind.FARM, MapData.State.RUINED)
	check(Rules.pick_intent(s, t) == {"kind": Rules.FARM, "target": Vector2i(0, -1)}, "a ruined farm doesn't count as live")

	s = _tiny({HOME: MEADOW, Vector2i(1, 0): MEADOW, Vector2i(-1, 0): MEADOW, Vector2i(0, 1): MEADOW})
	t = Rules.new_town(s, HOME)
	_farm(s, Vector2i(1, 0), 0)
	_farm(s, Vector2i(-1, 0), 0)
	check(Rules.pick_intent(s, t) == {"kind": Rules.FARM, "target": Vector2i(0, 1)}, "2 live farms, no forest, a meadow -> Farm")

	s = _tiny({HOME: MEADOW})
	t = Rules.new_town(s, HOME)
	check(Rules.pick_intent(s, t) == {"kind": Rules.IDLE, "target": null}, "no candidates -> Idle, null target")
	s = _tiny({HOME: MEADOW, Vector2i(1, 0): MEADOW, Vector2i(-1, 0): MEADOW})
	t = Rules.new_town(s, HOME)
	_farm(s, Vector2i(1, 0), 0)
	_farm(s, Vector2i(-1, 0), 0)
	check(Rules.pick_intent(s, t) == {"kind": Rules.IDLE, "target": null}, "2 farms, no candidates -> Idle")


# 2. candidates
func _g2_candidates() -> void:
	var s := _tiny({
		HOME: MEADOW,
		Vector2i(1, 0): FOREST,  # own camp: yes
		Vector2i(1, -1): HILLS,  # natural hills: yes
		Vector2i(0, -1): FOREST,  # ruined camp, no owner: no
		Vector2i(-1, 0): FOREST,  # town 1's camp: no
		Vector2i(-2, 0): MEADOW,  # town 1's home
		Vector2i(-1, 1): MEADOW,  # ruined farm (improved): no
		Vector2i(0, 1): MEADOW,  # SCARRED: no
		Vector2i(1, 1): MEADOW,  # next to the own camp, 2 from home: yes
		Vector2i(2, -1): MEADOW,  # pending landing: no
		Vector2i(3, 0): MEADOW,  # not next to town 0's land: no
	})
	var t0: Dictionary = Rules.new_town(s, HOME)
	var t1: Dictionary = Rules.new_town(s, Vector2i(-2, 0))
	_camp(s, Vector2i(1, 0), 0)
	_put(s, Vector2i(0, -1), MapData.Kind.LUMBER_CAMP, MapData.State.RUINED)
	_camp(s, Vector2i(-1, 0), 1)
	_put(s, Vector2i(-1, 1), MapData.Kind.FARM, MapData.State.RUINED)
	s.map.surface[Vector2i(0, 1)] = MapData.Surface.SCARRED
	s.landings.append({"hex": Vector2i(2, -1)})
	var got: Array = Rules.candidates(s, t0, Rules.FARM)
	check(got == [Vector2i(1, -1), Vector2i(1, 0), Vector2i(1, 1)], "Farm candidates: own camp + natural meadow/hills next to land, sorted (got %s)" % [got])
	got = Rules.candidates(s, t1, Rules.FARM)
	check(got == [Vector2i(-1, 0)], "town 1's Farm candidates: its own camp only (got %s)" % [got])
	got = Rules.candidates(s, t0, Rules.CLEAR)
	check(got.is_empty(), "no natural forest next to land -> no Clear candidates (got %s)" % [got])

	var c := _tiny({
		HOME: MEADOW,
		Vector2i(1, 0): FOREST,  # natural: yes
		Vector2i(0, 1): FOREST,  # SCARRED: no
		Vector2i(-1, 0): FOREST,  # own camp: no (Clear), yes (Farm)
		Vector2i(-2, 0): FOREST,  # next to the own camp: yes
		Vector2i(0, -1): MEADOW,  # meadow: Farm only
		Vector2i(2, 0): FOREST,  # 2 from home, next to nothing owned: no
	})
	var tc: Dictionary = Rules.new_town(c, HOME)
	_camp(c, Vector2i(-1, 0), 0)
	c.map.surface[Vector2i(0, 1)] = MapData.Surface.SCARRED
	got = Rules.candidates(c, tc, Rules.CLEAR)
	check(got == [Vector2i(-2, 0), Vector2i(1, 0)], "Clear candidates: natural unimproved forest next to land (got %s)" % [got])
	got = Rules.candidates(c, tc, Rules.FARM)
	check(got == [Vector2i(-1, 0), Vector2i(0, -1)], "Farm candidates beside forests (got %s)" % [got])


# 3. town land includes owned hexes
func _g2_town_land() -> void:
	var s := _tiny({HOME: MEADOW, Vector2i(1, 0): MEADOW, Vector2i(2, 0): MEADOW, Vector2i(-1, 0): MEADOW, Vector2i(-3, 0): MEADOW})
	var t0: Dictionary = Rules.new_town(s, HOME)
	var t1: Dictionary = Rules.new_town(s, Vector2i(-3, 0))
	_farm(s, Vector2i(1, 0), 0)
	_farm(s, Vector2i(-1, 0), 1)
	var land: Array = Rules.town_land(s, t0)
	land.sort()
	check(land == [HOME, Vector2i(1, 0)], "town_land = home + owned hexes (got %s)" % [land])
	land = Rules.town_land(s, t1)
	land.sort()
	check(land == [Vector2i(-3, 0), Vector2i(-1, 0)], "town 1's land (got %s)" % [land])
	check(Vector2i(2, 0) in Rules.candidates(s, t0, Rules.FARM), "a meadow next to an owned farm, 2 from home, is a candidate")
	check(Rules.pick_intent(s, t0) == {"kind": Rules.FARM, "target": Vector2i(2, 0)}, "and it's picked")


# 4. rooted-only filter
func _g2_rooted_only() -> void:
	var rows := {}
	_ring(HOME, rows, MEADOW)
	var s := _tiny(rows)
	Rules.new_town(s, HOME)
	s.roots[Vector2i(0, 1)] = true
	var always := true
	for sd in 10:
		for tn in [1, 2, 5]:
			s.seed = sd
			s.turn = tn
			if Rules.pick_intent(s, s.towns[0]) != {"kind": Rules.FARM, "target": Vector2i(0, 1)}:
				always = false
	check(always, "with one rooted candidate among 6, it is always picked (30 seed/turn pairs)")

	# a root on a candidate of the other kind doesn't filter this kind
	var rows2 := {}
	_ring(HOME, rows2, MEADOW)
	rows2[Vector2i(1, -1)] = FOREST
	var f := _tiny(rows2)
	Rules.new_town(f, HOME)
	f.roots[Vector2i(1, -1)] = true
	var seen := {}
	for sd in 20:
		f.seed = sd
		var i: Dictionary = Rules.pick_intent(f, f.towns[0])
		check(i.kind == Rules.FARM and i.target != Vector2i(1, -1), "rooted forest doesn't pull a Farm intent (seed %d)" % sd)
		seen[i.target] = true
	check(seen.size() >= 2, "Farm picks vary when no Farm candidate is rooted (got %d)" % seen.size())


# 5. exact pick
func _g2_exact_pick() -> void:
	var rows := {}
	_ring(HOME, rows, MEADOW)
	_ring(Vector2i(10, 0), rows, MEADOW)
	var s := _tiny(rows)
	Rules.new_town(s, HOME)
	Rules.new_town(s, Vector2i(10, 0))
	var seen := {}
	for sd in 20:
		for tn in [1, 4]:
			s.seed = sd
			s.turn = tn
			for t in s.towns:
				var list: Array = Hex.neighbors(t.home)
				list.sort()
				var want: Vector2i = list[Rules.rng(sd, tn, "intent", t.id).randi_range(0, list.size() - 1)]
				var got: Dictionary = Rules.pick_intent(s, t)
				check(got == {"kind": Rules.FARM, "target": want}, "pick = sorted[rng(seed, turn, intent, id)] (seed %d, turn %d, town %d): want %s, got %s" % [sd, tn, t.id, want, got])
				seen[want] = true
	check(seen.size() >= 6, "picks spread over the candidates (got %d distinct)" % seen.size())


# 6. clear
func _g2_clear() -> void:
	var c := Vector2i(1, 0)
	var s := _tiny({HOME: MEADOW, c: FOREST}, 5)
	s.spirit = "tide"  # D2a: the base rule (Moss's Deep roots keep a rooted forest)
	Rules.new_town(s, HOME)
	s.roots[c] = true
	_set_intent(s, 0, Rules.CLEAR, c)
	Rules.resolve_settlers(s)
	check(_has_imp(s, c, MapData.Kind.LUMBER_CAMP), "Clear: COMPLETE lumber camp")
	check(s.map.surface[c] == MapData.Surface.CLEARED, "Clear: surface CLEARED")
	check(s.owner.get(c, -1) == 0, "Clear: town owns the camp")
	check(not s.worked.has(c), "Clear: a camp is not worked")
	check(not s.roots.has(c), "Clear: the root on it is torn")
	check(_mentions(s, c), "Clear: an event mentions %s (events %s)" % [c, s.events])
	check(s.map.improvements.has(c) and s.map.improvements[c].turn == Rules.layout_turn(s, c), "Clear: camp turn = layout_turn")


# 7. farm
func _g2_farm() -> void:
	var c := Vector2i(1, 0)
	var s := _tiny({HOME: MEADOW, c: MEADOW}, 3)
	Rules.new_town(s, HOME)
	_set_intent(s, 0, Rules.FARM, c)
	Rules.resolve_settlers(s)
	check(_has_imp(s, c, MapData.Kind.FARM), "Farm: COMPLETE farm on the meadow")
	check(s.map.surface[c] == MapData.Surface.FARMLAND, "Farm: FARMLAND")
	check(s.owner.get(c, -1) == 0, "Farm: town owns it")
	check(s.worked.get(c, -1) == 1, "Farm: worked 1 after the resolve (built 0, overwork +1), got %s" % s.worked.get(c))
	check(s.map.improvements.has(c) and s.map.improvements[c].turn == Rules.layout_turn(s, c), "Farm: turn = layout_turn")

	var f := _tiny({HOME: MEADOW, c: FOREST}, 3)
	Rules.new_town(f, HOME)
	_camp(f, c, 0)
	_set_intent(f, 0, Rules.FARM, c)
	Rules.resolve_settlers(f)
	check(_has_imp(f, c, MapData.Kind.FARM), "Farm on own camp: the camp becomes a COMPLETE farm")
	check(f.map.terrain[c] == FOREST and f.map.surface[c] == MapData.Surface.FARMLAND, "Farm on own camp: FARMLAND on forest terrain")
	check(f.owner.get(c, -1) == 0 and f.worked.get(c, -1) == 1, "Farm on own camp: owned, worked 1")


# 8. fizzle
func _g2_fizzle() -> void:
	var c := Vector2i(1, 0)
	var s := _tiny({HOME: MEADOW, c: MEADOW, Vector2i(2, 0): MEADOW})
	Rules.new_town(s, HOME)
	Rules.new_town(s, Vector2i(2, 0))
	_set_intent(s, 0, Rules.FARM, c)
	_set_intent(s, 1, Rules.FARM, c)
	Rules.resolve_settlers(s)
	check(_has_imp(s, c, MapData.Kind.FARM) and s.owner.get(c, -1) == 0, "same target: the lower id gets it")
	check(s.worked.get(c, -1) == 1, "same target: the higher id doesn't rebuild it (worked 1)")
	check(not 1 in s.owner.values(), "same target: the higher id owns nothing")
	check(s.events.size() >= 2, "same target: both outcomes logged (events %s)" % [s.events])

	var sc := _tiny({HOME: MEADOW, c: MEADOW})
	Rules.new_town(sc, HOME)
	sc.map.surface[c] = MapData.Surface.SCARRED
	_set_intent(sc, 0, Rules.FARM, c)
	Rules.resolve_settlers(sc)
	check(not sc.map.improvements.has(c) and sc.map.surface[c] == MapData.Surface.SCARRED, "scarred target: fizzles, hex unchanged")
	check(not sc.owner.has(c) and not sc.worked.has(c), "scarred target: no owner/worked")
	check(sc.events.size() >= 1, "scarred target: fizzle logged")

	var cl := _tiny({HOME: MEADOW, c: FOREST})
	Rules.new_town(cl, HOME)
	_camp(cl, c, 0)
	_set_intent(cl, 0, Rules.CLEAR, c)
	Rules.resolve_settlers(cl)
	check(_has_imp(cl, c, MapData.Kind.LUMBER_CAMP) and cl.map.surface[c] == MapData.Surface.CLEARED, "Clear on an already-cleared hex fizzles")


# 9. overwork
func _g2_overwork() -> void:
	var c := Vector2i(1, 0)
	var s := _tiny(_with_spare({HOME: MEADOW, c: MEADOW}))
	_keep_going(s)
	Rules.new_town(s, HOME)
	_set_intent(s, 0, Rules.FARM, c)
	Rules.resolve_settlers(s)
	check(_has_imp(s, c, MapData.Kind.FARM) and s.worked.get(c, -1) == 1, "overwork: built on turn 1, worked 1")
	_set_intent(s, 0, Rules.IDLE, null)
	Rules.resolve_settlers(s)
	check(_has_imp(s, c, MapData.Kind.FARM) and s.worked.get(c, -1) == 2 and s.owner.get(c, -1) == 0, "overwork: turn 2, worked 2, still a farm")
	_set_intent(s, 0, Rules.IDLE, null)
	Rules.resolve_settlers(s)
	check(not s.map.improvements.has(c), "overwork: end of turn 3, the farm is gone")
	check(s.map.surface[c] == MapData.Surface.SCARRED, "overwork: SCARRED")
	check(not s.owner.has(c) and not s.worked.has(c), "overwork: owner/worked erased")
	check(s.turn == 4, "overwork: 3 resolves -> turn 4")

	# pre-worked farms: 2 -> scarred, 1 -> 2
	var p := _tiny({HOME: MEADOW, Vector2i(1, 0): MEADOW, Vector2i(-1, 0): MEADOW})
	Rules.new_town(p, HOME)
	_farm(p, Vector2i(1, 0), 0)
	_farm(p, Vector2i(-1, 0), 0)
	p.worked[Vector2i(1, 0)] = 2
	p.worked[Vector2i(-1, 0)] = 1
	Rules.resolve_settlers(p)
	check(p.map.surface[Vector2i(1, 0)] == MapData.Surface.SCARRED and not p.worked.has(Vector2i(1, 0)), "worked 2 -> scarred")
	check(p.worked.get(Vector2i(-1, 0), -1) == 2 and _has_imp(p, Vector2i(-1, 0), MapData.Kind.FARM), "worked 1 -> 2")


func _g2_scar() -> void:
	var s := _tiny({HOME: MEADOW, Vector2i(1, 0): FOREST, Vector2i(0, 1): MEADOW, Vector2i(-1, 0): FOREST, Vector2i(0, -1): MEADOW})
	Rules.new_town(s, HOME)
	s.roots[Vector2i(1, 0)] = true
	Rules.scar(s, Vector2i(1, 0))
	check(not s.roots.has(Vector2i(1, 0)) and s.map.surface[Vector2i(1, 0)] == MapData.Surface.SCARRED, "scar: root erased, SCARRED")
	_camp(s, Vector2i(-1, 0), 0)
	Rules.scar(s, Vector2i(-1, 0))
	check(not s.map.improvements.has(Vector2i(-1, 0)) and not s.owner.has(Vector2i(-1, 0)), "scar: camp removed, owner erased")
	check(s.map.surface[Vector2i(-1, 0)] == MapData.Surface.SCARRED, "scar: camp hex SCARRED")
	_farm(s, Vector2i(0, 1), 0)
	s.worked[Vector2i(0, 1)] = 2
	Rules.scar(s, Vector2i(0, 1))
	check(not s.map.improvements.has(Vector2i(0, 1)) and not s.owner.has(Vector2i(0, 1)) and not s.worked.has(Vector2i(0, 1)), "scar: farm removed, owner/worked erased")
	_put(s, Vector2i(0, -1), MapData.Kind.FARM, MapData.State.RUINED)
	Rules.scar(s, Vector2i(0, -1))
	check(not s.map.improvements.has(Vector2i(0, -1)) and s.map.surface[Vector2i(0, -1)] == MapData.Surface.SCARRED, "scar: ruin removed")


## A scar on HOME between farms on a = (0, 1) and b = (1, 0); rivers on the given edges.
func _spread_pair(river_to: Array) -> GameState:
	var s := _tiny({HOME: MEADOW, Vector2i(0, 1): MEADOW, Vector2i(1, 0): MEADOW})
	s.map.surface[HOME] = MapData.Surface.SCARRED
	_put(s, Vector2i(0, 1), MapData.Kind.FARM)
	_put(s, Vector2i(1, 0), MapData.Kind.FARM)
	for n in river_to:
		s.map.rivers.edges[Hex.edge_between(HOME, n)] = 0
	return s


func _scarred(s: GameState, c: Vector2i) -> bool:
	return s.map.surface.get(c, -1) == MapData.Surface.SCARRED and not s.map.improvements.has(c)


# 10. spread
func _g2_spread() -> void:
	var a := Vector2i(0, 1)
	var b := Vector2i(1, 0)
	var s := _spread_pair([])
	Rules.resolve_settlers(s)
	check(_scarred(s, a) and _has_imp(s, b, MapData.Kind.FARM), "spread: only the lowest-(q, r) farmland neighbor scars")
	s = _spread_pair([a])
	check(s.map.rivers.between(HOME, a), "fixture: river between the scar and a")
	Rules.resolve_settlers(s)
	check(_has_imp(s, a, MapData.Kind.FARM) and _scarred(s, b), "spread: a river blocks it -> the next lowest scars")
	s = _spread_pair([a, b])
	Rules.resolve_settlers(s)
	check(_has_imp(s, a, MapData.Kind.FARM) and _has_imp(s, b, MapData.Kind.FARM), "spread: rivers on both edges -> no spread")

	# NATURAL and DIRT never scar
	var nd := _tiny({HOME: MEADOW, Vector2i(1, 0): MEADOW, Vector2i(0, 1): MEADOW, Vector2i(-1, 0): FOREST, Vector2i(0, -1): HILLS})
	nd.map.surface[HOME] = MapData.Surface.SCARRED
	_put(nd, Vector2i(0, 1), MapData.Kind.VILLAGE)
	var before := nd.map.surface.duplicate()
	Rules.resolve_settlers(nd)
	Rules.resolve_settlers(nd)
	check(nd.map.surface == before, "spread: NATURAL and DIRT neighbors never scar")

	# no chaining within a step
	var ch := _tiny({HOME: MEADOW, Vector2i(1, 0): MEADOW, Vector2i(2, 0): MEADOW, Vector2i(3, 0): MEADOW})
	ch.map.surface[HOME] = MapData.Surface.SCARRED
	for q in [1, 2, 3]:
		_put(ch, Vector2i(q, 0), MapData.Kind.FARM)
	var counts := []
	for i in 3:
		Rules.resolve_settlers(ch)
		counts.append(ch.map.surface.values().count(MapData.Surface.SCARRED))
	check(counts == [2, 3, 4], "spread: a chain of farmland scars one hex per resolve (got %s)" % [counts])

	# surfaces scarred earlier in the step count: the second scar moves on to its next neighbor
	var cur := _tiny({HOME: MEADOW, Vector2i(1, 0): MEADOW, Vector2i(2, 0): MEADOW, Vector2i(3, 0): MEADOW})
	cur.map.surface[HOME] = MapData.Surface.SCARRED
	cur.map.surface[Vector2i(2, 0)] = MapData.Surface.SCARRED
	_put(cur, Vector2i(1, 0), MapData.Kind.FARM)
	_put(cur, Vector2i(3, 0), MapData.Kind.FARM)
	Rules.resolve_settlers(cur)
	check(_scarred(cur, Vector2i(1, 0)) and _scarred(cur, Vector2i(3, 0)), "spread: a neighbor scarred earlier this step is skipped for the next")

	# spreading removes camps, farms and ruins, and erases owner/worked
	var rm := _tiny({Vector2i(0, 0): MEADOW, Vector2i(1, 0): FOREST, Vector2i(6, 0): MEADOW,
		Vector2i(10, 0): MEADOW, Vector2i(11, 0): MEADOW, Vector2i(20, 0): MEADOW, Vector2i(21, 0): MEADOW})
	Rules.new_town(rm, Vector2i(6, 0))
	for sc in [Vector2i(0, 0), Vector2i(10, 0), Vector2i(20, 0)]:
		rm.map.surface[sc] = MapData.Surface.SCARRED
	_camp(rm, Vector2i(1, 0), 0)
	_put(rm, Vector2i(11, 0), MapData.Kind.FARM, MapData.State.RUINED)
	_farm(rm, Vector2i(21, 0), 0)
	Rules.resolve_settlers(rm)
	check(_scarred(rm, Vector2i(1, 0)) and not rm.owner.has(Vector2i(1, 0)), "spread: camp removed, owner erased")
	check(_scarred(rm, Vector2i(11, 0)), "spread: ruined farm removed")
	check(_scarred(rm, Vector2i(21, 0)) and not rm.owner.has(Vector2i(21, 0)) and not rm.worked.has(Vector2i(21, 0)), "spread: farm removed, owner/worked erased")


# 11. recovery
func _g2_recovery() -> void:
	var s := _tiny({HOME: MEADOW, Vector2i(3, 0): MEADOW, Vector2i(6, 0): MEADOW, Vector2i(9, 0): MEADOW, Vector2i(12, 0): MEADOW})
	for h in [HOME, Vector2i(3, 0), Vector2i(6, 0), Vector2i(9, 0), Vector2i(12, 0)]:
		Rules.new_town(s, h)
	s.towns[0].resolve = 3
	s.towns[1].resolve = Rules.MAX_RESOLVE
	s.towns[2].resolve = 3
	s.towns[2].hit = true
	s.towns[3].resolve = 2
	s.towns[3].alive = false
	s.towns[4].resolve = 2
	s.towns[4].alive = false
	s.towns[4].hit = true
	Rules.resolve_settlers(s)
	check(s.towns[0].resolve == 4, "recovery: unhit 3 -> 4")
	check(s.towns[1].resolve == Rules.MAX_RESOLVE, "recovery: full (MAX_RESOLVE) stays full")
	check(s.towns[2].resolve == 3, "recovery: hit town stays 3")
	check(s.towns[3].resolve == 2 and not s.towns[3].alive, "recovery: dead unhit town doesn't recover")
	check(s.towns[4].resolve == 2 and not s.towns[4].alive, "recovery: dead hit town unchanged")
	check(s.towns.all(func(t): return t.hit == false), "recovery: hit cleared on every town")
	Rules.resolve_settlers(s)
	check(s.towns[2].resolve == 4, "recovery: last turn's hit town recovers next turn")
	check(s.towns[0].resolve == Rules.MAX_RESOLVE and s.towns[1].resolve == Rules.MAX_RESOLVE, "recovery: caps at MAX_RESOLVE")


# 12. landing
func _g2_landing() -> void:
	var h := Vector2i(0, 0)
	var s := _tiny(_with_spare({h: MEADOW, Vector2i(5, 0): MEADOW}))
	Rules.new_town(s, Vector2i(5, 0))
	s.next_wave = 0
	s.roots[SPARE[0]] = true
	s.landings.append({"hex": h})
	check(Rules.legal_landing(s, h), "fixture: landing hex is legal")
	Rules.resolve_settlers(s)
	check(s.towns.size() == 2, "landing: a town is created (towns %d)" % s.towns.size())
	if s.towns.size() == 2:
		var t: Dictionary = s.towns[1]
		check(t.id == 1 and t.home == h and t.resolve == Rules.MAX_RESOLVE and t.hit == false and t.alive == true, "landing: new town id 1, home, full resolve, alive (got %s)" % t)
	check(_has_imp(s, h, MapData.Kind.VILLAGE) and s.map.surface[h] == MapData.Surface.DIRT, "landing: COMPLETE village on DIRT")
	check(s.map.improvements.has(h) and s.map.improvements[h].turn == Rules.layout_turn(s, h), "landing: village turn = layout_turn")
	check(s.next_wave == 1, "landing: next_wave advanced")
	check(s.turn == 2 and s.landings.is_empty(), "landing: landings cleared (no wave due on turn 2)")


func _moved_map(with_town: bool) -> GameState:
	var s := _tiny({HOME: MEADOW, Vector2i(1, 0): MEADOW, Vector2i(-1, 0): FOREST, Vector2i(0, 1): FOREST,
		Vector2i(-2, 0): MEADOW, Vector2i(3, 0): MEADOW})
	if with_town:
		Rules.new_town(s, Vector2i(3, 0))
	s.next_wave = 0
	s.roots[HOME] = true
	s.landings.append({"hex": HOME})
	return s


# 13. landing moved / skipped
func _g2_landing_moved() -> void:
	var s := _moved_map(true)
	var keys: Array = s.map.terrain.keys()
	keys.sort()
	var best: Variant = null
	for c in keys:
		if Rules.legal_landing(s, c) and (best == null or Hex.distance(c, HOME) < Hex.distance(best, HOME)):
			best = c
	check(best == Vector2i(1, 0) and Hex.distance(best, Vector2i(3, 0)) < Rules.LANDING_SPACING, "fixture: nearest legal hex is (1, 0), within spacing of a town")
	Rules.resolve_settlers(s)
	check(s.towns.size() == 2 and s.towns[-1].home == best, "moved landing: town on the nearest legal hex %s" % [best])
	check(_has_imp(s, Vector2i(1, 0), MapData.Kind.VILLAGE) and not s.map.improvements.has(HOME), "moved landing: village there, not on the rooted hex")
	check(s.roots.has(HOME), "moved landing: the root stays")
	check(s.next_wave == 1, "moved landing: next_wave advanced")

	# ties: lowest (q, r)
	var tie := _tiny({HOME: MEADOW, Vector2i(1, 0): MEADOW, Vector2i(0, 1): MEADOW, Vector2i(-1, 1): MEADOW})
	tie.next_wave = 0
	tie.roots[HOME] = true
	tie.landings.append({"hex": HOME})
	Rules.resolve_settlers(tie)
	check(tie.towns.size() == 1 and tie.towns[0].home == Vector2i(-1, 1), "moved landing: distance tie -> lowest (q, r)")

	var none := _moved_map(false)
	for c in [Vector2i(1, 0), Vector2i(-2, 0), Vector2i(3, 0)]:
		none.roots[c] = true
	Rules.resolve_settlers(none)
	check(none.towns.is_empty(), "no legal hex: no town")
	check(not none.events.is_empty(), "no legal hex: the skip is logged")
	check(none.next_wave == 1, "no legal hex: next_wave still advanced")
	check(none.landings.is_empty(), "no legal hex: landings cleared")

	var empty := _tiny({HOME: MEADOW})
	empty.next_wave = 0
	Rules.resolve_settlers(empty)
	check(empty.next_wave == 1, "wave due, no landings: next_wave advanced")
	var not_due := _tiny({HOME: MEADOW})
	not_due.turn = 2
	not_due.next_wave = 1
	Rules.resolve_settlers(not_due)
	check(not_due.next_wave == 1, "no wave due: next_wave unchanged")


# 14. next turn
func _g2_next_turn() -> void:
	var a := Vector2i(1, 0)
	var b := Vector2i(0, 1)
	var landed := {}
	for sd in 10:
		var s := _tiny(_with_spare({HOME: MEADOW, a: MEADOW, b: MEADOW, Vector2i(6, 0): MEADOW}), sd)
		_keep_going(s)
		Rules.new_town(s, HOME)
		Rules.new_town(s, Vector2i(6, 0))
		s.towns[1].alive = false
		_set_intent(s, 1, Rules.FARM, Vector2i(9, 9))
		s.turn = 2
		s.next_wave = 1
		s.phase = GameState.Phase.POWERS
		s.used.append("tremor")
		s.events.append("stale line")
		Rules.resolve_settlers(s)
		check(s.turn == 3, "next turn: turn 3 (seed %d)" % sd)
		check(s.used.is_empty(), "next turn: used cleared (seed %d)" % sd)
		check(s.phase == GameState.Phase.GROWTH, "next turn: phase GROWTH (seed %d)" % sd)
		check(not "stale line" in s.events, "next turn: old events cleared (seed %d)" % sd)
		check(s.next_wave == 1, "next turn: wave 2 not landed yet (seed %d)" % sd)
		check(s.landings.size() == 1 and s.landings[0].hex in [a, b], "next turn: wave due on turn 3 rolled (seed %d, got %s)" % [sd, s.landings])
		check(s.towns[1].intent == {"kind": Rules.FARM, "target": Vector2i(9, 9)}, "next turn: dead town's intent untouched (seed %d)" % sd)
		var i: Dictionary = s.towns[0].intent
		check(i == Rules.pick_intent(s, s.towns[0]), "next turn: live town has a fresh intent (seed %d)" % sd)
		if s.landings.size() == 1:
			landed[s.landings[0].hex] = true
			check(i.kind == Rules.FARM and i.target in [a, b] and i.target != s.landings[0].hex, "next turn: Farm intent avoids the pending landing (seed %d, intent %s)" % [sd, i])
	check(landed.size() == 2, "fixture: landings fell on both hexes over seeds 0-9")


# 15. determinism
func _g2_determinism() -> void:
	var g: GameState = Rules.new_game(7)
	for i in 4:
		Rules.resolve_settlers(g)
	var gd: int = g.digest()
	var a: GameState = g.clone()
	var b: GameState = g.clone()
	Rules.resolve_settlers(a)
	Rules.resolve_settlers(b)
	check(a.digest() == b.digest() and _snap(a) == _snap(b), "two clones resolve to the same state")
	check(g.digest() == gd, "resolving a clone leaves the original alone")
	check(a.digest() != gd, "resolve changes the state")
	var fresh: GameState = Rules.new_game(7)
	for i in 5:
		Rules.resolve_settlers(fresh)
	check(fresh.digest() == a.digest(), "replay from new_game gives the same state")


# 16. real maps, no player actions
func _g2_real_maps() -> void:
	var scarred_seeds := 0
	var tried_total := 0
	var tried_owned := 0
	var usec := 0
	var runs := 0
	for sd in 30:
		var s: GameState = Rules.new_game(sd)
		var ever_owned := {}  # town id -> true once it owned a hex after some resolve
		var ever_tried := {}  # town id -> true once it had a non-Idle intent
		for i in 12:
			for t in s.towns:
				if t.alive and t.intent.kind != Rules.IDLE:
					ever_tried[t.id] = true
			if s.phase == GameState.Phase.OVER:
				break
			var t0 := Time.get_ticks_usec()
			Rules.resolve_settlers(s)
			usec += Time.get_ticks_usec() - t0
			runs += 1
			for c in s.owner:
				ever_owned[s.owner[c]] = true
		var scars: int = s.map.surface.values().count(MapData.Surface.SCARRED)
		if scars > 0:
			scarred_seeds += 1
		# Since G3 the game can end early (no roots): only a game that saw wave 3 land must have 3 towns.
		if s.next_wave >= 3:
			check(s.towns.size() >= 3, "real map: >= 3 towns once wave 3 landed (seed %d, got %d)" % [sd, s.towns.size()])
		else:
			print("  seed %d: game over on turn %d before wave 3 (%s)" % [sd, s.turn, s.reason])
		# A town can end owning nothing even with candidates left: overwork and spread (steps 2-3)
		# scar its land, even a hex it built in the same resolve. So per town this is printed, not
		# checked; the check below is over all towns that ever had a non-Idle intent.
		var bare := []
		for t in s.towns:
			if not t.alive:
				continue
			if not ever_tried.has(t.id):
				print("  seed %d: town %d at %s never had a candidate" % [sd, t.id, t.home])
			else:
				tried_total += 1
				if ever_owned.has(t.id):
					tried_owned += 1
				else:
					print("  seed %d: town %d at %s had intents but never owned a hex after a resolve" % [sd, t.id, t.home])
			if s.owner.values().count(t.id) == 0:
				var left: bool = not (Rules.candidates(s, t, Rules.FARM).is_empty() and Rules.candidates(s, t, Rules.CLEAR).is_empty())
				bare.append("%d%s" % [t.id, "*" if left else ""])
		if not bare.is_empty():
			print("  seed %d: live towns owning nothing at the end (* = candidates left): %s" % [sd, ", ".join(bare)])
		check(_roots_ok(s), "real map: every root on NATURAL unimproved soil (seed %d)" % sd)
		print("seed %2d: turn %d%s, towns %d, owned farms/camps %d, improvements %d, scars %d, roots %d" % [sd, s.turn, " (over)" if s.phase == GameState.Phase.OVER else "", s.towns.size(), s.owner.size(), s.map.improvements.size(), scars, s.roots.size()])
	check(scarred_seeds >= 27, "real maps: scars on >= 27 of 30 seeds (got %d)" % scarred_seeds)
	check(tried_owned * 10 >= tried_total * 9, "real maps: >= 90%% of towns with intents owned a hex at some point (%d of %d)" % [tried_owned, tried_total])
	print("timing: resolve_settlers %.3f ms (avg of %d)" % [usec / 1000.0 / maxi(runs, 1), runs])


## Since G3, step 6 ends a game with no roots, or with no towns once every wave is in. Tests that
## look past step 6 add this far-off forest (4 hexes, so a scar stays under the 20% loss)
## and root it, with the last wave still pending.
const SPARE: Array[Vector2i] = [Vector2i(-6, 0), Vector2i(-6, 1), Vector2i(-5, 0), Vector2i(-5, -1)]


func _with_spare(rows: Dictionary) -> Dictionary:
	var out := rows.duplicate()
	for c in SPARE:
		out[c] = FOREST
	return out


func _keep_going(s: GameState) -> void:
	s.roots[SPARE[0]] = true
	s.next_wave = mini(s.next_wave, Rules.WAVES.size() - 1)


## G2 review: step order, scar order, dead towns, the farm count, roots under farms, events.
func _g2_review() -> void:
	# overwork comes before spread: a field that scars from overwork spreads in the same resolve
	var a := _tiny({HOME: MEADOW, Vector2i(1, 0): MEADOW, Vector2i(2, 0): MEADOW})
	Rules.new_town(a, HOME)
	_farm(a, Vector2i(1, 0), 0)
	_farm(a, Vector2i(2, 0), 0)
	a.worked[Vector2i(1, 0)] = 2
	Rules.resolve_settlers(a)
	check(_scarred(a, Vector2i(1, 0)) and _scarred(a, Vector2i(2, 0)), "an overworked field spreads its scar the same resolve")
	# scars spread in (q, r) order whatever the map's insertion order
	var b := _tiny({Vector2i(2, 0): MEADOW, Vector2i(1, 0): MEADOW, Vector2i(3, 0): MEADOW, HOME: MEADOW})
	b.map.surface[HOME] = MapData.Surface.SCARRED
	b.map.surface[Vector2i(2, 0)] = MapData.Surface.SCARRED
	_farm(b, Vector2i(1, 0), 0)
	_farm(b, Vector2i(3, 0), 0)
	Rules.resolve_settlers(b)
	check(_scarred(b, Vector2i(1, 0)) and _scarred(b, Vector2i(3, 0)), "scars spread in (q, r) order: both fields scar")
	# a dead town does not act, even with a valid target
	var c := _tiny({HOME: MEADOW, Vector2i(1, 0): MEADOW})
	Rules.new_town(c, HOME)
	c.towns[0]["alive"] = false
	_set_intent(c, 0, Rules.FARM, Vector2i(1, 0))
	Rules.resolve_settlers(c)
	check(not c.map.improvements.has(Vector2i(1, 0)) and not c.owner.has(Vector2i(1, 0)), "a dead town does not act")
	# lumber camps don't count as farms: 2 camps + a meadow + a forest -> FARM
	var d := _tiny({HOME: MEADOW, Vector2i(1, 0): FOREST, Vector2i(-1, 0): FOREST, Vector2i(0, -1): MEADOW, Vector2i(0, 1): FOREST})
	var dt := Rules.new_town(d, HOME)
	_camp(d, Vector2i(1, 0), 0)
	_camp(d, Vector2i(-1, 0), 0)
	check(Rules.pick_intent(d, dt).kind == Rules.FARM, "lumber camps don't count toward FARMS_WANTED")
	# farming a rooted meadow tears the root
	var e := _tiny({HOME: MEADOW, Vector2i(1, 0): MEADOW})
	Rules.new_town(e, HOME)
	e.roots[Vector2i(1, 0)] = true
	_set_intent(e, 0, Rules.FARM, Vector2i(1, 0))
	Rules.resolve_settlers(e)
	check(_has_imp(e, Vector2i(1, 0), MapData.Kind.FARM) and not e.roots.has(Vector2i(1, 0)), "farming a rooted meadow tears the root")
	# events: recovery and next intents are logged
	var f := _tiny(_with_spare({HOME: MEADOW, Vector2i(1, 0): MEADOW}))
	_keep_going(f)
	Rules.new_town(f, HOME)
	f.towns[0]["resolve"] = 3
	Rules.resolve_settlers(f)
	check(f.events.any(func(x): return "recovers" in x), "recovery is logged")
	check(f.events.any(func(x): return "next" in x), "the new intent is logged")


# --- G3: the spirit's side (growth, powers, resolve, end check, income) and the Game session ---

const Game = preload("res://scripts/game.gd")
const ALL_POWERS := ["tremor", "overgrow", "mist", "flood", "thicket", "undertow", "rockslide", "wisp", "dread", "regrow", "windseed",
	"quake", "squall", "wellspring"]  # D5: the 14, in POWERS order
const PLAYTEST_CORE := ["tremor", "overgrow", "mist", "flood"]  # Game._playtest_ok's fixed core: each has a target in a playtest


func _test_g3() -> void:
	_g3_consts()
	_g3_phases()
	_g3_growth()
	_g3_power_refusals()
	_g3_tremor()
	_g3_mist()
	_g3_overgrow()
	_g3_flood()
	_g3_income()
	_g3_end_check()
	_g3_undo()
	_g3_preview_cache()
	_g3_preview_real_maps()
	_g3_determinism()


func _gather() -> Dictionary:
	return {"type": "growth", "option": "gather"}


## Awaken; with `pick` the power to keep (a pick-less Awaken is the HUD's probe: NEED_PICK).
func _awaken(pick: Variant = null) -> Dictionary:
	var a := {"type": "growth", "option": "awaken"}
	if pick != null:
		a.pick = pick
	return a


## Awaken keeping the first power on offer (pick-less if nothing is on offer).
func _awaken_first(s: GameState) -> Dictionary:
	var o := _offer(s)
	return _awaken(o[0] if not o.is_empty() else null)


## Rules.offer(s), reached by name so this file compiles before it exists ([] and one failure if missing).
func _offer(s: GameState) -> Array:
	var R: Script = Rules
	if not R.has_method("offer"):
		if not _offer_missing:
			check(false, "Rules.offer(s) exists")
		_offer_missing = true
		return []
	return R.call("offer", s)


## A Rules constant by name (null if it doesn't exist), so this file compiles before it exists.
func _rc(name: String) -> Variant:
	var R: Script = Rules
	return R.get_script_constant_map().get(name)


## True if `method` of script S takes at least n arguments (so a call with n compiles and runs).
func _takes(S: Script, method: String, n: int) -> bool:
	return S.get_script_method_list().any(func(m): return m.name == method and m.args.size() >= n)


func _spread(c: Vector2i) -> Dictionary:
	return {"type": "growth", "option": "spread", "target": c}


func _pw(id: String, c: Vector2i) -> Dictionary:
	return {"type": "power", "id": id, "target": c}


## Phase POWERS, the given energy, every power owned (nothing left to awaken).
func _g3_ready(s: GameState, energy := 10) -> void:
	s.phase = GameState.Phase.POWERS
	s.energy = energy
	s.powers.assign(ALL_POWERS)


func _imp_at(s: GameState, c: Vector2i, kind: int, state: int) -> bool:
	return s.map.improvements.has(c) and s.map.improvements[c].kind == kind and s.map.improvements[c].state == state


## Town 0 at HOME (farm (0, 1), camp (-1, 0) 2 from the root, intent Farm (0, -1)); the only root at
## (1, 0) FOREST; town 1 at (4, 0), 3 hexes from the root (farm (5, 0), camp (4, -1) 3 from the root).
## Ready: phase POWERS, energy 10, all powers.
func _g3_town_map() -> GameState:
	var s := _tiny({HOME: MEADOW, Vector2i(1, 0): FOREST, Vector2i(0, 1): MEADOW, Vector2i(-1, 0): FOREST,
		Vector2i(0, -1): MEADOW, Vector2i(4, 0): MEADOW, Vector2i(5, 0): MEADOW, Vector2i(4, -1): FOREST})
	Rules.new_town(s, HOME)
	Rules.new_town(s, Vector2i(4, 0))
	s.roots[Vector2i(1, 0)] = true
	_farm(s, Vector2i(0, 1), 0)
	_camp(s, Vector2i(-1, 0), 0)
	_farm(s, Vector2i(5, 0), 1)
	_camp(s, Vector2i(4, -1), 1)
	_set_intent(s, 0, Rules.FARM, Vector2i(0, -1))
	_g3_ready(s)
	return s


## A Game whose state and turn-start snapshot are s (on the Game's own map object).
func _g3_game(s: GameState) -> Game:
	var g: Game = Game.new()
	g.start(0)
	g.state.copy_from(s)
	g.snapshot = g.state.clone()
	return g


## action is refused by legal and by Game.act, and nothing changes.
func _g3_refused(g: Game, action: Dictionary, label: String) -> void:
	var d: int = g.state.digest()
	var n: int = g.log.size()
	check(Rules.legal(g.state, action) != "", "%s: legal gives a reason" % label)
	check(not g.act(action), "%s: act returns false" % label)
	check(g.refusal != "", "%s: refusal is set" % label)
	check(g.state.digest() == d and g.log.size() == n, "%s: nothing changes" % label)


func _g3_consts() -> void:
	check(Rules.GATHER_ENERGY == 3 and Rules.AWAKEN_ENERGY == 1 and Rules.RANGE == 2, "GATHER_ENERGY, AWAKEN_ENERGY, RANGE")
	check(Rules.TREMOR_DAMAGE == 2 and Rules.FLOOD_DAMAGE == 2 and Rules.OVERGROW_DAMAGE == 1, "power damages")
	check(Rules.POWERS == D4_POWERS, "D5: POWERS costs and reaches are the 14 of D5 (got %s)" % [Rules.POWERS])


# 1. phases
func _g3_phases() -> void:
	var s := _tiny({HOME: MEADOW, Vector2i(1, 0): FOREST, Vector2i(2, 0): MEADOW})
	Rules.new_town(s, HOME)
	s.roots[Vector2i(1, 0)] = true
	s.energy = 5
	s.powers.assign(TREMOR_OVERGROW)
	check(s.phase == GameState.Phase.GROWTH, "fixture: phase GROWTH")
	check(Rules.legal(s, _pw("tremor", HOME)) != "", "a power is refused in GROWTH")
	check(Rules.legal(s, _gather()) == "", "gather is legal in GROWTH")
	Rules.apply(s, _gather())
	check(s.phase == GameState.Phase.POWERS, "a growth moves the phase to POWERS")
	for a in [_gather(), _awaken("mist"), _spread(Vector2i(2, 0))]:
		check(Rules.legal(s, a) != "", "a second growth is refused in POWERS: %s" % [a])
	check(Rules.legal(s, _pw("tremor", HOME)) == "", "a power is legal in POWERS")
	s.phase = GameState.Phase.OVER
	for a in [_gather(), _awaken("mist"), _spread(Vector2i(2, 0)), _pw("tremor", HOME)]:
		check(Rules.legal(s, a) != "", "OVER refuses %s" % [a])

	var g: Game = Game.new()
	g.start(0)
	check(not g.end_turn(), "Game: end_turn refused in GROWTH")
	g.state.phase = GameState.Phase.OVER
	var d: int = g.state.digest()
	check(not g.act(_gather()), "Game: act refused when OVER")
	check(g.refusal != "", "Game: refusal set when OVER")
	check(not g.end_turn(), "Game: end_turn refused when OVER")
	check(g.state.digest() == d, "Game: nothing changes when OVER")


## Root (0, 0) FOREST; (1, 0) MEADOW free; (-1, 0) BEACH; (0, -1) HILLS CLEARED; (1, -1) MEADOW with a
## ruined farm but NATURAL ground; (-1, 1) MEADOW rooted; (0, 1) OCEAN; (3, 0) MEADOW far from roots.
func _g3_spread_map() -> GameState:
	var s := _tiny({Vector2i(0, 0): FOREST, Vector2i(1, 0): MEADOW, Vector2i(-1, 0): BEACH, Vector2i(0, -1): HILLS,
		Vector2i(1, -1): MEADOW, Vector2i(-1, 1): MEADOW, Vector2i(3, 0): MEADOW})
	s.roots[Vector2i(0, 0)] = true
	s.roots[Vector2i(-1, 1)] = true
	s.map.surface[Vector2i(0, -1)] = MapData.Surface.CLEARED
	_put(s, Vector2i(1, -1), MapData.Kind.FARM, MapData.State.RUINED)
	s.map.surface[Vector2i(1, -1)] = MapData.Surface.NATURAL
	s.energy = 2
	s.powers.assign(TREMOR_OVERGROW)
	return s


# 2. growth
func _g3_growth() -> void:
	var s := _g3_spread_map()
	Rules.apply(s, _gather())
	check(s.energy == 5, "gather: +3 energy (got %d)" % s.energy)
	check(s.phase == GameState.Phase.POWERS, "gather: phase POWERS")
	check(not s.events.is_empty(), "gather: an event is logged")

	var a := _g3_spread_map()
	var o := _offer(a)
	var p0: String = o[0] if not o.is_empty() else "mist"
	check(Rules.legal(a, _awaken(p0)) == "", "fixture: awaken the first offer %s legal (got %s)" % [p0, Rules.legal(a, _awaken(p0))])
	if Rules.legal(a, _awaken(p0)) == "":
		Rules.apply(a, _awaken(p0))
	check(a.powers == TREMOR_OVERGROW + [p0], "awaken: the pick moves to powers (got %s)" % [a.powers])
	check(a.energy == 3, "awaken: +1 energy (got %d)" % a.energy)
	check(a.phase == GameState.Phase.POWERS, "awaken: phase POWERS")
	for i in Rules.POWERS.size():  # awaken the first offer until nothing is left
		a.phase = GameState.Phase.GROWTH
		var left: Array = Rules.POWERS.keys().filter(func(p): return not p in a.powers)
		if left.is_empty():
			break
		var oi := _offer(a)
		check(oi.size() == mini(Rules.OFFER, left.size()) and oi.all(func(p): return p in left),
			"awaken: the offer is %d of the powers not owned %s (got %s)" % [mini(Rules.OFFER, left.size()), left, oi])
		if left.size() == 1:
			check(oi == left, "awaken: the last power left, %s, is the only one on offer (got %s)" % [left, oi])
		if oi.is_empty() or Rules.legal(a, _awaken(oi[0])) != "":
			break
		Rules.apply(a, _awaken(oi[0]))
		check(a.powers.back() == oi[0], "awaken: %s gained (got %s)" % [oi[0], a.powers])
	var every: Array = a.powers.duplicate()
	every.sort()
	var want_all: Array = Rules.POWERS.keys()
	want_all.sort()
	check(every == want_all, "awaken until none left: every power owned once (got %s)" % [a.powers])
	a.phase = GameState.Phase.GROWTH
	check(Rules.legal(a, _awaken()) == "no powers left to awaken", "awaken refused with every power owned (got %s)" % Rules.legal(a, _awaken()))
	check(Rules.legal(a, _gather()) == "", "fixture: gather still legal then")

	var sp := _g3_spread_map()
	check(Rules.legal(sp, _spread(Vector2i(1, 0))) == "", "spread legal on a free meadow next to a root")
	Rules.apply(sp, _spread(Vector2i(1, 0)))
	check(sp.roots.has(Vector2i(1, 0)) and sp.roots.size() == 3, "spread adds the root (roots %s)" % [sp.roots.keys()])
	check(sp.energy == 2, "spread: energy unchanged")
	check(sp.phase == GameState.Phase.POWERS, "spread: phase POWERS")
	check(_roots_ok(sp), "spread: root invariant holds")

	var bad := {
		Vector2i(-1, 0): "BEACH (not soil)",
		Vector2i(0, 1): "OCEAN",
		Vector2i(50, 50): "off the map",
		Vector2i(0, -1): "CLEARED (not NATURAL)",
		Vector2i(1, -1): "improved (ruin on NATURAL ground)",
		Vector2i(-1, 1): "already rooted",
		Vector2i(0, 0): "the root itself",
		Vector2i(3, 0): "3 from the nearest root",
	}
	for c in bad:
		var r := _g3_spread_map()
		check(Rules.legal(r, _spread(c)) != "", "spread refused on %s %s" % [bad[c], c])
	var h := _g3_spread_map()
	h.map.surface[Vector2i(0, -1)] = MapData.Surface.NATURAL
	check(Rules.legal(h, _spread(Vector2i(0, -1))) == "", "spread legal on NATURAL hills next to a root")


# 3. power refusals
func _g3_power_refusals() -> void:
	var s := _g3_town_map()
	s.powers.assign(TREMOR_OVERGROW)
	var g: Game = _g3_game(s)
	check(Rules.legal(g.state, _pw("tremor", HOME)) == "", "fixture: tremor on HOME legal")
	check(Rules.legal(g.state, _pw("overgrow", Vector2i(0, 1))) == "", "fixture: overgrow on the farm legal")
	_g3_refused(g, _pw("mist", HOME), "mist before awaken (not owned)")
	_g3_refused(g, _pw("nope", HOME), "unknown power")
	_g3_refused(g, _pw("tremor", Vector2i(4, 0)), "tremor on a town 3 from every root")
	_g3_refused(g, _pw("overgrow", Vector2i(4, -1)), "overgrow on a camp 3 from every root")
	_g3_refused(g, _pw("tremor", Vector2i(0, -1)), "tremor on a hex with no town")
	_g3_refused(g, _pw("tremor", Vector2i(0, 1)), "tremor on a farm, not a home")
	_g3_refused(g, _pw("overgrow", Vector2i(1, 0)), "overgrow on a NATURAL hex")
	g.state.used.append("tremor")
	g.state.energy = 1
	_g3_refused(g, _pw("tremor", HOME), "tremor reused this turn (cost 2) with 1 energy")
	g.state.used.clear()
	g.state.energy = 0
	_g3_refused(g, _pw("tremor", HOME), "tremor with 0 energy")
	g.state.energy = 1
	_g3_refused(g, _pw("overgrow", Vector2i(0, 1)), "overgrow (cost 2) with 1 energy")
	g.state.energy = 2
	check(Rules.legal(g.state, _pw("overgrow", Vector2i(0, 1))) == "", "overgrow legal with exactly 2 energy")

	var all := _g3_town_map()
	_set_intent(all, 0, Rules.IDLE, null)
	var ga: Game = _g3_game(all)
	_g3_refused(ga, _pw("mist", HOME), "mist on a town whose intent is idle")
	_g3_refused(ga, _pw("mist", Vector2i(0, -1)), "mist on a hex with no town")
	_g3_refused(ga, _pw("flood", Vector2i(1, 0)), "flood where no river touches")


# 4. tremor, damage, leave
func _g3_tremor() -> void:
	var s := _g3_town_map()
	Rules.apply(s, _pw("tremor", HOME))
	check(s.towns[0].resolve == Rules.MAX_RESOLVE - 2 and s.towns[0].hit, "tremor: -2 and hit (got %s)" % [s.towns[0]])
	check(s.towns[0].alive, "tremor: town still alive at 2")
	check(s.energy == 9 and s.used == ["tremor"], "tremor: pays 1, marked used")
	check(not s.events.is_empty(), "tremor: an event is logged")
	check(s.towns[1].resolve == Rules.MAX_RESOLVE and not s.towns[1].hit, "tremor: other town untouched")
	check(s.phase == GameState.Phase.POWERS, "tremor: still POWERS")

	var l := _g3_town_map()
	l.towns[0]["resolve"] = 1
	l.worked[Vector2i(0, 1)] = 1
	Rules.apply(l, _pw("tremor", HOME))
	var t: Dictionary = l.towns[0]
	check(t.resolve == 0, "tremor at 1: resolve 0, never below (got %d)" % t.resolve)
	check(not t.alive, "resolve 0: the town leaves")
	check(t.intent == {"kind": "idle", "target": null}, "leave: intent idle (got %s)" % [t.intent])
	check(_imp_at(l, HOME, MapData.Kind.VILLAGE, MapData.State.RUINED) and l.map.surface[HOME] == MapData.Surface.DIRT, "leave: village RUINED on DIRT")
	check(_imp_at(l, Vector2i(0, 1), MapData.Kind.FARM, MapData.State.RUINED) and l.map.surface[Vector2i(0, 1)] == MapData.Surface.FARMLAND, "leave: farm RUINED on FARMLAND")
	check(_imp_at(l, Vector2i(-1, 0), MapData.Kind.LUMBER_CAMP, MapData.State.RUINED) and l.map.surface[Vector2i(-1, 0)] == MapData.Surface.CLEARED, "leave: camp RUINED on CLEARED")
	check(not l.owner.has(Vector2i(0, 1)) and not l.owner.has(Vector2i(-1, 0)) and not l.worked.has(Vector2i(0, 1)), "leave: owner/worked erased")
	check(_has_imp(l, Vector2i(5, 0), MapData.Kind.FARM) and l.owner.get(Vector2i(5, 0), -1) == 1, "leave: other town's farm untouched")
	check(l.phase == GameState.Phase.POWERS and l.result == GameState.Result.NONE, "leave: a town remains, no end")
	check(_roots_ok(l), "leave: root invariant")
	l.used.clear()
	check(Rules.legal(l, _pw("tremor", HOME)) != "", "a ruined town's home is no longer a tremor target")

	var d := _g3_town_map()
	Rules.damage(d, d.towns[1], 2)
	check(d.towns[1].resolve == Rules.MAX_RESOLVE - 2 and d.towns[1].hit and d.towns[1].alive, "damage: -2, hit")
	Rules.damage(d, d.towns[1], 10)
	check(d.towns[1].resolve == 0 and not d.towns[1].alive, "damage past 0: resolve 0, leaves")
	check(_imp_at(d, Vector2i(5, 0), MapData.Kind.FARM, MapData.State.RUINED) and not d.owner.has(Vector2i(5, 0)), "damage -> leave ruins its farm")
	check(_imp_at(d, Vector2i(4, -1), MapData.Kind.LUMBER_CAMP, MapData.State.RUINED) and not d.owner.has(Vector2i(4, -1)), "damage -> leave ruins its camp")
	check(d.towns[0].alive and d.towns[0].resolve == Rules.MAX_RESOLVE and not d.towns[0].hit, "damage: town 0 untouched")


# 5. mist
func _g3_mist() -> void:
	var s := _g3_town_map()
	s.towns[0]["resolve"] = 3
	check(Rules.legal(s, _pw("mist", HOME)) == "", "fixture: mist legal on a farming town")
	Rules.apply(s, _pw("mist", HOME))
	check(s.towns[0].intent == {"kind": "idle", "target": null}, "mist: intent idle")
	check(s.towns[0].hit, "mist: hit")
	check(s.energy == 9 and s.used == ["mist"], "mist: pays 1, marked used")
	check(Rules.legal(s, _pw("mist", HOME)) != "", "mist refused on an idle town")
	Rules.resolve_settlers(s)
	check(not s.map.improvements.has(Vector2i(0, -1)) and not s.owner.has(Vector2i(0, -1)), "mist: the town built nothing")
	check(s.towns[0].resolve == 3, "mist: no recovery that resolve (got %d)" % s.towns[0].resolve)
	check(s.phase == GameState.Phase.GROWTH and s.turn == 2, "mist: the game goes on")


## Root (0, 0) FOREST; town 0 at (1, -1) (resolve 4) with farm (1, 0) and camp (0, -1); (-1, 0) SCARRED;
## (-1, 1) ruined camp, no owner; (0, 1) NATURAL meadow; town 1 at (4, 0) (resolve 4).
func _g3_over_map() -> GameState:
	var s := _tiny({Vector2i(0, 0): FOREST, Vector2i(1, -1): MEADOW, Vector2i(1, 0): MEADOW, Vector2i(0, -1): FOREST,
		Vector2i(-1, 0): MEADOW, Vector2i(-1, 1): FOREST, Vector2i(0, 1): MEADOW, Vector2i(4, 0): MEADOW})
	s.roots[Vector2i(0, 0)] = true
	Rules.new_town(s, Vector2i(1, -1))
	Rules.new_town(s, Vector2i(4, 0))
	s.towns[0]["resolve"] = 4
	s.towns[1]["resolve"] = 4
	_farm(s, Vector2i(1, 0), 0)
	_camp(s, Vector2i(0, -1), 0)
	s.map.surface[Vector2i(-1, 0)] = MapData.Surface.SCARRED
	_put(s, Vector2i(-1, 1), MapData.Kind.LUMBER_CAMP, MapData.State.RUINED)
	_g3_ready(s)
	return s


# 6. overgrow
func _g3_overgrow() -> void:
	for c in [Vector2i(1, 0), Vector2i(0, -1)]:
		var s := _g3_over_map()
		Rules.apply(s, _pw("overgrow", c))
		check(not s.map.improvements.has(c) and s.map.surface[c] == MapData.Surface.NATURAL, "overgrow live %s: improvement gone, NATURAL" % c)
		check(not s.owner.has(c) and not s.worked.has(c), "overgrow live %s: owner/worked erased" % c)
		check(s.towns[0].resolve == 3 and s.towns[0].hit, "overgrow live %s: owner -1 and hit" % c)
		check(s.towns[1].resolve == 4 and not s.towns[1].hit, "overgrow live %s: other town untouched" % c)
		check(s.energy == 8 and s.used == ["overgrow"], "overgrow: pays 2, marked used")
		check(_roots_ok(s), "overgrow: root invariant")

	for c in [Vector2i(-1, 0), Vector2i(-1, 1)]:
		var s := _g3_over_map()
		Rules.apply(s, _pw("overgrow", c))
		check(not s.map.improvements.has(c) and s.map.surface[c] == MapData.Surface.NATURAL, "overgrow scar/ruin %s: NATURAL, nothing on it" % c)
		check(s.towns.all(func(t): return t.resolve == 4 and not t.hit), "overgrow scar/ruin %s: no town changes" % c)
		check(_has_imp(s, Vector2i(1, 0), MapData.Kind.FARM) and _has_imp(s, Vector2i(0, -1), MapData.Kind.LUMBER_CAMP), "overgrow %s: other hexes untouched" % c)

	var n := _g3_over_map()
	check(Rules.legal(n, _pw("overgrow", Vector2i(0, 1))) != "", "overgrow refused on a NATURAL hex")
	check(Rules.legal(n, _pw("overgrow", Vector2i(1, -1))) != "", "overgrow refused on a village (DIRT)")

	var k := _g3_over_map()
	k.towns[0]["resolve"] = 1
	Rules.apply(k, _pw("overgrow", Vector2i(1, 0)))
	check(not k.towns[0].alive and k.towns[0].resolve == 0, "overgrow at resolve 1: the town leaves")
	check(_imp_at(k, Vector2i(0, -1), MapData.Kind.LUMBER_CAMP, MapData.State.RUINED) and _imp_at(k, Vector2i(1, -1), MapData.Kind.VILLAGE, MapData.State.RUINED),
		"overgrow -> leave: its camp and village RUINED")
	check(k.map.surface[Vector2i(1, 0)] == MapData.Surface.NATURAL and not k.map.improvements.has(Vector2i(1, 0)), "overgrow -> leave: the overgrown hex stays NATURAL")


## Root and target T = (0, 0) FOREST, a river on its edge to (1, -1) (if river). Town 0 at (2, 0) owns farm
## (1, 0) and camp (1, -1); town 1 at (-2, 0) owns farm (-1, 0); town 2 at (-3, 3) owns farm (-2, 2)
## (2 from T); town 3's village at (-1, 1), next to T. A ruined farm (0, -1), no owner. All resolve 4.
func _g3_flood_map(river: bool) -> GameState:
	var s := _tiny({Vector2i(0, 0): FOREST, Vector2i(1, 0): MEADOW, Vector2i(1, -1): FOREST, Vector2i(-1, 0): MEADOW,
		Vector2i(2, 0): MEADOW, Vector2i(-2, 0): MEADOW, Vector2i(-1, 1): MEADOW, Vector2i(-3, 3): MEADOW,
		Vector2i(-2, 2): MEADOW, Vector2i(0, -1): MEADOW})
	s.roots[Vector2i(0, 0)] = true
	for h in [Vector2i(2, 0), Vector2i(-2, 0), Vector2i(-3, 3), Vector2i(-1, 1)]:
		Rules.new_town(s, h)
	for t in s.towns:
		t["resolve"] = 4
	_farm(s, Vector2i(1, 0), 0)
	_camp(s, Vector2i(1, -1), 0)
	_farm(s, Vector2i(-1, 0), 1)
	_farm(s, Vector2i(-2, 2), 2)
	_put(s, Vector2i(0, -1), MapData.Kind.FARM, MapData.State.RUINED)
	if river:
		s.map.rivers.edges[Hex.edge_between(Vector2i(0, 0), Vector2i(1, -1))] = 0
	_g3_ready(s)
	return s


# 7. flood
func _g3_flood() -> void:
	var dry := _g3_flood_map(false)
	check(Rules.legal(dry, _pw("flood", Vector2i(0, 0))) != "", "flood refused where no river touches")
	var s := _g3_flood_map(true)
	check(s.map.rivers.touches(Vector2i(0, 0)), "fixture: a river touches the target")
	check(Rules.legal(s, _pw("flood", Vector2i(0, 0))) == "", "flood legal on a river hex in range")
	Rules.apply(s, _pw("flood", Vector2i(0, 0)))
	check(s.energy == 7 and s.used == ["flood"], "flood: pays 3, marked used")
	check(_imp_at(s, Vector2i(1, 0), MapData.Kind.FARM, MapData.State.RUINED) and s.map.surface[Vector2i(1, 0)] == MapData.Surface.FARMLAND, "flood: town 0's farm RUINED, FARMLAND")
	check(_imp_at(s, Vector2i(1, -1), MapData.Kind.LUMBER_CAMP, MapData.State.RUINED) and s.map.surface[Vector2i(1, -1)] == MapData.Surface.CLEARED, "flood: town 0's camp RUINED, CLEARED")
	check(_imp_at(s, Vector2i(-1, 0), MapData.Kind.FARM, MapData.State.RUINED), "flood: town 1's farm RUINED")
	for c in [Vector2i(1, 0), Vector2i(1, -1), Vector2i(-1, 0)]:
		check(not s.owner.has(c) and not s.worked.has(c), "flood: owner/worked erased at %s" % c)
	check(s.towns[0].resolve == 2 and s.towns[0].hit, "flood: town 0 lost two hexes, -2 once (got %d)" % s.towns[0].resolve)
	check(s.towns[1].resolve == 2 and s.towns[1].hit, "flood: town 1 lost one hex, -2")
	check(s.towns[2].resolve == 4 and not s.towns[2].hit, "flood: town 2 (farm 2 away) unchanged, not hit")
	check(s.towns[3].resolve == 4 and not s.towns[3].hit, "flood: town 3 (village next to T) unchanged, not hit")
	check(_has_imp(s, Vector2i(-2, 2), MapData.Kind.FARM) and s.owner.get(Vector2i(-2, 2), -1) == 2 and s.worked.get(Vector2i(-2, 2), -1) == 0, "flood: a farm 2 away is untouched")
	check(_has_imp(s, Vector2i(-1, 1), MapData.Kind.VILLAGE) and _has_imp(s, Vector2i(2, 0), MapData.Kind.VILLAGE), "flood: villages stay COMPLETE")
	check(_imp_at(s, Vector2i(0, -1), MapData.Kind.FARM, MapData.State.RUINED), "flood: an un-owned ruin stays a ruin")
	check(s.roots.has(Vector2i(0, 0)) and _roots_ok(s), "flood: the root stays")
	check(s.towns.all(func(t): return t.alive), "flood: every town still alive")


# 8. income
func _g3_income() -> void:
	var want := [1, 1, 2, 2]
	for n in 4:
		var s := _tiny({Vector2i(0, 0): MEADOW, Vector2i(1, 0): FOREST, Vector2i(2, 0): FOREST, Vector2i(3, 0): FOREST})
		s.next_wave = Rules.WAVES.size() - 1  # a wave still pending: no win at step 6
		s.roots[Vector2i(0, 0)] = true
		for i in n:
			s.roots[Vector2i(1 + i, 0)] = true
		s.phase = GameState.Phase.POWERS
		s.energy = 0
		check(Rules.income(s) == want[n], "income with %d rooted forests = %d (got %d)" % [n, want[n], Rules.income(s)])
		Rules.resolve_settlers(s)
		check(s.energy == want[n], "step 7: %d rooted forests -> +%d energy (got %d)" % [n, want[n], s.energy])
		check(s.turn == 2 and s.phase == GameState.Phase.GROWTH and s.result == GameState.Result.NONE, "income: next turn (%d forests)" % n)

	var t := _tiny({Vector2i(0, 0): MEADOW, Vector2i(1, 0): FOREST, Vector2i(2, 0): FOREST, Vector2i(3, 0): MEADOW})
	t.spirit = "tide"  # D2a: the base rule (Moss's Deep roots keep a rooted forest)
	for c in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)]:
		t.roots[c] = true
	Rules.new_town(t, Vector2i(3, 0))
	_set_intent(t, 0, Rules.CLEAR, Vector2i(2, 0))
	t.phase = GameState.Phase.POWERS
	t.energy = 0
	check(Rules.income(t) == 2, "fixture: 2 rooted forests before the resolve")
	Rules.resolve_settlers(t)
	check(not t.roots.has(Vector2i(2, 0)), "fixture: the Clear tore the root")
	check(t.energy == 1, "a root torn during the resolve doesn't count: +1 (got %d)" % t.energy)


# 9. end check
func _g3_end_check() -> void:
	# scars: lose at 5 * scars >= land (20%; OCEAN not land). Land 9 catches a land / 5 integer bug
	# (1 scar would lose), land 10 a 4x or a > bug (2 scars wouldn't), land 11 sits just under 3.
	for pair in [[9, 2], [10, 2], [11, 3]]:
		var land: int = pair[0]
		var k: int = pair[1]
		for scars in [k - 1, k]:
			var rows := {}
			for q in land:
				rows[Vector2i(q, 0)] = MEADOW
			var s := _tiny(rows)
			s.next_wave = Rules.WAVES.size() - 1
			s.roots[Vector2i(0, 0)] = true
			s.phase = GameState.Phase.POWERS
			for i in scars:
				s.map.surface[Vector2i(land - 1 - i, 0)] = MapData.Surface.SCARRED
			Rules.end_check(s, false)
			if scars == k:
				check(s.phase == GameState.Phase.OVER and s.result == GameState.Result.LOSE and s.reason != "", "%d scars of %d land: lose" % [scars, land])
			else:
				check(s.phase == GameState.Phase.POWERS and s.result == GameState.Result.NONE and s.reason == "", "%d scars of %d land: not over" % [scars, land])

	# roots run out: a Farm tears the last root; OVER at step 6 stops step 7
	var r := _tiny({HOME: MEADOW, Vector2i(1, 0): MEADOW})
	Rules.new_town(r, HOME)
	r.roots[Vector2i(1, 0)] = true
	_set_intent(r, 0, Rules.FARM, Vector2i(1, 0))
	r.phase = GameState.Phase.POWERS
	r.energy = 4
	Rules.resolve_settlers(r)
	check(_has_imp(r, Vector2i(1, 0), MapData.Kind.FARM) and r.roots.is_empty(), "fixture: the farm tore the last root")
	check(r.phase == GameState.Phase.OVER and r.result == GameState.Result.LOSE and r.reason != "", "no roots after the resolve: lose")
	check(r.turn == 1 and r.energy == 4, "OVER at step 6: turn not advanced, no income (turn %d, energy %d)" % [r.turn, r.energy])
	var nr := _tiny({HOME: MEADOW})
	nr.next_wave = Rules.WAVES.size() - 1
	Rules.end_check(nr, false)
	check(nr.result == GameState.Result.LOSE, "end_check with no roots: lose")

	# the last turn
	for turn in [11, 12]:
		var s := _tiny({HOME: MEADOW, Vector2i(3, 0): FOREST})
		Rules.new_town(s, HOME)
		s.roots[Vector2i(3, 0)] = true
		s.turn = turn
		s.phase = GameState.Phase.POWERS
		s.energy = 0
		if turn == 12:
			Rules.end_check(s, false)
			check(s.phase == GameState.Phase.POWERS and s.result == GameState.Result.NONE, "turn 12, not final: no lose")
		Rules.resolve_settlers(s)
		if turn == 12:
			check(s.phase == GameState.Phase.OVER and s.result == GameState.Result.LOSE and s.reason != "", "turn-12 resolve with a live town: lose")
			check(s.turn == 12 and s.energy == 0, "turn-12 lose: turn not advanced, no income")
		else:
			check(s.phase == GameState.Phase.GROWTH and s.result == GameState.Result.NONE and s.turn == 12, "turn-11 resolve: the game goes on")
			check(s.energy == 1, "turn-11 resolve: income +1")

	# win: tremor makes the last town leave after the last wave
	for pending in [false, true]:
		var w := _tiny({HOME: MEADOW, Vector2i(1, 0): FOREST})
		Rules.new_town(w, HOME)
		w.towns[0]["resolve"] = 2
		w.roots[Vector2i(1, 0)] = true
		if pending:
			w.next_wave = Rules.WAVES.size() - 1
		_g3_ready(w)
		Rules.apply(w, _pw("tremor", HOME))
		check(not w.towns[0].alive, "fixture: the last town left (pending wave %s)" % pending)
		if pending:
			check(w.phase == GameState.Phase.POWERS and w.result == GameState.Result.NONE, "no win while a wave is pending")
		else:
			check(w.phase == GameState.Phase.OVER and w.result == GameState.Result.WIN and w.reason != "", "last town leaves, all waves done: win mid-turn")
			check(w.turn == 1, "win mid-turn: turn unchanged")
			check(Rules.legal(w, _pw("overgrow", HOME)) != "" and Rules.legal(w, _gather()) != "", "after the win every action is refused")

	# lose beats win
	var nb := _tiny({HOME: MEADOW})
	Rules.end_check(nb, false)
	check(nb.result == GameState.Result.LOSE, "no towns, waves done, no roots: lose beats win")
	var sb := _tiny({Vector2i(0, 0): FOREST, Vector2i(1, 0): MEADOW, Vector2i(2, 0): MEADOW, Vector2i(3, 0): MEADOW})
	sb.roots[Vector2i(0, 0)] = true
	var wb := sb.clone()
	Rules.end_check(wb, false)
	check(wb.result == GameState.Result.WIN and wb.phase == GameState.Phase.OVER, "fixture: no towns, waves done, a root, no scars: win")
	sb.map.surface[Vector2i(3, 0)] = MapData.Surface.SCARRED
	Rules.end_check(sb, false)
	check(sb.result == GameState.Result.LOSE, "no towns, waves done, 1 scar of 4 land: lose beats win")


# 10. Game: undo
func _g3_undo() -> void:
	var s0 := _g3_town_map()
	s0.phase = GameState.Phase.GROWTH
	var g: Game = _g3_game(s0)
	var st: GameState = g.state
	var m: MapData = g.state.map
	var d0: int = g.state.digest()
	var snap_d: int = g.snapshot.digest()
	check(d0 == s0.digest(), "fixture: game state equals the built state")
	check(not g.undo(), "undo with an empty log: false")
	var a1 := _gather()
	var a2 := _pw("tremor", HOME)
	var a3 := _pw("overgrow", Vector2i(0, 1))
	check(g.act(a1), "act gather")
	check(g.log.size() == 1, "act appends to the log")
	check(g.undo(), "undo: true")
	check(g.state.digest() == d0 and g.log.is_empty(), "act + undo restores the turn-start digest")
	check(g.act(a1) and g.undo() and g.state.digest() == d0, "act, undo, act, undo")
	check(is_same(g.state, st) and is_same(g.state.map, m), "same state and map objects after undo")
	check(g.act(a1) and g.act(a2) and g.act(a3), "three acts")
	check(g.snapshot.digest() == snap_d, "acts don't change the snapshot")
	check(g.undo(), "undo after three acts")
	var replay := s0.clone()
	Rules.apply(replay, a1)
	Rules.apply(replay, a2)
	check(g.state.digest() == replay.digest(), "undo pops only the last act: equals acts 1-2 replayed")
	check(g.log == [a1, a2], "log holds acts 1-2")
	check(is_same(g.state, st) and is_same(g.state.map, m), "same objects after acts and undo")
	check(g.end_turn(), "end_turn in POWERS")
	check(is_same(g.state, st) and is_same(g.state.map, m), "same objects after end_turn")
	check(g.log.is_empty() and g.snapshot.digest() == g.state.digest(), "end_turn: log cleared, snapshot = state")
	check(g.state.turn == 2, "end_turn: turn 2")
	check(not g.undo(), "undo after end_turn: false")

	var w := _tiny({HOME: MEADOW, Vector2i(1, 0): FOREST})
	Rules.new_town(w, HOME)
	w.towns[0]["resolve"] = 2
	w.roots[Vector2i(1, 0)] = true
	_g3_ready(w)
	w.phase = GameState.Phase.GROWTH
	var gw: Game = _g3_game(w)
	check(gw.act(_gather()) and gw.act(_pw("tremor", HOME)), "winning acts")
	check(gw.state.result == GameState.Result.WIN, "fixture: the tremor won")
	check(not is_same(gw.preview(), gw.state) and gw.preview().digest() == gw.state.digest(), "preview of a finished game: an unchanged copy")
	check(not gw.end_turn() and gw.refusal != "", "end_turn when over: refused with a reason")
	check(gw.undo(), "undo after a winning play: true")
	check(gw.state.phase == GameState.Phase.POWERS and gw.state.result == GameState.Result.NONE and gw.state.reason == "", "undo a win: POWERS, no result")
	check(gw.state.towns[0].alive and gw.state.towns[0].resolve == 2, "undo a win: the town is back")


# 11a. preview cache
func _g3_preview_cache() -> void:
	var s := _g3_town_map()
	s.phase = GameState.Phase.GROWTH
	var g: Game = _g3_game(s)
	check(g.act(_gather()), "fixture: gather")
	var d: int = g.state.digest()
	var p1: int = g.preview().digest()
	check(g.state.digest() == d, "preview leaves the state alone")
	check(not is_same(g.preview(), g.state), "preview is not the state")
	check(g.preview().digest() == p1, "preview twice: same")
	check(g.act(_pw("tremor", HOME)), "fixture: tremor")
	var p2: int = g.preview().digest()
	var want: GameState = g.state.clone()
	Rules.resolve_settlers(want)
	check(p2 == want.digest(), "preview after an act reflects it")
	check(p2 != p1, "preview after an act differs from before it")
	check(g.undo(), "fixture: undo")
	check(g.preview().digest() == p1, "preview after undo equals the earlier one")


## Scripted play from Game.start(sd) until OVER (cap 15 turns): Awaken the first offer while one lasts,
## else Spread on the first legal target in (q, r) order, else Gather; each power in sorted order on its first legal target; then the preview
## must equal the outcome of end_turn.
func _g3_play(sd: int) -> Dictionary:
	var g: Game = Game.new()
	g.start(sd)
	var keys: Array = g.state.map.terrain.keys()
	keys.sort()
	var turns := 0
	var turn_start: int = g.state.digest()
	while g.state.phase != GameState.Phase.OVER and turns < 15:
		turns += 1
		var growth := _gather()
		if not _offer(g.state).is_empty():
			growth = _awaken_first(g.state)
		else:
			for c in keys:
				if Rules.legal(g.state, _spread(c)) == "":
					growth = _spread(c)
					break
		check(g.act(growth), "play seed %d turn %d: growth %s" % [sd, g.state.turn, growth])
		var ids: Array = g.state.powers.duplicate()
		ids.sort()
		for id in ids:
			for c in keys:
				if g.state.phase != GameState.Phase.POWERS:
					break
				var a := _pw(id, c)
				if Rules.legal(g.state, a) == "":
					check(g.act(a), "play seed %d: act %s" % [sd, a])
					break
		# undo every play back to the turn start, then replay them: same state again
		var played: int = g.state.digest()
		var plays: Array = g.log.duplicate(true)
		while g.undo():
			pass
		check(g.state.digest() == turn_start, "play seed %d turn %d: undo all returns to the turn start" % [sd, g.state.turn])
		for a in plays:
			g.act(a)
		check(g.state.digest() == played, "play seed %d turn %d: replay after undo" % [sd, g.state.turn])
		if g.state.phase == GameState.Phase.OVER:
			break
		var before: int = g.state.digest()
		var p: int = g.preview().digest()
		check(g.state.digest() == before, "play seed %d turn %d: preview leaves the state alone" % [sd, g.state.turn])
		check(g.end_turn(), "play seed %d turn %d: end_turn" % [sd, g.state.turn])
		check(g.state.digest() == p, "play seed %d turn %d: preview == outcome" % [sd, g.state.turn - 1])
		turn_start = g.state.digest()
		if g.state.phase != GameState.Phase.OVER:
			var fresh := g.state.clone()
			Rules.resolve_settlers(fresh)
			check(g.preview().digest() == fresh.digest(), "play seed %d turn %d: end_turn drops the old preview" % [sd, g.state.turn])
		check(_roots_ok(g.state), "play seed %d: root invariant" % sd)
	return {"turns": turns, "result": g.state.result, "reason": g.state.reason, "digest": g.state.digest(),
		"over": g.state.phase == GameState.Phase.OVER}


# 11b. preview == outcome on real maps
func _g3_preview_real_maps() -> void:
	for sd in 10:
		var r := _g3_play(sd)
		check(r.over, "play seed %d: game over within 15 turns" % sd)
		print("g3 seed %d: %d turns, result %s, reason: %s" % [sd, r.turns, GameState.Result.keys()[r.result], r.reason])


# 12. determinism
func _g3_determinism() -> void:
	for sd in [0, 3, 7]:
		var a := _g3_play(sd)
		var b := _g3_play(sd)
		check(a == b, "same scripted game twice gives the same digest, result and reason (seed %d)" % sd)


# --- G4: tuning (MAX_RESOLVE 4, RANGE 2, SPREAD_REACH 2, reusable powers, 20% scar loss) ---

func _test_g4() -> void:
	_g4_consts()
	_g4_spread_reach()
	_g4_reuse()
	_g4_range()
	_g4_scar_threshold()


func _g4_consts() -> void:
	check(Rules.SPREAD_REACH == 2, "SPREAD_REACH")
	check(Rules.REUSE_COST == 1, "REUSE_COST")
	check(Rules.SCAR_LOSE_PER == 5, "SCAR_LOSE_PER")


## Root (0, 0) FOREST; a row of free meadows (1..4, 0); at distance 2 from the root: (-2, 0) BEACH,
## (0, -2) HILLS CLEARED, (2, -2) MEADOW with a ruined farm on NATURAL ground, (-2, 2) MEADOW rooted.
func _g4_spread_map() -> GameState:
	var s := _tiny({Vector2i(0, 0): FOREST, Vector2i(1, 0): MEADOW, Vector2i(2, 0): MEADOW, Vector2i(3, 0): MEADOW,
		Vector2i(4, 0): MEADOW, Vector2i(-2, 0): BEACH, Vector2i(0, -2): HILLS, Vector2i(2, -2): MEADOW, Vector2i(-2, 2): MEADOW})
	s.roots[Vector2i(0, 0)] = true
	s.roots[Vector2i(-2, 2)] = true
	s.map.surface[Vector2i(0, -2)] = MapData.Surface.CLEARED
	_put(s, Vector2i(2, -2), MapData.Kind.FARM, MapData.State.RUINED)
	s.map.surface[Vector2i(2, -2)] = MapData.Surface.NATURAL
	return s


# 1. spread reach
func _g4_spread_reach() -> void:
	var s := _g4_spread_map()
	check(Hex.distance(Vector2i(0, 0), Vector2i(2, 0)) == 2 and Hex.distance(Vector2i(-2, 2), Vector2i(2, 0)) == 4, "fixture: (2, 0) is 2 from the nearest root")
	check(Rules.legal(s, _spread(Vector2i(2, 0))) == "", "spread legal 2 from a root (got %s)" % Rules.legal(s, _spread(Vector2i(2, 0))))
	check(Rules.legal(s, _spread(Vector2i(1, 0))) == "", "spread still legal next to a root")
	check(Rules.legal(s, _spread(Vector2i(3, 0))) != "", "spread refused 3 from the nearest root, with a reason")
	Rules.apply(s, _spread(Vector2i(2, 0)))
	check(s.roots.has(Vector2i(2, 0)) and s.roots.size() == 3 and _roots_ok(s), "spread 2 away adds the root")
	s.phase = GameState.Phase.GROWTH
	check(Rules.legal(s, _spread(Vector2i(4, 0))) == "", "the new root extends the reach: (4, 0) now 2 from a root")

	var bad := {
		Vector2i(-2, 0): "BEACH (not soil)",
		Vector2i(0, -2): "CLEARED (not NATURAL)",
		Vector2i(2, -2): "improved (ruin on NATURAL ground)",
		Vector2i(-2, 2): "already rooted",
	}
	for c in bad:
		var r := _g4_spread_map()
		check(Hex.distance(Vector2i(0, 0), c) == 2, "fixture: %s is 2 from the root" % c)
		check(Rules.legal(r, _spread(c)) != "", "spread 2 away refused on %s %s" % [bad[c], c])
	var h := _g4_spread_map()
	h.map.surface[Vector2i(0, -2)] = MapData.Surface.NATURAL
	check(Rules.legal(h, _spread(Vector2i(0, -2))) == "", "spread legal on NATURAL hills 2 from a root")


## Root (0, 0) FOREST; towns 0, 1, 2 at (1, 0), (-1, 0), (0, 1), each next to it. Ready, energy 10.
func _g4_three_towns() -> GameState:
	var s := _tiny({Vector2i(0, 0): FOREST, Vector2i(1, 0): MEADOW, Vector2i(-1, 0): MEADOW, Vector2i(0, 1): MEADOW})
	s.roots[Vector2i(0, 0)] = true
	for h in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1)]:
		Rules.new_town(s, h)
	_g3_ready(s)
	return s


# 2. reuse: each extra use of a power in a turn costs REUSE_COST more
func _g4_reuse() -> void:
	# the same town twice, with exactly enough energy for 1 + 2
	var s := _g3_town_map()
	s.energy = 3
	s.towns[0].resolve = 4  # two tremors take it to 0
	check(Rules.cost(s, "tremor") == 1, "cost: first tremor 1")
	Rules.apply(s, _pw("tremor", HOME))
	check(s.energy == 2, "reuse: first tremor pays 1 (energy %d)" % s.energy)
	check(s.used == ["tremor"], "reuse: used after one tremor (got %s)" % [s.used])
	check(s.towns[0].resolve == 2 and s.towns[0].alive, "reuse: first tremor -2")
	check(Rules.cost(s, "tremor") == 2, "cost: second tremor 2")
	check(Rules.legal(s, _pw("tremor", HOME)) == "", "reuse: a second tremor this turn is legal (got %s)" % Rules.legal(s, _pw("tremor", HOME)))
	Rules.apply(s, _pw("tremor", HOME))
	check(s.energy == 0, "reuse: second tremor pays 2 (energy %d)" % s.energy)
	check(s.used == ["tremor", "tremor"], "reuse: used holds tremor twice (got %s)" % [s.used])
	check(s.towns[0].resolve == 0 and not s.towns[0].alive, "reuse: second tremor -2 more; at 0 the town leaves")

	# costs 1, 2, 3 as uses grow; the raised cost refuses one short; other powers unaffected
	var g: Game = _g3_game(_g4_three_towns())
	check(g.act(_pw("tremor", Vector2i(1, 0))) and g.state.energy == 9, "reuse: tremor 1 pays 1")
	check(g.act(_pw("tremor", Vector2i(-1, 0))) and g.state.energy == 7, "reuse: tremor 2 pays 2")
	check(Rules.cost(g.state, "tremor") == 3, "cost: third tremor 3 (got %d)" % Rules.cost(g.state, "tremor"))
	check(Rules.cost(g.state, "overgrow") == Rules.POWERS.overgrow.cost, "cost: tremor uses don't raise overgrow")
	g.state.energy = 2
	_g3_refused(g, _pw("tremor", Vector2i(0, 1)), "third tremor (cost 3) with 2 energy")
	g.state.energy = 3
	check(Rules.legal(g.state, _pw("tremor", Vector2i(0, 1))) == "", "third tremor legal with exactly 3 energy")
	check(g.act(_pw("tremor", Vector2i(0, 1))) and g.state.energy == 0, "reuse: tremor 3 pays 3")
	check(g.state.used == ["tremor", "tremor", "tremor"], "reuse: used holds tremor three times (got %s)" % [g.state.used])

	# used clears at the next turn: the cost resets
	var n := _g4_three_towns()
	Rules.apply(n, _pw("tremor", Vector2i(1, 0)))
	Rules.apply(n, _pw("tremor", Vector2i(-1, 0)))
	check(Rules.cost(n, "tremor") == 3, "fixture: tremor at cost 3 before the resolve")
	Rules.resolve_settlers(n)
	check(n.turn == 2 and n.phase == GameState.Phase.GROWTH, "fixture: next turn")
	check(n.used.is_empty() and Rules.cost(n, "tremor") == 1, "next turn: used cleared, tremor costs 1 again")
	Rules.apply(n, _gather())
	var e: int = n.energy
	Rules.apply(n, _pw("tremor", Vector2i(0, 1)))
	check(n.energy == e - 1, "next turn: the first tremor pays 1 (energy %d -> %d)" % [e, n.energy])


## Roots (0, 0) FOREST; town 0 at (2, 0) (2 away) with farm (2, -1) (2 away) and farm (3, -1)
## (3 away); town 1 at (-3, 0) (3 away); (-1, 0) MEADOW, 2 from town 1. Ready, energy 10.
func _g4_range_map() -> GameState:
	var s := _tiny({Vector2i(0, 0): FOREST, Vector2i(1, 0): MEADOW, Vector2i(2, 0): MEADOW, Vector2i(2, -1): MEADOW,
		Vector2i(3, -1): MEADOW, Vector2i(-1, 0): MEADOW, Vector2i(-2, 0): MEADOW, Vector2i(-3, 0): MEADOW})
	s.roots[Vector2i(0, 0)] = true
	Rules.new_town(s, Vector2i(2, 0))
	Rules.new_town(s, Vector2i(-3, 0))
	_farm(s, Vector2i(2, -1), 0)
	_farm(s, Vector2i(3, -1), 0)
	_g3_ready(s)
	return s


# 3. power range
func _g4_range() -> void:
	var s := _g4_range_map()
	for pair in [[Vector2i(2, 0), 2], [Vector2i(2, -1), 2], [Vector2i(3, -1), 3], [Vector2i(-3, 0), 3]]:
		check(Hex.distance(Vector2i(0, 0), pair[0]) == pair[1], "fixture: %s is %d from the root" % pair)
	check(Rules.legal(s, _pw("tremor", Vector2i(2, 0))) == "", "tremor legal on a town 2 from a root")
	check(Rules.legal(s, _pw("overgrow", Vector2i(2, -1))) == "", "overgrow legal on a farm 2 from a root")
	var why: String = Rules.legal(s, _pw("tremor", Vector2i(-3, 0)))
	check("out of range" in why, "tremor on a town 3 from a root: out of range (got %s)" % why)
	why = Rules.legal(s, _pw("overgrow", Vector2i(3, -1)))
	check("out of range" in why, "overgrow on a farm 3 from a root: out of range (got %s)" % why)
	check(not s.map.terrain.has(Vector2i(-2, 2)) and Hex.distance(Vector2i(0, 0), Vector2i(-2, 2)) == 2, "fixture: (-2, 2) is 2 away, off the map")
	why = Rules.legal(s, _pw("tremor", Vector2i(-2, 2)))
	check("on the map" in why, "a target off the map is refused as off the map (got %s)" % why)
	Rules.apply(s, _pw("tremor", Vector2i(2, 0)))
	check(s.towns[0].resolve == Rules.MAX_RESOLVE - 2 and s.towns[0].hit, "tremor 2 away hits the town")
	var o := _g4_range_map()
	o.roots[Vector2i(-1, 0)] = true
	check(Rules.legal(o, _pw("tremor", Vector2i(-3, 0))) == "", "range counts from any root: town 1 is 2 from the root at (-1, 0)")


## A row of `land` MEADOW hexes (q = 0 .. land - 1) with a root at (0, 0) FOREST, no towns, every wave in.
func _g4_row(land: int) -> GameState:
	var rows := {}
	for q in land:
		rows[Vector2i(q, 0)] = MEADOW
	rows[Vector2i(0, 0)] = FOREST
	var s := _tiny(rows)
	s.roots[Vector2i(0, 0)] = true
	s.phase = GameState.Phase.POWERS
	return s


# 4. the 20% scar loss, through the settlers phase, and lose beats win
func _g4_scar_threshold() -> void:
	# an overworked farm makes the 2nd scar: 2 of 10 land loses at step 6, 2 of 11 doesn't
	for land in [10, 11]:
		var s := _g4_row(land)
		Rules.new_town(s, Vector2i(2, 0))
		_farm(s, Vector2i(3, 0), 0)
		s.worked[Vector2i(3, 0)] = 2
		s.map.surface[Vector2i(7, 0)] = MapData.Surface.SCARRED
		Rules.resolve_settlers(s)
		var scars: int = s.map.surface.values().count(MapData.Surface.SCARRED)
		check(scars == 2 and _scarred(s, Vector2i(3, 0)), "fixture: overwork makes the 2nd scar (land %d, scars %d)" % [land, scars])
		if land == 10:
			check(s.phase == GameState.Phase.OVER and s.result == GameState.Result.LOSE and s.reason != "", "resolve: 2 scars of 10 land (20%): lose")
			check(s.turn == 1, "resolve: scar loss stops before the next turn")
		else:
			check(s.phase == GameState.Phase.GROWTH and s.result == GameState.Result.NONE and s.turn == 2, "resolve: 2 scars of 11 land (under 20%): the game goes on")

	# lose beats win: no towns, waves done, a root; 1 scar of 10 wins, 2 of 10 lose
	var w := _g4_row(10)
	w.map.surface[Vector2i(9, 0)] = MapData.Surface.SCARRED
	Rules.end_check(w, false)
	check(w.phase == GameState.Phase.OVER and w.result == GameState.Result.WIN, "no towns, waves done, 1 scar of 10 land: win")
	var l := _g4_row(10)
	l.map.surface[Vector2i(9, 0)] = MapData.Surface.SCARRED
	l.map.surface[Vector2i(8, 0)] = MapData.Surface.SCARRED
	Rules.end_check(l, false)
	check(l.phase == GameState.Phase.OVER and l.result == GameState.Result.LOSE, "no towns, waves done, 2 scars of 10 land: lose beats win")


# --- G5: Game.changed (the hexes a view must refresh after start, act, undo, end_turn) ---

const G5_NONE := Vector2i(9999, 9999)  # what a missing Game.changed reads as, so "empty" checks fail too


func _test_g5() -> void:
	_g5_type()
	_g5_start_and_growth()
	_g5_overgrow()
	_g5_undo()
	_g5_end_turn()
	_g5_values()
	_g5_refused()
	_g5_real_maps()
	_g5_review()


## g.changed, read by name so this file compiles before Game.changed exists (_g5_type reports that).
func _g5_changed(g: Game) -> Array:
	var v: Variant = g.get("changed")
	if v is Array:
		return v
	return [G5_NONE]


## Same hexes, same order.
func _g5_eq(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if a[i] != b[i]:
			return false
	return true


## Strictly increasing by (q, r): sorted, no duplicates.
func _g5_sorted(a: Array) -> bool:
	for i in range(1, a.size()):
		var p: Vector2i = a[i - 1]
		var q: Vector2i = a[i]
		if not (p.x < q.x or (p.x == q.x and p.y < q.y)):
			return false
	return true


## The map values changed compares: [surface, improvements by value].
func _g5_vals(m: MapData) -> Array:
	return [m.surface.duplicate(), _imp_vals(m)]


## changed by the spec, from the values before a call and the map after it: hexes whose surface or
## improvement value differs, plus every COMPLETE farm within 2 of one; sorted by (q, r).
func _g5_expected(before: Array, m: MapData) -> Array:
	var surf: Dictionary = before[0]
	var imps: Dictionary = before[1]
	var now := _imp_vals(m)
	var diff := {}
	for c in surf.keys() + m.surface.keys() + imps.keys() + now.keys():
		if surf.get(c) != m.surface.get(c) or imps.get(c) != now.get(c):
			diff[c] = true
	var out := diff.duplicate()
	for c in diff:
		for h in Hex.spiral(c, 2):
			var i: Variant = m.improvements.get(h)
			if i != null and i.kind == MapData.Kind.FARM and i.state == MapData.State.COMPLETE:
				out[h] = true
	var hexes: Array = out.keys()
	hexes.sort_custom(func(a, b): return a.x < b.x or (a.x == b.x and a.y < b.y))
	return hexes


## F (0, 0) MEADOW: town 0's live farm; the root (-1, 1) FOREST and town 0's village (0, -1) and camp
## (1, -1) are 1 away; town 0's farm (2, 0) and a RUINED farm (1, 1) are 2 away; an unowned COMPLETE
## farm (-3, 0) is 3 away. Town 0 resolve 5. Ready: POWERS, energy 10, all powers.
func _g5_over_map() -> GameState:
	var s := _tiny({Vector2i(0, 0): MEADOW, Vector2i(-1, 1): FOREST, Vector2i(0, -1): MEADOW, Vector2i(1, -1): FOREST,
		Vector2i(2, 0): MEADOW, Vector2i(1, 1): MEADOW, Vector2i(-3, 0): MEADOW})
	s.roots[Vector2i(-1, 1)] = true
	Rules.new_town(s, Vector2i(0, -1))
	_farm(s, Vector2i(0, 0), 0)
	_camp(s, Vector2i(1, -1), 0)
	_farm(s, Vector2i(2, 0), 0)
	_put(s, Vector2i(1, 1), MapData.Kind.FARM, MapData.State.RUINED)
	_put(s, Vector2i(-3, 0), MapData.Kind.FARM)
	_g3_ready(s)
	return s


# 0. the member
func _g5_type() -> void:
	var g: Game = Game.new()
	g.start(7)
	var v: Variant = g.get("changed")
	check(v is Array and (v as Array).get_typed_builtin() == TYPE_VECTOR2I, "Game.changed is an Array[Vector2i]")


# 1. start, Gather and Spread change no map data
func _g5_start_and_growth() -> void:
	for sd in [0, 7, 42]:
		var g: Game = Game.new()
		g.start(sd)
		check(_g5_eq(_g5_changed(g), []), "start: changed empty (seed %d)" % sd)
		check(g.act(_gather()), "fixture: gather (seed %d)" % sd)
		check(_g5_eq(_g5_changed(g), []), "gather: changed empty (seed %d)" % sd)

		g.start(sd)
		var keys: Array = g.state.map.terrain.keys()
		keys.sort()
		var target: Variant = null
		for c in keys:
			if Rules.legal(g.state, _spread(c)) == "":
				target = c
				break
		check(target != null, "fixture: a legal spread (seed %d)" % sd)
		if target != null:
			check(g.act(_spread(target)), "fixture: spread (seed %d)" % sd)
			check(_g5_eq(_g5_changed(g), []), "spread (roots aren't map data): changed empty (seed %d)" % sd)

	# start resets a non-empty changed
	var go: Game = _g3_game(_g5_over_map())
	check(go.act(_pw("overgrow", Vector2i(0, 0))), "fixture: overgrow")
	check(not _g5_changed(go).is_empty(), "fixture: overgrow lists hexes")
	go.start(3)
	check(_g5_eq(_g5_changed(go), []), "start after a play: changed empty")


# 2. overgrow a live farm: the hex and the COMPLETE farms within 2
func _g5_overgrow() -> void:
	var g: Game = _g3_game(_g5_over_map())
	check(g.act(_pw("overgrow", Vector2i(0, 0))), "fixture: overgrow the farm")
	check(g.state.towns[0].alive and g.state.towns[0].resolve == 4, "fixture: town 0 hit, still there")
	var ch := _g5_changed(g)
	check(Vector2i(0, 0) in ch, "overgrow: the overgrown hex is listed (got %s)" % [ch])
	check(Vector2i(2, 0) in ch, "overgrow: a COMPLETE farm 2 away is listed (windmill neighbour)")
	check(not Vector2i(-3, 0) in ch, "overgrow: a COMPLETE farm 3 away isn't listed")
	check(not Vector2i(1, 1) in ch, "overgrow: a RUINED farm 2 away isn't listed")
	check(not Vector2i(0, -1) in ch and not Vector2i(1, -1) in ch, "overgrow: an unchanged village and camp 1 away aren't listed")
	check(not Vector2i(-1, 1) in ch, "overgrow: the root next to it isn't listed")
	check(_g5_eq(ch, [Vector2i(0, 0), Vector2i(2, 0)]), "overgrow: changed is exactly [(0, 0), (2, 0)] (got %s)" % [ch])

	# no farm nearby: just the hex
	var s := _g5_over_map()
	s.map.surface[Vector2i(1, 1)] = MapData.Surface.SCARRED
	s.map.improvements.erase(Vector2i(1, 1))
	s.map.clear_improvement(Vector2i(0, 0), MapData.Surface.NATURAL)
	s.owner.erase(Vector2i(0, 0))
	s.worked.erase(Vector2i(0, 0))
	s.map.clear_improvement(Vector2i(2, 0), MapData.Surface.NATURAL)
	s.owner.erase(Vector2i(2, 0))
	s.worked.erase(Vector2i(2, 0))
	var g2: Game = _g3_game(s)
	check(g2.act(_pw("overgrow", Vector2i(1, 1))), "fixture: overgrow a scar")
	check(_g5_eq(_g5_changed(g2), [Vector2i(1, 1)]), "overgrow a scar with no farm within 2: just that hex (got %s)" % [_g5_changed(g2)])


# 3. undo lists what the undone play changed
func _g5_undo() -> void:
	var g: Game = _g3_game(_g5_over_map())
	check(g.act(_pw("overgrow", Vector2i(0, 0))), "fixture: overgrow")
	check(g.undo(), "fixture: undo")
	check(g.state.map.improvements.has(Vector2i(0, 0)), "fixture: the farm is back")
	var ch := _g5_changed(g)
	check(_g5_eq(ch, [Vector2i(0, 0), Vector2i(2, 0)]), "undo overgrow: the farm and its farm neighbour (got %s)" % [ch])

	# undo of a later play only: the earlier one stays, so isn't listed
	var s := _g5_over_map()
	s.phase = GameState.Phase.GROWTH
	var g2: Game = _g3_game(s)
	check(g2.act(_gather()) and g2.act(_pw("overgrow", Vector2i(0, 0))) and g2.act(_pw("tremor", Vector2i(0, -1))), "fixture: gather, overgrow, tremor")
	check(g2.undo(), "fixture: undo the tremor")
	check(_g5_eq(_g5_changed(g2), []), "undo a tremor (no map change) after an overgrow: changed empty (got %s)" % [_g5_changed(g2)])
	check(g2.undo(), "fixture: undo the overgrow")
	check(_g5_eq(_g5_changed(g2), [Vector2i(0, 0), Vector2i(2, 0)]), "then undo the overgrow: its hexes (got %s)" % [_g5_changed(g2)])


## A radius-5 MEADOW island. Town 0 at HOME, intent Farm (1, 0); its farm (-1, 0) worked 2 (overworks);
## a scar (4, 0) next to CLEARED (5, 0) (spreads); an unowned COMPLETE farm (1, -2), 2 from (1, 0); an
## unowned COMPLETE farm (-4, 3), 3 from (-1, 0); town 1 at (5, -4), intent Clear (5, -5) FOREST; root (-4, 0).
func _g5_turn_map() -> GameState:
	var rows := {}
	for c in Hex.spiral(Vector2i.ZERO, 5):
		rows[c] = MEADOW
	rows[Vector2i(5, -5)] = FOREST
	var s := _tiny(rows)
	s.roots[Vector2i(-4, 0)] = true
	Rules.new_town(s, HOME)
	Rules.new_town(s, Vector2i(5, -4))
	_farm(s, Vector2i(-1, 0), 0)
	s.worked[Vector2i(-1, 0)] = 2
	s.map.surface[Vector2i(4, 0)] = MapData.Surface.SCARRED
	s.map.surface[Vector2i(5, 0)] = MapData.Surface.CLEARED
	_put(s, Vector2i(1, -2), MapData.Kind.FARM)
	_put(s, Vector2i(-4, 3), MapData.Kind.FARM)
	_set_intent(s, 0, Rules.FARM, Vector2i(1, 0))
	_set_intent(s, 1, Rules.CLEAR, Vector2i(5, -5))
	_g3_ready(s)
	return s


# 4. End turn: towns' targets, overwork and spread scars, farm neighbours; nothing unchanged
func _g5_end_turn() -> void:
	var g: Game = _g3_game(_g5_turn_map())
	check(g.end_turn(), "fixture: end turn")
	var m: MapData = g.state.map
	check(_has_imp(g.state, Vector2i(1, 0), MapData.Kind.FARM) and _has_imp(g.state, Vector2i(5, -5), MapData.Kind.LUMBER_CAMP),
		"fixture: town 0 farmed (1, 0), town 1 cleared (5, -5)")
	check(m.surface[Vector2i(-1, 0)] == MapData.Surface.SCARRED and m.surface[Vector2i(5, 0)] == MapData.Surface.SCARRED,
		"fixture: (-1, 0) overworked, the scar spread to (5, 0)")
	check(g.state.phase == GameState.Phase.GROWTH and g.state.turn == 2, "fixture: the game goes on")
	var ch := _g5_changed(g)
	check(Vector2i(1, 0) in ch, "end turn: a Farm target is listed")
	check(Vector2i(5, -5) in ch, "end turn: a Clear target is listed")
	check(Vector2i(-1, 0) in ch, "end turn: an overwork scar is listed")
	check(Vector2i(5, 0) in ch, "end turn: a spread scar is listed")
	check(Vector2i(1, -2) in ch, "end turn: a COMPLETE farm 2 from a new farm is listed")
	check(not Vector2i(-4, 3) in ch, "end turn: a COMPLETE farm 3 from the nearest change isn't listed")
	check(not HOME in ch and not Vector2i(5, -4) in ch, "end turn: unchanged villages next to changes aren't listed")
	check(not Vector2i(4, 0) in ch, "end turn: a scar that was already there isn't listed")
	check(not Vector2i(-4, 0) in ch, "end turn: the root isn't listed")
	check(_g5_eq(ch, [Vector2i(-1, 0), Vector2i(1, -2), Vector2i(1, 0), Vector2i(5, -5), Vector2i(5, 0)]),
		"end turn: changed is exactly the 5 hexes, sorted (got %s)" % [ch])


# 5. compared by value
func _g5_values() -> void:
	# act + undo rebuilds every improvement object (copy_from) with equal values: nothing changed
	var s := _g5_over_map()
	s.phase = GameState.Phase.GROWTH
	var g: Game = _g3_game(s)
	check(g.act(_gather()) and g.undo(), "fixture: gather, undo")
	check(_g5_eq(_g5_changed(g), []), "undo restores new but equal improvements: changed empty (got %s)" % [_g5_changed(g)])

	# same kind and state, another turn: changed
	g.state.map.improvements[Vector2i(-3, 0)] = MapData.Improvement.new(MapData.Kind.FARM, MapData.State.COMPLETE, 3)
	check(g.act(_gather()), "fixture: gather")
	check(_g5_eq(_g5_changed(g), []), "gather after an off-the-books edit: changed empty (the edit came before the call)")
	check(g.undo(), "fixture: undo restores the snapshot's turn 0")
	check(_g5_eq(_g5_changed(g), [Vector2i(-3, 0)]), "an improvement replaced by the same kind and state but another turn is listed (got %s)" % [_g5_changed(g)])

	# End turn with no map change: empty, though the state moved on
	var q := _tiny({HOME: MEADOW, Vector2i(1, 0): FOREST, Vector2i(-1, 0): MEADOW})
	Rules.new_town(q, HOME)
	q.roots[Vector2i(1, 0)] = true
	_put(q, Vector2i(-1, 0), MapData.Kind.FARM)
	_g3_ready(q)
	var gq: Game = _g3_game(q)
	check(gq.act(_pw("tremor", HOME)), "fixture: tremor sets changed")
	check(gq.end_turn() and gq.state.turn == 2, "fixture: end turn moves to turn 2")
	check(_g5_eq(_g5_changed(gq), []), "end turn with no surface or improvement change: changed empty (got %s)" % [_g5_changed(gq)])


# 6. refused calls
func _g5_refused() -> void:
	var g: Game = _g3_game(_g5_over_map())
	check(g.act(_pw("overgrow", Vector2i(0, 0))) and not _g5_changed(g).is_empty(), "fixture: overgrow lists hexes")
	check(not g.act(_pw("overgrow", Vector2i(-1, 1))), "fixture: overgrow on NATURAL is refused")
	check(_g5_eq(_g5_changed(g), []), "a refused act: changed empty")

	# a winning play lists the hex and the ruins; then refused End turn and act: empty
	var s := _g5_over_map()
	s.towns[0]["resolve"] = 1
	var gw: Game = _g3_game(s)
	check(gw.act(_pw("overgrow", Vector2i(0, 0))), "fixture: overgrow at resolve 1")
	check(gw.state.phase == GameState.Phase.OVER and gw.state.result == GameState.Result.WIN, "fixture: the town left, game won")
	check(_g5_eq(_g5_changed(gw), [Vector2i(0, -1), Vector2i(0, 0), Vector2i(1, -1), Vector2i(2, 0)]),
		"a town leaving: the overgrown hex and its ruined village, camp and farm (got %s)" % [_g5_changed(gw)])
	check(not gw.end_turn(), "fixture: end turn refused when over")
	check(_g5_eq(_g5_changed(gw), []), "a refused end turn: changed empty")
	var gg: Game = _g3_game(_g5_over_map())
	gg.state.phase = GameState.Phase.GROWTH
	check(gg.act(_pw("overgrow", Vector2i(0, 0))) == false, "fixture: a power in GROWTH is refused")
	check(_g5_eq(_g5_changed(gg), []), "a refused act after start: changed empty")


## Runs call (a Game method) and checks changed against the spec; returns changed.
func _g5_step(g: Game, call: Callable, label: String) -> Array:
	var before := _g5_vals(g.state.map)
	var ok: bool = call.call()
	check(ok, "%s: accepted" % label)
	var ch := _g5_changed(g)
	var want := _g5_expected(before, g.state.map)
	check(_g5_eq(ch, want), "%s: changed %s, expected %s" % [label, ch, want])
	check(_g5_sorted(ch), "%s: changed sorted by (q, r), no duplicates" % label)
	return ch


# 7. real maps: every act, undo and End turn lists exactly the spec's hexes, sorted
func _g5_real_maps() -> void:
	var nonempty := 0
	var ends := 0
	for sd in 6:
		var g: Game = Game.new()
		g.start(sd)
		var keys: Array = g.state.map.terrain.keys()
		keys.sort()
		var turns := 0
		while g.state.phase != GameState.Phase.OVER and turns < 15:
			turns += 1
			var growth := _gather()
			if not _offer(g.state).is_empty():
				growth = _awaken_first(g.state)
			else:
				for c in keys:
					if Rules.legal(g.state, _spread(c)) == "":
						growth = _spread(c)
						break
			_g5_step(g, func(): return g.act(growth), "seed %d turn %d growth %s" % [sd, g.state.turn, growth.option])
			var ids: Array = g.state.powers.duplicate()
			ids.sort()
			for id in ids:
				for c in keys:
					if g.state.phase != GameState.Phase.POWERS:
						break
					var a := _pw(id, c)
					if Rules.legal(g.state, a) == "":
						_g5_step(g, func(): return g.act(a), "seed %d turn %d %s %s" % [sd, g.state.turn, id, c])
						break
			if g.log.size() > 1:
				var last: Dictionary = g.log[-1].duplicate(true)
				_g5_step(g, func(): return g.undo(), "seed %d turn %d undo" % [sd, g.state.turn])
				_g5_step(g, func(): return g.act(last), "seed %d turn %d redo" % [sd, g.state.turn])
			if g.state.phase == GameState.Phase.OVER:
				break
			var ech := _g5_step(g, func(): return g.end_turn(), "seed %d turn %d end turn" % [sd, g.state.turn])
			ends += 1
			if not ech.is_empty():
				nonempty += 1
	check(nonempty >= 5, "real maps: End turn changed hexes at least 5 times (got %d of %d)" % [nonempty, ends])


## G5 review: F9 survives undo, a refused undo clears changed, windmill reach is a hex distance,
## stale refusals clear, the scar limit matches end_check.
func _g5_review() -> void:
	var s := _tiny({HOME: MEADOW, Vector2i(1, 0): MEADOW, Vector2i(0, 1): MEADOW, Vector2i(2, 2): MEADOW,
		Vector2i(1, 1): MEADOW, Vector2i(2, 1): MEADOW})
	Rules.new_town(s, HOME)
	_farm(s, Vector2i(1, 0), 0)
	s.roots[Vector2i(0, 1)] = true
	s.towns[0].intent = {"kind": Rules.IDLE, "target": null}
	_put(s, Vector2i(2, 2), MapData.Kind.FARM)  # a complete farm 3 from (1, 0) on a diagonal offset
	s.next_wave = Rules.WAVES.size() - 1
	s.powers.assign(ALL_POWERS)
	var g: Game = _g3_game(s)
	g.add_energy(5)
	var e: int = g.state.energy
	check(g.act(_gather()) and g.undo() and g.state.energy == e, "F9 energy survives an undo")
	check(g.state.phase == GameState.Phase.GROWTH, "fixture: back in growth")
	check(g.act(_gather()), "fixture: gather")
	check(g.act(_pw("overgrow", Vector2i(1, 0))), "fixture: overgrow the farm")
	check(not Vector2i(2, 2) in _g5_changed(g), "a farm 3 away (offset (1, 2)) is not a windmill neighbour")
	g.act(_pw("overgrow", Vector2i(50, 50)))
	check(g.refusal != "", "fixture: a refused act")
	g.state.towns[0].intent = {"kind": Rules.FARM, "target": Vector2i(1, 0)}
	check(g.end_turn() and g.refusal == "", "a successful end turn clears the last refusal")
	check(not _g5_changed(g).is_empty(), "fixture: the end turn changed the map")
	check(not g.undo() and _g5_changed(g).is_empty(), "a refused undo leaves changed empty")
	for land in [9, 10, 11, 101]:
		var lim := Rules.scar_limit(land)
		check(Rules.SCAR_LOSE_PER * lim >= land and Rules.SCAR_LOSE_PER * (lim - 1) < land, "scar_limit(%d) is the first losing count" % land)


# --- Action bar: Rules.targets(s, action) = every map hex c with legal(s, action + {target: c}) == "", sorted ---

func _test_action_bar() -> void:
	_ab_type()
	_ab_real_maps()
	_ab_real_games()
	_ab_town_map()
	_ab_phases()
	_ab_energy()
	_ab_owned()
	_ab_pure()


## Rules as a plain Script, so calls by name compile.
func _ab_rules() -> Script:
	return Rules


func _ab_has_targets() -> bool:
	return _ab_rules().get_script_method_list().any(func(m): return m.name == "targets")


## Rules.targets, called by name so this file compiles before it exists (_ab_type reports that).
func _targets(s: GameState, a: Dictionary) -> Array:
	if not _ab_has_targets():
		return [G5_NONE]
	return _ab_rules().call("targets", s, a)


## The spec by brute force: every map hex the action is legal on, sorted.
func _ab_brute(s: GameState, a: Dictionary) -> Array:
	var out := []
	for c in s.map.terrain:
		var b := a.duplicate()
		b["target"] = c
		if Rules.legal(s, b) == "":
			out.append(c)
	out.sort()
	return out


## targets equals the brute-force scan and is sorted; returns it.
func _ab_match(s: GameState, a: Dictionary, label: String) -> Array:
	var got := _targets(s, a)
	var want := _ab_brute(s, a)
	check(_g5_eq(got, want), "%s: targets = brute-force legal scan (want %s, got %s)" % [label, want, got])
	check(_g5_sorted(got), "%s: targets sorted by (q, r)" % label)
	return got


func _ab_pa(id: String) -> Dictionary:
	return {"type": "power", "id": id}


func _ab_spread() -> Dictionary:
	return {"type": "growth", "option": "spread"}


# 0. the function exists and returns Array[Vector2i]
func _ab_type() -> void:
	check(_ab_has_targets(), "Rules.targets exists")
	if not _ab_has_targets():
		return
	var v: Variant = _ab_rules().call("targets", Rules.new_game(7), _ab_spread())
	check(v is Array and (v as Array).get_typed_builtin() == TYPE_VECTOR2I, "Rules.targets returns an Array[Vector2i]")


# 1. real games: spread in GROWTH, every power in POWERS (all owned, plenty of energy) match the scan
func _ab_real_maps() -> void:
	for sd in [0, 7, 42]:
		var g: Game = Game.new()
		g.start(sd)
		var s: GameState = g.state
		var sp := _ab_match(s, _ab_spread(), "seed %d GROWTH spread" % sd)
		check(not sp.is_empty(), "seed %d: spread has targets at game start" % sd)
		for id in Rules.POWERS:
			check(_targets(s, _ab_pa(id)).is_empty(), "seed %d GROWTH: %s has no targets" % [sd, id])
		check(g.act(_gather()), "fixture: gather (seed %d)" % sd)
		s.powers.assign(ALL_POWERS)
		s.energy = 20
		check(_targets(s, _ab_spread()).is_empty(), "seed %d POWERS: spread has no targets" % sd)
		for id in Rules.POWERS:
			_ab_match(s, _ab_pa(id), "seed %d POWERS %s" % [sd, id])


# 2. real games over several turns (Gather + End turn): every power matches the scan each turn, and
# tremor and overgrow have targets at some point
func _ab_real_games() -> void:
	var found := {}
	for sd in 10:
		var g: Game = Game.new()
		g.start(sd)
		for _t in Rules.LAST_TURN:
			if g.state.phase == GameState.Phase.OVER or not g.act(_gather()):
				break
			g.state.powers.assign(ALL_POWERS)
			g.state.energy = 20
			for id in Rules.POWERS:
				if not _ab_match(g.state, _ab_pa(id), "seed %d turn %d %s" % [sd, g.state.turn, id]).is_empty():
					found[id] = true
			g.end_turn()
	check(found.has("tremor"), "tremor has targets on some real game turn (seeds 0-9)")
	check(found.has("overgrow"), "overgrow has targets on some real game turn (seeds 0-9)")


# 3. the town map: exact targets
func _ab_town_map() -> void:
	var s := _g3_town_map()
	check(_g5_eq(_ab_match(s, _ab_pa("tremor"), "town map tremor"), [HOME]), "town map: tremor targets the town in range only")
	check(_g5_eq(_ab_match(s, _ab_pa("mist"), "town map mist"), [HOME]), "town map: mist targets the acting town in range only")
	check(_g5_eq(_ab_match(s, _ab_pa("overgrow"), "town map overgrow"), [Vector2i(-1, 0), Vector2i(0, 1)]),
		"town map: overgrow targets the camp and farm in range")
	check(_ab_match(s, _ab_pa("flood"), "town map flood").is_empty(), "town map: no rivers, no flood targets")


# 4. phases
func _ab_phases() -> void:
	var s := _g3_town_map()
	check(_targets(s, _ab_spread()).is_empty(), "POWERS: spread has no targets")
	s.phase = GameState.Phase.GROWTH
	for id in Rules.POWERS:
		check(_targets(s, _ab_pa(id)).is_empty(), "GROWTH: %s has no targets" % id)
	_ab_match(s, _ab_spread(), "town map GROWTH spread")
	s.phase = GameState.Phase.OVER
	check(_targets(s, _ab_spread()).is_empty(), "OVER: spread has no targets")
	for id in Rules.POWERS:
		check(_targets(s, _ab_pa(id)).is_empty(), "OVER: %s has no targets" % id)
	var g: Game = Game.new()
	g.start(7)
	g.state.phase = GameState.Phase.OVER
	check(_targets(g.state, _ab_spread()).is_empty(), "OVER (real game): spread has no targets")


# 5. energy and reuse cost
func _ab_energy() -> void:
	var s := _g3_town_map()
	for id in ["tremor", "overgrow"]:
		var base: int = Rules.POWERS[id].cost
		s.used.clear()
		s.energy = base - 1
		check(_targets(s, _ab_pa(id)).is_empty(), "%s: energy below cost -> no targets" % id)
		s.energy = base
		check(not _ab_match(s, _ab_pa(id), "%s at energy = cost" % id).is_empty(), "%s: energy = cost -> targets" % id)
		s.used.append(id)
		check(_targets(s, _ab_pa(id)).is_empty(), "%s: used once, energy = base cost -> no targets (reuse costs more)" % id)
		s.energy = base + Rules.REUSE_COST
		check(not _ab_match(s, _ab_pa(id), "%s used once at energy = reuse cost" % id).is_empty(), "%s: used once, energy = base + REUSE_COST -> targets" % id)
	s.used.clear()
	s.energy = 0
	for id in Rules.POWERS:
		check(_targets(s, _ab_pa(id)).is_empty(), "energy 0: %s has no targets" % id)


# 6. powers not awakened
func _ab_owned() -> void:
	var s := _g3_town_map()
	s.powers.assign(["tremor"])
	check(_targets(s, _ab_pa("mist")).is_empty(), "mist not owned -> no targets (it would have one)")
	check(_targets(s, _ab_pa("overgrow")).is_empty(), "overgrow not owned -> no targets (it would have two)")
	check(_g5_eq(_targets(s, _ab_pa("tremor")), [HOME]), "the owned power still has its targets")
	var g: Game = Game.new()
	g.start(7)
	check(g.act(_gather()), "fixture: gather")
	g.state.energy = 20
	check(not "flood" in g.state.powers, "fixture: flood not owned at game start")
	check(_targets(g.state, _ab_pa("flood")).is_empty(), "flood at game start -> no targets")


# 7. targets changes neither the state nor the action
func _ab_pure() -> void:
	var s := _g3_town_map()
	var cases := [[GameState.Phase.POWERS, _ab_pa("tremor")], [GameState.Phase.POWERS, _ab_pa("overgrow")],
		[GameState.Phase.POWERS, _ab_spread()], [GameState.Phase.GROWTH, _ab_spread()], [GameState.Phase.GROWTH, _ab_pa("mist")]]
	for cs in cases:
		s.phase = cs[0]
		var a: Dictionary = cs[1]
		var a0 := a.duplicate(true)
		var d: int = s.digest()
		var snap := _snap(s)
		_targets(s, a)
		check(s.digest() == d and _snap(s) == snap, "targets leaves the state unchanged (%s)" % [a0])
		check(a == a0 and not a.has("target"), "targets leaves the action unchanged, no target added (%s)" % [a0])


# --- Settler playback: Rules.settle (one step of the settlers phase) and Game.begin_end_turn /
# next_step (End turn one step at a time; the result equals end_turn's) ---

const SP_MOVING := "the settlers are still moving"


func _test_settler_playback() -> void:
	if _sp_rules_ok():
		_sp_consts()
		_sp_no_clear()
		_sp_steps_split()
		_sp_rules_over()
		_sp_rules_real_maps()
	if _sp_game_ok():
		_sp_game_idle()
		_sp_game_refusals()
		_sp_game_guards()
		_sp_game_real_maps()


func _sp_rules_ok() -> bool:
	var ok := _ab_rules().get_script_method_list().any(func(m): return m.name == "settle")
	check(ok, "Rules.settle exists")
	var n: Variant = _ab_rules().get_script_constant_map().get("SETTLER_STEPS")
	check(n != null, "Rules.SETTLER_STEPS exists")
	return ok and n != null


func _sp_game_ok() -> bool:
	var g: Game = Game.new()
	g.start(0)
	var ok := true
	for m in ["begin_end_turn", "next_step"]:
		check(g.has_method(m), "Game.%s exists" % m)
		ok = ok and g.has_method(m)
	check(g.get("resolving") is bool, "Game.resolving exists and is a bool")
	check(g.get("step") is int, "Game.step exists and is an int")
	return ok and g.get("resolving") is bool and g.get("step") is int


## Rules.settle and Game's new members, by name so this file compiles before they exist.
func _settle(s: GameState, step: int) -> void:
	_ab_rules().call("settle", s, step)


func _sp_steps() -> int:
	return _ab_rules().get_script_constant_map().get("SETTLER_STEPS", 7)


func _sp_begin(g: Game) -> bool:
	return g.call("begin_end_turn")


func _sp_next(g: Game) -> Dictionary:
	return g.call("next_step")


func _sp_resolving(g: Game) -> bool:
	return g.get("resolving") == true


## The settlers phase by hand: clear events, then settle 1..SETTLER_STEPS, stopping once OVER.
## Returns the steps applied.
func _sp_stepwise(b: GameState) -> Array:
	var done := []
	b.events.clear()
	for i in range(1, _sp_steps() + 1):
		_settle(b, i)
		done.append(i)
		if b.phase == GameState.Phase.OVER:
			break
	return done


## Hexes whose surface or improvement value differs between `before` (_g5_vals) and m, as a set.
func _sp_diff(before: Array, m: MapData) -> Dictionary:
	var surf: Dictionary = before[0]
	var imps: Dictionary = before[1]
	var now := _imp_vals(m)
	var out := {}
	for c in surf.keys() + m.surface.keys() + imps.keys() + now.keys():
		if surf.get(c) != m.surface.get(c) or imps.get(c) != now.get(c):
			out[c] = true
	return out


## One turn of the scripted bot (as _g3_play): Awaken the first offer while one lasts, else Spread on the first
## legal hex in (q, r) order, else Gather; then each owned power, sorted, on its first legal hex.
func _sp_play_turn(g: Game, keys: Array) -> void:
	var growth := _gather()
	if not _offer(g.state).is_empty():
		growth = _awaken_first(g.state)
	else:
		for c in keys:
			if Rules.legal(g.state, _spread(c)) == "":
				growth = _spread(c)
				break
	check(g.act(growth), "bot: growth %s" % [growth])
	var ids: Array = g.state.powers.duplicate()
	ids.sort()
	for id in ids:
		for c in keys:
			if g.state.phase != GameState.Phase.POWERS:
				return
			var a := _pw(id, c)
			if Rules.legal(g.state, a) == "":
				g.act(a)
				break


# 0. the step count
func _sp_consts() -> void:
	check(_ab_rules().get_script_constant_map().get("SETTLER_STEPS") == 7, "Rules.SETTLER_STEPS == 7")


# 1. settle does not clear the events
func _sp_no_clear() -> void:
	var s := _g5_turn_map()
	s.events.assign(["earlier"])
	_settle(s, 1)
	check(s.events.size() > 1 and s.events[0] == "earlier", "settle(s, 1) appends to the events, keeps earlier ones (got %s)" % [s.events])


# 2. each step does its own part only: towns act, overwork, spread, ..., next turn
func _sp_steps_split() -> void:
	var s := _g5_turn_map()
	s.events.clear()
	_settle(s, 1)
	check(_has_imp(s, Vector2i(1, 0), MapData.Kind.FARM) and _has_imp(s, Vector2i(5, -5), MapData.Kind.LUMBER_CAMP),
		"step 1: the towns farm (1, 0) and clear (5, -5)")
	check(s.map.surface[Vector2i(-1, 0)] != MapData.Surface.SCARRED, "step 1: the overworked farm is not scarred yet")
	check(s.map.surface[Vector2i(5, 0)] != MapData.Surface.SCARRED, "step 1: the scar has not spread yet")
	_settle(s, 2)
	check(s.map.surface[Vector2i(-1, 0)] == MapData.Surface.SCARRED, "step 2: the overworked farm scars")
	check(s.map.surface[Vector2i(5, 0)] != MapData.Surface.SCARRED, "step 2: the scar has not spread yet")
	_settle(s, 3)
	check(s.map.surface[Vector2i(5, 0)] == MapData.Surface.SCARRED, "step 3: the scar spreads to (5, 0)")
	for i in range(4, 7):
		_settle(s, i)
		check(s.turn == 1 and s.phase == GameState.Phase.POWERS, "step %d: still turn 1, POWERS" % i)
	_settle(s, 7)
	check(s.turn == 2 and s.phase == GameState.Phase.GROWTH, "step 7: turn 2, GROWTH")
	var whole := _g5_turn_map()
	Rules.resolve_settlers(whole)
	check(s.digest() == whole.digest() and s.events == whole.events, "steps 1-7 one by one == resolve_settlers")


# 3. a turn lost at step 6 skips step 7
func _sp_rules_over() -> void:
	var late := _tiny({HOME: MEADOW, Vector2i(3, 0): FOREST})
	Rules.new_town(late, HOME)
	late.roots[Vector2i(3, 0)] = true
	late.turn = Rules.LAST_TURN
	late.phase = GameState.Phase.POWERS
	var torn := _tiny({HOME: MEADOW, Vector2i(1, 0): MEADOW})
	Rules.new_town(torn, HOME)
	torn.roots[Vector2i(1, 0)] = true
	_set_intent(torn, 0, Rules.FARM, Vector2i(1, 0))
	torn.phase = GameState.Phase.POWERS
	torn.energy = 4
	for pair in [["turn 12 with a live town", late], ["the last root torn", torn]]:
		var label: String = pair[0]
		var s: GameState = pair[1]
		var a := s.clone()
		var b := s.clone()
		Rules.resolve_settlers(a)
		var done := _sp_stepwise(b)
		check(a.phase == GameState.Phase.OVER and a.result == GameState.Result.LOSE, "fixture (%s): resolve_settlers loses" % label)
		check(done == [1, 2, 3, 4, 5, 6], "%s: OVER after step 6 (steps %s)" % [label, done])
		check(b.phase == GameState.Phase.OVER and b.result == GameState.Result.LOSE, "%s: stepwise loses" % label)
		check(b.turn == s.turn and b.energy == s.energy, "%s: step 7 skipped: turn %d, energy %d unchanged" % [label, s.turn, s.energy])
		check(a.digest() == b.digest() and _snap(a) == _snap(b), "%s: stepwise == resolve_settlers" % label)
		check(a.events == b.events, "%s: same events" % label)


# 4. real maps: before every End turn of bot play, resolve_settlers == settle 1..7 on a clone
func _sp_rules_real_maps() -> void:
	var turns := 0
	var overs := 0
	for sd in 8:
		var g: Game = Game.new()
		g.start(sd)
		var keys: Array = g.state.map.terrain.keys()
		keys.sort()
		for _t in 15:
			if g.state.phase == GameState.Phase.OVER:
				break
			_sp_play_turn(g, keys)
			if g.state.phase != GameState.Phase.POWERS:
				break
			var a := g.state.clone()
			var b := g.state.clone()
			Rules.resolve_settlers(a)
			var t0: int = b.turn
			b.events.clear()
			var done := []
			for i in range(1, _sp_steps() + 1):
				_settle(b, i)
				done.append(i)
				if i < 7:
					check(b.turn == t0, "seed %d turn %d: step %d keeps the turn" % [sd, t0, i])
				if b.phase == GameState.Phase.OVER:
					break
			var label := "seed %d turn %d" % [sd, t0]
			check(a.digest() == b.digest(), "%s: stepwise digest == resolve_settlers" % label)
			check(_snap(a) == _snap(b), "%s: stepwise fields == resolve_settlers" % label)
			check(a.events == b.events, "%s: stepwise events == resolve_settlers" % label)
			if b.phase == GameState.Phase.OVER:
				overs += 1
				check(done == [1, 2, 3, 4, 5, 6] and b.turn == t0, "%s: game over stops after step 6 (steps %s)" % [label, done])
			else:
				check(done == [1, 2, 3, 4, 5, 6, 7] and b.turn == t0 + 1, "%s: 7 steps, next turn (steps %s)" % [label, done])
			turns += 1
			g.end_turn()
	check(turns >= 40, "real maps: compared at least 40 turns (got %d)" % turns)
	check(overs >= 1, "real maps: at least one game ends in the settlers phase (got %d)" % overs)


# 5. next_step when not resolving: {}
func _sp_game_idle() -> void:
	var g: Game = Game.new()
	g.start(7)
	check(not _sp_resolving(g), "a new game is not resolving")
	check(g.get("step") == 0, "a new game: step 0")
	check(_sp_next(g).is_empty(), "next_step on a new game: {}")
	check(g.act(_gather()), "fixture: gather")
	var d: int = g.state.digest()
	check(_sp_next(g).is_empty(), "next_step in POWERS before begin_end_turn: {}")
	check(g.state.digest() == d, "an idle next_step changes nothing")


# 6. begin_end_turn refuses as end_turn does
func _sp_game_refusals() -> void:
	var g: Game = Game.new()
	g.start(7)
	var d: int = g.state.digest()
	check(not _sp_begin(g), "begin_end_turn in GROWTH: false")
	check(g.refusal == "choose growth first", "begin_end_turn in GROWTH: 'choose growth first' (got '%s')" % g.refusal)
	check(not _sp_resolving(g) and g.state.digest() == d, "begin_end_turn in GROWTH: not resolving, nothing changes")
	var o: Game = Game.new()
	o.start(7)
	o.state.phase = GameState.Phase.OVER
	o.snapshot = o.state.clone()
	check(not _sp_begin(o), "begin_end_turn when OVER: false")
	check(o.refusal == "the game is over", "begin_end_turn when OVER: 'the game is over' (got '%s')" % o.refusal)
	check(not _sp_resolving(o), "begin_end_turn when OVER: not resolving")
	check(_sp_next(o).is_empty(), "next_step after a refused begin: {}")


# 7. while resolving, nothing else moves; the turn then finishes as end_turn's would
func _sp_game_guards() -> void:
	var s := _g5_turn_map()
	s.phase = GameState.Phase.GROWTH
	var g: Game = _g3_game(s)
	var twin: Game = _g3_game(s)
	check(g.act(_gather()) and twin.act(_gather()), "fixture: gather (the log is not empty)")
	g.preview()
	check(_sp_begin(g), "begin_end_turn in POWERS: true")
	check(_sp_resolving(g), "begin_end_turn: resolving")
	check(g.get("step") == 0, "begin_end_turn: step 0")
	check(g.state.events.is_empty(), "begin_end_turn: events cleared")
	check(g.refusal == "", "begin_end_turn: no refusal")
	var r := _sp_next(g)
	check(r.get("step") == 1 and g.get("step") == 1, "the first next_step is step 1 (got %s)" % [r.get("step")])
	check(_sp_resolving(g), "after step 1: still resolving")
	var d: int = g.state.digest()
	var sd: int = g.snapshot.digest()
	var e: int = g.state.energy
	check(not g.act(_pw("tremor", HOME)), "resolving: act(tremor) refused")
	check(g.refusal == SP_MOVING, "resolving: act refusal '%s' (got '%s')" % [SP_MOVING, g.refusal])
	check(not g.act(_gather()) and g.refusal == SP_MOVING, "resolving: act(gather) refused the same")
	check(g.state.digest() == d and g.log.size() == 1, "resolving: refused acts change nothing")
	check(not g.end_turn(), "resolving: end_turn refused")
	check(g.refusal == SP_MOVING, "resolving: end_turn refusal '%s' (got '%s')" % [SP_MOVING, g.refusal])
	check(g.state.digest() == d and _sp_resolving(g), "resolving: a refused end_turn changes nothing")
	check(not g.undo(), "resolving: undo false")
	check(g.state.digest() == d and g.log.size() == 1, "resolving: a refused undo changes nothing")
	g.add_energy(5)
	check(g.state.energy == e and g.state.digest() == d and g.snapshot.digest() == sd, "resolving: add_energy changes nothing")
	check(not _sp_begin(g), "resolving: begin_end_turn false")
	check(g.get("step") == 1 and _sp_resolving(g) and g.state.digest() == d, "resolving: a refused begin changes nothing")
	var steps := [1]
	for _i in 10:
		var q := _sp_next(g)
		if q.is_empty():
			break
		steps.append(q.get("step"))
	check(steps == [1, 2, 3, 4, 5, 6, 7], "the refused calls don't disturb the steps (got %s)" % [steps])
	check(twin.end_turn(), "fixture: twin end_turn")
	check(g.state.digest() == twin.state.digest(), "after the refused calls the turn ends as end_turn's")
	check(not _sp_resolving(g) and g.log.is_empty() and g.refusal == "", "finished: not resolving, log empty, no refusal")
	check(g.act(_gather()), "finished: act works again")


# 8. real maps: twin games, one end_turn, one begin_end_turn + next_step until {}
func _sp_game_real_maps() -> void:
	var turns := 0
	var overs := 0
	var changing := 0
	for sd in 8:
		var g1: Game = Game.new()
		var g2: Game = Game.new()
		g1.start(sd)
		g2.start(sd)
		var keys: Array = g1.state.map.terrain.keys()
		keys.sort()
		for _t in 15:
			if g1.state.phase == GameState.Phase.OVER:
				break
			_sp_play_turn(g1, keys)
			for a in g1.log:
				check(g2.act(a), "seed %d: twin replays %s" % [sd, a])
			if g1.state.phase != GameState.Phase.POWERS:
				break
			var label := "seed %d turn %d" % [sd, g1.state.turn]
			check(g2.state.digest() == g1.state.digest(), "%s: twins equal before End turn" % label)
			g2.preview()  # cached, so finishing must drop it
			var start := _g5_vals(g2.state.map)
			check(g1.end_turn(), "%s: end_turn" % label)
			check(_sp_begin(g2), "%s: begin_end_turn" % label)
			check(_sp_resolving(g2) and g2.get("step") == 0 and g2.state.events.is_empty(), "%s: begin: resolving, step 0, events cleared" % label)
			var steps := []
			var events: Array[String] = []
			var union := {}
			for _i in 10:
				var before := _g5_vals(g2.state.map)
				var n_ev: int = g2.state.events.size()
				var r := _sp_next(g2)
				if r.is_empty():
					break
				var st: Variant = r.get("step")
				steps.append(st)
				var sl := "%s step %s" % [label, st]
				check(g2.get("step") == st, "%s: Game.step == the step returned" % sl)
				check(r.get("events") is Array and r.get("hexes") is Array and r.get("changed") is Array, "%s: events, hexes, changed are Arrays" % sl)
				if not (r.get("events") is Array and r.get("hexes") is Array and r.get("changed") is Array):
					break
				var ev: Array = r.events
				check(ev == g2.state.events.slice(n_ev), "%s: events are the lines this step logged (got %s)" % [sl, ev])
				events.append_array(ev)
				var hx: Array = r.hexes
				var want := _sp_diff(before, g2.state.map)
				var hset := {}
				for c in hx:
					hset[c] = true
					union[c] = true
				check(hset.size() == hx.size() and hset.keys().all(func(c): return want.has(c)) and want.keys().all(func(c): return hset.has(c)),
					"%s: hexes are exactly the hexes this step changed (got %s, want %s)" % [sl, hx, want.keys()])
				var ch: Array = r.changed
				check(hx.all(func(c): return c in ch), "%s: hexes within changed" % sl)
				var wch := _g5_expected(before, g2.state.map)
				check(_g5_eq(ch, wch), "%s: changed = hexes + complete farms within 2, sorted (got %s, want %s)" % [sl, ch, wch])
			var over := g2.state.phase == GameState.Phase.OVER
			var last := 6 if over else 7
			check(steps == range(1, last + 1), "%s: steps 1..%d in order (got %s)" % [label, last, steps])
			check(not _sp_resolving(g2), "%s: finished: not resolving" % label)
			check(_sp_next(g2).is_empty(), "%s: next_step after the turn: {}" % label)
			check(g2.state.digest() == g1.state.digest(), "%s: stepwise digest == end_turn's" % label)
			check(g2.state.events == g1.state.events, "%s: stepwise state events == end_turn's" % label)
			check(events == g1.state.events, "%s: per-step events joined == end_turn's events" % label)
			check(_g5_eq(_g5_changed(g2), _g5_changed(g1)), "%s: Game.changed == end_turn's (got %s, want %s)" % [label, _g5_changed(g2), _g5_changed(g1)])
			check(g2.snapshot.digest() == g1.snapshot.digest() and g2.snapshot.digest() == g2.state.digest(), "%s: snapshot = the new state" % label)
			check(g2.log.is_empty() and g2.refusal == "", "%s: log cleared, no refusal" % label)
			var turn_diff := _sp_diff(start, g2.state.map)
			check(turn_diff.keys().all(func(c): return union.has(c)), "%s: the steps' hexes cover every hex the turn changed" % label)
			if not turn_diff.is_empty():
				changing += 1
			if not over:
				var fresh := g2.state.clone()
				Rules.resolve_settlers(fresh)
				check(g2.preview().digest() == fresh.digest(), "%s: finishing drops the old preview" % label)
			else:
				overs += 1
			turns += 1
	check(turns >= 40, "twin games: compared at least 40 turns (got %d)" % turns)
	check(overs >= 1, "twin games: at least one turn ends the game at step 6 (got %d)" % overs)
	check(changing >= 5, "twin games: at least 5 turns change the map (got %d)" % changing)


# --- Settler playback review: a stale refusal, preview while resolving, start() resets ---

func _test_settler_playback_review() -> void:
	var g := Game.new()
	g.start(7)
	check(g.act({"type": "growth", "option": "gather"}), "review fixture: gather")
	check(not g.act({"type": "power", "id": "tremor"}) and g.refusal != "", "review fixture: a refusal is showing")
	check(g.begin_end_turn(), "review fixture: begin_end_turn")
	check(g.refusal == "", "begin_end_turn clears the last refusal (got '%s')" % g.refusal)
	g.next_step()
	var d := g.state.digest()
	check(g.preview() == g.state and g._preview == null, "preview while resolving: the live state, nothing cached")
	check(g.state.digest() == d, "preview while resolving changes nothing")
	g.start(8)
	check(not g.resolving and g.step == 0, "start() resets resolving and step")
	check(g.act({"type": "growth", "option": "gather"}), "after start() mid-turn: play works")


# --- Card effects: EffectsView.plan(before, after, action) = what a play shows (pure, by name) ---

const CE_PATH := "res://scripts/effects_view.gd"
const CE_MINUS := "−"  # U+2212 MINUS SIGN


func _test_card_effects() -> void:
	var E: Variant = load(CE_PATH) if ResourceLoader.exists(CE_PATH) else null
	check(E != null, "scripts/effects_view.gd exists")
	if E == null:
		return
	var has_plan: bool = (E as Script).get_script_method_list().any(func(m): return m.name == "plan")
	check(has_plan, "EffectsView.plan exists")
	if not has_plan:
		return
	_ce_gather(E)
	_ce_awaken(E)
	_ce_spread(E)
	_ce_tremor(E)
	_ce_overgrow(E)
	_ce_mist(E)
	_ce_flood(E)
	_ce_real_game(E)


## Applies legal action a to s and returns plan(before, s, a); checks plan leaves `before` alone.
func _ce_run(E: Variant, s: GameState, a: Dictionary) -> Array:
	check(Rules.legal(s, a) == "", "effects fixture: %s is legal (%s)" % [a, Rules.legal(s, a)])
	var before := s.clone()
	var d := before.digest()
	Rules.apply(s, a)
	var got: Variant = E.call("plan", before, s, a)
	check(before.digest() == d, "plan(%s) leaves before unchanged" % [a])
	check(got is Array, "plan(%s) returns an Array" % [a])
	return got if got is Array else []


## The effect, without its colour (checked only for type).
func _ce_e(kind: String, hex: Variant = null, hexes: Array = [], text := "") -> Dictionary:
	return {"kind": kind, "hex": hex, "hexes": hexes, "text": text}


func _ce_same(e: Variant, want: Dictionary) -> bool:
	if not e is Dictionary or not e.get("color") is Color:
		return false
	for k in ["kind", "hex", "text"]:
		if typeof(e.get(k)) != typeof(want[k]) or e.get(k) != want[k]:
			return false
	return e.get("hexes") is Array and _g5_eq(e.hexes, want.hexes)


## got is exactly want, in order (every entry with a Color colour).
func _ce_match(got: Array, want: Array, label: String) -> void:
	var ok := got.size() == want.size()
	for i in mini(got.size(), want.size()):
		ok = ok and _ce_same(got[i], want[i])
	check(ok, "%s: plan is %s (got %s)" % [label, want, got])


func _ce_minus(n: int) -> String:
	return CE_MINUS + str(n)


# 1. gather: motes at every root (sorted), then "+3 energy" at the first root
func _ce_gather(E: Variant) -> void:
	var s := _g3_spread_map()  # roots (0, 0) then (-1, 1): keys() is not sorted
	var roots: Array = [Vector2i(-1, 1), Vector2i(0, 0)]
	_ce_match(_ce_run(E, s, _gather()), [_ce_e("motes", null, roots),
		_ce_e("text", roots[0], [], "+%d energy" % Rules.GATHER_ENERGY)], "gather")


# 2. awaken: motes, "+1 energy", "<Power> awakens" (the power picked, whichever of the offer it is)
func _ce_awaken(E: Variant) -> void:
	var roots: Array = [Vector2i(-1, 1), Vector2i(0, 0)]
	var o := _offer(_g3_spread_map())
	check(o.size() >= 2, "effects fixture: the spread map has two or more powers on offer (got %s)" % [o])
	for p in o:
		var s := _g3_spread_map()
		_ce_match(_ce_run(E, s, _awaken(p)), [_ce_e("motes", null, roots),
			_ce_e("text", roots[0], [], "+%d energy" % Rules.AWAKEN_ENERGY),
			_ce_e("text", roots[0], [], "%s awakens" % p.capitalize())], "awaken %s" % p)


# 3. spread: a ring at the new root only
func _ce_spread(E: Variant) -> void:
	_ce_match(_ce_run(E, _g3_spread_map(), _spread(Vector2i(1, 0))), [_ce_e("ring", Vector2i(1, 0))], "spread")


# 4. tremor: shake at the town, its resolve drop at its home; a broken town also leaves
func _ce_tremor(E: Variant) -> void:
	_ce_match(_ce_run(E, _g3_town_map(), _pw("tremor", HOME)),
		[_ce_e("tremor", HOME), _ce_e("text", HOME, [], _ce_minus(2))], "tremor")
	var home := Vector2i(-2, 0)  # town 1 of the flood map, 2 from the root
	var b := _g3_flood_map(false)
	b.towns[1]["resolve"] = 2
	_ce_match(_ce_run(E, b, _pw("tremor", home)), [_ce_e("tremor", home), _ce_e("text", home, [], _ce_minus(2)),
		_ce_e("text", home, [], "Town 1 leaves!")], "tremor breaks town 1")
	var one := _g3_flood_map(false)
	one.towns[1]["resolve"] = 1
	_ce_match(_ce_run(E, one, _pw("tremor", home)), [_ce_e("tremor", home), _ce_e("text", home, [], _ce_minus(1)),
		_ce_e("text", home, [], "Town 1 leaves!")], "tremor on resolve 1: the drop is what was lost (−1)")


# 5. overgrow: a sprout; an owned farm costs its town 1 at its home, unowned land nobody
func _ce_overgrow(E: Variant) -> void:
	_ce_match(_ce_run(E, _g3_over_map(), _pw("overgrow", Vector2i(1, 0))),
		[_ce_e("sprout", Vector2i(1, 0)), _ce_e("text", Vector2i(1, -1), [], _ce_minus(1))], "overgrow a farm")
	_ce_match(_ce_run(E, _g3_over_map(), _pw("overgrow", Vector2i(-1, 0))), [_ce_e("sprout", Vector2i(-1, 0))], "overgrow scarred land")


# 6. mist: mist at the town, "loses its way", no resolve text
func _ce_mist(E: Variant) -> void:
	var got := _ce_run(E, _g3_town_map(), _pw("mist", HOME))
	_ce_match(got, [_ce_e("mist", HOME), _ce_e("text", HOME, [], "loses its way")], "mist")
	check(not got.any(func(e): return e is Dictionary and str(e.get("text")).begins_with(CE_MINUS)), "mist: no resolve text")


## The flood's hexes: the target and its on-map neighbours, sorted.
func _ce_flood_hexes(s: GameState, c: Vector2i) -> Array:
	var out: Array = [c]
	for n in Hex.neighbors(c):
		if s.map.terrain.has(n):
			out.append(n)
	out.sort()
	return out


# 7. flood: the flooded hexes, "−2" once per town that lost land (town 0 lost two, town 1 one)
func _ce_flood(E: Variant) -> void:
	var t := Vector2i(0, 0)
	var s := _g3_flood_map(true)
	var got := _ce_run(E, s, _pw("flood", t))
	var hexes := _ce_flood_hexes(s, t)
	check(hexes.size() == 7, "fixture: the flooded hex and its 6 neighbours are on the map")
	_ce_match(got, [_ce_e("flood", t, hexes), _ce_e("text", Vector2i(2, 0), [], _ce_minus(2)),
		_ce_e("text", Vector2i(-2, 0), [], _ce_minus(2))], "flood two towns")
	check(got.filter(func(e): return e is Dictionary and str(e.get("text")).begins_with(CE_MINUS)).size() == 2,
		"flood: one resolve text per town that lost land")

	var br := _g3_flood_map(true)
	br.towns[1]["resolve"] = 2
	_ce_match(_ce_run(E, br, _pw("flood", t)), [_ce_e("flood", t, hexes), _ce_e("text", Vector2i(2, 0), [], _ce_minus(2)),
		_ce_e("text", Vector2i(-2, 0), [], _ce_minus(2)), _ce_e("text", Vector2i(-2, 0), [], "Town 1 leaves!")], "flood breaks town 1")

	var dry := _g3_flood_map(true)  # nothing owned around the target
	for c in [Vector2i(1, 0), Vector2i(1, -1), Vector2i(-1, 0)]:
		dry.map.clear_improvement(c, MapData.Surface.NATURAL)
		dry.owner.erase(c)
		dry.worked.erase(c)
	_ce_match(_ce_run(E, dry, _pw("flood", t)), [_ce_e("flood", t, hexes)], "flood where no town loses land")


# 8. a real game through Game.act: gather on seed 7 shows motes at its sorted roots
func _ce_real_game(E: Variant) -> void:
	var g: Game = Game.new()
	g.start(7)
	var before := g.state.clone()
	check(g.act(_gather()), "effects fixture: gather on seed 7")
	var roots: Array = g.state.roots.keys()
	roots.sort()
	check(not roots.is_empty(), "effects fixture: seed 7 has roots")
	var got: Variant = E.call("plan", before, g.state, _gather())
	_ce_match(got if got is Array else [], [_ce_e("motes", null, roots), _ce_e("text", roots[0], [], "+%d energy" % Rules.GATHER_ENERGY)],
		"gather on seed 7")


# --- Card effects review: Game.moved (the hexes a call really changed) ---

func _test_card_effects_review() -> void:
	var found := false
	for sd in 40:  # a game where Overgrow can hit a farm
		var g := Game.new()
		g.start(sd)
		for i in 4:
			g.act(_awaken_first(g.state) if i < 2 else _gather())
			g.end_turn()
		if g.state.phase == GameState.Phase.OVER:
			continue
		check(g.act({"type": "growth", "option": "gather"}), "moved fixture: gather (seed %d)" % sd)
		check(g.moved.is_empty(), "gather moves no hex (got %s)" % [g.moved])
		var farms := Rules.targets(g.state, {"type": "power", "id": "overgrow"}).filter(func(c): return g.state.owner.has(c))
		if farms.is_empty():
			continue
		var t: Variant = null
		for c in farms:  # one whose refresh set is wider (a farm nearby), so moved and changed differ
			g.act({"type": "power", "id": "overgrow", "target": c})
			if g.changed.size() > 1:
				t = c
				break
			g.undo()
		if t == null:
			continue
		check(g.moved == [t], "overgrow on a farm: moved is just its hex, not its farm neighbours (got %s, changed %s)" % [g.moved, g.changed])
		check(g.moved.all(func(c): return c in g.changed), "moved ⊆ changed")
		check(g.undo() and g.moved == [t], "undo: moved is the restored hex (got %s)" % [g.moved])
		found = true
		break
	check(found, "moved fixture: a game with an Overgrow target on a farm")


# --- Playtest mode: Game.start_playtest(seed), a mid-game position where every power can be tried ---

func _test_playtest() -> void:
	var n := Game.new()
	n.start(3)
	var pv: Variant = n.get("playtest")
	check(typeof(pv) == TYPE_BOOL and not pv, "playtest is false after start (got %s)" % [pv])
	if not n.has_method("start_playtest"):
		check(false, "Game.start_playtest(seed) exists")
		return
	for sd in 20:
		var g := Game.new()
		g.call("start_playtest", sd)
		var s: GameState = g.state
		check(g.get("playtest") == true, "playtest is true after start_playtest (seed %d)" % sd)
		check(s.phase == GameState.Phase.GROWTH, "playtest starts in GROWTH (seed %d, phase %d)" % [sd, s.phase])
		check(s.energy == 99, "playtest energy is 99 (seed %d, got %d)" % [sd, s.energy])
		for id in ALL_POWERS:
			check(id in s.powers, "playtest owns %s (seed %d, powers %s)" % [id, sd, s.powers])
		for id in Rules.POWERS:
			check(id in s.powers, "playtest owns every POWERS id: %s (seed %d, powers %s)" % [id, sd, s.powers])
		check(s.towns.any(func(t): return t.alive), "playtest has a live town (seed %d)" % sd)
		for r in s.roots:  # placed roots are legal ones
			check(Rules.is_soil(s.map, r) and s.map.surface[r] == MapData.Surface.NATURAL and not s.map.improvements.has(r),
				"playtest: root %s is on untouched soil (seed %d)" % [r, sd])
		for t in s.towns.filter(func(t): return t.alive):
			check(s.roots.keys().any(func(r): return Hex.distance(r, t.home) <= Rules.RANGE), "playtest: a root within range of town %d (seed %d)" % [t.id, sd])
		var f: Vector2i = g.get("playtest_focus")
		check(s.towns.any(func(t): return t.alive and t.home == f), "playtest focus %s is a live town's home (seed %d)" % [f, sd])
		check(not Rules.targets(s, {"type": "growth", "option": "spread"}).is_empty(), "playtest: Spread has a target (seed %d)" % sd)
		var g2 := Game.new()
		g2.call("start_playtest", sd)
		check(g2.state.digest() == s.digest(), "playtest is deterministic (seed %d)" % sd)
		check(g.act(_gather()), "playtest: Gather plays (seed %d, refusal %s)" % [sd, g.refusal])
		for id in PLAYTEST_CORE:
			check(not Rules.targets(s, {"type": "power", "id": id}).is_empty(), "playtest after Gather: %s has a target (seed %d)" % [id, sd])
		var floods := Rules.targets(s, {"type": "power", "id": "flood"})
		check(floods.any(func(c): return s.owner.has(c) or Hex.neighbors(c).any(func(q): return s.owner.has(q))),
			"playtest: a Flood target has a town farm or camp on or next to it (seed %d)" % sd)
		check(floods.any(func(c): return ([c] + Hex.neighbors(c)).any(func(q): return s.owner.has(q) and s.towns[s.owner[q]].home == f)),
			"playtest: Flood can hit a farm or camp of the focus town (seed %d)" % sd)
		if floods.is_empty():
			continue
		var after_gather := s.digest()
		check(g.act(_pw("flood", floods[0])), "playtest: Flood plays on its first target (seed %d)" % sd)
		check(g.undo(), "playtest: undo takes back the Flood (seed %d)" % sd)
		check(g.state.digest() == after_gather, "playtest: undo restores the state right after Gather (seed %d)" % sd)
		check(g.act(_pw("flood", floods[0])), "playtest: Flood plays again after undo (seed %d)" % sd)
	var back := Game.new()
	back.call("start_playtest", 3)
	back.start(3)
	check(back.get("playtest") == false, "start after start_playtest clears playtest")


# --- Save: Game.past, to_save / from_save, encode / decode ---

const GAME_PATH := "res://scripts/game.gd"
const SV_SEED := 15


## The Game script, for its static functions (reached by name so this file compiles without them).
func _sv_script() -> Script:
	return load(GAME_PATH)


func _sv_has(name: String) -> bool:
	return _sv_script().get_script_method_list().any(func(m): return m.name == name)


## Plays the first accepted power on a target (each owned power, each target); false if none plays.
func _sv_power(g: Game) -> bool:
	for id in g.state.powers:
		for c in Rules.targets(g.state, {"type": "power", "id": id}):
			if g.act(_pw(id, c)):
				return true
	return false


## End turn played step by step, as main does.
func _sv_end_steps(g: Game) -> bool:
	if not g.begin_end_turn():
		return false
	for i in 50:
		if not g.resolving:
			break
		g.next_step()
	return not g.resolving


func _sv_load(d: Variant) -> Variant:
	return _sv_script().call("from_save", d)


## A game on SV_SEED, 5 turns played with every kind of move; returns [game, net plays kept].
## (Powers have no target on turn 1: the roots start inland and towns land on the coast.)
func _sv_played() -> Array:
	var g := Game.new()
	g.start(SV_SEED)
	var kept := 0
	# turn 1: Awaken (the first offer); plain End turn
	check(g.act(_awaken_first(g.state)), "save fixture: Awaken plays on turn 1 (%s)" % g.refusal)
	kept += 1
	check(g.end_turn(), "save fixture: End turn 1")
	# turn 2: Awaken, a power, undo it, a power again; End turn step by step
	check(g.act(_awaken_first(g.state)), "save fixture: Awaken plays on turn 2 (%s)" % g.refusal)
	check(_sv_power(g), "save fixture: a power plays on turn 2")
	check(g.undo(), "save fixture: undo takes it back")
	check(g.log.size() == 1, "save fixture: undo left the Awaken")
	check(_sv_power(g), "save fixture: a power plays again after undo")
	kept += 2
	check(_sv_end_steps(g), "save fixture: step-by-step End turn 2 finishes")
	# turn 3: Spread on a target, a power; plain End turn
	var sp := Rules.targets(g.state, {"type": "growth", "option": "spread"})
	check(not sp.is_empty() and g.act(_spread(sp[0] if not sp.is_empty() else Vector2i.ZERO)), "save fixture: Spread plays on turn 3 (%s)" % g.refusal)
	if g.state.phase == GameState.Phase.GROWTH:
		g.act(_gather())
	kept += 1
	if _sv_power(g):
		kept += 1
	check(g.end_turn(), "save fixture: End turn 3")
	# turn 4: Gather, two powers; step by step
	check(g.act(_gather()), "save fixture: Gather plays on turn 4")
	kept += 1
	for i in 2:
		if _sv_power(g):
			kept += 1
	check(_sv_end_steps(g), "save fixture: step-by-step End turn 4 finishes")
	# turn 5: Gather, a power; plain End turn
	check(g.act(_gather()), "save fixture: Gather plays on turn 5")
	kept += 1
	if _sv_power(g):
		kept += 1
	check(g.end_turn(), "save fixture: End turn 5")
	check(g.state.phase == GameState.Phase.GROWTH and g.state.turn == 6, "save fixture: turn 6, GROWTH (turn %d, phase %d)" % [g.state.turn, g.state.phase])
	return [g, kept]


func _test_save() -> void:
	var missing := false
	for f in ["to_save", "from_save", "encode", "decode"]:
		if not _sv_has(f):
			check(false, "Game.%s exists" % f)
			missing = true
	var probe := Game.new()
	probe.start(SV_SEED)
	if not probe.get("past") is Array:
		check(false, "Game.past is an Array")
		missing = true
	if missing:
		return
	var r := _sv_played()
	var g: Game = r[0]
	var kept: int = r[1]
	_sv_past(g, kept)
	_sv_round_trip(g)
	_sv_mid_turn()
	_sv_vector_targets(g)
	_sv_rejects(g)


# past: the finished turns' plays (the undone one gone), each turn followed by {"type": "end"}
func _sv_past(g: Game, kept: int) -> void:
	var past: Array = g.get("past")
	var ends := past.filter(func(a): return a.get("type") == "end")
	check(ends.size() == 5, "past: one end per finished turn (5, got %d)" % ends.size())
	check(past.size() == kept + 5, "past: the kept plays plus the ends (%d, got %d)" % [kept + 5, past.size()])
	check(not past.is_empty() and past.back().get("type") == "end", "past ends with an end")
	var first := Game.new()
	first.start(SV_SEED)
	var aw := _awaken_first(first.state)
	check(aw.has("pick"), "save fixture: turn 1 has an offer")
	check(not past.is_empty() and past[0] == aw, "past starts with turn 1's Awaken and its pick %s (got %s)" % [aw, past[0] if not past.is_empty() else null])
	var d: Dictionary = g.call("to_save")
	check(Game.SAVE_VERSION == 2, "SAVE_VERSION 2 (got %d)" % Game.SAVE_VERSION)
	check(d.get("version") == 2, "to_save: version 2 (got %s)" % [d.get("version")])
	check(d.get("spirit") == "moss", "to_save: spirit moss (got %s)" % [d.get("spirit")])
	check(d.get("seed") == SV_SEED, "to_save: seed (got %s)" % [d.get("seed")])
	check(d.get("turn") == g.state.turn, "to_save: turn (got %s)" % [d.get("turn")])
	check(d.get("digest") == g.state.digest(), "to_save: digest")
	check(d.get("record") == past + g.log, "to_save: record is past + this turn's log")


# a save survives encode / decode / from_save; both games then play on alike
func _sv_round_trip(g: Game) -> void:
	var S := _sv_script()
	var text: Variant = S.call("encode", g.call("to_save"))
	check(text is String and JSON.parse_string(text) is Dictionary, "encode gives JSON text of an object")
	if not text is String:
		return
	var h: Variant = _sv_load(S.call("decode", text))
	check(h != null, "from_save(decode(encode(to_save()))) is a game")
	if h == null:
		return
	check(h.state.digest() == g.state.digest(), "loaded game: same digest")
	check(h.state.turn == g.state.turn and h.state.phase == g.state.phase, "loaded game: same turn and phase (turn %d, phase %d)" % [h.state.turn, h.state.phase])
	check(h.log.is_empty(), "loaded at turn start: empty log")
	for x in [g, h]:
		check(x.act(_gather()), "after load: Gather plays")
		_sv_power(x)
		check(x.end_turn(), "after load: End turn")
	check(h.state.digest() == g.state.digest(), "after load: same moves and End turn, same digest")
	check(h.call("to_save").get("record").size() == g.call("to_save").get("record").size(), "loaded game keeps its history: a new save has the whole record")


# a save in the middle of a turn: the plays are in the loaded log, and undo works on them
func _sv_mid_turn() -> void:
	var g := Game.new()
	g.start(SV_SEED)
	g.act(_awaken_first(g.state))
	g.end_turn()
	check(g.act(_awaken_first(g.state)), "mid-turn fixture: Awaken plays")
	check(_sv_power(g), "mid-turn fixture: a power plays")
	var S := _sv_script()
	var h: Variant = _sv_load(S.call("decode", S.call("encode", g.call("to_save"))))
	check(h != null, "mid-turn save loads")
	if h == null:
		return
	check(h.state.digest() == g.state.digest(), "mid-turn load: same digest")
	check(h.state.phase == GameState.Phase.POWERS, "mid-turn load: POWERS phase")
	check(h.log.size() == 2 and h.log[0] == g.log[0] and h.log[0].get("pick") is String and h.log[1].get("type") == "power" and h.log[1] == g.log[1],
		"mid-turn load: log has the Awaken and the power (got %s)" % [h.log])
	check(h.undo(), "mid-turn load: undo works")
	g.undo()
	check(h.state.digest() == g.state.digest(), "mid-turn load: undo gives the same digest as on the original")


# Vector2i targets come back as Vector2i
func _sv_vector_targets(g: Game) -> void:
	var S := _sv_script()
	var d: Dictionary = g.call("to_save")
	var back: Variant = S.call("decode", S.call("encode", d))
	check(back is Dictionary and back.get("record") is Array and back.record.size() == d.record.size(), "decode: the record comes back whole")
	if not (back is Dictionary and back.get("record") is Array and back.record.size() == d.record.size()):
		return
	var n := 0
	for i in d.record.size():
		if d.record[i].has("target"):
			n += 1
			var t: Variant = back.record[i].get("target")
			check(t is Vector2i and t == d.record[i].target, "decode: target %s comes back as Vector2i (got %s, type %d)" % [d.record[i].target, t, typeof(t)])
	check(n >= 3, "save fixture: the record has targeted plays (%d)" % n)
	var picks := 0
	for i in d.record.size():
		if d.record[i].get("option") == "awaken":
			picks += 1
			var p: Variant = back.record[i].get("pick")
			check(p is String and p == d.record[i].get("pick"), "decode: Awaken's pick %s comes back (got %s)" % [d.record[i].get("pick"), p])
	check(picks == 2, "save fixture: the record has both Awakens (%d)" % picks)


# bad saves load as null, without crashing
func _sv_rejects(g: Game) -> void:
	var S := _sv_script()
	var d: Dictionary = g.call("to_save")
	check(_sv_load(d) != null, "the unchanged save loads (control for the rejections)")
	var bad := d.duplicate(true)
	bad.digest = d.digest + 1
	check(_sv_load(bad) == null, "from_save: a changed digest -> null")
	bad = d.duplicate(true)
	bad.record.insert(0, _pw("tremor", g.state.roots.keys()[0]))
	check(_sv_load(bad) == null, "from_save: a power before growth in the record -> null")
	bad = d.duplicate(true)
	bad.version = 1
	check(_sv_load(bad) == null, "from_save: version 1 -> null")
	bad.version = 3
	check(_sv_load(bad) == null, "from_save: version 3 -> null")
	bad = d.duplicate(true)
	bad.spirit = "zzz"
	check(_sv_load(bad) == null, "from_save: a spirit not in Rules.SPIRITS (zzz) -> null")
	bad.erase("spirit")
	check(_sv_load(bad) == null, "from_save: no spirit -> null")
	bad = d.duplicate(true)
	bad.spirit = 5
	var num: Variant = S.call("decode", S.call("encode", bad))
	check(num is Dictionary and num.is_empty(), "decode: a spirit that isn't a String -> {} (got %s)" % [num])
	bad.erase("spirit")
	var none: Variant = S.call("decode", S.call("encode", bad))
	check(none is Dictionary and none.is_empty(), "decode: no spirit -> {} (got %s)" % [none])
	var ok: Variant = S.call("decode", S.call("encode", d))
	check(ok is Dictionary and ok.get("spirit") == "moss", "decode keeps the spirit (got %s)" % [ok.get("spirit") if ok is Dictionary else ok])
	bad = d.duplicate(true)
	bad.erase("record")
	check(_sv_load(bad) == null, "from_save: no record -> null")
	bad = d.duplicate(true)
	bad.record = "gather"
	check(_sv_load(bad) == null, "from_save: a record that isn't an Array -> null")
	check(_sv_load({}) == null, "from_save({}) -> null")
	var junk: Variant = S.call("decode", "this is not { json")
	check(junk is Dictionary and junk.is_empty(), "decode of junk text -> {} (got %s)" % [junk])
	check(_sv_load(junk) == null, "from_save(decode(junk)) -> null")


# --- Cast: Spread's ring carries `from`, the root of `before` nearest the target (ties: first sorted) ---

func _test_cast_plan() -> void:
	var E: Variant = load(CE_PATH) if ResourceLoader.exists(CE_PATH) else null
	if E == null:
		return  # _test_card_effects already failed on it

	# nearest beats first-sorted: roots (0, 0) (1 away) and (-1, 1) (2 away, sorted first); the new root
	# (1, 0) itself is in `after` but not `before`
	var got := _ce_run(E, _g3_spread_map(), _spread(Vector2i(1, 0)))
	var ring: Variant = got[0] if got.size() == 1 and got[0] is Dictionary else {}
	check(ring.get("from") == Vector2i(0, 0), "cast: spread to (1, 0): ring from is the nearest root (0, 0) (got %s)" % [ring.get("from")])

	# a tie: (-1, 0) is 1 from both roots; keys() lists (0, 0) first, sorted lists (-1, 1) first
	var t := _g3_spread_map()
	t.map.terrain[Vector2i(-1, 0)] = MEADOW
	check(t.roots.keys()[0] == Vector2i(0, 0), "cast fixture: roots.keys() is not sorted")
	got = _ce_run(E, t, _spread(Vector2i(-1, 0)))
	ring = got[0] if got.size() == 1 and got[0] is Dictionary else {}
	check(ring.get("from") == Vector2i(-1, 1), "cast: spread tie: ring from is the first sorted root (-1, 1) (got %s)" % [ring.get("from")])

	# a target 2 away: (3, 0) needs a root within reach; (1, 0) at 2 beats (0, 0) at 3
	var f := _g3_spread_map()
	f.roots[Vector2i(1, 0)] = true
	got = _ce_run(E, f, _spread(Vector2i(3, 0)))
	ring = got[0] if got.size() == 1 and got[0] is Dictionary else {}
	check(ring.get("from") == Vector2i(1, 0), "cast: spread 2 hexes: ring from is the root 2 away (1, 0) (got %s)" % [ring.get("from")])

	# no other entry has `from`
	var all: Array = []
	all.append_array(_ce_run(E, _g3_spread_map(), _gather()))
	all.append_array(_ce_run(E, _g3_spread_map(), _awaken_first(_g3_spread_map())))
	all.append_array(_ce_run(E, _g3_town_map(), _pw("tremor", HOME)))
	all.append_array(_ce_run(E, _g3_over_map(), _pw("overgrow", Vector2i(1, 0))))
	all.append_array(_ce_run(E, _g3_town_map(), _pw("mist", HOME)))
	all.append_array(_ce_run(E, _g3_flood_map(true), _pw("flood", Vector2i(0, 0))))
	var kinds := {}
	for e in all:
		if e is Dictionary:
			kinds[e.get("kind")] = true
			check(not e.has("from"), "cast: a %s entry has no from (%s)" % [e.get("kind"), e])
	check(kinds.size() == 6, "cast fixture: motes, text, tremor, sprout, mist and flood entries (got %s)" % [kinds.keys()])


# --- Linger: what this turn's Mist, Flood, Tremor and Overgrow leave on the island (EffectsView.linger, pure) ---

func _test_linger() -> void:
	var E: Variant = load(CE_PATH) if ResourceLoader.exists(CE_PATH) else null
	if E == null:
		return  # _test_card_effects already failed on it
	var has: bool = (E as Script).get_script_method_list().any(func(m): return m.name == "linger")
	check(has, "EffectsView.linger exists")
	if not has:
		return
	_lg_mist(E)
	_lg_resolving(E)
	_lg_flood(E)
	_lg_order(E)
	_lg_others(E)
	_lg_game(E)


## linger(s, log, step, resolving); checks it leaves s and log alone and returns {mist: Array, flood: Array,
## tremor: Array, overgrow: Array} (a key missing reads as [G5_NONE], so its "empty" and "equal" checks fail too).
func _lg(E: Variant, s: GameState, log: Array, step: int, resolving: bool) -> Dictionary:
	var d := s.digest()
	var was := log.duplicate(true)
	var got: Variant = E.call("linger", s, log, step, resolving)
	check(s.digest() == d, "linger leaves the state unchanged (step %d, resolving %s)" % [step, resolving])
	check(log == was, "linger leaves the log unchanged")
	var ok: bool = got is Dictionary and got.get("mist") is Array and got.get("flood") is Array
	check(ok, "linger returns {mist: Array, flood: Array} (got %s)" % [got])
	var more: bool = got is Dictionary and got.get("tremor") is Array and got.get("overgrow") is Array
	check(more, "linger returns tremor: Array and overgrow: Array too (got %s)" % [got])
	var out: Dictionary = got if ok else {"mist": [G5_NONE], "flood": [{"hex": G5_NONE, "hexes": []}]}
	if not more:
		out = out.duplicate()
		for k in ["tremor", "overgrow"]:
			if not out.get(k) is Array:
				out[k] = [G5_NONE]
	return out


## The target and its neighbours that aren't ocean (or off the map), sorted.
func _lg_land(s: GameState, c: Vector2i) -> Array:
	var out: Array = ([c] + Hex.neighbors(c)).filter(func(h): return s.map.terrain.get(h, Island.T.OCEAN) != Island.T.OCEAN)
	out.sort()
	return out


## A flood entry is {hex: c, hexes: want} (same hexes, same order).
func _lg_entry(e: Variant, c: Vector2i, want: Array) -> bool:
	return e is Dictionary and e.get("hex") == c and e.get("hexes") is Array and _g5_eq(e.hexes, want)


func _lg_empty(got: Dictionary) -> bool:
	return got.mist.is_empty() and got.flood.is_empty() and got.tremor.is_empty() and got.overgrow.is_empty()


# 1. mist: a play gives its town hex; nothing for an empty log; undo takes it away
func _lg_mist(E: Variant) -> void:
	var s := _g3_town_map()
	check(_lg_empty(_lg(E, s, [], 0, false)), "linger: an empty log leaves nothing")
	check(_lg_empty(_lg(E, s, [], 3, true)), "linger: an empty log leaves nothing while resolving")
	var g := _g3_game(s)
	check(g.act(_pw("mist", HOME)), "linger fixture: Mist on town 0 (%s)" % g.refusal)
	var got := _lg(E, g.state, g.log, 0, false)
	check(_g5_eq(got.mist, [HOME]), "linger: a Mist play gives its town hex %s (got %s)" % [HOME, got.mist])
	check(got.flood.is_empty(), "linger: a Mist play floods nothing (got %s)" % [got.flood])
	check(g.undo(), "linger fixture: undo the Mist")
	got = _lg(E, g.state, g.log, 0, false)
	check(g.log.is_empty() and got.mist.is_empty(), "linger: after undo the fog is gone (got %s)" % [got.mist])
	# not resolving, a step left over from the last End turn (Game keeps it) doesn't lift the fog
	check(g.act(_pw("mist", HOME)), "linger fixture: Mist again")
	got = _lg(E, g.state, g.log, Rules.SETTLER_STEPS, false)
	check(_g5_eq(got.mist, [HOME]), "linger: not resolving, a stale step %d keeps the fog (got %s)" % [Rules.SETTLER_STEPS, got.mist])


# 2. mist while resolving: listed at step 0, lifted from step 1 (the towns have acted)
func _lg_resolving(E: Variant) -> void:
	var g := _g3_game(_g3_town_map())
	check(g.act(_pw("mist", HOME)), "linger fixture: Mist on town 0")
	var got := _lg(E, g.state, g.log, 0, true)
	check(_g5_eq(got.mist, [HOME]), "linger: resolving at step 0, the fog is still there (got %s)" % [got.mist])
	for st in range(1, Rules.SETTLER_STEPS + 1):
		got = _lg(E, g.state, g.log, st, true)
		check(got.mist.is_empty(), "linger: resolving at step %d, the fog has lifted (got %s)" % [st, got.mist])


# 3. flood: the target and its land neighbours (no ocean), sorted, = plan()'s flood hexes minus ocean;
#    listed at every step while resolving
func _lg_flood(E: Variant) -> void:
	var t := Vector2i(0, 0)
	var g := _g3_game(_g3_flood_map(true))
	var before := g.state.clone()
	check(g.act(_pw("flood", t)), "linger fixture: Flood on (0, 0) (%s)" % g.refusal)
	check(g.state.map.terrain.get(Vector2i(0, 1)) == Island.T.OCEAN, "linger fixture: (0, 1), next to the target, is ocean")
	var want: Array = [Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, -1), Vector2i(0, 0), Vector2i(1, -1), Vector2i(1, 0)]
	var got := _lg(E, g.state, g.log, 0, false)
	check(got.mist.is_empty(), "linger: a Flood play adds no fog (got %s)" % [got.mist])
	check(got.flood.size() == 1 and _lg_entry(got.flood[0], t, want),
		"linger: a Flood play gives {hex: (0, 0), hexes: %s} (got %s)" % [want, got.flood])
	var pl: Variant = E.call("plan", before, g.state, _pw("flood", t))
	var pe: Array = (pl as Array).filter(func(e): return e is Dictionary and e.get("kind") == "flood") if pl is Array else []
	var from_plan: Array = pe[0].hexes.filter(func(h): return g.state.map.terrain.get(h, Island.T.OCEAN) != Island.T.OCEAN) if pe.size() == 1 else [G5_NONE]
	check(got.flood.size() == 1 and _lg_entry(got.flood[0], t, from_plan),
		"linger: the flood's hexes are plan()'s flood hexes without the ocean (%s, got %s)" % [from_plan, got.flood])
	for st in range(0, Rules.SETTLER_STEPS + 1):
		var r := _lg(E, g.state, g.log, st, true)
		check(r.flood.size() == 1 and _lg_entry(r.flood[0], t, want), "linger: resolving at step %d, the water stays (got %s)" % [st, r.flood])


# 4. order: entries sorted, whatever order the plays came in (a hand-made log: linger reads it as given)
func _lg_order(E: Variant) -> void:
	var s := _g3_flood_map(true)
	var a := Vector2i(0, 0)
	var b := Vector2i(-1, 0)
	var log: Array = [_pw("mist", Vector2i(2, 0)), _pw("flood", a), _pw("mist", Vector2i(-2, 0)), _pw("flood", b)]
	var got := _lg(E, s, log, 0, false)
	check(_g5_eq(got.mist, [Vector2i(-2, 0), Vector2i(2, 0)]), "linger: two Mists give two town hexes, sorted (got %s)" % [got.mist])
	check(got.flood.size() == 2 and _lg_entry(got.flood[0], b, _lg_land(s, b)) and _lg_entry(got.flood[1], a, _lg_land(s, a)),
		"linger: two Floods give two entries sorted by hex, (-1, 0) then (0, 0) (got %s)" % [got.flood])


# 5. Tremor and Overgrow give their target hexes (sorted, no duplicates; at every step while resolving);
#    Gather, Awaken and Spread leave nothing
func _lg_others(E: Variant) -> void:
	var s := _g3_town_map()
	var o := Vector2i(0, 1)
	var got := _lg(E, s, [_pw("tremor", HOME)], 0, false)
	check(_g5_eq(got.tremor, [HOME]), "linger: a Tremor play gives its hex %s (got %s)" % [HOME, got.tremor])
	check(got.mist.is_empty() and got.flood.is_empty() and got.overgrow.is_empty(), "linger: a Tremor play leaves no fog, water or vines (got %s)" % [got])
	got = _lg(E, s, [_pw("overgrow", o)], 0, false)
	check(_g5_eq(got.overgrow, [o]), "linger: an Overgrow play gives its hex %s (got %s)" % [o, got.overgrow])
	check(got.mist.is_empty() and got.flood.is_empty() and got.tremor.is_empty(), "linger: an Overgrow play leaves no fog, water or rocks (got %s)" % [got])
	var a := Vector2i(2, 0)
	var b := Vector2i(-2, 0)
	got = _lg(E, s, [_pw("tremor", a), _pw("overgrow", a), _pw("tremor", b), _pw("overgrow", b)], 0, false)
	check(_g5_eq(got.tremor, [b, a]), "linger: two Tremors give two hexes, sorted (got %s)" % [got.tremor])
	check(_g5_eq(got.overgrow, [b, a]), "linger: two Overgrows give two hexes, sorted (got %s)" % [got.overgrow])
	got = _lg(E, s, [_pw("tremor", HOME), _pw("tremor", HOME), _pw("overgrow", o), _pw("overgrow", o)], 0, false)
	check(_g5_eq(got.tremor, [HOME]), "linger: two Tremors on one hex give one entry (got %s)" % [got.tremor])
	check(_g5_eq(got.overgrow, [o]), "linger: two Overgrows on one hex give one entry (got %s)" % [got.overgrow])
	var both: Array = [_pw("tremor", HOME), _pw("overgrow", o)]
	for st in range(0, Rules.SETTLER_STEPS + 1):
		got = _lg(E, s, both, st, true)
		check(_g5_eq(got.tremor, [HOME]) and _g5_eq(got.overgrow, [o]),
			"linger: resolving at step %d, the Tremor and Overgrow stay (got %s)" % [st, got])
	var log: Array = [_gather(), _awaken("mist"), _spread(Vector2i(1, 0))]
	check(_lg_empty(_lg(E, s, log, 0, false)), "linger: Gather, Awaken and Spread leave nothing")
	check(_lg_empty(_lg(E, s, log, 0, true)), "linger: Gather, Awaken and Spread leave nothing while resolving either")


# 6. a real playtest through Game: Gather, Tremor, Mist, Flood; then End turn step by step
func _lg_game(E: Variant) -> void:
	var g := Game.new()
	if not g.has_method("start_playtest"):
		return  # _test_playtest already failed on it
	g.call("start_playtest", 3)
	check(g.act(_gather()), "linger fixture: Gather in a playtest")
	var ts := Rules.targets(g.state, {"type": "power", "id": "tremor"})
	if not ts.is_empty():
		check(g.act(_pw("tremor", ts[0])), "linger fixture: Tremor in a playtest (%s)" % g.refusal)
		var tg := _lg(E, g.state, g.log, g.step, g.resolving)
		check(_g5_eq(tg.tremor, [ts[0]]), "linger playtest: the Tremor's hex %s (got %s)" % [ts[0], tg.tremor])
		check(tg.mist.is_empty() and tg.flood.is_empty() and tg.overgrow.is_empty(), "linger playtest: Gather and Tremor leave no fog, water or vines (got %s)" % [tg])
		check(g.undo(), "linger fixture: undo the Tremor")
		check(_lg_empty(_lg(E, g.state, g.log, g.step, g.resolving)), "linger playtest: after undo the Tremor leaves nothing")
		check(g.act(_pw("tremor", ts[0])), "linger fixture: Tremor again")
	var ms := Rules.targets(g.state, {"type": "power", "id": "mist"})
	check(not ms.is_empty() and g.act(_pw("mist", ms[0] if not ms.is_empty() else HOME)), "linger fixture: Mist in a playtest")
	var fs := Rules.targets(g.state, {"type": "power", "id": "flood"})
	var before := g.state.clone()
	check(not fs.is_empty() and g.act(_pw("flood", fs[0] if not fs.is_empty() else HOME)), "linger fixture: Flood in a playtest")
	if ms.is_empty() or fs.is_empty():
		return
	var f: Vector2i = fs[0]
	var pl: Variant = E.call("plan", before, g.state, _pw("flood", f))
	var pe: Array = (pl as Array).filter(func(e): return e is Dictionary and e.get("kind") == "flood") if pl is Array else []
	var want: Array = pe[0].hexes.filter(func(h): return g.state.map.terrain.get(h, Island.T.OCEAN) != Island.T.OCEAN) if pe.size() == 1 else [G5_NONE]
	check(_g5_eq(want, _lg_land(g.state, f)), "linger fixture: plan()'s flood hexes minus ocean are the land around %s" % f)
	var got := _lg(E, g.state, g.log, g.step, g.resolving)
	check(_g5_eq(got.mist, [ms[0]]), "linger playtest: the Mist's town %s (got %s)" % [ms[0], got.mist])
	check(got.flood.size() == 1 and _lg_entry(got.flood[0], f, want), "linger playtest: the Flood at %s over %s (got %s)" % [f, want, got.flood])
	check(got.flood.size() == 1 and got.flood[0] is Dictionary and got.flood[0].get("hexes") is Array and _g5_sorted(got.flood[0].hexes)
		and got.flood[0].hexes.all(func(h): return g.state.map.terrain.get(h, Island.T.OCEAN) != Island.T.OCEAN),
		"linger playtest: the flood's hexes are sorted and none is ocean")

	check(g.begin_end_turn(), "linger fixture: begin End turn")
	got = _lg(E, g.state, g.log, g.step, g.resolving)
	check(_g5_eq(got.mist, [ms[0]]) and got.flood.size() == 1, "linger playtest: End turn begun (step 0): fog and water stay (got %s)" % [got])
	if not ts.is_empty():
		check(_g5_eq(got.tremor, [ts[0]]), "linger playtest: End turn begun (step 0): the Tremor stays (got %s)" % [got.tremor])
	for i in 50:
		if not g.resolving:
			break
		g.next_step()
		got = _lg(E, g.state, g.log, g.step, g.resolving)
		if g.resolving:
			if not ts.is_empty():
				check(_g5_eq(got.tremor, [ts[0]]), "linger playtest: after step %d the Tremor stays (got %s)" % [g.step, got.tremor])
			check(got.mist.is_empty(), "linger playtest: after step %d the fog has lifted (got %s)" % [g.step, got.mist])
			check(got.flood.size() == 1 and _lg_entry(got.flood[0], f, want), "linger playtest: after step %d the water stays (got %s)" % [g.step, got.flood])
	check(not g.resolving, "linger fixture: End turn finished")
	check(_lg_empty(_lg(E, g.state, g.log, g.step, g.resolving)), "linger playtest: once the turn finishes, nothing lingers")


# --- D1a: the power draft (Rules.offer, Awaken with a pick, SPIRITS, reach, damage once a town left) ---

func _test_draft() -> void:
	_dr_offer()
	_dr_offer_varies()
	_dr_awaken_legal()
	_dr_state()
	_dr_reach()
	_dr_damage_left()


# offer: the powers not owned, OFFER at most, pure and fixed by (seed, turn, powers owned)
func _dr_offer() -> void:
	var s: GameState = Rules.new_game(7)
	var o := _offer(s)
	var o_set := {}
	for p in o:
		o_set[p] = true
	check(o.size() == Rules.OFFER and o_set.size() == Rules.OFFER and o.all(func(p): return Rules.POWERS.has(p)),
		"offer: a fresh game offers 3 distinct powers (got %s)" % [o])
	check(o.all(func(p): return not p in s.powers), "offer: nothing on offer is owned (got %s)" % [o])
	check(o.is_typed() and o.get_typed_builtin() == TYPE_STRING, "offer: an Array[String]")
	var d := s.digest()
	check(_offer(s) == o, "offer: the same twice")
	randomize()
	check(_offer(s) == o, "offer: the same after randomize() (no global RNG)")
	check(s.digest() == d, "offer: leaves the state unchanged")

	var e: GameState = Rules.new_game(7)
	e.powers.clear()
	var o3 := _offer(e)
	var distinct := {}
	for p in o3:
		distinct[p] = true
	check(o3.size() == 3 and distinct.size() == 3 and o3.all(func(p): return Rules.POWERS.has(p)),
		"offer: with nothing owned, 3 distinct powers of the pool (got %s)" % [o3])

	var full: GameState = Rules.new_game(7)
	full.powers.assign(Rules.POWERS.keys())
	check(_offer(full).is_empty(), "offer: empty when every power is owned (got %s)" % [_offer(full)])

	var g := Game.new()
	g.start(7)
	var before := _offer(g.state)
	check(not before.is_empty() and g.act(_awaken(before[0] if not before.is_empty() else null)), "offer fixture: Awaken the first offer (%s)" % g.refusal)
	check(_offer(g.state) != before, "offer fixture: owning the pick changes the offer")
	check(g.undo(), "offer fixture: undo the Awaken")
	check(_offer(g.state) == before, "offer: the same after Awaken + undo (got %s, was %s)" % [_offer(g.state), before])


# offer: shuffled, not sorted: the order differs between seeds and between turns
func _dr_offer_varies() -> void:
	var orders := {}
	var fresh_sets := {}
	var unsorted := false
	var sets := {}
	var turn_differs := false
	for sd in 100:
		var s: GameState = Rules.new_game(sd)
		var o := _offer(s)
		orders[str(o)] = true
		var so := o.duplicate()
		so.sort()
		fresh_sets[str(so)] = true
		if so != o:
			unsorted = true
		var t := s.clone()
		t.turn = 2
		if _offer(t) != _offer(s):
			turn_differs = true
		var e := s.clone()
		e.powers.clear()
		var o3 := _offer(e)
		o3.sort()
		sets[str(o3)] = true
	check(unsorted, "offer: for some seed in 0-99 a fresh game's offer isn't in sorted order (shuffled, not sorted)")
	check(orders.size() > fresh_sets.size(), "offer: across seeds 0-99 some fresh offer comes in more than one order (%d orders of %d sets)" % [orders.size(), fresh_sets.size()])
	check(fresh_sets.size() > 1, "offer: across seeds 0-99 which 3 a fresh game offers varies (got %s)" % [fresh_sets.keys()])
	check(turn_differs, "offer: for some seed in 0-99 the offer differs between turns 1 and 2")
	check(sets.size() > 1, "offer: with nothing owned, which 3 are offered varies by seed (shuffled before the cut; got %s)" % [sets.keys()])


# Awaken: refusals in order (nothing left, no pick, not on offer); a pick on offer is kept
func _dr_awaken_legal() -> void:
	var full: GameState = Rules.new_game(7)
	full.powers.assign(Rules.POWERS.keys())
	check(Rules.legal(full, _awaken()) == "no powers left to awaken", "awaken: every power owned, no pick -> nothing left (got %s)" % Rules.legal(full, _awaken()))
	check(Rules.legal(full, _awaken("mist")) == "no powers left to awaken", "awaken: every power owned, a pick -> nothing left (got %s)" % Rules.legal(full, _awaken("mist")))

	var s: GameState = Rules.new_game(7)
	check(Rules.legal(s, _awaken()) == NEED_PICK, "awaken: no pick -> NEED_PICK (got %s)" % Rules.legal(s, _awaken()))
	for p in Array(s.powers) + ["nope"]:
		check(Rules.legal(s, _awaken(p)) == "not on offer", "awaken: pick %s (owned or unknown) -> not on offer (got %s)" % [p, Rules.legal(s, _awaken(p))])
	var so := _offer(s)
	var s_left: Array = Rules.POWERS.keys().filter(func(p): return not p in s.powers and not p in so)
	check(s_left.size() == Rules.POWERS.size() - s.powers.size() - Rules.OFFER, "awaken fixture: a fresh game has %d powers neither owned nor on offer (got %s)" % [Rules.POWERS.size() - s.powers.size() - Rules.OFFER, s_left])
	for p in s_left:
		check(Rules.legal(s, _awaken(p)) == "not on offer", "awaken: %s, not owned and not on offer in a fresh game -> not on offer (got %s)" % [p, Rules.legal(s, _awaken(p))])
	var e: GameState = Rules.new_game(7)
	e.powers.clear()
	var o3 := _offer(e)
	var left: Array = Rules.POWERS.keys().filter(func(p): return not p in o3)
	check(left.size() == Rules.POWERS.size() - Rules.OFFER, "awaken fixture: nothing owned, %d powers not on offer (got %s)" % [Rules.POWERS.size() - Rules.OFFER, left])
	for p in left:
		check(Rules.legal(e, _awaken(p)) == "not on offer", "awaken: %s, not owned but not on offer -> not on offer (got %s)" % [p, Rules.legal(e, _awaken(p))])

	for p in _offer(s):
		var a := s.clone()
		check(Rules.legal(a, _awaken(p)) == "", "awaken %s: legal (got %s)" % [p, Rules.legal(a, _awaken(p))])
		if Rules.legal(a, _awaken(p)) != "":
			continue
		Rules.apply(a, _awaken(p))
		check(a.powers == MOSS_START + [p], "awaken %s: the pick is added (got %s)" % [p, a.powers])
		check(a.energy == Rules.START_ENERGY + Rules.AWAKEN_ENERGY, "awaken %s: +1 energy (got %d)" % [p, a.energy])
		check(a.phase == GameState.Phase.POWERS, "awaken %s: phase POWERS" % p)

	var g := Game.new()
	g.start(7)
	_g3_refused(g, _awaken(), "Game: a pick-less Awaken")
	check(g.refusal == NEED_PICK, "Game: a pick-less Awaken is refused with NEED_PICK (got %s)" % g.refusal)
	_g3_refused(g, _awaken(g.state.powers[0]), "Game: Awaken an owned power (%s)" % g.state.powers[0])


# GameState.spirit; SPIRITS; new_game and Game.start take the spirit
func _dr_state() -> void:
	check("spirit" in GameState.FIELDS and not "draft" in GameState.FIELDS, "FIELDS has spirit, not draft (got %s)" % [GameState.FIELDS])
	check(GameState.new().get("spirit") == "moss", "a new GameState's spirit is moss")
	var s: GameState = Rules.new_game(7)
	check(s.get("spirit") == "moss", "new_game: spirit moss (got %s)" % [s.get("spirit")])
	var spirits: Variant = _rc("SPIRITS")
	check(spirits is Dictionary and spirits.has("moss") and s.powers == spirits.moss.get("start"), "new_game: powers are SPIRITS.moss.start (got %s)" % [s.powers])
	var R: Script = Rules
	check(_takes(R, "new_game", 2), "Rules.new_game(seed, spirit)")
	if _takes(R, "new_game", 2):
		var m: GameState = R.call("new_game", 7, "moss")
		check(m.digest() == s.digest(), "new_game(7, \"moss\") == new_game(7)")
	check(_takes(Game, "start", 2), "Game.start(seed, spirit)")
	if _takes(Game, "start", 2):
		var g := Game.new()
		g.call("start", 7, "moss")
		check(g.state.get("spirit") == "moss" and g.state.digest() == s.digest(), "Game.start(7, \"moss\") is new_game(7, \"moss\")")
	var t := s.clone()
	t.set("spirit", "tide")
	check(t.get("spirit") == "tide" and t.clone().get("spirit") == "tide", "clone keeps the spirit")
	check(t.digest() != s.digest(), "the spirit changes the digest")
	var u: GameState = Rules.new_game(7)
	u.copy_from(t)
	check(u.get("spirit") == "tide", "copy_from copies the spirit")


# reach: every power has its own; a target one hex beyond it is refused out of range, naming the reach
func _dr_reach() -> void:
	for id in Rules.POWERS:
		var want: Variant = D4_POWERS.get(id, {}).get("reach")
		check(Rules.POWERS[id].get("reach") == want, "POWERS.%s.reach is its own reach %s (got %s)" % [id, want, Rules.POWERS[id].get("reach")])
	var s := _dr_reach_map()
	var root: Vector2i = s.roots.keys()[0]
	check(s.roots.size() == 1, "reach fixture: one root")
	for id in Rules.POWERS:
		var reach: int = Rules.POWERS[id].get("reach", Rules.RANGE)
		var at := []
		var beyond := []
		for c in s.map.terrain:
			if Hex.distance(root, c) == reach:
				at.append(c)
			elif Hex.distance(root, c) == reach + 1:
				beyond.append(c)
		check(not at.is_empty() and not beyond.is_empty(), "reach fixture: hexes %d and %d from the root" % [reach, reach + 1])
		for c in beyond:
			var why := Rules.legal(s, _pw(id, c))
			check("out of range" in why and str(reach) in why, "%s on %s, %d from the root: out of range naming reach %d (got %s)" % [id, c, reach + 1, reach, why])
		for c in at:
			check(not "out of range" in Rules.legal(s, _pw(id, c)), "%s on %s, %d from the root: not out of range" % [id, c, reach])


## Meadows within 6 of (0, 0) (an OCEAN ring at 7), the only root (0, 0) FOREST; ready (every power, energy 10).
## (D2b: Undertow's reach 4 needs hexes 4 and 5 from the root.)
func _dr_reach_map() -> GameState:
	var rows := {}
	for c in Hex.spiral(Vector2i.ZERO, 6):
		rows[c] = MEADOW
	rows[Vector2i.ZERO] = FOREST
	var s := _tiny(rows)
	s.roots[Vector2i.ZERO] = true
	_g3_ready(s)
	return s


# damage: a town that left takes no more damage, logs nothing, leaves once
func _dr_damage_left() -> void:
	var s := _g3_town_map()
	var t: Dictionary = s.towns[0]
	Rules.damage(s, t, Rules.MAX_RESOLVE)
	check(not t.alive, "damage fixture: the town leaves at 0")
	var leaves := s.events.filter(func(e): return e == "town 0 leaves").size()
	check(leaves == 1, "damage fixture: one leave event (got %d)" % leaves)
	var events := s.events.duplicate()
	var town := t.duplicate(true)
	var look := _imp_vals(s.map)
	Rules.damage(s, t, Rules.TREMOR_DAMAGE)
	check(s.events == events, "damage on a town that left: no event (got %s)" % [s.events.slice(events.size())])
	check(t == town, "damage on a town that left: the town is unchanged (got %s)" % [t])
	check(_imp_vals(s.map) == look, "damage on a town that left: the map is unchanged")
	Rules.damage(s, t, 0)
	check(s.events == events, "damage 0 on a town that left: no event")


# --- D2a: three spirits (Moss: Deep roots, Tide: River reach, Cairn: Aftershock) ---

func _test_spirits() -> void:
	_sp2_tables()
	if not _has_spirits():
		check(false, "D2a: Rules.SPIRITS has tide and cairn (the rest of the D2a rules tests need them; got %s)" % [_rc("SPIRITS")])
	else:
		_sp2_new_game()
		_sp2_playtest()
		_sp2_save()
	_sp2_deep_roots()
	_sp2_protected()
	_sp2_river_reach()
	_sp2_aftershock()
	_sp2_aftershock_chain()
	_sp2_aftershock_flood()
	_sp2_aftershock_preview()


func _has_spirits() -> bool:
	var sp: Variant = _rc("SPIRITS")
	return sp is Dictionary and sp.has("tide") and sp.has("cairn")


func _sp2_tables() -> void:
	check(_rc("RIVER_REACH") == 4, "D2a: RIVER_REACH 4 (got %s)" % [_rc("RIVER_REACH")])
	check(_rc("AFTERSHOCK_RANGE") == 3, "D2a: AFTERSHOCK_RANGE 3 (got %s)" % [_rc("AFTERSHOCK_RANGE")])
	check(_rc("AFTERSHOCK_DAMAGE") == 2, "D2a: AFTERSHOCK_DAMAGE 2 (got %s)" % [_rc("AFTERSHOCK_DAMAGE")])


# new_game(seed, id): the spirit and its starting powers; Awaken never offers what is owned
func _sp2_new_game() -> void:
	for id in SPIRIT_IDS:
		for sd in 10:
			var s: GameState = Rules.new_game(sd, id)
			check(s.spirit == id, "new_game(%d, %s): spirit %s (got %s)" % [sd, id, id, s.spirit])
			check(s.powers == SPIRIT_STARTS[id], "new_game(%d, %s): powers %s (got %s)" % [sd, id, SPIRIT_STARTS[id], s.powers])
			var o := _offer(s)
			check(not o.is_empty() and o.all(func(p): return not p in s.powers), "new_game(%d, %s): the offer %s holds no owned power" % [sd, id, o])


func _sp2_playtest() -> void:
	check(_takes(Game, "start_playtest", 2), "D2a: Game.start_playtest(seed, spirit)")
	if not _takes(Game, "start_playtest", 2):
		return
	var g := Game.new()
	g.call("start_playtest", 3, "tide")
	check(g.state.spirit == "tide", "start_playtest(3, \"tide\"): spirit tide (got %s)" % g.state.spirit)
	for id in Rules.POWERS:
		check(id in g.state.powers, "start_playtest(3, \"tide\"): owns %s (powers %s)" % [id, g.state.powers])


# a Tide game round-trips through a save, spirit and all
func _sp2_save() -> void:
	var S := _sv_script()
	var g := Game.new()
	g.start(SV_SEED, "tide")
	for i in 2:
		check(g.act(_gather()), "tide save fixture: Gather (turn %d)" % g.state.turn)
		_sv_power(g)
		check(g.end_turn(), "tide save fixture: End turn")
	var d: Dictionary = g.call("to_save")
	check(d.get("spirit") == "tide", "tide save: to_save keeps spirit tide (got %s)" % [d.get("spirit")])
	var h: Variant = _sv_load(S.call("decode", S.call("encode", d)))
	check(h != null, "tide save: from_save(decode(encode(to_save()))) is a game")
	if h != null:
		check(h.state.spirit == "tide", "tide save: the loaded game's spirit is tide (got %s)" % h.state.spirit)
		check(h.state.digest() == g.state.digest(), "tide save: same digest after loading")


## Town 0 at HOME (MEADOW) with two farms, so it clears next: forests (1, 0) and (-1, 0), meadows
## (0, 1) and (0, -1) its farms; (1, -1) and (-1, 1) MEADOW (Farm candidates). Root on (1, 0) only.
func _sp2_roots_map(spirit: String) -> GameState:
	var s := _tiny({HOME: MEADOW, Vector2i(1, 0): FOREST, Vector2i(-1, 0): FOREST, Vector2i(0, 1): MEADOW,
		Vector2i(0, -1): MEADOW, Vector2i(1, -1): MEADOW, Vector2i(-1, 1): MEADOW})
	s.spirit = spirit
	Rules.new_town(s, HOME)
	_farm(s, Vector2i(0, 1), 0)
	_farm(s, Vector2i(0, -1), 0)
	s.roots[Vector2i(1, 0)] = true
	return s


# Deep roots: settlers can't clear forest Moss is rooted in; Farm is unchanged; other spirits keep the base rule
func _sp2_deep_roots() -> void:
	var rooted := Vector2i(1, 0)
	var free := Vector2i(-1, 0)
	var m := _sp2_roots_map("moss")
	var t: Dictionary = m.towns[0]
	var got: Array = Rules.candidates(m, t, Rules.CLEAR)
	check(not rooted in got, "Deep roots: candidates(CLEAR) leaves out the rooted forest (got %s)" % [got])
	check(free in got, "Deep roots: candidates(CLEAR) keeps the unrooted forest (got %s)" % [got])
	var tide := _sp2_roots_map("tide")
	got = Rules.candidates(tide, tide.towns[0], Rules.CLEAR)
	check(got == [free, rooted], "tide: candidates(CLEAR) includes the rooted forest (got %s)" % [got])
	# FARM: a rooted meadow stays a candidate, the same list for Moss and Tide
	m.roots[Vector2i(1, -1)] = true
	tide.roots[Vector2i(1, -1)] = true
	var mf: Array = Rules.candidates(m, m.towns[0], Rules.FARM)
	var tf: Array = Rules.candidates(tide, tide.towns[0], Rules.FARM)
	check(mf == tf and Vector2i(1, -1) in mf, "Deep roots: candidates(FARM) unchanged by roots (moss %s, tide %s)" % [mf, tf])
	m.roots.erase(Vector2i(1, -1))
	tide.roots.erase(Vector2i(1, -1))
	# pick_intent: Moss's rooted forest is never the Clear target (the base rule always picks it)
	var never := true
	var always := true
	for sd in 20:
		for tn in [1, 4]:
			m.seed = sd
			m.turn = tn
			tide.seed = sd
			tide.turn = tn
			var i: Dictionary = Rules.pick_intent(m, m.towns[0])
			if i.target == rooted:
				never = false
			if Rules.pick_intent(tide, tide.towns[0]) != {"kind": Rules.CLEAR, "target": rooted}:
				always = false
	check(always, "fixture: under tide the rooted forest is always the Clear target (40 seed/turn pairs)")
	check(never, "Deep roots: pick_intent never targets the rooted forest (40 seed/turn pairs)")
	var only := _sp2_roots_map("moss")
	only.roots[free] = true
	var clears := []
	for sd in 10:
		only.seed = sd
		var i: Dictionary = Rules.pick_intent(only, only.towns[0])
		if i.kind == Rules.CLEAR:
			clears.append(sd)
	check(clears.is_empty(), "Deep roots: with every forest rooted, no Clear intent (seeds 0-9; Clear on seeds %s)" % [clears])

	# a Clear picked before the hex was rooted fizzles under Moss: root kept, nothing torn
	for spirit in ["moss", "tide"]:
		var s := _sp2_roots_map(spirit)
		s.roots.erase(rooted)
		s.roots[HOME + Vector2i(-1, 1)] = true  # another root, so the game goes on either way
		_set_intent(s, 0, Rules.CLEAR, free)
		s.roots[free] = true  # rooted after the intent was telegraphed (a Spread)
		Rules.resolve_settlers(s)
		var fizzled := s.events.any(func(e): return "fizzles" in e)
		var torn := s.events.any(func(e): return "root torn" in e)
		if spirit == "moss":
			check(fizzled, "Deep roots: the Clear onto a newly rooted forest fizzles (events %s)" % [s.events])
			check(s.roots.has(free), "Deep roots: the root is kept")
			check(not torn, "Deep roots: no root torn event (events %s)" % [s.events])
			check(not s.map.improvements.has(free) and s.map.surface[free] == MapData.Surface.NATURAL, "Deep roots: the forest stays untouched")
		else:
			check(not fizzled and torn, "tide: the same Clear tears the root (events %s)" % [s.events])
			check(not s.roots.has(free) and _has_imp(s, free, MapData.Kind.LUMBER_CAMP), "tide: the forest is cleared and the root gone")


# protected(s): Moss's rooted forests, sorted (not a rooted meadow); [] for the others
func _sp2_protected() -> void:
	var R: Script = Rules
	check(_takes(R, "protected", 1), "D2a: Rules.protected(s)")
	if not _takes(R, "protected", 1):
		return
	for spirit in SPIRIT_IDS:
		var s := _sp2_roots_map(spirit)
		s.roots[Vector2i(-1, 0)] = true
		s.roots[Vector2i(-1, 1)] = true  # a rooted meadow
		var got: Variant = R.call("protected", s)
		var want := [Vector2i(-1, 0), Vector2i(1, 0)] if spirit == "moss" else []
		check(got is Array and got == want, "protected(%s) is %s (got %s)" % [spirit, want, got])


## A row of meadows (0, 0)..(6, 0) and (0, 1)..(2, 1); the only root at (0, 0); river edges on
## (2, 1) (3 from the root), (4, 0) (4) and (5, 0) (5), each against the sea; none on (3, 0) (3).
## Ready, spirit `spirit`.
func _sp2_river_map(spirit: String) -> GameState:
	var rows := {}
	for q in 7:
		rows[Vector2i(q, 0)] = MEADOW
	for q in 3:
		rows[Vector2i(q, 1)] = MEADOW
	var s := _tiny(rows)
	s.spirit = spirit
	s.roots[Vector2i(0, 0)] = true
	for pair in [[Vector2i(2, 1), Vector2i(2, 2)], [Vector2i(4, 0), Vector2i(4, -1)], [Vector2i(5, 0), Vector2i(5, -1)]]:
		s.map.rivers.edges[Hex.edge_between(pair[0], pair[1])] = 0
	_g3_ready(s)
	return s


# River reach: Tide's powers reach a river hex up to 4 from a root; Spread and other hexes keep 2
func _sp2_river_reach() -> void:
	var s := _sp2_river_map("tide")
	var r3 := Vector2i(2, 1)
	var r4 := Vector2i(4, 0)
	var r5 := Vector2i(5, 0)
	var dry3 := Vector2i(3, 0)
	var o := Vector2i.ZERO
	check(Hex.distance(o, r3) == 3 and Hex.distance(o, r4) == 4 and Hex.distance(o, r5) == 5 and Hex.distance(o, dry3) == 3,
		"river fixture: distances 3, 4, 5, 3 from the root")
	check(s.map.rivers.touches(r3) and s.map.rivers.touches(r4) and s.map.rivers.touches(r5) and not s.map.rivers.touches(dry3),
		"river fixture: rivers touch (2, 1), (4, 0), (5, 0), not (3, 0)")
	var why := Rules.legal(s, _pw("flood", r4))
	check(why == "", "River reach: Flood on a river hex 4 from the root is legal (got '%s')" % why)
	why = Rules.legal(s, _pw("flood", r3))
	check(why == "", "River reach: Flood on a river hex 3 from the root is legal (got '%s')" % why)
	why = Rules.legal(s, _pw("flood", r5))
	check("within 4" in why, "River reach: Flood on a river hex 5 from the root is refused 'within 4' (got '%s')" % why)
	why = Rules.legal(s, _pw("tremor", dry3))
	check("within 2" in why, "River reach: a target 3 away with no river is refused 'within 2' (got '%s')" % why)
	var g := s.clone()
	g.phase = GameState.Phase.GROWTH
	why = Rules.legal(g, _spread(r3))
	check(why != "", "River reach: Spread onto a river hex 3 away is still refused (got '%s')" % why)
	var m := _sp2_river_map("moss")
	why = Rules.legal(m, _pw("flood", r3))
	check("within 2" in why, "moss: Flood on a river hex 3 away is refused 'within 2' (got '%s')" % why)
	var c := _sp2_river_map("cairn")
	why = Rules.legal(c, _pw("flood", r3))
	check("within 2" in why, "cairn: Flood on a river hex 3 away is refused 'within 2' (got '%s')" % why)


## Meadows (-4, 0)..(10, 0) and (3, -1), the only root at (3, -1). Towns at `homes` (ids in order)
## with the given resolves. Ready (phase POWERS, energy 10, every power), spirit `spirit`.
func _sp2_shock_map(spirit: String, homes: Array, resolves: Array) -> GameState:
	var rows := {Vector2i(3, -1): MEADOW}
	for q in range(-4, 11):
		rows[Vector2i(q, 0)] = MEADOW
	var s := _tiny(rows)
	s.spirit = spirit
	s.roots[Vector2i(3, -1)] = true
	for i in homes.size():
		Rules.new_town(s, homes[i])
		s.towns[i]["resolve"] = resolves[i]
	_g3_ready(s)
	return s


func _count(events: Array, e: String) -> int:
	return events.filter(func(x): return x == e).size()


# one town leaves: every live town within 3 loses 2 and is hit; a town 4 away is untouched
func _sp2_aftershock() -> void:
	var homes := [Vector2i(3, 0), Vector2i(6, 0), Vector2i(7, 0)]  # B 3 from A, C 4 from A
	var s := _sp2_shock_map("cairn", homes, [2, 5, 5])
	check(Rules.legal(s, _pw("tremor", homes[0])) == "", "aftershock fixture: Tremor on town 0 is legal")
	Rules.apply(s, _pw("tremor", homes[0]))
	check(not s.towns[0].alive, "aftershock fixture: town 0 leaves")
	check(s.towns[1].resolve == 3 and s.towns[1].hit, "Aftershock: town 1 (3 away) loses 2 and is hit (resolve %d, hit %s)" % [s.towns[1].resolve, s.towns[1].hit])
	var hit := s.events.find("aftershock hits town 1")
	var res := s.events.find("town 1 resolve 3")
	check(hit != -1 and res != -1 and hit < res, "Aftershock: 'aftershock hits town 1' comes before 'town 1 resolve 3' (events %s)" % [s.events])
	check(hit > s.events.find("town 0 leaves"), "Aftershock: after 'town 0 leaves' (events %s)" % [s.events])
	check(s.towns[2].resolve == 5 and not s.towns[2].hit and s.towns[2].alive, "Aftershock: town 2 (4 away) is untouched (%s)" % [s.towns[2]])
	check(not s.events.any(func(e): return e == "aftershock hits town 2"), "Aftershock: no event for town 2")
	# other spirits: the same play shakes nothing
	for spirit in ["moss", "tide"]:
		var o := _sp2_shock_map(spirit, homes, [2, 5, 5])
		Rules.apply(o, _pw("tremor", homes[0]))
		check(not o.towns[0].alive, "%s fixture: town 0 leaves" % spirit)
		check(not o.events.any(func(e): return "aftershock" in e), "%s: no aftershock event (events %s)" % [spirit, o.events])
		check(o.towns[1].resolve == 5 and not o.towns[1].hit, "%s: town 1 keeps its resolve and isn't hit (%s)" % [spirit, o.towns[1]])


# a chain, breadth-first: A's shock hits B and C (both leave) before B's shock hits D; each leaves once
func _sp2_aftershock_chain() -> void:
	# A (3, 0); B (1, 0) and C (5, 0) 2 from A; D (-2, 0) 3 from B, 5 from A, 7 from C
	var homes := [Vector2i(3, 0), Vector2i(1, 0), Vector2i(5, 0), Vector2i(-2, 0)]
	var s := _sp2_shock_map("cairn", homes, [2, 2, 2, 5])
	Rules.apply(s, _pw("tremor", homes[0]))
	var hits := s.events.filter(func(e): return e.begins_with("aftershock hits"))
	check(hits == ["aftershock hits town 1", "aftershock hits town 2", "aftershock hits town 3"],
		"Aftershock chain: breadth-first, A's shock hits 1 and 2 before B's hits 3 (got %s)" % [hits])
	for i in 3:
		check(not s.towns[i].alive, "Aftershock chain: town %d leaves" % i)
		check(_count(s.events, "town %d leaves" % i) == 1, "Aftershock chain: town %d leaves once (events %s)" % [i, s.events])
	check(s.towns[3].alive and s.towns[3].resolve == 3 and s.towns[3].hit, "Aftershock chain: town 3 (3 from B) loses 2 once (%s)" % [s.towns[3]])
	check(_count(s.events, "aftershock hits town 3") == 1, "Aftershock chain: town 3 is hit once")
	for spirit in ["moss", "tide"]:
		var o := _sp2_shock_map(spirit, homes, [2, 2, 2, 5])
		Rules.apply(o, _pw("tremor", homes[0]))
		check(o.towns.slice(1).all(func(t): return t.alive and t.resolve == (5 if t.id == 3 else 2) and not t.hit),
			"%s: no chain, only town 0 leaves (%s)" % [spirit, o.towns])


# Flood hitting two towns: the first victim's shock kills the second; Flood's own damage then skips it
func _sp2_aftershock_flood() -> void:
	var rows := {Vector2i(0, 0): FOREST, Vector2i(1, 0): MEADOW, Vector2i(2, 0): MEADOW, Vector2i(-1, 0): MEADOW,
		Vector2i(-1, 1): MEADOW, Vector2i(1, -1): FOREST}
	for spirit in ["cairn", "moss"]:
		var s := _tiny(rows)
		s.spirit = spirit
		s.roots[Vector2i(0, 0)] = true
		Rules.new_town(s, Vector2i(2, 0))  # town 0: farm (1, 0)
		Rules.new_town(s, Vector2i(-1, 1))  # town 1: farm (-1, 0); its home 3 from town 0's
		for t in s.towns:
			t["resolve"] = 2
		_farm(s, Vector2i(1, 0), 0)
		_farm(s, Vector2i(-1, 0), 1)
		s.map.rivers.edges[Hex.edge_between(Vector2i(0, 0), Vector2i(1, -1))] = 0
		_g3_ready(s)
		check(Rules.legal(s, _pw("flood", Vector2i(0, 0))) == "", "flood shock fixture (%s): Flood legal" % spirit)
		Rules.apply(s, _pw("flood", Vector2i(0, 0)))
		check(not s.towns[0].alive and not s.towns[1].alive, "flood shock (%s): both towns leave" % spirit)
		check(_count(s.events, "town 1 leaves") == 1 and _count(s.events, "town 0 leaves") == 1, "flood shock (%s): each leaves once (events %s)" % [spirit, s.events])
		if spirit == "cairn":
			check(_count(s.events, "aftershock hits town 1") == 1, "Aftershock + Flood: town 0's shock hits town 1 (events %s)" % [s.events])
			check(_count(s.events, "town 1 resolve 0") == 1, "Aftershock + Flood: town 1 loses resolve once, from the shock (events %s)" % [s.events])
			var hit := s.events.find("aftershock hits town 1")
			check(hit != -1 and hit < s.events.find("town 1 leaves"), "Aftershock + Flood: the shock comes before town 1 leaves (events %s)" % [s.events])
		else:
			check(not s.events.any(func(e): return "aftershock" in e), "moss Flood: no aftershock (events %s)" % [s.events])


# the preview after a Cairn play equals the outcome
func _sp2_aftershock_preview() -> void:
	var homes := [Vector2i(3, 0), Vector2i(6, 0), Vector2i(7, 0)]
	var s := _sp2_shock_map("cairn", homes, [2, 2, 5])
	var g: Game = _g3_game(s)
	check(g.state.spirit == "cairn", "preview fixture: the Game plays cairn")
	check(g.act(_pw("tremor", homes[0])), "preview fixture: Tremor plays (%s)" % g.refusal)
	check(not g.state.towns[1].alive and g.state.towns[2].resolve == 3, "preview fixture: the shock chained (towns %s)" % [g.state.towns])
	var p: int = g.preview().digest()
	check(g.end_turn(), "preview fixture: End turn")
	check(g.state.digest() == p, "Aftershock: preview == outcome after a Cairn play")


# --- D2b: the real starter kits (Moss Overgrow + Thicket, Tide Flood + Undertow, Cairn Tremor + Rockslide) ---

var _d2b_missing := {}  # power id -> reported missing from Rules.POWERS


func _test_starters() -> void:
	_st_kits()
	_st_thicket_legal()
	_st_thicket_blocks()
	_st_thicket_landing()
	_st_thicket_consistency()
	_st_undertow_legal()
	_st_undertow_arrival()
	_st_undertow_redirect()
	_st_rockslide_legal()
	_st_rockslide_effect()
	_st_rockslide_aftershock()
	_st_reach_cost()
	_st_saves()


## Rules.POWERS has id (one FAIL per missing id), so legal / cost never index a power that isn't there.
func _d2b_power(id: String) -> bool:
	if Rules.POWERS.has(id):
		return true
	if not _d2b_missing.has(id):
		_d2b_missing[id] = true
		check(false, "D2b: Rules.POWERS has %s (the rest of its tests need it)" % id)
	return false


## s.thickets ({} before GameState has the field; reached by name so this file compiles without it).
func _thk(s: GameState) -> Dictionary:
	var v: Variant = s.get("thickets")
	return v if v is Dictionary else {}


# kits: the 14 powers (D5), the new consts and field; each spirit starts with its kit; Awaken offers 3 of the 12 it doesn't own
func _st_kits() -> void:
	check(Rules.POWERS.keys() == ALL_POWERS, "D5: POWERS holds the 14 in order %s (got %s)" % [ALL_POWERS, Rules.POWERS.keys()])
	for id in D4_POWERS:
		check(Rules.POWERS.get(id) == D4_POWERS[id], "D4: POWERS.%s is %s (got %s)" % [id, D4_POWERS[id], Rules.POWERS.get(id)])
	check(_rc("THICKET_TURNS") == 1, "D2b: THICKET_TURNS 1 (got %s)" % [_rc("THICKET_TURNS")])
	check(_rc("SHAKEN_RESOLVE") == 3, "D2b: SHAKEN_RESOLVE 3 (got %s)" % [_rc("SHAKEN_RESOLVE")])
	check(_rc("ROCKSLIDE_DAMAGE") == 1, "D2b: ROCKSLIDE_DAMAGE 1 (got %s)" % [_rc("ROCKSLIDE_DAMAGE")])
	check("thickets" in GameState.FIELDS, "D2b: GameState.FIELDS has thickets (got %s)" % [GameState.FIELDS])
	var fresh: Variant = GameState.new().get("thickets")
	check(fresh is Dictionary and fresh.is_empty(), "D2b: a new GameState's thickets is an empty Dictionary (got %s)" % [fresh])
	if not _has_spirits():
		return
	for id in SPIRIT_IDS:
		var g := Game.new()
		g.start(7, id)
		check(g.state.powers == SPIRIT_STARTS[id], "D2b: Game.start(7, %s) owns %s (got %s)" % [id, SPIRIT_STARTS[id], g.state.powers])
		var pool: Array = Rules.POWERS.keys().filter(func(p): return not p in SPIRIT_STARTS[id])
		pool.sort()
		var unowned: int = ALL_POWERS.size() - SPIRIT_STARTS[id].size()  # D5: 12
		check(pool.size() == unowned, "D4: %s doesn't own %d of the powers (got %s)" % [id, unowned, pool])
		var seen := {}
		var bad := []
		for sd in 30:
			var s: GameState = Rules.new_game(sd, id)
			var o := _offer(s)
			var distinct := {}
			for p in o:
				distinct[p] = true
				seen[p] = true
			if o.size() != Rules.OFFER or distinct.size() != Rules.OFFER or not o.all(func(p): return p in pool):
				bad.append([sd, o])
		check(bad.is_empty(), "D2b: a fresh %s game offers 3 distinct of the %d it doesn't own %s (seeds 0-29; bad %s)" % [id, pool.size(), pool, bad])
		var got: Array = seen.keys()
		got.sort()
		check(got == pool, "D2b: across seeds 0-29 %s's offer draws on all %d it doesn't own %s (got %s)" % [id, pool.size(), pool, got])


## Thicket (no towns, the last wave still to come): (0, 0) FOREST, the only root; wild soil (1, 0), (2, 0) MEADOW, (-2, 1) FOREST, (0, -2) HILLS (1-2 away);
## (3, 0) MEADOW wild, 3 away; (-1, 0) MEADOW CLEARED; (0, -1) MEADOW FARMLAND; (1, -1) MEADOW with a ruined farm on
## NATURAL ground; (-1, 1) MEADOW with a pending landing; (0, 1) BEACH; (1, 1) MARSH; (2, -1) MOUNTAIN; (-2, 0) OCEAN.
## Ready (every power, energy 10).
func _st_thicket_map() -> GameState:
	var s := _tiny({Vector2i(0, 0): FOREST, Vector2i(1, 0): MEADOW, Vector2i(2, 0): MEADOW, Vector2i(-2, 1): FOREST,
		Vector2i(0, -2): HILLS, Vector2i(3, 0): MEADOW, Vector2i(-1, 0): MEADOW, Vector2i(0, -1): MEADOW,
		Vector2i(1, -1): MEADOW, Vector2i(-1, 1): MEADOW, Vector2i(0, 1): BEACH, Vector2i(1, 1): Island.T.MARSH,
		Vector2i(2, -1): Island.T.MOUNTAIN})
	s.roots[Vector2i(0, 0)] = true
	s.map.surface[Vector2i(-1, 0)] = MapData.Surface.CLEARED
	s.map.surface[Vector2i(0, -1)] = MapData.Surface.FARMLAND
	_put(s, Vector2i(1, -1), MapData.Kind.FARM, MapData.State.RUINED)
	s.map.surface[Vector2i(1, -1)] = MapData.Surface.NATURAL
	s.landings.append({"hex": Vector2i(-1, 1)})
	s.next_wave = Rules.WAVES.size() - 1  # a wave still to come: no town is no win yet
	_g3_ready(s)
	return s


# Thicket's targets: wild soil (a rooted one too) within 2; its refusals; the effect (no hit, the map unchanged)
func _st_thicket_legal() -> void:
	if not _d2b_power("thicket"):
		return
	var s := _st_thicket_map()
	check(s.map.terrain.get(Vector2i(-2, 0)) == Island.T.OCEAN and Hex.distance(Vector2i.ZERO, Vector2i(-2, 0)) == 2, "thicket fixture: (-2, 0) is OCEAN, 2 away")
	for c in [Vector2i(1, 0), Vector2i(2, 0), Vector2i(-2, 1), Vector2i(0, -2), Vector2i(0, 0)]:
		var why := Rules.legal(s, _pw("thicket", c))
		check(why == "", "D2b: Thicket legal on wild %s %s%s (got '%s')" % [Island.NAMES[s.map.terrain[c]], c, " (rooted)" if s.roots.has(c) else "", why])
	var wild := "thicket targets wild land"
	var bad := {Vector2i(-1, 0): "cleared land", Vector2i(0, -1): "farmed land", Vector2i(1, -1): "an improved hex (a ruin on NATURAL ground)",
		Vector2i(0, 1): "BEACH", Vector2i(1, 1): "MARSH", Vector2i(2, -1): "MOUNTAIN", Vector2i(-2, 0): "OCEAN"}
	for c in bad:
		var why := Rules.legal(s, _pw("thicket", c))
		check(why == wild, "D2b: Thicket on %s %s refused '%s' (got '%s')" % [bad[c], c, wild, why])
	var why := Rules.legal(s, _pw("thicket", Vector2i(-1, 1)))
	check(why == "settlers are landing there", "D2b: Thicket on a pending landing's hex refused 'settlers are landing there' (got '%s')" % why)
	why = Rules.legal(s, _pw("thicket", Vector2i(3, 0)))
	check("out of range" in why and "within 2" in why, "D2b: Thicket on wild meadow 3 from the root refused out of range, within 2 (got '%s')" % why)
	var town := s.clone()
	town.map.terrain[Vector2i(1, 0)] = MEADOW
	Rules.new_town(town, Vector2i(1, 0))
	why = Rules.legal(town, _pw("thicket", Vector2i(1, 0)))
	check(why == wild, "D2b: Thicket on a town's village refused '%s' (got '%s')" % [wild, why])

	Rules.apply(s, _pw("thicket", Vector2i(1, 0)))
	check(_thk(s) == {Vector2i(1, 0): 2}, "D2b: Thicket played on turn 1: thickets[(1, 0)] == 2 (turn + THICKET_TURNS) (got %s)" % [_thk(s)])
	check(s.energy == 9 and s.used == ["thicket"], "D2b: Thicket pays 1 and is marked used (energy %d, used %s)" % [s.energy, s.used])
	check(s.map.surface[Vector2i(1, 0)] == MapData.Surface.NATURAL and not s.map.improvements.has(Vector2i(1, 0)), "D2b: Thicket leaves the hex's ground alone")
	check(s.events.has("thicket on (1, 0)"), "D2b: Thicket logs 'thicket on (1, 0)' (events %s)" % [s.events])
	why = Rules.legal(s, _pw("thicket", Vector2i(1, 0)))
	check(why == "already a thicket", "D2b: Thicket on a thicket refused 'already a thicket' (got '%s')" % why)
	check(Rules.legal(s, _pw("thicket", Vector2i(2, 0))) == "", "D2b: a second Thicket elsewhere is legal")
	Rules.apply(s, _pw("thicket", Vector2i(2, 0)))
	check(s.energy == 7 and _thk(s).size() == 2, "D2b: the second Thicket this turn pays 2 (energy %d, thickets %s)" % [s.energy, _thk(s)])


## Town 0 at HOME (MEADOW) with one Farm candidate (1, 0) MEADOW and one Clear candidate (-1, 0) FOREST; the only root
## on (0, -1) FOREST (Moss: protected, not a candidate), 2 from (1, 0) and 1 from (-1, 0). Ready (every power, energy 10).
func _st_block_map() -> GameState:
	var s := _tiny({HOME: MEADOW, Vector2i(1, 0): MEADOW, Vector2i(-1, 0): FOREST, Vector2i(0, -1): FOREST})
	Rules.new_town(s, HOME)
	s.roots[Vector2i(0, -1)] = true
	_g3_ready(s)
	return s


# Thicket blocks Farm and Clear; an intent already on it fizzles; it holds through this settlers' turn and the next, then goes
func _st_thicket_blocks() -> void:
	if not _d2b_power("thicket"):
		return
	var s := _st_block_map()
	var t: Dictionary = s.towns[0]
	var farm := Vector2i(1, 0)
	var forest := Vector2i(-1, 0)
	check(Rules.candidates(s, t, Rules.FARM) == [farm] and Rules.candidates(s, t, Rules.CLEAR) == [forest],
		"thicket fixture: Farm candidates [(1, 0)], Clear candidates [(-1, 0)] (got %s, %s)" % [Rules.candidates(s, t, Rules.FARM), Rules.candidates(s, t, Rules.CLEAR)])
	_set_intent(s, 0, Rules.FARM, farm)
	for c in [farm, forest]:
		check(Rules.legal(s, _pw("thicket", c)) == "", "thicket fixture: Thicket legal on %s (got '%s')" % [c, Rules.legal(s, _pw("thicket", c))])
		if Rules.legal(s, _pw("thicket", c)) == "":
			Rules.apply(s, _pw("thicket", c))
	check(not farm in Rules.candidates(s, t, Rules.FARM), "D2b: a thicket leaves candidates(FARM) (got %s)" % [Rules.candidates(s, t, Rules.FARM)])
	check(not forest in Rules.candidates(s, t, Rules.CLEAR), "D2b: a thicket leaves candidates(CLEAR) (got %s)" % [Rules.candidates(s, t, Rules.CLEAR)])
	check(t.resolve == Rules.MAX_RESOLVE and not t.hit, "D2b: Thicket hits no town (%s)" % [t])
	check(not s.events.any(func(e): return "resolve" in e), "D2b: Thicket logs no resolve change (events %s)" % [s.events])

	# turn 1's settlers: the Farm already aimed at the thicket fizzles; the thicket holds into turn 2
	Rules.resolve_settlers(s)
	check(s.events.any(func(e): return "fizzles" in e and str(farm) in e), "D2b: the Farm aimed at the thicket fizzles (events %s)" % [s.events])
	check(not s.map.improvements.has(farm) and s.map.surface[farm] == MapData.Surface.NATURAL and not s.owner.has(farm),
		"D2b: the thicket hex is unchanged after the settlers' turn")
	check(s.turn == 2 and s.phase == GameState.Phase.GROWTH, "thicket fixture: turn 2 (turn %d, phase %d)" % [s.turn, s.phase])
	check(_thk(s).has(farm) and _thk(s).has(forest), "D2b: after one End turn the thickets are still there (got %s)" % [_thk(s)])
	check(not farm in Rules.candidates(s, t, Rules.FARM) and not forest in Rules.candidates(s, t, Rules.CLEAR), "D2b: on turn 2 the thickets still block Farm and Clear")
	check(t.intent.target != farm and t.intent.target != forest, "D2b: turn 2's intent isn't a thicket (got %s)" % [t.intent])

	# turn 2's settlers: still blocked (an intent forced onto it fizzles), then the thickets go
	_set_intent(s, 0, Rules.FARM, farm)
	Rules.apply(s, _gather())
	Rules.resolve_settlers(s)
	check(s.events.any(func(e): return "fizzles" in e and str(farm) in e), "D2b: on turn 2's settlers' turn a Farm on the thicket still fizzles (events %s)" % [s.events])
	check(not s.map.improvements.has(farm) and not s.owner.has(farm), "D2b: the thicket hex is still unfarmed after turn 2")
	check(s.turn == 3, "thicket fixture: turn 3 (turn %d)" % s.turn)
	check(_thk(s).is_empty(), "D2b: after the second End turn the thickets are gone (got %s)" % [_thk(s)])
	check(farm in Rules.candidates(s, t, Rules.FARM) and forest in Rules.candidates(s, t, Rules.CLEAR),
		"D2b: on turn 3 the hexes are candidates again (Farm %s, Clear %s)" % [Rules.candidates(s, t, Rules.FARM), Rules.candidates(s, t, Rules.CLEAR)])
	check(t.intent == {"kind": Rules.FARM, "target": farm}, "D2b: turn 3's intent farms the old thicket hex (got %s)" % [t.intent])


# Thicket and landings: legal_landing refuses a thicket; roll_landings never picks one
func _st_thicket_landing() -> void:
	var s: GameState = Rules.new_game(7)
	var land: Vector2i = s.landings[0].hex
	var t := s.clone()
	_thk(t)[land] = 2
	check(Rules.legal_landing(s, land), "thicket landing fixture: the landing hex is legal")
	check(not Rules.legal_landing(t, land), "D2b: legal_landing refuses a thicket hex")
	var r := s.clone()
	r.landings.clear()
	var legal: Array = r.map.terrain.keys().filter(func(c): return Rules.legal_landing(r, c))
	legal.sort()
	check(legal.size() >= 2, "thicket landing fixture: seed 7 has 2+ legal landing hexes (%d)" % legal.size())
	if legal.size() < 2:
		return
	for c in legal.slice(0, legal.size() - 1):
		_thk(r)[c] = 2
	Rules.roll_landings(r)
	check(r.landings.size() == 1 and r.landings[0].hex == legal.back(),
		"D2b: with a thicket on every legal landing hex but %s, the landing is rolled there (got %s)" % [legal.back(), r.landings])
	var never := true
	for sd in 20:
		var a: GameState = Rules.new_game(sd)
		var first: Vector2i = a.landings[0].hex
		a.landings.clear()
		_thk(a)[first] = 2
		Rules.roll_landings(a)
		if a.landings.size() != 1 or a.landings[0].hex == first:
			never = false
	check(never, "D2b: a thicket on the hex a wave would land on moves the landing elsewhere (seeds 0-19)")


# Thicket: preview == outcome; undo takes it away; clone, copy_from and digest carry thickets
func _st_thicket_consistency() -> void:
	if not _d2b_power("thicket"):
		return
	var g: Game = _g3_game(_st_block_map())
	var d0 := g.state.digest()
	check(g.act(_pw("thicket", Vector2i(1, 0))), "thicket fixture: Thicket plays (%s)" % g.refusal)
	check(_thk(g.state).has(Vector2i(1, 0)), "D2b: the Game's state has the thicket")
	check(g.state.digest() != d0, "D2b: a thicket changes the digest")
	var p: int = g.preview().digest()
	check(g.end_turn(), "thicket fixture: End turn")
	check(g.state.digest() == p, "D2b: preview == outcome after a Thicket")
	var u: Game = _g3_game(_st_block_map())
	check(u.act(_pw("thicket", Vector2i(1, 0))) and u.undo(), "thicket fixture: Thicket, then undo")
	check(_thk(u.state).is_empty() and u.state.digest() == d0, "D2b: undo takes the thicket away (thickets %s)" % [_thk(u.state)])

	var s := _st_block_map()
	_thk(s)[Vector2i(1, 0)] = 2
	var c := s.clone()
	check(_thk(c) == {Vector2i(1, 0): 2} and not is_same(_thk(c), _thk(s)), "D2b: clone copies thickets into its own Dictionary (got %s)" % [_thk(c)])
	check(c.digest() == s.digest(), "D2b: clone has the same digest with a thicket")
	_thk(c)[Vector2i(-1, 0)] = 3
	check(_thk(s).size() == 1, "D2b: editing the clone's thickets leaves the original alone")
	check(c.digest() != s.digest(), "D2b: thickets change the digest")
	_thk(c).erase(Vector2i(-1, 0))
	_thk(c)[Vector2i(1, 0)] = 3
	check(c.digest() != s.digest(), "D2b: a thicket's last turn changes the digest")
	var to := _st_block_map()
	to.copy_from(s)
	check(_thk(to) == {Vector2i(1, 0): 2} and to.digest() == s.digest(), "D2b: copy_from copies thickets (got %s)" % [_thk(to)])


## Undertow: (0, 0) FOREST, the only root; meadows (1, 0)..(6, 0), each by the sea; town 0 at (6, 0); landings at
## (4, 0) (4 from the root) and (5, 0) (5 away). Ready (every power, energy 10).
func _st_undertow_map() -> GameState:
	var rows := {Vector2i(0, 0): FOREST}
	for q in range(1, 7):
		rows[Vector2i(q, 0)] = MEADOW
	var s := _tiny(rows)
	s.roots[Vector2i(0, 0)] = true
	Rules.new_town(s, Vector2i(6, 0))
	s.landings.append({"hex": Vector2i(4, 0)})
	s.landings.append({"hex": Vector2i(5, 0)})
	_g3_ready(s)
	return s


# Undertow's targets: a pending landing within 4, not already shaken; the effect: that landing carries resolve 3
func _st_undertow_legal() -> void:
	if not _d2b_power("undertow"):
		return
	var s := _st_undertow_map()
	var why := Rules.legal(s, _pw("undertow", Vector2i(4, 0)))
	check(why == "", "D2b: Undertow legal on a pending landing 4 from the root (got '%s')" % why)
	why = Rules.legal(s, _pw("undertow", Vector2i(5, 0)))
	check("out of range" in why and "within 4" in why, "D2b: Undertow on a landing 5 away refused out of range, within 4 (got '%s')" % why)
	why = Rules.legal(s, _pw("undertow", Vector2i(3, 0)))
	check(why == "undertow targets a landing", "D2b: Undertow on a hex with no landing refused 'undertow targets a landing' (got '%s')" % why)
	why = Rules.legal(s, _pw("undertow", Vector2i(0, 0)))
	check(why == "undertow targets a landing", "D2b: Undertow on the root refused 'undertow targets a landing' (got '%s')" % why)
	Rules.apply(s, _pw("undertow", Vector2i(4, 0)))
	check(s.landings[0] == {"hex": Vector2i(4, 0), "resolve": 3}, "D2b: Undertow: the landing carries resolve SHAKEN_RESOLVE (got %s)" % [s.landings[0]])
	check(s.landings[1] == {"hex": Vector2i(5, 0)}, "D2b: Undertow leaves the other landing alone (got %s)" % [s.landings[1]])
	check(s.energy == 9 and s.used == ["undertow"], "D2b: Undertow pays 1 and is marked used (energy %d, used %s)" % [s.energy, s.used])
	check(s.events.has("undertow on (4, 0)"), "D2b: Undertow logs 'undertow on (4, 0)' (events %s)" % [s.events])
	check(s.towns[0].resolve == Rules.MAX_RESOLVE and not s.towns[0].hit, "D2b: Undertow hits no town (%s)" % [s.towns[0]])
	check(not s.events.any(func(e): return "resolve" in e), "D2b: Undertow logs no resolve change (events %s)" % [s.events])
	why = Rules.legal(s, _pw("undertow", Vector2i(4, 0)))
	check(why == "already shaken", "D2b: Undertow on a shaken landing refused 'already shaken' (got '%s')" % why)
	var R: Script = Rules
	check(_takes(R, "new_town", 3), "D2b: Rules.new_town(s, hex, resolve)")
	if _takes(R, "new_town", 3):
		var n := _tiny({HOME: MEADOW, Vector2i(1, 0): MEADOW})
		var t: Dictionary = R.call("new_town", n, HOME, 2)
		check(t.resolve == 2, "D2b: new_town(s, hex, 2) starts the town at resolve 2 (got %s)" % [t])
		check(Rules.new_town(n, Vector2i(1, 0)).resolve == Rules.MAX_RESOLVE, "D2b: new_town(s, hex) still starts at MAX_RESOLVE")


# a shaken landing arrives with resolve 3, an unshaken one with 5; preview == outcome
func _st_undertow_arrival() -> void:
	if not _d2b_power("undertow"):
		return
	var s := _st_undertow_map()
	var g: Game = _g3_game(s)
	check(g.act(_pw("undertow", Vector2i(4, 0))), "undertow fixture: Undertow plays (%s)" % g.refusal)
	var p: int = g.preview().digest()
	check(g.end_turn(), "undertow fixture: End turn")
	check(g.state.digest() == p, "D2b: preview == outcome after an Undertow")
	var towns: Array = g.state.towns
	check(towns.size() == 3, "undertow fixture: both landings land (towns %s)" % [towns])
	if towns.size() != 3:
		return
	check(towns[1].home == Vector2i(4, 0) and towns[1].resolve == 3, "D2b: the shaken landing's town arrives with resolve 3 (got %s)" % [towns[1]])
	check(towns[2].home == Vector2i(5, 0) and towns[2].resolve == Rules.MAX_RESOLVE, "D2b: the unshaken landing's town arrives with resolve 5 (got %s)" % [towns[2]])
	check(g.state.events.has("town 1 lands at (4, 0)"), "D2b: 'town 1 lands at (4, 0)' is logged (events %s)" % [g.state.events])


# a root spread onto the shaken landing's hex after Undertow: the town lands nearby, still shaken
func _st_undertow_redirect() -> void:
	if not _d2b_power("undertow"):
		return
	var s := _st_undertow_map()
	s.landings.remove_at(1)
	s.roots[Vector2i(2, 0)] = true  # so Spread reaches (4, 0)
	Rules.apply(s, _pw("undertow", Vector2i(4, 0)))
	s.phase = GameState.Phase.GROWTH  # (a fixture: Spread comes before the powers in a real turn)
	check(Rules.legal(s, _spread(Vector2i(4, 0))) == "", "undertow fixture: Spread onto the landing hex legal (got '%s')" % Rules.legal(s, _spread(Vector2i(4, 0))))
	if Rules.legal(s, _spread(Vector2i(4, 0))) != "":
		return
	Rules.apply(s, _spread(Vector2i(4, 0)))
	check(not Rules.legal_landing(s, Vector2i(4, 0)), "undertow fixture: the rooted landing hex is no longer a legal landing")
	Rules.resolve_settlers(s)
	check(s.towns.size() == 2, "undertow fixture: the landing lands (towns %s)" % [s.towns])
	if s.towns.size() != 2:
		return
	check(s.towns[1].home == Vector2i(3, 0), "D2b: the redirected town lands on the nearest legal hex (3, 0) (got %s)" % [s.towns[1].home])
	check(s.towns[1].resolve == 3, "D2b: the redirected town still arrives shaken, resolve 3 (got %s)" % [s.towns[1]])
	check(s.roots.has(Vector2i(4, 0)), "D2b: the root on the landing hex stays")


## Rockslide: (0, 0) FOREST, the only root; (2, 0) HILLS (2 away) with town 0's farm; (1, -1) HILLS unimproved (1 away);
## town 0 at (4, -1) with farms (3, 0) and (3, -1), both next to (2, 0); town 1 at (1, 2) (3 from town 0) with a camp on
## (1, 1) FOREST, next to (2, 0); town 2 at (-2, 0) with a farm (-2, 1), far from it; (1, 0), (2, 1), (2, -1) MEADOW free.
## Every town at resolve 5. Ready (every power, energy 10), spirit `spirit`.
func _st_rock_map(spirit: String) -> GameState:
	var s := _tiny({Vector2i(0, 0): FOREST, Vector2i(1, 0): MEADOW, Vector2i(2, 0): HILLS, Vector2i(3, 0): MEADOW,
		Vector2i(3, -1): MEADOW, Vector2i(4, -1): MEADOW, Vector2i(1, 1): FOREST, Vector2i(1, 2): MEADOW, Vector2i(2, 1): MEADOW,
		Vector2i(2, -1): MEADOW, Vector2i(1, -1): HILLS, Vector2i(-2, 0): MEADOW, Vector2i(-2, 1): MEADOW})
	s.spirit = spirit
	s.roots[Vector2i(0, 0)] = true
	Rules.new_town(s, Vector2i(4, -1))
	Rules.new_town(s, Vector2i(1, 2))
	Rules.new_town(s, Vector2i(-2, 0))
	_farm(s, Vector2i(2, 0), 0)
	_farm(s, Vector2i(3, 0), 0)
	_farm(s, Vector2i(3, -1), 0)
	_camp(s, Vector2i(1, 1), 1)
	_farm(s, Vector2i(-2, 1), 2)
	_g3_ready(s)
	return s


func _st_rockslide_legal() -> void:
	if not _d2b_power("rockslide"):
		return
	var s := _st_rock_map("moss")
	check(Hex.distance(Vector2i.ZERO, Vector2i(2, 0)) == 2 and Hex.distance(Vector2i(4, -1), Vector2i(1, 2)) == 3, "rockslide fixture: distances")
	var why := Rules.legal(s, _pw("rockslide", Vector2i(2, 0)))
	check(why == "", "D2b: Rockslide legal on hills with a farm (got '%s')" % why)
	why = Rules.legal(s, _pw("rockslide", Vector2i(1, -1)))
	check(why == "", "D2b: Rockslide legal on unimproved hills (got '%s')" % why)
	for c in [Vector2i(1, 0), Vector2i(0, 0), Vector2i(1, 1), Vector2i(2, -1)]:
		why = Rules.legal(s, _pw("rockslide", c))
		check(why == "rockslide targets hills", "D2b: Rockslide on %s %s refused 'rockslide targets hills' (got '%s')" % [Island.NAMES[s.map.terrain[c]], c, why])


# Rockslide: farms and camps on the hills and around ruined; each owning town loses 1 once, in id order; others untouched
func _st_rockslide_effect() -> void:
	if not _d2b_power("rockslide"):
		return
	var s := _st_rock_map("moss")
	Rules.apply(s, _pw("rockslide", Vector2i(2, 0)))
	for c in [Vector2i(2, 0), Vector2i(3, 0), Vector2i(3, -1), Vector2i(1, 1)]:
		check(not s.owner.has(c) and not s.worked.has(c), "D2b: Rockslide: %s is no longer owned or worked" % c)
		check(_imp_at(s, c, s.map.improvements[c].kind if s.map.improvements.has(c) else -1, MapData.State.RUINED), "D2b: Rockslide: the improvement on %s is a ruin" % c)
	check(s.owner.get(Vector2i(-2, 1), -1) == 2 and _has_imp(s, Vector2i(-2, 1), MapData.Kind.FARM), "D2b: Rockslide: a far farm stays")
	check(s.towns[0].resolve == 4 and s.towns[0].hit, "D2b: Rockslide: town 0 lost three fields and loses 1 resolve once (%s)" % [s.towns[0]])
	check(s.towns[1].resolve == 4 and s.towns[1].hit, "D2b: Rockslide: town 1 lost its camp and loses 1 resolve (%s)" % [s.towns[1]])
	check(s.towns[2].resolve == 5 and not s.towns[2].hit, "D2b: Rockslide: town 2, no field hit, is untouched (%s)" % [s.towns[2]])
	check(_count(s.events, "town 0 resolve 4") == 1, "D2b: Rockslide: one resolve event for town 0 (events %s)" % [s.events])
	var a := s.events.find("town 0 resolve 4")
	var b := s.events.find("town 1 resolve 4")
	check(a != -1 and b != -1 and a < b, "D2b: Rockslide damages towns in id order (events %s)" % [s.events])
	check(s.events.has("rockslide on (2, 0)"), "D2b: Rockslide logs 'rockslide on (2, 0)' (events %s)" % [s.events])
	check(s.energy == 8 and s.used == ["rockslide"], "D2b: Rockslide pays 2 and is marked used (energy %d, used %s)" % [s.energy, s.used])
	var bare := _st_rock_map("moss")
	var look := _imp_vals(bare.map)
	Rules.apply(bare, _pw("rockslide", Vector2i(1, -1)))
	check(_imp_vals(bare.map) == look and bare.towns.all(func(t): return t.resolve == 5 and not t.hit),
		"D2b: Rockslide on hills with nothing owned around ruins nothing and hits no town")
	var g: Game = _g3_game(_st_rock_map("moss"))
	check(g.act(_pw("rockslide", Vector2i(2, 0))), "rockslide fixture: Rockslide plays in a Game (%s)" % g.refusal)
	var p: int = g.preview().digest()
	check(g.end_turn() and g.state.digest() == p, "D2b: preview == outcome after a Rockslide")


# Cairn: a Rockslide that breaks a town sets off an Aftershock (town 1, 3 away, loses 2 more); Moss: no aftershock
func _st_rockslide_aftershock() -> void:
	if not _d2b_power("rockslide"):
		return
	for spirit in ["cairn", "moss"]:
		var s := _st_rock_map(spirit)
		s.towns[0]["resolve"] = 1
		Rules.apply(s, _pw("rockslide", Vector2i(2, 0)))
		check(not s.towns[0].alive and _count(s.events, "town 0 leaves") == 1, "rockslide shock fixture (%s): town 0 leaves once (events %s)" % [spirit, s.events])
		if spirit == "cairn":
			check(_count(s.events, "aftershock hits town 1") == 1, "D2b: a Cairn Rockslide that breaks town 0 shakes town 1 (events %s)" % [s.events])
			check(s.towns[1].resolve == 2, "D2b: town 1 loses 2 from the Aftershock and 1 from the Rockslide (resolve %d)" % s.towns[1].resolve)
			check(not s.events.has("aftershock hits town 2") and s.towns[2].resolve == 5, "D2b: town 2, far away, isn't shaken (%s)" % [s.towns[2]])
		else:
			check(not s.events.any(func(e): return "aftershock" in e), "D2b: a Moss Rockslide sets off no aftershock (events %s)" % [s.events])
			check(s.towns[1].resolve == 4, "D2b: under Moss town 1 loses only the Rockslide's 1 (resolve %d)" % s.towns[1].resolve)


# reach and cost: each new power refuses one hex past its own reach; a reuse costs REUSE_COST more
func _st_reach_cost() -> void:
	for id in ["thicket", "undertow", "rockslide"]:
		if not _d2b_power(id):
			continue
		var s := _dr_reach_map()
		var reach: int = D4_POWERS[id].reach
		var past := Vector2i(reach + 1, 0)
		var why := Rules.legal(s, _pw(id, past))
		check("out of range" in why and ("within %d" % reach) in why, "D2b: %s one hex past its reach %d refused out of range (got '%s')" % [id, reach, why])
		check(not "out of range" in Rules.legal(s, _pw(id, Vector2i(reach, 0))), "D2b: %s at its reach %d isn't out of range" % [id, reach])
		check(Rules.cost(s, id) == D4_POWERS[id].cost, "D2b: %s costs %d (got %d)" % [id, D4_POWERS[id].cost, Rules.cost(s, id)])
		s.used.append(id)
		check(Rules.cost(s, id) == D4_POWERS[id].cost + Rules.REUSE_COST, "D2b: %s used once this turn costs %d (got %d)" % [id, D4_POWERS[id].cost + Rules.REUSE_COST, Rules.cost(s, id)])
		s.energy = D4_POWERS[id].cost
		why = Rules.legal(s, _pw(id, Vector2i(1, 0)))
		check(why == "not enough energy", "D2b: %s reused with only its base cost in energy refused 'not enough energy' (got '%s')" % [id, why])


# saves: a Moss, Tide and Cairn game, each with its new power played, round-trips mid-turn and after End turn
func _st_saves() -> void:
	if not _has_spirits():
		return
	var S := _sv_script()
	var kit := {"moss": "thicket", "tide": "undertow", "cairn": "rockslide"}
	for spirit in kit:
		var id: String = kit[spirit]
		if not _d2b_power(id):
			continue
		var g: Game = null
		for sd in 40:
			var x := Game.new()
			x.start(sd, spirit)
			for turn in 5:
				if x.state.phase == GameState.Phase.OVER or not x.act(_gather()):
					break
				var ts := Rules.targets(x.state, {"type": "power", "id": id})
				if not ts.is_empty() and x.act(_pw(id, ts[0])):
					g = x
					break
				x.end_turn()
			if g != null:
				break
		check(g != null, "D2b save fixture: a %s game (seeds 0-39, turns 1-5) where %s plays" % [spirit, id])
		if g == null:
			continue
		var h: Variant = _sv_load(S.call("decode", S.call("encode", g.call("to_save"))))
		check(h != null and h.state.digest() == g.state.digest(), "D2b: a %s save with %s played this turn loads with the same digest" % [spirit, id])
		if h != null and id == "undertow":
			check(h.state.landings.any(func(l): return l.get("resolve") == 3), "D2b: the loaded Tide game's landing is still shaken (landings %s)" % [h.state.landings])
		check(g.end_turn(), "D2b save fixture: End turn (%s)" % spirit)
		h = _sv_load(S.call("decode", S.call("encode", g.call("to_save"))))
		check(h != null and h.state.digest() == g.state.digest(), "D2b: a %s save after End turn (with %s in the record) loads with the same digest" % [spirit, id])
		if h != null:
			check(h.call("to_save").get("record").any(func(a): return a.get("id") == id), "D2b: the loaded %s game's record has the %s play" % [spirit, id])


# --- D4: Wisp, Dread, Regrow and Windseed (research/plans/draft-d4.md) ---

const D4_NEW := ["wisp", "dread", "regrow", "windseed"]
const D4_WISP_NO := "wisp leads a town's settlers to other land they could work"
const D4_DREAD_NO := "dread targets a town"
const D4_DREAD_LOW := "only a town at 3 resolve or less flees"  # "only a town at %d resolve or less flees" % DREAD_AT
const D4_REGROW_NO := "regrow targets scarred land"
const D4_WINDSEED_NO := "windseed targets untouched forest, meadow or hills"
var _d4_missing := {}  # power id -> reported missing from Rules.POWERS


func _test_d4() -> void:
	check(_rc("DREAD_AT") == 3, "D4: DREAD_AT 3 (got %s)" % [_rc("DREAD_AT")])
	_d4_wisp_legal()
	_d4_wisp_effect()
	_d4_wisp_town()
	_d4_wisp_preview()
	_d4_dread_legal()
	_d4_dread_effect()
	_d4_regrow_legal()
	_d4_regrow_effect()
	_d4_windseed_legal()
	_d4_windseed_effect()
	_d4_windseed_landing()
	_d4_reach_cost()
	_d4_saves()


## Rules.POWERS has id (one FAIL per missing id), so legal / cost never index a power that isn't there.
func _d4_power(id: String) -> bool:
	if Rules.POWERS.has(id):
		return true
	if not _d4_missing.has(id):
		_d4_missing[id] = true
		check(false, "D4: Rules.POWERS has %s (the rest of its tests need it)" % id)
	return false


## Rules.wisp_town(s, c), reached by name so this file compiles without it ("missing" and one FAIL if it isn't there).
func _d4_wisp_town_of(s: GameState, c: Vector2i) -> Variant:
	var R: Script = Rules
	if not R.has_method("wisp_town"):
		if not _d4_missing.has("wisp_town"):
			_d4_missing["wisp_town"] = true
			check(false, "D4: Rules.wisp_town(s, c) exists")
		return "missing"
	return R.call("wisp_town", s, c)


## Wisp: (0, 0) FOREST, the only root; town 0 at (2, 0) MEADOW with Farm candidates (1, 0) (1 from the root), (2, -1)
## (2 away) and (3, 0) (3 away), intent Farm (2, -1). `two`: also town 1 at (1, 1) with Farm candidates (0, 1) and (1, 0),
## intent Farm (0, 1). Ready (every power, energy 10).
func _d4_wisp_map(two := false) -> GameState:
	var rows := {Vector2i(0, 0): FOREST, Vector2i(1, 0): MEADOW, Vector2i(2, 0): MEADOW, Vector2i(3, 0): MEADOW, Vector2i(2, -1): MEADOW}
	if two:
		rows[Vector2i(1, 1)] = MEADOW
		rows[Vector2i(0, 1)] = MEADOW
	var s := _tiny(rows)
	s.roots[Vector2i(0, 0)] = true
	Rules.new_town(s, Vector2i(2, 0))
	_set_intent(s, 0, Rules.FARM, Vector2i(2, -1))
	if two:
		Rules.new_town(s, Vector2i(1, 1))
		_set_intent(s, 1, Rules.FARM, Vector2i(0, 1))
	_g3_ready(s)
	return s


# Wisp's targets: another candidate of a live, non-idle town; refused on its current target, land no town could work,
# when the only town is idle or gone, and out of reach
func _d4_wisp_legal() -> void:
	if not _d4_power("wisp"):
		return
	var s := _d4_wisp_map()
	var cands := Rules.candidates(s, s.towns[0], Rules.FARM)
	check(cands == [Vector2i(1, 0), Vector2i(2, -1), Vector2i(3, 0)], "D4: wisp fixture: town 0's Farm candidates are (1, 0), (2, -1), (3, 0) (got %s)" % [cands])
	var why := Rules.legal(s, _pw("wisp", Vector2i(1, 0)))
	check(why == "", "D4: Wisp legal on another Farm candidate of a farming town (got '%s')" % why)
	var bad := {Vector2i(2, -1): "the town's current target", Vector2i(0, 0): "a rooted forest no town could farm",
		Vector2i(2, 0): "the town's own village"}
	for c in bad:
		why = Rules.legal(s, _pw("wisp", c))
		check(why == D4_WISP_NO, "D4: Wisp on %s %s refused '%s' (got '%s')" % [bad[c], c, D4_WISP_NO, why])
	why = Rules.legal(s, _pw("wisp", Vector2i(3, 0)))
	check("out of range" in why and "within 2" in why, "D4: Wisp on a candidate 3 from the root refused out of range, within 2 (got '%s')" % why)
	var idle := _d4_wisp_map()
	_set_intent(idle, 0, Rules.IDLE, null)
	why = Rules.legal(idle, _pw("wisp", Vector2i(1, 0)))
	check(why == D4_WISP_NO, "D4: Wisp with the only town idle refused '%s' (got '%s')" % [D4_WISP_NO, why])
	var gone := _d4_wisp_map()
	Rules.leave(gone, gone.towns[0])
	why = Rules.legal(gone, _pw("wisp", Vector2i(1, 0)))
	check(why == D4_WISP_NO, "D4: Wisp with the only town gone refused '%s' (got '%s')" % [D4_WISP_NO, why])


# Wisp: the town's target moves, nothing else (no hit, no resolve, the map untouched); at the settlers' turn it farms the new hex
func _d4_wisp_effect() -> void:
	if not _d4_power("wisp"):
		return
	var s := _d4_wisp_map()
	var t: Dictionary = s.towns[0]
	Rules.apply(s, _pw("wisp", Vector2i(1, 0)))
	check(t.intent == {"kind": Rules.FARM, "target": Vector2i(1, 0)}, "D4: Wisp moves town 0's Farm to (1, 0) (got %s)" % [t.intent])
	check(not t.hit and t.resolve == Rules.MAX_RESOLVE, "D4: Wisp doesn't hit the town (%s)" % [t])
	check(s.events.has("wisp on (1, 0)") and s.events.has("wisp leads town 0"), "D4: Wisp logs 'wisp on (1, 0)' and 'wisp leads town 0' (events %s)" % [s.events])
	check(not s.events.any(func(e): return "resolve" in e), "D4: Wisp logs no resolve change (events %s)" % [s.events])
	check(s.energy == 9 and s.used == ["wisp"], "D4: Wisp pays 1 and is marked used (energy %d, used %s)" % [s.energy, s.used])
	check(not s.map.improvements.has(Vector2i(1, 0)) and s.map.surface[Vector2i(1, 0)] == MapData.Surface.NATURAL, "D4: Wisp leaves the map alone")
	Rules.resolve_settlers(s)
	check(s.events.has("town 0 farms (1, 0)"), "D4: at the settlers' turn the led town farms (1, 0) (events %s)" % [s.events])
	check(_has_imp(s, Vector2i(1, 0), MapData.Kind.FARM) and s.owner.get(Vector2i(1, 0), -1) == 0, "D4: (1, 0) is town 0's farm after the settlers' turn")
	check(not s.map.improvements.has(Vector2i(2, -1)), "D4: the old target (2, -1) stays unworked")


# wisp_town: the lowest-id live, non-idle town with the hex among its candidates and not its current target, or null
func _d4_wisp_town() -> void:
	var s := _d4_wisp_map(true)
	var c1 := Rules.candidates(s, s.towns[1], Rules.FARM)
	check(c1 == [Vector2i(0, 1), Vector2i(1, 0)], "D4: wisp fixture: town 1's Farm candidates are (0, 1), (1, 0) (got %s)" % [c1])
	var w: Variant = _d4_wisp_town_of(s, Vector2i(1, 0))
	if w is String:
		return
	check(w is Dictionary and w.get("id") == 0, "D4: wisp_town on (1, 0), a candidate of towns 0 and 1, is town 0 (got %s)" % [w])
	check(_d4_wisp_town_of(s, Vector2i(0, 0)) == null, "D4: wisp_town on land no town could work is null")
	check(_d4_wisp_town_of(s, Vector2i(2, -1)) == null, "D4: wisp_town on town 0's current target (no other town's candidate) is null")
	check(_d4_wisp_town_of(s, Vector2i(0, 1)) == null, "D4: wisp_town on town 1's current target (no other town's candidate) is null")
	var u := _d4_wisp_map(true)
	_set_intent(u, 0, Rules.FARM, Vector2i(1, 0))
	w = _d4_wisp_town_of(u, Vector2i(1, 0))
	check(w is Dictionary and w.get("id") == 1, "D4: wisp_town skips a town whose current target it is: town 1 (got %s)" % [w])
	if not _d4_power("wisp"):
		return
	Rules.apply(s, _pw("wisp", Vector2i(1, 0)))
	check(s.towns[0].intent.target == Vector2i(1, 0) and s.towns[1].intent.target == Vector2i(0, 1),
		"D4: with two towns sharing the candidate the lowest id follows; the other keeps its target (got %s, %s)" % [s.towns[0].intent, s.towns[1].intent])
	check(s.events.has("wisp leads town 0") and not s.events.has("wisp leads town 1"), "D4: Wisp logs 'wisp leads town 0' only (events %s)" % [s.events])
	check(Rules.legal(u, _pw("wisp", Vector2i(1, 0))) == "", "D4: Wisp legal on town 0's target when town 1 could work it (got '%s')" % Rules.legal(u, _pw("wisp", Vector2i(1, 0))))
	if Rules.legal(u, _pw("wisp", Vector2i(1, 0))) == "":
		Rules.apply(u, _pw("wisp", Vector2i(1, 0)))
		check(u.towns[1].intent.target == Vector2i(1, 0) and u.towns[0].intent.target == Vector2i(1, 0),
			"D4: town 1 follows; town 0 keeps (1, 0) (got %s, %s)" % [u.towns[0].intent, u.towns[1].intent])
		check(u.events.has("wisp leads town 1"), "D4: Wisp logs 'wisp leads town 1' (events %s)" % [u.events])


# Wisp: preview == outcome
func _d4_wisp_preview() -> void:
	if not _d4_power("wisp"):
		return
	var g: Game = _g3_game(_d4_wisp_map())
	check(g.act(_pw("wisp", Vector2i(1, 0))), "D4: wisp fixture: Wisp plays in a Game (%s)" % g.refusal)
	var p: int = g.preview().digest()
	check(g.end_turn(), "D4: wisp fixture: End turn")
	check(g.state.digest() == p, "D4: preview == outcome after a Wisp")
	check(_has_imp(g.state, Vector2i(1, 0), MapData.Kind.FARM), "D4: the Game's town farms the Wisp's hex")


## Dread: a row of meadows (q -4..10, r 0), the only root (3, -1); town 0 at (3, 0) (1 from the root) at resolve 3 with farms
## (2, 0) and (4, 0); town 1 at (6, 0) (3 from town 0, 4 from the root); town 2 at (10, 0) (7 away); both at 5. Ready.
func _d4_dread_map(spirit: String) -> GameState:
	var s := _sp2_shock_map(spirit, [Vector2i(3, 0), Vector2i(6, 0), Vector2i(10, 0)], [3, 5, 5])
	_farm(s, Vector2i(2, 0), 0)
	_farm(s, Vector2i(4, 0), 0)
	return s


func _d4_dread_legal() -> void:
	if not _d4_power("dread"):
		return
	var s := _d4_dread_map("moss")
	var why := Rules.legal(s, _pw("dread", Vector2i(3, 0)))
	check(why == "", "D4: Dread legal on a town at resolve 3 (got '%s')" % why)
	s.towns[0]["resolve"] = 1
	why = Rules.legal(s, _pw("dread", Vector2i(3, 0)))
	check(why == "", "D4: Dread legal on a town at resolve 1 (got '%s')" % why)
	s.towns[0]["resolve"] = 4
	why = Rules.legal(s, _pw("dread", Vector2i(3, 0)))
	check(why == D4_DREAD_LOW, "D4: Dread on a town at resolve 4 refused '%s' (got '%s')" % [D4_DREAD_LOW, why])
	for c in [Vector2i(2, 0), Vector2i(3, -1), Vector2i(4, 0)]:
		why = Rules.legal(s, _pw("dread", c))
		check(why == D4_DREAD_NO, "D4: Dread on %s, no town's village, refused '%s' (got '%s')" % [c, D4_DREAD_NO, why])
	var gone := _d4_dread_map("moss")
	Rules.leave(gone, gone.towns[0])
	why = Rules.legal(gone, _pw("dread", Vector2i(3, 0)))
	check(why == D4_DREAD_NO, "D4: Dread on a town that has left refused '%s' (got '%s')" % [D4_DREAD_NO, why])
	var far := _d4_dread_map("moss")
	far.towns[1]["resolve"] = 2
	why = Rules.legal(far, _pw("dread", Vector2i(6, 0)))
	check("out of range" in why and "within 2" in why, "D4: Dread on a shaken town 4 from the root refused out of range, within 2 (got '%s')" % why)


# Dread: the town leaves (village and farms ruined); Cairn's Aftershock chains from it, Moss's doesn't
func _d4_dread_effect() -> void:
	if not _d4_power("dread"):
		return
	for spirit in ["moss", "cairn"]:
		var s := _d4_dread_map(spirit)
		Rules.apply(s, _pw("dread", Vector2i(3, 0)))
		check(not s.towns[0].alive and _count(s.events, "town 0 leaves") == 1, "D4: Dread (%s): town 0 leaves, once (events %s)" % [spirit, s.events])
		check(_imp_at(s, Vector2i(3, 0), MapData.Kind.VILLAGE, MapData.State.RUINED), "D4: Dread (%s): town 0's village is a ruin" % spirit)
		for c in [Vector2i(2, 0), Vector2i(4, 0)]:
			check(_imp_at(s, c, MapData.Kind.FARM, MapData.State.RUINED) and not s.owner.has(c) and not s.worked.has(c),
				"D4: Dread (%s): town 0's farm on %s is a ruin, no longer owned or worked" % [spirit, c])
		check(s.events.has("dread on (3, 0)"), "D4: Dread logs 'dread on (3, 0)' (events %s)" % [s.events])
		check(s.energy == 8 and s.used == ["dread"], "D4: Dread pays 2 and is marked used (energy %d, used %s)" % [s.energy, s.used])
		check(s.towns[2].resolve == 5 and not s.events.has("aftershock hits town 2"), "D4: Dread (%s): town 2, 7 away, is untouched (%s)" % [spirit, s.towns[2]])
		if spirit == "cairn":
			check(_count(s.events, "aftershock hits town 1") == 1, "D4: a Cairn Dread sets off an Aftershock on town 1, 3 away (events %s)" % [s.events])
			check(s.towns[1].resolve == 3 and s.towns[1].hit, "D4: the Aftershock costs town 1 2 resolve (%s)" % [s.towns[1]])
		else:
			check(not s.events.any(func(e): return "aftershock" in e), "D4: a Moss Dread sets off no aftershock (events %s)" % [s.events])
			check(s.towns[1].resolve == 5 and not s.towns[1].hit, "D4: under Moss town 1 is untouched (%s)" % [s.towns[1]])


## Regrow: (0, 0) FOREST, the only root; scars on (1, 0) (1 away), on its neighbours (2, 0) MEADOW and (1, -1) HILLS, and on (3, 0)
## (beside (2, 0), not (1, 0); 3 from the root); (2, -1) MEADOW CLEARED and (1, 1) MEADOW NATURAL beside (1, 0); town 0 at (0, 1),
## beside (1, 0); 19 spare meadows far off (so 4 scars don't lose). Ready.
func _d4_regrow_map() -> GameState:
	var rows := {}
	for c in Hex.spiral(Vector2i(-6, 3), 2):
		rows[c] = MEADOW
	for c in [Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0), Vector2i(2, -1), Vector2i(1, 1), Vector2i(0, 1)]:
		rows[c] = MEADOW
	rows[Vector2i(0, 0)] = FOREST
	rows[Vector2i(1, -1)] = HILLS
	var s := _tiny(rows)
	s.roots[Vector2i(0, 0)] = true
	Rules.new_town(s, Vector2i(0, 1))
	for c in [Vector2i(1, 0), Vector2i(2, 0), Vector2i(1, -1), Vector2i(3, 0)]:
		Rules.scar(s, c)
	s.map.surface[Vector2i(2, -1)] = MapData.Surface.CLEARED
	_g3_ready(s)
	return s


func _d4_regrow_legal() -> void:
	if not _d4_power("regrow"):
		return
	var s := _d4_regrow_map()
	for c in [Vector2i(1, 0), Vector2i(2, 0), Vector2i(1, -1)]:
		var why := Rules.legal(s, _pw("regrow", c))
		check(why == "", "D4: Regrow legal on scarred %s (got '%s')" % [c, why])
	var bad := {Vector2i(1, 1): "wild meadow", Vector2i(2, -1): "cleared land", Vector2i(0, 0): "the rooted forest", Vector2i(0, 1): "a town's village"}
	for c in bad:
		var why := Rules.legal(s, _pw("regrow", c))
		check(why == D4_REGROW_NO, "D4: Regrow on %s %s refused '%s' (got '%s')" % [bad[c], c, D4_REGROW_NO, why])
	var why := Rules.legal(s, _pw("regrow", Vector2i(3, 0)))
	check("out of range" in why and "within 2" in why, "D4: Regrow on a scar 3 from the root refused out of range, within 2 (got '%s')" % why)


# Regrow: the scar and its scarred neighbours grow wild (NATURAL); unscarred neighbours and a scar further off untouched; no damage
func _d4_regrow_effect() -> void:
	if not _d4_power("regrow"):
		return
	var s := _d4_regrow_map()
	var scars := Rules.scar_land(s).x
	check(scars == 4, "D4: regrow fixture: 4 scars (got %d)" % scars)
	var village: Variant = _imp_vals(s.map).get(Vector2i(0, 1))
	Rules.apply(s, _pw("regrow", Vector2i(1, 0)))
	for c in [Vector2i(1, 0), Vector2i(2, 0), Vector2i(1, -1)]:
		check(s.map.surface[c] == MapData.Surface.NATURAL and not s.map.improvements.has(c), "D4: Regrow: %s is NATURAL again (surface %d)" % [c, s.map.surface[c]])
	check(s.map.surface[Vector2i(3, 0)] == MapData.Surface.SCARRED, "D4: Regrow: the scar on (3, 0), not beside the target, stays")
	check(s.map.surface[Vector2i(2, -1)] == MapData.Surface.CLEARED, "D4: Regrow: cleared (2, -1) beside it stays cleared")
	check(s.map.surface[Vector2i(1, 1)] == MapData.Surface.NATURAL, "D4: Regrow: wild (1, 1) stays wild")
	check(_imp_vals(s.map).get(Vector2i(0, 1)) == village, "D4: Regrow: the village beside it is untouched")
	check(Rules.scar_land(s).x == scars - 3, "D4: Regrow: the scar count drops by 3 (got %d)" % Rules.scar_land(s).x)
	check(s.towns[0].resolve == Rules.MAX_RESOLVE and not s.towns[0].hit, "D4: Regrow hits no town (%s)" % [s.towns[0]])
	check(not s.events.any(func(e): return "resolve" in e), "D4: Regrow logs no resolve change (events %s)" % [s.events])
	check(s.events.has("regrow on (1, 0)"), "D4: Regrow logs 'regrow on (1, 0)' (events %s)" % [s.events])
	check(s.energy == 8 and s.used == ["regrow"], "D4: Regrow pays 2 and is marked used (energy %d, used %s)" % [s.energy, s.used])
	check(s.roots.has(Vector2i(0, 0)), "D4: Regrow keeps the root")


## Windseed: (0, 0) FOREST, the only root; wild (1, 0) MEADOW, (-1, 0) FOREST, (1, -1) HILLS (1 away), (3, 0) MEADOW (3 away),
## (4, 0) MEADOW (4 away); (2, 0) MEADOW CLEARED; (0, -1) MEADOW FARMLAND; (-1, 1) MEADOW with a ruined farm on NATURAL ground;
## (0, 1) BEACH; town 0 at (1, 1). Ready.
func _d4_windseed_map() -> GameState:
	var s := _tiny({Vector2i(0, 0): FOREST, Vector2i(1, 0): MEADOW, Vector2i(-1, 0): FOREST, Vector2i(1, -1): HILLS,
		Vector2i(3, 0): MEADOW, Vector2i(4, 0): MEADOW, Vector2i(2, 0): MEADOW, Vector2i(0, -1): MEADOW, Vector2i(-1, 1): MEADOW,
		Vector2i(0, 1): BEACH, Vector2i(1, 1): MEADOW})
	s.roots[Vector2i(0, 0)] = true
	Rules.new_town(s, Vector2i(1, 1))
	s.map.surface[Vector2i(2, 0)] = MapData.Surface.CLEARED
	s.map.surface[Vector2i(0, -1)] = MapData.Surface.FARMLAND
	_put(s, Vector2i(-1, 1), MapData.Kind.FARM, MapData.State.RUINED)
	s.map.surface[Vector2i(-1, 1)] = MapData.Surface.NATURAL
	_g3_ready(s)
	return s


func _d4_windseed_legal() -> void:
	if not _d4_power("windseed"):
		return
	var s := _d4_windseed_map()
	for c in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(1, -1), Vector2i(3, 0)]:
		var why := Rules.legal(s, _pw("windseed", c))
		check(why == "", "D4: Windseed legal on wild %s %s, %d from the root (got '%s')" % [Island.NAMES[s.map.terrain[c]], c, Hex.distance(Vector2i.ZERO, c), why])
	var why := Rules.legal(s, _pw("windseed", Vector2i(4, 0)))
	check("out of range" in why and "within 3" in why, "D4: Windseed on wild meadow 4 from the root refused out of range, within 3 (got '%s')" % why)
	var bad := {Vector2i(2, 0): "cleared land", Vector2i(0, -1): "farmed land", Vector2i(-1, 1): "an improved hex (a ruin on NATURAL ground)",
		Vector2i(0, 1): "BEACH", Vector2i(1, 1): "a town's village"}
	for c in bad:
		why = Rules.legal(s, _pw("windseed", c))
		check(why == D4_WINDSEED_NO, "D4: Windseed on %s %s refused '%s' (got '%s')" % [bad[c], c, D4_WINDSEED_NO, why])
	why = Rules.legal(s, _pw("windseed", Vector2i(0, 0)))
	check(why == "already rooted", "D4: Windseed on a root refused 'already rooted' (got '%s')" % why)


# Windseed: a root on the target, 3 away too
func _d4_windseed_effect() -> void:
	if not _d4_power("windseed"):
		return
	var s := _d4_windseed_map()
	Rules.apply(s, _pw("windseed", Vector2i(1, 0)))
	check(s.roots.has(Vector2i(1, 0)) and s.roots.has(Vector2i(0, 0)) and s.roots.size() == 2, "D4: Windseed adds a root on (1, 0) (roots %s)" % [s.roots.keys()])
	check(s.map.surface[Vector2i(1, 0)] == MapData.Surface.NATURAL and not s.map.improvements.has(Vector2i(1, 0)), "D4: Windseed leaves the ground alone")
	check(s.events.has("windseed on (1, 0)"), "D4: Windseed logs 'windseed on (1, 0)' (events %s)" % [s.events])
	check(s.energy == 8 and s.used == ["windseed"], "D4: Windseed pays 2 and is marked used (energy %d, used %s)" % [s.energy, s.used])
	check(s.towns[0].resolve == Rules.MAX_RESOLVE and not s.towns[0].hit, "D4: Windseed hits no town")
	var why := Rules.legal(s, _pw("windseed", Vector2i(1, 0)))
	check(why == "already rooted", "D4: a second Windseed on the new root refused 'already rooted' (got '%s')" % why)
	var far := _d4_windseed_map()
	Rules.apply(far, _pw("windseed", Vector2i(3, 0)))
	check(far.roots.has(Vector2i(3, 0)), "D4: Windseed roots (3, 0), 3 from the root")


# Windseed on a pending landing's hex: legal; the landing stays pending, then lands on the nearest legal hex
func _d4_windseed_landing() -> void:
	if not _d4_power("windseed"):
		return
	var s := _tiny({Vector2i(0, 0): FOREST, Vector2i(1, 0): MEADOW, Vector2i(2, 0): MEADOW, Vector2i(3, 0): MEADOW, Vector2i(4, 0): MEADOW})
	s.roots[Vector2i(0, 0)] = true
	s.landings.append({"hex": Vector2i(2, 0)})
	_g3_ready(s)
	var why := Rules.legal(s, _pw("windseed", Vector2i(2, 0)))
	check(why == "", "D4: Windseed legal on a pending landing's hex (got '%s')" % why)
	if why != "":
		return
	Rules.apply(s, _pw("windseed", Vector2i(2, 0)))
	check(s.landings == [{"hex": Vector2i(2, 0)}], "D4: Windseed leaves the landing pending (landings %s)" % [s.landings])
	check(not Rules.legal_landing(s, Vector2i(2, 0)), "D4: the rooted landing hex is no longer a legal landing")
	Rules.resolve_settlers(s)
	check(s.towns.size() == 1, "D4: windseed landing fixture: the landing lands (towns %s)" % [s.towns])
	if s.towns.size() != 1:
		return
	check(s.towns[0].home == Vector2i(1, 0), "D4: the landing is redirected to the nearest legal hex (1, 0) (ties: lowest (q, r)) (got %s)" % [s.towns[0].home])
	check(s.roots.has(Vector2i(2, 0)), "D4: the Windseed root on the landing hex stays")


# reach and cost: each new power refuses one hex past its own reach; a reuse costs REUSE_COST more
func _d4_reach_cost() -> void:
	for id in D4_NEW:
		if not _d4_power(id):
			continue
		var s := _dr_reach_map()
		var reach: int = D4_POWERS[id].reach
		var why := Rules.legal(s, _pw(id, Vector2i(reach + 1, 0)))
		check("out of range" in why and ("within %d" % reach) in why, "D4: %s one hex past its reach %d refused out of range (got '%s')" % [id, reach, why])
		check(not "out of range" in Rules.legal(s, _pw(id, Vector2i(reach, 0))), "D4: %s at its reach %d isn't out of range" % [id, reach])
		check(Rules.cost(s, id) == D4_POWERS[id].cost, "D4: %s costs %d (got %d)" % [id, D4_POWERS[id].cost, Rules.cost(s, id)])
		s.used.append(id)
		check(Rules.cost(s, id) == D4_POWERS[id].cost + Rules.REUSE_COST, "D4: %s used once this turn costs %d (got %d)" % [id, D4_POWERS[id].cost + Rules.REUSE_COST, Rules.cost(s, id)])
		s.energy = D4_POWERS[id].cost
		why = Rules.legal(s, _pw(id, Vector2i(1, 0)))
		check(why == "not enough energy", "D4: %s reused with only its base cost in energy refused 'not enough energy' (got '%s')" % [id, why])
	if _d4_power("windseed"):
		var w := _dr_reach_map()
		check(Rules.legal(w, _pw("windseed", Vector2i(3, 0))) == "", "D4: Windseed legal on wild meadow 3 from the root (got '%s')" % Rules.legal(w, _pw("windseed", Vector2i(3, 0))))


# saves: a game with each new power Awakened (when offered) and played round-trips mid-turn and after End turn
func _d4_saves() -> void:
	if not _has_spirits():
		return
	var S := _sv_script()
	for id in D4_NEW:
		if not _d4_power(id):
			continue
		var g: Game = null
		for spirit in ["cairn", "tide", "moss"]:  # Cairn first: its Tremor brings a town down to Dread's reach
			for sd in 40:
				var x := Game.new()
				x.start(sd, spirit)
				for turn in Rules.LAST_TURN:
					if x.state.phase == GameState.Phase.OVER:
						break
					var grow := _awaken(id) if not id in x.state.powers and id in _offer(x.state) else _gather()
					if not x.act(grow):
						break
					if id in x.state.powers:
						var ts := Rules.targets(x.state, {"type": "power", "id": id})
						if not ts.is_empty() and x.act(_pw(id, ts[0])):
							g = x
							break
					if "tremor" in x.state.powers:
						var tt := Rules.targets(x.state, {"type": "power", "id": "tremor"})
						if not tt.is_empty():
							x.act(_pw("tremor", tt[0]))
					x.end_turn()
				if g != null:
					break
			if g != null:
				break
		check(g != null, "D4: save fixture: a game (Cairn, Tide, Moss; seeds 0-39) where %s is Awakened and played" % id)
		if g == null:
			continue
		var h: Variant = _sv_load(S.call("decode", S.call("encode", g.call("to_save"))))
		check(h != null and h.state.digest() == g.state.digest(), "D4: a %s save with %s played this turn loads with the same digest" % [g.state.spirit, id])
		check(g.end_turn(), "D4: save fixture: End turn (%s)" % id)
		h = _sv_load(S.call("decode", S.call("encode", g.call("to_save"))))
		check(h != null and h.state.digest() == g.state.digest(), "D4: a save after End turn with %s in the record loads with the same digest" % id)
		if h != null:
			check(h.call("to_save").get("record").any(func(a): return a.get("id") == id), "D4: the loaded game's record has the %s play" % id)


# --- D5: Quake, Squall, Wellspring (research/plans/draft-d5.md, design §5.5) ---

const D5_NEW := ["quake", "squall", "wellspring"]
const D5_QUAKE_NO := "quake targets land"
const D5_SQUALL_NO := "squall targets a landing"
const D5_SQUALL_NOWHERE := "nowhere to blow it"
const D5_WELL_NO := "wellspring draws from a rooted hex by a river"
const D5_ONCE := "once a turn"
const D5_OFF_MAP := Vector2i(1 << 20, 0)  # the HUD's probe target (hud.gd)
var _d5_missing := {}  # name -> reported missing


func _test_d5() -> void:
	check(_rc("QUAKE_RANGE") == 2, "D5: QUAKE_RANGE 2 (got %s)" % [_rc("QUAKE_RANGE")])
	check(_rc("QUAKE_DAMAGE") == 1, "D5: QUAKE_DAMAGE 1 (got %s)" % [_rc("QUAKE_DAMAGE")])
	check(_rc("WELLSPRING_ENERGY") == 3, "D5: WELLSPRING_ENERGY 3 (got %s)" % [_rc("WELLSPRING_ENERGY")])
	check(Rules.POWERS.size() == 14, "D5: POWERS has 14 ids (got %d)" % Rules.POWERS.size())
	for id in SPIRIT_IDS:
		var pool: Array = Rules.POWERS.keys().filter(func(p): return not p in SPIRIT_STARTS[id])
		check(pool.size() == 12, "D5: %s's draft pool is 12 powers (got %d)" % [id, pool.size()])
	_d5_quake_legal()
	_d5_quake_effect()
	_d5_quake_none()
	_d5_quake_aftershock()
	_d5_squall_legal()
	_d5_squall_effect()
	_d5_squall_ties()
	_d5_squall_spacing()
	_d5_squall_farthest()
	_d5_squall_resolve()
	_d5_wellspring_legal()
	_d5_wellspring_effect()
	_d5_wellspring_once()
	_d5_reach_cost()
	_d5_energy_invariant()
	_d5_saves()


## Rules.POWERS has id (one FAIL per missing id), so legal / cost never index a power that isn't there.
func _d5_power(id: String) -> bool:
	if Rules.POWERS.has(id):
		return true
	if not _d5_missing.has(id):
		_d5_missing[id] = true
		check(false, "D5: Rules.POWERS has %s (the rest of its tests need it)" % id)
	return false


## Rules.squall_to(s, c), reached by name so this file compiles without it ("missing" and one FAIL if it isn't there).
func _d5_squall_to(s: GameState, c: Vector2i) -> Variant:
	var R: Script = Rules
	if not R.has_method("squall_to"):
		if not _d5_missing.has("squall_to"):
			_d5_missing["squall_to"] = true
			check(false, "D5: Rules.squall_to(s, c) exists")
		return "missing"
	return R.call("squall_to", s, c)


## Quake: _sp2_shock_map's row (meadows (-4, 0)..(10, 0), the only root (3, -1)); the target is (3, 0). Town 0 at (5, 0)
## (2 from the target), town 1 at (2, 0) (1 away), town 2 at (6, 0) (3 away), town 3 at (1, 0) (2 away, has left). Ready.
func _d5_quake_map(spirit := "moss") -> GameState:
	var s := _sp2_shock_map(spirit, [Vector2i(5, 0), Vector2i(2, 0), Vector2i(6, 0), Vector2i(1, 0)], [5, 5, 5, 5])
	Rules.leave(s, s.towns[3])
	return s


# Quake: any land hex in reach (bare land, a village, a root); an ocean hex is refused; out of reach
func _d5_quake_legal() -> void:
	if not _d5_power("quake"):
		return
	var s := _d5_quake_map()
	var lands := {Vector2i(3, 0): "bare meadow", Vector2i(2, 0): "a town's village", Vector2i(3, -1): "the root"}
	for c in lands:
		var why := Rules.legal(s, _pw("quake", c))
		check(why == "", "D5: Quake legal on %s %s (got '%s')" % [lands[c], c, why])
	check(s.map.terrain.get(Vector2i(3, -2)) == Island.T.OCEAN, "D5: quake fixture: (3, -2), 1 from the root, is OCEAN")
	var why := Rules.legal(s, _pw("quake", Vector2i(3, -2)))
	check(why == D5_QUAKE_NO, "D5: Quake on an ocean hex in reach refused '%s' (got '%s')" % [D5_QUAKE_NO, why])
	why = Rules.legal(s, _pw("quake", Vector2i(5, 0)))
	check("out of range" in why and "within 2" in why, "D5: Quake on land 3 from the root refused out of range, within 2 (got '%s')" % why)


# Quake: each live town whose home is within QUAKE_RANGE loses QUAKE_DAMAGE, in id order; 3 away and a town gone untouched
func _d5_quake_effect() -> void:
	if not _d5_power("quake"):
		return
	var s := _d5_quake_map()
	var n0 := s.events.size()
	Rules.apply(s, _pw("quake", Vector2i(3, 0)))
	var ev: Array = s.events.slice(n0)
	check(s.towns[0].resolve == 4 and s.towns[0].hit, "D5: Quake: town 0, 2 from the target, loses 1 resolve (%s)" % [s.towns[0]])
	check(s.towns[1].resolve == 4 and s.towns[1].hit, "D5: Quake: town 1, 1 from the target, loses 1 resolve (%s)" % [s.towns[1]])
	check(s.towns[2].resolve == 5 and not s.towns[2].hit, "D5: Quake: town 2, 3 from the target, is untouched (%s)" % [s.towns[2]])
	check(not s.towns[3].alive and not ev.any(func(e): return "town 3" in e), "D5: Quake: town 3, gone, is untouched (events %s)" % [ev])
	var i0 := ev.find("town 0 resolve 4")
	var i1 := ev.find("town 1 resolve 4")
	check(i0 != -1 and i1 != -1 and i0 < i1, "D5: Quake hits the towns in id order: town 0 then town 1 (events %s)" % [ev])
	check(s.events.has("quake on (3, 0)"), "D5: Quake logs 'quake on (3, 0)' (events %s)" % [ev])
	check(s.energy == 8 and s.used == ["quake"], "D5: Quake pays 2 and is marked used (energy %d, used %s)" % [s.energy, s.used])


# Quake with no town in range: legal; changes nothing but energy and used (and the log)
func _d5_quake_none() -> void:
	if not _d5_power("quake"):
		return
	var s := _sp2_shock_map("moss", [Vector2i(10, 0)], [5])
	var why := Rules.legal(s, _pw("quake", Vector2i(3, 0)))
	check(why == "", "D5: Quake legal with no town in range (got '%s')" % why)
	if why != "":
		return
	var before := _snap(s)
	Rules.apply(s, _pw("quake", Vector2i(3, 0)))
	var after := _snap(s)
	for i in [6, 8, 15]:  # energy, used, events
		before[i] = null
		after[i] = null
	check(after == before, "D5: a Quake with no town in range changes nothing but energy and used")
	check(s.energy == 8 and s.used == ["quake"], "D5: ...and still pays 2 and is marked used (energy %d, used %s)" % [s.energy, s.used])
	check(not s.events.any(func(e): return "resolve" in e), "D5: ...and logs no resolve change (events %s)" % [s.events])


# Quake as Cairn: a town it breaks sets off Aftershock (town 1, 3 from the target and from the leaver); as Moss it doesn't
func _d5_quake_aftershock() -> void:
	if not _d5_power("quake"):
		return
	for spirit in ["cairn", "moss"]:
		var s := _sp2_shock_map(spirit, [Vector2i(3, 0), Vector2i(6, 0)], [1, 5])
		Rules.apply(s, _pw("quake", Vector2i(3, 0)))
		check(not s.towns[0].alive, "D5: Quake (%s): town 0 at 1 resolve leaves (%s)" % [spirit, s.towns[0]])
		if spirit == "cairn":
			check(_count(s.events, "aftershock hits town 1") == 1, "D5: a Cairn Quake that breaks a town sets off 'aftershock hits town 1' (events %s)" % [s.events])
			check(s.towns[1].resolve == 3, "D5: the Aftershock costs town 1 2 resolve (%s)" % [s.towns[1]])
		else:
			check(not s.events.any(func(e): return "aftershock" in e), "D5: a Moss Quake sets off no aftershock (events %s)" % [s.events])
			check(s.towns[1].resolve == 5 and not s.towns[1].hit, "D5: under Moss town 1, 3 from the target, is untouched (%s)" % [s.towns[1]])


## A row of meadows (lo, 0)..(hi, 0) (each one coastal), (0, 0) FOREST the only root, plus `extra` rows; a landing on each of
## `landings`. Ready.
func _d5_row(lo: int, hi: int, landings: Array, extra := {}) -> GameState:
	var rows := extra.duplicate()
	for q in range(lo, hi + 1):
		rows[Vector2i(q, 0)] = MEADOW
	rows[Vector2i.ZERO] = FOREST
	var s := _tiny(rows)
	s.roots[Vector2i.ZERO] = true
	for c in landings:
		s.landings.append({"hex": c})
	_g3_ready(s)
	return s


# Squall: a pending landing's hex; anything else (bare land, the sea, a root) refused; out of reach past 4
func _d5_squall_legal() -> void:
	if not _d5_power("squall"):
		return
	var s := _d5_row(0, 8, [Vector2i(2, 0)])
	var why := Rules.legal(s, _pw("squall", Vector2i(2, 0)))
	check(why == "", "D5: Squall legal on a pending landing (got '%s')" % why)
	var bad := {Vector2i(3, 0): "bare meadow", Vector2i(1, -1): "the sea", Vector2i(0, 0): "the root"}
	for c in bad:
		why = Rules.legal(s, _pw("squall", c))
		check(why == D5_SQUALL_NO, "D5: Squall on %s %s refused '%s' (got '%s')" % [bad[c], c, D5_SQUALL_NO, why])
	var far := _d5_row(0, 8, [Vector2i(5, 0)])
	why = Rules.legal(far, _pw("squall", Vector2i(5, 0)))
	check("out of range" in why and "within 4" in why, "D5: Squall on a landing 5 from the root refused out of range, within 4 (got '%s')" % why)


# Squall: squall_to is the legal landing hex farthest from the roots (not forest past it); the landing moves there and lands there
func _d5_squall_effect() -> void:
	var s := _d5_row(0, 8, [Vector2i(2, 0)], {Vector2i(9, 0): FOREST})  # (9, 0): farther, but no landing hex
	var to: Variant = _d5_squall_to(s, Vector2i(2, 0))
	if to is String:
		return
	check(to == Vector2i(8, 0), "D5: squall_to on (2, 0) is (8, 0), the legal landing hex farthest from the root (got %s)" % [to])
	if not _d5_power("squall"):
		return
	Rules.apply(s, _pw("squall", Vector2i(2, 0)))
	check(s.landings == [{"hex": Vector2i(8, 0)}], "D5: Squall moves the landing to (8, 0) (landings %s)" % [s.landings])
	check(s.energy == 8 and s.used == ["squall"], "D5: Squall pays 2 and is marked used (energy %d, used %s)" % [s.energy, s.used])
	Rules.resolve_settlers(s)
	check(s.towns.size() == 1 and s.towns[0].home == Vector2i(8, 0), "D5: the blown landing lands at (8, 0) (towns %s)" % [s.towns])


# Squall ties: the lowest Vector2i (by q, then by r)
func _d5_squall_ties() -> void:
	var s := _d5_row(-3, 3, [Vector2i(1, 0)])
	var to: Variant = _d5_squall_to(s, Vector2i(1, 0))
	if to is String:
		return
	check(to == Vector2i(-3, 0), "D5: squall_to with (-3, 0) and (3, 0) both 3 from the root is (-3, 0), the lowest (got %s)" % [to])
	var col := _tiny({Vector2i(0, 0): FOREST, Vector2i(1, 0): MEADOW, Vector2i(2, 0): MEADOW, Vector2i(3, 0): MEADOW,
		Vector2i(3, -1): MEADOW, Vector2i(3, -2): MEADOW, Vector2i(3, -3): MEADOW})
	col.roots[Vector2i.ZERO] = true
	col.landings.append({"hex": Vector2i(1, 0)})
	_g3_ready(col)
	to = _d5_squall_to(col, Vector2i(1, 0))
	check(to == Vector2i(3, -3), "D5: squall_to with (3, 0), (3, -1), (3, -2), (3, -3) all 3 from the root is (3, -3), the lowest r (got %s)" % [to])


# Squall spacing: with another landing pending, the destination is at least LANDING_SPACING from it (and never its hex)
func _d5_squall_spacing() -> void:
	var s := _d5_row(0, 8, [Vector2i(2, 0), Vector2i(7, 0)])
	var to: Variant = _d5_squall_to(s, Vector2i(2, 0))
	if to is String:
		return
	check(to == Vector2i(4, 0), "D5: squall_to on (2, 0) with a landing pending at (7, 0) is (4, 0), the farthest 3 or more from it (got %s)" % [to])
	if not _d5_power("squall"):
		return
	Rules.apply(s, _pw("squall", Vector2i(2, 0)))
	var hexes: Array = s.landings.map(func(l): return l.hex)
	hexes.sort()
	check(hexes == [Vector2i(4, 0), Vector2i(7, 0)], "D5: Squall moves the landing to (4, 0); the other stays at (7, 0) (landings %s)" % [s.landings])


# Squall refused "nowhere to blow it": no other landing hex; the best no farther (equal or nearer) than the landing's own
func _d5_squall_farthest() -> void:
	var none := _tiny({Vector2i(0, 0): FOREST, Vector2i(1, 0): MEADOW, Vector2i(2, 0): FOREST})
	none.roots[Vector2i.ZERO] = true
	none.landings.append({"hex": Vector2i(1, 0)})
	_g3_ready(none)
	var to: Variant = _d5_squall_to(none, Vector2i(1, 0))
	if not to is String:
		check(to == null, "D5: squall_to with no other landing hex is null (got %s)" % [to])
	if not _d5_power("squall"):
		return
	var why := Rules.legal(none, _pw("squall", Vector2i(1, 0)))
	check(why == D5_SQUALL_NOWHERE, "D5: Squall with no other landing hex refused '%s' (got '%s')" % [D5_SQUALL_NOWHERE, why])
	var end := _d5_row(0, 4, [Vector2i(4, 0)])
	why = Rules.legal(end, _pw("squall", Vector2i(4, 0)))
	check(why == D5_SQUALL_NOWHERE, "D5: Squall on the landing hex already farthest from the roots refused '%s' (got '%s')" % [D5_SQUALL_NOWHERE, why])
	var tie := _d5_row(-3, 3, [Vector2i(3, 0)])
	why = Rules.legal(tie, _pw("squall", Vector2i(3, 0)))
	check(why == D5_SQUALL_NOWHERE, "D5: Squall on (3, 0) when the best, (-3, 0), is just as far refused '%s' (got '%s')" % [D5_SQUALL_NOWHERE, why])


# Squall on a shaken landing (Undertow): the resolve key travels with it, and the town lands shaken
func _d5_squall_resolve() -> void:
	if not _d5_power("squall"):
		return
	var s := _d5_row(0, 8, [])
	s.landings.append({"hex": Vector2i(2, 0), "resolve": 3})
	var why := Rules.legal(s, _pw("squall", Vector2i(2, 0)))
	check(why == "", "D5: Squall legal on a shaken landing (got '%s')" % why)
	if why != "":
		return
	Rules.apply(s, _pw("squall", Vector2i(2, 0)))
	check(s.landings == [{"hex": Vector2i(8, 0), "resolve": 3}], "D5: Squall keeps the landing's resolve 3 (landings %s)" % [s.landings])
	Rules.resolve_settlers(s)
	check(s.towns.size() == 1 and s.towns[0].home == Vector2i(8, 0) and s.towns[0].resolve == 3,
		"D5: the blown shaken landing lands at (8, 0) with 3 resolve (towns %s)" % [s.towns])


## Wellspring: (0, 0) FOREST and (1, 0) MEADOW rooted, (2, 0) MEADOW not; rivers on (0, 0)'s edge with (0, -1) (the sea) and on
## (2, 0)'s edge with (2, -1); none on (1, 0); town 0 at (7, 0) (meadows (6, 0)..(8, 0)), so the game goes on. Ready.
func _d5_well_map() -> GameState:
	var rows := {Vector2i(0, 0): FOREST, Vector2i(1, 0): MEADOW, Vector2i(2, 0): MEADOW}
	for q in [6, 7, 8]:
		rows[Vector2i(q, 0)] = MEADOW
	var s := _tiny(rows)
	s.roots[Vector2i(0, 0)] = true
	s.roots[Vector2i(1, 0)] = true
	for pair in [[Vector2i(0, 0), Vector2i(0, -1)], [Vector2i(2, 0), Vector2i(2, -1)]]:
		s.map.rivers.edges[Hex.edge_between(pair[0], pair[1])] = 0
	Rules.new_town(s, Vector2i(7, 0))
	_g3_ready(s)
	return s


func _d5_wellspring_legal() -> void:
	var s := _d5_well_map()
	check(s.map.rivers.touches(Vector2i(0, 0)) and s.map.rivers.touches(Vector2i(2, 0)) and not s.map.rivers.touches(Vector2i(1, 0)),
		"D5: wellspring fixture: rivers touch (0, 0) and (2, 0), not (1, 0)")
	if not _d5_power("wellspring"):
		return
	var why := Rules.legal(s, _pw("wellspring", Vector2i(0, 0)))
	check(why == "", "D5: Wellspring legal on a rooted hex a river touches (got '%s')" % why)
	var bad := {Vector2i(1, 0): "a rooted hex no river touches", Vector2i(2, 0): "an unrooted hex by a river", Vector2i(0, -1): "the sea by a river"}
	for c in bad:
		why = Rules.legal(s, _pw("wellspring", c))
		check(why == D5_WELL_NO, "D5: Wellspring on %s %s refused '%s' (got '%s')" % [bad[c], c, D5_WELL_NO, why])


# Wellspring: +WELLSPRING_ENERGY net of its cost (10 -> 12); nothing else on the map
func _d5_wellspring_effect() -> void:
	if not _d5_power("wellspring"):
		return
	var s := _d5_well_map()
	var roots := s.roots.duplicate()
	Rules.apply(s, _pw("wellspring", Vector2i(0, 0)))
	check(s.energy == 12, "D5: Wellspring gives 3 energy for its cost of 1: 10 -> 12 (got %d)" % s.energy)
	check(s.used == ["wellspring"], "D5: Wellspring is marked used (used %s)" % [s.used])
	check(s.roots == roots and s.towns[0].resolve == Rules.MAX_RESOLVE and not s.towns[0].hit, "D5: Wellspring changes no root or town")


# Wellspring once a turn: a second use is refused "once a turn", even with the HUD's off-map probe target; it works again next turn
func _d5_wellspring_once() -> void:
	if not _d5_power("wellspring"):
		return
	var g: Game = _g3_game(_d5_well_map())
	check(g.act(_pw("wellspring", Vector2i(0, 0))), "D5: wellspring fixture: Wellspring plays in a Game (%s)" % g.refusal)
	var why := Rules.legal(g.state, _pw("wellspring", Vector2i(0, 0)))
	check(why == D5_ONCE, "D5: a second Wellspring this turn refused '%s' (got '%s')" % [D5_ONCE, why])
	why = Rules.legal(g.state, _pw("wellspring", D5_OFF_MAP))
	check(why == D5_ONCE, "D5: a second Wellspring with the off-map probe target refused '%s', before NEED_TARGET (got '%s')" % [D5_ONCE, why])
	why = Rules.legal(g.state, {"type": "power", "id": "wellspring"})
	check(why == D5_ONCE, "D5: a second Wellspring with no target refused '%s' (got '%s')" % [D5_ONCE, why])
	check(not g.act(_pw("wellspring", Vector2i(0, 0))) and g.refusal == D5_ONCE, "D5: the Game refuses the second Wellspring '%s' (got '%s')" % [D5_ONCE, g.refusal])
	check(g.end_turn(), "D5: wellspring fixture: End turn")
	check(g.state.phase == GameState.Phase.GROWTH and g.act(_gather()), "D5: wellspring fixture: next turn, Gather (%s)" % g.refusal)
	var e: int = g.state.energy
	check(g.act(_pw("wellspring", Vector2i(0, 0))), "D5: Wellspring plays again the next turn (%s)" % g.refusal)
	check(g.state.energy == e + 2, "D5: ...for +2 net again (%d -> %d)" % [e, g.state.energy])


# reach and cost: each new power refuses one hex past its own reach; a reuse costs REUSE_COST more (Wellspring: refused once a turn);
# Tide's River reach carries Quake to a river hex 4 away
func _d5_reach_cost() -> void:
	for id in D5_NEW:
		if not _d5_power(id):
			continue
		var s := _dr_reach_map()
		var reach: int = D4_POWERS[id].reach
		var why := Rules.legal(s, _pw(id, Vector2i(reach + 1, 0)))
		check("out of range" in why and ("within %d" % reach) in why, "D5: %s one hex past its reach %d refused out of range (got '%s')" % [id, reach, why])
		check(not "out of range" in Rules.legal(s, _pw(id, Vector2i(reach, 0))), "D5: %s at its reach %d isn't out of range" % [id, reach])
		check(Rules.cost(s, id) == D4_POWERS[id].cost, "D5: %s costs %d (got %d)" % [id, D4_POWERS[id].cost, Rules.cost(s, id)])
		s.used.append(id)
		if id == "wellspring":
			why = Rules.legal(s, _pw(id, Vector2i(0, 0)))
			check(why == D5_ONCE, "D5: wellspring used once this turn refused '%s' (got '%s')" % [D5_ONCE, why])
			continue
		check(Rules.cost(s, id) == D4_POWERS[id].cost + Rules.REUSE_COST, "D5: %s used once this turn costs %d (got %d)" % [id, D4_POWERS[id].cost + Rules.REUSE_COST, Rules.cost(s, id)])
		s.energy = D4_POWERS[id].cost
		why = Rules.legal(s, _pw(id, Vector2i(1, 0)))
		check(why == "not enough energy", "D5: %s reused with only its base cost in energy refused 'not enough energy' (got '%s')" % [id, why])
	if _d5_power("quake"):
		var t := _sp2_river_map("tide")
		var why := Rules.legal(t, _pw("quake", Vector2i(4, 0)))
		check(why == "", "D5: Tide's River reach: Quake on a river hex 4 from the root is legal (got '%s')" % why)
		why = Rules.legal(t, _pw("quake", Vector2i(5, 0)))
		check("within 4" in why, "D5: Tide's River reach: Quake on a river hex 5 away refused 'within 4' (got '%s')" % why)
		why = Rules.legal(_sp2_river_map("moss"), _pw("quake", Vector2i(2, 1)))
		check("within 2" in why, "D5: Moss: Quake on a river hex 3 away refused 'within 2' (got '%s')" % why)


# invariant (design §5.5): no power that gives energy nets energy on a second use in a turn (refused, or it costs more than it gives)
func _d5_energy_invariant() -> void:
	var states: Array = []
	if Rules.POWERS.has("wellspring"):
		states.append(_d5_well_map())
	for sd in 6:
		var g := Game.new()
		g.call("start_playtest", sd)
		if g.act(_gather()):
			states.append(g.state)
	var gains := {}
	for id in Rules.POWERS:
		for s0 in states:
			if not id in s0.powers:
				continue
			var ts := Rules.targets(s0, {"type": "power", "id": id})
			if ts.is_empty():
				continue
			var s1: GameState = s0.clone()
			var paid := Rules.cost(s1, id)
			var e0: int = s1.energy
			Rules.apply(s1, _pw(id, ts[0]))
			var gain: int = s1.energy - e0 + paid
			gains[id] = gain
			if gain > 0:
				for c in Rules.targets(s1, {"type": "power", "id": id}):
					var s2: GameState = s1.clone()
					Rules.apply(s2, _pw(id, c))
					check(s2.energy < s1.energy, "D5 invariant: %s gives %d energy, but a second use this turn on %s nets %+d" % [id, gain, c, s2.energy - s1.energy])
			break
	if Rules.POWERS.has("wellspring"):
		check(gains.get("wellspring") == 3, "D5 invariant fixture: Wellspring gives 3 energy (got %s)" % [gains.get("wellspring")])


# saves: a game with each new power Awakened (when offered) and played round-trips mid-turn and after End turn
# (Wellspring wants a rooted hex by a river: once it's owned, Spread onto river land when there's none)
func _d5_saves() -> void:
	if not _has_spirits():
		return
	var S := _sv_script()
	for id in D5_NEW:
		if not _d5_power(id):
			continue
		var g: Game = null
		for spirit in ["tide", "cairn", "moss"]:
			for sd in 40:
				var x := Game.new()
				x.start(sd, spirit)
				for turn in Rules.LAST_TURN:
					if x.state.phase == GameState.Phase.OVER:
						break
					var grow := _awaken(id) if not id in x.state.powers and id in _offer(x.state) else _gather()
					if id == "wellspring" and id in x.state.powers and not x.state.roots.keys().any(func(r): return x.state.map.rivers.touches(r)):
						var by_river := Rules.targets(x.state, {"type": "growth", "option": "spread"}).filter(func(c): return x.state.map.rivers.touches(c))
						if not by_river.is_empty():
							grow = _spread(by_river[0])
					if not x.act(grow):
						break
					if id in x.state.powers:
						var ts := Rules.targets(x.state, {"type": "power", "id": id})
						if not ts.is_empty() and x.act(_pw(id, ts[0])):
							g = x
							break
					x.end_turn()
				if g != null:
					break
			if g != null:
				break
		check(g != null, "D5: save fixture: a game (Tide, Cairn, Moss; seeds 0-39) where %s is Awakened and played" % id)
		if g == null:
			continue
		var h: Variant = _sv_load(S.call("decode", S.call("encode", g.call("to_save"))))
		check(h != null and h.state.digest() == g.state.digest(), "D5: a %s save with %s played this turn loads with the same digest" % [g.state.spirit, id])
		check(g.end_turn(), "D5: save fixture: End turn (%s)" % id)
		h = _sv_load(S.call("decode", S.call("encode", g.call("to_save"))))
		check(h != null and h.state.digest() == g.state.digest(), "D5: a save after End turn with %s in the record loads with the same digest" % id)
		if h != null:
			check(h.call("to_save").get("record").any(func(a): return a.get("id") == id), "D5: the loaded game's record has the %s play" % id)


# Seed 17 saves captured before expanding the offer pool. The final pick is
# mid-turn so replay, resaving, undo and a second choice all use the same pool.
func _test_draft_replay() -> void:
	var fixtures := {
		"moss": [290242183, "tremor", "rockslide", ["mist", "flood", "undertow"]],
		"tide": [396538634, "thicket", "rockslide", ["overgrow", "mist", "tremor"]],
		"cairn": [3673146922, "thicket", "overgrow", ["mist", "flood", "undertow"]],
	}
	for spirit in fixtures:
		var f: Array = fixtures[spirit]
		var record := [_awaken(f[1]), {"type": "end"}, _awaken(f[2]), {"type": "end"}, _awaken(f[3][0])]
		var data := {"version": 2, "seed": 17, "spirit": spirit, "turn": 3, "digest": f[0], "record": record}
		var g := Game.from_save(Game.decode(Game.encode(data)))
		check(g != null, "v2 draft: replay recorded %s picks" % spirit)
		if g == null:
			continue
		var h := Game.from_save(Game.decode(Game.encode(g.to_save())))
		check(h != null and h.undo() and Rules.offer(h.state) == f[3], "v2 draft: undo restores %s offers" % spirit)
		if h != null:
			check(not h.act(_awaken("quake")) and h.refusal == "not on offer", "v2 draft: reject new picks")
			check(h.act(_awaken(f[3][1])) and h.end_turn(), "v2 draft: choose another power")
			var resumed := Game.from_save(Game.decode(Game.encode(h.to_save())))
			check(resumed != null and Rules.offer(resumed.state) == Rules.offer(h.state) and Rules.offer(h.state).size() == 2,
				"v2 draft: same two remaining offers after reload")
	var current := Game.new()
	current.start(17)
	check(Rules.offer(current.state) == ["squall", "tremor", "regrow"], "D5: seeded expanded offer")
	check(current.act(_awaken("squall")), "D5: can choose a new power")
	var d := Game.decode(Game.encode(current.to_save()))
	check(d.get("draft_pool") == Game.DRAFT_POOL and Game.from_save(d) != null, "D5: marked save reloads")
	d.draft_pool = "unknown"
	check(Game.from_save(d) == null, "D5: unknown pool refused")
	d.erase("draft_pool")
	check(Game.from_save(d) == null, "v2 draft: a valid digest cannot authorize a pick outside the old offer")


func _test_draft_relics() -> void:
	var config := {"balance": 2, "level": 0, "forecast": false, "faction": "Homesteaders",
		"relics": ["Wind Seed", "Eclipse"]}
	var seedling := _d4_windseed_map()
	seedling.setup = config.duplicate(true)
	check(Rules.spread_reach(seedling) == 3 and Rules.legal(seedling, _pw("windseed", Vector2i(4, 0))) != "",
		"Wind Seed increases Spread reach without increasing Windseed range")
	Rules.apply(seedling, _pw("windseed", Vector2i(3, 0)))
	check(seedling.stats.get("cast_windseed") == 1 and not seedling.stats.has("spread"), "Windseed is a cast")

	var quake := _d5_quake_map()
	quake.setup = config.duplicate(true)
	Rules.apply(quake, _pw("quake", Vector2i(3, 0)))
	check(quake.towns[0].resolve == 3 and quake.towns[1].resolve == 3, "Eclipse doubles each direct Quake hit")
	var town := _d4_dread_map("moss")
	town.setup = config.duplicate(true)
	town.towns[0].citadel = true
	check(Rules.legal(town, _pw("dread", Vector2i(3, 0))) != "", "Dread respects the Iron Capital shield")

	var scars := _d4_regrow_map()
	config.relics = ["Fungal Network", "Rainstone"]
	scars.setup = config.duplicate(true)
	scars.stats.restored = 2
	Rules.apply(scars, _pw("regrow", Vector2i(1, 0)))
	check(scars.stats.restored == 5 and scars.roots.has(Vector2i(1, 0)) and scars.energy == 9,
		"Regrow restores the target first, counts all three scars and triggers Rainstone once")

	var spring := _d5_well_map()
	config.relics = ["Endless Current", "Echo Shell"]
	spring.setup = config
	spring.energy = 0
	var g := _g3_game(spring)
	var play := _pw("wellspring", HOME)
	check(g.act(play) and g.state.energy == 3 and g.state.stats.get("energy") == 3, "discounted Wellspring grants tracked energy")
	check(not g.act(play) and g.refusal == "once a turn", "Echo Shell cannot repeat a once-per-turn power")
	check(g.undo() and g.state.energy == 0 and g.act(play), "undo restores both discount and Wellspring use")
