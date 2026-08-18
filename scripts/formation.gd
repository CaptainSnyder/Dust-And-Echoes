class_name Formation

## Deployment-layout templates for AI fleets — the first piece of a broader
## "strategy personality" idea (rush/turtle/normal-style AI profiles), starting
## with just how a fleet lines up before the fight. RANDOM is handled by
## DeploymentManager instead of here, since scattering ships needs the actual
## zone bounds, not just a ship count — get_offsets() is never called with it.
enum Type { TIGHT, OPEN, DEFENSIVE, RANDOM }

## Local offsets (relative to a zone center) for `count` ships in the given
## formation. Facing is the caller's responsibility — formations only describe
## layout, not orientation.
## Spacing here has to clear a real number: each ship's own collision_radius
## is ~6.1 (see Ship._ready()), so two ships need >~12.3 units between them at
## spawn or they're already overlapping the instant deployment ends — TIGHT
## used to be exactly 12.0, which was that bug in practice.
static func get_offsets(type: Type, count: int) -> Array[Vector3]:
	match type:
		Type.TIGHT:
			return _grid(count, 20.0)
		Type.OPEN:
			return _grid(count, 32.0)
		Type.DEFENSIVE:
			return _crescent(count, 24.0)
		_:
			return _grid(count, 20.0)

static func _grid(count: int, spacing: float) -> Array[Vector3]:
	var columns: int = ceili(sqrt(float(max(count, 1))))
	var offsets: Array[Vector3] = []
	for i in count:
		var col: int = i % columns
		var row: int = i / columns
		offsets.append(Vector3((col - (columns - 1) / 2.0) * spacing, 0.0, row * spacing))
	return offsets

## A shallow line that curves back at the flanks, like a wall bowing away from
## its center — presents a dense front while pulling the edges out of a
## straight head-on charge.
static func _crescent(count: int, spacing: float) -> Array[Vector3]:
	var offsets: Array[Vector3] = []
	if count <= 0:
		return offsets
	var half: float = (count - 1) / 2.0
	for i in count:
		var t: float = i - half
		offsets.append(Vector3(t * spacing, 0.0, absf(t) * spacing * 0.4))
	return offsets
