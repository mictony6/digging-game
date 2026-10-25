extends Node
class_name IsLaserInteractable
@export var area: Area3D


signal interacted
signal interaction_ended

func _ready() -> void:
	pass
	# if area:
		# area.body_entered.connect()
