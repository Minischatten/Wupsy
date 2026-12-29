import SwiftUI

struct WSSMaskCanvasTools: View {
    @ObservedObject var session: WSSMaskCanvasSession
    @ObservedObject var document: WSSEditorDocument
    @State private var inputMessage: String?
    init(document: WSSEditorDocument) {
        self.document = document
        session = document.maskCanvas
    }
    private var directPaint: Bool {
        document.maskManagementTarget?.slot.supportsDirectPaint == true
    }
    private var paintsShape: Bool { session.paintsShape }
    private var actions: [WSSMaskAction] {
        // The drain opening is cleared or removed; it has no import and no fill.
        if session.paintsDrain { return [.clear] }
        // A puddle shape always has its mask.
        return paintsShape ? [.replace, .clear, .fill] : WSSMaskAction.allCases
    }
    /// A painted puddle chooses between its two masks.
    @ViewBuilder private var drawTarget: some View {
        if let target = document.maskManagementTarget, target.slot.isPuddleShape {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(WSSSlimePuddleText.text("drawTarget")).wupsyFont(.caption)
                    Picker(
                        WSSSlimePuddleText.text("drawTarget"),
                        selection: Binding(
                            get: { target.slot == .puddleDrain },
                            set: { document.setDrainEditing(target.layerID, $0) })
                    ) {
                        Text(WSSSlimePuddleText.text("drawMaterial")).tag(false)
                        Text(WSSSlimePuddleText.text("drawDrain")).tag(true)
                    }
                    .labelsHidden().pickerStyle(.segmented).fixedSize()
                    .accessibilityLabel(WSSSlimePuddleText.text("drawTarget"))
                    .help(WSSSlimePuddleText.text("drawTargetHelp"))
                    .accessibilityIdentifier("wss.slimePuddle.drawTarget")
                    if target.slot == .puddleDrain {
                        Button(WSSSlimePuddleText.text("removeDrain")) {
                            Task { await document.performMaskAction(.remove) }
                        }
                        .disabled(!document.canManageMask(.remove))
                        .help(WSSSlimePuddleText.text("removeDrainHelp"))
                        .accessibilityIdentifier("wss.slimePuddle.removeDrain")
                    }
                }
                if target.slot == .puddleDrain {
                    Text(WSSSlimePuddleText.text("drainOverlayHelp")).wupsyFont(.caption)
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .wupsyPadding(.horizontal, 10).wupsyPadding(.bottom, 4)
            .disabled(
                document.interactionLocked || document.importingImage || document.saving
                    || document.saveAsBusy)
        }
    }
    var body: some View {
        drawTarget
        if document.maskManagementTarget != nil {
            HStack {
                Menu(EditorText.mask.text) {
                    ForEach(actions, id: \.self) { action in
                        Button(action.title) {
                            Task { await document.performMaskAction(action) }
                        }
                        .disabled(!document.canManageMask(action))
                    }
                }.fixedSize()
                if document.maskManagementTarget?.slot == .rain {
                    Button(EditorText.rainFullArea.text) {
                        Task { await document.performMaskAction(.remove) }
                    }
                    .disabled(!document.canManageMask(.remove))
                    .accessibilityIdentifier("wss.mask.full-area")
                }
                if !directPaint && !paintsShape && document.selectedMaskTarget == nil {
                    Text(EditorText.maskBlackHint.text)
                        .wupsyFont(.caption).foregroundStyle(.secondary)
                }
            }.wupsyPadding(.horizontal, 10)
                .disabled(
                    document.interactionLocked || document.importingImage || document.saving
                        || document.saveAsBusy)
            if !directPaint && session.loaded == nil {
                brush.wupsyPadding(.horizontal, 10).wupsyPadding(.bottom, 8)
                    .disabled(
                        !document.canManageMask(.create) && document.selectedMaskTarget == nil
                            || document.interactionLocked || document.importingImage
                            || document.saving || document.saveAsBusy || !session.overlayAvailable)
            }
        }
        if directPaint || session.loaded != nil {
            VStack(alignment: .leading, spacing: 6) {
                settings
                WSSInputMessage(text: inputMessage)
            }.wupsyPadding(.horizontal, 10).wupsyPadding(.bottom, 8)
                .disabled(
                    session.blocksDocumentActions || !session.overlayAvailable
                        || document.interactionLocked || document.importingImage || document.saving
                        || document.saveAsBusy)
        }
        if let error = session.error {
            Text(error).wupsyFont(.caption).foregroundStyle(.secondary).wupsyPadding(
                .horizontal, 10)
        }
    }
    @ViewBuilder private var settings: some View {
        if paintsShape {
            shapeSettings
        } else {
            maskSettings
        }
    }
    // Brush and eraser in scene pixels; a shape has no brush opacity.
    private var shapeSettings: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                brush
                eraserToggle
                size
                erase
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    brush
                    eraserToggle
                }
                HStack {
                    size
                    erase
                }
            }
        }
    }
    private var eraserToggle: some View {
        Toggle(
            WSSSlimePuddleText.text("eraser"),
            isOn: Binding(get: { session.eraser }, set: { session.setEraser($0) })
        )
        .toggleStyle(.button).help(WSSSlimePuddleText.text("eraserHelp"))
        .accessibilityIdentifier("wss.mask.eraser")
    }
    private var maskSettings: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                brush
                size
                opacity
                erase
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    brush
                    size
                }
                HStack {
                    opacity
                    erase
                }
            }
        }
    }
    @ViewBuilder private var brush: some View {
        if directPaint {
            // Match the existing direct Direction Paint title, without a toggle action.
            Text(EditorText.brush.text).wupsyFont(.headline)
                .accessibilityIdentifier("wss.mask.brush-title")
        } else {
            Toggle(
                EditorText.brush.text,
                isOn: Binding(get: { session.brushEnabled }, set: { session.setBrush($0) })
            )
            .toggleStyle(.button).help(
                session.paintsDrain
                    ? WSSSlimePuddleText.text("drainBrushHelp")
                    : paintsShape
                        ? WSSSlimePuddleText.text("brushHelp") : EditorText.maskBrushHelp.text
            )
            .accessibilityIdentifier("wss.mask.brush")
        }
    }
    private var displayedDiameter: Double {
        directPaint ? min(session.maximumDiameter, max(1, session.diameter)) : session.diameter
    }
    private var size: some View {
        HStack(spacing: 4) {
            Text(EditorText.brushSize.text).wupsyFont(.caption)
            Slider(
                value: Binding(
                    get: { log2(displayedDiameter) }, set: { session.setDiameter(pow(2, $0)) }),
                in: 0...max(0.001, log2(session.maximumDiameter))
            ) {
                Text(EditorText.maskDiameter.text)
            }
            .labelsHidden()
            .wssSliderValue(displayedDiameter, unit: .pixels, digits: 1)
            .accessibilityIdentifier("wss.mask.diameter")
            .frame(minWidth: 50, idealWidth: 75, maxWidth: 110)
            WSSParameterTextField(
                EditorText.brushSizeAX.text, value: displayedDiameter,
                range: 1...max(1, session.maximumDiameter), digits: 1,
                showMessage: { inputMessage = $0 }, commit: { session.setDiameter($0) }
            )
            .fixedSize(horizontal: false, vertical: true).frame(width: 54)
            Text("px").wupsyFont(.caption)
        }.fixedSize(horizontal: true, vertical: false)
    }
    private var opacity: some View {
        HStack(spacing: 4) {
            Text(EditorText.maskOpacity.text).wupsyFont(.caption)
            Slider(
                value: Binding(get: { session.opacity }, set: { session.setOpacity($0) }), in: 0...1
            ) {
                Text(EditorText.maskOpacityAX.text)
            }
            .labelsHidden()
            .wssSliderValue(session.opacity * 100, unit: .percent, digits: 1)
            .accessibilityIdentifier("wss.mask.opacity")
            .frame(minWidth: 45, idealWidth: 65, maxWidth: 90)
            WSSParameterTextField(
                EditorText.maskOpacityPercent.text, value: session.opacity * 100, range: 0...100,
                digits: 1, showMessage: { inputMessage = $0 },
                commit: { session.setOpacity($0 / 100) }
            )
            .fixedSize(horizontal: false, vertical: true).frame(width: 48)
            Text("%").wupsyFont(.caption)
        }.fixedSize(horizontal: true, vertical: false)
            .help(EditorText.maskOpacityHelp.text)
    }
    private var erase: some View {
        Text(EditorText.optionErase.text).wupsyFont(.caption).help(EditorText.maskEraseHelp.text)
    }
}
