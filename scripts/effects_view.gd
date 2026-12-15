extends Node3D
## Effects for a card play: a flash of the element's light, then the card's own story (fireflies
## rising from the roots, a root creeping to a new hex, a dust wave with molten cracks, billowing dust
## and tumbling rocks, vines that curl and bloom, fog rolling in, a flood's surge and splashes) and
## floating numbers. Soft shapes (shaders/fx_shape), painted fog and dust (shaders/fog) and growing
## tubes (shaders/tendril), never plain balls. What stays afterwards (Mist's fog, Flood's water,
## Tremor's cracks and rubble, Overgrow's vines) is LingerView's, from the pure `linger`.
## View only: `plan` (pure, tested) says what a play shows; `play` draws one entry. Every part is
## made at once (a late one waits inside its own tween) and frees itself when that tween ends, so
## nothing outlives 2.5 s and a tween skip finishes them all. Parts carry meta "part" (and "delay").

const Hex = preload("res://scripts/hex.gd")
const Rules = preload("res://scripts/rules.gd")
const MapData = preload("res://scripts/map_data.gd")
const GameState = preload("res://scripts/game_state.gd")
const Island = preload("res://scripts/island.gd")
const Assets = preload("res://scripts/assets.gd")
const Scatter = preload("res://scripts/scatter.gd")
const FX_SHAPE := preload("res://shaders/fx_shape.gdshader")
const FOG := preload("res://shaders/fog.gdshader")
const TENDRIL := preload("res://shaders/tendril.gdshader")
enum { GLOW, RING, LEAF, PETAL, DROP, SPARK, CRACK }  # fx_shape's shapes

const GOLD := Color("ffd34d")
const RED := Color("ff6a5a")
const GREEN := Color("8fe07a")
const MIST := Color("e8eef5")
const TEXT_SECONDS := 1.4
const SHAKE := 0.06  # camera offset at the start of a shake (world units at the focus)
## The light flash each kind casts on the terrain (text casts none).
const FLASH := {"motes": Color("ffd36a"), "ring": Color("ffd36a"), "tremor": Color("ffb347"),
	"sprout": Color("f6a8c8"), "mist": Color("d8dcff"), "flood": Color("6fd0ff"),
	"thicket": Color("c0e07a"), "undertow": Color("4aa8e0"), "rockslide": Color("ffb347"),
	"wisp": Color("cfeeff"), "dread": Color("9a6ab0"), "regrow": Color("a6e07a"), "windseed": Color("fff0c0"),
	"quake": Color("ffb347"), "squall": Color("bfe2ff"), "wellspring": Color("ffd27a")}
const AFTERSHOCK_DELAY := 0.35  # the shock reaches a town this long after the play lands
const AMBER := Color("ffb347")

var cam: Camera3D  # shaken by Tremor (set by main; may be null)
var _meshes := {}  # [shape, size] / ["mark", shape] / ["crack", length] -> a mesh with its material, shared
var _shape_mats := {}  # [shape, billboard] -> ShaderMaterial
var _fog: ShaderMaterial
static var _noise := [null, null]  # the shared seamless noise: [values, a normal map]
static var _vine_meshes: Array[ArrayMesh] = []  # the four vine shapes
var _shake: Tween


## What one play shows, in order: the card's effect, then each town's loss. Entries:
## {kind: motes|ring|tremor|sprout|mist|flood|thicket|undertow|rockslide|wisp|dread|regrow|windseed|quake|squall|wellspring|aftershock|text,
## hex, hexes, text, color}. `before` is the state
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
				out.append(_e("text", first, [], "+%d energy" % (after.energy - before.energy), GOLD))
			"awaken":
				out.append(_e("motes", null, roots, "", GOLD))
				out.append(_e("text", first, [], "+%d energy" % (after.energy - before.energy), GOLD))
				out.append(_e("text", first, [], "%s awakens" % str(action.pick).capitalize(), GOLD))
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
			var hexes: Array = Rules.impact_area(after, action.id, c).filter(func(h): return after.map.terrain.has(h))
			hexes.sort()
			out.append(_e("flood", c, hexes, "", Color("5aa9e6")))
		"thicket":
			out.append(_e("thicket", c, [], "", GREEN))
		"undertow":
			out.append(_e("undertow", c, [], "", Color("5aa9e6")))
			out.append(_e("text", c, [], "shaken", Color("5aa9e6")))
		"rockslide":
			var hexes: Array = Rules.impact_area(after, action.id, c).filter(func(h): return after.map.terrain.get(h, Island.T.OCEAN) != Island.T.OCEAN)
			hexes.sort()
			out.append(_e("rockslide", c, hexes, "", AMBER))
		"wisp":  # the light drifts from where the town meant to work to where it will
			var t: Dictionary = Rules.wisp_town(before, c)
			out.append(_e("wisp", c, [t.intent.target, c], "", MIST))
			out.append(_e("text", c, [], "follows", MIST))
		"dread":
			out.append(_e("dread", c, [], "", Color("9a6ab0")))
			out.append(_e("text", c, [], "flees", Color("c8b0e0")))
		"regrow":
			var hexes: Array = ([c] + Hex.neighbors(c)).filter(func(h): return before.map.surface.get(h) == MapData.Surface.SCARRED)
			hexes.sort()
			out.append(_e("regrow", c, hexes, "", GREEN))
		"windseed":
			out.append(_e("windseed", c, [], "", GREEN))
		"quake":  # the homes of the towns Quake itself hit, in the order they shook (not Aftershock's)
			var evs: Array = after.events.slice(before.events.size())
			var homes := []
			for i in evs.size():
				if evs[i].begins_with("Stormcaller"):
					break
				if i > 0 and (evs[i - 1].begins_with("aftershock hits") or evs[i - 1].begins_with("Earth's Wrath hits")):
					continue
				if evs[i].begins_with("town ") and " resolve " in evs[i]:
					var home: Vector2i = after.towns[int(evs[i].get_slice(" ", 1))].home
					if not home in homes:
						homes.append(home)
			out.append(_e("quake", c, homes, "", AMBER))
		"squall":
			var to: Vector2i = Rules.squall_to(before, c)
			out.append(_e("squall", to, [c, to], "", Color("bfe2ff")))
			out.append(_e("text", to, [], "blown away", Color("bfe2ff")))
		"wellspring":
			out.append(_e("wellspring", c, [], "", GOLD))
			out.append(_e("text", c, [], "+%d energy" % Rules.WELLSPRING_ENERGY, GOLD))
	for ev in after.events.slice(before.events.size()):  # Cairn's Aftershock reaching a town
		if ev.begins_with("aftershock hits town "):
			out.append(_e("aftershock", after.towns[int(ev.trim_prefix("aftershock hits town "))].home, [], "", AMBER))
	for t in after.towns:
		if t.id >= before.towns.size():
			continue
		var was: Dictionary = before.towns[t.id]
		if was.resolve > t.resolve:
			out.append(_e("text", t.home, [], "−%d" % (was.resolve - t.resolve), RED))
		if was.alive and not t.alive:
			out.append(_e("text", t.home, [], "Town %d leaves!" % t.id, RED))
	return out


## What this turn's plays leave on the island (pure, tested): {mist: [town hex], flood: [{hex,
## hexes}], tremor: [hex], overgrow: [hex], rockslide: [hex], thicket: [hex]}, all sorted; thickets
## come from the state (their brambles hold into the next turn), the rest from the plays. `log` is this turn's plays that have landed;
## Mist's fog lifts once the towns have acted (`resolving` and `step` >= 1); the rest stays until the
## turn ends (the log empties). A flood covers its hex and the land around it.
static func linger(s: GameState, log: Array, step: int, resolving: bool) -> Dictionary:
	var mist: Array = []
	var flood: Array = []
	var marks := {"tremor": [], "overgrow": [], "rockslide": []}  # cracked ground and rubble; vines in bloom; fallen rocks
	for a in log:
		if a.get("type") != "power":
			continue
		var c: Variant = a.get("target")
		match a.get("id"):
			"mist":
				if not (resolving and step >= 1) and s.towns.any(func(t): return t.alive and t.home == c):
					mist.append(c)  # (a town that has left has nothing to lose its way)
			"flood":
				var hexes: Array = Rules.impact_area(s, "flood", c).filter(func(h): return s.map.terrain.get(h, Island.T.OCEAN) != Island.T.OCEAN)
				hexes.sort()
				flood.append({"hex": c, "hexes": hexes})
			"tremor", "overgrow", "rockslide":
				if not c in marks[a.id]:
					marks[a.id].append(c)
	mist.sort()
	flood.sort_custom(func(x, y): return x.hex < y.hex)
	for k in marks:
		marks[k].sort()
	var thicket: Array = s.thickets.keys()
	thicket.sort()
	return {"mist": mist, "flood": flood, "tremor": marks.tremor, "overgrow": marks.overgrow,
		"rockslide": marks.rockslide, "thicket": thicket}


## A shared seamless noise texture (`normal`: as a normal map, for ripples).
static func noise(normal := false) -> NoiseTexture2D:
	var i := 1 if normal else 0
	if _noise[i] == null:
		var fn := FastNoiseLite.new()
		fn.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		fn.frequency = 0.05 if normal else 0.012
		fn.fractal_octaves = 3 if normal else 4
		var t := NoiseTexture2D.new()
		t.width = 256
		t.height = 256
		t.seamless = true
		t.noise = fn
		if normal:
			t.as_normal_map = true
			t.bump_strength = 3.0
		_noise[i] = t
	return _noise[i]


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
		"motes":  # fireflies wander up from every root, and a soft ring of light spreads on each
			for h in e.hexes:
				var p := _burst(ground(terrain, h, 0.15), Color("ffd87a"), 28, 1.2, Vector3.UP, 30.0, Vector2(0.25, 0.7), 0.12, 0.085, GLOW, 0.0, 0.55)
				p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
				p.emission_sphere_radius = 0.35
				p.tangential_accel_min = 0.8
				p.tangential_accel_max = 1.6
				p.hue_variation_min = -0.03
				p.hue_variation_max = 0.03
				p.color_ramp = _flicker(Color("ffd87a"))
				p.set_meta("part", "column")
				_mark(ground(terrain, h, 0.05), Color("ffe6a0"), RING, 0.4, 1.1, 0.8).set_meta("part", "ring")
		"ring":  # a root creeps along the ground from the nearest root, then the hex wakes
			var grow := 0.0
			if e.get("from") != null and e.from != e.hex:
				grow = _root(terrain, e.from, e.hex)
			_mark(ground(terrain, e.hex, 0.06), Color("d9f5a8"), RING, 0.3, 1.5, 0.8, grow).set_meta("part", "ripple")
			var s := _burst(ground(terrain, e.hex, 0.1), Color("8fcf5a"), 22, 1.3, Vector3.UP, 50.0, Vector2(0.7, 1.4), -1.2, 0.07, LEAF, grow)
			_tumble(s)
			s.set_meta("part", "sprout")
		"tremor":  # a dust wave, molten cracks, billowing dust and tumbling rocks
			var at := ground(terrain, e.hex, 0.05)
			_mark(at + Vector3(0, 0.04, 0), Color("d9c7a6"), RING, 0.3, 3.0, 0.55).set_meta("part", "shockwave")
			_cracks(terrain, e.hex)
			_dust(terrain, e.hex)
			_debris(terrain, e.hex)
			if cam != null and not reduced:
				shake(cam)
		"aftershock":  # the shock arrives a beat later: a ring of dust rolls out and grit jumps
			var at := ground(terrain, e.hex, 0.05)
			_mark(at + Vector3(0, 0.04, 0), Color("e0c49a"), RING, 0.2, 2.2, 0.5, AFTERSHOCK_DELAY).set_meta("part", "aftershock")
			_burst(at + Vector3(0, 0.1, 0), Color("c9b79a"), 20, 0.8, Vector3.UP, 60.0, Vector2(0.5, 1.1), -2.0, 0.07, GLOW, AFTERSHOCK_DELAY).set_meta("part", "grit")
		"sprout":  # vines spiral up and curl, leaves tumble, then blossoms open at the tips
			var at := ground(terrain, e.hex, 0.02)
			_vines(at)
			var l := _burst(at + Vector3(0, 0.3, 0), Color("6fae45"), 26, 1.5, Vector3.UP, 70.0, Vector2(0.6, 1.3), -0.9, 0.075, LEAF, 0.15)
			_tumble(l)
			l.set_meta("part", "leaf")
			for b in [[Color("f6a8c8"), 30], [Color("fff1f6"), 16]]:
				var p := _burst(at + Vector3(0, 0.65, 0), b[0], b[1], 1.5, Vector3.UP, 85.0, Vector2(0.7, 1.5), -0.8, 0.06, PETAL, 0.55)
				_tumble(p)
				p.set_meta("part", "bloom")
		"mist":
			_rollin(ground(terrain, e.hex, 0.3))
		"flood":  # a surge races out hex by hex (the lingering water rises behind it); splashes, foam
			for h in e.hexes:  # water lies on flat land, not on slopes or the sea
				var at := ground(terrain, h)
				var delay := 0.12 * Hex.distance(e.hex, h)
				if at.y > 0.02 and not _steep(terrain, at):
					var w := _mark(at + Vector3(0, 0.09, 0), Color("e8f6ff"), RING, 0.2, 1.05, 0.5, delay)
					w.set_meta("part", "water")
					w.set_meta("delay", delay)  # 0 on the flood's own hex
					w.set_meta("hex", h)
				if at.y > 0.02:
					_burst(at + Vector3(0, 0.1, 0), Color("d6eeff"), 14, 0.7, Vector3.UP, 45.0, Vector2(1.0, 1.8), -5.0, 0.045, DROP, delay).set_meta("part", "splash")
			_mark(ground(terrain, e.hex, 0.1), Color("f2faff"), RING, 0.5, 1.8, 0.9).set_meta("part", "foam")
			_burst(ground(terrain, e.hex, 0.1), Color("cfe8f8"), 36, 0.9, Vector3.UP, 40.0, Vector2(1.4, 2.4), -5.0, 0.05, DROP).set_meta("part", "splash")
		"thicket":  # dark thorny brambles coil up out of the ground; leaves and thorns flick off
			var at := ground(terrain, e.hex, 0.02)
			_vines(at, Color("3a2a1e"), Color("8a6a4a"), "bramble")
			var l := _burst(at + Vector3(0, 0.3, 0), Color("4f7a32"), 18, 1.2, Vector3.UP, 70.0, Vector2(0.5, 1.1), -1.0, 0.07, LEAF, 0.2)
			_tumble(l)
			l.set_meta("part", "leaf")
			_burst(at + Vector3(0, 0.4, 0), Color("2a1c14"), 16, 0.8, Vector3.UP, 80.0, Vector2(0.6, 1.2), -2.0, 0.05, SPARK, 0.4).set_meta("part", "thorns")
		"undertow":  # the sea draws in: a ring of water closing on the landing, spray sucked down
			var at := ground(terrain, e.hex, 0.08)
			_mark(at, Color("2f78b4"), RING, 1.9, 0.2, 1.1).set_meta("part", "undertow")
			_mark(at + Vector3(0, 0.02, 0), Color("d8f1ff"), RING, 1.5, 0.1, 0.9, 0.25).set_meta("part", "undertow")
			_burst(at + Vector3(0, 0.5, 0), Color("cfe8f8"), 24, 0.9, Vector3.DOWN, 50.0, Vector2(0.4, 1.0), 3.0, 0.05, DROP, 0.2).set_meta("part", "spray")
		"rockslide":  # the hill lets go: rocks tumble, dust rolls over each hex around it
			_debris(terrain, e.hex)
			for h in e.hexes:
				var delay := 0.15 * Hex.distance(e.hex, h)
				var d := _burst(ground(terrain, h, 0.15), Color("c9a77e"), 14, 1.0, Vector3.UP, 70.0, Vector2(0.4, 0.9), -0.6, 0.12, GLOW, delay)
				d.set_meta("part", "slide")
				d.set_meta("delay", delay)
			_dust(terrain, e.hex)
			if cam != null and not reduced:
				shake(cam)
		"wisp":  # a pale light drifts from the old target to the new; sparks where it settles
			var a := ground(terrain, e.hexes[0] if not e.hexes.is_empty() else e.hex, 0.5)
			var b := ground(terrain, e.hex, 0.5)
			var m := _mark(a, Color("dff4ff"), GLOW, 0.7, 0.7, 1.8)
			m.set_meta("part", "wisp")
			m.create_tween().tween_property(m, "position", b, 1.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			_burst(b, Color("cfeeff"), 14, 0.9, Vector3.UP, 60.0, Vector2(0.2, 0.5), -0.2, 0.05, SPARK, 1.1).set_meta("part", "wisp glow")
		"dread":  # a dark pulse spreads from the town; shadow motes rise around it
			var at := ground(terrain, e.hex, 0.08)
			_mark(at, Color("2a1830"), RING, 0.4, 2.2, 1.4).set_meta("part", "dread")
			_burst(at + Vector3(0, 0.4, 0), Color("3a2a44"), 22, 1.4, Vector3.UP, 50.0, Vector2(0.3, 0.8), -0.3, 0.12, GLOW).set_meta("part", "shadow")
		"regrow":  # green runs out over each scar in turn, leaves springing up
			for i in e.hexes.size():
				var at := ground(terrain, e.hexes[i], 0.06)
				var d := 0.15 * float(i)
				_mark(at, GREEN, RING, 0.3, 1.4, 0.9, d).set_meta("part", "regrow")
				_burst(at + Vector3(0, 0.1, 0), Color("7fc45a"), 14, 1.0, Vector3.UP, 60.0, Vector2(0.3, 0.8), -0.8, 0.07, LEAF, d).set_meta("part", "leaf")
		"windseed":  # glowing seeds drift down, then the new root's ring
			var at := ground(terrain, e.hex, 0.06)
			_burst(at + Vector3(0, 1.2, 0), Color("fff0c0"), 20, 1.2, Vector3.DOWN, 40.0, Vector2(0.3, 0.7), 0.4, 0.05, SPARK).set_meta("part", "seeds")
			_mark(at, GREEN, RING, 0.3, 1.5, 0.9, 0.5).set_meta("part", "windseed")
		"quake":  # a ring of dust rolls out from the target; each town it reaches jolts
			var at := ground(terrain, e.hex, 0.05)
			_mark(at, Color("e0c49a"), RING, 0.3, 5.8, 1.0).set_meta("part", "quake")  # out to QUAKE_RANGE
			_dust(terrain, e.hex)
			for h in e.hexes:
				var d := 0.12 * Hex.distance(e.hex, h)
				_burst(ground(terrain, h, 0.15), Color("c9b79a"), 18, 0.9, Vector3.UP, 60.0, Vector2(0.4, 1.0), -2.0, 0.08, GLOW, d).set_meta("part", "grit")
			if cam != null and not reduced:
				shake(cam)
		"squall":  # spray streams from where they meant to land to where they will
			var a := ground(terrain, e.hexes[0] if not e.hexes.is_empty() else e.hex, 0.4)
			var b := ground(terrain, e.hex, 0.4)
			var p := _burst(a, Color("e0f0ff"), 40, 1.0, Vector3.UP, 40.0, Vector2(0.3, 0.8), 0.0, 0.05, DROP, 0.0, 0.1)
			p.set_meta("part", "squall")  # the emitter itself flies the path, leaving spray behind (world coords)
			p.create_tween().tween_property(p, "position", b, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			_mark(ground(terrain, e.hex, 0.06), Color("d8f1ff"), RING, 1.6, 0.3, 0.9, 0.6).set_meta("part", "gust")
		"wellspring":  # water wells up, gold motes rise with it
			var at := ground(terrain, e.hex, 0.1)
			_burst(at, Color("d6eeff"), 28, 1.1, Vector3.UP, 20.0, Vector2(1.4, 2.2), -4.0, 0.05, DROP).set_meta("part", "spring")
			_burst(at + Vector3(0, 0.2, 0), Color("ffd87a"), 18, 1.4, Vector3.UP, 30.0, Vector2(0.3, 0.8), 0.1, 0.08, GLOW, 0.2).set_meta("part", "gold")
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


## A root that creeps along the ground from hex a to hex b, tapering, with sap glowing along it
## ("bead"s, one after another as it grows), then sinks away; returns how long the growth takes.
func _root(terrain, a: Vector2i, b: Vector2i) -> float:
	var pa := Hex.to_world(a)
	var pb := Hex.to_world(b)
	var side := Vector3(-(pb.z - pa.z), 0, pb.x - pa.x).normalized()
	var grow := 0.45
	var pts: Array[Vector3] = []
	var n := 6 * Hex.distance(a, b) + 4
	for i in n + 1:
		var t := float(i) / n
		var p := pa.lerp(pb, t) + side * sin(t * PI * 2.0) * 0.18
		pts.append(Vector3(p.x, terrain.height_at(Vector2(p.x, p.z)) + 0.03, p.z))
	var mi := MeshInstance3D.new()
	mi.mesh = _tube(pts, 0.075, 0.02)
	var mat := _tendril(Color("5a4330"), Color("ffcf6a"))
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_meta("part", "root")
	add_child(mi)
	var tw := mi.create_tween()
	tw.tween_property(mat, "shader_parameter/grow", 1.0, grow).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.9)
	tw.tween_property(mat, "shader_parameter/fade", 0.0, 0.5)
	tw.parallel().tween_property(mi, "position:y", -0.06, 0.5)
	tw.tween_callback(mi.queue_free)
	var beads := maxi(4, 4 * Hex.distance(a, b))
	for i in beads:
		var t := float(i) / (beads - 1)
		var p := pa.lerp(pb, t) + side * sin(t * PI * 2.0) * 0.18
		var q := _glow(Vector3(p.x, terrain.height_at(Vector2(p.x, p.z)) + 0.1, p.z), Color("ffe08a"), 0.32)
		var delay := grow * t
		q.scale = Vector3.ZERO
		q.set_meta("part", "bead")
		q.set_meta("delay", delay)
		var bt := q.create_tween()
		bt.tween_interval(delay)
		bt.tween_property(q, "scale", Vector3.ONE * 1.4, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		bt.tween_property(q, "scale", Vector3.ONE * 0.8, 0.2)
		bt.tween_interval(0.9 - delay)
		bt.tween_property(q, "scale", Vector3.ZERO, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		bt.tween_callback(q.queue_free)
	return grow


## Four vines that spiral up from around `at`, curl at the top, hold, and fade (the lingering vines,
## the same shapes, take over as they go).
func _vines(at: Vector3, skin := Color("4f8a34"), vein := Color("c8f08a"), part := "vine") -> void:
	for k in 4:
		var mi := MeshInstance3D.new()
		mi.mesh = vine_mesh(k)
		mi.position = at
		var mat := _tendril(skin, vein, 0.25)
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.set_meta("part", part)
		add_child(mi)
		var tw := mi.create_tween()
		tw.tween_interval(0.05 * k)
		tw.tween_property(mat, "shader_parameter/grow", 1.0, 0.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_interval(0.7)
		tw.tween_property(mat, "shader_parameter/fade", 0.0, 0.5)
		tw.tween_callback(mi.queue_free)


## Vine k's path around the origin: leaning out as it climbs, a slight twist, the tip curling over.
static func vine_points(k: int) -> Array[Vector3]:
	var a0 := TAU * k / 4.0 + 0.4
	var pts: Array[Vector3] = []
	for i in 25:
		var t := i / 24.0
		var a := a0 + t * 1.2 + (2.2 * (t - 0.75) if t > 0.75 else 0.0)
		var r := 0.06 + 0.3 * t
		var y := (0.55 + 0.08 * k) * sin(t * PI * 0.5) - (0.12 * (t - 0.8) / 0.2 if t > 0.8 else 0.0)
		pts.append(Vector3(cos(a) * r, y, sin(a) * r))
	return pts


## Vine k's tube (built once, shared with the lingering vines).
static func vine_mesh(k: int) -> ArrayMesh:
	if _vine_meshes.is_empty():
		for i in 4:
			_vine_meshes.append(_tube(vine_points(i), 0.04, 0.008))
	return _vine_meshes[k]


## The segments of Tremor's cracks from hex c: [{transform, length, seg}], each laid on the slope
## between its ends (the effect's molten cracks and the lingering cooled ones are the same).
static func crack_segments(terrain, c: Vector2i) -> Array:
	var out: Array = []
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
			out.append({"transform": Transform3D(Basis.looking_at(b3 - a3, Vector3.UP), (a3 + b3) / 2.0), "length": length, "seg": seg})
			from = to
	return out


## Rock i of Tremor's debris from hex c: {mesh, size, from, land, end, up, spin} (where it's thrown
## from, lands, comes to rest; how high; its spin). The lingering rubble rests at `end`.
static func rock(terrain, c: Vector2i, i: int) -> Dictionary:
	var o := ground(terrain, c, 0.05)
	var rocks: Array = Scatter.FAMILY["rock"][0]
	var a := TAU * i / 7.0 + 0.5
	var d := 0.5 + 0.12 * (i % 4)
	var land := Vector2(o.x + cos(a) * d, o.z + sin(a) * d)
	var end := Vector2(o.x + cos(a) * (d + 0.18), o.z + sin(a) * (d + 0.18))
	return {"mesh": Assets.model_mesh(rocks[i % rocks.size()]), "size": 0.18 + 0.06 * (i % 3), "from": o,
		"land": Vector3(land.x, terrain.height_at(land) + 0.03, land.y),
		"end": Vector3(end.x, terrain.height_at(end) + 0.03, end.y),
		"up": 0.55 + 0.15 * (i % 3), "spin": Vector3(sin(i * 2.1), cos(i * 1.3), sin(i * 0.7 + 1.0)) * 9.0}


## Six ragged cracks that race out from hex c along the ground (short segments one after another,
## each laid on the slope between its ends): a molten amber core in a dark fissure; they cool and fade.
func _cracks(terrain, c: Vector2i) -> void:
	for cs in crack_segments(terrain, c):
		var mi := MeshInstance3D.new()
		mi.mesh = _crack_mesh(cs.length)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.transform = cs.transform
		mi.scale = Vector3(1, 1, 0)
		mi.set_instance_shader_parameter("tint", Color(AMBER.lightened(0.15), 1.0))
		mi.set_meta("part", "crack")
		add_child(mi)
		var tw := mi.create_tween()
		tw.tween_interval(0.05 * cs.seg)
		tw.tween_property(mi, "scale:z", 1.0, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_interval(0.5)
		tw.tween_method(func(v: float): mi.set_instance_shader_parameter("fade", v), 1.0, 0.0, 0.7)
		tw.tween_callback(mi.queue_free)


## A flat strip `length` long for a crack (shared per length).
func _crack_mesh(length: float) -> PlaneMesh:
	var key := ["crack", length]
	if not _meshes.has(key):
		var m := PlaneMesh.new()
		m.size = Vector2(0.14, length)
		m.material = _shape_mat(CRACK, false)
		_meshes[key] = m
	return _meshes[key]


## Dust clouds that billow out from hex c along the ground, rise and thin (~1.9 s).
func _dust(terrain, c: Vector2i) -> void:
	var o := ground(terrain, c, 0.2)
	for i in 9:
		var a := TAU * i / 9.0 + 0.3 * sin(i * 1.7)
		var q := MeshInstance3D.new()
		q.mesh = _plain_quad(0.9)
		q.material_override = _fog_mat()
		q.extra_cull_margin = 1.0  # it faces the camera: its flat box understates it
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		q.position = o + Vector3(cos(a), 0, sin(a)) * 0.25
		q.scale = Vector3.ONE * 0.6
		q.set_instance_shader_parameter("tint", Color(0.82, 0.74, 0.6, 0.9))
		q.set_instance_shader_parameter("seed", float(i) * 2.3)
		q.set_instance_shader_parameter("fade", 0.0)
		q.set_meta("part", "dust")
		add_child(q)
		var r := 1.0 + 0.4 * ((i * 7) % 3)
		var to := Vector3(o.x + cos(a) * r, terrain.height_at(Vector2(o.x + cos(a) * r, o.z + sin(a) * r)) + 0.35 + 0.15 * (i % 2), o.z + sin(a) * r)
		var tw := q.create_tween().set_parallel()
		tw.tween_property(q, "position", to, 1.6).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(q, "scale", Vector3.ONE * (1.7 + 0.3 * (i % 3)), 1.8).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_method(func(v: float): q.set_instance_shader_parameter("fade", v), 0.0, 1.0, 0.2)
		tw.tween_method(func(v: float): q.set_instance_shader_parameter("fade", v), 1.0, 0.0, 1.2).set_delay(0.6)
		tw.chain().tween_callback(q.queue_free)


## Rocks thrown up from hex c that tumble along arcs, bounce once, and sink away (~1.6 s).
func _debris(terrain, c: Vector2i) -> void:
	for i in 7:
		var r := rock(terrain, c, i)
		var mi := MeshInstance3D.new()
		mi.mesh = r.mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.scale = Vector3.ONE * r.size
		mi.position = r.from
		mi.set_meta("part", "debris")
		add_child(mi)
		var o: Vector3 = r.from
		var land: Vector3 = r.land
		var end: Vector3 = r.end
		var up: float = r.up
		var spin: Vector3 = r.spin
		var tw := mi.create_tween()
		tw.tween_method(func(t: float):  # the throw
			mi.position = o.lerp(land, t) + Vector3.UP * up * 4.0 * t * (1.0 - t)
			mi.rotation = spin * t, 0.0, 1.0, 0.55)
		tw.tween_method(func(t: float):  # the bounce
			mi.position = land.lerp(end, t) + Vector3.UP * up * 0.25 * 4.0 * t * (1.0 - t)
			mi.rotation = spin * (1.0 + 0.3 * t), 0.0, 1.0, 0.25)
		tw.tween_interval(0.35)
		tw.tween_property(mi, "scale", Vector3.ZERO, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(mi.queue_free)


## A one-shot burst of soft shapes (`shape`: GLOW, LEAF, PETAL, DROP, SPARK) facing the camera;
## `delay` holds it back. Returns it, already playing (or waiting), so a caller can shape it further.
func _burst(at: Vector3, color: Color, amount: int, life: float, dir: Vector3, spread: float,
		speed: Vector2, gravity: float, size: float, shape := GLOW, delay := 0.0, burst := 0.85) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = amount
	p.lifetime = life
	p.explosiveness = burst  # 1: all at once; less spreads the emission over (1 - burst) * life
	p.direction = dir
	p.spread = spread
	p.initial_velocity_min = speed.x
	p.initial_velocity_max = speed.y
	p.gravity = Vector3(0, gravity, 0)
	p.damping_min = 0.5
	p.damping_max = 1.5
	p.scale_amount_min = 0.7
	p.scale_amount_max = 1.3
	p.mesh = _quad(shape, size)
	var fade := Gradient.new()
	fade.set_color(0, color)
	fade.add_point(0.7, color)
	fade.set_color(fade.get_point_count() - 1, Color(color, 0.0))
	p.color_ramp = fade
	p.position = at
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	p.emitting = delay <= 0.0
	var tw := p.create_tween()
	if delay > 0.0:
		p.set_meta("delay", delay)
		tw.tween_interval(delay)
		tw.tween_callback(func(): p.emitting = true)
	tw.tween_interval(life * (2.0 - burst) + 0.1)  # the last one emitted has lived its life
	tw.tween_callback(p.queue_free)
	return p


## Leaves and petals spin as they fall.
static func _tumble(p: CPUParticles3D) -> void:
	p.angle_min = -180.0
	p.angle_max = 180.0
	p.angular_velocity_min = -240.0
	p.angular_velocity_max = 240.0


## A firefly's colour over its life: it fades in, blinks twice, and goes out.
static func _flicker(c: Color) -> Gradient:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.12, 0.3, 0.42, 0.6, 0.78, 1.0])
	g.colors = PackedColorArray([Color(c, 0.0), Color(c, 1.0), Color(c, 0.35), Color(c, 1.0), Color(c, 0.5), Color(c, 0.9), Color(c, 0.0)])
	return g


## A soft glow facing the camera at `at`, `size` across (one MeshInstance3D, not freed here).
func _glow(at: Vector3, color: Color, size: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _quad(GLOW, size / 2.5)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = at
	mi.set_instance_shader_parameter("tint", color)
	add_child(mi)
	return mi


## A soft shape lying on the ground at `at` that widens from `from` to `to` (scale; 1 = 1.2 across)
## over `seconds` and fades; `delay` holds it back.
func _mark(at: Vector3, color: Color, shape: int, from := 0.3, to := 1.6, seconds := 0.8, delay := 0.0) -> MeshInstance3D:
	var key := ["mark", shape]
	if not _meshes.has(key):
		var m := PlaneMesh.new()
		m.size = Vector2(1.2, 1.2)
		m.material = _shape_mat(shape, false)
		_meshes[key] = m
	var mi := MeshInstance3D.new()
	mi.mesh = _meshes[key]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = at
	mi.scale = Vector3.ONE * from if delay <= 0.0 else Vector3.ZERO
	mi.set_instance_shader_parameter("tint", color)
	add_child(mi)
	var tw := mi.create_tween()
	if delay > 0.0:
		mi.set_meta("delay", delay)
		tw.tween_interval(delay)
		tw.tween_callback(func(): mi.scale = Vector3.ONE * from)
	tw.tween_property(mi, "scale", Vector3.ONE * to, seconds).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_method(func(v: float): mi.set_instance_shader_parameter("fade", v), 1.0, 0.0, seconds).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(mi.queue_free)
	return mi


## Fog that rolls in over a hex from all sides and thins as the lingering fog takes over (~2.2 s).
func _rollin(at: Vector3) -> void:
	var holder := Node3D.new()
	holder.position = at
	holder.set_meta("part", "mist")
	add_child(holder)
	var tw := holder.create_tween().set_parallel()
	for i in 12:
		var q := MeshInstance3D.new()
		q.mesh = _plain_quad(1.3 if i % 2 == 0 else 1.0)
		q.material_override = _fog_mat()
		q.extra_cull_margin = 1.0
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		q.set_instance_shader_parameter("tint", Color(0.9, 0.93, 0.97, 0.85))
		q.set_instance_shader_parameter("seed", float(i) * 1.9)
		q.set_instance_shader_parameter("fade", 0.0)
		var a := TAU * i / 12.0
		var r := 0.3 if i % 2 == 0 else 0.6
		var end := Vector3(cos(a) * r, 0.08 * (i % 3), sin(a) * r)
		q.position = Vector3(cos(a) * 1.4, 0.25, sin(a) * 1.4)  # rolls in from a wider ring
		holder.add_child(q)
		tw.tween_method(func(v: float): q.set_instance_shader_parameter("fade", v), 0.0, 1.0, 0.5).set_delay(i * 0.03)
		tw.tween_property(q, "position", end, 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_method(func(v: float): q.set_instance_shader_parameter("fade", v), 1.0, 0.0, 0.7).set_delay(1.4)
	tw.chain().tween_callback(holder.queue_free)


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


## A quad of fx_shape `shape` facing the camera, sized for a particle of `size` (shared).
func _quad(shape: int, size: float) -> QuadMesh:
	var key := [shape, size]
	if not _meshes.has(key):
		var m := QuadMesh.new()
		m.size = Vector2.ONE * size * (2.5 if shape == GLOW else 2.0)
		m.material = _shape_mat(shape, true)
		_meshes[key] = m
	return _meshes[key]


func _shape_mat(shape: int, billboard: bool) -> ShaderMaterial:
	var key := [shape, billboard]
	if not _shape_mats.has(key):
		var m := ShaderMaterial.new()
		m.shader = FX_SHAPE
		m.set_shader_parameter("shape", shape)
		m.set_shader_parameter("billboard", billboard)
		_shape_mats[key] = m
	return _shape_mats[key]


## The painted fog (and dust) material: billboards of drifting wisps (shared; tint per instance).
func _fog_mat() -> ShaderMaterial:
	if _fog == null:
		_fog = ShaderMaterial.new()
		_fog.shader = FOG
		_fog.set_shader_parameter("noise", noise())
	return _fog


## A plain quad `size` across (shared): the fog's and dust's billboards.
func _plain_quad(size: float) -> QuadMesh:
	var key := ["quad", size]
	if not _meshes.has(key):
		var m := QuadMesh.new()
		m.size = Vector2.ONE * size
		_meshes[key] = m
	return _meshes[key]


## A growing tube's material (one per tube: each grows on its own).
func _tendril(skin: Color, vein: Color, glow := 0.6) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = TENDRIL
	m.set_shader_parameter("skin", skin)
	m.set_shader_parameter("vein", vein)
	m.set_shader_parameter("glow", glow)
	m.set_shader_parameter("grow", 0.0)
	m.set_shader_parameter("fade", 1.0)
	m.set_shader_parameter("noise", noise())
	return m


## A tube through `pts`, tapering from radius r0 to r1: 6 sides, UV.x 0 at the base to 1 at the tip.
static func _tube(pts: Array[Vector3], r0: float, r1: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := pts.size()
	var sides := 6
	for i in n:
		var t := float(i) / (n - 1)
		var along := (pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var ref := Vector3.UP if absf(along.y) < 0.9 else Vector3.RIGHT
		var u := along.cross(ref).normalized()
		var v := along.cross(u).normalized()
		var r := lerpf(r0, r1, t)
		for k in sides + 1:
			var a := TAU * k / sides
			var out := u * cos(a) + v * sin(a)
			st.set_normal(out)
			st.set_uv(Vector2(t, float(k) / sides))
			st.add_vertex(pts[i] + out * r)
	for i in n - 1:
		for k in sides:
			var a := i * (sides + 1) + k
			var b := a + sides + 1
			for j in [a, b, a + 1, a + 1, b, b + 1]:
				st.add_index(j)
	return st.commit()
