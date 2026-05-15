extends Control

@onready var mech_label:        Label  = $MechLabel
@onready var instruction_label: Label  = $InstructionLabel
@onready var angle_label:       Label  = $AngleLabel
@onready var back_button:       Button = $HeaderPanel/BackButton

var is_calibrating:    bool = false
var done_calibration:  bool = false
var start_calibration: bool = false

func _ready() -> void:
    mech_label.text = GameData.mechanism_name
    print("CalibScene: mechanism = ", GameData.mechanism_name)
    print("CalibScene: mech_index = ", GameData.mechanism_index)
    print("CalibScene: calib_angle = ", GameData.calib_angle)
    print("CalibScene: mech_offset = ", GameData.mech_offset)
    

    back_button.pressed.connect(func():
        PlutoComm.set_control_type("NONE")
        get_tree().change_scene_to_file("res://scenes/ChooseMechanism.tscn")
    )

    PlutoComm.button_released.connect(_on_button_released)
    PlutoComm.new_pluto_data.connect(_on_data)

    # Init device — same as Unity Start()
    PlutoComm.calibrate_start(GameData.mechanism_name)
    PlutoComm.calibrate_end(GameData.mechanism_name)

    instruction_label.text = "Press the PLUTO button to calibrate."

func _on_data() -> void:
    angle_label.text = "%.3f" % PlutoComm.angle

func _on_button_released() -> void:
    print("CalibScene: button released! is_calibrating=", is_calibrating, 
        " done=", done_calibration, " start=", start_calibration)
    if not done_calibration and not is_calibrating and not start_calibration:
        print("CalibScene: starting calibration coroutine")
        start_calibration = true
        _auto_calibrate()

func _auto_calibrate() -> void:
    is_calibrating    = true
    start_calibration = false

    var is_hoc     = GameData.mechanism_name == "HOC"
    var torque_ccw = -0.11 if is_hoc else -0.09
    var torque_cw  =  0.11 if is_hoc else  0.09

    print("CalibScene: step1 — applying CCW torque ", torque_ccw)
    instruction_label.text = "Calibrating..."
    instruction_label.modulate = Color.WHITE

    # Step 1 — CCW torque for 1.5s
    PlutoComm.set_control_type("TORQUE")
    PlutoComm.set_control_target(torque_ccw)
    await get_tree().create_timer(1.5).timeout

    print("CalibScene: step2 — calibrateStart, angle=", PlutoComm.angle)
    # Step 2 — set zero
    PlutoComm.calibrate_start(GameData.mechanism_name)
    await get_tree().create_timer(0.5).timeout

    print("CalibScene: step3 — applying CW torque ", torque_cw)
    # Step 3 — CW torque for 1.5s
    PlutoComm.set_control_target(torque_cw)
    await get_tree().create_timer(1.5).timeout

    # Step 4 — check angle
    var angle_val = PlutoComm.angle + GameData.mech_offset
    print("CalibScene: step4 — checking angle. angle=", PlutoComm.angle, 
        " angle_val=", angle_val, " expected=", GameData.calib_angle)
    is_calibrating = false

    if abs(angle_val) < 0.9 * GameData.calib_angle or abs(angle_val) > 1.1 * GameData.calib_angle:
        print("CalibScene: FAILED — angle out of range")
        PlutoComm.set_control_target(0.0)
        PlutoComm.set_control_type("NONE")
        instruction_label.text = "Try Again."
        instruction_label.modulate = Color.RED
        done_calibration  = false
        is_calibrating    = false
        start_calibration = false
        return

    print("CalibScene: SUCCESS — sending calibrateEnd")
    # Step 5 — calibrateEnd
    PlutoComm.calibrate_end(GameData.mechanism_name)
    await get_tree().create_timer(0.5).timeout

    # HOC needs extra calibrateStart + calibrateEnd
    if is_hoc:
        PlutoComm.calibrate_start(GameData.mechanism_name)
        await get_tree().create_timer(0.5).timeout
        PlutoComm.calibrate_end(GameData.mechanism_name)

    # Step 6 — stop
    PlutoComm.set_control_target(0.0)
    PlutoComm.set_control_type("NONE")
    await get_tree().create_timer(1.5).timeout

    # Step 7 — done
    print("CalibScene: all done, going to AssessmentScene")
    GameData.is_calibrated = true
    done_calibration  = true
    instruction_label.text = "Calibration Done"
    instruction_label.modulate = Color(0.24, 0.84, 0.44)

    await get_tree().create_timer(0.4).timeout
    get_tree().change_scene_to_file("res://scenes/AssessmentScene.tscn")

func _exit_tree() -> void:
    PlutoComm.set_control_type("NONE")
    if PlutoComm.button_released.is_connected(_on_button_released):
        PlutoComm.button_released.disconnect(_on_button_released)
    if PlutoComm.new_pluto_data.is_connected(_on_data):
        PlutoComm.new_pluto_data.disconnect(_on_data)
