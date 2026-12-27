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
		CGSX11ScreenImage.m
		CGSX11EventInjector.m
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

# the host's shared memory calls and libXfixes are loaded at run time
target_include_directories(X11_cgbackend PRIVATE ${CMAKE_SOURCE_DIR}/src/startup/mldr/elfcalls)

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
