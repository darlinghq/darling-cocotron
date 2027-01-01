# Copyright (C) 2026 Lubos Dolezel
# Writes Assets.xcassets: image and colour sets with appearance, scale, idiom and gamut variants, each variant a
# solid colour of its own (so a probe can tell which one was chosen).
import json, os, struct, sys, zlib

def png(path, width, height, rgb):
    raw = b''.join(b'\0' + bytes(rgb) * width for y in range(height))
    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data) & 0xffffffff)
    with open(path, 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n')
        f.write(chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0)))
        f.write(chunk(b'IDAT', zlib.compress(raw, 9)))
        f.write(chunk(b'IEND', b''))

DARK = {'appearance': 'luminosity', 'value': 'dark'}
LIGHT = {'appearance': 'luminosity', 'value': 'light'}
HIGH = {'appearance': 'contrast', 'value': 'high'}
info = {'version': 1, 'author': 'xcode'}
root = os.path.join(sys.argv[1], 'Assets.xcassets')
os.makedirs(root, exist_ok=True)
json.dump({'info': info}, open(os.path.join(root, 'Contents.json'), 'w'))

def imageset(name, variants):
    d = os.path.join(root, name + '.imageset')
    os.makedirs(d, exist_ok=True)
    entries = []
    for i, (rgb, scale, extra) in enumerate(variants):
        points = 8
        png(os.path.join(d, 'i%d.png' % i), points * scale, points * scale, rgb)
        e = {'idiom': 'universal', 'filename': 'i%d.png' % i, 'scale': '%dx' % scale}
        e.update(extra)
        entries.append(e)
    json.dump({'images': entries, 'info': info}, open(os.path.join(d, 'Contents.json'), 'w'), indent=1)

# Dark: a red (1x) / green (2x) image, blue / yellow in the dark appearance.
imageset('Dark', [((255, 0, 0), 1, {}), ((0, 255, 0), 2, {}),
                  ((0, 0, 255), 1, {'appearances': [DARK]}), ((255, 255, 0), 2, {'appearances': [DARK]})])
# LightDark: an any, a light and a dark variant.
imageset('LightDark', [((255, 0, 0), 1, {}), ((0, 255, 0), 1, {'appearances': [LIGHT]}),
                       ((0, 0, 255), 1, {'appearances': [DARK]})])
# Contrast: any, high contrast, dark and dark high contrast.
imageset('Contrast', [((255, 0, 0), 1, {}), ((0, 255, 0), 1, {'appearances': [HIGH]}),
                      ((0, 0, 255), 1, {'appearances': [DARK]}), ((255, 255, 0), 1, {'appearances': [DARK, HIGH]})])
# Idiom: universal and mac variants.
imageset('Idiom', [((255, 0, 0), 1, {}), ((0, 255, 0), 1, {'idiom': 'mac'})])
# Gamut: sRGB and Display P3 variants.
imageset('Gamut', [((255, 0, 0), 1, {'display-gamut': 'sRGB'}), ((0, 255, 0), 1, {'display-gamut': 'display-P3'})])
# OnlyTwo: a 2x image only.
imageset('OnlyTwo', [((255, 0, 0), 2, {})])
# Scales: 1x red, 2x green.
imageset('Scales', [((255, 0, 0), 1, {}), ((0, 255, 0), 2, {})])

# Mixed: 1x and 2x for any appearance, the dark appearance has 1x only.
imageset('Mixed', [((255, 0, 0), 1, {}), ((0, 255, 0), 2, {}), ((0, 0, 255), 1, {'appearances': [DARK]})])

def colorset(name, variants):
    d = os.path.join(root, name + '.colorset')
    os.makedirs(d, exist_ok=True)
    entries = []
    for rgb, extra in variants:
        e = {'idiom': 'universal', 'color': {'color-space': 'srgb', 'components':
             {'red': str(rgb[0] / 255.0), 'green': str(rgb[1] / 255.0), 'blue': str(rgb[2] / 255.0), 'alpha': '1.000'}}}
        e.update(extra)
        entries.append(e)
    json.dump({'colors': entries, 'info': info}, open(os.path.join(d, 'Contents.json'), 'w'), indent=1)

colorset('CDark', [((255, 0, 0), {}), ((0, 0, 255), {'appearances': [DARK]})])
colorset('CContrast', [((255, 0, 0), {}), ((0, 255, 0), {'appearances': [HIGH]}),
                       ((0, 0, 255), {'appearances': [DARK]}), ((255, 255, 0), {'appearances': [DARK, HIGH]})])
colorset('CLight', [((255, 0, 0), {}), ((0, 255, 0), {'appearances': [LIGHT]}), ((0, 0, 255), {'appearances': [DARK]})])
colorset('CIdiom', [((255, 0, 0), {}), ((0, 255, 0), {'idiom': 'mac'})])
colorset('CGamut', [((255, 0, 0), {'display-gamut': 'sRGB'}), ((0, 255, 0), {'display-gamut': 'display-P3'})])
