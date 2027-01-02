// Tests NSSpellChecker methods:
// -closeSpellDocumentWithTag:, -setAccessoryView:/-accessoryView,
// -substitutionsPanelAccessoryViewController/-setSubstitutionsPanelAccessoryViewController:,
// -setWordFieldStringValue:, -userQuotesArrayForLanguage:, and -userReplacementsDictionary.
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

static int failures = 0;

static void check(int cond, const char *label) {
    if (cond) {
        printf("PASS: %s\n", label);
    } else {
        printf("FAIL: %s\n", label);
        failures++;
    }
}

static NSTextField *findFirstTextField(NSView *root) {
    if ([root isKindOfClass: [NSTextField class]] && [(NSTextField *) root isEditable])
        return (NSTextField *) root;
    for (NSView *sub in [root subviews]) {
        NSTextField *found = findFirstTextField(sub);
        if (found != nil)
            return found;
    }
    return nil;
}

static NSView *findSpellingContainer(NSView *content, NSView *accessory) {
    for (NSView *sub in [content subviews]) {
        if (sub != accessory)
            return sub;
    }
    return nil;
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSSpellChecker *sc = [NSSpellChecker sharedSpellChecker];

    // 1. closeSpellDocumentWithTag: (including tag reuse)
    NSInteger tag1 = [NSSpellChecker uniqueSpellDocumentTag];
    NSInteger tag2 = [NSSpellChecker uniqueSpellDocumentTag];
    [sc ignoreWord: @"flurb" inSpellDocumentWithTag: tag1];
    [sc ignoreWord: @"glorp" inSpellDocumentWithTag: tag2];
    check([[sc ignoredWordsInSpellDocumentWithTag: tag1] containsObject: @"flurb"],
          "tag1 keeps ignored word before close");
    [sc closeSpellDocumentWithTag: tag1];
    check([[sc ignoredWordsInSpellDocumentWithTag: tag1] count] == 0,
          "closeSpellDocumentWithTag clears ignored words for tag1");
    [sc ignoreWord: @"reused" inSpellDocumentWithTag: tag1];
    check([[sc ignoredWordsInSpellDocumentWithTag: tag1] count] == 1 &&
          [[sc ignoredWordsInSpellDocumentWithTag: tag1] containsObject: @"reused"],
          "closed tag can be reused cleanly");
    check([[sc ignoredWordsInSpellDocumentWithTag: tag2] containsObject: @"glorp"],
          "closeSpellDocumentWithTag does not affect tag2");
    [sc closeSpellDocumentWithTag: tag1];
    [sc closeSpellDocumentWithTag: tag2];
    [sc closeSpellDocumentWithTag: 999999];

    // 2. substitutionsPanelAccessoryViewController
    check([sc substitutionsPanelAccessoryViewController] == nil,
          "substitutionsPanelAccessoryViewController defaults to nil");
    NSViewController *subVC = [[NSViewController alloc] init];
    [sc setSubstitutionsPanelAccessoryViewController: subVC];
    check([sc substitutionsPanelAccessoryViewController] == subVC,
          "setSubstitutionsPanelAccessoryViewController stores controller");
    [subVC release];
    check([sc substitutionsPanelAccessoryViewController] != nil,
          "substitutionsPanelAccessoryViewController is retained");
    [sc setSubstitutionsPanelAccessoryViewController: nil];
    check([sc substitutionsPanelAccessoryViewController] == nil,
          "setSubstitutionsPanelAccessoryViewController clears to nil");

    // 3. userQuotesArrayForLanguage:
    NSArray *enQ = [sc userQuotesArrayForLanguage: @"en_US"];
    check(enQ != nil && [enQ count] == 4 &&
          [[enQ objectAtIndex: 0] isEqualToString: @"\u201C"] &&
          [[enQ objectAtIndex: 1] isEqualToString: @"\u201D"] &&
          [[enQ objectAtIndex: 2] isEqualToString: @"\u2018"] &&
          [[enQ objectAtIndex: 3] isEqualToString: @"\u2019"],
          "userQuotesArrayForLanguage en_US returns curly quotes");
    NSArray *deQ = [sc userQuotesArrayForLanguage: @"de-DE"];
    check(deQ != nil && [deQ count] == 4 &&
          [[deQ objectAtIndex: 0] isEqualToString: @"\u201E"] &&
          [[deQ objectAtIndex: 1] isEqualToString: @"\u201C"],
          "userQuotesArrayForLanguage de-DE returns German quotes");
    NSArray *deChQ = [sc userQuotesArrayForLanguage: @"de_CH"];
    check(deChQ != nil && [deChQ count] == 4 &&
          [[deChQ objectAtIndex: 0] isEqualToString: @"\u00AB"] &&
          [[deChQ objectAtIndex: 1] isEqualToString: @"\u00BB"],
          "userQuotesArrayForLanguage de_CH returns guillemets");
    NSArray *frQ = [sc userQuotesArrayForLanguage: @"fr_FR"];
    check(frQ != nil && [frQ count] == 4 &&
          [[frQ objectAtIndex: 0] isEqualToString: @"\u00AB"] &&
          [[frQ objectAtIndex: 1] isEqualToString: @"\u00BB"],
          "userQuotesArrayForLanguage fr_FR returns guillemets");
    NSArray *ruQ = [sc userQuotesArrayForLanguage: @"ru_RU"];
    check(ruQ != nil && [ruQ count] == 4 &&
          [[ruQ objectAtIndex: 0] isEqualToString: @"\u00AB"] &&
          [[ruQ objectAtIndex: 2] isEqualToString: @"\u201E"],
          "userQuotesArrayForLanguage ru_RU returns Russian quotes");
    NSArray *jaQ = [sc userQuotesArrayForLanguage: @"ja"];
    check(jaQ != nil && [jaQ count] == 4 &&
          [[jaQ objectAtIndex: 0] isEqualToString: @"\u300C"] &&
          [[jaQ objectAtIndex: 1] isEqualToString: @"\u300D"],
          "userQuotesArrayForLanguage ja returns corner brackets");
    NSArray *zhHantQ = [sc userQuotesArrayForLanguage: @"zh-Hant"];
    check(zhHantQ != nil && [zhHantQ count] == 4 &&
          [[zhHantQ objectAtIndex: 0] isEqualToString: @"\u300C"] &&
          [[zhHantQ objectAtIndex: 1] isEqualToString: @"\u300D"],
          "userQuotesArrayForLanguage zh-Hant returns corner brackets");
    NSArray *zhHansQ = [sc userQuotesArrayForLanguage: @"zh-Hans"];
    check(zhHansQ != nil && [zhHansQ count] == 4 &&
          [[zhHansQ objectAtIndex: 0] isEqualToString: @"\u201C"] &&
          [[zhHansQ objectAtIndex: 1] isEqualToString: @"\u201D"],
          "userQuotesArrayForLanguage zh-Hans returns curly quotes");
    NSArray *frpQ = [sc userQuotesArrayForLanguage: @"frp"];
    check(frpQ != nil && [frpQ count] == 4 &&
          [[frpQ objectAtIndex: 0] isEqualToString: @"\u201C"],
          "userQuotesArrayForLanguage frp does not false-match fr");
    NSArray *emptyQ = [sc userQuotesArrayForLanguage: @""];
    check(emptyQ != nil && [emptyQ count] == 4 &&
          [[emptyQ objectAtIndex: 0] isEqualToString: @"\u201C"],
          "userQuotesArrayForLanguage empty returns curly fallback");
    NSArray *nilQ = [sc userQuotesArrayForLanguage: nil];
    check(nilQ != nil && [nilQ count] == 4,
          "userQuotesArrayForLanguage nil returns 4-element fallback");

    // 4. userReplacementsDictionary
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    id saved = [[ud objectForKey: @"NSUserDictionaryReplacementItems"] retain];
    [ud removeObjectForKey: @"NSUserDictionaryReplacementItems"];
    NSDictionary *emptyRep = [sc userReplacementsDictionary];
    check(emptyRep != nil && [emptyRep count] == 0,
          "userReplacementsDictionary returns empty dict when unset");

    [ud setObject: @"not-an-array" forKey: @"NSUserDictionaryReplacementItems"];
    NSDictionary *badRootRep = [sc userReplacementsDictionary];
    check(badRootRep != nil && [badRootRep count] == 0,
          "userReplacementsDictionary handles non-array root safely");

    NSArray *entries = [NSArray arrayWithObjects:
        [NSDictionary dictionaryWithObjectsAndKeys:
            @"omw", @"replace", @"On my way!", @"with",
            [NSNumber numberWithBool: YES], @"on", nil],
        [NSDictionary dictionaryWithObjectsAndKeys:
            @"brb", @"replace", @"Be right back", @"with",
            [NSNumber numberWithBool: NO], @"on", nil],
        [NSDictionary dictionaryWithObjectsAndKeys:
            @"strOff", @"replace", @"Nope", @"with",
            @"0", @"on", nil],
        [NSDictionary dictionaryWithObjectsAndKeys:
            @"strOn", @"replace", @"Yep", @"with",
            @"1", @"on", nil],
        [NSDictionary dictionaryWithObjectsAndKeys:
            @"ty", @"replace", @"Thank you", @"with", nil],
        [NSDictionary dictionaryWithObjectsAndKeys:
            @"ty", @"replace", @"Thanks!", @"with", nil],
        [NSDictionary dictionaryWithObjectsAndKeys:
            @"nowith", @"replace", [NSNumber numberWithInt: 5], @"with", nil],
        [NSDictionary dictionaryWithObjectsAndKeys:
            @"", @"replace", @"ignored", @"with", nil],
        @"corrupt-entry",
        nil];
    [ud setObject: entries forKey: @"NSUserDictionaryReplacementItems"];
    NSDictionary *rep = [sc userReplacementsDictionary];
    check(rep != nil && [rep count] == 3 &&
          [[rep objectForKey: @"omw"] isEqualToString: @"On my way!"] &&
          [[rep objectForKey: @"strOn"] isEqualToString: @"Yep"] &&
          [[rep objectForKey: @"ty"] isEqualToString: @"Thanks!"] &&
          [rep objectForKey: @"brb"] == nil &&
          [rep objectForKey: @"strOff"] == nil &&
          [rep objectForKey: @"nowith"] == nil,
          "userReplacementsDictionary handles enabled, disabled, string on, dupes, and corrupt entries");
    if (saved != nil) {
        [ud setObject: saved forKey: @"NSUserDictionaryReplacementItems"];
        [saved release];
    } else {
        [ud removeObjectForKey: @"NSUserDictionaryReplacementItems"];
    }

    // 5. setWordFieldStringValue: before panel loads (exercises _currentWord == nil branch)
    [sc setWordFieldStringValue: @"preloaded"];

    // 6. setAccessoryView: before and after spellingPanel loads
    NSView *acc1 = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 200, 40)];
    NSView *acc2 = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 600, 25)];
    [sc setAccessoryView: acc1];
    check([sc accessoryView] == acc1, "setAccessoryView stores acc1 before panel loads");

    NSPanel *panel = [sc spellingPanel];
    check(panel != nil, "spellingPanel loads");
    NSTextField *field = findFirstTextField([panel contentView]);
    check(field != nil && [[field stringValue] isEqualToString: @"preloaded"],
          "setWordFieldStringValue before panel load sets text field");
    [sc setWordFieldStringValue: @"teh"];
    check(field != nil && [[field stringValue] isEqualToString: @"teh"],
          "setWordFieldStringValue sets panel text field");
    [sc setWordFieldStringValue: nil];
    check(field != nil && [[field stringValue] isEqualToString: @""],
          "setWordFieldStringValue nil clears panel text field");

    CGFloat baseH = NSHeight([panel frame]);
    NSView *container = findSpellingContainer([panel contentView], acc1);
    CGFloat origContainerH = container != nil ? NSHeight([container frame]) : 0.0;
    check([acc1 superview] == [panel contentView],
          "spellingPanel attaches pre-set acc1 on load");
    check(container != nil && NSMinY([container frame]) == 50.0 &&
          NSHeight([container frame]) == 216.0,
          "container shifted cleanly without autoresizing double-growth on load");

    // Externally resize acc1 before swapping to verify stored height is used
    [acc1 setFrameSize: NSMakeSize(200, 100)];
    [sc setAccessoryView: acc2];
    check([sc accessoryView] == acc2 && [acc1 superview] == nil &&
          [acc2 superview] == [panel contentView],
          "setAccessoryView swaps pre-set acc1 for acc2");
    check(NSHeight([panel frame]) == baseH - 15.0,
          "setAccessoryView uses recorded acc1 height (40) when swapping to acc2 (25)");
    check(NSWidth([[panel contentView] bounds]) >= 600.0 &&
          [panel minSize].width >= 600.0,
          "setAccessoryView widens panel and minSize for wider accessory view");
    check(container != nil && NSMinY([container frame]) == 35.0 &&
          NSHeight([container frame]) == origContainerH,
          "container keeps height and shifts cleanly to y=35 for acc2 (25)");

    [sc setAccessoryView: nil];
    check([sc accessoryView] == nil && [acc2 superview] == nil &&
          NSHeight([panel frame]) == baseH - 40.0,
          "setAccessoryView nil removes accessory view and restores base height");
    check(container != nil && NSMinY([container frame]) == 10.0 &&
          NSHeight([container frame]) == origContainerH,
          "container returns cleanly to y=10 with original height");

    [acc1 release];
    [acc2 release];
    [pool drain];

    if (failures > 0) {
        printf("TOTAL FAILURES: %d\n", failures);
        return 1;
    }
    printf("ALL PASSED\n");
    return 0;
}
