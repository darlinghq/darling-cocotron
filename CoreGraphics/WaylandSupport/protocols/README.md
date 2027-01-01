# Vendored Wayland protocol XML

The protocols here are not part of the wayland-protocols release every supported system has (or not at all), so they
are kept in this tree, byte for byte, with their copyright and permission notices.

## wlr-output-management

`wlr-output-management-unstable-v1.xml` is a wlroots protocol.

- Source: https://gitlab.freedesktop.org/wlroots/wlr-protocols, `unstable/wlr-output-management-unstable-v1.xml`
- Commit: a5028afbe4a1cf0daf020c4104c1565a09d6e58a
- Copyright: 2019 Purism SPC
- Licence: the permission notice at the top of the file (use, copy, modify, distribute and sell without fee,
  provided the copyright and permission notice are kept; no warranty). It is permissive and compatible with
  this project's MIT licence.

It is used to generate the interface tables for the `zwlr_output_manager_v1` family, which the Wayland
backends use to change display modes on compositors that offer it (wlroots-based ones).

## appmenu

`appmenu.xml` is KDE's `org_kde_kwin_appmenu_manager` protocol, which tells the compositor where on the
session bus the `com.canonical.dbusmenu` object with a window's menu is.

- Source: https://invent.kde.org/libraries/plasma-wayland-protocols, `src/protocols/appmenu.xml`
- Commit: cd65734cccdf2c60b2e446b0e6416400e697755d
- Copyright: 2017 David Edmundson
- Licence: MIT (`SPDX-License-Identifier: MIT` in the file), the same as this project.

The AppKit Wayland backend uses it to put the application's main menu in the global menu of Plasma (the
Global Menu applet and the application menu button of window title bars).

## kde-output-device-v2 and kde-output-management-v2

KDE's protocols for the outputs, their modes and changes of the mode. KWin offers these and not the wlroots protocol
above; CoreGraphics' Wayland backend lists and switches display modes with them there. Both are kept byte for byte.

- Source: https://invent.kde.org/libraries/plasma-wayland-protocols, `src/protocols/kde-output-device-v2.xml` and
  `src/protocols/kde-output-management-v2.xml`
- Commit: 81f22d75443d225e50d797f3888e2a6a3c308331
- Copyright: 2008-2011 Kristian Høgsberg, 2010-2011 Intel Corporation, 2012-2013 Collabora, Ltd., 2015 Sebastian
  Kügler, 2021 Méven Car, 2023 Xaver Hugl (the second file)
- Licence: MIT-CMU (`SPDX-License-Identifier` in the files), permissive and compatible with this project's MIT licence.

## server-decoration-palette

`server-decoration-palette.xml` is KDE's `org_kde_kwin_server_decoration_palette_manager` protocol, kept unmodified: a
client names the colour scheme of the frame the compositor draws around a window. The CoreGraphics Wayland backend asks
for the dark one while the window's appearance is dark.

- Source: https://invent.kde.org/libraries/plasma-wayland-protocols, `src/protocols/server-decoration-palette.xml`
- Commit: 81f22d75443d225e50d797f3888e2a6a3c308331
- Copyright: 2017 David Edmundson
- Licence: LGPL-2.1-or-later (`SPDX-License-Identifier` in the file). See THIRD-PARTY-NOTICES.md.

## plasma-shell

`plasma-shell.xml` is KDE's `org_kde_plasma_shell` / `org_kde_plasma_surface` protocol, kept unmodified. The AppKit
Wayland backend uses only `set_skip_taskbar` and `set_skip_switcher`, so that a toplevel that is not an application
window stays out of task lists and window switchers (xdg-shell cannot say so).

- Source: https://invent.kde.org/libraries/plasma-wayland-protocols, `src/protocols/plasma-shell.xml`
- Commit: cd65734cccdf2c60b2e446b0e6416400e697755d
- Copyright: 2013-2014 Pier Luigi Fiorini
- Licence: LGPL-2.1-or-later (`SPDX-License-Identifier` in the file). See THIRD-PARTY-NOTICES.md.
- The file warns that the protocol is a desktop-environment detail; KDE's own client libraries use these requests for
  skip-taskbar on Wayland, and KWin offers the global to ordinary clients.
- The backend checks the opcodes it uses against the generated tables at start (`WaylandCheckOpcodes`).

## wlr-layer-shell-unstable-v1.xml

Also a wlroots protocol, kept byte for byte. It is used for the application menu bar, a layer surface
anchored along the top edge.

- Source: https://gitlab.freedesktop.org/wlroots/wlr-protocols, `unstable/wlr-layer-shell-unstable-v1.xml`
- Commit: a5028afbe4a1cf0daf020c4104c1565a09d6e58a
- Copyright: 2017 Drew DeVault
- Licence: the permission notice at the top of the file (use, copy, modify, distribute and sell without fee,
  provided the copyright notice appears in all copies and supporting documentation; no warranty). It is
  permissive and compatible with this project's MIT licence.

## wlr-foreign-toplevel-management-unstable-v1.xml

Also a wlroots protocol, kept byte for byte. CoreGraphics' Wayland backend uses only the `state` and `done` events of
the toplevel handles, to learn that a toplevel of another client has the focus while the process has no window of
its own that could be told (xdg-shell and wl_keyboard report nothing then).

- Source: https://gitlab.freedesktop.org/wlroots/wlr-protocols, `unstable/wlr-foreign-toplevel-management-unstable-v1.xml`
- Commit: 1106a4a1c57562ddd438c547da4c0d6dc150d624
- Copyright: 2018 Ilia Bozhinov
- Licence: the permission notice at the top of the file (use, copy, modify, distribute and sell without fee,
  provided the copyright notice appears in all copies and supporting documentation; no warranty). It is
  permissive and compatible with this project's MIT licence.

## xdg-toplevel-icon

`xdg-toplevel-icon-v1.xml` is the staging protocol `xdg_toplevel_icon_manager_v1`, with which a client gives a
toplevel an icon from pixel buffers (or an icon name). It is in wayland-protocols from 1.34 on; the file is kept
here so that systems with an older release still build the backend.

- Source: https://gitlab.freedesktop.org/wayland/wayland-protocols, `staging/xdg-toplevel-icon/xdg-toplevel-icon-v1.xml`
  (wayland-protocols 1.50)
- Copyright: 2023-2024 Matthias Klumpp, 2024 David Edmundson
- Licence: the MIT permission notice at the top of the file.

The AppKit Wayland backend uses it to show the application icon (`-[NSApplication applicationIconImage]`) on every
toplevel, so compositors do not have to guess an icon from the `app_id`. See `WaylandToplevelIcon.m`.

## color-management

`color-management-v1.xml` is the staging `wp_color_manager_v1` family. The backends use it to describe the
colorimetry of window contents, including extended dynamic range and HDR metadata, and to observe the preferred
description of a surface and the descriptions of outputs.

- Source: https://gitlab.freedesktop.org/wayland/wayland-protocols, `staging/color-management/color-management-v1.xml`
  (wayland-protocols 1.50)
- Commit: 3eab2dccf4bfdd85c16d312a6c8c8fbc2a6e73a8
- Copyright: 2019 Sebastian Wick, 2019 Erwin Burema, 2020 AMD, 2020-2024 Collabora, Ltd., 2024 Xaver Hugl,
  2022-2025 Red Hat, Inc.
- Licence: the MIT permission notice at the top of the file.

## color-representation

`color-representation-v1.xml` is the staging `wp_color_representation_manager_v1` family. The backends use it to
declare alpha mode and YUV coefficients/range/chroma for surfaces.

- Source: https://gitlab.freedesktop.org/wayland/wayland-protocols,
  `staging/color-representation/color-representation-v1.xml` (wayland-protocols 1.50)
- Commit: 3eab2dccf4bfdd85c16d312a6c8c8fbc2a6e73a8
- Copyright: 2022 Simon Ser, 2022 Red Hat, Inc., 2022 Collabora, Ltd., 2022-2025 Red Hat, Inc.
- Licence: the MIT permission notice at the top of the file.

## xdg-session-management

`xdg-session-management-v1.xml` is the staging `xdg_session_manager_v1` protocol. The AppKit Wayland backend uses it
to connect its saved window state to a compositor-managed session, so a relaunched application can ask the compositor
to restore its toplevels.

- Source: https://gitlab.freedesktop.org/wayland/wayland-protocols,
  `staging/xdg-session-management/xdg-session-management-v1.xml` (wayland-protocols 1.50)
- Commit: 3eab2dccf4bfdd85c16d312a6c8c8fbc2a6e73a8
- Copyright: 2018 Mike Blumenkrantz, 2018 Samsung Electronics Co., Ltd, 2018 Red Hat Inc.
- Licence: the MIT permission notice at the top of the file.

## pointer-warp

`pointer-warp-v1.xml` is the staging `wp_pointer_warp_v1` protocol. The CoreGraphics Wayland backend uses it to
honour `CGWarpMouseCursorPosition()` when the compositor offers it, instead of a pointer lock that ends at once.

- Source: https://gitlab.freedesktop.org/wayland/wayland-protocols, `staging/pointer-warp/pointer-warp-v1.xml`
  (wayland-protocols 1.50)
- Commit: 3eab2dccf4bfdd85c16d312a6c8c8fbc2a6e73a8
- Copyright: 2024 Neal Gompa, 2024 Xaver Hugl, 2024 Matthias Klumpp, 2024 Vlad Zahorodnii
- Licence: the MIT permission notice at the top of the file.

## cursor-shape

`cursor-shape-v1.xml` is the staging `wp_cursor_shape_manager_v1` protocol. The AppKit Wayland backend uses it
to set a themed cursor by name instead of a surface image when the compositor offers it.

- Source: https://gitlab.freedesktop.org/wayland/wayland-protocols, `staging/cursor-shape/cursor-shape-v1.xml`
  (wayland-protocols 1.50)
- Commit: 3eab2dccf4bfdd85c16d312a6c8c8fbc2a6e73a8
- Copyright: 2018 The Chromium Authors, 2023 Simon Ser
- Licence: the MIT permission notice at the top of the file.

## xdg-dialog

`xdg-dialog-v1.xml` is the staging `xdg_wm_dialog_v1` protocol. The AppKit Wayland backend uses it to tell the
compositor which toplevels are sheets or modal panels, so they can be presented as dialogs of their parent.

- Source: https://gitlab.freedesktop.org/wayland/wayland-protocols, `staging/xdg-dialog/xdg-dialog-v1.xml`
  (wayland-protocols 1.50)
- Commit: 3eab2dccf4bfdd85c16d312a6c8c8fbc2a6e73a8
- Copyright: 2023 Carlos Garnacho
- Licence: the MIT permission notice at the top of the file.

## xdg-system-bell

`xdg-system-bell-v1.xml` is the staging `xdg_system_bell_v1` protocol. It implements `NSBeep()` on Wayland,
where X11 has `XBell()` and the core protocol has no bell request.

- Source: https://gitlab.freedesktop.org/wayland/wayland-protocols,
  `staging/xdg-system-bell/xdg-system-bell-v1.xml` (wayland-protocols 1.50)
- Commit: 3eab2dccf4bfdd85c16d312a6c8c8fbc2a6e73a8
- Copyright: 2016, 2023 Red Hat
- Licence: the MIT permission notice at the top of the file.

## alpha-modifier

`alpha-modifier-v1.xml` is the staging `wp_alpha_modifier_v1` protocol. It lets the compositor apply
`NSWindow.alphaValue` to a Wayland surface, which the core protocol cannot do.

- Source: https://gitlab.freedesktop.org/wayland/wayland-protocols,
  `staging/alpha-modifier/alpha-modifier-v1.xml` (wayland-protocols 1.50)
- Commit: 3eab2dccf4bfdd85c16d312a6c8c8fbc2a6e73a8
- Copyright: 2024 Xaver Hugl
- Licence: the MIT permission notice at the top of the file.

## idle-inhibit

`idle-inhibit-unstable-v1.xml` is the `zwp_idle_inhibit_manager_v1` protocol. While the process holds a power
assertion that prevents display sleep on idle (kIOPMAssertPreventUserIdleDisplaySleep), the AppKit Wayland
backend creates an inhibitor for each visible, unoccluded toplevel, so that the compositor keeps the display
awake for it, as the assertion does on macOS.

- Source: https://gitlab.freedesktop.org/wayland/wayland-protocols,
  `unstable/idle-inhibit/idle-inhibit-unstable-v1.xml` (wayland-protocols 1.50)
- Commit: 3eab2dccf4bfdd85c16d312a6c8c8fbc2a6e73a8
- Copyright: 2015 Samsung Electronics Co., Ltd
- Licence: the MIT permission notice at the top of the file.

## xdg-toplevel-tag

`xdg-toplevel-tag-v1.xml` is the staging `xdg_toplevel_tag_manager_v1` protocol. AppKit sends a stable,
untranslated tag and the localized window title as a description for each of its toplevels, so a compositor
can remember window rules across launches.

- Source: https://gitlab.freedesktop.org/wayland/wayland-protocols,
  `staging/xdg-toplevel-tag/xdg-toplevel-tag-v1.xml` (wayland-protocols 1.50)
- Commit: 3eab2dccf4bfdd85c16d312a6c8c8fbc2a6e73a8
- Copyright: 2024 Xaver Hugl
- Licence: the MIT permission notice at the top of the file.

## linux-dmabuf

`linux-dmabuf-v1.xml` is the stable `zwp_linux_dmabuf_v1` protocol. The CoreGraphics Wayland backend uses
its feedback to choose a DRM format and modifier, and its buffer-params factory to attach buffers exported
from IOSurface as DMA-BUFs.

- Source: https://gitlab.freedesktop.org/wayland/wayland-protocols,
  `stable/linux-dmabuf/linux-dmabuf-v1.xml` (wayland-protocols 1.44)
- Commit: 309f384d8811c424cee01fd91612c0c1b176ae36
- Copyright: 2014, 2015 Collabora, Ltd.
- Licence: the MIT permission notice at the top of the file.

## linux-drm-syncobj

`linux-drm-syncobj-v1.xml` is the staging `wp_linux_drm_syncobj_manager_v1` protocol. The CoreGraphics
Wayland backend uses it to give compositor commits an explicit acquire and release point on a DRM syncobj
timeline when a DMA-BUF buffer is committed.

- Source: https://gitlab.freedesktop.org/wayland/wayland-protocols,
  `staging/linux-drm-syncobj/linux-drm-syncobj-v1.xml` (wayland-protocols 1.44)
- Commit: 309f384d8811c424cee01fd91612c0c1b176ae36
- Copyright: 2016 The Chromium Authors, 2017 Intel Corporation, 2018 Collabora, Ltd, 2021 Simon Ser
- Licence: the MIT permission notice at the top of the file.

## fifo

`fifo-v1.xml` is the staging `wp_fifo_manager_v1` protocol. The CoreGraphics Wayland backend uses it to
ask the compositor to keep each update on the surface for at least one refresh cycle, so presented frames
are not skipped.

- Source: https://gitlab.freedesktop.org/wayland/wayland-protocols,
  `staging/fifo/fifo-v1.xml` (wayland-protocols 1.44)
- Commit: 309f384d8811c424cee01fd91612c0c1b176ae36
- Copyright: 2023 Valve Corporation
- Licence: the MIT permission notice at the top of the file.
## pointer-gestures

`pointer-gestures-unstable-v1.xml` is kept here at version 3 so the interface table always contains
`zwp_pointer_gesture_hold_v1`, which the CoreGraphics Wayland backend uses for hold gestures. Older
releases of wayland-protocols ship only version 2 of this XML, without the hold interface.

- Source: https://gitlab.freedesktop.org/wayland/wayland-protocols,
  `unstable/pointer-gestures/pointer-gestures-unstable-v1.xml` (wayland-protocols 1.50)
- Commit: 3eab2dccf4bfdd85c16d312a6c8c8fbc2a6e73a8
- Copyright: 2015, 2021 Red Hat Inc.
- Licence: the MIT permission notice at the top of the file.

## Content type, input timestamps and shortcuts inhibition

`content-type-v1.xml`, `input-timestamps-unstable-v1.xml` and `keyboard-shortcuts-inhibit-unstable-v1.xml` are kept here so
the backends build and use these features on systems whose wayland-protocols release predates them.

- Source: https://gitlab.freedesktop.org/wayland/wayland-protocols (wayland-protocols 1.50),
  commit `3eab2dccf4bfdd85c16d312a6c8c8fbc2a6e73a8`
- Licence: the MIT permission notices in the files.

| File | Path in wayland-protocols | Copyright |
| --- | --- | --- |
| `content-type-v1.xml` | `staging/content-type/content-type-v1.xml` | 2021 Emmanuel Gil Peyrot, 2022 Xaver Hugl |
| `input-timestamps-unstable-v1.xml` | `unstable/input-timestamps/input-timestamps-unstable-v1.xml` | 2017 Collabora, Ltd. |
| `keyboard-shortcuts-inhibit-unstable-v1.xml` | `unstable/keyboard-shortcuts-inhibit/keyboard-shortcuts-inhibit-unstable-v1.xml` | 2017 Red Hat Inc. |

AppKit uses content type for surfaces whose role it knows (a fullscreen window is a game, a window
shown while the process holds a display sleep assertion is video), and keyboard shortcuts inhibition for fullscreen windows. CoreGraphics
uses input timestamps to date CGEvents.

## Clipboard data control

CoreGraphics uses these protocols to observe the regular clipboard without keyboard
focus when the compositor grants access. The files retain their original permissive
license notices.

- `ext-data-control-v1.xml` comes from `staging/ext-data-control` in the local
  wayland-protocols 1.44 package. Copyright 2018 Simon Ser, 2019 Ivan Molodetskikh
  and 2024 Neal Gompa.
- `wlr-data-control-unstable-v1.xml` is the wlr-protocols specification, from the
  in-tree Vim submodule's `src/auto/wayland/protocols` copy at
  `1a01e943edf2b5224fc0379f766b28caee760489`. Copyright 2018 Simon Ser and 2019
  Ivan Molodetskikh.
