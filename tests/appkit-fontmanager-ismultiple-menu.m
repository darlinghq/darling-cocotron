// Copyright (C) 2026 Darling Contributors
//
// Verify -[NSFontManager setSelectedFont:isMultiple:] menu configuration:
// - isMultiple:YES with a bold/italic font keeps (or restores) the Bold
//   (NSBoldFontMask) and Italic (NSItalicFontMask) items, as macOS 10.14.4 and
//   26.7.3 do for every selection (they never turn the items into Unbold and
//   Unitalic; the flip for a single selection is Cocotron's own and is not
//   asserted here).
//
// Provenance: rung 3 (Apple NSFontManager documentation) and macOS 26.1.0 probe
// (mixed bold+plain selection sets isMultiple=1, selected=Helvetica-Bold,
// boldItem title=Bold, tag=2).

#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures = 0;

static void expect(BOOL pass, const char *name) {
    fprintf(stderr, "%s %s\n", pass ? "PASS" : "FAIL", name);
    if (!pass)
        failures++;
}

static NSFont *findFontWithExactTraits(NSFontManager *fm,
                                       NSFont *preferred,
                                       NSFontTraitMask desired) {
    NSFontTraitMask both = NSBoldFontMask | NSItalicFontMask;
    if (preferred != nil && ([fm traitsOfFont: preferred] & both) == desired)
        return preferred;

    NSArray *names = [fm availableFontNamesWithTraits: desired];
    NSUInteger i, count = [names count];
    for (i = 0; i < count; i++) {
        NSFont *candidate = [NSFont fontWithName: [names objectAtIndex: i] size: 13];
        if (candidate != nil && ([fm traitsOfFont: candidate] & both) == desired)
            return candidate;
    }
    return nil;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    NSFontManager *fm = [NSFontManager sharedFontManager];

    NSMenu *mainMenu = [[[NSMenu alloc] initWithTitle: @"MainMenu"] autorelease];
    NSMenuItem *formatItem = [[[NSMenuItem alloc] initWithTitle: @"Format"
                                                         action: NULL
                                                  keyEquivalent: @""] autorelease];
    NSMenu *formatMenu = [[[NSMenu alloc] initWithTitle: @"Format"] autorelease];
    [formatItem setSubmenu: formatMenu];
    [mainMenu addItem: formatItem];

    NSMenuItem *boldItem = [[[NSMenuItem alloc] initWithTitle: @"Bold"
                                                       action: @selector(addFontTrait:)
                                                keyEquivalent: @"b"] autorelease];
    [boldItem setTarget: fm];
    [boldItem setTag: NSBoldFontMask];
    [formatMenu addItem: boldItem];

    NSMenuItem *italicItem = [[[NSMenuItem alloc] initWithTitle: @"Italic"
                                                         action: @selector(addFontTrait:)
                                                  keyEquivalent: @"i"] autorelease];
    [italicItem setTarget: fm];
    [italicItem setTag: NSItalicFontMask];
    [formatMenu addItem: italicItem];

    [NSApp setMainMenu: mainMenu];

    NSFont *plainFont = [NSFont systemFontOfSize: 13];
    NSFont *boldFont = findFontWithExactTraits(fm,
                                               [NSFont boldSystemFontOfSize: 13],
                                               NSBoldFontMask);
    NSFont *italicFont = findFontWithExactTraits(fm,
                                                 [fm convertFont: plainFont toHaveTrait: NSItalicFontMask],
                                                 NSItalicFontMask);

    expect(plainFont != nil &&
           ([fm traitsOfFont: plainFont] & (NSBoldFontMask | NSItalicFontMask)) == 0,
           "plainFont has neither bold nor italic trait");
    expect(boldFont != nil &&
           ([fm traitsOfFont: boldFont] & (NSBoldFontMask | NSItalicFontMask)) == NSBoldFontMask,
           "boldFont has only NSBoldFontMask");
    expect(italicFont != nil &&
           ([fm traitsOfFont: italicFont] & (NSBoldFontMask | NSItalicFontMask)) == NSItalicFontMask,
           "italicFont has only NSItalicFontMask");

    // Mixed selection starting from already-Bold / already-Italic items.
    [fm setSelectedFont: boldFont isMultiple: YES];
    expect([boldItem tag] == NSBoldFontMask && [[boldItem title] isEqualToString: @"Bold"],
           "isMultiple:YES bold keeps already-Bold item on Bold/NSBoldFontMask");
    expect([italicItem tag] == NSItalicFontMask && [[italicItem title] isEqualToString: @"Italic"],
           "isMultiple:YES bold keeps italic item on Italic/NSItalicFontMask");

    [fm setSelectedFont: italicFont isMultiple: YES];
    expect([italicItem tag] == NSItalicFontMask && [[italicItem title] isEqualToString: @"Italic"],
           "isMultiple:YES italic keeps already-Italic item on Italic/NSItalicFontMask");
    expect([boldItem tag] == NSBoldFontMask && [[boldItem title] isEqualToString: @"Bold"],
           "isMultiple:YES italic keeps bold item on Bold/NSBoldFontMask");

    // Single bold selection flips Bold->Unbold, then mixed selection restores Bold.
    [fm setSelectedFont: boldFont isMultiple: NO];
    expect([italicItem tag] == NSItalicFontMask,
           "isMultiple:NO bold keeps italic tag NSItalicFontMask");

    [fm setSelectedFont: boldFont isMultiple: YES];
    expect([boldItem tag] == NSBoldFontMask,
           "isMultiple:YES bold restores tag NSBoldFontMask");
    expect([[boldItem title] isEqualToString: @"Bold"],
           "isMultiple:YES bold restores title Bold");
    expect([italicItem tag] == NSItalicFontMask,
           "isMultiple:YES bold keeps italic tag NSItalicFontMask");

    // Single italic selection flips Italic->Unitalic, then mixed selection restores Italic.
    [fm setSelectedFont: italicFont isMultiple: NO];
    expect([boldItem tag] == NSBoldFontMask,
           "isMultiple:NO italic keeps bold tag NSBoldFontMask");

    [fm setSelectedFont: italicFont isMultiple: YES];
    expect([italicItem tag] == NSItalicFontMask,
           "isMultiple:YES italic restores tag NSItalicFontMask");
    expect([[italicItem title] isEqualToString: @"Italic"],
           "isMultiple:YES italic restores title Italic");
    expect([boldItem tag] == NSBoldFontMask,
           "isMultiple:YES italic keeps bold tag NSBoldFontMask");

    // Plain font with isMultiple:NO restores Unbold->Bold and Unitalic->Italic.
    [fm setSelectedFont: boldFont isMultiple: NO];
    [fm setSelectedFont: plainFont isMultiple: NO];
    expect([boldItem tag] == NSBoldFontMask && [[boldItem title] isEqualToString: @"Bold"],
           "isMultiple:NO plain restores Unbold to Bold/NSBoldFontMask");

    [fm setSelectedFont: italicFont isMultiple: NO];
    [fm setSelectedFont: plainFont isMultiple: NO];
    expect([italicItem tag] == NSItalicFontMask && [[italicItem title] isEqualToString: @"Italic"],
           "isMultiple:NO plain restores Unitalic to Italic/NSItalicFontMask");

    fprintf(stderr, "RESULT failures=%d\n", failures);
    [pool release];
    return failures ? 1 : 0;
}
