# 迁移 UI 系统与倒带系统实施计划

## Context

当前 Godot 4.6 第一人称 3D 游戏项目已有完整的玩家控制器（拾取/下蹲/第三人称）、按钮/门触发系统、固定框（frame）。现需将两套独立系统迁移接入：

1. **UI 系统**（`UI/` 目录）：主菜单/关卡选择/暂停菜单，程序化绘制风格，配置驱动。
2. **倒带系统**（`rewind_system/` 目录）：基于环形缓冲的录像回溯机制，含锚点系统、非线性倒带、胶片滤镜、时间轴 UI。

迁移目标：
- UI 系统作为 autoload 接入，主场景改为 `boot.tscn`，通过菜单进入关卡。
- 倒带逻辑**移植到现有 player.gd**（保留拾取/下蹲/第三人称全部功能），不替换 player。
- 可拾取物体（removable-01、anchor）+ 玩家 + 按钮 + 门参与倒带。
- **特殊需求**：物体完全处于固定框（frame）内时，倒带不再回退该物体（冻结在框内位置）。

---

## 一、project.godot 修改

### 1.1 [application] 段添加 main_scene

```ini
[application]
config/name="demo1"
config/features=PackedStringArray("4.6", "GL Compatibility")
config/icon="res://icon.svg"
run/main_scene="res://UI/boot.tscn"
```

### 1.2 新增 [autoload] 段（置于 [application] 之后）

```ini
[autoload]

RewindManager="*res://rewind_system/rewind_manager.gd"
LineWorldUI="*res://UI/game_ui.tscn"
```

RewindManager 放首位确保先于 UI 初始化。

### 1.3 [input] 段添加三个动作

- `pause_menu` -> Escape（physical_keycode=4194305）
- `create_anchor` -> Q（physical_keycode=81）
- `rewind` -> R（physical_keycode=82）

格式参照现有 `move_forward` 等条目的 `Object(InputEventKey,...)` 写法。

---

## 二、UI 系统配置

### 2.1 `UI/config/game_ui_config.json` 修改

保留 game_title/subtitle/author 文案不变。将所有 `levels[].scene` 改为 `res://scenes/levels/level-01/level-01.tscn`（当前仅此一关存在，2-6 关保持 locked 占位）。

### 2.2 `UI/boot.tscn` 不修改

当前是空 Node。LineWorldUI autoload 会自动加载并显示主菜单覆盖其上。玩家点"开始游戏"→选关→`change_scene_to_file` 加载 level-01。

### 2.3 暂停行为

`game_ui.gd` 已设 `process_mode = PROCESS_MODE_ALWAYS` + `get_tree().paused = true`。现有 player.gd 默认 `process_mode = INHERIT`，暂停时停止处理——符合预期。RewindManager 也是 `PROCESS_MODE_ALWAYS`，暂停时仍运行（边缘情况：倒带中按 Escape 暂停，倒带会继续，非阻塞问题）。

---

## 三、倒带系统 — frame.gd 修改

文件：`scenes/models/frame.gd`

### 3.1 _ready() 添加分组注册

在 `if not Engine.is_editor_hint():` 块内首行添加：
```gdscript
add_to_group("frame")
```

### 3.2 新增 AABB 包含检测方法

文件末尾添加。利用 `global_transform.affine_inverse()` 将世界点转入局部空间，BoxMesh 本地边界为 `(-0.5, 0.5)`，scale 已含于 transform：

```gdscript
func contains_all_points(world_points: Array) -> bool:
    var inv: Transform3D = global_transform.affine_inverse()
    var half: Vector3 = Vector3(0.5, 0.5, 0.5)
    for wp: Vector3 in world_points:
        var lp: Vector3 = inv * wp
        if lp.x < -half.x or lp.x > half.x: return false
        if lp.y < -half.y or lp.y > half.y: return false
        if lp.z < -half.z or lp.z > half.z: return false
    return true
```

---

## 四、倒带系统 — rewindable_item.gd 修改

文件：`rewind_system/rewindable_item.gd`

### 4.1 新增成员变量

```gdscript
var _rewind_frozen: bool = false  # 框内冻结：本次倒带后续不再回溯
```

### 4.2 _ready() 连接 rewind_started 信号

```gdscript
func _ready() -> void:
    add_to_group("rewindable")
    _original_freeze = freeze
    _original_freeze_mode = freeze_mode
    RewindManager.register_object(self)
    RewindManager.rewind_started.connect(_on_rewind_started)

func _on_rewind_started() -> void:
    _rewind_frozen = false  # 每次倒带重置
```

### 4.3 修改 set_rewind_state() — 框内冻结逻辑

**关键语义**：先应用目标帧状态（让物体到达框内位置），再检测是否在框内。若在框内则置冻结标志，后续更早的帧不再回退此物体。这样物体冻结在框内位置，符合"物品完全处于固定框内时后续不再倒退"的意图。

```gdscript
func set_rewind_state(data: Dictionary) -> void:
    if _rewind_frozen:
        return
    var target_pos: Vector3 = data["position"]
    var target_rot: Vector3 = data["rotation"]
    # 先应用状态（让物体到达目标帧位置）
    freeze = true
    freeze_mode = FREEZE_MODE_KINEMATIC
    global_position = target_pos
    global_rotation = target_rot
    linear_velocity = data["linear_velocity"]
    angular_velocity = data["angular_velocity"]
    sleeping = data["sleeping"]
    _did_restore = false
    # 应用后检测：若完全在框内，冻结，后续不再回退
    if _target_inside_any_frame(target_pos, target_rot):
        _rewind_frozen = true
```

### 4.4 新增框内检测辅助方法

计算物体 OBB 8 角点世界坐标，遍历 "frame" 组调用 `contains_all_points`：

```gdscript
const _SHAPE_HALF_EXTENT_FALLBACK: Vector3 = Vector3(0.5, 0.5, 0.5)

func _target_inside_any_frame(target_pos: Vector3, target_rot: Vector3) -> bool:
    var frames: Array = get_tree().get_nodes_in_group("frame")
    if frames.is_empty():
        return false
    var local_half: Vector3 = _local_half_extent()
    var basis: Basis = Basis.from_euler(target_rot)
    var corners: Array = []
    for sx in [-1.0, 1.0]:
        for sy in [-1.0, 1.0]:
            for sz in [-1.0, 1.0]:
                corners.append(target_pos + basis * Vector3(local_half.x * sx, local_half.y * sy, local_half.z * sz))
    for f in frames:
        if f.has_method("contains_all_points") and f.contains_all_points(corners):
            return true
    return false

func _local_half_extent() -> Vector3:
    # 遍历 CollisionShape3D 子节点，合并 AABB 取半尺寸
    # 支持 BoxShape3D / SphereShape3D / CapsuleShape3D
    # fallback Vector3(0.5, 0.5, 0.5)
    ...

func _shape_half_extent(shape: Shape3D) -> Vector3:
    # 按 shape 类型返回半尺寸
    ...
```

---

## 五、可拾取物体场景修改

### 5.1 `scenes/models/removable/removable-01.tscn`

添加 ext_resource 引用 `res://rewind_system/rewindable_item.gd`，根节点 RemovableBody 添加 `script = ExtResource(...)`。保留原有 groups=["pickupable","button_trigger"]（rewindable 分组由脚本 _ready 自动加入）。

### 5.2 `scenes/models/removable/anchor.tscn`

同上处理。

---

## 六、button.gd 修改（StaticBody3D 状态接口）

文件：`scenes/models/button.gd`

### 6.1 _ready() 末尾添加注册

```gdscript
RewindManager.register_object(self)
```

### 6.2 新增 _exit_tree()

```gdscript
func _exit_tree() -> void:
    if RewindManager:
        RewindManager.unregister_object(self)
```

### 6.3 _on_body_entered/_on_body_exited 添加倒带守卫

方法首行添加：
```gdscript
if RewindManager and RewindManager.is_rewinding():
    return
```

### 6.4 重构 _set_pressed() 分离视觉更新

抽取 `_apply_pressed_visual(pressed: bool)` 仅更新材质/颜色/位置，不发信号。`_set_pressed` 调用它并发射信号。

### 6.5 新增状态接口

```gdscript
func get_rewind_state() -> Dictionary:
    return {"position": global_position, "rotation": global_rotation, "is_pressed": _is_pressed}

func set_rewind_state(data: Dictionary) -> void:
    global_position = data["position"]
    global_rotation = data["rotation"]
    _bodies_on_button = 0  # 重置；倒带后由物理重新检测
    var pressed: bool = data["is_pressed"]
    if _is_pressed != pressed:
        _is_pressed = pressed
        _apply_pressed_visual(pressed)  # 不发信号，避免触发 door 级联
```

button 不加入 "rewindable" 组，`restore_physics` group call 不触及它（StaticBody3D 无需恢复物理状态）。

---

## 七、door.gd 修改（Node3D 状态接口）

文件：`scenes/models/door.gd`

### 7.1 _ready() 末尾添加注册

```gdscript
RewindManager.register_object(self)
```

### 7.2 新增 _exit_tree()（同 button）

### 7.3 重构 _do_open/_do_close 分离状态更新

抽取 `_apply_door_state(open: bool)` 仅更新碰撞/材质/PassageArea，不发信号。

### 7.4 新增状态接口

```gdscript
func get_rewind_state() -> Dictionary:
    return {"position": global_position, "rotation": global_rotation, "is_open": _is_open}

func set_rewind_state(data: Dictionary) -> void:
    global_position = data["position"]
    global_rotation = data["rotation"]
    var should_be_open: bool = data["is_open"]
    if _is_open != should_be_open:
        _is_open = should_be_open
        _apply_door_state(should_be_open)  # 不发信号
```

door 不加入 "rewindable" 组。

---

## 八、player.tscn 节点层级修改

文件：`scenes/player/player.tscn`

### 8.1 新增 ext_resource + sub_resource

- Shader: `res://rewind_system/film_overlay.gdshader`
- Script: `res://rewind_system/timeline_ui.gd`
- AudioStream: `res://rewind_system/assets/磁带倒带的声音.mp3`
- ShaderMaterial（引用上述 shader，scanline_intensity=0.05, snow_intensity=0.08）

### 8.2 在 CanStandUpCast 之后添加节点

```
player
├── ... (现有子节点)
├── RewindUI (CanvasLayer, layer=50)
│   ├── FilmOverlay (ColorRect, 全屏 PRESET_FULL_RECT, mouse_filter=IGNORE, material=ShaderMaterial)
│   └── Timeline (Control, 中下方 800×40, mouse_filter=IGNORE, script=timeline_ui.gd)
├── RewindSFX (AudioStreamPlayer, stream=磁带倒带的声音.mp3)
└── AnchorSFX (AudioStreamPlayer, 无 stream)
```

layer=50 高于游戏视口（0），低于 LineWorldUI（100），胶片滤镜覆盖游戏但不遮挡菜单。

---

## 九、player.gd 修改（核心集成）

文件：`scenes/player/player.gd`

### 9.1 新增 @export_group("倒带")

```gdscript
@export var create_anchor_action: StringName = &"create_anchor"
@export var rewind_action: StringName = &"rewind"
@export var rewind_hold_duration: float = 1.0
@export var sfx_bus_name: String = "Master"
@export var low_pass_cutoff_hz: float = 800.0
```

### 9.2 新增内部变量 + @onready 引用

```gdscript
var _rewind_hold_timer: float = 0.0
var _low_pass_effect: AudioEffectLowPassFilter = null
var _low_pass_bus_idx: int = -1
var _low_pass_effect_idx: int = -1

@onready var _film_overlay: ColorRect = $RewindUI/FilmOverlay
@onready var _timeline: Control = $RewindUI/Timeline
@onready var _rewind_sfx: AudioStreamPlayer = $RewindSFX
@onready var _anchor_sfx: AudioStreamPlayer = $AnchorSFX
```

### 9.3 _ready() 末尾添加倒带初始化

```gdscript
RewindManager.clear_history()  # 切关清历史，创建新初始锚点
RewindManager.register_object(self)
RewindManager.rewind_started.connect(_on_rewind_start)
RewindManager.rewind_finished.connect(_on_rewind_finish)
RewindManager.anchor_created.connect(_on_anchor_created)
_film_overlay.visible = false
_timeline.modulate.a = 0.0
```

### 9.4 _unhandled_input() 修改

- **删除** ESC 释放鼠标逻辑（Escape 现由 game_ui 的 pause_menu 处理）
- **删除** "鼠标未捕获时点击重新捕获"逻辑（game_ui 恢复游戏时会捕获鼠标）
- **新增** 倒带期间屏蔽所有输入：`if RewindManager.is_rewinding(): return`
- **新增** Q 键创建锚点：`if event.is_action_pressed(create_anchor_action): RewindManager.create_manual_anchor(global_position)`

### 9.5 新增 _process(delta)

负责 R 键长按检测、时间轴渐显、触发倒带：

```gdscript
func _process(delta: float) -> void:
    if RewindManager.is_rewinding():
        _timeline.modulate.a = 1.0
        _timeline.update_timeline()
        return
    if Input.is_action_pressed(rewind_action):
        _rewind_hold_timer += delta
        _timeline.modulate.a = clampf(_rewind_hold_timer / rewind_hold_duration, 0.0, 1.0)
        _timeline.update_timeline()
        if _rewind_hold_timer >= rewind_hold_duration:
            if is_instance_valid(_held_object):
                _drop_object()  # 倒带前放下手持物，避免 top_level/gravity=0 干扰
            RewindManager.start_rewind_sequence()
            _rewind_hold_timer = 0.0
    else:
        _rewind_hold_timer = 0.0
        if _timeline.modulate.a > 0.0:
            _timeline.modulate.a = maxf(0.0, _timeline.modulate.a - delta * 3.0)
            if _timeline.modulate.a > 0.0:
                _timeline.update_timeline()
```

### 9.6 _physics_process() 开头添加守卫

```gdscript
if RewindManager.is_rewinding():
    return
```

### 9.7 新增状态接口（玩家用 _yaw/_pitch，非 _look_rotation）

```gdscript
func get_rewind_state() -> Dictionary:
    return {
        "position": global_position,
        "velocity": velocity,
        "vertical_velocity": _vertical_velocity,
        "yaw": _yaw,
        "pitch": _pitch,
        "crouch_amount": _crouch_amount
    }

func set_rewind_state(data: Dictionary) -> void:
    global_position = data["position"]
    velocity = data["velocity"]
    _vertical_velocity = data.get("vertical_velocity", 0.0)
    _yaw = data["yaw"]
    _pitch = data["pitch"]
    _crouch_amount = data.get("crouch_amount", 0.0)
    rotation.y = _yaw
    _head.rotation.x = _pitch
    # 同步下蹲视觉/collision
    var height_offset: float = crouch_height * _crouch_amount
    _collision_shape.height = _stand_collision_height - height_offset
    _body_collision.position.y = _STAND_BODY_Y - height_offset * 0.5
    _body_capsule_mesh.height = _stand_collision_height - height_offset
    _body_mesh.position.y = _STAND_BODY_Y - height_offset * 0.5
    _head.position.y = _STAND_HEAD_Y - height_offset
```

玩家不加入 "rewindable" 组（CharacterBody3D 无 freeze 需恢复）。

### 9.8 新增倒带回调 + 音频处理

```gdscript
func _on_rewind_start() -> void:
    Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
    _film_overlay.visible = true
    var mat: ShaderMaterial = _film_overlay.material as ShaderMaterial
    if mat:
        mat.set_shader_parameter("scanline_intensity", 0.05)
        mat.set_shader_parameter("snow_intensity", 0.08)
    _start_rewind_audio()

func _on_rewind_finish() -> void:
    _film_overlay.visible = false
    Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
    _stop_rewind_audio()

func _on_anchor_created(_pos: Vector3) -> void:
    if _anchor_sfx and _anchor_sfx.stream:
        _anchor_sfx.play()

func _start_rewind_audio() -> void:
    # 添加 AudioEffectLowPassFilter 到 sfx_bus_name 总线 + 播放 _rewind_sfx
    ...

func _stop_rewind_audio() -> void:
    # 移除低通 effect + 停止 _rewind_sfx
    ...
```

---

## 十、不修改的文件

- `rewind_system/rewind_manager.gd` — 已完整，直接用
- `rewind_system/timeline_ui.gd` — 已完整，直接用
- `rewind_system/film_overlay.gdshader` — 已完整，直接用
- `rewind_system/rewind_player.gd` / `.tscn` — 仅作参考，不接入项目
- `rewind_system/rewindable_barrel.tscn` — 演示用例，忽略
- `UI/game_ui.gd` / `.tscn` / `theme/` / `widgets/` — 已完整，直接用

---

## 十一、验证步骤

### 11.1 UI 验证
1. 启动 → 加载 boot.tscn（空场景）→ LineWorldUI autoload 显示主菜单
2. 标题 "LINE\nWORLD"、副标题、作者文案正确显示
3. "开始游戏" → 关卡选择 → 点关卡 1 → 黑屏淡入 → 加载 level-01.tscn → 鼠标捕获
4. 游戏中按 Escape → 暂停菜单弹出 → "继续游戏" → 鼠标重新捕获，游戏恢复
5. "重新开始" / "返回主菜单" 功能正常

### 11.2 倒带验证
1. 进入 level-01，自由移动几秒
2. 按 Q 创建锚点（控制台无报错）
3. 按住 R → 时间轴从透明渐显（约 1 秒）
4. 倒带触发：胶片滤镜出现 + 声音变闷（低通）+ 倒带音效 + 鼠标释放
5. 玩家 + 可拾取物体 + 按钮 + 门都回溯到锚点状态
6. 倒带结束 → 滤镜消失 + 鼠标捕获 + 音效停止

### 11.3 框内不倒带验证
1. 将 removable-01 推入 frame 内部（完全进入）
2. 按 Q 创建锚点，移动玩家离开
3. 按住 R 倒带 → 物体回退到框内位置时冻结，不再继续回退
4. 玩家和其他物体继续倒带

### 11.4 拾取/倒带冲突验证
1. 拾取物体（左键）
2. 按住 R → 物体被放下 → 1 秒后倒带触发，物体正常参与回溯

### 11.5 按钮/门倒带验证
1. 物体放按钮上 → 按钮压下 → 门打开
2. 按 Q 创建锚点
3. 移开物体 → 按钮弹起 → 门关闭
4. 倒带 → 按钮和门回溯到锚点状态，不发射信号（不触发级联开门/关门）

---

## 十二、关键风险与缓解

1. **autoload 初始化顺序**：RewindManager 放 autoload 首位，确保 `_ready` 先于 player 执行。`clear_history()` 在 player._ready 调用时 RewindManager 已初始化。
2. **button._bodies_on_button 计数器**：倒带后重置为 0，物理检测下一帧重新累加。`_set_pressed` 因 `_is_pressed == pressed` 提前返回，不会重复发信号。
3. **暂停期间倒带继续**：RewindManager 是 PROCESS_MODE_ALWAYS。倒带中按 Escape 暂停，倒带会继续完成。非阻塞问题，可选后续优化。
4. **手持物与倒带冲突**：_process 中检测到倒带触发时先调 `_drop_object()`，恢复 gravity_scale 和 top_level。
5. **frame.gd @tool 与分组**：`add_to_group("frame")` 在 `if not Engine.is_editor_hint()` 守卫内，仅运行时执行。
6. **AudioServer effect 索引**：本项目无其他音频 effect 操作，索引错位风险极低。

---

## 关键实施文件（按修改优先级）

1. `project.godot` — autoload + main_scene + input
2. `UI/config/game_ui_config.json` — levels 路径
3. `scenes/models/frame.gd` — "frame" 分组 + contains_all_points
4. `rewind_system/rewindable_item.gd` — 框内冻结逻辑
5. `scenes/models/removable/removable-01.tscn` + `anchor.tscn` — 挂载脚本
6. `scenes/models/button.gd` — 状态接口 + 注册
7. `scenes/models/door.gd` — 状态接口 + 注册
8. `scenes/player/player.tscn` — RewindUI/SFX 节点
9. `scenes/player/player.gd` — 核心集成（最大改动）
