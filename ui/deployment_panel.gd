extends CanvasLayer

@export var deployment_manager_path: NodePath

@onready var _panel: PanelContainer = $Panel
@onready var _auto_deploy_button: Button = $Panel/VBox/AutoDeployButton
@onready var _ship_list_container: VBoxContainer = $Panel/VBox/ShipListContainer
@onready var _status_label: Label = $Panel/VBox/StatusLabel

var _deployment_manager: DeploymentManager

func _ready() -> void:
	_deployment_manager = get_node(deployment_manager_path)
	_deployment_manager.roster_changed.connect(_on_roster_changed)
	TurnManager.deployment_ended.connect(_on_deployment_ended)
	_auto_deploy_button.pressed.connect(_deployment_manager.auto_deploy_player_fleet)
	_on_roster_changed(_deployment_manager.get_remaining())

func _on_roster_changed(remaining: int) -> void:
	_auto_deploy_button.visible = remaining > 0
	_status_label.text = "Left-click to place, right-click to cancel, scroll for height" if remaining > 0 else "Fleet deployed"
	for child in _ship_list_container.get_children():
		child.queue_free()
	for i in remaining:
		var button := Button.new()
		button.focus_mode = Control.FOCUS_NONE
		button.text = "Deploy Ship %d" % (i + 1)
		button.pressed.connect(_deployment_manager.begin_placing)
		_ship_list_container.add_child(button)

func _on_deployment_ended() -> void:
	_panel.visible = false
