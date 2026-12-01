Build `appkit-textview-writing-tools-behavior.m` against the matching AppKit headers and framework; run it inside a
Darling prefix (`PASS` and exit 0 on success). It needs no window server.

`writingToolsBehavior` (macOS 15) is the property an application sets to say how Writing Tools may act on a text view;
the documentation lists the cases none, default, complete and limited. Darling has no Writing Tools, so the value is only
stored. The test checks the default (GUESS: the default case), set/get round trips of every case on a plain text view and
on an application subclass whose setter wraps the superclass one (the failing receiver in a real application was a field
editor created while editing a table cell), the value and the view's other state not overwriting one another, and two
views not sharing the value. It does not check the raw values of the cases (GUESS in the header).

On master the selectors do not exist: with ARC the test does not compile against master's header, without ARC the first
call raises an unrecognized-selector exception.
