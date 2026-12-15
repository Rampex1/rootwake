# Rootwake replayability plan

Design snapshot · 14 December 2026 · Godot 4.7 · Single-player strategy

**Resume here.** Start with the [shared task tracker](STATUS.md). Read the [implementation checklist](#implementation-checklist), then the relevant section below. Check current code and CLAUDE.md before starting. The starting snapshot is historical. The checked items and handoff describe implementation. Other examples and balance values remain proposals.

**Design test** — Would someone who has unlocked everything still want to start another expedition? Give players a new strategy to try, an island that changes their priorities, or a challenge they choose to master. Preserve short sessions, straightforward saves and satisfying stopping points.

## Starting snapshot

Moss, Tide and Cairn defend a procedural island through powers. Each has a trait and two starting powers. Growth offers Gather, Spread or Awaken. Awaken offers up to three unowned powers. The seven implemented powers share a pool. A repeat cast costs one extra energy per prior use that turn.

The island lasts at most 12 turns. One town lands at the end of each of turns 1, 3, 5 and 8. Settlers farm and clear land. Lose at 20% scarred land, zero roots, or towns remaining at the deadline. Loss takes precedence. Win when no towns or future waves remain. The current menu includes a playtest and a resumable autosave. There is no persistent mastery track.

Geography varies, but experienced players can anticipate the wave rhythm, settler priorities and objective. A small shared power pool risks converging on the same solutions. Check whether Tremor dominates other spirits' drafts. Keep its current base damage of 2 unless a separate balance decision changes it.

## Implementation checklist

P0 is essential within its phase. P1 expands the core. P2 is later work. Independent items may proceed together. Mark complete only after verification. Keep the handoff at the bottom current.

### Phase 1 — Make individual islands worth replaying

- [ ] P0 · **Claude owns this existing work.** Finish the 14-power pool and test draft diversity across all three spirits.
- [x] P0 · Add versioned player profiles separate from active saves.
- [x] P0 · Prototype relic selection in standalone games, then expand to 20–30 relics. Aim for 30 at launch.
- [x] P0 · Add results, personal records, seed replay and build summaries.
- [x] P0 · Add per-spirit Awakening 0–10. Prototype later dependencies such as fortified towns and the final settlement before enabling their tiers.
- [x] P1 · Add distinct settler factions.
- [x] P1 · Add seeded island modifiers and forecast environmental changes.

**Exit test** — Replay one seed with different builds. Document at least two substantially different winning approaches. Check whether one power or opener dominates across seeds.

### Phase 2 — Give players long-term goals

- [x] P0 · Show per-spirit mastery 1–10 in setup and results. Each distinct Classic or Awakening tier win grants one rank. Existing records count automatically. Reload, duplicates, spirit isolation and cap tested in test_awakening.gd.
- [x] P0 · Alternate starting pairs at rank 5 and replacement passives at rank 8 for all six spirits.
- [x] P0 · Introduce Ember, Gale and Mycelia through the Awakening roster. Win with Cairn, Tide and Moss respectively.
- [x] P0 · Two mutually exclusive paths for each of the seven playable powers. Add paths for the remaining seven after D4 and D5.
- [x] P1 · Add the discovery journal and thirteen achievements. Win or lose to record discoveries.

**Exit test** — Earn an unlock, restart, equip it and verify it changes a decision. Reloading results must never award progress twice.

### Phase 3 — Build the flagship expedition

- [x] P0 · Connect three islands with persistent builds and resumable progress.
- [x] P0 · Add branching routes and post-island rewards.
- [x] P0 · Add a unique final island and boss objectives.
- [x] P1 · Add events, then expand to five- and eight-island routes.
- [x] P1 · Expand biome rules and forecasts.

**Exit test** — Complete, lose and resume expeditions. Compare an uninterrupted run with saves at reward, route, event and combat screens. Verify identical outcomes.

### Phase 3.5 — Home screen and menu experience

- [x] Surface Classic, Awakening and Expedition directly on the rotating island. Show Continue only when a save exists. Include the saved spirit, mode and turn when available.
- [x] Add a tree seal, mode illustrations, drifting lights, transitions, keyboard focus and interface sounds. Respect reduced motion.
- [x] Show Classic portraits with mastery ranks. Keep the chosen route length, faction, weather and seed when switching spirits in setup. Inspect relics by slot with visible descriptions and category symbols.
- [x] Link Journal and Records from home. Show all six spirits, unlock requirements, traits, lore, progress and personal bests. Use original symbols for the three spirits awaiting artwork.
- [x] Provide music, effects, mute, playback speed and reduced motion from home and pause using the existing settings file.
- [x] Restyle the journal, mastery, route, victory and defeat screens with shared terrain contours, typography, controls and highlighted metrics.
- [ ] Inspect a live graphical build on macOS. Check text wrapping, seal alignment, portrait crops, focus visibility, audio levels and transitions at 16:9, 16:10 and ultrawide. Revisit roster artwork after D3.

The title screen frames the current generated terrain with a separate camera pose. A sunrise shader blends into the rendered sea, with a solar dial, birds and motes above it. The first highlighted action is Classic or Continue when a save exists. Reduced motion skips the camera arrival, orbit and animated sky. The tabletop pose returns on game entry. Check the sunrise blend and lettering on a graphical build.

Mastery opens at the next reward on a ten-rank constellation. Select any rank to preview it. Only the ability switches and frame selector change the build. The story stays hidden until rank 2. Classic selection and Records use portrait effects for the three original spirits, with motion disabled by the reduced motion setting. The achievement gallery uses two columns of medals. Empty records explain the first milestone for that spirit.

The functional checks are in tests/test_menu_ux.gd, tests/test_awakening.gd, tests/test_expedition.gd and tests/test_view.gd. Records use existing best finishes. The profile does not store lifetime play counts or a complete match history. Spirit Sanctuary remains separate.

### Phase 4 — Expand the endgame

- [ ] P1 · Build the persistent Spirit Sanctuary.
- [ ] P1 · Add Endless, Weekly Island with archive, and Draft.
- [ ] P2 · Add 50 handcrafted Trials, Custom settings and player-facing Sandbox.
- [ ] P2 · Extend Awakening to 20 and add cosmetics.
- [ ] Expand toward the content targets below. Consider two-spirit co-op separately.

**Exit test** — Verify historical challenges remain accessible, custom rules cannot invalidate normal records, and every unlocked mode is easy to resume or exit.

## Priorities and scope

| Feature | Estimated impact / 10 | Effort |
|---|---:|---|
| Relic synergies | 10 | Medium |
| Expeditions | 10 | High |
| Power evolution | 9.5 | Medium |
| Awakening | 9.5 | Low–medium for the ladder, more for new behaviors |
| Spirits | 9 | High |
| Mastery | 9 | Low–medium |
| Factions | 9 | Medium–high |
| Boss islands | 9 | High |
| Biomes and weather | 8.5 | Medium |
| Sanctuary | 8.5 | Medium–high |
| Journal and achievements | 8 | Low |

If scope shrinks, preserve relics, expeditions, Awakening, spirits with mastery, and factions. These estimates are design judgments without playtest data.

| Content | Starting count | Long-term target |
|---|---:|---:|
| Spirits | 3 | 10–12 |
| Powers | 7 | 40–50 |
| Evolved variants | 0 | 80–100 |
| Relics | 0 | 60–80 |
| Settler factions | 1 behavior | 7 |
| Mechanically distinct biomes | 1 baseline | 9 |
| Difficulty levels | 1 | 21 including 0 |
| Core modes | 1 | 7–8 |
| Bosses | 0 | 5–8 |
| Achievements | 0 | 100+ |

## Relics

Collect passive items for the current expedition. Offer choices that change the value of powers, terrain and future rewards. Record discoveries permanently. Alternative names were Echoes and Ancient Blessings.

| Rarity | Relic | Proposed effect |
|---|---|---|
| Common | Sleeping Seed | Every third Spread consumes no growth action. |
| Common | Rainstone | Restoring a scar grants 1 energy once per turn. |
| Common | Living Bark | Each root protects one additional adjacent forest. |
| Rare | Fractured Heart | Tremor deals 1 resolve damage to adjacent towns. |
| Rare | Endless Current | First water power each turn costs 1 less. |
| Rare | Fungal Network | Every three restored hexes create a new root. |
| Rare | Eternal Mist | Mist lasts one extra settler turn. |
| Epic | Stormcaller | Casting three different elements triggers a storm. |
| Epic | Earth's Wrath | A departing town triggers a free Tremor on a nearby town. |
| Legendary | World Tree | All powers gain 1 reach. |
| Legendary | Eclipse | Cast the first power each turn twice. Gather grants 1 less energy. |

**Builds to prototype**

- **Forest Engine** combines Fungal Network, Rainstone and Living Bark. Restoration finances more actions and grows a protective network.
- **Earthquake Engine** combines Cairn's Aftershock, Fractured Heart and Earth's Wrath. One departure can start a chain across neighboring towns.
- **Monsoon Engine** combines Tide's River Reach, Endless Current, a Flood radius relic and a reward for destroying multiple farms at once. River density changes route choices.

Define timing, valid targets, tie breaks, stack limits and trigger sources for each relic. Resolve generated effects deterministically. Guard against infinite chains, duplicate departures, negative costs and targets that disappear before a repeat. Specify whether generated casts affect reuse, Eclipse or Stormcaller. Preview, undo and save replay must agree.

## Power evolution

The approved 14-power direction groups powers by element. Bold entries are implemented in the starting snapshot.

| Element | Powers |
|---|---|
| Stone | **Tremor**, **Rockslide**, Quake |
| Bloom | **Overgrow**, **Thicket**, Regrow, Windseed |
| Mist | **Mist**, Lure, Dread |
| Water | **Flood**, **Undertow**, Squall, Wellspring |

Offer one of two mutually exclusive paths for an owned power at a shrine or event. Keep the upgrade for the run and log it permanently in the journal. Fourteen powers yield 28 variants. The seven future powers still need evolution designs.

| Power | Path A | Path B |
|---|---|---|
| Tremor | Seismic Wave damages adjacent towns | Deep Fracture increases single-target damage |
| Overgrow | Wild Bloom restores neighboring land | Rebirth creates a root |
| Flood | Tsunami increases radius | Deluge reduces repeat costs |
| Mist | Moonveil extends duration | Rolling Fog affects multiple towns |
| Thicket | Ironwood extends protection | Creeping Vines spreads to nearby land |
| Undertow | Riptide lowers arriving resolve further | Maelstrom delays a landing |
| Rockslide | Avalanche cascades through improvements | Landslide temporarily blocks development |

Check overlapping effects such as Seismic Wave with Fractured Heart. Ensure delayed landings cannot silently skip the final wave.

## Spirits and mastery

| Spirit | Strategic identity | Unlock |
|---|---|---|
| Moss | Deep Roots protects forests | Starting |
| Tide | River Reach extends power targeting | Starting |
| Cairn | Aftershock rewards clustered towns | Starting |
| Ember | Sacrifice healthy terrain for immediate power | Win with Cairn |
| Gale | Redirect expansion and landing positions | Win with Tide |
| Mycelia | Connected roots share effects | Win with Moss |
| Frost | Freeze development and delay actions | Win a winter island |
| Dusk | Draw strength from controlled scarring | Recover from heavy scarring |
| Aurora | Combine elements for bonuses | Win with five spirits |
| Elder | Choose traits from other spirits | Complete a Grand Expedition |

The same forest is precious to Moss and expendable to Ember. Tide wants rivers, Cairn wants clustered towns and Mycelia wants connected roots. Use these preferences when designing island choices. Define a measurable comeback threshold for Dusk and identify qualifying winter islands for Frost.

| Mastery level | Unlock |
|---:|---|
| 1 | Base spirit |
| 2 | Lore |
| 3 | New draft power |
| 4 | Alternative card border |
| 5 | Alternative starting loadout |
| 6 | Unique relic |
| 7 | Animated portrait |
| 8 | Alternative passive |
| 9 | Exclusive challenge |
| 10 | Ascended appearance |

**Moss examples**

| Variant | Starting powers | Trait |
|---|---|---|
| Guardian | Overgrow and Thicket | Protect nearby forests |
| Wanderer | Windseed and Regrow | Longer Spread reach |
| Ancient | Overgrow and Mist | Restoration grants energy once per turn |

Keep permanent rewards focused on choices, discovery and appearance. Decide how mastery is earned, when additional variants unlock and whether new draft powers sit beyond the core 14. Avoid permanently inflating base damage or starting energy.

## Awakening

Track wins independently for each spirit. A win unlocks the next difficulty for that spirit. Allow replay of lower levels. Three spirits across levels 0–20 yield 63 milestones. Test each modifier alone before deciding which ones stack.

| Level | Proposed change |
|---|---|
| 0 | Current game |
| 1 | Additional starting settler resolve |
| 2 | Farms scar sooner |
| 3 | Additional landing |
| 4 | Less starting energy |
| 5 | Fortified towns |
| 6 | Faster scar spread |
| 7 | Coordinated expansion |
| 8 | Protected settlements |
| 9 | Earlier waves |
| 10 | Unique final settlement |
| 11–15 | Advanced settler behaviors |
| 16–19 | Combined advanced challenges |
| 20 | Ultimate spirit-specific encounter |

Define the difference between fortified and protected towns. Check resolve caps, early legal moves, landing space and the 12-turn deadline. Preserve the baseline for regression tests.

## Expeditions

Make Expedition the flagship once the individual islands are fun. Keep Classic available. Start at the Sanctuary, choose a spirit and route, defend an island, choose a reward, then select the next destination. Carry acquired powers, evolutions and relics between islands. Reset the board. Save and resume between encounters. On victory or defeat, summarize the build and award earned discoveries and mastery.

| Route | Combat islands | Target duration |
|---|---:|---:|
| Short | 3 | 20–30 minutes |
| Standard | 5 | 40–60 minutes |
| Grand | 8 | 75–100 minutes |

Measure real play times before fixing these lengths. Decide what carries over besides the build, how recovery works, when defeat ends a run and how to keep Awaken relevant when the pool is nearly exhausted.

### Sample route

This illustrates branching paths. Normalize combat counts when implementing fixed-length routes.

```mermaid
flowchart TD
    A[Whispering Coast] --> B[Ancient Shrine]
    A --> C[The Floodplains]
    B --> D[Merchant]
    B --> E[Elite Island]
    C --> E
    C --> F[Sacred Grove]
    D --> G[The Broken Coast]
    E --> G
    F --> G
    G --> H[The Iron Capital]
```

| Encounter | Decision or reward |
|---|---|
| Standard island | Solve a tactical encounter and choose a reward. |
| Elite island | Accept greater danger for a rare relic. |
| Ancient shrine | Evolve a power. |
| Sacred grove | Recover expedition resources. |
| Mysterious event | Choose a consequence that changes later encounters. |
| Spirit encounter | Borrow another spirit's ability. |
| Merchant | Optional route concept. Define trade rules before adding currency. |
| Final island | Face a unique boss objective. |

**Event example — The Dying Grove**

An ancient forest offers the last of its strength.

- **Consume** grants a rare relic and starts the next island with three scars.
- **Restore** upgrades Overgrow.
- **Preserve** starts the next island with two additional roots.

Only offer valid choices. Check that Overgrow is owned and eligible, and that starting scars or extra roots have legal placements.

### Boss islands

- **The Iron Capital** has a central settlement immune to resolve loss while supporting towns remain. They periodically supply it. Change its behavior once isolated.
- **The Endless Fleet** lands settlers every two turns. Restore coastal shrines to close routes, then drive away remaining towns. Prevent a premature win between waves.
- **The Hollow King** gains resolve when land scars and loses it when land is restored. Ensure every eligible build has a viable restoration option.

Preview boss rules early enough to inform reward choices. Define scenario victory, loss and timing explicitly before reusing Classic's end check.

## Factions, biomes and forecasts

| Faction | Behavior | What the player must manage |
|---|---|---|
| Homesteaders | Current farming and clearing | Balanced pressure |
| Iron Guild | Fortifies settlements | Sustained pressure |
| Timber Company | Prioritizes clearing forests | Forest preservation |
| Mariners | Frequent coastal expansion | Landing prediction |
| Prospectors | Mines hills | Rapid degradation |
| Crown | Builds around a capital | Coordinated settlements |
| Pilgrims | Builds power-restricting shrines | Reach and positioning |

Compare Moss against the Timber Company and Mariners on the same map. If the same opening always works, adjust intent priorities and incentives.

| Biome | Proposed rule |
|---|---|
| Temperate Forest | Standard rules |
| Volcanic Island | Periodic eruptions reshape terrain |
| Frozen Archipelago | Rivers periodically freeze |
| Tropical Jungle | Forests regrow naturally |
| Desert | Scars spread faster |
| Mangrove Coast | Tides change coastal access |
| Ancient Highlands | Stone powers gain reach |
| Corrupted Island | Begins partially scarred |
| Sacred Island | Monuments grant passive effects |

Forecast weather several turns ahead. Heavy rain discounts water powers, drought accelerates farm degradation, earthquakes temporarily reduce resolve, spring bloom spreads forests, and eclipses strengthen selected powers. Distinguish the eclipse forecast from the relic of the same name. Validate faction and biome combinations against actual generated geography.

## Game modes

| Mode | Priority | Rules |
|---|---|---|
| Expedition | Essential | Branching campaign with persistent run builds |
| Classic | Essential | Existing standalone game |
| Trials | High | Handcrafted tactical puzzles with optional mastery goals |
| Endless | High | Survive increasingly difficult waves |
| Weekly Island | High | Shared seed, spirit, relics, faction and modifiers |
| Draft | High | Assemble a custom spirit before seeing the map |
| Custom | Medium | Configure game parameters |
| Sandbox | Medium | Unlimited powers for experimentation |
| Co-op | Future | Two spirits defend one island |

Trials have high design value but full production of 50 puzzles is deferred to Phase 4. Prototype these first.

- Win in three turns using only Tremor and Mist.
- Rescue an island one scar away from defeat.
- Win without directly damaging a town.
- Restore every scar before the final wave.
- Win in exactly six power casts.

Use authored starting states where necessary. Verify each puzzle with a winning action sequence. A three-turn win requires changing the ordinary wave schedule or starting late.

**Draft** offers one of three traits, then three drafted starting powers and one relic. Reveal the island and faction afterward. Try Aftershock with water powers and restoration relics.

**Weekly Island** compares turns, remaining scars and restored terrain. Keep previous challenges in an archive. Pin the rules version and starting options so personal unlocks do not change the challenge. Define tie breaks before competitive scoring.

## Spirit Sanctuary

Reuse the rotating 3D island, lighting, foliage, camera and terrain systems for a persistent home that reflects discoveries.

| Location | Purpose |
|---|---|
| World Tree | Overall progress |
| Spirit Grove | Spirit selection and mastery |
| Ancient Library | Powers and evolutions |
| Relic Shrine | Relic collection |
| Hall of Echoes | Expedition history and statistics |
| Observatory | Weekly challenges |
| Portal | Begin expedition |
| Monument Garden | Achievements |

Let unlocked spirits inhabit the island. Tide adds a waterfall, Cairn a mountain shrine, Ember a dormant volcano, and mastered Moss makes the World Tree bloom. Keep direct menu access to core actions.

## Discovery journal and achievements

Show discovered versus available totals from the content catalog. An illustrative midgame profile might show 4/10 spirits, 17/40 powers, 12/80 evolutions, 23/60 relics, 3/7 factions, 5/9 biomes, 1/5 bosses and 18/100 achievements. Never hardcode those example totals.

| Achievement | Condition |
|---|---|
| Untouched | Win without suffering a scar |
| Domino Effect | Drive away three towns with one action |
| Minimalist | Win using only starting powers |
| Against All Odds | Win after reaching one scar below defeat |
| The Great Flood | Destroy five improvements with one Flood |
| Pacifist | Win without casting direct-damage powers |
| Ancient Wisdom | Discover every power evolution |
| Forest Eternal | Finish with more forest than at the start |
| Master of All | Win with every spirit |
| One With the Island | Complete Awakening 20 |

Track history where final state is insufficient. Distinguish direct damage from triggered damage and preexisting scars from new scars. Undo must reverse provisional progress. Test that prerequisite powers and mechanics exist before shipping each achievement.

## Turn feedback and results

Show cause and effect in order. A Tremor drives away a town, Aftershock drives away a second, a relic triggers a third departure, then **Chain ×3** summarizes the action. Keep the log readable at Instant speed and preserve Reduced Motion.

- Animate power evolutions and give rare relics distinct effects.
- Raise musical tension during dangerous turns.
- Return departed settlements visibly to nature and celebrate victory with an island restoration sequence.
- Keep acceleration and skip controls available.

A sample results screen might show 19 towns driven away, 47 hexes restored, a longest chain of 4, 126 energy generated, 38 relic activations, Flood as most valuable power and Endless Current as most valuable relic. Define contribution metrics before ranking. Include final build, personal records, replay and shareable seed with rules and mode settings.

## Design references and boundaries

| Reference | Design lesson |
|---|---|
| Slay the Spire | Build diversity, branching routes and difficulty progression |
| Balatro | Surprising interactions between simple effects |
| Hades | Persistent home and character discovery |
| Civilization VI | Factions and alternative victory conditions |
| Into the Breach | Tactical decisions and distinct unlockable playstyles |
| Across the Obelisk | Consequential campaign choices |
| Brotato | Character-specific challenges and rewards |
| Against the Storm | Connect individual settlements through a larger world |

Prioritize the first three as design references. Keep Rootwake's art, terminology, spirits, rules and content original. Avoid mandatory logins, punitive streaks, energy timers, expiring rewards, artificial grind, excessive currencies, permanent stat inflation and near-duplicate cards.

## Engineering handoff

Suggested integration points, subject to the current checkout.

| Existing files | Responsibility |
|---|---|
| scripts/rules.gd | Draft, legal targets, costs, triggers, intents, waves and result checks |
| scripts/game_state.gd | Run-specific rule data, clone, copy and digest |
| scripts/game.gd | Action history, undo, previews, settler playback and save replay |
| scripts/island.gd, scripts/map_data.gd, scripts/rivers.gd | Terrain, biome constraints and river interactions |
| scripts/main.gd, scripts/menu.gd, scripts/hud.gd | Session transitions, spirit selection, reward choices and results |
| scripts/marker_view.gd, scripts/effects_view.gd, scripts/linger_view.gd, scripts/sound.gd | Forecasts, chains and presentation |
| tests/test_rules.gd, tests/test_island.gd, tests/test_view.gd, tests/test_bots.gd | Rules, generation, presentation and seeded balance checks |

### Persistence and testing

1. Separate durable profile data, active expedition state and current island state. Keep preferences independent. Exclude debug and playtest sessions from permanent progress.
2. Current v2 saves reconstruct games from seed, spirit and moves, then verify a digest. Changing offers or rules can break old saves. Capture a fixture first. Plan compatibility or an explicit migration before modifying replay behavior.
3. Store every choice needed to reproduce a run, including rules version, starting configuration, route, rewards and evolutions. Freeze the eligible draft pool per run. Use independent deterministic rolls so preview and undo cannot shift future offers.
4. Keep rules independent of visuals. Prefer structured events with stable action and target identifiers for chains, stats and achievements. Commit earned results once per completed encounter or run.
5. Run applicable checks from the repo root. Run import after adding or renaming files. Inspect output for SCRIPT ERROR and the final failure count even when exit status is zero.

```sh
godot --headless --import
godot --headless --path . --script res://tests/test_island.gd
godot --headless --path . --script res://tests/test_rules.gd
godot --headless --path . --script res://tests/test_view.gd
tests/bots.sh
godot --path . --disable-vsync -- --perf=33
```

Use the graphical performance check on the target hardware for rendering changes. Preserve the 30 fps M1 target. Compare bot results across seeds 0–99 by spirit, difficulty and loss reason. Track draft offers versus picks and build diversity. Use human playtests to judge enjoyment, readability, perceived fairness and session length.

### Draft integration

**14 December 2026 · Phase 1 handoff**

Claude owns these existing milestones. Keep them independent from replayability work.

| Milestone | Claude’s scope | Replayability integration check |
|---|---|---|
| D3 | A figure for each spirit and card art baked per spirit | Check spirit selection, cards and overlays with the final assets. |
| D4 | Next batch of powers | Check elemental triggers, discounts, damage, preview, undo and replays as cards land. |
| D5 | Remaining powers including one-use powers such as Wellspring | Verify that cost reductions never bypass once-per-turn legality and that undo restores availability. |

The checkout currently implements seven powers. Phase 1 owns the relic interactions, performance and balance of Awakening, plus UI polish. Check Awakening.ELEMENTS against the final IDs, especially the Lure to Wisp rename. Use Rules.direct_damage for Quake and A.energy for Wellspring when the respective power branches land. The Regrow hook checks restored hexes in target-first order. Validate those branches with the actual cards after D4 and D5.

### Playing the new rules

Open Awakening or Expedition directly from home. The left panel shows the spirit, mastery, trait and starting powers. Mastery & abilities contains alternate powers, passive, draft preferences, heirloom and frame. The right panel shows the journey, difficulty, settlers, weather and seed. Roll generates a fresh seed.

Select either equipped relic to replace it. Energy, Growth, Water, Impact and Support each show five choices with effects. Choosing a relic updates only the selected slot. Escape returns to island rules without changing the build. Select a signature heirloom to open its mastery setting. Return home to start Classic. Its spirit gallery offers only Back and Begin. N replays the current setup, R rerolls the island. Results include per-power counts, departures, chain size, restored land, energy, personal bests, seed copy and replay.

- The source of truth for current effects is scripts/awakening.gd. Setup and results live in scripts/island_panel.gd. Weather events occur on turns 3, 6, 9 and 12 and are visible before play. Forecasts use existing powers and terrain. Expeditions apply nine biome rules to existing island art.
- Awakening levels stack through 10. The capstone has +2 resolve and double recovery. Armor on the first hit and protection from active farms reduce damage by at most one in total. Factions use existing buildings. Prospectors prioritize hill farms, Pilgrims shorten town targeting range, and the Crown strengthens its first town. Dedicated mine and shrine art is outside this pass.
- Eclipse doubles first-cast direct damage and reduces Gather by one. Repeating arbitrary actions would require new target handling. Fractured Heart reaches three hexes because towns normally land at least three apart. Earth's Wrath targets the oldest nearby survivor in a bounded queue. Relics are player-selected for testing. Expeditions offer rewards through route and event choices.
- scripts/island_profile.gd stores the fastest win, breaking ties by fewest scars, per spirit and level with a separate Classic bucket. Builds, factions and weather share that level record. Wins unlock the next level for that spirit. Results are idempotent. Debug, headless, playtest and F9 games do not write real records. Active saves still use version 2 with optional validated setup. Keep the seed 17 Classic compatibility fixture when changing the power pool.
- Run `godot --headless --path . --script res://tests/test_awakening.gd` alongside the original checks. Coverage includes all 33 spirit/level combinations, config replay, preview, undo, chain termination, capital armor, profile persistence, controls and Classic compatibility. These checks do not prove every tier is balanced.
- Seed 4, level 0, Homesteaders, weather on, greedy bot. Tide with Endless Current and Deep Current won on turn 11 using Undertow, Flood and Tremor. Moss with Sunstone and Echo Shell also won on turn 11 using Overgrow four times and Tremor eight times. Tremor still dominated both wins. Reassess after Claude finishes the power pool.

### Phase 1 polish results

New Awakening runs use balance revision 2. Classic and earlier unmarked Awakening saves retain their original costs and behavior. The first Tremor still costs 1 and deals 2 base damage. Repeat Tremors cost an additional energy. Overgrow, Rockslide and Flood cost one less and hit for one more. Mist now deals 1 base damage and a town losing work to Thicket loses 2 resolve. Undertow strips arrival armor. Farm protection applies once per turn. From level 3 the additional wave comes with bonus income on turns 3, 6 and 9.

Greedy bot spot check at level 10 with weather on, Homesteaders and seeds 0, 3, 4 and 7. Each row covers four games per revision. These builds were fixed for comparison.

| Spirit | Relics | Wins before → after | Tremor casts / total before → after |
|---|---|---|---|
| Moss | Sunstone, Morning Dew | 0 → 1 | 38/92 → 11/71 |
| Tide | Endless Current, Deep Current | 0 → 2 | 38/68 → 5/63 |
| Cairn | Eclipse, Morning Dew | 2 → 3 | 41/52 → 41/55 |

A local Classic timing sample using the bot timing block, idle growth and seeds 0–14 across the three spirits averaged 3.39 ms before and 1.90 ms after across 174 turns. Cached instant resolution, native land counts and fewer per-hex allocations avoid redundant work. Rerun the full 100-seed gates after the power pool changes.

The setup and results screens were checked from headless Godot layout bounds and reconstructed previews. A live graphical check is pending because macOS denied the graphical session. Recheck after D3. The updated screens label the seed, highlight selected relics and separate the result metrics.

### Phase 2 checkpoint

Home → Journal lists discoveries, spirit progress and achievement requirements. Home → Awakening has a spirit selector including the three unlocks. The added spirits have no dedicated portrait assets yet. Rank 5 and 8 toggles are independent and Classic remains unchanged. Ember trades a nearby forest for energy on Gather, Gale redirects Undertow toward roots, and Mycelia rewards connecting roots. Profile v2 reads v1 bests, credits recoverable unlocks and retains the old file until the next successful record update. Tests cover 24 combinations of spirit, alternate pair and passive, including save, reload and undo.

Mastery rewards open from Awakening. Rank 2 reveals lore. Rank 3 lets players feature a specific power in the first draft. Ranks 4, 7 and 10 unlock Verdant, Moonlit and Ascended frame tints. Rank 6 offers a spirit-specific heirloom in place of the second relic. Rank 9 introduces the Unbroken challenge. Portrait art remains separate from these cosmetics.

On turns 4 and 8 of new Awakening games, Evolve appears beside Menu. Save unused choices for later. The 14 paths, requirements and effects are in scripts/awakening.gd and scripts/rules.gd. Evolution actions replay and undo through Game. The journal records evolved branches when the island ends. The progression suite verifies each effect and checks roster locks, reward selection, HUD frame tint, journal layout and the evolution picker. Full rules and isolated view suites passed during development. Native visual verification is still pending.

### Phase 3 checkpoint

In Awakening, switch Single island to Short (3), Standard (5) or Grand (8). After each intermediate victory, pick Sacred grove or High ridge. Each route previews a faction, relic, biome and event. Choose a blessing from The Dying Grove, The Lost Spring or Stone Circle. Returning to the routes clears the event selection. The next island starts with the reward applied once. Powers, evolutions and relics carry over. The board, roots and energy reset. One defeat ends the expedition.

The opening island is Temperate Forest. Later islands draw from nine biome rules in scripts/expedition.gd. On the final island the Iron Capital stays protected until the last wave arrives and the supporting towns leave. The profile tracks fastest total turns by length, spirit and difficulty. Across the Sea and Long Voyage bring the achievement count to 13.

Game saves the chosen event branch alongside the move history. Main autosaves at route selection, event selection and arrival. The panel reconstructs the pending choice on resume. Tests in tests/test_expedition.gd cover all lengths, defeat, inheritance, the final objective and event reloads using tests/fixtures/short_route.json. A separate greedy bot completed Short on seed 4 with Cairn, Homesteaders, level 0, weather, Eclipse and Morning Dew in 11 + 9 + 10 turns. An earlier development save failed replay once. Fresh saves passed, and the earlier file was overwritten during regeneration, so the cause is unconfirmed.

Remaining work includes live graphical verification, playtesting Standard and Grand for balance, a graphical route map, biome artwork and optional merchant and elite encounters. The current interface uses two route cards and existing island art. Phase 4 remains open.

**Update after each session** — Check off verified items above. Record changed files, decisions, tests and failures, compatibility notes and the next smallest playable change here.
