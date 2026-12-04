class_name Ragdoll
extends Node3D
# Физическая тряпичная кукла: тело человека из 11 твёрдых сегментов, соединённых шарнирами.
# Машина отбрасывает его, он катится по капоту и земле. Либо остаётся лежать (смерть),
# либо через несколько секунд встаёт (нокдаун от удара машиной, взрыва, тяжёлого попадания).

static var count: int = 0
static var _pm: PhysicsMaterial = null

var rig: Humanoid = null
var owner_npc = null
var parts: Array = []
var pos_rest: Dictionary = {}
var t: float = 0.0
var getup_t: float = -1.0
var life: float = 25.0
var brace: bool = false
var _hold: PinJoint3D = null
var _hold_t: float = 0.0
var _hold_car: Vehicle = null
var _far_t: float = 0.0


static func _phys() -> PhysicsMaterial:
    if _pm == null:
        _pm = PhysicsMaterial.new()
        _pm.friction = 0.9
        _pm.bounce = 0.0
    return _pm


static func can_spawn() -> bool:
    return count < int(Settings.RAGDOLL_CAP[Settings.graphics])


static func make(rig_: Humanoid, vel: Vector3, push: Vector3, getup_after: float, npc_ref, part: String = "torso") -> Ragdoll:
    var r := Ragdoll.new()
    Game.world.add_child(r)
    var gt: Transform3D = rig_.global_transform
    var old: Node = rig_.get_parent()
    if old != null:
        old.remove_child(rig_)
    r.add_child(rig_)
    rig_.global_transform = gt
    r.rig = rig_
    r.owner_npc = npc_ref
    r.getup_t = getup_after
    rig_.dead = true
    rig_.hands_up = false
    rig_.disable_lod()
    # [узел-шарнир, смещение центра сегмента, форма, размеры, масса, индекс родителя]
    var defs: Array = [
        [rig_.hips, Vector3(0, 0.0, 0), "box", Vector3(0.32, 0.2, 0.2), 12.0, -1],
        [rig_.torso, Vector3(0, 0.30, 0), "box", Vector3(0.38, 0.56, 0.22), 26.0, 0],
        [rig_.head, Vector3(0, 0.12, 0), "sphere", Vector3(0.12, 0, 0), 5.0, 1],
        [rig_.arm_l, Vector3(0, -0.165, 0), "cap", Vector3(0.055, 0.35, 0), 2.5, 1],
        [rig_.fore_l, Vector3(0, -0.155, 0), "cap", Vector3(0.048, 0.33, 0), 1.8, 3],
        [rig_.arm_r, Vector3(0, -0.165, 0), "cap", Vector3(0.055, 0.35, 0), 2.5, 1],
        [rig_.fore_r, Vector3(0, -0.155, 0), "cap", Vector3(0.048, 0.33, 0), 1.8, 5],
        [rig_.leg_l, Vector3(0, -0.22, 0), "cap", Vector3(0.08, 0.46, 0), 8.0, 0],
        [rig_.shin_l, Vector3(0, -0.22, 0), "cap", Vector3(0.065, 0.46, 0), 5.0, 7],
        [rig_.leg_r, Vector3(0, -0.22, 0), "cap", Vector3(0.08, 0.46, 0), 8.0, 0],
        [rig_.shin_r, Vector3(0, -0.22, 0), "cap", Vector3(0.065, 0.46, 0), 5.0, 9],
    ]
    for d in defs:
        var pv: Node3D = d[0]
        r.pos_rest[pv] = pv.position
        var rb := RigidBody3D.new()
        rb.collision_layer = Const.L_BODY
        rb.collision_mask = Const.L_WORLD | Const.L_VEH
        rb.mass = float(d[4])
        rb.linear_damp = 0.25
        rb.angular_damp = 3.0
        rb.continuous_cd = true
        rb.physics_material_override = _phys()
        var cs := CollisionShape3D.new()
        var kind: String = str(d[2])
        var sz: Vector3 = d[3]
        if kind == "box":
            var bs := BoxShape3D.new()
            bs.size = sz
            cs.shape = bs
        elif kind == "sphere":
            var ss := SphereShape3D.new()
            ss.radius = sz.x
            cs.shape = ss
        else:
            var cp := CapsuleShape3D.new()
            cp.radius = sz.x
            cp.height = sz.y
            cs.shape = cp
        rb.add_child(cs)
        r.add_child(rb)
        rb.global_transform = pv.global_transform * Transform3D(Basis.IDENTITY, d[1])
        rb.linear_velocity = vel + Vector3(randf_range(-0.3, 0.3), randf_range(0.0, 0.4), randf_range(-0.3, 0.3))
        rb.angular_velocity = Vector3(randf_range(-2.0, 2.0), randf_range(-1.0, 1.0), randf_range(-2.0, 2.0))
        r.parts.append({"pv": pv, "rb": rb, "off": d[1], "parent": int(d[5])})
    for i in range(1, r.parts.size()):
        var pp: Dictionary = r.parts[i]
        var pi_: int = int(pp["parent"])
        if pi_ < 0:
            continue
        var j := PinJoint3D.new()
        r.add_child(j)
        j.global_position = (pp["pv"] as Node3D).global_position
        j.node_a = j.get_path_to(r.parts[pi_]["rb"])
        j.node_b = j.get_path_to(pp["rb"])
    r.brace = getup_after > 0.0
    if push.length() > 0.1:
        var pidx: int = {"head": 2, "arm": 3, "leg": 7}.get(part, 1)
        ((r.parts[pidx] as Dictionary)["rb"] as RigidBody3D).apply_central_impulse(push)
    count += 1
    return r


# Человека «подхватило» капотом: на короткое время прижимает к машине (как в GTA), потом отпускает.
func attach_to(v: Vehicle, secs: float) -> void:
    if parts.is_empty():
        return
    var rb: RigidBody3D = parts[1]["rb"]
    var j := PinJoint3D.new()
    add_child(j)
    j.global_position = rb.global_position
    j.node_a = j.get_path_to(v)
    j.node_b = j.get_path_to(rb)
    _hold = j
    _hold_t = secs
    _hold_car = v


func _exit_tree() -> void:
    count = maxi(0, count - 1)


func _physics_process(delta: float) -> void:
    t += delta
    if _hold != null:
        _hold_t -= delta
        if _hold_t <= 0.0 or not is_instance_valid(_hold_car) or absf(_hold_car.speed_ms) > 12.0:
            _hold.queue_free()
            _hold = null
    _far_t += delta
    if _far_t > 1.0:
        _far_t = 0.0
        var pl: Node3D = Game.player as Node3D
        if pl != null and getup_t <= 0.0 and (parts[0]["rb"] as RigidBody3D).global_position.distance_to(pl.global_position) > 60.0:
            queue_free()
            return
    if brace and t > 0.15 and t < getup_t - 0.5:
        # «инстинкт»: руки тянутся к земле, тело гасит вращение, голова стабилизируется
        for ai in [4, 6]:
            ((parts[ai] as Dictionary)["rb"] as RigidBody3D).apply_central_force(Vector3.DOWN * 70.0)
        var tr: RigidBody3D = parts[1]["rb"]
        tr.apply_torque(-tr.angular_velocity * 6.0)
        var hd: RigidBody3D = parts[2]["rb"]
        hd.apply_torque(-hd.angular_velocity * 1.5)
    if t > 0.05:
        _limits(delta)
    for pp in parts:
        var rb: RigidBody3D = pp["rb"]
        var pv: Node3D = pp["pv"]
        pv.global_transform = rb.global_transform * Transform3D(Basis.IDENTITY, -(pp["off"] as Vector3))
    if getup_t > 0.0:
        if t >= getup_t:
            _get_up()
    elif t > life:
        queue_free()


# Мягкие суставные ограничения: колени и локти гнутся в одну сторону, шея и поясница не вращаются как попало.
func _limits(delta: float) -> void:
    _cone(1, 0, 0.9, 70.0, delta)
    _cone(2, 1, 1.0, 50.0, delta)
    _cone(3, 1, 2.8, 25.0, delta)
    _cone(5, 1, 2.8, 25.0, delta)
    _cone(7, 0, 1.9, 40.0, delta)
    _cone(9, 0, 1.9, 40.0, delta)
    _hinge(4, 3, -0.15, 2.6, 30.0, delta)
    _hinge(6, 5, -0.15, 2.6, 30.0, delta)
    _hinge(8, 7, -2.5, 0.12, 40.0, delta)
    _hinge(10, 9, -2.5, 0.12, 40.0, delta)
    _hinge(7, 0, -0.7, 1.9, 40.0, delta)
    _hinge(9, 0, -0.7, 1.9, 40.0, delta)


func _cone(ci: int, pi_: int, max_a: float, k: float, delta: float) -> void:
    var c: RigidBody3D = parts[ci]["rb"]
    var p: RigidBody3D = parts[pi_]["rb"]
    var rel: Basis = p.global_transform.basis.inverse() * c.global_transform.basis
    var ang: float = acos(clampf(rel.y.y, -1.0, 1.0))
    if ang <= max_a:
        return
    var axis_l: Vector3 = rel.y.cross(Vector3.UP)
    if axis_l.length() < 0.001:
        return
    var axis: Vector3 = p.global_transform.basis * axis_l.normalized()
    var wrel: Vector3 = c.angular_velocity - p.angular_velocity
    var tq: Vector3 = axis * ((ang - max_a) * k) - wrel * 3.0
    c.apply_torque_impulse(tq * delta)
    p.apply_torque_impulse(-tq * delta)


func _hinge(ci: int, pi_: int, lo: float, hi: float, k: float, delta: float) -> void:
    var c: RigidBody3D = parts[ci]["rb"]
    var p: RigidBody3D = parts[pi_]["rb"]
    var rel: Basis = p.global_transform.basis.inverse() * c.global_transform.basis
    var th: float = atan2(rel.y.z, rel.y.y)
    var over: float = 0.0
    if th < lo:
        over = lo - th
    elif th > hi:
        over = hi - th
    if over == 0.0:
        return
    var axis: Vector3 = p.global_transform.basis * Vector3.RIGHT
    var wrel: Vector3 = c.angular_velocity - p.angular_velocity
    var tq: Vector3 = axis * (over * k - wrel.dot(axis) * 3.0)
    c.apply_torque_impulse(tq * delta)
    p.apply_torque_impulse(-tq * delta)


func _get_up() -> void:
    var npc = owner_npc
    if npc == null or not is_instance_valid(npc):
        queue_free()
        return
    var hips_rb: RigidBody3D = parts[0]["rb"]
    var pos: Vector3 = hips_rb.global_position
    var tb: Basis = (parts[1]["rb"] as RigidBody3D).global_transform.basis
    var f: Vector3 = -tb.z
    f.y = 0.0
    var yaw: float = 0.0
    if f.length() > 0.2:
        yaw = atan2(-f.x, -f.z)
    var q := PhysicsRayQueryParameters3D.create(pos + Vector3(0, 1.0, 0), pos - Vector3(0, 4.0, 0), Const.L_WORLD)
    var h: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
    var gy: float = pos.y
    if not h.is_empty():
        var hp_: Vector3 = h["position"]
        gy = hp_.y
    var old: Node = rig.get_parent()
    if old != null:
        old.remove_child(rig)
    (npc as Node3D).add_child(rig)
    for pp in parts:
        var pv: Node3D = pp["pv"]
        pv.position = pos_rest[pv]
        pv.rotation = Vector3.ZERO
    rig.position = Vector3.ZERO
    rig.rotation = Vector3(0.0, yaw, 0.0)
    rig.dead = false
    npc.call("recovered", Vector3(pos.x, gy + 0.05, pos.z), yaw)
    queue_free()
