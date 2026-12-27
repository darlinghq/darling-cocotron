// Copyright (C) 2026 Darling contributors
#import <AppKit/NSImageRep.h>
#import <CoreSVG/CGSVGDocument.h>

// An SVG document. It has no pixel size and is drawn sharp at any size.
__attribute__((visibility("hidden")))
@interface NSSVGDocumentImageRep : NSImageRep {
    CGSVGDocumentRef _document;
    CGImageRef _raster; // of the last drawing, with as many pixels as that covered
}
@end
