#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 Lubos Dolezel
#
# Host libraries (ELF) do not authenticate function pointers. On arm64e every callback given to one has to go
# through ELFCALLS_STRIP, and every plain address taken from one has to be signed before it is called. Only
# the compiler's view of arm64e shows the difference, so this reads clang's AST of the call sites:
#   arm64e-elf-callbacks.py SDK [CLANG-ARGUMENT...]
# SDK is Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk of a darling source tree, whose
# elfcalls.h has ELFCALLS_STRIP. The tree's framework-include, libcxx and indium are used too. The arguments
# go to clang first, for example -I of other headers. CLANG names the compiler (default: clang). Nothing is
# generated or run. Exits 0 on success, 1 on failure, 77 when the SDK, a host header or an arm64e-capable
# clang is missing.
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CLANG = os.environ.get("CLANG", "clang")
STRIP, SIGN = "__builtin_ptrauth_strip", "__builtin_ptrauth_sign_unauthenticated"
HOST_HEADERS = ("png.h", "gif_lib.h", "jpeglib.h", "tiffio.h", "freetype2/ft2build.h", "X11/Xlib.h",
                "fontconfig/fontconfig.h", "vulkan/vulkan.h")

XHANDLER = "CoreGraphics/X11.backend/CGSConnectionX11.m"
# file, function or method, callbacks that must be stripped, host pointers that must be signed
SITES = (
    ("Onyx2D/O2Encoder_PNG.m", "O2PNGEncoderWriteImage", "O2PNGEncoderError o2png_write_data longjmp", ""),
    ("Onyx2D/O2ImageSource_PNG.m", "load_png_image", "png_read_data longjmp", ""),
    ("Onyx2D/O2TIFFImageDirectory.m", "readImage:directory:",
     "sTIFFReadProc sTIFFWriteProc sTIFFSeekProc sTIFFCloseProc sTIFFSizeProc sTIFFMapFileProc "
     "sTIFFUnmapFileProc", ""),
    ("Onyx2D/O2ImageSource_GIF.m", "initWithDataProvider:options:", "readCallback", ""),
    ("Onyx2D/O2ImageDecoder_JPEG_libjpeg.m", "O2JPEGGetDimensions", "o2error_exit", ""),
    ("Onyx2D/O2ImageDecoder_JPEG_libjpeg.m", "stbi_jpeg_load_from_memory", "o2error_exit", ""),
    ("Onyx2D/O2ImageDecoder_JPEG_libjpeg.m", "o2error_exit", "", "output_message"),
    ("Onyx2D/O2Path.m", "O2PathCreateCopyByStrokingPath",
     "O2StrokeMove O2StrokeLine O2StrokeQuad O2StrokeCubic", ""),
    ("Onyx2D/O2Font_freetype.m", "createOutlinePathForGlyph:transform:",
     "outlineMoveTo outlineLineTo outlineConicTo outlineCubicTo", ""),
    ("AppKit/X11.backend/X11Display.m", "init", "errorHandler", ""),
    (XHANDLER, "withBadWindowIgnored", "ignoreBadWindowWhileOrdering", ""),
    (XHANDLER, "ignoreBadWindowWhileOrdering", "", "previousOrderingErrorHandler"),
    (XHANDLER, "initWithConnectionID:", "errorHandler", ""),
    (XHANDLER, "orderedToplevelWindowIDs", "ignoreBadWindowWhileOrdering", ""),
    (XHANDLER, "_restackToplevelWindowsForLevelsAround:", "ignoreBadWindowWhileOrdering", ""),
    (XHANDLER, "setMode:forScreen:", "isRandRLayoutEvent", ""),
    (XHANDLER, "refreshHardwareState", "isInputEvent", ""),
    (XHANDLER, "X11HotKeyGrab", "X11HotKeyErrorHandler", ""),
    (XHANDLER, "X11HotKeyErrorHandler", "", "x11HotKeyPreviousHandler"),
    ("CoreGraphics/X11.backend/CGSWindowX11.m", "ignoreBadWindow", "", "g_previousErrorHandler"),
    ("CoreGraphics/X11.backend/CGSWindowX11.m", "_toplevelDidConfigure", "ignoreBadWindow", ""),
    ("CoreGraphics/X11.backend/CGSX11InputMethod.m", "create",
     "preeditStartCallback preeditDoneCallback preeditDrawCallback preeditCaretCallback", ""),
    ("QuartzCore/CAMetalZeroCopyEGL.mm", "probeEGL", "",
     "createImage destroyImage createSync destroySync waitSync dupNativeFenceFD imageTargetTexture2D "
     "queryModifiers"),
)


def skip(why):
    print("SKIP: " + why)
    sys.exit(77)


def command(sdk, extra, source):
    tree = os.path.abspath(os.path.join(sdk, *[".."] * 6))
    cxx = source.endswith(".mm")
    args = [CLANG, "-fsyntax-only", "-w", "-Wno-implicit-function-declaration", "-target", "arm64e-apple-macos11",
            "-x", "objective-c++" if cxx else "objective-c", "-fobjc-exceptions", "-isysroot", sdk, "-DDARLING"]
    args += extra
    if cxx:
        args += ["-std=gnu++17", "-DDARLING_METAL_ENABLED=1", "-nostdinc++",
                 "-isystem", os.path.join(tree, "src/external/libcxx/include"),
                 "-I", os.path.join(tree, "src/external/metal/deps/indium/include"),
                 "-I", os.path.join(tree, "src/external/metal/deps/indium/private-include")]
    else:
        args += ["-include", "math.h", "-include", "stdlib.h", "-include", "CoreFoundation/CoreFoundation.h"]
    args += ["-include", "Foundation/Foundation.h"]
    for directory in ("Onyx2D", "CoreGraphics", "CoreText", "AppKit", "OpenGL", "QuartzCore", "CoreData"):
        args += ["-I", os.path.join(ROOT, directory, "include")]
    for directory in ("", "Onyx2D", "CoreGraphics", "CoreText", "AppKit", "QuartzCore",
                      "CoreGraphics/X11.backend", "AppKit/X11.backend", "AppKit/private-include",
                      "CoreGraphics/private-include", "QuartzCore/private-include"):
        args += ["-I", os.path.join(ROOT, directory)]
    args += ["-I", os.path.join(tree, "framework-include"), "-idirafter", "/usr/include",
             "-idirafter", "/usr/include/freetype2"]
    return args


def signed_and_stripped(dump):
    """The names referenced in a clang AST dump, as (all, inside a strip, inside a signing) reference counts."""
    nodes = []  # (depth, text)
    for line in dump.splitlines():
        text = line.lstrip(" |`-")
        nodes.append((len(line) - len(text), text))

    def end(i):
        j = i + 1
        while j < len(nodes) and nodes[j][0] > nodes[i][0]:
            j += 1
        return j

    inside = {STRIP: set(), SIGN: set()}
    for i, (_, text) in enumerate(nodes):
        if text.startswith("CallExpr ") and i + 1 < len(nodes):
            callee_end = end(i + 1)
            for builtin, lines in inside.items():
                if any("'%s'" % builtin in nodes[k][1] for k in range(i + 1, callee_end)):
                    lines.update(range(callee_end, end(i)))
    found = {}
    for i, (_, text) in enumerate(nodes):
        match = (re.match(r"DeclRefExpr .*?(?:Function|Var) 0x\w+ '([^']+)'", text)
                 or re.match(r"MemberExpr .*(?:->|\.)(\w+) 0x", text))
        if match:
            counts = found.setdefault(match.group(1), [0, 0, 0])
            counts[0] += 1
            counts[1] += i in inside[STRIP]
            counts[2] += i in inside[SIGN]
    return found


def main():
    if len(sys.argv) < 2:
        sys.exit("usage: arm64e-elf-callbacks.py SDK [CLANG-ARGUMENT...]")
    sdk, extra = os.path.abspath(sys.argv[1]), sys.argv[2:]
    if not os.path.isdir(os.path.join(sdk, "usr/include")):
        skip("no SDK at " + sdk)
    for header in HOST_HEADERS:
        if not os.path.exists(os.path.join("/usr/include", header)):
            skip("no host header " + header)
    probe = ("#include <elfcalls.h>\n#if !__has_feature(ptrauth_calls) || !defined(ELFCALLS_STRIP)\n"
             "#error no arm64e or no ELFCALLS_STRIP\n#endif\n")
    try:
        result = subprocess.run([CLANG, "-fsyntax-only", "-target", "arm64e-apple-macos11", "-isysroot", sdk]
                                + extra + ["-x", "c", "-"], input=probe, capture_output=True, text=True)
    except FileNotFoundError:
        skip("no " + CLANG)
    if result.returncode:
        skip("clang cannot check arm64e against the SDK's elfcalls.h:\n" + result.stderr)

    failures = 0
    for source, function, stripped, signed in SITES:
        result = subprocess.run(command(sdk, extra, source)
                                + ["-Xclang", "-ast-dump", "-Xclang", "-ast-dump-filter=" + function,
                                   os.path.join(ROOT, source)], capture_output=True, text=True, errors="replace")
        if result.returncode:
            print("FAIL: %s does not compile:\n%s" % (source, result.stderr[:2000]))
            failures += 1
            continue
        found = signed_and_stripped(result.stdout)
        for name in stripped.split():
            count, inside, _ = found.get(name, (0, 0, 0))
            if not count or inside != count:
                print("FAIL: %s %s: %s is not stripped (%d of %d references)" % (source, function, name, inside, count))
                failures += 1
        for name in signed.split():
            if not found.get(name, (0, 0, 0))[2]:
                print("FAIL: %s %s: %s is not signed" % (source, function, name))
                failures += 1
    print("%s: %d failures" % ("FAIL" if failures else "PASS", failures))
    sys.exit(1 if failures else 0)


main()
