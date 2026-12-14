# Rootwake

A single-player strategy board game made in Godot 4.7. You are an ancient spirit of an island. Settlers land in waves, clear the forest, farm the fields and build towns. You can't move units. You act only through your powers: root into the land, wear down each town's resolve, and drive the settlers off before they scar the island beyond saving.

![The growth phase: three growth cards over the island](screenshots/hand.jpg)

## Choose a spirit

Each spirit starts with two powers and bends one rule of the game.

- **Moss**, the old forest: settlers can't clear forest you're rooted in.
- **Tide**, the rivers and the shore: your powers reach up to 4 hexes along a river.
- **Cairn**, the stone beneath: when a town leaves, every town near it loses resolve, and that can chain.

![The spirit select screen](screenshots/select.jpg)

## A turn

1. **Growth:** pick one card. Gather gives energy, Awaken teaches you a new power, and Spread grows a new root.
2. **Powers:** spend energy on your powers, each aimed at a hex in reach of your roots. There are 14 powers, among them Tremor, Flood, Thicket, Wisp, Quake and Squall.
3. **The settlers' turn:** settlers farm, clear land, build and land new boats, step by step. The panel on the left always shows what each town will do next.

You win when every wave has landed and every town has left. You lose if a fifth of the island is scarred, if you lose your last root, or if towns are still standing after turn 12.

![Cairn's hand of powers, with Tremor zoomed in](screenshots/arm.jpg)

![The settlers' turn playing out](screenshots/settlers.jpg)

The island is new every game: painted terrain on a hex grid, with rivers, mountains, forest and farmland.

![A close look at the island](screenshots/island.jpg)

## Run it

- Install [Godot 4.7](https://godotengine.org/).
- Run `godot --path .`, or open `project.godot` in the editor.
- Tests: `godot --headless --path . --script res://tests/test_rules.gd`, and the same for `test_view.gd` and `test_island.gd`. `tests/bots.sh` has bots play 100 games with each spirit and checks the balance.

Asset sources and licenses are listed in [`assets/LICENSES.md`](assets/LICENSES.md).
