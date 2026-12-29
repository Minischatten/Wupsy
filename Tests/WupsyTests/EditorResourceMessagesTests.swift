import XCTest

@testable import Wupsy

/// Work order 30: understandable editor messages for resource limits, disabled
/// actions and unusable temporary editor files. Only synthetic projects in isolated
/// test folders; nothing here touches a library, a temporary directory of the user
/// or a global cleanup.
@MainActor final class EditorResourceMessagesTests: XCTestCase {
    private var lab: WSSEditorProjectTests!
    override func setUp() async throws {
        lab = WSSEditorProjectTests()
        try lab.setUpWithError()
    }
    override func tearDown() async throws {
        try lab.tearDownWithError()
        lab = nil
    }

    // MARK: Fixtures

    private func imageLayer(effects: Int = 0, size: Int = 64) -> [String: Any] {
        [
            "image": "assets/base.png",
            "transform": ["center": [size / 2, size / 2], "size": [size, size]],
            "composition": "replace",
            "effects": (0..<effects).map { _ in WSSSceneCodecTests().ripple() },
        ]
    }
    private func rainLayer(size: Int) -> [String: Any] {
        [
            "type": "rain",
            "region": ["x": 0, "y": 0, "width": size, "height": size],
            "composition": "sourceOver",
            "rain": [
                "direction": 0, "speed": 900, "density": 10, "length": 32, "width": 1.2,
                "opacity": ["min": 0.08, "max": 0.24], "seed": 1,
            ],
        ]
    }
    private func scene(canvas: Int = 64, layers: [[String: Any]]) -> [String: Any] {
        [
            "format": "wss-scene", "version": 1, "title": "Resource messages",
            "canvas": ["width": canvas, "height": canvas], "layers": layers,
        ]
    }
    private struct Opened {
        let doc: WSSEditorDocument
        let item: Wallpaper
        let store: ManagedWallpaperStore
        let storage: URL
    }
    private func open(_ json: [String: Any]) async throws -> Opened {
        let item = try lab.native()
        try JSONSerialization.data(withJSONObject: json).write(to: item.url)
        let storage = lab.root.appendingPathComponent("library.json")
        try JSONEncoder().encode([item]).write(to: storage)
        let store = ManagedWallpaperStore(storage: storage)
        let project = try await WSSEditorProjectLoader().load(item)
        let doc = WSSEditorDocument(
            project: project,
            save: { snapshot in
                let candidate = try await WSSManifestSaveValidator().prepare(
                    snapshot, handle: project.handle)
                return try await store.commitWSSManifest(candidate)
            })
        return Opened(doc: doc, item: item, store: store, storage: storage)
    }
    private func tree(_ root: URL) throws -> [String: Data] {
        var result: [String: Data] = [:]
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        while let url = files?.nextObject() as? URL {
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            result[url.path] = isDirectory.boolValue ? Data("dir".utf8) : try Data(contentsOf: url)
        }
        return result
    }

    // MARK: Disabled effects (6)

    func testLayerEffectLimitIsExplainedAndLiftsWhenAnEffectIsDeleted() async throws {
        let opened = try await open(scene(layers: [imageLayer(effects: 31)]))
        let doc = opened.doc
        defer { doc.close() }
        doc.select(.layer(doc.identity.layers[0].id))
        XCTAssertNil(doc.effectAddBlock)
        for kind in WSSAddableEffect.allCases { XCTAssertTrue(doc.canAddEffect(kind), "\(kind)") }
        try doc.addEffect(.ripple)
        XCTAssertEqual(doc.identity.layers[0].effects.count, 32)

        XCTAssertEqual(doc.effectAddBlock, .layerLimit(32))
        for kind in WSSAddableEffect.allCases { XCTAssertFalse(doc.canAddEffect(kind), "\(kind)") }
        // The disabled action stays a no-op.
        let model = doc.state.workingModel
        try doc.addEffect(.clouds)
        XCTAssertEqual(doc.state.workingModel, model)

        // The text names this layer and its limit, not the wallpaper-wide one.
        let english = try XCTUnwrap(doc.effectAddBlock).localized(language: "en")
        let german = try XCTUnwrap(doc.effectAddBlock).localized(language: "de")
        XCTAssertTrue(english.hasPrefix("This image layer already has the maximum of 32 effects."))
        XCTAssertTrue(
            german.hasPrefix("Diese Bildebene hat bereits die höchste Anzahl von 32 Effekten."))
        XCTAssertFalse(english.contains("passes"))
        XCTAssertFalse(german.contains("Effektdurchläufe"))

        // Deleting an effect of the layer lifts the limit and the explanation.
        let last = try XCTUnwrap(doc.identity.layers[0].effects.last)
        doc.select(.effect(doc.identity.layers[0].id, last))
        try doc.deleteEffect(.effect(doc.identity.layers[0].id, last))
        doc.select(.layer(doc.identity.layers[0].id))
        XCTAssertNil(doc.effectAddBlock)
        for kind in WSSAddableEffect.allCases { XCTAssertTrue(doc.canAddEffect(kind), "\(kind)") }
    }

    func testSceneEffectPassLimitIsExplainedSeparatelyFromTheLayerLimit() async throws {
        // Eight full layers use all 256 passes; the ninth layer is still empty.
        let layers = (0..<8).map { _ in imageLayer(effects: 32) } + [imageLayer(effects: 0)]
        let opened = try await open(scene(layers: layers))
        let doc = opened.doc
        defer { doc.close() }
        doc.select(.layer(doc.identity.layers[8].id))
        XCTAssertEqual(doc.effectAddBlock, .sceneLimit(256))
        for kind in WSSAddableEffect.allCases { XCTAssertFalse(doc.canAddEffect(kind), "\(kind)") }
        let english = try XCTUnwrap(doc.effectAddBlock).localized(language: "en")
        let german = try XCTUnwrap(doc.effectAddBlock).localized(language: "de")
        XCTAssertTrue(english.contains("maximum of 256 effect passes"))
        XCTAssertTrue(german.contains("höchstmöglichen 256 Effektdurchläufe"))

        // A full layer reports its own, more specific limit.
        doc.select(.layer(doc.identity.layers[0].id))
        XCTAssertEqual(doc.effectAddBlock, .layerLimit(32))

        // One deleted effect anywhere lifts the wallpaper-wide limit.
        let first = try XCTUnwrap(doc.identity.layers[0].effects.first)
        doc.select(.effect(doc.identity.layers[0].id, first))
        try doc.deleteEffect(.effect(doc.identity.layers[0].id, first))
        doc.select(.layer(doc.identity.layers[8].id))
        XCTAssertNil(doc.effectAddBlock)
        for kind in WSSAddableEffect.allCases { XCTAssertTrue(doc.canAddEffect(kind), "\(kind)") }
    }

    func testEffectsNeedAnImageLayerAndTheExplanationFollowsTheSelection() async throws {
        let opened = try await open(scene(layers: [imageLayer(effects: 1)]))
        let doc = opened.doc
        defer { doc.close() }
        doc.select(.layer(doc.identity.layers[0].id))
        XCTAssertNil(doc.effectAddBlock)
        try doc.addRain()
        XCTAssertEqual(doc.effectAddBlock, .needsImageLayer)
        for kind in WSSAddableEffect.allCases { XCTAssertFalse(doc.canAddEffect(kind), "\(kind)") }
        let english = try XCTUnwrap(doc.effectAddBlock).localized(language: "en")
        let german = try XCTUnwrap(doc.effectAddBlock).localized(language: "de")
        XCTAssertEqual(english, "Select an image layer to add image effects.")
        XCTAssertEqual(german, "Wähle eine Bildebene aus, um Bildeffekte hinzuzufügen.")
        doc.select(.layer(doc.identity.layers[0].id))
        XCTAssertNil(doc.effectAddBlock)
        XCTAssertTrue(doc.canAddEffect(.ripple))
        doc.select(nil)
        XCTAssertEqual(doc.effectAddBlock, .needsImageLayer)
    }

    func testEffectAddBlockTextsAreCompleteInBothLanguagesWithTheirNumbers() {
        for block in [
            WSSEffectAddBlock.needsImageLayer, .layerLimit(32), .sceneLimit(256),
        ] {
            let english = block.localized(language: "en")
            let german = block.localized(language: "de")
            XCTAssertNotEqual(english, german)
            XCTAssertEqual(block.localized(language: "zz"), english)
            XCTAssertFalse(english.contains("%"))
            XCTAssertFalse(german.contains("%"))
            XCTAssertFalse(german.contains("effect"))
        }
        XCTAssertEqual(WSSImageEffectPlan.maximumStages, 32)
        XCTAssertEqual(WSSImageEffectPlan.maximumPassesPerScene, 256)
    }

    // MARK: Limits stay what they were

    func testResourceLimitsAreUnchanged() {
        XCTAssertEqual(WSSImageEffectPlan.maximumStages, 32)
        XCTAssertEqual(WSSImageEffectPlan.maximumPassesPerLayer, 64)
        XCTAssertEqual(WSSImageEffectPlan.maximumPassesPerScene, 256)
        XCTAssertEqual(WSSVectorFieldEditorBudget.sessionGenerationLimit, 128 * 1024 * 1024)
        XCTAssertEqual(WSSVectorFieldEditorBudget.workingDataLimit, 128 * 1024 * 1024)
        XCTAssertEqual(WSSImageImporter.stagingLimit, 512 * 1024 * 1024)
        XCTAssertEqual(WSSEditorLimitError(limit: .rainMasks).maximum, 32)
        XCTAssertEqual(WSSEditorLimitError(limit: .fogMasks).maximum, 32)
        XCTAssertEqual(WSSEditorLimitError(limit: .rippleMasks).maximum, 32)
        XCTAssertEqual(WSSEditorLimitError(limit: .cloudsMasks).maximum, 32)
        XCTAssertEqual(WSSEditorLimitError(limit: .effectPasses).maximum, 256)
        XCTAssertEqual(WSSRainPopulation.budget, 8192)
    }

    // MARK: Rain masks (5.1)

    func testRainMasksStopAtTheSharedMaskBudgetWithTheRainMaskMessage() async throws {
        // 4096 × 4096 rain regions: every mask is 16 MiB, two of them reach the 32 MiB limit.
        let size = 4096
        let opened = try await open(
            scene(
                canvas: size,
                layers: [
                    imageLayer(size: size), rainLayer(size: size), rainLayer(size: size),
                    rainLayer(size: size),
                ]))
        let doc = opened.doc
        defer { doc.close() }
        var presented: [(String, String)] = []
        doc.presentMessage = { presented.append(($0, $1)) }

        for index in [1, 2] {
            doc.select(.layer(doc.identity.layers[index].id))
            XCTAssertTrue(doc.canManageMask(.create))
            await doc.performMaskAction(.create)
            XCTAssertEqual(presented.count, 0, "mask \(index) fits")
            XCTAssertNotNil(doc.selectedMaskTarget)
        }
        let before = doc.state.workingModel
        let assets = Set(doc.state.sessionAssets.keys)
        let undo = doc.undoManager.undoActionName

        doc.select(.layer(doc.identity.layers[3].id))
        XCTAssertTrue(doc.canManageMask(.create))
        await doc.performMaskAction(.create)

        XCTAssertEqual(presented.count, 1)
        XCTAssertEqual(presented[0].0, EditorText.maskChangeError.text)
        XCTAssertEqual(
            presented[0].1,
            EditorErrorPresentation.message(WSSEditorLimitError(limit: .rainMasks)))
        let english = WSSEditorLimitError(limit: .rainMasks).localized(language: "en")
        let german = WSSEditorLimitError(limit: .rainMasks).localized(language: "de")
        XCTAssertTrue(english.contains("Rain masks of a wallpaper can use at most 32 MiB"))
        XCTAssertTrue(
            german.contains("Die Regenmasken eines Wallpapers dürfen zusammen höchstens 32 MiB"))
        // The rejected change changed nothing: no model, resource or history entry.
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertEqual(Set(doc.state.sessionAssets.keys), assets)
        XCTAssertEqual(doc.undoManager.undoActionName, undo)
        XCTAssertNil(doc.selectedMaskTarget)

        // The limit is not a one-way door: removing one mask makes room again.
        doc.select(.layer(doc.identity.layers[1].id))
        presented = []
        await doc.performMaskAction(.remove)
        XCTAssertEqual(presented.count, 0)
        doc.select(.layer(doc.identity.layers[3].id))
        await doc.performMaskAction(.create)
        XCTAssertEqual(presented.count, 0)
        XCTAssertNotNil(doc.selectedMaskTarget)
    }

    func testMaskFailureCategoriesStayDistinct() {
        let messages = [
            WSSMaskError.invalid, .budget, .stale, .unsupported, .transaction,
        ].map { EditorErrorPresentation.message($0, language: "de") }
        XCTAssertEqual(Set(messages).count, messages.count)
        let limit = EditorErrorPresentation.message(
            WSSEditorLimitError(limit: .rainMasks), language: "de")
        XCTAssertFalse(messages.contains(limit))
        // The budget wording promises nothing the change did not do.
        XCTAssertTrue(
            EditorErrorPresentation.message(WSSMaskError.budget, language: "en")
                .contains("was not applied"))
    }

    // MARK: Unusable temporary files (7, 8)

    func testFaultCategoriesFollowTheExistingChecksOnly() {
        XCTAssertEqual(WSSEditorResourceFault(WSSStagingError.missing), .fileMissing)
        XCTAssertEqual(WSSEditorResourceFault(WSSStagingError.changed), .fileChanged)
        XCTAssertEqual(
            WSSEditorResourceFault(WSSResourceExhaustion(code: EMFILE)), .systemResources)
        XCTAssertNil(WSSEditorResourceFault(WSSImageImportError.storage))
        XCTAssertNil(WSSEditorResourceFault(WSSSaveError.externalConflict))
        XCTAssertNil(WSSEditorResourceFault(CocoaError(.fileReadNoSuchFile)))
    }

    func testMessagesNameCauseSavedStateAndWaysOutPerAction() {
        let faults: [WSSEditorResourceFault] = [.fileMissing, .fileChanged, .systemResources]
        let contexts: [EditorErrorPresentation.WorkFileContext] = [
            .operation, .save, .saveAs, .firstSave,
        ]
        var seen: Set<String> = []
        for fault in faults {
            for context in contexts {
                let english = EditorErrorPresentation.workFileMessage(
                    fault, context: context, language: "en")
                let german = EditorErrorPresentation.workFileMessage(
                    fault, context: context, language: "de")
                XCTAssertNotEqual(english, german)
                XCTAssertEqual(
                    EditorErrorPresentation.workFileMessage(
                        fault, context: context, language: "zz"),
                    english)
                XCTAssertTrue(
                    seen.insert(german).inserted
                        || (fault == .systemResources && context == .operation),
                    "\(fault) \(context)")
                for text in [english, german] {
                    XCTAssertFalse(text.contains("%"), text)
                    // Cause: no invented culprit and no destination blamed for a lost file.
                    for word in [
                        "macOS", "Systembereinigung", "cleanup", "gelöscht", "deleted",
                        "Zielordner", "folder", "Schreibberechtigung", "permission", "Dateiname",
                        "WSS", "errno", "Swift",
                    ] { XCTAssertFalse(text.contains(word), "\(word): \(text)") }
                }
            }
        }
        // Missing and changed are told apart.
        XCTAssertNotEqual(
            EditorErrorPresentation.workFileMessage(.fileMissing, context: .save, language: "de"),
            EditorErrorPresentation.workFileMessage(.fileChanged, context: .save, language: "de"))

        let save = EditorErrorPresentation.workFileMessage(
            .fileMissing, context: .save, language: "en")
        XCTAssertTrue(save.contains("The last saved version is unchanged"))
        XCTAssertTrue(save.contains("you return to the last saved version"))
        XCTAssertTrue(save.contains("loses editing steps or content"))
        XCTAssertTrue(save.contains("does not work in every case"))

        let saveAs = EditorErrorPresentation.workFileMessage(
            .fileMissing, context: .saveAs, language: "en")
        XCTAssertTrue(saveAs.contains("No copy was created"))
        XCTAssertTrue(saveAs.contains("original wallpaper is unchanged"))
        // Another destination folder would not bring the file back.
        XCTAssertFalse(saveAs.contains("choose") || saveAs.contains("Choose"))

        // A never saved wallpaper has no last saved version to point at or to return to.
        for language in ["en", "de"] {
            let first = EditorErrorPresentation.workFileMessage(
                .fileMissing, context: .firstSave, language: language)
            XCTAssertFalse(first.contains(language == "en" ? "last saved" : "zuletzt gesicherte"))
            XCTAssertTrue(
                first.contains(language == "en" ? "no saved version" : "noch keine gesicherte"))
            XCTAssertFalse(first.contains(language == "en" ? "reopen" : "erneut öffnest"))
            XCTAssertFalse(first.contains(language == "en" ? "original" : "ursprüngliche"))
        }
        // System resources: nothing to undo, only to free and retry.
        let resources = EditorErrorPresentation.workFileMessage(
            .systemResources, context: .save, language: "en")
        XCTAssertTrue(resources.contains("Free resources and try again."))
        XCTAssertFalse(resources.contains("undo"))
    }

    func testSaveNamesTheMissingFileAndKeepsTheSavedProjectUntouched() async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        do {
            let doc = helper.doc!
            var presented: [(String, String)] = []
            doc.presentMessage = { presented.append(($0, $1)) }
            try await helper.paint(opacity: 0.4)
            let result1 = await doc.save()
            XCTAssertTrue(result1)
            let saved = doc.state.workingModel
            try await helper.paint(opacity: 0.8)
            let current = doc.state.workingModel
            let path = try XCTUnwrap(helper.mask(current))
            let generation = try XCTUnwrap(doc.state.sessionAssets[path])
            let staged = generation.stagingURL
            let root = doc.project.handle.root
            let projectBefore = try tree(root)

            try FileManager.default.removeItem(at: staged)
            let result2 = await doc.save()
            XCTAssertFalse(result2)

            XCTAssertEqual(presented.count, 1)
            XCTAssertEqual(presented[0].0, EditorText.saveError.text)
            XCTAssertEqual(
                presented[0].1,
                EditorErrorPresentation.workFileMessage(.fileMissing, context: .save))
            XCTAssertFalse(presented[0].1.contains(EditorText.errorSaveValidation.text))
            // The last saved version and the project folder are byte for byte unchanged.
            XCTAssertEqual(try tree(root), projectBefore)
            XCTAssertEqual(doc.state.savedModel, saved)
            // Nothing was replaced, substituted or recreated, and nothing else changed.
            XCTAssertEqual(doc.state.workingModel, current)
            XCTAssertTrue(doc.isDirty)
            XCTAssertFalse(FileManager.default.fileExists(atPath: staged.path))
            XCTAssertTrue(doc.state.sessionAssets[path] === generation)
            // A repeated attempt reports the same thing and still writes nothing.
            presented = []
            let result3 = await doc.save()
            XCTAssertFalse(result3)
            XCTAssertEqual(presented.count, 1)
            XCTAssertEqual(try tree(root), projectBefore)
        } catch {
            try await helper.tearDown()
            throw error
        }
        try await helper.tearDown()
    }

    func testSaveTellsAChangedFileFromAMissingOne() async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        do {
            let doc = helper.doc!
            var presented: [(String, String)] = []
            doc.presentMessage = { presented.append(($0, $1)) }
            try await helper.paint(opacity: 0.6)
            let path = try XCTUnwrap(helper.mask(doc.state.workingModel))
            let staged = try XCTUnwrap(doc.state.sessionAssets[path]).stagingURL
            XCTAssertEqual(chmod(staged.path, 0o600), 0)
            let handle = try FileHandle(forWritingTo: staged)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data([1, 2, 3]))
            try handle.close()
            let result4 = await doc.save()
            XCTAssertFalse(result4)
            XCTAssertEqual(
                presented.map(\.1),
                [EditorErrorPresentation.workFileMessage(.fileChanged, context: .save)])
        } catch {
            try await helper.tearDown()
            throw error
        }
        try await helper.tearDown()
    }

    func testAStateOnlyUndoStillHoldsIsReportedWhenSavingIt() async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        do {
            let doc = helper.doc!
            var presented: [(String, String)] = []
            doc.presentMessage = { presented.append(($0, $1)) }
            try await helper.paint(opacity: 0.3)
            let first = doc.state.workingModel
            try await helper.paint(opacity: 0.9)
            let second = doc.state.workingModel
            let firstFile = try XCTUnwrap(
                doc.state.sessionAssets[try XCTUnwrap(helper.mask(first))]
            ).stagingURL
            try FileManager.default.removeItem(at: firstFile)

            // The current state does not need the lost file and saves.
            let result5 = await doc.save()
            XCTAssertTrue(result5)
            XCTAssertEqual(doc.state.savedModel, second)
            XCTAssertEqual(presented.count, 0)
            // Undoing into the lost state works; saving that state is reported.
            doc.undoManager.undo()
            XCTAssertEqual(doc.state.workingModel, first)
            let result6 = await doc.save()
            XCTAssertFalse(result6)
            XCTAssertEqual(
                presented.map(\.1),
                [EditorErrorPresentation.workFileMessage(.fileMissing, context: .save)])
            XCTAssertEqual(doc.state.savedModel, second)
            XCTAssertFalse(FileManager.default.fileExists(atPath: firstFile.path))
            // Redo returns to a state that can be saved again.
            doc.undoManager.redo()
            XCTAssertEqual(doc.state.workingModel, second)
            XCTAssertFalse(doc.isDirty)
        } catch {
            try await helper.tearDown()
            throw error
        }
        try await helper.tearDown()
    }

    func testAStateOnlyRedoStillHoldsIsReportedWhenSavingIt() async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        do {
            let doc = helper.doc!
            var presented: [(String, String)] = []
            doc.presentMessage = { presented.append(($0, $1)) }
            try await helper.paint(opacity: 0.3)
            let first = doc.state.workingModel
            try await helper.paint(opacity: 0.9)
            let second = doc.state.workingModel
            let secondFile = try XCTUnwrap(
                doc.state.sessionAssets[try XCTUnwrap(helper.mask(second))]
            ).stagingURL
            doc.undoManager.undo()
            XCTAssertEqual(doc.state.workingModel, first)
            try FileManager.default.removeItem(at: secondFile)

            let result7 = await doc.save()
            XCTAssertTrue(result7)
            XCTAssertEqual(doc.state.savedModel, first)
            XCTAssertEqual(presented.count, 0)
            // Redoing into the lost state works; saving that state is reported.
            doc.undoManager.redo()
            XCTAssertEqual(doc.state.workingModel, second)
            let result8 = await doc.save()
            XCTAssertFalse(result8)
            XCTAssertEqual(
                presented.map(\.1),
                [EditorErrorPresentation.workFileMessage(.fileMissing, context: .save)])
            XCTAssertEqual(doc.state.savedModel, first)
            // Undo returns to a state whose files exist; nothing was replaced meanwhile.
            doc.undoManager.undo()
            XCTAssertEqual(doc.state.workingModel, first)
            XCTAssertFalse(doc.isDirty)
            XCTAssertFalse(FileManager.default.fileExists(atPath: secondFile.path))
        } catch {
            try await helper.tearDown()
            throw error
        }
        try await helper.tearDown()
    }

    func testSaveAsWithAMissingFileCreatesNoCopyAndNamesTheFile() async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        do {
            let doc = helper.doc!
            try await helper.paint(opacity: 0.5)
            let path = try XCTUnwrap(helper.mask(doc.state.workingModel))
            let staged = try XCTUnwrap(doc.state.sessionAssets[path]).stagingURL
            try FileManager.default.removeItem(at: staged)
            let library = helper.helper.helper.root
            let before = try tree(library)
            let snapshot = try WSSSaveAsSnapshot(
                document: doc.state.workingModel, state: doc.state, source: doc.project.handle,
                name: "Copy")
            do {
                _ = try await helper.store.saveWSSAs(snapshot)
                XCTFail("Save As accepted a missing work file")
            } catch let error as WSSSaveAsError {
                XCTAssertEqual(error, .editorResource(.fileMissing, firstSave: false))
                XCTAssertEqual(
                    EditorText.saveAsDetail(error, language: "en"),
                    EditorErrorPresentation.workFileMessage(
                        .fileMissing, context: .saveAs, language: "en"))
                XCTAssertNotEqual(
                    EditorText.saveAsDetail(error, language: "en"),
                    EditorText.errorCopyInvalid.localized(language: "en"))
            }
            XCTAssertEqual(try tree(library), before)
        } catch {
            try await helper.tearDown()
            throw error
        }
        try await helper.tearDown()
    }

    func testDestinationFailuresKeepTheirOwnMessagesAndAreNotTakenForALostFile() async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        do {
            struct Injected: Error {}
            let original = helper.doc!
            let project = original.project
            let store = helper.store!
            let failing = WSSEditorDocument(
                project: project,
                save: { snapshot in
                    let candidate = try await WSSManifestSaveValidator().prepare(
                        snapshot, handle: project.handle)
                    return try await store.commitWSSManifest(
                        candidate, checkpoint: { if $0 == .createTemp { throw Injected() } })
                })
            original.close()
            helper.doc = failing
            var presented: [(String, String)] = []
            failing.presentMessage = { presented.append(($0, $1)) }
            try await helper.paint(opacity: 0.5)
            let manifest = try Data(contentsOf: project.handle.entry)
            let result9 = await failing.save()
            XCTAssertFalse(result9)
            XCTAssertEqual(presented.count, 1)
            XCTAssertEqual(presented[0].0, EditorText.saveError.text)
            // A real write problem keeps the write message and its technical detail.
            XCTAssertTrue(presented[0].1.hasPrefix(EditorText.errorSaveWrite.text), presented[0].1)
            for language in ["en", "de"] {
                XCTAssertFalse(
                    presented[0].1.contains(
                        EditorText.workFileMissing.localized(language: language)))
            }
            XCTAssertEqual(try Data(contentsOf: project.handle.entry), manifest)

            // The destination errors of Save and Save As keep their own wording.
            XCTAssertEqual(
                EditorErrorPresentation.message(WSSSaveAsError.collision, language: "de"),
                EditorText.errorCopyCollision.localized(language: "de"))
            XCTAssertEqual(
                EditorErrorPresentation.message(WSSSaveError.targetDisappeared, language: "de"),
                EditorText.errorSaveTarget.localized(language: "de"))
            for error in [
                WSSSaveAsError.collision, .storage, .invalid, .conflict, .budget, .cleanup,
                .library,
            ] {
                XCTAssertFalse(
                    EditorErrorPresentation.message(error, language: "en")
                        .contains("temporary editor file"), "\(error)")
            }
        } catch {
            try await helper.tearDown()
            throw error
        }
        try await helper.tearDown()
    }

    func testFirstSaveOfAnUnsavedWallpaperNamesTheLostFileWithoutASavedVersion() async throws {
        let drafts = WSSDraftTests()
        try await drafts.setUp()
        do {
            for lost in ["work file", "draft files"] {
                let project = try await drafts.draft()
                let store = drafts.store()
                let doc = drafts.editor(project, store: store)
                var presented: [(String, String)] = []
                doc.presentMessage = { presented.append(($0, $1)) }
                doc.select(.layer(doc.identity.layers[0].id))
                try doc.addEffect(.clouds)
                let model = doc.state.workingModel
                let storage = store.storage
                let library = try? Data(contentsOf: storage)
                if lost == "work file" {
                    for generation in doc.state.sessionAssets.values {
                        try FileManager.default.removeItem(at: generation.stagingURL)
                    }
                } else {
                    let assets = project.handle.root.appendingPathComponent("assets")
                    for name in try FileManager.default.contentsOfDirectory(atPath: assets.path) {
                        try FileManager.default.removeItem(at: assets.appendingPathComponent(name))
                    }
                }
                let result10 = await doc.save()
                XCTAssertFalse(result10, lost)
                XCTAssertEqual(presented.count, 1, lost)
                XCTAssertEqual(presented[0].0, EditorText.saveError.text)
                if lost == "work file" {
                    XCTAssertEqual(
                        presented[0].1,
                        EditorErrorPresentation.workFileMessage(.fileMissing, context: .firstSave))
                    XCTAssertFalse(presented[0].1.contains(EditorText.errorCopyInvalid.text))
                } else {
                    XCTAssertEqual(presented[0].1, EditorText.draftFilesUnavailable.text)
                    XCTAssertFalse(presented[0].1.contains(EditorText.errorSaveConflict.text))
                }
                // Nothing was published, the document is intact and still unsaved.
                XCTAssertEqual(try? Data(contentsOf: storage), library, lost)
                XCTAssertEqual(doc.state.workingModel, model, lost)
                XCTAssertTrue(doc.isDirty, lost)
                doc.close()
                await doc.waitForDraftCleanup()
                // The test's own synthetic draft: remove it, nothing else.
                try? FileManager.default.removeItem(at: project.handle.root)
            }
            for language in ["en", "de"] {
                let text = EditorText.draftFilesUnavailable.localized(language: language)
                XCTAssertFalse(
                    text.contains(language == "en" ? "last saved" : "zuletzt gesicherte"))
                XCTAssertFalse(text.contains(language == "en" ? "Reload" : "neu laden"))
            }
        } catch {
            try await drafts.tearDown()
            throw error
        }
        try await drafts.tearDown()
    }

    func testFirstSavePresentationOnlyReinterpretsDraftFileErrors() {
        // Only the two draft-file conditions change; every other error keeps its message.
        let unchanged: [Error] = [
            WSSSaveAsError.collision, WSSSaveAsError.conflict, WSSSaveError.writeFailed("detail"),
            WSSSaveError.validationFailed("detail"), WSSImagePublicationError.conflict,
        ]
        for error in unchanged {
            XCTAssertEqual(
                EditorErrorPresentation.firstSaveMessage(error, language: "en"),
                EditorErrorPresentation.message(error, language: "en"))
        }
        for error in [WSSSaveError.externalConflict, .targetDisappeared] {
            XCTAssertEqual(
                EditorErrorPresentation.firstSaveMessage(error, language: "de"),
                EditorText.draftFilesUnavailable.localized(language: "de"))
        }
        // An existing project keeps its reload guidance for an external change.
        XCTAssertEqual(
            EditorErrorPresentation.message(WSSSaveError.externalConflict, language: "en"),
            EditorText.errorSaveConflict.localized(language: "en"))
    }

    // MARK: Other operations

    func testGeneralAndStrokeMessagesNameTheFileAndKeepTheDocumentAsItWas() {
        for language in ["en", "de"] {
            let missing = EditorErrorPresentation.message(
                WSSStagingError.missing, language: language)
            let changed = EditorErrorPresentation.message(
                WSSStagingError.changed, language: language)
            XCTAssertNotEqual(missing, changed)
            XCTAssertTrue(
                missing.contains(EditorText.workFileMissing.localized(language: language)))
            XCTAssertTrue(
                changed.contains(EditorText.workFileChanged.localized(language: language)))
            XCTAssertTrue(
                missing.contains(EditorText.workFileNothingChanged.localized(language: language)))
            let stroke = WSSMaskDiagnostics.strokeMessage(
                WSSStagingError.missing, language: language)
            XCTAssertTrue(
                stroke.hasPrefix(EditorText.maskStrokeError.localized(language: language)))
            XCTAssertTrue(stroke.contains(EditorText.workFileMissing.localized(language: language)))
            XCTAssertEqual(
                WSSMaskDiagnostics.strokeMessage(
                    WSSResourceExhaustion(code: EMFILE), language: language),
                EditorText.maskStrokeResourceError.localized(language: language))
            XCTAssertEqual(
                WSSMaskDiagnostics.strokeMessage(
                    WSSImageImportError.stagingBudget, language: language),
                EditorText.maskStrokeStagingBudget.format(Int64(512), language: language))
            XCTAssertEqual(
                WSSMaskDiagnostics.strokeMessage(WSSMaskError.invalid, language: language),
                EditorText.maskStrokeError.localized(language: language))
        }
    }

    func testDirectionStrokeNamesAnUnusableFileOrResource() {
        let cases: [(Error, WSSDirectionCommitFailure.Category)] = [
            (WSSStagingError.missing, .workFile(.fileMissing)),
            (WSSStagingError.changed, .workFile(.fileChanged)),
            (WSSResourceExhaustion(code: ENOSPC), .workFile(.systemResources)),
            (WSSVectorFieldEditError.budget, .budget),
            (WSSImageImportError.storage, .storage),
        ]
        for (error, category) in cases {
            for stage in [WSSDirectionCommitFailure.Stage.paint, .adoption] {
                let failure = WSSDirectionCommitFailure(
                    stage: stage, cause: error, retainedVectorBytes: 0)
                XCTAssertEqual(failure.category, category, "\(error)")
                for language in ["en", "de"] {
                    let text = failure.localizedMessage(language: language)
                    if case .workFile = category {
                        XCTAssertTrue(
                            text.hasPrefix(
                                EditorText.directionCommitError.localized(language: language)))
                    }
                }
            }
        }
        let missing = WSSDirectionCommitFailure(
            stage: .paint, cause: WSSStagingError.missing, retainedVectorBytes: 0)
        XCTAssertTrue(
            missing.localizedMessage(language: "en").contains(
                EditorText.workFileMissing.localized(language: "en")))
        XCTAssertNotEqual(
            missing.localizedMessage(language: "en"), missing.localizedMessage(language: "de"))
    }

    // MARK: Shared budgets (5.2)

    func testSharedBudgetMessagesNameWhatCountsAndOnlyOfferWhatRelievesTheBudget() {
        let vector = EditorErrorPresentation.message(WSSVectorFieldEditError.budget, language: "en")
        let vectorDE = EditorErrorPresentation.message(
            WSSVectorFieldEditError.budget, language: "de")
        XCTAssertTrue(vector.contains("128 MiB"))
        XCTAssertTrue(vector.contains("direction fields and regions of Flow effects"))
        XCTAssertTrue(vector.contains("undo and redo steps still hold"))
        XCTAssertTrue(vector.contains("does not free the data of editing steps right away"))
        XCTAssertTrue(vector.contains("open it again to start with a new history"))
        XCTAssertTrue(vectorDE.contains("128 MiB"))
        XCTAssertTrue(vectorDE.contains("Richtungsfelder und Regionen der Strömungseffekte"))
        XCTAssertTrue(vectorDE.contains("Rückgängig- und Wiederholen-Schritte noch halten"))
        XCTAssertTrue(vectorDE.contains("nicht sofort frei"))
        // No promise that deleting an effect frees the budget at once.
        XCTAssertFalse(vector.contains("frees"))

        for language in ["en", "de"] {
            let staging = EditorErrorPresentation.message(
                WSSImageImportError.stagingBudget, language: language)
            XCTAssertTrue(staging.contains("512 MiB"))
            let history = language == "en" ? "undo and redo" : "Rückgängig- und Wiederholen"
            XCTAssertTrue(staging.contains(history), staging)
            // Removing a layer or mask does not free staged image and mask files.
            XCTAssertTrue(
                staging.contains(
                    language == "en" ? "does not free" : "gibt dieses Budget nicht frei"))
            XCTAssertTrue(staging.contains(language == "en" ? "open it again" : "öffne es erneut"))
        }
    }

    func testRemovingAMaskDoesNotReleaseItsStagedFilesWhichTheMessageStates() async throws {
        let helper = WSSMaskEditingTests()
        try await helper.setUp()
        do {
            let doc = helper.doc!
            try await helper.paint(opacity: 0.5)
            let path = try XCTUnwrap(helper.mask(doc.state.workingModel))
            let generation = try XCTUnwrap(doc.state.sessionAssets[path])
            let bytes = doc.state.sessionAssets.values.reduce(0) { $0 + $1.fingerprint.byteCount }
            _ = try helper.target()
            await doc.performMaskAction(.remove)
            XCTAssertNil(helper.mask(doc.state.workingModel))
            // The staged file stays counted until the editor closes.
            XCTAssertEqual(
                doc.state.sessionAssets.values.reduce(0) { $0 + $1.fingerprint.byteCount }, bytes)
            XCTAssertTrue(FileManager.default.fileExists(atPath: generation.stagingURL.path))
        } catch {
            try await helper.tearDown()
            throw error
        }
        try await helper.tearDown()
    }

    func testFlowIsRefusedAtTheVectorBudgetWithoutChangingTheDocument() async throws {
        // One staged direction field takes almost the whole shared budget.
        let opened = try await open(scene(canvas: 128, layers: [imageLayer(size: 128)]))
        let doc = opened.doc
        defer { doc.close() }
        doc.select(.layer(doc.identity.layers[0].id))
        var held: [WSSEditorAssetGeneration] = []
        defer { withExtendedLifetime(held) {} }
        func stage(width: Int, height: Int, fill: UInt8) throws {
            let field = WSSVectorFieldAsset(
                width: width, height: height,
                vectors: Data(repeating: fill, count: width * height * 4), coverage: nil,
                isNeutral: false)
            let generation = try WSSEditorAssetGeneration.vectorField(
                field,
                remainingBudget: WSSVectorFieldEditorBudget.remainingGenerationBytes(
                    assets: doc.state.sessionAssets))
            try doc.retainImageGeneration(generation)
            held.append(generation)
        }
        try stage(width: 2048, height: 2048, fill: 1)
        let perTexel = Double(held[0].fingerprint.byteCount) / Double(2048 * 2048)
        var fill: UInt8 = 2
        while Double(
            WSSVectorFieldEditorBudget.remainingGenerationBytes(
                assets: doc.state.sessionAssets)) > Double(held[0].fingerprint.byteCount) * 1.5
        {
            try stage(width: 2048, height: 2048, fill: fill)
            fill += 1
        }
        let remaining = WSSVectorFieldEditorBudget.remainingGenerationBytes(
            assets: doc.state.sessionAssets)
        let width = min(8192, Int(Double(remaining - 4096) / perTexel / 1024))
        try stage(width: width, height: 1024, fill: fill)
        XCTAssertLessThan(
            WSSVectorFieldEditorBudget.remainingGenerationBytes(assets: doc.state.sessionAssets),
            128 * 128 * 4)
        let model = doc.state.workingModel
        let assets = Set(doc.state.sessionAssets.keys)
        let undo = doc.undoManager.undoActionName
        do {
            try doc.addEffect(.flow)
            XCTFail("Flow was added beyond the shared budget")
        } catch {
            guard case WSSVectorFieldEditError.budget = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertEqual(
                EditorErrorPresentation.message(error, language: "en"),
                EditorText.errorVectorBudget.format(Int64(128), language: "en"))
        }
        XCTAssertEqual(doc.state.workingModel, model)
        XCTAssertEqual(Set(doc.state.sessionAssets.keys), assets)
        XCTAssertEqual(doc.undoManager.undoActionName, undo)
        // Effects without a vector field are not held back by this budget.
        try doc.addEffect(.ripple)
        XCTAssertNotEqual(doc.state.workingModel, model)
    }

    func testEditorTextCatalogHasBothLanguagesForEveryNewResource() throws {
        let keys: [EditorText] = [
            .workFileMissing, .workFileChanged, .workFileSystemResources, .workFileNothingChanged,
            .workFileOptions, .workFileReopen, .workFileTryAgain, .workFileStateSave,
            .workFileStateSaveAs, .workFileStateFirstSave, .draftFilesUnavailable,
            .effectAddNeedsImageLayer, .effectAddLayerLimit, .effectAddSceneLimit,
            .maskStrokeStagingBudget, .errorVectorBudget, .errorImageStaging,
            .directionResourceBudget, .errorMaskBudget,
        ]
        for key in keys {
            let english = key.localized(language: "en")
            let german = key.localized(language: "de")
            XCTAssertNotEqual(english, german, key.rawValue)
            XCTAssertNotEqual(english, key.rawValue)
            XCTAssertNotEqual(german, key.rawValue)
            // The same placeholders in both languages.
            func placeholders(_ text: String) -> [String] {
                text.components(separatedBy: "%").dropFirst().map { String($0.prefix(3)) }
            }
            XCTAssertEqual(placeholders(english), placeholders(german), key.rawValue)
        }
    }

    // MARK: Order 30c: the Rain drop limit message follows the state

    func testRainDropLimitRejectionClearsWhenRainLayersAreRemoved() async throws {
        // The scene of the manual check: a 4096 × 4096 canvas, Rain added by the menu.
        let size = 4096
        let opened = try await open(
            scene(
                canvas: size,
                layers: [imageLayer(size: size)] + (0..<3).map { _ in rainLayer(size: size) }))
        let doc = opened.doc
        defer { doc.close() }
        XCTAssertTrue(doc.addingRainWouldSucceed)
        try doc.addRain()
        try doc.addRain()
        // The third layer is refused by the existing drop limit and says so.
        XCTAssertFalse(doc.addingRainWouldSucceed)
        let before = doc.state.workingModel
        do {
            try doc.addRain()
            return XCTFail("The third Rain layer exceeds the drop limit")
        } catch {
            XCTAssertEqual(
                EditorErrorPresentation.message(error, language: "en"),
                EditorText.rainCapacity.localized(language: "en"))
            XCTAssertTrue(
                EditorText.rainCapacity.localized(language: "de").contains("8192 Regentropfen"))
        }
        XCTAssertEqual(doc.state.workingModel, before)
        XCTAssertFalse(doc.addingRainWouldSucceed, "no change: the cause still exists")

        // Removing one Rain layer makes room, through the regular delete command.
        let rain = doc.identity.layers.map(\.id).dropFirst()
        let last = try XCTUnwrap(rain.last)
        doc.select(.layer(last))
        try doc.deleteLayer(last)
        XCTAssertTrue(doc.addingRainWouldSucceed)
        // Another attempt is refused again when the limit is reached once more.
        try doc.addRain()
        XCTAssertFalse(doc.addingRainWouldSucceed)

        // Undo lifts the cause, redo restores it; the question follows the state each time.
        doc.undoManager.undo()
        XCTAssertTrue(doc.addingRainWouldSucceed)
        doc.undoManager.redo()
        XCTAssertFalse(doc.addingRainWouldSucceed)

        // Removing every Rain layer leaves nothing that blocks a new one.
        for id in doc.identity.layers.map(\.id).dropFirst() {
            doc.select(.layer(id))
            try doc.deleteLayer(id)
        }
        XCTAssertEqual(doc.identity.layers.count, 1)
        XCTAssertTrue(doc.addingRainWouldSucceed)
        XCTAssertEqual(WSSRainPopulation.budget, 8192)
    }

    func testRainDropLimitIsRelievedByLowerDensityButNotByAnUnrelatedChange() async throws {
        let size = 4096
        let opened = try await open(
            scene(
                canvas: size,
                layers: [imageLayer(size: size)] + (0..<3).map { _ in rainLayer(size: size) }))
        let doc = opened.doc
        defer { doc.close() }
        try doc.addRain()
        try doc.addRain()
        XCTAssertFalse(doc.addingRainWouldSucceed)
        let ids = doc.identity.layers.map(\.id)
        // A change that does not relieve the budget (speed) keeps the cause.
        try doc.setRain(.speed, value: 1200, layer: ids[4])
        XCTAssertFalse(doc.addingRainWouldSucceed)
        // Lowering the density of both layers makes room for a third one.
        try doc.setRain(.density, value: 20, layer: ids[4])
        try doc.setRain(.density, value: 20, layer: ids[5])
        XCTAssertTrue(doc.addingRainWouldSucceed)
        doc.undoManager.undo()
        doc.undoManager.undo()
        XCTAssertFalse(doc.addingRainWouldSucceed, "undo restores the cause")
    }

    func testOnlyAShownRejectionIsRemovedAndOnlyWhenTheSameAttemptWouldNowSucceed() {
        let rain = "rain limit"
        let other = "another message"
        let rejection = WSSAddRejection(message: rain, kind: .rain)
        func result(_ m: String?, _ r: WSSAddRejection?, _ ok: Bool) -> (String?, WSSAddRejection?)
        {
            let value = WSSAddRejection.refreshed(
                message: m, rejection: r, wouldSucceed: { _ in ok })
            return (value.message, value.rejection)
        }
        XCTAssertTrue(result(rain, rejection, false) == (rain, rejection), "cause remains")
        XCTAssertTrue(result(rain, rejection, true) == (nil, nil), "cause gone")
        XCTAssertTrue(result(other, rejection, true) == (other, nil), "other message kept")
        XCTAssertTrue(result(other, nil, true) == (other, nil))
        XCTAssertTrue(result(nil, rejection, false) == (nil, nil))
    }

    // MARK: Order 30d: every state-dependent layer limit follows the state

    private func add(_ kind: WSSLayerAddition, to doc: WSSEditorDocument) throws {
        switch kind {
        case .particles: try doc.addParticles()
        case .trail: try doc.addTrail()
        case .starfield: try doc.addStarfield()
        case .musicNotes: try doc.addMusicNotes()
        case .slime: try doc.addSlime()
        case .slimePuddle: try doc.addSlimePuddle()
        case .storm: try doc.addStorm()
        case .rain: try doc.addRain()
        case .bubbles: try doc.addBubbles()
        case .text: try doc.addText()
        }
    }

    func testEveryLayerAdditionLimitIsLiftedByRemovingAndReturnsWithTheNextAttempt() async throws {
        let kinds: [WSSLayerAddition] = [
            .trail, .starfield, .musicNotes, .slime, .slimePuddle, .storm, .rain, .bubbles,
            .text,
        ]
        for kind in kinds {
            let opened = try await open(scene(canvas: 256, layers: [imageLayer(size: 256)]))
            let doc = opened.doc
            defer { doc.close() }
            var added: [WSSLayerID] = []
            var refused: Error?
            for _ in 0..<140 {
                let before = doc.identity.layers.count
                do { try add(kind, to: doc) } catch {
                    refused = error
                    break
                }
                guard doc.identity.layers.count == before + 1 else { break }
                added.append(doc.identity.layers.last!.id)
            }
            guard let error = refused else {
                XCTFail("\(kind) was never refused")
                continue
            }
            XCTAssertFalse(doc.additionWouldSucceed(kind), "\(kind) cause remains")
            let message = EditorErrorPresentation.message(error)
            XCTAssertFalse(message.isEmpty)

            // The probe changes nothing: model, resources and history stay as they are.
            let model = doc.state.workingModel
            let assets = Set(doc.state.sessionAssets.keys)
            let undo = doc.undoManager.undoActionName
            let revision = doc.state.workingRevision
            for _ in 0..<3 { _ = doc.additionWouldSucceed(kind) }
            XCTAssertEqual(doc.state.workingModel, model, "\(kind)")
            XCTAssertEqual(Set(doc.state.sessionAssets.keys), assets)
            XCTAssertEqual(doc.undoManager.undoActionName, undo)
            XCTAssertEqual(doc.state.workingRevision, revision)

            // Removing one layer of that kind makes the same attempt possible again.
            let last = try XCTUnwrap(added.last)
            doc.select(.layer(last))
            try doc.deleteLayer(last)
            XCTAssertTrue(doc.additionWouldSucceed(kind), "\(kind) relieved")
            // The real command agrees with the probe and meets the limit once more.
            try add(kind, to: doc)
            XCTAssertFalse(doc.additionWouldSucceed(kind), "\(kind) reached again")
            do {
                try add(kind, to: doc)
                XCTFail("\(kind) exceeded its limit")
            } catch {
                XCTAssertEqual(EditorErrorPresentation.message(error), message, "\(kind)")
            }
            // Undo lifts the cause, redo restores it.
            doc.undoManager.undo()
            XCTAssertTrue(doc.additionWouldSucceed(kind), "\(kind) undo")
            doc.undoManager.redo()
            XCTAssertFalse(doc.additionWouldSucceed(kind), "\(kind) redo")
        }
    }

    func testRainParameterRejectionFollowsTheDropBudget() async throws {
        let size = 4096
        let opened = try await open(
            scene(
                canvas: size,
                layers: [imageLayer(size: size)] + (0..<3).map { _ in rainLayer(size: size) }))
        let doc = opened.doc
        defer { doc.close() }
        try doc.addRain()
        try doc.addRain()
        let ids = doc.identity.layers.map(\.id)
        let last = ids[ids.count - 1]
        // A higher density of the last layer is refused by the drop limit; pick the first
        // value that the budget refuses now but would take without the other layers.
        let candidates: [Float] = [200, 300, 400, 600, 800, 1000, 1500]
        let value = try XCTUnwrap(
            candidates.first { !doc.rainParameterWouldSucceed(.density, value: $0, layer: last) },
            "some density exceeds the budget")
        let before = doc.state.workingModel
        XCTAssertThrowsError(try doc.setRain(.density, value: value, layer: last))
        XCTAssertEqual(doc.state.workingModel, before)
        // A change elsewhere that does not relieve the budget keeps the cause.
        try doc.setRain(.speed, value: 1200, layer: ids[1])
        XCTAssertFalse(doc.rainParameterWouldSucceed(.density, value: value, layer: last))
        // Removing other Rain layers makes the same attempt possible.
        for id in ids[1...3] {
            doc.select(.layer(id))
            try doc.deleteLayer(id)
        }
        XCTAssertTrue(doc.rainParameterWouldSucceed(.density, value: value, layer: last))
        // The probe applied nothing: the density is still the old one.
        let rain = try XCTUnwrap(doc.rainLayer(last))
        XCTAssertNotEqual(rain.rain.effect.density, value)
    }

    // MARK: Order 30e: one name per effect in the menu and in the layer list

    func testAllElevenEffectsHaveOneNamePerLanguageInMenuAndList() async throws {
        // Menu title (what the "+" menu shows) and default list title use the same string.
        let expected: [(key: String, de: String, en: String)] = [
            ("editor.effectTrail", "Maustrail", "Cursor Trail"),
            ("editor.starfield.title", "Sternenfeld", "Starfield"),
            ("editor.musicNotes.title", "Musiknoten", "Music Notes"),
            ("editor.slime.title", "Schleim", "Slime"),
            ("editor.slimePuddle.title", "Schleimpfütze", "Slime Puddle"),
            ("editor.fog.title", "Nebel", "Fog"),
            ("editor.storm.title", "Gewitter", "Storm"),
            ("editor.effectRain", "Regen", "Rain"),
            ("editor.effectRipple", "Wellen", "Ripple"),
            ("editor.effectClouds", "Wolken", "Clouds"),
            ("editor.effectFlow", "Strömung", "Flow"),
        ]
        for item in expected {
            XCTAssertEqual(Localization.string(key: item.key, language: "de"), item.de, item.key)
            XCTAssertEqual(Localization.string(key: item.key, language: "en"), item.en, item.key)
        }
        // New layers of every kind are listed under the title of their menu entry.
        let titles: [(WSSLayerAddition, String)] = [
            (.trail, EditorText.effectTrail.text), (.starfield, WSSStarfieldText.title),
            (.musicNotes, WSSMusicNotesText.title), (.slime, WSSSlimeText.text("title")),
            (.slimePuddle, WSSSlimePuddleText.text("title")), (.storm, WSSStormText.title),
            (.rain, EditorText.effectRain.text),
        ]
        for (kind, menuTitle) in titles {
            let opened = try await open(scene(canvas: 256, layers: [imageLayer(size: 256)]))
            let doc = opened.doc
            defer { doc.close() }
            try add(kind, to: doc)
            let row = try XCTUnwrap(doc.structureRows.last)
            XCTAssertEqual(row.title, menuTitle, "\(kind)")
        }
        let opened = try await open(scene(canvas: 256, layers: [imageLayer(size: 256)]))
        defer { opened.doc.close() }
        try opened.doc.addFog()
        XCTAssertEqual(opened.doc.structureRows.last?.title, WSSFogText.text("title"))
        // Image effects: the menu entry and the list row come from the same catalog key.
        for kind in WSSAddableEffect.allCases {
            let native = try kind.definition(
                field: kind.requiresVectorField ? WSSAssetID(value: "assets/x.wssvf") : nil
            ).native
            XCTAssertEqual(native.editorTitle(language: "de"), kind.localizedTitle(language: "de"))
            XCTAssertEqual(native.editorTitle(language: "en"), kind.localizedTitle(language: "en"))
        }
    }

    func testAStoredLayerNameIsShownAsGivenAndNeverReplacedByTheDefaultTitle() async throws {
        var layer = rainLayer(size: 64)
        layer["name"] = "Lightning"
        let opened = try await open(scene(canvas: 64, layers: [imageLayer(size: 64), layer]))
        let doc = opened.doc
        defer { doc.close() }
        XCTAssertEqual(doc.layerDisplayName(at: 1), "Lightning")
        XCTAssertEqual(doc.state.workingModel.layers[1].name, "Lightning")
        try doc.addStorm()
        XCTAssertNil(doc.state.workingModel.layers.last?.name, "the default is not stored")
    }
}
