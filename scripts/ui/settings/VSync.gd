extends CheckBox

func _pressed():
	if pressed != OS.vsync_enabled:
		OS.vsync_enabled = pressed

func _ready():
	call_deferred("_add_low_gpu")
	pressed = OS.vsync_enabled

# A second checkbox beside this one, looking the same
func _add_low_gpu():
	var box = duplicate(0)
	box.name = "LowGPU"
	box.text = "Low GPU mode"
	box.hint_tooltip = "Turns off anti-aliasing"
	box.set_script(preload("res://scripts/ui/settings/LowGPU.gd"))
	get_parent().add_child_below_node(self,box)
