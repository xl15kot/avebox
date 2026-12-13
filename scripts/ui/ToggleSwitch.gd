extends Control
# Минималистичный переключатель в стиле нового меню: белая рамка и квадратный
# ползунок. Сделан отдельным Control, чтобы не зависеть от стилей Button.
signal toggled(pressed)

var on : bool = false setget set_on
var _hover : bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	connect("mouse_entered", self, "_on_hover", [true])
	connect("mouse_exited", self, "_on_hover", [false])


func set_on(value : bool) -> void:
	if on == value:
		update()
		return
	on = value
	update()


func _on_hover(value : bool) -> void:
	_hover = value
	update()


func _gui_input(event : InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == BUTTON_LEFT and event.pressed:
			set_on(not on)
			emit_signal("toggled", on)
			accept_event()


func _draw() -> void:
	var w : float = max(1.0, rect_size.x)
	var h : float = max(1.0, rect_size.y)
	var border : float = max(1.0, round(h * 0.1))
	var col : Color = Color(1, 1, 1, 1.0 if _hover else 0.82)
	draw_rect(Rect2(0, 0, w, h), col, false, border)
	var knob : float = max(2.0, h - border * 4.0)
	var x : float = w - knob - border * 2.0 if on else border * 2.0
	draw_rect(Rect2(x, (h - knob) * 0.5, knob, knob), col)
