extends AudioStreamPlayer3D

## Plays one randomly selected chase cue on each transition into the chase state.
@export var chase_sounds: Array[AudioStream] = []
@export_range(0.05, 2.0, 0.05) var fade_in_seconds: float = 0.3
@export_range(0.05, 3.0, 0.05) var fade_out_seconds: float = 0.65
@export var target_volume_db: float = 0.0

@onready var _chase_brain: Node = get_node_or_null("../ChaseBrain")

var _was_chasing: bool = false
var _random := RandomNumberGenerator.new()
var _fade_tween: Tween


func _ready() -> void:
	_random.randomize()


func _process(_delta: float) -> void:
	if _chase_brain == null or not _chase_brain.has_method(&"get_state_name"):
		return
	var is_chasing: bool = str(_chase_brain.call(&"get_state_name")) == "CHASE"
	if is_chasing and not _was_chasing:
		_play_random_chase_sound()
	elif not is_chasing and _was_chasing:
		_fade_out_and_stop()
	_was_chasing = is_chasing


func _play_random_chase_sound() -> void:
	if chase_sounds.is_empty():
		return
	_kill_fade_tween()
	stream = chase_sounds[_random.randi_range(0, chase_sounds.size() - 1)]
	volume_db = -40.0
	play()
	_fade_tween = create_tween()
	_fade_tween.tween_property(self, "volume_db", target_volume_db, fade_in_seconds)


func _fade_out_and_stop() -> void:
	if not playing:
		return
	_kill_fade_tween()
	_fade_tween = create_tween()
	_fade_tween.tween_property(self, "volume_db", -40.0, fade_out_seconds)
	_fade_tween.finished.connect(stop)


## Called by EnemyCatchDeath to silence chase audio during the death sequence.
func freeze() -> void:
	set_process(false)
	_kill_fade_tween()
	if playing:
		stop()


func _kill_fade_tween() -> void:
	if _fade_tween != null and _fade_tween.is_running():
		_fade_tween.kill()
	_fade_tween = null
