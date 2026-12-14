extends CanvasLayer
## The main menu (over the turning island at launch) and the in-game pause menu. View only: it
## emits what was chosen; main.gd acts on it. New game opens the spirit select panel.

const Rules = preload("res://scripts/rules.gd")
const Hud = preload("res://scripts/hud.gd")

signal awakening
signal journal
signal new_game
signal load_game
signal playtest
signal quit
signal resume
signal to_menu
signal cue(name: String)  # a sound for main to play (sound.gd)
signal begin(spirit: String)  # the select panel's Begin

var new_button := Button.new()
var load_button := Button.new()
var playtest_button := Button.new()
var quit_button := Button.new()
var resume_button := Button.new()
var menu_button := Button.new()
var quit_pause_button := Button.new()
var _main := Control.new()
var _pause := Control.new()  # a dimmed screen with the pause panel in the middle
var _serif := SystemFont.new()
var _note := Label.new()
var _main_note := Label.new()  # why Load game failed, under the buttons
var _serif_bold := SystemFont.new()
var _serif_italic := SystemFont.new()
var begin_button := Button.new()
var back_button := Button.new()
var spirit_cards := {}  # spirit id -> Button (its card on the select panel)
var selected := "moss"  # the spirit Begin starts
var _select := Control.new()  # a dimmed screen with a card per spirit


func _init() -> void:
	layer = 10  # above the HUD
	for f in [_serif, _serif_bold, _serif_italic]:
		f.font_names = PackedStringArray(["Georgia", "Times New Roman", "serif"])
	_serif_bold.font_weight = 700
	_serif_italic.font_italic = true

	# main menu: title and buttons on the left, over the island
	var shade := TextureRect.new()  # a dark band fading to the right, so the buttons read on any island
	var g := Gradient.new()
	g.set_color(0, Color(0.04, 0.06, 0.05, 0.72))
	g.set_color(1, Color(0.04, 0.06, 0.05, 0.0))
	g.add_point(0.55, Color(0.04, 0.06, 0.05, 0.6))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.width = 256
	gt.height = 4
	shade.texture = gt
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	shade.offset_right = 760
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_main.add_child(shade)
	_main.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_main.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var col := VBoxContainer.new()
	col.position = Vector2(96, 0)
	col.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	col.offset_left = 96
	col.offset_top = -190
	col.add_theme_constant_override("separation", 14)
	shade.add_child(col)
	var title := Label.new()
	title.text = "Rootwake"
	title.add_theme_font_override("font", _serif_bold)
	title.add_theme_font_size_override("font_size", 64)
	title.add_theme_color_override("font_color", Color("f3efe2"))
	title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	title.add_theme_constant_override("outline_size", 8)
	col.add_child(title)
	var sub := Label.new()
	sub.text = "An island remembers."
	sub.add_theme_font_override("font", _serif)
	sub.add_theme_font_size_override("font_size", 18)
	sub.add_theme_color_override("font_color", Color("b9d7a8"))
	col.add_child(sub)
	var gap := Control.new()
	gap.custom_minimum_size.y = 24
	col.add_child(gap)
	for pair in [[new_button, "New game", new_game], [load_button, "Load game", load_game],
			[playtest_button, "Playtest", playtest], [quit_button, "Quit", quit]]:
		col.add_child(_button(pair[0], pair[1], pair[2].emit, pair[0] == new_button))
	_main_note.add_theme_font_size_override("font_size", 15)
	_main_note.add_theme_color_override("font_color", Color("e8b4a0"))
	col.add_child(_main_note)

	# pause menu
	_pause.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause.mouse_filter = Control.MOUSE_FILTER_STOP  # the board behind takes no clicks
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause.add_child(dim)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.086, 0.118, 0.102, 0.95)
	sb.border_color = Color(1, 1, 1, 0.12)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", sb)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_pause.add_child(panel)
	var pcol := VBoxContainer.new()
	pcol.add_theme_constant_override("separation", 12)
	panel.add_child(pcol)
	var ptitle := Label.new()
	ptitle.text = "Paused"
	ptitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ptitle.add_theme_font_override("font", _serif_bold)
	ptitle.add_theme_font_size_override("font_size", 28)
	ptitle.add_theme_color_override("font_color", Color("f3efe2"))
	pcol.add_child(ptitle)
	for pair in [[resume_button, "Resume", resume], [menu_button, "Main menu", to_menu],
			[quit_pause_button, "Quit to desktop", quit]]:
		pcol.add_child(_button(pair[0], pair[1], pair[2].emit, pair[0] == resume_button))
	var note := _note
	note.text = "Your game is saved automatically."
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.add_theme_font_size_override("font_size", 13)
	note.add_theme_color_override("font_color", Color("9a9484"))
	pcol.add_child(note)

	_build_select()
	add_child(_main)
	add_child(_pause)
	add_child(_select)
	hide_all()


## The select panel: a card per spirit (portrait, name, trait, starting powers, how it plays), then
## Back and Begin.
func _build_select() -> void:
	_select.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_select.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.04, 0.03, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_select.add_child(dim)
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	col.grow_horizontal = Control.GROW_DIRECTION_BOTH
	col.grow_vertical = Control.GROW_DIRECTION_BOTH
	col.add_theme_constant_override("separation", 10)
	_select.add_child(col)
	col.add_child(_text("Choose a spirit", _serif_bold, 44, Color("f3efe2"), true))
	col.add_child(_text("Each spirit starts with two powers and bends one rule. Awaken offers the others.", _serif, 18, Color("b9d7a8"), true))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	col.add_child(row)
	for id in Rules.SPIRITS:
		var card := _spirit_card(id)
		card.pressed.connect(func():
			cue.emit("click")
			_pick(id))
		row.add_child(card)
		spirit_cards[id] = card
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 16)
	buttons.add_child(_button(back_button, "Back", back, false))
	buttons.add_child(_button(Button.new(), "Journal", journal.emit, false))
	buttons.add_child(_button(Button.new(), "Awakening", awakening.emit, false))
	buttons.add_child(_button(begin_button, "Begin", func(): begin.emit(selected), true))
	col.add_child(buttons)


func _spirit_card(id: String) -> Button:
	var sp: Dictionary = Hud.SPIRITS[id]
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(380, 0)
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 2
	v.offset_right = -2
	v.offset_top = 2
	v.add_theme_constant_override("separation", 6)
	b.add_child(v)
	var art := TextureRect.new()
	art.texture = load("res://assets/spirits/%s.png" % id)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.custom_minimum_size = Vector2(376, 209)
	art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	v.add_child(art)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 4)
	var pad := MarginContainer.new()
	for side in ["left", "right"]:
		pad.add_theme_constant_override("margin_" + side, 20)
	pad.add_theme_constant_override("margin_bottom", 18)
	pad.add_child(body)
	v.add_child(pad)
	body.add_child(_text(sp.name, _serif_bold, 32, Color("f3efe2")))
	body.add_child(_text(sp.epithet, _serif_italic, 16, Color("b9d7a8")))
	var starts: Array = Rules.SPIRITS[id].start.map(func(p): return p.capitalize())
	for pair in [["TRAIT · " + sp.trait.to_upper(), Hud.trait_text(id)], ["STARTS WITH", " · ".join(starts)], ["PLAYS LIKE", sp.plays]]:
		body.add_child(_text(pair[0], _serif_bold, 12, Color("e6c45a")))
		body.add_child(_text(pair[1], _serif, 16, Color("ece6d4")))
	b.custom_minimum_size.y = 520
	for n in b.find_children("*", "Control", true, false):
		n.mouse_filter = Control.MOUSE_FILTER_IGNORE  # the card takes the click
	return b


func _text(t: String, font: Font, px: int, col: Color, centred := false) -> Label:
	var l := Label.new()
	l.text = t
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 336
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", col)
	if centred:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
		l.add_theme_constant_override("outline_size", 6)
	return l


## Marks spirit `id` chosen: a gold frame on its card, a quiet one on the others.
func _pick(id: String) -> void:
	selected = id
	for k in spirit_cards:
		var on: bool = k == id
		for st in ["normal", "hover", "pressed"]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.07, 0.1, 0.085, 0.97) if st != "hover" else Color(0.1, 0.13, 0.11, 0.97)
			sb.border_color = Color("e6c45a") if on else Color(1, 1, 1, 0.14)
			sb.set_border_width_all(3 if on else 1)
			sb.set_corner_radius_all(14)
			spirit_cards[k].add_theme_stylebox_override(st, sb)


func _button(b: Button, text: String, on_press: Callable, primary: bool) -> Button:
	b.text = text
	b.custom_minimum_size = Vector2(260, 52)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", _serif_bold)
	b.add_theme_font_size_override("font_size", 20)
	var base := Color("c8892f") if primary else Color(0.09, 0.12, 0.1, 0.93)
	for st in ["normal", "hover", "pressed", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = base.lightened(0.12) if st == "hover" else base
		if st == "disabled":
			sb.bg_color = Color(0.2, 0.2, 0.2, 0.6)
		sb.set_corner_radius_all(10)
		sb.border_color = Color(1, 1, 1, 0.18)
		sb.set_border_width_all(1)
		b.add_theme_stylebox_override(st, sb)
	var fg := Color("1d1608") if primary else Color("f3efe2")
	for c in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(c, fg)
	b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.35))
	b.pressed.connect(func():
		cue.emit("click")
		on_press.call())
	return b


func show_main(can_load: bool, note := "") -> void:
	_main_note.text = note
	_main_note.visible = note != ""
	load_button.disabled = not can_load
	load_button.tooltip_text = "" if can_load else "No saved game yet"
	_main.visible = true
	_pause.visible = false
	_select.visible = false


## The spirit select panel, `spirit` chosen.
func show_select(spirit: String) -> void:
	_pick(spirit if spirit_cards.has(spirit) else "moss")
	_main.visible = false
	_pause.visible = false
	_select.visible = true


## Back from the select panel to the main menu.
func back() -> void:
	_select.visible = false
	_main.visible = true


## `saved`: false in a playtest, which never saves.
func show_pause(saved := true) -> void:
	_note.text = "Your game is saved automatically." if saved else "Playtests aren't saved."
	_main.visible = false
	_pause.visible = true
	_select.visible = false


func hide_all() -> void:
	_main.visible = false
	_pause.visible = false
	_select.visible = false


func main_visible() -> bool:
	return _main.visible


func pause_visible() -> bool:
	return _pause.visible


func select_visible() -> bool:
	return _select.visible
