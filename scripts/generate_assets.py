#!/usr/bin/env python3
"""Генерирует фирменные ассеты «Пунктир» без внешних зависимостей, кроме Pillow.

Создаёт AppIcon 1024×1024, LaunchLogo (1x/2x/3x), color sets и превью в docs/design.
Все изображения рисуются кодом, поэтому результат воспроизводим.
"""
from __future__ import annotations

import json
import math
import os
import random

from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "Punktir", "Resources", "Assets.xcassets")
DESIGN = os.path.join(ROOT, "docs", "design")

NAVY_TOP = (9, 22, 48)
NAVY_BOTTOM = (20, 45, 82)
CYAN = (92, 214, 255)
BLUE = (56, 132, 255)
WHITE = (245, 248, 255)


def write_json(path: str, payload: dict) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as handle:
        json.dump(payload, handle, ensure_ascii=False, indent=2)
        handle.write("\n")


def vertical_gradient(size: int, top: tuple, bottom: tuple) -> Image.Image:
    gradient = Image.linear_gradient("L").resize((size, size), Image.Resampling.BICUBIC)
    return ImageOps_colorize(gradient, top, bottom)


def ImageOps_colorize(gradient: Image.Image, black: tuple, white: tuple) -> Image.Image:
    from PIL import ImageOps
    return ImageOps.colorize(gradient.convert("L"), black=black, white=white).convert("RGBA")


def diagonal_gradient(size: int, left: tuple, right: tuple) -> Image.Image:
    # Горизонтальный градиент: поворачиваем линейный градиент на 90°.
    gradient = Image.linear_gradient("L").rotate(90, expand=True).resize((size, size), Image.Resampling.BICUBIC)
    return ImageOps_colorize(gradient, left, right)


def bezier(p0, p1, p2, p3, steps: int = 800):
    points = []
    for index in range(steps + 1):
        t = index / steps
        mt = 1 - t
        x = mt**3 * p0[0] + 3 * mt**2 * t * p1[0] + 3 * mt * t**2 * p2[0] + t**3 * p3[0]
        y = mt**3 * p0[1] + 3 * mt**2 * t * p1[1] + 3 * mt * t**2 * p2[1] + t**3 * p3[1]
        points.append((x, y))
    return points


def sample_by_distance(points, spacing: float):
    sampled = [points[0]]
    accumulated = 0.0
    previous = points[0]
    for point in points[1:]:
        accumulated += math.dist(previous, point)
        previous = point
        if accumulated >= spacing:
            sampled.append(point)
            accumulated = 0.0
    return sampled


def rotate(point, center, angle_deg: float):
    angle = math.radians(angle_deg)
    dx, dy = point[0] - center[0], point[1] - center[1]
    return (center[0] + dx * math.cos(angle) - dy * math.sin(angle),
            center[1] + dx * math.sin(angle) + dy * math.cos(angle))


def draw_route_mark(size: int, scale: int, transparent: bool = False) -> Image.Image:
    """Рисует пунктирную дугу с компасом. Координаты заданы в системе 1024×1024."""
    S = size * scale
    k = S / 1024.0

    def pt(x, y):
        return (x * k, y * k)

    if transparent:
        canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    else:
        canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        top = vertical_gradient(S, NAVY_TOP, NAVY_BOTTOM)
        side = diagonal_gradient(S, (12, 38, 86), (24, 70, 104))
        base = Image.blend(top, side, 0.42)
        canvas.alpha_composite(base)

        # Мягкие цветные свечения.
        for center, radius, color, blur in [
            ((820, 160), 430, (42, 124, 255, 150), 150),
            ((160, 880), 420, (28, 196, 214, 120), 160),
            ((520, 500), 360, (104, 86, 255, 55), 180),
        ]:
            glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
            gd = ImageDraw.Draw(glow)
            cx, cy = pt(*center)
            gd.ellipse([cx - radius * k, cy - radius * k, cx + radius * k, cy + radius * k], fill=color)
            glow = glow.filter(ImageFilter.GaussianBlur(blur * k))
            canvas.alpha_composite(glow)

        # Тонкая сетка «географических» линий.
        grid = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        gd = ImageDraw.Draw(grid)
        for offset in range(-1024, 2048, 96):
            gd.line([pt(offset, 0), pt(offset + 640, 1024)], fill=(255, 255, 255, 10), width=max(1, int(1.5 * k)))
            gd.line([pt(0, offset), pt(1024, offset - 350)], fill=(255, 255, 255, 8), width=max(1, int(1.5 * k)))
        canvas.alpha_composite(grid)

        # Верхний блик.
        sheen = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        sd = ImageDraw.Draw(sheen)
        sd.ellipse([-240 * k, -520 * k, 700 * k, 260 * k], fill=(255, 255, 255, 18))
        sheen = sheen.filter(ImageFilter.GaussianBlur(90 * k))
        canvas.alpha_composite(sheen)

    # Пунктирная дуга маршрута.
    curve = bezier(pt(178, 806), pt(262, 512), pt(478, 610), pt(690, 392), steps=900)
    dots = sample_by_distance(curve, 45 * k)
    dots = [dot for dot in dots if math.dist(dot, pt(734, 304)) > 178 * k]

    dot_glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    dg = ImageDraw.Draw(dot_glow)
    for index, (x, y) in enumerate(dots):
        progress = index / max(1, len(dots) - 1)
        radius = (8.0 + 6.0 * math.sin(math.pi * progress) + 2.0 * progress) * k
        dg.ellipse([x - radius, y - radius, x + radius, y + radius], fill=(90, 190, 255, 150))
    dot_glow = dot_glow.filter(ImageFilter.GaussianBlur(11 * k))
    canvas.alpha_composite(dot_glow)

    dd = ImageDraw.Draw(canvas)
    for index, (x, y) in enumerate(dots):
        progress = index / max(1, len(dots) - 1)
        radius = (8.0 + 6.0 * math.sin(math.pi * progress) + 2.0 * progress) * k
        color = (
            int(WHITE[0] * (1 - 0.18 * progress) + CYAN[0] * 0.18 * progress),
            int(WHITE[1] * (1 - 0.18 * progress) + CYAN[1] * 0.18 * progress),
            int(WHITE[2] * (1 - 0.18 * progress) + CYAN[2] * 0.18 * progress),
            255,
        )
        dd.ellipse([x - radius, y - radius, x + radius, y + radius], fill=color)

    # Стартовая станция.
    start = pt(178, 806)
    for radius, fill in [(40, (255, 255, 255, 28)), (25, (92, 214, 255, 255)), (11, (8, 22, 48, 255))]:
        dd.ellipse([start[0] - radius * k, start[1] - radius * k, start[0] + radius * k, start[1] + radius * k], fill=fill)

    # Компас назначения.
    center = pt(734, 304)
    compass_glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    cg = ImageDraw.Draw(compass_glow)
    r = 148 * k
    cg.ellipse([center[0] - r, center[1] - r, center[0] + r, center[1] + r], fill=(64, 182, 255, 150))
    compass_glow = compass_glow.filter(ImageFilter.GaussianBlur(42 * k))
    canvas.alpha_composite(compass_glow)

    disc = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    discd = ImageDraw.Draw(disc)
    r = 136 * k
    discd.ellipse([center[0] - r, center[1] - r, center[0] + r, center[1] + r], fill=(9, 25, 52, 238))
    disc = disc.filter(ImageFilter.GaussianBlur(1.2 * k))
    canvas.alpha_composite(disc)
    dd = ImageDraw.Draw(canvas)
    rr = 130 * k
    dd.ellipse([center[0] - rr, center[1] - rr, center[0] + rr, center[1] + rr], outline=(122, 220, 255, 235), width=max(1, int(10 * k)))
    rr2 = 104 * k
    dd.ellipse([center[0] - rr2, center[1] - rr2, center[0] + rr2, center[1] + rr2], outline=(255, 255, 255, 38), width=max(1, int(4 * k)))

    # Деления компаса.
    for angle in range(0, 360, 30):
        outer = rotate((center[0], center[1] - 116 * k), center, angle)
        inner = rotate((center[0], center[1] - (104 if angle % 90 else 96) * k), center, angle)
        dd.line([inner, outer], fill=(190, 230, 255, 170), width=max(1, int((6 if angle % 90 == 0 else 3) * k)))

    # Стрелка-навигатор, повёрнутая на северо-восток.
    tip = rotate((center[0], center[1] - 86 * k), center, 38)
    right = rotate((center[0] + 38 * k, center[1] + 46 * k), center, 38)
    left = rotate((center[0] - 38 * k, center[1] + 46 * k), center, 38)
    notch = rotate((center[0], center[1] + 20 * k), center, 38)
    dd.polygon([tip, right, notch], fill=WHITE + (255,))
    dd.polygon([tip, left, notch], fill=(76, 176, 255, 255))
    # Блик на стрелке.
    dd.line([tip, notch], fill=(255, 255, 255, 120), width=max(1, int(3 * k)))

    if transparent:
        return canvas.resize((size, size), Image.Resampling.LANCZOS)
    # Лёгкая внутренняя рамка, как у фирменной иконки.
    border = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    bd = ImageDraw.Draw(border)
    bd.rounded_rectangle([10 * k, 10 * k, S - 10 * k, S - 10 * k], radius=210 * k, outline=(255, 255, 255, 36), width=max(1, int(6 * k)))
    canvas.alpha_composite(border)
    return canvas.resize((size, size), Image.Resampling.LANCZOS)


def make_preview(icon: Image.Image, logo: Image.Image) -> None:
    width, height = 1400, 900
    preview = Image.new("RGB", (width, height), (8, 18, 38))
    pd = ImageDraw.Draw(preview)
    # Фон-градиент.
    for y in range(height):
        t = y / height
        pd.line([(0, y), (width, y)], fill=(int(8 + 10 * t), int(18 + 18 * t), int(38 + 30 * t)))
    preview.paste(icon.resize((520, 520), Image.Resampling.LANCZOS), (90, 110), icon.resize((520, 520), Image.Resampling.LANCZOS))
    preview.paste(logo.resize((460, 460), Image.Resampling.LANCZOS), (720, 140), logo.resize((460, 460), Image.Resampling.LANCZOS))

    from PIL import ImageFont
    try:
        font_big = ImageFont.truetype("C:/Windows/Fonts/segoeuib.ttf", 78)
        font_mid = ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf", 34)
        font_small = ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf", 24)
    except OSError:
        font_big = font_mid = font_small = ImageFont.load_default()
    pd.text((730, 600), "Пунктир", font=font_big, fill=(245, 248, 255))
    pd.text((734, 700), "Нативный попутчик в поездке", font=font_mid, fill=(170, 205, 235))
    pd.text((734, 760), "Маршрут · В пути · Карта · Компаньон", font=font_small, fill=(120, 170, 215))

    # Палитра.
    swatches = [("#1F6FFF", (31, 111, 255)), ("#5CD6FF", (92, 214, 255)), ("#0A1630", (10, 22, 48)), ("#F5F8FF", (245, 248, 255))]
    for index, (label, color) in enumerate(swatches):
        x = 96 + index * 150
        pd.rounded_rectangle([x, 690, x + 112, 790], radius=24, fill=color, outline=(255, 255, 255, 40))
        pd.text((x, 806), label, font=font_small, fill=(180, 205, 230))
    os.makedirs(DESIGN, exist_ok=True)
    preview.save(os.path.join(DESIGN, "brand-preview.png"))
    icon.save(os.path.join(DESIGN, "app-icon.png"))
    logo.save(os.path.join(DESIGN, "logo-transparent.png"))


def main() -> None:
    # Корневые Contents.json.
    write_json(os.path.join(ASSETS, "Contents.json"), {"info": {"author": "xcode", "version": 1}})

    # AppIcon.
    app_icon_dir = os.path.join(ASSETS, "AppIcon.appiconset")
    os.makedirs(app_icon_dir, exist_ok=True)
    icon = draw_route_mark(1024, scale=2)
    # Иконка приложения для App Store не должна содержать альфа-канал:
    # сохраняем непрозрачный RGB PNG (color type 2).
    icon.convert("RGB").save(os.path.join(app_icon_dir, "AppIcon-1024.png"))
    write_json(os.path.join(app_icon_dir, "Contents.json"), {
        "images": [{
            "filename": "AppIcon-1024.png",
            "idiom": "universal",
            "platform": "ios",
            "size": "1024x1024",
        }],
        "info": {"author": "xcode", "version": 1},
    })

    # LaunchLogo (1x/2x/3x), прозрачный фон.
    launch_dir = os.path.join(ASSETS, "LaunchLogo.imageset")
    os.makedirs(launch_dir, exist_ok=True)
    for scale, suffix in [(1, "1x"), (2, "2x"), (3, "3x")]:
        logo = draw_route_mark(120 * scale, scale=2, transparent=True)
        logo.save(os.path.join(launch_dir, f"LaunchLogo@{suffix}.png"))
    write_json(os.path.join(launch_dir, "Contents.json"), {
        "images": [
            {"filename": "LaunchLogo@1x.png", "idiom": "universal", "scale": "1x"},
            {"filename": "LaunchLogo@2x.png", "idiom": "universal", "scale": "2x"},
            {"filename": "LaunchLogo@3x.png", "idiom": "universal", "scale": "3x"},
        ],
        "info": {"author": "xcode", "version": 1},
    })

    def color_set(name: str, light: str, dark: str) -> None:
        directory = os.path.join(ASSETS, f"{name}.colorset")
        os.makedirs(directory, exist_ok=True)
        # light/dark — hex RGB.
        def comp(hex_value: str) -> dict:
            hex_value = hex_value.lstrip("#")
            return {
                "red": f"0x{hex_value[0:2]}",
                "green": f"0x{hex_value[2:4]}",
                "blue": f"0x{hex_value[4:6]}",
                "alpha": "1.000",
            }
        write_json(os.path.join(directory, "Contents.json"), {
            "colors": [
                {"idiom": "universal", "color": {"color-space": "srgb", "components": comp(light)}},
                {"idiom": "universal", "appearances": [{"appearance": "luminosity", "value": "dark"}], "color": {"color-space": "srgb", "components": comp(dark)}},
            ],
            "info": {"author": "xcode", "version": 1},
        })

    color_set("AccentColor", "#1F6FFF", "#6CB6FF")
    color_set("LaunchBackground", "#0A1630", "#0A1630")
    color_set("WidgetBackground", "#0A1630", "#0A1630")

    make_preview(icon, draw_route_mark(460, scale=2, transparent=True))
    print("Ассеты созданы в", ASSETS)


if __name__ == "__main__":
    main()
