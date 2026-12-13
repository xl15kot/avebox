extends Control
# Главное меню Avebox в минималистичном стиле menu.html:
# слева вертикальное текстовое меню, поверх 3D-фона — окна выбора карты,
# мультиплеера и настроек. Все окна имеют белую рамку, тёмную подложку и
# заголовок; окно настроек можно перетаскивать за заголовок.
#
# Функциональность прежняя: одиночная игра, хост/подключение, LAN-поиск,
# настройки графики/видео/игрока.

const Ui := preload("res://scripts/ui/MenuUiKit.gd")
const ToggleSwitch := preload("res://scripts/ui/ToggleSwitch.gd")

const GAME_TITLE := "AVEBOX"
const MENU_BG_SCENE := "res://scenes/MeinMenu.tscn"

const MAP_DESCS := {
	"arena": "Открытая арена для быстрых перестрелок и проверки оружия.",
	"de_dust": "Пыльный городской квартал с узкими проходами и крышами.",
	"sandbox": "Песочница: физика, ящики, техника и свободные эксперименты.",
	"logovo": "Тёмное лесное логово. Густой туман и атмосфера Silent Hill.",
	"logovo_winter": "Зимняя версия логова: снег, холод и плотный туман.",
}

const MAP_COLORS := {
	"arena": Color(0.36, 0.20, 0.13),
	"de_dust": Color(0.42, 0.32, 0.18),
	"sandbox": Color(0.14, 0.25, 0.30),
	"logovo": Color(0.10, 0.20, 0.13),
	"logovo_winter": Color(0.16, 0.25, 0.34),
}

var _scale : float = 1.0
var _font_data : DynamicFontData = null
var _body_font : DynamicFont = null
var _small_font : DynamicFont = null
var _menu_font : DynamicFont = null
var _logo_font : DynamicFont = null
var _win_title_font : DynamicFont = null
var _preview_title_font : DynamicFont = null

var _screen_name : String = "main"
var _settings_open : bool = false
var _main_col : VBoxContainer

# 3D-фон
var _map_textures : Array = []
var _bg_env : Environment = null
var _bg_light : DirectionalLight = null
var _bg_scene : Node = null
var _bg_viewport : Viewport = null

# одиночная игра
var _single_overlay : ColorRect
var _single_window : PanelContainer
var _single_grid : GridContainer
var _single_cards : Array = []
var _single_preview_tex : TextureRect
var _single_preview_title : Label
var _single_preview_desc : Label

# мультиплеер
var _multi_overlay : ColorRect
var _multi_window : PanelContainer
var _multi_grid : GridContainer
var _multi_cards : Array = []
var _multi_preview_tex : TextureRect
var _multi_preview_title : Label
var _multi_preview_desc : Label
var _name_field : LineEdit
var _ip_field : LineEdit
var _host_port : LineEdit
var _join_port : LineEdit
var _lan_list : VBoxContainer
var _status : Label

# настройки
var _settings_overlay : ColorRect
var _settings_window : PanelContainer
var _settings_scroll : ScrollContainer
var _set_box : VBoxContainer
var _quick_lbl : Label

var _shadow_opt : OptionButton
var _shadow_q_opt : OptionButton
var _fog_btn : Control
var _fogdist_sld : HSlider
var _fogdist_lbl : Label
var _ssao_btn : Control
var _glow_btn : Control
var _reflection_btn : Control
var _depth_sld : HSlider
var _dither_btn : Control
var _dither_sld : HSlider
var _vig_btn : Control
var _pixel_btn : Control
var _render_opt : OptionButton
var _retro_btn : Control
var _nick_field : LineEdit

var _display_opt : OptionButton
var _res_opt : OptionButton
var _vsync_btn : Control
var _res_list : Array = []

var _updating : bool = false
var _drag_win : Control = null
var _drag_offset : Vector2 = Vector2.ZERO


func _ready() -> void:
	set_anchors_and_margins_preset(Control.PRESET_WIDE)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	get_tree().paused = false
	Settings.ui_open = true
	Settings.game_node = null

	_font_data = Ui.load_font_data()
	_scale = Ui.compute_scale(get_viewport().size.y)
	_make_fonts()
	Settings.reload_external_maps()
	_build_background()
	_build()
	_show_screen("main")

	get_viewport().connect("size_changed", self, "_on_viewport_resized")
	Net.connect("connected_ok", self, "_on_connected")
	Net.connect("connect_failed", self, "_on_connect_failed")
	Net.connect("disconnected", self, "_on_disconnected")
	Net.connect("servers_updated", self, "_on_servers")
	Settings.connect("changed", self, "_on_settings_changed")
	Log.info("MENU", "main menu ready (map: %s)" % Settings.map_id())


func _input(event : InputEvent) -> void:
	# Перетаскивание окна настроек. Держим его на уровне всего меню, чтобы
	# окно не «застревало», когда курсор уходит за заголовок.
	if _drag_win != null and is_instance_valid(_drag_win):
		if event is InputEventMouseMotion:
			var vp : Vector2 = get_viewport().size
			var p : Vector2 = get_global_mouse_position() - _drag_offset
			p.x = clamp(p.x, 0.0, max(0.0, vp.x - _drag_win.rect_size.x))
			p.y = clamp(p.y, 0.0, max(0.0, vp.y - _drag_win.rect_size.y))
			_drag_win.rect_position = p
			return
		if event is InputEventMouseButton and event.button_index == BUTTON_LEFT and not event.pressed:
			_drag_win = null
			return

	if event.is_action_pressed("ui_cancel"):
		if _settings_open:
			_close_settings()
		elif _screen_name != "main":
			_show_screen("main")
		get_viewport().set_input_as_handled()


# ---------- 3D-фон ----------

func _build_background() -> void:
	if get_node_or_null("MenuBackground") != null:
		return
	var packed : PackedScene = load(MENU_BG_SCENE) as PackedScene
	if packed == null:
		Log.warn("MENU", "3D background scene not found: " + MENU_BG_SCENE)
		return

	var container := ViewportContainer.new()
	container.name = "MenuBackground"
	container.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.stretch = true
	add_child(container)
	move_child(container, 0)

	var vp := Viewport.new()
	vp.name = "Viewport"
	vp.own_world = true
	vp.handle_input_locally = false
	var base_size : Vector2 = get_viewport().size
	if base_size.x < 16.0 or base_size.y < 16.0:
		base_size = Vector2(1280, 720)
	vp.size = base_size
	vp.render_target_update_mode = Viewport.UPDATE_ALWAYS
	vp.shadow_atlas_size = 2048
	vp.msaa = Settings.msaa_level()
	container.add_child(vp)
	_bg_viewport = vp

	var scene : Node = packed.instance()
	scene.name = "MeinMenu"

	var old_logovo : Node = scene.get_node_or_null("Logovo")
	if old_logovo != null:
		old_logovo.set_script(null)
	var old_game : Node = scene.get_node_or_null("Game")
	if old_game != null:
		var light : Node = old_game.get_node_or_null("DirectionalLight")
		if light != null:
			old_game.remove_child(light)
			scene.add_child(light)
		for n in ["GameView", "Hud", "Pause", "Game"]:
			var c : Node = scene.get_node_or_null(n)
			if c != null:
				scene.remove_child(c)
				c.queue_free()
	if scene.get_node_or_null("WorldEnvironment") == null:
		var we := WorldEnvironment.new()
		we.environment = load("res://default_env.tres") as Environment
		scene.add_child(we)
	_bg_scene = scene
	_bg_light = scene.get_node_or_null("DirectionalLight") as DirectionalLight
	_apply_background_quality(scene)
	var cam : Node = scene.get_node_or_null("Camera")
	if cam is Camera:
		(cam as Camera).current = true

	vp.add_child(scene)


# The menu background is a real 3D scene, so it follows the same quality and
# graphics settings as the game instead of using a fixed look.
func _apply_background_quality(scene: Node) -> void:
	if scene == null:
		return
	var we := scene.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we != null and we.environment != null:
		var env := we.environment
		if env != _bg_env:
			env = env.duplicate(true) as Environment
			we.environment = env
			_bg_env = env
		Settings.apply_environment(env)
	if _bg_light != null and is_instance_valid(_bg_light):
		Settings.apply_light(_bg_light)
	if _bg_viewport != null:
		_bg_viewport.msaa = Settings.msaa_level()
	Settings.ensure_reflection_probe(scene, Vector3(0, 8, 0), Vector3(80, 42, 80))


# ---------- масштаб / шрифты ----------

func _s(x : float) -> int:
	return Ui.px(_scale, x)


func _make_fonts() -> void:
	_body_font = Ui.make_font(_font_data, _s(14), _s(1))
	_small_font = Ui.make_font(_font_data, _s(12), _s(1))
	_menu_font = Ui.make_font(_font_data, _s(22), _s(2))
	_logo_font = Ui.make_font(_font_data, _s(42), _s(3))
	_win_title_font = Ui.make_font(_font_data, _s(16), _s(3))
	_preview_title_font = Ui.make_font(_font_data, _s(22), _s(2))


func _on_viewport_resized() -> void:
	call_deferred("_rescale_ui")


func _rescale_ui() -> void:
	var s : float = Ui.compute_scale(get_viewport().size.y)
	if abs(s - _scale) > 0.01:
		_scale = s
		_make_fonts()
		_rebuild()


func _rebuild() -> void:
	for c in get_children():
		if c.name == "MenuBackground":
			continue
		remove_child(c)
		c.queue_free()
	_make_fonts()
	_build()
	_show_screen(_screen_name)
	if _settings_open:
		_open_settings(false)


# ---------- экраны / окна ----------

func _show_screen(n : String) -> void:
	_screen_name = n
	if _main_col != null:
		_main_col.visible = (n == "main")
	if _single_overlay != null:
		_single_overlay.visible = (n == "single")
	if _multi_overlay != null:
		_multi_overlay.visible = (n == "mp")
	if _settings_overlay != null and _settings_open:
		_settings_overlay.visible = true
	if n == "single":
		_sync_previews()
	if n == "mp":
		Net.start_discovery()
		_build_lan(Net.discovered_servers())
	else:
		Net.stop_discovery()


func _show_main() -> void:
	_show_screen("main")


func _show_single() -> void:
	_close_settings()
	_show_screen("single")


func _show_mp() -> void:
	_close_settings()
	_show_screen("mp")


func _open_settings(recenter : bool = true) -> void:
	_settings_open = true
	if _settings_overlay != null:
		_settings_overlay.visible = true
	if recenter:
		_center_settings_window()
	_sync_settings()
	if _settings_window != null:
		_settings_window.raise()
	call_deferred("_center_settings_window")


func _close_settings() -> void:
	_settings_open = false
	if _settings_overlay != null:
		_settings_overlay.visible = false


func _close_single() -> void:
	_show_screen("main")


func _close_multi() -> void:
	_show_screen("main")


# ---------- построение ----------

func _build() -> void:
	theme = Ui.build_theme(_body_font, _scale, _s(12), _s(6), true, true)
	_map_textures.clear()

	var bg := ColorRect.new()
	bg.color = Ui.COL_BG
	bg.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg_mat := ShaderMaterial.new()
	bg_mat.shader = load("res://shaders/ui_bg.shader")
	# Приоткрываем 3D-фон, но оставляем тёмную подложку под текстом меню.
	bg_mat.set_shader_param("opacity", 0.55)
	bg.material = bg_mat
	add_child(bg)

	_build_main()
	_build_single()
	_build_multi()
	_build_settings()

	_layout_windows()
	_sync_settings()


func _build_main() -> void:
	_main_col = VBoxContainer.new()
	_main_col.anchor_left = 0.0
	_main_col.anchor_right = 0.0
	_main_col.anchor_top = 0.5
	_main_col.anchor_bottom = 0.5
	_main_col.margin_left = _s(40)
	_main_col.margin_right = _s(40) + _s(470)
	_main_col.margin_top = 0.0
	_main_col.margin_bottom = 0.0
	_main_col.grow_vertical = Control.GROW_DIRECTION_BOTH
	_main_col.add_constant_override("separation", _s(20))
	add_child(_main_col)

	var logo := Label.new()
	logo.text = GAME_TITLE
	logo.add_font_override("font", _logo_font)
	logo.add_color_override("font_color", Ui.COL_TEXT_HI)
	_main_col.add_child(logo)

	var nav := VBoxContainer.new()
	nav.add_constant_override("separation", _s(4))
	_main_col.add_child(nav)
	_nav_button(nav, "ОДИНОЧНАЯ ИГРА", "_show_single")
	_nav_button(nav, "МУЛЬТИПЛЕЕР", "_show_mp")
	_nav_button(nav, "НАСТРОЙКИ", "_open_settings")
	_nav_button(nav, "ВЫХОД", "_on_quit")

	var version := Label.new()
	version.text = "v1.0.7 alpha"
	version.add_font_override("font", _small_font)
	version.add_color_override("font_color", Ui.COL_TEXT_DIM)
	_main_col.add_child(version)


func _new_overlay(overlay_name : String, alpha : float) -> ColorRect:
	var c := ColorRect.new()
	c.name = overlay_name
	c.color = Color(0.04, 0.04, 0.04, alpha)
	c.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	c.mouse_filter = Control.MOUSE_FILTER_STOP
	c.visible = false
	add_child(c)
	return c


# ---------- одиночная игра ----------

func _build_single() -> void:
	_single_overlay = _new_overlay("SingleOverlay", 0.92)

	var center := CenterContainer.new()
	center.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	_single_overlay.add_child(center)

	_single_window = PanelContainer.new()
	_single_window.add_stylebox_override("panel", _window_style())
	center.add_child(_single_window)

	var root := VBoxContainer.new()
	root.add_constant_override("separation", 0)
	_single_window.add_child(root)

	_titlebar(root, "ОДИНОЧНАЯ ИГРА", "_close_single")

	var body_wrap := _margins(_s(20), _s(18), _s(20), _s(18))
	body_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body_wrap)

	var body := HBoxContainer.new()
	body.add_constant_override("separation", _s(20))
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_wrap.add_child(body)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)

	_single_grid = GridContainer.new()
	_single_grid.columns = 2
	_single_grid.add_constant_override("hseparation", _s(12))
	_single_grid.add_constant_override("vseparation", _s(12))
	_single_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_single_grid)

	_populate_map_grid(_single_grid, "single", _single_cards)

	var preview := VBoxContainer.new()
	preview.rect_min_size = Vector2(_s(420), 0)
	preview.add_constant_override("separation", _s(10))
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(preview)

	_single_preview_tex = _preview_texture()
	preview.add_child(_single_preview_tex)

	_single_preview_title = Label.new()
	_single_preview_title.add_font_override("font", _preview_title_font)
	_single_preview_title.add_color_override("font_color", Ui.COL_TEXT_HI)
	preview.add_child(_single_preview_title)

	_single_preview_desc = Label.new()
	_single_preview_desc.add_font_override("font", _small_font)
	_single_preview_desc.add_color_override("font_color", Ui.COL_TEXT_DIM)
	_single_preview_desc.autowrap = true
	_single_preview_desc.rect_min_size = Vector2(0, _s(56))
	preview.add_child(_single_preview_desc)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview.add_child(spacer)

	var buttons := HBoxContainer.new()
	buttons.add_constant_override("separation", _s(12))
	preview.add_child(buttons)
	_make_button(buttons, "НАЧАТЬ", self, "_on_single", true)
	_make_button(buttons, "НАЗАД", self, "_close_single", false)


# ---------- мультиплеер ----------

func _build_multi() -> void:
	_multi_overlay = _new_overlay("MultiOverlay", 0.92)

	var center := CenterContainer.new()
	center.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	_multi_overlay.add_child(center)

	_multi_window = PanelContainer.new()
	_multi_window.add_stylebox_override("panel", _window_style())
	center.add_child(_multi_window)

	var root := VBoxContainer.new()
	root.add_constant_override("separation", 0)
	_multi_window.add_child(root)

	_titlebar(root, "МУЛЬТИПЛЕЕР", "_close_multi")

	var body_wrap := _margins(_s(20), _s(18), _s(20), _s(18))
	body_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body_wrap)

	var body := HBoxContainer.new()
	body.add_constant_override("separation", _s(20))
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_wrap.add_child(body)

	var left := VBoxContainer.new()
	left.add_constant_override("separation", _s(14))
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(left)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(scroll)

	_multi_grid = GridContainer.new()
	_multi_grid.columns = 2
	_multi_grid.add_constant_override("hseparation", _s(12))
	_multi_grid.add_constant_override("vseparation", _s(12))
	_multi_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_multi_grid)
	_populate_map_grid(_multi_grid, "mp", _multi_cards)

	var actions := HBoxContainer.new()
	actions.add_constant_override("separation", _s(12))
	left.add_child(actions)
	_make_button(actions, "СОЗДАТЬ СЕРВЕР", self, "_on_host", true)
	_make_button(actions, "ПОДКЛЮЧИТЬСЯ", self, "_on_join", false)

	var preview := VBoxContainer.new()
	preview.rect_min_size = Vector2(_s(420), 0)
	preview.add_constant_override("separation", _s(8))
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(preview)

	_multi_preview_tex = _preview_texture()
	_multi_preview_tex.rect_min_size = Vector2(0, _s(236))
	preview.add_child(_multi_preview_tex)

	_multi_preview_title = Label.new()
	_multi_preview_title.add_font_override("font", _preview_title_font)
	_multi_preview_title.add_color_override("font_color", Ui.COL_TEXT_HI)
	preview.add_child(_multi_preview_title)

	_multi_preview_desc = Label.new()
	_multi_preview_desc.add_font_override("font", _small_font)
	_multi_preview_desc.add_color_override("font_color", Ui.COL_TEXT_DIM)
	_multi_preview_desc.autowrap = true
	_multi_preview_desc.rect_min_size = Vector2(0, _s(34))
	preview.add_child(_multi_preview_desc)

	preview.add_child(_small_label("ИМЯ СЕРВЕРА / ПОРТ"))
	var host_row := HBoxContainer.new()
	host_row.add_constant_override("separation", _s(8))
	preview.add_child(host_row)
	_name_field = _line_edit("Avebas Server")
	_name_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_row.add_child(_name_field)
	_host_port = _line_edit(str(Net.default_port()))
	_host_port.rect_min_size = Vector2(_s(76), 0)
	host_row.add_child(_host_port)

	preview.add_child(_small_label("ПОДКЛЮЧЕНИЕ ПО IP / ПОРТ"))
	var join_row := HBoxContainer.new()
	join_row.add_constant_override("separation", _s(8))
	preview.add_child(join_row)
	_ip_field = _line_edit("127.0.0.1")
	_ip_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_row.add_child(_ip_field)
	_join_port = _line_edit(str(Net.default_port()))
	_join_port.rect_min_size = Vector2(_s(76), 0)
	join_row.add_child(_join_port)

	var lan_head := HBoxContainer.new()
	preview.add_child(lan_head)
	var lan_lbl := _small_label("СЕРВЕРЫ В LAN")
	lan_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_head.add_child(lan_lbl)
	var refresh := _make_button(lan_head, "ОБНОВИТЬ", self, "_on_refresh", false)
	refresh.rect_min_size = Vector2(_s(112), _s(28))

	var lan_scroll := ScrollContainer.new()
	lan_scroll.rect_min_size = Vector2(0, _s(62))
	lan_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview.add_child(lan_scroll)
	_lan_list = VBoxContainer.new()
	_lan_list.add_constant_override("separation", _s(4))
	_lan_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_scroll.add_child(_lan_list)

	_status = Label.new()
	_status.add_font_override("font", _small_font)
	_status.add_color_override("font_color", Ui.COL_TEXT_DIM)
	_status.autowrap = true
	preview.add_child(_status)


# ---------- карты ----------

func _populate_map_grid(grid : GridContainer, mode : String, cards : Array) -> void:
	cards.clear()
	for i in range(Settings.MAPS.size()):
		var card := _make_map_card(i, mode)
		grid.add_child(card["panel"])
		cards.append(card)
	_refresh_map_cards()


func _make_map_card(idx : int, mode : String) -> Dictionary:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	panel.add_stylebox_override("panel", _card_style(false))

	var box := VBoxContainer.new()
	box.add_constant_override("separation", 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)

	var image := Control.new()
	image.rect_min_size = Vector2(0, _s(170))
	image.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(image)

	var tex := TextureRect.new()
	tex.texture = _map_texture(idx)
	tex.expand = true
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tex.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image.add_child(tex)

	var mark := Label.new()
	mark.text = "// СВОЯ" if bool(Settings.MAPS[idx].get("custom", false)) else "// %02d" % (idx + 1)
	mark.add_font_override("font", _small_font)
	mark.add_color_override("font_color", Color(1, 1, 1, 0.85))
	mark.margin_left = _s(8)
	mark.margin_top = _s(5)
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image.add_child(mark)

	var title_margin := _margins(_s(2), _s(7), _s(2), _s(7))
	title_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(title_margin)
	var title := Label.new()
	title.text = String(Settings.MAPS[idx]["name"])
	title.add_font_override("font", _small_font)
	title.add_color_override("font_color", Ui.COL_TEXT_HI)
	title.clip_text = true
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_margin.add_child(title)

	panel.connect("gui_input", self, "_on_card_input", [idx, mode])
	panel.connect("mouse_entered", self, "_on_card_hover", [panel, idx, true])
	panel.connect("mouse_exited", self, "_on_card_hover", [panel, idx, false])
	return {"panel": panel, "index": idx, "mode": mode}


func _on_card_input(event : InputEvent, idx : int, _mode : String) -> void:
	if event is InputEventMouseButton and event.button_index == BUTTON_LEFT and event.pressed:
		_select_map(idx)


func _on_card_hover(panel : PanelContainer, idx : int, entered : bool) -> void:
	if not is_instance_valid(panel):
		return
	if entered:
		panel.modulate = Color(1, 1, 1, 1)
	elif idx != Settings.map_index():
		panel.modulate = Color(1, 1, 1, 0.7)


func _select_map(idx : int) -> void:
	var i : int = int(clamp(idx, 0, Settings.MAPS.size() - 1))
	Settings.set_map(String(Settings.MAPS[i]["id"]))
	Settings.save_cfg()
	_refresh_map_cards()
	_sync_previews()


func _refresh_map_cards() -> void:
	var sel : int = Settings.map_index()
	_refresh_card_array(_single_cards, sel)
	_refresh_card_array(_multi_cards, sel)


func _refresh_card_array(cards : Array, sel : int) -> void:
	for c in cards:
		if not is_instance_valid(c["panel"]):
			continue
		var on : bool = int(c["index"]) == sel
		c["panel"].add_stylebox_override("panel", _card_style(on))
		c["panel"].modulate = Color(1, 1, 1, 1) if on else Color(1, 1, 1, 0.7)


func _sync_previews() -> void:
	var idx : int = Settings.map_index()
	var tex : Texture = _map_texture(idx)
	var title : String = String(Settings.MAPS[idx]["name"])
	var desc_id := String(Settings.MAPS[idx]["id"])
	var desc : String = String(MAP_DESCS.get(desc_id, ""))
	if desc == "":
		desc = String(Settings.MAPS[idx].get("desc", ""))
	if _single_preview_tex != null:
		_single_preview_tex.texture = tex
	if _single_preview_title != null:
		_single_preview_title.text = title
	if _single_preview_desc != null:
		_single_preview_desc.text = desc
	if _multi_preview_tex != null:
		_multi_preview_tex.texture = tex
	if _multi_preview_title != null:
		_multi_preview_title.text = title
	if _multi_preview_desc != null:
		_multi_preview_desc.text = desc
	_refresh_map_cards()


func _preview_texture() -> TextureRect:
	var t := TextureRect.new()
	t.rect_min_size = Vector2(0, _s(236))
	t.expand = true
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	return t


func _map_texture(idx : int) -> Texture:
	while _map_textures.size() <= idx:
		_map_textures.append(null)
	if _map_textures[idx] != null:
		return _map_textures[idx]
	var tex := _make_map_texture(idx, 192, 108)
	_map_textures[idx] = tex
	return tex


# Процедурный постер карты: без внешних скриншотов, но с узнаваемым цветом,
# силуэтами и лёгкой зернистостью в стиле ретро-меню.
func _make_map_texture(idx : int, w : int, h : int) -> ImageTexture:
	var id : String = String(Settings.MAPS[idx]["id"])
	var base : Color = MAP_COLORS.get(id, Color(0.22, 0.22, 0.22))
	var img := Image.new()
	img.create(w, h, false, Image.FORMAT_RGBA8)
	img.lock()
	for y in range(h):
		var t : float = float(y) / float(max(1, h - 1))
		var row : Color = base.linear_interpolate(base.darkened(0.55), t)
		for x in range(w):
			var dx : float = (float(x) / float(w) - 0.5) * 2.0
			var dy : float = (float(y) / float(h) - 0.5) * 2.0
			var vig : float = clamp(1.0 - (dx * dx + dy * dy) * 0.28, 0.60, 1.0)
			img.set_pixel(x, y, Color(row.r * vig, row.g * vig, row.b * vig, 1.0))
	for y in range(0, h, 3):
		var line : Color = base.darkened(0.62)
		img.fill_rect(Rect2(0, y, w, 1), line)

	var rng := RandomNumberGenerator.new()
	rng.seed = int(abs(hash(id))) + idx * 17
	var horizon : int = int(h * 0.62)
	var count : int = 10
	for i in range(count):
		var bw : int = rng.randi_range(int(w * 0.045), int(w * 0.13))
		var bh : int = rng.randi_range(int(h * 0.10), int(h * 0.42))
		var bx : int = rng.randi_range(-int(w * 0.03), w - int(bw * 0.4))
		var by : int = horizon - bh
		var shade : Color = base.darkened(rng.randf_range(0.38, 0.68))
		img.fill_rect(Rect2(bx, by, bw, bh), shade)
		# редкие светящиеся окна
		var win : int = rng.randi_range(1, 4)
		for j in range(win):
			var wx : int = bx + rng.randi_range(2, max(3, bw - 5))
			var wy : int = by + rng.randi_range(3, max(4, bh - 5))
			img.fill_rect(Rect2(wx, wy, 2, 2), Color(0.9, 0.85, 0.6, 1.0))
	img.fill_rect(Rect2(0, horizon, w, max(1, int(h * 0.4))), base.darkened(0.72))
	img.unlock()
	var tex := ImageTexture.new()
	tex.create_from_image(img, Texture.FLAG_FILTER)
	return tex


# ---------- настройки ----------

func _build_settings() -> void:
	_settings_overlay = _new_overlay("SettingsOverlay", 0.0)

	_settings_window = PanelContainer.new()
	_settings_window.add_stylebox_override("panel", _window_style())
	_settings_overlay.add_child(_settings_window)

	var root := VBoxContainer.new()
	root.add_constant_override("separation", 0)
	_settings_window.add_child(root)

	_titlebar(root, "НАСТРОЙКИ", "_close_settings", _settings_window)

	var body_wrap := _margins(_s(18), _s(18), _s(18), _s(18))
	body_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body_wrap)

	_settings_scroll = ScrollContainer.new()
	_settings_scroll.scroll_horizontal_enabled = false
	_settings_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_wrap.add_child(_settings_scroll)

	_set_box = VBoxContainer.new()
	_set_box.add_constant_override("separation", _s(24))
	_set_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_scroll.add_child(_set_box)

	_build_settings_body()

	# нижняя панель кнопок
	var line := ColorRect.new()
	line.color = Ui.COL_BORDER
	line.rect_min_size = Vector2(0, max(1, _s(2)))
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(line)

	var foot := _margins(_s(14), _s(12), _s(14), _s(12))
	root.add_child(foot)
	var foot_row := HBoxContainer.new()
	foot_row.add_constant_override("separation", _s(12))
	foot.add_child(foot_row)
	_make_button(foot_row, "ГОТОВО", self, "_close_settings", true)
	_make_button(foot_row, "НАЗАД", self, "_close_settings", false)


func _build_settings_body() -> void:
	var gfx := _setting_group("ГРАФИКА")

	var quick := GridContainer.new()
	quick.columns = 3
	quick.add_constant_override("hseparation", _s(8))
	quick.add_constant_override("vseparation", _s(8))
	gfx.add_child(quick)
	for item in [
			["УЛЬТРА", Settings.PRESET_ULTRA],
			["ВЫСОКИЙ", Settings.PRESET_HIGH],
			["СРЕДНИЙ", Settings.PRESET_MEDIUM],
			["НИЗКИЙ", Settings.PRESET_LOW],
			["ПИКСЕЛЬ", Settings.PRESET_PIXEL],
			["POTATO", Settings.PRESET_POTATO],
		]:
		var b := _make_button(quick, String(item[0]), self, "_on_quick_preset", false)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.rect_min_size.y = _s(32)
		# переподключаем с аргументом пресета
		b.disconnect("pressed", self, "_on_quick_preset")
		b.connect("pressed", self, "_on_quick_preset", [int(item[1])])

	_quick_lbl = Label.new()
	_quick_lbl.add_font_override("font", _small_font)
	_quick_lbl.add_color_override("font_color", Ui.COL_TEXT_DIM)
	_quick_lbl.autowrap = true
	gfx.add_child(_quick_lbl)

	_shadow_opt = _option_row(gfx, "ТЕНИ", ["ВЫКЛЮЧЕНЫ", "ДИНАМИЧЕСКИЕ", "СТАТИЧЕСКИЕ"], Settings.shadow_mode(), "_on_shadow_mode")
	_shadow_opt.hint_tooltip = "Статические — тени мира/карты без подвижных объектов"
	_shadow_q_opt = _option_row(gfx, "КАЧЕСТВО ТЕНЕЙ", ["НИЗКОЕ", "СРЕДНЕЕ", "ВЫСОКОЕ"], int(Settings.data.get("shadow_quality", 2)), "_on_shadow_quality")

	_fog_btn = _switch_row(gfx, "ТУМАН", bool(Settings.data.get("fog", true)), "_on_fog_toggle")
	var fog := _slider_row(gfx, "ДАЛЬНОСТЬ ТУМАНА", 30.0, 600.0, 10.0, Settings.fog_distance(), "_on_fog_dist", " М")
	_fogdist_sld = fog["slider"]
	_fogdist_lbl = fog["value"]

	_ssao_btn = _switch_row(gfx, "SSAO (ЗАТЕНЕНИЕ)", bool(Settings.data.get("ssao", false)), "_on_ssao")
	_glow_btn = _switch_row(gfx, "СВЕЧЕНИЕ (BLOOM)", bool(Settings.data.get("glow", false)), "_on_glow")
	_reflection_btn = _switch_row(gfx, "ОТРАЖЕНИЯ (ULTRA)", Settings.reflections_enabled(), "_on_reflections")
	_depth_sld = _slider_row(gfx, "ГЛУБИНА ЦВЕТА", 2.0, 64.0, 1.0, float(Settings.data.get("color_depth", 64.0)), "_on_effects", "")["slider"]
	_dither_btn = _switch_row(gfx, "ДИЗЕРИНГ", bool(Settings.data.get("dither_on", false)), "_on_dither")
	_dither_sld = _slider_row(gfx, "СИЛА ДИЗЕРИНГА", 0.0, 2.0, 0.05, float(Settings.data.get("dither_strength", 0.0)), "_on_effects", "")["slider"]
	_vig_btn = _switch_row(gfx, "ВИНЬЕТКА", bool(Settings.data.get("vignette", false)), "_on_vignette")

	_pixel_btn = _switch_row(gfx, "ПИКСЕЛИЗАЦИЯ", bool(Settings.data.get("pixelate", true)), "_on_pixelate")
	_render_opt = OptionButton.new()
	for i in range(Settings.RENDER_SCALES.size()):
		_render_opt.add_item("", i)
	_render_opt.connect("item_selected", self, "_on_render_base")
	_control_row(gfx, "РАЗМЕР РЕНДЕРА", _render_opt)
	_update_render_labels()

	_retro_btn = _switch_row(gfx, "РЕТРО-ФИЛЬТР", bool(Settings.data.get("retro_filter", false)), "_on_retro")

	var player := _setting_group("ИГРОК")
	_nick_field = _line_row(player, "НИК", Settings.player_nick())
	_nick_field.max_length = 20
	_nick_field.connect("text_changed", self, "_on_nick_changed")

	var video := _setting_group("ВИДЕО")
	_display_opt = _option_row(video, "РЕЖИМ ЭКРАНА", ["В ОКНЕ", "ПОЛНЫЙ ЭКРАН", "БЕЗ РАМКИ"], int(Settings.data.get("display_mode", 0)), "_on_display_mode")
	_res_opt = OptionButton.new()
	_res_opt.connect("item_selected", self, "_on_resolution")
	_control_row(video, "РАЗРЕШЕНИЕ", _res_opt)
	_vsync_btn = _switch_row(video, "VSYNC", bool(Settings.data.get("vsync", true)), "_on_vsync")


func _setting_group(title : String) -> VBoxContainer:
	var group := VBoxContainer.new()
	group.add_constant_override("separation", _s(12))
	_set_box.add_child(group)
	var l := Label.new()
	l.text = title
	l.add_font_override("font", _small_font)
	l.add_color_override("font_color", Ui.COL_TEXT_DIM)
	group.add_child(l)
	return group


func _small_label(text : String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_font_override("font", _small_font)
	l.add_color_override("font_color", Ui.COL_TEXT_DIM)
	return l


func _option_row(parent : Node, text : String, items : Array, selected : int, method : String) -> OptionButton:
	var o := OptionButton.new()
	for i in range(items.size()):
		o.add_item(String(items[i]), i)
	o.select(int(clamp(selected, 0, max(0, items.size() - 1))))
	o.connect("item_selected", self, method)
	_control_row(parent, text, o)
	return o


func _control_row(parent : Node, text : String, ctrl : Control) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_constant_override("separation", _s(12))
	parent.add_child(h)
	var l := Label.new()
	l.text = text
	l.add_font_override("font", _body_font)
	l.add_color_override("font_color", Ui.COL_TEXT)
	l.rect_min_size = Vector2(_s(150), 0)
	l.valign = Label.VALIGN_CENTER
	h.add_child(l)
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(ctrl)
	return h


func _switch_row(parent : Node, text : String, initial : bool, method : String) -> Control:
	var h := HBoxContainer.new()
	h.add_constant_override("separation", _s(12))
	parent.add_child(h)
	var l := Label.new()
	l.text = text
	l.add_font_override("font", _body_font)
	l.add_color_override("font_color", Ui.COL_TEXT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.valign = Label.VALIGN_CENTER
	h.add_child(l)
	var sw = ToggleSwitch.new()
	sw.rect_min_size = Vector2(_s(40), _s(18))
	sw.on = initial
	sw.connect("toggled", self, method)
	h.add_child(sw)
	return sw


func _line_row(parent : Node, text : String, value : String) -> LineEdit:
	var e := _line_edit(value)
	_control_row(parent, text, e)
	return e


func _line_edit(value : String) -> LineEdit:
	var e := LineEdit.new()
	e.text = value
	return e


func _slider_row(parent : Node, text : String, mn : float, mx : float, step : float, value : float, method : String, suffix : String) -> Dictionary:
	var box := VBoxContainer.new()
	box.add_constant_override("separation", _s(7))
	parent.add_child(box)
	var top := HBoxContainer.new()
	box.add_child(top)
	var l := Label.new()
	l.text = text
	l.add_font_override("font", _body_font)
	l.add_color_override("font_color", Ui.COL_TEXT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(l)
	var v := Label.new()
	v.add_font_override("font", _small_font)
	v.add_color_override("font_color", Ui.COL_TEXT_DIM)
	top.add_child(v)

	var s := HSlider.new()
	s.min_value = mn
	s.max_value = mx
	s.step = step
	s.value = value
	s.rect_min_size = Vector2(0, _s(18))
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.connect("value_changed", self, method)
	s.connect("value_changed", self, "_on_slider_label", [v, suffix])
	box.add_child(s)
	_on_slider_label(value, v, suffix)
	return {"slider": s, "value": v}


func _on_slider_label(v : float, lbl : Label, suffix : String) -> void:
	if not is_instance_valid(lbl):
		return
	if abs(v - round(v)) < 0.001:
		lbl.text = "%d%s" % [int(round(v)), suffix]
	else:
		lbl.text = "%.2f%s" % [v, suffix]


func _set_switch(sw : Control, on : bool) -> void:
	if sw != null:
		sw.on = on


# ---------- виджеты окна ----------

func _window_style() -> StyleBoxFlat:
	var s := Ui.sb(Ui.COL_PANEL, 0, max(1, _s(2)), Ui.COL_BORDER)
	s.content_margin_left = 0
	s.content_margin_top = 0
	s.content_margin_right = 0
	s.content_margin_bottom = 0
	return s


func _card_style(selected : bool) -> StyleBoxFlat:
	var border : Color = Ui.COL_BORDER if selected else Color(0, 0, 0, 0)
	var s := Ui.sb(Color(0.067, 0.067, 0.067, 1.0), 0, max(1, _s(2)), border)
	s.content_margin_left = 0
	s.content_margin_top = 0
	s.content_margin_right = 0
	s.content_margin_bottom = 0
	return s


func _margins(l : int, t : int, r : int, b : int) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_constant_override("margin_left", l)
	m.add_constant_override("margin_top", t)
	m.add_constant_override("margin_right", r)
	m.add_constant_override("margin_bottom", b)
	return m


func _titlebar(parent : Node, text : String, close_method : String, drag_win : Control = null) -> void:
	var wrap := VBoxContainer.new()
	wrap.add_constant_override("separation", 0)
	parent.add_child(wrap)

	var margin := _margins(_s(14), _s(10), _s(14), _s(10))
	margin.mouse_filter = Control.MOUSE_FILTER_STOP
	if drag_win != null:
		margin.mouse_default_cursor_shape = Control.CURSOR_DRAG
		margin.connect("gui_input", self, "_on_drag_title", [drag_win])
	wrap.add_child(margin)

	var h := HBoxContainer.new()
	h.add_constant_override("separation", _s(8))
	margin.add_child(h)

	var l := Label.new()
	l.text = text
	l.add_font_override("font", _win_title_font)
	l.add_color_override("font_color", Ui.COL_TEXT_HI)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)

	var x := Button.new()
	x.text = "×"
	x.rect_min_size = Vector2(_s(24), _s(24))
	x.add_font_override("font", _body_font)
	x.connect("pressed", self, close_method)
	_style_square_button(x)
	h.add_child(x)

	var line := ColorRect.new()
	line.color = Ui.COL_BORDER
	line.rect_min_size = Vector2(0, max(1, _s(2)))
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(line)


func _nav_button(parent : Node, text : String, method : String) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.align = Button.ALIGN_LEFT
	b.focus_mode = Control.FOCUS_NONE
	b.rect_min_size = Vector2(0, _s(26))
	b.add_font_override("font", _menu_font)
	b.add_color_override("font_color", Color(1, 1, 1, 0.55))
	b.add_color_override("font_color_hover", Ui.COL_TEXT_HI)
	b.add_color_override("font_color_pressed", Ui.COL_TEXT_HI)
	var empty := StyleBoxEmpty.new()
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		b.add_stylebox_override(st, empty)
	b.connect("pressed", self, method)
	parent.add_child(b)
	return b


func _make_button(parent : Node, text : String, target : Object, method : String, primary : bool) -> Button:
	var b := Button.new()
	b.text = text
	b.rect_min_size = Vector2(0, _s(36))
	b.add_font_override("font", _body_font)
	b.connect("pressed", target, method)
	_style_outline_button(b, primary)
	parent.add_child(b)
	return b


func _style_outline_button(b : Button, primary : bool) -> void:
	var border : int = max(1, _s(2))
	var pad_x : int = _s(24)
	var pad_y : int = _s(10)
	var normal : Color = Color(1, 1, 1, 1) if primary else Color(0, 0, 0, 0)
	var hover : Color = Color(0.88, 0.88, 0.88, 1) if primary else Color(1, 1, 1, 0.10)
	var pressed : Color = Color(0.78, 0.78, 0.78, 1) if primary else Color(1, 1, 1, 0.20)
	var font : Color = Color(0.04, 0.04, 0.04, 1) if primary else Color(1, 1, 1, 0.72)
	var font_hi : Color = Color(0.04, 0.04, 0.04, 1) if primary else Color(1, 1, 1, 1)
	b.add_stylebox_override("normal", Ui.sb(normal, 0, border, Ui.COL_BORDER, pad_x, pad_y))
	b.add_stylebox_override("hover", Ui.sb(hover, 0, border, Ui.COL_BORDER, pad_x, pad_y))
	b.add_stylebox_override("pressed", Ui.sb(pressed, 0, border, Ui.COL_BORDER, pad_x, pad_y))
	b.add_stylebox_override("focus", Ui.sb(Color(0, 0, 0, 0), 0, border, Color(1, 1, 1, 0.55), pad_x, pad_y))
	b.add_stylebox_override("disabled", Ui.sb(Color(0, 0, 0, 0.12), 0, border, Color(1, 1, 1, 0.2), pad_x, pad_y))
	b.add_color_override("font_color", font)
	b.add_color_override("font_color_hover", font_hi)
	b.add_color_override("font_color_pressed", font_hi)
	b.add_color_override("font_color_disabled", Ui.COL_TEXT_DIM)


func _style_square_button(b : Button) -> void:
	var border : int = max(1, _s(2))
	var normal := Ui.sb(Color(0, 0, 0, 0), 0, border, Ui.COL_BORDER)
	var hover := Ui.sb(Color(1, 1, 1, 0.12), 0, border, Ui.COL_BORDER)
	var pressed := Ui.sb(Color(1, 1, 1, 0.24), 0, border, Ui.COL_BORDER)
	for st in [["normal", normal], ["hover", hover], ["pressed", pressed], ["focus", normal], ["disabled", normal]]:
		var s : StyleBoxFlat = st[1]
		s.content_margin_left = 0
		s.content_margin_top = 0
		s.content_margin_right = 0
		s.content_margin_bottom = 0
		b.add_stylebox_override(String(st[0]), s)
	b.add_color_override("font_color", Ui.COL_TEXT_HI)
	b.add_color_override("font_color_hover", Ui.COL_TEXT_HI)
	b.add_color_override("font_color_pressed", Ui.COL_TEXT_HI)


func _layout_windows() -> void:
	var vp : Vector2 = get_viewport().size
	var w : float = min(_s(1100), vp.x * 0.95)
	var h : float = vp.y * 0.82
	if _single_window != null:
		_single_window.rect_min_size = Vector2(w, h)
	if _multi_window != null:
		_multi_window.rect_min_size = Vector2(w, h)
	_center_settings_window()


func _center_settings_window() -> void:
	if _settings_window == null:
		return
	var vp : Vector2 = get_viewport().size
	var w : float = min(_s(620), vp.x * 0.92)
	var h : float = vp.y * 0.85
	_settings_window.rect_min_size = Vector2(w, h)
	_settings_window.rect_size = Vector2(w, h)
	_settings_window.rect_position = (vp - Vector2(w, h)) * 0.5


func _on_drag_title(event : InputEvent, win : Control) -> void:
	if event is InputEventMouseButton and event.button_index == BUTTON_LEFT and event.pressed:
		_drag_win = win
		_drag_offset = get_global_mouse_position() - win.rect_global_position
		win.raise()


# ---------- LAN-список ----------

func _on_servers(list : Array) -> void:
	if _lan_list != null:
		_build_lan(list)


func _build_lan(list : Array) -> void:
	if _lan_list == null:
		return
	Ui.clear(_lan_list)
	if list.empty():
		var l := Label.new()
		l.text = "ПОИСК..."
		l.add_font_override("font", _small_font)
		l.add_color_override("font_color", Ui.COL_TEXT_DIM)
		_lan_list.add_child(l)
		return
	for s in list:
		var b := Button.new()
		var mname : String = Settings.MAPS[Settings.map_index_by_id(String(s.get("map", "arena")))]["name"]
		b.text = "%s  (%d/%d)  %s  [%s]" % [s["name"], int(s["players"]), int(s["max"]), s["ip"], mname]
		b.align = Button.ALIGN_LEFT
		b.clip_text = true
		b.rect_min_size = Vector2(0, _s(26))
		b.connect("pressed", self, "_on_lan_pick", [String(s["ip"]), int(s["port"])])
		_lan_list.add_child(b)


func _set_status(txt : String) -> void:
	if _status != null:
		_status.text = txt


# ---------- обработчики меню ----------

func _on_nick_changed(t : String) -> void:
	Settings.data["nick"] = t.strip_edges()


func _on_single() -> void:
	Net.reset()
	Log.info("MENU", "singleplayer: %s" % Settings.map_id())
	_enter_game()


func _on_host() -> void:
	var port : int = _read_int(_host_port, Net.default_port())
	var nm : String = _name_field.text.strip_edges() if _name_field != null else ""
	if nm == "":
		nm = "Avebas Server"
	if not Net.host(port, Settings.map_id(), nm):
		_set_status("Не удалось создать сервер (порт %d занят?)" % port)
		return
	# Net.host() emits connected_ok synchronously; _on_connected() enters the
	# game. Calling _enter_game() here as well loaded the scene twice.


func _on_refresh() -> void:
	Net.start_discovery()


func _on_join() -> void:
	if _ip_field == null:
		return
	var ip : String = _ip_field.text.strip_edges()
	if ip == "":
		_set_status("Введите IP-адрес")
		return
	_join_to(ip, _read_int(_join_port, Net.default_port()))


func _on_lan_pick(ip : String, port : int) -> void:
	if _ip_field != null:
		_ip_field.text = ip
	if _join_port != null:
		_join_port.text = str(port)
	_join_to(ip, port)


func _join_to(ip : String, port : int) -> void:
	_set_status("Подключение к %s:%d ..." % [ip, port])
	if not Net.join(ip, port):
		_set_status("Ошибка запуска клиента")


func _on_connected() -> void:
	if not Net.is_host():
		Settings.set_map(Net.host_map)
	Log.info("MENU", "connected, entering game (map: %s)" % Settings.map_id())
	_enter_game()


func _on_connect_failed() -> void:
	Log.error("MENU", "connection failed")
	_set_status("Не удалось подключиться")


func _on_disconnected() -> void:
	Log.warn("MENU", "connection lost")
	_set_status("Соединение потеряно")


func _enter_game() -> void:
	Net.stop_discovery()
	Settings.data["nick"] = Settings.player_nick()
	Settings.ui_open = false
	Settings.save_cfg()
	Log.info("MENU", "loading scene %s" % Settings.map_scene())
	get_tree().paused = false
	call_deferred("_change_to_game")


func _change_to_game() -> void:
	get_tree().change_scene(Settings.map_scene())


func _on_quit() -> void:
	Settings.save_cfg()
	get_tree().quit()


func _read_int(f : LineEdit, def : int) -> int:
	if f == null:
		return def
	var t : String = f.text.strip_edges()
	if t == "" or not t.is_valid_integer():
		return def
	return int(t)


# ---------- настройки ----------

func _on_settings_changed() -> void:
	_update_quick_status()
	if _bg_scene != null and is_instance_valid(_bg_scene):
		_apply_background_quality(_bg_scene)


func _preset_name(id : int) -> String:
	match id:
		Settings.PRESET_ULTRA:
			return "УЛЬТРА"
		Settings.PRESET_HIGH:
			return "ВЫСОКИЙ"
		Settings.PRESET_MEDIUM:
			return "СРЕДНИЙ"
		Settings.PRESET_LOW:
			return "НИЗКИЙ"
		Settings.PRESET_PIXEL:
			return "ПИКСЕЛЬ"
		Settings.PRESET_POTATO:
			return "POTATO"
		_:
			return "СВОЙ"


func _update_quick_status() -> void:
	if _quick_lbl == null:
		return
	var fog_on : bool = bool(Settings.data.get("fog", true))
	_quick_lbl.text = "ПРЕСЕТ: %s   ·   ТЕНИ: %s   ·   ТУМАН: %s" % [
		_preset_name(int(Settings.data.get("preset", Settings.PRESET_CUSTOM))),
		Settings.shadow_mode_name().to_upper(),
		"ВКЛ" if fog_on else "ВЫКЛ",
	]


func _mark_custom() -> void:
	if _updating:
		return
	Settings.data["preset"] = Settings.PRESET_CUSTOM
	_update_quick_status()


func _on_quick_preset(id : int) -> void:
	Settings.apply_preset(id)
	_sync_settings()


func _on_shadow_mode(id : int) -> void:
	if _updating:
		return
	Settings.data["shadow_mode"] = int(clamp(id, Settings.SHADOW_OFF, Settings.SHADOW_STATIC))
	Settings.data["shadows"] = Settings.shadow_mode() != Settings.SHADOW_OFF
	_mark_custom()
	_update_shadow_controls()
	Settings.apply_quality()
	Settings.save_cfg()


func _on_shadow_quality(id : int) -> void:
	if _updating:
		return
	Settings.data["shadow_quality"] = id
	_mark_custom()
	Settings.apply_quality()
	Settings.save_cfg()


func _update_shadow_controls() -> void:
	if _shadow_q_opt == null or _shadow_opt == null:
		return
	_shadow_q_opt.disabled = _shadow_opt.get_selected_id() != Settings.SHADOW_DYNAMIC


func _on_fog_toggle(pressed : bool) -> void:
	if _updating:
		return
	Settings.data["fog"] = pressed
	_mark_custom()
	Settings.apply_fog()
	Settings.save_cfg()


func _on_fog_dist(v : float) -> void:
	if _fogdist_lbl != null:
		_fogdist_lbl.text = "%d М" % int(v)
	if _updating:
		return
	Settings.data["fog_dist"] = v
	_mark_custom()
	Settings.apply_fog()
	Settings.save_cfg()


func _on_ssao(pressed : bool) -> void:
	if _updating:
		return
	Settings.data["ssao"] = pressed
	_mark_custom()
	Settings.apply_quality()
	Settings.save_cfg()


func _on_glow(pressed : bool) -> void:
	if _updating:
		return
	Settings.data["glow"] = pressed
	_mark_custom()
	Settings.apply_quality()
	Settings.save_cfg()


func _on_reflections(pressed : bool) -> void:
	if _updating:
		return
	Settings.data["reflections"] = pressed
	_mark_custom()
	Settings.apply_quality()
	Settings.save_cfg()


func _on_dither(pressed : bool) -> void:
	if _updating:
		return
	Settings.data["dither_on"] = pressed
	_mark_custom()
	Settings.apply_quality()
	Settings.save_cfg()


func _on_vignette(pressed : bool) -> void:
	if _updating:
		return
	Settings.data["vignette"] = pressed
	_mark_custom()
	Settings.apply_quality()
	Settings.save_cfg()


func _on_retro(pressed : bool) -> void:
	if _updating:
		return
	Settings.data["retro_filter"] = pressed
	_mark_custom()
	Settings.apply_render_settings()
	Settings.save_cfg()


func _on_effects(_v = null) -> void:
	if _updating:
		return
	Settings.data["color_depth"] = _depth_sld.value
	Settings.data["dither_strength"] = _dither_sld.value
	_mark_custom()
	Settings.apply_quality()
	Settings.save_cfg()


func _on_display_mode(id : int) -> void:
	Settings.data["display_mode"] = id
	Settings.apply_video()
	Settings.save_cfg()
	_build_res_items()
	var ridx : int = _res_list.find(Settings.chosen_resolution())
	if ridx >= 0:
		Settings.data["resolution"] = ridx
		Settings.data["resolution_value"] = _res_list[ridx]
		_res_opt.select(ridx)
	_update_render_labels()
	call_deferred("_rescale_ui")


func _on_resolution(id : int) -> void:
	Settings.data["resolution"] = id
	if id >= 0 and id < _res_list.size():
		Settings.data["resolution_value"] = _res_list[id]
	Settings.apply_video()
	Settings.save_cfg()
	_update_render_labels()
	call_deferred("_rescale_ui")


func _on_vsync(pressed : bool) -> void:
	if _updating:
		return
	Settings.data["vsync"] = pressed
	OS.vsync_enabled = pressed
	Settings.save_cfg()


func _on_pixelate(pressed : bool) -> void:
	if _updating:
		return
	Settings.data["pixelate"] = pressed
	if _render_opt != null:
		_render_opt.disabled = not pressed
	_mark_custom()
	Settings.apply_render_settings()
	Settings.save_cfg()


func _on_render_base(id : int) -> void:
	if _updating:
		return
	Settings.data["render_base"] = id
	_mark_custom()
	Settings.apply_render_settings()
	Settings.save_cfg()


func _sync_settings() -> void:
	_updating = true

	if _shadow_opt != null:
		_shadow_opt.select(Settings.shadow_mode())
	if _shadow_q_opt != null:
		_shadow_q_opt.select(int(Settings.data.get("shadow_quality", 2)))
	_set_switch(_fog_btn, bool(Settings.data.get("fog", true)))
	if _fogdist_sld != null:
		_fogdist_sld.value = Settings.fog_distance()
	if _fogdist_lbl != null:
		_fogdist_lbl.text = "%d М" % int(Settings.fog_distance())
	_set_switch(_ssao_btn, bool(Settings.data.get("ssao", false)))
	_set_switch(_glow_btn, bool(Settings.data.get("glow", false)))
	_set_switch(_reflection_btn, Settings.reflections_enabled())
	if _depth_sld != null:
		_depth_sld.value = float(Settings.data.get("color_depth", 64.0))
	_set_switch(_dither_btn, bool(Settings.data.get("dither_on", false)))
	if _dither_sld != null:
		_dither_sld.value = float(Settings.data.get("dither_strength", 0.0))
	_set_switch(_vig_btn, bool(Settings.data.get("vignette", false)))
	_set_switch(_pixel_btn, bool(Settings.data.get("pixelate", true)))
	if _render_opt != null:
		_render_opt.select(int(Settings.data.get("render_base", 2)))
		_render_opt.disabled = not bool(Settings.data.get("pixelate", true))
	_set_switch(_retro_btn, bool(Settings.data.get("retro_filter", false)))
	_update_shadow_controls()

	if _nick_field != null:
		_nick_field.text = Settings.player_nick()
	if _display_opt != null:
		_display_opt.select(int(Settings.data.get("display_mode", 0)))
	_build_res_items()
	var ridx : int = _res_list.find(Settings.chosen_resolution())
	if ridx < 0:
		ridx = int(Settings.data.get("resolution", -1))
	if ridx < 0 or ridx >= _res_list.size():
		ridx = _res_list.size() - 1
	if _res_opt != null:
		_res_opt.select(ridx)
	_set_switch(_vsync_btn, bool(Settings.data.get("vsync", true)))

	_update_quick_status()
	_updating = false


func _build_res_items() -> void:
	if _res_opt == null:
		return
	var full : bool = int(Settings.data.get("display_mode", 0)) == 1
	_res_list = Settings.resolutions(full)
	_res_opt.clear()
	for r in _res_list:
		_res_opt.add_item("%d x %d" % [int(r.x), int(r.y)])


func _update_render_labels() -> void:
	if _render_opt == null:
		return
	var chosen : Vector2 = Settings.chosen_resolution()
	for i in range(Settings.RENDER_SCALES.size()):
		if i >= _render_opt.get_item_count():
			break
		var s : float = Settings.RENDER_SCALES[i]
		var rw : int = int(round(chosen.x * s))
		var rh : int = int(round(chosen.y * s))
		_render_opt.set_item_text(i, "%d%%  —  %d x %d" % [int(round(s * 100.0)), rw, rh])
