"""Простой рендер STL в PNG: ортографическая проекция, затенение по нормалям.

Использование: python3 Scripts/render-stl.py <файл.stl> <выход.png> [уголX] [уголY]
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
    tris = floats[:, 3:12].reshape(count, 3, 3).astype(np.float64)
    return tris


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
    stl_path = sys.argv[1]
    out_path = sys.argv[2]
    angle_x = float(sys.argv[3]) if len(sys.argv) > 3 else 35.0
    angle_y = float(sys.argv[4]) if len(sys.argv) > 4 else 35.0

    tris = read_stl(stl_path)
    verts = tris.reshape(-1, 3)

    # Нормали граней и вершин.
    e1 = tris[:, 1] - tris[:, 0]
    e2 = tris[:, 2] - tris[:, 0]
    face_normals = np.cross(e1, e2)
    lengths = np.linalg.norm(face_normals, axis=1, keepdims=True)
    lengths[lengths == 0] = 1
    face_normals /= lengths

    normals = np.zeros_like(verts)
    for corner in range(3):
        np.add.at(normals, np.arange(len(tris)) * 3 + corner, face_normals)
    norms = np.linalg.norm(normals, axis=1, keepdims=True)
    norms[norms == 0] = 1
    normals /= norms

    # Ортографическая камера.
    ax = np.radians(angle_x)
    ay = np.radians(angle_y)
    view = np.array([
        [np.cos(ay), 0, -np.sin(ay)],
        [np.sin(ax) * np.sin(ay), np.cos(ax), np.sin(ax) * np.cos(ay)],
        [np.cos(ax) * np.sin(ay), -np.sin(ax), np.cos(ax) * np.cos(ay)],
    ])
    projected = verts @ view.T
    normal_view = normals @ view.T

    width, height = 900, 700
    margin = 40
    xs = projected[:, 0]
    ys = projected[:, 1]
    scale = min((width - 2 * margin) / max(xs.max() - xs.min(), 1e-6),
                 (height - 2 * margin) / max(ys.max() - ys.min(), 1e-6))
    center_x = (xs.max() + xs.min()) / 2
    center_y = (ys.max() + ys.min()) / 2
    px = ((xs - center_x) * scale + width / 2).astype(np.int32)
    py = ((-ys + center_y) * scale + height / 2).astype(np.int32)
    depth = projected[:, 2]

    light = np.array([0.4, 0.6, 0.7])
    light /= np.linalg.norm(light)
    shade = np.clip(normal_view @ light, 0, 1) * 0.75 + 0.25
    colors = np.stack([shade * 0.95, shade * 0.78, shade * 0.25], axis=1)

    image = np.zeros((height, width, 3), dtype=np.float64)
    image[:, :] = 0.09
    zbuf = np.full((height, width), -1e18)

    order = np.argsort(-depth)
    px, py, depth, colors = px[order], py[order], depth[order], colors[order]
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            x = np.clip(px + dx, 0, width - 1)
            y = np.clip(py + dy, 0, height - 1)
            valid = (px + dx >= 0) & (px + dx < width) & (py + dy >= 0) & (py + dy < height)
            z = np.where(valid, depth, -1e18)
            order2 = np.argsort(-z)
            x, y, z, c = x[order2], y[order2], z[order2], colors[order2]
            keep = z > zbuf[y, x]
            image[y[keep], x[keep]] = c[keep]
            zbuf[y[keep], x[keep]] = z[keep]

    write_png(out_path, (np.clip(image, 0, 1) * 255).astype(np.uint8))
    print(f"Готово: {out_path} ({width}x{height})")


if __name__ == "__main__":
    main()
