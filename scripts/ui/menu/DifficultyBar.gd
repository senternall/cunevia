extends Control

# Your average difficulty on a bar from N/A to the hardest, like a gauge
const COLORS = [Color("#9ca3af"),Color("#00ff00"),Color("#ffd500"),Color("#ff0000"),Color("#e100ff"),Color("#e8e8e8")]

var value:float = -1

func _init():
	rect_min_size = Vector2(0,16)

func _ready():
	connect("resized",self,"update")

func _draw():
	var step = rect_size.x / (COLORS.size() - 1)
	for i in range(COLORS.size() - 1):
		draw_polygon(PoolVector2Array([Vector2(i * step,9),Vector2((i + 1) * step,9),Vector2((i + 1) * step,15),Vector2(i * step,15)]),
			PoolColorArray([COLORS[i],COLORS[i + 1],COLORS[i + 1],COLORS[i]]))
	if value < 0: return
	# value is a map difficulty, where 0 is EASY; the first stop on the bar is N/A
	var x = clamp((value + 1) * step,5,rect_size.x - 5)
	draw_colored_polygon(PoolVector2Array([Vector2(x,0),Vector2(x + 5,5),Vector2(x,10),Vector2(x - 5,5)]),Color.white)
