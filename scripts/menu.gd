extends CanvasLayer
## The main menu (over the turning island at launch) and the in-game pause menu. View only: it
## emits what was chosen; main.gd acts on it.

signal new_game
signal load_game
signal playtest
signal quit
signal resume
signal to_menu
signal cue(name: String)  # a sound for main to play (sound.gd)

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


func _init() -> void:
	layer = 10  # above the HUD
	for f in [_serif, _serif_bold]:
		f.font_names = PackedStringArray(["Georgia", "Times New Roman", "serif"])
	_serif_bold.font_weight = 700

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
		col.add_child(_button(pair[0], pair[1], pair[2], pair[0] == new_button))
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
		pcol.add_child(_button(pair[0], pair[1], pair[2], pair[0] == resume_button))
	var note := _note
	note.text = "Your game is saved automatically."
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.add_theme_font_size_override("font_size", 13)
	note.add_theme_color_override("font_color", Color("9a9484"))
	pcol.add_child(note)

	add_child(_main)
	add_child(_pause)
	hide_all()


func _button(b: Button, text: String, sig: Signal, primary: bool) -> Button:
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
		sig.emit())
	return b


func show_main(can_load: bool, note := "") -> void:
	_main_note.text = note
	_main_note.visible = note != ""
	load_button.disabled = not can_load
	load_button.tooltip_text = "" if can_load else "No saved game yet"
	_main.visible = true
	_pause.visible = false


## `saved`: false in a playtest, which never saves.
func show_pause(saved := true) -> void:
	_note.text = "Your game is saved automatically." if saved else "Playtests aren't saved."
	_main.visible = false
	_pause.visible = true


func hide_all() -> void:
	_main.visible = false
	_pause.visible = false


func main_visible() -> bool:
	return _main.visible


func pause_visible() -> bool:
	return _pause.visible
