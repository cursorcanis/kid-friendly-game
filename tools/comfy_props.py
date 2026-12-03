#!/usr/bin/env python3
"""Prop stills for the outdoor floors: trees and bushes for the forest, rocks and
cacti for the desert. Flux.1 Schnell, in the same style line as the figures
(`_comfyui_generated_assets/prompts.json`), so props and characters belong to
one picture. They will stand on the grove and outcrop cells `OutdoorGen` leaves
as obstacles, which draw as plain blocks until then (2026-11-14).

    python3 tools/comfy_props.py _comfyui_generated_assets/_props [--host URL] [--only forest_oak ...] [--fetch]

Writes <out>/<prop>_seed<N>.png. Cut out and scaled with tools/make_sprite.py like
a figure. Stdlib only; shares comfy_ground.py's workflow and collector.
"""
import argparse
import json
import pathlib
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import comfy_ground as cg  # noqa: E402

# The figures' style line with the figure-specific parts taken out: an object
# has no facing and no feet, but must keep the same light, palette and camera.
STYLE = ("Hand-painted gritty textures in the style of late-1990s pre-rendered 3D sprites, muted "
         "desaturated palette of umber, ash grey, moss green, rust and bone, a single warm light from "
         "the top-left, deep shadows. True isometric 2:1 dimetric projection, orthographic, camera about "
         "30 degrees above the ground. A single object, centered, whole object visible from the top of "
         "its crown down to where it meets the ground, on a plain flat mid-grey background, no ground "
         "shadow, no floor, no other objects, no text. Isometric game sprite asset.")

# Projectiles (2026-11-27): seen from the side, pointing right, so the game can
# turn one along its flight; drawn ~14-22 px, so the shape must read when tiny.
SHOT_STYLE = ("Hand-painted gritty textures in the style of late-1990s pre-rendered 3D sprites, a single "
              "warm light from the top-left. Side view, the object lying horizontally and pointing to "
              "the right, centered, small and whole within the frame, bold simple silhouette that reads "
              "at a tiny size, on a plain flat mid-grey background, no ground, no shadow, no other "
              "objects, no text. Game sprite asset.")

# Item icons for the bag (owner, 2026-11-29: "it should have images of the items
# in the appropriate shape"). Shown head-on like an inventory icon, and laid out
# to match the item's footprint in the bag: tall things upright, belts across.
ICON_STYLE = ("Painted inventory icon for a dark fantasy action role-playing game, hand-painted gritty "
              "textures in the style of late-1990s pre-rendered 3D, muted desaturated palette of umber, "
              "ash grey, rust, bone and dull iron, a single warm light from the top-left. A single item, "
              "centered, whole item visible, filling most of the frame, on a plain flat mid-grey "
              "background, no shadow, no hands, no person, no text, no frame.")
UPRIGHT = "Standing upright, vertical, tall and narrow, filling the frame from top to bottom."
ACROSS = "Laid horizontally across the frame, wide and short."

# The Squire and his kid-safe enemies (owner, 2026-12-02): a 7-year-old hero,
# and friendly-cartoon stand-ins for every grotesque monster while he is the
# class in play. Same painted finish, camera and facing as the other figures
# (ART_PIPELINE.md), but a storybook mood instead of gothic horror.
FIGURE_STYLE = ("Isometric top-down view, true isometric 2:1 dimetric projection, camera about 30 degrees "
                "above the ground, orthographic. Classic late-1990s pre-rendered 3D sprite aesthetic, "
                "hand-painted textures, warm storybook fantasy palette with earthy browns, mossy greens and "
                "soft sunlight, a single warm light from the top-left. Single full-body character centered, "
                "facing south-east toward the lower right of the frame, small readable silhouette, clean "
                "edges, friendly and whimsical, not scary, no gore, on a plain flat mid-grey background, no "
                "ground, no shadow, no text. Isometric game sprite asset.")

PROPS = {
    # Seeds 4001-4004 all painted a shiny metal blade (2026-12-03).
    "fig_squire": "A cheerful 7-year-old boy hero with short brunette hair and bright blue eyes, wearing a "
                  "blue-and-white striped collared shirt and khaki shorts with sneakers, holding a homemade "
                  "toy sword in his right hand: two rough-cut planks of raw unpainted brown wood nailed "
                  "together in a cross, clearly wooden with visible wood grain, not metal, no shiny blade, and a dented metal garbage can "
                  "lid as a shield on his left arm, brave determined smile.",
    # Stand-ins, one per monster, keeping each one's size and way of fighting.
    "fig_kid_husk_shambler": "A small green goblin in a patched tunic waving a knobbly wooden club, "
                             "grumpy but silly cartoon face.",
    "fig_kid_bilewretch": "A big fat grumpy giant toad standing upright on its hind legs, warty green skin, "
                          "round belly, puffed cheeks, comical frown.",
    "fig_kid_barbed_slinger": "A mischievous little brown monkey in a tiny vest holding a slingshot and a "
                              "pouch of pebbles, cheeky grin.",
    "fig_kid_fen_warlock": "A small frost imp in a blue hooded cloak holding a twig staff topped with a "
                           "glowing snowflake crystal, puffy cheeks, playful.",
    "fig_kid_gravehound": "A stocky wild boar with bristly brown fur and small tusks, charging pose, "
                          "cartoonish angry eyebrows.",
    "fig_kid_pale_chanter": "A tiny storm sprite with puffy grey cloud hair and little crackling yellow "
                            "sparks between its hands, impish grin, floating cape.",
    "fig_kid_ashmaw": "A huge grumpy brown bear standing on all fours, thick shaggy fur, big paws, "
                      "cartoonish frown, not scary.",
    # "skullcap" painted a skull under the cap on both seeds (2026-11-30).
    "icon_riveted_cap": "A simple empty round iron cap helmet with a leather rim and a row of rivets, "
                        "nobody wearing it, no face.",
    "icon_warded_helm": "A heavy closed iron great helm with a narrow eye slit and faint carved runes.",
    "icon_quilted_jerkin": "A quilted padded cloth jerkin, a sleeveless armour vest, front view. " + UPRIGHT,
    # The first wording painted a whole armoured man on both seeds (2026-11-30).
    "icon_scaled_hauberk": "An empty long coat of overlapping iron scale armour with short sleeves, on its "
                           "own, front view, nobody wearing it, no head, no legs, no person. " + UPRIGHT,
    "icon_hide_gloves": "A pair of rough brown hide leather gloves.",
    "icon_banded_gauntlets": "A pair of iron banded gauntlets with segmented finger plates.",
    "icon_traveller_boots": "A pair of worn brown leather travelling boots, side by side.",
    "icon_plated_greaves": "A pair of iron plated armoured boots, side by side.",
    "icon_corded_belt": "A plain braided cord belt with a small bronze buckle, coiled flat. " + ACROSS,
    "icon_studded_girdle": "A wide leather girdle belt studded with iron rivets and an iron buckle. " + ACROSS,
    "icon_copper_band": "A single plain copper ring, seen at an angle.",
    "icon_jasper_signet": "A single heavy silver signet ring set with a polished red jasper stone.",
    "icon_bone_charm": "A single amulet: a carved bone charm hanging on a leather cord.",
    "icon_notched_hatchet": "A single one-handed battle axe with a notched iron blade on a wooden haft, "
                            "head at the top. " + UPRIGHT,
    "icon_broad_cleaver": "A single broad heavy cleaver sword with a wide chopping blade, point up. " + UPRIGHT,
    "icon_fenwood_dirk": "A single short dagger with a dark wooden grip and a narrow blade, point up. " + UPRIGHT,
    "icon_cinder_rod": "A single short magic wand-staff of charred black wood tipped with a glowing ember "
                       "crystal, tip at the top. " + UPRIGHT,
    "icon_oak_buckler": "A single small round oak wood buckler shield with an iron rim and boss, front view.",
    "icon_cinder_shard": "A single small rough gemstone crystal glowing fiery orange-red.",
    "icon_hoarfrost_shard": "A single small rough gemstone crystal glowing icy pale blue.",
    "icon_stormglass_shard": "A single small rough gemstone crystal glowing electric yellow-white.",
    "icon_ironheart_shard": "A single small rough dark grey metallic gemstone crystal with an iron sheen.",
    # The Squire's starting gear (2026-12-03).
    "icon_play_sword": "A single homemade toy sword made of two rough-cut planks of raw unpainted wood nailed "
                       "together in a cross, visible wood grain and nail heads, point up. " + UPRIGHT,
    "icon_bin_lid": "A single round dented galvanised metal garbage can lid with a handle in the middle, used "
                    "as a shield, front view.",
    "icon_bloodstone_shard": "A single small rough gemstone crystal glowing deep blood red.",
    "shot_stone": "A single jagged slingshot stone with a few rusty iron barbs bound to it by twine, rough "
                  "dark grey flint.",
    "shot_fire": "A single blazing fireball flying to the right: a bright yellow-white molten core and a "
                 "tapering tail of orange and red flame streaming out behind it to the left.",
    "shot_frost": "A single long sharp shard of pale blue ice flying to the right, a pointed crystal "
                  "spike with frosted facets and a faint trail of white frost mist behind it.",
    # The first wording ("a glob ... with a tail") painted slugs and frogs with
    # eyes on all four seeds (2026-11-27); this one asks for liquid only.
    "shot_poison": "A splash of glowing acid-green poison liquid flung through the air to the right, like "
                   "a thrown splash of paint: a round splattering drop of liquid with streaks of spray "
                   "trailing behind it. Pure liquid, abstract, not an animal, not a creature, no eyes, "
                   "no face, no legs.",
    "forest_oak": "A single gnarled old oak tree with a thick twisted trunk, exposed roots and a broad, dense "
                  "dark green canopy with a few autumn-brown leaves.",
    "forest_pine": "A single tall dark fir tree, a narrow dense evergreen cone of deep blue-green needles on "
                   "a rough brown trunk.",
    "forest_bush": "A single low, wide thicket of dark green bramble and fern with a few small grey stones at "
                   "its base.",
    # Six more forest species (2026-11-16, the owner: "about 6 more types").
    # Mature trees first; the growth stages are made from the picked seed with a
    # Klein edit, so a sapling and its full-grown tree are visibly one species.
    "forest_birch": "A single silver birch tree, a slender pale white trunk with black scars and peeling bark, "
                    "a light airy crown of small yellow-green leaves.",
    "forest_willow": "A single old weeping willow tree, a thick leaning trunk and long trailing curtains of "
                     "drooping grey-green leaves that sweep down toward the ground.",
    "forest_yew": "A single ancient yew tree, a massive hollow fluted reddish trunk and a dense, dark, almost "
                  "black-green crown, very old and brooding.",
    "forest_maple": "A single maple tree in autumn, a sturdy grey trunk and a full rounded crown of deep red "
                    "and burnt orange leaves.",
    "forest_deadwood": "A single dead blighted tree, a bare twisted black trunk with jagged broken branches, no "
                       "leaves, pale grey fungus on the bark.",
    "forest_hawthorn": "A single gnarled hawthorn tree, a short crooked thorny trunk and a wind-bent crown of small "
                       "dark green leaves dotted with clusters of dark red berries.",
    "desert_rock": "A single weathered sandstone rock outcrop, layered ochre and rust stone with cracks and "
                   "sharp wind-carved edges.",
    "desert_cactus": "A single tall branching desert cactus with thick ribbed green-grey arms and pale spines, "
                     "standing on a little dry sand.",
    # More desert kinds (2026-11-18): the desert had a rock and a cactus only.
    "desert_boulders": "A single low pile of three rounded, wind-smoothed sandstone boulders in pale ochre and rust, "
                       "cracked and pitted.",
    "desert_spire": "A single tall narrow sandstone hoodoo spire, a column of stacked layered rust and ochre rock "
                    "with a wider cap stone on top, eroded by wind.",
    "desert_bones": "The bleached bones of a huge dead beast half buried in nothing: a horned skull and a curved "
                    "row of rib bones, pale bone white with cracks.",
    "desert_scrub": "A single dry desert shrub, a low tangle of grey-brown thorny twigs with a few tiny dull olive "
                    "leaves, parched and windblown.",
    "desert_barrel": "A single round squat barrel cactus, ribbed and green-grey with long hooked pale spines and a "
                     "small ring of dull red flowers on top.",
    "desert_palm": "A single gnarled desert palm tree, a leaning scaly brown trunk and a ragged crown of dry, "
                   "sun-bleached yellow-green fronds, some hanging dead.",
    # The town's fixtures (2026-11-22), drawn until now as flat coloured boxes.
    "town_stash": "A single heavy iron-bound wooden treasure chest, closed, dark weathered oak with riveted "
                  "iron straps and a big iron lock.",
    "town_trader": "A single hooded travelling merchant in a long patched brown coat standing beside a small "
                   "wooden handcart loaded with sacks, crates, bottles and a hanging lantern.",
    "town_portal": "A single ancient stone archway made of two carved standing stones and a lintel, with a "
                   "swirling violet magical glow filling the opening.",
    # Castle and mountain candidates (2026-11-22): the owner wants castles and
    # mountains as well as forests and deserts. Props first, for picking.
    "castle_pillar": "A single broken ruined castle pillar of pale grey cut stone, cracked and toppled at the "
                     "top, with a few fallen blocks at its base.",
    "castle_banner": "A single tall iron banner pole with a torn, faded dark red heraldic banner hanging from it.",
    "castle_statue": "A single weathered stone statue of an armoured knight on a square plinth, its sword "
                     "broken, moss in the cracks.",
    "mountain_crag": "A single jagged grey granite crag, a tall sharp rock with lichen and a little snow on "
                     "its ledges.",
    "mountain_pine": "A single wind-bent mountain pine tree, twisted trunk, sparse dark needles dusted with "
                     "snow.",
    "mountain_boulder": "A single big rounded grey granite boulder with patches of pale lichen and snow.",
}
SEEDS = (4001, 4002, 4003, 4004)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("out", type=pathlib.Path)
    ap.add_argument("--host", default="http://127.0.0.1:8001")
    ap.add_argument("--only", nargs="+", default=None)
    ap.add_argument("--seeds", nargs="+", type=int, default=list(SEEDS))
    ap.add_argument("--fetch", action="store_true", help="queue nothing; collect what the manifest lists")
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    manifest = a.out / "manifest.json"
    if a.fetch:
        cg.collect(a.out, [j for j in json.loads(manifest.read_text()) if j["host"] == a.host], wait=False)
        return
    jobs = []
    for name in a.only or PROPS:
        for seed in a.seeds:
            prompt = (f"{PROPS[name]} {SHOT_STYLE}" if name.startswith("shot_")
                      else f"{PROPS[name]} {ICON_STYLE}" if name.startswith("icon_")
                      else f"{PROPS[name]} {FIGURE_STYLE}" if name.startswith("fig_")
                      else f"Isometric top-down view. {PROPS[name]} {STYLE}")
            pid = cg.post(a.host, {"prompt": cg.workflow(prompt, seed, 1024, f"props/{name}_seed{seed}")})["prompt_id"]
            # `terrain` is the key comfy_ground's collector names files by.
            jobs.append({"terrain": name, "seed": seed, "prompt": prompt, "prompt_id": pid, "host": a.host,
                         "queued_at": time.strftime("%Y-%m-%d %H:%M:%S")})
            print("queued", name, seed, flush=True)
    old = json.loads(manifest.read_text()) if manifest.exists() else []
    manifest.write_text(json.dumps(old + jobs, indent=1))
    cg.collect(a.out, jobs, wait=True)


if __name__ == "__main__":
    main()
