extends Node3D

## 门打开时发出
signal door_opened
## 门关闭时发出
signal door_closed
## 玩家穿过门时发出（仅开门状态检测）
signal player_entered

## 开门时门体的颜色
@export var opened_color: Color = Color.WHITE
## 关联的触发器节点数组（在编辑器中拖入 button / pullrod 等节点，自动连接信号）
## 全部触发器同时处于激活状态时门才会打开（AND 逻辑）
@export var linked_triggers: Array[Node] = []

var _is_open: bool = false
## 记录每个触发器的激活状态（Node → bool）
var _trigger_states: Dictionary = {}
@onready var _door_mesh: MeshInstance3D = $DoorBody/MeshInstance3D
@onready var _door_collision: CollisionShape3D = $DoorBody/CollisionShape3D
@onready var _passage_area: Area3D = $PassageArea

var _opened_material: StandardMaterial3D


func _ready() -> void:
	add_to_group("door")
	_opened_material = StandardMaterial3D.new()
	_opened_material.albedo_color = opened_color
	_opened_material.emission_enabled = true
	_opened_material.emission = opened_color
	_opened_material.metallic = 1.0
	_opened_material.roughness = 0.3

	_passage_area.body_entered.connect(_on_passage_entered)
	_passage_area.monitoring = false

	# 连接所有关联触发器的信号（AND 逻辑：全部激活才开门）
	_connect_triggers()
	# 注册由 level.gd._ready 的白名单统一处理（door 需列入 rewindable_nodes）


## 连接所有 linked_triggers 的信号，并初始化状态追踪
func _connect_triggers() -> void:
	for trigger in linked_triggers:
		if not is_instance_valid(trigger):
			continue
		_trigger_states[trigger.get_instance_id()] = false
		if trigger.has_signal("button_pressed"):
			trigger.button_pressed.connect(_on_trigger_activated.bind(trigger))
		if trigger.has_signal("button_released"):
			trigger.button_released.connect(_on_trigger_deactivated.bind(trigger))
		if trigger.has_signal("pullrod_activated"):
			trigger.pullrod_activated.connect(_on_trigger_activated.bind(trigger))
		if trigger.has_signal("pullrod_deactivated"):
			trigger.pullrod_deactivated.connect(_on_trigger_deactivated.bind(trigger))


## 某个触发器激活时的回调
func _on_trigger_activated(trigger: Node) -> void:
	_trigger_states[trigger.get_instance_id()] = true
	_evaluate_state()


## 某个触发器停用时的回调
func _on_trigger_deactivated(trigger: Node) -> void:
	_trigger_states[trigger.get_instance_id()] = false
	_evaluate_state()


## 评估所有触发器状态，决定门的开关（AND 逻辑）
func _evaluate_state() -> void:
	# 全部触发器都激活 → 开门；任一未激活 → 关门
	var all_active: bool = true
	for trigger_id in _trigger_states:
		if not _trigger_states[trigger_id]:
			all_active = false
			break

	if all_active:
		open()
	else:
		close()


## 打开门（已打开则忽略）
func open() -> void:
	if _is_open:
		return
	_do_open()


## 关闭门（已关闭则忽略）
func close() -> void:
	if not _is_open:
		return
	_do_close()


## 外部调用：切换门的开关状态
func toggle_door() -> void:
	if _is_open:
		_do_close()
	else:
		_do_open()


func _do_open() -> void:
	_is_open = true
	_apply_door_state(true)
	door_opened.emit()
	print("[Door #%s] 门已打开" % get_instance_id())


func _do_close() -> void:
	_is_open = false
	_apply_door_state(false)
	door_closed.emit()
	print("[Door #%s] 门已关闭" % get_instance_id())


## 仅更新门体视觉/碰撞/检测区状态，不发信号。
## 供 _do_open/_do_close 与倒带回放共用。
func _apply_door_state(open_state: bool) -> void:
	if open_state:
		_door_collision.disabled = true
		_door_mesh.material_override = _opened_material
		_passage_area.monitoring = true
	else:
		_passage_area.monitoring = false
		_door_mesh.material_override = null
		_door_collision.disabled = false


func _on_passage_entered(body: Node3D) -> void:
	if body is CharacterBody3D:
		player_entered.emit()
		print("[Door #%s] 玩家通过" % get_instance_id())


func _exit_tree() -> void:
	if RewindManager:
		RewindManager.unregister_object(self)


# ===== 倒带状态接口 =====

func get_rewind_state() -> Dictionary:
	# 将触发器状态序列化为 instance_id → bool 的字典
	var states: Dictionary = {}
	for trigger_id in _trigger_states:
		states[str(trigger_id)] = _trigger_states[trigger_id]
	return {
		"position": global_position,
		"rotation": global_rotation,
		"is_open": _is_open,
		"trigger_states": states
	}


## 倒带回放：恢复门状态，不发信号（避免级联）。
func set_rewind_state(data: Dictionary) -> void:
	global_position = data["position"]
	global_rotation = data["rotation"]
	var should_be_open: bool = data["is_open"]
	if _is_open != should_be_open:
		_is_open = should_be_open
		_apply_door_state(should_be_open)
	# 恢复触发器追踪状态（不触发 _evaluate_state，避免级联）
	if data.has("trigger_states"):
		var states: Dictionary = data["trigger_states"]
		for key in states:
			var trigger_id: int = int(key)
			_trigger_states[trigger_id] = states[key]
