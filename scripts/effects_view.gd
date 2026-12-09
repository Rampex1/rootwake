extends Node3D
## Short effects for a card play: motes, ripples, dust, leaves, fog, water and floating numbers.
## View only: `plan` (pure, tested) says what a play shows; `play` draws one entry. Every part frees
## itself when its tween ends, so nothing outlives ~2 s and a tween skip finishes them all.

const Hex = preload("res://scripts/hex.gd")
const Rules = preload("res://scripts/rules.gd")
const GameState = preload("res://scripts/game_state.gd")

const GOLD := Color("ffd34d")
const RED := Color("ff6a5a")
const GREEN := Color("8fe07a")
const MIST := Color("e8eef5")
const TEXT_SECONDS := 1.4
const SHAKE := 0.06  # camera offset at the start of a shake (world units at the focus)

var cam: Camera3D  # shaken by Tremor (set by main; may be null)
var _puff: GradientTexture2D
var _balls := {}  # [color, size] -> SphereMesh with its material, shared by every burst of that look
var _shake: Tween


## What one play shows, in order: the card's effect, then each town's loss. Entries:
## {kind: motes|ring|tremor|sprout|mist|flood|text, hex, hexes, text, color}. `before` is the state
## before the play (a clone), `after` the state after it; neither is changed.
static func plan(before: GameState, after: GameState, action: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var c: Variant = action.get("target")
	if action.get("type") == "growth":
		var roots: Array = after.roots.keys()
		roots.sort()
		var first: Variant = roots[0] if not roots.is_empty() else null
		match action.get("option"):
			"gather":
				out.append(_e("motes", null, roots, "", GOLD))
				out.append(_e("text", first, [], "+%d energy" % Rules.GATHER_ENERGY, GOLD))
			"awaken":
				out.append(_e("motes", null, roots, "", GOLD))
				out.append(_e("text", first, [], "+%d energy" % Rules.AWAKEN_ENERGY, GOLD))
				out.append(_e("text", first, [], "%s awakens" % before.draft[0].capitalize(), GOLD))
			"spread":
				out.append(_e("ring", c, [], "", GREEN))
		return out
	match action.get("id"):
		"tremor":
			out.append(_e("tremor", c, [], "", RED))
		"overgrow":
			out.append(_e("sprout", c, [], "", GREEN))
		"mist":
			out.append(_e("mist", c, [], "", MIST))
			out.append(_e("text", c, [], "loses its way", MIST))
		"flood":
			var hexes: Array = ([c] + Hex.neighbors(c)).filter(func(h): return after.map.terrain.has(h))
			hexes.sort()
			out.append(_e("flood", c, hexes, "", Color("5aa9e6")))
	for t in after.towns:
		if t.id >= before.towns.size():
			continue
		var was: Dictionary = before.towns[t.id]
		if was.resolve > t.resolve:
			out.append(_e("text", t.home, [], "−%d" % (was.resolve - t.resolve), RED))
		if was.alive and not t.alive:
			out.append(_e("text", t.home, [], "Town %d leaves!" % t.id, RED))
	return out


static func _e(kind: String, hex: Variant, hexes: Array, text: String, color: Color) -> Dictionary:
	return {"kind": kind, "hex": hex, "hexes": hexes, "text": text, "color": color}


## The ground under hex c's centre, lifted.
static func ground(terrain, c: Vector2i, lift := 0.0) -> Vector3:
	var p := Hex.to_world(c)
	return Vector3(p.x, terrain.height_at(Vector2(p.x, p.z)) + lift, p.z)


## Draws one plan entry. `reduced`: no camera shake.
func play(e: Dictionary, terrain, reduced: bool) -> void:
	match e.kind:
		"motes":
			for h in e.hexes:
				_burst(ground(terrain, h, 0.1), e.color, 14, 1.1, Vector3.UP, 25.0, Vector2(0.6, 1.2), -0.3, 0.035)
		"ring":
			_ripple(ground(terrain, e.hex, 0.08), e.color)
		"tremor":
			_burst(ground(terrain, e.hex, 0.05), Color("efe6d4"), 56, 1.0, Vector3.UP, 70.0, Vector2(0.9, 1.8), -3.0, 0.1, 0.45)
			if cam != null and not reduced:
				shake(cam)
		"sprout":
			_burst(ground(terrain, e.hex, 0.1), Color("d8f59a"), 36, 1.1, Vector3.UP, 45.0, Vector2(0.9, 1.7), -2.0, 0.065, 0.3)
		"mist":
			_fog(ground(terrain, e.hex, 0.35))
		"flood":
			for h in e.hexes:  # water lies on flat land, not on slopes or the sea
				var at := ground(terrain, h)
				if at.y > 0.02 and not _steep(terrain, at):
					_water(at)
			_burst(ground(terrain, e.hex, 0.1), Color("9fd0f5"), 36, 0.9, Vector3.UP, 50.0, Vector2(1.2, 2.2), -4.0, 0.05, 0.4)
		"text":
			_text(ground(terrain, e.hex, 0.9), e.hex, e.text, e.color)


## A short decaying wobble of the camera's offsets, ending at exactly 0.
func shake(c: Camera3D) -> void:
	if _shake != null:
		_shake.kill()
	var tw := c.create_tween()
	_shake = tw
	tw.tween_method(func(t: float):
		c.h_offset = SHAKE * (1.0 - t) * sin(t * 42.0)
		c.v_offset = SHAKE * 0.6 * (1.0 - t) * cos(t * 33.0), 0.0, 1.0, 0.35)
	tw.tween_callback(func():
		c.h_offset = 0.0
		c.v_offset = 0.0)


## Stops every effect at once (a new game): nothing lingers over the new board.
func clear() -> void:
	if _shake != null:
		_shake.kill()
		_shake = null
	if cam != null:
		cam.h_offset = 0.0
		cam.v_offset = 0.0
	for n in get_children():
		n.free()


## A one-shot burst of small glowing balls.
func _burst(at: Vector3, color: Color, amount: int, life: float, dir: Vector3, spread: float,
		speed: Vector2, gravity: float, size: float, ring := 0.0) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = amount
	p.lifetime = life
	p.explosiveness = 0.85
	p.direction = dir
	p.spread = spread
	p.initial_velocity_min = speed.x
	p.initial_velocity_max = speed.y
	p.gravity = Vector3(0, gravity, 0)
	p.damping_min = 0.5
	p.damping_max = 1.5
	if ring > 0.0:
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
		p.emission_ring_axis = Vector3.UP
		p.emission_ring_radius = ring
		p.emission_ring_inner_radius = ring * 0.6
		p.emission_ring_height = 0.0
	var key := [color, size]
	if not _balls.has(key):
		var mesh := SphereMesh.new()
		mesh.radius = size
		mesh.height = size * 2.0
		mesh.radial_segments = 6
		mesh.rings = 3
		mesh.material = _flat(color)
		_balls[key] = mesh
	p.mesh = _balls[key]
	var fade := Gradient.new()
	fade.set_color(0, color)
	fade.set_color(1, Color(color, 0.0))
	p.color_ramp = fade
	p.position = at
	add_child(p)
	p.emitting = true
	_free_after(p, life + 0.2)


## A ring that widens and fades.
func _ripple(at: Vector3, color: Color) -> void:
	var mi := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = 0.5
	t.outer_radius = 0.6
	t.rings = 32
	var mat := _flat(color)
	t.material = mat
	mi.mesh = t
	mi.position = at
	mi.scale = Vector3.ONE * 0.3
	add_child(mi)
	var tw := mi.create_tween().set_parallel()
	tw.tween_property(mi, "scale", Vector3.ONE * 1.6, 0.8).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.8).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(mi.queue_free)


## Soft fog puffs that gather over a hex, drift, and thin out (~2 s).
func _fog(at: Vector3) -> void:
	if _puff == null:
		_puff = GradientTexture2D.new()
		_puff.fill = GradientTexture2D.FILL_RADIAL
		_puff.fill_from = Vector2(0.5, 0.5)
		_puff.fill_to = Vector2(1.0, 0.5)
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 0.9))
		g.set_color(1, Color(1, 1, 1, 0.0))
		_puff.gradient = g
	var holder := Node3D.new()
	holder.position = at
	add_child(holder)
	var tw := holder.create_tween().set_parallel()
	for i in 10:
		var s := Sprite3D.new()
		s.texture = _puff
		s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		s.shaded = false
		s.pixel_size = 0.022  # 64 px puff ≈ 1.4 units
		s.modulate = Color(MIST, 0.0)
		var a := TAU * i / 10.0
		var r := 0.2 if i % 2 == 0 else 0.55
		s.position = Vector3(cos(a) * r, 0.08 * (i % 3), sin(a) * r)
		holder.add_child(s)
		var drift := Vector3(cos(a + 1.3), 0.1, sin(a + 1.3)) * 0.35
		tw.tween_property(s, "modulate:a", 0.75, 0.5).set_delay(i * 0.05)
		tw.tween_property(s, "position", s.position + drift, 2.0).set_trans(Tween.TRANS_SINE)
		tw.tween_property(s, "modulate:a", 0.0, 0.6).set_delay(1.5)
	tw.chain().tween_callback(holder.queue_free)


## A hexagon of water on one hex that rises, holds and drains.
func _water(at: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var disc := CylinderMesh.new()  # 6 segments with a corner on +Z: a pointy-top hex
	disc.top_radius = Hex.SIZE * 0.97
	disc.bottom_radius = Hex.SIZE * 0.97
	disc.height = 0.04
	disc.radial_segments = 6
	disc.rings = 1
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.3, 0.55, 0.8, 0.6)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.1
	mat.metallic_specular = 0.8
	disc.material = mat
	mi.mesh = disc
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = at - Vector3(0, 0.1, 0)
	add_child(mi)
	var tw := mi.create_tween()
	tw.tween_property(mi, "position:y", at.y + 0.14, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.35)
	tw.tween_property(mi, "position:y", at.y - 0.1, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, 0.55)
	tw.tween_callback(mi.queue_free)


## A word or number that floats up and fades; stacked under earlier ones on the same hex.
func _text(at: Vector3, hex: Variant, text: String, color: Color) -> void:
	var stacked := get_children().filter(func(n): return n is Label3D and n.get_meta("hex", null) == hex).size()
	var l := Label3D.new()
	l.text = text
	l.modulate = color
	l.font_size = 34
	l.outline_size = 12
	l.fixed_size = true
	l.pixel_size = 0.0007
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.render_priority = 2
	l.offset = Vector2(0, -44 * stacked)
	l.set_meta("hex", hex)
	l.position = at
	add_child(l)
	var tw := l.create_tween().set_parallel()
	tw.tween_property(l, "position:y", at.y + 0.7, TEXT_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.5).set_delay(TEXT_SECONDS - 0.5)
	tw.chain().tween_callback(l.queue_free)


## The ground around `at` rises or falls more than 0.25 within 0.6 of it.
static func _steep(terrain, at: Vector3) -> bool:
	for i in 6:
		var d := Vector2.from_angle(TAU * i / 6.0) * 0.6
		if absf(terrain.height_at(Vector2(at.x, at.z) + d) - at.y) > 0.25:
			return true
	return false


func _free_after(n: Node, seconds: float) -> void:
	var tw := n.create_tween()
	tw.tween_interval(seconds)
	tw.tween_callback(n.queue_free)


static func _flat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	m.vertex_color_use_as_albedo = true  # the particles' colour ramp
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m
