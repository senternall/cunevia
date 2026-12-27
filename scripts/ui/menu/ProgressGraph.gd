extends Control
# Total RP over time, from 0 up to what you have now

const COLOR = Color("#facc15")
const GRID = Color(1,1,1,0.1)
const SIDE = 64

var totals:Array = [0.0] # total RP after each best play, oldest first
var plays:Array = [] # the play behind each point after the first
var hover:int = -1

func _init():
	rect_min_size = Vector2(0,180)
	mouse_filter = MOUSE_FILTER_PASS

func _ready():
	connect("resized",self,"update")
	connect("mouse_exited",self,"_set_hover",[-1])

func _gui_input(event):
	if !(event is InputEventMouseMotion) or totals.size() < 2: return
	var area = _area()
	var at = (event.position.x - area.position.x) / area.size.x
	_set_hover(int(round(clamp(at,0,1) * (totals.size() - 1))))

func _set_hover(index:int):
	if index == hover: return
	hover = index
	update()

func _area() -> Rect2:
	return Rect2(SIDE,8,rect_size.x - SIDE - 8,rect_size.y - 20)

func _point(i:int,area:Rect2,top:float) -> Vector2:
	return Vector2(area.position.x + area.size.x * i / float(totals.size() - 1),
		area.end.y - area.size.y * totals[i] / top)

# A box beside the hovered point with its total, date and map
func _draw_hover(font:Font,area:Rect2,top:float):
	var point = _point(hover,area,top)
	draw_line(Vector2(point.x,area.position.y),Vector2(point.x,area.end.y),Color(1,1,1,0.35),1)
	draw_circle(point,4,Color.white)
	var lines:Array = ["%.2f RP" % totals[hover]]
	if hover == 0: lines.append("Start")
	else:
		var play = plays[hover - 1]
		var date = int(play.get("date",0))
		if date > 0:
			var d = OS.get_datetime_from_unix_time(date + OS.get_time_zone_info().bias * 60)
			lines.append("%02d.%02d.%d %02d:%02d" % [d.day,d.month,d.year,d.hour,d.minute])
		else: lines.append("Date unknown")
		lines.append("+%.2f RP" % (totals[hover] - totals[hover - 1]))
		var title = str(play.get("title",""))
		if title.length() > 40: title = title.substr(0,39) + "…"
		if title != "": lines.append(title)
	var width = 0.0
	for line in lines: width = max(width,font.get_string_size(line).x)
	var size = Vector2(width + 16,lines.size() * font.get_height() + 10)
	var at = Vector2(point.x + 10,clamp(point.y - size.y / 2,0,max(0,rect_size.y - size.y)))
	if at.x + size.x > rect_size.x: at.x = point.x - 10 - size.x
	draw_rect(Rect2(at,size),Color(0.08,0.08,0.1,0.95))
	for i in range(lines.size()):
		draw_string(font,at + Vector2(8,5 + font.get_ascent() + i * font.get_height()),lines[i],COLOR if i == 0 else Color.white)

# runs: the best play of each map, oldest first
func set_runs(runs:Array):
	totals = [0.0]
	plays = runs
	hover = -1
	var values:Array = [] # ascending; only the highest 100 can count
	for run in runs:
		var rp = float(run.rp)
		values.insert(values.bsearch(rp),rp)
		if values.size() > 100: values.pop_front()
		# weighted the same way as LocalRatings.total_rp
		var total = 0.0
		var weight = 100.0
		for i in range(values.size() - 1,-1,-1):
			total += values[i] * weight / 100.0
			weight *= 0.97
			if weight < 5: break
		totals.append(total)
	update()

func _draw():
	if totals.size() < 2: return
	var font = get_font("font","Label")
	var top = max(totals.back(),1.0)
	var area = _area()
	for i in range(3):
		var y = area.position.y + area.size.y * i / 2.0
		draw_line(Vector2(area.position.x,y),Vector2(area.end.x,y),GRID,1)
		draw_string(font,Vector2(0,y + 5),str(int(round(top * (2 - i) / 2.0))),COLOR)
	var points = PoolVector2Array()
	for i in range(totals.size()):
		points.append(_point(i,area,top))
	draw_polyline(points,COLOR,2,true)
	if hover >= 0: _draw_hover(font,area,top)
