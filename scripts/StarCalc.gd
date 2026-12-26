extends Reference
# Star rating worked out from the notes, the same way rhythia.com does it
# (rhythia-api, utils/star-calc): osu!standard aim difficulty with Relax, over
# circle size 2 hit circles. Speed, slider and flashlight skills don't apply.

const VERSION = 1 # raise this to make every map get rated again

const MIN_SPACING = 1.25 # a note closer than this to the previous one is skipped
const SCALING = 50.0 / (64.0 * (1.0 - 0.7 * (2.0 - 5.0) / 5.0) / 2.0)
const MIN_DELTA = 25.0
const SECTION = 400.0
const TEMPLATE_TIME = 24202.0

class TimeSort:
	static func less(a,b) -> bool:
		if a[2] == b[2]: return a[3] < b[3] # keeps the original order
		return a[2] < b[2]

# notes: [x, y, time in ms, ...]
static func rate(notes:Array) -> float:
	var sorted:Array = []
	for i in range(notes.size()):
		var n = notes[i]
		# rounded like the text the site used to be sent
		sorted.append([float("%s" % n[0]),float("%s" % n[1]),float(int(n[2])),i])
	sorted.sort_custom(TimeSort,"less")

	# the last note of a map is never added, as on the site
	var pos:Array = []
	var times:Array = []
	var i = 0
	while i < sorted.size() - 1:
		var note = sorted[i]
		var j = i + 1
		while j < sorted.size():
			var dx = sorted[j][0] - note[0]
			var dy = sorted[j][1] - note[1]
			if sqrt(dx*dx + dy*dy) >= MIN_SPACING: break
			j += 1
		if j >= sorted.size(): break # everything after it was skipped
		pos.append(Vector2(floor(note[0] * 50.0 + 0.5),floor(note[1] * 50.0 + 0.5)))
		times.append(note[2])
		i = j

	# the site's template beatmap has its own circle in the middle of the screen
	# at 24.202 s, which gets sorted in among the notes
	var at = 0
	while at < times.size() and times[at] < TEMPLATE_TIME: at += 1
	pos.insert(at,Vector2(256,192))
	times.insert(at,TEMPLATE_TIME)

	var count = times.size() - 1 # the first object is only a starting point
	if count == 0: return _stars(0.0)

	var peaks:Array = []
	var strain = 0.0
	var peak = 0.0
	var section_end = ceil(times[1] / SECTION) * SECTION
	var jump:Array = []
	var strain_time:Array = []
	var angle:Array = []
	for k in range(count):
		var time = times[k+1]
		var delta = time - times[k]
		var current:Vector2 = pos[k+1]
		var last:Vector2 = pos[k]
		jump.append((current * SCALING - last * SCALING).length())
		strain_time.append(max(delta,MIN_DELTA))
		if k > 0:
			var v1:Vector2 = pos[k-1] - last
			var v2:Vector2 = current - last
			angle.append(abs(atan2(v1.x * v2.y - v1.y * v2.x,v1.dot(v2))))
		else:
			angle.append(null)

		while time > section_end:
			peaks.append(peak)
			peak = strain * pow(0.15,(section_end - (times[k] if k > 0 else 0.0)) / 1000.0)
			section_end += SECTION

		strain *= pow(0.15,delta / 1000.0)
		if k > 1: strain += _aim(k,jump,strain_time,angle) * 23.55
		peak = max(peak,strain)
	peaks.append(peak)

	var values:Array = []
	for value in peaks:
		if value > 0: values.append(value)
	values.sort()
	values.invert()
	for n in range(int(min(values.size(),10))):
		var scale = log(lerp(1.0,10.0,n / 10.0)) / log(10.0)
		values[n] *= lerp(0.75,1.0,scale)
	values.sort()
	values.invert()
	var difficulty = 0.0
	var weight = 1.0
	for value in values:
		difficulty += value * weight
		weight *= 0.9
	return _stars(sqrt(difficulty * 1.06) * 0.0675 * 0.9)

static func _stars(aim:float) -> float:
	var aim_perf = pow(5.0 * max(1.0,aim / 0.0675) - 4.0,3) / 100000.0
	var speed_perf = 1.0 / 100000.0
	var perf = pow(pow(aim_perf,1.1) + pow(speed_perf,1.1),1.0 / 1.1)
	if perf <= 0.00001: return 0.0
	return pow(1.14,1.0 / 3.0) * 0.027 * (pow(100000.0 / pow(2.0,1.0 / 1.1) * perf,1.0 / 3.0) + 4.0)

static func _wide(a:float) -> float:
	var x = 0.75 * (clamp(a,PI / 6.0,5.0 / 6.0 * PI) - PI / 6.0)
	return pow(sin(x),2)

static func _aim(k:int,jump:Array,strain_time:Array,angle:Array) -> float:
	var time:float = strain_time[k]
	var last_time:float = strain_time[k-1]
	var velocity:float = jump[k] / time
	var last_velocity:float = jump[k-1] / last_time
	var wide = 0.0
	var acute = 0.0
	var change = 0.0
	var result = velocity
	if max(time,last_time) < 1.25 * min(time,last_time) and angle[k-2] != null:
		var bonus = min(velocity,last_velocity)
		wide = _wide(angle[k])
		acute = 1.0 - _wide(angle[k])
		if time > 100:
			acute = 0.0
		else:
			acute *= 1.0 - _wide(angle[k-1])
			acute *= min(bonus,125.0 / time)
			acute *= pow(sin(PI / 2.0 * min(1.0,(100.0 - time) / 25.0)),2)
			acute *= pow(sin(PI / 2.0 * (clamp(jump[k],50.0,100.0) - 50.0) / 50.0),2)
		wide *= bonus * (1.0 - min(wide,pow(_wide(angle[k-1]),3)))
		acute *= 0.5 + 0.5 * (1.0 - min(acute,pow(1.0 - _wide(angle[k-2]),3)))
	if max(velocity,last_velocity) != 0:
		var difference = abs(last_velocity - velocity)
		var ratio = pow(sin(PI / 2.0 * difference / max(velocity,last_velocity)),2)
		change = min(125.0 / min(time,last_time),difference) * ratio
		change *= pow(min(time,last_time) / max(time,last_time),2)
	return result + max(acute * 1.95,wide * 1.5 + change * 0.75)
