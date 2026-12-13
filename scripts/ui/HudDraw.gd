extends Control
# Procedural HUD drawing.

const Ui := preload("res://scripts/ui/UiKit.gd")

var hud: Node = null
var _t := 0.0
var _fonts := {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_margins_preset(Control.PRESET_WIDE)


func _process(delta: float) -> void:
	_t += delta
	update()


func _draw() -> void:
	if hud == null:
		return
	var p = hud.player
	var s := _scale()
	if p != null and p.has_method("health_points") and not p.is_dead():
		_draw_crosshair(s)
		_draw_health(p, s)
		_draw_weapon(p, s)
		_draw_dashes(p, s)
		_draw_speed(p, s)
		_draw_hint(p, s)
	elif p != null and p.is_dead():
		_draw_death(p, s)
	_draw_chat(s)
	_draw_toast(s)
	if hud.damage_flash > 0.001:
		draw_rect(Rect2(Vector2.ZERO, rect_size),
			Color(0.62, 0.03, 0.05, hud.damage_flash * 0.28), true)
	var hp := 100.0
	if p != null and p.has_method("health_points"):
		hp = p.health_points()
	if p != null and not p.is_dead() and hp < 35.0:
		var a := (1.0 - hp / 35.0) * 0.22
		draw_rect(Rect2(Vector2.ZERO, rect_size), Color(0.45, 0.02, 0.03, a), true)


func _f(size: int) -> Font:
	var k := "m%d" % size
	if not _fonts.has(k):
		_fonts[k] = Ui.mono_font(size)
	return _fonts[k]


func _ft(size: int) -> Font:
	var k := "t%d" % size
	if not _fonts.has(k):
		_fonts[k] = Ui.title_font(size)
	return _fonts[k]


func _scale() -> float:
	return clamp(min(rect_size.x / 1280.0, rect_size.y / 720.0), 0.72, 2.4)


func _draw_crosshair(s: float) -> void:
	var c := rect_size * 0.5
	var gap := 5.0 * s
	var ln := 8.0 * s
	draw_circle(c, 2.0 * s, Color(1, 1, 1, 0.92))
	draw_line(c + Vector2(gap, 0), c + Vector2(gap + ln, 0), Color(1, 1, 1, 0.65), 1.5 * s)
	draw_line(c - Vector2(gap, 0), c - Vector2(gap + ln, 0), Color(1, 1, 1, 0.65), 1.5 * s)
	draw_line(c + Vector2(0, gap), c + Vector2(0, gap + ln), Color(1, 1, 1, 0.65), 1.5 * s)
	draw_line(c - Vector2(0, gap), c - Vector2(0, gap + ln), Color(1, 1, 1, 0.65), 1.5 * s)
	draw_circle(c, 1.2 * s, Color(0, 0, 0, 0.55))


func _draw_health(p, s: float) -> void:
	var base := Vector2(44 * s, rect_size.y - 62 * s)
	var w := 250.0 * s
	var h := 12.0 * s
	var hp: float = p.health_points()
	var mx: float = max(p.max_health_points(), 1.0)
	var k := clamp(hp / mx, 0.0, 1.0)
	draw_rect(Rect2(base, Vector2(w, h)), Color(0, 0, 0, 0.42), true)
	var col := Color(0.92, 0.95, 1.0) if k > 0.35 else Color(0.94, 0.28, 0.22)
	draw_rect(Rect2(base, Vector2(w * k, h)), col, true)
	draw_rect(Rect2(base, Vector2(w, h)), Color(1, 1, 1, 0.10), false, 1.0)
	var f := _f(int(26 * s))
	draw_string(f, base + Vector2(0, -6 * s), "%d" % int(hp), Color(0.94, 0.96, 1.0))
	draw_string(_f(int(10 * s)), base + Vector2(46 * s, -7 * s), "HP",
		Color(0.62, 0.66, 0.74))


func _draw_dashes(p, s: float) -> void:
	var left: int = p.dashes_left()
	var cap: int = max(p.dash_capacity(), 1)
	var base := Vector2(44 * s, rect_size.y - 38 * s)
	for i in range(cap):
		var on := i < left
		draw_rect(Rect2(base + Vector2(i * 13 * s, 0), Vector2(9 * s, 5 * s)),
			Color(0.95, 0.70, 0.32, 0.95) if on else Color(1, 1, 1, 0.14), true)


func _draw_weapon(p, s: float) -> void:
	var name: String = p.weapon_name()
	var ammo: String = p.ammo_text()
	var right := rect_size.x - 44 * s
	var f := _f(int(16 * s))
	var fw := f.get_string_size(name).x
	draw_string(f, Vector2(right - fw, rect_size.y - 38 * s), name, Color(0.92, 0.95, 1.0))
	if ammo != "":
		var fa := _f(int(24 * s))
		var aw := fa.get_string_size(ammo).x
		draw_string(fa, Vector2(right - aw, rect_size.y - 66 * s), ammo,
			Color(0.95, 0.70, 0.32) if not p.is_reloading() else Color(0.62, 0.66, 0.74))
	if p.is_reloading():
		var f2 := _f(int(11 * s))
		var txt := "ПЕРЕЗАРЯДКА"
		draw_string(f2, Vector2(right - f2.get_string_size(txt).x, rect_size.y - 86 * s), txt,
			Color(0.95, 0.70, 0.32, 0.8))


func _draw_speed(p, s: float) -> void:
	if p == null or not p.has_method("horizontal_speed"):
		return
	var spd := int(round(p.horizontal_speed() * 10.0))
	var txt := "%d u/s" % spd
	var f := _f(int(15 * s))
	var w := f.get_string_size(txt).x
	var pos := Vector2((rect_size.x - w) * 0.5, rect_size.y - 34 * s)
	draw_string(f, pos, txt, Color(0.95, 0.95, 0.98, 0.9))
	var sub := "BHOP: держи ПРОБЕЛ + стрейф"
	if p.has_method("is_noclip") and p.is_noclip():
		sub = "NOCLIP"
	elif p.has_method("is_fly") and p.is_fly():
		sub = "FLY"
	var f2 := _f(int(9 * s))
	var w2 := f2.get_string_size(sub).x
	draw_string(f2, Vector2((rect_size.x - w2) * 0.5, rect_size.y - 18 * s), sub,
		Color(0.70, 0.76, 0.86, 0.55))


func _draw_hint(p, s: float) -> void:
	var hint: String = p.weapon_hint()
	if hint == "":
		return
	var f := _f(int(11 * s))
	var w := f.get_string_size(hint).x
	var pos := Vector2((rect_size.x - w) * 0.5, rect_size.y - 114 * s)
	draw_string(f, pos, hint, Color(0.82, 0.86, 0.94, 0.72))


func _draw_death(p, s: float) -> void:
	draw_rect(Rect2(Vector2.ZERO, rect_size), Color(0.04, 0.01, 0.015, 0.52), true)
	var f := _ft(int(46 * s))
	var txt := "ВЫ ПОГИБЛИ"
	var w := f.get_string_size(txt).x
	draw_string(f, Vector2((rect_size.x - w) * 0.5, rect_size.y * 0.46), txt,
		Color(0.94, 0.32, 0.28))
	var f2 := _f(int(13 * s))
	var sub := "возрождение…"
	var w2 := f2.get_string_size(sub).x
	draw_string(f2, Vector2((rect_size.x - w2) * 0.5, rect_size.y * 0.46 + 34 * s), sub,
		Color(0.72, 0.76, 0.84))


func _draw_chat(s: float) -> void:
	if hud.chat_lines.empty():
		return
	var f := _f(int(12 * s))
	var y := 26.0 * s
	for e in hud.chat_lines:
		var a: float = clamp(float(e.get("t", 0.0)) / 1.2, 0.0, 1.0)
		var line := "%s: %s" % [String(e.get("nick", "?")), String(e.get("text", ""))]
		draw_string(f, Vector2(22 * s, y), line, Color(0.90, 0.93, 0.98, a))
		y += 17.0 * s


func _draw_toast(s: float) -> void:
	if hud.toast_t <= 0.0 or hud.toast_text == "":
		return
	var a: float = clamp(hud.toast_t / 0.5, 0.0, 1.0)
	var f := _f(int(14 * s))
	var txt: String = hud.toast_text
	var w := f.get_string_size(txt).x
	var pos := Vector2((rect_size.x - w) * 0.5, 64 * s)
	draw_rect(Rect2(pos + Vector2(-14 * s, -22 * s), Vector2(w + 28 * s, 32 * s)),
		Color(0.02, 0.025, 0.04, 0.68 * a), true)
	draw_string(f, pos, txt, Color(0.95, 0.70, 0.32, a))
