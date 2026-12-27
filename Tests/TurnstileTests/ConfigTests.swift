import Foundation
import Testing
@testable import Turnstile
import TurnstileCore

/// A config path in a fresh folder, optionally holding `contents`.
private func configFile(_ contents: String? = nil) throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("turnstile-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let url = dir.appendingPathComponent("config.json")
    try contents?.write(to: url, atomically: true, encoding: .utf8)
    return url
}

@Test func firstRunWritesDefaultsThatLoadBack() throws {
    let url = try configFile()
    #expect(Config.load(from: url) == Config.defaults)
    #expect(try JSONDecoder().decode(Config.self, from: Data(contentsOf: url)) == Config.defaults)
}

@Test func v1FileKeepsItsSlicesAndIsBackedUp() throws {
    let old = #"{"slices":[{"title":"Mine","app":"com.example.mine"}]}"#
    let url = try configFile(old)
    let c = Config.load(from: url)
    #expect(c.rings.first?.slices?.map(\.title) == ["Mine"])
    #expect(c.version == Config.currentVersion)
    #expect(try String(contentsOf: url.appendingPathExtension("bak"), encoding: .utf8) == old)
}

@Test func olderRingsFileGainsNewRingsOnlyOnce() throws {
    let url = try configFile(#"{"rings":[{"name":"Mine","slices":[]}],"lockSeconds":1.5}"#)
    let once = Config.load(from: url)
    #expect(once.rings.first?.name == "Mine")
    #expect(once.lockSeconds == 1.5)
    #expect(once.rings.contains { $0.clipboard == true })
    #expect(Config.load(from: url) == once)
}

@Test func everyBrokenFileIsKept() throws {
    let url = try configFile("first typo")
    #expect(Config.load(from: url) == Config.defaults)
    #expect(try String(contentsOf: url, encoding: .utf8) == "first typo") // loading alone never overwrites it
    try "second typo".write(to: url, atomically: true, encoding: .utf8)
    _ = Config.load(from: url)
    #expect(try String(contentsOf: url.appendingPathExtension("broken"), encoding: .utf8) == "first typo")
    #expect(try String(contentsOf: url.appendingPathExtension("broken-2"), encoding: .utf8) == "second typo")
}

@Test func everyDefaultSliceIsUsable() {
    for slice in Config.defaults.rings.flatMap({ $0.slices ?? [] }) {
        #expect(!slice.value.isEmpty, "\(slice.title)")
        if let op = slice.adjust { #expect(AdjustOp(rawValue: op) != nil, "\(slice.title)") }
        if let keys = slice.keys { #expect(Keystroke(keys) != nil, "\(slice.title)") }
    }
}

/// Once crashed the app: a selection left pointing at a slice that isn't there.
@Test func ringModelNeverReadsPastItsSlices() {
    let model = RingModel()
    model.haptics = false
    model.rings = [Ring(name: "Full", slices: [Slice(title: "A"), Slice(title: "B")]), Ring(name: "Empty", slices: [])]
    model.start(frontmost: nil)
    model.selected = 1
    #expect(model.selectedSlice?.title == "B")
    model.cycle(1)
    #expect(model.selected == nil)
    model.selected = 5
    #expect(model.selectedSlice == nil)
    #expect(model.title == "Empty" && model.hint == "empty")
}

@Test func eachSidebarSectionReordersOnlyItsOwnRings() {
    // general rings a, b, c at 0, 2, 3; an app ring X sits between them
    #expect(reordered(["a", "X", "b", "c"], slots: [0, 2, 3], from: [2], to: 0) == ["c", "X", "a", "b"])
    #expect(reordered(["a", "X", "b", "c"], slots: [1], from: [0], to: 1) == ["a", "X", "b", "c"])
}

@Test func version2FileGainsOnlyTheAdjustRing() throws {
    let url = try configFile(#"{"version":2,"rings":[{"name":"Mine","slices":[]}]}"#)
    let c = Config.load(from: url)
    #expect(c.rings.map(\.name) == ["Mine", "Adjust"])
    #expect(Config.load(from: url) == c)
    #expect(FileManager.default.fileExists(atPath: url.appendingPathExtension("before-v3").path))
}

@Test func customAdjustNeedsSomethingToDo() throws {
    var s = Slice(title: "Brush", adjust: "custom")
    #expect(s.adjustment == nil)
    s.turnRight = "]"
    #expect(s.adjustment == .custom && s.turnKind == .keys)
    s.turnAction = "shell"
    #expect(try JSONDecoder().decode(Slice.self, from: JSONEncoder().encode(s)) == s)
    s.setKind(.app)
    #expect(s.turnRight == nil && s.turnAction == nil && s.adjustment == nil)
    #expect(Slice(title: "Zoom", adjust: "zoom").adjustment == .zoom)
    #expect(Slice(title: "Newer", adjust: "something new").adjustment == nil)
}

@Test func aBrokenFileIsCopiedOnceNotOnEveryLaunch() throws {
    let url = try configFile("typo")
    for _ in 0..<3 { _ = Config.load(from: url) }
    #expect(try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path).sorted() == ["config.json", "config.json.broken"])
}

@Test func aSliceIsRenamedToMatchUnlessItHasItsOwnName() {
    var s = Slice(title: "Left Half", symbol: "rectangle.lefthalf.filled", window: "left")
    s.following { $0.window = "maximize" }
    #expect(s.title == "Maximize" && s.symbol == "arrow.up.left.and.arrow.down.right")
    s.following { $0.setKind(.adjust) }
    #expect(s.title == "Scroll" && s.symbol == "arrow.up.and.down")
    s.following { $0.adjust = "backlight" }
    #expect(s.title == "Keyboard backlight" && s.symbol == "light.max")
    s.following { $0.setKind(.app) } // so choosing the app can name it and bring its own icon
    #expect(s.title == "New Slice" && s.symbol == nil)
    s = Slice(title: "Mine", symbol: "star", adjust: "scroll")
    s.following { $0.adjust = "zoom" }
    #expect(s.title == "Mine" && s.symbol == "star")
}

@Test func aFileWithAMistakeIsNotReadable() throws {
    #expect(try !Config.isReadable(at: configFile("{ typo")))
    #expect(try !Config.isReadable(at: configFile()))
    #expect(try Config.isReadable(at: configFile(#"{"rings":[]}"#)))
    #expect(try Config.isReadable(at: configFile(#"{"slices":[]}"#)))
}
