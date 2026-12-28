extends CharacterBody3D

signal killed(points: int)

var archetype: int = 0

var move_speed: float = 4.2
var health: int = 5
var attack_damage: int = 8
var attack_cooldown: float = 0.0
var point_value: int = 100

var player: Node3D
var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var elapsed: float = 0.0
var visual: Node3D
var left_arm: Node3D
var right_arm: Node3D
var left_leg: Node3D
var right_leg: Node3D
var jaw_node: Node3D
var growl_audio: AudioStreamPlayer3D
var growl_timer: float = 3.0
var hit_flash: float = 0.0
var skin_mat: StandardMaterial3D
var base_skin_color := Color(0.38, 0.14, 0.12)

func _configure_archetype() -> void:
    if archetype == 1:
        move_speed = 6.5
        health = 3
        attack_damage = 7
        point_value = 120
        base_skin_color = Color(0.55, 0.11, 0.09)
    elif archetype == 2:
        move_speed = 2.6
        health = 13
        attack_damage = 18
        point_value = 250
        base_skin_color = Color(0.24, 0.12, 0.28)
    else:
        move_speed = 4.3
        health = 5
        attack_damage = 9
        point_value = 100
        base_skin_color = Color(0.38, 0.14, 0.12)

func _ready() -> void:
    _configure_archetype()

    var scale_factor: float = 1.0
    if archetype == 1:
        scale_factor = 0.90
    elif archetype == 2:
        scale_factor = 1.42

    var collision := CollisionShape3D.new()
    var capsule := CapsuleShape3D.new()
    capsule.radius = 0.60 * scale_factor
    capsule.height = 2.25 * scale_factor
    collision.shape = capsule
    collision.position.y = 1.10 * scale_factor
    add_child(collision)

    visual = Node3D.new()
    visual.scale = Vector3.ONE * scale_factor
    add_child(visual)

    var hide_mat := _mat(Color(0.14, 0.11, 0.10), 0.15, false, 0.78)
    var bone_mat := _mat(Color(0.86, 0.80, 0.66), 0.05, false, 0.45)
    skin_mat = _mat(base_skin_color, 0.10, false, 0.42)
    var armor_color := Color(0.16, 0.17, 0.20)
    var trim_color := Color(0.90, 0.24, 0.05)
    var eye_color := Color(1.0, 0.08, 0.02)

    if archetype == 1:
        armor_color = Color(0.12, 0.10, 0.12)
        trim_color = Color(1.0, 0.16, 0.04)
        eye_color = Color(1.0, 0.78, 0.05)
    elif archetype == 2:
        armor_color = Color(0.20, 0.14, 0.18)
        trim_color = Color(0.95, 0.45, 0.10)
        eye_color = Color(1.0, 0.05, 0.35)

    var armor_mat := _mat(armor_color, 0.92, false, 0.18)
    var trim_mat := _mat(trim_color, 0.78, false, 0.22)
    var eye_mat := _mat(eye_color, 0.0, true, 0.10)
    var core_mat := _mat(Color(1.0, 0.14, 0.02), 0.0, true, 0.12)
    var scar_mat := _mat(Color(0.18, 0.03, 0.03), 0.05, false, 0.45)

    var torso := _capsule(visual, 0.58, 1.16, Vector3(0.0, 1.18, 0.02), skin_mat)
    torso.rotation.x = 0.18
    for r in range(3):
        var ry: float = 1.24 + float(r) * 0.14
        _box(visual, Vector3(0.76 - float(r) * 0.05, 0.06, 0.46), Vector3(0.0, ry, -0.05), bone_mat)
    for s in range(4):
        var sy: float = 1.05 + float(s) * 0.22
        _cone(visual, 0.075, 0.34, Vector3(0.0, sy, 0.36), bone_mat, Vector3(-0.65, 0.0, 0.0))

    _sphere(visual, Vector3(0.0, 2.05, -0.02), Vector3(0.42, 0.45, 0.42), skin_mat)
    _box(visual, Vector3(0.56, 0.11, 0.20), Vector3(0.0, 2.16, -0.28), armor_mat)
    _sphere(visual, Vector3(-0.17, 2.10, -0.35), Vector3(0.095, 0.08, 0.055), eye_mat)
    _sphere(visual, Vector3(0.17, 2.10, -0.35), Vector3(0.095, 0.08, 0.055), eye_mat)
    _sphere(visual, Vector3(0.0, 2.24, -0.32), Vector3(0.06, 0.06, 0.045), core_mat)
    _box(visual, Vector3(0.05, 0.24, 0.04), Vector3(-0.22, 1.98, -0.36), scar_mat)
    _box(visual, Vector3(0.05, 0.22, 0.04), Vector3(0.21, 1.99, -0.36), scar_mat)

    jaw_node = Node3D.new()
    jaw_node.position = Vector3(0.0, 1.92, -0.10)
    visual.add_child(jaw_node)
    _box(jaw_node, Vector3(0.32, 0.11, 0.30), Vector3(0.0, -0.04, -0.14), hide_mat)
    for f in range(4):
        var fx: float = -0.12 + float(f) * 0.08
        _cone(jaw_node, 0.032, 0.14, Vector3(fx, 0.04, -0.25), bone_mat, Vector3(PI, 0.0, 0.0))

    var horn_h: float = 0.72 if archetype == 2 else 0.50
    var horn_r: float = 0.18 if archetype == 2 else 0.13
    _cone(visual, horn_r, horn_h, Vector3(-0.28, 2.48, 0.02), trim_mat if archetype == 2 else bone_mat, Vector3(0.0, 0.0, -0.28))
    _cone(visual, horn_r, horn_h, Vector3(0.28, 2.48, 0.02), trim_mat if archetype == 2 else bone_mat, Vector3(0.0, 0.0, 0.28))
    if archetype == 2:
        _cone(visual, 0.14, 0.55, Vector3(0.0, 2.56, 0.04), trim_mat, Vector3(0.0, 0.0, 0.0))

    _box(visual, Vector3(0.98, 0.46, 0.30), Vector3(0.0, 1.52, -0.02), armor_mat)
    _box(visual, Vector3(1.04, 0.12, 0.34), Vector3(0.0, 1.26, -0.02), trim_mat)
    _box(visual, Vector3(0.40, 0.46, 0.34), Vector3(-0.54, 1.56, -0.02), armor_mat)
    _box(visual, Vector3(0.40, 0.46, 0.34), Vector3(0.54, 1.56, -0.02), armor_mat)
    _cone(visual, 0.10, 0.42, Vector3(-0.62, 1.90, -0.02), trim_mat, Vector3(0.0, 0.0, -0.26))
    _cone(visual, 0.10, 0.42, Vector3(0.62, 1.90, -0.02), trim_mat, Vector3(0.0, 0.0, 0.26))
    _cone(visual, 0.07, 0.30, Vector3(-0.56, 1.76, 0.14), bone_mat, Vector3(-0.45, 0.0, -0.22))
    _cone(visual, 0.07, 0.30, Vector3(0.56, 1.76, 0.14), bone_mat, Vector3(-0.45, 0.0, 0.22))
    _sphere(visual, Vector3(0.0, 1.48, -0.20), Vector3(0.16, 0.18, 0.08), core_mat)

    left_arm = _capsule(visual, 0.18, 0.88, Vector3(-0.72, 1.14, -0.04), skin_mat)
    right_arm = _capsule(visual, 0.18, 0.88, Vector3(0.72, 1.14, -0.04), skin_mat)
    left_arm.rotation.z = -0.22
    right_arm.rotation.z = 0.22
    _sphere(visual, Vector3(-0.74, 0.66, -0.08), Vector3(0.21, 0.22, 0.20), hide_mat)
    _sphere(visual, Vector3(0.74, 0.66, -0.08), Vector3(0.21, 0.22, 0.20), hide_mat)
    for side_x in [-0.74, 0.74]:
        for c in range(3):
            var cx: float = side_x + float(c - 1) * 0.09
            _cone(visual, 0.035, 0.24, Vector3(cx, 0.50, -0.22), bone_mat, Vector3(PI * 0.68, 0.0, 0.0))

    left_leg = _capsule(visual, 0.22, 0.86, Vector3(-0.28, 0.42, 0.0), hide_mat)
    right_leg = _capsule(visual, 0.22, 0.86, Vector3(0.28, 0.42, 0.0), hide_mat)
    _box(visual, Vector3(0.32, 0.36, 0.34), Vector3(-0.28, 0.52, -0.02), armor_mat)
    _box(visual, Vector3(0.32, 0.36, 0.34), Vector3(0.28, 0.52, -0.02), armor_mat)
    _box(visual, Vector3(0.44, 0.18, 0.64), Vector3(-0.28, 0.12, -0.12), armor_mat)
    _box(visual, Vector3(0.44, 0.18, 0.64), Vector3(0.28, 0.12, -0.12), armor_mat)
    var toe_sides: Array[float] = [-1.0, 1.0]
    for s in toe_sides:
        for toe in range(3):
            _cone(visual, 0.05, 0.22, Vector3(s * 0.28 + float(toe - 1) * 0.11, 0.10, -0.45), bone_mat, Vector3(PI * 0.5, 0.0, 0.0))

    growl_audio = AudioStreamPlayer3D.new()
    growl_audio.stream = load("res://audio/enemy_growl.wav")
    growl_audio.volume_db = -5.5
    growl_audio.max_distance = 28.0
    add_child(growl_audio)
    growl_timer = randf_range(1.8, 5.0)

func _physics_process(delta: float) -> void:
    elapsed += delta
    if attack_cooldown > 0.0:
        attack_cooldown = maxf(0.0, attack_cooldown - delta)

    growl_timer -= delta
    if growl_timer <= 0.0 and growl_audio and not growl_audio.playing:
        growl_audio.pitch_scale = randf_range(0.72, 1.18) if archetype != 2 else randf_range(0.58, 0.78)
        growl_audio.play()
        growl_timer = randf_range(3.5, 7.0)

    if is_instance_valid(jaw_node):
        jaw_node.rotation.x = 0.12 + 0.16 * absf(sin(elapsed * 7.5))

    var base_scale: float = 0.90 if archetype == 1 else (1.42 if archetype == 2 else 1.0)
    if hit_flash > 0.0:
        hit_flash = maxf(0.0, hit_flash - delta)
        visual.scale = Vector3.ONE * base_scale * (1.0 + 0.07 * sin(hit_flash * 42.0))
        if skin_mat:
            skin_mat.albedo_color = base_skin_color.lerp(Color(1.0, 0.22, 0.12), hit_flash / 0.18)
    else:
        visual.scale = Vector3.ONE * base_scale
        if skin_mat:
            skin_mat.albedo_color = base_skin_color

    if not is_instance_valid(player):
        player = get_tree().get_first_node_in_group("player")
        return

    if not is_on_floor():
        velocity.y -= gravity * delta

    var direction: Vector3 = player.global_position - global_position
    direction.y = 0.0
    var dist: float = direction.length()
    var attack_reach: float = 2.25 if archetype == 2 else 1.72

    if dist > attack_reach:
        direction = direction.normalized()
        velocity.x = direction.x * move_speed
        velocity.z = direction.z * move_speed
        look_at(Vector3(player.global_position.x, global_position.y, player.global_position.z), Vector3.UP)
        var anim_speed: float = 12.5 if archetype == 1 else (6.8 if archetype == 2 else 9.0)
        var stride: float = sin(elapsed * anim_speed)
        visual.position.y = 0.055 * absf(stride)
        visual.rotation.z = 0.045 * stride
        left_arm.rotation.x = lerpf(left_arm.rotation.x, -0.42 + 0.42 * stride, delta * 14.0)
        right_arm.rotation.x = lerpf(right_arm.rotation.x, -0.42 - 0.42 * stride, delta * 14.0)
        left_leg.rotation.x = lerpf(left_leg.rotation.x, -0.52 * stride, delta * 14.0)
        right_leg.rotation.x = lerpf(right_leg.rotation.x, 0.52 * stride, delta * 14.0)
    else:
        velocity.x = 0.0
        velocity.z = 0.0
        look_at(Vector3(player.global_position.x, global_position.y, player.global_position.z), Vector3.UP)
        var swipe: float = sin(elapsed * 16.0) * 0.38
        visual.rotation.z = lerpf(visual.rotation.z, 0.0, delta * 12.0)
        left_arm.rotation.x = lerpf(left_arm.rotation.x, -0.92 + swipe, delta * 16.0)
        right_arm.rotation.x = lerpf(right_arm.rotation.x, -0.92 - swipe, delta * 16.0)
        if is_instance_valid(jaw_node):
            jaw_node.rotation.x = lerpf(jaw_node.rotation.x, 0.48 + 0.12 * sin(elapsed * 16.0), delta * 16.0)
        left_leg.rotation.x = 0.0
        right_leg.rotation.x = 0.0
        if attack_cooldown <= 0.0 and player.has_method("take_player_damage"):
            player.call("take_player_damage", attack_damage)
            attack_cooldown = 1.0

    move_and_slide()

func take_damage(amount: int) -> void:
    health -= amount
    hit_flash = 0.18
    if health <= 0:
        killed.emit(point_value)
        queue_free()

func _mat(color: Color, metal: float = 0.0, glow: bool = false, rough: float = 0.52) -> StandardMaterial3D:
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.metallic = metal
    material.roughness = rough
    material.clearcoat = 0.45 if metal > 0.3 else 0.15
    material.clearcoat_roughness = 0.18
    if glow:
        material.emission_enabled = true
        material.emission = color
        material.emission_energy_multiplier = 5.6
    return material

func _capsule(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material) -> Node3D:
    var part := MeshInstance3D.new()
    var mesh := CapsuleMesh.new()
    mesh.radius = radius
    mesh.height = height
    part.mesh = mesh
    part.position = pos
    part.material_override = mat
    parent.add_child(part)
    return part

func _sphere(parent: Node3D, pos: Vector3, scale_value: Vector3, mat: Material) -> void:
    var part := MeshInstance3D.new()
    var mesh := SphereMesh.new()
    part.mesh = mesh
    part.position = pos
    part.scale = scale_value
    part.material_override = mat
    parent.add_child(part)

func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> void:
    var part := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = size
    part.mesh = mesh
    part.position = pos
    part.material_override = mat
    parent.add_child(part)

func _cone(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material, rot: Vector3) -> void:
    var part := MeshInstance3D.new()
    var mesh := CylinderMesh.new()
    mesh.top_radius = 0.015
    mesh.bottom_radius = radius
    mesh.height = height
    part.mesh = mesh
    part.position = pos
    part.rotation = rot
    part.material_override = mat
    parent.add_child(part)
