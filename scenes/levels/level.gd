extends Node3D

## 关卡基类脚本：监听门通过信号，玩家穿过门后自动进入下一关。
## 同时通过 rewindable_nodes 白名单控制本关哪些节点参与倒带。
##
## 机制：
## - 各 rewindable 脚本（rewindable_item.gd / player.gd / door.gd / pullrod.gd / button.gd）
##   不再无条件自注册，改为由本脚本在 _ready 中统一注册。
## - _ready 时为本关 rewindable_nodes 列表中的每个节点打上 "rewind_whitelisted" meta，
##   再调用 RewindManager.register_object。未列入的节点不参与倒带。
## - rewindable_item.gd 的 _enter_tree 会检查 meta：拾取 re-parent 时再次进入场景树，
##   meta 已存在，物体会自行重注册——保证拾取后仍可倒带。
## - _ready 顺序为子节点先于父节点，故各子节点的 _ready 时尚无 meta，不会自注册；
##   由本脚本 _ready 统一注册，时序正确。

## 本关参与倒带的节点白名单。在关卡场景的检查器中配置。
## 列入此数组的节点必须挂有 rewindable 脚本（实现 get_rewind_state/set_rewind_state）。
@export var rewindable_nodes: Array[Node] = []


func _ready() -> void:
	_connect_doors()
	_register_rewindable_nodes()


func _connect_doors() -> void:
	# _ready 按子节点先于父节点的顺序调用，door 的 _ready 已先执行并加入 "door" 分组
	for door in get_tree().get_nodes_in_group("door"):
		if not door.player_entered.is_connected(_on_player_entered_door):
			door.player_entered.connect(_on_player_entered_door)


func _register_rewindable_nodes() -> void:
	for node in rewindable_nodes:
		if not node or not is_instance_valid(node):
			continue
		if not node.has_method("get_rewind_state"):
			push_warning("[Level] rewindable_nodes 中的节点 '%s' 缺少 get_rewind_state 方法，跳过" % node.name)
			continue
		node.set_meta("rewind_whitelisted", true)
		if not RewindManager.is_registered(node):
			RewindManager.register_object(node)
			print("[Level] 注册倒带节点: %s" % String(node.name))


## 玩家穿过门时调用，由 LineWorldUI 处理通关延迟与场景切换
func _on_player_entered_door() -> void:
	print("[Level] 玩家通过门 → 通关")
	LineWorldUI.complete_current_level()
