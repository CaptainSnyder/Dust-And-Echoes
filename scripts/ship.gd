extends Node3D
class_name Ship

## Fired when this ship becomes selected (clicked while not already selected).
## The ship info panel listens for this to know what to display.
signal selected(ship: Ship)

## No ship can turn more than this in a single move, regardless of how much
## rotation the desired facing actually needs — a full 180° reversal takes at
## least two turns, not one instant snap. Fixed rather than a per-ship export
## for now, matching the earlier decision to remove maneuverability as a
## separate tunable stat; easy to make per-ship later if that's wanted.
const MAX_TURN_DEGREES_PER_MOVE: float = 100.0

## Max distance this ship can travel in one turn, and how fast it moves while executing (units/sec).
@export var speed: float = 40.0
## Degrees per scroll-wheel notch when manually adjusting queued facing.
@export var rotate_step_degrees: float = 10.0
## Units per scroll-wheel notch when adjusting queued height (Alt+scroll).
@export var height_step: float = 1.0
## World units the queued target moves per pixel of mouse motion while dragging.
@export var drag_sensitivity: float = 0.05
## Max visual roll/tilt while turning, applied proportionally to how much turn is
## left — full bank right as a move starts, leveling out as it settles on heading.
@export var max_bank_degrees: float = 20.0
## Starting shield/health for every one of the 6 sections (Front/Back/Left/Right/Top/Bottom).
@export var starting_shield: float = 100.0
@export var starting_health: float = 100.0
## Ship-wide structural HP — only takes damage once a section's shield and hull are both gone.
@export var starting_true_hp: float = 300.0
## Which side this ship is on — drives targeting (ships only attack the other
## side), turret mount counts, ghost visibility, and debug cone visibility.
## Independent of who's actually deciding this ship's moves; see ai_controlled.
@export var is_player_controlled: bool = true
## Whether this ship's movement is decided by AI instead of mouse/keyboard input.
## Independent of is_player_controlled — a player-side ship can still be AI-flown
## (e.g. for watching two AI parties fight), and it'll still only target the
## opposing side, since that's governed by is_player_controlled, not this.
@export var ai_controlled: bool = false

## Emergency Power: diverting to a system boosts it for the turn it's used,
## then locks out re-use for EMERGENCY_POWER_COOLDOWN_TURNS turns after that —
## first-pass numbers, meant to be retuned once this has actually been
## playtested.
enum PowerSystem { NONE, WEAPONS, ENGINES, SHIELDS }
const EMERGENCY_POWER_COOLDOWN_TURNS: int = 1
const EMERGENCY_ENGINE_SPEED_MULT: float = 1.5
const EMERGENCY_WEAPON_FIRE_RATE_MULT: float = 1.3
const EMERGENCY_LASER_DAMAGE_MULT: float = 1.15
const EMERGENCY_LASER_CHARGE_MULT: float = 0.75
const EMERGENCY_SHIELD_DAMAGE_REDUCTION: float = 0.8

## Chosen during Planning, takes effect at the next Commit Actions.
var _queued_power_system: PowerSystem = PowerSystem.NONE
## What's actually boosted during the current (or most recently started)
## execution — cleared the moment that execution phase ends.
var _active_power_system: PowerSystem = PowerSystem.NONE
## Turns left before queue_power_system() will accept anything again.
var _power_cooldown_remaining: int = 0

var _is_selected: bool = false
var _queued_target: Vector3
var _has_queued_target: bool = false
var _has_manual_facing: bool = false
var _queued_final_basis: Basis
var _is_executing: bool = false
var _focus_target: Ship = null

const GHOST_COLOR_DRAGGING := Color(0.4, 0.8, 1.0, 0.35)
const GHOST_COLOR_LOCKED := Color(0.12, 0.22, 0.65, 0.5)
const GHOST_COLOR_CONFIRMED := Color(0.3, 1.0, 0.45, 0.35)
## Overrides any of the above whenever the queued placement is farther than
## this ship can reach in a single 6-second turn — the move is still legal,
## it just won't finish this turn (see _start_move()'s multi-turn handling).
const GHOST_COLOR_MULTI_TURN := Color(1.0, 0.85, 0.1, 0.45)

@onready var _visual: Node3D = $Visual
## The mesh duplicate — has the same baked local correction as _visual (e.g. the
## +90° fix for this hull), so it can't be look_at'd/rotated directly (that would
## overwrite the correction). _ghost_wrapper is the plain, uncorrected outer node
## that position/orientation logic actually operates on — mirrors how Ship itself
## is the outer node and _visual is the corrected child, so the same -Z-is-forward
## semantics apply to the ghost as apply to the real ship.
var _ghost: Node3D
var _ghost_wrapper: Node3D
var _ghost_materials: Array = []
## Overrides applied to this ship's own (non-ghost) visual while it's being
## positioned during Fleet Deployment — separate from _ghost_materials, which
## belong to the movement-order ghost, not the ship itself.
var _preview_materials: Array = []
var _click_body: StaticBody3D
var _weapons: Array = []
var health_component: HealthComponent
var _orbit_direction_sign: float = 1.0
## Recomputed each time a move starts, so any queued distance still takes exactly
## one turn's worth of time (TurnManager.TURN_DURATION_SECONDS) to complete.
var _execution_speed: float = 0.0
## Same idea for rotation: whatever angle this move needs to turn through gets
## spread across the same TURN_DURATION_SECONDS, so turning can never finish
## before movement does (previously a flat deg/sec rate could finish early,
## which read as "skating" — sliding in a straight line with no more turning).
var _execution_turn_rate: float = 0.0
var _move_total_turn_angle: float = 0.0
var _move_bank_peak: float = 0.0
## Where this ship will actually end up THIS turn — equal to _queued_target
## when the whole journey fits in one turn, otherwise a point along the way
## capped at get_effective_speed(). _queued_target itself is never shortened,
## so a multi-turn move just keeps re-approaching the same ultimate
## destination turn after turn until it's finally within reach.
var _this_turn_target: Vector3
## The visual mesh's geometric center, in this ship's local space — used as the
## pivot for ghost rotation so an off-center hull doesn't appear to translate
## when it's actually just spinning in place.
var _visual_local_center: Vector3 = Vector3.ZERO
## Radius of a sphere that fully contains this ship's visual bounds — used for
## ship-to-ship collision detection/avoidance. Computed from the same AABB as
## the click-collision box, so it always matches the actual model size.
var collision_radius: float = 5.0
## Set the moment this ship hits something during its current move, so a
## single collision can't be resolved twice (once from each ship's own check)
## and so a ship that's already crashed doesn't immediately register a second
## hit before its move is cleared. Reset at the start of every new move.
var _has_collided_this_move: bool = false

func _ready() -> void:
	add_to_group("ships")
	TurnManager.ship_registered.emit(self)
	_orbit_direction_sign = 1.0 if randf() > 0.5 else -1.0

	_ghost_wrapper = Node3D.new()
	_ghost_wrapper.name = "GhostWrapper"
	add_child(_ghost_wrapper)

	_ghost = _visual.duplicate()
	_ghost.name = "Ghost"
	_ghost_wrapper.add_child(_ghost)
	_make_translucent(_ghost)
	_update_ghost_visual_state()
	TurnManager.show_all_ghosts_changed.connect(func(_enabled: bool): _update_ghost_visual_state())
	TurnManager.ai_override_changed.connect(_on_ai_override_changed)
	TurnManager.turn_phase_changed.connect(_on_turn_phase_changed_power)

	var bounds: AABB = _compute_visual_aabb()
	_visual_local_center = bounds.get_center() - global_position
	collision_radius = bounds.size.length() / 2.0
	_setup_click_collision(bounds)
	_setup_weapons(bounds)
	_setup_shield_visual(bounds)

	health_component = HealthComponent.new()
	health_component.name = "HealthComponent"
	health_component.max_shield = starting_shield
	health_component.max_health = starting_health
	health_component.max_true_hp = starting_true_hp
	add_child(health_component)
	health_component.ship_destroyed.connect(_on_ship_destroyed)

	TurnManager.commit_actions_pressed.connect(_start_move)

## Enemy ships ignore this entirely — they're always ai_controlled regardless
## of the player-side override. Doesn't touch any in-flight order: a ship
## mid-execution just keeps carrying it out either way, this only changes who
## decides the NEXT one.
func _on_ai_override_changed(enabled: bool) -> void:
	if is_player_controlled:
		ai_controlled = enabled

## Emergency Power only actually boosts anything during the execution it was
## committed for — cleared the instant that ends, so a stale boost can't leak
## into the NEXT turn's planning decisions (e.g. the AI computing its next
## move with a speed bonus it's no longer entitled to, on cooldown or not).
func _on_turn_phase_changed_power(is_executing: bool) -> void:
	if is_executing:
		return
	_active_power_system = PowerSystem.NONE
	if health_component != null:
		health_component.damage_reduction = 1.0

## True while nothing is queued/active and the cooldown from the last use has
## fully elapsed.
func can_queue_power_system() -> bool:
	return not _is_executing and _power_cooldown_remaining <= 0

## Called by the player (ship info panel) or the AI. Clicking/choosing the
## system already queued cancels it instead — lets either side change its
## mind before Commit Actions without waiting out a cooldown for nothing.
func queue_power_system(system: PowerSystem) -> void:
	if not can_queue_power_system():
		return
	_queued_power_system = PowerSystem.NONE if _queued_power_system == system else system

func get_queued_power_system() -> PowerSystem:
	return _queued_power_system

func get_active_power_system() -> PowerSystem:
	return _active_power_system

func get_power_cooldown_remaining() -> int:
	return _power_cooldown_remaining

## Movement decisions (AI's move-distance choice, the player's drag-distance
## cap) all happen during Planning, before Commit Actions flips
## _queued_power_system into _active_power_system — so this has to check the
## QUEUED system, not the active one, or an Engines boost chosen this turn
## would never actually widen the move being planned for it. Weapon-side
## multipliers don't have this problem: firing only happens during execution,
## by which point _active_power_system is already correct.
func get_effective_speed() -> float:
	return speed * EMERGENCY_ENGINE_SPEED_MULT if _queued_power_system == PowerSystem.ENGINES else speed

func get_weapon_fire_rate_multiplier() -> float:
	return EMERGENCY_WEAPON_FIRE_RATE_MULT if _active_power_system == PowerSystem.WEAPONS else 1.0

func get_laser_damage_multiplier() -> float:
	return EMERGENCY_LASER_DAMAGE_MULT if _active_power_system == PowerSystem.WEAPONS else 1.0

func get_laser_charge_multiplier() -> float:
	return EMERGENCY_LASER_CHARGE_MULT if _active_power_system == PowerSystem.WEAPONS else 1.0

## Moves _queued_power_system into _active_power_system for the turn that's
## about to execute, and advances the cooldown clock. Called once per ship
## per Commit Actions, alongside (but independent of) movement — a ship with
## no queued move can still divert power, and vice versa.
func _advance_power_system() -> void:
	_active_power_system = _queued_power_system
	_queued_power_system = PowerSystem.NONE
	if _active_power_system != PowerSystem.NONE:
		_power_cooldown_remaining = EMERGENCY_POWER_COOLDOWN_TURNS
	elif _power_cooldown_remaining > 0:
		_power_cooldown_remaining -= 1
	if health_component != null:
		health_component.damage_reduction = EMERGENCY_SHIELD_DAMAGE_REDUCTION if _active_power_system == PowerSystem.SHIELDS else 1.0

func _make_translucent(node: Node) -> void:
	if node is MeshInstance3D and node.mesh != null:
		var ghost_material := StandardMaterial3D.new()
		ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ghost_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		for i in node.mesh.get_surface_count():
			node.set_surface_override_material(i, ghost_material)
		_ghost_materials.append(ghost_material)
	for child in node.get_children():
		_make_translucent(child)

func _apply_ghost_color(color: Color) -> void:
	for mat in _ghost_materials:
		mat.albedo_color = color

## Used by DeploymentManager: tints this ship's actual visual (not the ghost)
## light blue and translucent while its placement is still being chosen, then
## restores the normal hull material once confirmed.
func set_preview_mode(enabled: bool) -> void:
	if enabled:
		if _preview_materials.is_empty():
			_apply_preview_material(_visual)
		for mat in _preview_materials:
			mat.albedo_color = GHOST_COLOR_DRAGGING
	else:
		_clear_preview_material(_visual)
		_preview_materials.clear()

func _apply_preview_material(node: Node) -> void:
	if node is MeshInstance3D and node.mesh != null:
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		for i in node.mesh.get_surface_count():
			node.set_surface_override_material(i, mat)
		_preview_materials.append(mat)
	for child in node.get_children():
		_apply_preview_material(child)

func _clear_preview_material(node: Node) -> void:
	if node is MeshInstance3D and node.mesh != null:
		for i in node.mesh.get_surface_count():
			node.set_surface_override_material(i, null)
	for child in node.get_children():
		_clear_preview_material(child)

## Ghost color/visibility is a pure function of selection + lock state:
## dragging (selected, not locked) = light blue, locked (selected, locked) = dark
## blue, confirmed (deselected, still has a queued order) = green — and confirmed
## only ever shows for player ships, never AI, or it'd leak their planned moves.
## Whatever that state would be, a placement beyond one turn's reach shows
## yellow instead, live-updating as the ghost gets dragged further away.
func _update_ghost_visual_state() -> void:
	if _is_executing:
		_ghost_wrapper.visible = false
		return
	var multi_turn: bool = global_position.distance_to(_queued_target) > get_effective_speed()
	if _is_selected and not _has_queued_target:
		_ghost_wrapper.visible = true
		_apply_ghost_color(GHOST_COLOR_MULTI_TURN if multi_turn else GHOST_COLOR_DRAGGING)
	elif _is_selected and _has_queued_target:
		_ghost_wrapper.visible = true
		_apply_ghost_color(GHOST_COLOR_MULTI_TURN if multi_turn else GHOST_COLOR_LOCKED)
	elif not _is_selected and _has_queued_target and is_player_controlled and TurnManager.show_all_ghosts:
		_ghost_wrapper.visible = true
		_apply_ghost_color(GHOST_COLOR_MULTI_TURN if multi_turn else GHOST_COLOR_CONFIRMED)
	else:
		_ghost_wrapper.visible = false

func _compute_visual_aabb() -> AABB:
	var combined := AABB()
	var has_any := false
	var stack: Array = [_visual]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is MeshInstance3D and node.mesh != null:
			var world_aabb: AABB = node.global_transform * node.mesh.get_aabb()
			if has_any:
				combined = combined.merge(world_aabb)
			else:
				combined = world_aabb
				has_any = true
		for child in node.get_children():
			stack.append(child)
	return combined

## Builds a click-collision box automatically sized to the visual mesh's bounds,
## so this works regardless of which ship model is used. Also serves as the
## hittable target for weapons fire.
func _setup_click_collision(bounds: AABB) -> void:
	if bounds.size == Vector3.ZERO:
		return

	_click_body = StaticBody3D.new()
	_click_body.name = "ClickCollision"
	add_child(_click_body)

	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = bounds.size
	shape.shape = box
	shape.position = bounds.get_center() - global_position
	_click_body.add_child(shape)

## Purely atmospheric for now, not tied to actual shield strength — a soft,
## barely-there oval envelope around the hull. Sized off the same AABB as the
## click box, so it always fits regardless of hull size/shape.
func _setup_shield_visual(bounds: AABB) -> void:
	if bounds.size == Vector3.ZERO:
		return

	var shield_visual := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	var padding: float = 1.18
	sphere.radius = max(bounds.size.x, bounds.size.z) / 2.0 * padding
	sphere.height = bounds.size.y * padding * 1.5
	sphere.radial_segments = 24
	sphere.rings = 16
	shield_visual.mesh = sphere

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.65, 0.85, 1.0, 0.05)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	shield_visual.material_override = mat

	shield_visual.position = bounds.get_center() - global_position
	add_child(shield_visual)

enum MountFacing { FRONT, BACK, LEFT, RIGHT }

## Turret mounts are slots on the hull — "empty" until a weapon is assigned to
## them. Real assignment belongs to the Fleet Management phase, which doesn't
## exist yet, so for now every mount gets a default weapon auto-assigned just
## to keep combat testable. Player ships: 4 mounts per long side, 2 front, 2
## back (12 total). Hostile ships: 2 on every side (8 total).
func _setup_weapons(bounds: AABB) -> void:
	if bounds.size == Vector3.ZERO:
		return

	var half: Vector3 = bounds.size / 2.0
	var center_offset: Vector3 = bounds.get_center() - global_position

	var mount_counts: Dictionary
	if is_player_controlled:
		mount_counts = {MountFacing.FRONT: 2, MountFacing.BACK: 2, MountFacing.LEFT: 4, MountFacing.RIGHT: 4}
	else:
		mount_counts = {MountFacing.FRONT: 2, MountFacing.BACK: 2, MountFacing.LEFT: 2, MountFacing.RIGHT: 2}

	for facing in mount_counts.keys():
		var count: int = mount_counts[facing]
		for i in count:
			var t: float = (float(i) + 0.5) / float(count)
			var spread: float = lerp(-1.0, 1.0, t)
			var mount_position: Vector3
			var mount_rotation_y: float
			match facing:
				MountFacing.FRONT:
					mount_position = Vector3(center_offset.x + spread * half.x * 0.5, center_offset.y, center_offset.z - half.z * 0.9)
					mount_rotation_y = 0.0
				MountFacing.BACK:
					mount_position = Vector3(center_offset.x + spread * half.x * 0.5, center_offset.y, center_offset.z + half.z * 0.9)
					mount_rotation_y = 180.0
				MountFacing.LEFT:
					mount_position = Vector3(center_offset.x - half.x * 0.9, center_offset.y, center_offset.z + spread * half.z * 0.7)
					mount_rotation_y = 90.0
				MountFacing.RIGHT:
					mount_position = Vector3(center_offset.x + half.x * 0.9, center_offset.y, center_offset.z + spread * half.z * 0.7)
					mount_rotation_y = -90.0

			_spawn_default_weapon_at_mount(facing, mount_position, mount_rotation_y)

## Placeholder default until Fleet Management exists: front/back mounts get a
## laser, side mounts get a ballistic — arbitrary, easy to change once there's
## an actual assignment UI to reflect.
func _spawn_default_weapon_at_mount(facing: MountFacing, mount_position: Vector3, mount_rotation_y: float) -> void:
	var is_front_or_back: bool = facing == MountFacing.FRONT or facing == MountFacing.BACK
	var weapon: Weapon = LaserWeapon.new() if is_front_or_back else BallisticWeapon.new()
	add_child(weapon)
	weapon.position = mount_position
	weapon.rotation_degrees.y = mount_rotation_y
	weapon.fire_arc_degrees = 100.0 if is_front_or_back else 160.0
	_weapons.append(weapon)

## Lets external UI (the Command Panel's ship list) trigger the same selection
## a direct click on the ship would, without duplicating that logic.
## Called from the Command Panel's ship list. The info panel should always be
## able to show a ship's status regardless of who's flying it, so `selected`
## fires unconditionally — but the movement-order selection state
## (_is_selected, which drives the drag-ghost system) only actually engages
## for a ship the player can currently give orders to. Selecting an
## AI-controlled ship this way is view-only, which is exactly what "AI
## Override" toggled on needs: you can still check on a ship's health without
## the AI Override gate silently blocking the panel from showing anything.
func select_via_panel() -> void:
	if _is_executing:
		return
	if not ai_controlled and not _is_selected:
		_is_selected = true
		_update_ghost_visual_state()
	selected.emit(self)

func is_selected() -> bool:
	return _is_selected

## Lets weapons exclude their own ship's hitbox from firing raycasts, so a
## turret can't immediately re-hit the hull it's mounted on.
func get_click_body() -> StaticBody3D:
	return _click_body

func set_focus_target(target: Ship) -> void:
	if target != self:
		_focus_target = target

## If a focus target is set, every weapon tries for it specifically (a weapon that
## can't reach it due to arc just won't fire, matching what focus fire means).
## Otherwise, each weapon independently picks the nearest enemy *it* can actually
## hit — so a ship flanked on both sides has its port and starboard guns engage
## whichever attacker is on their own side, instead of every weapon idling because
## the single nearest enemy happens to be out of arc for most of them.
func _get_target_for_weapon(w: Weapon) -> Ship:
	if _focus_target != null and is_instance_valid(_focus_target):
		return _focus_target
	return _find_nearest_enemy_in_arc(w)

func _find_nearest_enemy_in_arc(w: Weapon) -> Ship:
	var enemies: Array = []
	for s in get_tree().get_nodes_in_group("ships"):
		if s != self and s.is_player_controlled != is_player_controlled:
			enemies.append(s)
	enemies.sort_custom(func(a, b): return global_position.distance_squared_to(a.global_position) < global_position.distance_squared_to(b.global_position))
	for e in enemies:
		if w.can_engage(e.global_position):
			return e
	return null

## Still used by AI movement planning, which cares about the single nearest enemy
## regardless of any weapon's arc.
func _find_nearest_enemy() -> Ship:
	var nearest: Ship = null
	var nearest_dist: float = INF
	for s in get_tree().get_nodes_in_group("ships"):
		if s == self or s.is_player_controlled == is_player_controlled:
			continue
		var d: float = global_position.distance_to(s.global_position)
		if d < nearest_dist:
			nearest_dist = d
			nearest = s
	return nearest

## Movement-decision target selection: biases toward already-damaged enemies
## (weighted against distance) rather than pure nearest, so allied AI ships
## naturally tend to pile onto the same target instead of splitting fire evenly
## — a cheap proxy for "concentration of fire" without needing real inter-ship
## coordination. Weapon auto-fire's own nearest-enemy fallback is untouched by
## this; it's specifically for movement/positioning decisions.
func _ai_choose_target() -> Ship:
	var best: Ship = null
	var best_score: float = INF
	for s in get_tree().get_nodes_in_group("ships"):
		if s == self or s.is_player_controlled == is_player_controlled:
			continue
		var dist: float = global_position.distance_to(s.global_position)
		var health_fraction: float = 1.0
		if s.health_component != null and s.health_component.max_true_hp > 0.0:
			health_fraction = s.health_component.true_hp / s.health_component.max_true_hp
		# Distance dominates at long range; being noticeably wounded (health_fraction
		# well under 1) meaningfully discounts the effective distance, without ever
		# letting a barely-scratched enemy jump ahead of a much closer one.
		var score: float = dist * (0.5 + 0.5 * health_fraction)
		if score < best_score:
			best_score = score
			best = s
	return best

## No ship has a top/bottom-mounted turret, so attacking from well above or
## below the target denies most of its arc-limited weapons a shot — a real,
## exploitable gap in the mount system, not just flavor. This is an ABSOLUTE
## world-space band, not an offset from the target's current altitude: two
## ships that both prefer "above" and chase target.y + offset every turn will
## each keep dragging the other's reference point higher, spiraling upward
## forever. Clamping to a fixed ceiling/floor is what actually stops that.
const MAX_ALTITUDE: float = 80.0
## How far a committed attack run carries a ship past its target before the
## next decision cycle has to turn back around for another pass.
const ATTACK_RUN_DISTANCE: float = 50.0
## Health fraction at which a ship gives up on disengaging and commits to
## ramming its target instead — it's already effectively dead, so trading
## itself for a hit that badly hurts (or kills) the enemy beats trying, and
## likely failing, to limp away.
const KAMIKAZE_HEALTH_THRESHOLD: float = 0.1
## True-HP damage dealt directly to BOTH ships on a collision, bypassing
## shields/hull entirely — a full-speed impact doesn't care which side of the
## ship it hit, it just breaks the ship. Comfortably more than a single
## weapon hit, so it reads as "crazy damage," not just another attack.
const COLLISION_DAMAGE: float = 200.0
## How far another ship's current position can come to this ship's planned
## path before ordinary (non-ramming) movement steers around it.
const COLLISION_AVOIDANCE_MARGIN: float = 10.0

## AI for ai_controlled ships:
## 1. Vertical arc-denial via MAX_ALTITUDE (see above).
## 2. Facing is set independently of travel direction (broadside-style, using
##    the same manual-facing system a player can set by hand) — keeps guns
##    trained on the target while maneuvering.
## 3. No standoff hold: once in range, a ship commits to a full-speed run that
##    carries it past the target and out the other side rather than damping
##    down to hover nearby — that overshoot is what forces a turn-around next
##    turn, producing actual strafing runs/fly-bys instead of two ships
##    settling into a static float against each other.
## 4. A badly damaged ship disengages — retreats from the target while still
##    facing it, rather than always pressing the attack regardless of health.
## 5. A ship at KAMIKAZE_HEALTH_THRESHOLD or below skips all of that and rams
##    instead — see the early-out below.
func _ai_decide_move() -> void:
	var target_ship := _ai_choose_target()
	if target_ship == null:
		return

	var health_fraction: float = 1.0
	if health_component != null and health_component.max_true_hp > 0.0:
		health_fraction = health_component.true_hp / health_component.max_true_hp

	# Already effectively dead — go for the kill instead of trying to run.
	# Straight line at the target's exact position (no arc-denial altitude
	# offset, no collision avoidance) and full speed the whole way: the
	# collision itself is the point, not something to steer around.
	if health_fraction <= KAMIKAZE_HEALTH_THRESHOLD:
		if can_queue_power_system():
			queue_power_system(PowerSystem.ENGINES)
		var to_target: Vector3 = target_ship.global_position - global_position
		var ram_direction: Vector3 = to_target.normalized() if to_target.length() > 0.01 else -global_transform.basis.z
		_queued_target = global_position + ram_direction * get_effective_speed()
		_ghost_wrapper.global_transform.basis = Basis.looking_at(ram_direction, Vector3.UP)
		_has_manual_facing = true
		_has_queued_target = true
		return

	var disengaging: bool = health_fraction < 0.3

	# This ship's own altitude preference (above vs below) stays consistent
	# turn to turn rather than flip-flopping, using the same per-ship trait
	# that already picks a consistent orbit direction.
	var altitude_sign: float = 1.0 if _orbit_direction_sign > 0.0 else -1.0
	var attack_point: Vector3 = target_ship.global_position
	attack_point.y = clamp(attack_point.y + 35.0 * altitude_sign, -MAX_ALTITUDE, MAX_ALTITUDE)

	var to_attack_point: Vector3 = attack_point - global_position
	var dist_to_attack_point: float = to_attack_point.length()
	var engagement_range: float = 10.0

	# Off cooldown, lean on whichever system actually matters right now:
	# Shields to help a fighting withdrawal survive, Engines to close distance
	# fast while still out of range, Weapons once actually in the fight. Not
	# hoarded — it grabs the boost the moment a sensible use comes up rather
	# than waiting for some "perfect" moment that may never arrive.
	if can_queue_power_system():
		if disengaging:
			queue_power_system(PowerSystem.SHIELDS)
		elif dist_to_attack_point > engagement_range:
			queue_power_system(PowerSystem.ENGINES)
		else:
			queue_power_system(PowerSystem.WEAPONS)

	var move_direction: Vector3
	var move_distance: float
	if disengaging:
		# Retreat along the horizontal away-from-target direction while keeping
		# the altitude offset — still denying the enemy's arcs on the way out.
		var horizontal_away: Vector3 = global_position - target_ship.global_position
		horizontal_away.y = 0.0
		move_direction = horizontal_away.normalized() if horizontal_away.length() > 0.01 else -global_transform.basis.z
		move_distance = get_effective_speed()
	elif dist_to_attack_point > engagement_range or dist_to_attack_point < 0.01:
		# Still closing to make contact — full speed, but don't overshoot past
		# the attack point before the run itself even starts.
		move_direction = to_attack_point.normalized() if dist_to_attack_point >= 0.01 else -global_transform.basis.z
		move_distance = min(get_effective_speed(), dist_to_attack_point) if dist_to_attack_point >= 0.01 else get_effective_speed()
	else:
		# In range — commit to carrying straight through the attack point
		# rather than holding station there: blend the approach vector with a
		# lateral component (this ship's consistent orbit side) so the run
		# curves alongside the target instead of colliding through its hull,
		# then keep going at full speed. Ending up well past the target is the
		# point — that's what forces next turn's decision to swing back
		# around for another pass.
		var approach_dir: Vector3 = to_attack_point.normalized() if dist_to_attack_point > 0.01 else -global_transform.basis.z
		var lateral_axis: Vector3 = approach_dir.cross(Vector3.UP)
		if lateral_axis.length() < 0.01:
			lateral_axis = global_transform.basis.x
		lateral_axis = lateral_axis.normalized() * _orbit_direction_sign
		move_direction = (approach_dir + lateral_axis * 0.8).normalized()
		move_distance = min(get_effective_speed(), ATTACK_RUN_DISTANCE)

	_queued_target = _avoid_collisions(global_position + move_direction * move_distance)

	# Face the target regardless of travel direction — even while retreating,
	# this is a fighting withdrawal, guns still tracking the threat.
	var to_target_now: Vector3 = target_ship.global_position - global_position
	if to_target_now.length() > 0.01:
		# _start_move() reads the final facing back out of _ghost_wrapper — same
		# shared source of truth the player-driven drag path uses, so this
		# doesn't need any special-casing there.
		_ghost_wrapper.global_transform.basis = Basis.looking_at(to_target_now.normalized(), Vector3.UP)
		_has_manual_facing = true

	_has_queued_target = true

## Nudges a planned destination away from any other ship whose current
## position sits too close to the straight-line path from here to there. This
## only knows about current positions, not where anyone else is about to move
## — a simultaneous-resolution approximation, not a guarantee — but it's
## enough to stop ordinary maneuvering from routinely plowing straight
## through another hull.
func _avoid_collisions(raw_target: Vector3) -> Vector3:
	var target: Vector3 = raw_target
	for other in get_tree().get_nodes_in_group("ships"):
		if other == self or not is_instance_valid(other):
			continue
		var min_dist: float = collision_radius + other.collision_radius + COLLISION_AVOIDANCE_MARGIN
		var closest: Vector3 = _closest_point_on_segment(other.global_position, global_position, target)
		var dist: float = closest.distance_to(other.global_position)
		if dist >= min_dist or dist < 0.001:
			continue
		var push_dir: Vector3 = (closest - other.global_position).normalized()
		target += push_dir * (min_dist - dist)
	return target

func _closest_point_on_segment(p: Vector3, a: Vector3, b: Vector3) -> Vector3:
	var ab: Vector3 = b - a
	var len_sq: float = ab.length_squared()
	if len_sq < 0.0001:
		return a
	var t: float = clamp((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return a + ab * t

func _unhandled_input(event: InputEvent) -> void:
	# During Fleet Deployment, DeploymentManager owns all placement clicks —
	# ships aren't individually selectable/draggable until Planning starts.
	if ai_controlled or _is_executing or TurnManager.deployment_active:
		return

	if event is InputEventMouseMotion:
		if _is_selected and not _has_queued_target:
			_update_ghost(event.relative)
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				_handle_left_click()
			MOUSE_BUTTON_WHEEL_UP:
				if _is_selected and _has_queued_target:
					if event.alt_pressed:
						_adjust_ghost_height(1.0)
					else:
						_rotate_ghost(1.0, event.shift_pressed)
			MOUSE_BUTTON_WHEEL_DOWN:
				if _is_selected and _has_queued_target:
					if event.alt_pressed:
						_adjust_ghost_height(-1.0)
					else:
						_rotate_ghost(-1.0, event.shift_pressed)

func _handle_left_click() -> void:
	# While dragging (mouse captured), the cursor's absolute position isn't
	# meaningful, so don't bother raycasting for it — the lock-click below
	# doesn't need to know what's under the cursor anyway.
	var clicked_ship := false if _is_selected and not _has_queued_target else _is_click_on_this_ship()

	if not _is_selected:
		if clicked_ship:
			_is_selected = true
			selected.emit(self)
			_snap_ghost_to_ship()
			_update_ghost_visual_state()
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		return

	if not _has_queued_target:
		# First confirm click: freeze the ghost right where it is, and give the
		# mouse back — dragging is done, and the player needs the cursor visible
		# again for things like focus-fire targeting or clicking other UI.
		_has_queued_target = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_update_ghost_visual_state()
		return

	# Already locked in. Clicking the ship again re-opens it for repositioning —
	# mouse movement is gated on "not locked," so this has to actually unlock it,
	# not just leave it visible — and recapture the mouse since dragging resumes.
	# Clicking anywhere else deselects; the ghost stays up in its "confirmed"
	# color rather than vanishing, since the order is still queued.
	if clicked_ship:
		_has_queued_target = false
		_has_manual_facing = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		_is_selected = false
	_update_ghost_visual_state()

func _is_click_on_this_ship() -> bool:
	var camera := get_viewport().get_camera_3d()
	if camera == null or _click_body == null:
		return false

	var mouse_pos: Vector2 = get_viewport().get_mouse_position()
	var ray_origin: Vector3 = camera.project_ray_origin(mouse_pos)
	var ray_end: Vector3 = ray_origin + camera.project_ray_normal(mouse_pos) * 1000.0

	var query := PhysicsRayQueryParameters3D.create(ray_origin, ray_end)
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	if result.is_empty():
		return false
	return result.collider == _click_body

## Called once, right when a ship is first selected — puts the ghost exactly
## where the ship already is, rather than wherever a ground-plane raycast under
## the click happened to land (which can be well off the ship's own origin if
## you clicked a raised part of the mesh, like a bridge). Mouse tracking takes
## over from here once the cursor actually moves.
func _snap_ghost_to_ship() -> void:
	_queued_target = global_position
	_ghost_wrapper.global_position = global_position
	_ghost_wrapper.global_transform.basis = global_transform.basis

## Drag-to-place: instead of raycasting the cursor's absolute screen position
## (which could jump the ghost around discontinuously — including snapping its
## orientation — whenever the ray's ground-plane hit moved unpredictably), the
## mouse is captured while dragging and its per-frame relative motion nudges the
## queued target incrementally, like pushing the ghost around rather than
## teleporting it to wherever the cursor happens to be pointing.
func _update_ghost(relative: Vector2) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return

	var cam_right: Vector3 = camera.global_transform.basis.x
	cam_right.y = 0.0
	if cam_right.length() > 0.001:
		cam_right = cam_right.normalized()
	var cam_forward: Vector3 = -camera.global_transform.basis.z
	cam_forward.y = 0.0
	if cam_forward.length() > 0.001:
		cam_forward = cam_forward.normalized()

	# Moving the mouse right drags along camera-right; moving it up (negative Y)
	# drags along camera-forward.
	var world_delta: Vector3 = (cam_right * relative.x - cam_forward * relative.y) * drag_sensitivity

	# No distance clamp anymore — a placement further than one turn's reach is
	# entirely legal, it just can't be finished this turn. _update_ghost_visual_state()
	# is what actually communicates that (a yellow ghost instead of blue),
	# rather than silently capping how far the player's allowed to place it.
	_queued_target += world_delta
	var offset: Vector3 = _queued_target - global_position
	_ghost_wrapper.global_position = _queued_target

	var min_distance_to_reorient: float = max(speed * 0.1, 0.5)
	if offset.length() > min_distance_to_reorient:
		_ghost_wrapper.look_at(_queued_target + offset, Vector3.UP)
	else:
		_ghost_wrapper.global_transform.basis = global_transform.basis

	_update_ghost_visual_state()

## Manually rotates the locked ghost — default is yaw (turning left/right), holding
## Shift switches to pitch (nose up/down), since orientation in space isn't just yaw.
func _rotate_ghost(direction: float, shift_held: bool) -> void:
	var step: float = deg_to_rad(rotate_step_degrees) * direction
	var axis: Vector3 = Vector3.RIGHT if shift_held else Vector3.UP

	# rotate_object_local spins around the node's own origin, not the mesh's visual
	# center — for a long, off-center hull that makes it look like it's translating.
	# Fix: rotate normally, then shift position to put the visual center back where
	# it was, so it reads as spinning in place instead of swinging through an arc.
	var pivot_before: Vector3 = _ghost_wrapper.to_global(_visual_local_center)
	_ghost_wrapper.rotate_object_local(axis, step)
	var pivot_after: Vector3 = _ghost_wrapper.to_global(_visual_local_center)
	_ghost_wrapper.global_position += pivot_before - pivot_after

	_has_manual_facing = true

## Alt+scroll on a locked ghost adjusts its height. Movement itself already
## works in full 3D (look_at and the straight-line travel aren't plane-locked) —
## the only reason ships stayed flat before was that nothing ever set a queued
## target's Y away from the ship's own current height.
func _adjust_ghost_height(direction: float) -> void:
	_queued_target.y += direction * height_step
	_ghost_wrapper.global_position.y = _queued_target.y
	_update_ghost_visual_state()

func _start_move() -> void:
	# Independent of movement — a ship with no queued move can still divert
	# power (e.g. a stationary ship boosting shields), and a moving ship's
	# power system advances whether or not it also has an order queued.
	_advance_power_system()

	if not _has_queued_target:
		return

	var distance: float = global_position.distance_to(_queued_target)
	var max_this_turn: float = get_effective_speed()
	if distance > max_this_turn and distance > 0.01:
		_this_turn_target = global_position + (_queued_target - global_position).normalized() * max_this_turn
	else:
		_this_turn_target = _queued_target
	_execution_speed = global_position.distance_to(_this_turn_target) / TurnManager.TURN_DURATION_SECONDS

	var current_forward: Vector3 = -global_transform.basis.z
	var raw_desired_forward: Vector3
	if _has_manual_facing:
		raw_desired_forward = -_ghost_wrapper.global_transform.basis.z
	elif distance > 0.01:
		raw_desired_forward = (_queued_target - global_position).normalized()
	else:
		raw_desired_forward = current_forward

	var raw_turn_angle: float = current_forward.angle_to(raw_desired_forward)
	_move_total_turn_angle = min(raw_turn_angle, deg_to_rad(MAX_TURN_DEGREES_PER_MOVE))

	# A ship can't spin on a dime — if the true desired facing needs more turn
	# than one move allows, only rotate as far as the cap permits this turn,
	# ending up partway there rather than snapping to the full facing regardless
	# of how sharp the required turn actually is.
	var achievable_forward: Vector3
	if raw_turn_angle > 0.0001 and _move_total_turn_angle < raw_turn_angle:
		achievable_forward = current_forward.slerp(raw_desired_forward, _move_total_turn_angle / raw_turn_angle)
	else:
		achievable_forward = raw_desired_forward

	# _queued_final_basis is now always this move's actual (already-capped)
	# target facing, regardless of whether it came from manual facing or the
	# default travel-direction facing — _process() just reads it, uniformly.
	_queued_final_basis = Basis.looking_at(achievable_forward, Vector3.UP)

	_execution_turn_rate = _move_total_turn_angle / TurnManager.TURN_DURATION_SECONDS

	# Bank harder for a sharper turn (up to max_bank_degrees at the 100° cap),
	# and pick the roll direction from which way we're actually turning.
	var turn_cross: Vector3 = current_forward.cross(achievable_forward)
	var turn_direction_sign: float = signf(turn_cross.dot(Vector3.UP))
	_move_bank_peak = deg_to_rad(max_bank_degrees) * clamp(_move_total_turn_angle / PI, 0.0, 1.0) * turn_direction_sign

	_is_executing = true
	_is_selected = false
	_has_collided_this_move = false
	_update_ghost_visual_state()

func _process(delta: float) -> void:
	_auto_fire()

	if ai_controlled and not _is_executing and not _has_queued_target and not TurnManager.deployment_active:
		_ai_decide_move()

	if not _is_executing:
		return

	var to_target: Vector3 = _this_turn_target - global_position
	var distance: float = to_target.length()
	var move_step: float = _execution_speed * delta
	var reached_target: bool = distance <= move_step

	if reached_target:
		global_position = _this_turn_target
	else:
		global_position += to_target.normalized() * move_step

	if not _has_collided_this_move and _check_collision():
		return

	if reached_target:
		_is_executing = false
		# Only actually clear the order if this turn's endpoint WAS the
		# ultimate destination — otherwise there's still ground to cover, and
		# leaving _queued_target/_has_queued_target alone means the next
		# commit automatically continues the same journey with no new order.
		if _this_turn_target.distance_to(_queued_target) < 0.01:
			_has_queued_target = false
			_has_manual_facing = false
		rotation.z = 0.0
		_update_ghost_visual_state()
		return

	# _queued_final_basis already holds this move's turn-capped target facing,
	# computed once in _start_move() — same source regardless of whether it
	# came from manual facing or the default travel-direction facing.
	var desired_forward: Vector3 = -_queued_final_basis.z

	var current_forward: Vector3 = -global_transform.basis.z
	var angle_to_target: float = current_forward.angle_to(desired_forward)
	var max_angle_this_frame: float = _execution_turn_rate * delta

	var new_forward: Vector3
	if angle_to_target <= max_angle_this_frame or angle_to_target < 0.0001:
		new_forward = desired_forward
	else:
		new_forward = current_forward.slerp(desired_forward, max_angle_this_frame / angle_to_target)

	look_at(global_position + new_forward, Vector3.UP)

	# Bank proportional to how much turn is still left relative to the move's total —
	# starts at full lean, eases back to level as the ship settles onto its heading.
	var bank_fraction: float = (angle_to_target / _move_total_turn_angle) if _move_total_turn_angle > 0.0001 else 0.0
	rotate_object_local(Vector3.FORWARD, _move_bank_peak * bank_fraction)

## Checks this ship's current (just-updated) position against every other
## ship for overlap. On a hit, both sides take COLLISION_DAMAGE and stop dead
## where they are — no bouncing/physics response, just "that move is over."
## Returns true if this ship collided, so _process() can bail out of the rest
## of this frame's movement/rotation immediately.
func _check_collision() -> bool:
	for other in get_tree().get_nodes_in_group("ships"):
		if other == self or not is_instance_valid(other) or other._has_collided_this_move:
			continue
		var min_dist: float = collision_radius + other.collision_radius
		if global_position.distance_to(other.global_position) >= min_dist:
			continue
		# If both ships are moving this same frame, only one side needs to
		# resolve the pair — otherwise each ship's own check would fire it a
		# second time. Deferring to whichever one is executing when the other
		# isn't covers a stationary/already-arrived target for free.
		if other._is_executing and get_instance_id() > other.get_instance_id():
			continue
		_resolve_collision(other)
		return true
	return false

func _resolve_collision(other: Ship) -> void:
	_has_collided_this_move = true
	other._has_collided_this_move = true
	if health_component != null:
		health_component.apply_collision_damage(COLLISION_DAMAGE)
	if other.health_component != null:
		other.health_component.apply_collision_damage(COLLISION_DAMAGE)
	_stop_dead()
	if other._is_executing:
		other._stop_dead()

func _stop_dead() -> void:
	_is_executing = false
	_has_queued_target = false
	_has_manual_facing = false
	rotation.z = 0.0
	_update_ghost_visual_state()

func _on_ship_destroyed() -> void:
	var explosion := Explosion.new()
	get_tree().current_scene.add_child(explosion)
	explosion.global_position = global_position
	queue_free()

func _auto_fire() -> void:
	if not TurnManager.is_executing_turn:
		return
	for w in _weapons:
		var target := _get_target_for_weapon(w)
		if target != null:
			w.try_fire_at(target.global_position)
