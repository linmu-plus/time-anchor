extends CanvasLayer

## WinnerUI: 游戏获胜界面。
##
## 视觉构成：
## - 背景：WinnerBackdrop 程序化循环动画（光脉冲沿时间轴旅行，象征玩家旅程）
## - 前景：标题 / 诗句 / 统计数据 / 操作按钮，自上而下排列
##
## 文案主题：围绕「锚点」「倒带」「不可逆」三个核心机制展开——
## 锚点是告别（消耗品），倒带是重生（第二次机会），而终点始终在前方（不可逆的时间方向）。
##
## 集成方式：
##   var winner := load("res://winnerUI/winner_ui.tscn").instantiate()
##   add_child(winner)
##   winner.next_requested.connect(_go_next)
##   winner.replay_requested.connect(_replay)
##   winner.menu_requested.connect(_back_to_menu)
##   winner.show_victory({ "level": 1, "time_seconds": 145.5, "anchors_used": 3, "rewinds": 2 })

const CONFIG_PATH := "res://winnerUI/winner_config.json"

signal next_requested
signal replay_requested
signal menu_requested

@onready var _root: Control = $Root
@onready var _backdrop: Control = $Root/Backdrop
@onready var _title_label: Label = $Root/TopBlock/TitleLabel
@onready var _subtitle_label: Label = $Root/TopBlock/SubtitleLabel
@onready var _quote_label: Label = $Root/QuoteBlock/QuoteLabel
@onready var _stats_container: HBoxContainer = $Root/StatsBlock/StatsContainer
@onready var _buttons_container: HBoxContainer = $Root/ButtonsBlock/ButtonsContainer
@onready var _transition_overlay: ColorRect = $Root/TransitionOverlay

var _config: Dictionary = {}
var _is_showing: bool = false
var _is_animating: bool = false
var _stat_entries: Array = []  # [{ "key": String, "label": Label, "value": Label, "final_text": String }]
var _next_button: Button = null
var _replay_button: Button = null
var _menu_button: Button = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 100
	_root.theme = LineWorldTheme.create_theme()
	_load_config()
	_apply_config_to_static()
	_build_stats()
	_build_buttons()
	_apply_styles()
	_wire_buttons()
	transition_overlay_init()
	_hide_all_immediately()
	visible = false


# === 公共 API ===

## 显示获胜界面。stats 字段：level(int), time_seconds(float), anchors_used(int), rewinds(int)
func show_victory(stats: Dictionary) -> void:
	if _is_showing:
		return
	_is_showing = true
	_is_animating = true
	visible = true
	get_tree().paused = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_update_stat_values(stats)
	_play_entrance(stats)


## 隐藏获胜界面（带淡出）。
func hide_victory() -> void:
	if not _is_showing:
		return
	_is_showing = false
	_is_animating = true
	var tween := create_tween()
	tween.tween_property(_transition_overlay, "color:a", 1.0, 0.25)
	tween.tween_callback(func() -> void:
		visible = false
		_hide_all_immediately()
		_is_animating = false
	)


# === 初始化 ===

func _load_config() -> void:
	_config = _default_config()
	if not FileAccess.file_exists(CONFIG_PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if parsed is Dictionary:
		_config.merge(parsed, true)


func _default_config() -> Dictionary:
	return {
		"title": "时间已锚定",
		"subtitle": "TIMELINE COMPLETE",
		"quote": "每一个锚点都是一次告别\n每一次倒带都是一次重生\n而终点，始终在前方等你",
		"stats_labels": {
			"level": "通关关卡",
			"time": "通关用时",
			"anchors_used": "锚点消耗",
			"rewinds": "倒带次数"
		},
		"stats_suffix": {
			"level": "",
			"time": "",
			"anchors_used": " / 10",
			"rewinds": ""
		},
		"buttons": {
			"next": "进入下一关",
			"replay": "重玩本关",
			"menu": "返回主菜单"
		}
	}


func _apply_config_to_static() -> void:
	_title_label.text = String(_config.get("title", "时间已锚定"))
	_subtitle_label.text = String(_config.get("subtitle", "TIMELINE COMPLETE"))
	_quote_label.text = String(_config.get("quote", ""))


func _build_stats() -> void:
	for child in _stats_container.get_children():
		child.queue_free()
	_stat_entries.clear()
	var labels: Dictionary = _config.get("stats_labels", {})
	var suffixes: Dictionary = _config.get("stats_suffix", {})
	var keys := ["level", "time", "anchors_used", "rewinds"]
	for key in keys:
		var item := VBoxContainer.new()
		item.alignment = BoxContainer.ALIGNMENT_CENTER
		item.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var label := Label.new()
		label.text = String(labels.get(key, key))
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 18)
		label.add_theme_color_override("font_color", Color(0.62, 0.78, 1.0, 0.7))
		var value := Label.new()
		value.text = "—"
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		value.add_theme_font_size_override("font_size", 38)
		value.add_theme_color_override("font_color", Color(0.4, 1.0, 0.85, 1.0))
		value.add_theme_color_override("font_outline_color", Color(0.0, 0.15, 0.12, 0.95))
		value.add_theme_constant_override("outline_size", 3)
		item.add_child(label)
		item.add_child(value)
		_stats_container.add_child(item)
		_stat_entries.append({
			"key": key,
			"label": label,
			"value": value,
			"suffix": String(suffixes.get(key, "")),
			"final_text": "—"
		})


func _build_buttons() -> void:
	for child in _buttons_container.get_children():
		child.queue_free()
	var btn_texts: Dictionary = _config.get("buttons", {})
	_next_button = _make_button(String(btn_texts.get("next", "进入下一关")))
	_replay_button = _make_button(String(btn_texts.get("replay", "重玩本关")))
	_menu_button = _make_button(String(btn_texts.get("menu", "返回主菜单")))
	_buttons_container.add_child(_next_button)
	_buttons_container.add_child(_replay_button)
	_buttons_container.add_child(_menu_button)


func _make_button(text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(220, 64)
	btn.add_theme_font_size_override("font_size", 22)
	btn.focus_mode = Control.FOCUS_NONE
	btn.disabled = true
	return btn


func _apply_styles() -> void:
	_title_label.add_theme_font_size_override("font_size", 84)
	_title_label.add_theme_color_override("font_color", Color(0.4, 1.0, 0.85, 1.0))
	_title_label.add_theme_color_override("font_outline_color", Color(0.0, 0.15, 0.12, 0.95))
	_title_label.add_theme_constant_override("outline_size", 5)
	_subtitle_label.add_theme_font_size_override("font_size", 20)
	_subtitle_label.add_theme_color_override("font_color", Color(0.62, 0.82, 1.0, 0.8))
	_quote_label.add_theme_font_size_override("font_size", 22)
	_quote_label.add_theme_color_override("font_color", Color(0.78, 0.88, 1.0, 0.85))
	_quote_label.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.1, 0.9))
	_quote_label.add_theme_constant_override("outline_size", 2)


func _wire_buttons() -> void:
	_next_button.pressed.connect(func() -> void:
		if _is_animating:
			return
		next_requested.emit()
	)
	_replay_button.pressed.connect(func() -> void:
		if _is_animating:
			return
		replay_requested.emit()
	)
	_menu_button.pressed.connect(func() -> void:
		if _is_animating:
			return
		menu_requested.emit()
	)
	for btn in [_next_button, _replay_button, _menu_button]:
		_install_button_feedback(btn)


func transition_overlay_init() -> void:
	_transition_overlay.color = Color(0.0, 0.0, 0.0, 0.0)
	_transition_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE


# === 入场动画 ===

func _hide_all_immediately() -> void:
	_backdrop.modulate.a = 0.0
	_title_label.modulate.a = 0.0
	_subtitle_label.modulate.a = 0.0
	_quote_label.modulate.a = 0.0
	for entry in _stat_entries:
		entry.value.modulate.a = 0.0
		entry.label.modulate.a = 0.0
	_next_button.modulate.a = 0.0
	_replay_button.modulate.a = 0.0
	_menu_button.modulate.a = 0.0


func _update_stat_values(stats: Dictionary) -> void:
	for entry in _stat_entries:
		var key: String = entry.key
		var suffix: String = entry.suffix
		var final_text := "—"
		match key:
			"level":
				final_text = "第 %d 关" % int(stats.get("level", 1))
			"time":
				final_text = _format_time(float(stats.get("time_seconds", 0.0)))
			"anchors_used":
				final_text = "%d%s" % [int(stats.get("anchors_used", 0)), suffix]
			"rewinds":
				final_text = "%d" % int(stats.get("rewinds", 0))
		entry.final_text = final_text


func _format_time(seconds: float) -> String:
	var total := int(seconds)
	var m := total / 60
	var s := total % 60
	return "%02d:%02d" % [m, s]


func _play_entrance(stats: Dictionary) -> void:
	_backdrop.modulate.a = 0.0
	_transition_overlay.color.a = 1.0
	var tween := create_tween()

	# Phase 1: 背景淡入 + 过渡遮罩淡出（并行）
	tween.tween_property(_transition_overlay, "color:a", 0.0, 0.4)
	tween.parallel().tween_property(_backdrop, "modulate:a", 1.0, 0.5)

	# Phase 2: 标题（顺序）
	tween.chain().tween_property(_title_label, "modulate:a", 1.0, 0.5)

	# Phase 3: 副标题
	tween.tween_property(_subtitle_label, "modulate:a", 1.0, 0.35)

	# Phase 4: 诗句
	tween.tween_property(_quote_label, "modulate:a", 1.0, 0.5)

	# Phase 5: 统计标签并行淡入
	for entry in _stat_entries:
		tween.parallel().tween_property(entry.label, "modulate:a", 1.0, 0.4)

	# Phase 6: 按钮组并行淡入（顺序于 Phase 5）
	tween.chain()
	tween.parallel().tween_property(_next_button, "modulate:a", 1.0, 0.4)
	tween.parallel().tween_property(_replay_button, "modulate:a", 1.0, 0.4)
	tween.parallel().tween_property(_menu_button, "modulate:a", 1.0, 0.4)

	# Phase 7: 启用按钮
	tween.chain().tween_callback(func() -> void:
		_is_animating = false
		_next_button.disabled = false
		_replay_button.disabled = false
		_menu_button.disabled = false
	)

	# 统计数值计数动画（独立 tween，延迟至诗句淡入后开始）
	# Phase 1-4 累计约 0.5+0.5+0.35+0.5 = 1.85s
	var stat_delay := 1.85
	for entry in _stat_entries:
		_run_count_up(entry, 0.9, stat_delay)
		stat_delay += 0.12


func _run_count_up(entry: Dictionary, duration: float, delay: float) -> void:
	var tween := create_tween()
	tween.set_delay(delay)
	# 先显示 0 值
	entry.value.text = _zero_text_for(entry.key)
	entry.value.modulate.a = 1.0
	# 计数插值
	tween.tween_method(
		func(t: float) -> void: _update_count_text(entry, t),
		0.0, 1.0, duration
	).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)


func _zero_text_for(key: String) -> String:
	match key:
		"level":
			return "第 0 关"
		"time":
			return "00:00"
		"anchors_used":
			return "0 / 10"
		"rewinds":
			return "0"
	return "0"


func _update_count_text(entry: Dictionary, t: float) -> void:
	var key: String = entry.key
	var suffix: String = entry.suffix
	match key:
		"level":
			entry.value.text = "第 %d 关" % int(ceil(t * _parse_level_final(entry.final_text)))
		"time":
			var final_sec := _parse_time_final(entry.final_text)
			entry.value.text = _format_time(t * final_sec)
		"anchors_used":
			var final_n := _parse_int_final(entry.final_text)
			entry.value.text = "%d%s" % [int(ceil(t * final_n)), suffix]
		"rewinds":
			var final_n := _parse_int_final(entry.final_text)
			entry.value.text = "%d" % int(ceil(t * final_n))


func _parse_level_final(text: String) -> int:
	var s := text.replace("第 ", "").replace(" 关", "")
	return int(s) if s.is_valid_int() else 1


func _parse_time_final(text: String) -> float:
	var parts := text.split(":")
	if parts.size() != 2:
		return 0.0
	return float(parts[0]) * 60.0 + float(parts[1])


func _parse_int_final(text: String) -> int:
	var s := text.split(" ")[0]
	return int(s) if s.is_valid_int() else 0


# === 按钮交互反馈（与 game_ui.gd 一致）===

func _install_button_feedback(button: BaseButton, hover_scale: float = 1.04) -> void:
	button.mouse_entered.connect(func() -> void:
		if button.disabled:
			return
		_tween_button(button, Vector2.ONE * hover_scale)
	)
	button.mouse_exited.connect(func() -> void:
		if button.disabled:
			return
		_tween_button(button, Vector2.ONE)
	)
	button.button_down.connect(func() -> void:
		if button.disabled:
			return
		_tween_button(button, Vector2.ONE * 0.97)
	)
	button.button_up.connect(func() -> void:
		if button.disabled:
			return
		_tween_button(button, Vector2.ONE * hover_scale)
	)


func _tween_button(button: BaseButton, target_scale: Vector2) -> void:
	var tween := create_tween()
	tween.tween_property(button, "scale", target_scale, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
