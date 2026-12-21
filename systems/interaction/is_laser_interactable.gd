extends Node
class_name IsLaserInteractable
## Lets the mining beam "hold" the parent collider. Place it as a direct child
## of the node the tool raycast hits (same convention as IsMineable). The
## Mining tool state calls start/end as the beam lands on and leaves it.

signal interacted
signal interaction_ended

var _active := false

func _ready() -> void:
	get_parent().add_to_group("IsLaserInteractable")

func start_interaction() -> void:
	if _active:
		return
	_active = true
	interacted.emit()

func end_interaction() -> void:
	if not _active:
		return
	_active = false
	interaction_ended.emit()
