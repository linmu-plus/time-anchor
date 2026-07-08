extends Node3D
# class_name Clock3D  # 已注释：与正式脚本 class_name 冲突
## 程序化生成的 3D 时钟：圆形表盘 + 12 刻度 + 时分秒指针
## 时钟水平放置（表盘朝上 +Y），指针绕 Y 轴旋转
## 时针分针平滑走动（含子单位分量），无需对齐分钟格子

@export var face_color: Color = Color(0.06, 0.1, 0.2, 1.0)
@export var ring_color: Color = Color(0.42, 0.71, 1.0, 1.0)
@export var tick_color: Color = Color(0.93, 0.96, 1.0, 1.0)
@export var hand_hour_color: Color = Color(0.95, 0.97, 1.0, 1.0)
@export var hand_minute_color: Color = Color(0.55, 0.79, 1.0, 1.0)
@export var hand_second_color: Color = Color(0.95, 0.62, 0.18, 1.0)
@export var radius: float = 1.4

var _hour_hand: Node3D
var _minute_hand: Node3D
var _second_hand: Node3D


func _ready() -> void:
	_build()
	set_process(true)


func _build() -> void:
	for child in get_children():
		child.queue_free()

	# 表盘背板：CylinderMesh 默认沿 Y 轴 → 不旋转即为水平圆盘
	var face := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = radius
	cylinder.bottom_radius = radius
	cylinder.height = 0.08
	face.mesh = cylinder
	face.material_override = _mat(face_color, 0.6, 0.1)
	add_child(face)

	# 外圈：Torus 默认在 XZ 平面（轴沿 Y）→ 已水平
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = radius - 0.06
	torus.outer_radius = radius
	torus.ring_segments = 64
	torus.rings = 12
	ring.mesh = torus
	ring.material_override = _mat(ring_color, 0.35, 0.7)
	ring.position = Vector3(0.0, 0.05, 0.0)
	add_child(ring)

	# 12 刻度：在 XZ 平面排布（Y 是向上），顶部 y=0.06
	for i in range(12):
		# 12 点方向是 -Z（指向相机前方），顺时针递增
		var angle := i * TAU / 12.0 - PI / 2.0
		var major := (i % 3 == 0)
		var tick := MeshInstance3D.new()
		var box := BoxMesh.new()
		var w := 0.06 if major else 0.03
		var h := 0.22 if major else 0.14
		box.size = Vector3(w, 0.04, h)
		tick.mesh = box
		tick.material_override = _mat(tick_color, 0.5, 0.1)
		var r := radius - 0.18
		tick.position = Vector3(cos(angle) * r, 0.06, sin(angle) * r)
		# 让刻度长边沿径向：绕 Y 旋转
		tick.rotation = Vector3(0.0, -angle - PI / 2.0, 0.0)
		add_child(tick)

	# 中心轴：圆柱沿 Y 轴（默认），略凸起
	var center := MeshInstance3D.new()
	var center_mesh := CylinderMesh.new()
	center_mesh.top_radius = 0.1
	center_mesh.bottom_radius = 0.1
	center_mesh.height = 0.16
	center.mesh = center_mesh
	center.material_override = _mat(hand_second_color, 0.4, 0.7)
	center.position = Vector3(0.0, 0.08, 0.0)
	add_child(center)

	# 三个指针（pivot 绕 Y 旋转）
	_hour_hand = _make_hand(0.55, 0.07, hand_hour_color, 0.10)
	add_child(_hour_hand)
	_minute_hand = _make_hand(0.85, 0.05, hand_minute_color, 0.13)
	add_child(_minute_hand)
	_second_hand = _make_hand(1.0, 0.02, hand_second_color, 0.16)
	add_child(_second_hand)


func _make_hand(length: float, width: float, color: Color, y_off: float) -> Node3D:
	# 指针自身：盒子沿 +Z 方向延伸（长度 = length），底部在原点
	var hand := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(width, 0.02, length)
	hand.mesh = box
	hand.material_override = _mat(color, 0.4, 0.3)
	hand.position = Vector3(0.0, y_off, length * 0.5)
	# pivot 绕 Y 旋转，初始指针指向 -Z（12 点方向）
	var pivot := Node3D.new()
	pivot.add_child(hand)
	return pivot


func _mat(color: Color, rough: float, metallic: float) -> Material:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = rough
	mat.metallic = metallic
	return mat


func _process(_delta: float) -> void:
	var t := Time.get_time_dict_from_system()
	var sec := float(t.second) + fmod(Time.get_ticks_msec(), 1000) / 1000.0
	var min_ := float(t.minute) + sec / 60.0
	var hour := float(t.hour % 12) + min_ / 60.0
	# 12 点方向是 -Z，时钟顺时针走 → 绕 Y 轴负方向旋转（俯视为顺时针）
	if _second_hand:
		_second_hand.rotation.y = -sec * TAU / 60.0
	if _minute_hand:
		_minute_hand.rotation.y = -min_ * TAU / 60.0
	if _hour_hand:
		_hour_hand.rotation.y = -hour * TAU / 12.0
