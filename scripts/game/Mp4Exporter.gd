extends Node
# Renders the replay being watched to an mp4. The game advances exactly one video
# frame per drawn frame, frames are streamed to ffmpeg over a local socket, and
# the song is added once the picture is done.

onready var game = get_parent()
onready var spawn = game.get_node("Spawn")

var fps:int = 60
var out_path:String
var video_path:String
var audio_path:String
var progress_path:String
var socket:StreamPeerTCP
var frames:int = 0
var segments:Array = [] # [video time, song time, length] of each unbroken stretch of music
var open_segment = null
var last_usec:int = 0
var done:bool = false

func _ready():
	pause_mode = PAUSE_MODE_PROCESS
	var job:Dictionary = Rhythia.mp4_export
	fps = job.fps
	out_path = job.path
	video_path = out_path + ".video.mp4"
	audio_path = out_path + ".song"
	progress_path = out_path + ".progress"
	VisualServer.connect("frame_post_draw",self,"_capture")

# keeps everything that animates by engine time at the video's pace
func _process(_delta):
	var now = OS.get_ticks_usec()
	if last_usec != 0 and !done:
		var real = max((now - last_usec) / 1000000.0,0.001)
		Engine.time_scale = clamp((1.0 / fps) / real,0.01,4)
	last_usec = now
	spawn.get_node("Music").volume_db = -80

func _start_ffmpeg(size:Vector2) -> bool:
	var port = 20000 + randi() % 20000
	Directory.new().remove(progress_path)
	OS.execute("ffmpeg",["-y","-loglevel","error","-progress",progress_path,
		"-f","rawvideo","-pix_fmt","rgba","-s","%dx%d" % [size.x,size.y],"-r",str(fps),
		"-i","tcp://127.0.0.1:%d?listen=1" % port,
		"-vf","vflip,pad=ceil(iw/2)*2:ceil(ih/2)*2",
		"-c:v","libx264","-preset","veryfast","-crf","18","-pix_fmt","yuv420p",video_path],false)
	for _i in range(100):
		OS.delay_msec(100)
		var peer = StreamPeerTCP.new()
		if peer.connect_to_host("127.0.0.1",port) != OK: continue
		while peer.get_status() == StreamPeerTCP.STATUS_CONNECTING: OS.delay_msec(5)
		if peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			socket = peer
			return true
	return false

var size:Vector2

func _capture():
	if done or !spawn.active or get_tree().paused: return
	var image:Image = get_viewport().get_texture().get_data()
	image.convert(Image.FORMAT_RGBA8)
	if socket == null:
		size = image.get_size()
		if !_start_ffmpeg(size): return _abort("Couldn't start ffmpeg")
	if image.get_size() != size: image.resize(int(size.x),int(size.y))
	if socket.put_data(image.get_data()) != OK: return _abort("ffmpeg stopped unexpectedly")
	_track_audio()
	frames += 1

func _track_audio():
	var t = float(frames) / fps
	var song = (spawn.ms + Rhythia.music_offset) / 1000.0
	var playing = spawn.pause_state >= 0 and song >= 0 and (spawn.pause_state == 0 or spawn.replay_unpause)
	if !playing:
		open_segment = null
		return
	if open_segment != null:
		var expected = open_segment[1] + (t - open_segment[0]) * spawn.speed_multi
		if abs(expected - song) > 0.05 * spawn.speed_multi: open_segment = null # skipped or rewound
	if open_segment == null:
		open_segment = [t,song,0.0]
		segments.append(open_segment)
	open_segment[2] = t - open_segment[0] + 1.0 / fps

func _abort(message:String):
	done = true
	_reset()
	Globals.notify(Globals.NOTIFY_ERROR,message,"Export MP4")

func _reset():
	Engine.time_scale = 1
	Rhythia.mp4_export = null

func _exit_tree():
	finish()

# Closes the video and adds the song
func finish():
	if done: return
	done = true
	var speed = spawn.speed_multi
	var keep_pitch = Rhythia.retain_song_pitch
	_reset()
	if socket == null: return
	socket.disconnect_from_host()
	if !_wait_for_video(): return Globals.notify(Globals.NOTIFY_ERROR,"ffmpeg didn't finish the video","Export MP4")
	var args = ["-y","-loglevel","error","-i",video_path]
	var buffer = Rhythia.selected_song.get_music_buffer()
	var file = File.new()
	if buffer and !segments.empty() and file.open(audio_path,File.WRITE) == OK:
		file.store_buffer(buffer)
		file.close()
		# lay the track out in order: silence, a stretch of song, silence, and so on
		var filters = ""
		var labels = ""
		var parts = 0
		var cursor = 0.0
		for i in range(segments.size()):
			var s = segments[i]
			args += ["-i",audio_path]
			if s[0] - cursor > 0.001:
				filters += "anullsrc=r=44100:cl=stereo,atrim=duration=%f[g%d];" % [s[0] - cursor,i]
				labels += "[g%d]" % i
				parts += 1
			var change = "atempo=%f" % speed if keep_pitch else "asetrate=%d,aresample=44100" % int(round(44100 * speed))
			# padded and cut to length, so a short song can't pull later parts forward
			filters += "[%d:a]aresample=44100,atrim=start=%f:duration=%f,asetpts=PTS-STARTPTS,%s,aformat=sample_rates=44100:channel_layouts=stereo,apad,atrim=duration=%f[a%d];" % [
				i + 1,s[1],s[2] * speed,change,s[2],i]
			labels += "[a%d]" % i
			parts += 1
			cursor = s[0] + s[2]
		filters += "%sconcat=n=%d:v=0:a=1,apad,atrim=end=%f[a]" % [labels,parts,float(frames) / fps]
		args += ["-filter_complex",filters,"-map","0:v","-map","[a]","-c:a","aac","-b:a","192k"]
	args += ["-c:v","copy",out_path]
	var output:Array = []
	var code = OS.execute("ffmpeg",args,true,output,true)
	var dir = Directory.new()
	dir.remove(audio_path)
	dir.remove(progress_path)
	if code != 0:
		print(output)
		Globals.notify(Globals.NOTIFY_ERROR,"Couldn't add the song. The silent video is at " + video_path,"Export MP4")
		return
	dir.remove(video_path)
	Globals.notify(Globals.NOTIFY_SUCCEED,out_path,"MP4 exported")

func _wait_for_video() -> bool:
	var file = File.new()
	for _i in range(600):
		if file.open(progress_path,File.READ) == OK:
			var text = file.get_as_text()
			file.close()
			if "progress=end" in text: return true
		OS.delay_msec(100)
	return false
