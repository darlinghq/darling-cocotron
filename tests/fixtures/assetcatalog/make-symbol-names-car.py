# Copyright (C) 2026 Darling Developers
# Writes Assets-symbolnames.car, a tiny compiled asset catalog written by hand, not by actool, for
# tests/appkit-nsimage-symbol-name-catalog.m. It has two image sets, both uncompressed ARGB bitmaps at scale 1 and
# not template images:
#   dt.custom (1)  6 x 4, every pixel blue; a name no symbol list has
#   globe (2)      4 x 4, every pixel red; the name of a symbol that Darling draws itself
# The writing helpers are those of make-multileaf-car.py (the same layout notes apply).
#
# Usage: make-symbol-names-car.py [output path]    (default: Assets-symbolnames.car next to this script)
import importlib.util
import os
import sys

sys.dont_write_bytecode = True  # importing the writer must not leave a __pycache__ next to it
here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location('multileaf', os.path.join(here, 'make-multileaf-car.py'))
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)


def build():
    red, blue = (255, 0, 0, 255), (0, 0, 255, 255)
    blocks = m.Blocks()
    key_format = b'tmfk' + m.le32(1) + m.le32(2) + m.le32(m.ATTRIBUTE_SCALE) + m.le32(m.ATTRIBUTE_IDENTIFIER)
    facets = m.add_tree(blocks, m.leaf((b'dt.custom', m.facet(1)), (b'globe', m.facet(2))))
    renditions = m.add_tree(blocks, m.leaf(
        (m.rendition_key(1), m.rendition(6, 4, m.PIXEL_FORMAT_ARGB, 0, m.argb(*[blue] * 24))),
        (m.rendition_key(2), m.rendition(4, 4, m.PIXEL_FORMAT_ARGB, 0, m.argb(*[red] * 16)))))
    key_format_block = blocks.add(key_format)
    return m.package(blocks, [(b'FACETKEYS', facets), (b'KEYFORMAT', key_format_block), (b'RENDITIONS', renditions)])


if __name__ == '__main__':
    path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(here, 'Assets-symbolnames.car')
    with open(path, 'wb') as f:
        f.write(build())
