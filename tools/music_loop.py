"""Makes a seamless game loop out of a generated piece (tools/comfy_music.py).

    python tools/music_loop.py <piece.mp3> resources/audio/music/<bed id>.ogg [--fade 4]

A generated piece starts and ends wherever the model liked, so played on a loop
it would jump at the seam. This keeps the piece from `fade` seconds in to its
end, and cross-fades the last `fade` seconds into the first `fade` seconds: the
file then *ends* on the audio that immediately precedes its own start, and
looping it is continuous. Equal-power fades, so the join does not dip.

Writes Ogg Vorbis, which Godot imports as AudioStreamOggVorbis and AudioView
loops. Needs ffmpeg on PATH, numpy and scipy (Windows python on this machine).
"""
import argparse
import os
import subprocess
import tempfile

import numpy as np
from scipy.io import wavfile

RATE = 44100


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("piece")
    ap.add_argument("out")
    ap.add_argument("--fade", type=float, default=4.0, help="cross-fade length in seconds")
    ap.add_argument("--quality", default="5", help="vorbis quality, 0-10")
    ap.add_argument("--gain", type=float, default=0.0,
                    help="dB to add, so a quiet piece sits level with the rest (forest 3004: +8)")
    a = ap.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        raw = os.path.join(tmp, "raw.wav")
        subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-y", "-i", a.piece, "-ac", "2", "-ar", str(RATE), raw], check=True)
        _, audio = wavfile.read(raw)
        audio = audio.astype(np.float64)
        n = int(a.fade * RATE)
        if audio.shape[0] < 4 * n:
            raise SystemExit("piece too short for a %.1f s cross-fade" % a.fade)
        # Drop a trailing near-silence the model sometimes leaves, so the
        # cross-fade joins music to music.
        level = np.abs(audio).max(axis=1)
        loud = np.nonzero(level >= 0.01 * level.max())[0]
        end = max(4 * n, int(loud[-1]) + 1) if len(loud) else len(level)
        audio = audio[:end]
        t = np.linspace(0, np.pi / 2, n)[:, None]
        tail = audio[-n:] * np.cos(t)
        head = audio[:n] * np.sin(t)
        loop = np.concatenate([audio[n:-n], tail + head]) * (10.0 ** (a.gain / 20.0))
        peak = np.abs(loop).max()
        if peak > 32000:
            loop *= 32000 / peak
        mixed = os.path.join(tmp, "loop.wav")
        wavfile.write(mixed, RATE, loop.astype(np.int16))
        os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
        subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-y", "-i", mixed, "-c:a", "libvorbis", "-q:a", a.quality, a.out], check=True)
    print("%s -> %s  %.1f s loop" % (a.piece, a.out, loop.shape[0] / RATE))


if __name__ == "__main__":
    main()
