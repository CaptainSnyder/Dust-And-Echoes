extends Node3D
class_name Projectile

## How many execution phases this shot gets to connect before it's considered
## a definite miss and removed. Replaces a distance-based cutoff — since
## ballistics have no range limit now, distance alone doesn't mean much.
const MAX_EXECUTION_PHASES: int = 3

var _velocity: Vector3
var _damage: float
var _exclude_rid: RID
var _phases_completed: int = 0

func setup(target_position: Vector3, speed: float, damage: float, exclude_rid: RID = RID()) -> void:
	_velocity = (target_position - global_position).normalized() * speed
	_damage = damage
	_exclude_rid = exclude_rid
	_create_visual()
	TurnManager.turn_phase_changed.connect(_on_turn_phase_changed)

func _create_visual() -> void:
	var mesh_instance := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.15
	sphere.height = 0.3
	mesh_instance.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.6, 0.1)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.5, 0.0)
	mesh_instance.material_override = mat
	add_child(mesh_instance)

## Every execution phase that ends while this shot is still alive counts as
## one of its 3 chances to connect — after the 3rd, it's a definite miss.
func _on_turn_phase_changed(is_executing: bool) -> void:
	if is_executing:
		return
	_phases_completed += 1
	if _phases_completed >= MAX_EXECUTION_PHASES:
		queue_free()

func _physics_process(delta: float) -> void:
	# Frozen during planning — time isn't passing for anything else either, so
	# a projectile mid-flight shouldn't keep closing distance while the player
	# is just sitting in the planning phase.
	if not TurnManager.is_executing_turn:
		return

	var step: Vector3 = _velocity * delta
	var space_state := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(global_position, global_position + step)
	if _exclude_rid.is_valid():
		query.exclude = [_exclude_rid]
	var result := space_state.intersect_ray(query)

	if not result.is_empty():
		_apply_damage_to_collider(result.collider, result.position)
		queue_free()
		return

	global_position += step

func _apply_damage_to_collider(collider: Object, hit_position: Vector3) -> void:
	var ship := WeaponUtil.find_ship_ancestor(collider)
	if ship == null:
		return
	var health_comp: Node = ship.get_node_or_null("HealthComponent")
	if health_comp == null:
		return
	var local_hit_point: Vector3 = ship.to_local(hit_position)
	var facing: int = health_comp.facing_from_local_direction(local_hit_point.normalized())
	health_comp.apply_damage(facing, _damage, HealthComponent.DamageType.BALLISTIC)
