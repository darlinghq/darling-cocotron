#import <Foundation/NSObject.h>
#import <Foundation/NSRange.h>

@class NSString;

// The find panel's Next/Previous: case-insensitive search for the string on NSFindPboard, starting after (before) `current` and
// wrapping once. Selects nothing itself: returns YES and the match in *found, or beeps and returns NO. Shared by NSTextView and
// NSTextFinder.
BOOL _NSFindPanelSearch(NSString *text, NSRange current, BOOL backwards, NSRange *found);

// NSTextView's find panel. The target is an NSTextView or an NSTextFinder: anything answering -string, -selectedRange and
// -performFindPanelAction: (not retained).
@interface _NSFindPanelController : NSObject
+ (void) showFindPanelForTarget: (id) target;
+ (void) hideFindPanelForTarget: (id) target; // only if the panel targets it
+ (void) forgetTarget: (id) target; // for a target going away
+ (void) findNext: (id) sender;
+ (void) findPrevious: (id) sender;
@end
