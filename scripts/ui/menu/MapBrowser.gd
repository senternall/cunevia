extends Panel

const UIStyle = preload("res://scripts/ui/menu/UIStyle.gd")
var page_margin:MarginContainer

const LocalRatings = preload("res://scripts/LocalRatings.gd")
var rp_label:Label

# Online map browser for rhythia.com
const API_URL = "https://production.rhythia.com/api/getBeatmaps"

var page:int = 1
var list:GridContainer
var scroll:ScrollContainer
var advanced:GridContainer
var min_stars:SpinBox
var max_stars:SpinBox
var max_length:SpinBox
var tags:LineEdit
var tiers:Array = []
const TIERS = [["Any",0,20],["Beginner  0-3★",0,3],["Intermediate  3-5★",3,5],["Hard  5-7★",5,7],["Expert  7-20★",7,20]]
const CARD = 216
const BLUE = Color("#3b82f6")
var status_label:Label
var search:LineEdit
var author:LineEdit
var ranked:CheckButton
var prev_button:Button
var next_button:Button
var api:HTTPRequest
const DOWNLOAD_WORKERS = 3
var downloaders:Array = []
var download_queue:Array = [] # jobs waiting for a free worker
var active:Dictionary = {} # worker -> job
var pending:Dictionary = {} # map id -> job, waiting or downloading
var added_songs:bool = false
const COVER_WORKERS = 8
const COVER_SIZE = 320
const CACHE_DIR = "user://cover_cache"
var covers:Array = []
var cards:Array = []
var blank:ImageTexture
var cover_timer:float = 0
var jobs:Dictionary = {}
var textures:Dictionary = {}
var cover_queue:Array = []
var loaded:bool = false

func _ready():
	add_stylebox_override("panel",UIStyle.box(UIStyle.BG))
	theme = UIStyle.make_theme()
	scroll = ScrollContainer.new()
	scroll.scroll_horizontal_enabled = false
	scroll.connect("resized",self,"_fit_columns")
	add_child(scroll)
	scroll.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	page_margin = MarginContainer.new()
	page_margin.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(page_margin)
	var root = VBoxContainer.new()
	root.add_constant_override("separation",14)
	page_margin.add_child(root)

	var head = HBoxContainer.new()
	root.add_child(head)
	var titles = VBoxContainer.new()
	titles.size_flags_horizontal = SIZE_EXPAND_FILL
	head.add_child(titles)
	_label(titles,"Maps",Color.white,34,true)
	_label(titles,"Discover, download, and install community maps.",UIStyle.GREY)
	for child in titles.get_children():
		child.clip_text = false
	rp_label = Label.new()
	rp_label.add_font_override("font",UIStyle.font(22,true))
	rp_label.add_color_override("font_color",UIStyle.BLUE)
	rp_label.valign = Label.VALIGN_CENTER
	head.add_child(rp_label)
	_refresh_rp()

	var tier_bar = HBoxContainer.new()
	tier_bar.add_constant_override("separation",8)
	root.add_child(tier_bar)
	for i in range(TIERS.size()):
		var tier = _button(tier_bar,TIERS[i][0],"_pick_tier",[i])
		tier.toggle_mode = true
		tier.pressed = i == 0
		tier.clip_text = true
		tier.align = Button.ALIGN_CENTER
		tier.size_flags_horizontal = SIZE_EXPAND_FILL
		tiers.append(tier)

	var bar = HBoxContainer.new()
	bar.add_constant_override("separation",8)
	root.add_child(bar)
	search = _line(bar,"Search maps by name...")
	ranked = CheckButton.new()
	ranked.text = "Ranked only"
	ranked.pressed = true
	ranked.connect("pressed",self,"_new_search")
	bar.add_child(ranked)
	_button(bar,"Search","_new_search")
	_button(bar,"Advanced filters","_toggle_advanced")

	advanced = GridContainer.new()
	advanced.columns = 5
	advanced.visible = false
	advanced.add_constant_override("hseparation",8)
	root.add_child(advanced)
	for title in ["Minimum stars","Maximum stars","Max length (sec, 0 = any)","Author","Tag"]:
		var label = Label.new()
		label.text = title
		label.clip_text = true
		label.size_flags_horizontal = SIZE_EXPAND_FILL
		advanced.add_child(label)
	min_stars = _spin(0,20)
	max_stars = _spin(20,20)
	max_length = _spin(0,36000)
	author = _line(advanced,"Specific author")
	tags = _line(advanced,"Specific tags")

	list = GridContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.add_constant_override("hseparation",12)
	list.add_constant_override("vseparation",12)
	root.add_child(list)

	var foot = HBoxContainer.new()
	root.add_child(foot)
	prev_button = _button(foot,"< Prev","_turn",[-1])
	next_button = _button(foot,"Next >","_turn",[1])
	status_label = Label.new()
	foot.add_child(status_label)
	prev_button.disabled = true
	next_button.disabled = true
	_pass_wheel(root)

	api = _http("_on_page")
	for i in range(DOWNLOAD_WORKERS):
		var worker = _http("")
		worker.connect("request_completed",self,"_on_download",[worker])
		downloaders.append(worker)
	for i in range(COVER_WORKERS):
		var worker = _http("")
		worker.connect("request_completed",self,"_on_cover",[worker])
		covers.append(worker)
	Directory.new().make_dir_recursive(CACHE_DIR)
	var image = Image.new()
	image.create(8,8,false,Image.FORMAT_RGBA8)
	image.fill(Color("#27272a"))
	blank = ImageTexture.new()
	blank.create_from_image(image)
	connect("visibility_changed",self,"_on_shown")

func _box(color:Color,border:Color=UIStyle.LINE,width:int=0) -> StyleBoxFlat:
	return UIStyle.box(color,border,width,10)

func _spin(value:int,top:int) -> SpinBox:
	var spin = SpinBox.new()
	spin.max_value = top
	spin.value = value
	advanced.add_child(spin)
	return spin

func _pick_tier(index:int):
	for i in range(tiers.size()):
		tiers[i].pressed = i == index
	min_stars.value = TIERS[index][1]
	max_stars.value = TIERS[index][2]
	_new_search()

func _toggle_advanced():
	advanced.visible = !advanced.visible

func _square(card:Control):
	if card.rect_min_size.y != card.rect_size.x:
		card.rect_min_size.y = card.rect_size.x

func _fit_columns():
	if list == null: return
	UIStyle.center(page_margin)
	var width = min(scroll.rect_size.x - 48,UIStyle.WIDTH)
	list.columns = int(max(1,(width + 14) / 230))

func _line(parent:Node,hint:String) -> LineEdit:
	var line = LineEdit.new()
	line.placeholder_text = hint
	line.size_flags_horizontal = SIZE_EXPAND_FILL
	line.connect("text_entered",self,"_on_entered")
	parent.add_child(line)
	return line

func _button(parent:Node,text:String,method:String,binds:Array=[]) -> Button:
	var button = Button.new()
	button.text = text
	button.connect("pressed",self,method,binds)
	parent.add_child(button)
	return button

func _http(method:String) -> HTTPRequest:
	var http = HTTPRequest.new()
	add_child(http)
	http.use_threads = true
	http.timeout = 60
	if method != "": http.connect("request_completed",self,method)
	return http

func _refresh_rp():
	rp_label.text = "Your local RP: %.0f" % LocalRatings.total_rp()

func _on_shown():
	if is_visible_in_tree(): _refresh_rp()
	if is_visible_in_tree() and !loaded:
		_new_search()

func _on_entered(_text:String):
	_new_search()

func _new_search():
	page = 1
	_fetch()

func _turn(step:int):
	page += step
	_fetch()

func _fetch():
	if !ProjectSettings.get_setting("application/networking/enabled"):
		status_label.text = "Networking is disabled"
		return
	api.cancel_request()
	var body = {session = "", page = page}
	if search.text != "": body.textFilter = search.text
	if author.text != "": body.authorFilter = author.text
	if tags.text != "": body.tagsFilter = tags.text
	if min_stars.value > 0: body.minStars = int(min_stars.value)
	if max_stars.value < 20: body.maxStars = int(max_stars.value)
	if max_length.value > 0: body.maxLength = int(max_length.value) * 1000
	if ranked.pressed: body.status = "RANKED"
	status_label.text = "Loading..."
	prev_button.disabled = true
	next_button.disabled = true
	var err = api.request(API_URL,["Content-Type: application/json"],true,HTTPClient.METHOD_POST,to_json(body))
	if err != OK: status_label.text = "Request failed (%s)" % err

func _on_page(result:int,code:int,_headers:PoolStringArray,body:PoolByteArray):
	prev_button.disabled = page <= 1
	var parsed = JSON.parse(body.get_string_from_utf8())
	var data = parsed.result if parsed.error == OK else null
	if result != HTTPRequest.RESULT_SUCCESS or code != 200 or !(data is Dictionary) or !data.has("beatmaps"):
		var reason = "HTTP %s, result %s" % [code,result]
		if data is Dictionary and data.has("error"): reason = str(data.error)
		status_label.text = "Couldn't load maps: " + reason
		return
	loaded = true
	for worker in covers:
		worker.cancel_request()
	jobs.clear()
	cover_queue.clear()
	textures.clear()
	cards.clear()
	for child in list.get_children():
		child.queue_free()
	for map in data.beatmaps:
		_add_row(map)
	_pass_wheel(list)
	next_button.disabled = data.beatmaps.size() < int(data.get("viewPerPage",50))
	status_label.text = "Page %d, %d maps" % [page,data.beatmaps.size()]
	scroll.scroll_vertical = 0
	_fill_workers()

func _text(map:Dictionary,key:String,fallback:String="") -> String:
	var value = map.get(key)
	return fallback if value == null else str(value)

func _star_color(stars:float) -> Color:
	if stars < 3: return Color("#22c55e")
	if stars < 5: return Color("#2dd4bf")
	if stars < 7: return Color("#60a5fa")
	return Color("#a78bfa")

func _label(parent:Node,text:String,color:Color=Color.white,size:int=0,bold:bool=false):
	var label = Label.new()
	label.text = text
	label.clip_text = true
	label.add_color_override("font_color",color)
	if size > 0: label.add_font_override("font",UIStyle.font(size,bold))
	parent.add_child(label)

func _add_row(map:Dictionary):
	var stars = float(_text(map,"starRating","0"))
	var card = Control.new()
	card.rect_min_size = Vector2(CARD,CARD)
	card.size_flags_horizontal = SIZE_EXPAND_FILL
	card.connect("resized",self,"_square",[card])
	list.add_child(card)

	var back = Panel.new()
	back.add_stylebox_override("panel",_box(Color("#1f1f23")))
	card.add_child(back)
	back.set_anchors_and_margins_preset(Control.PRESET_WIDE)

	var cover = TextureRect.new()
	cover.expand = true
	cover.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	card.add_child(cover)
	cover.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	if _text(map,"image").begins_with("http"):
		cover.texture = blank
		cards.append([cover,_text(map,"image")])

	var border = Panel.new()
	border.mouse_filter = MOUSE_FILTER_IGNORE
	border.add_stylebox_override("panel",_box(Color(0,0,0,0),_star_color(stars),2))
	card.add_child(border)
	border.set_anchors_and_margins_preset(Control.PRESET_WIDE)

	var strip = PanelContainer.new()
	strip.add_stylebox_override("panel",_box(Color(0.03,0.03,0.04,0.94)))
	card.add_child(strip)
	strip.anchor_top = 1
	strip.anchor_right = 1
	strip.anchor_bottom = 1
	strip.margin_left = 6
	strip.margin_right = -6
	strip.margin_top = -86
	strip.margin_bottom = -6
	strip.grow_vertical = Control.GROW_DIRECTION_BEGIN

	var info = VBoxContainer.new()
	info.add_constant_override("separation",0)
	strip.add_child(info)
	var seconds = int(float(_text(map,"length","0")) / 1000)
	_label(info,_text(map,"title","Untitled"),Color.white,17,true)
	_label(info,"Mapped by " + _text(map,"ownerUsername","Unknown"),Color("#d4d4d8"),14)
	_label(info,"★ %.2f  ·  %d:%02d  ·  %d plays" % [stars,seconds / 60,seconds % 60,int(float(_text(map,"playcount","0")))],_star_color(stars),14,true)
	strip.hint_tooltip = _text(map,"title")

	if _is_ranked(map):
		var badge = Label.new()
		badge.text = "RP"
		badge.align = Label.ALIGN_CENTER
		badge.valign = Label.VALIGN_CENTER
		badge.add_stylebox_override("normal",_box(BLUE))
		card.add_child(badge)
		badge.rect_position = Vector2(8,8)
		badge.rect_size = Vector2(32,28)

	var button = _button(card,"Download","_noop")
	button.disconnect("pressed",self,"_noop")
	button.connect("pressed",self,"_start_download",[button,_text(map,"beatmapFile"),int(map.id),stars,_is_ranked(map)])
	button.disabled = !_text(map,"beatmapFile").begins_with("http")
	var local = _local_song(int(map.id))
	if local != "":
		button.text = "Open"
		button.disabled = false
		LocalRatings.remember_map(local,stars,_is_ranked(map))
	if pending.has(int(map.id)):
		var job = pending[int(map.id)]
		job.button = button
		button.text = "..." if active.values().has(job) else "Queued"
		button.disabled = true
	button.anchor_left = 1
	button.anchor_right = 1
	button.margin_left = -112
	button.add_font_override("font",UIStyle.font(15,true))
	button.add_stylebox_override("normal",UIStyle.box(Color(0.05,0.06,0.09,0.9),UIStyle.BLUE,1,8))
	button.margin_right = -8
	button.margin_top = 8
	button.margin_bottom = 36

func _noop():
	pass

func _cache_path(url:String) -> String:
	return CACHE_DIR.plus_file(url.md5_text() + ".png")

func _show(target:TextureRect,url:String,image:Image):
	var texture = ImageTexture.new()
	texture.create_from_image(image)
	textures[url] = texture
	target.texture = texture

func _process(delta):
	cover_timer -= delta
	if cover_timer <= 0 and is_visible_in_tree():
		cover_timer = 0.1
		_fill_workers()

# Only cards on screen hold or fetch a cover
func _fill_workers():
	var file = File.new()
	var area = scroll.get_global_rect()
	var busy:Array = []
	for job in jobs.values():
		busy.append(job[1])
	cover_queue.clear()
	var from_disk = 0
	for job in cards:
		if !is_instance_valid(job[0]): continue
		var url = job[1]
		if !job[0].get_global_rect().intersects(area):
			job[0].texture = blank
			textures.erase(url)
		elif textures.has(url):
			job[0].texture = textures[url]
		elif file.file_exists(_cache_path(url)):
			var image = Image.new()
			if from_disk < 2 and image.load(_cache_path(url)) == OK:
				from_disk += 1
				_show(job[0],url,image)
		elif !busy.has(url):
			cover_queue.append(job)
	for worker in covers:
		_start_cover(worker)

func _start_cover(worker:HTTPRequest):
	while !jobs.has(worker) and !cover_queue.empty():
		var job = cover_queue.pop_front()
		if is_instance_valid(job[0]) and worker.request(job[1].replace(" ","%20")) == OK:
			jobs[worker] = job

func _on_cover(result:int,code:int,_headers:PoolStringArray,body:PoolByteArray,worker:HTTPRequest):
	if !jobs.has(worker): return
	var job = jobs[worker]
	jobs.erase(worker)
	if result == HTTPRequest.RESULT_SUCCESS and code == 200 and body.size() > 12 and is_instance_valid(job[0]):
		var image = Image.new()
		var err = ERR_FILE_UNRECOGNIZED
		if body[0] == 0x89 and body[1] == 0x50: err = image.load_png_from_buffer(body)
		elif body[0] == 0xFF and body[1] == 0xD8: err = image.load_jpg_from_buffer(body)
		elif body[0] == 0x52 and body[8] == 0x57: err = image.load_webp_from_buffer(body)
		if err == OK:
			var longest = max(image.get_width(),image.get_height())
			if longest > COVER_SIZE:
				image.resize(int(max(1,image.get_width() * COVER_SIZE / longest)),int(max(1,image.get_height() * COVER_SIZE / longest)),Image.INTERPOLATE_BILINEAR)
			image.save_png(_cache_path(job[1]))
			_show(job[0],job[1],image)
	_start_cover(worker)

func _is_ranked(map:Dictionary) -> bool:
	return _text(map,"status") in ["RANKED","APPROVED","LEGACY"]

# The library id of a map already downloaded, or ""
func _local_song(online_id:int) -> String:
	var known = LocalRatings.load_data().get("online",{}).get(str(online_id),"")
	if known != "" and Rhythia.registry_song.idx_id.has(known): return known
	var path = Rhythia.user_map_dir.plus_file("rhythia_%d.sspm" % online_id)
	if !File.new().file_exists(path): return ""
	var song = Song.new()
	if song.load_from_sspm(path) is String: return ""
	_remember_online(online_id,song.id)
	return song.id

func _remember_online(online_id:int,song_id:String):
	var data = LocalRatings.load_data()
	var online = data.get("online",{})
	online[str(online_id)] = song_id
	data.online = online
	LocalRatings.save_data(data)

func _open(song_id:String):
	get_node("../../Sidebar").press(0,true)
	yield(get_tree(),"idle_frame")
	get_tree().call_group("map_list","open_song",song_id)

# Saves the map cache now, so new maps don't get imported again at next launch
func _save_map_cache():
	var MapIndex = load("res://scripts/content/MapIndex.gd")
	var data = MapIndex.read(2).data
	var current = Rhythia.registry_song.make_sspm_cache(2)
	for key in current:
		data[key] = current[key]
	MapIndex.write(data)

func _set_button(job:Dictionary,text:String,disabled:bool):
	if is_instance_valid(job.button):
		job.button.text = text
		job.button.disabled = disabled

func _start_download(button:Button,url:String,id:int,stars:float,is_ranked:bool):
	var local = _local_song(id)
	if local != "":
		LocalRatings.remember_map(local,stars,is_ranked)
		_open(local)
		return
	if pending.has(id): return
	var dir = Directory.new()
	if !dir.dir_exists(Rhythia.user_map_dir): dir.make_dir_recursive(Rhythia.user_map_dir)
	var path = Rhythia.user_map_dir.plus_file("rhythia_%d.sspm" % id)
	if dir.file_exists(path):
		button.text = "Have it"
		button.disabled = true
		var existing = Song.new()
		if !(existing.load_from_sspm(path) is String):
			LocalRatings.remember_map(existing.id,stars,is_ranked)
			get_tree().call_group("map_list","refresh_songs")
		return
	var job = {button = button, url = url, id = id, path = path, rating = [stars,is_ranked]}
	pending[id] = job
	download_queue.append(job)
	_set_button(job,"Queued",true)
	_next_downloads()

func _next_downloads():
	for worker in downloaders:
		while !active.has(worker) and !download_queue.empty():
			var job = download_queue.pop_front()
			worker.download_file = job.path + ".part"
			if worker.request(job.url.replace(" ","%20")) == OK:
				active[worker] = job
				_set_button(job,"...",true)
			else:
				pending.erase(job.id)
				_set_button(job,"Retry",false)
	if !pending.empty():
		status_label.text = "Downloading %d map(s)..." % pending.size()
	elif added_songs:
		# refresh the play menu once per batch, not after every map
		added_songs = false
		_save_map_cache()
		status_label.text = "Downloads finished"
		get_tree().call_group("map_list","refresh_songs")

func _on_download(result:int,code:int,_headers:PoolStringArray,_body:PoolByteArray,worker:HTTPRequest):
	if !active.has(worker): return
	var job = active[worker]
	active.erase(worker)
	pending.erase(job.id)
	var dir = Directory.new()
	var error = ""
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		error = "Download failed (HTTP %s)" % code
	else:
		var file = File.new()
		var magic = ""
		if file.open(job.path + ".part",File.READ) == OK:
			magic = file.get_buffer(4).get_string_from_ascii()
			file.close()
		if magic != "SS+m":
			error = "That map isn't in .sspm format"
		else:
			dir.rename(job.path + ".part",job.path)
			error = _register(job.path,job.rating,job.id)
	if error != "":
		dir.remove(job.path + ".part")
	_set_button(job,"Retry" if error != "" else "Open",false)
	_next_downloads()
	if error != "": status_label.text = error

func _register(path:String,rating:Array,online_id:int) -> String:
	var song = Song.new()
	var res = song.load_from_sspm(path)
	if res is String:
		Directory.new().remove(path)
		return "Couldn't load map: " + res
	LocalRatings.remember_map(song.id,rating[0],rating[1])
	if Rhythia.registry_song.idx_id.has(song.id):
		Directory.new().remove(path)
	else:
		Rhythia.registry_song.add_item(song)
	_remember_online(online_id,song.id)
	added_songs = true
	return ""

# Controls that stop the mouse also swallow the wheel, so pass it on to the page
func _pass_wheel(node:Node):
	if node is Control and node.mouse_filter == MOUSE_FILTER_STOP and !(node is SpinBox):
		node.mouse_filter = MOUSE_FILTER_PASS
	for child in node.get_children():
		_pass_wheel(child)
