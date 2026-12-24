# Copyright (C) 2026 Lubos Dolezel
# Writes Assets.xcassets: a small image of two colours, which actool stores with a colour table, and a small
# black template image. One image per scale and pixel format, so that actool does not pack them together.
import json, os, struct, sys, zlib

def png(path, width, height, pixel, color=6):
    channels = {6: 4, 4: 2}[color]
    raw = b''.join(b'\0' + b''.join(bytes(pixel(x, y)[:channels]) for x in range(width)) for y in range(height))
    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data) & 0xffffffff)
    with open(path, 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n')
        f.write(chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, color, 0, 0, 0)))
        f.write(chunk(b'IDAT', zlib.compress(raw)))
        f.write(chunk(b'IEND', b''))

def imageset(root, name, scale, writer, properties=None):
    d = os.path.join(root, name + '.imageset')
    os.makedirs(d, exist_ok=True)
    writer(os.path.join(d, 'image.png'))
    c = {'images': [{'idiom': 'universal', 'filename': 'image.png', 'scale': scale}], 'info': {'version': 1, 'author': 'xcode'}}
    if properties: c['properties'] = properties
    json.dump(c, open(os.path.join(d, 'Contents.json'), 'w'), indent=2)

root = os.path.join(sys.argv[1], 'Assets.xcassets')
os.makedirs(root, exist_ok=True)
json.dump({'info': {'version': 1, 'author': 'xcode'}}, open(os.path.join(root, 'Contents.json'), 'w'))
# Two: 40 x 24 pixels at scale 2, the left half red, the right half blue.
imageset(root, 'Two', '2x', lambda p: png(p, 40, 24, lambda x, y: (255, 0, 0, 255) if x < 20 else (0, 0, 255, 255)))
# Mask: 24 x 40 pixels, black, opaque inside the columns 4..19 of the rows 8..31.
imageset(root, 'Mask', '1x', lambda p: png(p, 24, 40, lambda x, y: (0, 255 if 4 <= x < 20 and 8 <= y < 32 else 0), 4),
         {'template-rendering-intent': 'template'})
