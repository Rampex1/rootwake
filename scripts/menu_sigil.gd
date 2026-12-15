extends Control
## Small line illustrations for paths, medals and mastery rewards.
var subject: String
var ink: Color

func _init(id: String, tone := Color("e7c588")) -> void:
	subject = id
	ink = tone
	mouse_filter = MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(44,44)
	resized.connect(queue_redraw)

func _stroke(points: Array) -> void:
	draw_polyline(PackedVector2Array(points), ink, 1.65, true)

func _draw() -> void:
	draw_set_transform(size / 2, 0, Vector2.ONE * minf(size.x, size.y) / 48.0)
	draw_arc(Vector2.ZERO, 21, 0, TAU, 72, Color(ink,0.48), 0.8, true)
	match subject:
		"Classic":
			_stroke([Vector2(-15,7),Vector2(-6,-5),Vector2(-3,-1),Vector2(3,-10),Vector2(15,7),Vector2(-15,7)])
			_stroke([Vector2(-8,11),Vector2(8,11)])
			draw_circle(Vector2(-8,-10), 2.4, ink)
		"Awakening":
			for i in 8:
				var ray := Vector2.UP.rotated(i * TAU / 8)
				draw_line(ray * 9, ray * (16 if i % 2 == 0 else 12), ink, 1.5, true)
			draw_arc(Vector2.ZERO, 6, 0, TAU, 32, ink, 1.5, true)
		"Expedition":
			_stroke([Vector2(-14,5),Vector2(14,5),Vector2(8,11),Vector2(-7,11),Vector2(-14,5)])
			_stroke([Vector2(0,4),Vector2(0,-14),Vector2(10,1),Vector2(0,1)])
			_stroke([Vector2(-4,-8),Vector2(-11,1),Vector2(-4,1)])
		"Continue":
			draw_arc(Vector2.ZERO, 12, -2.6, 2.5, 48, ink, 1.6, true)
			_stroke([Vector2(-10,-13),Vector2(-11,-5),Vector2(-3,-6)])
			_stroke([Vector2(0,-7),Vector2(0,0),Vector2(5,3)])
		"ember":
			_stroke([Vector2(0,-16),Vector2(3,-4),Vector2(8,-7),Vector2(11,4),Vector2(6,12),Vector2(0,15),Vector2(-7,12),Vector2(-11,4),Vector2(-8,-4),Vector2(-6,0),Vector2(0,-16)])
			_stroke([Vector2(-5,11),Vector2(0,0),Vector2(5,11)])
		"gale":
			for i in 3:
				var end := Vector2(7 if i == 1 else 2, (i - 1) * 9)
				draw_line(Vector2(-13,end.y),end,ink,1.6,true)
				draw_arc(end + Vector2.UP * 3, 3, -PI, PI/2, 24, ink, 1.6, true)
		"mycelia":
			_stroke([Vector2(-14,0),Vector2(-10,-9),Vector2(0,-14),Vector2(10,-9),Vector2(14,0),Vector2(-14,0)])
			for i in range(-2,3):
				_stroke([Vector2(i*5,0),Vector2(i,5),Vector2(i*2,11),Vector2(i*5,14-abs(i)*2)])
		"Energy":
			_stroke([Vector2(4,-16), Vector2(-10,2), Vector2(-2,2), Vector2(-4,16), Vector2(10,-3), Vector2(2,-3), Vector2(4,-16)])
		"Growth":
			_stroke([Vector2(-10,13), Vector2(7,-6)])
			_stroke([Vector2(-6,8), Vector2(-10,0), Vector2(-5,-8), Vector2(12,-13), Vector2(9,2), Vector2(2,9), Vector2(-6,8)])
		"Water":
			_stroke([Vector2(0,-15), Vector2(-10,1), Vector2(-9,8), Vector2(-4,13), Vector2(4,13), Vector2(9,8), Vector2(10,1), Vector2(0,-15)])
			draw_arc(Vector2(0,3), 6, 1.6, 3.2, 18, ink, 1.5, true)
		"Impact":
			for n in 4:
				var ray := Vector2.UP.rotated(n * PI/2)
				var side := ray.orthogonal()
				_stroke([ray*5 - side*5, ray*16, ray*5 + side*5])
			draw_circle(Vector2.ZERO, 2.8, ink)
		"Support":
			_stroke([Vector2(0,-14), Vector2(-12,-8), Vector2(-10,5), Vector2(0,15), Vector2(10,5), Vector2(12,-8), Vector2(0,-14)])
			draw_line(Vector2(0,-7), Vector2(0,6), ink, 2, true)
			draw_line(Vector2(-6,0), Vector2(6,0), ink, 2, true)
