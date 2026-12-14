extends CanvasLayer
## An independent overlay for configuring islands and reviewing results.
const A = preload("res://scripts/awakening.gd")
const State = preload("res://scripts/game_state.gd")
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
var journey: OptionButton
var faction: OptionButton
var forecast: CheckButton
var details: Label
var traits: Label
var start: Button
var seed_box: LineEdit
var classic: Button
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
	var shade := ColorRect.new()
	shade.color = Color("08130ff5")
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	panel.add_theme_constant_override("separation", 14)
	center.add_child(panel)

func back() -> void:
	if is_instance_valid(rewards) and rewards.visible:
		rewards.hide()
		setup_panel.show()
		refresh()
	else:
		hide()

func _reset() -> void:
	if is_instance_valid(rewards):
		rewards.hide()
		rewards.queue_free()
		rewards = null
	for child in panel.get_children():
		panel.remove_child(child)
		child.queue_free()
	show()

func line(text: String, size := 19) -> Label:
	var label: Label = menu._text(text, menu._serif, size, Color("f3efe2") if size > 22 else Color("b9d7a8"), true)
	panel.add_child(label)
	return label

func row() -> HBoxContainer:
	var box := HBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	return box

func configure(spirit: String, island: int, unlocked: int, mastery := 1) -> void:
	_reset()
	line("Awakening   ·   %s" % spirit.capitalize(), 40)
	chosen = spirit
	var choices := row()
	roster = OptionButton.new()
	var ids := Rules.SPIRITS.keys() + A.EXTRA.keys()
	for id in ids:
		var locked: bool = A.EXTRA.has(id) and (player == null or not player.available(id))
		var label: String = id.capitalize()
		if locked:
			label += "   ·   Win with " + A.EXTRA[id].requires.capitalize()
		roster.add_item(label)
		roster.set_item_disabled(roster.item_count - 1, locked)
	roster.select(ids.find(spirit))
	roster.item_selected.connect(func(index):
		var next: String = ids[index]
		configure(next, seed_box.text.to_int(), player.unlocked(next) if player else 0, player.mastery(next) if player else 1))
	choices.add_child(roster)
	var mastery_button: Button = menu._button(Button.new(), "Mastery rewards", func():
		setup_panel.hide()
		rewards.show(), false)
	mastery_button.custom_minimum_size = Vector2(194, 40)
	mastery_button.add_theme_font_size_override("font_size", 18)
	choices.add_child(mastery_button)
	kit = CheckButton.new()
	passive = CheckButton.new()
	kit.text = "Alternate powers  ·  Rank 5"
	passive.text = A.PASSIVES[spirit][0] + "  ·  Rank 8"
	kit.disabled = mastery < 5
	passive.disabled = mastery < 8
	kit.tooltip_text = " + ".join(A.LOADOUTS[spirit]).capitalize()
	passive.tooltip_text = A.PASSIVES[spirit][1]
	for option in [kit, passive]:
		choices.add_child(option)
	var identity := line("")
	var describe := func():
		var base: Dictionary = A.EXTRA[spirit] if A.EXTRA.has(spirit) else Rules.SPIRITS[spirit]
		var powers: Array = A.LOADOUTS[spirit] if kit.button_pressed else base.start
		var ability: String = A.PASSIVES[spirit][1] if passive.button_pressed else Hud.trait_text(spirit)
		identity.text = "Mastery %d / 10    ·    %s    ·    %s" % [mastery, " + ".join(powers).capitalize(), ability]
	kit.pressed.connect(describe)
	passive.pressed.connect(describe)
	describe.call()
	line("Win to unlock the next level. Earlier rules stay active. Hover over a level for details.")
	var options := row()
	var caption: Label = menu._text("Seed", menu._serif, 19, Color("b9d7a8"), true)
	caption.custom_minimum_size.x = 60
	options.add_child(caption)
	seed_box = LineEdit.new()
	seed_box.text = str(island)
	seed_box.tooltip_text = "Island seed · enter a number to replay a shared island"
	seed_box.custom_minimum_size.x = 170
	seed_box.add_theme_font_size_override("font_size", 19)
	seed_box.max_length = 11
	options.add_child(seed_box)
	level = OptionButton.new()
	faction = OptionButton.new()
	journey = OptionButton.new()
	journey.add_item("Single island")
	for mode in Rules.Expedition.LENGTHS:
		journey.add_item("%s · %d islands" % [mode, Rules.Expedition.LENGTHS[mode]])
	journey.tooltip_text = "Carry powers, evolutions and relics between islands. One loss ends the expedition."
	forecast = CheckButton.new()
	forecast.text = "Weather"
	forecast.button_pressed = true
	for n in A.LEVELS.size():
		level.add_item("Level %d%s" % [n, "   ·   Locked" if n > unlocked else ""])
		level.set_item_disabled(n, n > unlocked)
		level.set_item_tooltip(n, A.LEVELS[n])
	level.select(unlocked)
	for title in A.FACTIONS:
		faction.add_item(title)
	for control in [journey, level, faction, forecast]:
		control.custom_minimum_size = Vector2(220, 42)
		control.add_theme_font_size_override("font_size", 19)
		options.add_child(control)
	details = line("")
	journey.item_selected.connect(func(_i): refresh())
	level.item_selected.connect(func(_i): refresh())
	faction.item_selected.connect(func(_i): refresh())
	var sky := line(A.forecast(island))
	sky.mouse_filter = Control.MOUSE_FILTER_STOP
	sky.tooltip_text = weather_help()
	forecast.toggled.connect(func(on): sky.text = A.forecast(seed_box.text.to_int()) if on else "Clear skies")
	seed_box.text_changed.connect(func(value):
		sky.text = A.forecast(value.to_int()) if forecast.button_pressed else "Clear skies"
		refresh())
	line("Choose two relics", 28)
	line("Select a third to replace the oldest. Hover over a relic to read its effect.", 17)
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	panel.add_child(grid)
	selected.clear()
	for title in A.RELICS:
		var button: Button = menu._button(Button.new(), title, func(): choose(title), false)
		button.custom_minimum_size = Vector2(224, 48)
		button.tooltip_text = A.RELICS[title]
		button.add_theme_font_size_override("font_size", 18)
		grid.add_child(button)
		selected[title] = button
	traits = line("")
	var actions := row()
	actions.add_child(menu._button(Button.new(), "Back", hide, false))
	classic = menu._button(Button.new(), "Classic on this seed", func():
		hide()
		launch.emit({}, seed_box.text.to_int()), false)
	actions.add_child(classic)
	classic.visible = Rules.SPIRITS.has(spirit)
	start = menu._button(Button.new(), "Defend island", begin, true)
	actions.add_child(start)
	_build_rewards(mastery)
	refresh()

func _build_rewards(rank: int) -> void:
	setup_panel = panel
	rewards = VBoxContainer.new()
	rewards.add_theme_constant_override("separation", 16)
	setup_panel.get_parent().add_child(rewards)
	rewards.hide()
	panel = rewards
	line("%s   ·   Mastery %d / 10" % [chosen.capitalize(), rank], 38)
	line("Win Classic or a new Awakening level to advance. Each counts once.")
	line(A.LORE[chosen] if rank >= 2 else "Spirit lore unlocks at rank 2.", 22)
	focus_draft = CheckButton.new()
	focus_draft.text = "Rank 3    ·    Include %s in your first Awaken offer" % A.FOCUS[chosen].capitalize()
	focus_draft.disabled = rank < 3
	heirloom = CheckButton.new()
	var reward: Array = A.HEIRLOOMS[chosen]
	heirloom.text = "Rank 6    ·    Equip %s instead of your second relic" % reward[0]
	heirloom.disabled = rank < 6
	for control in [focus_draft, heirloom]:
		control.add_theme_font_size_override("font_size", 20)
		row().add_child(control)
	line("First %s each turn costs 1 less with %s." % [reward[1].capitalize(), reward[0]])
	line("Card frame", 24)
	frame = OptionButton.new()
	frame.custom_minimum_size.x = 365
	for title in A.FRAMES:
		frame.add_item("%s    ·    Rank %d" % [title, A.FRAMES[title]])
		frame.set_item_disabled(frame.item_count - 1, rank < A.FRAMES[title])
	row().add_child(frame)
	line("Rank 5   ·   Alternate powers     /     Rank 8   ·   Replacement passive")
	line("Rank 9   ·   Unbroken challenge   ·   Win an Awakening island without evolving any powers.")
	row().add_child(menu._button(Button.new(), "Back to setup", back, true))
	panel = setup_panel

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
	if heirloom.button_pressed:
		relics = [title]
	elif title in relics:
		relics.erase(title)
	else:
		if relics.size() == 2:
			relics.pop_front()
		relics.append(title)
	refresh()

func refresh() -> void:
	details.text = A.LEVELS[level.selected] + "    /    " + A.FACTIONS[faction.text]
	var lines := []
	for title in selected:
		var active: bool = title in equipped()
		selected[title].text = ("✓  " if active else "") + title
		var button: Button = selected[title]
		for style in ["normal", "hover", "pressed"]:
			var box: StyleBoxFlat = button.get_theme_stylebox(style)
			box.bg_color = Color("46371d") if active else Color("171f1a")
			if style == "hover":
				box.bg_color = box.bg_color.lightened(0.13)
			box.border_color = Color("e8b45e") if active else Color("405448")
		button.modulate = Color("ffdb96") if active else Color.WHITE
	for title in equipped():
		lines.append(title + "   ·   " + A.RELICS.get(title, A.heirloom_catalog().get(title, "")))
	traits.text = "\n".join(lines) if lines.size() else "Select a relic to see its effect."
	traits.custom_minimum_size.y = 54
	if journey.selected > 0:
		details.text += "\nCarry powers and relics between islands. Lose once and the expedition ends."
	start.text = "Start expedition" if journey.selected > 0 else "Defend island"
	classic.visible = journey.selected == 0 and Rules.SPIRITS.has(chosen)
	classic.disabled = not seed_box.text.is_valid_int()
	start.disabled = equipped().size() != 2 or classic.disabled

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
	line(A.summary(s), 26)
	if s.stats.has("evolved"):
		line("   ·   ".join(s.stats.evolved.values()))
	if s.setup.get("forecast", false):
		line(A.forecast(s.seed))
	var metrics := row()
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
	line(note)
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

func show_journal(profile: Profile, category := "Achievements", page := 0) -> void:
	_reset()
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
		var item := row()
		var heading: Label = menu._text(("✓   " if found else "○   ") + (title.capitalize() if category in ["Spirits", "Powers"] else title), menu._serif_bold, 20, Color("edc27b") if found else Color("aabaae"))
		heading.custom_minimum_size = Vector2(295, 39)
		item.add_child(heading)
		var body: Label = menu._text(description, menu._serif, 18, Color("edeee7"))
		body.custom_minimum_size.x = 780
		item.add_child(body)
	var actions := row()
	if page > 0:
		actions.add_child(menu._button(Button.new(), "Previous", func(): show_journal(profile, category, page - 1), false))
	actions.add_child(menu._button(Button.new(), "Back to spirits", hide, true))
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

func _route(s: State, note: String) -> void:
	line("Island restored", 42)
	line("%s   ·   %d turns so far" % [Rules.Expedition.title(s), Rules.Expedition.total_turns(s)], 24)
	line(note)
	line("Choose your next island", 30)
	var boss: bool = Rules.Expedition.stage(s) + 1 == Rules.Expedition.LENGTHS[s.setup.voyage.length]
	if boss:
		line("The Iron Capital is protected until all waves arrive and its supporting towns leave.")
	else:
		line("Keep your powers, evolutions and relics. The next island starts with fresh roots and energy.")
	var routes := row()
	for option in Rules.Expedition.choices(s):
		var stack := VBoxContainer.new()
		stack.add_theme_constant_override("separation", 12)
		routes.add_child(stack)
		var info := ["%s    ·    Seed %d" % [option.side, option.seed], A.FACTIONS[option.side], option.prize, A.RELICS[option.prize], option.biome, Rules.Expedition.BIOMES[option.biome]]
		if s.setup.forecast:
			info.append(A.forecast(option.seed))
		for i in info.size():
			var field: Label = menu._text(info[i], menu._serif, 23 if i in [2, 4] else 18, Color("f3c273") if i in [2, 4] else Color("d6e5cd"), true)
			field.custom_minimum_size = Vector2(505, 44)
			stack.add_child(field)
		stack.add_child(menu._button(Button.new(), option.label, func():
			checkpoint.emit(option.branch)
			_event(s, option), true))
	var actions := row()
	actions.add_child(menu._button(Button.new(), "View board", hide, false))
	actions.add_child(menu._button(Button.new(), "Main menu", func(): hide(); home.emit(), false))

func _event(s: State, option: Dictionary) -> void:
	_reset()
	line(option.event, 42)
	line("%s   ·   %s   ·   %s" % [option.biome, option.side, option.prize], 24)
	line("Choose a blessing for the next island.")
	var event: Dictionary = Rules.Expedition.EVENTS[option.event]
	for decision in event:
		line(event[decision])
		row().add_child(menu._button(Button.new(), decision.capitalize(), func(): travel.emit(option.branch, decision), true))
	row().add_child(menu._button(Button.new(), "Back to routes", func(): _route_after_reset(s), false))

func _route_after_reset(s: State) -> void:
	checkpoint.emit("")
	_reset()
	_route(s, "")
