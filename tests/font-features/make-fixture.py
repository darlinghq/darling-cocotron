# Generates the fixtures of the font feature tests. Requires fontTools (MIT). Usage: python3 make-fixture.py outdir
#   DarlingFeatureTest.ttf    'feat' and 'morx' (AAT), written here after the TrueType Reference Manual
#   DarlingDefaultTest.ttf    the same with other default flags
#   DarlingOpenTypeTest.ttf   'GSUB' only
# The glyphs are made-up boxes; what tells them apart is the advance width.
# Copyright (C) 2026 Lubos Dolezel. Released under the SIL OFL 1.1 (see OFL.txt).
import os, struct, sys
from fontTools.fontBuilder import FontBuilder
from fontTools.feaLib.builder import addOpenTypeFeaturesFromString
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib.tables.DefaultTable import DefaultTable

out = sys.argv[1]
os.makedirs(out, exist_ok=True)

# name, advance
GLYPHS = [(".notdef", 500), ("space", 250), ("a", 500), ("b", 510), ("c", 520), ("d", 530), ("e", 540),
          ("f", 550), ("g", 560), ("i", 300), ("one", 600),
          ("a.sc", 700), ("b.lig", 710), ("c.lig", 720), ("d.sup", 730), ("d.inf", 740), ("e.ss1", 750),
          ("g.ss2", 760), ("one.prop", 400), ("f_i", 800)]
CMAP = {0x20: "space", 0x31: "one"}
CMAP.update({ord(c): c for c in "abcdefgi"})

def build(family, path, tables=None, features=None, names=None):
    fb = FontBuilder(1000, isTTF=True)
    order = [g for g, _ in GLYPHS]
    fb.setupGlyphOrder(order)
    fb.setupCharacterMap(CMAP)
    glyphs = {}
    for g, width in GLYPHS:
        pen = TTGlyphPen(None)
        if g != "space":
            pen.moveTo((50, 0)); pen.lineTo((50, 700)); pen.lineTo((width - 50, 700)); pen.lineTo((width - 50, 0))
            pen.closePath()
        glyphs[g] = pen.glyph()
    fb.setupGlyf(glyphs)
    fb.setupHorizontalMetrics({g: (w, 0 if g == "space" else 50) for g, w in GLYPHS})
    fb.setupHorizontalHeader(ascent=800, descent=-200)
    fb.setupNameTable({"familyName": family, "styleName": "Regular",
                       "psName": family.replace(" ", "") + "-Regular"})
    for code, text in (names or {}).items():
        fb.font["name"].setName(text, code, 1, 0, 0)
        fb.font["name"].setName(text, code, 3, 1, 0x409)
    fb.setupOS2(sTypoAscender=800, sTypoDescender=-200, usWinAscent=800, usWinDescent=200)
    fb.setupPost()
    fb.font["head"].created = fb.font["head"].modified = 0
    fb.font.recalcTimestamp = False
    if features:
        addOpenTypeFeaturesFromString(fb.font, features)
    for tag, data in (tables or {}).items():
        table = DefaultTable(tag)
        table.data = data
        fb.font[tag] = table
    fb.save(path)

# feature type, flags, name code, [(selector, name code)]
EXCLUSIVE, USE_INDEX = 0x8000, 0x4000
FEATURES = [
    (1, 0, 256, [(2, 257), (4, 258)]),                                    # ligatures
    (6, EXCLUSIVE | USE_INDEX | 1, 259, [(0, 260), (1, 261)]),            # number spacing, default the second
    (10, EXCLUSIVE, 262, [(0, 263), (1, 264), (2, 265)]),                 # vertical position, default the first
    (35, 0, 266, [(2, 267), (4, 268)]),                                   # stylistic alternatives
]
NAMES = {256: "Ligatures", 257: "Common Ligatures", 258: "Rare Ligatures", 259: "Number Spacing",
         260: "Monospaced Numbers", 261: "Proportional Numbers", 262: "Vertical Position",
         263: "Normal Position", 264: "Superiors", 265: "Inferiors", 266: "Alternative Styles",
         267: "First Style", 268: "Second Style"}

def feat_table():
    head = struct.pack(">IHHI", 0x00010000, len(FEATURES), 0, 0)
    offset = len(head) + 12 * len(FEATURES)
    records, settings = b"", b""
    for type_, flags, name, selectors in FEATURES:
        records += struct.pack(">HHIHh", type_, len(selectors), offset + len(settings), flags, name)
        for selector, selector_name in selectors:
            settings += struct.pack(">Hh", selector, selector_name)
    return head + records + settings

COMMON, RARE, PROPORTIONAL, SUPERIORS, INFERIORS, STYLE1, STYLE2 = (1 << i for i in range(7))

def morx_table(default_flags):
    order = [g for g, _ in GLYPHS]
    # by bit of the subfeature flags: what it replaces
    substitutions = [("b", "b.lig"), ("c", "c.lig"), ("one", "one.prop"), ("d", "d.sup"), ("d", "d.inf"),
                     ("e", "e.ss1"), ("g", "g.ss2")]
    every = 0xFFFFFFFF
    # type, selector, flags to enable, flags to keep
    entries = [(1, 2, COMMON, every), (1, 3, 0, every & ~COMMON), (1, 4, RARE, every), (1, 5, 0, every & ~RARE),
               (6, 0, 0, every & ~PROPORTIONAL), (6, 1, PROPORTIONAL, every),
               (10, 0, 0, every & ~(SUPERIORS | INFERIORS)), (10, 1, SUPERIORS, every & ~INFERIORS),
               (10, 2, INFERIORS, every & ~SUPERIORS),
               (35, 2, STYLE1, every), (35, 3, 0, every & ~STYLE1), (35, 4, STYLE2, every),
               (35, 5, 0, every & ~STYLE2)]
    subtables = b""
    for bit, (old, new) in enumerate(substitutions):
        # a noncontextual substitution (type 4) with a lookup table of format 6 (one glyph, one value)
        lookup = struct.pack(">6H", 6, 4, 1, 4, 0, 0)
        lookup += struct.pack(">4H", order.index(old), order.index(new), 0xFFFF, 0xFFFF)
        subtables += struct.pack(">III", 12 + len(lookup), 4, 1 << bit) + lookup
    features = b"".join(struct.pack(">HHII", *e) for e in entries)
    length = 16 + len(features) + len(subtables)
    chain = struct.pack(">IIII", default_flags, length, len(entries), len(substitutions))
    return struct.pack(">HHI", 2, 0, 1) + chain + features + subtables

build("Darling Feature Test", os.path.join(out, "DarlingFeatureTest.ttf"),
      tables={"feat": feat_table(), "morx": morx_table(COMMON | PROPORTIONAL)}, names=NAMES)
# The same features with other default flags: the flags and 'feat' disagree on number spacing.
build("Darling Default Test", os.path.join(out, "DarlingDefaultTest.ttf"),
      tables={"feat": feat_table(), "morx": morx_table(RARE | STYLE2)}, names=NAMES)

build("Darling OpenType Test", os.path.join(out, "DarlingOpenTypeTest.ttf"), features="""
languagesystem DFLT dflt;
languagesystem latn dflt;
feature liga { sub f i by f_i; } liga;
feature smcp { sub a by a.sc; } smcp;
feature dlig { sub b by b.lig; } dlig;
feature sups { sub d by d.sup; } sups;
feature ss01 { featureNames { name "First Style"; }; sub e by e.ss1; } ss01;
feature pnum { sub one by one.prop; } pnum;
""")
