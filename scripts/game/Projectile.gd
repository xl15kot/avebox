extends Spatial
# RPG rocket.
#
# Flies nearly straight, trails a hot glow, and asks the shooter to resolve the
# area damage on impact (or after its lifetime). A projectile without a shooter
# is purely visual — used for remote copies so damage is not applied twice.

var vel := Vector3.ZERO
var life := 5.0
var shooter: Node = null
var blast := 80.0
var radius := 5.0

var _t := 0.0
var _mesh: MeshInstance = null
var _light: OmniLight = null


func _ready() -> void:
	set_as_toplevel(true)

	_mesh = MeshInstance.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.13
	sphere.height = 0.26
	sphere.radial_segments = 16
	sphere.rings = 8
	_mesh.mesh = sphere
	var mat := SpatialMaterial.new()
	mat.albedo_color = Color(1.0, 0.82, 0.45)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.58, 0.18)
	mat.emission_energy = 3.4
	mat.roughness = 0.25
	mat.flags_unshaded = true
	_mesh.material_override = mat
	_mesh.cast_shadow = GeometryInstance.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)

	_light = OmniLight.new()
	_light.light_color = Color(1.0, 0.62, 0.28)
	_light.light_energy = 1.8
	_light.omni_range = 4.5
	_light.shadow_enabled = false
	add_child(_light)


func _process(delta: float) -> void:
	if vel.length_squared() < 0.0001:
		return
	vel.y -= 4.0 * delta
	_t += delta
	var from := translation
	var to := translation + vel * delta
	var excluded: Array = []
	if shooter != null and is_instance_valid(shooter):
		excluded.append(shooter)
	var hit := get_world().direct_space_state.intersect_ray(from, to, excluded)
	if not hit.empty():
		_detonate(hit["position"])
		return
	translation = to
	_mesh.rotation = Vector3(_t * 7.0, _t * 5.0, 0.0)
	if _t >= life:
		_detonate(translation)


func _detonate(pos: Vector3) -> void:
	Log.debug("PROJ", "detonate %.1f %.1f %.1f" % [pos.x, pos.y, pos.z])
	if shooter != null and is_instance_valid(shooter):
		if shooter.has_method("explode_at"):
			shooter.explode_at(pos, blast, radius)
		elif shooter.has_method("_explode"):
			shooter._explode(pos, blast, radius)
	queue_free()
