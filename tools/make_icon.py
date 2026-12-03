"""Item icon for the bag: cut a render out and fit it to the item's footprint.

    python tools/make_icon.py <render.png> <base id> [--matted]

Reads the base's `grid_size` from resources/items/item_bases.tres and writes
resources/icons/items/<base id>.png at PX_PER_CELL a cell -- twice the bag's
34 px cell, so it stays crisp when the panel is scaled up. The item keeps its
proportions and is centred; the rest is transparent. `--matted` takes the
render's own alpha (a BiRefNet matte, tools/matte_stills.py) instead of keying
the grey background, for items the key mistakes for shadow -- see make_sprite.py.

Owner, 2026-11-29: "The inventory only shows text, it should have images of the
items in the appropriate shape to fit the stash capacity."
"""
import argparse
import os
import re
import sys

from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_sprite import cut_out  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BASES = os.path.join(ROOT, "resources", "items", "item_bases.tres")
OUT = os.path.join(ROOT, "resources", "icons", "items")
PX_PER_CELL = 68
# Room left round the item inside its footprint, as a share of a cell.
MARGIN = 0.08


def footprint(base_id):
    text = open(BASES, encoding="utf-8").read()
    m = re.search(r'id = &"%s"(?:(?!\nid = ).)*?grid_size = Vector2i\((\d+), (\d+)\)' % re.escape(base_id), text, re.S)
    if not m:
        raise SystemExit("no base %r with a grid_size in %s" % (base_id, BASES))
    return int(m.group(1)), int(m.group(2))


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("source")
    ap.add_argument("base_id")
    ap.add_argument("--matted", action="store_true")
    a = ap.parse_args()
    w, h = footprint(a.base_id)
    if a.matted:
        cut = Image.open(a.source).convert("RGBA")
        alpha = cut.getchannel("A").point(lambda v: 0 if v < 24 else v)
        cut.putalpha(alpha)
        cut = cut.crop(alpha.getbbox())
    else:
        cut = cut_out(Image.open(a.source).convert("RGB"))
    size = (w * PX_PER_CELL, h * PX_PER_CELL)
    margin = MARGIN * PX_PER_CELL
    scale = min((size[0] - 2 * margin) / cut.width, (size[1] - 2 * margin) / cut.height)
    item = cut.resize((max(1, round(cut.width * scale)), max(1, round(cut.height * scale))), Image.LANCZOS)
    icon = Image.new("RGBA", size, (0, 0, 0, 0))
    icon.alpha_composite(item, ((size[0] - item.width) // 2, (size[1] - item.height) // 2))
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, a.base_id + ".png")
    icon.save(path)
    print("%s: %dx%d cells, item %dx%d in %dx%d -> %s" % (a.base_id, w, h, item.width, item.height,
                                                        size[0], size[1], os.path.relpath(path, ROOT)))


if __name__ == "__main__":
    main()
