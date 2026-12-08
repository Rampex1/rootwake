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
