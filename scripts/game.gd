extends RefCounted
## A game session: the live state, the turn-start snapshot and this turn's plays, for undo and
## preview. Pure: no nodes. Views hold `state.map`, which never changes identity.

const Rules = preload("res://scripts/rules.gd")
const GameState = preload("res://scripts/game_state.gd")

var state: GameState
var snapshot: GameState  # the state at the start of this turn
var log: Array[Dictionary] = []  # this turn's plays, in order
var refusal := ""  # why the last refused act was refused
var _preview: GameState


func start(seed: int) -> void:
	state = Rules.new_game(seed)
	snapshot = state.clone()
	log.clear()
	_preview = null


## Plays an action if it is legal; else records why not and changes nothing.
func act(action: Dictionary) -> bool:
	refusal = Rules.legal(state, action)
	if refusal != "":
		return false
	Rules.apply(state, action)
	log.append(action.duplicate(true))  # the caller may reuse its dictionary
	_preview = null
	return true


## Takes back this turn's last play (even one that won the game); never crosses End turn.
func undo() -> bool:
	if log.is_empty():
		return false
	log.pop_back()
	state.copy_from(snapshot)
	for a in log:
		Rules.apply(state, a)
	_preview = null
	return true


func end_turn() -> bool:
	if state.phase != GameState.Phase.POWERS:
		refusal = "the game is over" if state.phase == GameState.Phase.OVER else "choose growth first"
		return false
	Rules.resolve_settlers(state)
	snapshot = state.clone()
	log.clear()
	_preview = null
	return true


## What End turn would do, on a copy (cached until the next act, undo or end turn).
func preview() -> GameState:
	if _preview == null:
		_preview = state.clone()
		if state.phase != GameState.Phase.OVER:
			Rules.resolve_settlers(_preview)
	return _preview
