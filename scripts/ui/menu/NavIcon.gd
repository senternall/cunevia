extends Control

# Sidebar icons drawn in code, so there is no image that has to be imported first
var kind:String = ""

func _ready():
	mouse_filter = MOUSE_FILTER_IGNORE
	connect("resized",self,"update")

func _box(rect:Rect2,radius:int,border:int=0):
	var box = StyleBoxFlat.new()
	box.bg_color = Color.white
	box.border_color = Color.white
	box.set_corner_radius_all(radius)
	if border > 0:
		box.draw_center = false
		box.set_border_width_all(border)
	draw_style_box(box,rect)

func _draw():
	# designed on a 38x38 grid
	draw_set_transform(Vector2(),0,rect_size / 38)
	if kind == "browse": # magnifier over a map's note grid
		for at in [Vector2(3,3),Vector2(15,3),Vector2(3,15)]: _box(Rect2(at,Vector2(9,9)),2)
		draw_arc(Vector2(23,23),8,0,TAU,40,Color.white,3.5,true)
		draw_line(Vector2(29,29),Vector2(34,34),Color.white,4,true)
		draw_circle(Vector2(34,34),2,Color.white)
	elif kind == "profile": # player inside a note-shaped frame
		_box(Rect2(3,3,32,32),9,3)
		draw_circle(Vector2(19,15),6,Color.white)
		draw_colored_polygon(PoolVector2Array([Vector2(9,31),Vector2(10,26),Vector2(13,24),Vector2(19,23),
			Vector2(25,24),Vector2(28,26),Vector2(29,31)]),Color.white,PoolVector2Array(),null,null,true)
	elif kind == "leaderboard": # podium with a star above first place
		for rect in [Rect2(3,24,9,11),Rect2(14,18,10,17),Rect2(26,27,9,8)]: _box(rect,1)
		var points = PoolVector2Array()
		for p in range(10):
			var angle = -PI / 2 + p * PI / 5
			points.append(Vector2(19,9) + Vector2(cos(angle),sin(angle)) * (7.5 if p % 2 == 0 else 3.5))
		draw_colored_polygon(points,Color.white,PoolVector2Array(),null,null,true)
