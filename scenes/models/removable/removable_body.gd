extends RigidBody3D

## 玩家站在箱子顶面时，用一个轻量的 Area3D 侦测"站立"状态，
## 临时锁住箱子的水平位移与旋转，避免 CharacterBody3D 在边缘挤压时
## 把箱子和玩家一起弹飞。

signal request_player_drop

@export_group("顶部稳定")
## 顶部检测区高度（米）
@export var top_detection_height: float = 0.18
## 顶部检测区向内收缩量，避免侧面蹭到时误判为"站在顶部"
@export var top_detection_inset: float = 0.08
## 顶部检测区上抬量，避免与箱体自身表面完全重合
@export var top_detection_lift: float = 0.02
## 顶面切换迟滞阈值。新候选面的朝上程度需要明显更优才切换，避免临界角附近抖动。
@export var top_face_switch_hysteresis: float = 0.20
## 玩家站在顶部时是否临时禁用拾取
@export var disable_pickup_while_supporting_player: bool = true
## 玩家站在顶部时是否清零箱体水平速度
@export var zero_horizontal_velocity_while_supporting_player: bool = true
## 玩家站在顶部时是否锁住箱体 XZ 平面位移
@export var lock_horizontal_motion_while_supporting_player: bool = true
## 玩家站在顶部时是否锁住箱体旋转，避免边缘受力翻滚
@export var lock_rotation_while_supporting_player: bool = true

var _players_on_top: Dictionary = {}
var _held_by_player: bool = false
var _started_pickupable: bool = false
var _top_area: Area3D = null
var _top_area_collision: CollisionShape3D = null
var _source_collision: CollisionShape3D = null
var _source_box_shape: BoxShape3D = null
var _current_top_local_normal: Vector3 = Vector3.UP

var _initial_axis_lock_linear_x: bool = false
var _initial_axis_lock_linear_z: bool = false
var _initial_axis_lock_angular_x: bool = false
var _initial_axis_lock_angular_y: bool = false
var _initial_axis_lock_angular_z: bool = false


func _ready() -> void:
	_started_pickupable = is_in_group("pickupable")
	_initial_axis_lock_linear_x = axis_lock_linear_x
	_initial_axis_lock_linear_z = axis_lock_linear_z
	_initial_axis_lock_angular_x = axis_lock_angular_x
	_initial_axis_lock_angular_y = axis_lock_angular_y
	_initial_axis_lock_angular_z = axis_lock_angular_z
	_create_top_support_area()
	_current_top_local_normal = _get_upward_facing_local_normal()
	_update_top_support_area()


func _physics_process(_delta: float) -> void:
	_update_top_support_area()


## 玩家拿起箱子时调用，避免手持状态仍触发"顶部稳定"。
func begin_player_hold() -> void:
	_held_by_player = true
	_players_on_top.clear()
	_apply_support_state(false)


## 玩家放下箱子时调用，恢复顶部检测。
func end_player_hold() -> void:
	_held_by_player = false
	_refresh_players_on_top()


func _create_top_support_area() -> void:
	_source_collision = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if _source_collision == null:
		return
	_source_box_shape = _source_collision.shape as BoxShape3D
	if _source_box_shape == null:
		return

	_top_area = Area3D.new()
	_top_area.name = "TopSupportArea"
	_top_area.monitoring = true
	_top_area.monitorable = false

	_top_area_collision = CollisionShape3D.new()
	_top_area_collision.name = "TopSupportCollision"
	_top_area_collision.shape = BoxShape3D.new()

	_top_area.body_entered.connect(_on_top_area_body_entered)
	_top_area.body_exited.connect(_on_top_area_body_exited)
	_top_area.add_child(_top_area_collision)
	add_child(_top_area)


func _update_top_support_area() -> void:
	if not is_instance_valid(_top_area_collision) or _source_box_shape == null or _source_collision == null:
		return

	var local_normal := _get_upward_facing_local_normal()
	var box_size := _source_box_shape.size
	var inset := top_detection_inset * 2.0
	var top_shape := _top_area_collision.shape as BoxShape3D
	var top_size := Vector3.ZERO
	var normal_extent := 0.0

	if absf(local_normal.x) > 0.5:
		top_size = Vector3(
			top_detection_height,
			maxf(box_size.y - inset, 0.1),
			maxf(box_size.z - inset, 0.1)
		)
		normal_extent = box_size.x * 0.5
	elif absf(local_normal.y) > 0.5:
		top_size = Vector3(
			maxf(box_size.x - inset, 0.1),
			top_detection_height,
			maxf(box_size.z - inset, 0.1)
		)
		normal_extent = box_size.y * 0.5
	else:
		top_size = Vector3(
			maxf(box_size.x - inset, 0.1),
			maxf(box_size.y - inset, 0.1),
			top_detection_height
		)
		normal_extent = box_size.z * 0.5

	top_shape.size = top_size
	_top_area_collision.position = _source_collision.position + local_normal * (
		normal_extent + top_detection_height * 0.5 + top_detection_lift
	)


func _get_upward_facing_local_normal() -> Vector3:
	var body_basis: Basis = global_transform.basis.orthonormalized()
	var local_normals: Array[Vector3] = [
		Vector3.RIGHT,
		Vector3.LEFT,
		Vector3.UP,
		Vector3.DOWN,
		Vector3.BACK,
		Vector3.FORWARD,
	]
	var best_local_normal: Vector3 = _current_top_local_normal
	var best_dot: float = _get_world_up_alignment(body_basis, _current_top_local_normal)
	for local_normal in local_normals:
		var dot_up: float = _get_world_up_alignment(body_basis, local_normal)
		if dot_up > best_dot:
			best_dot = dot_up
			best_local_normal = local_normal
	var current_dot: float = _get_world_up_alignment(body_basis, _current_top_local_normal)
	var hysteresis: float = maxf(top_face_switch_hysteresis, 0.0)
	if best_local_normal != _current_top_local_normal and best_dot < current_dot + hysteresis:
		return _current_top_local_normal
	_current_top_local_normal = best_local_normal
	return _current_top_local_normal


func _get_world_up_alignment(body_basis: Basis, local_normal: Vector3) -> float:
	var world_normal: Vector3 = (body_basis * local_normal).normalized()
	return world_normal.dot(Vector3.UP)


func _on_top_area_body_entered(body: Node3D) -> void:
	if _held_by_player or not (body is CharacterBody3D):
		if _held_by_player and (body is CharacterBody3D):
			request_player_drop.emit()
		return
	_players_on_top[body.get_instance_id()] = true
	_apply_support_state(true)


func _on_top_area_body_exited(body: Node3D) -> void:
	if not (body is CharacterBody3D):
		return
	_players_on_top.erase(body.get_instance_id())
	_apply_support_state(_is_supporting_player())


func _is_supporting_player() -> bool:
	return not _held_by_player and not _players_on_top.is_empty()


func _refresh_players_on_top() -> void:
	_players_on_top.clear()
	if not is_instance_valid(_top_area):
		return
	for body in _top_area.get_overlapping_bodies():
		if body is CharacterBody3D:
			_players_on_top[body.get_instance_id()] = true
	_apply_support_state(_is_supporting_player())


func _apply_support_state(active: bool) -> void:
	if active:
		if zero_horizontal_velocity_while_supporting_player:
			linear_velocity = Vector3(0.0, linear_velocity.y, 0.0)
		angular_velocity = Vector3.ZERO
		axis_lock_linear_x = lock_horizontal_motion_while_supporting_player or _initial_axis_lock_linear_x
		axis_lock_linear_z = lock_horizontal_motion_while_supporting_player or _initial_axis_lock_linear_z
		axis_lock_angular_x = lock_rotation_while_supporting_player or _initial_axis_lock_angular_x
		axis_lock_angular_y = lock_rotation_while_supporting_player or _initial_axis_lock_angular_y
		axis_lock_angular_z = lock_rotation_while_supporting_player or _initial_axis_lock_angular_z
		if disable_pickup_while_supporting_player and _started_pickupable and is_in_group("pickupable"):
			remove_from_group("pickupable")
		return

	axis_lock_linear_x = _initial_axis_lock_linear_x
	axis_lock_linear_z = _initial_axis_lock_linear_z
	axis_lock_angular_x = _initial_axis_lock_angular_x
	axis_lock_angular_y = _initial_axis_lock_angular_y
	axis_lock_angular_z = _initial_axis_lock_angular_z
	if _started_pickupable and not is_in_group("pickupable"):
		add_to_group("pickupable")
