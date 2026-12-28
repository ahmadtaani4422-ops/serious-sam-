extends Node3D

const PLAYER_SCRIPT = preload("res://scripts/player.gd")
const ENEMY_SCRIPT = preload("res://scripts/enemy.gd")

var player: CharacterBody3D
var score: int = 0
var wave: int = 1
var player_health: int = 100
var is_game_over: bool = false

var score_label: Label
var health_label: Label
var wave_label: Label
var weapon_label: Label
var game_over_panel: Panel
var spawn_timer: Timer
var wind_player: AudioStreamPlayer
var dust_particles: CPUParticles3D
var ember_particles: CPUParticles3D
var oasis_mist_particles: CPUParticles3D
var hit_vignette: ColorRect
var hit_flash_alpha: float = 0.0
var settings_panel: Panel
var is_paused_menu: bool = false
var is_main_menu: bool = true
var selected_map_index: int = 0
var main_menu_layer: CanvasLayer
var map_select_panel: Panel
var hud_layer_ref: CanvasLayer
var joy_base: Panel
var joy_knob: Panel
var joy_active_touch_idx: int = -1
var joy_mouse_dragging: bool = false
var joy_center: Vector2 = Vector2.ZERO
var joy_radius: float = 68.0
var joy_vector: Vector2 = Vector2.ZERO
var sun_light: DirectionalLight3D
var sound_muted: bool = false
var armor_label: Label
var player_armor: int = 0
var pickup_audio: AudioStreamPlayer
var bottom_toast_label: Label
var toast_timer: float = 0.0
var scope_overlay: Control
var pickup_nodes: Array[Node3D] = []
var pickup_time: float = 0.0

var sand_tex: ImageTexture
var sand_normal_tex: ImageTexture
var sand_height_tex: ImageTexture
var stone_tex: ImageTexture
var stone_normal_tex: ImageTexture
var stone_height_tex: ImageTexture
var gold_tex: ImageTexture
var gold_normal_tex: ImageTexture
var sand_ao_tex: ImageTexture
var sand_rough_tex: ImageTexture
var stone_ao_tex: ImageTexture
var stone_rough_tex: ImageTexture
var gold_rough_tex: ImageTexture
var cloth_banners: Array[Dictionary] = []
var cloth_time: float = 0.0

var shared_pillar_mat: StandardMaterial3D
var shared_trim_mat: StandardMaterial3D
var shared_gold_mat: StandardMaterial3D
var shared_rock_mat: StandardMaterial3D
var shared_dune_mat: StandardMaterial3D
var shared_cactus_mat: StandardMaterial3D
var shared_stem_mat: StandardMaterial3D
var shared_crystal_mat: StandardMaterial3D
var shared_relief_mat: StandardMaterial3D
var shared_water_mat: StandardMaterial3D
var shared_palm_mat: StandardMaterial3D

var shared_rock_mesh: SphereMesh
var shared_dune_mesh: SphereMesh

func _ready() -> void:
    randomize()
    _generate_textures()
    _init_shared_assets()
    _setup_input()
    _make_environment()
    _make_arena()
    _start_ambience()
    _make_player()
    _make_hud()
    _spawn_pickups()
    _make_main_menu()

    spawn_timer = Timer.new()
    spawn_timer.wait_time = 2.2
    spawn_timer.timeout.connect(_spawn_enemy)
    add_child(spawn_timer)
    _set_main_menu_active(true)

func _process(delta: float) -> void:
    _update_cloth_simulation(delta)
    if is_instance_valid(player) and is_instance_valid(dust_particles):
        dust_particles.global_position = player.global_position + Vector3(0.0, 3.2, 0.0)
    if is_instance_valid(player) and is_instance_valid(ember_particles):
        ember_particles.global_position = Vector3(0.0, 1.4, -40.5)
    if hit_flash_alpha > 0.0:
        hit_flash_alpha = maxf(0.0, hit_flash_alpha - delta * 2.4)
        if is_instance_valid(hit_vignette):
            hit_vignette.color = Color(0.85, 0.05, 0.05, hit_flash_alpha * 0.42)
    if toast_timer > 0.0:
        toast_timer = maxf(0.0, toast_timer - delta)
        if is_instance_valid(bottom_toast_label):
            var alpha: float = clampf(toast_timer / 0.45, 0.0, 1.0)
            var c: Color = bottom_toast_label.get_theme_color("font_color")
            bottom_toast_label.add_theme_color_override("font_color", Color(c.r, c.g, c.b, alpha))
            if toast_timer <= 0.0:
                bottom_toast_label.text = ""
    if is_instance_valid(scope_overlay) and is_instance_valid(player):
        var w_idx_raw: Variant = player.get("weapon_index")
        var sc_raw: Variant = player.get("is_scoped")
        var w_idx: int = int(w_idx_raw) if w_idx_raw != null else 0
        var sc: bool = bool(sc_raw) if sc_raw != null else false
        scope_overlay.visible = (w_idx == 4 and sc and not is_paused_menu and not is_game_over)
    if pickup_nodes.size() > 0:
        pickup_time += delta
        for i in range(pickup_nodes.size() - 1, -1, -1):
            var p_node: Node3D = pickup_nodes[i]
            if not is_instance_valid(p_node):
                pickup_nodes.remove_at(i)
                continue
            p_node.rotation.y = pickup_time * 1.65 + float(i) * 0.7
            var vis: Node = p_node.get_node_or_null("PickupVisual")
            if vis != null and vis is Node3D:
                (vis as Node3D).position.y = 0.14 * sin(pickup_time * 3.0 + float(i))

func _generate_textures() -> void:
    var size: int = 1024
    var sand_noise := FastNoiseLite.new()
    sand_noise.seed = 101
    sand_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
    sand_noise.frequency = 0.045
    sand_noise.fractal_octaves = 3

    var sand_heights := PackedFloat32Array()
    sand_heights.resize(size * size)
    var sand_img := Image.create(size, size, false, Image.FORMAT_RGB8)

    for y in range(size):
        var fy: float = float(y)
        for x in range(size):
            var fx: float = float(x)
            var n: float = sand_noise.get_noise_2d(fx, fy)
            var ripple: float = sin(fy * 0.36 + n * 4.5) * 0.14
            var h: float = clampf(0.5 + n * 0.24 + ripple, 0.0, 1.0)
            sand_heights[y * size + x] = h
            sand_img.set_pixel(x, y, Color(
                clampf(0.62 + h * 0.25, 0.0, 1.0),
                clampf(0.42 + h * 0.20, 0.0, 1.0),
                clampf(0.22 + h * 0.12, 0.0, 1.0)
            ))
    sand_img.generate_mipmaps()
    sand_tex = ImageTexture.create_from_image(sand_img)
    sand_normal_tex = _heights_to_normal_map(sand_heights, size, 3.0)
    var sand_h_img := Image.create(size, size, false, Image.FORMAT_L8)
    for y in range(size):
        for x in range(size):
            var hv: float = clampf(sand_heights[y * size + x], 0.0, 1.0)
            sand_h_img.set_pixel(x, y, Color(hv, hv, hv))
    sand_h_img.generate_mipmaps()
    sand_height_tex = ImageTexture.create_from_image(sand_h_img)
    var sand_ao_img := Image.create(size, size, false, Image.FORMAT_L8)
    var sand_r_img := Image.create(size, size, false, Image.FORMAT_L8)
    for y in range(size):
        for x in range(size):
            var hv: float = clampf(sand_heights[y * size + x], 0.0, 1.0)
            var ao_v: float = clampf(0.45 + hv * 0.55, 0.0, 1.0)
            var r_v: float = clampf(0.96 - hv * 0.16, 0.65, 1.0)
            sand_ao_img.set_pixel(x, y, Color(ao_v, ao_v, ao_v))
            sand_r_img.set_pixel(x, y, Color(r_v, r_v, r_v))
    sand_ao_img.generate_mipmaps()
    sand_ao_tex = ImageTexture.create_from_image(sand_ao_img)
    sand_r_img.generate_mipmaps()
    sand_rough_tex = ImageTexture.create_from_image(sand_r_img)

    var stone_noise := FastNoiseLite.new()
    stone_noise.seed = 303
    stone_noise.noise_type = FastNoiseLite.TYPE_CELLULAR
    stone_noise.frequency = 0.055
    stone_noise.fractal_octaves = 3

    var detail_noise := FastNoiseLite.new()
    detail_noise.seed = 404
    detail_noise.noise_type = FastNoiseLite.TYPE_PERLIN
    detail_noise.frequency = 0.09
    detail_noise.fractal_octaves = 2

    var stone_heights := PackedFloat32Array()
    stone_heights.resize(size * size)
    var stone_img := Image.create(size, size, false, Image.FORMAT_RGB8)

    for y in range(size):
        var fy: float = float(y)
        for x in range(size):
            var fx: float = float(x)
            var n1: float = stone_noise.get_noise_2d(fx, fy)
            var n2: float = detail_noise.get_noise_2d(fx, fy)
            var strata: float = sin(fy * 0.18 + n2 * 2.2) * 0.09
            var h: float = clampf(0.5 + n1 * 0.26 + n2 * 0.14 + strata, 0.0, 1.0)
            stone_heights[y * size + x] = h
            stone_img.set_pixel(x, y, Color(
                clampf(0.40 + h * 0.28, 0.0, 1.0),
                clampf(0.25 + h * 0.19, 0.0, 1.0),
                clampf(0.15 + h * 0.12, 0.0, 1.0)
            ))
    stone_img.generate_mipmaps()
    stone_tex = ImageTexture.create_from_image(stone_img)
    stone_normal_tex = _heights_to_normal_map(stone_heights, size, 4.2)
    var stone_h_img := Image.create(size, size, false, Image.FORMAT_L8)
    for y in range(size):
        for x in range(size):
            var hv: float = clampf(stone_heights[y * size + x], 0.0, 1.0)
            stone_h_img.set_pixel(x, y, Color(hv, hv, hv))
    stone_h_img.generate_mipmaps()
    stone_height_tex = ImageTexture.create_from_image(stone_h_img)
    var stone_ao_img := Image.create(size, size, false, Image.FORMAT_L8)
    var stone_r_img := Image.create(size, size, false, Image.FORMAT_L8)
    for y in range(size):
        for x in range(size):
            var hv: float = clampf(stone_heights[y * size + x], 0.0, 1.0)
            var ao_v: float = clampf(0.32 + hv * 0.68, 0.0, 1.0)
            var r_v: float = clampf(0.92 - hv * 0.28, 0.48, 1.0)
            stone_ao_img.set_pixel(x, y, Color(ao_v, ao_v, ao_v))
            stone_r_img.set_pixel(x, y, Color(r_v, r_v, r_v))
    stone_ao_img.generate_mipmaps()
    stone_ao_tex = ImageTexture.create_from_image(stone_ao_img)
    stone_r_img.generate_mipmaps()
    stone_rough_tex = ImageTexture.create_from_image(stone_r_img)

    var gold_img := Image.create(128, 128, false, Image.FORMAT_RGB8)
    for y in range(128):
        var fy: float = float(y)
        for x in range(128):
            var fx: float = float(x)
            var pat: float = 0.5 + 0.22 * sin(fx * 0.35) * cos(fy * 0.35)
            gold_img.set_pixel(x, y, Color(0.75 + pat * 0.18, 0.52 + pat * 0.15, 0.16 + pat * 0.08))
    gold_img.generate_mipmaps()
    gold_tex = ImageTexture.create_from_image(gold_img)
    var gold_heights := PackedFloat32Array()
    gold_heights.resize(128 * 128)
    for y in range(128):
        var fy: float = float(y)
        for x in range(128):
            var fx: float = float(x)
            gold_heights[y * 128 + x] = clampf(0.5 + 0.35 * sin(fx * 0.35) * cos(fy * 0.35), 0.0, 1.0)
    gold_normal_tex = _heights_to_normal_map(gold_heights, 128, 3.2)
    var gold_r_img := Image.create(128, 128, false, Image.FORMAT_L8)
    for y in range(128):
        for x in range(128):
            var hv: float = clampf(gold_heights[y * 128 + x], 0.0, 1.0)
            var r_v: float = clampf(0.36 - hv * 0.20, 0.12, 0.45)
            gold_r_img.set_pixel(x, y, Color(r_v, r_v, r_v))
    gold_r_img.generate_mipmaps()
    gold_rough_tex = ImageTexture.create_from_image(gold_r_img)

func _heights_to_normal_map(heights: PackedFloat32Array, size: int, strength: float) -> ImageTexture:
    var norm_img := Image.create(size, size, false, Image.FORMAT_RGB8)
    for y in range(size):
        var ym1: int = (y - 1 + size) % size
        var yp1: int = (y + 1) % size
        for x in range(size):
            var xm1: int = (x - 1 + size) % size
            var xp1: int = (x + 1) % size
            var hL: float = heights[y * size + xm1]
            var hR: float = heights[y * size + xp1]
            var hU: float = heights[ym1 * size + x]
            var hD: float = heights[yp1 * size + x]
            var n := Vector3((hL - hR) * strength, (hU - hD) * strength, 1.0).normalized()
            norm_img.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
    norm_img.generate_mipmaps()
    return ImageTexture.create_from_image(norm_img)

func _init_shared_assets() -> void:
    shared_pillar_mat = StandardMaterial3D.new()
    shared_pillar_mat.albedo_texture = stone_tex
    shared_pillar_mat.normal_enabled = true
    shared_pillar_mat.normal_texture = stone_normal_tex
    shared_pillar_mat.normal_scale = 2.0
    shared_pillar_mat.heightmap_enabled = true
    shared_pillar_mat.heightmap_texture = stone_height_tex
    shared_pillar_mat.heightmap_scale = 3.2
    shared_pillar_mat.heightmap_deep_parallax = true
    shared_pillar_mat.heightmap_min_layers = 8
    shared_pillar_mat.heightmap_max_layers = 24
    shared_pillar_mat.albedo_color = Color(0.98, 0.90, 0.80)
    shared_pillar_mat.uv1_scale = Vector3(2.0, 4.0, 1.0)
    shared_pillar_mat.roughness = 1.0
    shared_pillar_mat.roughness_texture = stone_rough_tex
    shared_pillar_mat.ao_enabled = true
    shared_pillar_mat.ao_texture = stone_ao_tex
    shared_pillar_mat.ao_light_affect = 0.72
    shared_pillar_mat.metallic_specular = 0.52

    shared_trim_mat = StandardMaterial3D.new()
    shared_trim_mat.albedo_texture = stone_tex
    shared_trim_mat.normal_enabled = true
    shared_trim_mat.normal_texture = stone_normal_tex
    shared_trim_mat.normal_scale = 1.85
    shared_trim_mat.heightmap_enabled = true
    shared_trim_mat.heightmap_texture = stone_height_tex
    shared_trim_mat.heightmap_scale = 2.6
    shared_trim_mat.heightmap_deep_parallax = true
    shared_trim_mat.heightmap_min_layers = 6
    shared_trim_mat.heightmap_max_layers = 18
    shared_trim_mat.albedo_color = Color(0.80, 0.66, 0.52)
    shared_trim_mat.roughness = 1.0
    shared_trim_mat.roughness_texture = stone_rough_tex
    shared_trim_mat.ao_enabled = true
    shared_trim_mat.ao_texture = stone_ao_tex
    shared_trim_mat.ao_light_affect = 0.76
    shared_trim_mat.metallic_specular = 0.50

    shared_gold_mat = StandardMaterial3D.new()
    shared_gold_mat.albedo_texture = gold_tex
    shared_gold_mat.normal_enabled = true
    shared_gold_mat.normal_texture = gold_normal_tex
    shared_gold_mat.normal_scale = 1.65
    shared_gold_mat.metallic = 0.92
    shared_gold_mat.roughness = 1.0
    shared_gold_mat.roughness_texture = gold_rough_tex
    shared_gold_mat.metallic_specular = 0.85
    shared_gold_mat.rim_enabled = true
    shared_gold_mat.rim = 0.35
    shared_gold_mat.rim_tint = 0.85

    shared_rock_mat = StandardMaterial3D.new()
    shared_rock_mat.albedo_texture = stone_tex
    shared_rock_mat.normal_enabled = true
    shared_rock_mat.normal_texture = stone_normal_tex
    shared_rock_mat.normal_scale = 2.15
    shared_rock_mat.heightmap_enabled = true
    shared_rock_mat.heightmap_texture = stone_height_tex
    shared_rock_mat.heightmap_scale = 3.5
    shared_rock_mat.heightmap_deep_parallax = true
    shared_rock_mat.heightmap_min_layers = 6
    shared_rock_mat.heightmap_max_layers = 18
    shared_rock_mat.albedo_color = Color(0.86, 0.78, 0.68)
    shared_rock_mat.roughness = 1.0
    shared_rock_mat.roughness_texture = stone_rough_tex
    shared_rock_mat.ao_enabled = true
    shared_rock_mat.ao_texture = stone_ao_tex
    shared_rock_mat.ao_light_affect = 0.80
    shared_rock_mat.metallic_specular = 0.44

    shared_dune_mat = StandardMaterial3D.new()
    shared_dune_mat.albedo_texture = sand_tex
    shared_dune_mat.normal_enabled = true
    shared_dune_mat.normal_texture = sand_normal_tex
    shared_dune_mat.normal_scale = 1.75
    shared_dune_mat.heightmap_enabled = true
    shared_dune_mat.heightmap_texture = sand_height_tex
    shared_dune_mat.heightmap_scale = 2.4
    shared_dune_mat.heightmap_deep_parallax = true
    shared_dune_mat.heightmap_min_layers = 6
    shared_dune_mat.heightmap_max_layers = 16
    shared_dune_mat.albedo_color = Color(0.96, 0.90, 0.80)
    shared_dune_mat.uv1_scale = Vector3(5.0, 5.0, 1.0)
    shared_dune_mat.roughness = 1.0
    shared_dune_mat.roughness_texture = sand_rough_tex
    shared_dune_mat.ao_enabled = true
    shared_dune_mat.ao_texture = sand_ao_tex
    shared_dune_mat.ao_light_affect = 0.65
    shared_dune_mat.metallic_specular = 0.42

    shared_cactus_mat = StandardMaterial3D.new()
    shared_cactus_mat.albedo_color = Color(0.20, 0.42, 0.16)
    shared_cactus_mat.roughness = 0.72
    shared_cactus_mat.subsurf_scatter_enabled = true
    shared_cactus_mat.subsurf_scatter_strength = 0.48
    shared_cactus_mat.subsurf_scatter_skin_mode = false

    shared_stem_mat = StandardMaterial3D.new()
    shared_stem_mat.albedo_color = Color(0.30, 0.27, 0.14)
    shared_stem_mat.roughness = 0.88

    shared_crystal_mat = StandardMaterial3D.new()
    shared_crystal_mat.albedo_color = Color(0.15, 0.88, 1.0)
    shared_crystal_mat.emission_enabled = true
    shared_crystal_mat.emission = Color(0.10, 0.80, 1.0)
    shared_crystal_mat.emission_energy_multiplier = 2.8
    shared_crystal_mat.roughness = 0.14

    shared_relief_mat = StandardMaterial3D.new()
    shared_relief_mat.albedo_texture = stone_tex
    shared_relief_mat.normal_enabled = true
    shared_relief_mat.normal_texture = stone_normal_tex
    shared_relief_mat.normal_scale = 2.9
    shared_relief_mat.heightmap_enabled = true
    shared_relief_mat.heightmap_texture = stone_height_tex
    shared_relief_mat.heightmap_scale = 4.6
    shared_relief_mat.heightmap_deep_parallax = true
    shared_relief_mat.heightmap_min_layers = 10
    shared_relief_mat.heightmap_max_layers = 28
    shared_relief_mat.albedo_color = Color(0.92, 0.76, 0.56)
    shared_relief_mat.roughness = 1.0
    shared_relief_mat.roughness_texture = stone_rough_tex
    shared_relief_mat.ao_enabled = true
    shared_relief_mat.ao_texture = stone_ao_tex
    shared_relief_mat.ao_light_affect = 0.85
    shared_relief_mat.metallic = 0.08
    shared_relief_mat.metallic_specular = 0.58

    shared_water_mat = StandardMaterial3D.new()
    shared_water_mat.albedo_color = Color(0.06, 0.54, 0.68, 0.76)
    shared_water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    shared_water_mat.roughness = 0.09
    shared_water_mat.metallic = 0.25
    shared_water_mat.clearcoat_enabled = true
    shared_water_mat.clearcoat = 0.85
    shared_water_mat.clearcoat_roughness = 0.08
    shared_water_mat.emission_enabled = true
    shared_water_mat.emission = Color(0.02, 0.24, 0.34)
    shared_water_mat.emission_energy_multiplier = 0.45

    shared_palm_mat = StandardMaterial3D.new()
    shared_palm_mat.albedo_color = Color(0.15, 0.48, 0.13)
    shared_palm_mat.roughness = 0.62
    shared_palm_mat.subsurf_scatter_enabled = true
    shared_palm_mat.subsurf_scatter_strength = 0.58
    shared_palm_mat.subsurf_scatter_skin_mode = false

    var ember_mat := StandardMaterial3D.new()
    ember_mat.albedo_color = Color(1.0, 0.48, 0.08)
    ember_mat.emission_enabled = true
    ember_mat.emission = Color(1.0, 0.36, 0.04)
    ember_mat.emission_energy_multiplier = 4.2
    ember_mat.roughness = 0.25

    shared_rock_mesh = SphereMesh.new()
    shared_rock_mesh.radial_segments = 8
    shared_rock_mesh.rings = 5

    shared_dune_mesh = SphereMesh.new()
    shared_dune_mesh.radial_segments = 22
    shared_dune_mesh.rings = 12

func _setup_input() -> void:
    var actions: Array[String] = ["move_forward", "move_back", "move_left", "move_right", "jump"]
    for action in actions:
        if not InputMap.has_action(action):
            InputMap.add_action(action)
    _add_key("move_forward", KEY_W)
    _add_key("move_forward", KEY_UP)
    _add_key("move_back", KEY_S)
    _add_key("move_back", KEY_DOWN)
    _add_key("move_left", KEY_A)
    _add_key("move_left", KEY_LEFT)
    _add_key("move_right", KEY_D)
    _add_key("move_right", KEY_RIGHT)
    _add_key("jump", KEY_SPACE)

func _add_key(action: String, key: Key) -> void:
    var event := InputEventKey.new()
    event.keycode = key
    InputMap.action_add_event(action, event)


func _create_cloth_banner(parent: Node3D, banner_size: Vector2, segs_x: int, segs_y: int, local_pos: Vector3, mat: Material, phase: float) -> void:
    var st := SurfaceTool.new()
    st.begin(Mesh.PRIMITIVE_TRIANGLES)
    var w: float = banner_size.x
    var h: float = banner_size.y
    for iy in range(segs_y):
        var v0: float = float(iy) / float(segs_y)
        var v1: float = float(iy + 1) / float(segs_y)
        var y0: float = -v0 * h
        var y1: float = -v1 * h
        for ix in range(segs_x):
            var u0: float = float(ix) / float(segs_x)
            var u1: float = float(ix + 1) / float(segs_x)
            var x0: float = (u0 - 0.5) * w
            var x1: float = (u1 - 0.5) * w
            var p00 := Vector3(x0, y0, 0.0)
            var p10 := Vector3(x1, y0, 0.0)
            var p01 := Vector3(x0, y1, 0.0)
            var p11 := Vector3(x1, y1, 0.0)
            # Front face
            st.set_uv(Vector2(u0, v0)); st.add_vertex(p00)
            st.set_uv(Vector2(u1, v0)); st.add_vertex(p10)
            st.set_uv(Vector2(u0, v1)); st.add_vertex(p01)
            st.set_uv(Vector2(u1, v0)); st.add_vertex(p10)
            st.set_uv(Vector2(u1, v1)); st.add_vertex(p11)
            st.set_uv(Vector2(u0, v1)); st.add_vertex(p01)
            # Back face
            st.set_uv(Vector2(u1, v0)); st.add_vertex(p10)
            st.set_uv(Vector2(u0, v0)); st.add_vertex(p00)
            st.set_uv(Vector2(u0, v1)); st.add_vertex(p01)
            st.set_uv(Vector2(u1, v1)); st.add_vertex(p11)
            st.set_uv(Vector2(u1, v0)); st.add_vertex(p10)
            st.set_uv(Vector2(u0, v1)); st.add_vertex(p01)
    st.generate_normals()
    var mesh := st.commit()
    var inst := MeshInstance3D.new()
    inst.mesh = mesh
    inst.position = local_pos
    inst.material_override = mat
    parent.add_child(inst)

    var base_verts := PackedVector3Array()
    var mdt := MeshDataTool.new()
    if mdt.create_from_surface(mesh, 0) == OK:
        for i in range(mdt.get_vertex_count()):
            base_verts.append(mdt.get_vertex(i))
    cloth_banners.append({
        "mesh": mesh,
        "base": base_verts,
        "height": h,
        "phase": phase,
        "wind_amp": randf_range(0.32, 0.58),
        "freq": randf_range(2.6, 3.6)
    })

func _update_cloth_simulation(delta: float) -> void:
    if cloth_banners.is_empty():
        return
    cloth_time += delta
    for entry in cloth_banners:
        var mesh: ArrayMesh = entry["mesh"]
        var base: PackedVector3Array = entry["base"]
        if base.is_empty():
            continue
        var h: float = entry["height"]
        var phase: float = entry["phase"]
        var amp: float = entry["wind_amp"]
        var freq: float = entry["freq"]
        var arrays := mesh.surface_get_arrays(0)
        var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
        for i in range(verts.size()):
            var bv: Vector3 = base[i]
            var pin_t: float = clampf(-bv.y / maxf(0.01, h), 0.0, 1.0)
            var weight: float = pin_t * pin_t
            var wave_z: float = sin(cloth_time * freq + phase - pin_t * 4.2 + bv.x * 0.8) * amp * weight
            var flutter_x: float = cos(cloth_time * (freq * 0.72) + phase - pin_t * 3.1) * (amp * 0.22) * weight
            verts[i] = Vector3(bv.x + flutter_x, bv.y, bv.z + wave_z)
        var st := SurfaceTool.new()
        st.create_from(mesh, 0)
        var new_arrays := arrays.duplicate()
        new_arrays[Mesh.ARRAY_VERTEX] = verts
        mesh.clear_surfaces()
        mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, new_arrays)
        st.clear()
        var recompute := SurfaceTool.new()
        recompute.begin(Mesh.PRIMITIVE_TRIANGLES)
        var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
        for i in range(0, verts.size(), 3):
            for k in range(3):
                var idx: int = i + k
                if idx < uvs.size():
                    recompute.set_uv(uvs[idx])
                recompute.add_vertex(verts[idx])
        recompute.generate_normals()
        var temp_mesh := recompute.commit()
        var temp_arrays := temp_mesh.surface_get_arrays(0)
        mesh.clear_surfaces()
        mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, temp_arrays)

func _make_environment() -> void:
    var env_node := WorldEnvironment.new()
    var env := Environment.new()
    env.background_mode = Environment.BG_SKY
    var sky := Sky.new()
    var sky_mat := ProceduralSkyMaterial.new()
    sky_mat.sky_top_color = Color(0.18, 0.22, 0.46)
    sky_mat.sky_horizon_color = Color(1.0, 0.58, 0.22)
    sky_mat.ground_bottom_color = Color(0.28, 0.14, 0.07)
    sky_mat.ground_horizon_color = Color(0.98, 0.54, 0.20)
    sky_mat.sun_angle_max = 48.0
    sky_mat.sun_curve = 0.04
    sky.sky_material = sky_mat
    env.sky = sky

    env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
    env.ambient_light_sky_contribution = 0.85
    env.ambient_light_color = Color(1.0, 0.72, 0.44)
    env.ambient_light_energy = 1.18

    env.tonemap_mode = Environment.TONE_MAPPER_ACES
    env.tonemap_exposure = 1.12
    env.tonemap_white = 1.18

    env.glow_enabled = true
    env.glow_intensity = 0.85
    env.glow_bloom = 0.20
    env.glow_hdr_threshold = 0.98

    env.fog_enabled = true
    env.fog_light_color = Color(1.0, 0.62, 0.28)
    env.fog_light_energy = 1.25
    env.fog_sun_scatter = 0.72
    env.fog_density = 0.0044
    env.fog_aerial_perspective = 0.82

    env.volumetric_fog_enabled = true
    env.volumetric_fog_density = 0.012
    env.volumetric_fog_albedo = Color(1.0, 0.72, 0.42)
    env.volumetric_fog_emission = Color(0.95, 0.48, 0.16)
    env.volumetric_fog_emission_energy = 0.18
    env.volumetric_fog_anisotropy = 0.68
    env.volumetric_fog_length = 95.0
    env.volumetric_fog_detail_spread = 2.0
    env.volumetric_fog_ambient_inject = 0.45
    env.volumetric_fog_sky_affect = 0.35

    env.adjustment_enabled = true
    env.adjustment_contrast = 1.20
    env.adjustment_saturation = 1.32
    env_node.environment = env
    add_child(env_node)

    var sun := DirectionalLight3D.new()
    sun_light = sun
    sun.rotation_degrees = Vector3(-12.5, -52.0, 0.0)
    sun.light_color = Color(1.0, 0.66, 0.30)
    sun.light_energy = 2.15
    sun.shadow_enabled = true
    sun.shadow_bias = 0.02
    sun.shadow_normal_bias = 1.4
    sun.shadow_opacity = 0.88
    sun.shadow_blur = 4.2
    sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
    sun.directional_shadow_blend_splits = true
    sun.directional_shadow_fade_start = 0.72
    sun.directional_shadow_max_distance = 165.0
    add_child(sun)

    var bounce := DirectionalLight3D.new()
    bounce.rotation_degrees = Vector3(52.0, 130.0, 0.0)
    bounce.light_color = Color(1.0, 0.50, 0.22)
    bounce.light_energy = 0.62
    bounce.shadow_enabled = false
    add_child(bounce)

    var rim := DirectionalLight3D.new()
    rim.rotation_degrees = Vector3(-18.0, 128.0, 0.0)
    rim.light_color = Color(0.58, 0.48, 0.86)
    rim.light_energy = 0.42
    rim.shadow_enabled = false
    add_child(rim)

    dust_particles = CPUParticles3D.new()
    dust_particles.amount = 85
    dust_particles.lifetime = 4.5
    dust_particles.preprocess = 1.5
    dust_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
    dust_particles.emission_box_extents = Vector3(24.0, 4.0, 24.0)
    dust_particles.direction = Vector3(1.0, 0.15, 0.35)
    dust_particles.spread = 24.0
    dust_particles.initial_velocity_min = 0.9
    dust_particles.initial_velocity_max = 2.2
    dust_particles.gravity = Vector3(0.0, -0.04, 0.0)
    dust_particles.scale_amount_min = 0.5
    dust_particles.scale_amount_max = 1.3
    dust_particles.color = Color(0.96, 0.84, 0.62, 0.30)
    var pmesh := QuadMesh.new()
    pmesh.size = Vector2(0.08, 0.08)
    var pm_mat := StandardMaterial3D.new()
    pm_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    pm_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    pm_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
    pm_mat.vertex_color_use_as_albedo = true
    pmesh.material = pm_mat
    dust_particles.mesh = pmesh
    add_child(dust_particles)

    # Brazier embers & sparks rising near the Temple Gate
    ember_particles = CPUParticles3D.new()
    ember_particles.amount = 65
    ember_particles.lifetime = 2.6
    ember_particles.preprocess = 1.0
    ember_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
    ember_particles.emission_box_extents = Vector3(9.5, 0.4, 1.6)
    ember_particles.direction = Vector3(0.25, 1.0, 0.15)
    ember_particles.spread = 32.0
    ember_particles.initial_velocity_min = 1.4
    ember_particles.initial_velocity_max = 3.6
    ember_particles.gravity = Vector3(0.0, 0.35, 0.0)
    ember_particles.scale_amount_min = 0.7
    ember_particles.scale_amount_max = 2.1
    ember_particles.color = Color(1.0, 0.56, 0.14, 0.85)
    var em_mesh := QuadMesh.new()
    em_mesh.size = Vector2(0.09, 0.09)
    var em_mat := StandardMaterial3D.new()
    em_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    em_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    em_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
    em_mat.vertex_color_use_as_albedo = true
    em_mesh.material = em_mat
    ember_particles.mesh = em_mesh
    ember_particles.position = Vector3(0.0, 1.4, -40.5)
    add_child(ember_particles)

    # Soft mist / spray above the Oasis Pool
    oasis_mist_particles = CPUParticles3D.new()
    oasis_mist_particles.amount = 45
    oasis_mist_particles.lifetime = 3.2
    oasis_mist_particles.preprocess = 1.2
    oasis_mist_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
    oasis_mist_particles.emission_box_extents = Vector3(5.6, 0.25, 4.2)
    oasis_mist_particles.direction = Vector3(0.35, 1.0, 0.2)
    oasis_mist_particles.spread = 28.0
    oasis_mist_particles.initial_velocity_min = 0.35
    oasis_mist_particles.initial_velocity_max = 1.15
    oasis_mist_particles.gravity = Vector3(0.0, 0.08, 0.0)
    oasis_mist_particles.scale_amount_min = 1.2
    oasis_mist_particles.scale_amount_max = 3.0
    oasis_mist_particles.color = Color(0.75, 0.94, 1.0, 0.22)
    var mist_mesh := QuadMesh.new()
    mist_mesh.size = Vector2(0.24, 0.24)
    var mist_mat := StandardMaterial3D.new()
    mist_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
    mist_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    mist_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
    mist_mat.vertex_color_use_as_albedo = true
    mist_mesh.material = mist_mat
    oasis_mist_particles.mesh = mist_mesh
    oasis_mist_particles.position = Vector3(24.0, 0.35, -14.0)
    add_child(oasis_mist_particles)

func _add_solid_box(parent: Node3D, size: Vector3, pos: Vector3, rot: Vector3, mat: Material) -> void:
    var body := StaticBody3D.new()
    body.position = pos
    body.rotation = rot
    var mesh_inst := MeshInstance3D.new()
    var box_mesh := BoxMesh.new()
    box_mesh.size = size
    mesh_inst.mesh = box_mesh
    mesh_inst.material_override = mat
    body.add_child(mesh_inst)

    var col := CollisionShape3D.new()
    var shape := BoxShape3D.new()
    shape.size = size
    col.shape = shape
    body.add_child(col)
    parent.add_child(body)

func _add_solid_cylinder(parent: Node3D, top_r: float, bot_r: float, height: float, segs: int, pos: Vector3, rot: Vector3, mat: Material) -> void:
    var body := StaticBody3D.new()
    body.position = pos
    body.rotation = rot
    var mesh_inst := MeshInstance3D.new()
    var cyl := CylinderMesh.new()
    cyl.top_radius = top_r
    cyl.bottom_radius = bot_r
    cyl.height = height
    cyl.radial_segments = segs
    mesh_inst.mesh = cyl
    mesh_inst.material_override = mat
    body.add_child(mesh_inst)

    var col := CollisionShape3D.new()
    var shape := CylinderShape3D.new()
    shape.radius = maxf(top_r, bot_r)
    shape.height = height
    col.shape = shape
    body.add_child(col)
    parent.add_child(body)

func _make_arena() -> void:
    var ground := MeshInstance3D.new()
    ground.name = "DesertGround"
    var plane := PlaneMesh.new()
    plane.size = Vector2(260.0, 260.0)
    plane.subdivide_width = 80
    plane.subdivide_depth = 80
    ground.mesh = plane
    var sand := StandardMaterial3D.new()
    sand.albedo_texture = sand_tex
    sand.normal_enabled = true
    sand.normal_texture = sand_normal_tex
    sand.normal_scale = 1.9
    sand.heightmap_enabled = true
    sand.heightmap_texture = sand_height_tex
    sand.heightmap_scale = 3.0
    sand.heightmap_deep_parallax = true
    sand.heightmap_min_layers = 8
    sand.heightmap_max_layers = 24
    sand.albedo_color = Color(0.98, 0.92, 0.84)
    sand.roughness = 1.0
    sand.roughness_texture = sand_rough_tex
    sand.ao_enabled = true
    sand.ao_texture = sand_ao_tex
    sand.ao_light_affect = 0.68
    sand.metallic = 0.0
    sand.metallic_specular = 0.45
    sand.uv1_scale = Vector3(42.0, 42.0, 1.0)
    sand.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
    ground.material_override = sand
    ground.position.y = 0.0
    add_child(ground)

    var floor_body := StaticBody3D.new()
    floor_body.name = "GroundCollision"
    var floor_shape := CollisionShape3D.new()
    var floor_box := BoxShape3D.new()
    floor_box.size = Vector3(260.0, 1.0, 260.0)
    floor_shape.shape = floor_box
    floor_shape.position.y = -0.5
    floor_body.add_child(floor_shape)
    add_child(floor_body)

    var bound_size: float = 208.0
    _add_solid_box(self, Vector3(bound_size, 10.0, 2.5), Vector3(0.0, 5.0, -104.0), Vector3.ZERO, shared_trim_mat)
    _add_solid_box(self, Vector3(bound_size, 10.0, 2.5), Vector3(0.0, 5.0, 104.0), Vector3.ZERO, shared_trim_mat)
    _add_solid_box(self, Vector3(2.5, 10.0, bound_size), Vector3(-104.0, 5.0, 0.0), Vector3.ZERO, shared_trim_mat)
    _add_solid_box(self, Vector3(2.5, 10.0, bound_size), Vector3(104.0, 5.0, 0.0), Vector3.ZERO, shared_trim_mat)

    for i in range(44):
        var sx: float = randf_range(8.0, 15.0)
        var sy: float = randf_range(0.7, 1.5)
        var sz: float = randf_range(6.0, 12.0)
        var dx: float = randf_range(-88.0, 88.0)
        var dz: float = randf_range(-88.0, 88.0)
        if Vector2(dx, dz - 8.0).length() < 6.5:
            continue
        var dune := MeshInstance3D.new()
        dune.mesh = shared_dune_mesh
        dune.scale = Vector3(sx, sy, sz)
        dune.material_override = shared_dune_mat
        dune.position = Vector3(dx, -0.65, dz)
        add_child(dune)

    for i in range(145):
        var sx: float = randf_range(0.65, 2.2)
        var sy: float = randf_range(0.45, 1.5)
        var sz: float = randf_range(0.65, 2.0)
        var rx: float = randf_range(-58.0, 58.0)
        var rz: float = randf_range(-58.0, 58.0)
        if Vector2(rx, rz - 8.0).length() < 5.5:
            continue
        var rot := Vector3(randf_range(-0.2, 0.2), randf_range(0.0, TAU), randf_range(-0.2, 0.2))
        if maxf(sx, sz) >= 1.05:
            var r_body := StaticBody3D.new()
            r_body.position = Vector3(rx, -0.08, rz)
            r_body.rotation = rot
            var r_mesh := MeshInstance3D.new()
            r_mesh.mesh = shared_rock_mesh
            r_mesh.scale = Vector3(sx, sy, sz)
            r_mesh.material_override = shared_rock_mat
            r_body.add_child(r_mesh)

            var r_col := CollisionShape3D.new()
            var r_shape := SphereShape3D.new()
            r_shape.radius = minf(sx, sz) * 0.72
            r_col.shape = r_shape
            r_body.add_child(r_col)
            add_child(r_body)
        else:
            var rock := MeshInstance3D.new()
            rock.mesh = shared_rock_mesh
            rock.scale = Vector3(sx, sy, sz)
            rock.material_override = shared_rock_mat
            rock.position = Vector3(rx, -0.08, rz)
            rock.rotation = rot
            add_child(rock)

    var arch_sides: Array[float] = [-1.0, 1.0]
    for i in range(6):
        var angle: float = TAU * float(i) / 6.0 + 0.35
        var dist: float = 28.0
        var arch_root := Node3D.new()
        arch_root.position = Vector3(cos(angle) * dist, 0.0, sin(angle) * dist)
        arch_root.look_at(Vector3(0.0, 0.0, 0.0), Vector3.UP)
        add_child(arch_root)

        for s in arch_sides:
            var col_x: float = s * 3.2
            _add_solid_box(arch_root, Vector3(2.4, 0.8, 2.4), Vector3(col_x, 0.4, 0.0), Vector3.ZERO, shared_trim_mat)
            _add_solid_cylinder(arch_root, 0.82, 0.98, 7.5, 10, Vector3(col_x, 4.5, 0.0), Vector3.ZERO, shared_pillar_mat)
            var band := MeshInstance3D.new()
            var g_cyl := CylinderMesh.new()
            g_cyl.top_radius = 0.90
            g_cyl.bottom_radius = 0.90
            g_cyl.height = 0.35
            g_cyl.radial_segments = 10
            band.mesh = g_cyl
            band.position = Vector3(col_x, 7.6, 0.0)
            band.material_override = shared_gold_mat
            arch_root.add_child(band)

        _add_solid_box(arch_root, Vector3(9.6, 1.15, 2.3), Vector3(0.0, 8.75, 0.0), Vector3.ZERO, shared_trim_mat)

        var gem := MeshInstance3D.new()
        var gem_mesh := PrismMesh.new()
        gem_mesh.size = Vector3(0.9, 1.4, 0.9)
        gem.mesh = gem_mesh
        gem.position = Vector3(0.0, 7.3, 0.0)
        gem.rotation.x = PI
        gem.material_override = shared_crystal_mat
        arch_root.add_child(gem)

    for i in range(22):
        var height: float = randf_range(3.2, 7.2)
        var px: float = randf_range(-48.0, 48.0)
        var pz: float = randf_range(-48.0, 48.0)
        if Vector2(px, pz - 8.0).length() < 7.0:
            continue
        var pillar_root := Node3D.new()
        pillar_root.position = Vector3(px, 0.0, pz)
        pillar_root.rotation.y = randf_range(0.0, TAU)
        add_child(pillar_root)

        _add_solid_box(pillar_root, Vector3(2.2, 0.55, 2.2), Vector3(0.0, 0.275, 0.0), Vector3.ZERO, shared_trim_mat)
        _add_solid_cylinder(pillar_root, 0.72, 0.86, height, 10, Vector3(0.0, height * 0.5 + 0.4, 0.0), Vector3.ZERO, shared_pillar_mat)

        if randf() > 0.25:
            var cap := MeshInstance3D.new()
            var cap_box := BoxMesh.new()
            cap_box.size = Vector3(2.15, 0.48, 2.15)
            cap.mesh = cap_box
            cap.position = Vector3(0.0, height + 0.55, 0.0)
            cap.rotation.z = randf_range(-0.08, 0.08)
            cap.material_override = shared_trim_mat
            pillar_root.add_child(cap)

    for i in range(12):
        var wx: float = randf_range(-44.0, 44.0)
        var wz: float = randf_range(-44.0, 44.0)
        if Vector2(wx, wz - 8.0).length() < 7.0:
            continue
        var wall_root := Node3D.new()
        wall_root.position = Vector3(wx, 0.0, wz)
        wall_root.rotation.y = randf_range(0.0, TAU)
        add_child(wall_root)

        var w_len: float = randf_range(4.2, 8.5)
        var w_h: float = randf_range(2.2, 3.8)
        _add_solid_box(wall_root, Vector3(w_len, w_h, 0.85), Vector3(0.0, w_h * 0.5, 0.0), Vector3.ZERO, shared_pillar_mat)

        var cornice := MeshInstance3D.new()
        var c_mesh := BoxMesh.new()
        c_mesh.size = Vector3(w_len + 0.35, 0.30, 1.0)
        cornice.mesh = c_mesh
        cornice.position = Vector3(0.0, w_h + 0.1, 0.0)
        cornice.material_override = shared_trim_mat
        wall_root.add_child(cornice)

    for p_idx in range(3):
        var p_angle: float = float(p_idx) * 2.1 + 0.4
        var p_dist: float = 96.0
        var pyr := MeshInstance3D.new()
        var pyr_mesh := CylinderMesh.new()
        pyr_mesh.top_radius = 0.2
        pyr_mesh.bottom_radius = randf_range(24.0, 34.0)
        pyr_mesh.height = randf_range(28.0, 42.0)
        pyr_mesh.radial_segments = 4
        pyr.mesh = pyr_mesh
        pyr.material_override = shared_pillar_mat
        pyr.position = Vector3(cos(p_angle) * p_dist, pyr_mesh.height * 0.5 - 1.0, sin(p_angle) * p_dist)
        pyr.rotation.y = 0.785
        add_child(pyr)

    for ring in range(2):
        for i in range(18):
            var angle: float = TAU * float(i) / 18.0 + float(ring) * 0.15
            var mesa := MeshInstance3D.new()
            var mesa_mesh := CylinderMesh.new()
            mesa_mesh.top_radius = randf_range(5.5, 11.0)
            mesa_mesh.bottom_radius = randf_range(10.0, 17.0)
            mesa_mesh.height = randf_range(15.0, 34.0)
            mesa_mesh.radial_segments = 7
            mesa.mesh = mesa_mesh
            mesa.material_override = shared_trim_mat
            var radius: float = 78.0 + float(ring) * 22.0
            mesa.position = Vector3(cos(angle) * radius, mesa_mesh.height * 0.5 - 1.2, sin(angle) * radius)
            mesa.rotation.y = randf_range(0.0, TAU)
            add_child(mesa)

    var cactus_sides: Array[float] = [-1.0, 1.0]
    for i in range(44):
        var cx: float = randf_range(-88.0, 88.0)
        var cz: float = randf_range(-88.0, 88.0)
        if Vector2(cx, cz - 8.0).length() < 5.0:
            continue
        var plant := Node3D.new()
        plant.position = Vector3(cx, 0.0, cz)
        add_child(plant)
        if i % 3 == 0:
            var h_c: float = randf_range(1.7, 2.6)
            _add_solid_cylinder(plant, 0.20, 0.22, h_c, 8, Vector3(0.0, h_c * 0.5, 0.0), Vector3.ZERO, shared_cactus_mat)
            for s in cactus_sides:
                var arm := MeshInstance3D.new()
                var a_mesh := CapsuleMesh.new()
                a_mesh.radius = 0.13
                a_mesh.height = 0.85
                arm.mesh = a_mesh
                arm.position = Vector3(s * 0.33, h_c * 0.55, 0.0)
                arm.rotation.z = s * -0.45
                arm.material_override = shared_cactus_mat
                plant.add_child(arm)
        else:
            for branch in range(4):
                var twig := MeshInstance3D.new()
                var twig_mesh := CylinderMesh.new()
                twig_mesh.top_radius = 0.02
                twig_mesh.bottom_radius = 0.065
                twig_mesh.height = randf_range(0.75, 1.45)
                twig.mesh = twig_mesh
                twig.material_override = shared_stem_mat
                twig.position = Vector3(randf_range(-0.22, 0.22), twig_mesh.height * 0.45, randf_range(-0.22, 0.22))
                twig.rotation_degrees = Vector3(randf_range(-28.0, 28.0), randf_range(0.0, 360.0), randf_range(-32.0, 32.0))
                plant.add_child(twig)

    # Serious Sam: The First Encounter - Temple Pylon Gatehouse (North)
    var pylon_root := Node3D.new()
    pylon_root.name = "HatshepsutTempleGate"
    pylon_root.position = Vector3(0.0, 0.0, -44.0)
    add_child(pylon_root)
    for side in [-1.0, 1.0]:
        var tx: float = side * 6.4
        _add_solid_box(pylon_root, Vector3(4.6, 12.0, 3.8), Vector3(tx, 6.0, 0.0), Vector3.ZERO, shared_relief_mat)
        _add_solid_box(pylon_root, Vector3(5.0, 0.75, 4.2), Vector3(tx, 12.2, 0.0), Vector3.ZERO, shared_trim_mat)
        _add_solid_box(pylon_root, Vector3(4.75, 0.35, 3.95), Vector3(tx, 9.4, 0.0), Vector3.ZERO, shared_gold_mat)
    _add_solid_box(pylon_root, Vector3(8.6, 2.2, 2.8), Vector3(0.0, 9.6, 0.0), Vector3.ZERO, shared_relief_mat)
    _add_solid_box(pylon_root, Vector3(9.2, 0.55, 3.2), Vector3(0.0, 10.9, 0.0), Vector3.ZERO, shared_trim_mat)
    var sun_disc := MeshInstance3D.new()
    var disc_mesh := CylinderMesh.new()
    disc_mesh.top_radius = 1.15
    disc_mesh.bottom_radius = 1.15
    disc_mesh.height = 0.35
    disc_mesh.radial_segments = 20
    sun_disc.mesh = disc_mesh
    sun_disc.rotation.x = PI * 0.5
    sun_disc.position = Vector3(0.0, 9.6, 1.45)
    sun_disc.material_override = shared_gold_mat
    pylon_root.add_child(sun_disc)

    var banner_mat := StandardMaterial3D.new()
    banner_mat.albedo_color = Color(0.68, 0.14, 0.10)
    banner_mat.roughness = 0.85
    banner_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
    banner_mat.subsurf_scatter_enabled = true
    banner_mat.subsurf_scatter_strength = 0.42
    banner_mat.subsurf_scatter_skin_mode = false
    banner_mat.emission_enabled = true
    banner_mat.emission = Color(0.75, 0.36, 0.08)
    banner_mat.emission_energy_multiplier = 0.18
    _create_cloth_banner(pylon_root, Vector2(2.4, 5.4), 10, 14, Vector3(-6.4, 8.8, 2.02), banner_mat, 0.0)
    _create_cloth_banner(pylon_root, Vector2(2.4, 5.4), 10, 14, Vector3(6.4, 8.8, 2.02), banner_mat, 1.7)

    # Twin Egyptian Obelisks flanking the northern approach
    for ob_x in [-11.5, 11.5]:
        var ob_root := Node3D.new()
        ob_root.position = Vector3(ob_x, 0.0, -24.0)
        add_child(ob_root)
        _add_solid_box(ob_root, Vector3(2.5, 1.1, 2.5), Vector3(0.0, 0.55, 0.0), Vector3.ZERO, shared_trim_mat)
        _add_solid_box(ob_root, Vector3(1.55, 8.6, 1.55), Vector3(0.0, 5.4, 0.0), Vector3.ZERO, shared_relief_mat)
        var tip := MeshInstance3D.new()
        var tip_mesh := CylinderMesh.new()
        tip_mesh.top_radius = 0.04
        tip_mesh.bottom_radius = 1.15
        tip_mesh.height = 1.65
        tip_mesh.radial_segments = 4
        tip.mesh = tip_mesh
        tip.rotation.y = PI * 0.25
        tip.position = Vector3(0.0, 10.5, 0.0)
        tip.material_override = shared_gold_mat
        ob_root.add_child(tip)

    # Oasis Water Pool & Palm Grove (First Encounter Oasis touch)
    var oasis_pos := Vector3(24.0, 0.03, -14.0)
    var water_inst := MeshInstance3D.new()
    water_inst.name = "OasisPool"
    var water_plane := PlaneMesh.new()
    water_plane.size = Vector2(13.0, 10.0)
    water_inst.mesh = water_plane
    water_inst.position = oasis_pos
    water_inst.material_override = shared_water_mat
    add_child(water_inst)
    for palm_idx in range(4):
        var pa: float = float(palm_idx) * (TAU / 4.0) + 0.4
        var p_pos := oasis_pos + Vector3(cos(pa) * 7.4, 0.0, sin(pa) * 5.8)
        var palm_tree := Node3D.new()
        palm_tree.position = p_pos
        add_child(palm_tree)
        _add_solid_cylinder(palm_tree, 0.22, 0.34, 5.2, 8, Vector3(0.0, 2.6, 0.0), Vector3(0.06 * sin(pa), 0.0, 0.06 * cos(pa)), shared_stem_mat)
        for frond in range(6):
            var fang: float = float(frond) * (TAU / 6.0)
            var f_mesh := BoxMesh.new()
            f_mesh.size = Vector3(0.38, 0.08, 2.3)
            var f_inst := MeshInstance3D.new()
            f_inst.mesh = f_mesh
            f_inst.material_override = shared_palm_mat
            f_inst.position = Vector3(cos(fang) * 0.95, 5.25, sin(fang) * 0.95)
            f_inst.rotation = Vector3(0.32 * sin(fang), -fang + PI * 0.5, -0.32 * cos(fang))
            palm_tree.add_child(f_inst)

    # Stone rim blocks around Oasis Pool
    for rim_i in range(12):
        var r_ang: float = float(rim_i) * (TAU / 12.0)
        var rim_pos := oasis_pos + Vector3(cos(r_ang) * 6.3, 0.12, sin(r_ang) * 4.8)
        _add_solid_box(self, Vector3(1.6, 0.28, 1.1), rim_pos, Vector3(0.0, -r_ang, 0.0), shared_trim_mat)

    # Glowing temple braziers flanking the Pylon Gate
    for b_x in [-4.0, 4.0, -8.8, 8.8]:
        var b_root := Node3D.new()
        b_root.position = Vector3(b_x, 0.0, -40.8)
        add_child(b_root)
        _add_solid_cylinder(b_root, 0.52, 0.68, 1.4, 10, Vector3(0.0, 0.7, 0.0), Vector3.ZERO, shared_trim_mat)
        var flame := MeshInstance3D.new()
        var fl_mesh := SphereMesh.new()
        fl_mesh.radius = 0.36
        fl_mesh.height = 0.52
        flame.mesh = fl_mesh
        flame.position = Vector3(0.0, 1.52, 0.0)
        var fl_mat := StandardMaterial3D.new()
        fl_mat.albedo_color = Color(1.0, 0.55, 0.10)
        fl_mat.emission_enabled = true
        fl_mat.emission = Color(1.0, 0.35, 0.04)
        fl_mat.emission_energy_multiplier = 4.2
        flame.material_override = fl_mat
        b_root.add_child(flame)

    # Stepped Sanctuary Terrace in front of the Pylon Gate
    _add_solid_box(self, Vector3(14.0, 0.35, 7.0), Vector3(0.0, 0.175, -34.0), Vector3.ZERO, shared_trim_mat)
    _add_solid_box(self, Vector3(11.2, 0.35, 5.2), Vector3(0.0, 0.525, -34.0), Vector3.ZERO, shared_relief_mat)

func _start_ambience() -> void:
    var stream := load("res://audio/desert_wind.wav") as AudioStreamWAV
    if stream:
        stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
        wind_player = AudioStreamPlayer.new()
        wind_player.stream = stream
        wind_player.volume_db = -9.5
        wind_player.pitch_scale = 0.96
        add_child(wind_player)
        wind_player.play()
    pickup_audio = AudioStreamPlayer.new()
    pickup_audio.stream = load("res://audio/pickup_item.wav")
    pickup_audio.volume_db = -3.5
    add_child(pickup_audio)

func _make_player() -> void:
    player = CharacterBody3D.new()
    player.name = "Player"
    player.set_script(PLAYER_SCRIPT)
    player.connect("weapon_changed", _on_weapon_changed)
    player.connect("player_damaged", _on_player_damaged)
    player.position = Vector3(0.0, 0.08, 8.0)
    add_child(player)

func _make_button(layer: CanvasLayer, caption: String, offset: Vector2, btn_size: Vector2) -> Button:
    var btn := Button.new()
    btn.text = caption
    btn.focus_mode = Control.FOCUS_NONE
    btn.anchor_left = 1.0
    btn.anchor_right = 1.0
    btn.anchor_top = 1.0
    btn.anchor_bottom = 1.0
    btn.offset_left = offset.x
    btn.offset_top = offset.y
    btn.offset_right = offset.x + btn_size.x
    btn.offset_bottom = offset.y + btn_size.y
    btn.add_theme_font_size_override("font_size", 20)
    layer.add_child(btn)
    return btn

func _make_touch_button(layer: CanvasLayer, caption: String, offset: Vector2, action: String) -> void:
    var btn := Button.new()
    btn.text = caption
    btn.focus_mode = Control.FOCUS_NONE
    btn.anchor_left = 0.0
    btn.anchor_right = 0.0
    btn.anchor_top = 1.0
    btn.anchor_bottom = 1.0
    btn.offset_left = offset.x
    btn.offset_top = offset.y
    btn.offset_right = offset.x + 82.0
    btn.offset_bottom = offset.y + 82.0
    btn.add_theme_font_size_override("font_size", 26)
    btn.button_down.connect(func(): Input.action_press(action))
    btn.button_up.connect(func(): Input.action_release(action))
    btn.mouse_exited.connect(func():
        if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
            Input.action_release(action)
    )
    layer.add_child(btn)


func _reset_joystick() -> void:
    joy_active_touch_idx = -1
    joy_mouse_dragging = false
    joy_vector = Vector2.ZERO
    if is_instance_valid(joy_knob):
        joy_knob.position = Vector2(joy_radius - 28.0, joy_radius - 28.0)
    Input.action_release("move_forward")
    Input.action_release("move_back")
    Input.action_release("move_left")
    Input.action_release("move_right")

func _apply_joystick_vector(vec: Vector2) -> void:
    var clamped := vec
    if clamped.length() > joy_radius:
        clamped = clamped.normalized() * joy_radius
    joy_vector = clamped / joy_radius
    if is_instance_valid(joy_knob):
        joy_knob.position = Vector2(joy_radius - 28.0, joy_radius - 28.0) + clamped

    var deadzone: float = 0.22
    if joy_vector.y < -deadzone:
        Input.action_press("move_forward")
    else:
        Input.action_release("move_forward")
    if joy_vector.y > deadzone:
        Input.action_press("move_back")
    else:
        Input.action_release("move_back")
    if joy_vector.x < -deadzone:
        Input.action_press("move_left")
    else:
        Input.action_release("move_left")
    if joy_vector.x > deadzone:
        Input.action_press("move_right")
    else:
        Input.action_release("move_right")

func _input(event: InputEvent) -> void:
    if is_main_menu or is_paused_menu or is_game_over:
        return
    if not is_instance_valid(joy_base):
        return
    var base_rect := joy_base.get_global_rect()
    joy_center = base_rect.position + base_rect.size * 0.5

    if event is InputEventScreenTouch:
        var st := event as InputEventScreenTouch
        if st.pressed:
            if joy_active_touch_idx == -1 and base_rect.grow(36.0).has_point(st.position):
                joy_active_touch_idx = st.index
                _apply_joystick_vector(st.position - joy_center)
        else:
            if st.index == joy_active_touch_idx:
                _reset_joystick()
    elif event is InputEventScreenDrag:
        var sd := event as InputEventScreenDrag
        if sd.index == joy_active_touch_idx:
            _apply_joystick_vector(sd.position - joy_center)
    elif event is InputEventMouseButton:
        var mb := event as InputEventMouseButton
        if mb.button_index == MOUSE_BUTTON_LEFT:
            if mb.pressed and base_rect.grow(24.0).has_point(mb.position):
                joy_mouse_dragging = true
                _apply_joystick_vector(mb.position - joy_center)
            elif not mb.pressed and joy_mouse_dragging:
                _reset_joystick()
    elif event is InputEventMouseMotion:
        if joy_mouse_dragging:
            var mm := event as InputEventMouseMotion
            _apply_joystick_vector(mm.position - joy_center)

func _make_hud() -> void:
    var layer := CanvasLayer.new()
    layer.name = "HUDLayer"
    layer.layer = 10
    layer.visible = false
    add_child(layer)
    hud_layer_ref = layer

    hit_vignette = ColorRect.new()
    hit_vignette.anchor_left = 0.0
    hit_vignette.anchor_right = 1.0
    hit_vignette.anchor_top = 0.0
    hit_vignette.anchor_bottom = 1.0
    hit_vignette.color = Color(0.85, 0.05, 0.05, 0.0)
    hit_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
    layer.add_child(hit_vignette)

    health_label = Label.new()
    health_label.position = Vector2(22.0, 18.0)
    health_label.add_theme_font_size_override("font_size", 25)
    health_label.add_theme_color_override("font_color", Color(1.0, 0.25, 0.25))
    health_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
    health_label.add_theme_constant_override("shadow_offset_x", 2)
    health_label.add_theme_constant_override("shadow_offset_y", 2)
    health_label.text = "HP: 100"
    layer.add_child(health_label)

    armor_label = Label.new()
    armor_label.position = Vector2(135.0, 18.0)
    armor_label.add_theme_font_size_override("font_size", 24)
    armor_label.add_theme_color_override("font_color", Color(0.25, 0.75, 1.0))
    armor_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
    armor_label.add_theme_constant_override("shadow_offset_x", 2)
    armor_label.add_theme_constant_override("shadow_offset_y", 2)
    armor_label.text = "ARMOR: 0"
    layer.add_child(armor_label)

    score_label = Label.new()
    score_label.position = Vector2(275.0, 18.0)
    score_label.add_theme_font_size_override("font_size", 25)
    score_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
    score_label.add_theme_constant_override("shadow_offset_x", 2)
    score_label.add_theme_constant_override("shadow_offset_y", 2)
    score_label.text = "AMMO: ∞     SCORE: 0"
    layer.add_child(score_label)

    wave_label = Label.new()
    wave_label.anchor_left = 0.5
    wave_label.anchor_right = 0.5
    wave_label.position = Vector2(-65.0, 18.0)
    wave_label.add_theme_font_size_override("font_size", 26)
    wave_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
    wave_label.add_theme_constant_override("shadow_offset_x", 2)
    wave_label.add_theme_constant_override("shadow_offset_y", 2)
    wave_label.text = "WAVE 1"
    layer.add_child(wave_label)

    bottom_toast_label = Label.new()
    bottom_toast_label.anchor_left = 0.5
    bottom_toast_label.anchor_right = 0.5
    bottom_toast_label.anchor_top = 1.0
    bottom_toast_label.anchor_bottom = 1.0
    bottom_toast_label.position = Vector2(-180.0, -68.0)
    bottom_toast_label.size = Vector2(360.0, 42.0)
    bottom_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    bottom_toast_label.add_theme_font_size_override("font_size", 28)
    bottom_toast_label.add_theme_color_override("font_color", Color(0.25, 0.85, 1.0, 0.0))
    bottom_toast_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.95))
    bottom_toast_label.add_theme_constant_override("shadow_offset_x", 2)
    bottom_toast_label.add_theme_constant_override("shadow_offset_y", 2)
    bottom_toast_label.text = ""
    layer.add_child(bottom_toast_label)

    scope_overlay = Control.new()
    scope_overlay.name = "SniperScopeOverlay"
    scope_overlay.visible = false
    scope_overlay.anchor_left = 0.0
    scope_overlay.anchor_right = 1.0
    scope_overlay.anchor_top = 0.0
    scope_overlay.anchor_bottom = 1.0
    scope_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
    layer.add_child(scope_overlay)

    var left_bar := ColorRect.new()
    left_bar.anchor_left = 0.0
    left_bar.anchor_right = 0.5
    left_bar.anchor_top = 0.5
    left_bar.anchor_bottom = 0.5
    left_bar.offset_left = 0.0
    left_bar.offset_right = -150.0
    left_bar.offset_top = -2.0
    left_bar.offset_bottom = 2.0
    left_bar.color = Color(0.05, 0.95, 0.35, 0.85)
    scope_overlay.add_child(left_bar)

    var right_bar := ColorRect.new()
    right_bar.anchor_left = 0.5
    right_bar.anchor_right = 1.0
    right_bar.anchor_top = 0.5
    right_bar.anchor_bottom = 0.5
    right_bar.offset_left = 150.0
    right_bar.offset_right = 0.0
    right_bar.offset_top = -2.0
    right_bar.offset_bottom = 2.0
    right_bar.color = Color(0.05, 0.95, 0.35, 0.85)
    scope_overlay.add_child(right_bar)

    var top_bar := ColorRect.new()
    top_bar.anchor_left = 0.5
    top_bar.anchor_right = 0.5
    top_bar.anchor_top = 0.0
    top_bar.anchor_bottom = 0.5
    top_bar.offset_left = -2.0
    top_bar.offset_right = 2.0
    top_bar.offset_top = 0.0
    top_bar.offset_bottom = -150.0
    top_bar.color = Color(0.05, 0.95, 0.35, 0.85)
    scope_overlay.add_child(top_bar)

    var bottom_bar := ColorRect.new()
    bottom_bar.anchor_left = 0.5
    bottom_bar.anchor_right = 0.5
    bottom_bar.anchor_top = 0.5
    bottom_bar.anchor_bottom = 1.0
    bottom_bar.offset_left = -2.0
    bottom_bar.offset_right = 2.0
    bottom_bar.offset_top = 150.0
    bottom_bar.offset_bottom = 0.0
    bottom_bar.color = Color(0.05, 0.95, 0.35, 0.85)
    scope_overlay.add_child(bottom_bar)

    var center_dot := ColorRect.new()
    center_dot.anchor_left = 0.5
    center_dot.anchor_right = 0.5
    center_dot.anchor_top = 0.5
    center_dot.anchor_bottom = 0.5
    center_dot.offset_left = -4.0
    center_dot.offset_right = 4.0
    center_dot.offset_top = -4.0
    center_dot.offset_bottom = 4.0
    center_dot.color = Color(1.0, 0.15, 0.15, 0.95)
    scope_overlay.add_child(center_dot)

    var scope_lbl := Label.new()
    scope_lbl.anchor_left = 0.5
    scope_lbl.anchor_right = 0.5
    scope_lbl.anchor_top = 0.5
    scope_lbl.anchor_bottom = 0.5
    scope_lbl.offset_left = -120.0
    scope_lbl.offset_right = 120.0
    scope_lbl.offset_top = 165.0
    scope_lbl.offset_bottom = 195.0
    scope_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    scope_lbl.text = "SCOPE x2.5 (RMB)"
    scope_lbl.add_theme_font_size_override("font_size", 18)
    scope_lbl.add_theme_color_override("font_color", Color(0.2, 1.0, 0.45, 0.9))
    scope_overlay.add_child(scope_lbl)

    var reticle := Control.new()
    reticle.name = "AimReticle"
    reticle.anchor_left = 0.5
    reticle.anchor_right = 0.5
    reticle.anchor_top = 0.5
    reticle.anchor_bottom = 0.5
    reticle.position = Vector2(-12.0, -12.0)
    reticle.size = Vector2(24.0, 24.0)
    reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
    layer.add_child(reticle)

    var specs: Array[Array] = [
        [Vector2(11.0, 1.0), Vector2(2.0, 6.0)],
        [Vector2(11.0, 17.0), Vector2(2.0, 6.0)],
        [Vector2(1.0, 11.0), Vector2(6.0, 2.0)],
        [Vector2(17.0, 11.0), Vector2(6.0, 2.0)],
        [Vector2(10.0, 10.0), Vector2(4.0, 4.0)]
    ]
    for spec in specs:
        var mark := ColorRect.new()
        var pos_val: Vector2 = spec[0]
        var sz_val: Vector2 = spec[1]
        mark.position = pos_val
        mark.size = sz_val
        mark.color = Color(0.0, 0.0, 0.0, 1.0)
        mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
        reticle.add_child(mark)

    weapon_label = Label.new()
    weapon_label.anchor_left = 1.0
    weapon_label.anchor_right = 1.0
    weapon_label.position = Vector2(-280.0, 20.0)
    weapon_label.add_theme_font_size_override("font_size", 23)
    weapon_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
    weapon_label.add_theme_constant_override("shadow_offset_x", 2)
    weapon_label.add_theme_constant_override("shadow_offset_y", 2)
    weapon_label.text = "WEAPON: PISTOL"
    layer.add_child(weapon_label)

    # Left side: Analog Joystick (جير التحرك)
    joy_base = Panel.new()
    joy_base.name = "MoveJoystickBase"
    joy_base.anchor_left = 0.0
    joy_base.anchor_right = 0.0
    joy_base.anchor_top = 1.0
    joy_base.anchor_bottom = 1.0
    joy_base.offset_left = 42.0
    joy_base.offset_top = -238.0
    joy_base.offset_right = 42.0 + joy_radius * 2.0
    joy_base.offset_bottom = -238.0 + joy_radius * 2.0
    joy_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var base_style := StyleBoxFlat.new()
    base_style.bg_color = Color(0.10, 0.12, 0.16, 0.42)
    base_style.border_color = Color(1.0, 0.80, 0.45, 0.72)
    base_style.set_border_width_all(3)
    base_style.set_corner_radius_all(int(joy_radius))
    joy_base.add_theme_stylebox_override("panel", base_style)
    layer.add_child(joy_base)

    joy_knob = Panel.new()
    joy_knob.name = "MoveJoystickKnob"
    joy_knob.size = Vector2(56.0, 56.0)
    joy_knob.position = Vector2(joy_radius - 28.0, joy_radius - 28.0)
    joy_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
    var knob_style := StyleBoxFlat.new()
    knob_style.bg_color = Color(1.0, 0.76, 0.34, 0.88)
    knob_style.border_color = Color(1.0, 1.0, 1.0, 0.90)
    knob_style.set_border_width_all(2)
    knob_style.set_corner_radius_all(28)
    joy_knob.add_theme_stylebox_override("panel", knob_style)
    joy_base.add_child(joy_knob)

    # Right side: Action & Weapon buttons (FIRE, JUMP, NEXT GUN, SCOPE, RELOAD)
    var fire_button := _make_button(layer, "FIRE", Vector2(-175.0, -195.0), Vector2(152.0, 74.0))
    fire_button.button_down.connect(func(): if is_instance_valid(player): player.call("set_fire_pressed", true))
    fire_button.button_up.connect(func(): if is_instance_valid(player): player.call("set_fire_pressed", false))
    fire_button.mouse_exited.connect(func():
        if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and is_instance_valid(player):
            player.call("set_fire_pressed", false)
    )
    var jump_button := _make_button(layer, "JUMP", Vector2(-175.0, -110.0), Vector2(152.0, 70.0))
    jump_button.button_down.connect(func(): Input.action_press("jump"))
    jump_button.button_up.connect(func(): Input.action_release("jump"))
    var next_button := _make_button(layer, "NEXT GUN", Vector2(-175.0, -280.0), Vector2(152.0, 64.0))
    next_button.pressed.connect(func(): if is_instance_valid(player): player.call("next_weapon"))
    var scope_button := _make_button(layer, "SCOPE [Z]", Vector2(-175.0, -354.0), Vector2(152.0, 62.0))
    scope_button.pressed.connect(func(): if is_instance_valid(player): player.call("toggle_sniper_scope"))
    var reload_button := _make_button(layer, "RELOAD [R]", Vector2(-175.0, -428.0), Vector2(152.0, 62.0))
    reload_button.pressed.connect(func(): if is_instance_valid(player): player.call("reload_weapon"))

    var hint := Label.new()
    hint.anchor_top = 1.0
    hint.position = Vector2(20.0, -32.0)
    hint.text = "حرّك بالجير يسار — اسحب للتصويب — FIRE / RELOAD / SCOPE يمين"
    hint.add_theme_font_size_override("font_size", 17)
    hint.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
    hint.add_theme_constant_override("shadow_offset_x", 1)
    hint.add_theme_constant_override("shadow_offset_y", 1)
    layer.add_child(hint)

    game_over_panel = Panel.new()
    game_over_panel.visible = false
    game_over_panel.anchor_left = 0.5
    game_over_panel.anchor_right = 0.5
    game_over_panel.anchor_top = 0.5
    game_over_panel.anchor_bottom = 0.5
    game_over_panel.position = Vector2(-190.0, -105.0)
    game_over_panel.size = Vector2(380.0, 210.0)
    layer.add_child(game_over_panel)

    var go_title := Label.new()
    go_title.position = Vector2(78.0, 24.0)
    go_title.text = "GAME OVER"
    go_title.add_theme_font_size_override("font_size", 36)
    go_title.add_theme_color_override("font_color", Color(1.0, 0.25, 0.25))
    game_over_panel.add_child(go_title)

    var retry_btn := Button.new()
    retry_btn.position = Vector2(95.0, 105.0)
    retry_btn.size = Vector2(190.0, 60.0)
    retry_btn.text = "RESTART"
    retry_btn.add_theme_font_size_override("font_size", 24)
    retry_btn.pressed.connect(_restart_game)
    game_over_panel.add_child(retry_btn)

    var top_bar_btn_settings := Button.new()
    top_bar_btn_settings.anchor_left = 1.0
    top_bar_btn_settings.anchor_right = 1.0
    top_bar_btn_settings.position = Vector2(-130.0, 56.0)
    top_bar_btn_settings.size = Vector2(110.0, 40.0)
    top_bar_btn_settings.text = "إعدادات"
    top_bar_btn_settings.pressed.connect(_toggle_settings_menu)
    layer.add_child(top_bar_btn_settings)

    var top_bar_btn_quit := Button.new()
    top_bar_btn_quit.anchor_left = 1.0
    top_bar_btn_quit.anchor_right = 1.0
    top_bar_btn_quit.position = Vector2(-250.0, 56.0)
    top_bar_btn_quit.size = Vector2(110.0, 40.0)
    top_bar_btn_quit.text = "خروج"
    top_bar_btn_quit.pressed.connect(_quit_game)
    layer.add_child(top_bar_btn_quit)

    settings_panel = Panel.new()
    settings_panel.visible = false
    settings_panel.anchor_left = 0.5
    settings_panel.anchor_right = 0.5
    settings_panel.anchor_top = 0.5
    settings_panel.anchor_bottom = 0.5
    settings_panel.position = Vector2(-210.0, -150.0)
    settings_panel.size = Vector2(420.0, 300.0)
    layer.add_child(settings_panel)

    var title_lbl := Label.new()
    title_lbl.position = Vector2(120.0, 18.0)
    title_lbl.text = "إعدادات اللعبة"
    title_lbl.add_theme_font_size_override("font_size", 26)
    settings_panel.add_child(title_lbl)

    var sun_lbl := Label.new()
    sun_lbl.position = Vector2(35.0, 60.0)
    sun_lbl.text = "سطوع الشمس"
    settings_panel.add_child(sun_lbl)

    var sun_slider := HSlider.new()
    sun_slider.position = Vector2(35.0, 85.0)
    sun_slider.size = Vector2(350.0, 24.0)
    sun_slider.min_value = 0.4
    sun_slider.max_value = 3.0
    sun_slider.step = 0.05
    sun_slider.value = 1.45
    sun_slider.value_changed.connect(func(val: float):
        if is_instance_valid(sun_light):
            sun_light.light_energy = val
    )
    settings_panel.add_child(sun_slider)

    var mute_btn := Button.new()
    mute_btn.position = Vector2(35.0, 135.0)
    mute_btn.size = Vector2(165.0, 44.0)
    mute_btn.text = "كتم / تشغيل الصوت"
    mute_btn.pressed.connect(func():
        sound_muted = not sound_muted
        var bus_idx := AudioServer.get_bus_index("Master")
        if bus_idx >= 0:
            AudioServer.set_bus_mute(bus_idx, sound_muted)
    )
    settings_panel.add_child(mute_btn)

    var close_btn := Button.new()
    close_btn.position = Vector2(220.0, 135.0)
    close_btn.size = Vector2(165.0, 44.0)
    close_btn.text = "إغلاق القائمة"
    close_btn.pressed.connect(_toggle_settings_menu)
    settings_panel.add_child(close_btn)

    var quit_menu_btn := Button.new()
    quit_menu_btn.position = Vector2(110.0, 210.0)
    quit_menu_btn.size = Vector2(200.0, 46.0)
    quit_menu_btn.text = "خروج من اللعبة"
    quit_menu_btn.pressed.connect(_quit_game)
    settings_panel.add_child(quit_menu_btn)


func _release_all_controls() -> void:
    for act in ["move_forward", "move_back", "move_left", "move_right", "jump"]:
        Input.action_release(act)
    _reset_joystick()
    if is_instance_valid(player):
        player.call("set_fire_pressed", false)

func _set_main_menu_active(active: bool) -> void:
    is_main_menu = active
    if active:
        _release_all_controls()
    if is_instance_valid(main_menu_layer):
        main_menu_layer.visible = active
    if is_instance_valid(hud_layer_ref):
        hud_layer_ref.visible = not active
    if is_instance_valid(player):
        player.set("is_dead", active)
    if active:
        Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
    if is_instance_valid(spawn_timer):
        if active:
            spawn_timer.stop()
        else:
            spawn_timer.start()


var jungle_root: Node3D
var desert_ground_ref: MeshInstance3D

func _build_sierra_de_chiapas_jungle() -> void:
    if is_instance_valid(jungle_root):
        jungle_root.queue_free()
    jungle_root = Node3D.new()
    jungle_root.name = "SierraDeChiapasJungle"
    jungle_root.position = Vector3(0.0, 0.0, 260.0)
    add_child(jungle_root)

    # Lush mossy jungle ground
    var j_ground := MeshInstance3D.new()
    var j_plane := PlaneMesh.new()
    j_plane.size = Vector2(200.0, 200.0)
    j_plane.subdivide_width = 32
    j_plane.subdivide_depth = 32
    j_ground.mesh = j_plane
    var j_mat := StandardMaterial3D.new()
    j_mat.albedo_color = Color(0.14, 0.30, 0.11)
    j_mat.roughness = 0.92
    j_mat.normal_enabled = true
    j_mat.normal_texture = sand_normal_tex
    j_mat.normal_scale = 1.6
    j_ground.material_override = j_mat
    jungle_root.add_child(j_ground)

    var j_floor := StaticBody3D.new()
    var j_col := CollisionShape3D.new()
    var j_box := BoxShape3D.new()
    j_box.size = Vector3(200.0, 1.0, 200.0)
    j_col.shape = j_box
    j_col.position.y = -0.5
    j_floor.add_child(j_col)
    jungle_root.add_child(j_floor)

    # Mayan stepped stone material (dark mossy stone with PBR normal & AO)
    var mayan_mat := StandardMaterial3D.new()
    mayan_mat.albedo_texture = stone_tex
    mayan_mat.albedo_color = Color(0.36, 0.40, 0.30)
    mayan_mat.normal_enabled = true
    mayan_mat.normal_texture = stone_normal_tex
    mayan_mat.normal_scale = 2.6
    mayan_mat.roughness = 1.0
    mayan_mat.roughness_texture = stone_rough_tex
    mayan_mat.ao_enabled = true
    mayan_mat.ao_texture = stone_ao_tex
    mayan_mat.ao_light_affect = 0.85

    # Mayan Stepped Pyramid Temple (Center-North)
    var pyr_pos := Vector3(0.0, 0.0, -34.0)
    var tiers: int = 5
    for t in range(tiers):
        var w: float = 28.0 - float(t) * 4.4
        var h: float = 2.4
        _add_solid_box(jungle_root, Vector3(w, h, w * 0.85), pyr_pos + Vector3(0.0, float(t) * h + h * 0.5, 0.0), Vector3.ZERO, mayan_mat)
    # Top sanctuary chamber with glowing Mayan altar
    _add_solid_box(jungle_root, Vector3(7.5, 4.2, 6.5), pyr_pos + Vector3(0.0, float(tiers) * 2.4 + 2.1, 0.0), Vector3.ZERO, mayan_mat)
    _add_solid_box(jungle_root, Vector3(8.4, 0.7, 7.4), pyr_pos + Vector3(0.0, float(tiers) * 2.4 + 4.4, 0.0), Vector3.ZERO, shared_gold_mat)

    # Flanking Mayan ruin arches & carved pillars
    for side in [-1.0, 1.0]:
        var sx: float = side * 22.0
        for rz in [-14.0, 8.0, 26.0]:
            _add_solid_box(jungle_root, Vector3(3.4, 7.5, 3.4), Vector3(sx, 3.75, rz), Vector3.ZERO, mayan_mat)
            _add_solid_box(jungle_root, Vector3(4.0, 0.65, 4.0), Vector3(sx, 7.7, rz), Vector3.ZERO, mayan_mat)
            var braz := MeshInstance3D.new()
            var bm := SphereMesh.new()
            bm.radius = 0.35
            bm.height = 0.5
            braz.mesh = bm
            braz.position = Vector3(sx, 8.2, rz)
            var bmat := StandardMaterial3D.new()
            bmat.albedo_color = Color(0.25, 1.0, 0.55)
            bmat.emission_enabled = true
            bmat.emission = Color(0.15, 0.95, 0.45)
            bmat.emission_energy_multiplier = 3.2
            braz.material_override = bmat
            jungle_root.add_child(braz)

    # Dense Jungle Trees (trunks + layered green canopy)
    var trunk_mat := StandardMaterial3D.new()
    trunk_mat.albedo_color = Color(0.24, 0.16, 0.10)
    trunk_mat.roughness = 0.94

    var canopy_mat := StandardMaterial3D.new()
    canopy_mat.albedo_color = Color(0.10, 0.38, 0.11)
    canopy_mat.roughness = 0.78
    canopy_mat.subsurf_scatter_enabled = true
    canopy_mat.subsurf_scatter_strength = 0.55
    canopy_mat.subsurf_scatter_skin_mode = false

    for i in range(68):
        var tx: float = randf_range(-78.0, 78.0)
        var tz: float = randf_range(-72.0, 72.0)
        # Keep spawn & temple walkway clear
        if absf(tx) < 12.0 and tz > -20.0 and tz < 24.0:
            continue
        if Vector2(tx, tz + 34.0).length() < 18.0:
            continue
        var th: float = randf_range(5.2, 9.5)
        var tree := Node3D.new()
        tree.position = Vector3(tx, 0.0, tz)
        jungle_root.add_child(tree)
        _add_solid_cylinder(tree, 0.28, 0.46, th, 8, Vector3(0.0, th * 0.5, 0.0), Vector3.ZERO, trunk_mat)
        for layer_i in range(2):
            var crown := MeshInstance3D.new()
            var cm := SphereMesh.new()
            cm.radius = randf_range(2.2, 3.6) - float(layer_i) * 0.6
            cm.height = cm.radius * 1.15
            crown.mesh = cm
            crown.position = Vector3(randf_range(-0.4, 0.4), th + float(layer_i) * 1.4, randf_range(-0.4, 0.4))
            crown.material_override = canopy_mat
            tree.add_child(crown)

func _apply_selected_map(map_idx: int) -> void:
    selected_map_index = clampi(map_idx, 0, 3)
    if is_instance_valid(sun_light):
        if selected_map_index == 0:
            sun_light.rotation_degrees = Vector3(-12.5, -52.0, 0.0)
            sun_light.light_color = Color(1.0, 0.66, 0.30)
            sun_light.light_energy = 2.15
        elif selected_map_index == 1:
            sun_light.rotation_degrees = Vector3(-22.0, -28.0, 0.0)
            sun_light.light_color = Color(1.0, 0.80, 0.52)
            sun_light.light_energy = 1.95
        elif selected_map_index == 2:
            sun_light.rotation_degrees = Vector3(-9.0, -78.0, 0.0)
            sun_light.light_color = Color(1.0, 0.52, 0.22)
            sun_light.light_energy = 2.35
        else:
            sun_light.rotation_degrees = Vector3(-32.0, -40.0, 0.0)
            sun_light.light_color = Color(0.88, 1.0, 0.80)
            sun_light.light_energy = 1.85
    if is_instance_valid(player):
        if selected_map_index == 0:
            player.global_position = Vector3(0.0, 0.08, 8.0)
        elif selected_map_index == 1:
            player.global_position = Vector3(16.0, 0.08, 4.0)
        elif selected_map_index == 2:
            player.global_position = Vector3(-14.0, 0.08, 18.0)
        else:
            _build_sierra_de_chiapas_jungle()
            player.global_position = Vector3(0.0, 0.15, 272.0)
    if is_instance_valid(bottom_toast_label):
        var names := ["معبد حتشبسوت", "الواحة الصحراوية", "أطلال الأهرامات", "سيريا دي شيابس (الغابة)"]
        bottom_toast_label.text = "الخريطة: " + names[selected_map_index]
        toast_timer = 2.2

func _start_game_with_map() -> void:
    _apply_selected_map(selected_map_index)
    if is_instance_valid(map_select_panel):
        map_select_panel.visible = false
    if is_instance_valid(settings_panel):
        settings_panel.visible = false
    is_paused_menu = false
    _set_main_menu_active(false)
    if get_tree().get_nodes_in_group("enemies").is_empty():
        for i in range(5):
            _spawn_enemy()

func _make_main_menu() -> void:
    main_menu_layer = CanvasLayer.new()
    main_menu_layer.name = "MainMenuLayer"
    main_menu_layer.layer = 30
    main_menu_layer.visible = true
    add_child(main_menu_layer)

    var bg := ColorRect.new()
    bg.anchor_left = 0.0
    bg.anchor_right = 1.0
    bg.anchor_top = 0.0
    bg.anchor_bottom = 1.0
    bg.color = Color(0.08, 0.05, 0.03, 0.72)
    main_menu_layer.add_child(bg)

    var title := Label.new()
    title.anchor_left = 0.5
    title.anchor_right = 0.5
    title.position = Vector2(-260.0, 56.0)
    title.size = Vector2(520.0, 60.0)
    title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    title.text = "SERIOUS SAM - القائمة الرئيسية"
    title.add_theme_font_size_override("font_size", 32)
    title.add_theme_color_override("font_color", Color(1.0, 0.76, 0.34))
    main_menu_layer.add_child(title)

    var btn_map := Button.new()
    btn_map.anchor_left = 0.5
    btn_map.anchor_right = 0.5
    btn_map.position = Vector2(-170.0, 165.0)
    btn_map.size = Vector2(340.0, 64.0)
    btn_map.text = "1. اختيار الخريطة"
    btn_map.add_theme_font_size_override("font_size", 24)
    btn_map.pressed.connect(func():
        if is_instance_valid(map_select_panel):
            map_select_panel.visible = not map_select_panel.visible
            if is_instance_valid(settings_panel):
                settings_panel.visible = false
    )
    main_menu_layer.add_child(btn_map)

    var btn_settings := Button.new()
    btn_settings.anchor_left = 0.5
    btn_settings.anchor_right = 0.5
    btn_settings.position = Vector2(-170.0, 248.0)
    btn_settings.size = Vector2(340.0, 64.0)
    btn_settings.text = "2. الإعدادات"
    btn_settings.add_theme_font_size_override("font_size", 24)
    btn_settings.pressed.connect(func():
        if is_instance_valid(settings_panel):
            settings_panel.visible = not settings_panel.visible
            if is_instance_valid(map_select_panel):
                map_select_panel.visible = false
    )
    main_menu_layer.add_child(btn_settings)

    var btn_quit := Button.new()
    btn_quit.anchor_left = 0.5
    btn_quit.anchor_right = 0.5
    btn_quit.position = Vector2(-170.0, 331.0)
    btn_quit.size = Vector2(340.0, 64.0)
    btn_quit.text = "3. الخروج"
    btn_quit.add_theme_font_size_override("font_size", 24)
    btn_quit.pressed.connect(_quit_game)
    main_menu_layer.add_child(btn_quit)

    map_select_panel = Panel.new()
    map_select_panel.visible = false
    map_select_panel.anchor_left = 0.5
    map_select_panel.anchor_right = 0.5
    map_select_panel.position = Vector2(-230.0, 145.0)
    map_select_panel.size = Vector2(460.0, 368.0)
    main_menu_layer.add_child(map_select_panel)

    var m_title := Label.new()
    m_title.position = Vector2(95.0, 18.0)
    m_title.text = "اختر الخريطة"
    m_title.add_theme_font_size_override("font_size", 26)
    map_select_panel.add_child(m_title)

    var map_defs := [
        {"idx": 0, "label": "معبد حتشبسوت (Golden Hour)", "y": 72.0},
        {"idx": 1, "label": "الواحة الصحراوية", "y": 130.0},
        {"idx": 2, "label": "أطلال الأهرامات", "y": 188.0},
        {"idx": 3, "label": "سيريا دي شيابس (غابة ومعابد مايا)", "y": 246.0}
    ]
    for m in map_defs:
        var mb := Button.new()
        mb.position = Vector2(40.0, float(m["y"]))
        mb.size = Vector2(380.0, 48.0)
        mb.text = str(m["label"])
        var m_idx: int = int(m["idx"])
        mb.pressed.connect(func():
            _apply_selected_map(m_idx)
            _start_game_with_map()
        )
        map_select_panel.add_child(mb)

    var back_btn := Button.new()
    back_btn.position = Vector2(140.0, 308.0)
    back_btn.size = Vector2(180.0, 44.0)
    back_btn.text = "رجوع"
    back_btn.pressed.connect(func(): map_select_panel.visible = false)
    map_select_panel.add_child(back_btn)

func _toggle_settings_menu() -> void:
    if not is_instance_valid(settings_panel):
        return
    is_paused_menu = not settings_panel.visible
    if is_paused_menu:
        _release_all_controls()
    settings_panel.visible = is_paused_menu
    Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if is_paused_menu else Input.MOUSE_MODE_CAPTURED
    if is_instance_valid(player):
        player.set("is_dead", is_paused_menu)

func _quit_game() -> void:
    get_tree().quit()

func _spawn_pickups() -> void:
    var pickup_spots: Array[Dictionary] = [
        {"type": "health", "pos": Vector3(-10.0, 0.55, -8.0), "val": 30},
        {"type": "health", "pos": Vector3(11.0, 0.55, 9.0), "val": 30},
        {"type": "health", "pos": Vector3(-12.0, 0.55, 10.0), "val": 30},
        {"type": "health", "pos": Vector3(12.0, 0.55, -10.0), "val": 30},
        {"type": "health", "pos": Vector3(-36.0, 0.55, -28.0), "val": 35},
        {"type": "health", "pos": Vector3(38.0, 0.55, 32.0), "val": 35},
        {"type": "health", "pos": Vector3(0.0, 0.55, -48.0), "val": 40},
        {"type": "armor", "pos": Vector3(8.0, 0.55, -7.0), "val": 35},
        {"type": "armor", "pos": Vector3(-8.0, 0.55, 7.0), "val": 35},
        {"type": "armor", "pos": Vector3(0.0, 0.55, -14.0), "val": 35},
        {"type": "armor", "pos": Vector3(0.0, 0.55, 14.0), "val": 35},
        {"type": "armor", "pos": Vector3(-34.0, 0.55, 26.0), "val": 40},
        {"type": "armor", "pos": Vector3(35.0, 0.55, -30.0), "val": 40},
        {"type": "armor", "pos": Vector3(0.0, 0.55, 46.0), "val": 45}
    ]
    for spot in pickup_spots:
        var p_type_val: String = str(spot.get("type", "health"))
        var p_pos_val: Vector3 = spot.get("pos", Vector3.ZERO) as Vector3
        var p_amt_val: int = int(spot.get("val", 25))
        _create_pickup_node(p_type_val, p_pos_val, p_amt_val)

func _create_pickup_node(p_type: String, pos: Vector3, amount: int) -> void:
    var area := Area3D.new()
    area.position = pos
    var shape := SphereShape3D.new()
    shape.radius = 1.35
    var col := CollisionShape3D.new()
    col.shape = shape
    area.add_child(col)

    var visual_root := Node3D.new()
    visual_root.name = "PickupVisual"
    area.add_child(visual_root)
    pickup_nodes.append(area)

    var base_mat := StandardMaterial3D.new()
    base_mat.metallic = 0.82
    base_mat.roughness = 0.22
    var glow_mat := StandardMaterial3D.new()
    glow_mat.emission_enabled = true
    glow_mat.emission_energy_multiplier = 3.8

    if p_type == "health":
        base_mat.albedo_color = Color(0.12, 0.38, 0.16)
        glow_mat.albedo_color = Color(0.20, 1.0, 0.35)
        glow_mat.emission = Color(0.15, 0.98, 0.30)
        var crate := MeshInstance3D.new()
        var b := BoxMesh.new()
        b.size = Vector3(0.76, 0.56, 0.76)
        crate.mesh = b
        crate.material_override = base_mat
        visual_root.add_child(crate)

        var cross_h := MeshInstance3D.new()
        var bh := BoxMesh.new()
        bh.size = Vector3(0.46, 0.13, 0.82)
        cross_h.mesh = bh
        cross_h.position = Vector3(0.0, 0.30, 0.0)
        cross_h.material_override = glow_mat
        visual_root.add_child(cross_h)

        var cross_v := MeshInstance3D.new()
        var bv := BoxMesh.new()
        bv.size = Vector3(0.82, 0.13, 0.46)
        cross_v.mesh = bv
        cross_v.position = Vector3(0.0, 0.30, 0.0)
        cross_v.material_override = glow_mat
        visual_root.add_child(cross_v)

        var pad_h := MeshInstance3D.new()
        var bph := BoxMesh.new()
        bph.size = Vector3(0.92, 0.05, 0.92)
        pad_h.mesh = bph
        pad_h.position = Vector3(0.0, -0.32, 0.0)
        pad_h.material_override = glow_mat
        visual_root.add_child(pad_h)
    else:
        base_mat.albedo_color = Color(0.14, 0.28, 0.46)
        glow_mat.albedo_color = Color(0.20, 0.78, 1.0)
        glow_mat.emission = Color(0.15, 0.72, 1.0)
        var plate_main := MeshInstance3D.new()
        var bm := BoxMesh.new()
        bm.size = Vector3(0.78, 0.68, 0.34)
        plate_main.mesh = bm
        plate_main.position = Vector3(0.0, 0.12, 0.0)
        plate_main.material_override = base_mat
        visual_root.add_child(plate_main)

        var core := MeshInstance3D.new()
        var sp := SphereMesh.new()
        sp.radius = 0.24
        sp.height = 0.48
        core.mesh = sp
        core.position = Vector3(0.0, 0.16, 0.19)
        core.material_override = glow_mat
        visual_root.add_child(core)

        var trim_top := MeshInstance3D.new()
        var bt := BoxMesh.new()
        bt.size = Vector3(0.84, 0.08, 0.40)
        trim_top.mesh = bt
        trim_top.position = Vector3(0.0, 0.48, 0.0)
        trim_top.material_override = glow_mat
        visual_root.add_child(trim_top)

    area.body_entered.connect(func(body: Node):
        if body == null or not body.is_in_group("player"):
            return
        var applied: bool = false
        if p_type == "health" and body.has_method("heal_player"):
            applied = bool(body.call("heal_player", amount))
        elif p_type == "armor" and body.has_method("add_armor"):
            applied = bool(body.call("add_armor", amount))
        if applied:
            _show_bottom_toast(("ARMOR %d" % amount) if p_type == "armor" else ("HEALTH +%d" % amount), Color(0.25, 0.78, 1.0) if p_type == "armor" else Color(0.25, 1.0, 0.40))
            if is_instance_valid(pickup_audio):
                pickup_audio.stop()
                pickup_audio.play()
            area.queue_free()
    )
    add_child(area)

func _show_bottom_toast(msg: String, color: Color) -> void:
    if not is_instance_valid(bottom_toast_label):
        return
    bottom_toast_label.text = msg
    bottom_toast_label.add_theme_color_override("font_color", color)
    toast_timer = 1.55

func _spawn_enemy() -> void:
    if is_game_over:
        return
    if get_tree().get_nodes_in_group("enemies").size() >= 16:
        return
    var enemy := CharacterBody3D.new()
    enemy.set_script(ENEMY_SCRIPT)

    var archetype: int = 0
    var roll: float = randf()
    if wave >= 2 and roll > 0.72:
        archetype = 2
    elif roll > 0.38:
        archetype = 1
    enemy.set("archetype", archetype)

    var angle: float = randf() * TAU
    var radius: float = randf_range(15.0, 26.0)
    var ex: float = cos(angle) * radius
    var ez: float = sin(angle) * radius
    enemy.position = Vector3(ex, 0.08, ez)
    enemy.set("player", player)
    enemy.connect("killed", _on_enemy_killed)
    add_child(enemy)
    enemy.add_to_group("enemies")

func _on_weapon_changed(weapon_name: String) -> void:
    if is_instance_valid(weapon_label):
        weapon_label.text = "WEAPON: " + weapon_name

func _on_player_damaged(dmg: int, current_hp: int) -> void:
    player_health = maxi(0, current_hp)
    if is_instance_valid(player) and player.get("armor") != null:
        player_armor = int(player.get("armor"))
    if is_instance_valid(health_label):
        health_label.text = "HP: %d" % player_health
    if is_instance_valid(armor_label):
        armor_label.text = "ARMOR: %d" % player_armor
    hit_flash_alpha = clampf(float(dmg) / 15.0, 0.35, 1.0)
    if player_health <= 0 and not is_game_over:
        is_game_over = true
        if is_instance_valid(player):
            player.set("is_dead", true)
            player.call("set_fire_pressed", false)
        Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
        if is_instance_valid(game_over_panel):
            game_over_panel.visible = true

func _restart_game() -> void:
    get_tree().reload_current_scene()

func _on_enemy_killed(points: int) -> void:
    score += points
    if is_instance_valid(score_label):
        score_label.text = "AMMO: ∞     SCORE: %d" % score
    if get_tree().get_nodes_in_group("enemies").is_empty():
        wave += 1
        if is_instance_valid(wave_label):
            wave_label.text = "WAVE %d" % wave
        var count: int = min(6 + wave * 2, 16)
        for i in range(count):
            _spawn_enemy()
