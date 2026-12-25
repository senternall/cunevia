extends Reference

# Parse once, reuse afterwards. Entries are keyed by path and modification time,
# so an edited or replaced map is read again.
const DIR = "user://data_cache"
const THUMB = 256
const KEEP = 300 # thumbnails held in memory, about 80 MB at most

static func _path(map_path:String,ext:String) -> String:
	var stamp = File.new().get_modified_time(map_path)
	return DIR.plus_file(("%s|%d" % [map_path,stamp]).md5_text() + ext)

static func load_markers(map_path:String):
	var file = File.new()
	if file.open(_path(map_path,".bin"),File.READ) != OK: return null
	var data = file.get_var() if file.get_len() > 8 else null
	file.close()
	return data if data is Dictionary and data.has("ssp_note") else null

static func save_markers(map_path:String,markers:Dictionary):
	Directory.new().make_dir_recursive(DIR)
	var path = _path(map_path,".bin")
	var file = File.new()
	if file.open(path + ".tmp",File.WRITE) != OK: return
	file.store_var(markers)
	file.close()
	Directory.new().rename(path + ".tmp",path)

# Thumbnails in memory live on Rhythia, so they survive playing a map
static func _memory() -> Dictionary:
	var root = Engine.get_main_loop().root.get_node("Rhythia")
	if !root.has_meta("thumbs"): root.set_meta("thumbs",{})
	return root.get_meta("thumbs")

static func thumb(map) -> Texture:
	return _memory().get(map.filePath + "|" + map.id)

static func remember(map,texture:Texture):
	var memory = _memory()
	memory[map.filePath + "|" + map.id] = texture
	if memory.size() > KEEP: memory.erase(memory.keys()[0])

# Runs on the cover thread: read the small saved copy, or make it once
static func make_thumb(map,keep_full:bool) -> Texture:
	var path = _path(map.filePath,"_" + map.id.md5_text() + ".png")
	var image = Image.new()
	if !File.new().file_exists(path) or image.load(path) != OK:
		var full = map._get_cover()
		if full == null: return null
		image = full.get_data()
		if image.is_compressed(): image.decompress()
		var longest = max(image.get_width(),image.get_height())
		if longest > THUMB:
			image.resize(int(max(1,image.get_width() * THUMB / longest)),int(max(1,image.get_height() * THUMB / longest)),Image.INTERPOLATE_BILINEAR)
		Directory.new().make_dir_recursive(DIR)
		image.save_png(path)
		if !keep_full: map.release_cover()
	var texture = ImageTexture.new()
	texture.create_from_image(image)
	return texture
