import AppKit
import Testing
@testable import Turnstile

/// Promises text and takes far too long to hand it over, like an item still coming from another device.
private final class SlowOwner: NSObject, NSPasteboardItemDataProvider {
    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        Thread.sleep(forTimeInterval: 2)
    }
}

/// One at a time: they share the clipboard history.
@MainActor @Suite(.serialized) struct ClipboardTests {
    @Test func aStuckClipboardDoesNotFreezeTheApp() {
        let owner = SlowOwner(), item = NSPasteboardItem()
        item.setDataProvider(owner, forTypes: [.string])
        let board = NSPasteboard.withUniqueName()
        board.writeObjects([item])
        Clipboard.board = board
        defer { Clipboard.setEnabled(false); Clipboard.board = .general }

        let start = Date()
        Clipboard.setEnabled(true)
        _ = Clipboard.slices()
        #expect(Date().timeIntervalSince(start) < 0.5)
    }

    @Test func aFreshCopyIsThereWhenTheRingOpens() async throws {
        let board = NSPasteboard.withUniqueName()
        // The stuck read of the other test has to end first.
        try await Task.sleep(for: .seconds(2.5))
        Clipboard.board = board
        defer { Clipboard.setEnabled(false); Clipboard.board = .general }
        Clipboard.setEnabled(true)
        try await Task.sleep(for: .seconds(0.3)) // the first read reports back
        board.clearContents()
        board.setString("first", forType: .string)
        #expect(Clipboard.slices().first?.paste == "first")
        board.clearContents()
        board.setString("secret", forType: .string)
        board.setString("", forType: .init("org.nspasteboard.ConcealedType"))
        #expect(Clipboard.slices().map(\.paste) == ["first"])
    }
}
