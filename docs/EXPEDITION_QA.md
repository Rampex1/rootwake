# Expedition QA & Replay Verification

- **Tested revision:** `feature/draft-d2b` @ `8c343b3` (with existing working-tree menu/doc changes, fix in `scripts/expedition.gd`, and new `tests/test_expedition_replay.gd` + `tests/test_expedition_replay.gd.uid`)
- **Godot:** `4.7.2.stable.official.ed1daf0bf` (headless)
- **Driver:** `tests/test_expedition_replay.gd`

## Commands & Verification Status

| Command | Exit | Notes |
|---|---|---|
| `godot --headless --log-file /tmp/rootwake-gemini-base.log --script tests/test_expedition.gd` | `0` | `expedition tests: 0 failure(s)`, no GDScript errors in log |
| `godot --headless --log-file /tmp/rootwake-gemini-awakening.log --script tests/test_awakening.gd` | `0` | `awakening tests: 0 failure(s)`, no GDScript errors in log |
| `godot --headless --log-file /tmp/rootwake-gemini-rules.log --script tests/test_rules.gd` | `0` | `rules tests: 0 failure(s)`, no GDScript errors in log |
| `godot --headless --log-file /tmp/rootwake-gemini-replay.log --script tests/test_expedition_replay.gd` | `0` | `expedition replay tests: 0 failure(s)` across `grove`, `ridge`, defeat, and `Stone Circle` (`listen`) checks; no GDScript errors in log |
| `godot --headless --log-file /tmp/rootwake-gemini-sample.log --script tests/test_expedition_replay.gd -- --sample` | `0` | `expedition replay tests: 0 failure(s)`; all 12 sample runs had `0` replay mismatches; no GDScript errors in log |
| `git diff --check` | `0` | Clean |

Note: macOS sandboxed runs print `ERROR: Condition "ret != noErr" is true. Returning: "" at: get_system_ca_certificates (platform/macos/os_macos.mm:1035)` at engine startup; no GDScript `SCRIPT ERROR` entries appeared in any log.

## Deterministic Bot Policy (`tests/test_expedition_replay.gd`)

- **Draft (`Awaken`) & Growth & Powers:** 1-ply lookahead matching `TestBots` (`Bots.score`, `Bots._takes`, `Bots.INERT`, `Bots.SPREAD_LOOKAHEAD = 3`), enumerating legal targets via `Rules.targets` so relic/biome reach bonuses (`World Tree`, `Wind Seed`, `Mangrove Coast`, `Ancient Highlands`, `Bloom`) are respected, and looping `while state.phase == GROWTH` for `Sleeping Seed`.
- **Evolutions (`_choose_evolution`):** Applied greedily as slots unlock in fixed preference order:
  - `tremor`: `Deep Fracture`, `Seismic Wave`
  - `rockslide`: `Landslide`, `Avalanche`
  - `overgrow`: `Wild Bloom`, `Rebirth`
  - `flood`: `Tsunami`, `Deluge`
  - `mist`: `Moonveil`, `Rolling Fog`
  - `thicket`: `Creeping Vines`, `Ironwood`
  - `undertow`: `Riptide`, `Backwash`
- **Events (`_choose_event`):** `The Dying Grove` -> `preserve` (extra root, avoids 2 scars); `The Lost Spring` -> `shelter` (+2 starting energy); `Stone Circle` -> `scatter` (-2 resolve on first town).
- **Routes (`_choose_route`):** Deterministic heuristic `RELIC_SCORE + BIOME_SCORE - FACTION_PENALTY`, breaking ties in favor of `grove` over `ridge`.

## Results Table

### Task 1: Uninterrupted vs. Resumed Replay (`tests/test_expedition_replay.gd`)

Checkpoints compared `state.digest()`, `event_branch`, `Expedition.choices()`, available event decisions, `X.advance()` output across every event decision, `powers`, `stats.evolved`, `setup.relics` (and single-application of relic + event rewards), `Expedition.total_turns()`, `result`, and `reason`.

| Case | Stages | Turns | Outcome | Mismatches | Notes |
|---|---|---|---|---|---|
| `short_route.json` -> `grove` branch | `3 / 3` | `32` (`11 + ...`) | `WIN` | `0` | Covered fixture mid-island (`power`, `evolve`, `end`), victory before route, `grove` event pending, arrival reward check, Stage 2 & Stage 3 play |
| `short_route.json` -> `ridge` branch | `3 / 3` | `30` (`11 + 9 + 10`) | `WIN` | `0` | Covered `ridge` event pending, arrival reward check, Stage 2 & Stage 3 play |
| Defeat check (`Short`, seed 4, `gather` only) | `1 / 3` | `12` | `LOSE` (`the settlers outlasted the spirit`) | `0` | Verified `pending == false`, `choices == []`, `advance("grove"/"ridge") == {}`, post-loss actions refused |
| `Stone Circle` (`listen`) 5-evolution check | `3 / 5` | `16` | `PASS` | `0` | Verified 5 evolutions across 2 completed routes (`Stage 3` arrival) passes `Expedition.valid` + `Game.from_save`, while 6 evolutions is still rejected |

### Task 2: Longer Expedition Sampling (`--sample`)

Setup for all runs: Cairn, `balance = 2`, `level = 0`, `Homesteaders`, weather on (`forecast = true`), `Eclipse` + `Morning Dew`.

| Seed | Mode | Islands Reached | Per-Island Turns | Total Turns | Outcome | Loss Reason (ordinary game loss) | Replay Mismatches |
|---|---|---|---|---|---|---|---|
| `4` | Short (`3`) | `3 / 3` | `[10, 10, 11]` | `31` | `WIN` | — | `0` |
| `4` | Standard (`5`) | `5 / 5` | `[10, 10, 9, 9, 12]` | `50` | `LOSE` | `the settlers outlasted the spirit` (Iron Capital) | `0` |
| `4` | Grand (`8`) | `8 / 8` | `[10, 10, 9, 9, 9, 9, 9, 10]` | `75` | `WIN` | — | `0` |
| `0` | Short (`3`) | `1 / 3` | `[12]` | `12` | `LOSE` | `the settlers outlasted the spirit` | `0` |
| `0` | Standard (`5`) | `1 / 5` | `[12]` | `12` | `LOSE` | `the settlers outlasted the spirit` | `0` |
| `0` | Grand (`8`) | `1 / 8` | `[12]` | `12` | `LOSE` | `the settlers outlasted the spirit` | `0` |
| `3` | Short (`3`) | `1 / 3` | `[12]` | `12` | `LOSE` | `the settlers outlasted the spirit` | `0` |
| `3` | Standard (`5`) | `1 / 5` | `[12]` | `12` | `LOSE` | `the settlers outlasted the spirit` | `0` |
| `3` | Grand (`8`) | `1 / 8` | `[12]` | `12` | `LOSE` | `the settlers outlasted the spirit` | `0` |
| `7` | Short (`3`) | `1 / 3` | `[12]` | `12` | `LOSE` | `the settlers outlasted the spirit` | `0` |
| `7` | Standard (`5`) | `1 / 5` | `[12]` | `12` | `LOSE` | `the settlers outlasted the spirit` | `0` |
| `7` | Grand (`8`) | `1 / 8` | `[12]` | `12` | `LOSE` | `the settlers outlasted the spirit` | `0` |

**Coverage gap:** Under the 1-ply greedy policy with `Eclipse + Morning Dew`, seeds `0`, `3`, and `7` all suffered ordinary Stage 1 losses at turn 12, so late stages (`2+`) and the Iron Capital were only exercised on seed `4` (both `Standard` 5/5 and `Grand` 8/8).

## Regression Fixed: `Stone Circle` (`listen`) Evolution Limit in `Expedition.valid`

- **Previous bug:** If a player earned both turn-based evolutions (turns 4 and 8) on Stage 1 (`2` evolved), picked `Stone Circle` -> `listen` when crossing to Stage 2, and evolved `3` more powers on Stage 2 (turn 1 from `listen` + turn 4 + turn 8 = `5` total evolved powers), advancing to Stage 3 triggered `assert(Expedition.valid(setup.voyage, POWERS))` in `Rules.new_game` (`scripts/rules.gd:69`) during live play and caused `Game.from_save()` to return `null` on reload.
- **Root cause:** `Awakening.remaining()` (`scripts/awakening.gd:261-262`) grants `+1` evolution per `"listen"` blessing on top of the 2 per island (turns 4 and 8), whereas `Expedition.valid()` (`scripts/expedition.gd:86`) checked `v.paths.size() > 2 * v.route.size()`.
- **Fix applied (`scripts/expedition.gd:87`):** Updated the upper bound from `2 * v.route.size()` to `3 * v.route.size() - 1` (Stage 1 grants up to 2 evolutions, and each subsequent stage grants up to 3 including `"listen"`). Covered by `_run_listen_evolution_repro()` in `tests/test_expedition_replay.gd` (verifies 5 evolutions across 2 completed stages loads cleanly and 6 evolutions is rejected).

## Untested Cases

- Live `consume` / `channel` event runs through full Stage 2–8 playback (verified only via `X.advance()` equivalence and `shelter`/`preserve`/`scatter` arrivals).
- Non-Cairn spirits (`moss`, `tide`, and unlockable `ember`, `gale`, `mycelia`), Awakening levels `> 0`, heirlooms/frames/alternate kits, and non-`Homesteaders` starting setups across multi-island replay.
- Step-by-step settler playback (`Game.begin_end_turn()` / `Game.next_step()`) interleaved with save checkpoints before turn completion.

## Next Recommended Action

1. Continue Phase 3.5 graphical review and D3–D5 integration per `docs/STATUS.md`; `scripts/expedition.gd:87` now validates `"Stone Circle"` (`"listen"`) evolutions cleanly and all replay tests pass (`0` failures).
