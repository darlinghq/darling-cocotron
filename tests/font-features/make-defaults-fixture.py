# Generates DarlingDefaultsTest.ttf, the fixture of coretext-default-features.m. Requires fontTools (MIT).
# Usage: python3 make-defaults-fixture.py DarlingDefaultsTest.ttf
# The glyphs are made-up boxes; what tells them apart is the advance width.
# Copyright (C) 2026 Lubos Dolezel. Released under the SIL OFL 1.1 (see OFL.txt).
import sys
from fontTools.fontBuilder import FontBuilder
from fontTools.feaLib.builder import addOpenTypeFeaturesFromString
from fontTools.pens.ttGlyphPen import TTGlyphPen
GLYPHS = [(".notdef", 500), ("space", 250), ("a", 500), ("b", 510), ("c", 520), ("d", 530), ("e", 540),
          ("f", 550), ("g", 560), ("i", 300), ("h", 570), ("j", 580), ("f_i", 800), ("b_b", 900), ("c_c", 910),
          ("g_g", 920), ("d.alt", 700), ("h_h", 930)]
CMAP = {0x20: "space"}
CMAP.update({ord(c): c for c in "abcdefghij"})
fb = FontBuilder(1000, isTTF=True)
fb.setupGlyphOrder([g for g, _ in GLYPHS])
fb.setupCharacterMap(CMAP)
glyphs = {}
for g, w in GLYPHS:
    pen = TTGlyphPen(None)
    if g != "space":
        pen.moveTo((50, 0)); pen.lineTo((50, 700)); pen.lineTo((w - 50, 700)); pen.lineTo((w - 50, 0)); pen.closePath()
    glyphs[g] = pen.glyph()
fb.setupGlyf(glyphs)
fb.setupHorizontalMetrics({g: (w, 0 if g == "space" else 50) for g, w in GLYPHS})
fb.setupHorizontalHeader(ascent=800, descent=-200)
fb.setupNameTable({"familyName": "Darling Defaults Test", "styleName": "Regular", "psName": "DarlingDefaultsTest-Regular"})
fb.setupOS2(sTypoAscender=800, sTypoDescender=-200, usWinAscent=800, usWinDescent=200)
fb.setupPost()
addOpenTypeFeaturesFromString(fb.font, """
languagesystem DFLT dflt; languagesystem latn dflt;
feature liga { sub f i by f_i; } liga;
feature clig { sub b b by b_b; } clig;
feature dlig { sub c c by c_c; } dlig;
feature rlig { sub g g by g_g; } rlig;
feature hlig { sub h h by h_h; } hlig;
feature calt { sub a d' by d.alt; } calt;
feature kern { pos e j -200; } kern;
""")
fb.font["head"].created = fb.font["head"].modified = 0
fb.font.recalcTimestamp = False
fb.save(sys.argv[1])
