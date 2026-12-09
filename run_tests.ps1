# Runs the GUT unit tests headless.
# Usage:  .\run_tests.ps1            (uses $env:GODOT_BIN or the default path below)
#         .\run_tests.ps1 -Godot "C:\path\to\Godot_console.exe"
param(
    [string]$Godot = $env:GODOT_BIN
)

if (-not $Godot) {
    $Godot = "D:\game_development\Godot .NET\Godot_v4.7.2-stable_mono_win64_console.exe"
}
if (-not (Test-Path $Godot)) {
    Write-Error "Godot executable not found: $Godot  (set GODOT_BIN or pass -Godot)"
    exit 2
}

$project = $PSScriptRoot

# Import first so the global class_name cache (.godot/) exists.
& $Godot --headless --path $project --import | Out-Null

& $Godot --headless --path $project -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json -gexit
exit $LASTEXITCODE
