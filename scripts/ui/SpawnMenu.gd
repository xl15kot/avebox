extends CanvasLayer
# Q menu — the sandbox control centre.
#
# Everything the player can do to the world lives here in tabs: spawning props,
# switching maps, moving the sun, player tools and graphics.
# The look matches the rest of the new UI: near-black glass, hairline borders
# and a warm amber accent. The menu does not pause the tree (multiplayer keeps
# running); it only releases the mouse and freezes local input.

const Ui := preload("res://scripts/ui/UiKit.gd")

const TABS := ["СПАВН", "МИР", "ВРЕМЯ", "ИНСТРУМЕНТЫ", "ГРАФИКА"]

# Quick categories for the prop catalogue. Anything not listed falls into
# "ПРОЧЕЕ" and stays reachable through search.
const CATEGORIES := {
	"ВСЁ": [],
	"СТРОЙКА": ["cube", "cube_s", "cube_big", "plank", "brick", "crate", "slab",
			"concrete", "step", "sheet", "pallet", "pipe", "door", "sign"],
	"МЕБЕЛЬ": ["fridge", "tv", "table", "chair", "stool", "armchair", "sofa",
			"bed", "wardrobe", "dresser", "desk", "shelf", "bathtub", "sink",
			"toilet", "washer", "stove", "microwave"],
	"ТЕХНИКА": ["car", "barrel", "cylinder", "pillar", "bucket", "cone", "tire",
			"canister", "fuel_barrel", "extinguisher", "ammo_crate"],
	"ПРИРОДА": ["tree", "rock", "boulder", "ball", "sphere", "bottle"],
	"ОРУЖИЕ": ["bat", "sledge", "dumbbell"],
}

var world: Node = null

var _open := false
var _tab := 0
var _search_text := ""
var _spawn_cat := "ВСЁ"

var _root: Control
var _margin: MarginContainer
var _left: VBoxContainer
var _vsep: ColorRect
var _top_tabs: GridContainer
var _top_buttons: Array = []
var _close_btn: Button
var _tab_bar: VBoxContainer
var _tab_buttons: Array = []
var _title: Label
var _subtitle: Label
var _content: VBoxContainer
var _status: Label

var _search: LineEdit = null
var _spawn_grid: GridContainer = null
var _cat_chips: GridContainer = null
var _spawn_count: Label = null

var _time_big: Label = null
var _time_value: Label = null
var _lod_value: Label = null


func _ready() -> void:
	layer = 240
	pause_mode = PAUSE_MODE_PROCESS
	_build()
	_root.visible = false
	set_process_input(true)
	get_viewport().connect("size_changed", self, "_on_viewport_resized")


# ---------------------------------------------------------------- input / state

func is_open() -> bool:
	return _open


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return

	if event.scancode == KEY_Q:
		# Typing a query should not close the menu.
		if _open and _search != null and _search.has_focus():
			return
		if _open:
			close()
		elif not Settings.ui_open:
			open()
		get_tree().set_input_as_handled()
		return

	if _open and event.scancode == KEY_ESCAPE:
		close()
		get_tree().set_input_as_handled()


func open() -> void:
	if _open:
		return
	if Settings.ui_open:
		return
	_open = true
	world = _world()
	Settings.reload_external_maps()
	_root.visible = true
	Settings.ui_open = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_show_tab(_tab)
	_set_status("Q / ESC — закрыть · ~ — консоль")


func close() -> void:
	if not _open:
		return
	_open = false
	_root.visible = false
	Settings.save_cfg()
	Settings.ui_open = false
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


# Kept for World._unhandled_input compatibility; all keys are handled in _input.
func handle_event(_event: InputEvent) -> bool:
	return false


# ---------------------------------------------------------------- layout

func _on_viewport_resized() -> void:
	_apply_layout()


func _apply_layout() -> void:
	if _root == null or not is_instance_valid(_root):
		return
	var vp: Vector2 = get_viewport().size
	var narrow := vp.x < 1000.0
	var side := 24 if narrow else 54
	if _margin != null and is_instance_valid(_margin):
		_margin.margin_left = side
		_margin.margin_right = -side
	if _left != null and is_instance_valid(_left):
		_left.rect_min_size = Vector2(170 if narrow else 216, 0)
	if _subtitle != null and is_instance_valid(_subtitle):
		_subtitle.visible = not narrow
	if _spawn_grid != null and is_instance_valid(_spawn_grid):
		_spawn_grid.columns = 2 if narrow else 4
	if _cat_chips != null and is_instance_valid(_cat_chips):
		_cat_chips.columns = 3 if narrow else 6


func _build() -> void:
	_root = Control.new()
	_root.name = "SpawnRoot"
	_root.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var dim := ColorRect.new()
	dim.color = Color(0.008, 0.010, 0.016, 0.78)
	dim.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dim)

	var bg := ColorRect.new()
	bg.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg_mat := ShaderMaterial.new()
	bg_mat.shader = load("res://shaders/ui_bg.shader")
	if bg_mat.shader != null:
		bg_mat.set_shader_param("opacity", 0.35)
	bg.material = bg_mat
	_root.add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	margin.margin_left = 54
	margin.margin_right = -54
	margin.margin_top = 40
	margin.margin_bottom = -40
	_root.add_child(margin)
	_margin = margin

	var frame := PanelContainer.new()
	frame.add_stylebox_override("panel",
			Ui.panel_style(Ui.BG, Ui.BORDER_HOT, 2, 0))
	margin.add_child(frame)

	var box := Ui.col(10)
	frame.add_child(box)

	# ---- header
	var head := Ui.row(16)
	box.add_child(head)
	var head_col := Ui.col(0)
	head_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(head_col)

	var logo_row := Ui.row(12)
	head_col.add_child(logo_row)
	var logo := Ui.heading("Q МЕНЮ", 34)
	logo_row.add_child(logo)
	var badge := Ui.label("ПЕСОЧНИЦА", 12, Ui.ACCENT)
	badge.rect_min_size = Vector2(0, 0)
	logo_row.add_child(badge)

	_subtitle = Ui.caption("управление миром, временем и графикой")
	head_col.add_child(_subtitle)

	var close := Ui.button("ЗАКРЫТЬ  Q", 12)
	close.rect_min_size = Vector2(150, 40)
	close.connect("pressed", self, "close")
	head.add_child(close)
	_close_btn = close

	box.add_child(Ui.hseparator())

	# Narrow windows cannot afford the vertical rail, so the same tabs move
	# into a compact grid above the content. The reference style is unchanged.
	_top_tabs = GridContainer.new()
	_top_tabs.columns = 3
	_top_tabs.add_constant_override("hseparation", 6)
	_top_tabs.add_constant_override("vseparation", 4)
	_top_tabs.visible = false
	box.add_child(_top_tabs)
	for i in range(TABS.size()):
		var tb := Ui.nav_button(TABS[i], 12)
		tb.rect_min_size = Vector2(0, 30)
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.clip_text = true
		tb.connect("pressed", self, "_on_tab", [i])
		_top_tabs.add_child(tb)
		_top_buttons.append(tb)

	# ---- body: vertical tabs + content
	var body := Ui.row(0)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(body)

	var left := Ui.col(6)
	left.rect_min_size = Vector2(216, 0)
	body.add_child(left)
	_left = left

	_title = Ui.caption("РАЗДЕЛ")
	left.add_child(_title)

	var sep := Ui.hseparator()
	left.add_child(sep)

	_tab_bar = Ui.col(4)
	left.add_child(_tab_bar)
	for i in range(TABS.size()):
		var b := Ui.nav_button(TABS[i], 18)
		b.rect_min_size = Vector2(0, 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.connect("pressed", self, "_on_tab", [i])
		_tab_bar.add_child(b)
		_tab_buttons.append(b)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(spacer)
	var tip := Ui.caption("Совет: команды консоли\nдублируют всё это.\nНапример: bind m noclip")
	left.add_child(tip)

	var vsep := ColorRect.new()
	vsep.color = Ui.BORDER
	vsep.rect_min_size = Vector2(1, 0)
	body.add_child(vsep)
	_vsep = vsep

	var right := Ui.col(8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(right)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.scroll_horizontal_enabled = false
	right.add_child(scroll)

	_content = Ui.col(10)
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_content)

	# ---- footer
	box.add_child(Ui.hseparator())
	var foot := Ui.row(12)
	box.add_child(foot)
	_status = Ui.caption("")
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(_status)
	var hint := Ui.caption("v1.0.7 alpha · sandbox")
	hint.add_color_override("font_color", Color(1, 1, 1, 0.26))
	foot.add_child(hint)

	_apply_layout()


func _on_tab(i: int) -> void:
	_show_tab(i)


func _show_tab(i: int) -> void:
	_tab = int(clamp(i, 0, TABS.size() - 1))
	for arr in [_tab_buttons, _top_buttons]:
		for idx in range(arr.size()):
			var b: Button = arr[idx]
			var active := idx == _tab
			b.add_color_override("font_color", Ui.ACCENT if active else Ui.DIM)
			b.add_color_override("font_color_hover", Ui.ACCENT)
			b.add_color_override("font_color_pressed", Ui.ACCENT)
	_title.text = "РАЗДЕЛ · " + TABS[_tab]

	_clear(_content)
	_search = null
	_spawn_grid = null
	_cat_chips = null
	_time_big = null
	_time_value = null
	_lod_value = null
	match _tab:
		0:
			_build_spawn()
		1:
			_build_world()
		2:
			_build_time()
		3:
			_build_tools()
		4:
			_build_graphics()


func _clear(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


# ---------------------------------------------------------------- small helpers

func _section(text: String) -> void:
	_content.add_child(Ui.spacer(4))
	var row := Ui.row(10)
	var l := Ui.label(text, 12, Ui.ACCENT)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	var line := ColorRect.new()
	line.color = Ui.BORDER
	line.rect_min_size = Vector2(0, 1)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(line)
	_content.add_child(row)


func _note(text: String) -> void:
	var l := Ui.caption(text)
	l.autowrap = true
	_content.add_child(l)


func _action(text: String, cb: String, args: Array = []) -> Button:
	var b := Ui.button(text, 13)
	b.rect_min_size = Vector2(0, 38)
	b.connect("pressed", self, cb, args)
	_content.add_child(b)
	return b


func _action_row(buttons: Array) -> HBoxContainer:
	var row := Ui.row(8)
	_content.add_child(row)
	for item in buttons:
		var b := Ui.button(String(item[0]), 12)
		b.rect_min_size = Vector2(0, 36)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.connect("pressed", self, String(item[1]), item[2] if item.size() > 2 else [])
		row.add_child(b)
	return row


func _toggle_row(text: String, on: bool, cb: String) -> void:
	var row := Ui.row(10)
	_content.add_child(row)
	var l := Ui.label(text, 13, Ui.TEXT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	var t := Ui.toggle(on)
	t.connect("toggled", self, cb)
	row.add_child(t)


func _slider_row(text: String, minv: float, maxv: float, step: float,
		value: float, cb: String, suffix := "") -> Label:
	var row := Ui.row(10)
	_content.add_child(row)
	var l := Ui.label(text, 13, Ui.TEXT)
	l.rect_min_size = Vector2(150, 0)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(l)
	var s := Ui.slider(value, minv, maxv, step)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(s)
	var v := Ui.label(_fmt(value, suffix), 12, Ui.ACCENT)
	v.rect_min_size = Vector2(64, 0)
	v.align = Label.ALIGN_RIGHT
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(v)
	s.connect("value_changed", self, "_on_slider_value", [v, suffix, cb])
	return v


func _fmt(v: float, suffix: String) -> String:
	if suffix == "ч":
		var h := int(v)
		var m := int(round((v - float(h)) * 60.0))
		if m >= 60:
			h += 1
			m = 0
		return "%02d:%02d" % [h % 24, m]
	if suffix == "м":
		return "%d м" % int(round(v))
	if suffix == "x":
		return "%.2fx" % v
	return "%d" % int(round(v))


func _on_slider_value(v: float, label: Label, suffix: String, cb: String) -> void:
	if label != null and is_instance_valid(label):
		label.text = _fmt(v, suffix)
	call(cb, v)


func _set_status(text: String) -> void:
	if _status != null:
		_status.text = text


# ---------------------------------------------------------------- tab: spawn

func _build_spawn() -> void:
	_note("Нажмите предмет — он появится перед вами. Поиск ищет по названию и id.")

	var top := Ui.row(8)
	_content.add_child(top)
	_search = Ui.field(_search_text, "поиск: ящик, car, bottle…")
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.connect("text_changed", self, "_on_search")
	top.add_child(_search)
	var rand := Ui.button("СЛУЧАЙНЫЙ", 12)
	rand.rect_min_size = Vector2(120, 34)
	rand.connect("pressed", self, "_on_random_prop")
	top.add_child(rand)

	var chips := GridContainer.new()
	chips.columns = 6
	chips.add_constant_override("hseparation", 6)
	chips.add_constant_override("vseparation", 3)
	_content.add_child(chips)
	_cat_chips = chips
	for cat in CATEGORIES.keys():
		var b := Button.new()
		b.text = String(cat)
		b.flat = true
		b.add_font_override("font", Ui.mono_font(12))
		b.add_color_override("font_color",
				Ui.ACCENT if String(cat) == _spawn_cat else Ui.DIM)
		b.add_color_override("font_color_hover", Ui.ACCENT)
		b.connect("pressed", self, "_on_category", [String(cat)])
		chips.add_child(b)

	_spawn_count = Ui.caption("")
	_content.add_child(_spawn_count)

	_spawn_grid = GridContainer.new()
	_spawn_grid.columns = 4
	_spawn_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_spawn_grid.add_constant_override("hseparation", 6)
	_spawn_grid.add_constant_override("vseparation", 6)
	_content.add_child(_spawn_grid)

	_rebuild_spawn_grid()


func _on_search(text: String) -> void:
	_search_text = text
	_rebuild_spawn_grid()


func _on_category(cat: String) -> void:
	_spawn_cat = cat
	_show_tab(0)


func _cat_ok(id: String) -> bool:
	var list: Array = CATEGORIES.get(_spawn_cat, [])
	if list.empty():
		return true
	return list.has(id)


func _rebuild_spawn_grid() -> void:
	if _spawn_grid == null or not is_instance_valid(_spawn_grid):
		return
	_clear(_spawn_grid)
	var needle := _search_text.strip_edges().to_lower()
	var shown := 0
	for d in Settings.PROPS:
		var id := String(d["id"])
		var nm := String(d.get("name", id))
		if not _cat_ok(id):
			continue
		if needle != "" and nm.to_lower().find(needle) < 0 and id.find(needle) < 0:
			continue
		var b := Ui.button(nm, 12)
		b.rect_min_size = Vector2(0, 44)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.hint_tooltip = id
		b.connect("pressed", self, "_on_spawn", [id])
		_spawn_grid.add_child(b)
		shown += 1
	if _spawn_count != null:
		_spawn_count.text = "предметов: %d из %d" % [shown, Settings.PROPS.size()]


func _on_spawn(id: String) -> void:
	if world == null or not is_instance_valid(world):
		world = _world()
	if world == null:
		return
	var def := Settings.find_prop_def(id)
	if def.empty():
		return
	world.spawn_prop_def(def, world.spawn_point_in_front(), true)
	_set_status("заспавнено: " + String(def.get("name", id)))


func _on_random_prop() -> void:
	var d: Dictionary = Settings.PROPS[randi() % Settings.PROPS.size()]
	_on_spawn(String(d["id"]))


# ---------------------------------------------------------------- tab: world

func _build_world() -> void:
	_section("КАРТА")
	var cur := Ui.row(12)
	_content.add_child(cur)
	var nm := Ui.label(Settings.map_name(), 20, Ui.TEXT)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cur.add_child(nm)
	var custom := Settings.is_custom_map()
	cur.add_child(Ui.label("СВОЯ" if custom else "ВСТРОЕННАЯ", 11,
			Ui.ACCENT if custom else Ui.DIM))

	_note(Settings.map_desc())

	for m in Settings.MAPS:
		var card := PanelContainer.new()
		card.add_stylebox_override("panel", Ui.panel_style(Ui.BG_SOFT, Ui.BORDER, 1, 3))
		_content.add_child(card)
		var row := Ui.row(12)
		card.add_child(row)

		var col := Ui.col(2)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(col)
		var name_row := Ui.row(8)
		col.add_child(name_row)
		name_row.add_child(Ui.label(String(m["name"]), 14, Ui.TEXT))
		if bool(m.get("custom", false)):
			name_row.add_child(Ui.label("СВОЯ", 10, Ui.ACCENT))
		var desc := Ui.caption(String(m.get("desc", "")))
		desc.autowrap = true
		col.add_child(desc)

		var is_cur := String(m["id"]) == Settings.map_id()
		var b := Ui.button("ТЕКУЩАЯ" if is_cur else "ПЕРЕЙТИ", 11, is_cur)
		b.rect_min_size = Vector2(120, 34)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if is_cur:
			b.disabled = true
		else:
			b.connect("pressed", self, "_on_map", [String(m["id"])])
		row.add_child(b)

	_section("МИР")
	_slider_row("ГРАВИТАЦИЯ", 4.0, 60.0, 0.5,
			float(Settings.data.get("gravity", 24.0)), "_on_gravity")
	_slider_row("СКОРОСТЬ ВРЕМЕНИ", 0.25, 2.0, 0.05,
			float(Settings.data.get("timescale", 1.0)), "_on_timescale", "x")
	_slider_row("ДАЛЬНОСТЬ ТУМАНА", 40.0, 500.0, 5.0,
			Settings.fog_distance(), "_on_fog_dist", "м")
	_toggle_row("ТУМАН", bool(Settings.data.get("fog", true)), "_on_fog")

	_action_row([
		["НА СПАВН", "_on_to_spawn"],
		["ПЕРЕЗАГРУЗИТЬ КАРТУ", "_on_reload_map"],
	])
	_note("Своя карта открывается в редакторе: ИНСТРУМЕНТЫ → РЕДАКТОР КАРТ.")


func _on_map(id: String) -> void:
	Settings.set_map(id)
	Settings.save_cfg()
	_reload_scene()


func _on_reload_map() -> void:
	_reload_scene()


func _reload_scene() -> void:
	Settings.ui_open = false
	Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	get_tree().change_scene(Settings.GAME_SCENE)


func _on_to_spawn() -> void:
	if world == null or not is_instance_valid(world):
		world = _world()
	var p = _player()
	if p == null:
		return
	p.teleport_to(Settings.map_spawn())
	_set_status("телепорт на спавн")


func _on_gravity(v: float) -> void:
	Settings.set_gravity(v)
	Settings.save_cfg()
	_set_status("гравитация = %.1f" % v)


func _on_timescale(v: float) -> void:
	Settings.set_timescale(v)
	Settings.save_cfg()
	_set_status("скорость мира = %.2fx" % v)


func _on_fog_dist(v: float) -> void:
	Settings.data["fog_dist"] = v
	Settings.apply_fog()
	_set_status("туман = %d м" % int(v))


# ---------------------------------------------------------------- tab: time

func _build_time() -> void:
	_section("СОЛНЦЕ")
	var box := Ui.col(2)
	_content.add_child(box)
	_time_big = Ui.heading("13:00", 56)
	box.add_child(_time_big)
	box.add_child(Ui.caption("солнце, небо, туман и отражения следуют за временем"))

	var slider := Ui.slider(Settings.time_of_day(), 0.0, 24.0, 0.1)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.rect_min_size = Vector2(0, 30)
	slider.connect("value_changed", self, "_on_time")
	_content.add_child(slider)
	_on_time_label(Settings.time_of_day())

	_section("БЫСТРЫЙ ПЕРЕХОД")
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_constant_override("hseparation", 8)
	grid.add_constant_override("vseparation", 8)
	_content.add_child(grid)
	for key in Settings.TIME_PRESETS.keys():
		var b := Ui.button(String(key), 13)
		b.rect_min_size = Vector2(0, 42)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.connect("pressed", self, "_on_time_preset", [float(Settings.TIME_PRESETS[key])])
		grid.add_child(b)

	_section("ОСВЕЩЕНИЕ")
	_toggle_row("SSAO (ЗАТЕНЕНИЕ)", bool(Settings.data.get("ssao", true)), "_on_ssao")
	_toggle_row("СВЕЧЕНИЕ / БЛИКИ", bool(Settings.data.get("glow", true)), "_on_glow")
	_toggle_row("ПОСТ-ОБРАБОТКА", bool(Settings.data.get("postfx", true)), "_on_postfx")
	_note("Ночью туман становится плотнее, а фонари и вывески читаются сильнее.")


func _on_time(v: float) -> void:
	Settings.data["time_of_day"] = v
	Settings.set_time_of_day(v)
	_on_time_label(v)
	_set_status("время = " + _fmt(v, "ч"))


func _on_time_label(v: float) -> void:
	if _time_big != null and is_instance_valid(_time_big):
		_time_big.text = _fmt(v, "ч")
	if _time_value != null and is_instance_valid(_time_value):
		_time_value.text = _fmt(v, "ч")


func _on_time_preset(hours: float) -> void:
	Settings.tween_time_of_day(hours, 1.5)
	_on_time_label(hours)
	_set_status("время → " + _fmt(hours, "ч"))


# ---------------------------------------------------------------- tab: tools

func _build_tools() -> void:
	var p = _player()
	_section("ИГРОК")
	_action_row([
		["NOCLIP", "_on_noclip"],
		["БЕССМЕРТИЕ", "_on_god"],
		["ЛЕЧИТЬ", "_on_heal"],
	])
	_action_row([
		["ВОЗРОДИТЬСЯ", "_on_respawn"],
		["ПАТРОНЫ", "_on_ammo"],
		["ТРЕТЬЕ ЛИЦО", "_on_third"],
	])
	_action_row([
		["АВТО-БХОП", "_on_bhop"],
		["СКРЫТЬ HUD", "_on_hud"],
		["ИМПУЛЬС", "_on_impulse"],
	])
	if p != null and p.has_method("is_noclip"):
		_note("Состояние: noclip %s · god %s · bhop %s · вид %s" % [
			"ВКЛ" if p.is_noclip() else "ВЫКЛ",
			"ВКЛ" if p.is_god() else "ВЫКЛ",
			"ВКЛ" if bool(p.get("auto_bhop")) else "ВЫКЛ",
			"третье" if p.third_person else "первое"])

	_section("ПРЕДМЕТЫ")
	_action_row([
		["ЗАМОРОЗИТЬ", "_on_freeze"],
		["РАЗМОРОЗИТЬ", "_on_unfreeze"],
	])
	_action_row([
		["УДАЛИТЬ ВСЁ", "_on_clear"],
		["СОХРАНИТЬ ПОСТРОЙКУ", "_on_save"],
		["ЗАГРУЗИТЬ ПОСТРОЙКУ", "_on_load"],
	])

	_section("ИНСТРУМЕНТЫ")
	_action_row([
		["КОНСОЛЬ  ~", "_on_console"],
		["РЕДАКТОР КАРТ", "_on_editor"],
	])
	_action_row([
		["В ГЛАВНОЕ МЕНЮ", "_on_menu"],
		["ВЫХОД", "_on_quit"],
	])
	_note("Редактор карт создаёт свои карты: блоки, пол, спавн, свет. " +
			"Сохранённая карта появляется в списке МИР у всех игроков.")


func _on_noclip() -> void:
	var p = _player()
	if p == null:
		return
	p.set_noclip(not p.is_noclip())
	_set_status("noclip = " + ("ВКЛ" if p.is_noclip() else "ВЫКЛ"))
	_show_tab(3)


func _on_god() -> void:
	var p = _player()
	if p == null:
		return
	p.set_god(not p.is_god())
	_set_status("бессмертие = " + ("ВКЛ" if p.is_god() else "ВЫКЛ"))
	_show_tab(3)


func _on_heal() -> void:
	var p = _player()
	if p == null:
		return
	p.heal(100.0)
	_set_status("здоровье восстановлено")


func _on_respawn() -> void:
	var p = _player()
	if p == null:
		return
	p.respawn()
	_set_status("возрождение")


func _on_third() -> void:
	var p = _player()
	if p == null:
		return
	p.set_third_person(not p.third_person)
	_set_status("вид: " + ("третье лицо" if p.third_person else "первое лицо"))
	_show_tab(3)


func _on_hud() -> void:
	if world == null or not is_instance_valid(world) or world.hud == null:
		return
	world.hud.visible = not world.hud.visible
	_set_status("HUD = " + ("ВКЛ" if world.hud.visible else "ВЫКЛ"))


func _on_ammo() -> void:
	var p = _player()
	if p == null:
		return
	if p.has_method("refill_ammo"):
		p.refill_ammo()
	_set_status("патроны пополнены")


func _on_bhop() -> void:
	var p = _player()
	if p == null:
		return
	var on = not bool(p.get("auto_bhop"))
	p.set("auto_bhop", on)
	_set_status("авто-бхоп = " + ("ВКЛ" if on else "ВЫКЛ"))
	_show_tab(3)


func _on_impulse() -> void:
	if world == null or not is_instance_valid(world):
		world = _world()
	if world == null:
		return
	for pr in world._props:
		if is_instance_valid(pr) and pr is RigidBody and pr.has_method("push"):
			var dir := Vector3(randf() * 2.0 - 1.0, 1.3 + randf(), randf() * 2.0 - 1.0).normalized()
			pr.sleeping = false
			pr.push(dir, 20.0)
	_set_status("всем предметам выдан импульс")


func _on_freeze() -> void:
	if world != null:
		world.freeze_props()
	_set_status("предметы заморожены")


func _on_unfreeze() -> void:
	if world != null:
		world.unfreeze_props()
	_set_status("предметы разморожены")


func _on_clear() -> void:
	if world != null:
		world.clear_props()
	_set_status("предметы удалены")


func _on_save() -> void:
	if world != null:
		_set_status("постройка сохранена" if world.save_build() else "ошибка сохранения")


func _on_load() -> void:
	if world != null:
		_set_status("постройка загружена" if world.load_build() else "сохранения нет")


func _on_console() -> void:
	close()
	DevConsole.open()


func _on_editor() -> void:
	Settings.ui_open = false
	get_tree().paused = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	get_tree().change_scene("res://scenes/MapEditor.tscn")


func _on_menu() -> void:
	Settings.ui_open = false
	get_tree().paused = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	get_tree().change_scene("res://scenes/Menu.tscn")


func _on_quit() -> void:
	Settings.save_cfg()
	get_tree().quit()


# ---------------------------------------------------------------- tab: graphics

func _build_graphics() -> void:
	_section("ПРЕСЕТ")
	_note("УЛЬТРА включает максимальные тени, SSAO, свечение и отражения.")

	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_constant_override("hseparation", 8)
	grid.add_constant_override("vseparation", 8)
	_content.add_child(grid)
	for item in [
			["УЛЬТРА", Settings.PRESET_ULTRA],
			["ВЫСОКИЙ", Settings.PRESET_HIGH],
			["СРЕДНИЙ", Settings.PRESET_MEDIUM],
			["НИЗКИЙ", Settings.PRESET_LOW],
			["ПИКСЕЛЬ", Settings.PRESET_PIXEL],
			["POTATO", Settings.PRESET_POTATO],
		]:
		var active := int(Settings.data.get("preset", 1)) == int(item[1])
		var b := Ui.button(String(item[0]), 12, active)
		b.rect_min_size = Vector2(0, 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.connect("pressed", self, "_on_preset", [int(item[1])])
		grid.add_child(b)

	_section("ДЕТАЛИЗАЦИЯ")
	_toggle_row("LOD (УПРОЩЕНИЕ ВДАЛИ)",
			bool(Settings.data.get("lod_enabled", false)), "_on_lod")
	_lod_value = _slider_row("ДИСТАНЦИЯ LOD", 8.0, 160.0, 1.0,
			Settings.lod_distance(), "_on_lod_dist", "м")

	var sh_row := Ui.row(10)
	_content.add_child(sh_row)
	var sh_lbl := Ui.label("ТЕНИ", 13, Ui.TEXT)
	sh_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sh_row.add_child(sh_lbl)
	var sh := Ui.option(Settings.SHADOW_LABELS, Settings.shadow_mode())
	sh.rect_min_size = Vector2(210, 34)
	sh.connect("item_selected", self, "_on_shadow")
	sh_row.add_child(sh)

	var rs_row := Ui.row(10)
	_content.add_child(rs_row)
	var rs_lbl := Ui.label("МАСШТАБ РЕНДЕРА", 13, Ui.TEXT)
	rs_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rs_row.add_child(rs_lbl)
	var items: Array = []
	for v in Settings.RENDER_SCALES:
		items.append("%d%%" % int(float(v) * 100.0))
	var rs := Ui.option(items, int(Settings.data.get("render_base", 0)))
	rs.rect_min_size = Vector2(210, 34)
	rs.connect("item_selected", self, "_on_render")
	rs_row.add_child(rs)

	_section("ЭФФЕКТЫ")
	_toggle_row("SSAO (ЗАТЕНЕНИЕ)", bool(Settings.data.get("ssao", true)), "_on_ssao")
	_toggle_row("СВЕЧЕНИЕ / БЛИКИ", bool(Settings.data.get("glow", true)), "_on_glow")
	_toggle_row("ОТРАЖЕНИЯ (ULTRA)", Settings.reflections_enabled(), "_on_reflections")
	_toggle_row("ПОСТ-ОБРАБОТКА", bool(Settings.data.get("postfx", true)), "_on_postfx")
	_toggle_row("V-SYNC", bool(Settings.data.get("vsync", true)), "_on_vsync")
	_toggle_row("ТУМАН", bool(Settings.data.get("fog", true)), "_on_fog")

	_note("Пресеты меняют всё сразу; отдельные переключатели оставляют режим СВОЙ.")


func _on_preset(id: int) -> void:
	Settings.apply_preset(id)
	_set_status("пресет: " + String(Settings.PRESET_LABELS[int(clamp(id, 0,
			Settings.PRESET_LABELS.size() - 1))]))
	_show_tab(4)


func _on_lod(on: bool) -> void:
	Settings.set_lod(on)
	_set_status("LOD = " + ("ВКЛ" if on else "ВЫКЛ"))


func _on_lod_dist(v: float) -> void:
	Settings.set_lod(bool(Settings.data.get("lod_enabled", false)), v)
	_set_status("LOD с %d м" % int(v))


func _on_shadow(i: int) -> void:
	Settings.data["shadow_mode"] = i
	Settings.apply_quality()
	Settings.save_cfg()
	_set_status("тени: " + String(Settings.SHADOW_LABELS[int(clamp(i, 0,
			Settings.SHADOW_LABELS.size() - 1))]))


func _on_render(i: int) -> void:
	Settings.data["render_base"] = i
	Settings.data["pixelate"] = i > 0
	Settings.apply_render_settings()
	Settings.save_cfg()
	_set_status("масштаб рендера изменён")


func _on_fog(on: bool) -> void:
	Settings.data["fog"] = on
	Settings.apply_fog()
	Settings.save_cfg()
	_set_status("туман = " + ("ВКЛ" if on else "ВЫКЛ"))


func _on_ssao(on: bool) -> void:
	Settings.data["ssao"] = on
	Settings.apply_quality()
	Settings.save_cfg()
	_set_status("SSAO = " + ("ВКЛ" if on else "ВЫКЛ"))


func _on_glow(on: bool) -> void:
	Settings.data["glow"] = on
	Settings.apply_quality()
	Settings.save_cfg()
	_set_status("свечение = " + ("ВКЛ" if on else "ВЫКЛ"))


func _on_reflections(on: bool) -> void:
	Settings.data["reflections"] = on
	Settings.apply_quality()
	Settings.save_cfg()
	_set_status("отражения = " + ("ВКЛ" if on else "ВЫКЛ"))


func _on_postfx(on: bool) -> void:
	Settings.data["postfx"] = on
	Settings.apply_quality()
	Settings.save_cfg()
	_set_status("пост-обработка = " + ("ВКЛ" if on else "ВЫКЛ"))


func _on_vsync(on: bool) -> void:
	Settings.data["vsync"] = on
	Settings.apply_video()
	Settings.save_cfg()
	_set_status("V-Sync = " + ("ВКЛ" if on else "ВЫКЛ"))


# ---------------------------------------------------------------- helpers

func _world():
	var sc := get_tree().current_scene
	if sc != null and is_instance_valid(sc) and sc.has_method("spawn_prop_def"):
		return sc
	return Settings.game_node if is_instance_valid(Settings.game_node) else null


func _player():
	if world == null or not is_instance_valid(world):
		world = _world()
	if world != null and world.has_method("player"):
		return world.player()
	return null
