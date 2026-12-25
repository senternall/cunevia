extends VBoxContainer

# Every score of the selected map, highest RP first, each read from its replay file
const LocalRatings = preload("res://scripts/LocalRatings.gd")
const LatestTask = preload("res://scripts/ui/menu/LatestTask.gd")
const BATCH = 10 # rows built per frame and files read per thread job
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
var list:GridContainer
var starting:bool = false
var reader:Node
var rows:Dictionary = {} # path -> row
var cache:Dictionary = {} # path and modified time -> info
var current:Song
var stars:float = 0 # 0 when the map has no rating
var generation:int = 0
var to_build:Array = []
var to_read:Array = []
var fonts:Dictionary = {}

func _ready():
	add_constant_override("separation",6)
	var header = HBoxContainer.new()
	add_child(header)
	title = _label(header,18,Color.white)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	count = _label(header,13,MUTED)
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = SIZE_EXPAND_FILL
	scroll.scroll_horizontal_enabled = false
	add_child(scroll)
	list = GridContainer.new()
	list.columns = 2
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.add_constant_override("hseparation",6)
	list.add_constant_override("vseparation",4)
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

func show_song(song:Song):
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	rows.clear()
	reader.cancel()
	current = song
	var known = LocalRatings.load_data().maps.get(song.id)
	stars = 0.0 if known == null else float(known.stars)
	generation += 1
	to_build = []
	to_read = []
	set_process(false)
	title.text = "Scores"
	count.text = "Loading..."
	reader.start(["find",generation],self,"_find",song.id)

func _on_found(replays:Array):
	count.text = "" if replays.empty() else "%d %s" % [replays.size(),"play" if replays.size() == 1 else "plays"]
	if replays.empty():
		var empty = _label(list,14,MUTED)
		empty.text = "No scores yet. Play this map to record one."
		empty.size_flags_horizontal = SIZE_EXPAND_FILL
		return
	to_build = replays
	to_read = replays.duplicate()
	set_process(true)
	_read_next()

func _process(_delta):
	for i in range(min(BATCH,to_build.size())):
		var replay = to_build.pop_front()
		rows[replay.path] = _row(replay)
		# the file may have been read before its row existed
		if replay.has("info"): _fill(rows[replay.path],replay.info)
	if to_build.empty():
		set_process(false)
		_sort()

func _read_next():
	if to_read.empty(): return
	var batch = to_read.slice(0,int(min(BATCH,to_read.size())) - 1)
	for i in range(batch.size()): to_read.pop_front()
	reader.start(["read",generation],self,"_read_all",[batch,current.note_count,cache.duplicate()])

func _row(replay:Dictionary) -> Dictionary:
	var button = Button.new()
	button.rect_min_size.y = 50
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.mouse_filter = MOUSE_FILTER_PASS
	button.hint_tooltip = "Watch this replay"
	button.add_stylebox_override("normal",_box(Color(0,0,0,0.35),Color(1,1,1,0.08)))
	button.add_stylebox_override("hover",_box(Color(1,1,1,0.1),Color("#6ff1ff")))
	button.add_stylebox_override("pressed",_box(Color(1,1,1,0.18),Color("#6ff1ff")))
	button.add_stylebox_override("focus",_box(Color(0,0,0,0),Color("#6ff1ff")))
	button.connect("pressed",self,"_play",[replay.path])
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
	grade.text = "-"
	var middle = VBoxContainer.new()
	middle.mouse_filter = MOUSE_FILTER_IGNORE
	middle.size_flags_horizontal = SIZE_EXPAND_FILL
	middle.alignment = BoxContainer.ALIGN_CENTER
	middle.add_constant_override("separation",0)
	line.add_child(middle)
	var main = _label(middle,15,Color.white)
	main.text = "Reading..."
	var sub = _label(middle,11,MUTED)
	sub.text = _when(replay.time)
	for label in [main,sub]:
		label.clip_text = true
		label.size_flags_horizontal = SIZE_EXPAND_FILL
	var result = _label(line,11,MUTED)
	result.align = Label.ALIGN_RIGHT
	return {button = button, grade = grade, main = main, sub = sub, result = result, time = replay.time}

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
	while file.get_position() < file.get_len():
		var kind = file.get_8()
		if kind == Globals.RS_END:
			info.ok = true
			break
		elif kind == Globals.RS_CURSOR: file.seek(file.get_position() + 12)
		elif kind == Globals.RS_HIT: results[file.get_32()] = true
		elif kind == Globals.RS_MISS: results[file.get_32()] = false
		elif kind in [Globals.RS_PAUSE,Globals.RS_START_UNPAUSE,Globals.RS_CANCEL_UNPAUSE,
				Globals.RS_FINISH_UNPAUSE,Globals.RS_SKIP,Globals.RS_GIVEUP]:
			file.get_32()
			if kind == Globals.RS_PAUSE: info.pauses += 1
			if kind == Globals.RS_GIVEUP: info.gave_up = true
		else: break
	info.judged = results.size()
	info.hits = results.values().count(true)
	return info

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
		cache[info.key] = info
		if rows.has(path): _fill(rows[path],info)
		else: result[path][0].info = info
	_read_next()
	_sort()

# Once every row is filled: most RP first, then passes, accuracy and date
func _sort():
	if !to_build.empty() or !to_read.empty(): return
	var order = rows.values()
	for row in order:
		if !row.has("rank"): return
	order.sort_custom(self,"_better")
	for i in range(order.size()):
		list.move_child(order[i].button,i)

func _better(a,b):
	for i in range(3):
		if a.rank[i] != b.rank[i]: return a.rank[i] > b.rank[i]
	return a.time > b.time

# What this run earned, by the same rules as Game.award_local_rp()
func _rp(info:Dictionary,acc:float,passed:bool) -> int:
	if !passed or info.pauses > 0 or stars <= 0 or "so:" in info.state: return 0
	var mult:float = 1.0
	var speeds = {"s:---": Globals.SPEED_MMM, "s:--": Globals.SPEED_MM, "s:-": Globals.SPEED_M,
		"s:+": Globals.SPEED_P, "s:++": Globals.SPEED_PP, "s:+++": Globals.SPEED_PPP, "s:++++": Globals.SPEED_PPPP}
	var parts = info.state.split(";",false)
	for part in parts:
		if part.begins_with("s:c"): mult = float(part.substr(3))
		elif speeds.has(part): mult = Globals.speed_multi[speeds[part]]
	if "m_hardrock" in parts: mult *= 1.12
	if "m_nofail" in parts: mult *= pow(0.95,info.judged - info.hits)
	return LocalRatings.rp_for(stars * mult,acc)

func _fill(row:Dictionary,info:Dictionary):
	if !info.ok:
		row.main.text = "Unreadable replay"
		row.button.disabled = true
		row.rank = [-1,0,0.0]
		return
	var seconds = int(info.end_ms / 1000)
	var at = "%d:%02d" % [seconds / 60,seconds % 60]
	var mods = _mods(info.state)
	if mods != "": row.sub.text += ", " + mods
	row.button.hint_tooltip = "Watch this replay\n%s\n%s\nPauses: %d" % [
		_when(row.time),mods if mods != "" else "No mods",info.pauses]
	if info.judged == 0: # very old replays have no note results
		row.main.text = "Score not saved"
		row.rank = [0,0,-1.0]
		return
	var acc = float(info.hits) / info.judged
	var misses = info.judged - info.hits
	var grade = _grade(acc)
	row.grade.text = grade[0]
	row.grade.add_color_override("font_color",grade[1])
	row.main.text = "%.2f%%, %d %s" % [acc * 100,misses,"miss" if misses == 1 else "misses"]
	var passed = !info.gave_up and info.judged >= info.note_count
	var result = "Passed"
	if info.gave_up: result = "Gave up\nat " + at
	elif "so:" in info.state: result = "Practice"
	elif !passed: result = "Failed\nat " + at
	elif misses == 0: result = "Full\ncombo"
	var rp = _rp(info,acc,passed)
	row.rank = [rp,int(passed),acc]
	if rp > 0: row.main.text = "%d RP, %s" % [rp,row.main.text]
	row.result.text = result
	row.result.add_color_override("font_color",Color("#6ff1ff") if passed else Color("#ea4aca"))

func _play(path:String):
	if starting: return
	starting = true
	Rhythia.replay = Replay.new()
	Rhythia.replaying = true
	Rhythia.replay_path = path
	get_tree().root.get_node("Menu").black_fade_target = true
	yield(get_tree().create_timer(0.35),"timeout")
	get_tree().change_scene("res://scenes/loaders/songload.tscn")
