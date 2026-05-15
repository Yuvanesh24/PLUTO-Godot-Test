extends Control

# ── Header ────────────────────────────────────────────────────────────
@onready var mech_label:        Label  = $HeaderPanel/MechLabel
@onready var exit_button:       Button = $HeaderPanel/ExitButton

# ── AROM panel ────────────────────────────────────────────────────────
@onready var arom_track:        Control = $AromPanel/SliderContainer/SliderTrack
@onready var arom_min_cursor:   Control = $AromPanel/SliderContainer/MinCursor
@onready var arom_max_cursor:   Control = $AromPanel/SliderContainer/MaxCursor
@onready var arom_curr_cursor:  Control = $AromPanel/SliderContainer/CurrentCursor
@onready var arom_left_label:   Label   = $AromPanel/LeftLabel
@onready var arom_center_label: Label   = $AromPanel/CenterLabel
@onready var arom_right_label:  Label   = $AromPanel/RightLabel
@onready var arom_angle_label:  Label   = $AromPanel/AngleLabel
@onready var arom_status:       Label   = $AromPanel/StatusLabel
@onready var arom_prev_label:   Label   = $AromPanel/PrevAromLabel
@onready var arom_start_btn:    Button  = $AromPanel/StartButton
@onready var arom_next_btn:     Button  = $AromPanel/NextButton

# ── PROM panel ────────────────────────────────────────────────────────
@onready var prom_track:        Control = $PromPanel/SliderContainer/SliderTrack
@onready var prom_min_cursor:   Control = $PromPanel/SliderContainer/MinCursor
@onready var prom_max_cursor:   Control = $PromPanel/SliderContainer/MaxCursor
@onready var prom_curr_cursor:  Control = $PromPanel/SliderContainer/CurrentCursor
@onready var prom_left_label:   Label   = $PromPanel/LeftLabel
@onready var prom_center_label: Label   = $PromPanel/CenterLabel
@onready var prom_right_label:  Label   = $PromPanel/RightLabel
@onready var prom_angle_label:  Label   = $PromPanel/AngleLabel
@onready var prom_status:       Label   = $PromPanel/StatusLabel
@onready var prom_start_btn:    Button  = $PromPanel/StartButton
@onready var prom_next_btn:     Button  = $PromPanel/NextButton

# ── Bottom buttons ─────────────────────────────────────────────────────
@onready var redo_btn:        Button = $BottomButtons/RedoAromButton
@onready var change_mech_btn: Button = $BottomButtons/ChangeMechButton

# ── Direction text per mechanism ───────────────────────────────────────
const DIRECTION_TEXT = [
    ["Flexion",    "Extension"],
    ["Radial Dev", "Ulnar Dev"],
    ["Pronation",  "Supination"],
    ["Open",       "Open"],
    ["",           ""],
    ["",           ""],
]

# ── AROM state machine ─────────────────────────────────────────────────
enum AromState { INIT, MOVE_TO_EXTREME, ASSESS, AROM_LOCKED }
var _arom_state: AromState = AromState.INIT

# ── PROM state machine ─────────────────────────────────────────────────
enum PromState { INIT, ASSESS }
var _prom_state: PromState = PromState.INIT

# ── Which panel is active ──────────────────────────────────────────────
var _arom_selected: bool = true
var _prom_selected: bool = false

# ── Shared ────────────────────────────────────────────────────────────
var _ang_limit:         float = 78.0
var _is_button_pressed: bool  = false

const MIN_AROM_RANGE:          float = 5.0
const EXTREME_POINT_THRESHOLD: float = 2.0
const THRESHOLD_MIN:           float = 5.0
const THRESHOLD_MAX:           float = 15.0
const THRESHOLD_PERCENT:       float = 0.15

# ── AROM tracking ─────────────────────────────────────────────────────
var _arom_tmin:          float = 0.0
var _arom_tmax:          float = 0.0
var _arom_last_angle:    float = 0.0
var _forward_limit:      float = 0.0
var _backward_limit:     float = 0.0
var _dir_threshold:      float = 2.0
var _arom_confirmed:     bool  = false
var _post_fwd_reversals: int   = 0
var _post_bwd_reversals: int   = 0
var _locked_min:         float = 0.0
var _locked_max:         float = 0.0

# ── PROM tracking ─────────────────────────────────────────────────────
var _prom_tmin:       float = 0.0
var _prom_tmax:       float = 0.0
var _prom_run_once:   bool  = false
var _prom_restarting: bool  = false

# ──────────────────────────────────────────────────────────────────────
func _ready() -> void:
    PlutoComm.set_control_type("NONE")

    if GameData.mechanism_name == "HOC":
        _ang_limit = GameData.calib_angle + 10.0
    else:
        _ang_limit = GameData.mech_offset + 10.0

    _setup_labels()
    _select_arom()

    exit_button.pressed.connect(func():
        get_tree().change_scene_to_file("res://scenes/ChooseMechanismScene.tscn")
    )
    change_mech_btn.pressed.connect(func():
        get_tree().change_scene_to_file("res://scenes/ChooseMechanismScene.tscn")
    )
    arom_start_btn.pressed.connect(_on_arom_start_click)
    arom_next_btn.pressed.connect(_on_arom_next_click)
    prom_start_btn.pressed.connect(_on_prom_start_click)
    prom_next_btn.pressed.connect(_on_prom_next_click)
    redo_btn.pressed.connect(_on_redo_arom_click)

    PlutoComm.button_released.connect(_on_pluto_button)
    PlutoComm.new_pluto_data.connect(_on_data)

    mech_label.text = _get_mech_display_name()

# ── Panel selection ────────────────────────────────────────────────────
func _select_arom() -> void:
    _arom_selected      = true
    _prom_selected      = false
    _arom_state         = AromState.INIT
    _arom_confirmed     = false
    _arom_tmin          = PlutoComm.angle
    _arom_tmax          = PlutoComm.angle
    _forward_limit      = PlutoComm.angle
    _backward_limit     = PlutoComm.angle
    _post_fwd_reversals = 0
    _post_bwd_reversals = 0
    _prom_run_once      = false

    # START button hidden — Unity uses Pluto button to start
    arom_start_btn.visible   = false
    arom_next_btn.visible    = false
    # CurrentCursor always visible when selected — matches Unity
    arom_curr_cursor.visible = true

    prom_start_btn.visible   = false
    prom_next_btn.visible    = false
    prom_curr_cursor.visible = false

    arom_status.modulate = Color.WHITE
    # Show immediately on load — matches Unity INIT relaxText
    arom_status.text = (
		"Prev PROM: %d : %d (%d°)\n\nPress PLUTO button to start"
        % [int(GameData.prom_min), int(GameData.prom_max),
        int(GameData.prom_max - GameData.prom_min)]
    )
    prom_status.modulate = Color.WHITE
    prom_status.text     = "Waiting for AROM..."

    arom_prev_label.text = "Prev AROM: %d : %d (%d°)" % [
        int(GameData.arom_min), int(GameData.arom_max),
        int(GameData.arom_max - GameData.arom_min)
    ]

func _select_prom() -> void:
    _arom_selected   = false
    _prom_selected   = true
    _prom_state      = PromState.INIT
    _prom_run_once   = false
    _prom_restarting = false
    _prom_tmin       = 0.0
    _prom_tmax       = 0.0

    # PROM — Unity hides startButton, uses Pluto button only
    prom_start_btn.visible   = false
    prom_next_btn.visible    = false
    prom_curr_cursor.visible = false
    prom_status.modulate     = Color.WHITE
    prom_status.text = (
		"Prev PROM: %d : %d (%d°)\n\nPress PLUTO button to start"
        % [int(GameData.prom_min), int(GameData.prom_max),
        int(GameData.prom_max - GameData.prom_min)]
    )

# ── Data callback ──────────────────────────────────────────────────────
func _on_data() -> void:
    var angle = PlutoComm.angle
    arom_angle_label.text = "%.1f" % angle
    prom_angle_label.text = "%.1f" % angle
    _update_curr_cursor(angle)

    if _arom_selected:
        _run_arom_state_machine()
    elif _prom_selected:
        _run_prom_state_machine()

func _on_pluto_button() -> void:
    _is_button_pressed = true

# ── AROM state machine ─────────────────────────────────────────────────
func _run_arom_state_machine() -> void:
    # Always visible when selected — matches Unity CurrPositioncursor.SetActive(true)
    arom_curr_cursor.visible = true

    match _arom_state:
        AromState.INIT:
            arom_start_btn.visible = false
            arom_next_btn.visible  = false
            # Matches Unity INIT relaxText exactly
            arom_status.text = (
				"Prev PROM: %d : %d (%d°)\n\nPress PLUTO button to start"
                % [int(GameData.prom_min), int(GameData.prom_max),
                int(GameData.prom_max - GameData.prom_min)]
            )
            if _is_button_pressed:
                _arom_state        = AromState.MOVE_TO_EXTREME
                _arom_last_angle   = PlutoComm.angle
                _is_button_pressed = false

        AromState.MOVE_TO_EXTREME:
            arom_start_btn.visible = false
            arom_next_btn.visible  = false
            var current = PlutoComm.angle
            # Matches Unity MOVE_TO_EXTREME relaxText exactly
            arom_status.text = (
				"Move to one extreme point\nCurrent: %.1f°\nThen press PLUTO button"
                % current
            )
            if _is_button_pressed:
                if abs(current - _arom_last_angle) >= EXTREME_POINT_THRESHOLD or _arom_last_angle != 0:
                    _arom_state         = AromState.ASSESS
                    _arom_tmin          = current
                    _arom_tmax          = current
                    _forward_limit      = current
                    _backward_limit     = current
                    _arom_last_angle    = current
                    _post_fwd_reversals = 0
                    _post_bwd_reversals = 0
                else:
                    arom_status.text = (
                        "Please move to an extreme point first\nCurrent: %.1f°" % current
                    )
                _is_button_pressed = false

        AromState.ASSESS:
            _track_arom()
            _arom_tmin = _backward_limit
            _arom_tmax = _forward_limit
            arom_start_btn.visible = false
            arom_next_btn.visible  = false
            # Matches Unity ASSESS relaxText exactly
            arom_status.text = (
				"Exploring AROM\nMin: %.1f° | Max: %.1f°\nRange: %.1f°\nPress PLUTO button to confirm"
                % [_arom_tmin, _arom_tmax, _arom_tmax - _arom_tmin]
            )
            _update_arom_cursors(_arom_tmin, _arom_tmax)
            if _is_button_pressed:
                var arom_range = _arom_tmax - _arom_tmin
                if abs(arom_range) < MIN_AROM_RANGE:
                    # Range too small — skip confirmation go directly to PROM
                    _on_arom_next_click()
                else:
                    _arom_state     = AromState.AROM_LOCKED
                    _arom_confirmed = true
                    # Reset and lock points when entering AROM_LOCKED
                    _post_fwd_reversals = 0
                    _post_bwd_reversals = 0
                    _locked_min = _arom_tmin
                    _locked_max = _arom_tmax
                _is_button_pressed = false

        AromState.AROM_LOCKED:
            arom_start_btn.visible = false
            arom_next_btn.visible  = false
            _track_post_confirm(_arom_tmin, _arom_tmax)
            var both = (_post_fwd_reversals >= 1 and _post_bwd_reversals >= 1)

            if both:
                # Green — matches Unity green color
                arom_status.modulate = Color(0.2, 0.8, 0.3)
                arom_status.text = (
					"AROM Confirmed!\nMin: %.1f° | Max: %.1f°\nRange: %.1f°\n\nPress PLUTO button to proceed"
                    % [_arom_tmin, _arom_tmax, _arom_tmax - _arom_tmin]
                )
            else:
                # Orange — matches Unity orange color
                arom_status.modulate = Color(1.0, 0.65, 0.0)
                var min_r = _post_bwd_reversals >= 1
                var max_r = _post_fwd_reversals >= 1
                var ins   = ""
                if not min_r and not max_r:
                    ins = "Reach both points\nMin: %d/1 | Max: %d/1" % [
                        _post_bwd_reversals, _post_fwd_reversals
                    ]
                elif not min_r:
                    ins = "Reach MIN point: %d/1" % _post_bwd_reversals
                else:
                    ins = "Reach MAX point: %d/1" % _post_fwd_reversals
                arom_status.text = (
					"Confirming AROM\nMin: %.1f° | Max: %.1f°\nRange: %.1f°\n\n%s"
                    % [_arom_tmin, _arom_tmax, _arom_tmax - _arom_tmin, ins]
                )

            if _is_button_pressed:
                if both:
                    arom_status.modulate = Color.WHITE
                    _on_arom_next_click()
                _is_button_pressed = false

# ── PROM state machine — matches Unity PROMsceneHandler exactly ────────
func _run_prom_state_machine() -> void:
    match _prom_state:
        PromState.INIT:
            prom_start_btn.visible   = false
            prom_next_btn.visible    = false
            prom_curr_cursor.visible = false

            if not _prom_run_once:
                _prom_run_once = true
                _prom_tmin     = 0.0
                _prom_tmax     = 0.0

            if _prom_restarting:
                prom_status.modulate = Color.RED
                prom_status.text = (
					"PROM should not be below the range of AROM\nPlease REDO AROM AGAIN\n\nPress PLUTO button to restart"
                )
            else:
                prom_status.modulate = Color.WHITE
                prom_status.text = (
					"Prev PROM: %d : %d (%d°)\n\nPress PLUTO button to start"
                    % [int(GameData.prom_min), int(GameData.prom_max),
                    int(GameData.prom_max - GameData.prom_min)]
                )

            # Pluto button starts PROM — matches Unity
            if _is_button_pressed:
                _start_prom_assessment()
                _is_button_pressed = false

        PromState.ASSESS:
            prom_start_btn.visible   = false
            prom_next_btn.visible    = false
            prom_curr_cursor.visible = true
            prom_status.modulate     = Color.WHITE

            var angle = PlutoComm.angle
            if angle < _prom_tmin:
                _prom_tmin = angle
            if angle > _prom_tmax:
                _prom_tmax = angle
            _update_prom_cursors(_prom_tmin, _prom_tmax)

            prom_status.text = (
				"Prev PROM: %d : %d (%d°)\n\nPress PLUTO button to confirm PROM"
                % [int(GameData.prom_min), int(GameData.prom_max),
                int(GameData.prom_max - GameData.prom_min)]
            )

            # Pluto button confirms — matches Unity
            if _is_button_pressed:
                _on_prom_confirm()
                _is_button_pressed = false

# ── Button handlers ────────────────────────────────────────────────────
func _on_arom_start_click() -> void:
    # Matches Unity OnStartButtonClick
    _arom_state         = AromState.ASSESS
    _forward_limit      = PlutoComm.angle
    _backward_limit     = PlutoComm.angle
    _arom_tmin          = PlutoComm.angle
    _arom_tmax          = PlutoComm.angle
    _arom_last_angle    = PlutoComm.angle
    _post_fwd_reversals = 0
    _post_bwd_reversals = 0
    arom_start_btn.visible   = false
    arom_next_btn.visible    = true
    arom_curr_cursor.visible = true

func _on_arom_next_click() -> void:
    # Matches Unity OnSaveClick + SelectpROM
    _arom_tmin = max(_arom_tmin, -_ang_limit)
    _arom_tmax = min(_arom_tmax,  _ang_limit)
    GameData.arom_min        = _arom_tmin
    GameData.arom_max        = _arom_tmax
    GameData.is_rom_assessed = true
    print("AROM saved: min=%.1f max=%.1f" % [GameData.arom_min, GameData.arom_max])
    arom_next_btn.visible    = false
    arom_start_btn.visible   = false
    arom_curr_cursor.visible = false
    arom_status.modulate     = Color.WHITE
    _select_prom()

func _on_prom_start_click() -> void:
    # Not used — PROM uses Pluto button only
    _start_prom_assessment()

func _start_prom_assessment() -> void:
    _prom_state              = PromState.ASSESS
    _prom_tmin               = PlutoComm.angle
    _prom_tmax               = PlutoComm.angle
    prom_start_btn.visible   = false
    prom_next_btn.visible    = false
    prom_curr_cursor.visible = true

func _on_prom_next_click() -> void:
    # Not used in main flow — PROM uses Pluto button only
    _on_prom_confirm()

func _on_prom_confirm() -> void:
    _check_prom_limits()

func _check_prom_limits() -> void:
    var is_hoc = GameData.mechanism_name == "HOC"
    var condition: bool
    if is_hoc:
        condition = _prom_tmin > GameData.arom_min
    else:
        condition = (
            _prom_tmin > (GameData.arom_min + 5.0) or
            _prom_tmax < (GameData.arom_max - 5.0)
        )

    if condition:
        # Invalid — restart PROM — matches Unity
        _prom_restarting         = true
        _prom_run_once           = false
        _prom_state              = PromState.INIT
        prom_curr_cursor.visible = false
        prom_next_btn.visible    = false
        print("PROM invalid — restarting")
    else:
        # Valid — save and proceed
        GameData.prom_min = _prom_tmin
        GameData.prom_max = _prom_tmax
        print("PROM saved: min=%.1f max=%.1f" % [GameData.prom_min, GameData.prom_max])
        get_tree().change_scene_to_file("res://scenes/AssistProfileScene.tscn")

func _on_redo_arom_click() -> void:
    if _arom_selected:
        # Matches Unity — reloads entire scene
        get_tree().reload_current_scene()
    elif _prom_selected:
        # Matches Unity PROMsceneHandler.OnRedoaromButtonClick
        _prom_tmin               = 0.0
        _prom_tmax               = 0.0
        _prom_run_once           = false
        _prom_restarting         = false
        _prom_state              = PromState.INIT
        prom_curr_cursor.visible = false
        prom_next_btn.visible    = false
        prom_start_btn.visible   = false
        prom_status.modulate     = Color.WHITE
        prom_status.text = (
			"Prev PROM: %d : %d (%d°)\n\nPress PLUTO button to start"
            % [int(GameData.prom_min), int(GameData.prom_max),
            int(GameData.prom_max - GameData.prom_min)]
        )
        print("PROM restarted")

# ── Tracking helpers ───────────────────────────────────────────────────
func _track_arom() -> void:
    var current = PlutoComm.angle
    var delta   = current - _arom_last_angle
    if abs(delta) < _dir_threshold:
        return
    if delta > 0 and current > _forward_limit:
        _forward_limit = current
    elif delta < 0 and current < _backward_limit:
        _backward_limit = current
    _arom_last_angle = current
    var range = _forward_limit - _backward_limit
    _dir_threshold = clamp(range * THRESHOLD_PERCENT, THRESHOLD_MIN, THRESHOLD_MAX)

func _track_post_confirm(current_min: float, current_max: float) -> void:
    var current = PlutoComm.angle
    # Use locked points set when entering AROM_LOCKED state
    if current <= _locked_min and _post_bwd_reversals < 1:
        _post_bwd_reversals += 1
    if current >= _locked_max and _post_fwd_reversals < 1:
        _post_fwd_reversals += 1

# ── Cursor helpers ─────────────────────────────────────────────────────
func _update_arom_cursors(min_val: float, max_val: float) -> void:
    var tw    = arom_track.size.x
    var min_t = (min_val + _ang_limit) / (_ang_limit * 2.0)
    var max_t = (max_val + _ang_limit) / (_ang_limit * 2.0)
    arom_min_cursor.position.x = (
        arom_track.position.x + clamp(min_t, 0.0, 1.0) * tw - arom_min_cursor.size.x / 2.0
    )
    arom_max_cursor.position.x = (
        arom_track.position.x + clamp(max_t, 0.0, 1.0) * tw - arom_max_cursor.size.x / 2.0
    )

func _update_prom_cursors(min_val: float, max_val: float) -> void:
    var tw    = prom_track.size.x
    var min_t = (min_val + _ang_limit) / (_ang_limit * 2.0)
    var max_t = (max_val + _ang_limit) / (_ang_limit * 2.0)
    prom_min_cursor.position.x = (
        prom_track.position.x + clamp(min_t, 0.0, 1.0) * tw - prom_min_cursor.size.x / 2.0
    )
    prom_max_cursor.position.x = (
        prom_track.position.x + clamp(max_t, 0.0, 1.0) * tw - prom_max_cursor.size.x / 2.0
    )

func _update_curr_cursor(angle: float) -> void:
    if _arom_selected and arom_curr_cursor.visible:
        var tw = arom_track.size.x
        var t  = (angle + _ang_limit) / (_ang_limit * 2.0)
        arom_curr_cursor.position.x = (
            arom_track.position.x + clamp(t, 0.0, 1.0) * tw - arom_curr_cursor.size.x / 2.0
        )
    if _prom_selected and prom_curr_cursor.visible:
        var tw = prom_track.size.x
        var t  = (angle + _ang_limit) / (_ang_limit * 2.0)
        prom_curr_cursor.position.x = (
            prom_track.position.x + clamp(t, 0.0, 1.0) * tw - prom_curr_cursor.size.x / 2.0
        )

# ── Label setup ────────────────────────────────────────────────────────
func _setup_labels() -> void:
    var mech_idx = GameData.mechanism_index - 1
    var is_hoc   = GameData.mechanism_name == "HOC"
    if mech_idx >= 0 and mech_idx < DIRECTION_TEXT.size():
        arom_left_label.text  = DIRECTION_TEXT[mech_idx][0]
        arom_right_label.text = DIRECTION_TEXT[mech_idx][1]
        prom_left_label.text  = DIRECTION_TEXT[mech_idx][0]
        prom_right_label.text = DIRECTION_TEXT[mech_idx][1]
    arom_center_label.visible = is_hoc
    prom_center_label.visible = is_hoc
    arom_center_label.text    = "Closed" if is_hoc else ""
    prom_center_label.text    = "Closed" if is_hoc else ""

func _get_mech_display_name() -> String:
    var names = {
        "WFE":  "WRIST FLEX/EXTENSION",
        "WURD": "WRIST ULNAR RADIAL DEVIATION",
        "FPS":  "FOREARM PRONATION SUPINATION",
        "HOC":  "HAND OPENING CLOSING",
        "FME1": "FUNCTIONAL MECHANISM 1",
        "FME2": "FUNCTIONAL MECHANISM 2",
    }
    return names.get(GameData.mechanism_name, GameData.mechanism_name)

func _exit_tree() -> void:
    if PlutoComm.button_released.is_connected(_on_pluto_button):
        PlutoComm.button_released.disconnect(_on_pluto_button)
    if PlutoComm.new_pluto_data.is_connected(_on_data):
        PlutoComm.new_pluto_data.disconnect(_on_data)
