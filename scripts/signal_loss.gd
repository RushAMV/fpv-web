class_name FpvSignalLoss
extends Control

## What the pilot sees when the drone hits: a flash, a dead feed, CAM DISCONNECTED.

const FLASH := 0.10
const DEAD := 0.62  # the picture is completely gone until here
const BACK := 0.95

var is_dead: bool = false
var _time: float = 99.0
var _soft: bool = false  # torn bands instead of a dead feed
var _linked: float = 0.0
var _rect: ColorRect
var _mat: ShaderMaterial
var _font: SystemFont
var _sound: AudioStreamPlayer


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/signal_loss.gdshader")
	_rect = ColorRect.new()
	_rect.material = _mat
	_rect.mouse_filter = MOUSE_FILTER_IGNORE
	_rect.show_behind_parent = true
	_rect.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_rect)
	_font = SystemFont.new()
	_font.font_names = PackedStringArray(["OCR A Extended", "Consolas", "Menlo", "Roboto Mono", "monospace"])
	_font.font_weight = 700
	_sound = AudioStreamPlayer.new()
	_sound.stream = load("res://assets/signal_lost.wav")
	add_child(_sound)
	_rect.visible = false


func lose() -> void:
	_soft = false
	_time = 0.0
	_linked = 0.0
	_sound.play()
	_update()


## A plain crash: no blast, the picture only breaks up for a moment.
func glitch() -> void:
	lose()
	_soft = true
	_update()


## The next drone's camera comes up.
func link() -> void:
	_time = DEAD + 0.08
	_linked = 1.3
	_update()


func clear() -> void:
	_time = 99.0
	_linked = 0.0
	_sound.stop()
	_update()


func _process(delta: float) -> void:
	if _time > 90.0 and _linked <= 0.0:
		return
	_time += delta
	_linked = maxf(0.0, _linked - delta)
	_update()


func _update() -> void:
	is_dead = _time < BACK
	_rect.visible = is_dead
	_mat.set_shader_parameter("flash", smoothstep(FLASH * 1.7, 0.0, _time - FLASH * 0.4))
	_mat.set_shader_parameter("amount", 0.0 if _time < 0.03 else 1.0 - smoothstep(DEAD, BACK, _time))
	_mat.set_shader_parameter("beat", floorf(_time * 22.0) + 3.0)
	if _soft:
		# Some torn bands while the drone tumbles, one burst of static at the cut.
		var burst := smoothstep(0.34, 0.42, _time) * (1.0 - smoothstep(0.52, 0.72, _time))
		var torn := 0.30 if _time < 0.42 else 0.0
		is_dead = false
		_rect.visible = _time < 0.72
		_mat.set_shader_parameter("flash", 0.0)
		_mat.set_shader_parameter("amount", maxf(torn, burst))
	queue_redraw()


func _draw() -> void:
	if _linked > 0.0:
		if _linked > 0.35 or fmod(_linked, 0.12) > 0.06:
			_label("CAM CONNECTED", Color(0.22, 0.92, 0.48))
	elif not _soft and _time > FLASH and _time < 1.7 and fmod(_time, 0.5) < 0.42:
		_label("CAM DISCONNECTED", Color(0.86, 0.10, 0.10))


func _label(text: String, color: Color) -> void:
	var unit := size.y / 720.0
	var points := int(27.0 * unit)
	var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	var stretch := Vector2(1.45, 0.86)
	var at := Vector2(size.x * 0.5 - width * stretch.x * 0.5, size.y * 0.53)
	for ghost: Array in [[3.0, 0.30], [-2.0, 0.25], [0.0, 1.0]]:
		draw_set_transform(at + Vector2(ghost[0] * unit, 0.0), 0.0, stretch)
		draw_string(_font, Vector2.ZERO, text, HORIZONTAL_ALIGNMENT_LEFT, -1, points, Color(color, ghost[1]))
	draw_set_transform(Vector2.ZERO)
