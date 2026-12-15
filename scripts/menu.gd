extends CanvasLayer
## The main menu (over the turning island at launch) and the in-game pause menu. View only: it
## emits what was chosen; main.gd acts on it. New game opens the spirit select panel.

const Rules = preload("res://scripts/rules.gd")
const Hud = preload("res://scripts/hud.gd")

const Art = preload("res://scripts/menu_art.gd")
signal expedition
signal settings
signal records
signal awakening
var reduced := false
var backdrop := Art.new(true)
var progress := Label.new()
var continuation: Label
var new_heading := VBoxContainer.new()  # "New game" over the modes, only when Continue shows
const Sigil = preload("res://scripts/menu_sigil.gd")
var ranks := {}
var auras := {}
var entrance: Tween
var player
var navigation := VBoxContainer.new()
var modes := []
var active_mode: Button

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

	_main.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_main.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_main.add_child(backdrop)
	var col := navigation
	col.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	col.offset_left = 72
	col.offset_top = -285
	col.custom_minimum_size.x = 532
	col.add_theme_constant_override("separation", 10)
	_main.add_child(col)
	var title := _text("Rootwake", _serif_bold, 103, Color("ffedbe"), true)
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.add_theme_constant_override("outline_size", 0)
	title.add_theme_color_override("font_shadow_color", Color("000805bb"))
	title.add_theme_constant_override("shadow_offset_y", 5)
	col.add_child(title)
	var motto := _text("An island remembers.", _serif_italic, 24, Color("c7d7c5"), true)
	motto.add_theme_constant_override("outline_size", 0)
	col.add_child(motto)
	var gap := Control.new()
	gap.custom_minimum_size.y = 15
	col.add_child(gap)
	for pair in [[load_button, "Continue", load_game, "Return to your saved island"],
			[new_button, "Classic", new_game, "One island with standard rules"],
			[Button.new(), "Awakening", awakening, "One island • Pick relics and difficulty"],
			[Button.new(), "Expedition", expedition, "3, 5 or 8 islands • Keep your powers"]]:
		var b := _button(pair[0], "", pair[2].emit, false)
		b.accessibility_name = pair[1]
		b.custom_minimum_size = Vector2(480, 83)
		b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var glyph := Sigil.new(pair[1])
		glyph.position = Vector2(22, 17)
		glyph.custom_minimum_size = Vector2(50,50)
		b.add_child(glyph)
		var name_label := _text(pair[1], _serif_bold, 28, Color("fff1d4"))
		name_label.position = Vector2(90, 6)
		b.add_child(name_label)
		var desc := _text(pair[3], _serif, 17, Color("c0d7ca"))
		desc.custom_minimum_size.x = 365
		desc.position = Vector2(90, 48)
		b.add_child(desc)
		if b == load_button:
			continuation = desc
		var arrow := _text("›", _serif, 38, Color("eed599"))
		arrow.custom_minimum_size.x = 24
		arrow.position = Vector2(436, 9)
		b.add_child(arrow)
		b.gui_input.connect(func(event):
			if event is InputEventMouseMotion and event.relative != Vector2.ZERO:
				b.grab_focus(true))
		b.focus_entered.connect(func(): _highlight(b))
		col.add_child(b)
		modes.append(b)
		if b == load_button:
			_build_new_heading()
			col.add_child(new_heading)
	for group in [[[Button.new(), "Journal", journal], [Button.new(), "Records", records]],
			[[playtest_button, "Playtest", playtest], [Button.new(), "Settings", settings], [quit_button, "Quit", quit]]]:
		var links := HBoxContainer.new()
		links.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		links.add_theme_constant_override("separation", 16)
		col.add_child(links)
		for link in group:
			var button := _button(link[0], link[1], link[2].emit, false)
			button.custom_minimum_size = Vector2(216 if group.size() == 2 else 135, 42)
			button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			button.add_theme_font_size_override("font_size", 20 if group.size() == 2 else 17)
			button.add_theme_color_override("font_color", Color("f0d8a4") if group.size() == 2 else Color("bad0c4"))
			for state in ["normal","hover","pressed"]:
				var style := StyleBoxFlat.new()
				style.bg_color = Color("ebd59c17") if state != "normal" else Color.TRANSPARENT
				style.border_color = Color("b3996080")
				style.border_width_top = 1 if group.size() == 2 else 0
				button.add_theme_stylebox_override(state, style)
			links.add_child(button)
	playtest_button.tooltip_text = "Try a prepared position. Progress is not saved."
	for field in [progress, _main_note]:
		field.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		field.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		field.add_theme_font_override("font", _serif)
		field.add_theme_font_size_override("font_size", 16)
		field.add_theme_color_override("font_color", Color("dbbd81") if field == progress else Color("ffc5ac"))
		col.add_child(field)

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
	for pair in [[resume_button, "Resume", resume], [Button.new(), "Settings", settings], [menu_button, "Main menu", to_menu],
			[quit_pause_button, "Quit to desktop", quit]]:
		pcol.add_child(_button(pair[0], pair[1], pair[2].emit, pair[0] == resume_button))
	var note := _note
	note.text = "Your game is saved automatically."
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.add_theme_font_size_override("font_size", 13)
	note.add_theme_color_override("font_color", Color("c7c3b9"))
	pcol.add_child(note)

	_build_select()
	add_child(_main)
	add_child(_pause)
	add_child(_select)
	hide_all()


## A section label, not a button: small muted caps and a rule, flush with the cards' edge.
func _build_new_heading() -> void:
	new_heading.custom_minimum_size.x = 480
	new_heading.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	new_heading.add_theme_constant_override("separation", 0)
	var gap := Control.new()
	gap.custom_minimum_size.y = 8
	new_heading.add_child(gap)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	new_heading.add_child(line)
	var caps := _text("NEW GAME", _serif_bold, 14, Color("9fb8ab"))
	caps.autowrap_mode = TextServer.AUTOWRAP_OFF
	caps.custom_minimum_size.x = 0
	line.add_child(caps)
	var rule := ColorRect.new()
	rule.color = Color("97a99159")
	rule.custom_minimum_size.y = 1
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(rule)
	new_heading.add_child(_text("Starting one replaces the saved game after your first move.", _serif, 15, Color("9fb8ab")))
	for n in [new_heading] + new_heading.find_children("*", "Control", true, false):
		n.mouse_filter = Control.MOUSE_FILTER_IGNORE


## The select panel: a card per spirit (portrait, name, trait, starting powers, how it plays), then
## Back and Begin.
func _build_select() -> void:
	_select.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_select.mouse_filter = Control.MOUSE_FILTER_STOP
	_select.add_child(Art.new())
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	col.grow_horizontal = Control.GROW_DIRECTION_BOTH
	col.grow_vertical = Control.GROW_DIRECTION_BOTH
	col.add_theme_constant_override("separation", 10)
	_select.add_child(col)
	col.add_child(_text("C L A S S I C     /     S I N G L E   I S L A N D", _serif, 15, Color("e8c586"), true))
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
			_pick(id)
			cue.emit({"moss":"leaves","tide":"water","cairn":"rumble"}[id]))
		row.add_child(card)
		spirit_cards[id] = card
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 16)
	buttons.add_child(_button(back_button, "Back", back, false))
	buttons.add_child(_button(begin_button, "Begin", func(): begin.emit(selected), true))
	col.add_child(buttons)
	# Without these, Left from Begin lands on the Tide card above, not Back.
	back_button.focus_neighbor_right = back_button.get_path_to(begin_button)
	begin_button.focus_neighbor_left = begin_button.get_path_to(back_button)
	# These tall cards are closer to the footer than to one another. Keep
	# horizontal keyboard navigation on the portrait row.
	var cards := spirit_cards.values()
	for i in cards.size():
		var card: Button = cards[i]
		card.focus_neighbor_left = card.get_path_to(cards[posmod(i - 1, cards.size())])
		card.focus_neighbor_right = card.get_path_to(cards[(i + 1) % cards.size()])
		card.focus_neighbor_bottom = card.get_path_to(begin_button)


func _spirit_card(id: String) -> Button:
	var sp: Dictionary = Hud.SPIRITS[id]
	var b := Button.new()
	b.focus_mode = Control.FOCUS_ALL
	b.accessibility_name = sp.name
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.set_corner_radius_all(14)
	focus.border_color = Color("fff1be")
	focus.set_border_width_all(3)
	focus.set_expand_margin_all(4)
	b.add_theme_stylebox_override("focus", focus)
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
	var aura := preload("res://scripts/spirit_aura.gd").new(id)
	art.add_child(aura)
	auras[id] = aura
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
	for pair in [["TRAIT · " + sp.trait.to_upper(), Hud.trait_text(id)], ["STARTS WITH", " · ".join(starts)], ["PLAYS LIKE", sp.plays], ["DIFFICULTY", sp.difficulty.to_upper()]]:
		body.add_child(_text(pair[0], _serif_bold, 12, Color("e6c45a")))
		body.add_child(_text(pair[1], _serif, 16, Color("ece6d4")))
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(spacer)
	var rank := _text("", _serif_bold, 15, Color("f1c97f"))
	body.add_child(rank)
	ranks[id] = rank
	b.custom_minimum_size.y = 552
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
	_select.get_child(0).landscape(id)
	for k in spirit_cards:
		var on: bool = k == id
		auras[k].visible = on and not reduced
		spirit_cards[k].modulate = Color.WHITE if on else Color("e2ebe8")
		var accent := Color({"moss":"badd86","tide":"82d7f1","cairn":"f8c477"}[k])
		for st in ["normal", "hover", "pressed"]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.07, 0.1, 0.085, 0.97) if st != "hover" else Color(0.1, 0.13, 0.11, 0.97)
			sb.border_color = accent if on or st == "hover" else Color(1, 1, 1, 0.18)
			sb.shadow_color = Color(accent,0.24)
			sb.shadow_size = 14 if on else 0
			sb.set_border_width_all(3 if on else 1)
			sb.set_corner_radius_all(14)
			spirit_cards[k].add_theme_stylebox_override(st, sb)


func _button(b: Button, text: String, on_press: Callable, primary: bool) -> Button:
	b.text = text
	b.custom_minimum_size = Vector2(260, 52)
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_override("font", _serif_bold)
	b.add_theme_font_size_override("font_size", 20)
	var base := Color("e7c383") if primary else Color("102c27f7")
	for st in ["normal", "hover", "pressed", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = base.lightened(0.12) if st == "hover" else base
		if st == "disabled":
			sb.bg_color = Color(0.2, 0.2, 0.2, 0.6)
		sb.set_corner_radius_all(5)
		sb.border_color = Color("fce3a5") if primary or st == "hover" else Color("547368")
		sb.set_border_width_all(1)
		b.add_theme_stylebox_override(st, sb)
	var fg := Color("1d1608") if primary else Color("f3efe2")
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(c, fg)
	b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.35))
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = Color("ffe6ab")
	focus.set_border_width_all(2)
	focus.set_expand_margin_all(2)
	b.add_theme_stylebox_override("focus", focus)
	b.mouse_entered.connect(func():
		if not b.disabled: cue.emit("hover"))
	b.pressed.connect(func():
		cue.emit("click")
		on_press.call())
	return b


func show_main(can_load: bool, note := "", saved_title := "") -> void:
	_main_note.text = note
	_main_note.visible = note != ""
	continuation.text = saved_title if saved_title else "Return to your saved island"
	load_button.visible = can_load
	load_button.disabled = not can_load
	new_heading.visible = can_load
	backdrop.lift = 60.0 if can_load else 0.0
	backdrop.queue_redraw()  # not redrawn each frame under Reduced motion
	navigation.offset_top = -285 - backdrop.lift  # room for the heading
	if player:
		progress.text = "%d of 6 spirits    ·    %d achievements" % [(Rules.SPIRITS.keys() + Rules.A.EXTRA.keys()).filter(player.available).size(), player.journal.Achievements.size()]
	progress.visible = player != null and (player.journal.Achievements.size() > 0 or player.journal.Spirits.size() > 0)
	_highlight(load_button if can_load else new_button)
	backdrop.still = reduced
	# The island arrives behind the controls. Keep the first frame fully legible.
	navigation.modulate.a = 1.0
	load_button.tooltip_text = "" if can_load else "No saved game yet"
	_main.visible = true
	_pause.visible = false
	_select.visible = false
	restore_focus()


func restore_focus() -> void:
	if not is_inside_tree() or not visible:
		return
	if main_visible():
		(load_button if load_button.visible else new_button).grab_focus(true)
	elif pause_visible():
		resume_button.grab_focus()
	elif select_visible():
		spirit_cards[selected].grab_focus()


## The spirit select panel, `spirit` chosen.
func show_select(spirit: String) -> void:
	for id in ranks:
		ranks[id].text = "Mastery   %d / 10" % (player.mastery(id) if player else 1)
	_reveal(_select)
	_pick(spirit if spirit_cards.has(spirit) else "moss")
	_main.visible = false
	_pause.visible = false
	_select.visible = true
	restore_focus()


## Back from the select panel to the main menu.
func back() -> void:
	_select.visible = false
	_main.visible = true
	restore_focus()


## `saved`: false in a playtest, which never saves.
func show_pause(saved := true) -> void:
	_note.text = "Your game is saved automatically." if saved else "Progress is not saved."
	_main.visible = false
	_pause.visible = true
	_select.visible = false
	restore_focus()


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


func reveal_panel(target: Control) -> void:
	if reduced or not target.is_inside_tree():
		return
	if target.has_meta("fade"):
		var previous: Tween = target.get_meta("fade")
		previous.kill()
	var fade := target.create_tween()
	target.set_meta("fade", fade)
	target.modulate.a = 0.5
	fade.tween_property(target, "modulate:a", 1.0, 0.18)


func _reveal(target: Control) -> void:
	if entrance:
		entrance.kill()
	for view in [navigation, _select]:
		view.modulate.a = 1
	if reduced or not is_inside_tree():
		return
	target.modulate.a = 0.25
	entrance = create_tween()
	entrance.tween_property(target, "modulate:a", 1.0, 0.32).set_trans(Tween.TRANS_SINE)

# A single illuminated ribbon follows pointer and keyboard focus.
func _highlight(target: Button) -> void:
	if active_mode == target:
		return
	active_mode = target
	for button in modes:
		var on: bool = button == target
		for state in ["normal","hover","pressed"]:
			var edge := StyleBoxFlat.new()
			edge.bg_color = Color("ecd19c") if on else Color("06191638")
			edge.border_color = Color("ffedbf") if on else Color("97a99148")
			edge.set_border_width_all(1)  # a whole frame: every card reads as a button
			edge.border_width_left = 3 if on else 1
			edge.shadow_size = 12 if on else 0
			edge.shadow_color = Color("efbe6024")
			button.add_theme_stylebox_override(state,edge)
		var glyph = button.get_child(0)
		glyph.ink = Color("24423c") if on else Color("e7c588")
		glyph.queue_redraw()
		button.get_child(1).add_theme_color_override("font_color", Color("152e29") if on else Color("fff1d4"))
		button.get_child(2).add_theme_color_override("font_color", Color("31443b") if on else Color("bad1c7"))
		button.get_child(3).add_theme_color_override("font_color", Color("274138") if on else Color("e4c183"))
