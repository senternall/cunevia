extends Reference

# The player's own map folders: {name: [map ids]}, saved in user://collections.json
const PATH = "user://collections.json"

static func load_all() -> Dictionary:
	var file = File.new()
	if file.open(Globals.p(PATH),File.READ) != OK: return {}
	var result = JSON.parse(file.get_as_text())
	file.close()
	return result.result if result.error == OK and result.result is Dictionary else {}

static func save_all(data:Dictionary) -> bool:
	var file = File.new()
	if file.open(Globals.p(PATH),File.WRITE) != OK:
		Globals.notify(Globals.NOTIFY_ERROR,"Could not save your collections","Collections")
		return false
	file.store_string(JSON.print(data))
	file.close()
	return true
