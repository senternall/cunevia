extends Control

# Star rating pill coloured like osu!'s StarRatingDisplay
# (ppy/osu: OsuColour.ForStarDifficulty and ForStarDifficultyText, MIT licence)
const UIStyle = preload("res://scripts/ui/menu/UIStyle.gd")

const SPECTRUM = [
	[0.1,Color("#aaaaaa")], [0.1,Color("#4290fb")], [1.25,Color("#4fc0ff")], [2.0,Color("#4fffd5")],
	[2.5,Color("#7cff4f")], [3.3,Color("#f6f05c")], [4.2,Color("#ff8068")], [4.9,Color("#ff4e6f")],
	[5.8,Color("#c645b8")], [6.7,Color("#6563de")], [7.7,Color("#18158e")], [9.0,Color("#000000")],
	[10.0,Color("#000000")],
]
const TEXT_SPECTRUM = [
	[9.0,Color("#f6f05c")], [9.9,Color("#ff8068")], [10.6,Color("#ff4e6f")],
	[11.5,Color("#c645b8")], [12.4,Color("#6563de")],
]
const DARK = 0.08 # backgrounds with less luminance than this get a white border

var stars:float = 0
var font:Font
var box:StyleBoxFlat

# osu! blends in linear light, not straight between the sRGB values
static func _sample(gradient:Array,point:float) -> Color:
	point = stepify(point,0.01)
	if point < gradient[0][0]: return gradient[0][1]
	for i in range(gradient.size() - 1):
		var from = gradient[i]
		var to = gradient[i + 1]
		if point >= to[0]: continue
		var t = (point - from[0]) / (to[0] - from[0])
		var a:Color = from[1]
		var b:Color = to[1]
		return Color(_to_srgb(lerp(_to_linear(a.r),_to_linear(b.r),t)),
			_to_srgb(lerp(_to_linear(a.g),_to_linear(b.g),t)),
			_to_srgb(lerp(_to_linear(a.b),_to_linear(b.b),t)))
	return gradient[gradient.size() - 1][1]

static func _to_linear(v:float) -> float:
	return v / 12.92 if v <= 0.04045 else pow((v + 0.055) / 1.055,2.4)

static func _to_srgb(v:float) -> float:
	return v * 12.92 if v < 0.0031308 else 1.055 * pow(v,1.0 / 2.4) - 0.055

static func background_color(value:float) -> Color:
	return _sample(SPECTRUM,value)

static func text_color(value:float) -> Color:
	if value < 6.5: return Color(0,0,0,0.75)
	if value < 9.0: return Color("#ffd966")
	return _sample(TEXT_SPECTRUM,value)

static func is_dark(color:Color) -> bool:
	return 0.2126 * _to_linear(color.r) + 0.7152 * _to_linear(color.g) + 0.0722 * _to_linear(color.b) < DARK

func _init():
	mouse_filter = MOUSE_FILTER_IGNORE
	size_flags_vertical = SIZE_SHRINK_CENTER

func set_stars(value:float,size:int=15):
	stars = stepify(value,0.01)
	font = UIStyle.font(size,true)
	var fill = background_color(stars)
	box = StyleBoxFlat.new()
	box.bg_color = fill
	box.set_corner_radius_all(32)
	box.corner_detail = 12
	if is_dark(fill):
		box.border_color = Color.white
		box.set_border_width_all(1)
	rect_min_size = Vector2(ceil(font.get_string_size("%.2f" % stars).x) + size + 24,size + 9)
	update()

func _draw():
	if font == null: return
	draw_style_box(box,Rect2(Vector2(),rect_size))
	var color = text_color(stars)
	var text = "%.2f" % stars
	var radius = font.size * 0.4
	var width = radius * 2 + 4 + font.get_string_size(text).x
	var left = round((rect_size.x - width) / 2)
	var middle = rect_size.y / 2
	var points = PoolVector2Array()
	for p in range(10):
		var angle = -PI / 2 + p * PI / 5
		var length = radius if p % 2 == 0 else radius * 0.47
		points.append(Vector2(left + radius,middle) + Vector2(cos(angle),sin(angle)) * length)
	draw_colored_polygon(points,color,PoolVector2Array(),null,null,true)
	draw_string(font,Vector2(left + radius * 2 + 4,round(middle + (font.get_ascent() - font.get_descent()) / 2)),text,color)
