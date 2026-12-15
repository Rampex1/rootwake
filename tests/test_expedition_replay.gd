extends SceneTree
## Uninterrupted vs resumed expedition replay comparison, plus optional --sample runs.
## Run:
##   godot --headless --log-file /tmp/rootwake-gemini-replay.log --script tests/test_expedition_replay.gd
##   godot --headless --log-file /tmp/rootwake-gemini-sample.log --script tests/test_expedition_replay.gd -- --sample

const Game = preload("res://scripts/game.gd")
const X = preload("res://scripts/expedition.gd")
const Bots = preload("res://tests/test_bots.gd")
const R = Game.Rules
const A = R.A
const S = Game.GameState

const EVOLUTION_PREF := {
	"tremor": ["Deep Fracture", "Seismic Wave"],
	"rockslide": ["Landslide", "Avalanche"],
	"overgrow": ["Wild Bloom", "Rebirth"],
	"flood": ["Tsunami", "Deluge"],
	"mist": ["Moonveil", "Rolling Fog"],
	"thicket": ["Creeping Vines", "Ironwood"],
	"undertow": ["Riptide", "Backwash"],
}

const EVENT_PREF := {
	"The Dying Grove": "preserve",
	"The Lost Spring": "shelter",
	"Stone Circle": "scatter",
}

const RELIC_SCORE := {
	"Fractured Heart": 10, "Stormcaller": 9, "Earth's Wrath": 9, "Fault Line": 8,
	"World Tree": 8, "Sunstone": 7, "Night Bloom": 7, "Echo Shell": 7,
	"Lantern": 6, "Amber": 6, "Wild Honey": 6, "Rainstone": 5,
	"High Tide": 5, "Endless Current": 5, "Deep Current": 4, "Soft Rain": 4,
	"Sea Glass": 4, "Wind Seed": 4, "Living Bark": 4, "Long Winter": 3,
	"Sleeping Seed": 3, "Fungal Network": 3, "Eternal Mist": 3,
}

const FACTION_PENALTY := {
	"Iron Guild": 4, "Crown": 4, "Timber Company": 2, "Mariners": 2,
	"Pilgrims": 2, "Prospectors": 1, "Homesteaders": 0,
}

const BIOME_SCORE := {
	"Sacred Island": 4, "Ancient Highlands": 3, "Tropical Jungle": 2,
	"Temperate Forest": 1, "Mangrove Coast": 1, "Volcanic Island": 0,
	"Frozen Archipelago": 0, "Desert": -2, "Corrupted Island": -3,
}

var failures := 0
var _save_seq := 0
var _sample := false


func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--sample":
			_sample = true
	call_deferred("run")


func config(length: String) -> Dictionary:
	return {
		"level": 0,
		"balance": 2,
		"forecast": true,
		"faction": "Homesteaders",
		"relics": ["Eclipse", "Morning Dew"],
		"voyage": X.first(length, 4, "Homesteaders"),
	}


func run() -> void:
	_run_default_suite()
	if _sample:
		_run_samples()
	print("expedition replay tests: %d failure(s)" % failures)
	quit(int(failures > 0))


func _run_default_suite() -> void:
	var fixture_text := FileAccess.get_file_as_string("res://tests/fixtures/short_route.json")
	var fixture := Game.decode(fixture_text)
	if fixture.is_empty():
		_fail(4, 1, 0, "load_fixture", "failed to decode res://tests/fixtures/short_route.json", "")
		return

	# 1. Exercise both route branches starting from the stage-1 fixture win.
	for branch in ["grove", "ridge"]:
		var u := Game.new()
		var r := Game.new()
		u.start(fixture.seed, fixture.spirit, fixture.setup)
		r.start(fixture.seed, fixture.spirit, fixture.setup)
		r = _checkpoint(u, r, 0, "fixture_start_" + branch)
		var idx := 0
		for act_dict in fixture.record:
			idx += 1
			var ok_u := u.end_turn() if act_dict.get("type") == "end" else u.act(act_dict)
			var ok_r := r.end_turn() if act_dict.get("type") == "end" else r.act(act_dict)
			if not ok_u or not ok_r:
				_fail(u.state.seed, X.stage(u.state), idx, "fixture_play_" + branch,
					"action refused (u=%s r=%s): %s" % [ok_u, ok_r, act_dict], Game.encode(r.to_save()))
				break
			if idx in [3, 8, 10]:
				r = _checkpoint(u, r, idx, "mid_island_" + branch)
		if u.state.digest() != fixture.digest:
			_fail(u.state.seed, X.stage(u.state), idx, "fixture_digest_" + branch,
				"stage 1 digest %d != fixture %d" % [u.state.digest(), fixture.digest], Game.encode(r.to_save()))
		r = _checkpoint(u, r, idx, "victory_before_route_" + branch)
		if not X.pending(u.state) or u.state.result != S.Result.WIN:
			_fail(u.state.seed, X.stage(u.state), idx, "victory_pending_" + branch,
				"expected pending win after fixture", Game.encode(r.to_save()))
			continue

		var res := _play_expedition_from_pending(u, r, idx, branch, "fixture_" + branch)
		if res.mismatches > 0:
			print("branch %s finished: stages=%d/%d turns=%d outcome=%s mismatches=%d" % [
				branch, res.stages, X.LENGTHS[fixture.setup.voyage.length], res.turns, res.outcome, res.mismatches])
		else:
			print("OK branch %s: stages=%d/%d turns=%d outcome=%s" % [
				branch, res.stages, X.LENGTHS[fixture.setup.voyage.length], res.turns, res.outcome])

	# 2. Defeat case: play real legal moves until loss and verify it cannot advance.
	_run_defeat_check()

	# A script error can abort the Stone Circle check without incrementing failures.
	var before_listen := failures
	if not _run_listen_evolution_repro() and failures == before_listen:
		_fail(5, 3, 0, "listen_repro", "Stone Circle replay did not complete", "")


func _run_defeat_check() -> void:
	var u := Game.new()
	var r := Game.new()
	var cfg := config("Short")
	u.start(4, "cairn", cfg)
	r.start(4, "cairn", cfg)
	var idx := 0
	while u.state.phase != S.Phase.OVER and u.state.turn <= R.LAST_TURN:
		idx += 1
		var ok_u := u.act({"type": "growth", "option": "gather"})
		var ok_r := r.act({"type": "growth", "option": "gather"})
		if not ok_u or not ok_r:
			_fail(u.state.seed, X.stage(u.state), idx, "defeat_gather", "gather refused", Game.encode(r.to_save()))
			break
		if u.state.turn == 3:
			r = _checkpoint(u, r, idx, "defeat_mid_island")
		idx += 1
		var eu := u.end_turn()
		var er := r.end_turn()
		if not eu or not er:
			_fail(u.state.seed, X.stage(u.state), idx, "defeat_end_turn", "end_turn refused", Game.encode(r.to_save()))
			break
	r = _checkpoint(u, r, idx, "defeat_over")
	if r.state.result != S.Result.LOSE or r.state.phase != S.Phase.OVER:
		_fail(r.state.seed, X.stage(r.state), idx, "defeat_result",
			"expected LOSE/OVER, got result=%d phase=%d" % [r.state.result, r.state.phase], Game.encode(r.to_save()))
	if X.pending(r.state) or not X.choices(r.state).is_empty():
		_fail(r.state.seed, X.stage(r.state), idx, "defeat_choices",
			"defeated game should not have pending route choices", Game.encode(r.to_save()))
	if not X.advance(r.state, "grove").is_empty() or not X.advance(r.state, "ridge").is_empty():
		_fail(r.state.seed, X.stage(r.state), idx, "defeat_advance",
			"defeated game must not advance", Game.encode(r.to_save()))
	if r.act({"type": "growth", "option": "gather"}) or r.end_turn():
		_fail(r.state.seed, X.stage(r.state), idx, "defeat_post_action",
			"defeated game must refuse post-game actions", Game.encode(r.to_save()))
	print("OK defeat check: turns=%d reason='%s'" % [r.state.turn, r.state.reason])


func _run_listen_evolution_repro() -> bool:
	# Find a deterministic seed whose Stage 1 offers Stone Circle (seed 5, branch ridge).
	var seed_val := 5
	var cfg := {
		"level": 0,
		"balance": 2,
		"forecast": true,
		"faction": "Homesteaders",
		"relics": ["Eclipse", "Morning Dew"],
		"voyage": X.first("Standard", seed_val, "Homesteaders"),
	}
	var g1 := Game.new()
	g1.start(seed_val, "cairn", cfg)
	# Awaken 3 extra powers and evolve 2 powers on Stage 1 (turns 4 and 8).
	for t in range(1, 9):
		# Only draft powers we can evolve on the next island.
		var o := R.offer(g1.state).filter(func(id): return A.PATHS.has(id))
		if g1.state.powers.size() < 5 and not o.is_empty():
			g1.act({"type": "growth", "option": "awaken", "pick": o[0]})
		else:
			g1.act({"type": "growth", "option": "gather"})
		if t == 4:
			g1.act({"type": "evolve", "id": "tremor", "pick": "Deep Fracture"})
		elif t == 8:
			g1.act({"type": "evolve", "id": "rockslide", "pick": "Landslide"})
		if t < 8:
			g1.end_turn()
	g1.state.result = S.Result.WIN
	g1.state.phase = S.Phase.OVER
	var adv1 := X.advance(g1.state, "ridge", "listen")
	if adv1.is_empty():
		_fail(seed_val, 1, 0, "listen_repro_stage1_advance", "expected Stone Circle on seed 5 ridge", "")
		return false

	var g2 := Game.new()
	g2.start(adv1.seed, "cairn", adv1.setup)
	# Stage 2 has 1 evolution from "listen" on turn 1 + turn 4 + turn 8 = 5 total evolutions.
	for t in range(1, 9):
		if t in [1, 4, 8]:
			if A.eligible(g2.state).is_empty() or not g2.act(_choose_evolution(g2.state)):
				_fail(seed_val, 2, t, "listen_evolution", "expected an eligible evolution", Game.encode(g2.to_save()))
				return false
		g2.act({"type": "growth", "option": "gather"})
		if t < 8:
			g2.end_turn()
	g2.state.result = S.Result.WIN
	g2.state.phase = S.Phase.OVER
	var opts2 := X.choices(g2.state)
	var dec2: String = X.EVENTS[opts2[0].event].keys()[0]
	var adv2 := X.advance(g2.state, opts2[0].branch, dec2)
	if adv2.is_empty() or adv2.setup.voyage.paths.size() != 5:
		_fail(seed_val, 2, 8, "listen_paths", "expected exactly five inherited evolutions", Game.encode(g2.to_save()))
		return false
	var g3 := Game.new()
	g3.start(adv2.seed, "cairn", adv2.setup)
	var save_text := Game.encode(g3.to_save())
	var reloaded3 := Game.from_save(Game.decode(save_text))
	if reloaded3 == null or reloaded3.state.digest() != g3.state.digest():
		_fail(adv2.seed, 3, 0, "listen_5_evolutions_stage3_arrival",
			"Expedition.valid rejected %d evolutions for %d completed routes" % [
				adv2.setup.voyage.paths.size(), adv2.setup.voyage.route.size()],
			save_text)
		return false
	# Check the voyage directly too, since changing the build also invalidates the save digest.
	var bad_save := Game.decode(save_text)
	var voyage: Dictionary = bad_save.setup.voyage
	for p in A.PATHS:
		if p not in voyage.powers:
			voyage.powers.append(p)
			voyage.paths[p] = A.PATHS[p].keys()[0]
			break
	if voyage.paths.size() != 6 or X.valid(voyage, R.POWERS) or Game.from_save(bad_save) != null:
		_fail(adv2.seed, 3, 0, "listen_6_evolutions_rejected",
			"Expedition.valid should reject 6 evolutions across 2 completed routes", Game.encode(bad_save))
		return false
	print("OK listen 5-evolution check: Stage 3 arrival valid (and 6 evolutions rejected)")
	return true


func _run_samples() -> void:
	print("=== Sample runs (Cairn, balance 2, level 0, Homesteaders, weather on, Eclipse + Morning Dew) ===")
	print("Policy: greedy 1-ply lookahead (Bots.score), evolutions=%s, events=%s, route=relic/biome/faction heuristic (tie=grove)" % [
		EVOLUTION_PREF, EVENT_PREF])
	var lengths := ["Short", "Standard", "Grand"]
	var seeds := [4, 0, 3, 7]
	for sd in seeds:
		for length in lengths:
			var before_fails := failures
			var u := Game.new()
			var r := Game.new()
			var cfg := {
				"level": 0,
				"balance": 2,
				"forecast": true,
				"faction": "Homesteaders",
				"relics": ["Eclipse", "Morning Dew"],
				"voyage": X.first(length, sd, "Homesteaders"),
			}
			u.start(sd, "cairn", cfg)
			r.start(sd, "cairn", cfg)
			var res := _play_full_expedition(u, r, "sample_%s_seed%d" % [length, sd])
			var new_fails := failures - before_fails
			print("SAMPLE seed=%d length=%-8s stages=%d/%d per_island=%s total_turns=%2d outcome=%-4s reason='%s' replay_mismatches=%d" % [
				sd, length, res.stages, X.LENGTHS[length], res.island_turns, res.turns, res.outcome, res.reason, new_fails])


func _play_full_expedition(u: Game, r: Game, tag: String) -> Dictionary:
	var mismatches_before := failures
	var island_turns := []
	var idx := 0
	while true:
		var stage_res := _play_island(u, r, idx, tag)
		idx = stage_res.idx
		r = stage_res.r
		island_turns.append(u.state.turn)
		if u.state.result == S.Result.LOSE or not X.pending(u.state):
			return {
				"stages": X.stage(u.state),
				"turns": X.total_turns(u.state),
				"island_turns": island_turns,
				"outcome": "WIN" if u.state.result == S.Result.WIN else ("LOSE" if u.state.result == S.Result.LOSE else "CAP"),
				"reason": u.state.reason,
				"mismatches": failures - mismatches_before,
			}
		var branch := _choose_route(u.state)
		var trans := _transition_stage(u, r, idx, branch, tag)
		idx = trans.idx
		r = trans.r
		if not trans.ok:
			return {
				"stages": X.stage(u.state),
				"turns": X.total_turns(u.state),
				"island_turns": island_turns,
				"outcome": "ERR",
				"reason": "transition failed",
				"mismatches": failures - mismatches_before,
			}
	return {}


func _play_expedition_from_pending(u: Game, r: Game, start_idx: int, first_branch: String, tag: String) -> Dictionary:
	var mismatches_before := failures
	var idx := start_idx
	var trans := _transition_stage(u, r, idx, first_branch, tag)
	idx = trans.idx
	r = trans.r
	if not trans.ok:
		return {
			"stages": X.stage(u.state),
			"turns": X.total_turns(u.state),
			"outcome": "ERR",
			"mismatches": failures - mismatches_before,
		}
	while true:
		var stage_res := _play_island(u, r, idx, tag)
		idx = stage_res.idx
		r = stage_res.r
		if u.state.result == S.Result.LOSE or not X.pending(u.state):
			return {
				"stages": X.stage(u.state),
				"turns": X.total_turns(u.state),
				"outcome": "WIN" if u.state.result == S.Result.WIN else ("LOSE" if u.state.result == S.Result.LOSE else "CAP"),
				"mismatches": failures - mismatches_before,
			}
		var branch := _choose_route(u.state)
		trans = _transition_stage(u, r, idx, branch, tag)
		idx = trans.idx
		r = trans.r
		if not trans.ok:
			return {
				"stages": X.stage(u.state),
				"turns": X.total_turns(u.state),
				"outcome": "ERR",
				"mismatches": failures - mismatches_before,
			}
	return {}


func _transition_stage(u: Game, r: Game, idx: int, branch: String, tag: String) -> Dictionary:
	var options := X.choices(u.state)
	var chosen_opt := {}
	for opt in options:
		if opt.branch == branch:
			chosen_opt = opt
			break
	if chosen_opt.is_empty():
		_fail(u.state.seed, X.stage(u.state), idx, tag + "_no_branch",
			"branch %s not in choices %s" % [branch, options], Game.encode(r.to_save()))
		return {"ok": false, "idx": idx, "r": r}

	# Checkpoint: selected route with event pending.
	u.event_branch = branch
	r.event_branch = branch
	r = _checkpoint(u, r, idx, "%s_stage%d_event_pending_%s" % [tag, X.stage(u.state), branch])

	# Verify all event decisions produce identical advance payloads on both games.
	var event_decisions: Array = X.EVENTS[chosen_opt.event].keys()
	for dec in event_decisions:
		var adv_u := X.advance(u.state, u.event_branch, dec)
		var adv_r := X.advance(r.state, r.event_branch, dec)
		if adv_u != adv_r:
			_fail(u.state.seed, X.stage(u.state), idx, "%s_advance_mismatch_%s" % [tag, dec],
				"X.advance differs for decision %s" % dec, Game.encode(r.to_save()))

	var decision := _choose_event(chosen_opt.event)
	var prev_relics: Array = u.state.setup.relics.duplicate()
	var prev_powers := u.state.powers.duplicate()
	var prev_evolved: Dictionary = u.state.stats.get("evolved", {}).duplicate(true)
	var prev_stage := X.stage(u.state)
	var prev_total_turns := X.total_turns(u.state)
	var prev_spirit := u.state.spirit

	var route_u := X.advance(u.state, branch, decision)
	var route_r := X.advance(r.state, branch, decision)
	if route_u.is_empty() or route_r.is_empty():
		_fail(u.state.seed, prev_stage, idx, tag + "_advance_empty",
			"X.advance returned empty for %s/%s" % [branch, decision], Game.encode(r.to_save()))
		return {"ok": false, "idx": idx, "r": r}

	u.start(route_u.seed, prev_spirit, route_u.setup)
	r.start(route_r.seed, prev_spirit, route_r.setup)
	r = _checkpoint(u, r, 0, "%s_stage%d_arrival_%s" % [tag, X.stage(u.state), branch])

	# Verify reward applies exactly once on arrival.
	_verify_arrival_rewards(r.state, chosen_opt, decision, prev_relics, prev_powers, prev_evolved, prev_stage, prev_total_turns, tag, Game.encode(r.to_save()))
	return {"ok": true, "idx": 0, "r": r}


func _verify_arrival_rewards(s: S, opt: Dictionary, decision: String, prev_relics: Array,
		prev_powers: Array, prev_evolved: Dictionary, prev_stage: int, prev_total_turns: int, tag: String, save_text: String) -> void:
	if X.stage(s) != prev_stage + 1:
		_fail(s.seed, X.stage(s), 0, tag + "_arrival_stage",
			"stage=%d expected=%d" % [X.stage(s), prev_stage + 1], save_text)
	if s.setup.relics.size() != prev_relics.size() + 1:
		_fail(s.seed, X.stage(s), 0, tag + "_arrival_relic_count",
			"relics=%s expected size %d" % [s.setup.relics, prev_relics.size() + 1], save_text)
	elif s.setup.relics.back() != opt.prize or s.setup.relics.count(opt.prize) != 1:
		_fail(s.seed, X.stage(s), 0, tag + "_arrival_relic_prize",
			"expected unique prize %s at back of %s" % [opt.prize, s.setup.relics], save_text)
	if s.powers != prev_powers:
		_fail(s.seed, X.stage(s), 0, tag + "_arrival_powers",
			"powers=%s expected=%s" % [s.powers, prev_powers], save_text)
	if s.stats.get("evolved", {}) != prev_evolved:
		_fail(s.seed, X.stage(s), 0, tag + "_arrival_evolved",
			"evolved=%s expected=%s" % [s.stats.get("evolved", {}), prev_evolved], save_text)
	if X.total_turns(s) != prev_total_turns + 1:
		_fail(s.seed, X.stage(s), 0, tag + "_arrival_turns",
			"total_turns=%d expected=%d" % [X.total_turns(s), prev_total_turns + 1], save_text)
	if X.blessing(s) != decision:
		_fail(s.seed, X.stage(s), 0, tag + "_arrival_blessing",
			"blessing=%s expected=%s" % [X.blessing(s), decision], save_text)

	var base_energy := R.START_ENERGY + 2 * int(A.has(s, "Amber")) - int(A.level(s) >= 4)
	var base_scars := 3 * int(X.biome(s) == "Corrupted Island")
	var expected_energy := base_energy + 4 * int(decision == "consume") + 2 * int(decision == "shelter")
	if s.energy != expected_energy:
		_fail(s.seed, X.stage(s), 0, tag + "_arrival_energy",
			"energy=%d expected=%d (decision=%s)" % [s.energy, expected_energy, decision], save_text)
	var expected_roots := 2 + int(decision == "preserve")
	if s.roots.size() != expected_roots:
		_fail(s.seed, X.stage(s), 0, tag + "_arrival_roots",
			"roots=%d expected=%d (decision=%s)" % [s.roots.size(), expected_roots, decision], save_text)
	var scars := R.scar_land(s).x
	if decision == "consume" and scars < base_scars + 2:
		_fail(s.seed, X.stage(s), 0, tag + "_arrival_consume_scars",
			"scars=%d expected>=%d" % [scars, base_scars + 2], save_text)
	elif decision != "consume" and scars != base_scars:
		_fail(s.seed, X.stage(s), 0, tag + "_arrival_base_scars",
			"scars=%d expected=%d" % [scars, base_scars], save_text)
	if decision == "listen" and A.remaining(s) != 1:
		_fail(s.seed, X.stage(s), 0, tag + "_arrival_listen",
			"remaining evolutions=%d expected=1" % A.remaining(s), save_text)


func _play_island(u: Game, r: Game, idx: int, tag: String) -> Dictionary:
	var first_action_done := false
	var mid_checked := false
	while u.state.phase != S.Phase.OVER and u.state.turn <= R.LAST_TURN:
		# Apply any available evolutions first using deterministic preference.
		var evolved_this_turn := false
		while not A.eligible(u.state).is_empty() and u.state.phase != S.Phase.OVER:
			var evo := _choose_evolution(u.state)
			idx += 1
			if not u.act(evo) or not r.act(evo):
				_fail(u.state.seed, X.stage(u.state), idx, tag + "_evolve",
					"evolve refused: %s" % evo, Game.encode(r.to_save()))
				return {"idx": idx, "r": r}
			evolved_this_turn = true
			if not first_action_done:
				first_action_done = true
				r = _checkpoint(u, r, idx, "%s_stage%d_next_playable_action" % [tag, X.stage(u.state)])
		if evolved_this_turn:
			r = _checkpoint(u, r, idx, "%s_stage%d_after_evolve_t%d" % [tag, X.stage(u.state), u.state.turn])

		# Growth phase (loop handles Sleeping Seed).
		var growth_guard := 0
		while u.state.phase == S.Phase.GROWTH and growth_guard < 10:
			growth_guard += 1
			var growth: Variant = _greedy_growth(u.state)
			if growth == null:
				break
			idx += 1
			if not u.act(growth) or not r.act(growth):
				_fail(u.state.seed, X.stage(u.state), idx, tag + "_growth",
					"growth refused: %s" % growth, Game.encode(r.to_save()))
				return {"idx": idx, "r": r}
			if not first_action_done:
				first_action_done = true
				r = _checkpoint(u, r, idx, "%s_stage%d_next_playable_action" % [tag, X.stage(u.state)])

		# Re-check evolutions in case Awaken added an un-evolved power while a choice remained.
		while not A.eligible(u.state).is_empty() and u.state.phase != S.Phase.OVER:
			var evo := _choose_evolution(u.state)
			idx += 1
			if not u.act(evo) or not r.act(evo):
				_fail(u.state.seed, X.stage(u.state), idx, tag + "_evolve_post_growth",
					"evolve refused: %s" % evo, Game.encode(r.to_save()))
				return {"idx": idx, "r": r}

		# Powers phase.
		if u.state.phase == S.Phase.POWERS:
			var powers := _greedy_powers(u.state.clone())
			for a in powers:
				idx += 1
				if not u.act(a) or not r.act(a):
					_fail(u.state.seed, X.stage(u.state), idx, tag + "_power",
						"power refused: %s" % a, Game.encode(r.to_save()))
					return {"idx": idx, "r": r}
				if not mid_checked and u.state.turn >= 2 and u.state.phase != S.Phase.OVER:
					mid_checked = true
					r = _checkpoint(u, r, idx, "%s_stage%d_mid_island_power" % [tag, X.stage(u.state)])
				if u.state.phase == S.Phase.OVER:
					break

		if u.state.phase == S.Phase.OVER:
			break

		idx += 1
		if not u.end_turn() or not r.end_turn():
			_fail(u.state.seed, X.stage(u.state), idx, tag + "_end_turn",
				"end_turn refused", Game.encode(r.to_save()))
			return {"idx": idx, "r": r}
		# Checkpoint at turn boundaries to verify replay fidelity across settler turns.
		if u.state.turn in [2, 5, 9] or u.state.phase == S.Phase.OVER:
			r = _checkpoint(u, r, idx, "%s_stage%d_t%d" % [tag, X.stage(u.state), u.state.turn])

	r = _checkpoint(u, r, idx, "%s_stage%d_end" % [tag, X.stage(u.state)])
	return {"idx": idx, "r": r}


func _legal_actions(s: S) -> Array:
	var out := []
	if s.phase == S.Phase.GROWTH:
		out.append({"type": "growth", "option": "gather"})
		var picks := R.offer(s)
		picks.sort()
		for id in picks:
			out.append({"type": "growth", "option": "awaken", "pick": id})
		for c in R.targets(s, {"type": "growth", "option": "spread"}):
			out.append({"type": "growth", "option": "spread", "target": c})
		return out.filter(func(a): return R.legal(s, a) == "")
	if s.phase == S.Phase.POWERS:
		var ids: Array = s.powers.duplicate()
		ids.sort()
		for id in ids:
			if R.cost(s, id) > s.energy:
				continue
			for c in R.targets(s, {"type": "power", "id": id}):
				out.append({"type": "power", "id": id, "target": c})
	return out


func _greedy_growth(s: S) -> Variant:
	var opts := _legal_actions(s)
	var spreads := []
	var cands := []
	for i in opts.size():
		if opts[i].option == "spread":
			var c := s.clone()
			R.apply(c, opts[i])
			spreads.append([Bots.score(c), i])
		else:
			cands.append(opts[i])
	spreads.sort_custom(func(x, y): return x[0] > y[0] or (x[0] == y[0] and x[1] < y[1]))
	for sp in spreads.slice(0, Bots.SPREAD_LOOKAHEAD):
		cands.append(opts[sp[1]])
	var best: Variant = null
	var best_score := -INF
	for a in cands:
		var c := s.clone()
		R.apply(c, a)
		if c.phase == S.Phase.POWERS:
			_greedy_powers(c)
		var sc := Bots.score(Bots._preview(c))
		if sc > best_score:
			best = a
			best_score = sc
	return best


func _greedy_powers(s: S) -> Array:
	var played := []
	while s.phase == S.Phase.POWERS:
		var now := Bots.score(s)
		var takes := Bots._takes(s)
		var best: Variant = null
		var best_score := Bots.score(Bots._preview(s))
		for a in _legal_actions(s):
			if a.get("id") == "thicket" and not takes.has(a.target):
				continue
			var c := s.clone()
			R.apply(c, a)
			var sc := Bots.score(c)
			if sc + 0.5 * (s.energy - c.energy) == now:
				if a.get("id") in Bots.INERT:
					continue
				sc = Bots.score(Bots._preview(c))
			if sc > best_score:
				best = a
				best_score = sc
		if best == null:
			break
		R.apply(s, best)
		played.append(best)
	return played


func _choose_evolution(s: S) -> Dictionary:
	var eligible := A.eligible(s)
	var power: String = eligible[0]
	var prefs: Array = EVOLUTION_PREF.get(power, [])
	for name in prefs:
		if A.PATHS[power].has(name):
			return {"type": "evolve", "id": power, "pick": name}
	return {"type": "evolve", "id": power, "pick": A.PATHS[power].keys()[0]}


func _choose_event(event_name: String) -> String:
	var event_opts: Dictionary = X.EVENTS[event_name]
	var pref: String = EVENT_PREF.get(event_name, "")
	if pref != "" and event_opts.has(pref):
		return pref
	return event_opts.keys()[0]


func _choose_route(s: S) -> String:
	var options := X.choices(s)
	var best_branch: String = options[0].branch
	var best_score := -999999
	for opt in options:
		var sc: int = RELIC_SCORE.get(opt.prize, 1) + BIOME_SCORE.get(opt.biome, 0) - FACTION_PENALTY.get(opt.side, 0)
		if sc > best_score:
			best_score = sc
			best_branch = opt.branch
	return best_branch


func _checkpoint(u: Game, r: Game, action_idx: int, checkpoint_name: String) -> Game:
	var save_text := Game.encode(r.to_save())
	var decoded := Game.decode(save_text)
	var reloaded := Game.from_save(decoded)
	if reloaded == null:
		_fail(u.state.seed, X.stage(u.state), action_idx, checkpoint_name,
			"Game.from_save returned null", save_text)
		return r
	var diff := _first_difference(u, reloaded)
	if diff != "":
		_fail(u.state.seed, X.stage(u.state), action_idx, checkpoint_name, diff, save_text)
	return reloaded


func _first_difference(u: Game, r: Game) -> String:
	if u.event_branch != r.event_branch:
		return "event_branch u='%s' r='%s'" % [u.event_branch, r.event_branch]
	if X.choices(u.state) != X.choices(r.state):
		return "choices u=%s r=%s" % [X.choices(u.state), X.choices(r.state)]
	if _event_choices(u) != _event_choices(r):
		return "event_choices u=%s r=%s" % [_event_choices(u), _event_choices(r)]
	if u.state.powers != r.state.powers:
		return "powers u=%s r=%s" % [u.state.powers, r.state.powers]
	if u.state.stats.get("evolved", {}) != r.state.stats.get("evolved", {}):
		return "evolutions u=%s r=%s" % [u.state.stats.get("evolved", {}), r.state.stats.get("evolved", {})]
	if u.state.setup.get("relics", []) != r.state.setup.get("relics", []):
		return "relics u=%s r=%s" % [u.state.setup.get("relics", []), r.state.setup.get("relics", [])]
	if X.total_turns(u.state) != X.total_turns(r.state):
		return "total_turns u=%d r=%d" % [X.total_turns(u.state), X.total_turns(r.state)]
	if u.state.result != r.state.result:
		return "result u=%d r=%d" % [u.state.result, r.state.result]
	if u.state.reason != r.state.reason:
		return "reason u='%s' r='%s'" % [u.state.reason, r.state.reason]
	if u.state.digest() != r.state.digest():
		for f in S.FIELDS:
			if u.state.get(f) != r.state.get(f):
				return "state.%s differs (digest u=%d r=%d)" % [f, u.state.digest(), r.state.digest()]
		if u.state.setup != r.state.setup:
			return "state.setup differs (u=%s r=%s)" % [u.state.setup, r.state.setup]
		if u.state.stats != r.state.stats:
			return "state.stats differs (u=%s r=%s)" % [u.state.stats, r.state.stats]
		return "state.digest u=%d r=%d (map surface/improvements differ)" % [u.state.digest(), r.state.digest()]
	return ""


func _event_choices(g: Game) -> Array:
	if g.event_branch == "":
		return []
	for opt in X.choices(g.state):
		if opt.branch == g.event_branch:
			return X.EVENTS[opt.event].keys()
	return []


func _fail(seed_val: int, stage_val: int, action_idx: int, checkpoint_name: String, diff: String, save_text: String) -> void:
	failures += 1
	var saved_note := ""
	if save_text != "":
		var path := _preserve_save(save_text)
		if path != "":
			saved_note = " saved=" + path
	printerr("FAIL seed=%d stage=%d action=%d checkpoint=%s diff=%s%s" % [
		seed_val, stage_val, action_idx, checkpoint_name, diff, saved_note])


func _preserve_save(save_text: String) -> String:
	_save_seq += 1
	var path := "/tmp/rootwake-failing-save-%d-%d.json" % [Time.get_ticks_msec(), _save_seq]
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return ""
	f.store_string(save_text)
	f.close()
	return path
