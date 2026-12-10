class_name SchematicCanvas
extends Node2D
## Draws the schematic in the 90s pre-rendered CGI style (see PartArt, part.gdshader).
## Layers, back to front: backdrop shader, wires + junctions, parts (one PartView
## each), ghosts (stamp / drag previews), overlay (selection, cursor, warnings).
## Call refresh() after anything changes.

const CELL := PartArt.CELL
## Drawable/scrollable area in grid cells.
const BOUNDS := Rect2i(-16, -12, 96, 72)
const BACKDROP_SHADER := preload("res://scenes/workbench/backdrop.gdshader")

const WIRE_WIDTH := 4.0
const SELECT_GLOW := Color(1.0, 0.8, 0.2)
const CYAN := Color(0.4, 0.95, 1.0)
const WARN_PLACED := Color(1.0, 0.6, 0.0)
const WARN_FIXED := Color(1.0, 0.15, 0.15)
## Seconds between parts dropping in when several appear at once.
const DROP_STAGGER := 0.05

var editor: SchematicEditor
var tool: EditorTool
## Latest analog solve of the circuit (LED glow, short wires, Probe); null = none.
var analog: AnalogSolver.Result
## LEDs shown burnt out after a test (part id -> true), until the next edit.
var burnt_ids: Dictionary = {}
## What display parts (7-segment, bar graph) show: bit i lights pin i. The Workbench
## steps it through the truth table's rows (set_display).
var display_mask: int = 0
## LED current that shows full brightness.
const LED_FULL_AMPS := 0.015
## A motor spins its hub at full speed from this many volts across it.
const MOTOR_FULL_VOLTS := 5.0

var _backdrop: _Backdrop
var _wires: _WireLayer
var _parts_root: Node2D
var _ghost_root: Node2D
var _overlay: _Overlay
var _fx_root: Node2D  # floating score numbers
var _views: Dictionary = {}  # part id -> PartView


static func to_px(p: Vector2i) -> Vector2:
	return Vector2(p * CELL)


static func to_grid(px: Vector2) -> Vector2i:
	return Vector2i((px / CELL).round())


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_backdrop = _Backdrop.new()
	add_child(_backdrop)
	_wires = _WireLayer.new()
	_wires.canvas = self
	add_child(_wires)
	_parts_root = Node2D.new()
	add_child(_parts_root)
	_ghost_root = Node2D.new()
	_ghost_root.modulate = Color(1, 1, 1, 0.55)
	add_child(_ghost_root)
	_overlay = _Overlay.new()
	_overlay.canvas = self
	add_child(_overlay)
	_fx_root = Node2D.new()
	add_child(_fx_root)


## Boss jobs draw on blueprint paper (GDD "Art direction").
func set_blueprint(on: bool) -> void:
	_backdrop.set_blueprint(on)


func refresh() -> void:
	if editor == null or _wires == null:
		return
	var preview := tool.preview() if tool != null else {}
	_sync_parts(preview)
	_sync_ghosts(preview)
	_wires.queue_redraw()
	_overlay.preview = preview
	_overlay.queue_redraw()


func _sync_parts(preview: Dictionary) -> void:
	var seen: Dictionary = {}
	var cut_part: PlacedPart = preview.get("part", null)
	var hovered: PlacedPart = null
	if tool != null and not preview.has("drag") and not preview.has("box") and not preview.has("ghost") and not preview.has("path"):
		hovered = editor.schematic.part_at(tool.hover)
	var created: Array[PartView] = []
	for part: PlacedPart in editor.schematic.parts:
		seen[part.id] = true
		var view: PartView = _views.get(part.id)
		if view == null:
			view = PartView.new()
			_views[part.id] = view
			_parts_root.add_child(view)
			created.append(view)
		view.setup(part)
		var tint := Color(1, 1, 1, 0)
		if part == cut_part:
			tint = Color(1.0, 0.1, 0.1, 0.45)
		elif editor.is_part_selected(part):
			tint = Color(1.0, 0.85, 0.3, 0.22)
		view.set_look(tint, 1.0 if part == hovered else 0.0)
		if part.def.sim_type == "led":
			var glow := 0.0
			if analog != null and analog.solved:
				glow = clampf(analog.current_of(part.id) / LED_FULL_AMPS, 0.0, 1.5)
			view.set_light(glow, burnt_ids.has(part.id))
		elif part.def.sim_type == "motor":
			view.set_light(_motor_spin(part), burnt_ids.has(part.id))
		elif part.def.sim_type == "display":
			view.set_segments(display_mask)
		# Keep draw order = schematic order.
		_parts_root.move_child(view, -1)
	for id: int in _views.keys():
		if not seen.has(id):
			(_views[id] as PartView).queue_free()
			_views.erase(id)
	for i in created.size():
		created[i].drop_in(i * DROP_STAGGER)


## Timing playback: a new frame of the time-step run, relighting only the LEDs and
## the wires (cheaper than refresh() every frame).
func show_frame(res: AnalogSolver.Result) -> void:
	analog = res
	for part: PlacedPart in editor.schematic.parts:
		if part.def.sim_type == "motor" and _views.has(part.id):
			(_views[part.id] as PartView).set_light(_motor_spin(part), burnt_ids.has(part.id))
		if part.def.sim_type == "led" and _views.has(part.id):
			var glow := 0.0
			if res != null and res.solved:
				glow = clampf(res.current_of(part.id) / LED_FULL_AMPS, 0.0, 1.5)
			(_views[part.id] as PartView).set_light(glow, burnt_ids.has(part.id))
	_wires.queue_redraw()
	_overlay.queue_redraw()


## How fast a motor's hub spins (0..1): its current against what it draws straight
## across MOTOR_FULL_VOLTS.
func _motor_spin(part: PlacedPart) -> float:
	if analog == null or not analog.solved:
		return 0.0
	return clampf(absf(analog.current_of(part.id)) * maxf(part.value, 1.0) / MOTOR_FULL_VOLTS, 0.0, 1.0)


## Relights the display parts only (the row playback; cheaper than refresh()).
func set_display(mask: int) -> void:
	display_mask = mask
	for part: PlacedPart in editor.schematic.parts:
		if part.def.sim_type == "display" and _views.has(part.id):
			(_views[part.id] as PartView).set_segments(mask)


## Analog read-out for the canvas (null clears it).
func set_analog(res: AnalogSolver.Result) -> void:
	analog = res
	refresh()


## Sparks and smoke at a grid point (short circuit), or a pop flash (LED burnout).
func burst(at: Vector2i, kind: String) -> void:
	var b := _Burst.new()
	b.kind = kind
	b.position = to_px(at)
	_fx_root.add_child(b)


## Plays a part burning out (PartView.burn) on a stand-in copy, with the pop's
## flash and sparks as it blows and, if `destroyed`, ash falling as it crumbles.
## The part itself may already be gone from the schematic.
func burn_part(part: PlacedPart, destroyed: bool) -> void:
	var ghost := PartView.new()
	_parts_root.add_child(ghost)
	ghost.setup(part)
	ghost.burn(destroyed)
	var at := part.get_bounds().get_center()
	get_tree().create_timer(PartView.BURN_POP).timeout.connect(func() -> void: burst(at, "pop"))
	if destroyed:
		get_tree().create_timer(PartView.BURN_CHAR).timeout.connect(func() -> void: burst(at, "ash"))


## Runs current dots along every wire for `seconds` (a passing test).
func flow_current(seconds: float) -> void:
	_wires.flow_left = seconds
	_wires._flow_t = 0.0


## Score tally: the part bounces and a chip number floats up from it.
func score_pop(part_id: int, text: String, color: Color) -> void:
	var view: PartView = _views.get(part_id)
	if view == null:
		return
	view.pulse()
	var f := _FloatText.new()
	f.text = text
	f.color = color
	f.position = view.position + view.get_rect().get_center() * view.scale + Vector2(0, -10)
	_fx_root.add_child(f)


## Re-plays the drop-in for every part, staggered in schematic order (job load).
func drop_all_in() -> void:
	var i := 0
	for part: PlacedPart in editor.schematic.parts:
		var view: PartView = _views.get(part.id)
		if view != null:
			view.drop_in(i * DROP_STAGGER)
			i += 1


func _sync_ghosts(preview: Dictionary) -> void:
	var ghosts: Array[PlacedPart] = []
	if preview.has("ghost"):
		ghosts.append(preview["ghost"])
	var drag: Vector2i = preview.get("drag", Vector2i.ZERO)
	if drag != Vector2i.ZERO:
		for id: int in editor.selected_part_ids:
			var part := editor.schematic.get_part(id)
			if part != null:
				ghosts.append(PlacedPart.new(part.def, part.pos + drag, part.rotation, part.mirrored))
	while _ghost_root.get_child_count() > ghosts.size():
		var last := _ghost_root.get_child(_ghost_root.get_child_count() - 1)
		_ghost_root.remove_child(last)
		last.queue_free()
	while _ghost_root.get_child_count() < ghosts.size():
		_ghost_root.add_child(PartView.new())
	for i in ghosts.size():
		(_ghost_root.get_child(i) as PartView).setup(ghosts[i])


# --- Layers ------------------------------------------------------------------------

class _Backdrop:
	extends Node2D

	## Fades between the studio floor (0) and the boss blueprint (1).
	func set_blueprint(on: bool) -> void:
		var m := material as ShaderMaterial
		var tw := create_tween()
		tw.tween_method(func(v: float) -> void: m.set_shader_parameter("blueprint", v),
			float(m.get_shader_parameter("blueprint")), 1.0 if on else 0.0, 0.6)

	func _ready() -> void:
		var m := ShaderMaterial.new()
		m.shader = SchematicCanvas.BACKDROP_SHADER
		m.set_shader_parameter("origin_cells", Vector2(SchematicCanvas.BOUNDS.position))
		m.set_shader_parameter("size_cells", Vector2(SchematicCanvas.BOUNDS.size))
		m.set_shader_parameter("blueprint", 0.0)
		material = m

	func _draw() -> void:
		draw_rect(Rect2(Vector2(SchematicCanvas.BOUNDS.position * SchematicCanvas.CELL), Vector2(SchematicCanvas.BOUNDS.size * SchematicCanvas.CELL)), Color.WHITE)


class _WireLayer:
	extends Node2D
	const FLOW_GAP := 12.0  # px between current dots
	const FLOW_SPEED := 45.0  # px per second
	const FLOW_FADE := 0.5  # seconds of fade-out at the end
	var canvas: SchematicCanvas
	var flow_left := 0.0
	var _flow_t := 0.0

	func _process(delta: float) -> void:
		if flow_left > 0.0:
			flow_left = maxf(flow_left - delta, 0.0)
			_flow_t += delta
			queue_redraw()
		elif canvas.analog != null and not canvas.analog.short_nets.is_empty():
			queue_redraw()

	func _draw() -> void:
		var ed := canvas.editor
		var shorted: Array[int] = canvas.analog.short_nets if canvas.analog != null else ([] as Array[int])
		for wire: Wire in ed.schematic.wires:
			var pts := _px(wire.points)
			if ed.is_wire_selected(wire):
				draw_polyline(PackedVector2Array(pts), Color(SchematicCanvas.SELECT_GLOW, 0.45), SchematicCanvas.WIRE_WIDTH + 6.0, true)
			var hot := not shorted.is_empty() and shorted.has(ed.netlist.net_of_point(wire.points[0]))
			PartArt.draw_tube(self, pts, SchematicCanvas.WIRE_WIDTH, PartArt.DANGER if hot else PartArt.COPPER)
		if flow_left > 0.0:
			_draw_flow(ed)
		for p: Vector2i in ed.netlist.junctions:
			PartArt.draw_ball(self, SchematicCanvas.to_px(p), 4.0, PartArt.GOLD)

	## Glowing dots marching along every wire, like current in a 90s CGI explainer.
	func _draw_flow(ed: SchematicEditor) -> void:
		var alpha := clampf(flow_left / FLOW_FADE, 0.0, 1.0)
		var offset := fmod(_flow_t * FLOW_SPEED, FLOW_GAP)
		for wire: Wire in ed.schematic.wires:
			var pts := _px(wire.points)
			var walked := 0.0
			for i in pts.size() - 1:
				var a: Vector2 = pts[i]
				var b: Vector2 = pts[i + 1]
				var seg := a.distance_to(b)
				var d := fposmod(offset - walked, FLOW_GAP)
				while d <= seg:
					var p := a.lerp(b, d / seg)
					draw_circle(p, 3.2, Color(1.0, 0.85, 0.3, 0.35 * alpha), true, -1.0, true)
					draw_circle(p, 1.4, Color(1.0, 1.0, 0.85, alpha), true, -1.0, true)
					d += FLOW_GAP
				walked += seg

	static func _px(points: Array) -> Array:
		var out: Array = []
		for p: Vector2i in points:
			out.append(SchematicCanvas.to_px(p))
		return out


class _FloatText:
	extends Node2D
	## "+5" rising off a part during the tally, then fading out.
	const SIZE := 12
	var text := ""
	var color := Color.WHITE

	func _ready() -> void:
		scale = Vector2(0.4, 0.4)
		var tw := create_tween()
		tw.tween_property(self, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(self, "position:y", position.y - 18.0, 0.9).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(self, "modulate:a", 0.0, 0.35).set_delay(0.6)
		tw.tween_callback(queue_free)

	func _draw() -> void:
		var font := PartArt.world_font()
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE).x
		var base := Vector2(-w / 2.0, SIZE * 0.35)
		draw_string_outline(font, base + Vector2(1, 1.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE, 4, Color(0, 0, 0, 0.5))
		draw_string_outline(font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE, 3, Color("06101c"))
		draw_string(font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, SIZE, color)


class _Burst:
	extends Node2D
	## "short": sparks + smoke; "pop": burnout flash + smoke puff; "ash": a burnt
	## part crumbling (dark flakes falling, a thin smoke trail).
	var kind := "short"
	var _t := 0.0
	var _sparks: Array = []  # [direction, speed]
	const LIFE := 1.2

	func _ready() -> void:
		var rng := RandomNumberGenerator.new()  # cosmetic only, not run randomness
		for i in 14 if kind == "short" else (12 if kind == "ash" else 8):
			var a := rng.randf_range(0.0, TAU)
			_sparks.append([Vector2(cos(a), sin(a)), rng.randf_range(40.0, 110.0)])

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()
		if _t > LIFE:
			queue_free()

	func _draw() -> void:
		var k := _t / LIFE
		if kind == "ash":
			for s: Array in _sparks:
				var dir: Vector2 = s[0]
				var p := Vector2(dir.x * 14.0 * k, absf(dir.y) * 6.0 + 60.0 * k * k)
				var r := 1.5 + 1.5 * absf(dir.y)
				draw_rect(Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), Color(0.12, 0.1, 0.09, 1.0 - k))
				draw_rect(Rect2(p - Vector2(r, r) * 0.5, Vector2(r, r)), Color(1.0, 0.45, 0.1, maxf(0.0, 0.8 - 2.0 * k)))
			draw_circle(Vector2(0, -18.0 * k), 5.0 + 8.0 * k, Color(0.3, 0.3, 0.32, 0.35 * (1.0 - k)))
			return
		# Flash.
		if _t < 0.15:
			var f := 1.0 - _t / 0.15
			draw_circle(Vector2.ZERO, 14.0 * (1.0 + _t * 6.0), Color(1, 1, 0.8, 0.6 * f))
			draw_circle(Vector2.ZERO, 6.0, Color(1, 1, 1, f))
		# Sparks: short hot streaks flying out.
		if _t < 0.5:
			for s: Array in _sparks:
				var dir: Vector2 = s[0]
				var d: float = s[1] * _t
				var col := Color(1.0, 0.85, 0.3, 1.0 - _t * 2.0) if kind == "short" else Color(1, 0.6, 0.5, 1.0 - _t * 2.0)
				draw_line(dir * d, dir * (d + 7.0), col, 2.0, true)
		# Smoke: grey puffs rising and spreading.
		for i in 4:
			var off := Vector2(sin(i * 2.1) * 6.0 * k, -26.0 * k - i * 5.0 * k)
			draw_circle(off, 4.0 + 10.0 * k + i * 2.0, Color(0.35, 0.35, 0.38, 0.45 * (1.0 - k)))


class _Overlay:
	extends Node2D
	var canvas: SchematicCanvas
	var preview: Dictionary = {}
	var _halo := StyleBoxFlat.new()
	var _box := StyleBoxFlat.new()
	var _has_warnings := false

	func _init() -> void:
		_halo.draw_center = false
		_halo.set_border_width_all(2)
		_halo.border_color = SchematicCanvas.SELECT_GLOW
		_halo.set_corner_radius_all(6)
		_halo.shadow_color = Color(SchematicCanvas.SELECT_GLOW, 0.45)
		_halo.shadow_size = 5
		_halo.anti_aliasing = true
		_box.bg_color = Color(SchematicCanvas.CYAN, 0.12)
		_box.set_border_width_all(1)
		_box.border_color = SchematicCanvas.CYAN

	func _process(_delta: float) -> void:
		# Loose-pin rings pulse.
		if _has_warnings:
			queue_redraw()

	func _draw() -> void:
		var ed := canvas.editor
		if ed == null:
			return
		for id: int in ed.selected_part_ids:
			var part := ed.schematic.get_part(id)
			if part != null:
				var b := part.get_bounds()
				var r := Rect2(SchematicCanvas.to_px(b.position), Vector2(b.size * SchematicCanvas.CELL)).grow(4.0)
				draw_style_box(_halo, r)

		var cut_wire: Wire = preview.get("wire", null)
		if cut_wire != null:
			var s: int = preview.get("segment", -1)
			if s >= 0:
				PartArt.draw_tube(self, [SchematicCanvas.to_px(cut_wire.points[s]), SchematicCanvas.to_px(cut_wire.points[s + 1])], SchematicCanvas.WIRE_WIDTH + 1.0, PartArt.DANGER, false)

		var drag: Vector2i = preview.get("drag", Vector2i.ZERO)
		if drag != Vector2i.ZERO:
			for id: int in ed.selected_wire_ids:
				var wire := ed.schematic.get_wire(id)
				if wire != null:
					var moved: Array = []
					for p: Vector2i in wire.points:
						moved.append(SchematicCanvas.to_px(p + drag))
					PartArt.draw_tube(self, moved, SchematicCanvas.WIRE_WIDTH, PartArt.COPPER, false, 0.55)

		if preview.has("path"):
			var path: Array = []
			for p: Vector2i in preview["path"]:
				path.append(SchematicCanvas.to_px(p))
			PartArt.draw_tube(self, path, SchematicCanvas.WIRE_WIDTH, PartArt.COPPER, true, 0.7)

		if preview.has("box"):
			var br: Rect2i = preview["box"]
			draw_style_box(_box, Rect2(SchematicCanvas.to_px(br.position), Vector2(br.size * SchematicCanvas.CELL)))

		_draw_warnings(ed)

		if preview.has("probe"):
			_draw_probe(preview["probe"])

		var tool := canvas.tool
		if tool != null:
			var h := SchematicCanvas.to_px(tool.hover)
			if preview.get("target", false):
				draw_arc(h, 7.0, 0.0, TAU, 24, Color(SchematicCanvas.CYAN, 0.35), 4.0, true)
				draw_arc(h, 7.0, 0.0, TAU, 24, SchematicCanvas.CYAN, 1.5, true)
			else:
				var c := Color(SchematicCanvas.CYAN, 0.7)
				draw_line(h - Vector2(4, 0), h + Vector2(4, 0), c, 1.0)
				draw_line(h - Vector2(0, 4), h + Vector2(0, 4), c, 1.0)

	## Probe tag next to the cursor: a net's voltage or a part's current.
	func _draw_probe(info: Dictionary) -> void:
		var res := canvas.analog
		var text := ""
		var net: int = info["net"]
		var part: PlacedPart = info["part"]
		if res == null or not res.solved:
			text = "no reading" if res == null or res.error != "short" else "SHORT!"
		elif net >= 0:
			text = Units.volts(res.volts_of_net(net))
		elif part != null and res.currents.has(part.id):
			text = Units.milliamps(absf(res.current_of(part.id)))
		else:
			return
		var font := PartArt.world_font()
		var size := 9
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var at := SchematicCanvas.to_px(info["point"]) + Vector2(10, -16)
		var box := Rect2(at, Vector2(w + 10.0, 14.0))
		draw_rect(Rect2(box.position + Vector2(2, 2), box.size), Color(0, 0, 0, 0.45))
		draw_rect(box, Color("06221c"))
		draw_rect(box, Color(0.3, 1.0, 0.7), false, 1.0)
		draw_string(font, at + Vector2(5, 10.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0.5, 1.0, 0.8))

	func _draw_warnings(ed: SchematicEditor) -> void:
		var loose := ed.loose_pins()
		var pulse := 0.6 + 0.4 * sin(Time.get_ticks_msec() / 160.0)
		_has_warnings = false
		for key: String in ["placed", "fixed"]:
			var col := SchematicCanvas.WARN_FIXED if key == "fixed" else SchematicCanvas.WARN_PLACED
			for lp: Dictionary in loose[key]:
				var part := ed.schematic.get_part(int(lp["part_id"]))
				if part == null:
					continue
				_has_warnings = true
				var c := SchematicCanvas.to_px(part.get_pin_position(int(lp["pin"])))
				draw_arc(c, 6.0, 0.0, TAU, 20, Color(col, 0.3 * pulse), 4.0, true)
				draw_arc(c, 6.0, 0.0, TAU, 20, Color(col, pulse), 1.5, true)
