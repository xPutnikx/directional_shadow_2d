@tool
extends EditorPlugin


func _enter_tree() -> void:
	add_custom_type(
		"DirectionalShadowSystem",
		"Node2D",
		preload("res://addons/directional_shadow_2d/directional_shadow_system.gd"),
		preload("res://icon.svg")
	)
	add_custom_type(
		"ShadowCasterComponent",
		"Node2D",
		preload("res://addons/directional_shadow_2d/shadow_caster_component.gd"),
		preload("res://icon.svg")
	)


func _exit_tree() -> void:
	remove_custom_type("DirectionalShadowSystem")
	remove_custom_type("ShadowCasterComponent")
