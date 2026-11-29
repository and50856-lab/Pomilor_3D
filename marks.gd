class_name MarkQuads
extends Node3D
# Следы на поверхностях (пулевые отверстия, копоть): плоские квадраты в одном MultiMesh.
# Без Decal и без света — это не вызывает подвисаний на мобильных GPU.

var cap: int = 0
var mm: MultiMesh = null
var head: int = 0
var cull: float = 0.0
var pos: PackedVector3Array = PackedVector3Array()
var act: PackedByteArray = PackedByteArray()
var _t: float = 0.0


func setup(capacity: int, tex: Texture2D, cull_dist: float = 0.0) -> void:
    cap = capacity
    cull = cull_dist
    pos.resize(maxi(capacity, 0))
    act.resize(maxi(capacity, 0))
    if cap <= 0:
        return
    mm = MultiMesh.new()
    mm.transform_format = MultiMesh.TRANSFORM_3D
    mm.use_colors = true
    var pm := PlaneMesh.new()
    pm.size = Vector2(1.0, 1.0)
    mm.mesh = pm
    mm.instance_count = cap
    for i in cap:
        mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -100, 0)))
        mm.set_instance_color(i, Color(1, 1, 1, 1))
    mm.custom_aabb = AABB(Vector3(-400, -10, -400), Vector3(800, 60, 800))
    var mmi := MultiMeshInstance3D.new()
    mmi.multimesh = mm
    var mat := StandardMaterial3D.new()
    mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    mat.albedo_texture = tex
    mat.vertex_color_use_as_albedo = true
    mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    mmi.material_override = mat
    mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
    add_child(mmi)


func add(p: Vector3, normal: Vector3, size: float) -> void:
    if cap <= 0 or mm == null:
        return
    var slot: int = head
    for k in cap:
        var i: int = (head + k) % cap
        if act[i] == 0:
            slot = i
            break
    var b: Basis = Effects.surface_basis(normal)
    var xf := Transform3D(Basis(b.x * size, b.y, b.z * size), p + normal.normalized() * 0.04)
    mm.set_instance_transform(slot, xf)
    pos[slot] = p
    act[slot] = 1
    head = (slot + 1) % cap


func _process(delta: float) -> void:
    if cap <= 0 or cull <= 0.0:
        return
    _t += delta
    if _t < 0.5:
        return
    _t = 0.0
    var pl: Node3D = Game.player as Node3D
    if pl == null:
        return
    var pp: Vector3 = pl.global_position
    for i in cap:
        if act[i] == 1 and pos[i].distance_to(pp) > cull:
            act[i] = 0
            mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -100, 0)))
