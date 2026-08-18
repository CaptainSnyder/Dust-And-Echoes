extends Weapon
class_name LaserWeapon

## Nerfed from 13.5 — ships (especially the 20/20-per-section hostiles) were
## getting deleted turn one between this and the ballistic rebalance.
@export var damage_per_second: float = 7.0
## range is inherited from Weapon (default 200.0) — no override needed here.
@export var charge_time: float = 1.0
@export var beam_radius: float = 0.2

enum State { IDLE, CHARGING, FIRING }

## Friendly beams stay blue; hostile beams read red at a glance so it's
## immediately obvious which side is shooting without having to track ship
## names or positions.
const FRIENDLY_COLOR := Color(0.2, 0.55, 1.0)
const FRIENDLY_EMISSION := Color(0.15, 0.5, 1.0)
const HOSTILE_COLOR := Color(1.0, 0.15, 0.15)
const HOSTILE_EMISSION := Color(1.0, 0.1, 0.1)

var _state: State = State.IDLE
var _charge_elapsed: float = 0.0
var _beam_visual: MeshInstance3D
var _charge_visual: MeshInstance3D

func _ready() -> void:
	super._ready()
	_create_beam_visual()
	_create_charge_visual()
	TurnManager.turn_phase_changed.connect(_on_turn_phase_changed)

func _get_debug_color() -> Color:
	return _albedo_color()

func _albedo_color() -> Color:
	var ship := _get_own_ship()
	return HOSTILE_COLOR if ship != null and not ship.is_player_controlled else FRIENDLY_COLOR

func _emission_color() -> Color:
	var ship := _get_own_ship()
	return HOSTILE_EMISSION if ship != null and not ship.is_player_controlled else FRIENDLY_EMISSION

func _on_turn_phase_changed(is_executing: bool) -> void:
	# Every turn starts cold — charge progress doesn't carry over.
	if not is_executing:
		_reset_to_idle()

func _create_beam_visual() -> void:
	_beam_visual = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = beam_radius
	cyl.bottom_radius = beam_radius
	cyl.height = 1.0
	_beam_visual.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.albedo_color = _albedo_color()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.emission_enabled = true
	mat.emission = _emission_color()
	_beam_visual.material_override = mat
	# Child of the weapon itself, not current_scene — positioned with local
	# coordinates below, which avoids relying on global_transform working
	# correctly the instant this node exists.
	add_child(_beam_visual)
	_beam_visual.visible = false

func _create_charge_visual() -> void:
	_charge_visual = MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.1
	sphere.height = 0.2
	_charge_visual.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = _albedo_color()
	mat.emission_enabled = true
	mat.emission = _emission_color()
	_charge_visual.material_override = mat
	_charge_visual.visible = false
	add_child(_charge_visual)

## Overrides the base cooldown-gated try_fire_at entirely — a charge-then-sustain
## beam doesn't fit that model, so this runs its own state machine instead.
func try_fire_at(target_position: Vector3) -> void:
	if not can_engage(target_position):
		if _state != State.IDLE:
			print(get_parent().name, " laser: target left arc/range, resetting from ", State.keys()[_state])
		_reset_to_idle()
		return

	var delta: float = get_process_delta_time()
	var ship := _get_own_ship()
	# Emergency Power (Weapons) speeds up the charge and hits harder once
	# firing — charge_mult < 1.0 shortens the effective charge time.
	var charge_mult: float = ship.get_laser_charge_multiplier() if ship != null else 1.0
	var damage_mult: float = ship.get_laser_damage_multiplier() if ship != null else 1.0
	var effective_charge_time: float = charge_time * charge_mult

	match _state:
		State.IDLE:
			_state = State.CHARGING
			_charge_elapsed = 0.0
			_update_charge_visual(0.0)
			print(get_parent().name, " laser: target in arc, starting charge")
		State.CHARGING:
			_charge_elapsed += delta
			_update_charge_visual(_charge_elapsed / effective_charge_time)
			if _charge_elapsed >= effective_charge_time:
				_state = State.FIRING
				_charge_visual.visible = false
				print(get_parent().name, " laser: charge complete, now firing")
		State.FIRING:
			_fire_beam_tick(target_position, delta, damage_mult)

func _update_charge_visual(fraction: float) -> void:
	_charge_visual.visible = true
	_charge_visual.scale = Vector3.ONE * (1.0 + clamp(fraction, 0.0, 1.0) * 3.0)

func _fire_beam_tick(target_position: Vector3, delta: float, damage_mult: float = 1.0) -> void:
	var direction: Vector3 = (target_position - global_position).normalized()
	var end: Vector3 = global_position + direction * range
	var space_state := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(global_position, end)
	var own_body_rid: RID = _get_own_ship_click_body_rid()
	if own_body_rid.is_valid():
		query.exclude = [own_body_rid]
	var result := space_state.intersect_ray(query)

	var hit_point: Vector3 = result.position if not result.is_empty() else end
	_show_beam(hit_point)

	if not result.is_empty():
		_apply_damage_to_collider(result.collider, result.position, damage_per_second * delta * damage_mult)

## `end` is a world-space point; converted to this weapon's own local space so
## the beam mesh (a child of this node) can be positioned with local position/
## transform instead of global_position/global_transform — sidesteps the
## is_inside_tree() failure entirely, since local transform assignment doesn't
## need to walk up the parent chain the way global assignment does.
func _show_beam(end: Vector3) -> void:
	var local_end: Vector3 = to_local(end)
	var dist: float = local_end.length()
	if dist < 0.001:
		return
	var direction: Vector3 = local_end / dist

	var cyl: CylinderMesh = _beam_visual.mesh
	cyl.height = dist
	_beam_visual.position = local_end / 2.0
	_beam_visual.transform.basis = Basis(Quaternion(Vector3.UP, direction))
	_beam_visual.visible = true

func _apply_damage_to_collider(collider: Object, hit_position: Vector3, amount: float) -> void:
	var ship := WeaponUtil.find_ship_ancestor(collider)
	if ship == null:
		return
	var health_comp: Node = ship.get_node_or_null("HealthComponent")
	if health_comp == null:
		return
	var local_hit_point: Vector3 = ship.to_local(hit_position)
	var facing: int = health_comp.facing_from_local_direction(local_hit_point.normalized())
	health_comp.apply_damage(facing, amount, HealthComponent.DamageType.LASER)

func _reset_to_idle() -> void:
	if _state == State.IDLE:
		return
	_state = State.IDLE
	_charge_elapsed = 0.0
	_beam_visual.visible = false
	_charge_visual.visible = false
