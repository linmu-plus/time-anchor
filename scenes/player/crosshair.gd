@tool
extends Control

## Crosshair (准星): 屏幕中心的十字准星，用纯 _draw() 矢量绘制。
## 挂在 player 的 CanvasLayer 下，自动跟随屏幕中心。
##
## 设计：
## - 中心点 + 四条短线（上下左右），中间留空隙避免遮挡视线
## - 倒带进行中自动隐藏（避免与 film_overlay + corner_brackets 视觉冲突）
## - 颜色/大小/间隙可在检查器调整

@export_group("外观")
## 准星颜色
@export var color: Color = Color(1.0, 1.0, 1.0, 0.85):
	set(v):
		color = v
		queue_redraw()

## 中心点半径（像素）。设为 0 则不画中心点。
@export var center_radius: float = 1.5:
	set(v):
		center_radius = v
		queue_redraw()

## 四条线的长度（像素）
@export var line_length: float = 6.0:
	set(v):
		line_length = v
		queue_redraw()

## 四条线的粗细（像素）
@export var line_thickness: float = 2.0:
	set(v):
		line_thickness = v
		queue_redraw()

## 中心间隙（像素）。线段与中心的距离，避免遮挡视线。
@export var gap: float = 4.0:
	set(v):
		gap = v
		queue_redraw()


func _ready() -> void:
	# 全屏覆盖，鼠标穿透
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 倒带开始/结束信号
	if not Engine.is_editor_hint() and RewindManager:
		RewindManager.rewind_started.connect(_on_rewind_started)
		RewindManager.rewind_finished.connect(_on_rewind_finished)
	# 锚点居中
	set_anchors_preset(Control.PRESET_FULL_RECT)
	queue_redraw()


func _draw() -> void:
	var center: Vector2 = size * 0.5
	# 中心点
	if center_radius > 0.0:
		draw_circle(center, center_radius, color)
	# 四条线：上、下、左、右
	var half_thickness: float = line_thickness * 0.5
	# 上
	draw_rect(Rect2(center.x - half_thickness, center.y - gap - line_length, line_thickness, line_length), color)
	# 下
	draw_rect(Rect2(center.x - half_thickness, center.y + gap, line_thickness, line_length), color)
	# 左
	draw_rect(Rect2(center.x - gap - line_length, center.y - half_thickness, line_length, line_thickness), color)
	# 右
	draw_rect(Rect2(center.x + gap, center.y - half_thickness, line_length, line_thickness), color)


func _on_rewind_started() -> void:
	visible = false


func _on_rewind_finished() -> void:
	visible = true
