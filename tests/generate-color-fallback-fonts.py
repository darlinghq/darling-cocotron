#!/usr/bin/env python3
"""Generate the fonts for coretext-color-font-fallback with FontTools (MIT).

Usage: python generate-color-fallback-fonts.py OUTPUT_DIRECTORY (coretext-color-font-fallback-fonts)
Writes four tiny fonts, 1000 units per em:
  DarlingFallbackBase.ttf    outline glyph for A only (the font the text is set in)
  DarlingFallbackOutline.ttf outline glyphs for A and U+2699
  DarlingFallbackBitmap.ttf  colour bitmap (sbix) glyph for U+2699 and no outlines at all
  DarlingFallbackLayered.ttf layered colour (COLR) glyph with an outline, for U+2692 only
"""
import io
import pathlib
import struct
import sys
import zlib

from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import newTable
from fontTools.ttLib.tables.sbixGlyph import Glyph as SbixGlyph
from fontTools.ttLib.tables.sbixStrike import Strike

GEAR = 0x2699
HAMMER = 0x2692


def png():
    """A 16x16 opaque red PNG."""
    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))
    row = b"\x00" + b"\xff\x00\x00\xff" * 16
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 16, 16, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(row * 16)) + chunk(b"IEND", b""))


def square():
    pen = TTGlyphPen(None)
    pen.moveTo((100, 0))
    pen.lineTo((900, 0))
    pen.lineTo((900, 700))
    pen.lineTo((100, 700))
    pen.closePath()
    return pen.glyph()


def build(path, family, cmap, outlines, bitmap, layered=False):
    names = [".notdef"] + sorted(set(cmap.values()))
    builder = FontBuilder(1000, isTTF=True)
    builder.setupGlyphOrder(names)
    builder.setupCharacterMap(cmap)
    if outlines is not None:
        builder.setupGlyf({name: outlines(name) for name in names})
        builder.setupHorizontalMetrics({name: (1000, 100) for name in names})
    else:
        # bitmap only: no outline table, so the face is not scalable
        builder.setupHorizontalMetrics({name: (1000, 0) for name in names})
    builder.setupHorizontalHeader(ascent=800, descent=-200)
    builder.setupNameTable({
        "familyName": family, "styleName": "Regular",
        "uniqueFontIdentifier": family + "-Regular", "fullName": family + " Regular",
        "psName": family + "-Regular", "version": "Version 1.0",
    })
    builder.setupOS2(sTypoAscender=800, sTypoDescender=-200,
                     usWinAscent=800, usWinDescent=200, sCapHeight=700, sxHeight=500)
    builder.setupPost()
    font = builder.font
    if bitmap:
        sbix = newTable("sbix")
        sbix.version = 1
        sbix.flags = 1
        strike = Strike(ppem=16, resolution=72)
        for name in names[1:]:
            strike.glyphs[name] = SbixGlyph(glyphName=name, graphicType="png ", imageData=png())
        sbix.strikes = {16: strike}
        font["sbix"] = sbix
    if layered:
        from fontTools.colorLib.builder import buildCOLR, buildCPAL
        font["COLR"] = buildCOLR({name: [(name, 0)] for name in names[1:]})
        font["CPAL"] = buildCPAL([[(1.0, 0.0, 0.0, 1.0)]])
    font.recalcTimestamp = False
    font["head"].created = font["head"].modified = 2082844800
    builder.save(path)


out = pathlib.Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)
build(out / "DarlingFallbackBase.ttf", "DarlingFallbackBase", {65: "A"},
      lambda name: square(), False)
build(out / "DarlingFallbackOutline.ttf", "DarlingFallbackOutline", {65: "A", GEAR: "gear"},
      lambda name: square(), False)
build(out / "DarlingFallbackBitmap.ttf", "DarlingFallbackBitmap", {GEAR: "gear"}, None, True)
build(out / "DarlingFallbackLayered.ttf", "DarlingFallbackLayered", {HAMMER: "hammer"},
      lambda name: square(), False, layered=True)
