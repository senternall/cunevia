extends HSlider

func get_seconds_from_ms(ms:float):
	return max(floor(ms / 1000),0)

var settle:Timer
const SEEK_EVERY_MSEC = 120
var last_seek:int = -1
var last_seek_msec:int = 0

# Applied at most every 0.05s, also while dragging. Restarting the timer on
# every change would hold everything back until the slider stopped.
func value_changed(_value):
	call_deferred("upd_label")
	if settle.is_stopped(): settle.start()

func apply():
	settle.stop()
	if Rhythia.start_offset != value * 1000:
		Rhythia.start_offset = value * 1000
	# the preview follows the slider too, but seeking on every tick stutters
	var now = OS.get_ticks_msec()
	if Input.is_mouse_button_pressed(BUTTON_LEFT) and now - last_seek_msec < SEEK_EVERY_MSEC:
		settle.start()
		return
	if int(value) == last_seek: return
	var SongPreview = get_node_or_null("/root/Menu/Main/Maps/Results/Results/RS/H1/Info/Control/PreviewMusic/Song")
	if SongPreview and SongPreview.playing:
		# SongPreview.seek(value * Globals.speed_multi[Rhythia.mod_speed_level])
		SongPreview.seek(int(value))
		last_seek = int(value)
		last_seek_msec = now

func on_map_selected(map):
	last_seek = -1
	self.max_value = get_seconds_from_ms(Rhythia.selected_song.last_ms)
	self.value = 0
	apply()

func _ready():
	settle = Timer.new()
	settle.one_shot = true
	settle.wait_time = 0.05
	settle.connect("timeout",self,"apply")
	add_child(settle)
	connect("value_changed",self,"value_changed")
	$TimeTextBox.connect("text_entered", self, "time_text_entered")
	Rhythia.connect("selected_song_changed",self,"on_map_selected")

	if (Rhythia.selected_song != null):	# after song pass
		var saved = Rhythia.start_offset
		on_map_selected(null)
		self.value = saved / 1000
		apply()

func time_text_entered(new_text):
	var time = new_text.split(':',false,1)
	var total_seconds:int

	if time.size() == 2: total_seconds = int(time[0]) * 60 + int(time[1])
	else: total_seconds = int(time[0])
	self.value = total_seconds
	apply()

func upd_label():
	var total_seconds = int(self.value)
	var minutes = floor(total_seconds / 60)
	var seconds = total_seconds % 60
	$TimeTextBox.text = "%d:%02d" % [minutes,seconds]
