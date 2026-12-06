// Copyright (C) 2026 Lubos Dolezel
//
// -[NSAttributedString initWithData:options:documentAttributes:error:] with NSHTMLTextDocumentType gives an
// attributed string whose string is the text of the document. The expected strings are the ones macOS 10.14.4
// gives for the same input (black-box observation; macOS 26.7.3 gives the same except that it drops the space before
// a line end and writes ordered list markers without the dot, and 10.14.4 is followed there): white space collapsed,
// block elements on lines of their own, <br> a newline, list markers, script, style, title and comments dropped,
// entities decoded, and the document type attribute is NSHTMLTextDocumentType.
//
// Build: clang -framework AppKit appkit-attributed-string-html-import.m
#import <AppKit/AppKit.h>
#include <stdio.h>

static int failures;

static void checkHTML(NSString *html, NSString *expected) {
    NSData *data = [html dataUsingEncoding: NSUTF8StringEncoding];
    NSDictionary *options = [NSDictionary dictionaryWithObjectsAndKeys:
        NSHTMLTextDocumentType, NSDocumentTypeDocumentOption,
        [NSNumber numberWithUnsignedInteger: NSUTF8StringEncoding], NSCharacterEncodingDocumentOption, nil];
    NSDictionary *attributes = nil;
    NSAttributedString *string = [[NSAttributedString alloc] initWithData: data options: options
                                                       documentAttributes: &attributes error: NULL];
    if (string == nil) {
        fprintf(stderr, "FAIL: nil for %s\n", [html UTF8String]);
        failures++;
        return;
    }
    if (![[string string] isEqualToString: expected]) {
        fprintf(stderr, "FAIL: %s\n  got      \"%s\"\n  expected \"%s\"\n", [html UTF8String],
                [[[string string] description] UTF8String], [expected UTF8String]);
        failures++;
    }
    if (![[attributes objectForKey: NSDocumentTypeDocumentAttribute] isEqual: NSHTMLTextDocumentType]) {
        fprintf(stderr, "FAIL: document type of %s is %s\n", [html UTF8String],
                [[[attributes objectForKey: NSDocumentTypeDocumentAttribute] description] UTF8String]);
        failures++;
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        checkHTML(@"<p>Hello</p><p>World</p>", @"Hello\nWorld\n");
        checkHTML(@"<p>Hello\n   big   world</p>", @"Hello big world\n");
        checkHTML(@"a<br>b", @"a\nb");
        checkHTML(@"a<br/>b<BR>c", @"a\nb\nc");
        checkHTML(@"<b>x</b> &amp; &lt;y&gt; &nbsp;z &#65;&#x42; &bogus; & q", @"x & <y> \u00A0z AB &bogus; & q");
        checkHTML(@"<script>var a=1;</script><style>p{}</style><!-- c -->text", @"text");
        checkHTML(@"<head><title>T</title></head><body>B</body>", @"B");
        checkHTML(@"<ul><li>one</li><li>two</li></ul>", @"\t\u2022\tone\n\t\u2022\ttwo\n");
        checkHTML(@"<ul><li>one</li></ul>after", @"\t\u2022\tone\nafter");
        checkHTML(@"<ol><li>one</li><li>two</li></ol>after", @"\t1.\tone\n\t2.\ttwo\nafter");
        checkHTML(@"<h1>Title</h1>body", @"Title\nbody");
        checkHTML(@"<div>a</div><div>b</div>", @"a\nb\n");
        checkHTML(@"<P>Up</P>x", @"Up\nx");
        checkHTML(@"<blockquote>q</blockquote>r", @"q\nr");
        checkHTML(@"<table><tr><td>1</td><td>2</td></tr><tr><td>3</td></tr></table>", @"1\n2\n3\n");
        checkHTML(@"<pre>x\n  y</pre>z", @"x\n  y\nz");
        checkHTML(@"<p>  a  </p>  <p> b</p>", @"a \nb\n");
        checkHTML(@"<p>a</p>\n\n<p>b</p>\n", @"a\nb\n");
        checkHTML(@"x <b> y </b> z", @"x y z");
        checkHTML(@"<span>a</span>\n<span>b</span>", @"a b");
        checkHTML(@"a\n\nb", @"a b");
        checkHTML(@"  lead and trail  ", @"lead and trail ");
        checkHTML(@"plain text", @"plain text");
        checkHTML(@"1 < 2 and 3 > 2", @"1 < 2 and 3 > 2");
    }
    puts(failures ? "FAIL" : "PASS");
    return failures != 0;
}
