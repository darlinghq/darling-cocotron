Build `appkit-textview-writing-tools-behavior.m` against the matching AppKit headers and framework; run it inside a
Darling prefix (`PASS` and exit 0 on success). It needs no window server.

`writingToolsBehavior` (macOS 15) is the property an application sets to say how Writing Tools may act on a text view;
the cases are none (-1), default (0), complete (1) and limited (2), as in the macOS 26.7.3 SDK header. Darling has no Writing Tools, so the value is only
stored. The test checks the raw values, the default (the default case, on a plain text view and a field editor, as observed on macOS 26.7.3), set/get round trips of every case on a plain text view and
on an application subclass whose setter wraps the superclass one (the failing receiver in a real application was a field
editor created while editing a table cell), the value and the view's other state not overwriting one another, and two
views not sharing the value.

On master the selectors do not exist: with ARC the test does not compile against master's header, without ARC the first
call raises an unrecognized-selector exception.
