class_name TileMapShadowManager
extends RefCounted

## Auto-discovers TileMapLayers in a scene, resolves height map atlases by naming
## convention (atlas.png → atlas_height.png), and spawns shadow Sprite2D nodes.
##
## Owned by DirectionalShadowSystem — not a scene node. Call scan() once after the
## shadow system's SubViewport is ready, then use per-cell methods for dynamic updates.

## Cached height atlas textures: String (atlas resource_path) → Texture2D
var _height_atlas_cache: Dictionary = {}

## Active shadow sprites: TileMapLayer → Dictionary[Vector2i, Sprite2D]
var _shadow_casters: Dictionary = {}

## Discovered tilemaps and their source info: TileMapLayer → bool (has at least one height atlas)
var _tracked_tilemaps: Dictionary = {}

## Node2D inside the SubViewport that parents all shadow Sprite2D nodes
var _caster_parent: Node2D


## Run auto-discovery from the scene tree and build all shadow casters.
func scan(caster_parent: Node2D) -> void:
	_caster_parent = caster_parent
	var scene_root := caster_parent.get_tree().current_scene
	if not scene_root:
		return
	var tilemaps := _find_all_tilemaps(scene_root)
	for tilemap: TileMapLayer in tilemaps:
		_discover_height_atlases(tilemap)
	_rebuild_all()


## Clear and recreate shadow casters for ALL tracked tilemaps.
func rebuild() -> void:
	_rebuild_all()


## Rebuild shadow casters for a single TileMapLayer.
## Auto-discovers height atlases if this tilemap wasn't tracked yet.
func rebuild_tilemap(tilemap: TileMapLayer) -> void:
	if not _tracked_tilemaps.has(tilemap):
		_discover_height_atlases(tilemap)
	_clear_tilemap(tilemap)
	if _tracked_tilemaps.get(tilemap, false):
		_build_tilemap(tilemap)


## Create a shadow caster for one cell (e.g. after block placement).
func add_cell(tilemap: TileMapLayer, grid_pos: Vector2i) -> void:
	if not _tracked_tilemaps.has(tilemap):
		_discover_height_atlases(tilemap)
	_create_shadow_caster(tilemap, grid_pos)


## Destroy and recreate one cell's shadow caster (e.g. door open/close).
func refresh_cell(tilemap: TileMapLayer, grid_pos: Vector2i) -> void:
	_remove_shadow_caster(tilemap, grid_pos)
	_create_shadow_caster(tilemap, grid_pos)


## Destroy one cell's shadow caster (e.g. block removal).
func remove_cell(tilemap: TileMapLayer, grid_pos: Vector2i) -> void:
	_remove_shadow_caster(tilemap, grid_pos)


# =============================================================================
# DISCOVERY
# =============================================================================


func _find_all_tilemaps(root: Node) -> Array[TileMapLayer]:
	var result: Array[TileMapLayer] = []
	_collect_tilemaps(root, result)
	return result


func _collect_tilemaps(node: Node, result: Array[TileMapLayer]) -> void:
	if node is TileMapLayer:
		result.append(node)
	for child: Node in node.get_children():
		_collect_tilemaps(child, result)


## Inspect a TileMapLayer's TileSet sources and cache any height atlases found.
func _discover_height_atlases(tilemap: TileMapLayer) -> void:
	var tileset := tilemap.tile_set
	if not tileset:
		_tracked_tilemaps[tilemap] = false
		return

	var has_any := false
	for i: int in tileset.get_source_count():
		var source_id := tileset.get_source_id(i)
		var source := tileset.get_source(source_id) as TileSetAtlasSource
		if not source or not source.texture:
			continue
		var atlas_path := source.texture.resource_path
		if _height_atlas_cache.has(atlas_path):
			has_any = true
			continue
		var height_path := atlas_path.replace(".png", "_height.png")
		if ResourceLoader.exists(height_path):
			_height_atlas_cache[atlas_path] = load(height_path) as Texture2D
			has_any = true
	_tracked_tilemaps[tilemap] = has_any


# =============================================================================
# SHADOW CASTER MANAGEMENT
# =============================================================================


func _rebuild_all() -> void:
	_clear_all()
	for tilemap: TileMapLayer in _tracked_tilemaps:
		if _tracked_tilemaps[tilemap]:
			_build_tilemap(tilemap)


func _build_tilemap(tilemap: TileMapLayer) -> void:
	for grid_pos: Vector2i in tilemap.get_used_cells():
		_create_shadow_caster(tilemap, grid_pos)


func _create_shadow_caster(tilemap: TileMapLayer, grid_pos: Vector2i) -> void:
	if not _caster_parent:
		return

	var tileset := tilemap.tile_set
	if not tileset:
		return

	var source_id := tilemap.get_cell_source_id(grid_pos)
	if source_id < 0:
		return

	var source := tileset.get_source(source_id) as TileSetAtlasSource
	if not source or not source.texture:
		return

	var atlas_path := source.texture.resource_path
	var height_atlas: Texture2D = _height_atlas_cache.get(atlas_path)
	if not height_atlas:
		return

	var atlas_coords := tilemap.get_cell_atlas_coords(grid_pos)
	var region_size := source.texture_region_size
	var tile_w := region_size.x
	var tile_h := region_size.y

	var region := Rect2(atlas_coords.x * tile_w, atlas_coords.y * tile_h, tile_w, tile_h)
	var height_region_tex := AtlasTexture.new()
	height_region_tex.atlas = height_atlas
	height_region_tex.region = region

	var tile_data := source.get_tile_data(atlas_coords, 0)
	var tex_origin := -Vector2(tile_data.texture_origin)

	var sprite := Sprite2D.new()
	sprite.texture = height_region_tex
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_caster_parent.add_child(sprite)
	sprite.global_position = tilemap.to_global(tilemap.map_to_local(grid_pos)) + tex_origin

	if not _shadow_casters.has(tilemap):
		_shadow_casters[tilemap] = {}
	_shadow_casters[tilemap][grid_pos] = sprite


func _remove_shadow_caster(tilemap: TileMapLayer, grid_pos: Vector2i) -> void:
	var tilemap_casters: Dictionary = _shadow_casters.get(tilemap, {})
	var sprite: Sprite2D = tilemap_casters.get(grid_pos)
	if sprite and is_instance_valid(sprite):
		sprite.queue_free()
	tilemap_casters.erase(grid_pos)


func _clear_tilemap(tilemap: TileMapLayer) -> void:
	var tilemap_casters: Dictionary = _shadow_casters.get(tilemap, {})
	for grid_pos: Vector2i in tilemap_casters:
		var sprite: Sprite2D = tilemap_casters[grid_pos]
		if is_instance_valid(sprite):
			sprite.queue_free()
	_shadow_casters[tilemap] = {}


func _clear_all() -> void:
	for tilemap: TileMapLayer in _shadow_casters:
		var tilemap_casters: Dictionary = _shadow_casters[tilemap]
		for grid_pos: Vector2i in tilemap_casters:
			var sprite: Sprite2D = tilemap_casters[grid_pos]
			if is_instance_valid(sprite):
				sprite.queue_free()
	_shadow_casters.clear()
