extends Spatial
# Просто вращающаяся камера для фона главного меню.

var _cam: Camera
var _t := 0.0


func _ready() -> void:
	_cam = get_node_or_null("Camera")
	if _cam == null:
		_cam = Camera.new()
		_cam.name = "Camera"
		add_child(_cam)
	_cam.current = true
	_cam.fov = 62.0
	_cam.far = 400.0
	_place_camera(0.0)


func _process(delta: float) -> void:
	_t += delta
	_place_camera(_t * 0.045)


func _place_camera(ang: float) -> void:
	if _cam == null:
		return
	var r := 17.0
	var pos := Vector3(cos(ang) * r, 5.2 + sin(ang * 1.7) * 1.2, sin(ang) * r)
	_cam.translation = pos
	_cam.look_at(Vector3(0, 2.0, 0), Vector3.UP)
