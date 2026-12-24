"""Draws every system's icon from the shapes in assets/icon/icon.svg. Run again after changing the icon. Needs Pillow."""
import json, os
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TILE, BARS = '#0F0F11', '#FFFFFF'
S = 4  # drawn four times larger, then made small, for smooth edges


def icon(size, opaque=False):
    n = size * S
    k = n / 1024
    im = Image.new('RGBA', (n, n), TILE if opaque else (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    if not opaque:
        d.rounded_rectangle([0, 0, n - 1, n - 1], n * 0.219, fill=TILE)
    for x, h in ((296, 584), (416, 440), (536, 296), (656, 152)):
        y = 512 - h / 2
        d.rounded_rectangle([x * k, y * k, (x + 96) * k, (y + h) * k], 48 * k, fill=BARS)
    im = im.resize((size, size), Image.LANCZOS)
    return im.convert('RGB') if opaque else im


def main():
    icon(192).save(os.path.join(HERE, 'assets/icon/icon.png'))
    d = os.path.join(HERE, 'ios/Runner/Assets.xcassets/AppIcon.appiconset')
    for i in json.load(open(os.path.join(d, 'Contents.json')))['images']:
        if 'filename' in i:
            px = round(float(i['size'].split('x')[0]) * int(i['scale'][0]))
            icon(px, opaque=True).save(os.path.join(d, i['filename']))


if __name__ == '__main__':
    main()
