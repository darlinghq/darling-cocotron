Build `cg-context-restore-gstate-underflow.c` against CoreGraphics (`-framework CoreGraphics`)
and run it inside a Darling prefix (`PASS cg-context-restore-gstate-underflow` and exit 0 on
success). Needs no display.

Checks that calling `CGContextRestoreGState` when the graphics state stack contains only the
initial bottom state (`count <= 1`) does not pop the bottom state or crash, preserves the current
CTM, and leaves subsequent `CGContextSaveGState`/`CGContextRestoreGState` pairs and drawing
working.

Note: whether macOS emits a stderr diagnostic on an unmatched `CGContextRestoreGState` is not
checked here; only non-crashing preservation of the bottom graphics state is tested.
