// CFLAGS: -framework AppKit
// The white space at the end of a wrapped line counts to the width of a measured string, as far as the width given has
// room for it. Passes on macOS 26 too.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>

static int failures;

static CGFloat width(NSString *string, CGFloat room, NSTextAlignment alignment) {
    NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
    [style setAlignment: alignment];
    NSDictionary *attributes = @{NSFontAttributeName: [NSFont fontWithName: @"Helvetica" size: 12],
                                 NSParagraphStyleAttributeName: style};
    return [string boundingRectWithSize: NSMakeSize(room, 1000) options: NSStringDrawingUsesLineFragmentOrigin
                             attributes: attributes].size.width;
}

static void expect(const char *what, CGFloat got, CGFloat wanted) {
    if (fabs(got - wanted) > 0.05) {
        failures++;
        printf("FAIL %s: %.2f instead of %.2f\n", what, got, wanted);
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        CGFloat words = width(@"word word", 0, NSLeftTextAlignment);
        CGFloat space = width(@"word ", 0, NSLeftTextAlignment) - width(@"word", 0, NSLeftTextAlignment);
        CGFloat room = words + 20;
        NSTextAlignment alignments[] = {NSLeftTextAlignment, NSRightTextAlignment, NSCenterTextAlignment};
        const char *names[] = {"left", "right", "centre"};

        // "mmmmm" goes to the second line, which is narrower than the first.
        for (int i = 0; i < 3; i++) {
            expect(names[i], width(@"word word mmmmm", room, alignments[i]), words + space);
            expect(names[i], width(@"word word   mmmmm", room, alignments[i]), words + 3 * space);
            expect(names[i], width(@"word word                    mmmmm", room, alignments[i]), room);
        }
        expect("no room for the space", width(@"word word mmmmm", words + 1, NSLeftTextAlignment), words + 1);
        expect("end of the text", width(@"word word   ", 300, NSLeftTextAlignment), words + 3 * space);
        expect("end of the text without room", width(@"word word        ", words + 4, NSLeftTextAlignment), words + 4);

        printf("%s\n", failures ? "FAIL" : "PASS");
        return failures != 0;
    }
}
