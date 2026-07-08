extends Node3D
# class_name Anchor3D  # 已注释：与正式脚本 class_name 冲突
## 程序化生成的 3D 锚，造型参考 anchor_emblem.svg
## 由顶环、横杆、竖杆、中心环、双臂曲线与倒钩组成
## 材质：略锈蚀的金属（暗铁色 + 局部锈迹橙褐色）

@export var main_color: Color = Color(0.18, 0.17, 0.18, 1.0)
@export var rust_color: Color = Color(0.45, 0.28, 0.16, 1.0)
@export var gold_color: Color = Color(0.72, 0.55, 0.20, 1.0)
@export var scale_factor: float = 1.0

var _root: Node3D


func _ready() -> void:
	_build()


func _build() -> void:
	for child in get_children():
		child.queue_free()
	_root = Node3D.new()
	_root.scale = Vector3.ONE * scale_factor
	add_child(_root)

	var mat := _rusted_metal_material(main_color, rust_color, 0.65, 0.55)
	var rust_mat := _rusted_metal_material(rust_color, rust_color, 0.85, 0.25)
	var gold_mat := StandardMaterial3D.new()
	gold_mat.albedo_color = gold_color
	gold_mat.roughness = 0.4
	gold_mat.metallic = 0.7

	# 顶环：Torus 模拟 SVG 的圆环 + 中心圆点
	var top_ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.45
	torus.outer_radius = 0.62
	torus.ring_segments = 32
	torus.rings = 16
	top_ring.mesh = torus
	top_ring.material_override = mat
	top_ring.transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 2.55, 0.0))
	_root.add_child(top_ring)

	var top_dot := MeshInstance3D.new()
	var dot_mesh := SphereMesh.new()
	dot_mesh.radius = 0.18
	dot_mesh.height = 0.36
	top_dot.mesh = dot_mesh
	top_dot.material_override = mat
	top_dot.transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 2.55, 0.0))
	_root.add_child(top_dot)

	# 横杆：水平圆柱 + 两端球
	var stock := MeshInstance3D.new()
	var stock_mesh := CylinderMesh.new()
	stock_mesh.top_radius = 0.13
	stock_mesh.bottom_radius = 0.13
	stock_mesh.height = 1.9
	stock.mesh = stock_mesh
	stock.material_override = mat
	stock.rotate_z(PI / 2.0)
	stock.position = Vector3(0.0, 2.05, 0.0)
	_root.add_child(stock)

	_add_sphere(Vector3(-0.95, 2.05, 0.0), 0.16, mat)
	_add_sphere(Vector3(0.95, 2.05, 0.0), 0.16, mat)

	# 竖杆：长圆柱
	var shank := MeshInstance3D.new()
	var shank_mesh := CylinderMesh.new()
	shank_mesh.top_radius = 0.13
	shank_mesh.bottom_radius = 0.13
	shank_mesh.height = 2.6
	shank.mesh = shank_mesh
	shank.material_override = mat
	shank.position = Vector3(0.0, 1.1, 0.0)
	_root.add_child(shank)

	# 中心环
	var center_ring := MeshInstance3D.new()
	var center_torus := TorusMesh.new()
	center_torus.inner_radius = 0.13
	center_torus.outer_radius = 0.26
	center_torus.ring_segments = 24
	center_torus.rings = 12
	center_ring.mesh = center_torus
	center_ring.material_override = mat
	center_ring.position = Vector3(0.0, 1.1, 0.0)
	_root.add_child(center_ring)

	# 左右双臂：用 PathFollow3D + CSGPolygon 沿贝塞尔曲线挤出
	_add_arm(mat, true)
	_add_arm(mat, false)

	# 左右倒钩：三角形锥体（锈迹更重）
	_add_fluke(Vector3(-1.05, 0.55, 0.0), rust_mat, true)
	_add_fluke(Vector3(1.05, 0.55, 0.0), rust_mat, false)

	# 底座金圈点缀
	var base_ring := MeshInstance3D.new()
	var base_torus := TorusMesh.new()
	base_torus.inner_radius = 0.18
	base_torus.outer_radius = 0.28
	base_torus.ring_segments = 28
	base_torus.rings = 10
	base_ring.mesh = base_torus
	base_ring.material_override = gold_mat
	base_ring.position = Vector3(0.0, -0.2, 0.0)
	_root.add_child(base_ring)


func _add_sphere(pos: Vector3, radius: float, mat: Material) -> void:
	var sphere := MeshInstance3D.new()
	var m := SphereMesh.new()
	m.radius = radius
	m.height = radius * 2.0
	sphere.mesh = m
	sphere.material_override = mat
	sphere.position = pos
	_root.add_child(sphere)


func _add_arm(mat: Material, mirror: bool) -> void:
	# 用一系列小圆柱段近似平滑曲线
	var dir_sign := -1.0 if mirror else 1.0
	var pts := _arm_curve_points(dir_sign)
	var seg_count := pts.size() - 1
	for i in range(seg_count):
		var a := pts[i]
		var b := pts[i + 1]
		var mid2 := (a + b) * 0.5
		var dir2 := (b - a).normalized()
		var seg_len := a.distance_to(b)
		var seg := MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.12
		mesh.bottom_radius = 0.12
		mesh.height = seg_len
		seg.mesh = mesh
		seg.material_override = mat
		# Vector2 (x, y) → Vector3 (x, y, 0)
		var mid3 := Vector3(mid2.x, mid2.y, 0.0)
		var dir3 := Vector3(dir2.x, dir2.y, 0.0)
		seg.position = mid3
		_root.add_child(seg)
		# 让圆柱沿 dir 方向（必须先加入场景树）
		seg.look_at(mid3 + dir3, Vector3.UP)
		seg.rotate_x(PI / 2.0)


func _arm_curve_points(dir_sign: float) -> PackedVector2Array:
	# 在 XY 平面（X 水平，Y 垂直）中模拟 SVG 的三次贝塞尔
	var out: PackedVector2Array = []
	var steps := 14
	# SVG 路径近似：从 (0, -0.2) 经曲线到 (±1.05, 0.55)
	var p0 := Vector2(0.0, -0.2)
	var p1 := Vector2(0.0, 0.5)
	var p2 := Vector2(dir_sign * 0.55, 0.65)
	var p3 := Vector2(dir_sign * 1.05, 0.55)
	for i in range(steps + 1):
		var t := float(i) / float(steps)
		var pt := _cubic_bezier(p0, p1, p2, p3, t)
		out.append(pt)
	return out


func _cubic_bezier(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var u := 1.0 - t
	return p0 * u * u * u + p1 * 3.0 * u * u * t + p2 * 3.0 * u * t * t + p3 * t * t * t


func _add_fluke(pos: Vector3, mat: Material, mirror: bool) -> void:
	# 倒钩：扁平菱形锥
	var mesh := MeshInstance3D.new()
	var arr := ArrayMesh.new()
	var arrays := []
	arrays.resize(ArrayMesh.ARRAY_MAX)
	var dir_sign := -1.0 if mirror else 1.0
	# 三角形：尖端向外上，底两端向下
	var tip := Vector3(dir_sign * 0.35, 0.25, 0.0)
	var base_top := Vector3(0.0, 0.05, 0.0)
	var base_bot := Vector3(0.0, -0.15, 0.0)
	# 让三角形垂直于 Y 轴方向略有厚度——用 ArrayMesh 构造一个三角棱柱
	var verts := PackedVector3Array([
		tip + Vector3.FORWARD * 0.06,
		base_top + Vector3.FORWARD * 0.06,
		base_bot + Vector3.FORWARD * 0.06,
		tip + Vector3.BACK * 0.06,
		base_bot + Vector3.BACK * 0.06,
		base_top + Vector3.BACK * 0.06,
	])
	var idx := PackedInt32Array([
		0, 1, 2,
		3, 4, 5,
		0, 3, 5,
		0, 5, 1,
		1, 5, 4,
		1, 4, 2,
		2, 4, 3,
		2, 3, 0,
	])
	arrays[ArrayMesh.ARRAY_VERTEX] = verts
	arrays[ArrayMesh.ARRAY_INDEX] = idx
	arr.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.mesh = arr
	mesh.material_override = mat
	mesh.position = pos
	_root.add_child(mesh)


## 略锈蚀的金属材质：基色 + 锈色通过 noise mask 局部叠加
## StandardMaterial3D 的 detail 层：detail_map 为锈色纯色，detail_mask 为噪声控制范围
func _rusted_metal_material(base: Color, rust: Color, rough: float, metallic: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = base
	mat.roughness = rough
	mat.metallic = metallic
	mat.metallic_specular = 0.5

	# 噪声纹理：cellular 风格形成斑块状锈迹分布
	var rust_noise := FastNoiseLite.new()
	rust_noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	rust_noise.frequency = 0.08
	rust_noise.fractal_octaves = 3
	rust_noise.seed = 42
	var rust_tex := NoiseTexture2D.new()
	rust_tex.width = 256
	rust_tex.height = 256
	rust_tex.noise = rust_noise
	rust_tex.seamless = true

	# detail 层：用纯锈色 + 噪声 mask 把锈色叠加到基色上
	mat.detail_map = _solid_color_texture(rust, 64)
	mat.detail_mask = rust_tex
	mat.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	mat.detail_use_albedo = true
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	return mat


func _solid_color_texture(color: Color, size: int) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return ImageTexture.create_from_image(img)
