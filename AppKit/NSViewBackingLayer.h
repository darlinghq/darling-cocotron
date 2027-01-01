#import <QuartzCore/CALayer.h>

@interface NSViewBackingLayer : CALayer {
    BOOL _showsViewDrawing;
}

- (id) context;

// The contents are what the view drew (-_setViewDrawing:), not ones set by anyone else with -setContents:.
- (BOOL) _showsViewDrawing;
- (void) _setViewDrawing: (id) image;

@end
