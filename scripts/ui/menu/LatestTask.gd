extends Node
# One background thread. While it is busy only the newest request is kept,
# so clicking through maps quickly never piles up work.

signal done(key,result)
var thread:Thread = Thread.new()
var queued = null
var running_key

# target.method(arg) runs on the thread. Returns the key of a request it replaced.
func start(key,target:Object,method:String,arg):
	var dropped = queued[0] if queued != null else null
	queued = [key,target,method,arg]
	set_process(true)
	return dropped

func cancel():
	queued = null
	running_key = null

func _process(_delta):
	if thread.is_active():
		if thread.is_alive(): return
		var result = thread.wait_to_finish()
		if running_key != null: emit_signal("done",running_key,result)
	if queued != null:
		running_key = queued[0]
		thread.start(queued[1],queued[2],queued[3])
		queued = null
	elif !thread.is_active():
		set_process(false)

func _exit_tree():
	if thread.is_active(): thread.wait_to_finish()
