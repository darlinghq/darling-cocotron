/*
Guest test: binding keys written through KVC under their public names. Bindings call -setValue:forKey:; the guest's Foundation (Darling's)
does not search underscore-prefixed accessors, so contentArray/contentSet on NSArrayController, contentArray on NSTreeController and
selectedIndexPaths on NSOutlineView raised NSUnknownKeyException ("not key value coding-compliant") and the controller got no content.

Deletion probe: remove one accessor and both its respondsToSelector check and its KVC check report FAIL (the KVC calls are caught, so
a missing accessor is a FAIL, not an abort).
Deallocating an NSTreeController that has content crashes at process teardown (an existing bug, not this test's subject): the test ends
with _exit after reporting.
*/
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
static void expect(BOOL pass, const char *name) {
    fprintf(stderr, "%s %s\n", pass ? "PASS" : "FAIL", name);
    if (!pass) failures++;
}

int main(void) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    NSArrayController *array = [[[NSArrayController alloc] initWithContent:nil] autorelease];
    expect([array respondsToSelector:@selector(contentSet)] && [array respondsToSelector:@selector(setContentSet:)],
           "NSArrayController has contentSet and setContentSet:");
    expect([array respondsToSelector:@selector(contentArray)] && [array respondsToSelector:@selector(setContentArray:)],
           "NSArrayController has contentArray and setContentArray:");
    NSSet *items = [NSSet setWithObjects:@"a", @"b", @"c", nil];
    BOOL threw = NO;
    @try { [array setValue:items forKey:@"contentSet"]; } @catch (NSException *e) { threw = YES; }
    expect(!threw && [[array arrangedObjects] count] == 3, "writing contentSet through KVC gives the controller its content");
    id read = nil; @try { read = [array valueForKey:@"contentSet"]; } @catch (NSException *e) {}
    expect([read isEqualToSet:items], "contentSet reads back");
    threw = NO;
    @try { [array setValue:[NSArray arrayWithObjects:@"x", @"y", nil] forKey:@"contentArray"]; } @catch (NSException *e) { threw = YES; }
    expect(!threw && [[array arrangedObjects] count] == 2, "writing contentArray through KVC replaces the content");
    read = nil; @try { read = [array valueForKey:@"contentArray"]; } @catch (NSException *e) {}
    expect([read count] == 2, "contentArray reads back through KVC");

    NSTreeController *tree = [[[NSTreeController alloc] initWithContent:nil] autorelease];
    expect([tree respondsToSelector:@selector(contentArray)] && [tree respondsToSelector:@selector(setContentArray:)],
           "NSTreeController has contentArray and setContentArray:");
    threw = NO;
    @try { [tree setValue:[NSArray arrayWithObject:@"root"] forKey:@"contentArray"]; } @catch (NSException *e) { threw = YES; }
    read = nil; @try { read = [tree valueForKey:@"contentArray"]; } @catch (NSException *e) {}
    expect(!threw && [read count] == 1, "writing contentArray through KVC gives a tree controller its content");

    NSOutlineView *outline = [[[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)] autorelease];
    expect([outline respondsToSelector:@selector(selectedIndexPaths)] && [outline respondsToSelector:@selector(setSelectedIndexPaths:)],
           "NSOutlineView has selectedIndexPaths and setSelectedIndexPaths:");
    threw = NO;
    @try { [outline setValue:[NSArray array] forKey:@"selectedIndexPaths"]; } @catch (NSException *e) { threw = YES; }
    expect(!threw, "writing selectedIndexPaths through KVC does not raise");
    read = @"unset"; @try { read = [outline valueForKey:@"selectedIndexPaths"]; } @catch (NSException *e) { read = nil; }
    expect(read != nil && [read count] == 0, "no rows selected: no index paths");

    fprintf(stderr, "RESULT failures=%d\n", failures);
    _exit(failures ? 1 : 0); // not [pool drain]: see the header
}
