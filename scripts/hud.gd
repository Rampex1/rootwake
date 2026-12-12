extends CanvasLayer
## Game-mode HUD: a hand of illustrated cards (growth options and powers), the status panel,
## the event log, and Undo / End turn. View only: reads a Game, emits what the player clicked.
## Card art: art/cards/*.svg baked to assets/cards/*.png (tools/bake_cards.sh); the text is drawn here.

const Rules = preload("res://scripts/rules.gd")
const GameState = preload("res://scripts/game_state.gd")

signal played(id: String)
signal end_turn
signal undo
signal settings_changed(speed: int, reduced: bool)  # speed: index into SPEEDS
signal cue(name: String)  # a sound for main to play (sound.gd)
signal levels_changed(music: float, sfx: float)  # linear 0..1
signal menu  # the Menu button: open the pause menu

const IDS := ["gather", "awaken", "spread", "tremor", "overgrow", "mist", "flood"]
const GROWTH := ["gather", "awaken", "spread"]
const INSTANT := ["gather", "awaken"]  # played on click; the other cards wait for a hex
const FACE := Vector2(300, 420)  # card face size (the frame PNGs at 1x)
const HAND_SCALE := 0.5
const ART := Rect2(18, 56, 264, 208)  # the frames' art window
## Each card's element: its frame (assets/cards/frame_<element>.png) and ink colours.
const ELEMENT := {"gather": "growth", "awaken": "growth", "spread": "growth", "tremor": "stone",
	"overgrow": "bloom", "mist": "mist", "flood": "water"}
const INK := {  # element -> [type line, footer number]
	"growth": [Color("e9e2c0"), Color("c9b98a")], "stone": [Color("ecdccb"), Color("b8aa9a")],
	"bloom": [Color("f0dde4"), Color("d0a8b4")], "mist": [Color("e2e0f2"), Color("aeaac4")],
	"water": [Color("cfe3f5"), Color("9fb4c8")]}
const HOLO_SPEED := 0.22  # holo sweeps per second on the enlarged card (0 under Reduced motion)
const LIFT := 18.0  # hovered / armed card rises this much
const ZOOM_LEFT := 324.0  # the enlarged card stays right of the status panel
const STEP_TITLES := ["Towns act", "Fields wear out", "Scars spread", "Towns recover", "Ships land",
	"The island decides", "New plans"]  # Rules.settle's steps, 1-based
const SPEEDS := ["1×", "2×", "Instant"]
const FLY_SECONDS := 0.55  # a played card's flight from the hand to its target: lift, then arc
const FLY_LIFT := 0.27  # the share of the flight spent lifting
## Each element's glow: the flying card's halo, trail and impact.
const GLOW := {"growth": Color("ffd36a"), "stone": Color("ffb347"), "bloom": Color("f6a8c8"),
	"mist": Color("d8dcff"), "water": Color("6fd0ff")}
const FLY_END := 0.12  # the flying card's scale when it lands
const FLAVOR := {
	"gather": "“Every leaf remembers the light.”",
	"awaken": "“The old wood opens its eyes.”",
	"spread": "“Where one root drinks, another follows.”",
	"tremor": "“The island turns over in its sleep.”",
	"overgrow": "“Fences are only suggestions.”",
	"mist": "“They woke, and the world was gone.”",
	"flood": "“The river remembers its old bed.”",
}

var cards := {}  # id -> Button (a card face, scaled into the hand)
var end_button := Button.new()
var undo_button := Button.new()
var speed_button := Button.new()
var motion_check := CheckButton.new()
var music_slider := HSlider.new()
var menu_button := Button.new()
var sound_slider := HSlider.new()
var _speed := 0  # SPEEDS index

var _serif := SystemFont.new()
var _serif_bold := SystemFont.new()
var _serif_italic := SystemFont.new()
var _hand := HBoxContainer.new()
var _zoom := Control.new()  # the enlarged card shown on hover
var _zoom_note := Label.new()
var _status := RichTextLabel.new()
var _log := RichTextLabel.new()
var _banner := Label.new()
var _state: GameState
var _resolving := false  # the settlers' turn is playing back
var _armed := ""
var _hovered := ""
var _holo := ShaderMaterial.new()  # the enlarged card's shine
var _soft: GradientTexture2D  # a soft round glow (the flight's halo, trail and impact)
var _ring: GradientTexture2D  # a thin bright ring (the impact)


func _init() -> void:
	for f in [_serif, _serif_bold, _serif_italic]:
		f.font_names = PackedStringArray(["Georgia", "Times New Roman", "serif"])
	_serif_bold.font_weight = 700
	_serif_italic.font_italic = true
	_holo.shader = load("res://shaders/holo.gdshader")
	_holo.set_shader_parameter("speed", HOLO_SPEED)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE  # clicks on empty space reach the board
	add_child(root)

	_hand.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_KEEP_SIZE)
	_hand.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hand.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hand.offset_bottom = -12
	_hand.add_theme_constant_override("separation", 8)
	_hand.mouse_filter = Control.MOUSE_FILTER_STOP  # gaps between cards don't click the board behind
	root.add_child(_hand)
	for id in IDS:
		if id == "tremor":  # a gap between growth and powers
			var gap := Control.new()
			gap.custom_minimum_size = Vector2(14, 0)
			gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_hand.add_child(gap)
		# Containers lay out by size, so the scaled card sits in a slot. The slot also covers the
		# lifted position, and hover follows the slot, so a lifting card can't leave the pointer.
		var slot := Control.new()
		slot.custom_minimum_size = FACE * HAND_SCALE + Vector2(0, LIFT)
		slot.mouse_filter = Control.MOUSE_FILTER_PASS
		slot.mouse_entered.connect(func(): hover(id))
		slot.mouse_exited.connect(func(): if _hovered == id: hover(""))
		_hand.add_child(slot)
		var b := Button.new()
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		b.size = FACE
		b.scale = Vector2.ONE * HAND_SCALE
		b.position.y = LIFT
		b.mouse_filter = Control.MOUSE_FILTER_PASS  # clicks press it; hover still reaches the slot
		b.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS  # 2x art drawn at 0.4
		for st in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
			b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
		_build_face(b, id)
		b.pressed.connect(func(): played.emit(id))
		slot.add_child(b)
		cards[id] = b

	_zoom.size = FACE
	_zoom.visible = false
	_zoom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_zoom_note.position = Vector2(0, -30)
	_zoom_note.size.x = FACE.x
	_zoom_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_zoom_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zoom_note.add_theme_font_size_override("font_size", 14)
	_zoom_note.add_theme_constant_override("outline_size", 6)
	_zoom_note.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_zoom.add_child(_zoom_note)

	var status := _panel(root)
	status.position = Vector2(12, 12)
	_status.bbcode_enabled = true
	_status.fit_content = true
	_status.custom_minimum_size.x = 276
	_status.add_theme_font_size_override("normal_font_size", 14)
	_status.add_theme_font_size_override("bold_font_size", 14)
	status.add_child(_status)

	var events := _panel(root)
	events.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	events.offset_left = -312
	events.offset_right = -12
	events.offset_top = 60  # under the Menu button
	menu_button.text = "☰  Menu"
	menu_button.tooltip_text = "Pause: resume, main menu or quit (Esc)"
	menu_button.focus_mode = Control.FOCUS_NONE
	menu_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	menu_button.offset_left = -132
	menu_button.offset_right = -12
	menu_button.offset_top = 12
	menu_button.offset_bottom = 50
	menu_button.add_theme_font_size_override("font_size", 15)
	var msb := StyleBoxFlat.new()
	msb.bg_color = Color(0.086, 0.118, 0.102, 0.9)
	msb.border_color = Color(1, 1, 1, 0.12)
	msb.set_border_width_all(1)
	msb.set_corner_radius_all(10)
	for st in ["normal", "hover", "pressed"]:
		var b := msb.duplicate() as StyleBoxFlat
		if st == "hover":
			b.bg_color = b.bg_color.lightened(0.12)
		menu_button.add_theme_stylebox_override(st, b)
	menu_button.add_theme_color_override("font_color", Color("f3efe2"))
	menu_button.pressed.connect(func(): menu.emit())
	root.add_child(menu_button)
	_log.bbcode_enabled = true
	_log.fit_content = true
	_log.custom_minimum_size.x = 276
	_log.add_theme_font_size_override("normal_font_size", 13)
	events.add_child(_log)

	var buttons := VBoxContainer.new()
	buttons.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_KEEP_SIZE)
	buttons.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	buttons.grow_vertical = Control.GROW_DIRECTION_BEGIN
	buttons.offset_right = -16
	buttons.offset_bottom = -16
	buttons.add_theme_constant_override("separation", 8)
	root.add_child(buttons)
	for pair in [["Music", music_slider], ["Sound", sound_slider]]:
		var row := HBoxContainer.new()
		var l := Label.new()
		l.text = pair[0]
		l.custom_minimum_size.x = 56
		l.add_theme_font_size_override("font_size", 13)
		l.add_theme_color_override("font_color", Color("f3efe2"))
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		l.add_theme_constant_override("outline_size", 4)
		var sl: HSlider = pair[1]
		sl.min_value = 0.0
		sl.max_value = 1.0
		sl.step = 0.01
		sl.value = 1.0
		sl.focus_mode = Control.FOCUS_NONE
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		sl.tooltip_text = "%s volume (M mutes everything)" % pair[0]
		sl.value_changed.connect(func(_v): levels_changed.emit(music_slider.value, sound_slider.value))
		row.add_child(l)
		row.add_child(sl)
		buttons.add_child(row)
	speed_button.text = "Speed: " + SPEEDS[0]
	speed_button.tooltip_text = "How fast the settlers' turn plays back"
	motion_check.text = "Reduced motion"
	for bt in [speed_button, motion_check]:
		bt.focus_mode = Control.FOCUS_NONE
		bt.add_theme_font_size_override("font_size", 13)
		bt.add_theme_color_override("font_color", Color("f3efe2"))
		bt.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		bt.add_theme_constant_override("outline_size", 4)
		buttons.add_child(bt)
	speed_button.pressed.connect(func():
		show_settings((_speed + 1) % SPEEDS.size(), motion_check.button_pressed)
		_emit_settings())
	motion_check.toggled.connect(func(on):
		_holo.set_shader_parameter("speed", 0.0 if on else HOLO_SPEED)  # the shine stops at once, not at the next launch
		_emit_settings())
	undo_button.text = "↶  Undo"
	end_button.text = "End turn  ⏎"
	for pair in [[undo_button, Color(0.09, 0.12, 0.1, 0.93), Color("f3efe2")], [end_button, Color("c8892f"), Color("1d1608")]]:
		var bt: Button = pair[0]
		bt.custom_minimum_size = Vector2(168, 44)
		bt.focus_mode = Control.FOCUS_NONE
		bt.add_theme_font_override("font", _serif_bold)
		bt.add_theme_font_size_override("font_size", 16)
		for st in ["normal", "hover", "pressed", "disabled"]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = pair[1].lightened(0.12) if st == "hover" else pair[1]
			if st == "disabled":
				sb.bg_color = Color(0.2, 0.2, 0.2, 0.7)
			sb.set_corner_radius_all(9)
			sb.border_color = Color(1, 1, 1, 0.18)
			sb.set_border_width_all(1)
			bt.add_theme_stylebox_override(st, sb)
		for c in ["font_color", "font_hover_color", "font_pressed_color"]:
			bt.add_theme_color_override(c, pair[2])
		bt.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.35))
		buttons.add_child(bt)
	undo_button.pressed.connect(func(): undo.emit())
	end_button.pressed.connect(func(): end_turn.emit())

	_banner.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_KEEP_SIZE)
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.offset_top = 16
	_banner.add_theme_font_size_override("font_size", 16)
	_banner.add_theme_color_override("font_color", Color("ffe066"))
	_banner.add_theme_constant_override("outline_size", 6)
	_banner.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_banner.visible = false
	root.add_child(_banner)
	root.add_child(_zoom)  # last: drawn over the panels


## What card `id` says and whether it can be played now (and if not, why). Pure.
static func card(s: GameState, id: String) -> Dictionary:
	var c := {"title": id.capitalize(), "cost": -1, "flavor": FLAVOR[id], "usable": false, "reason": ""}
	var reach := "%d of a root" % Rules.POWERS.get(id, {}).get("reach", Rules.RANGE)
	match id:
		"gather":
			c.type = "GROWTH"
			c.text = "Gain [b]%d energy[/b]." % Rules.GATHER_ENERGY
		"awaken":
			c.type = "GROWTH"
			var names := Rules.offer(s).map(func(p): return "[b]%s[/b]" % p.capitalize())
			var next: String = " or ".join(names) if not names.is_empty() else "[b]none left[/b]"
			c.text = "Learn a power: %s. Gain [b]%d energy[/b]." % [next, Rules.AWAKEN_ENERGY]
		"spread":
			c.type = "GROWTH · REACH %d" % Rules.SPREAD_REACH
			c.text = "Grow a root in untouched forest, meadow or hills within [b]%d[/b] of a root." % Rules.SPREAD_REACH
		"tremor":
			c.type = "POWER · A TOWN · RANGE %d" % Rules.POWERS[id].reach
			c.text = "The town loses [b]%d resolve[/b]. At 0 it leaves; its land falls to ruin." % Rules.TREMOR_DAMAGE
		"overgrow":
			c.type = "POWER · WORKED LAND · RANGE %d" % Rules.POWERS[id].reach
			c.text = "Cleared, farmed or scarred land grows wild. Its town loses [b]%d resolve[/b]." % Rules.OVERGROW_DAMAGE
		"mist":
			c.type = "POWER · A TOWN · RANGE %d" % Rules.POWERS[id].reach
			c.text = "A town about to act does [b]nothing[/b] this turn."
		"flood":
			c.type = "POWER · BY A RIVER · RANGE %d" % Rules.POWERS[id].reach
			c.text = "Farms and camps on the hex and around it are ruined. Each town that lost one loses [b]%d resolve[/b]." % Rules.FLOOD_DAMAGE
	var a := action(id)
	if id in GROWTH:
		c.reason = Rules.legal(s, a)
		if c.reason == Rules.NEED_PICK:  # the pick comes after the click
			c.reason = ""
		if id == "spread" and s.phase == GameState.Phase.GROWTH:  # legal wants a target; ask for any
			c.reason = "" if not Rules.targets(s, a).is_empty() else "no untouched land within %d of a root" % Rules.SPREAD_REACH
	else:
		c.cost = Rules.cost(s, id)
		a.target = Vector2i(1 << 20, 0)  # off the map: legal gives every refusal that comes before the target
		c.reason = Rules.legal(s, a)
		if c.reason == Rules.NEED_TARGET:
			c.reason = "" if not Rules.targets(s, action(id)).is_empty() else "no target within %s" % reach
	c.usable = c.reason == ""
	return c


## What clicking card `id` does, with `armed` the card waiting for a hex: {play: an action to take
## now or null, armed: the card waiting afterwards, refusal: why nothing happened or ""}. Pure.
static func click(s: GameState, armed: String, id: String) -> Dictionary:
	var c := card(s, id)
	if not c.usable:
		return {"play": null, "armed": armed, "refusal": c.reason}
	if id in INSTANT:
		return {"play": action(id), "armed": "", "refusal": ""}
	return {"play": null, "armed": "" if armed == id else id, "refusal": ""}


## Card for number key `k` (KEY_1 = the first card), or "".
static func for_key(k: int) -> String:
	var i := k - KEY_1
	return IDS[i] if i >= 0 and i < IDS.size() else ""


## The action card `id` plays, without its target.
static func action(id: String) -> Dictionary:
	return {"type": "growth", "option": id} if id in GROWTH else {"type": "power", "id": id}


## Redraws everything from the game.
func show_game(g) -> void:
	_state = g.state
	_resolving = g.resolving
	var s: GameState = g.state
	for id in IDS:
		var c := card(s, id)
		var b: Button = cards[id]
		b.disabled = not c.usable
		_fill(b, c)
		b.modulate = Color.WHITE if c.usable else Color(0.5, 0.5, 0.5, 0.85)
	_lift()
	end_button.disabled = s.phase != GameState.Phase.POWERS
	undo_button.disabled = g.log.is_empty()
	if g.resolving:
		for id in IDS:
			cards[id].disabled = true
			cards[id].modulate = Color(0.5, 0.5, 0.5, 0.85)
		end_button.disabled = true
		undo_button.disabled = true
		_banner.text = "Settlers' turn · %s    click the map or press Space to skip" % STEP_TITLES[maxi(g.step, 1) - 1]
		_banner.visible = true
	else:
		set_armed(_armed)
	_status.text = _status_text(g)
	var ev: Array = s.events.slice(-8)
	_log.text = "[color=#a9a391]EVENTS[/color]\n" + ("\n".join(ev) if not ev.is_empty() else "[i]nothing yet[/i]")
	if _hovered != "":
		hover(_hovered)


## A copy of card id's face flies from its hand slot to `to` (screen), shrinking and fading, then
## frees itself. Never blocks input.
## The cast: the card lifts and swells with its element's glow, arcs to `to` tilting into the turn
## with a trail of sparks, and bursts into a flash there (Impact).
func fly(id: String, to: Vector2, seconds := FLY_SECONDS) -> Control:
	var col: Color = GLOW[ELEMENT[id]]
	var c := Control.new()
	c.size = FACE
	c.pivot_offset = FACE / 2.0  # it turns and shrinks about its centre
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var glow := TextureRect.new()  # behind the face
	glow.name = "Glow"
	glow.texture = _soft_tex()
	glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	glow.stretch_mode = TextureRect.STRETCH_SCALE
	glow.size = FACE * 1.7
	glow.position = -FACE * 0.35
	glow.modulate = Color(col, 0.0)
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(glow)
	_build_face(c, id)
	if _state != null:
		_fill(c, card(_state, id))
	var trail := CPUParticles2D.new()
	trail.name = "Trail"
	trail.local_coords = false  # the sparks stay where they were shed
	trail.amount = 48
	trail.lifetime = 0.4
	trail.texture = _soft_tex()
	trail.position = FACE / 2.0
	trail.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	trail.emission_sphere_radius = 90.0
	trail.gravity = Vector2.ZERO
	trail.initial_velocity_min = 10.0
	trail.initial_velocity_max = 40.0
	trail.scale_amount_min = 0.12
	trail.scale_amount_max = 0.3
	trail.color = col
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.9))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	trail.color_ramp = fade
	trail.emitting = false  # it sheds sparks along the arc
	c.add_child(trail)
	var from: Button = cards[id]
	var start := (from.global_position if from.is_inside_tree() else Vector2.ZERO) + FACE * HAND_SCALE / 2.0
	c.position = start - FACE / 2.0
	c.scale = Vector2.ONE * HAND_SCALE
	add_child(c)
	var lift := seconds * FLY_LIFT
	var arc := seconds - lift
	var top := start + Vector2(0, -40)
	var bend := (top + to) / 2.0 + Vector2(0, -maxf(80.0, top.distance_to(to) * 0.35))
	var tw := c.create_tween().set_parallel()
	tw.tween_property(c, "position", top - FACE / 2.0, lift).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "scale", Vector2.ONE * HAND_SCALE * 1.25, lift).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(glow, "modulate:a", 0.85, lift)
	tw.chain().tween_callback(func(): trail.emitting = true)
	tw.chain().tween_method(func(t: float): _arc(c, top, bend, to, t), 0.0, 1.0, arc).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_property(c, "scale", Vector2.ONE * FLY_END, arc).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_property(c, "modulate:a", 0.0, arc * 0.35).set_delay(arc * 0.65)
	tw.chain().tween_callback(func():
		_impact(to, col)
		c.queue_free())
	return c


## The flying card at t (0..1) along the curve a -> d bending through b, tilted into the turn.
func _arc(c: Control, a: Vector2, b: Vector2, d: Vector2, t: float) -> void:
	var p := a.lerp(b, t).lerp(b.lerp(d, t), t)
	c.position = p - FACE / 2.0
	var dir := (b - a).lerp(d - b, t)
	c.rotation = clampf(atan2(dir.x, -dir.y) * 0.3, -0.25, 0.25) * smoothstep(0.0, 0.25, t)  # eases into the tilt


## A flash and a widening ring of the element's colour where a card lands; frees itself.
func _impact(at: Vector2, col: Color) -> void:
	var n := TextureRect.new()
	n.name = "Impact"
	n.texture = _soft_tex()
	n.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	n.stretch_mode = TextureRect.STRETCH_SCALE
	n.size = Vector2(160, 160)
	n.pivot_offset = n.size / 2.0
	n.position = at - n.size / 2.0
	n.modulate = Color(col.lightened(0.3), 0.95)
	n.scale = Vector2.ONE * 0.3
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ring := TextureRect.new()  # widens with the flash
	ring.texture = _ring_tex()
	ring.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ring.stretch_mode = TextureRect.STRETCH_SCALE
	ring.size = n.size
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	n.add_child(ring)
	var old := get_node_or_null("Impact")  # one at a time: a quick second play replaces it
	if old != null:
		old.name = "ImpactOld"
	add_child(n)
	n.name = "Impact"
	var tw := n.create_tween().set_parallel()
	tw.tween_property(n, "scale", Vector2.ONE * 1.4, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(n, "modulate:a", 0.0, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(n.queue_free)


func _ring_tex() -> GradientTexture2D:
	if _ring == null:
		_ring = _soft_tex().duplicate()
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.72, 0.84, 0.96])
		g.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0), Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
		_ring.gradient = g
	return _ring


func _soft_tex() -> GradientTexture2D:
	if _soft == null:
		_soft = GradientTexture2D.new()
		_soft.width = 128
		_soft.height = 128
		_soft.fill = GradientTexture2D.FILL_RADIAL
		_soft.fill_from = Vector2(0.5, 0.5)
		_soft.fill_to = Vector2(1.0, 0.5)
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.add_point(0.35, Color(1, 1, 1, 0.55))
		g.set_color(g.get_point_count() - 1, Color(1, 1, 1, 0))
		_soft.gradient = g
	return _soft


## Where Gather and Awaken fly to: the energy line of the status panel.
func energy_point() -> Vector2:
	var r := _status.get_global_rect()
	return r.position + Vector2(minf(70.0, r.size.x * 0.5), minf(78.0, r.size.y * 0.5))


## Shows the playback settings without emitting settings_changed.
func show_settings(speed: int, reduced: bool) -> void:
	_speed = speed
	speed_button.text = "Speed: " + SPEEDS[speed]
	motion_check.set_pressed_no_signal(reduced)
	_holo.set_shader_parameter("speed", 0.0 if reduced else HOLO_SPEED)


## Shows the volume levels without emitting levels_changed.
func show_levels(music: float, sfx: float) -> void:
	music_slider.set_value_no_signal(music)
	sound_slider.set_value_no_signal(sfx)


func _emit_settings() -> void:
	settings_changed.emit(_speed, motion_check.button_pressed)


## Marks card `id` as waiting for a target ("" for none).
func set_armed(id: String) -> void:
	_armed = id
	_banner.visible = id != ""
	if id != "":
		_banner.text = "%s: click a highlighted hex    Esc / right-click cancels" % id.capitalize()
	_lift()


func hover(id: String) -> void:
	if id != "" and id != _hovered:
		cue.emit("hover")
	_hovered = id
	_lift()
	_zoom.visible = id != "" and _state != null
	if not _zoom.visible:
		return
	if _zoom.get_child_count() == 1:  # built on first use
		_build_face(_zoom, "")
		(_zoom.get_node("Art") as TextureRect).material = _holo
		_zoom.move_child(_zoom_note, -1)
	var c := card(_state, id)
	if _resolving:
		c.usable = false
		c.reason = "the settlers are still moving"
	(_zoom.get_node("Art") as TextureRect).texture = load("res://assets/cards/%s.png" % id)
	_dress(_zoom, id)
	_fill(_zoom, c)
	if c.usable:
		if id == _armed:
			_zoom_note.text = "Click a highlighted hex · click the card again to cancel"
		else:
			_zoom_note.text = "Click to play" if id in INSTANT else "Click, then click a highlighted hex"
		_zoom_note.add_theme_color_override("font_color", Color("cfe8b0"))
	else:
		_zoom_note.text = "Can't play: " + c.reason
		_zoom_note.add_theme_color_override("font_color", Color("ff9a8a"))
	var b: Button = cards[id]
	var vp := b.get_viewport_rect().size if b.is_inside_tree() else Vector2(1600, 900)
	var x := b.get_global_rect().get_center().x - FACE.x / 2.0
	_zoom.position = Vector2(clampf(x, ZOOM_LEFT, vp.x - FACE.x - 8), vp.y - FACE.y * HAND_SCALE - FACE.y - 40)


func _lift() -> void:
	for k in cards:
		cards[k].position.y = 0.0 if k == _hovered or k == _armed else LIFT


## The card face's children, at FACE size: art, frame, title, cost gem, type line, rules, flavor, number.
func _build_face(parent: Control, id: String) -> void:
	var art := TextureRect.new()
	art.name = "Art"
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE  # before size: otherwise the texture's size is the minimum
	art.stretch_mode = TextureRect.STRETCH_SCALE
	art.position = ART.position
	art.size = ART.size
	if id != "":
		art.texture = load("res://assets/cards/%s.png" % id)
	parent.add_child(art)
	var frame := TextureRect.new()
	frame.name = "Frame"
	frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	frame.stretch_mode = TextureRect.STRETCH_SCALE
	frame.size = FACE
	parent.add_child(frame)
	var title := _label(parent, "Title", Rect2(40, 17, 200, 32), _serif_bold, 23, Color("f4f8ff"))
	title.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.07, 0.9))
	title.add_theme_constant_override("outline_size", 5)
	var gem := _label(parent, "Gem", Rect2(249, 16, 34, 34), _serif_bold, 20, Color.WHITE)
	gem.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gem.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	gem.add_theme_constant_override("outline_size", 4)
	var ty := _label(parent, "Type", Rect2(35, 274, 230, 18), _serif, 10, Color.WHITE)
	ty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var text := RichTextLabel.new()
	text.name = "Text"
	text.bbcode_enabled = true
	text.scroll_active = false
	text.position = Vector2(30, 304)
	text.size = Vector2(240, 58)
	text.add_theme_font_override("normal_font", _serif)
	text.add_theme_font_override("bold_font", _serif_bold)
	text.add_theme_font_size_override("normal_font_size", 13)
	text.add_theme_font_size_override("bold_font_size", 13)
	text.add_theme_color_override("default_color", Color("1b2633"))
	parent.add_child(text)
	var fl := _label(parent, "Flavor", Rect2(30, 364, 240, 24), _serif_italic, 11, Color("4a5a6a"))
	fl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var num := _label(parent, "Number", Rect2(200, 391, 78, 14), _serif, 8, Color.WHITE)
	num.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if id != "":
		_dress(parent, id)
	for n in parent.get_children():
		if n is Control:
			n.mouse_filter = Control.MOUSE_FILTER_IGNORE


## Puts card id's element on a face: its frame, number and inks.
func _dress(face: Control, id: String) -> void:
	var e: String = ELEMENT[id]
	(face.get_node("Frame") as TextureRect).texture = load("res://assets/cards/frame_%s.png" % e)
	(face.get_node("Type") as Label).add_theme_color_override("font_color", INK[e][0])
	var num := face.get_node("Number") as Label
	num.text = "%d / %d" % [IDS.find(id) + 1, IDS.size()]
	num.add_theme_color_override("font_color", INK[e][1])


func _label(parent: Control, n: String, r: Rect2, font: Font, px: int, col: Color) -> Label:
	var l := Label.new()
	l.name = n
	l.position = r.position
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", col)
	l.size = r.size  # after the font size: a size set first is clamped to the default font's height
	parent.add_child(l)
	return l


func _fill(face: Control, c: Dictionary) -> void:
	(face.get_node("Title") as Label).text = c.title
	(face.get_node("Gem") as Label).text = str(c.cost) if c.cost >= 0 else "✦"
	(face.get_node("Type") as Label).text = c.type
	(face.get_node("Text") as RichTextLabel).text = c.text
	(face.get_node("Flavor") as Label).text = c.flavor


func _panel(root: Control) -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size.x = 300
	p.mouse_filter = Control.MOUSE_FILTER_STOP  # its padding doesn't click the board behind
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.086, 0.118, 0.102, 0.9)
	sb.border_color = Color(1, 1, 1, 0.12)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(12)
	p.add_theme_stylebox_override("panel", sb)
	root.add_child(p)
	return p


func _status_text(g) -> String:
	var s: GameState = g.state
	var over := s.phase == GameState.Phase.OVER
	var phase: String = GameState.Phase.keys()[s.phase]
	var out := ("[color=#ffd34d]PLAYTEST[/color] · " if g.playtest else "") + "[color=#b9d7a8]SEED %d[/color]\n[font_size=24][b]Turn %d[/b][/font_size] of %d   [color=#9fd38a]%s[/color]\n" % [s.seed, s.turn, Rules.LAST_TURN, phase]
	var next := "" if over or g.resolving else "  [color=#9fd38a]+%d next turn[/color]" % (g.preview().energy - s.energy)
	out += "Energy [b]%d[/b]%s\n" % [s.energy, next]
	var sl := Rules.scar_land(s)
	var limit := Rules.scar_limit(sl.y)
	var bar := ceili(10.0 * mini(sl.x, limit) / maxi(limit, 1))
	out += "Roots [b]%d[/b]    Scars [b]%d[/b] [color=#a9a391]of %d to lose[/color]\n" % [s.roots.size(), sl.x, limit]
	out += "[color=#d8644f]%s[/color][color=#555]%s[/color]\n" % ["▰".repeat(bar), "▱".repeat(10 - bar)]
	out += "[color=#a9a391]TOWNS[/color]\n"
	if s.towns.is_empty():
		out += "[i]none yet[/i]\n"
	for t in s.towns:
		if not t.alive:
			out += "Town %d  [color=#a9a391]left[/color]\n" % t.id
			continue
		var pips := "[color=#e6c45a]%s[/color][color=#555]%s[/color]" % ["■".repeat(t.resolve), "■".repeat(Rules.MAX_RESOLVE - t.resolve)]
		out += "Town %d  %s  [color=#f0cf5a]%s[/color]\n" % [t.id, pips, "…" if g.resolving else t.intent.kind + " next"]
	for l in s.landings:
		out += "[color=#ffb066]⚑ Settlers land at %s after this turn[/color]\n" % [l.hex]
	if over:
		out += "\n[b]GAME OVER: %s[/b] (%s)\n" % [GameState.Result.keys()[s.result], s.reason]
	if g.refusal != "":
		out += "\n[color=#ff9a8a]%s[/color]\n" % g.refusal
	out += "\n[color=#7d7868][font_size=12]WASD / right-drag pan · wheel zoom · Q/E rotate · N new game · P playtest · M mute[/font_size][/color]"
	return out
