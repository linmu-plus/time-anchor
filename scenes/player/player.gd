extends CharacterBody3D

# ===== Inspector 分组 =====
# 通过 @export_group 将导出属性在 Inspector 中按组折叠显示，便于编辑

@export_group("输入动作绑定")
## 向前移动动作名（默认 WASD 的 W）
@export var move_forward_action: StringName = &"move_forward"
## 向后移动动作名（默认 WASD 的 S）
@export var move_backward_action: StringName = &"move_backward"
## 向左移动动作名（默认 WASD 的 A）
@export var move_left_action: StringName = &"move_left"
## 向右移动动作名（默认 WASD 的 D）
@export var move_right_action: StringName = &"move_right"
## 跳跃动作名（默认 Space）
@export var jump_action: StringName = &"jump"
## 冲刺动作名（默认 Shift）
@export var sprint_action: StringName = &"sprint"
## 下蹲动作名（默认 Ctrl）
@export var crouch_action: StringName = &"crouch"

@export_group("移动")
## 行走速度（米/秒）
@export var walk_speed: float = 5.0
## 冲刺速度（米/秒）
@export var sprint_speed: float = 7.0
## 跳跃初速度（米/秒）
@export var jump_velocity: float = 4.5
## 地面加速度（越大达到最大速度越快）
@export var ground_acceleration: float = 20.0
## 空中加速度
@export var air_acceleration: float = 5.0
## 地面摩擦/减速度
@export var ground_friction: float = 20.0
## 空中阻力（0 = 完全保留惯性；值越大空中减速越快）
@export var air_friction: float = 5.0
## 最大水平速度（防止被物理交互弹飞）
@export var max_speed: float = 9.0

@export_group("下蹲")
## 下蹲时移动速度倍率（0-1）
@export var crouch_speed_multiplier: float = 0.4
## 下蹲时整体降低的高度（米），同时影响身体网格、碰撞体和头部位置
@export var crouch_height: float = 0.7
## 下蹲/站起过渡速度（越大越快完成切换）
@export var crouch_transition_speed: float = 10.0

@export_group("视角")
## 鼠标水平灵敏度（左右转头，弧度/像素）
@export var mouse_sensitivity_x: float = 0.003
## 鼠标垂直灵敏度（抬头低头，弧度/像素）
@export var mouse_sensitivity_y: float = 0.003
## 垂直视角最小角度（度），即抬头极限
@export var min_pitch: float = -89.0
## 垂直视角最大角度（度），即低头极限
@export var max_pitch: float = 89.0

@export_group("拾取")
## 拾取射线长度（米）
@export var pickup_ray_length: float = 5.0
## 手持物体时物体在相机前方的距离（米）
@export var hold_distance: float = 2.5
## 手持物体时物体在相机右侧的偏移（米）
@export var hold_offset_x: float = 0.0
## 手持物体时物体在相机下方的偏移（米）
@export var hold_offset_y: float = 0.0
## 手持物体跟随速度（越大越紧贴，越小越有弹性）
@export var hold_spring: float = 12.0

@export_group("第三人称相机")
## 是否启用第三人称相机小窗
@export var third_person_enabled: bool = true
## 第三人称相机在角色后方的距离（米）
@export var third_person_distance: float = 3.0
## 第三人称相机在角色上方的高度（米）
@export var third_person_height: float = 1.5
## 第三人称相机的 FOV（视野角度，度）
@export var third_person_fov: float = 70.0
## 切换第三视角相机开关的动作名（默认 F）
@export var toggle_third_person_action: StringName = &"toggle_third_person"

# ===== 内部变量 =====
## 重力加速度，从项目物理设置中获取
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
## 当前垂直速度（用于模拟重力）
var _vertical_velocity: float = 0.0
## 垂直旋转角度（左右转头），围绕 Y 轴
var _yaw: float = 0.0
## 水平旋转角度（抬头低头），围绕 X 轴
var _pitch: float = 0.0
## 当前下蹲程度，0=完全站立，1=完全下蹲（用于平滑过渡）
var _crouch_amount: float = 0.0
## 站立时身体（mesh + collision）Y 偏移，应与 .tscn 中节点位置一致
const _STAND_BODY_Y: float = 0.9
## 站立时头部 Y 偏移，应与 .tscn 中 Node3D 节点位置一致
const _STAND_HEAD_Y: float = 1.5
## 站立时 collision 高度，在 _ready 中从 .tscn 缓存
var _stand_collision_height: float = 0.0
## 用于检测上方是否有空间站起的 ShapeCast3D（在 .tscn 中配置为 CanStandUpCast 子节点）
@onready var _can_stand_cast: ShapeCast3D = $CanStandUpCast
## 累计"头顶无障碍"的时间（用于 hysteresis 迟滞，避免低矮区域边缘上下抖动）
var _can_stand_buffer: float = 0.0
## 从下蹲恢复站立所需的"无障碍"持续时间（秒），用于过滤瞬态检测波动
const CAN_STAND_BUFFER_REQUIRED: float = 0.1
## 需要被玩家忽略物理碰撞的按钮分组
const BUTTON_COLLISION_IGNORE_GROUP: StringName = &"button_body"
## 当前手持的物体引用（null 表示未持物）
var _held_object: RigidBody3D = null
## 拾取前物体的原始重力缩放
var _held_original_gravity: float = 1.0
## 拾取射线
@onready var _pickup_ray: RayCast3D = $Node3D/PickupRay
## 手持位置标记
@onready var _hold_point: Marker3D = $Node3D/HoldPoint

# ===== 节点引用 =====
## 头部节点（承载摄像机，控制俯仰角）
@onready var _head: Node3D = $Node3D
## 身体可视化网格
@onready var _body_mesh: MeshInstance3D = $Mesh
## 身体碰撞体
@onready var _body_collision: CollisionShape3D = $CollisionShape3D
## 第一人称相机（主视口 current）
@onready var _first_person_camera: Camera3D = $Node3D/FirstPersonCamera
## 第三人称相机的 SubViewport 容器（用于显示/隐藏小窗）
@onready var _third_person_container: SubViewportContainer = $CanvasLayer/SubViewportContainer
## 第三人称相机（SubViewport current）
@onready var _third_person_camera: Camera3D = $CanvasLayer/SubViewportContainer/SubViewport/ThirdPersonCamera
## 碰撞体形状引用（用于运行时修改 height 实现下蹲）
@onready var _collision_shape: CapsuleShape3D = _body_collision.shape as CapsuleShape3D
## 身体胶囊网格引用（用于运行时同步修改 height 与 collision 一致）
@onready var _body_capsule_mesh: CapsuleMesh = _body_mesh.mesh as CapsuleMesh


func _ready() -> void:
	# 捕获鼠标光标，使其隐藏并锁定到窗口中心
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	# 显式开启物理插值，确保旋转/移动在渲染帧之间平滑过渡，避免抖动
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	_head.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	_body_mesh.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	_body_collision.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_ON
	# 显式激活第一人称相机，避免出现多 current 时的歧义
	_first_person_camera.current = true
	# 缓存站立时 collision 高度，下蹲时按比例缩放
	_stand_collision_height = _collision_shape.height
	# 应用第三人称相机的 FOV 并设置小窗可见性
	_third_person_camera.fov = third_person_fov
	_third_person_container.visible = third_person_enabled
	# 设置拾取射线长度
	_pickup_ray.target_position = Vector3(0.0, 0.0, -pickup_ray_length)
	# 让玩家忽略按钮本体碰撞，但保留按钮检测区触发
	_ignore_existing_button_colliders()
	get_tree().node_added.connect(_on_tree_node_added)


func _unhandled_input(event: InputEvent) -> void:
	# ESC 键释放鼠标并停止视角跟随（无论当前是否捕获）
	# 使用物理键码避免与 IME 等文本输入冲突
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
				print("[Player] ESC 释放鼠标（视角已暂停跟随）")
			return

	# 鼠标未捕获时：监听任意鼠标按键点击窗口以重新捕获
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if event is InputEventMouseButton and event.pressed:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			print("[Player] 鼠标已重新捕获（视角恢复跟随）")
		# 释放状态：视角不跟随鼠标，不累积 yaw/pitch
		return

	# 处理鼠标移动事件：仅累积 yaw/pitch 增量，不直接修改 transform。
	# 旋转的实际应用推迟到 _physics_process 中，与移动同步执行，
	# 避免在渲染帧与物理帧不同步时产生抖动。
	if event is InputEventMouseMotion:
		_yaw -= event.relative.x * mouse_sensitivity_x
		_pitch -= event.relative.y * mouse_sensitivity_y
		# 限制俯仰角在合理范围内，防止翻转
		_pitch = clampf(_pitch, deg_to_rad(min_pitch), deg_to_rad(max_pitch))

	# 切换第三视角相机的开启/关闭
	if event.is_action_pressed(toggle_third_person_action):
		third_person_enabled = !third_person_enabled
		_third_person_container.visible = third_person_enabled

	# 左键拾取/放下物体
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _held_object:
			_drop_object()
		else:
			_try_pickup()


func _physics_process(delta: float) -> void:
	# ===== 应用旋转（与移动在同一物理帧同步更新） =====
	# 左右转头旋转整个角色，抬头低头只旋转头部节点
	rotation.y = _yaw
	_head.rotation.x = _pitch

	# ===== 下蹲过渡（含天花板检测 + 抗抖动迟滞） =====
	# 目标下蹲量：
	#   主动按 crouch 键 → 强制下蹲（玩家意图优先）
	#   松开 crouch 键 → 仅当头顶持续 CAN_STAND_BUFFER_REQUIRED 秒无障碍时才站起，
	#                   避免低矮区域边缘瞬态检测结果切换导致上下抖动。
	#   玩家已完全站立时立即响应，不受迟滞影响。
	var input_crouch := Input.is_action_pressed(crouch_action)
	# 更新迟滞 buffer：可以站起则累计时间，否则归零
	if _can_stand_up():
		_can_stand_buffer = min(_can_stand_buffer + delta, CAN_STAND_BUFFER_REQUIRED)
	else:
		_can_stand_buffer = 0.0
	# 玩家已站立时立即响应；正在下蹲时要求 buffer 达到阈值才允许站起
	var can_stand := _crouch_amount < 0.01 or _can_stand_buffer >= CAN_STAND_BUFFER_REQUIRED
	var crouch_target := 1.0 if input_crouch else (0.0 if can_stand else 1.0)
	_crouch_amount = move_toward(_crouch_amount, crouch_target, crouch_transition_speed * delta)
	# 同步修改 collision 的 height 和 position.y：高度减少、中心下移一半，
	# 这样 collision 底部始终对齐地面，避免穿模导致 player 被弹起。
	# mesh 同步变化保持视觉一致；head 跟随 collision 顶部下移。
	var height_offset: float = crouch_height * _crouch_amount
	_collision_shape.height = _stand_collision_height - height_offset
	_body_collision.position.y = _STAND_BODY_Y - height_offset * 0.5
	_body_capsule_mesh.height = _stand_collision_height - height_offset
	_body_mesh.position.y = _STAND_BODY_Y - height_offset * 0.5
	_head.position.y = _STAND_HEAD_Y - height_offset

	# ===== 更新手持位置 =====
	_hold_point.position = Vector3(hold_offset_x, hold_offset_y, -hold_distance)

	# ===== 更新手持物体 =====
	if _held_object and is_instance_valid(_held_object):
		var target := _hold_point.global_position
		var offset := target - _held_object.global_position
		_held_object.linear_velocity = offset * hold_spring
		# 制动角速度，防止乱转
		_held_object.angular_velocity = _held_object.angular_velocity * 0.5

	# ===== 重力与跳跃 =====
	if is_on_floor():
		# 在地面时重置垂直速度
		_vertical_velocity = 0.0
		# 按下跳跃键时赋予向上初速度
		if Input.is_action_pressed(jump_action):
			_vertical_velocity = jump_velocity
	else:
		# 在空中时受重力影响，垂直速度持续减小
		_vertical_velocity -= _gravity * delta

	# ===== 水平移动 =====
	# 获取输入方向向量（WASD 映射到前后左右）
	var input_direction := Input.get_vector(move_left_action, move_right_action, move_forward_action, move_backward_action)
	# 将 2D 输入方向转换为 3D 世界方向（基于角色朝向）
	var move_direction := (transform.basis * Vector3(input_direction.x, 0.0, input_direction.y)).normalized()

	# 判断是否在冲刺
	var is_sprinting := Input.is_action_pressed(sprint_action)
	var target_speed := walk_speed if not is_sprinting else sprint_speed
	# 应用下蹲速度倍率：crouch_amount=0 时为 1，crouch_amount=1 时为 crouch_speed_multiplier
	target_speed *= lerpf(1.0, crouch_speed_multiplier, _crouch_amount)

	# 计算目标水平速度
	var target_horizontal := Vector2(move_direction.x * target_speed, move_direction.z * target_speed)

	# 当前水平速度（保留惯性）
	var current_horizontal := Vector2(velocity.x, velocity.z)

	# 根据是否在地面上选择不同的加速度
	var accel := ground_acceleration if is_on_floor() else air_acceleration

	# 速度更新策略：
	#   有输入：朝目标速度加速
	#   地面无输入：按地面摩擦减速到 0
	#   空中无输入：按空中阻力减速（air_friction = 0 时保持完全惯性）
	if input_direction.length_squared() > 0.01:
		current_horizontal = current_horizontal.move_toward(target_horizontal, accel * delta)
	elif is_on_floor():
		current_horizontal = current_horizontal.move_toward(Vector2.ZERO, ground_friction * delta)
	else:
		current_horizontal = current_horizontal.move_toward(Vector2.ZERO, air_friction * delta)

	# 组装最终速度向量：水平 + 垂直
	velocity = Vector3(current_horizontal.x, _vertical_velocity, current_horizontal.y)

	# 限制最大水平速度
	var h_speed := Vector2(velocity.x, velocity.z).length()
	if h_speed > max_speed:
		var speed_scale := max_speed / h_speed
		velocity.x *= speed_scale
		velocity.z *= speed_scale

	# 执行物理移动与碰撞检测
	move_and_slide()

	# ===== 更新第三人称相机（位于角色后方，看向角色背部） =====
	if third_person_enabled:
		# 角色"后方"方向：从角色后方看向角色背部
		var behind_dir := transform.basis.z
		# 相机目标位置：角色位置 + 上方偏移 + 后方方向 * 距离
		var camera_pos := global_position + Vector3(0.0, third_person_height, 0.0) + behind_dir * third_person_distance
		_third_person_camera.global_position = camera_pos
		# 看向角色中心（胸/头位置），up 方向保持世界 Y
		var look_target := global_position + Vector3(0.0, 1.0, 0.0)
		_third_person_camera.look_at(look_target, Vector3.UP)


func _on_tree_node_added(node: Node) -> void:
	if node.is_in_group(BUTTON_COLLISION_IGNORE_GROUP):
		_ignore_button_collider(node)


func _ignore_existing_button_colliders() -> void:
	for node in get_tree().get_nodes_in_group(BUTTON_COLLISION_IGNORE_GROUP):
		_ignore_button_collider(node)


func _ignore_button_collider(node: Node) -> void:
	var collision_object := node as CollisionObject3D
	if collision_object == null or collision_object == self:
		return
	add_collision_exception_with(collision_object)


# 检测上方是否有足够空间站起（如果站起 collision 顶部是否会撞到障碍）
# 仅当法线明显朝下（normal.y < -0.7）时才视为真正的天花板，
# 避免在墙角、斜面等边缘处被侧边接触误判而强制保持下蹲。
func _can_stand_up() -> bool:
	_can_stand_cast.force_shapecast_update()
	# 没有任何碰撞：头顶有空间，可以站起
	if not _can_stand_cast.is_colliding():
		return true
	# 有碰撞时，遍历每个碰撞点并检查法线方向。
	# 法线朝向 -Y（明显向下）才是真天花板；侧边/边缘接触法线通常水平或斜向上。
	var count := _can_stand_cast.get_collision_count()
	for i in count:
		var normal := _can_stand_cast.get_collision_normal(i)
		if normal.y < -0.7:
			return false
	# 所有碰撞法线都不是明显朝下，仅是边缘/侧面接触，可以站起
	return true


# 尝试拾取前方物体
func _try_pickup() -> void:
	_pickup_ray.force_raycast_update()
	if not _pickup_ray.is_colliding():
		return
	var collider := _pickup_ray.get_collider()
	if not (collider is RigidBody3D and collider.is_in_group("pickupable")):
		return
	_held_object = collider
	_held_original_gravity = collider.gravity_scale
	if collider.has_signal("request_player_drop"):
		var drop_callable := Callable(self, "_on_held_object_request_drop")
		if not collider.is_connected("request_player_drop", drop_callable):
			collider.connect("request_player_drop", drop_callable)
	if collider.has_method("begin_player_hold"):
		collider.begin_player_hold()
	# 脱离原父节点，挂到场景根下（top_level 使其在世界空间独立运动）
	collider.get_parent().remove_child(collider)
	get_tree().current_scene.add_child(collider)
	collider.top_level = true
	collider.freeze = false
	collider.gravity_scale = 0.0


# 放下当前手持的物体
func _drop_object() -> void:
	if not is_instance_valid(_held_object):
		_held_object = null
		return
	var obj := _held_object
	_held_object = null
	obj.top_level = false
	obj.gravity_scale = _held_original_gravity
	if obj.has_signal("request_player_drop"):
		var drop_callable := Callable(self, "_on_held_object_request_drop")
		if obj.is_connected("request_player_drop", drop_callable):
			obj.disconnect("request_player_drop", drop_callable)
	if obj.has_method("end_player_hold"):
		obj.end_player_hold()


func _on_held_object_request_drop() -> void:
	if _held_object:
		_drop_object()
