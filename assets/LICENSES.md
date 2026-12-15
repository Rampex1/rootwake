# Third-party assets

| Path | Source | Author | License |
|---|---|---|---|
| `assets/textures/ground/grass.png`, `dry.png`, `sand.png` | [4 hand-painted ground textures](https://opengameart.org/content/4-hand-painted-ground-textures) (OpenGameArt) | drummyfish | CC0 1.0 |
| `assets/textures/ground/rock.png`, `snow.png`, `marsh.png`, `farmland.png`, `scarred.png` | Baked by `tools/paint_ground.gd` (marsh from `grass.png`, scarred from `dry.png`) | this project | same as the project |
| `assets/cards/` | Baked by `tools/bake_cards.sh` from the SVGs in `art/cards/` (written by `tools/draw_cards.py`) | this project | same as the project |
| `assets/spirits/` | Baked by `tools/bake_cards.sh` from the SVGs in `art/spirits/` (written by `tools/draw_cards.py`) | this project | same as the project |
| `assets/kaykit/forest/` | [KayKit Forest Nature Pack 1.0 (free)](https://kaylousberg.itch.io/kaykit-forest) | Kay Lousberg | CC0 1.0 (`LICENSE.txt`) |
| `assets/kaykit/medieval/` | [KayKit Medieval Hexagon Pack 1.0](https://github.com/KayKit-Game-Assets/KayKit-Medieval-Hexagon-Pack-1.0) | Kay Lousberg | CC0 1.0 (`LICENSE.txt`) |
| `assets/audio/music/forest_whisper.ogg` | [Forest Whisper Theme](https://opengameart.org/content/forest-whisper-theme) (OpenGameArt) | CleytonKauffman | CC0 1.0 |
| `assets/audio/sfx/` hover, pick, cancel, click, undo, bell | [Interface Sounds](https://kenney.nl/assets/interface-sounds) (via the Godot mirror [Calinou/kenney-interface-sounds](https://github.com/Calinou/kenney-interface-sounds)) | Kenney | CC0 1.0 |
| `assets/audio/sfx/` chime, awaken, root, rumble_1, leaves, chop, wisp, dread, regrow | [80 CC0 RPG SFX](https://opengameart.org/content/80-cc0-rpg-sfx) (OpenGameArt) | rubberduck | CC0 1.0 |
| `assets/audio/sfx/` fly, leave, win, lose | [100 CC0 SFX](https://opengameart.org/content/100-cc0-sfx) (OpenGameArt) | rubberduck | CC0 1.0 |
| `assets/audio/sfx/` rumble_2-3, thud, crack, thicket, rockslide, aftershock, quake | [75 CC0 breaking / falling / hit sfx](https://opengameart.org/content/75-cc0-breaking-falling-hit-sfx) (OpenGameArt) | rubberduck | CC0 1.0 |
| `assets/audio/sfx/` water, waves, undertow, wellspring | [40 CC0 water / splash / slime SFX](https://opengameart.org/content/40-cc0-water-splash-slime-sfx) (OpenGameArt) | rubberduck | CC0 1.0 |
| `assets/audio/sfx/` wind, windseed, squall | Synthesized by `tools/bake_audio.sh` (filtered noise) | this project | same as the project |

All `assets/audio/sfx/` files are trimmed, pitched and levelled by `tools/bake_audio.sh`, which downloads the packs above.
