extends CanvasLayer

@onready var _objective_label: Label = $ObjectivePanel/VBox/ObjectiveLabel
@onready var _victory_panel: PanelContainer = $VictoryPanel
@onready var _reset_button: Button = $VictoryPanel/VBox/ResetButton

var _completed: bool = false

func _ready() -> void:
	_victory_panel.visible = false
	_reset_button.pressed.connect(_on_reset_pressed)

func _process(_delta: float) -> void:
	if _completed:
		return

	var remaining: int = _count_hostile_ships()
	_objective_label.text = "Destroy all hostile ships (%d remaining)" % remaining

	if remaining <= 0:
		_complete_objective()

func _count_hostile_ships() -> int:
	var count: int = 0
	for s in get_tree().get_nodes_in_group("ships"):
		if is_instance_valid(s) and not s.is_player_controlled:
			count += 1
	return count

func _complete_objective() -> void:
	_completed = true
	_objective_label.text = "Objective complete."
	_victory_panel.visible = true

func _on_reset_pressed() -> void:
	get_tree().reload_current_scene()
