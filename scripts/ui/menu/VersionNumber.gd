extends Label

func _ready():
	text = "Cunevia [%s]" % ProjectSettings.get_setting("application/config/version")
