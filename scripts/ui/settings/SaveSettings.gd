extends Button

func _pressed():
	Rhythia.save_settings()

func _exit_tree():
	Rhythia.save_settings()

func _ready():
	visible = false # settings save automatically
