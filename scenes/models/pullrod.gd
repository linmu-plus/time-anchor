extends Node3D

## Pullrod (拉杆): 与按钮功能类似的杠杆机关。
## 底座为横放扁圆柱体的一半，Body 绕底座中心轴（局部 Z 轴）摆动。
## 初始状态为关闭（-45度），玩家进入交互范围按 E 键切换开关状态。
## 信号 pullrod_activated / pullrod_deactivated 可连接到 door.open / door.close。
##
## 与 button.gd 的对应关系：
##   button_pressed       ↔ pullrod_activated   (开)
##   button_released      ↔ pullrod_deactivated (关)
##   _is_pressed          ↔ _is_activated
##   _set_pressed()       ↔ _set_activated()
##   _apply_pressed_visual() ↔ _apply_rotation() (仅视觉，不发信号，供倒带共用)
##   open()/close()       ↔ activate()/deactivate()

signal pullrod_activated    ## 拉杆切换到"开"状态时发出（对应 button_pressed）
signal pullrod_deactivated  ## 拉杆切换到"关"状态时发出（对应 button_released）

@export_group("旋转")
## 旋转轴（局部空间），默认沿 Z 轴——即底座圆柱体的中心轴方向
@export var rotation_axis: Vector3 = Vector3(0, 0, 1)
## "开"状态的目标角度（弧度，正值=向前倾斜）
@export var activated_angle: float = deg_to_rad(45.0)
## "关"状态的目标角度（弧度，负值=向后倾斜）。初始状态即此角度。
@export var deactivated_angle: float = deg_to_rad(-45.0)
## 旋转过渡速度（弧度/秒，越大越快）
@export var rotation_speed: float = 5.0
## 初始状态是否为"开"。false=关（-45度），true=开（+45度）。默认关。
@export var initial_activated: bool = false

@export_group("交互")
## 拉动拉杆的按键
@export var interact_key: Key = KEY_E

var _current_angle: float = 0.0
var _target_angle: float = 0.0
## 当前是否处于"开"状态
var _is_activated: bool = false
## 玩家是否在交互范围内
var _player_in_range: bool = false

@onready var _body: Node3D = $Body
@onready var _interaction_area: Area3D = get_node_or_null("InteractionArea")


func _ready() -> void:
	# 初始化状态与角度：默认关闭（-45度）
	_is_activated = initial_activated
	_current_angle = activated_angle if _is_activated else deactivated_angle
	_target_angle = _current_angle
	_apply_rotation()
	# 注册由 level.gd._ready 的白名单统一处理（Pullrod 需列入 rewindable_nodes）
	if _interaction_area:
		_interaction_area.body_entered.connect(_on_body_entered)
		_interaction_area.body_exited.connect(_on_body_exited)


func _exit_tree() -> void:
	if RewindManager:
		RewindManager.unregister_object(self)


func _unhandled_input(event: InputEvent) -> void:
	# 倒带进行中不响应交互
	if RewindManager and RewindManager.is_rewinding():
		return
	if event is InputEventKey and event.pressed and event.keycode == interact_key:
		if _player_in_range:
			toggle()
			get_viewport().set_input_as_handled()


func _on_body_entered(body: Node3D) -> void:
	if body is CharacterBody3D:
		_player_in_range = true
		print("[Pullrod] 玩家进入交互范围，按 %s 切换拉杆" % OS.get_keycode_string(interact_key))


func _on_body_exited(body: Node3D) -> void:
	if body is CharacterBody3D:
		_player_in_range = false


func _physics_process(delta: float) -> void:
	# 倒带进行中：跳过自身逻辑，由 set_rewind_state 直接恢复角度
	if RewindManager and RewindManager.is_rewinding():
		return
	if not is_equal_approx(_current_angle, _target_angle):
		_current_angle = move_toward(_current_angle, _target_angle, rotation_speed * delta)
		_apply_rotation()


## 仅应用旋转视觉，不发信号。供 _ready / _physics_process / 倒带回放共用。
## 对应 button.gd 的 _apply_pressed_visual()。
func _apply_rotation() -> void:
	# rotation_axis 为单位方向向量，乘以角度得到对应轴的欧拉分量
	_body.rotation = rotation_axis * _current_angle


# ===== 外部控制接口（与 button 的 open/close/toggle_door 对应） =====

## 激活拉杆（切换到"开"，已激活则忽略）。立即发信号，旋转异步过渡。
func activate() -> void:
	_set_activated(true)


## 关闭拉杆（切换到"关"，已关闭则忽略）。立即发信号，旋转异步过渡。
func deactivate() -> void:
	_set_activated(false)


## 在开/关状态间切换
func toggle() -> void:
	_set_activated(not _is_activated)


## 设置激活状态并立即发信号（对应 button._set_pressed）。
## 旋转动画异步过渡到目标角度，不阻塞信号——与按钮"按下即开门"一致。
func _set_activated(activated: bool) -> void:
	if _is_activated == activated:
		return
	_is_activated = activated
	_target_angle = activated_angle if activated else deactivated_angle
	if activated:
		pullrod_activated.emit()
		print("[Pullrod] 已激活（→ 开，target=%.2f°)" % rad_to_deg(activated_angle))
	else:
		pullrod_deactivated.emit()
		print("[Pullrod] 已关闭（→ 关，target=%.2f°)" % rad_to_deg(deactivated_angle))


func is_activated() -> bool:
	return _is_activated


func get_current_angle() -> float:
	return _current_angle


# ===== 倒带状态接口 =====

func get_rewind_state() -> Dictionary:
	return {
		"position": global_position,
		"rotation": global_rotation,
		"current_angle": _current_angle,
		"target_angle": _target_angle,
		"is_activated": _is_activated
	}


## 倒带回放：直接恢复角度与状态，不发信号（避免触发 door 级联）。
## 对应 button.gd set_rewind_state 的"仅视觉，不发信号"约定。
func set_rewind_state(data: Dictionary) -> void:
	global_position = data["position"]
	global_rotation = data["rotation"]
	_current_angle = data["current_angle"]
	_target_angle = data["target_angle"]
	_is_activated = data["is_activated"]
	_apply_rotation()
