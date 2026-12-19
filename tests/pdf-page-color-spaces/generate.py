# Copyright (C) 2026 Lubos Dolezel
"""Build a one-page PDF fixture matrix from sRGB, P3 and Adobe RGB ICC files."""
from pathlib import Path
import sys


def stream(entries, data):
    return b"<< " + entries + b" /Length %d >>\nstream\n" % len(data) + data + b"\nendstream"


def make_pdf(name, *, page=b"", parent=b"", resources=b"<< >>", extra=()):
    page_resources = b"" if resources is None else b" /Resources " + resources
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 " + parent + b" >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 16 16] /Contents 4 0 R"
        + page_resources + page + b" >>",
        stream(b"", b"0 1 0 rg 0 0 16 16 re f"),
        *extra,
    ]
    pdf = bytearray(b"%PDF-1.6\n")
    offsets = []
    for index, obj in enumerate(objects, 1):
        offsets.append(len(pdf))
        pdf += b"%d 0 obj\n" % index + obj + b"\nendobj\n"
    xref_offset = len(pdf)
    pdf += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objects) + 1)
    for offset in offsets:
        pdf += b"%010d 00000 n \n" % offset
    pdf += b"trailer << /Size %d /Root 1 0 R >>\n" % (len(objects) + 1)
    pdf += b"startxref\n%d\n%%%%EOF\n" % xref_offset
    (root / f"{name}.pdf").write_bytes(pdf)


def group(space):
    return b" /Group << /S /Transparency /I true /CS " + space + b" >>"


root = Path(sys.argv[1])
srgb, p3, adobe = [stream(b"/N 3 /Alternate /DeviceRGB", Path(p).read_bytes()) for p in sys.argv[2:]]
icc_space = b"[/ICCBased 5 0 R]"
icc_resources = b"<< /ColorSpace << /Probe " + icc_space + b" >> >>"
make_pdf("device-rgb-group", page=group(b"/DeviceRGB"))
make_pdf("device-cmyk-group", page=group(b"/DeviceCMYK"))
make_pdf("calrgb-group", page=group(b"[/CalRGB << /WhitePoint [0.9505 1 1.089] /Gamma [2.2 2.2 2.2] >>]"))
make_pdf("calgray-group", page=group(b"[/CalGray << /WhitePoint [0.9505 1 1.089] /Gamma 2.2 >>]"))
make_pdf("icc-group", page=group(icc_space), extra=(p3,))
make_pdf("unknown-group", page=group(b"/Probe"), resources=b"<< /ColorSpace << /Probe /DeviceRGB >> >>")
make_pdf("wrong-group-type", page=b" /Group << /S /Other /CS /DeviceRGB >>")
make_pdf("parent-group", parent=group(b"/DeviceRGB"))
make_pdf("wide-resource", resources=icc_resources, extra=(p3,))
make_pdf("narrow-resource", resources=icc_resources, extra=(srgb,))
make_pdf("adobe-resource", resources=icc_resources, extra=(adobe,))
nested = b"<< /XObject << /Probe 6 0 R >> >>"
form = stream(b"/Type /XObject /Subtype /Form /BBox [0 0 16 16] /Resources " + icc_resources, b"")
image = stream(b"/Type /XObject /Subtype /Image /Width 1 /Height 1 /BitsPerComponent 8 /ColorSpace " + icc_space,
               bytes([0, 255, 0]))
make_pdf("nested-form", resources=nested, extra=(p3, form))
make_pdf("nested-image", resources=nested, extra=(p3, image))
make_pdf("inherited-resources", resources=None, parent=b"/Resources " + icc_resources, extra=(p3,))
make_pdf("indexed-resource", resources=b"<< /ColorSpace << /Probe [/Indexed " + icc_space + b" 0 <00FF00>] >> >>",
         extra=(p3,))
make_pdf("unused-profile", extra=(p3,))
