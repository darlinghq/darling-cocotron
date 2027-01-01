// Copyright (C) 2026 Lubos Dolezel
//
// CGBitmapInfo is an option set in Swift, as in the macOS SDK (public CoreGraphics documentation): its members
// combine, and it is built from the raw value of a CGImageAlphaInfo.
import CoreGraphics

let info: CGBitmapInfo = [.byteOrder32Little,
                          CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)]
precondition(info.rawValue == 0x2002)
precondition(info.contains(.byteOrder32Little))
precondition(!info.contains(.floatComponents))
precondition(CGBitmapInfo.alphaInfoMask.rawValue == 0x1F)
precondition(CGBitmapInfo.floatInfoMask.rawValue == 0xF00)
precondition(CGBitmapInfo.byteOrderMask.rawValue == 0x7000)
precondition(CGBitmapInfo.byteOrder16Big.rawValue == 0x3000)
precondition(CGBitmapInfo.byteOrderDefault.rawValue == 0)
print("PASS CGBitmapInfo option set")
