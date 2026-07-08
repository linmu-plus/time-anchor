extends RigidBody3D
## RewindableItem: attach to any RigidBody3D to make it participate in rewinds.
## Auto-registers with RewindManager and joins the "rewindable" group.
## 特殊行为：物体完全进入固定框（frame 分组）内部时，本次倒带全程不回退该物体。
## 框内冻结在倒带开始时（_on_rewind_started）立即检测并标记，
## 而非等到第一帧回退后才检测，确保物体不会因第一帧回退而被移出框外。

const _SHAPE_HALF_EXTENT_FALLBACK: Vector3 = Vector3(0.5, 0.5, 0.5)

var _original_freeze: bool = false
var _original_freeze_mode: RigidBody3D.FreezeMode = FREEZE_MODE_STATIC
var _did_restore: bool = true
## 框内冻结标志：本次倒带一旦置位，后续帧不再回溯此物体
var _rewind_frozen: bool = false


func _enter_tree() -> void:
	# 白名单模型：首次进入场景树时由 level.gd._ready 统一注册（此时 meta 尚未设置）。
	# 拾取 re-parent 时再次进入场景树，meta 已由 level.gd._ready 设置，此处重注册。
	# 注册放此处而非 _ready：re-parent 不会再次触发 _ready，但会触发 _enter_tree。
	if RewindManager and has_meta("rewind_whitelisted"):
		RewindManager.register_object(self)
		var parent_name: String = String(get_parent().name) if get_parent() else "<none>"
		print("[Item %d] _enter_tree → register (parent=%s)" % [get_instance_id(), parent_name])


func _ready() -> void:
	add_to_group("rewindable")
	_original_freeze = freeze
	_original_freeze_mode = freeze_mode
	RewindManager.rewind_started.connect(_on_rewind_started)
	print("[Item %d] _ready → group='rewindable', freeze=%s" % [get_instance_id(), _original_freeze])


func _exit_tree() -> void:
	if RewindManager:
		RewindManager.unregister_object(self)
		print("[Item %d] _exit_tree → unregister" % get_instance_id())


## 倒带开始回调：立即检测物体是否完全处于某个固定框内。
## 如果是，立即标记 _rewind_frozen=true，整次倒带全程跳过此物体，
## 确保框内物体在倒带开始时就不会被第一帧回退移出框外。
func _on_rewind_started() -> void:
	if _target_inside_any_frame(global_position, global_rotation):
		_rewind_frozen = true
		print("[Item %d] FROZEN at rewind start (inside frame) @ %s — 整次倒带跳过此物体" % [get_instance_id(), global_position])
	else:
		_rewind_frozen = false


func get_rewind_state() -> Dictionary:
	return {
		"position": global_position,
		"rotation": global_rotation,
		"linear_velocity": linear_velocity,
		"angular_velocity": angular_velocity,
		"sleeping": sleeping
	}


func set_rewind_state(data: Dictionary) -> void:
	# 框内冻结：本次倒带已标记冻结，跳过剩余回溯
	if _rewind_frozen:
		return
	var target_pos: Vector3 = data["position"]
	var target_rot: Vector3 = data["rotation"]
	# 保持 kinematic 模式：不会被物理力推动，但用 test_motion 检测路径碰撞
	freeze = true
	freeze_mode = FREEZE_MODE_KINEMATIC
	# 用 test_motion 检测从当前位置到目标位置的路径碰撞
	# 若路径上有障碍物，只移动到碰撞点，保持物体可被阻挡（不穿过障碍物）
	_move_with_collision(target_pos)
	global_rotation = target_rot
	linear_velocity = data["linear_velocity"]
	angular_velocity = data["angular_velocity"]
	sleeping = data["sleeping"]
	_did_restore = false
	# 二次检测：若移动后物体恰好完全落入框内，冻结后续帧
	# （处理物体不在框内开始、但回退过程中进入框内的情况）
	if not _rewind_frozen and _target_inside_any_frame(global_position, target_rot):
		_rewind_frozen = true
		print("[Item %d] FROZEN during rewind (entered frame) @ %s — 后续倒带帧跳过此物体" % [get_instance_id(), global_position])


## 倒带时移动到目标位置，但用 PhysicsServer3D.body_test_motion 检测路径碰撞。
## 若路径上有障碍物，只移动到碰撞点（留 5% 余量避免卡住），保持物体可被阻挡。
## 这样倒带时物体不会穿过墙壁或其他物体，符合物理直觉。
## 注：使用默认 collision_mask（所有层），让倒带物体被场景中所有障碍物阻挡。
func _move_with_collision(target_pos: Vector3) -> void:
	var motion: Vector3 = target_pos - global_position
	# 位移过小直接应用，避免无谓的物理查询
	if motion.length_squared() <= 1e-8:
		global_position = target_pos
		return
	var params := PhysicsTestMotionParameters3D.new()
	params.from = global_transform
	params.motion = motion
	# collision_mask 默认 0xFFFFFFFF（所有层），倒带时让物体被所有障碍物阻挡
	var result := PhysicsTestMotionResult3D.new()
	if PhysicsServer3D.body_test_motion(get_rid(), params, result):
		# 有碰撞：用 get_travel() 获取碰撞前的实际位移向量，再留 95% 余量避免卡住
		var travel: Vector3 = result.get_travel()
		global_position = global_position + travel * 0.95
		if travel.length_squared() < motion.length_squared() * 0.99:
			print("[Item %d] 倒带被阻挡 → 移动到碰撞点 (travel=%.3fm / motion=%.3fm)" % [get_instance_id(), travel.length(), motion.length()])
	else:
		# 无碰撞：直接移动到目标
		global_position = target_pos



## Called by RewindManager (via group call) after a rewind finishes.
func restore_physics() -> void:
	if _did_restore:
		return
	freeze = _original_freeze
	freeze_mode = _original_freeze_mode
	_did_restore = true
	print("[Item %d] restore_physics → freeze=%s, mode=%d" % [get_instance_id(), _original_freeze, _original_freeze_mode])


# ===== 框内检测 =====

## 检测目标位置+旋转下，物体 OBB 是否完全落入任意 frame 内部。
func _target_inside_any_frame(target_pos: Vector3, target_rot: Vector3) -> bool:
	var frames: Array = get_tree().get_nodes_in_group("frame")
	if frames.is_empty():
		return false
	var local_half: Vector3 = _local_half_extent()
	var rot_basis: Basis = Basis.from_euler(target_rot)
	# 计算 OBB 8 个角点的世界坐标
	var corners: Array = []
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				corners.append(target_pos + rot_basis * Vector3(local_half.x * sx, local_half.y * sy, local_half.z * sz))
	for f in frames:
		if f.has_method("contains_all_points") and f.contains_all_points(corners):
			return true
	return false


## 从 CollisionShape3D 子节点计算物体的局部半尺寸（合并所有碰撞形状的 AABB）。
func _local_half_extent() -> Vector3:
	var min_p: Vector3 = Vector3(INF, INF, INF)
	var max_p: Vector3 = Vector3(-INF, -INF, -INF)
	var found: bool = false
	for child in get_children():
		if child is CollisionShape3D and child.shape:
			var half: Vector3 = _shape_half_extent(child.shape)
			var c: Vector3 = child.position
			min_p.x = min(min_p.x, c.x - half.x)
			min_p.y = min(min_p.y, c.y - half.y)
			min_p.z = min(min_p.z, c.z - half.z)
			max_p.x = max(max_p.x, c.x + half.x)
			max_p.y = max(max_p.y, c.y + half.y)
			max_p.z = max(max_p.z, c.z + half.z)
			found = true
	if not found:
		return _SHAPE_HALF_EXTENT_FALLBACK
	return (max_p - min_p) * 0.5


## 根据 Shape3D 子类型返回半尺寸。
func _shape_half_extent(shape: Shape3D) -> Vector3:
	if shape is BoxShape3D:
		return (shape as BoxShape3D).size * 0.5
	elif shape is SphereShape3D:
		var r: float = (shape as SphereShape3D).radius
		return Vector3(r, r, r)
	elif shape is CapsuleShape3D:
		# Godot 4 的 CapsuleShape3D 固定沿 Y 轴对齐，无 axis 属性
		var cs: CapsuleShape3D = shape as CapsuleShape3D
		var r: float = cs.radius
		return Vector3(r, cs.height * 0.5, r)
	return _SHAPE_HALF_EXTENT_FALLBACK
