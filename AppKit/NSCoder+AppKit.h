#import <AppKit/NSColor.h>
#import <Foundation/NSCoder.h>

@interface NSCoder (AppKit)
- (NSColor *) decodeNXColor;
- (unsigned char) _decodeByte;
@end
