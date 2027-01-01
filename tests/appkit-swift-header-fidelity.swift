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

// NSFontDescriptor.object(forKey:) takes an attribute name, so the typed constants work, and answers Any?.
func featureSettings(of font: NSFont) -> Any? {
    let settings: Any? = font.fontDescriptor.object(forKey: .featureSettings)
    return settings
}

// -[NSImage CGImageForProposedRect:context:hints:] does not retain its result, so Swift sees CGImage?, not Unmanaged<CGImage>?.
func cgImage(of image: NSImage) -> CGImage? {
    var rect = CGRect(x: 0, y: 0, width: 1, height: 1)
    return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
}

// NSViewController.view is null_resettable: Swift imports it as an implicitly unwrapped NSView, which code written for a
// non-optional view and code that tests it for nil both accept. Going through an Optional constant typechecks against
// an SDK where the view is non-optional too (macOS 26's).
func hostedView(of controller: NSViewController) -> NSView? {
    let hosted: NSView? = controller.view
    guard let view = hosted else { return nil }
    return view
}

// -[NSAttributedString enumerateAttribute:inRange:options:usingBlock:] is Foundation's: AppKit must not declare it again
// without nullability, which makes the block's stop pointer optional.
func stopAtFirstLink(in string: NSAttributedString) {
    string.enumerateAttribute(.link, in: NSRange(location: 0, length: string.length), options: []) { _, _, stop in
        stop.pointee = true
    }
}
