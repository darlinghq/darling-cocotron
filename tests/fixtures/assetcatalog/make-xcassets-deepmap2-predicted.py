# Copyright (C) 2026 Lubos Dolezel
# Writes Assets.xcassets: images that actool stores in the forms of its "deepmap2" compression that keep the
# colours (predicted rows, compressed or raw pixels, chunks of a large image). The pixel formulas are also in
# tests/appkit-asset-catalog-deepmap2-predicted.m. One small image per scale and pixel format, so that actool
# does not pack them together.
import json, os, struct, sys, zlib

def png(path, width, height, pixel, color):
    channels = {6: 4, 4: 2, 2: 3}[color]
    raw = b''.join(b'\0' + b''.join(bytes(pixel(x, y)[:channels]) for x in range(width)) for y in range(height))
    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data) & 0xffffffff)
    with open(path, 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n')
        f.write(chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, color, 0, 0, 0)))
        f.write(chunk(b'IDAT', zlib.compress(raw, 9)))
        f.write(chunk(b'IEND', b''))

def imageset(root, name, scale, width, height, pixel, color):
    d = os.path.join(root, name + '.imageset')
    os.makedirs(d, exist_ok=True)
    png(os.path.join(d, 'image.png'), width, height, pixel, color)
    c = {'images': [{'idiom': 'universal', 'filename': 'image.png', 'scale': scale}], 'info': {'version': 1, 'author': 'xcode'}}
    json.dump(c, open(os.path.join(d, 'Contents.json'), 'w'), indent=2)

def hash_of(k, x, y):
    return ((x * 73856093) ^ (y * 19349663) ^ (k * 83492791)) & 0xffffffff

def noise(k, x, y):
    h = hash_of(k, x, y)
    return (h & 255, (h >> 8) & 255, (h >> 16) & 255)

root = os.path.join(sys.argv[1], 'Assets.xcassets')
os.makedirs(root, exist_ok=True)
json.dump({'info': {'version': 1, 'author': 'xcode'}}, open(os.path.join(root, 'Contents.json'), 'w'))
# Soft: a gradient with a little noise, partly transparent.
imageset(root, 'Soft', '1x', 40, 28, lambda x, y: (
    (x * 4 + noise(1, x, y)[0] % 5) & 255, (y * 4 + noise(1, x, y)[1] % 5) & 255,
    (x * 2 + y * 2 + noise(1, x, y)[2] % 5) & 255, 200 + (x + y) % 50), 6)
# Noise: opaque noise.
imageset(root, 'Noise', '2x', 40, 28, lambda x, y: noise(2, x, y), 2)
# Grey: noisy grey with alpha.
imageset(root, 'Grey', '1x', 40, 28, lambda x, y: ((x * 3 + y * 2 + noise(3, x, y)[0] % 4) & 255, (x * 5 + y) & 255), 4)
# Tiny: a few pixels, which are stored as they are.
imageset(root, 'Tiny', '2x', 5, 17, lambda x, y: ((x * 7 + y * 3 + 2) & 255, (x * 3 + y * 11) & 255), 4)
# Few: a large image of three colours.
imageset(root, 'Few', '1x', 1100, 1000, lambda x, y: (255, 0, 0) if x < 500 + y // 2 else ((0, 0, 255) if y < 400 else (0, 200, 0)), 2)
# Large and LargeGrey: more rows than one chunk holds.
imageset(root, 'Large', '1x', 1100, 1000, lambda x, y: ((x * 3 + y) & 255, (y * 2) & 255, (x + y * 5) & 255), 2)
imageset(root, 'LargeGrey', '1x', 1100, 1000, lambda x, y: ((x + y * 3) & 255, (x * 3 + y) & 255), 4)
