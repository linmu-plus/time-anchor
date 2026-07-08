@tool
extends Node3D

## OnetimePlatform (一次性平台): 玩家站在平台上跳起后，平台破碎消失。
## 检测机制：Area3D 监听玩家离开平台，若离开时玩家速度向上（跳起）则触发破碎。
## 破碎效果：本体碰撞禁用 + 隐藏，4 个小碎片用 RigidBody3D 物理散落 + 淡出。
##
## 与倒带兼容：列入 rewindable_nodes 后，倒带会恢复平台（清空 _broken 标志）。
##
## 设计参数：
## - jump_threshold: 触发破碎的向上速度阈值，避免走路抖动误触发
## - shard_lifetime: 碎片存活时间（秒），到期后自动清理
## - shard_force: 碎片初始爆发力（向上 + 随机水平方向）

signal platform_broken    ## 平台破碎时发出（可连接到机关：开门/触发剧情等）

@export_group("破碎检测")
## 触发破碎的向上速度阈值。玩家跳离时 velocity.y > 此值才触发。
@export var jump_threshold: float = 0.5
## 是否已破碎（运行时状态，倒带时重置）。编辑器中始终为 false。
@export var _broken: bool = false

@export_group("碎片")
## 碎片存活时间（秒）。到期后碎片节点被 queue_free。
@export var shard_lifetime: float = 3.0
## 碎片初始爆发力（向上 + 随机水平方向）。
@export var shard_force: float = 3.0
## 碎片材质（可选）。默认沿用本体材质。
@export var shard_material: Material

@onready var _body: AnimatableBody3D = $Body
@onready var _mesh: MeshInstance3D = $Body/MeshInstance3D
@onready var _collision: CollisionShape3D = $Body/CollisionShape3D
@onready var _area: Area3D = $DetectionArea
@onready var _shards_root: Node3D = $ShardsRoot


func _ready() -> void:
	if not Engine.is_editor_hint():
		_area.body_exited.connect(_on_body_exited)
		# 初始隐藏所有碎片
		for shard in _shards_root.get_children():
			shard.visible = false
			shard.freeze = true


func _exit_tree() -> void:
	if RewindManager and not Engine.is_editor_hint():
		RewindManager.unregister_object(self)


## 玩家离开平台时检查是否向上跳离
func _on_body_exited(body: Node3D) -> void:
	if _broken:
		return
	# 仅响应玩家（CharacterBody3D）
	if not body is CharacterBody3D:
		return
	# 检查离开时是否向上跳起
	var player := body as CharacterBody3D
	if player.velocity.y > jump_threshold:
		_break_platform()


## 触发破碎：禁用本体 + 启动碎片物理散落
func _break_platform() -> void:
	if _broken:
		return
	_broken = true
	# 本体禁用碰撞 + 隐藏（保留节点用于倒带恢复）
	_collision.set_deferred("disabled", true)
	_mesh.visible = false
	# 启动碎片
	var shard_global_pos: Vector3 = _body.global_position
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for shard in _shards_root.get_children():
		if not shard is RigidBody3D:
			continue
		shard.visible = true
		shard.freeze = false
		shard.global_position = shard_global_pos + Vector3(
			rng.randf_range(-0.3, 0.3),
			0.1,
			rng.randf_range(-0.3, 0.3)
		)
		# 随机爆发力：向上 + 水平随机方向
		var impulse := Vector3(
			rng.randf_range(-1.0, 1.0),
			1.5,
			rng.randf_range(-1.0, 1.0)
		).normalized() * shard_force
		shard.linear_velocity = impulse
		shard.angular_velocity = Vector3(
			rng.randf_range(-5.0, 5.0),
			rng.randf_range(-5.0, 5.0),
			rng.randf_range(-5.0, 5.0)
		)
	platform_broken.emit()
	print("[OnetimePlatform] 平台破碎")
	# 碎片到期清理
	get_tree().create_timer(shard_lifetime).timeout.connect(_cleanup_shards)


## 碎片到期后淡出并清理
func _cleanup_shards() -> void:
	for shard in _shards_root.get_children():
		if not shard is RigidBody3D:
			continue
		# 简单清理：直接 queue_free（如需淡出动画可扩展）
		shard.queue_free()


func is_broken() -> bool:
	return _broken


# ===== 倒带状态接口 =====

func get_rewind_state() -> Dictionary:
	return {
		"position": global_position,
		"rotation": global_rotation,
		"is_broken": _broken
	}


## 倒带回放：恢复平台状态（破碎 → 复原），不发信号。
func set_rewind_state(data: Dictionary) -> void:
	global_position = data["position"]
	global_rotation = data["rotation"]
	var was_broken: bool = _broken
	_broken = data["is_broken"]
	if was_broken and not _broken:
		# 倒带恢复：清理残留碎片 + 重新启用本体
		for shard in _shards_root.get_children():
			if is_instance_valid(shard):
				shard.queue_free()
		# 重新创建碎片节点（简化：让 level 重新加载场景更可靠）
		# 这里仅恢复本体视觉与碰撞
		_collision.set_deferred("disabled", false)
		_mesh.visible = true
		print("[OnetimePlatform] 倒带恢复平台")
