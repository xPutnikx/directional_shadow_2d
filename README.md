# Directional Shadow 2D

A Godot 4.x addon that casts directional sun shadows from sprites using a SubViewport + ray-march shader.

## How It Works

1. **Shadow mask**: Shadow casters register sprite silhouettes into a SubViewport, rendered as grayscale (brightness = object height).
2. **Ray march**: A full-screen shader marches each pixel toward the sun direction through the mask. If it hits an occluder, the pixel is painted as shadow. Taller objects cast longer shadows.
3. **Shadow casters**: Individual sprites (walls, furniture, props, characters) register into the SubViewport via `ShadowCasterComponent`. For TileMapLayers, `TileMapShadowManager` auto-discovers layers and creates per-cell casters automatically.

## Setup

1. Enable the plugin in **Project > Project Settings > Plugins**.
2. Add a `DirectionalShadowSystem` node to your scene.
3. Adjust `sun_elevation`, `wall_height_px`, `shadow_softness`, and other exports to taste.

## Adding Shadow Casters

For objects that should cast shadows (furniture, props, characters):

1. Add a `ShadowCasterComponent` as a child of the node that should cast shadows.
2. Set `height_texture` to the pre-generated height map texture.
3. Set `is_static = true` for props/furniture, `false` for moving objects.

The component finds the `DirectionalShadowSystem` automatically via group lookup — no configuration needed.

### Programmatic Creation

```gdscript
var caster := ShadowCasterComponent.create_from_tileset(
    tileset, source_id, atlas_coords, tile_w, tile_h, atlas_texture, height_atlas_texture
)
node.add_child(caster)
```

### TileMap Shadow Manager

`TileMapShadowManager` auto-discovers all TileMapLayers in the scene and creates per-cell shadow casters for any source that has a matching height map atlas. Height maps are resolved by naming convention: `atlas.png` → `atlas_height.png`.

Runs automatically inside `DirectionalShadowSystem` — no configuration needed. For dynamic tile changes (block placement, door open/close), game code can call per-cell methods via `DirectionalShadowSystem.get_tilemap_shadow_manager()`.

## Height Map Generation

Pre-generated grayscale height maps encode object height per pixel (white = tall, black = ground). The Python generator in `heightmap_generator/` creates these from sprite atlases.

### Requirements

```bash
pip install Pillow numpy scipy
```

### Generation Modes

- **blob** — Per-column ground detection. Each column's lowest opaque pixel is ground. Good for fences, walls, wide objects with varying base height. Use `ground_mode: "global"` for crops/trees where parts branch from a central stem.
- **wall** — Diagonal ground line from isometric diamond corners. For walls with known orientation (SE, SW, NE, NW).
- **flat** — Horizontal ground at the lowest opaque pixel. For chests, barrels, simple props.

### Usage

```bash
# Single sprite
python generate_heightmaps.py --sprite sprites/corn.png --output heights/corn.png --max-height 120 --type blob

# Wall with orientation
python generate_heightmaps.py --sprite sprites/wall_se.png --output heights/wall_se.png --max-height 162 --type wall --wall-type SE

# Atlas (processes per tile cell)
python generate_heightmaps.py --atlas atlas.png --output atlas_height.png --max-height 162

# Batch from config
python generate_heightmaps.py --batch batch_config.json
```

### Batch Config

See `batch_config.json` for the project's atlas configuration and `example_config.json` for the full schema including per-sprite and per-tile override options.

## Exports

| Export | Type | Default | Description |
|--------|------|---------|-------------|
| `sun_elevation` | `float` | `45.0` | Sun elevation in degrees (20–160) |
| `wall_height_px` | `float` | `162.0` | Max wall height in pixels (derives shadow length) |
| `shadow_softness` | `float` | `0.8` | Fade-out at shadow edges (0–1) |
| `shadow_z_index` | `int` | `0` | Z-index of the shadow overlay |
| `debug_show_mask` | `bool` | `false` | Show the raw shadow mask (red overlay) |
| `debug_sliders` | `bool` | `false` | Show runtime sliders for tuning |

## Key Design Decisions

- **Height maps are pre-generated**, not computed at runtime. Avoids iso slope / ground fraction issues.
- **Ray-march shader** searches toward the sun to find occluders whose shadow reaches each pixel.
- **Per-column ground detection** works for most sprites. Wall mode handles diagonal baselines.
- **SubViewport compositing** prevents shadow overlap darkening at tile seams.

## Requirements

- Godot 4.x
- A Camera2D in the scene (the shadow overlay tracks it)
