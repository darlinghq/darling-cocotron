# CoreGraphics Wayland backend. CGS.m selects a backend by NSPriority and +isAvailable;
# the Wayland one answers with WaylandBackendSelected() (see CGSConnectionWayland.h).
#
# libwayland-client, libwayland-egl and libxkbcommon are loaded with dlopen()
# only when the backend is selected, so building needs just their headers,
# wayland-scanner and the protocol files. It is skipped when any is missing.
# 1.20 added wl_proxy_marshal_array_flags.

include(${CMAKE_CURRENT_SOURCE_DIR}/../WaylandSupport/WaylandProtocols.cmake)
pkg_check_modules(WAYLAND_EGL wayland-egl)
# Global shortcuts are offered through the host's xdg-desktop-portal over D-Bus, using the dbus
# wrapper library of the native libdbus-1 (as AppKit's portal integrations do).
pkg_check_modules(PC_DBUS REQUIRED dbus-1)

if (WAYLAND_PROTOCOLS_USABLE AND WAYLAND_EGL_FOUND)
	wayland_protocol_sources(CG_WAYLAND_PROTOCOL_SOURCES "${CMAKE_CURRENT_BINARY_DIR}")

	add_backend(Wayland
		SOURCES
			${CG_WAYLAND_BACKEND_SOURCES}
			# Dead keys and Compose sequences, shared with the X11 backend.
			../CGSKeyCompose.m
			# Shared with AppKit's Wayland backend: a dlopen() shim over
			# Foundation and elfcalls with no AppKit dependency of its own.
			../WaylandSupport/WaylandLibrary.m
			../WaylandSupport/WaylandColor.m
			../WaylandSupport/WaylandRender.m
			${CG_WAYLAND_PROTOCOL_SOURCES}
		INFO_PLIST
			Info.plist
		DEPENDENCIES
			objc
			system
			CoreFoundation
			Foundation
			CoreGraphics
			IOKit
			dbus
			IOSurface
	)
	target_include_directories(Wayland_cgbackend PRIVATE
		../WaylandSupport
		${CMAKE_SOURCE_DIR}/src/startup/mldr/elfcalls
		${WAYLAND_CLIENT_INCLUDE_DIRS}
		${WAYLAND_CURSOR_INCLUDE_DIRS}
		${WAYLAND_EGL_INCLUDE_DIRS}
		${XKBCOMMON_INCLUDE_DIRS}
		${PC_DBUS_INCLUDE_DIRS}
	)

	# The ppc slice (cmake/darling_ppc.cmake): the same sources, from the copy the directory above makes. libwayland-client,
	# libwayland-cursor, libwayland-egl and libxkbcommon are loaded with dlopen() through elf_calls, so nothing is linked;
	# their headers are the host's, after the SDK's. The portal shortcuts talk to D-Bus through its wrapper library.
	if (DARLING_PPC)
		set(cg_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/cocotron/CoreGraphics/ppc-mirror/coregraphics")
		set(cf_ppc_mirror_dir "${CMAKE_BINARY_DIR}/src/external/corefoundation/ppc-mirror")
		set(fnd_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/foundation/ppc-mirror/foundation")
		set(o2_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/cocotron/Onyx2D/ppc-mirror/onyx2d")
		set(wayland_cgbackend_ppc_sources "")
		foreach (source IN LISTS CG_WAYLAND_BACKEND_SOURCES)
			list(APPEND wayland_cgbackend_ppc_sources "${cg_ppc_mirror}/Wayland.backend/${source}")
		endforeach ()
		foreach (source IN ITEMS CGSKeyCompose.m WaylandSupport/WaylandLibrary.m WaylandSupport/WaylandColor.m
				WaylandSupport/WaylandRender.m)
			list(APPEND wayland_cgbackend_ppc_sources "${cg_ppc_mirror}/${source}")
		endforeach ()
		set(wayland_cgbackend_host_ppc_include_options -idirafter /usr/include)
		foreach (dir IN LISTS WAYLAND_CLIENT_INCLUDE_DIRS WAYLAND_CURSOR_INCLUDE_DIRS WAYLAND_EGL_INCLUDE_DIRS
				XKBCOMMON_INCLUDE_DIRS PC_DBUS_INCLUDE_DIRS)
			list(APPEND wayland_cgbackend_host_ppc_include_options -idirafter "${dir}")
		endforeach ()
		darling_ppc_library(Wayland_cgbackend
			SOURCES ${wayland_cgbackend_ppc_sources} ${CG_WAYLAND_PROTOCOL_SOURCES}
			COMPILE_DEPENDS "${cg_ppc_mirror}.stamp" "${cf_ppc_mirror_dir}/corefoundation.stamp" "${fnd_ppc_mirror}.stamp"
				"${o2_ppc_mirror}.stamp"
			DEFINITIONS -DDEPLOYMENT_TARGET_MACOSX=1 -D__CONSTANT_CFSTRINGS__=1 -D__CONSTANT_STRINGS__=1
				-DOBJC_OLD_DISPATCH_PROTOTYPES=1
			INCLUDE_DIRECTORIES
				"${cg_ppc_mirror}/Wayland.backend" "${cg_ppc_mirror}/WaylandSupport" "${cg_ppc_mirror}" "${cg_ppc_mirror}/include"
				"${cg_ppc_mirror}/include/CoreGraphics" "${o2_ppc_mirror}/include" "${o2_ppc_mirror}/include/Onyx2D"
				"${CMAKE_SOURCE_DIR}/src/startup/mldr/elfcalls"
				"${cf_ppc_mirror_dir}/corefoundation" "${cf_ppc_mirror_dir}/corefoundation/include"
				"${fnd_ppc_mirror}/include" "${fnd_ppc_mirror}/include/Foundation"
			COMPILE_OPTIONS
				-x objective-c -fnext-runtime -fobjc-exceptions -fconstant-cfstrings
				-include math.h -include stdlib.h -include CoreFoundation/CoreFoundation.h -include Foundation/Foundation.h
				${wayland_cgbackend_host_ppc_include_options}
			OUTPUT_NAME Wayland
			INSTALL_NAME /System/Library/Frameworks/CoreGraphics.framework/Versions/A/Resources/Backends/Wayland.backend/Contents/MacOS/Wayland
			LIBRARIES system CoreFoundation objc Foundation CoreGraphics dbus IOKit
			STATIC_LIBGCC)
		darling_ppc_merge(Wayland_cgbackend Wayland_cgbackend)
		add_dependencies(Wayland_cgbackend_ppc coregraphics_ppc_mirror_target onyx2d_ppc_mirror_target cf_ppc_mirror
			foundation_ppc_mirror_target)
	endif ()
else ()
	message(STATUS "CoreGraphics: not building the Wayland backend (needs "
		"wayland-client >= 1.20, wayland-cursor, wayland-egl, xkbcommon and "
		"wayland-protocols headers and wayland-scanner)")
endif ()
