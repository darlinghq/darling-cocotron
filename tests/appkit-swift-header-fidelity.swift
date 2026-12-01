// A typecheck regression: AppKit declarations that Swift code written for macOS relies on.
//
//     swiftc -typecheck appkit-swift-header-fidelity.swift
//
// against an SDK that provides the AppKit Clang module built from this tree's headers. Each section fails to typecheck
// without the matching header change.
import AppKit

// NSWindowController.windowNibName is nullable: subclasses override it as NSNib.Name?.
final class NoNibController: NSWindowController {
    override var windowNibName: NSNib.Name? { nil }
}

// runAnimationGroup's block is non-escaping and receives a non-optional context, so it can use self without a capture list.
final class Animator {
    var iterations = 0
    func run() {
        NSAnimationContext.runAnimationGroup { context in
            context.allowsImplicitAnimation = false
            iterations += 1
        }
    }
    func runWithHandler() {
        NSAnimationContext.runAnimationGroup({ context in
            context.allowsImplicitAnimation = false
            iterations += 1
        }, completionHandler: nil)
    }
}
// current is non-optional (a type inferred from it is NSAnimationContext, not NSAnimationContext?).
let context = NSAnimationContext.current
context.allowsImplicitAnimation = false

// NSFontDescriptor.object(forKey:) takes an attribute name, so the typed constants work.
func featureSettings(of font: NSFont) -> Any? {
    font.fontDescriptor.object(forKey: .featureSettings)
}

// -[NSImage CGImageForProposedRect:context:hints:] does not retain its result, so Swift sees CGImage?, not Unmanaged<CGImage>?.
func cgImage(of image: NSImage) -> CGImage? {
    var rect = CGRect(x: 0, y: 0, width: 1, height: 1)
    return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
}

// NSViewController.view is null_resettable: it is an implicitly unwrapped NSView and can be tested.
func hostedView(of controller: NSViewController) -> NSView? {
    guard let view = controller.view else { return nil }
    return view
}
