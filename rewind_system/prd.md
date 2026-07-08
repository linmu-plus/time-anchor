# Godot 4.6.3 第一人称3D游戏：倒带机制设计文档
## 1. 设计概览
本文档旨在提供一套完整的、符合 Godot 4.6.3 标准的第一人称 3D 游戏倒带功能实现方案。该方案基于“录像带回溯”原理，利用环形缓冲区存储物理帧状态，并结合非线性变速算法、老式电影滤镜视觉反馈以及音频总线处理，打造沉浸式的时光倒流体验。
### 核心机制
*   **时间线回溯**：通过逐帧记录物理状态（位置、旋转、速度），实现精确的历史还原。
*   **锚点系统**：
    *   **初始锚点**：游戏开始时自动生成，作为“无限重试”的基准点，永久保留，不可被清除。
    *   **手动锚点 (Q键)**：玩家随时生成的临时存档点。支持保存多个手动锚点，上限由独立变量 `max_manual_anchors`（默认 10）控制，便于后续动态修改。达到上限时拒绝创建新锚点。
    *   **倒退目标**：每次倒退固定回到「上一个锚点」（即当前时间之前最近的一个锚点，可能是手动锚点或初始锚点）。
    *   **锚点消耗**：倒退到手动锚点后，该手动锚点会被删除（一次性消耗）；倒退到初始锚点时不删除。
*   **非线性倒带**：倒带过程遵循“缓入 -> 匀速 -> 缓出”的速度曲线，而非生硬的线性回退。
*   **视听反馈**：
    *   **视觉**：老式电影胶片遮罩（暗角 + 噪点）。
    *   **交互**：长按 R 键 **1 秒** 触发倒带，期间锁定玩家控制。
    *   **时间轴 UI**：长按 R 时，屏幕中下方渐显一条时间轴（从全透明到不透明），实时渲染所有锚点与当前时间位置；倒带时“当前时间”手柄沿时间轴向左跟随倒带进度移动。
    *   **音频**：倒带过程中，音频总线会切换到“倒带”模式，播放倒带音效（具体音效待定）。
---
## 2. 性能、复杂度与存储策略
### 2.1 Windows 平台存储时长估算
在 Godot 4.6 + Jolt Physics 环境下，内存是主要瓶颈。
**计算模型**：
*   **帧率**：60 FPS (Physics Tick)。
*   **物体数量**：假设场景活跃物体（玩家 + 可互动物品）最大约 50 个。
*   **单帧数据**：每个物体记录 Position (12B) + Rotation (12B) + Velocity (12B) + AngularVel (12B) ≈ 50 Bytes。
*   **总开销**：考虑 Godot `Dictionary` 和 `Array` 的容器开销，实际每帧数据约 200-300 Bytes。
**结论**：
*   **1 分钟**：约 1 MB 数据。
*   **10 分钟**：约 10-15 MB 数据。
*   **推荐设计**：在普通 Windows PC (8GB+ RAM) 上，**安全存储时长为 10-15 分钟**。
*   **环形缓冲区**：实现一个最大帧数限制（如 60,000 帧），超过时自动丢弃最旧的数据，防止内存溢出。
### 2.2 关卡复杂度设计建议
为了平衡可玩性与性能：
1.  **选择性记录**：仅对加入了 `rewindable` 分组的物体（如 `RigidBody3D` 的箱子、关键门禁）进行记录。静态装饰物无需记录。
2.  **区域重置**：设计大型关卡时，利用加载门或传送点，在进入新区域时重置 `RewindManager` 的历史缓冲区。
3.  **物理优化**：使用 `Jolt Physics`，并为所有可倒带物体设置合理的碰撞形状，避免使用复杂的 `ConcavePolygonShape3D`。
---
## 3. 系统架构设计
系统由以下核心模块组成：
### 3.1 模块清单
1.  **`RewindManager` (Autoload 单例)**
    *   职责：全局状态机管理、历史数据存储（环形缓冲）、锚点管理、倒带速度计算。
    *   优先级：`PROCESS_MODE_ALWAYS`（即使暂停也需运行）。
2.  **`PlayerController` (CharacterBody3D)**
    *   职责：处理 Q/R 输入、时间轴渐显反馈、自身状态的捕获与恢复。
3.  **`Rewindable` (接口脚本)**
    *   职责：附加在需要倒带的物体上，提供 `get_state()` 和 `set_state()` 标准接口。
4.  **`FilmOverlay` (ShaderMaterial)**
    *   职责：老式电影遮罩特效。
5.  **`TimelineUI` (Control)**
    *   职责：实时渲染时间轴，显示历史锚点、上一个锚点（倒退目标）、当前时间手柄；倒带时手柄跟随进度左移。
6.  **`AudioManager`**
    *   职责：倒带时的音频低通滤波处理。
### 3.2 数据流向
```mermaid
graph TD
    A[Physics Process 60Hz] -->|Capture State| B[RewindManager Buffer]
    C[Player Press Q] -->|Create Anchor| B
    D[Player Hold R 1s] -->|Trigger Rewind| E[RewindManager State Machine]
    D -->|Fade In| I[Timeline UI]
    E -->|Non-linear Speed Calc| B
    E -->|Apply Frame Data| F[Player & Objects]
    E -->|Enable Visuals| G[Film Overlay]
    E -->|Enable Audio| H[LowPass Filter]
    E -->|Handle Moves Left| I
    E -->|Delete Manual Anchor| J[Anchor Removed]
```
---
## 4. 核心实现代码
### 4.1 RewindManager.gd (核心管理器)
```gdscript
# RewindManager.gd
extends Node
# 信号定义
signal rewind_started
signal rewind_finished
signal anchor_created(position: Vector3)
signal anchor_removed
# 配置参数
const MAX_HISTORY_SECONDS: int = 600 # 10分钟
@export var max_manual_anchors: int = 10 # 手动锚点上限（独立变量，便于动态修改）
var _max_frames: int = Engine.get_physics_ticks_per_second() * MAX_HISTORY_SECONDS
var _history_buffer: Array = [] # 环形缓冲区
var _current_frame_index: int = 0 # 当前写入指针
# 状态机
enum State { IDLE, REWINDING }
var _state: State = State.IDLE
# 锚点系统
var _anchors: Array = [] # [{frame_idx: int, is_initial: bool, position: Vector3}]
var _rewind_target_frame: int = 0
var _rewind_start_frame: int = 0
var _rewind_target_anchor: Dictionary = {} # 记录本次倒退的目标锚点（用于结束后删除）
# 引用
var _rewindable_objects: Array = []
func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS
    # 预分配缓冲区大小（虽然 append 会自动扩充，但预分配可减少GC）
    # 初始化自动创建初始锚点
    _create_initial_anchor()
func _physics_process(delta: float) -> void:
    if _state == State.IDLE:
        _record_frame()
    elif _state == State.REWINDING:
        _process_rewind_logic(delta)
# --- 注册系统 ---
func register_object(obj: Node) -> void:
    if not obj in _rewindable_objects:
        _rewindable_objects.append(obj)
# --- 记录逻辑 ---
func _record_frame() -> void:
    var frame_data = {}
    frame_data["frame_index"] = _current_frame_index
    
    # 遍历所有可倒带物体，获取状态
    for obj in _rewindable_objects:
        if is_instance_valid(obj) and obj.has_method("get_rewind_state"):
            frame_data[obj.get_instance_id()] = obj.get_rewind_state()
    
    _history_buffer.append(frame_data)
    
    # 环形缓冲区清理
    if _history_buffer.size() > _max_frames:
        _history_buffer.pop_front()
        # 同时清理过期的锚点
        _cleanup_expired_anchors()
    
    _current_frame_index += 1
# --- 锚点逻辑 ---
func _create_initial_anchor() -> void:
    _anchors.clear()
    _add_anchor(true, Vector3.ZERO)
func create_manual_anchor(pos: Vector3) -> void:
    # 上限检查：达到上限时拒绝创建
    var manual_count = _anchors.filter(func(a): return not a["is_initial"]).size()
    if manual_count >= max_manual_anchors:
        print("手动锚点已达上限（%d），无法创建新锚点" % max_manual_anchors)
        return
    _add_anchor(false, pos)
    anchor_created.emit(pos)
func _add_anchor(is_initial: bool, pos: Vector3) -> void:
    # 记录当前帧作为锚点帧
    _anchors.append({
        "frame_idx": _current_frame_index,
        "is_initial": is_initial,
        "position": pos
    })
func _cleanup_expired_anchors() -> void:
    # 移除缓冲区中已不存在的锚点（但初始锚点永久保留）
    if _history_buffer.is_empty():
        _anchors = _anchors.filter(func(a): return a["is_initial"])
        return
    
    var oldest_frame = _history_buffer[0]["frame_index"]
    _anchors = _anchors.filter(func(a): return a["is_initial"] or a["frame_idx"] >= oldest_frame)
func find_previous_anchor() -> Dictionary:
    # 寻找当前帧之前最近的一个锚点（即「上一个锚点」，倒退目标）
    if _anchors.is_empty(): return {}
    
    var best_anchor = null
    var min_dist = INF
    
    for anchor in _anchors:
        var dist = _current_frame_index - anchor["frame_idx"]
        if dist > 0 and dist < min_dist:
            min_dist = dist
            best_anchor = anchor
            
    return best_anchor if best_anchor else {}
# --- 倒带逻辑 ---
func start_rewind_sequence() -> void:
    var anchor_data = find_previous_anchor()
    if anchor_data.is_empty():
        print("没有找到有效的锚点！")
        return
    _rewind_target_frame = anchor_data["frame_idx"]
    _rewind_start_frame = _current_frame_index - 1 # 从上一帧开始回溯
    _rewind_target_anchor = anchor_data # 记录目标锚点，结束后用于删除
    _state = State.REWINDING
    rewind_started.emit()
func _process_rewind_logic(delta: float) -> void:
    # 计算当前剩余帧数
    var frames_remaining = _current_frame_index - _rewind_target_frame
    
    if frames_remaining <= 0:
        _finish_rewind()
        return
    # --- 非线性速度计算 ---
    # 总距离
    var total_dist = float(_rewind_start_frame - _rewind_target_frame)
    # 当前进度 (0.0 = 开始倒带, 1.0 = 到达锚点)
    var progress = 1.0 - (float(frames_remaining) / total_dist)
    
    # 配置
    var ease_in_duration = 0.15 # 前15%路程加速
    var ease_out_duration = 0.15 # 后15%路程减速
    var max_speed = 4.0 # 最大倍速
    
    var step_size: int = 1 # 默认每帧回溯1帧
    
    if progress < ease_in_duration:
        # 缓入: 1x -> 4x
        var t = progress / ease_in_duration
        step_size = int(lerp(1.0, max_speed, t))
    elif progress > (1.0 - ease_out_duration):
        # 缓出: 4x -> 1x
        var t = (progress - (1.0 - ease_out_duration)) / ease_out_duration
        step_size = int(lerp(max_speed, 1.0, t))
    else:
        # 匀速
        step_size = int(max_speed)
    # 执行回溯 (跳过 step_size 帧)
    # 注意：我们直接从 buffer 中读取目标帧数据
    # 找到目标帧在 buffer 中的索引
    var target_frame_idx_in_buffer = _current_frame_index - step_size
    
    # 查找该帧的数据
    # 为了性能，直接通过索引访问（假设帧是连续记录的）
    # 由于使用了 pop_front，buffer[0] 是最老帧。
    # buffer 中的相对索引 = target_frame_idx_in_buffer - buffer[0].frame_index
    
    var base_frame_idx = _history_buffer[0]["frame_index"]
    var relative_idx = target_frame_idx_in_buffer - base_frame_idx
    
    if relative_idx >= 0 and relative_idx < _history_buffer.size():
        var frame_data = _history_buffer[relative_idx]
        _apply_frame_data(frame_data)
        _current_frame_index = target_frame_idx_in_buffer
    else:
        # 数据丢失或异常，直接结束
        _finish_rewind()
func _apply_frame_data(data: Dictionary) -> void:
    for obj_id in data:
        if obj_id == "frame_index": continue
        var obj = instance_from_id(obj_id)
        if is_instance_valid(obj) and obj.has_method("set_rewind_state"):
            obj.set_rewind_state(data[obj_id])
func _finish_rewind() -> void:
    _state = State.IDLE
    # 删除本次倒退的目标锚点（仅手动锚点，初始锚点永久保留）
    if not _rewind_target_anchor.is_empty() and not _rewind_target_anchor["is_initial"]:
        _anchors.erase(_rewind_target_anchor)
        anchor_removed.emit()
    _rewind_target_anchor = {}
    rewind_finished.emit()
    # 倒带结束后恢复可倒带物体的物理状态
    get_tree().call_group("rewindable", "restore_physics")
func is_rewinding() -> bool:
    return _state == State.REWINDING
# --- 时间轴 UI 辅助方法 ---
func get_anchors() -> Array:
    # 返回所有锚点（供时间轴渲染标记）
    return _anchors.duplicate()
func get_current_frame_index() -> int:
    return _current_frame_index
func get_initial_anchor_frame() -> int:
    # 时间轴左边缘始终对齐初始锚点
    for a in _anchors:
        if a["is_initial"]:
            return a["frame_idx"]
    return 0
func get_rewind_progress() -> float:
    # 倒带进度 0.0（开始）-> 1.0（到达目标锚点），非倒带时返回 0.0
    if _state != State.REWINDING:
        return 0.0
    var total = float(_rewind_start_frame - _rewind_target_frame)
    if total <= 0:
        return 1.0
    var done = float(_rewind_start_frame - _current_frame_index)
    return clamp(done / total, 0.0, 1.0)
func get_rewind_start_frame() -> int:
    # 倒带起始帧（时间轴右边缘在倒带时的参考）
    return _rewind_start_frame
func get_rewind_target_frame() -> int:
    return _rewind_target_frame
func get_previous_anchor() -> Dictionary:
    # 供时间轴标识「上一个锚点」（倒退目标）
    return find_previous_anchor()
```
### 4.2 Player.gd (输入与玩家控制)
```gdscript
# Player.gd
extends CharacterBody3D
@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var film_overlay: ColorRect = $Head/Camera3D/FilmOverlay
@onready var timeline: Control = $UI/Timeline # 时间轴 UI（见 4.5 节）
@onready var rewind_sfx: AudioStreamPlayer = $RewindSFX
# 参数
const HOLD_DURATION: float = 1.0 # 较原 2 秒加快一倍
var rewind_hold_timer: float = 0.0
var is_rewind_active: bool = false
func _ready() -> void:
    # 注册自己到管理器
    RewindManager.register_object(self)
    RewindManager.rewind_started.connect(_on_rewind_start)
    RewindManager.rewind_finished.connect(_on_rewind_finish)
    RewindManager.anchor_created.connect(_on_anchor_created)
    
    Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
    # 时间轴初始隐藏
    timeline.modulate.a = 0.0
func _input(event: InputEvent) -> void:
    if event.is_action_pressed("ui_cancel"):
        Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED)
    
    if not RewindManager.is_rewinding():
        if event.is_action_pressed("create_anchor"):
            RewindManager.create_manual_anchor(global_position)
func _process(delta: float) -> void:
    # R键长按检测（时间轴渐显作为视觉反馈）
    if Input.is_action_pressed("rewind") and not RewindManager.is_rewinding():
        rewind_hold_timer += delta
        var hold_ratio = clamp(rewind_hold_timer / HOLD_DURATION, 0.0, 1.0)
        # 时间轴从全透明渐变到不透明
        timeline.modulate.a = hold_ratio
        timeline.update_timeline()
        
        if rewind_hold_timer >= HOLD_DURATION:
            # 触发倒带
            RewindManager.start_rewind_sequence()
            rewind_hold_timer = 0.0
    elif RewindManager.is_rewinding():
        # 倒带中：时间轴保持可见，当前时间手柄跟随倒带进度左移
        timeline.modulate.a = 1.0
        timeline.update_timeline()
    else:
        # 未按住且未倒带：快速衰减并淡出
        rewind_hold_timer = max(0.0, rewind_hold_timer - delta * 2.0)
        timeline.modulate.a = rewind_hold_timer / HOLD_DURATION
        if timeline.modulate.a > 0.0:
            timeline.update_timeline()
func _physics_process(delta: float) -> void:
    if RewindManager.is_rewinding():
        # 倒带期间，禁用玩家物理移动，完全由 RewindManager 接管状态
        return
    
    # 正常移动逻辑 (此处省略具体move_and_slide代码)
    # ...
# --- 状态接口实现 (供 RewindManager 调用) ---
func get_rewind_state() -> Dictionary:
    return {
        "position": global_position,
        "rotation": rotation,
        "velocity": velocity,
        "head_rotation_x": head.rotation.x # 单独记录头部的垂直视角
    }
func set_rewind_state(data: Dictionary) -> void:
    global_position = data["position"]
    rotation = data["rotation"]
    velocity = data["velocity"]
    head.rotation.x = data["head_rotation_x"]
# --- 反馈回调 ---
func _on_rewind_start() -> void:
    is_rewind_active = true
    film_overlay.visible = true
    
    # 启用老式电影 Shader 参数
    var mat = film_overlay.material as ShaderMaterial
    mat.set_shader_parameter("vignette_intensity", 1.0)
    mat.set_shader_parameter("noise_intensity", 0.15)
    
    # 音频处理
    _start_rewind_audio()
func _on_rewind_finish() -> void:
    is_rewind_active = false
    film_overlay.visible = false
    
    _stop_rewind_audio()
    # 时间轴淡出由 _process 中的衰减逻辑处理
func _on_anchor_created(pos: Vector3) -> void:
    # 播放锚点音效
    $AudioStreamPlayer3D.play()
# --- 音频处理 ---
var _low_pass_bus_idx: int = -1
var _low_pass_effect_idx: int = -1
func _start_rewind_audio() -> void:
    _low_pass_bus_idx = AudioServer.get_bus_index("Master")
    if _low_pass_bus_idx >= 0:
        var effect = AudioEffectLowPassFilter.new()
        effect.cutoff_hz = 800.0
        _low_pass_effect_idx = AudioServer.get_bus_effect_count(_low_pass_bus_idx)
        AudioServer.add_bus_effect(_low_pass_bus_idx, effect)
    if rewind_sfx and rewind_sfx.stream:
        rewind_sfx.play()
func _stop_rewind_audio() -> void:
    if _low_pass_bus_idx >= 0 and _low_pass_effect_idx >= 0:
        AudioServer.remove_bus_effect(_low_pass_bus_idx, _low_pass_effect_idx)
    _low_pass_bus_idx = -1
    _low_pass_effect_idx = -1
    if rewind_sfx and rewind_sfx.stream:
        rewind_sfx.stop()
```
### 4.3 RewindableItem.gd (可倒带物体基类)
```gdscript
# RewindableItem.gd
extends RigidBody3D
func _ready() -> void:
    add_to_group("rewindable")
    RewindManager.register_object(self)
func get_rewind_state() -> Dictionary:
    return {
        "position": global_position,
        "rotation": global_rotation,
        "linear_velocity": linear_velocity,
        "angular_velocity": angular_velocity,
        "sleeping": sleeping
    }
func set_rewind_state(data: Dictionary) -> void:
    # 必须暂时冻结物理以直接设置变换
    freeze_mode = FREEZE_MODE_KINEMATIC
    global_position = data["position"]
    global_rotation = data["rotation"]
    linear_velocity = data["linear_velocity"]
    angular_velocity = data["angular_velocity"]
    sleeping = data["sleeping"]
    
    # 注意：在倒带结束信号(RewindManager.rewind_finished)触发后，
    # 需要恢复 freeze_mode 为 FREEZE_MODE_STATIC (如果原本是静止) 
    # 或等待下一次物理唤醒。
    # 简单起见，可在倒带结束时统一调用一次 group call 恢复物理。
```
### 4.4 FilmOverlay.gdshader (老式电影效果)
此 Shader 仅包含暗角和噪点，符合需求。
```glsl
shader_type canvas_item;
render_mode unshaded, blend_mix;
uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
uniform float vignette_intensity : hint_range(0.0, 2.0) = 1.0;
uniform float noise_intensity : hint_range(0.0, 1.0) = 0.1;
// 简单的伪随机函数
float rand(vec2 co){
    return fract(sin(dot(co, vec2(12.9898, 78.233))) * 43758.5453);
}
void fragment() {
    vec2 uv = SCREEN_UV;
    vec4 color = texture(screen_texture, uv);
    
    // 1. 暗角 效果
    vec2 center = uv - 0.5;
    float dist = length(center);
    float vignette = smoothstep(0.8, 0.2, dist * (1.0 + vignette_intensity * 0.5));
    color.rgb *= vignette;
    
    // 2. 噪点 效果
    float noise = rand(uv + fract(TIME * 20.0)); // 动态噪点
    // 将 noise 从 [0,1] 映射到 [-0.5, 0.5] 以便混合
    color.rgb += (noise - 0.5) * noise_intensity;
    
    COLOR = color;
}
```
### 4.5 TimelineUI.gd (时间轴 UI 实时渲染)
时间轴用于在长按 R 与倒带期间实时显示锚点分布与当前时间位置。**左边缘始终对齐初始锚点**，右边缘为当前时间（倒带时为倒带起始帧）。锚点按真实帧索引比例放置，保证间距时间准确。
```gdscript
# timeline_ui.gd
extends Control
# 素材（@export 便于跨项目复用时替换）
@export var track_texture: Texture2D       # slide_horizontal_color.png（带两边节点的轨道）
@export var anchor_icon: Texture2D          # icon_circle.png（历史锚点）
@export var previous_anchor_icon: Texture2D # icon_outline_circle.png（上一个锚点/倒退目标）
@export var handle_texture: Texture2D       # slide_hangle.png（当前时间手柄）
@export var track_height: float = 12.0      # 轨道高度
@export var icon_size: float = 24.0         # 锚点图标尺寸
@export var handle_size: float = 28.0       # 手柄尺寸

@onready var track: TextureRect = $Track
@onready var anchors_container: Control = $AnchorsContainer
@onready var current_handle: TextureRect = $CurrentHandle

func _ready() -> void:
    # 应用素材
    if track_texture:
        track.texture = track_texture
    if handle_texture:
        current_handle.texture = handle_texture
    # 轨道铺满宽度，垂直居中
    _layout_nodes()

func _layout_nodes() -> void:
    var w = size.x
    var h = size.y
    track.position = Vector2(0, (h - track_height) * 0.5)
    track.size = Vector2(w, track_height)
    anchors_container.position = Vector2.ZERO
    anchors_container.size = Vector2(w, h)
    current_handle.size = Vector2(handle_size, handle_size)

# 每帧由 Player._process 调用，实时刷新时间轴
func update_timeline() -> void:
    var left_frame: int = RewindManager.get_initial_anchor_frame()
    var right_frame: int
    var current_frame: int
    if RewindManager.is_rewinding():
        right_frame = RewindManager.get_rewind_start_frame()
        current_frame = RewindManager.get_current_frame_index()
    else:
        current_frame = RewindManager.get_current_frame_index()
        right_frame = current_frame
    var span: float = float(right_frame - left_frame)
    if span <= 0.0:
        span = 1.0
    var track_w: float = track.size.x
    # --- 渲染锚点标记 ---
    var prev_anchor: Dictionary = RewindManager.get_previous_anchor()
    var prev_frame: int = prev_anchor.get("frame_idx", -1)
    # 清理旧标记
    for c in anchors_container.get_children():
        c.queue_free()
    for anchor in RewindManager.get_anchors():
        var f: int = anchor["frame_idx"]
        # 初始锚点固定在左边缘，不再往左
        var ratio: float = clamp((f - left_frame) / span, 0.0, 1.0)
        var marker := TextureRect.new()
        marker.texture = anchor_icon if f != prev_frame else previous_anchor_icon
        marker.size = Vector2(icon_size, icon_size)
        marker.position = Vector2(ratio * track_w - icon_size * 0.5, (size.y - icon_size) * 0.5)
        marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
        anchors_container.add_child(marker)
    # --- 当前时间手柄 ---
    var handle_ratio: float = clamp((current_frame - left_frame) / span, 0.0, 1.0)
    current_handle.position = Vector2(handle_ratio * track_w - handle_size * 0.5, (size.y - handle_size) * 0.5)
```
**时间轴节点结构**（Player 的 UI 子节点）：
```text
Timeline (Control, 屏幕中下方水平居中, 固定宽度如 800x40)
├── Track (TextureRect, slide_horizontal_color.png, 水平拉伸)
├── AnchorsContainer (Control, 承载锚点标记)
│   └── (动态生成) Marker (TextureRect, icon_circle.png / icon_outline_circle.png)
└── CurrentHandle (TextureRect, slide_hangle.png, 当前时间手柄)
```
**渲染要点**：
1. **实时渲染**：`update_timeline()` 每帧由 Player 调用，锚点位置随当前帧变化而动态计算。
2. **左边缘固定**：`left_frame` 始终取初始锚点帧（`get_initial_anchor_frame()`），保证初始锚点恒在最左端。
3. **锚点间距准确**：每个锚点的 x 坐标 = `(anchor.frame_idx - left_frame) / span * track_width`，按真实帧数比例分布。
4. **倒带时手柄左移**：倒带中 `current_frame` 逐帧递减，手柄从右端向目标锚点位置平滑左移。
5. **可见性**：整个 Timeline 节点的 `modulate.a` 由 Player 控制（长按时渐显、松开时淡出）。
---
## 5. 实施细节与注意事项
### 5.1 输入映射配置
在 `项目设置 -> 输入映射` 中添加：
*   `create_anchor`: 绑定键 `Q`
*   `rewind`: 绑定键 `R`
### 5.2 场景节点结构
为了确保特效正确显示，建议 Player 节点结构如下：
```text
Player (CharacterBody3D)
├── CollisionShape3D
├── Head (Node3D)
│   ├── Camera3D
│   │   └── FilmOverlay (ColorRect, Full Rect, ShaderMaterial)
│   └── ...
├── UI (CanvasLayer)
│   └── Timeline (Control, 屏幕中下方水平居中, script: timeline_ui.gd)
│       ├── Track (TextureRect, slide_horizontal_color.png)
│       ├── AnchorsContainer (Control)
│       │   └── (动态生成) Marker (icon_circle.png / icon_outline_circle.png)
│       └── CurrentHandle (TextureRect, slide_hangle.png)
├── RewindSFX (AudioStreamPlayer)
└── AudioStreamPlayer3D (Anchor Sound)
```
### 5.3 倒带结束后的物理恢复
由于物体在倒带时被设为 `KINEMATIC`，倒带结束后必须将其物理状态恢复。
建议在 `RewindManager.gd` 的 `_finish_rewind` 中增加广播：
```gdscript
get_tree().call_group("rewindable", "restore_physics")
```
并在 `RewindableItem.gd` 中实现：
```gdscript
func restore_physics():
    freeze_mode = FREEZE_MODE_STATIC # 或根据原逻辑
```
### 5.4 优化建议
*   **Group 遍历**：`RewindManager._record_frame` 中遍历 `_rewindable_objects` 比使用 `get_tree().get_nodes_in_group` 性能更高，因为缓存了引用。
*   **序列化**：对于极其复杂的场景，可以考虑只记录 `Transform3D` (basis + origin)，但在物理模拟中，记录速度对于刚体落地后的反弹行为还原至关重要，因此本方案保留了速度记录。
*   **时间轴标记复用**：`update_timeline()` 中对 `AnchorsContainer` 的子节点采用 `queue_free()` 重建。由于锚点上限仅 11 个（1 初始 + 10 手动），开销可忽略；若需进一步优化可改为对象池。
*   **锚点上限动态修改**：`max_manual_anchors` 为 `@export` 变量，可在 Inspector 中调整或运行时通过 `RewindManager.max_manual_anchors = N` 修改，无需改代码。
此设计文档涵盖了从底层架构到具体 Shader 编写的完整流程，能够满足你对非线性倒带、视觉反馈及输入交互的所有需求。
