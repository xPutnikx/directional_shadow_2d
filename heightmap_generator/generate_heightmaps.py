"""
Height map generator for isometric 2D shadow casting.

Usage:
  python generate_heightmaps.py --sprite sprites/corn_N.png --output heights/corn_N_height.png --max-height 120
  python generate_heightmaps.py --sprite sprites/wall_se.png --output heights/wall_se_height.png --max-height 162 --wall SE
  python generate_heightmaps.py --batch config.json

Requires: pip install Pillow numpy scipy
"""

from PIL import Image
import numpy as np
from scipy import ndimage
import os
import argparse
import json


def generate_blob_height(sprite_path: str, output_path: str, max_height_px: float,
                         gap_threshold: int = 2, brightness_threshold: int = 15,
                         ground_mode: str = "per_column"):
    """Height within connected blobs.

    ground_mode:
        "per_column" — each column uses its own lowest pixel as ground.
                       Good for fences, walls, wide objects with varying base height.
        "global"     — all columns in a blob share the blob's lowest pixel as ground.
                       Good for crops, trees, organic shapes where parts branch out
                       from a central stem and should inherit its base elevation.
    """
    visual = Image.open(sprite_path).convert("RGBA")
    w, h = visual.size

    # Detect foreground: use alpha if available, otherwise brightness
    alpha = np.array(visual)[:, :, 3]
    if alpha.min() == 255:
        # No alpha channel, use brightness
        rgb = np.array(visual)[:, :, :3]
        brightness = np.max(rgb, axis=2)
        opaque = (brightness > brightness_threshold).astype(np.int32)
    else:
        opaque = (alpha > 25).astype(np.int32)

    if gap_threshold > 0:
        dilated = ndimage.binary_dilation(opaque, structure=np.ones((gap_threshold * 2 + 1, gap_threshold * 2 + 1)))
        labels, num_blobs = ndimage.label(dilated)
        labels = labels * opaque
    else:
        labels, num_blobs = ndimage.label(opaque)

    # Filter noise
    real_blobs = []
    for bid in range(1, num_blobs + 1):
        if (labels == bid).sum() > 30:
            real_blobs.append(bid)

    print(f"  {os.path.basename(sprite_path)}: {len(real_blobs)} blobs, {opaque.sum()} fg pixels, ground={ground_mode}")

    height_img = np.zeros((h, w), dtype=np.uint8)

    for blob_id in real_blobs:
        blob_mask = (labels == blob_id)

        if ground_mode == "global":
            # All columns share the blob's overall lowest opaque pixel
            blob_ground_y = np.max(np.where(blob_mask)[0])
            for x in range(w):
                col = blob_mask[:, x]
                if not col.any():
                    continue
                for y in range(h):
                    if not blob_mask[y, x]:
                        continue
                    ph = max(blob_ground_y - y, 0.0) / max_height_px
                    ph = min(ph, 1.0)
                    height_img[y, x] = int(ph * 255)
        else:
            # Per-column: each column uses its own lowest pixel
            for x in range(w):
                col = blob_mask[:, x]
                if not col.any():
                    continue
                ground_y = np.max(np.where(col)[0])
                for y in range(h):
                    if not blob_mask[y, x]:
                        continue
                    ph = max(ground_y - y, 0.0) / max_height_px
                    ph = min(ph, 1.0)
                    height_img[y, x] = int(ph * 255)

    _save_with_preview(visual, height_img, labels, real_blobs, output_path)
    return height_img


def generate_wall_height(sprite_path: str, output_path: str, max_height_px: float,
                         wall_type: str, tile_w: int = 256, tile_h: int = 512,
                         diamond_top: int = 128, diamond_bottom: int = 384,
                         brightness_threshold: int = 15):
    """Height from diagonal ground line. Use for walls with known orientation."""
    visual = Image.open(sprite_path).convert("RGBA")
    w, h = visual.size

    # Diamond corners
    N = (tile_w // 2, diamond_top)
    E = (tile_w, (diamond_top + diamond_bottom) // 2)
    S = (tile_w // 2, diamond_bottom)
    W = (0, (diamond_top + diamond_bottom) // 2)

    corners = {
        "SE": (S, E), "SW": (S, W),
        "NE": (N, E), "NW": (N, W),
    }

    if wall_type.upper() not in corners:
        raise ValueError(f"wall_type must be one of {list(corners.keys())}, got '{wall_type}'")

    corner_a, corner_b = corners[wall_type.upper()]

    # Detect foreground
    alpha = np.array(visual)[:, :, 3]
    if alpha.min() == 255:
        rgb = np.array(visual)[:, :, :3]
        fg = np.max(rgb, axis=2) > brightness_threshold
    else:
        fg = alpha > 25

    height_img = np.zeros((h, w), dtype=np.uint8)

    ax, ay = corner_a
    bx, by = corner_b

    for y in range(h):
        for x in range(w):
            if not fg[y, x]:
                continue

            x_min = min(ax, bx)
            x_max = max(ax, bx)

            if x < x_min or x > x_max or bx == ax:
                ground_y = 0.0
            else:
                t = (x - ax) / (bx - ax)
                ground_y = ay + t * (by - ay)

            pixel_height = max(ground_y - y, 0.0) / max_height_px
            pixel_height = min(pixel_height, 1.0)
            height_img[y, x] = int(pixel_height * 255)

    _save_with_preview(visual, height_img, None, None, output_path)
    print(f"  {os.path.basename(sprite_path)}: wall {wall_type}")
    return height_img


def generate_flat_height(sprite_path: str, output_path: str, max_height_px: float,
                         brightness_threshold: int = 15):
    """Simple horizontal ground line at lowest opaque pixel. For chests, barrels, etc."""
    visual = Image.open(sprite_path).convert("RGBA")
    w, h = visual.size

    alpha = np.array(visual)[:, :, 3]
    if alpha.min() == 255:
        rgb = np.array(visual)[:, :, :3]
        fg = np.max(rgb, axis=2) > brightness_threshold
    else:
        fg = alpha > 25

    # Find lowest opaque pixel
    ground_y = 0
    for y in range(h - 1, -1, -1):
        if fg[y, :].any():
            ground_y = y
            break

    height_img = np.zeros((h, w), dtype=np.uint8)
    for y in range(h):
        for x in range(w):
            if not fg[y, x]:
                continue
            ph = max(ground_y - y, 0.0) / max_height_px
            ph = min(ph, 1.0)
            height_img[y, x] = int(ph * 255)

    _save_with_preview(visual, height_img, None, None, output_path)
    print(f"  {os.path.basename(sprite_path)}: flat, ground_y={ground_y}")
    return height_img


def _save_with_preview(visual, height_img, labels, real_blobs, output_path):
    h, w = height_img.shape
    os.makedirs(os.path.dirname(output_path), exist_ok=True)

    # Save as grayscale + alpha: height=0 pixels are transparent
    la = np.zeros((h, w, 2), dtype=np.uint8)
    la[:, :, 0] = height_img
    la[:, :, 1] = (height_img > 0).astype(np.uint8) * 255
    Image.fromarray(la, mode="LA").save(output_path)

    # Side-by-side preview
    orig = np.array(visual)[:, :, :3]
    preview = np.zeros((h, w * 2, 3), dtype=np.uint8)
    preview[:, :w, :] = orig
    preview[:, w:w*2, 0] = height_img

    if labels is not None and real_blobs:
        preview = np.zeros((h, w * 3, 3), dtype=np.uint8)
        preview[:, :w, :] = orig
        preview[:, w:w*2, 0] = height_img
        colors = [(255,100,100), (100,255,100), (100,100,255), (255,255,100),
                  (255,100,255), (100,255,255), (200,200,100), (100,200,200)]
        for i, bid in enumerate(real_blobs):
            mask = labels == bid
            c = colors[i % len(colors)]
            for ch in range(3):
                preview[:, w*2:w*3, ch][mask] = c[ch]

    preview_path = output_path.replace(".png", "_preview.png")
    Image.fromarray(preview, "RGB").save(preview_path)


def _process_tile(opaque: np.ndarray, tile_h: int, tile_w: int,
                   max_height_px: float, gap_threshold: int,
                   ground_mode: str) -> np.ndarray:
    """Process a single tile region and return its height map."""
    if gap_threshold > 0:
        struct = np.ones((gap_threshold * 2 + 1, gap_threshold * 2 + 1))
        dilated = ndimage.binary_dilation(opaque, structure=struct)
        labels, num_blobs = ndimage.label(dilated)
        labels = labels * opaque
    else:
        labels, num_blobs = ndimage.label(opaque)

    real_blobs = []
    for bid in range(1, num_blobs + 1):
        if (labels == bid).sum() > 30:
            real_blobs.append(bid)

    tile_height = np.zeros((tile_h, tile_w), dtype=np.uint8)

    for blob_id in real_blobs:
        blob_mask = (labels == blob_id)

        if ground_mode == "global":
            blob_ground_y = np.max(np.where(blob_mask)[0])
            for x in range(tile_w):
                col_mask = blob_mask[:, x]
                if not col_mask.any():
                    continue
                for y in range(tile_h):
                    if not blob_mask[y, x]:
                        continue
                    ph = min(max(blob_ground_y - y, 0.0) / max_height_px, 1.0)
                    tile_height[y, x] = int(ph * 255)
        else:
            for x in range(tile_w):
                col_mask = blob_mask[:, x]
                if not col_mask.any():
                    continue
                ground_y = np.max(np.where(col_mask)[0])
                for y in range(tile_h):
                    if not blob_mask[y, x]:
                        continue
                    ph = min(max(ground_y - y, 0.0) / max_height_px, 1.0)
                    tile_height[y, x] = int(ph * 255)

    return tile_height, len(real_blobs)


def generate_atlas_height(atlas_path: str, output_path: str, max_height_px: float,
                          tile_w: int = 256, tile_h: int = 512,
                          gap_threshold: int = 2, ground_mode: str = "per_column",
                          brightness_threshold: int = 15,
                          tile_overrides: dict = None):
    """Process a full tile atlas, generating height maps per tile cell.

    Output is a single grayscale image at the same dimensions as the atlas,
    so it shares the same UV layout — ready for the displacement shader.

    tile_overrides: dict mapping "col,row" to {"ground_mode": ..., "gap_threshold": ...}
        Tiles not listed use the atlas-level defaults.
    """
    atlas = Image.open(atlas_path).convert("RGBA")
    aw, ah = atlas.size
    cols, rows = aw // tile_w, ah // tile_h
    print(f"Atlas: {aw}x{ah}, Tiles: {cols}x{rows} = {cols * rows} cells")

    if tile_overrides is None:
        tile_overrides = {}

    atlas_arr = np.array(atlas)
    height_atlas = np.zeros((ah, aw), dtype=np.uint8)

    for row in range(rows):
        for col in range(cols):
            x0, y0 = col * tile_w, row * tile_h
            x1, y1 = x0 + tile_w, y0 + tile_h

            tile_rgba = atlas_arr[y0:y1, x0:x1]
            alpha = tile_rgba[:, :, 3]
            if alpha.min() == 255:
                rgb = tile_rgba[:, :, :3]
                opaque = (np.max(rgb, axis=2) > brightness_threshold).astype(np.int32)
            else:
                opaque = (alpha > 25).astype(np.int32)

            if opaque.sum() < 30:
                continue

            # Per-tile overrides
            tile_key = f"{col},{row}"
            overrides = tile_overrides.get(tile_key, {})
            tile_gm = overrides.get("ground_mode", ground_mode)
            tile_gap = overrides.get("gap_threshold", gap_threshold)

            tile_height, blob_count = _process_tile(
                opaque, tile_h, tile_w, max_height_px, tile_gap, tile_gm)

            height_atlas[y0:y1, x0:x1] = tile_height
            mode_tag = f" [{tile_gm}]" if tile_key in tile_overrides else ""
            print(f"  Tile ({col},{row}): {opaque.sum()} fg, {blob_count} blobs, max_h={tile_height.max()}{mode_tag}")

    os.makedirs(os.path.dirname(output_path) or ".", exist_ok=True)
    # Save as grayscale + alpha: height=0 pixels are transparent
    la = np.zeros((ah, aw, 2), dtype=np.uint8)
    la[:, :, 0] = height_atlas
    la[:, :, 1] = (height_atlas > 0).astype(np.uint8) * 255
    Image.fromarray(la, mode="LA").save(output_path)
    print(f"Saved: {output_path}")
    return height_atlas


def batch_from_config(config_path: str):
    """Process multiple sprites/atlases from a JSON config file.

    Example config.json:
    {
        "defaults": {
            "max_height": 162,
            "brightness_threshold": 15,
            "tile_w": 256,
            "tile_h": 512
        },
        "sprites": [
            {"path": "corn.png", "output": "corn_h.png", "type": "blob", "max_height": 120},
            {"path": "wall_se.png", "output": "wall_se_h.png", "type": "wall", "wall_type": "SE", "max_height": 162}
        ],
        "atlases": [
            {"path": "walls_atlas.png", "output": "walls_atlas_h.png", "ground_mode": "per_column"},
            {
                "path": "farm_props_atlas.png", "output": "farm_props_h.png",
                "ground_mode": "per_column",
                "tile_overrides": {
                    "8,0":  {"ground_mode": "global", "gap_threshold": 0},
                    "9,0":  {"ground_mode": "global", "gap_threshold": 0}
                }
            }
        ]
    }
    """
    with open(config_path) as f:
        config = json.load(f)

    defaults = config.get("defaults", {})
    default_max_h = defaults.get("max_height", 162.0)
    default_bt = defaults.get("brightness_threshold", 15)
    default_tw = defaults.get("tile_w", 256)
    default_th = defaults.get("tile_h", 512)
    default_gap = defaults.get("gap_threshold", 2)
    default_gm = defaults.get("ground_mode", "per_column")

    for entry in config.get("sprites", []):
        sprite_type = entry.get("type", "blob")
        path = entry["path"]
        output = entry["output"]
        max_h = entry.get("max_height", default_max_h)
        bt = entry.get("brightness_threshold", default_bt)

        if sprite_type == "blob":
            generate_blob_height(path, output, max_h,
                                 gap_threshold=entry.get("gap_threshold", default_gap),
                                 brightness_threshold=bt,
                                 ground_mode=entry.get("ground_mode", default_gm))
        elif sprite_type == "wall":
            generate_wall_height(path, output, max_h,
                                 wall_type=entry["wall_type"],
                                 tile_w=entry.get("tile_w", default_tw),
                                 tile_h=entry.get("tile_h", default_th),
                                 brightness_threshold=bt)
        elif sprite_type == "flat":
            generate_flat_height(path, output, max_h, brightness_threshold=bt)

    for entry in config.get("atlases", []):
        generate_atlas_height(
            entry["path"], entry["output"],
            max_height_px=entry.get("max_height", default_max_h),
            tile_w=entry.get("tile_w", default_tw),
            tile_h=entry.get("tile_h", default_th),
            gap_threshold=entry.get("gap_threshold", default_gap),
            ground_mode=entry.get("ground_mode", default_gm),
            brightness_threshold=entry.get("brightness_threshold", default_bt),
            tile_overrides=entry.get("tile_overrides", {}),
        )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Generate height maps for isometric shadow casting")
    parser.add_argument("--sprite", help="Path to single sprite PNG")
    parser.add_argument("--atlas", help="Path to atlas PNG (processes per tile cell)")
    parser.add_argument("--output", help="Output height map path")
    parser.add_argument("--max-height", type=float, default=162.0, help="Max height in pixels (default: wall height)")
    parser.add_argument("--type", choices=["blob", "wall", "flat"], default="blob")
    parser.add_argument("--wall-type", choices=["SE", "SW", "NE", "NW"], help="Wall orientation")
    parser.add_argument("--tile-w", type=int, default=256, help="Tile width in atlas")
    parser.add_argument("--tile-h", type=int, default=512, help="Tile height in atlas")
    parser.add_argument("--gap", type=int, default=2, help="Gap threshold for blob detection")
    parser.add_argument("--ground-mode", choices=["per_column", "global"], default="per_column",
                        help="Blob ground detection: per_column (fences/walls) or global (crops/trees)")
    parser.add_argument("--brightness", type=int, default=15, help="Brightness threshold for foreground")
    parser.add_argument("--batch", help="Path to batch config JSON")

    args = parser.parse_args()

    if args.batch:
        batch_from_config(args.batch)
    elif args.atlas and args.output:
        generate_atlas_height(args.atlas, args.output, args.max_height,
                              tile_w=args.tile_w, tile_h=args.tile_h,
                              gap_threshold=args.gap, ground_mode=args.ground_mode,
                              brightness_threshold=args.brightness)
    elif args.sprite and args.output:
        if args.type == "blob":
            generate_blob_height(args.sprite, args.output, args.max_height,
                                 gap_threshold=args.gap, brightness_threshold=args.brightness,
                                 ground_mode=args.ground_mode)
        elif args.type == "wall":
            if not args.wall_type:
                parser.error("--wall-type required for wall type")
            generate_wall_height(args.sprite, args.output, args.max_height,
                                 wall_type=args.wall_type, brightness_threshold=args.brightness)
        elif args.type == "flat":
            generate_flat_height(args.sprite, args.output, args.max_height,
                                 brightness_threshold=args.brightness)
    else:
        parser.print_help()
