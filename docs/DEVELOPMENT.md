# Rootwake: development

Rootwake is made in Godot 4.7 (GDScript). The full map of the code, the debug flags and the design notes are in [`CLAUDE.md`](../CLAUDE.md).

## Run it

- Install [Godot 4.7](https://godotengine.org/).
- Run `godot --path .`, or open `project.godot` in the editor.
- Tests: `godot --headless --path . --script res://tests/test_rules.gd`, and the same for `test_view.gd` and `test_island.gd`. `tests/bots.sh` has bots play 100 games with each spirit and checks the balance.

Asset sources and licenses are listed in [`assets/LICENSES.md`](../assets/LICENSES.md).
