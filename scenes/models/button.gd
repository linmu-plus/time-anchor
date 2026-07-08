extends StaticBody3D

## 按钮被压下时发出
signal button_pressed
## 按钮被松开时发出
signal button_released

## 触发按钮的物体分组名
@export var trigger_group: StringName = &"button_trigger"
## 压下后的颜色
@export var pressed_color: Color = Color("06d6a0")
## 按钮压下时的 Y 位置（视觉反馈）
@export var pressed_y: float = 0.05
## 按钮松开时的 Y 位置
@export var released_y: float = 0.1

var _bodies_on_button: int = 0
var _is_pressed: bool = false

@onready var _button_mesh: MeshInstance3D = $button
@onready var _button_light: OmniLight3D = $OmniLight3D
@onready var _detection_area: Area3D = $DetectionArea

var _released_color: Color


func _ready() -> void:
	_released_color = _button_light.light_color
	_detection_area.body_entered.connect(_on_body_entered)
	_detection_area.body_exited.connect(_on_body_exited)
	# 注册由 level.gd._ready 的白名单统一处理（button 需列入 rewindable_nodes）


func _exit_tree() -> void:
	if RewindManager:
		RewindManager.unregister_object(self)


func _on_body_entered(body: Node3D) -> void:
	if RewindManager and RewindManager.is_rewinding():
		return
	if not body.is_in_group(trigger_group):
		return
	_bodies_on_button += 1
	if _bodies_on_button == 1:
		_set_pressed(true)


func _on_body_exited(body: Node3D) -> void:
	if RewindManager and RewindManager.is_rewinding():
		return
	if not body.is_in_group(trigger_group):
		return
	_bodies_on_button -= 1
	if _bodies_on_button == 0:
		_set_pressed(false)


func _set_pressed(pressed: bool) -> void:
	if _is_pressed == pressed:
		return
	_is_pressed = pressed
	_apply_pressed_visual(pressed)
	if pressed:
		button_pressed.emit()
		print("[Button #%s] 按钮被压下" % get_instance_id())
	else:
		button_released.emit()
		print("[Button #%s] 按钮已松开" % get_instance_id())


## 仅更新视觉状态（材质/颜色/位置），不发信号。
## 供 _set_pressed 与倒带回放共用。
func _apply_pressed_visual(pressed: bool) -> void:
	if pressed:
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.albedo_color = pressed_color
		mat.emission_enabled = true
		mat.emission = pressed_color
		_button_mesh.material_override = mat
		_button_light.light_color = pressed_color
		_button_mesh.position.y = pressed_y
	else:
		_button_mesh.material_override = null
		_button_light.light_color = _released_color
		_button_mesh.position.y = released_y


# ===== 倒带状态接口 =====

func get_rewind_state() -> Dictionary:
	return {
		"position": global_position,
		"rotation": global_rotation,
		"is_pressed": _is_pressed
	}


## 倒带回放：恢复视觉状态，不发信号（避免触发 door 级联）。
## _bodies_on_button 重置为 0，倒带结束后由物理重新检测。
func set_rewind_state(data: Dictionary) -> void:
	global_position = data["position"]
	global_rotation = data["rotation"]
	_bodies_on_button = 0
	var pressed: bool = data["is_pressed"]
	if _is_pressed != pressed:
		_is_pressed = pressed
		_apply_pressed_visual(pressed)
