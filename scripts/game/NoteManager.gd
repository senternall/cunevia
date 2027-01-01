extends Spatial
class_name NoteManager

signal ms_change
signal timer_update
signal hit
signal miss

export(Material) var note_solid_mat
export(Material) var note_transparent_mat
export(Material) var asq_mat

var approach_rate:float = Rhythia.get("approach_rate")
var hit_window:float = Rhythia.get("hitwindow_ms")
var speed_multi:float = Globals.speed_multi[Rhythia.mod_speed_level]
var ms:float = Rhythia.start_offset - (3000 * speed_multi) # make waiting time shorter on lower speeds
var notes_loaded:bool = false
var hitsync_ensured:bool = false

var active:bool = false

var noteNodes:Array = []
var noteCache:Array = []
var noteQueue:Array = []
var colors:Array = Rhythia.selected_colorset.colors
var hitEffect:Spatial = load(Rhythia.selected_hit_effect.path).instance()
var missEffect:Spatial = load(Rhythia.selected_miss_effect.path).instance()
var scoreEffect:Spatial = load("res://assets/notefx/score/score.tscn").instance()
var hit_id:String = Rhythia.selected_hit_effect.id
var miss_id:String = Rhythia.selected_miss_effect.id
var chaos_rng:RandomNumberGenerator = RandomNumberGenerator.new()
var earthquake_rng:RandomNumberGenerator = RandomNumberGenerator.new()

var matcache_hit:Dictionary = {}
var matcache_miss:Dictionary = {}

const base_position = Vector3(-1,1,0)

var prev_ms:float = -100000

# read once: note_reposition() runs for every visible note on every frame
var spawn_distance:float = Rhythia.get("spawn_distance")
var note_spin:Vector3 = Vector3(Rhythia.note_spin_x,Rhythia.note_spin_y,Rhythia.note_spin_z) / 2000

# pausing stays locked until a note is hit, at the start and after every skip
var pause_locked:bool = true

# every effect is a new node, so dense maps need a limit on how many are alive
const MAX_EFFECTS = {"hit": 16, "miss": 16, "score": 10}
# and on how many of each start in one frame, as hundreds of notes can be judged at once
const PER_FRAME = 3
var started:Dictionary = {}
var live_effects:Dictionary = {"hit": 0, "miss": 0, "score": 0}

func _new_effect(kind:String,source:Node) -> Node:
	if live_effects[kind] >= MAX_EFFECTS[kind] or started.get(kind,0) >= PER_FRAME: return null
	started[kind] = started.get(kind,0) + 1
	var effect = source.duplicate()
	live_effects[kind] += 1
	effect.connect("tree_exited",self,"_effect_gone",[kind])
	return effect

func _effect_gone(kind:String):
	live_effects[kind] -= 1

var next_ms:float = 0

var last_cursor_position:Vector3 = Vector3(-1,1,0)


# new mmi note stuff
var fade_in_enabled:bool = true
var fade_in_start:float = 8
var fade_in_end:float = 6

var fade_out_enabled:bool = false
var fade_out_start:float = 3
var fade_out_end:float = 1

var fade_out_base:float = 1


var notes:Array = []
var current_note:int = 0
var note_transform_scale:Vector3

var grid_pushback:float = 0.1 # default 0.1
var pushback_defaults:Dictionary = {
	"do_pushback": 4,
	"never": 0.1
}

func linstep(a:float,b:float,x:float):
	if a == b: return float(x >= a)
	return clamp(((x - a) / (b - a)),0,1)

func note_reposition(i:int):
	var real_position:Vector2 = notes[i][0]
	var notems:float = notes[i][1]
	var state:int = notes[i][2]
	var col:Color = notes[i][3]
	var chaos_offset:Vector2 = notes[i][4]
	var nt:Transform = notes[i][5]
	
	var approachSpeed:float = approach_rate / speed_multi
	
	var current_offset_ms:float = notems - ms
	var current_dist:float = approachSpeed*current_offset_ms/1000
	
	if (
		(current_dist <= spawn_distance and current_dist >= (grid_pushback * -1) and sign(approachSpeed) == 1) or
		(current_dist >= -50 and current_dist <= 0.1 and sign(approachSpeed) == -1) or
		sign(approachSpeed) == 0
	) and state == Globals.NSTATE_ACTIVE: # state 2 = miss # and current_dist >= -0.5
		
#		if !was_visible:
#			was_visible = true
#			if Rhythia.note_spawn_effect:
#				if !Rhythia.mod_nearsighted: spawn_effect_t = 1
		
		
		nt.origin.z = -current_dist
#		visible = true
		
		var spawn_effect_t = 1 - clamp(4*(Rhythia.spawn_distance - current_dist)/Rhythia.spawn_distance, 0, 1)
		if Rhythia.note_spawn_effect:
			$SpawnEffect.multimesh.set_instance_color(i - current_note, Color(col.r, col.g, col.b, col.a))
			if spawn_effect_t != 0:
				var effect_transform = Transform.IDENTITY
				effect_transform.origin = nt.origin
				effect_transform.basis = effect_transform.basis.scaled(Vector3.ONE * 1 * Rhythia.note_size)
				effect_transform.basis = effect_transform.basis.scaled(Vector3(1*spawn_effect_t, 0.9 + (0.1*spawn_effect_t), 1))
				effect_transform.basis = effect_transform.basis.rotated(Vector3(1,0,0), deg2rad(90))
				$SpawnEffect.multimesh.set_instance_transform(i - current_note, effect_transform)
			else: $SpawnEffect.multimesh.set_instance_transform(i - current_note, Transform.IDENTITY.scaled(Vector3.ZERO))
		
		if Rhythia.mod_chaos:
			var v = ease(max((current_offset_ms-250)/400,0),1.5)
			nt.origin.x = real_position.x + (chaos_offset.x * v)	
			nt.origin.y = real_position.y + (chaos_offset.y * v)
		
		if Rhythia.mod_earthquake:
			var rcoord = Vector2(earthquake_rng.randf_range(-0.25,0.25),earthquake_rng.randf_range(-0.25,0.25))
			nt.origin.x = real_position.x + (rcoord.x * (current_dist * 0.1))
			nt.origin.y = real_position.y + (rcoord.y * (current_dist * 0.1))

#		if Rhythia.note_visual_approach:
#			$Approach.opacity = 1 - (current_dist / Rhythia.get("spawn_distance"))
#
#			$Approach.scale.x = 0.4 * ((current_dist / Rhythia.get("spawn_distance")) + 0.6)
#			$Approach.scale.y = 0.4 * ((current_dist / Rhythia.get("spawn_distance")) + 0.6)
#
#			$Approach.global_translation.z = 0
			
		# note spin; not doing this all in a single Vector3 because we're trying to rotate locally
		if note_spin != Vector3.ZERO:
			nt.basis = nt.basis.rotated(Vector3(1,0,0),note_spin.x)
			nt.basis = nt.basis.rotated(Vector3(0,1,0),note_spin.y)
			nt.basis = nt.basis.rotated(Vector3(0,0,1),note_spin.z)
		
		var alpha:float = Rhythia.note_opacity
		var fade_in:float = 1
		var fade_out:float = 1
		
		if fade_in_enabled or fade_out_enabled:
			
			if fade_in_enabled: 
				fade_in = (pow(linstep(fade_in_start,fade_in_end,current_dist), 1.3)) * Rhythia.note_opacity
			if fade_out_enabled:
				fade_out = ((1 - fade_out_base) + (pow(linstep(fade_out_end,fade_out_start,current_dist), 1.3) * fade_out_base)) * Rhythia.note_opacity
			
			alpha = min(fade_in,fade_out)
		
		
		$Notes.multimesh.set_instance_transform(i - current_note, nt)
		$Notes.multimesh.set_instance_color(i - current_note, Color(col.r, col.g, col.b, col.a * alpha))
		if asq:
			var sc = (linstep(0,spawn_distance,current_dist) + 0.6) * 0.4
			
			var at = Transform()
			at = at.scaled(Vector3(sc,sc,sc))
			at.origin = nt.origin#Vector3(nt.origin.x, nt.origin.y, 0)
			if !Rhythia.visual_approach_follow:
				at.origin.z = 0
			
			$ASq.multimesh.set_instance_transform(i - current_note, at)
			if Rhythia.mod_ghost:
				$ASq.multimesh.set_instance_color(i - current_note, Color(1,1,1,1 * alpha))
			else:
				$ASq.multimesh.set_instance_color(i - current_note, Color(1,1,1,pow(linstep(spawn_distance,0,current_dist),1.7)))
		
#		$Label.text += "(%.02f: %s -> %s = %s) %s\n" % [current_dist,fade_in_start,fade_in_end,fade_in,alpha]
		
		return true
	else:
		$Notes.multimesh.set_instance_transform(i - current_note, Transform(Basis(), Vector3(0, 0, 10)))
		$Notes.multimesh.set_instance_color(i - current_note, Color(0,0,0,0))
		if asq:
			$ASq.multimesh.set_instance_transform(i - current_note, Transform(Basis(), Vector3(0, 0, 10)))
			$ASq.multimesh.set_instance_color(i - current_note, Color(0,0,0,0))
		if Rhythia.note_spawn_effect:
			$SpawnEffect.multimesh.set_instance_transform(i - current_note, Transform(Basis(), Vector3(0, 0, 10)))
			$SpawnEffect.multimesh.set_instance_color(i - current_note, Color(0,0,0,0))
#		if Rhythia.play_hit_snd and Rhythia.ensure_hitsync: 
#			if Rhythia.sfx_2d:
#				$"../Hit2D".play()
#			else:
#				$"../Hit".transform = transform
#				$"../Hit".play()
#		visible = false
		return false#!(state == Globals.NSTATE_ACTIVE and sign(approachSpeed) == 1 and current_dist > 100)

func note_check_collision(i:int):
	var cpos:Vector3 = $Cursor.transform.origin
	
	if Rhythia.replaying and Rhythia.replay.sv != 1:
		return Rhythia.replay.should_hit(i)
	else:
		var hbs:float = Rhythia.note_hitbox_size/2
		if hbs == 0.57: hbs = 0.56875 # 1.1375
		var ori:Vector2 = notes[i][0]
		return (cpos.x <= ori.x + hbs and cpos.x >= ori.x - hbs) and (cpos.y <= ori.y + hbs and cpos.y >= ori.y - hbs)

var asq = Rhythia.note_visual_approach

# With no visual mods that change notes one by one, most of note_reposition()
# can be skipped. These are read once instead of once per note per frame
var plain:bool = false
var note_mm:MultiMesh
var plain_speed:float = 0 # distance per ms of map time
var plain_opacity:float = 1
const HIDDEN = Transform(Basis(),Vector3(0,0,10))

func _setup_plain():
	note_mm = $Notes.multimesh
	plain_speed = approach_rate / speed_multi / 1000
	plain_opacity = Rhythia.note_opacity
	plain = (plain_speed > 0 and !asq and !Rhythia.note_spawn_effect and !Rhythia.mod_chaos
		and !Rhythia.mod_earthquake and !fade_out_enabled and note_spin == Vector3.ZERO)

# The notes still to come are nearly everything on screen in a dense part, and
# they only need placing, so they get a tight loop of their own. Returns how many
# instances are in use
func _place_upcoming(from:int) -> int:
	var now:float = ms
	var speed:float = plain_speed
	var far:float = spawn_distance
	var mm:MultiMesh = note_mm
	var list:Array = notes
	var first:int = current_note
	var room:int = mm.instance_count
	var full_opacity:float = min(plain_opacity,1.0)
	var fading:bool = fade_in_enabled
	var solid_until:float = fade_in_end if fading else INF
	var count:int = list.size()
	var i:int = from
	while i < count and i - first < room:
		var note:Array = list[i]
		var dist:float = speed * (note[1] - now)
		if dist > far: break
		if note[2] == Globals.NSTATE_ACTIVE:
			var nt:Transform = note[5]
			nt.origin.z = -dist
			var col:Color = note[3]
			if !fading or dist <= solid_until: col.a *= full_opacity
			else: col.a *= min(pow(linstep(fade_in_start,fade_in_end,dist),1.3) * plain_opacity,1.0)
			mm.set_instance_transform(i - first,nt)
			mm.set_instance_color(i - first,col)
		else: # already judged, then rewound by unpausing
			mm.set_instance_transform(i - first,HIDDEN)
		i += 1
	if i < count:
		next_ms = list[i][1]
		if i - first >= room: return -1 # out of instances
	else: next_ms = list[count - 1][1]
	return i - first

func _place_plain(i:int) -> bool:
	var note:Array = notes[i]
	var dist:float = plain_speed * (note[1] - ms)
	var slot:int = i - current_note
	if dist > spawn_distance or dist < -grid_pushback or note[2] != Globals.NSTATE_ACTIVE:
		note_mm.set_instance_transform(slot,HIDDEN)
		note_mm.set_instance_color(slot,Color(0,0,0,0))
		return false
	var nt:Transform = note[5]
	nt.origin.z = -dist
	var col:Color = note[3]
	if !fade_in_enabled: col.a *= plain_opacity
	elif dist > fade_in_end:
		col.a *= min(pow(linstep(fade_in_start,fade_in_end,dist),1.3) * plain_opacity,1.0)
	else: col.a *= min(plain_opacity,1.0)
	note_mm.set_instance_transform(slot,nt)
	note_mm.set_instance_color(slot,col)
	return true

var last_reposition_ms:float = -10000
var out_of_notes:bool = false
func reposition_notes(force:bool=false,rerun_start:int=-1):
	var rerun_required:bool = false
	$Label.text = ""
#	force = force or OS.has_feature("debug")
	if current_note == notes.size():
#		$Label.text += "out_of_notes\n"
		$Notes.multimesh.visible_instance_count = 0
		if asq: $ASq.multimesh.visible_instance_count = 0
		if Rhythia.note_spawn_effect: $SpawnEffect.multimesh.visible_instance_count = 0
		out_of_notes = true
		return false
	
	var note_passed:bool = false
	var is_first:bool = true
	
#	$Label.text += "ms: %s\n\n" % [ ms ]
#	$Label.text += "current: %s\n" % [ current_note ]
#	$Label.text += "total: %s\n" % [ notes.size() ]
#	$Label.text += "visible: %s\n" % [ $Notes.multimesh.visible_instance_count ]
	
	if last_reposition_ms > ms:
#		$Label.text += "rewind detected\n"
		print("rewind detected")
		for i in range(0, notes.size()):
			if notes[i][1] > ms:
				current_note = max(i - 1, 0)
				break
	
	last_reposition_ms = ms
	
	for i in range(max(current_note,rerun_start), notes.size()):
		var notems:float = notes[i][1]
		next_ms = notems
		# a judged note at the front needs nothing more, so don't go over it again each frame
		if !force and i == current_note and notes[i][2] != Globals.NSTATE_ACTIVE and ms >= notems:
			current_note = i + 1
			continue
		if plain and !force and notems > ms:
			var used:int = _place_upcoming(i)
			if used >= 0:
				$Notes.multimesh.visible_instance_count = used
				return note_passed
			rerun_required = true
			_set_capacity(int(min($Notes.multimesh.instance_count * 2, notes.size() + 1)))
			break
		if force:
#			if is_first: $Label.text += "force\n"
			note_reposition(i)
		else:
			if (_place_plain(i) if plain else note_reposition(i)) == false:
#				$Label.text += "(%s) reposition == false\n" % [ i ]
				$Notes.multimesh.visible_instance_count = i - current_note + 1
				if asq: $ASq.multimesh.visible_instance_count = i - current_note + 1
				if Rhythia.note_spawn_effect: $SpawnEffect.multimesh.visible_instance_count = i - current_note
				if ms < notems:
#					$Label.text += "(%s) note is end of visible area\n" % [ i ]
					if notes[i][2] == Globals.NSTATE_ACTIVE:
						return note_passed
		
		if (i - current_note + 2) > $Notes.multimesh.instance_count:
			rerun_required = true
			# doubling: each resize restarts the loop, so small steps froze dense parts
			_set_capacity(int(min($Notes.multimesh.instance_count * 2, notes.size() + 1)))
			break
		
		if ms < notems and is_first:
			is_first = false
#			$Label.text += "next_ms: %s\n" % [ notems ]
#			next_ms = notems
		elif ms >= notems and notes[i][2] == Globals.NSTATE_ACTIVE:
			var result = Rhythia.visual_mode or note_check_collision(i)

			if !result and (ms > notems + hit_window or pause_state == -1):
#				$Label.text += "MISS %s @ %s\n" % [ i, ms ]
#				note_passed = true
				# notes should not be in the hitwindow if the game is paused
				if !Rhythia.replaying and Rhythia.record_replays:
					Rhythia.replay.note_miss(i)
				notes[i][2] = Globals.NSTATE_MISS
				if Rhythia.play_miss_snd and !started.has("miss_snd"):
					started.miss_snd = 1
					if Rhythia.sfx_2d:
						$Miss2D.play()
					else:
						$Miss.transform = notes[i][5]
						$Miss.play()
				if Rhythia.show_miss_effect:
					var pos:Vector3 = Vector3(
						notes[i][5].origin.x,
						notes[i][5].origin.y,
						0.002
					)

					var effect = _new_effect("miss",missEffect)
					if effect: effect.spawn(self,pos,notes[i][3],miss_id,true)
				emit_signal("miss",notes[i][3])
				prev_ms = notems
			elif result:
#				$Label.text += "HIT %s @ %s\n" % [ i, ms ]
#				note_passed = true
				if !Rhythia.replaying and Rhythia.record_replays:
					Rhythia.replay.note_hit(i)
				notes[i][2] = Globals.NSTATE_HIT
#				if Rhythia.play_hit_snd and !Rhythia.ensure_hitsync:
#					var sfx
#					if Rhythia.sfx_2d:
#						sfx = $Hit2D.duplicate()
#						add_child(sfx)
#					else:
#						sfx = $Hit.duplicate()
#						add_child(sfx)
#						sfx.transform = notes[i][5]
#					sfx.connect("finished", sfx, "queue_free")
#					if Rhythia.hit_pitch: sfx.pitch_scale = rand_range(Rhythia.hit_pitch_min,Rhythia.hit_pitch_max)
				if Rhythia.play_hit_snd and started.get("hit_snd",0) < PER_FRAME:
					started.hit_snd = started.get("hit_snd",0) + 1
					SFXManager.play_hitsfx(notes[i][5])
				var pos:Vector3 = Vector3(
					$Cursor.global_transform.origin.x,
					$Cursor.global_transform.origin.y,
					0.002
				)
				if Rhythia.show_hit_effect and !Rhythia.visual_mode:
					if !Rhythia.hit_effect_at_cursor:
						pos.x = (global_transform * notes[i][5]).origin.x
						pos.y = (global_transform * notes[i][5]).origin.y

					var effect = _new_effect("hit",hitEffect)
					if effect: effect.spawn(get_parent(),pos,notes[i][3],hit_id,false)
				pause_locked = false
				emit_signal("hit",notes[i][3])
				var score:int = get_parent().hit(notes[i][3])
				if Rhythia.score_popup:
					var popup = _new_effect("score",scoreEffect)
					if popup: popup.spawn(get_parent(),pos,notes[i][3],score)

				prev_ms = notems
		elif ms > (notems + hit_window) + 100:
#			$Label.text += "PASS %s\n" % [ i ]
		
			current_note = i + 1
#	$Label.text += "last note is visible!"
	$Notes.multimesh.visible_instance_count = notes.size() - current_note
	if asq: $ASq.multimesh.visible_instance_count = notes.size() - current_note
	if Rhythia.note_spawn_effect: $SpawnEffect.multimesh.visible_instance_count = notes.size() - current_note
	
	if rerun_required: reposition_notes()
	return note_passed

var color_index:int = 0
var note_count:int = 0

func sort_note_nodes(a,b):
	return a.notems < b.notems

func sort_note_queue(a,b):
	return a[2] < b[2]

func spawn_notes(note_array:Array):
	note_array.sort_custom(self,"sort_note_queue")
	
	var nscale = 0.45 * Rhythia.note_size * (Rhythia.note_hitbox_size / 1.14)
	note_transform_scale = Vector3(nscale, nscale, nscale)
	
	next_ms = note_array[0][2]
	var colorset:Array = Rhythia.selected_colorset.colors
	for i in range(note_array.size()):
		var data:Array = note_array[i]
		if (data[2] >= Rhythia.start_offset):
			var note:Array = [
				Vector2(data[0], -data[1]), # position
				
				data[2], # notems
				
				Globals.NSTATE_ACTIVE, # state
				
				colorset[i % colorset.size()], # color
				
				Vector2( # chaos offset
					chaos_rng.randf_range(-1,1),
					chaos_rng.randf_range(-1,1)
				).normalized() * 2,
				
				Transform() # note transform
			]
			
			if Rhythia.mod_hardrock: note[0] = ((note[0] - Vector2(1,-1)) * (Rhythia.replay.hardrock_scale if Rhythia.replaying and Rhythia.replay.hardrock_scale > 0 else 1.35)) + Vector2(1,-1)
			if Rhythia.mod_mirror_x: note[0].x = 2 - note[0].x
			if Rhythia.mod_mirror_y: note[0].y = (-note[0].y) - 2
			note[5] = note[5].scaled(note_transform_scale)
			note[5].origin = Vector3(note[0].x,note[0].y,4)
			
			
			notes.append(note)
	
	_set_capacity(_needed_capacity())
	
	notes_loaded = true
	call_deferred("reposition_notes",true)


# The most notes that are ever on screen together, so nothing resizes mid-song
func _needed_capacity() -> int:
	var speed:float = approach_rate / speed_multi
	if speed <= 0: return int(min(notes.size() + 1, 2000))
	var window:float = (spawn_distance / speed) * 1000 + hit_window + 100
	var most:int = 0
	var first:int = 0
	for i in range(notes.size()):
		while notes[i][1] - notes[first][1] > window: first += 1
		most = int(max(most, i - first + 1))
	return int(max(35, most + 16))

func _set_capacity(count:int):
	$Notes.multimesh.instance_count = count
	if asq: $ASq.multimesh.instance_count = count
	if Rhythia.note_spawn_effect: $SpawnEffect.multimesh.instance_count = count

func _ready():
	if Rhythia.do_note_pushback:
		grid_pushback = pushback_defaults.do_pushback
	else:
		grid_pushback = pushback_defaults.never

	if Rhythia.speed_hitwindow:
		hit_window = Rhythia.get("hitwindow_ms") * speed_multi
	
	if Rhythia.mod_hardrock:
		hit_window = hit_window * 0.8

	$Note.speed_multi = speed_multi
	$Music.pitch_scale = speed_multi
	# reset any pitch shift
	if AudioServer.get_bus_effect_count(AudioServer.get_bus_index("Music")) > 0:
		AudioServer.remove_bus_effect(AudioServer.get_bus_index("Music"),0)
	if Rhythia.retain_song_pitch and not speed_multi == 1.0 :
		var shift = AudioEffectPitchShift.new()
		shift.pitch_scale = 1.0 / speed_multi
		AudioServer.add_bus_effect(AudioServer.get_bus_index("Music"),shift)
	$Miss.stream = Rhythia.miss_snd
#	$Hit.stream = Rhythia.hit_snd
	$Miss2D.stream = Rhythia.miss_snd
#	$Hit2D.stream = Rhythia.hit_snd
	SFXManager.setup()
	
	
	if !Rhythia.replaying and Rhythia.record_replays:
		Rhythia.replay = Replay.new()
		Rhythia.replay.start_recording(Rhythia.selected_song)
	
	chaos_rng.seed = hash(Rhythia.selected_song.id)
	earthquake_rng.seed = hash(Rhythia.selected_song.id)
	
	
	if Rhythia.mod_ghost:
		fade_out_enabled = true
		fade_out_start = ((18.0/50)*approach_rate)
		fade_out_end = ((6.0/50.0)*approach_rate)
		
	elif Rhythia.half_ghost:
		fade_out_enabled = true
		fade_out_start = ((12.0/50)*approach_rate)
		fade_out_end = ((3.0/50.0)*approach_rate)
		fade_out_base = 0.8
	
	if Rhythia.mod_nearsighted:
		fade_in_enabled = true
		fade_in_start = ((30.0/50.0)*approach_rate)
		fade_in_end = ((5.0/50.0)*approach_rate)
	else:
		fade_in_enabled = Rhythia.get("fade_length") != 0
		if Rhythia.get("fade_length") != 0: 
			fade_in_start = Rhythia.get("spawn_distance")
			fade_in_end = Rhythia.get("spawn_distance")*(1.0 - Rhythia.get("fade_length"))
	
	
	$Notes.multimesh = MultiMesh.new()
	$Notes.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	$Notes.multimesh.color_format = MultiMesh.COLOR_FLOAT
	$Notes.multimesh.instance_count = 1
	if asq:
		$ASq.multimesh = MultiMesh.new()
		$ASq.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		$ASq.multimesh.color_format = MultiMesh.COLOR_8BIT
		$ASq.multimesh.mesh = QuadMesh.new()
		$ASq.multimesh.mesh.size = Vector2(3.35,3.35)
		$ASq.multimesh.mesh.surface_set_material(0,asq_mat)
		$ASq.multimesh.instance_count = 1
	else:
		$ASq.visible = false
	
	
	var mesh:Mesh
	if "user://" in Rhythia.selected_mesh.path:
		var m = ObjParse.load_obj(Rhythia.selected_mesh.path)
		if m != null:
			mesh = m
		else:
			mesh = load("res://assets/blocks/rounded.obj")
	else:
		mesh = load(Rhythia.selected_mesh.path)
	
	
	var img = Globals.imageLoader.load_if_exists("user://note")
	if img:
		note_solid_mat.set_shader_param("image",img)
		note_transparent_mat.set_shader_param("image",img)
		note_solid_mat.set_shader_param("use_image",true)
		note_transparent_mat.set_shader_param("use_image",true)
	
	mesh.surface_set_material(0,note_solid_mat)
	if mesh.get_surface_count() > 1:
		mesh.surface_set_material(1,note_transparent_mat)
	if mesh.get_surface_count() > 2:
		mesh.surface_set_material(2,note_solid_mat)
		
	$Notes.multimesh.mesh = mesh
	_setup_plain()
	
	# setup for effects (user://hit and user://miss images)
	if hitEffect.has_method("setup"): hitEffect.setup(hit_id,false)
	hitEffect.visible = false
	add_child(hitEffect)
	
	if missEffect.has_method("setup"): missEffect.setup(miss_id,true)
	missEffect.visible = false
	add_child(missEffect)
	
	# force everything to be loaded now
	yield(get_tree(),"idle_frame")
	hitEffect.duplicate().spawn(get_parent(),Vector3(0,0,-400),Color(1,1,1),hit_id,false)
	missEffect.duplicate().spawn(self,Vector3(0,0,-400),Color(1,1,1),miss_id,true)
	$Notes.multimesh.set_instance_color(0,Color(0,0,0,0))
	$Notes.multimesh.set_instance_transform(0,Transform())
	if asq:
		$ASq.multimesh.set_instance_color(0,Color(0,0,0,0))
		$ASq.multimesh.set_instance_transform(0,Transform())
	if Rhythia.note_spawn_effect:
		$SpawnEffect.multimesh.set_instance_transform(0, Transform(Basis(), Vector3(0, 0, 10)))
		$SpawnEffect.multimesh.set_instance_color(0, Color(0,0,0,0))
	$Note.visible = true
	$Note.transform.origin = Vector3(0,0,-400)
	yield(get_tree(),"idle_frame")
	$Note.visible = false
	
	# Precache notes
#	if Rhythia.visual_mode: # Precache a bunch of notes, because we're probably going to need them
#		for i in range(800):
#			var n = $Note.duplicate()
#			noteCache.append(n)
##			add_child(n)
#	else:
#		for i in range(25):
#			var n = $Note.duplicate()
#			noteCache.append(n)

var music_started:bool = false
const cursor_offset = Vector3(1,-1,0)
onready var cam:Camera = get_node("../..").get_node("Camera")
var hlpower = (0.1 * Rhythia.get("parallax"))
onready var Grid = get_node("../HUD")

func do_half_lock():
	var cursorpos = $Cursor.transform.origin
	if Rhythia.follow_drift_cursor:
		cursorpos += $Cursor/Mesh2.transform.origin
	var centeroff = cursorpos - cursor_offset
	var hlm = 0.25
	var uim = Rhythia.get("ui_parallax") * 0.1
	var grm = Rhythia.get("grid_parallax") * 0.1
	cam.transform.origin = Vector3(
		centeroff.x*hlpower*hlm, centeroff.y*hlpower*hlm, 3.75
	)
	Grid.transform.origin = Vector3(
		-centeroff.x*hlm*uim, -centeroff.y*hlm*uim, Grid.transform.origin.z
	)
	transform.origin = Vector3(
		-(centeroff.x*hlm*grm)-1, -(centeroff.y*hlm*grm)+1, 0
	)

var sh:Vector2 = Vector2(-0.5,-0.5)
var edgec:float = 0
func do_spin():
	var centeroff = get_node("../..").get_node("SpinPos").global_transform.origin + cursor_offset
	
	var cx = centeroff.x
	var cy = -centeroff.y
	cx = clamp(cx, (0 + sh.x + edgec), (3 + sh.x - edgec))
	cy = clamp(cy, (0 + sh.y + edgec), (3 + sh.y - edgec))
	centeroff.x = cx - cursor_offset.x
	centeroff.y = -cy - cursor_offset.y
	
	var hlm = 0.25
	var uim = Rhythia.get("ui_parallax") * 0.1
	var grm = Rhythia.get("grid_parallax") * 0.1
	Grid.transform.origin = Vector3(
		-centeroff.x*hlm*uim, -centeroff.y*hlm*uim, Grid.transform.origin.z
	)
	transform.origin = Vector3(
		-(centeroff.x*hlm*grm)-1, -(centeroff.y*hlm*grm)+1, 0
	)

func do_vr_cursor():
	var centeroff = Rhythia.vr_player.primary_ray.get_collision_point() + cursor_offset
	
	var cx = centeroff.x
	var cy = -centeroff.y
	cx = clamp(cx, (0 + sh.x + edgec), (3 + sh.x - edgec))
	cy = clamp(cy, (0 + sh.y + edgec), (3 + sh.y - edgec))
	centeroff.x = cx - cursor_offset.x
	centeroff.y = -cy - cursor_offset.y
	
	var hlm = 0.25
	var uim = Rhythia.get("ui_parallax") * 0.1
	var grm = Rhythia.get("grid_parallax") * 0.1
	cam.transform.origin = Vector3(
		centeroff.x*hlpower, centeroff.y*hlpower, 3.735
	)
	Grid.transform.origin = Vector3(
		-centeroff.x*hlm*uim, -centeroff.y*hlm*uim, Grid.transform.origin.z
	)
	transform.origin = Vector3(
		-(centeroff.x*hlm*grm)-1, -(centeroff.y*hlm*grm)+1, 0
	)
	get_node("Cursor").transform.origin = centeroff + cursor_offset

func comma_sep(number):
	var string = str(number)
	var mod = string.length() % 3
	var res = ""
	
	for i in range(0, string.length()):
		if i != 0 && i % 3 == mod:
			res += ","
		res += string[i]
	
	return res

var spawn_ms_dist:float = ((max(Rhythia.get("spawn_distance") / Rhythia.get("approach_rate"),0.6) * 1000) + 500)

func do_note_queue():
	pass
	#	var rem:int = 0
	#	for n in noteQueue:
	#		if n[2] <= (ms + (spawn_ms_dist * speed_multi)):
	#			rem += 1
	#
	#			spawn_note(n)
	#			noteQueue.remove(noteQueue.find(n))
	#		else:
	#			break


var rec_t:float = 0
var rms:float = 0
var rec_interval:float = 12
var pause_state:float = 0
var pause_cooldown:float = 0
var pause_ms:float = 0
var replay_unpause:bool = false
var can_skip:bool = ((next_ms-prev_ms) > 5000) and (next_ms >= max(ms+(3000*speed_multi),1100*speed_multi))
var ms_offset:float = 0

var replay_sig:Array = []
var last_usec = OS.get_ticks_usec()

func _set_rec_interval(delta:float):
	var newpos = $Cursor.transform.origin
	var diff = last_cursor_position.distance_to(newpos)/delta
	
	var min_interval = 30
	var max_interval = 144
	match Rhythia.record_limit:
		1:
			min_interval = 60
			max_interval = 240
	if Engine.target_fps != 0:
		max_interval = min(max_interval,Engine.target_fps)
		min_interval = min(min_interval,max_interval)
	var target_interval = min_interval+((diff/12)*(max_interval-min_interval))
	var new_interval = rec_interval
	if rec_interval != target_interval:
		match Rhythia.record_mode:
			0:
				new_interval = target_interval
			1:
				if target_interval > rec_interval: new_interval += (target_interval-rec_interval) * (delta / 0.2)
				else: new_interval += (target_interval-rec_interval) * (delta / 2)
			2:
				if target_interval > rec_interval: new_interval += (target_interval-rec_interval) * (delta / 2)
				else: new_interval = target_interval
	rec_interval = clamp(new_interval,min_interval,max_interval)
	
	last_cursor_position = newpos

func _process(delta:float):
	var u = OS.get_ticks_usec()
	delta = float(u - last_usec) / 1_000_000.0
	last_usec = u
	started.clear()
	
	if Rhythia.vr: do_vr_cursor()
	elif Rhythia.get("cam_unlock"): do_spin()
	else: do_half_lock()
	
	_set_rec_interval(delta)
	
	if active and notes_loaded:
		if !notes_loaded: return
		can_skip = ((next_ms-prev_ms) > 5000) and (next_ms >= max(ms+(3000*speed_multi),1100*speed_multi)) and ($Notes.multimesh.visible_instance_count <= 1)
		
		$Cursor.can_switch_move_modes = (ms < Rhythia.music_offset)
		
		if !Rhythia.replaying:
			if Input.is_action_just_released("pause"):
				if pause_state > 0:
					pause_state = -1
					ms = pause_ms# - (750 * speed_multi)
					if Rhythia.record_replays:
						Rhythia.replay.store_sig(rms,Globals.RS_CANCEL_UNPAUSE)
					emit_signal("ms_change",ms)
					$Music.stop()
			elif Input.is_action_just_pressed("pause"):
				if pause_state == 0 and can_skip:
					var prev_ms = ms
					if Rhythia.record_replays:
						Rhythia.replay.store_sig(rms,Globals.RS_SKIP)
					ms = next_ms - 1000 - (1000*speed_multi)
					pause_locked = true
					emit_signal("ms_change",ms)
					do_note_queue()
#					if (ms + Rhythia.music_offset) >= Rhythia.start_offset:
#						$Music.play((ms + Rhythia.music_offset)/1000)
#						music_started = true
				else:
					if pause_state == 0 and (ms > (1000 * speed_multi) and ms < get_parent().last_ms) and pause_cooldown == 0 and !pause_locked and !Rhythia.disable_pausing:
						print("PAUSED AT MS %.0f" % ms)
						if Rhythia.record_replays:
							Rhythia.replay.store_pause(rms)
						Rhythia.song_end_pause_count += 1
						pause_state = -1
			#			ms -= 750
						emit_signal("ms_change",ms)
						pause_ms = ms# + (750 * speed_multi)
						$Music.stop()
						get_parent().combo_level = 1
						get_parent().lvl_progress = 0
						get_parent().update_hud()
					elif pause_state != 0:
						if Rhythia.record_replays:
							Rhythia.replay.store_sig(rms,Globals.RS_START_UNPAUSE)
						pause_state = 1
						ms = pause_ms - (pause_state * (750 * speed_multi))
						emit_signal("ms_change",ms)
						$Music.volume_db = -30
						$Music.play(ms/1000)
			if Input.is_action_pressed("pause") and pause_state > 0:
				var prev_state = pause_state
				pause_state = max(pause_state - (delta/0.75), 0)
				$Music.volume_db = min($Music.volume_db + (delta * 30), 0)
				if pause_state == 0:
		#				print("YEAH baby that's what i've been waiting for")
					if (prev_state != pause_state) and Rhythia.record_replays:
						Rhythia.replay.store_sig(rms,Globals.RS_FINISH_UNPAUSE)
					$Music.volume_db = 0
					pause_state = 0
					pause_cooldown = 1
			elif pause_state == 0:
				 pause_cooldown = max(pause_cooldown - delta, 0)
		elif Rhythia.replay.sv != 1:
			var should_pause:bool = false
			var should_giveup:bool = false
			var should_skip:bool = false
			var just_started_unpause:bool = false
			var just_cancelled_unpause:bool = false
			var should_end_unpause:bool = false
			if replay_sig.size() != 0:
				print(replay_sig)
			for s in replay_sig:
				if s[1] == Globals.RS_PAUSE: should_pause = true
				elif s[1] == Globals.RS_GIVEUP: should_giveup = true
				elif s[1] == Globals.RS_SKIP: should_skip = true
				elif s[1] == Globals.RS_START_UNPAUSE:
					just_started_unpause = true
					replay_unpause = true
				elif s[1] == Globals.RS_CANCEL_UNPAUSE:
					just_cancelled_unpause = true
					replay_unpause = false
				elif s[1] == Globals.RS_FINISH_UNPAUSE:
					should_end_unpause = true

			if should_skip:
				var prev_ms = ms
				if Rhythia.record_replays:
					Rhythia.replay.store_sig(rms,Globals.RS_SKIP)
				ms = next_ms - 1000 - (1000*speed_multi)
				emit_signal("ms_change",ms)
				do_note_queue()
				if (ms + Rhythia.music_offset) >= Rhythia.start_offset:
					$Music.play((ms + Rhythia.music_offset)/1000)
					music_started = true
			if just_cancelled_unpause:
				pause_state = -1
				ms = pause_ms# - (750 * speed_multi)
				Rhythia.replay.store_sig(rms,Globals.RS_CANCEL_UNPAUSE)
				emit_signal("ms_change",ms)
				$Music.stop()
			elif should_pause:
				print("PAUSED AT MS %.0f" % ms)
				if Rhythia.record_replays:
					Rhythia.replay.store_sig(rms,Globals.RS_PAUSE)
				Rhythia.song_end_pause_count += 1
				pause_state = -1
	#			ms -= 750
				emit_signal("ms_change",ms)
				pause_ms = ms# + (750 * speed_multi)
				$Music.stop()
				get_parent().combo_level = 1
				get_parent().lvl_progress = 0
				get_parent().update_hud()
			elif just_started_unpause:
	#				print("YEAH baby that's what i've been waiting for")
	#				print(pause_ms)
				pause_state = 1
				ms = pause_ms - (pause_state * (750 * speed_multi))
				emit_signal("ms_change",ms)
				$Music.volume_db = -30
				$Music.play((ms + Rhythia.music_offset)/1000)
			if replay_unpause and pause_state >= 0:
				pause_state = max(pause_state - (delta/0.75), 0)
				$Music.volume_db = min($Music.volume_db + (delta * 30), 0)
				if should_end_unpause:
		#				print("YEAH baby that's what i've been waiting for")
					$Music.volume_db = Rhythia.music_volume_db
					pause_state = 0
			if should_giveup: get_parent().end(Globals.END_GIVEUP)
		
		rms += delta * 1000
		rec_t += delta
		if pause_state == 0 or (pause_state > 0 and (Input.is_action_pressed("pause") or replay_unpause)):
			ms += delta * 1000 * speed_multi
			emit_signal("ms_change",ms)
			do_note_queue()
			if (ms + Rhythia.music_offset) >= Rhythia.start_offset and !music_started:
				$Music.play((ms + Rhythia.music_offset)/1000)
				music_started = true
		
		if Rhythia.replaying:
			replay_sig = Rhythia.replay.get_signals(rms)
		
		emit_signal("timer_update",ms,can_skip)
		
		if $Music.playing and !Rhythia.disable_desync:
			var playback_pos:float = $Music.get_playback_position()*1000.0
			if abs(playback_pos - (ms + Rhythia.music_offset)) > (100 * max(speed_multi, 1.0)):
				if Rhythia.desync_alerts:
					Globals.notify(
						Globals.NOTIFY_WARN,
						"Audio was desynced by %.2f ms, correcting." % [playback_pos - (ms + Rhythia.music_offset)],
						"Music Sync Correction"
					)
				$Music.play((ms + Rhythia.music_offset)/1000.0)
		
		var rn_res:bool = reposition_notes()
		if !Rhythia.replaying and Rhythia.record_replays:
			var should_write_pos:bool = rn_res
			var ri = 1/round(max(32,rec_interval))
			if pause_state == -1: ri /= 3
			if rn_res or rec_t >= ri:
				rec_t = 0
				should_write_pos = true
				Rhythia.replay.store_cursor_pos(rms,$Cursor.rpos.x,$Cursor.rpos.y)
		
		if Rhythia.rainbow_grid:
			$Inner.get("material/0").albedo_color = Color.from_hsv(Rhythia.rainbow_t*0.1,0.65,1)
			$Outer.get("material/0").albedo_color = Color.from_hsv(Rhythia.rainbow_t*0.1,0.65,1)


# Where a replay is when the map time first reaches target. Own replays are
# clocked in real time (rms) and their pauses and skips move map time about, so
# this walks those events from the start. min_rms keeps forward seeks forward.
func replay_state_at(target:float,min_rms:float) -> Dictionary:
	var state = {rms = 0.0, ms = Rhythia.start_offset - (3000 * speed_multi), pause_state = 0,
		pause_ms = 0.0, unpause_rms = 0.0, pauses = 0, marks = [], next = 0}
	state.furthest = state.ms
	var triggers:Array = Rhythia.replay.triggers
	while true:
		var event = triggers[state.next] if state.next < triggers.size() else null
		var until:float = event[0] if event else INF
		if state.pause_state >= 0: # playing, or counting down to unpause
			var reached = state.rms + max(target - state.ms,0) / speed_multi
			if reached <= until and reached >= min_rms:
				_run_to(state,reached)
				return state
		if event == null: # paused for good, or already past the target
			if state.pause_state >= 0: _run_to(state,max(state.rms,min_rms))
			return state
		if event[1] == Globals.RS_GIVEUP: # stop just short, so it plays out
			_run_to(state,max(state.rms,until - 1))
			return state
		_run_to(state,until)
		state.next += 1
		match int(event[1]):
			Globals.RS_PAUSE:
				state.pause_state = -1
				state.pause_ms = state.ms
				state.marks.append(state.ms)
				state.pauses += 1
			Globals.RS_START_UNPAUSE:
				state.pause_state = 1
				state.unpause_rms = state.rms
				state.ms = state.pause_ms - (750 * speed_multi)
			Globals.RS_CANCEL_UNPAUSE:
				state.pause_state = -1
				state.ms = state.pause_ms
			Globals.RS_FINISH_UNPAUSE:
				state.pause_state = 0
			Globals.RS_SKIP:
				var before:float = state.ms
				for note in notes:
					if note[1] > state.ms:
						state.ms = note[1] - 1000 - (1000 * speed_multi)
						break
				state.furthest = max(state.furthest,state.ms)
				if state.ms >= target and state.rms >= min_rms:
					if before < target: state.skipped = [before,state.ms] # target is inside the gap
					return state
	return state

func _run_to(state:Dictionary,rms_to:float):
	if state.pause_state >= 0:
		state.ms += (rms_to - state.rms) * speed_multi
		state.furthest = max(state.furthest,state.ms)
	if state.pause_state > 0:
		state.pause_state = max(1 - (rms_to - state.unpause_rms) / 750.0,0)
	state.rms = rms_to

# Which notes have been judged by then, as [time, was hit]
func _judged(state:Dictionary) -> Array:
	var out:Array = []
	var paused_at:float = state.marks.max() if !state.marks.empty() else -INF
	for i in range(notes.size()):
		var time:float = notes[i][1]
		notes[i][2] = Globals.NSTATE_ACTIVE
		if time > state.furthest: continue
		var hit = Rhythia.visual_mode or Rhythia.replay.should_hit(i)
		if hit: notes[i][2] = Globals.NSTATE_HIT
		elif time + hit_window < state.furthest or time <= paused_at: notes[i][2] = Globals.NSTATE_MISS
		else: continue
		out.append([time,hit])
	return out

func seek(target:float,direction:int):
	var last:float = get_parent().last_ms
	if direction > 0 and ms >= last: return # nothing further on
	target = min(target,last)
	var min_rms:float = rms if direction > 0 else 0.0
	var state = replay_state_at(target,min_rms)
	if direction < 0 and state.has("skipped"):
		# going back into a skipped break would only skip again, so count the time
		# still owed from before the break
		var owed = (ms - target) - max(ms - state.skipped[1],0)
		state = replay_state_at(state.skipped[0] - max(owed,1000),0.0)
	var fatal:float = get_parent().recount(_judged(state),state.marks)
	if fatal >= 0: # past the death: go to the fatal note and let it happen
		state = replay_state_at(fatal,0.0)
		get_parent().recount(_judged(state),state.marks)
	
	ms = min(state.ms,last)
	rms = state.rms
	pause_state = state.pause_state
	pause_ms = state.pause_ms
	replay_unpause = state.pause_state > 0
	replay_sig = []
	Rhythia.replay.next_trigger = state.next
	Rhythia.song_end_pause_count = state.pauses
	if Rhythia.replay.autoplayer: Rhythia.replay.dance = BouncyDanceMover.new(Rhythia.replay.song)
	
	current_note = 0
	while current_note < notes.size() and notes[current_note][1] + hit_window + 100 < ms:
		current_note += 1
	out_of_notes = current_note == notes.size()
	last_reposition_ms = ms
	
	$Music.stop()
	$Music.volume_db = Rhythia.music_volume_db
	music_started = (ms + Rhythia.music_offset) >= Rhythia.start_offset
	if music_started and pause_state >= 0:
		$Music.play((ms + Rhythia.music_offset)/1000)
		$Music.stream_paused = get_tree().paused
	
	# redraw now, as nothing here runs while the viewer has the replay paused
	$Cursor.snap_to_replay()
	if Rhythia.get("cam_unlock"):
		get_node("../..").get_node("Camera")._process(0)
		do_spin()
	else: do_half_lock()
	reposition_notes()
	last_usec = OS.get_ticks_usec()

func _exit_tree():
	# Remove anything sitting outside of the tree
	scoreEffect.queue_free()
	for n in noteCache:
		n.queue_free()
