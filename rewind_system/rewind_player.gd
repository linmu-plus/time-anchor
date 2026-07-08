extends CharacterBody3D
## RewindPlayer: self-contained first-person controller with rewind mechanics.
## Drop rewind_player.tscn into any scene. Requires RewindManager autoload +
## "create_anchor" (Q) and "rewind" (R) input actions.

@export_group("Movement")
@export var base_speed: float = 7.0
@export var sprint_speed: float = 10.0
@export var jump_velocity: float = 4.5
@export var look_speed: float = 0.002
@export var has_gravity: bool = true

@export_group("Input Actions")
@export var input_left: String = "move_left"
@export var input_right: String = "move_right"
@export var input_forward: String = "move_up"
@export var input_back: String = "move_down"
@export var input_jump: String = "jump"
@export var input_sprint: String = "sprint"
@export var input_create_anchor: String = "create_anchor"
@export var input_rewind: String = "rewind"

@export_group("Rewind")
@export var rewind_hold_duration: float = 1.0
@export var sfx_bus_name: String = "Master"
@export var low_pass_cutoff_hz: float = 800.0

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var film_overlay: ColorRect = $UI/FilmOverlay
@onready var timeline: Control = $UI/Timeline
@onready var rewind_sfx: AudioStreamPlayer = $RewindSFX
@onready var anchor_sfx: AudioStreamPlayer = $AnchorSFX

var _look_rotation: Vector2
var _rewind_hold_timer: float = 0.0
var _mouse_captured: bool = false
var _low_pass_effect: AudioEffectLowPassFilter = null
var _low_pass_bus_idx: int = -1
var _low_pass_effect_idx: int = -1


func _ready() -> void:
	RewindManager.register_object(self)
	RewindManager.rewind_started.connect(_on_rewind_start)
	RewindManager.rewind_finished.connect(_on_rewind_finish)
	RewindManager.anchor_created.connect(_on_anchor_created)
	_look_rotation.y = rotation.y
	_look_rotation.x = head.rotation.x
	film_overlay.visible = false
	timeline.modulate.a = 0.0
	_capture_mouse()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _mouse_captured:
			_release_mouse()
		else:
			_capture_mouse()
	if _mouse_captured and event is InputEventMouseMotion:
		_rotate_look(event.relative)
	if not RewindManager.is_rewinding() and event.is_action_pressed(input_create_anchor):
		RewindManager.create_manual_anchor(global_position)


func _process(delta: float) -> void:
	if RewindManager.is_rewinding():
		timeline.modulate.a = 1.0
		timeline.update_timeline()
		return
	if Input.is_action_pressed(input_rewind):
		_rewind_hold_timer += delta
		var hold_ratio: float = clamp(_rewind_hold_timer / rewind_hold_duration, 0.0, 1.0)
		timeline.modulate.a = hold_ratio
		timeline.update_timeline()
		if _rewind_hold_timer >= rewind_hold_duration:
			RewindManager.start_rewind_sequence()
			_rewind_hold_timer = 0.0
	else:
		_rewind_hold_timer = 0.0
		if timeline.modulate.a > 0.0:
			timeline.modulate.a = max(0.0, timeline.modulate.a - delta * 3.0)
			if timeline.modulate.a > 0.0:
				timeline.update_timeline()


func _physics_process(delta: float) -> void:
	if RewindManager.is_rewinding():
		return
	if has_gravity and not is_on_floor():
		velocity += get_gravity() * delta
	if Input.is_action_just_pressed(input_jump) and is_on_floor():
		velocity.y = jump_velocity
	var speed: float = sprint_speed if Input.is_action_pressed(input_sprint) else base_speed
	var input_dir: Vector2 = Input.get_vector(input_left, input_right, input_forward, input_back)
	var move_dir: Vector3 = (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	if move_dir:
		velocity.x = move_dir.x * speed
		velocity.z = move_dir.z * speed
	else:
		velocity.x = move_toward(velocity.x, 0, speed)
		velocity.z = move_toward(velocity.z, 0, speed)
	move_and_slide()


func _rotate_look(rot_input: Vector2) -> void:
	_look_rotation.x -= rot_input.y * look_speed
	_look_rotation.x = clamp(_look_rotation.x, deg_to_rad(-85), deg_to_rad(85))
	_look_rotation.y -= rot_input.x * look_speed
	transform.basis = Basis()
	rotate_y(_look_rotation.y)
	head.transform.basis = Basis()
	head.rotate_x(_look_rotation.x)


func _capture_mouse() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	_mouse_captured = true


func _release_mouse() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_mouse_captured = false


# --- Rewind state interface (called by RewindManager) ---
func get_rewind_state() -> Dictionary:
	return {
		"position": global_position,
		"velocity": velocity,
		"look_rotation": _look_rotation
	}


func set_rewind_state(data: Dictionary) -> void:
	global_position = data["position"]
	velocity = data["velocity"]
	_look_rotation = data["look_rotation"]
	transform.basis = Basis()
	rotate_y(_look_rotation.y)
	head.transform.basis = Basis()
	head.rotate_x(_look_rotation.x)


# --- Rewind callbacks ---
func _on_rewind_start() -> void:
	_release_mouse()
	film_overlay.visible = true
	var mat: ShaderMaterial = film_overlay.material as ShaderMaterial
	if mat:
		mat.set_shader_parameter("scanline_intensity", 0.05)
		mat.set_shader_parameter("snow_intensity", 0.08)
	_start_rewind_audio()


func _on_rewind_finish() -> void:
	film_overlay.visible = false
	_capture_mouse()
	_stop_rewind_audio()


func _on_anchor_created(_pos: Vector3) -> void:
	if anchor_sfx and anchor_sfx.stream:
		anchor_sfx.play()


# --- Audio ---
func _start_rewind_audio() -> void:
	_low_pass_bus_idx = AudioServer.get_bus_index(sfx_bus_name)
	if _low_pass_bus_idx >= 0:
		_low_pass_effect = AudioEffectLowPassFilter.new()
		_low_pass_effect.cutoff_hz = low_pass_cutoff_hz
		_low_pass_effect_idx = AudioServer.get_bus_effect_count(_low_pass_bus_idx)
		AudioServer.add_bus_effect(_low_pass_bus_idx, _low_pass_effect)
	if rewind_sfx and rewind_sfx.stream:
		rewind_sfx.play()


func _stop_rewind_audio() -> void:
	if _low_pass_bus_idx >= 0 and _low_pass_effect_idx >= 0:
		AudioServer.remove_bus_effect(_low_pass_bus_idx, _low_pass_effect_idx)
	_low_pass_effect = null
	_low_pass_bus_idx = -1
	_low_pass_effect_idx = -1
	if rewind_sfx and rewind_sfx.stream:
		rewind_sfx.stop()
