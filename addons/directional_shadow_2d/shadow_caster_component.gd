class_name ShadowCasterComponent
extends Node2D

## Registers a white silhouette sprite into the DirectionalShadowSystem's SubViewport
## so this object casts shadows through the ray-march shader.
##
## Add as a child of any Node2D that should cast shadows.
## For static objects (props, furniture), set is_static = true.
## For moving objects (characters), set is_static = false.

## The texture to use as the shadow silhouette. If not set, attempts to
## use the parent's texture (works if parent is a Sprite2D).
@export var shadow_texture: Texture2D
## Pre-generated height map texture. Must share the same UV layout as shadow_texture.
@export var height_texture: Texture2D
## Scale of the shadow silhouette relative to the texture.
@export var shadow_scale: Vector2 = Vector2.ONE
## If true, position syncs once and stops. Use for props/furniture.
@export var is_static: bool = true
## Offset applied to the shadow sprite position (for alignment with tile anchors).
var shadow_offset: Vector2 = Vector2.ZERO
## Whether the shadow sprite is centered on its position.
var shadow_centered: bool = true

var _shadow_sprite: Sprite2D
var _shadow_system: DirectionalShadowSystem


func _ready() -> void:
	# Defer registration so the DirectionalShadowSystem has time to initialize
	_register.call_deferred()


func _process(_delta: float) -> void:
	if _shadow_sprite and is_inside_tree():
		_shadow_sprite.global_position = global_position + shadow_offset


func _exit_tree() -> void:
	if _shadow_sprite and _shadow_system:
		_shadow_system.unregister_shadow_caster(_shadow_sprite)
		_shadow_sprite = null


func _register() -> void:
	if not height_texture:
		push_warning("ShadowCasterComponent: no height_texture on %s — skipping" % get_parent().name)
		return

	_shadow_system = _find_shadow_system()
	if not _shadow_system:
		push_warning("ShadowCasterComponent: no DirectionalShadowSystem in group — skipping")
		return

	_shadow_sprite = Sprite2D.new()
	_shadow_sprite.texture = height_texture
	_shadow_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_shadow_sprite.scale = shadow_scale
	_shadow_sprite.centered = shadow_centered
	_shadow_sprite.position = global_position + shadow_offset

	_shadow_system.register_shadow_caster(_shadow_sprite)

	if is_static:
		set_process(false)


func _find_shadow_system() -> DirectionalShadowSystem:
	var nodes := get_tree().get_nodes_in_group(DirectionalShadowSystem.GROUP_NAME)
	if nodes.is_empty():
		return null
	return nodes[0] as DirectionalShadowSystem


## Creates a ShadowCasterComponent from a TileSet atlas source.
## Extracts the tile region texture, creates a matching height map region,
## and reads texture_origin for positioning.
static func create_from_tileset(
	tileset: TileSet,
	source_id: int,
	atlas_coords: Vector2i,
	tile_w: int,
	tile_h: int,
	atlas_texture: Texture2D,
	height_atlas_texture: Texture2D = null
) -> ShadowCasterComponent:
	var source := tileset.get_source(source_id) as TileSetAtlasSource
	if not source:
		return null

	var region := Rect2(
		atlas_coords.x * tile_w,
		atlas_coords.y * tile_h,
		tile_w,
		tile_h
	)

	var region_tex := AtlasTexture.new()
	region_tex.atlas = atlas_texture
	region_tex.region = region

	var height_region_tex: AtlasTexture = null
	if height_atlas_texture:
		height_region_tex = AtlasTexture.new()
		height_region_tex.atlas = height_atlas_texture
		height_region_tex.region = region

	var tile_data := source.get_tile_data(atlas_coords, 0)
	var tex_origin := -Vector2(tile_data.texture_origin)

	var caster := ShadowCasterComponent.new()
	caster.shadow_texture = region_tex
	caster.height_texture = height_region_tex
	caster.is_static = true
	caster.shadow_offset = tex_origin
	return caster
