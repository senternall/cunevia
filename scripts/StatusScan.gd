extends Node
# Runs on the loading screen: finds which library maps are Ranked or Approved on rhythia.com.
# A map is only checked once. It is recorded in "status_scanned" after every
# page has loaded, so an interrupted scan starts again at the next launch.

const LocalRatings = preload("res://scripts/LocalRatings.gd")
const API_URL = "https://production.rhythia.com/api/getBeatmaps"
const STATUSES = ["RANKED","APPROVED"]
const LENGTH_SLACK_MS = 1500
const MAX_PAGES = 1000 # guards against a server that never returns a short page

signal progress(text)
signal finished

var unscanned:Array = []
var by_id:Dictionary = {} # online id -> map
var by_title:Dictionary = {} # lowercase title -> maps
var status:int = 0
var page:int = 1
var api:HTTPRequest

func _done():
	emit_signal("finished")
	queue_free()

func _ready():
	if !ProjectSettings.get_setting("application/networking/enabled"):
		_done()
		return
	var done = LocalRatings.load_data().get("status_scanned",{})
	for song in Rhythia.registry_song.get_items():
		if !song.is_online and !done.has(song.id): unscanned.append(song)
	if unscanned.empty():
		_done()
		return
	api = HTTPRequest.new()
	add_child(api)
	api.use_threads = true
	api.timeout = 30
	api.connect("request_completed",self,"_on_page")
	_fetch()

func _fetch():
	emit_signal("progress","Checking ranked maps\n%s, page %d" % [STATUSES[status].capitalize(),page])
	var body = {session = "", page = page, status = STATUSES[status],
		sort = "newest", sortDirection = "asc", showExplicit = true}
	if api.request(API_URL,["Content-Type: application/json"],true,HTTPClient.METHOD_POST,to_json(body)) != OK:
		_abort()

func _abort():
	print("Ranked status scan failed; it will run again next launch")
	_done()

func _on_page(result:int,code:int,_headers:PoolStringArray,body:PoolByteArray):
	var parsed = JSON.parse(body.get_string_from_utf8())
	var data = parsed.result if parsed.error == OK else null
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or !(data is Dictionary) or !(data.get("beatmaps") is Array):
		_abort()
		return
	for map in data.beatmaps:
		by_id[int(map.id)] = map
		var title = str(map.get("title","")).strip_edges().to_lower()
		if !by_title.has(title): by_title[title] = []
		by_title[title].append(map)
	if !data.beatmaps.empty() and data.beatmaps.size() >= int(data.get("viewPerPage",50)):
		page += 1
		if page > MAX_PAGES: _abort()
		else: _fetch()
		return
	status += 1
	page = 1
	if status < STATUSES.size(): _fetch()
	else: _apply()

# A known online id is exact. Other maps need the same title and nearly the same length.
func _find(song,online_ids:Dictionary):
	var online_id:int = online_ids.get(song.id,0)
	if online_id == 0 and song.filePath != null:
		var file = str(song.filePath).get_file().get_basename()
		if file.begins_with("rhythia_"): online_id = int(file.trim_prefix("rhythia_"))
	if online_id > 0: return by_id.get(online_id)
	if song.last_ms <= 0: return null
	for map in by_title.get(song.name.strip_edges().to_lower(),[]):
		if map.get("length") != null and abs(float(map.length) - song.last_ms) <= LENGTH_SLACK_MS:
			return map
	return null

func _apply():
	var data = LocalRatings.load_data()
	var online_ids:Dictionary = {}
	var online = data.get("online",{})
	for key in online:
		online_ids[online[key]] = int(key)
	var done = data.get("status_scanned",{})
	var found:int = 0
	for song in unscanned:
		done[song.id] = true
		var map = _find(song,online_ids)
		if map == null: continue
		var stars = map.get("starRating")
		if stars == null: stars = data.maps.get(song.id,{}).get("stars")
		if stars == null:
			done.erase(song.id) # no rating yet, so look again next launch
			continue
		if !data.maps.has(song.id) or !data.maps[song.id].ranked: found += 1
		data.maps[song.id] = {stars = float(stars), ranked = true}
	data.status_scanned = done
	LocalRatings.save_data(data) # one write for the whole scan
	if found > 0:
		get_tree().call_group("map_list","refresh_songs")
		Globals.notify(Globals.NOTIFY_INFO,"%d map(s) marked as ranked" % found,"Ranked status scan")
	_done()
