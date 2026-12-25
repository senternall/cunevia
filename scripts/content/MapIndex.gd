extends Reference

# The list of already-imported maps, stored in Godot's binary format
const PATH = "user://map_cache.bin"

static func read(version:int) -> Dictionary:
	var file = File.new()
	var path = Globals.p(PATH)
	if !file.file_exists(path): return {data = {}, status = "no cache yet"}
	var err = file.open(path,File.READ)
	if err != OK: return {data = {}, status = "can't open cache (error %d)" % err}
	var data = file.get_var() if file.get_len() > 8 else null
	file.close()
	if !(data is Dictionary): return {data = {}, status = "cache file is damaged"}
	if data.get("_v") != version: return {data = {}, status = "cache is from another version"}
	return {data = data, status = "ok"}

# Writes to a temporary file first, so closing the game can't leave half a cache
static func write(data:Dictionary) -> String:
	var path = Globals.p(PATH)
	var file = File.new()
	var err = file.open(path + ".tmp",File.WRITE)
	if err != OK: return "can't write cache (error %d)" % err
	file.store_var(data)
	file.close()
	err = Directory.new().rename(path + ".tmp",path)
	return "ok" if err == OK else "can't replace cache (error %d)" % err
