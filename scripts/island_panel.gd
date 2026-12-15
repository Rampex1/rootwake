extends CanvasLayer
## An independent overlay for configuring islands and reviewing results.
const Art = preload("res://scripts/menu_art.gd")
const A = preload("res://scripts/awakening.gd")
const State = preload("res://scripts/game_state.gd")
signal preferences(music: float, sfx: float, muted: bool, speed: int, reduced: bool)
signal launch(setup: Dictionary, island: int)
signal replay
signal home
signal travel(branch: String, decision: String)
signal checkpoint(branch: String)
signal evolve(action: Dictionary)
var panel := VBoxContainer.new()
var menu
var relics := ["Amber", "Wind Seed"]
var selected := {}
var level: OptionButton
var tier_wish := 0  # the difficulty asked for; a spirit with fewer tiers only caps what shows
var journey: OptionButton
var faction: OptionButton
var forecast: CheckButton
var details: Label
var shade := Art.new()
var start: Button
var seed_box: LineEdit
var player: Profile
var chosen := "moss"
var roster: OptionButton
var kit: CheckButton
var passive: CheckButton
var focus_draft: CheckButton
var heirloom: CheckButton
var frame: OptionButton
var rewards: VBoxContainer
var setup_panel: VBoxContainer

func _init() -> void:
	layer = 11
	hide()
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	center.theme = _control_theme()
	panel.add_theme_constant_override("separation", 10)
	center.add_child(panel)

func _control_theme() -> Theme:
	var skin := Theme.new()
	for kind in ["LineEdit", "OptionButton", "CheckButton"]:
		skin.set_color("font_color", kind, Color("f1e8d6"))
		skin.set_color("font_disabled_color", kind, Color("a0b7aa"))
		skin.set_color("font_hover_color", kind, Color("ffe5ae"))
		skin.set_font_size("font_size", kind, 17)
		for state in ["normal", "pressed", "hover", "disabled", "focus"]:
			var box := StyleBoxFlat.new()
			box.bg_color = Color("1c4037") if state == "hover" else Color("0b241f")
			box.draw_center = state != "focus"
			box.border_color = Color("f7d59a") if state == "focus" else Color("4b6e60")
			box.set_border_width_all(2 if state == "focus" else 1)
			box.set_content_margin_all(7)
			box.set_corner_radius_all(4)
			skin.set_stylebox(state, kind, box)
	return skin

func back() -> void:
	if is_instance_valid(rewards) and rewards.visible:
		rewards.hide()
		setup_panel.show()
		refresh()
		roster.grab_focus()
	elif edit_slot >= 0:
		_close_slot()
	else:
		hide()

func _reset() -> void:
	edit_slot = -1
	shade.landscape("moss")
	if is_instance_valid(rewards):
		rewards.hide()
		rewards.queue_free()
		rewards = null
	for child in panel.get_children():
		panel.remove_child(child)
		child.queue_free()
	panel.show()
	show()
	menu.reveal_panel(panel)

func line(text: String, size := 19) -> Label:
	var label: Label = menu._text(text, menu._serif, size, Color("f3efe2") if size > 22 else Color("b9d7a8"), true)
	if size >= 28:
		label.add_theme_font_override("font", menu._serif_bold)
		label.add_theme_color_override("font_color", Color("ffe9ba"))
	label.add_theme_constant_override("outline_size", 0)
	panel.add_child(label)
	return label

func row() -> HBoxContainer:
	var box := HBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	return box

const RELIC_GROUPS := {
	"Energy": ["Amber", "Sunstone", "Morning Dew", "Night Bloom", "Lantern"],
	"Growth": ["Wind Seed", "Sleeping Seed", "Fungal Network", "Living Bark", "Long Winter"],
	"Water": ["Eternal Mist", "High Tide", "Endless Current", "Deep Current", "Sea Glass"],
	"Impact": ["Earth's Wrath", "Stormcaller", "Eclipse", "Fractured Heart", "Fault Line"],
	"Support": ["Rainstone", "World Tree", "Echo Shell", "Soft Rain", "Wild Honey"]
}
var edit_slot := -1
var slots := []
var library: VBoxContainer
var rules_page: VBoxContainer
var library_title: Label
var filters := {}
var slot_labels := []
var setup_heading: Label
var difficulty_note: Label
var faction_note: Label
var sky: Label
var identity: Label
var power_tiles := []
const Sigil = preload("res://scripts/menu_sigil.gd")
const COLORS := {"Energy":"f6c365", "Growth":"a6d980", "Water":"85d8f4", "Impact":"f59975", "Support":"d6b5fa"}

func _inscribe(mark: Control, title: String) -> void:
	mark.subject = "Awakening"
	mark.ink = Color("efca83")
	for group in RELIC_GROUPS:
		if title in RELIC_GROUPS[group]:
			mark.subject = group
			mark.ink = Color(COLORS[group])
			break
	mark.queue_redraw()

func _miniature(parent: Control, width: int, height: int) -> TextureRect:
	var art := TextureRect.new()
	art.custom_minimum_size = Vector2(width,height)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	parent.add_child(art)
	return art
func _portrait(parent: Control, spirit: String, width: int, height: int) -> TextureRect:
	var image := _miniature(parent, width, height)
	image.texture = Art.portrait(spirit)
	if not menu.reduced:
		image.add_child(preload("res://scripts/spirit_aura.gd").new(spirit))
	return image

var summary: Label

func _caption(parent: Control, value: String, width: int, px := 18, color := "bed3c9", bold := false) -> Label:
	var field: Label = menu._text(value, menu._serif_bold if bold else menu._serif, px, Color(color))
	field.custom_minimum_size.x = width
	field.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	field.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(field)
	return field

func _surface(parent: Control, width: int) -> VBoxContainer:
	var frame_box := PanelContainer.new()
	var surface := StyleBoxFlat.new()
	surface.bg_color = Color("071e1df3")
	surface.border_color = Color("997f53")
	surface.set_border_width_all(1)
	surface.set_content_margin_all(22)
	surface.set_corner_radius_all(6)
	surface.shadow_size = 14
	surface.shadow_color = Color("00000042")
	frame_box.add_theme_stylebox_override("panel", surface)
	frame_box.custom_minimum_size.x = width
	parent.add_child(frame_box)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	frame_box.add_child(content)
	return content

func _space(parent: Control) -> void:
	var gap := Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(gap)

func _rule(parent: Control, title: String, control: Control) -> Label:
	var strip := HBoxContainer.new()
	strip.add_theme_constant_override("separation", 16)
	parent.add_child(strip)
	_caption(strip, title, 122, 19, "f0dfbd", true)
	control.custom_minimum_size = Vector2(242, 48)
	control.add_theme_font_size_override("font_size", 18)
	strip.add_child(control)
	var note := _caption(strip, "", 386, 17)
	note.custom_minimum_size.y = 55
	return note

func _describe() -> void:
	var base: Dictionary = A.EXTRA[chosen] if chosen in A.EXTRA else Rules.SPIRITS[chosen]
	var powers: Array = A.LOADOUTS[chosen] if kit.button_pressed else base.start
	for i in powers.size():
		power_tiles[i][0].texture = Hud.card_art(chosen, powers[i])
		power_tiles[i][0].tooltip_text = Hud.CARDS[powers[i]].flavor
		power_tiles[i][1].text = powers[i].capitalize()
	var trait_name: String = A.PASSIVES[chosen][0] if passive.button_pressed else (base.trait if chosen in A.EXTRA else Hud.SPIRITS[chosen].trait)
	var ability: String = A.PASSIVES[chosen][1] if passive.button_pressed else Hud.trait_text(chosen)
	identity.text = trait_name + "    ·    " + ability

func configure(spirit: String, island: int, unlocked: int, mastery := 1, length_index := 0) -> void:
	_reset()
	chosen = spirit
	shade.landscape(spirit)
	var top := row()
	setup_heading = _caption(top, "", 500, 43, "ffebbf", true)
	_space(top)
	summary = _caption(top, "", 760, 20)
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var body := row()
	body.add_theme_constant_override("separation", 24)
	body.custom_minimum_size.y = 636
	var left := _surface(body, 468)
	_portrait(left, spirit, 422, 234)
	roster = OptionButton.new()
	roster.accessibility_name = "Spirit"
	roster.fit_to_longest_item = false
	roster.custom_minimum_size.y = 52
	roster.add_theme_font_override("font", menu._serif_bold)
	roster.add_theme_font_size_override("font_size", 26)
	var ids := Rules.SPIRITS.keys() + A.EXTRA.keys()
	for id in ids:
		var locked: bool = A.EXTRA.has(id) and (player == null or not player.available(id))
		roster.add_item(id.capitalize() + ("   ·   Win with " + A.EXTRA[id].requires.capitalize() if locked else ""))
		roster.set_item_disabled(roster.item_count - 1, locked)
	roster.select(ids.find(spirit))
	roster.item_selected.connect(func(index):
		var next: String = ids[index]
		var side := faction.selected
		var weather := forecast.button_pressed
		var seed_text := seed_box.text
		var tier := tier_wish
		var cap: int = player.unlocked(next) if player else 0
		configure(next, seed_text.to_int(), cap, player.mastery(next) if player else 1, journey.selected)
		tier_wish = tier
		level.select(mini(tier, cap))
		faction.select(side)
		forecast.button_pressed = weather
		seed_box.text = seed_text
		refresh())
	left.add_child(roster)
	_caption(left, "M A S T E R Y     %d / 10" % mastery, 412, 14, "e5c280", true)
	var track := HBoxContainer.new()
	left.add_child(track)
	for n in 10:
		var segment := ColorRect.new()
		segment.custom_minimum_size.y = 5
		segment.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		segment.color = Color("efcc86") if n < mastery else Color("324c43")
		track.add_child(segment)
	identity = _caption(left, "", 414, 19)
	_space(left)
	_caption(left, "S T A R T I N G    P O W E R S", 414, 14, "e5c280", true)
	var pair_row := HBoxContainer.new()
	pair_row.add_theme_constant_override("separation", 12)
	left.add_child(pair_row)
	power_tiles.clear()
	for i in 2:
		var art := _miniature(pair_row, 72, 52)
		var label := _caption(pair_row, "", 112, 18, "fff0cd", true)
		power_tiles.append([art, label])
	left.add_child(menu._button(Button.new(), "Mastery & abilities", func():
		setup_panel.hide()
		rewards.show()
		path_view.get_child(path_view.viewed - 1).grab_focus()
		menu.reveal_panel(rewards), false))
	kit = CheckButton.new()
	passive = CheckButton.new()
	kit.text = "Alternate powers    ·    " + " + ".join(A.LOADOUTS[spirit]).capitalize() + "    /    Rank 5"
	passive.text = A.PASSIVES[spirit][0] + "    ·    " + A.PASSIVES[spirit][1] + "    /    Rank 8"
	kit.disabled = mastery < 5
	passive.disabled = mastery < 8
	kit.toggled.connect(func(_on): _describe())
	passive.toggled.connect(func(_on): _describe())
	_describe()

	var right := _surface(body, 882)
	rules_page = VBoxContainer.new()
	rules_page.add_theme_constant_override("separation", 7)
	right.add_child(rules_page)
	_caption(rules_page, "Island rules", 800, 27, "f4d8a3", true)
	journey = OptionButton.new()
	journey.add_item("Single island")
	for mode in Rules.Expedition.LENGTHS:
		journey.add_item("%s · %d islands" % [mode, Rules.Expedition.LENGTHS[mode]])
	journey.select(length_index)
	details = _rule(rules_page, "Journey", journey)
	level = OptionButton.new()
	for n in A.LEVELS.size():
		level.add_item("Level %d%s" % [n, "   ·   Locked" if n > unlocked else ""])
		level.set_item_disabled(n, n > unlocked)
		level.set_item_tooltip(n, A.LEVELS[n])
	level.select(unlocked)
	tier_wish = unlocked
	level.item_selected.connect(func(i): tier_wish = i)
	difficulty_note = _rule(rules_page, "Difficulty", level)
	faction = OptionButton.new()
	for title in A.FACTIONS:
		faction.add_item(title)
	faction_note = _rule(rules_page, "Settlers", faction)
	forecast = CheckButton.new()
	forecast.button_pressed = true
	sky = _rule(rules_page, "Weather", forecast)
	sky.mouse_filter = Control.MOUSE_FILTER_STOP
	sky.tooltip_text = weather_help()
	seed_box = LineEdit.new()
	seed_box.text = str(island)
	seed_box.max_length = 11
	seed_box.accessibility_name = "Island seed"
	var seed_row := HBoxContainer.new()
	seed_row.add_theme_constant_override("separation", 10)
	seed_box.custom_minimum_size.x = 144
	seed_row.add_child(seed_box)
	var roll: Button = menu._button(Button.new(), "Roll", func():
		seed_box.text = str(randi_range(1, 99999))
		refresh(), false)
	roll.custom_minimum_size = Vector2(88, 44)
	seed_row.add_child(roll)
	_rule(rules_page, "Seed", seed_row).text = "Use the same number to replay an island."
	for control in [journey, level, faction]:
		control.item_selected.connect(func(_i): refresh())
	forecast.toggled.connect(func(_on): refresh())
	seed_box.text_changed.connect(func(_value): refresh())
	_build_library(right)
	_space(right)
	_caption(right, "Equipped relics", 810, 25, "f4d8a3", true)
	var pair := HBoxContainer.new()
	pair.add_theme_constant_override("separation", 14)
	right.add_child(pair)
	slots.clear()
	slot_labels.clear()
	for i in 2:
		var slot: Button = menu._button(Button.new(), "", func(): _open_slot(i), false)
		slot.custom_minimum_size = Vector2(410, 124)
		var emblem := Sigil.new("Awakening")
		emblem.position = Vector2(12, 7)
		slot.add_child(emblem)
		var name_field := _caption(slot, "", 340, 20, "f2cc88", true)
		name_field.position = Vector2(64, 14)
		var effect := _caption(slot, "", 378, 17)
		effect.position = Vector2(16, 56)
		pair.add_child(slot)
		slots.append(slot)
		slot_labels.append([name_field, effect, emblem])
	var actions := row()
	actions.add_child(menu._button(Button.new(), "Back", hide, false))
	_space(actions)
	start = menu._button(Button.new(), "Defend island", begin, true)
	actions.add_child(start)
	_build_rewards(mastery)
	refresh()
	roster.grab_focus()

func _build_library(parent: Control) -> void:
	library = VBoxContainer.new()
	library.add_theme_constant_override("separation", 8)
	parent.add_child(library)
	library.hide()
	var head := HBoxContainer.new()
	library.add_child(head)
	library_title = _caption(head, "", 580, 25, "f5d59c", true)
	var done: Button = menu._button(Button.new(), "Island rules", _close_slot, false)
	done.custom_minimum_size = Vector2(222, 42)
	head.add_child(done)
	var groups := HBoxContainer.new()
	library.add_child(groups)
	selected.clear()
	filters.clear()
	for group in RELIC_GROUPS:
		var tab: Button = menu._button(Button.new(), group, func(): _filter(group), false)
		tab.custom_minimum_size = Vector2(160, 40)
		tab.add_theme_font_size_override("font_size", 18)
		groups.add_child(tab)
		filters[group] = tab
		for title in RELIC_GROUPS[group]:
			var item: Button = menu._button(Button.new(), "", func(): choose(title), false)
			item.custom_minimum_size = Vector2(820, 52)
			item.accessibility_name = title + ". " + A.RELICS[title]
			_caption(item, title, 210, 18, "f8deb0", true).position = Vector2(16, 13)
			var effect := _caption(item, A.RELICS[title], 573, 17)
			effect.size.y = 50
			effect.position = Vector2(224, 1)
			library.add_child(item)
			selected[title] = item

func _filter(group: String) -> void:
	for key in filters:
		filters[key].modulate = Color("ffda91") if key == group else Color.WHITE
		filters[key].text = ("◆  " if key == group else "") + key
	for title in selected:
		selected[title].visible = title in RELIC_GROUPS[group]

func _open_slot(index: int) -> void:
	if index == 1 and heirloom.button_pressed:
		setup_panel.hide()
		rewards.show()
		heirloom.grab_focus()
		return
	edit_slot = index
	rules_page.hide()
	library.show()
	for group in RELIC_GROUPS:
		if relics[index] in RELIC_GROUPS[group]:
			_filter(group)
			filters[group].grab_focus()
			break
	menu.reveal_panel(library)
	refresh()

func _close_slot() -> void:
	if edit_slot >= 0 and slots[edit_slot].is_visible_in_tree():
		slots[edit_slot].grab_focus()
	edit_slot = -1
	library.hide()
	rules_page.show()
	refresh()

var path_view
var reward_text: Label
var reward_status: Label
var reward_title: Label
var reward_art: Control
var reward_options: VBoxContainer
var earned_rank := 1
var preview_rows := []
var mastery_controls := {}

func _build_rewards(rank: int) -> void:
	setup_panel = panel
	rewards = VBoxContainer.new()
	rewards.add_theme_constant_override("separation", 12)
	setup_panel.get_parent().add_child(rewards)
	rewards.hide()
	panel = rewards
	earned_rank = rank
	var reward: Array = A.HEIRLOOMS[chosen]
	var focus: String = A.FOCUS[chosen]
	var alternate: Array = A.LOADOUTS[chosen]
	var base: Dictionary = A.EXTRA.get(chosen, Rules.SPIRITS.get(chosen, {}))
	preview_rows = [
		["Origin", chosen.capitalize(), Hud.trait_text(chosen), base.start[0]],
		["Story", "Spirit lore", A.LORE[chosen] if rank >= 2 else "Reveal the story of %s when you reach rank 2." % chosen.capitalize(), ""],
		["Focus", focus.capitalize(), "Include %s in your first Awaken offer." % focus.capitalize(), focus],
		["Verdant", "Verdant frame", "A green finish for your power cards.", base.start[0]],
		["Powers", "Alternate powers", "Start with %s and %s instead of your original pair." % [alternate[0].capitalize(), alternate[1].capitalize()], alternate[0]],
		["Heirloom", reward[0], "Your first %s each turn costs 1 less. This heirloom occupies your second relic slot." % reward[1].capitalize(), reward[1]],
		["Moonlit", "Moonlit frame", "A silver-blue finish for your power cards.", base.start[0]],
		["Passive", A.PASSIVES[chosen][0], "Replacement trait. " + A.PASSIVES[chosen][1], ""],
		["Unbroken", "Unbroken", "Win an Awakening island without evolving any powers to earn this achievement.", ""],
		["Ascended", "Ascended frame", "The final mastery reward gives your power cards a gold finish.", base.start[0]]
	]
	var header := row()
	_caption(header, chosen.capitalize() + "   /   Mastery", 720, 43, "ffebbf", true)
	_space(header)
	var rank_label := _caption(header, "R A N K    %02d    /    10" % rank, 350, 21, "edc982", true)
	rank_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	path_view = preload("res://scripts/mastery_path.gd").new()
	path_view.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.add_child(path_view)
	path_view.build(menu,rank,preview_rows.map(func(r): return r[0]),Color({"moss":"b7e792","tide":"90e5ff","cairn":"efbe80","ember":"ffa278","gale":"a8dbfe","mycelia":"e2b1ff"}[chosen]))
	var panes := row()
	panes.add_theme_constant_override("separation", 20)
	panes.custom_minimum_size.y = 392
	var preview := _surface(panes, 786)
	var split := HBoxContainer.new()
	split.add_theme_constant_override("separation", 24)
	preview.add_child(split)
	reward_art = Control.new()
	reward_art.custom_minimum_size = Vector2(234, 328)
	split.add_child(reward_art)
	var words := VBoxContainer.new()
	words.add_theme_constant_override("separation", 14)
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	split.add_child(words)
	reward_status = _caption(words, "", 460, 16, "d5bf8d", true)
	reward_title = _caption(words, "", 460, 32, "ffe6ae", true)
	reward_text = _caption(words, "", 460, 21)
	reward_options = _surface(panes, 524)
	_caption(reward_options, "Ability choices", 474, 27, "ffe6ae", true)
	focus_draft = CheckButton.new()
	heirloom = CheckButton.new()
	mastery_controls = {3:focus_draft,5:kit,6:heirloom,8:passive}
	for n in mastery_controls:
		var toggle: CheckButton = mastery_controls[n]
		toggle.disabled = rank < n
		toggle.text = ["First offer", "Alternate powers", "Heirloom", "Alternate trait"][[3,5,6,8].find(n)]
		toggle.tooltip_text = preview_rows[n-1][2]
		toggle.custom_minimum_size = Vector2(302, 42)
		toggle.toggled.connect(func(_on): path_view.select(n))
		var strip := HBoxContainer.new()
		reward_options.add_child(strip)
		strip.add_child(toggle)
		toggle.visible = not toggle.disabled
		var label := "Rank %d" % n
		if toggle.disabled:
			label = "Unlock at rank %d    ·    %s" % [n,toggle.text]
		var inspect: Button = menu._button(Button.new(), label, func(): path_view.select(n), false)
		inspect.custom_minimum_size = Vector2(464 if toggle.disabled else 158,42)
		inspect.add_theme_font_size_override("font_size",17)
		strip.add_child(inspect)
	frame = OptionButton.new()
	frame.custom_minimum_size.y = 44
	for title in A.FRAMES:
		frame.add_item("Card frame    ·    " + title)
		frame.set_item_disabled(frame.item_count - 1, rank < A.FRAMES[title])
	frame.item_selected.connect(func(i): path_view.select(A.FRAMES.values()[i]))
	reward_options.add_child(frame)
	var footer := row()
	_caption(footer, "Each first win in Classic or a new Awakening tier grants one rank." if chosen in Rules.SPIRITS else "Each first win in a new Awakening tier grants one rank.", 890, 19)
	_space(footer)
	footer.add_child(menu._button(Button.new(), "Back to setup", back, true))
	path_view.inspected.connect(_inspect_reward)
	path_view.select(mini(rank + 1, 10))
	panel = setup_panel

func _inspect_reward(n: int) -> void:
	var info: Array = preview_rows[n-1]
	var status := "Unlocked" if n <= earned_rank else ("Next reward" if n == earned_rank + 1 else "Locked")
	if mastery_controls.has(n) and mastery_controls[n].button_pressed:
		status = "Equipped"
	reward_status.text = "RANK %02d    /    %s" % [n, status.to_upper()]
	reward_title.text = info[1]
	reward_text.text = info[2]
	for child in reward_art.get_children():
		reward_art.remove_child(child)
		child.queue_free()
	var id: String = info[3]
	if n == 2:
		var portrait := _portrait(reward_art, chosen, 234, 328)
		portrait.size = portrait.custom_minimum_size
	elif id.is_empty():
		var icon := Sigil.new(chosen if chosen in A.EXTRA else {"moss":"Growth","tide":"Water","cairn":"Impact"}[chosen])
		icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		reward_art.add_child(icon)
	else:
		var face := Control.new()
		face.size = Hud.FACE
		face.scale = Vector2.ONE * 0.78
		reward_art.add_child(face)
		var image := _miniature(face, 0, 0)
		image.texture = Hud.card_art(chosen, id)
		image.position = Hud.ART.position
		image.size = Hud.ART.size
		var border := _miniature(face, 0, 0)
		border.texture = load("res://assets/cards/frame_%s.png" % Hud.CARDS[id].element)
		border.size = Hud.FACE
		border.self_modulate = Color({4:"adffc1",7:"b5d4ff",10:"ffcf76"}.get(n,"ffffff"))
		var title := _caption(face, id.capitalize(), 210, 22, "ffffff", true)
		title.position = Vector2(38,18)
		var seal := _caption(face, str(n), 34, 19, "ffffff", true)
		seal.position = Vector2(249,19)
		seal.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var flavor := _caption(face, Hud.CARDS[id].flavor, 244, 19, "1a312c")
		flavor.position = Vector2(28,318)  # the parchment; higher is under the type banner
		flavor.name = "Flavor"
		flavor.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if rewards.visible:
		menu.reveal_panel(reward_art)

func equipped() -> Array:
	if heirloom.button_pressed and not heirloom.disabled:
		return relics.slice(0, 1) + [A.HEIRLOOMS[chosen][0]]
	return relics.duplicate()

func weather_help() -> String:
	var lines := []
	for title in A.WEATHER:
		lines.append(title + " — " + A.WEATHER[title])
	return "\n".join(lines)

func choose(title: String) -> void:
	var index := maxi(0, edit_slot)
	if title in equipped() or (index == 1 and heirloom.button_pressed):
		return
	# A mastery heirloom temporarily hides slot two. Keep its eventual return valid.
	if index == 0 and title == relics[1]:
		relics[1] = relics[0]
	relics[index] = title
	_close_slot()
	menu.cue.emit("pick")

func refresh() -> void:
	var expedition := journey.selected > 0
	setup_heading.text = "Expedition" if expedition else "Awakening"
	details.text = "Carry your build between islands. One defeat ends the journey." if expedition else "Choose your relics and difficulty for one island."
	difficulty_note.text = A.LEVELS[level.selected]
	difficulty_note.tooltip_text = "\n".join(A.LEVELS.slice(0, level.selected + 1))
	difficulty_note.mouse_filter = Control.MOUSE_FILTER_STOP
	faction_note.text = A.FACTIONS[faction.text]
	forecast.text = "Enabled" if forecast.button_pressed else "Disabled"
	sky.text = A.forecast(seed_box.text.to_int()) if forecast.button_pressed else "Clear skies throughout the island."
	var items := equipped()
	for i in 2:
		var title: String = items[i]
		var signature: bool = i == 1 and heirloom.button_pressed
		var action := "Mastery" if signature else ("Choosing" if edit_slot == i else "Change")
		_inscribe(slot_labels[i][2], title)
		slot_labels[i][0].text = title + "    ·    " + action
		slot_labels[i][1].text = A.RELICS.get(title, A.heirloom_catalog().get(title, ""))
		slots[i].accessibility_name = slot_labels[i][0].text
		slots[i].get_theme_stylebox("normal").border_color = Color("eec475") if edit_slot == i else Color("68877a")
	if edit_slot >= 0:
		library_title.text = "Replace " + items[edit_slot]
	for title in selected:
		var active: bool = title in items
		selected[title].disabled = active
		selected[title].get_child(0).text = ("✓   " if active else "") + title
		selected[title].modulate = Color("e9c68e") if active else Color.WHITE
	start.text = "Start expedition" if expedition else "Defend island"
	start.disabled = not seed_box.text.is_valid_int()
	summary.text = "%s    /    %s    /    Level %d" % [chosen.capitalize(), journey.text, level.selected]
	if start.disabled:
		summary.text = "Enter a whole number for the island seed."

func begin() -> void:
	var config := {"balance": 2, "level": level.selected, "faction": faction.text, "forecast": forecast.button_pressed, "relics": equipped()}
	if journey.selected > 0:
		config.voyage = Rules.Expedition.first(Rules.Expedition.LENGTHS.keys()[journey.selected - 1], seed_box.text.to_int(), faction.text)
	if focus_draft.button_pressed and not focus_draft.disabled:
		config.focus = true
	if frame.selected > 0:
		config.frame = A.FRAMES.keys()[frame.selected]
	if kit.button_pressed and not kit.disabled:
		config.loadout = true
	if passive.button_pressed and not passive.disabled:
		config.alternate = true
	hide()
	launch.emit(config, seed_box.text.to_int())

func results(s, scars: int, note: String, event_branch := "") -> void:
	_reset()
	shade.landscape(s.spirit)
	if Rules.Expedition.pending(s):
		for route in Rules.Expedition.choices(s):
			if route.branch == event_branch:
				_event(s, route)
				return
		_route(s, note)
		return
	if Rules.Expedition.active(s):
		line("Expedition complete" if s.result == State.Result.WIN else "Expedition lost", 44)
		line("%s    ·    %d total turns" % [Rules.Expedition.title(s), Rules.Expedition.total_turns(s)])
	else:
		line("Island restored" if s.result == State.Result.WIN else "Island lost", 44)
	line("%s   /   %s   /   Seed %d" % [s.spirit.capitalize(), s.reason, s.seed])
	line(A.summary(s), 22).custom_minimum_size.x = 1040
	if s.stats.has("evolved"):
		line("   ·   ".join(s.stats.evolved.values()))
	if s.setup.get("forecast", false):
		line(A.forecast(s.seed))
	var metrics := _band(930)
	for pair in [["TURN", s.turn], ["SCARS", scars], ["ROOTS", s.roots.size()], ["DEPARTURES", s.stats.get("departures", 0)], ["LONGEST CHAIN", s.stats.get("chain", 0)]]:
		var column := VBoxContainer.new()
		metrics.add_child(column)
		var value: Label = menu._text(str(pair[1]), menu._serif_bold, 34, Color("f4c375"), true)
		var key: Label = menu._text(pair[0], menu._serif, 14, Color("b9d7a8"), true)
		for field in [value, key]:
			field.custom_minimum_size.x = 156
			column.add_child(field)
	line("Land restored   %d     /     Energy gained   %d     /     Powers cast   %d" % [s.stats.get("restored", 0), s.stats.get("energy", 0), s.stats.get("casts", 0)])
	var cast_counts := []
	for id in s.powers:
		cast_counts.append("%s ×%d" % [id.capitalize(), s.stats.get("cast_" + id, 0)])
	line("   ·   ".join(cast_counts))
	if not note.is_empty():
		line(note, 23).add_theme_color_override("font_color", Color("f3d08b"))
	var share := Button.new()
	panel.add_child(menu._button(share, "Copy island details", func():
		var description := "Rootwake · Seed %d · %s · %s · %s" % [s.seed, s.spirit, A.summary(s), "Weather on" if s.setup.get("forecast", false) else "Weather off"]
		DisplayServer.clipboard_set(description)
		share.text = "Copied", false))
	var actions := row()
	actions.add_child(menu._button(Button.new(), "View board", hide, false))
	actions.add_child(menu._button(Button.new(), "Main menu", func(): hide(); home.emit(), false))
	actions.add_child(menu._button(Button.new(), "Restart expedition" if Rules.Expedition.active(s) else "Replay seed", func(): hide(); replay.emit(), true))

const Profile = preload("res://scripts/island_profile.gd")
const Rules = preload("res://scripts/rules.gd")
const Hud = preload("res://scripts/hud.gd")

const MEDALS := {
	"Across the Sea":"Expedition", "Long Voyage":"gale", "Unbroken":"Support",
	"First Light":"Awakening", "Minimalist":"Classic", "Domino Effect":"Impact",
	"Strong Roots":"mycelia", "Restorer":"Growth", "Clear Skies":"gale",
	"High Ground":"Classic", "Capital Fall":"ember", "Three Voices":"Water", "Field Naturalist":"Growth"
}

func _medal(grid: GridContainer, title: String, description: String, found: bool) -> void:
	var tile := PanelContainer.new()
	tile.custom_minimum_size = Vector2(602,119)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("293328f7") if found else Color("071c1df2")
	bg.border_color = Color("dcb974") if found else Color("365a54")
	bg.set_border_width_all(1)
	bg.set_content_margin_all(14)
	bg.set_corner_radius_all(6)
	tile.add_theme_stylebox_override("panel", bg)
	grid.add_child(tile)
	var content := HBoxContainer.new()
	content.add_theme_constant_override("separation", 18)
	tile.add_child(content)
	var badge := Sigil.new(MEDALS.get(title,"Awakening"), Color("ffda83") if found else Color("7d9d9a"))
	badge.custom_minimum_size = Vector2(74,74)
	content.add_child(badge)
	var text := VBoxContainer.new()
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_child(text)
	_caption(text, title + ("    ✓" if found else ""), 466, 22, "ffdd97" if found else "d1dfdc", true)
	_caption(text, description, 466, 17)

func show_journal(profile: Profile, category := "Achievements", page := 0) -> void:
	_reset()
	shade.landscape("tide")
	line("Island journal", 40)
	line("Finish an island to record discoveries, even after a loss." if profile.writable else "Profile unreadable. Your file has been preserved.")
	var paths := {}
	for id in A.PATHS:
		for title in A.PATHS[id]:
			paths[title] = id.capitalize() + "   ·   " + A.PATHS[id][title]
	var catalog := {"Achievements": Profile.BADGES, "Powers": Rules.POWERS, "Evolutions": paths, "Relics": A.RELICS.merged(A.heirloom_catalog()),
		"Factions": A.FACTIONS, "Spirits": Rules.SPIRITS.merged(A.EXTRA)}
	var tabs := row()
	for key in catalog:
		var entries: Array = catalog[key].keys()
		var discovered := entries.filter(func(item): return item in profile.journal[key]).size()
		var text := "%s   %d/%d" % [key, discovered, entries.size()]
		var tab: Button = menu._button(Button.new(), text, func(): show_journal(profile, key), key == category)
		tab.custom_minimum_size = Vector2(194, 46)
		tab.add_theme_font_size_override("font_size", 18)
		tabs.add_child(tab)
	var titles: Array = catalog[category].keys()
	var medals := GridContainer.new()
	medals.columns = 2
	medals.add_theme_constant_override("h_separation", 18)
	medals.add_theme_constant_override("v_separation", 12)
	medals.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	if category == "Achievements":
		panel.add_child(medals)
	else:
		medals.free()
	for title in titles.slice(page * 8, page * 8 + 8):
		var found: bool = title in profile.journal[category]
		var description := ""
		match category:
			"Spirits":
				description = "Mastery %d / 10    ·    %s" % [profile.mastery(title), Hud.trait_text(title)]
				if not profile.available(title):
					description = "Win with %s to unlock this spirit in Awakening." % A.EXTRA[title].requires.capitalize()
			"Powers":
				description = Hud.CARDS[title].flavor
			_:
				description = catalog[category][title]
		if category == "Achievements":
			_medal(medals, title, description, found)
			continue
		var item := _band(1170)
		if category == "Relics":
			var emblem := Sigil.new("Awakening")
			_inscribe(emblem, title)
			item.add_child(emblem)
		elif category == "Powers":
			_miniature(item, 72, 44).texture = Hud.card_art(chosen, title)
		elif category == "Spirits":
			_miniature(item, 76, 44).texture = Art.portrait(title)
		var heading: Label = menu._text(("✓   " if found else "○   ") + (title.capitalize() if category in ["Spirits", "Powers"] else title), menu._serif_bold, 20, Color("edc27b") if found else Color("aabaae"))
		heading.custom_minimum_size = Vector2(295, 39)
		item.add_child(heading)
		var body: Label = menu._text(description, menu._serif, 18, Color("edeee7"))
		body.custom_minimum_size.x = 780
		item.add_child(body)
	var actions := row()
	if page > 0:
		actions.add_child(menu._button(Button.new(), "Previous", func(): show_journal(profile, category, page - 1), false))
	actions.add_child(menu._button(Button.new(), "Back", hide, true))
	if titles.size() > (page + 1) * 8:
		actions.add_child(menu._button(Button.new(), "Next", func(): show_journal(profile, category, page + 1), false))

func show_evolution(s: State, current := "") -> void:
	var eligible := A.eligible(s)
	if eligible.is_empty():
		return
	_reset()
	var power: String = current if current in eligible else eligible[0]
	line("Evolve a power", 42)
	line("Earn a choice on turns 4 and 8. Unused choices carry forward on this island.")
	line("%d available   ·   Pick one path per power. Undo is available until you end the turn." % A.remaining(s))
	var group := row()
	for id in eligible:
		if group.get_child_count() == 5:
			group = row()
		var tab: Button = menu._button(Button.new(), id.capitalize(), func(): show_evolution(s, id), id == power)
		tab.custom_minimum_size.x = 204
		group.add_child(tab)
	line(power.capitalize(), 28)
	var options := row()
	for name in A.PATHS[power]:
		var stack := VBoxContainer.new()
		options.add_child(stack)
		var effect: Label = menu._text(A.PATHS[power][name], menu._serif, 20, Color("d2e6c0"), true)
		effect.custom_minimum_size = Vector2(480, 80)
		stack.add_child(effect)
		stack.add_child(menu._button(Button.new(), name, func():
			hide()
			evolve.emit({"type":"evolve", "id":power, "pick":name}), true))
	row().add_child(menu._button(Button.new(), "Decide later", hide, false))

# A chart of the actual fork offered by Expedition. Future islands depend on
# the chosen branch, so the track shows progress without inventing forecasts.
class SeaChart extends Control:
	var stage: int
	var length: int
	var branches: Array[Button] = []

	func _draw() -> void:
		var gold := Color("f3cd86")
		var center := size.x / 2
		for i in branches.size():
			var direction := -1 if i == 0 else 1
			var active := branches[i].has_focus() or branches[i].is_hovered()
			var ink := gold if active else Color("90bab5")
			for j in 15:
				var t := j / 14.0
				var at := Vector2(center + direction * (64 + t * 128), 82 + t*t * 54)
				draw_circle(at, 3.4 if active else 2.5, ink)
			var tip := Vector2(center + direction * 199, 142)
			draw_line(tip, tip - Vector2(direction * 14, 2), ink, 3, true)
			draw_line(tip, tip - Vector2(direction * 3, 14), ink, 3, true)
		var origin := Vector2(center - (length - 1) * 17, 215)
		draw_line(origin, origin + Vector2.RIGHT * (length - 1) * 34, Color("709791"), 2)
		for i in length:
			var p := origin + Vector2.RIGHT * 34 * i
			draw_circle(p, 6, gold if i < stage else Color("27504c"))
			draw_arc(p, 6, 0, TAU, 24, gold if i <= stage else Color("709791"), 1.5, true)
			if i == stage:
				draw_arc(p, 10, 0, TAU, 24, gold, 1.5, true)

static func biome_art(biome: String) -> Texture2D:
	return load("res://assets/expedition/%s.png" % biome.to_snake_case())

func _route(s: State, note: String) -> void:
	var chart := SeaChart.new()
	chart.stage = Rules.Expedition.stage(s)
	chart.length = Rules.Expedition.LENGTHS[s.setup.voyage.length]
	var boss := chart.stage + 1 == chart.length
	line("Restored    ·    %s    ·    %d turns so far" % [Rules.Expedition.title(s), Rules.Expedition.total_turns(s)], 21)
	line("Approach the Iron Capital" if boss else "Choose your next island", 42)
	line("The Iron Capital is protected until all waves arrive and its supporting towns leave." if boss else "Keep your powers, evolutions and relics. The next island starts with fresh roots and energy.")
	if not note.is_empty():
		line(note.replace("\n", "    /    "), 19)
	chart.custom_minimum_size = Vector2(1280, 282)
	chart.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.add_child(chart)
	var here := _miniature(chart, 184, 102)
	here.texture = biome_art(Rules.Expedition.biome(s))
	here.position = Vector2(548, 4)
	var stage := _caption(chart, "Island %d of %d" % [chart.stage + 1, chart.length], 280, 20, "f3cd86", true)
	stage.position = Vector2(500, 172)
	stage.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var routes := row()
	routes.add_theme_constant_override("separation", 64)
	for option in Rules.Expedition.choices(s):
		var b: Button = menu._button(Button.new(), option.label, func():
			checkpoint.emit(option.branch)
			_event(s, option), false)
		b.custom_minimum_size = Vector2(362, 240)
		b.position = Vector2(129 + chart.branches.size() * 660, 34)
		b.icon = biome_art(option.biome)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.accessibility_name = "%s, %s, %s, %s, %s" % [option.label, option.biome, option.side, option.prize, option.event]
		b.flat = true
		for state in ["hover", "pressed"]:
			b.get_theme_stylebox(state).bg_color = Color("27646145")
		for change in [b.mouse_entered, b.mouse_exited, b.focus_entered, b.focus_exited]:
			change.connect(chart.queue_redraw)
		chart.add_child(b)
		chart.branches.append(b)
		var stack := _surface(routes, 596)
		stack.add_theme_constant_override("separation", 6)
		_caption(stack, "%s    ·    %s" % [option.biome, option.side], 548, 22, "ffe0a1", true)
		_caption(stack, Rules.Expedition.BIOMES[option.biome], 548)
		_caption(stack, A.FACTIONS[option.side], 548)
		_caption(stack, "Relic    /    " + option.prize, 548, 21, "ffe0a1", true)
		_caption(stack, A.RELICS[option.prize], 548).custom_minimum_size.y = 46
		_caption(stack, "Event    /    %s     ·     Seed %d" % [option.event, option.seed], 548, 18, "f6d598")
		if s.setup.forecast:
			_caption(stack, A.forecast(option.seed), 548, 17)
	chart.branches[0].focus_neighbor_right = chart.branches[0].get_path_to(chart.branches[1])
	chart.branches[1].focus_neighbor_left = chart.branches[1].get_path_to(chart.branches[0])
	chart.branches[0].grab_focus()
	var actions := row()
	actions.add_child(menu._button(Button.new(), "View board", hide, false))
	actions.add_child(menu._button(Button.new(), "Main menu", func(): hide(); home.emit(), false))

func _event(s: State, option: Dictionary) -> void:
	_reset()
	var destination := _miniature(panel, 300, 167)
	destination.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	destination.texture = biome_art(option.biome)
	line(option.event, 42).custom_minimum_size.x = 940
	line("%s   ·   %s   ·   %s" % [option.biome, option.side, option.prize], 24)
	line("Choose a blessing for the next island.")
	var event: Dictionary = Rules.Expedition.EVENTS[option.event]
	for decision in event:
		line(event[decision])
		var choice: Button = menu._button(Button.new(), decision.capitalize(), func(): travel.emit(option.branch, decision), true)
		row().add_child(choice)
		if decision == event.keys().front():
			choice.grab_focus()
	row().add_child(menu._button(Button.new(), "Back to routes", func(): _route_after_reset(s), false))

func _route_after_reset(s: State) -> void:
	checkpoint.emit("")
	_reset()
	_route(s, "")

func _band(width: int) -> HBoxContainer:
	var card := PanelContainer.new()
	var surface := StyleBoxFlat.new()
	surface.bg_color = Color("0a211fe6")
	surface.border_color = Color("658b77")
	surface.border_width_left = 3
	surface.set_content_margin_all(7)
	card.add_theme_stylebox_override("panel", surface)
	card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	card.custom_minimum_size.x = width
	panel.add_child(card)
	var content := HBoxContainer.new()
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 16)
	card.add_child(content)
	return content

func show_records(profile: Profile, spirit := "moss") -> void:
	_reset()
	shade.landscape(spirit)
	line("Spirit records", 44)
	line("Every first victory in Classic or a new Awakening tier grants one mastery rank.")
	var roster_row := row()
	for id in Rules.SPIRITS.keys() + A.EXTRA.keys():
		var tab: Button = menu._button(Button.new(), id.capitalize(), func(): show_records(profile, id), id == spirit)
		tab.custom_minimum_size = Vector2(174, 48)
		roster_row.add_child(tab)
	var rank := profile.mastery(spirit)
	var detail := _band(1100)
	var source: String = A.EXTRA[spirit].requires if spirit in A.EXTRA else spirit
	_portrait(detail, spirit, 350, 195)
	var bio := VBoxContainer.new()
	bio.alignment = BoxContainer.ALIGNMENT_CENTER
	bio.add_theme_constant_override("separation", 10)
	detail.add_child(bio)
	var unlocked := profile.available(spirit)
	var status := "Mastery %d / 10" % rank if unlocked else "Win with %s to unlock" % source.capitalize()
	for text in [spirit.capitalize() + "    ·    " + status, Hud.trait_text(spirit), A.LORE[spirit] if rank >= 2 else "Reach mastery 2 to reveal this spirit’s story."]:
		var field: Label = menu._text(text, menu._serif, 20, Color("f3e7cb"))
		field.custom_minimum_size.x = 660
		bio.add_child(field)
	var meter := HBoxContainer.new()
	bio.add_child(meter)
	for n in 10:
		var bar := ColorRect.new()
		bar.custom_minimum_size = Vector2(60, 6)
		bar.color = Color("e6c584") if unlocked and n < rank else Color("34554b")
		meter.add_child(bar)
	var keys := []
	for key in profile.records:
		if key.begins_with(spirit + "/"):
			keys.append(key)
	keys.sort_custom(func(a,b): return a.naturalnocasecmp_to(b) < 0)
	line("Personal bests" if not keys.is_empty() else "Next milestone", 28)
	var rows := VBoxContainer.new()
	if keys.is_empty():
		rows.free()
		var first := _band(1100)
		var emblem := Sigil.new("Classic" if unlocked else "Support")
		emblem.custom_minimum_size = Vector2(90, 90)
		first.add_child(emblem)
		var goal := VBoxContainer.new()
		goal.alignment = BoxContainer.ALIGNMENT_CENTER
		first.add_child(goal)
		_caption(goal, "First victory" if unlocked else "Spirit locked", 860, 23, "f2cf89", true)
		var objective := "Win with %s to unlock %s." % [source.capitalize(), spirit.capitalize()]
		if unlocked:
			objective = "Defend an island with %s to record your turns, remaining scars and island seed." % spirit.capitalize()
		_caption(goal, objective, 860, 19)
	else:
		var list := ScrollContainer.new()
		list.custom_minimum_size = Vector2(1080, 212)
		list.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		panel.add_child(list)
		list.add_child(rows)
	for key in keys:
		var record: Dictionary = profile.records[key]
		var parts: PackedStringArray = key.split("/")
		var mode := "Classic" if parts[1] == "classic" else "Awakening   %s" % parts[1]
		if parts.size() == 4:
			mode = "%s expedition   ·   Level %s" % [parts[2], parts[3]]
		var entry := HBoxContainer.new()
		rows.add_child(entry)
		for value in [mode, "%d turns" % record.turn, "%d scars" % record.scars, "Seed %d" % record.seed]:
			var field: Label = menu._text(value, menu._serif, 19, Color("f4e7ca"))
			field.custom_minimum_size = Vector2(390 if value == mode else 210, 38)
			entry.add_child(field)
	row().add_child(menu._button(Button.new(), "Back", hide, true))

func show_preferences(music: float, sfx: float, muted: bool, speed: int, reduced: bool) -> void:
	_reset()
	line("Settings", 46)
	line("Sound", 28)
	var sliders := []
	for pair in [["Music", music], ["Effects", sfx]]:
		var strip := _band(720)
		var caption: Label = menu._text(pair[0], menu._serif, 22, Color("f4e7ca"))
		caption.custom_minimum_size.x = 150
		strip.add_child(caption)
		var slider := HSlider.new()
		slider.max_value = 100
		slider.step = 1
		slider.value = round(pair[1] * 100)
		slider.accessibility_name = pair[0]
		slider.custom_minimum_size = Vector2(390, 42)
		strip.add_child(slider)
		sliders.append(slider)
		var percent: Label = menu._text("%d%%" % slider.value, menu._serif, 21, Color("e6c584"))
		percent.custom_minimum_size.x = 75
		strip.add_child(percent)
		slider.value_changed.connect(func(v): percent.text = "%d%%" % v)
	var silence := CheckButton.new()
	silence.text = "Mute all sound"
	silence.button_pressed = muted
	_band(720).add_child(silence)
	line("Playback & motion", 28)
	var rate := OptionButton.new()
	for name in Hud.SPEEDS:
		rate.add_item("Settler speed    ·    " + name)
	rate.select(speed)
	_band(720).add_child(rate)
	var motion := CheckButton.new()
	motion.text = "Reduce motion"
	motion.button_pressed = reduced
	_band(720).add_child(motion)
	for control in [motion, rate, silence]:
		control.custom_minimum_size = Vector2(640, 46)
		control.add_theme_font_size_override("font_size", 20)
	line("Reduced motion stops menu rotation, drifting lights and card flights.")
	var apply := func(_value):
		preferences.emit(sliders[0].value / 100, sliders[1].value / 100, silence.button_pressed, rate.selected, motion.button_pressed)
	for slider in sliders:
		slider.value_changed.connect(apply)
	silence.toggled.connect(apply)
	rate.item_selected.connect(apply)
	motion.toggled.connect(apply)
	row().add_child(menu._button(Button.new(), "Done", hide, true))
	sliders[0].grab_focus()
