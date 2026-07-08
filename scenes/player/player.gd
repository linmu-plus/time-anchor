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

@export_group("倒带")
## 创建锚点动作名（默认 Q）
@export var create_anchor_action: StringName = &"create_anchor"
## 触发倒带动作名（默认 R，长按触发）
@export var rewind_action: StringName = &"rewind"
## 长按 R 触发倒带所需时间（秒）
@export var rewind_hold_duration: float = 0.5
## 倒带音效所在总线名
@export var sfx_bus_name: String = "Master"
## 倒带时低通滤波器截止频率（Hz）
@export var low_pass_cutoff_hz: float = 800.0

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
## 当前手持的物体引用（null 表示未持物）
var _held_object: RigidBody3D = null
## 拾取前物体的原始重力缩放
var _held_original_gravity: float = 1.0
## 拾取射线
@onready var _pickup_ray: RayCast3D = $Node3D/PickupRay
## 手持位置标记
@onready var _hold_point: Marker3D = $Node3D/HoldPoint

## 倒带长按计时器
var _rewind_hold_timer: float = 0.0
## 低通滤波器实例（倒带时挂载到总线）
var _low_pass_effect: AudioEffectLowPassFilter = null
var _low_pass_bus_idx: int = -1
var _low_pass_effect_idx: int = -1
## 倒带胶片滤镜遮罩
@onready var _film_overlay: ColorRect = $RewindUI/FilmOverlay
## 倒带时间轴 UI
@onready var _timeline: Control = $RewindUI/Timeline
## 锚点创建时的序列帧闪光动画
@onready var _anchor_flash: Control = $RewindUI/AnchorFlash
## 锚点创建时的四角直角引号动画
@onready var _corner_brackets: Control = $RewindUI/CornerBrackets
## 倒带音效播放器
@onready var _rewind_sfx: AudioStreamPlayer = $RewindSFX
## 锚点创建音效播放器
@onready var _anchor_sfx: AudioStreamPlayer = $AnchorSFX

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

	# ===== 倒带系统初始化 =====
	# 清除 autoload 跨场景残留的历史记录，重新建立初始锚点
	RewindManager.clear_history()
	# 注册由 level.gd._ready 的白名单统一处理（player 需列入 rewindable_nodes）
	RewindManager.rewind_started.connect(_on_rewind_start)
	RewindManager.rewind_finished.connect(_on_rewind_finish)
	RewindManager.anchor_created.connect(_on_anchor_created)
	# 倒带 UI 初始隐藏
	_film_overlay.visible = false
	_timeline.modulate.a = 0.0
	print("[Player] 倒带系统初始化完成，已注册 (frame=%d)" % RewindManager.get_current_frame_index())


func _exit_tree() -> void:
	# 场景切换/销毁时反注册，避免 RewindManager（PROCESS_MODE_ALWAYS）
	# 仍在 _physics_process 中访问已脱离场景树的 player，导致
	# global_position 返回 Transform3D() 污染历史记录。
	if RewindManager:
		RewindManager.unregister_object(self)
		print("[Player] _exit_tree → 已从 RewindManager 反注册")


func _unhandled_input(event: InputEvent) -> void:
	# 鼠标未捕获时：监听任意鼠标按键点击窗口以重新捕获
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if event is InputEventMouseButton and event.pressed:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return

	# 倒带进行中：不处理任何游戏输入（视角/拾取/锚点）
	if RewindManager.is_rewinding():
		return

	# 以下仅在鼠标被捕获且非倒带时执行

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

	# Q 键创建手动锚点
	if event.is_action_pressed(create_anchor_action):
		RewindManager.create_manual_anchor(global_position)
		print("[Player] 创建锚点 @ %s (frame=%d)" % [global_position, RewindManager.get_current_frame_index()])

	# 左键拾取/放下物体
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _held_object:
			_drop_object()
		else:
			_try_pickup()


func _process(delta: float) -> void:
	# 倒带进行中：保持时间轴可见并持续刷新
	if RewindManager.is_rewinding():
		_timeline.modulate.a = 1.0
		_timeline.update_timeline()
		return
	# 长按 R 累计倒带触发计时器，渐显时间轴
	if Input.is_action_pressed(rewind_action):
		_rewind_hold_timer += delta
		var hold_ratio: float = clampf(_rewind_hold_timer / rewind_hold_duration, 0.0, 1.0)
		_timeline.modulate.a = hold_ratio
		_timeline.update_timeline()
		# 达到长按阈值：放下手持物并触发倒带
		if _rewind_hold_timer >= rewind_hold_duration:
			if _held_object:
				_drop_object()
			RewindManager.start_rewind_sequence()
			_rewind_hold_timer = 0.0
	else:
		# 松开 R：归零计时器，时间轴淡出
		_rewind_hold_timer = 0.0
		if _timeline.modulate.a > 0.0:
			_timeline.modulate.a = maxf(0.0, _timeline.modulate.a - delta * 3.0)
			if _timeline.modulate.a > 0.0:
				_timeline.update_timeline()


func _physics_process(delta: float) -> void:
	# 倒带进行中：跳过玩家自身移动/物理逻辑，由 RewindManager 通过 set_rewind_state 恢复状态
	if RewindManager.is_rewinding():
		return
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
	# 脱离原父节点，挂到场景根下（top_level 使其在世界空间独立运动）
	collider.get_parent().remove_child(collider)
	get_tree().current_scene.add_child(collider)
	collider.top_level = true
	collider.freeze = false
	collider.gravity_scale = 0.0
	# 验证 re-parent 后物体仍被 RewindManager 跟踪
	# （_enter_tree 应已触发重注册；若 registered=false，说明修复未生效，物体将无法回退）
	print("[Player] 拾取 '%s' (id=%d)，re-parent 后 registered=%s" % [collider.name, collider.get_instance_id(), RewindManager.is_registered(collider)])


# 放下当前手持的物体
func _drop_object() -> void:
	if not is_instance_valid(_held_object):
		_held_object = null
		return
	var obj := _held_object
	_held_object = null
	obj.top_level = false
	obj.gravity_scale = _held_original_gravity
	print("[Player] 放下 '%s' (id=%d)，registered=%s" % [obj.name, obj.get_instance_id(), RewindManager.is_registered(obj)])


# ===== 倒带状态接口（供 RewindManager 调用） =====

func get_rewind_state() -> Dictionary:
	return {
		"position": global_position,
		"velocity": velocity,
		"yaw": _yaw,
		"pitch": _pitch,
		"crouch_amount": _crouch_amount
	}


func set_rewind_state(data: Dictionary) -> void:
	global_position = data["position"]
	velocity = data["velocity"]
	# 同步垂直速度（_physics_process 中 velocity.y 来自 _vertical_velocity）
	_vertical_velocity = data["velocity"].y
	_yaw = data["yaw"]
	_pitch = data["pitch"]
	_crouch_amount = data["crouch_amount"]
	# 立即应用旋转（_physics_process 在倒带期间被跳过，需手动同步）
	rotation.y = _yaw
	_head.rotation.x = _pitch


# ===== 倒带回调 =====

func _on_rewind_start() -> void:
	# 释放鼠标，避免倒带期间视角输入累积
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_film_overlay.visible = true
	# 胶片滤镜参数（与 rewind_player.gd 保持一致）
	var mat: ShaderMaterial = _film_overlay.material as ShaderMaterial
	if mat:
		mat.set_shader_parameter("scanline_intensity", 0.05)
		mat.set_shader_parameter("snow_intensity", 0.08)
	_start_rewind_audio()
	print("[Player] === 倒带开始 === (手持物=%s)" % [String(_held_object.name) if _held_object else "无"])


func _on_rewind_finish() -> void:
	_film_overlay.visible = false
	# 重新捕获鼠标，恢复游戏操控
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_stop_rewind_audio()
	print("[Player] === 倒带结束 ===")


func _on_anchor_created(_pos: Vector3) -> void:
	# 相机快门音效
	if _anchor_sfx and _anchor_sfx.stream:
		_anchor_sfx.play()
	# 序列帧闪光动画（屏幕中央，2.5s）
	if _anchor_flash and is_instance_valid(_anchor_flash):
		_anchor_flash.play()
	# 四角直角引号动画
	if _corner_brackets and is_instance_valid(_corner_brackets):
		_corner_brackets.play()


# ===== 倒带音频 =====

func _start_rewind_audio() -> void:
	# 在指定总线挂载低通滤波器，营造"闷声"倒带氛围
	_low_pass_bus_idx = AudioServer.get_bus_index(sfx_bus_name)
	if _low_pass_bus_idx >= 0:
		_low_pass_effect = AudioEffectLowPassFilter.new()
		_low_pass_effect.cutoff_hz = low_pass_cutoff_hz
		_low_pass_effect_idx = AudioServer.get_bus_effect_count(_low_pass_bus_idx)
		AudioServer.add_bus_effect(_low_pass_bus_idx, _low_pass_effect)
	# 播放倒带磁带音效
	if _rewind_sfx and _rewind_sfx.stream:
		_rewind_sfx.play()


func _stop_rewind_audio() -> void:
	# 移除低通滤波器
	if _low_pass_bus_idx >= 0 and _low_pass_effect_idx >= 0:
		AudioServer.remove_bus_effect(_low_pass_bus_idx, _low_pass_effect_idx)
	_low_pass_effect = null
	_low_pass_bus_idx = -1
	_low_pass_effect_idx = -1
	# 停止倒带音效
	if _rewind_sfx and _rewind_sfx.stream:
		_rewind_sfx.stop()
