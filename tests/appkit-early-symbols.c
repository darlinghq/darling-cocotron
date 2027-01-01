/*
 * Copyright (C) 2026 Lubos Dolezel
 *
 * Licensed under the MIT license, the same as the rest of this project.
 */

#include <dlfcn.h>
#include <stdio.h>

static const char *const symbols[] = {
    "NSApplicationFileType",
    "NSAttachmentAttributeName",
    "NSBackgroundColorAttributeName",
    "NSBackgroundColorDocumentAttribute",
    "NSBaselineOffsetAttributeName",
    "NSCharacterEncodingDocumentAttribute",
    "NSCharacterEncodingDocumentOption",
    "NSCharacterShapeAttributeName",
    "NSConvertGlyphsToPackedGlyphs",
    "NSCountWindowsForContext",
    "NSDefaultAttributesDocumentOption",
    "NSDefaultTabIntervalDocumentAttribute",
    "NSDirectoryFileType",
    "NSDocumentTypeDocumentAttribute",
    "NSDocumentTypeDocumentOption",
    "NSExpansionAttributeName",
    "NSFilesystemFileType",
    "NSFontAttributeName",
    "NSForegroundColorAttributeName",
    "NSGetWindowServerMemory",
    "NSHTMLTextDocumentType",
    "NSHyphenationFactorDocumentAttribute",
    "NSInterfaceStyleDefault",
    "NSKernAttributeName",
    "NSLigatureAttributeName",
    "NSLinkAttributeName",
    "NSObliquenessAttributeName",
    "NSPaperSizeDocumentAttribute",
    "NSParagraphStyleAttributeName",
    "NSPlainFileType",
    "NSPlainTextDocumentType",
    "NSRTFDTextDocumentType",
    "NSRTFTextDocumentType",
    "NSReadOnlyDocumentAttribute",
    "NSReadPixel",
    "NSRunAlertPanelRelativeToWindow",
    "NSRunCriticalAlertPanelRelativeToWindow",
    "NSRunInformationalAlertPanelRelativeToWindow",
    "NSShadowAttributeName",
    "NSShellCommandFileType",
    "NSStrikethroughColorAttributeName",
    "NSStrikethroughStyleAttributeName",
    "NSStrokeColorAttributeName",
    "NSStrokeWidthAttributeName",
    "NSTabColumnTerminatorsAttributeName",
    "NSTextListMarkerBox",
    "NSTextListMarkerCheck",
    "NSTextListMarkerCircle",
    "NSTextListMarkerDecimal",
    "NSTextListMarkerDiamond",
    "NSTextListMarkerDisc",
    "NSTextListMarkerHyphen",
    "NSTextListMarkerLowercaseAlpha",
    "NSTextListMarkerLowercaseHexadecimal",
    "NSTextListMarkerLowercaseLatin",
    "NSTextListMarkerLowercaseRoman",
    "NSTextListMarkerOctal",
    "NSTextListMarkerSquare",
    "NSTextListMarkerUppercaseAlpha",
    "NSTextListMarkerUppercaseHexadecimal",
    "NSTextListMarkerUppercaseLatin",
    "NSTextListMarkerUppercaseRoman",
    "NSTextStorageDidProcessEditingNotification",
    "NSTextStorageWillProcessEditingNotification",
    "NSUnderlineByWordMask",
    "NSUnderlineColorAttributeName",
    "NSUnderlineStrikethroughMask",
    "NSUnderlineStyleAttributeName",
    "NSViewModeDocumentAttribute",
    "NSViewSizeDocumentAttribute",
    "NSViewZoomDocumentAttribute",
    "NSWindowListForContext",
    "NSWorkspaceCompressOperation",
    "NSWorkspaceDecompressOperation",
    "NSWorkspaceDecryptOperation",
    "NSWorkspaceDestroyOperation",
    "NSWorkspaceEncryptOperation",
    "NSWorkspaceLinkOperation",
};

int main(void)
{
    void *appkit = dlopen("/System/Library/Frameworks/AppKit.framework/AppKit", RTLD_LAZY);
    int failures = 0;

    if (appkit == NULL) {
        fprintf(stderr, "FAIL dlopen: %s\n", dlerror());
        return 1;
    }

    for (unsigned i = 0; i < sizeof(symbols) / sizeof(symbols[0]); i++) {
        if (dlsym(appkit, symbols[i]) == NULL) {
            printf("MISSING %s\n", symbols[i]);
            failures++;
        }
    }

    printf(failures == 0 ? "PASS: all early AppKit exports resolve\n"
                         : "FAIL: %d early AppKit exports are missing\n",
           failures);
    return failures != 0;
}
