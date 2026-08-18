extends Node

## Shared helper so weapons/projectiles don't each duplicate this walk.
func find_ship_ancestor(node: Node) -> Node:
	var current: Node = node
	while current != null:
		if current is Ship:
			return current
		current = current.get_parent()
	return null
