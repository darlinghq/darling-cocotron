#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures = 0;

static void reportCheck(const char *label, BOOL ok)
{
    printf("%s: %s\n", ok ? "PASS" : "FAIL", label);
    if (!ok)
        failures++;
}

@interface DeallocTracker : NSObject {
    BOOL *_flag;
}
- (instancetype)initWithFlag:(BOOL *)flag;
@end

@implementation DeallocTracker
- (instancetype)initWithFlag:(BOOL *)flag
{
    self = [super init];
    if (self != nil)
        _flag = flag;
    return self;
}

- (void)dealloc
{
    if (_flag != NULL)
        *_flag = YES;
    [super dealloc];
}
@end

int main(void)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];

    reportCheck("NSTableViewRowAction responds to rowActionWithStyle:title:handler:",
          [NSTableViewRowAction respondsToSelector:@selector(rowActionWithStyle:title:handler:)]);

    // Bare alloc/init/dealloc without setting properties exercises unallocated NS_EXTRA guards.
    NSTableViewRowAction *bare = [[NSTableViewRowAction alloc] init];
    reportCheck("bare init defaults style to regular", [bare style] == NSTableViewRowActionStyleRegular);
    reportCheck("bare init defaults title/backgroundColor/image to nil",
          [bare title] == nil && [bare backgroundColor] == nil && [bare image] == nil);
    NSTableViewRowAction *bareCopy = [bare copy];
    reportCheck("bare copy succeeds", bareCopy != nil && [bareCopy title] == nil);
    [bareCopy release];
    [bare release];

    NSMutableString *mutableTitle = [NSMutableString stringWithString:@"Archive"];
    NSTableViewRowAction *regular = [NSTableViewRowAction
        rowActionWithStyle:NSTableViewRowActionStyleRegular
                     title:mutableTitle
                   handler:^(NSTableViewRowAction *action, NSInteger row) {
                       (void)action;
                       (void)row;
                   }];
    [mutableTitle setString:@"Mutated"];

    reportCheck("regular action is non-nil", regular != nil);
    reportCheck("regular action style is NSTableViewRowActionStyleRegular",
          [regular style] == NSTableViewRowActionStyleRegular);
    reportCheck("title is copied on creation",
          [[regular title] isEqualToString:@"Archive"]);
    reportCheck("regular default backgroundColor is the system blue (macOS 10.14.4 and 26.7.3)",
          [[regular backgroundColor] isEqual:[NSColor systemBlueColor]]);
    reportCheck("default image is nil", [regular image] == nil);

    NSMutableString *nextTitle = [NSMutableString stringWithString:@"Pin"];
    [regular setTitle:nextTitle];
    [nextTitle setString:@"Changed"];
    reportCheck("setTitle: copies string", [[regular title] isEqualToString:@"Pin"]);

    NSColor *regularDefault = [[[regular backgroundColor] retain] autorelease];
    [regular setBackgroundColor:[NSColor blueColor]];
    reportCheck("setBackgroundColor: updates color",
          [[regular backgroundColor] isEqual:[NSColor blueColor]]);
    [regular setBackgroundColor:nil];
    reportCheck("setBackgroundColor:nil resets to regular default",
          [[regular backgroundColor] isEqual:regularDefault]);

    NSImage *img = [[NSImage alloc] initWithSize:NSMakeSize(16, 16)];
    [regular setImage:img];
    reportCheck("setImage: retains image", [regular image] == img);

    NSTableViewRowAction *destructive = [NSTableViewRowAction
        rowActionWithStyle:NSTableViewRowActionStyleDestructive
                     title:@"Delete"
                   handler:nil];
    reportCheck("destructive action with nil handler succeeds", destructive != nil);
    reportCheck("destructive action style is NSTableViewRowActionStyleDestructive",
          [destructive style] == NSTableViewRowActionStyleDestructive);
    NSColor *destructiveDefault = [[[destructive backgroundColor] retain] autorelease];
    reportCheck("destructive default backgroundColor is the system red",
          [destructiveDefault isEqual:[NSColor systemRedColor]]);
    [destructive setBackgroundColor:[NSColor greenColor]];
    [destructive setBackgroundColor:nil];
    reportCheck("setBackgroundColor:nil resets destructive action to destructive default",
          [[destructive backgroundColor] isEqual:destructiveDefault]);

    reportCheck("conforms to NSCopying",
          [NSTableViewRowAction conformsToProtocol:@protocol(NSCopying)]);
    NSTableViewRowAction *copied = [regular copy];
    reportCheck("copy produces distinct instance with matching style, title and color",
          copied != nil && copied != regular &&
          [copied style] == [regular style] &&
          [[copied title] isEqualToString:[regular title]] &&
          [[copied backgroundColor] isEqual:[regular backgroundColor]]);
    // macOS 10.14.4 and 26.7.3 do not carry the image over to a copy.
    reportCheck("copy has no image", [copied image] == nil);
    [copied setTitle:@"CopyOnly"];
    [copied setBackgroundColor:[NSColor yellowColor]];
    reportCheck("mutating copy does not affect original",
          [[regular title] isEqualToString:@"Pin"] &&
          [[regular backgroundColor] isEqual:regularDefault]);
    [copied release];

    [regular setImage:nil];
    reportCheck("setImage:nil clears image", [regular image] == nil);
    [img release];

    [regular setTitle:@""];
    reportCheck("setTitle: empty string works", [[regular title] isEqualToString:@""]);
    [regular setTitle:nil];
    reportCheck("setTitle:nil clears title", [regular title] == nil);

    // Capturing stack block copies tracker on creation and releases it on dealloc.
    BOOL trackerDeallocated = NO;
    NSAutoreleasePool *innerPool = [[NSAutoreleasePool alloc] init];
    DeallocTracker *tracker = [[DeallocTracker alloc] initWithFlag:&trackerDeallocated];
    NSTableViewRowAction *captured = [NSTableViewRowAction
        rowActionWithStyle:NSTableViewRowActionStyleRegular
                     title:@"Captured"
                   handler:^(NSTableViewRowAction *action, NSInteger row) {
                       (void)action;
                       (void)row;
                       [tracker self];
                   }];
    (void)captured;
    [tracker release];
    reportCheck("captured object stays alive while action is alive", !trackerDeallocated);
    [innerPool drain];
    reportCheck("captured object is released when action deallocates", trackerDeallocated);

    [pool drain];
    return failures == 0 ? 0 : 1;
}
