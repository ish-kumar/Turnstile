import AppKit
import SwiftUI

/// A short message near the bottom of the screen the pointer is on. Never takes focus or clicks.
enum Toast {
    private static var panel: NSPanel?
    private static var hide: DispatchWorkItem?

    static func dismiss() {
        hide?.cancel()
        panel?.orderOut(nil)
    }

    /// `stays`: until `dismiss()` or the next message, instead of 3 seconds.
    static func show(_ text: String, symbol: String = "exclamationmark.triangle.fill", stays: Bool = false) {
        dismiss()
        let host = NSHostingView(rootView:
            Label(text, systemImage: symbol)
                .lineLimit(3).frame(maxWidth: 420).fixedSize()
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule()))
        let mouse = NSEvent.mouseLocation
        guard let area = (NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.screens.first)?.visibleFrame
        else { return }
        let size = host.fittingSize
        let p = NSPanel(contentRect: NSRect(x: area.midX - size.width / 2, y: area.minY + 80, width: size.width, height: size.height),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isReleasedWhenClosed = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = .popUpMenu
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        p.contentView = host
        p.orderFrontRegardless()
        NSAccessibility.post(element: p, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        panel = p
        if stays { return }
        let item = DispatchWorkItem { p.orderOut(nil) }
        hide = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: item)
    }
}
