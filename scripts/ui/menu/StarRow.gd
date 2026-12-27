extends HBoxContainer

# A star rating badge, then "01:55 - 120 RP max"
const StarBadge = preload("res://scripts/ui/menu/StarBadge.gd")

var badge:Control
var label:Label

func _init():
	add_constant_override("separation",8)
	badge = StarBadge.new()
	add_child(badge)
	label = Label.new()
	add_child(label)

func show_rating(rating:float,time:String,font:Font,suffix:String=""):
	badge.set_stars(rating,16)
	label.add_font_override("font",font)
	label.text = time + suffix
