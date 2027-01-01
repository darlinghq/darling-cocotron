#import "KTCoreTextInternal.h"
#import <CoreText/CTFrame.h>
#import <CoreText/CTParagraphStyle.h>

extern const CFStringRef KTFrameLinesKey;
extern const CFStringRef KTFrameOriginsKey;
extern const CFStringRef KTFramePathKey;
extern const CFStringRef KTFrameAttributesKey;
extern const CFStringRef KTFrameStringRangeKey;
extern const CFStringRef KTFrameVisibleRangeKey;

// The text a typesetter sets, and whether a line of it runs from right to left.
CFAttributedStringRef KTTypesetterString(CTTypesetterRef typesetter);
bool KTLineIsRightToLeft(CTLineRef line);

// A paragraph's layout settings. The attribute owns the tab array.
struct KTParagraphLayout {
    CFTypeRef attribute; // Borrowed for matching tab runs to the cached style.
    CTTextAlignment alignment;
    CTLineBreakMode breakMode;
    CGFloat firstIndent, headIndent, tailIndent;
    CGFloat heightMultiple, minHeight, maxHeight;
    CGFloat minSpacing, maxSpacing, spacingAdjustment;
    CGFloat paragraphSpacing, paragraphSpacingBefore;
    CGFloat tabInterval;
    CFArrayRef tabs;
};

__attribute__((visibility("hidden"))) void KTGetParagraphLayout(CFTypeRef attribute, KTParagraphLayout *style);
__attribute__((visibility("hidden"))) CTTextAlignment KTTextAlignmentFromNS(unsigned long alignment);
__attribute__((visibility("hidden"))) CTLineRef KTTypesetterCreateLine(CTTypesetterRef typesetter, CFRange range,
        double offset, const KTParagraphLayout *style);
__attribute__((visibility("hidden"))) CTLineRef KTTypesetterCreateFrameLine(CTTypesetterRef typesetter,
        CFIndex start, CFIndex end, double width, double offset, const KTParagraphLayout *style, CFIndex *count);
__attribute__((visibility("hidden"))) CTLineRef KTLineCopyWithMetrics(CTLineRef line,
        CGFloat ascent, CGFloat descent, CGFloat leading);
__attribute__((visibility("hidden"))) CTLineRef KTLineCreateTruncatedWithEllipsis(CTLineRef line,
        double width, CTLineTruncationType type);
