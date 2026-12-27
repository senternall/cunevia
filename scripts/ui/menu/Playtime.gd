extends Node
# Playtime and other statistics, taken from your saved replays.
# Each replay is read once and its results cached, so later scans only open new
# files, and deleting a replay doesn't take its time away.

signal finished

const PATH = "user://playtime_v3.json"
const LatestTask = preload("res://scripts/ui/menu/LatestTask.gd")
const MAX_MS = 6 * 60 * 60 * 1000 # anything longer is a damaged header

const LocalRatings = preload("res://scripts/LocalRatings.gd")
const BATCH = 200 # saved after each batch, so quitting mid-scan loses little

var runs:Dictionary = {} # replay file name -> [ms, judged, hits, pauses, gave up, map id, practice]
var queue:Array = []
var total_ms:float = 0
var scanning:bool = false
var task:Node

func _ready():
	task = LatestTask.new()
	task.connect("done",self,"_on_read")
	add_child(task)
	var file = File.new()
	if file.open(PATH,File.READ) != OK: return
	var parsed = JSON.parse(file.get_as_text())
	file.close()
	if parsed.error == OK and parsed.result is Dictionary:
		runs = parsed.result
		for run in runs.values(): total_ms += float(run[0])

func scan():
	if scanning: return
	var folder = Globals.p("user://replays")
	var dir = Directory.new()
	if dir.open(folder) != OK: return # downloaded replays sit in a subfolder, which is skipped
	var fresh:Array = []
	dir.list_dir_begin(true)
	var name = dir.get_next()
	while name != "":
		if !dir.current_is_dir() and name.get_extension() in ["sspr","sspre"] and !runs.has(name):
			fresh.append([name,folder.plus_file(name)])
		name = dir.get_next()
	dir.list_dir_end()
	if fresh.empty(): return
	scanning = true
	queue = fresh
	_next_batch()

func _next_batch():
	var batch = queue.slice(0,int(min(BATCH,queue.size())) - 1)
	queue = queue.slice(batch.size(),queue.size() - 1) if queue.size() > batch.size() else []
	task.start("read",self,"_read_all",batch)

# Runs on a background thread
func _read_all(files:Array) -> Dictionary:
	var out:Dictionary = {}
	for entry in files:
		var run = _read_run(entry[1])
		if !run.empty(): out[entry[0]] = run # unfinished or unreadable ones are tried again later
	return out

func _on_read(_key,found:Dictionary):
	for name in found:
		runs[name] = found[name]
		total_ms += found[name][0]
	if !found.empty():
		var file = File.new()
		if file.open(PATH,File.WRITE) == OK:
			file.store_string(to_json(runs))
			file.close()
	if queue.empty(): scanning = false
	else: _next_batch()
	emit_signal("finished")

# One replay's results, or [] if it can't be read or never finished.
# "ms" is the real time the recording covers.
func _read_run(path:String) -> Array:
	var file = File.new()
	if file.open(path,File.READ) != OK: return []
	if file.get_buffer(4) != Replay.file_sig: return []
	var sv = file.get_16()
	if sv == 0 or sv > Replay.current_sv: return []
	file.get_64()
	if sv >= 4: file.get_line() # hardware id
	var id:String = file.get_line()
	var state:String = file.get_line()
	if sv >= 3: file.seek(file.get_position() + 7 * 4 + 1 + 4)
	file.get_8()
	var end_ms = file.get_32()
	if file.get_32() == 0: return [] # recording never finished
	var results = {}
	var pauses = 0
	var gave_up = false
	# In a map queue the clock keeps running from one map to the next,
	# so a replay's own time starts at its first timestamp
	var start_ms = -1
	while file.get_position() < file.get_len():
		var kind = file.get_8()
		if kind == Globals.RS_END: break
		if kind == Globals.RS_HIT: results[file.get_32()] = true
		elif kind == Globals.RS_MISS: results[file.get_32()] = false
		else:
			var at = file.get_32()
			if start_ms < 0: start_ms = 0 if at > 0x7fffffff else at # very old replays: negative lead-in
			if kind == Globals.RS_CURSOR: file.seek(file.get_position() + 8)
			elif kind == Globals.RS_PAUSE: pauses += 1
			elif kind == Globals.RS_GIVEUP: gave_up = true
	var ms = 0
	if end_ms <= MAX_MS and start_ms <= end_ms: ms = end_ms - int(max(0,start_ms))
	var dot = id.find_last(".")
	return [ms,results.size(),results.values().count(true),pauses,gave_up,
		id.substr(0,dot) if dot > 0 else id,"so:" in state]

# Figures over every counted replay; "--" where there is nothing to go on
func summary() -> Dictionary:
	var maps = LocalRatings.load_data().maps
	var played = 0 # runs that can be judged as a win or not
	var wins = 0
	var combos = 0
	var acc = 0.0
	var scored = 0
	var pauses = 0
	var stars = 0.0
	var rated = 0
	var diff = 0.0
	var diffs = 0
	# built once: asking the registry for a map that isn't installed searches all of them
	var library:Dictionary = {}
	for item in Rhythia.registry_song.get_items(): library[item.id] = item
	for run in runs.values():
		pauses += int(run[3])
		if run[1] > 0:
			acc += float(run[2]) / run[1]
			scored += 1
		var id = run[5]
		if maps.has(id) and float(maps[id].stars) > 0:
			stars += float(maps[id].stars)
			rated += 1
		var song = library.get(id)
		if song == null: continue
		if song.difficulty >= 0:
			diff += song.difficulty
			diffs += 1
		if run[6] or (run[1] == 0 and !run[4]): continue
		played += 1
		if !run[4] and run[1] >= song.note_count:
			wins += 1
			if run[2] == run[1]: combos += 1
	return {
		win_rate = "%.2f%%" % (100.0 * wins / played) if played else "--",
		combos = str(combos) if played else "--",
		accuracy = "%.2f%%" % (100.0 * acc / scored) if scored else "--",
		pauses = str(stepify(float(pauses) / runs.size(),0.01)) if runs.size() else "--",
		stars = "%.2f" % (stars / rated) if rated else "--",
		difficulty = diff / diffs if diffs else -1.0,
	}

# Always in hours, like "12.5 h"
func text() -> String:
	if scanning and total_ms == 0: return "..."
	return "%.1f h" % (total_ms / 3600000.0)
