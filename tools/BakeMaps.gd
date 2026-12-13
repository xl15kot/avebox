extends Node
# Development tool: bakes every built-in map into res://maps/<id>.tscn so the
# game loads real scenes instead of building geometry at runtime.

const MAP_BUILDER := preload("res://scripts/game/MapBuilder.gd")

var _done := false


func _ready() -> void:
	# Watchdog: never leave a headless run hanging if something fails.
	get_tree().create_timer(180.0).connect("timeout", self, "_bail")
	call_deferred("_bake")


func _bail() -> void:
	if _done:
		return
	Log.error("BAKE", "watchdog timeout")
	get_tree().quit()


func _bake() -> void:
	var ids := ["arena", "sandbox", "de_dust", "logovo", "logovo_winter"]
	var d := Directory.new()
	if not d.dir_exists("res://maps"):
		var merr := d.make_dir_recursive("res://maps")
		Log.info("BAKE", "mkdir res://maps err=%d" % merr)
	var dummy := Spatial.new()
	dummy.name = "BakeWorld"
	add_child(dummy)
	for id in ids:
		var data: Dictionary = MAP_BUILDER.build(dummy, id)
		var root: Spatial = data.get("root", null)
		if root == null:
			Log.error("BAKE", "no root for " + id)
			continue
		_own(root, root)
		var packed := PackedScene.new()
		var err := packed.pack(root)
		if err != OK:
			Log.error("BAKE", "pack failed for %s: %d" % [id, err])
		else:
			var path: String = "res://maps/%s.tscn" % String(id)
			err = ResourceSaver.save(path, packed)
			Log.info("BAKE", "%s -> %s (err=%d, nodes=%d)" % [id, path, err, _count(root)])
		dummy.remove_child(root)
		root.free()
		yield(get_tree(), "idle_frame")
	dummy.queue_free()
	yield(get_tree(), "idle_frame")
	_done = true
	Log.info("BAKE", "all maps baked")
	get_tree().quit()


func _own(n: Node, root: Node) -> void:
	if n != root:
		n.owner = root
	for c in n.get_children():
		_own(c, root)


func _count(n: Node) -> int:
	var total := 1
	for c in n.get_children():
		total += _count(c)
	return total
