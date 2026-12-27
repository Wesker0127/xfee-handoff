extends CharacterBody3D

# abyss-landmark-01 / 路线 C：真实物理行走控制器（第一期只服务第一层岩台）
# 与自由飞行分离：飞行仍是 fly_camera.gd 的原手感，行走是这个独立 CharacterBody3D。
# 节点原点 = 脚底；相机作为子节点挂在眼高，俯仰只转相机，移动只用 yaw。

@export var walk_speed: float = 3.4
@export var run_speed: float = 6.4
@export var accel: float = 14.0
@export var gravity: float = 26.0
@export var jump_speed: float = 5.2
@export var eye_height: float = 1.65
@export var mouse_sens: float = 0.0024
@export var fall_margin: float = 30.0

var spawn_point: Vector3 = Vector3.ZERO
var active: bool = false
# 自检用：非零时忽略键盘，按给定方向走（--fp-test 的走路测试）
var test_dir: Vector3 = Vector3.ZERO

var _cam: Camera3D
var _yaw: float = 0.0
var _pitch: float = 0.0
var _locked: bool = false
var _hud: Label


func setup(spawn: Vector3) -> void:
    spawn_point = spawn


func set_active(v: bool) -> void:
    active = v
    set_physics_process(v)
    set_process_unhandled_input(v)
    if not v:
        _locked = false
        Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
    if _hud != null:
        _hud.visible = v


func _ready() -> void:
    _cam = get_node_or_null("Cam")
    set_physics_process(active)
    set_process_unhandled_input(active)
    _make_hud()


func _make_hud() -> void:
    var args := OS.get_cmdline_user_args()
    if args.has("--record") or args.has("--shot"):
        return
    var layer := CanvasLayer.new()
    add_child(layer)
    _hud = Label.new()
    _hud.text = "行走模式　右键捕获鼠标　WASD 走　Shift 跑　空格 跳　F 切回飞行"
    _hud.position = Vector2(24.0, 20.0)
    _hud.add_theme_color_override("font_color", Color(0.86, 0.90, 0.88, 0.85))
    _hud.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.8))
    _hud.add_theme_constant_override("shadow_offset_x", 1)
    _hud.add_theme_constant_override("shadow_offset_y", 1)
    layer.add_child(_hud)
    _hud.visible = active


func aim(yaw_deg: float, pitch_deg: float) -> void:
    _yaw = deg_to_rad(yaw_deg)
    _pitch = deg_to_rad(pitch_deg)
    rotation = Vector3(0.0, _yaw, 0.0)
    if _cam != null:
        _cam.rotation = Vector3(_pitch, 0.0, 0.0)


func _unhandled_input(event: InputEvent) -> void:
    if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
        _locked = not _locked
        Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _locked else Input.MOUSE_MODE_VISIBLE
    if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
        _locked = false
        Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
    if event is InputEventMouseMotion and _locked:
        _yaw -= event.relative.x * mouse_sens
        _pitch = clampf(_pitch - event.relative.y * mouse_sens, -1.52, 1.52)
        rotation = Vector3(0.0, _yaw, 0.0)
        if _cam != null:
            _cam.rotation = Vector3(_pitch, 0.0, 0.0)


func reset_to_spawn() -> void:
    # 坠落复位：直接回安全出生点，速度清零。不做渐隐——一期样板区只有几十米见方，瞬移更好判断。
    global_position = spawn_point
    velocity = Vector3.ZERO
    print("WALK_RESET pos=(%.2f,%.2f,%.2f)" % [spawn_point.x, spawn_point.y, spawn_point.z])


func _physics_process(delta: float) -> void:
    if not active:
        return

    if is_on_floor():
        # 贴地时留一点点向下的速度，否则 move_and_slide 会把人从坡面上弹起来
        velocity.y = -0.5
    else:
        velocity.y -= gravity * delta
    if Input.is_key_pressed(KEY_SPACE) and is_on_floor() and test_dir == Vector3.ZERO:
        velocity.y = jump_speed

    var dir := Vector3.ZERO
    if test_dir != Vector3.ZERO:
        dir = test_dir
    else:
        if Input.is_key_pressed(KEY_W):
            dir -= basis.z
        if Input.is_key_pressed(KEY_S):
            dir += basis.z
        if Input.is_key_pressed(KEY_A):
            dir -= basis.x
        if Input.is_key_pressed(KEY_D):
            dir += basis.x
    dir.y = 0.0
    var speed: float = run_speed if Input.is_key_pressed(KEY_SHIFT) else walk_speed
    var want := dir.normalized() * speed if dir.length() > 0.001 else Vector3.ZERO
    velocity.x = move_toward(velocity.x, want.x, accel * speed * delta)
    velocity.z = move_toward(velocity.z, want.z, accel * speed * delta)

    move_and_slide()

    # 坠落复位：低于出生点 fall_margin 就当掉出样板区
    if global_position.y < spawn_point.y - fall_margin:
        reset_to_spawn()

    if _hud != null and _hud.visible:
        _hud.text = "行走模式　地面 %s　海拔 %.1f m　深度 %.0f m　右键捕获鼠标　WASD 走　Shift 跑　空格 跳　F 切回飞行" % [
            "是" if is_on_floor() else "否", global_position.y, -global_position.y]
