extends Reference
# UiKit — общий набор цветов, стилей темы и фабрик виджетов для Menu и Pause.
# Методы статические, класс используется как пространство имён через preload:
#     const Ui := preload("res://scripts/ui/UiKit.gd")
# Так один и тот же вид меню/настроек не дублируется в двух местах.

# Дизайн-высота: при ней масштаб интерфейса = 1.
const REF_H : float = 900.0
const FONT_PATH : String = "res://assets/fonts/Inter-Black.ttf"

const COL_BG := Color(0.04, 0.04, 0.04, 1.0)
const COL_PANEL := Color(0.067, 0.067, 0.067, 0.98)
const COL_BORDER := Color(1, 1, 1, 0.95)
const COL_TEXT := Color(1, 1, 1, 0.72)
const COL_TEXT_HI := Color(1, 1, 1, 1.0)
const COL_TEXT_DIM := Color(1, 1, 1, 0.55)
const COL_ACCENT := Color(1, 1, 1, 1.0)
const COL_ACCENT_BG := Color(1, 1, 1, 0.16)
const COL_WARN := Color(0.9, 0.35, 0.3)

# A small radius keeps the original black/white hairline language while taking
# the hard pixel edges off buttons, panels and fields.
const CORNER := 4

const ToggleSwitch := preload("res://scripts/ui/ToggleSwitch.gd")


# ---------- масштаб / шрифты ----------

# Масштаб интерфейса от высоты окна (не от пикселизации 3D-мира).
static func compute_scale(h : float) -> float:
	if h < 16.0:
		h = REF_H
	return clamp(h / REF_H, 0.85, 3.0)


# Дизайнерская величина -> пиксели с учётом масштаба.
static func px(scale : float, x : float) -> int:
	return int(max(1.0, round(x * scale)))


static func load_font_data() -> DynamicFontData:
	return load(FONT_PATH) as DynamicFontData


static func make_font(data : DynamicFontData, size_px : int, spacing := 0, weight_bold := false) -> DynamicFont:
	var f := DynamicFont.new()
	f.font_data = data
	f.size = max(7, size_px)
	f.use_filter = true
	f.extra_spacing_char = max(0, spacing)
	if weight_bold and data != null:
		f.outline_size = max(1, int(round(size_px * 0.02)))
		f.outline_color = Color(1, 1, 1, 1)
	return f


# ---------- стили ----------

static func sb(bg : Color, corner := 0, border := 0, bcol := Color(0, 0, 0, 0), pad_x := 0, pad_y := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	if corner <= 0:
		corner = CORNER
	s.bg_color = bg
	s.corner_radius_top_left = corner
	s.corner_radius_top_right = corner
	s.corner_radius_bottom_left = corner
	s.corner_radius_bottom_right = corner
	if border > 0:
		s.border_width_left = border
		s.border_width_top = border
		s.border_width_right = border
		s.border_width_bottom = border
		s.border_color = bcol
	if pad_x > 0:
		s.content_margin_left = pad_x
		s.content_margin_right = pad_x
	if pad_y > 0:
		s.content_margin_top = pad_y
		s.content_margin_bottom = pad_y
	return s


# Круглый «ползунок» нужного размера (генерируется в рантайме).
static func dot_icon(size_px : int, col : Color) -> ImageTexture:
	var img := Image.new()
	img.create(size_px, size_px, false, Image.FORMAT_RGBA8)
	img.lock()
	var c : float = float(size_px) * 0.5
	for y in range(size_px):
		for x in range(size_px):
			var d : float = Vector2(x + 0.5, y + 0.5).distance_to(Vector2(c, c))
			var a : float = clamp(c - 0.5 - d + 1.0, 0.0, 1.0)
			img.set_pixel(x, y, Color(col.r, col.g, col.b, col.a * a))
	img.unlock()
	var t := ImageTexture.new()
	t.create_from_image(img, Texture.FLAG_FILTER)
	return t


# Квадратный маркер слайдера — в стиле нового минималистичного UI.
static func square_icon(size_px : int, col : Color) -> ImageTexture:
	var img := Image.new()
	img.create(size_px, size_px, false, Image.FORMAT_RGBA8)
	img.fill(col)
	var t := ImageTexture.new()
	t.create_from_image(img, Texture.FLAG_FILTER)
	return t


static func button_styles(th : Theme, type : String, scale : float, pad_x : int, pad_y : int) -> void:
	var border : int = max(1, px(scale, 2))
	th.set_stylebox("normal", type, sb(Color(0, 0, 0, 0), 0, border, COL_BORDER, pad_x, pad_y))
	th.set_stylebox("hover", type, sb(Color(1, 1, 1, 0.09), 0, border, COL_BORDER, pad_x, pad_y))
	th.set_stylebox("pressed", type, sb(Color(1, 1, 1, 0.18), 0, border, COL_BORDER, pad_x, pad_y))
	th.set_stylebox("focus", type, sb(Color(0, 0, 0, 0), 0, border, Color(1, 1, 1, 0.55), pad_x, pad_y))
	th.set_stylebox("disabled", type, sb(Color(0, 0, 0, 0.12), 0, border, Color(1, 1, 1, 0.2), pad_x, pad_y))
	th.set_color("font_color", type, COL_TEXT)
	th.set_color("font_color_hover", type, COL_TEXT_HI)
	th.set_color("font_color_pressed", type, COL_TEXT_HI)
	th.set_color("font_color_disabled", type, COL_TEXT_DIM)


# Общая тема. grabber/scrollbars включаются только там, где нужны (пауза).
static func build_theme(body_font : DynamicFont, scale : float, pad_x := 0, pad_y := 0, grabber := false, scrollbars := false) -> Theme:
	var th := Theme.new()
	th.default_font = body_font
	if pad_x <= 0:
		pad_x = px(scale, 10)
	if pad_y <= 0:
		pad_y = px(scale, 4)

	var panel := sb(COL_PANEL, 0, max(1, px(scale, 2)), COL_BORDER)
	th.set_stylebox("panel", "PanelContainer", panel)
	th.set_stylebox("panel", "Panel", panel)

	button_styles(th, "Button", scale, pad_x, pad_y)
	button_styles(th, "OptionButton", scale, pad_x, pad_y)
	th.set_color("font_color", "Label", COL_TEXT)

	var track := sb(Color(0.2, 0.2, 0.2, 1.0), 0)
	var fill := sb(COL_ACCENT, 0)
	if scrollbars:
		track.content_margin_top = px(scale, 3)
		track.content_margin_bottom = px(scale, 3)
		fill.content_margin_top = px(scale, 3)
		fill.content_margin_bottom = px(scale, 3)
	th.set_stylebox("slider", "HSlider", track)
	th.set_stylebox("grabber_area", "HSlider", fill)
	th.set_stylebox("grabber_area_highlight", "HSlider", fill)

	var le := sb(Color(0.067, 0.067, 0.067, 1.0), 0, max(1, px(scale, 2)), COL_BORDER, px(scale, 10), px(scale, 6))
	th.set_stylebox("normal", "LineEdit", le)
	th.set_stylebox("focus", "LineEdit", sb(Color(0.11, 0.11, 0.11, 1.0), 0, max(1, px(scale, 2)), COL_ACCENT, px(scale, 10), px(scale, 6)))
	th.set_color("font_color", "LineEdit", COL_TEXT_HI)
	th.set_color("caret_color", "LineEdit", COL_ACCENT)

	if grabber:
		var g := square_icon(px(scale, 14), COL_ACCENT)
		th.set_icon("grabber", "HSlider", g)
		th.set_icon("grabber_highlight", "HSlider", g)

	if scrollbars:
		var sb_bg := sb(Color(0.1, 0.1, 0.1, 1.0), 0)
		sb_bg.content_margin_left = px(scale, 3)
		sb_bg.content_margin_right = px(scale, 3)
		var sb_gr := sb(Color(0.2, 0.2, 0.2, 1.0), 0)
		sb_gr.content_margin_left = px(scale, 4)
		sb_gr.content_margin_right = px(scale, 4)
		for t in ["VScrollBar", "HScrollBar"]:
			th.set_stylebox("scroll", t, sb_bg)
			th.set_stylebox("grabber", t, sb_gr)
			th.set_stylebox("grabber_highlight", t, sb_gr)
			th.set_stylebox("grabber_pressed", t, sb_gr)

	return th


# ---------- фабрики виджетов ----------

static func separator(scale : float) -> ColorRect:
	var s := ColorRect.new()
	s.color = COL_BORDER
	s.rect_min_size = Vector2(0, px(scale, 1))
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return s


static func section(parent : Node, text : String, scale : float) -> void:
	var l := Label.new()
	l.text = text
	l.add_color_override("font_color", COL_TEXT_DIM)
	parent.add_child(l)
	parent.add_child(separator(scale))


static func row(parent : Node, text : String, ctrl : Control, scale : float) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_constant_override("separation", px(scale, 8))
	parent.add_child(h)
	var l := Label.new()
	l.text = text
	l.rect_min_size = Vector2(px(scale, 160), 0)
	l.valign = Label.VALIGN_CENTER
	h.add_child(l)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(ctrl)
	return h


static func line(parent : Node, text : String, val : String, scale : float) -> LineEdit:
	var e := LineEdit.new()
	e.text = val
	row(parent, text, e, scale)
	return e


static func slider(mn : float, mx : float, step : float, val : float, scale : float) -> HSlider:
	var s := HSlider.new()
	s.min_value = mn
	s.max_value = mx
	s.step = step
	s.value = val
	s.rect_min_size = Vector2(px(scale, 160), 0)
	return s


static func toggle(initial : bool, scale : float) -> Control:
	var t = ToggleSwitch.new()
	t.on = initial
	t.rect_min_size = Vector2(px(scale, 40), px(scale, 18))
	return t


# Единый вид и текст переключателя «[x] вкл / [ ] выкл».
static func set_toggle(b : Button, on : bool) -> void:
	b.pressed = on
	b.text = "[x] вкл" if on else "[ ] выкл"


static func button(parent : Node, text : String, target : Object, method : String) -> Button:
	var b := Button.new()
	b.text = text
	b.connect("pressed", target, method)
	parent.add_child(b)
	return b


# Пункт меню: плоская текстовая кнопка, выровненная по левому краю.
static func menu_button(parent : Node, text : String, target : Object, method : String, font : Font, scale : float) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.align = Button.ALIGN_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.rect_min_size = Vector2(0, px(scale, 24))
	b.add_font_override("font", font)
	b.add_color_override("font_color", COL_TEXT_DIM)
	b.add_color_override("font_color_hover", COL_TEXT_HI)
	b.add_color_override("font_color_pressed", COL_TEXT_HI)
	var empty := StyleBoxEmpty.new()
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_stylebox_override(st, empty)
	b.connect("pressed", target, method)
	parent.add_child(b)
	return b


# Разрядка: вставляет пробелы между буквами заголовка.
static func spaced(t : String) -> String:
	var out : String = ""
	for i in range(t.length()):
		if i > 0:
			out += " "
		out += t[i]
	return out


static func clear(node : Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()
