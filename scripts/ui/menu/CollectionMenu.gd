extends MenuButton

# Picks which collection the map list shows, edits collections and plays one as a queue
const Collections = preload("res://scripts/ui/menu/Collections.gd")
const ALL = 0
const NEW = 1000
const RENAME = 1001
const DELETE = 1002
const PLAY = 1003

var list:Node
var names:Array = []
var adder:PopupMenu # which collections the selected map is in
var dialog:ConfirmationDialog
var field:LineEdit
var renaming:String = "" # empty while naming a new collection

func setup(map_list:Node):
	list = map_list
	flat = false
	adder = PopupMenu.new()
	adder.name = "Adder"
	adder.connect("id_pressed",self,"_toggle_map")
	get_popup().add_child(adder)
	get_popup().connect("id_pressed",self,"_picked")
	connect("about_to_show",self,"_fill")
	refresh()

func refresh():
	text = "%s  ▼" % (list.collection if list.collection != "" else "All maps")
	rect_min_size.x = 130
	clip_text = true
	hint_tooltip = "Collections"

func _fill():
	var data = Collections.load_all()
	names = data.keys()
	names.sort()
	var popup = get_popup()
	popup.clear()
	popup.add_radio_check_item("All maps",ALL)
	popup.set_item_checked(0,list.collection == "")
	for i in range(names.size()):
		popup.add_radio_check_item("%s  (%d)" % [names[i],data[names[i]].size()],i + 1)
		popup.set_item_checked(popup.get_item_count() - 1,list.collection == names[i])
	popup.add_separator()
	var song = Rhythia.selected_song
	adder.clear()
	for i in range(names.size()):
		adder.add_check_item(names[i],i)
		adder.set_item_checked(i,song != null and data[names[i]].has(song.id))
	if song and !names.empty(): popup.add_submenu_item("Add / remove selected map","Adder")
	popup.add_item("New collection...",NEW)
	if list.collection != "":
		popup.add_item("Play shown maps as a queue",PLAY)
		popup.add_item("Rename collection...",RENAME)
		popup.add_item("Delete collection",DELETE)

func _picked(id:int):
	match id:
		ALL: list.set_collection("")
		NEW: _ask_name("")
		RENAME: _ask_name(list.collection)
		DELETE: _delete()
		PLAY: list.play_queue()
		_: list.set_collection(names[id - 1])
	refresh()

func _toggle_map(index:int):
	var song = Rhythia.selected_song
	if !song: return
	var data = Collections.load_all()
	var maps:Array = data.get(names[index],[])
	var added = !maps.has(song.id)
	if added: maps.append(song.id)
	else: maps.erase(song.id)
	data[names[index]] = maps
	if !Collections.save_all(data): return
	Globals.notify(Globals.NOTIFY_SUCCEED,
		("Added to %s" if added else "Removed from %s") % names[index],"Collections")
	if list.collection == names[index]: list.set_collection(list.collection)

func _ask_name(old:String):
	renaming = old
	if !dialog:
		dialog = ConfirmationDialog.new()
		field = LineEdit.new()
		field.max_length = 32
		dialog.add_child(field)
		dialog.register_text_enter(field)
		dialog.connect("confirmed",self,"_named")
		get_viewport().get_node("Menu").add_child(dialog)
	dialog.window_title = "Rename collection" if old != "" else "New collection"
	field.text = old
	dialog.popup_centered(Vector2(320,100))
	field.grab_focus()

func _named():
	var wanted = field.text.strip_edges()
	if wanted == "" or wanted == renaming: return
	var data = Collections.load_all()
	if data.has(wanted):
		Globals.notify(Globals.NOTIFY_WARN,"There is already a collection with that name","Collections")
		return
	if renaming != "":
		data[wanted] = data.get(renaming,[])
		data.erase(renaming)
	else: # a new one starts with the selected map
		var song = Rhythia.selected_song
		data[wanted] = [song.id] if song else []
	if !Collections.save_all(data): return
	list.set_collection(wanted)
	refresh()

func _delete():
	var target:String = list.collection
	Globals.confirm_prompt.s_alert.play()
	Globals.confirm_prompt.open("Delete the collection \"%s\"? The maps themselves are kept." % target,
		"Delete collection",[{text="Cancel"},{text="Delete",wait=1}])
	var response = yield(Globals.confirm_prompt,"option_selected")
	Globals.confirm_prompt.close()
	if response != 1: return
	var data = Collections.load_all()
	data.erase(target)
	if !Collections.save_all(data): return
	list.set_collection("")
	refresh()
