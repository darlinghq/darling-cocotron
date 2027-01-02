/* Copyright (c) 2011 Christopher J. W. Lloyd

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE. */
#import "NSSpellingViewController.h"
#import <AppKit/AKSpellEngines.h>
#import <AppKit/NSApplication.h>
#import <AppKit/NSButton.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSPopUpButton.h>
#import <AppKit/NSScrollView.h>
#import <AppKit/NSSpellChecker.h>
#import <AppKit/NSTableColumn.h>
#import <AppKit/NSTableView.h>
#import <AppKit/NSTextField.h>
#import <AppKit/NSWindow.h>

@implementation NSSpellingViewController

static NSButton *makeSpellingButton(NSRect frame, NSString *title, id target, SEL action) {
    NSButton *button = [[NSButton alloc] initWithFrame: frame];
    [button setTitle: title];
    [button setBezelStyle: NSRoundedBezelStyle];
    [button setAutoresizingMask: NSViewMinXMargin | NSViewMinYMargin];
    [button setTarget: target];
    [button setAction: action];
    return [button autorelease];
}

- (void) _detachControls {
    [_suggestionTable setDataSource: nil];
    [_suggestionTable setDelegate: nil];
    [_changeButton setTarget: nil];
    [_findNextButton setTarget: nil];
    [_ignoreButton setTarget: nil];
    [_learnButton setTarget: nil];
    [_guessButton setTarget: nil];
    _currentWord = nil;
    _spellingHint = nil;
    _suggestionTable = nil;
    _changeButton = nil;
    _findNextButton = nil;
    _ignoreButton = nil;
    _learnButton = nil;
    _guessButton = nil;
}

- (void) setView: (NSView *) view {
    if (_view != nil && view != _view)
        [self _detachControls];
    [super setView: view];
}

- (void) dealloc {
    [self _detachControls];
    [_misspelledWord release];
    [super dealloc];
}

- (void) loadView {
    NSBundle *bundle = [self nibBundle] != nil ? [self nibBundle] : [NSBundle mainBundle];
    if ([self nibName] != nil &&
        [bundle pathForResource: [self nibName] ofType: @"nib"] != nil) {
        [super loadView];
        return;
    }

    NSView *container = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 458, 216)];
    [container setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];

    NSTextField *wordField = [[NSTextField alloc] initWithFrame: NSMakeRect(20, 174, 270, 22)];
    [wordField setEditable: YES];
    [wordField setSelectable: YES];
    [wordField setBezeled: YES];
    [wordField setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
    [wordField setStringValue: _misspelledWord != nil ? _misspelledWord : @""];
    [container addSubview: wordField];

    NSTextField *hintField = [[NSTextField alloc] initWithFrame: NSMakeRect(17, 135, 276, 35)];
    [hintField setEditable: NO];
    [hintField setSelectable: NO];
    [hintField setBordered: NO];
    [hintField setBezeled: NO];
    [hintField setDrawsBackground: NO];
    [hintField setAutoresizingMask: NSViewWidthSizable | NSViewMinYMargin];
    [hintField setStringValue: @"This word was not found in the spelling dictionary."];
    [hintField setHidden: (_misspelledWord == nil || [_misspelledWord length] == 0)];
    [container addSubview: hintField];

    NSScrollView *scrollView = [[NSScrollView alloc] initWithFrame: NSMakeRect(20, 20, 270, 107)];
    [scrollView setHasVerticalScroller: YES];
    [scrollView setBorderType: NSBezelBorder];
    [scrollView setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];

    NSTableView *tableView = [[NSTableView alloc] initWithFrame: NSMakeRect(0, 0, 268, 105)];
    NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier: @"suggestions"];
    [column setWidth: 250];
    [column setEditable: NO];
    [tableView addTableColumn: column];
    [column release];
    [tableView setHeaderView: nil];
    [tableView setDataSource: (id<NSTableViewDataSource>) self];
    [tableView setDelegate: (id<NSTableViewDelegate>) self];
    [scrollView setDocumentView: tableView];
    [container addSubview: scrollView];

    NSButton *changeBtn = makeSpellingButton(NSMakeRect(303, 172, 140, 28), @"Change", self, @selector(change:));
    [container addSubview: changeBtn];
    NSButton *findNextBtn = makeSpellingButton(NSMakeRect(303, 145, 140, 28), @"Find Next", self, @selector(findNext:));
    [container addSubview: findNextBtn];
    NSButton *ignoreBtn = makeSpellingButton(NSMakeRect(303, 103, 140, 28), @"Ignore", self, @selector(ignore:));
    [container addSubview: ignoreBtn];
    NSButton *learnBtn = makeSpellingButton(NSMakeRect(303, 76, 140, 28), @"Learn", self, @selector(learn:));
    [container addSubview: learnBtn];
    NSButton *guessBtn = makeSpellingButton(NSMakeRect(303, 49, 140, 28), @"Guess", self, @selector(guess:));
    [container addSubview: guessBtn];

    [self setView: container];
    _currentWord = wordField;
    _spellingHint = hintField;
    _suggestionTable = tableView;
    _changeButton = changeBtn;
    _findNextButton = findNextBtn;
    _ignoreButton = ignoreBtn;
    _learnButton = learnBtn;
    _guessButton = guessBtn;

    [wordField release];
    [hintField release];
    [tableView release];
    [scrollView release];
    [container release];

    [self findNext: nil];
}

- (void) awakeFromNib {
    // Look for the first mis-spelled word
    [self findNext: nil];
}

- (NSString *) _currentLanguage {
    return [[NSLocale currentLocale] localeIdentifier];
}

- (id<AKSpellEngine>) currentSpellEngine {
    return [AKSpellEngines() firstObject];
}

- (NSString *) currentWord {
    return _misspelledWord;
}

- (NSArray *) currentGuesses {
    NSString *currentWord = [self currentWord];
    if (currentWord == nil || [currentWord length] == 0)
        return [NSArray array];
    NSString *currentLanguage = [self _currentLanguage];
    NSArray *currentGuesses =
            [[self currentSpellEngine] suggestGuessesForWord: currentWord
                                                  inLanguage: currentLanguage];

    return currentGuesses;
}

- (NSInteger) numberOfRowsInTableView: (NSTableView *) tableView {
    return [[self currentGuesses] count];
}

- tableView: (NSTableView *) tableView
        objectValueForTableColumn: (NSTableColumn *) tableColumn
                              row: (NSInteger) row
{
    return [[self currentGuesses] objectAtIndex: row];
}

- (BOOL) tableView: (NSTableView *) tableView shouldSelectRow: (NSInteger) row {
    NSString *selectedGuess = [[self currentGuesses] objectAtIndex: row];
    [_currentWord setStringValue: selectedGuess];
    [_spellingHint setHidden: YES];
    return YES;
}

- (void) reloadGuessesForCurrentWord {
    [_suggestionTable reloadData];
}

- (void) setWordFieldStringValue: (NSString *) string {
    if (_currentWord == nil)
        [self view];
    [_currentWord setStringValue: string != nil ? string : @""];
}

- (void) updateSpellingPanelWithMisspelledWord: (NSString *) word {
    [_misspelledWord autorelease];
    _misspelledWord = [word copy];
    [_currentWord setStringValue: _misspelledWord != nil ? _misspelledWord : @""];
    [_suggestionTable deselectAll: nil];
    [self reloadGuessesForCurrentWord];
    [_spellingHint setHidden: (_misspelledWord == nil || [_misspelledWord length] == 0)];
}

- (void) change: sender {
    [[[NSApp mainWindow] firstResponder]
            tryToPerform: @selector(changeSpelling:)
                    with: _currentWord];
    // And automatically move to the next word - this matches Cocoa Spelling
    // panel behaviour
    [[[NSApp mainWindow] firstResponder]
            tryToPerform: @selector(checkSpelling:)
                    with: [NSSpellChecker sharedSpellChecker]];
}

- (void) findNext: sender {
    [[[NSApp mainWindow] firstResponder]
            tryToPerform: @selector(checkSpelling:)
                    with: [NSSpellChecker sharedSpellChecker]];
}

- (void) ignore: sender {
    [[[NSApp mainWindow] firstResponder]
            tryToPerform: @selector(ignoreSpelling:)
                    with: _currentWord];
    // And automatically move to the next word - this matches Cocoa Spelling
    // panel behaviour
    [[[NSApp mainWindow] firstResponder]
            tryToPerform: @selector(checkSpelling:)
                    with: [NSSpellChecker sharedSpellChecker]];
}

- (void) learn: sender {
    [[NSSpellChecker sharedSpellChecker] learnWord: [_currentWord stringValue]];
    // And automatically move to the next word - this matches Cocoa Spelling
    // panel behaviour
    [[[NSApp mainWindow] firstResponder]
            tryToPerform: @selector(checkSpelling:)
                    with: [NSSpellChecker sharedSpellChecker]];
}

- (void) guess: sender {
    [self reloadGuessesForCurrentWord];
}

@end
