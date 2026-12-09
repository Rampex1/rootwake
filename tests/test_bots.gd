extends SceneTree
## Run: godot --headless --path . --script res://tests/test_bots.gd
## Three bots play whole games on seeds 0-99 through Game; checks the balance targets of
## research/design/rules-engine.md §8 and prints the numbers G4 tunes against.

const Hex = preload("res://scripts/hex.gd")
const MapData = preload("res://scripts/map_data.gd")
const GameState = preload("res://scripts/game_state.gd")
const Rules = preload("res://scripts/rules.gd")
const Game = preload("res://scripts/game.gd")

const SEEDS := 100
const TURN_CAP := 50
const BOTS := ["idle", "random", "greedy"]

var fails := 0
var _usec := 0  # end_turn + a fresh preview, summed (per bot, reset in _run_bot)
var _turns := 0
var _ms := []  # avg end_turn + preview per bot
var _random_ended_early := 0


func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		printerr("FAIL: ", msg)


func _init() -> void:
	var reasons := {}
	var stats := {}
	for bot in BOTS:
		stats[bot] = _run_bot(bot, reasons)
	for r in ["scarred", "roots", "outlasted"]:
		check(reasons.get(r, 0) > 0, "every loss reason occurs across the runs: %s (%s)" % [r, reasons])
	check(stats.random.wins * 100 < 5 * SEEDS, "random wins < 5%% (%d of %d)" % [stats.random.wins, SEEDS])
	check(stats.greedy.wins * 100 >= 20 * SEEDS and stats.greedy.wins * 100 <= 80 * SEEDS,
		"greedy wins 20-80%% (%d of %d)" % [stats.greedy.wins, SEEDS])
	check(stats.greedy.wins > 0 and stats.greedy.win_turn >= 10, "greedy median winning turn >= 10 (%s)" % stats.greedy.win_turn)
	for i in BOTS.size():
		check(_ms[i] < 2.0, "%s: end_turn + preview < 2 ms (%.3f)" % [BOTS[i], _ms[i]])
	_check_actions_complete()
	print("bot tests: %d failure(s)" % fails)
	quit(1 if fails > 0 else 0)


## Plays every seed twice with one bot; returns its summary and adds its loss reasons.
func _run_bot(bot: String, reasons: Dictionary) -> Dictionary:
	_usec = 0
	_turns = 0
	var wins := 0
	var lengths := []
	var win_turns := []
	var lost := {}
	var moved := 0
	var landed := 0
	var early_scars := 0
	for sd in SEEDS:
		var a := _play(bot, sd)
		var b := _play(bot, sd)
		check(a.digest == b.digest and a.reason == b.reason, "%s seed %d: same game twice" % [bot, sd])
		check(a.over and a.turn <= Rules.LAST_TURN, "%s seed %d: over by turn %d (turn %d, over %s)" % [bot, sd, Rules.LAST_TURN, a.turn, a.over])
		lengths.append(a.turn)
		moved += a.moved
		landed += a.landed
		if a.result == GameState.Result.WIN:
			wins += 1
			win_turns.append(a.turn)
		else:
			var k := _reason_key(a.reason)
			lost[k] = lost.get(k, 0) + 1
			reasons[k] = reasons.get(k, 0) + 1
			if k == "scarred" and a.turn < Rules.LAST_TURN:
				early_scars += 1
	var out := {"wins": wins, "length": _median(lengths), "win_turn": _median(win_turns)}
	_ms.append(_usec / 1000.0 / maxi(_turns, 1))
	print("timing: %s end_turn + preview %.3f ms (avg of %d turns)" % [bot, _ms[-1], _turns])
	if bot == "random":
		check(_random_ended_early > 0, "random sometimes ends its turn with legal actions left")
	var by_turn := {}
	for t in win_turns:
		by_turn[t] = by_turn.get(t, 0) + 1
	print("%-6s wins %3d/%d, losses %s, median length %s, median winning turn %s %s, landings moved %d/%d, scar losses before turn %d: %d"
		% [bot, wins, SEEDS, lost, out.length, out.win_turn, by_turn, moved, landed, Rules.LAST_TURN, early_scars])
	return out


## One game: {over, turn, result, reason, digest, moved, landed}.
func _play(bot: String, sd: int) -> Dictionary:
	var g: Game = Game.new()
	g.start(sd)
	var moved := 0
	var landed := 0
	var n := 0
	while g.state.phase != GameState.Phase.OVER and n < TURN_CAP:
		n += 1
		_play_turn(bot, g)
		if g.state.phase == GameState.Phase.OVER:
			break  # won mid-turn
		var telegraphed: Array = g.state.landings.map(func(l): return l.hex)
		var towns_before := g.state.towns.size()
		var p: int = g.preview().digest()
		var t0 := Time.get_ticks_usec()
		var fresh := g.state.clone()
		Rules.resolve_settlers(fresh)
		var turn: int = g.state.turn
		check(g.end_turn(), "%s seed %d turn %d: end_turn" % [bot, sd, turn])
		_usec += Time.get_ticks_usec() - t0
		_turns += 1
		check(g.state.digest() == p, "%s seed %d turn %d: preview == outcome" % [bot, sd, turn])
		for t in g.state.towns.slice(towns_before):
			landed += 1
			if not t.home in telegraphed:
				moved += 1
	return {"over": g.state.phase == GameState.Phase.OVER, "turn": g.state.turn, "result": g.state.result,
		"reason": g.state.reason, "digest": g.state.digest(), "moved": moved, "landed": landed}


## Plays one turn's growth and powers (not End turn).
func _play_turn(bot: String, g: Game) -> void:
	match bot:
		"idle":
			g.act({"type": "growth", "option": "gather"})
		"random":
			var step := 0
			while g.state.phase != GameState.Phase.OVER:
				var opts := actions(g.state)
				var can_end := g.state.phase == GameState.Phase.POWERS
				var k := Rules.rng(g.state.seed, g.state.turn, "bot", step).randi_range(0, opts.size() - (0 if can_end else 1))
				step += 1
				if k == opts.size():
					if not opts.is_empty():
						_random_ended_early += 1
					return
				check(g.act(opts[k]), "random: a listed action is legal")
		"greedy":
			while g.state.phase != GameState.Phase.OVER:
				var best: Variant = null
				var best_score := -INF
				if g.state.phase == GameState.Phase.POWERS:
					best_score = score(g.preview())
				for a in actions(g.state):
					var c := g.state.clone()
					Rules.apply(c, a)
					var sc := score(c)
					if sc > best_score:
						best = a
						best_score = sc
				if best == null:
					return
				check(g.act(best), "greedy: the best action is legal")


## Every legal action, in a fixed order.
static func actions(s: GameState) -> Array:
	var near := {}
	for r in s.roots:
		for c in _disc(r, maxi(Rules.RANGE, Rules.SPREAD_REACH)):
			near[c] = true
	var hexes: Array = near.keys()
	hexes.sort()
	var out := [{"type": "growth", "option": "gather"}, {"type": "growth", "option": "awaken"}]
	for c in hexes:
		out.append({"type": "growth", "option": "spread", "target": c})
	var ids: Array = s.powers.duplicate()
	ids.sort()
	for id in ids:
		for c in hexes:
			out.append({"type": "power", "id": id, "target": c})
	return out.filter(func(a): return Rules.legal(s, a) == "")


## Hexes within n of c.
static func _disc(c: Vector2i, n: int) -> Array:
	var out := []
	for dq in range(-n, n + 1):
		for dr in range(-n, n + 1):
			var h := c + Vector2i(dq, dr)
			if Hex.distance(c, h) <= n:
				out.append(h)
	return out


## Greedy's one-ply score (design §8).
static func score(s: GameState) -> float:
	var gone := 0
	var worn := 0
	var homes := []
	for t in s.towns:
		if t.alive:
			worn += Rules.MAX_RESOLVE - t.resolve
			homes.append(t.home)
		else:
			gone += 1
	var scars: int = s.map.surface.values().count(MapData.Surface.SCARRED)
	var dist := 0  # each live village's distance to its nearest root, summed (design: nearest only)
	if not s.roots.is_empty():
		for h in homes:
			var d := 1 << 30
			for r in s.roots:
				d = mini(d, Hex.distance(r, h))
			dist += d
	return 10 * gone + worn - 2 * scars + s.roots.size() + 0.5 * s.energy - 2 * dist


static func _reason_key(reason: String) -> String:
	if "scarred" in reason:
		return "scarred"
	if "roots" in reason:
		return "roots"
	if "outlasted" in reason:
		return "outlasted"
	return reason


static func _median(a: Array) -> Variant:
	if a.is_empty():
		return null
	var b := a.duplicate()
	b.sort()
	var n := b.size()
	return b[n / 2] if n % 2 == 1 else (b[n / 2 - 1] + b[n / 2]) / 2.0


## actions() lists exactly the legal actions: compared with every map hex x every option, on
## states from random play (seeds 0-4), so a reach above 2 can't silently drop actions.
func _check_actions_complete() -> void:
	var states := 0
	for sd in 5:
		var g: Game = Game.new()
		g.start(sd)
		while g.state.phase != GameState.Phase.OVER and states < 200:
			for step in 4:
				states += 1
				var all := _scan(g.state)
				check(actions(g.state) == all, "actions() == full scan (seed %d turn %d)" % [sd, g.state.turn])
				if all.is_empty() or g.state.phase == GameState.Phase.OVER:
					break
				g.act(all[Rules.rng(sd, g.state.turn, "scan", step).randi_range(0, all.size() - 1)])
			if g.state.phase == GameState.Phase.OVER or not g.end_turn():
				break


func _scan(s: GameState) -> Array:
	var hexes: Array = s.map.terrain.keys()
	hexes.sort()
	var out := [{"type": "growth", "option": "gather"}, {"type": "growth", "option": "awaken"}]
	for c in hexes:
		out.append({"type": "growth", "option": "spread", "target": c})
	var ids: Array = s.powers.duplicate()
	ids.sort()
	for id in ids:
		for c in hexes:
			out.append({"type": "power", "id": id, "target": c})
	return out.filter(func(a): return Rules.legal(s, a) == "")
