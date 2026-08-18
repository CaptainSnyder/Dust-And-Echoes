extends Node

## Fired when the player presses "Commit Actions". Every ship with a queued
## order listens for this and executes simultaneously — that's the whole
## point of a WEGO turn structure rather than resolving one ship at a time.
signal commit_actions_pressed
## Fired when the 6-second execution window starts/ends. Ships gate weapons
## fire on `is_executing_turn` — no shooting during the planning phase.
signal turn_phase_changed(is_executing: bool)
## Fired when the "Display all player ghosts" toggle changes, so ships can
## update their ghost visibility immediately rather than waiting on a click.
signal show_all_ghosts_changed(enabled: bool)
## Fired when the "Display turret cones" toggle changes.
signal show_turret_cones_changed(enabled: bool)
## Fired when "AI Override" is toggled — every player-controlled ship flips
## its own ai_controlled to match, handing control to (or back from) the AI
## without touching enemy ships, which are always AI-flown regardless.
signal ai_override_changed(enabled: bool)
## Fired when the player wants the camera to glide to a specific world position
## (e.g. clicking a ship in the Command Panel) — works regardless of whether
## that ship is player- or AI-flown, since it's a navigation aid, not a
## movement-order selection.
signal camera_focus_requested(position: Vector3)
## Fired once every ship that exists at scene load or gets spawned later
## (deployment placement, formation spawns, stress-test rosters, etc.) is
## ready — lets UI panels register ships dynamically instead of only scanning
## the "ships" group once in their own _ready(), which would miss anything
## spawned after that point.
signal ship_registered(ship: Node)
## Fired when the Fleet Deployment phase ends (all player ships placed).
signal deployment_ended

const TURN_DURATION_SECONDS: float = 6.0
## Brief pause after a turn resolves before auto-committing the next one, so
## it reads as a sequence of turns rather than one continuous blur.
const AUTO_COMMIT_DELAY_SECONDS: float = 1.5

var is_executing_turn: bool = false
var show_all_ghosts: bool = true
var show_turret_cones: bool = true
var auto_commit: bool = false
## Off by default — player-controlled ships take manual mouse/keyboard orders
## until this is switched on, then it's the AI making every decision for them.
var ai_override: bool = false
## True from mission start until the player finishes placing their fleet —
## no ship (player or AI) plans/acts, and Commit Actions can't be pressed,
## while this is true. Missions with no deployment step can just call
## complete_deployment() immediately.
var deployment_active: bool = true
var _time_remaining: float = 0.0
## -1 means no auto-commit countdown is currently running.
var _auto_commit_timer: float = -1.0

func set_show_all_ghosts(enabled: bool) -> void:
	show_all_ghosts = enabled
	show_all_ghosts_changed.emit(enabled)

func set_show_turret_cones(enabled: bool) -> void:
	show_turret_cones = enabled
	show_turret_cones_changed.emit(enabled)

func request_camera_focus(position: Vector3) -> void:
	camera_focus_requested.emit(position)

## Hands control of every player-controlled ship to (or back from) the AI.
## Enemy ships are unaffected — they're always ai_controlled, override or not.
func set_ai_override(enabled: bool) -> void:
	ai_override = enabled
	ai_override_changed.emit(enabled)

## "Sit back and watch" mode — automatically re-commits after each turn resolves,
## so nobody has to manually click Commit Actions when every ship is AI-flown.
func set_auto_commit(enabled: bool) -> void:
	auto_commit = enabled
	if enabled and not is_executing_turn:
		_auto_commit_timer = _auto_commit_delay()

## Normally there's a brief pause between turns so it reads as a sequence of
## turns rather than one continuous blur — but with AI Override also on,
## nobody's in there giving manual orders during that pause anyway, so skip it
## and drop straight into the next commit.
func _auto_commit_delay() -> float:
	return 0.0 if ai_override else AUTO_COMMIT_DELAY_SECONDS

func _ready() -> void:
	commit_actions_pressed.connect(_on_commit)

## Called once the last ship in the Fleet Deployment roster is placed. Safe to
## call redundantly (e.g. a mission with no roster calling it immediately).
func complete_deployment() -> void:
	if not deployment_active:
		return
	deployment_active = false
	deployment_ended.emit()

func _on_commit() -> void:
	if deployment_active:
		return
	is_executing_turn = true
	_time_remaining = TURN_DURATION_SECONDS
	_auto_commit_timer = -1.0
	turn_phase_changed.emit(true)

func _process(delta: float) -> void:
	if deployment_active:
		return
	if is_executing_turn:
		_time_remaining -= delta
		if _time_remaining <= 0.0:
			is_executing_turn = false
			turn_phase_changed.emit(false)
			if auto_commit:
				_auto_commit_timer = _auto_commit_delay()
		return

	if _auto_commit_timer >= 0.0:
		_auto_commit_timer -= delta
		if _auto_commit_timer <= 0.0:
			_auto_commit_timer = -1.0
			commit_actions_pressed.emit()

func get_time_remaining() -> float:
	return max(0.0, _time_remaining)
