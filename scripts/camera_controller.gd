extends Camera3D

## How fast the camera pans across the ground plane, units/sec.
@export var move_speed: float = 15.0
## Mouse-look sensitivity while right-click is held, degrees per pixel.
@export var look_sensitivity: float = 0.15
## Below this much mouse movement, a right-click release counts as a click
## (for focus-fire targeting) rather than a look-around drag.
@export var drag_threshold_pixels: float = 6.0
## How long a "glide to ship" camera move takes.
@export var glide_duration: float = 1.0
## Offset from the target ship the camera settles at — same rough framing the
## level starts with, so a glide always arrives at a sane viewing distance
## instead of ending up jammed against the hull.
@export var glide_offset: Vector3 = Vector3(0, 15, 20)

var _rotating: bool = false
var _yaw: float = 0.0
var _pitch: float = 0.0
var _right_press_pos: Vector2 = Vector2.ZERO

var _gliding: bool = false
var _glide_start: Vector3 = Vector3.ZERO
var _glide_target: Vector3 = Vector3.ZERO
var _glide_elapsed: float = 0.0

func _ready() -> void:
	_yaw = rotation_degrees.y
	_pitch = rotation_degrees.x
	TurnManager.camera_focus_requested.connect(_on_camera_focus_requested)

func _on_camera_focus_requested(target_position: Vector3) -> void:
	_glide_start = global_position
	_glide_target = target_position + glide_offset
	_glide_elapsed = 0.0
	_gliding = true

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed:
			_rotating = true
			_right_press_pos = event.position
		else:
			_rotating = false
			if event.position.distance_to(_right_press_pos) < drag_threshold_pixels:
				_handle_right_click(event.position)
	elif event is InputEventMouseMotion and _rotating:
		_yaw -= event.relative.x * look_sensitivity
		_pitch -= event.relative.y * look_sensitivity
		_pitch = clamp(_pitch, -89.0, 89.0)
		rotation_degrees = Vector3(_pitch, _yaw, 0.0)

func _process(delta: float) -> void:
	var move_input := Vector2.ZERO  # x = right/left, y = forward/back
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move_input.y += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move_input.y -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move_input.x += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move_input.x -= 1.0

	var vertical_input: float = 0.0
	if Input.is_key_pressed(KEY_SPACE):
		vertical_input += 1.0
	if Input.is_key_pressed(KEY_CTRL):
		vertical_input -= 1.0

	# Touching any movement key hands control back immediately rather than
	# fighting the glide — pressing W mid-glide should feel like "take over
	# now," not get silently overridden until the glide finishes.
	if _gliding and (move_input.length() > 0.0 or vertical_input != 0.0):
		_gliding = false

	if _gliding:
		_glide_elapsed += delta
		var t: float = clamp(_glide_elapsed / glide_duration, 0.0, 1.0)
		var eased_t: float = 1.0 - pow(1.0 - t, 3)  # ease-out: quick start, gentle settle
		global_position = _glide_start.lerp(_glide_target, eased_t)
		if t >= 1.0:
			_gliding = false
		return

	if move_input.length() > 0.0:
		move_input = move_input.normalized()
		var forward: Vector3 = -global_transform.basis.z
		forward.y = 0.0
		forward = forward.normalized()
		var right: Vector3 = global_transform.basis.x
		right.y = 0.0
		right = right.normalized()
		global_position += (forward * move_input.y + right * move_input.x) * move_speed * delta

	if vertical_input != 0.0:
		global_position.y += vertical_input * move_speed * delta

## A right-click (not a drag) on a valid ship sets it as the focus-fire target
## for whichever ship is currently selected.
func _handle_right_click(screen_pos: Vector2) -> void:
	var ray_origin: Vector3 = project_ray_origin(screen_pos)
	var ray_end: Vector3 = ray_origin + project_ray_normal(screen_pos) * 1000.0
	var query := PhysicsRayQueryParameters3D.create(ray_origin, ray_end)
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	if result.is_empty():
		return

	var target_ship := WeaponUtil.find_ship_ancestor(result.collider)
	if target_ship == null:
		return

	for s in get_tree().get_nodes_in_group("ships"):
		if s.is_selected():
			s.set_focus_target(target_ship)
