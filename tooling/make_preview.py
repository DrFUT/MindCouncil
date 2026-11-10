#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成角色总览拼图（仅供开发检查，不打包进 App）。"""
import os
import struct
import sys
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from generate_mindlings import (  # noqa: E402
    N, ROLES, STATES, build_base, draw_eyes, draw_mouth, decorations,
    adjust,
)

CELL = 5  # 每个源像素放大倍数
GAP = 2   # 角色之间的间隔（源像素）


def grid_for(role, state):
    cfg = ROLES[role]
    mask, grid = build_base(role, cfg)
    draw_eyes(grid, mask, cfg, state)
    draw_mouth(grid, mask, cfg, state)
    decorations(grid, cfg, state)
    adjust(grid, state)
    return grid


def png(path, width, height, rows):
    def chunk(tag, data):
        return (struct.pack(">I", len(data)) + tag + data +
                struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))
    raw = bytearray()
    for row in rows:
        raw.append(0)
        raw.extend(row)
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    blob = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) +
            chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b""))
    with open(path, "wb") as f:
        f.write(blob)


def main():
    roles = list(ROLES.keys())
    cols, rowsc = len(STATES), len(roles)
    cell_px = N * CELL
    gap_px = GAP * CELL
    width = cols * cell_px + (cols - 1) * gap_px
    height = rowsc * cell_px + (rowsc - 1) * gap_px
    canvas = [[(11, 17, 24, 255) for _ in range(width)] for _ in range(height)]

    for r, role in enumerate(roles):
        for c, state in enumerate(STATES):
            g = grid_for(role, state)
            ox = c * (cell_px + gap_px)
            oy = r * (cell_px + gap_px)
            for y in range(N):
                for x in range(N):
                    px = g[y][x] or (0, 0, 0, 0)
                    if px[3] == 0:
                        continue
                    for j in range(CELL):
                        for i in range(CELL):
                            canvas[oy + y * CELL + j][ox + x * CELL + i] = px

    rows = []
    for row in canvas:
        flat = bytearray()
        for px in row:
            flat.extend(px)
        rows.append(bytes(flat))
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "preview.png")
    png(out, width, height, rows)
    print("preview ->", out, width, height)
    print("row order:", roles)
    print("column order:", STATES)


if __name__ == "__main__":
    main()
