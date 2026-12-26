extends Reference
# Score cards in the style of rhythia.com's player page

const UIStyle = preload("res://scripts/ui/menu/UIStyle.gd")
const GRADE_COLORS = {"SS":Color("#d9b3ff"),"S":Color("#91fffa"),"A":Color("#91ff92"),"B":Color("#e7ffc0"),
	"C":Color("#fcf7b3"),"D":Color("#fcd0b3"),"F":Color("#ff8282")}
const SPEED_ICONS = [[1/1.35,"mmm"],[1/1.25,"mm"],[1/1.15,"m"],[1.15,"p"],[1.25,"pp"],[1.35,"ppp"],[1.45,"pppp"]]
const RED = Color("#f87171")
const BLUE = Color("#60a5fa")
const GREY = Color("#a3a3a3")

class Chevron extends Button:
	func _draw():
		var c = rect_size / 2
		draw_polyline(PoolVector2Array([c + Vector2(-5,-2),c + Vector2(0,3),c + Vector2(5,-2)]),Color.white,2,true)

# Weighted RP in grey, then raw RP in blue, split by an arrow edge
class RpSplit extends Control:
	func _draw():
		var w = rect_size.x
		var h = rect_size.y
		draw_style_box(preload("res://scripts/ui/menu/UIStyle.gd").box(Color("#1c1c1f"),Color("#29292e"),1,0),Rect2(Vector2(),rect_size))
		draw_colored_polygon(PoolVector2Array([Vector2(w / 2 - 6,1),Vector2(w - 1,1),Vector2(w - 1,h - 1),
			Vector2(w / 2 - 6,h - 1),Vector2(w / 2 + 3,h / 2)]),Color("#1b2740"))

static func _panel(parent:Node,color:Color,border:Color,pad:int=0) -> PanelContainer:
	var panel = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.add_stylebox_override("panel",UIStyle.box(color,border,1,pad))
	parent.add_child(panel)
	return panel

static func _text(parent:Node,value:String,color:Color,size:int,bold:bool=false) -> Label:
	var label = UIStyle.text(parent,value,color,size,bold)
	label.align = Label.ALIGN_CENTER
	label.valign = Label.VALIGN_CENTER
	return label

static func _stack(parent:Node,top:String,bottom:String,color:Color):
	var box = VBoxContainer.new()
	box.alignment = BoxContainer.ALIGN_CENTER
	box.add_constant_override("separation",-2)
	parent.add_child(box)
	_text(box,top,color,15,true)
	_text(box,bottom,Color.white,13,true)
	return box

# A card with a block on the left and a title with a line under it.
# Returns the row, so chips can be added on the right.
static func card(parent:Node,lead:String,lead_color:Color,detail:String,title:String,sub:String,stacked:bool=false) -> HBoxContainer:
	var back = _panel(parent,Color("#18181a"),Color("#404040"),8)
	back.get_stylebox("panel").border_width_left = 5
	var row = HBoxContainer.new()
	row.add_constant_override("separation",6)
	back.add_child(row)
	var block = _panel(row,Color("#1c1c1f"),UIStyle.LINE,10)
	block.rect_min_size = Vector2(110,52)
	var inside:BoxContainer = VBoxContainer.new() if stacked else HBoxContainer.new()
	inside.alignment = BoxContainer.ALIGN_CENTER
	inside.add_constant_override("separation",8)
	block.add_child(inside)
	_text(inside,lead,lead_color,21,true)
	if detail != "": _text(inside,detail,Color.white,18,true)
	var names = VBoxContainer.new()
	names.alignment = BoxContainer.ALIGN_CENTER
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.add_constant_override("separation",0)
	row.add_child(names)
	for line in [[title,Color.white,16,true],[sub,GREY,13,false]]:
		if line[0] == "": continue
		var label = UIStyle.text(names,line[0],line[1],line[2],line[3])
		label.clip_text = true
	return row

static func chip(row:Node,color:Color,width:int=42) -> PanelContainer:
	var panel = _panel(row,Color(color.r,color.g,color.b,0.1),Color(color.r,color.g,color.b,0.4),3)
	panel.rect_min_size = Vector2(width,42)
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return panel

static func mods(row:Node,speed:float,names:Array):
	if abs(speed - 1) > 0.001:
		var icon = ""
		for entry in SPEED_ICONS:
			if abs(speed - entry[0]) < 0.001: icon = entry[1]
		var box = chip(row,BLUE)
		if icon == "":
			_text(box,"%d%%" % round(speed * 100),Color.white,12,true)
		else:
			var picture = TextureRect.new()
			picture.texture = load("res://assets/images/modifiers/64/speed_%s.png" % icon)
			picture.expand = true
			picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			picture.rect_min_size = Vector2(34,34)
			picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
			box.add_child(picture)
	var mirror = ("X" if "mod_mirror_x" in names else "") + ("Y" if "mod_mirror_y" in names else "")
	for entry in [[mirror,Color("#34d399")],["HR" if "mod_hardrock" in names else "",Color("#fb923c")],
			["NF" if "mod_nofail" in names else "",Color("#c084fc")]]:
		if entry[0] != "": _text(chip(row,entry[1]),entry[0],Color.white,15,true)

static func misses(row:Node,count:int):
	_stack(chip(row,RED,48),"×",str(count),RED)

# weighted < 0 shows the raw RP alone
static func rp(row:Node,raw:float,weighted:float=-1):
	if weighted < 0:
		_stack(chip(row,BLUE,56),"RP",str(int(round(raw))),BLUE)
		return
	var split = RpSplit.new()
	split.rect_min_size = Vector2(110,42)
	split.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	split.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(split)
	for side in 2:
		var box = _stack(split,"RP",str(int(round([weighted,raw][side]))),[GREY,BLUE][side])
		box.anchor_left = side * 0.5
		box.anchor_right = side * 0.5 + 0.5
		box.anchor_bottom = 1
		# setting anchors keeps the old rect, so clear the margins afterwards
		for margin in [MARGIN_LEFT,MARGIN_TOP,MARGIN_RIGHT,MARGIN_BOTTOM]:
			box.set_margin(margin,0)

static func menu_button(row:Node) -> Button:
	var button = Chevron.new()
	button.flat = true
	button.rect_min_size = Vector2(36,36)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(button)
	return button

static func ago(when:int) -> String:
	var seconds = max(0,OS.get_unix_time() - when)
	for unit in [[31536000,"year"],[2592000,"month"],[604800,"week"],[86400,"day"],[3600,"hour"],[60,"minute"]]:
		if seconds >= unit[0]:
			var n = int(seconds / unit[0])
			return "%d %s%s ago" % [n,unit[1],"" if n == 1 else "s"]
	return "just now"
