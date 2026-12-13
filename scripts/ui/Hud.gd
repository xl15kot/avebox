extends CanvasLayer
# Heads-up display host. All geometry is drawn by the child Control script so
# the layout is resolution independent and cheap.

const DRAW_SCRIPT := preload("res://scripts/ui/HudDraw.gd")

onready var draw_node: Control = $Draw

var player: Node = null
var chat_lines: Array = []
var toast_text := ""
var toast_t := 0.0
var damage_flash := 0.0
var kill_feed: Array = []


func _ready() -> void:
	layer = 200
	if draw_node == null:
		draw_node = Control.new()
		draw_node.name = "Draw"
		draw_node.set_anchors_and_margins_preset(Control.PRESET_WIDE)
		draw_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(draw_node)
		draw_node.set_script(DRAW_SCRIPT)
	draw_node.hud = self
	_bind_player()


func _process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		_bind_player()
	if toast_t > 0.0:
		toast_t -= delta
	damage_flash = max(0.0, damage_flash - delta * 2.6)
	for i in range(chat_lines.size() - 1, -1, -1):
		var e: Dictionary = chat_lines[i]
		e["t"] = float(e.get("t", 0.0)) - delta
		if float(e["t"]) <= 0.0:
			chat_lines.remove(i)
	if draw_node != null:
		draw_node.update()


func _bind_player() -> void:
	var sc := get_tree().current_scene
	if sc != null and sc.has_method("player"):
		var p = sc.player()
		if p != player:
			player = p
			if player != null:
				if not player.is_connected("damaged", self, "_on_damaged"):
					player.connect("damaged", self, "_on_damaged")
				if not player.is_connected("died", self, "_on_died"):
					player.connect("died", self, "_on_died")


func _on_damaged(amount: float, _hp: float) -> void:
	damage_flash = clamp(damage_flash + amount / 55.0, 0.0, 0.85)


func _on_died() -> void:
	damage_flash = 0.9
	toast("Вы погибли")


func chat_line(nick: String, text: String) -> void:
	chat_lines.append({"nick": nick, "text": text, "t": 9.0})
	while chat_lines.size() > 8:
		chat_lines.pop_front()


func toast(text: String) -> void:
	toast_text = text
	toast_t = 2.4
