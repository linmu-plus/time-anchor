@tool
extends Node3D

## LiftPlatform (升降平台): 在起始端和末端之间沿固定轴线性移动的平台。
## 与 button/pullrod 机制类似：通过 activate()/deactivate() 或 linked_trigger 控制。
## 初始状态可在检查器中设为起始端（关）或末端（开）。支持倒带。
##
## 编辑器可视化：
## - PathIndicator: 从原点到末端的细长条，表示移动路径方向与距离
## - EndMarker: 末端位置的半透明"幽灵平台"，表示平台到达后的位置
## - 这两个节点仅在编辑器中显示，运行时自动隐藏
##
## 平台本体使用 AnimatableBody3D（运动学刚体），玩家/物体可站立其上随平台移动。
##
## 与 button.gd 的对应关系：
##   button_pressed       ↔ lift_activated     (移到末端=开)
##   button_released      ↔ lift_deactivated   (移到起始端=关)
##   _is_pressed          ↔ _is_activated
##   _set_pressed()       ↔ _set_activated()
##   _apply_pressed_visual() ↔ _apply_position() (仅位移，不发信号，供倒带共用)
##   open()/close()       ↔ activate()/deactivate()

signal lift_activated    ## 平台切换到"末端"（激活态）时发出
signal lift_deactivated  ## 平台切换到"起始端"（关闭态）时发出

@export_group("移动")
## 移动轴（局部空间，会自动归一化）。默认 Y 轴即垂直升降。
## 常用：(0,1,0)=垂直升降, (1,0,0)=左右平移, (0,0,1)=前后平移
@export var move_axis: Vector3 = Vector3(0, 1, 0):
	set(v):
		move_axis = v
		_update_path_indicator()

## 移动距离（米）。起始端到末端的距离。
@export var move_distance: float = 5.0:
	set(v):
		move_distance = v
		_update_path_indicator()

## 移动速度（米/秒，越大越快）
@export var move_speed: float = 2.0
## 初始是否在末端。false=起始端（关闭态），true=末端（激活态）。默认起始端。
@export var initial_at_end: bool = false

@export_group("触发器")
## 关联的触发器节点（button 或 pullrod），自动连接信号。
## button_pressed / pullrod_activated → activate()（移到末端）
## button_released / pullrod_deactivated → deactivate()（移到起始端）
@export var linked_trigger: Node

var _is_activated: bool = false
## 当前沿轴向的位移（0=起始端, move_distance=末端）
var _current_distance: float = 0.0
var _target_distance: float = 0.0
var _axis_normalized: Vector3 = Vector3.UP

@onready var _body: AnimatableBody3D = $Body


func _ready() -> void:
	if not Engine.is_editor_hint():
		_axis_normalized = move_axis.normalized()
		_is_activated = initial_at_end
		_current_distance = move_distance if _is_activated else 0.0
		_target_distance = _current_distance
		_apply_position()
		if linked_trigger:
			_connect_trigger(linked_trigger)
	# 编辑器/运行时都更新可视化（编辑器中显示，运行时先更新再隐藏）
	_update_path_indicator()
	# 运行时隐藏编辑器辅助节点
	if not Engine.is_editor_hint():
		var pi := get_node_or_null("PathIndicator")
		if pi:
			pi.visible = false
		var em := get_node_or_null("EndMarker")
		if em:
			em.visible = false


func _exit_tree() -> void:
	if RewindManager and not Engine.is_editor_hint():
		RewindManager.unregister_object(self)


## 连接触发器信号（支持 button 与 pullrod 两种信号集）
func _connect_trigger(trigger: Node) -> void:
	if trigger.has_signal("button_pressed"):
		trigger.button_pressed.connect(activate)
	if trigger.has_signal("button_released"):
		trigger.button_released.connect(deactivate)
	if trigger.has_signal("pullrod_activated"):
		trigger.pullrod_activated.connect(activate)
	if trigger.has_signal("pullrod_deactivated"):
		trigger.pullrod_deactivated.connect(deactivate)


func _physics_process(delta: float) -> void:
	# 编辑器中不运行物理逻辑
	if Engine.is_editor_hint():
		return
	# 倒带进行中：跳过自身逻辑，由 set_rewind_state 直接恢复位移
	if RewindManager and RewindManager.is_rewinding():
		return
	if not is_equal_approx(_current_distance, _target_distance):
		_current_distance = move_toward(_current_distance, _target_distance, move_speed * delta)
		_apply_position()


## 仅应用平台位移，不发信号。供 _ready / _physics_process / 倒带回放共用。
## 对应 button.gd 的 _apply_pressed_visual()。
func _apply_position() -> void:
	if _body:
		_body.position = _axis_normalized * _current_distance


# ===== 编辑器可视化 =====

## 更新路径指示器与末端标记的位置/尺寸。
## 在 move_axis / move_distance 的 setter 中调用，编辑器实时刷新。
func _update_path_indicator() -> void:
	if not is_inside_tree():
		return
	var pi := get_node_or_null("PathIndicator") as MeshInstance3D
	var em := get_node_or_null("EndMarker") as MeshInstance3D
	if not pi and not em:
		return
	var n: Vector3 = move_axis.normalized()
	var rot_basis: Basis = _basis_from_up(n)
	# 路径线：从原点到末端的细长条（默认沿 Y 轴）
	if pi:
		pi.transform = Transform3D(rot_basis, n * (move_distance * 0.5))
		var pi_mesh := pi.mesh as BoxMesh
		if pi_mesh:
			# size.y = 路径长度，其他两轴为细线粗细
			pi_mesh.size = Vector3(0.08, maxf(move_distance, 0.01), 0.08)
	# 末端标记：与平台同尺寸的半透明"幽灵平台"，显示到达位置
	if em:
		# 末端标记不旋转（平台本身不旋转，只沿轴平移）
		em.transform = Transform3D(Basis.IDENTITY, n * move_distance)


## 计算将 Y 轴对齐到目标方向 n 的 Basis。
## 用于将默认沿 Y 轴的 PathIndicator 长条旋转到 move_axis 方向。
func _basis_from_up(n: Vector3) -> Basis:
	if Vector3.UP.is_equal_approx(n):
		return Basis.IDENTITY
	if Vector3.DOWN.is_equal_approx(n):
		return Basis.from_euler(Vector3(PI, 0, 0))
	return Basis(Quaternion(Vector3.UP, n))


# ===== 外部控制接口（与 button 的 open/close/toggle_door 对应） =====

## 激活平台（移到末端，已激活则忽略）。立即发信号，移动异步过渡。
func activate() -> void:
	_set_activated(true)


## 关闭平台（移到起始端，已关闭则忽略）。立即发信号，移动异步过渡。
func deactivate() -> void:
	_set_activated(false)


## 在起始端/末端之间切换
func toggle() -> void:
	_set_activated(not _is_activated)


## 设置激活状态并立即发信号（对应 button._set_pressed）。
## 移动动画异步过渡到目标位移，不阻塞信号——与按钮"按下即触发"一致。
func _set_activated(activated: bool) -> void:
	if _is_activated == activated:
		return
	_is_activated = activated
	_target_distance = move_distance if activated else 0.0
	if activated:
		lift_activated.emit()
		print("[Lift] 已激活（→ 末端，target=%.2fm）" % move_distance)
	else:
		lift_deactivated.emit()
		print("[Lift] 已关闭（→ 起始端，target=0.00m）")


func is_activated() -> bool:
	return _is_activated


func get_current_distance() -> float:
	return _current_distance


# ===== 倒带状态接口 =====

func get_rewind_state() -> Dictionary:
	return {
		"position": global_position,
		"rotation": global_rotation,
		"current_distance": _current_distance,
		"target_distance": _target_distance,
		"is_activated": _is_activated
	}


## 倒带回放：直接恢复位移与状态，不发信号（避免触发级联）。
## 对应 button.gd set_rewind_state 的"仅视觉，不发信号"约定。
func set_rewind_state(data: Dictionary) -> void:
	global_position = data["position"]
	global_rotation = data["rotation"]
	_current_distance = data["current_distance"]
	_target_distance = data["target_distance"]
	_is_activated = data["is_activated"]
	_apply_position()
