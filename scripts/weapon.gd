extends Node3D
class_name Weapon

@export var fire_cooldown: float = 0.5
## Cone of fire, centered on this weapon's forward direction. Auto-fire won't
## trigger against a target outside this arc.
@export var fire_arc_degrees: float = 120.0
## Max engagement distance — only enforced if range_limited is true. A laser's
## beam has a real falloff point where it visually can't reach; a ballistic
## shot doesn't lose effectiveness over distance in space, it just takes longer
## to arrive, so BallisticWeapon turns this check off entirely.
@export var range: float = 200.0
@export var range_limited: bool = true

var _cooldown_remaining: float = 0.0
var _debug_cone: MeshInstance3D

func _ready() -> void:
	_setup_debug_visuals()
	TurnManager.turn_phase_changed.connect(func(_is_executing: bool): _update_cone_visibility())
	TurnManager.show_turret_cones_changed.connect(func(_enabled: bool): _update_cone_visibility())

## Cone is visible only outside the execution phase (so it doesn't compete with
## the actual beam/projectiles) and only when the player hasn't toggled it off.
## The small mount marker is unaffected either way.
func _update_cone_visibility() -> void:
	if _debug_cone != null:
		_debug_cone.visible = not TurnManager.is_executing_turn and TurnManager.show_turret_cones

func _process(delta: float) -> void:
	_cooldown_remaining = max(0.0, _cooldown_remaining - delta)

func can_fire() -> bool:
	return _cooldown_remaining <= 0.0

func is_in_arc(target_position: Vector3) -> bool:
	var to_target: Vector3 = target_position - global_position
	if to_target.length() < 0.001:
		return true
	var forward: Vector3 = -global_transform.basis.z
	var angle: float = rad_to_deg(forward.angle_to(to_target.normalized()))
	return angle <= fire_arc_degrees / 2.0

func is_in_range(target_position: Vector3) -> bool:
	return global_position.distance_to(target_position) <= range

## What targeting/firing should actually check — arc alone isn't enough, since
## it says nothing about distance.
func can_engage(target_position: Vector3) -> bool:
	if range_limited and not is_in_range(target_position):
		return false
	return is_in_arc(target_position)

## Safe to call every frame — no-ops on cooldown or if the target can't be engaged.
func try_fire_at(target_position: Vector3) -> void:
	if not can_fire() or not can_engage(target_position):
		return
	var ship := _get_own_ship()
	var fire_rate_mult: float = ship.get_weapon_fire_rate_multiplier() if ship != null else 1.0
	_cooldown_remaining = fire_cooldown / fire_rate_mult
	_fire(target_position)

## Override in subclasses.
func _fire(_target_position: Vector3) -> void:
	pass

## The Ship this weapon is mounted on, or null if somehow parented to
## something else (shouldn't happen outside tests/editor previews).
func _get_own_ship() -> Ship:
	var parent := get_parent()
	return parent if parent is Ship else null

## The RID of this weapon's own ship's hitbox, so firing raycasts/projectiles
## can exclude it and never self-hit the hull they're mounted on.
func _get_own_ship_click_body_rid() -> RID:
	var ship := _get_own_ship()
	if ship != null:
		var own_body: StaticBody3D = ship.get_click_body()
		if own_body != null:
			return own_body.get_rid()
	return RID()

## Override in subclasses so each weapon type's debug cone/marker matches its
## actual firing color (e.g. laser blue vs. ballistic orange).
func _get_debug_color() -> Color:
	return Color(1.0, 1.0, 0.0)

## Debug-only, for now: a small marker at the mount point, plus a transparent
## cone matching fire_arc_degrees so the firing cone is actually visible.
## Player ships only — no reason to expose AI firing cones to the player.
func _setup_debug_visuals() -> void:
	var parent := get_parent()
	if parent is Ship and not parent.is_player_controlled:
		return

	var debug_color: Color = _get_debug_color()

	var marker := MeshInstance3D.new()
	var marker_mesh := SphereMesh.new()
	marker_mesh.radius = 0.2
	marker_mesh.height = 0.4
	marker.mesh = marker_mesh
	var marker_mat := StandardMaterial3D.new()
	marker_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	marker_mat.albedo_color = debug_color
	marker_mat.emission_enabled = true
	marker_mat.emission = debug_color
	marker.material_override = marker_mat
	add_child(marker)

	var cone_length: float = 8.0
	var half_angle_rad: float = deg_to_rad(fire_arc_degrees / 2.0)
	var base_radius: float = cone_length * tan(half_angle_rad)

	var cone := MeshInstance3D.new()
	var cone_mesh := CylinderMesh.new()
	cone_mesh.top_radius = 0.0
	cone_mesh.bottom_radius = base_radius
	cone_mesh.height = cone_length
	cone_mesh.radial_segments = 24
	cone.mesh = cone_mesh
	# Apex at the mount's own origin, base flaring out along local forward (-Z).
	cone.position = Vector3(0, 0, -cone_length / 2.0)
	cone.transform.basis = Basis(Quaternion(Vector3.UP, Vector3.BACK))

	var cone_mat := StandardMaterial3D.new()
	cone_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cone_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cone_mat.albedo_color = Color(debug_color.r, debug_color.g, debug_color.b, 0.05)
	cone_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	cone.material_override = cone_mat
	add_child(cone)
	_debug_cone = cone
	_update_cone_visibility()
