extends Reference

# Original menu look, plus a highlight when hovering a button
static func apply(_menu:Node):
	var theme:Theme = load("res://uitheme.tres")
	for type in ["Button","OptionButton","MenuButton"]:
		var source = "hover" if theme.has_stylebox("hover",type) else "normal"
		if !theme.has_stylebox(source,type): continue
		var box = theme.get_stylebox(source,type)
		if box is StyleBoxFlat:
			box = box.duplicate()
			box.border_color = Color("#4f8cff")
			box.set_border_width_all(2)
			theme.set_stylebox("hover",type,box)
