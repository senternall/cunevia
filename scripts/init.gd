extends Node

var thread:Thread = Thread.new()
var target:String = Rhythia.menu_target
var leaving:bool = false
var load_wait:int = 0
const StatusScan = preload("res://scripts/StatusScan.gd")
const StarScan = preload("res://scripts/StarScan.gd")
const ReplayImport = preload("res://scripts/ui/menu/ReplayImport.gd")
var startup:bool = Rhythia.is_init # false when this scene is only passing through

func stage(text:String,done:bool=false):
	$Label2.text = text
	if done:
#		black_fade_target = true
		$Label2.text = "Loading menu"
		if Rhythia.enable_oldmenu:
			Rhythia.menu_target = "res://scenes/menu/oldmenu2.tscn"
			target = Rhythia.menu_target # re-initializing so it updates everywhere else -fog
		# deferred, as this can be called from the loading thread
		if startup: call_deferred("_check_ranked")
		else: load_wait = 3 # let "Loading menu" appear first
#		leaving = true

# The menu only loads once these have finished
func _check_ranked():
	var scan = StatusScan.new()
	scan.connect("progress",self,"_show_progress")
	scan.connect("finished",self,"_rate_maps",[],CONNECT_DEFERRED)
	add_child(scan)

func _show_progress(text:String):
	$Label2.text = text

func _rate_maps():
	var scan = StarScan.new()
	scan.connect("progress",self,"_show_progress")
	scan.connect("finished",self,"_import_replays",[],CONNECT_DEFERRED)
	add_child(scan)

# After the ratings, so replays of newly rated maps are counted too
func _import_replays():
	var importer = ReplayImport.new()
	importer.connect("finished",self,"_startup_done",[importer],CONNECT_DEFERRED)
	add_child(importer)
	$Label2.text = "Importing replays"
	if !importer.scan(): _startup_done(false,importer)

func _startup_done(_changed:bool,importer:Node):
	importer.queue_free()
	$Label2.text = "Loading menu"
	load_wait = 3

var black_fade_target:bool = false
var black_fade:float = 0

func _ready():
#	init vr (disabled currently)
#	var VR = ARVRServer.find_interface("OpenVR")
#	if VR and VR.initialize():
#		target = "res://vrmenudemo.tscn"

#	VisualServer.set_debug_generate_wireframes(true)
#	get_viewport().debug_draw = get_viewport().DEBUG_DRAW_OVERDRAW
	get_tree().paused = false
	$BlackFade.visible = true
	black_fade = 1
	$BlackFade.color = Color(0,0,0,black_fade)
	Rhythia.connect("init_stage_reached",self,"stage")
	var s = Globals.error_sound
#	var st = Rhythia.get_stream_with_default("user://loadingmusic",s)
#	if st != s:
#		$Music.stream = st
#		$Music.play()
	OS.request_permissions()
	yield(get_tree().create_timer(0.05),"timeout")
	if ProjectSettings.get_setting("application/config/auto_maximize") and Rhythia.auto_maximize: OS.window_maximized = true
	yield(get_tree().create_timer(0.05),"timeout")
#	$AudioStreamPlayer.play()

	if not Rhythia.is_init:
		stage("",true)
		return
	elif Rhythia.first_init_done:
		thread.start(Rhythia,"do_init")

	Rhythia.is_init = false

	if ProjectSettings.get_setting("application/config/discord_rpc"):
		var activity = Discord.Activity.new()
		activity.set_type(Discord.ActivityType.Playing)
		activity.set_details("Initialization")

		if Rhythia.do_archive_convert: activity.set_state("Mass-converting songs")
		elif Rhythia.first_init_done: activity.set_state("Reloading content")
		else: activity.set_state("Starting the game")

		var assets = activity.get_assets()
		assets.set_large_image("icon-bg")

		Discord.activity_manager.update_activity(activity)

func _exit_tree():
	if thread.is_active():
		thread.wait_to_finish()

var result

func _process(delta):
#	$AudioStreamPlayer.volume_db = -3 - (40*black_fade)
	$Music.volume_db = -8 - (40*black_fade)
	if black_fade_target && black_fade != 1:
		black_fade = min(black_fade + (delta/0.3),1)
		$BlackFade.color = Color(0,0,0,black_fade)
	elif !black_fade_target && black_fade != 0:
		black_fade = max(black_fade - (delta/0.3),0)
		$BlackFade.color = Color(0,0,0,black_fade)

	if load_wait > 0:
		load_wait -= 1
		if load_wait == 0:
			result = ResourceLoader.load(target)
			leaving = true
			black_fade_target = true
			if !(result is Object):
				Rhythia.errorstr = "couldn't load the menu"
				get_tree().change_scene("res://scenes/errors/menuload.tscn")

	if leaving and result and black_fade == 1:
		get_tree().change_scene_to(result)
