extends Control
## Portrait accents drawn in local space, leaving the artwork untouched.
var spirit: String
var clock := 0.0
var tint: Color

func _init(id: String) -> void:
	spirit = id
	tint = Color({"moss":"dbf88a","tide":"8eeaff","cairn":"ffb65a",
		"ember":"ff994d", "gale":"bcfaff", "mycelia":"ffb2ed"}[id])
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	clip_contents = true

func _process(dt: float) -> void:
	if is_visible_in_tree():
		clock += dt
		queue_redraw()

func _draw() -> void:
	if size.y < 1:
		return
	var center := size * Vector2(0.5,0.54)
	var radius := size.y * 0.38
	for k in 3:
		var angle := k*TAU/3 + clock*0.14
		draw_arc(center, radius, angle, angle + 1.75, 45, Color(tint,0.37), 1.2,true)
		draw_circle(center + Vector2.from_angle(angle)*radius,2.2,tint)
	for i in 30:
		var t := clock * (0.35 + 0.09*(i%5)) + i*2.46
		var p := Vector2(size.x * fmod(0.618*i,1.0) + 9*sin(t), fposmod(61*i - clock*(7+i%9),size.y))
		var c := Color(tint, (0.45+0.36*sin(t))*sin(PI*p.y/size.y))
		match spirit:
			"tide":
				draw_arc(p, 1.7+i%4, 0, TAU, 12, c, 1.1, true)
			"gale":
				draw_line(p, p + Vector2(8 + i%5, -2), c, 1.3, true)
			"ember":
				draw_line(p, p + Vector2(-2, 4 + i%6), c, 2, true)
			"cairn":
				draw_line(p, p + Vector2(1,4+i%5), c, 1.6, true)
			"moss", "mycelia":
				draw_circle(p, 5, Color(tint,c.a*0.18))
				draw_circle(p, 1.9, c)
