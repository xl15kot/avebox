extends Node
# Settings singleton: persistent configuration, video/window management,
# graphics presets, keybindings, the prop catalogue and the map catalogue.
#
# Rendering is intentionally split: the world owns its Viewport, light and
# Environment, while Settings only *describes* the desired quality. The world
# applies that description in apply_quality()/apply_postfx().

signal changed
signal skin_changed(id)

const PATH := "user://settings.cfg"
const GFX_VERSION := 2

const PRESET_CUSTOM := 0
const PRESET_CINEMATIC := 1
const PRESET_BALANCED := 2
const PRESET_PERFORMANCE := 3
const PRESET_PIXEL := 4
const PRESET_POTATO := 5
const PRESET_ULTRA := 6
# Compatibility names used by the classic menu layout.
const PRESET_HIGH := PRESET_CINEMATIC
const PRESET_MEDIUM := PRESET_BALANCED
const PRESET_LOW := PRESET_PERFORMANCE

const PRESET_LABELS := [
	"СВОЙ",
	"КИНЕМАТОГРАФ",
	"СБАЛАНСИРОВАННЫЙ",
	"ПРОИЗВОДИТЕЛЬНОСТЬ",
	"ПИКСЕЛЬ",
	"КАРТОШКА",
	"УЛЬТРА",
]

const CUSTOM_DIR := "user://custom_maps"
const TIME_PRESETS := {
	"РАССВЕТ": 5.5,
	"УТРО": 8.0,
	"ДЕНЬ": 13.0,
	"ЗАКАТ": 18.3,
	"СУМЕРКИ": 20.2,
	"НОЧЬ": 23.5,
}

# Single fixed player model.
const SKIN_DEFAULT := "player"
const PLAYER_MODEL := "res://assets/models/player.glb"
const PLAYER_VIEWBODY := "res://assets/models/player_viewbody.glb"
const PLAYER_VIEWMODEL := "res://assets/models/viewmodel.glb"
const SKINS := [
	{
		"id": "player",
		"name": "PLAYER",
		"body": PLAYER_MODEL,
		"viewbody": PLAYER_VIEWBODY,
		"viewmodel": PLAYER_VIEWMODEL,
	},
]

const SHADOW_OFF := 0
const SHADOW_DYNAMIC := 1
const SHADOW_STATIC := 2
const SHADOW_LABELS := ["Выключены", "Динамические", "Статические"]

# Fraction of the selected output resolution used by the 3D viewport.
const RENDER_SCALES := [1.0, 0.85, 0.7, 0.5, 0.375, 0.25]

const DISPLAY_WINDOW := 0
const DISPLAY_FULLSCREEN := 1
const DISPLAY_BORDERLESS := 2
const DISPLAY_LABELS := ["Окно", "Полный экран", "Без рамки"]

const STD_RES := [
	Vector2(1024, 576),
	Vector2(1152, 648),
	Vector2(1280, 720),
	Vector2(1366, 768),
	Vector2(1600, 900),
	Vector2(1920, 1080),
	Vector2(2560, 1440),
	Vector2(3840, 2160),
]

# World scene is shared by every map (MapBuilder picks geometry by map id).
const GAME_SCENE := "res://scenes/Game.tscn"

# Built-in maps are baked scenes under res://maps/. Custom maps live in
# user://custom_maps/*.json and are appended at runtime.
var MAPS := [
	{
		"id": "arena",
		"name": "АРЕНА",
		"desc": "Открытая арена для быстрых перестрелок и проверки оружия.",
		"spawn": Vector3(-0.2, 1.3, -0.2),
		"fog": Color(0.66, 0.67, 0.63, 1.0),
		"fog_dist": 190.0,
		"scene": "res://maps/arena.tscn",
	},
	{
		"id": "de_dust",
		"name": "DE_DUST",
		"desc": "Пыльный городской квартал с узкими проходами и крышами.",
		"spawn": Vector3(0.0, 1.4, 0.0),
		"fog": Color(0.80, 0.72, 0.56, 1.0),
		"fog_dist": 230.0,
		"scene": "res://maps/de_dust.tscn",
	},
	{
		"id": "sandbox",
		"name": "ПЕСОЧНИЦА",
		"desc": "Песочница: физика, ящики, техника и свободные эксперименты.",
		"spawn": Vector3(0.0, 1.2, 6.0),
		"fog": Color(0.60, 0.66, 0.73, 1.0),
		"fog_dist": 260.0,
		"scene": "res://maps/sandbox.tscn",
	},
	{
		"id": "logovo",
		"name": "ЛОГОВО КАРТОИ",
		"desc": "Тёмное лесное логово. Густой туман и атмосфера Silent Hill.",
		"spawn": Vector3(0.0, 1.4, 0.0),
		"fog": Color(0.30, 0.35, 0.33, 1.0),
		"fog_dist": 95.0,
		"scene": "res://maps/logovo.tscn",
	},
	{
		"id": "logovo_winter",
		"name": "ЛОГОВО: ЗИМА",
		"desc": "Зимняя версия логова: снег, холод и плотный туман.",
		"spawn": Vector3(0.0, 1.4, 0.0),
		"fog": Color(0.62, 0.70, 0.80, 1.0),
		"fog_dist": 110.0,
		"scene": "res://maps/logovo_winter.tscn",
	},
]

const REBIND_IDS := [
	"move_forward", "move_back", "move_left", "move_right",
	"jump", "dash", "crouch", "fire", "aim", "melee",
	"toggle_view", "weapon_1", "weapon_2", "weapon_3", "weapon_4",
	"weapon_5", "chat", "pickup",
]

const REBIND_NAMES := {
	"move_forward": "Вперёд",
	"move_back": "Назад",
	"move_left": "Влево",
	"move_right": "Вправо",
	"jump": "Прыжок",
	"dash": "Рывок",
	"crouch": "Присед / слэм",
	"fire": "Огонь",
	"aim": "Прицел / телефон",
	"melee": "Ближний бой",
	"toggle_view": "Вид от 1/3 лица",
	"weapon_1": "Слот 1",
	"weapon_2": "Слот 2",
	"weapon_3": "Слот 3",
	"weapon_4": "Слот 4",
	"weapon_5": "Слот 5",
	"chat": "Чат",
	"pickup": "Взять / бросить",
}

# `ui_open` is true while a modal gameplay UI owns the pointer (spawn menu,
# phone typing, console). The player freezes but the world keeps rendering.
var ui_open := false
var game_node: Node = null

var data := {
	"display_mode": DISPLAY_WINDOW,
	"resolution": -1,
	"resolution_value": Vector2(-1, -1),
	"vsync": true,
	"preset": PRESET_CINEMATIC,
	"gfx_version": GFX_VERSION,

	"pixelate": false,
	"render_base": 0,
	"retro_filter": false,
	"color_depth": 64.0,
	"dither_on": false,
	"dither_strength": 0.0,
	"vignette": true,
	"postfx": true,
	"fog": true,
	"fog_dist": 190.0,

	"shadow_mode": SHADOW_DYNAMIC,
	"shadow_quality": 2,
	"ssao": true,
	"glow": true,
	"reflections": false,

	"fov": 100.0,
	"sensitivity": 0.0055,
	"bob": 0.35,
	"shake": 0.4,
	"invert_y": false,
	"show_model": true,
	"low_player_model": false,
	"third_person": false,

	"exposure": 1.0,
	"contrast": 1.06,
	"saturation": 1.08,
	"grain": 0.018,
	"sharpen": 0.45,
	"chromatic": 0.22,

	"keybinds": {},
	"binds": {},
	"nick": "Player",
	"map": "arena",
	"skin": SKIN_DEFAULT,

	# World controls driven by the Q menu / console.
	"time_of_day": 13.0,
	"tod_auto": false,
	"lod_enabled": false,
	"lod_distance": 35.0,
	"lod_min": 0.0,
	"gravity": 24.0,
	"timescale": 1.0,
}

var _defaults := {}
var _modes: Array = []


func _ready() -> void:
	capture_default_keybinds()
	load_cfg()
	reload_custom_maps()
	reload_external_maps()
	apply_keybinds()
	apply_video()
	Log.info("SETTINGS", "loaded | map=%s preset=%d fog=%.0f" % [
		map_id(), int(data["preset"]), fog_distance()])


# ---------------------------------------------------------------- maps

func map_index() -> int:
	var id := map_id()
	for i in range(MAPS.size()):
		if String(MAPS[i]["id"]) == id:
			return i
	return 0


func map_id() -> String:
	var v := String(data.get("map", "arena"))
	for m in MAPS:
		if String(m["id"]) == v:
			return v
	return "arena" if not MAPS.empty() else ""


func map_index_by_id(id: String) -> int:
	for i in range(MAPS.size()):
		if String(MAPS[i]["id"]) == id:
			return i
	return -1


func map_def(id: String = "") -> Dictionary:
	var key := id if id != "" else map_id()
	var i := map_index_by_id(key)
	if i < 0:
		return MAPS[0] if not MAPS.empty() else {}
	return MAPS[i]


func map_name() -> String:
	return String(map_def().get("name", "КАРТА"))


func map_desc() -> String:
	return String(map_def().get("desc", ""))


func map_spawn() -> Vector3:
	var v = map_def().get("spawn", Vector3(0, 2, 0))
	return v if v is Vector3 else Vector3(0, 2, 0)


func map_fog() -> Color:
	var v = map_def().get("fog", Color(0.66, 0.67, 0.63, 1.0))
	return v if v is Color else Color(0.66, 0.67, 0.63, 1.0)


func map_fog_dist() -> float:
	return float(map_def().get("fog_dist", 190.0))


func is_custom_map(id: String = "") -> bool:
	return bool(map_def(id).get("custom", false))


func set_map(id: String) -> void:
	var i := map_index_by_id(id)
	data["map"] = String(MAPS[i]["id"]) if i >= 0 else "arena"
	data["fog_dist"] = map_fog_dist()
	save_cfg()
	emit_signal("changed")
	Log.info("SETTINGS", "map -> " + map_id())


# The shared world scene. It reads map_id() and instances the matching
# res://maps/<id>.tscn (or builds a user://custom_maps JSON map).
func map_scene() -> String:
	return GAME_SCENE


# ---------------------------------------------------------------- external assets

# Exported builds ship editable folders next to the executable:
#     <game>/maps/<id>.tscn
#     <game>/models/...
# The packed game still works on its own, but an external map scene wins when it
# exists so mappers can tweak geometry without rebuilding the .pck.
func is_standalone() -> bool:
	return OS.has_feature("standalone")


func exe_dir() -> String:
	if not is_standalone():
		return ""
	return OS.get_executable_path().get_base_dir()


func external_maps_dir() -> String:
	var d := exe_dir()
	return d.plus_file("maps") if d != "" else ""


func external_models_dir() -> String:
	var d := exe_dir()
	return d.plus_file("models") if d != "" else ""


func external_map_scene(id: String) -> String:
	var dir := external_maps_dir()
	if dir == "":
		return ""
	var base := dir.get_base_dir()
	for folder in ["maps", "Maps"]:
		var path := base.plus_file(folder).plus_file(id + ".tscn")
		var f := File.new()
		if f.file_exists(path):
			return path
	return ""


# Any .tscn dropped into maps/ (next to the executable) or res://maps/ (in the
# editor) becomes a playable map. Known ids are skipped so built-in maps keep
# their hand-authored spawn/fog metadata.
func reload_external_maps() -> void:
	for i in range(MAPS.size() - 1, -1, -1):
		if bool(MAPS[i].get("external", false)):
			MAPS.remove(i)
	var seen := {}
	for m in MAPS:
		seen[String(m.get("id", ""))] = true
	var dirs: Array = []
	if is_standalone():
		var base := exe_dir()
		dirs.append(base.plus_file("maps"))
		dirs.append(base.plus_file("Maps"))
	dirs.append("res://maps")
	dirs.append("res://Maps")
	for dir in dirs:
		_scan_map_dir(String(dir), seen)


func _scan_map_dir(path: String, seen: Dictionary) -> void:
	var d := Directory.new()
	if not d.dir_exists(path):
		return
	if d.open(path) != OK:
		return
	d.list_dir_begin(true, true)
	var fname := d.get_next()
	while fname != "":
		if not d.current_is_dir() and fname.to_lower().ends_with(".tscn"):
			_register_external_map(path, fname, seen)
		fname = d.get_next()
	d.list_dir_end()


func _register_external_map(dir_path: String, fname: String, seen: Dictionary) -> void:
	var id := _sanitize_id(fname.get_basename())
	if id == "" or seen.has(id):
		return
	seen[id] = true
	var nice := id.replace("_", " ").replace("-", " ").to_upper()
	MAPS.append({
		"id": id,
		"name": nice,
		"desc": "Внешняя карта из папки maps.",
		"spawn": Vector3(0, 2, 0),
		"fog": Color(0.55, 0.60, 0.68, 1.0),
		"fog_dist": 220.0,
		"scene": dir_path.plus_file(fname),
		"external": true,
	})
	Log.info("SETTINGS", "external map: %s -> %s" % [id, dir_path.plus_file(fname)])


# Creates/updates the optional reflection probe for the Ultra reflections.
# Returns null when reflections are disabled.
func ensure_reflection_probe(parent: Node, center: Vector3, extents: Vector3) -> ReflectionProbe:
	if parent == null or not is_instance_valid(parent):
		return null
	var existing = parent.get_node_or_null("QualityReflectionProbe")
	if not reflections_enabled():
		if existing != null:
			parent.remove_child(existing)
			existing.queue_free()
		return null
	var probe: ReflectionProbe = null
	if existing is ReflectionProbe:
		probe = existing as ReflectionProbe
	else:
		if existing != null:
			parent.remove_child(existing)
			existing.queue_free()
		probe = ReflectionProbe.new()
		probe.name = "QualityReflectionProbe"
		parent.add_child(probe)
	probe.translation = center
	probe.extents = extents
	probe.intensity = 0.85
	probe.max_distance = max(extents.x, extents.z) * 1.8
	probe.box_projection = true
	probe.enable_shadows = true
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	return probe


# MSAA follows the render budget: full quality keeps 4x, balanced 2x, the
# pixel-oriented presets disable it entirely.
func msaa_level() -> int:
	if bool(data.get("pixelate", false)):
		return Viewport.MSAA_DISABLED
	var base := int(data.get("render_base", 0))
	if base <= 0:
		return Viewport.MSAA_4X
	if base == 1:
		return Viewport.MSAA_2X
	return Viewport.MSAA_DISABLED


# ---------------------------------------------------------------- custom maps

func custom_dir() -> String:
	return CUSTOM_DIR


func reload_custom_maps() -> void:
	# Drop previously registered custom entries, keep the built-ins.
	for i in range(MAPS.size() - 1, -1, -1):
		if bool(MAPS[i].get("custom", false)):
			MAPS.remove(i)
	var d := Directory.new()
	if not d.dir_exists(CUSTOM_DIR):
		return
	if d.open(CUSTOM_DIR) != OK:
		return
	d.list_dir_begin(true, true)
	var fname := d.get_next()
	while fname != "":
		if not d.current_is_dir() and fname.ends_with(".json"):
			_load_custom_meta(CUSTOM_DIR.plus_file(fname))
		fname = d.get_next()
	d.list_dir_end()
	Log.info("SETTINGS", "custom maps: %d" % (MAPS.size() - 5))


func _load_custom_meta(path: String) -> void:
	var f := File.new()
	if f.open(path, File.READ) != OK:
		return
	var parsed := JSON.parse(f.get_as_text())
	f.close()
	if parsed.error != OK or typeof(parsed.result) != TYPE_DICTIONARY:
		Log.warn("SETTINGS", "bad custom map: " + path)
		return
	var d: Dictionary = parsed.result
	var id := String(d.get("id", path.get_file().get_basename()))
	id = _sanitize_id(id)
	if id == "":
		return
	if map_index_by_id(id) >= 0:
		return
	MAPS.append({
		"id": id,
		"name": String(d.get("name", "СВОЯ КАРТА")).to_upper(),
		"desc": String(d.get("desc", "Пользовательская карта.")),
		"spawn": _vec3(d.get("spawn", [0, 2, 0]), Vector3(0, 2, 0)),
		"fog": _col(d.get("fog", [0.55, 0.60, 0.68, 1.0]), Color(0.55, 0.60, 0.68, 1.0)),
		"fog_dist": float(d.get("fog_dist", 200.0)),
		"scene": "",
		"custom": true,
		"path": path,
	})


func _sanitize_id(s: String) -> String:
	var out := ""
	for i in range(s.length()):
		var c := s.substr(i, 1)
		if (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") \
				or (c >= "0" and c <= "9") or c == "_" or c == "-":
			out += c
	return out


func _vec3(v, def: Vector3) -> Vector3:
	if v is Array and v.size() >= 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	if v is Vector3:
		return v
	return def


func _col(v, def: Color) -> Color:
	if v is Array and v.size() >= 3:
		return Color(float(v[0]), float(v[1]), float(v[2]),
				float(v[3]) if v.size() >= 4 else 1.0)
	if v is Color:
		return v
	return def


func save_custom_map(id: String, def: Dictionary, objects: Array) -> bool:
	var d := Directory.new()
	if not d.dir_exists(CUSTOM_DIR):
		d.make_dir_recursive(CUSTOM_DIR)
	var sid := _sanitize_id(id)
	if sid == "":
		sid = "custom_%d" % OS.get_ticks_msec()
	var path := CUSTOM_DIR.plus_file(sid + ".json")
	var payload := {
		"id": sid,
		"name": String(def.get("name", "СВОЯ КАРТА")),
		"desc": String(def.get("desc", "Пользовательская карта.")),
		"spawn": _v3_array(def.get("spawn", Vector3(0, 2, 0))),
		"fog": _c_array(def.get("fog", Color(0.55, 0.60, 0.68, 1.0))),
		"fog_dist": float(def.get("fog_dist", 200.0)),
		"objects": objects,
	}
	var f := File.new()
	if f.open(path, File.WRITE) != OK:
		Log.error("SETTINGS", "cannot write " + path)
		return false
	f.store_string(JSON.print(payload, "  "))
	f.close()
	reload_custom_maps()
	Log.info("SETTINGS", "custom map saved: " + path)
	return true


func delete_custom_map(id: String) -> void:
	var i := map_index_by_id(id)
	if i < 0 or not bool(MAPS[i].get("custom", false)):
		return
	var path := String(MAPS[i].get("path", ""))
	if path != "":
		var d := Directory.new()
		d.remove(path)
	reload_custom_maps()


func custom_map_objects(id: String) -> Array:
	var def := map_def(id)
	var path := String(def.get("path", ""))
	if path == "":
		return []
	var f := File.new()
	if f.open(path, File.READ) != OK:
		return []
	var parsed := JSON.parse(f.get_as_text())
	f.close()
	if parsed.error != OK or typeof(parsed.result) != TYPE_DICTIONARY:
		return []
	return parsed.result.get("objects", [])


func custom_map_payload(id: String) -> Dictionary:
	var def := map_def(id)
	var path := String(def.get("path", ""))
	if path == "":
		return {}
	var f := File.new()
	if f.open(path, File.READ) != OK:
		return {}
	var parsed := JSON.parse(f.get_as_text())
	f.close()
	if parsed.error != OK or typeof(parsed.result) != TYPE_DICTIONARY:
		return {}
	return parsed.result


func install_custom_payload(payload: Dictionary, overwrite := true) -> String:
	var id := _sanitize_id(String(payload.get("id", "")))
	if id == "":
		return ""
	var d := Directory.new()
	if not d.dir_exists(CUSTOM_DIR):
		d.make_dir_recursive(CUSTOM_DIR)
	var path := CUSTOM_DIR.plus_file(id + ".json")
	if not overwrite:
		var probe := File.new()
		if probe.file_exists(path):
			return id
	var f := File.new()
	if f.open(path, File.WRITE) != OK:
		return ""
	f.store_string(JSON.print(payload, "  "))
	f.close()
	reload_custom_maps()
	return id


func _v3_array(v) -> Array:
	var x: Vector3 = v if v is Vector3 else Vector3.ZERO
	return [x.x, x.y, x.z]


func _c_array(v) -> Array:
	var c: Color = v if v is Color else Color(1, 1, 1, 1)
	return [c.r, c.g, c.b, c.a]


# ---------------------------------------------------------------- world controls

func time_of_day() -> float:
	return clamp(float(data.get("time_of_day", 13.0)), 0.0, 24.0)


func set_time_of_day(h: float) -> void:
	data["time_of_day"] = clamp(h, 0.0, 24.0)
	var g := _game_node()
	if g != null and g.has_method("apply_time_of_day"):
		g.apply_time_of_day()
	emit_signal("changed")
	save_cfg()


func tween_time_of_day(h: float, seconds: float) -> void:
	var g := _game_node()
	if g != null and g.has_method("tween_time_of_day"):
		g.tween_time_of_day(h, seconds)
	else:
		set_time_of_day(h)


func lod_enabled() -> bool:
	return bool(data.get("lod_enabled", false))


func lod_distance() -> float:
	return clamp(float(data.get("lod_distance", 35.0)), 8.0, 300.0)


func set_lod(on: bool, dist := -1.0) -> void:
	data["lod_enabled"] = on
	if dist >= 0.0:
		data["lod_distance"] = clamp(dist, 8.0, 300.0)
	emit_signal("changed")
	save_cfg()


func set_gravity(g: float) -> void:
	data["gravity"] = clamp(g, 1.0, 80.0)
	var p := _player_node()
	if p != null:
		p.gravity = float(data["gravity"])
	emit_signal("changed")


func set_timescale(v: float) -> void:
	data["timescale"] = clamp(v, 0.05, 4.0)
	Engine.time_scale = float(data["timescale"])


func _player_node() -> Node:
	var g := _game_node()
	if g != null and g.has_method("player"):
		return g.player()
	return null


# ---------------------------------------------------------------- fog

func fog_distance() -> float:
	return clamp(float(data.get("fog_dist", 190.0)), 30.0, 600.0)


func fog_start() -> float:
	return clamp(fog_distance() * 0.18, 8.0, 75.0)


func fog_end() -> float:
	return max(fog_start() + 1.0, fog_distance() * 0.9)


func draw_distance() -> float:
	if not bool(data.get("fog", true)):
		return 1000.0
	return fog_distance()


func apply_fog() -> void:
	var g := _game_node()
	if g != null and g.has_method("apply_fog"):
		g.apply_fog()
	emit_signal("changed")


# ---------------------------------------------------------------- quality

func shadow_mode() -> int:
	return int(clamp(int(data.get("shadow_mode", SHADOW_DYNAMIC)), SHADOW_OFF, SHADOW_STATIC))


func shadow_mode_name() -> String:
	return SHADOW_LABELS[shadow_mode()]


func render_scale() -> float:
	var i := int(clamp(int(data.get("render_base", 0)), 0, RENDER_SCALES.size() - 1))
	return float(RENDER_SCALES[i])


func postfx_wanted() -> bool:
	return bool(data.get("postfx", true)) \
			or float(data.get("color_depth", 64.0)) < 63.5 \
			or bool(data.get("dither_on", false)) \
			or bool(data.get("vignette", false))


func reflections_enabled() -> bool:
	return bool(data.get("reflections", false))


func apply_environment(e: Environment, atmosphere: bool = true) -> void:
	if e == null:
		return

	e.ssao_enabled = bool(data.get("ssao", true))
	e.ssao_radius = 1.6
	e.ssao_intensity = 1.3
	e.ssao_bias = 0.035
	e.ssao_light_affect = 0.14
	e.ssao_color = Color(0.05, 0.045, 0.07)

	e.glow_enabled = bool(data.get("glow", true))
	e.glow_intensity = 0.55
	e.glow_strength = 0.95
	e.glow_bloom = 0.06
	e.glow_hdr_threshold = 0.9
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE

	# Screen-space reflections (Ultra). Godot 3.6 exposes these on Environment;
	# they are reasonably expensive, so the preset keeps them off elsewhere.
	e.ss_reflections_enabled = reflections_enabled()
	if e.ss_reflections_enabled:
		e.ss_reflections_max_steps = 96
		e.ss_reflections_fade_in = 0.15
		e.ss_reflections_fade_out = 0.55
		e.ss_reflections_depth_tolerance = 2.0
		e.ss_reflections_roughness = true

	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.tonemap_exposure = float(data.get("exposure", 1.0))

	var enabled := bool(data.get("fog", true))
	e.fog_enabled = enabled
	if not enabled:
		e.fog_depth_enabled = false
		e.fog_height_enabled = false
		return
	if not atmosphere:
		# Editors/menus keep their own fog colours and distances but still
		# respect the quality toggle above.
		return

	var far := draw_distance()
	var start := fog_start()
	var end := fog_end()
	end = clamp(end, start + 1.0, max(start + 1.0, far - 1.0))
	e.fog_depth_enabled = true
	e.fog_depth_begin = start
	e.fog_depth_end = end
	e.fog_depth_curve = 1.0
	e.fog_sun_amount = 0.18
	e.fog_sun_color = Color(1.0, 0.86, 0.62)
	e.fog_height_enabled = false

	var m: Dictionary = map_def()
	e.fog_color = m.get("fog", Color(0.66, 0.66, 0.62))
	# Night/dusk tint is applied by the world on top of the map palette.
	var night := float(data.get("tod_fog_darken", 0.0))
	if night > 0.0:
		e.fog_color = e.fog_color.linear_interpolate(
				Color(0.03, 0.04, 0.07, 1.0), clamp(night, 0.0, 1.0))


func apply_light(light: Light) -> void:
	if light == null:
		return
	var mode := shadow_mode()
	light.shadow_enabled = mode != SHADOW_OFF
	light.shadow_bias = 0.045
	if mode == SHADOW_OFF:
		return
	if mode == SHADOW_STATIC:
		light.directional_shadow_mode = DirectionalLight.SHADOW_ORTHOGONAL
		light.directional_shadow_max_distance = 100.0
		return
	var q := int(data.get("shadow_quality", 2))
	if q >= 2:
		light.directional_shadow_mode = DirectionalLight.SHADOW_PARALLEL_4_SPLITS
		light.directional_shadow_max_distance = 140.0
	elif q == 1:
		light.directional_shadow_mode = DirectionalLight.SHADOW_PARALLEL_2_SPLITS
		light.directional_shadow_max_distance = 75.0
	else:
		light.directional_shadow_mode = DirectionalLight.SHADOW_ORTHOGONAL
		light.directional_shadow_max_distance = 30.0


func apply_postfx(rect: ColorRect) -> void:
	if rect == null:
		return
	rect.visible = postfx_wanted()
	var mat = rect.material
	if not (mat is ShaderMaterial):
		return
	var sm := mat as ShaderMaterial
	sm.set_shader_param("exposure", float(data.get("exposure", 1.0)))
	sm.set_shader_param("contrast", float(data.get("contrast", 1.06)))
	sm.set_shader_param("saturation", float(data.get("saturation", 1.08)))
	sm.set_shader_param("vignette", 0.34 if bool(data.get("vignette", true)) else 0.0)
	sm.set_shader_param("grain", float(data.get("grain", 0.018)))
	sm.set_shader_param("sharpen", float(data.get("sharpen", 0.45)))
	sm.set_shader_param("chromatic", float(data.get("chromatic", 0.22)))
	sm.set_shader_param("color_depth", float(data.get("color_depth", 64.0)))
	sm.set_shader_param("dither_strength",
		float(data.get("dither_strength", 0.0)) if bool(data.get("dither_on", false)) else 0.0)


func apply_preset(id: int) -> void:
	data["preset"] = id
	match id:
		PRESET_ULTRA:
			_set_quality(false, 0, false, 64.0, false, 0.0, true, true,
					SHADOW_DYNAMIC, 2, true, true, true, true)
			data["fog_dist"] = 260.0
			data["exposure"] = 1.04
			data["contrast"] = 1.10
			data["saturation"] = 1.14
			data["grain"] = 0.010
			data["sharpen"] = 0.60
			data["chromatic"] = 0.30
			data["lod_enabled"] = false
			data["show_model"] = true
		PRESET_CINEMATIC:
			_set_quality(false, 0, false, 64.0, false, 0.0, true, true,
					SHADOW_DYNAMIC, 2, true, true, true)
			data["fog_dist"] = 210.0
			data["show_model"] = true
			data["lod_enabled"] = false
		PRESET_BALANCED:
			_set_quality(false, 1, false, 64.0, true, 0.04, true, true,
					SHADOW_DYNAMIC, 1, false, false, true)
			data["fog_dist"] = 160.0
			data["lod_enabled"] = true
			data["lod_distance"] = 55.0
		PRESET_PERFORMANCE:
			_set_quality(true, 3, true, 24.0, true, 0.12, true, true,
					SHADOW_OFF, 0, false, false, true)
			data["fog_dist"] = 110.0
			data["lod_enabled"] = true
			data["lod_distance"] = 38.0
		PRESET_PIXEL:
			_set_quality(true, 4, true, 64.0, false, 0.0, false, false,
					SHADOW_OFF, 0, false, false, false)
			data["fog_dist"] = 130.0
			data["lod_enabled"] = true
			data["lod_distance"] = 28.0
		PRESET_POTATO:
			_set_quality(true, 5, true, 64.0, false, 0.0, false, false,
					SHADOW_OFF, 0, false, false, false)
			data["fog_dist"] = 70.0
			data["show_model"] = false
			data["lod_enabled"] = true
			data["lod_distance"] = 20.0
		_:
			data["preset"] = PRESET_CUSTOM
			save_cfg()
			emit_signal("changed")
			return
	apply_render_settings()
	apply_quality()
	save_cfg()
	Log.info("SETTINGS", "preset -> " + PRESET_LABELS[id])


func _set_quality(pixelate: bool, render_base: int, retro: bool, depth: float,
		dither: bool, dither_strength: float, vignette: bool, postfx: bool,
		shadow_mode: int, shadow_quality: int, ssao: bool, glow: bool,
		show_model: bool, reflections: bool = false) -> void:
	data["pixelate"] = pixelate
	data["render_base"] = render_base
	data["retro_filter"] = retro
	data["color_depth"] = depth
	data["dither_on"] = dither
	data["dither_strength"] = dither_strength
	data["vignette"] = vignette
	data["postfx"] = postfx
	data["shadow_mode"] = shadow_mode
	data["shadow_quality"] = shadow_quality
	data["ssao"] = ssao
	data["glow"] = glow
	data["reflections"] = reflections
	data["show_model"] = show_model


func apply_render_settings() -> void:
	var g := _game_node()
	if g != null and g.has_method("refresh_render_scale"):
		g.refresh_render_scale()
	emit_signal("changed")


func apply_quality() -> void:
	var g := _game_node()
	if g != null and g.has_method("apply_quality"):
		g.apply_quality()
	emit_signal("changed")


func _game_node() -> Node:
	if not is_instance_valid(game_node):
		game_node = null
	if game_node == null:
		var sc := get_tree().current_scene
		if is_instance_valid(sc) and sc.has_method("apply_quality"):
			game_node = sc
	return game_node


# ---------------------------------------------------------------- keybinds

func capture_default_keybinds() -> void:
	for a in REBIND_IDS:
		if not InputMap.has_action(a):
			continue
		var evs := InputMap.get_action_list(a)
		if evs.size() > 0:
			_defaults[a] = _event_to_data(evs[0])


func apply_keybinds() -> void:
	for a in REBIND_IDS:
		var d = _defaults.get(a, null)
		if d is Dictionary and InputMap.has_action(a):
			InputMap.action_erase_events(a)
			InputMap.action_add_event(a, _data_to_event(d))
	var kb = data.get("keybinds", {})
	if kb is Dictionary:
		for a in kb.keys():
			if InputMap.has_action(a) and kb[a] is Dictionary and not kb[a].empty():
				InputMap.action_erase_events(a)
				InputMap.action_add_event(a, _data_to_event(kb[a]))
	Log.info("SETTINGS", "keybinds applied (%d overrides)" % (kb.size() if kb is Dictionary else 0))


func rebind(action: String, ev) -> void:
	if not InputMap.has_action(action):
		return
	var d := _event_to_data(ev)
	if d.empty():
		return
	if not (data.get("keybinds") is Dictionary):
		data["keybinds"] = {}
	data["keybinds"][action] = d
	InputMap.action_erase_events(action)
	InputMap.action_add_event(action, _data_to_event(d))
	save_cfg()
	emit_signal("changed")
	Log.info("SETTINGS", "bind %s = %s" % [action, action_key_label(action)])


func reset_keybinds() -> void:
	data["keybinds"] = {}
	for a in REBIND_IDS:
		var d = _defaults.get(a, null)
		if d is Dictionary and InputMap.has_action(a):
			InputMap.action_erase_events(a)
			InputMap.action_add_event(a, _data_to_event(d))
	save_cfg()
	emit_signal("changed")
	Log.info("SETTINGS", "keybinds reset")


func action_key_label(action: String) -> String:
	if not InputMap.has_action(action):
		return "—"
	var evs := InputMap.get_action_list(action)
	if evs.empty():
		return "—"
	var ev = evs[0]
	if ev is InputEventKey:
		var s := OS.get_scancode_string(ev.scancode)
		return s if s != "" else str(ev.scancode)
	if ev is InputEventMouseButton:
		match int(ev.button_index):
			BUTTON_LEFT: return "ЛКМ"
			BUTTON_RIGHT: return "ПКМ"
			BUTTON_MIDDLE: return "СКМ"
			_: return "Мышь%d" % int(ev.button_index)
	return "?"


func _event_to_data(ev) -> Dictionary:
	if ev is InputEventKey:
		return {"kind": "key", "code": int(ev.scancode)}
	if ev is InputEventMouseButton:
		return {"kind": "mouse", "code": int(ev.button_index)}
	return {}


func _data_to_event(d: Dictionary):
	if String(d.get("kind", "key")) == "mouse":
		var m := InputEventMouseButton.new()
		m.button_index = int(d.get("code", BUTTON_LEFT))
		m.pressed = true
		return m
	var k := InputEventKey.new()
	k.scancode = int(d.get("code", 0))
	k.pressed = true
	return k


# ---------------------------------------------------------------- persistence

func load_cfg() -> void:
	var cf := ConfigFile.new()
	var loaded := cf.load(PATH) == OK
	if loaded:
		for k in data.keys():
			if cf.has_section_key("settings", k):
				data[k] = cf.get_value("settings", k)
		Log.info("SETTINGS", "loaded " + PATH)
	else:
		Log.info("SETTINGS", "no config, defaults")
	# Migrate old graphics saves that still used the PSX-first look.
	if loaded:
		var have := int(cf.get_value("settings", "gfx_version", 1))
		if have < GFX_VERSION:
			Log.warn("SETTINGS", "gfx migration %d -> %d" % [have, GFX_VERSION])
			data["gfx_version"] = GFX_VERSION
			save_cfg()
	if not cf.has_section_key("settings", "shadow_mode") and loaded:
		data["shadow_mode"] = SHADOW_DYNAMIC if bool(data.get("shadows", true)) else SHADOW_OFF

	# Ultra now owns screen-space reflections. Older saves predate the toggle,
	# so an existing Ultra profile gets them without re-selecting the preset.
	if loaded and not cf.has_section_key("settings", "reflections") \
			and int(data.get("preset", PRESET_CINEMATIC)) == PRESET_ULTRA:
		data["reflections"] = true
		save_cfg()

	# Very old test builds saved 640x480. That makes a modern window tiny and
	# clips the UI; fall back to the screen resolution instead.
	if loaded:
		var want = data.get("resolution_value", Vector2(-1, -1))
		var tiny: bool = want is Vector2 and want.x > 0.0 and want.y > 0.0 \
				and (want.x < 1024.0 or want.y < 576.0)
		if tiny:
			Log.warn("SETTINGS", "legacy tiny resolution %s -> screen" % str(want))
			data["resolution_value"] = Vector2(-1, -1)
			data["resolution"] = -1
			save_cfg()


func save_cfg() -> void:
	var cf := ConfigFile.new()
	for k in data.keys():
		cf.set_value("settings", k, data[k])
	if cf.save(PATH) != OK:
		Log.error("SETTINGS", "could not save " + PATH)


# ---------------------------------------------------------------- video

func resolutions(fullscreen: bool = false) -> Array:
	var native := OS.get_screen_size()
	var out: Array = []
	for m in monitor_modes():
		if (fullscreen or (m.x <= native.x and m.y <= native.y)) and not out.has(m):
			out.append(m)
	if out.empty():
		for r in STD_RES:
			if fullscreen or (r.x <= native.x and r.y <= native.y):
				out.append(r)
	if not out.has(native):
		out.append(native)
	out.sort_custom(self, "_cmp_res")
	return out


func monitor_modes() -> Array:
	if not _modes.empty():
		return _modes
	var res: Array = []
	if OS.get_name() == "X11":
		var out: Array = []
		if OS.execute("xrandr", [], true, out) == 0 and out.size() > 0:
			var text := String(out[0])
			var re := RegEx.new()
			re.compile("(\\d{3,4})x(\\d{3,4})")
			for m in re.search_all(text):
				var w := int(m.get_string(1))
				var h := int(m.get_string(2))
				if w >= 640 and h >= 480:
					var v := Vector2(w, h)
					if not res.has(v):
						res.append(v)
	_modes = res
	return _modes


func _cmp_res(a: Vector2, b: Vector2) -> bool:
	return a.x < b.x if a.x != b.x else a.y < b.y


func chosen_resolution() -> Vector2:
	var full := int(data.get("display_mode", DISPLAY_WINDOW)) == DISPLAY_FULLSCREEN
	var list := resolutions(full)
	var want = data.get("resolution_value", Vector2(-1, -1))
	if want is Vector2 and want.x > 0.0 and want.y > 0.0:
		for r in list:
			if r == want:
				return r
	var idx := int(data.get("resolution", -1))
	if idx >= 0 and idx < list.size():
		return list[idx]
	if idx < 0:
		return OS.get_screen_size()
	return list[list.size() - 1]


func apply_video() -> void:
	OS.vsync_enabled = bool(data.get("vsync", true))
	var res := chosen_resolution()
	var mode := int(data.get("display_mode", DISPLAY_WINDOW))
	Log.info("SETTINGS", "video %dx%d mode=%d vsync=%s" % [
		int(res.x), int(res.y), mode, str(bool(data.get("vsync", true)))])

	OS.window_fullscreen = false
	OS.window_borderless = false
	OS.window_resizable = true

	if mode == DISPLAY_FULLSCREEN:
		OS.window_size = res
		OS.center_window()
		OS.window_fullscreen = true
	elif mode == DISPLAY_BORDERLESS:
		OS.window_size = res
		OS.window_borderless = true
		OS.center_window()
	else:
		OS.window_size = res
		if OS.window_size.x > 1.0:
			OS.window_position = (OS.get_screen_size() - OS.window_size) * 0.5

	emit_signal("changed")
	call_deferred("apply_render_settings")


func toggle_fullscreen() -> void:
	data["display_mode"] = DISPLAY_WINDOW if OS.window_fullscreen else DISPLAY_FULLSCREEN
	apply_video()
	save_cfg()


func player_nick() -> String:
	var n := String(data.get("nick", "Player")).strip_edges()
	return n if n != "" else "Player"


# ---------------------------------------------------------------- character skins
# Character switching removed: the game uses a single fixed player model.

func skin_ids() -> Array:
	return [SKIN_DEFAULT]


func skin_labels() -> Array:
	return ["PLAYER"]


func skin_def(id := "") -> Dictionary:
	return SKINS[0]


func skin_index(id := "") -> int:
	return 0


func skin_is_custom(id := "") -> bool:
	return false


func player_skin() -> String:
	return SKIN_DEFAULT


func set_player_skin(id: String, persist := true) -> void:
	# Character switching removed; keep as no-op for compatibility.
	data["skin"] = SKIN_DEFAULT
	if persist:
		save_cfg()


func skin_body_path(id := "") -> String:
	return PLAYER_MODEL


func skin_viewbody_path(id := "") -> String:
	return PLAYER_VIEWBODY


func skin_viewmodel_path(id := "") -> String:
	return PLAYER_VIEWMODEL


func custom_skin_available() -> bool:
	return false


func import_custom_skin(path: String) -> bool:
	return false


func skin_texture(id := "", bytes = PoolByteArray(), allow_local := true) -> Texture:
	return null


func skin_texture_bytes() -> PoolByteArray:
	return PoolByteArray()


func apply_skin_texture(root: Node, tex: Texture) -> void:
	# No custom skin support.
	pass


# ---------------------------------------------------------------- prop catalogue

# kind: box | sphere | cylinder | cone | torus. Models are bottom-origin; the
# prop script centres them and derives collision from the real AABB.
const PROPS := [
	{"id": "cube", "model": "res://assets/models/01_cube_1m.glb", "name": "Куб 1м", "kind": "box", "size": Vector3(1, 1, 1), "color": Color(0.72, 0.68, 0.60), "mass": 8.0},
	{"id": "cube_s", "model": "res://assets/models/02_cube_small.glb", "name": "Кубик", "kind": "box", "size": Vector3(0.4, 0.4, 0.4), "color": Color(0.82, 0.62, 0.30), "mass": 1.5},
	{"id": "cube_big", "model": "res://assets/models/03_cube_big.glb", "name": "Большой куб", "kind": "box", "size": Vector3(2, 2, 2), "color": Color(0.60, 0.56, 0.50), "mass": 40.0},
	{"id": "plank", "model": "res://assets/models/04_plank.glb", "name": "Доска", "kind": "box", "size": Vector3(2.4, 0.12, 0.5), "color": Color(0.66, 0.47, 0.28), "mass": 6.0},
	{"id": "brick", "model": "res://assets/models/05_brick.glb", "name": "Кирпич", "kind": "box", "size": Vector3(0.5, 0.25, 0.25), "color": Color(0.60, 0.22, 0.16), "mass": 2.0},
	{"id": "crate", "model": "res://assets/models/06_crate.glb", "name": "Ящик", "kind": "box", "size": Vector3(1.2, 1.2, 1.2), "color": Color(0.55, 0.38, 0.20), "mass": 14.0},
	{"id": "slab", "model": "res://assets/models/07_slab.glb", "name": "Плита", "kind": "box", "size": Vector3(3, 0.3, 3), "color": Color(0.50, 0.50, 0.54), "mass": 60.0},
	{"id": "fridge", "model": "res://assets/models/08_fridge.glb", "name": "Холодильник", "kind": "box", "size": Vector3(0.8, 1.8, 0.75), "color": Color(0.88, 0.89, 0.92), "mass": 60.0},
	{"id": "tv", "model": "res://assets/models/09_tv.glb", "name": "Телевизор", "kind": "box", "size": Vector3(0.95, 0.6, 0.12), "color": Color(0.14, 0.14, 0.16), "mass": 18.0},
	{"id": "table", "model": "res://assets/models/10_table.glb", "name": "Стол", "kind": "box", "size": Vector3(1.6, 0.12, 0.9), "color": Color(0.60, 0.44, 0.26), "mass": 26.0},
	{"id": "ball", "model": "res://assets/models/11_ball.glb", "name": "Мяч", "kind": "sphere", "size": Vector3(0.7, 0.7, 0.7), "color": Color(0.85, 0.30, 0.25), "mass": 2.0},
	{"id": "sphere", "model": "res://assets/models/12_sphere.glb", "name": "Шар", "kind": "sphere", "size": Vector3(1, 1, 1), "color": Color(0.55, 0.58, 0.64), "mass": 10.0},
	{"id": "barrel", "model": "res://assets/models/13_barrel.glb", "name": "Бочка", "kind": "cylinder", "size": Vector3(0.9, 1.1, 0.9), "color": Color(0.80, 0.35, 0.20), "mass": 16.0},
	{"id": "cylinder", "model": "res://assets/models/14_cylinder.glb", "name": "Цилиндр", "kind": "cylinder", "size": Vector3(0.8, 1, 0.8), "color": Color(0.60, 0.62, 0.68), "mass": 12.0},
	{"id": "pillar", "model": "res://assets/models/15_column.glb", "name": "Колонна", "kind": "cylinder", "size": Vector3(0.6, 3, 0.6), "color": Color(0.70, 0.70, 0.72), "mass": 80.0},
	{"id": "bottle", "model": "res://assets/models/16_bottle.glb", "name": "Бутылка", "kind": "cylinder", "size": Vector3(0.16, 0.5, 0.16), "color": Color(0.30, 0.70, 0.45), "mass": 1.0},
	{"id": "cone", "model": "res://assets/models/17_cone.glb", "name": "Конус", "kind": "cone", "size": Vector3(0.8, 1, 0.8), "color": Color(0.92, 0.55, 0.15), "mass": 6.0},
	{"id": "tire", "model": "res://assets/models/18_tire.glb", "name": "Шина", "kind": "torus", "size": Vector3(0.7, 0.28, 0.7), "color": Color(0.14, 0.14, 0.16), "mass": 9.0},
	{"id": "bucket", "model": "res://assets/models/19_bucket.glb", "name": "Ведро", "kind": "cylinder", "size": Vector3(0.30, 0.36, 0.30), "color": Color(0.55, 0.60, 0.66), "mass": 2.0},
	{"id": "chair", "model": "res://assets/models/20_chair.glb", "name": "Стул", "kind": "box", "size": Vector3(0.5, 0.9, 0.5), "color": Color(0.45, 0.35, 0.25), "mass": 6.0},
	{"id": "stool", "model": "res://assets/models/21_stool.glb", "name": "Табурет", "kind": "box", "size": Vector3(0.4, 0.5, 0.4), "color": Color(0.50, 0.38, 0.26), "mass": 4.0},
	{"id": "armchair", "model": "res://assets/models/22_armchair.glb", "name": "Кресло", "kind": "box", "size": Vector3(0.9, 0.9, 0.9), "color": Color(0.40, 0.30, 0.32), "mass": 20.0},
	{"id": "sofa", "model": "res://assets/models/23_sofa.glb", "name": "Диван", "kind": "box", "size": Vector3(2.1, 0.85, 0.9), "color": Color(0.35, 0.30, 0.40), "mass": 45.0},
	{"id": "bed", "model": "res://assets/models/24_bed.glb", "name": "Кровать", "kind": "box", "size": Vector3(2.0, 0.5, 1.6), "color": Color(0.55, 0.42, 0.36), "mass": 60.0},
	{"id": "wardrobe", "model": "res://assets/models/25_wardrobe.glb", "name": "Шкаф", "kind": "box", "size": Vector3(1.2, 2.1, 0.6), "color": Color(0.52, 0.38, 0.24), "mass": 70.0},
	{"id": "dresser", "model": "res://assets/models/26_dresser.glb", "name": "Комод", "kind": "box", "size": Vector3(1.0, 0.9, 0.5), "color": Color(0.50, 0.36, 0.22), "mass": 40.0},
	{"id": "desk", "model": "res://assets/models/27_desk.glb", "name": "Письменный стол", "kind": "box", "size": Vector3(1.4, 0.75, 0.7), "color": Color(0.58, 0.43, 0.26), "mass": 30.0},
	{"id": "shelf", "model": "res://assets/models/28_shelf.glb", "name": "Полка", "kind": "box", "size": Vector3(1.2, 0.06, 0.3), "color": Color(0.60, 0.45, 0.28), "mass": 5.0},
	{"id": "bathtub", "model": "res://assets/models/29_bathtub.glb", "name": "Ванна", "kind": "box", "size": Vector3(1.7, 0.6, 0.75), "color": Color(0.90, 0.91, 0.94), "mass": 70.0},
	{"id": "sink", "model": "res://assets/models/30_sink.glb", "name": "Раковина", "kind": "box", "size": Vector3(0.6, 0.85, 0.5), "color": Color(0.88, 0.90, 0.93), "mass": 25.0},
	{"id": "toilet", "model": "res://assets/models/31_toilet.glb", "name": "Унитаз", "kind": "box", "size": Vector3(0.4, 0.8, 0.6), "color": Color(0.90, 0.92, 0.94), "mass": 30.0},
	{"id": "washer", "model": "res://assets/models/32_washing_machine.glb", "name": "Стиралка", "kind": "box", "size": Vector3(0.6, 0.85, 0.6), "color": Color(0.92, 0.93, 0.95), "mass": 65.0},
	{"id": "stove", "model": "res://assets/models/33_stove.glb", "name": "Печь", "kind": "box", "size": Vector3(0.6, 0.85, 0.6), "color": Color(0.80, 0.82, 0.85), "mass": 55.0},
	{"id": "microwave", "model": "res://assets/models/34_microwave.glb", "name": "Микроволновка", "kind": "box", "size": Vector3(0.5, 0.3, 0.4), "color": Color(0.30, 0.30, 0.33), "mass": 15.0},
	{"id": "ammo_crate", "model": "res://assets/models/35_ammo_crate.glb", "name": "Ящик патронов", "kind": "box", "size": Vector3(0.8, 0.5, 0.5), "color": Color(0.30, 0.38, 0.26), "mass": 20.0},
	{"id": "canister", "model": "res://assets/models/36_jerrycan.glb", "name": "Канистра", "kind": "box", "size": Vector3(0.3, 0.5, 0.2), "color": Color(0.75, 0.20, 0.15), "mass": 8.0},
	{"id": "fuel_barrel", "name": "Бочка топлива", "kind": "cylinder", "size": Vector3(0.9, 1.1, 0.9), "color": Color(0.85, 0.65, 0.10), "mass": 18.0},
	{"id": "extinguisher", "model": "res://assets/models/37_fire_extinguisher.glb", "name": "Огнетушитель", "kind": "cylinder", "size": Vector3(0.2, 0.6, 0.2), "color": Color(0.80, 0.15, 0.12), "mass": 9.0},
	{"id": "pipe", "model": "res://assets/models/38_pipe.glb", "name": "Труба", "kind": "cylinder", "size": Vector3(0.3, 2.5, 0.3), "color": Color(0.55, 0.57, 0.60), "mass": 25.0},
	{"id": "pallet", "model": "res://assets/models/39_pallet.glb", "name": "Поддон", "kind": "box", "size": Vector3(1.2, 0.14, 1.0), "color": Color(0.60, 0.46, 0.30), "mass": 12.0},
	{"id": "sheet", "model": "res://assets/models/40_sheet_metal.glb", "name": "Металлолист", "kind": "box", "size": Vector3(2.0, 0.04, 1.0), "color": Color(0.62, 0.64, 0.68), "mass": 20.0},
	{"id": "step", "model": "res://assets/models/41_step.glb", "name": "Ступенька", "kind": "box", "size": Vector3(1.6, 0.3, 0.5), "color": Color(0.55, 0.55, 0.58), "mass": 40.0},
	{"id": "rock", "model": "res://assets/models/42_stone.glb", "name": "Камень", "kind": "sphere", "size": Vector3(0.9, 0.8, 0.9), "color": Color(0.45, 0.44, 0.42), "mass": 40.0},
	{"id": "boulder", "model": "res://assets/models/43_boulder.glb", "name": "Валун", "kind": "sphere", "size": Vector3(1.8, 1.6, 1.8), "color": Color(0.42, 0.41, 0.40), "mass": 200.0},
	{"id": "concrete", "model": "res://assets/models/44_concrete_block.glb", "name": "Бетонный блок", "kind": "box", "size": Vector3(1.5, 1.5, 1.5), "color": Color(0.66, 0.66, 0.64), "mass": 120.0},
	{"id": "door", "model": "res://assets/models/45_door.glb", "name": "Дверь", "kind": "box", "size": Vector3(0.9, 2.0, 0.08), "color": Color(0.55, 0.40, 0.25), "mass": 25.0},
	{"id": "sign", "model": "res://assets/models/46_road_sign.glb", "name": "Дорожный знак", "kind": "box", "size": Vector3(0.6, 0.9, 0.05), "color": Color(0.85, 0.85, 0.90), "mass": 6.0},
	{"id": "bat", "model": "res://assets/models/47_bat.glb", "name": "Бита", "kind": "cylinder", "size": Vector3(0.08, 0.9, 0.08), "color": Color(0.70, 0.55, 0.32), "mass": 2.0},
	{"id": "sledge", "model": "res://assets/models/48_sledgehammer.glb", "name": "Кувалда", "kind": "box", "size": Vector3(0.9, 0.2, 0.2), "color": Color(0.35, 0.35, 0.38), "mass": 9.0},
	{"id": "dumbbell", "model": "res://assets/models/49_dumbbell.glb", "name": "Гантель", "kind": "box", "size": Vector3(0.5, 0.2, 0.2), "color": Color(0.20, 0.20, 0.22), "mass": 15.0},
	{"id": "car", "model": "res://assets/models/50_car.glb", "name": "Машина", "kind": "box", "size": Vector3(4.2, 1.4, 1.8), "color": Color(0.60, 0.15, 0.15), "mass": 900.0},
	{"id": "tree", "model": "res://assets/models/51_tree.glb", "name": "Дерево", "kind": "cylinder", "size": Vector3(0.6, 4.0, 0.6), "color": Color(0.35, 0.25, 0.15), "mass": 100.0},
]


func find_prop_def(id: String) -> Dictionary:
	for d in PROPS:
		if String(d["id"]) == id:
			return d
	return {}
