#!/bin/bash
# Bakes assets/audio/ from CC0 packs (sources: assets/LICENSES.md): downloads them, picks the files
# the cue table in scripts/sound.gd uses, converts to mono OGG, trims, sets each level, and
# synthesizes the Mist wind. Needs curl, unzip, tar, bc, ffmpeg. Then run `godot --headless --import`.
# Usage: tools/bake_audio.sh [download-dir]
set -euo pipefail
cd "$(dirname "$0")/.."
DL=${1:-$(mktemp -d)}
OUT=assets/audio
mkdir -p "$DL" "$OUT/sfx" "$OUT/music"
UA="Mozilla/5.0"
OGA=https://opengameart.org/sites/default/files

get() {  # get <zip> : download from OpenGameArt and unzip into $DL/<zip without .zip>
	[ -d "$DL/${1%.zip}" ] && return
	curl -sSfL -A "$UA" -o "$DL/$1" "$OGA/$1"
	unzip -oq "$DL/$1" -d "$DL/${1%.zip}"
}
get forest_whisper_theme.zip      # Forest Whisper Theme, CleytonKauffman
get 80-CC0-RPG-SFX_0.zip          # 80 CC0 RPG SFX, rubberduck
get 100-CC0-SFX_0.zip             # 100 CC0 SFX, rubberduck
get sfx_breaking_and_falling.zip  # 75 CC0 breaking/falling/hit sfx, rubberduck
get water-splash-slime-sfx.zip    # 40 CC0 water/splash/slime SFX, rubberduck
if [ ! -d "$DL/kenney" ]; then    # Kenney Interface Sounds (CC0), Godot mirror by Calinou
	mkdir -p "$DL/kenney"
	curl -sSfL -A "$UA" https://codeload.github.com/Calinou/kenney-interface-sounds/tar.gz/refs/heads/master \
		| tar -xz -C "$DL/kenney" --strip-components=1
fi
RPG=$DL/80-CC0-RPG-SFX_0; SFX=$DL/100-CC0-SFX_0; BFH=$DL/sfx_breaking_and_falling
WAT=$DL/water-splash-slime-sfx; KEN=$DL/kenney/addons/kenney_interface_sounds

# bake <out name> <source> <peak dB> [extra ffmpeg filters]: mono 44.1 kHz OGG, peak set to <peak dB>
bake() {
	local out=$1 src=$2 peak=$3 extra=${4:-anull}
	local tmp=$DL/bake_tmp.wav
	ffmpeg -v error -y -i "$src" -ac 1 -ar 44100 -af "$extra" "$tmp"
	local max; max=$(ffmpeg -hide_banner -i "$tmp" -af volumedetect -f null - 2>&1 | sed -n 's/.*max_volume: \([-0-9.]*\) dB/\1/p')
	ffmpeg -v error -y -i "$tmp" -af "volume=$(echo "$peak - $max" | bc)dB" -c:a libvorbis -q:a 4 "$OUT/sfx/$out.ogg"
	rm -f "$tmp"
}
LOW="asetrate=44100*0.8,aresample=44100"  # a fifth-ish lower: weight for rumbles and gongs
FADE="afade=t=out:st=0.9:d=0.6"

# interface
bake hover_1  "$KEN/tick_002.wav"   -20
bake pick_1   "$KEN/select_001.wav" -12
bake pick_2   "$KEN/select_002.wav" -12
bake cancel_1 "$KEN/back_002.wav"   -14
bake click_1  "$KEN/click_002.wav"  -14
bake undo_1   "$KEN/drop_002.wav"   -12
bake bell_1   "$KEN/bong_001.wav"   -10
# card flight
bake fly_1 "$SFX/paper_01.ogg" -12
bake fly_2 "$SFX/paper_02.ogg" -12
bake fly_3 "$SFX/paper_04.ogg" -12
# card effects
bake chime_1  "$RPG/item_gem_01.ogg" -8
bake chime_2  "$RPG/item_gem_03.ogg" -8
bake chime_3  "$RPG/item_gem_04.ogg" -8
# Wisp: a gem chime, slowed, with a long airy echo
bake wisp_1 "$RPG/item_gem_03.ogg" -10 "asetrate=44100*0.75,aresample=44100,aecho=0.8:0.7:220|440:0.45|0.3,apad=pad_dur=0.6"
bake awaken_1 "$RPG/spell_01.ogg"    -6
bake root_1   "$RPG/item_wood_01.ogg" -8
bake root_2   "$RPG/item_wood_03.ogg" -8
bake rumble_1 "$RPG/stones_03.ogg"               -4 "$LOW"
bake rumble_2 "$BFH/bfh1_rock_breaking_01.ogg"   -4 "$LOW"
bake rumble_3 "$BFH/bfh1_rock_falling_01.ogg"    -4 "$LOW"
# Rockslide: the rock fall, lower, with a long echo down the slope
bake rockslide_1 "$BFH/bfh1_rock_falling_01.ogg" -4 "asetrate=44100*0.65,aresample=44100,aecho=0.8:0.6:180|340:0.4|0.25"
# Cairn's Aftershock: the rock break, lower still, a beat late (the shock travelling), with an echo
bake aftershock_1 "$BFH/bfh1_rock_breaking_01.ogg" -6 "adelay=350,asetrate=44100*0.64,aresample=44100,aecho=0.8:0.5:220:0.35"
bake leaves_1 "$RPG/book_03.ogg" -8
bake leaves_2 "$RPG/book_04.ogg" -8
# Regrow: the leaves, a little brighter, with a soft double echo
bake regrow_1 "$RPG/book_04.ogg" -8 "asetrate=44100*1.12,aresample=44100,aecho=0.6:0.4:80|160:0.3|0.2"
bake water_1  "$WAT/splash_04.ogg" -5
bake water_2  "$WAT/splash_07.ogg" -5
bake water_3  "$WAT/splash_01.ogg" -5
# Mist: our own wind, 2.4 s of pink noise, low-passed, swelling in and out
ffmpeg -v error -y -f lavfi -i "anoisesrc=color=pink:duration=2.4:seed=7:amplitude=0.6" \
	-af "lowpass=f=700,highpass=f=120,tremolo=f=0.7:d=0.5,afade=t=in:d=0.8,afade=t=out:st=1.3:d=1.1" \
	-ar 44100 -ac 1 "$DL/wind.wav"
bake wind_1 "$DL/wind.wav" -9
# Windseed: a breath of the wind, thinned
bake windseed_1 "$DL/wind.wav" -10 "atrim=0:1.8,highpass=f=500,afade=t=in:d=0.4,afade=t=out:st=1.1:d=0.7"
# Dread: the stones, far lower, muffled, with an echo
bake dread_1 "$RPG/stones_03.ogg" -6 "$LOW,asetrate=44100*0.55,aresample=44100,lowpass=f=900,aecho=0.8:0.5:300:0.35"
# Quake: the rock break, far lower and muffled, with a rolling double echo
bake quake_1 "$BFH/bfh1_rock_breaking_01.ogg" -4 "asetrate=44100*0.6,aresample=44100,lowpass=f=1200,aecho=0.8:0.6:250|500:0.4|0.25"
# Squall: the wind, quicker and gusting
bake squall_1 "$DL/wind.wav" -8 "atempo=1.3,highpass=f=300,tremolo=f=3:d=0.6"
# Wellspring: a splash, brighter, welling in echoes
bake wellspring_1 "$WAT/splash_01.ogg" -7 "asetrate=44100*1.2,aresample=44100,aecho=0.6:0.5:120|240:0.35|0.2,apad=pad_dur=0.3"
# hits
bake thud_1  "$BFH/bfh1_wood_hit_02.ogg" -8 "asetrate=44100*0.85,aresample=44100"
bake thud_2  "$BFH/bfh1_hit_02.ogg"      -8 "asetrate=44100*0.85,aresample=44100"
bake leave_1 "$SFX/gong_02.ogg"          -6 "asetrate=44100*0.75,aresample=44100"
# the settlers' turn
bake chop_1  "$RPG/wood_01.ogg" -12
bake chop_2  "$RPG/wood_02.ogg" -12
bake chop_3  "$RPG/wood_03.ogg" -12
bake crack_1 "$BFH/bfh1_wood_breaking_01.ogg" -10
bake crack_2 "$BFH/bfh1_wood_breaking_03.ogg" -10
bake crack_3 "$BFH/bfh1_wood_breaking_04.ogg" -10
# Thicket: branches snapping into thorns, a little lower, a short double echo
bake thicket_1 "$BFH/bfh1_wood_breaking_03.ogg" -8 "asetrate=44100*0.9,aresample=44100,aecho=0.6:0.4:60|130:0.35|0.25,apad=pad_dur=0.2"
bake waves_1 "$WAT/loop_water_01.ogg" -10 "atrim=0:2.2,afade=t=in:d=0.3,afade=t=out:st=1.4:d=0.8"
# Undertow: the same water, much lower, swelling in and drawing away
bake undertow_1 "$WAT/loop_water_01.ogg" -6 "atrim=0:2.2,afade=t=in:d=0.3,afade=t=out:st=1.4:d=0.8,asetrate=44100*0.7,aresample=44100,afade=t=in:d=0.9,afade=t=out:st=2.2:d=0.9"
# game over
bake win_1  "$SFX/bell_03.ogg" -6
bake lose_1 "$SFX/gong_01.ogg" -6 "$LOW,$FADE"
# music: as published (OGG, stereo)
cp "$DL/forest_whisper_theme/Forest Whisper Theme/Forest Whisper.ogg" "$OUT/music/forest_whisper.ogg"
echo "baked $(ls "$OUT/sfx" | wc -l | tr -d ' ') sounds + music into $OUT"
