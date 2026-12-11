extends Node3D
## Effects for a card play: a flash of the element's light, then the card's own story (motes rising
## from the roots, a root growing to a new hex, a shockwave with glowing cracks, vines that bloom,
## rolling fog, water spreading hex by hex) and floating numbers.
## View only: `plan` (pure, tested) says what a play shows; `play` draws one entry. Every part is
## made at once (a late one waits inside its own tween) and frees itself when that tween ends, so
## nothing outlives 2.5 s and a tween skip finishes them all. Parts carry meta "part" (and "delay").

const Hex = preload("res://scripts/hex.gd")
const Rules = preload("res://scripts/rules.gd")
const GameState = preload("res://scripts/game_state.gd")

const GOLD := Color("ffd34d")
const RED := Color("ff6a5a")
const GREEN := Color("8fe07a")
const MIST := Color("e8eef5")
const TEXT_SECONDS := 1.4
const SHAKE := 0.06  # camera offset at the start of a shake (world units at the focus)
## The light flash each kind casts on the terrain (text casts none).
const FLASH := {"motes": Color("ffd36a"), "ring": Color("ffd36a"), "tremor": Color("ffb347"),
	"sprout": Color("f6a8c8"), "mist": Color("d8dcff"), "flood": Color("6fd0ff")}
const AMBER := Color("ffb347")

var cam: Camera3D  # shaken by Tremor (set by main; may be null)
var _puff: GradientTexture2D
var _balls := {}  # [color, size] -> SphereMesh (or ["crack", length] -> BoxMesh) with its material, shared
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
				var e := _e("ring", c, [], "", GREEN)
				var near: Variant = null  # the root it grows from: the nearest before the play
				var have: Array = before.roots.keys()
				have.sort()
				for r in have:
					if near == null or Hex.distance(r, c) < Hex.distance(near, c):
						near = r
				if near != null:
					e.from = near
				out.append(e)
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
	if FLASH.has(e.kind):
		var lit: Variant = e.hex if e.hex != null else (e.hexes[0] if not e.hexes.is_empty() else null)
		if lit != null:
			_flash(ground(terrain, lit, 0.8), FLASH[e.kind])
	match e.kind:
		"motes":  # light spirals up from every root, and each root's hex pulses
			for h in e.hexes:
				var p := _burst(ground(terrain, h, 0.1), e.color, 20, 1.2, Vector3.UP, 12.0, Vector2(0.7, 1.3), 0.2, 0.035)
				p.explosiveness = 0.25
				p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
				p.emission_sphere_radius = 0.25
				p.tangential_accel_min = 2.0
				p.tangential_accel_max = 3.0
				p.set_meta("part", "column")
				_ripple(ground(terrain, h, 0.06), e.color, 0.4, 1.0, 0.7).set_meta("part", "ring")
		"ring":  # a root grows along the ground from the nearest root, then the hex wakes
			var grow := 0.0
			if e.get("from") != null and e.from != e.hex:
				grow = _root_path(terrain, e.from, e.hex, Color("ffe08a"))  # a glowing root, gold on the grass
			_ripple(ground(terrain, e.hex, 0.08), e.color, 0.3, 1.6, 0.8, grow).set_meta("part", "ripple")
			_burst(ground(terrain, e.hex, 0.1), Color("d8f59a"), 24, 1.0, Vector3.UP, 40.0, Vector2(0.8, 1.5), -2.0, 0.05, 0.25, grow).set_meta("part", "sprout")
		"tremor":  # a shockwave, glowing cracks, dust and thrown rocks
			var at := ground(terrain, e.hex, 0.05)
			_ripple(at + Vector3(0, 0.06, 0), AMBER, 0.3, 3.2, 0.5, 0.0, 0.25).set_meta("part", "shockwave")  # flat
			_cracks(terrain, e.hex)
			_burst(at, Color("efe6d4"), 56, 1.0, Vector3.UP, 70.0, Vector2(0.9, 1.8), -3.0, 0.1, 0.45).set_meta("part", "dust")
			_burst(at, Color("4a3a2e"), 10, 1.0, Vector3.UP, 35.0, Vector2(2.0, 3.0), -9.0, 0.06, 0.2).set_meta("part", "rock")
			if cam != null and not reduced:
				shake(cam)
		"sprout":  # vines spiral up, then bloom
			var at := ground(terrain, e.hex, 0.1)
			var v := _burst(at, Color("8fd05a"), 40, 1.3, Vector3.UP, 15.0, Vector2(0.6, 1.1), 0.3, 0.06, 0.35)
			v.explosiveness = 0.3
			v.tangential_accel_min = 3.0
			v.tangential_accel_max = 4.0
			v.set_meta("part", "vine")
			_burst(at + Vector3(0, 0.5, 0), Color("f6a8c8"), 36, 1.2, Vector3.UP, 80.0, Vector2(1.0, 1.8), -1.5, 0.065, 0.0, 0.45).set_meta("part", "bloom")
			_burst(at + Vector3(0, 0.5, 0), Color("fff4f8"), 18, 1.2, Vector3.UP, 80.0, Vector2(0.9, 1.6), -1.5, 0.055, 0.0, 0.5).set_meta("part", "bloom")
		"mist":
			_fog(ground(terrain, e.hex, 0.35))
		"flood":  # water rises on the hex, then spreads to its neighbours; splashes and foam
			for h in e.hexes:  # water lies on flat land, not on slopes or the sea
				var at := ground(terrain, h)
				var delay := 0.12 * Hex.distance(e.hex, h)
				if at.y > 0.02 and not _steep(terrain, at):
					var w := _water(at, delay)
					w.set_meta("hex", h)
				if at.y > 0.02:
					_burst(at + Vector3(0, 0.1, 0), Color("cfeaff"), 12, 0.6, Vector3.UP, 60.0, Vector2(0.8, 1.4), -4.0, 0.035, 0.35, delay).set_meta("part", "splash")
			_ripple(ground(terrain, e.hex, 0.1), Color("dff2ff"), 0.5, 1.8, 0.9).set_meta("part", "foam")
			_burst(ground(terrain, e.hex, 0.1), Color("9fd0f5"), 36, 0.9, Vector3.UP, 50.0, Vector2(1.2, 2.2), -4.0, 0.05, 0.4).set_meta("part", "splash")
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


## A short light of `color` over `at`: it lights the terrain around the play, then goes out.
func _flash(at: Vector3, color: Color) -> void:
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = 0.0
	l.omni_range = 3.5
	l.shadow_enabled = false
	l.position = at
	l.set_meta("part", "flash")
	add_child(l)
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 2.5, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "light_energy", 0.0, 0.38).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(l.queue_free)


## Glowing beads that appear one after another along the ground from hex a to hex b, like a root
## growing; returns how long the growth takes.
func _root_path(terrain, a: Vector2i, b: Vector2i, color: Color) -> float:
	var pa := Hex.to_world(a)
	var pb := Hex.to_world(b)
	var n := maxi(4, 4 * Hex.distance(a, b))
	var side := Vector3(-(pb.z - pa.z), 0, pb.x - pa.x).normalized()
	var grow := 0.4
	if not _balls.has([color, 0.09]):
		var mesh := SphereMesh.new()
		mesh.radius = 0.09
		mesh.height = 0.18
		mesh.radial_segments = 6
		mesh.rings = 3
		mesh.material = _flat(color)
		_balls[[color, 0.09]] = mesh
	for i in n:
		var t := float(i) / (n - 1)
		var p := pa.lerp(pb, t) + side * sin(t * PI * 2.0) * 0.18
		var mi := MeshInstance3D.new()
		mi.mesh = _balls[[color, 0.09]]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = Vector3(p.x, terrain.height_at(Vector2(p.x, p.z)) + 0.1, p.z)
		mi.scale = Vector3.ZERO
		var delay := grow * t
		mi.set_meta("part", "bead")
		mi.set_meta("delay", delay)
		add_child(mi)
		var tw := mi.create_tween()
		tw.tween_interval(delay)
		tw.tween_property(mi, "scale", Vector3.ONE * 1.4, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(mi, "scale", Vector3.ONE, 0.1)
		tw.tween_interval(1.0 - delay)
		tw.tween_property(mi, "scale", Vector3.ZERO, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(mi.queue_free)
	return grow


## Six jagged amber cracks that race out from hex c along the ground (one short segment after
## another, each laid on the slope between its ends), glow, and fade.
func _cracks(terrain, c: Vector2i) -> void:
	var o := Hex.to_world(c)
	var centre := Vector2(o.x, o.z)
	for k in 6:
		var a := TAU * k / 6.0 + 0.4 * sin(k * 2.3)
		var from := Vector2.ZERO
		for seg in 3:  # three bent segments per crack
			var ang := a + 0.3 * (seg % 2) * (1 if k % 2 == 0 else -1)
			var length := 0.25 + 0.05 * ((k + seg) % 3)
			var to := from + Vector2.from_angle(ang) * length
			var p0 := centre + from
			var p1 := centre + to
			var a3 := Vector3(p0.x, terrain.height_at(p0) + 0.03, p0.y)
			var b3 := Vector3(p1.x, terrain.height_at(p1) + 0.03, p1.y)
			var mi := MeshInstance3D.new()
			mi.mesh = _crack_mesh(length)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.transform = Transform3D(Basis.looking_at(b3 - a3, Vector3.UP), (a3 + b3) / 2.0)
			mi.scale = Vector3(1, 1, 0)
			mi.set_meta("part", "crack")
			add_child(mi)
			var tw := mi.create_tween()
			tw.tween_interval(0.05 * seg)
			tw.tween_property(mi, "scale:z", 1.0, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			tw.tween_interval(0.5)
			tw.tween_property(mi, "scale", Vector3(0, 1, 1), 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.tween_callback(mi.queue_free)
			from = to


## A thin glowing box `length` long (shared per length).
func _crack_mesh(length: float) -> BoxMesh:
	var key := ["crack", length]
	if not _balls.has(key):
		var box := BoxMesh.new()
		box.size = Vector3(0.05, 0.02, length)
		box.material = _flat(AMBER.lightened(0.2))
		_balls[key] = box
	return _balls[key]


## A one-shot burst of small glowing balls; `delay` holds it back. Returns it, already playing (or
## waiting), so a caller can shape it further.
func _burst(at: Vector3, color: Color, amount: int, life: float, dir: Vector3, spread: float,
		speed: Vector2, gravity: float, size: float, ring := 0.0, delay := 0.0) -> CPUParticles3D:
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
	p.emitting = delay <= 0.0
	var tw := p.create_tween()
	if delay > 0.0:
		p.set_meta("delay", delay)
		tw.tween_interval(delay)
		tw.tween_callback(func(): p.emitting = true)
	tw.tween_interval(life + 0.2)
	tw.tween_callback(p.queue_free)
	return p


## A ring that widens from `from` to `to` scale over `seconds` and fades; `delay` holds it back;
## `flat` squashes its height.
func _ripple(at: Vector3, color: Color, from := 0.3, to := 1.6, seconds := 0.8, delay := 0.0, flat := 1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var t := TorusMesh.new()
	t.inner_radius = 0.5
	t.outer_radius = 0.6
	t.rings = 32
	var mat := _flat(color)
	t.material = mat
	mi.mesh = t
	mi.position = at
	var squash := Vector3(1, flat, 1)
	mi.scale = squash * from if delay <= 0.0 else Vector3.ZERO
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var tw := mi.create_tween()
	if delay > 0.0:
		mi.set_meta("delay", delay)
		tw.tween_interval(delay)
		tw.tween_callback(func(): mi.scale = squash * from)
	tw.tween_property(mi, "scale", squash * to, seconds).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, seconds).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(mi.queue_free)
	return mi


## Soft fog puffs that roll in over a hex from all sides, linger, and thin out (~2.4 s).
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
	holder.set_meta("part", "mist")
	add_child(holder)
	var tw := holder.create_tween().set_parallel()
	for i in 14:
		var s := Sprite3D.new()
		s.texture = _puff
		s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		s.shaded = false
		s.pixel_size = 0.022  # 64 px puff ≈ 1.4 units
		s.modulate = Color(MIST, 0.0)
		var a := TAU * i / 14.0
		var r := 0.25 if i % 2 == 0 else 0.55
		var end := Vector3(cos(a) * r, 0.08 * (i % 3), sin(a) * r)
		s.position = Vector3(cos(a) * 1.3, 0.25, sin(a) * 1.3)  # rolls in from a wider ring
		holder.add_child(s)
		var drift := Vector3(cos(a + 1.3), 0.1, sin(a + 1.3)) * 0.25
		tw.tween_property(s, "modulate:a", 0.75, 0.5).set_delay(i * 0.03)
		tw.tween_property(s, "position", end, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_property(s, "position", end + drift, 1.2).set_delay(1.0).set_trans(Tween.TRANS_SINE)
		tw.tween_property(s, "modulate:a", 0.0, 0.6).set_delay(1.8)
	tw.chain().tween_callback(holder.queue_free)


## A hexagon of water on one hex that rises (after `delay`), holds and drains.
func _water(at: Vector3, delay := 0.0) -> MeshInstance3D:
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
	mi.set_meta("part", "water")
	mi.set_meta("delay", delay)
	add_child(mi)
	var tw := mi.create_tween()
	tw.tween_interval(delay)
	tw.tween_property(mi, "position:y", at.y + 0.14, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.35)
	tw.tween_property(mi, "position:y", at.y - 0.1, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, 0.55)
	tw.tween_callback(mi.queue_free)
	return mi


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
	l.set_meta("part", "text")
	l.position = at
	l.scale = Vector3.ONE * 0.6  # pops in
	add_child(l)
	var tw := l.create_tween().set_parallel()
	tw.tween_property(l, "scale", Vector3.ONE * 1.15, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "scale", Vector3.ONE, 0.12).set_delay(0.14)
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


static func _flat(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	m.vertex_color_use_as_albedo = true  # the particles' colour ramp
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m
