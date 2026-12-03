#!/usr/bin/env bash
# The Squire's stand-ins, rebuilt from the owner's picks (2026-12-03), in
# stages that each use one model, with ComfyUI told to unload between them --
# alea crashed twice switching models inside one queue.
#   1. Klein: remove the ground slab under each pick (not the monkey, which has none)
#   2. Klein: a back view from each cleaned still
#   3. Wan:   walk and attack clips, front and back, for all seven
set -u
cd "$(dirname "$0")/.."
H=http://127.0.0.1:8001
A=_comfyui_generated_assets
free() { curl -s -m 60 -X POST -H 'Content-Type: application/json' -d '{"unload_models":true,"free_memory":true}' $H/free >/dev/null; sleep 20; }
SLAB="Remove the square ground tile, slab, disc or patch of ground under the creature, so it stands on nothing, on the plain flat light grey background. Keep the creature itself exactly the same: its shape, pose, colours, size, position and the art style."
free
PICKS="kid_husk_shambler:4004 kid_bilewretch:4003 kid_barbed_slinger:4003 kid_fen_warlock:4003 kid_gravehound:4004 kid_pale_chanter:4004 kid_ashmaw:4002"
for c in $PICKS; do
  n=${c%%:*}; s=${c##*:}
  [ "$n" = kid_barbed_slinger ] && continue
  cp -n $A/${n}_se_seed$s.png $A/_squire/${n}_se_seed${s}_slab.png
  python3 tools/comfy_back_view.py $A/_squire/${n}_se_seed${s}_slab.png $n --seed $s --host $H --prompt "$SLAB" --noise 9601 --out $A/${n}_se_seed$s.png 2>&1 | tail -1
done
for c in $PICKS; do
  n=${c%%:*}; s=${c##*:}
  python3 tools/comfy_back_view.py $A/${n}_se_seed$s.png $n --seed $s --host $H 2>&1 | tail -1
done
free
K="kid_husk_shambler kid_bilewretch kid_barbed_slinger kid_fen_warlock kid_gravehound kid_pale_chanter kid_ashmaw"
python3 tools/comfy_walk.py queue $A/_kid_anim2 --host $H --only $K --views se ne --tag _walk 2>&1 | tail -1
python3 tools/comfy_walk.py queue $A/_kid_anim2 --host $H --only $K --views se ne --action attack --length 33 --tag _attack 2>&1 | tail -1
echo "ALL QUEUED"
