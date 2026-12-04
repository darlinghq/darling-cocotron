/*
Guest test: NSFontManager -isEnabled / -setEnabled: (public API). -isEnabled raised "unimplemented" and -setEnabled: did not exist; a
note app's font manager subclass calls -setEnabled: when its text view becomes first responder, which aborted the focus change.

The flag only stores a value: -validateMenuItem: gives the same answer for a disabled font manager as for an enabled one (observed on
macOS 26.7.3 and Mac OS X 10.14.4). The font manager of the test is made the documented way, with +setFontManagerFactory:.

Deletion probe: remove -setEnabled: and the run stops with an unrecognized selector; make -isEnabled unimplemented again and it raises.
*/
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;
static void expect(BOOL pass, const char *name) {
    fprintf(stderr, "%s %s\n", pass ? "PASS" : "FAIL", name);
    if (!pass) failures++;
}

@interface SubFontManager : NSFontManager @end
@implementation SubFontManager @end

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    [NSFontManager setFontManagerFactory:[SubFontManager class]];
    NSFontManager *manager = [NSFontManager sharedFontManager];
    expect([manager isKindOfClass:[SubFontManager class]], "the shared font manager is made by the factory");
    expect([manager isEnabled], "a font manager is enabled by default");
    [manager setEnabled:NO];
    expect(![manager isEnabled], "setEnabled:NO is kept");
    [manager setEnabled:YES];
    expect([manager isEnabled], "setEnabled:YES is kept");
    NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle:@"Bold" action:NULL keyEquivalent:@""] autorelease];
    NSMenuItem *trait = [[[NSMenuItem alloc] initWithTitle:@"Bold" action:@selector(addFontTrait:) keyEquivalent:@""] autorelease];
    [trait setTag:NSBoldFontMask];
    BOOL itemEnabled = [manager validateMenuItem:item], traitEnabled = [manager validateMenuItem:trait];
    [manager setEnabled:NO];
    expect([manager validateMenuItem:item] == itemEnabled, "a disabled font manager validates an item as an enabled one does");
    expect([manager validateMenuItem:trait] == traitEnabled, "and a trait item");
    [manager setEnabled:YES];
    fprintf(stderr, "RESULT failures=%d\n", failures);
    [pool drain];
    return failures ? 1 : 0;
}
