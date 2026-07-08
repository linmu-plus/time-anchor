@tool
extends MeshInstance3D

## 固定框尺寸（等比缩放，基础 1×1×1m）
@export var frame_size: Vector3 = Vector3(1, 1, 1):
	set(v):
		frame_size = v
		scale = v

## 填充颜色（含透明度）
@export var fill_color: Color = Color(0.2, 0.7, 1, 0.2):
	set(v):
		fill_color = v
		_apply_fill_color()

## 描边颜色
@export var edge_color: Color = Color(0.3, 0.85, 1, 1):
	set(v):
		edge_color = v
		_apply_edge_color()

## 框内物体的重力缩放（越小下落越慢）
@export var reduced_gravity_scale: float = 0.1

## 完全在框内时每物理帧速度保留比例（减速阻尼）。
## 1.0=不减速，0.9=每帧减速 10%，0.0=立即停止。
@export var speed_damping: float = 0.95

## 倒带安全区发光颜色（倒带期间框体发光，提示玩家框内物体受保护）
@export var rewind_safe_color: Color = Color(0.1, 1.0, 0.6, 0.4)

var _gravity_scales: Dictionary = {}
## 暂存等待恢复重力的物体 {instance_id: original_gravity}
var _pending_restore: Dictionary = {}
## 当前在 SlowZone 内的物体 instance_id 集合（用于减速检测，手持也跟踪）
var _bodies_in_zone: Dictionary = {}
## 当前正在减速的物体 instance_id 集合（仅用于调试日志去重，避免每帧打印）
var _decelerating: Dictionary = {}
## 当前完全在框内的物体 {instance_id: RigidBody3D}
var _bodies_fully_inside: Dictionary = {}
## 是否处于倒带状态
var _is_rewinding: bool = false
## 非倒带时的原始填充颜色备份
var _original_fill_color: Color = Color(0.2, 0.7, 1, 0.2)
@onready var _slow_zone: Area3D = $SlowZone
@onready var _exit_timer: Timer = $ExitTimer


func _ready() -> void:
	if not Engine.is_editor_hint():
		add_to_group("frame")
		scale = frame_size
		_slow_zone.body_entered.connect(_on_body_entered)
		_slow_zone.body_exited.connect(_on_body_exited)
		_exit_timer.timeout.connect(_on_exit_timer_timeout)
		# 连接倒带信号，用于视觉反馈和主动保护框内物体
		if RewindManager:
			RewindManager.rewind_started.connect(_on_rewind_started)
			RewindManager.rewind_finished.connect(_on_rewind_finished)
		print("[Frame #%s] 慢速区域已就绪 (gravity=%.2f, damping=%.2f)" % [get_instance_id(), reduced_gravity_scale, speed_damping])
	_apply_fill_color()
	_apply_edge_color()


## 每物理帧检测 SlowZone 内的物体是否完全在框内 → 施加减速阻尼。
## 触发条件：物体 OBB 8 角点全部落在 frame 的 AABB 内（"完全处于"）。
## 例外：手持状态（gravity_scale == 0.0）不生效。
func _physics_process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return
	for id in _bodies_in_zone.keys():
		var body := instance_from_id(id) as RigidBody3D
		if not is_instance_valid(body):
			_bodies_in_zone.erase(id)
			_decelerating.erase(id)
			_bodies_fully_inside.erase(id)
			continue
		# 手持状态不减速
		if body.gravity_scale == 0.0:
			if _decelerating.erase(id):
				print("[Frame #%s] %s 停止减速（手持中）" % [get_instance_id(), String(body.name)])
			_bodies_fully_inside.erase(id)
			continue
		# 检测是否完全在框内
		if _is_body_fully_inside(body):
			body.linear_velocity *= speed_damping
			body.angular_velocity *= speed_damping
			if not _decelerating.has(id):
				_decelerating[id] = true
				print("[Frame #%s] %s 完全进入框内 → 开始减速 (damping=%.2f)" % [get_instance_id(), String(body.name), speed_damping])
			# 维护完全在框内的物体列表
			if not _bodies_fully_inside.has(id):
				_bodies_fully_inside[id] = body
				print("[Frame #%s] %s 加入完全框内列表（倒带保护）" % [get_instance_id(), String(body.name)])
		else:
			if _decelerating.erase(id):
				print("[Frame #%s] %s 不再完全在框内 → 停止减速" % [get_instance_id(), String(body.name)])
			if _bodies_fully_inside.erase(id):
				print("[Frame #%s] %s 离开完全框内列表" % [get_instance_id(), String(body.name)])


## 检查一组世界空间点是否全部位于此 frame 的精确 AABB 内部。
## 用于倒带时判断物体是否完全在框内。
## 注意：使用 global_transform.affine_inverse() 转入局部空间，
## 局部空间中 BoxMesh 为 1×1×1，边界 (-0.5, 0.5)，
## scale 已包含在 transform 中，无需再用 frame_size。
func contains_all_points(world_points: Array) -> bool:
	var inv: Transform3D = global_transform.affine_inverse()
	var half: Vector3 = Vector3(0.5, 0.5, 0.5)
	for wp: Vector3 in world_points:
		var lp: Vector3 = inv * wp
		if lp.x < -half.x or lp.x > half.x:
			return false
		if lp.y < -half.y or lp.y > half.y:
			return false
		if lp.z < -half.z or lp.z > half.z:
			return false
	return true


# ===== 公共查询接口 =====

## 查询指定物体是否完全在本框内部。
## 供外部脚本（如 rewindable_item.gd）在倒带开始时快速查询。
func is_body_fully_inside(body: RigidBody3D) -> bool:
	return _bodies_fully_inside.has(body.get_instance_id())


## 获取当前完全在框内的所有物体列表。
func get_bodies_fully_inside() -> Array[RigidBody3D]:
	var result: Array[RigidBody3D] = []
	for id in _bodies_fully_inside:
		var body := instance_from_id(id) as RigidBody3D
		if is_instance_valid(body):
			result.append(body)
	return result


# ===== 倒带视觉反馈 =====

func _on_rewind_started() -> void:
	_is_rewinding = true
	_original_fill_color = fill_color
	# 倒带期间：框体发出安全区发光，提示玩家框内物体受保护
	fill_color = rewind_safe_color
	_apply_fill_color()
	if not _bodies_fully_inside.is_empty():
		var count: int = 0
		for id in _bodies_fully_inside:
			if is_instance_valid(instance_from_id(id)):
				count += 1
		print("[Frame #%s] 倒带开始 → 保护 %d 个框内物体" % [get_instance_id(), count])


func _on_rewind_finished() -> void:
	_is_rewinding = false
	# 倒带结束：恢复正常颜色
	fill_color = _original_fill_color
	_apply_fill_color()


func _apply_fill_color() -> void:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = fill_color
	mat.emission_enabled = true
	mat.emission = Color(fill_color.r, fill_color.g, fill_color.b, fill_color.a * 0.5)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 1.0
	material_override = mat


func _apply_edge_color() -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = edge_color
	mat.emission_enabled = true
	mat.emission = Color(edge_color.r, edge_color.g, edge_color.b, edge_color.a * 0.8)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.roughness = 0.3

	var edges_node := $Edges
	if edges_node:
		for child: MeshInstance3D in edges_node.get_children():
			child.material_override = mat


func _on_body_entered(body: Node3D) -> void:
	if not (body is RigidBody3D):
		print("[Frame #%s] 物体进入: %s → 跳过（非 RigidBody3D）" % [get_instance_id(), String(body.name)])
		return
	var id := body.get_instance_id()
	# 记录到 SlowZone 内物体集合（用于 _physics_process 减速检测，手持也跟踪）
	_bodies_in_zone[id] = true

	# 如果该物体正等待恢复重力，取消等待
	if _pending_restore.has(id):
		_pending_restore.erase(id)

	# 如果是手持状态（gravity_scale=0），不修改重力（但仍在 _bodies_in_zone 中跟踪减速）
	if body.gravity_scale == 0.0:
		print("[Frame #%s] 物体进入: %s → 跳过重力修改（手持中），仍跟踪减速" % [get_instance_id(), String(body.name)])
		return

	# 首次进入时记录原始重力
	if not _gravity_scales.has(id):
		_gravity_scales[id] = body.gravity_scale
	body.gravity_scale = reduced_gravity_scale
	print("[Frame #%s] 物体进入: %s → 重力 %.2f→%.2f" % [get_instance_id(), String(body.name), _gravity_scales[id], reduced_gravity_scale])


func _on_body_exited(body: Node3D) -> void:
	if not (body is RigidBody3D):
		return
	var id := body.get_instance_id()
	# 从 SlowZone 内物体集合移除
	_bodies_in_zone.erase(id)
	_decelerating.erase(id)
	_bodies_fully_inside.erase(id)

	# 如果是手持状态或未记录重力，不处理重力恢复
	if body.gravity_scale == 0.0 or not _gravity_scales.has(id):
		return

	# 加入待恢复队列，启动延迟计时器
	_pending_restore[id] = _gravity_scales[id]
	if _exit_timer.is_stopped():
		_exit_timer.start()
	print("[Frame #%s] 物体离开: %s → 等待 %.1fs 后恢复" % [get_instance_id(), String(body.name), _exit_timer.wait_time])


func _on_exit_timer_timeout() -> void:
	for id in _pending_restore.keys():
		var orig: float = _pending_restore[id]
		var body := instance_from_id(id) as RigidBody3D
		if is_instance_valid(body):
			body.gravity_scale = orig
			print("[Frame #%s] → %s 重力恢复: %.2f" % [get_instance_id(), String(body.name), orig])
		_gravity_scales.erase(id)
	_pending_restore.clear()


# ===== 减速检测辅助 =====

## 检测物体 OBB（8 角点）是否完全在本 frame 内部。
## 与 rewindable_item.gd 的 _target_inside_any_frame 逻辑一致，
## 但此处只检测本 frame，且实时检测（非倒带时）。
func _is_body_fully_inside(body: RigidBody3D) -> bool:
	var half: Vector3 = _compute_body_half_extent(body)
	var body_basis: Basis = body.global_transform.basis
	var corners: Array = []
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				corners.append(body.global_position + body_basis * Vector3(half.x * sx, half.y * sy, half.z * sz))
	return contains_all_points(corners)


## 计算 RigidBody3D 的局部半尺寸（合并所有 CollisionShape3D 的 AABB）。
## 与 rewindable_item.gd 的 _local_half_extent 逻辑一致。
func _compute_body_half_extent(body: RigidBody3D) -> Vector3:
	var min_p := Vector3(INF, INF, INF)
	var max_p := Vector3(-INF, -INF, -INF)
	var found := false
	for child in body.get_children():
		if child is CollisionShape3D and child.shape:
			var half := _shape_half_extent(child.shape)
			var c: Vector3 = child.position
			min_p.x = min(min_p.x, c.x - half.x)
			min_p.y = min(min_p.y, c.y - half.y)
			min_p.z = min(min_p.z, c.z - half.z)
			max_p.x = max(max_p.x, c.x + half.x)
			max_p.y = max(max_p.y, c.y + half.y)
			max_p.z = max(max_p.z, c.z + half.z)
			found = true
	if not found:
		return Vector3(0.5, 0.5, 0.5)
	return (max_p - min_p) * 0.5


## 根据 Shape3D 子类型返回半尺寸。
func _shape_half_extent(shape: Shape3D) -> Vector3:
	if shape is BoxShape3D:
		return (shape as BoxShape3D).size * 0.5
	elif shape is SphereShape3D:
		var r: float = (shape as SphereShape3D).radius
		return Vector3(r, r, r)
	elif shape is CapsuleShape3D:
		# Godot 4 的 CapsuleShape3D 固定沿 Y 轴对齐
		var cs: CapsuleShape3D = shape as CapsuleShape3D
		return Vector3(cs.radius, cs.height * 0.5, cs.radius)
	return Vector3(0.5, 0.5, 0.5)
