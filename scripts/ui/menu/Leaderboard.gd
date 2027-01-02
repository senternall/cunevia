extends Panel

const Formats = preload("res://scripts/content/Formats.gd")
const UIStyle = preload("res://scripts/ui/menu/UIStyle.gd")
const ScoreRow = preload("res://scripts/ui/menu/ScoreRow.gd")
const MapDataCache = preload("res://scripts/content/MapDataCache.gd")
var cover_queue:Array = []
var covers_loading:bool = false
var pinned_box:VBoxContainer
var score_menu:PopupMenu
var menu_actions:Array = []
var page_margin:MarginContainer

const LocalRatings = preload("res://scripts/LocalRatings.gd")
var rank_api:HTTPRequest
var my_rank:int = 0 # ranked position, shown on the leaderboard
var rank_kind:String = "ranked"
var my_rank_label:Label
var low_page:int = 1
var high_page:int = 1
var search_page:int = 1
var hint_step:int = 0 # how far to jump from the last known page, doubling
const RANK_FRESH = 600 # seconds a looked up rank is trusted
var searched_rp:float = -1
var kind:String = "ranked"
const KINDS = {"ranked":"Ranked","unranked":"Unranked"}
var importer:Node
var board_only:bool = false # true on the Leaderboard page, false on My Profile
var playtime:Node
var playtime_label:Label
var stat_labels:Dictionary = {}
var diff_bar:Control
var you_label:Label
const ImageLoader = preload("res://scripts/ui/menu/ImageLoader.gd")
const MODES = {"lock":"Lock","spin":"Spin","vr":"VR"}
const DEFAULTS = {name="You",country="",about="",avatar=false,banner=false,kind="ranked"}
const AVATAR_PATH = "user://profile_avatar.png"
const BANNER_PATH = "user://profile_banner.png"
var images:Node
var mode:String = "lock"
var country:String = ""
var inactive:bool = false
var rows_box:VBoxContainer
var search_api:HTTPRequest
var search_timer:Timer
var search_text:String = ""
var editor:Control
var fields:Dictionary = {}
var file_dialog:FileDialog
var picking:String = ""

# Player leaderboard and profiles from rhythia.com
const API = "https://production.rhythia.com/api/"
const Playtime = preload("res://scripts/ui/menu/Playtime.gd")
const BLUE = Color("#60a5fa")
const GREY = Color("#a1a1aa")

var scroll:ScrollContainer
var content:VBoxContainer
var api:HTTPRequest
var scores_api:HTTPRequest
var watch_api:HTTPRequest
var watching:bool = false
var scores_box:VBoxContainer
const PAGE = 10
var avg_labels:Array = []
var page:int = 1
var profile_id:int = -1 # -1 board, -2 your own profile
var loaded:bool = false
var build:int = 0 # goes up when the page is cleared, which stops a half-built profile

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
	search_api = _http("_on_search")
	images = ImageLoader.new()
	add_child(images)
	search_timer = Timer.new()
	search_timer.one_shot = true
	search_timer.wait_time = 0.35
	search_timer.connect("timeout",self,"_run_search")
	add_child(search_timer)
	file_dialog = FileDialog.new()
	file_dialog.mode = FileDialog.MODE_OPEN_FILE
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.filters = PoolStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Images"])
	file_dialog.connect("file_selected",self,"_picked")
	add_child(file_dialog)
	kind = _prefs().kind
	rank_api = _http("_on_rank")
	watch_api = HTTPRequest.new()
	add_child(watch_api)
	watch_api.use_threads = true
	watch_api.timeout = 120
	connect("visibility_changed",self,"_on_shown")

func _center():
	UIStyle.center(page_margin)

func _on_shown():
	if !is_visible_in_tree(): return
	if board_only:
		if !loaded: show_board()
		_refresh_rank()
	# your profile is rebuilt each time so new scores show up
	elif !loaded or profile_id == -2: show_me()

# The board needs your ranked position for the "You" card and row
func _refresh_rank():
	var rp = LocalRatings.total_rp("ranked")
	if rp == searched_rp and my_rank > 0: return
	kind = "ranked"
	_find_rank(rp)

func _you_text() -> String:
	return "You are #%s globally." % _comma(my_rank) if my_rank > 0 else "You are not ranked here."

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
	build += 1
	watch_api.cancel_request()
	if watching: watch_api.emit_signal("request_completed",HTTPRequest.RESULT_REQUEST_FAILED,0,PoolStringArray(),PoolByteArray())
	scores_api.cancel_request()
	search_api.cancel_request()
	search_timer.stop()
	images.clear()
	rows_box = null
	editor = null
	fields = {}
	scores_box = null
	scroll.scroll_vertical = 0
	for child in content.get_children():
		content.remove_child(child)
		child.queue_free()

# ---- leaderboard ----

func show_board():
	profile_id = -1
	_clear()
	var head = HBoxContainer.new()
	UIStyle.card(content,24).add_child(head)
	var titles = VBoxContainer.new()
	titles.size_flags_horizontal = SIZE_EXPAND_FILL
	head.add_child(titles)
	UIStyle.text(titles,"Leaderboards",UIStyle.BLUE,17,true)
	UIStyle.text(titles,"Compete and track your performance",Color.white,26,true)
	UIStyle.text(titles,"Compare scores, track your progress, and see where you rank.",UIStyle.GREY,15)
	var you = UIStyle.card(head,14,UIStyle.RAISED)
	you.get_parent().size_flags_horizontal = 0
	you_label = UIStyle.text(you,_you_text(),Color.white,15,true)
	UIStyle.text(you,"%s RP on this computer" % _comma(LocalRatings.total_rp("ranked")),UIStyle.GREY,14)

	var controls = UIStyle.card(content,14)
	var bar = HBoxContainer.new()
	controls.add_child(bar)
	for key in MODES:
		var tab = _button(bar,MODES[key],"_set_mode",[key])
		tab.toggle_mode = true
		tab.pressed = key == mode
	var region = LineEdit.new()
	region.placeholder_text = "Global"
	region.hint_tooltip = "Two-letter country code, then Enter. Empty shows everyone."
	region.max_length = 2
	region.text = country
	region.rect_min_size.x = 100
	region.connect("text_entered",self,"_set_country")
	bar.add_child(region)
	var gap = Control.new()
	gap.size_flags_horizontal = SIZE_EXPAND_FILL
	bar.add_child(gap)
	var toggle = CheckButton.new()
	toggle.text = "Include inactive"
	toggle.pressed = inactive
	toggle.connect("toggled",self,"_set_inactive")
	bar.add_child(toggle)
	var search = LineEdit.new()
	search.placeholder_text = "Search players by name..."
	search.clear_button_enabled = true
	search.connect("text_changed",self,"_on_search_typed")
	controls.add_child(search)

	rows_box = UIStyle.card(content,10)
	rows_box.add_constant_override("separation",6)
	_load_board()

func _load_board():
	_empty_rows()
	_label(rows_box,"Loading...",GREY)
	var body = {page = page,spin = mode == "spin",vr = mode == "vr",include_inactive = inactive}
	if country != "": body.flag = country
	_post(api,"getLeaderboard",body)

func _empty_rows():
	images.clear()
	for child in rows_box.get_children():
		rows_box.remove_child(child)
		child.queue_free()

func _set_mode(value:String):
	mode = value
	page = 1
	show_board()

func _set_country(value:String):
	country = value.strip_edges().to_upper()
	page = 1
	show_board()

func _set_inactive(value:bool):
	inactive = value
	page = 1
	show_board()

func _turn(step:int):
	page += step
	_load_board()

func _on_search_typed(value:String):
	search_text = value.strip_edges()
	search_api.cancel_request()
	api.cancel_request()
	if search_text == "":
		search_timer.stop()
		_load_board()
	else:
		search_timer.start()

func _run_search():
	_empty_rows()
	_label(rows_box,"Searching...",GREY)
	_post(search_api,"searchUsers",{text = search_text})

func _on_search(result:int,code:int,_headers:PoolStringArray,body:PoolByteArray):
	if rows_box == null or search_text == "": return
	_empty_rows()
	var data = _response(result,code,body)
	if data == null or !(data.get("results") is Array):
		_label(rows_box,"Couldn't search players (HTTP %s). Try again." % code,GREY)
		return
	if data.results.empty():
		_label(rows_box,"No players match \"%s\"." % search_text,GREY)
	for player in data.results:
		var line = _row(rows_box,"show_profile",[int(player.id)])
		_label(line,_text(player,"username","Player #%d" % int(player.id)),Color.white,true)
		_label(line,"View profile",BLUE)

# A full-width clickable row; returns the line to fill
func _row(parent:Node,method:String,binds:Array) -> HBoxContainer:
	var row = _button(parent,"",method,binds)
	row.rect_min_size.y = 46
	var line = HBoxContainer.new()
	line.mouse_filter = MOUSE_FILTER_IGNORE
	line.add_constant_override("separation",14)
	row.add_child(line)
	line.set_anchors_and_margins_preset(Control.PRESET_WIDE,Control.PRESET_MODE_MINSIZE,8)
	return line

func _image(parent:Node,size:Vector2,url:String) -> TextureRect:
	var rect = TextureRect.new()
	rect.expand = true
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	rect.rect_clip_content = true
	rect.rect_min_size = size
	rect.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(rect)
	var blank = Image.new()
	blank.create(4,4,false,Image.FORMAT_RGBA8)
	blank.fill(UIStyle.LINE)
	var texture = ImageTexture.new()
	texture.create_from_image(blank)
	rect.texture = texture
	images.load_into(rect,url)
	return rect

func _column(line:Node,text:String,color:Color,width:int,align:int=Label.ALIGN_LEFT):
	var label = _label(line,text,color)
	label.rect_min_size.x = width
	label.align = align
	label.valign = Label.VALIGN_CENTER
	label.size_flags_vertical = SIZE_FILL

func _points(value:float) -> String:
	var whole = floor(value)
	var cents = int(round((value - whole) * 100))
	if cents == 100:
		whole += 1
		cents = 0
	return "%s.%02d" % [_comma(whole),cents]

func _build_board(data:Dictionary):
	loaded = true
	if rows_box == null or search_text != "": return
	_empty_rows()
	var header = HBoxContainer.new()
	header.add_constant_override("separation",14)
	rows_box.add_child(header)
	_column(header,"Position",GREY,72)
	_column(header,"",GREY,32)
	_column(header,"",GREY,48)
	_label(header,"Player",GREY,true)
	_column(header,"Rhythm points",GREY,140,Label.ALIGN_RIGHT)
	_column(header,"Play count",GREY,110,Label.ALIGN_RIGHT)

	var per_page = int(data.get("viewPerPage",50))
	var rank = (page - 1) * per_page
	var players = data.get("leaderboard",[])
	var show_me_row = mode == "lock" and country == "" and !inactive and my_rank > 0
	var mine_row = my_rank - 1 - (page - 1) * per_page
	var added = 0
	for player in players:
		if show_me_row and added == mine_row:
			rank += 1
			_my_row(rank)
		added += 1
		rank += 1
		var name = _text(player,"username","Unknown")
		if player.get("clans") is Dictionary: name = "[%s] %s" % [player.clans.acronym,name]
		var line = _row(rows_box,"show_profile",[int(player.id)])
		var medals = [Color("#facc15"),Color("#93c5fd"),Color("#fb923c")]
		_column(line,"#%d" % rank,medals[rank - 1] if rank <= 3 else GREY,64)
		_column(line,_text(player,"flag"),GREY,32)
		_image(line,Vector2(48,28),_text(player,"avatar_url"))
		_label(line,name,Color.white,true)
		var key = {"lock":"skill_points","spin":"spin_skill_points","vr":"vr_skill_points"}[mode]
		_column(line,_points(_num(player,key)),Color.white,140,Label.ALIGN_RIGHT)
		_column(line,_comma(_num(player,"play_count")),GREY,110,Label.ALIGN_RIGHT)
	if show_me_row and mine_row == players.size() and players.size() < per_page:
		_my_row(rank + 1)
	if players.empty(): _label(rows_box,"No players here yet.",GREY)
	var foot = HBoxContainer.new()
	rows_box.add_child(foot)
	_button(foot,"< Prev","_turn",[-1]).disabled = page <= 1
	_button(foot,"Next >","_turn",[1]).disabled = players.size() < per_page
	_label(foot,"Page %d" % page,GREY)

func _my_row(rank:int):
	var line = _row(rows_box,"_open_profile",[])
	line.get_parent().add_stylebox_override("normal",_box(Color("#172554")))
	_column(line,"#%d" % rank,BLUE,64)
	_label(line,_prefs().name,Color.white,true)
	_column(line,_points(LocalRatings.total_rp("ranked")),Color.white,140,Label.ALIGN_RIGHT)
	_column(line,_comma(_num(LocalRatings.load_data(),"play_count")),GREY,110,Label.ALIGN_RIGHT)

func _open_profile():
	var sidebar = get_viewport().get_node("Menu/Sidebar")
	sidebar.press(sidebar.pages.find(get_viewport().get_node("Menu/Main/Profile")),false)

# ---- profile header and settings ----

func _prefs() -> Dictionary:
	var prefs = DEFAULTS.duplicate()
	var saved = LocalRatings.get_setting("profile",{})
	for key in saved: prefs[key] = saved[key]
	return prefs

func _local_image(target:TextureRect,path:String):
	var image = Image.new()
	if File.new().file_exists(path) and image.load(path) == OK:
		var texture = ImageTexture.new()
		texture.create_from_image(image)
		target.texture = texture

# The banner stays 16:9 at whatever width the page gives it
func _fit_banner(back:Control):
	back.rect_min_size.y = round(back.rect_size.x * 9 / 16)

# Banner, avatar, name and the stat boxes. Returns the boxes' value labels.
func _header(name:String,flag:String,boxes:Array,avatar_url:String,banner_url:String,footer:String) -> Dictionary:
	var box = UIStyle.card(content,14)
	var back = ColorRect.new()
	back.color = Color.black
	back.mouse_filter = MOUSE_FILTER_IGNORE
	back.connect("resized",self,"_fit_banner",[back])
	box.add_child(back)
	var banner = _image(back,Vector2.ZERO,banner_url)
	banner.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	var line = HBoxContainer.new()
	line.add_constant_override("separation",16)
	box.add_child(line)
	var avatar = _image(line,Vector2(112,112),avatar_url)
	var names = VBoxContainer.new()
	names.size_flags_horizontal = SIZE_EXPAND_FILL
	line.add_child(names)
	UIStyle.text(names,name,Color.white,32,true).clip_text = true
	UIStyle.text(names,flag,GREY,17)
	var out = {banner = banner,avatar = avatar}
	for entry in boxes:
		var tile = UIStyle.card(line,14,UIStyle.RAISED)
		tile.get_parent().size_flags_horizontal = 0
		tile.get_parent().size_flags_vertical = SIZE_SHRINK_CENTER
		UIStyle.text(tile,entry[0],GREY,13,true).align = Label.ALIGN_CENTER
		out[entry[0]] = UIStyle.text(tile,entry[1],Color("#facc15") if entry[1] == "#1" else Color.white,24,true)
		out[entry[0]].align = Label.ALIGN_CENTER
	if footer != "": _label(box,footer,GREY)
	return out

func _statistics(stats:Array) -> Array:
	var box = UIStyle.card(content)
	UIStyle.text(box,"Statistics",Color.white,20,true)
	var line = GridContainer.new()
	line.columns = 5
	line.add_constant_override("hseparation",40)
	line.add_constant_override("vseparation",10)
	box.add_child(line)
	var values = []
	for entry in stats:
		var column = VBoxContainer.new()
		line.add_child(column)
		UIStyle.text(column,entry[0],GREY,13,true)
		values.append(UIStyle.text(column,entry[1],Color.white,22,true))
	return values

func _about(text:String):
	var about = UIStyle.card(content)
	UIStyle.text(about,"About me",Color.white,20,true)
	var bio = _label(about,text if text != "" else "No about me information",GREY)
	bio.autowrap = true
	bio.max_lines_visible = 8

func _build_editor():
	var prefs = _prefs()
	editor = UIStyle.card(content)
	UIStyle.text(editor,"Profile settings",Color.white,20,true)
	for entry in [["name","Display name",24],["country","Country code (two letters)",2]]:
		_label(editor,entry[1],GREY)
		var line = LineEdit.new()
		line.max_length = entry[2]
		line.text = prefs[entry[0]]
		editor.add_child(line)
		fields[entry[0]] = line
	_label(editor,"About me",GREY)
	var about = TextEdit.new()
	about.rect_min_size.y = 90
	about.wrap_enabled = true
	about.text = prefs.about
	editor.add_child(about)
	fields.about = about
	_label(editor,"Open on",GREY)
	var tab = OptionButton.new()
	for key in KINDS: tab.add_item(KINDS[key])
	tab.select(KINDS.keys().find(prefs.kind))
	editor.add_child(tab)
	fields.kind = tab
	var pictures = HBoxContainer.new()
	editor.add_child(pictures)
	for entry in [["avatar","avatar"],["banner","banner"]]:
		_button(pictures,"Choose %s" % entry[1],"_pick",[entry[0]])
		_button(pictures,"Remove %s" % entry[1],"_remove_picture",[entry[0]])
	var save = _button(editor,"Save changes","_save_profile")
	save.size_flags_horizontal = 0
	editor.get_parent().visible = false

func _toggle_editor():
	editor.get_parent().visible = !editor.get_parent().visible

func _pick(what:String):
	picking = what
	file_dialog.popup_centered(Vector2(720,480))

# Pictures apply at once; a copy is kept so moving the original doesn't break it
func _picked(path:String):
	var image = Image.new()
	if image.load(path) != OK:
		Globals.notify(Globals.NOTIFY_ERROR,"Couldn't read that image","Profile")
		return
	var limit = 256 if picking == "avatar" else 1280
	var longest = max(image.get_width(),image.get_height())
	if longest > limit:
		image.resize(int(max(1,image.get_width() * limit / longest)),int(max(1,image.get_height() * limit / longest)))
	var target = AVATAR_PATH if picking == "avatar" else BANNER_PATH
	if image.save_png(target) != OK:
		Globals.notify(Globals.NOTIFY_ERROR,"Couldn't save that image","Profile")
		return
	_save_profile()

func _remove_picture(what:String):
	Directory.new().remove(AVATAR_PATH if what == "avatar" else BANNER_PATH)
	_save_profile()

func _save_profile():
	var name = fields.name.text.strip_edges()
	kind = KINDS.keys()[fields.kind.selected]
	LocalRatings.set_setting("profile",{
		name = name if name != "" else DEFAULTS.name,
		country = fields.country.text.strip_edges().to_upper(),
		about = fields.about.text.strip_edges(),
		kind = kind
	})
	show_me()

# ---- your own profile, from scores saved on this computer ----

func _on_imported(changed:bool):
	if changed and profile_id == -2: show_me()

func show_me():
	var started = OS.get_ticks_msec()
	profile_id = -2
	loaded = true
	_clear()
	api.cancel_request()
	rank_api.cancel_request()
	var mine = build
	# the page opens straight away, then fills in from the top a part at a time
	var waiting = _label(content,"Loading...",GREY)
	if !(yield(_next_frame(mine),"completed")): return
	var t = OS.get_ticks_msec()
	if importer == null:
		importer = preload("res://scripts/ui/menu/ReplayImport.gd").new()
		importer.connect("finished",self,"_on_imported")
		add_child(importer)
	importer.scan()
	t = _lap("replay import scan",t)
	var data = LocalRatings.load_data()
	var rp = LocalRatings.total_rp(kind)
	var tabs = HBoxContainer.new()
	content.add_child(tabs)
	for key in KINDS:
		_button(tabs,KINDS[key],"_set_kind",[key]).disabled = key == kind

	var details = data.rdetails if kind == "ranked" else data.get("details",{})
	var best = data.rbest if kind == "ranked" else data.best
	var top:Array = []
	for id in best:
		if best[id] <= 0 or !LocalRatings.is_kind(data,id,kind): continue
		var run = details.get(id,{})
		if run.empty(): # saved before run details were recorded
			var song = Rhythia.registry_song.get_item(id)
			run = {title = song.name if song else id, rp = best[id]}
		run = run.duplicate() # a save may still be reading the old one
		run.id = id
		top.append(run)
	top.sort_custom(self,"_by_rp")

	# averages over the 20 most recent passes; paused ones earn no RP, so they're left out
	var sum = 0.0
	var stars = 0.0
	var rated = 0
	var latest = 0
	for run in _of_kind(data,data.get("recent",[])):
		if !run.get("passed",false) or run.get("paused",false): continue
		sum += run.get("rp",0)
		var known = data.maps.get(run.get("id",""))
		if known != null and float(known.stars) > 0:
			stars += float(known.stars) * float(run.get("speed",1.0))
			rated += 1
		latest += 1
		if latest == 20: break
	t = _lap("load scores",t)
	content.remove_child(waiting)
	waiting.queue_free()
	var prefs = _prefs()
	var head = _header(prefs.name,prefs.country,[["Global","#..."],["Rhythm points",_comma(rp)]],"","",
		"Saved on this computer" if kind == "ranked" else "Global is where your unranked RP would place on the leaderboard")
	_local_image(head.avatar,AVATAR_PATH)
	_local_image(head.banner,BANNER_PATH)
	my_rank_label = head["Global"]
	t = _lap("header and pictures",t)
	var edit = _button(content,"Edit profile","_toggle_editor")
	edit.size_flags_horizontal = 0
	_build_editor()
	if !(yield(_next_frame(mine),"completed")): return
	t = OS.get_ticks_msec()
	if playtime == null:
		playtime = Playtime.new()
		playtime.connect("finished",self,"_on_playtime")
		add_child(playtime)
	t = _lap("edit panel",t)
	playtime.scan()
	var sum_up = playtime.summary()
	t = _lap("playtime scan",t)
	var tiles = _statistics([["Hours played",playtime.text()],
		["Songs played",sum_up.songs],["Win rate",sum_up.win_rate],
		["Full combos",sum_up.combos],["Avg. accuracy",sum_up.accuracy],["Avg. pauses",sum_up.pauses],["Avg. stars","%.2f" % (stars / rated) if rated else "--"],
		["Avg. RP",str(int(round(sum / latest))) if latest else "--"],["Squares hit",_comma(_num(data,"squares_hit"))],
		["Total plays",_total_plays(data)]])
	playtime_label = tiles[0]
	stat_labels = {songs = tiles[1],total = tiles[9],win_rate = tiles[2],combos = tiles[3],accuracy = tiles[4],pauses = tiles[5]}
	var box = playtime_label.get_parent().get_parent().get_parent()
	UIStyle.text(box,"Avg. difficulty",GREY,13,true)
	diff_bar = preload("res://scripts/ui/menu/DifficultyBar.gd").new()
	diff_bar.value = sum_up.difficulty
	box.add_child(diff_bar)
	_playtime_tip()
	playtime_label.get_parent().mouse_filter = MOUSE_FILTER_PASS
	_about(prefs.about)
	_progress(top)

	t = _lap("statistics",t)
	if !(yield(_next_frame(mine),"completed")): return
	t = OS.get_ticks_msec()
	scores_box = VBoxContainer.new()
	content.add_child(scores_box)
	pinned_box = VBoxContainer.new()
	scores_box.add_child(pinned_box)
	_build_pinned()
	_local_list("Top scores",top,true)
	_local_list("Recent scores",_of_kind(data,data.get("recent",[])),false)
	t = _lap("score lists",t)
	if !(yield(_next_frame(mine),"completed")): return
	t = OS.get_ticks_msec()
	_most_played(data)
	t = _lap("most played",t)
	_lap("TOTAL",started)
	_find_rank(rp)

# Lets the page be drawn. False if it has been cleared or rebuilt since
func _next_frame(mine:int) -> bool:
	yield(get_tree(),"idle_frame")
	yield(get_tree(),"idle_frame")
	return mine == build

# Total RP built up play by play, ending at the figure in the header
func _progress(best:Array):
	var runs = best.duplicate()
	runs.sort_custom(self,"_by_date")
	var box = UIStyle.card(content)
	UIStyle.text(box,"Total RP",Color.white,20,true)
	if runs.empty():
		_label(box,"Pass a map to start your graph.",GREY)
		return
	var graph = preload("res://scripts/ui/menu/ProgressGraph.gd").new()
	box.add_child(graph)
	graph.set_runs(runs)

func _by_date(a,b):
	return a.get("date",0) < b.get("date",0)

# Prints how long a part of the profile page took
func _lap(name:String,since:int) -> int:
	var now = OS.get_ticks_msec()
	print("profile: %s %d ms" % [name,now - since])
	return now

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
	for id in replays:
		if !id.ends_with("_smm"): out.append({id = id, plays = int(replays[id])})
	out.sort_custom(self,"_by_plays")
	return out

func _by_plays(a,b):
	if a.plays != b.plays: return a.plays > b.plays
	return a.id < b.id

# A bordered card with a heading and a divider under it
func _section(title:String,parent:Node=null) -> VBoxContainer:
	var box = _card(parent if parent else scores_box)
	_big(_label(box,title),18)
	var line = HSeparator.new()
	line.mouse_filter = MOUSE_FILTER_PASS
	box.add_child(line)
	return box

func _most_played(data:Dictionary):
	var box = _section("Most played maps")
	var ranked = _play_counts(data)
	if ranked.empty(): _label(box,"No plays yet.",GREY)
	_paged(box,ranked,"_map_row")

func _map_row(box:Node,entry:Dictionary,i:int):
	var song = Rhythia.registry_song.get_item(entry.id)
	var row = ScoreRow.card(box,"#%d" % (i + 1),GREY,"",song.name if song else entry.id,
		("Mapped by " + song.creator) if song else "Not installed",true)
	# the cover fills the block on the left, with the number on top of it
	var block = row.get_child(0)
	block.rect_min_size = Vector2(110,72)
	block.add_stylebox_override("panel",UIStyle.box(Color("#1c1c1f"),UIStyle.LINE,1,1))
	var number:Label = block.get_child(0).get_child(0)
	number.add_color_override("font_color",Color.white)
	number.add_font_override("font",UIStyle.outlined_font(26))
	if song and song.has_cover and song.filePath != null:
		var cover = TextureRect.new()
		cover.expand = true
		cover.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		cover.rect_clip_content = true
		cover.mouse_filter = MOUSE_FILTER_IGNORE
		block.add_child(cover)
		block.move_child(cover,0) # drawn first, so it stays behind the number
		_queue_cover(cover,song)
	var plays = ScoreRow.chip(row,BLUE,86)
	var count = ScoreRow._text(plays,"%d %s" % [entry.plays,"play" if entry.plays == 1 else "plays"],BLUE,15,true)
	count.clip_text = false
	if song: _add_menu(row,[["Open map","_open_map",[entry.id]]])

func _queue_cover(target:TextureRect,song:Song):
	cover_queue.append([target,song])
	if !covers_loading: _load_covers()

# One cover per frame, so opening the page doesn't stall
func _load_covers():
	covers_loading = true
	while !cover_queue.empty():
		yield(get_tree(),"idle_frame")
		var job = cover_queue.pop_front()
		if !is_instance_valid(job[0]): continue
		var texture = MapDataCache.thumb(job[1])
		if texture == null:
			texture = MapDataCache.make_thumb(job[1],job[1] == Rhythia.selected_song)
			if texture: MapDataCache.remember(job[1],texture)
		job[0].texture = texture
	covers_loading = false

func _add_menu(row:Node,actions:Array):
	var button = ScoreRow.menu_button(row)
	button.connect("pressed",self,"_show_menu",[button,actions])

func _show_menu(button:Button,actions:Array):
	if score_menu == null:
		score_menu = PopupMenu.new()
		add_child(score_menu)
		score_menu.connect("id_pressed",self,"_on_menu")
	menu_actions = actions
	score_menu.clear()
	for i in range(actions.size()):
		score_menu.add_item(actions[i][0],i)
	score_menu.rect_size = Vector2()
	score_menu.popup(Rect2(button.rect_global_position + Vector2(-90,button.rect_size.y),Vector2(130,1)))

func _build_pinned():
	for child in pinned_box.get_children():
		pinned_box.remove_child(child)
		child.queue_free()
	var box = _section("Pinned scores",pinned_box)
	var pins = LocalRatings.load_data().get("pinned",[])
	if pins.empty(): _label(box,"Pin a score from its arrow menu to keep it here.",GREY)
	else: _paged(box,pins,"_score_row")

# A run is told apart by its map and the time it was played
func _pin_index(pins:Array,run:Dictionary) -> int:
	for i in range(pins.size()):
		if str(pins[i].get("id","")) == str(run.get("id","")) and int(pins[i].get("date",0)) == int(run.get("date",0)):
			return i
	return -1

func _toggle_pin(run:Dictionary):
	var data = LocalRatings.load_data()
	var pins = data.get("pinned",[]).duplicate() # a save may still be reading the old one
	var at = _pin_index(pins,run)
	if at < 0: pins.push_front(run.duplicate())
	else: pins.remove(at)
	data.pinned = pins
	LocalRatings.save_data(data)
	_build_pinned()

# Menus are worked out when opened, so listing scores stays cheap
func _show_run_menu(button:Button,run:Dictionary):
	var song = _installed(str(run.get("id","")),str(run.get("title","")))
	var path = _replay_of(str(run.get("id","")),int(run.get("date",0)))
	var actions:Array = []
	if path != "" and song:
		actions.append(["Watch replay","_watch_local",[path,song]])
	actions.append(["Open map","_open_map",[song.id]] if song else ["Find map","_find_map",[str(run.get("title",""))]])
	var pinned = _pin_index(LocalRatings.load_data().get("pinned",[]),run) >= 0
	actions.append(["Unpin score" if pinned else "Pin score","_toggle_pin",[run]])
	_show_menu(button,actions)
	if path == "" or song == null:
		score_menu.add_item("No replay saved" if path == "" else "Map needed for replay",99)
		score_menu.set_item_disabled(score_menu.get_item_count() - 1,true)

func _show_online_menu(button:Button,score:Dictionary):
	var title = _text(score,"beatmapTitle")
	var song = _installed("",title,int(_num(score,"beatmapNotes")))
	var actions:Array = []
	var url = _text(score,"replay_url")
	if url.begins_with("https://"): actions.append(["Watch replay","_watch",[int(_num(score,"id")),url]])
	actions.append(["Open map","_open_map",[song.id]] if song else ["Download map","_find_map",[title]])
	_show_menu(button,actions)

# The library map with this id, or else this title (and note count, if known)
func _installed(id:String,title:String,notes:int=0) -> Song:
	if id != "" and Rhythia.registry_song.idx_id.has(id): return Rhythia.registry_song.get_item(id)
	var wanted = title.strip_edges().to_lower()
	for song in Rhythia.registry_song.get_items():
		if song.name.strip_edges().to_lower() == wanted and (notes <= 0 or song.note_count == notes): return song
	return null

# The replay of a run: the latest one of this map that started before the run ended.
# Replay file names carry the local start time; run.date is UTC.
func _replay_of(id:String,date:int) -> String:
	var folder = Globals.p("user://replays")
	var dir = Directory.new()
	if id == "" or date <= 0 or dir.open(folder) != OK: return ""
	var found = ""
	var latest = date - 3600
	dir.list_dir_begin(true)
	var name = dir.get_next()
	while name != "":
		var base = name.get_basename()
		var parts = base.get_extension().replace("_","-").split("-")
		if name.get_extension() in ["sspr","sspre"] and base.get_basename() == id and parts.size() == 6:
			var start = OS.get_unix_time_from_datetime({year = int(parts[0]), month = int(parts[1]), day = int(parts[2]),
				hour = int(parts[3]), minute = int(parts[4]), second = int(parts[5])}) - OS.get_time_zone_info().bias * 60
			if start >= latest and start <= date + 5:
				latest = start
				found = folder.plus_file(name)
		name = dir.get_next()
	dir.list_dir_end()
	return found

func _watch_local(path:String,song:Song):
	if watching: return
	watching = true
	Rhythia.select_song(song)
	Rhythia.replay = Replay.new()
	Rhythia.replaying = true
	Rhythia.replay_path = path
	get_tree().root.get_node("Menu").black_fade_target = true
	yield(get_tree().create_timer(0.35),"timeout")
	get_tree().change_scene("res://scenes/loaders/songload.tscn")

# Shows the map browser searching for this title, where it can be downloaded
func _find_map(title:String):
	var sidebar = get_viewport().get_node("Menu/Sidebar")
	var browser = get_viewport().get_node("Menu/Main/MapBrowser")
	sidebar.press(sidebar.pages.find(browser),false)
	browser.show_search(title)

func _on_menu(id:int):
	callv(menu_actions[id][1],menu_actions[id][2])

# Shows PAGE entries, then a button that appends the next ones in place,
# so the page doesn't jump back to the top
func _paged(box:Node,entries:Array,row_method:String):
	var rows = VBoxContainer.new()
	rows.add_constant_override("separation",6)
	box.add_child(rows)
	var more = Button.new()
	more.text = "Show more"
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

func _on_playtime():
	if profile_id == -2 and is_instance_valid(playtime_label):
		playtime_label.text = playtime.text()
		_playtime_tip()
		var sum_up = playtime.summary()
		sum_up.total = _total_plays(LocalRatings.load_data())
		for key in stat_labels: stat_labels[key].text = sum_up[key]
		diff_bar.value = sum_up.difficulty
		diff_bar.update()

# Every play, passed or not; the play log and the replays each catch some the other misses
func _total_plays(data:Dictionary) -> String:
	return _comma(int(max(_num(data,"play_count"),playtime.runs.size())))

func _playtime_tip():
	playtime_label.get_parent().hint_tooltip = "Added up from %d saved replays" % playtime.runs.size()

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
	var box = _section(title)
	if runs.empty(): _label(box,"No scores yet.",GREY)
	_paged(box,runs,"_weighted_row" if weighted else "_score_row")

func _weighted_row(box:Node,run:Dictionary,i:int):
	_score_row(box,run,i,pow(0.97,i))

# Runs saved before speed was recorded: it can be told from mult unless other mods changed it
func _speed_of(run:Dictionary) -> float:
	if run.has("speed"): return float(run.speed)
	var mult = float(run.get("mult",1))
	for speed in Globals.speed_multi:
		if abs(mult - speed) < 0.001: return mult
	return 1.0

func _score_row(box:Node,run:Dictionary,_i:int,weight:float=0):
	var accuracy = float(run.get("accuracy",-1))
	var grade = _grade(accuracy) if run.get("passed",true) else "F"
	var row = ScoreRow.card(box,grade,ScoreRow.GRADE_COLORS.get(grade,GREY),
		"%.2f%%" % (accuracy * 100) if accuracy >= 0 else "--",str(run.title),
		ScoreRow.ago(int(run.date)) if run.has("date") else "")
	ScoreRow.mods(row,_speed_of(run),run.get("mods",[]))
	if run.has("misses"): ScoreRow.misses(row,int(run.misses))
	ScoreRow.rp(row,run.rp,run.rp * weight if weight > 0 else -1.0)
	var button = ScoreRow.menu_button(row)
	button.connect("pressed",self,"_show_run_menu",[button,run])

# The server can't look up a rank by RP, so binary search the leaderboard pages
func _find_rank(rp:float):
	rank_api.cancel_request()
	searched_rp = rp
	rank_kind = kind
	if kind == "ranked": my_rank = 0
	hint_step = 0
	if rp <= 0:
		_set_rank_text("--")
		return
	low_page = 1
	high_page = 0 # unknown until the first response
	search_page = 1
	# show the last result at once, then only look again if it may be out of date
	var saved = LocalRatings.get_setting("rank_" + kind,{})
	if !saved.empty():
		_apply_rank(int(saved.rank))
		if is_equal_approx(float(saved.rp),rp) and OS.get_unix_time() - int(saved.time) < RANK_FRESH: return
		search_page = int(saved.page)
		hint_step = 1
	_post(rank_api,"getLeaderboard",{page = search_page,spin = false})

func _on_rank(result:int,code:int,_headers:PoolStringArray,body:PoolByteArray):
	var data = _response(result,code,body)
	if data == null:
		if LocalRatings.get_setting("rank_" + rank_kind,{}).empty(): _set_rank_text("?")
		return
	var players = data.get("leaderboard",[])
	var per_page = int(data.get("viewPerPage",50))
	if high_page == 0:
		high_page = int(max(1,ceil(_num(data,"total") / per_page)))
	if players.empty() or searched_rp >= _num(players.back(),"skill_points"):
		high_page = search_page
	else:
		low_page = search_page + 1
	# players on both sides of your RP means this is the page
	if !players.empty() and _num(players.front(),"skill_points") > searched_rp and searched_rp >= _num(players.back(),"skill_points"):
		low_page = search_page
		high_page = search_page
	if low_page < high_page:
		# ranks move little, so step out from the last page until it is bracketed
		var total_pages = int(max(1,ceil(_num(data,"total") / per_page)))
		if hint_step > 0 and (low_page == 1 or high_page == total_pages):
			search_page = int(max(low_page,high_page - hint_step)) if high_page == search_page else int(min(high_page,low_page + hint_step - 1))
			hint_step *= 2
		else:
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
	var found = (search_page - 1) * per_page + above + 1
	LocalRatings.set_setting("rank_" + rank_kind,{rp = searched_rp,rank = found,page = search_page,time = OS.get_unix_time()})
	_apply_rank(found)

func _apply_rank(found:int):
	var changed = rank_kind == "ranked" and my_rank != found
	if rank_kind == "ranked": my_rank = found
	_set_rank_text("#%s" % _comma(found))
	# add your row to a board that was drawn before the rank arrived
	if changed and board_only and profile_id == -1 and is_instance_valid(you_label):
		you_label.text = _you_text()
		if search_text == "": _load_board()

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

func _build_profile(user:Dictionary):
	content.get_child(content.get_child_count() - 1).queue_free()
	var footer = ""
	var joined = _num(user,"created_at")
	if joined > 0:
		var date = OS.get_datetime_from_unix_time(int(joined / 1000))
		footer = "Here since %s %d" % [["January","February","March","April","May","June","July","August","September","October","November","December"][date.month - 1],date.year]
	if user.get("is_online") == true: footer += "    Currently online"
	var place = _place_text(user,"country_position")
	_header(_text(user,"username","Unknown"),_text(user,"flag"),
		[["Global",_place_text(user,"position")],["Country",place],["Rhythm points",_comma(_num(user,"skill_points"))]],
		_text(user,"avatar_url"),_text(user,"profile_image"),footer)
	avg_labels = _statistics([["Play count",_comma(_num(user,"play_count"))],["Squares hit",_comma(_num(user,"squares_hit"))],
		["Avg. accuracy","..."],["Avg. RP","..."]]).slice(2,3)
	_about(_text(user,"about_me"))

	scores_box = VBoxContainer.new()
	content.add_child(scores_box)
	_label(scores_box,"Loading scores...",GREY)
	_post(scores_api,"getUserScores",{id = profile_id,limit = 10})

func _place_text(user:Dictionary,key:String) -> String:
	return "#%s" % _comma(_num(user,key)) if _num(user,key) > 0 else "--"

func _accuracy(score:Dictionary) -> float:
	var notes = _num(score,"beatmapNotes")
	return -1.0 if notes <= 0 else clamp((notes - _num(score,"misses")) / notes,0,1)

func _grade(accuracy:float) -> String:
	if accuracy < 0: return "-"
	for step in [[1.0,"SS"],[0.98,"S"],[0.95,"A"],[0.90,"B"],[0.85,"C"],[0.80,"D"]]:
		if accuracy >= step[0]: return step[1]
	return "F"

# "2026-12-26T10:00:00..." to "3 days ago"
func _when(stamp:String) -> String:
	if stamp.length() < 19: return stamp.left(10)
	return ScoreRow.ago(OS.get_unix_time_from_datetime({
		year = int(stamp.substr(0,4)), month = int(stamp.substr(5,2)), day = int(stamp.substr(8,2)),
		hour = int(stamp.substr(11,2)), minute = int(stamp.substr(14,2)), second = int(stamp.substr(17,2))}))

func _score_list(title:String,scores:Array,weighted:bool):
	var box = _section(title)
	if scores.empty(): _label(box,"No scores",GREY)
	var weight = 1.0
	for score in scores:
		var accuracy = _accuracy(score)
		var grade = _grade(accuracy)
		var row = ScoreRow.card(box,grade,ScoreRow.GRADE_COLORS.get(grade,GREY),
			"%.2f%%" % (accuracy * 100) if accuracy >= 0 else "--",
			_text(score,"beatmapTitle","Unknown map"),_when(_text(score,"created_at")))
		var mods = score.get("mods")
		ScoreRow.mods(row,_num(score,"speed") if _num(score,"speed") > 0 else 1.0,mods if mods is Array else [])
		ScoreRow.misses(row,int(_num(score,"misses")))
		var rp = _num(score,"awarded_sp")
		ScoreRow.rp(row,rp,rp * weight if weighted else -1.0)
		if weighted: weight *= 0.97
		var button = ScoreRow.menu_button(row)
		button.connect("pressed",self,"_show_online_menu",[button,score])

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
