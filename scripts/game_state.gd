extends RefCounted
## Everything a game is: pure data, no nodes. Rules change it (rules.gd); views only read it.
## Every field except `map` is a plain value, so duplicate(true) copies it fully; FIELDS drives
## clone, copy_from and digest, so a new field must be added there too.

const MapData = preload("res://scripts/map_data.gd")
const GameState = preload("res://scripts/game_state.gd")  # self, for typed returns

enum Phase { GROWTH, POWERS, OVER }
enum Result { NONE, WIN, LOSE }

const FIELDS := ["seed", "turn", "phase", "result", "reason", "roots", "energy", "powers", "used",
	"spirit", "towns", "owner", "worked", "next_wave", "landings", "thickets", "events"]

var legacy_draft := false  # replay metadata, outside FIELDS to preserve v2 digests
var setup := {}
var stats := {}  # derived by replay, including Classic
var seed := 0
var turn := 1
var phase: int = Phase.GROWTH
var result: int = Result.NONE
var reason := ""
var map: MapData
var roots := {}  # Vector2i -> true
var energy := 0
var powers: Array[String] = []
var used: Array[String] = []  # powers used this turn
var spirit := "moss"  # a key of Rules.SPIRITS
var towns: Array[Dictionary] = []  # {id, home, resolve, hit, alive, intent: {kind, target}}; id = index
var owner := {}  # Vector2i -> town id, for live farms and lumber camps
var worked := {}  # Vector2i -> turns a live farm has been worked
var next_wave := 0  # first Rules.WAVES entry not yet landed (or skipped)
var landings: Array[Dictionary] = []  # telegraphed arrivals: {hex} or {hex, resolve} (shaken by Undertow)
var thickets := {}  # Vector2i -> the last turn its brambles hold (Thicket)
var events: Array[String] = []  # readable log of this phase


func clone() -> GameState:
	var s := GameState.new()
	s.map = MapData.new()
	s.copy_from(self)
	return s


## Overwrites this state with deep copies of src's; keeps this state's map object (views hold it).
func copy_from(src: GameState) -> void:
	for f in FIELDS:
		var v: Variant = src.get(f)
		set(f, v.duplicate(true) if (v is Array or v is Dictionary) else v)
	legacy_draft = src.legacy_draft
	setup = src.setup.duplicate(true)
	stats = src.stats.duplicate(true)
	map.copy_from(src.map)


## Same content, same number, whatever order dictionaries were filled in.
func digest() -> int:
	var parts := []
	for f in FIELDS:
		parts.append(_canon(get(f)))
	parts.append(_canon(map.surface))
	parts.append(_canon(map.improvements))
	if not setup.is_empty():  # preserve Classic v2 digests
		parts.append(_canon(setup))
		parts.append(_canon(stats))
	return hash(parts)


static func _canon(v: Variant) -> Variant:
	var out := []
	if v is Dictionary:
		var keys: Array = v.keys()
		keys.sort()
		for k in keys:
			out.append([k, _canon(v[k])])
		return out
	if v is Array:
		for x in v:
			out.append(_canon(x))
		return out
	if v is MapData.Improvement:
		return [v.kind, v.state, v.turn]
	return v
