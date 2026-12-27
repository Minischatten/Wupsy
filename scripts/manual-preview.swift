// Isolated visual check of the manual renderer. Not part of the product.
//
// Built by scripts/build-manual-preview.sh together with the real renderer sources of the
// Wupsy target (Manual*.swift, WupsyAppearance.swift, Theme.swift, Localization.swift), so
// the window shows the code that ships. It uses its own preferences domain and never opens
// the Wupsy library or touches wallpaper playback.
import AppKit
import Darwin
import MachO
import SwiftUI

// The Wupsy sources look up `Bundle.module`; here it is the copied resource bundle.
extension Bundle {
    static var module: Bundle {
        let path = (Bundle.main.resourcePath ?? "") + "/Wupsy_Wupsy.bundle"
        return Bundle(path: path) ?? .main
    }
}

private let previewDomain = "com.wirdschonsoftware.wupsy.manualpreview.settings"

private enum Arguments {
    static func value(_ name: String) -> String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else {
            return nil
        }
        return arguments[index + 1]
    }
}

private struct PreviewEntry: Identifiable, Hashable {
    let id: String
    let titleDE: String
    let titleEN: String
}

@MainActor private final class PreviewModel: ObservableObject {
    let appearance = WupsyAppearance(defaults: UserDefaults(suiteName: previewDomain)!)
    let library: ManualLibrary?
    let fixtureManifest: ManualManifest
    let fixtureFolder: URL?
    @Published var entryID = "general"
    @Published var language: ManualLanguage = .en
    @Published private(set) var document: ManualDocument?
    @Published var failure: String?
    @Published var section: String? {
        didSet {
            requestSerial += 1
            let block = section.flatMap { document?.section(anchor: $0)?.blocks.lowerBound } ?? 0
            request = ManualScrollRequest(serial: requestSerial, block: block)
        }
    }
    @Published private(set) var request: ManualScrollRequest?
    private var requestSerial = 0
    @Published var lastLink = "(no link activated yet)"

    var entries: [PreviewEntry] {
        var found =
            library?.manifest.chapters.map {
                PreviewEntry(id: $0.id, titleDE: $0.id, titleEN: $0.id)
            }
            ?? []
        found.append(PreviewEntry(id: "fixture", titleDE: "fixture", titleEN: "fixture"))
        return found
    }

    init() {
        library = ManualSource.bundled.flatMap { try? ManualLibrary(source: $0) }
        fixtureFolder = Bundle.main.resourceURL?.appendingPathComponent("ManualFixture")
        fixtureManifest = ManualManifest(
            groups: [
                .init(
                    id: "fixture", titles: [.de: "Prüfseite", .en: "Fixture"],
                    chapters: [
                        .init(
                            id: "fixture",
                            files: [.de: "FIXTURE-DE.md", .en: "FIXTURE-EN.md"])
                    ])
            ], contexts: [])
        if let scale = Arguments.value("--scale").flatMap(Int.init).flatMap(
            WupsyInterfaceScale.init)
        {
            appearance.scale = scale
        }
        if let id = Arguments.value("--chapter") { entryID = id }
        if let code = Arguments.value("--language"), let value = ManualLanguage(rawValue: code) {
            language = value
        } else if Locale.current.language.languageCode?.identifier == "de" {
            language = .de
        }
        load()
        section = Arguments.value("--section")
    }

    func load() {
        failure = nil
        do {
            if entryID == "fixture" {
                guard let folder = fixtureFolder else { throw ManualError.manifest("no fixture") }
                let file = language == .de ? "FIXTURE-DE.md" : "FIXTURE-EN.md"
                let text = try String(
                    contentsOf: folder.appendingPathComponent(file), encoding: .utf8)
                document = try ManualParser(manifest: fixtureManifest).parse(
                    markdown: text, file: file)
            } else {
                document = try library?.document(chapter: entryID, language: language)
            }
        } catch {
            document = nil
            failure = "\(error)"
        }
        section = nil
    }

    func describe(_ target: ManualLinkTarget) -> String {
        switch target {
        case .sameDocument(let anchor):
            section = anchor
            return "same document, anchor #\(anchor)"
        case .chapter(let id, let language, let anchor):
            return "chapter \(id) (\(language.rawValue))" + (anchor.map { " #\($0)" } ?? "")
        case .otherLanguage(let language, let anchor):
            return "language switch to \(language.rawValue)" + (anchor.map { " #\($0)" } ?? "")
        default: return "not navigable: \(target)"
        }
    }
}

private struct ScalePicker: View {
    @ObservedObject var appearance: WupsyAppearance

    var body: some View {
        Picker("Scale", selection: $appearance.scale) {
            ForEach(WupsyInterfaceScale.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented).frame(maxWidth: 190)
    }
}

private struct PreviewView: View {
    @ObservedObject var model: PreviewModel

    var body: some View {
        WupsyAppearanceScope(model.appearance) {
            VStack(spacing: 0) {
                controls
                Divider()
                if let document = model.document {
                    ManualDocumentView(
                        document: document, scrollRequest: model.request,
                        onLink: { model.lastLink = model.describe($0) })
                } else {
                    Text(model.failure ?? "No document").foregroundStyle(.red).padding()
                    Spacer()
                }
                Divider()
                HStack {
                    Text("Last link: \(model.lastLink)").lineLimit(2).textSelection(.enabled)
                    Spacer()
                }
                .wupsyFont(size: 12).wupsyPadding(.all, 8)
                .accessibilityIdentifier("link-output")
            }
        }
        .preferredColorScheme(.dark)
        .tint(WupsyTheme.accent)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Picker("Guide", selection: $model.entryID) {
                ForEach(model.entries) { Text($0.id).tag($0.id) }
            }
            .frame(maxWidth: 200)
            Picker("Language", selection: $model.language) {
                Text("DE").tag(ManualLanguage.de)
                Text("EN").tag(ManualLanguage.en)
            }
            .pickerStyle(.segmented).frame(maxWidth: 110)
            ScalePicker(appearance: model.appearance)
            Picker("Jump to section", selection: $model.section) {
                Text("Top").tag(String?.none)
                ForEach(model.document?.sections.filter { $0.level == 2 } ?? [], id: \.id) {
                    Text($0.title).tag(Optional($0.id))
                }
            }
            .frame(maxWidth: 260)
            Spacer()
        }
        .labelsHidden().wupsyPadding(.all, 8)
        .onChange(of: model.entryID) { _, _ in model.load() }
        .onChange(of: model.language) { _, _ in model.load() }
    }
}

@MainActor private func writeSnapshot(to path: String) {
    guard let view = NSApp.windows.first?.contentView else { exit(2) }
    let representation = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: representation)
    try? representation.representation(using: .png, properties: [:])?.write(
        to: URL(fileURLWithPath: path))
}

/// `--manual-window`: shows the real manual window (`ManualWindow`) with its own preferences and
/// runs the steps of `--then`, a comma separated list, before the screenshot:
/// `chapter:ID`, `anchor:ANCHOR`, `lang:de|en`, `back`, `fwd`, `scale:100|125|150`,
/// `hide:chapters|outline`, `show:chapters|outline`, `size:WxH`, `scroll:POINTS`, `dump`,
/// `expectscroll:POINTS` (exits with status 1 unless the reading area is scrolled at least that far),
/// `search:TEXT`, `open:N` (the N-th result, from 1), `down` (selection), `clear`, `closeresults`.
/// Memory of this process: the footprint the system counts, and the malloc heap split into
/// live objects (`inUse`) and what the allocator keeps (`allocated`).
private func memory() -> String {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(
        MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    var stats = malloc_statistics_t()
    malloc_zone_statistics(nil, &stats)
    func mb(_ value: Int) -> String { String(format: "%.1f", Double(value) / 1_048_576) }
    return
        "footprint \(mb(Int(info.phys_footprint))) MB, malloc in use \(mb(Int(stats.size_in_use))) MB, malloc allocated \(mb(Int(stats.size_allocated))) MB"
}

/// `measure`: times and memory of the search, printed as lines starting with `M:`.
@MainActor private func measureSearch(manual: ManualWindow) async {
    weak var weakSession = manual.session
    weak var weakWindowView = manual.window?.contentView
    await measureWhileOpen(manual: manual)
    // Closing, outside the scope that held the session.
    let keepAlive = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 60, height: 60), styleMask: [.titled],
        backing: .buffered, defer: false)
    keepAlive.orderFront(nil)
    manual.close()
    try? await Task.sleep(nanoseconds: 1_500_000_000)
    print(
        "M: after closing the window, session released=\(weakSession == nil), window view released=\(weakWindowView == nil) \(memory())"
    )
    keepAlive.close()
    NSApp.terminate(nil)
}

@MainActor private func measureWhileOpen(manual: ManualWindow) async {
    guard let session = manual.session else { return }
    func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }
    print("M: base \(memory())")
    var start = now()
    session.searchText = "farbe"
    await session.settleSearch()
    print(
        "M: first search (index + query) \(String(format: "%.1f", now() - start)) ms, \(session.searchHits.count) hits"
    )
    print("M: active \(memory())")
    var times: [Double] = []
    for query in [
        "slime", "farbe", "editor", "playlist", "größe", "bildrate", "\"live-vorschau\"", "tabelle",
        "export", "wasserfall", "ein zwei drei",
    ] {
        start = now()
        session.searchText = query
        await session.settleSearch()
        times.append(now() - start)
    }
    print(
        "M: typical queries average \(String(format: "%.2f", times.reduce(0, +) / Double(times.count))) ms, max \(String(format: "%.2f", times.max() ?? 0)) ms"
    )
    start = now()
    for prefix in ["b", "bi", "bil", "bild", "bildr", "bildra", "bildrat", "bildrate"] {
        session.searchText = prefix
    }
    await session.settleSearch()
    print(
        "M: rapid typing (8 keystrokes without waiting) \(String(format: "%.1f", now() - start)) ms, final terms ok: \(session.searchTerms == ManualSearchTerms.parse("bildrate")), \(session.searchHits.count) hits"
    )
    print("M: before end \(memory())")
    session.clearSearch()
    await session.settleSearch()
    try? await Task.sleep(nanoseconds: 500_000_000)
    print("M: after clearing the search, index released=\(!session.holdsSearchData) \(memory())")
    start = now()
    session.searchText = "farbe"
    await session.settleSearch()
    print("M: search again after release \(String(format: "%.1f", now() - start)) ms")
}

@MainActor private func runWindowMode(appearance: WupsyAppearance) async {
    let defaults = UserDefaults(suiteName: previewDomain)!
    for key in [
        ManualPreferences.languageKey, ManualPreferences.chaptersKey, ManualPreferences.outlineKey,
    ] { defaults.removeObject(forKey: key) }
    let manual = ManualWindow(
        preferences: ManualPreferences(defaults: defaults), appearance: appearance,
        frameName: "WupsyManualPreviewWindow", activates: true)
    NSApp.windows.first(where: { $0.title.contains("Preview") })?.orderOut(nil)
    UserDefaults.standard.removeObject(forKey: "NSWindow Frame WupsyManualPreviewWindow")
    print("showing")
    manual.show()
    print("shown \(manual.isOpen)")
    func pause(_ seconds: Double = 0.9) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
    await pause(1.0)
    func set(_ session: ManualSession, language: ManualLanguage) { session.setLanguage(language) }
    var steps: [String] = []
    if let value = Arguments.value("--language") { steps.append("lang:\(value)") }
    if let value = Arguments.value("--scale") { steps.append("scale:\(value)") }
    if let value = Arguments.value("--size") { steps.append("size:\(value)") }
    if let value = Arguments.value("--chapter") { steps.append("chapter:\(value)") }
    if let value = Arguments.value("--section") { steps.append("anchor:\(value)") }
    steps += (Arguments.value("--then") ?? "").split(separator: ",").map(String.init)
    for step in steps {
        if step == "measure" {
            // Handled before the step's own references to the session exist, so closing can be
            // checked for real.
            await measureSearch(manual: manual)
            return
        }
        guard let session = manual.session, let window = manual.window else { break }
        let parts = step.split(separator: ":", maxSplits: 1).map(String.init)
        let argument = parts.count > 1 ? parts[1] : ""
        switch parts[0] {
        case "chapter": session.navigate(chapter: argument)
        case "anchor": session.navigate(section: argument)
        case "lang": session.setLanguage(ManualLanguage(rawValue: argument) ?? .en)
        case "back": session.goBack()
        case "fwd": session.goForward()
        case "scale":
            appearance.scale = WupsyInterfaceScale(rawValue: Int(argument) ?? 100) ?? .standard
        case "hide":
            if argument == "chapters" {
                session.showsChapters = false
            } else {
                session.showsOutline = false
            }
        case "show":
            if argument == "chapters" {
                session.showsChapters = true
            } else {
                session.showsOutline = true
            }
        case "size":
            let size = argument.split(separator: "x").compactMap { Double($0) }
            if size.count == 2 { window.setContentSize(NSSize(width: size[0], height: size[1])) }
        case "scroll":
            // Scrolls the reading area like the person would, by a number of points.
            func scrollViews(_ view: NSView) -> [NSScrollView] {
                (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews)
            }
            let reading = scrollViews(window.contentView!).max {
                ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0)
            }
            if let reading, let y = Double(argument) {
                reading.contentView.scroll(to: NSPoint(x: 0, y: y))
                reading.reflectScrolledClipView(reading.contentView)
                print(
                    "scrolled to \(reading.contentView.bounds.origin.y) of \(reading.documentView?.frame.height ?? 0)"
                )
            }
        case "expectscroll":
            func scrollViews(_ view: NSView) -> [NSScrollView] {
                (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews)
            }
            let reading = scrollViews(window.contentView!).max {
                ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0)
            }
            let offset = reading?.contentView.bounds.origin.y ?? 0
            let wanted = Double(argument) ?? 0
            print(
                offset >= wanted
                    ? "EXPECT OK: scrolled \(offset)"
                    : "EXPECT FAILED: scrolled \(offset), wanted at least \(wanted)")
            if offset < wanted { exit(1) }
        case "search":
            session.searchText = argument
            await session.settleSearch()
        case "open":
            if let number = Int(argument), session.searchHits.indices.contains(number - 1) {
                session.open(hit: session.searchHits[number - 1])
            }
        case "down": session.moveSelection(by: 1)
        case "clear": session.clearSearch()
        case "closeresults": session.resultsHidden = true
        case "dump":
            print(
                "chapter=\(session.chapterID) lang=\(session.language.rawValue) active=\(session.activeSection ?? "-") search=\(session.searchTerms == nil ? "off" : "\(session.searchHits.count) hits") selected=\(session.selectedHit ?? "-") history=\(session.history.map { "\($0.chapter)#\($0.anchor ?? "-")@\($0.block.map(String.init) ?? "-")" }) index=\(session.historyIndex) back=\(session.canGoBack) fwd=\(session.canGoForward)"
            )
        default: break
        }
        await pause()
    }
    if let path = Arguments.value("--shot"), let view = manual.window?.contentView {
        let representation = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: representation)
        try? representation.representation(using: .png, properties: [:])?.write(
            to: URL(fileURLWithPath: path))
        NSApp.terminate(nil)
    }
}

@main private struct ManualPreviewApp: App {
    @StateObject private var model = PreviewModel()
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate

    var body: some Scene {
        Window("Wupsy Manual Preview", id: "preview") {
            PreviewView(model: model)
                .frame(minWidth: 480, minHeight: 360)
                .task {
                    if CommandLine.arguments.contains("--manual-window") {
                        await runWindowMode(appearance: model.appearance)
                        return
                    }
                    if let size = Arguments.value("--size")?.split(separator: "x").compactMap({
                        Double($0)
                    }), size.count == 2 {
                        NSApp.windows.first?.setContentSize(NSSize(width: size[0], height: size[1]))
                    }
                    if let path = Arguments.value("--shot") {
                        try? await Task.sleep(nanoseconds: 2_500_000_000)
                        writeSnapshot(to: path)
                        NSApp.terminate(nil)
                    }
                }
        }
        .defaultSize(width: 1100, height: 820)
    }

    final class Delegate: NSObject, NSApplicationDelegate {
        func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
            true
        }
    }
}

/// The preview has no benchmark mode; the real type needs most of the library.
enum IsolatedBenchmark {
    static let runID: String? = nil
    static func root(beside bundle: URL, id: String) -> URL { bundle }
}
