extends Control
# Phone UI rendered inside a 300x600 viewport.
#
# Everything is drawn procedurally: status bar, home grid and seven apps
# (flashlight, camera, players, gallery, chat, info, music placeholder). The
# cursor is drawn by the UI itself because the 3D phone does not use the OS
# pointer. Sizes are in phone pixels, independent of the window resolution.

const W := 300.0
const H := 600.0

const BG := Color(0.043, 0.050, 0.072)
const BG_2 := Color(0.082, 0.096, 0.130)
const PANEL := Color(0.115, 0.132, 0.172)
const FG := Color(0.93, 0.95, 1.0)
const DIM := Color(0.60, 0.65, 0.74)
const ACCENT := Color(0.95, 0.70, 0.32)
const ACCENT_2 := Color(0.36, 0.76, 1.0)
const GREEN := Color(0.38, 0.85, 0.48)
const WARN := Color(1.0, 0.73, 0.32)
const RED := Color(1.0, 0.42, 0.40)

const APPS := [
	{"id": "flash", "name": "Фонарик", "col": Color(0.96, 0.80, 0.30)},
	{"id": "camera", "name": "Камера", "col": Color(0.32, 0.56, 0.95)},
	{"id": "players", "name": "Игроки", "col": Color(0.36, 0.80, 0.48)},
	{"id": "gallery", "name": "Галерея", "col": Color(0.78, 0.46, 0.86)},
	{"id": "chat", "name": "Сообщения", "col": Color(0.40, 0.80, 0.86)},
	{"id": "info", "name": "Инфо", "col": Color(0.62, 0.66, 0.76)},
	{"id": "music", "name": "Музыка", "col": Color(0.38, 0.40, 0.48)},
]

var phone: Node = null
var app := "home"
var cursor := Vector2(150, 300)
var visible_hint := false

var _t := 0.0
var _toast := ""
var _toast_t := 0.0
var _chat_text := ""
var _view_photo := ""
var _fonts := {}
var _pressed_flash := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_fonts()


func _build_fonts() -> void:
	for size in [10, 12, 14, 18, 22, 30]:
		var f := DynamicFont.new()
		var data := DynamicFontData.new()
		data.font_path = "res://assets/fonts/JetBrainsMono.ttf"
		f.font_data = data
		f.size = size
		f.use_filter = true
		_fonts[size] = f
		_fonts[str(size)] = f
	var title := DynamicFont.new()
	var td := DynamicFontData.new()
	td.font_path = "res://assets/fonts/Inter-Black.ttf"
	title.font_data = td
	title.size = 24
	title.use_filter = true
	_fonts["title"] = title


func _process(delta: float) -> void:
	_t += delta
	if _toast_t > 0.0:
		_toast_t -= delta
	update()


func toast(text: String) -> void:
	_toast = text
	_toast_t = 2.2


func open_home() -> void:
	app = "home"
	_view_photo = ""


func is_typing() -> bool:
	return app == "chat"


# ---------------------------------------------------------------- input

func press() -> void:
	if phone == null:
		return
	if app == "home":
		var rects := _icon_rects()
		for i in range(rects.size()):
			var r: Rect2 = rects[i]
			if r.has_point(cursor):
				app = String(APPS[i]["id"])
				_view_photo = ""
				_pressed_flash = false
				if app == "music":
					toast("Аудио в этой сборке отключено")
				return
		return

	if _back_rect().has_point(cursor):
		app = "home"
		_view_photo = ""
		return

	match app:
		"flash":
			phone.toggle_flashlight()
		"camera":
			if _shot_rect().has_point(cursor):
				var path: String = phone.take_photo()
				toast("Снимок сохранён" if path != "" else "Не удалось снять")
		"gallery":
			_gallery_press()
		"chat":
			if _send_rect().has_point(cursor) and _chat_text.strip_edges() != "":
				phone.send_chat(_chat_text.strip_edges())
				_chat_text = ""
				toast("Отправлено")
		"music":
			toast("Аудио в этой сборке отключено")


func handle_key(event: InputEventKey) -> void:
	if app != "chat" or not event.pressed or event.echo:
		return
	if event.scancode == KEY_BACKSPACE:
		_chat_text = _chat_text.substr(0, max(_chat_text.length() - 1, 0))
	elif event.scancode == KEY_ENTER or event.scancode == KEY_KP_ENTER:
		if phone != null and _chat_text.strip_edges() != "":
			phone.send_chat(_chat_text.strip_edges())
			_chat_text = ""
			toast("Отправлено")
	elif event.unicode >= 32 and event.unicode < 127:
		if _chat_text.length() < 80:
			_chat_text += char(event.unicode)


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	draw_rect(Rect2(0, 0, W, H), BG, true)
	_draw_status()
	if app == "home":
		_draw_home()
	else:
		_draw_header()
		match app:
			"flash": _draw_flash()
			"camera": _draw_camera()
			"players": _draw_players()
			"gallery": _draw_gallery()
			"chat": _draw_chat()
			"info": _draw_info()
			"music": _draw_music()
	_draw_toast()
	_draw_cursor()


func _draw_status() -> void:
	draw_rect(Rect2(0, 0, W, 28), Color(0.02, 0.025, 0.04), true)
	var tm := OS.get_datetime()
	_text(12, "12", "%02d:%02d" % [int(tm["hour"]), int(tm["minute"])], 19, DIM)
	var online: bool = phone != null and Net.is_online()
	var label := "LTE" if online else "локально"
	_text(W - 12 - _text_width(label, "12"), "12", label, 19,
			GREEN if online else DIM)
	draw_rect(Rect2(W - 56, 9, 22, 11), Color(0.25, 0.28, 0.34), false, 1.0)
	draw_rect(Rect2(W - 55, 10, 17, 9), GREEN, true)
	draw_rect(Rect2(W - 33, 12, 2, 5), DIM, true)


func _draw_home() -> void:
	_text(16, "title", "AVEBOX", 56, FG)
	_text(16, "10", "phone os  ·  v1.0", 72, DIM)
	var rects := _icon_rects()
	for i in range(rects.size()):
		var r: Rect2 = rects[i]
		var disabled: bool = String(APPS[i]["id"]) == "music"
		draw_rect(r, PANEL if not disabled else Color(0.06, 0.07, 0.09), true)
		var icon := Rect2(r.position.x + (r.size.x - 42) * 0.5, r.position.y + 14, 42, 42)
		draw_rect(icon, APPS[i]["col"] if not disabled else Color(0.20, 0.22, 0.26), true)
		# A tiny glyph in the icon centre.
		var c := icon.position + icon.size * 0.5
		draw_circle(c, 8.0, Color(0, 0, 0, 0.35))
		var nm := String(APPS[i]["name"])
		var tw := _text_width(nm, "10")
		_text(r.position.x + (r.size.x - tw) * 0.5, "10", nm,
				r.position.y + 78, FG if not disabled else DIM)
	draw_rect(Rect2(16, H - 42, W - 32, 1), Color(1, 1, 1, 0.08), true)
	_text(16, "10", "ПКМ — поднять  ·  ЛКМ — нажать", H - 18, DIM)


func _draw_header() -> void:
	draw_rect(Rect2(0, 28, W, 42), BG_2, true)
	_text(14, "18", _app_title(), 58, FG)
	var r := _back_rect()
	draw_rect(r, Color(1, 1, 1, 0.07), true)
	_text(r.position.x + 9, "14", "‹", r.position.y + 21, FG)


func _draw_flash() -> void:
	var on: bool = phone != null and phone.flashlight_on()
	var c := Vector2(W * 0.5, 250.0)
	draw_circle(c, 76.0, Color(1.0, 0.88, 0.55, 0.10 if on else 0.03))
	draw_circle(c, 62.0, WARN if on else Color(0.20, 0.23, 0.29))
	draw_circle(c, 44.0, BG if on else Color(0.09, 0.10, 0.13))
	_center("30", c.y + 10, "ON" if on else "OFF", Color(0.04, 0.04, 0.05) if on else FG)
	_center("12", 352, "Нажми, чтобы переключить", DIM)
	_center("10", 372, "освещает всё перед игроком", DIM)


func _draw_camera() -> void:
	var frame := Rect2(20, 84, W - 40, 330)
	draw_rect(frame, Color(0, 0, 0, 0.55), true)
	draw_rect(frame, Color(1, 1, 1, 0.18), false, 1.0)
	draw_line(frame.position + Vector2(1, 1), frame.position + Vector2(24, 1), FG, 2.0)
	draw_line(frame.position + Vector2(1, 1), frame.position + Vector2(1, 24), FG, 2.0)
	draw_line(frame.position + Vector2(frame.size.x - 1, 1),
			frame.position + Vector2(frame.size.x - 25, 1), FG, 2.0)
	draw_line(frame.position + Vector2(frame.size.x - 1, 1),
			frame.position + Vector2(frame.size.x - 1, 25), FG, 2.0)
	_center("12", frame.end.y + 26, "кадр сохраняется в user://photos", DIM)
	var b := _shot_rect()
	draw_rect(b, ACCENT, true)
	_center_in(b, "18", "СНЯТЬ", Color(0.05, 0.05, 0.05))


func _draw_players() -> void:
	var list: Array = phone.players() if phone != null else []
	_text(16, "12", "В мире: %d" % list.size(), 92, DIM)
	var y := 108.0
	if list.empty():
		_center("12", 160, "никого нет", DIM)
		return
	for p in list:
		if y > H - 64:
			break
		var row := Rect2(12, y, W - 24, 46)
		draw_rect(row, PANEL, true)
		var nm := str(p.get("name", "?"))
		_text(22, "12", _ellipsis(nm, 24), y + 28,
				ACCENT if bool(p.get("local", false)) else FG)
		var hp := float(p.get("hp", 100.0))
		var hp_text := "%d HP" % int(hp)
		var hc := GREEN if hp > 50.0 else (WARN if hp > 20.0 else RED)
		_text(W - 22 - _text_width(hp_text, "12"), "12", hp_text, y + 28, hc)
		draw_rect(Rect2(22, y + 34, (W - 44) * clamp(hp / 100.0, 0.0, 1.0), 3), hc, true)
		y += 54.0


func _draw_gallery() -> void:
	if _view_photo != "":
		var tex: Texture = phone.photo_texture(_view_photo) if phone != null else null
		if tex != null:
			var avail := Vector2(W - 32, H - 160)
			var size := _fit(tex.get_size(), avail)
			var pos := Vector2(16, 84) + (avail - size) * 0.5
			draw_texture_rect(tex, Rect2(pos, size), false)
		_center("12", H - 48, "‹ назад", DIM)
		return
	var paths: Array = phone.photo_paths() if phone != null else []
	if paths.empty():
		_center("12", 200, "снимков пока нет", DIM)
		_center("10", 222, "открой камеру и нажми СНЯТЬ", DIM)
		return
	var cols := 3
	var cell := (W - 32.0) / float(cols)
	for i in range(paths.size()):
		var cx := 16.0 + float(i % cols) * cell
		var cy := 84.0 + float(i / cols) * cell
		if cy > H - 70:
			break
		var r := Rect2(cx + 3, cy + 3, cell - 6, cell - 6)
		draw_rect(r, Color(0, 0, 0, 0.4), true)
		var tex: Texture = phone.photo_texture(paths[i])
		if tex != null:
			var s := _fit(tex.get_size(), r.size - Vector2(6, 6))
			var pos := r.position + (r.size - s) * 0.5
			draw_texture_rect(tex, Rect2(pos, s), false)


func _draw_chat() -> void:
	var entries: Array = phone.chat_log() if phone != null else []
	var y := 92.0
	var start := int(max(entries.size() - 13, 0))
	for i in range(start, entries.size()):
		var m = entries[i]
		var line := "%s: %s" % [str(m.get("nick", "?")), str(m.get("text", ""))]
		_text(14, "10", _ellipsis(line, 38), y, FG)
		y += 17.0
	var ir := _input_rect()
	draw_rect(ir, Color(0, 0, 0, 0.45), true)
	draw_rect(ir, Color(1, 1, 1, 0.18), false, 1.0)
	var caret := "_" if int(_t * 2.0) % 2 == 0 else ""
	_text(ir.position.x + 7, "12", _ellipsis(_chat_text + caret, 28), ir.position.y + 23, FG)
	var b := _send_rect()
	draw_rect(b, ACCENT_2, true)
	_center_in(b, "12", "ОТПР.", BG)


func _draw_info() -> void:
	var st: Dictionary = phone.stats() if phone != null else {}
	var rows := [
		["Время", str(st.get("time", "--:--"))],
		["Ник", str(st.get("nick", "?"))],
		["FPS", str(st.get("fps", 0))],
		["Сеть", "онлайн" if bool(st.get("online", false)) else "локально"],
		["Позиция", str(st.get("pos", "-"))],
		["Оружие", str(st.get("weapon", "-"))],
	]
	var y := 104.0
	for r in rows:
		_text(18, "12", str(r[0]), y, DIM)
		var v := str(r[1])
		_text(W - 18 - _text_width(v, "12"), "12", v, y, FG)
		draw_rect(Rect2(18, y + 12, W - 36, 1), Color(1, 1, 1, 0.06), true)
		y += 38.0
	_center("10", H - 36, "AVEBOX phone · no audio build", DIM)


func _draw_music() -> void:
	_center("18", 220, "НЕТ ТРЕКОВ", DIM)
	_center("10", 246, "аудио-подсистема в этой сборке отключена", DIM)


func _draw_toast() -> void:
	if _toast_t <= 0.0:
		return
	var a := clamp(_toast_t / 0.45, 0.0, 1.0)
	var tw := _text_width(_toast, "12")
	var r := Rect2((W - tw) * 0.5 - 14, H - 104, tw + 28, 34)
	draw_rect(r, Color(0.02, 0.02, 0.03, 0.86 * a), true)
	draw_rect(r, Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.65 * a), false, 1.0)
	_text(r.position.x + 14, "12", _toast, r.position.y + 23,
			Color(FG.r, FG.g, FG.b, a))


func _draw_cursor() -> void:
	draw_circle(cursor, 6.0, Color(0, 0, 0, 0.55))
	draw_circle(cursor, 3.2, Color(1, 1, 1, 0.96))


# ---------------------------------------------------------------- helpers

func _app_title() -> String:
	for a in APPS:
		if String(a["id"]) == app:
			return String(a["name"])
	return "AVEBOX"


func _text(x: float, size: String, text: String, y: float, color: Color) -> void:
	var f: Font = _fonts.get(size, _fonts.get(12))
	draw_string(f, Vector2(x, y), text, color)


func _text_width(text: String, size: String) -> float:
	var f: Font = _fonts.get(size, _fonts.get(12))
	return f.get_string_size(text).x


func _center(size: String, y: float, text: String, color: Color) -> void:
	_text((W - _text_width(text, size)) * 0.5, size, text, y, color)


func _center_in(r: Rect2, size: String, text: String, color: Color) -> void:
	var f: Font = _fonts.get(size, _fonts.get(12))
	var tw := f.get_string_size(text).x
	draw_string(f, Vector2(r.position.x + (r.size.x - tw) * 0.5,
			r.position.y + r.size.y * 0.5 + 6.0), text, color)


func _fit(src: Vector2, box: Vector2) -> Vector2:
	if src.x <= 0.0 or src.y <= 0.0:
		return box
	return src * min(box.x / src.x, box.y / src.y)


func _ellipsis(s: String, maxlen: int) -> String:
	if s.length() <= maxlen:
		return s
	return s.substr(0, max(1, maxlen - 1)) + "…"


func _icon_rects() -> Array:
	var out: Array = []
	var cols := 3
	var top := 104.0
	var cw := (W - 32.0) / float(cols)
	var ch := 100.0
	for i in range(APPS.size()):
		var cx := 16.0 + float(i % cols) * cw
		var cy := top + float(i / cols) * ch
		out.append(Rect2(cx + 4, cy, cw - 8, ch - 12))
	return out


func _back_rect() -> Rect2:
	return Rect2(12, 34, 30, 26)


func _shot_rect() -> Rect2:
	return Rect2(64, 452, W - 128, 42)


func _input_rect() -> Rect2:
	return Rect2(14, H - 104, W - 98, 34)


func _send_rect() -> Rect2:
	return Rect2(W - 76, H - 104, 62, 34)


func _gallery_press() -> void:
	if _view_photo != "":
		_view_photo = ""
		return
	var paths: Array = phone.photo_paths() if phone != null else []
	if paths.empty():
		return
	var cell := (W - 32.0) / 3.0
	var rp := cursor - Vector2(16, 84)
	if rp.x < 0.0 or rp.y < 0.0:
		return
	var ci := int(rp.x / cell)
	var ri := int(rp.y / cell)
	var idx := ri * 3 + ci
	if idx >= 0 and idx < paths.size():
		_view_photo = paths[idx]
