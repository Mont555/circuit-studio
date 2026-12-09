# Circuit Studio

Roguelike circuit-building game (Balatro run structure + schematic editor). Full spec:
`Circuit Studio — Game Design Document.docx` (GDD). Godot 4.7 (.NET build, but **GDScript only**), 640×480 layout, Compatibility renderer. Stretch mode is `canvas_items` (user decision: text must be crisp), so the 640×480 layout is drawn at window resolution — don't switch back to `viewport`.

## Commands
- Run tests: `.\run_tests.ps1` (headless GUT; exit code 0 = all pass). Override engine path with `$env:GODOT_BIN`.
- Godot editor: `D:\game_development\Godot .NET\Godot_v4.7.2-stable_mono_win64.exe`

## Layout
- `data/` – Resource scripts (`PartDef`, `JobDef`, `GadgetDef`, `ConsumableDef`, `BalanceDef`, `PartLibrary`, `Catalog` loads jobs/gadgets/consumables) and `.tres` data (`parts/`, `gadgets/`, `consumables/`, `balance.tres`, `job_flavor.tres` = client/device names for generated jobs). Job base chips/mult default to the tier table in `balance.tres` (`-1` in a JobDef = use the table). Parts unlock by `PartDef.unlock_tier`; jobs can ban parts (`banned_parts`).
- `model/` – `Schematic`, `PlacedPart`, `Wire` (serialisable via `to_dict`/`from_dict`).
- `sim/` – `Netlist` (union-find), `DigitalSolver` (0/1/X), `AnalogSolver` (MNA, reference = battery − joined with ground symbols; diodes/LEDs = Vf + series R, iterated; burnout over `PartDef.max_current`; short = battery +/− joined or over its max current), `SpecChecker`/`SpecResult` (truth tables; `analog` specs = list of voltage/LED-current checks), `Scorer`/`ScoreContext`, `Units` (V/mA/Ω text).
- `run/` – headless run rules: `JobGenerator` (user decision: jobs are generated every run; difficulty = the minimum gate count of the truth table, searched exhaustively per gate set, kept in a per-tier range from `balance.tres`; knows a minimal solution in `reference_parts`), `AnalogJobGenerator` (extends it: families led/divider/two_leds/ladder/led_divider; difficulty = fewest resistors, searched over every series/parallel network of ≤3 kit resistors; minimal build kept in job meta `analog_reference`), `Progress` (user://progress.cfg; user decision: Analog mode unlocks by winning a Logic run, always unlocked in debug builds for testing), `RunState` (`mode` logic/analog: generator, drawer parts `drawer_parts()`, Gadget pool via `GadgetDef.modes`, coupon parts) (phases BOARD/JOB/SHOP/LOST/WON, tiers of 2 regular jobs + boss, board deal/reroll, shop stock/buy/sell/reroll, Gadget rack order, consumables; seeded `rng`), `JobSession` (fee, part money pending until TEST, tests left, Rewire, Lab Coupon part bonus, Penny Pincher part limit, COMPLETE/FAILED), `JobEconomy` (payout breakdown: payout, overscore, unused tests, Gadget money, interest).
- `gadgets/Gadget.gd` base + `gadgets/effects/*.gd` (one per Gadget).
- `editor/` – headless editing logic: `SchematicEditor` (edits, selection, snapshot undo/redo, TEST) and `tools/*Tool.gd` (Pointer/Stamp/Wire/Cutter/Probe; take grid points; Pointer: click a selected resistor = next value, right-click = previous, `[`/`]`, so tests drive them directly).
- `scenes/workbench/` – `Workbench.tscn` (main scene; UI built in code), `SchematicCanvas.gd` (layers: backdrop shader, wires, `PartView` per part, ghosts, overlay; call `refresh()`), `PartView.gd`, `PartArt.gd`, `*.gdshader`. Scenes only draw and route input.
- `ui/` – `CgiTheme.gd` (generated Theme, incl. `Readout` LCD label variation), `CgiFonts.gd` (user decision: ALL text is Orbitron, the logo font, bundled in `ui/fonts/`; roles are weights of it; never use SystemFont. It's proportional, so align columns with RichTextLabel `[table]`, not spaces), `CgiFx.gd` (presentation tweens: metallic text, button juice/glint, slide-ins, PASS/FAIL banner, shake, type-on), `metal_text.gdshader` (gold/chrome/ruby/pearl), `button_shine.gdshader`, `TallyLog.gd` (slot-machine test read-out: marquee bulbs, rolling counters, jackpot/fail shows; Workbench hands it finished numbers via `_build_tally`), `FxDroop.gd` (`[droop]` RichTextEffect), `CgiSfx.gd` (placeholder synthesised sounds), `ResultPanel.gd` (payout / run over), `BoardPanel.gd` (job board), `ShopPanel.gd`, `GadgetRack.gd` (rack shelf above the canvas: drag to reorder, consumable slots), `TestPips.gd`, `ModePanel.gd` (Logic/Analog select).
- `tests/unit/test_*.gd` (GUT), shared circuits in `tests/helpers/fixtures.gd`, one hand-wired reference solution per job in `tests/helpers/reference_builds.gd`.

## Rules (from the GDD)
- Typed GDScript everywhere (`var x: int`, typed arrays). Avoid `:=` on Variant values.
- `sim/` and `model/` never use Nodes or scenes: they must be testable headless.
- All balance numbers (fees, payouts, targets, chips, prices, bonus values, Gadget params) live in `.tres`, never in code.
- Adding a Gadget = a `GadgetDef` .tres + a script extending `Gadget` overriding hooks. Never edit `Scorer.gd` for a Gadget.
- Gadgets change the running mult (`ctx.add_mult` / `ctx.mul_mult`), so rack order matters. Retriggers go through `retrigger_count()`.
- Randomness only through the per-run seeded `RandomNumberGenerator` (`ScoreContext.rng`).
- Part pin conventions: gates list inputs first, output pin LAST. Gate pins (0,0),(0,2)->(4,1); NOT (0,0)->(3,0).
- Deviation from GDD (user decision): Tidy needs no crossings AND ≥ `tidy_min_parts` (3) placed parts.
- Undo is snapshot-based arrays in `SchematicEditor`, not Godot `UndoRedo` (it holds strong refs to RefCounted targets → leaks).
- Dragging/rotating a part moves wire ends on its pins and re-routes them as an L (user decision).
- Unclear design detail → simplest playable option + `# TODO(design): ...` comment.
- Write GUT tests alongside each solver and Scorer change.
- Balance safety nets: `test_job_generator.gd` samples generated jobs per tier (difficulty in range, solvable within bans/Penny Pincher, minimal build reaches the target first try with crossings, padding never earns more money); `test_job_balance.gd` does the same with real wired circuits for the hand-made fixture jobs in `tests/fixtures/jobs/` (reference builds in `tests/helpers/reference_builds.gd`). Retune numbers in `balance.tres` until both pass.
- Build milestone by milestone; stop after each for playtesting. Placeholder sounds until milestone 7.
- Art direction (user decision, overrides the GDD's pixel-art plan): early-90s pre-rendered 3D CGI CD-ROM look — glossy plastic, chrome, bevels, specular, drop shadows, teal/purple backdrops. Parts are SDF shapes lit in `scenes/workbench/part.gdshader` (style table in `PartArt.gd`); UI skins are generated in `ui/CgiTheme.gd`. New visuals should match this style.

## Milestones
1. ✅ Simulation core (Netlist, DigitalSolver, SpecChecker, Scorer + tests)
2. ✅ Schematic editor (canvas, stamp, rotate/mirror, L-wires, junction dots, cutters, undo/redo, pan/zoom; debug TEST panel)
3. ✅ One full job (job card, TEST, animated tally, payout).
4. ✅ Run loop MVP (generated jobs, live truth-table preview of the player's circuit in the spec panel, job board, tiers 1–3 with 4 jobs + 1 Penny Pincher boss each, shop with 6 Gadgets + Rewire/Lab Coupon, rack, win at tier 3 boss, game over).
5. ✅ Analog as a separate mode (user decision; Analog-only runs, full resistor kit from the start, live WANT/NOW readout + Probe, colour-coded resistors, LED glow/burnout, short sparks, Resistor Tin + Colour Code Chart Gadgets).
6. Timing · 7. Content and polish
