#!/usr/bin/env python3
"""Turn a picked ComfyUI image into a game sprite and register it.

    python3 tools/make_sprite.py SOURCE.png ID HEIGHT [--view front|back] [--preview OUT.png]

- SOURCE: a 1024x1024 render on a flat grey background, from
  `_comfyui_generated_assets/` (see ART_PIPELINE.md).
- ID: the class id or monster id the art belongs to, e.g. `emberwright`,
  `husk_shambler`.
- HEIGHT: the on-screen height in pixels. Heroes are 64.

It cuts the figure out, removes any floor shadow the model drew, drops detached
specks, scales the figure to HEIGHT, finds where the feet meet the floor, and
writes `resources/sprites/<id>_<se|ne>.png` and its entry in
`resources/sprites/sprite_table.tres` (a `SpriteTable`), which `ActorSprite`
reads. A .tres and not JSON because Godot exports resources automatically and
plain files only through an export filter.

Needs Pillow (`pip install pillow`). Nothing here runs in the game.

**The cutout.** A flood fill from the image border removes the flat background
and the floor shadow Flux draws despite being asked not to. A shadow is the
background *darkened evenly*: the same tint at 35-100% of its level. That spares
white hair and bone (brighter than the ground) and dark robes (darker than 35%).
On the Emberwright's neutral ground the shadow was instead a cool grey, which is
kept as a second rule. The first version ("any neutral grey") ate the
Emberwright's hair, and a cool-only rule left every warm-ground shadow behind.
Always look at the preview.
"""
import argparse
import json
import os
from collections import deque

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageStat

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SPRITES = os.path.join(ROOT, "resources", "sprites")
TABLE = os.path.join(SPRITES, "sprite_table.tres")
STATE = os.path.join(SPRITES, "sprite_table.json")  # the tool's own record, not read by the game


def background_colour(im):
    w, h = im.size
    samples = [im.getpixel(p) for p in ((2, 2), (w - 3, 2), (2, h - 3), (w - 3, h - 3), (w // 2, 2))]
    return sorted(samples, key=sum)[2]


def cut_out(im, crop=True):
    w, h = im.size
    px = im.load()
    bg = background_colour(im)
    bg_level = max(bg)
    bg_sum = float(sum(bg))
    # Fine texture: how far each pixel stands from a blurred copy of the image.
    # A cast shadow is a smooth gradient and scores near zero even across its
    # soft edge; painted skin and cloth do not. Without this the Barbed
    # Slinger's grey hide read as shadow and went. (A plain min/max range
    # stopped the fill at every shadow's soft edge instead.)
    lum = im.convert("L")
    detail = ImageChops.difference(lum, lum.filter(ImageFilter.GaussianBlur(1.5)))
    texture_map = detail.filter(ImageFilter.MaxFilter(3)).load()

    def removable(x, y):
        c = px[x, y]
        r, g, b = c
        hi, lo = max(c), min(c)
        if hi - lo > 22:
            return False
        if abs(hi - bg_level) <= 9:
            return True                                   # the flat background
        if texture_map[x, y] > 5:
            return False                                  # textured: part of the figure
        # A shadow is the background darkened evenly: same tint, lower level.
        k = sum(c) / bg_sum
        if 0.35 <= k <= 1.0 and all(abs(c[i] - bg[i] * k) <= 7 for i in range(3)):
            return True
        return 50 <= hi <= bg_level - 3 and b - r >= 3    # a cool shadow on a neutral ground

    seen = bytearray(w * h)
    queue = deque((x, y) for x in range(w) for y in (0, h - 1))
    queue.extend((x, y) for y in range(h) for x in (0, w - 1))
    while queue:
        x, y = queue.popleft()
        i = y * w + x
        if seen[i] or not removable(x, y):
            continue
        seen[i] = 1
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < w and 0 <= ny < h and not seen[ny * w + nx]:
                queue.append((nx, ny))
    clear_enclosed_background(px, seen, w, h, removable)
    mask = Image.frombytes("L", (w, h), bytes(0 if s else 255 for s in seen))
    mask = mask.filter(ImageFilter.MinFilter(3)).filter(ImageFilter.GaussianBlur(0.8))
    out = im.convert("RGBA")
    out.putalpha(mask)
    return keep_largest(out, crop)


def clear_enclosed_background(px, seen, w, h, removable, min_area=40):
    """Background or shadow the body closes off -- the gap between a jaw and a
    claw, between two legs -- is unreachable from the border. Any such pocket of
    at least `min_area` pixels goes as well."""
    for y0 in range(h):
        for x0 in range(w):
            if seen[y0 * w + x0] or not removable(x0, y0):
                continue
            pocket = []
            queue = deque([(x0, y0)])
            seen[y0 * w + x0] = 2
            while queue:
                x, y = queue.popleft()
                pocket.append(y * w + x)
                for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                    j = ny * w + nx
                    if 0 <= nx < w and 0 <= ny < h and not seen[j] and removable(nx, ny):
                        seen[j] = 2
                        queue.append((nx, ny))
            keep = 1 if len(pocket) >= min_area else 0
            for j in pocket:
                seen[j] = keep


def keep_largest(im, crop=True):
    """Drops everything not connected to the biggest opaque blob. With crop off
    the image keeps its size, so frames of one clip stay registered."""
    w, h = im.size
    alpha = im.getchannel("A").load()
    label = [0] * (w * h)
    sizes = {}
    count = 0
    for y in range(h):
        for x in range(w):
            if alpha[x, y] > 40 and not label[y * w + x]:
                count += 1
                label[y * w + x] = count
                queue = deque([(x, y)])
                n = 0
                while queue:
                    cx, cy = queue.popleft()
                    n += 1
                    for nx, ny in ((cx + 1, cy), (cx - 1, cy), (cx, cy + 1), (cx, cy - 1)):
                        if 0 <= nx < w and 0 <= ny < h and alpha[nx, ny] > 40 and not label[ny * w + nx]:
                            label[ny * w + nx] = count
                            queue.append((nx, ny))
                sizes[count] = n
    if not sizes:
        raise SystemExit("nothing left after the cutout -- is the background flat grey?")
    keep = max(sizes, key=sizes.get)
    px = im.load()
    for y in range(h):
        for x in range(w):
            mine = label[y * w + x]
            if alpha[x, y] == 0 or mine == keep:
                continue
            near_body = any(
                0 <= x + dx < w and 0 <= y + dy < h and label[(y + dy) * w + x + dx] == keep
                for dx in (-1, 0, 1) for dy in (-1, 0, 1))
            if mine or not near_body:
                px[x, y] = (0, 0, 0, 0)
    return im.crop(im.getchannel("A").getbbox()) if crop else im


def feet_of(im):
    """Where the figure meets the floor: halfway between the leftmost and
    rightmost opaque pixel in the lowest fifth of the figure (the hem and both
    feet), a little above the bottom row. The bottom rows alone hold only the
    forward foot, and a per-row average is dragged sideways by a flared hem. For
    a figure neither rule fits, pass --feet."""
    w, h = im.size
    alpha = im.getchannel("A").load()
    band = max(3, h // 5)
    xs = [x for y in range(h - band, h) for x in range(w) if alpha[x, y] > 100]
    x = (min(xs) + max(xs)) / 2.0 if xs else w / 2
    return round(x, 1), round(h - band * 0.25, 1)


def preview(sprite, path):
    floor = (58, 50, 44)
    zoom = sprite.resize((sprite.width * 3, sprite.height * 3), Image.NEAREST)
    sheet = Image.new("RGB", (sprite.width + zoom.width + 30, zoom.height + 20), floor)
    sheet.paste(sprite, (10, 10), sprite)
    sheet.paste(zoom, (sprite.width + 20, 10), zoom)
    sheet.save(path)


def drop_specks(im, share=0.005):
    """Clears opaque blobs under `share` of the largest one. Unlike
    keep_largest this keeps a real detached part -- a sling's pouch hangs off a
    cord a pixel wide, and the matte may break the cord."""
    w, h = im.size
    alpha = im.getchannel("A").load()
    label = [0] * (w * h)
    blobs = []
    for y in range(h):
        for x in range(w):
            if alpha[x, y] > 40 and not label[y * w + x]:
                label[y * w + x] = len(blobs) + 1
                queue, pixels = deque([(x, y)]), []
                while queue:
                    cx, cy = queue.popleft()
                    pixels.append((cx, cy))
                    for nx, ny in ((cx + 1, cy), (cx - 1, cy), (cx, cy + 1), (cx, cy - 1)):
                        if 0 <= nx < w and 0 <= ny < h and alpha[nx, ny] > 40 and not label[ny * w + nx]:
                            label[ny * w + nx] = len(blobs) + 1
                            queue.append((nx, ny))
                blobs.append(pixels)
    if not blobs:
        raise SystemExit("empty matte")
    biggest = max(len(b) for b in blobs)
    px = im.load()
    for b in blobs:
        if len(b) < biggest * share:
            for x, y in b:
                px[x, y] = (0, 0, 0, 0)
    # Faint haze the matte leaves on the ground reads as a dirty floor tile.
    a = im.getchannel("A").point(lambda v: 0 if v < 16 else v)
    im.putalpha(a)
    return im


def drop_ground(im, chroma, close=0.04, margin=0.015):
    """Clears the grey ground slab a Wan clip sometimes paints under a figure.

    BiRefNet keeps the slab because it is a solid object, not a shadow: the fen
    warlock stands on a grey flagstone and the mireling on a dark plinth with
    grass stalks. What separates them is colour. The slab, its shadow and the
    stalks are neutral (max-min of RGB under ~8), the bodies are brown and green.
    But a body has neutral patches too -- the mireling's hair, the warlock's
    robe -- so the rule is not "drop grey". It is "drop grey outside the body":
    the coloured pixels are closed by `close` px and hole-filled into a
    silhouette, grown by `margin` so the outline is not nibbled, and only
    what lies outside that is cleared. Both are shares of the figure's height,
    since a still is cut at 1024 px and a walk frame at 400: a fixed 6 px
    nibbled the still's hair. Opt-in per clip (`--ground-chroma`): a
    grey figure such as the slinger would lose its hide."""
    w, h = im.size
    px = im.load()
    core = Image.new("L", (w, h), 0)
    cp = core.load()
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a > 40 and max(r, g, b) - min(r, g, b) >= chroma:
                cp[x, y] = 255
    # The stalks' edges carry a little colour, so they enter `core` as thin
    # islands, and closing would weld them to the body. Drop the islands first:
    # a body part is never under 5% of the body.
    blobs = Image.new("RGBA", (w, h), (255, 255, 255, 0))
    blobs.putalpha(core)
    core = drop_specks(blobs, share=0.05).getchannel("A")
    box = im.getchannel("A").getbbox()
    tall = (box[3] - box[1]) if box else h
    close, margin = max(2, round(close * tall)), max(1, round(margin * tall))
    k = 2 * close + 1
    shape = core.filter(ImageFilter.MaxFilter(k))
    padded = Image.new("L", (w + 2, h + 2), 0)
    padded.paste(shape, (1, 1))
    ImageDraw.floodfill(padded, (0, 0), 128)
    shape = padded.crop((1, 1, w + 1, h + 1)).point(lambda v: 0 if v == 128 else 255)
    shape = shape.filter(ImageFilter.MinFilter(k)).filter(ImageFilter.MaxFilter(2 * margin + 1))
    im.putalpha(ImageChops.multiply(im.getchannel("A"), shape))
    return drop_specks(im, share=0.05)


def check_matte_source(matte, raw, path, limit=8.0):
    """Refuse a matte that was not cut from the frame beside it.

    BiRefNet keeps the figure's pixels as they were, so under the matte's opaque
    pixels the two images agree to within a level or two. A matte from another
    clip disagrees by 40-60. This is what would have caught 11 of 24 walk strips
    carrying another figure's frames (see comfy_matte.py) -- the strips looked
    plausible at a glance, since most of them still held a walking figure."""
    if matte.size != raw.size:
        raise SystemExit("%s is %s but its frame is %s: not matted from it" % (path, matte.size, raw.size))
    opaque = matte.getchannel("A").point(lambda a: 255 if a > 200 else 0)
    diff = ImageChops.difference(matte.convert("RGB"), raw).convert("L")
    stat = ImageStat.Stat(diff, opaque)
    if stat.count[0] and stat.mean[0] > limit:
        raise SystemExit("%s does not match its frame (mean difference %.0f under the figure, limit %.0f): "
                         "it was matted from another clip; delete it and re-run comfy_matte.py"
                         % (path, stat.mean[0], limit))


def drop_wisp(im, top=0.3, lightness=125, chroma=30, size=40):
    """Clears a wisp of pale grey smoke the clip drew off the figure's head.

    A blob of light, colourless pixels (mean RGB above `lightness`, max-min under
    `chroma`) in the top `top` share of the figure, at least `size` pixels and
    touching the background. The Ashmaw's back clips grew one on the crown
    (2026-11-09); in most frames it floats free and drop_specks takes it, but
    when it touches the head it is part of the body blob. Red spikes and dark
    fur are kept by the colour test, and pale tusks by the position."""
    box = im.getchannel("A").getbbox()
    if box is None:
        return im
    w, h = im.size
    limit = box[1] + (box[3] - box[1]) * top
    px = im.load()

    def pale(x, y):
        r, g, b, a = px[x, y]
        return a > 40 and y < limit and (r + g + b) / 3 > lightness and max(r, g, b) - min(r, g, b) < chroma

    seen = set()
    for y in range(box[1], min(h, int(limit) + 1)):
        for x in range(box[0], box[2]):
            if (x, y) in seen or not pale(x, y):
                continue
            blob, queue, edge = [], deque([(x, y)]), False
            seen.add((x, y))
            while queue:
                cx, cy = queue.popleft()
                blob.append((cx, cy))
                for nx, ny in ((cx + 1, cy), (cx - 1, cy), (cx, cy + 1), (cx, cy - 1)):
                    if not (0 <= nx < w and 0 <= ny < h):
                        continue
                    if px[nx, ny][3] <= 40:
                        edge = True
                    elif (nx, ny) not in seen and pale(nx, ny):
                        seen.add((nx, ny))
                        queue.append((nx, ny))
            if edge and len(blob) >= size:
                for bx, by in blob:
                    px[bx, by] = (0, 0, 0, 0)
    return im


def walk_frame(frames_dir, name, ground_chroma=None, specks=0.005, wisp=False):
    """One frame, cut out: BiRefNet's matte from tools/comfy_matte.py when
    `matte/` exists, otherwise the colour cutout. Prefer the matte -- on a
    400 px Wan frame the colour cutout cannot tell grey skin from the floor
    shadow (see comfy_matte.py)."""
    matte = os.path.join(frames_dir, "matte", name)
    if os.path.exists(matte):
        m = Image.open(matte).convert("RGBA")
        check_matte_source(m, Image.open(os.path.join(frames_dir, name)).convert("RGB"), matte)
        m = drop_specks(m, specks)
        if wisp:
            m = drop_specks(drop_wisp(m), specks)
        return drop_ground(m, ground_chroma) if ground_chroma else m
    return cut_out(Image.open(os.path.join(frames_dir, name)).convert("RGB"), crop=False)


def cut_walk(frames_dir, height, ground_chroma=None, span=None, specks=0.005, wisp=False):
    """A walk loop's frames, cut out and scaled alike, packed side by side.
    `span` = (first, last), inclusive, keeps only those frames instead (an
    attack's strike, without the clip's slow wind-in and settle).

    Every frame gets the same crop (the union of all their figure boxes) and the
    same scale (the one that makes the *first* frame's figure `height` tall), so
    the figure moves inside the strip instead of each frame being re-fitted --
    re-fitting would make it swell and jitter as the legs open and close. The
    first and last frames are both pinned to the still, so the last is dropped
    to keep the seam from stuttering. The feet are read off the first frame."""
    paths = sorted(p for p in os.listdir(frames_dir) if p.startswith("f") and p.endswith(".png"))
    paths = paths[span[0]:span[1] + 1] if span else paths[:-1]
    if len(paths) < 2:
        raise SystemExit("no fNNN.png frames in " + frames_dir)
    matted = [p for p in paths if os.path.exists(os.path.join(frames_dir, "matte", p))]
    if matted and len(matted) != len(paths):
        raise SystemExit("%d of %d frames matted; finish tools/comfy_matte.py first" % (len(matted), len(paths)))
    cuts = [walk_frame(frames_dir, p, ground_chroma, specks, wisp) for p in paths]
    boxes = [c.getchannel("A").getbbox() for c in cuts]
    box = (min(b[0] for b in boxes), min(b[1] for b in boxes), max(b[2] for b in boxes), max(b[3] for b in boxes))
    first = boxes[0]
    scale = height / (first[3] - first[1])
    size = (max(1, round((box[2] - box[0]) * scale)), max(1, round((box[3] - box[1]) * scale)))
    strip = Image.new("RGBA", (size[0] * len(cuts), size[1]), (0, 0, 0, 0))
    for i, c in enumerate(cuts):
        strip.paste(c.crop(box).resize(size, Image.LANCZOS), (i * size[0], 0))
    fx, fy = feet_of(cuts[0].crop(first))
    feet = (round((fx + first[0] - box[0]) * scale, 1), round((fy + first[1] - box[1]) * scale, 1))
    return strip, len(cuts), feet


# The strips a view can carry beside its still, in the order the .tres lists them.
ANIMATIONS = ("walk", "attack")
# front/back are the south-east and north-east views, mirrored for the west;
# front_w/back_w are optional unmirrored west views (2026-12-05, the Squire:
# a mirror puts his sword in the wrong hand).
# front_s / back_n are optional views facing the camera and facing straight away,
# for walking straight down or up the screen (2026-12-07, the Squire: the
# diagonals looked wrong heading straight down).
VIEWS = ("front", "back", "front_w", "back_w", "front_s", "back_n")
SUFFIX = {"front": "se", "back": "ne", "front_w": "sw", "back_w": "nw", "front_s": "s", "back_n": "n"}


def write_tres(table):
    def view(v):
        text = '"feet": Vector2(%s, %s), "path": "%s"' % (v["feet"][0], v["feet"][1], v["path"])
        for key in ANIMATIONS:
            if key in v:
                w = v[key]
                loop = ', "loop": %s' % w["loop"] if "loop" in w else ""
                text += ', "%s": {"feet": Vector2(%s, %s), "frames": %d%s, "path": "%s"}' % (
                    key, w["feet"][0], w["feet"][1], w["frames"], loop, w["path"])
        return "{" + text + "}"
    lines = []
    for sid, entry in table.items():
        views = ", ".join('"%s": %s' % (k, view(entry[k])) for k in VIEWS if k in entry)
        lines.append('&"%s": {%s}' % (sid, views))
    with open(TABLE, "w") as f:
        f.write('[gd_resource type="Resource" script_class="SpriteTable" format=3]\n\n')
        f.write('[ext_resource type="Script" path="res://scripts/view/sprite_table.gd" id="1"]\n\n')
        f.write('[resource]\nscript = ExtResource("1")\n')
        f.write("entries = {\n" + ",\n".join(lines) + "\n}\n")


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("source")
    ap.add_argument("id")
    ap.add_argument("height", type=int)
    ap.add_argument("--view", choices=VIEWS, default="front")
    ap.add_argument("--loop-heights", type=float, metavar="H",
                    help="with --walk, the ground one loop covers in body heights, measured off the "
                         "clip's own feet (default: the game's LOOP_HEIGHTS, 1.0)")
    ap.add_argument("--preview")
    ap.add_argument("--feet", help="override the anchor, X,Y in sprite pixels")
    ap.add_argument("--walk", metavar="FRAMES_DIR",
                    help="instead of SOURCE's still, add the walk loop in this folder of fNNN.png "
                         "frames to the view (SOURCE is recorded as where the loop came from)")
    ap.add_argument("--attack", metavar="FRAMES_DIR",
                    help="like --walk, but the view's attack: plays once per swing (needs --span)")
    ap.add_argument("--span", metavar="FIRST:LAST",
                    help="with --attack, the frames to keep, inclusive: from the last frame at rest "
                         "before the wind-up to the first one back at rest")
    ap.add_argument("--specks", type=float, default=0.005, metavar="SHARE",
                    help="with --walk/--attack, clear detached blobs under SHARE of the body "
                         "(default 0.005); raise it to 0.05 for a wisp of smoke the clip drew")
    ap.add_argument("--wisp", action="store_true",
                    help="with --walk/--attack, clear a pale smoke wisp off the head (see drop_wisp)")
    ap.add_argument("--matted", action="store_true",
                    help="the source is already cut out (an RGBA matte from BiRefNet): keep its alpha "
                         "instead of keying the background. For dark-grey or pale subjects the key "
                         "mistakes for shadow -- the projectile stones lost their top faces (2026-11-27)")
    ap.add_argument("--ground-chroma", type=int, metavar="T",
                    help="clear a painted ground slab, i.e. pixels greyer than T "
                         "(max-min of RGB) outside the coloured body; see drop_ground")
    args = ap.parse_args()
    if args.walk or args.attack:
        add_walk(args)
        return

    if args.matted:
        cut = Image.open(args.source).convert("RGBA")
        alpha = cut.getchannel("A").point(lambda v: 0 if v < 24 else v)   # the matte's faint haze
        cut.putalpha(alpha)
        cut = cut.crop(alpha.getbbox())
    else:
        cut = cut_out(Image.open(args.source).convert("RGB"))
    if args.ground_chroma:
        cut = drop_ground(cut, args.ground_chroma)
        cut = cut.crop(cut.getchannel("A").getbbox())
    sprite = cut.resize((max(1, round(cut.width * args.height / cut.height)), args.height), Image.LANCZOS)
    os.makedirs(SPRITES, exist_ok=True)
    name = "%s_%s.png" % (args.id, SUFFIX[args.view])
    sprite.save(os.path.join(SPRITES, name))

    table = {}
    if os.path.exists(STATE):
        with open(STATE) as f:
            table = json.load(f)
    entry = table.setdefault(args.id, {})
    feet = tuple(float(v) for v in args.feet.split(",")) if args.feet else feet_of(sprite)
    kept = {k: v for k, v in entry.get(args.view, {}).items() if k in ANIMATIONS}  # re-cutting a still keeps its strips
    entry[args.view] = {"path": "res://resources/sprites/" + name, "feet": list(feet),
                        "source": os.path.relpath(os.path.abspath(args.source), ROOT).replace(os.sep, "/")}
    if args.ground_chroma:
        entry[args.view]["ground_chroma"] = args.ground_chroma
    entry[args.view].update(kept)
    table = dict(sorted(table.items()))
    with open(STATE, "w") as f:
        json.dump(table, f, indent=2)
        f.write("\n")
    write_tres(table)
    if args.preview:
        preview(sprite, args.preview)
    print("%s %s: %dx%d, feet %s -> %s" % (args.id, args.view, sprite.width, sprite.height, feet, name))


def add_walk(args):
    with open(STATE) as f:
        table = json.load(f)
    entry = table.get(args.id, {}).get(args.view)
    if entry is None:
        raise SystemExit("%s has no %s still yet; make that first" % (args.id, args.view))
    key, frames_dir = ("attack", args.attack) if args.attack else ("walk", args.walk)
    span = None
    if key == "attack" and not args.span:
        raise SystemExit("--attack needs --span FIRST:LAST")
    if args.span:
        # With --walk, the frames that are actually walking: a clip that stands
        # still at either end makes the figure glide (2026-12-05).
        span = tuple(int(v) for v in args.span.split(":"))
    strip, frames, feet = cut_walk(frames_dir, args.height, args.ground_chroma, span, args.specks, args.wisp)
    name = "%s_%s_%s.png" % (args.id, SUFFIX[args.view], key)
    strip.save(os.path.join(SPRITES, name))
    entry[key] = {"path": "res://resources/sprites/" + name, "feet": list(feet), "frames": frames,
                  "source": os.path.relpath(os.path.abspath(frames_dir), ROOT).replace(os.sep, "/")}
    if span:
        entry[key]["span"] = list(span)
    if key == "walk" and args.loop_heights:
        entry[key]["loop"] = args.loop_heights
    if args.wisp:
        entry[key]["wisp"] = True
    if args.specks != 0.005:
        entry[key]["specks"] = args.specks
    if args.ground_chroma:
        entry[key]["ground_chroma"] = args.ground_chroma
    with open(STATE, "w") as f:
        json.dump(table, f, indent=2)
        f.write("\n")
    write_tres(table)
    if args.preview:
        preview(strip.crop((0, 0, strip.width // frames * 6, strip.height)), args.preview)
    print("%s %s %s: %d frames of %dx%d, feet %s -> %s" % (
        args.id, args.view, key, frames, strip.width // frames, strip.height, feet, name))


if __name__ == "__main__":
    main()
