extends Node

# JEDI Protocol constants
const HEADER_IN = 0xFF
const HEADER_OUT = 0xAA
const CMD_HEARTBEAT = 0x80
const CMD_START_STREAM = 0x02
const CMD_STOP_STREAM = 0x03

# Change this to your actual COM port
const PORT_NAME = "/dev/tty.HOMER_PLUTO_01"
const BAUD_RATE = 115200

@onready var status_label: Label = $StatusLabel
@onready var data_label: Label = $DataLabel
@onready var connect_button: Button = $ConnectButton
@onready var stream_button: Button = $StartStreamButton
@onready var heartbeat_timer: Timer = $HeartbeatTimer

var manager: GdSerialManager
var is_streaming: bool = false
var _buf: PackedByteArray = PackedByteArray()

# Parsed data
var pluto_angle: float = 0.0
var pluto_button: int = 0
var pluto_mechanism: int = 0
var packet_count: int = 0

func _ready() -> void:
    connect_button.pressed.connect(_on_connect_pressed)
    stream_button.pressed.connect(_on_stream_pressed)
    stream_button.disabled = true
    
    heartbeat_timer.wait_time = 0.05  # 50ms = 20hz heartbeat
    heartbeat_timer.timeout.connect(_send_heartbeat)
    
    # List available ports on startup
    if ClassDB.class_exists("GdSerialManager"):
        var temp = GdSerialManager.new()
        var ports = temp.list_ports()
        var port_text = "Available ports:\n"
        for i in ports:
            port_text += "  " + ports[i]["port_name"] + "\n"
        status_label.text = port_text + "\nPress Connect to connect to " + PORT_NAME
    else:
        status_label.text = "ERROR: GdSerial plugin not found!\nEnable it in Project Settings > Plugins"

func _on_connect_pressed() -> void:
    if not ClassDB.class_exists("GdSerialManager"):
        status_label.text = "ERROR: GdSerial plugin not found!"
        return
    
    manager = GdSerialManager.new()
    manager.data_received.connect(_on_raw_data)
    manager.port_disconnected.connect(_on_disconnect)
    
    # Mode 0 = RAW bytes, we handle JEDI framing ourselves
    if manager.open(PORT_NAME, BAUD_RATE, 250):
        status_label.text = "Connected to " + PORT_NAME + "\nPress Start Stream"
        connect_button.disabled = true
        stream_button.disabled = false
    else:
        status_label.text = "FAILED to connect to " + PORT_NAME + "\nCheck port name and try again"

func _on_stream_pressed() -> void:
    if is_streaming:
        _send_bytes(PackedByteArray([CMD_STOP_STREAM]))
        heartbeat_timer.stop()
        is_streaming = false
        stream_button.text = "Start Stream"
        status_label.text = "Stream stopped"
    else:
        _send_bytes(PackedByteArray([CMD_START_STREAM]))
        heartbeat_timer.start()
        is_streaming = true
        stream_button.text = "Stop Stream"
        status_label.text = "Streaming... watching for data"

func _process(_delta: float) -> void:
    if manager:
        manager.poll_events()

func _send_heartbeat() -> void:
    _send_bytes(PackedByteArray([CMD_HEARTBEAT]))

# Wrap payload in JEDI frame: AA AA <len+1> <payload> <checksum>
func _send_bytes(payload: PackedByteArray) -> void:
    if manager == null:
        return
    var out = PackedByteArray()
    out.append(HEADER_OUT)
    out.append(HEADER_OUT)
    out.append(payload.size() + 1)
    out.append_array(payload)
    var checksum = 0
    for b in out:
        checksum = (checksum + b) & 0xFF
    out.append(checksum)
    manager.write(PORT_NAME, out)

# Called from background thread via signal - accumulate bytes
func _on_raw_data(_port: String, data: PackedByteArray) -> void:
    _buf.append_array(data)
    _try_parse()

func _on_disconnect(_port: String) -> void:
    status_label.text = "DISCONNECTED from " + _port
    heartbeat_timer.stop()
    is_streaming = false
    stream_button.text = "Start Stream"
    stream_button.disabled = true
    connect_button.disabled = false

# Parse JEDI packets: FF FF <len> <payload...> <checksum>
func _try_parse() -> void:
    while _buf.size() >= 4:
        # Find FF FF header
        var start = -1
        for i in range(_buf.size() - 1):
            if _buf[i] == HEADER_IN and _buf[i + 1] == HEADER_IN:
                start = i
                break
        if start == -1:
            _buf.clear()
            return
        if start > 0:
            _buf = _buf.slice(start)
        if _buf.size() < 4:
            return
        
        var pkt_len = _buf[2]
        var total = 2 + 1 + pkt_len  # FF FF + len_byte + pkt_len bytes
        if _buf.size() < total:
            return  # wait for more bytes
        
        # Verify checksum
        var chksum = 0
        for i in range(total - 1):
            chksum = (chksum + _buf[i]) & 0xFF
        
        if chksum == _buf[total - 1]:
            _parse_packet(_buf.slice(0, total))
        
        _buf = _buf.slice(total)

func _parse_packet(raw: PackedByteArray) -> void:
    # raw = FF FF len status error(2) mech pkt(2) runtime(4) floats... bound dir gain button
    if raw.size() < 6:
        return
    
    var status_byte = raw[3]  # raw[0-1]=header, raw[2]=len, raw[3]=status
    var data_type = (status_byte >> 4) & 0x0F
    
    if data_type != 0:  # only handle SENSORSTREAM (type 0) for now
        return
    
    if raw.size() < 15:
        return
    
    pluto_mechanism = (raw[6] >> 4) & 0x0F  # raw[6] = mech+actuated byte
    
    # Runtime: raw[9..12] as uint32 little-endian
    var runtime_ms = raw[9] | (raw[10] << 8) | (raw[11] << 16) | (raw[12] << 24)
    
    # 5 floats start at raw[13]
    if raw.size() < 13 + 5 * 4 + 4:
        return
    
    var fa = raw.slice(13, 13 + 4).to_float32_array()
    pluto_angle = fa[0]
    
    # Button is at raw[13 + (5+1)*4 + 4] = raw[13 + 28] = raw[41]  
    # (nSensors+1)*4 + 6 + 4 offset from rawBytes[0] in Unity = index 40 in raw here
    if raw.size() > 40:
        pluto_button = raw[40]
    
    packet_count += 1
    
    # Update UI every packet
    data_label.text = (
        "Packets received: %d\n" % packet_count +
        "Angle:     %.2f deg\n" % pluto_angle +
        "Button:    %d\n" % pluto_button +
        "Mechanism: %d (%s)\n" % [pluto_mechanism, _mech_name(pluto_mechanism)] +
        "Runtime:   %.2f s" % (runtime_ms * 0.001)
    )

func _mech_name(idx: int) -> String:
    var names = ["NOMECH","WFE","WURD","FPS","HOC","FME1","FME2"]
    if idx < names.size():
        return names[idx]
    return "UNKNOWN"
