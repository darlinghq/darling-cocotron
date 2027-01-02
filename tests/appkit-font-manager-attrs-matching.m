// Link with AppKit and Foundation. Run with no arguments.
#import <AppKit/AppKit.h>
#include <stdio.h>

static int g_failures = 0;

static void check(BOOL cond, const char *msg) {
    if (!cond) {
        fprintf(stderr, "FAIL: %s\n", msg);
        g_failures++;
    } else {
        printf("PASS: %s\n", msg);
    }
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSFontManager *fm = [NSFontManager sharedFontManager];

    // 1. availableFontNamesMatchingFontDescriptor:
    NSArray *nilNames = [fm availableFontNamesMatchingFontDescriptor: nil];
    check(nilNames != nil && [nilNames count] == 0,
          "availableFontNamesMatchingFontDescriptor:nil returns empty array");

    NSFont *sysFont = [NSFont systemFontOfSize: 13.0];
    check(sysFont != nil, "systemFontOfSize: returns non-nil");
    NSFontDescriptor *desc = [NSFontDescriptor fontDescriptorWithName: [sysFont fontName] size: 13.0];
    NSArray *matched = [fm availableFontNamesMatchingFontDescriptor: desc];
    check(matched != nil && [matched count] >= 1,
          "availableFontNamesMatchingFontDescriptor: returns at least one matching font name");
    if ([matched count] >= 1) {
        check([[matched objectAtIndex: 0] isKindOfClass: [NSString class]],
              "matched entries are NSString font names");
    }

    NSFontDescriptor *missing = [NSFontDescriptor fontDescriptorWithName: @"DarlingNonexistentFontXYZ999" size: 12.0];
    NSArray *noMatch = [fm availableFontNamesMatchingFontDescriptor: missing];
    check(noMatch != nil && [noMatch count] == 0,
          "availableFontNamesMatchingFontDescriptor: returns empty array for nonexistent font");

    // Family descriptor returns unique font names
    NSString *fam = [sysFont familyName];
    if ([fam length] > 0) {
        NSFontDescriptor *famDesc = [NSFontDescriptor fontDescriptorWithFontAttributes:
                [NSDictionary dictionaryWithObject: fam forKey: NSFontFamilyAttribute]];
        NSArray *famMatches = [fm availableFontNamesMatchingFontDescriptor: famDesc];
        NSSet *uniqueSet = [NSSet setWithArray: famMatches];
        check(famMatches != nil && [famMatches count] >= 1,
              "availableFontNamesMatchingFontDescriptor: matches family descriptor");
        check([uniqueSet count] == [famMatches count],
              "availableFontNamesMatchingFontDescriptor: returns unique names without duplicates");
    }

    // 2. convertAttributes:
    check([fm convertAttributes: nil] == nil, "convertAttributes:nil returns nil");

    NSDictionary *orig = [NSDictionary dictionaryWithObjectsAndKeys:
            sysFont, NSFontAttributeName,
            [NSColor redColor], NSForegroundColorAttributeName,
            nil];
    NSDictionary *conv = [fm convertAttributes: orig];
    check(conv != nil, "convertAttributes: returns non-nil dictionary");
    check([conv objectForKey: NSForegroundColorAttributeName] == [NSColor redColor],
          "convertAttributes: preserves non-font attributes");
    check([conv objectForKey: NSFontAttributeName] != nil,
          "convertAttributes: preserves/converts NSFontAttributeName");

    // Trigger a font size increase action and verify convertAttributes: converts the font
    NSMenuItem *biggerItem = [[NSMenuItem alloc] initWithTitle: @"Bigger" action: NULL keyEquivalent: @""];
    [biggerItem setTag: NSSizeUpFontAction];
    [fm setTarget: nil];
    [fm modifyFont: biggerItem];
    [biggerItem release];

    NSDictionary *biggerAttrs = [fm convertAttributes: orig];
    NSFont *biggerFont = [biggerAttrs objectForKey: NSFontAttributeName];
    check(biggerFont != nil && [biggerFont pointSize] > [sysFont pointSize],
          "convertAttributes: applies current font action (NSSizeUpFontAction) to NSFontAttributeName");
    check([biggerAttrs objectForKey: NSForegroundColorAttributeName] == [NSColor redColor],
          "convertAttributes: keeps other attributes intact after font conversion");

    // Non-font-only dictionary and non-NSFont value under NSFontAttributeName must not crash
    NSDictionary *colorOnly = [NSDictionary dictionaryWithObject: [NSColor blueColor]
                                                          forKey: NSForegroundColorAttributeName];
    NSDictionary *convColorOnly = [fm convertAttributes: colorOnly];
    check([convColorOnly objectForKey: NSForegroundColorAttributeName] == [NSColor blueColor] &&
          [convColorOnly objectForKey: NSFontAttributeName] == nil,
          "convertAttributes: preserves dictionary with no NSFontAttributeName");

    NSDictionary *badFontAttrs = [NSDictionary dictionaryWithObjectsAndKeys:
            @"not-a-font", NSFontAttributeName,
            [NSColor greenColor], NSForegroundColorAttributeName,
            nil];
    NSDictionary *convBadFont = [fm convertAttributes: badFontAttrs];
    check([[convBadFont objectForKey: NSFontAttributeName] isEqual: @"not-a-font"] &&
          [convBadFont objectForKey: NSForegroundColorAttributeName] == [NSColor greenColor],
          "convertAttributes: safely ignores non-NSFont NSFontAttributeName without crashing");

    [pool drain];
    if (g_failures == 0) {
        puts("ALL PASSED");
        return 0;
    }
    fprintf(stderr, "TOTAL FAILURES: %d\n", g_failures);
    return 1;
}
