extends CharacterBody3D

signal weapon_changed(weapon_name: String)
signal player_damaged(damage_taken: int, current_health: int)

const MOVE_SPEED: float = 8.2
const JUMP_SPEED: float = 5.4
const MOUSE_SENSITIVITY: float = 0.0025
const WEAPONS: Array[String] = ["PISTOL", "SHOTGUN", "ROCKET", "TOMMY", "SNIPER"]
const DAMAGE: Array[int] = [1, 4, 5, 1, 8]
const FIRE_DELAY: Array[float] = [0.20, 0.72, 0.95, 0.09, 0.85]

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var health: int = 100
var max_health: int = 100
var armor: int = 0
var max_armor: int = 100
var is_dead: bool = false
var pitch: float = 0.0
var fire_pressed: bool = false
var fire_cooldown: float = 0.0
var weapon_index: int = 0
var camera: Camera3D
var head: Node3D
var weapon_root: Node3D
var muzzle_light: OmniLight3D
var muzzle_mesh: MeshInstance3D
var weapon_audio: Array[AudioStreamPlayer] = []
var recoil_time: float = 0.0
var flash_time: float = 0.0
var reload_time: float = 0.0
var reload_duration: float = 0.55
var reload_audio: AudioStreamPlayer
var tommy_reload_audio: AudioStreamPlayer
var bob_time: float = 0.0
var base_weapon_pos := Vector3(0.38, -0.32, -0.65)
var is_scoped: bool = false
var default_fov: float = 85.0
var scoped_fov: float = 34.0

func _ready() -> void:
    add_to_group("player")
    var collision := CollisionShape3D.new()
    var capsule := CapsuleShape3D.new()
    capsule.radius = 0.42
    capsule.height = 1.8
    collision.shape = capsule
    collision.position.y = 0.9
    add_child(collision)

    head = Node3D.new()
    head.position.y = 1.55
    add_child(head)
    camera = Camera3D.new()
    camera.current = true
    camera.fov = 85.0
    head.add_child(camera)

    weapon_root = Node3D.new()
    weapon_root.position = base_weapon_pos
    camera.add_child(weapon_root)

    muzzle_light = OmniLight3D.new()
    muzzle_light.light_color = Color(1.0, 0.70, 0.22)
    muzzle_light.light_energy = 0.0
    muzzle_light.omni_range = 9.5
    muzzle_light.position = Vector3(0.0, 0.06, -0.85)
    weapon_root.add_child(muzzle_light)

    muzzle_mesh = MeshInstance3D.new()
    var f_sphere := SphereMesh.new()
    f_sphere.radius = 0.16
    f_sphere.height = 0.32
    muzzle_mesh.mesh = f_sphere
    var f_mat := StandardMaterial3D.new()
    f_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    f_mat.albedo_color = Color(1.0, 0.88, 0.38)
    muzzle_mesh.material_override = f_mat
    muzzle_mesh.position = Vector3(0.0, 0.04, -0.82)
    muzzle_mesh.visible = false
    weapon_root.add_child(muzzle_mesh)

    _build_weapon()
    var sound_paths: Array[String] = [
        "res://audio/pistol_fire.wav",
        "res://audio/shotgun_fire.wav",
        "res://audio/rocket_launch.wav",
        "res://audio/tommy_fire.wav",
        "res://audio/sniper_fire.wav"
    ]
    for sound_path in sound_paths:
        var audio := AudioStreamPlayer.new()
        if sound_path != "":
            audio.stream = load(sound_path)
        audio.volume_db = -2.0
        add_child(audio)
        weapon_audio.append(audio)
    reload_audio = AudioStreamPlayer.new()
    var mech_stream := load("res://audio/weapon_mechanical.wav")
    if mech_stream:
        reload_audio.stream = mech_stream
    reload_audio.volume_db = -2.0
    add_child(reload_audio)

    tommy_reload_audio = AudioStreamPlayer.new()
    var tommy_reload_stream := load("res://audio/tommy_reload.wav")
    if tommy_reload_stream:
        tommy_reload_audio.stream = tommy_reload_stream
    tommy_reload_audio.volume_db = -2.0
    add_child(tommy_reload_audio)
    weapon_changed.emit(WEAPONS[weapon_index])

    is_dead = false
    if not OS.has_feature("android") and not OS.has_feature("ios"):
        Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func take_player_damage(amount: int) -> void:
    if is_dead or amount <= 0:
        return
    var remaining: int = amount
    if armor > 0:
        var absorbed: int = mini(armor, int(ceil(float(remaining) * 0.6)))
        armor -= absorbed
        remaining = maxi(0, remaining - absorbed)
    health = maxi(0, health - remaining)
    player_damaged.emit(amount, health)

func heal_player(amount: int) -> bool:
    if is_dead or amount <= 0 or health >= max_health:
        return false
    health = mini(max_health, health + amount)
    player_damaged.emit(0, health)
    return true

func add_armor(amount: int) -> bool:
    if is_dead or amount <= 0 or armor >= max_armor:
        return false
    armor = mini(max_armor, armor + amount)
    player_damaged.emit(0, health)
    return true

func _input(event: InputEvent) -> void:
    if is_dead:
        return
    if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
        _look(event.relative)
    elif event is InputEventScreenDrag:
        var vp_w: float = get_viewport().get_visible_rect().size.x
        if event.position.x > vp_w * 0.28:
            _look(event.relative * 1.65)
    elif event is InputEventKey and event.pressed and not event.echo:
        if event.keycode == KEY_ESCAPE:
            Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
        elif event.keycode == KEY_1:
            select_weapon(0)
        elif event.keycode == KEY_2:
            select_weapon(1)
        elif event.keycode == KEY_3:
            select_weapon(2)
        elif event.keycode == KEY_4:
            select_weapon(3)
        elif event.keycode == KEY_5:
            select_weapon(4)
        elif event.keycode == KEY_Z or event.keycode == KEY_V or event.keycode == KEY_C:
            toggle_sniper_scope()
        elif event.keycode == KEY_R:
            reload_weapon()
    elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
        if weapon_index == 4:
            is_scoped = not is_scoped
        else:
            is_scoped = false

func _unhandled_input(event: InputEvent) -> void:
    if is_dead:
        return
    if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
        if not OS.has_feature("android") and not OS.has_feature("ios"):
            Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _look(relative: Vector2) -> void:
    var sens_mult: float = 0.42 if (is_scoped and weapon_index == 4) else 1.0
    rotate_y(-relative.x * MOUSE_SENSITIVITY * sens_mult)
    pitch = clampf(pitch - relative.y * MOUSE_SENSITIVITY * sens_mult, -1.35, 1.35)
    head.rotation.x = pitch

func _physics_process(delta: float) -> void:
    if not is_on_floor():
        velocity.y -= gravity * delta
    if not is_dead:
        if Input.is_action_just_pressed("jump") and is_on_floor():
            velocity.y = JUMP_SPEED
        var input_dir: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
        var direction: Vector3 = (transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()
        var accel: float = 16.0 if is_on_floor() else 6.5
        var decel: float = 14.0 if is_on_floor() else 2.5
        if direction.length() > 0.0:
            velocity.x = lerpf(velocity.x, direction.x * MOVE_SPEED, clampf(accel * delta, 0.0, 1.0))
            velocity.z = lerpf(velocity.z, direction.z * MOVE_SPEED, clampf(accel * delta, 0.0, 1.0))
            if is_on_floor():
                bob_time += delta * 11.5
        else:
            velocity.x = lerpf(velocity.x, 0.0, clampf(decel * delta, 0.0, 1.0))
            velocity.z = lerpf(velocity.z, 0.0, clampf(decel * delta, 0.0, 1.0))
            bob_time = move_toward(bob_time, 0.0, delta * 6.0)
        var strafe_tilt: float = -input_dir.x * (0.015 if (is_scoped and weapon_index == 4) else 0.032)
        if camera != null:
            camera.rotation.z = lerpf(camera.rotation.z, strafe_tilt, delta * 12.0)
    else:
        velocity.x = 0.0
        velocity.z = 0.0
    move_and_slide()

    var target_fov: float = scoped_fov if (is_scoped and weapon_index == 4) else default_fov
    if camera != null:
        camera.fov = lerpf(camera.fov, target_fov, delta * 14.0)
    if weapon_root != null:
        weapon_root.visible = not (is_scoped and weapon_index == 4)

    var bob_offset: Vector3 = Vector3(cos(bob_time * 0.5) * 0.015, absf(sin(bob_time)) * -0.018, 0.0) if velocity.length() > 0.4 else Vector3.ZERO
    var recoil_kick: float = 0.24 if weapon_index == 4 else (0.16 if weapon_index == 1 else (0.07 if weapon_index == 3 else 0.14))
    var recoil_back: float = 0.18 if weapon_index == 4 else (0.14 if weapon_index == 1 else (0.06 if weapon_index == 3 else 0.12))
    if reload_time > 0.0:
        reload_time = maxf(0.0, reload_time - delta)
        var cur_reload_dur: float = 1.65 if weapon_index == 3 else reload_duration
        var rt: float = sin((1.0 - reload_time / maxf(0.05, cur_reload_dur)) * PI)
        weapon_root.position = base_weapon_pos + bob_offset + Vector3(0.0, -0.14 * rt, 0.04 * rt)
        weapon_root.rotation.x = -0.52 * rt
        weapon_root.rotation.z = 0.25 * rt
    elif recoil_time > 0.0:
        recoil_time = maxf(0.0, recoil_time - delta)
        var t: float = smoothstep(0.0, 1.0, recoil_time / 0.14)
        weapon_root.position = base_weapon_pos + bob_offset + Vector3(0.0, -0.045 * t, recoil_back * t)
        weapon_root.rotation.x = recoil_kick * t
        weapon_root.rotation.z = lerpf(weapon_root.rotation.z, 0.0, delta * 18.0)
    else:
        weapon_root.position = weapon_root.position.lerp(base_weapon_pos + bob_offset, delta * 20.0)
        weapon_root.rotation.x = lerpf(weapon_root.rotation.x, 0.0, delta * 20.0)
        weapon_root.rotation.z = lerpf(weapon_root.rotation.z, 0.0, delta * 20.0)

    if flash_time > 0.0:
        flash_time = maxf(0.0, flash_time - delta)
        muzzle_light.light_energy = 5.0 * (flash_time / 0.06)
        muzzle_mesh.visible = true
        muzzle_mesh.scale = Vector3.ONE * randf_range(0.85, 1.45)
    else:
        muzzle_light.light_energy = 0.0
        muzzle_mesh.visible = false

    fire_cooldown -= delta
    if not is_dead and fire_pressed and fire_cooldown <= 0.0 and reload_time <= 0.0:
        shoot()
        fire_cooldown = FIRE_DELAY[weapon_index]

func set_fire_pressed(value: bool) -> void:
    fire_pressed = value

func reload_weapon() -> void:
    if is_dead or reload_time > 0.0:
        return
    var active_dur: float = 1.65 if weapon_index == 3 else reload_duration
    reload_time = active_dur
    fire_cooldown = maxf(fire_cooldown, active_dur)
    recoil_time = 0.0
    if weapon_index == 3 and is_instance_valid(tommy_reload_audio) and tommy_reload_audio.stream != null:
        tommy_reload_audio.stop()
        tommy_reload_audio.play()
    elif is_instance_valid(reload_audio) and reload_audio.stream != null:
        reload_audio.stop()
        reload_audio.play()
    var parent_node := get_parent()
    if parent_node != null and parent_node.has_method("_show_bottom_toast"):
        parent_node.call("_show_bottom_toast", "RELOADING " + WEAPONS[weapon_index], Color(1.0, 0.82, 0.25))

func next_weapon() -> void:
    select_weapon((weapon_index + 1) % WEAPONS.size())

func toggle_sniper_scope() -> void:
    if weapon_index != 4:
        select_weapon(4)
    is_scoped = not is_scoped

func select_weapon(index: int) -> void:
    weapon_index = clampi(index, 0, WEAPONS.size() - 1)
    if weapon_index != 4:
        is_scoped = false
    _build_weapon()
    weapon_changed.emit(WEAPONS[weapon_index])

func _build_weapon() -> void:
    for child in weapon_root.get_children():
        if child == muzzle_light or child == muzzle_mesh:
            continue
        child.queue_free()

    var dark := _material(Color(0.04, 0.05, 0.06), 0.90, 0.18)
    var metal := _material(Color(0.68, 0.74, 0.80), 0.94, 0.15)
    var steel := _material(Color(0.26, 0.30, 0.35), 0.88, 0.22)
    var gold_trim := _material(Color(0.92, 0.72, 0.22), 0.92, 0.18)
    var grip := _material(Color(0.24, 0.11, 0.05), 0.08, 0.52)
    var accent := _material(Color(0.96, 0.28, 0.04), 0.60, 0.24)
    var glow := _material(Color(1.0, 0.35, 0.04), 0.1, 0.16)
    glow.emission_enabled = true
    glow.emission = Color(1.0, 0.20, 0.02)
    glow.emission_energy_multiplier = 3.6

    var blue_glow := _material(Color(0.15, 0.88, 1.0), 0.1, 0.16)
    blue_glow.emission_enabled = true
    blue_glow.emission = Color(0.10, 0.82, 1.0)
    blue_glow.emission_energy_multiplier = 3.2

    if weapon_index == 0:
        muzzle_light.position = Vector3(0.0, 0.04, -0.62)
        muzzle_mesh.position = Vector3(0.0, 0.03, -0.58)
        _add_box(weapon_root, Vector3(0.24, 0.16, 0.50), Vector3(0.0, 0.0, 0.0), dark)
        _add_box(weapon_root, Vector3(0.21, 0.12, 0.38), Vector3(0.0, 0.11, -0.05), metal)
        _add_cylinder(weapon_root, 0.044, 0.36, Vector3(0.0, 0.03, -0.41), steel, Vector3(PI * 0.5, 0.0, 0.0))
        _add_cylinder(weapon_root, 0.052, 0.06, Vector3(0.0, 0.03, -0.56), gold_trim, Vector3(PI * 0.5, 0.0, 0.0))
        _add_box(weapon_root, Vector3(0.13, 0.26, 0.16), Vector3(0.0, -0.19, 0.12), grip)
        _add_box(weapon_root, Vector3(0.11, 0.16, 0.11), Vector3(0.0, -0.24, 0.12), steel)
        _add_box(weapon_root, Vector3(0.06, 0.04, 0.11), Vector3(0.0, -0.06, 0.10), metal)
        _add_box(weapon_root, Vector3(0.04, 0.06, 0.07), Vector3(0.0, 0.19, -0.10), accent)
        _add_box(weapon_root, Vector3(0.05, 0.05, 0.06), Vector3(0.0, 0.19, -0.35), blue_glow)
        _add_box(weapon_root, Vector3(0.25, 0.025, 0.28), Vector3(0.0, 0.04, -0.12), blue_glow)
        _add_box(weapon_root, Vector3(0.22, 0.02, 0.20), Vector3(0.0, 0.175, -0.05), gold_trim)
    elif weapon_index == 1:
        muzzle_light.position = Vector3(0.0, 0.04, -0.96)
        muzzle_mesh.position = Vector3(0.0, 0.03, -0.92)
        _add_box(weapon_root, Vector3(0.30, 0.20, 0.64), Vector3(0.0, 0.0, 0.0), dark)
        _add_box(weapon_root, Vector3(0.23, 0.13, 0.38), Vector3(0.0, 0.10, -0.10), metal)
        _add_cylinder(weapon_root, 0.058, 0.74, Vector3(-0.078, 0.02, -0.55), steel, Vector3(PI * 0.5, 0.0, 0.0))
        _add_cylinder(weapon_root, 0.058, 0.74, Vector3(0.078, 0.02, -0.55), steel, Vector3(PI * 0.5, 0.0, 0.0))
        _add_cylinder(weapon_root, 0.064, 0.05, Vector3(-0.078, 0.02, -0.88), gold_trim, Vector3(PI * 0.5, 0.0, 0.0))
        _add_cylinder(weapon_root, 0.064, 0.05, Vector3(0.078, 0.02, -0.88), gold_trim, Vector3(PI * 0.5, 0.0, 0.0))
        _add_box(weapon_root, Vector3(0.26, 0.13, 0.28), Vector3(0.0, -0.12, -0.36), grip)
        _add_box(weapon_root, Vector3(0.15, 0.26, 0.18), Vector3(0.0, -0.19, 0.12), grip)
        _add_box(weapon_root, Vector3(0.10, 0.06, 0.13), Vector3(0.0, -0.07, 0.08), metal)
        _add_box(weapon_root, Vector3(0.07, 0.06, 0.10), Vector3(0.0, 0.18, -0.28), accent)
        _add_box(weapon_root, Vector3(0.31, 0.03, 0.42), Vector3(0.0, 0.03, -0.12), accent)
        _add_cylinder(weapon_root, 0.028, 0.10, Vector3(0.16, -0.02, 0.02), glow, Vector3(0.0, 0.0, PI * 0.5))
    elif weapon_index == 3:
        muzzle_light.position = Vector3(0.0, 0.04, -0.88)
        muzzle_mesh.position = Vector3(0.0, 0.03, -0.84)
        _add_box(weapon_root, Vector3(0.25, 0.19, 0.64), Vector3(0.0, 0.0, 0.0), steel)
        _add_cylinder(weapon_root, 0.036, 0.48, Vector3(0.0, 0.03, -0.53), dark, Vector3(PI * 0.5, 0.0, 0.0))
        _add_cylinder(weapon_root, 0.046, 0.06, Vector3(0.0, 0.03, -0.76), gold_trim, Vector3(PI * 0.5, 0.0, 0.0))
        _add_cylinder(weapon_root, 0.14, 0.15, Vector3(0.0, -0.15, -0.14), steel, Vector3(0.0, 0.0, 0.0))
        _add_cylinder(weapon_root, 0.148, 0.03, Vector3(0.0, -0.15, -0.14), gold_trim, Vector3(0.0, 0.0, 0.0))
        _add_box(weapon_root, Vector3(0.12, 0.24, 0.15), Vector3(0.0, -0.18, 0.16), grip)
        _add_cylinder(weapon_root, 0.048, 0.19, Vector3(0.0, -0.11, -0.34), grip, Vector3(PI * 0.25, 0.0, 0.0))
        _add_box(weapon_root, Vector3(0.14, 0.18, 0.24), Vector3(0.0, -0.04, 0.38), grip)
        _add_box(weapon_root, Vector3(0.26, 0.03, 0.28), Vector3(0.0, 0.05, -0.05), accent)
        _add_box(weapon_root, Vector3(0.04, 0.04, 0.32), Vector3(0.13, 0.02, -0.12), glow)
    elif weapon_index == 4:
        muzzle_light.position = Vector3(0.0, 0.05, -1.36)
        muzzle_mesh.position = Vector3(0.0, 0.04, -1.30)
        _add_box(weapon_root, Vector3(0.18, 0.16, 0.88), Vector3(0.0, 0.0, 0.0), dark)
        _add_cylinder(weapon_root, 0.030, 0.80, Vector3(0.0, 0.03, -0.78), steel, Vector3(PI * 0.5, 0.0, 0.0))
        _add_cylinder(weapon_root, 0.038, 0.08, Vector3(0.0, 0.03, -1.14), gold_trim, Vector3(PI * 0.5, 0.0, 0.0))
        _add_cylinder(weapon_root, 0.056, 0.46, Vector3(0.0, 0.16, -0.10), metal, Vector3(PI * 0.5, 0.0, 0.0))
        _add_box(weapon_root, Vector3(0.10, 0.08, 0.06), Vector3(0.0, 0.10, -0.24), steel)
        _add_box(weapon_root, Vector3(0.10, 0.08, 0.06), Vector3(0.0, 0.10, 0.04), steel)
        _add_box(weapon_root, Vector3(0.12, 0.22, 0.14), Vector3(0.0, -0.16, 0.14), grip)
        _add_box(weapon_root, Vector3(0.14, 0.18, 0.34), Vector3(0.0, -0.05, 0.54), grip)
        _add_box(weapon_root, Vector3(0.20, 0.03, 0.48), Vector3(0.0, 0.05, -0.18), blue_glow)
    else:
        muzzle_light.position = Vector3(0.0, 0.04, -1.12)
        muzzle_mesh.position = Vector3(0.0, 0.03, -1.06)
        _add_box(weapon_root, Vector3(0.36, 0.30, 0.82), Vector3(0.0, 0.0, 0.0), dark)
        _add_cylinder(weapon_root, 0.145, 0.62, Vector3(0.0, 0.02, -0.56), steel, Vector3(PI * 0.5, 0.0, 0.0))
        _add_cylinder(weapon_root, 0.11, 0.16, Vector3(0.0, 0.02, -0.92), metal, Vector3(PI * 0.5, 0.0, 0.0))
        _add_cylinder(weapon_root, 0.06, 0.12, Vector3(0.0, 0.02, -1.02), accent, Vector3(PI * 0.5, 0.0, 0.0))
        _add_box(weapon_root, Vector3(0.44, 0.07, 0.62), Vector3(0.0, 0.19, -0.08), metal)
        _add_box(weapon_root, Vector3(0.14, 0.11, 0.26), Vector3(0.0, 0.26, -0.20), accent)
        _add_box(weapon_root, Vector3(0.17, 0.30, 0.20), Vector3(0.0, -0.21, 0.12), grip)
        _add_sphere(weapon_root, Vector3(0.20, 0.10, -0.05), Vector3(0.06, 0.06, 0.06), glow)
        _add_box(weapon_root, Vector3(0.06, 0.05, 0.52), Vector3(-0.23, 0.04, -0.32), metal)
        _add_cylinder(weapon_root, 0.055, 0.32, Vector3(-0.18, 0.25, -0.15), steel, Vector3(PI * 0.5, 0.0, 0.0))
        _add_box(weapon_root, Vector3(0.08, 0.08, 0.06), Vector3(-0.18, 0.25, -0.32), blue_glow)
        _add_box(weapon_root, Vector3(0.46, 0.03, 0.14), Vector3(0.0, 0.02, -0.78), gold_trim)

func _material(color: Color, metal: float = 0.5, rough: float = 0.35, clearcoat: float = 0.35) -> StandardMaterial3D:
    var mat := StandardMaterial3D.new()
    mat.albedo_color = color
    mat.metallic = metal
    mat.roughness = rough
    mat.clearcoat = clearcoat
    mat.clearcoat_roughness = maxf(0.08, rough * 0.5)
    return mat

func _add_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> void:
    var part := MeshInstance3D.new()
    var mesh := BoxMesh.new()
    mesh.size = size
    part.mesh = mesh
    part.position = pos
    part.material_override = mat
    parent.add_child(part)

func _add_cylinder(parent: Node3D, radius: float, height: float, pos: Vector3, mat: Material, rot: Vector3) -> void:
    var part := MeshInstance3D.new()
    var mesh := CylinderMesh.new()
    mesh.top_radius = radius
    mesh.bottom_radius = radius
    mesh.height = height
    mesh.radial_segments = 16
    part.mesh = mesh
    part.position = pos
    part.rotation = rot
    part.material_override = mat
    parent.add_child(part)

func _add_sphere(parent: Node3D, pos: Vector3, scale_value: Vector3, mat: Material) -> void:
    var part := MeshInstance3D.new()
    var mesh := SphereMesh.new()
    mesh.radial_segments = 12
    mesh.rings = 8
    part.mesh = mesh
    part.position = pos
    part.scale = scale_value
    part.material_override = mat
    parent.add_child(part)

func shoot() -> void:
    if camera == null or is_dead:
        return
    if weapon_index < weapon_audio.size():
        var audio: AudioStreamPlayer = weapon_audio[weapon_index]
        if audio.stream != null:
            audio.stop()
            audio.pitch_scale = randf_range(0.94, 1.06)
            audio.play()
    recoil_time = 0.14
    flash_time = 0.06
    var origin: Vector3 = camera.global_position
    var target: Vector3 = origin + (-camera.global_transform.basis.z * 100.0)
    var query := PhysicsRayQueryParameters3D.create(origin, target)
    query.exclude = [self]
    var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
    if hit.is_empty():
        return
    var hit_pos: Vector3 = hit.get("position", Vector3.ZERO) as Vector3
    var hit_normal: Vector3 = hit.get("normal", Vector3.UP) as Vector3
    var collider_node := hit.get("collider") as Node
    _spawn_impact_sparks(hit_pos, hit_normal)
    if collider_node != null and collider_node.is_in_group("enemies"):
        collider_node.call("take_damage", DAMAGE[weapon_index])

func _spawn_impact_sparks(pos: Vector3, normal: Vector3) -> void:
    var burst := CPUParticles3D.new()
    burst.position = pos + normal * 0.05
    burst.amount = 14
    burst.lifetime = 0.30
    burst.one_shot = true
    burst.explosiveness = 0.95
    burst.direction = normal
    burst.spread = 55.0
    burst.initial_velocity_min = 2.8
    burst.initial_velocity_max = 6.8
    burst.gravity = Vector3(0.0, -12.0, 0.0)
    burst.color = Color(1.0, 0.72, 0.25, 1.0)
    var mesh := QuadMesh.new()
    mesh.size = Vector2(0.08, 0.08)
    var pmat := StandardMaterial3D.new()
    pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    pmat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
    pmat.vertex_color_use_as_albedo = true
    mesh.material = pmat
    burst.mesh = mesh
    get_tree().current_scene.add_child(burst)
    burst.emitting = true
    var tree := get_tree()
    if tree != null:
        tree.create_timer(0.45).timeout.connect(func():
            if is_instance_valid(burst):
                burst.queue_free()
        )
