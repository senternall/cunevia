extends HBoxContainer

# Sort and filter drop-downs under the map search, in place of the side column
const UIStyle = preload("res://scripts/ui/menu/UIStyle.gd")
const LocalRatings = preload("res://scripts/LocalRatings.gd")
const CollectionMenu = preload("res://scripts/ui/menu/CollectionMenu.gd")
var collections:MenuButton

const SORTS = [["category","Category"],["title","Title"],["artist","Artist"],["author","Author"],
	["difficulty","Difficulty"],["length","Length"],["added","Date added"],["played","Last played"]]

var list:Node
var sorter:MenuButton
var direction:Button
var filters:MenuButton

func setup(map_list:Node):
	list = map_list
	alignment = BoxContainer.ALIGN_END
	add_constant_override("separation",6)
	collections = CollectionMenu.new()
	_style(collections)
	add_child(collections)
	collections.setup(map_list)
	sorter = _menu()
	for i in range(SORTS.size()): sorter.get_popup().add_radio_check_item(SORTS[i][1],i)
	sorter.get_popup().connect("index_pressed",self,"_sort_picked")
	direction = Button.new()
	_style(direction)
	direction.connect("pressed",self,"_flip")
	add_child(direction)
	filters = _menu()
	var popup = filters.get_popup()
	popup.hide_on_checkable_item_selection = false
	for text in ["Ranked only","Online maps","Broken maps"]: popup.add_check_item(text)
	popup.connect("index_pressed",self,"_filter_picked")
	list.connect("search_updated",self,"refresh")
	refresh()

func _style(button:Button):
	button.focus_mode = FOCUS_NONE
	button.add_font_override("font",UIStyle.font(14,true))
	for state in ["normal","hover","pressed"]:
		var box = StyleBoxFlat.new()
		box.bg_color = Color("#2b2f36") if state == "normal" else Color("#3b4049")
		box.set_corner_radius_all(6)
		box.content_margin_left = 12
		box.content_margin_right = 12
		box.content_margin_top = 5
		box.content_margin_bottom = 5
		button.add_stylebox_override(state,box)

func _menu() -> MenuButton:
	var button = MenuButton.new()
	button.flat = false
	_style(button)
	add_child(button)
	return button

func refresh():
	collections.refresh()
	var popup = sorter.get_popup()
	for i in range(SORTS.size()):
		popup.set_item_checked(i,SORTS[i][0] == list.sort_mode)
		if SORTS[i][0] == list.sort_mode: sorter.text = "Sort:  %s  ▼" % SORTS[i][1]
	direction.text = "↑" if list.sort_reversed else "↓"
	direction.hint_tooltip = "Reversed order" if list.sort_reversed else "Normal order"
	popup = filters.get_popup()
	var shown = [list.ranked_only,list.show_online_maps,list.show_broken_maps]
	for i in range(3): popup.set_item_checked(i,shown[i])
	filters.text = "Filters  ▼"

func _sort_picked(index:int):
	list.set_sort(SORTS[index][0],list.sort_reversed)
	refresh()

func _flip():
	list.set_sort(list.sort_mode,!list.sort_reversed)
	refresh()

func _filter_picked(index:int):
	var on = !filters.get_popup().is_item_checked(index)
	match index:
		0: list.set_ranked_only(on)
		1:
			Rhythia.last_search_incl_online = on
			list.update_search_showonline(on)
		2:
			Rhythia.last_search_incl_broken = on
			list.update_search_showbroken(on)
	refresh()
