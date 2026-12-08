extends RefCounted
## Asset catalog: logical names -> imported files. Missing files fail loudly at load time.

const GROUND_SIZE := 512
const GROUND_DIR := "res://assets/textures/ground/"
## Ground layer textures in GROUND_DIR, by layer index (see board_view.gd TERRAIN_LAYER / SURFACE_LAYER).
## grass, dry, sand: CC0 hand-painted set; the rest are baked by tools/paint_ground.gd.
const GROUND_LAYERS := [
	"sand",      # 0 seabed
	"sand",      # 1 sand (beach)
	"grass",     # 2 grass (meadow)
	"grass",     # 3 forest floor (trees cover it, M4)
	"marsh",     # 4 marsh
	"dry",       # 5 dry grass (hills)
	"rock",      # 6 rock; also blended in by relief
	"snow",      # 7 snow; blended in by height
	"dry",       # 8 dirt
	"farmland",  # 9 farmland
	"grass",     # 10 cleared
	"scarred",   # 11 scarred
]

static var _ground: Texture2DArray


## All ground layers as one Texture2DArray (same size, RGBA8, mipmaps). Built once, then cached.
static func ground_array() -> Texture2DArray:
	if _ground:
		return _ground
	var images: Array[Image] = []
	for src in GROUND_LAYERS:
		var tex: Texture2D = load(GROUND_DIR + src + ".png")
		assert(tex != null, "missing ground texture " + src)
		var img := tex.get_image()
		if img.is_compressed():
			img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		img.resize(GROUND_SIZE, GROUND_SIZE, Image.INTERPOLATE_LANCZOS)
		img.generate_mipmaps()
		images.append(img)
	_ground = Texture2DArray.new()
	var err := _ground.create_from_images(images)
	assert(err == OK, "ground texture array failed: %d" % err)
	return _ground


const MODEL_DIR := "res://assets/kaykit/"
static var _models := {}


## A model's meshes merged into one, node transforms baked in, so it fits one MultiMesh. Its material
## takes vertex color as albedo, which carries the MultiMesh per-instance color jitter. Cached.
static func model_mesh(path: String) -> Mesh:
	if _models.has(path):
		return _models[path]
	var scene: PackedScene = load(MODEL_DIR + path + ".gltf")
	assert(scene != null, "missing model " + path)
	var root := scene.instantiate()
	var st := SurfaceTool.new()
	var mat: BaseMaterial3D
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var xf := Transform3D()
		var n: Node = mi
		while n != root:
			xf = n.transform * xf
			n = n.get_parent()
		for s in mi.mesh.get_surface_count():
			st.append_from(mi.mesh, s, xf)
			if mat == null:
				mat = mi.get_active_material(s).duplicate()
	root.free()
	var mesh := st.commit()
	mat.vertex_color_use_as_albedo = true
	mesh.surface_set_material(0, mat)
	_models[path] = mesh
	return mesh
