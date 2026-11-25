extends Node3D

@onready var anim: AnimationPlayer = $AnimationPlayer

func _ready() -> void:
	anim.animation_finished.connect(_on_finished)
	anim.play("enter_house")

func _on_finished(_name: StringName) -> void:
	await SceneTransition.change_scene_with_fade("res://levels/main_house_2.tscn")
