extends Control
## CornerBrackets: 按下 Q 创建锚点时，在屏幕四个角落紧贴角落播放一次的直角引号动画。
##
## 视觉规格：
## - 四个角落各绘制一个 L 形直角符号（类似中文直角引号「」风格，紧贴角落）
## - 透明度变化：1.0 → 0.8（渐变）→ 1.0（极快速）→ 消失
## - 与 AnchorFlash 同时触发
##
## 用法：调用 play() 触发一次播放；节点应挂在 RewindUI CanvasLayer 下，
## anchors_preset = 15（全屏），mouse_filter = IGNORE。

# ===== 导出参数 =====
@export_group("动画")
## 总时长（秒）
@export var duration: float = 0.35
## 阶段 1 结束点（1.0 → 0.8 渐变段）
@export var phase1_end: float = 0.6
## 阶段 2 结束点（0.8 → 1.0 极快速段）
@export var phase2_end: float = 0.75
## 阶段 3 结束点（1.0 → 0.0 淡出段，固定为 1.0）
@export var phase3_end: float = 1.0
## 起始透明度
@export var alpha_start: float = 1.0
## 中段透明度（最低点）
@export var alpha_mid: float = 0.8
## 回升透明度
@export var alpha_peak: float = 1.0

@export_group("尺寸")
## 直角边长度（像素）
@export var bracket_length: float = 60.0
## 直角线宽（像素）
@export var bracket_width: float = 4.0
## 距屏幕边缘的留白（像素）
@export var edge_margin: float = 28.0

@export_group("颜色")
@export var bracket_color: Color = Color(0.2, 1.0, 0.8, 1.0)


# ===== 内部状态 =====
var _elapsed: float = 0.0
var _playing: bool = false
var _cur_alpha: float = 1.0


func _ready() -> void:
	anchors_preset = Control.PRESET_FULL_RECT
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


func _process(delta: float) -> void:
	if not _playing:
		return
	_elapsed += delta
	var t: float = _elapsed / duration
	if t >= 1.0:
		_playing = false
		visible = false
		queue_redraw()
		return

	# 透明度三阶段：
	# 0 ~ phase1_end: 1.0 → 0.8（渐变）
	# phase1_end ~ phase2_end: 0.8 → 1.0（极快速）
	# phase2_end ~ 1.0: 1.0 → 0.0（淡出）
	if t <= phase1_end:
		var local: float = t / phase1_end if phase1_end > 0.0 else 1.0
		_cur_alpha = lerpf(alpha_start, alpha_mid, local)
	elif t <= phase2_end:
		var span: float = phase2_end - phase1_end
		var local: float = (t - phase1_end) / span if span > 0.0 else 1.0
		# 极快速：用 ease-out 让它迅速到达
		_cur_alpha = lerpf(alpha_mid, alpha_peak, ease(local, 2.5))
	else:
		var span: float = phase3_end - phase2_end
		var local: float = (t - phase2_end) / span if span > 0.0 else 1.0
		_cur_alpha = lerpf(alpha_peak, 0.0, local)

	queue_redraw()


func _draw() -> void:
	if not _playing:
		return
	var w: float = size.x
	var h: float = size.y
	if w <= 1.0 or h <= 1.0:
		return

	var col: Color = Color(bracket_color.r, bracket_color.g, bracket_color.b, bracket_color.a * _cur_alpha)
	var L: float = bracket_length
	var margin: float = edge_margin

	# 四个角落的 L 形直角符号（类似相机取景框）：
	# - 左上：水平向右 + 垂直向下（开口朝右下）
	# - 右上：水平向左 + 垂直向下（开口朝左下）
	# - 左下：水平向右 + 垂直向上（开口朝右上）
	# - 右下：水平向左 + 垂直向上（开口朝左上）

	# 左上角
	var tl: Vector2 = Vector2(margin, margin)
	draw_line(tl, tl + Vector2(L, 0), col, bracket_width, true)
	draw_line(tl, tl + Vector2(0, L), col, bracket_width, true)

	# 右上角
	var top_right: Vector2 = Vector2(w - margin, margin)
	draw_line(top_right, top_right + Vector2(-L, 0), col, bracket_width, true)
	draw_line(top_right, top_right + Vector2(0, L), col, bracket_width, true)

	# 左下角
	var bl: Vector2 = Vector2(margin, h - margin)
	draw_line(bl, bl + Vector2(L, 0), col, bracket_width, true)
	draw_line(bl, bl + Vector2(0, -L), col, bracket_width, true)

	# 右下角
	var br: Vector2 = Vector2(w - margin, h - margin)
	draw_line(br, br + Vector2(-L, 0), col, bracket_width, true)
	draw_line(br, br + Vector2(0, -L), col, bracket_width, true)


## 触发一次播放
func play() -> void:
	_elapsed = 0.0
	_cur_alpha = alpha_start
	_playing = true
	visible = true
	queue_redraw()


## 立即停止并隐藏
func stop() -> void:
	_playing = false
	visible = false
	queue_redraw()


func is_playing() -> bool:
	return _playing
