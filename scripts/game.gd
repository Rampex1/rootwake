extends RefCounted
## A game session: the live state, the turn-start snapshot and this turn's plays, for undo and
## preview. Pure: no nodes. Views hold `state.map`, which never changes identity.

const Rules = preload("res://scripts/rules.gd")
const GameState = preload("res://scripts/game_state.gd")
const Hex = preload("res://scripts/hex.gd")
const MapData = preload("res://scripts/map_data.gd")

var state: GameState
var snapshot: GameState  # the state at the start of this turn
var log: Array[Dictionary] = []  # this turn's plays, in order
var refusal := ""  # why the last refused act was refused
var changed: Array[Vector2i] = []  # hexes the last call changed on the map, for the view to refresh
var moved: Array[Vector2i] = []  # of those, the hexes whose surface or improvement really changed (to animate)
var resolving := false  # End turn is being played back step by step (begin_end_turn .. next_step)
var step := 0  # the settler step last applied while resolving (0 before the first)
var _preview: GameState
var _turn_before: Dictionary  # the look when begin_end_turn started

const BUSY := "the settlers are still moving"


func start(seed: int) -> void:
	resolving = false
	step = 0
	state = Rules.new_game(seed)
	snapshot = state.clone()
	log.clear()
	_preview = null
	changed = []
	moved = []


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
	var out := {}
	for c in m.surface:
		var i: Variant = m.improvements.get(c)
		out[c] = [m.surface[c], null if i == null else [i.kind, i.state, i.turn]]
	return out


## Hexes whose surface or improvement differ from `before`, sorted.
func _changed_hexes(before: Dictionary) -> Array[Vector2i]:
	var now := _look()
	var out: Array[Vector2i] = []
	for c in now:
		if before.get(c) != now[c]:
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
