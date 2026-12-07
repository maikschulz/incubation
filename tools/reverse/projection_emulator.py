"""Runs the engine's camera matrix (`_E3D_make_horizontal_direction_matrix`, `0x4021dc` -> `0x412124`) and projection (`_E3D_c_rotate_and_project_coord`, ordinal 16, `0x4020fc` -> `0x4112a9`) of `Eng3d.dll`
in an x86 emulator on random cameras and points and writes the cases to `Tests/IncubationKitTests/projectionCases.json`: the reference for `EngineProjection`.
The executable's `SetCamera` (`0x403560`) stores the eye at `0x4fa430` and the vector eye -> target goes through the matrix function into `0x4fa448`; `0x403960` projects a point with those (the offset argument is zero).
The surface of the battle is 520 x 340: focal length 400 (`0x403460`: width x 10 / 13), centre (260, 170) (`0x404850`: half the surface). Requires: pip install unicorn pefile
    .venv/bin/python projection_emulator.py [count]
"""
import json, os, random, struct, sys
from eng3d_emulator import Engine

count = int(sys.argv[1]) if len(sys.argv) > 1 else 300
engine = Engine()
FOCAL, CX, CY = 400, 260, 170
engine.write(0x414fe8, struct.pack("<i", FOCAL))
engine.write(0x414fc8, struct.pack("<i", CX))
engine.write(0x414fcc, struct.pack("<i", CY))
MATRIX, EYE, POINT, LOCAL, OUT = engine.HEAP, engine.HEAP + 0x100, engine.HEAP + 0x200, engine.HEAP + 0x300, engine.HEAP + 0x400
matrix_fn = engine.exports["_E3D_make_horizontal_direction_matrix"]
project_fn = engine.exports["_E3D_c_rotate_and_project_coord"]
random.seed(7)
cases = []
for _ in range(count):
    eye = [random.randint(800, 120000), random.randint(800, 120000), random.randint(800, 19200)]
    target = [random.randint(800, 120000), random.randint(800, 120000), random.randint(0, 12000)]
    if random.random() < 0.5:   # the battle's own cameras look down from near a unit
        target = [eye[0] - random.randint(-30000, 30000), eye[1] - random.randint(-30000, 30000), eye[2] - random.randint(2000, 17000)]
    d = [target[i] - eye[i] for i in range(3)]
    if d == [0, 0, 0]: continue
    engine.call(matrix_fn, (d[0], d[1], d[2], MATRIX))
    matrix = list(struct.unpack("<9i", bytes(engine.uc.mem_read(MATRIX, 36))))
    for _ in range(4):
        point = [eye[i] + random.randint(-60000, 60000) for i in range(3)]
        if random.random() < 0.5: point = [int(eye[i] + d[i] * random.uniform(0.2, 1.5) + random.randint(-2500, 2500)) for i in range(3)]
        engine.write(EYE, struct.pack("<3i", *eye)); engine.write(POINT, struct.pack("<3i", *point)); engine.write(LOCAL, struct.pack("<3i", 0, 0, 0))
        engine.write(OUT, struct.pack("<3i", -7, -7, -7))
        r = engine.call(project_fn, (POINT, MATRIX, EYE, LOCAL, OUT)) & 0xFFFF
        x, y, _z = struct.unpack("<3i", bytes(engine.uc.mem_read(OUT, 12)))
        cases.append({"eye": eye, "target": target, "point": point, "matrix": matrix, "visible": bool(r), "x": x if r else None, "y": y if r else None})
out = os.path.join(os.path.dirname(__file__), "..", "..", "Tests", "IncubationKitTests", "projectionCases.json")
json.dump(cases, open(out, "w"))
print(len(cases), "cases,", sum(c["visible"] for c in cases), "visible ->", os.path.normpath(out))
