import AppKit
import Foundation
import SwiftUI

@MainActor final class WSSEditorDocument: ObservableObject {
    var maintenance: MaintenanceCoordinator = .shared
    @Published private(set) var project: WSSLoadedEditorProject
    // One publication boundary for the mutually dependent document structure.
    struct Snapshot {
        var state: WSSEditorDocumentState
        var identity: WSSEditorIdentity
        var selection: WSSEditorSelection?
        /// The puddle whose drain opening is painted instead of its material area.
        var drainEditLayer: WSSLayerID?
    }
    @Published private(set) var snapshot: Snapshot
    private(set) var state: WSSEditorDocumentState {
        get { snapshot.state }
        set { snapshot.state = newValue }
    }
    private(set) var identity: WSSEditorIdentity {
        get { snapshot.identity }
        set { snapshot.identity = newValue }
    }
    @Published var transformModeLayer: WSSLayerID?
    @Published var musicNotesPathEditLayer: WSSLayerID?
    @Published var musicNotesPathAnchor: Int?
    /// The depth change selected in the inspector, highlighted on the canvas. Editor
    /// state only: never saved and without Undo.
    @Published var highlightedDepthChange: WSSDepthChangeFocus?
    let pathPickerActions = WSSPathPickerActions()
    var musicNotesPathGesture: WSSMusicNotesPathGesture?
    /// Why the last anchor or grip gesture was not taken over. Editor state only.
    @Published var pathGestureNotice: WSSPathGestureNotice?
    /// Why the last draft of the running canvas frame gesture was refused; nil once a
    /// later draft passes. Editor state only.
    var canvasTransformRefusal: Error?
    var depthDrag: WSSDepthDrag?
    @Published var pathTransformInput = WSSPathTransformInput()
    /// Where paths are copied to and pasted from. Tests inject a private one.
    var pathPasteboard = NSPasteboard.general
    var pathCopyOrigin: WSSPathCopyOrigin?
    @Published var pathDrawing: WSSPathDrawing?
    var focusCanvas: (() -> Void)?
    var musicNotesPathPreviewTask: Task<Void, Never>?
    var bubblesEmptyStarts: [WSSLayerID: Bool] = [:]
    var bubblesRestarts: [WSSLayerID: WSSBubblesRestart] = [:]
    // Window-level key tracking is authoritative, including key-up events that
    // AppKit does not deliver to the Canvas responder.
    var canvasSpaceDown = false {
        didSet {
            if oldValue != canvasSpaceDown { canvasSpaceChanged?() }
        }
    }
    var canvasSpaceChanged: (() -> Void)?
    var canvasPreparationTask: (() -> Task<Void, Never>?)?
    private var resourceOperations = 0
    private var resourceWaiters: [CheckedContinuation<Void, Never>] = []
    func beginResourceOperation() { resourceOperations += 1 }
    func endResourceOperation() {
        resourceOperations -= 1
        if resourceOperations == 0 {
            let waiters = resourceWaiters
            resourceWaiters.removeAll()
            for waiter in waiters { waiter.resume() }
        }
    }
    private func waitForResourceOperations() async {
        guard resourceOperations > 0 else { return }
        await withCheckedContinuation { resourceWaiters.append($0) }
    }
    var captureCanvasPresentation: (() -> WSSCanvasPresentation?)?
    var restoreCanvasPresentation: ((WSSCanvasPresentation) -> Void)?
    var canvasZoomCommand: ((WSSCanvasZoomCommand) -> Bool)?
    var canvasZoomAvailable: (() -> Bool)?
    private(set) var selectionRevision: UInt64 = 0
    // The native List writes its binding inside a SwiftUI update. Keep only the
    // latest intent until AppKit returns, without publishing or ending editing here.
    private var pendingListSelection: (() -> Void)?
    func requestListSelection(_ target: WSSEditorSelection?) {
        guard !closed, !interactionLocked else { return }
        let session = state.sessionID
        let revision = state.workingRevision
        let source = selectionRevision
        let rename = renamingLayer
        if pendingListSelection == nil {
            // Accessibility and programmatic row changes can bypass sendEvent.
            DispatchQueue.main.async { [weak self] in self?.finishListSelection() }
        }
        pendingListSelection = { [weak self] in
            guard let self, !closed, state.sessionID == session,
                state.workingRevision == revision, selectionRevision == source,
                renamingLayer == rename, rename == nil || target != selection
            else { return }
            select(target)
        }
    }
    func finishListSelection() {
        let apply = pendingListSelection
        pendingListSelection = nil
        apply?()
    }
    var vectorFieldMutationInProgress = false
    var selection: WSSEditorSelection? {
        get { snapshot.selection }
        set {
            pendingListSelection = nil
            let changed = newValue != selection
            if changed {
                pathDrawing = nil
                leaveMusicNotesPathEditing(restoreTransform: false)
            }
            snapshot.selection = newValue
            if changed {
                snapshot.drainEditLayer = nil
                // A notice on a refused choice belongs to the layer it was made on.
                if let notice = fieldNotice, notice.revision != nil,
                    notice.layer != newValue?.layer
                {
                    fieldNotice = nil
                }
                selectionRevision &+= 1
                transformModeLayer = nil
                refreshMaskSelection(selectionChanged: true)
                directionSessionStorage?.refresh(selectionChanged: true)
            }
        }
    }
    private var savedIdentity: WSSEditorIdentity
    private var maskSessionStorage: WSSMaskCanvasSession?
    private var directionSessionStorage: WSSDirectionCanvasSession?
    var directionCanvas: WSSDirectionCanvasSession {
        if let directionSessionStorage { return directionSessionStorage }
        let session = WSSDirectionCanvasSession(document: self)
        directionSessionStorage = session
        return session
    }
    var activeCanvasPaint: (any WSSCanvasPaintInteraction)? {
        if directionSessionStorage?.brushEnabled == true { return directionSessionStorage }
        if maskSessionStorage?.brushEnabled == true { return maskSessionStorage }
        return nil
    }
    func ownsDirectionSourcePreparation(_ resolved: WSSResolvedVectorFieldTarget) -> Bool {
        directionSessionStorage?.ownsSourcePreparation(resolved) == true
    }
    var paintBrushEnabled: Bool { activeCanvasPaint?.brushEnabled == true }
    var hasActiveMaskInteraction: Bool { maskSessionStorage?.blocksDocumentActions == true }
    @discardableResult func cancelMaskInteraction() -> Bool {
        maskSessionStorage?.escape() ?? false
    }
    func ownsDirectionFinalization(_ resolved: WSSResolvedVectorFieldTarget) -> Bool {
        directionSessionStorage?.ownsFinalization(resolved) == true
    }
    var maskCanvas: WSSMaskCanvasSession {
        if let maskSessionStorage { return maskSessionStorage }
        let session = WSSMaskCanvasSession(document: self)
        maskSessionStorage = session
        session.refresh()
        return session
    }
    /// The puddle whose drain opening is painted instead of its material area.
    var drainEditLayer: WSSLayerID? { snapshot.drainEditLayer }

    /// Switches the brush of a painted puddle between its material area and its drain
    /// opening. Both masks keep their own strokes, undo steps and cancel behavior.
    func setDrainEditing(_ id: WSSLayerID, _ on: Bool) {
        guard !closed, !interactionLocked, !saving, !saveAsBusy, !importingImage,
            !maskCanvas.blocksDocumentActions, finishEditing(), selection == .layer(id),
            slimePuddleLayer(id)?.shape == .custom, (snapshot.drainEditLayer == id) != on
        else { return }
        snapshot.drainEditLayer = on ? id : nil
        refreshMaskSelection(selectionChanged: false)
        maskCanvas.setBrush(true)
    }

    private func refreshMaskSelection(selectionChanged: Bool) {
        if let maskSessionStorage {
            maskSessionStorage.refresh(selectionChanged: selectionChanged)
        } else if maskManagementTarget?.slot.supportsDirectPaint == true {
            _ = maskCanvas
        }
    }
    var maskBrushEnabled: Bool { maskSessionStorage?.brushEnabled == true }
    var hasActivePaintInteraction: Bool {
        hasActiveMaskInteraction || directionSessionStorage?.blocksDocumentActions == true
    }
    @discardableResult func cancelPaintInteraction() -> Bool {
        if directionSessionStorage?.escape() == true { return true }
        return maskSessionStorage?.escape() ?? false
    }
    func cancelMaskStrokeForSelectionChange() {
        maskSessionStorage?.cancelStroke()
        directionSessionStorage?.cancelStroke()
    }
    private var savingIdentity: WSSEditorIdentity?
    var selectedLayer: Int {
        get { identity.layers.firstIndex { $0.id == selection?.layer } ?? 0 }
        set {
            if identity.layers.indices.contains(newValue) {
                selection = .layer(identity.layers[newValue].id)
            }
        }
    }
    var effectAddress: WSSEffectAddress? {
        guard case .effect(let layer, let effect) = selection else { return nil }
        return identity.address(layer, effect: effect)
    }
    var editTarget: WSSEditTarget? {
        guard let selection else { return nil }
        switch selection {
        case .layer(let id):
            guard state.workingModel.layers.indices.contains(selectedLayer),
                case .image = state.workingModel.layers[selectedLayer].content
            else { return nil }
            return WSSEditTarget(layer: id, role: .image)
        case .effect(let layer, let effect):
            guard let address = identity.address(layer, effect: effect),
                case .image(let image) = state.workingModel.layers[address.layerIndex].content
            else { return nil }
            switch image.effects[address.effectIndex].native {
            case .flow:
                return WSSEditTarget(layer: layer, effect: effect, role: .vectorField)
            case .ripple, .clouds: return WSSEditTarget(layer: layer, effect: effect, role: .mask)
            }
        }
    }
    @Published var canvasTransform: WSSCanvasTransformTransaction?
    /// Editor aid shared by all editors; never part of the wallpaper.
    /// Replaced only before the editor views exist, by tests with isolated defaults.
    var snapping: WSSSnappingSettings
    let alphaBounds = WSSAlphaBoundsStore()
    var musicNotesMotionDrag:
        (
            layer: WSSLayerID, parameter: WSSMusicNotesLayer.MotionParameter, original: Double?
        )?
    var musicNotesIntensityDrag: (layer: WSSLayerID, original: Double)?
    /// An open slider drag of the surface image: the model before it, for one Undo step.
    var musicNotesSurfaceDrag:
        (
            layer: WSSLayerID, parameter: WSSMusicNotesSurface.Parameter,
            original: WSSSceneDocumentV1
        )?
    var musicNotesStaffOpacityDrag: (layer: WSSLayerID, opacity: Float)?
    /// An open slider drag of the raised notes: the model before it, for one Undo step.
    var musicNotesReliefDrag:
        (
            layer: WSSLayerID, parameter: WSSMusicNotesRelief.Parameter,
            original: WSSSceneDocumentV1
        )?
    /// An open slider drag of the color gradient of notes, like the one above.
    var musicNotesGradientDrag:
        (
            layer: WSSLayerID, parameter: WSSColorGradient.Parameter,
            original: WSSSceneDocumentV1
        )?
    /// An open change of a text layer (slider, typing, font choice): the model before it, for
    /// one Undo step.
    var textDrag: (layer: WSSLayerID, key: String, name: String, original: WSSSceneDocumentV1)?
    static let textFontKey = "font"
    /// Chosen in the font list and applied after the running view update.
    var textFontChoice: (layer: WSSLayerID, font: WSSTextLayer.Font, finished: (Error?) -> Void)?
    var finishCanvasInteraction: (() -> Void)?
    private var previewModel: WSSSceneDocumentV1
    private let permitsResourceReuse: Bool
    var stopCanvas: (() -> Void)?
    @Published private(set) var canvasModel: WSSSceneDocumentV1
    var canvasImageDrag: (WSSLayerID, WSSImageProperty, Float)?
    /// An open slider drag of a bubble parameter: the model before it, for one Undo step.
    var particlesSlider: (layer: WSSLayerID, key: String, original: WSSSceneDocumentV1)?
    var bubblesSlider: (layer: WSSLayerID, original: WSSSceneDocumentV1, name: String)?

    @Published var previewExpanded = false
    @Published var previewFrameControls = WSSPreviewFrameControls()
    var stepPreviewFrame: ((WSSPreviewFrameDirection) -> Void)?
    var togglePreviewExpansion: (() -> Void)?
    @Published var playing = true
    @Published private(set) var previewError: String?
    private(set) var closed = false
    var stopPreview: (() -> Void)?

    typealias Save = (WSSSaveSnapshot) async throws -> WSSSaveReceipt
    typealias Prepare = (WSSSceneDocumentV1, WSSProjectDiskBasis, WSSProjectHandle) async throws ->
        WSSStaticResources
    typealias PreviewPrepare = (
        WSSSceneDocumentV1, WSSProjectDiskBasis, WSSProjectHandle,
        [String: WSSImageGeneration]
    ) async throws -> WSSStaticResources
    private let previewPreparationOverride: PreviewPrepare?
    let documentPreviewPreparation = WSSEditorPreviewPreparation()
    private(set) var directionValidationMilliseconds: Double = 0
    func recordDirectionValidation(_ milliseconds: Double) {
        directionValidationMilliseconds = milliseconds
    }
    let undoManager = WSSEditorUndoManager()
    let directionUndoHistory = WSSDirectionUndoHistory()
    @Published var saveAsBusy = false
    typealias PublishDraft = (WSSSaveAsSnapshot) async throws -> WSSSaveAsReceipt
    // Session-only provenance; never encoded in the scene or used as a save destination.
    var libraryImageSource: Wallpaper?
    var libraryImageReplacement: WSSImageReplacementTarget?
    /// Set while the editor shows a restored draft that was not saved since.
    @Published private(set) var restoration: EditorDraftRestoration?
    let draftStatus = EditorDraftStatusModel()
    var chooseImageFirstSave: ((String) async -> WSSImageFirstSaveChoice?)?
    var didPublishDraft: ((UUID) -> Void)?
    var publishDraft: PublishDraft?
    private(set) var draftPublicationReceipt: WSSSaveAsReceipt?
    private var draftCleanupTask: Task<Void, Never>?
    /// Removes files that had to stay as long as Undo could need them.
    var cleanUpResources: ((WSSResourceCleanup.Request, WSSProjectDiskBasis) async -> Void)?
    /// Held for the whole session, so that no other process removes files this editor uses.
    private var projectLock: WSSProjectLock?
    var requestSaveAs: (() async -> Bool)?
    var chooseFirstSaveName: ((String) async -> String?)?
    var chooseSaveAsName: ((String) async -> String?)?
    var committedCopy: (receipt: WSSSaveAsReceipt, revision: UInt64)?
    var initialCanvasZoom: CGFloat?
    var initialPreviewTime: Double = 0
    var canSaveAs: Bool {
        project.handle.origin != .draft && !closed && !interactionLocked && !saving
            && !importingImage && !isResolvingClose
            && !saveAsBusy && !hasActivePaintInteraction && requestSaveAs != nil
    }
    @Published var importingImage = false
    @Published var duplicatingLayer = false
    var imagePasteboard = NSPasteboard.general
    let imageImporter = WSSImageImporter()
    let imagePreparation = WSSEditorPreviewPreparation()
    @Published private(set) var saving = false
    @Published private(set) var operationInteractionLocked = false
    @Published var maintenanceInteractionLocked = false
    var interactionLocked: Bool {
        get { operationInteractionLocked || maintenanceInteractionLocked }
        set { operationInteractionLocked = newValue }
    }
    @Published private(set) var previewResources: WSSStaticResources
    @Published private(set) var previewRevision: UInt64 = 0
    @Published private(set) var preparationError: String?
    @Published private(set) var preparationMilliseconds: Double = 0
    enum CloseChoice { case save, discard, cancel }
    var chooseMaskFile: (() async -> URL?)?
    var chooseImageFile: (() async -> URL?)?
    var chooseClose: (() async -> CloseChoice)?
    /// The changes will not be saved and the editor is about to close or Wupsy to quit.
    /// Awaited before `resolveChanges` returns.
    var didDecideDiscard: (() async -> Void)?
    private var closeTask: Task<Bool, Never>?
    @Published var renamingLayer: WSSLayerID?
    var finishInput: (() -> Bool)?
    /// The focused numeric field holds text that has not reached the model.
    var hasInputDraft: (() -> Bool)?
    var discardInputDraft: (() -> Void)?
    var hasRejectedDraft: (() -> Bool)?
    /// Validates and commits the focused draft without asking its field to resign.
    /// AppKit beeps whenever a field refuses to resign.
    var acceptInput: (() -> Bool)?
    var presentInvalidInput: (() async -> Void)?
    var presentBlockedResourceAction: (() async -> Void)?
    var chooseDiscardInvalidInput: (() async -> Bool)?
    /// Shows the adjustment dialog; true applies both changes.
    var chooseDependentAdjustment: ((WSSAdjustmentPrompt) async -> Bool)?
    /// Confirms an operation that unlinks a path and removes it; false cancels.
    var choosePathUnlink: ((WSSPathUnlinkPrompt) async -> Bool)?
    /// Display numbers of path groups for this editor session, by `pathLink` UUID. Not
    /// published and never saved: see `pathGroupNumbers()`.
    var rememberedPathGroupNumbers: [UUID: Int] = [:]
    /// A non-modal reason for the last refused field value, with the layer it belongs to.
    @Published var fieldNotice: WSSFieldNotice?
    /// The serial of a notice kept on screen while a slider drag changes the model, so the
    /// inspector does not move under the mouse; released when the interaction ends.
    var heldFieldNotice: Int?
    var adjustmentPending = false
    var noticeSerial = 0
    var presentMessage: ((String, String) async -> Void)?
    /// A warning with a title, a reason and a single OK button.
    var presentRefusal: ((String, String) async -> Void)?
    private let saveService: Save?
    private let prepare: Prepare
    private var saveTask: Task<Bool, Never>?
    private var previewTask: Task<Void, Never>?
    private var desiredPreview: UInt64?
    var stormColorRole: WSSStormColorRole?
    var starfieldColorRole: WSSStarfieldColorRole = .stars
    var starfieldColorDrag: (WSSLayerID, WSSSceneDocumentV1)?
    var stormColorDrag: (WSSLayerID, WSSSceneDocumentV1)?
    var trailDrag: (WSSLayerID, String, WSSSceneDocumentV1)?
    var fogStoppedDirections: [WSSLayerID: SIMD2<Double>] = [:]
    struct FogSpeedDrag {
        let layer: WSSLayerID
        let direction: SIMD2<Double>
        let original: WSSFogConfiguration
        var draft: WSSFogConfiguration
    }
    var fogSpeedDrag: FogSpeedDrag?
    var displayFogDrift: ((WSSStaticResources?) -> Void)?
    var rainDrag: (WSSLayerID, WSSRainParameter, WSSSceneDocumentV1)?
    private var drag: (WSSEffectAddress, WSSEditorParameter, Float)?

    init(
        project: WSSLoadedEditorProject, save: Save? = nil, prepare: Prepare? = nil,
        preparePreview: PreviewPrepare? = nil, snapping: WSSSnappingSettings? = nil
    ) {
        self.snapping = snapping ?? .shared
        previewPreparationOverride = preparePreview
        let initialIDs = WSSEditorIdentity(project.document)
        snapshot = Snapshot(
            state: WSSEditorDocumentState(model: project.document, diskBasis: project.diskBasis),
            identity: initialIDs, selection: initialIDs.layers.last.map { .layer($0.id) })
        savedIdentity = initialIDs
        canvasModel = WSSStaticComposition.model(project.document)
        saveService = save
        let preparation = WSSEditorPreviewPreparation()
        self.prepare = prepare ?? { try await preparation.prepare($0, basis: $1, handle: $2) }
        previewModel = project.document
        permitsResourceReuse = prepare == nil
        previewResources = project.resources
        undoManager.groupsByEvent = false
        self.project = project
        projectLock = project.lock
        if let front = project.scene.layers.last, front.visible,
            front.isPositionableRegion || front.hasBubblesSourceHandles
        {
            transformModeLayer = initialIDs.layers.last?.id
        }
        trackBubblesEmptyStarts()
        undoManager.hasPendingInteraction = { [weak self] in
            guard let self else { return false }
            if self.hasPendingImageSlider { return true }
            if let (_, original) = self.starfieldColorDrag, original != self.state.workingModel {
                return true
            }
            if let (_, original) = self.stormColorDrag, original != self.state.workingModel {
                return true
            }
            if let (_, _, original) = self.trailDrag, original != self.state.workingModel {
                return true
            }
            if let drag = self.fogSpeedDrag, drag.original != drag.draft {
                return true
            }
            if let drag = self.particlesSlider, drag.original != self.state.workingModel {
                return true
            }
            if let drag = self.bubblesSlider, drag.original != self.state.workingModel {
                return true
            }
            if self.pathDrawing != nil { return true }
            if let drag = self.depthDrag, drag.original != self.state.workingModel {
                return true
            }
            if let gesture = self.musicNotesPathGesture,
                gesture.draft != gesture.start || gesture.original != self.state.workingModel
            {
                return true
            }
            if let drag = self.musicNotesMotionDrag,
                let notes = self.musicNotesLayer(drag.layer)?.notes,
                drag.parameter.stored(in: notes) != drag.original
            {
                return true
            }
            if let drag = self.musicNotesIntensityDrag,
                self.materialLayer(drag.layer)?.surface?.intensity != drag.original
            {
                return true
            }
            if let drag = self.musicNotesStaffOpacityDrag,
                self.musicNotesLayer(drag.layer)?.staff?.opacity != drag.opacity
            {
                return true
            }
            if let drag = self.musicNotesReliefDrag, drag.original != self.state.workingModel {
                return true
            }
            if let drag = self.musicNotesSurfaceDrag, drag.original != self.state.workingModel {
                return true
            }
            if let drag = self.musicNotesGradientDrag, drag.original != self.state.workingModel {
                return true
            }
            if let drag = self.textDrag, drag.original != self.state.workingModel { return true }
            if self.textFontChoice != nil { return true }
            return self.canvasTransform.map { $0.model != self.state.workingModel } ?? false
        }
        undoManager.finishInteraction = { [weak self] in
            self?.finishCanvasInteraction?()
            self?.endCanvasTransform()
            self?.endImageSlider()
            self?.finishMusicNotesPathGesture()
            self?.finishDepthDrag()
            self?.endTrailInteraction()
            self?.endStormColorInteraction()
            self?.endStarfieldColorInteraction()
            self?.endFogSpeedSlider()
            self?.endParticlesSlider()
            self?.endBubblesSlider()
            self?.endMusicNotesStaffOpacity()
            self?.endMusicNotesMotion()
            self?.endMusicNotesIntensity()
            self?.endMusicNotesRelief()
            self?.endMusicNotesSurface()
            self?.endMusicNotesGradient()
            self?.endTextChange()
        }
        undoManager.interceptUndo = { [weak self] in
            guard let self, pathDrawing != nil else { return false }
            undoPathDrawingStep()
            return true
        }
        undoManager.blocksRedo = { [weak self] in self?.pathDrawing != nil }
        undoManager.permitsEditing = { [weak self] in
            self.map { !$0.closed && !$0.interactionLocked && !$0.hasActivePaintInteraction }
                ?? false
        }
    }
    func installMutation(
        _ model: WSSSceneDocumentV1, ids: WSSEditorIdentity?, selected: WSSEditorSelection?
    ) {
        let changed = model != state.workingModel
        installSnapshot(model, ids: ids ?? identity, selected: selected ?? selection)
        if changed { requestPreview() }
    }
    private func installSnapshot(
        _ model: WSSSceneDocumentV1, ids: WSSEditorIdentity, selected: WSSEditorSelection?
    ) {
        var next = snapshot
        next.state.replaceWorkingModel(model)
        next.identity = ids
        next.selection = selected
        let selectionChanged = selection != selected
        if selectionChanged { next.drainEditLayer = nil }
        let sourceBefore = (selected?.layer).flatMap { bubblesLayer($0)?.bubbles.source }
        snapshot = next
        // Synchronous mask observers only run after all three values are installed.
        if selectionChanged {
            selectionRevision &+= 1
            transformModeLayer = nil
        }
        reconcileMusicNotesPathEditing()
        reconcilePathDrawing()
        // Choosing another source of the selected bubbles shows or removes its frame, line or
        // point; one the user closed stays closed while the source stays.
        if !selectionChanged, case .layer(let id) = selection, let before = sourceBefore,
            let layer = bubblesLayer(id), layer.bubbles.source != before
        {
            if layer.editsOnCanvas, layer.visible {
                transformModeLayer = id
            } else if transformModeLayer == id {
                endCanvasTransform()
                transformModeLayer = nil
            }
        }
        if selectionChanged, case .layer(let id) = selection,
            let index = identity.layers.firstIndex(where: { $0.id == id }),
            let layer = try? model.layers[index].makeNative(), layer.visible,
            (model.layers[index].canvasTransform != nil && layer.isPositionableRegion)
                || layer.hasBubblesSourceHandles
        {
            transformModeLayer = id
        }
        refreshMaskSelection(selectionChanged: selectionChanged)
        directionSessionStorage?.refresh(selectionChanged: selectionChanged)
    }
    func retainImageGeneration(_ generation: WSSImageGeneration) throws {
        try state.retainGeneration(generation)
    }
    func retainImageGenerations(
        _ generations: [WSSImageGeneration], reusingExisting: Bool = false
    ) throws {
        try state.retainGenerations(generations, reusingExisting: reusingExisting)
    }
    func retainDirectionGenerations(
        _ generations: [WSSImageGeneration], excludingHistoryPaths: Set<String>
    ) throws {
        try state.retainGenerations(
            generations, reusingExisting: true, excludingHistoryPaths: excludingHistoryPaths)
    }
    var editorPreviewResources: WSSStaticResources {
        directionSessionStorage?.liveResources ?? previewResources
    }
    func previewFailed(_ text: String) {
        guard !closed, previewError == nil else { return }
        previewError = EditorText.errorPreview.format(text)
        playing = false
        stopPreview?()
    }
    func close() {
        guard !closed else { return }
        pathDrawing = nil
        // Removing a field with a rejected draft would make AppKit beep.
        discardInputDraft?()
        endCanvasTransform()
        leaveMusicNotesPathEditing(restoreTransform: false)
        fogSpeedDrag = nil
        displayFogDrift = nil
        transformModeLayer = nil
        pendingListSelection = nil
        textFontChoice = nil
        closed = true
        alphaBounds.close()
        maskSessionStorage?.shutdown()
        directionSessionStorage?.shutdown()
        let pendingPreview = previewTask
        let pendingCanvas = canvasPreparationTask?()
        let pendingSave = saveTask
        previewTask?.cancel()
        previewTask = nil
        desiredPreview = nil
        let owner = project.handle.draftOwner
        let cleanUp = cleanUpResources
        cleanUpResources = nil
        do {
            let masks = maskSessionStorage
            let directions = directionSessionStorage
            draftCleanupTask = Task {
                _ = await pendingSave?.value
                await pendingPreview?.value
                await pendingCanvas?.value
                await self.waitForResourceOperations()
                await masks?.waitForLoad()
                await masks?.waitForFinish()
                await masks?.waitForBrushActivation()
                await directions?.waitForLoad()
                await directions?.waitForFeedback()
                await directions?.waitForFinish()
                do { try owner?.discard() } catch {
                    NSLog("Wupsy: owned draft cleanup failed: %@", error.localizedDescription)
                }
                let lock = self.projectLock
                self.projectLock = nil
                if let cleanUp,
                    let request = self.state.retained.finalRequest(
                        lock: lock,
                        needed: self.state.savedModel.referencedPaths.union(
                            self.state.workingModel.referencedPaths))
                {
                    await cleanUp(request, self.state.diskBasis)
                }
                lock?.release()
            }
        }
        state.close()
        undoManager.removeAllActions()
        finishInput = nil
        hasInputDraft = nil
        discardInputDraft = nil
        hasRejectedDraft = nil
        acceptInput = nil
        presentInvalidInput = nil
        presentBlockedResourceAction = nil
        chooseDiscardInvalidInput = nil
        chooseDependentAdjustment = nil
        choosePathUnlink = nil
        chooseClose = nil
        didDecideDiscard = nil
        chooseMaskFile = nil
        chooseImageFile = nil
        chooseSaveAsName = nil
        chooseFirstSaveName = nil
        requestSaveAs = nil
        presentMessage = nil
        presentRefusal = nil
        stopPreview?()
        stopPreview = nil
        togglePreviewExpansion = nil
        stepPreviewFrame = nil
        stopCanvas?()
        stopCanvas = nil
        finishCanvasInteraction = nil
        canvasPreparationTask = nil
        captureCanvasPresentation = nil
        restoreCanvasPresentation = nil
        canvasZoomCommand = nil
        canvasZoomAvailable = nil
    }
    /// A restored wallpaper that is in no library yet. All of it is unsaved work, also
    /// without a further change.
    var isUnsavedRestoration: Bool { restoration != nil && project.handle.origin == .draft }
    /// Call once, before the editor window exists. Nothing is registered for Undo: the
    /// history of the earlier editor is not restored, and Revert leads to the original.
    func restore(_ restoration: EditorDraftRestoration, _ insertion: EditorDraftInsertion? = nil)
        throws
    {
        if let insertion {
            try state.retainGenerations(insertion.generations)
            state.retainProjectFiles(insertion.projectFiles)
            let ids = WSSEditorIdentity(insertion.scene)
            installMutation(
                insertion.scene, ids: ids, selected: ids.layers.last.map { .layer($0.id) })
        }
        self.restoration = restoration
    }
    var isUnpublished: Bool { project.handle.origin == .draft && draftPublicationReceipt == nil }
    var isDirty: Bool { project.handle.origin == .draft || state.isDirty }
    var canRevert: Bool {
        project.handle.origin != .draft && (isDirty || hasInputDraft?() == true) && !saving
    }
    func closeAndDrainForMaintenance() async {
        close()
        await draftCleanupTask?.value
    }
    func waitForDraftCleanup() async { await draftCleanupTask?.value }
    var isResolvingClose: Bool { closeTask != nil }
    var canSave: Bool {
        !closed && !interactionLocked && !saving && !saveAsBusy && !hasActivePaintInteraction
            && (isDirty || hasInputDraft?() == true
                || fogSpeedDrag.map { $0.original != $0.draft } == true
                || musicNotesPathGesture.map { $0.start != $0.draft } == true)
    }
    var workingScene: WSSScene {
        if canReusePreparedPreview, previewIsCurrent { return previewResources.scene }
        return (try? state.workingModel.scene()) ?? project.scene
    }
    private var canReusePreparedPreview: Bool {
        permitsResourceReuse && previewPreparationOverride == nil
    }
    var previewIsCurrent: Bool {
        previewRevision == state.workingRevision && preparationError == nil
    }

    enum InputResult {
        case finished
        /// A text draft failed validation and stays in its field.
        case rejected
        /// Another interaction still owns the document.
        case blocked
    }
    /// Reports a rejected draft quietly and leaves it focused: the field is never
    /// asked to resign, which AppKit would answer with the alert sound.
    func finishInputInteractions() -> InputResult {
        guard finishParameterInteractions() else { return .blocked }
        guard acceptInput?() ?? true else { return .rejected }
        return finishInput?() ?? true ? .finished : .rejected
    }
    /// Before another document change. Lists, pickers and toggles may already show
    /// the refused value, so a refusal publishes to bring them back.
    func finishEditing() -> Bool {
        let result = finishInputInteractions()
        if result == .rejected { restoreControlDisplays() }
        return result == .finished
    }
    /// While a draft is invalid the document does not change. Every model write and
    /// tool activation asks here; correcting the draft passes.
    func permitsDocumentChange() -> Bool {
        guard hasRejectedDraft?() == true else { return true }
        restoreControlDisplays()
        return false
    }
    // A refused control may already show the new value.
    private func restoreControlDisplays() {
        DispatchQueue.main.async { [weak self] in self?.objectWillChange.send() }
    }
    // A parameter commit can originate in textShouldEndEditing. Finish gestures
    // and coalesced Undo first, without asking that same field editor to resign.
    func finishParameterInteractions() -> Bool {
        guard !hasActivePaintInteraction else { return false }
        finishCanvasInteraction?()
        endCanvasTransform()
        finishMusicNotesPathGesture()
        finishDepthDrag()
        endSlider()
        endImageSlider()
        endRainSlider()
        endTrailInteraction()
        endStormColorInteraction()
        endStarfieldColorInteraction()
        endFogSpeedSlider()
        endParticlesSlider()
        endBubblesSlider()
        endMusicNotesStaffOpacity()
        endMusicNotesMotion()
        endMusicNotesIntensity()
        endMusicNotesRelief()
        endMusicNotesSurface()
        endMusicNotesGradient()
        endTextChange()
        return true
    }
    func setParameter(
        _ parameter: WSSEditorParameter, at address: WSSEffectAddress, value: Float,
        registerUndo: Bool = true
    ) throws {
        guard !closed, !interactionLocked else { return }
        endCanvasTransform()
        let before = state.workingModel
        let model = try parameter.applying(value, to: before, at: address)
        installParameterMutation(
            model, before: before, title: parameter.title, registerUndo: registerUndo)
    }
    func setRippleSeed(at address: WSSEffectAddress, value: Double) throws {
        guard !closed, !interactionLocked else { return }
        endCanvasTransform()
        let before = state.workingModel
        let model = try WSSEditorParameter.applyingRippleSeed(value, to: before, at: address)
        installParameterMutation(
            model, before: before, title: EditorText.rippleSeed.text, registerUndo: true)
    }
    func setCloudsSeed(at address: WSSEffectAddress, value: Double) throws {
        guard !closed, !interactionLocked else { return }
        endCanvasTransform()
        let before = state.workingModel
        let model = try WSSEditorParameter.applyingCloudsSeed(value, to: before, at: address)
        installParameterMutation(
            model, before: before, title: WSSSeedText.title, registerUndo: true)
    }
    func previewFogDrag(_ layer: WSSFogLayer, at index: Int) {
        guard canReusePreparedPreview, previewIsCurrent, let displayFogDrift else { return }
        displayFogDrift(previewResources.updatingFogDrift(layer, at: index))
    }

    func installFogDrift(_ layer: WSSFogLayer, at index: Int, undo: Bool) {
        guard permitsDocumentChange() else { return }
        // A validated drift changes per-frame uniforms, never asset references or budgets.
        var model = state.workingModel
        model.layers[index].content = .fog(layer)
        let resources =
            canReusePreparedPreview && previewIsCurrent
            ? previewResources.updatingFogDrift(layer, at: index) : nil
        if undo { registerModelUndo(state.workingModel, name: WSSFogText.text("speed")) }
        state.replaceWorkingModel(model)
        if let resources {
            previewModel = model
            previewResources = resources
            previewRevision = state.workingRevision
        } else {
            // Let the usual worker reconcile pending structural or asset edits.
            requestPreview()
        }
    }

    private func installParameterMutation(
        _ model: WSSSceneDocumentV1,
        before: WSSSceneDocumentV1, title: String, registerUndo: Bool
    ) {
        guard before != model, permitsDocumentChange() else { return }
        if registerUndo {
            endSlider()
            registerModelUndo(before, name: title)
        }
        state.replaceWorkingModel(model)
        requestPreview()
    }
    func registerModelUndo(
        _ model: WSSSceneDocumentV1, name: String, ids: WSSEditorIdentity? = nil,
        selected: WSSEditorSelection? = nil, directional: Bool = false
    ) {
        let undoIDs = ids ?? identity
        let undoSelection = selected ?? selection
        let resources = state.sessionAssets.filter { model.referencedPaths.contains($0.key) }
        let entry = WSSModelUndoEntry(
            resources: resources, directional: directional, redo: undoManager.isUndoing)
        directionUndoHistory.track(entry)
        undoManager.beginUndoGrouping()
        undoManager.registerUndo(withTarget: entry) { [weak self, entry] _ in
            entry.consumed = true
            withExtendedLifetime(entry.resources) {
                self?.restoreModel(
                    model, name: name, ids: undoIDs, selected: undoSelection,
                    directional: directional)
            }
        }
        undoManager.setActionName(name)
        undoManager.endUndoGrouping()
    }
    private func restoreModel(
        _ model: WSSSceneDocumentV1, name: String, ids: WSSEditorIdentity,
        selected: WSSEditorSelection?, directional: Bool
    ) {
        endCanvasTransform()
        finishCanvasInteraction?()
        guard !closed, !interactionLocked, (try? model.scene()) != nil else { return }
        registerModelUndo(state.workingModel, name: name, directional: directional)
        let changed = model != state.workingModel
        installSnapshot(model, ids: ids, selected: selected)
        if musicNotesPathAnchor != nil { musicNotesPathAnchor = nil }
        if changed { requestPreview() }
    }
    func updateSlider(_ parameter: WSSEditorParameter, at address: WSSEffectAddress, value: Float)
        throws
    {
        let continuous = drag.map { $0.0 == address && $0.1 == parameter } ?? false
        try setParameter(parameter, at: address, value: value, registerUndo: !continuous)
    }
    func beginSlider(_ parameter: WSSEditorParameter, at address: WSSEffectAddress) {
        endSlider()
        if let value = parameter.value(in: state.workingModel, at: address) {
            drag = (address, parameter, value)
        }
    }
    func endSlider() {
        guard let (address, parameter, original) = drag else { return }
        drag = nil
        guard parameter.value(in: state.workingModel, at: address) != original,
            let before = try? parameter.applying(original, to: state.workingModel, at: address)
        else { return }
        registerModelUndo(before, name: parameter.title)
        objectWillChange.send()
    }
    func revert() {
        guard !closed, !interactionLocked, !saving, project.handle.origin != .draft else { return }
        switch finishInputInteractions() {
        case .finished: break
        case .rejected:
            // Reverting discards the draft anyway: never require a correction first.
            discardInputDraft?()
            guard finishEditing() else { return }
        case .blocked: return
        }
        guard canRevert else { return }
        registerModelUndo(state.workingModel, name: EditorText.revert.text)
        var selected = selection
        if !savedIdentity.layers.contains(where: { $0.id == selected?.layer }) {
            selected = savedIdentity.layers.last.map { .layer($0.id) }
        }
        if case .effect(let layer, let effect) = selected,
            savedIdentity.address(layer, effect: effect) == nil
        {
            selected = .layer(layer)
        }
        installSnapshot(state.savedModel, ids: savedIdentity, selected: selected)
        requestPreview()
    }
    func requestPreview() {
        maskSessionStorage?.refresh()
        directionSessionStorage?.refresh()
        trackBubblesEmptyStarts()
        let staticModel = WSSStaticComposition.model(state.workingModel)
        if canvasModel != staticModel { canvasModel = staticModel }
        desiredPreview = state.workingRevision
        guard previewTask == nil, !closed else { return }
        let session = state.sessionID
        previewTask = Task { [weak self] in
            guard let self else { return }
            while let revision = desiredPreview, !closed, !Task.isCancelled {
                desiredPreview = nil
                let model = withBubblesRestarts(state.workingModel)
                let basis = WSSProjectDiskBasis(
                    identity: state.diskBasis.identity, manifest: state.diskBasis.manifest,
                    assets: state.resourceCatalog)
                // Only the active committed model is pinned, never the whole
                // history. One worker plus desiredPreview bounds pending work.
                let paths = model.referencedPaths
                let resourcesForPreview = state.sessionAssets.filter { paths.contains($0.key) }
                let lease = state.pinPreviewResources(paths)
                let start = ProcessInfo.processInfo.systemUptime
                do {
                    defer { withExtendedLifetime(lease) {} }
                    let resources: WSSStaticResources
                    let texts =
                        previewPreparationOverride == nil && permitsResourceReuse
                        ? try await WSSTextPreparation.ahead(model, device: previewResources.device)
                        : nil
                    defer { withExtendedLifetime(texts) {} }
                    if let previewPreparationOverride {
                        resources = try await previewPreparationOverride(
                            model, basis, project.handle, resourcesForPreview)
                    } else if permitsResourceReuse,
                        let reused = try previewResources.updatingTransforms(
                            from: previewModel, to: model)
                    {
                        resources = reused
                    } else if permitsResourceReuse, !resourcesForPreview.isEmpty {
                        resources = try await documentPreviewPreparation.prepare(
                            model, basis: basis, handle: project.handle,
                            sessionAssets: resourcesForPreview)
                    } else {
                        resources = try await prepare(model, basis, project.handle)
                    }
                    guard !closed, session == state.sessionID else { break }
                    if revision == state.workingRevision {
                        previewModel = model
                        previewResources = resources
                        previewRevision = revision
                        preparationError = nil
                        preparationMilliseconds =
                            (ProcessInfo.processInfo.systemUptime - start) * 1000
                    }
                } catch {
                    if !closed, session == state.sessionID, revision == state.workingRevision {
                        preparationError = EditorErrorPresentation.message(error)
                    }
                }
                // Single worker and a replaceable latest request. Limit rebuilds to 10 Hz.
                let remaining = 0.1 - (ProcessInfo.processInfo.systemUptime - start)
                if remaining > 0 { try? await Task.sleep(for: .seconds(remaining)) }
            }
            previewTask = nil
        }
    }
    func save() async -> Bool {
        guard maintenance.allowsMutation else { return false }
        // Check before anything is written, and outside the mutation while the notice is open.
        if !closed, !saveAsBusy, !importingImage, saveTask == nil,
            finishInputInteractions() == .rejected
        {
            await presentInvalidInput?()
            return false
        }
        return
            (try? await maintenance.withMutationAsync {

                guard !saveAsBusy else { return false }
                if let saveTask { return await saveTask.value }
                guard !closed, !importingImage, finishEditing() else { return false }
                if project.handle.origin == .draft { return await saveDraft() }
                guard isDirty else { return true }
                guard let saveService, var snapshot = state.beginSave() else { return false }
                savingIdentity = identity
                saving = true
                let task = Task { [weak self] in
                    guard let self else { return false }
                    defer {
                        saveTask = nil
                        saving = false
                        savingIdentity = nil
                    }
                    do {
                        snapshot.cleanup = await prepareCleanup(snapshot)
                        let receipt = try await saveService(snapshot)
                        if let result = receipt.cleanup { state.retained.finish(result) }
                        guard !closed else { return false }
                        state.accept(receipt)
                        restoration = nil
                        if let savingIdentity { savedIdentity = savingIdentity }
                        if case .committed(let warnings) = receipt.outcome, !warnings.isEmpty {
                            await presentMessage?(
                                EditorText.savedWarning.text, warnings.joined(separator: "\n"))
                        }
                        return true
                    } catch {
                        state.failed(snapshot)
                        guard !closed else { return false }
                        var detail = EditorErrorPresentation.message(error)
                        if error as? WSSSaveError == .externalConflict {
                            detail = EditorText.saveConflictDetail.format(detail)
                        }
                        await presentMessage?(EditorText.saveError.text, detail)
                        return false
                    }
                }
                saveTask = task
                return await task.value

            }) ?? false
    }
    /// Secures what the save drops, away from the main actor: Undo still needs it.
    private func prepareCleanup(_ snapshot: WSSSaveSnapshot) async -> WSSResourceCleanup.Request {
        let retained = state.retained
        let session = state.sessionAssets
        let root = project.handle.root
        let lock = projectLock
        var request = await Task.detached(priority: .userInitiated) {
            let candidates = retained.prepare(snapshot, session: session, root: root)
            return WSSResourceCleanup.Request(
                candidates: candidates, lock: lock ?? .reading(root))
        }.value
        projectLock = request.lock
        request.reserved = state.pathsOnlyOnDisk
        return request
    }
    private func saveDraft() async -> Bool {
        guard let publishDraft else { return false }
        let wasLocked = operationInteractionLocked
        let canvasPresentation = captureCanvasPresentation?()
        interactionLocked = true
        saving = true
        let task = Task { [weak self] () -> Bool in
            guard let self else { return false }
            defer {
                saving = false
                interactionLocked = wasLocked
                saveTask = nil
            }
            do {
                let receipt: WSSSaveAsReceipt
                if let committed = draftPublicationReceipt {
                    receipt = committed
                } else {
                    let name: String
                    let publication: WSSDraftPublication
                    if let basis = libraryImageReplacement, let chooseImageFirstSave {
                        guard let choice = await chooseImageFirstSave(state.workingModel.title),
                            !closed
                        else { return false }
                        name = choice.name
                        publication = choice.replace ? .replacing(basis) : .additional
                    } else {
                        guard let chosen = await chooseFirstSaveName?(state.workingModel.title),
                            !closed
                        else { return false }
                        name = chosen
                        publication = .additional
                    }
                    let title = try WSSSaveAsSnapshot.title(name)
                    let snapshot = try WSSSaveAsSnapshot(
                        document: state.workingModel, state: state,
                        source: project.handle, name: title,
                        destinationID: project.handle.id, publication: publication,
                        isRestored: restoration != nil)
                    receipt = try await publishDraft(snapshot)
                    // Library commit is authoritative. Never repeat publication after this point.
                    draftPublicationReceipt = receipt
                    didPublishDraft?(receipt.project.handle.id)
                }
                guard !closed else { return true }
                let owner = project.handle.draftOwner
                previewTask?.cancel()
                desiredPreview = nil
                await previewTask?.value
                previewTask = nil
                await maskSessionStorage?.waitForLoad()
                while let canvasTask = canvasPreparationTask?() { await canvasTask.value }
                guard !closed else { return true }
                // In-place takeover preserves the native window, pan/zoom and its player clock.
                project = receipt.project
                projectLock = receipt.project.lock
                restoration = nil
                libraryImageSource = nil
                libraryImageReplacement = nil
                snapshot = Snapshot(
                    state: WSSEditorDocumentState(
                        model: receipt.project.document,
                        diskBasis: receipt.project.diskBasis), identity: identity,
                    selection: selection)
                savedIdentity = identity
                previewModel = receipt.project.document
                previewResources = receipt.project.resources
                previewRevision = state.workingRevision
                preparationError = nil
                undoManager.removeAllActions()
                maskSessionStorage?.refresh()
                directionSessionStorage?.refresh()
                if let canvasPresentation { restoreCanvasPresentation?(canvasPresentation) }
                var warnings = receipt.warnings
                do { try owner?.discard() } catch {
                    warnings.append(
                        EditorText.draftCleanupWarning.text
                    )
                }
                if !warnings.isEmpty {
                    await presentMessage?(
                        EditorText.savedWarning.text, warnings.joined(separator: "\n"))
                }
                return true
            } catch {
                guard !closed else { return false }
                await presentMessage?(
                    EditorText.saveError.text, EditorErrorPresentation.firstSaveMessage(error))
                return false
            }
        }
        saveTask = task
        return await task.value
    }
    func waitForPreview() async { await previewTask?.value }
    func waitForSave() async -> Bool {
        if let saveTask { return await saveTask.value }
        return true
    }

    /// `isFinal: false` only collects the decision, as before an update is prepared.
    func resolveChanges(isFinal: Bool = true) async -> Bool {
        guard !saveAsBusy else { return false }
        if let closeTask { return await closeTask.value }
        guard !closed else { return false }
        let input = finishInputInteractions()
        guard input != .blocked else { return false }
        if input == .rejected {
            // Nothing can be saved. Do not lock: disabling the controls would end
            // the draft that Cancel has to preserve. The sheet blocks input.
            let task = Task { [weak self] in
                guard let self, await waitForSave(), !closed else { return false }
                guard await chooseDiscardInvalidInput?() == true else { return false }
                if isFinal { await didDecideDiscard?() }
                return true
            }
            closeTask = task
            let result = await task.value
            closeTask = nil
            return result
        }
        let wasLocked = operationInteractionLocked
        interactionLocked = true
        let task = Task { [weak self] in
            guard let self else { return false }
            guard await waitForSave() else { return false }
            guard isDirty else { return true }
            switch await chooseClose?() ?? .cancel {
            case .cancel: return false
            case .discard:
                if isFinal { await didDecideDiscard?() }
                return true
            case .save: return await save() && !isDirty
            }
        }
        closeTask = task
        let result = await task.value
        closeTask = nil
        interactionLocked = wasLocked
        return result
    }

    func layerDisplayName(at index: Int) -> String {
        let layer = state.workingModel.layers[index]
        if let name = layer.name { return name }
        switch layer.content {
        case .image(let image):
            return EditorText.imageFilename.format(
                URL(fileURLWithPath: image.asset).lastPathComponent)
        case .starfield: return WSSStarfieldText.title
        case .slime: return WSSSlimeText.text("title")
        case .slimePuddle: return WSSSlimePuddleText.text("title")
        case .fog: return WSSFogText.text("title")
        case .bubbles: return WSSBubblesText.title
        case .musicNotes: return WSSMusicNotesText.title
        case .text: return Localization.string(key: "editor.text.title")
        case .particles: return Localization.string(key: "editor.particles.title")
        case .storm: return WSSStormText.title
        case .rain: return EditorText.effectRain.text
        case .trail: return EditorText.effectTrail.text
        }
    }
    /// In model order.
    var layerNames: [String] {
        state.workingModel.layers.indices.map { layerDisplayName(at: $0) }
    }
    var inspection: [WSSInspectionSection] {
        var sections: [WSSInspectionSection] = []
        guard state.workingModel.layers.indices.contains(selectedLayer) else { return sections }
        let dto = state.workingModel.layers[selectedLayer]
        func section(_ kind: WSSInspectionSection.Kind, _ title: String, _ rows: [WSSInspectionRow])
        {
            sections.append(WSSInspectionSection(kind: kind, title: title, entries: rows))
        }
        switch workingScene.layers[selectedLayer] {
        case .image(let image):
            var rows: [WSSInspectionRow] = [
                .init(.visible, String(image.visible)), .init(.opacity, Self.n(image.opacity)),
                .init(.composition, image.composition == .replace ? "replace" : "sourceOver"),
            ]
            if let transform = dto.imageTransform {
                rows += [
                    .init(.center, Self.pair(transform.center)),
                    .init(.size, Self.pair(transform.size)),
                    .init(.scale, Self.pair(transform.scale)),
                    .init(
                        .rotation,
                        "\(Self.n(transform.rotation * 180 / .pi))° (\(Self.n(transform.rotation)) rad)"
                    ),
                ]
            }
            section(.image, EditorText.imageSection.text, rows)
            section(
                .imageAsset, "Image asset", Self.assetRows(image.asset.value, dto.imageDefinition))
            for (index, effect) in image.effects.enumerated() {
                var effectSections = Self.effectSections(
                    effect, index: index, masks: dto.maskDefinitions)
                let address = WSSEffectAddress(layerIndex: selectedLayer, effectIndex: index)
                let parameters = WSSEditorParameter.allCases.filter {
                    $0.value(in: state.workingModel, at: address) != nil
                }
                if !parameters.isEmpty {
                    effectSections[0].editableAddress = address
                    effectSections[0].entries.removeAll { row in
                        parameters.contains { $0.inspectionRowKind == row.kind }
                    }
                }
                for i in effectSections.indices {
                    effectSections[i].target = .effect(index)
                }
                sections += effectSections
            }
            if image.effects.isEmpty { section(.effects, "Effects", [.init(.count, "0")]) }
        case .musicNotes, .text:
            for image in dto.noteImages {
                section(.imageAsset, "Image asset", Self.assetRows(image.asset, image))
            }
        case .starfield, .fog, .particles, .bubbles, .slime, .slimePuddle: break
        case .storm: break  // Dedicated editable storm inspector.
        case .rain(let layer):
            let r = layer.rain
            section(
                .rain, EditorText.effectRain.text,
                [
                    .init(.visible, String(layer.visible)),
                    .init(.composition, layer.composition == .additive ? "additive" : "sourceOver"),
                    .init(.regionOrigin, "\(Self.n(layer.region.x)), \(Self.n(layer.region.y))"),
                    .init(
                        .regionSize,
                        "\(Self.n(layer.region.width)) × \(Self.n(layer.region.height))"
                    ),
                    .init(.direction, "\(Self.n(r.direction))°"), .init(.speed, Self.n(r.speed)),
                    .init(.density, Self.n(r.density)), .init(.length, Self.n(r.length)),
                    .init(.width, Self.n(r.width)), .init(.opacityMin, Self.n(r.opacity.min)),
                    .init(.opacityMax, Self.n(r.opacity.max)), .init(.seed, String(r.seed)),
                ])
        case .trail(let layer):
            let t = layer.configuration
            section(
                .trail, EditorText.effectTrail.text,
                [
                    .init(.visible, String(layer.visible)), .init(.colorMode, t.colorMode.rawValue),
                    .init(.width, Self.n(t.width)), .init(.lifetime, String(t.lifetime)),
                    .init(.emissionS, String(t.emissionRate)), .init(.fadeIn, String(t.fadeIn)),
                    .init(.fadeOut, String(t.fadeOut)), .init(.opacity, Self.n(t.opacity)),
                    .init(.edgeSoftness, Self.n(t.edgeSoftness)),
                    .init(.curveSmoothing, Self.n(t.curveSmoothing)), .init(.seed, String(t.seed)),
                ]
                    + t.colors.enumerated().map {
                        .init(
                            .color($0.offset + 1),
                            "\(Self.n($0.element.r)), \(Self.n($0.element.g)), \(Self.n($0.element.b))"
                        )
                    })
        }
        for index in sections.indices {
            let paths = sections[index].assetPaths
            for path in paths {
                let owners = state.workingModel.layers.enumerated().compactMap {
                    l, node -> String? in
                    if node.noteImages.contains(where: { $0.asset == path }) {
                        return layerNames[l]
                    }
                    guard case .image(let image) = node.content else { return nil }
                    if image.asset == path
                        || image.effects.contains(where: {
                            $0.maskPath == path || $0.fieldDefinition?.asset.value == path
                        })
                    {
                        return layerNames[l]
                    }
                    return nil
                }
                sections[index].entries.append(.init(.usedBy, owners.joined(separator: "; ")))
            }
        }
        return sections
    }
    private static func n(_ value: Float) -> String { String(value) }
    private static func pair(_ values: [Float]) -> String { values.map(n).joined(separator: ", ") }
    private static func assetRows(_ path: String, _ definition: WSSNativeImageDefinition?)
        -> [WSSInspectionRow]
    {
        var rows: [WSSInspectionRow] = [.init(.asset, path)]
        guard let d = definition else {
            return rows + [.init(.contract, "PNG · standard native sampling")]
        }
        rows += [
            .init(.encoding, d.encoding), .init(.format, imageFormatName(path)),
            .init(.dimensions, "\(d.width) × \(d.height)"),
            .init(.uvScale, pair(d.uvScale)), .init(.filter, d.filter), .init(.edge, d.edge),
            .init(.mipmapped, String(d.mipmapped)),
        ]
        return rows
    }
    /// The stored format, taken from the file name the layer really refers to.
    private static func imageFormatName(_ path: String) -> String {
        let name = path.lowercased()
        if name.hasSuffix(".jpg") || name.hasSuffix(".jpeg") { return "JPEG" }
        if name.hasSuffix(".png") { return "PNG" }
        return "-"
    }
    private static func fieldRows(_ id: WSSAssetID) -> [WSSInspectionRow] {
        [
            .init(.fieldAsset, id.value),
            .init(
                .fieldFormat,
                id.value.hasSuffix(".wssvf") ? "wss-vector-field-f16 · v1" : "wss-flow-rgba8 · v1"
            ),
        ]
    }
    private static func effectSections(
        _ effect: WSSImageEffect, index: Int,
        masks: [WSSNativeImageDefinition]
    ) -> [WSSInspectionSection] {
        var sections: [WSSInspectionSection] = []
        func add(
            _ name: String, _ rows: [WSSInspectionRow], kind: WSSInspectionSection.Kind = .effect
        ) {
            sections.append(
                WSSInspectionSection(
                    kind: kind,
                    title: EditorText.effectHeading(index: index, name: name),
                    entries: rows))
        }
        func mask(_ mask: WSSImageMask?) {
            if let id = mask?.asset {
                sections.append(
                    WSSInspectionSection(
                        kind: .mask,
                        title: EditorText.effectHeading(
                            index: index, name: EditorText.mask.text),
                        entries: assetRows(id.value, masks.first { $0.asset == id.value })))
            } else {
                add(EditorText.mask.text, [.init(.coverage, "Full · no mask")], kind: .mask)
            }
        }
        switch effect {
        case .ripple(let r):
            add(
                EditorText.effectRipple.text,
                [
                    .init(.amplitude, n(r.amplitude)), .init(.wavelength, n(r.wavelength)),
                    .init(.stretch, n(r.stretch)), .init(.direction, "\(n(r.direction))°"),
                    .init(.travelSpeed, n(r.travelSpeed)),
                    .init(.evolutionRate, n(r.evolutionRate)),
                    .init(.structureRotation, "\(n(r.structureRotation))°"),
                    .init(.lateralDetail, n(r.lateralDetail)), .init(.seed, String(r.seed)),
                ])
            mask(r.mask)
        case .flow(let f):
            add(
                EditorText.effectFlow.text,
                [
                    .init(.speed, n(f.speed)), .init(.strength, n(f.strength)),
                    .init(.flowEdgeProtection, n(f.edgeProtectionPixels)),
                ] + fieldRows(f.flowMap))
        case .clouds(let c):
            var rows: [WSSInspectionRow] = [
                .init(.primaryVelocity, pair([c.velocity.x, c.velocity.y])),
                .init(.primaryScale, n(c.scale)),
                .init(.intensity, n(c.intensity)), .init(.density, n(c.density)),
                .init(.seed, String(c.seed)),
                .init(.secondaryInfluence, n(c.secondaryInfluence)),
                .init(.softness, n(c.softness)),
                .init(.brightness, n(c.brightness)), .init(.shadingAmount, n(c.shadingAmount)),
                .init(.shadingDirection, "\(n(c.shadingDirection))°"),
            ]
            if let field = c.secondaryField {
                rows += [
                    .init(.secondaryVelocity, pair([field.velocity.x, field.velocity.y])),
                    .init(.secondaryScale, n(field.scale)),
                ]
            } else {
                rows += [.init(.secondaryField, "None")]
            }
            add(EditorText.effectClouds.text, rows)
            mask(c.mask)
        }
        return sections
    }
}

// Keep native responder-chain undo while lifecycle sheets temporarily lock editing.
final class WSSEditorUndoManager: UndoManager {
    var hasPendingInteraction: () -> Bool = { false }
    var finishInteraction: () -> Void = {}
    var permitsEditing: () -> Bool = { true }
    /// An open pen drawing takes Undo for itself.
    var interceptUndo: () -> Bool = { false }
    var blocksRedo: () -> Bool = { false }
    override var canUndo: Bool { permitsEditing() && (hasPendingInteraction() || super.canUndo) }
    override var canRedo: Bool { permitsEditing() && !blocksRedo() && super.canRedo }
    override func undo() {
        if permitsEditing() {
            if interceptUndo() { return }
            finishInteraction()
            if super.canUndo { super.undo() }
        }
    }
    override func redo() {
        if permitsEditing(), !blocksRedo() {
            finishInteraction()
            if super.canRedo { super.redo() }
        }
    }
}
