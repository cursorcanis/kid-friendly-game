#!/usr/bin/env python3
"""Keep a batch of Wan clips going on alea-nvidia through ComfyUI crashes.

alea's headless ComfyUI dies every few hours under Wan with a Windows access
violation, losing its queue (2026-12-02/03, more than once a night). This runs
on this machine and, every few minutes:

  - restarts ComfyUI (game_comfyui.bat through WMI, so no window) when port 8000
    stops answering, and reopens the ssh tunnel;
  - when the queue is empty, re-queues every job in the manifests whose clip is
    not yet on alea's disk (output/walk/<job>/), uploading its source again.

It stops when every job in every manifest has its clip.

    python3 tools/alea_watchdog.py _comfyui_generated_assets/_kid_anim2/manifest.json [...]
"""
import json
import pathlib
import subprocess
import sys
import time
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from comfy_back_view import upload  # noqa: E402
from comfy_walk import ASSETS, post, workflow  # noqa: E402

HOST = "http://127.0.0.1:8001"
SSH = ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=120", "alfredo@100.114.92.57"]
START = ("powershell -NoProfile -Command \"Invoke-CimMethod -ClassName Win32_Process -MethodName Create "
         "-Arguments @{CommandLine='cmd.exe /c C:\\Users\\Alfredo\\Documents\\ComfyUI\\game_comfyui.bat'}\"")


def log(msg: str) -> None:
    print(time.strftime("%H:%M:%S"), msg, flush=True)


def queue_size() -> int | None:
    try:
        q = json.load(urllib.request.urlopen(f"{HOST}/queue", timeout=30))
        return len(q["queue_running"]) + len(q["queue_pending"])
    except Exception:
        return None


def ssh(cmd: str, timeout: int = 300) -> str:
    try:
        return subprocess.run(SSH + [cmd], capture_output=True, text=True, timeout=timeout).stdout
    except subprocess.TimeoutExpired:
        return ""


def listening() -> bool:
    return "127.0.0.1:8000" in ssh("netstat -ano | findstr LISTENING | findstr 127.0.0.1:8000")


def tunnel() -> None:
    subprocess.run("for p in $(pgrep -f '^ssh -f -N.*8001'); do kill $p; done", shell=True)
    subprocess.run(["ssh", "-f", "-N", "-o", "ConnectTimeout=120", "-o", "ServerAliveInterval=15",
                    "-L", "8001:127.0.0.1:8000", "alfredo@100.114.92.57"])
    time.sleep(3)


def restart() -> None:
    log("ComfyUI is down: restarting it")
    ssh(START)
    for _ in range(40):
        time.sleep(15)
        if listening():
            break
    tunnel()
    log("restarted" if queue_size() is not None else "restart: still not answering")


def finished_clips() -> set[str]:
    out = ssh("dir /b Documents\\ComfyUI\\output\\walk")
    return {line.strip() for line in out.splitlines() if line.strip()}


def requeue(jobs: list[dict], done: set[str]) -> int:
    uploaded: dict[str, str] = {}
    n = 0
    for j in jobs:
        if j["job"] in done:
            continue
        if j["source"] not in uploaded:
            uploaded[j["source"]] = upload(HOST, ASSETS / j["source"])
        wf = workflow(uploaded[j["source"]], j["prompt"], j["noise"], j["size"], j["length"], f"walk/{j['job']}/f")
        j["prompt_id"] = post(HOST, "/prompt", {"prompt": wf})["prompt_id"]
        n += 1
    return n


def main() -> None:
    manifests = [pathlib.Path(p) for p in sys.argv[1:]]
    while True:
        jobs = [j for m in manifests for j in json.loads(m.read_text())]
        # The last entry per job name wins (a manifest can list a job twice).
        latest = {j["job"]: j for j in jobs}
        size = queue_size()
        if size is None:
            if not listening():
                restart()
            else:
                tunnel()
            continue
        done = finished_clips()
        missing = [j for j in latest.values() if j["job"] not in done]
        if not missing:
            log(f"all {len(latest)} clips are on alea's disk")
            return
        if size == 0:
            log(f"queue empty, {len(missing)} clips missing: re-queuing")
            log(f"re-queued {requeue(missing, done)}")
        time.sleep(300)


if __name__ == "__main__":
    main()
