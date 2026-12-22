class_name GameSave
extends RefCounted
## (0.4.24, Jon) The game state is kept when the game is closed. The file holds the shared state (time, budget, facilities), the state of every ship
## (the same dictionaries the ships have in GameState.ships) and the ship targets of the planner. It is written with store_var, which keeps whole numbers
## whole (JSON turned them into floats: B-092). The game is saved by the SaveKeeper (autoload): every SAVE_INTERVAL_S, when the game goes to the
## background, is closed or leaves the map, and after a reset. Opening the game resumes from the file (paused); only Reset game starts over.

const PATH := "user://savegame.dat"
const TMP_PATH := "user://savegame.tmp"
const BACKUP_PATH := "user://savegame_unreadable.dat"
const FORMAT := 1


## Writes the state to the file (first to a temporary file, so that an interrupted write does not destroy the old save). Does nothing while the state
## is not in a clean state (another ship entered for a moment, a course being calculated).
static func save() -> bool:
	var state := GameState.export_state()
	if state.is_empty():
		return false
	state["format"] = FORMAT
	var file := FileAccess.open(TMP_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("GameSave: cannot write %s (error %d)" % [TMP_PATH, FileAccess.get_open_error()])
		return false
	file.store_var(state, false)
	file.close()
	var dir := DirAccess.open("user://")
	if dir == null:
		return false
	if dir.file_exists("savegame.dat"):
		dir.remove("savegame.dat")
	return dir.rename("savegame.tmp", "savegame.dat") == OK


static func exists() -> bool:
	return FileAccess.file_exists(PATH)


## Loads the saved state into GameState. False when there is no save or it cannot be read (an unreadable file is kept as savegame_unreadable.dat and
## the game starts new). The caller starts a new game then.
static func load_saved() -> bool:
	if not FileAccess.file_exists(PATH):
		return false
	var file := FileAccess.open(PATH, FileAccess.READ)
	if file == null:
		return false
	var value: Variant = file.get_var(false)
	file.close()
	if value is Dictionary and GameState.import_state(value as Dictionary):
		return true
	var dir := DirAccess.open("user://")
	if dir != null:
		if dir.file_exists("savegame_unreadable.dat"):
			dir.remove("savegame_unreadable.dat")
		dir.rename("savegame.dat", "savegame_unreadable.dat")
	push_warning("GameSave: the save could not be read; a new game starts (the file is kept as savegame_unreadable.dat)")
	return false
