extends Node
# Queued, disk-cached downloads of avatars and banners into TextureRects

const DIR = "user://cover_cache"
const WORKERS = 6
var queue:Array = []
var jobs:Dictionary = {}
var workers:Array = []
var cached:Array = [] # on disk, decoded a few per frame

func _ready():
	Directory.new().make_dir_recursive(DIR)
	for i in range(WORKERS):
		var http = HTTPRequest.new()
		add_child(http)
		http.use_threads = true
		http.timeout = 30
		http.connect("request_completed",self,"_done",[http])
		workers.append(http)

func load_into(target:TextureRect,url:String):
	if !url.begins_with("http") or !ProjectSettings.get_setting("application/networking/enabled"): return
	# avatars are drawn small, so keep them small
	var width = target.rect_min_size.x
	var limit = 128 if width > 0 and width <= 64 else (256 if width > 0 else 1024)
	if File.new().file_exists(_path(url,limit)):
		cached.append([target,url,limit])
		set_process(true)
		return
	queue.append([target,url,limit])
	_next()

func _process(_delta):
	var started = OS.get_ticks_msec()
	while !cached.empty() and OS.get_ticks_msec() - started < 4:
		var job = cached.pop_front()
		var image = Image.new()
		if is_instance_valid(job[0]) and image.load(_path(job[1],job[2])) == OK:
			_show(job[0],image)
	if cached.empty(): set_process(false)

func clear():
	queue.clear()
	cached.clear()
	jobs.clear()
	for http in workers: http.cancel_request()

func _path(url:String,limit:int) -> String:
	return DIR.plus_file("img_%s_%d.png" % [url.md5_text(),limit])

func _show(target:TextureRect,image:Image):
	var texture = ImageTexture.new()
	texture.create_from_image(image)
	target.texture = texture

func _next():
	for http in workers:
		while !jobs.has(http) and !queue.empty():
			var job = queue.pop_front()
			if is_instance_valid(job[0]) and http.request(job[1].replace(" ","%20")) == OK:
				jobs[http] = job

func _done(result:int,code:int,_headers:PoolStringArray,body:PoolByteArray,http:HTTPRequest):
	if !jobs.has(http): return
	var job = jobs[http]
	jobs.erase(http)
	if result == HTTPRequest.RESULT_SUCCESS and code == 200 and body.size() > 12 and is_instance_valid(job[0]):
		var image = Image.new()
		var err = ERR_FILE_UNRECOGNIZED
		if body[0] == 0x89 and body[1] == 0x50: err = image.load_png_from_buffer(body)
		elif body[0] == 0xFF and body[1] == 0xD8: err = image.load_jpg_from_buffer(body)
		elif body[0] == 0x52 and body[8] == 0x57: err = image.load_webp_from_buffer(body)
		if err == OK:
			var longest = max(image.get_width(),image.get_height())
			if longest > job[2]:
				image.resize(int(max(1,image.get_width() * job[2] / longest)),int(max(1,image.get_height() * job[2] / longest)))
			image.save_png(_path(job[1],job[2]))
			_show(job[0],image)
	_next()
