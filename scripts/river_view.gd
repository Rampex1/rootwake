extends MeshInstance3D
## River ribbons: one mesh for all rivers, laid on terrain_mesh.rivers (y = water level).
## UV.x across the river (0..1), UV.y = distance downstream, for the flow shader.

const WIDTH_SOURCE := 0.13  # water half-width at the source
const WIDTH_MOUTH := 0.26   # ... at the end of the path


func _init() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/river.gdshader")
	material_override = mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func build(lines: Array[PackedVector3Array]) -> void:
	if lines.is_empty():
		mesh = null
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for line in lines:
		var dist := 0.0
		var prev: Array = []
		for i in line.size():
			var tng := line[mini(i + 1, line.size() - 1)] - line[maxi(i - 1, 0)]
			tng.y = 0.0
			tng = tng.normalized()
			var f := float(i) / (line.size() - 1)
			var w := lerpf(WIDTH_SOURCE, WIDTH_MOUTH, f) * lerpf(0.3, 1.0, smoothstep(0.0, 0.2, f))  # starts as a thin stream
			var side := Vector3(-tng.z, 0.0, tng.x) * w
			if i > 0:
				dist += line[i].distance_to(line[i - 1])
			var cur := [line[i] + side, line[i] - side, dist]
			if i > 0:
				for v in [[prev[0], 0.0, prev[2]], [cur[1], 1.0, dist], [prev[1], 1.0, prev[2]],
						[prev[0], 0.0, prev[2]], [cur[0], 0.0, dist], [cur[1], 1.0, dist]]:
					st.set_uv(Vector2(v[1], v[2]))
					st.add_vertex(v[0])
			prev = cur
	mesh = st.commit()
