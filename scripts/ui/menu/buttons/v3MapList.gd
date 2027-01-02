extends VBoxContainer

signal search_updated
signal reset_filters
signal lock_type

var thread:Thread
const LocalRatings = preload("res://scripts/LocalRatings.gd")
var placeholder:ImageTexture = make_placeholder()
var loading_song:Song = null
var failed_covers:Dictionary = {}
const MapDataCache = preload("res://scripts/content/MapDataCache.gd")
var ranked_only:bool = false
var ranked_ids:Dictionary = {}
var sort_mode:String = "category"
var sort_reversed:bool = false
var sort_keys:Dictionary = {}
var star_values:Dictionary = {}

var songs:Array = Rhythia.registry_song.get_items()
var btns:Array = []

var search_text:String = ""
var author_search_text:String = ""
var difficulty_filter:Array = Rhythia.last_difficulty_filter
var show_broken_maps:bool = false
var show_online_maps:bool = true
var flip_display:bool = false
var flip_name:bool = false

var cur_map:int = 0
var page_size:int = 10

var favorite:Array = []
var favorite_set:Dictionary = {}
var sorted_in:Dictionary = {}
var easy:Array = []
var medium:Array = []
var hard:Array = []
var logic:Array = []
var amogus:Array = []
var unknown:Array = []

var disp:Array = []

var ready:bool = false

var scroll_up:bool = false
var scroll_down:bool = false
var scroll_target:int = 0
var scrolling_to:bool = false

var check_drag:bool = false
var dragged:bool = false
var drag_cur_map:int = 0
var drag_start:Vector2 = Vector2()
var drag_offset:Vector2 = Vector2()

var momentum:float = 0

var size_x:int = 0

func next_index():
	return cur_map + int(floor(((page_size + 1)/2) * 1.2))

func prev_index():
	return cur_map - int(floor(((page_size + 1)/2) * 1.2))

func is_fav(s:Song): return favorite_set.has(s)

func search_matches(s:Song):
	if collection != "" and !collection_ids.has(s.id): return false
	return (
		difficulty_filter.has(s.difficulty) and
		(!s.is_online or show_online_maps) and
		(!ranked_only or ranked_ids.has(s.id)) and
		(!s.is_broken or show_broken_maps) and
		(search_text == "" or s.name.findn(search_text) != -1) and
		(author_search_text == "" or s.creator.findn(author_search_text) != -1)
	)

var has_been_pressed = false

func play_song():
	if !Rhythia.selected_song: return
	if has_been_pressed: return
	emit_signal("lock_type") # prevent input to line edits (MapSearch and AuthorSearch)
	has_been_pressed = true
	get_viewport().get_node("Menu").black_fade_target = true
	yield(get_tree().create_timer(0.35),"timeout")
	get_tree().change_scene("res://scenes/loaders/songload.tscn")

var pt = 1
func on_pressed(i):
	if dragged:
		dragged = false
		return
	if i < 0: return
	$Press.play()
	scroll_to(i)

	var s:Song = disp[i]
	if s != Rhythia.selected_song:
		Rhythia.select_song(s)
	else:
		print(pt)
		if pt < 0.25:
			# make sure all the things are stopped
			check_drag = false
			dragged = false
			scrolling_to = false
			momentum = 0
			play_song()
	pt = 0
	get_viewport().get_node("Menu/Main/Maps/Results").visible = true
	
func switch_to_play_screen():
	size_list()
	if Rhythia.menu_target == "res://scenes/menu/menu.tscn": return
	if disp.find(Rhythia.registry_song.get_item(Rhythia.selected_song.id)) == -1: #if the selected song is not in the list, reset filters to show it
		reset_filters()
	get_viewport().get_node("Menu/Sidebar").press(0,true)
	cur_map = disp.find(Rhythia.registry_song.get_item(Rhythia.selected_song.id))
	load_pg(true)

var was_maximized = OS.window_maximized
var was_fullscreen = OS.window_fullscreen
func _process(delta):
	tween_length(delta)
	if check_drag or dragged:
		drag_offset = get_global_mouse_position()
		var diff = drag_offset - drag_start
		if abs(diff.y) > 40:
			check_drag = false
			dragged = true
			if cur_map + int(diff.y/80) < drag_cur_map:
				call_deferred("pg_down")
			elif cur_map + int(diff.y/80) > drag_cur_map:
				call_deferred("pg_up")

	pt += delta
	update_covers()
	if OS.window_maximized != was_maximized or OS.window_fullscreen != was_fullscreen:
		was_maximized = OS.window_maximized
		was_fullscreen = OS.window_fullscreen
		handle_window_resize()

func _physics_process(delta):
	# when the mouse is released from drag, the list will scroll based on the momentum
	if momentum != 0:
		momentum = lerp(momentum, 0, 0.3)
		if abs(momentum) < 0.3:
			momentum = 0
		else:
			if momentum < 0:
				call_deferred("pg_up")
			else:
				call_deferred("pg_down")

	if scrolling_to:
		if scroll_target < cur_map:
			call_deferred("pg_up")
		elif scroll_target > cur_map:
			call_deferred("pg_down")
		else:
			scrolling_to = false
			if disp[cur_map] != Rhythia.selected_song:
				Rhythia.select_song(disp[cur_map])
	if scroll_down:
		call_deferred("pg_down")
	if scroll_up:
		call_deferred("pg_up")

func check_drag_on():
	momentum = 0
	dragged = false
	check_drag = true
	drag_start = get_global_mouse_position()
	drag_offset = drag_start
	drag_cur_map = cur_map

func check_drag_off():
	check_drag = false
	dragged = false
	momentum = (drag_offset - get_global_mouse_position()).y 

func select_random():
	if disp.size() == 0: return
	cur_map = randi()%disp.size()
	load_pg(true)
	

func load_pg(select_cur:bool=false):
	size_list()
	for n in btns: n.queue_free()
	btns.clear()

	if disp.size() == 0: return
	page_size = ((get_parent().rect_size.y)/90) * 1.5
	if page_size % 2 != 0:
		page_size += 1
	#page size isnt accurate, its a ballpark
	cur_map = clamp(cur_map, 0, disp.size() - 1)
	for i in range(prev_index(), next_index() + 1):
		var btn:Panel = make_song_button(i)
		btn.rect_min_size = Vector2(350, 90)
		btns.append(btn)
		add_child(btn)
		btn.visible = true
		if i == cur_map and select_cur:
			if btn.song != Rhythia.selected_song:
				Rhythia.select_song(btn.song)
				btn.get_node("Select").pressed = true

func append_filtering_favorites(to:Array,from:Array):
	for s in from:
		if !is_fav(s) and search_matches(s):
			to.append(s)


func build_list():
	disp = []
	favorite = []
	favorite_set = {}
	for id in Rhythia.favorite_songs:
		var s = Rhythia.registry_song.get_item(id)
		if s and Rhythia.is_favorite(id) and search_matches(s):
			favorite.append(s)
			favorite_set[s] = true
	favorite.sort_custom(self,"sortsong")
	disp.append_array(favorite)
	for group in [easy,medium,hard,logic,amogus,unknown]:
		append_filtering_favorites(disp,group)
	# favorites and the rest are ordered separately, so favorites stay on top
	if sort_mode == "category" and !sort_reversed: return
	var rest:Array = disp.slice(favorite.size(),disp.size() - 1) if disp.size() > favorite.size() else []
	var top:Array = favorite.duplicate()
	if sort_mode != "category":
		_make_sort_keys()
		top.sort_custom(self,"_by_key")
		rest.sort_custom(self,"_by_key")
	if sort_reversed:
		top.invert()
		rest.invert()
	disp = top + rest

var added_cache:Dictionary = {}
var played_cache = null

# Worked out once per sort. Maps without a value go to the end;
# dates are negated so the newest come first
func _make_sort_keys():
	sort_keys.clear()
	# both read the disk, so look each thing up only once
	if sort_mode == "played" and played_cache == null: played_cache = _last_played()
	var file = File.new()
	for s in disp:
		var split = s.name.find(" - ")
		var key
		match sort_mode:
			"title": key = (s.name.substr(split + 3) if split >= 0 else s.name).to_lower()
			"artist": key = (s.name.substr(0,split) if split >= 0 else s.name).to_lower()
			"author": key = s.creator.to_lower()
			"difficulty": key = star_values.get(s.id,INF)
			"length": key = s.last_ms
			"added":
				if !added_cache.has(s.filePath):
					added_cache[s.filePath] = file.get_modified_time(s.filePath) if s.filePath != "" else 0
				key = -added_cache[s.filePath]
			"played": key = -played_cache.get(s.id,0)
		sort_keys[s] = key

func _by_key(a:Song,b:Song):
	if sort_keys[a] == sort_keys[b]: return a.name.to_lower() < b.name.to_lower()
	return sort_keys[a] < sort_keys[b]

# When each map was last played, going by the replay files' names
func _last_played() -> Dictionary:
	var found = {}
	var dir = Directory.new()
	if dir.open(Globals.p("user://replays")) != OK: return found
	dir.list_dir_begin(true)
	var name = dir.get_next()
	while name != "":
		var base = name.get_basename()
		var dot = base.find_last(".")
		var parts = base.substr(dot + 1).replace("_","-").split("-")
		if dot > 0 and parts.size() == 6:
			var time = OS.get_unix_time_from_datetime({year = int(parts[0]),month = int(parts[1]),day = int(parts[2]),
				hour = int(parts[3]),minute = int(parts[4]),second = int(parts[5])})
			var id = base.substr(0,dot)
			found[id] = max(found.get(id,0),time)
		name = dir.get_next()
	return found

func set_sort(mode:String,reversed:bool):
	sort_mode = mode
	sort_reversed = reversed
	LocalRatings.set_setting("map_sort",{mode = mode,reversed = reversed})
	read_ranked_ids()
	if ready:
		cur_map = 0
		reload_to_current_page()

func reload_to_current_page(_a=null):
	scrolling_to = false
	build_list()
	load_pg()

func update_search_text(txt:String):
	search_text = txt
	_search_soon()

func update_author_search_text(txt:String):
	author_search_text = txt
	_search_soon()

# Searches in the same frame as the key press. Several changes in one frame
# (pasting, both boxes being reset) rebuild the list only once
var search_queued:bool = false

func _search_soon():
	if !ready:
		emit_signal("search_updated")
		return
	if search_queued: return
	search_queued = true
	call_deferred("_run_search")

func _run_search():
	search_queued = false
	reload_to_current_page()
	emit_signal("search_updated")

func update_search_dfil(dfil:Array):
	difficulty_filter = dfil
	Rhythia.last_difficulty_filter = dfil
	if ready: reload_to_current_page()
	emit_signal("search_updated")

func update_search_showbroken(show:bool):
	show_broken_maps = show
	if ready: reload_to_current_page()

func update_search_showonline(show:bool):
	show_online_maps = show
	if ready: reload_to_current_page()

func update_search_flipped(flip:bool):
	flip_display = flip
	if ready: reload_to_current_page()

func update_search_flip_name(flip:bool):
	flip_name = flip
	easy.sort_custom(self,"sortsongsimple")
	medium.sort_custom(self,"sortsongsimple")
	hard.sort_custom(self,"sortsongsimple")
	logic.sort_custom(self,"sortsongsimple")
	amogus.sort_custom(self,"sortsongsimple")
	if ready: reload_to_current_page()

# jump to a map from the online browser
func open_song(id:String):
	var song = Rhythia.registry_song.get_item(id)
	if song == null: return
	read_ranked_ids()
	reload_to_current_page()
	if disp.find(song) == -1: # hidden by a filter
		ranked_only = false
		Rhythia.last_ranked_only = false
		reset_filters()
		reload_to_current_page()
	if disp.find(song) == -1: return
	cur_map = disp.find(song)
	load_pg(true)

func sortab(a, b): return a < b

func sortsongsimple(a:Song, b:Song):
	if flip_name:
		if a.name != b.name: return a.name.to_lower() > b.name.to_lower()
		else: return a.id > b.id
	else:
		if a.name != b.name: return a.name.to_lower() < b.name.to_lower()
		else: return a.id < b.id

func sortsong(a:Song, b:Song):
	var ad = a.difficulty
	var bd = b.difficulty
	if ad == -1: ad = 255
	if bd == -1: bd = 255
	if ad != bd:
		if flip_display: return ad > bd
		else: return ad < bd
	else: return sortsongsimple(a,b)

func reset_filters():
	collection = ""
	collection_ids = {}
	LocalRatings.set_setting("collection","")
	print("resetting filters")
	emit_signal("reset_filters") # updates line edits (MapSearch and AuthorSearch)
	update_search_dfil([Globals.DIFF_UNKNOWN,Globals.DIFF_EASY,Globals.DIFF_MEDIUM,Globals.DIFF_HARD,Globals.DIFF_LOGIC,Globals.DIFF_AMOGUS])
	update_search_showbroken(false)
#	update_search_showonline(true) # main purpose of this is to show maps you have downloaded already, and this creates a little inconsistent behavior
	update_search_flipped(false)
	update_search_flip_name(false)

func prepare_songs():
	for i in range(songs.size()):
		var map:Song = songs[i]
		var add_to:Array
		match map.difficulty:
			Globals.DIFF_EASY: add_to = easy
			Globals.DIFF_MEDIUM: add_to = medium
			Globals.DIFF_HARD: add_to = hard
			Globals.DIFF_LOGIC: add_to = logic
			Globals.DIFF_AMOGUS: add_to = amogus
			_: add_to = unknown
		#if map not in add_to
		if !sorted_in.has(map):
			sorted_in[map] = true
			add_to.append(map)
	easy.sort_custom(self,"sortsongsimple")
	medium.sort_custom(self,"sortsongsimple")
	hard.sort_custom(self,"sortsongsimple")
	logic.sort_custom(self,"sortsongsimple")
	amogus.sort_custom(self,"sortsongsimple")

func make_song_button(id:int=-1):
	if id < 0 or id >= disp.size():
		var btn:Panel = $EMPTY.duplicate()
		btn.rect_min_size = Vector2(int(size_x - (page_size/2) * 10), 0)
		return btn
	var map:Song = disp[id]
	if map == null: return
	var btn:Panel
	match map.difficulty:
		Globals.DIFF_EASY: btn = $EASY.duplicate()
		Globals.DIFF_MEDIUM: btn = $MEDIUM.duplicate()
		Globals.DIFF_HARD: btn = $HARD.duplicate()
		Globals.DIFF_LOGIC: btn = $LOGIC.duplicate()
		Globals.DIFF_AMOGUS: btn = $AMOGUS.duplicate()
		_: btn = $NODIF.duplicate()
	btn.rect_min_size = Vector2(size_x - 50, 0)
	btn.get_node("Label").visible = false
	if map.has_cover:
		btn.get_node("Cover").visible = true
		var loaded = MapDataCache.thumb(map)
		btn.get_node("Cover").texture = loaded if loaded else placeholder
	btn.get_node("Name").visible = true
	if map.name.length() > 55:
		btn.get_node("Name").text = strip_diacritics(map.name)
	else:
		btn.get_node("Name").text = map.name
	btn.song = map
	if map.warning != "" || map.is_broken:
		if map.is_broken: btn.get_node("Name").modulate = Color(1,0.4,0.4)
		else: btn.get_node("Name").modulate = Color(1,1,0.2)
	var rbtn:Button = btn.get_node("Select")
	if is_fav(map): btn.get_node("F").visible = true
	btn.get_node("Cloud").visible = map.is_online
	rbtn.disabled = false
	rbtn.connect("pressed",self,"on_pressed",[id])
	#set the pressed action mode to release so it doesn't trigger on mouse down
	rbtn.action_mode = 1
	rbtn.connect("button_down", self, "check_drag_on")
	rbtn.connect("button_up", self, "check_drag_off")
	rbtn.keep_pressed_outside = true
	if map == Rhythia.selected_song:
		btn.get_node("Select").pressed = true
	return btn

func pg_up():
	if disp.empty(): return
	if cur_map < 0: return
	cur_map -= 1

	$Press.play()
	var out:Panel = btns.pop_back()
	tween_out(out) # freed in tween

	var btn:Panel = make_song_button(prev_index())
	btns.insert(0,btn) # BEFORE
	add_child(btn) 
	move_child(btn, 0) # to top
	btn.visible = true
	tween_in(btn)
	
func pg_down():
	if disp.empty(): return
	if cur_map >= disp.size() - 1: return
	cur_map += 1
	
	$Press.play()
	var out:Panel = btns.pop_front()
	tween_out(out) # freed in tween
	var btn:Panel = make_song_button(next_index())
	btns.append(btn) # AFTER
	add_child(btn) # at end
	btn.visible = true
	tween_in(btn)

func tween_out(p:Panel):
	var tween = get_tree().create_tween()
	tween.tween_property(p, "rect_min_size", Vector2(size_x - (page_size/2) * 10, 0), 0.2)
	tween.tween_callback(p, "queue_free")

func tween_in(p:Panel):
	# starts narrow and short; tween_length eases it into place
	p.rect_min_size = Vector2(size_x - (page_size / 2) * 10,45)

func tween_length(delta):
	if !is_visible_in_tree(): return
	var middle = (next_index() - prev_index()) / 2
	for i in btns.size():
		var target = Vector2(size_x - 15 * abs(middle - i),90)
		var current:Vector2 = btns[i].rect_min_size
		if current.distance_squared_to(target) > 0.25:
			btns[i].rect_min_size = current.linear_interpolate(target,1.0 - exp(-delta * 22))

func _over_wheel_area(pos:Vector2) -> bool:
	for area in get_tree().get_nodes_in_group("wheel_area"):
		if area.is_visible_in_tree() and area.get_global_rect().has_point(pos): return true
	return false

func _input(ev:InputEvent):
	if is_visible_in_tree() and ev is InputEventMouseButton and ev.is_pressed() and !_over_wheel_area(ev.position):
		if ev.button_index == BUTTON_WHEEL_UP:
			scrolling_to = false
			call_deferred("pg_up")
		elif ev.button_index == BUTTON_WHEEL_DOWN:
			scrolling_to = false
			call_deferred("pg_down")
	if ev is InputEventKey and ev.is_pressed():
		#if f2 is pressed, it will select a random map
		if ev.scancode == KEY_F2:
			print("F2")
			select_random()
		

func handle_window_resize():
#	get_tree().reload_current_scene()
	if ready: size_list()

func firstload():
#	if the button is held down, it will keep scrolling
	get_parent().get_parent().get_parent().get_node("ScrollControl/P").connect("button_down",self,"pg_down_cont")
	get_parent().get_parent().get_parent().get_node("ScrollControl/M").connect("button_down",self,"pg_up_cont")
	get_parent().get_parent().get_parent().get_node("ScrollControl/P").connect("button_up",self,"pg_down_stop")
	get_parent().get_parent().get_parent().get_node("ScrollControl/M").connect("button_up",self,"pg_up_stop")
	
	get_parent().get_parent().get_node("T/Random").connect("pressed",self,"select_random")
	prepare_songs()
	add_filter_bar()
	reload_to_current_page()
	ready = true
	Rhythia.connect("favorite_songs_changed",self,"reload_to_current_page")
	Rhythia.connect("download_done",self,"update_clouds")
	get_viewport().connect("size_changed",self,"handle_window_resize")
	Rhythia.emit_signal("map_list_ready")

func update_clouds():
	for btn in btns:
		if btn.has_node("Cloud") and btn.song:
			btn.get_node("Cloud").visible = btn.song.is_online

func pg_up_cont():
	scrolling_to = false
	scroll_up = true
	
func pg_up_stop():
	scroll_up = false

func pg_down_cont():
	scrolling_to = false
	scroll_down = true

func pg_down_stop():
	scroll_down = false

func scroll_to(i:int):
	if i < 0 or i >= disp.size(): return
	scroll_target = i
	scrolling_to = true

func _ready():
	_read_collection(str(LocalRatings.get_setting("collection","")))
	thread = Thread.new() # loads one on-screen cover at a time
	add_to_group("map_list")
	randomize()
	if !visible: return
	$EASY.visible = false
	$MEDIUM.visible = false
	$HARD.visible = false
	$LOGIC.visible = false
	$AMOGUS.visible = false
	$NODIF.visible = false
	$EMPTY.visible = false

	difficulty_filter = Rhythia.last_difficulty_filter

	Engine.iterations_per_second = 60
	call_deferred("firstload")
	#tryna get the screen size but uh it no change
	size_list()
	
	print("size_x: ", size_x)

func _exit_tree():
	if thread.is_active(): thread.wait_to_finish()

func size_list():
	size_x = get_viewport_rect().size.x/2.8
	$"..".rect_min_size.x = size_x

func strip_diacritics(s:String): # we hardcoding tonight   -  edit nvm im literally a genius
#	var diacritics = "[̴̧̳̦̜̱͖̲̺͊͜1̷̨̛̝̼̓͒8̶̳̘̥̰̌̋̎͛̐͛̄̾ͅ6̶̡̛̦̻̭̅͝0̷̼̤͓̹͚͇͐͒́͗̿̍͋̕͜ ̸̦̥̻͈̳̥̲͖̆̀̽̋͘Ḇ̴̢̲̞̰͉̬͙̮̗͒̿̉͛͊P̸̩͉̻͓̱͕͖͉͕̉͌̈̅̃̈͑̚͜͝M̶̡̜͕̺̞͔̾̉ ̵̠̈È̸̛̤̖͍̈̓̏̒̆̋͘x̸̨̛͉̀͛͑͑́t̸̲̹̖̺̥̪̙͗̒̓̆̀͒͒̚r̷̲̩̦̓̔̓̑̀̿́̕͝ã̷̢̢̤̹̹̝̓͌̃͂t̸̲͉͊̀o̸͉͈̿̿̌͋̋n̶̗̺̩̱̠͚͌͛̈́͂̃̀̚͠͝ȩ̷̠̻͕̠̫̗͖̹̊]̶͖̙̳̳̲̪̌̆̄̈͊͛͘͜͜͜͝ ̸̧̩͕̲́̇̃̑A̶̱̖͔̪̦̮̐̉̀͗͊̚͝w̶̢͕̬̪̞̲͚͕̫̠̎̀̾̌̓̊̚͝͠â̵͇̮͖̜̱͙̗k̸̢̛̥̩͈̤̩͍̱͍͇̆̆̀̎̓͐̊̕ȩ̵̦̙̠̬̔̍́̚s̴̡̬̦̈́̈̄͌̃͠y̶̙͒͐̉̆̔ ̸̙̦̲̃͆̇́́͂͠C̵̨̖̻̯̪͎̀̊̄̏͛͗͝h̵̨̦̫̖͇̮̥̿͊̎̂͝r̴̖̙̤͖̤̻̝̬̗̓̄̓̆̇̈́̇̄͠ḭ̷̧̧͙̲͈̬̦̮̈́̀͗͌̕ͅs̴̯̿t̸̡̡͈̰̮͎̺͌̏ͅḿ̸̢̛̼̼͖̗ã̵̢̢̬͜s̶̡̙̼̥̣̺̻̭̱̈̈́̆̒̒̈́͠ͅ ̷̧̗͌́̐̌̽̅͠B̴̨̡̢̟͕̦̹͉̺̔ͅë̷̻̞͎̬͎̗͋̀͐́̅l̷̛̠̪͕͖̊̾l̶̹̤͊͊s̷̛͉͛͌̐͘̚̚͘ ̷͕̯̲̟̦̥͍̞͑̾̀͆͛͑̂͊͐R̵̮̮͖̥̜̠̖̥̲͇̋́i̵̟͚̭̣̙̫̙̘͍͛̍͝ͅņ̷̩͉̮̭͙̌͆g̵̨̡̹̗̗͍̟̟̩̓̾̂̍̆ ̴̺̥̙͉͉̾̉̽f̴͓̏̿̅̋͛̓̓o̴͈̎̀͒̏̚͠͝r̷̡̬͉͇̞̉̈̀ ̶̡̛̘̭̩͓̟̊̆̓̓̏̇͝͝H̴̢͓̫̰́̈̋E̶̛̛̥̬̯̺͊̏̽̀L̵̟̮̞̫̟͗̑̀͂̽͑̔̐̉̕L̷̛̹̼͎̰͗̾̆͋̊́̆͆"
#	if s.is_subsequence_ofi(diacritics):
#		return "[1860] BPM Extratone Awakesy Christmas Bells Ring for HELL"
#	return s
# ^^ this map is the only reason im doing this ^^
#	this removes all COMBINING UTF8 values to prevent spammed diactritics also known as zalgo text since it lags the maplist
#	i found those values at https://www.utf8-chartable.de/unicode-utf8-table.pl?number=1024&utf8=0x -  starts at U+0300 ends at U+036F
#	print(s)
	var pool:PoolByteArray = s.to_utf8()
#	print(pool)
	var output_bytes: Array = []
	
	# List of UTF-8 byte values to remove
	var byte_values_to_remove = [
		0x80, 0x81, 0x82, 0x83, 0x84, 0x85, 0x86,
		0x87, 0x88, 0x89, 0x8a, 0x8b, 0x8c, 0x8d,
		0x8e, 0x8f, 0x90, 0x91, 0x92, 0x93, 0x94,
		0x95, 0x96, 0x97, 0x98, 0x99, 0x9a, 0x9b,
		0x9c, 0x9d, 0x9e, 0x9f, 0xa0, 0xa1, 0xa2,
		0xa3, 0xa4, 0xa5, 0xa6, 0xa7, 0xa8, 0xa9,
		0xaa, 0xab, 0xac, 0xad, 0xae, 0xaf, 0xb0,
		0xb1, 0xb2, 0xb3, 0xb4, 0xb5, 0xb6, 0xb7,
		0xb8, 0xb9, 0xba, 0xbb, 0xbc, 0xbd, 0xbe,
		0xbf, 0x80, 0x81, 0x82, 0x83, 0x84, 0x85,
		0x86, 0x87, 0x88, 0x89, 0x8a, 0x8b, 0x8c,
		0x8d, 0x8e, 0x8f, 0x90, 0x91, 0x92, 0x93,
		0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9a,
		0x9b, 0x9c, 0x9d, 0x9e, 0x9f, 0xa0, 0xa1
	]
	
#	var prev_byte: int = -1
	var removed:bool = false
	for i in range(pool.size() - 1, -1, -1):
		if removed:
			removed = false
			continue
		var byte_value = pool[i]
		var prev_byte = -1
		if i != 0:
			prev_byte = pool[i - 1]
		
		if byte_value in byte_values_to_remove:
			# If the current byte his preceded by 0xcc or 0xcd, remove it and previous byte
			if prev_byte == 0xcc or prev_byte == 0xcd:
				removed = true
				continue
		output_bytes.append(byte_value)
	
	output_bytes.invert()
	return PoolByteArray(output_bytes).get_string_from_utf8()
	

func make_placeholder() -> ImageTexture:
	var image = Image.new()
	image.create(64,64,false,Image.FORMAT_RGBA8)
	image.fill(Color("#27272a"))
	# a simple music note
	image.fill_rect(Rect2(36,14,4,32),Color("#71717a"))
	image.fill_rect(Rect2(36,14,14,7),Color("#71717a"))
	image.fill_rect(Rect2(24,40,16,11),Color("#71717a"))
	var texture = ImageTexture.new()
	texture.create_from_image(image)
	return texture

func update_covers():
	if thread.is_active():
		if thread.is_alive(): return
		var made = thread.wait_to_finish()
		if made and loading_song: MapDataCache.remember(loading_song,made)
		elif loading_song: failed_covers[loading_song] = true
		loading_song = null
	if !is_visible_in_tree(): return

	var area:Rect2 = get_parent().get_global_rect()
	for btn in btns:
		if !is_instance_valid(btn) or !btn.has_node("Cover"): continue
		var map = btn.get("song")
		if map == null or !map.has_cover or !btn.get_global_rect().intersects(area): continue
		var texture = MapDataCache.thumb(map)
		btn.get_node("Cover").texture = texture if texture else placeholder
		if !texture and loading_song == null and !failed_covers.has(map): loading_song = map

	if loading_song != null:
		thread.start(self,"_load_cover",loading_song)

func _load_cover(map:Song):
	return MapDataCache.make_thumb(map,map == Rhythia.selected_song)

func read_ranked_ids():
	ranked_ids.clear()
	star_values.clear()
	var maps = LocalRatings.load_data().maps
	for id in maps:
		if maps[id].ranked: ranked_ids[id] = true
		star_values[id] = float(maps[id].stars)

# The sort and filter drop-downs go under the search row and replace the side column
func add_filter_bar():
	var registry = get_parent().get_parent()
	var column = registry.get_parent().get_node("Filters")
	# the colored difficulty buttons stay in the column; the rest moves to the bar
	for name in ["Label","Broken","Online","DiffSort","NameSort"]:
		column.get_node(name).visible = false
	var saved = LocalRatings.get_setting("map_sort",{})
	sort_mode = saved.get("mode","category")
	sort_reversed = saved.get("reversed",false)
	ranked_only = Rhythia.last_ranked_only
	show_online_maps = Rhythia.last_search_incl_online
	show_broken_maps = Rhythia.last_search_incl_broken
	read_ranked_ids()
	get_parent().rect_min_size.y = 0 # leave room for the new row
	var bar = preload("res://scripts/ui/menu/MapFilterBar.gd").new()
	registry.add_child_below_node(registry.get_node("T"),bar)
	bar.setup(self)

func set_ranked_only(on:bool):
	ranked_only = on
	Rhythia.last_ranked_only = on
	read_ranked_ids()
	if ready:
		cur_map = 0
		reload_to_current_page()

# Called by the map browser after a download
func refresh_songs():
	songs = Rhythia.registry_song.get_items()
	prepare_songs()
	read_ranked_ids()
	if ready: reload_to_current_page()

# ---- collections ----

const Collections = preload("res://scripts/ui/menu/Collections.gd")
var collection:String = "" # empty shows every map
var collection_ids:Dictionary = {}

func _read_collection(wanted:String):
	var data = Collections.load_all()
	collection = wanted if data.has(wanted) else ""
	collection_ids = {}
	for id in data.get(collection,[]): collection_ids[id] = true

func set_collection(wanted:String):
	_read_collection(wanted)
	LocalRatings.set_setting("collection",collection)
	if ready: reload_to_current_page()
	emit_signal("search_updated")

# Plays the maps on the list one after another, in the order shown
func play_queue():
	var maps:Array = []
	for song in disp:
		if !song.is_online and !song.is_broken: maps.append(song)
	if maps.empty():
		Globals.notify(Globals.NOTIFY_WARN,"There are no playable maps to queue","Collections")
		return
	Rhythia.start_offset = 0
	Rhythia.select_song(maps[0])
	Rhythia.song_queue = maps
	Rhythia.prepare_queue()
	get_viewport().get_node("Menu").black_fade_target = true
	yield(get_tree().create_timer(0.35),"timeout")
	get_tree().change_scene("res://scenes/loaders/songload.tscn")
