extends CanvasLayer
# Pause overlay in the classic Avebox style: black panels, white hairline
# borders, left-aligned text menu and a draggable-looking settings window.
#
# It owns its own UI (no gameplay HUD styling leaks in here) and pauses the
# tree while open. The world calls toggle() on ESC.

const Ui := preload("res://scripts/ui/MenuUiKit.gd")

var _open := false
var _settings_open := false

var _scale := 1.0
var _font_data: DynamicFontData = null
var _body_font: DynamicFont = null
var _small_font: DynamicFont = null
var _menu_font: DynamicFont = null
var _logo_font: DynamicFont = null
var _win_title_font: DynamicFont = null

var _root: Control
var _menu_col: VBoxContainer
var _settings_layer: Control
var _settings_window: PanelContainer
var _set_box: VBoxContainer
var _status: Label
var _time_value: Label
var _lod_value: Label
var _nick_field: LineEdit

var _resize_queued := false


func _ready() -> void:
	layer = 250
	pause_mode = PAUSE_MODE_PROCESS
	_font_data = Ui.load_font_data()
	_scale = Ui.compute_scale(get_viewport().size.y)
	_make_fonts()
	_build()
	_root.visible = false
	set_process_input(true)
	get_viewport().connect("size_changed", self, "_on_viewport_resized")


func _make_fonts() -> void:
	_body_font = Ui.make_font(_font_data, _s(14), _s(1))
	_small_font = Ui.make_font(_font_data, _s(12), _s(1))
	_menu_font = Ui.make_font(_font_data, _s(22), _s(2))
	_logo_font = Ui.make_font(_font_data, _s(42), _s(3))
	_win_title_font = Ui.make_font(_font_data, _s(16), _s(3))


func _s(x: float) -> int:
	return Ui.px(_scale, x)


func _on_viewport_resized() -> void:
	if _resize_queued:
		return
	_resize_queued = true
	call_deferred("_rebuild")


func _rebuild() -> void:
	_resize_queued = false
	var s := Ui.compute_scale(get_viewport().size.y)
	if abs(s - _scale) < 0.01 and _root != null:
		return
	_scale = s
	_make_fonts()
	var was_open := _open
	var was_settings := _settings_open
	if _root != null:
		_root.queue_free()
	_build()
	_settings_open = was_settings
	_open = was_open
	_root.visible = was_open
	_settings_layer.visible = was_settings
	_fit_settings_window()


# ---------------------------------------------------------------- API

func is_open() -> bool:
	return _open


func toggle() -> void:
	if _open:
		close()
	else:
		open()


func open() -> void:
	if _open:
		return
	_open = true
	_settings_open = false
	_root.visible = true
	_settings_layer.visible = false
	Settings.ui_open = true
	get_tree().paused = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_update_status()
	_sync_settings_values()


func close() -> void:
	if not _open:
		return
	_open = false
	_settings_open = false
	_root.visible = false
	_settings_layer.visible = false
	Settings.ui_open = false
	get_tree().paused = false
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _input(event: InputEvent) -> void:
	if not _open:
		return
	if event is InputEventKey and event.pressed and not event.echo \
			and event.scancode == KEY_ESCAPE:
		if _settings_open:
			_close_settings()
		else:
			close()
		get_tree().set_input_as_handled()


# ---------------------------------------------------------------- layout

func _build() -> void:
	_root = Control.new()
	_root.name = "PauseRoot"
	_root.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.theme = Ui.build_theme(_body_font, _scale, _s(12), _s(6), true, true)
	add_child(_root)

	var dim := ColorRect.new()
	dim.color = Color(0.012, 0.014, 0.02, 0.82)
	dim.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dim)

	var bg := ColorRect.new()
	bg.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg_mat := ShaderMaterial.new()
	bg_mat.shader = load("res://shaders/ui_bg.shader")
	if bg_mat.shader != null:
		bg_mat.set_shader_param("opacity", 0.55)
	bg.material = bg_mat
	_root.add_child(bg)

	# Left vertical menu (same rhythm as the main menu).
	_menu_col = VBoxContainer.new()
	_menu_col.anchor_top = 0.0
	_menu_col.anchor_bottom = 1.0
	_menu_col.margin_left = _s(70)
	_menu_col.margin_top = _s(90)
	_menu_col.margin_right = _s(430)
	_menu_col.margin_bottom = -_s(70)
	_menu_col.add_constant_override("separation", _s(6))
	_root.add_child(_menu_col)

	var logo := Label.new()
	logo.text = "AVEBOX"
	logo.add_font_override("font", _logo_font)
	logo.add_color_override("font_color", Ui.COL_TEXT_HI)
	_menu_col.add_child(logo)

	var sub := Label.new()
	sub.text = "ПАУЗА"
	sub.add_font_override("font", _small_font)
	sub.add_color_override("font_color", Ui.COL_TEXT_DIM)
	_menu_col.add_child(sub)

	var gap := Control.new()
	gap.rect_min_size = Vector2(0, _s(26))
	_menu_col.add_child(gap)

	Ui.menu_button(_menu_col, "ПРОДОЛЖИТЬ", self, "close", _menu_font, _scale)
	Ui.menu_button(_menu_col, "НАСТРОЙКИ", self, "_open_settings", _menu_font, _scale)
	Ui.menu_button(_menu_col, "В ГЛАВНОЕ МЕНЮ", self, "_to_menu", _menu_font, _scale)
	Ui.menu_button(_menu_col, "ВЫХОД", self, "_quit", _menu_font, _scale)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_menu_col.add_child(spacer)

	_status = Label.new()
	_status.add_font_override("font", _small_font)
	_status.add_color_override("font_color", Ui.COL_TEXT_DIM)
	_menu_col.add_child(_status)

	var hint := Label.new()
	hint.text = "~ консоль · Esc продолжить"
	hint.add_font_override("font", _small_font)
	hint.add_color_override("font_color", Color(1, 1, 1, 0.32))
	_menu_col.add_child(hint)

	var ver := Label.new()
	ver.text = "v1.0.7 alpha"
	ver.add_font_override("font", _small_font)
	ver.add_color_override("font_color", Color(1, 1, 1, 0.28))
	ver.anchor_left = 1.0
	ver.anchor_top = 1.0
	ver.anchor_right = 1.0
	ver.anchor_bottom = 1.0
	ver.margin_left = -_s(170)
	ver.margin_top = -_s(42)
	ver.margin_right = -_s(36)
	ver.margin_bottom = -_s(22)
	ver.align = Label.ALIGN_RIGHT
	_root.add_child(ver)

	_build_settings()
	_settings_layer.visible = false


func _build_settings() -> void:
	_settings_layer = Control.new()
	_settings_layer.name = "SettingsLayer"
	_settings_layer.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	_root.add_child(_settings_layer)

	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.012, 0.018, 0.55)
	dim.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_settings_layer.add_child(dim)

	var center := Control.new()
	center.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_settings_layer.add_child(center)

	_settings_window = PanelContainer.new()
	_settings_window.anchor_left = 0.5
	_settings_window.anchor_top = 0.5
	_settings_window.anchor_right = 0.5
	_settings_window.anchor_bottom = 0.5
	_settings_window.margin_left = -_s(320)
	_settings_window.margin_right = _s(320)
	_settings_window.margin_top = -_s(330)
	_settings_window.margin_bottom = _s(330)
	_settings_window.add_stylebox_override("panel",
			Ui.sb(Ui.COL_PANEL, 0, max(1, _s(2)), Ui.COL_BORDER, _s(22), _s(18)))
	center.add_child(_settings_window)
	_fit_settings_window()

	var root := VBoxContainer.new()
	root.add_constant_override("separation", _s(12))
	_settings_window.add_child(root)

	var head := HBoxContainer.new()
	head.add_constant_override("separation", _s(10))
	root.add_child(head)
	var title := Label.new()
	title.text = "НАСТРОЙКИ"
	title.add_font_override("font", _win_title_font)
	title.add_color_override("font_color", Ui.COL_TEXT_HI)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close_btn := Ui.button(head, "ЗАКРЫТЬ", self, "_close_settings")
	close_btn.rect_min_size = Vector2(_s(110), _s(30))
	root.add_child(Ui.separator(_scale))

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.scroll_horizontal_enabled = false
	root.add_child(scroll)

	_set_box = VBoxContainer.new()
	_set_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_set_box.add_constant_override("separation", _s(10))
	scroll.add_child(_set_box)

	_build_settings_body()

	var foot := HBoxContainer.new()
	foot.add_constant_override("separation", _s(10))
	root.add_child(foot)
	var back := Ui.button(foot, "НАЗАД", self, "_close_settings")
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back.rect_min_size = Vector2(0, _s(36))
	var resume := Ui.button(foot, "ПРОДОЛЖИТЬ ИГРУ", self, "close")
	resume.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	resume.rect_min_size = Vector2(0, _s(36))


func _fit_settings_window() -> void:
	if _settings_window == null or not is_instance_valid(_settings_window):
		return
	var vp: Vector2 = get_viewport().size
	var w: float = min(_s(640), vp.x * 0.94)
	var h: float = min(_s(660), vp.y * 0.90)
	_settings_window.margin_left = -w * 0.5
	_settings_window.margin_right = w * 0.5
	_settings_window.margin_top = -h * 0.5
	_settings_window.margin_bottom = h * 0.5


func _build_settings_body() -> void:
	# ---- graphics presets (Ultra included)
	Ui.section(_set_box, "ГРАФИКА", _scale)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_constant_override("hseparation", _s(8))
	grid.add_constant_override("vseparation", _s(8))
	_set_box.add_child(grid)
	for item in [
			["УЛЬТРА", Settings.PRESET_ULTRA],
			["ВЫСОКИЙ", Settings.PRESET_HIGH],
			["СРЕДНИЙ", Settings.PRESET_MEDIUM],
			["НИЗКИЙ", Settings.PRESET_LOW],
			["ПИКСЕЛЬ", Settings.PRESET_PIXEL],
			["POTATO", Settings.PRESET_POTATO],
		]:
		var b := Button.new()
		b.text = String(item[0])
		b.connect("pressed", self, "_on_preset", [int(item[1])])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.rect_min_size = Vector2(0, _s(32))
		grid.add_child(b)

	_set_box.add_child(_toggle_row("ТУМАН", bool(Settings.data.get("fog", true)), "_on_fog"))
	_set_box.add_child(_toggle_row("SSAO", bool(Settings.data.get("ssao", true)), "_on_ssao"))
	_set_box.add_child(_toggle_row("СВЕЧЕНИЕ / BLICKS", bool(Settings.data.get("glow", true)), "_on_glow"))
	_set_box.add_child(_toggle_row("ОТРАЖЕНИЯ (ULTRA)", Settings.reflections_enabled(), "_on_reflections"))
	_set_box.add_child(_toggle_row("V-SYNC", bool(Settings.data.get("vsync", true)), "_on_vsync"))

	# ---- shadows / performance
	Ui.section(_set_box, "ПРОИЗВОДИТЕЛЬНОСТЬ", _scale)
	var sh_row := HBoxContainer.new()
	sh_row.add_constant_override("separation", _s(8))
	_set_box.add_child(sh_row)
	var sh_lbl := Label.new()
	sh_lbl.text = "ТЕНИ"
	sh_lbl.rect_min_size = Vector2(_s(160), 0)
	sh_row.add_child(sh_lbl)
	var sh_opt := _option(Settings.SHADOW_LABELS, Settings.shadow_mode(), "_on_shadows")
	sh_row.add_child(sh_opt)

	var r_row := HBoxContainer.new()
	r_row.add_constant_override("separation", _s(8))
	_set_box.add_child(r_row)
	var r_lbl := Label.new()
	r_lbl.text = "МАСШТАБ РЕНДЕРА"
	r_lbl.rect_min_size = Vector2(_s(160), 0)
	r_row.add_child(r_lbl)
	var items: Array = []
	for v in Settings.RENDER_SCALES:
		items.append("%d%%" % int(float(v) * 100.0))
	r_row.add_child(_option(items, int(Settings.data.get("render_base", 0)), "_on_render"))

	_set_box.add_child(_toggle_row("LOD (УПРОЩЕНИЕ ВДАЛИ)",
			bool(Settings.data.get("lod_enabled", false)), "_on_lod"))

	var lod_row := HBoxContainer.new()
	lod_row.add_constant_override("separation", _s(8))
	_set_box.add_child(lod_row)
	var lod_lbl := Label.new()
	lod_lbl.text = "ДИСТАНЦИЯ LOD"
	lod_lbl.rect_min_size = Vector2(_s(160), 0)
	lod_row.add_child(lod_lbl)
	var lod_s := Ui.slider(8.0, 160.0, 1.0, Settings.lod_distance(), _scale)
	lod_s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lod_s.connect("value_changed", self, "_on_lod_distance")
	lod_row.add_child(lod_s)
	_lod_value = Label.new()
	_lod_value.rect_min_size = Vector2(_s(52), 0)
	_lod_value.align = Label.ALIGN_RIGHT
	lod_row.add_child(_lod_value)
	_on_lod_distance(Settings.lod_distance())

	# ---- time of day (also available here, not only in Q)
	Ui.section(_set_box, "ВРЕМЯ СУТОК", _scale)
	var time_row := HBoxContainer.new()
	time_row.add_constant_override("separation", _s(8))
	_set_box.add_child(time_row)
	var time_s := Ui.slider(0.0, 24.0, 0.1, Settings.time_of_day(), _scale)
	time_s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	time_s.connect("value_changed", self, "_on_time_changed")
	time_row.add_child(time_s)
	_time_value = Label.new()
	_time_value.rect_min_size = Vector2(_s(52), 0)
	_time_value.align = Label.ALIGN_RIGHT
	time_row.add_child(_time_value)
	_on_time_label(Settings.time_of_day())

	var presets := GridContainer.new()
	presets.columns = 6
	presets.add_constant_override("hseparation", _s(6))
	_set_box.add_child(presets)
	for key in Settings.TIME_PRESETS.keys():
		var tb := Button.new()
		tb.text = String(key)
		tb.connect("pressed", self, "_on_time_preset", [float(Settings.TIME_PRESETS[key])])
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.rect_min_size = Vector2(0, _s(28))
		presets.add_child(tb)

	# ---- player
	Ui.section(_set_box, "ИГРОК", _scale)
	_nick_field = Ui.line(_set_box, "НИК", Settings.player_nick(), _scale)
	_nick_field.max_length = 20
	_nick_field.connect("text_changed", self, "_on_nick_changed")

	var fov_row := HBoxContainer.new()
	fov_row.add_constant_override("separation", _s(8))
	_set_box.add_child(fov_row)
	var fov_lbl := Label.new()
	fov_lbl.text = "FOV"
	fov_lbl.rect_min_size = Vector2(_s(160), 0)
	fov_row.add_child(fov_lbl)
	var fov_s := Ui.slider(70.0, 135.0, 0.5, float(Settings.data.get("fov", 100.0)), _scale)
	fov_s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fov_s.connect("value_changed", self, "_on_fov")
	fov_row.add_child(fov_s)

	var sens_row := HBoxContainer.new()
	sens_row.add_constant_override("separation", _s(8))
	_set_box.add_child(sens_row)
	var sens_lbl := Label.new()
	sens_lbl.text = "ЧУВСТВИТЕЛЬНОСТЬ"
	sens_lbl.rect_min_size = Vector2(_s(160), 0)
	sens_row.add_child(sens_lbl)
	var sens_s := Ui.slider(1.0, 20.0, 0.1,
			float(Settings.data.get("sensitivity", 0.0055)) * 1000.0, _scale)
	sens_s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sens_s.connect("value_changed", self, "_on_sens")
	sens_row.add_child(sens_s)

	Ui.section(_set_box, "УПРАВЛЕНИЕ", _scale)
	var binds_btn := Ui.button(_set_box, "ПЕРЕНАЗНАЧИТЬ КЛАВИШИ (КОНСОЛЬ: bind m noclip)",
			self, "_open_console_hint")
	binds_btn.rect_min_size = Vector2(0, _s(30))


func _toggle_row(text: String, on: bool, cb: String) -> Control:
	var h := HBoxContainer.new()
	h.add_constant_override("separation", _s(8))
	var l := Label.new()
	l.text = text
	l.rect_min_size = Vector2(_s(230), 0)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	var b := Ui.toggle(on, _scale)
	b.connect("toggled", self, cb)
	h.add_child(b)
	return h


func _option(items: Array, selected: int, cb: String) -> OptionButton:
	var o := OptionButton.new()
	for it in items:
		o.add_item(String(it))
	o.selected = int(clamp(selected, 0, max(0, items.size() - 1)))
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	o.connect("item_selected", self, cb)
	return o


# ---------------------------------------------------------------- settings actions

func _open_settings() -> void:
	_settings_open = true
	_fit_settings_window()
	_settings_layer.visible = true
	_sync_settings_values()


func _close_settings() -> void:
	_settings_open = false
	_settings_layer.visible = false


func _sync_settings_values() -> void:
	if _nick_field != null:
		_nick_field.text = Settings.player_nick()
	if _time_value != null:
		_on_time_label(Settings.time_of_day())
	if _lod_value != null:
		_on_lod_distance(Settings.lod_distance())


func _on_preset(id: int) -> void:
	Settings.apply_preset(id)


func _on_fog(on: bool) -> void:
	Settings.data["fog"] = on
	Settings.apply_fog()
	Settings.save_cfg()


func _on_ssao(on: bool) -> void:
	Settings.data["ssao"] = on
	Settings.apply_quality()
	Settings.save_cfg()


func _on_glow(on: bool) -> void:
	Settings.data["glow"] = on
	Settings.apply_quality()
	Settings.save_cfg()


func _on_reflections(on: bool) -> void:
	Settings.data["reflections"] = on
	Settings.apply_quality()
	Settings.save_cfg()


func _on_vsync(on: bool) -> void:
	Settings.data["vsync"] = on
	Settings.apply_video()
	Settings.save_cfg()


func _on_shadows(i: int) -> void:
	Settings.data["shadow_mode"] = i
	Settings.apply_quality()
	Settings.save_cfg()


func _on_render(i: int) -> void:
	Settings.data["render_base"] = i
	Settings.data["pixelate"] = i > 0
	Settings.apply_render_settings()
	Settings.save_cfg()


func _on_lod(on: bool) -> void:
	Settings.set_lod(on)


func _on_lod_distance(v: float) -> void:
	if _lod_value != null:
		_lod_value.text = "%d м" % int(v)
	Settings.data["lod_distance"] = v
	Settings.set_lod(bool(Settings.data.get("lod_enabled", false)), v)


func _on_time_changed(v: float) -> void:
	Settings.data["time_of_day"] = v
	Settings.set_time_of_day(v)
	_on_time_label(v)


func _on_time_label(v: float) -> void:
	if _time_value == null:
		return
	var h := int(v)
	var m := int((v - float(h)) * 60.0)
	_time_value.text = "%02d:%02d" % [h, m]


func _on_time_preset(hours: float) -> void:
	Settings.tween_time_of_day(hours, 1.2)


func _on_nick_changed(text: String) -> void:
	var n := text.strip_edges()
	if n == "":
		return
	Settings.data["nick"] = n
	Settings.save_cfg()
	var p = _player()
	if p != null:
		p.set_nickname(n)


func _on_fov(v: float) -> void:
	Settings.data["fov"] = v
	Settings.save_cfg()
	var p = _player()
	if p != null:
		p.set_base_fov(v)


func _on_sens(v: float) -> void:
	Settings.data["sensitivity"] = v / 1000.0
	Settings.save_cfg()
	var p = _player()
	if p != null:
		p.mouse_sensitivity = float(Settings.data["sensitivity"])


func _open_console_hint() -> void:
	close()
	DevConsole.open()


func _player():
	var sc = get_tree().current_scene
	if sc != null and is_instance_valid(sc) and sc.has_method("player"):
		return sc.player()
	return null


func _update_status() -> void:
	if _status == null:
		return
	var preset_id := int(Settings.data.get("preset", 1))
	preset_id = int(clamp(preset_id, 0, Settings.PRESET_LABELS.size() - 1))
	_status.text = "%s · %s · %s" % [
		Settings.map_name(), String(Settings.PRESET_LABELS[preset_id]),
		"сеть" if Net.is_online() else "локально"]


func _to_menu() -> void:
	Settings.ui_open = false
	get_tree().paused = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	get_tree().change_scene("res://scenes/Menu.tscn")


func _quit() -> void:
	Settings.save_cfg()
	get_tree().quit()
