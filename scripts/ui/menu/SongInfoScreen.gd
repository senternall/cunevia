extends Control

const LocalRatings = preload("res://scripts/LocalRatings.gd")
const StarRow = preload("res://scripts/ui/menu/StarRow.gd")
var star_row:Control
var requested:Dictionary = {}
const ReplayList = preload("res://scripts/ui/menu/ReplayList.gd")
var replays:Control
var shown_key:Array = [] # map id and whether it was rated, for what is on screen
const LatestTask = preload("res://scripts/ui/menu/LatestTask.gd")
const MapDataCache = preload("res://scripts/content/MapDataCache.gd")
var cover_task:Node
var notes_task:Node

func make_task(callback:String) -> Node:
	var task = LatestTask.new()
	task.connect("done",self,callback)
	add_child(task)
	return task

# Both run on a background thread
func read_cover(map:Song):
	return MapDataCache.make_thumb(map,false)

# Reads a private copy, so the shared map is never touched from the thread
func read_notes_copy(map:Song) -> Array:
	var copy = Song.new()
	match map.songType:
		Globals.MAP_SSPM, Globals.MAP_SSPM2: copy.load_from_sspm(map.filePath)
		Globals.MAP_TXT: copy.setup_from_file(map.initFile,map.musicFile)
		Globals.MAP_RAW: copy.setup_from_data(map.rawData,map.musicFile)
		Globals.MAP_VULNUS: copy.setup_from_vulnus_json(map.filePath,map.musicFile)
		_: return []
	return copy.read_notes()

func on_cover(map:Song,texture:Texture):
	if texture == null: return
	MapDataCache.remember(map,texture)
	if map == Rhythia.selected_song: show_cover(map,texture)

func on_notes(map:Song,notes:Array):
	if notes.empty(): return
	var rater = LocalRatings.new()
	rater.quiet = true
	rater.connect("rated",self,"on_rated")
	add_child(rater)
	rater.rate_unknown(map.id,notes)

func on_rated():
	if Rhythia.selected_song: update_stars(Rhythia.selected_song)

func show_cover(map:Song,texture:Texture):
	for n in difficulty_btns:
		n.get_node("Cover").visible = texture != null
		n.get_node("Name").visible = texture == null
		if texture: n.get_node("Cover").texture = texture
		else: n.get_node("Name").text = map.name

# Ratings and replays wait until the new selection has been drawn
func update_slow_parts(map:Song):
	# Changing a modifier (like Start From) calls this too. Unless the map or its
	# rating changed, just recalculate the stars in place and leave the scores alone.
	var key = [map.id, LocalRatings.load_data().maps.has(map.id)]
	if replays and key == shown_key:
		update_stars(map)
		replays.modulate.a = 1
		return
	if star_row: star_row.visible = false
	if replays: replays.modulate.a = 0 # keeps its space, so nothing jumps
	if is_inside_tree():
		yield(get_tree(),"idle_frame")
		yield(get_tree(),"idle_frame")
	if map != Rhythia.selected_song: return
	update_stars(map)
	update_replays(map)
	replays.modulate.a = 1
	shown_key = key

func update_replays(map:Song):
	if replays == null:
		replays = ReplayList.new()
		# Lives inside the empty bottom spacer. It isn't a Container, so the list
		# never changes the size of anything above it.
		$RS/HSeparator5.modulate = Color.white # hidden in the scene, which would hide the list too
		$RS/HSeparator5.self_modulate.a = 0 # but not its own line, which crosses the list
		$RS/HSeparator5.add_child(replays)
		replays.anchor_right = 1
		replays.anchor_bottom = 1
		replays.margin_bottom = -50 # clear of the version label
		var line = HSeparator.new() # divider above the scores instead
		replays.add_child(line)
		replays.move_child(line,0)
	replays.show_song(map)

func update_stars(map:Song):
	var data_label = $RS/H1/Info/Data
	if star_row == null:
		star_row = StarRow.new()
		$RS/H1/Info.add_child(star_row)
		$RS/H1/Info.move_child(star_row,data_label.get_index() + 1)
	var known = LocalRatings.load_data().maps.get(map.id)
	star_row.visible = known != null
	data_label.visible = known == null
	if known != null:
		var font_owner = $RS/H1/Info/Data/Data
		var stars = float(known.stars) * Globals.speed_multi[Rhythia.mod_speed_level]
		var rp_stars = stars * (1.12 if Rhythia.mod_hardrock else 1.0)
		var suffix = " - %d RP max" % LocalRatings.rp_for(rp_stars,1.0)
		if !known.ranked: suffix += " (unranked)"
		star_row.show_rating(stars,get_time_ms(map.last_ms),font_owner.get_font("font"),suffix)
	if LocalRatings.needs_rating(map.id) and !requested.has(map.id) and !map.is_broken:
		# calculate maps added since the loading screen, once per session
		requested[map.id] = true
		if notes_task == null: notes_task = make_task("on_notes")
		var dropped = notes_task.start(map,self,"read_notes_copy",map)
		if dropped != null and dropped != map: requested.erase(dropped.id)

func comma_sep(number):
	var string = str(number)
	var mod = string.length() % 3
	var res = ""
	
	for i in range(0, string.length()):
		if i != 0 && i % 3 == mod:
			res += ","
		res += string[i]
	
	return res

func get_time_ms(ms:float):
	var s = max(floor(ms / 1000),0)
	var m = floor(s / 60)
	var rs = fmod(s,60)
	return "%d:%02d" % [m,rs]

onready var difficulty_btns:Array = [
	$RS/H1/ButtonDisp/NODIF,
	$RS/H1/ButtonDisp/EASY,
	$RS/H1/ButtonDisp/MEDIUM,
	$RS/H1/ButtonDisp/HARD,
	$RS/H1/ButtonDisp/LOGIC,
	$RS/H1/ButtonDisp/TASUKETE
]

func update(_s=null):
	if !Rhythia.selected_song: return
	$RS.visible = true
	var map:Song = Rhythia.selected_song
#	$Deleted.visible = (map.id == "!DELETED")
	$RS.visible = (map.id != "!DELETED")
	$RS/H2/EndInfo.visible = true
	$RS/H1/Info/Control/Actions.visible = true
#	$Actions.visible = true
	$RS/H1/Info/Id/Id.text = map.id
	$RS/H1/Info/Name/Name.text = map.name
	$RS/H1/Info/SongName/SongName.text = map.song
#	$RS/H1/Info/SongName.visible = map.name != map.song
	$RS/H1/Info/Mapper/Mapper.text = map.creator
	$RS/HMid/Difficulty.text = map.custom_data.get("difficulty_name",
		Globals.difficulty_names.get(map.difficulty,"INVALID DIFFICULTY ID")
	)
	$RS/HMid/Difficulty.modulate = Globals.difficulty_colors.get(map.difficulty,Color("#ffffff"))
	$RS/H1/Info/Data/Data.text = "%s - %s notes" % [get_time_ms(map.last_ms),comma_sep(map.note_count)]
	
	update_slow_parts(map)
	
	$RS/HMid/Difficulty.visible = true
	
	$RS/H1/Info/Mapper.visible = !Rhythia.single_map_mode_txt
	$RS/H1/Info/Id.visible = !Rhythia.single_map_mode_txt
	$RS/H1/Info/SMM.visible = Rhythia.single_map_mode

	#print(map.creator)

	var txt = ""
	if Rhythia.note_hitbox_size == 1.140: txt += tr("Default hitboxes, ")
	else: txt += tr("Hitboxes: %s, ") % Rhythia.note_hitbox_size
	if Rhythia.hitwindow_ms == 55: txt += tr("default hitwindow")
	else: txt += tr("hitwindow: %s ms") % Rhythia.hitwindow_ms
	$RS/HMid/Hitboxes.text = txt

	if map.creator == "DyamoDash":
		$RS/H1/Info/Mapper/Mapper.text = map.creator + " ♡"
		$RS/HMid/Hitboxes.text = txt + "\nHave you seen the Dyamo easter egg?\nHold D Y A when starting the game!"

	
	for i in range(difficulty_btns.size()):
		var n:Panel = difficulty_btns[i]
		n.visible = (map.difficulty == i-1)
		n.get_node("F").visible = Rhythia.is_favorite(map.id)
	
	var art = MapDataCache.thumb(map)
	if art == null and map.has_cover:
		art = map.loaded_cover()
		if art == null:
			if cover_task == null: cover_task = make_task("on_cover")
			cover_task.start(map,self,"read_cover",map)
	show_cover(map,art)
	
	if map.warning != "":
		$RS/H1/Info/Warning.visible = true
		$RS/H1/Info/Warning.text = map.warning
		if map.is_broken:
			$RS/H1/Info/Warning.set("custom_colors/font_color",Color(1,0,0))
#			$Info/Run/Run.disabled = true
#			$Info/Buttons/Control/Favorite.disabled = true
#			$Info/Control/PreviewMusic.disabled = true
		else:
			$RS/H1/Info/Warning/Warning.set("custom_colors/font_color",Color(1,1,0))
#			$Info/Run/Run.disabled = false
#			$Info/Control/Favorite.disabled = false
#			$Info/Control/PreviewMusic.disabled = false
	else: $RS/H1/Info/Warning.visible = false
	$RS/H1/Info/Run.disabled = false
	$RS/H1/Info/Control/Actions.disabled = false
	$RS/H1/Info/Control/PreviewMusic.disabled = false
	
	$Actions/Convert.disabled = (
		$Actions/Convert.debounce or
		Rhythia.selected_song.is_broken or
		Rhythia.selected_song.is_builtin or
		Rhythia.selected_song.converted or
		Rhythia.selected_song.songType == Globals.MAP_SSPM2 or
		Rhythia.selected_song.is_online
	)
	
	$Actions/Convert.visible = (
		!Rhythia.selected_song.is_builtin and
		!Rhythia.selected_song.is_online and
		Rhythia.selected_song.songType != Globals.MAP_SSPM2
	)
	
	$Actions/Difficulty.visible = (
		!Rhythia.selected_song.is_builtin and
		!Rhythia.selected_song.is_online and (
			Rhythia.selected_song.songType == Globals.MAP_SSPM or
			Rhythia.selected_song.songType == Globals.MAP_SSPM2
		)
	)
	
	if Rhythia.selected_song.songType == Globals.MAP_SSPM:
		$Actions/Convert.text = "Upgrade map to SSPM v2"
	else:
		$Actions/Convert.text = "Convert map to .sspm"
	
	# give the containers time to update
	if is_inside_tree():
		yield(get_tree(),"idle_frame")
		yield(get_tree(),"idle_frame")
#		if $RS/H1/Info.rect_size.y > 245:
#			$Actions.rect_position.y = $RS/H1/Info.rect_size.y + 35
#			$RS/H2/EndInfo.rect_position.y = $RS/H1/Info.rect_size.y + 35
#		else:
#			$Actions.rect_position.y = 280
#			$RS/H2/EndInfo.rect_position.y = 280

func return_to_song_select():
	get_viewport().get_node("Menu/Sidebar").press(0,false)

func _ready():
	Rhythia.connect("selected_song_changed",self,"update")
	Rhythia.connect("mods_changed",self,"update")
	Rhythia.connect("favorite_songs_changed",self,"update")
#	$ButtonDisp/Select.connect("pressed",self,"return_to_song_select")
	if Rhythia.selected_song: update()
	else:
		$RS.visible = false
		$RS/H2/EndInfo.visible = false
		$RS/H1/Info/Run.disabled = true
		$RS/H1/Info/Control/Actions.disabled = true
		$RS/H1/Info/Control/PreviewMusic.disabled = true
