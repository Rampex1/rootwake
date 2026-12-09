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
var _preview: GameState


func start(seed: int) -> void:
	state = Rules.new_game(seed)
	snapshot = state.clone()
	log.clear()
	_preview = null
	changed = []


## Plays an action if it is legal; else records why not and changes nothing.
func act(action: Dictionary) -> bool:
	refusal = Rules.legal(state, action)
	changed = []
	if refusal != "":
		return false
	var before := _look()
	Rules.apply(state, action)
	log.append(action.duplicate(true))  # the caller may reuse its dictionary
	_preview = null
	_diff(before)
	return true


## Takes back this turn's last play (even one that won the game); never crosses End turn.
func undo() -> bool:
	changed = []
	if log.is_empty():
		return false
	var before := _look()
	log.pop_back()
	state.copy_from(snapshot)
	for a in log:
		Rules.apply(state, a)
	_preview = null
	_diff(before)
	return true


func end_turn() -> bool:
	changed = []
	if state.phase != GameState.Phase.POWERS:
		refusal = "the game is over" if state.phase == GameState.Phase.OVER else "choose growth first"
		return false
	var before := _look()
	Rules.resolve_settlers(state)
	snapshot = state.clone()
	log.clear()
	_preview = null
	refusal = ""
	_diff(before)
	return true


## What End turn would do, on a copy (cached until the next act, undo or end turn).
func preview() -> GameState:
	if _preview == null:
		_preview = state.clone()
		if state.phase != GameState.Phase.OVER:
			Rules.resolve_settlers(_preview)
	return _preview


## Debug: n more energy now, kept by undo (the turn-start snapshot gets it too).
func add_energy(n: int) -> void:
	state.energy += n
	snapshot.energy += n
	_preview = null
	refusal = ""
	changed = []


## Each hex's surface and improvement, by value.
func _look() -> Dictionary:
	var m := state.map
	var out := {}
	for c in m.surface:
		var i: Variant = m.improvements.get(c)
		out[c] = [m.surface[c], null if i == null else [i.kind, i.state, i.turn]]
	return out


## changed = hexes that differ from `before`, plus complete farms within 2 (windmill neighbors).
func _diff(before: Dictionary) -> void:
	var now := _look()
	var out := {}
	for c in now:
		if before.get(c) != now[c]:
			out[c] = true
	for c in out.keys():
		for q in range(-2, 3):
			for r in range(-2, 3):
				var h: Vector2i = c + Vector2i(q, r)
				var i: Variant = state.map.improvements.get(h)
				if Hex.distance(c, h) <= 2 and i != null and i.kind == MapData.Kind.FARM and i.state == MapData.State.COMPLETE:
					out[h] = true
	changed.assign(out.keys())
	changed.sort()
