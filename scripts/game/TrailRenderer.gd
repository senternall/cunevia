extends MultiMeshInstance

# The cursor trail: the path the cursor took over the last trail_time seconds,
# redrawn each frame. It depends on time, not on how many frames were drawn,
# and all of it is one draw call.
const MAX_SMART = 400

var cursormesh:MeshInstance
var clock:float = 0
var samples:Array = [] # [time, position, rotation], oldest first

func setup(cursor:Spatial,template:Spatial):
	set_as_toplevel(true)
	cursormesh = cursor.get_node("Mesh")
	var source:MeshInstance = template.get_node("Mesh")
	var mat:SpatialMaterial = source.get("material/0").duplicate()
	mat.albedo_color = Color(1,1,1,1)
	mat.vertex_color_use_as_albedo = true
	material_override = mat
	cast_shadow = SHADOW_CASTING_SETTING_OFF
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.color_format = MultiMesh.COLOR_FLOAT
	multimesh.mesh = source.mesh
	multimesh.instance_count = MAX_SMART if Rhythia.smart_trail else int(max(1,Rhythia.trail_detail))
	multimesh.visible_instance_count = 0

# After a seek, so no trail is drawn across the jump
func clear():
	samples.clear()
	multimesh.visible_instance_count = 0

func add(delta:float,pos:Vector3,rot:float):
	clock += delta
	samples.append([clock,pos - Vector3(0,0,0.001),rot])
	# at least one frame long, so the trail has no gaps when frames are slow
	var window = max(Rhythia.trail_time,delta)
	var from = clock - window
	while samples.size() > 2 and samples[1][0] <= from: samples.pop_front()
	
	var length = 0.0 # distance travelled inside the window
	for i in range(1,samples.size()):
		var a = samples[i - 1]
		var b = samples[i]
		var part = clamp((b[0] - from) / max(b[0] - a[0],0.000001),0,1)
		length += a[1].distance_to(b[1]) * part
	var count = 0
	if length > 0.0001:
		count = multimesh.instance_count
		if Rhythia.smart_trail: count = int(min(ceil(Rhythia.trail_detail * length),MAX_SMART))
	multimesh.visible_instance_count = count
	
	# read once, not once per piece
	var mm:MultiMesh = multimesh
	var color:Color = cursormesh.get("material/0").albedo_color
	var rotation = cursormesh.rotation
	var full_size:float = Rhythia.cursor_scale
	var shrink:bool = Rhythia.trail_mode_scale
	var fade:bool = Rhythia.trail_mode_opacity
	var last:int = samples.size() - 2
	var angle:float = INF
	var turned:Basis
	var at = 0
	for i in range(count):
		# oldest first, so newer pieces are drawn on top
		var life = float(i + 1) / count
		var time = from + window * life
		while at < last and samples[at + 1][0] < time: at += 1
		var a = samples[at]
		var b = samples[at + 1]
		var f = clamp((time - a[0]) / max(b[0] - a[0],0.000001),0,1)
		# the angle rarely changes between pieces, so only rebuild when it does
		var next_angle:float = lerp(a[2],b[2],f)
		if next_angle != angle:
			angle = next_angle
			turned = Basis(Vector3(deg2rad(angle),rotation.y,rotation.z))
		var size:float = full_size * life if shrink else full_size
		mm.set_instance_transform(i,Transform(Basis(turned.x * size,turned.y,turned.z * size),a[1].linear_interpolate(b[1],f)))
		color.a = life * 0.6 if fade else color.a
		mm.set_instance_color(i,color)
