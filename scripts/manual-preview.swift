// Isolated visual check of the manual renderer. Not part of the product.
//
// Built by scripts/build-manual-preview.sh together with the real renderer sources of the
// Wupsy target (Manual*.swift, WupsyAppearance.swift, Theme.swift, Localization.swift), so
// the window shows the code that ships. It uses its own preferences domain and never opens
// the Wupsy library or touches wallpaper playback.
import AppKit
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
    @Published var section: String?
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
                        document: document, scrollToSection: model.section,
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

@main private struct ManualPreviewApp: App {
    @StateObject private var model = PreviewModel()
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate

    var body: some Scene {
        Window("Wupsy Manual Preview", id: "preview") {
            PreviewView(model: model)
                .frame(minWidth: 480, minHeight: 360)
                .task {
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
