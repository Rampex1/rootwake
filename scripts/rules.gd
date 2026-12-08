extends RefCounted
## The rules: static functions over a GameState. Pure: no nodes, no RNG state (every roll is
## derived from (seed, turn, purpose, id), so player actions and undo never shift settler rolls).
## Design: research/design/rules-engine.md §5.3.

const Hex = preload("res://scripts/hex.gd")
const Island = preload("res://scripts/island.gd")
const MapData = preload("res://scripts/map_data.gd")
const GameState = preload("res://scripts/game_state.gd")
const T = Island.T

const RADIUS := 9  # same island size as main.gd
const LAST_TURN := 12
const START_ENERGY := 2
const START_POWERS: Array[String] = ["tremor", "overgrow"]
const DRAFT: Array[String] = ["mist", "flood"]
const WAVES := [[1, 1], [3, 1], [5, 1], [8, 1]]  # [turn, towns]; each lands at the end of its turn
const LANDING_SPACING := 3  # hexes between a landing and any town or same-wave landing
const MAX_RESOLVE := 6
const SOIL := [T.FOREST, T.MEADOW, T.HILLS]  # the terrain settlers work; roots live only here
const FARM := "farm"  # intent kinds
const CLEAR := "clear"
const IDLE := "idle"
const OVERWORK_TURNS := 3  # a farm worked this many turns scars its hex
const FARMS_WANTED := 2  # a town farms before it clears while it has fewer farms than this


static func new_game(seed: int) -> GameState:
	for w in WAVES:
		assert(w[0] < LAST_TURN, "wave on turn %d can't land before the game ends" % w[0])
	var s := GameState.new()
	s.seed = seed
	s.map = MapData.generate(seed, RADIUS, false)
	s.energy = START_ENERGY
	s.powers = START_POWERS.duplicate()
	s.draft = DRAFT.duplicate()
	for c in _start_roots(s.map):
		s.roots[c] = true
	roll_landings(s)
	return s


## A fresh RNG for one roll.
static func rng(seed: int, turn: int, purpose: String, id: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash([seed, turn, purpose, id])
	return r


static func is_soil(m: MapData, c: Vector2i) -> bool:
	return m.terrain.get(c, T.OCEAN) in SOIL


## Next to the sea (off the map counts as sea).
static func is_coastal(m: MapData, c: Vector2i) -> bool:
	return Hex.neighbors(c).any(func(n): return m.terrain.get(n, T.OCEAN) == T.OCEAN)


## Where settlers may land: an untouched coastal meadow with no root.
static func legal_landing(s: GameState, c: Vector2i) -> bool:
	return s.map.terrain.get(c, T.OCEAN) == T.MEADOW and is_coastal(s.map, c) \
		and s.map.surface[c] == MapData.Surface.NATURAL and not s.map.improvements.has(c) \
		and not s.roots.has(c)


## Rolls the landings of the wave due this turn (if any) into s.landings. Once per turn: does
## nothing while landings are pending (the settlers phase clears them when they land).
static func roll_landings(s: GameState) -> void:
	if not s.landings.is_empty() or s.next_wave >= WAVES.size() or WAVES[s.next_wave][0] != s.turn:
		return
	var legal: Array = s.map.terrain.keys().filter(func(c): return legal_landing(s, c))
	legal.sort()
	for slot in WAVES[s.next_wave][1]:
		var taken: Array = s.landings.map(func(l): return l.hex)
		for t in s.towns:
			if t.alive:
				taken.append(t.home)
		var free := legal.filter(func(c): return not c in taken)
		var spaced := free.filter(func(c): return taken.all(func(o): return Hex.distance(c, o) >= LANDING_SPACING))
		var pool: Array = spaced if not spaced.is_empty() else free
		if pool.is_empty():
			continue  # no room: this landing is skipped
		var r := rng(s.seed, s.turn, "landing", s.next_wave * 10 + slot)
		s.landings.append({"hex": pool[r.randi_range(0, pool.size() - 1)]})


## The soil hex farthest from the sea (ties: lowest (q, r)) and its lowest-(q, r) soil neighbor.
static func _start_roots(m: MapData) -> Array[Vector2i]:
	var dist := {}
	var queue: Array[Vector2i] = []
	for c in m.terrain:
		if m.terrain[c] == T.OCEAN:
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
	var soil: Array = m.terrain.keys().filter(func(c): return is_soil(m, c))
	soil.sort()
	if soil.is_empty():
		return []
	var best: Vector2i = soil[0]
	for c in soil:
		if dist.get(c, -1) > dist.get(best, -1):
			best = c
	var out: Array[Vector2i] = [best]
	var nb := Hex.neighbors(best).filter(func(n): return is_soil(m, n))
	nb.sort()
	if not nb.is_empty():
		out.append(nb[0])
	return out


# --- Settlers (design §5.3) ---

## A new town on hex: a COMPLETE village; resolve full; no intent until the next roll.
static func new_town(s: GameState, hex: Vector2i) -> Dictionary:
	var t := {"id": s.towns.size(), "home": hex, "resolve": MAX_RESOLVE, "hit": false, "alive": true,
		"intent": {"kind": IDLE, "target": null}}
	s.towns.append(t)
	s.map.set_improvement(hex, MapData.Improvement.new(MapData.Kind.VILLAGE, MapData.State.COMPLETE, layout_turn(s, hex)))
	return t


## The 60° layout rotation of an improvement the rules place: fixed per hex, no RNG draw.
static func layout_turn(s: GameState, c: Vector2i) -> int:
	return posmod(hash([s.seed, c.x, c.y]), 6)


## The town's home and the hexes it owns (live farms and lumber camps).
static func town_land(s: GameState, t: Dictionary) -> Array:
	var out := [t.home]
	for c in s.owner:
		if s.owner[c] == t.id:
			out.append(c)
	return out


## Legal targets of an intent kind for town t, sorted by (q, r).
static func candidates(s: GameState, t: Dictionary, kind: String) -> Array:
	var m := s.map
	var out := []
	var pending: Array = s.landings.map(func(l): return l.hex)
	if kind == FARM:
		for c in s.owner:
			if s.owner[c] == t.id and _imp_is(m, c, MapData.Kind.LUMBER_CAMP):
				out.append(c)
	var want: Array = [T.MEADOW, T.HILLS] if kind == FARM else [T.FOREST]
	for a in town_land(s, t):
		for c in Hex.neighbors(a):
			if c in out or m.terrain.get(c, T.OCEAN) not in want or m.surface[c] != MapData.Surface.NATURAL \
					or m.improvements.has(c) or (kind == FARM and c in pending):
				continue
			out.append(c)
	out.sort()
	return out


## Town t's next action: Farm while it has fewer than FARMS_WANTED farms, else Clear, else Farm,
## else Idle; a rooted target if there is one; ties by a derived roll.
static func pick_intent(s: GameState, t: Dictionary) -> Dictionary:
	var farms := 0
	for c in s.owner:
		if s.owner[c] == t.id and _imp_is(s.map, c, MapData.Kind.FARM):
			farms += 1
	var farm := candidates(s, t, FARM)
	var clear := candidates(s, t, CLEAR)
	var kind := IDLE
	var list := []
	if farms < FARMS_WANTED and not farm.is_empty():
		kind = FARM
		list = farm
	elif not clear.is_empty():
		kind = CLEAR
		list = clear
	elif not farm.is_empty():
		kind = FARM
		list = farm
	if list.is_empty():
		return {"kind": IDLE, "target": null}
	var rooted := list.filter(func(c): return s.roots.has(c))
	if not rooted.is_empty():
		list = rooted
	return {"kind": kind, "target": list[rng(s.seed, s.turn, "intent", t.id).randi_range(0, list.size() - 1)]}


## Hex c becomes SCARRED: its improvement, owner, work count and root are gone.
static func scar(s: GameState, c: Vector2i) -> void:
	s.map.clear_improvement(c, MapData.Surface.SCARRED)
	s.owner.erase(c)
	s.worked.erase(c)
	s.roots.erase(c)


## The whole settlers phase (End turn). The preview runs this same function on a clone.
static func resolve_settlers(s: GameState) -> void:
	var m := s.map
	s.events.clear()
	# 1. towns act
	for t in s.towns:
		if not t.alive:
			continue
		var kind: String = t.intent.kind
		var c: Variant = t.intent.target
		if kind == IDLE:
			continue
		if not c in candidates(s, t, kind):
			s.events.append("town %d: %s %s fizzles" % [t.id, kind, c])
			continue
		if kind == CLEAR:
			m.set_improvement(c, MapData.Improvement.new(MapData.Kind.LUMBER_CAMP, MapData.State.COMPLETE, layout_turn(s, c)))
			s.events.append("town %d clears %s" % [t.id, c])
		else:
			m.set_improvement(c, MapData.Improvement.new(MapData.Kind.FARM, MapData.State.COMPLETE, layout_turn(s, c)))
			s.worked[c] = 0
			s.events.append("town %d farms %s" % [t.id, c])
		s.owner[c] = t.id
		if s.roots.erase(c):
			s.events.append("root torn at %s" % c)
	# 2. overwork
	var farms: Array = s.worked.keys()
	farms.sort()
	for c in farms:
		s.worked[c] += 1
		if s.worked[c] >= OVERWORK_TURNS:
			scar(s, c)
			s.events.append("overworked field scars at %s" % c)
	# 3. spread: one hex per scar present now; never across a river
	var scars: Array = m.surface.keys().filter(func(c): return m.surface[c] == MapData.Surface.SCARRED)
	scars.sort()
	for c in scars:
		var nb := Hex.neighbors(c).filter(func(n): return m.surface.get(n, -1) in [MapData.Surface.CLEARED, MapData.Surface.FARMLAND] \
			and not m.rivers.between(c, n))
		if nb.is_empty():
			continue
		nb.sort()
		scar(s, nb[0])
		s.events.append("scar spreads to %s" % nb[0])
	# 4. recovery
	for t in s.towns:
		if t.alive and not t.hit and t.resolve < MAX_RESOLVE:
			t.resolve += 1
			s.events.append("town %d recovers: resolve %d" % [t.id, t.resolve])
		t.hit = false
	# 5. landings
	for l in s.landings:
		var hex: Variant = l.hex if legal_landing(s, l.hex) else _nearest_landing(s, l.hex)
		if hex == null:
			s.events.append("landing at %s skipped: nowhere to land" % l.hex)
			continue
		var nt := new_town(s, hex)
		s.events.append("town %d lands at %s" % [nt.id, hex])
	if s.next_wave < WAVES.size() and WAVES[s.next_wave][0] == s.turn:
		s.next_wave += 1
	s.landings.clear()
	# 6. end check: G3
	# 7. next turn
	s.turn += 1
	s.used.clear()
	s.phase = GameState.Phase.GROWTH
	roll_landings(s)
	for l in s.landings:
		s.events.append("settlers will land at %s" % l.hex)
	for t in s.towns:
		if t.alive:
			t.intent = pick_intent(s, t)
			s.events.append("town %d next: %s %s" % [t.id, t.intent.kind, "" if t.intent.target == null else str(t.intent.target)])
	assert_roots(s)


## Every root is on soil that is NATURAL and unimproved, so settlers can always reach it.
static func assert_roots(s: GameState) -> void:
	for c in s.roots:
		assert(is_soil(s.map, c) and s.map.surface[c] == MapData.Surface.NATURAL and not s.map.improvements.has(c),
			"root at %s is not on untouched soil" % c)


## The legal landing hex nearest to `from` (ties: lowest (q, r)), or null.
static func _nearest_landing(s: GameState, from: Vector2i) -> Variant:
	var best: Variant = null
	var keys: Array = s.map.terrain.keys()
	keys.sort()
	for c in keys:
		if legal_landing(s, c) and (best == null or Hex.distance(c, from) < Hex.distance(best, from)):
			best = c
	return best


static func _imp_is(m: MapData, c: Vector2i, kind: int) -> bool:
	var i: Variant = m.improvements.get(c)
	return i != null and i.kind == kind and i.state == MapData.State.COMPLETE
