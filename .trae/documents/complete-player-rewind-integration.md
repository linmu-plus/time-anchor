# 完成 player.gd 倒带系统集成

## 摘要

迁移 `/rewind_system` 和 `/UI` 到本项目的工作已接近完成。所有外围配置（Autoload、输入映射、关卡配置、启动入口、暂停行为）和所有可倒带物体（rewindable_item.gd、button.gd、door.gd、frame.gd）均已就绪。**唯一剩余工作** 是完成 [player.gd](file:///f:/godot_project/2026ciga-gamejam/demo-1/scenes/player/player.gd) 的倒带逻辑集成：将 [rewind_player.gd](file:///f:/godot_project/2026ciga-gamejam/demo-1/rewind_system/rewind_player.gd) 中的倒带机制移植到现有 player.gd，同时保留全部拾取/下蹲/第三人称功能。

## 当前状态分析

### 已完成（无需修改）

| 文件 | 状态 |
|------|------|
| [project.godot](file:///f:/godot_project/2026ciga-gamejam/demo-1/project.godot) | ✅ main_scene=boot.tscn, autoload(RewindManager+LineWorldUI), input(pause_menu/create_anchor/rewind) |
| [rewind_manager.gd](file:///f:/godot_project/2026ciga-gamejam/demo-1/rewind_system/rewind_manager.gd) | ✅ 完整（环形缓冲+状态机+锚点+非线性倒带） |
| [rewindable_item.gd](file:///f:/godot_project/2026ciga-gamejam/demo-1/rewind_system/rewindable_item.gd) | ✅ 含框内冻结逻辑 |
| [timeline_ui.gd](file:///f:/godot_project/2026ciga-gamejam/demo-1/rewind_system/timeline_ui.gd) | ✅ update_timeline() + modulate.a 渐显 |
| [film_overlay.gdshader](file:///f:/godot_project/2026ciga-gamejam/demo-1/rewind_system/film_overlay.gdshader) | ✅ scanline+snow 滤镜 |
| [frame.gd](file:///f:/godot_project/2026ciga-gamejam/demo-1/scenes/models/frame.gd) | ✅ add_to_group("frame") + contains_all_points() |
| [button.gd](file:///f:/godot_project/2026ciga-gamejam/demo-1/scenes/models/button.gd) | ✅ register + get/set_rewind_state（不发信号） |
| [door.gd](file:///f:/godot_project/2026ciga-gamejam/demo-1/scenes/models/door.gd) | ✅ register + get/set_rewind_state（不发信号） |
| [removable-01.tscn](file:///f:/godot_project/2026ciga-gamejam/demo-1/scenes/models/removable/removable-01.tscn) | ✅ 挂载 rewindable_item.gd |
| [anchor.tscn](file:///f:/godot_project/2026ciga-gamejam/demo-1/scenes/models/removable/anchor.tscn) | ✅ 挂载 rewindable_item.gd |
| [player.tscn](file:///f:/godot_project/2026ciga-gamejam/demo-1/scenes/player/player.tscn) | ✅ 含 RewindUI/FilmOverlay + Timeline + RewindSFX + AnchorSFX 节点 |
| [game_ui_config.json](file:///f:/godot_project/2026ciga-gamejam/demo-1/UI/config/game_ui_config.json) | ✅ 6 关卡条目，#1 解锁，均指向 level-01.tscn |
| [boot.tscn](file:///f:/godot_project/2026ciga-gamejam/demo-1/UI/boot.tscn) | ✅ 空 Node，autoload 覆盖显示菜单 |

### 待完成

[player.gd](file:///f:/godot_project/2026ciga-gamejam/demo-1/scenes/player/player.gd) 已添加 `@export_group("倒带")` 参数组（5 个参数，行 82-92）和倒带内部变量/@onready 引用（行 126-139），但**方法体尚未集成倒带逻辑**。需要修改/新增以下方法：

1. `_ready()`（行 160-176）— 末尾追加倒带初始化
2. `_unhandled_input()`（行 179-211）— 删除 ESC 处理、添加倒带守卫、添加 Q 键
3. 新增 `_process(delta)` — R 键长按、时间轴渐显、触发倒带
4. `_physics_process()`（行 214-322）— 开头添加倒带守卫
5. 新增 `get_rewind_state()` / `set_rewind_state()` — 玩家状态接口
6. 新增 `_on_rewind_start()` / `_on_rewind_finish()` / `_on_anchor_created()` — 回调
7. 新增 `_start_rewind_audio()` / `_stop_rewind_audio()` — 音频处理

## 提议的修改

所有修改集中在 [player.gd](file:///f:/godot_project/2026ciga-gamejam/demo-1/scenes/player/player.gd)。

### 修改 1：`_ready()` 末尾追加倒带初始化

**位置**：行 176（`_pickup_ray.target_position = ...` 之后）

**追加代码**：
```gdscript
	# ===== 倒带系统初始化 =====
	# 清除 autoload 跨场景残留的历史记录，重新建立初始锚点
	RewindManager.clear_history()
	RewindManager.register_object(self)
	RewindManager.rewind_started.connect(_on_rewind_start)
	RewindManager.rewind_finished.connect(_on_rewind_finish)
	RewindManager.anchor_created.connect(_on_anchor_created)
	# 倒带 UI 初始隐藏
	_film_overlay.visible = false
	_timeline.modulate.a = 0.0
```

**原因**：每次玩家场景加载（进入关卡）时清除上一关的历史，注册自己为可倒带物体，连接回调，隐藏倒带遮罩与时间轴。

### 修改 2：`_unhandled_input()` 删除 ESC、添加守卫与 Q 键

**位置**：行 179-211

**修改点**：
- **删除** 行 197-199（`ui_cancel` ESC 处理）— ESC 已由 game_ui 的 `pause_menu` 统一管理，game_ui 在 `_input` 阶段消费该事件，不会到达 `_unhandled_input`，此为死代码，删除避免混淆。
- **在鼠标捕获分支后添加倒带守卫**：倒带进行中不处理拾取/视角输入。
- **添加 Q 键创建锚点**：非倒带状态下按 Q 创建手动锚点。

**修改后完整方法**：
```gdscript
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
	if event is InputEventMouseMotion:
		_yaw -= event.relative.x * mouse_sensitivity_x
		_pitch -= event.relative.y * mouse_sensitivity_y
		_pitch = clampf(_pitch, deg_to_rad(min_pitch), deg_to_rad(max_pitch))

	# 切换第三视角相机的开启/关闭
	if event.is_action_pressed(toggle_third_person_action):
		third_person_enabled = !third_person_enabled
		_third_person_container.visible = third_person_enabled

	# Q 键创建手动锚点
	if event.is_action_pressed(create_anchor_action):
		RewindManager.create_manual_anchor(global_position)

	# 左键拾取/放下物体
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _held_object:
			_drop_object()
		else:
			_try_pickup()
```

### 修改 3：新增 `_process(delta)`

**位置**：在 `_unhandled_input()` 与 `_physics_process()` 之间（行 211 之后）

**新增代码**：
```gdscript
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
```

**原因**：
- 倒带期间保持时间轴满透明度并刷新（显示回退进度）。
- 长按 R 渐显时间轴作为"正在充能"的视觉反馈。
- 达到阈值时先放下手持物（避免倒带期间手持物被 RewindManager 强制 set_rewind_state 导致物理冲突），再触发倒带。
- 松开 R 后时间轴平滑淡出。

### 修改 4：`_physics_process()` 开头添加倒带守卫

**位置**：行 214（`func _physics_process(delta: float) -> void:` 之后第一行）

**追加代码**：
```gdscript
	# 倒带进行中：跳过玩家自身移动/物理逻辑，由 RewindManager 通过 set_rewind_state 恢复状态
	if RewindManager.is_rewinding():
		return
```

**原因**：倒带期间玩家的位置/旋转由 RewindManager 通过 `set_rewind_state` 设置，不能让 `_physics_process` 的移动逻辑覆盖。

### 修改 5：新增 `get_rewind_state()` / `set_rewind_state()`

**位置**：文件末尾（`_drop_object()` 之后）

**新增代码**：
```gdscript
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
```

**设计决策**：
- 记录 `velocity`（CharacterBody3D 内置 Vector3）而非单独的 `_vertical_velocity`，恢复时从 `velocity.y` 反向同步。
- 记录 `_yaw`/`_pitch` 而非 rewind_player.gd 的 `_look_rotation`（Vector2），因为本 player.gd 用两个独立 float 管理视角。
- 记录 `_crouch_amount` 以保留下蹲状态。**不**在 `set_rewind_state` 中同步下蹲视觉（collision/mesh 变化），因为倒带期间 `_physics_process` 被跳过，倒带结束后的第一个物理帧会根据恢复的 `_crouch_amount` 自动同步视觉（lerp 目标值与 `_crouch_amount` 一致）。倒带期间的视觉偏差（约 1-2 秒）可接受。
- 立即应用旋转到 `rotation.y` 和 `_head.rotation.x`，避免倒带期间视角不跟随。
- **不**调用 `move_and_slide`，因为 `global_position` 已直接设置。

### 修改 6：新增倒带回调

**位置**：`set_rewind_state()` 之后

**新增代码**：
```gdscript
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


func _on_rewind_finish() -> void:
	_film_overlay.visible = false
	# 重新捕获鼠标，恢复游戏操控
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_stop_rewind_audio()


func _on_anchor_created(_pos: Vector3) -> void:
	if _anchor_sfx and _anchor_sfx.stream:
		_anchor_sfx.play()
```

**原因**：
- 倒带开始：显示胶片滤镜、释放鼠标（防止 `_unhandled_input` 累积 yaw/pitch）、启动低通音频。
- 倒带结束：隐藏胶片滤镜、重新捕获鼠标、停止低通音频。
- 锚点创建：播放锚点音效。

### 修改 7：新增音频处理

**位置**：`_on_anchor_created()` 之后

**新增代码**：
```gdscript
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
```

**原因**：与 [rewind_player.gd](file:///f:/godot_project/2026ciga-gamejam/demo-1/rewind_system/rewind_player.gd) 行 169-186 完全一致，直接移植。

## 假设与决策

1. **player 不设 `process_mode = PROCESS_MODE_ALWAYS`**：保持默认 INHERIT。倒带期间游戏树不暂停（暂停只在 pause_menu 打开时），player 的 `_process`/`_physics_process` 正常运行。RewindManager 是 ALWAYS，确保即使暂停也能完成进行中的倒带。pause_menu 打开时无法触发新倒带（player._process 被暂停），符合预期。

2. **ESC 处理完全交给 game_ui**：game_ui 在 `_input` 阶段（早于 `_unhandled_input`）消费 `pause_menu` 事件，player 的 `ui_cancel` 检查是死代码，删除。

3. **下蹲视觉不在 `set_rewind_state` 同步**：倒带期间 `_physics_process` 被跳过，下蹲的 collision/mesh 视觉不更新。倒带结束后第一个物理帧自动同步。1-2 秒的视觉偏差可接受，避免在 `set_rewind_state` 中重复下蹲逻辑。

4. **倒带触发时先放下手持物**：`_process` 中检测到长按 R 达阈值时，先调 `_drop_object()` 再 `start_rewind_sequence()`。原因：RewindManager 会通过 `set_rewind_state` 强制设置手持物的位置（手持物是 rewindable_item），与 player 的手持跟随逻辑（`_held_object.linear_velocity = offset * hold_spring`）冲突。

5. **记录的状态字段**：`position`、`velocity`(Vector3)、`yaw`、`pitch`、`crouch_amount`。比 rewind_player.gd 多记录 `crouch_amount`（下蹲状态），不记录 `look_rotation`（本脚本用 yaw/pitch 分离管理）。

6. **框内冻结逻辑无需在 player.gd 处理**：玩家是 CharacterBody3D，不受 `rewindable_item.gd` 的框内冻结影响。frame 的 `contains_all_points` 仅由 `rewindable_item.gd` 调用，玩家不调用。玩家始终参与完整倒带。

## 验证步骤

完成修改后，执行以下验证：

1. **语法检查**：在 Godot 编辑器中打开 player.gd，确认无解析错误（特别注意类型注解 `ShaderMaterial`、`Dictionary` 等）。

2. **启动验证**：
   - 运行项目，应先看到 game_ui 的开始菜单（boot.tscn 为空 Node，LineWorldUI autoload 显示菜单）。
   - 点击"开始"→ 关卡选择 → 点击关卡 1 → 进入 level-01.tscn。

3. **倒带功能验证**：
   - 在关卡中移动、转身、下蹲、拾取物体。
   - 长按 R 键 1 秒 → 时间轴渐显 → 触发倒带（胶片滤镜出现、音频变闷、画面回退）。
   - 倒带结束后回到之前位置，胶片滤镜消失，音频恢复。

4. **锚点验证**：
   - 走几步后按 Q → 锚点音效响起 → 时间轴上出现锚点标记。
   - 长按 R 倒带 → 应倒退到最近的锚点（而非初始锚点）。

5. **暂停菜单验证**：
   - 按 ESC → 暂停菜单出现，鼠标可见。
   - 点击"继续"→ 恢复游戏，鼠标被捕获。
   - 倒带进行中按 ESC → 暂停菜单出现（RewindManager 继续运行），恢复后倒带可能已结束。

6. **手持物与倒带交互**：
   - 拾取物体后长按 R → 物体被放下 → 倒带正常进行。

7. **框内冻结验证**（如关卡中有 frame 实例）：
   - 将物体移入 frame 内 → 长按 R 倒带 → 物体回退到框内位置后停止回退（其他物体继续倒退）。
   - 注：当前 level-01.tscn 未放置 frame 实例，此功能为后续关卡预留。
