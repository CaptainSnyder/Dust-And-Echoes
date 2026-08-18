extends Node
class_name DeploymentManager

## Runs the Fleet Deployment phase: the enemy fleet lines up immediately in a
## chosen Formation, while the player places their own ships one at a time by
## clicking a roster entry (see DeploymentPanel) and clicking a spot on the
## field — both fleets are frozen (no planning, no Commit Actions) until every
## player ship is placed.
const SHIP_SCENE: PackedScene = preload("res://ship.tscn")

@export var player_fleet_size: int = 10
@export var player_zone_center: Vector3 = Vector3(0, 0, 150)
## Horizontal (X/Z) extent of the deployment zone.
@export var player_zone_radius: float = 70.0
## Vertical (Y) extent — set equal to player_zone_radius for a true sphere, or
## smaller for a flattened oval. Either way, ships can now be placed anywhere
## inside the volume, not just on the ground plane.
@export var player_zone_vertical_radius: float = 40.0
## Formation used by auto_deploy_player_fleet() — same idea as enemy_formation,
## for quickly getting into a test fight without manually placing each ship.
@export var player_formation: Formation.Type = Formation.Type.RANDOM

@export var enemy_fleet_size: int = 10
@export var enemy_zone_center: Vector3 = Vector3(0, 0, -150)
@export var enemy_zone_radius: float = 70.0
@export var enemy_zone_vertical_radius: float = 40.0
@export var enemy_formation: Formation.Type = Formation.Type.RANDOM
## How far one scroll-wheel notch raises/lowers the ship being placed.
@export var placement_height_step: float = 4.0
## Minimum distance apart when Formation.Type.RANDOM scatters ships — a ship's
## own collision_radius is ~6.1 (see Ship._ready()), so two ships need >~12.3
## units between them or they'd already be overlapping the instant deployment
## ends; this leaves real clearance instead of just clearing that floor.
@export var random_placement_min_spacing: float = 30.0

## Emitted whenever the undeployed roster count changes, so DeploymentPanel
## can rebuild its ship-list buttons.
signal roster_changed(remaining: int)

var _placing_ship: Ship = null
var _undeployed_count: int = 0
var _placing_height_offset: float = 0.0
## Used only to read a ground-referenced X/Z from the mouse; height comes from
## _placing_height_offset instead, not from where this plane intersects.
var _ground_plane := Plane(Vector3.UP, 0.0)

func _ready() -> void:
	_undeployed_count = player_fleet_size
	# Main is still busy setting up its own children during this _ready() —
	# add_child() on it right now would fail, so push the actual spawning to
	# the next idle frame instead.
	call_deferred("_deferred_setup")

func get_remaining() -> int:
	return _undeployed_count

func _deferred_setup() -> void:
	_create_zone_visual(player_zone_center, player_zone_radius, player_zone_vertical_radius, Color(0.3, 0.6, 1.0))
	_create_zone_visual(enemy_zone_center, enemy_zone_radius, enemy_zone_vertical_radius, Color(1.0, 0.3, 0.3))
	_spawn_enemy_fleet()
	roster_changed.emit(_undeployed_count)
	if player_fleet_size <= 0:
		TurnManager.complete_deployment()

func _spawn_enemy_fleet() -> void:
	var offsets: Array[Vector3]
	if enemy_formation == Formation.Type.RANDOM:
		offsets = _random_offsets(enemy_fleet_size, enemy_zone_radius, enemy_zone_vertical_radius)
	else:
		offsets = Formation.get_offsets(enemy_formation, enemy_fleet_size)
	for i in enemy_fleet_size:
		var ship: Ship = SHIP_SCENE.instantiate()
		ship.name = "EnemyShip%d" % (i + 1)
		ship.ai_controlled = true
		ship.is_player_controlled = false
		get_parent().add_child(ship)
		ship.global_position = enemy_zone_center + offsets[i]
		_face_toward(ship, player_zone_center)

## Scatters `count` points anywhere inside an ellipsoid (radius horizontally,
## vertical_radius vertically) — genuinely random, not a shape/grid, with the
## only constraint being a minimum distance from every point already placed
## in this batch, so "100% random" doesn't casually spawn two ships stacked
## on top of each other.
func _random_offsets(count: int, radius: float, vertical_radius: float) -> Array[Vector3]:
	var offsets: Array[Vector3] = []
	for i in count:
		var candidate: Vector3 = _random_point_in_ellipsoid(radius, vertical_radius)
		var attempts: int = 0
		while attempts < 30 and _too_close_to_any(candidate, offsets):
			candidate = _random_point_in_ellipsoid(radius, vertical_radius)
			attempts += 1
		offsets.append(candidate)
	return offsets

func _too_close_to_any(point: Vector3, others: Array[Vector3]) -> bool:
	for o in others:
		if point.distance_to(o) < random_placement_min_spacing:
			return true
	return false

## Rejection-sampled uniform point inside a unit sphere, then scaled per-axis
## into the ellipsoid — same technique as _clamp_to_zone's scaled-space idea,
## just for sampling instead of clamping.
func _random_point_in_ellipsoid(radius: float, vertical_radius: float) -> Vector3:
	var p := Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0))
	var tries: int = 0
	while p.length_squared() > 1.0 and tries < 20:
		p = Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0))
		tries += 1
	return Vector3(p.x * radius, p.y * vertical_radius, p.z * radius)

## Places every remaining undeployed player ship at once, using player_formation
## (RANDOM by default) instead of the click-and-place flow — for quickly
## getting into a test fight without manually placing each ship every time.
func auto_deploy_player_fleet() -> void:
	if _placing_ship != null:
		cancel_placement()
	if _undeployed_count <= 0:
		return

	var offsets: Array[Vector3]
	if player_formation == Formation.Type.RANDOM:
		offsets = _random_offsets(_undeployed_count, player_zone_radius, player_zone_vertical_radius)
	else:
		offsets = Formation.get_offsets(player_formation, _undeployed_count)

	var already_deployed: int = player_fleet_size - _undeployed_count
	for i in _undeployed_count:
		var ship: Ship = SHIP_SCENE.instantiate()
		ship.name = "PlayerShip%d" % (already_deployed + i + 1)
		ship.ai_controlled = TurnManager.ai_override
		ship.is_player_controlled = true
		get_parent().add_child(ship)
		ship.global_position = player_zone_center + offsets[i]
		_face_toward(ship, enemy_zone_center)

	_undeployed_count = 0
	roster_changed.emit(_undeployed_count)
	TurnManager.complete_deployment()

## Called by DeploymentPanel when the player clicks an undeployed roster
## entry. Spawns the ship and hands its position to the mouse until
## confirm_placement() or cancel_placement() is called.
func begin_placing() -> void:
	if _placing_ship != null or _undeployed_count <= 0:
		return
	var ship: Ship = SHIP_SCENE.instantiate()
	ship.name = "PlayerShip%d" % (player_fleet_size - _undeployed_count + 1)
	ship.ai_controlled = TurnManager.ai_override
	ship.is_player_controlled = true
	get_parent().add_child(ship)
	ship.global_position = player_zone_center
	_face_toward(ship, enemy_zone_center)
	ship.set_preview_mode(true)
	_placing_ship = ship
	_placing_height_offset = 0.0

func _process(_delta: float) -> void:
	if _placing_ship == null:
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	var mouse_pos: Vector2 = get_viewport().get_mouse_position()
	var from: Vector3 = cam.project_ray_origin(mouse_pos)
	var dir: Vector3 = cam.project_ray_normal(mouse_pos)
	var hit = _ground_plane.intersects_ray(from, dir)
	if hit == null:
		return
	var target: Vector3 = hit + Vector3(0.0, _placing_height_offset, 0.0)
	_placing_ship.global_position = _clamp_to_zone(target)

func _unhandled_input(event: InputEvent) -> void:
	if _placing_ship == null:
		return
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				confirm_placement()
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_RIGHT:
				cancel_placement()
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_UP:
				_placing_height_offset += placement_height_step
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_DOWN:
				_placing_height_offset -= placement_height_step
				get_viewport().set_input_as_handled()

func confirm_placement() -> void:
	if _placing_ship == null:
		return
	_placing_ship.set_preview_mode(false)
	_placing_ship = null
	_undeployed_count -= 1
	roster_changed.emit(_undeployed_count)
	if _undeployed_count <= 0:
		TurnManager.complete_deployment()

func cancel_placement() -> void:
	if _placing_ship == null:
		return
	_placing_ship.queue_free()
	_placing_ship = null

## Clamps a point to lie within the player's ellipsoid deployment zone
## (player_zone_radius horizontally, player_zone_vertical_radius vertically) —
## scales into a unit-sphere space, clamps length there, then scales back.
func _clamp_to_zone(point: Vector3) -> Vector3:
	var offset: Vector3 = point - player_zone_center
	var scaled := Vector3(offset.x / player_zone_radius, offset.y / player_zone_vertical_radius, offset.z / player_zone_radius)
	if scaled.length() > 1.0:
		scaled = scaled.normalized()
		offset = Vector3(scaled.x * player_zone_radius, scaled.y * player_zone_vertical_radius, scaled.z * player_zone_radius)
	return player_zone_center + offset

func _face_toward(ship: Ship, target: Vector3) -> void:
	var dir: Vector3 = target - ship.global_position
	dir.y = 0.0
	if dir.length() < 0.01:
		return
	ship.global_transform.basis = Basis.looking_at(dir.normalized(), Vector3.UP)

## Translucent ellipsoid marking the deployment volume — radius controls the
## X/Z extent, vertical_radius the Y extent (equal values give a true sphere).
func _create_zone_visual(center: Vector3, radius: float, vertical_radius: float, color: Color) -> void:
	var mesh_instance := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = vertical_radius * 2.0
	sphere.radial_segments = 48
	sphere.rings = 24
	mesh_instance.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color.r, color.g, color.b, 0.08)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh_instance.material_override = mat
	get_parent().add_child(mesh_instance)
	mesh_instance.global_position = center
