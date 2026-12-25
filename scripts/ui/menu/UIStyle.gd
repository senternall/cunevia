extends Reference

# Shared look for the online pages
const BG = Color("#0d0e12")
const CARD = Color("#171920")
const RAISED = Color("#20232c")
const LINE = Color("#2c303b")
const BLUE = Color("#4f8cff")
const GREY = Color("#9aa0ad")
const WIDTH = 1280

static func font(size:int,bold:bool=false) -> DynamicFont:
	var f = DynamicFont.new()
	f.size = size
	f.use_filter = true
	f.font_data = load("res://assets/font/Lato/Lato-%s.ttf" % ("Bold" if bold else "Regular"))
	f.add_fallback(load("res://assets/font/Noto_Sans_JP/NotoSansJP-Medium.otf"))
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

# Keeps the page a readable width in the middle of wide screens
static func center(margin:MarginContainer):
	if margin == null: return
	var side = int(max(24,(margin.get_parent().rect_size.x - WIDTH) / 2))
	margin.add_constant_override("margin_left",side)
	margin.add_constant_override("margin_right",side)
	margin.add_constant_override("margin_top",20)
	margin.add_constant_override("margin_bottom",20)
