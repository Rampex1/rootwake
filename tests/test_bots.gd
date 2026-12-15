extends SceneTree
## Run: godot --headless --path . --script res://tests/test_bots.gd [-- --spirit=ID] [--seeds=N] (default moss,
## 100 seeds); tests/bots.sh [--seeds=N] runs every spirit in parallel and checks the loss reasons over all of
## them. --seeds=N (N < 100) is a quick look while working: same checks on fewer seeds, noisier; the
## milestone gate is the full 100.
## Three bots play whole games on seeds 0-99 through Game; checks the balance targets of
## research/design/rules-engine.md §8 and prints the numbers G4 tunes against, plus per-power
## statistics (offered when the bot awakened, picked, used per game) and the wall time.

const Hex = preload("res://scripts/hex.gd")
const MapData = preload("res://scripts/map_data.gd")
const GameState = preload("res://scripts/game_state.gd")
const Rules = preload("res://scripts/rules.gd")
const Game = preload("res://scripts/game.gd")

const SEEDS := 100  # the full run (the gate)
const TURN_CAP := 50
const BOTS := ["idle", "random", "greedy"]
const REPLAY_SEEDS := 20  # seeds 0-19 are played twice (determinism); every seed plays once
const INERT := ["flood", "rockslide", "quake"]  # they only ruin farms and camps or hurt towns: no visible change means no change at all
const SPREAD_LOOKAHEAD := 3  # greedy looks ahead on Spread's best this many targets (by the one-step score)

var fails := 0
var _usec := 0  # end_turn + a fresh preview, summed (per bot, reset in _run_bot)
var _turns := 0
var _ms := []  # avg end_turn + preview per bot
var _random_ended_early := 0
var _powers := {}  # bot -> {power id -> {offered, picked, used}} over its first play of every seed
var _tally := false  # the game being played counts towards _powers
var spirit := "moss"  # --spirit=ID: every game is played with this spirit
var seeds := SEEDS  # --seeds=N: play seeds 0..N-1 only
static var _river_reach := -1  # Rules.RIVER_REACH (read by name, so this file parses before it exists)


func check(ok: bool, msg: String) -> void:
	if not ok:
		fails += 1
		printerr("FAIL: ", msg)


func _init() -> void:
	var t0 := Time.get_ticks_msec()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--spirit="):
			spirit = a.trim_prefix("--spirit=")
		if a.begins_with("--seeds="):
			seeds = clampi(a.trim_prefix("--seeds=").to_int(), 1, SEEDS)
	print("spirit: %s, seeds 0-%d%s" % [spirit, seeds - 1, "" if seeds == SEEDS else " (quick look; the gate is the full %d)" % SEEDS])
	var R: Script = Rules
	check(R.has_method("offer"), "Rules.offer(s) exists")
	var reasons := {}
	if not Rules.SPIRITS.has(spirit):
		check(false, "--spirit=%s is a Rules.SPIRITS key (%s)" % [spirit, Rules.SPIRITS.keys()])
		_finish(reasons)
		return
	var stats := {}
	for bot in BOTS:
		stats[bot] = _run_bot(bot, reasons)
	# D5: the balance gates hold for every spirit (design §5.8)
	check(stats.random.wins * 100 < 5 * seeds, "%s: random wins < 5%% (%d of %d)" % [spirit, stats.random.wins, seeds])
	check(stats.greedy.wins * 100 >= 20 * seeds and stats.greedy.wins * 100 <= 80 * seeds,
		"%s: greedy wins 20-80%% (%d of %d)" % [spirit, stats.greedy.wins, seeds])
	check(stats.greedy.wins > 0 and stats.greedy.win_turn >= 10, "%s: greedy median winning turn >= 10 (%s)" % [spirit, stats.greedy.win_turn])
	for i in BOTS.size():
		check(_ms[i] < 2.0, "%s: end_turn + preview < 2 ms (%.3f)" % [BOTS[i], _ms[i]])
	_check_actions_complete()
	_check_power_stats()
	print("wall time: %.1f s (budget 60 s; printed, not checked)" % ((Time.get_ticks_msec() - t0) / 1000.0))
	_finish(reasons)


## The summary line tests/bots.sh reads (every loss reason that occurred, over every bot), then the
## failure count; exits.
func _finish(reasons: Dictionary) -> void:
	var seen: Array = reasons.keys().filter(func(k): return reasons[k] > 0)
	seen.sort()
	print("BOTS spirit=%s fails=%d reasons=%s" % [spirit, fails, ",".join(seen)])
	print("bot tests: %d failure(s)" % fails)
	quit(1 if fails > 0 else 0)


## Plays every seed with one bot (seeds below REPLAY_SEEDS twice); returns its summary and adds its
## loss reasons.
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
	var first_picks := {}
	var tremor_wins := 0
	_powers[bot] = {}
	for id in Rules.POWERS:
		_powers[bot][id] = {"offered": 0, "picked": 0, "used": 0}
	for sd in seeds:
		_tally = true
		var a := _play(bot, sd)
		_tally = false
		if sd < REPLAY_SEEDS:
			var b := _play(bot, sd)
			check(a.digest == b.digest and a.reason == b.reason, "%s seed %d: same game twice" % [bot, sd])
		check(a.over and a.turn <= Rules.LAST_TURN, "%s seed %d: over by turn %d (turn %d, over %s)" % [bot, sd, Rules.LAST_TURN, a.turn, a.over])
		if not a.first_pick.is_empty():
			first_picks[a.first_pick] = first_picks.get(a.first_pick, 0) + 1
		lengths.append(a.turn)
		moved += a.moved
		landed += a.landed
		if a.result == GameState.Result.WIN:
			wins += 1
			tremor_wins += int(a.cast_tremor)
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
		% [bot, wins, seeds, lost, out.length, out.win_turn, by_turn, moved, landed, Rules.LAST_TURN, early_scars])
	if bot != "idle":
		print("draft %s first picks %s, wins casting Tremor %d/%d" % [bot, first_picks, tremor_wins, wins])
		var ids: Array = Rules.POWERS.keys()
		ids.sort()
		for id in ids:
			var p: Dictionary = _powers[bot][id]
			print("powers %-6s %-8s offered %3d, picked %3d, used %.2f per game" % [bot, id, p.offered, p.picked, p.used / float(seeds)])
	return out


## One game: {over, turn, result, reason, digest, moved, landed}.
func _play(bot: String, sd: int) -> Dictionary:
	var g: Game = Game.new()
	g.start(sd, spirit)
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
	var first_pick := ""
	var cast_tremor := false
	if _tally:
		for a in g.past + g.log:
			if first_pick.is_empty() and a.get("option") == "awaken":
				first_pick = a.pick
			if a.get("type") == "power":
				_powers[bot][a.id].used += 1
				cast_tremor = cast_tremor or a.id == "tremor"
	return {"over": g.state.phase == GameState.Phase.OVER, "turn": g.state.turn, "result": g.state.result,
		"first_pick": first_pick, "cast_tremor": cast_tremor,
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
				_note_awaken(bot, g.state, opts[k])
				check(g.act(opts[k]), "random: a listed action is legal")
		"greedy":
			if g.state.phase == GameState.Phase.GROWTH:
				var growth: Variant = _greedy_growth(g.state)
				if growth == null:
					return
				_note_awaken(bot, g.state, growth)
				check(g.act(growth), "greedy: the best growth is legal")
			if g.state.phase != GameState.Phase.POWERS:
				return
			for a in _greedy_powers(g.state.clone()):
				check(g.act(a), "greedy: the best action is legal")


## Counts an Awaken's offer and pick (first plays only); its pick must be on the offer.
func _note_awaken(bot: String, s: GameState, a: Dictionary) -> void:
	if a.get("option") != "awaken":
		return
	var o := _offer(s)
	check(a.get("pick") in o, "%s: Awaken picks a power on offer (%s, offer %s)" % [bot, a.get("pick"), o])
	if not _tally:
		return
	for id in o:
		_powers[bot][id].offered += 1
	if _powers[bot].has(a.get("pick")):
		_powers[bot][a.pick].picked += 1


## The state after End turn (as Game.preview): a copy with the settlers' turn resolved.
static func _preview(s: GameState) -> GameState:
	var c := s.clone()
	if c.phase != GameState.Phase.OVER:
		Rules.resolve_settlers(c)
	return c


## Greedy's growth: Gather, each Awaken pick and Spread's SPREAD_LOOKAHEAD best targets (by the
## one-step score), each followed by the rest of the turn with _greedy_powers on a copy, scored by
## the preview of its End turn; the first best wins. null if no growth is legal.
static func _greedy_growth(s: GameState) -> Variant:
	var opts := actions(s).filter(func(a): return a.type == "growth")
	var spreads := []
	var cands := []
	for i in opts.size():
		if opts[i].option == "spread":
			var c := s.clone()
			Rules.apply(c, opts[i])
			spreads.append([score(c), i])
		else:
			cands.append(opts[i])
	spreads.sort_custom(func(x, y): return x[0] > y[0] or (x[0] == y[0] and x[1] < y[1]))
	for sp in spreads.slice(0, SPREAD_LOOKAHEAD):
		cands.append(opts[sp[1]])
	var best: Variant = null
	var best_score := -INF
	for a in cands:
		var c := s.clone()
		Rules.apply(c, a)
		_greedy_powers(c)
		var sc := score(_preview(c))
		if sc > best_score:
			best = a
			best_score = sc
	return best


## Greedy's powers on s (changed in place) until ending the turn scores best; returns the actions
## played, in order. Ending the turn scores the preview; an action scores the state it leaves, or its
## preview when that equals the current score (no visible effect yet, e.g. Mist); an INERT power with
## no visible effect does nothing and is skipped.
static func _greedy_powers(s: GameState) -> Array:
	var played := []
	while s.phase == GameState.Phase.POWERS:
		var now := score(s)
		var takes := _takes(s)
		var best: Variant = null
		var best_score := score(_preview(s))
		for a in actions(s):
			if a.get("id") == "thicket" and not takes.has(a.target):
				continue  # brambles where no town can reach change nothing this settlers' turn
			var c := s.clone()
			Rules.apply(c, a)
			var sc := score(c)
			if sc + 0.5 * (s.energy - c.energy) == now:  # nothing visible but the energy spent
				if a.get("id") in INERT:
					continue  # e.g. a Flood with no farm around
				sc = score(_preview(c))
			if sc > best_score:
				best = a
				best_score = sc
		if best == null:
			break
		Rules.apply(s, best)
		played.append(best)
	return played


## The hexes a live town could clear or farm next (Rules.candidates): the only places greedy tries a
## Thicket (each try costs a settlers'-turn preview). ponytail: ignores landings a thicket could
## turn away; add the legal landing hexes if greedy should learn that.
static func _takes(s: GameState) -> Dictionary:
	var out := {}
	for t in s.towns:
		if t.alive:
			for kind in [Rules.FARM, Rules.CLEAR]:
				for c in Rules.candidates(s, t, kind):
					out[c] = true
	return out


## Rules.offer(s), reached by name so this file compiles before it exists ([] if missing).
static func _offer(s: GameState) -> Array:
	var R: Script = Rules
	return R.call("offer", s) if R.has_method("offer") else []


## Every legal action, in a fixed order: Gather, Awaken per offered pick (sorted), Spread, powers.
## Each is tried only on hexes within its own reach of a root (Tide: plus river hexes within River reach),
## so a long-reach power doesn't widen every other power's search.
static func actions(s: GameState) -> Array:
	var river := s.spirit == "tide"
	if river and _river_reach < 0:
		_river_reach = (Rules as Script).get_script_constant_map().get("RIVER_REACH", 4)
	var near := {}  # cache: reach * 2 + river -> sorted hexes
	var out := [{"type": "growth", "option": "gather"}]
	var picks := _offer(s)
	picks.sort()
	for id in picks:
		out.append({"type": "growth", "option": "awaken", "pick": id})
	for c in _near(s, Rules.SPREAD_REACH, false, near):
		out.append({"type": "growth", "option": "spread", "target": c})
	var ids: Array = s.powers.duplicate()
	ids.sort()
	for id in ids:
		for c in _near(s, Rules.POWERS.get(id, {}).get("reach", Rules.RANGE), river, near):
			out.append({"type": "power", "id": id, "target": c})
	return out.filter(func(a): return Rules.legal(s, a) == "")


## Sorted hexes within `reach` of a root, plus (river) hexes a river touches within River reach.
static func _near(s: GameState, reach: int, river: bool, cache: Dictionary) -> Array:
	var key := reach * 2 + int(river)
	if cache.has(key):
		return cache[key]
	var n := maxi(reach, _river_reach) if river else reach
	var set := {}
	for r in s.roots:
		for c in _disc(r, n):
			if Hex.distance(r, c) <= reach or s.map.rivers.touches(c):
				set[c] = true
	var out: Array = set.keys()
	out.sort()
	cache[key] = out
	return out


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
		g.start(sd, spirit)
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
	var out := [{"type": "growth", "option": "gather"}]
	var every: Array = Rules.POWERS.keys()
	every.sort()
	for id in every:
		out.append({"type": "growth", "option": "awaken", "pick": id})
	for c in hexes:
		out.append({"type": "growth", "option": "spread", "target": c})
	var ids: Array = s.powers.duplicate()
	ids.sort()
	for id in ids:
		for c in hexes:
			out.append({"type": "power", "id": id, "target": c})
	return out.filter(func(a): return Rules.legal(s, a) == "")


## The per-power statistics: a line per power for random and greedy; nothing picked that wasn't
## offered; random (choosing among every listed pick) keeps each power it was offered at least once.
func _check_power_stats() -> void:
	for bot in ["random", "greedy"]:
		var st: Dictionary = _powers.get(bot, {})
		check(st.size() == Rules.POWERS.size(), "%s: a stats line per power (got %s)" % [bot, st.keys()])
		var picked := 0
		for id in st:
			check(st[id].picked <= st[id].offered, "%s: %s picked at most as often as offered (%s)" % [bot, id, st[id]])
			picked += st[id].picked
		check(bot != "random" or picked > 0, "random awakens at least once over the seeds")
		if bot == "random":
			for id in st:
				check(st[id].offered == 0 or st[id].picked > 0, "random: %s, offered %d times, is picked at least once" % [id, st[id].offered])
