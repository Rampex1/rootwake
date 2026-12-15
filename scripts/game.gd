extends RefCounted
## A game session: the live state, the turn-start snapshot and this turn's plays, for undo and
## preview. Pure: no nodes. Views hold `state.map`, which never changes identity.

const Rules = preload("res://scripts/rules.gd")
const GameState = preload("res://scripts/game_state.gd")
const Hex = preload("res://scripts/hex.gd")
const MapData = preload("res://scripts/map_data.gd")
const Game = preload("res://scripts/game.gd")  # self, for from_save

const SAVE_VERSION := 2
const DRAFT_POOL := "d5"

var state: GameState
var snapshot: GameState  # the state at the start of this turn
var log: Array[Dictionary] = []  # this turn's plays, in order
var past: Array[Dictionary] = []  # every finished turn's plays, each turn closed by {"type": "end"} (for saves)
var refusal := ""  # why the last refused act was refused
var changed: Array[Vector2i] = []  # hexes the last call changed on the map, for the view to refresh
var moved: Array[Vector2i] = []  # of those, the hexes whose surface or improvement really changed (to animate)
var resolving := false  # End turn is being played back step by step (begin_end_turn .. next_step)
var step := 0  # the settler step last applied while resolving (0 before the first)
var playtest := false  # started by start_playtest: a prepared position for trying cards
var playtest_focus := Vector2i.ZERO  # in a playtest: the home of the town whose farm or camp Flood can hit
var event_branch := ""  # optional inter-island event awaiting a decision
var _preview: GameState
var _turn_before: Dictionary  # the look when begin_end_turn started

const BUSY := "the settlers are still moving"


func start(seed: int, spirit := "moss", setup := {}) -> void:
	resolving = false
	step = 0
	playtest = false
	event_branch = ""
	past = []
	playtest_focus = Vector2i.ZERO
	state = Rules.new_game(seed, spirit, setup)
	snapshot = state.clone()
	log.clear()
	_preview = null
	changed = []
	moved = []


const PLAYTEST_ENERGY := 99
const PLAYTEST_TURNS := 4  # instant turns before the position is taken (towns have landed and farm)
const PLAYTEST_TRIES := 50


## Playtest: a mid-game position on `seed` (or the next seed that works) with every power in hand.
## Setup uses 4 turns played (Awaken, Awaken, Gather, Gather; each Awaken takes
## the first offer), then every power owned, a root next to each live town, 99 energy. Kept only if every live town has a root in range, Spread and the four original powers have a
## target (after Gather) and a Flood target touches a town's farm or camp; otherwise the last try is
## kept as it is (ponytail: unreached in seeds 0-59, at most 5 skipped of PLAYTEST_TRIES).
func start_playtest(seed: int, spirit := "moss") -> void:
	for sd in range(seed, seed + PLAYTEST_TRIES):
		start(sd, spirit)
		for i in PLAYTEST_TURNS:
			var o := Rules.offer(state)
			act({"type": "growth", "option": "awaken", "pick": o[0]} if i < 2 and not o.is_empty() else {"type": "growth", "option": "gather"})
			end_turn()
		if state.phase == GameState.Phase.OVER:
			continue
		state.powers.assign(Rules.POWERS.keys())  # debug: every power, never saved
		for t in state.towns:
			if t.alive:
				var c: Variant = _free_soil_near(t.home)
				if c != null:
					state.roots[c] = true
		state.energy = PLAYTEST_ENERGY
		snapshot = state.clone()
		log.clear()
		_preview = null
		changed = []
		moved = []
		playtest = true
		past = []  # the setup turns aren't moves of this game
		if _playtest_ok():
			return


## The nearest soil hex to `c` (within Rules.RANGE) a root could grow on and no town is about to
## work (it would be torn on the first End turn), or null.
func _free_soil_near(c: Vector2i) -> Variant:
	var m := state.map
	var best: Variant = null
	var planned := state.towns.filter(func(t): return t.alive).map(func(t): return t.intent.get("target"))
	for h in m.terrain:
		var d := Hex.distance(h, c)
		if d == 0 or d > Rules.RANGE or state.roots.has(h) or m.improvements.has(h) or h in planned:
			continue
		if not Rules.is_soil(m, h) or m.surface[h] != MapData.Surface.NATURAL:
			continue
		if best == null or d < Hex.distance(best, c) or (d == Hex.distance(best, c) and h < best):
			best = h
	return best


func _playtest_ok() -> bool:
	for t in state.towns:
		if t.alive and not state.roots.keys().any(func(r): return Hex.distance(r, t.home) <= Rules.RANGE):
			return false
	if Rules.targets(state, {"type": "growth", "option": "spread"}).is_empty():
		return false
	var s := state.clone()
	Rules.apply(s, {"type": "growth", "option": "gather"})
	for id in ["tremor", "overgrow", "mist", "flood"]:
		if Rules.targets(s, {"type": "power", "id": id}).is_empty():
			return false
	for c in Rules.targets(s, {"type": "power", "id": "flood"}):
		for q in [c] + Hex.neighbors(c):
			if s.owner.has(q):
				playtest_focus = s.towns[s.owner[q]].home
				return true
	return false


## Plays an action if it is legal; else records why not and changes nothing.
func act(action: Dictionary) -> bool:
	refusal = BUSY if resolving else Rules.legal(state, action)
	changed = []
	moved = []
	if refusal != "":
		return false
	var before := _look()
	Rules.apply(state, action)
	log.append(action.duplicate(true))  # the caller may reuse its dictionary
	_preview = null
	moved = _changed_hexes(before)
	changed = _refresh_set(moved)
	return true


## Takes back this turn's last play (even one that won the game); never crosses End turn.
func undo() -> bool:
	changed = []
	moved = []
	if log.is_empty() or resolving:
		return false
	var before := _look()
	event_branch = ""
	log.pop_back()
	state.copy_from(snapshot)
	for a in log:
		Rules.apply(state, a)
	_preview = null
	moved = _changed_hexes(before)
	changed = _refresh_set(moved)
	return true


func end_turn() -> bool:
	if not _may_end():
		return false
	var before := _look()
	# All session mutations invalidate the preview. Instant resolution can
	# reuse it while keeping the live map identity and undo snapshot separate.
	if _preview != null:
		state.copy_from(_preview)
	else:
		Rules.resolve_settlers(state)
	_finish(before)
	return true


## Starts End turn for step-by-step playback: then call next_step() until it returns {}.
func begin_end_turn() -> bool:
	if not _may_end():
		return false
	_turn_before = _look()
	state.events.clear()
	refusal = ""
	resolving = true
	step = 0
	return true


## Applies the next settler step: {step, events (this step's), hexes (really changed), changed (to
## refresh)}; {} when not resolving. After the last step the turn finishes as in end_turn.
func next_step() -> Dictionary:
	if not resolving:
		return {}
	var before := _look()
	var n := state.events.size()
	step += 1
	Rules.settle(state, step)
	var hexes := _changed_hexes(before)
	var r := {"step": step, "events": state.events.slice(n), "hexes": hexes, "changed": _refresh_set(hexes)}
	if step == Rules.SETTLER_STEPS or (step == 6 and state.phase == GameState.Phase.OVER):
		resolving = false
		_finish(_turn_before)
	return r


func _may_end() -> bool:
	changed = []
	moved = []
	if resolving:
		refusal = BUSY
		return false
	if state.phase != GameState.Phase.POWERS:
		refusal = "the game is over" if state.phase == GameState.Phase.OVER else "choose growth first"
		return false
	return true


func _finish(before: Dictionary) -> void:
	snapshot = state.clone()
	past.append_array(log)
	past.append({"type": "end"})
	log.clear()
	_preview = null
	refusal = ""
	moved = _changed_hexes(before)
	changed = _refresh_set(moved)


## What End turn would do, on a copy (cached until the next act, undo or end turn). While End turn
## is playing back there is no preview: the live state is returned.
func preview() -> GameState:
	if resolving:
		return state
	if _preview == null:
		_preview = state.clone()
		if state.phase != GameState.Phase.OVER:
			Rules.resolve_settlers(_preview)
	return _preview


## Debug: own power `id` now (if not yet), kept by undo like add_energy.
func grant(id: String) -> void:
	if resolving or not Rules.POWERS.has(id) or id in state.powers:
		return
	state.powers.append(id)
	snapshot.powers.append(id)
	_preview = null


## Debug: n more energy now, kept by undo (the turn-start snapshot gets it too).
func add_energy(n: int) -> void:
	if resolving:
		return
	state.energy += n
	snapshot.energy += n
	_preview = null
	refusal = ""
	changed = []
	moved = []


## Each hex's surface and improvement, by value.
func _look() -> Dictionary:
	var m := state.map
	# Plain hexes only need their surface enum. Avoid allocating two arrays
	# per hex per action when comparing previews and replaying long games.
	var out := m.surface.duplicate()
	for c in m.improvements:
		var i: Variant = m.improvements[c]
		out[c] = [m.surface[c], i.kind, i.state, i.turn]
	return out


## Hexes whose surface or improvement differ from `before`, sorted.
func _changed_hexes(before: Dictionary) -> Array[Vector2i]:
	var m := state.map
	var out: Array[Vector2i] = []
	for c in m.surface:
		var old: Variant = before.get(c)
		var imp: Variant = m.improvements.get(c)
		if imp == null:
			if old is not int or old != m.surface[c]:
				out.append(c)
		elif old is not Array or old != [m.surface[c], imp.kind, imp.state, imp.turn]:
			out.append(c)
	out.sort()
	return out


## The hexes to refresh: those that differ from `before`, plus complete farms within 2 (windmill neighbors).
func _diff(before: Dictionary) -> Array[Vector2i]:
	return _refresh_set(_changed_hexes(before))


## `moved` plus the complete farms within 2 of them (their windmill may move).
func _refresh_set(moved: Array[Vector2i]) -> Array[Vector2i]:
	var out := {}
	for c in moved:
		out[c] = true
	for c in out.keys():
		for q in range(-2, 3):
			for r in range(-2, 3):
				var h: Vector2i = c + Vector2i(q, r)
				var i: Variant = state.map.improvements.get(h)
				if Hex.distance(c, h) <= 2 and i != null and i.kind == MapData.Kind.FARM and i.state == MapData.State.COMPLETE:
					out[h] = true
	var r: Array[Vector2i] = []
	r.assign(out.keys())
	r.sort()
	return r


# --- Saves: the seed and every move; loading replays them (the rules are deterministic) ---

func to_save() -> Dictionary:
	var record: Array = (past + log).duplicate(true)
	var data := {"version": SAVE_VERSION, "spirit": state.spirit, "seed": state.seed, "record": record, "turn": state.turn, "digest": state.digest()}
	if not state.legacy_draft:
		data.draft_pool = DRAFT_POOL
	if not state.setup.is_empty():
		data.setup = state.setup.duplicate(true)
	if event_branch != "":
		data.event_branch = event_branch
	return data


## The game a save describes, or null if it is malformed, has a refused move, or ends in a
## different state (a save from an older version of the rules).
static func from_save(d: Dictionary) -> Game:
	if d.get("version") != SAVE_VERSION or (not Rules.SPIRITS.has(d.get("spirit")) and not Rules.A.EXTRA.has(d.get("spirit"))) or not d.get("seed") is int or not d.get("record") is Array or not d.get("digest") is int:
		return null
	var g := Game.new()
	var setup: Variant = d.get("setup", {})
	if not setup is Dictionary or not Rules.A.valid(setup, d.spirit):
		return null
	if setup.has("voyage") and not Rules.Expedition.valid(setup.voyage, Rules.POWERS):
		return null
	if Rules.A.EXTRA.has(d.spirit) and setup.is_empty():
		return null
	if d.has("draft_pool") and (not d.draft_pool is String or d.draft_pool != DRAFT_POOL):
		return null
	g.start(d.seed, d.spirit, setup)
	# Keep old offers for the entire island, including undo of a mid-turn draft.
	g.state.legacy_draft = not d.has("draft_pool")
	g.snapshot.legacy_draft = g.state.legacy_draft
	for a in d.record:
		if not a is Dictionary:
			return null
		if a.get("type") == "end":
			if not g.end_turn():
				return null
		elif not g.act(a):
			return null
	if d.has("event_branch"):
		if not d.event_branch is String or not Rules.Expedition.choices(g.state).any(func(route): return route.branch == d.event_branch):
			return null
		g.event_branch = d.event_branch
	if g.state.digest() != d.digest:
		return null
	return g


## A save as JSON text (targets as [x, y], the digest as a string: JSON numbers are doubles).
static func encode(d: Dictionary) -> String:
	var out := d.duplicate(true)
	out.digest = str(d.get("digest", 0))
	var record := []
	for a in d.get("record", []):
		var e: Dictionary = a.duplicate()
		if e.get("target") is Vector2i:
			e.target = [e.target.x, e.target.y]
		record.append(e)
	out.record = record
	return JSON.stringify(out)


## The inverse of encode; {} for text that isn't a save.
static func decode(text: String) -> Dictionary:
	var j := JSON.new()
	if j.parse(text) != OK or not j.data is Dictionary:
		return {}
	var d: Dictionary = j.data
	if not d.get("record") is Array or not d.get("digest") is String or not d.get("spirit") is String:
		return {}
	for k in ["version", "seed", "turn"]:
		if not (d.get(k) is float or d.get(k) is int):
			return {}
		d[k] = int(d[k])
	if d.get("setup") is Dictionary and d.setup.get("level") is float and d.setup.level == floor(d.setup.level):
		d.setup.level = int(d.setup.level)
	if d.get("setup") is Dictionary and d.setup.get("balance") == 2:
		d.setup.balance = 2
	d.digest = (d.digest as String).to_int()
	for a in d.record:
		if not a is Dictionary:
			return {}
		var t: Variant = a.get("target")
		if t is Array and t.size() == 2 and (t[0] is float or t[0] is int) and (t[1] is float or t[1] is int):
			a.target = Vector2i(int(t[0]), int(t[1]))
	return d
