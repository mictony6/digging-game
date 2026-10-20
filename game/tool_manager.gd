extends Node3D
class_name ToolManager

enum Attachment {MINING, SHOOTING, SCANNER}


@export var current_tool: Tool
@export var tool_raycast: RayCast3D
@onready var player: Player = owner as Player

@export var mining_tool_data: ToolData
@export var shooting_tool_data: ToolData
@export var scanner_tool_data: ToolData

## Shared battery capacity, same no matter which attachment is equipped —
## a TotK-style single meter, not a per-tool durability pool.
@export var max_durability: float = 250.0

var current_attachment: Attachment = Attachment.MINING
signal attachment_changed(attachment: Attachment, tool_data: ToolData)

@export var arm_animations: AnimationTree
var _arm_playback: AnimationNodeStateMachinePlayback

var tool_max_cooldown: float = 0.25
var tool_current_cooldown: float = 0.0

var pressed: bool = false

var current_durability: float = 100.0
signal durability_changed(current: float, max_val: float)

# Shop UI widgets are rebuilt each time the shop opens, so purchase counts
# live here where they survive across opens.
var upgrade_counts: Dictionary = {}

func _ready() -> void:
	DateManager.day_passed.connect(func(_days): repair())

	tool_raycast.enabled = false

	current_durability = _get_max_durability()

	_arm_playback = arm_animations.get("parameters/playback")

func _process(_delta: float) -> void:
	pressed = Input.is_action_pressed("action") \
		and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("equip_mining"):
		equip_attachment(Attachment.MINING)
	elif event.is_action_pressed("equip_shooting"):
		equip_attachment(Attachment.SHOOTING)
	elif event.is_action_pressed("equip_scanner"):
		equip_attachment(Attachment.SCANNER)


## Swaps the held mesh to the given attachment's visual and resets the tool
## state machine to Idle so a stale leaf state (e.g. mid-swing) can't keep
## running with the wrong attachment's data.
func equip_attachment(attachment: Attachment) -> void:
	if attachment == current_attachment:
		return
	current_attachment = attachment
	var data := _tool_data_for(attachment)

	current_tool.load_tool(data)

	attachment_changed.emit(attachment, data)

func _tool_data_for(attachment: Attachment) -> ToolData:
	match attachment:
		Attachment.SHOOTING: return shooting_tool_data
		Attachment.SCANNER: return scanner_tool_data
		_: return mining_tool_data

# helper functions

func _get_max_durability() -> float:
	return max_durability

func repair() -> void:
	current_durability = _get_max_durability()
	durability_changed.emit(current_durability, _get_max_durability())

func get_upgrade_count(type: UpgradeItem.UpgradeType) -> int:
	return upgrade_counts.get(type, 0)

func record_upgrade(type: UpgradeItem.UpgradeType) -> void:
	upgrade_counts[type] = get_upgrade_count(type) + 1

## upgrade_tier()/upgrade_strength() always target the mining tool
## specifically, not whichever attachment happens to be equipped — the shop
## UI's labels ("MINING TIER", "MINING STRENGTH") are Mining-only, and
## current_tool.tool_data is swappable now that attachments exist.
## upgrade_max_durability() is different: the battery is shared across every
## attachment (see max_durability above), so it always applies regardless of
## what's equipped.
func upgrade_max_durability(amount: float) -> void:
	max_durability += amount
	current_durability += amount
	durability_changed.emit(current_durability, _get_max_durability())

func upgrade_tier() -> void:
	mining_tool_data.tier_upgrade += 1
	attachment_changed.emit(current_attachment, mining_tool_data)

func upgrade_strength() -> void:
	mining_tool_data.strength_upgrade += (mining_tool_data.tier + mining_tool_data.tier_upgrade) * 0.05
	attachment_changed.emit(current_attachment, mining_tool_data)


## True when the player has movement input held down.
func is_player_moving() -> bool:
	return player.direction.length_squared() > 0.001

## True when the tool is aimed at something mineable and ready to swing.
func can_hit() -> bool:
	if not pressed or current_durability <= 0:
		return false
	tool_raycast.force_raycast_update()
	return tool_raycast.is_colliding() and tool_raycast.get_collider() != null

## Drains the shared battery by the equipped attachment's per-use cost.
func consume_battery() -> void:
	current_durability = max(current_durability - current_tool.tool_data.battery_cost, 0.0)
	durability_changed.emit(current_durability, _get_max_durability())

func travel_arm(state_name: String) -> void:
	_arm_playback.travel(state_name)

func get_total_damage():
	return current_tool.tool_data.strength + current_tool.tool_data.strength_upgrade

func get_total_tier():
	return current_tool.tool_data.tier + current_tool.tool_data.tier_upgrade
