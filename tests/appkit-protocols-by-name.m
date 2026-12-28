// CFLAGS: -framework Foundation -framework AppKit
// AppKit's public protocols can be looked up by name. Nothing here uses @protocol() or adopts one of them,
// because that would put it into this program.
// Build with -framework Foundation -framework AppKit. Prints PASS, or the failures with a non-zero exit status.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>

static const char *const names[] = {
    "NSAccessibilityButton",
    "NSAccessibilityCheckBox",
    "NSAccessibilityCustomRotorItemSearchDelegate",
    "NSAccessibilityElementLoading",
    "NSAccessibilityGroup",
    "NSAccessibilityImage",
    "NSAccessibilityNavigableStaticText",
    "NSAccessibilityProgressIndicator",
    "NSAccessibilityRadioButton",
    "NSAccessibilitySlider",
    "NSAccessibilityStaticText",
    "NSAccessibilityStepper",
    "NSAccessibilitySwitch",
    "NSCollectionLayoutContainer",
    "NSCollectionLayoutEnvironment",
    "NSCollectionLayoutVisibleItem",
    "NSCollectionViewDataSource",
    "NSComboBoxCellDataSource",
    "NSComboBoxDataSource",
    "NSDraggingSource",
    "NSFilePromiseProviderDelegate",
    "NSGestureRecognizerDelegate",
    "NSGlyphStorage",
    "NSImageDelegate",
    "NSMatrixDelegate",
    "NSMenuDelegate",
    "NSSoundDelegate",
    "NSStackViewDelegate",
    "NSTextAttachmentLayout",
    "NSTextDelegate",
    "NSTextFinderClient",
    "NSTextInputClient",
    "NSTextStorageDelegate",
    "NSToolbarItemValidation",
    "NSTouchBarDelegate",
    "NSViewControllerPresentationAnimator",
    "NSViewToolTipOwner",
    "NSWindowDelegate",
    "NSWindowRestoration",
};

int main(void)
{
    int failures = 0;

    [NSApplication class]; // keeps AppKit linked
    for (size_t i = 0; i < sizeof(names) / sizeof(*names); i++) {
        Protocol *protocol = objc_getProtocol(names[i]);
        if (protocol == NULL || strcmp(protocol_getName(protocol), names[i]) != 0) {
            printf("FAIL: no protocol %s\n", names[i]);
            failures++;
        }
    }

    // What a program written without the headers does to make a menu delegate.
    Class cls = objc_allocateClassPair([NSObject class], "ByNameMenuDelegate", 0);
    Protocol *menuDelegate = objc_getProtocol("NSMenuDelegate");
    if (menuDelegate == NULL || !class_addProtocol(cls, menuDelegate)) {
        printf("FAIL: a class cannot adopt NSMenuDelegate at run time\n");
        failures++;
    } else if (protocol_getMethodDescription(menuDelegate, sel_registerName("menuWillOpen:"), NO, YES).name == NULL) {
        printf("FAIL: NSMenuDelegate does not have menuWillOpen:\n");
        failures++;
    }

    printf(failures ? "%d failure(s)\n" : "PASS\n", failures);
    return failures != 0;
}
