#import "CTRunDelegateTypes.h"
#import <CoreText/CTLine.h>
#import <CoreText/CTRun.h>
#import <CoreText/CTTypesetter.h>
#import <CoreText/CoreText.h>
#import <CoreText/KTFont.h>
#import <Foundation/Foundation.h>

// The CoreText font behind a font attribute, which AppKit fills with an NSFont.
KTFont *KTFontFromFont(id font);

@interface KTFont (Drawing)
- (CGFontRef) _graphicsFont;
@end

// Glyphs of a line that have the same attributes; one for each UTF-16 unit.
@interface KTRun : NSObject {
@public
    NSDictionary *_attributes;
    KTFont *_font;
    CFRange _range;
    CGGlyph *_glyphs;
    CGSize *_advances;
    CGPoint *_positions; // from the start of the line
    CFIndex *_indices;
    CGFloat _ascent, _descent, _leading, _width;
}
- (void) drawRange: (CFRange) range inContext: (CGContextRef) context;
@end

@interface KTLine : NSObject {
@public
    NSAttributedString *_string;
    CFRange _range;
    NSMutableArray *_runs;
    CGFloat _ascent, _descent, _leading, _width;
}
- (id) initWithAttributedString: (NSAttributedString *) string
                          range: (CFRange) range
                         offset: (CGFloat) offset;
- (void) drawInContext: (CGContextRef) context;
- (CGFloat) offsetForStringIndex: (CFIndex) index;
- (CFIndex) stringIndexForOffset: (CGFloat) offset;
- (CGFloat) trailingWhitespaceWidth;
@end

@interface KTTypesetter : NSObject {
@public
    KTLine *_line; // the whole string on one line, to measure it
}
- (id) initWithAttributedString: (NSAttributedString *) string;
- (CFIndex) lineBreakFromIndex: (CFIndex) start
                         width: (double) width
                  breakingWord: (BOOL) breakWord;
@end
