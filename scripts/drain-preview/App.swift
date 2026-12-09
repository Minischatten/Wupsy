// G2 prototype (mask-based slime drain), not part of the product.
//
// Isolated interactive preview. Synthetic masks only; it never opens the Wupsy library,
// user files or preferences, and shares no code path with wallpaper playback.
import AppKit
import MetalKit
import SwiftUI

let germanUI: Bool = {
    if let i = CommandLine.arguments.firstIndex(of: "--lang"), i + 1 < CommandLine.arguments.count {
        return CommandLine.arguments[i + 1] == "de"
    }
    return Locale.preferredLanguages.first?.hasPrefix("de") ?? false
}()
func t(_ de: String, _ en: String) -> String { germanUI ? de : en }

func argument(_ name: String) -> String? {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
    return a[i + 1]
}

/// How the field data reaches the textures. `original` is the G2 look (8 byte flow texture,
/// lowering in the shader); the others bake the lowering into the main texture.
enum DataMode: Int, CaseIterable {
    case original = 0
    case baked8, dual4, single2
    var title: String {
        switch self {
        case .original:
            return t(
                "G2 Original (8 B, Absenkung im Shader)", "G2 original (8 B, lowering in shader)")
        case .baked8: return t("8 B, Absenkung eingebacken", "8 B, lowering baked")
        case .dual4: return t("4 B (Phase + Tempo), eingebacken", "4 B (phase + speed), baked")
        case .single2: return t("2 B (nur Phase), eingebacken", "2 B (phase only), baked")
        }
    }
    var layout: FlowLayout { [.full8, .full8, .dual4, .single2][rawValue] }
    var baked: Bool { self != .original }
    var short: String { ["original", "bake8", "dual4", "single2"][rawValue] }
}

@MainActor
final class Model: ObservableObject {
    @Published var sceneIndex = 0
    @Published var variant: Variant = .waves
    @Published var kind: FieldKind = .geodesic
    @Published var show: ShowMode = .material
    @Published var refraction = true
    @Published var upperGrates = true
    @Published var upperOpacity = 0.75
    @Published var paused = false
    @Published var speed = 60.0
    @Published var sink = 100.0
    @Published var structure = 100.0
    @Published var smoothing = 2.0
    @Published var drainOn = true
    @Published var dataMode: DataMode = .original
    @Published var info = ""
    @Published var busy = false
    @Published var revision = 0

    let renderer: DrainRenderer
    let service = FieldService()
    var travel: Float = 0
    private var generation = 0
    /// What the installed textures were built for.
    private var installedRequest: (flow: FlowKey, mode: DataMode, layout: FlowLayout, sink: Float?)?

    init() {
        renderer = try! DrainRenderer(scene: Scenes.all[0])
        if let s = argument("--scene"), let n = Int(s), (1...Scenes.all.count).contains(n) {
            sceneIndex = n - 1
        }
        if let v = argument("--variant"),
            let i = ["A", "B", "C", "D"].firstIndex(of: v.uppercased())
        {
            variant = Variant(rawValue: i)!
        }
        if argument("--field") == "poisson" { kind = .poisson }
        if argument("--drain") == "off" { drainOn = false }
        if argument("--refraction") == "off" { refraction = false }
        if let m = argument("--layout"),
            let mode = DataMode.allCases.first(where: { $0.short == m })
        {
            dataMode = mode
        }
        rebuild()
    }

    var scene: TestScene { Scenes.all[sceneIndex] }
    var settings: RenderSettings {
        RenderSettings(
            variant: variant, kind: kind, show: show, refraction: refraction,
            upperGrates: upperGrates, upperOpacity: Float(upperOpacity), speed: Float(speed),
            sink: Float(sink / 100), structure: Float(structure / 100), drainActive: drainOn)
    }
    /// Frames are only drawn continuously when something moves.
    var animating: Bool {
        drainOn && variant.animated && !paused && show == .material
            || argument("--bench") != nil
    }

    /// The request the current controls ask for.
    var request: FieldRequest {
        let needsFlow = variant != .staticSink || show != .material || !dataMode.baked
        return FieldRequest(
            scene: scene, kind: kind, drain: drainOn, smoothing: Float(smoothing),
            sink: dataMode.baked ? Float(sink / 100) : nil,
            layout: needsFlow ? dataMode.layout : .none,
            aid: dataMode != .original && !scene.floor && drainOn)
    }

    /// Rebuilds only when the installed textures no longer match the controls.
    func refreshIfNeeded() {
        let r = request
        if let i = installedRequest, i.flow == r.flowKey, i.mode == dataMode, i.layout == r.layout,
            i.sink == r.sink
        {
            return
        }
        rebuild()
    }

    func rebuild() {
        generation += 1
        let mine = generation
        let r = request
        let mode = dataMode
        busy = true
        service.submit(r) { [weak self] result in
            guard let result else { return }
            DispatchQueue.main.async {
                guard let self, self.generation == mine else { return }
                self.renderer.install(baked: result.baked, scene: r.scene)
                self.installedRequest = (r.flowKey, mode, r.layout, r.sink)
                let bytes = self.renderer.textureBytes
                let st = result.stats
                self.info = String(
                    format: t(
                        "Basis %@ %.0f ms · Fluss %@ %.0f ms · Backen %.0f ms · Gitter %d×%d · %d Öffnung(en), %d ohne Kontakt · Texturen %.1f + %.1f + %.1f MB",
                        "base %@ %.0f ms · flow %@ %.0f ms · bake %.0f ms · grid %d×%d · %d opening(s), %d without contact · textures %.1f + %.1f + %.1f MB"
                    ),
                    st.baseReused ? "✓" : "·", st.baseMilliseconds, st.flowReused ? "✓" : "·",
                    st.flowMilliseconds, st.bakeMilliseconds, result.baked.width,
                    result.baked.height, result.flow.activeOpenings, result.flow.ignoredOpenings,
                    Double(bytes.main) / 1e6, Double(bytes.flow) / 1e6, Double(bytes.aid) / 1e6)
                if argument("--no-cache") != nil { self.service.pipeline.clear() }
                self.busy = false
                self.revision += 1
            }
        }
    }

    func reset() {
        travel = 0
        speed = 60
        sink = 100
        structure = 100
        smoothing = 2
        revision += 1
    }
}

struct DrainView: NSViewRepresentable {
    @ObservedObject var model: Model

    func makeCoordinator() -> Coordinator { Coordinator(model) }

    func makeNSView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: model.renderer.device)
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = true
        view.delegate = context.coordinator
        view.enableSetNeedsDisplay = true
        view.isPaused = true
        view.preferredFramesPerSecond = Int(argument("--fps") ?? "30") ?? 30
        return view
    }

    func updateNSView(_ view: MTKView, context: Context) {
        _ = model.revision
        let animating = model.animating
        view.enableSetNeedsDisplay = !animating
        view.isPaused = !animating
        view.setNeedsDisplay(view.bounds)
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        let model: Model
        var last = CACurrentMediaTime()
        init(_ model: Model) { self.model = model }
        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
        func draw(in view: MTKView) {
            let now = CACurrentMediaTime()
            let dt = Float(min(now - last, 0.1))
            last = now
            MainActor.assumeIsolated {
                if model.animating { model.travel += Float(model.speed) * dt }
                guard let drawable = view.currentDrawable, model.renderer.installed else {
                    return
                }
                model.renderer.draw(
                    to: drawable.texture, settings: model.settings, travel: model.travel,
                    drawable: drawable)
            }
        }
    }
}

struct ContentView: View {
    @StateObject var model = Model()
    @State private var showHelp = false

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) { controls }
                    .padding(14)
            }
            .frame(width: 330)
            Divider()
            ZStack(alignment: .bottomLeading) {
                DrainView(model: model)
                Text(model.busy ? t("Berechne …", "Preparing …") : model.info)
                    .font(.system(size: 11, design: .monospaced))
                    .padding(6)
                    .background(.ultraThinMaterial)
                    .padding(8)
            }
        }
        .frame(minWidth: 1000, minHeight: 640)
        .onAppear {
            startBenchIfRequested()
            startChurnIfRequested()
        }
        .onChange(of: model.sceneIndex) { model.rebuild() }
        .onChange(of: model.kind) { model.refreshIfNeeded() }
        .onChange(of: model.drainOn) { model.refreshIfNeeded() }
        .onChange(of: model.smoothing) { model.refreshIfNeeded() }
        .onChange(of: model.dataMode) { model.refreshIfNeeded() }
        .onChange(of: model.variant) { model.refreshIfNeeded() }
        .onChange(of: model.show) { model.refreshIfNeeded() }
        .onChange(of: model.sink) { model.refreshIfNeeded() }
    }

    @ViewBuilder var controls: some View {
        Text("Wupsy G2a – " + t("Maskenabfluss, Prototyp", "mask drain prototype"))
            .font(.headline)
        Text(
            t(
                "Nur synthetische Daten. Keine Mediathek, kein Produktpfad.",
                "Synthetic data only. No library, no product path.")
        )
        .font(.caption).foregroundStyle(.secondary)

        group(t("Variante", "Variant")) {
            Picker("", selection: $model.variant) {
                ForEach(Variant.allCases, id: \.self) { Text($0.title(german: germanUI)).tag($0) }
            }
            .pickerStyle(.radioGroup).labelsHidden()
        }
        group(t("Datenformat", "Data layout")) {
            Picker("", selection: $model.dataMode) {
                ForEach(DataMode.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.radioGroup).labelsHidden()
        }
        group(t("Testszene", "Test scene")) {
            Picker("", selection: $model.sceneIndex) {
                ForEach(0..<Scenes.all.count, id: \.self) {
                    Text("\(Scenes.all[$0].id). " + Scenes.all[$0].name(german: germanUI)).tag($0)
                }
            }
            .labelsHidden()
            Text(model.scene.expectation).font(.caption).foregroundStyle(.secondary)
        }
        group(t("Feld", "Field")) {
            Picker("", selection: $model.kind) {
                Text(t("Geodätisches Abstandsfeld", "Geodesic distance")).tag(FieldKind.geodesic)
                Text(t("Poisson-Potenzial", "Poisson potential")).tag(FieldKind.poisson)
            }
            .pickerStyle(.segmented).labelsHidden()
            slider(
                t("Glättung der Mittelachsen (Texel)", "Watershed smoothing (texels)"),
                value: $model.smoothing, range: 0...12)
            Picker(t("Anzeige", "View"), selection: $model.show) {
                ForEach(ShowMode.allCases, id: \.self) { Text($0.title(german: germanUI)).tag($0) }
            }
        }
        group(t("Darstellung", "Rendering")) {
            Toggle(t("Lichtbrechung", "Light refraction"), isOn: $model.refraction)
            Toggle(
                t("Abfluss wirksam (aus = Referenz)", "Drain active (off = reference)"),
                isOn: $model.drainOn)
            if model.scene.floor {
                Toggle(t("Obere Gitterebene", "Upper grate layer"), isOn: $model.upperGrates)
                slider(
                    t("Deckkraft obere Gitterebene (%)", "Upper layer opacity (%)"),
                    value: Binding(
                        get: { model.upperOpacity * 100 }, set: { model.upperOpacity = $0 / 100 }),
                    range: 0...100
                )
                .disabled(!model.upperGrates)
            }
        }
        group(t("Bewegung", "Motion")) {
            HStack {
                Button(model.paused ? t("Fortsetzen", "Resume") : t("Pause", "Pause")) {
                    model.paused.toggle()
                }
                .disabled(!model.variant.animated)
                Button(t("Zurücksetzen", "Reset")) { model.reset() }
            }
            slider(t("Geschwindigkeit (px/s)", "Speed (px/s)"), value: $model.speed, range: 0...200)
            slider(
                t("Absenkungsstärke (%)", "Lowering strength (%)"), value: $model.sink,
                range: 0...150)
            slider(
                t("Strukturstärke (%)", "Structure strength (%)"), value: $model.structure,
                range: 0...200)
        }
        Button(t("Standbild als PNG …", "Save still as PNG …")) { saveStill() }
    }

    func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            content()
        }
    }

    func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.caption)
                Spacer()
                Text(String(format: "%.0f", value.wrappedValue)).font(.caption.monospacedDigit())
            }
            Slider(value: value, in: range)
        }
    }

    func saveStill() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "G2-still.png"
        if panel.runModal() == .OK, let url = panel.url,
            let data = model.renderer.png(
                settings: model.settings, travel: model.travel, width: 1600, height: 1000)
        {
            try? data.write(to: url)
        }
    }

    /// Churn mode: `--churn N` switches scene, field, layout, variant, mask (drain on/off) and
    /// lowering N times in a fixed cycle, waits for every rebuild, prints the resource state and
    /// stays alive `--churn-hold` seconds so that footprint and vmmap can be taken.
    func startChurnIfRequested() {
        guard let rounds = argument("--churn").flatMap(Int.init) else { return }
        let hold = Double(argument("--churn-hold") ?? "10") ?? 10
        let start = Bench.footprintMB()
        Task { @MainActor in
            @MainActor func settle() async {
                try? await Task.sleep(nanoseconds: 30_000_000)
                while model.busy { try? await Task.sleep(nanoseconds: 10_000_000) }
            }
            await settle()
            let scenes = [0, 12, 7, 2, 3]
            var maxFootprint = start
            for round in 0..<rounds {
                model.sceneIndex = scenes[round % scenes.count]
                model.rebuild()
                await settle()
                model.kind = round % 2 == 0 ? .poisson : .geodesic
                await settle()
                model.dataMode = DataMode.allCases[round % 4]
                await settle()
                model.variant = Variant.allCases[round % 3]
                await settle()
                model.drainOn = round % 5 != 4
                await settle()
                model.sink = Double(40 + (round * 17) % 100)
                await settle()
                maxFootprint = max(maxFootprint, Bench.footprintMB())
            }
            let sizes = model.renderer.textureBytes
            print(
                String(
                    format:
                        "CHURN rounds=%d startFootprintMB=%.1f endFootprintMB=%.1f maxFootprintMB=%.1f textureMain=%d textureFlow=%d textureAid=%d cachedCPUMB=%.1f",
                    rounds, start, Bench.footprintMB(), maxFootprint, sizes.main, sizes.flow,
                    sizes.aid, Double(model.service.pipeline.cachedBytes) / 1e6))
            fflush(stdout)
            try? await Task.sleep(nanoseconds: UInt64(hold * 1e9))
            exit(0)
        }
    }

    /// Bench mode: runs for N seconds at a fixed frame rate, prints one result line, quits.
    func startBenchIfRequested() {
        guard let seconds = argument("--bench").flatMap(Double.init) else { return }
        let startCPU = Bench.cpuSeconds()
        let start = Date()
        _ = model.renderer.takeGPUTime()
        Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in
            MainActor.assumeIsolated {
                let gpu = model.renderer.takeGPUTime()
                let wall = Date().timeIntervalSince(start)
                let cpu = Bench.cpuSeconds() - startCPU
                let sizes = model.renderer.textureBytes
                print(
                    String(
                        format:
                            "BENCH scene=%d variant=%@ drain=%@ field=%@ refraction=%@ wall=%.1fs frames=%d gpuMsPerFrame=%.3f cpuPercentOfCore=%.2f footprintMB=%.1f textureMain=%d textureFlow=%d textureAid=%d layout=%@ cachedCPUMB=%.1f",
                        model.scene.id, model.variant.letter, model.drainOn ? "on" : "off",
                        model.kind == .geodesic ? "geodesic" : "poisson",
                        model.refraction ? "on" : "off",
                        wall, gpu.frames, gpu.milliseconds, cpu / wall * 100, Bench.footprintMB(),
                        sizes.main,
                        sizes.flow, sizes.aid, model.dataMode.short,
                        Double(model.service.pipeline.cachedBytes) / 1e6))
                fflush(stdout)
                exit(0)
            }
        }
    }
}

@main
struct DrainPreviewApp: App {
    init() {
        CommandLineTools.runIfRequested()
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
    var body: some Scene {
        WindowGroup { ContentView() }
            .windowResizability(.contentMinSize)
    }
}
