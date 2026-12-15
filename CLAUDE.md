# Rootwake

Original single-player strategy board game (Godot 4.7, GDScript). You are an ancient
island spirit; settlers arrive in waves and reshape the land. You act only through
powers, never by moving units. Look: stylized hex map in a Civ-6-like style: one continuous
painted terrain with a thin hex grid, KayKit trees and buildings, rivers on hex edges, warm
light, soft shadows, ACES tone mapping, subtle tilt-shift blur. Target: 30 fps fullscreen on
an M1 MacBook (render scale 0.75 with MetalFX, MSAA 2x); keep `--perf=33` passing.

**Originality rule:** inspired by the "spirits vs. colonizers" co-op genre, but every
spirit, power, enemy, term and rule here is our own. Don't copy names, cards or
mechanics wholesale from any existing game.

## Commands
- Run: `godot --path .` (or open `project.godot` in the Godot editor)
- Tests: `godot --headless --path . --script res://tests/test_island.gd`, `.../tests/test_view.gd`, `.../tests/test_rules.gd` and `tests/bots.sh` (runs `tests/test_bots.gd -- --spirit=ID` for each spirit in parallel: bots play seeds 0-99; balance gates for every spirit; every loss reason across all; ~4-6 min; `tests/bots.sh --seeds=20` is a quick look while working, the milestone gate is the full run). Use an isolated HOME for tests that touch settings or saves. Run the bots away from graphics work once per milestone (exit 1 on failure; a script compile error hangs or exits 0 instead, so watch for SCRIPT ERROR and the final "N failure(s)" line)
- Screenshot (to check visuals): `godot --path . -- --shot=/abs/path.png [--zoom=5..30]`; add `--game=SEED [--auto=N]` to capture game mode after N instant turns (Awaken the first offer on the first two, then Gather; End turn), then `--arm=ID` (repeatable: `--arm=gather --arm=tremor`) and `--hover=ID` for the card HUD; `--spirit=ID` plays that spirit (debug runs otherwise use Moss); `--select` shows the spirit select panel; `--arm=awaken` shows Awaken's picker (on a turn with something to offer, e.g. `--game=5`); `--arm=gather --end-turn` catches the settlers' turn mid-playback; `--arm=gather --cast=ID` plays card ID on its first legal target (a power not owned is granted first; Awaken takes the first offer) (e.g. `--game=5 --auto=3 --arm=gather --cast=tremor`)
- Classic starts Moss (Overgrow, Thicket), Tide (Flood, Undertow) or Cairn (Tremor, Rockslide). Awakening and Expedition add relics, alternate kits and three unlockable spirits. Continue resumes an autosave. In a game, the ☰ Menu button or Esc (nothing picked up) opens the pause menu: Resume, Main menu, Quit to desktop. The game autosaves to `user://save.json` after every play, undo and turn (only once a move is made; removed at game over; a save that won't load is set aside as `save.bad.json`; playtests, games after F9 and runs with --headless or debug flags never save). N still starts a game on the current island. The hand follows the turn: first the 3 growth cards, big, with your powers piled to the right; after growth they tuck into a pile on the left and your powers fill the hand (in the order you got them; overlapping past 7). Click a card (hover it to read it): Gather plays at once; Awaken opens a picker of up to 3 powers you don't own, fixed by the seed (click one or press 1-3; Esc / right-click / a click beside the cards chooses another growth); Spread and the powers then want a highlighted hex (Esc / right-click cancels). Keys 1-9 = the cards in the hand, left to right, Backspace undo, Enter end turn, F9 +5 energy (debug), R new seed, P playtest (a mid-game position on this seed or the next one that works: all 14 powers, a root by each town, 99 energy; Undo replays a card; `Game.start_playtest`). End turn plays the settlers' turn step by step: Space / Esc / Enter or a click on the map skips; Speed (1×, 2×, Instant) and Reduced motion sit above Undo, with the Music and Sound sliders above them; M mutes; all saved in `user://settings.cfg`
- Perf check (fullscreens itself; click the game window when it opens; exits 1 over budget, 2 if the window wasn't drawn): `godot --path . --disable-vsync -- --perf=33` (30 fps target)
- After adding/renaming files: `godot --headless --import`

## Layout
- `scripts/hex.gd`: axial hex math, `Vector2i(q, r)`, pointy-top, SIZE 1.0; corner keys `Vector3i(q, r, 0=N|1=S)`, edge keys `Vector3i(q, r, d<3)`
- `scripts/island.gd`: procedural terrain → `{Vector2i: T}`. Pure data.
- `scripts/map_data.gd`: the map (terrain, surface, rivers, improvements, heights); single source of truth; `generate(seed, r, demo := true)`, `clone`, `copy_from`. Pure data.
- `scripts/game_state.gd`: a game (spirit, roots, energy, powers, towns, landings, map); `clone`, `copy_from` (keeps the map object), `digest`. Pure data.
- `scripts/rules.gd`: the rules as static functions over a GameState; `POWERS` (cost, reach) and `SPIRITS` (starting powers) tables; traits: Moss's Deep roots (`candidates`, `protected(s)`), Tide's River reach (`legal`), Cairn's Aftershock (`damage` → `_aftershock`, event "aftershock hits town N"); Thicket (`s.thickets`: hex → last turn; out of `candidates` and `legal_landing`), Undertow (a landing's `resolve`, passed to `new_town`), Rockslide (Flood's loop on hills), Wisp (`wisp_town(s, c)`: the lowest-id town that would follow), Dread (a town at ≤ `DREAD_AT` leaves), Regrow (a scar and its scarred neighbours grow wild), Windseed (a root up to 3 away, separate from the Wind Seed relic that extends Spread), Quake (every town within `QUAKE_RANGE`), Squall (`squall_to(s, c)`: a landing blown to the shore farthest from the roots), Wellspring (+energy, `once` a turn); `offer(s)` = Awaken's offer; rolls derived from (seed, turn, purpose, id). Design: `research/design/rules-engine.md` (local).
- `scripts/game.gd`: a game session: `act` / `undo` (within the turn) / `end_turn` / cached `preview`; `changed` = hexes to `board.refresh` after each call; `begin_end_turn` + `next_step` play End turn one `Rules.settle` step at a time (`resolving` meanwhile). Pure.
- Saves: `Game.to_save` / `from_save` (version 2: spirit, seed + every move, replayed; null on a refused move or digest mismatch) and `encode` / `decode` (JSON). New games write `draft_pool = "d5"`. Unmarked v2 saves retain the original seven-power shuffle for the rest of that island, including undo and reload. Keep replay validation and digests intact when extending the pool. `scripts/menu.gd`: the main and pause menus and the spirit select panel (`show_select`, `begin(spirit)`; each spirit's difficulty from `Hud.SPIRITS`; portraits in `assets/spirits/`, drawn by `tools/draw_cards.py`) (signals only). View only.
- `scripts/marker_view.gd`: game-mode markers (roots, a green ring on Moss's protected forest, next actions, landings ("shaken landing" in blue after Undertow), preview scars, target rings, each Wisp target labelled with the town that would follow). View only.
- `scripts/effects_view.gd`: card-play effects, each lit by a short light flash: fireflies rising from the roots, a bark root creeping from the nearest root (`from`) to a Spread hex, Tremor's dust wave, molten cracks, billowing dust and tumbling rocks plus camera shake, vines that curl and bloom, fog rolling in, a flood's surge and splashes, Thicket's thorny brambles, Undertow's closing ring of water, Rockslide's tumbling rocks and dust, Wisp's drifting light, Dread's dark pulse, Regrow's green running over the scars, Windseed's falling seeds, Quake's rolling dust, Squall's streaming spray, Wellspring's water and gold, Aftershock's late ring of dust and grit at each shaken town, floating numbers that pop in; soft shapes (`shaders/fx_shape.gdshader`), painted fog and dust (`shaders/fog.gdshader`), growing tubes (`shaders/tendril.gdshader`); every part frees itself within 2.5 s (meta "part" / "delay" for the tests); `plan(before, after, action)` and `linger(s, log, step, resolving)` are pure and tested. View only.
- `scripts/linger_view.gd`: what a play leaves for a while: Mist's fog over its town until the towns act (thinning once it has rolled in); Flood's water (`shaders/flood.gdshader`), Tremor's cooled cracks and rubble, Rockslide's rubble and Overgrow's vines (the effect's own geometry, taking over as it fades) until the settlers' turn ends; Thicket's brambles while the thicket holds (from `s.thickets`); `present(EffectsView.linger(...))` from main's `_after` / `_land` (landed plays only), so undo, load and each settler step stay right; still under Reduced motion. View only.
- `scripts/sound.gd`: music (darkens during the settlers' turn: `set_tense`) and sound effects; `CUES` table (one row per sound), pure `for_effect` / `for_step` / `for_result` map card effects and settler steps to cues. Buses Master / Music (low-pass) / Sfx in `default_bus_layout.tres`. View only.
- `assets/audio/`: baked by `tools/bake_audio.sh` (downloads the CC0 packs, trims, levels, synthesizes the wind; needs ffmpeg; then `--import`)
- `scripts/hud.gd`: game-mode HUD: card hand laid out from the state (`hand(s)`, `for_key(s, k)`, `spacing(n)`; growth cards big, then powers; hover enlarges), Awaken's picker (`picked(id)`), the spirit's trait in the status panel (`SPIRITS` view table, `trait_text`), one 17-card `CARDS` table (element, flavour, type line, text per card), status panel, event log, Undo / End turn, Speed / Reduced motion, the settlers' turn banner; `fly(id, to, seconds)` casts a played card (lift with its element's `GLOW`, arc with a trail, impact flash; `FLY_SECONDS`, halved at 2×); `card(s, id)` is pure and tested. View only.
- `art/cards/<spirit>/*.svg` → `assets/cards/<spirit>/*.png`: card art (264×208 window, a scene per card with the spirit's own figure: Moss's bark and antlers `moss()`, Tide's water `tide()`, Cairn's stacked stone `cairn()`, all sharing the `ARMS` poses; `Hud.card_art(spirit, id)` also serves the picker and enlarged view. Ember borrows Cairn, Gale borrows Tide and Mycelia borrows Moss), one frame per element (`art/cards/frame_*.svg`; `Hud.CARDS[id].element`: growth, stone, bloom, mist, water) and the select portraits (`art/spirits/*.svg`, 720×400), written by `tools/draw_cards.py` (one run per spirit), baked by `tools/bake_cards.sh` (headless Chrome; rerun both after editing, then `--import`; keep mipmaps on: the hand draws them at 0.5). `shaders/holo.gdshader` shines on the enlarged card (still under Reduced motion)
- `scripts/settlements.gd`: demo village, farms, lumber camp, construction site, ruin (`MapData.set_improvement` checks the terrain and sets the ground). Pure data.
- `scripts/rivers.gd`: rivers along hex edges (priority-flood over corners); `map.rivers.between(a, b)`, `.touches(c)`. Pure data.
- `scripts/board_view.gd`: renders MapData (terrain, grid, hover/select), picking; `refresh(c)` after changing a hex. No rules.
- `scripts/terrain_mesh.gd`: continuous heightfield mesh; `height_at`, `look_owner`, `ray`
- `shaders/ground.gdshader`: painted terrain layers (blended per hex), grid, hover/select tint
- `scripts/assets.gd`: asset catalog; ground layers → `Texture2DArray`; KayKit models → merged meshes. Sources and licenses: `assets/LICENSES.md`
- `scripts/improvement_view.gd`: buildings per improved hex in fixed slots (checked against neighbors' terrain, shoreline, rivers); `place()` is pure and tested; `refresh(c, true)` grows / shrinks them (tweens); `jolt(c)` for Tremor
- `scripts/scatter.gd`: trees, bushes, rocks per hex as chunked MultiMeshes; `plan(map, terrain, c)` is pure and tested; `refresh(c, true)` grows a hex's new plants as stand-ins, then rebuilds its chunk
- `tools/paint_ground.gd`: bakes the procedural ground textures (rerun after editing it, then `--import`)
- `scripts/camera_rig.gd`: pan/zoom/rotate; drives depth-of-field
- `scripts/main.gd`: wires it together; `main.tscn` holds lighting and environment (tweak in the editor)
- `shaders/water.gdshader`: depth-based shallow color and shore foam
- `scripts/river_view.gd` + `shaders/river.gdshader`: river ribbons on `terrain_mesh.rivers` (smoothed, water level never rises; channels carved in the mesh)

Rule: game logic stays out of view scripts, so it can be tested headless.
Use `preload` consts, not `class_name` (keeps headless `--script` runs working).

## Design (draft)
- **Turn:** growth choice (energy / new powers / spread presence) → play powers → settlers act.
- **Telegraphed threats:** each settlement's next action is visible a turn ahead.
- **Settler morale:** break a town's resolve and it leaves. Win = island unlivable for them.
- **Living land:** hexes go forest → cleared → farmed → scarred; scars spread if ignored.

## Roadmap

See the [shared task tracker](docs/STATUS.md) for owners, verification and remaining work. The [replayability plan](docs/replayability.md) covers the detailed design.

1. [x] Island and map visual overhaul (M1–M8).
2. [x] Rules engine, tests, bots and debug game (G1–G5).
3. [x] First playable, card hand, settler playback, effects, sound, saves and pause.
4. [x] Draft D1–D2b, three Classic spirits and seven powers.
5. [x] Awakening, mastery and expedition core (Phases 1–3).
6. [ ] Phase 3.5 menu polish, live graphical review and regression checks.
7. [x] D3–D5 spirit art, 14-power pool, balance, difficulty ratings and Classic rulebook. Verify the gallery labels and Wisp markers during UI integration.
8. [ ] Integrate new evolutions, verify save compatibility and playtest longer expeditions.
9. [ ] Phase 4 Sanctuary, modes, challenges and progression.
