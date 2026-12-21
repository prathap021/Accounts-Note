#!/usr/bin/env python3
"""Builds the Play Store screenshots and promo video from raw app captures.

    scripts/store_assets.py <captures folder> [--video]

The captures come from patrol_test/screenshots_test.dart, which runs the app on
sample data (patrol_test/README.md, "Screenshots"). Never use captures of a
real account: names, photos and amounts end up on the public listing.

Writes store/screenshots (phone), store/tablet-7in and store/tablet-10in, and
with --video also store/promo-video.mp4 (needs ffmpeg). Needs Pillow.
"""
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
STORE = ROOT / "store"
FONTS = ROOT / "assets/fonts/figtree"
TOP, BOTTOM = (15, 118, 110), (20, 184, 166)

# file name, capture, title, subtitle
SHOTS = [
    ("01-home", "02_dashboard", "Your month at a glance", "Balance, income and spending in one place"),
    ("02-add-entry", "06_add_expense", "Log an entry in seconds", "Type the amount, pick a category, done"),
    ("03-activity", "07_activity", "Every entry, searchable", "Find notes, categories or cards fast"),
    ("04-reports", "09_reports", "Know where it went", "Clear reports by category"),
    ("05-export", "19_export", "Take your report with you", "Export to PDF, Excel or CSV"),
    ("06-budgets", "08_budgets", "Stay inside your budget", "Monthly limits, overall or by category"),
    ("07-accounts", "13_accounts", "Accounts and cards together", "Cash, bank, UPI and credit cards"),
    ("08-dark", "14_dashboard_dark", "Easy on the eyes", "Light and dark, or follow your phone"),
]


def font(weight, size):
    return ImageFont.truetype(str(FONTS / f"Figtree-{weight}.ttf"), size)


def background(width, height):
    column = Image.new("RGB", (1, height))
    for y in range(height):
        t = y / (height - 1)
        column.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(TOP, BOTTOM)))
    return column.resize((width, height))


def card(capture, height, radius):
    """The capture as a rounded card [height] pixels tall."""
    width = round(capture.width * height / capture.height)
    image = capture.resize((width, height), Image.LANCZOS).convert("RGBA")
    scale = 4
    mask = Image.new("L", (width * scale, height * scale), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, width * scale - 1, height * scale - 1), radius * scale, fill=255)
    image.putalpha(mask.resize((width, height), Image.LANCZOS))
    return image


def place(canvas, image, x, y, blur):
    shadow = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    shadow.paste((4, 47, 46, 110), (x, y + blur // 2), image.getchannel("A"))
    canvas.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(blur)))
    canvas.alpha_composite(image, (x, y))


def phone(capture, title, subtitle):
    canvas = background(1080, 1920).convert("RGBA")
    draw = ImageDraw.Draw(canvas)
    draw.text((540, 160), title, font=font("ExtraBold", 70), fill="white", anchor="mm")
    draw.text((540, 238), subtitle, font=font("Medium", 38), fill=(214, 244, 240), anchor="mm")
    image = card(capture, 1540, 52)
    place(canvas, image, (1080 - image.width) // 2, 330, 36)
    return canvas.convert("RGB")


def tablet(capture, title, subtitle, width, height):
    unit = height / 1080
    canvas = background(width, height).convert("RGBA")
    draw = ImageDraw.Draw(canvas)
    left = round(150 * unit)
    logo = Image.open(STORE / "icon-512.png").convert("RGBA")
    side = round(120 * unit)
    canvas.alpha_composite(card(logo, side, round(28 * unit)), (left, round(330 * unit)))
    draw.text((left, round(545 * unit)), title, font=font("ExtraBold", round(74 * unit)), fill="white", anchor="lm")
    draw.text((left, round(640 * unit)), subtitle, font=font("Medium", round(40 * unit)), fill=(214, 244, 240), anchor="lm")
    image = card(capture, round(960 * unit), round(40 * unit))
    place(canvas, image, width - image.width - round(210 * unit), round(60 * unit), round(30 * unit))
    return canvas.convert("RGB")


def title_card(line, small):
    canvas = Image.open(STORE / "feature-graphic-1024x500.png").convert("RGB")
    canvas = canvas.resize((2212, 1080), Image.LANCZOS).crop((146, 0, 2066, 1080))
    if line:
        canvas = background(1920, 1080)
        draw = ImageDraw.Draw(canvas)
        logo = Image.open(STORE / "icon-512.png").convert("RGBA").resize((220, 220), Image.LANCZOS)
        rounded = card(logo, 220, 48)
        canvas.paste(rounded, (850, 260), rounded)
        draw.text((960, 610), line, font=font("ExtraBold", 96), fill="white", anchor="mm")
        draw.text((960, 720), small, font=font("Medium", 46), fill=(214, 244, 240), anchor="mm")
    return canvas


def video(frames, out, seconds=3.4, fade=0.5):
    """Cross-fades [frames] into a silent 1920x1080 video."""
    with tempfile.TemporaryDirectory() as folder:
        args = ["ffmpeg", "-y", "-loglevel", "error"]
        for i, frame in enumerate(frames):
            path = f"{folder}/{i:02}.png"
            frame.save(path)
            args += ["-loop", "1", "-framerate", "30", "-t", str(seconds), "-i", path]
        chain, last = [], "0:v"
        for i in range(1, len(frames)):
            offset = i * (seconds - fade)
            chain.append(f"[{last}][{i}:v]xfade=transition=fade:duration={fade}:offset={offset:.2f}[v{i}]")
            last = f"v{i}"
        chain.append(f"[{last}]format=yuv420p[out]")
        subprocess.run(args + ["-filter_complex", ";".join(chain), "-map", "[out]", "-c:v", "libx264",
                               "-preset", "medium", "-crf", "18", "-movflags", "+faststart", str(out)], check=True)


def main():
    arguments = [a for a in sys.argv[1:] if not a.startswith("--")]
    if len(arguments) != 1:
        sys.exit(__doc__)
    captures = Path(arguments[0])
    for folder in ("screenshots", "tablet-7in", "tablet-10in"):
        (STORE / folder).mkdir(parents=True, exist_ok=True)
        for old in (STORE / folder).glob("*.png"):
            old.unlink()
    frames = []
    for name, source, title, subtitle in SHOTS:
        capture = Image.open(captures / f"{source}.png").convert("RGB")
        phone(capture, title, subtitle).save(STORE / f"screenshots/{name}.png", optimize=True)
        small = tablet(capture, title, subtitle, 1920, 1080)
        small.save(STORE / f"tablet-7in/{name}.png", optimize=True)
        tablet(capture, title, subtitle, 2560, 1440).save(STORE / f"tablet-10in/{name}.png", optimize=True)
        frames.append(small)
        print(name)
    if "--video" in sys.argv:
        video([title_card(None, None), *frames, title_card("Accounts Note", "Free to start. No ads.")],
              STORE / "promo-video.mp4")
        print("promo-video.mp4")


if __name__ == "__main__":
    main()
