# Gemini assignment — Expedition reliability and balance

14 December 2026 · Rootwake · Godot 4.7.2 · GDScript

**Please implement the tests, run them and leave a short findings report.** Start with task 1. If your budget runs low, finish that test and record the exact next step. No need to read the full roadmap or prior conversations.

## Start here

```sh
cd ~/Documents/GitHub/rootwake
git status --short
git log -1 --oneline
godot --version
```

At handoff the branch is `feature/draft-d2b`, HEAD `8c343b3`. Expect uncommitted menu, test and documentation changes. Work in the existing checkout. If using a separate copy, verify it contains the expedition code and fixture first.

- **Gemini owns** new `tests/test_expedition_replay.gd`, its Godot-generated UID, and `docs/EXPEDITION_QA.md`. Put optional sampling behind a command-line flag in that test.
- **Claude owns** D3–D5 spirit art, powers and Classic bot balance. **Codex owns** the menu, progression and integration. Leave existing files, fixtures, settings, saves and `.impeccable/` untouched. Avoid staging unrelated work, switching branches, restoring files or pushing.
- Use in-memory saves. If a regression needs a game-code change, leave a minimal reproducible test and describe the proposed fix for Codex. Never regenerate a failed fixture over the original.

## 1. Test uninterrupted play against resumed play

A development save once failed replay and was overwritten. Fresh saves passed. The cause is unknown. We need a repeatable comparison across actual island transitions.

Read `tests/test_expedition.gd` first. It already tests the stage loop, boss, event UI and individual round trips. Reuse its setup and `tests/fixtures/short_route.json` as a starting point. Inspect `scripts/game.gd`, `scripts/expedition.gd` and the static greedy helpers in `tests/test_bots.gd` as needed. Avoid instantiating the bot test runner.

- [ ] Start two independent games from identical inputs. Keep one uninterrupted. In the other, replace the live game with the decoded and reloaded copy at each checkpoint, then continue playing.
- [ ] Cover a mid-island action, victory before route choice, selected route with event pending, arrival after reward application and the next playable action. Use real legal moves and transitions. Route rewards and event choices are linked, so follow the game's actual save boundaries.
- [ ] Compare state digests, event branch, available choices, carried powers, evolutions, relics, total turns and outcome where applicable. Check the reward applies exactly once. Exercise both route branches from the fixture. Include a defeat and verify it cannot advance.
- [ ] On failure print the seed, stage, action index, checkpoint and first difference. Preserve the failing generated save under a unique temporary filename. Exit nonzero on failure. Keep the default suite deterministic and quick.

## 2. Exercise longer expeditions

Use the same driver with an optional `--sample` flag. Run Short (3), Standard (5) and Grand (8) using Cairn, seed 4, balance 2, level 0, Homesteaders, weather on, Eclipse and Morning Dew. A previous greedy Short run took 11 + 9 + 10 turns. Route and event policy can change that result.

- [ ] Document deterministic route, event, draft and evolution choices. Play through victory or defeat without forcing wins. Compare resumed and uninterrupted results. If budget permits, repeat with seeds 0, 3 and 7.
- [ ] Report islands reached, turns, outcome, loss reason and replay mismatches per run. Distinguish ordinary losses from test failures. If the bot never reaches a late stage, mark that coverage gap explicitly. Leave tuning and the full Classic bot suite to Claude.

## 3. Verify and hand back

```sh
godot --headless --log-file /tmp/rootwake-gemini-base.log --script tests/test_expedition.gd
godot --headless --log-file /tmp/rootwake-gemini-replay.log --script tests/test_expedition_replay.gd
godot --headless --log-file /tmp/rootwake-gemini-sample.log --script tests/test_expedition_replay.gd -- --sample
git diff --check
git status --short
```

Inspect logs for script errors even when assertions pass. In `docs/EXPEDITION_QA.md`, record the tested revision, commands, results table, any reproduction steps, untested cases and the next recommended action. Keep the final chat reply short. Include changed paths and the highest-priority finding.
