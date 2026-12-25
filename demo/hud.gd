class_name SwarmHud
extends Control
## Performance and state panel of the swarm study. Everything is drawn with draw_string in one mono face:
## labels in small spaced capitals, values in bone ink, and one inverted block for the replay verdict.

const X := 1240.0
const W := 340.0
const GRAPH_H := 58.0

var data: Dictionary = {}
var _label_font: FontVariation


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = Vector2.ZERO
	size = Vector2(1600, 900)
	_label_font = FontVariation.new()
	_label_font.base_font = SwarmPalette.FONT_BOLD
	_label_font.spacing_glyph = 2


func show_data(d: Dictionary) -> void:
	data = d
	queue_redraw()


func _draw() -> void:
	if data.is_empty():
		return
	var reg: Font = SwarmPalette.FONT_REGULAR
	var bold: Font = SwarmPalette.FONT_BOLD
	var y := 40.0
	draw_string(bold, Vector2(X, y), "RONIN SIM", HORIZONTAL_ALIGNMENT_LEFT, -1, 24, SwarmPalette.INK)
	draw_string(reg, Vector2(X, y + 20), "SWARM STUDY 01", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, SwarmPalette.MUTED)
	draw_string(reg, Vector2(X, y + 20), "deterministic · 30 Hz", HORIZONTAL_ALIGNMENT_RIGHT, W, 12, SwarmPalette.MUTED)
	y += 36.0
	_rule(y)

	y += 26.0
	_label("TICK", y)
	draw_string(reg, Vector2(X, y + 2), "%07d" % int(data.tick), HORIZONTAL_ALIGNMENT_RIGHT, W, 22, SwarmPalette.INK)
	y += 20.0
	var state_text := "paused" if data.paused else ("%.2fx real time" % float(data.speed))
	_small("α %.2f · %s · catch-up cap %d ticks" % [float(data.alpha), state_text, int(data.max_steps)], y)
	y += 24.0
	_label("AGENTS", y)
	draw_string(reg, Vector2(X, y + 2), SwarmPalette.group(int(data.agents)), HORIZONTAL_ALIGNMENT_RIGHT, W, 22, SwarmPalette.INK)
	y += 20.0
	_small("grid %d × %d cells of 16 u · %.1f per cell" % [int(data.grid_cols), int(data.grid_rows), float(data.per_cell)], y)
	y += 16.0
	_rule(y)

	y += 24.0
	_label("MS PER TICK", y)
	_small_right("median of last 60", y)
	y += 22.0
	var rows := [["total", data.ms_total], ["grid rebuild", data.ms_grid], ["flow field", data.ms_field],
		["agents", data.ms_agents], ["events", data.ms_events], ["state hash", data.ms_hash], ["gpu upload", data.ms_upload]]
	for r in rows:
		var big: bool = r[0] == "total"
		draw_string(reg, Vector2(X, y), r[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, SwarmPalette.TEXT if big else SwarmPalette.MUTED)
		draw_string(bold if big else reg, Vector2(X, y), "%.2f" % float(r[1]), HORIZONTAL_ALIGNMENT_RIGHT, W, 13, SwarmPalette.INK if big else SwarmPalette.TEXT)
		y += 18.0
	y += 6.0
	_graph(y, data.history)
	y += GRAPH_H + 18.0
	_small("frame %.1f ms · %d fps · clock dropped %.2f s" % [float(data.frame_ms), int(data.fps), float(data.dropped)], y)
	y += 14.0
	_rule(y)

	y += 24.0
	_label("PROBE", y)
	_small_right(data.probe_text, y)
	y += 22.0
	_label("EVENTS", y)
	_small_right(data.events_text, y)
	y += 22.0
	_label("STATE", y)
	_small_right(data.checksum_text, y)
	y += 18.0
	_small_right(data.snapshot_text, y)
	y += 14.0
	_rule(y)

	y += 24.0
	_label("REPLAY", y)
	_small_right(data.replay_text, y)
	y += 24.0
	_verdict(y)
	y += 46.0
	_rule(y)

	var keys := ["move  probe       click  shock      space  pause",
		"1  2 500    2  10 000    3  20 000    4  40 000",
		"H  heat    D  dots    V  verify    X  inject desync",
		"F5  save snapshot     F9  load snapshot"]
	y = 900.0 - 18.0 * keys.size() - 4.0
	for line in keys:
		draw_string(reg, Vector2(X, y), line, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, SwarmPalette.MUTED)
		y += 18.0


func _label(text: String, y: float) -> void:
	draw_string(_label_font, Vector2(X, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, SwarmPalette.MUTED)


func _small(text: String, y: float) -> void:
	draw_string(SwarmPalette.FONT_REGULAR, Vector2(X, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, SwarmPalette.MUTED)


func _small_right(text: String, y: float) -> void:
	draw_string(SwarmPalette.FONT_REGULAR, Vector2(X, y), text, HORIZONTAL_ALIGNMENT_RIGHT, W, 11, SwarmPalette.TEXT)


func _rule(y: float) -> void:
	draw_line(Vector2(X, y), Vector2(X + W, y), SwarmPalette.RULE, 1.0)


## Tick-time history: one bar per tick, scaled to a round number of milliseconds above the 90th
## percentile, so one long tick (a 30 000 agent spawn) does not flatten the rest; such bars are capped.
func _graph(y: float, history: PackedFloat64Array) -> void:
	var sorted := history.duplicate()
	sorted.sort()
	var p90 := sorted[int(0.9 * (sorted.size() - 1))] if sorted.size() > 0 else 0.0
	var scale_ms := 4.0
	while scale_ms < p90 * 1.25:
		scale_ms *= 2.0
	draw_rect(Rect2(X, y, W, GRAPH_H), SwarmPalette.FIELD, true)
	for g: float in [0.5, 1.0]:
		var gy := y + GRAPH_H - GRAPH_H * g
		draw_line(Vector2(X, gy), Vector2(X + W, gy), SwarmPalette.RULE, 1.0)
	draw_string(SwarmPalette.FONT_REGULAR, Vector2(X + 3, y + 10), "%d ms" % int(scale_ms), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, SwarmPalette.MUTED)
	draw_string(SwarmPalette.FONT_REGULAR, Vector2(X + 3, y + GRAPH_H * 0.5 + 10), "%d" % int(scale_ms * 0.5), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, SwarmPalette.MUTED)
	var n := history.size()
	if n == 0:
		return
	var step := W / 180.0
	var x0 := X + W - step * n
	var bar := SwarmPalette.TEXT
	bar.a = 0.7
	for i in n:
		var h := clampf(history[i] / scale_ms, 0.0, 1.0) * GRAPH_H
		var x := x0 + step * i
		draw_line(Vector2(x, y + GRAPH_H), Vector2(x, y + GRAPH_H - h), bar, maxf(1.0, step - 0.6))
		if history[i] > scale_ms:
			draw_line(Vector2(x, y), Vector2(x, y + 3.0), SwarmPalette.INK, maxf(1.0, step - 0.6))


## Replay verdict: an inverted block (bone on ink) so it reads at a glance in a monochrome panel.
func _verdict(y: float) -> void:
	var state: String = data.verify_state
	var reg: Font = SwarmPalette.FONT_REGULAR
	var bold: Font = SwarmPalette.FONT_BOLD
	match state:
		"idle":
			var t: String = data.verify_text
			if t.is_empty():
				t = "press V to re-simulate the recording and compare"
			draw_string(reg, Vector2(X, y), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, SwarmPalette.MUTED)
		"running":
			var p := float(data.verify_progress)
			draw_rect(Rect2(X, y - 12, W, 16), SwarmPalette.RULE, false, 1.0)
			draw_rect(Rect2(X + 2, y - 10, (W - 4) * p, 12), SwarmPalette.MUTED, true)
			draw_string(reg, Vector2(X, y + 18), data.verify_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, SwarmPalette.TEXT)
			draw_string(reg, Vector2(X, y + 32), data.verify_detail, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, SwarmPalette.MUTED)
		"match", "desync":
			var word := "MATCH" if state == "match" else "DESYNC"
			var bw := 78.0
			if state == "match":
				draw_rect(Rect2(X, y - 14, bw, 20), SwarmPalette.INK, true)
				draw_string(bold, Vector2(X, y + 1), word, HORIZONTAL_ALIGNMENT_CENTER, bw, 13, SwarmPalette.GROUND)
			else:
				draw_rect(Rect2(X, y - 14, bw, 20), SwarmPalette.INK, false, 2.0)
				draw_string(bold, Vector2(X, y + 1), word, HORIZONTAL_ALIGNMENT_CENTER, bw, 13, SwarmPalette.INK)
			draw_string(reg, Vector2(X + bw + 10, y), data.verify_text, HORIZONTAL_ALIGNMENT_LEFT, W - bw - 10, 11, SwarmPalette.TEXT)
			draw_string(reg, Vector2(X + bw + 10, y + 14), data.verify_detail, HORIZONTAL_ALIGNMENT_LEFT, W - bw - 10, 11, SwarmPalette.MUTED)
