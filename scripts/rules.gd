extends RefCounted
## The rules: static functions over a GameState. Pure: no nodes, no RNG state (every roll is
## derived from (seed, turn, purpose, id), so player actions and undo never shift settler rolls).
## Design: research/design/rules-engine.md §5.3.

const Expedition = preload("res://scripts/expedition.gd")
const A = preload("res://scripts/awakening.gd")
const Hex = preload("res://scripts/hex.gd")
const Island = preload("res://scripts/island.gd")
const MapData = preload("res://scripts/map_data.gd")
const GameState = preload("res://scripts/game_state.gd")
const T = Island.T

const RADIUS := 9  # same island size as main.gd
const LAST_TURN := 12
const SETTLER_STEPS := 7  # see settle()
const START_ENERGY := 2
const SPIRITS := {"moss": {"start": ["overgrow", "thicket"]}, "tide": {"start": ["flood", "undertow"]},
	"cairn": {"start": ["tremor", "rockslide"]}}  # each spirit's starting powers; traits: see candidates, legal, damage
const RIVER_REACH := 4  # Tide: a power reaches a hex a river touches this far from a root
const AFTERSHOCK_RANGE := 3  # Cairn: a town leaving shakes every town within this many hexes...
const AFTERSHOCK_DAMAGE := 2  # ...for this much resolve
const OFFER := 3  # Awaken offers this many powers you don't own
const WAVES := [[1, 1], [3, 1], [5, 1], [8, 1]]  # [turn, towns]; each lands at the end of its turn
const LANDING_SPACING := 3  # hexes between a landing and any town or same-wave landing
const MAX_RESOLVE := 5
const SOIL := [T.FOREST, T.MEADOW, T.HILLS]  # the terrain settlers work; roots live only here
const FARM := "farm"  # intent kinds
const CLEAR := "clear"
const IDLE := "idle"
const OVERWORK_TURNS := 3  # a farm worked this many turns scars its hex
const FARMS_WANTED := 2  # a town farms before it clears while it has fewer farms than this
const GATHER_ENERGY := 3
const AWAKEN_ENERGY := 1
const RANGE := 2  # a power's target is within this many hexes of a root
const SPREAD_REACH := 2  # a new root is within this many hexes of a root
const REUSE_COST := 1  # each extra use of a power in a turn costs this much more
const SCAR_LOSE_PER := 5  # lose when SCAR_LOSE_PER * scars >= land (5 = 20%)
const POWERS := {"tremor": {"cost": 1, "reach": RANGE}, "overgrow": {"cost": 2, "reach": RANGE},
	"mist": {"cost": 1, "reach": RANGE}, "flood": {"cost": 3, "reach": RANGE}, "thicket": {"cost": 1, "reach": RANGE},
	"undertow": {"cost": 1, "reach": 4}, "rockslide": {"cost": 2, "reach": RANGE}, "wisp": {"cost": 1, "reach": RANGE},
	"dread": {"cost": 2, "reach": RANGE}, "regrow": {"cost": 2, "reach": RANGE}, "windseed": {"cost": 2, "reach": 3},
	"quake": {"cost": 2, "reach": RANGE}, "squall": {"cost": 2, "reach": 4},
	"wellspring": {"cost": 1, "reach": RANGE, "once": true}}  # every power; reach: hexes from a root; once: once a turn
const TREMOR_DAMAGE := 2
const FLOOD_DAMAGE := 2
const OVERGROW_DAMAGE := 1
const ROCKSLIDE_DAMAGE := 1
const THICKET_TURNS := 1  # a Thicket played on turn T holds while turn <= T + this (two settlers' turns)
const SHAKEN_RESOLVE := 3  # an Undertow-shaken landing's town arrives with this resolve
const DREAD_AT := 3  # Dread drives off a town at this resolve or less
const QUAKE_RANGE := 2  # Quake shakes every town whose home is this close to the target
const QUAKE_DAMAGE := 1
const WELLSPRING_ENERGY := 3
const NEED_TARGET := "target a hex on the map"  # legal's first refusal that depends on the target (hud.gd relies on it)
const NEED_PICK := "choose a power to awaken"  # Awaken without a pick (hud.gd relies on it)


static func new_game(seed: int, spirit := "moss", setup := {}) -> GameState:
	for w in WAVES:
		assert(w[0] < LAST_TURN, "wave on turn %d can't land before the game ends" % w[0])
	var s := GameState.new()
	s.seed = seed
	s.map = MapData.generate(seed, RADIUS, false)
	assert(A.valid(setup, spirit))
	# JSON converts StringName keys created by property assignment to strings.
	# Normalize before the first digest so saving cannot reorder mixed keys.
	for key in setup:
		s.setup[str(key)] = setup[key].duplicate(true) if setup[key] is Array or setup[key] is Dictionary else setup[key]
	s.energy = START_ENERGY + 2 * int(A.has(s, "Amber")) - int(A.level(s) >= 4)
	assert(SPIRITS.has(spirit) or A.EXTRA.has(spirit), "unknown spirit %s" % spirit)
	s.spirit = spirit
	var kit: Dictionary = A.EXTRA[spirit] if A.EXTRA.has(spirit) else SPIRITS[spirit]
	s.powers.assign(A.LOADOUTS[spirit] if setup.get("loadout", false) else kit.start)
	if Expedition.active(s):
		assert(Expedition.valid(setup.voyage, POWERS))
		if not setup.voyage.powers.is_empty():
			s.powers.assign(setup.voyage.powers)
		if not setup.voyage.paths.is_empty():
			s.stats.evolved = setup.voyage.paths.duplicate(true)
	for c in _start_roots(s.map):
		s.roots[c] = true
	if Expedition.active(s):
		_prepare_expedition(s)
	roll_landings(s)
	return s


static func _prepare_expedition(s: GameState) -> void:
	var event := Expedition.blessing(s)
	var scars := 3 * int(Expedition.biome(s) == "Corrupted Island") + 2 * int(event == "consume")
	s.energy += 4 * int(event == "consume") + 2 * int(event == "shelter")
	if scars == 0 and event != "preserve":
		return
	var soil := s.map.terrain.keys().filter(func(c): return is_soil(s.map, c) and not s.roots.has(c) and not is_coastal(s.map, c))
	soil.sort()
	if event == "preserve" and not soil.is_empty():
		s.roots[soil.pop_at(posmod(s.seed, soil.size()))] = true
	for i in mini(scars, mini(soil.size(), scar_limit(scar_land(s).y) - 1)):
		scar(s, soil.pop_at(posmod(hash([s.seed, "scar", i]), soil.size())))


## A fresh RNG for one roll.
static func rng(seed: int, turn: int, purpose: String, id: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash([seed, turn, purpose, id])
	return r


# Unmarked v2 recordings shuffled exactly this pool. Adding candidates changes
# Fisher-Yates draws even when none of the recorded picks is a new power.
const LEGACY_POWERS := ["tremor", "overgrow", "mist", "flood", "thicket", "undertow", "rockslide"]


## The powers Awaken offers now: up to OFFER of those not owned, fixed by (seed, turn, powers owned),
## so undo and reloading show the same ones.
static func offer(s: GameState) -> Array[String]:
	var pool: Array[String] = []
	for id in POWERS:
		if s.legacy_draft and id not in LEGACY_POWERS:
			continue
		if not id in s.powers:
			pool.append(id)
	pool.sort()
	var r := rng(s.seed, s.turn, "awaken", s.powers.size())
	for i in range(pool.size() - 1, 0, -1):  # Fisher-Yates; never Array.shuffle (global RNG)
		var j := r.randi_range(0, i)
		var t := pool[i]
		pool[i] = pool[j]
		pool[j] = t
	if s.setup.get("focus", false) and s.powers.size() == 2:
		var wanted: String = A.FOCUS[s.spirit]
		if wanted in pool:
			pool.erase(wanted)
			pool.push_front(wanted)
	return pool.slice(0, OFFER)


static func is_soil(m: MapData, c: Vector2i) -> bool:
	return m.terrain.get(c, T.OCEAN) in SOIL


## Next to the sea (off the map counts as sea).
static func is_coastal(m: MapData, c: Vector2i) -> bool:
	return Hex.neighbors(c).any(func(n): return m.terrain.get(n, T.OCEAN) == T.OCEAN)


## Where settlers may land: an untouched coastal meadow with no root.
static func legal_landing(s: GameState, c: Vector2i) -> bool:
	return s.map.terrain.get(c, T.OCEAN) == T.MEADOW and is_coastal(s.map, c) \
		and s.map.surface[c] == MapData.Surface.NATURAL and not s.map.improvements.has(c) \
		and not s.roots.has(c) and not s.thickets.has(c)


## Rolls the landings of the wave due this turn (if any) into s.landings. Once per turn: does
## nothing while landings are pending (the settlers phase clears them when they land).
static func roll_landings(s: GameState) -> void:
	var schedule := A.waves(s, WAVES)
	if not s.landings.is_empty() or s.next_wave >= schedule.size() or schedule[s.next_wave][0] != s.turn:
		return
	var legal: Array = s.map.terrain.keys().filter(func(c): return legal_landing(s, c))
	legal.sort()
	for slot in schedule[s.next_wave][1]:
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

## The pending landing at hex c, or null.
static func _landing_at(s: GameState, c: Vector2i) -> Variant:
	for l in s.landings:
		if l.hex == c:
			return l
	return null


## A new town on hex: a COMPLETE village; resolve full unless given (a shaken landing); no intent until the next roll.
static func new_town(s: GameState, hex: Vector2i, resolve := MAX_RESOLVE) -> Dictionary:
	var t := {"id": s.towns.size(), "home": hex, "resolve": resolve, "hit": false, "alive": true,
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
					or m.improvements.has(c) or (kind == FARM and c in pending) \
					or (kind == CLEAR and A.passive(s) == "moss" and s.roots.has(c)) \
					or (kind == CLEAR and A.has(s, "Living Bark") and Hex.neighbors(c).any(func(n): return s.roots.has(n))) \
					or s.thickets.has(c):  # Moss: Deep roots; a Thicket's brambles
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
	if A.faction(s, "Prospectors"):
		var hills := farm.filter(func(c): return s.map.terrain[c] == T.HILLS)
		if not hills.is_empty():
			farm = hills
	if A.level(s) >= 7:
		var reserved := []
		for other in s.towns:
			if other.id < t.id and other.alive:
				reserved.append(other.intent.target)
		farm = farm.filter(func(c): return c not in reserved)
		clear = clear.filter(func(c): return c not in reserved)
	if A.faction(s, "Timber Company") and not clear.is_empty():
		kind = CLEAR
		list = clear
	elif farms < FARMS_WANTED and not farm.is_empty():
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
	s.events.clear()
	for step in range(1, SETTLER_STEPS + 1):
		settle(s, step)
		if step == 6 and s.phase == GameState.Phase.OVER:
			return


## One step of the settlers phase (1 towns act, 2 overwork, 3 scars spread, 4 recovery, 5 landings,
## 6 end check, 7 next turn). Appends to s.events; Game plays the phase back one step at a time.
static func settle(s: GameState, step: int) -> void:
	match step:
		1: _towns_act(s)
		2: _overwork(s)
		3: _spread_scars(s)
		4: _recover(s)
		5: _land(s)
		6:
			end_check(s, true)
			if s.phase == GameState.Phase.OVER:
				assert_roots(s)
		7: _next_turn(s)


static func _towns_act(s: GameState) -> void:
	var m := s.map
	for t in s.towns:
		if not t.alive:
			continue
		var kind: String = t.intent.kind
		var c: Variant = t.intent.target
		if kind == IDLE:
			continue
		if not c in candidates(s, t, kind):
			if A.revised(s) and s.thickets.has(c):
				damage(s, t, 2)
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


static func _overwork(s: GameState) -> void:
	var farms: Array = s.worked.keys()
	farms.sort()
	for c in farms:
		s.worked[c] += 1
		var early: bool = A.level(s) >= 2 or A.active(s, "Drought") or (A.faction(s, "Prospectors") and s.map.terrain[c] == T.HILLS)
		if s.worked[c] >= OVERWORK_TURNS - int(early):
			scar(s, c)
			s.events.append("overworked field scars at %s" % c)


## One hex per scar present now (two from Awakening 6); never across a river.
static func _spread_scars(s: GameState) -> void:
	var m := s.map
	# Most turns have no scars. Avoid invoking a script callback on every tile.
	if m.surface.find_key(MapData.Surface.SCARRED) == null:
		return
	var scars := []
	for cell in m.surface:
		if m.surface[cell] == MapData.Surface.SCARRED:
			scars.append(cell)
	scars.sort()
	for c in scars:
		var nb := Hex.neighbors(c).filter(func(n): return m.surface.get(n, -1) in [MapData.Surface.CLEARED, MapData.Surface.FARMLAND] \
			and not m.rivers.between(c, n))
		if nb.is_empty():
			continue
		nb.sort()
		var count := 2 if A.level(s) >= 6 else 1
		if Expedition.biome(s) == "Desert":
			count = 3
		for target in nb.slice(0, count):
			scar(s, target)
			s.events.append("scar spreads to %s" % target)


static func _recover(s: GameState) -> void:
	var biome := Expedition.biome(s)
	var frozen := biome == "Frozen Archipelago" and s.turn % 2 == 0
	if biome == "Volcanic Island" and s.turn % 4 == 0:
		s.events.append("Eruption shakes the island")
		for t in s.towns:
			damage(s, t, 1)
	for t in s.towns:
		if not frozen and t.alive and not t.hit and t.resolve < t.get("cap", MAX_RESOLVE):
			t.resolve = mini(t.get("cap", MAX_RESOLVE), t.resolve + (2 if t.get("capital", false) else 1))
			s.events.append("town %d recovers: resolve %d" % [t.id, t.resolve])
		t.hit = false


static func _land(s: GameState) -> void:
	var schedule := A.waves(s, WAVES)
	for l in s.landings:
		var hex: Variant = l.hex if legal_landing(s, l.hex) else _nearest_landing(s, l.hex)
		if hex == null:
			s.events.append("landing at %s skipped: nowhere to land" % l.hex)
			continue
		var citadel := Expedition.final_island(s) and s.towns.is_empty()
		var capital := citadel or (not Expedition.final_island(s) and A.level(s) == 10 and s.next_wave == schedule.size() - 1)
		var cap := MAX_RESOLVE + int(A.level(s) >= 1) + 2 * int(capital or (A.faction(s, "Crown") and s.towns.is_empty()))
		var nt := new_town(s, hex, l.get("resolve", cap))  # Undertow: arrives shaken
		if A.revised(s) and l.has("resolve") and (A.level(s) >= 5 or A.faction(s, "Iron Guild")):
			nt.struck = true  # Undertow strips arrival armor.
		if cap != MAX_RESOLVE:
			nt.cap = cap
		if capital:
			nt.capital = true
		if nt.id == 0 and Expedition.blessing(s) == "scatter":
			nt.resolve = maxi(1, nt.resolve - 2)
		if citadel:
			nt.citadel = true
			s.events.append("The Iron Capital is protected until all waves land and its supporters leave.")
		s.events.append("town %d lands at %s" % [nt.id, hex])
	if s.next_wave < schedule.size() and schedule[s.next_wave][0] == s.turn:
		s.next_wave += 1
	s.landings.clear()


static func _next_turn(s: GameState) -> void:
	s.turn += 1
	if Expedition.biome(s) == "Tropical Jungle":
		var scars := s.map.surface.keys().filter(func(c): return s.map.surface[c] == MapData.Surface.SCARRED)
		scars.sort()
		if not scars.is_empty():
			s.map.clear_improvement(scars.front(), MapData.Surface.NATURAL)
			s.events.append("Jungle restores %s" % scars.front())
	for c in s.thickets.keys():  # brambles past their last turn wither
		if s.thickets[c] < s.turn:
			s.thickets.erase(c)
	s.used.clear()
	s.phase = GameState.Phase.GROWTH
	A.energy(s, income(s))
	roll_landings(s)
	for l in s.landings:
		s.events.append("settlers will land at %s" % l.hex)
	for t in s.towns:
		if t.alive:
			if t.get("fog_until", 0) >= s.turn:
				t.intent = {"kind": IDLE, "target": null}
			else:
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


# --- Spirit (design §5.3 Turn order, Resolve, End check, Test powers) ---

## Why `action` can't be taken now, or "" if it can.
static func legal(s: GameState, a: Dictionary) -> String:
	var m := s.map
	if s.phase == GameState.Phase.OVER:
		return "the game is over"
	var c: Variant = a.get("target")
	if a.get("type") == "evolve":
		if not a.get("id") is String or not a.id in A.eligible(s):
			return "no evolution available for this power"
		return "" if a.get("pick") is String and A.PATHS[a.id].has(a.pick) else "unknown evolution"
	if a.get("type") == "growth":
		if s.phase != GameState.Phase.GROWTH:
			return "growth is already chosen this turn"
		match a.get("option"):
			"gather":
				return ""
			"awaken":
				var o := offer(s)
				if o.is_empty():
					return "no powers left to awaken"
				if a.get("pick") == null:
					return NEED_PICK
				return "" if a.pick is String and a.pick in o else "not on offer"
			"spread":
				if not c is Vector2i or not is_soil(m, c) or m.surface[c] != MapData.Surface.NATURAL or m.improvements.has(c):
					return "roots grow only in untouched forest, meadow or hills"
				if s.roots.has(c):
					return "already rooted"
				if not s.roots.keys().any(func(r): return Hex.distance(r, c) <= spread_reach(s)):
					return "roots spread at most %d hexes from a root" % spread_reach(s)
				return ""
		return "unknown growth option"
	if a.get("type") != "power":
		return "unknown action"
	if s.phase != GameState.Phase.POWERS:
		return "choose growth first"
	var id := str(a.get("id", ""))
	if not id in s.powers:
		return "%s is not awakened" % id
	if POWERS.get(id, {}).get("once", false) and id in s.used:
		return "once a turn"
	if cost(s, id) > s.energy:
		return "not enough energy"
	if not c is Vector2i or not m.terrain.has(c):
		return NEED_TARGET
	var reach: int = POWERS.get(id, {}).get("reach", RANGE)
	if A.passive(s) == "tide" and m.rivers.touches(c):  # Tide: River reach
		reach = maxi(reach, RIVER_REACH)
	if A.passive(s) == "Shoreline" and is_coastal(m, c):
		reach = maxi(reach, RIVER_REACH)
	if A.passive(s) == "Ridgeline" and m.terrain[c] == T.HILLS:
		reach += 2
	if Expedition.biome(s) == "Mangrove Coast" and is_coastal(m, c):
		reach += 1
	if Expedition.biome(s) == "Ancient Highlands" and id in A.ELEMENTS.stone:
		reach += 1
	reach = A.reach(s, id, reach)
	if A.faction(s, "Pilgrims") and _town_at(s, c) != null:
		reach = maxi(1, reach - 1)
	if not s.roots.keys().any(func(r): return Hex.distance(r, c) <= reach):
		return "out of range: target a hex within %d of a root" % reach
	match id:
		"tremor":
			return "" if _town_at(s, c) != null else "tremor targets a town"
		"mist":
			var t: Variant = _town_at(s, c)
			return "" if t != null and t.intent.kind != IDLE else "mist targets a town about to act"
		"overgrow":
			return "" if m.surface[c] in [MapData.Surface.CLEARED, MapData.Surface.FARMLAND, MapData.Surface.SCARRED] \
				else "overgrow targets cleared, farmed or scarred land"
		"flood":
			return "" if m.rivers.touches(c) else "flood targets a hex by a river"
		"thicket":
			if s.thickets.has(c):
				return "already a thicket"
			if s.landings.any(func(l): return l.hex == c):
				return "settlers are landing there"
			return "" if is_soil(m, c) and m.surface[c] == MapData.Surface.NATURAL and not m.improvements.has(c) \
				else "thicket targets wild land"
		"undertow":
			var l: Variant = _landing_at(s, c)
			if l == null:
				return "undertow targets a landing"
			return "already shaken" if l.has("resolve") else ""
		"rockslide":
			return "" if m.terrain.get(c) == T.HILLS else "rockslide targets hills"
		"wisp":
			return "" if wisp_town(s, c) != null else "wisp leads a town's settlers to other land they could work"
		"dread":
			var t: Variant = _town_at(s, c)
			if t == null:
				return "dread targets a town"
			if t.get("citadel", false) and Expedition.shielded(s, t, A.waves(s, WAVES).size()):
				return "the Iron Capital is shielded"
			return "" if t.resolve <= DREAD_AT else "only a town at %d resolve or less flees" % DREAD_AT
		"regrow":
			return "" if m.surface[c] == MapData.Surface.SCARRED else "regrow targets scarred land"
		"windseed":
			if not is_soil(m, c) or m.surface[c] != MapData.Surface.NATURAL or m.improvements.has(c):
				return "windseed targets untouched forest, meadow or hills"
			return "already rooted" if s.roots.has(c) else ""
		"quake":
			return "" if m.terrain[c] != T.OCEAN else "quake targets land"
		"squall":
			if _landing_at(s, c) == null:
				return "squall targets a landing"
			return "" if squall_to(s, c) != null else "nowhere to blow it"
		"wellspring":
			return "" if s.roots.has(c) and m.rivers.touches(c) else "wellspring draws from a rooted hex by a river"
	return "unknown power"


## Squall: where the landing at c is blown: the legal landing hex farthest from its closest root
## (not c, not another landing's, and spaced from the other landings if there are any; ties: lowest),
## or null if none is farther from the roots than c.
static func squall_to(s: GameState, c: Vector2i) -> Variant:
	var others: Array = s.landings.map(func(l): return l.hex).filter(func(h): return h != c)
	var keys: Array = s.map.terrain.keys()
	keys.sort()
	var best: Variant = null
	var far := _root_distance(s, c)
	for h in keys:
		if h != c and not h in others and legal_landing(s, h) \
				and others.all(func(o): return Hex.distance(h, o) >= LANDING_SPACING) and _root_distance(s, h) > far:
			best = h
			far = _root_distance(s, h)
	return best


static func _root_distance(s: GameState, c: Vector2i) -> int:
	var d := 1 << 20
	for r in s.roots:
		d = mini(d, Hex.distance(r, c))
	return d


## Wisp: the lowest-id live, non-idle town that could work hex c instead of its current target, or null.
static func wisp_town(s: GameState, c: Vector2i) -> Variant:
	for t in s.towns:
		if t.alive and t.intent.kind != IDLE and t.intent.target != c and c in candidates(s, t, t.intent.kind):
			return t
	return null


## Every hex `a` (an action without a target) could legally target now, sorted.
static func targets(s: GameState, a: Dictionary) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var t := a.duplicate()
	for c in s.map.terrain:  # ponytail: scans the whole map; per-root discs if it shows up in a profile
		t.target = c
		if legal(s, t) == "":
			out.append(c)
	out.sort()
	return out


## Lowest axial coordinate wins ties. Card preview and play agree on fuel.
static func fuel(s: GameState) -> Variant:
	if A.passive(s) != "ember":
		return null
	var sites := []
	for root in s.roots:
		for h in Hex.neighbors(root):
			if s.map.terrain.get(h) == T.FOREST and s.map.surface[h] == MapData.Surface.NATURAL and not s.roots.has(h) and not s.thickets.has(h):
				sites.append(h)
	sites.sort()
	return null if sites.is_empty() else sites[0]


static func gather_gain(s: GameState) -> int:
	return GATHER_ENERGY + int(A.has(s, "Sunstone")) - int(A.has(s, "Eclipse")) + 2 * int(fuel(s) != null)


static func _redirect(s: GameState, landing: Dictionary) -> void:
	var best: Vector2i = landing.hex
	var pending := s.landings.map(func(item): return item.hex)
	var distance := func(h): return s.roots.keys().map(func(root): return Hex.distance(root, h)).min()
	var shortest: int = distance.call(best)
	var sites := s.map.terrain.keys()
	sites.sort()
	for h in sites:
		if h in pending or not legal_landing(s, h):
			continue
		var n: int = distance.call(h)
		if n < shortest:
			best = h
			shortest = n
	if best != landing.hex:
		s.events.append("Crosswind redirects settlers to %s" % best)
		landing.hex = best


## Takes a legal action.
static func apply(s: GameState, a: Dictionary) -> void:
	var why := legal(s, a)
	assert(why == "", why)
	var m := s.map
	var c: Variant = a.get("target")
	if a.type == "evolve":
		if not s.stats.has("evolved"):
			s.stats.evolved = {}
		s.stats.evolved[a.id] = a.pick
		s.events.append("%s evolves into %s" % [a.id.capitalize(), a.pick])
		return
	if a.type == "growth":
		match a.option:
			"gather":
				var tree: Variant = fuel(s)
				A.energy(s, gather_gain(s))
				if tree != null:
					scar(s, tree)
					s.events.append("Kindling scars %s" % tree)
			"awaken":
				s.powers.append(a.pick)
				A.energy(s, AWAKEN_ENERGY + int(A.has(s, "Lantern")))
			"spread":
				s.roots[c] = true
				A.bonus(s, "spread")
				if A.passive(s) == "mycelia" and Hex.neighbors(c).filter(func(h): return s.roots.has(h)).size() >= 2:
					A.energy(s, 2)
				if A.has(s, "Morning Dew"):
					A.energy(s, 1)
		s.events.append("growth: %s%s" % [a.option, "" if c == null else " %s" % c])
		if a.option != "spread" or not A.has(s, "Sleeping Seed") or s.stats.spread % 3 != 0:
			s.phase = GameState.Phase.POWERS
		if A.passive(s) == "ember" and a.option == "gather":
			end_check(s, false)
		assert_roots(s)
		return
	var before := int(s.stats.get("departures", 0))
	A.bonus(s, "casts")
	A.bonus(s, "cast_" + a.id)
	s.energy -= cost(s, a.id)
	s.used.append(a.id)
	s.events.append("%s on %s" % [a.id, c])
	var path := A.evolution(s, a.id)
	match a.id:
		"tremor":
			damage(s, _town_at(s, c), direct_damage(s, a.id, TREMOR_DAMAGE))
			var splash := int(A.has(s, "Fractured Heart")) + int(path == "Seismic Wave")
			if splash > 0:
				for nearby in s.towns:
					if nearby.alive and nearby.home != c and Hex.distance(c, nearby.home) <= 3:
						damage(s, nearby, splash)
		"mist":
			var t: Dictionary = _town_at(s, c)
			if A.revised(s):
				damage(s, t, direct_damage(s, a.id, 1))
			var extra := int(A.has(s, "Eternal Mist")) + 2 * int(path == "Moonveil")
			if extra > 0:
				t.fog_until = s.turn + extra
			if path == "Rolling Fog":
				for town in s.towns:
					if town.alive and town.id != t.id and Hex.distance(c, town.home) <= 3:
						town.intent = {"kind": IDLE, "target": null}
						town.hit = true
			if A.has(s, "Soft Rain") and s.used.count("mist") == 1:
				A.energy(s, 1)
			t.intent = {"kind": IDLE, "target": null}
			t.hit = true
		"overgrow":
			var was_scarred: bool = m.surface[c] == MapData.Surface.SCARRED
			if s.owner.has(c):
				damage(s, s.towns[s.owner[c]], direct_damage(s, a.id, OVERGROW_DAMAGE))
			s.owner.erase(c)
			s.worked.erase(c)
			m.clear_improvement(c, MapData.Surface.NATURAL)
			restored(s, c, was_scarred)
			if path == "Rebirth" and is_soil(m, c):
				s.roots[c] = true
			if path == "Wild Bloom":
				for h in Hex.neighbors(c):
					if m.surface.get(h) == MapData.Surface.SCARRED:
						m.clear_improvement(h, MapData.Surface.NATURAL)
						restored(s, h, true)
		"flood", "rockslide":  # farms and camps on the hex and around it ruined; each owner hurt once
			var lost := {}
			var ruined := 0
			for h in impact_area(s, a.id, c):
				if s.owner.has(h):
					lost[s.owner[h]] = true
					ruined += 1
					_ruin(s, h)
			if ruined >= 2 and a.id == "flood" and A.has(s, "High Tide"):
				A.energy(s, 2)
			var ids := lost.keys()
			ids.sort()
			for id in ids:
				var hit := FLOOD_DAMAGE if a.id == "flood" else ROCKSLIDE_DAMAGE
				damage(s, s.towns[id], direct_damage(s, a.id, hit))
			if path == "Landslide":
				_barrier(s, c, s.turn + 1)
		"thicket":
			var until := s.turn + THICKET_TURNS + int(A.has(s, "Long Winter")) + 2 * int(path == "Ironwood")
			s.thickets[c] = until
			if path == "Creeping Vines":
				_barrier(s, c, until)
		"undertow":
			var landing: Dictionary = _landing_at(s, c)
			landing.resolve = arrival_resolve(s)
			if path == "Backwash":
				A.energy(s, 2)
			if A.passive(s) == "gale":
				_redirect(s, landing)
		"wisp":
			var t: Dictionary = wisp_town(s, c)
			t.intent.target = c
			s.events.append("wisp leads town %d" % t.id)
		"dread":
			var t: Dictionary = _town_at(s, c)
			leave(s, t)
			if A.passive(s) == "cairn" or A.has(s, "Earth's Wrath"):
				_aftershock(s, t)
		"regrow":  # the scar and every scarred neighbour grow wild
			for h in [c] + Hex.neighbors(c):
				if m.surface.get(h) == MapData.Surface.SCARRED:
					m.clear_improvement(h, MapData.Surface.NATURAL)
					restored(s, h, true)
		"windseed":
			s.roots[c] = true
		"quake":  # every town near the target shakes, in id order
			for t in s.towns:
				if t.alive and Hex.distance(t.home, c) <= QUAKE_RANGE:
					damage(s, t, direct_damage(s, a.id, QUAKE_DAMAGE))
		"squall":
			var to: Vector2i = squall_to(s, c)
			_landing_at(s, c).hex = to
			s.events.append("squall blows the landing to %s" % to)
		"wellspring":
			A.energy(s, WELLSPRING_ENERGY)
	if A.storm(s):
		s.events.append("Stormcaller strikes every town")
		for town in s.towns:
			damage(s, town, 1)
	s.stats.chain = maxi(s.stats.get("chain", 0), int(s.stats.get("departures", 0)) - before)
	end_check(s, false)
	assert_roots(s)


static func arrival_resolve(s: GameState) -> int:
	return maxi(1, SHAKEN_RESOLVE - int(A.has(s, "Deep Current")) - int(A.evolution(s, "undertow") == "Riptide"))


static func impact_area(s: GameState, id: String, c: Vector2i) -> Array:
	var area := [c] + Hex.neighbors(c)
	if A.evolution(s, id) in ["Avalanche", "Tsunami"]:
		for neighbor in Hex.neighbors(c):
			for cell in Hex.neighbors(neighbor):
				if cell not in area:
					area.append(cell)
	return area


static func _barrier(s: GameState, c: Vector2i, until: int) -> void:
	for h in [c] + Hex.neighbors(c):
		if is_soil(s.map, h) and s.map.surface[h] == MapData.Surface.NATURAL and not s.map.improvements.has(h) and _landing_at(s, h) == null:
			s.thickets[h] = maxi(until, s.thickets.get(h, 0))


## Apply once per restored hex, in target then neighbor order.
static func restored(s: GameState, cell: Vector2i, was_scarred: bool) -> void:
	A.bonus(s, "restored")
	if A.passive(s) == "Renewal" and s.stats.get("renewal") != s.turn:
		s.stats.renewal = s.turn
		A.energy(s, 1)
	if A.passive(s) == "Cinders" and was_scarred:
		A.energy(s, 1)
	if was_scarred and A.has(s, "Rainstone") and s.stats.get("rain_turn") != s.turn:
		s.stats.rain_turn = s.turn
		A.energy(s, 1)
	if A.has(s, "Fungal Network") and s.stats.restored % 3 == 0 and is_soil(s.map, cell):
		s.roots[cell] = true


## Shared by card text (before use) and resolution (after appending to used).
static func direct_damage(s: GameState, id: String, base: int, preview := false) -> int:
	var amount := base
	if id == "tremor":
		amount += int(A.active(s, "Quake")) + int(A.evolution(s, id) == "Deep Fracture")
	if id == "rockslide":
		amount += int(A.has(s, "Fault Line"))
	if A.revised(s) and id in ["overgrow", "flood", "rockslide"]:
		amount += 1
	var first := s.used.is_empty() if preview else s.used.size() == 1
	return amount * (2 if first and A.has(s, "Eclipse") else 1)


## Town t loses n resolve and is hit; at 0 it leaves (for Cairn, shaking the towns around it).
static func damage(s: GameState, t: Dictionary, n: int) -> void:
	if _hurt(s, t, n) and (A.passive(s) == "cairn" or A.has(s, "Earth's Wrath")):
		_aftershock(s, t)


## damage without Aftershock; true if t left.
static func _hurt(s: GameState, t: Dictionary, n: int) -> bool:
	if not t.alive:
		return false  # already gone: a town leaves once
	if t.get("citadel", false) and Expedition.shielded(s, t, A.waves(s, WAVES).size()):
		s.events.append("The Iron Capital resists the hit")
		return false
	if A.level(s) >= 5 or A.faction(s, "Iron Guild"):
		var farmed := s.worked.keys().any(func(c): return s.owner.get(c) == t.id)
		n = maxi(0, n - A.armor(s, t, farmed))
		t.struck = true
		if A.revised(s):
			t.last_hit = s.turn
	t.resolve = maxi(0, t.resolve - n)
	t.hit = true
	s.events.append("town %d resolve %d" % [t.id, t.resolve])
	if t.resolve == 0:
		leave(s, t)
	return not t.alive


## Cairn's Aftershock: each leaver, in the order they left, shakes every live town within
## AFTERSHOCK_RANGE of its home (in id order); a town that leaves from it shakes in turn.
static func _aftershock(s: GameState, first: Dictionary) -> void:
	var queue := [first]
	while not queue.is_empty():
		var gone: Dictionary = queue.pop_front()
		if A.has(s, "Earth's Wrath"):
			for neighbor in s.towns:
				if neighbor.alive and Hex.distance(neighbor.home, gone.home) <= 3:
					s.events.append("Earth's Wrath hits town %d" % neighbor.id)
					if _hurt(s, neighbor, 2):
						queue.append(neighbor)
					break
		if A.passive(s) != "cairn":
			continue
		for t in s.towns:
			if t.alive and Hex.distance(t.home, gone.home) <= AFTERSHOCK_RANGE:
				s.events.append("aftershock hits town %d" % t.id)
				if _hurt(s, t, AFTERSHOCK_DAMAGE):
					queue.append(t)


## Town t gives up: its village and live improvements become ruins.
static func leave(s: GameState, t: Dictionary) -> void:
	A.bonus(s, "departures")
	if Expedition.biome(s) == "Sacred Island":
		A.energy(s, 1)
	if A.has(s, "Wild Honey"):
		A.energy(s, 1)
	t.alive = false
	t.intent = {"kind": IDLE, "target": null}
	_ruin(s, t.home)
	var mine: Array = s.owner.keys().filter(func(c): return s.owner[c] == t.id)
	for c in mine:
		_ruin(s, c)
	s.events.append("town %d leaves" % t.id)


## Lose (scars, no roots, or towns left at the last turn) beats win (no towns, no waves left).
static func end_check(s: GameState, final: bool) -> void:
	var sl := scar_land(s)
	var scars := sl.x
	var land := sl.y
	var live := s.towns.any(func(t): return t.alive)
	var why := ""
	if scars >= scar_limit(land):
		why = "the land is too scarred (%d of %d hexes)" % [scars, land]
	elif s.roots.is_empty():
		why = "the spirit has no roots left"
	elif final and s.turn >= LAST_TURN and live:
		why = "the settlers outlasted the spirit"
	if why != "":
		s.result = GameState.Result.LOSE
	elif not live and s.next_wave == A.waves(s, WAVES).size():
		why = "every town has left"
		s.result = GameState.Result.WIN
	else:
		return
	s.phase = GameState.Phase.OVER
	s.reason = why
	s.events.append("game over: %s" % why)


## (scarred hexes, land hexes); land is every non-OCEAN hex.
static func scar_land(s: GameState) -> Vector2i:
	# Rules only scar land. Native array counts avoid a script loop on each
	# action, including speculative plays in a turn preview.
	var terrain := s.map.terrain
	return Vector2i(s.map.surface.values().count(MapData.Surface.SCARRED),
			terrain.size() - terrain.values().count(T.OCEAN))


## The number of scars that loses on this much land (SCAR_LOSE_PER * scars >= land).
static func scar_limit(land: int) -> int:
	return ceili(land / float(SCAR_LOSE_PER))


## A power's cost now: its base cost, plus REUSE_COST per use already this turn.
static func cost(s: GameState, id: String) -> int:
	var base: int = POWERS[id].cost
	if A.revised(s):
		# Reward hitting infrastructure. Keep the first Tremor at 1 for 2.
		if id in ["overgrow", "rockslide", "flood"]:
			base -= 1
		if id == "flood" and id in s.used and A.evolution(s, id) == "Deluge":
			base -= 2
		if id == "tremor" and id in s.used:
			base += 1
	return maxi(0, base + REUSE_COST * s.used.count(id) - A.discount(s, id))


static func spread_reach(s: GameState) -> int:
	return SPREAD_REACH + int(A.passive(s) == "Tailwind") + int(A.has(s, "Wind Seed")) + int(A.active(s, "Bloom"))


## Moss's rooted forests, which settlers can't clear (Deep roots), sorted; [] for other spirits.
static func protected(s: GameState) -> Array:
	if A.passive(s) != "moss":
		return []
	var out := s.roots.keys().filter(func(c): return s.map.terrain.get(c) == T.FOREST)
	out.sort()
	return out


## Energy gained at the start of a turn: 1, plus 1 per 2 rooted forests.
static func income(s: GameState) -> int:
	return 1 + int(Expedition.blessing(s) == "channel" and s.turn in [3, 6, 9]) + (floori(s.roots.size() / 4.0) if A.passive(s) == "Colony" else 0) + int(A.revised(s) and A.level(s) >= 3 and s.turn in [3, 6, 9]) + int(A.has(s, "Night Bloom") and s.turn % 2 == 0) + s.roots.keys().filter(func(c): return s.map.terrain.get(c) == T.FOREST).size() / 2


## The live town whose village is on c, or null.
static func _town_at(s: GameState, c: Variant) -> Variant:
	for t in s.towns:
		if t.alive and t.home == c:
			return t
	return null


## The improvement on c becomes a ruin (surface unchanged); no one owns or works it.
static func _ruin(s: GameState, c: Vector2i) -> void:
	var i: Variant = s.map.improvements.get(c)
	if i != null:
		s.map.set_improvement(c, MapData.Improvement.new(i.kind, MapData.State.RUINED, i.turn))
	s.owner.erase(c)
	s.worked.erase(c)
