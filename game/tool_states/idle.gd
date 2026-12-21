extends ToolState

func enter(previous_state_path: String, data := {}) -> void:
	tool.travel_arm("HoldTool_IDLE")
func physics_update(delta: float) -> void:
	if not tick_cooldown(delta):
		return
	if tool.is_firing() and tool.can_hit():
		finished.emit(MINING)
		return
	if tool.is_player_moving():
		finished.emit(WALKING)
