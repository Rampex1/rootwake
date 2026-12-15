extends Control
## Decorative layer. All coordinates are in the stretched game's design space.
const BRASS := Color("d9bd80")
var home := false
var still := false
var lift := 0.0  # the title seal rises with the title when Continue shows
var clock := 0.0
var dawn: ShaderMaterial
var scene := TextureRect.new()

func _init(on_home := false) -> void:
	home = on_home
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var wash := GradientTexture2D.new()
	wash.gradient = Gradient.new()
	wash.width = 512
	wash.height = 16
	if not home:
		wash.fill = GradientTexture2D.FILL_RADIAL
		wash.fill_from = Vector2(0.5, 0.35)
		wash.fill_to = Vector2(1, 0.85)
		wash.height = 256
		wash.gradient.colors = PackedColorArray([Color("183b34fd"), Color("061615ff")])
	var bg := TextureRect.new()
	bg.texture = wash
	if home:
		dawn = ShaderMaterial.new()
		dawn.shader = preload("res://shaders/dawn.gdshader")
		bg.material = dawn
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.mouse_filter = MOUSE_FILTER_IGNORE
	bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	bg.show_behind_parent = true
	add_child(bg)
	resized.connect(queue_redraw)
	if not home:
		scene.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		scene.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		scene.mouse_filter = MOUSE_FILTER_IGNORE
		scene.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		scene.show_behind_parent = true
		add_child(scene)
		move_child(scene, 0)
		wash.gradient.colors = PackedColorArray([Color("08221ff6"), Color("061613b5")])
		landscape("cairn")
	else:
		scene.free()
	set_process(home)

static func portrait(id: String) -> Texture2D:
	var folder := "awakening_spirits" if id in ["ember", "gale", "mycelia"] else "spirits"
	return load("res://assets/%s/%s.png" % [folder, id])

func landscape(id: String) -> void:
	scene.texture = portrait(id)

func _process(delta: float) -> void:
	if not home or still or not is_visible_in_tree():
		return
	clock += delta
	dawn.set_shader_parameter("clock", clock)
	queue_redraw()

func _diamond(p: Vector2, radius: float, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([p + Vector2.UP * radius, p + Vector2.RIGHT * radius * 0.65,
		p + Vector2.DOWN * radius, p + Vector2.LEFT * radius * 0.65]), color)

func _draw() -> void:
	if not home:
		# Contour lines around the margins of the island chart.
		for side in [0, 1]:
			for ring in 13:
				var points := PackedVector2Array()
				for n in 81:
					var y := n / 80.0 * size.y
					var x := ring * 14.0 + 28 * sin(y * 0.012 + ring * 0.16) + 8 * cos(y * 0.039)
					points.append(Vector2(x if side == 0 else size.x - x, y))
				draw_polyline(points, Color("84b69b16"), 1.0, true)
	else:
		_skyline()
		for i in 54:
			var phase := i * 2.4 + clock * 0.39
			var p := Vector2(size.x * (0.36 + 0.62 * fmod(i * 0.618, 1.0)) + sin(phase) * 17,
				fposmod(i * 137.0 - clock * (5 + i % 8), size.y))
			var c := Color("ffdd89")
			c.a = 0.34 + 0.31 * sin(phase)
			draw_circle(p, 5, Color(c, c.a * 0.14))
			draw_circle(p, 1.6, c)
		# Sun, branches and mirrored roots form the title seal.
		var center := Vector2(338, size.y / 2 - 337 - lift)
		draw_arc(center, 36, 0, TAU, 72, Color(BRASS, 0.65), 1.3, true)
		draw_circle(center + Vector2(0, -20), 5, BRASS)
		draw_line(center + Vector2(0,-9), center + Vector2(0,24), BRASS, 2, true)
		for direction in [-1, 1]:
			for n in 3:
				var joint := center + Vector2(0, 3 + n * 6)
				var tip := joint + Vector2(direction * (11 + 6 * n), -14)
				draw_line(joint, tip, BRASS, 2, true)
				_diamond(tip, 4, BRASS)
				draw_line(center + Vector2(0, 13 + 4*n), center + Vector2(direction * (21 - 7*n), 25), BRASS, 1.5, true)
			draw_line(center + Vector2(direction*50,0), center + Vector2(direction*166,0), Color(BRASS,0.6), 1)
			_diamond(center + Vector2(direction * 166, 0), 5, BRASS)
	if home:
		return
	draw_rect(Rect2(Vector2(20,20), size - Vector2(40,40)), Color(BRASS,0.4), false, 1)
	for x in [20, size.x - 20]:
		for y in [20, size.y - 20]:
			_diamond(Vector2(x,y), 7, BRASS)

func _skyline() -> void:
	var sun := size * Vector2(0.677,0.167)
	var radius := size.y * 0.084
	var ink := Color("ffe4a7b5")
	draw_arc(sun, radius, 0, TAU, 128, ink, 1.0, true)
	for j in 48:
		var dir := Vector2.from_angle(j*TAU/48.)
		var length := 12.0 if j%6 == 0 else 4.0
		draw_line(sun+dir*(radius+4), sun+dir*(radius+4+length), ink, 1.1,true)
	# A loose V of birds crosses the distant sun.
	for i in 7:
		var side := -1 if i%2 == 0 else 1
		var step := ceilf(i*0.5)
		var p := Vector2(fposmod(size.x*0.59 + clock*27.0,size.x+320.) - step*33, size.y*0.19+side*step*13+sin(clock+i)*3)
		var wing := 3.0 + 2.8*cos(clock*3.2+i)
		for signum in [-1,1]:
			draw_polyline(PackedVector2Array([p,p+Vector2(signum*4,-wing),p+Vector2(signum*8,-wing+1.8)]),Color("242c36bc"),1.6,true)
