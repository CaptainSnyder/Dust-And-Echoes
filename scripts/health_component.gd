extends Node
class_name HealthComponent

enum Facing { FRONT, BACK, LEFT, RIGHT, TOP, BOTTOM }
enum DamageType { LASER, BALLISTIC }

## Lasers are shield-effective/hull-weak; ballistics are the reverse.
const DAMAGE_MULTIPLIERS := {
	DamageType.LASER: {"shield": 1.5, "hull": 0.5},
	DamageType.BALLISTIC: {"shield": 0.5, "hull": 1.5},
}

@export var max_shield: float = 100.0
@export var max_health: float = 100.0
## Ship-wide structural HP — only takes damage once a section's shield and hull are both gone.
@export var max_true_hp: float = 300.0
## Fraction of max shield regenerated per turn, for a section that took no damage
## during the turn that just resolved.
@export var shield_regen_percent_per_turn: float = 0.10

var shields: Dictionary = {}
var health: Dictionary = {}
var true_hp: float = 0.0
var _damaged_this_turn: Dictionary = {}
## Multiplies all incoming damage before shield/hull math. Set directly by
## Ship when its Emergency Power (Shields) boost is active; 1.0 otherwise.
var damage_reduction: float = 1.0

signal side_damaged(facing: int, shield_remaining: float, health_remaining: float)
signal side_destroyed(facing: int)
signal true_hp_damaged(remaining: float)
signal ship_destroyed

func _ready() -> void:
	for f in Facing.values():
		shields[f] = max_shield
		health[f] = max_health
		_damaged_this_turn[f] = false
	true_hp = max_true_hp
	TurnManager.commit_actions_pressed.connect(_on_turn_committed)

## Applied once per turn (on Commit Actions): any section that took no damage during
## the turn that just resolved regenerates a flat percentage of its max shield.
func _on_turn_committed() -> void:
	for f in Facing.values():
		if not _damaged_this_turn[f] and shields[f] < max_shield:
			shields[f] = min(max_shield, shields[f] + max_shield * shield_regen_percent_per_turn)
		_damaged_this_turn[f] = false

## `amount` is the weapon's raw damage; `damage_type` determines how effective it is
## against shields vs. hull. Shield absorption is calculated at the shield multiplier,
## and whatever raw damage wasn't "spent" popping the shield carries through to hull
## at the hull multiplier. Once a section's hull is also fully depleted, any further
## overflow bleeds into the ship's true HP instead.
func apply_damage(facing: int, amount: float, damage_type: int) -> void:
	_damaged_this_turn[facing] = true
	amount *= damage_reduction

	var mult: Dictionary = DAMAGE_MULTIPLIERS[damage_type]
	var shield_mult: float = mult["shield"]
	var hull_mult: float = mult["hull"]

	var effective_shield_damage: float = amount * shield_mult
	var absorbed: float = min(shields[facing], effective_shield_damage)
	shields[facing] -= absorbed

	var raw_spent_on_shield: float = (absorbed / shield_mult) if shield_mult > 0.0 else 0.0
	var remaining_raw: float = amount - raw_spent_on_shield
	var hull_damage: float = remaining_raw * hull_mult

	if hull_damage > 0.0:
		var hull_absorbed: float = min(health[facing], hull_damage)
		health[facing] -= hull_absorbed

		var true_hp_damage: float = hull_damage - hull_absorbed
		if true_hp_damage > 0.0 and true_hp > 0.0:
			true_hp = max(0.0, true_hp - true_hp_damage)
			true_hp_damaged.emit(true_hp)
			if true_hp <= 0.0:
				ship_destroyed.emit()

	side_damaged.emit(facing, shields[facing], health[facing])
	if health[facing] <= 0.0:
		side_destroyed.emit(facing)

## Ramming damage: bypasses shields/hull entirely and goes straight to
## structural integrity — a full-speed collision doesn't care which section it
## hit, it just breaks the ship.
func apply_collision_damage(amount: float) -> void:
	if true_hp <= 0.0:
		return
	true_hp = max(0.0, true_hp - amount)
	true_hp_damaged.emit(true_hp)
	if true_hp <= 0.0:
		ship_destroyed.emit()

## Given a direction from the ship's center to an impact point (in the ship's own
## local space), returns which of the 6 sides that impact belongs to.
func facing_from_local_direction(local_dir: Vector3) -> int:
	var abs_dir: Vector3 = local_dir.abs()
	if abs_dir.x >= abs_dir.y and abs_dir.x >= abs_dir.z:
		return Facing.RIGHT if local_dir.x > 0.0 else Facing.LEFT
	elif abs_dir.y >= abs_dir.x and abs_dir.y >= abs_dir.z:
		return Facing.TOP if local_dir.y > 0.0 else Facing.BOTTOM
	else:
		return Facing.FRONT if local_dir.z < 0.0 else Facing.BACK
