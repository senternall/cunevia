extends Panel

const Formats = preload("res://scripts/content/Formats.gd")
const UIStyle = preload("res://scripts/ui/menu/UIStyle.gd")
var page_margin:MarginContainer

const LocalRatings = preload("res://scripts/LocalRatings.gd")
var rank_api:HTTPRequest
var my_rank:int = 0
var my_rank_label:Label
var low_page:int = 1
var high_page:int = 1
var search_page:int = 1
var searched_rp:float = -1
var kind:String = "ranked"
const KINDS = {"ranked":"Ranked","unranked":"Unranked"}
var importer:Node

# Player leaderboard and profiles from rhythia.com
const API = "https://production.rhythia.com/api/"
const BLUE = Color("#60a5fa")
const GREY = Color("#a1a1aa")

var scroll:ScrollContainer
var content:VBoxContainer
var api:HTTPRequest
var scores_api:HTTPRequest
var avatar_api:HTTPRequest
var watch_api:HTTPRequest
var watching:bool = false
var avatar:TextureRect
var scores_box:VBoxContainer
const PAGE = 10
var avg_labels:Array = []
var page:int = 1
var spin:bool = false
var profile_id:int = -1 # -1 board, -2 your own profile
var loaded:bool = false

func _ready():
	add_stylebox_override("panel",UIStyle.box(UIStyle.BG))
	theme = UIStyle.make_theme()
	scroll = ScrollContainer.new()
	scroll.scroll_horizontal_enabled = false
	scroll.connect("resized",self,"_center")
	add_child(scroll)
	scroll.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	page_margin = MarginContainer.new()
	page_margin.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(page_margin)
	content = VBoxContainer.new()
	content.add_constant_override("separation",10)
	page_margin.add_child(content)

	api = _http("_on_data")
	scores_api = _http("_on_scores")
	avatar_api = _http("_on_avatar")
	rank_api = _http("_on_rank")
	watch_api = HTTPRequest.new()
	add_child(watch_api)
	watch_api.use_threads = true
	watch_api.timeout = 120
	connect("visibility_changed",self,"_on_shown")

func _center():
	UIStyle.center(page_margin)

func _on_shown():
	# your profile is rebuilt each time so new scores show up
	if is_visible_in_tree() and (!loaded or profile_id == -2): show_me()

func _box(color:Color) -> StyleBoxFlat:
	return UIStyle.box(color,UIStyle.LINE,0,18)

func _big(label:Label,size:int):
	label.add_font_override("font",UIStyle.font(size,true))

func _http(method:String) -> HTTPRequest:
	var http = HTTPRequest.new()
	add_child(http)
	http.use_threads = true
	http.timeout = 30
	http.connect("request_completed",self,method)
	return http

func _post(http:HTTPRequest,endpoint:String,body:Dictionary):
	http.cancel_request()
	body.session = ""
	http.request(API + endpoint,["Content-Type: application/json"],true,HTTPClient.METHOD_POST,to_json(body))

func _response(result:int,code:int,body:PoolByteArray):
	if result != HTTPRequest.RESULT_SUCCESS or code != 200: return null
	var parsed = JSON.parse(body.get_string_from_utf8())
	if parsed.error != OK or !(parsed.result is Dictionary) or parsed.result.has("error"): return null
	return parsed.result

func _text(data:Dictionary,key:String,fallback:String="") -> String:
	var value = data.get(key)
	return fallback if value == null else str(value)

func _num(data:Dictionary,key:String) -> float:
	var value = data.get(key)
	return 0.0 if value == null else float(value)

func _comma(value:float) -> String:
	var digits = str(int(round(value)))
	for i in range(digits.length() - 3,0,-3):
		digits = digits.insert(i,",")
	return digits

func _label(parent:Node,text:String,color:Color=Color.white,expand:bool=false) -> Label:
	var label = Label.new()
	label.text = text
	label.add_color_override("font_color",color)
	if expand:
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		label.clip_text = true
	parent.add_child(label)
	return label

func _button(parent:Node,text:String,method:String,binds:Array=[]) -> Button:
	var button = Button.new()
	button.text = text
	button.mouse_filter = MOUSE_FILTER_PASS # let the wheel scroll the page
	button.connect("pressed",self,method,binds)
	parent.add_child(button)
	return button

func _card(parent:Node) -> VBoxContainer:
	var panel = PanelContainer.new()
	panel.mouse_filter = MOUSE_FILTER_PASS
	panel.add_stylebox_override("panel",_box(UIStyle.CARD))
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(panel)
	var box = VBoxContainer.new()
	box.add_constant_override("separation",6)
	panel.add_child(box)
	return box

func _clear():
	watch_api.cancel_request()
	if watching: watch_api.emit_signal("request_completed",HTTPRequest.RESULT_REQUEST_FAILED,0,PoolStringArray(),PoolByteArray())
	scores_api.cancel_request()
	avatar_api.cancel_request()
	avatar = null
	scores_box = null
	scroll.scroll_vertical = 0
	for child in content.get_children():
		content.remove_child(child)
		child.queue_free()

# ---- leaderboard ----

func show_board():
	profile_id = -1
	_clear()
	_button(content,"< My profile","show_me").size_flags_horizontal = 0
	_big(_label(content,"Leaderboards"),34)
	var bar = HBoxContainer.new()
	content.add_child(bar)
	_button(bar,"Lock","_set_spin",[false]).disabled = !spin
	_button(bar,"Spin","_set_spin",[true]).disabled = spin
	_label(content,"Loading...",GREY)
	_post(api,"getLeaderboard",{page = page,spin = spin})

func _set_spin(value:bool):
	spin = value
	page = 1
	show_board()

func _turn(step:int):
	page += step
	show_board()

func _build_board(data:Dictionary):
	loaded = true
	content.get_child(content.get_child_count() - 1).queue_free()
	var per_page = int(data.get("viewPerPage",50))
	var rank = (page - 1) * per_page
	var players = data.get("leaderboard",[])
	var mine = LocalRatings.total_rp("ranked")
	var mine_row = my_rank - 1 - (page - 1) * per_page
	var added = 0
	for player in players:
		if !spin and my_rank > 0 and added == mine_row:
			rank += 1
			_my_row(rank,mine)
		added += 1
		rank += 1
		var name = _text(player,"username","Unknown")
		if player.get("clans") is Dictionary: name = "[%s] %s" % [player.clans.acronym,name]
		var row = _button(content,"","show_profile",[int(player.id)])
		row.rect_min_size.y = 52
		var line = HBoxContainer.new()
		line.mouse_filter = MOUSE_FILTER_IGNORE
		line.add_constant_override("separation",16)
		row.add_child(line)
		line.set_anchors_and_margins_preset(Control.PRESET_WIDE,Control.PRESET_MODE_MINSIZE,8)
		_label(line,"#%d" % rank,GREY).rect_min_size.x = 56
		_label(line,_text(player,"flag"),GREY).rect_min_size.x = 32
		_label(line,name,Color.white,true)
		_label(line,"%s plays" % _comma(_num(player,"play_count")),GREY)
		_label(line,"%s RP" % _comma(_num(player,"spin_skill_points" if spin else "skill_points")),BLUE).rect_min_size.x = 110
	if !spin and my_rank > 0 and mine_row == players.size() and players.size() < per_page:
		_my_row(rank + 1,mine)
	var foot = HBoxContainer.new()
	content.add_child(foot)
	_button(foot,"< Prev","_turn",[-1]).disabled = page <= 1
	_button(foot,"Next >","_turn",[1]).disabled = players.size() < per_page
	_label(foot,"Page %d" % page,GREY)

func _my_row(rank:int,rp:float):
	var row = _button(content,"#%d     You     %s RP" % [rank,_comma(rp)],"show_me")
	row.rect_min_size.y = 52
	row.add_stylebox_override("normal",_box(Color("#1e3a5f")))

# ---- your own profile, from scores saved on this computer ----

func _on_imported(changed:bool):
	if changed and profile_id == -2: show_me()

func show_me():
	if importer == null:
		importer = preload("res://scripts/ui/menu/ReplayImport.gd").new()
		importer.connect("finished",self,"_on_imported")
		add_child(importer)
	importer.scan()
	profile_id = -2
	loaded = true
	_clear()
	api.cancel_request()
	var data = LocalRatings.load_data()
	var rp = LocalRatings.total_rp(kind)
	var tabs = HBoxContainer.new()
	content.add_child(tabs)
	for key in KINDS:
		_button(tabs,KINDS[key],"_set_kind",[key]).disabled = key == kind
	_button(content,"View all players >","show_board").size_flags_horizontal = 0

	var head = _card(content)
	_big(_label(head,"You - %s" % KINDS[kind]),34)
	my_rank_label = _label(head,"Global  #...",BLUE)
	_big(my_rank_label,22)
	_big(_label(head,"%s Rhythm Points" % _comma(rp)),22)

	var details = data.rdetails if kind == "ranked" else data.get("details",{})
	var best = data.rbest if kind == "ranked" else data.best
	var top:Array = []
	for id in best:
		if best[id] <= 0 or !LocalRatings.is_kind(data,id,kind): continue
		var run = details.get(id,{})
		if run.empty(): # saved before run details were recorded
			var song = Rhythia.registry_song.get_item(id)
			run = {title = song.name if song else id, rp = best[id]}
		top.append(run)
	top.sort_custom(self,"_by_rp")

	var accuracy = 0.0
	var counted = 0
	var sum = 0.0
	for run in top:
		sum += run.rp
		if run.has("accuracy"):
			accuracy += run.accuracy
			counted += 1

	var stats = _stat_row()
	_stat(stats,"Play Count",_comma(_num(data,"play_count")))
	_stat(stats,"Squares Hit",_comma(_num(data,"squares_hit")))
	_stat(stats,"Avg. Accuracy","%.2f%%" % (accuracy / counted * 100) if counted > 0 else "--")
	_stat(stats,"Avg. RP",str(int(round(sum / top.size()))) if !top.empty() else "--")

	scores_box = VBoxContainer.new()
	content.add_child(scores_box)
	_local_list("Top scores",top,true)
	_local_list("Recent scores",_of_kind(data,data.get("recent",[])),false)
	_most_played(data)
	rank_api.cancel_request()
	if kind == "ranked": _find_rank(rp)
	else: my_rank_label.text = "Only on this computer"

# Counted from the play log and from saved replays, whichever knows more.
# The log covers plays without replays; replays cover plays from before the log.
func _play_counts(data:Dictionary) -> Array:
	var replays:Dictionary = {}
	var dir = Directory.new()
	if dir.open(Globals.p("user://replays")) == OK:
		dir.list_dir_begin(true)
		var file = dir.get_next()
		while file != "":
			if file.get_extension() in ["sspr","sspre"]:
				var id = file.get_basename().get_basename()
				replays[id] = replays.get(id,0) + 1
			file = dir.get_next()
		dir.list_dir_end()
	var logged = data.get("plays",{})
	for id in logged:
		replays[id] = max(int(logged[id]),replays.get(id,0))
	var out:Array = []
	for id in replays: out.append({id = id, plays = int(replays[id])})
	out.sort_custom(self,"_by_plays")
	return out

func _by_plays(a,b):
	if a.plays != b.plays: return a.plays > b.plays
	return a.id < b.id

func _most_played(data:Dictionary):
	var box = _card(scores_box)
	_big(_label(box,"Most played maps"),22)
	var ranked = _play_counts(data)
	if ranked.empty(): _label(box,"No plays yet.",GREY)
	_paged(box,ranked,"_map_row")

func _map_row(box:Node,entry:Dictionary,i:int):
	var song = Rhythia.registry_song.get_item(entry.id)
	var row = _button(box,"","_open_map",[entry.id])
	row.rect_min_size.y = 36
	row.disabled = song == null
	var line = HBoxContainer.new()
	line.mouse_filter = MOUSE_FILTER_IGNORE
	line.add_constant_override("separation",16)
	row.add_child(line)
	line.set_anchors_and_margins_preset(Control.PRESET_WIDE,Control.PRESET_MODE_MINSIZE,8)
	_label(line,"#%d" % (i + 1),GREY).rect_min_size.x = 40
	_label(line,song.name if song else "%s (not installed)" % entry.id,Color.white,true)
	_label(line,"%d %s" % [entry.plays,"play" if entry.plays == 1 else "plays"],BLUE)

# Shows PAGE entries, then a button that appends the next ones in place,
# so the page doesn't jump back to the top
func _paged(box:Node,entries:Array,row_method:String):
	var rows = VBoxContainer.new()
	rows.add_constant_override("separation",6)
	box.add_child(rows)
	var more = Button.new()
	more.text = "Load more"
	more.mouse_filter = MOUSE_FILTER_PASS
	more.size_flags_horizontal = SIZE_SHRINK_CENTER
	box.add_child(more)
	more.connect("pressed",self,"_next_page",[rows,more,entries,row_method])
	_next_page(rows,more,entries,row_method)

func _next_page(rows:Node,more:Button,entries:Array,row_method:String):
	var from = rows.get_child_count()
	for i in range(from,int(min(from + PAGE,entries.size()))):
		call(row_method,rows,entries[i],i)
	more.visible = rows.get_child_count() < entries.size()

func _open_map(id:String):
	get_viewport().get_node("Menu/Sidebar").press(0,false)
	get_tree().call_group("map_list","open_song",id)

func _set_kind(value:String):
	kind = value
	show_me()

func _of_kind(data:Dictionary,runs:Array) -> Array:
	var out:Array = []
	for run in runs:
		if kind == "unranked": out.append(run)
		elif run.has("id") and run.get("legal",true) and LocalRatings.is_kind(data,run.id,kind): out.append(run)
	return out

func _by_rp(a,b): return a.rp > b.rp

func _local_list(title:String,runs:Array,weighted:bool):
	var box = _card(scores_box)
	_big(_label(box,title),22)
	if runs.empty(): _label(box,"No scores yet.",GREY)
	_paged(box,runs,"_weighted_row" if weighted else "_score_row")

func _weighted_row(box:Node,run:Dictionary,i:int):
	_score_row(box,run,i,pow(0.97,i))

func _score_row(box:Node,run:Dictionary,_i:int,weight:float=0):
	var line = HBoxContainer.new()
	line.add_constant_override("separation",16)
	box.add_child(line)
	var accuracy = float(run.get("accuracy",-1))
	var passed = run.get("passed",true)
	_label(line,_grade(accuracy) if passed else "F",BLUE).rect_min_size.x = 28
	_label(line,"%.2f%%" % (accuracy * 100) if accuracy >= 0 else "--",GREY).rect_min_size.x = 64
	_label(line,str(run.title),Color.white,true)
	if run.has("date"):
		var date = OS.get_datetime_from_unix_time(int(run.date))
		_label(line,"%04d-%02d-%02d" % [date.year,date.month,date.day],GREY)
	if run.has("misses"): _label(line,"%d misses" % int(run.misses),GREY)
	var text = "%d RP" % int(run.rp)
	if weight > 0: text = "%d RP (%d)" % [round(run.rp * weight),int(run.rp)]
	_label(line,text,BLUE).rect_min_size.x = 120

# The server can't look up a rank by RP, so binary search the leaderboard pages
func _find_rank(rp:float):
	rank_api.cancel_request()
	searched_rp = rp
	my_rank = 0
	if rp <= 0:
		my_rank_label.text = "Global  unranked"
		return
	low_page = 1
	high_page = 0 # unknown until the first response
	search_page = 1
	_post(rank_api,"getLeaderboard",{page = 1,spin = false})

func _on_rank(result:int,code:int,_headers:PoolStringArray,body:PoolByteArray):
	var data = _response(result,code,body)
	if data == null:
		_set_rank_text("Global  #? (couldn't reach the leaderboard)")
		return
	var players = data.get("leaderboard",[])
	var per_page = int(data.get("viewPerPage",50))
	if high_page == 0:
		high_page = int(max(1,ceil(_num(data,"total") / per_page)))
	if players.empty() or searched_rp >= _num(players.back(),"skill_points"):
		high_page = search_page
	else:
		low_page = search_page + 1
	if low_page < high_page:
		search_page = (low_page + high_page) / 2
		_post(rank_api,"getLeaderboard",{page = search_page,spin = false})
		return
	if search_page != high_page:
		search_page = high_page
		_post(rank_api,"getLeaderboard",{page = search_page,spin = false})
		return
	var above = 0
	for player in players:
		if _num(player,"skill_points") > searched_rp: above += 1
	my_rank = (search_page - 1) * per_page + above + 1
	_set_rank_text("Global  #%s" % _comma(my_rank))

func _set_rank_text(text:String):
	if profile_id == -2 and is_instance_valid(my_rank_label):
		my_rank_label.text = text

# ---- other players ----

func show_profile(id:int):
	profile_id = id
	_clear()
	_button(content,"< Back to leaderboard","show_board").size_flags_horizontal = 0
	_label(content,"Loading...",GREY)
	_post(api,"getProfile",{id = id})

func _on_data(result:int,code:int,_headers:PoolStringArray,body:PoolByteArray):
	var data = _response(result,code,body)
	if data == null:
		_label(content,"Couldn't load this (HTTP %s). Reopen the tab to retry." % code,GREY)
		loaded = false
	elif profile_id < 0:
		_build_board(data)
	elif data.get("user") is Dictionary:
		_build_profile(data.user)

func _stat(parent:Node,title:String,value:String) -> Label:
	var tile = _card(parent)
	_label(tile,title,GREY)
	var label = _label(tile,value)
	_big(label,28)
	return label

func _stat_row() -> HBoxContainer:
	var row = HBoxContainer.new()
	row.add_constant_override("separation",10)
	content.add_child(row)
	return row

func _build_profile(user:Dictionary):
	content.get_child(content.get_child_count() - 1).queue_free()
	var head = HBoxContainer.new()
	head.add_constant_override("separation",16)
	_card(content).add_child(head)
	avatar = TextureRect.new()
	avatar.expand = true
	avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	avatar.rect_min_size = Vector2(96,96)
	head.add_child(avatar)
	var names = VBoxContainer.new()
	names.size_flags_horizontal = SIZE_EXPAND_FILL
	head.add_child(names)
	_big(_label(names,_text(user,"username","Unknown")),34)
	_label(names,_text(user,"flag"),GREY)
	_label(names,"Global  #%s" % _comma(_num(user,"position")),BLUE)
	_label(names,"Rhythm Points  %s" % _comma(_num(user,"skill_points")),BLUE)
	var url = _text(user,"avatar_url",_text(user,"profile_image"))
	if url.begins_with("http"): avatar_api.request(url.replace(" ","%20"))

	var stats = _stat_row()
	_stat(stats,"Play Count",_comma(_num(user,"play_count")))
	_stat(stats,"Squares Hit",_comma(_num(user,"squares_hit")))
	var joined = _num(user,"created_at")
	if joined > 0:
		var date = OS.get_datetime_from_unix_time(int(joined / 1000))
		_stat(stats,"Here since","%04d-%02d" % [date.year,date.month])
	avg_labels = [_stat(stats,"Avg. Accuracy","..."),_stat(stats,"Avg. RP","...")]

	var about = _card(content)
	_label(about,"About me")
	var bio = _label(about,_text(user,"about_me","No about me information"),GREY)
	bio.autowrap = true
	bio.max_lines_visible = 8

	scores_box = VBoxContainer.new()
	content.add_child(scores_box)
	_label(scores_box,"Loading scores...",GREY)
	_post(scores_api,"getUserScores",{id = profile_id,limit = 10})

func _accuracy(score:Dictionary) -> float:
	var notes = _num(score,"beatmapNotes")
	return -1.0 if notes <= 0 else clamp((notes - _num(score,"misses")) / notes,0,1)

func _grade(accuracy:float) -> String:
	if accuracy < 0: return "-"
	for step in [[1.0,"SS"],[0.98,"S"],[0.95,"A"],[0.90,"B"],[0.85,"C"],[0.80,"D"]]:
		if accuracy >= step[0]: return step[1]
	return "F"

func _score_list(title:String,scores:Array,weighted:bool):
	var box = _card(scores_box)
	_big(_label(box,title),22)
	if scores.empty(): _label(box,"No scores",GREY)
	var weight = 1.0
	for score in scores:
		var line = HBoxContainer.new()
		line.add_constant_override("separation",16)
		box.add_child(line)
		var accuracy = _accuracy(score)
		_label(line,_grade(accuracy),BLUE).rect_min_size.x = 28
		_label(line,"%.2f%%" % (accuracy * 100) if accuracy >= 0 else "--",GREY).rect_min_size.x = 64
		_label(line,_text(score,"beatmapTitle","Unknown map"),Color.white,true)
		_label(line,_text(score,"created_at").left(10),GREY)
		_label(line,"%d misses" % int(_num(score,"misses")),GREY)
		var rp = _num(score,"awarded_sp")
		var text = "%d RP" % round(rp)
		if weighted:
			text = "%d RP (%d)" % [round(rp * weight),round(rp)]
			weight *= 0.97
		_label(line,text,BLUE).rect_min_size.x = 120
		var url = _text(score,"replay_url")
		var watch = _button(line,"Watch","_watch",[int(_num(score,"id")),url])
		watch.disabled = !url.begins_with("https://")
		watch.hint_tooltip = "No replay was uploaded for this score" if watch.disabled else "Watch this replay"

func _fail(message:String):
	watching = false
	Globals.notify(Globals.NOTIFY_ERROR,message,"Watch Replay")

# Waits for one request on watch_api; returns the body, or null
func _fetched(result:Array):
	if result[0] != HTTPRequest.RESULT_SUCCESS or result[1] != 200: return null
	return result[3]

func _watch(score_id:int,url:String):
	if watching: return
	watching = true
	Globals.notify(Globals.NOTIFY_INFO,"Downloading replay...","Watch Replay")
	var dir = Directory.new()
	var folder = Globals.p("user://replays/online")
	if !dir.dir_exists(folder): dir.make_dir_recursive(folder)
	var path = folder.plus_file("%d.rhr" % score_id)
	if !dir.file_exists(path):
		if watch_api.request(url) != OK: return _fail("Couldn't start the download")
		var body = _fetched(yield(watch_api,"request_completed"))
		if body == null: return _fail("Couldn't download the replay")
		var file = File.new()
		if file.open(path,File.WRITE) != OK: return _fail("Couldn't save the replay")
		file.store_buffer(body)
		file.close()
	var replay = Formats.parse_replay(path)
	if replay.empty():
		dir.remove(path)
		return _fail("This replay is in a format the game can't read")

	var song:Song = null
	var known = str(LocalRatings.load_data().get("online",{}).get(str(replay.map_id),""))
	for id in [known,replay.legacy_id]:
		if id != "" and Rhythia.registry_song.idx_id.has(id):
			song = Rhythia.registry_song.get_item(id)
			break
	if song == null:
		Globals.notify(Globals.NOTIFY_INFO,"Downloading the map...","Watch Replay")
		var body = to_json({session = "", id = replay.map_id})
		if watch_api.request(API + "getBeatmapPage",["Content-Type: application/json"],true,HTTPClient.METHOD_POST,body) != OK:
			return _fail("Couldn't look up the map")
		var page_body = _fetched(yield(watch_api,"request_completed"))
		var data = null if page_body == null else _response(HTTPRequest.RESULT_SUCCESS,200,page_body)
		if data == null or !(data.get("beatmap") is Dictionary): return _fail("Couldn't find the map online")
		var map_url = _text(data.beatmap,"beatmapFile")
		if !map_url.begins_with("https://"): return _fail("The map has no download")
		if watch_api.request(map_url.replace(" ","%20")) != OK: return _fail("Couldn't download the map")
		var bytes = _fetched(yield(watch_api,"request_completed"))
		if bytes == null or bytes.size() < 4: return _fail("Couldn't download the map")
		var is_sspm = bytes.subarray(0,3).get_string_from_ascii() == "SS+m"
		var target = Rhythia.user_map_dir.plus_file("rhythia_%d.%s" % [replay.map_id,"sspm" if is_sspm else "rhm"])
		if !dir.dir_exists(Rhythia.user_map_dir): dir.make_dir_recursive(Rhythia.user_map_dir)
		var file = File.new()
		if file.open(target,File.WRITE) != OK: return _fail("Couldn't save the map")
		file.store_buffer(bytes)
		file.close()
		if is_sspm:
			song = Song.new()
			if song.load_from_sspm(target) is String: return _fail("Couldn't load the map")
			if Rhythia.registry_song.idx_id.has(song.id):
				song = Rhythia.registry_song.get_item(song.id)
				dir.remove(target)
			else:
				Rhythia.registry_song.add_item(song)
		else:
			var imported = Formats.import_map(target) # .rhm or .phxm, told apart by content
			dir.remove(target)
			if imported is String: return _fail(imported)
			song = imported
		var saved = LocalRatings.load_data()
		var online = saved.get("online",{})
		online[str(replay.map_id)] = song.id
		saved.online = online
		LocalRatings.save_data(saved)
		get_tree().call_group("map_list","refresh_songs")

	watching = false
	Rhythia.replay = Replay.new()
	Rhythia.replay.external_song = song
	Rhythia.replaying = true
	Rhythia.replay_path = path
	get_tree().root.get_node("Menu").black_fade_target = true
	yield(get_tree().create_timer(0.35),"timeout")
	get_tree().change_scene("res://scenes/loaders/songload.tscn")

func _on_scores(result:int,code:int,_headers:PoolStringArray,body:PoolByteArray):
	if scores_box == null or !is_instance_valid(scores_box): return
	var data = _response(result,code,body)
	scores_box.get_child(0).queue_free()
	if data == null:
		_label(scores_box,"Couldn't load scores",GREY)
		return
	var top = data.get("top") if data.get("top") is Array else []
	var recent = data.get("lastDay") if data.get("lastDay") is Array else []
	var accuracy = 0.0
	var counted = 0
	var rp = 0.0
	for score in top:
		rp += _num(score,"awarded_sp")
		if _accuracy(score) >= 0:
			accuracy += _accuracy(score)
			counted += 1
	avg_labels[0].text = "%.2f%%" % (accuracy / counted * 100) if counted > 0 else "--"
	avg_labels[1].text = str(int(round(rp / top.size()))) if !top.empty() else "--"
	_score_list("Top scores",top,true)
	_score_list("Recent scores",recent,false)

func _on_avatar(result:int,code:int,_headers:PoolStringArray,body:PoolByteArray):
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or body.size() < 12: return
	if avatar == null or !is_instance_valid(avatar): return
	var image = Image.new()
	var err = ERR_FILE_UNRECOGNIZED
	if body[0] == 0x89 and body[1] == 0x50: err = image.load_png_from_buffer(body)
	elif body[0] == 0xFF and body[1] == 0xD8: err = image.load_jpg_from_buffer(body)
	elif body[0] == 0x52 and body[8] == 0x57: err = image.load_webp_from_buffer(body)
	if err == OK:
		var texture = ImageTexture.new()
		texture.create_from_image(image)
		avatar.texture = texture
