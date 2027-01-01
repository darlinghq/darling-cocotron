# Copyright (C) 2026 Lubos Dolezel
#
# Licensed under the MIT license, the same as the rest of this project.
#
# The Wayland protocols the AppKit and CoreGraphics Wayland backends use, found once and
# turned into interface tables for both. WaylandLibrary.m checks the opcodes in
# WaylandProtocol.h against the table of every interface that header declares, so each
# backend needs all of them generated, even though it uses a subset.
#
# Needs the wayland-protocols XML (https://gitlab.freedesktop.org/wayland/wayland-protocols)
# and wayland-scanner. Sets WAYLAND_PROTOCOLS_USABLE to TRUE when both, the client library
# (1.20 added wl_proxy_marshal_array_flags), wayland-cursor and xkbcommon are present, and
# defines wayland_protocol_sources(<variable> <directory>), which sets <variable> to the
# list of generated sources for a target to compile.
# It is included from each directory that needs it, because its variables are directory-scoped.

find_package(PkgConfig REQUIRED)
pkg_check_modules(WAYLAND_CLIENT wayland-client>=1.20)
pkg_check_modules(WAYLAND_CURSOR wayland-cursor)
pkg_check_modules(XKBCOMMON xkbcommon)
pkg_check_modules(WAYLAND_PROTOCOLS wayland-protocols)
pkg_check_modules(WAYLAND_SCANNER wayland-scanner)
find_program(WAYLAND_SCANNER_EXECUTABLE wayland-scanner)

if (WAYLAND_SCANNER_FOUND AND WAYLAND_PROTOCOLS_FOUND)
	pkg_get_variable(WAYLAND_CORE_PROTOCOL_DIR wayland-scanner pkgdatadir)
	pkg_get_variable(WAYLAND_PROTOCOLS_DIR wayland-protocols pkgdatadir)
endif ()

set(WAYLAND_PROTOCOL_FILES
	"${CMAKE_CURRENT_LIST_DIR}/protocols/ext-data-control-v1.xml"
	"${CMAKE_CURRENT_LIST_DIR}/protocols/wlr-data-control-unstable-v1.xml"
	"${WAYLAND_CORE_PROTOCOL_DIR}/wayland.xml"
	"${WAYLAND_PROTOCOLS_DIR}/stable/xdg-shell/xdg-shell.xml"
	"${WAYLAND_PROTOCOLS_DIR}/stable/viewporter/viewporter.xml"
	"${WAYLAND_PROTOCOLS_DIR}/staging/fractional-scale/fractional-scale-v1.xml"
	"${WAYLAND_PROTOCOLS_DIR}/staging/xdg-activation/xdg-activation-v1.xml"
	"${WAYLAND_PROTOCOLS_DIR}/unstable/xdg-output/xdg-output-unstable-v1.xml"
	"${WAYLAND_PROTOCOLS_DIR}/unstable/xdg-decoration/xdg-decoration-unstable-v1.xml"
	"${CMAKE_CURRENT_LIST_DIR}/protocols/pointer-gestures-unstable-v1.xml"
	"${WAYLAND_PROTOCOLS_DIR}/unstable/relative-pointer/relative-pointer-unstable-v1.xml"
	"${WAYLAND_PROTOCOLS_DIR}/unstable/pointer-constraints/pointer-constraints-unstable-v1.xml"
	"${WAYLAND_PROTOCOLS_DIR}/unstable/text-input/text-input-unstable-v3.xml"
	# wlr-output-management is not part of wayland-protocols (it is a wlroots protocol), so the XML
	# is kept in this tree; see protocols/README.md.
	"${CMAKE_CURRENT_LIST_DIR}/protocols/wlr-output-management-unstable-v1.xml"
	# KDE's appmenu protocol (plasma-wayland-protocols), kept in this tree for the same reason.
	"${CMAKE_CURRENT_LIST_DIR}/protocols/appmenu.xml"
	# KDE's output device and output management protocols (plasma-wayland-protocols): the modes of a display on KWin.
	"${CMAKE_CURRENT_LIST_DIR}/protocols/kde-output-device-v2.xml"
	"${CMAKE_CURRENT_LIST_DIR}/protocols/kde-output-management-v2.xml"
	# Likewise KDE's server-decoration-palette (the colours of the compositor's frame).
	"${CMAKE_CURRENT_LIST_DIR}/protocols/server-decoration-palette.xml"
	# KDE's plasma-shell (task-bar and switcher exclusion), described in this tree; see protocols/README.md.
	"${CMAKE_CURRENT_LIST_DIR}/protocols/plasma-shell.xml"
	# wlr-foreign-toplevel-management (wlroots): which toplevel of another client is activated.
	"${CMAKE_CURRENT_LIST_DIR}/protocols/wlr-foreign-toplevel-management-unstable-v1.xml"
	# Likewise wlr-layer-shell (wlroots).
	"${CMAKE_CURRENT_LIST_DIR}/protocols/wlr-layer-shell-unstable-v1.xml"
	# xdg-toplevel-icon (wayland-protocols 1.34), kept in this tree so older systems still build the backend.
	"${CMAKE_CURRENT_LIST_DIR}/protocols/xdg-toplevel-icon-v1.xml"
	# The following staging protocols are vendored for the same reason. See protocols/README.md.
	"${CMAKE_CURRENT_LIST_DIR}/protocols/color-management-v1.xml"
	"${CMAKE_CURRENT_LIST_DIR}/protocols/color-representation-v1.xml"
	"${CMAKE_CURRENT_LIST_DIR}/protocols/xdg-session-management-v1.xml"
	# pointer-warp-v1 (wayland-protocols 1.50), kept in this tree so older systems still build the backend.
	"${CMAKE_CURRENT_LIST_DIR}/protocols/pointer-warp-v1.xml"
	# cursor-shape-v1 refers to the tablet tool interface of tablet-v2, so its table needs that one linked in.
	"${WAYLAND_PROTOCOLS_DIR}/unstable/tablet/tablet-unstable-v2.xml"
	"${CMAKE_CURRENT_LIST_DIR}/protocols/cursor-shape-v1.xml"
	"${CMAKE_CURRENT_LIST_DIR}/protocols/xdg-dialog-v1.xml"
	"${CMAKE_CURRENT_LIST_DIR}/protocols/xdg-system-bell-v1.xml"
	"${CMAKE_CURRENT_LIST_DIR}/protocols/alpha-modifier-v1.xml"
	"${CMAKE_CURRENT_LIST_DIR}/protocols/xdg-toplevel-tag-v1.xml"
	"${CMAKE_CURRENT_LIST_DIR}/protocols/idle-inhibit-unstable-v1.xml"
	# Render protocols: DMA-BUF buffer negotiation, explicit synchronization and the
	# refresh-cycle barrier. Kept here so older wayland-protocols releases still build.
	"${CMAKE_CURRENT_LIST_DIR}/protocols/linux-dmabuf-v1.xml"
	"${CMAKE_CURRENT_LIST_DIR}/protocols/linux-drm-syncobj-v1.xml"
	"${CMAKE_CURRENT_LIST_DIR}/protocols/fifo-v1.xml"
	# The following protocols are vendored so that the backends build on systems with older
	# wayland-protocols releases. See protocols/README.md.
	"${CMAKE_CURRENT_LIST_DIR}/protocols/content-type-v1.xml"
	"${CMAKE_CURRENT_LIST_DIR}/protocols/input-timestamps-unstable-v1.xml"
	"${CMAKE_CURRENT_LIST_DIR}/protocols/keyboard-shortcuts-inhibit-unstable-v1.xml")

set(WAYLAND_PROTOCOLS_USABLE TRUE)
foreach (protocol ${WAYLAND_PROTOCOL_FILES})
	if (NOT EXISTS "${protocol}")
		set(WAYLAND_PROTOCOLS_USABLE FALSE)
	endif ()
endforeach ()
if (NOT (WAYLAND_CLIENT_FOUND AND WAYLAND_CURSOR_FOUND AND XKBCOMMON_FOUND AND WAYLAND_SCANNER_EXECUTABLE))
	set(WAYLAND_PROTOCOLS_USABLE FALSE)
endif ()

# Generated as .m: the frameworks' C flags pre-include Foundation or CoreFoundation.
function (wayland_protocol_sources variable directory)
	set(sources)
	foreach (protocol ${WAYLAND_PROTOCOL_FILES})
		get_filename_component(protocol_name "${protocol}" NAME_WE)
		set(protocol_source "${directory}/${protocol_name}-protocol.m")
		add_custom_command(
			OUTPUT "${protocol_source}"
			COMMAND ${CMAKE_COMMAND} -E make_directory "${directory}"
			COMMAND "${WAYLAND_SCANNER_EXECUTABLE}" private-code "${protocol}" "${protocol_source}"
			DEPENDS "${protocol}"
		)
		list(APPEND sources "${protocol_source}")
	endforeach ()
	set(${variable} ${sources} PARENT_SCOPE)
endfunction ()
