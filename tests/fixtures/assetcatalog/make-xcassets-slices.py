# Copyright (C) 2026 Lubos Dolezel
# Writes Assets.xcassets: sliced (stretchable) images, each of the nine regions a solid color of its own, and
# an image with lossy compression, which actool stores with 16 bits per pixel when it is the only one (two would
# share a packed image, compressed as HEIC, which this reader does not decode). The pixel formulas are also in
# tests/appkit-asset-catalog-slices.m.
import json, os, struct, sys, zlib

def png(path, width, height, pixel):
    raw = b''.join(b'\0' + b''.join(bytes(pixel(x, y)) for x in range(width)) for y in range(height))
    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data) & 0xffffffff)
    with open(path, 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n')
        f.write(chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0)))
        f.write(chunk(b'IDAT', zlib.compress(raw, 9)))
        f.write(chunk(b'IEND', b''))

info = {'version': 1, 'author': 'xcode'}
root = os.path.join(sys.argv[1], 'Assets.xcassets')
os.makedirs(root, exist_ok=True)
json.dump({'info': info}, open(os.path.join(root, 'Contents.json'), 'w'))

def imageset(name, width, height, pixel, entry=None, properties=None):
    d = os.path.join(root, name + '.imageset')
    os.makedirs(d, exist_ok=True)
    png(os.path.join(d, 'image.png'), width, height, pixel)
    e = {'idiom': 'universal', 'filename': 'image.png', 'scale': '1x'}
    e.update(entry or {})
    c = {'images': [e], 'info': info}
    if properties:
        c['properties'] = properties
    json.dump(c, open(os.path.join(d, 'Contents.json'), 'w'), indent=1)

# The color of region (column, row), 0 to 2 from the left and the top.
def region(column, row):
    return (column * 120, row * 120, 200 if (column + row) % 2 else 40)

def sliced(name, width, height, mode, center, caps):
    left, right = caps.get('left', 0), caps.get('right', 0)
    top, bottom = caps.get('top', 0), caps.get('bottom', 0)
    def pixel(x, y):
        column = 0 if x < left else 2 if x >= width - right else 1
        row = 0 if y < top else 2 if y >= height - bottom else 1
        return region(column if left else 1, row if top else 1)
    imageset(name, width, height, pixel,
             {'resizing': {'mode': mode, 'center': center, 'cap-insets': caps}})

sliced('Nine', 40, 30, '9-part', {'mode': 'stretch', 'width': 4, 'height': 4},
       {'left': 10, 'right': 12, 'top': 8, 'bottom': 9})
sliced('NineTile', 40, 30, '9-part', {'mode': 'tile', 'width': 6, 'height': 5},
       {'left': 7, 'right': 8, 'top': 5, 'bottom': 6})
sliced('Across', 40, 30, '3-part-horizontal', {'mode': 'stretch', 'width': 4}, {'left': 10, 'right': 12})
sliced('Down', 40, 30, '3-part-vertical', {'mode': 'tile', 'height': 3}, {'top': 8, 'bottom': 9})
# Too large to share a packed image.
sliced('BigNine', 300, 200, '9-part', {'mode': 'stretch', 'width': 200, 'height': 150},
       {'left': 40, 'right': 50, 'top': 20, 'bottom': 25})

def gradient(x, y):
    return ((x * 2) & 255, (y * 2) & 255, (x + y) & 255)

imageset('Lossy', 128, 96, gradient, properties={'compression-type': 'lossy'})
