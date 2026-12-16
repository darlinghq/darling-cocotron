project(Onyx2D)

include(darling_framework)

remove_sdk_framework(Onyx2D)

set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} \
	-include math.h \
	-include stdlib.h \
	-include CoreFoundation/CoreFoundation.h \
	-include Foundation/Foundation.h \
	-Wno-nonportable-include-path \
	-Wno-deprecated-objc-isa-usage \
	-mmacosx-version-min=10.10"
)

find_package(Freetype REQUIRED)
find_package(PNG REQUIRED)
find_package(TIFF REQUIRED)
find_package(JPEG REQUIRED)
find_package(GIF REQUIRED)

find_package(PkgConfig REQUIRED)
pkg_check_modules(PC_FONTCONFIG fontconfig)

include_directories(
	${CMAKE_SOURCE_DIR}/src/external/icu/icuSources/i18n
	${CMAKE_SOURCE_DIR}/src/external/icu/icuSources/common

	${CMAKE_CURRENT_SOURCE_DIR}
	${CMAKE_CURRENT_SOURCE_DIR}/..
	${CMAKE_CURRENT_SOURCE_DIR}/../CoreText

	${FREETYPE_INCLUDE_DIRS}
	${PNG_INCLUDE_DIRS}
	${TIFF_INCLUDE_DIRS}
	${JPEG_INCLUDE_DIRS}
	${GIF_INCLUDE_DIRS}
	${PC_FONTCONFIG_INCLUDE_DIRS}
)

set(Onyx2D_sources
	O2AffineTransform.m
	O2argb32f.m
	O2argb8u.m
	O2BitmapContext.m
	O2ClipMask.m
	O2ClipPhase.m
	O2ClipState.m
	O2Color.m
	O2ColorConversion.m
	O2ColorICC.m
	O2ColorSpace.m
	O2ColorSpace+PDF.m
	O2Context_builtin.m
	O2Context_builtin_FT.m
	O2Context_distill.m
	O2Context.m
	O2DataConsumer.m
	O2DataProvider.m
	O2Decoder_TIFF.m
	O2Encoder_BMP.m
	O2Encoder_GIF.m
	O2Encoder_JPG.m
	O2EncoderPixels.m
	O2Encoder_PNG.m
	O2Encoder_TIFF.m
	O2Encoding.m
	O2EXIFDecoder.m
	O2Font_freetype.m
	O2Font.m
	O2Font+PDF.m
	# O2Font_ttf.m
	O2Function.m
	O2Function+PDF.m
	O2Geometry.m
	O2GlyphStencil.m
	O2GraphicsState.m
	O2ImageDecoder_JPEG_libjpeg.m
	O2ImageDecoder.m
	O2ImageDestination.m
	O2Image.m
	O2Image+PDF.m
	O2ImageSource_BMP.m
	O2ImageSource_GIF.m
	O2ImageSource_ICNS.m
	O2ImageSource_JPEG.m
	O2ImageSource.m
	O2ImageSource_PNG.m
	O2ImageSource_PSD.m
	O2ImageSource_TIFF.m
	O2Layer.m
	O2LZW.m
	O2MutablePath.m
	O2Paint_axialGradient.m
	O2Paint_color.m
	O2Paint_conicGradient.m
	O2Paint_image.m
	O2Paint.m
	O2Paint_pattern.m
	O2Paint_radialGradient.m
	O2Paint_ramp.m
	O2Path.m
	O2PathDashing.m
	O2Pattern.m
	O2PDFArray.m
	O2PDFBlock.m
	O2PDFCharWidths.m
	O2PDFContentStream.m
	O2PDFContext.m
	O2PDFDictionary.m
	O2PDFDocument.m
	O2PDFFilter.m
	O2PDFFont.m
	O2PDFFunction_Type0.m
	O2PDFFunction_Type2.m
	O2PDFFunction_Type3.m
	O2PDFFunction_Type4.m
	O2PDFObject_Boolean.m
	O2PDFObject_const.m
	O2PDFObject_identifier.m
	O2PDFObject_Integer.m
	O2PDFObject.m
	O2PDFObject_Name.m
	O2PDFObject_Real.m
	O2PDFObject_R.m
	O2PDFOperators.m
	O2PDFOperatorTable.m
	O2PDFPage.m
	O2PDFScanner.m
	O2PDFStream.m
	O2PDFString.m
	O2PDFxrefEntry.m
	O2PDFxref.m
	O2Shading.m
	O2Shading+PDF.m
	O2Surface.m
	O2TIFFImageDirectory.m
	O2TTFDecoder.m
	O2zlib.m
	VGPath.m
)

set_source_files_properties(${Onyx2D_sources} LANGUAGE C)
set_source_files_properties(O2argb8u.m O2Context_builtin.m PROPERTIES
	COMPILE_OPTIONS "$<$<OR:$<CONFIG:>,$<CONFIG:Debug>>:-O2>"
)


set(FRAMEWORK_VERSION "A")

generate_sdk_framework(Onyx2D
    VERSION ${FRAMEWORK_VERSION}
    HEADER "include/Onyx2D"
)

add_framework(Onyx2D
	FAT
	CURRENT_VERSION
	PRIVATE
	SOURCES
		${Onyx2D_sources}
	VERSION ${FRAMEWORK_VERSION}
	DEPENDENCIES
		objc
		system
		CoreFoundation
		Foundation
		ColorSync
		z
		# native libraries
		FreeType
		fontconfig
		jpeg png tiff gif
)

# The ppc slice (opt-in, see cmake/darling_ppc.cmake): the same sources, built with the GCC cross toolchain from a copy
# without the annotations clang accepts and GCC does not. The host libraries (FreeType, libpng, libtiff, libjpeg,
# giflib, fontconfig) are reached through the wrap_elf wrappers (src/native), as in the other slices.
if (DARLING_PPC)
	set(o2_ppc_mirror "${CMAKE_CURRENT_BINARY_DIR}/ppc-mirror/onyx2d")
	set(cf_ppc_mirror_dir "${CMAKE_BINARY_DIR}/src/external/corefoundation/ppc-mirror")
	set(fnd_ppc_mirror "${CMAKE_BINARY_DIR}/src/external/foundation/ppc-mirror/foundation")
	set(onyx2d_ppc_sources "")
	foreach (source IN LISTS Onyx2D_sources)
		list(APPEND onyx2d_ppc_sources "${o2_ppc_mirror}/${source}")
	endforeach ()
	darling_ppc_mirror(onyx2d_ppc_mirror_target "${CMAKE_CURRENT_SOURCE_DIR}" "${o2_ppc_mirror}" BYPRODUCTS ${onyx2d_ppc_sources})
	darling_ppc_library(Onyx2D
		SOURCES ${onyx2d_ppc_sources}
		COMPILE_DEPENDS "${o2_ppc_mirror}.stamp" "${cf_ppc_mirror_dir}/corefoundation.stamp" "${fnd_ppc_mirror}.stamp"
		DEFINITIONS -DDEPLOYMENT_TARGET_MACOSX=1 -D__CONSTANT_CFSTRINGS__=1 -D__CONSTANT_STRINGS__=1
			-DOBJC_OLD_DISPATCH_PROTOTYPES=1
		INCLUDE_DIRECTORIES
			"${o2_ppc_mirror}" "${o2_ppc_mirror}/include" "${o2_ppc_mirror}/include/Onyx2D"
			"${cf_ppc_mirror_dir}/corefoundation" "${cf_ppc_mirror_dir}/corefoundation/include"
			"${fnd_ppc_mirror}/include" "${fnd_ppc_mirror}/include/Foundation"
		COMPILE_OPTIONS
			-x objective-c -fnext-runtime -fobjc-exceptions -fconstant-cfstrings
			-include math.h -include stdlib.h -include CoreFoundation/CoreFoundation.h -include Foundation/Foundation.h
		OUTPUT_NAME Onyx2D
		INSTALL_NAME /System/Library/PrivateFrameworks/Onyx2D.framework/Versions/A/Onyx2D
		LIBRARIES system launch system_notify system_asl system_dnssd system_kernel system_c system_malloc
			system_pthread platform system_dyld compiler_rt macho keymgr unwind system_m system_blocks system_info
			system_coreservices CoreFoundation objc Foundation z ColorSync
			FreeType fontconfig jpeg png tiff gif
		STATIC_LIBGCC
		# __darling_vchroot_expand is looked up weakly (the ppc slice has no virtual chroot)
		ALLOW_UNDEFINED)
	add_dependencies(Onyx2D_ppc onyx2d_ppc_mirror_target cf_ppc_mirror foundation_ppc_mirror_target)
	darling_ppc_merge(Onyx2D Onyx2D)
endif ()
