extends Weapon
class_name BallisticWeapon

@export var damage: float = 8.0
@export var projectile_speed: float = 40.0
## Max random deviation from a perfect shot, in degrees — unlike the laser's
## direct line, ballistics aren't guaranteed to land dead-on.
@export var spread_degrees: float = 5.0

## fire_cooldown is inherited from Weapon (default 0.5s) — that was never
## actually tuned for ballistics specifically, and combined with 4-8 mounts per
## ship it meant a single turn could unload 10+ shots per gun. ~2 shots/turn
## per weapon is a much more sane baseline.
##
## range_limited is off: a ballistic shot doesn't lose effectiveness over
## distance in space — nothing's stopping the projectile from continuing to
## travel, so a hit at range hurts exactly as much as a hit point-blank. It
## just takes longer to arrive (see Projectile, which now pauses during
## planning and can span multiple turns to reach a distant target).
func _init() -> void:
	fire_cooldown = 2.5
	range_limited = false

func _get_debug_color() -> Color:
	return Color(1.0, 0.6, 0.1)

func _fire(target_position: Vector3) -> void:
	var to_target: Vector3 = target_position - global_position
	var distance: float = to_target.length()
	var direction: Vector3 = to_target.normalized() if distance > 0.001 else -global_transform.basis.z

	var spread_direction: Vector3 = _apply_random_spread(direction, spread_degrees)
	var aim_point: Vector3 = global_position + spread_direction * max(distance, 1.0)

	var projectile := Projectile.new()
	get_tree().current_scene.add_child(projectile)
	projectile.global_position = global_position
	projectile.setup(aim_point, projectile_speed, damage, _get_own_ship_click_body_rid())

## Rotates `direction` by a random angle (0 to max_degrees) around a randomly
## oriented perpendicular axis, giving an even cone of spread rather than a
## bias toward any one side.
func _apply_random_spread(direction: Vector3, max_degrees: float) -> Vector3:
	if max_degrees <= 0.0:
		return direction
	var arbitrary: Vector3 = Vector3.UP if abs(direction.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	var perpendicular: Vector3 = direction.cross(arbitrary).normalized()
	var random_axis: Vector3 = perpendicular.rotated(direction, randf() * TAU)
	var random_angle: float = deg_to_rad(randf_range(0.0, max_degrees))
	return direction.rotated(random_axis, random_angle).normalized()
