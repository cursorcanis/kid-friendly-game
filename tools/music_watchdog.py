#!/usr/bin/env python3
"""Render the kid themes on alea-nvidia overnight, through ComfyUI crashes.

alea's headless ComfyUI dies every few hours with a Windows access violation and
loses its queue (2026-12-02/03). Every five minutes this:

  - restarts ComfyUI silently (through the original project's
    tools/alea_watchdog.py) when it stops answering;
  - when the queue is empty, queues every (piece, seed) whose mp3 is not yet in
    alea's output/music/.

It stops when every piece and seed is there.

    python3 tools/music_watchdog.py --model acestep_v1.5_xl_turbo_bf16.safetensors --tag _xl \\
        --seeds 3001 3002 --only kid_town kid_rooms ...
"""
import argparse
import json
import pathlib
import sys
import time
import urllib.request

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
ORIGINAL = HERE.parent.parent / "_diablo_style_claude_generated_game" / "tools"
sys.path.insert(1, str(ORIGINAL))
import comfy_music as cm  # noqa: E402
import alea_watchdog as w  # noqa: E402

HOST = "http://127.0.0.1:8001"


def log(msg: str) -> None:
    print(time.strftime("%H:%M:%S"), msg, flush=True)


def on_disk() -> set[str]:
    out = w.ssh("dir /b Documents\\ComfyUI\\output\\music")
    return {line.strip() for line in out.splitlines() if line.strip()}


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", nargs="+", required=True)
    ap.add_argument("--seeds", nargs="+", type=int, required=True)
    ap.add_argument("--model", required=True)
    ap.add_argument("--tag", default="")
    a = ap.parse_args()
    wanted = [(name, seed) for seed in a.seeds for name in a.only]
    while True:
        size = w.queue_size()
        if size is None:
            if not w.listening():
                w.restart()
            else:
                w.tunnel()
            continue
        files = on_disk()
        missing = [(n, s) for n, s in wanted
                   if not any(f.startswith(f"{n}_seed{s}{a.tag}") and f.endswith(".mp3") for f in files)]
        if not missing:
            log(f"all {len(wanted)} pieces are on alea's disk")
            return
        if size == 0:
            log(f"queue empty, {len(missing)} missing: queuing")
            for name, seed in missing:
                wf = cm.workflow(cm.PIECES[name], seed, f"music/{name}_seed{seed}{a.tag}", a.model)
                cm.post(HOST, {"prompt": wf})
        time.sleep(300)


if __name__ == "__main__":
    main()
