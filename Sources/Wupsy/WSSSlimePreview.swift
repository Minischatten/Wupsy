import AppKit
import MetalKit

/// An opt-in acceptance window, entered before normal Wupsy startup.
@MainActor final class WSSSlimePreview: MTKView, MTKViewDelegate {
    private let renderer: WSSSlimePrototypeRenderer
    private let queue: MTLCommandQueue
    private var clock = WSSPlaybackClock()
    private var playing = true
    private var rate = 1.0
    private var darkBackground = true
    private var darkMaterial = true
    private var presentedFrames = 0
    private let flowRenderer: WSSSlimeFlowRenderer
    private var flowPreview: WSSSlimeFlowPreview
    private var showsFlow = false
    private let drops: WSSSlimePuddleDropPreview
    private var showsDrops = false
    private let stripes: MTLRenderPipelineState
    private let pathOverlay = WSSMusicNotesPathOverlay()
    private static let filamentTitle =
        "Slime • F: surface flow   J: puddle drops   Space: pause   S: speed   B: background   M: material   1–5: release / retract"

    init(device: MTLDevice, queue: MTLCommandQueue) throws {
        self.queue = queue
        renderer = try WSSSlimePrototypeRenderer(device: device)
        flowRenderer = try WSSSlimeFlowRenderer(device: device)
        flowPreview = try WSSSlimeFlowPreview()
        stripes = try Self.stripePipeline(device: device)
        drops = try WSSSlimePuddleDropPreview(device: device)
        super.init(frame: NSRect(x: 0, y: 0, width: 960, height: 720), device: device)
        pathOverlay.isHidden = true
        addSubview(pathOverlay)
        colorPixelFormat = .bgra8Unorm
        delegate = self
        preferredFramesPerSecond = 60
        clock.play(now: ProcessInfo.processInfo.systemUptime)
    }

    required init(coder: NSCoder) { fatalError("Use the Slime preview launcher") }

    override var acceptsFirstResponder: Bool { true }

    private func time(now: Double) -> Double { clock.time(now: now * rate) }

    private func seek(to time: Double, playing: Bool, now: Double) {
        self.playing = playing
        clock.freeze(at: max(0, time))
        if playing { clock.play(now: now * rate) }
        isPaused = !playing
        if !playing { draw() }
    }

    private func refresh() {
        window?.title =
            showsDrops ? drops.title : showsFlow ? flowPreview.title : Self.filamentTitle
        flowPreview.update(pathOverlay, size: bounds.size)
        if !showsFlow || showsDrops { pathOverlay.isHidden = true }
        if !playing { draw() }
    }

    private func showFlow(_ value: Bool) {
        showsDrops = false
        showsFlow = value
        seek(to: 0, playing: true, now: ProcessInfo.processInfo.systemUptime)
        refresh()
    }

    private func showDrops(_ value: Bool) {
        guard value != showsDrops else { return }
        showsDrops = value
        if value {
            showsFlow = false
            print(WSSSlimePuddleDropPreview.help)
            fflush(stdout)
        }
        seek(to: 0, playing: true, now: ProcessInfo.processInfo.systemUptime)
        refresh()
    }

    /// Comparisons keep the scene time; only 1 to 5 and R move it.
    private func handleDrops(_ key: String, keyCode: UInt16, current: Double, now: Double) -> Bool {
        let previous = drops.scenario
        if let result = try? drops.handle(key, keyCode: keyCode), result.handled {
            if let jump = result.jump {
                seek(to: jump, playing: false, now: now)
            } else if previous != drops.scenario {
                seek(to: 0, playing: true, now: now)
            }
            refresh()
            return true
        }
        // Pause, speed, restart, steps and Escape work as in the other views.
        return false
    }

    /// Light and dark bars behind translucent material.
    private static func stripePipeline(device: MTLDevice) throws -> MTLRenderPipelineState {
        let library = try device.makeLibrary(
            source: """
                #include <metal_stdlib>
                using namespace metal;
                vertex float4 stripeVertex(uint id [[vertex_id]]) {
                    return float4(float2((id << 1) & 2, id & 2) * 2 - 1, 0, 1);
                }
                fragment float4 stripeFragment(float4 position [[position]]) {
                    float band = step(0.5f, fract((position.x + 0.5f * position.y) / 160));
                    return float4(mix(float3(0.16, 0.22, 0.34), float3(0.80, 0.66, 0.46), band), 1);
                }
                """, options: nil)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "stripeVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "stripeFragment")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        return try device.makeRenderPipelineState(descriptor: descriptor)
    }

    override func keyDown(with event: NSEvent) {
        let now = ProcessInfo.processInfo.systemUptime
        let current = time(now: now)
        let release = WSSSlimePrototype.release
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if key == "j" {
            showDrops(!showsDrops)
            return
        }
        if showsDrops, handleDrops(key, keyCode: event.keyCode, current: current, now: now) {
            return
        }
        if key == "f" {
            showFlow(!showsFlow)
            return
        }
        if showsFlow {
            let previous = flowPreview.testPath
            if let result = try? flowPreview.handle(key, keyCode: event.keyCode), result.handled {
                if let jump = result.jump {
                    seek(to: jump, playing: false, now: now)
                } else if previous != flowPreview.testPath {
                    seek(to: 0, playing: true, now: now)
                }
                refresh()
                return
            }
        }
        switch key {
        case " ": seek(to: current, playing: !playing, now: now)
        case "r": seek(to: 0, playing: true, now: now)
        case "1": seek(to: release - 0.1, playing: false, now: now)
        case "2": seek(to: release, playing: false, now: now)
        case "3": seek(to: release + 0.1, playing: false, now: now)
        case "4": seek(to: release + 0.35, playing: false, now: now)
        case "5": seek(to: release + 0.8, playing: false, now: now)
        case "s":
            rate = rate == 1 ? 0.25 : 1
            seek(to: current, playing: playing, now: now)
        case "b":
            darkBackground.toggle()
            if !playing { draw() }
        case "m":
            darkMaterial.toggle()
            if !playing { draw() }
        case "\u{1B}": NSApplication.shared.terminate(nil)
        default:
            switch event.keyCode {
            case 123: seek(to: current - 1.0 / 60, playing: false, now: now)
            case 124: seek(to: current + 1.0 / 60, playing: false, now: now)
            default: super.keyDown(with: event)
            }
        }
    }

    nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    nonisolated func draw(in view: MTKView) {
        MainActor.assumeIsolated { drawFrame() }
    }

    private func drawFrame() {
        let backdrop = showsDrops ? drops.background : nil
        let darkBackground = backdrop.map { $0 == 0 } ?? self.darkBackground
        clearColor =
            darkBackground
            ? MTLClearColorMake(0.055, 0.067, 0.081, 1)
            : MTLClearColorMake(0.78, 0.77, 0.72, 1)
        let now = ProcessInfo.processInfo.systemUptime
        guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable,
            let command = queue.makeCommandBuffer(),
            let encoder = command.makeRenderCommandEncoder(descriptor: pass)
        else { return }
        if backdrop == 2 {
            encoder.setRenderPipelineState(stripes)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        if showsDrops {
            do {
                try drops.encode(at: time(now: now), encoder: encoder)
                window?.title = drops.title
            } catch {
                fputs("Puddle drop preview failed: \(error.localizedDescription)\n", stderr)
            }
        } else if showsFlow {
            let canvas = WSSSlimeFlow.TestPath.canvas
            var look = flowPreview.look
            look.density = darkMaterial ? 0.87 : 0.30
            flowRenderer.encode(
                flowPreview.flow.frame(at: time(now: now)), look: look, canvas: canvas,
                pixelSize: canvas.x / Float(drawable.texture.width), encoder: encoder)
        } else {
            // Clip the attachment pad at the synthetic ceiling plane.
            let width = drawable.texture.width
            let height = drawable.texture.height
            let ledgeHeight = max(1, height * 83 / 360)
            encoder.setScissorRect(
                MTLScissorRect(x: 0, y: ledgeHeight, width: width, height: height - ledgeHeight))
            renderer.encode(
                at: time(now: now), material: darkMaterial ? .dark : .clear, encoder: encoder)
        }
        encoder.endEncoding()
        if presentedFrames < 2 {
            drawable.addPresentedHandler { [weak self] drawable in
                guard drawable.presentedTime > 0 else { return }
                Task { @MainActor [weak self] in
                    guard let self, presentedFrames < 2 else { return }
                    presentedFrames += 1
                    print("Slime Metal drawable presented (\(presentedFrames))")
                    fflush(stdout)
                }
            }
        }
        command.present(drawable)
        command.commit()
    }

    static func run(flow: Bool = false, drops: Bool = false) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue()
        else { throw WSSSceneError.invalid("Slime preview requires Metal") }
        let app = NSApplication.shared
        let view = try WSSSlimePreview(device: device, queue: queue)
        let window = NSWindow(
            contentRect: view.frame, styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered, defer: false)
        window.contentView = view
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        view.showFlow(flow)
        if drops { view.showDrops(true) }
        let delegate = CloseDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.activate()
        withExtendedLifetime((window, delegate)) { app.run() }
    }

    @MainActor private final class CloseDelegate: NSObject, NSApplicationDelegate {
        func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
            true
        }
    }
}
