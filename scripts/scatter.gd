extends Node3D
## Trees, bushes, rocks and plants as MultiMeshes: one per model per chunk. A chunk owns whole hexes
## (by hex center), so refresh(c) rebuilds exactly one chunk. Each hex is seeded on its own, so its
## props don't change when another hex changes. No props in river channels.

const Hex = preload("res://scripts/hex.gd")
const Island = preload("res://scripts/island.gd")
const MapData = preload("res://scripts/map_data.gd")
const Assets = preload("res://scripts/assets.gd")
const T = Island.T
const S = MapData.Surface

const CHUNK := 4.0     # chunk cell size in world units
const SPREAD := 0.75   # props lie within this distance of the hex center
const MIN_H := 0.02    # no props below this ground height (shoreline)
const GROW_SECONDS := 0.35  # refresh(c, true): new plants grow in

const F := "forest/"
const N := "medieval/decoration/nature/"
## family -> [model paths under assets/kaykit/, size (largest side) in world units, casts shadow]
const FAMILY := {
	"tree": [[N + "tree_single_A", N + "tree_single_B", N + "tree_single_A", N + "tree_single_B",
		F + "Tree_4_A_Color1", F + "Tree_4_B_Color1", F + "Tree_2_A_Color1"], 0.36, true],  # mostly full pines, as in the approved render
	"bush": [[F + "Bush_1_A_Color1", F + "Bush_2_A_Color1", F + "Bush_4_A_Color1"], 0.1, true],
	"tuft": [[F + "Grass_1_A_Color1", F + "Grass_1_B_Color1", F + "Grass_2_A_Color1", F + "Grass_2_B_Color1"], 0.13, false],
	"rock": [[N + "rock_single_A", N + "rock_single_B", N + "rock_single_C", N + "rock_single_D", N + "rock_single_E"], 0.14, false],
	"stump": [[N + "tree_single_A_cut", N + "tree_single_B_cut"], 0.08, false],
	"lumber": [["medieval/decoration/props/resource_lumber"], 0.2, true],
	"plant": [[N + "waterplant_A", N + "waterplant_B", N + "waterplant_C", N + "waterlily_A"], 0.11, false],
}

var map: MapData
var terrain  # TerrainMesh
var rebuilds := {}  # chunk key -> rebuild count (test seam)
var sprouts := {}  # Vector2i -> Node3D: stand-ins growing in before the hex's chunk is rebuilt
var _chunk_hexes := {}  # chunk key -> Array[Vector2i]
var _chunk_nodes := {}  # chunk key -> Node3D


func build(m: MapData, tm) -> void:
	map = m
	terrain = tm
	for n in _chunk_nodes.values() + sprouts.values():
		n.free()
	_chunk_nodes.clear()
	sprouts.clear()
	_chunk_hexes.clear()
	rebuilds.clear()
	for c in map.terrain:
		_chunk_hexes.get_or_add(chunk_of(c), []).append(c)
	for k in _chunk_hexes:
		_build_chunk(k)


## With `animate`, hex c's new plants grow in as stand-ins (GROW_SECONDS); then its chunk is
## rebuilt and they go. Until then the chunk still shows c as it was. An instant refresh cancels them.
func refresh(c: Vector2i, animate := false) -> void:
	if sprouts.has(c):
		sprouts[c].free()  # its tween goes with it
		sprouts.erase(c)
	var k := chunk_of(c)
	if not _chunk_hexes.has(k):
		return
	var props := plan(map, terrain, c) if animate else []
	if props.is_empty():
		_build_chunk(k)
		return
	var holder := Node3D.new()
	holder.name = "Sprout_%d_%d" % [c.x, c.y]
	add_child(holder)
	sprouts[c] = holder
	var tw := holder.create_tween().set_parallel()
	for p in props:
		var mm := MultiMesh.new()  # one instance, so the plant keeps its colour jitter
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true  # before instance_count
		mm.mesh = Assets.model_mesh(p.model)
		mm.instance_count = 1
		mm.set_instance_color(0, p.color)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _casts_shadow(p.model) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.transform = p.xform
		var full := mmi.scale
		mmi.scale = full * 0.01
		holder.add_child(mmi)
		tw.tween_property(mmi, "scale", full, GROW_SECONDS).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(_sprouted.bind(c, holder))


func _sprouted(c: Vector2i, holder: Node3D) -> void:
	if sprouts.get(c) == holder:
		sprouts.erase(c)
		_build_chunk(chunk_of(c))
	holder.queue_free()


static func chunk_of(c: Vector2i) -> Vector2i:
	var p := Hex.to_world(c)
	return Vector2i(floori(p.x / CHUNK), floori(p.z / CHUNK))


## The props of hex c: [{model, xform, color}]. Deterministic per (map seed, c, map state of c).
static func plan(m: MapData, tm, c: Vector2i) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([m.seed, c.x, c.y])
	var center := Hex.to_world(c)
	var out := []
	for spec in _spec(m, c, rng):
		var fam: Array = FAMILY[spec[0]]
		for i in spec[1]:
			# draw every random value before any rejection, so a dropped prop doesn't shift the rest
			var a := rng.randf() * TAU
			var d := sqrt(rng.randf()) * SPREAD
			var model: String = fam[0][rng.randi() % fam[0].size()]
			var jit := rng.randf_range(0.85, 1.15)
			var yaw := rng.randi_range(0, 5) * PI / 3.0
			var j := 1.0 + rng.randf_range(-0.08, 0.08)
			var xz := Vector2(center.x + cos(a) * d, center.z + sin(a) * d)
			if tm.look_owner(xz) != c:
				continue  # would stand on a neighbor's drawn terrain
			var h: float = tm.height_at(xz)
			if h < MIN_H or (spec.size() > 2 and h > spec[2]) or tm.in_channel(xz):
				continue
			var box := Assets.model_mesh(model).get_aabb()
			var s: float = fam[1] / maxf(box.size.y, maxf(box.size.x, box.size.z)) * jit  # scaled to the family size
			var xf := Transform3D(Basis(Vector3.UP, yaw).scaled(Vector3.ONE * s), Vector3(xz.x, h - box.position.y * s - 0.01, xz.y))
			out.append({"model": model, "xform": xf, "color": Color(j, j, j)})
	return out


## [[family, count, optional max height], ...] for hex c.
static func _spec(m: MapData, c: Vector2i, rng: RandomNumberGenerator) -> Array:
	var t: int = m.terrain[c]
	var surf: int = m.surface.get(c, S.NATURAL)
	var imp = m.improvements.get(c)
	if imp != null:
		if imp.kind != MapData.Kind.LUMBER_CAMP:
			return []
		if imp.state == MapData.State.RUINED:
			return [["stump", rng.randi_range(3, 6)]]  # a ruined camp: stumps, no lumber pile
		surf = S.CLEARED  # a lumber camp keeps its stumps
	match surf:
		S.CLEARED:
			return [["stump", rng.randi_range(3, 6)], ["lumber", 1]]
		S.SCARRED:
			return [["stump", rng.randi_range(2, 4)], ["rock", rng.randi_range(2, 3)]]
		S.DIRT, S.FARMLAND:
			return []
	match t:
		T.FOREST:
			return [["tree", rng.randi_range(14, 20)], ["bush", rng.randi_range(2, 4)]]
		T.MEADOW:
			return [["tuft", rng.randi_range(4, 8)], ["bush", rng.randi_range(0, 2)], ["tree", 1 if rng.randf() < 0.35 else 0]]
		T.HILLS:
			return [["rock", rng.randi_range(1, 3)], ["bush", rng.randi_range(0, 2)]]
		T.MOUNTAIN:
			return [["rock", rng.randi_range(1, 2), 0.7]]  # lower slopes only
		T.BEACH:
			return [["rock", rng.randi_range(0, 2)]]
		T.MARSH:
			return [["plant", rng.randi_range(2, 4)]]
	return []


func _build_chunk(k: Vector2i) -> void:
	if _chunk_nodes.has(k):
		_chunk_nodes[k].free()
	var by_model := {}
	for c in _chunk_hexes[k]:
		if sprouts.has(c):
			continue  # its plants are still growing in as stand-ins; _sprouted adds them
		for p in plan(map, terrain, c):
			by_model.get_or_add(p.model, []).append(p)
	var node := Node3D.new()
	node.name = "Chunk_%d_%d" % [k.x, k.y]
	for model in by_model:
		var props: Array = by_model[model]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true  # before instance_count
		mm.mesh = Assets.model_mesh(model)
		mm.instance_count = props.size()
		for i in props.size():
			mm.set_instance_transform(i, props[i].xform)
			mm.set_instance_color(i, props[i].color)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if _casts_shadow(model) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(mmi)
	add_child(node)
	_chunk_nodes[k] = node
	rebuilds[k] = rebuilds.get(k, 0) + 1


static func _casts_shadow(model: String) -> bool:
	for fam in FAMILY.values():
		if model in fam[0]:
			return fam[2]
	return false
