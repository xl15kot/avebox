extends Node
# In-game developer console (tilde / F1).
#
# Everything the game can do is exposed as a text command, including binds:
#     bind m noclip
#     time 18.4
#     map logovo
#
# The console is intentionally unrestricted: it is a sandbox tool, available to
# every player (host or client). Commands run on the local machine only.

const MAX_LINES := 260
const Kit := preload("res://scripts/ui/UiKit.gd")

const COMMANDS := {
	"help": "help [cmd] — список команд",
	"clear": "clear — очистить консоль",
	"echo": "echo <text> — вывести текст",
	"stats": "stats — fps, draw calls, объекты",
	"version": "version — версия игры и движка",
	"map": "map <id> — загрузить карту",
	"maps": "maps — список карт",
	"reload": "reload — перезагрузить текущую карту",
	"time": "time <0-24|РАССВЕТ|ДЕНЬ|ЗАКАТ|НОЧЬ> — время суток",
	"timescale": "timescale <0.05-4> — скорость мира",
	"fog": "fog <on|off> — туман",
	"gravity": "gravity <1-80> — гравитация",
	"preset": "preset <ультра|высокий|средний|низкий|пиксель|potato>",
	"lod": "lod <on|off> [dist] — дистанционная оптимизация моделей",
	"fov": "fov <40-135> — угол обзора",
	"sens": "sens <0.0005-0.05> — чувствительность мыши",
	"third": "third [on|off] — вид от третьего лица",
	"hidehud": "hidehud — скрыть/показать HUD",
	"noclip": "noclip — полёт сквозь стены",
	"god": "god [on|off] — бессмертие",
	"heal": "heal [hp] — восстановить здоровье",
	"ammo": "ammo — пополнить патроны",
	"bhop": "bhop [on|off] — авто-бхоп (зажми пробел и распрыгивайся)",
	"speed": "speed <value> — базовая скорость бега",
	"airaccel": "airaccel <value> — ускорение в воздухе (для бхопа)",
	"impulse": "impulse [force] — толчок всем физ. предметам",
	"kill": "kill — убить игрока",
	"respawn": "respawn — возродиться",
	"tp": "tp <x> <y> <z> — телепорт",
	"spawn": "spawn <prop> [count] — заспавнить предмет",
	"props": "props — список id предметов",
	"clearprops": "clearprops — удалить все предметы",
	"freeze": "freeze — заморозить предметы",
	"unfreeze": "unfreeze — разморозить предметы",
	"savebuild": "savebuild — сохранить постройку",
	"loadbuild": "loadbuild — загрузить постройку",
	"nick": "nick <ник> — сменить ник",
	"host": "host [port] — создать сервер",
	"join": "join <ip> [port] — подключиться",
	"disconnect": "disconnect — выйти из сети",
	"status": "status — состояние сети",
	"say": "say <text> — сообщение в чат",
	"bind": "bind <клавиша> <команда> — назначить бинд",
	"unbind": "unbind <клавиша> — убрать бинд",
	"binds": "binds — список биндов",
	"unbindall": "unbindall — убрать все бинды",
	"editor": "editor — открыть редактор карт",
	"menu": "menu — выйти в главное меню",
	"quit": "quit — выйти из игры",
}

var _open := false
var _layer: CanvasLayer = null
var _root: Panel
var _out: RichTextLabel
var _input_line: LineEdit
var _hint: Label
var _lines: Array = []
var _history: Array = []
var _hist_index := -1
var _font: DynamicFont = null
var _font_small: DynamicFont = null


func _ready() -> void:
	pause_mode = PAUSE_MODE_PROCESS
	_ensure_action()
	_build_ui()
	set_process_input(true)
	if not Log.is_connected("entry_added", self, "_on_log_entry"):
		Log.connect("entry_added", self, "_on_log_entry")
	Log.info("CONSOLE", "ready — нажмите ~ или F1")


func _ensure_action() -> void:
	if InputMap.has_action("console"):
		return
	InputMap.add_action("console")
	var k := InputEventKey.new()
	k.scancode = KEY_QUOTELEFT
	InputMap.action_add_event("console", k)
	var f := InputEventKey.new()
	f.scancode = KEY_F1
	InputMap.action_add_event("console", f)


# ---------------------------------------------------------------- UI

func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.name = "ConsoleLayer"
	_layer.layer = 320
	_layer.pause_mode = PAUSE_MODE_PROCESS
	add_child(_layer)

	_root = Panel.new()
	_root.name = "Console"
	_root.anchor_left = 0.0
	_root.anchor_right = 1.0
	_root.anchor_top = 0.42
	_root.anchor_bottom = 1.0
	_root.margin_left = 0
	_root.margin_right = 0
	_root.margin_top = 0
	_root.margin_bottom = 0
	var sb := Kit.panel_style(Color(0.04, 0.04, 0.04, 0.95), Kit.BORDER_HOT, 2, 0)
	sb.border_width_bottom = 0
	_root.add_stylebox_override("panel", sb)
	_layer.add_child(_root)

	_font = Kit.mono_font(14)
	_font_small = Kit.mono_font(11)

	var box := VBoxContainer.new()
	box.anchor_right = 1.0
	box.anchor_bottom = 1.0
	box.margin_left = 16
	box.margin_top = 10
	box.margin_right = -16
	box.margin_bottom = -10
	box.add_constant_override("separation", 6)
	_root.add_child(box)

	var head := HBoxContainer.new()
	head.add_constant_override("separation", 12)
	box.add_child(head)
	var title := Label.new()
	title.text = "КОНСОЛЬ"
	title.add_font_override("font", Kit.title_font(22))
	title.add_color_override("font_color", Color(1, 1, 1, 1.0))
	head.add_child(title)
	_hint = Label.new()
	_hint.text = "~ / F1 — закрыть · help — команды · Tab — автодополнение"
	_hint.add_font_override("font", _font_small)
	_hint.add_color_override("font_color", Kit.DIM)
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint.clip_text = true
	_hint.rect_min_size = Vector2(0, 0)
	head.add_child(_hint)

	_out = RichTextLabel.new()
	_out.bbcode_enabled = true
	_out.scroll_following = true
	_out.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_out.add_font_override("normal_font", _font)
	_out.add_font_override("bold_font", _font)
	_out.add_font_override("italics_font", _font)
	_out.add_font_override("mono_font", _font)
	_out.add_color_override("default_color", Kit.TEXT)
	_out.mouse_filter = Control.MOUSE_FILTER_PASS
	box.add_child(_out)

	var row := HBoxContainer.new()
	row.add_constant_override("separation", 8)
	box.add_child(row)
	var prompt := Label.new()
	prompt.text = ">"
	prompt.add_font_override("font", _font)
	prompt.add_color_override("font_color", Kit.ACCENT)
	row.add_child(prompt)
	_input_line = LineEdit.new()
	_input_line.placeholder_text = "команда…"
	_input_line.add_font_override("font", _font)
	_input_line.add_color_override("font_color", Color(1, 1, 1, 1.0))
	_input_line.add_color_override("font_color_placeholder", Kit.DIM)
	_input_line.add_color_override("caret_color", Kit.ACCENT)
	_input_line.add_stylebox_override("normal", Kit.panel_style(Kit.BG_SOFT, Kit.BORDER, 2, 0))
	_input_line.add_stylebox_override("focus", Kit.panel_style(Color(0.11, 0.11, 0.11, 1.0), Kit.ACCENT, 2, 0))
	_input_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input_line.connect("text_entered", self, "_on_submit")
	row.add_child(_input_line)

	_root.visible = false


func is_open() -> bool:
	return _open


func open() -> void:
	if _open:
		return
	_close_overlays()
	_open = true
	_root.visible = true
	Settings.ui_open = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_input_line.text = ""
	_input_line.grab_focus()
	_refresh_hint()
	_print_system("Avebox console · v1.0.7 alpha · help для списка команд")


func close() -> void:
	if not _open:
		return
	_open = false
	_root.visible = false
	_input_line.release_focus()
	if Settings.game_node != null:
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	Settings.ui_open = false


func toggle() -> void:
	if _open:
		close()
	else:
		open()


func _refresh_hint() -> void:
	if _hint != null:
		_hint.text = "~ / F1 — закрыть · help — команды · Tab — автодополнение · карт: %d" % Settings.MAPS.size()


func _close_overlays() -> void:
	var sc := get_tree().current_scene
	if sc == null or not is_instance_valid(sc):
		return
	for path in ["SpawnMenu", "Pause"]:
		var n = sc.get_node_or_null(path)
		if n != null and n.has_method("is_open") and n.is_open():
			n.close()


# ---------------------------------------------------------------- input

func _input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var sc := int(event.scancode)
	if sc == KEY_QUOTELEFT or sc == KEY_F1:
		toggle()
		get_tree().set_input_as_handled()
		return
	if _open:
		if sc == KEY_ESCAPE:
			close()
			get_tree().set_input_as_handled()
		elif sc == KEY_TAB:
			_autocomplete()
			get_tree().set_input_as_handled()
		elif sc == KEY_UP:
			_history_step(1)
			get_tree().set_input_as_handled()
		elif sc == KEY_DOWN:
			_history_step(-1)
			get_tree().set_input_as_handled()
		return
	# Binds fire only during gameplay with no modal UI open.
	if Settings.ui_open or Settings.game_node == null:
		return
	if not is_instance_valid(Settings.game_node):
		return
	var binds: Dictionary = Settings.data.get("binds", {})
	var cmd := String(binds.get(str(sc), ""))
	if cmd != "":
		_exec(cmd)
		get_tree().set_input_as_handled()


func _autocomplete() -> void:
	var prefix := _input_line.text.strip_edges()
	if prefix == "":
		return
	var names: Array = COMMANDS.keys()
	var hits: Array = []
	for n in names:
		if String(n).begins_with(prefix):
			hits.append(String(n))
	if hits.empty():
		return
	if hits.size() == 1:
		_input_line.text = hits[0] + " "
		_input_line.caret_position = _input_line.text.length()
	else:
		_print_system(_join(hits, " · "))


func _history_step(dir: int) -> void:
	if _history.empty():
		return
	_hist_index = int(clamp(_hist_index + dir, -1, _history.size() - 1))
	if _hist_index < 0:
		_input_line.text = ""
	else:
		_input_line.text = String(_history[_history.size() - 1 - _hist_index])
		_input_line.caret_position = _input_line.text.length()


# ---------------------------------------------------------------- output

func _on_log_entry(e: Dictionary) -> void:
	if not _open:
		return
	var lvl := int(e.get("level", 1))
	var col := "#b8b8b8"
	if lvl == Log.WARN:
		col = "#e6e6e6"
	elif lvl == Log.ERROR:
		col = "#f26057"
	_append("[color=%s][%s] %s[/color]" % [col, String(e.get("tag", "")), String(e.get("text", ""))])


func _append(bb: String) -> void:
	_lines.append(bb)
	while _lines.size() > MAX_LINES:
		_lines.pop_front()
	if _out == null:
		return
	_out.append_bbcode(bb + "\n")
	_out.scroll_to_line(max(0, _out.get_line_count() - 1))


func _print_system(text: String) -> void:
	_append("[color=#8c8c8c]" + text + "[/color]")


func _print_ok(text: String) -> void:
	_append("[color=#ffffff]" + text + "[/color]")


func _print_err(text: String) -> void:
	_append("[color=#f26057]" + text + "[/color]")


# ---------------------------------------------------------------- exec

func _on_submit(text: String) -> void:
	var line := text.strip_edges()
	_input_line.text = ""
	if line == "":
		return
	_history.append(line)
	_hist_index = -1
	_append("[color=#ffffff]> " + line + "[/color]")
	exec(line)


func _exec(line: String) -> void:
	_append("[color=#8c8c8c]> " + line + "[/color]")
	exec(line)


func exec(line: String) -> void:
	var args := _split(line)
	if args.empty():
		return
	var cmd := String(args[0]).to_lower()
	var rest: Array = args.slice(1, args.size())
	match cmd:
		"help":
			_help(rest)
		"clear":
			_lines.clear()
			if _out != null:
				_out.clear()
		"echo":
			_print_system(_join(rest, " "))
		"stats":
			_stats()
		"version":
			_print_ok("Avebox v1.0.7 alpha · Godot %s" % Engine.get_version_info().get("string", "3.6"))
		"map", "changemap":
			_cmd_map(rest)
		"maps":
			for m in Settings.MAPS:
				_print_system("%-14s %s%s" % [String(m["id"]), String(m["name"]),
						"  [custom]" if bool(m.get("custom", false)) else ""])
		"reload":
			_reload_game()
		"time":
			_cmd_time(rest)
		"timescale":
			if rest.empty():
				_print_system("timescale = %.2f" % float(Engine.time_scale))
			else:
				Settings.set_timescale(float(rest[0]))
				_print_ok("timescale = %.2f" % float(Engine.time_scale))
		"fog":
			if rest.empty():
				_print_system("fog = %s" % str(bool(Settings.data.get("fog", true))))
			else:
				Settings.data["fog"] = _truthy(String(rest[0]))
				Settings.apply_fog()
				_print_ok("fog = %s" % str(bool(Settings.data["fog"])))
		"gravity":
			if rest.empty():
				_print_system("gravity = %.1f" % float(Settings.data.get("gravity", 26.0)))
			else:
				Settings.set_gravity(float(rest[0]))
				_print_ok("gravity = %.1f" % float(Settings.data["gravity"]))
		"preset":
			_cmd_preset(rest)
		"lod":
			_cmd_lod(rest)
		"fov":
			_cmd_fov(rest)
		"sens":
			if rest.empty():
				_print_system("sens = %.4f" % float(Settings.data.get("sensitivity", 0.0055)))
			else:
				Settings.data["sensitivity"] = clamp(float(rest[0]), 0.0005, 0.05)
				var p = _player()
				if p != null:
					p.mouse_sensitivity = float(Settings.data["sensitivity"])
				_print_ok("sens = %.4f" % float(Settings.data["sensitivity"]))
		"third":
			var p2 = _player()
			if p2 != null:
				var on = not p2.third_person
				if not rest.empty():
					on = _truthy(String(rest[0]))
				p2.set_third_person(on)
				_print_ok("third person = %s" % str(on))
		"hidehud":
			_cmd_hud()
		"noclip":
			var p3 = _player()
			if p3 != null:
				p3.set_noclip(not p3.is_noclip())
				_print_ok("noclip = %s" % str(p3.is_noclip()))
		"god":
			var p4 = _player()
			if p4 != null:
				var on2 = not p4.is_god()
				if not rest.empty():
					on2 = _truthy(String(rest[0]))
				p4.set_god(on2)
				_print_ok("god = %s" % str(p4.is_god()))
		"heal":
			var p5 = _player()
			if p5 != null:
				var amount := float(rest[0]) if not rest.empty() else 100.0
				p5.heal(amount)
				_print_ok("hp = %.0f" % p5.health_points())
		"ammo", "giveammo", "refill":
			var p5a = _player()
			if p5a != null and p5a.has_method("refill_ammo"):
				p5a.refill_ammo()
				_print_ok("ammo refilled")
		"bhop", "autobhop":
			var p5b = _player()
			if p5b != null:
				var onb = not bool(p5b.get("auto_bhop"))
				if not rest.empty():
					onb = _truthy(String(rest[0]))
				p5b.set("auto_bhop", onb)
				_print_ok("auto-bhop = %s (зажми пробел)" % str(onb))
		"speed", "movespeed":
			var p5c = _player()
			if p5c == null:
				pass
			elif rest.empty():
				_print_system("speed = %.2f" % float(p5c.get("move_speed")))
			else:
				p5c.set("move_speed", clamp(float(rest[0]), 1.0, 80.0))
				_print_ok("speed = %.2f" % float(p5c.get("move_speed")))
		"airaccel":
			var p5d = _player()
			if p5d == null:
				pass
			elif rest.empty():
				_print_system("air_accel = %.2f" % float(p5d.get("air_accel")))
			else:
				p5d.set("air_accel", clamp(float(rest[0]), 1.0, 2000.0))
				_print_ok("air_accel = %.2f" % float(p5d.get("air_accel")))
		"impulse", "pushall":
			var wimp = _world()
			if wimp != null:
				var force := float(rest[0]) if not rest.empty() else 18.0
				for pr in wimp._props:
					if is_instance_valid(pr) and pr is RigidBody and pr.has_method("push"):
						var dir := Vector3(randf() * 2.0 - 1.0, 1.2 + randf(), randf() * 2.0 - 1.0).normalized()
						pr.sleeping = false
						pr.push(dir, force)
				_print_ok("impulse applied")
		"kill":
			var p6 = _player()
			if p6 != null:
				p6.kill_player()
				_print_ok("killed")
		"respawn":
			var p7 = _player()
			if p7 != null:
				p7.respawn()
				_print_ok("respawned")
		"tp":
			_cmd_tp(rest)
		"spawn":
			_cmd_spawn(rest)
		"props":
			for d in Settings.PROPS:
				_print_system("%-14s %s" % [String(d["id"]), String(d["name"])])
		"clearprops":
			var w = _world()
			if w != null:
				w.clear_props()
				_print_ok("props cleared")
		"freeze":
			var w2 = _world()
			if w2 != null:
				w2.freeze_props()
				_print_ok("frozen")
		"unfreeze":
			var w3 = _world()
			if w3 != null:
				w3.unfreeze_props()
				_print_ok("unfrozen")
		"savebuild":
			var w4 = _world()
			if w4 != null:
				_print_ok("saved" if w4.save_build() else "save failed")
		"loadbuild":
			var w5 = _world()
			if w5 != null:
				_print_ok("loaded" if w5.load_build() else "load failed")
		"nick":
			if not rest.empty():
				Settings.data["nick"] = _join(rest, " ")
				Settings.save_cfg()
				var p8 = _player()
				if p8 != null:
					p8.set_nickname(String(Settings.data["nick"]))
				if Net.is_online():
					Net.request_register()
				_print_ok("nick = " + Settings.player_nick())
		"host":
			var port := int(rest[0]) if not rest.empty() else Net.default_port()
			if Net.host(port, Settings.map_id(), Settings.player_nick()):
				_print_ok("hosting on %d" % port)
			else:
				_print_err("host failed")
		"join":
			if rest.empty():
				_print_err("join <ip> [port]")
			else:
				var port2 := int(rest[1]) if rest.size() > 1 else Net.default_port()
				_print_ok("connecting…" if Net.join(String(rest[0]), port2) else "join failed")
		"disconnect":
			Net.disconnect_peer()
			_print_ok("disconnected")
		"status":
			_print_system("net: %s · map: %s · players: %d" % [
					Net.status_text(), Settings.map_id(), Net.player_count()])
		"say":
			var w8 = _world()
			if w8 != null and w8.has_method("chat_send"):
				w8.chat_send(_join(rest, " "))
		"bind":
			_cmd_bind(rest)
		"unbind":
			_cmd_unbind(rest)
		"binds":
			_list_binds()
		"unbindall":
			Settings.data["binds"] = {}
			Settings.save_cfg()
			_print_ok("all binds cleared")
		"editor":
			_open_editor()
		"menu":
			_to_menu()
		"quit", "exit":
			Settings.save_cfg()
			get_tree().quit()
		_:
			_print_err("неизвестная команда: %s (help)" % cmd)


# ---------------------------------------------------------------- command impls

func _help(rest: Array) -> void:
	if not rest.empty():
		var key := String(rest[0]).to_lower()
		_print_system(String(COMMANDS.get(key, "нет такой команды")))
		return
	for k in COMMANDS.keys():
		_print_system(String(COMMANDS[k]))


func _stats() -> void:
	var fps := Performance.get_monitor(Performance.TIME_FPS)
	var draws := Performance.get_monitor(Performance.RENDER_DRAW_CALLS_IN_FRAME)
	var objs := Performance.get_monitor(Performance.RENDER_OBJECTS_IN_FRAME)
	var prim := Performance.get_monitor(Performance.RENDER_VERTICES_IN_FRAME)
	var w = _world()
	var props = w.prop_count() if w != null and w.has_method("prop_count") else 0
	_print_system("fps %.0f · draws %d · objects %d · primitives %d · props %d" % [
			fps, draws, objs, prim, props])


func _cmd_map(rest: Array) -> void:
	if rest.empty():
		_print_system("map = %s (%s)" % [Settings.map_id(), Settings.map_name()])
		return
	var id := String(rest[0])
	if Settings.map_index_by_id(id) < 0:
		_print_err("нет карты " + id)
		return
	Settings.set_map(id)
	Settings.save_cfg()
	_reload_game()


func _cmd_time(rest: Array) -> void:
	if rest.empty():
		_print_system("time = %.1f" % Settings.time_of_day())
		return
	var key := String(rest[0]).to_upper()
	if Settings.TIME_PRESETS.has(key):
		Settings.tween_time_of_day(float(Settings.TIME_PRESETS[key]), 1.6)
		_print_ok("%s (%.1f)" % [key, float(Settings.TIME_PRESETS[key])])
		return
	var h := float(rest[0])
	Settings.tween_time_of_day(h, 1.2)
	_print_ok("time -> %.1f" % h)


func _cmd_preset(rest: Array) -> void:
	if rest.empty():
		_print_system("preset = " + String(Settings.PRESET_LABELS[int(Settings.data.get("preset", 0))]))
		return
	var arg := String(rest[0]).to_upper()
	var map := {
		"УЛЬТРА": Settings.PRESET_ULTRA,
		"ULTRA": Settings.PRESET_ULTRA,
		"ВЫСОКИЙ": Settings.PRESET_HIGH,
		"HIGH": Settings.PRESET_HIGH,
		"СРЕДНИЙ": Settings.PRESET_MEDIUM,
		"MEDIUM": Settings.PRESET_MEDIUM,
		"НИЗКИЙ": Settings.PRESET_LOW,
		"LOW": Settings.PRESET_LOW,
		"ПИКСЕЛЬ": Settings.PRESET_PIXEL,
		"PIXEL": Settings.PRESET_PIXEL,
		"POTATO": Settings.PRESET_POTATO,
		"КАРТОШКА": Settings.PRESET_POTATO,
	}
	var id: int = int(map.get(arg, -1)) if map.has(arg) else int(arg)
	if id < 0 or id >= Settings.PRESET_LABELS.size():
		_print_err("preset: ультра|высокий|средний|низкий|пиксель|potato")
		return
	Settings.apply_preset(id)
	_print_ok("preset = " + String(Settings.PRESET_LABELS[id]))


func _cmd_lod(rest: Array) -> void:
	if rest.empty():
		_print_system("lod = %s, dist = %.0f" % [
				str(Settings.lod_enabled()), Settings.lod_distance()])
		return
	Settings.set_lod(_truthy(String(rest[0])), float(rest[1]) if rest.size() > 1 else -1.0)
	_print_ok("lod = %s, dist = %.0f" % [str(Settings.lod_enabled()), Settings.lod_distance()])


func _cmd_fov(rest: Array) -> void:
	if rest.empty():
		_print_system("fov = %.0f" % float(Settings.data.get("fov", 100.0)))
		return
	Settings.data["fov"] = clamp(float(rest[0]), 40.0, 135.0)
	var p = _player()
	if p != null:
		p.set_base_fov(float(Settings.data["fov"]))
	_print_ok("fov = %.0f" % float(Settings.data["fov"]))


func _cmd_hud() -> void:
	var w = _world()
	if w == null or w.hud == null:
		_print_err("нет HUD")
		return
	w.hud.visible = not w.hud.visible
	_print_ok("hud = %s" % str(w.hud.visible))


func _cmd_tp(rest: Array) -> void:
	var p = _player()
	if p == null:
		_print_err("только в игре")
		return
	if rest.size() >= 3:
		p.teleport_to(Vector3(float(rest[0]), float(rest[1]), float(rest[2])))
	elif not rest.empty():
		var d := Settings.map_def(String(rest[0]))
		p.teleport_to(d.get("spawn", Settings.map_spawn()))
	else:
		_print_err("tp <x> <y> <z> | tp <map>")
		return
	_print_ok("teleported")


func _cmd_spawn(rest: Array) -> void:
	var w = _world()
	if w == null:
		_print_err("только в игре")
		return
	if rest.empty():
		_print_err("spawn <prop> [count]")
		return
	var def = w.find_prop_def(String(rest[0]))
	if def.empty():
		_print_err("нет предмета " + String(rest[0]))
		return
	var n := int(rest[1]) if rest.size() > 1 else 1
	for i in range(clamp(n, 1, 32)):
		var at: Vector3 = w.spawn_point_in_front() + Vector3(randf() * 0.6 - 0.3, i * 0.4, randf() * 0.6 - 0.3)
		w.spawn_prop_def(def, at, false)
	_print_ok("spawned %d x %s" % [n, String(rest[0])])


func _cmd_bind(rest: Array) -> void:
	if rest.size() < 2:
		_print_err("bind <клавиша> <команда>")
		return
	var sc := _key_scancode(String(rest[0]))
	if sc == 0:
		_print_err("неизвестная клавиша: " + String(rest[0]))
		return
	var cmd := _join(rest.slice(1, rest.size()), " ")
	if not (Settings.data.get("binds") is Dictionary):
		Settings.data["binds"] = {}
	Settings.data["binds"][str(sc)] = cmd
	Settings.save_cfg()
	_print_ok("bind %s = %s" % [OS.get_scancode_string(sc), cmd])


func _cmd_unbind(rest: Array) -> void:
	if rest.empty():
		_print_err("unbind <клавиша>")
		return
	var sc := _key_scancode(String(rest[0]))
	var binds: Dictionary = Settings.data.get("binds", {})
	binds.erase(str(sc))
	Settings.data["binds"] = binds
	Settings.save_cfg()
	_print_ok("unbound " + String(rest[0]))


func _list_binds() -> void:
	var binds: Dictionary = Settings.data.get("binds", {})
	if binds.empty():
		_print_system("биндов нет. пример: bind m noclip")
		return
	for k in binds.keys():
		_print_system("%-10s %s" % [OS.get_scancode_string(int(k)), String(binds[k])])


func _open_editor() -> void:
	Settings.ui_open = false
	get_tree().paused = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	get_tree().change_scene("res://scenes/MapEditor.tscn")


func _to_menu() -> void:
	Settings.ui_open = false
	get_tree().paused = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	get_tree().change_scene("res://scenes/Menu.tscn")


func _reload_game() -> void:
	Settings.ui_open = false
	get_tree().paused = false
	get_tree().change_scene(Settings.GAME_SCENE)


# ---------------------------------------------------------------- helpers

func _world():
	var w = Settings.game_node
	if w != null and is_instance_valid(w):
		return w
	return null


func _player():
	var w = _world()
	if w != null and w.has_method("player"):
		return w.player()
	return null


func _join(parts: Array, sep: String) -> String:
	var out := ""
	for i in range(parts.size()):
		if i > 0:
			out += sep
		out += String(parts[i])
	return out


func _split(line: String) -> Array:
	var out: Array = []
	var cur := ""
	var quote := false
	for i in range(line.length()):
		var c := line.substr(i, 1)
		if c == "\"":
			quote = not quote
		elif c == " " and not quote:
			if cur != "":
				out.append(cur)
				cur = ""
		else:
			cur += c
	if cur != "":
		out.append(cur)
	return out


func _truthy(v: String) -> bool:
	var s := v.to_lower()
	return s == "1" or s == "on" or s == "true" or s == "yes" or s == "да" \
			or s == "вкл" or s == "включить"


func _key_scancode(name: String) -> int:
	var s := name.strip_edges()
	if s.length() == 1:
		var c := s.to_upper()
		if c >= "A" and c <= "Z":
			return OS.find_scancode_from_string(c)
		if c >= "0" and c <= "9":
			return OS.find_scancode_from_string(c)
	var known := {
		"space": KEY_SPACE, "пробел": KEY_SPACE,
		"tab": KEY_TAB, "escape": KEY_ESCAPE, "esc": KEY_ESCAPE,
		"enter": KEY_ENTER, "shift": KEY_SHIFT, "ctrl": KEY_CONTROL,
		"alt": KEY_ALT, "f1": KEY_F1, "f2": KEY_F2, "f3": KEY_F3,
		"f4": KEY_F4, "f5": KEY_F5, "f6": KEY_F6, "f7": KEY_F7,
		"f8": KEY_F8, "f9": KEY_F9, "f10": KEY_F10, "f11": KEY_F11,
		"f12": KEY_F12, "quoteleft": KEY_QUOTELEFT, "tilde": KEY_QUOTELEFT,
	}
	var low := s.to_lower()
	if known.has(low):
		return int(known[low])
	if s.begins_with("mb"):
		return 0
	return OS.find_scancode_from_string(s)
