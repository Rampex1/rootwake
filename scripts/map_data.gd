extends RefCounted
## The map: single source of truth for terrain, surface, rivers and improvements. Pure data.
## Game code changes it, then calls board.refresh(c); views only read it.
## Use via `const MapData = preload("res://scripts/map_data.gd")`.

const MapData = preload("res://scripts/map_data.gd")  # self, for typed static returns
const Hex = preload("res://scripts/hex.gd")
const Island = preload("res://scripts/island.gd")
const Rivers = preload("res://scripts/rivers.gd")
const Settlements = preload("res://scripts/settlements.gd")
const T = Island.T

enum Surface { NATURAL, DIRT, FARMLAND, CLEARED, SCARRED }
enum Kind { VILLAGE, FARM, LUMBER_CAMP, DOCK }
enum State { BUILDING, COMPLETE, RUINED }

## Land heights per terrain (from the approved prototype renders).
const BASE_H := {T.BEACH: 0.04, T.MARSH: 0.07, T.MEADOW: 0.16, T.FOREST: 0.18, T.HILLS: 0.3, T.MOUNTAIN: 0.4}
const HEIGHT_RADIUS := 12  # heights extend past the map: the warped mesh samples beyond radius 9
const FLOOR := -2.2


class Improvement:
	var kind: int
	var state: int
	var turn := 0  # layout rotated by turn * 60 degrees

	func _init(k: int, s: int, t := 0) -> void:
		kind = k
		state = s
		turn = t


class RiverData:
	var edges := {}  # Vector3i edge key -> path index
	var paths := []  # Array of corner-key arrays, source -> sea (or -> the river it joins)
	var levels := []  # per path, water level at each corner (priority-flood height); never rises downstream

	## Is there a river on the edge between adjacent hexes a and b?
	func between(a: Vector2i, b: Vector2i) -> bool:
		var e: Variant = Hex.edge_between(a, b)
		return e != null and edges.has(e)

	## Does a river run along any edge of hex c?
	func touches(c: Vector2i) -> bool:
		for d in 6:
			if edges.has(Hex.edge(c, d)):
				return true
		return false


var seed: int
var radius: int
var terrain := {}       # Vector2i -> T; fixed after generation
var surface := {}       # Vector2i -> Surface
var rivers := RiverData.new()
var improvements := {}  # Vector2i -> Improvement
var _height := {}       # Vector2i -> float, for every hex within HEIGHT_RADIUS


## demo = false: a bare island (no settlements), for a new game.
static func generate(seed: int, radius: int, demo := true) -> MapData:
	var m := MapData.new()
	m.seed = seed
	m.radius = radius
	m.terrain = Island.generate(seed, radius)
	for c in m.terrain:
		m.surface[c] = Surface.NATURAL
	m._compute_heights()
	Rivers.fill(m)
	if demo:
		Settlements.fill(m)
	return m


## A copy whose surface and improvements change independently; terrain, rivers and heights
## (fixed after generation) are shared.
func clone() -> MapData:
	var m := MapData.new()
	m.copy_from(self)
	return m


## Makes this map equal to src in place (views keep this object, so undo restores into it).
func copy_from(src: MapData) -> void:
	seed = src.seed
	radius = src.radius
	terrain = src.terrain
	rivers = src.rivers
	_height = src._height
	surface = src.surface.duplicate()
	var imps := {}  # built aside, so copy_from(self) keeps the improvements
	for c in src.improvements:
		var i: Improvement = src.improvements[c]
		imps[c] = Improvement.new(i.kind, i.state, i.turn)
	improvements = imps


## Where each improvement may stand, and the ground it leaves. A farm on forest is a farmed lumber camp.
const ALLOWED := {Kind.VILLAGE: [T.MEADOW, T.BEACH], Kind.FARM: [T.MEADOW, T.HILLS, T.FOREST], Kind.LUMBER_CAMP: [T.FOREST]}
const GROUND := {Kind.VILLAGE: Surface.DIRT, Kind.FARM: Surface.FARMLAND, Kind.LUMBER_CAMP: Surface.CLEARED}


## Places an improvement and sets the ground under it. Game code calls board.refresh(c) afterwards.
func set_improvement(c: Vector2i, imp: Improvement) -> void:
	assert(terrain.get(c, T.OCEAN) in ALLOWED[imp.kind], "improvement %d not allowed on %s" % [imp.kind, c])
	improvements[c] = imp
	surface[c] = GROUND[imp.kind]


## Removes hex c's improvement (if any) and sets its ground.
func clear_improvement(c: Vector2i, s: Surface) -> void:
	improvements.erase(c)
	surface[c] = s


## Height of a hex before relief and noise. Same source for mesh and rivers.
func base_height(c: Vector2i) -> float:
	return _height.get(c, FLOOR)


func _compute_heights() -> void:
	# Land: per-terrain height. Ocean: shelf that drops with hex distance to the nearest land (BFS).
	var shore := {}
	var queue: Array[Vector2i] = []
	for c in terrain:
		if terrain[c] != T.OCEAN:
			shore[c] = 0
			queue.append(c)
	var i := 0
	while i < queue.size():
		var c := queue[i]
		i += 1
		for n in Hex.neighbors(c):
			if not shore.has(n) and Hex.distance(n, Vector2i.ZERO) <= HEIGHT_RADIUS:
				shore[n] = shore[c] + 1
				queue.append(n)
	for c in Hex.spiral(Vector2i.ZERO, HEIGHT_RADIUS):
		var t: int = terrain.get(c, T.OCEAN)
		if t != T.OCEAN:
			_height[c] = BASE_H[t]
		else:
			_height[c] = clampf(-0.3 - 0.45 * (shore.get(c, 99) - 1), FLOOR, -0.3)
