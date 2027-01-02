extends Reference
# Settings that decide how hard the GPU works

const LocalRatings = preload("res://scripts/LocalRatings.gd")

# On unless turned off in Settings: no anti-aliasing, for much less GPU work
static func low_gpu() -> bool:
	return LocalRatings.get_setting("low_gpu",true)

static func apply(viewport:Viewport):
	viewport.msaa = Viewport.MSAA_DISABLED if low_gpu() else Viewport.MSAA_2X
	# HDR stays on: backgrounds look wrong without it, even with glow off
	viewport.hdr = true
