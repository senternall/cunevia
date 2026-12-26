extends Node
# Runs on the loading screen: works out the star rating of every library map
# that doesn't have a calculated one yet, on a background thread.

const LocalRatings = preload("res://scripts/LocalRatings.gd")
const StarCalc = preload("res://scripts/StarCalc.gd")
const SAVE_EVERY = 200

signal progress(text)
signal finished

var thread:Thread = Thread.new()
var lock:Mutex = Mutex.new()
var queue:Array = []
var results:Array = [] # [song id, stars], filled by the thread
var total:int = 0
var done_count:int = 0
var unsaved:int = 0
var running:bool = false
var stop:bool = false

func _ready():
	for song in Rhythia.registry_song.get_items():
		if !song.is_online and !song.is_broken and LocalRatings.needs_rating(song.id):
			queue.append(song)
	total = queue.size()
	if total == 0:
		_done()
		return
	running = true
	emit_signal("progress","Calculating star ratings\n0 / %d" % total)
	thread.start(self,"_rate_all",queue)

# Reads a private copy of the notes, so the shared map is never touched
static func read_map_notes(map:Song) -> Array:
	var copy = Song.new()
	match map.songType:
		Globals.MAP_SSPM, Globals.MAP_SSPM2: copy.load_from_sspm(map.filePath)
		Globals.MAP_TXT: copy.setup_from_file(map.initFile,map.musicFile)
		Globals.MAP_RAW: copy.setup_from_data(map.rawData,map.musicFile)
		Globals.MAP_VULNUS: copy.setup_from_vulnus_json(map.filePath,map.musicFile)
		_: return []
	return copy._parse_notes() # not read_notes(), which caches every map to disk

func _rate_all(songs:Array):
	for song in songs:
		if stop: return
		var notes = read_map_notes(song)
		var stars = -1.0 if notes.empty() else StarCalc.rate(notes)
		lock.lock()
		results.append([song.id,stars])
		lock.unlock()

func _process(_delta):
	if !running: return
	lock.lock()
	var ready = results
	results = []
	lock.unlock()
	if ready.empty(): return
	for result in ready:
		done_count += 1
		if result[1] < 0: continue # couldn't be read, try again next launch
		LocalRatings.put_stars(result[0],result[1])
		unsaved += 1
	if unsaved >= SAVE_EVERY:
		unsaved = 0
		LocalRatings.save_data(LocalRatings.load_data())
	emit_signal("progress","Calculating star ratings\n%d / %d" % [done_count,total])
	if done_count >= total:
		running = false
		LocalRatings.save_data(LocalRatings.load_data())
		_done()

func _done():
	emit_signal("finished")
	queue_free()

func _exit_tree():
	stop = true
	if thread.is_active(): thread.wait_to_finish()
