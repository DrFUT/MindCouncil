#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""主脑议会 Android 桌面图标生成器。

复用 Mindlings 的「主脑核心 · 零」idle 像素形象，叠加在 App 同色系深色底板上，
按 5 种密度输出 PNG。纯 Python 标准库，不依赖 Pillow / 联网素材。

运行：  python tooling/generate_launcher_icon.py
输出：  tooling/launcher_icons/ic_launcher_<density>.png
再把对应尺寸复制到 android/app/src/main/res/mipmap-<density>/ic_launcher.png
"""

import os
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import generate_mindlings as gm  # noqa: E402

OUT = os.path.join(HERE, "launcher_icons")
SIZES = {
    "mdpi": 48,
    "hdpi": 72,
    "xhdpi": 96,
    "xxhdpi": 144,
    "xxxhdpi": 192,
}

BG = (11, 17, 24, 255)       # #0B1118 应用背景
PANEL = (18, 27, 36, 255)    # #121B24 应用表面
ACCENT = (111, 214, 192, 255)  # #6FD6C0 薄荷青


def chunk(tag, data):
    return (struct.pack(">I", len(data)) + tag + data +
            struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))


def write_png(path, size, pixels):
    raw = bytearray()
    for y in range(size):
        raw.append(0)
        for x in range(size):
            raw.extend(pixels[y][x])
    ihdr = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    blob = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) +
            chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b""))
    with open(path, "wb") as f:
        f.write(blob)


def inside_rounded(x, y, x0, y0, x1, y1, r):
    if x < x0 or x > x1 or y < y0 or y > y1:
        return False
    dx = dy = 0
    if x < x0 + r:
        dx = x0 + r - x
    elif x > x1 - r:
        dx = x - (x1 - r)
    if y < y0 + r:
        dy = y0 + r - y
    elif y > y1 - r:
        dy = y - (y1 - r)
    return dx * dx + dy * dy <= r * r


def core_grid():
    cfg = gm.ROLES["core"]
    mask, grid = gm.build_base("core", cfg)
    gm.draw_eyes(grid, mask, cfg, "idle")
    gm.draw_mouth(grid, mask, cfg, "idle")
    gm.decorations(grid, cfg, "idle")
    gm.adjust(grid, "idle")
    return grid


def render(size, grid):
    pixels = [[BG for _ in range(size)] for _ in range(size)]
    pad = max(1, int(size * 0.06))
    x0 = y0 = pad
    x1 = y1 = size - 1 - pad
    r = max(2, int(size * 0.22))
    for y in range(size):
        for x in range(size):
            if inside_rounded(x, y, x0, y0, x1, y1, r):
                pixels[y][x] = PANEL

    # 底部一道克制的强调色短线，呼应界面里的薄荷青
    line_y = int(size * 0.84)
    line_h = max(1, size // 48)
    for y in range(line_y, line_y + line_h):
        for x in range(int(size * 0.36), int(size * 0.64)):
            if inside_rounded(x, y, x0, y0, x1, y1, r):
                pixels[y][x] = ACCENT

    cell = max(2, round(size * 0.60 / gm.N))
    offset = (size - gm.N * cell) // 2
    for gy in range(gm.N):
        for gx in range(gm.N):
            color = grid[gy][gx]
            if not color:
                continue
            for dy in range(cell):
                py = offset + gy * cell + dy
                if not 0 <= py < size:
                    continue
                for dx in range(cell):
                    px = offset + gx * cell + dx
                    if 0 <= px < size:
                        pixels[py][px] = color
    return pixels


def main():
    os.makedirs(OUT, exist_ok=True)
    grid = core_grid()
    for density, size in SIZES.items():
        path = os.path.join(OUT, f"ic_launcher_{density}.png")
        write_png(path, size, render(size, grid))
        print(f"{density:8s} {size:3d}x{size:<3d} -> {path}")
    print("done")


if __name__ == "__main__":
    main()
