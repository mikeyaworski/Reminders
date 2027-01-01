"""Draws the app icon for every platform: a white bell on blue.

Run from the client folder: python tool/make_icons.py
Needs only Python itself.
"""
import math
import struct
import zlib

TOP, BOTTOM = (0x5A, 0xA2, 0xFF), (0x1F, 0x62, 0xD0)


def half_width(y):
    """How far the bell reaches to the left and right at a height."""
    def circle(middle, radius):
        return math.sqrt(max(0, radius ** 2 - (y - middle) ** 2))

    if y < 0.40:
        return max(circle(0.40, 0.155), circle(0.25, 0.035))
    if y < 0.655:
        return 0.155 + 0.075 * max(0, (y - 0.52) / 0.135) ** 2
    return circle(0.69, 0.065) if y > 0.69 else 0


def draw(size, square=False):
    """RGBA rows with smooth edges."""
    rows = []
    steps = 8
    for j in range(size):
        widths = [half_width((j + (k + 0.5) / steps) / size) for k in range(steps)]
        y = (j + 0.5) / size
        row = bytearray()
        for i in range(size):
            x = abs((i + 0.5) / size - 0.5)
            disc = 1 if square else max(0, min(1, 0.5 + (0.48 - math.hypot(x, y - 0.5)) * size))
            bell = sum(max(0, min(1, 0.5 + (w - x) * size)) for w in widths if w) / steps
            for a, b in zip(TOP, BOTTOM):
                c = a + (b - a) * y
                row.append(round(c + (255 - c) * bell))
            row.append(round(255 * disc))
        rows.append(bytes(row))
    return rows


def png(size, square=False):
    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

    raw = b"".join(b"\0" + r for r in draw(size, square))
    return (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def bmp(size):
    pixels = b"".join(
        bytes(v for i in range(0, len(r), 4) for v in (r[i + 2], r[i + 1], r[i], r[i + 3]))
        for r in reversed(draw(size)))
    mask = bytes(((size + 31) // 32 * 4) * size)
    return struct.pack("<IiiHHIIiiII", 40, size, size * 2, 1, 32, 0,
                       len(pixels) + len(mask), 0, 0, 0, 0) + pixels + mask


def ico(path):
    sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256]
    images = [png(s) if s == 256 else bmp(s) for s in sizes]
    offset = 6 + 16 * len(sizes)
    out = struct.pack("<HHH", 0, 1, len(sizes))
    for s, data in zip(sizes, images):
        out += struct.pack("<BBBBHHII", s % 256, s % 256, 0, 0, 1, 32, len(data), offset)
        offset += len(data)
    with open(path, "wb") as f:
        f.write(out + b"".join(images))


ico("windows/runner/resources/app_icon.ico")
for size in [16, 32, 64, 128, 256, 512, 1024]:
    with open(f"macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_{size}.png", "wb") as f:
        f.write(png(size))
for name, size in [("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192)]:
    with open(f"android/app/src/main/res/mipmap-{name}/ic_launcher.png", "wb") as f:
        f.write(png(size))
for size in [192, 512]:
    with open(f"web/icons/Icon-{size}.png", "wb") as f:
        f.write(png(size, square=True))
    with open(f"web/icons/Icon-maskable-{size}.png", "wb") as f:
        f.write(png(size, square=True))
with open("web/favicon.png", "wb") as f:
    f.write(png(32))
