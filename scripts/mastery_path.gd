extends Control
## A constellation of ten selectable rewards. Buttons keep native focus and input.
signal inspected(rank: int)
var reached := 1
var viewed := 1
var nodes := []
var accent := Color("edce8b")
var elapsed := 0.0

func build(menu, rank: int, titles: Array, tone: Color) -> void:
	reached = rank
	accent = tone
	custom_minimum_size = Vector2(1330, 170)
	set_process(not menu.reduced)
	for index in 10:
		var n := index + 1
		var b := Button.new()
		b.flat = true
		b.size = Vector2(130, 122)
		b.position = point(n) - Vector2(65, 39)
		b.accessibility_name = "Rank %d, %s, %s" % [n, titles[index], "earned" if n <= reached else "locked"]
		b.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		for state in ["normal","hover","pressed"]:
			b.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		b.pressed.connect(func(): menu.cue.emit("pick"); select(n))
		b.focus_entered.connect(func(): select(n))
		b.mouse_entered.connect(func(): menu.cue.emit("hover"))
		add_child(b)
		var number: Label = menu._text(str(n), menu._serif_bold, 22, Color.WHITE)
		var caption: Label = menu._text(titles[index], menu._serif_bold, 16, Color.WHITE)
		for label in [number, caption]:
			label.custom_minimum_size.x = 130
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			label.mouse_filter = MOUSE_FILTER_IGNORE
			b.add_child(label)
		number.position.y = 23
		caption.position.y = 80
		nodes.append([number, caption])

func point(n: int) -> Vector2:
	return Vector2(68 + (n-1)*132, 68 + sin((n-1)*1.14)*19)

func select(n: int) -> void:
	viewed = n
	for i in nodes.size():
		for label in nodes[i]:
			label.add_theme_color_override("font_color", Color("fff3c2") if i+1 == n else (accent if i < reached else Color("b8c9cb")))
	queue_redraw()
	inspected.emit(n)

func _process(dt: float) -> void:
	if is_visible_in_tree():
		elapsed += dt
		queue_redraw()

func _draw() -> void:
	for n in range(1,10):
		var a := point(n)
		var b := point(n+1)
		draw_line(a,b,accent if n < reached else Color("637e77"),2,true)
		draw_circle(a.lerp(b,0.5),3,Color("e7be76"))
	for n in range(1,11):
		var p := point(n)
		var tone := accent if n <= reached else Color("79958f")
		if n == viewed:
			tone = Color("f7d18a")
			for radius in range(45,28,-3):
				draw_circle(p,radius,Color(tone,0.045 + 0.015*sin(elapsed*3)))
			for k in 4:
				var angle := k*PI/2 + elapsed*0.28
				draw_arc(p,34,angle,angle+0.95,18,tone,1.6,true)
		draw_circle(p,26,Color("0a211f"))
		draw_arc(p,26,0,TAU,56,tone,2,true)
		if n <= reached:
			draw_circle(p,22,Color(accent,0.18))
			draw_arc(p,22,0,TAU,56,accent,1,true)
