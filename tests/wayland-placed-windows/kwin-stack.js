// Copyright (C) 2026 Darling contributors
//
// A KWin script: prints where each window is, from the lowest to the topmost, for desktop.py.
workspace.stackingOrder.forEach(function (w) {
    var g = w.frameGeometry;
    print("STACK " + [g.x, g.y, g.width, g.height].join(" "));
});
print("STACK END");
