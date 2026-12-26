extends Node
# Counts the RP of saved replays towards the local top plays. Each replay is
# scanned once. Top plays are keyed by map, so only the best pass of a map
# counts, whatever its speed or mods.

signal finished(changed)

const LocalRatings = preload("res://scripts/LocalRatings.gd")
const ReplayList = preload("res://scripts/ui/menu/ReplayList.gd")
const LatestTask = preload("res://scripts/ui/menu/LatestTask.gd")
const BATCH = 25 # progress is saved after each one

var helper = ReplayList.new() # never shown, used for its replay reading and RP rules
var task:Node
var queue:Array = []
var changed:bool = false
var running:bool = false
var unsaved:int = 0

func _ready():
	task = LatestTask.new()
	task.connect("done",self,"_on_read")
	add_child(task)

func _notification(what):
	if what == NOTIFICATION_EXIT_TREE: _save()
	if what == NOTIFICATION_PREDELETE: helper.free()

# Returns true if there is work, in which case "finished" follows
func scan() -> bool:
	if running: return false
	var data = LocalRatings.load_data()
	var scanned = data.get("scanned",{})
	var folder = Globals.p("user://replays")
	var dir = Directory.new()
	if dir.open(folder) != OK: return false
	queue = []
	var library:Dictionary = {} # built once; a registry miss searches every map
	dir.list_dir_begin(true)
	var name = dir.get_next()
	while name != "":
		if name.get_extension() in ["sspr","sspre"] and !scanned.has(name):
			var id = name.get_basename().get_basename()
			# maps without a star rating or not installed are left for a later scan
			if data.maps.has(id) and library.empty():
				for item in Rhythia.registry_song.get_items(): library[item.id] = item
			var song = library.get(id) if data.maps.has(id) else null
			if song:
				queue.append({file = name, path = folder.plus_file(name), id = id, note_count = song.note_count, title = song.name})
		name = dir.get_next()
	dir.list_dir_end()
	if queue.empty(): return false
	changed = false
	running = true
	_read_next()
	return true

func _read_next():
	if queue.empty():
		_save()
		running = false
		emit_signal("finished",changed)
		return
	var batch:Array = []
	while !queue.empty() and batch.size() < BATCH: batch.append(queue.pop_back())
	task.start("read",self,"_read_batch",batch)

# Runs on a background thread
func _read_batch(batch:Array) -> Array:
	for entry in batch: entry.info = helper._read(entry.path)
	return batch

func _on_read(_key,batch:Array):
	var data = LocalRatings.load_data()
	if !data.has("scanned"): data.scanned = {}
	if !data.has("details"): data.details = {}
	for entry in batch:
		data.scanned[entry.file] = true
		if _count(data,entry): changed = true
	# writing the whole file after every batch stutters, so save now and then
	unsaved += 1
	if unsaved >= 20: _save()
	_read_next()

func _save():
	if unsaved == 0: return
	unsaved = 0
	LocalRatings.save_data(LocalRatings.load_data())

# Same rules as a freshly played run (Game.award_local_rp)
func _count(data:Dictionary,entry:Dictionary) -> bool:
	var info:Dictionary = entry.info
	if !info.ok or info.judged == 0: return false
	var passed = !info.gave_up and info.judged >= entry.note_count
	var accuracy = float(info.hits) / info.judged
	helper.stars = float(data.maps[entry.id].stars)
	var rp = helper._rp(info,accuracy,passed) # 0 for fails, pauses and practice
	if rp <= 0: return false
	var speed = 1.0
	var speeds = {"s:---": Globals.SPEED_MMM, "s:--": Globals.SPEED_MM, "s:-": Globals.SPEED_M,
		"s:+": Globals.SPEED_P, "s:++": Globals.SPEED_PP, "s:+++": Globals.SPEED_PPP, "s:++++": Globals.SPEED_PPPP}
	for part in info.state.split(";",false):
		if part.begins_with("s:c"): speed = float(part.substr(3))
		elif speeds.has(part): speed = Globals.speed_multi[speeds[part]]
	var mods:Array = []
	var parts = info.state.split(";",false)
	for mod in ["mirror_x","mirror_y","hardrock","nofail"]:
		if ("m_" + mod) in parts: mods.append("mod_" + mod)
	var run = {
		speed = speed, mods = mods,
		id = entry.id, title = entry.title, legal = LocalRatings.is_ranked_speed(speed),
		paused = false, passed = true, accuracy = accuracy, rp = rp, misses = info.judged - info.hits,
		date = helper._time(entry.file.get_basename(),entry.path) - OS.get_time_zone_info().bias * 60
	}
	var added = false
	if !data.details.has(entry.id) or rp > int(data.best.get(entry.id,0)):
		data.best[entry.id] = rp
		data.details[entry.id] = run
		added = true
	if run.legal and (!data.rdetails.has(entry.id) or rp > int(data.rbest.get(entry.id,0))):
		data.rbest[entry.id] = rp
		data.rdetails[entry.id] = run
		added = true
	return added
