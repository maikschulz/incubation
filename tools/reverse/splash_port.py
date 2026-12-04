"""Python port of the 3dfx splash DLL's frame pipeline, checked against splash_emulator.py (the DLL itself)."""
import struct, math, collections

def rsqrt(x):
    i = struct.unpack('<I', struct.pack('<f', x))[0]
    y = struct.unpack('<f', struct.pack('<I', 0x5f3759df - (i >> 1)))[0]
    return y * (1.5 - 0.5 * x * y * y)

def f32(x): return struct.unpack('<f', struct.pack('<f', x))[0]

class Anim:
    def __init__(self, d):
        p = 24
        self.frames, self.fps, ntex = struct.unpack_from('<III', d, p); p += 12
        self.textures = []
        for i in range(ntex):
            rec = struct.unpack_from('<5I', d, p); p += 20
            size = struct.unpack_from('<I', d, p)[0]; p += 4
            self.textures.append((rec, d[p:p + size])); p += size
        nmat = struct.unpack_from('<I', d, p)[0]; p += 4
        self.materials = []
        for i in range(nmat):
            n = struct.unpack_from('<I', d, p)[0]; p += 4
            assert n == 1
            a = struct.unpack_from('<3f3fi', d, p); p += 28
            self.materials.append(a)
        nmesh = struct.unpack_from('<I', d, p)[0]; p += 4
        self.meshes = {}
        while True:
            i = struct.unpack_from('<i', d, p)[0]; p += 4
            if i == -1: break
            flags, ntri = struct.unpack_from('<II', d, p); p += 8
            tris = [struct.unpack_from('<3I', d, p + 12 * k) for k in range(ntri)]; p += 12 * ntri
            nv = struct.unpack_from('<I', d, p)[0]; p += 4
            verts = [struct.unpack_from('<6f', d, p + 24 * k) for k in range(nv)]; p += 24 * nv
            nuv = struct.unpack_from('<I', d, p)[0]; p += 4
            p += 8 * nuv
            self.meshes[i] = (flags, tris, verts)
        st = d[p:]
        sizes = {2: 0, 3: 0x48, 4: 0x44, 6: 4, 7: 0x1c, 8: 1, 9: 4, 10: 0x44, 11: 0, 12: 0, 13: 0, 14: 0x1c}
        q = 0; self.ops = []; frame = 0
        while q < len(st):
            op = st[q]; q += 1
            if op == 5: self.ops.append((frame, 5, b'')); break
            n = sizes[op]; self.ops.append((frame, op, st[q:q + n])); q += n
            if op == 2: frame += 1

def matmul(M, T):  # row-major out = M . T
    return [sum(M[4 * r + k] * T[4 * k + c] for k in range(4)) for r in range(4) for c in range(4)]

SNAP = 786432.0
def snap(v): return f32(f32(v) + SNAP) - SNAP   # float32 round to 1/16 (nearest even)

class Frame:
    """The primitives one stream frame draws, in order: ('poly', material, verts), ('flush', [edges]) ..."""
    def __init__(self, anim):
        self.anim = anim
        self.cam = None

def render_frame(anim, frame, textured):
    out = []
    ops = [o for o in anim.ops if o[0] == frame]
    cam = None
    queue = []
    material = 0
    alpha = 255
    mode = None
    V = (0, 0, 1)
    scale = 772.548
    def flush():
        nonlocal queue
        for (A, B, m) in queue: out.append(('line', m, A, B))
        queue = []
    for _, op, pl in ops:
        if op == 4:
            fov = struct.unpack_from('<f', pl, 0)[0] * 57.29582595825195
            cam = list(struct.unpack_from('<16f', pl, 4)); top = cam
            t = math.tan(fov * 0.008726639673113823)
            scale = 320.0 / t
            m8, m9, m10 = cam[8], cam[9], cam[10]
            inv = 1.0 / math.sqrt(m8 * m8 + m9 * m9 + m10 * m10)
            V = (m8 * inv, m9 * inv, -m10 * inv)
        elif op == 6:
            material = struct.unpack('<I', pl)[0]
        elif op == 3:
            idx, md = struct.unpack_from('<II', pl, 0)
            if mode != md:
                if mode is not None: flush()
                mode = md
            M = list(struct.unpack_from('<16f', pl, 8))
            mv = matmul(M, cam)
            flags, tris, verts = anim.meshes[idx]
            for tri in tris:
                pv = []
                for vi in tri:
                    x, y, z, nx, ny, nz = verts[vi]
                    ex = x * mv[0] + y * mv[4] + z * mv[8] + mv[12]
                    ey = x * mv[1] + y * mv[5] + z * mv[9] + mv[13]
                    ez = -(x * mv[2] + y * mv[6] + z * mv[10] + mv[14])
                    tx = nx * mv[0] + ny * mv[4] + nz * mv[8]
                    ty = nx * mv[1] + ny * mv[5] + nz * mv[9]
                    tz = -(nx * mv[2] + ny * mv[6] + nz * mv[10])
                    iv = rsqrt(tx * tx + ty * ty + tz * tz); N = (tx * iv, ty * iv, tz * iv)
                    oow = 1.0 / ez
                    sx = snap(ex * oow * scale + 320.0); sy = snap(ey * oow * scale + 240.0)
                    a = N[0] ** 2 + N[1] ** 2 + N[2] ** 2
                    b = 2 * (N[0] * ex + N[1] * ey + N[2] * ez)
                    c = ex * ex + ey * ey + ez * ez - 160000
                    D = b * b - 4 * a * c
                    if D <= 0: su = sv = 0.0
                    else:
                        tt = (math.sqrt(D) - b) / (2 * a)
                        su = ((ex + tt * N[0]) / 400 + 1) * 0.5 * 409.6 * oow
                        sv = ((ey + tt * N[1]) / 400 + 1) * 0.5 * 409.6 * oow
                    L = (0.5773503, 0.5773503, -0.5773503)
                    d = N[0] * L[0] + N[1] * L[1] + N[2] * L[2]
                    R = (2 * d * N[0] - L[0], 2 * d * N[1] - L[1], 2 * d * N[2] - L[2])
                    ri = rsqrt(R[0] ** 2 + R[1] ** 2 + R[2] ** 2)
                    sp = (R[0] * V[0] + R[1] * V[1] + R[2] * V[2]) * ri
                    d = max(d, 0.0); sp = sp ** 8 if sp > 0 else 0.0
                    col = min(255.0, 255 * (d + sp) + 16)
                    pv.append(dict(x=sx, y=sy, z=ez, oow=oow, c=col, u=su, v=sv))
                area = (pv[2]['y'] - pv[1]['y']) * (pv[0]['x'] - pv[1]['x']) - (pv[2]['x'] - pv[1]['x']) * (pv[0]['y'] - pv[1]['y'])
                if area < 0:
                    out.append(('poly', material, pv))
                    n = 3
                    for i in range(n):
                        A, B = pv[i], pv[(i + 1) % n]
                        queue_edge(queue, A, B, material)
    flush()
    return out

def queue_edge(queue, A, B, m):
    def close(P, Q): return abs(P['x'] - Q['x']) <= 0.1 and abs(P['y'] - Q['y']) <= 0.1 and abs(P['oow'] - Q['oow']) <= 0.1
    for i, (a, b, mm) in enumerate(queue):
        same = close(a, A) and close(b, B)
        rev = close(a, B) and close(b, A)
        if same or rev:
            if (abs(a['c'] - A['c']) <= 16 and abs(b['c'] - B['c']) <= 16) or (abs(a['c'] - B['c']) <= 16 and abs(b['c'] - A['c']) <= 16):
                del queue[i]
            return
    if len(queue) < 0x1000:
        queue.append((A, B, m))
