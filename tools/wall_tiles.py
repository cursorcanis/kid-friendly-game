#!/usr/bin/env python3
"""Wraps a stone face texture and a wall-top texture onto TileAtlas's raised
wall block, and bakes the game's wall sheet (2026-11-21).

    python tools/wall_tiles.py <face.png> <top.png> --atlas resources/tiles/<name>.png [--preview out.png]

The block is exactly the one `TileAtlas._draw_wall` paints in flat colour: in a
64 x 48 cell, the base diamond sits in the bottom 32 rows, the top diamond is
lifted WALL_LIFT (14) px, and each column between the top's lower edge and the
base's lower edge is face -- the south-east face lit, the south-west face 18%
darker. Here the top samples the top texture in the same continuous screen-space
projection the painted grounds use, and the faces sample the face texture by
screen x (so a run of wall reads as one continuous wall) and by height up the
face. The sheet is 10 x 10 cells, tile (x mod 10, y mod 10), like a ground's.

Needs Pillow and numpy (Windows python on this machine).
"""
import argparse
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ground_tiles as gt  # noqa: E402

TILE_W, TILE_H, CELL_H = 64, 32, 48
DIAMOND_TOP = CELL_H - TILE_H
WALL_LIFT = 14
TILES = 10
# Face texture texels per screen pixel: the face texture covers FACE_SPAN screen
# px across and FACE_HEIGHT px up, so its brick courses come out a few px high.
FACE_SPAN = 256
FACE_HEIGHT = 112
SW_SHADE = 0.82   # TileAtlas: the south-west face is darkened by 0.18
SE_SHADE = 1.0


def column_bottoms(rows):
    bottoms = [-1] * TILE_W
    for r, (a, b) in enumerate(rows):
        for x in range(a, b):
            bottoms[x] = r
    return bottoms


def sample(tex: np.ndarray, x: np.ndarray, y: np.ndarray) -> np.ndarray:
    h, w = tex.shape[:2]
    return tex[np.mod(y.astype(int), h), np.mod(x.astype(int), w)]


def bake(face: np.ndarray, top: np.ndarray, gain: float, face_gain: float, path: str) -> None:
    face = np.asarray(Image.fromarray(np.clip(face, 0, 255).astype(np.uint8)).resize(
        (FACE_SPAN, FACE_HEIGHT), Image.LANCZOS), dtype=np.float64) * face_gain
    small_top = np.asarray(Image.fromarray(np.clip(top, 0, 255).astype(np.uint8)).resize(
        (TILES * 48, TILES * 48), Image.LANCZOS), dtype=np.float64) * gain
    rows = gt.diamond_rows()
    bottoms = column_bottoms(rows)
    out = np.zeros((CELL_H * TILES, TILE_W * TILES, 4), dtype=np.float64)
    for ty in range(TILES):
        for tx in range(TILES):
            cx, cy = (tx - ty) * TILE_W / 2, (tx + ty) * TILE_H / 2
            ox, oy = tx * TILE_W, ty * CELL_H
            # Faces, column by column, from the top diamond's lower edge down to
            # the base diamond's lower edge.
            for x in range(TILE_W):
                bottom = bottoms[x]
                if bottom < 0:
                    continue
                y_top = DIAMOND_TOP - WALL_LIFT + bottom
                y_bot = DIAMOND_TOP + bottom
                ys = np.arange(y_top, y_bot + 1)
                screen_x = cx - TILE_W / 2 + x
                # Height up the face: 0 at the foot. A tile row offset keeps a
                # long wall from repeating one band of courses.
                up = (y_bot - ys) + (tx + ty) * 3
                texel = sample(face, np.full(ys.shape, screen_x * 1.0), FACE_HEIGHT - 1 - np.mod(up, FACE_HEIGHT))
                shade = SE_SHADE if x >= TILE_W // 2 else SW_SHADE
                # A touch darker toward the foot, where the wall meets the floor.
                depth = 1.0 - 0.18 * ((ys - y_top) / max(1, WALL_LIFT))
                out[oy + ys, ox + x, :3] = texel * shade * depth[:, None]
                out[oy + ys, ox + x, 3] = 255
            # The top, lifted, in the ground's continuous projection.
            box = gt.project(small_top, TILES, (TILE_W, TILE_H),
                             origin=(-(cx - TILE_W / 2) + 0.5, -(cy - TILE_H / 2) + 0.5))
            top_y = oy + DIAMOND_TOP - WALL_LIFT
            for r, (a, b) in enumerate(rows):
                out[top_y + r, ox + a:ox + b, :3] = box[r, a:b]
                out[top_y + r, ox + a:ox + b, 3] = 255
            # A thin dark lip along the top's two front edges gives the block a
            # crisp silhouette against the face below it.
            for r, (a, b) in enumerate(rows):
                if r >= TILE_H // 2 - 1:
                    for x in (a, a + 1, b - 2, b - 1):
                        out[top_y + r, ox + x, :3] *= 0.6
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    Image.fromarray(np.clip(out, 0, 255).astype(np.uint8), "RGBA").save(path)


def preview(sheet_path: str, floor_path: str, out: str) -> None:
    """A little room: painted floor, a wall along two sides, a figure."""
    sheet = Image.open(sheet_path).convert("RGBA")
    floor = Image.open(floor_path).convert("RGBA") if floor_path else None
    img = Image.new("RGBA", (640, 400), (20, 18, 22, 255))
    def cell(img_sheet, tx, ty):
        return img_sheet.crop((tx % TILES * TILE_W, ty % TILES * CELL_H, tx % TILES * TILE_W + TILE_W,
                               ty % TILES * CELL_H + CELL_H))
    origin = (320, 40)
    tiles = []
    for ty in range(12):
        for tx in range(12):
            wall = tx == 0 or ty == 0 or (tx == 6 and ty < 5)
            tiles.append((tx + ty, tx, ty, wall))
    for _, tx, ty, wall in sorted(tiles):
        sx = origin[0] + (tx - ty) * TILE_W // 2 - TILE_W // 2
        sy = origin[1] + (tx + ty) * TILE_H // 2 - DIAMOND_TOP - TILE_H // 2
        if wall:
            img.alpha_composite(cell(sheet, tx, ty), (sx, sy))
        elif floor is not None:
            img.alpha_composite(cell(floor, tx, ty), (sx, sy))
    p = os.path.join(gt.SPRITES, "warden_se.png")
    if os.path.exists(p):
        s = Image.open(p).convert("RGBA")
        img.alpha_composite(s, (330 - s.width // 2, 230 - s.height))
    img.save(out)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("face")
    ap.add_argument("top")
    ap.add_argument("--atlas", required=True)
    ap.add_argument("--gain", type=float, default=0.55, help="brightness of the top")
    ap.add_argument("--face-gain", type=float, default=0.62, help="brightness of the faces")
    ap.add_argument("--preview")
    ap.add_argument("--floor", help="a ground sheet to stand the preview room on")
    a = ap.parse_args()
    face = gt.seamless(np.asarray(Image.open(a.face).convert("RGB"), dtype=np.float64))
    top = gt.seamless(np.asarray(Image.open(a.top).convert("RGB"), dtype=np.float64))
    bake(face, top, a.gain, a.face_gain, a.atlas)
    print("atlas ->", a.atlas)
    if a.preview:
        preview(a.atlas, a.floor, a.preview)
        print("preview ->", a.preview)


if __name__ == "__main__":
    main()
