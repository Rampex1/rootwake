extends Node3D
## Villages, farms and lumber camps: one Node3D per improved hex, KayKit models in fixed slots
## (rotated by the improvement's turn). A slot that would stand on a neighbor's drawn terrain,
## at the shoreline or by a river is pulled halfway to the center, else dropped. The main slot
## (index 0, the center) always shows. Buildings sit at the lowest of their 4 footprint corners.

const Hex = preload("res://scripts/hex.gd")
const MapData = preload("res://scripts/map_data.gd")
const Assets = preload("res://scripts/assets.gd")
const K = MapData.Kind
const S = MapData.State

const GROW_SECONDS := 0.35  # refresh(c, true): buildings grow in / shrink away
const SCALE := 0.4       # a house is ~18% of a hex across
const MIN_H := 0.05      # no footprint corner below this (shoreline)
const RIVER_GAP := 0.4   # no footprint corner this close to a river edge
const R := "medieval/buildings/red/building_"
const N := "medieval/buildings/neutral/"
const P := "medieval/decoration/props/"

## kind -> state -> slots [model or [choices], offset from center (hex-local), yaw degrees]
const LAYOUT := {
	K.VILLAGE: {
		S.COMPLETE: [[[R + "market_red", R + "tavern_red"], Vector2(0, 0), 0], [R + "home_A_red", Vector2(0.5, -0.22), 30],
			[R + "home_B_red", Vector2(-0.48, -0.25), -20], [R + "well_red", Vector2(-0.1, 0.5), 0], [P + "flag_red", Vector2(0.4, 0.34), 0]],
		S.BUILDING: [[[N + "building_scaffolding", N + "building_stage_A", N + "building_stage_B", N + "building_stage_C"], Vector2(0, 0), 0],
			[P + "tent", Vector2(0.45, 0.2), 20], [P + "crate_A_big", Vector2(-0.42, 0.25), 0]],
		S.RUINED: [[N + "building_destroyed", Vector2(0, 0), 0]],
	},
	K.FARM: {
		S.COMPLETE: [[P + "wheelbarrow", Vector2(0, 0), 40], [N + "fence_wood_straight", Vector2(0.42, -0.1), 0],
			[N + "fence_wood_straight", Vector2(-0.42, 0.1), 0], [P + "sack", Vector2(0.15, 0.4), 0]],
		S.BUILDING: [[N + "building_stage_A", Vector2(0, 0), 0], [P + "sack", Vector2(0.4, 0.2), 0]],
		S.RUINED: [[N + "building_destroyed", Vector2(0, 0), 0]],
	},
	K.LUMBER_CAMP: {
		S.COMPLETE: [[R + "lumbermill_red", Vector2(0, 0), 0], [P + "resource_lumber", Vector2(0.45, 0.25), 30],
			[P + "wheelbarrow", Vector2(-0.42, 0.3), -30]],
		S.BUILDING: [[N + "building_stage_B", Vector2(0, 0), 0]],
		S.RUINED: [[N + "building_destroyed", Vector2(0, 0), 0]],
	},
}
const WINDMILL := R + "windmill_red"  # replaces the main slot of each village's first farm

var map: MapData
var terrain  # TerrainMesh
var nodes := {}  # Vector2i -> Node3D (test seam)


func build(m: MapData, tm) -> void:
	map = m
	terrain = tm
	for n in nodes.values():
		n.free()
	nodes.clear()
	for c in map.improvements:
		_spawn(c)


## Respawn hex c's improvement after game code changed it (or remove it).
## With `animate`, the old buildings shrink away and the new ones grow in (GROW_SECONDS).
func refresh(c: Vector2i, animate := false) -> void:
	if nodes.has(c):
		var old: Node3D = nodes[c]
		nodes.erase(c)
		if animate:
			var tw := old.create_tween()
			tw.tween_method(_scale_about.bind(old, _pivot(old)), 1.0, 0.01, GROW_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
			tw.tween_callback(old.queue_free)
		else:
			old.free()
	if map.improvements.has(c):
		_spawn(c)
		if animate:
			var n: Node3D = nodes[c]
			var at := _pivot(n)
			_scale_about(0.01, n, at)
			n.create_tween().tween_method(_scale_about.bind(n, at), 0.01, 1.0, GROW_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Tremor: hex c's buildings hop up and land back exactly where they were.
func jolt(c: Vector2i) -> void:
	var n: Node3D = nodes.get(c)
	if n == null:
		return
	var y := n.position.y
	var tw := n.create_tween()
	tw.tween_property(n, "position:y", y + 0.08, 0.07).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(n, "position:y", y, 0.25).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)


## Scales node by k about the point `at` (its children keep their place() transforms).
static func _scale_about(k: float, node: Node3D, at: Vector3) -> void:
	node.transform = Transform3D(Basis.from_scale(Vector3.ONE * k), at * (1.0 - k))


## Where a hex's buildings grow from: the lowest building origin, under the middle of them.
static func _pivot(node: Node3D) -> Vector3:
	if node.get_child_count() == 0:
		return Vector3.ZERO
	var sum := Vector3.ZERO
	var low := INF
	for ch in node.get_children():
		sum += ch.position
		low = minf(low, ch.position.y)
	var at := sum / node.get_child_count()
	at.y = low
	return at


## The models of hex c's improvement: [{model, xform}]. Pure (tested).
static func place(m: MapData, tm, c: Vector2i) -> Array:
	var imp = m.improvements.get(c)
	if imp == null:
		return []
	var out := []
	var center := Hex.to_world(c)
	var turn := deg_to_rad(imp.turn * 60.0)
	var slots: Array = LAYOUT[imp.kind][imp.state]
	for i in slots.size():
		var model = slots[i][0]
		if model is Array:
			model = model[hash([m.seed, c.x, c.y]) % model.size()]
		if i == 0 and imp.kind == K.FARM and imp.state == S.COMPLETE and _first_farm(m, c):
			model = WINDMILL
		var yaw := turn + deg_to_rad(slots[i][2])
		var box := Assets.model_mesh(model).get_aabb()
		var off: Vector2 = slots[i][1].rotated(-turn)
		var p := Vector2(center.x, center.z) + off
		var corners := _footprint(box, yaw, p)
		if i > 0 and not _fits(m, tm, c, corners):
			p = Vector2(center.x, center.z) + off * 0.5
			corners = _footprint(box, yaw, p)
			if not _fits(m, tm, c, corners):
				continue
		var y := INF
		for q in corners:
			y = minf(y, tm.height_at(q))
		var basis := Basis(Vector3.UP, yaw).scaled(Vector3.ONE * SCALE)
		var mid := box.get_center()
		var origin := Vector3(p.x, y, p.y) - basis * Vector3(mid.x, box.position.y, mid.z)  # footprint centered on the slot
		out.append({"model": model, "xform": Transform3D(basis, origin), "corners": corners})
	return out


## The 4 corners (xz) of a model's footprint at slot p.
static func _footprint(box: AABB, yaw: float, p: Vector2) -> Array:
	var h := Vector2(box.size.x, box.size.z) * 0.5 * SCALE
	var out := []
	for s in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		out.append(p + (h * s).rotated(-yaw))
	return out


static func _fits(m: MapData, tm, c: Vector2i, corners: Array) -> bool:
	for q in corners:
		if tm.look_owner(q) != c or tm.height_at(q) < MIN_H or river_distance(m, c, q) < RIVER_GAP:
			return false
	return true


## Distance from xz point q to the nearest river edge of hex c (INF if none).
static func river_distance(m: MapData, c: Vector2i, q: Vector2) -> float:
	var best := INF
	var a := Hex.to_world(c)
	for d in 6:
		if m.rivers.edges.has(Hex.edge(c, d)):
			var b := Hex.to_world(c + Hex.DIRS[d])
			var mid := Vector2(a.x + b.x, a.z + b.z) * 0.5
			var along := Vector2(b.z - a.z, a.x - b.x).normalized() * Hex.SIZE * 0.5  # edge direction, half length
			best = minf(best, Geometry2D.get_closest_point_to_segment(q, mid - along, mid + along).distance_to(q))
	return best


## Is farm c the first (lowest (q, r)) complete farm next to some complete village?
static func _first_farm(m: MapData, c: Vector2i) -> bool:
	for v in Hex.neighbors(c):
		var imp = m.improvements.get(v)
		if imp != null and imp.kind == K.VILLAGE and imp.state == S.COMPLETE:
			var farms := Hex.neighbors(v).filter(func(n):
				var f = m.improvements.get(n)
				return f != null and f.kind == K.FARM and f.state == S.COMPLETE)
			farms.sort_custom(func(a, b): return a.x < b.x or (a.x == b.x and a.y < b.y))
			return farms[0] == c
	return false


func _spawn(c: Vector2i) -> void:
	var node := Node3D.new()
	node.name = "Improvement_%d_%d" % [c.x, c.y]
	for p in place(map, terrain, c):
		var mi := MeshInstance3D.new()
		mi.mesh = Assets.model_mesh(p.model)
		mi.transform = p.xform
		node.add_child(mi)
	add_child(node)
	nodes[c] = node
