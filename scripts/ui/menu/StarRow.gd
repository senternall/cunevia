extends Control

# Draws one star per started rating point, then "10.04 stars - 01:55"
var rating:float = 0
var text:String = ""
var font:Font

func show_rating(new_rating:float,time:String,new_font:Font,suffix:String=""):
	rating = new_rating
	text = "%.2f stars - %s" % [rating,time] + suffix
	font = new_font
	rect_min_size.y = max(24,font.get_height())
	update()

func _ready():
	connect("resized",self,"update")

func _draw():
	if font == null: return
	var count = int(ceil(rating))
	var text_width = font.get_string_size(text).x
	# shrink the stars if a high rating would not fit
	var step = 22.0
	if count > 0: step = clamp((rect_size.x - text_width - 8) / count,8,22)
	var radius = step * 0.55
	var middle = rect_size.y / 2
	for i in range(count):
		var points = PoolVector2Array()
		for p in range(10):
			var angle = -PI / 2 + p * PI / 5
			var length = radius if p % 2 == 0 else radius * 0.45
			points.append(Vector2(step * i + radius,middle) + Vector2(cos(angle),sin(angle)) * length)
		draw_colored_polygon(points,Color.white,PoolVector2Array(),null,null,true)
	var x = step * count + (8 if count > 0 else 0)
	draw_string(font,Vector2(x,middle + (font.get_ascent() - font.get_descent()) / 2),text)
