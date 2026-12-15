extends SceneTree
const Menu = preload("res://scripts/menu.gd")
const PanelView = preload("res://scripts/island_panel.gd")
const Profile = preload("res://scripts/island_profile.gd")
const Game = preload("res://scripts/game.gd")
const Expedition = preload("res://scripts/expedition.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", message)

func _init() -> void:
	call_deferred("run")

func press(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = down
		root.push_input(event, true)
		await process_frame

func bounds(view: Control, tag: String) -> void:
	await process_frame
	await process_frame
	await process_frame
	var rect := view.get_global_rect()
	print(tag, " ", rect)
	check(Rect2(Vector2.ZERO, root.get_visible_rect().size).encloses(rect), tag + " outside screen")
	for child in view.find_children("*", "Label", true, false):
		if child.is_visible_in_tree() and child.get_parent() is Button:
			check(child.get_parent().get_global_rect().encloses(child.get_global_rect()), child.text + " exceeds its button")

func run() -> void:
	root.size = Vector2i(1600, 900)
	var menu := Menu.new()
	var panel := PanelView.new()
	var profile := Profile.new()
	menu.player = profile
	panel.menu = menu
	panel.player = profile
	root.add_child(menu)
	root.add_child(panel)
	menu.show_main(false)
	check(menu.new_button.has_focus() and menu.new_button.modulate.a == 1 and menu.navigation.modulate.a == 1, "Classic immediately legible and focused")
	await bounds(menu.navigation, "first launch")
	check(not menu.load_button.visible, "hide empty continue slot")
	check(not menu.new_heading.visible, "no New game heading without a save")
	menu.show_main(true, "The saved game couldn't be loaded (it was set aside).")
	await bounds(menu.navigation, "returning player")
	check(menu.load_button.visible, "continue available")
	var seal_bottom: float = root.get_visible_rect().size.y / 2 - 337 - menu.backdrop.lift + 36
	check(seal_bottom <= menu.navigation.get_global_rect().position.y, "title clears the seal")
	check(menu.new_heading.is_visible_in_tree(), "New game heading with a save")
	check(menu.load_button.has_focus() and menu.active_mode == menu.load_button, "Continue takes keyboard priority")
	await press(KEY_DOWN)
	check(menu.new_button.has_focus() and menu.active_mode == menu.new_button, "highlight follows keyboard")
	menu.show_select("tide")
	await bounds(menu._select.get_child(1), "classic")
	check(menu.begin_button.get_parent().get_children() == [menu.back_button, menu.begin_button], "Classic only offers Back and Begin")
	await press(KEY_RIGHT)
	check(menu.spirit_cards.cairn.has_focus(), "move from Tide to Cairn without falling into footer")
	await press(KEY_DOWN)
	check(menu.begin_button.has_focus(), "gallery leads to Begin")
	await press(KEY_LEFT)
	check(menu.back_button.has_focus(), "Left from Begin reaches Back")
	await press(KEY_RIGHT)
	check(menu.begin_button.has_focus(), "Right from Back reaches Begin")
	for card in menu.spirit_cards.values():
		var body = card.get_child(0)
		check(body.size.y <= card.size.y, "portrait and description fit " + str(body.size))
	menu.show_pause()
	await bounds(menu._pause.get_child(1), "pause")
	var changes := []
	panel.preferences.connect(func(m, s, muted, speed, reduced): changes.append([m,s,muted,speed,reduced]))
	panel.show_preferences(0.62, 0.43, true, 1, true)
	await bounds(panel.panel, "preferences")
	check(changes.is_empty(), "opening preferences does not write settings")
	panel.panel.find_children("*", "HSlider", true, false)[0].value = 20
	check(changes == [[0.2,0.43,true,1,true]], "settings preserve independent values")
	for n in 11:
		profile.records["moss/" + str(n)] = {"turn":10, "scars":3, "seed":4}
	for id in ["moss", "tide", "cairn", "mycelia", "gale", "ember"]:
		panel.show_records(profile, id)
		await bounds(panel.panel, id)
		var portrait := Menu.Art.portrait(id)
		check(portrait != null and portrait.resource_path.get_file() == id + ".png", "dedicated portrait " + id)
		check(panel.panel.find_children("*","TextureRect",true,false).any(func(t): return t.texture == portrait), "record artwork " + id)
	panel.configure("moss", 4, 10, 10, 3)
	panel.forecast.button_pressed = false
	panel.faction.select(1)
	panel.roster.item_selected.emit(1)
	await bounds(panel.panel, "grand expedition")
	check(panel.journey.selected == 3 and not panel.forecast.button_pressed and panel.faction.selected == 1, "changing spirits preserves expedition setup")
	check(panel.start.text == "Start expedition", "correct launch action")
	check(panel.selected.size() == 25, "every relic is available")
	var original: Array = panel.equipped()
	panel.slots[1].pressed.emit()
	check(panel.library.visible and not panel.rules_page.visible, "slot opens relic chooser")
	for group in panel.RELIC_GROUPS:
		panel.filters[group].pressed.emit()
		await bounds(panel.panel, group)
		check(panel.selected.values().filter(func(b): return b.visible).size() == 5, "five choices per group")
	panel.selected["Rainstone"].pressed.emit()
	check(panel.equipped() == [original[0], "Rainstone"] and panel.rules_page.visible, "only replace requested slot")
	panel.slots[0].pressed.emit()
	check(panel.selected["Rainstone"].disabled, "prevent duplicate loadout")
	panel.back()
	check(panel.visible and panel.rules_page.visible, "escape cancels relic selection")
	panel.configure("cairn", 18262, 0, 1)
	await bounds(panel.panel, "Cairn setup")
	check(panel.identity.text.contains("Aftershock"), "selected spirit trait")
	panel.setup_panel.hide()
	panel.rewards.show()
	check(panel.path_view.viewed == 2 and not panel.kit.visible, "next rank and locked options")
	for n in range(1,11):
		panel.path_view.select(n)
		await bounds(panel.rewards, "Cairn mastery %d" % n)
		check(panel.reward_status.text.contains("%02d" % n), "preview rank")
	check(panel.equipped() == [original[0], "Rainstone"], "preview does not equip")
	panel.path_view.select(6)
	check(panel.reward_art.find_child("Flavor", true, false).position.y >= 300, "reward card flavor clears the type banner")
	panel.back()
	panel.show_journal(profile)
	await bounds(panel.panel, "achievement medals")
	panel.show_journal(profile, "Achievements", 1)
	await bounds(panel.panel, "final medals")
	panel.configure("ember", 5678, 10, 10)
	panel.heirloom.button_pressed = true
	panel.refresh()
	panel.slots[0].pressed.emit()
	panel.selected["Sunstone"].pressed.emit()
	check(panel.equipped()[1] == panel.A.HEIRLOOMS.ember[0], "heirloom stays equipped")
	panel.heirloom.button_pressed = false
	panel.refresh()
	check(panel.equipped() == ["Sunstone", "Rainstone"], "second relic restored")
	panel.configure("cairn", 1, 4, 6)
	for id in ["moss", "cairn"]:
		panel.roster.item_selected.emit(["moss", "tide", "cairn"].find(id))
	check(panel.level.selected == 0, "no profile: tiers stay capped")
	check(panel.tier_wish == 4, "difficulty survives switching spirits")
	menu.reduced = true
	menu.show_select("moss")
	panel.configure("mycelia", 18262, 0, 1)
	check(not panel.path_view.is_processing() and not menu.auras.moss.visible, "reduced mastery and gallery")
	check(not panel.panel.find_children("*","Control",true,false).any(func(c): return c.get_script() == preload("res://scripts/spirit_aura.gd")), "reduced dossier")
	menu.hide_all()
	await test_chart(panel)
	menu.queue_free()
	panel.queue_free()
	await process_frame
	await test_navigation()
	print("menu UX tests: %d failure(s)" % failures)
	quit(int(failures > 0))

func test_chart(panel: PanelView) -> void:
	var images := []
	for biome in Expedition.BIOMES:
		var texture := PanelView.biome_art(biome)
		check(texture != null and texture not in images, "distinct island art " + biome)
		images.append(texture)
	var won := Game.from_save(Game.decode(FileAccess.get_file_as_string("res://tests/fixtures/short_route.json")))
	check(won != null, "route checkpoint loads")
	if won == null:
		return
	var choices := Expedition.choices(won.state)
	var saves := []
	var picks := []
	panel.checkpoint.connect(func(branch): saves.append(branch))
	panel.travel.connect(func(branch, decision): picks.append([branch, decision]))
	panel.results(won.state, 0, "Mastery 1 / 10\nUnlocked   ·   Minimalist   /   Strong Roots")
	await bounds(panel.panel, "route map")
	for option in choices:
		var buttons := panel.panel.find_children("*", "Button", true, false)
		check(buttons.any(func(b): return b.text == option.label and b.icon == PanelView.biome_art(option.biome)), "branch artwork " + option.branch)
	await press(KEY_RIGHT)
	await press(KEY_ENTER)
	await bounds(panel.panel, "event")
	check(saves == ["ridge"], "keyboard selects High ridge checkpoint")
	for b in panel.panel.find_children("*", "Button", true, false):
		if b.text == "Back to routes":
			b.pressed.emit()
	await process_frame
	check(saves == ["ridge", ""] and picks.is_empty(), "return clears checkpoint without claiming")
	await press(KEY_ENTER)
	await press(KEY_ENTER)
	check(picks == [["grove", Expedition.EVENTS[choices[0].event].keys()[0]]], "keyboard confirms a single blessing")

func test_navigation() -> void:
	var main = preload("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var menu = main.menu
	var overlay = main.island_panel
	check(main.rig.presenting, "title scene uses its own camera pose")
	check(main.get_node("Sun").light_specular == 0.0, "only the dawn reflection on the title")
	for viewport in [Vector2i(1600,900), Vector2i(1440,900), Vector2i(2048,1080), Vector2i(2100,900)]:
		root.size = viewport
		await process_frame
		for angle in 24:
			main.rig.orbit = angle * TAU / 24
			main.rig.compose(10, false)
			for cell in main.map.terrain:
				if main.map.terrain[cell] == main.MapData.T.OCEAN:
					continue
				var screen: Vector2 = main.cam.unproject_position(main.Hex.to_world(cell)) / root.get_visible_rect().size
				check(screen.x > 0.36 and screen.x < 0.98 and screen.y > 0.37 and screen.y < 0.96, "coastline visible at " + str(viewport))
	root.size = Vector2i(1600,900)
	main.rig.compose(0, true)
	var still_pose: Transform3D = main.cam.global_transform
	main.rig.compose(5, true)
	check(main.cam.global_transform.is_equal_approx(still_pose), "reduced motion skips camera arrival")
	for label in ["Records", "Journal", "Settings", "Awakening", "Expedition"]:
		var matches := 0
		for button in menu.navigation.find_children("*", "Button", true, false):
			if button.text == label or button.accessibility_name == label:
				matches += 1
				button.pressed.emit()
		check(matches == 1 and overlay.visible and not menu.visible, label + " opens an exclusive overlay")
		if label in ["Awakening", "Expedition"]:
			check(overlay.journey.selected == int(label == "Expedition"), label + " opens the correct setup")
		overlay.back()
		check(menu.visible and menu.main_visible() and not overlay.visible, label + " returns to home")
		await process_frame
	menu.new_button.pressed.emit()
	check(menu.select_visible(), "Classic opens the spirit gallery")
	menu.back_button.pressed.emit()
	check(menu.main_visible(), "return from Classic")
	var cf := ConfigFile.new()
	for bad in ["loud", [1], NAN]:
		cf.set_value("audio", "music", bad)
		check(main._number(cf, "audio", "music", 0.6) == 0.6, "bad settings value falls back: " + str(bad))
	main.hud.show_levels(0.5, 0.5, true)
	check(main.hud.music_slider.get_parent().modulate.a < 1.0, "HUD shows mute")
	main.hud.show_levels(0.5, 0.5, false)
	check(main.hud.music_slider.get_parent().modulate.a == 1.0, "HUD shows unmute")
	main._start_game(4, false, "moss")
	check(not main.rig.presenting and is_equal_approx(main.cam.position.length(), 18.0), "play restores tabletop camera")
	check(main.get_node("Sun").light_specular > 0.0, "tabletop lighting restored")
	main.queue_free()
	# Let the audio mixer release active click and music streams before quitting.
	await create_timer(0.25).timeout
