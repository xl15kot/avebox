extends Reference
# Compatibility widget kit for the Q menu, map editor and console.
#
# The main menu is the single visual reference for the whole game. This file
# deliberately forwards fonts, palette and widget construction to MenuUiKit so
# every overlay uses the exact same black glass, 2 px white hairline borders,
# Inter Black typography and white primary buttons.
#
# Keep the public API stable: older overlays call Ui.button(), Ui.label(),
# Ui.panel_style() and friends without knowing about MenuUiKit.

const Menu := preload("res://scripts/ui/MenuUiKit.gd")
const ToggleSwitch := preload("res://scripts/ui/ToggleSwitch.gd")

const REF_H : float = 900.0
const TITLE_FONT := "res://assets/fonts/Inter-Black.ttf"

# Same palette as the main menu.
const BG := Color(0.04, 0.04, 0.04, 1.0)
const BG_SOFT := Color(0.067, 0.067, 0.067, 1.0)
const PANEL := Color(0.067, 0.067, 0.067, 0.98)
const PANEL_HOVER := Color(1, 1, 1, 0.10)
const BORDER := Color(1, 1, 1, 0.95)
const BORDER_HOT := Color(1, 1, 1, 1.0)
const BORDER_DIM := Color(1, 1, 1, 0.55)
const TEXT := Color(1, 1, 1, 0.72)
const DIM := Color(1, 1, 1, 0.55)
const ACCENT := Color(1, 1, 1, 1.0)
const ACCENT_SOFT := Color(1, 1, 1, 0.16)
const DANGER := Color(0.9, 0.35, 0.3)
const OK := Color(0.4, 0.82, 0.52)


# ---------------------------------------------------------------- scale / fonts

static func _scale() -> float:
	var h := OS.window_size.y
	if h < 16.0:
		h = REF_H
	return clamp(h / REF_H, 0.85, 3.0)


static func px(scale : float, x : float) -> int:
	return int(max(1.0, round(x * scale)))


static func compute_scale(h : float) -> float:
	if h < 16.0:
		h = REF_H
	return clamp(h / REF_H, 0.85, 3.0)


static func _font(size : int, spaced := 0, bold := false) -> DynamicFont:
	var s := _scale()
	return Menu.make_font(Menu.load_font_data(), max(7, int(round(size * s))),
			int(round(spaced * s)), bold)


static func title_font(size : int) -> DynamicFont:
	return _font(size, 0, true)


static func mono_font(size : int) -> DynamicFont:
	# The reference UI has no mono face. Keep the API name so callers do not
	# break, but always render in the same Inter Black as the main menu.
	return _font(size)


# ---------------------------------------------------------------- styles

# Slight rounding, 2 px white hairline border, roomy padding — the signature
# look of every main-menu window. The shared sb() helper applies the small
# radius; `radius` is accepted for API compatibility but the visual language
# keeps a single radius everywhere.
static func panel_style(fill : Color = PANEL, border : Color = BORDER,
		width := 2, _radius := 0) -> StyleBoxFlat:
	var s := Menu.sb(fill, 0, max(2, int(width)), border)
	var sc := _scale()
	s.content_margin_left = px(sc, 12)
	s.content_margin_right = px(sc, 12)
	s.content_margin_top = px(sc, 8)
	s.content_margin_bottom = px(sc, 8)
	return s


static func square_icon(size_px : int, col : Color) -> ImageTexture:
	return Menu.square_icon(size_px, col)


static func _button_styles(b : Button, primary : bool) -> void:
	var sc := _scale()
	var border := max(2, px(sc, 2))
	var pad_x := px(sc, 20)
	var pad_y := px(sc, 8)
	var normal := Color(1, 1, 1, 1) if primary else Color(0, 0, 0, 0)
	var hover := Color(0.88, 0.88, 0.88, 1) if primary else Color(1, 1, 1, 0.10)
	var pressed := Color(0.78, 0.78, 0.78, 1) if primary else Color(1, 1, 1, 0.20)
	var font := Color(0.04, 0.04, 0.04, 1) if primary else TEXT
	var font_hi := Color(0.04, 0.04, 0.04, 1) if primary else ACCENT
	b.add_stylebox_override("normal", Menu.sb(normal, 0, border, BORDER, pad_x, pad_y))
	b.add_stylebox_override("hover", Menu.sb(hover, 0, border, BORDER, pad_x, pad_y))
	b.add_stylebox_override("pressed", Menu.sb(pressed, 0, border, BORDER, pad_x, pad_y))
	b.add_stylebox_override("focus", Menu.sb(Color(0, 0, 0, 0), 0, border, BORDER_DIM, pad_x, pad_y))
	b.add_stylebox_override("disabled", Menu.sb(Color(0, 0, 0, 0.12), 0, border,
			Color(1, 1, 1, 0.2), pad_x, pad_y))
	b.add_color_override("font_color", font)
	b.add_color_override("font_color_hover", font_hi)
	b.add_color_override("font_color_pressed", font_hi)
	b.add_color_override("font_color_disabled", DIM)


# ---------------------------------------------------------------- widgets

static func button(text : String, size := 15, accent := false) -> Button:
	var b := Button.new()
	b.text = text
	b.add_font_override("font", _font(size))
	b.rect_min_size = Vector2(0, px(_scale(), 38))
	_button_styles(b, accent)
	return b


# Large flat navigation button, exactly like the left column of the main menu.
static func nav_button(text : String, size := 18) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.align = Button.ALIGN_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.rect_min_size = Vector2(0, px(_scale(), 30))
	b.add_font_override("font", _font(size, 1))
	b.add_color_override("font_color", DIM)
	b.add_color_override("font_color_hover", ACCENT)
	b.add_color_override("font_color_pressed", ACCENT)
	var empty := StyleBoxEmpty.new()
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_stylebox_override(st, empty)
	return b


static func label(text : String, size := 14, color : Color = TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_font_override("font", _font(size))
	l.add_color_override("font_color", color)
	return l


static func heading(text : String, size := 34) -> Label:
	var l := Label.new()
	l.text = text
	l.add_font_override("font", _font(size, 1, true))
	l.add_color_override("font_color", Color(1, 1, 1, 1.0))
	return l


static func caption(text : String) -> Label:
	return label(text, 12, DIM)


static func field(text := "", placeholder := "") -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.placeholder_text = placeholder
	e.add_font_override("font", _font(14))
	e.add_stylebox_override("normal", panel_style(BG_SOFT, BORDER, 2, 0))
	e.add_stylebox_override("focus", panel_style(Color(0.11, 0.11, 0.11, 1.0), ACCENT, 2, 0))
	e.add_color_override("font_color", Color(1, 1, 1, 1.0))
	e.add_color_override("font_color_placeholder", Color(1, 1, 1, 0.28))
	e.add_color_override("caret_color", ACCENT)
	e.rect_min_size = Vector2(0, px(_scale(), 34))
	return e


static func spacer(h : float) -> Control:
	var c := Control.new()
	c.rect_min_size = Vector2(0, h)
	return c


static func hseparator(color : Color = BORDER) -> Control:
	var c := ColorRect.new()
	c.color = color
	c.rect_min_size = Vector2(0, 1)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func slider(value : float, minv : float, maxv : float, step := 0.01) -> HSlider:
	var s := HSlider.new()
	s.min_value = minv
	s.max_value = maxv
	s.step = step
	s.value = value
	s.rect_min_size = Vector2(px(_scale(), 120), px(_scale(), 22))
	var track := Menu.sb(Color(0.2, 0.2, 0.2, 1.0), 0, 0, Color(0, 0, 0, 0))
	var fill := Menu.sb(ACCENT, 0, 0, Color(0, 0, 0, 0))
	var track_h := px(_scale(), 4)
	track.content_margin_top = track_h
	track.content_margin_bottom = track_h
	fill.content_margin_top = track_h
	fill.content_margin_bottom = track_h
	s.add_stylebox_override("slider", track)
	s.add_stylebox_override("grabber_area", fill)
	s.add_stylebox_override("grabber_area_highlight", fill)
	var g := Menu.square_icon(px(_scale(), 14), ACCENT)
	s.add_icon_override("grabber", g)
	s.add_icon_override("grabber_highlight", g)
	return s


# The main menu uses ToggleSwitch instead of a checkbox. Return the same
# control here so Q menu toggles look identical to settings switches.
static func toggle(on : bool) -> Control:
	var t = ToggleSwitch.new()
	t.on = on
	t.rect_min_size = Vector2(px(_scale(), 40), px(_scale(), 18))
	return t


static func set_toggle(b : Button, on : bool) -> void:
	b.pressed = on
	b.text = "[x] вкл" if on else "[ ] выкл"


static func option(items : Array, selected := 0) -> OptionButton:
	var o := OptionButton.new()
	for it in items:
		o.add_item(String(it))
	o.selected = clamp(selected, 0, max(items.size() - 1, 0))
	o.add_font_override("font", _font(13))
	_button_styles(o, false)
	o.add_color_override("font_color", TEXT)
	o.add_color_override("font_color_hover", ACCENT)
	return o


static func clear(node : Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


static func row(spacing := 8) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_constant_override("separation", spacing)
	return h


static func col(spacing := 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_constant_override("separation", spacing)
	return v
