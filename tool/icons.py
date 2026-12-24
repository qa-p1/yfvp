"""Draws every system's icon from the shapes in assets/icon/icon.svg. Run again after changing the icon. Needs Pillow."""
import json, os
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TILE, BARS = '#0F0F11', '#FFFFFF'
S = 4  # drawn four times larger, then made small, for smooth edges


def bars(d, n, scale=1.0, colour=BARS):
    """The four bars in the middle of a square of n pixels."""
    k = n / 1024 * scale
    o = n / 2 - 512 * k
    for x, h in ((296, 584), (416, 440), (536, 296), (656, 152)):
        y = 512 - h / 2
        # The bars stand 12 right of the middle, so that the mark looks centred.
        d.rounded_rectangle([o + x * k, o + y * k, o + (x + 96) * k, o + (y + h) * k], 48 * k, fill=colour)


def icon(size, opaque=False, margin=0.0):
    n = size * S
    im = Image.new('RGBA', (n, n), TILE if opaque else (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    if not opaque:
        m = n * margin
        d.rounded_rectangle([m, m, n - 1 - m, n - 1 - m], (n - 2 * m) * 0.219, fill=TILE)
    bars(d, n, 1 - 2 * margin)
    im = im.resize((size, size), Image.LANCZOS)
    return im.convert('RGB') if opaque else im


def mark(size, scale, colour=BARS):
    """Only the bars, on nothing."""
    n = size * S
    im = Image.new('RGBA', (n, n), (0, 0, 0, 0))
    bars(ImageDraw.Draw(im), n, scale, colour)
    return im.resize((size, size), Image.LANCZOS)


def put(im, *path, **more):
    p = os.path.join(HERE, *path)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    im.save(p, **more)


def apple(folder, draw):
    d = os.path.join(HERE, folder, 'Runner/Assets.xcassets/AppIcon.appiconset')
    for i in json.load(open(os.path.join(d, 'Contents.json')))['images']:
        if 'filename' in i:
            draw(round(float(i['size'].split('x')[0]) * int(i['scale'][0]))).save(os.path.join(d, i['filename']))


def main():
    put(icon(192), 'assets/icon/icon.png')
    apple('ios', lambda px: icon(px, opaque=True))
    # A Mac's icons keep a tenth of the square free around them.
    apple('macos', lambda px: icon(px, margin=0.0977))
    sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256]
    put(icon(256), 'windows/runner/resources/app_icon.ico', sizes=[(s, s) for s in sizes],
        append_images=[icon(s) for s in sizes[:-1]])
    put(icon(512), 'linux/packaging/yfvp.png')
    res = 'android/app/src/main/res'
    for name, k in (('mdpi', 1), ('hdpi', 1.5), ('xhdpi', 2), ('xxhdpi', 3), ('xxxhdpi', 4)):
        put(icon(round(48 * k)), res, f'mipmap-{name}', 'ic_launcher.png')
        # Android cuts its own shape out of 108, of which 66 in the middle are always seen.
        put(mark(round(108 * k), 0.68), res, f'mipmap-{name}', 'ic_launcher_front.png')
        put(mark(round(24 * k), 1.35), res, f'drawable-{name}', 'ic_stat_yfvp.png')


if __name__ == '__main__':
    main()
