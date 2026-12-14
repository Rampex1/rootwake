extends SceneTree

const Game = preload("res://scripts/game.gd")
const X = preload("res://scripts/expedition.gd")
const R = Game.Rules
const S = Game.GameState
const PanelView = preload("res://scripts/island_panel.gd")
const Menu = preload("res://scripts/menu.gd")
const Profile = preload("res://scripts/island_profile.gd")
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", message)

func config(length: String) -> Dictionary:
	return {"level":0, "balance":2, "forecast":true, "faction":"Homesteaders", "relics":["Eclipse","Morning Dew"], "voyage":X.first(length, 4, "Homesteaders")}

func _init() -> void:
	call_deferred("run")

func round_trip(g: Game) -> Game:
	var copy := Game.from_save(Game.decode(Game.encode(g.to_save())))
	check(copy != null and copy.state.digest() == g.state.digest(), "round trip " + X.title(g.state))
	return copy

func run() -> void:
	var menu := Menu.new()
	var panel := PanelView.new()
	root.add_child(menu)
	root.add_child(panel)
	panel.menu = menu
	await test_event_resume(panel)
	var picks := []
	panel.travel.connect(func(branch, decision): picks.append([branch, decision]))
	for length in X.LENGTHS:
		var g := Game.new()
		g.start(4, "cairn", config(length))
		for n in X.LENGTHS[length]:
			check(X.stage(g.state) == n + 1, "stage counter")
			check(g.state.setup.relics.size() == n + 2, "one reward per crossing")
			var loaded := round_trip(g)
			if loaded == null:
				break
			if X.final_island(g.state):
				test_boss(g)
				break
			check(X.advance(g.state, "grove").is_empty(), "unfinished island cannot advance")
			if n == 0:
				for turn in 3:
					g.act({"type":"growth","option":"gather"})
					g.end_turn()
				g.act({"type":"evolve","id":"tremor","pick":"Deep Fracture"})
				g.act({"type":"growth","option":"awaken","pick":R.offer(g.state).front()})
				round_trip(g)
			# Synthetic win to test every checkpoint and route length independently.
			g.state.result = S.Result.WIN
			g.state.phase = S.Phase.OVER
			var options := X.choices(g.state)
			check(options.size() == 2 and options[0].prize != options[1].prize, "unique rewards")
			check(X.choices(g.state) == options, "fixed options")
			if n == 0:
				panel.results(g.state, 0, "")
				await process_frame
				await process_frame
				check(panel.panel.size.x <= 1600 and panel.panel.size.y <= 900, "route fits")
				for control in panel.panel.find_children("*", "Button", true, false):
					if control.text == "High ridge":
						control.pressed.emit()
				await process_frame
				var decision: String = X.EVENTS[options[1].event].keys()[1]
				for control in panel.panel.find_children("*", "Button", true, false):
					if control.text == decision.capitalize():
						control.pressed.emit()
				check(not picks.is_empty() and picks.back() == ["ridge", decision], "branch and event selection")
			var route := X.advance(g.state, options[n % 2].branch)
			var old_powers := g.state.powers.duplicate()
			g.start(route.seed, "cairn", route.setup)
			check(g.state.powers == old_powers and R.A.evolution(g.state,"tremor") == "Deep Fracture", "inherited build")
			check(g.state.turn == 1 and g.state.towns.is_empty(), "fresh island")
			check(X.restart(g.state).setup == config(length), "restart returns original setup")
	var g := Game.new()
	g.start(4,"cairn",config("Short"))
	var bad := g.to_save()
	bad.setup.voyage.route.append("fake")
	check(Game.from_save(bad) == null, "malformed route")
	while g.state.result == S.Result.NONE:
		g.act({"type":"growth","option":"gather"})
		g.end_turn()
	check(g.state.result == S.Result.LOSE and X.choices(g.state).is_empty(), "loss ends run")
	menu.queue_free()
	panel.queue_free()
	await process_frame
	print("expedition tests: %d failure(s)" % failures)
	quit(int(failures > 0))

func test_boss(g: Game) -> void:
	var s := g.state
	g.act({"type":"growth","option":"gather"})
	g.end_turn()
	round_trip(g)
	check(s.towns.size() > 0 and s.towns[0].get("citadel", false), "boss lands")
	var boss: Dictionary = s.towns[0]
	var cap: int = boss.resolve
	R.damage(s, boss, 100)
	check(boss.resolve == cap, "shield while waves pending")
	var second: Vector2i = s.map.terrain.keys().filter(func(c): return R.legal_landing(s,c))[0]
	R.new_town(s, second)
	s.next_wave = R.A.waves(s, R.WAVES).size()
	R.damage(s, boss, 100)
	check(boss.resolve == cap, "shield while supporters present")
	for town in s.towns:
		if town.id != boss.id:
			R.damage(s, town, 100)
	R.damage(s, boss, 100)
	R.end_check(s, false)
	check(s.result == S.Result.WIN and not X.pending(s), "capital victory")
	var profile := Profile.new()
	var book := profile._discoveries(s, {})
	check("Across the Sea" in book.Achievements, "journey award")

# A legal seed 4 victory keeps this independent of the bot's evolving strategy.
func test_event_resume(panel: PanelView) -> void:
	var data := Game.decode(FileAccess.get_file_as_string("res://tests/fixtures/short_route.json"))
	var won := Game.from_save(data)
	check(won != null and X.pending(won.state), "replay a completed island")
	if won == null:
		return
	for route in X.choices(won.state):
		won.event_branch = route.branch
		var loaded := round_trip(won)
		if loaded == null:
			continue
		check(loaded.event_branch == route.branch, "remember selected route")
		panel.results(loaded.state, 0, "", loaded.event_branch)
		await process_frame
		var buttons := panel.panel.find_children("*", "Button", true, false)
		check(buttons.any(func(b): return b.text == "Back to routes"), "resume at event")
		for decision in X.EVENTS[route.event]:
			check(X.advance(loaded.state, loaded.event_branch, decision) == X.advance(won.state, route.branch, decision), "same reward after resume")
	data.event_branch = "invalid"
	check(Game.from_save(data) == null, "reject unknown event route")
