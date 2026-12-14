extends Node3D
## What a play leaves behind for a while: Mist's fog over its town until the towns act; Flood's
## water, Tremor's cracks and rubble, Rockslide's rubble and Overgrow's vines until the settlers' turn ends;
## Thicket's brambles while the thicket holds. Game
## information, not animation: `present` is given what lingers now (`EffectsView.linger`) and fades things in or out to match, so undo, a
## load and every settler step stay right. Nothing here ends on its own, and a tween skip only
## finishes a fade. View only. Parts: "fog" / "flood" / "tremor" / "overgrow" / "rockslide" / "thicket" with meta "hex".

const Hex = preload("res://scripts/hex.gd")
const EffectsView = preload("res://scripts/effects_view.gd")
const FOG := preload("res://shaders/fog.gdshader")
const FLOOD := preload("res://shaders/flood.gdshader")
const FX_SHAPE := preload("res://shaders/fx_shape.gdshader")
const TENDRIL := preload("res://shaders/tendril.gdshader")
const FOG_TINT := Color(0.9, 0.93, 0.97, 0.85)
const FOG_HOLD := 0.35  # once the fog has rolled in it thins to this, so the town shows through
const COOLED := Color(0.62, 0.3, 0.14, 0.75)  # a cracked hex's fissures once the glow has gone
const CRACKS_AFTER := 0.6  # the effect's molten cracks start to cool then...
const VINES_AFTER := 1.3  # ...and its vines start to fade: the lingering ones take over
const IN_SECONDS := 0.5
const OUT_SECONDS := 0.8
const RINGS := 4  # a flood hex's subdivisions from its centre to its corners

var _fog := {}  # town hex -> holder
var _flood := {}  # flood target hex -> sheet
var _marks := {"tremor": {}, "overgrow": {}, "rockslide": {}, "thicket": {}}  # hex -> holder
var _fog_mat := ShaderMaterial.new()  # the wisps (billboards)
var _bed_mat := ShaderMaterial.new()  # the layer on the ground
var _flood_mat := ShaderMaterial.new()
var _bed := PlaneMesh.new()  # shared by every fog
var _quads := {}  # size -> QuadMesh, shared
var _crack_mat := ShaderMaterial.new()
var _bud_mat := ShaderMaterial.new()
var _cracks := {}  # length -> PlaneMesh


func _init() -> void:
	_fog_mat.shader = FOG
	_fog_mat.set_shader_parameter("noise", EffectsView.noise())
	_bed_mat.shader = FOG
	_bed_mat.set_shader_parameter("noise", EffectsView.noise())
	_bed_mat.set_shader_parameter("billboard", false)
	_bed_mat.set_shader_parameter("soft", 0.15)  # it lies just over the ground: fade only at contact
	_bed.size = Vector2(2.6, 2.6)
	_flood_mat.shader = FLOOD
	_flood_mat.set_shader_parameter("noise", EffectsView.noise())
	_flood_mat.set_shader_parameter("ripples", EffectsView.noise(true))
	_crack_mat.shader = FX_SHAPE
	_crack_mat.set_shader_parameter("shape", EffectsView.CRACK)
	_crack_mat.set_shader_parameter("billboard", false)
	_bud_mat.shader = FX_SHAPE
	_bud_mat.set_shader_parameter("shape", EffectsView.GLOW)


## Shows exactly what `d` ({mist: [hex], flood: [{hex, hexes}], tremor: [hex], overgrow: [hex], rockslide: [hex], thicket: [hex]})
## says lingers: what's new fades or rises in, what's gone lifts or drains away. `reduced`: it all holds still.
func present(d: Dictionary, terrain, reduced: bool) -> void:
	var speed := 0.0 if reduced else 1.0
	_fog_mat.set_shader_parameter("speed", speed)
	_bed_mat.set_shader_parameter("speed", speed)
	_flood_mat.set_shader_parameter("speed", speed)
	var mist := {}
	for h in d.get("mist", []):
		mist[h] = true
	var flood := {}
	for f in d.get("flood", []):
		flood[f.hex] = f
	for h in _fog.keys():
		if not mist.has(h):
			_lift(_fog[h])
			_fog.erase(h)
	for h in _flood.keys():
		if not flood.has(h):
			_drain(_flood[h])
			_flood.erase(h)
	for h in mist:
		if not _fog.has(h):
			_fog[h] = _make_fog(terrain, h)
	for h in flood:
		if not _flood.has(h):
			_flood[h] = _make_flood(terrain, flood[h])
	for kind in _marks:
		var now: Array = d.get(kind, [])
		var shown: Dictionary = _marks[kind]
		for h in shown.keys():
			if not h in now:
				_lift(shown[h], false)
				shown.erase(h)
		for h in now:
			if not shown.has(h):
				match kind:
					"tremor": shown[h] = _make_tremor(terrain, h)
					"overgrow": shown[h] = _make_vines(terrain, h, "overgrow", Color("4f8a34"), Color("c8f08a"), [Color("f6a8c8"), Color("fff1f6")])
					"thicket": shown[h] = _make_vines(terrain, h, "thicket", Color("3a2a1e"), Color("8a6a4a"), [Color("6a1c38"), Color("2a1c14")])
					"rockslide": shown[h] = _make_rubble(terrain, h)


## Everything goes at once (a new game).
func clear() -> void:
	for n in get_children():
		n.free()
	_fog.clear()
	_flood.clear()
	for kind in _marks:
		_marks[kind].clear()


## Fog over a town: billboards of drifting wisps in two rings and a low layer over the ground.
func _make_fog(terrain, h: Vector2i) -> Node3D:
	var holder := Node3D.new()
	holder.position = EffectsView.ground(terrain, h, 0.0)
	holder.set_meta("part", "fog")
	holder.set_meta("hex", h)
	add_child(holder)
	var bed := MeshInstance3D.new()  # the layer lying on the ground
	bed.mesh = _bed
	bed.material_override = _bed_mat
	bed.position.y = 0.18
	holder.add_child(bed)
	for i in 10:
		var q := MeshInstance3D.new()
		var big := i % 2 == 0
		var size := 1.5 if big else 1.1
		if not _quads.has(size):
			_quads[size] = QuadMesh.new()
			_quads[size].size = Vector2.ONE * size
		q.mesh = _quads[size]
		q.material_override = _fog_mat
		q.extra_cull_margin = 1.0  # it faces the camera: its flat box understates it
		var a := TAU * i / 10.0 + (0.3 if big else 0.0)
		var r := 0.62 if big else 0.28
		q.position = Vector3(cos(a) * r, 0.32 + 0.12 * (i % 3), sin(a) * r)
		q.set_meta("inner", not big)
		holder.add_child(q)
	var seed := 0.0
	for q in holder.get_children():
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var tint := FOG_TINT
		if q.get_meta("inner", false):
			tint.a *= 0.5  # thinner over the town itself
		q.set_instance_shader_parameter("tint", tint)
		q.set_instance_shader_parameter("seed", seed)
		q.set_instance_shader_parameter("fade", 0.0)
		seed += 1.7
	var tw := _level(holder, "fade", 0.0, 1.0, IN_SECONDS)  # thick while it rolls in...
	tw.tween_interval(0.6)
	tw.tween_method(_set_level.bind(holder, "fade"), 1.0, FOG_HOLD, 1.2).set_trans(Tween.TRANS_SINE)  # ...then thins
	return holder


## Tremor's mark on hex h: the cracks, cooled to dark fissures with a faint ember, and the rocks
## at rest where the effect threw them. It comes in as the effect's own cracks and rocks go.
func _make_tremor(terrain, h: Vector2i) -> Node3D:
	var holder := _holder("tremor", h)
	_add_cracks(terrain, h, holder)
	_add_rocks(terrain, h, holder)
	_rise(holder, CRACKS_AFTER, 0.7)
	return holder


## Rockslide's mark on hex h: the fallen rocks, at rest.
func _make_rubble(terrain, h: Vector2i) -> Node3D:
	var holder := _holder("rockslide", h)
	_add_rocks(terrain, h, holder)
	_rise(holder, CRACKS_AFTER, 0.7)
	return holder


func _add_cracks(terrain, h: Vector2i, holder: Node3D) -> void:
	for cs in EffectsView.crack_segments(terrain, h):
		if not _cracks.has(cs.length):
			_cracks[cs.length] = PlaneMesh.new()
			_cracks[cs.length].size = Vector2(0.14, cs.length)
		var mi := MeshInstance3D.new()
		mi.mesh = _cracks[cs.length]
		mi.material_override = _crack_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.transform = cs.transform
		mi.set_instance_shader_parameter("tint", COOLED)
		mi.set_instance_shader_parameter("fade", 0.0)
		holder.add_child(mi)


func _add_rocks(terrain, h: Vector2i, holder: Node3D) -> void:
	for i in 7:
		var r := EffectsView.rock(terrain, h, i)
		var mi := MeshInstance3D.new()
		mi.mesh = r.mesh
		mi.position = r.end
		mi.rotation = r.spin * 1.3
		mi.scale = Vector3.ZERO
		mi.set_meta("size", r.size)  # rocks grow into place as the thrown ones sink away
		holder.add_child(mi)


## Overgrow's (and Thicket's brambles') mark on hex h: the four vines, grown, a bud at each tip. They take over as the
## effect's vines start to fade.
func _make_vines(terrain, h: Vector2i, part: String, skin: Color, vein: Color, buds: Array) -> Node3D:
	var holder := _holder(part, h)
	var mat := ShaderMaterial.new()  # one per holder: it fades on its own
	mat.shader = TENDRIL
	mat.set_shader_parameter("skin", skin)
	mat.set_shader_parameter("vein", vein)
	mat.set_shader_parameter("glow", 0.25)  # as the effect's vines, so the handoff doesn't show
	mat.set_shader_parameter("grow", 1.0)
	mat.set_shader_parameter("fade", 0.0)
	mat.set_shader_parameter("noise", EffectsView.noise())
	holder.set_meta("mat", mat)
	var at := EffectsView.ground(terrain, h, 0.02)
	if not _quads.has(0.16):
		_quads[0.16] = QuadMesh.new()
		_quads[0.16].size = Vector2.ONE * 0.16
	for k in 4:
		var mi := MeshInstance3D.new()
		mi.mesh = EffectsView.vine_mesh(k)
		mi.material_override = mat
		mi.position = at
		holder.add_child(mi)
		var bud := MeshInstance3D.new()
		bud.mesh = _quads[0.16]
		bud.material_override = _bud_mat
		bud.position = at + EffectsView.vine_points(k)[-1]
		bud.set_instance_shader_parameter("tint", buds[k % 2])
		bud.set_instance_shader_parameter("fade", 0.0)
		holder.add_child(bud)
	_rise(holder, VINES_AFTER, 0.05)  # at once: two dithered fades of one shape would leave holes
	return holder


func _holder(part: String, h: Vector2i) -> Node3D:
	var holder := Node3D.new()
	holder.set_meta("part", part)
	holder.set_meta("hex", h)
	add_child(holder)
	return holder


## A mark's fade-in after `delay` (when the effect's own pieces begin to go).
func _rise(holder: Node3D, delay: float, seconds: float) -> void:
	for q in holder.get_children():
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_set_level(0.0, holder, "fade")
	_level(holder, "fade", 0.0, 1.0, seconds, delay)


## The water over a flood's hexes (flat land only): one sheet following the ground, fading out at
## the flood's outer edge, rising from the centre out.
func _make_flood(terrain, f: Dictionary) -> MeshInstance3D:
	var wet: Array = []
	for h in f.hexes:
		var at := EffectsView.ground(terrain, h)
		if at.y > 0.02 and not EffectsView._steep(terrain, at):
			wet.append(h)
	var mi := MeshInstance3D.new()
	mi.mesh = _sheet(terrain, wet, f.hex)
	mi.material_override = _flood_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta("part", "flood")
	mi.set_meta("hex", f.hex)
	add_child(mi)
	_level(mi, "fill", 0.0, 1.0, IN_SECONDS * 2.0)  # water takes longer to rise than fog to gather
	return mi


## A mesh over hexes `wet`: each hex RINGS rings of points from its centre out, 0.05 over the
## ground, points shared between triangles and between hexes. Vertex alpha is how far inside the
## flood a point is (0 on an edge with no water beyond); UV2.x its distance from c.
static func _sheet(terrain, wet: Array, c: Vector2i) -> ArrayMesh:
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var uv2 := PackedVector2Array()
	var idx := PackedInt32Array()
	var seen := {}  # a point (in mm) -> its vertex
	var centre := Hex.to_world(c)
	var reach := Hex.SIZE * sqrt(3.0) * 1.5
	for h in wet:
		var o := Hex.to_world(h)
		var open: Array = []  # [midpoint, outward direction] of the edges with no water beyond
		for n in Hex.neighbors(h):
			if not n in wet:
				var on := Hex.to_world(n)
				open.append([(o + on) / 2.0, (on - o).normalized()])
		var rings: Array = []  # rings[k]: the 6k vertices of ring k (1 for the centre), round the hex
		for k in RINGS + 1:
			var row := PackedInt32Array()
			for s in (6 if k > 0 else 1):
				var ca := o.lerp(o + _corner(s), float(k) / RINGS)
				var cb := o.lerp(o + _corner(s + 1), float(k) / RINGS)
				for j in maxi(k, 1):
					var p := ca.lerp(cb, float(j) / k) if k > 0 else o
					var key := Vector2i(roundi(p.x * 1000.0), roundi(p.z * 1000.0))
					if not seen.has(key):
						var inside := 1.0
						for e in open:
							inside = minf(inside, clampf(-(p - e[0]).dot(e[1]) / 0.7, 0.0, 1.0))
						seen[key] = verts.size()
						verts.append(Vector3(p.x, terrain.height_at(Vector2(p.x, p.z)) + 0.05, p.z))
						cols.append(Color(1, 1, 1, inside))
						uv2.append(Vector2(clampf(Vector2(p.x - centre.x, p.z - centre.z).length() / reach, 0.0, 1.0), 0.0))
					row.append(seen[key])
			rings.append(row)
		for k in RINGS:  # between ring k and ring k + 1, sector by sector
			var inner: PackedInt32Array = rings[k]
			var outer: PackedInt32Array = rings[k + 1]
			for s in 6:
				for j in k + 1:
					var a := inner[(s * k + j) % inner.size()]
					idx.append_array([a, outer[s * (k + 1) + j], outer[(s * (k + 1) + j + 1) % outer.size()]])
					if j < k:
						idx.append_array([a, outer[(s * (k + 1) + j + 1) % outer.size()], inner[(s * k + j + 1) % inner.size()]])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_INDEX] = idx
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	normals.fill(Vector3.UP)  # the water lies level enough for its ripples to carry the light
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Corner i of a pointy-top hex around its centre (0 = north, clockwise seen from above).
static func _corner(i: int) -> Vector3:
	return Vector3(sin(TAU * i / 6.0), 0.0, -cos(TAU * i / 6.0)) * Hex.SIZE


## Fades a fog (rising as it goes, `up`) or a mark out, then frees it.
func _lift(holder: Node3D, up := true) -> void:
	holder.set_meta("out", true)
	var tw := _level(holder, "fade", holder.get_meta("level", 1.0), 0.0, OUT_SECONDS)
	if up:
		tw.parallel().tween_property(holder, "position:y", holder.position.y + 0.5, OUT_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_callback(holder.queue_free)


func _drain(mi: MeshInstance3D) -> void:
	var tw := _level(mi, "fill", mi.get_meta("level", 1.0), 0.0, OUT_SECONDS)
	tw.tween_callback(mi.queue_free)


## Tweens instance parameter `param` (the fog's or a mark's "fade" on every child of a holder, or
## the water's "fill") from a to b, replacing any tween still running, so a fade-out picks up where a
## fade-in stopped; the level so far is kept in meta "level". Returns the tween.
func _level(n: Node3D, param: String, a: float, b: float, seconds: float, delay := 0.0) -> Tween:
	if n.has_meta("tween"):
		(n.get_meta("tween") as Tween).kill()
	var tw := n.create_tween()
	n.set_meta("tween", tw)
	tw.tween_method(_set_level.bind(n, param), a, b, seconds).set_trans(Tween.TRANS_SINE).set_delay(delay)
	return tw


func _set_level(v: float, n: Node3D, param: String) -> void:
	n.set_meta("level", v)
	if n is GeometryInstance3D:
		n.set_instance_shader_parameter(param, v)
	if n.has_meta("mat"):  # the vines share one material
		(n.get_meta("mat") as ShaderMaterial).set_shader_parameter(param, v)
	for q in n.get_children():
		if q.has_meta("size"):  # a rock: it grows into place at the end of the fade-in
			q.scale = Vector3.ONE * q.get_meta("size") * (v if n.has_meta("out") else smoothstep(0.75, 1.0, v))  # going: over the whole fade
		else:
			q.set_instance_shader_parameter(param, v)
