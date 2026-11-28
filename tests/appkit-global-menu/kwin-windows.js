// Copyright (C) 2026 Lubos Dolezel
//
// Licensed under the MIT license, the same as the rest of this project.
//
// A KWin script: reports every window KWin lists (layer surfaces and pop-ups
// included) as one D-Bus call per window to org.darlinghq.test, which
// run-kwin.py watches with dbus-monitor.
function out(text) {
    callDBus("org.darlinghq.test", "/", "org.darlinghq.test", "line", String(text));
}
// The caption with every character outside a word or a dot replaced, so that it is one field.
function word(text) {
    return String(text).replace(/[^A-Za-z0-9_.-]/g, "_");
}
var windows = workspace.windowList();
for (var i = 0; i < windows.length; i++) {
    var w = windows[i], g = w.frameGeometry, c = w.clientGeometry;
    out("WIN id=" + w.internalId + " pid=" + w.pid + " x=" + Math.round(g.x) + " y=" + Math.round(g.y) +
        " w=" + Math.round(g.width) + " h=" + Math.round(g.height) + " cw=" + Math.round(c.width) + " ch=" + Math.round(c.height) + " popup=" + (w.popupWindow ? 1 : 0) +
        " skipTaskbar=" + (w.skipTaskbar ? 1 : 0) +
        " title=" + word(w.caption) + " cx=" + Math.round(c.x) + " cy=" + Math.round(c.y));
}
out("END");
