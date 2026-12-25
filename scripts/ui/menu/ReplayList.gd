extends VBoxContainer

# Replays of the selected map, shown under the personal best
var title:Label
var list:VBoxContainer
var starting:bool = false

func _ready():
	title = Label.new()
	title.align = Label.ALIGN_CENTER
	add_child(title)
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.scroll_horizontal_enabled = false
	add_child(scroll)
	list = VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(list)

# Replay files are named <map id>.<year-month-day_hour-minute-second>.sspre
func _find(id:String) -> Array:
	var found:Array = []
	var dir = Directory.new()
	var folder = Globals.p("user://replays")
	if dir.open(folder) != OK: return found
	dir.list_dir_begin(true)
	var name = dir.get_next()
	while name != "":
		var extension = name.get_extension()
		var base = name.get_basename()
		if (extension == "sspr" or extension == "sspre") and (base == id or base.begins_with(id + ".")):
			var path = folder.plus_file(name)
			found.append({path = path, time = _time(base,path)})
		name = dir.get_next()
	dir.list_dir_end()
	found.sort_custom(self,"_newest")
	return found

# Local time from the file name, or from the file itself for renamed replays
func _time(base:String,path:String) -> int:
	var parts = base.get_extension().replace("_","-").split("-")
	if parts.size() == 6:
		return OS.get_unix_time_from_datetime({
			year = int(parts[0]), month = int(parts[1]), day = int(parts[2]),
			hour = int(parts[3]), minute = int(parts[4]), second = int(parts[5])
		})
	return File.new().get_modified_time(path) + OS.get_time_zone_info().bias * 60

func _newest(a,b): return a.time > b.time

func show_song(song:Song):
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	var replays = _find(song.id)
	title.text = "Replays (%d)" % replays.size() if !replays.empty() else "No replays"
	for replay in replays:
		var date = OS.get_datetime_from_unix_time(replay.time)
		var button = Button.new()
		button.text = "Watch  %04d-%02d-%02d  %02d:%02d" % [date.year,date.month,date.day,date.hour,date.minute]
		button.mouse_filter = MOUSE_FILTER_PASS
		button.connect("pressed",self,"_play",[replay.path])
		list.add_child(button)

func _play(path:String):
	if starting: return
	starting = true
	Rhythia.replay = Replay.new()
	Rhythia.replaying = true
	Rhythia.replay_path = path
	get_tree().root.get_node("Menu").black_fade_target = true
	yield(get_tree().create_timer(0.35),"timeout")
	get_tree().change_scene("res://scenes/loaders/songload.tscn")
