import AppKit
import Darwin
import XCTest
import simd

@testable import Wupsy

/// Open file descriptors of this process. Counting opens nothing itself.
enum DescriptorProbe {
    static func count() -> Int {
        (0..<Int32(16384)).reduce(0) { $0 + (fcntl($1, F_GETFD) >= 0 ? 1 : 0) }
    }
    /// Runs with the soft limit of an app started by launchd and restores it.
    @MainActor static func withSoftLimit(
        _ limit: rlim_t, _ body: @MainActor () async throws -> Void
    ) async throws {
        var original = rlimit()
        XCTAssertEqual(getrlimit(RLIMIT_NOFILE, &original), 0)
        var limited = original
        limited.rlim_cur = limit
        XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &limited), 0)
        defer { XCTAssertEqual(setrlimit(RLIMIT_NOFILE, &original), 0) }
        try await body()
    }
}

/// Samples the descriptor count while work runs, so that short peaks are seen.
final class DescriptorSampler: @unchecked Sendable {
    private let lock = NSLock()
    private var running = true
    private var highest = 0
    private var samples = 0
    private let done = DispatchSemaphore(value: 0)
    init() {
        Thread.detachNewThread { [self] in
            while true {
                let value = DescriptorProbe.count()
                lock.lock()
                highest = max(highest, value)
                samples += 1
                let next = running
                lock.unlock()
                if !next { break }
                usleep(500)
            }
            done.signal()
        }
    }
    func stop() -> (peak: Int, samples: Int) {
        lock.lock()
        running = false
        lock.unlock()
        done.wait()
        return (highest, samples)
    }
}

/// Long editing sessions under the descriptor limit of a normally started app,
/// through the production Canvas session, document, store and loader.
@MainActor final class WSSEditorDescriptorTests: XCTestCase {
    private final class Weak {
        weak var value: WSSImageGeneration?
        init(_ value: WSSImageGeneration) { self.value = value }
    }

    private func mask(
        _ doc: WSSEditorDocument, _ definition: WSSNativeImageDefinition?
    ) throws -> Data {
        var source = try doc.state.workingModel.assetSource(root: doc.project.handle.root)
        source.sessionAssets = doc.state.sessionAssets
        return try source.mask(for: WSSAssetID(value: XCTUnwrap(definition).asset)).pixels
    }

    private func loadedMask(_ project: WSSLoadedEditorProject, _ path: String) throws -> Data {
        try project.document.assetSource(root: project.handle.root)
            .mask(for: WSSAssetID(value: path)).pixels
    }

    func testFiveHundredPuddleStrokesWithUndoRedoSaveSaveAsAndReopen() async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        var generations: [Weak] = []
        var before = 0
        var closed = 0
        do {
            try await DescriptorProbe.withSoftLimit(256) {
                before = DescriptorProbe.count()
                let doc = helper.makeDocument(helper.helper.project)
                defer { doc.close() }
                var messages: [String] = []
                doc.presentMessage = { _, text in messages.append(text) }
                try doc.addSlimePuddle()
                let id = try XCTUnwrap(doc.selection?.layer)
                try doc.changeSlimePuddle(id, name: "Placement") {
                    $0.transform.center = [32, 32]
                    $0.transform.size = [256, 160]
                }
                try await doc.setSlimePuddleShape(id, .custom)
                let session = doc.maskCanvas
                await session.waitForBrushActivation()
                session.setBrush(true)
                await session.waitForBrushActivation()
                await session.waitForLoad()
                let transform = try XCTUnwrap(doc.slimePuddleLayer(id)).nativeTransform()
                var seen = Set<String>()
                @MainActor func collect() {
                    for (path, value) in doc.state.sessionAssets where seen.insert(path).inserted {
                        generations.append(Weak(value))
                    }
                }
                // Odd strokes erase what the even stroke before them painted.
                @MainActor func stroke(_ index: Int) async throws {
                    let pair = index / 2
                    let x = Float((pair * 37) % 81) / 100 - 0.4
                    let y = Float((pair * 53) % 71) / 100 - 0.35
                    let from = transform.point(SIMD2(x, y))
                    let to = transform.point(SIMD2(x + 0.08, y + Float(pair % 3) * 0.03))
                    let previous = doc.slimePuddleLayer(id)?.mask?.asset
                    await session.waitForLoad()
                    session.setDiameter(Double(6 + (pair * 7) % 23))
                    let began = session.begin(from, erase: index % 2 == 1)
                    guard began else {
                        throw LongSessionFailure(
                            "stroke \(index + 1) did not begin: \(session.error ?? "-")")
                    }
                    session.append((from + to) / 2)
                    session.finish(to)
                    await session.waitForFinish()
                    guard messages.isEmpty, doc.slimePuddleLayer(id)?.mask?.asset != previous
                    else {
                        throw LongSessionFailure(
                            "stroke \(index + 1) failed with \(DescriptorProbe.count()) "
                                + "descriptors: \(messages.first ?? session.error ?? "unchanged")")
                    }
                    collect()
                }
                let start = DescriptorProbe.count()
                let sampler = DescriptorSampler()
                var checkpoints: [Int] = []
                var durations: [Double] = []
                do {
                    for index in 0..<500 {
                        let time = ProcessInfo.processInfo.systemUptime
                        try await stroke(index)
                        durations.append(ProcessInfo.processInfo.systemUptime - time)
                        if (index + 1) % 50 == 0 { checkpoints.append(DescriptorProbe.count()) }
                    }
                } catch {
                    _ = sampler.stop()
                    throw error
                }
                func average(_ values: ArraySlice<Double>) -> Double {
                    values.reduce(0, +) / Double(max(1, values.count)) * 1000
                }
                // Undo and Redo over several states, then paint on after Undo.
                let painted = try XCTUnwrap(doc.slimePuddleLayer(id)?.mask)
                let paintedPixels = try mask(doc, painted)
                var states = [paintedPixels]
                for _ in 0..<40 {
                    doc.undoManager.undo()
                    states.append(try mask(doc, doc.slimePuddleLayer(id)?.mask))
                }
                for step in stride(from: 39, through: 0, by: -1) {
                    doc.undoManager.redo()
                    XCTAssertEqual(try mask(doc, doc.slimePuddleLayer(id)?.mask), states[step])
                }
                XCTAssertEqual(doc.slimePuddleLayer(id)?.mask, painted)
                for _ in 0..<25 { doc.undoManager.undo() }
                XCTAssertEqual(try mask(doc, doc.slimePuddleLayer(id)?.mask), states[25])
                for index in 600..<641 { try await stroke(index) }
                XCTAssertFalse(doc.undoManager.canRedo)

                let final = try XCTUnwrap(doc.slimePuddleLayer(id)?.mask)
                let finalPixels = try mask(doc, final)
                XCTAssertTrue(finalPixels.contains(255))
                let saved = await doc.save()
                XCTAssertTrue(saved, messages.first ?? "")
                XCTAssertFalse(doc.isDirty)

                let snapshot = try WSSSaveAsSnapshot(
                    document: doc.state.workingModel, state: doc.state,
                    source: doc.project.handle, name: "Copy")
                let receipt = try await helper.store.saveWSSAs(snapshot)
                XCTAssertEqual(try loadedMask(receipt.project, final.asset), finalPixels)

                // Painting and saving again after the first save.
                for index in 700..<721 { try await stroke(index) }
                let later = try XCTUnwrap(doc.slimePuddleLayer(id)?.mask)
                let laterPixels = try mask(doc, later)
                let savedAgain = await doc.save()
                XCTAssertTrue(savedAgain, messages.first ?? "")
                let loaded = sampler.stop()
                let after = DescriptorProbe.count()

                doc.close()
                await doc.waitForDraftCleanup()
                let reopened = try await WSSEditorProjectLoader().load(helper.helper.item)
                XCTAssertEqual(try loadedMask(reopened, later.asset), laterPixels)
                let copy = try await WSSEditorProjectLoader().load(receipt.project.handle.wallpaper)
                XCTAssertEqual(try loadedMask(copy, final.asset), finalPixels)

                print(
                    "DESCRIPTORS before=\(before) editor=\(start) every50=\(checkpoints) "
                        + "peak=\(loaded.peak) samples=\(loaded.samples) after=\(after) "
                        + "generations=\(generations.count)")
                print(
                    String(
                        format: "STROKE ms first100=%.1f last100=%.1f",
                        average(durations.prefix(100)), average(durations.suffix(100))))
                // 500 strokes, 41 after Undo, 21 after the first save and the empty shape.
                XCTAssertGreaterThanOrEqual(generations.count, 562)
                XCTAssertLessThan(loaded.peak, 128)
                XCTAssertLessThanOrEqual(after, start + 8)
                XCTAssertLessThanOrEqual((checkpoints.max() ?? 0) - (checkpoints.min() ?? 0), 8)
            }
        } catch {
            try await helper.tearDown()
            throw error
        }
        for _ in 0..<200 where generations.contains(where: { $0.value != nil }) {
            try await Task.sleep(for: .milliseconds(10))
        }
        closed = DescriptorProbe.count()
        print("DESCRIPTORS closed=\(closed)")
        XCTAssertEqual(generations.filter { $0.value != nil }.count, 0)
        XCTAssertLessThanOrEqual(closed, before + 8)
        try await helper.tearDown()
    }

    // MARK: Other users of the same staging files

    func testRippleAndCloudsMaskStrokesKeepDescriptorsBounded() async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        do {
            try await DescriptorProbe.withSoftLimit(256) {
                let doc = helper.doc!
                let start = DescriptorProbe.count()
                var peak = start
                for index in 0..<150 {
                    for layer in 0..<2 {
                        var stroke = try await doc.beginMaskStroke(
                            target: helper.target(layer: layer),
                            settings: .init(
                                diameter: 2, opacity: index % 2 == 0 ? 0.9 : 0.2, mode: .paint),
                            start: .zero)
                        try await doc.applyMaskStroke(XCTUnwrap(stroke.finish()))
                    }
                    peak = max(peak, DescriptorProbe.count())
                }
                XCTAssertEqual(doc.state.sessionAssets.count, 300)
                for _ in 0..<60 { doc.undoManager.undo() }
                for _ in 0..<60 { doc.undoManager.redo() }
                let saved = await doc.save()
                XCTAssertTrue(saved)
                print("DESCRIPTORS ripple+clouds start=\(start) peak=\(peak) generations=300")
                XCTAssertLessThan(peak, start + 24)
            }
        } catch {
            try await helper.tearDown()
            throw error
        }
        try await helper.tearDown()
    }

    func testRainAndFogCanvasStrokesKeepDescriptorsBounded() async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        do {
            try await DescriptorProbe.withSoftLimit(256) {
                let doc = helper.doc!
                var messages: [String] = []
                doc.presentMessage = { _, text in messages.append(text) }
                for add in [{ try doc.addRain() }, { try doc.addFog() }] {
                    try add()
                    let session = doc.maskCanvas
                    await session.waitForBrushActivation()
                    await session.waitForLoad()
                    if !session.brushEnabled { session.setBrush(true) }
                    await session.waitForBrushActivation()
                    let canvas = doc.state.workingModel.canvas
                    let center = SIMD2(Float(canvas.width), Float(canvas.height)) / 2
                    let start = DescriptorProbe.count()
                    var peak = start
                    let known = doc.state.sessionAssets.count
                    for index in 0..<150 {
                        await session.waitForLoad()
                        session.setDiameter(Double(8 + index % 5 * 4))
                        let offset = SIMD2<Float>(
                            Float(index / 2 % 7) - 3, Float(index / 2 % 5) - 2)
                        let paintsFog = doc.maskManagementTarget?.slot == .fog
                        XCTAssertTrue(
                            session.begin(center + offset, erase: (index % 2 == 0) == paintsFog),
                            "\(index) \(session.error ?? "-")")
                        session.finish(center + offset)
                        await session.waitForFinish()
                        peak = max(peak, DescriptorProbe.count())
                    }
                    XCTAssertEqual(messages, [])
                    let made = doc.state.sessionAssets.count - known
                    print("DESCRIPTORS direct start=\(start) peak=\(peak) generations=\(made)")
                    XCTAssertGreaterThanOrEqual(made, 100)
                    XCTAssertLessThan(peak, start + 24)
                }
                let saved = await doc.save()
                XCTAssertTrue(saved, messages.first ?? "")
            }
        } catch {
            try await helper.tearDown()
            throw error
        }
        try await helper.tearDown()
    }

    private func field() -> WSSVectorFieldAsset {
        .init(
            width: 4, height: 4, vectors: Data(repeating: 0, count: 64), coverage: nil,
            isNeutral: true)
    }

    func testEveryStagedAssetKindHoldsNoDescriptor() async throws {
        try await DescriptorProbe.withSoftLimit(256) {
            let start = DescriptorProbe.count()
            var held: [WSSImageGeneration] = []
            let region = try WSSFlowRegion.empty(size: SIMD2(4, 4))
            let image = try WSSImageImportTests().image()
            let importer = WSSImageImporter()
            for _ in 0..<200 {
                held.append(try await importer.normalize(image, extension: "png"))
                held.append(
                    try WSSEditorAssetGeneration.vectorField(field(), remainingBudget: 4096))
                held.append(try WSSEditorAssetGeneration.flowRegion(region, remainingBudget: 4096))
            }
            let full = DescriptorProbe.count()
            let time = ProcessInfo.processInfo.systemUptime
            for generation in held { _ = try generation.read() }
            print(
                String(
                    format: "READ microseconds per staged file=%.1f",
                    (ProcessInfo.processInfo.systemUptime - time) / Double(held.count) * 1e6))
            print(
                "DESCRIPTORS kinds start=\(start) held600=\(full) read=\(DescriptorProbe.count())")
            XCTAssertLessThanOrEqual(full, start + 4)
            XCTAssertLessThanOrEqual(DescriptorProbe.count(), start + 4)
            let files = held.map(\.stagingURL)
            held.removeAll()
            for file in files {
                XCTAssertFalse(
                    FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path))
            }
        }
    }

    // MARK: Missing, changed and unreadable staging files

    private func expect(
        _ expected: WSSStagingError, _ generation: WSSImageGeneration, _ name: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let before = DescriptorProbe.count()
        for _ in 0..<50 {
            XCTAssertThrowsError(try generation.read(), name, file: file, line: line) {
                XCTAssertEqual($0 as? WSSStagingError, expected, name, file: file, line: line)
            }
        }
        XCTAssertEqual(DescriptorProbe.count(), before, name, file: file, line: line)
    }

    private func staged() throws -> (WSSImageGeneration, Data) {
        let bytes = Data((0..<64).map { UInt8($0) })
        return (try WSSImageGeneration(bytes: bytes, width: 8, height: 8), bytes)
    }

    func testChangedStagingFilesAreRejected() throws {
        let files = FileManager.default
        let outside = files.temporaryDirectory.appendingPathComponent(
            "wupsy-test-" + UUID().uuidString)
        try files.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: outside) }

        let (missing, _) = try staged()
        try files.removeItem(at: missing.stagingURL)
        expect(.missing, missing, "missing file")

        let (gone, _) = try staged()
        try files.removeItem(at: gone.stagingURL.deletingLastPathComponent())
        expect(.missing, gone, "missing directory")

        // The same inode with other bytes of the same length.
        let (overwritten, _) = try staged()
        XCTAssertEqual(chmod(overwritten.stagingURL.path, 0o600), 0)
        let handle = try FileHandle(forWritingTo: overwritten.stagingURL)
        try handle.write(contentsOf: Data(repeating: 7, count: 64))
        try handle.close()
        expect(.changed, overwritten, "overwritten")

        let (grown, _) = try staged()
        XCTAssertEqual(chmod(grown.stagingURL.path, 0o600), 0)
        let append = try FileHandle(forWritingTo: grown.stagingURL)
        try append.seekToEnd()
        try append.write(contentsOf: Data([1]))
        try append.close()
        expect(.changed, grown, "grown")

        // Equal bytes in another file are still another file.
        let (replaced, bytes) = try staged()
        try files.removeItem(at: replaced.stagingURL)
        try bytes.write(to: replaced.stagingURL)
        expect(.changed, replaced, "replaced")

        let (linked, linkedBytes) = try staged()
        let target = outside.appendingPathComponent("target.png")
        try linkedBytes.write(to: target)
        try files.removeItem(at: linked.stagingURL)
        try files.createSymbolicLink(at: linked.stagingURL, withDestinationURL: target)
        expect(.changed, linked, "file symlink")

        let (pipe, _) = try staged()
        try files.removeItem(at: pipe.stagingURL)
        XCTAssertEqual(mkfifo(pipe.stagingURL.path, 0o600), 0)
        expect(.changed, pipe, "FIFO")

        // Cleanup never follows a replaced directory.
        var swapped: WSSImageGeneration? = try staged().0
        let directory = try XCTUnwrap(swapped).stagingURL.deletingLastPathComponent()
        let moved = outside.appendingPathComponent("moved")
        try files.moveItem(at: directory, to: moved)
        try files.createSymbolicLink(at: directory, withDestinationURL: moved)
        expect(.changed, try XCTUnwrap(swapped), "directory symlink")
        swapped = nil
        XCTAssertTrue(files.fileExists(atPath: moved.appendingPathComponent("asset.png").path))
        try files.removeItem(at: directory)
    }

    private func stagingDirectories() throws -> Set<String> {
        Set(
            try FileManager.default.subpathsOfDirectory(
                atPath: ProductPaths.current.temporaryRoot.path
            ).filter { $0.contains("/wupsy-editor-") && !$0.contains("/asset.") })
    }

    /// Uses up every descriptor but `free`, runs `body` and releases them.
    private func exhausted(free: Int, _ body: () -> Void) {
        var taken: [Int32] = []
        while true {
            let fd = open("/dev/null", O_RDONLY)
            if fd < 0 { break }
            taken.append(fd)
        }
        for _ in 0..<free { if let fd = taken.popLast() { close(fd) } }
        body()
        for fd in taken { close(fd) }
    }

    func testExhaustionAndFailedStagingAreReportedAndLeakNothing() async throws {
        try await DescriptorProbe.withSoftLimit(256) {
            let (generation, bytes) = try staged()
            let before = DescriptorProbe.count()
            let directories = try stagingDirectories()
            for free in 0..<2 {
                var errors: [Error] = []
                exhausted(free: free) {
                    do { _ = try generation.read() } catch { errors.append(error) }
                    do { _ = try WSSImageGeneration(bytes: bytes, width: 8, height: 8) } catch {
                        errors.append(error)
                    }
                }
                XCTAssertEqual(errors.count, 2, "\(free)")
                for error in errors {
                    XCTAssertEqual((error as? WSSResourceExhaustion)?.code, EMFILE, "\(error)")
                }
            }
            struct Interrupted: Error {}
            for _ in 0..<50 {
                XCTAssertThrowsError(
                    try WSSEditorAssetGeneration.vectorField(
                        field(), remainingBudget: 4096,
                        checkpoint: { if $0 == .assetPartialWrite { throw Interrupted() } }))
                XCTAssertThrowsError(
                    try WSSMaskPreparation.prepareGeneration(
                        WSSMaskBitmap(
                            width: 2, height: 1, uvScale: SIMD2(1, 1), pixels: Data([0, 255])),
                        remainingBudget: 0))
            }
            XCTAssertEqual(DescriptorProbe.count(), before)
            XCTAssertEqual(try stagingDirectories(), directories)
            XCTAssertEqual(try generation.read(), bytes)
        }
    }

    func testRejectedStrokesKeepTheDocumentAndNameTheCause() async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        do {
            let doc = helper.doc!
            var messages: [String] = []
            doc.presentMessage = { _, text in messages.append(text) }
            try doc.addSlimePuddle()
            let id = try XCTUnwrap(doc.selection?.layer)
            try doc.changeSlimePuddle(id, name: "Placement") {
                $0.transform.center = [32, 32]
                $0.transform.size = [64, 48]
            }
            try await doc.setSlimePuddleShape(id, .custom)
            let session = doc.maskCanvas
            await session.waitForBrushActivation()
            session.setBrush(true)
            await session.waitForBrushActivation()
            await session.waitForLoad()
            session.setDiameter(8)
            let transform = try XCTUnwrap(doc.slimePuddleLayer(id)).nativeTransform()
            @MainActor func paint(_ x: Float) async {
                await session.waitForLoad()
                XCTAssertTrue(session.begin(transform.point(SIMD2(x, 0)), erase: false))
                session.finish(transform.point(SIMD2(x, 0.2)))
                await session.waitForFinish()
            }
            await paint(-0.3)
            await session.waitForLoad()
            XCTAssertEqual(messages, [])

            // Descriptors run out between pointer down and pointer up.
            let model = doc.state.workingModel
            let assets = Set(doc.state.sessionAssets.keys)
            let undoName = doc.undoManager.undoActionName
            try await DescriptorProbe.withSoftLimit(256) {
                XCTAssertTrue(session.begin(transform.point(SIMD2(0, 0)), erase: false))
                var taken: [Int32] = []
                while true {
                    let fd = open("/dev/null", O_RDONLY)
                    if fd < 0 { break }
                    taken.append(fd)
                }
                session.finish(transform.point(SIMD2(0, 0.2)))
                await session.waitForFinish()
                for fd in taken { close(fd) }
            }
            XCTAssertEqual(messages, [EditorText.maskStrokeResourceError.text])
            XCTAssertEqual(
                session.lastFailure, "mask apply failed: resource-exhausted errno=\(EMFILE)")
            XCTAssertEqual(doc.state.workingModel, model)
            XCTAssertEqual(Set(doc.state.sessionAssets.keys), assets)
            XCTAssertEqual(doc.undoManager.undoActionName, undoName)
            XCTAssertFalse(doc.interactionLocked)

            // The same stroke succeeds once descriptors are free again.
            messages = []
            await paint(0)
            XCTAssertEqual(messages, [])
            XCTAssertNotEqual(doc.state.workingModel, model)
            await session.waitForLoad()

            // The staged mask of the current state disappears.
            let current = doc.state.workingModel
            let path = try XCTUnwrap(doc.slimePuddleLayer(id)?.mask?.asset)
            var staged: URL?
            var content = Data()
            do {
                let generation = try XCTUnwrap(doc.state.sessionAssets[path])
                staged = generation.stagingURL
                content = try generation.read()
            }
            XCTAssertTrue(session.begin(transform.point(SIMD2(0.3, 0)), erase: false))
            try FileManager.default.removeItem(at: XCTUnwrap(staged))
            session.finish(transform.point(SIMD2(0.3, 0.2)))
            await session.waitForFinish()
            XCTAssertEqual(messages, [WSSMaskDiagnostics.strokeMessage(WSSStagingError.missing)])
            XCTAssertEqual(session.lastFailure, "mask apply failed: staging-file missing")
            XCTAssertEqual(doc.state.workingModel, current)
            XCTAssertFalse(content.isEmpty)
            let saved = await doc.save()
            XCTAssertFalse(saved)
            XCTAssertTrue(doc.isDirty)
            // An earlier state is still complete and can be saved.
            doc.undoManager.undo()
            XCTAssertEqual(doc.state.workingModel, model)
            let recovered = await doc.save()
            XCTAssertTrue(recovered, messages.joined(separator: " | "))
        } catch {
            try await helper.tearDown()
            throw error
        }
        try await helper.tearDown()
    }

    func testLoggedCausesCarryNoPathsOrContent() {
        let secret = "/Users/someone/Private Wallpaper/mask.png"
        let errors: [Error] = [
            WSSSaveError.writeFailed(secret), WSSDocumentError.missingAsset(secret),
            CocoaError(.fileReadNoSuchFile, userInfo: [NSFilePathErrorKey: secret]),
            NSError(domain: NSPOSIXErrorDomain, code: 2, userInfo: [NSFilePathErrorKey: secret]),
        ]
        for error in errors {
            let text = WSSMaskDiagnostics.summary(.apply, error)
            XCTAssertFalse(text.contains("Private"), text)
            XCTAssertFalse(text.contains("/Users"), text)
        }
        XCTAssertTrue(
            WSSMaskDiagnostics.summary(.apply, WSSSaveError.writeFailed(secret))
                .contains("WSSSaveError.writeFailed"))
        XCTAssertTrue(
            WSSMaskDiagnostics.summary(.apply, WSSMaskError.stale).contains("WSSMaskError.stale"))
        for resource in [
            EditorText.maskStrokeResourceError, .maskStrokeStagingBudget, .errorResources,
            .workFileMissing, .workFileChanged, .workFileOptions,
        ] {
            XCTAssertNotEqual(
                resource.localized(language: "de"), resource.localized(language: "en"))
        }
    }
}

/// A failed step of the long session, with the stroke number in the message.
struct LongSessionFailure: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}
