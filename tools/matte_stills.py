"""BiRefNet matting for still renders, on the CPU (2026-11-27): the GPU may be
in use by something else. Same model and steps as matte_job.py.

    python matte_stills.py [--gpu] <out dir> <png> [<png> ...]

`--gpu` runs on the card in fp16 (seconds an image) when nothing else needs it.
"""
import importlib.util, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "pylib"))
import torch
from PIL import Image
from safetensors.torch import load_file
from torchvision import transforms


def load(name):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, name + ".py"))
    mod = importlib.util.module_from_spec(spec)
    sys.modules[name] = mod
    spec.loader.exec_module(mod)
    return mod


args = sys.argv[1:]
gpu = "--gpu" in args
args = [a for a in args if a != "--gpu"]
out_dir = args[0]
os.makedirs(out_dir, exist_ok=True)
config = load("BiRefNet_config")
model = load("birefnet").BiRefNet(config.BiRefNetConfig())
model.load_state_dict(load_file(os.path.join(HERE, "BiRefNet-general.safetensors")))
model.eval()
if gpu:
    model.to("cuda").half()
tf = transforms.Compose([transforms.Resize((1024, 1024), interpolation=transforms.InterpolationMode.BICUBIC),
                         transforms.ToTensor(), transforms.Normalize([0.485, 0.456, 0.406], [0.229, 0.224, 0.225])])
for path in args[1:]:
    im = Image.open(path).convert("RGB")
    with torch.no_grad():
        x = tf(im).unsqueeze(0)
        if gpu:
            x = x.to("cuda").half()
        pred = model(x)[-1].sigmoid()[0].squeeze().float().cpu()
    mask = transforms.ToPILImage()(pred).resize(im.size, Image.BICUBIC)
    rgba = im.convert("RGBA")
    rgba.putalpha(mask)
    name = os.path.basename(path).replace("_00001_", "")
    rgba.save(os.path.join(out_dir, name))
    print("matted", name, flush=True)
print("ALL DONE", flush=True)
