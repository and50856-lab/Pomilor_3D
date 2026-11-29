class_name ControlEditor
extends Control
# Редактор управления: перетаскивай кнопки пальцем, настраивай размер и прозрачность.
# Отдельные раскладки «Пешком» и «В транспорте». Сохранить / Отмена / Выход.

signal closed

var car_mode: bool = false
var work: Dictionary = {}
var snapshot: Dictionary = {}
var selected: String = ""
var _dragging: bool = false
var _drag_off: Vector2 = Vector2.ZERO
var _font: Font
var _size_sl: HSlider
var _alpha_sl: HSlider
var _panel: PanelContainer
var _mode_btn: Button
var _status: Label
var _busy: bool = false


func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS
    UI.full_rect(self)
    mouse_filter = Control.MOUSE_FILTER_STOP
    _font = ThemeDB.fallback_font
    snapshot = Settings.layout.duplicate(true)
    work = Settings.layout.duplicate(true)

    var bar := HBoxContainer.new()
    bar.add_theme_constant_override("separation", 10)
    bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
    bar.offset_left = 20.0
    bar.offset_right = -20.0
    bar.offset_top = -74.0
    bar.offset_bottom = -12.0
    add_child(bar)
    _mode_btn = UI.button("Пешком", Vector2(200, 56), 22)
    _mode_btn.pressed.connect(_toggle_mode)
    bar.add_child(_mode_btn)
    var sp := Control.new()
    sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    bar.add_child(sp)
    var b1: Button = UI.button("Отмена", Vector2(170, 56), 22)
    b1.pressed.connect(_on_cancel)
    bar.add_child(b1)
    var b2: Button = UI.button("Сохранить", Vector2(190, 56), 22)
    b2.pressed.connect(_on_save)
    bar.add_child(b2)
    var b3: Button = UI.button("Выход", Vector2(150, 56), 22)
    b3.pressed.connect(_on_exit)
    bar.add_child(b3)

    _panel = PanelContainer.new()
    _panel.add_theme_stylebox_override("panel", UI.style(Color(0, 0, 0, 0.7), Color(1, 1, 1, 0.2), 12, 1))
    _panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
    _panel.offset_left = -230.0
    _panel.offset_right = 230.0
    _panel.offset_top = 14.0
    _panel.offset_bottom = 130.0
    add_child(_panel)
    var vb := VBoxContainer.new()
    _panel.add_child(vb)
    _status = UI.label("Нажми на кнопку и перетащи", 18, Color(1, 1, 1, 0.8))
    _status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    vb.add_child(_status)
    var r1 := HBoxContainer.new()
    r1.add_child(UI.label("Размер", 18))
    _size_sl = _slider(0.5, 2.0)
    _size_sl.value_changed.connect(_on_size)
    r1.add_child(_size_sl)
    vb.add_child(r1)
    var r2 := HBoxContainer.new()
    r2.add_child(UI.label("Прозрачность", 18))
    _alpha_sl = _slider(0.2, 1.0)
    _alpha_sl.value_changed.connect(_on_alpha)
    r2.add_child(_alpha_sl)
    vb.add_child(r2)
    _panel.visible = false


func _slider(lo: float, hi: float) -> HSlider:
    var s := HSlider.new()
    s.min_value = lo
    s.max_value = hi
    s.step = 0.05
    s.value = 1.0
    s.custom_minimum_size = Vector2(260, 30)
    s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    return s


func _ids() -> Array:
    return HudLayout.CAR if car_mode else HudLayout.FOOT


func _key(id: String) -> String:
    return ("car:" if car_mode else "foot:") + id


func _entries() -> Array:
    var all: Array = HudLayout.build(size, car_mode, work)
    var out: Array = []
    for b in all:
        if _ids().has(str(b["id"])):
            out.append(b)
    return out


func _entry(id: String) -> Dictionary:
    for b in _entries():
        if str(b["id"]) == id:
            return b
    return {}


func _ensure(id: String) -> Dictionary:
    var key: String = _key(id)
    if not work.has(key):
        var b: Dictionary = _entry(id)
        var c: Vector2 = b["c"]
        work[key] = {"x": c.x / size.x, "y": c.y / size.y, "s": 1.0, "a": 1.0}
    return work[key]


func _toggle_mode() -> void:
    car_mode = not car_mode
    _mode_btn.text = "В транспорте" if car_mode else "Пешком"
    selected = ""
    _panel.visible = false
    queue_redraw()


func _select(id: String) -> void:
    selected = id
    _panel.visible = id != ""
    if id != "":
        var o: Dictionary = _ensure(id)
        _busy = true
        _size_sl.value = float(o["s"])
        _alpha_sl.value = float(o["a"])
        _busy = false
    queue_redraw()


func _on_size(v: float) -> void:
    if _busy or selected == "":
        return
    _ensure(selected)["s"] = v
    queue_redraw()


func _on_alpha(v: float) -> void:
    if _busy or selected == "":
        return
    _ensure(selected)["a"] = v
    queue_redraw()


func _on_cancel() -> void:
    work = snapshot.duplicate(true)
    _select("")
    _status.text = "Изменения отменены"
    queue_redraw()


func _on_save() -> void:
    Settings.layout = work.duplicate(true)
    snapshot = work.duplicate(true)
    Settings.save_settings()
    Settings.changed.emit()
    _status.text = "Сохранено"


func _on_exit() -> void:
    closed.emit()


func _gui_input(event: InputEvent) -> void:
    if event is InputEventMouseButton:
        var mb: InputEventMouseButton = event
        if mb.button_index != MOUSE_BUTTON_LEFT:
            return
        if mb.pressed:
            var hit: String = ""
            var best: float = 1e9
            for b in _entries():
                var d: float = mb.position.distance_to(b["c"])
                if d <= float(b["r"]) + 8.0 and d < best:
                    best = d
                    hit = str(b["id"])
            if hit != "":
                _select(hit)
                _dragging = true
                _drag_off = (_entry(hit)["c"] as Vector2) - mb.position
                _status.text = "Тяни кнопку, чтобы переместить"
            else:
                _select("")
        else:
            _dragging = false
    elif event is InputEventMouseMotion and _dragging and selected != "":
        var mm: InputEventMouseMotion = event
        var p: Vector2 = mm.position + _drag_off
        p.x = clampf(p.x, 20.0, size.x - 20.0)
        p.y = clampf(p.y, 20.0, size.y - 20.0)
        var o: Dictionary = _ensure(selected)
        o["x"] = p.x / size.x
        o["y"] = p.y / size.y
        queue_redraw()


func _draw() -> void:
    draw_rect(Rect2(Vector2.ZERO, size), Color(0.06, 0.07, 0.1, 0.96))
    for gx in range(0, int(size.x), 80):
        draw_line(Vector2(gx, 0), Vector2(gx, size.y), Color(1, 1, 1, 0.04), 1.0)
    for gy in range(0, int(size.y), 80):
        draw_line(Vector2(0, gy), Vector2(size.x, gy), Color(1, 1, 1, 0.04), 1.0)
    draw_rect(Rect2(Hud.MM_POS, Vector2(Hud.MM_SIZE, Hud.MM_SIZE)), Color(1, 1, 1, 0.25), false, 2.0)
    draw_string(_font, Hud.MM_POS + Vector2(40, 90), "мини-карта", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(1, 1, 1, 0.3))
    if not car_mode:
        draw_arc(Vector2(150.0, size.y - 140.0), Hud.JOY_R, 0.0, TAU, 48, Color(1, 1, 1, 0.2), 2.0, true)
    for b in _entries():
        var c: Vector2 = b["c"]
        var r: float = b["r"]
        var al: float = float(b["a"])
        var sel: bool = str(b["id"]) == selected
        draw_circle(c, r, Color(0, 0, 0, 0.45 * al))
        draw_arc(c, r, 0.0, TAU, 48, UI.ACCENT if sel else Color(1, 1, 1, 0.7 * al), 4.0 if sel else 2.5, true)
        var lbl: String = str(b["label"])
        if lbl == "":
            lbl = {"pause": "II", "left": "<", "right": ">", "wheel": "ОРУЖ."}.get(str(b["id"]), "")
        var fsi: int = clampi(int(minf(r * 0.42, r * 1.8 / (float(maxi(lbl.length(), 1)) * 0.62))), 9, 24)
        draw_string(_font, Vector2(c.x - r, c.y + float(fsi) * 0.35), lbl, HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, fsi, Color(1, 1, 1, 0.95 * al))
