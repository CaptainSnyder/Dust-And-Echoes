extends CanvasLayer

@onready var _commit_button: Button = $CommitButton
@onready var _phase_label: Label = $PhaseLabel

func _ready() -> void:
	TurnManager.turn_phase_changed.connect(_on_turn_phase_changed)
	TurnManager.deployment_ended.connect(func(): _on_turn_phase_changed(false))
	_on_turn_phase_changed(false)

func _process(_delta: float) -> void:
	if TurnManager.deployment_active:
		_phase_label.text = "Fleet Deployment"
	elif TurnManager.is_executing_turn:
		_phase_label.text = "Executing — %.1fs" % TurnManager.get_time_remaining()
	else:
		_phase_label.text = "Planning"

func _on_turn_phase_changed(is_executing: bool) -> void:
	_commit_button.disabled = is_executing or TurnManager.deployment_active

func _on_commit_button_pressed() -> void:
	TurnManager.commit_actions_pressed.emit()
