extends Node
# Global journal. Every subsystem reports through this singleton; the dev
# console renders the same stream live. A ring buffer keeps memory bounded and
# the log is mirrored to user://console.log.

signal entry_added(entry)

const MAX_ENTRIES := 4000
const FILE_PATH := "user://console.log"

const DEBUG := 0
const INFO := 1
const WARN := 2
const ERROR := 3

const LEVEL_NAMES := ["DEBUG", "INFO", "WARN", "ERROR"]
const LEVEL_COLORS := [
	Color(0.62, 0.66, 0.74),
	Color(0.82, 0.86, 0.93),
	Color(0.96, 0.76, 0.38),
	Color(0.96, 0.38, 0.34),
]

var min_level := DEBUG
var file_enabled := true
var entries: Array = []

var _file: File = null
var _start_ms := 0


func _ready() -> void:
	_start_ms = OS.get_ticks_msec()
	_open_file()
	info("LOG", "journal started")


func _open_file() -> void:
	if not file_enabled:
		return
	_file = File.new()
	if _file.open(FILE_PATH, File.WRITE) != OK:
		_file = null
		return
	_file.store_line("# Avebox journal — session started " + _stamp())


func _stamp() -> String:
	var t := OS.get_time()
	return "%02d:%02d:%02d" % [t.hour, t.minute, t.second]


func _emit(level: int, tag: String, text: String) -> void:
	if level < min_level:
		return
	var e := {
		"level": level,
		"tag": tag,
		"text": text,
		"time": _stamp(),
		"ms": OS.get_ticks_msec() - _start_ms,
	}
	entries.append(e)
	if entries.size() > MAX_ENTRIES:
		entries.pop_front()
	if _file != null:
		_file.store_line("[%s] [%s] %s" % [e["time"], tag, text])
		_file.flush()
	emit_signal("entry_added", e)


func debug(tag: String, text: String) -> void:
	_emit(DEBUG, tag, text)

func info(tag: String, text: String) -> void:
	_emit(INFO, tag, text)

func warn(tag: String, text: String) -> void:
	_emit(WARN, tag, text)

func error(tag: String, text: String) -> void:
	_emit(ERROR, tag, text)

# Gameplay events use INFO so they remain visible with the default log level.
func game(text: String) -> void:
	_emit(INFO, "GAME", text)

func net(text: String) -> void:
	_emit(INFO, "NET", text)


func set_level(name: String) -> void:
	var n := name.to_upper()
	if LEVEL_NAMES.has(n):
		min_level = LEVEL_NAMES.find(n)
		info("LOG", "level -> " + n)


func set_file_enabled(v: bool) -> void:
	file_enabled = v
	if v and _file == null:
		_open_file()
	elif not v and _file != null:
		_file.close()
		_file = null


func clear() -> void:
	entries.clear()


func tail(n: int) -> Array:
	var out: Array = []
	var start := max(0, entries.size() - n)
	for i in range(start, entries.size()):
		out.append(entries[i])
	return out


func dump_text() -> String:
	var out := ""
	for e in entries:
		out += "[%s] [%s] %s\n" % [e["time"], e["tag"], e["text"]]
	return out


func save_copy(path: String = "user://console_copy.log") -> bool:
	var f := File.new()
	if f.open(path, File.WRITE) != OK:
		return false
	f.store_string(dump_text())
	f.close()
	info("LOG", "saved " + path)
	return true


func _exit_tree() -> void:
	if _file != null:
		_file.close()
		_file = null
