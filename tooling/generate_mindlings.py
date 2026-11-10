#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Mindlings —— 主脑议会原创像素角色素材生成器。

纯 Python 标准库实现，不依赖 Pillow / 联网素材。
生成 8 个抽象数字生命体（主脑核心 + 六位常设议员 + 通用临时专家/自定义形象）
× 7 种视觉状态 = 56 张 16x16 像素图，按 8 倍最近邻放大为 128x128 PNG，
全部为本地资源，随 App 打包、离线可用。

每个角色拥有：独立外轮廓、专属主色/辅色/高光、独立表情与像素细节。
状态通过眼睛形态、嘴形、附加像素（思考点 / 声波 / 光点 / z）和整体色调区分。

重新生成：  python tooling/generate_mindlings.py
"""

import json
import math
import os
import struct
import zlib

N = 16
SCALE = 8
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "assets", "mindlings"))

STATES = [
    "idle",
    "thinking",
    "speaking",
    "agreeing",
    "disagreeing",
    "warning",
    "sleeping",
]

EYE = (14, 20, 32, 255)
WHITE = (246, 250, 255, 255)
GREEN = (111, 214, 160, 255)
RED = (232, 122, 108, 255)
AMBER = (240, 190, 110, 255)
ZZZ = (176, 194, 220, 255)


def hexrgb(value):
    value = value.lstrip("#")
    return (int(value[0:2], 16), int(value[2:4], 16), int(value[4:6], 16), 255)


def mix(a, b, t):
    return tuple(int(a[i] * (1 - t) + b[i] * t) for i in range(3)) + (255,)


ROLES = {
    "core": {
        "name": "主脑核心 · 零",
        "form": "菱形能量体，中心悬浮光核，四向碎片环绕",
        "temperament": "平和、聪明",
        "primary": "#6C7CF0",
        "highlight": "#C9D2FF",
        "shade": "#39468C",
        "accent": "#5FE0D0",
        "outline": "#161E3C",
        "eyes": [(4, 7, 2, 2), (10, 7, 2, 2)],
        "mouth": (7, 10),
    },
    "finance": {
        "name": "财政议员 · 衡",
        "form": "几何晶体，切面分明，底部收成尖角",
        "temperament": "谨慎、理性",
        "primary": "#D8B25E",
        "highlight": "#F6DEA0",
        "shade": "#8C6B2F",
        "accent": "#F0C87A",
        "outline": "#2A2418",
        "eyes": [(4, 7, 2, 2), (10, 7, 2, 2)],
        "mouth": (7, 11),
    },
    "strategy": {
        "name": "战略议员 · 辰",
        "form": "漂浮四角星体，腰部环绕椭圆轨道",
        "temperament": "冷静、深远",
        "primary": "#7FA6E8",
        "highlight": "#D6E4FF",
        "shade": "#3C5A9C",
        "accent": "#A08CE6",
        "outline": "#16203A",
        "eyes": [(5, 7, 2, 2), (9, 7, 2, 2)],
        "mouth": (7, 10),
    },
    "life": {
        "name": "生活议员 · 绒",
        "form": "柔软不规则三瓣生命体，带短触角与斑点",
        "temperament": "温和、活泼",
        "primary": "#E88FA8",
        "highlight": "#FFD6E0",
        "shade": "#A8566E",
        "accent": "#F3B96B",
        "outline": "#3A2030",
        "eyes": [(4, 7, 2, 2), (10, 7, 2, 2)],
        "mouth": (7, 10),
    },
    "tech": {
        "name": "科技议员 · 枢",
        "form": "方形电路芯片，两侧引脚，内部走线",
        "temperament": "好奇、敏捷",
        "primary": "#57CFA8",
        "highlight": "#B4F6D9",
        "shade": "#2C7E6C",
        "accent": "#4AA8E8",
        "outline": "#102A28",
        "eyes": [(4, 7, 2, 2), (10, 7, 2, 2)],
        "mouth": (7, 10),
    },
    "inspector": {
        "name": "监察议员 · 棱",
        "form": "不对称楔形异体，单只大眼，右侧尖刺",
        "temperament": "严谨、挑剔",
        "primary": "#D97A6C",
        "highlight": "#F8BCAA",
        "shade": "#8B3F3C",
        "accent": "#8C7BA8",
        "outline": "#2E1C22",
        "eyes": [(8, 6, 3, 3)],
        "mouth": (4, 11),
    },
    "social": {
        "name": "社交议员 · 双",
        "form": "双瓣抽象生命体，腰部相连，顶部两根触须",
        "temperament": "敏锐、善解情绪",
        "primary": "#B58BE8",
        "highlight": "#EBD6FF",
        "shade": "#6B4C9E",
        "accent": "#6FD6C0",
        "outline": "#241A38",
        "eyes": [(3, 7, 2, 2), (11, 7, 2, 2)],
        "mouth": (7, 10),
    },
    "expert": {
        "name": "临时专家 / 自定义议员",
        "form": "中性八边形几何体，中心菱形徽记",
        "temperament": "中立、通用",
        "primary": "#8FA0B4",
        "highlight": "#DBE5F0",
        "shade": "#4E6074",
        "accent": "#6FD6C0",
        "outline": "#1A2430",
        "eyes": [(4, 7, 2, 2), (10, 7, 2, 2)],
        "mouth": (7, 10),
    },
}

CORE_FRAGMENTS = {(7, 0), (7, 15), (0, 8), (15, 8), (2, 3), (13, 12)}
LIFE_ANTENNA = {(4, 3), (5, 2), (11, 3), (10, 2)}
SOCIAL_ANTENNA = {(4, 3), (5, 2), (11, 3), (10, 2)}
TECH_PINS = {(1, 5), (1, 8), (1, 11), (14, 5), (14, 8), (14, 11),
             (2, 5), (2, 8), (2, 11), (13, 5), (13, 8), (13, 11)}
INSPECTOR_SPIKE = {(13, 3), (14, 2), (13, 9), (14, 10)}
STRATEGY_ORBIT = {(1, 7), (14, 7), (2, 5), (13, 5)}


def shape_mask(role, x, y):
    dx = x - 7.5
    dy = y - 7.5
    adx, ady = abs(dx), abs(dy)

    if role == "core":
        if adx / 5.2 + ady / 6.1 <= 1.0:
            return True
        return (x, y) in CORE_FRAGMENTS

    if role == "finance":
        # 六边形晶体 + 底部尖角
        if adx <= 5 and ady <= 5 and adx * 0.55 + ady <= 5.6:
            return True
        return y >= 12 and adx <= (15 - y)

    if role == "strategy":
        # 四角星 + 轨道碎片
        if adx + ady <= 4.6:
            return True
        if (adx <= 1 and ady <= 6.2) or (ady <= 1 and adx <= 6.2):
            return True
        return (x, y) in STRATEGY_ORBIT

    if role == "life":
        if ((x - 5) ** 2 + (y - 8) ** 2) <= 15:
            return True
        if ((x - 10) ** 2 + (y - 6.5) ** 2) <= 12:
            return True
        if ((x - 8) ** 2 + (y - 11) ** 2) <= 9:
            return True
        return (x, y) in LIFE_ANTENNA

    if role == "tech":
        # 圆角方芯片
        if 3 <= x <= 12 and 3 <= y <= 12:
            if (x in (3, 12) and y in (3, 12)) or (x in (3, 12) and y in (3, 12)):
                return False
            return True
        return (x, y) in TECH_PINS

    if role == "inspector":
        # 左宽右窄的不对称斜楔形，确保单眼区域落在身体内
        if 2 <= x <= 13:
            top = 2 + (x - 2) * 0.34
            bottom = 13 - (x - 2) * 0.17
            if top <= y <= bottom:
                return True
        return (x, y) in INSPECTOR_SPIKE

    if role == "social":
        if ((x - 4.5) ** 2 + (y - 8) ** 2) <= 12:
            return True
        if ((x - 11.5) ** 2 + (y - 8) ** 2) <= 12:
            return True
        if 6 <= x <= 9 and 7 <= y <= 10:
            return True
        return (x, y) in SOCIAL_ANTENNA

    # expert: 八边形
    if 2 <= x <= 13 and 2 <= y <= 13:
        if (x in (2, 13) and y in (2, 13)):
            return False
        if x in (2, 13) and y in (2, 13):
            return False
        if (x == 2 or x == 13) and (y <= 4 or y >= 11):
            return False
        if (y == 2 or y == 13) and (x <= 4 or x >= 11):
            return False
        return True
    return False


def paint_color(role, x, y, cfg):
    p = hexrgb(cfg["primary"])
    h = hexrgb(cfg["highlight"])
    s = hexrgb(cfg["shade"])
    a = hexrgb(cfg["accent"])
    dx, dy = x - 7.5, y - 7.5
    dist = math.sqrt(dx * dx + dy * dy)

    # 通用体积感：上部偏亮、下部偏暗
    base = p
    if y <= 4:
        base = mix(p, h, 0.42)
    elif y >= 11:
        base = mix(p, s, 0.40)

    if role == "core":
        if dist <= 1.5:
            return h
        if dist <= 2.9:
            return a
        if (x + y) % 7 == 0:
            return h
        return base

    if role == "finance":
        # 晶体切面：斜向明暗带
        if (x + y) % 6 < 2:
            return mix(base, h, 0.55)
        if x >= 9 and y >= 8:
            return mix(base, s, 0.45)
        if (x - y) % 6 == 0:
            return a
        return base

    if role == "strategy":
        if dist <= 1.8:
            return h
        if abs(dx) + abs(dy) >= 4.2:
            return mix(base, a, 0.65)
        if (x + 2 * y) % 7 == 0:
            return h
        return base

    if role == "life":
        if (x - 4) ** 2 + (y - 5) ** 2 <= 1.6:
            return a
        if (x - 11) ** 2 + (y - 10) ** 2 <= 1.6:
            return a
        if y <= 5 and x % 3 == 0:
            return mix(base, h, 0.6)
        return base

    if role == "tech":
        if (y == 6 and 4 <= x <= 11) or (x == 5 and 6 <= y <= 11) or \
           (y == 10 and 8 <= x <= 12) or (x == 11 and 4 <= y <= 7):
            return a
        if 6 <= x <= 9 and 6 <= y <= 9:
            return mix(base, h, 0.35)
        if (x, y) in TECH_PINS:
            return a
        return base

    if role == "inspector":
        if x >= 10:
            return mix(base, a, 0.55)
        if (x * 2 + y) % 7 == 0:
            return mix(base, h, 0.5)
        if y >= 10:
            return mix(base, s, 0.45)
        return base

    if role == "social":
        if x >= 9:
            return mix(base, a, 0.45)
        if (x - 4) ** 2 + (y - 6) ** 2 <= 1.5:
            return h
        if y >= 11:
            return mix(base, s, 0.35)
        return base

    # expert: 中心菱形徽记
    if abs(dx) + abs(dy) <= 2.6:
        return a
    if (x + y) % 8 == 0:
        return h
    return base


def build_base(role, cfg):
    mask = [[shape_mask(role, x, y) for x in range(N)] for y in range(N)]
    grid = [[None for _ in range(N)] for _ in range(N)]
    outline = hexrgb(cfg["outline"])
    accent = hexrgb(cfg["accent"])
    for y in range(N):
        for x in range(N):
            if not mask[y][x]:
                continue
            neighbours = 0
            edge = False
            for nx, ny in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
                if nx < 0 or nx >= N or ny < 0 or ny >= N or not mask[ny][nx]:
                    edge = True
                else:
                    neighbours += 1
            if edge and neighbours >= 2:
                grid[y][x] = outline
            elif neighbours <= 1:
                # 细线 / 碎片保持可见，不被描边吞掉
                grid[y][x] = accent
            else:
                grid[y][x] = paint_color(role, x, y, cfg)
    return mask, grid


def put(grid, x, y, color):
    if 0 <= x < N and 0 <= y < N:
        grid[y][x] = color


def put_inside(grid, mask, x, y, color):
    if 0 <= x < N and 0 <= y < N and mask[y][x]:
        grid[y][x] = color


def draw_eyes(grid, mask, cfg, state):
    for index, (x, y, w, h) in enumerate(cfg["eyes"]):
        def solid():
            for j in range(h):
                for i in range(w):
                    put_inside(grid, mask, x + i, y + j, EYE)
            put_inside(grid, mask, x, y, WHITE)

        if state == "sleeping":
            for i in range(w):
                put_inside(grid, mask, x + i, y + h // 2, EYE)
        elif state == "thinking":
            for i in range(w):
                put_inside(grid, mask, x + i, y, EYE)
            if index == 0:
                put_inside(grid, mask, x, y - 1, EYE)
            put_inside(grid, mask, x, y, WHITE)
        elif state == "agreeing":
            put_inside(grid, mask, x, y + h - 1, EYE)
            put_inside(grid, mask, x + w - 1, y + h - 1, EYE)
            put_inside(grid, mask, x + w // 2, y, EYE)
        elif state == "disagreeing":
            for i in range(w):
                put_inside(grid, mask, x + i, y + min(i, h - 1), EYE)
            put_inside(grid, mask, x + w // 2, y, EYE)
        elif state == "warning":
            solid()
            put_inside(grid, mask, x + w - 1, y + h - 1, AMBER)
        elif state == "speaking":
            solid()
            put_inside(grid, mask, x + w // 2, y, (255, 255, 255, 255))
        else:
            solid()


def draw_mouth(grid, mask, cfg, state):
    mx, my = cfg["mouth"]
    if state == "speaking":
        for j in range(2):
            for i in range(3):
                put_inside(grid, mask, mx + i, my + j, EYE)
        put_inside(grid, mask, mx + 1, my, EYE)
    elif state == "agreeing":
        put_inside(grid, mask, mx, my + 1, EYE)
        put_inside(grid, mask, mx + 1, my, EYE)
        put_inside(grid, mask, mx + 2, my, EYE)
    elif state == "disagreeing":
        put_inside(grid, mask, mx, my, EYE)
        put_inside(grid, mask, mx + 1, my + 1, EYE)
        put_inside(grid, mask, mx + 2, my, EYE)
    elif state == "thinking":
        put_inside(grid, mask, mx + 1, my, EYE)
    elif state == "sleeping":
        put_inside(grid, mask, mx, my + 1, EYE)
        put_inside(grid, mask, mx + 1, my + 1, EYE)
    elif state == "warning":
        for i in range(3):
            put_inside(grid, mask, mx + i, my, EYE)
    else:
        put_inside(grid, mask, mx, my, EYE)
        put_inside(grid, mask, mx + 1, my, EYE)


def decorations(grid, cfg, state):
    acc = hexrgb(cfg["accent"])
    if state == "thinking":
        for p in ((4, 1), (6, 0), (8, 1)):
            put(grid, p[0], p[1], acc)
    elif state == "speaking":
        for p in ((14, 6), (15, 8), (14, 10)):
            put(grid, p[0], p[1], acc)
    elif state == "agreeing":
        for p in ((2, 13), (3, 13), (13, 1)):
            put(grid, p[0], p[1], GREEN)
    elif state == "disagreeing":
        for p in ((13, 13), (12, 13), (2, 1)):
            put(grid, p[0], p[1], RED)
    elif state == "warning":
        for p in ((7, 0), (7, 1), (2, 2), (13, 2)):
            put(grid, p[0], p[1], AMBER)
    elif state == "sleeping":
        # 右上角克制的 z 形像素
        for p in ((12, 1), (13, 1), (14, 2), (13, 3), (12, 3)):
            put(grid, p[0], p[1], ZZZ)


def adjust(grid, state):
    for y in range(N):
        for x in range(N):
            c = grid[y][x]
            if c is None:
                continue
            r, g, b, a = c
            if state == "sleeping":
                r, g, b = int(r * 0.52), int(g * 0.52), int(b * 0.56)
            elif state == "speaking":
                r, g, b = min(255, int(r * 1.13)), min(255, int(g * 1.13)), min(255, int(b * 1.13))
            elif state == "warning":
                r, g, b = min(255, int(r * 1.12)), g, int(b * 0.86)
            elif state == "disagreeing":
                r, g, b = min(255, int(r * 1.06)), int(g * 0.94), int(b * 0.94)
            grid[y][x] = (r, g, b, a)


def write_png(path, rows):
    def chunk(tag, data):
        return (struct.pack(">I", len(data)) + tag + data +
                struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))

    raw = bytearray()
    for row in rows:
        raw.append(0)
        raw.extend(row)
    ihdr = struct.pack(">IIBBBBB", N * SCALE, N * SCALE, 8, 6, 0, 0, 0)
    blob = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) +
            chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b""))
    with open(path, "wb") as f:
        f.write(blob)


def render(role, state, cfg):
    mask, grid = build_base(role, cfg)
    draw_eyes(grid, mask, cfg, state)
    draw_mouth(grid, mask, cfg, state)
    decorations(grid, cfg, state)
    adjust(grid, state)

    rows = []
    for y in range(N):
        wide = []
        for x in range(N):
            c = grid[y][x] or (0, 0, 0, 0)
            wide.extend([c[0], c[1], c[2], c[3]] * SCALE)
        for _ in range(SCALE):
            rows.append(bytes(wide))
    write_png(os.path.join(OUT, f"{role}_{state}.png"), rows)


def main():
    os.makedirs(OUT, exist_ok=True)
    total = 0
    for role, cfg in ROLES.items():
        for state in STATES:
            render(role, state, cfg)
            total += 1
    manifest = {
        "title": "Mindlings — Mind Council 原创像素角色",
        "style": "Pixel Art / Abstract digital lifeforms",
        "grid": N,
        "scale": SCALE,
        "offline": True,
        "states": STATES,
        "roles": [
            {
                "id": role,
                "name": cfg["name"],
                "form": cfg["form"],
                "temperament": cfg["temperament"],
                "primary": cfg["primary"],
                "accent": cfg["accent"],
            }
            for role, cfg in ROLES.items()
        ],
    }
    with open(os.path.join(OUT, "manifest.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)
    print(f"generated {total} PNG assets -> {OUT}")


if __name__ == "__main__":
    main()
