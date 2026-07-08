extends Node
## RewindManager (Autoload Singleton)
## Core rewind system: ring-buffer history, state machine, anchors, non-linear rewind.
## Drop into any project: register as autoload, call register_object() on rewindable nodes.

signal rewind_started
signal rewind_finished
signal anchor_created(position: Vector3)
signal anchor_removed

## Maximum history duration in seconds.
@export var max_history_seconds: int = 600
## Peak rewind speed multiplier.
@export var max_rewind_speed: float = 4.0
## Fraction of the rewind spent accelerating (ease-in).
@export var ease_in_ratio: float = 0.15
## Fraction of the rewind spent decelerating (ease-out).
@export var ease_out_ratio: float = 0.15
## Maximum number of manual anchors (Q-created). Initial anchor is extra and permanent.
@export var max_manual_anchors: int = 10

var _max_frames: int = 0
# frame_index -> Dictionary { obj_instance_id: state_dict }
var _history: Dictionary = {}
var _oldest_frame: int = 0
var _newest_frame: int = 0
var _current_frame_index: int = 0

enum State { IDLE, REWINDING }
var _state: int = State.IDLE

# [{ frame_idx: int, is_initial: bool, position: Vector3 }]
var _anchors: Array = []
var _rewind_target_frame: int = 0
var _rewind_start_frame: int = 0
var _rewind_target_anchor: Dictionary = {}

var _rewindable_objects: Array = []
# obj_instance_id -> Vector3 (last recorded position, for idle detection)
var _last_positions: Dictionary = {}

## 调试开关：控制是否输出倒带系统日志（可在控制台用 [Rewind] 过滤）
const DEBUG_REWIND: bool = true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_max_frames = Engine.get_physics_ticks_per_second() * max_history_seconds
	_create_initial_anchor()


func _physics_process(delta: float) -> void:
	if _state == State.IDLE:
		_record_frame()
	elif _state == State.REWINDING:
		_process_rewind_logic(delta)


# --- Registration ---
func register_object(obj: Node) -> void:
	if not _rewindable_objects.has(obj):
		_rewindable_objects.append(obj)
		if DEBUG_REWIND:
			print("[Rewind] +register '%s' (id=%d, total=%d)" % [obj.name, obj.get_instance_id(), _rewindable_objects.size()])


func unregister_object(obj: Node) -> void:
	# Godot 4 的 Array.erase() 返回 void，需用 has() 预检查判断是否实际移除
	var was_registered: bool = _rewindable_objects.has(obj)
	_rewindable_objects.erase(obj)
	_last_positions.erase(obj.get_instance_id())
	if was_registered and DEBUG_REWIND:
		print("[Rewind] -unregister '%s' (id=%d, total=%d)" % [obj.name, obj.get_instance_id(), _rewindable_objects.size()])


## 调试辅助：查询某节点是否已注册（供 player.gd 验证拾取后重注册用）
func is_registered(obj: Node) -> bool:
	return _rewindable_objects.has(obj)


# --- Recording ---
func _record_frame() -> void:
	var frame_data: Dictionary = {}
	var any_moved: bool = false
	for obj in _rewindable_objects:
		# is_inside_tree() 守卫：场景切换瞬间，节点可能已 is_instance_valid
		# 但已被 remove_child 脱离场景树，此时 global_position 会返回
		# Transform3D()（即零位）污染历史记录——这正是"物体有时候不会回退"的根因。
		if is_instance_valid(obj) and obj.is_inside_tree() and obj.has_method("get_rewind_state"):
			var state: Dictionary = obj.get_rewind_state()
			var obj_id: int = obj.get_instance_id()
			frame_data[obj_id] = state
			var pos: Vector3 = state.get("position", Vector3.ZERO)
			if _last_positions.has(obj_id):
				if _last_positions[obj_id].distance_squared_to(pos) > 1e-6:
					any_moved = true
			else:
				any_moved = true
			_last_positions[obj_id] = pos
		elif DEBUG_REWIND:
			# 异常检测：注册列表中的对象不可记录（已脱离场景树/已释放/无接口）
			var name_str: String = String(obj.name) if is_instance_valid(obj) else "<freed>"
			print("[Rewind] SKIP record '%s' (valid=%s, in_tree=%s)" % [name_str, is_instance_valid(obj), is_instance_valid(obj) and obj.is_inside_tree()])
	# Skip recording when nothing moved (player + objects all stationary).
	if not any_moved and _history.size() > 0:
		return
	_history[_newest_frame] = frame_data
	_newest_frame += 1
	_current_frame_index = _newest_frame - 1
	# Trim oldest frames beyond the ring capacity.
	while _history.size() > _max_frames:
		_history.erase(_oldest_frame)
		_oldest_frame += 1
		_cleanup_expired_anchors()


# --- Anchors ---
func _create_initial_anchor() -> void:
	_anchors.clear()
	_add_anchor(true, Vector3.ZERO)


func create_manual_anchor(pos: Vector3) -> void:
	var manual_count: int = 0
	for a in _anchors:
		if not a["is_initial"]:
			manual_count += 1
	if manual_count >= max_manual_anchors:
		return
	_add_anchor(false, pos)
	anchor_created.emit(pos)


func _add_anchor(is_initial: bool, pos: Vector3) -> void:
	_anchors.append({
		"frame_idx": _current_frame_index,
		"is_initial": is_initial,
		"position": pos
	})


func _cleanup_expired_anchors() -> void:
	_anchors = _anchors.filter(func(a): return a["is_initial"] or a["frame_idx"] >= _oldest_frame)


func find_previous_anchor() -> Dictionary:
	if _anchors.is_empty():
		return {}
	var best: Dictionary = {}
	var min_dist: int = -1
	for anchor in _anchors:
		var dist: int = _current_frame_index - anchor["frame_idx"]
		if dist > 0 and (min_dist < 0 or dist < min_dist):
			min_dist = dist
			best = anchor
	return best


# --- Rewind ---
func start_rewind_sequence() -> void:
	var anchor_data: Dictionary = find_previous_anchor()
	if anchor_data.is_empty():
		if DEBUG_REWIND:
			print("[Rewind] start_rewind_sequence ABORT: no previous anchor found")
		return
	_rewind_target_frame = anchor_data["frame_idx"]
	_rewind_start_frame = _current_frame_index
	_rewind_target_anchor = anchor_data
	_state = State.REWINDING
	if DEBUG_REWIND:
		print("[Rewind] === START REWIND === target_frame=%d, start_frame=%d, history=%d frames, registered=%d objects" % [_rewind_target_frame, _rewind_start_frame, _history.size(), _rewindable_objects.size()])
	rewind_started.emit()


func _process_rewind_logic(_delta: float) -> void:
	var frames_remaining: int = _current_frame_index - _rewind_target_frame
	if frames_remaining <= 0:
		_finish_rewind()
		return
	var total_dist: float = float(_rewind_start_frame - _rewind_target_frame)
	if total_dist <= 0.0:
		_finish_rewind()
		return
	var progress: float = 1.0 - (float(frames_remaining) / total_dist)
	var step_size: int = 1
	if progress < ease_in_ratio:
		var t: float = progress / ease_in_ratio
		step_size = int(lerp(1.0, max_rewind_speed, t))
	elif progress > (1.0 - ease_out_ratio):
		var t: float = (progress - (1.0 - ease_out_ratio)) / ease_out_ratio
		step_size = int(lerp(max_rewind_speed, 1.0, t))
	else:
		step_size = int(max_rewind_speed)
	step_size = max(step_size, 1)

	var target_frame: int = _current_frame_index - step_size
	if target_frame < _rewind_target_frame:
		target_frame = _rewind_target_frame

	if _history.has(target_frame):
		_apply_frame_data(_history[target_frame])
		_current_frame_index = target_frame
	else:
		if _history.has(_rewind_target_frame):
			_apply_frame_data(_history[_rewind_target_frame])
			_current_frame_index = _rewind_target_frame
		_finish_rewind()


func _apply_frame_data(data: Dictionary) -> void:
	for obj_id in data:
		var obj = instance_from_id(obj_id)
		# is_inside_tree() 守卫：避免对已脱离场景树的节点调用 set_rewind_state
		# （如场景切换瞬间残留的引用），防止写入无效状态或触发引擎错误。
		if is_instance_valid(obj) and obj.is_inside_tree() and obj.has_method("set_rewind_state"):
			obj.set_rewind_state(data[obj_id])
		elif DEBUG_REWIND:
			# 异常检测：历史帧中的对象无法应用回退状态
			var name_str: String = String(obj.name) if is_instance_valid(obj) else "<freed>"
			print("[Rewind] SKIP apply obj_id=%d '%s' (valid=%s, in_tree=%s)" % [obj_id, name_str, is_instance_valid(obj), is_instance_valid(obj) and obj.is_inside_tree()])


func _finish_rewind() -> void:
	_state = State.IDLE
	# Discard the undone future timeline.
	var f: int = _rewind_target_frame + 1
	while f < _newest_frame:
		_history.erase(f)
		f += 1
	_newest_frame = _rewind_target_frame + 1
	_current_frame_index = _rewind_target_frame
	# Delete the consumed target anchor (manual only; initial is permanent).
	if not _rewind_target_anchor.is_empty() and not _rewind_target_anchor["is_initial"]:
		_anchors.erase(_rewind_target_anchor)
		anchor_removed.emit()
	# Drop any anchors that fell into the discarded future.
	_anchors = _anchors.filter(func(a): return a["frame_idx"] <= _rewind_target_frame)
	_rewind_target_anchor = {}
	get_tree().call_group("rewindable", "restore_physics")
	if DEBUG_REWIND:
		print("[Rewind] === FINISH REWIND === ended at frame=%d, history=%d frames remaining, anchors=%d" % [_current_frame_index, _history.size(), _anchors.size()])
	rewind_finished.emit()


func is_rewinding() -> bool:
	return _state == State.REWINDING


func get_state() -> int:
	return _state


func get_history_size() -> int:
	return _history.size()


## Clear all recorded history and anchors (e.g. on entering a new area).
func clear_history() -> void:
	_history.clear()
	_last_positions.clear()
	_oldest_frame = _newest_frame
	_current_frame_index = _newest_frame - 1
	_create_initial_anchor()


# --- Timeline UI helpers ---
func get_anchors() -> Array:
	return _anchors.duplicate(true)


func get_current_frame_index() -> int:
	return _current_frame_index


func get_initial_anchor_frame() -> int:
	for a in _anchors:
		if a["is_initial"]:
			return a["frame_idx"]
	return 0


func get_rewind_progress() -> float:
	if _state != State.REWINDING:
		return 0.0
	var total: float = float(_rewind_start_frame - _rewind_target_frame)
	if total <= 0.0:
		return 1.0
	var done: float = float(_rewind_start_frame - _current_frame_index)
	return clamp(done / total, 0.0, 1.0)


func get_rewind_start_frame() -> int:
	return _rewind_start_frame


func get_rewind_target_frame() -> int:
	return _rewind_target_frame


func get_previous_anchor() -> Dictionary:
	return find_previous_anchor()
