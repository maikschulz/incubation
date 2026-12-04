"""Check the Python reference decoder against the DLL's own decoder on every distinct texture of the game.

    python3 -m venv .venv && .venv/bin/pip install unicorn pefile
    .venv/bin/python tools/reverse/compare_visn.py [game folder]

Prints the number of distinct pictures compared and how many differ (the answer should be 0).
"""
import glob
import hashlib
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(__file__))
import visn_reference as visn
from eng3d_emulator import DEFAULT_ROOT, Engine

root = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_ROOT
blobs = {}
for library in glob.glob(os.path.join(root, "**", "*"), recursive=True):
    if os.path.basename(library).lower() != "texture.lib":
        continue
    folder = os.path.dirname(library)
    directory = next(os.path.join(folder, f) for f in os.listdir(folder) if f.lower() == "texture.dir")
    data = open(library, "rb").read()
    for line in open(directory, "rb").read().decode("latin-1").replace("\r", "").split("\n"):
        fields = line.split()
        if len(fields) == 6:
            blob = data[int(fields[3]) : int(fields[3]) + int(fields[4])]
            blobs.setdefault(hashlib.md5(blob).hexdigest(), (fields[0], blob))

engine = Engine.ready(os.path.join(root, "Eng3d.dll"))
different = []
for name, blob in blobs.values():
    original = struct.unpack("<65536H", engine.decode_picture(blob))
    _, _, ours = visn.decode(blob)
    if list(original) != ours:
        different.append(name)
print(f"compared {len(blobs)} distinct pictures; {len(different)} differ {different[:5]}")
sys.exit(1 if different else 0)
