class_name AndroidBack
extends RefCounted
## (0.4.24, Jon) The Android back button. project.godot sets quit_on_go_back to false, so the game gets NOTIFICATION_WM_GO_BACK_REQUEST instead of
## closing: every screen backs out one step (an edit, a dialog, the planner, the screen), and only the main menu sends the game to the Android desktop.

## Sends the game to the background (the Android desktop), as the home button does. Falls back to closing the game when that is not possible.
## The game is saved first (the state is kept: see GameSave).
static func to_background() -> void:
	if GameState.initialized:
		GameSave.save()
	if OS.has_feature("android") and Engine.has_singleton("AndroidRuntime"):
		var runtime: Object = Engine.get_singleton("AndroidRuntime")
		var activity: Variant = runtime.call("getActivity")
		if activity != null:
			(activity as Object).call("moveTaskToBack", true)
			return
	(Engine.get_main_loop() as SceneTree).quit()


## Ends the editing of a text or number box that has the focus (the typed value is applied, as when the player taps away). True when there was one.
static func end_edit(viewport: Viewport) -> bool:
	var focused := viewport.gui_get_focus_owner()
	if focused is LineEdit or focused is TextEdit:
		focused.release_focus()
		return true
	return false
