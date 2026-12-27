import AppKit
import SwiftUI
import UniformTypeIdentifiers
import TurnstileCore

/// Holds the config the Settings window edits. Every edit is saved and pushed to the ring straight away.
@Observable
final class ConfigStore {
    var config: Config
    var onChange: (Config) -> Void = { _ in }

    init() {
        config = Config.load()
    }
    func save() { config.save(); onChange(config) }
    /// A file with a mistake in it changes nothing: loading it would replace your rings with the defaults.
    func reload() {
        guard Config.isReadable() else {
            Config.keepBroken() // the next edit here writes over it
            return Toast.show("config.json is missing or has a mistake in it. Your rings are unchanged.")
        }
        config = Config.load()
        onChange(config)
    }
}

/// View-local state. `@State` is a macro in this SDK and its plugin ships only with Xcode, so this stands in for it.
private final class Box<T>: ObservableObject {
    @Published var value: T
    init(_ value: T) { self.value = value }
}

/// Captures the next key press in the Settings window and reports it as keystroke text.
private final class KeyRecorder: ObservableObject {
    @Published var active = false
    private var monitor: Any?
    private static weak var current: KeyRecorder?

    func toggle(_ onKeys: @escaping (String) -> Void) {
        if active { stop() } else { start(onKeys) }
    }

    private func start(_ onKeys: @escaping (String) -> Void) {
        Self.current?.stop() // only one field listens at a time
        Self.current = self
        active = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let f = e.modifierFlags
            if e.keyCode == 53, f.intersection([.command, .control, .option, .shift]).isEmpty {
                self?.stop() // a bare Esc cancels; type "escape" in the field to bind it
                return nil
            }
            if let k = Keystroke(keyCode: e.keyCode, command: f.contains(.command), shift: f.contains(.shift),
                                 option: f.contains(.option), control: f.contains(.control)) {
                onKeys(k.spec)
                self?.stop()
            }
            return nil // swallowed either way: no beep, nothing typed
        }
    }

    func stop() {
        active = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
}

/// Every SF Symbol this macOS knows, in Apple's order, read from the system's own list.
private enum SymbolCatalog {
    static let all: [String] = {
        let url = URL(fileURLWithPath: "/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/symbol_order.plist")
        guard let data = try? Data(contentsOf: url),
              let names = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String]
        else {
            log.error("could not read the SF Symbol list")
            return []
        }
        return SymbolNames.picturesFirst(names.filter { !SymbolNames.isLocaleVariant($0) })
    }()
}

private struct SymbolPicker: View {
    let pick: (String) -> Void
    @StateObject private var query = Box("")

    var body: some View {
        let names = SymbolNames.search(SymbolCatalog.all, query.value)
        VStack(spacing: 8) {
            HStack {
                TextField("Search symbols", text: $query.value, prompt: Text("Search, for example: arrow circle"))
                    .textFieldStyle(.roundedBorder).multilineTextAlignment(.leading).labelsHidden()
                    .onSubmit { if NSImage(systemSymbolName: query.value, accessibilityDescription: nil) != nil { pick(query.value) } }
                Button("Use Default") { pick("") }.help("The app's own icon, or a bolt")
            }
            if SymbolCatalog.all.isEmpty {
                Text("Couldn't read this Mac's symbol list. Type a symbol's name above and press Return.")
                    .foregroundStyle(.secondary).frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 4)], spacing: 4) {
                        ForEach(names, id: \.self) { name in
                            Button { pick(name) } label: { Image(systemName: name).font(.title3).frame(width: 36, height: 36) }
                                .buttonStyle(.borderless).help(name)
                        }
                    }
                }
                Text("\(names.count) symbols. Hover one to see its name.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(12).frame(width: 400, height: 440)
    }
}

// MARK: - App helpers

private struct AppRef: Identifiable { let id: String; let name: String }

private func appName(_ id: String) -> String {
    // Not installed: "com.google.Chrome" reads better as "Chrome".
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id.split(separator: ".").last.map(String.init) ?? id }
    return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
}

private func appIcon(_ id: String) -> NSImage {
    NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        .map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage(systemSymbolName: "app.dashed", accessibilityDescription: "Not installed")!
}

private func runningApps() -> [AppRef] {
    NSWorkspace.shared.runningApplications
        .filter { $0.activationPolicy == .regular }
        .compactMap { app in app.bundleIdentifier.map { AppRef(id: $0, name: app.localizedName ?? $0) } }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
}

private func browseForApp() -> AppRef? {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.application]
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else { return nil }
    return AppRef(id: id, name: FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
}

/// Running apps first, then a file picker for anything else.
@ViewBuilder
private func appMenuItems(_ pick: @escaping (String, String) -> Void) -> some View {
    ForEach(runningApps()) { app in Button(app.name) { pick(app.id, app.name) } }
    Divider()
    Button("Choose from Disk…") { if let app = browseForApp() { pick(app.id, app.name) } }
}

private func loadShortcuts() async -> [String] {
    await Task.detached {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        p.arguments = ["list"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
    }.value
}

extension WindowOp {
    var label: String { rawValue.reduce(into: "") { $0 += $1.isUppercase ? " \($1)" : "\($1)" }.capitalized }
}

// MARK: - Window

func makeSettingsWindow(_ store: ConfigStore, _ status: Status, ring: Int = -1) -> NSWindow {
    let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(store: store, status: status, ring: ring)))
    w.title = "Turnstile Settings"
    w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
    w.setContentSize(NSSize(width: 960, height: 660))
    w.isReleasedWhenClosed = false
    w.center()
    return w
}

/// `all` with the items at `slots` reordered among themselves: each sidebar section moves only its own rings.
func reordered<T>(_ all: [T], slots: [Int], from: IndexSet, to: Int) -> [T] {
    var group = slots.map { all[$0] }
    group.move(fromOffsets: from, toOffset: to)
    var result = all
    for (slot, item) in zip(slots, group) { result[slot] = item }
    return result
}

private enum Pane: Hashable { case general, ring(Int) }

struct SettingsView: View {
    let store: ConfigStore
    let status: Status
    @Environment(\.undoManager) private var undo
    @StateObject private var pane: Box<Pane?>
    @StateObject private var deleting = Box<Int?>(nil) // ring waiting for a delete confirmation

    /// Opens on General unless a ring is given.
    init(store: ConfigStore, status: Status, ring: Int = -1) {
        self.store = store
        self.status = status
        _pane = StateObject(wrappedValue: Box(ring < 0 ? .general : .ring(ring)))
    }

    var body: some View {
        NavigationSplitView {
            sidebar.navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } detail: {
            if case .ring(let i) = pane.value, store.config.rings.indices.contains(i) {
                RingEditor(ring: ringBinding(i),
                           onRemove: { slice, at in undoRemoval(of: slice, at: at, inRing: i) },
                           onDeleteRing: store.config.rings.count > 1 ? { deleting.value = i } : nil).id(i)
            } else {
                GeneralPane(store: store, status: status)
            }
        }
        .frame(minWidth: 860, minHeight: 600)
        .onChange(of: store.config) { store.save() }
    }

    /// Index-safe: a stale index after a delete reads and writes nothing instead of crashing.
    private func ringBinding(_ i: Int) -> Binding<Ring> {
        Binding(get: { store.config.rings.indices.contains(i) ? store.config.rings[i] : Ring(name: "") },
                set: { if store.config.rings.indices.contains(i) { store.config.rings[i] = $0 } })
    }

    private var sidebar: some View {
        // Rows carry their own copy of the ring, so a row drawn after a delete never indexes past the end.
        let rows = store.config.rings.enumerated().map { (pane: Pane.ring($0.offset), index: $0.offset, ring: $0.element) }
        return List(selection: $pane.value) {
            Label("General", systemImage: "gearshape").tag(Pane.general)
            section("Everywhere", rows.filter { $0.ring.apps?.isEmpty != false })
            section("In specific apps", rows.filter { $0.ring.apps?.isEmpty == false })
        }
        .onDeleteCommand {
            if case .ring(let i) = pane.value, store.config.rings.count > 1 { deleting.value = i }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Menu {
                    Button("Empty Ring") { addRing(Ring(name: "New Ring", slices: [])) }
                    Menu("Ring for an App") {
                        appMenuItems { id, name in addRing(Ring(name: name, slices: [], apps: [id])) }
                    }
                } label: { Label("New Ring", systemImage: "plus") }
                    .menuStyle(.borderlessButton).fixedSize()
                Spacer()
            }
            .padding(10)
        }
        .confirmationDialog("Delete this ring and its slices?",
                            isPresented: Binding(get: { deleting.value != nil }, set: { if !$0 { deleting.value = nil } })) {
            Button("Delete", role: .destructive) { if let i = deleting.value { deleteRing(i) } }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ rows: [(pane: Pane, index: Int, ring: Ring)]) -> some View {
        if !rows.isEmpty {
            Section(title) {
                ForEach(rows, id: \.pane) { row in
                    Label {
                        Text(row.ring.name.isEmpty ? "Untitled" : row.ring.name).lineLimit(1)
                    } icon: {
                        if let app = row.ring.apps?.first {
                            Image(nsImage: appIcon(app)).resizable().scaledToFit().frame(width: 18, height: 18)
                        } else {
                            Image(systemName: row.ring.recent == true ? "clock" : row.ring.clipboard == true ? "doc.on.clipboard" : "circle.grid.2x2")
                        }
                    }
                    .contextMenu {
                        Button("Delete Ring…", role: .destructive) { deleting.value = row.index }
                            .disabled(store.config.rings.count < 2)
                    }
                }
                .onMove { moveRings(slots: rows.map(\.index), from: $0, to: $1) }
            }
        }
    }

    private func addRing(_ ring: Ring) {
        store.config.rings.append(ring)
        pane.value = .ring(store.config.rings.count - 1)
    }

    private func moveRings(slots: [Int], from: IndexSet, to: Int) {
        var selected: Ring?
        if case .ring(let i) = pane.value, store.config.rings.indices.contains(i) { selected = store.config.rings[i] }
        let order = reordered(Array(store.config.rings.indices), slots: slots, from: from, to: to)
        store.config.rings = order.map { store.config.rings[$0] }
        // Undoable, so that undoing something older finds its ring where it was.
        undo?.registerUndo(withTarget: store) { store in
            guard store.config.rings.count >= order.count else { return }
            let now = store.config.rings
            for (new, old) in order.enumerated() { store.config.rings[old] = now[new] }
        }
        undo?.setActionName("Move Ring")
        if let selected, let i = store.config.rings.firstIndex(of: selected) { pane.value = .ring(i) }
    }

    private func deleteRing(_ i: Int) {
        guard store.config.rings.indices.contains(i), store.config.rings.count > 1 else { return }
        let ring = store.config.rings.remove(at: i)
        pane.value = .ring(min(i, store.config.rings.count - 1))
        undo?.registerUndo(withTarget: store) { $0.config.rings.insert(ring, at: min(i, $0.config.rings.count)) }
        undo?.setActionName("Delete Ring")
    }

    /// Undo puts only the deleted slice back, so edits made since then survive.
    private func undoRemoval(of slice: Slice, at i: Int, inRing r: Int) {
        undo?.registerUndo(withTarget: store) {
            guard $0.config.rings.indices.contains(r) else { return }
            var slices = $0.config.rings[r].slices ?? []
            slices.insert(slice, at: min(i, slices.count))
            $0.config.rings[r].slices = slices
        }
        undo?.setActionName("Delete Slice")
    }
}

private struct GeneralPane: View {
    let store: ConfigStore
    let status: Status
    @Environment(\.undoManager) private var undo
    @StateObject private var restoring = Box(false)

    private var openOnClick: Binding<Bool> {
        Binding(get: { store.config.openOnClick == true }, set: { store.config.openOnClick = $0 ? true : nil })
    }

    private var lockSeconds: Binding<Double> {
        Binding(get: { store.config.lockSeconds ?? KnobMachine.defaultLockDelay },
                set: { store.config.lockSeconds = ($0 * 10).rounded() / 10 })
    }

    var body: some View {
        Form {
            if !status.trusted {
                Section("Welcome to Turnstile") {
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("One step left: allow Accessibility access").font(.headline)
                            Text("Turnstile needs it to notice your knob and to move windows. Click the button, switch Turnstile on, then come back. This page updates by itself.")
                                .foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "hand.raised.fill").foregroundStyle(.orange) }
                    Button("Open System Settings") { openAccessibilitySettings() }.buttonStyle(.borderedProminent)
                }
            }
            Section("Opening") {
                LabeledContent {
                    HStack {
                        Slider(value: lockSeconds, in: 0.4...3).frame(width: 180).accessibilityLabel("Seconds before the menu locks")
                        Text("\(lockSeconds.wrappedValue, specifier: "%.1f") s").monospacedDigit()
                    }
                } label: {
                    Text("Keep the menu open after holding for")
                    Text("Let go sooner to run what you're pointing at.")
                }
                Toggle(isOn: openOnClick) {
                    Text("Open with a quick click")
                    Text("For knobs that can't be held. Clicking no longer mutes.")
                }
            }
            Section("Using the menu") {
                LabeledContent("Open", value: openOnClick.wrappedValue ? "Click or hold the knob" : "Hold the knob, or the mute key (F10)")
                LabeledContent("Select", value: "Turn, point, or use the arrow keys")
                LabeledContent("Run", value: "Click the knob or press Return")
                LabeledContent("Next ring", value: "Tab")
                LabeledContent("Cancel", value: "Esc")
            }
            Section("Turnstile \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "development build")") {
                LabeledContent("Accessibility access", value: status.trusted ? "On" : "Off")
                LabeledContent("Your rings") {
                    Button("Show File") { NSWorkspace.shared.activateFileViewerSelecting([Config.fileURL]) }
                    Button("Reload") { undo?.removeAllActions(withTarget: store); store.reload() }.help("Read the file again after editing it by hand")
                    Button("Restore Defaults…") { restoring.value = true }
                }
            }
        }
        .confirmationDialog("Replace all your rings with the original ones?", isPresented: $restoring.value) {
            Button("Replace", role: .destructive) {
                let before = store.config.rings
                store.config.rings = Config.defaults.rings
                undo?.registerUndo(withTarget: store) { $0.config.rings = before }
                undo?.setActionName("Restore Defaults")
            }
        } message: { Text("You can undo this until you close Turnstile.") }
        .formStyle(.grouped)
    }
}

private struct RingEditor: View {
    @Binding var ring: Ring
    let onRemove: (Slice, Int) -> Void
    let onDeleteRing: (() -> Void)? // nil for the last ring, which has to stay
    @StateObject private var clips = Box(Clipboard.count)
    @StateObject private var selBox = Box<Int?>(0)
    @StateObject private var preview = Box(RingModel())

    private static let previewSize: CGFloat = 250

    private var sel: Int? {
        get { selBox.value }
        nonmutating set { selBox.value = newValue }
    }

    private var slices: Binding<[Slice]> { Binding(get: { ring.slices ?? [] }, set: { ring.slices = $0 }) }
    private enum Source { case slices, recent, clipboard }
    private var source: Binding<Source> {
        Binding(get: { ring.recent == true ? .recent : ring.clipboard == true ? .clipboard : .slices },
                set: { ring.recent = $0 == .recent ? true : nil; ring.clipboard = $0 == .clipboard ? true : nil })
    }

    private func sliceBinding(_ i: Int) -> Binding<Slice> {
        Binding(get: { slices.wrappedValue.indices.contains(i) ? slices.wrappedValue[i] : Slice(title: "") },
                set: { if slices.wrappedValue.indices.contains(i) { slices.wrappedValue[i] = $0 } })
    }

    var body: some View {
        HStack(spacing: 0) {
            if source.wrappedValue == .slices {
                sliceColumn.frame(width: 290)
                Divider()
            }
            inspector
        }
        .onAppear(perform: syncPreview)
        .onChange(of: ring) { syncPreview() }
        .onChange(of: selBox.value) { syncPreview() }
    }

    private var inspector: some View {
        Form {
            if source.wrappedValue == .slices {
                Section("Slice") {
                    if let i = sel, slices.wrappedValue.indices.contains(i) {
                        SliceEditor(slice: sliceBinding(i)).id(i)
                    } else {
                        Text(slices.wrappedValue.isEmpty ? "This ring is empty. Use Add Slice to put something on it."
                             : "Click a slice to edit it.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section("Ring") {
                TextField("Name", text: $ring.name)
                Picker(selection: source) {
                    Text("Slices I choose").tag(Source.slices)
                    Text("Recent apps").tag(Source.recent)
                    Text("Clipboard history").tag(Source.clipboard)
                } label: {
                    Text("Shows")
                    switch source.wrappedValue {
                    case .slices: EmptyView()
                    case .recent: Text("The apps you used last, newest first.")
                    case .clipboard: Text("Text you copied, newest first. Choosing one pastes it. Kept in memory only; passwords from password managers are skipped.")
                    }
                }
                if source.wrappedValue == .clipboard {
                    LabeledContent("Remembered now", value: "\(clips.value) \(clips.value == 1 ? "text" : "texts")")
                    Button("Clear History") { Clipboard.clear(); clips.value = 0 }.disabled(clips.value == 0)
                }
            }
            appsSection
            if let onDeleteRing {
                Section { Button("Delete Ring…", role: .destructive, action: onDeleteRing) }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Slices

    private var sliceColumn: some View {
        let rows = slices.wrappedValue.enumerated().map { (index: $0.offset, slice: $0.element) }
        return VStack(spacing: 0) {
            ringPreview.padding(.vertical, 12)
            Divider()
            List(selection: $selBox.value) {
                ForEach(rows, id: \.index) { row in
                    SliceRow(slice: row.slice)
                        .contextMenu {
                            Button("Duplicate") { duplicate(row.index) }
                            Button("Delete", role: .destructive) { remove(row.index) }
                        }
                }
                .onMove(perform: moveSlices)
            }
            .onDeleteCommand { if let sel { remove(sel) } }
            Divider()
            HStack {
                addMenu
                Button { if let sel { remove(sel) } } label: { Image(systemName: "trash") }
                    .disabled(sel == nil).help("Delete the selected slice")
                Spacer()
                if rows.count > 8 { Text("8 or fewer is easiest").font(.caption).foregroundStyle(.secondary) }
            }
            .padding(8)
        }
    }

    /// The ring as it will look; clicking a slice in it selects that slice.
    private var ringPreview: some View {
        let size = Self.previewSize
        return RadialView(model: preview.value)
            .frame(width: 340, height: 340).scaleEffect(size / 340).frame(width: size, height: size)
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { p in
                if let i = sliceIndex(dx: p.x - size / 2, dy: size / 2 - p.y, count: slices.wrappedValue.count, deadZone: size * 0.16) {
                    sel = i
                }
            }
            .help("Click a slice to edit it")
    }

    private func syncPreview() {
        guard source.wrappedValue == .slices else { return } // recent apps and clipboard are live data, not previewed
        let m = preview.value
        m.haptics = false
        m.rings = [ring]
        m.start(frontmost: nil)
        m.visible = true
        m.selected = sel.flatMap { m.slices.indices.contains($0) ? $0 : nil }
    }

    private var addMenu: some View {
        Menu {
            Menu { appMenuItems { id, name in add(Slice(title: name, app: id)) } } label: { kindLabel(.app) }
            Button { add(Slice(title: "New Shortcut", shortcut: "")) } label: { kindLabel(.shortcut) }
            Button { add(Slice(title: "New Website", url: "")) } label: { kindLabel(.url) }
            Button { add(Slice(title: "Left Half", symbol: "rectangle.lefthalf.filled", window: WindowOp.left.rawValue)) } label: { kindLabel(.window) }
            Button { add(Slice(title: "Scroll", symbol: "arrow.up.and.down", adjust: AdjustOp.scroll.rawValue)) } label: { kindLabel(.adjust) }
            Button { add(Slice(title: "New Keys", keys: "")) } label: { kindLabel(.keys) }
            Button { add(Slice(title: "New Snippet", paste: "")) } label: { kindLabel(.paste) }
            Button { add(Slice(title: "New Command", shell: "")) } label: { kindLabel(.shell) }
        } label: {
            Label("Add Slice", systemImage: "plus")
        }
        .fixedSize()
    }

    private func add(_ s: Slice) {
        ring.slices = (ring.slices ?? []) + [s]
        sel = (ring.slices?.count ?? 1) - 1
    }

    private func duplicate(_ i: Int) {
        guard slices.wrappedValue.indices.contains(i) else { return }
        slices.wrappedValue.insert(slices.wrappedValue[i], at: i + 1)
        sel = i + 1
    }

    private func remove(_ i: Int) {
        guard slices.wrappedValue.indices.contains(i) else { return }
        onRemove(slices.wrappedValue.remove(at: i), i)
        sel = slices.wrappedValue.isEmpty ? nil : min(i, slices.wrappedValue.count - 1)
    }

    private func moveSlices(from: IndexSet, to: Int) {
        // Keep the same slice selected after the move.
        let selected = sel.flatMap { slices.wrappedValue.indices.contains($0) ? slices.wrappedValue[$0] : nil }
        slices.wrappedValue.move(fromOffsets: from, toOffset: to)
        sel = selected.flatMap { slices.wrappedValue.firstIndex(of: $0) }
    }

    // MARK: Apps

    private var appsSection: some View {
        Section {
            ForEach(Array((ring.apps ?? []).enumerated()), id: \.offset) { i, id in
                HStack {
                    Image(nsImage: appIcon(id)).resizable().frame(width: 20, height: 20)
                    Text(appName(id))
                    Spacer()
                    Button { removeApp(i) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless).help("Remove this app")
                }
            }
            Menu("Add App") {
                appMenuItems { id, _ in
                    if !(ring.apps ?? []).contains(id) { ring.apps = (ring.apps ?? []) + [id] }
                }
            }.fixedSize()
        } header: {
            Text("Where it appears")
        } footer: {
            Text(ring.apps?.isEmpty == false
                 ? "Only while one of these apps is in front, where it opens first."
                 : "Everywhere. Add an app to show it only there.")
        }
    }

    private func removeApp(_ i: Int) {
        guard ring.apps?.indices.contains(i) == true else { return }
        ring.apps?.remove(at: i)
        if ring.apps?.isEmpty == true { ring.apps = nil }
    }
}

private func kindLabel(_ kind: SliceKind) -> some View { Label(kind.rawValue, systemImage: kind.symbol) }

private struct SliceRow: View {
    let slice: Slice

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: slice.icon).resizable().scaledToFit().frame(width: 20, height: 20)
            Text(slice.title.isEmpty ? "Untitled" : slice.title).lineLimit(1).layoutPriority(1)
            Spacer(minLength: 4)
            if summary != slice.title { Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        }
    }

    private var summary: String {
        let v = slice.value
        if v.isEmpty { return "not set yet" }
        switch slice.kind {
        case .app: return appName(v)
        case .window: return slice.title // the title and icon already say it
        case .adjust: return "turn"
        case .shortcut: return slice.kind.rawValue
        case .keys: return Keystroke(v)?.symbols ?? v
        default: return v
        }
    }
}

/// A key combination, typed or recorded, with a note underneath when there is something to say.
private struct KeysField: View {
    let title: String
    @Binding var keys: String
    @StateObject private var recorder = KeyRecorder()

    private var isInvalid: Bool { !keys.isEmpty && Keystroke(keys) == nil }

    var body: some View {
        LabeledContent {
            HStack {
                TextField(title, text: $keys, prompt: Text("type or record")).labelsHidden()
                // Hints go in the button: a line appearing below would move the next row from under the pointer.
                Button(recorder.active ? "Press keys, or Esc" : "Record") { recorder.toggle { keys = $0 } }
                    .help("Combinations macOS keeps for itself, like ⌘Tab, have to be typed")
            }
        } label: {
            Text(title)
            if isInvalid { Text("Not a key combination Turnstile understands.").foregroundStyle(.red) }
        }
    }
}

/// Picks one of the user's Shortcuts, or takes a typed name while the list loads or when there is none.
private struct ShortcutField: View {
    let title: String
    @Binding var name: String
    let all: [String]

    var body: some View {
        if all.isEmpty {
            TextField(title, text: $name, prompt: Text("Shortcut name"))
        } else {
            Picker(title, selection: $name) {
                Text("Choose…").tag("")
                // Keep showing a name that isn't in the list (renamed or deleted since).
                ForEach(name.isEmpty || all.contains(name) ? all : [name] + all, id: \.self) { Text($0).tag($0) }
            }
        }
    }
}

/// Rows for the "Selected slice" section. No modifiers on the whole body: in a Form they would apply per row.
private struct SliceEditor: View {
    @Binding var slice: Slice
    @StateObject private var shortcutsBox = Box<[String]>([])
    @StateObject private var pickerOpen = Box(false)

    private var kind: Binding<SliceKind> { Binding(get: { slice.kind }, set: { k in slice.following { $0.setKind(k) } }) }
    private var value: Binding<String> { Binding(get: { slice.value }, set: { slice.value = $0 }) }
    private var shortcut: Binding<String> { Binding(get: { slice.value }, set: { slice.shortcut = $0; autoTitle($0) }) }
    private var window: Binding<WindowOp> {
        Binding(get: { WindowOp(rawValue: slice.value) ?? .left }, set: { op in slice.following { $0.window = op.rawValue } })
    }

    private var adjust: Binding<AdjustOp> {
        Binding(get: { AdjustOp(rawValue: slice.value) ?? .scroll }, set: { op in slice.following { $0.adjust = op.rawValue } })
    }

    private var turnAction: Binding<TurnAction> {
        Binding(get: { slice.turnKind }, set: { (slice.turnAction, slice.turnLeft, slice.turnRight) = ($0.rawValue, nil, nil) })
    }
    private var turnLeft: Binding<String> { Binding(get: { slice.turnLeft ?? "" }, set: { slice.turnLeft = $0.isEmpty ? nil : $0 }) }
    private var turnRight: Binding<String> { Binding(get: { slice.turnRight ?? "" }, set: { slice.turnRight = $0.isEmpty ? nil : $0 }) }

    private var needsShortcuts: Bool {
        slice.kind == .shortcut || slice.adjust == AdjustOp.custom.rawValue && slice.turnKind == .shortcut
    }

    @ViewBuilder
    private func turnField(_ title: String, _ value: Binding<String>) -> some View {
        switch slice.turnKind {
        case .keys: KeysField(title: title, keys: value)
        case .shortcut: ShortcutField(title: title, name: value, all: shortcutsBox.value)
        case .shell: TextField(title, text: value, prompt: Text("Command"), axis: .vertical).lineLimit(1...4)
        }
    }

    /// Picking from a list names the slice for you, unless you already gave it your own name.
    private func autoTitle(_ name: String) {
        if !name.isEmpty, slice.title.isEmpty || slice.title.hasPrefix("New ") { slice.title = name }
    }

    var body: some View {
        TextField("Title", text: $slice.title)
            .task(id: needsShortcuts) {
                if needsShortcuts, shortcutsBox.value.isEmpty { shortcutsBox.value = await loadShortcuts() }
            }
        Picker("When chosen", selection: kind) {
            ForEach(SliceKind.allCases) { kindLabel($0).tag($0) }
        }
        switch slice.kind {
        case .app:
            LabeledContent("App") {
                Menu(slice.value.isEmpty ? "Choose…" : appName(slice.value)) {
                    appMenuItems { id, name in slice.app = id; autoTitle(name) }
                }.fixedSize()
            }
            if !slice.value.isEmpty, slice.appURL == nil {
                Label("This app isn't on your Mac.", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.red)
            }
        case .shortcut:
            ShortcutField(title: "Shortcut", name: shortcut, all: shortcutsBox.value)
        case .url:
            TextField("Address", text: value, prompt: Text("https://example.com"))
        case .window:
            Picker("Move the window to", selection: window) {
                ForEach(WindowOp.allCases, id: \.self) { Text($0.label).tag($0) }
            }
        case .adjust:
            Picker(selection: adjust) {
                ForEach(AdjustOp.allCases, id: \.self) { Text($0.label).tag($0) }
            } label: {
                Text("Turning changes")
                Text("Choose this slice, then keep turning. Click, press Esc or wait \(Int(adjust.wrappedValue.timeout)) seconds to finish.")
            }
            if adjust.wrappedValue == .custom {
                Picker("Each notch", selection: turnAction) {
                    Text("Presses keys").tag(TurnAction.keys)
                    Text("Runs a Shortcut").tag(TurnAction.shortcut)
                    Text("Runs a command").tag(TurnAction.shell)
                }
                turnField("Turn left", turnLeft)
                turnField("Turn right", turnRight)
                if slice.turnKind != .keys {
                    Text("These run one at a time, so fast turns take a moment to catch up.").font(.caption).foregroundStyle(.secondary)
                }
            }
        case .shell:
            TextField("Command", text: value, axis: .vertical).lineLimit(2...5)
        case .keys:
            KeysField(title: "Keys", keys: value)
            Text("Pressed in the app you're in.").font(.caption).foregroundStyle(.secondary)
        case .paste:
            TextField("Text", text: value, axis: .vertical).lineLimit(2...6)
        }
        LabeledContent("Icon") {
            HStack {
                Image(nsImage: slice.icon).resizable().scaledToFit().frame(width: 24, height: 24)
                Button("Choose…") { pickerOpen.value = true }
                    .popover(isPresented: $pickerOpen.value) {
                        SymbolPicker { slice.symbol = $0.isEmpty ? nil : $0; pickerOpen.value = false }
                    }
                if slice.symbol != nil { Button("Use Default") { slice.symbol = nil } }
            }
        }
        // The other kinds act on the app in front, which right now is this window.
        if [.app, .shortcut, .url, .shell].contains(slice.kind), !slice.value.isEmpty {
            Button("Try It") { slice.run() }
        }
    }
}

/// Renders the Settings window to a PNG without showing it: `Turnstile --snapshot <ring> <file.png>`.
func snapshotSettings(_ store: ConfigStore, _ status: Status, ring: Int, to path: String) {
    let size = NSSize(width: 960, height: 640)
    let host = NSHostingView(rootView: SettingsView(store: store, status: status, ring: ring))
    host.frame = NSRect(origin: .zero, size: size)
    let win = NSWindow(contentRect: NSRect(origin: NSPoint(x: -20000, y: -20000), size: size),
                       styleMask: [.borderless], backing: .buffered, defer: false)
    win.contentView = host
    win.orderFrontRegardless()
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
        host.layoutSubtreeIfNeeded()
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
        NSApp.terminate(nil)
    }
}
