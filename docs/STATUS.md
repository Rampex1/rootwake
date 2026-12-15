# Rootwake project status

14 December 2026 · Godot 4.7.2 · `feature/draft-d2b` · HEAD `8c343b3`

**Next up for Codex** — Launch the normal home screen and review the sunrise in motion. **Next up for Claude** — D3 spirit figures and card art. The two tracks can proceed independently. Coordinate changes to the Classic gallery.

This snapshot covers the current checkout, including uncommitted work. Ownership follows the handoff and local plans. Git lists David Zhou as author. The [replayability plan](replayability.md) contains design proposals as well as implementation notes. The [Rex handoff](REX_HANDOFF.md) has the detailed review procedure.

## Implemented

| Track | What players can use | Evidence |
|---|---|---|
| Foundation M1–M8 | Procedural hex island, camera and picking, water, lighting, continuous terrain, painted ground, vegetation, rivers and settlements | Through `101c783` |
| Foundation G1–G5 | Turn loop, settler actions, spirit growth and casting, victory and defeat, undo, deterministic simulation, bots and debug play | Through `02e7597` |
| First playable and presentation | Card hand, target previews, settler playback, effects and lingering marks, music, sounds, playtest, pause, autosave and resume | Through `ef69245` |
| Claude D1a–D1b | Seeded offers of up to three unowned powers, Awaken picker, keyboard controls, adaptive hand layout and spirit-aware v2 saves | `3cc859f`, `c94d0da` |
| Claude D2a–D2b | Three Classic spirits with distinct traits, starter pairs, selection and remembered spirit. Thicket, Undertow and Rockslide bring the pool to seven. Card art, effects, sounds and bot updates included | Through `878e028` |
| Codex Phase 1 | Profile separate from saves, two relic slots with 25 standard choices, seven factions, weather forecasts, Awakening 0–10, results, records and seed replay | `8c343b3` |
| Codex Phase 2 | Ember, Gale and Mycelia join the original three outside Classic. Ten mastery ranks, alternate kits and passives, six heirlooms, frame tints, 14 evolution paths for seven powers, journal and 13 achievements | `8c343b3` |
| Codex Phase 3 | Short, Standard and Grand expeditions, two route choices, three events, nine biome rules, build carryover, resumable checkpoints, Iron Capital finale and expedition records | `8c343b3` |
| Codex Phase 3.5 | Sunrise title camera and shader, Continue priority, keyboard focus, settings, reduced motion, portrait effects, slot-based relic picker, mastery constellation, medals and refreshed results | Working tree, live review pending |

### Current navigation

- **Classic** — Choose Moss, Tide or Cairn for one standard island. Only Back and Begin appear below the portraits. Return home for Journal or Awakening.
- **Awakening** — Customize one island with relics, mastery, difficulty, faction, weather and seed. The shortcut to start Classic from setup was removed.
- **Expedition** — Uses the same setup with 3, 5 or 8 islands. Powers, evolutions and relics carry forward. Choose a route and reward after each intermediate win. One defeat ends the run.

## Open tasks

### Codex · Phase 3.5 first

- [ ] Launch with `godot` from the repository root. Capture the first five seconds and a still. Review coastline framing, glare, sky seam, sun and reflection, birds, orbit, startup errors and responsiveness.
- [ ] Use disposable data for fresh Classic and returning Continue. Check text, seal, portraits, contrast, hover and keyboard focus at 16:9, 16:10 and ultrawide. Enter each mode, verify the tabletop camera and return from pause.
- [ ] Verify reduced motion across the camera, sky, portraits and mastery. Check sound levels and persistence of audio and playback settings after restart.
- [ ] Recreate Cairn rank 1, seed 18262, Homesteaders, weather on, Amber and Wind Seed. Preview ranks, replace one relic, cancel with Escape, switch spirits and try Grand. Verify an unlocked heirloom replaces only slot two.
- [ ] Fix observed issues and rerun the isolated view suite plus affected tests. Check concurrent edits and include source UID sidecars when committing the menu work.

### Claude · Draft milestones

- [ ] **D3** — Give Tide and Cairn distinct figures alongside Moss. Bake cards for all three, load the correct art in the HUD and review portraits. Dedicated portraits for the three unlockable spirits remain separate.
- [ ] **D4** — Add Wisp, Dread, Regrow and Windseed, bringing the pool to 11. Include rules, targeting, previews, card text and art, effects, sounds and tests.
- [ ] **D5** — Add Quake, Squall and Wellspring to reach 14. Test one-use restrictions, update the rulebook and project guide, and derive spirit difficulty labels from bot results.
- [ ] **D5 balance** — Run the full 100-seed suite for each Classic spirit. Planned gates are under 5% random wins, 20–80% greedy wins and median winning turn at least 10. Report draft diversity and timing.

Local plan files are under `research/plans/draft-d3.md`, `draft-d4.md` and `draft-d5.md`. Plans and proposed diffs do not establish completion.

### Shared integration and playtesting

- [ ] After D3, Codex checks the gallery, cards, portrait effects and overlays. Assign dedicated art for Ember, Gale and Mycelia.
- [ ] Before expanding offers, preserve the seed 17 Classic fixture and check existing v2 saves. Resolve any draft replay incompatibility. Check the Short expedition fixture too.
- [ ] D4 renamed Lure to Wisp. Confirm the final power ID and reconcile `Awakening.ELEMENTS`, which still contains `lure`. The planned Windseed power is distinct from the Wind Seed relic.
- [ ] As D4 and D5 land, Codex adds two evolution branches per new power (14 more, 28 total). Test relics, discounts, Regrow restoration order, Quake damage, Wellspring energy and use limits, previews, undo and reload.
- [ ] Recheck opener diversity and Tremor dominance after the pool expands. Two seed 4 builds won on turn 11, but both leaned on Tremor. Verify an earned mastery unlock changes play after restarting.
- [ ] [Gemini](GEMINI_HANDOFF.md) owns automated replay comparisons and bot sampling. Play Standard and Grand through to completion. Compare uninterrupted runs with saves at reward, route, event and combat boundaries. Preserve any failing save before regeneration. One older replay failure remains unexplained.
- [ ] Add a graphical route map and distinct biome art. Current routes use cards. Merchant and elite encounters are optional scope.

### Later · Phase 4 and content growth

- [ ] Build the persistent Spirit Sanctuary, Endless, Weekly Island with archive and a dedicated Draft mode. The existing Awaken picker is an in-game action.
- [ ] Add 50 Trials, Custom and player-facing Sandbox. Protect normal records, preserve archived challenges and verify resume and exit behavior.
- [ ] Extend Awakening through 20 and add cosmetics. Revisit the 30-relic launch goal and [long-term content targets](replayability.md#priorities-and-scope). Evaluate two-spirit co-op separately.

## Verification record

- Latest navigation changes passed isolated headless Menu UX, Awakening and Expedition suites with zero failures. The Classic footer has a regression check. No live graphical sign-off yet.
- Earlier rules and isolated view suites passed before the latest menu work. A greedy Cairn run completed Short on seed 4 in 30 turns. Neither result establishes long-run balance.
- This audit reviewed history, plans, code and test coverage. It changed documentation only. Update this file when a milestone lands, including the commit or working-tree status and any remaining verification.
