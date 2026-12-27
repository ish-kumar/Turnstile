import AppKit
import SwiftUI

/// A short message near the bottom of the screen the pointer is on. Never takes focus or clicks.
enum Toast {
    private static var panel: NSPanel?
    private static var hide: DispatchWorkItem?

    static func show(_ text: String) {
        hide?.cancel()
        panel?.orderOut(nil)
        let message = HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text)
        }.padding(.horizontal, 16).padding(.vertical, 10)
        // Measured on one line first: a hosting view can't report the height of text that wraps at a maximum width.
        // It measures at 1x, half a point short on a Retina screen, which is enough to cut the last word: hence the 1.
        let width = min(NSHostingView(rootView: message.fixedSize()).fittingSize.width + 1, 450)
        let host = NSHostingView(rootView: message.frame(width: width)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18)))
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
        let item = DispatchWorkItem { p.orderOut(nil) }
        hide = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: item)
    }
}
