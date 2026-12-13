extends StaticBody
# Shootable crate target.
#
# Hit -> warm flash and a small scale punch. Destroyed -> the crate becomes a
# tumbling physical chunk so the arena still reacts after the target is gone.
# The mesh and shape are created by World; this script only owns behaviour.

const FLASH_TIME := 0.45
const FLASH_MAX := 0.30

var max_health := 25.0
var health := 25.0
var base_color := Color(0.68, 0.20, 0.16)

var _flash := 0.0
var _toppled := false
var _mesh: MeshInstance = null
var _shape: CollisionShape = null
var _mat: SpatialMaterial = null


func _ready() -> void:
	health = max_health
	_mesh = get_node_or_null("Mesh") as MeshInstance
	_shape = get_node_or_null("Shape") as CollisionShape
	if _mesh != null:
		_mat = SpatialMaterial.new()
		_mat.albedo_color = base_color
		_mat.roughness = 0.66
		_mat.metallic = 0.05
		_mesh.material_override = _mat
	set_process(false)


func take_damage(d: float) -> void:
	if _toppled or d <= 0.0:
		return
	health -= d
	_flash = FLASH_TIME
	set_process(true)
	Log.debug("TARGET", "%s: -%.0f -> %.0f" % [name, d, health])
	if health <= 0.0:
		_toppled = true
		Log.game("target destroyed: " + name)
		collision_layer = 0
		collision_mask = 0
		if _shape != null:
			_shape.disabled = true
		_topple()


func _process(delta: float) -> void:
	_flash -= delta
	if _flash <= 0.0:
		if _mesh != null:
			_mesh.scale = Vector3.ONE
		if _mat != null:
			_mat.albedo_color = base_color
		set_process(false)
		return
	var k := clamp(_flash / FLASH_MAX, 0.0, 1.0)
	if _mat != null:
		_mat.albedo_color = base_color.linear_interpolate(Color(1.0, 0.94, 0.78), k)
	if _mesh != null:
		_mesh.scale = Vector3.ONE * (1.0 + _flash * 0.5)


func _topple() -> void:
	if _mesh == null:
		queue_free()
		return
	var parent := get_parent()
	if parent == null:
		parent = get_tree().current_scene
	_mesh.get_parent().remove_child(_mesh)
	var rb := RigidBody.new()
	rb.name = name + "_chunk"
	rb.collision_layer = 1 | 4
	rb.collision_mask = 1 | 4
	rb.mass = 8.0
	rb.add_child(_mesh)
	if _shape != null and _shape.shape != null:
		var col := CollisionShape.new()
		col.shape = _shape.shape.duplicate()
		rb.add_child(col)
	parent.add_child(rb)
	rb.global_transform = global_transform
	rb.linear_velocity = Vector3((randf() - 0.5) * 4.0, 3.0 + randf() * 3.0,
			(randf() - 0.5) * 4.0)
	rb.angular_velocity = Vector3(randf() * 6.0 - 3.0, randf() * 6.0 - 3.0,
			randf() * 6.0 - 3.0)
	queue_free()
