"""Turn fetched walk-loop frames into review GIFs.

    python tools/walk_gifs.py _comfyui_generated_assets/_walk_overnight

For every `<job>/` folder of `fNNN.png` frames beside a manifest.json, writes
`<job>_big.gif` (cropped, source resolution) and `<job>_game.gif` (scaled so
the figure in the first frame is as tall as its sprite in resources/sprites).

The crop is the union of every frame's figure box, so drift shows as the
figure moving inside a fixed frame rather than being hidden by re-centring.
The last frame is pinned to the first, so it is dropped to keep the loop seam
from stuttering. Needs Pillow.
"""
import json
import pathlib
import sys

from PIL import Image, ImageChops

ROOT = pathlib.Path(__file__).resolve().parent.parent
SPRITES = ROOT / "resources" / "sprites"
FRAME_MS = 60
PAD = 6
THRESHOLD = 28


def figure_box(im: Image.Image) -> tuple[int, int, int, int] | None:
    """Box of pixels that differ from the background, read off the corner."""
    rgb = im.convert("RGB")
    bg = Image.new("RGB", rgb.size, rgb.getpixel((2, 2)))
    diff = ImageChops.difference(rgb, bg).convert("L").point(lambda v: 255 if v > THRESHOLD else 0)
    return diff.getbbox()


def union(boxes: list[tuple[int, int, int, int]]) -> tuple[int, int, int, int]:
    return (min(b[0] for b in boxes), min(b[1] for b in boxes),
            max(b[2] for b in boxes), max(b[3] for b in boxes))


def save_gif(frames: list[Image.Image], path: pathlib.Path) -> None:
    frames[0].save(path, save_all=True, append_images=frames[1:], duration=FRAME_MS, loop=0, disposal=2)


def main() -> None:
    out = pathlib.Path(sys.argv[1])
    jobs = json.loads((out / "manifest.json").read_text())
    for j in jobs:
        src = out / j["job"]
        paths = sorted(src.glob("f*.png"))
        if not paths:
            print(f"missing  {j['job']}")
            continue
        frames = [Image.open(p).convert("RGB") for p in paths][:-1]
        boxes = [b for b in (figure_box(f) for f in frames) if b]
        x0, y0, x1, y1 = union(boxes)
        w, h = frames[0].size
        crop = (max(0, x0 - PAD), max(0, y0 - PAD), min(w, x1 + PAD), min(h, y1 + PAD))
        big = [f.crop(crop) for f in frames]
        save_gif(big, out / f"{j['job']}_big.gif")

        sprite = Image.open(SPRITES / f"{j['fig']}_{j['view']}.png")
        first = boxes[0]
        scale = sprite.height / (first[3] - first[1])
        size = (max(1, round(big[0].width * scale)), max(1, round(big[0].height * scale)))
        save_gif([f.resize(size, Image.LANCZOS) for f in big], out / f"{j['job']}_game.gif")

        drift = max(abs(b[0] - first[0]) + abs(b[2] - first[2]) for b in boxes)
        print(f"{j['job']:34s} frames {len(frames)}  crop {crop[2]-crop[0]}x{crop[3]-crop[1]}  game {size[0]}x{size[1]}  box drift {drift}px")


if __name__ == "__main__":
    main()
