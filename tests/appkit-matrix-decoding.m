// Copyright (C) 2026 Lubos Dolezel
//
// The options, states and selection of a matrix from a keyed archive, as in a nib
// (https://developer.apple.com/documentation/appkit/nsmatrix). Observed on macOS 26.7.3. Prints PASS.
// Build: clang -framework AppKit appkit-matrix-decoding.m (no ARC)
#import <AppKit/AppKit.h>
#include <stdio.h>
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

// Both archived on macOS 26.7.3 by a program of ours, with four button cells.
// Highlight mode, can be empty, the second and the fourth cell are on
static const char highlightMatrix[] =
    "YnBsaXN0MDDUAQIDBAUGpaZYJHZlcnNpb25YJG9iamVjdHNZJGFyY2hpdmVyVCR0b3ASAAGGoK8QFwcIP0BGTFRoaXFydXZ5gIWLj5CRlpyfVSRudWxs3xAeCQoLDA"
    "0ODxAREhMUFRYXGBkaGxwdHh8gISIjJCUmJygpKisrLS4qLy0xKCozNDUqKjM2NzgtNTUrKy4+W05TRnJhbWVTaXplXxAVTlNDZWxsQmFja2dyb3VuZENvbG9yWE5T"
    "dkZsYWdzXxAXTlNDb250cm9sU2VuZEFjdGlvbk1hc2tfEBNOU0NvbnRyb2xDb250aW51b3VzXxAeTlNBbGxvd3NMb2dpY2FsTGF5b3V0RGlyZWN0aW9uXxAPTlNOZX"
    "h0UmVzcG9uZGVyXU5TU2VsZWN0ZWRSb3dfEBlOU0NvbnRyb2xXcml0aW5nRGlyZWN0aW9uW05TUHJvdG9DZWxsW05TQ2VsbENsYXNzWk5TQ2VsbFNpemVfEBFOU0Jh"
    "Y2tncm91bmRDb2xvcl1OU0NvbnRyb2xTaXplWU5TTnVtUm93c1YkY2xhc3NfECZOU1ZpZXdXYW50c0Jlc3RSZXNvbHV0aW9uT3BlbkdMU3VyZmFjZV8QFk5TQ29udH"
    "JvbFRleHRBbGlnbm1lbnRfEBZOU0NvbnRyb2xMaW5lQnJlYWtNb2RlWU5TTnVtQ29sc18QEk5TSW50ZXJjZWxsU3BhY2luZ11OU01hdHJpeEZsYWdzVk5TQ2VsbF1O"
    "U05pYlRvdWNoQmFyWU5TRW5hYmxlZF8QE05TQ2VsbElzRGlzY2FyZGFibGVfEB5OU0NvbnRyb2xSZWZ1c2VzRmlyc3RSZXNwb25kZXJfEBtOU0NvbnRyb2xVc2VzU2"
    "luZ2xlTGluZU1vZGVdTlNTZWxlY3RlZENvbFdOU0NlbGxzgAKAFBEBABAACAiAABP//////////4ATgACAEYAUEAKAFgmAEhP/////lAAgAIADgAAJCQgIgAVaezIw"
    "MCwgMTAwfdNBQhhDREVbTlNDZWxsRmxhZ3NcTlNDZWxsRmxhZ3MyECARIACABNJHSElKWiRjbGFzc25hbWVYJGNsYXNzZXNcTlNBY3Rpb25DZWxso0kfS1hOU09iam"
    "VjdNJNGE5TWk5TLm9iamVjdHOkT1BRUoAGgA2ADoAPgBDcVUFWQldYWRhaW1xdXl9gYWJjZGVmZypjXxASTlNQZXJpb2RpY0ludGVydmFsXU5TQnV0dG9uRmxhZ3Nf"
    "EA9OU0tleUVxdWl2YWxlbnRfEA9OU0F1eEJ1dHRvblR5cGVaTlNDb250ZW50c1lOU1N1cHBvcnRfEA9OU1BlcmlvZGljRGVsYXlcTlNCZXplbFN0eWxlXk5TQnV0dG"
    "9uRmxhZ3MyEEsSBAAAABP/////toBAABIIAAAAgAsQAYAHgAyACBEBkFF41GprbBhtbm9wVk5TU2l6ZVhOU2ZGbGFnc1ZOU05hbWUjQCoAAAAAAAARBBCACYAKXxAS"
    "LkFwcGxlU3lzdGVtVUlGb2500kdIc3RWTlNGb250onNLUNJHSHd4XE5TQnV0dG9uQ2VsbKR3SR9L3VVBVkJXWFkYWltcXXpee2BhYmNkZWZnKmNjVU5TVGFnE/////"
    "+EAAAAgAuAB4AMgAjdVUFWQldYWRhaW1xdel5fYGFiY2RlZmcqYzOAC4AHgAyACN1VQVZCV1hZGFpbXF16XntgYWJjZGVmZypjioALgAeADIAIEAPSR0iMjV5OU011"
    "dGFibGVBcnJheaOMjktXTlNBcnJheVh7NjAsIDIwfVZ7MSwgMX3cVUFWQldYWRhaW1xdXl9gYWJjZGVmZypjgAuAB4AMgAjTl5gYmZqbV05TV2hpdGVcTlNDb2xvcl"
    "NwYWNlQjEAEASAFdJHSJ2eV05TQ29sb3KinUvSR0igoVhOU01hdHJpeKWgoqOkS1lOU0NvbnRyb2xWTlNWaWV3W05TUmVzcG9uZGVyXxAPTlNLZXllZEFyY2hpdmVy"
    "0aeoVHJvb3SAAQAIABEAGgAjAC0AMgA3AFEAVwCWAKIAugDDAN0A8wEUASYBNAFQAVwBaAFzAYcBlQGfAaYBzwHoAgECCwIgAi4CNQJDAk0CYwKEAqICsAK4AroCvA"
    "K/AsECwgLDAsUCzgLQAtIC1ALWAtgC2gLbAt0C5gLoAuoC6wLsAu0C7gLwAvsDAgMOAxsDHQMgAyIDJwMyAzsDSANMA1UDWgNlA2oDbANuA3ADcgN0A40DogOwA8ID"
    "1APfA+kD+wQIBBcEGQQeBCcELAQuBDAEMgQ0BDYEOQQ7BEQESwRUBFsEZARnBGkEawSABIUEjASPBJAElQSiBKcEwgTIBNEE0wTVBNcE2QT0BPYE+AT6BPwFFwUZBR"
    "sFHQUfBSEFJgU1BTkFQQVKBVEFagVsBW4FcAVyBXkFgQWOBZEFkwWVBZoFogWlBaoFswW5BcMFygXWBegF6wXwAAAAAAAAAgEAAAAAAAAAqQAAAAAAAAAAAAAAAAAA"
    "BfI=";

// Radio mode, not by rectangle, scrolls by itself, draws its background, the third cell is on
static const char radioMatrix[] =
    "YnBsaXN0MDDUAQIDBAUGp6hYJHZlcnNpb25YJG9iamVjdHNZJGFyY2hpdmVyVCR0b3ASAAGGoK8QGAcIQEE1SlBYamtzdHd4e4GHjZGSk5ieoVUkbnVsbN8QHgkKCw"
    "wNDg8QERITFBUWFxgZGhscHR4fICEiIyQlJicoKSorKy0uKi8tMSgqMzQ1KiozNjc4OS01NSsrP1tOU0ZyYW1lU2l6ZV8QFU5TQ2VsbEJhY2tncm91bmRDb2xvclhO"
    "U3ZGbGFnc18QF05TQ29udHJvbFNlbmRBY3Rpb25NYXNrXxATTlNDb250cm9sQ29udGludW91c18QHk5TQWxsb3dzTG9naWNhbExheW91dERpcmVjdGlvbl8QD05TTm"
    "V4dFJlc3BvbmRlcl1OU1NlbGVjdGVkUm93XxAZTlNDb250cm9sV3JpdGluZ0RpcmVjdGlvbltOU1Byb3RvQ2VsbFtOU0NlbGxDbGFzc1pOU0NlbGxTaXplXxARTlNC"
    "YWNrZ3JvdW5kQ29sb3JdTlNDb250cm9sU2l6ZVlOU051bVJvd3NWJGNsYXNzXxAmTlNWaWV3V2FudHNCZXN0UmVzb2x1dGlvbk9wZW5HTFN1cmZhY2VfEBZOU0Nvbn"
    "Ryb2xUZXh0QWxpZ25tZW50XxAWTlNDb250cm9sTGluZUJyZWFrTW9kZVlOU051bUNvbHNfEBJOU0ludGVyY2VsbFNwYWNpbmdeTlNTZWxlY3RlZENlbGxdTlNNYXRy"
    "aXhGbGFnc1ZOU0NlbGxdTlNOaWJUb3VjaEJhcllOU0VuYWJsZWRfEBNOU0NlbGxJc0Rpc2NhcmRhYmxlXxAeTlNDb250cm9sUmVmdXNlc0ZpcnN0UmVzcG9uZGVyXx"
    "AbTlNDb250cm9sVXNlc1NpbmdsZUxpbmVNb2RlV05TQ2VsbHOAAoAVEQEAEAAICIAAEAGAFIAAgBKAFRACgBcJgBOADxJJAAAAgAOAAAkJCAiABlp7MjAwLCAxMDB9"
    "1EJDRBhFRkdIW05TQ2VsbEZsYWdzWk5TQ29udGVudHNcTlNDZWxsRmxhZ3MyECCABBEgAIAFCdJLTE1OWiRjbGFzc25hbWVYJGNsYXNzZXNcTlNBY3Rpb25DZWxso0"
    "0gT1hOU09iamVjdNJRGFJXWk5TLm9iamVjdHOkU1Q3VoAHgA6AD4AQgBHcWUJaRFtcQxhdXl9gYWJjZGUuZmdoaSouXxASTlNQZXJpb2RpY0ludGVydmFsXU5TQnV0"
    "dG9uRmxhZ3NfEA9OU0tleUVxdWl2YWxlbnRfEA9OU0F1eEJ1dHRvblR5cGVZTlNTdXBwb3J0XxAPTlNQZXJpb2RpY0RlbGF5XE5TQmV6ZWxTdHlsZV5OU0J1dHRvbk"
    "ZsYWdzMhBLEgQAAAAT/////7aAQAASCAAAAIAMgAiADYAJEQGQUXjUbG1uGG9wcXJWTlNTaXplWE5TZkZsYWdzVk5TTmFtZSNAKgAAAAAAABEEEIAKgAtfEBIuQXBw"
    "bGVTeXN0ZW1VSUZvbnTSS0x1dlZOU0ZvbnSidU9Q0ktMeXpcTlNCdXR0b25DZWxspHlNIE/dWUJaRFtcQxhdXl9gfGFiY2RlLmZnaGkqLi5VTlNUYWeADIAIgA2ACd"
    "1ZQlpEW1xDGF1eX2B8YYJjZGUuZmdoaSouMxP/////hAAAAIAMgAiADYAJ3VlCWkRbXEMYXV5fYHxhYmNkZS5mZ2hpKi6MgAyACIANgAkQA9JLTI6PXk5TTXV0YWJs"
    "ZUFycmF5o46QT1dOU0FycmF5WHszMSwgMjR9VnsxLCAxfdxZQlpEW1xDGF1eX2BhYmNkZS5mZ2hpKi6ADIAIgA2ACdOZmhibnJ1XTlNXaGl0ZVxOU0NvbG9yU3BhY2"
    "VCMQAQBIAW0ktMn6BXTlNDb2xvcqKfT9JLTKKjWE5TTWF0cml4paKkpaZPWU5TQ29udHJvbFZOU1ZpZXdbTlNSZXNwb25kZXJfEA9OU0tleWVkQXJjaGl2ZXLRqapU"
    "cm9vdIABAAgAEQAaACMALQAyADcAUgBYAJcAowC7AMQA3gD0ARUBJwE1AVEBXQFpAXQBiAGWAaABpwHQAekCAgIMAiECMAI+AkUCUwJdAnMClAKyAroCvAK+AsECww"
    "LEAsUCxwLJAssCzQLPAtEC0wLVAtYC2ALaAt8C4QLjAuQC5QLmAucC6QL0Av0DCQMUAyEDIwMlAygDKgMrAzADOwNEA1EDVQNeA2MDbgNzA3UDdwN5A3sDfQOWA6sD"
    "uQPLA90D5wP5BAYEFQQXBBwEJQQqBCwELgQwBDIENQQ3BEAERwRQBFcEYARjBGUEZwR8BIEEiASLBIwEkQSeBKMEvgTEBMYEyATKBMwE5wTwBPIE9AT2BPgFEwUVBR"
    "cFGQUbBR0FIgUxBTUFPQVGBU0FZgVoBWoFbAVuBXUFfQWKBY0FjwWRBZYFngWhBaYFrwW1Bb8FxgXSBeQF5wXsAAAAAAAAAgEAAAAAAAAAqwAAAAAAAAAAAAAAAAAA"
    "Be4=";

static int failures;

static void holds(const char *step, BOOL good) {
    if (!good) {
        printf("FAIL %s\n", step);
        failures++;
    }
}

static NSMatrix *decode(const char *archive) {
    NSData *data = [[[NSData alloc] initWithBase64EncodedString: [NSString stringWithUTF8String: archive] options: 0] autorelease];
    return [NSKeyedUnarchiver unarchiveObjectWithData: data];
}

static BOOL statesAre(NSMatrix *matrix, NSString *expected) {
    NSMutableString *states = [NSMutableString string];

    for (NSCell *cell in [matrix cells])
        [states appendString: [cell state] ? @"1" : @"0"];
    return [states isEqual: expected];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];

        NSMatrix *matrix = decode(highlightMatrix);
        holds("highlight: mode", [matrix mode] == NSHighlightModeMatrix);
        holds("highlight: options", [matrix allowsEmptySelection] && [matrix isSelectionByRect] && ![matrix isAutoscroll] &&
                                            ![matrix drawsBackground] && ![matrix drawsCellBackground] && ![matrix autosizesCells] &&
                                            [matrix tabKeyTraversesCells]);
        holds("highlight: states", statesAre(matrix, @"0101"));
        holds("highlight: nothing selected", [matrix selectedCell] == nil && [matrix selectedRow] == -1);
        [matrix setState: NSOnState atRow: 0 column: 0];
        holds("highlight: check boxes do not exclude each other", statesAre(matrix, @"1101"));

        matrix = decode(radioMatrix);
        holds("radio: mode", [matrix mode] == NSRadioModeMatrix);
        holds("radio: options", ![matrix allowsEmptySelection] && ![matrix isSelectionByRect] && [matrix isAutoscroll] &&
                                        [matrix drawsBackground] && ![matrix drawsCellBackground] && ![matrix autosizesCells] &&
                                        ![matrix tabKeyTraversesCells]);
        holds("radio: states", statesAre(matrix, @"0010"));
        holds("radio: selection", [matrix selectedRow] == 1 && [matrix selectedColumn] == 0);

        printf("%s\n", failures ? "FAIL" : "PASS");
    }
    return failures != 0;
}
