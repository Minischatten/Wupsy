// B2 prototype (air and soap bubbles), not part of the product.
//
// Isolated interactive preview. Synthetic backgrounds only; it never opens the Wupsy library,
// user files or preferences and shares no code path with wallpaper playback. The only file it
// reads is an image the operator picks in the open panel.
import AppKit
import MetalKit
import SwiftUI

func argument(_ name: String) -> String? {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
    return a[i + 1]
}

final class BubbleMTKView: MTKView {
    var onClick: ((CGPoint) -> Void)?
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        onClick?(CGPoint(x: p.x / bounds.width, y: 1 - p.y / bounds.height))
    }
}

@MainActor
final class StatsBox: ObservableObject { @Published var text = "" }

struct StatsView: View {
    @ObservedObject var box: StatsBox
    var body: some View {
        Text(box.text)
            .font(.system(size: 11, design: .monospaced))
            .lineLimit(2)
            .padding(6)
            .background(.ultraThinMaterial)
            .padding(8)
    }
}

@MainActor
final class Model: ObservableObject {
    @Published var p = Params()
    @Published var material = "A"
    @Published var background = BackgroundKind.layers
    @Published var fps = 30
    @Published var playing = true
    let statsBox = StatsBox()
    @Published var revision = 0
    @Published var customName = ""

    let renderer: BubbleRenderer
    var time = 0.0
    var forced: [BubbleKey: Double] = [:]
    var lastFrame = BubbleFrame()
    var outputSize = SIMD2<Float>(1, 1)
    var customTexture: MTLTexture?
    // Rolling counters for the metrics line.
    var cpuSeconds = 0.0
    var frames = 0
    var windowStart = CACurrentMediaTime()
    var lastLine = ""

    init() {
        renderer = try! BubbleRenderer()
        if let m = argument("--material") { setMaterial(m.uppercased()) }
        if let m = argument("--motion") { p.applyMotion(m) }
        if let r = argument("--refract").flatMap(Int.init) { p.refractMode = r }
        if let n = argument("--slots").flatMap(Int.init) { p.slots = n }
        if let f = argument("--fps").flatMap(Int.init) { fps = f }
        if let e = argument("--end").flatMap(Int.init) { p.endMode = e }
        if let b = argument("--bg").flatMap(Int.init), let k = BackgroundKind(rawValue: b) {
            background = k
        }
        renderer.setBackground(background, custom: nil)
    }

    func setMaterial(_ name: String) {
        material = name
        p.applyMaterial(name)
        redraw()
    }

    func setBackground(_ kind: BackgroundKind) {
        background = kind
        renderer.setBackground(kind, custom: customTexture)
        redraw()
    }

    func pickImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Eigenes Hintergrundbild für die Prüfung wählen"
        guard panel.runModal() == .OK, let url = panel.url,
            let t = Backgrounds.load(url, device: renderer.device)
        else { return }
        customTexture = t
        customName = url.lastPathComponent
        setBackground(.custom)
    }

    func redraw() { revision += 1 }

    func reset() {
        time = 0
        forced = [:]
        redraw()
    }

    func resetAll() {
        p = Params()
        material = "A"
        reset()
    }

    func step(frames n: Int) {
        playing = false
        time = max(0, time + Double(n) / Double(fps))
        redraw()
    }

    func popNearestToCentre() {
        let c = SIMD2<Float>(Float(Params.canvas.x / 2), Float(Params.canvas.y / 2))
        var best: (Int, Float)?
        for (i, b) in lastFrame.bubbles.enumerated() where !lastFrame.popping[i] {
            let d = simd_length(SIMD2(b.a.x, b.a.y) - c)
            if best == nil || d < best!.1 { best = (i, d) }
        }
        if let (i, _) = best { forced[lastFrame.keys[i]] = time }
        redraw()
    }

    func popAll() {
        for (i, k) in lastFrame.keys.enumerated() where !lastFrame.popping[i] { forced[k] = time }
        redraw()
    }

    func click(_ n: CGPoint) {
        let crop = BubbleRenderer.crop(output: outputSize)
        let nx = Float(n.x) * 2 - 1
        let ny = 1 - Float(n.y) * 2
        let c = SIMD2(
            (nx * crop.x * 0.5 + 0.5) * Float(Params.canvas.x),
            (-ny * crop.y * 0.5 + 0.5) * Float(Params.canvas.y))
        for i in stride(from: lastFrame.bubbles.count - 1, through: 0, by: -1)
        where !lastFrame.popping[i] {
            let b = lastFrame.bubbles[i]
            if simd_length(SIMD2(b.a.x, b.a.y) - c) < b.a.z {
                forced[lastFrame.keys[i]] = time
                break
            }
        }
        redraw()
    }

    func refreshStats() {
        let now = CACurrentMediaTime()
        let wall = max(0.001, now - windowStart)
        let gpu = renderer.takeGPU()
        let area = lastFrame.quadArea
        let scale = Double(outputSize.x) / Params.canvas.x
        let pixels = Double(outputSize.x * outputSize.y)
        let pops = lastFrame.popping.filter { $0 }.count
        lastLine = String(
            format:
                "t %.1f s · Blasen %d (platzend %d) · Tröpfchen %d · Quadfläche %.2f Mpx (%.0f %% der Ausgabe) · CPU %.2f ms · GPU %.2f ms · %.1f Bilder/s%@",
            time, lastFrame.bubbles.count, pops, lastFrame.droplets.count,
            area * scale * scale / 1e6,
            pixels > 0 ? area * scale * scale / pixels * 100 : 0,
            frames > 0 ? cpuSeconds / Double(frames) * 1000 : 0,
            gpu.frames > 0 ? gpu.seconds / Double(gpu.frames) * 1000 : 0, Double(frames) / wall,
            p.refractMode == 2
                ? String(
                    format: " · R2-Texturen %.1f MiB",
                    Double(renderer.intermediateBytes) / 1_048_576)
                : "")
        cpuSeconds = 0
        frames = 0
        windowStart = now
        statsBox.text = lastLine
    }
}

struct BubbleCanvas: NSViewRepresentable {
    @ObservedObject var model: Model
    func makeCoordinator() -> Coordinator { Coordinator(model) }
    func makeNSView(context: Context) -> BubbleMTKView {
        let view = BubbleMTKView(frame: .zero, device: model.renderer.device)
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = true
        view.delegate = context.coordinator
        view.onClick = { [model] in model.click($0) }
        view.preferredFramesPerSecond = model.fps
        view.isPaused = !model.playing
        view.enableSetNeedsDisplay = !model.playing
        return view
    }
    func updateNSView(_ view: BubbleMTKView, context: Context) {
        _ = model.revision
        view.preferredFramesPerSecond = model.fps
        view.enableSetNeedsDisplay = !model.playing
        view.isPaused = !model.playing
        if !model.playing { view.setNeedsDisplay(view.bounds) }
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        let model: Model
        var last = CACurrentMediaTime()
        init(_ model: Model) { self.model = model }
        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
        func draw(in view: MTKView) {
            let now = CACurrentMediaTime()
            let dt = min(now - last, 0.25)
            last = now
            MainActor.assumeIsolated {
                guard let drawable = view.currentDrawable else { return }
                let started = CACurrentMediaTime()
                if model.playing { model.time += dt }
                model.outputSize = SIMD2(
                    Float(drawable.texture.width), Float(drawable.texture.height))
                let frame = BubbleModel.frame(model.p, time: model.time, forced: model.forced)
                model.lastFrame = frame
                model.renderer.draw(
                    drawable: drawable, params: model.p, frame: frame, time: model.time)
                model.cpuSeconds += CACurrentMediaTime() - started
                model.frames += 1
            }
        }
    }
}

struct ContentView: View {
    @StateObject var model = Model()
    let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) { controls }.padding(14)
            }
            .frame(width: 370)
            Divider()
            ZStack(alignment: .bottomLeading) {
                BubbleCanvas(model: model)
                StatsView(box: model.statsBox)
            }
        }
        .frame(minWidth: 1280, minHeight: 760)
        .onReceive(timer) { _ in model.refreshStats() }
        .onChange(of: model.p) { model.redraw() }
        .onAppear { startBenchIfRequested() }
    }

    // MARK: Controls

    @ViewBuilder var controls: some View {
        Text("Wupsy B2 – Blasen, Prototyp").font(.headline)
        Text(
            "Nur synthetische Hintergründe. Keine Mediathek, kein Produktpfad. Klick auf eine Blase lässt sie zerplatzen."
        )
        .font(.caption).foregroundStyle(.secondary)

        group("Ansicht und Zeit") {
            Text("Hintergrund").font(.caption)
            Picker(
                "", selection: Binding(get: { model.background }, set: { model.setBackground($0) })
            ) {
                ForEach(BackgroundKind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            HStack {
                Button("Eigenes Bild …") { model.pickImage() }
                Text(model.customName).font(.caption).lineLimit(1)
            }
            Text("Bildrate").font(.caption)
            Picker("", selection: $model.fps) {
                Text("24 FPS").tag(24)
                Text("30 FPS").tag(30)
                Text("60 FPS").tag(60)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            HStack {
                Button(model.playing ? "Pause" : "Fortsetzen") {
                    model.playing.toggle()
                    model.redraw()
                }
                Button("Zeit zurücksetzen") { model.reset() }
            }
            HStack {
                Button("◀ 1 Bild") { model.step(frames: -1) }
                Button("1 Bild ▶") { model.step(frames: 1) }
                Button("+1 s") { model.step(frames: model.fps) }
            }
        }
        group("Material (B2a)") {
            Text("Voreinstellung").font(.caption)
            Picker("", selection: Binding(get: { model.material }, set: { model.setMaterial($0) }))
            {
                Text("A Dekorativ").tag("A")
                Text("B Luftblase").tag("B")
                Text("C Seifenblase").tag("C")
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            slider("Transparenz der Mitte (Deckkraft)", \.bodyOpacity, 0...0.6)
            slider("Randstärke", \.rimStrength, 0...1.5)
            slider("Randexponent (Randbreite)", \.rimPower, 0.5...8)
            slider("Glühen", \.glow, 0...1)
            slider("Tönung (Anteil)", \.tintAmount, 0...1)
            slider("Tönung Rot", \.tintR, 0...1)
            slider("Tönung Grün", \.tintG, 0...1)
            slider("Tönung Blau", \.tintB, 0...1)
            slider("Räumliche Wirkung (Normalenstärke)", \.spatial, 0.5...1.5)
            slider("Glanzlicht Hauptlicht", \.keyLight, 0...1.5)
            slider("Glanzlicht Fülllicht", \.fillLight, 0...1.5)
            slider("Glanzgröße", \.highlightSize, 0.3...3)
            slider("Gegenlicht innen", \.counterLight, 0...1.5)
            slider("Dunkler Randring", \.darkRing, 0...1)
            slider("Dunkler Randring – Breite", \.darkWidth, 0.03...0.4)
            slider("Verformung: Wackeln", \.wobble, 0...0.25)
            slider("Verformung: Abflachung (Tempo)", \.flatten, 0...0.3)
            slider("Verformung: Frequenz (Hz)", \.wobbleFreq, 0.1...4)
        }
        group("Schillern (Dünnschicht)") {
            Text("Stufe").font(.caption)
            Picker("", selection: Binding(get: { model.p.film }, set: { model.p.film = $0 })) {
                Text("Aus").tag(0)
                Text("F1 Palette").tag(1)
                Text("F2 Interferenz").tag(2)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            slider("Schillerstärke", \.filmGain, 0...12)
            slider("Schichtdicke (× 400 nm)", \.filmThickness, 0.1...3)
            slider("Dickengefälle oben–unten", \.filmGradient, 0...2)
            slider("Tempo des Wirbels", \.filmSpeed, 0...5)
        }
        group("Lichtbrechung (B2c)") {
            Text("Variante").font(.caption)
            Picker(
                "",
                selection: Binding(get: { model.p.refractMode }, set: { model.p.refractMode = $0 })
            ) {
                Text("R0 keine").tag(0)
                Text("R1 Bild").tag(1)
                Text("R2 Szene").tag(2)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            slider("Brechungsstärke", \.refractStrength, 0...1.5)
            Text("Linse").font(.caption)
            Picker(
                "",
                selection: Binding(get: { model.p.refractSign }, set: { model.p.refractSign = $0 })
            ) {
                Text("verkleinernd (Luft in Wasser)").tag(1.0)
                Text("vergrößernd").tag(-1.0)
            }
            .labelsHidden()
        }
        group("Entstehung (B2b)") {
            Text("Quelle").font(.caption)
            Picker("", selection: Binding(get: { model.p.source }, set: { model.p.source = $0 })) {
                ForEach(SourceKind.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
            }
            .labelsHidden()
            if model.p.source == SourceKind.region.rawValue {
                slider("Region links (px)", \.regionX, -400...1920)
                slider("Region oben (px)", \.regionY, -400...1080)
                slider("Region Breite (px)", \.regionW, 1...1920)
                slider("Region Höhe (px)", \.regionH, 1...1080)
            }
            if model.p.source == SourceKind.line.rawValue
                || model.p.source == SourceKind.point.rawValue
            {
                slider("Quelle Mitte X (px)", \.lineX, 0...1920)
                slider("Quelle Mitte Y (px)", \.lineY, 0...1080)
                if model.p.source == SourceKind.line.rawValue {
                    slider("Linienlänge (px)", \.lineLength, 0...1920)
                    slider("Linienwinkel (°, 0 = waagerecht)", \.lineAngle, -90...90)
                }
                slider("Streuung quer / Radius (px)", \.spread, 0...200)
            }
            intSlider("Anzahl (Slots)", \.slots, 1...512)
            slider("Lebensdauer (s)", \.life, 1...60)
            slider("Lebensdauerstreuung", \.lifeSpread, 0...0.9)
            slider("Regelmäßigkeit (0 zufällig, 1 Kette)", \.regularity, 0...1)
            Text("Szenenstart").font(.caption)
            Picker(
                "",
                selection: Binding(
                    get: { model.p.emptyStart },
                    set: {
                        model.p.emptyStart = $0
                        model.reset()
                    })
            ) {
                Text("Bereits verteilt").tag(false)
                Text("Leer").tag(true)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            HStack {
                Text("Seed \(model.p.seed)").font(.caption.monospacedDigit())
                Spacer()
                Button("Neu würfeln") {
                    model.p.seed = UInt32.random(in: 1...999_999)
                    model.forced = [:]
                }
            }
        }
        group("Bewegung (B2b)") {
            HStack {
                Button("Aufsteigend") { model.p.applyMotion("rise") }
                Button("Frei schwebend") { model.p.applyMotion("float") }
                Button("Kette") { model.p.applyMotion("chain") }
            }
            slider("Richtung (°, 0 oben, 90 rechts)", \.direction, 0...360)
            slider("Richtungsstreuung (°)", \.dirSpread, 0...180)
            slider("Geschwindigkeit (px/s)", \.speed, 0...300)
            slider("Geschwindigkeitsstreuung", \.speedSpread, 0...1)
            slider("Auftrieb / Beschleunigung (px/s²)", \.buoyancy, -40...80)
            slider("Pendelamplitude (px)", \.swayAmp, 0...120)
            slider("Pendelfrequenz (Hz)", \.swayFreq, 0.02...1.5)
            slider("Richtungsänderung (px)", \.turnAmp, 0...150)
            slider("Richtungsänderung Frequenz (Hz)", \.turnFreq, 0.01...0.6)
            slider("Wachstum (Anteil über Lebensdauer)", \.growth, 0...2)
            slider("Radius min (px)", \.sizeMin, 3...300)
            slider("Radius max (px)", \.sizeMax, 3...400)
            slider("Größenverteilung (Exponent)", \.sizeSkew, 0.5...4)
            slider("Tiefenwirkung", \.depthEffect, 0...1)
        }
        group("Ende und Zerplatzen (B2d)") {
            Text("Variante").font(.caption)
            Picker("", selection: Binding(get: { model.p.endMode }, set: { model.p.endMode = $0 }))
            {
                ForEach(EndMode.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
            }
            .labelsHidden()
            slider("Anteil Zerplatzen", \.popShare, 0...1)
            slider("Dauer des Zerplatzens (s)", \.popDuration, 0.05...1.5)
            slider("Ausblendanteil (V1)", \.fadeFrac, 0.05...1)
            slider("Tröpfchen je Blase (P2)", \.dropletCount, 2...12)
            HStack {
                Button("Nächste zur Mitte zerplatzen") { model.popNearestToCentre() }
                Button("Alle zerplatzen") { model.popAll() }
            }
            Text("Nur Bedienhilfe des Prototyps.").font(.caption).foregroundStyle(.secondary)
        }
        HStack {
            Button("Alle Werte zurücksetzen") { model.resetAll() }
            Button("Standbild als PNG …") { saveStill() }
        }
    }

    func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            content()
        }
    }

    func slider(
        _ title: String, _ kp: WritableKeyPath<Params, Double>, _ range: ClosedRange<Double>
    )
        -> some View
    {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.caption)
                Spacer()
                Text(String(format: "%.2f", model.p[keyPath: kp])).font(.caption.monospacedDigit())
            }
            Slider(
                value: Binding(get: { model.p[keyPath: kp] }, set: { model.p[keyPath: kp] = $0 }),
                in: range)
        }
    }

    func intSlider(_ title: String, _ kp: WritableKeyPath<Params, Int>, _ range: ClosedRange<Int>)
        -> some View
    {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.caption)
                Spacer()
                Text("\(model.p[keyPath: kp])").font(.caption.monospacedDigit())
            }
            Slider(
                value: Binding(
                    get: { Double(model.p[keyPath: kp]) },
                    set: { model.p[keyPath: kp] = Int($0.rounded()) }),
                in: Double(range.lowerBound)...Double(range.upperBound))
        }
    }

    func saveStill() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "B2-still.png"
        if panel.runModal() == .OK, let url = panel.url,
            let data = model.renderer.png(
                params: model.p, time: model.time, forced: model.forced, width: 1600, height: 900)
        {
            try? data.write(to: url)
        }
    }

    /// `--bench N`: runs N seconds with the given options, prints one line and quits.
    func startBenchIfRequested() {
        guard let seconds = argument("--bench").flatMap(Double.init) else { return }
        _ = model.renderer.takeGPU()
        Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in
            MainActor.assumeIsolated {
                model.refreshStats()
                print("BENCH " + model.lastLine)
                fflush(stdout)
                exit(0)
            }
        }
    }
}

@main
struct BubblePreviewApp: App {
    init() {
        CommandLineTools.runIfRequested()
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
    var body: some Scene {
        WindowGroup { ContentView() }.windowResizability(.contentMinSize)
    }
}
