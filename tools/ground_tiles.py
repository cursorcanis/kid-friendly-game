"""Turns a top-down ground texture (tools/comfy_ground.py) into isometric ground.

    python tools/ground_tiles.py <texture.png> [--tiles 8] [--preview out.png] [--seamless out.png]

Two steps, both pure image arithmetic:

1. **Seamless.** Flux does not tile. The texture is cross-faded with itself
   rolled by half its size, under a window that is 1 in the middle and 0 at the
   edges, so every edge of the result comes from the *middle* of the original
   and the left edge continues into the right one. Organic grounds (grass,
   sand, cracked clay) hide the blend; anything with a strong straight feature
   would show it.
2. **Isometric.** The texture is taken to cover `--tiles` x `--tiles` game
   tiles. Every screen pixel is mapped back to tile coordinates with the inverse
   of `Iso.tile_to_world` (64 x 32 diamonds) and sampled from the texture
   modulo its size, so the ground is continuous across tiles and repeats only
   every `--tiles` tiles in each direction.

The preview is a patch of that ground at the game's own scale, with the
Warden's and a monster's sprites standing on it, so the grain can be judged
against the figures.

`--atlas resources/tiles/<name>.png` bakes the game's tiles: `--tiles` x
`--tiles` cells of TileAtlas's 64 x 48 cell, each holding the 32 px diamond of
tile (x mod N, y mod N) in the cell's bottom 32 rows. Every diamond samples the
same screen-space projection, so neighbours agree along their shared edge, and
the mask is TileAtlas's own (rows overlap rather than gap). `--gain` scales the
brightness: the game's floors are dark and the gloom darkens them further.

Needs Pillow and numpy (Windows python on this machine).
"""
import argparse
import os

import numpy as np
from PIL import Image

CELL_H = 48          # TileAtlas.CELL_H
DIAMOND_TOP = CELL_H - 32
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SPRITES = os.path.join(ROOT, "resources", "sprites")
TILE_W, TILE_H = 64, 32


def seamless(tex: np.ndarray) -> np.ndarray:
    h, w = tex.shape[:2]
    rolled = np.roll(np.roll(tex, h // 2, axis=0), w // 2, axis=1)
    wy = np.sin(np.linspace(0, np.pi, h))[:, None]
    wx = np.sin(np.linspace(0, np.pi, w))[None, :]
    # A sharpened window keeps the original's own detail over most of the image
    # and confines the blend to a band near the edges and the centre cross.
    win = (np.clip(wy * wx * 1.6, 0, 1) ** 1.5)[..., None]
    return tex * win + rolled * (1 - win)


def project(tex: np.ndarray, tiles: int, size: tuple, origin=(0.0, 0.0)) -> np.ndarray:
    """Screen image of `size` (w, h) looking at the ground; `origin` is the
    screen position of tile (0, 0)."""
    th, tw = tex.shape[:2]
    sw, sh = size
    sy, sx = np.mgrid[0:sh, 0:sw].astype(np.float64)
    sx -= origin[0]
    sy -= origin[1]
    # Iso.tile_to_world: x = (u - v) * TILE_W/2, y = (u + v) * TILE_H/2.
    a = sx / (TILE_W / 2)
    b = sy / (TILE_H / 2)
    u = (a + b) / 2
    v = (b - a) / 2
    px = (np.mod(u, tiles) / tiles * tw)
    py = (np.mod(v, tiles) / tiles * th)
    # Bilinear, wrapping, so the repeat has no seam at the texel level either.
    x0 = np.floor(px).astype(int) % tw
    y0 = np.floor(py).astype(int) % th
    x1 = (x0 + 1) % tw
    y1 = (y0 + 1) % th
    fx = (px - np.floor(px))[..., None]
    fy = (py - np.floor(py))[..., None]
    top = tex[y0, x0] * (1 - fx) + tex[y0, x1] * fx
    bot = tex[y1, x0] * (1 - fx) + tex[y1, x1] * fx
    return top * (1 - fy) + bot * fy


def preview(tex: np.ndarray, tiles: int, path: str) -> None:
    w, h = 640, 400
    # The source is ~1024 px for `tiles` tiles, the screen ~36 px per tile edge,
    # so it is shrunk about 3.5x: box-filter it first so the projection does not
    # alias the fine detail into sparkle.
    small = np.asarray(Image.fromarray(tex.astype(np.uint8)).resize(
        (tiles * 48, tiles * 48), Image.LANCZOS), dtype=np.float64)
    ground = Image.fromarray(np.clip(project(small, tiles, (w, h)), 0, 255).astype(np.uint8))
    for name, at in (("warden_se.png", (250, 230)), ("husk_shambler_se.png", (400, 250)),
                     ("gravehound_se.png", (330, 330))):
        p = os.path.join(SPRITES, name)
        if os.path.exists(p):
            s = Image.open(p).convert("RGBA")
            ground.paste(s, (at[0] - s.width // 2, at[1] - s.height), s)
    ground.save(path)


def diamond_rows():
    """TileAtlas._diamond_rows: the half-open x span of each of the 32 rows."""
    rows = []
    for r in range(TILE_H):
        half = (r + 1) * 2 if r < TILE_H // 2 else (TILE_H - r) * 2
        rows.append((TILE_W // 2 - half, TILE_W // 2 + half))
    return rows


def atlas(tex: np.ndarray, tiles: int, gain: float, path: str) -> None:
    small = np.asarray(Image.fromarray(np.clip(tex, 0, 255).astype(np.uint8)).resize(
        (tiles * 48, tiles * 48), Image.LANCZOS), dtype=np.float64) * gain
    out = np.zeros((CELL_H * tiles, TILE_W * tiles, 4), dtype=np.float64)
    rows = diamond_rows()
    for ty in range(tiles):
        for tx in range(tiles):
            # Screen position of the top-left of this tile's 64 x 32 box: the
            # centre is Iso.tile_to_world(tx, ty).
            cx, cy = (tx - ty) * TILE_W / 2, (tx + ty) * TILE_H / 2
            box = project(small, tiles, (TILE_W, TILE_H), origin=(-(cx - TILE_W / 2) + 0.5, -(cy - TILE_H / 2) + 0.5))
            ox, oy = tx * TILE_W, ty * CELL_H + DIAMOND_TOP
            for r, (a, b) in enumerate(rows):
                out[oy + r, ox + a:ox + b, :3] = box[r, a:b]
                out[oy + r, ox + a:ox + b, 3] = 255
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    Image.fromarray(np.clip(out, 0, 255).astype(np.uint8), "RGBA").save(path)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("texture")
    ap.add_argument("--tiles", type=int, default=8, help="game tiles the texture spans per side")
    ap.add_argument("--preview")
    ap.add_argument("--seamless")
    ap.add_argument("--atlas", help="write the game's tile sheet here (resources/tiles/<name>.png)")
    ap.add_argument("--gain", type=float, default=0.6, help="brightness for --atlas")
    a = ap.parse_args()
    tex = seamless(np.asarray(Image.open(a.texture).convert("RGB"), dtype=np.float64))
    if a.seamless:
        Image.fromarray(np.clip(tex, 0, 255).astype(np.uint8)).save(a.seamless)
    if a.preview:
        preview(tex, a.tiles, a.preview)
        print("preview ->", a.preview)
    if a.atlas:
        atlas(tex, a.tiles, a.gain, a.atlas)
        print("atlas ->", a.atlas, "(%d x %d tiles)" % (a.tiles, a.tiles))


if __name__ == "__main__":
    main()
