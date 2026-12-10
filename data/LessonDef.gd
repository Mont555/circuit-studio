class_name LessonDef
extends Resource
## A tutorial lesson (user decision: guided lessons, a set per workshop, reached from
## a TUTORIAL card only): one fixed job and the steps that walk the player through
## it. Run headless by Tutorial; the Workbench shows the step text and highlights.
##
## A step: {"text": String, "goal": Dictionary, optional "highlight": String}.
## Goals (Tutorial.goal_met):
##   {"kind": "next"}                         the player presses NEXT
##   {"kind": "tool", "tool": "wire"}         that tool is selected
##   {"kind": "place", "part": "and", "count": 1}   placed (not fixed) parts of an id
##   {"kind": "connect", "a": end, "b": end}  two pins on one net; end =
##       {"part": def id, optional "label": String, "pin": int}
##   {"kind": "value", "part": "resistor", "min": x, "max": y}   a placed part's value
##   {"kind": "wired"}                        no job pin left unwired
##   {"kind": "spec"}                         the live spec check passes
##   {"kind": "code_open"} / {"kind": "code"} the code panel is open / the panel is
##       closed and the chip's code builds and fits (JobSession.code_problem); optional
##       "contains": [words] the sketch must use
##   {"kind": "test"} / {"kind": "pass"}      a TEST was run / the job is complete
## Highlights: "tool:<name>" (also "tool:gnd" and "tool:rail", the GND / +5V buttons), "drawer:<part id>", "test", "spec", "code",
## "pin:<part id>:<label>:<pin>" (a canvas pin), "part:<part id>" (a canvas part).
@export var id: String = ""
## Workshop: digital / analog / hybrid / embedded (locked until that mode is).
@export var mode: String = "digital"
## Order within the mode's lessons.
@export var order: int = 0
@export var title: String = ""
@export_multiline var summary: String = ""
@export var job: JobDef
@export var steps: Array[Dictionary] = []
