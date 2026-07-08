@tool
extends Node3D

## KillZone (死亡区域): 玩家触碰到该区域时立即触发回退到上一锚点。
## 形态为水平面（如深渊底部、岩浆表面、毒池表面）。
## 使用 Area3D 监听玩家进入，调用 RewindManager.start_rewind_sequence()。
##
## 触发条件：
## - 玩家（CharacterBody3D）进入 Area3D 检测范围
## - 当前不在倒带中（避免重入）
## - 存在可回退的锚点（find_previous_anchor 非空）
##
## 检查器参数：
## - zone_size: 水平面的长宽尺寸（X 和 Z 方向），默认 10×10 米
## - zone_thickness: 检测厚度（Y 方向），默认 0.5 米——薄薄一层水平面
## - cooldown: 触发冷却时间（秒），避免连续触发
## - visible_in_game: 运行时是否显示可视化网格

signal player_killed    ## 玩家触碰到死亡区域时发出（可用于音效/震屏等反馈）

@export_group("区域尺寸")
## 水平面尺寸（X 长, Z 宽）。运行时也可调整。
@export var zone_size: Vector2 = Vector2(10.0, 10.0):
	set(v):
		zone_size = v
		_update_visuals()

## 检测厚度（Y 方向）。薄薄一层水平面，玩家踩入即触发。
@export var zone_thickness: float = 0.5:
	set(v):
		zone_thickness = v
		_update_visuals()

@export_group("触发")
## 触发冷却时间（秒）。倒带结束后需等待此时间才能再次触发。
@export var cooldown: float = 1.0
## 仅响应这些分组中的物体。默认空数组=响应所有 CharacterBody3D。
@export var trigger_groups: Array[StringName] = []

@export_group("可视化")
## 运行时是否显示可视化网格。false=仅编辑器可见。
@export var visible_in_game: bool = false

@onready var _area: Area3D = $DetectionArea
@onready var _collision: CollisionShape3D = $DetectionArea/CollisionShape3D
@onready var _mesh: MeshInstance3D = $MeshInstance3D

var _last_trigger_time: float = -1.0


func _ready() -> void:
	_update_visuals()
	if not Engine.is_editor_hint():
		_area.body_entered.connect(_on_body_entered)
		if not visible_in_game:
			_mesh.visible = false


func _exit_tree() -> void:
	# KillZone 不参与倒带（不实现 get_rewind_state），无需 unregister
	pass


## 更新可视化网格与碰撞形状以匹配当前 zone_size / zone_thickness。
## 在编辑器中调整尺寸时实时刷新。
func _update_visuals() -> void:
	if not is_inside_tree():
		return
	# 更新碰撞形状（水平薄板：X×Y×Z = size.x × thickness × size.y）
	if _collision:
		var shape := _collision.shape as BoxShape3D
		if shape:
			shape.size = Vector3(zone_size.x, zone_thickness, zone_size.y)
	# 更新可视化网格（PlaneMesh 默认在 XZ 平面，尺寸匹配 zone_size）
	if _mesh:
		var plane := _mesh.mesh as PlaneMesh
		if plane:
			plane.size = zone_size


## 玩家进入死亡区域 → 触发回退
func _on_body_entered(body: Node3D) -> void:
	if not _is_valid_trigger(body):
		return
	# 倒带进行中不响应（避免重入）
	if RewindManager and RewindManager.is_rewinding():
		return
	# 冷却检查
	var now: float = Time.get_ticks_msec() / 1000.0
	if _last_trigger_time > 0.0 and (now - _last_trigger_time) < cooldown:
		return
	_last_trigger_time = now
	# 触发回退
	_trigger_rewind()


## 校验进入的物体是否应触发死亡区域
func _is_valid_trigger(body: Node3D) -> bool:
	# 必须是 CharacterBody3D（玩家）
	if not body is CharacterBody3D:
		return false
	# 若配置了 trigger_groups，必须属于其中之一
	if trigger_groups.is_empty():
		return true
	for g in trigger_groups:
		if body.is_in_group(g):
			return true
	return false


## 触发回退序列：发信号 + 调用 RewindManager
func _trigger_rewind() -> void:
	player_killed.emit()
	print("[KillZone] 玩家触碰死亡区域 → 触发回退")
	if RewindManager:
		# 检查是否有可回退的锚点
		var anchor: Dictionary = RewindManager.find_previous_anchor()
		if anchor.is_empty():
			print("[KillZone] 警告：无可用锚点，无法回退。请确保 player.gd 在 _ready 中调用 RewindManager.clear_history()（已自动创建初始锚点）")
			return
		RewindManager.start_rewind_sequence()


func get_last_trigger_time() -> float:
	return _last_trigger_time
