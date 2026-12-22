extends Node
## (0.4.24, Jon) Autoload "SaveKeeper": saves the game (GameSave) every SAVE_INTERVAL_S of real time and when the game goes to the background or is closed.
## It runs in every screen (the time of the game only runs on the map; the other screens save the state as it is).

const SAVE_INTERVAL_S := 20.0

var _since := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	_since += delta
	if _since >= SAVE_INTERVAL_S:
		_since = 0.0
		if GameState.initialized:
			GameSave.save()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_CLOSE_REQUEST:
		if GameState.initialized:
			GameSave.save()
