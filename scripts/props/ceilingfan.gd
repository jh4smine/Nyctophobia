extends MeshInstance3D

@export var speed := 2.5         
@export var axis := Vector3.UP  

func _process(delta: float) -> void:
	rotate_object_local(axis, speed * delta)
