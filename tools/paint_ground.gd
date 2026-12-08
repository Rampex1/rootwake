extends SceneTree
## Bakes the ground layers the free CC0 set lacks (decision Q1 → C: paint them procedurally).
##   godot --headless --path . --script res://tools/paint_ground.gd && godot --headless --import
## Each layer: a tileable height field, bevel-shaded with light from the top-left like the
## hand-painted set, times a color ramp. Fixed seeds, so the output is reproducible.

const N := 512
const OUT := "res://assets/textures/ground/"
const LAYERS := ["rock", "snow", "marsh", "farmland", "scarred"]


func _init() -> void:
	for layer in LAYERS:
		var t := Time.get_ticks_msec()
		var img: Image = call("_" + layer)
		img.save_png(ProjectSettings.globalize_path(OUT + layer + ".png"))
		print("painted %s (%d ms)" % [layer, Time.get_ticks_msec() - t])
	quit()


func _rock() -> Image:
	var v := _voronoi(5, 11)
	var f1: PackedFloat32Array = v[0]
	var f2: PackedFloat32Array = v[1]
	var id: PackedFloat32Array = v[2]
	var fine := _noise(0.05, 12)
	var crag := _noise(0.02, 13)
	var h := _zeros()
	for i in N * N:  # craggy boulders, not paving: big uneven cells with lumpy tops
		h[i] = smoothstep(0.0, 0.35, f2[i] - f1[i]) * (0.6 + 0.4 * id[i]) + 0.45 * crag[i] + 0.06 * fine[i]
	var out := PackedByteArray()
	for i in N * N:
		var c := Color("7d766a").lerp(Color("a8a092"), 0.5 * id[i] + 0.5 * crag[i]).lerp(Color("655f55"), 0.35 * fine[i])
		c = c.lerp(Color("3d3832"), 0.7 * (1.0 - smoothstep(0.0, 0.06, f2[i] - f1[i])))
		_put(out, c * _shade(h, i, 4.0))
	return _image(out)


func _snow() -> Image:
	var lo := _noise(0.007, 21)
	var mid := _noise(0.022, 22)
	var h := _zeros()
	for i in N * N:
		h[i] = 0.85 * lo[i] + 0.15 * mid[i]
	var out := PackedByteArray()
	for i in N * N:
		var s := _shade(h, i, 9.0)
		var c := Color("f3f5f7")
		c = c.lerp(Color("b9c8de"), clampf((1.0 - s) * 1.6, 0.0, 0.55)) if s < 1.0 else c.lightened((s - 1.0) * 0.5)
		_put(out, c)
	return _image(out)


func _marsh() -> Image:
	var grass := _load("grass")
	var wet := _noise(0.011, 31)
	var mid := _noise(0.03, 32)
	var reed := _noise(0.18, 33)
	var h := _zeros()
	for i in N * N:
		h[i] = 1.0 - smoothstep(0.62, 0.7, wet[i])
	var out := PackedByteArray()
	for i in N * N:
		var pool := smoothstep(0.64, 0.68, wet[i])
		var bank := smoothstep(0.56, 0.64, wet[i]) - pool
		var c := grass.get_pixel(i % N, i / N) * Color(0.8, 0.72, 0.38) + Color(0.14, 0.12, 0.03)
		c = c.lerp(Color("6a6440"), bank * 0.8)
		if reed[i] > 0.72 and pool < 0.5:
			c = c.lerp(Color("3d5024"), 0.75)
		c = c.lerp(Color("355650").lerp(Color("5d8078"), mid[i]), pool)
		_put(out, c * _shade(h, i, 3.0))
	return _image(out)


## 2×2 patchwork fields; furrows alternate direction, each patch its own crop.
func _farmland() -> Image:
	const P := 256
	const CROPS := ["d6b45a", "88a846", "b48a58", "c9a04e"]
	var wob := _noise(0.02, 41)
	var fine := _noise(0.12, 42)
	var h := _zeros()
	for i in N * N:
		var x := i % N
		var y := i / N
		var across: int = y if (x / P + y / P) % 2 == 0 else x
		h[i] = 0.5 + 0.5 * sin(TAU * (across + 4.0 * (wob[i] - 0.5)) * 11.0 / P)
	var out := PackedByteArray()
	for i in N * N:
		var x := i % N
		var y := i / N
		var crop := Color(CROPS[x / P + 2 * (y / P)])
		var c := Color("7c5733").lerp(crop, smoothstep(0.15, 0.75, h[i])).lerp(Color("6b4c2e"), 0.25 * fine[i])
		var edge := mini(mini(x % P, P - 1 - x % P), mini(y % P, P - 1 - y % P))
		c = c.lerp(Color("4c6a2c"), 1.0 - smoothstep(2.0, 6.0, edge))
		_put(out, c * _shade(h, i, 1.4))
	return _image(out)


## Burnt, ash-streaked version of the dry ground.
func _scarred() -> Image:
	var dry := _load("dry")
	var ash := _noise(0.015, 51)
	var out := PackedByteArray()
	for i in N * N:
		var c := dry.get_pixel(i % N, i / N)
		var l := c.get_luminance()
		c = c.lerp(Color(l, l, l), 0.65) * 0.55
		_put(out, c.lerp(Color("2a2622"), 0.7 * smoothstep(0.5, 0.8, ash[i])))
	return _image(out)


# --- helpers ---

## Light from the top-left: lit where the height rises toward the bottom-right. Wraps (tileable).
func _shade(h: PackedFloat32Array, i: int, strength: float) -> float:
	var x := i % N
	var y := i / N
	var a := h[posmod(y - 1, N) * N + posmod(x - 1, N)]
	var b := h[posmod(y + 1, N) * N + posmod(x + 1, N)]
	return clampf(1.0 + strength * (b - a), 0.6, 1.4)


## Tileable smooth noise in [0, 1]. freq is in cycles per pixel.
func _noise(freq: float, seed: int) -> PackedFloat32Array:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.seed = seed
	var img := n.get_seamless_image(N, N, false, false, 0.1, true)
	img.convert(Image.FORMAT_L8)
	var b := img.get_data()
	var f := _zeros()
	for i in N * N:
		f[i] = b[i] / 255.0
	return f


## Tileable Voronoi on a g×g jittered grid: [F1, F2, cell value in 0..1], distances in cell units.
func _voronoi(g: int, seed: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var pts := PackedVector2Array()
	var ids := PackedFloat32Array()
	for k in g * g:
		pts.append(Vector2(rng.randf(), rng.randf()))
		ids.append(rng.randf())
	var f1 := _zeros()
	var f2 := _zeros()
	var id := _zeros()
	var cs := float(N) / g
	for i in N * N:
		var p := Vector2(float(i % N), float(i / N)) / cs
		var cx := int(p.x)
		var cy := int(p.y)
		var d1 := 9.0
		var d2 := 9.0
		for oy in range(-1, 2):
			for ox in range(-1, 2):
				var k := posmod(cy + oy, g) * g + posmod(cx + ox, g)
				var d := p.distance_to(pts[k] + Vector2(cx + ox, cy + oy))
				if d < d1:
					d2 = d1
					d1 = d
					id[i] = ids[k]
				elif d < d2:
					d2 = d
		f1[i] = d1
		f2[i] = d2
	return [f1, f2, id]


func _load(layer: String) -> Image:
	var img := Image.load_from_file(ProjectSettings.globalize_path(OUT + layer + ".png"))
	img.convert(Image.FORMAT_RGB8)
	img.resize(N, N, Image.INTERPOLATE_LANCZOS)
	return img


func _zeros() -> PackedFloat32Array:
	var f := PackedFloat32Array()
	f.resize(N * N)
	return f


func _put(out: PackedByteArray, c: Color) -> void:
	out.append(clampi(int(c.r * 255.0), 0, 255))
	out.append(clampi(int(c.g * 255.0), 0, 255))
	out.append(clampi(int(c.b * 255.0), 0, 255))


func _image(data: PackedByteArray) -> Image:
	return Image.create_from_data(N, N, false, Image.FORMAT_RGB8, data)
