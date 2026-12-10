extends Node2D
## Workbench: schematic canvas, toolbar, parts drawer, Gadget rack, job card with
## TEST and the slot-machine tally, and the run's screens over the canvas (job board,
## payout, shop, run over). Rules live in RunState / JobSession (run/); this scene
## only draws them and routes input. Layout follows the GDD at 640x480; UI is built in code.

## Scorer bonus sources -> tally names.
const BONUS_NAMES := {
	"way_under_budget": "Way under budget", "under_budget": "Under budget", "lean_code": "Lean code",
	"precise": "Precise", "first_try": "First try", "tidy": "Tidy",
}
## Panel sizes. The layout follows the window (stretch aspect "expand"): the
## panels keep these sizes and the canvas area gets all the rest. See _layout.
## Left toolbar width; tool buttons are this minus an 8 px margin.
const TOOLBAR_W := 58.0
const TOP_H := 20.0
## Gadget rack shelf above the canvas.
const RACK_H := 30.0
const DRAWER_H := 60.0
const RIGHT_W := 180.0
const ZOOM_LEVELS: Array[float] = [1.0, 2.0, 3.0]
## Fixed height of the slot-machine log in the job panel.
const TALLY_H := 150.0
## How long the LED / short effects keep showing after a test.
const CLEAR_COLOR := Color("05080f")

var balance: BalanceDef
var run: RunState
var session: JobSession
var editor: SchematicEditor
var tools: Dictionary = {}  # StringName -> EditorTool
var tool: EditorTool

var canvas: SchematicCanvas
var camera: Camera2D
var _zoom_index: int = 0
var _panning: bool = false
var _space_held: bool = false
var _mouse_down: int = 0  # button the active tool press started with

## Payout money not yet rung up on the result screen (kept out of the money display).
var _unrevealed: int = 0
var _money_shown: int = 0
var _money_tween: Tween
## Last tally's events, so event_shown(index) can find the part that scored.
var _tally_events: Array = []
## True while session.test() runs: its change signal comes before the payout is held back.
var _testing := false
var _tool_buttons: Dictionary = {}  # StringName -> Button
var _probe_button: Button
var _mode_panel: ModePanel
## Tutorial: the lesson list, the step box over the canvas, and the running lesson's
## steps (run.lesson is the lesson; null in a run).
var _lesson_panel: LessonPanel
var _tutorial_panel: TutorialPanel
var _tutorial: Tutorial
## The live spec check of the circuit on the canvas passes (set by _on_editor_changed).
var _live_passed := false
var _drawer_buttons: Dictionary = {}  # PartDef -> Button
var _undo_button: Button
var _redo_button: Button
var _title_label: Label
## The accepted job's difficulty, under the CLIENT header.
var _difficulty: DifficultyPips
var _money_label: Label
var _client_label: Label
var _info_label: RichTextLabel
var _pips: TestPips
var _result: ResultPanel
var _board: BoardPanel
## The microcontroller code editor (docked over the canvas's right side).
var _code_panel: CodePanel
var _shop: ShopPanel
var _rack: GadgetRack
## Screen-space area left free for the canvas (inside the UI panels); set by _layout.
var _canvas_area := Rect2(TOOLBAR_W, TOP_H + RACK_H, 640.0 - RIGHT_W - TOOLBAR_W, 480.0 - TOP_H - RACK_H - DRAWER_H)
var _top_panel: Panel
var _left_panel: Panel
var _drawer_panel: Panel
var _drawer_scroll: ScrollContainer
var _right_panel: Panel
var _right_col: VBoxContainer
## The job card and its scroller: sized to the card (see _fit_card), so TEST sits
## right under it and the tally below takes the spare height.
var _card_scroll: ScrollContainer
var _card: VBoxContainer
## Top-bar button back to the workshop (mode) select; asks again before quitting a run.
var _modes_button: Button
var _quit_armed := false
var _gnd_button: Button
## The last part picked from the drawer: STAMP goes back to it after GND or +5V.
var _last_drawer_part: PartDef = PartLibrary.get_def("and")
## +5V: a free logic 1 (the rail_5v label) for Digital's truth tables, e.g. a display
## segment that is always lit.
var _rail_button: Button
## Spare-height filler above the status line (used outside a job, see _fit_card).
var _spacer: Control
## The tally's height in the last job; kept on the board, shop and menus so the
## log doesn't jump in size between screens. 0 = no job yet.
var _tally_job_h := 0.0
var _overlays: Array[Control] = []
## Viewport size at the last _layout (the camera is centred on it).
var _view_size := Vector2(640, 480)
var _spec_label: RichTextLabel
## Timing jobs: the oscilloscope under the spec, and the latest time-step run the
## canvas plays back on a loop (LEDs blink, the Probe reads the current frame).
var _scope: ScopeView
var _transient: TransientSolver.Result
var _play_t: float = 0.0
var _play_step: int = -1
var _test_button: Button
var _status_label: RichTextLabel
var _tally: TallyLog
var _banner: Label
var _logo: Label


func _ready() -> void:
	RenderingServer.set_default_clear_color(CLEAR_COLOR)
	balance = load(Scorer.DEFAULT_BALANCE_PATH) as BalanceDef
	run = RunState.new(balance)
	session = run.session
	editor = session.editor
	editor.changed.connect(_on_editor_changed)
	editor.code_requested.connect(_open_code)

	canvas = SchematicCanvas.new()
	canvas.editor = editor
	add_child(canvas)
	camera = Camera2D.new()
	add_child(camera)
	camera.make_current()

	tools = {
		&"pointer": PointerTool.new(editor),
		&"stamp": StampTool.new(editor),
		&"wire": WireTool.new(editor),
		&"cutter": CutterTool.new(editor),
		&"probe": ProbeTool.new(editor),
	}
	for t: EditorTool in tools.values():
		t.tool_requested.connect(set_tool)
	(tools[&"stamp"] as StampTool).set_part(PartLibrary.get_def("and"))

	_build_ui()
	_reset_camera()
	set_tool(&"pointer")
	_choose_mode()


# --- Run flow ------------------------------------------------------------------

## Mode select (Logic / Analog) before a run.
func _choose_mode() -> void:
	_end_lesson()
	_lesson_panel.close()
	_disarm_quit()
	_modes_button.visible = false
	_money_label.visible = false
	session.editor.load_job(JobDef.new())
	canvas.refresh()
	_board.close()
	_shop.close()
	_result.close()
	_title_label.text = "Choose a workshop"
	_clear_job_card("Pick Logic or Analog to start a run.")
	_tally.show_message("Welcome to Circuit Studio! Pick a workshop to start a run.")
	_test_button.disabled = true
	for b: Button in _drawer_buttons.values():
		b.visible = false
	canvas.set_blueprint(false)
	canvas.set_analog(null)
	_mode_panel.open()
	CgiFx.swoosh_in(_title_label)
	_fit_card.call_deferred()


## New run in `mode`: starting money, empty rack, tier 1 job board.
func _start_run(mode: String) -> void:
	_end_lesson()
	_mode_panel.close()
	run.start(0, mode)
	_modes_button.text = "WORKSHOPS"
	_modes_button.tooltip_text = "Back to the workshop select (quits this run)"
	_unrevealed = 0
	_result.close()
	_modes_button.visible = true
	_money_label.visible = true
	var intro := "Digital workshop: wire gates to match the truth tables. Timed jobs come with a 555 chip: wire it up and set its beat with resistors and a capacitor. Sequence jobs tick a CLK: flip-flops and counters (in the shop) remember between ticks."
	if mode == "analog":
		intro = "Analog workshop: resistors, transistors, op-amps, Zeners and pots to hit the readings; capacitors, coils and transformers for delays, relays and power supplies (the scope shows the waves)."
	elif mode == "hybrid":
		intro = "Hybrid workshop: gates decide, analog parts do the work. Give LEDs a resistor (a gate gives 25 mA at most), switch big loads with a transistor, and turn faint sensors into logic with a comparator. The spec steps through every switch setting."
	elif mode == "embedded":
		intro = "Embedded workshop: every job comes with a microcontroller. Click it, then click it again to write its C code; wire its pins (0-5) to the client's parts. A pin gives 20 mA at most: LEDs need a resistor, loads a transistor. Short code earns a bonus, free flash pays."
	_tally.show_message("%s Clear the tier %d boss to win the run." % [intro, balance.win_tier])
	canvas.set_blueprint(false)
	_set_money(session.money, false)
	_enter_phase()


# --- Tutorial ----------------------------------------------------------------------

## The lesson list (TUTORIAL card on the workshop select, or the end of a lesson).
func _open_lessons() -> void:
	_choose_mode()
	_mode_panel.close()
	_title_label.text = "Tutorial"
	_clear_job_card("Pick a lesson. Each one walks you through a real job, step by step.")
	_tally.show_message("Lessons are free: every part of the workshop, no fee, no deck.")
	_lesson_panel.open()


## Plays `lesson`: its job opens at once with the step box over the canvas.
func _start_lesson(lesson: LessonDef) -> void:
	_lesson_panel.close()
	_mode_panel.close()
	_result.close()
	_unrevealed = 0
	if not run.start_lesson(lesson):
		return
	_tutorial = Tutorial.new(lesson)
	_modes_button.visible = true
	_modes_button.text = "LESSONS"
	_modes_button.tooltip_text = "Back to the lesson list"
	_money_label.visible = true
	_set_money(session.money, false)
	_enter_phase()
	_tutorial_update()


## Leaves a lesson (to a run or a menu): the step box goes, the run takes its deck back.
func _end_lesson() -> void:
	_tutorial = null
	if _tutorial_panel != null:
		_tutorial_panel.close()
	if run != null and run.lesson != null:
		run.lesson = null
		session.deck = run.deck
		session.blocked_parts.clear()


## Moves the lesson on past every goal met now and shows its step. Called after
## each edit, tool change, code panel open/close, TEST and NEXT.
func _tutorial_update(next: bool = false) -> void:
	if _tutorial == null or _tutorial_panel == null or run.lesson == null:
		return
	var ui := {"tool": tool.get_tool_name() if tool != null else &"", "code_open": _code_panel.is_open(),
		"next": next, "spec_passed": _live_passed}
	if _tutorial.update(session, ui):
		CgiSfx.play(self, "ding")
		# A part the step points at in the drawer: scroll it into view.
		var h := str(_tutorial.current().get("highlight", ""))
		if h.begins_with("drawer:"):
			var b := _drawer_button(h.trim_prefix("drawer:"))
			if b != null:
				_drawer_scroll.ensure_control_visible(b)
	if session.is_over():
		_tutorial_panel.close()  # the result screen takes over
		return
	_tutorial_panel.set_avoid(_code_panel.box_rect().position.x if _code_panel.is_open() else INF)
	_tutorial_panel.show_step(run.lesson, _tutorial.step)


func _drawer_button(id: String) -> Button:
	for def: PartDef in _drawer_buttons:
		if def.id == id:
			return _drawer_buttons[def]
	return null


## Screen rect of what a lesson step points at (see LessonDef highlights); empty
## Rect2 if it isn't on screen.
func _tutorial_target(key: String) -> Rect2:
	var bits := key.split(":")
	match bits[0]:
		"tool":
			var tb: Button = {"gnd": _gnd_button, "rail": _rail_button}.get(bits[1], _tool_buttons.get(StringName(bits[1])))
			return tb.get_global_rect() if tb != null and tb.is_visible_in_tree() else Rect2()
		"drawer":
			var db := _drawer_button(bits[1])
			if db == null or not db.is_visible_in_tree():
				return Rect2()
			return db.get_global_rect().intersection(_drawer_panel.get_global_rect())
		"test":
			return _test_button.get_global_rect()
		"spec":
			return _card_scroll.get_global_rect()
		"code":
			return _code_panel.box_rect()
		"pin", "part":
			for part: PlacedPart in editor.schematic.parts:
				if part.def.id != bits[1] or (bits.size() > 2 and bits[0] == "pin" and part.label != bits[2]):
					continue
				var r: Rect2
				if bits[0] == "pin":
					var p := _grid_to_screen(part.get_pin_position(int(bits[3]) if bits.size() > 3 else 0))
					var half := Vector2.ONE * 6.0 * camera.zoom.x
					r = Rect2(p - half, half * 2.0)
				else:
					var b := part.get_bounds()
					var a := _grid_to_screen(b.position)
					r = Rect2(a, _grid_to_screen(b.end) - a)
				return r if _canvas_area.encloses(r) else Rect2()
	return Rect2()


func _grid_to_screen(g: Vector2i) -> Vector2:
	return (SchematicCanvas.to_px(g) - camera.position) * camera.zoom.x + get_viewport_rect().size / 2.0


func _on_tutorial_next() -> void:
	if _tutorial_panel.waits_for_next():
		_tutorial_update(true)


## Shows whatever RunState's phase needs: board, job, shop or the run-over screen.
func _enter_phase() -> void:
	_difficulty.visible = false
	_mode_panel.close()
	_code_panel.close()  # saves the sketch
	_board.close()
	_shop.close()
	# The Probe and GND work on anything electrical: Analog, Hybrid, and Digital's timed jobs.
	var analog := run.mode in ["analog", "hybrid", "embedded"] or (run.phase == RunState.Phase.JOB and session.job != null \
		and session.job.spec_type == "waveform")
	_probe_button.disabled = not analog
	_probe_button.tooltip_text = "Probe (P): hover a wire for volts, a part for current" if analog else "Probe: Analog and timed jobs only"
	_gnd_button.disabled = not analog
	# +5V: Digital's truth tables (timed jobs run off their battery instead).
	var logic := run.mode == "digital" and not analog
	_rail_button.disabled = not logic
	_rail_button.tooltip_text = "+5V (H): stamp a logic 1, e.g. for a segment that is always lit" if logic else "+5V: Digital truth tables only"
	var stamped: PartDef = (tools[&"stamp"] as StampTool).def if tool == tools[&"stamp"] else null
	if stamped != null and stamped.is_label() and ((stamped.id == "rail_5v" and not logic) or (stamped.id != "rail_5v" and not analog)):
		set_tool(&"pointer")
	if not analog and tool == tools[&"probe"]:
		set_tool(&"pointer")
	if run.phase != RunState.Phase.JOB:
		_transient = null
		canvas.set_analog(null)
	if run.phase != RunState.Phase.JOB:
		_result.close()
	_refresh_rack()
	_refresh_drawer()
	_test_button.disabled = not session.can_test()
	_set_money(session.money, true)
	match run.phase:
		RunState.Phase.BOARD:
			_clear_job_card("Pick a job from the board to begin.")
			_title_label.text = "Tier %d  ·  Job %d/%d  ·  Job board" % [run.tier, run.job_number(), balance.jobs_per_tier]
			_board.open(run)
		RunState.Phase.JOB:
			_open_job()
		RunState.Phase.SHOP:
			_clear_job_card("Buy Gadgets, items and parts, then head back to the job board.")
			_title_label.text = "Tier %d  ·  Shop" % run.tier
			_shop.open(run)
			CgiSfx.play(self, "coin")
		RunState.Phase.LOST, RunState.Phase.WON:
			_show_run_over()
	CgiFx.swoosh_in(_title_label)
	_fit_card.call_deferred()


## The accepted job: job card, drawer, canvas.
func _open_job() -> void:
	var job := session.job
	_unrevealed = 0
	_title_label.text = "Tier %d  ·  Job %d/%d  ·  %s" % [job.tier, run.job_number(), balance.jobs_per_tier, job.title]
	_difficulty.level = job.get_difficulty(balance)
	_difficulty.visible = true
	_client_label.text = job.client_text
	_spec_label.text = _format_spec(job)
	_spec_label.visible = true
	# Big truth tables (3+ inputs) use a tighter font so the card stays compact.
	# Cells carry their own padding (see _cell); big truth tables use a smaller font.
	_transient = null
	_scope.visible = job.spec_type == "waveform"
	_scope.set_checks(job.spec.get("checks", []) if _scope.visible else [], [], float(job.spec.get("supply", 0.0)))
	var size := 9 if not (job.spec_type in ["truth_table", "sequence"]) else (10 if (job.spec.get("rows", []) as Array).size() > 4 else 12)
	if job.spec_type == "sequence":
		size = 9  # a tick column and a note on top: keep 8 ticks on the card
	if job.spec.has("display"):
		size = 9  # a column per segment: the table has to fit the card
	_display_row = 0
	_display_t = 0.0
	_display_live = null
	canvas.set_display(0)
	for key: String in ["normal_font_size", "bold_font_size"]:
		_spec_label.add_theme_font_size_override(key, size)
	_spec_label.add_theme_constant_override("table_v_separation", 0)
	_spec_label.add_theme_constant_override("table_h_separation", 2)
	_refresh_info()
	_pips.total = balance.tests_per_job
	_pips.set_counts(session.tests_left(), balance.tests_per_job)
	_tally.set_target(session.target())
	_refresh_drawer()
	canvas.set_blueprint(job.is_boss)
	_reset_camera()
	set_tool(&"pointer")
	_on_editor_changed()
	canvas.drop_all_in()
	if run.lesson != null:
		_title_label.text = "Tutorial  ·  %s" % run.lesson.title
		_tally.show_message("Lesson: follow the steps in the box on the canvas.")
		return
	_tally.show_message("Fee paid: $%d. Draw the circuit, then press TEST." % job.get_fee(balance))


## Target, pay and job rules, in the job card.
func _refresh_info() -> void:
	var job := session.job
	var info := "TARGET [color=#ffd84a]%d[/color]    PAY [color=#ffd84a]$%d[/color]" % [session.target(), job.get_payout(balance)]
	if job.modifier == "penny_pincher":
		info += "\n[color=#ff5a5a][b]PENNY PINCHER[/b]: max %d parts[/color]" % session.part_limit()
		if session.token_limit() > 0:
			info += "\n[color=#ff5a5a]and max %d code tokens[/color]" % session.token_limit()
	if job.par_tokens > 0:
		info += "\nCODE PAR [color=#ffd84a]%d tokens[/color]\nFLASH [color=#ffd84a]%d B[/color]" % [job.par_tokens, session.flash_capacity()]
	if not job.banned_parts.is_empty():
		info += "\n[color=#ffb040]No %s on this job[/color]" % ", ".join(Array(job.banned_parts).map(func(id: String) -> String: return PartLibrary.get_def(id).get_short_name()))

	_info_label.text = info


func _show_run_over() -> void:
	var won := run.phase == RunState.Phase.WON
	var subtitle := "You cleared tier %d. The workshop is famous!" % balance.win_tier
	if won:
		var unlocked := Progress.record_win(run.mode)
		if not unlocked.is_empty():
			subtitle += "\n%s MODE UNLOCKED!" % unlocked[0].to_upper()
	if not won:
		match run.lose_reason:
			"boss":
				subtitle = "A boss job failed. The workshop closes."
			"burnt":
				subtitle = "A part burnt out and your inventory has no spare to replace it. The workshop closes."
			_:
				subtitle = "No job on the board is affordable, parts included."
	var gadget_names: Array[String] = []
	for g: Gadget in run.gadgets:
		gadget_names.append(g.def.display_name)
	_result.show_run_over(won, subtitle, [
		["Tier reached", str(run.tier)],
		["Jobs completed", "%d / %d" % [run.jobs_completed, run.jobs_done]],
		["Best score", str(run.best_score)],
		["Money", "$%d" % run.money],
		["Gadgets", str(gadget_names.size())],
	])


func _on_accept(index: int) -> void:
	# Buys any parts the job lacks first (RunState.take_job).
	if not run.take_job(index):
		return
	CgiSfx.play(self, "register")
	_enter_phase()


func _on_board_reroll() -> void:
	if run.reroll_board():
		CgiSfx.play(self, "coin")
		_enter_phase()


func _on_result_next() -> void:
	if run.lesson != null:
		# Done: back to the list. Out of tests: the lesson again from the start.
		if session.state == JobSession.State.COMPLETE:
			_open_lessons()
		else:
			_start_lesson(run.lesson)
		return
	run.finish_job()
	_enter_phase()


func _on_buy_gadget(index: int) -> void:
	if run.buy_gadget(index):
		CgiSfx.play(self, "register")
		_shop_changed()


func _on_buy_consumable(index: int) -> void:
	if run.buy_consumable(index):
		CgiSfx.play(self, "register")
		_shop_changed()


func _on_buy_part(index: int) -> void:
	if run.buy_part(index):
		CgiSfx.play(self, "register")
		if run.is_over():
			# Bought from the board with too little left for any job and its parts.
			_shop.close()
			_enter_phase()
			return
		_shop_changed()
		_refresh_drawer()


func _on_sell_gadget(index: int) -> void:
	if run.sell_gadget(index):
		CgiSfx.play(self, "coin")
		_shop_changed()


func _on_shop_reroll() -> void:
	if run.reroll_shop():
		CgiSfx.play(self, "tick")
		_shop_changed()
		_shop.open(run)


func _shop_changed() -> void:
	_shop.refresh(run)
	_refresh_rack()
	_set_money(session.money, true)


func _on_rack_moved(from: int, to: int) -> void:
	if run.move_gadget(from, to):
		CgiSfx.play(self, "tick")
		_refresh_rack()


func _on_consumable(index: int) -> void:
	if index < 0 or index >= run.consumables.size():
		return
	var c := run.consumables[index]
	if run.use_consumable(index):
		CgiSfx.play(self, "ding")
		if c.effect == "coupon":
			var id := c.part_id.to_upper()
			_tally.show_message("Coupon used! Every %s: +%d chips, all run." % [id, int(run.part_bonus.get(c.part_id, 0))])
			for def: PartDef in _drawer_buttons:
				if def.id == c.part_id:
					CgiFx.pop_button(_drawer_buttons[def])
		else:
			_tally.show_message("%s armed: %s" % [c.display_name, c.description])
		_refresh_rack()
		_refresh_drawer()
		_on_editor_changed()


func _refresh_rack() -> void:
	var usable: Array[bool] = []
	for i in run.consumables.size():
		usable.append(run.can_use_consumable(i))
	_rack.show_items(run.gadgets, balance.gadget_slots, run.consumables, balance.consumable_slots,
		usable, not run.is_over())


## Drawer = every part of the run's mode (the ones the job allows), each with the
## copies in hand still left to place; parts not in hand show greyed at x0 (user
## decision: all of a mode's parts always show; missing ones are bought in the
## shop). Ground/rail labels are always free.
func _refresh_drawer() -> void:
	var offered := RunState.drawer_parts(run.mode)
	var in_job := run.phase == RunState.Phase.JOB and session.job != null
	var owned := run.deck.card_types()
	for def: PartDef in _drawer_buttons:
		var b := _drawer_buttons[def] as Button
		var held := run.deck.hand_count(def.id)
		var left := session.available(def) if in_job else held
		b.visible = offered.has(def) and (not in_job or session.job.allows_part(def))
		b.modulate = Color(1, 1, 1, 0.4) if left == 0 else Color.WHITE
		# No deck (a tutorial lesson): every part is free and unlimited.
		var unlimited := left < 0 and not def.is_label()
		# Lab Coupon parts: gold caption and the bonus in the tooltip.
		var bonus := int(run.part_bonus.get(def.id, 0))
		var caption := b.get_meta("caption") as Label
		caption.add_theme_color_override("font_color", Color("ffd84a") if bonus > 0 else Color.WHITE)
		var badge := b.get_meta("badge") as Label
		badge.visible = bonus > 0
		badge.text = "+%d" % bonus
		caption.text = def.net_label if def.is_label() else (def.get_short_name() if unlimited else "%s x%d" % [def.get_short_name(), maxi(left, 0)])
		_fit_caption(caption, maxf(b.size.x, b.custom_minimum_size.x))
		var tip := def.display_name
		if unlimited:
			tip += "\nFree in lessons: place as many as you like"
		elif not def.is_label():
			tip += "\n%d in hand, %d left to place" % [held, maxi(left, 0)]
			if held == 0 and owned.has(def.id):
				tip += "\nIn your inventory but not in hand: swap a part to draw one"
			elif not owned.has(def.id):
				tip += "\nNot in your inventory: buy it in the shop (BUY PARTS on the job board)"
			if in_job:
				tip += "\nRight-click: swap this part for a new draw (%d swap(s) left)" % session.discards_left
		if bonus > 0:
			tip += "\n+%d chips each (Lab Coupon)" % bonus
		b.tooltip_text = tip


## Right-click a drawer card: discard one copy for a fresh draw from the deck.
func _on_drawer_input(event: InputEvent, def: PartDef) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed or mb.button_index != MOUSE_BUTTON_RIGHT or _locked() or run.lesson != null:
		return
	if not run.discard_card(def.id):
		CgiSfx.play(self, "tick")
		_tally.show_message("Can't swap: no spare %s or no swaps left." % def.get_short_name())
		return
	CgiSfx.play(self, "ding")
	_tally.show_message("Swapped %s for %s. %d swap(s) left." % [def.get_short_name(), PartLibrary.get_def(run.deck.hand.back()).get_short_name(), session.discards_left])
	_on_editor_changed()


## Canvas editing only while a job is being designed.
func _locked() -> bool:
	return run.phase != RunState.Phase.JOB or session.is_over()

func set_tool(tool_name: StringName) -> void:
	if not tools.has(tool_name):
		return
	var previous := tool
	if tool != null:
		tool.deactivate()
	tool = tools[tool_name]
	tool.activate()
	canvas.tool = tool
	for key: StringName in _tool_buttons:
		(_tool_buttons[key] as Button).button_pressed = key == tool_name
	if previous != tool and _tool_buttons.has(tool_name):
		CgiFx.pop_button(_tool_buttons[tool_name])
	var stamped: PartDef = (tools[&"stamp"] as StampTool).def if tool_name == &"stamp" else null
	for def: PartDef in _drawer_buttons:
		(_drawer_buttons[def] as Button).button_pressed = def == stamped
	_gnd_button.button_pressed = stamped != null and stamped.id == "ground"
	_rail_button.button_pressed = stamped != null and stamped.id == "rail_5v"
	if _gnd_button.button_pressed or _rail_button.button_pressed:
		(_tool_buttons[&"stamp"] as Button).button_pressed = false
	canvas.refresh()
	_tutorial_update()


func _pick_part(def: PartDef) -> void:
	if not def.is_label():
		_last_drawer_part = def
	(tools[&"stamp"] as StampTool).set_part(def)
	set_tool(&"stamp")


# --- Input ---------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		_on_mouse_button(event as InputEventMouseButton)
	elif event is InputEventMouseMotion:
		_on_mouse_motion(event as InputEventMouseMotion)
	elif event is InputEventKey:
		_on_key(event as InputEventKey)


func _on_mouse_button(e: InputEventMouseButton) -> void:
	var in_canvas := _canvas_area.has_point(e.position)
	if e.pressed and in_canvas:
		match e.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				_zoom_at(1, e.position)
				return
			MOUSE_BUTTON_WHEEL_DOWN:
				_zoom_at(-1, e.position)
				return
	if e.button_index == MOUSE_BUTTON_MIDDLE or (e.button_index == MOUSE_BUTTON_LEFT and _space_held and e.pressed):
		_panning = e.pressed
		return
	if e.button_index == MOUSE_BUTTON_LEFT and _panning and not e.pressed:
		_panning = false
		return
	if e.button_index != MOUSE_BUTTON_LEFT and e.button_index != MOUSE_BUTTON_RIGHT:
		return
	var g := _grid_under_mouse()
	if e.pressed:
		if not in_canvas or _locked():
			return
		_mouse_down = e.button_index
		tool.press(g, e.button_index, e.shift_pressed)
	elif e.button_index == _mouse_down:
		_mouse_down = 0
		tool.release(g, e.button_index)
	canvas.refresh()


func _on_mouse_motion(e: InputEventMouseMotion) -> void:
	if _panning:
		camera.position -= e.relative / camera.zoom.x
		_clamp_camera()
		return
	var g := _grid_under_mouse()
	if g != tool.hover:
		tool.motion(g)
		canvas.refresh()


func _on_key(e: InputEventKey) -> void:
	if e.keycode == KEY_SPACE:
		_space_held = e.pressed
		if not e.pressed:
			_panning = false
		get_viewport().set_input_as_handled()
		return
	if not e.pressed or e.echo or _locked():
		return
	if (e.keycode == KEY_ENTER or e.keycode == KEY_KP_ENTER) and _tutorial_panel.waits_for_next():
		_on_tutorial_next()
		get_viewport().set_input_as_handled()
		return
	var handled := true
	if e.ctrl_pressed and e.keycode == KEY_Z:
		if e.shift_pressed:
			editor.redo()
		else:
			editor.undo()
	elif e.ctrl_pressed and e.keycode == KEY_Y:
		editor.redo()
	elif e.ctrl_pressed:
		handled = false
	else:
		match e.keycode:
			KEY_V:
				set_tool(&"pointer")
			KEY_S:
				_stamp_drawer_part()
			KEY_W:
				set_tool(&"wire")
			KEY_X:
				set_tool(&"cutter")
			KEY_P:
				if not _probe_button.disabled:
					set_tool(&"probe")
			KEY_G:
				if not _gnd_button.disabled:
					_pick_part(PartLibrary.get_def("ground"))
			KEY_H:
				if not _rail_button.disabled:
					_pick_part(PartLibrary.get_def("rail_5v"))
			_:
				handled = tool.key(e.keycode)
	if handled:
		get_viewport().set_input_as_handled()
		canvas.refresh()


func _grid_under_mouse() -> Vector2i:
	return SchematicCanvas.to_grid(canvas.get_global_mouse_position())


# --- Camera ------------------------------------------------------------------------

func _reset_camera() -> void:
	_zoom_index = 0
	camera.zoom = Vector2.ONE * ZOOM_LEVELS[0]
	# Put grid (0,0) a few cells in from the canvas area's top-left corner.
	var screen_origin := _canvas_area.position + Vector2(30, 40)
	camera.position = get_viewport_rect().size / 2.0 - screen_origin
	_clamp_camera()


## Zooms one integer step, keeping the point under the cursor still.
func _zoom_at(step: int, screen_pos: Vector2) -> void:
	var idx := clampi(_zoom_index + step, 0, ZOOM_LEVELS.size() - 1)
	if idx == _zoom_index:
		return
	var center := get_viewport_rect().size / 2.0
	var world := camera.position + (screen_pos - center) / camera.zoom.x
	_zoom_index = idx
	camera.zoom = Vector2.ONE * ZOOM_LEVELS[idx]
	camera.position = world - (screen_pos - center) / camera.zoom.x
	_clamp_camera()
	tool.motion(_grid_under_mouse())
	canvas.refresh()


func _clamp_camera() -> void:
	var b := SchematicCanvas.BOUNDS
	var lo := Vector2(b.position * SchematicCanvas.CELL)
	var hi := Vector2(b.end * SchematicCanvas.CELL)
	camera.position = camera.position.clamp(lo, hi)


# --- UI ------------------------------------------------------------------------------

func _on_editor_changed() -> void:
	if _test_button == null or _testing:
		return
	var loose := editor.loose_pins()
	var fixed_loose: int = (loose["fixed"] as Array).size()
	var placed_loose: int = (loose["placed"] as Array).size()
	# Job outputs (LEDs, LOAD) with a pin still unwired: the spec shows their target,
	# not a reading, until the circuit reaches them.
	_unwired_outputs.clear()
	for lp: Dictionary in loose["fixed"]:
		var lpart := editor.schematic.get_part(int(lp["part_id"]))
		if lpart != null and lpart.label != "" and not _unwired_outputs.has(lpart.label):
			_unwired_outputs.append(lpart.label)
	_test_button.disabled = not session.can_test()
	var lines: Array[String] = []
	if session.over_hand():
		lines.append("[pulse freq=1.5 color=#ffffff40 ease=-2.0][color=#ff6a5a]! More parts placed than you have in hand[/color][/pulse]")
	var code_problem := session.code_problem() if session.job != null else ""
	if code_problem != "":
		lines.append("[pulse freq=1.5 color=#ffffff40 ease=-2.0][color=#ff6a5a]! %s[/color][/pulse]" % code_problem)
	if session.over_part_limit():
		lines.append("[pulse freq=1.5 color=#ffffff40 ease=-2.0][color=#ff6a5a]! Penny Pincher: %d parts max[/color][/pulse]" % session.part_limit())
	if fixed_loose > 0:
		lines.append("[pulse freq=1.5 color=#ffffff40 ease=-2.0][color=#ff6a5a]! %d job pin(s) not wired[/color][/pulse]" % fixed_loose)
	if placed_loose > 0:
		lines.append("[color=#ffb040]! %d loose pin(s)[/color]" % placed_loose)
	if session.rewire_armed:
		lines.append("[color=#ffb34a]REWIRE: free test[/color]")
	var in_job := session.job != null and run.phase == RunState.Phase.JOB and editor.netlist != null
	if in_job and not (session.job.spec_type in ["truth_table", "sequence"]) and editor.schematic.parts.any(func(pp: PlacedPart) -> bool: return pp.def.values.size() > 1):
		lines.append("[color=#9ab8e0]Values: click [b]>[/b]  right-click [b]<[/b][/color]")
	_status_label.text = "\n".join(lines)
	if in_job:
		var live := SpecChecker.check_job(session.job, editor.netlist)
		_live_passed = live.passed
		_spec_label.text = _format_spec(session.job, live, -1, _unwired_outputs)
		_display_live = live if session.job.spec.has("display") or session.job.spec.has("logic") else null
		if not (session.job.spec_type in ["truth_table", "sequence"]):
			canvas.burnt_ids.clear()
			canvas.analog = live.analog
		# After the canvas takes the solve: a hybrid job shows its current row's.
		_show_display_row()
		if session.job.spec_type == "waveform":
			_transient = live.transient
			_play_step = -1
			_scope.set_checks(session.job.spec.get("checks", []), live.checks, float(session.job.spec.get("supply", 0.0)))
			_fit_card.call_deferred()
	_set_money(session.money - _unrevealed, true)
	_refresh_drawer()
	_undo_button.disabled = not editor.can_undo()
	_redo_button.disabled = not editor.can_redo()
	canvas.refresh()
	_tutorial_update()


func _on_test_pressed() -> void:
	_code_panel.close()  # TEST runs the code as typed
	_testing = true
	var ctx := session.test()
	_testing = false
	if ctx == null:
		return
	run.after_test()
	# Payout money is held back until the result screen rings it up.
	_unrevealed = JobEconomy.total(session.last_payout) if session.is_over() else 0
	_on_editor_changed()
	_pips.set_counts(session.tests_left(), balance.tests_per_job)
	var t := _build_tally(ctx)
	_tally_events = t["events"]
	_tally.play(t)
	_analog_effects(ctx.spec_result)
	var center := _canvas_area.get_center()
	if ctx.passed:
		canvas.flow_current(2.0 + 0.24 * _tally_events.size())
		CgiFx.banner(_banner, "PASS", CgiFx.Metal.GOLD, center)
	else:
		CgiFx.banner(_banner, "FAIL", CgiFx.Metal.RUBY, center)
		CgiFx.shake(camera)
	_tutorial_update()


## After an analog test: sparks on a short, LEDs over their limit pop and go grey.
func _analog_effects(res: SpecResult) -> void:
	if res.analog == null:
		return
	canvas.analog = res.analog
	if res.short:
		for part: PlacedPart in editor.schematic.parts:
			if AnalogSolver.SUPPLIES.has(part.def.sim_type):
				canvas.burst(part.pos + Vector2i(0, 2), "short")
		CgiSfx.play(self, "zap")
	if not res.burnt.is_empty():
		# Each burnt part heats, blows and chars (SchematicCanvas.burn_part). Placed
		# parts are already destroyed (JobSession) and crumble away; fixed job parts
		# stay, greyed once the burn has played.
		for d: Dictionary in session.last_destroyed:
			canvas.burn_part(d["part"], true)
		var fixed_burnt: Array[int] = []
		for id: int in res.burnt:
			var part := editor.schematic.get_part(id)
			if part != null:
				fixed_burnt.append(id)
				canvas.burn_part(part, false)
		get_tree().create_timer(PartView.BURN_POP).timeout.connect(func() -> void: CgiSfx.play(self, "pop"))
		get_tree().create_timer(PartView.BURN_CHAR).timeout.connect(func() -> void:
			for id: int in fixed_burnt:
				canvas.burnt_ids[id] = true
			canvas.refresh())
	canvas.refresh()


## A tally line appeared: if a part scored it, bounce the part and float its chips.
func _on_tally_event(index: int) -> void:
	if index < 0 or index >= _tally_events.size():
		return
	var ev: Dictionary = _tally_events[index]
	var part_id: int = ev.get("part_id", -1)
	if part_id >= 0:
		canvas.score_pop(part_id, "+%s" % TallyLog._num(float(ev["amount"])), TallyLog.CHIPS_COLOR)
	var gadget_id: String = ev.get("gadget_id", "")
	if gadget_id != "":
		_rack.pulse(gadget_id)


func _on_tally_finished() -> void:
	_refresh_rack()
	if run.phase == RunState.Phase.LOST:
		_enter_phase()  # a burnt part with no spare: the run is over
		return
	if not session.last_destroyed.is_empty() and not session.is_over():
		var names: Array[String] = []
		for d: Dictionary in session.last_destroyed:
			names.append(PartLibrary.get_def(str(d["id"])).get_short_name())
		_tally.show_message("Burnt out and destroyed: %s. A spare is in your hand: place it to test again." % ", ".join(names))
	var job := session.job
	if run.lesson != null:
		if session.state == JobSession.State.COMPLETE:
			Progress.record_lesson(run.lesson.id)
			_result.show_complete(session.last_payout, "LESSONS")
		elif session.state == JobSession.State.FAILED:
			_result.show_failed(session.last_payout, "Out of tests. Have another go!", "TRY AGAIN")
		return
	if session.state == JobSession.State.COMPLETE:
		var wins := job.is_boss and run.tier >= balance.win_tier
		_result.show_complete(session.last_payout, "CONTINUE" if wins else "TO THE SHOP")
	elif session.state == JobSession.State.FAILED:
		if job.is_boss:
			_result.show_failed(session.last_payout, "Failing a boss job ends the run.", "CONTINUE")
		else:
			_result.show_failed(session.last_payout)


func _on_payout_line(amount: int) -> void:
	_unrevealed = maxi(_unrevealed - amount, 0)
	_set_money(session.money - _unrevealed, true)


## Top-bar money: rolls to `value` with ticks; ruby when negative.
func _set_money(value: int, animate: bool) -> void:
	if _money_label == null:
		return
	if _money_tween != null and _money_tween.is_valid():
		_money_tween.kill()
	CgiFx.set_metal(_money_label, CgiFx.Metal.RUBY if value < 0 else CgiFx.Metal.GOLD)
	if not animate or value == _money_shown:
		_money_shown = value
		_money_label.text = "$%d" % value
		return
	var from := _money_shown
	_money_shown = value
	_money_tween = create_tween()
	_money_tween.tween_method(func(v: float) -> void:
		_money_label.text = "$%d" % roundi(v), float(from), float(value), clampf(absf(value - from) * 0.05, 0.12, 0.5))
	var tw := _money_label.create_tween()
	_money_label.pivot_offset = _money_label.size / 2.0
	_money_label.scale = Vector2(1.25, 1.25)
	tw.tween_property(_money_label, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = CgiTheme.get_theme()
	root.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	layer.add_child(root)

	# Top bar: gold logo + chrome job line + money.
	var top := _panel(root, Rect2())
	_top_panel = top
	_logo = _metal_label(top, "CIRCUIT STUDIO", CgiFonts.display(900), 13, CgiFx.Metal.GOLD, Color("2a1400"), 2)
	_logo.position = Vector2(8, 1)
	_title_label = _metal_label(top, "", CgiFonts.ui(800), 12, CgiFx.Metal.CHROME, Color("0a0c22"), 1, false)
	_title_label.position = Vector2(_logo.position.x + _logo.get_minimum_size().x + 14.0, 2)
	_money_label = _metal_label(top, "$0", CgiFonts.display(900), 13, CgiFx.Metal.GOLD, Color("2a1400"), 2)
	_money_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_money_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_money_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_money_label.offset_right = -10.0
	_money_label.offset_top = 1.0
	_modes_button = _button(top, "WORKSHOPS")
	_modes_button.tooltip_text = "Back to the workshop select (quits this run)"
	_modes_button.add_theme_font_size_override("font_size", 8)
	_modes_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_modes_button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_modes_button.offset_right = -64.0
	_modes_button.offset_top = 2.0
	_modes_button.offset_bottom = 18.0
	_modes_button.custom_minimum_size = Vector2(78, 16)
	_modes_button.pressed.connect(_on_modes_pressed)

	# Left toolbar.
	var left := _panel(root, Rect2())
	_left_panel = left
	var box := VBoxContainer.new()
	box.position = Vector2(4, 5)
	box.custom_minimum_size = Vector2(TOOLBAR_W - 8.0, 0)
	box.add_theme_constant_override("separation", 4)
	left.add_child(box)
	for spec: Array in [[&"pointer", "PTR", "Pointer (V)"], [&"stamp", "STAMP", "Stamp (S)"],
			[&"wire", "WIRE", "Wire (W)"], [&"cutter", "CUT", "Cutters (X)"]]:
		var b := _tool_button(box, spec[1], spec[2])
		b.toggle_mode = true
		if spec[0] == &"stamp":
			b.pressed.connect(_stamp_drawer_part)
		else:
			b.pressed.connect(set_tool.bind(spec[0]))
		_tool_buttons[spec[0]] = b
	var probe := _tool_button(box, "PROBE", "Probe (P)")
	probe.toggle_mode = true
	probe.pressed.connect(set_tool.bind(&"probe"))
	_tool_buttons[&"probe"] = probe
	_probe_button = probe
	# Ground symbols: a free, unlimited shortcut back to battery −, so a tool, not a
	# drawer part. Stamps the ground part.
	_gnd_button = _tool_button(box, "GND", "Ground (G): stamp a ground symbol, the same as wiring to battery −")
	_gnd_button.toggle_mode = true
	_gnd_button.pressed.connect(_pick_part.bind(PartLibrary.get_def("ground")))
	_rail_button = _tool_button(box, "+5V", "+5V (H): stamp a logic 1")
	_rail_button.toggle_mode = true
	_rail_button.pressed.connect(_pick_part.bind(PartLibrary.get_def("rail_5v")))
	_undo_button = _tool_button(box, "UNDO", "Undo (Ctrl+Z)")
	_undo_button.pressed.connect(func() -> void: editor.undo())
	_redo_button = _tool_button(box, "REDO", "Redo (Ctrl+Y)")
	_redo_button.pressed.connect(func() -> void: editor.redo())

	# Gadget rack shelf above the canvas.
	_rack = GadgetRack.new()
	root.add_child(_rack)
	_rack.moved.connect(_on_rack_moved)
	_rack.consumable_pressed.connect(_on_consumable)

	# Bottom parts drawer: a rendered model of each part with its price.
	var drawer := _panel(root, Rect2())
	_drawer_panel = drawer
	# The row scrolls sideways when the window is too narrow for every part (the
	# mouse wheel scrolls it).
	_drawer_scroll = ScrollContainer.new()
	_drawer_scroll.position = Vector2(6, 5)
	_drawer_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_drawer_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	drawer.add_child(_drawer_scroll)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	_drawer_scroll.add_child(row)
	# Every mode's parts get a button; _refresh_drawer shows the run's mode and job.
	var defs: Array[PartDef] = []
	for m: String in RunState.MODES:
		for d: PartDef in RunState.drawer_parts(m):
			if not defs.has(d):
				defs.append(d)
	defs.sort_custom(RunState.drawer_before)
	for def: PartDef in defs:
		if def.is_label():
			continue  # ground: the GND tool button
		var b := _button(row, "")
		b.custom_minimum_size = Vector2(52, 50)
		b.tooltip_text = def.display_name
		b.toggle_mode = true
		b.pressed.connect(_pick_part.bind(def))
		b.gui_input.connect(_on_drawer_input.bind(def))
		_drawer_buttons[def] = b
		_add_part_model(b, def)

	# Right job panel.
	var right := _panel(root, Rect2())
	_right_panel = right
	var col := VBoxContainer.new()
	col.position = Vector2(6, 4)
	_right_col = col
	right.add_child(col)
	# Job card (client, spec, rules): as tall as its content, scrolling only if a big
	# job overflows, so TEST and the tally below always keep their room.
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	_card_scroll = scroll
	var card := VBoxContainer.new()
	_card = card
	card.minimum_size_changed.connect(_fit_card)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_constant_override("separation", 2)
	scroll.add_child(card)
	_section_header(card, "CLIENT")
	_difficulty = DifficultyPips.new()
	_difficulty.visible = false
	card.add_child(_difficulty)
	_client_label = _label(card)
	_client_label.custom_minimum_size = Vector2(0, 0)
	_client_label.add_theme_font_size_override("font_size", 9)
	_client_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_client_label.add_theme_color_override("font_outline_color", Color("0a0c22"))
	_client_label.add_theme_constant_override("outline_size", 2)
	CgiFx.metal_text(_client_label, CgiFx.Metal.PEARL, false)
	_section_header(card, "SPEC")
	# Spec read-out: a bbcode table, since the proportional font can't align columns with spaces.
	_spec_label = RichTextLabel.new()
	_spec_label.bbcode_enabled = true
	_spec_label.fit_content = true
	_spec_label.scroll_active = false
	_spec_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_spec_label.add_theme_constant_override("table_h_separation", 10)
	_spec_label.add_theme_constant_override("table_v_separation", 1)
	card.add_child(_spec_label)
	_scope = ScopeView.new()
	_scope.visible = false
	_scope.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_child(_scope)
	# Target and payout.
	_info_label = _rich_label(card)
	_info_label.custom_minimum_size = Vector2(0, 0)
	_info_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info_label.add_theme_font_size_override("normal_font_size", 9)
	# During a job the tally takes the spare height (status line right under the job
	# card); elsewhere this spacer does, and the tally keeps its job size. _fit_card.
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(spacer)
	_spacer = spacer
	_status_label = _rich_label(col)
	_status_label.minimum_size_changed.connect(_fit_card)
	_test_button = _button(col, "TEST")
	# Tests-left bulbs sit inside the TEST button, on its right.
	_pips = TestPips.new()
	_pips.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_pips.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_pips.offset_right = -8.0
	_pips.offset_top = -6.0
	_pips.offset_bottom = 6.0
	_test_button.add_child(_pips)
	_test_button.custom_minimum_size = Vector2(0, 34)
	CgiTheme.apply_test_button(_test_button)
	_test_button.pressed.connect(_on_test_pressed)
	_tally = TallyLog.new()
	_tally.custom_minimum_size = Vector2(RIGHT_W - 12.0, TALLY_H)
	_tally.resized.connect(func() -> void:
		if _in_job():
			_tally_job_h = _tally.size.y)
	col.add_child(_tally)
	_tally.event_shown.connect(_on_tally_event)
	_tally.finished.connect(_on_tally_finished)

	# Juice every button now that their contents exist; TEST glints to invite a click.
	for b: Button in _tool_buttons.values() + [_undo_button, _redo_button, _test_button]:
		CgiFx.juice_button(b)
	for b: Button in _drawer_buttons.values():
		CgiFx.juice_button(b)
	CgiFx.idle_shine(_test_button)

	# PASS / FAIL banner over the canvas.
	_banner = _metal_label(root, "", CgiFonts.display(900), 44, CgiFx.Metal.GOLD, Color("12051c"), 5)
	_banner.add_theme_constant_override("shadow_offset_x", 4)
	_banner.add_theme_constant_override("shadow_offset_y", 5)
	_banner.add_theme_constant_override("shadow_outline_size", 6)
	_banner.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.visible = false

	# Run screens over the canvas: job board, shop, end of job / end of run.
	_board = BoardPanel.new()
	root.add_child(_board)
	_board.accept_pressed.connect(_on_accept)
	_board.reroll_pressed.connect(_on_board_reroll)
	_board.parts_pressed.connect(func() -> void:
		_board.close()
		_shop.open(run, true))
	_shop = ShopPanel.new()
	root.add_child(_shop)
	_shop.buy_gadget.connect(_on_buy_gadget)
	_shop.buy_consumable.connect(_on_buy_consumable)
	_shop.buy_part.connect(_on_buy_part)
	_shop.sell_gadget.connect(_on_sell_gadget)
	_shop.reroll_pressed.connect(_on_shop_reroll)
	_shop.done_pressed.connect(func() -> void:
		if _shop.parts_only:
			# Back from BUY PARTS to the board (its NEEDS lines see the new parts).
			_shop.close()
			_board.open(run)
			return
		run.leave_shop()
		_enter_phase())
	_result = ResultPanel.new()
	root.add_child(_result)
	_result.line_revealed.connect(_on_payout_line)
	_result.next_pressed.connect(_on_result_next)
	_result.restart_pressed.connect(_choose_mode)
	_mode_panel = ModePanel.new()
	root.add_child(_mode_panel)
	_mode_panel.mode_chosen.connect(_start_run)
	_mode_panel.tutorial_chosen.connect(_open_lessons)
	_lesson_panel = LessonPanel.new()
	root.add_child(_lesson_panel)
	_lesson_panel.lesson_chosen.connect(_start_lesson)
	_lesson_panel.back_pressed.connect(_choose_mode)

	_code_panel = CodePanel.new()
	root.add_child(_code_panel)
	_code_panel.closed.connect(_on_code_closed)
	_overlays.assign([_code_panel, _board, _shop, _result, _mode_panel, _lesson_panel])
	# The lesson's step box, over everything but the result screen it hides for.
	_tutorial_panel = TutorialPanel.new()
	_tutorial_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tutorial_panel.target_rect = _tutorial_target
	_tutorial_panel.next_pressed.connect(_on_tutorial_next)
	root.add_child(_tutorial_panel)
	_layout()
	get_viewport().size_changed.connect(_on_window_resized)

	# CD-ROM style intro: panels fly in from their edges.
	CgiFx.slide_in(top, Vector2(0, -24), 0.0, 0.45)
	CgiFx.slide_in(_rack, Vector2(0, -54), 0.05, 0.45)
	CgiFx.slide_in(left, Vector2(-TOOLBAR_W - 8.0, 0), 0.08)
	CgiFx.slide_in(right, Vector2(170, 0), 0.14)
	CgiFx.slide_in(drawer, Vector2(0, 70), 0.2)
	CgiFx.glint_soon(_logo, 0.6)


func _panel(parent: Control, r: Rect2) -> Panel:
	var p := Panel.new()
	p.position = r.position
	p.size = r.size
	parent.add_child(p)
	return p


func _tool_button(parent: Control, text: String, tip: String) -> Button:
	var b := _button(parent, text)
	b.custom_minimum_size = Vector2(TOOLBAR_W - 8.0, 30)
	b.tooltip_text = tip
	b.add_theme_font_size_override("font_size", 9)
	return b


## A PartView fitted into a drawer button, with a caption underneath.
func _add_part_model(b: Button, def: PartDef) -> void:
	var view := PartView.new()
	view.show_label = false
	view.setup(PlacedPart.new(def, Vector2i.ZERO))
	var r := view.get_rect()
	var s := minf(minf(44.0 / r.size.x, 30.0 / r.size.y), 0.8)
	view.scale = Vector2(s, s)
	b.add_child(view)
	var caption := Label.new()
	caption.text = def.net_label if def.is_label() else def.get_short_name()
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.add_theme_font_override("font", CgiFonts.ui(800))
	caption.add_theme_font_size_override("font_size", 7)
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(caption)
	b.set_meta("caption", caption)
	# Caption spans the button's bottom strip; the model fills the space above it.
	const CAPTION_H := 13.0
	caption.anchor_left = 0.0
	caption.anchor_right = 1.0
	caption.anchor_top = 1.0
	caption.anchor_bottom = 1.0
	caption.offset_left = 0.0
	caption.offset_right = 0.0
	caption.offset_top = -CAPTION_H - 3.0
	caption.offset_bottom = -3.0
	var place := func() -> void:
		var area := Vector2(b.size.x, b.size.y - CAPTION_H - 3.0)
		view.position = area / 2.0 + Vector2(0, 1) - r.get_center() * s
	b.resized.connect(place)
	place.call()
	# Lab Coupon bonus badge, top-right ("+10"); shown by _refresh_drawer.
	var badge := Label.new()
	badge.visible = false
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_theme_font_override("font", CgiFonts.ui(900))
	badge.add_theme_font_size_override("font_size", 7)
	badge.add_theme_color_override("font_color", Color("ffd84a"))
	badge.add_theme_color_override("font_outline_color", Color("2a1400"))
	badge.add_theme_constant_override("outline_size", 3)
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	badge.anchor_left = 1.0
	badge.anchor_right = 1.0
	badge.offset_left = -30.0
	badge.offset_right = -3.0
	badge.offset_top = 1.0
	b.add_child(badge)
	b.set_meta("badge", badge)


## Metallic lettering (see CgiFx.metal_text) with a dark outline and drop shadow.
func _metal_label(parent: Control, text: String, font: Font, size: int, metal: CgiFx.Metal,
		outline: Color, outline_size: int, glint: bool = true) -> Label:
	return CgiFx.metal_label(parent, text, font, size, metal, outline, outline_size, glint)


func _button(parent: Control, text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	parent.add_child(b)
	return b


## Small gold caps heading over a group in the job panel.
func _section_header(parent: Control, text: String) -> Label:
	var l := _metal_label(parent, text, CgiFonts.display(800), 9, CgiFx.Metal.GOLD, Color("2a1400"), 2, false)
	l.add_theme_constant_override("shadow_offset_y", 1)
	return l


## Pearl-faced bbcode text on the panel (status, job info).
func _rich_label(parent: Control) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.custom_minimum_size = Vector2(RIGHT_W - 12.0, 0)
	r.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	r.add_theme_font_override("normal_font", CgiFonts.ui(600))
	r.add_theme_font_override("bold_font", CgiFonts.ui(800))
	r.add_theme_font_size_override("normal_font_size", 10)
	r.add_theme_font_size_override("bold_font_size", 10)
	r.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	r.add_theme_constant_override("shadow_offset_x", 1)
	r.add_theme_constant_override("shadow_offset_y", 1)
	r.add_theme_constant_override("shadow_outline_size", 1)
	r.add_theme_color_override("font_outline_color", Color("0a0c22"))
	r.add_theme_constant_override("outline_size", 2)
	parent.add_child(r)
	CgiFx.metal_text(r, CgiFx.Metal.PEARL, false)
	return r


func _label(parent: Control) -> Label:
	var l := Label.new()
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(RIGHT_W - 12.0, 0)
	parent.add_child(l)
	return l


# --- Text formatting --------------------------------------------------------------

## Spec colours: names / wanted values, the player's live values, dim rules.
const SPEC_GOLD := "#ffd84a"
const SPEC_NOW := "#7af0ff"
const SPEC_DIM := "#56648a"
const SPEC_GOOD := "#7dff8a"
const SPEC_BAD := "#ff6a5a"
const SPEC_SIG := "#c890ff"
## Every other row gets this background, so a row is easy to follow across.
const SPEC_STRIPE := "#ffffff12"
## The truth table row a display job's canvas display is showing.
const SPEC_SHOWN := "#ffd84a38"


## Truth table: the pin names, then one striped row per input combination. Each
## wanted output is coloured by what the circuit gives right now: green = matches,
## red = wrong (so it gives the other value), gold = not driven / not wired yet.
## Display jobs: `shown_row` (the row on the canvas display) is highlighted, and a
## 7-segment job adds the digit each row should show.
static func _format_spec(job: JobDef, live: SpecResult = null, shown_row: int = -1, unwired: Array[String] = []) -> String:
	if job.spec.has("logic"):
		return _format_hybrid_spec(job, live, shown_row, unwired)
	if job.spec_type == "analog":
		return _format_analog_spec(job, live)
	if job.spec_type == "waveform":
		return _format_wave_spec(job, live)
	if job.spec_type != "truth_table" and job.spec_type != "sequence":
		return "Spec: %s" % job.spec_type
	var ins: Array = job.spec.get("inputs", [])
	var outs: Array = job.spec.get("outputs", [])
	var rows: Array = job.spec.get("rows", [])
	var show_live := live != null and live.rows.size() == rows.size()
	var cells: Array[String] = []
	# Sequence jobs: one row per clock tick, numbered.
	var seq := job.spec_type == "sequence"
	if seq:
		cells.append(_cell("[font_size=7][color=%s]TICK[/color][/font_size]" % SPEC_DIM))
	for name: Variant in ins:
		cells.append(_cell("[b]%s[/b]" % str(name)))
	cells.append(_cell("[color=%s]|[/color]" % SPEC_DIM))
	for name: Variant in outs:
		cells.append(_cell("[b][color=%s]%s[/color][/b]" % [SPEC_GOLD, str(name)]))
	var show: Array = (job.spec.get("display", {}) as Dictionary).get("show", [])
	var show_col := show.size() == rows.size()
	if show_col:
		cells.append(_cell("[font_size=7][color=%s]SHOW[/color][/font_size]" % SPEC_GOLD))
	for r in rows.size():
		var row: Array = rows[r]
		var bg := SPEC_STRIPE if r % 2 == 0 else ""
		if r == shown_row:
			bg = SPEC_SHOWN
		if seq:
			cells.append(_cell("[color=%s]%d[/color]" % [SPEC_DIM, r + 1], bg))
		for v: Variant in row.slice(0, ins.size()):
			cells.append(_cell(str(v), bg))
		cells.append(_cell("[color=%s]|[/color]" % SPEC_DIM, bg))
		var want: Array = row.slice(ins.size())
		for k in want.size():
			var col := SPEC_GOLD
			if show_live:
				var lr: Dictionary = live.rows[r]
				var got: int = (lr["actual"] as Array)[k]
				var broken: bool = lr["short"] or not lr["settled"]
				if got != DigitalSolver.X:
					col = SPEC_GOOD if got == int(want[k]) and not broken else SPEC_BAD
			cells.append(_cell("[b][color=%s]%s[/color][/b]" % [col, str(want[k])], bg))
		if show_col:
			cells.append(_cell("[b][color=%s]%s[/color][/b]" % [SPEC_NOW, str(show[r])], bg))
	var columns := ins.size() + 1 + outs.size() + (1 if show_col else 0) + (1 if seq else 0)
	var table := "[center][table=%d]%s[/table][/center]" % [columns, "".join(cells)]
	if seq:
		# SpecChecker._check_sequence: outputs are read, then CLK ticks.
		table = "[center][font_size=7][color=#9ab8e0]%s ticks after each row, from 0[/color][/font_size][/center]\n" % [
			str(job.spec.get("clock", "CLK"))] + table.replace("padding=3,1,3,1", "padding=3,0,3,0")
	if job.spec.has("display"):
		# A column per display pin: tight cells, so the table fits the card.
		table = table.replace("padding=3,1,3,1", "padding=1,1,1,1")
	return table


## Hybrid spec: the battery and each output's window on top, then a truth table of
## the switch settings: inputs (bits; SIG in volts), then per output ON or – (off).
## Live, each output cell shows what the circuit gives in that row (mA, or mW for a
## LOAD), green in spec, red out; the row on the canvas is marked. An output in
## `unwired` (a pin not wired yet) keeps showing its target.
static func _format_hybrid_spec(job: JobDef, live: SpecResult, shown_row: int, unwired: Array[String] = []) -> String:
	var spec := job.spec
	var logic: Dictionary = spec["logic"]
	var ins: Array = logic.get("inputs", [])
	var analog_ins: Array = logic.get("analog", [])
	var rows: Array = logic.get("rows", [])
	var outs := BoardPanel.hybrid_outputs(spec)
	var checks: Array = spec.get("checks", [])
	var text := "[center]BATTERY [b][color=%s]%s[/color][/b]" % [SPEC_GOLD, Units.supply(float(spec.get("supply", 0.0)))]
	for o: Dictionary in outs:
		var on: Dictionary = o["on"]
		if not on.is_empty():
			text += "\n[b][color=%s]%s[/color][/b] ON = %s" % [SPEC_GOLD, o["name"], _nobreak(BoardPanel.want_text(on))]
	text += "[/center]"
	var cells: Array[String] = []
	for name: Variant in ins:
		cells.append(_cell("[b]%s[/b]" % str(name)))
	cells.append(_cell("[color=%s]|[/color]" % SPEC_DIM))
	for o: Dictionary in outs:
		cells.append(_cell("[b][color=%s]%s[/color][/b]" % [SPEC_GOLD, o["name"]]))
	var show_live := live != null and live.checks.size() == checks.size()
	for r in rows.size():
		var bg := SPEC_STRIPE if r % 2 == 0 else ""
		if r == shown_row:
			bg = SPEC_SHOWN
		var row: Array = rows[r]
		for k in ins.size():
			var v := float(row[k])
			var txt := ("[color=%s]%s[/color]" % [SPEC_SIG, Units.num(v)]) if analog_ins.has(ins[k]) else ("1" if v > 0.0 else "0")
			cells.append(_cell(txt, bg))
		cells.append(_cell("[color=%s]|[/color]" % SPEC_DIM, bg))
		for o: Dictionary in outs:
			var idx: int = (o["checks"] as Dictionary).get(r, -1)
			if idx < 0:
				cells.append(_cell("", bg))
				continue
			var c: Dictionary = checks[idx]
			var off: bool = c.get("off", false)
			var txt := "–" if off else "ON"
			var col := SPEC_GOLD
			# Nothing wired to this output yet: show what it wants, not a reading.
			if show_live and not unwired.has(str(o["name"])):
				var lc: Dictionary = live.checks[idx]
				var v := float(lc["value"])
				txt = Units.num(v * 1000.0, 1 if c["kind"] == "led" else 0)
				if live.short:
					txt = "SHORT"
				elif not live.burnt.is_empty() and not off and v > float(c["max"]):
					txt = "BURNS"
				col = SPEC_GOOD if lc["ok"] and not live.short else SPEC_BAD
			cells.append(_cell("[b][color=%s]%s[/color][/b]" % [col, txt], bg))
	var columns := ins.size() + 1 + outs.size()
	return text + "\n[center][table=%d]%s[/table][/center]" % [columns, "".join(cells)]


## Analog spec: the battery (and signal) on top, then one striped row per reading:
## what is measured (with the signal level it's read at underneath), the wanted
## value with its unit, and what the circuit reads now (green in spec, red out).
static func _format_analog_spec(job: JobDef, live: SpecResult) -> String:
	var cells: Array[String] = []
	for h: Array in [["", SPEC_GOLD], ["WANT", SPEC_GOLD], ["NOW", SPEC_NOW]]:
		cells.append(_cell("[font_size=7][color=%s]%s[/color][/font_size]" % [h[1], h[0]]))
	var checks: Array = job.spec.get("checks", [])
	var levels: Array = (job.spec.get("signal", {}) as Dictionary).get("levels", [])
	for i in checks.size():
		var c: Dictionary = checks[i]
		var bg := SPEC_STRIPE if i % 2 == 0 else ""
		var want := BoardPanel.want_text(c)
		var watts := BoardPanel.power_in_watts(c)
		var name := "[b][color=%s]%s[/color][/b]" % [SPEC_GOLD, BoardPanel.check_name(c)]
		if c.has("level") and int(c["level"]) < levels.size():
			name += "\n[font_size=7][color=%s]%s[/color][/font_size]" % [SPEC_SIG, SpecChecker.level_name(job.spec, int(c["level"]))]
		var now := "[color=%s]–[/color]" % SPEC_DIM
		if live != null and i < live.checks.size():
			var lc: Dictionary = live.checks[i]
			var v := float(lc["value"])
			# Number only: the unit is right beside it in WANT.
			var txt := Units.reading(str(c["kind"]), v).get_slice(" ", 0)
			if watts:
				txt = "%.2f" % v
			if live.short:
				txt = "SHORT"
			elif live.burnt.size() > 0 and c["kind"] == "led" and v > float(c["max"]):
				txt = "BURNS!"
			now = "[color=%s]%s[/color]" % [SPEC_GOOD if lc["ok"] and not live.short else SPEC_BAD, txt]
		cells.append(_cell(name, bg))
		cells.append(_cell(_nobreak(want), bg))
		cells.append(_cell(_nobreak(now), bg))
	var text := "[center]BATTERY [b][color=%s]%s[/color][/b]" % [SPEC_GOLD, Units.supply(float(job.spec.get("supply", 0.0)))]
	if not levels.is_empty():
		var sig: Dictionary = job.spec["signal"]
		var shown: Array = sig.get("names", []) if SpecChecker.is_env(job.spec) else \
			levels.map(func(lv: Variant) -> String: return Units.num(float(lv)))
		text += "\n%s [b][color=%s]%s%s[/color][/b]" % [sig.get("label", "SIG"), SPEC_SIG,
			" / ".join(shown), "" if SpecChecker.is_env(job.spec) else " V"]
	var aux := float(job.spec.get("aux_mains", 0.0))
	if aux > 0.0:
		text += "\nMAINS [b][color=%s]%s AC[/color][/b]" % [SPEC_GOLD, Units.supply(aux)]
	return text + "[/center]\n[center][table=3]%s[/table][/center]" % "".join(cells)


## Timing spec: the battery, then one row per check: what is watched, the wanted
## rate / delay, and what the circuit does now (the scope below shows the traces).
static func _format_wave_spec(job: JobDef, live: SpecResult) -> String:
	var cells: Array[String] = []
	for h: Array in [["", SPEC_GOLD], ["WANT", SPEC_GOLD], ["NOW", SPEC_NOW]]:
		cells.append(_cell("[font_size=7][color=%s]%s[/color][/font_size]" % [h[1], h[0]]))
	var checks: Array = job.spec.get("checks", [])
	for i in checks.size():
		var c: Dictionary = checks[i]
		var bg := SPEC_STRIPE if i % 2 == 0 else ""
		var now := "[color=%s]–[/color]" % SPEC_DIM
		if live != null and i < live.checks.size():
			var lc: Dictionary = live.checks[i]
			var txt := ScopeView._reading(c, lc)
			# Bare numbers, as in the analog spec: the unit is right beside it in WANT.
			if c["kind"] == "blink" and float(lc.get("freq", 0.0)) > 0.0:
				txt = Units.num(float(lc["freq"]), 2)
				if c.has("duty_min"):
					txt += "\n" + Units.percent(float(lc.get("duty", 0.0)))
			elif c["kind"] == "delay" and float(lc.get("first_on", -1.0)) >= 0.0:
				txt = Units.num(float(lc["first_on"]), 2)
			if live.short:
				txt = "SHORT"
			elif not live.burnt.is_empty():
				txt = "BURNT"
			now = "[color=%s]%s[/color]" % [SPEC_GOOD if lc["ok"] and not live.short and live.burnt.is_empty() else SPEC_BAD, txt]
		cells.append(_cell("[b][color=%s]%s[/color][/b]" % [SPEC_GOLD, BoardPanel.check_name(c)], bg))
		cells.append(_cell(_nobreak(BoardPanel.want_text(c)), bg))
		cells.append(_cell(_nobreak(now), bg))
	var text := "[center]%s [b][color=%s]%s[/color][/b][/center]" % [BoardPanel.supply_name(job.spec), SPEC_GOLD, BoardPanel.supply_value(job.spec)]
	# A pulsed signal (coil jobs): its level and when it is on.
	var sig: Dictionary = job.spec.get("signal", {})
	var pulse: Array = sig.get("pulse", [])
	if pulse.size() >= 2:
		text += "\n[center]%s [b][color=%s]%s V[/color][/b]  %s[/center]" % [sig.get("label", "SIG"), SPEC_SIG,
			Units.num(float((sig.get("levels", [0.0, 0.0]) as Array)[1])),
			_nobreak("ON %s-%s s" % [Units.num(float(pulse[0]), 2), Units.num(float(pulse[1]), 2)])]
	return text + "\n[center][table=3]%s[/table][/center]" % "".join(cells)


## Timing jobs: plays the latest time-step run on the canvas in real time, looping,
## so LEDs blink and the Probe reads the moment shown.
func _process(delta: float) -> void:
	if _display_live != null and _in_job():
		_display_t += delta
		if _display_t >= DISPLAY_ROW_SECONDS:
			_display_t = 0.0
			_display_row = (_display_row + 1) % maxi(_row_count(), 1)
			_show_display_row()
	if _transient == null or _transient.steps == 0 or not _in_job():
		return
	_play_t += delta
	var step := _transient.step_at(_play_t)
	if step != _play_step:
		_play_step = step
		canvas.show_frame(_transient.frame(step))
	_scope.set_playhead(_transient.time_of(step))


## Display jobs: the canvas display shows what the circuit gives for one truth table
## row at a time, stepping through the rows; the spec table marks that row.
const DISPLAY_ROW_SECONDS := 1.2
var _display_live: SpecResult
## Labels of job parts with a pin not yet wired (see _on_editor_changed).
var _unwired_outputs: Array[String] = []
var _display_row := 0
var _display_t := 0.0


## Rows the playback steps through: truth table rows, or hybrid input rows.
func _row_count() -> int:
	if _display_live == null:
		return 0
	if session.job != null and session.job.spec.has("logic"):
		return _display_live.analog_states.size()
	return _display_live.rows.size()


func _show_display_row() -> void:
	if _display_live == null or session.job == null:
		return
	if session.job.spec.has("logic"):
		# Hybrid: the canvas lights what the circuit does with this row's switches.
		if _display_row < _display_live.analog_states.size():
			canvas.analog = _display_live.analog_states[_display_row]
			canvas.refresh()
		_spec_label.text = _format_spec(session.job, _display_live, _display_row, _unwired_outputs)
		return
	var mask := 0
	if _display_row < _display_live.rows.size():
		var actual: Array = (_display_live.rows[_display_row] as Dictionary)["actual"]
		for i in actual.size():
			if int(actual[i]) == DigitalSolver.HIGH:
				mask |= 1 << i
	canvas.set_display(mask)
	_spec_label.text = _format_spec(session.job, _display_live, _display_row, _unwired_outputs)


## A padded table cell, optionally on a background colour.
static func _cell(content: String, bg: String = "") -> String:
	if bg == "":
		return "[cell padding=3,1,3,1]%s[/cell]" % content
	return "[cell bg=%s padding=3,1,3,1]%s[/cell]" % [bg, content]


## Keeps a value and its unit on one line ("10.5 mA" must not wrap at the space).
static func _nobreak(s: String) -> String:
	return s.replace(" ", String.chr(0xA0))


## A check's label with the signal level it is read at: "LED @0V".
static func _check_label(spec: Dictionary, c: Dictionary, label: String) -> String:
	if not c.has("level"):
		return label
	var levels: Array = (spec.get("signal", {}) as Dictionary).get("levels", [])
	var i := int(c["level"])
	if i < 0 or i >= levels.size():
		return label
	if SpecChecker.is_env(spec):
		return "%s @%s" % [label, ((spec["signal"] as Dictionary).get("names", []) as Array)[i]]
	return "%s @%sV" % [label, Units.num(float(levels[i]))]


## Turns a scored test into the script TallyLog.play() performs.
func _build_tally(ctx: ScoreContext) -> Dictionary:
	var res := ctx.spec_result
	var rows: Array = []
	for row: Dictionary in res.rows:
		# Double spaces: Orbitron's space is narrow.
		rows.append({"text": "%s  >  %s" % [_fmt_ints((row["inputs"] as Dictionary).values(), "  "), _fmt_ints(row["actual"], "  ")], "ok": row["ok"]})
	for c: Dictionary in res.checks:
		var txt := ""
		if c["kind"] in ["blink", "delay", "order", "dc", "state"]:
			txt = ScopeView._reading(c, c)
		else:
			txt = Units.reading(str(c["kind"]), float(c["value"]))
		rows.append({"text": "%s  %s" % [_check_label(ctx.job.spec, c, str(c["label"])), "SHORT" if res.short else txt], "ok": c["ok"] and res.passed})
	var events: Array = []
	for ev: Dictionary in ctx.events:
		var amount: String = TallyLog._num(float(ev["amount"]))
		var source := _source_name(str(ev["source"]))
		var text := ""
		var color := "#d8e4ff"
		var part_id := -1
		var src_all := str(ev["source"])
		var gadget_id := src_all.trim_prefix("gadget:") if src_all.begins_with("gadget:") else ""
		match ev["kind"]:
			"base":
				text = "BASE %s x %s" % [TallyLog._num(float(ev["chips"])), TallyLog._num(float(ev["mult"]))]
			"chips":
				text = "+%s chips %s" % [amount, source]
				color = "#5ec8ff"
				var src := str(ev["source"])
				if src.begins_with("part:"):
					part_id = int(src.trim_prefix("part:"))
			"mult":
				text = "+%s mult %s" % [amount, source]
				color = "#ff6a6a"
			"xmult":
				text = "x%s mult %s" % [amount, source]
				color = "#ff7af0"
		events.append({"text": text, "color": color, "chips": ev["chips"], "mult": ev["mult"],
			"amount": ev["amount"], "part_id": part_id, "gadget_id": gadget_id})
	return {
		"test_number": ctx.test_number, "passed": ctx.passed, "message": res.message,
		"rows": rows, "events": events, "chips": ctx.chips, "mult": ctx.mult, "score": ctx.score,
		"target": session.target(),
	}


func _source_name(source: String) -> String:
	if source.begins_with("part:"):
		var part := editor.schematic.get_part(int(source.trim_prefix("part:")))
		if part != null:
			return part.def.get_short_name()
	if source.begins_with("gadget:"):
		var id := source.trim_prefix("gadget:")
		for g: Gadget in run.gadgets:
			if g.get_id() == id:
				return g.def.display_name
		return id.capitalize()
	return BONUS_NAMES.get(source, source)


static func _fmt_ints(values: Array, sep: String = " ") -> String:
	var parts: Array[String] = []
	for v: Variant in values:
		parts.append(str(v))
	return sep.join(parts)


## Shrinks a drawer caption's font (7 px down to 5) until its text fits the button
## width with a small margin, so long names like "RESISTOR x3" stay inside.
func _fit_caption(caption: Label, width: float) -> void:
	const MAX_PX := 7
	const MIN_PX := 5
	const MARGIN := 6.0
	var font := CgiFonts.ui(800)
	var px := MAX_PX
	while px > MIN_PX and font.get_string_size(caption.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > width - MARGIN:
		px -= 1
	caption.add_theme_font_size_override("font_size", px)


# --- Layout ------------------------------------------------------------------------

## Places the panels around the window's edges; the canvas area takes the rest, so
## a bigger window means a bigger canvas. Panels keep their size.
func _layout() -> void:
	var vs := get_viewport_rect().size
	_view_size = vs
	_top_panel.position = Vector2.ZERO
	_top_panel.size = Vector2(vs.x, TOP_H)
	_left_panel.position = Vector2(0, TOP_H)
	_left_panel.size = Vector2(TOOLBAR_W, vs.y - TOP_H - DRAWER_H)
	_rack.position = Vector2(TOOLBAR_W, TOP_H)
	_rack.size = Vector2(vs.x - RIGHT_W - TOOLBAR_W, RACK_H)
	_drawer_panel.position = Vector2(0, vs.y - DRAWER_H)
	_drawer_panel.size = Vector2(vs.x - RIGHT_W, DRAWER_H)
	_drawer_scroll.size = Vector2(_drawer_panel.size.x - 12.0, DRAWER_H - 5.0)
	_right_panel.position = Vector2(vs.x - RIGHT_W, TOP_H)
	_right_panel.size = Vector2(RIGHT_W, vs.y - TOP_H)
	_right_col.custom_minimum_size = Vector2(RIGHT_W - 12.0, vs.y - TOP_H - 8.0)
	_right_col.size = _right_col.custom_minimum_size
	_fit_card()
	_canvas_area = Rect2(TOOLBAR_W, TOP_H + RACK_H, vs.x - RIGHT_W - TOOLBAR_W, vs.y - TOP_H - RACK_H - DRAWER_H)
	for o: Control in _overlays:
		o.position = _canvas_area.position
		o.size = _canvas_area.size
	if _tutorial_panel != null:
		_tutorial_panel.set_area(_canvas_area)


func _on_window_resized() -> void:
	# Keep the grid point at the canvas area's top-left where it was.
	var world := camera.position + (_canvas_area.position - _view_size / 2.0) / camera.zoom.x
	_layout()
	camera.position = world - (_canvas_area.position - _view_size / 2.0) / camera.zoom.x
	_clamp_camera()
	canvas.refresh()


## Sizes the job card's scroller to the card, capped so TEST, the status line and
## the tally's minimum height still fit in the panel.
func _fit_card() -> void:
	if _card_scroll == null or _right_col == null:
		return
	var sep := float(_right_col.get_theme_constant("separation"))
	var others := 0.0
	for c: Node in _right_col.get_children():
		if c != _card_scroll and c is Control and (c as Control).visible:
			others += (c as Control).get_combined_minimum_size().y + sep
	# The tally's fixed minimum, not its current (stretched) height.
	others += TALLY_H - _tally.get_combined_minimum_size().y
	var room := maxf(_right_col.custom_minimum_size.y - others, 40.0)
	_card_scroll.custom_minimum_size.y = minf(_card.get_combined_minimum_size().y, room)
	var in_job := _in_job()
	_tally.size_flags_vertical = Control.SIZE_EXPAND_FILL if in_job else Control.SIZE_FILL
	_spacer.size_flags_vertical = Control.SIZE_FILL if in_job else Control.SIZE_EXPAND_FILL
	var keep := _tally_job_h if _tally_job_h > 0.0 else _right_col.custom_minimum_size.y * 0.5
	_tally.custom_minimum_size.y = TALLY_H if in_job else maxf(TALLY_H, minf(keep, room))


## Empties the job card while no job is open: just the client line, no spec box.
func _clear_job_card(client_text: String) -> void:
	_difficulty.visible = false
	_client_label.text = client_text
	_spec_label.text = ""
	_spec_label.visible = false
	_scope.visible = false
	_transient = null
	_info_label.text = ""
	_status_label.text = ""


## WORKSHOPS: straight back to the mode select when no run is going, otherwise the
## first click asks ("QUIT RUN?") and a second within a few seconds quits.
func _on_modes_pressed() -> void:
	if run.lesson != null:
		_open_lessons()
		return
	if run.is_over() or _quit_armed:
		_choose_mode()
		return
	_quit_armed = true
	_modes_button.text = "QUIT RUN?"
	CgiTheme.apply_candy(_modes_button, Color("ff5a4a"), Color("9a0c18"))
	CgiSfx.play(self, "tick")
	get_tree().create_timer(3.0).timeout.connect(_disarm_quit)


func _disarm_quit() -> void:
	if not _quit_armed:
		return
	_quit_armed = false
	_modes_button.text = "WORKSHOPS"
	_modes_button.remove_theme_stylebox_override("normal")
	_modes_button.remove_theme_stylebox_override("hover")
	_modes_button.remove_theme_stylebox_override("pressed")
	_modes_button.remove_theme_stylebox_override("disabled")


func _in_job() -> bool:
	return run != null and run.phase == RunState.Phase.JOB and session.job != null and not _mode_panel.visible


## STAMP (button or S): the last drawer part, never the GND / +5V symbol those
## buttons left in the stamp tool.
func _stamp_drawer_part() -> void:
	if run != null:
		var offered := RunState.drawer_parts(run.mode).filter(func(d: PartDef) -> bool: return not d.is_label())
		if not offered.is_empty() and not offered.has(_last_drawer_part):
			_last_drawer_part = offered[0]
	_pick_part(_last_drawer_part)


## A fresh chip opens on a starter sketch.
const NEW_SKETCH := "void setup() {\n\t\n}\n\nvoid loop() {\n\t\n}\n"


func _open_code(part_id: int) -> void:
	var part := editor.schematic.get_part(part_id)
	if part == null:
		return
	if _code_panel.is_open():
		_code_panel.close()
	_code_panel.open(part_id, part.code if part.code.strip_edges() != "" else NEW_SKETCH)
	_tutorial_update()


func _on_code_closed(part_id: int, code: String) -> void:
	var part := editor.schematic.get_part(part_id)
	if part != null:
		editor.set_code(part, code)
	canvas.refresh()
	_tutorial_update()
