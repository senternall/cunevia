extends Panel

const UIStyle = preload("res://scripts/ui/menu/UIStyle.gd")
var page_margin:MarginContainer

const Formats = preload("res://scripts/content/Formats.gd")
const LocalRatings = preload("res://scripts/LocalRatings.gd")
const StarCalc = preload("res://scripts/StarCalc.gd")
const StarScan = preload("res://scripts/StarScan.gd")
var rp_label:Label
const STATUSES = [["","Any"],["RANKED","Ranked"],["APPROVED","Approved"],["LEGACY","Legacy"],["QUALIFIED","Qualified"],["UNRANKED","Unranked"]]
var status_filter:OptionButton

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
const TIERS = [["Any\nAll difficulties",0,20],["Beginner\n★ 0–3",0,3],["Intermediate\n★ 3–5",3,5],["Hard\n★ 5–7",5,7],["Expert\n★ 7–20",7,20]]
const SORTS = [["newest","Newest"],["playCount","Most played"],["likeRatio","Most liked"],["starRating","Difficulty"],["length","Length"]]
const DIFFICULTIES = ["","EASY","MEDIUM","HARD","LOGIC","TASUKETE"]
var explicit:CheckButton
var sort_key:String = "newest"
var ascending:bool = false
var sort_buttons:Array = []
var grid_view:bool = false
var view_buttons:Array = []
var last_maps:Array = []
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
	UIStyle.card(root,24).add_child(head)
	var titles = VBoxContainer.new()
	titles.size_flags_horizontal = SIZE_EXPAND_FILL
	head.add_child(titles)
	UIStyle.text(titles,"♪ Maps",UIStyle.BLUE,17,true)
	UIStyle.text(titles,"Browse and install community maps",Color.white,26,true)
	UIStyle.text(titles,"Discover, download, and install community maps.",UIStyle.GREY,15)
	rp_label = UIStyle.text(head,"",UIStyle.BLUE,20,true)
	rp_label.valign = Label.VALIGN_CENTER
	_refresh_rp()

	var filters = UIStyle.card(root)
	var toggles = HBoxContainer.new()
	toggles.add_constant_override("separation",8)
	filters.add_child(toggles)
	ranked = _toggle(toggles,"Gives RP",true)
	ranked.disconnect("pressed",self,"_new_search")
	ranked.connect("pressed",self,"_on_ranked_toggled")
	explicit = _toggle(toggles,"Show explicit",true)
	var gap = Control.new()
	gap.size_flags_horizontal = SIZE_EXPAND_FILL
	toggles.add_child(gap)
	for name in ["Detailed","Grid"]:
		var view = _button(toggles,name,"_set_view",[name == "Grid"])
		view.toggle_mode = true
		view.pressed = name == "Detailed"
		view_buttons.append(view)

	var tier_bar = HBoxContainer.new()
	tier_bar.add_constant_override("separation",8)
	filters.add_child(tier_bar)
	for i in range(TIERS.size()):
		var tier = _button(tier_bar,TIERS[i][0],"_pick_tier",[i])
		tier.toggle_mode = true
		tier.pressed = i == 0
		tier.clip_text = true
		tier.align = Button.ALIGN_LEFT
		tier.size_flags_horizontal = SIZE_EXPAND_FILL
		tiers.append(tier)

	var bar = HBoxContainer.new()
	bar.add_constant_override("separation",8)
	filters.add_child(bar)
	search = _line(bar,"Search maps by name, author, or genre...")
	_button(bar,"Search","_new_search")
	_button(bar,"Advanced filters","_toggle_advanced")

	advanced = GridContainer.new()
	advanced.columns = 6
	advanced.visible = false
	advanced.add_constant_override("hseparation",8)
	filters.add_child(advanced)
	for title in ["Minimum stars","Maximum stars","Max length (sec, 0 = any)","Author","Tag","Ranked status"]:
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
	status_filter = OptionButton.new()
	for entry in STATUSES:
		status_filter.add_item(entry[1])
	status_filter.select(1) # matches "Gives RP" being on
	status_filter.connect("item_selected",self,"_on_status_selected")
	advanced.add_child(status_filter)

	var sorts = HBoxContainer.new()
	root.add_child(sorts)
	for entry in SORTS:
		var button = _button(sorts,entry[1],"_set_sort",[entry[0]])
		button.toggle_mode = true
		sort_buttons.append(button)
	_show_sort()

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

# The "Gives RP" switch and the status selector stay in step
func _on_ranked_toggled():
	status_filter.select(1 if ranked.pressed else 0)
	_new_search()

func _on_status_selected(index:int):
	ranked.pressed = STATUSES[index][0] == "RANKED"
	_new_search()

# Searches for one title with every other filter cleared
func show_search(title:String):
	search.text = title
	author.text = ""
	tags.text = ""
	max_length.value = 0
	min_stars.value = 0
	max_stars.value = 20
	for i in range(tiers.size()):
		tiers[i].pressed = i == 0
	ranked.pressed = false
	status_filter.select(0)
	_new_search()

func _toggle_advanced():
	advanced.visible = !advanced.visible

func _toggle(parent:Node,text:String,on:bool) -> CheckButton:
	var toggle = CheckButton.new()
	toggle.text = text
	toggle.pressed = on
	toggle.connect("pressed",self,"_new_search")
	parent.add_child(toggle)
	return toggle

func _set_sort(key:String):
	ascending = !ascending if key == sort_key else false
	sort_key = key
	_show_sort()
	_new_search()

func _show_sort():
	for i in range(SORTS.size()):
		var on = SORTS[i][0] == sort_key
		sort_buttons[i].pressed = on
		sort_buttons[i].text = SORTS[i][1] + ((" ↑" if ascending else " ↓") if on else "")

func _set_view(grid:bool):
	grid_view = grid
	view_buttons[0].pressed = !grid
	view_buttons[1].pressed = grid
	_fit_columns()
	_show_maps()

# The site matches titles in their dashed form
func _slug(text:String) -> String:
	var out = ""
	for c in text.strip_edges():
		if c in " -.": out += "-"
		elif !(c in "!\"#$%&'()*+,/:;<=>?@[\\]^_`{|}~"): out += c
	while "--" in out: out = out.replace("--","-")
	return out.trim_prefix("-").trim_suffix("-")

func _fit_columns():
	if list == null: return
	UIStyle.center(page_margin)
	var width = min(scroll.rect_size.x - 48,UIStyle.WIDTH)
	list.columns = int(max(1,(width + 12) / (250 if grid_view else 440)))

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
	if search.text != "": body.textFilter = _slug(search.text)
	if author.text != "": body.authorFilter = author.text
	if tags.text != "": body.tagsFilter = tags.text
	if min_stars.value > 0: body.minStars = int(min_stars.value)
	if max_stars.value < 20: body.maxStars = int(max_stars.value)
	if max_length.value > 0: body.maxLength = int(max_length.value) * 1000
	var wanted = STATUSES[status_filter.selected][0]
	if wanted != "": body.status = wanted
	body.sort = sort_key
	body.sortDirection = "asc" if ascending else "desc"
	body.showExplicit = explicit.pressed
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
	last_maps = data.beatmaps
	_show_maps()
	next_button.disabled = data.beatmaps.size() < int(data.get("viewPerPage",50))
	status_label.text = "Page %d, %d maps" % [page,data.beatmaps.size()]
	scroll.scroll_vertical = 0
	_fill_workers()

func _show_maps():
	for worker in covers:
		worker.cancel_request()
	jobs.clear()
	cover_queue.clear()
	textures.clear()
	cards.clear()
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	for map in last_maps:
		_add_row(map)
	_pass_wheel(list)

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
	card.rect_min_size = Vector2(0,190)
	card.size_flags_horizontal = SIZE_EXPAND_FILL
	list.add_child(card)

	var back = Panel.new()
	back.add_stylebox_override("panel",_box(UIStyle.CARD,UIStyle.LINE,1))
	card.add_child(back)
	back.set_anchors_and_margins_preset(Control.PRESET_WIDE)

	var cover = TextureRect.new()
	cover.expand = true
	cover.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	cover.rect_clip_content = true
	_place(card,cover,0,0,1,0,1,1,-1,146)
	if _text(map,"image").begins_with("http"):
		cover.texture = blank
		var url = _text(map,"image")
		cards.append([cover,url,_cache_path(url)])

	var shade = ColorRect.new()
	shade.color = Color(0,0,0,0.35)
	_place(card,shade,0,0,1,0,1,1,-1,146)
	var fade = ColorRect.new()
	fade.color = Color(0,0,0,0.55)
	_place(card,fade,0,0,1,0,1,104,-1,146)

	var title = UIStyle.text(card,_text(map,"title","Untitled"),Color.white,18,true)
	title.clip_text = true
	_place_existing(title,0,0,1,0,12,114,-12,140)

	var left = VBoxContainer.new()
	card.add_child(left)
	left.rect_position = Vector2(10,10)
	if _is_ranked(map): _pill(left,"RANKED",Color.white,Color("#1e40af"))
	var difficulty = int(float(_text(map,"difficulty","0")))
	if difficulty > 0 and difficulty < DIFFICULTIES.size():
		_pill(left,DIFFICULTIES[difficulty],Color.white,Color(0.3,0.1,0.45,0.9) if difficulty == 4 else Color(0.05,0.05,0.06,0.85))

	var seconds = int(float(_text(map,"length","0")) / 1000)
	var right = VBoxContainer.new()
	right.alignment = BoxContainer.ALIGN_BEGIN
	_place(card,right,1,0,1,0,-96,8,-8,108)
	var dark = Color(0.05,0.05,0.06,0.85)
	_pill(right,"%.2f ★" % stars,_star_color(stars),dark)
	_pill(right,"%02d:%02d" % [seconds / 60,seconds % 60],Color.white,dark)
	_pill(right,"%d ▶" % int(float(_text(map,"playcount","0"))),Color.white,dark)

	var mapper = UIStyle.text(card,"Mapped by " + _text(map,"ownerUsername","Unknown"),UIStyle.GREY,15)
	mapper.clip_text = true
	_place_existing(mapper,0,0,1,0,14,158,-126,180)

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
	_place_existing(button,1,0,1,0,-112,153,-10,183)
	button.add_font_override("font",UIStyle.font(15,true))

func _place(parent:Control,node:Control,al:float,at:float,ar:float,ab:float,l:float,t:float,r:float,b:float):
	parent.add_child(node)
	node.mouse_filter = MOUSE_FILTER_IGNORE
	_place_existing(node,al,at,ar,ab,l,t,r,b)

func _place_existing(node:Control,al:float,at:float,ar:float,ab:float,l:float,t:float,r:float,b:float):
	node.anchor_left = al
	node.anchor_top = at
	node.anchor_right = ar
	node.anchor_bottom = ab
	node.margin_left = l
	node.margin_top = t
	node.margin_right = r
	node.margin_bottom = b

func _pill(parent:Node,text:String,color:Color,back:Color):
	var label = UIStyle.text(parent,text,color,13,true)
	label.add_stylebox_override("normal",UIStyle.box(back,UIStyle.LINE,0,9))
	label.size_flags_horizontal = SIZE_SHRINK_END if parent.get_parent() is Control and parent.anchor_left == 1 else 0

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
		elif file.file_exists(job[2]):
			var image = Image.new()
			if from_disk < 2 and image.load(job[2]) == OK:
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
			image.save_png(job[2])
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
	if online.get(str(online_id),"") == song_id: return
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
			if worker.request(job.url.replace(" ","%20").replace("#","%23")) == OK:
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
		if magic == "SS+m":
			dir.rename(job.path + ".part",job.path)
			error = _register(job.path,job.rating,job.id)
		elif magic.begins_with("PK"): # .rhm and .phxm are zip archives
			error = _import_zip(job)
		else:
			error = "That download isn't a map file"
	if error != "":
		dir.remove(job.path + ".part")
	_set_button(job,"Retry" if error != "" else "Open",false)
	_next_downloads()
	if error != "": status_label.text = error

func _import_zip(job:Dictionary) -> String:
	var dir = Directory.new()
	var source = job.path.get_basename() + ".rhm"
	dir.rename(job.path + ".part",source)
	var song = Formats.import_map(source)
	dir.remove(source)
	if song is String: return song
	LocalRatings.remember_map(song.id,job.rating[0],job.rating[1])
	_rate(song)
	_remember_online(job.id,song.id)
	added_songs = true
	return ""

func _register(path:String,rating:Array,online_id:int) -> String:
	var song = Song.new()
	var res = song.load_from_sspm(path)
	if res is String:
		Directory.new().remove(path)
		return "Couldn't load map: " + res
	LocalRatings.remember_map(song.id,rating[0],rating[1])
	_rate(song)
	if Rhythia.registry_song.idx_id.has(song.id):
		Directory.new().remove(path)
	else:
		Rhythia.registry_song.add_item(song)
	_remember_online(online_id,song.id)
	added_songs = true
	return ""

func _rate(song:Song):
	if !LocalRatings.needs_rating(song.id): return
	var notes = StarScan.read_map_notes(song)
	if notes.empty(): return
	LocalRatings.put_stars(song.id,StarCalc.rate(notes))
	LocalRatings.save_data(LocalRatings.load_data())

# Controls that stop the mouse also swallow the wheel, so pass it on to the page
func _pass_wheel(node:Node):
	if node is Control and node.mouse_filter == MOUSE_FILTER_STOP and !(node is SpinBox):
		node.mouse_filter = MOUSE_FILTER_PASS
	for child in node.get_children():
		_pass_wheel(child)
