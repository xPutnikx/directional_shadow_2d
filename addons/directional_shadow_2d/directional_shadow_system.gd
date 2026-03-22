class_name DirectionalShadowSystem
extends Node2D

## Casts directional sun shadows from TileMapLayers onto the ground.
## Uses a SubViewport to render source silhouettes, then a full-screen
## ray-march shader to project shadows in the sun direction.
##
## Add to group "directional_shadow_system" automatically. Shadow casters
## find the system via this group — no global bus required.

const GROUP_NAME := "directional_shadow_system"
const TileMapShadowManagerScript := preload("res://addons/directional_shadow_2d/tilemap_shadow_manager.gd")

## Sun elevation in degrees. 0 = eastern horizon, 90 = overhead, 180 = western horizon.
@export_range(20.0, 160.0) var sun_elevation: float = 45.0:
	set(value):
		sun_elevation = value
		_update_shadow_uniforms()
## Max wall height in screen pixels — used to derive shadow length from elevation.
@export_range(1.0, 500.0) var wall_height_px: float = 162.0:
	set(value):
		wall_height_px = value
		_update_shadow_uniforms()
@export_range(0.0, 1.0) var shadow_softness: float = 0.8:
	set(value):
		shadow_softness = value
		_update_shadow_uniforms()
@export var shadow_z_index: int = 0
@export var debug_show_mask: bool = false
@export var debug_sliders: bool = false

var _sub_viewport: SubViewport
var _sub_viewport_camera: Camera2D
var _caster_container: Node2D
var _shadow_sprite: Sprite2D
var _shadow_material: ShaderMaterial
var _cast_shader: Shader
var _main_camera: Camera2D
var _tilemap_shadow_manager: RefCounted


func _ready() -> void:
	add_to_group(GROUP_NAME)
	_cast_shader = preload("res://addons/directional_shadow_2d/shaders/shadow_cast.gdshader")
	_tilemap_shadow_manager = TileMapShadowManagerScript.new()
	_main_camera = get_viewport().get_camera_2d()

	if not _main_camera:
		push_warning("DirectionalShadowSystem: no Camera2D found — shadows disabled")
		return

	# Wait a frame so the viewport size is valid
	await get_tree().process_frame
	_setup_sub_viewport()
	_setup_shadow_overlay()
	_update_shadow_uniforms()
	get_tree().root.size_changed.connect(_on_window_resized)
	_tilemap_shadow_manager.scan(_caster_container)
	if debug_sliders:
		_build_debug_ui()


func _process(_delta: float) -> void:
	_sync_camera()


func _setup_sub_viewport() -> void:
	_sub_viewport = SubViewport.new()
	_sub_viewport.transparent_bg = true
	_sub_viewport.size = get_viewport().get_visible_rect().size
	_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_sub_viewport.snap_2d_transforms_to_pixel = true
	_sub_viewport.snap_2d_vertices_to_pixel = true
	add_child(_sub_viewport)

	_sub_viewport_camera = Camera2D.new()
	_sub_viewport_camera.enabled = true
	_sub_viewport.add_child(_sub_viewport_camera)

	_caster_container = Node2D.new()
	_caster_container.y_sort_enabled = true
	_sub_viewport.add_child(_caster_container)



func _setup_shadow_overlay() -> void:
	_shadow_material = ShaderMaterial.new()
	_shadow_material.shader = _cast_shader
	_shadow_material.set_shader_parameter("height_map", _sub_viewport.get_texture())

	if debug_show_mask:
		_shadow_sprite = Sprite2D.new()
		_shadow_sprite.texture = _sub_viewport.get_texture()
		_shadow_sprite.z_index = 100
		_shadow_sprite.z_as_relative = false
		_shadow_sprite.top_level = true
		_shadow_sprite.modulate = Color(1.0, 1.0, 1.0, 1.0)
		add_child(_shadow_sprite)
		return

	_shadow_sprite = Sprite2D.new()
	_shadow_sprite.texture = _sub_viewport.get_texture()
	_shadow_sprite.material = _shadow_material
	_shadow_sprite.z_index = shadow_z_index
	_shadow_sprite.z_as_relative = false
	_shadow_sprite.top_level = true
	add_child(_shadow_sprite)


func _sync_camera() -> void:
	if not _main_camera or not _sub_viewport_camera:
		return
	var cam_center := _main_camera.get_screen_center_position()
	_sub_viewport_camera.global_position = cam_center
	_sub_viewport_camera.zoom = _main_camera.zoom
	if _shadow_sprite:
		_shadow_sprite.global_position = cam_center
		var zoom := _main_camera.zoom
		_shadow_sprite.scale = Vector2(1.0 / zoom.x, 1.0 / zoom.y)
	if _shadow_material:
		_shadow_material.set_shader_parameter("camera_zoom", _main_camera.zoom.x)


func _update_shadow_uniforms() -> void:
	if not _shadow_material:
		return
	# Fixed east-west azimuth. X sign from elevation: <90 = sun east, >90 = sun west.
	var dir := Vector2(1.0, 0.0) if sun_elevation < 90.0 else Vector2(-1.0, 0.0)
	# Shadow length derived from elevation: wall_height / tan(elevation_from_horizon)
	var elev_from_horizon := min(sun_elevation, 180.0 - sun_elevation)
	var elev_rad := deg_to_rad(clamp(elev_from_horizon, 5.0, 85.0))
	var shadow_len := wall_height_px / tan(elev_rad)
	_shadow_material.set_shader_parameter("sun_direction", dir)
	_shadow_material.set_shader_parameter("max_shadow_extent_px", shadow_len)
	_shadow_material.set_shader_parameter("shadow_color", Color(0.0, 0.0, 0.0, 1.0))
	_shadow_material.set_shader_parameter("shadow_softness", shadow_softness)


func _on_window_resized() -> void:
	if _sub_viewport:
		_sub_viewport.size = get_viewport().get_visible_rect().size


# =============================================================================
# PUBLIC API — called by shadow casters and consumers
# =============================================================================


## Returns the TileMapShadowManager for per-cell updates from game code.
func get_tilemap_shadow_manager() -> RefCounted:
	return _tilemap_shadow_manager


## Register a shadow caster sprite into the SubViewport.
func register_shadow_caster(shadow_sprite: Sprite2D) -> void:
	if _caster_container and shadow_sprite and not shadow_sprite.is_inside_tree():
		shadow_sprite.add_to_group("shadow_caster_sprite")
		_caster_container.add_child(shadow_sprite)


## Unregister and free a shadow caster sprite from the SubViewport.
func unregister_shadow_caster(shadow_sprite: Sprite2D) -> void:
	if shadow_sprite and shadow_sprite.is_inside_tree():
		shadow_sprite.get_parent().remove_child(shadow_sprite)
		shadow_sprite.queue_free()



# =============================================================================
# DEBUG UI
# =============================================================================


func _build_debug_ui() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)

	var panel := PanelContainer.new()
	panel.position = Vector2(10, 10)
	layer.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.custom_minimum_size = Vector2(300, 0)
	panel.add_child(vbox)

	# Sun elevation slider
	var elev_label := Label.new()
	elev_label.text = "Sun Elevation: %.0f°" % sun_elevation
	vbox.add_child(elev_label)

	var elev_slider := HSlider.new()
	elev_slider.min_value = 20.0
	elev_slider.max_value = 160.0
	elev_slider.value = sun_elevation
	elev_slider.step = 1.0
	elev_slider.custom_minimum_size = Vector2(280, 20)
	vbox.add_child(elev_slider)

	# Softness slider
	var softness_label := Label.new()
	softness_label.text = "Softness: %.2f" % shadow_softness
	vbox.add_child(softness_label)

	var softness_slider := HSlider.new()
	softness_slider.min_value = 0.0
	softness_slider.max_value = 1.0
	softness_slider.value = shadow_softness
	softness_slider.step = 0.01
	softness_slider.custom_minimum_size = Vector2(280, 20)
	vbox.add_child(softness_slider)

	# Connect signals
	elev_slider.value_changed.connect(func(val: float) -> void:
		sun_elevation = val
		elev_label.text = "Sun Elevation: %.0f°" % val
	)
	softness_slider.value_changed.connect(func(val: float) -> void:
		shadow_softness = val
		softness_label.text = "Softness: %.2f" % val
	)
