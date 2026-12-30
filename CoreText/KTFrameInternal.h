#import "KTCoreTextInternal.h"
#import <CoreText/CTFrame.h>

extern const CFStringRef KTFrameLinesKey;
extern const CFStringRef KTFrameOriginsKey;
extern const CFStringRef KTFramePathKey;
extern const CFStringRef KTFrameAttributesKey;
extern const CFStringRef KTFrameStringRangeKey;
extern const CFStringRef KTFrameVisibleRangeKey;

// The text a typesetter sets, and whether a line of it runs from right to left.
CFAttributedStringRef KTTypesetterString(CTTypesetterRef typesetter);
bool KTLineIsRightToLeft(CTLineRef line);
