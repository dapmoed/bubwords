"""Сечение STL плоскостью: рисует профиль штриха.

Использование: python3 Scripts/section-stl.py <файл.stl> <выход.png> <ось> <смещение>

Ось: x, y или z — координата плоскости среза. Смещение — её положение.
"""
import struct
import sys
import zlib

import numpy as np


def read_stl(path):
    with open(path, "rb") as handle:
        handle.read(80)
        count = struct.unpack("<I", handle.read(4))[0]
        data = np.frombuffer(handle.read(count * 50), dtype=np.uint8)
    data = data.reshape(count, 50)
    floats = data[:, :48].copy().view(np.float32).reshape(count, 12)
    return floats[:, 3:12].reshape(count, 3, 3).astype(np.float64)


def write_png(path, image):
    height, width, _ = image.shape
    raw = b"".join(b"\x00" + image[row].tobytes() for row in range(height))

    def chunk(tag, payload):
        return (struct.pack(">I", len(payload)) + tag + payload
                + struct.pack(">I", zlib.crc32(tag + payload) & 0xFFFFFFFF))

    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    with open(path, "wb") as handle:
        handle.write(b"\x89PNG\r\n\x1a\n")
        handle.write(chunk(b"IHDR", header))
        handle.write(chunk(b"IDAT", zlib.compress(raw, 6)))
        handle.write(chunk(b"IEND", b""))


def main():
    stl_path, out_path = sys.argv[1], sys.argv[2]
    axis = {"x": 0, "y": 1, "z": 2}[sys.argv[3]]
    offset = float(sys.argv[4])

    tris = read_stl(stl_path)
    other = [i for i in range(3) if i != axis]

    # Пересечение каждого треугольника с плоскостью.
    a = tris[:, :, axis]
    signs = np.sign(a - offset)
    crossing = (signs[:, 0] != signs[:, 1]) | (signs[:, 1] != signs[:, 2])
    segments = []
    for tri, hit in zip(tris[crossing], crossing):
        points = []
        for i in range(3):
            j = (i + 1) % 3
            va, vb = tri[i, axis], tri[j, axis]
            if (va - offset) * (vb - offset) < 0:
                t = (offset - va) / (vb - va)
                point = tri[i] + t * (tri[j] - tri[i])
                points.append(point)
        if len(points) == 2:
            segments.append([[points[0][other[0]], points[0][other[1]]],
                             [points[1][other[0]], points[1][other[1]]]])

    if not segments:
        print("Сечение пустое")
        return

    segments = np.array(segments)
    xs = segments[:, :, 0].ravel()
    ys = segments[:, :, 1].ravel()
    width, height = 700, 600
    margin = 40
    scale = min((width - 2 * margin) / max(xs.max() - xs.min(), 1e-6),
                (height - 2 * margin) / max(ys.max() - ys.min(), 1e-6))
    cx = (xs.max() + xs.min()) / 2
    cy = (ys.max() + ys.min()) / 2
    px = ((segments[:, :, 0] - cx) * scale + width / 2).astype(np.int32)
    py = ((-(segments[:, :, 1]) + cy) * scale + height / 2).astype(np.int32)

    image = np.zeros((height, width, 3), dtype=np.float64)
    image[:, :] = 0.1
    for dx in range(-1, 2):
        for dy in range(-1, 2):
            x = np.clip(px + dx, 0, width - 1)
            y = np.clip(py + dy, 0, height - 1)
            image[y.ravel(), x.ravel()] = [0.95, 0.78, 0.25]

    write_png(out_path, (np.clip(image, 0, 1) * 255).astype(np.uint8))
    print(f"Готово: {out_path} ({width}x{height}), отрезков {len(segments)}")


if __name__ == "__main__":
    main()
