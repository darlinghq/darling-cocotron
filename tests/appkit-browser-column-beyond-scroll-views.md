Build `appkit-browser-column-beyond-scroll-views.m` against the matching AppKit headers and framework; run it
inside a Darling prefix (`PASS` and exit 0 on success). It needs no window server.

The browser is 100 points wide with columns of at least 150 points, so one column fits, and three columns are
asked for with `setMaxVisibleColumns:`. Reloading column 1 then reaches a column that is among the asked-for
columns but has no scroll view. On the old code that raised `NSRangeException` ("index (1) beyond array bounds
(1)"); DEVONthink's columns view did this while its window was first laid out, which aborted
`applicationDidFinishLaunching` and left the application without its main window.

The documentation lists no behavior for a column that does not fit. The test checks that the reload does not
raise, that the column's matrix exists afterwards, and that a browser wide enough for all columns takes the same
call. The delegate answers `browser:titleOfColumn:` because a default browser takes the title from the previous
column's selection, and an unselected column then has no title (a separate matter, not covered). The display of
the columns is not covered.

Before the fix (old base): FAIL with the exception above. After the fix (build of current master with this change):
PASS.
