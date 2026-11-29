class_name HudLayout
extends RefCounted
# Раскладка кнопок HUD: значения по умолчанию + твои изменения из редактора управления.

const FOOT: Array = ["fire", "jump", "run", "reload", "drop", "aim", "interact", "cam", "pause", "items", "wheel", "noclip", "up", "down"]
const CAR: Array = ["left", "right", "gas", "rev", "hand", "horn", "interact", "cam", "pause"]


static func _e(id: String, c: Vector2, r: float, label: String) -> Dictionary:
    return {"id": id, "c": c, "r": r, "r0": r, "label": label, "a": 1.0}


static func build(size: Vector2, car: bool, layout = null) -> Array:
    var w: float = size.x
    var h: float = size.y
    var arr: Array = [
        _e("fire", Vector2(w - 215.0, h - 190.0), 64.0, "ОГОНЬ"),
        _e("jump", Vector2(w - 95.0, h - 120.0), 50.0, "ПРЫЖОК"),
        _e("run", Vector2(w - 215.0, h - 70.0), 38.0, "БЕГ"),
        _e("reload", Vector2(w - 335.0, h - 115.0), 34.0, "ПЕРЕЗ."),
        _e("drop", Vector2(w - 95.0, h - 250.0), 32.0, "БРОСИТЬ"),
        _e("aim", Vector2(w - 95.0, h - 335.0), 38.0, "ПРИЦЕЛ"),
        _e("interact", Vector2(w - 340.0, h - 235.0), 46.0, "ДА"),
        _e("up", Vector2(w - 50.0, 190.0), 34.0, "ВВЕРХ"),
        _e("down", Vector2(w - 50.0, 270.0), 34.0, "ВНИЗ"),
        _e("noclip", Vector2(w - 322.0, 52.0), 30.0, "NOCLIP"),
        _e("cam", Vector2(w - 50.0, 52.0), 28.0, "ВИД"),
        _e("pause", Vector2(w - 112.0, 52.0), 28.0, ""),
        _e("items", Vector2(w - 174.0, 52.0), 28.0, "ВЕЩИ"),
        _e("wheel", Vector2(w - 248.0, 52.0), 34.0, ""),
        _e("left", Vector2(110.0, h - 95.0), 64.0, ""),
        _e("right", Vector2(280.0, h - 95.0), 64.0, ""),
        _e("gas", Vector2(w - 105.0, h - 135.0), 76.0, "ГАЗ"),
        _e("rev", Vector2(w - 250.0, h - 80.0), 52.0, "НАЗАД"),
        _e("hand", Vector2(w - 105.0, h - 290.0), 36.0, "СТОП"),
        _e("horn", Vector2(w - 250.0, h - 215.0), 34.0, "СИГНАЛ"),
    ]
    var lay: Dictionary = Settings.layout if layout == null else layout
    var pre: String = "car:" if car else "foot:"
    for b in arr:
        var o = lay.get(pre + str(b["id"]), null)
        if o is Dictionary:
            var od: Dictionary = o
            if od.has("x") and od.has("y"):
                b["c"] = Vector2(float(od["x"]) * w, float(od["y"]) * h)
            b["r"] = float(b["r0"]) * float(od.get("s", 1.0))
            b["a"] = float(od.get("a", 1.0))
    return arr
