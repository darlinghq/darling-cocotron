/*
Guest test: NSFontManager -isEnabled / -setEnabled: (public API). -isEnabled raised "unimplemented" and -setEnabled: did not exist; a
note app's font manager subclass calls -setEnabled: when its text view becomes first responder, which aborted the focus change.

A disabled font manager invalidates its menu items in -validateMenuItem: (GUESS: the documentation says only that enabled controls the
font panel and the font menu).

Deletion probe: remove -setEnabled: and the run stops with an unrecognized selector; make -isEnabled unimplemented again and it raises;
remove the check in -validateMenuItem: and the validation check fails.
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
    NSFontManager *manager = [[[SubFontManager alloc] init] autorelease];
    expect([manager isEnabled], "a font manager is enabled by default");
    [manager setEnabled:NO];
    expect(![manager isEnabled], "setEnabled:NO is kept");
    [manager setEnabled:YES];
    expect([manager isEnabled], "setEnabled:YES is kept");
    NSMenuItem *item = [[[NSMenuItem alloc] initWithTitle:@"Bold" action:NULL keyEquivalent:@""] autorelease];
    [manager setEnabled:NO];
    expect(![manager validateMenuItem:item], "a disabled font manager invalidates a menu item");
    NSMenuItem *trait = [[[NSMenuItem alloc] initWithTitle:@"Bold" action:@selector(addFontTrait:) keyEquivalent:@""] autorelease];
    [trait setTag:NSBoldFontMask];
    expect(![manager validateMenuItem:trait], "and a trait item, whatever the font can take");
    [manager setEnabled:YES];
    expect([manager validateMenuItem:item], "an enabled one does not");
    NSFontManager *other = [[[SubFontManager alloc] init] autorelease];
    [manager setEnabled:NO];
    expect([other isEnabled], "the flag belongs to one font manager");
    fprintf(stderr, "RESULT failures=%d\n", failures);
    [pool drain];
    return failures ? 1 : 0;
}
