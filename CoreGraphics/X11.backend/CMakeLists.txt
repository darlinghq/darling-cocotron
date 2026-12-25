# Dead keys and Compose sequences are read from the Compose table by libxkbcommon, which is loaded with
# dlopen() (only its headers are needed here). Without them Xlib's input method composes, as before.
find_package(PkgConfig)
pkg_check_modules(XKBCOMMON xkbcommon)
set(X11_BACKEND_KEY_COMPOSE)
if (XKBCOMMON_FOUND)
	set(X11_BACKEND_KEY_COMPOSE ../CGSKeyCompose.m)
endif ()

add_backend(X11
	SOURCES
		CGSConnectionX11.m
		CGSX11Keyboard.m
		CGSX11Pointer.m
		CGSX11Selection.m
		CGSX11Drag.m
		CGSX11InputMethod.m
		CGSX11Touch.m
		CGSX11Tablet.m
		CGSWindowX11.m
		CGSSurfaceX11.m
		${X11_BACKEND_KEY_COMPOSE}
	INFO_PLIST
		Info.plist
	DEPENDENCIES
		objc
		system
		CoreFoundation
		Foundation
		CoreGraphics
		OpenGL
		# native libraries
		X11
		Xext
		Xi
		XRandR
		Xcursor
		fontconfig
		xkbfile
)

# On an arm64 host, Darling's arm64 code calls the host's Xlib directly, with the Linux AAPCS64 stack layout
# (CGSWindowX11.m). On an x86_64 host, arm64 code reaches Xlib through mldr's bridge, which takes the Apple layout.
if (CMAKE_SYSTEM_PROCESSOR MATCHES "aarch64|arm64")
	target_compile_definitions(X11_cgbackend PRIVATE DARLING_HOST_XLIB_AAPCS64=1)
endif ()

if (XKBCOMMON_FOUND)
	target_include_directories(X11_cgbackend PRIVATE
		${CMAKE_SOURCE_DIR}/src/startup/mldr/elfcalls
		${XKBCOMMON_INCLUDE_DIRS}
	)
	target_compile_definitions(X11_cgbackend PRIVATE CGS_HAVE_KEY_COMPOSE=1)
endif ()

# The ppc slice is built and merged from the directory above (darling_ppc_merge()); the link here ends with the merge too
if (DARLING_PPC AND COMMAND darling_ppc_merge_after_link)
	darling_ppc_merge_after_link(X11_cgbackend X11_cgbackend)
endif ()
