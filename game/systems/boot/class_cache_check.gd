extends Node
## Autoload "ClassCacheCheck": stops the game with a clear message when Godot's list of
## named scripts (the class_name cache in game/.godot/) is out of date.
##
## Godot only refreshes that list when the editor scans the project. After pulling new
## scripts and running the game without opening the editor, any script that uses a new
## class_name fails to compile. The rover then has no script and simply won't move.
## This check uses no class_name of its own, so it still runs when the cache is stale.

const SCAN_ROOTS := ["res://systems/", "res://levels/"]


func _ready() -> void:
	if OS.has_feature("template"):
		return  # exported builds bake the class list in, so it can't go stale
	var missing := missing_classes()
	if missing.is_empty():
		return
	var text := ("Godot's list of game scripts is out of date, so parts of the game won't load "
		+ "(missing: %s).\n\nOpen the project in the Godot editor once and wait for it to finish "
		+ "importing, then run the game again. Or run: godot --path <repo>/game --import") \
		% ", ".join(missing)
	push_error("ClassCacheCheck: " + text)
	if DisplayServer.get_name() != "headless":
		OS.alert(text, "Shellbound: project needs a rescan")
	get_tree().quit(1)


## Names declared with class_name in the scanned folders that Godot doesn't know about.
func missing_classes() -> PackedStringArray:
	var known := {}
	for entry in ProjectSettings.get_global_class_list():
		known[str(entry["class"])] = true
	var missing := PackedStringArray()
	for root in SCAN_ROOTS:
		for path in _scripts_under(root):
			var name := _class_name_of(path)
			if name != "" and not known.has(name):
				missing.append(name)
	return missing


func _scripts_under(dir_path: String) -> PackedStringArray:
	var out := PackedStringArray()
	for file in DirAccess.get_files_at(dir_path):
		if file.get_extension() == "gd":
			out.append(dir_path + file)
	for sub in DirAccess.get_directories_at(dir_path):
		out.append_array(_scripts_under(dir_path + sub + "/"))
	return out


func _class_name_of(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	for i in 10:  # class_name sits at the top of every script here
		if f.eof_reached():
			break
		var line := f.get_line().strip_edges()
		if line.begins_with("class_name "):
			return line.trim_prefix("class_name ").split(" ")[0].strip_edges()
	return ""
