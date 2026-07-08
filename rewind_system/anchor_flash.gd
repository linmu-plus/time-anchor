extends Control
## AnchorFlash: 按下 Q 创建锚点时，在屏幕正中播放一次的 121 帧序列帧动画。
##
## 视觉规格：
## - 121 帧序列帧（res://rewind_system/assets/time-anchor-pics/frame_0001.png ~ frame_0121.png）
## - 总时长 1.2s
## - 缩放：1.5x → 0.8x，先慢后快的非线性渐变（ease-in，curve < 0）
## - 透明度：0.1 → 1.0，与缩放同步渐变
## - 位置始终保持在屏幕正中（0.5, 0.5）
## - 动画结束立即消失（visible = false）
##
## 用法：调用 play() 触发一次播放；节点应挂在 RewindUI CanvasLayer 下，
## anchors_preset = 15（全屏），mouse_filter = IGNORE。

# ===== 导出参数 =====
@export_group("动画")
## 序列帧总时长（秒）
@export var duration: float = 1.2
## 起始缩放倍率
@export var scale_start: float = 1.5
## 结束缩放倍率
@export var scale_end: float = 0.8
## 起始透明度
@export var alpha_start: float = 0.1
## 结束透明度
@export var alpha_end: float = 1.0
## 缩放/透明度渐变曲线（< 0 = ease-in 先慢后快）
@export var ease_curve: float = -1.6

@export_group("尺寸")
## 序列帧在缩放=1.0 时的基础显示尺寸（占屏幕较短边的比例）
@export var base_size_ratio: float = 0.42

@export_group("资源")
## 序列帧目录（res:// 路径）
@export var frames_dir: String = "res://rewind_system/assets/time-anchor-pics"
## 序列帧总数
@export var frame_count: int = 121
## 序列帧文件名前缀（如 frame_）
@export var frame_prefix: String = "frame_"
## 序列帧数字位数（如 0001 = 4 位）
@export var frame_digits: int = 4
## 动画尾段播放的"锚落地"音效
@export var land_sfx: AudioStream
## "锚落地"音效触发时机（0~1，1=动画结束时；建议 0.85 左右让音效在尾段响起）
@export var land_sfx_ratio: float = 0.55

# ===== 内部状态 =====
var _frames: Array[Texture2D] = []
var _elapsed: float = 0.0
var _playing: bool = false
var _frames_loaded: bool = false
## 内部创建的音效播放器（播放 land_sfx）
var _land_player: AudioStreamPlayer = null
## 当前动画周期是否已播放过落地音效（防止重复触发）
var _land_sfx_played: bool = false

# 当前帧绘制参数（由 _process 计算，_draw 读取）
var _cur_frame_idx: int = 0
var _cur_scale: float = 1.5
var _cur_alpha: float = 0.1
var _cur_pos_ratio: Vector2 = Vector2(0.5, 0.5)


func _ready() -> void:
	# 全屏铺满，不拦截鼠标
	anchors_preset = Control.PRESET_FULL_RECT
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	# 创建内部音效播放器
	_land_player = AudioStreamPlayer.new()
	_land_player.name = "LandSFX"
	add_child(_land_player)
	# 延迟加载帧（避免阻塞 _ready；首次 play 前确保已加载）
	call_deferred("_load_frames")


func _load_frames() -> void:
	if _frames_loaded:
		return
	_frames.clear()
	for i in range(1, frame_count + 1):
		var fname: String = "%s%0*d" % [frame_prefix, frame_digits, i]
		var path: String = "%s/%s.png" % [frames_dir, fname]
		var tex: Texture2D = load(path)
		if tex == null:
			push_warning("[AnchorFlash] 无法加载序列帧: %s" % path)
			continue
		_frames.append(tex)
	_frames_loaded = true
	print("[AnchorFlash] 已加载 %d 帧序列图" % _frames.size())


func _process(delta: float) -> void:
	if not _playing or not _frames_loaded or _frames.is_empty():
		return
	_elapsed += delta
	var linear_t: float = _elapsed / duration
	if linear_t >= 1.0:
		# 动画结束：消失
		_playing = false
		visible = false
		queue_redraw()
		return

	# 0) 尾段触发"锚落地"音效（仅触发一次）
	if not _land_sfx_played and linear_t >= land_sfx_ratio:
		_land_sfx_played = true
		_play_land_sfx()

	# 1) 缩放与透明度：使用 ease-in（先慢后快）渐变
	var eased_t: float = ease(linear_t, ease_curve)
	_cur_scale = lerpf(scale_start, scale_end, eased_t)
	_cur_alpha = lerpf(alpha_start, alpha_end, eased_t)

	# 2) 位置：始终保持在屏幕正中（不再下移）
	_cur_pos_ratio = Vector2(0.5, 0.5)

	# 3) 帧索引
	_cur_frame_idx = clampi(int(linear_t * float(_frames.size())), 0, _frames.size() - 1)
	queue_redraw()


func _draw() -> void:
	if not _playing or _frames.is_empty():
		return
	if _cur_frame_idx < 0 or _cur_frame_idx >= _frames.size():
		return
	var tex: Texture2D = _frames[_cur_frame_idx]
	if tex == null:
		return

	var screen_size: Vector2 = size
	if screen_size.x <= 1.0 or screen_size.y <= 1.0:
		return

	# 计算基础尺寸（保持正方形比例，按较短边的比例缩放）
	var base_px: float = minf(screen_size.x, screen_size.y) * base_size_ratio
	# 应用动画缩放
	var draw_size: float = base_px * _cur_scale
	var draw_rect_size: Vector2 = Vector2(draw_size, draw_size)

	# 计算绘制位置（以图片中心为锚点）
	var center_px: Vector2 = Vector2(
		screen_size.x * _cur_pos_ratio.x,
		screen_size.y * _cur_pos_ratio.y
	)
	var draw_pos: Vector2 = center_px - draw_rect_size * 0.5

	# 绘制（modulate 控制透明度）
	draw_texture_rect(tex, Rect2(draw_pos, draw_rect_size), false, Color(1.0, 1.0, 1.0, _cur_alpha))


## 触发一次播放（若正在播放则重新开始）
func play() -> void:
	if not _frames_loaded:
		_load_frames()
	_elapsed = 0.0
	_cur_frame_idx = 0
	_cur_scale = scale_start
	_cur_alpha = alpha_start
	_cur_pos_ratio = Vector2(0.5, 0.5)
	_land_sfx_played = false
	_playing = true
	visible = true
	queue_redraw()


## 播放"锚落地"音效（动画尾段触发）
func _play_land_sfx() -> void:
	if _land_player and land_sfx:
		_land_player.stream = land_sfx
		_land_player.play()


## 立即停止并隐藏
func stop() -> void:
	_playing = false
	visible = false
	queue_redraw()


func is_playing() -> bool:
	return _playing
