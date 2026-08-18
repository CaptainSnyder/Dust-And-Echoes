extends CanvasLayer

@onready var _panel: PanelContainer = $Panel
@onready var _title_label: Label = $Panel/VBox/TitleLabel
@onready var _true_hp_label: Label = $Panel/VBox/TrueHPLabel
@onready var _rows_container: VBoxContainer = $Panel/VBox/RowsContainer
@onready var _close_button: Button = $Panel/VBox/CloseButton
@onready var _weapons_button: Button = $Panel/VBox/PowerButtons/WeaponsButton
@onready var _engines_button: Button = $Panel/VBox/PowerButtons/EnginesButton
@onready var _shields_button: Button = $Panel/VBox/PowerButtons/ShieldsButton
@onready var _power_status_label: Label = $Panel/VBox/PowerStatusLabel

var _shown_ship: Ship = null
var _row_labels: Dictionary = {}

func _ready() -> void:
	_panel.visible = false
	_close_button.pressed.connect(_on_close_pressed)
	_weapons_button.pressed.connect(func(): _on_power_button_pressed(Ship.PowerSystem.WEAPONS))
	_engines_button.pressed.connect(func(): _on_power_button_pressed(Ship.PowerSystem.ENGINES))
	_shields_button.pressed.connect(func(): _on_power_button_pressed(Ship.PowerSystem.SHIELDS))
	for s in get_tree().get_nodes_in_group("ships"):
		_register_ship(s)
	# Ships spawned after this panel's own _ready() (deployment placement,
	# formation spawns, etc.) still need their selected signal hooked up.
	TurnManager.ship_registered.connect(_register_ship)

func _on_power_button_pressed(system: Ship.PowerSystem) -> void:
	if _shown_ship != null and is_instance_valid(_shown_ship):
		_shown_ship.queue_power_system(system)
	_refresh()

func _register_ship(s: Ship) -> void:
	s.selected.connect(_on_ship_selected)

func _on_close_pressed() -> void:
	_panel.visible = false

func _on_ship_selected(ship: Ship) -> void:
	_shown_ship = ship
	_panel.visible = true
	_title_label.text = ship.name
	_build_rows()
	_refresh()

func _build_rows() -> void:
	for child in _rows_container.get_children():
		child.queue_free()
	_row_labels.clear()

	for f in HealthComponent.Facing.values():
		var row := HBoxContainer.new()
		_rows_container.add_child(row)

		var name_label := Label.new()
		name_label.text = HealthComponent.Facing.keys()[f]
		name_label.custom_minimum_size = Vector2(55, 0)
		row.add_child(name_label)

		var shield_label := Label.new()
		shield_label.custom_minimum_size = Vector2(90, 0)
		row.add_child(shield_label)

		var hull_label := Label.new()
		hull_label.custom_minimum_size = Vector2(90, 0)
		row.add_child(hull_label)

		_row_labels[f] = {"shield": shield_label, "hull": hull_label}

func _process(_delta: float) -> void:
	if _shown_ship != null and _panel.visible:
		_refresh()

func _refresh() -> void:
	if _shown_ship == null or not is_instance_valid(_shown_ship):
		return
	var hc: HealthComponent = _shown_ship.health_component
	for f in HealthComponent.Facing.values():
		_row_labels[f]["shield"].text = "Shield %d/%d" % [hc.shields[f], hc.max_shield]
		_row_labels[f]["hull"].text = "Hull %d/%d" % [hc.health[f], hc.max_health]
	_true_hp_label.text = "True HP: %d/%d" % [hc.true_hp, hc.max_true_hp]
	_refresh_power_buttons()

## Buttons are view-only (disabled) for an AI-controlled ship — same reasoning
## as select_via_panel() not touching _is_selected for one: you can watch, but
## Emergency Power is an order, and orders only go to ships you're flying.
func _refresh_power_buttons() -> void:
	var ship := _shown_ship
	var queued: Ship.PowerSystem = ship.get_queued_power_system()
	_weapons_button.button_pressed = queued == Ship.PowerSystem.WEAPONS
	_engines_button.button_pressed = queued == Ship.PowerSystem.ENGINES
	_shields_button.button_pressed = queued == Ship.PowerSystem.SHIELDS

	var buttons_enabled: bool = not ship.ai_controlled and ship.can_queue_power_system()
	_weapons_button.disabled = not buttons_enabled
	_engines_button.disabled = not buttons_enabled
	_shields_button.disabled = not buttons_enabled

	var active: Ship.PowerSystem = ship.get_active_power_system()
	var cooldown: int = ship.get_power_cooldown_remaining()
	var status_parts: Array = []
	if active != Ship.PowerSystem.NONE:
		status_parts.append("Active: %s" % Ship.PowerSystem.keys()[active])
	if cooldown > 0:
		status_parts.append("Cooldown: %d turn(s)" % cooldown)
	_power_status_label.text = " | ".join(status_parts)
