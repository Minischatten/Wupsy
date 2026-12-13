import MetalKit
import XCTest
import os

@testable import Wupsy

@MainActor final class WSSParticlesPersistenceTests: XCTestCase {
    private let gpu = WSSStaticTests()

    private func fixtures() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["WUPSY_PRT4A_FIXTURES"] else {
            throw XCTSkip("No isolated PRT4a fixture directory")
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private func install(_ key: String, in fixture: LibraryBackupTests) throws -> Wallpaper {
        let source = try fixtures().appendingPathComponent("scenes/" + key)
        let relative = "WSS/" + UUID().uuidString
        let folder = fixture.storage.deletingLastPathComponent().appendingPathComponent(
            "Wallpapers/" + relative)
        try FileManager.default.createDirectory(
            at: folder.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: source, to: folder)
        let entry = folder.appendingPathComponent("scene.wss.json")
        return Wallpaper(
            title: key, path: entry.path, root: folder.path, kind: .scene,
            managed: .init(directory: relative, entry: entry.lastPathComponent),
            sceneSource: .nativeWSS)
    }

    private func frame(_ resources: WSSStaticResources, time: Double = 1.25) throws -> Data {
        try gpu.render(resources, width: 480, height: 300, time: time)
    }

    func testEditorCloseAndReopenDropsSnapshot() async throws {
        _ = try fixtures()
        let fixture = LibraryBackupTests()
        try fixture.setUpWithError()
        defer { try? fixture.tearDownWithError() }
        let item = try install("static", in: fixture)
        weak var snapshot: WSSStaticResources?
        var expected: Data?
        for _ in 0..<2 {
            do {
                let project = try await WSSEditorProjectLoader().load(item)
                let doc = WSSEditorDocument(project: project)
                snapshot = doc.previewResources
                let pixels = try frame(doc.previewResources, time: 0)
                if let expected { XCTAssertEqual(pixels, expected) }
                expected = pixels
                await doc.closeAndDrainForMaintenance()
            }
            for _ in 0..<25 where snapshot != nil {
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTAssertNil(snapshot)
        }
    }

    func testStaticParticlePreviewRemainsOnDemand() async throws {
        _ = try fixtures()
        let fixture = LibraryBackupTests()
        try fixture.setUpWithError()
        defer { try? fixture.tearDownWithError() }
        let project = try await WSSEditorProjectLoader().load(install("static", in: fixture))
        let doc = WSSEditorDocument(project: project)
        if ProcessInfo.processInfo.environment["WUPSY_PRT4A_STATIC_CONTROL"] == "1" {
            var model = doc.state.workingModel
            var identity = doc.identity
            model.layers.removeFirst()
            identity.layers.removeFirst()
            try doc.mutate(model, name: "Static image control", ids: identity)
            await doc.waitForPreview()
        }
        let host = WSSPreviewHost(document: doc)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 330),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.center()
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        let windows = PresentationWindows()
        defer {
            windows.restore()
            host.shutdown()
            window.close()
            doc.close()
        }
        let player = try XCTUnwrap(host.surface.player)
        XCTAssertFalse(player.resources.isAnimated)
        // The redraw due after the last window change, counted from before that change.
        let redraws = OSAllocatedUnfairLock(initialState: (submitted: 0, completed: 0))
        let encoded = player.onFrameEncoded
        defer { player.onFrameEncoded = encoded }
        var restoredFrom: MTKView?
        for expanded in [false, true, false] {
            if expanded {
                host.expand()
            } else if host.expandedWindow != nil {
                restoredFrom = player.view
                player.onFrameEncoded = { time, command, texture in
                    encoded?(time, command, texture)
                    redraws.withLock { $0.submitted += 1 }
                    command.addCompletedHandler { buffer in
                        if buffer.status == .completed { redraws.withLock { $0.completed += 1 } }
                    }
                }
                host.restore()
            }
            XCTAssertTrue(host.surface.player === player)
            XCTAssertTrue(player.view.isPaused)
            XCTAssertTrue(player.view.enableSetNeedsDisplay)
            guard PresentationWindows.isRequired else { continue }
            let target = try XCTUnwrap(player.view.window)
            PresentationWindows.processEvents()
            NSApp.activate()
            target.makeKeyAndOrderFront(nil)
            await windows.establish(target, "static particle preview")
            let observer = PresentationObserver(player)
            let step =
                expanded ? "large static particle preview" : "embedded static particle preview"
            var requests = 0
            await windows.require(
                step, observer: observer, attempts: 8, interval: .milliseconds(250)
            ) {
                if observer.counts.confirmed > 0 { return true }
                if requests < 3, observer.counts.submitted == observer.counts.completed {
                    requests += 1
                    player.view.draw()
                }
                return false
            }
            print("PRT4a \(step): \(observer.counts.confirmed) presented")
        }
        // Restoring replaces the MetalKit view once the window is reported visible and
        // may repeat an unconfirmed draw. Start measuring only after that has ended.
        let replaced = try XCTUnwrap(restoredFrom)
        windows.raise(try XCTUnwrap(player.view.window))
        var redrawn: Bool {
            let count = redraws.withLock { $0 }
            return player.view !== replaced && count.submitted > 0
                && count.completed == count.submitted && player.isEditorFrameSettled
        }
        let deadline = ContinuousClock.now + .seconds(5)
        while !redrawn, ContinuousClock.now < deadline {
            PresentationWindows.processEvents()
            try await Task.sleep(for: .milliseconds(20))
        }
        guard redrawn else {
            let count = redraws.withLock { $0 }
            return XCTFail(
                "Redraw after restoring the preview not finished within 5 s: "
                    + "viewReplaced=\(player.view !== replaced) submitted=\(count.submitted) "
                    + "gpuCompleted=\(count.completed) settled=\(player.isEditorFrameSettled) "
                    + "window: \(PresentationWindowState.of(player.view.window).summary)")
        }
        let count = redraws.withLock { $0 }
        print("PRT4a redraw: submitted=\(count.submitted) completed=\(count.completed)")
        let quiet = PresentationObserver(player)
        defer { quiet.detach() }
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(quiet.counts.submitted, 0)
    }

    func testSaveReopenCopyAndBackupRestore() async throws {
        let lab = LibraryRestoreTransactionTests()
        try lab.setUpWithError()
        defer { try? lab.tearDownWithError() }
        let fixture = try XCTUnwrap(lab.fixture)
        try lab.a()
        let originals = try ["sources", "mixed", "orbit", "static", "dormant", "grain"].map {
            try install($0, in: fixture)
        }
        try fixture.save(originals)
        let store = ManagedWallpaperStore(storage: fixture.storage)
        var saved: [UUID: (WSSSceneDocumentV1, Data, [String: Data])] = [:]

        for item in originals {
            let project = try await WSSEditorProjectLoader().load(item)
            let doc = WSSEditorDocument(
                project: project,
                save: { snapshot in
                    try await store.commitWSSManifest(
                        WSSManifestSaveValidator().prepare(snapshot, handle: project.handle))
                })
            defer { doc.close() }
            let index = try XCTUnwrap(
                doc.state.workingModel.layers.firstIndex {
                    if case .particles = $0.content { return true }
                    return false
                })
            try doc.renameLayer(doc.identity.layers[index].id, to: "PRT4a saved " + item.title)
            let edited = doc.state.workingModel
            await doc.waitForPreview()
            let preview = try frame(doc.previewResources)
            let didSave = await doc.save()
            XCTAssertTrue(didSave, item.title)
            let reloaded = try await WSSEditorProjectLoader().load(item)
            XCTAssertEqual(reloaded.document, edited)
            XCTAssertEqual(try frame(reloaded.resources), preview)
            var files = ["scene.wss.json": try Data(contentsOf: item.url)]
            for path in edited.referencedPaths {
                files[path] = try Data(
                    contentsOf: reloaded.handle.root.appendingPathComponent(path))
            }
            saved[item.id] = (edited, preview, files)

            if item.title == "orbit" {
                let id = doc.identity.layers[index].id
                doc.select(.layer(id))
                let layer = doc.particlesLayer(id)
                let beforeDepth = WSSMusicNotesDepth.plan(for: doc.workingScene)
                try await doc.duplicateLayer(id)
                let copyID = try XCTUnwrap(doc.selection?.layer)
                XCTAssertNotEqual(copyID, id)
                XCTAssertEqual(doc.particlesLayer(copyID), layer)
                XCTAssertEqual(
                    WSSMusicNotesDepth.plan(for: doc.workingScene).values.joined().count, 2)
                doc.undoManager.undo()
                XCTAssertEqual(doc.state.workingModel, edited)
                XCTAssertEqual(WSSMusicNotesDepth.plan(for: doc.workingScene), beforeDepth)
                doc.undoManager.redo()
                XCTAssertEqual(doc.particlesLayer(copyID), layer)
                doc.undoManager.undo()

                let snapshot = try WSSSaveAsSnapshot(
                    document: edited, state: doc.state,
                    source: doc.project.handle, name: "Independent orbit")
                let copy = try await store.saveWSSAs(snapshot).project
                XCTAssertNotEqual(copy.handle.id, item.id)
                XCTAssertNotEqual(copy.handle.root, reloaded.handle.root)
                XCTAssertEqual(copy.document, snapshot.model)
                XCTAssertEqual(WSSMusicNotesDepth.plan(for: copy.scene), beforeDepth)
                XCTAssertEqual(try frame(copy.resources), preview)
                for path in copy.document.referencedPaths {
                    let source = reloaded.handle.root.appendingPathComponent(path)
                    let target = copy.handle.root.appendingPathComponent(path)
                    XCTAssertEqual(try Data(contentsOf: source), try Data(contentsOf: target))
                    let attributes = try [source, target].map {
                        try FileManager.default.attributesOfItem(atPath: $0.path)[.systemFileNumber]
                            as? NSNumber
                    }
                    XCTAssertNotEqual(attributes[0], attributes[1])
                }
                var copiedFiles = files
                copiedFiles["scene.wss.json"] = try Data(contentsOf: copy.handle.entry)
                saved[copy.handle.id] = (copy.document, preview, copiedFiles)
            }
        }

        let (stage, manifest) = try fixture.snapshot()
        defer { try? stage.discard() }
        let archive = try fixture.archive(stage, manifest)
        defer { try? archive.discard() }
        try LibraryBackupArchive.verify(fd: archive.fd, expected: manifest)
        XCTAssertEqual(manifest.backupFormatVersion, 1)
        XCTAssertEqual(manifest.wssSceneSchemaVersion, 1)
        let url = fixture.root.appendingPathComponent(archive.temporary)
        if let export = ProcessInfo.processInfo.environment["WUPSY_PRT4A_ARCHIVE"] {
            try Data(contentsOf: url).write(to: URL(fileURLWithPath: export), options: .atomic)
        }
        let prepared = try await LibraryRestorePreparer(supportRoot: lab.root).prepare(url)
        defer { try? prepared.discard() }
        try prepared.validate()
        let receipt = try lab.transaction().publish(prepared, quiescence: lab.lease)
        XCTAssertFalse(receipt.cleanupPending)
        let restored = try ManagedWallpaperStore(
            storage: lab.root.appendingPathComponent("library.json")
        ).load()
        XCTAssertEqual(Set(restored.map(\.id)), Set(saved.keys))
        var bytes = 0
        var fileCount = 0
        for item in restored {
            let (model, reference, files) = try XCTUnwrap(saved[item.id])
            let reopened = try await WSSEditorProjectLoader().load(item)
            XCTAssertEqual(reopened.document, model)
            XCTAssertEqual(try frame(reopened.resources), reference)
            for (relative, original) in files {
                XCTAssertEqual(
                    try Data(contentsOf: reopened.handle.root.appendingPathComponent(relative)),
                    original)
                bytes += original.count
                fileCount += 1
            }
        }
        print(
            "PRT4a restore: \(restored.count) projects, \(fileCount) files, \(bytes) identical bytes and identical GPU frames"
        )
    }

    func testOlderPublishedScenesAndCurrentValidation() throws {
        let root = try fixtures()
        for key in ["WSS-Clouds-v1", "WSS-Rain-v1", "WSS-Music-Notes-Paths"] {
            let folder = root.appendingPathComponent("published/Test-Wallpaper/" + key)
            let model = try WSSSceneDocumentV1.load(
                entry: folder.appendingPathComponent("scene.wss.json"), root: folder)
            XCTAssertEqual(try WSSSceneDocumentV1.decode(data: model.encoded()), model)
        }
        let url = root.appendingPathComponent("scenes/grain/scene.wss.json")
        let bytes = try Data(contentsOf: url)
        let baseline = try WSSSceneDocumentV1.decode(data: bytes)
        guard case .particles(let layer) = baseline.layers[0].content else {
            return XCTFail("Missing particles")
        }
        XCTAssertNil(layer.depth)
        XCTAssertNil(layer.perspective)
        for (key, value) in [
            ("emitterForce", "1"), ("perspective", "null"),
            ("perspective", #"{"enabled":false,"start":5,"end":100}"#),
            ("depth", #"{"enabled":true,"target":"invalid","start":"behind","changes":[]}"#),
        ] {
            var json = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            var layers = try XCTUnwrap(json["layers"] as? [[String: Any]])
            layers[0][key] = try JSONSerialization.jsonObject(
                with: Data(value.utf8), options: [.fragmentsAllowed])
            json["layers"] = layers
            XCTAssertThrowsError(
                try WSSSceneDocumentV1.decode(data: JSONSerialization.data(withJSONObject: json)),
                key)
        }
    }

    private func testModel() throws -> (WSSSceneDocumentV1, WSSNativeAssets) {
        let folder = try fixtures().appendingPathComponent("scenes/static")
        var model = try WSSSceneDocumentV1.load(
            entry: folder.appendingPathComponent("scene.wss.json"), root: folder)
        guard case .particles(var layer) = model.layers[0].content,
            case .image(var target) = model.layers[1].content
        else { throw XCTSkip("Incorrect fixture layout") }
        layer.count = 96
        layer.appearance.twinkle = 0
        model.layers[0].content = .particles(layer)
        target.depthID = UUID()
        model.layers.append(.init(content: .image(target)))
        return (model, try model.assetSource(root: folder))
    }

    func testCompatibleSnapshotsAndRepeatedInvalidation() throws {
        var (model, assets) = try testModel()
        let device = try gpu.device()
        let start = ContinuousClock.now
        var resources = try WSSStaticResources(scene: model.scene(), assets: assets, device: device)
        XCTAssertFalse(resources.isAnimated)
        try autoreleasepool {
            let baseline = try frame(resources, time: 0)
            XCTAssertEqual(try frame(resources, time: 12), baseline)
        }
        for cycle in 0..<4 {
            weak var previousPatch: MTLBuffer?
            weak var previousPop: MTLBuffer?
            weak var previousPipeline: MTLRenderPipelineState?
            weak var previousPath: MTLBuffer?
            try autoreleasepool {
                func particles(_ snapshot: WSSStaticResources) throws -> WSSParticlesRenderer {
                    try XCTUnwrap(snapshot.particles)
                }
                func apply(_ edit: (inout WSSParticlesLayer) -> Void) throws {
                    var next = model
                    guard case .particles(var layer) = next.layers[0].content else {
                        return XCTFail()
                    }
                    edit(&layer)
                    next.layers[0].content = .particles(layer)
                    resources = try XCTUnwrap(resources.updatingTransforms(from: model, to: next))
                    model = next
                }
                let initial = try particles(resources)
                let population = try XCTUnwrap(initial.populations.values.first)
                let path = try XCTUnwrap(initial.paths[0]?.buffer)
                let geometry = try XCTUnwrap(initial.lightBand?.geometries[0])
                let patch = try XCTUnwrap(geometry.correction(pixel: 1)?.buffer)
                previousPatch = patch
                previousPop = population
                previousPath = path
                let structurePipeline = try XCTUnwrap(initial.lightBand?.structured)
                previousPipeline = structurePipeline
                weak var evicted: MTLBuffer?
                try autoreleasepool {
                    for pixel: Float in [0.5, 1, 2, 4] {
                        let allocation = try XCTUnwrap(geometry.correction(pixel: pixel)?.buffer)
                        XCTAssertTrue(geometry.correction(pixel: pixel)?.buffer === allocation)
                    }
                    // A fifth scale discards the least recent entry.
                    evicted = geometry.correction(pixel: 0.5)?.buffer
                    for pixel: Float in [1, 2, 4, 8] { _ = geometry.correction(pixel: pixel) }
                }
                XCTAssertNil(evicted, "Oldest correction buffer should leave the four-entry cache")
                try apply {
                    $0.appearance.color.red = Float(cycle) * 0.13
                    $0.appearance.opacity = 0.51
                    $0.lightBand?.structure?.softness = 0.35
                    $0.depth?.changes[0].position = 24
                    $0.motion.speed += 2
                }
                let retained = try particles(resources)
                XCTAssertTrue(retained.populations.values.first === population)
                XCTAssertTrue(retained.paths[0]?.buffer === path)
                XCTAssertTrue(retained.lightBand?.geometries[0] === geometry)
                XCTAssertTrue(retained.lightBand?.structured === structurePipeline)
                guard case .image(let alternate) = model.layers[2].content else { return XCTFail() }
                try apply { $0.depth?.target = alternate.depthID! }
                XCTAssertEqual(WSSMusicNotesDepth.plan(for: resources.scene), [2: [0]])
                try apply { $0.depth?.enabled = false }
                XCTAssertTrue(WSSMusicNotesDepth.plan(for: resources.scene).isEmpty)
                XCTAssertTrue(resources.particles?.lightBand?.geometries[0] === geometry)
                try apply {
                    $0.perspective?.start = 108
                    $0.perspective?.end = 70
                }
                XCTAssertFalse(resources.particles?.lightBand?.geometries[0] === geometry)
                XCTAssertTrue(resources.particles?.paths[0]?.buffer === path)
                try apply { $0.lightBand?.structure?.enabled = false }
                XCTAssertNil(resources.particles?.lightBand?.structured)
                XCTAssertNotNil(resources.particles?.lightBand?.clean)
                try apply { $0.count = 0 }
                XCTAssertTrue(resources.particles?.populations.isEmpty == true)
                XCTAssertNotNil(resources.particles?.lightBand)
                try apply {
                    $0.count = 48
                    $0.seed &+= 1
                }
                XCTAssertFalse(resources.particles?.populations.values.first === population)
                try apply {
                    $0.source = .line(start: [120, 300], end: [840, 300], reverse: false)
                }
                XCTAssertFalse(resources.particles?.paths[0]?.buffer === path)
                let regular = try XCTUnwrap(resources.particles?.lightBand?.geometries[0])
                XCTAssertNil(regular.correction(pixel: 1))
                try apply { $0.lightBand?.enabled = false }
                XCTAssertNil(resources.particles?.lightBand)
                try apply { $0.visible = false }
                XCTAssertNil(resources.particles)
                try apply { $0.visible = true }
                XCTAssertNotNil(resources.particles)
            }
            XCTAssertNil(previousPatch)
            XCTAssertNil(previousPop)
            XCTAssertNil(previousPipeline)
            XCTAssertNil(previousPath)
            var reloaded = try testModel().0
            // A fresh prepared snapshot is the path used after replacing/deleting layers.
            reloaded.layers.removeFirst()
            let deleted = try WSSStaticResources(
                scene: reloaded.scene(), assets: assets, device: device)
            XCTAssertNil(deleted.particles)
            (model, assets) = try testModel()
            resources = try WSSStaticResources(scene: model.scene(), assets: assets, device: device)
        }
        print(
            "PRT4a resource transitions: 4 cycles, \(start.duration(to: .now)), obsolete buffer references gone"
        )
    }

    func testEncodedMetalCommandRetainsBuffersUntilCompletion() async throws {
        let device = try gpu.device()
        let event = try XCTUnwrap(device.makeSharedEvent())
        defer { event.signaledValue = 1 }
        weak var population: MTLBuffer?
        weak var path: MTLBuffer?
        weak var patch: MTLBuffer?
        try autoreleasepool {
            var command: MTLCommandBuffer?
            try autoreleasepool {
                let (model, assets) = try testModel()
                let source = try WSSStaticResources(
                    scene: model.scene(), assets: assets, device: device)
                population = source.particles?.populations.values.first
                path = source.particles?.paths[0]?.buffer
                patch = source.particles?.lightBand?.geometries[0]?.correction(pixel: 1)?.buffer
                let texture = try XCTUnwrap(
                    device.makeTexture(
                        descriptor: MTLTextureDescriptor.texture2DDescriptor(
                            pixelFormat: .bgra8Unorm, width: 960, height: 600, mipmapped: false)))
                let pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = texture
                pass.colorAttachments[0].loadAction = .clear
                pass.colorAttachments[0].storeAction = .store
                let work = try XCTUnwrap(source.queue.makeCommandBuffer())
                work.encodeWaitForEvent(event, value: 1)
                try source.encode(
                    command: work, descriptor: pass, size: CGSize(width: 960, height: 600), time: 0)
                work.commit()
                command = work
            }
            XCTAssertNotEqual(command?.status, .completed)
            XCTAssertNotNil(population)
            XCTAssertNotNil(path)
            XCTAssertNotNil(patch)
            event.signaledValue = 1
            command?.waitUntilCompleted()
            XCTAssertEqual(command?.status, .completed)
            command = nil
        }
        let completedAt = ContinuousClock.now
        for _ in 0..<100 where population != nil || path != nil || patch != nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        print("PRT4a Metal drain: \(completedAt.duration(to: .now)) after completion")
        XCTAssertNil(population)
        XCTAssertNil(path)
        XCTAssertNil(patch)
    }

}
