extends SceneTree
const Game = preload("res://scripts/game.gd")
const R = preload("res://scripts/rules.gd")
const A = R.A
const S = R.GameState
const Profile = preload("res://scripts/island_profile.gd")
const Menu = preload("res://scripts/menu.gd")
const IslandPanel = preload("res://scripts/island_panel.gd")
var failures := 0
var launched := {}

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		printerr("FAIL ", message)

func config(n: int, items: Array, side := "Homesteaders") -> Dictionary:
	return {"balance": 2, "level": n, "relics": items, "faction": side, "forecast": true}

func _init() -> void:
	call_deferred("run")

func run() -> void:
	var legacy := '{"digest":"58942867","record":[{"option":"gather","type":"growth"},{"type":"end"}],"seed":17,"spirit":"moss","turn":2,"version":2}'
	check(Game.from_save(Game.decode(legacy)) != null, "pre-Awakening Classic save")
	var items := A.RELICS.keys()
	for i in 33:
		var g := Game.new()
		var setup := config(i % 11, [items[i % items.size()], items[(i + 1) % items.size()]], A.FACTIONS.keys()[i % A.FACTIONS.size()])
		g.start(i, R.SPIRITS.keys()[i / 11], setup)
		var digest := g.state.digest()
		check(g.act({"type":"growth", "option":"gather"}) and g.undo() and digest == g.state.digest(), "undo %d" % i)
		while g.state.phase != S.Phase.OVER and g.state.turn <= 12:
			check(g.act({"type":"growth", "option":"gather"}), "gather")
			var preview := g.preview().digest()
			if not g.end_turn():
				check(false, "end turn")
				break
			check(preview == g.state.digest(), "preview %d" % i)
		check(g.state.phase == S.Phase.OVER, "bounded game")
		var loaded := Game.from_save(Game.decode(Game.encode(g.to_save())))
		check(loaded != null and loaded.state.stats == g.state.stats, "save %d" % i)
		var bad := g.to_save()
		bad.setup.level = 11
		check(Game.from_save(bad) == null, "invalid level")
	test_relics()
	test_combos()
	test_balance()
	test_profile()
	test_progression()
	test_evolutions()
	var m := Menu.new()
	var panel := IslandPanel.new()
	root.add_child(m)
	root.add_child(panel)
	panel.menu = m
	panel.launch.connect(func(setup, _island): launched = setup)
	panel.configure("tide", 57, 2)
	await process_frame
	await process_frame
	check(panel.level.is_item_disabled(3) and panel.level.selected == 2, "level lock")
	check(panel.panel.size.x <= 1600 and panel.panel.size.y <= 900, "setup fits viewport")
	panel.selected["Rainstone"].pressed.emit()
	panel.start.pressed.emit()
	check(A.valid(launched) and "Rainstone" in launched.relics, "setup launch")
	check(panel.kit.disabled and panel.passive.disabled and panel.heirloom.disabled and panel.focus_draft.disabled, "locked mastery options")
	panel.player = Profile.new()
	panel.player.records["cairn/classic"] = {}
	panel.configure("moss", 57, 0, 1)
	check(not panel.roster.is_item_disabled(3) and panel.roster.is_item_disabled(4), "new roster lock")
	panel.roster.item_selected.emit(3)
	check(panel.chosen == "ember" and panel.start.text == "Defend island", "select extra spirit")
	for id in R.SPIRITS.keys() + A.EXTRA.keys():
		panel.configure(id, 57, 10, 10)
		panel.kit.button_pressed = true
		panel.passive.button_pressed = true
		panel.focus_draft.button_pressed = true
		panel.heirloom.button_pressed = true
		panel.frame.select(3)
		panel.setup_panel.hide()
		panel.rewards.show()
		await process_frame
		await process_frame
		check(panel.rewards.size.x <= 1600 and panel.rewards.size.y <= 900, "reward layout " + id)
		panel.back()
		panel.start.pressed.emit()
		check(A.valid(launched, id) and launched.frame == "Ascended", "reward selection " + id)
		var game := Game.new()
		game.start(57, id, launched)
		check(R.offer(game.state)[0] == A.FOCUS[id], "focused offer " + id)
		var signature: String = A.HEIRLOOMS[id][1]
		check(A.discount(game.state, signature) == 1, "heirloom discount " + id)
		game.act({"type":"growth","option":"awaken","pick":A.FOCUS[id]})
		var reloaded := Game.from_save(Game.decode(Game.encode(game.to_save())))
		check(reloaded != null and reloaded.state.digest() == game.state.digest(), "reward replay " + id)
		var hud := IslandPanel.Hud.new()
		root.add_child(hud)
		hud.show_game(game)
		check(hud.cards[signature].get_node("Frame").self_modulate == Color("ffcf76"), "earned card frame " + id)
		hud.queue_free()
	var state := R.new_game(57, "mycelia", launched)
	state.turn = 4
	var picked := []
	panel.evolve.connect(func(action): picked.append(action))
	panel.show_evolution(state, "overgrow")
	await process_frame
	await process_frame
	check(panel.panel.size.x <= 1600 and panel.panel.size.y <= 900, "evolution fits")
	for button in panel.panel.find_children("*", "Button", true, false):
		if button.text == "Rebirth":
			button.pressed.emit()
	check(picked.size() == 1 and picked[0].pick == "Rebirth", "evolve button signal")
	panel.results(state, 0, "test")
	await process_frame
	check(panel.panel.size.y <= 900, "results fit")
	for category in Profile.CATEGORIES:
		panel.show_journal(Profile.new(), category)
		await process_frame
		await process_frame
		check(panel.panel.size.x <= 1600 and panel.panel.size.y <= 900, "journal fits " + category)
	m.queue_free()
	panel.queue_free()
	await process_frame
	print("awakening tests: %d failure(s)" % failures)
	quit(int(failures > 0))

func test_profile() -> void:
	var path := "/tmp/rootwake-%d.json" % OS.get_process_id()
	var p := Profile.new()
	var s := R.new_game(1, "moss", config(0, ["Amber","Rainstone"]))
	s.result = S.Result.LOSE
	p.finish(s, 0, path)
	check(p.unlocked("moss") == 0, "loss")
	check(p.journal.Relics.size() == 2 and p.journal.Achievements.is_empty(), "loss discoveries")
	s.result = S.Result.WIN
	p.finish(s, 2, path)
	p.finish(s, 2, path)
	var q := Profile.new()
	q.load_file(path)
	check(q.unlocked("moss") == 1 and q.unlocked("tide") == 0, "isolated, idempotent unlock")
	check("First Light" in q.journal.Achievements and "Minimalist" in q.journal.Achievements, "badges reload")
	check(q.journal.Powers.size() == 2 and q.journal.Relics.size() == 2, "duplicate discoveries ignored")
	check(q.mastery("moss") == 2 and q.mastery("tide") == 1, "mastery survives reload and ignores duplicate wins")
	q.records["moss/classic"] = {}
	check(q.mastery("moss") == 3, "Classic mastery credit")
	for n in 11:
		q.records["moss/" + str(n)] = {}
	check(q.mastery("moss") == 10, "mastery cap")
	DirAccess.remove_absolute(path)

func test_relics() -> void:
	var s := R.new_game(1, "tide", config(0, ["Endless Current","Echo Shell"]))
	check(R.cost(s,"flood") == 1, "water discount")
	s.used.append("undertow")
	check(R.cost(s,"flood") == 2 and R.cost(s,"undertow") == 1, "shared discount and echo")
	s = R.new_game(3, "moss", config(0, ["Sleeping Seed","Morning Dew"]))
	for i in 3:
		var action := {"type":"growth","option":"spread"}
		action.target = R.targets(s, action)[0]
		R.apply(s, action)
		if i < 2:
			for step in range(1, 8): R.settle(s, step)
	check(s.phase == S.Phase.GROWTH and s.stats.spread == 3, "free third growth")

func test_combos() -> void:
	var state := R.new_game(3, "moss", config(0, ["Earth's Wrath", "Fractured Heart"]))
	var site := Vector2i(1, 0)
	var nearby := [Vector2i(1, 1), Vector2i(2, 0)]
	for c in [site] + nearby:
		state.map.terrain[c] = R.T.MEADOW
		state.map.surface[c] = R.MapData.Surface.NATURAL
		state.roots.erase(c)
	var first := R.new_town(state, site, 1)
	R.new_town(state, nearby[0], 2)
	R.new_town(state, nearby[1], 2)
	R.damage(state, first, 1)
	check(state.stats.get("departures") == 3, "bounded departure chain")
	state = R.new_game(3, "cairn", config(10, ["Eclipse", "Morning Dew"]))
	for n in 7:
		R.apply(state, {"type":"growth","option":"gather"})
		R.resolve_settlers(state)
	check(state.next_wave == 5 and state.towns.back().get("capital", false), "final capital")
	var capital: Dictionary = state.towns.back()
	R.damage(state, capital, 2)
	check(capital.resolve == 7, "fortified first hit")
	R.damage(state, capital, 2)
	check(capital.resolve == 5, "armor spent")
	state = R.new_game(7, "moss", config(0, ["Rainstone","Fungal Network"]))
	state.energy = 12
	R.apply(state, {"type":"growth","option":"gather"})
	var action := {"type":"power","id":"overgrow"}
	var restored := 0
	for cell in state.map.terrain:
		if not R.is_soil(state.map, cell) or state.roots.has(cell):
			continue
		if R.Hex.distance(cell, state.roots.keys()[0]) > 2:
			continue
		R.scar(state, cell)
		action.target = cell
		R.apply(state, action)
		restored += 1
		if restored == 3:
			break
	check(state.energy == 10 and state.roots.has(action.target), "one refund and a new root")

func test_balance() -> void:
	var cfg := config(8, ["Endless Current", "Eclipse"])
	var s := R.new_game(4, "tide", cfg)
	check(R.cost(s, "tremor") == 1 and R.TREMOR_DAMAGE == 2, "first Tremor preserved")
	check(R.direct_damage(s, "quake", 1, true) == 2, "Eclipse scales Quake preview")
	for water in ["squall", "wellspring"]:
		check(A.discount(s, water) == 1, "new water discount " + water)
	s.used.assign(["wellspring"])
	check(A.discount(s, "squall") == 0, "one water discount per turn")
	s.used.assign(["tremor"])
	check(R.cost(s, "tremor") == 3, "repeated Tremor surcharge")
	s.setup.relics = ["Stormcaller", "Eclipse"]
	for combo in [["quake", "windseed", "squall"], ["wisp","regrow","wellspring"], ["dread","quake","squall"]]:
		s.used.assign(combo)
		check(A.storm(s) and not A.storm(s), "Stormcaller once across new elements")
		s.turn += 1
	s = R.new_game(4, "tide", cfg)
	s.landings[0].resolve = 3
	R.settle(s, 5)
	var t: Dictionary = s.towns.front()
	check(t.struck and t.resolve == 3, "shaken landing strips armor")
	s.worked[Vector2i.ZERO] = 0
	s.owner[Vector2i.ZERO] = t.id
	R.damage(s, t, 2)
	check(t.resolve == 2, "farm shield on first hit")
	R.damage(s, t, 1)
	check(t.resolve == 1, "farm shield spent")
	var g := Game.new()
	cfg.erase("balance")
	g.start(4, "tide", cfg)
	check(R.cost(g.state, "flood") == 2, "original Awakening costs")
	g.act({"type":"growth","option":"gather"})
	g.end_turn()
	check(Game.from_save(Game.decode(Game.encode(g.to_save()))) != null, "unmarked Awakening replay")

func test_progression() -> void:
	var path := "/tmp/rootwake-legacy-%d.json" % OS.get_process_id()
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string('{"version":1,"records":{"moss/classic":{"turn":10,"scars":2,"seed":4}}}')
	file.close()
	var p := Profile.new()
	p.load_file(path)
	check(p.available("mycelia") and not p.available("gale"), "v1 wins unlock spirits")
	check("First Light" in p.journal.Achievements, "v1 records credit achievements")
	for id in R.SPIRITS.keys() + A.EXTRA.keys():
		for flags in 4:
			var setup := config(0, ["Amber","Wind Seed"])
			setup.loadout = bool(flags & 1)
			setup.alternate = bool(flags & 2)
			var g := Game.new()
			g.start(4, id, setup)
			var start := g.state.digest()
			if setup.loadout:
				check(g.state.powers == A.LOADOUTS[id], "alternate pair " + id)
			if setup.alternate:
				check(A.passive(g.state) == A.PASSIVES[id][0], "passive " + id)
			check(g.act({"type":"growth","option":"gather"}), "growth")
			check(g.undo() and g.state.digest() == start, "variant undo")
			g.act({"type":"growth","option":"gather"})
			g.end_turn()
			var loaded := Game.from_save(Game.decode(Game.encode(g.to_save())))
			check(loaded != null and loaded.state.digest() == g.state.digest(), "variant replay " + id)
	var state := R.new_game(4, "tide")
	state.result = S.Result.WIN
	p.finish(state, 0, path)
	var q := Profile.new()
	q.load_file(path)
	check(q.available("gale") and q.available("mycelia") and not q.available("ember"), "migration preserves both wins")
	DirAccess.remove_absolute(path)
	var g := Game.new()
	g.start(4, "ember", config(0, ["Amber","Wind Seed"]))
	var root_cell: Vector2i = g.state.roots.keys()[0]
	var tree: Vector2i = R.Hex.neighbors(root_cell).filter(func(c): return not g.state.roots.has(c))[0]
	g.state.map.terrain[tree] = R.T.FOREST
	var fuel: Variant = R.fuel(g.state)
	var old_energy := g.state.energy
	g.act({"type":"growth","option":"gather"})
	check(g.state.map.surface[fuel] == R.MapData.Surface.SCARRED and g.state.energy == old_energy + 5, "Ember kindling")
	g.start(4, "mycelia", config(0, ["Amber","Wind Seed"]))
	var spread := {"type":"growth","option":"spread"}
	var cells := R.targets(g.state, spread).filter(func(c): return R.Hex.neighbors(c).filter(func(n): return g.state.roots.has(n)).size() == 2)
	check(not cells.is_empty(), "network fixture")
	if not cells.is_empty():
		spread.target = cells[0]
		check(g.act(spread) and g.state.energy == 6, "Mycelia links roots")
	g.start(4, "gale", config(0, ["Amber","World Tree"]))
	var landing := {"hex":Vector2i(80,80),"resolve":3}
	g.state.landings.assign([landing])
	R._redirect(g.state, landing)
	check(landing.hex != Vector2i(80,80) and landing.resolve == 3 and R.legal_landing(g.state, landing.hex), "Crosswind keeps shaken landing")

func test_evolutions() -> void:
	var setup := config(0, ["Amber", "Wind Seed"])
	var g := Game.new()
	g.start(4, "moss", setup)
	var choice := {"type":"evolve","id":"overgrow","pick":"Rebirth"}
	check(not g.act(choice), "no early evolution")
	for i in 3:
		g.act({"type":"growth","option":"gather"})
		g.end_turn()
	var old := g.state.digest()
	check(g.act(choice) and not g.act(choice), "one choice on turn four")
	check(g.undo() and g.state.digest() == old, "undo evolution")
	check(g.act(choice), "choose after undo")
	var loaded := Game.from_save(Game.decode(Game.encode(g.to_save())))
	check(loaded != null and A.evolution(loaded.state, "overgrow") == "Rebirth", "evolution replay")
	g.state.turn = 8
	check(not g.act({"type":"evolve","id":"overgrow","pick":"Wild Bloom"}), "exclusive evolution")
	check(g.act({"type":"evolve","id":"thicket","pick":"Ironwood"}), "second evolution")
	var profile := Profile.new()
	var book := profile._discoveries(g.state, {})
	check(book.Evolutions.size() == 2, "journal evolution count")
	for id in A.PATHS:
		for branch in A.PATHS[id]:
			var s := R.new_game(5, "moss", setup)
			var target := Vector2i.ZERO
			var neighbor := Vector2i(1, 0)
			var distant := Vector2i(2, 0)
			s.turn = 4
			s.landings.clear()
			s.roots = {Vector2i(-1, 0): true}
			for c in [target, neighbor, distant, Vector2i(-1, 0)]:
				s.map.terrain[c] = R.T.MEADOW
				s.map.surface[c] = R.MapData.Surface.NATURAL
			s.powers.assign([id])
			s.phase = S.Phase.POWERS
			s.energy = 10
			var owner := R.new_town(s, neighbor)
			owner.intent = {"kind":R.FARM,"target":distant}
			match id:
				"overgrow":
					R.scar(s, target)
					R.scar(s, Vector2i(0,1))
				"tremor", "mist":
					var t := R.new_town(s, target)
					t.intent = {"kind":R.FARM,"target":distant}
				"undertow":
					s.landings.append({"hex":target})
				"flood", "rockslide":
					s.map.terrain[target] = R.T.HILLS
					s.map.rivers.edges[R.Hex.edge(target, 0)] = 0
					s.map.set_improvement(distant, R.MapData.Improvement.new(R.MapData.Kind.FARM, R.MapData.State.COMPLETE))
					s.owner[distant] = owner.id
			R.apply(s, {"type":"evolve","id":id,"pick":branch})
			check(IslandPanel.Hud.card(s, id).title == branch, "card title " + branch)
			R.apply(s, {"type":"power","id":id,"target":target})
			match branch:
				"Seismic Wave": check(owner.resolve == 4, branch)
				"Deep Fracture": check(s.towns.back().resolve == 2, branch)
				"Rebirth": check(s.roots.has(target), branch)
				"Wild Bloom": check(s.stats.restored == 2, branch)
				"Tsunami", "Avalanche": check(not s.owner.has(distant), branch)
				"Deluge": check(R.cost(s, id) == 1, branch)
				"Moonveil": check(s.towns.back().fog_until == 6, branch)
				"Rolling Fog": check(owner.intent.kind == R.IDLE, branch)
				"Ironwood": check(s.thickets[target] == 7, branch)
				"Creeping Vines": check(s.thickets.size() > 1 and not s.thickets.has(neighbor), branch)
				"Riptide": check(s.landings.front().resolve == 2, branch)
				"Backwash": check(s.energy == 11, branch)
				"Landslide": check(s.thickets.get(target) == 5, branch)
