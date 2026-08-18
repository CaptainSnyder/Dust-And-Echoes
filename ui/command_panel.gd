extends CanvasLayer

@onready var _ship_list_container: VBoxContainer = $Panel/VBox/ShipListContainer
@onready var _ghost_toggle: CheckBox = $Panel/VBox/GhostToggle
@onready var _turret_cone_toggle: CheckBox = $Panel/VBox/TurretConeToggle
@onready var _auto_commit_toggle: CheckBox = $Panel/VBox/AutoCommitToggle
@onready var _ai_override_toggle: CheckBox = $Panel/VBox/AIOverrideToggle

func _ready() -> void:
	_ghost_toggle.button_pressed = TurnManager.show_all_ghosts
	_ghost_toggle.toggled.connect(_on_ghost_toggle_toggled)
	_turret_cone_toggle.button_pressed = TurnManager.show_turret_cones
	_turret_cone_toggle.toggled.connect(_on_turret_cone_toggle_toggled)
	_auto_commit_toggle.button_pressed = TurnManager.auto_commit
	_auto_commit_toggle.toggled.connect(_on_auto_commit_toggle_toggled)
	_ai_override_toggle.button_pressed = TurnManager.ai_override
	_ai_override_toggle.toggled.connect(_on_ai_override_toggle_toggled)
	_build_ship_list()
	# Ships spawned after this panel's own _ready() (deployment placement,
	# formation spawns, etc.) wouldn't otherwise show up in the list at all.
	TurnManager.ship_registered.connect(_on_ship_registered)

func _on_ghost_toggle_toggled(enabled: bool) -> void:
	TurnManager.set_show_all_ghosts(enabled)

func _on_turret_cone_toggle_toggled(enabled: bool) -> void:
	TurnManager.set_show_turret_cones(enabled)

func _on_auto_commit_toggle_toggled(enabled: bool) -> void:
	TurnManager.set_auto_commit(enabled)

func _on_ai_override_toggle_toggled(enabled: bool) -> void:
	TurnManager.set_ai_override(enabled)

func _build_ship_list() -> void:
	for child in _ship_list_container.get_children():
		child.queue_free()

	for s in get_tree().get_nodes_in_group("ships"):
		_add_ship_button(s)

func _on_ship_registered(s: Node) -> void:
	# Group membership at this point is reliable (Ship adds itself before
	# emitting), so this is just the "one more ship showed up later" case.
	_add_ship_button(s)

func _add_ship_button(s: Ship) -> void:
	if not s.is_player_controlled:
		return
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.text = s.name
	# .bind(s) fixes this exact ship into its own Callable — safe against the
	# usual per-iteration closure-variable trap.
	button.pressed.connect(_on_ship_button_pressed.bind(s))
	_ship_list_container.add_child(button)

func _on_ship_button_pressed(ship: Ship) -> void:
	if not is_instance_valid(ship):
		return
	# Camera glide works regardless of AI/player control — it's a "find my ship"
	# navigation aid, not a movement-order selection.
	TurnManager.request_camera_focus(ship.global_position)
	ship.select_via_panel()
