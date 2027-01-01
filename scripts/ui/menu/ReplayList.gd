extends VBoxContainer

# Every score of the selected map, highest RP first, each read from its replay file
const LocalRatings = preload("res://scripts/LocalRatings.gd")
const LatestTask = preload("res://scripts/ui/menu/LatestTask.gd")
const BATCH = 10 # files read per thread job
const SORTS = ["Best","Newest","Oldest","Accuracy","Fewest misses"]
const ROW_HEIGHT = 50
const GAP = Vector2(6,4)
const CACHE = {} # path and modified time -> info, kept while the game runs
const MUTED = Color(1,1,1,0.6)
const MONTHS = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"]
const MODS = {
	m_sd = "Sudden death", m_morehp = "Extra energy", m_noregen = "No regen",
	m_mirror_x = "Mirror X", m_mirror_y = "Mirror Y", m_nsight = "Nearsighted",
	m_ghost = "Ghost", m_chaos = "Chaos", m_earthquake = "Earthquake",
	m_flashlight = "Flashlight", m_hardrock = "Hardrock", m_nofail = "No fail",
}

var title:Label
var count:Label
var list:Control
var scroll:ScrollContainer
var starting:bool = false
var reader:Node
# Only the rows on screen exist as nodes; they are reused while scrolling,
# so a map with thousands of scores costs the same as one with ten
var entries:Array = [] # every score, in display order
var shown:Array = [] # the ones the two toggles let through
var empty_label:Label
var by_path:Dictionary = {}
var pool:Array = []
var drawn:Array = [] # what the rows on screen were last drawn for
var dirty:bool = true
var unread:int = 0
var current:Song
var stars:float = 0 # 0 when the map has no rating
var generation:int = 0
var to_read:Array = []
var fonts:Dictionary = {}

func _ready():
	add_to_group("wheel_area") # the map list ignores the wheel over this
	add_constant_override("separation",6)
	var header = HBoxContainer.new()
	add_child(header)
	title = _label(header,18,Color.white)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	count = _label(header,13,MUTED)
	var filters = HBoxContainer.new()
	add_child(filters)
	_toggle(filters,"Show failed",Rhythia.show_failed_runs,"_set_show_failed")
	_toggle(filters,"Show practice",Rhythia.show_practice_runs,"_set_show_practice")
	var gap = Control.new()
	gap.mouse_filter = MOUSE_FILTER_IGNORE
	gap.size_flags_horizontal = SIZE_EXPAND_FILL
	filters.add_child(gap)
	var sorter = OptionButton.new()
	for option in SORTS: sorter.add_item("Sort: " + option.to_lower())
	sorter.add_font_override("font",_font(13))
	sorter.focus_mode = FOCUS_NONE
	sorter.select(Rhythia.score_sort)
	sorter.connect("item_selected",self,"_set_sort")
	filters.add_child(sorter)
	scroll = ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.scroll_horizontal_enabled = false
	add_child(scroll)
	list = Control.new()
	list.mouse_filter = MOUSE_FILTER_PASS
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(list)
	reader = LatestTask.new()
	reader.connect("done",self,"_on_read")
	add_child(reader)
	set_process(false)

func _font(size:int) -> DynamicFont:
	if !fonts.has(size):
		var font = DynamicFont.new()
		font.font_data = load("res://assets/font/Lato/Lato-Regular.ttf")
		font.add_fallback(load("res://assets/font/Noto_Sans_JP/NotoSansJP-Medium.otf"))
		font.size = size
		font.use_filter = true
		fonts[size] = font
	return fonts[size]

func _label(parent:Node,size:int,color:Color) -> Label:
	var label = Label.new()
	label.add_font_override("font",_font(size))
	label.add_color_override("font_color",color)
	label.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label

func _toggle(parent:Node,text:String,on:bool,method:String):
	var toggle = CheckBox.new()
	toggle.text = text
	toggle.add_font_override("font",_font(13))
	toggle.focus_mode = FOCUS_NONE
	toggle.pressed = on
	toggle.connect("toggled",self,method)
	parent.add_child(toggle)

func _box(fill:Color,border:Color) -> StyleBoxFlat:
	var box = StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(1)
	box.set_corner_radius_all(6)
	return box

# Replay files are named <map id>.<year-month-day_hour-minute-second>.sspre
func _find(id:String) -> Array:
	var found:Array = []
	var dir = Directory.new()
	var folder = Globals.p("user://replays")
	if dir.open(folder) != OK: return found
	dir.list_dir_begin(true)
	var name = dir.get_next()
	while name != "":
		var extension = name.get_extension()
		var base = name.get_basename()
		if (extension == "sspr" or extension == "sspre") and (base == id or base.begins_with(id + ".")):
			var path = folder.plus_file(name)
			found.append({path = path, time = _time(base,path)})
		name = dir.get_next()
	dir.list_dir_end()
	found.sort_custom(self,"_newest")
	return found

# Local time from the file name, or from the file itself for renamed replays
func _time(base:String,path:String) -> int:
	var parts = base.get_extension().replace("_","-").split("-")
	if parts.size() == 6:
		return OS.get_unix_time_from_datetime({
			year = int(parts[0]), month = int(parts[1]), day = int(parts[2]),
			hour = int(parts[3]), minute = int(parts[4]), second = int(parts[5])
		})
	return File.new().get_modified_time(path) + OS.get_time_zone_info().bias * 60

func _newest(a,b): return a.time > b.time

func _when(time:int) -> String:
	var date = OS.get_datetime_from_unix_time(time)
	var today = OS.get_unix_time_from_datetime(OS.get_datetime()) / 86400
	var clock = "%02d:%02d" % [date.hour,date.minute]
	if time / 86400 == today: return "Today " + clock
	if time / 86400 == today - 1: return "Yesterday " + clock
	return "%d %s %d, %s" % [date.day,MONTHS[date.month - 1],date.year,clock]

var note_times = null # of the shown map, read when first needed

func show_song(song:Song):
	if is_instance_valid(empty_label): empty_label.queue_free()
	for row in pool: row.button.visible = false
	entries = []
	shown = []
	by_path.clear()
	list.rect_min_size.y = 0
	scroll.scroll_vertical = 0
	dirty = true
	reader.cancel()
	current = song
	note_times = null
	var known = LocalRatings.load_data().maps.get(song.id)
	stars = 0.0 if known == null else float(known.stars)
	generation += 1
	to_read = []
	set_process(false)
	title.text = "Scores"
	count.text = "Loading..."
	reader.start(["find",generation],self,"_find",song.id)

func _set_show_failed(on:bool):
	Rhythia.show_failed_runs = on
	_refresh()

func _set_show_practice(on:bool):
	Rhythia.show_practice_runs = on
	_refresh()

func _set_sort(index:int):
	Rhythia.score_sort = index
	_sort()
	_refresh()

func _refresh():
	scroll.scroll_vertical = 0
	if !entries.empty(): _filter()

func _allowed(entry:Dictionary) -> bool:
	if Rhythia.show_failed_runs and Rhythia.show_practice_runs: return true
	if !entry.has("view"): return false # not read yet, so its kind is unknown
	if !Rhythia.show_failed_runs and entry.get("failed",false): return false
	return Rhythia.show_practice_runs or !entry.get("practice",false)

func _filter():
	shown = []
	for entry in entries:
		if _allowed(entry): shown.append(entry)
	var total = entries.size()
	var noun = "play" if total == 1 else "plays"
	if shown.size() == total: count.text = "%d %s" % [total,noun]
	else: count.text = "%d of %d %s" % [shown.size(),total,noun]
	list.rect_min_size.y = max(int((shown.size() + 1) / 2) * (ROW_HEIGHT + GAP.y) - GAP.y,0)
	if is_instance_valid(empty_label): empty_label.queue_free()
	if shown.empty():
		empty_label = _label(list,14,MUTED)
		empty_label.text = "Loading..." if unread > 0 else "No scores match these filters."
		list.rect_min_size.y = 30
	dirty = true

func _on_found(replays:Array):
	if replays.empty():
		count.text = ""
		empty_label = _label(list,14,MUTED)
		empty_label.text = "No scores yet. Play this map to record one."
		list.rect_min_size.y = 30
		return
	entries = replays
	for entry in entries: by_path[entry.path] = entry
	to_read = entries.duplicate()
	unread = entries.size()
	_filter()
	set_process(true)
	_read_next()

# Draws whichever scores are scrolled into view
func _process(_delta):
	var step = ROW_HEIGHT + GAP.y
	var first = int(scroll.scroll_vertical / step) * 2
	var wanted = (int(scroll.rect_size.y / step) + 2) * 2
	var state = [first,wanted,list.rect_size.x]
	if !dirty and state == drawn: return
	dirty = false
	drawn = state
	while pool.size() < wanted: pool.append(_row(pool.size()))
	var width = (list.rect_size.x - GAP.x) / 2
	for slot in range(pool.size()):
		var row = pool[slot]
		var index = first + slot
		row.button.visible = slot < wanted and index < shown.size()
		if !row.button.visible: continue
		row.button.rect_position = Vector2((index % 2) * (width + GAP.x),(index / 2) * step)
		row.button.rect_size = Vector2(width,ROW_HEIGHT)
		_show(row,shown[index])

func _read_next():
	if to_read.empty(): return
	var batch = to_read.slice(0,int(min(BATCH,to_read.size())) - 1)
	for i in range(batch.size()): to_read.pop_front()
	reader.start(["read",generation],self,"_read_all",[batch,current.note_count,CACHE.duplicate()])

func _row(slot:int) -> Dictionary:
	var button = Button.new()
	button.mouse_filter = MOUSE_FILTER_PASS
	button.add_stylebox_override("normal",_box(Color(0,0,0,0.35),Color(1,1,1,0.08)))
	button.add_stylebox_override("hover",_box(Color(1,1,1,0.1),Color("#6ff1ff")))
	button.add_stylebox_override("pressed",_box(Color(1,1,1,0.18),Color("#6ff1ff")))
	button.add_stylebox_override("disabled",_box(Color(0,0,0,0.35),Color(1,1,1,0.08)))
	button.add_stylebox_override("focus",StyleBoxEmpty.new())
	button.connect("pressed",self,"_pressed",[slot])
	list.add_child(button)
	var line = HBoxContainer.new()
	line.mouse_filter = MOUSE_FILTER_IGNORE
	line.add_constant_override("separation",4)
	button.add_child(line)
	line.set_anchors_and_margins_preset(PRESET_WIDE)
	line.margin_left = 6
	line.margin_right = -8
	var grade = _label(line,26,MUTED)
	grade.rect_min_size.x = 28
	grade.align = Label.ALIGN_CENTER
	var middle = VBoxContainer.new()
	middle.mouse_filter = MOUSE_FILTER_IGNORE
	middle.size_flags_horizontal = SIZE_EXPAND_FILL
	middle.alignment = BoxContainer.ALIGN_CENTER
	middle.add_constant_override("separation",0)
	line.add_child(middle)
	var main = _label(middle,15,Color.white)
	var sub = _label(middle,11,MUTED)
	for label in [main,sub]:
		label.clip_text = true
		label.size_flags_horizontal = SIZE_EXPAND_FILL
	var result = _label(line,11,MUTED)
	result.align = Label.ALIGN_RIGHT
	return {button = button, grade = grade, main = main, sub = sub, result = result, path = ""}

func _pressed(slot:int):
	_play(pool[slot].path)

func _show(row:Dictionary,entry:Dictionary):
	var view:Dictionary = entry.get("view",{})
	row.path = entry.path
	row.button.disabled = view.get("broken",false)
	row.button.hint_tooltip = view.get("tip","Watch this replay")
	row.grade.text = view.get("grade","-")
	row.grade.add_color_override("font_color",view.get("grade_color",MUTED))
	row.main.text = view.get("main","Reading...")
	row.sub.text = view.get("sub",_when(entry.time))
	row.result.text = view.get("result","")
	row.result.add_color_override("font_color",view.get("result_color",MUTED))

# Runs on a background thread
func _read_all(job:Array) -> Dictionary:
	var out = {}
	var file = File.new()
	for replay in job[0]:
		var key = "%s|%d" % [replay.path,file.get_modified_time(replay.path)]
		var info = job[2].get(key)
		if info == null: info = _read(replay.path)
		info.key = key
		info.note_count = job[1]
		out[replay.path] = [replay,info]
	return out

# Same layout Replay.read_data() reads, keeping only what a score row needs
func _read(path:String) -> Dictionary:
	var info = {ok = false}
	var file = File.new()
	if file.open(path,File.READ) != OK: return info
	if file.get_buffer(4) != Replay.file_sig: return info
	var sv = file.get_16()
	if sv == 0 or sv > Replay.current_sv: return info
	file.get_64()
	if sv >= 4: file.get_line() # hardware id
	file.get_line() # replay id
	info.state = file.get_line()
	if sv >= 3: file.seek(file.get_position() + 7 * 4 + 1 + 4)
	file.get_8()
	info.end_ms = file.get_32()
	if file.get_32() == 0: return info # recording never finished
	var results = {}
	info.pauses = 0
	info.gave_up = false
	info.triggers = [] # [real time, kind], needed to work out map time
	# the score is counted the way Game.count_hit() does it
	var points = _hit_points(info.state)
	var combo_level = 1
	var progress = 0
	info.score = 0
	while file.get_position() < file.get_len():
		var kind = file.get_8()
		if kind == Globals.RS_END:
			info.ok = true
			break
		elif kind == Globals.RS_CURSOR: file.seek(file.get_position() + 12)
		elif kind == Globals.RS_HIT:
			results[file.get_32()] = true
			info.score += points * combo_level
			if combo_level != 8:
				progress += 1
				if progress == 10:
					progress = 0
					combo_level += 1
		elif kind == Globals.RS_MISS:
			results[file.get_32()] = false
			progress = 0
			if combo_level != 1: combo_level -= 1
		elif kind in [Globals.RS_PAUSE,Globals.RS_START_UNPAUSE,Globals.RS_CANCEL_UNPAUSE,
				Globals.RS_FINISH_UNPAUSE,Globals.RS_SKIP,Globals.RS_GIVEUP]:
			info.triggers.append([file.get_32(),kind])
			if kind == Globals.RS_PAUSE:
				info.pauses += 1
				combo_level = 1
				progress = 0
			if kind == Globals.RS_GIVEUP: info.gave_up = true
		else: break
	info.judged = results.size()
	info.hits = results.values().count(true)
	return info

func _speed(state:String) -> float:
	var speeds = {"s:---": Globals.SPEED_MMM, "s:--": Globals.SPEED_MM, "s:-": Globals.SPEED_M,
		"s:+": Globals.SPEED_P, "s:++": Globals.SPEED_PP, "s:+++": Globals.SPEED_PPP, "s:++++": Globals.SPEED_PPPP}
	var speed:float = 1.0
	for part in state.split(";",false):
		if part.begins_with("s:c"): speed = float(part.substr(3))
		elif speeds.has(part): speed = Globals.speed_multi[speeds[part]]
	return speed

# Points for one hit before the combo multiplier, as in Game.get_point_amt()
func _hit_points(state:String) -> int:
	var hitbox:float = 1.14
	for part in state.split(";",false):
		if part.begins_with("hbox:"): hitbox = float(part.substr(5))
	var speed_bonus = clamp((_speed(state) - 1) * 1.5 + 1, 0, 1.9)
	var hitbox_bonus = clamp(abs((hitbox - 1.14 - 1.14) / 1.14), 0, 1)
	var window_bonus = clamp(abs((hitbox - 55 - 55) / 55), 0, 1)
	return int(floor(50 * speed_bonus * min(hitbox_bonus,window_bonus) + 0.5))

# The replay stores real time. Walks its skips and pauses, as
# NoteManager.replay_state_at() does, to find where in the song it ended.
func _map_time(info:Dictionary) -> float:
	if note_times == null:
		note_times = []
		for note in current.read_notes(): note_times.append(float(note[2]))
	var speed = _speed(info.state)
	var start:float = 0
	for part in info.state.split(";",false):
		if part.begins_with("so:"): start = float(part.substr(3))
	var ms:float = start - 3000 * speed
	var rms:float = 0
	var playing = true
	var pause_ms:float = 0
	var next = 0 # first note after ms
	for trigger in info.triggers:
		if trigger[0] > info.end_ms: break
		if playing: ms += (trigger[0] - rms) * speed
		rms = trigger[0]
		match int(trigger[1]):
			Globals.RS_PAUSE:
				playing = false
				pause_ms = ms
			Globals.RS_START_UNPAUSE:
				playing = true
				ms = pause_ms - 750 * speed
			Globals.RS_CANCEL_UNPAUSE:
				playing = false
				ms = pause_ms
			Globals.RS_SKIP:
				while next < note_times.size() and note_times[next] <= ms: next += 1
				if next < note_times.size(): ms = note_times[next] - 1000 - 1000 * speed
	if playing: ms += (info.end_ms - rms) * speed
	if !note_times.empty(): ms = min(ms,note_times.back())
	return max(ms,0.0)

func _mods(state:String) -> String:
	var names = PoolStringArray()
	for part in state.split(";",false):
		if part.begins_with("s:c"): names.append("Speed %d%%" % round(float(part.substr(3)) * 100))
		elif part.begins_with("s:") and part != "s:=": names.append("Speed" + part.substr(2))
		elif MODS.has(part) and !(MODS[part] in names): names.append(MODS[part])
	return names.join(", ")

func _grade(acc:float) -> Array:
	if acc >= 1: return ["SS",Color("#d9b3ff")]
	if acc >= 0.98: return ["S",Color("#91fffa")]
	if acc >= 0.95: return ["A",Color("#91ff92")]
	if acc >= 0.90: return ["B",Color("#e7ffc0")]
	if acc >= 0.85: return ["C",Color("#fcf7b3")]
	if acc >= 0.80: return ["D",Color("#fcd0b3")]
	return ["F",Color("#ff8282")]

func _on_read(job:Array,result):
	if job[1] != generation: return
	if job[0] == "find":
		_on_found(result)
		return
	for path in result:
		var info:Dictionary = result[path][1]
		CACHE[info.key] = info
		if by_path.has(path): _fill(by_path[path],info)
	unread -= result.size()
	_read_next()
	_sort()
	_filter()

# Once every file is read, in the chosen order; ties go newest first
func _sort():
	if unread > 0: return
	entries.sort_custom(self,"_better")
	dirty = true

func _better(a,b):
	match Rhythia.score_sort:
		0: # most RP, then passes, then accuracy
			for i in range(3):
				if a.rank[i] != b.rank[i]: return a.rank[i] > b.rank[i]
		2: return a.time < b.time
		3:
			if a.rank[2] != b.rank[2]: return a.rank[2] > b.rank[2]
		4:
			var x = a.get("misses",INF) # unscored replays go last
			var y = b.get("misses",INF)
			if x != y: return x < y
	return a.time > b.time

# What this run earned, by the same rules as Game.award_local_rp()
func _rp(info:Dictionary,acc:float,passed:bool) -> int:
	if !passed or info.pauses > 0 or stars <= 0 or "so:" in info.state: return 0
	var mult:float = _speed(info.state)
	var parts = info.state.split(";",false)
	if "m_hardrock" in parts: mult *= 1.12
	if "m_nofail" in parts: mult *= pow(0.95,info.judged - info.hits)
	return LocalRatings.rp_for(stars * mult,acc)

func _fill(entry:Dictionary,info:Dictionary):
	var view = {sub = _when(entry.time)}
	entry.view = view
	if !info.ok:
		view.main = "Unreadable replay"
		view.broken = true
		entry.rank = [-1,0,0.0]
		return
	var mods = _mods(info.state)
	if mods != "": view.sub += ", " + mods
	view.tip = "Watch this replay\n%s\n%s\nPauses: %d" % [
		_when(entry.time),mods if mods != "" else "No mods",info.pauses]
	if info.judged == 0: # very old replays have no note results
		view.main = "Score not saved"
		entry.rank = [0,0,-1.0]
		return
	var acc = float(info.hits) / info.judged
	var misses = info.judged - info.hits
	var grade = _grade(acc)
	view.grade = grade[0]
	view.grade_color = grade[1]
	view.main = "%.2f%%, %d %s" % [acc * 100,misses,"miss" if misses == 1 else "misses"]
	entry.misses = misses
	var passed = !info.gave_up and info.judged >= info.note_count
	entry.practice = "so:" in info.state # started part way through
	entry.failed = !entry.practice and !passed
	view.sub = "Score %s, %s" % [Globals.comma_sep(info.score),view.sub]
	var at = ""
	if info.gave_up or !passed:
		var seconds = int(_map_time(info) / 1000)
		at = "%d:%02d" % [seconds / 60,seconds % 60]
	var result = "Passed"
	if info.gave_up: result = "Gave up\nat " + at
	elif "so:" in info.state: result = "Practice"
	elif !passed: result = "Failed\nat " + at
	elif misses == 0: result = "Full\ncombo"
	var rp = _rp(info,acc,passed)
	entry.rank = [rp,int(passed),acc]
	if rp > 0: view.main = "%d RP, %s" % [rp,view.main]
	view.result = result
	view.result_color = Color("#6ff1ff") if passed else Color("#ea4aca")

func _play(path:String):
	if starting: return
	starting = true
	Rhythia.replay = Replay.new()
	Rhythia.replaying = true
	Rhythia.replay_path = path
	get_tree().root.get_node("Menu").black_fade_target = true
	yield(get_tree().create_timer(0.35),"timeout")
	get_tree().change_scene("res://scenes/loaders/songload.tscn")
