extends CheckBox

const Graphics = preload("res://scripts/Graphics.gd")

func _ready():
	pressed = Graphics.low_gpu()
	Graphics.apply(get_tree().root)
	connect("toggled",self,"_toggled_low_gpu")

func _toggled_low_gpu(on:bool):
	Graphics.LocalRatings.set_setting("low_gpu",on)
	Graphics.apply(get_tree().root)
