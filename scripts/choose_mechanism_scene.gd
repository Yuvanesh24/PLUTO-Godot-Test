extends Control

const MECH_NAMES = ["WFE", "WURD", "FPS", "HOC", "FME1", "FME2"]

func _ready() -> void:
    # Reset mechanism on device first — same as Unity does in Start()
    PlutoComm.calibrate_start("NOMECH")
    PlutoComm.set_control_gain(1.0)

    # Connect each button by its node name
    for mech in MECH_NAMES:
        var btn = $MechGrid.get_node(mech)
        btn.pressed.connect(_on_mech_selected.bind(mech))

func _on_mech_selected(mech_name: String) -> void:
    # Save to GameData
    var index = GameData.MECHANISMS.find(mech_name)
    GameData.set_mechanism(index)

    # Small delay then go to calibration — same as Unity's 0.15s coroutine
    await get_tree().create_timer(0.15).timeout
    get_tree().change_scene_to_file("res://scenes/CalibrationScene.tscn")
