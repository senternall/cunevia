extends Reference

# Shared look for the online pages
const BG = Color("#0a0a0b")
const CARD = Color("#121214")
const RAISED = Color("#1c1c1f")
const LINE = Color("#29292e")
const BLUE = Color("#3b82f6")
const GREY = Color("#9aa0ad")
const WIDTH = 1040

const FONTS = {} # shared, so each size is only rasterised once

static func font(size:int,bold:bool=false) -> DynamicFont:
	var key = size * 2 + int(bold)
	if FONTS.has(key): return FONTS[key]
	var f = DynamicFont.new()
	f.size = size
	f.use_filter = true
	f.font_data = load("res://assets/font/Lato/Lato-%s.ttf" % ("Bold" if bold else "Regular"))
	f.add_fallback(load("res://assets/font/Noto_Sans_JP/NotoSansJP-Medium.otf"))
	FONTS[key] = f
	return f

# Text with a black edge, readable on top of any picture
static func outlined_font(size:int) -> DynamicFont:
	var key = "outlined%d" % size
	if FONTS.has(key): return FONTS[key]
	var f = font(size,true).duplicate()
	f.outline_size = 2
	f.outline_color = Color.black
	FONTS[key] = f
	return f

static func box(color:Color,border:Color=LINE,width:int=0,pad:int=12) -> StyleBoxFlat:
	var b = StyleBoxFlat.new()
	b.bg_color = color
	b.border_color = border
	b.set_border_width_all(width)
	b.set_corner_radius_all(10)
	for side in [MARGIN_LEFT,MARGIN_RIGHT]:
		b.set_default_margin(side,pad)
	for side in [MARGIN_TOP,MARGIN_BOTTOM]:
		b.set_default_margin(side,pad * 0.7)
	return b

static func make_theme() -> Theme:
	var t = Theme.new()
	t.default_font = font(17)
	for type in ["Button","CheckButton"]:
		for key in ["font_color","font_color_hover","font_color_pressed","font_color_focus"]:
			t.set_color(key,type,Color.white)
		t.set_color("font_color_disabled",type,GREY)
	t.set_stylebox("normal","Button",box(RAISED,LINE,1,16))
	t.set_stylebox("hover","Button",box(LINE,BLUE,1,16))
	t.set_stylebox("pressed","Button",box(Color("#1c2c4d"),BLUE,2,16))
	t.set_stylebox("disabled","Button",box(CARD,LINE,1,16))
	t.set_stylebox("focus","Button",StyleBoxEmpty.new())
	for state in ["normal","hover","pressed","focus","disabled","hover_pressed"]:
		t.set_stylebox(state,"CheckButton",StyleBoxEmpty.new())
	t.set_stylebox("normal","LineEdit",box(CARD,LINE,1,14))
	t.set_stylebox("focus","LineEdit",box(Color(0,0,0,0),BLUE,1,14))
	t.set_color("font_color","LineEdit",Color.white)
	t.set_color("font_color","Label",Color.white)
	return t

# A bordered section, like the cards on rhythia.com
static func card(parent:Node,pad:int=18,color:Color=CARD) -> VBoxContainer:
	var panel = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.add_stylebox_override("panel",box(color,LINE,1,pad))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)
	var inside = VBoxContainer.new()
	inside.add_constant_override("separation",10)
	panel.add_child(inside)
	return inside

static func text(parent:Node,value:String,color:Color=Color.white,size:int=17,bold:bool=false) -> Label:
	var label = Label.new()
	label.text = value
	label.add_color_override("font_color",color)
	label.add_font_override("font",font(size,bold))
	parent.add_child(label)
	return label

# Keeps the page a readable width in the middle of wide screens
static func center(margin:MarginContainer):
	if margin == null: return
	var side = int(max(24,(margin.get_parent().rect_size.x - WIDTH) / 2))
	margin.add_constant_override("margin_left",side)
	margin.add_constant_override("margin_right",side)
	margin.add_constant_override("margin_top",20)
	margin.add_constant_override("margin_bottom",20)
