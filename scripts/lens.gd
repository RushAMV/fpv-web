class_name FpvLens
extends CanvasLayer

## Drives the FPV camera post effect and converts world points to lens positions.

const FISHEYE := 0.6
const SHUTTER := 0.014  # seconds the virtual shutter stays open

var drone: FpvDrone
var fuse: FpvFuse
var signal_loss: FpvSignalLoss
var _rect: ColorRect
var _mat: ShaderMaterial
var _last: Transform3D
var _has_last: bool = false


func _ready() -> void:
	layer = 0
	process_priority = 10  # after everything has moved
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/fpv_lens.gdshader")
	_mat.set_shader_parameter("fisheye", FISHEYE)
	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.material = _mat
	add_child(_rect)
	fuse = FpvFuse.new()
	fuse.visible = false
	add_child(fuse)
	signal_loss = FpvSignalLoss.new()
	add_child(signal_loss)


func set_low_quality(level: int) -> void:
	_mat.set_shader_parameter("taps", 12 if level == 0 else (8 if level == 1 else 5))


func _process(delta: float) -> void:
	if drone == null or drone.camera == null:
		return
	fuse.drone = drone
	fuse.visible = drone.strike != null and not drone.crashed_state
	_mat.set_shader_parameter("grade", drone.world.grade)
	_mat.set_shader_parameter("goggles", drone.world.goggles)
	var now := drone.camera.global_transform
	_mat.set_shader_parameter("tan_half", _tan_half())
	# A jump (reset) or a stalled frame must not smear the whole screen.
	if not _has_last or delta > 0.2 or now.origin.distance_to(_last.origin) > 4.0:
		_last = now
	_has_last = true
	var to_prev := _last.affine_inverse() * now
	_mat.set_shader_parameter("to_prev", to_prev.basis)
	_mat.set_shader_parameter("to_prev_offset", to_prev.origin)
	_mat.set_shader_parameter("up_view", now.basis.inverse() * Vector3.UP)
	var ground := drone.world.ground_height(now.origin.x, now.origin.z)
	_mat.set_shader_parameter("height", maxf(now.origin.y - ground, 0.15))
	_mat.set_shader_parameter("blur", drone.motion_blur * SHUTTER / maxf(delta, 0.002))
	_last = now


func _tan_half() -> Vector2:
	var view := _rect.size
	var t := tan(deg_to_rad(drone.camera.fov) * 0.5)
	return Vector2(t * view.x / maxf(view.y, 1.0), t)


## Where a camera-space point (z < 0) shows up on screen after the fisheye.
func to_screen(local: Vector3) -> Vector2:
	var tan_half := _tan_half()
	var src := Vector2(local.x, -local.y) / (-local.z * tan_half)
	var diag := tan_half.length()
	var corner := atan(diag)
	var target := (src * tan_half).length() / diag
	var lo := 0.0
	var hi := 1.5 / corner
	for i in 18:
		var mid := (lo + hi) * 0.5
		if lerpf(mid, tan(mid * corner) / diag, FISHEYE) < target:
			lo = mid
		else:
			hi = mid
	return (src * (lo / maxf(target, 0.0001)) * 0.5 + Vector2(0.5, 0.5)) * _rect.size
