class_name SwarmPalette
extends RefCounted
## Monochrome palette and type for the swarm study. Warm near-black ground, bone ink, greys for rules.

const GROUND := Color("0d0d0c")
const FIELD := Color("121211")
const RULE := Color("2c2b28")
const RULE_STRONG := Color("47463f")
const MUTED := Color("85837b")
const TEXT := Color("d9d7cf")
const INK := Color("ebe9e1")
const HEAT_HIGH := Color("34332f")
const HEAT_LINE := Color("5e5c55")

const FONT_REGULAR := preload("res://demo/fonts/JetBrainsMono-Regular.ttf")
const FONT_BOLD := preload("res://demo/fonts/JetBrainsMono-Bold.ttf")


## 12345678 -> "12 345 678" (thin spacing reads better than commas in a mono HUD).
static func group(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = " " + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out
