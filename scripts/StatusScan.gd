extends Node
# Runs on the loading screen: finds which library maps are Ranked or Approved on rhythia.com.
# Maps are looked up by id, never by name: the online id when it is known, and
# otherwise the song id stored in the map file. Each map is only asked about once;
# the ones the server didn't answer are tried again at the next launch.

const LocalRatings = preload("res://scripts/LocalRatings.gd")
const API = "https://production.rhythia.com/api/"
const RANKED_STATUSES = ["RANKED","APPROVED"]
const WORKERS = 6 # one request per map, so several run at once
const MAX_FAILURES = 5 # in a row, before giving up until the next launch
const SAVE_EVERY = 200 # so quitting during a long scan doesn't lose it all

signal progress(text)
signal finished

var queue:Array = []
var online_ids:Dictionary = {} # song id -> online id
var jobs:Dictionary = {} # worker -> map it is asking about
var total:int = 0
var answered:int = 0
var failures:int = 0
var found:int = 0
var removed:int = 0
var stopped:bool = false
var data:Dictionary

func _done():
	emit_signal("finished")
	queue_free()

func _ready():
	if !ProjectSettings.get_setting("application/networking/enabled"):
		_done()
		return
	data = LocalRatings.load_data()
	data.erase("status_scanned") # left by the old scan, which matched by name
	if !data.has("id_scanned"): data.id_scanned = {}
	for song in Rhythia.registry_song.get_items():
		if !song.is_online and !data.id_scanned.has(song.id): queue.append(song)
	if queue.empty():
		_done()
		return
	total = queue.size()
	var online = data.get("online",{})
	for key in online:
		online_ids[online[key]] = int(key)
	_show_progress()
	for i in range(int(min(WORKERS,total))):
		var worker = HTTPRequest.new()
		add_child(worker)
		worker.use_threads = true
		worker.timeout = 30
		worker.connect("request_completed",self,"_on_map",[worker])
		jobs[worker] = null
	for worker in jobs.keys():
		_next(worker)

func _show_progress():
	emit_signal("progress","Checking ranked maps\n%d / %d" % [answered,total])

func _online_id(song) -> int:
	var online_id:int = online_ids.get(song.id,0)
	if online_id == 0 and song.filePath != null:
		var file = str(song.filePath).get_file().get_basename()
		if file.begins_with("rhythia_"): online_id = int(file.trim_prefix("rhythia_"))
	return online_id

func _next(worker:HTTPRequest):
	if stopped: return
	if queue.empty():
		jobs.erase(worker)
		if jobs.empty(): _finish()
		return
	var song = queue.pop_front()
	jobs[worker] = song
	var online_id = _online_id(song)
	var url = API + "getBeatmapPageById"
	var body = {session = "", mapId = song.id, limit = 1}
	if online_id > 0:
		url = API + "getBeatmapPage"
		body = {session = "", id = online_id}
	if worker.request(url,["Content-Type: application/json"],true,HTTPClient.METHOD_POST,to_json(body)) != OK:
		_failed(worker)

func _failed(worker:HTTPRequest):
	failures += 1
	if failures >= MAX_FAILURES:
		print("Ranked status scan failed; it will continue next launch")
		stopped = true
		_finish()
	else:
		call_deferred("_next",worker)

func _on_map(result:int,code:int,_headers:PoolStringArray,body:PoolByteArray,worker:HTTPRequest):
	if stopped: return
	var parsed = JSON.parse(body.get_string_from_utf8())
	var response = parsed.result if parsed.error == OK else null
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or !(response is Dictionary) or response.has("error"):
		_failed(worker)
		return
	failures = 0
	_apply(jobs[worker],response.get("beatmap"))
	answered += 1
	if answered % SAVE_EVERY == 0: LocalRatings.save_data(data)
	_show_progress()
	_next(worker)

# An answer without a beatmap means the site has no map with this id
func _apply(song,map):
	var status = str(map.get("status","")) if map is Dictionary else ""
	var known = data.maps.get(song.id)
	if status in RANKED_STATUSES:
		var stars = map.get("starRating")
		if stars == null and known != null: stars = known.stars
		if stars == null: stars = 0.0 # calculated right after this scan
		if known == null or !known.ranked: found += 1
		_set_entry(song.id,float(stars),true)
	elif status != "LEGACY" and known != null and known.ranked:
		# the map browser counts Legacy as ranked, so those are left alone
		removed += 1
		_set_entry(song.id,float(known.stars),false)
	data.id_scanned[song.id] = true

# Only the ranked status comes from the site: calculated stars are kept
func _set_entry(id:String,stars:float,ranked:bool):
	if LocalRatings.needs_rating(id): data.maps[id] = {stars = stars, ranked = ranked}
	else: data.maps[id].ranked = ranked

func _finish():
	LocalRatings.save_data(data)
	if found > 0 or removed > 0:
		get_tree().call_group("map_list","refresh_songs")
		var lines:PoolStringArray = []
		if found > 0: lines.append("%d map(s) marked as ranked" % found)
		if removed > 0: lines.append("%d map(s) no longer marked as ranked" % removed)
		Globals.notify(Globals.NOTIFY_INFO,lines.join("\n"),"Ranked status scan")
	_done()
