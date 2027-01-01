extends Node

signal rated
var quiet:bool = false

# Local RP, using rhythia.com's published formula and best-score weighting
const PATH = "user://local_ratings.json"
const StarCalc = preload("res://scripts/StarCalc.gd")

# Normal, S---, S--, S-, S+, S++, S+++ and S++++. Custom speeds can't earn ranked RP.
static func is_ranked_speed(speed:float) -> bool:
	for allowed in [1.0,1/1.35,1/1.25,1/1.15,1.15,1.25,1.35,1.45]:
		if abs(speed - allowed) < 0.001: return true
	return false

# The file is parsed once and then kept: it grows with every counted replay, and
# parsing it on each lookup froze the menus. save_data() is the only writer.
const CACHE = {}

static func load_data() -> Dictionary:
	if CACHE.has("data"): return CACHE.data
	var data = {}
	var file = File.new()
	if file.open(PATH,File.READ) == OK:
		var parsed = JSON.parse(file.get_as_text())
		file.close()
		if parsed.error == OK and parsed.result is Dictionary:
			data = parsed.result
	for key in ["maps","best"]:
		if !data.has(key): data[key] = {}
	if !data.has("rbest"): # older saves didn't record the speed
		data.rbest = data.best.duplicate(true)
		data.rdetails = data.get("details",{}).duplicate(true)
	if !data.has("rdetails"): data.rdetails = {}
	CACHE.data = data
	return data

# Turning a big profile into JSON takes long enough to freeze a frame (dying
# saves it every time), so a thread does that from a snapshot
static func save_data(data:Dictionary):
	CACHE.data = data
	data.erase("custom")
	var copy:Dictionary = {}
	for key in data:
		var value = data[key]
		copy[key] = value.duplicate() if value is Dictionary or value is Array else value
	if !CACHE.has("writer"): CACHE.writer = Writer.new()
	CACHE.writer.save(copy,PATH)

# Waits for the last save to reach the disk
static func flush():
	if CACHE.has("writer"): CACHE.writer.finish()

# Only the newest snapshot matters, so saves made while writing replace each other
class Writer:
	var thread:Thread = Thread.new()
	var lock:Mutex = Mutex.new()
	var next = null
	var busy:bool = false

	func save(data:Dictionary,path:String):
		lock.lock()
		next = data
		var start = !busy
		busy = true
		lock.unlock()
		if !start: return
		finish()
		thread.start(self,"_run",path)

	func finish():
		if thread.is_active(): thread.wait_to_finish()

	func _run(path:String):
		while true:
			lock.lock()
			var data = next
			next = null
			if data == null: busy = false
			lock.unlock()
			if data == null: return
			# written beside the real file first, so a crash can't truncate it
			var file = File.new()
			if file.open(path + ".tmp",File.WRITE) != OK: continue
			file.store_string(to_json(data))
			file.close()
			Directory.new().rename(path + ".tmp",path)

# Returns true if the run set a new best RP on that map
static func record_run(id:String,run:Dictionary,hits:int) -> bool:
	var data = load_data()
	data.play_count = int(data.get("play_count",0)) + 1
	data.squares_hit = int(data.get("squares_hit",0)) + hits
	var plays = data.get("plays",{})
	plays[id] = int(plays.get(id,0)) + 1
	data.plays = plays
	var recent = data.get("recent",[])
	recent.push_front(run)
	if recent.size() > 500: recent.resize(500) # the profile pages through these
	data.recent = recent
	run.id = id
	var details = data.get("details",{})
	# paused runs never count
	var is_best = run.passed and !run.paused and (!details.has(id) or run.rp > int(data.best.get(id,0)))
	if is_best:
		data.best[id] = max(run.rp,int(data.best.get(id,0)))
		details[id] = run
		data.details = details
	if run.passed and !run.paused and run.legal and (!data.rdetails.has(id) or run.rp > int(data.rbest.get(id,0))):
		data.rbest[id] = max(run.rp,int(data.rbest.get(id,0)))
		data.rdetails[id] = run
	save_data(data)
	return is_best and run.rp > 0

static func remember_map(id:String,stars:float,ranked:bool):
	var data = load_data()
	var known = data.maps.get(id)
	var entry = {stars = stars, ranked = ranked}
	if !needs_rating(id): # the site's stars never replace calculated ones
		entry.stars = known.stars
		entry.calc = known.calc
	if known != null and is_equal_approx(float(known.stars),entry.stars) and known.ranked == ranked: return
	data.maps[id] = entry
	save_data(data)

static func rp_for(stars:float,accuracy:float) -> int:
	var exponent = max(5.0,100.0 - 12.0 * stars)
	var ease_value = 0.0 if accuracy <= 0 else pow(2.0,exponent * accuracy - exponent)
	return int(round(pow(stars * ease_value * 100.0 / 2.0,2) / 1000.0)) * 2

# Best RP per map, each next score worth 97% of the one before, down to 5%
static func is_kind(data:Dictionary,id:String,kind:String) -> bool:
	var ranked = data.maps.has(id) and data.maps[id].ranked
	return ranked if kind == "ranked" else true

static func total_rp(kind:String="ranked") -> float:
	var data = load_data()
	var values:Array = []
	var best = data.rbest if kind == "ranked" else data.best
	for id in best:
		if is_kind(data,id,kind): values.append(best[id])
	values.sort()
	values.invert()
	var total = 0.0
	var weight = 100.0
	for value in values:
		total += value * weight / 100.0
		weight *= 0.97
		if weight < 5: break
	return total

static func get_setting(key:String,fallback):
	return load_data().get("settings",{}).get(key,fallback)

static func set_setting(key:String,value):
	var data = load_data()
	var settings = data.get("settings",{})
	settings[key] = value
	data.settings = settings
	save_data(data)

# Stars always come from StarCalc. Site values are only held until a map has
# been calculated, and entries from older versions get calculated again.
static func needs_rating(id:String) -> bool:
	var known = load_data().maps.get(id)
	return known == null or int(known.get("calc",0)) != StarCalc.VERSION

# Stores a calculated rating without saving, so a scan can save in batches
static func put_stars(id:String,stars:float):
	var data = load_data()
	var known = data.maps.get(id)
	data.maps[id] = {stars = stars, ranked = known != null and known.ranked, calc = StarCalc.VERSION}
	# fill in the RP of a run that finished before the rating was known
	var run = data.get("details",{}).get(id)
	if run != null and run.rp == 0 and run.has("mult") and run.get("passed",false) and !run.get("paused",false):
		run = run.duplicate() # a save may still be reading the old one
		data.details[id] = run
		run.rp = rp_for(stars * run.mult,run.accuracy)
		data.best[id] = run.rp
		if run.get("legal",true):
			data.rbest[id] = run.rp
			data.rdetails[id] = run

# Maps opened by the editor keep the same id while their notes change,
# so a stored rating can't be trusted and they are rated on every load
static func rate_editor_map(id:String,notes:Array):
	var data = load_data()
	if notes.empty(): data.maps.erase(id)
	else: put_stars(id,StarCalc.rate(notes))
	save_data(data)

func rate_unknown(id:String,notes:Array):
	if !notes.empty():
		var stars = StarCalc.rate(notes)
		put_stars(id,stars)
		save_data(load_data())
		emit_signal("rated")
		if !quiet: Globals.notify(Globals.NOTIFY_INFO,"%.2f stars" % stars,"Star rating")
	queue_free()
