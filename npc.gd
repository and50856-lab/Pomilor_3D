class_name NPC
extends CharacterBody3D
# Пешеход / водитель. Реалистичные реакции: убегает от выстрелов, хромает и держится за рану,
# дерётся, мстит за угнанную машину, может сесть за руль и быстро уехать.

enum S { WALK, WAIT, CROSSING, FLEE, HURT, FIGHT, DEAD, DRIVER, CHASE, BUSY, HANDS_UP, KNOCKED }

var state: int = S.WALK
var hp: float = 100.0
var rig: Humanoid
var cs: CollisionShape3D
var net: PedNet = null
var cur: int = 0
var nxt: int = -1
var prev: int = -1
var target: Vector3 = Vector3.ZERO
var has_target: bool = false
var queue: Array = []
var reset_after_queue: bool = false
var walk_speed: float = 1.5
var speed_mul: float = 1.0
var state_t: float = 0.0
var wound_t: float = 0.0
var threat: Vector3 = Vector3.ZERO
var punch_cd: float = 0.0
var yaw: float = 0.0
var vehicle: Vehicle = null
var chase_veh: Vehicle = null
var wait_axis: int = -1
var lat: float = 0.0
var panic_scream_cd: float = 0.0
var aggressive: bool = false
var punch_left: bool = false
var _car_t: float = 0.0
var _push: Vector3 = Vector3.ZERO
var _push_t: float = 0.0
var _side_t: float = 0.0
var _side_v: Vector3 = Vector3.ZERO
var _stuck_t: float = 0.0
var _stuck_n: int = 0
var _last_pos: Vector3 = Vector3.ZERO
var _last_part: String = "torso"
var balance: float = 100.0
var leg_hits: int = 0
var stagger_t: float = 0.0
var stagger_total: float = 0.1
var stagger_dir: Vector3 = Vector3.ZERO
var stagger_spd: float = 0.0
var on_roof: bool = false
var _roof_dir: Vector3 = Vector3.ZERO
var _roof_t: float = 0.0


static func create() -> NPC:
    var n := NPC.new()
    n.collision_layer = Const.L_CHAR
    n.collision_mask = Const.L_WORLD | Const.L_VEH
    n.floor_snap_length = 0.4
    n.floor_max_angle = deg_to_rad(60.0)
    var cs := CollisionShape3D.new()
    var cap := CapsuleShape3D.new()
    cap.radius = 0.3
    cap.height = 1.75
    cs.shape = cap
    cs.position = Vector3(0, 0.875, 0)
    n.cs = cs
    n.add_child(cs)
    var rig := Humanoid.new()
    rig.owner_char = n
    rig.with_hitboxes = true
    var skins: Array = [Color(0.93, 0.76, 0.62), Color(0.85, 0.65, 0.5), Color(0.66, 0.46, 0.33), Color(0.45, 0.3, 0.2), Color(0.95, 0.8, 0.7)]
    rig.skin = skins[randi() % skins.size()]
    rig.shirt = Color.from_hsv(randf(), randf_range(0.25, 0.8), randf_range(0.35, 0.9))
    rig.pants = Color.from_hsv(randf(), randf_range(0.0, 0.4), randf_range(0.12, 0.45))
    rig.hair = Color.from_hsv(randf_range(0.04, 0.12), randf_range(0.2, 0.8), randf_range(0.06, 0.5))
    rig.build()
    var sc: float = randf_range(0.93, 1.07)
    rig.scale = Vector3(sc, sc, sc)
    n.rig = rig
    n.add_child(rig)
    n.walk_speed = randf_range(1.2, 1.8)
    n.aggressive = randf() < 0.45
    n.lat = randf_range(-0.45, 0.45)
    n._push_t = randf() * 0.12
    n.add_to_group("npcs")
    n.add_to_group("walkers")
    n.add_to_group("peds")
    return n


func _ready() -> void:
    Game.gunshot.connect(_on_gunshot)


func start_on_edge(a: int, b: int, t: float) -> void:
    net = Game.ped_net
    cur = a
    var pa: Vector3 = net.pts[a]
    var pb: Vector3 = net.pts[b]
    global_position = pa.lerp(pb, t) + Vector3(0, 0.06, 0)
    yaw = randf() * TAU
    nxt = b
    prev = a
    _prepare_edge()


# ---------- машина ----------

func enter_vehicle(v: Vehicle) -> void:
    state = S.DRIVER
    vehicle = v
    remove_from_group("walkers")
    remove_from_group("peds")
    collision_layer = 0
    collision_mask = 0
    cs.set_deferred("disabled", true)
    var p: Node = get_parent()
    if p != null:
        p.remove_child(self)
    v.add_child(self)
    position = v.seat_local - Vector3(0, 0.30, 0)
    rotation = Vector3.ZERO
    rig.rotation = Vector3.ZERO
    rig.scale = Vector3(0.93, 0.93, 0.93)
    rig.sitting = true
    rig.speed = 0.0
    velocity = Vector3.ZERO
    v.driver_npc = self
    set_physics_process(false)


func eject(pos: Vector3, yaw_: float = 0.0) -> void:
    var v: Vehicle = vehicle
    vehicle = null
    if v != null and v.driver_npc == self:
        v.driver_npc = null
    var p: Node = get_parent()
    if p != null:
        p.remove_child(self)
    Game.world.add_child(self)
    global_position = pos
    yaw = yaw_
    rig.rotation = Vector3(0, yaw, 0)
    rig.sitting = false
    rig.scale = Vector3.ONE
    collision_layer = Const.L_CHAR
    collision_mask = Const.L_WORLD | Const.L_VEH
    cs.set_deferred("disabled", false)
    add_to_group("walkers")
    add_to_group("peds")
    set_physics_process(true)
    state = S.WALK
    has_target = false
    net = Game.ped_net
    cur = _near_node(pos)
    prev = -1
    nxt = -1


func _side_pos(v: Vehicle) -> Vector3:
    return v.exit_position(-1.0)


func bail_out(v: Vehicle, scared: bool) -> void:
    if state == S.DRIVER and vehicle != null:
        v = vehicle
        v.detach_ai()
        var pos: Vector3 = _side_pos(v)
        eject(pos, v.global_rotation.y)
        if scared:
            _start_flee(v.global_position, 9.0)


func on_vehicle_shot(_pos: Vector3) -> void:
    if state == S.DRIVER and vehicle != null:
        var v: Vehicle = vehicle
        if v.mode == Vehicle.Mode.AI_LANE or v.mode == Vehicle.Mode.AI_PHYS:
            v.panic()
            return
        call_deferred("bail_out", vehicle, true)


# В водителя целятся: уехать на большой скорости или выйти с поднятыми руками.
func on_aimed_at(pl: Node3D) -> void:
    var to_pl: Vector3 = pl.global_position - global_position
    to_pl.y = 0.0
    to_pl = to_pl.normalized()
    if pl.global_position.distance_to(global_position) > 12.0:
        return
    if state == S.DRIVER and vehicle != null:
        var v: Vehicle = vehicle
        var vf: Vector3 = -v.global_transform.basis.z
        if vf.dot(to_pl) < -0.15:
            return
        if randf() < 0.5:
            v.panic()
            return
        v.detach_ai()
        eject(_side_pos(v), v.global_rotation.y)
        _hands_up_start(2.8)
        return
    if state == S.WALK or state == S.WAIT or state == S.CROSSING:
        var fwd_n: Vector3 = Vector3(-sin(yaw), 0.0, -cos(yaw))
        if fwd_n.dot(to_pl) < -0.15:
            return
        if randf() < 0.35:
            _start_flee(pl.global_position, 9.0)
        else:
            _hands_up_start(randf_range(2.2, 3.4))


func _hands_up_start(t: float) -> void:
    state = S.HANDS_UP
    state_t = t
    rig.hands_up = true
    has_target = false
    queue.clear()


func _hands_up(delta: float) -> void:
    state_t -= delta
    _go(global_position, 0.0, delta)
    var pl: Node3D = Game.player as Node3D
    if pl != null:
        _face(pl.global_position, delta)
    if state_t <= 0.0:
        rig.hands_up = false
        _start_flee(pl.global_position if pl != null else global_position, 9.0)


func killed_in_car(pos: Vector3) -> void:
    if state != S.DRIVER:
        return
    eject(pos + Vector3(0, 1.0, 0), 0.0)
    die(Vector3.UP, Vector3(0.0, 6.0, 0.0))


# Человека сбило машиной / взрывом / тяжёлым попаданием: падает как тряпичная кукла, потом встаёт.
func knock_down(vel: Vector3, secs: float, car: Vehicle = null) -> void:
    if state == S.DEAD or state == S.DRIVER or state == S.KNOCKED:
        return
    if not Ragdoll.can_spawn():
        rig.play("hit", 0.5)
        return
    state = S.KNOCKED
    rig.hands_up = false
    stagger_t = 0.0
    rig.flail = 0.0
    remove_from_group("npcs")
    remove_from_group("walkers")
    collision_layer = 0
    cs.set_deferred("disabled", true)
    set_physics_process(false)
    var rg: Ragdoll = Ragdoll.make(rig, vel, vel * 0.5, secs, self, _last_part)
    if car != null and absf(car.speed_ms) < 10.0:
        rg.attach_to(car, 1.6)


func recovered(pos: Vector3, yaw_: float) -> void:
    rig.flail = 0.0
    stagger_t = 0.0
    balance = 100.0
    leg_hits = 0
    global_position = pos
    yaw = yaw_
    collision_layer = Const.L_CHAR
    cs.set_deferred("disabled", false)
    add_to_group("npcs")
    add_to_group("walkers")
    set_physics_process(true)
    velocity = Vector3.ZERO
    rig.wounded = "leg" if randf() < 0.5 else "torso"
    wound_t = 25.0
    net = Game.ped_net
    cur = _near_node(pos)
    prev = -1
    nxt = -1
    has_target = false
    state = S.HURT
    state_t = 8.0
    var pl: Node3D = Game.player as Node3D
    threat = pl.global_position if pl != null else pos


func place_at(pos: Vector3) -> void:
    net = Game.ped_net
    on_roof = pos.y > Const.CURB + 3.0
    global_position = pos
    cur = _near_node(pos)
    prev = -1
    nxt = -1
    has_target = false
    state = S.WALK
    yaw = randf() * TAU


func carjacked(v: Vehicle, from_pos: Vector3) -> void:
    # игрок выдернул водителя из машины
    v.detach_ai()
    var pos: Vector3 = _side_pos(v)
    eject(pos, v.global_rotation.y)
    rig.play("hit", 0.5)
    Sfx.play3d("scream", global_position, 0.0, randf_range(0.85, 1.2), 60.0)
    threat = from_pos
    var roll: float = randf()
    if roll < 0.4:
        _start_flee(from_pos, 9.0)
    elif roll < 0.75:
        state = S.CHASE
        chase_veh = v
        state_t = 20.0
    else:
        state = S.FIGHT


# ---------- урон ----------

func take_hit(part: String, dmg: float, dir: Vector3, shooter) -> void:
    if state == S.DEAD:
        return
    _last_part = part
    if state == S.DRIVER:
        call_deferred("_driver_hit", part, dmg, dir, shooter)
        return
    var mult: float = 1.0
    match part:
        "head":
            mult = 1.0
        "arm":
            mult = 0.6
        "leg":
            mult = 0.7
    if part == "head" and dmg >= 15.0:
        hp = 0.0
    else:
        hp -= dmg * mult
    if hp <= 0.0:
        var mag: float = clampf(dmg * 0.05, 2.0, 12.0)
        var vel: Vector3 = dir.normalized() * mag + Vector3(0.0, mag * 0.4, 0.0)
        if shooter != null and is_instance_valid(shooter) and shooter is Vehicle:
            var sv: Vehicle = shooter
            vel = -sv.global_transform.basis.z * sv.speed_ms * 0.9 + Vector3(0.0, 3.5, 0.0)
        die(dir, vel)
        return
    Sfx.play3d("pain", global_position, 0.0, randf_range(0.85, 1.25), 50.0)
    rig.play("hit", 0.3)
    var sp: Vector3 = threat
    if shooter != null and is_instance_valid(shooter) and shooter is Node3D:
        sp = (shooter as Node3D).global_position
    threat = sp
    if dmg <= 12.0 and shooter == Game.player:
        # удар кулаком: характер NPC решает один раз — драться или бежать
        if aggressive and hp > 40.0:
            rig.hands_up = false
            state = S.FIGHT
        else:
            _start_flee(sp, 8.0)
        return
    var kvel: Vector3 = dir.normalized() * 3.0 + Vector3(0.0, 1.0, 0.0)
    var kd: bool = false
    var hit_car: Vehicle = null
    if shooter != null and is_instance_valid(shooter) and shooter is Vehicle:
        var sv2: Vehicle = shooter
        hit_car = sv2
        kvel = -sv2.global_transform.basis.z * sv2.speed_ms * 0.8 + Vector3(0.0, 3.0, 0.0)
        kd = true
    elif shooter == null:
        kvel = dir.normalized() * clampf(dmg * 0.05, 3.0, 12.0) + Vector3(0.0, 3.0, 0.0)
        kd = true
    else:
        # Равновесие: попадание сначала качает человека (он пытается устоять), падает он,
        # только если равновесие кончилось, удар очень сильный или ему прострелили ногу дважды.
        var impact: float = dmg * mult * (1.4 if part == "leg" else 1.0)
        if part == "leg":
            leg_hits += 1
        balance -= impact
        if balance <= 0.0 or impact >= 95.0 or leg_hits >= 2:
            kvel = dir.normalized() * clampf(impact * 0.04, 2.0, 7.0) + Vector3(0.0, 1.5, 0.0)
            kd = true
        else:
            _stagger(dir, impact)
    if kd:
        balance = 100.0
        leg_hits = 0
        knock_down(kvel, randf_range(2.5, 4.0), hit_car)
        return
    var w: String = "torso"
    if part == "leg":
        w = "leg"
    elif part == "arm":
        w = "arm"
    rig.wounded = w
    wound_t = 40.0
    state = S.HURT
    state_t = 14.0
    has_target = false
    queue.clear()
    reset_after_queue = false
    if net != null:
        cur = _near_node(global_position)
        prev = -1
    panic_scream_cd = 0.0


func _driver_hit(part: String, dmg: float, dir: Vector3, shooter) -> void:
    if state != S.DRIVER or vehicle == null:
        return
    var v: Vehicle = vehicle
    v.detach_ai()
    eject(_side_pos(v), v.global_rotation.y)
    take_hit(part, dmg, dir, shooter)


func die(dir: Vector3, vel: Vector3 = Vector3.ZERO) -> void:
    if state == S.DEAD:
        return
    state = S.DEAD
    remove_from_group("npcs")
    remove_from_group("walkers")
    remove_from_group("peds")
    rig.wounded = ""
    rig.hands_up = false
    Sfx.play3d("pain", global_position, 3.0, 0.8, 60.0)
    collision_layer = 0
    cs.set_deferred("disabled", true)
    set_physics_process(false)
    var v: Vector3 = vel
    if v.length() < 0.1:
        v = dir.normalized() * 2.0
    if Ragdoll.can_spawn():
        Ragdoll.make(rig, v, v * 0.5, -1.0, null, _last_part)
    else:
        Corpse.make(self, rig, v)
    queue_free()


# ---------- поведение ----------

func _on_gunshot(pos: Vector3, loud: float) -> void:
    if state == S.DEAD or state == S.DRIVER or state == S.BUSY:
        return
    if state == S.FIGHT or state == S.CHASE:
        return
    var dist: float = global_position.distance_to(pos)
    if dist > loud * 0.55:
        return
    if state == S.HANDS_UP:
        rig.hands_up = false
        _start_flee(pos, 9.0)
        return
    if state == S.FLEE:
        threat = pos
        return
    if randf() < 0.92:
        _start_flee(pos, randf_range(7.0, 11.0))


func _start_flee(from: Vector3, t: float) -> void:
    rig.hands_up = false
    state = S.FLEE
    threat = from
    state_t = t
    has_target = false
    queue.clear()
    reset_after_queue = false
    if net != null:
        cur = _near_node(global_position)
        prev = -1
    if panic_scream_cd <= 0.0 and randf() < 0.6:
        Sfx.play3d("scream", global_position, -2.0, randf_range(0.8, 1.3), 55.0)
        panic_scream_cd = 4.0


func _physics_process(delta: float) -> void:
    if state == S.DEAD or state == S.DRIVER or Game.player == null:
        return
    panic_scream_cd -= delta
    punch_cd -= delta
    if wound_t > 0.0:
        wound_t -= delta
        if wound_t <= 0.0:
            rig.wounded = ""
    balance = minf(100.0, balance + 22.0 * delta)
    if stagger_t > 0.0:
        stagger_t -= delta
        var sf: float = clampf(stagger_t / maxf(stagger_total, 0.01), 0.0, 1.0)
        velocity.x = stagger_dir.x * stagger_spd * sf
        velocity.z = stagger_dir.z * stagger_spd * sf
        velocity.y = -0.5 if is_on_floor() else velocity.y - 18.0 * delta
        move_and_slide()
        rig.speed = Vector2(velocity.x, velocity.z).length()
        rig.flail = sf
        if stagger_t <= 0.0:
            rig.flail = 0.0
        return
    if on_roof and global_position.y < Const.CURB + 2.0:
        on_roof = false
    if on_roof and (state == S.WALK or state == S.WAIT or state == S.CROSSING or state == S.FLEE or state == S.HURT):
        _roof_move(delta)
        return
    match state:
        S.WALK, S.CROSSING:
            _walk(delta)
        S.WAIT:
            _wait(delta)
        S.FLEE:
            _flee(delta, 5.3, false)
        S.HURT:
            _flee(delta, 1.0, true)
        S.FIGHT:
            _fight(delta)
        S.CHASE:
            _chase(delta)
        S.BUSY:
            _go(global_position, 0.0, delta)
        S.HANDS_UP:
            _hands_up(delta)


func _go(tgt: Vector3, spd: float, delta: float) -> void:
    var to: Vector3 = tgt - global_position
    to.y = 0.0
    var dist: float = to.length()
    var dir: Vector3 = to / dist if dist > 0.01 else Vector3.ZERO
    var sp: float = spd
    if absf(tgt.y - global_position.y) > 3.0:
        sp = 0.0
    if sp > 0.0:
        dir = _steer(dir, delta)
    velocity.x = move_toward(velocity.x, dir.x * sp, 14.0 * delta)
    velocity.z = move_toward(velocity.z, dir.z * sp, 14.0 * delta)
    var pvy: float = velocity.y
    var was_floor: bool = is_on_floor()
    if was_floor:
        velocity.y = -0.5
    else:
        velocity.y -= 18.0 * delta
    move_and_slide()
    if not was_floor and is_on_floor() and pvy < -9.0:
        take_hit("torso", (absf(pvy) - 9.0) * 9.0, Vector3.UP, null)
        return
    _track_stuck(delta, sp)
    var hs: float = Vector2(velocity.x, velocity.z).length()
    rig.speed = hs
    rig.run_amt = clampf((hs - 3.0) / 3.0, 0.0, 1.0)
    if hs > 0.3:
        yaw = lerp_angle(yaw, atan2(-velocity.x, -velocity.z), minf(1.0, delta * 9.0))
    rig.rotation.y = yaw


# Покачнулся: несколько шагов в сторону удара, руки машут, потом выпрямляется.
func _stagger(dir: Vector3, impact: float) -> void:
    stagger_total = clampf(0.25 + impact * 0.012, 0.3, 1.1)
    stagger_t = stagger_total
    var flat: Vector3 = Vector3(dir.x, 0.0, dir.z)
    stagger_dir = flat.normalized() if flat.length() > 0.01 else Vector3.ZERO
    stagger_spd = clampf(impact * 0.05, 1.0, 3.2)
    rig.flail = 1.0


func _near_node(p: Vector3) -> int:
    var list: Array = net.nearest_list(p, 6)
    var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
    for idx in list:
        var np: Vector3 = net.pts[int(idx)]
        var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 1.0, 0), np + Vector3(0, 1.0, 0), Const.L_WORLD)
        if space.intersect_ray(q).is_empty():
            return int(idx)
    return int(list[0])


func _steer(dir: Vector3, delta: float) -> Vector3:
    _push_t -= delta
    if _push_t <= 0.0:
        _push_t = 0.12
        _push = _compute_push(dir)
    var d: Vector3 = dir + _push * 1.3
    if _side_t > 0.0:
        _side_t -= delta
        d += _side_v * 1.2
    if d.length() < 0.05:
        return dir
    return d.normalized()


# Обход машин, игрока и других людей (чтобы не упираться и не слипаться).
func _compute_push(dir: Vector3) -> Vector3:
    var push: Vector3 = Vector3.ZERO
    var me: Vector3 = global_position
    if Game.traffic != null:
        for c in Game.traffic.veh_cache:
            if not is_instance_valid(c):
                continue
            var v: Vehicle = c as Vehicle
            if v == null:
                continue
            var dd: Vector3 = v.global_position - me
            if dd.x * dd.x + dd.z * dd.z > 36.0:
                continue
            var lp: Vector3 = v.global_transform.affine_inverse() * me
            var hx: float = v.width * 0.5 + 0.5
            var hz: float = v.half_len + 0.5
            if absf(lp.x) < hx + 1.2 and absf(lp.z) < hz + 1.2 and absf(lp.y) < 2.5:
                var off: Vector3 = Vector3(lp.x - clampf(lp.x, -hx, hx), 0.0, lp.z - clampf(lp.z, -hz, hz))
                var l: float = off.length()
                var away: Vector3 = Vector3(1.0 if lp.x >= 0.0 else -1.0, 0.0, 0.0)
                if l > 0.001:
                    away = off / l
                push += v.global_transform.basis * away * clampf(1.0 - l / 1.2, 0.0, 1.0) * 2.0
    for w in Game.walkers():
        if not is_instance_valid(w):
            continue
        var n3: Node3D = w as Node3D
        if n3 == null or n3 == self:
            continue
        var rel: Vector3 = me - n3.global_position
        rel.y = 0.0
        if rel.x * rel.x + rel.z * rel.z > 0.81:
            continue
        var l2: float = rel.length()
        if l2 > 0.01:
            push += rel / l2 * (1.0 - l2 / 0.9) * 1.2
    if dir.length() > 0.1:
        var o: Vector3 = me + Vector3(0, 0.9, 0)
        var q := PhysicsRayQueryParameters3D.create(o, o + dir * 1.4, Const.L_WORLD)
        var h: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
        if not h.is_empty():
            var nrm: Vector3 = h["normal"]
            nrm.y = 0.0
            if nrm.length() > 0.01:
                nrm = nrm.normalized()
                var tang: Vector3 = Vector3(-nrm.z, 0.0, nrm.x)
                if tang.dot(dir) < 0.0:
                    tang = -tang
                push += tang * 1.6 + nrm * 0.8
    push.y = 0.0
    return push


func _track_stuck(delta: float, sp: float) -> void:
    _stuck_t += delta
    if _stuck_t < 0.5:
        return
    _stuck_t = 0.0
    var moved: float = Vector2(global_position.x - _last_pos.x, global_position.z - _last_pos.z).length()
    _last_pos = global_position
    if sp > 0.5 and moved < 0.2 and (state == S.WALK or state == S.CROSSING or state == S.FLEE or state == S.HURT):
        _stuck_n += 1
        if _stuck_n == 2:
            _side_v = Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0)).normalized()
            _side_t = 0.9
        elif _stuck_n >= 9:
            _stuck_n = 0
            var ni: int = _near_node(global_position)
            global_position = (net.pts[ni] as Vector3) + Vector3(0, 0.1, 0)
            has_target = false
            cur = ni
            prev = -1
            nxt = -1
        elif _stuck_n >= 5:
            if state == S.WALK or state == S.CROSSING:
                if has_target:
                    _arrive()
            else:
                has_target = false
    else:
        _stuck_n = 0


func _face(p: Vector3, delta: float) -> void:
    var to: Vector3 = p - global_position
    yaw = lerp_angle(yaw, atan2(-to.x, -to.z), minf(1.0, delta * 10.0))
    rig.rotation.y = yaw


func _flat_dist(p: Vector3) -> float:
    return Vector2(p.x - global_position.x, p.z - global_position.z).length()


# --- прогулка по графу тротуаров ---

func _choose_next() -> void:
    var opts: Array = net.adj[cur]
    var cand: Array = []
    for o in opts:
        if o != prev:
            cand.append(o)
    if cand.is_empty():
        cand = opts.duplicate()
    if cand.is_empty():
        cur = _near_node(global_position)
        return
    nxt = cand[randi() % cand.size()]
    _prepare_edge()


func _prepare_edge() -> void:
    var ax: int = net.edge_cross(cur, nxt)
    var pa: Vector3 = net.pts[cur]
    var pb: Vector3 = net.pts[nxt]
    if ax >= 0:
        wait_axis = ax
        state = S.WAIT
        has_target = false
        return
    state = S.WALK
    # случайный переход дороги в неположенном месте
    if randf() < 0.06 and pa.distance_to(pb) > 50.0:
        var key: String = "%d_%d" % [cur, nxt]
        var c: float = net.center_lat[key]
        var t: float = randf_range(0.3, 0.7)
        var m: Vector3 = pa.lerp(pb, t)
        var o: Vector3 = m
        if int(net.edge_dir_axis[key]) == 0:
            o.z = 2.0 * c - m.z
        else:
            o.x = 2.0 * c - m.x
        queue = [m, o]
        reset_after_queue = true
        target = queue.pop_front()
        has_target = true
        return
    var dirv: Vector3 = (pb - pa).normalized()
    var side: Vector3 = Vector3(-dirv.z, 0.0, dirv.x)
    target = pb + side * lat * 0.9
    has_target = true


func _arrive() -> void:
    if queue.size() > 0:
        target = queue.pop_front()
        state = S.CROSSING
        return
    if reset_after_queue:
        reset_after_queue = false
        cur = _near_node(global_position)
        prev = -1
        _choose_next()
        return
    prev = cur
    cur = nxt
    _choose_next()


func _roof_ok(p: Vector3) -> bool:
    var q := PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.6, 0), p + Vector3(0, -1.4, 0), Const.L_WORLD)
    return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()


# На крыше: бродит, а если напугали — бегает по крыше (но не прыгает вниз и не падает с края).
func _roof_move(delta: float) -> void:
    var fleeing: bool = state == S.FLEE or state == S.HURT
    _roof_t -= delta
    if fleeing:
        state_t -= delta
        if state_t <= 0.0:
            state = S.WALK
        var away: Vector3 = global_position - threat
        away.y = 0.0
        if away.length() > 0.1:
            _roof_dir = away.normalized()
    elif _roof_t <= 0.0:
        _roof_t = randf_range(2.0, 5.0)
        if randf() < 0.4:
            _roof_dir = Vector3.ZERO
        else:
            _roof_dir = Vector3(randf_range(-1.0, 1.0), 0.0, randf_range(-1.0, 1.0)).normalized()
    var dir: Vector3 = _roof_dir
    if dir.length() > 0.1:
        var ok: bool = false
        for k in 7:
            if _roof_ok(global_position + dir * 0.9):
                ok = true
                break
            dir = dir.rotated(Vector3.UP, 0.9)
        if not ok:
            dir = Vector3.ZERO
    var sp: float = walk_speed
    if state == S.FLEE:
        sp = 5.3
    elif state == S.HURT:
        sp = 1.1
    if dir.length() < 0.1:
        sp = 0.0
    var tgt: Vector3 = global_position + dir * 3.0
    _go(tgt, sp, delta)


func _check_cars(delta: float) -> void:
    _car_t -= delta
    if _car_t > 0.0 or Game.traffic == null:
        return
    _car_t = 0.3
    for c in Game.traffic.veh_cache:
        if not is_instance_valid(c):
            continue
        var v: Vehicle = c as Vehicle
        if v == null or absf(v.speed_ms) < 1.0:
            continue
        var rel: Vector3 = global_position - v.global_position
        rel.y = 0.0
        var dist: float = rel.length()
        if dist > 11.0 or dist < 0.5:
            continue
        var vf: Vector3 = -v.global_transform.basis.z * signf(v.speed_ms)
        if vf.dot(rel / dist) > 0.8 and absf(rel.cross(vf).y) < 2.6:
            if absf(v.speed_ms) < 4.0 and dist < 5.0:
                var perp: Vector3 = Vector3(-vf.z, 0.0, vf.x)
                var sd: float = signf(rel.dot(perp))
                if sd == 0.0:
                    sd = 1.0
                _side_v = perp * sd
                _side_t = 0.8
            else:
                _start_flee(v.global_position, 3.0)
            return


func _walk(delta: float) -> void:
    _check_cars(delta)
    if not has_target:
        if nxt < 0:
            _choose_next()
        if not has_target:
            return
    var spd: float = walk_speed * speed_mul
    if state == S.CROSSING:
        spd = maxf(spd, 1.7)
    _go(target, spd, delta)
    if _flat_dist(target) < 0.55:
        _arrive()


func _wait(delta: float) -> void:
    _go(global_position, 0.0, delta)
    if Game.light_state(wait_axis) == 2:
        state = S.CROSSING
        target = net.pts[nxt]
        has_target = true


# --- бегство / ранение ---

func _flee(delta: float, spd: float, hurt: bool) -> void:
    state_t -= delta
    if state_t <= 0.0:
        state = S.WALK
        speed_mul = 0.65 if hurt else 1.0
        has_target = false
        cur = _near_node(global_position)
        prev = -1
        nxt = -1
        return
    if not has_target or _flat_dist(target) < 0.6:
        var here: int = cur
        if has_target:
            prev = cur
            cur = nxt
            here = cur
        var best: int = -1
        var bd: float = -1.0
        for o in net.adj[here]:
            var dd: float = (net.pts[o] as Vector3).distance_to(threat)
            if o == prev and (net.adj[here] as Array).size() > 1:
                dd -= 30.0
            if dd > bd:
                bd = dd
                best = o
        if best < 0:
            has_target = false
            return
        nxt = best
        target = net.pts[best]
        has_target = true
    var s2: float = spd
    if hurt:
        s2 = 1.1 + 0.4 * sin(float(Time.get_ticks_msec()) * 0.004)
    _go(target, s2, delta)


# --- драка ---

func _fight(delta: float) -> void:
    var pl: Node3D = Game.player as Node3D
    if pl == null or Game.player.in_vehicle != null:
        _calm()
        return
    if hp < 30.0:
        _start_flee(pl.global_position, 8.0)
        return
    var dist: float = _flat_dist(pl.global_position)
    _face(pl.global_position, delta)
    if dist > 1.35:
        _go(pl.global_position, 3.3, delta)
    else:
        _go(global_position, 0.0, delta)
        if punch_cd <= 0.0:
            punch_cd = randf_range(0.9, 1.5)
            rig.play("punch_l" if punch_left else "punch", 0.35)
            punch_left = not punch_left
            Sfx.play3d("punch", global_position, 0.0, randf_range(0.9, 1.1), 30.0)
            Game.player.call("take_damage", 6.0, (pl.global_position - global_position).normalized())
    if dist > 18.0:
        _calm()


func _calm() -> void:
    state = S.WALK
    has_target = false
    cur = _near_node(global_position)
    prev = -1
    nxt = -1


# --- погоня за угнанной машиной ---

func _chase(delta: float) -> void:
    var pl: Node3D = Game.player as Node3D
    if chase_veh == null or not is_instance_valid(chase_veh) or pl == null:
        _calm()
        return
    state_t -= delta
    if _flat_dist(pl.global_position) > 10.0 or state_t <= 0.0:
        _calm()
        return
    if not chase_veh.has_player:
        _calm()
        return
    var vp: Vector3 = chase_veh.global_position
    _face(vp, delta)
    _go(vp, 6.2, delta)
    if _flat_dist(vp) < chase_veh.width * 0.5 + 1.1 and absf(chase_veh.speed_ms) < 5.0:
        _pull_player_out()


func _pull_player_out() -> void:
    var v: Vehicle = chase_veh
    state = S.BUSY
    v.door_target = 1.0
    Sfx.play3d("door_open", v.global_position, 0.0, 1.0, 50.0)
    rig.play("punch", 0.4)
    await get_tree().create_timer(0.45).timeout
    if state == S.DEAD or Game.player == null or not is_instance_valid(v):
        return
    Game.player.call("get_pulled_out", self)
    await get_tree().create_timer(0.5).timeout
    if state == S.DEAD or not is_instance_valid(v):
        return
    if randf() < 0.5:
        # сам садится и быстро уезжает
        enter_vehicle(v)
        v.door_target = 1.0
        v.start_escape()
        await get_tree().create_timer(0.35).timeout
        if is_instance_valid(v):
            v.door_target = 0.0
            Sfx.play3d("door_close", v.global_position, 0.0, 1.0, 50.0)
    else:
        v.door_target = 0.0
        state = S.FIGHT
