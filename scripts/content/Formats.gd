extends Reference
# Readers for Rhythia's other file formats: .rhm / .phxm maps and .rhr / .phxr replays.
# Replays come out as cursor samples in "client space" (origin at the grid centre, y up).

const RHR_NEGATE_Y = 20260118
const RHR_EXTENDED = 20260125
const RHR_FAIL_TIME = 20260222
const RHR_INT32_TIME = 20260510
const RHR_BEATMAP_HASH = 20260517
const RHR_PITCH_LOCK = 20260803

# Bounds-checked little-endian reader. `ok` turns false on a short file.
class Reader:
	var s:StreamPeerBuffer = StreamPeerBuffer.new()
	var ok:bool = true
	func _init(bytes:PoolByteArray):
		s.data_array = bytes
	func left() -> int:
		return s.get_size() - s.get_position()
	func _has(n:int) -> bool:
		if n < 0 or n > left(): ok = false
		return ok
	func u8() -> int: return s.get_u8() if _has(1) else 0
	func i32() -> int: return s.get_32() if _has(4) else 0
	func u32() -> int: return s.get_u32() if _has(4) else 0
	func i64() -> int: return s.get_64() if _has(8) else 0
	func f32() -> float: return s.get_float() if _has(4) else 0.0
	func f64() -> float: return s.get_double() if _has(8) else 0.0
	func bytes(n:int) -> PoolByteArray:
		if n == 0 or !_has(n): return PoolByteArray()
		return s.get_data(n)[1]
	func net_string() -> String: # .NET BinaryWriter: 7-bit encoded byte length
		var length = 0
		var shift = 0
		while ok and shift < 35:
			var b = u8()
			length |= (b & 0x7f) << shift
			if b & 0x80 == 0: break
			shift += 7
		return bytes(length).get_string_from_utf8()
	func phx_string() -> String: # length is a count of UTF-16 units, not bytes
		var units = u32()
		var out = PoolByteArray()
		var seen = 0
		while ok and seen < units:
			var lead = u8()
			var more = 0
			if lead >= 0xf0: more = 3
			elif lead >= 0xe0: more = 2
			elif lead >= 0xc0: more = 1
			out.append(lead)
			out.append_array(bytes(more))
			seen += 2 if more == 3 else 1
		return out.get_string_from_utf8()

static func read_file(path:String) -> PoolByteArray:
	var file = File.new()
	if file.open(path,File.READ) != OK: return PoolByteArray()
	var data = file.get_buffer(file.get_len())
	file.close()
	return data

# ---- replays ----

# Returns {} if the file isn't a readable .rhr or .phxr
static func parse_replay(path:String) -> Dictionary:
	var data = read_file(path)
	if data.size() < 40: return {}
	var r = Reader.new(data)
	if data.subarray(0,3).get_string_from_ascii() == "phxr":
		return _parse_phxr(r)
	return _parse_rhr(r)

static func _parse_rhr(r:Reader) -> Dictionary:
	var out = {kind="rhr", mods=[], speed=1.0, spin=false, failed=false, fail_time=-1, frames=[], hit_times=[]}
	var version = r.i32()
	if version < 20250000 or version > 21000000: return {}
	r.i64() # timestamp
	out.player = r.net_string()
	out.legacy_id = r.net_string()
	out.map_id = r.i32()
	out.start_ms = r.i32()
	r.net_string() # mode
	if version >= RHR_EXTENDED:
		out.failed = r.u8() == 0
		var mods = parse_json(r.net_string())
		if mods is Array: out.mods = mods
		out.spin = r.u8() != 0
		var speed = r.f32()
		if speed > 0 and speed < 100: out.speed = speed
		r.i64() # score
	r.f32() # accuracy
	out.hits = r.i32()
	out.misses = r.i32()
	r.f32() # points
	if version >= RHR_FAIL_TIME: out.fail_time = r.i32()
	if version >= RHR_BEATMAP_HASH: r.net_string()
	if version >= RHR_PITCH_LOCK: r.u8()
	var count = r.i32()
	if !r.ok or count < 0 or count > r.left() / 17: return {}
	for _i in range(count):
		var ms:float = r.i32() if version >= RHR_INT32_TIME else r.f32()
		var x = r.f32()
		var y = r.f32()
		if version < RHR_NEGATE_Y: y = -y
		r.f32() # health
		if r.u8() != 0: out.hit_times.append(ms)
		out.frames.append(Vector3(x,y,ms))
	return out if r.ok else {}

static func _parse_phxr(r:Reader) -> Dictionary:
	var out = {kind="phxr", map_id=0, frames=[], results=[]}
	r.bytes(4)
	if r.u8() != 1: return {}
	out.speed = r.f64()
	out.start_ms = r.f64()
	var ar = r.f64()
	var distance = r.f64()
	r.f64() # fade in
	r.u8() # fade out
	r.u8() # pushback
	out.parallax = r.f64()
	out.fov = r.f64()
	r.f64() # note size
	r.f64() # sensitivity
	out.approach_rate = ar
	out.spawn_distance = distance
	out.failed = r.u8() == 2
	out.mods = Array(r.phx_string().split("_",false))
	out.spin = "Spin" in out.mods
	out.legacy_id = r.phx_string()
	r.i64() # map note count
	out.player = r.phx_string()
	var count = r.i64()
	if !r.ok or count < 0 or count > r.left() / 12: return {}
	for _i in range(count):
		var ms = r.f32()
		var x = r.f32()
		var y = r.f32()
		out.frames.append(Vector3(x,y,ms))
	out.first_note = r.i64()
	var judged = r.i64()
	if !r.ok or judged < 0 or judged > r.left(): return {}
	for _i in range(judged):
		out.results.append(r.u8() != 255)
	out.fail_time = -1
	return out if r.ok else {}

# .rhr only flags the frames where something was hit, so work out which note each was.
# notes: [[x,y,ms]] in map space (0..2, row 0 at the top), sorted by time.
static func match_hits(notes:Array, replay:Dictionary, covered_only:bool=false) -> Dictionary:
	var mods = replay.mods
	var flip_x = "mod_mirror" in mods or "mod_double_mirror" in mods
	var flip_y = "mod_mirror_y" in mods or "mod_double_mirror" in mods
	var scale = 1.15 if "mod_hardrock" in mods else 1.0
	var window = 80.0 * max(replay.speed,1.0)
	var results:Dictionary = {}
	var cursor:Dictionary = {}
	for f in replay.frames: cursor[f.z] = Vector2(f.x,f.y)
	var first = 0
	var leftover:Array = []
	for t in replay.hit_times:
		while first < notes.size() and notes[first][2] < t - window: first += 1
		var pick = -1
		var i = first
		while i < notes.size() and notes[i][2] <= t + 8:
			if !results.has(i):
				var pos = Vector2(notes[i][0] - 1,1 - notes[i][1]) * scale
				if flip_x: pos.x = -pos.x
				if flip_y: pos.y = -pos.y
				var off = cursor[t] - pos
				if max(abs(off.x),abs(off.y)) <= 0.62:
					pick = i
					break
				if pick == -1 and !covered_only: pick = i
			i += 1
		if pick != -1: results[pick] = true
		leftover.append(t)
	# one flagged frame can stand for several notes hit at once
	var missing = int(replay.hits) - results.size()
	for t in leftover:
		if missing <= 0: break
		for i in range(notes.size()):
			if notes[i][2] > t + 8: break
			if notes[i][2] >= t - window and !results.has(i):
				results[i] = true
				missing -= 1
				break
	return results

# Frame times live in Vector3s, so lookup keys must be rounded the same way
static func _f32(value:float) -> float:
	return Vector3(value,0,0).x

# Some speed-mod .rhr files store real time instead of song time. Only the right
# one puts the flagged hits on top of the map's notes, so try both.
static func fix_timebase(notes:Array,replay:Dictionary):
	var speed:float = replay.speed
	if abs(speed - 1.0) < 0.005: return
	var as_is = _covered(notes,replay,1.0)
	var scaled = _covered(notes,replay,speed)
	if scaled < max(4,int(replay.hits) / 2) or scaled <= as_is * 1.05: return
	for i in range(replay.frames.size()): replay.frames[i].z *= speed
	for i in range(replay.hit_times.size()): replay.hit_times[i] = _f32(replay.hit_times[i] * speed)

# How many flagged frames have the cursor on a note that is due, at this time scale
static func _covered(notes:Array,replay:Dictionary,scale:float) -> int:
	var cursor:Dictionary = {}
	for f in replay.frames: cursor[f.z] = Vector2(f.x,f.y)
	var copy = {mods=replay.mods, speed=replay.speed, hits=0, frames=[], hit_times=[]}
	for t in replay.hit_times:
		copy.hit_times.append(_f32(t * scale))
		var at = cursor[t]
		copy.frames.append(Vector3(at.x,at.y,_f32(t * scale)))
	return match_hits(notes,copy,true).size()

# ---- zip ----

# name -> bytes reader. Inflates natively (the bundled gdunzip takes minutes on song files).
class Zip:
	var data:PoolByteArray
	var files:Dictionary = {}

	func open(path:String) -> bool:
		var file = File.new()
		if file.open(path,File.READ) != OK: return false
		data = file.get_buffer(file.get_len())
		file.close()
		var s = StreamPeerBuffer.new()
		s.data_array = data
		var end = data.size() - 22
		var lowest = int(max(0,end - 65535))
		while end >= lowest:
			s.seek(end)
			if s.get_u32() == 0x06054b50: break
			end -= 1
		if end < lowest: return false
		s.seek(end + 10)
		var count = s.get_u16()
		s.get_u32()
		var at = s.get_u32()
		for _i in range(count):
			if at + 46 > data.size(): return false
			s.seek(at)
			if s.get_u32() != 0x02014b50: return false
			s.seek(at + 10)
			var entry = {method = s.get_u16()}
			s.seek(at + 16)
			entry.crc = s.get_u32()
			entry.packed = s.get_u32()
			entry.size = s.get_u32()
			var name_length = s.get_u16()
			var skip = s.get_u16() + s.get_u16()
			s.seek(at + 42)
			entry.offset = s.get_u32()
			if name_length > 0:
				files[data.subarray(at + 46,at + 45 + name_length).get_string_from_utf8()] = entry
			at += 46 + name_length + skip
		return true

	func read(name:String) -> PoolByteArray:
		var e = files.get(name)
		if e == null or e.packed == 0 or e.size > 256 * 1024 * 1024: return PoolByteArray()
		var s = StreamPeerBuffer.new()
		s.data_array = data.subarray(e.offset + 26,e.offset + 29)
		var start = e.offset + 30 + s.get_u16() + s.get_u16()
		if start + e.packed > data.size(): return PoolByteArray()
		var body = data.subarray(start,start + e.packed - 1)
		if e.method == 0: return body
		if e.method != 8: return PoolByteArray()
		# raw deflate wrapped as gzip, which Godot can inflate
		var gz = StreamPeerBuffer.new()
		gz.put_data(PoolByteArray([0x1f,0x8b,8,0,0,0,0,0,0,0xff]))
		gz.put_data(body)
		gz.put_u32(e.crc)
		gz.put_u32(e.size)
		return gz.data_array.decompress(e.size,File.COMPRESSION_GZIP)

# ---- maps ----

# JSON null and missing keys both become ""
static func _str(data:Dictionary,key:String) -> String:
	var value = data.get(key)
	return "" if value == null else str(value)

# Returns {} or {id, name, creator, difficulty, difficulty_name, notes, audio, cover}
static func parse_map(path:String) -> Dictionary:
	var zip = Zip.new()
	if !zip.open(path): return {}
	var out = {notes=[], cover=PoolByteArray(), audio=PoolByteArray()}
	var meta
	if zip.files.has("map"): # .rhm
		meta = parse_json(zip.read("map").get_string_from_utf8())
		if !(meta is Dictionary) or !(meta.get("Notes") is Array): return {}
		for n in meta.Notes:
			out.notes.append([float(n.X),float(n.Y),int(n.Time)])
		out.audio = zip.read("audio")
		out.cover = zip.read("cover")
		out.id = _str(meta,"LegacyId")
		out.name = _str(meta,"SongName")
		if out.name == "": out.name = _str(meta,"Title")
		out.difficulty_name = _str(meta,"CustomDifficultyName")
	elif zip.files.has("objects.phxmo"): # .phxm
		meta = parse_json(zip.read("metadata.json").get_string_from_utf8())
		if !(meta is Dictionary): meta = {}
		var r = Reader.new(zip.read("objects.phxmo"))
		r.u32()
		var count = r.u32()
		if count > r.left() / 7: return {}
		for _i in range(count):
			var ms = r.u32()
			var x:float
			var y:float
			if r.u8() == 0:
				x = r.u8()
				y = 2 - r.u8() # stored bottom row first
			else:
				x = r.f32() + 1
				y = 1 - r.f32()
			out.notes.append([x,y,ms])
		if !r.ok: return {}
		out.audio = zip.read("audio." + (_str(meta,"AudioExt") if _str(meta,"AudioExt") != "" else "mp3").trim_prefix("."))
		out.cover = zip.read("cover.png")
		out.id = _str(meta,"ID")
		out.name = "%s - %s" % [_str(meta,"Artist"),_str(meta,"Title")]
		out.name = out.name.trim_prefix(" - ").trim_suffix(" - ")
		out.difficulty_name = _str(meta,"DifficultyName")
	else:
		return {}
	if out.notes.empty(): return {}
	var mappers = meta.get("Mappers")
	out.creator = PoolStringArray(mappers).join(", ") if mappers is Array else "Unknown"
	out.difficulty = int(clamp(int(_str(meta,"Difficulty")) - 1,-1,4))
	if out.name == "": out.name = path.get_file().get_basename()
	if out.id == "": out.id = path.get_file().get_basename()
	out.id = out.id.to_lower().replace(" ","_")
	for c in ["/","\\",":","*","?","\"","<",">","|",",","."]:
		out.id = out.id.replace(c,"_")
	return out

# Converts a .rhm / .phxm into user://maps/<id>.sspm and adds it to the library.
# Returns the Song, or an error String.
static func import_map(path:String):
	var map = parse_map(path)
	if map.empty(): return "Couldn't read %s" % path.get_file()
	if Rhythia.registry_song.idx_id.has(map.id):
		return Rhythia.registry_song.get_item(map.id)
	var song = Song.new(map.id,map.name,map.creator)
	song.songType = Globals.MAP_RAW
	song.song = map.name
	song.difficulty = map.difficulty
	if map.difficulty_name != "": song.custom_data["difficulty_name"] = map.difficulty_name
	map.notes.sort_custom(SortByTime,"sort")
	song.notes = map.notes
	song.note_count = map.notes.size()
	song.last_ms = map.notes.back()[2]
	var temp = Globals.p("user://import_audio.tmp")
	if !map.audio.empty():
		var file = File.new()
		file.open(temp,File.WRITE)
		file.store_buffer(map.audio)
		file.close()
		song.musicFile = temp
	var head = map.cover
	if head.size() > 12:
		var image = Image.new()
		var err = ERR_FILE_UNRECOGNIZED
		if head[0] == 0x89: err = image.load_png_from_buffer(head)
		elif head[0] == 0xff: err = image.load_jpg_from_buffer(head)
		elif head[0] == 0x52: err = image.load_webp_from_buffer(head)
		if err == OK:
			var texture = ImageTexture.new()
			texture.create_from_image(image)
			song.cover = texture
			song.has_cover = true
	var target = Globals.p("user://maps/%s.sspm") % map.id
	if !File.new().file_exists(target):
		var result = song.convert_to_sspm()
		if result != "Converted!": return result
	Directory.new().remove(temp)
	var added = Rhythia.registry_song.add_sspm_map(target)
	return added if added else "Couldn't load the converted map"

class SortByTime:
	static func sort(a,b): return a[2] < b[2]
