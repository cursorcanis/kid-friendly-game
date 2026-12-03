#!/usr/bin/env python3
"""Mirrors a figure's front (south-east) view whose art was painted facing the
wrong way (2026-11-23).

    python tools/flip_front.py <id> [--view front|back]

`ActorSprite.face` assumes every front view faces down-*right* and mirrors it
for leftward movement. The Kestrel's front still, walk and strike were painted
facing down-left, so on screen it faced right while walking left -- the owner
spotted it. This flips the still and every frame of each strip in place (frame
by frame, so the frame order is kept), moves each feet anchor to match, and
rewrites the table.

Needs Pillow (Windows python on this machine).
"""
import argparse
import json
import os
import sys

from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_sprite as ms  # noqa: E402


def res_path(godot_path: str) -> str:
    return os.path.join(ms.ROOT, godot_path.replace("res://", "").replace("/", os.sep))


def flip_still(entry: dict) -> None:
    path = res_path(entry["path"])
    im = Image.open(path).convert("RGBA")
    im.transpose(Image.FLIP_LEFT_RIGHT).save(path)
    entry["feet"] = [round(im.width - entry["feet"][0], 1), entry["feet"][1]]


def flip_strip(entry: dict) -> None:
    path = res_path(entry["path"])
    im = Image.open(path).convert("RGBA")
    n = entry["frames"]
    fw = im.width // n
    out = Image.new("RGBA", im.size, (0, 0, 0, 0))
    for i in range(n):
        frame = im.crop((i * fw, 0, (i + 1) * fw, im.height))
        out.paste(frame.transpose(Image.FLIP_LEFT_RIGHT), (i * fw, 0))
    out.save(path)
    entry["feet"] = [round(fw - entry["feet"][0], 1), entry["feet"][1]]


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("id")
    ap.add_argument("--view", choices=("front", "back"), default="front")
    a = ap.parse_args()
    with open(ms.STATE) as f:
        table = json.load(f)
    view = table[a.id][a.view]
    flip_still(view)
    for key in ("walk", "attack"):
        if key in view:
            flip_strip(view[key])
    view["flipped"] = True
    with open(ms.STATE, "w") as f:
        json.dump(table, f, indent=2)
    ms.write_tres(table)
    print("flipped", a.id, a.view)


if __name__ == "__main__":
    main()
