extends Button

var has_auto_previewed:bool = false

const LatestTask = preload("res://scripts/ui/menu/LatestTask.gd")
var loader:Node
var loading:Song # map whose audio is being read
var start_at:float = 0

# Runs on a background thread
func read_stream(map:Song):
	return map.stream()

func request_preview(map:Song,at:float):
	if loader == null:
		loader = LatestTask.new()
		loader.connect("done",self,"on_stream")
		add_child(loader)
	loading = map
	start_at = at
	text = "Loading..."
	loader.start(map,self,"read_stream",map)

func cancel_preview():
	loading = null
	if loader: loader.cancel()

func on_stream(map:Song,stream:AudioStream):
	if map != loading: return
	loading = null
	if stream == null or stream == Globals.error_sound:
		has_auto_previewed = false
		text = "Play Music"
		return
	if stream is AudioStreamMP3 or stream is AudioStreamOGGVorbis: stream.loop = true
	$MenuSong.stop()
	$Song.stream = stream
	$Song.volume_db = -55
	$Song.pitch_scale = Globals.speed_multi[Rhythia.mod_speed_level]
	$Song.play(stream.get_length() * start_at)
	text = "Stop Playing"

func _pressed():
	if !Rhythia.selected_song: return
	if !$Song.playing and loading == null:
		$MenuSong.stop()
		request_preview(Rhythia.selected_song,0.4)
	else:
		cancel_preview()
		$Song.stop()
		text = "Play Music"
		if Rhythia.play_menu_music and !$MenuSong.playing:
			$MenuSong.volume_db = -45
			$MenuSong.play()

var song = Rhythia.selected_song

func on_path_press():
	has_auto_previewed = false
	cancel_preview()
	$Song.stop()
	text = "Play Music"
	

func _process(delta):
	var trg = Rhythia.music_volume_db
	if $MenuSong.playing and $MenuSong.volume_db != trg:
		$MenuSong.volume_db = min($MenuSong.volume_db + (delta * 75),trg)

func upd_mm():
	if Rhythia.play_menu_music and !$Song.playing and loading == null:
		$MenuSong.volume_db = -45
		$MenuSong.play()
	else: $MenuSong.stop()

func upd(s=null):
	if s != song:
		if $Song.playing or loading != null or (Rhythia.auto_preview_song and !has_auto_previewed):
			if Rhythia.auto_preview_song: has_auto_previewed = true
			$Song.stop()
			$MenuSong.stop()
			request_preview(Rhythia.selected_song,1.0/3)
		else:
			text = "Play Music"
			if Rhythia.play_menu_music and !$MenuSong.playing:
				$MenuSong.volume_db = -45
				$MenuSong.play()
		song = Rhythia.selected_song

func _ready():
	Rhythia.connect("selected_song_changed",self,"upd")
	Rhythia.connect("speed_mod_changed",self,"upd")
	Rhythia.connect("menu_music_state_changed",self,"upd_mm")
	var menu_music: String = "res://assets/sfx/music/menu_loop.ogg"
	if Rhythia.legacy_music:
		menu_music = "res://assets/sfx/music/OLDmenu_loop.ogg"
	$MenuSong.stream = Rhythia.get_stream_with_default("user://menu",load(menu_music))
	if $MenuSong.stream is AudioStreamSample: $MenuSong.stream.loop_mode = 1
	else: $MenuSong.stream.loop = true
	if Rhythia.play_menu_music:
		yield(get_tree().create_timer(0.5),"timeout")
		if !$Song.playing and loading == null:
#			$MenuSong.volume_db = -45
			$MenuSong.play()
