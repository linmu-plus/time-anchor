extends CanvasLayer

const CONFIG_PATH := "res://UI/config/game_ui_config.json"
const SCREEN_NONE := ""
const SCREEN_START := "start"
const SCREEN_LEVEL := "level"
const SCREEN_PAUSE := "pause"

@onready var root: Control = $Root
@onready var start_backdrop: Control = $Root/StartBackdrop
@onready var level_backdrop: Control = $Root/LevelBackdrop
@onready var bg_viewport_container: SubViewportContainer = $Root/BgViewportContainer
@onready var bg_viewport: SubViewport = $Root/BgViewportContainer/BgViewport
@onready var start_screen: Control = $Root/StartScreen
@onready var level_screen: Control = $Root/LevelScreen
@onready var pause_screen: Control = $Root/PauseScreen
@onready var transition_overlay: ColorRect = $Root/TransitionOverlay
@onready var title_label: Label = $Root/StartScreen/TitleVBox/TitleLabel
@onready var subtitle_label: Label = $Root/StartScreen/TitleVBox/SubtitleLabel
@onready var author_label: Label = $Root/StartScreen/Credit/AuthorPanel/AuthorLabel
@onready var start_button: Button = $Root/StartScreen/ButtonVBox/StartButton
@onready var quit_button: Button = $Root/StartScreen/ButtonVBox/QuitButton
@onready var back_button: Button = $Root/LevelScreen/BackButton
@onready var level_grid: GridContainer = $Root/LevelScreen/Content/VBox/LevelGrid
@onready var resume_button: Button = $Root/PauseScreen/Center/PauseModal/VBox/ResumeButton
@onready var restart_button: Button = $Root/PauseScreen/Center/PauseModal/VBox/RestartButton
@onready var main_menu_button: Button = $Root/PauseScreen/Center/PauseModal/VBox/MainMenuButton
@onready var pause_modal: PanelContainer = $Root/PauseScreen/Center/PauseModal

var _config: Dictionary = {}
var _current_screen: String = SCREEN_NONE
var _current_level_scene: String = ""
var _is_transitioning: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 100
	root.theme = LineWorldTheme.create_theme()
	_apply_control_styles()
	_wire_actions()
	_load_config()
	_apply_config_to_screen()
	_rebuild_level_grid()
	transition_overlay.color = Color(0.0, 0.0, 0.0, 0.0)
	# Autoload 在主场景之前初始化，需等一帧让 current_scene 就绪后再判断
	# 仅当运行的是主场景（boot.tscn）时才显示启动菜单；单独运行其他场景时不抢占
	root.visible = false
	await get_tree().process_frame
	var main_scene_path := String(ProjectSettings.get_setting("application/run/main_scene", ""))
	var current := get_tree().current_scene
	if current != null and current.scene_file_path == main_scene_path:
		_show_start_menu(false)


func _input(event: InputEvent) -> void:
	if _is_transitioning:
		return
	if event.is_echo():
		return
	if not event.is_action_pressed("pause_menu"):
		return
	get_viewport().set_input_as_handled()
	match _current_screen:
		SCREEN_LEVEL:
			_show_start_menu()
		SCREEN_PAUSE:
			_resume_game()
		SCREEN_START:
			pass
		_:
			_pause_game()


func _apply_control_styles() -> void:
	title_label.add_theme_font_size_override("font_size", 84)
	title_label.add_theme_color_override("font_color", Color(0.92, 0.95, 1.0, 1.0))
	title_label.add_theme_color_override("font_outline_color", Color(0.05, 0.07, 0.12, 1.0))
	title_label.add_theme_constant_override("outline_size", 4)
	subtitle_label.add_theme_font_size_override("font_size", 18)
	subtitle_label.add_theme_color_override("font_color", Color(0.72, 0.82, 1.0, 0.85))
	author_label.add_theme_font_size_override("font_size", 16)
	author_label.add_theme_color_override("font_color", Color(0.85, 0.92, 1.0, 0.95))
	# 开始菜单按钮：统一字号 + 半透明样式
	var btn_font_size := 22
	start_button.add_theme_font_size_override("font_size", btn_font_size)
	quit_button.add_theme_font_size_override("font_size", btn_font_size)
	_apply_transparent_button_style(start_button)
	_apply_transparent_button_style(quit_button)
	back_button.add_theme_font_size_override("font_size", 22)
	resume_button.add_theme_font_size_override("font_size", 28)
	restart_button.add_theme_font_size_override("font_size", 28)
	main_menu_button.add_theme_font_size_override("font_size", 28)


func _wire_actions() -> void:
	start_button.pressed.connect(_open_level_select)
	quit_button.pressed.connect(_quit_game)
	back_button.pressed.connect(_show_start_menu)
	resume_button.pressed.connect(_resume_game)
	restart_button.pressed.connect(_restart_current_level)
	main_menu_button.pressed.connect(_show_start_menu)

	for button in [start_button, quit_button, back_button, resume_button, restart_button, main_menu_button]:
		_install_button_feedback(button)


func _load_config() -> void:
	_config = _default_config()
	if not FileAccess.file_exists(CONFIG_PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
	if parsed is Dictionary:
		_config.merge(parsed, true)


func _apply_config_to_screen() -> void:
	title_label.text = String(_config.get("game_title", "LINE\nWORLD"))
	subtitle_label.text = String(_config.get("game_subtitle", ""))
	author_label.text = String(_config.get("author_text", ""))


func _rebuild_level_grid() -> void:
	for child in level_grid.get_children():
		child.queue_free()

	var levels: Array = _config.get("levels", [])
	var count: int = max(levels.size(), 1)
	level_grid.columns = clampi(ceili(sqrt(float(count))), 1, 4)

	for index in range(levels.size()):
		var level_info: Dictionary = levels[index]
		var button := Button.new()
		var unlocked := bool(level_info.get("unlocked", true))
		button.text = str(int(level_info.get("number", index + 1)))
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(220.0, 136.0)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.size_flags_vertical = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 34)
		button.add_theme_stylebox_override("normal", LineWorldTheme.make_level_style(not unlocked))
		button.add_theme_stylebox_override("hover", LineWorldTheme.make_level_hover_style())
		button.add_theme_stylebox_override("pressed", LineWorldTheme.make_level_pressed_style())
		button.add_theme_stylebox_override("disabled", LineWorldTheme.make_level_style(true))
		button.disabled = not unlocked
		level_grid.add_child(button)
		_install_button_feedback(button, 1.02)
		if unlocked:
			button.pressed.connect(_start_level.bind(level_info))


func _open_level_select() -> void:
	_set_tree_paused(true)
	_show_screen(SCREEN_LEVEL)


func _show_start_menu(animated: bool = true) -> void:
	_set_tree_paused(true)
	_show_screen(SCREEN_START, animated)


func _pause_game() -> void:
	if _current_scene_path().is_empty():
		return
	_set_tree_paused(true)
	_show_screen(SCREEN_PAUSE)
	var tween := create_tween()
	pause_modal.scale = Vector2(0.96, 0.96)
	tween.tween_property(pause_modal, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _resume_game() -> void:
	_set_tree_paused(false)
	_current_screen = SCREEN_NONE
	root.visible = false
	bg_viewport_container.visible = false
	bg_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _restart_current_level() -> void:
	var scene_path := _current_scene_path()
	if scene_path.is_empty():
		return
	_current_level_scene = scene_path
	await _transition_to_scene(scene_path, true)


## 通关当前关卡：解锁下一关并切换场景。由关卡脚本在玩家通过门时调用。
func complete_current_level() -> void:
	if _is_transitioning:
		return
	var current_path := _current_scene_path()
	var levels: Array = _config.get("levels", [])
	var current_idx: int = -1
	for i in range(levels.size()):
		if String(levels[i].get("scene", "")) == current_path:
			current_idx = i
			break
	if current_idx >= 0 and current_idx + 1 < levels.size():
		levels[current_idx + 1]["unlocked"] = true
		_rebuild_level_grid()
		var next_scene := String(levels[current_idx + 1].get("scene", ""))
		if not next_scene.is_empty():
			print("[UI] 通关 → 进入下一关: %s" % next_scene)
			# _transition_to_scene 内部会立即置 _is_transitioning=true，防止重入
			await _transition_to_scene(next_scene, false)
			return
	# 没有下一关或当前关不在配置中：返回主菜单
	print("[UI] 通关 → 已是最后一关或未找到配置，返回主菜单")
	_show_start_menu()


func _start_level(level_info: Dictionary) -> void:
	var scene_path := String(level_info.get("scene", ""))
	if scene_path.is_empty():
		return
	_current_level_scene = scene_path
	await _transition_to_scene(scene_path, false)


func _quit_game() -> void:
	get_tree().quit()


func _transition_to_scene(scene_path: String, reload_current: bool) -> void:
	_is_transitioning = true
	root.visible = true
	await _fade_overlay(1.0, 0.18)
	_set_tree_paused(false)
	var error := OK
	if reload_current:
		error = get_tree().reload_current_scene()
	else:
		error = get_tree().change_scene_to_file(scene_path)
	if error != OK:
		push_error("Failed to load scene: %s" % scene_path)
		_show_screen(SCREEN_LEVEL, false)
		await _fade_overlay(0.0, 0.18)
		_is_transitioning = false
		return
	await get_tree().process_frame
	await get_tree().process_frame
	_current_level_scene = _current_scene_path()
	_resume_game()
	await _fade_overlay(0.0, 0.2)
	_is_transitioning = false


func _show_screen(screen_name: String, animated: bool = true) -> void:
	_current_screen = screen_name
	root.visible = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	var targets := {
		SCREEN_START: [start_backdrop, start_screen],
		SCREEN_LEVEL: [level_backdrop, level_screen],
		SCREEN_PAUSE: [pause_screen]
	}

	# 3D 动态背景仅在开始菜单显示
	bg_viewport_container.visible = (screen_name == SCREEN_START)
	# 离开开始菜单时停止 SubViewport 渲染，节省 GPU 资源
	if screen_name == SCREEN_START:
		bg_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	else:
		bg_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED

	for control in [start_backdrop, level_backdrop, start_screen, level_screen, pause_screen]:
		var should_show: bool = control in targets.get(screen_name, [])
		if animated:
			_fade_control(control, should_show)
		else:
			control.visible = should_show
			control.modulate.a = 1.0 if should_show else 0.0


func _fade_control(control: CanvasItem, should_show: bool) -> void:
	var tween := create_tween()
	if should_show:
		control.visible = true
		tween.tween_property(control, "modulate:a", 1.0, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	else:
		tween.tween_property(control, "modulate:a", 0.0, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.finished.connect(func() -> void:
			if control.modulate.a <= 0.01:
				control.visible = false
		)


func _fade_overlay(target_alpha: float, duration: float) -> void:
	var tween := create_tween()
	tween.tween_property(transition_overlay, "color:a", target_alpha, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	await tween.finished


func _set_tree_paused(paused_value: bool) -> void:
	get_tree().paused = paused_value
	process_mode = Node.PROCESS_MODE_ALWAYS


func _current_scene_path() -> String:
	if get_tree().current_scene == null:
		return _current_level_scene
	return String(get_tree().current_scene.scene_file_path)


func _default_config() -> Dictionary:
	return {
		"game_title": "LINE\nWORLD",
		"game_subtitle": "Prototype",
		"author_text": "",
		"levels": [
			{
				"number": 1,
				"scene": "res://main.tscn",
				"unlocked": true
			}
		]
	}


## 为开始菜单按钮应用半透明玻璃风格样式，不遮挡3D背景
func _apply_transparent_button_style(button: Button) -> void:
	var normal_style := StyleBoxFlat.new()
	normal_style.bg_color = Color(0.04, 0.1, 0.22, 0.45)
	normal_style.border_color = Color(0.36, 0.58, 0.96, 0.35)
	normal_style.border_width_left = 1
	normal_style.border_width_top = 1
	normal_style.border_width_right = 1
	normal_style.border_width_bottom = 1
	normal_style.corner_radius_top_left = 14
	normal_style.corner_radius_top_right = 14
	normal_style.corner_radius_bottom_right = 14
	normal_style.corner_radius_bottom_left = 14
	normal_style.content_margin_left = 20
	normal_style.content_margin_right = 20
	normal_style.content_margin_top = 12
	normal_style.content_margin_bottom = 12
	normal_style.shadow_color = Color(0.15, 0.35, 0.8, 0.12)
	normal_style.shadow_size = 10

	var hover_style := normal_style.duplicate()
	hover_style.bg_color = Color(0.08, 0.2, 0.42, 0.65)
	hover_style.border_color = Color(0.5, 0.72, 1.0, 0.6)

	var pressed_style := normal_style.duplicate()
	pressed_style.bg_color = Color(0.06, 0.16, 0.34, 0.75)
	pressed_style.border_color = Color(0.42, 0.68, 1.0, 0.5)

	button.add_theme_stylebox_override("normal", normal_style)
	button.add_theme_stylebox_override("hover", hover_style)
	button.add_theme_stylebox_override("pressed", pressed_style)


func _install_button_feedback(button: BaseButton, hover_scale: float = 1.03) -> void:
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
		_tween_button(button, Vector2.ONE * 0.98)
	)
	button.button_up.connect(func() -> void:
		if button.disabled:
			return
		_tween_button(button, Vector2.ONE * hover_scale)
	)


func _tween_button(button: BaseButton, target_scale: Vector2) -> void:
	var tween := create_tween()
	tween.tween_property(button, "scale", target_scale, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
