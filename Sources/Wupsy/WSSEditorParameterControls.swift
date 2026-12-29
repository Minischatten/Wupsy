import AppKit
import SwiftUI

struct WSSEditorParameterControls: View {
    @ObservedObject var document: WSSEditorDocument
    let layerID: WSSLayerID
    let effectID: WSSEffectID
    @State private var resetError: String?
    private var address: WSSEffectAddress? { document.identity.address(layerID, effect: effectID) }
    private var resets: WSSResets {
        .init(finishEditing: document.finishEditing) { action in
            do {
                try action()
                resetError = nil
            } catch { resetError = EditorErrorPresentation.message(error) }
        }
    }
    var body: some View {
        WSSInputMessage(text: resetError)
        ForEach(WSSEditorParameter.allCases.filter { !$0.isAdvancedRipple }, id: \.self) {
            parameter in
            control(parameter)
        }
        if let address,
            WSSEditorParameter.cloudsBrightness.value(in: document.state.workingModel, at: address)
                != nil
        {
            Text(EditorText.cloudsMotionToneHelp.text).wupsyFont(.caption).foregroundStyle(
                .secondary)
        }
        if let address,
            let seed = WSSEditorParameter.cloudsSeed(in: document.state.workingModel, at: address)
        {
            WSSSeedField(
                seed: seed, title: WSSSeedText.title, rollHelp: WSSSeedText.roll,
                commit: { value in
                    if let current = self.address {
                        try document.setCloudsSeed(at: current, value: Double(value))
                    }
                },
                roll: {
                    if let current = self.address {
                        try document.rerollCloudsSeed(at: current)
                    }
                },
                invalid: {
                    WSSDocumentError.invalid("clouds seed must be an unsigned 32-bit integer")
                }
            ).disabled(document.interactionLocked)
        }
        if let address,
            let seed = WSSEditorParameter.rippleSeed(in: document.state.workingModel, at: address)
        {
            WSSInputDisclosureGroup(title: EditorText.rippleAdvanced.text, fullWidthHeader: true) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(WSSEditorParameter.allCases.filter(\.isAdvancedRipple), id: \.self) {
                        parameter in
                        control(parameter)
                    }
                    WSSSeedField(
                        seed: seed, title: EditorText.rippleSeed.text,
                        rollHelp: WSSSeedText.roll,
                        commit: { value in
                            if let current = self.address {
                                try document.setRippleSeed(at: current, value: Double(value))
                            }
                        },
                        roll: {
                            if let current = self.address {
                                try document.rerollRippleSeed(at: current)
                            }
                        },
                        invalid: {
                            WSSDocumentError.invalid(
                                "ripple seed must be an unsigned 32-bit integer")
                        })
                    Text(EditorText.rippleLateralHelp.text).wupsyFont(.caption).foregroundStyle(
                        .secondary)
                }.wupsyPadding(.top, 6)
            }.disabled(document.interactionLocked)
        }
        WSSEffectResetButton(identifier: "effect", perform: resets.perform) {
            try document.resetImageEffect(effectID, of: layerID)
        }.disabled(document.interactionLocked)
    }
    @ViewBuilder private func control(_ parameter: WSSEditorParameter) -> some View {
        if let address,
            let value = parameter.value(in: document.state.workingModel, at: address)
        {
            let sliderRange = parameter.sliderRange(
                in: document.state.workingModel, at: address)
            let standard = WSSAddableEffect.standard(parameter)
            VStack(alignment: .leading, spacing: 4) {
                Text(parameter.title).wupsyFont(.caption).foregroundStyle(.secondary)
                HStack {
                    Slider(
                        value: Binding(
                            get: {
                                Double(
                                    min(
                                        max(value, sliderRange.lowerBound),
                                        sliderRange.upperBound))
                            },
                            set: {
                                if let current = self.address {
                                    try? document.updateSlider(
                                        parameter, at: current, value: Float($0))
                                }
                            }),
                        in: Double(
                            sliderRange.lowerBound)...Double(
                                max(sliderRange.lowerBound + 0.001, sliderRange.upperBound)),
                        onEditingChanged: { editing in
                            if editing {
                                if let current = self.address {
                                    document.beginSlider(parameter, at: current)
                                }
                            } else {
                                document.endSlider()
                            }
                        }
                    )
                    .disabled(sliderRange.upperBound == sliderRange.lowerBound)
                    .accessibilityLabel(parameter.title)
                    .wssSliderValue(
                        Double(value), unit: .init(inTitle: parameter.title),
                        digits: parameter.displayFractionDigits)
                    WSSParameterTextField(
                        value: value, range: parameter.validRange, title: parameter.title,
                        maximumFractionDigits: parameter.displayFractionDigits
                    ) {
                        if let current = self.address {
                            try document.setParameter(parameter, at: current, value: $0)
                        }
                    }.wupsyControlFrame(width: 85)
                        .wssFieldReset(
                            resets, parameter.title, "wss.effect.reset.\(parameter.rawValue)",
                            isStandard: standard == nil || value == standard
                        ) {
                            if let standard, let current = self.address {
                                try document.setParameter(parameter, at: current, value: standard)
                            }
                        }
                }
            }.disabled(document.interactionLocked)
        }
    }

}

extension WSSEditorParameter {
    /// Display only; the stored value keeps every digit.
    var displayFractionDigits: Int {
        switch self {
        case .flowSpeed, .flowStrength, .flowEdgeProtection: return 3
        default: return 2
        }
    }
}

/// How every number field shows its value. Only the display is rounded.
struct WSSParameterNumberPresentation {
    var maximumFractionDigits = 3
    var locale: Locale = .current
    func display(_ value: Float) -> String { display(Double(value)) }
    func display(_ value: Double) -> String {
        let digits = Self.digits(for: value, configured: maximumFractionDigits)
        return value.formatted(
            .number.grouping(.never).precision(.fractionLength(0...digits)).locale(locale))
    }
    /// Values from 0.1 up keep the configured number of decimals. Smaller values get more, so
    /// that at least three significant digits show, but never more than seven decimals.
    /// Whole-number fields (no decimals) stay as they are.
    static func digits(for value: Double, configured: Int) -> Int {
        guard configured > 0, value.isFinite, value != 0, abs(value) < 0.1 else {
            return configured
        }
        let needed = 2 - Int(floor(log10(abs(value))))
        return min(max(configured, needed), 7)
    }
}

extension WSSParameterTextField {
    /// A Double outside the scene, such as a brush size. The owner shows the message about a
    /// rejected value, because these fields stand in a narrow row.
    init(
        _ title: String, value: Double, range: ClosedRange<Double>, digits: Int,
        showMessage: @escaping (String?) -> Void, commit: @escaping (Double) -> Void
    ) {
        self.init(
            value: Float(value), range: Float(range.lowerBound)...Float(range.upperBound),
            title: title, maximumFractionDigits: digits, exactValue: value, exactRange: range,
            commitExact: commit, showMessage: showMessage, commit: { commit(Double($0)) })
    }
}
extension ClosedRange<Double> {
    /// For a value that is checked where it is used.
    static var everyNumber: Self { -.greatestFiniteMagnitude ... .greatestFiniteMagnitude }
}
/// The message about a rejected number, below the row of its field.
struct WSSInputMessage: View {
    let text: String?
    var body: some View {
        if let text { Text(text).wupsyFont(.caption).foregroundStyle(.red) }
    }
}

/// The numeric fields of a collapsible section. Collapsing would remove them and
/// silently drop a rejected draft, which also lifted the refusal to save.
@MainActor final class WSSInputScope {
    private let fields = NSHashTable<WSSParameterTextField.Coordinator>.weakObjects()
    func add(_ field: WSSParameterTextField.Coordinator) { fields.add(field) }
    /// Drops every draft, before other values replace the ones of the fields.
    func discardDrafts() {
        for coordinator in fields.allObjects {
            if let field = coordinator.field { coordinator.discardDraft(in: field) }
        }
    }
    /// Commits valid drafts. A rejected one keeps the section open and takes the focus.
    func permitsCollapse() -> Bool {
        for coordinator in fields.allObjects {
            guard let field = coordinator.field, let window = field.window else { continue }
            if coordinator.hasDraft(in: field), !coordinator.accept(field) {
                if field.currentEditor() == nil { window.makeFirstResponder(field) }
                return false
            }
            // End editing while the field is still mounted. The accepted value is
            // already the baseline, so textShouldEndEditing cannot commit it twice.
            if field.currentEditor() != nil, !window.makeFirstResponder(nil) { return false }
        }
        return true
    }
}

private struct WSSInputScopeKey: EnvironmentKey {
    static let defaultValue: WSSInputScope? = nil
}
extension EnvironmentValues {
    var wssInputScope: WSSInputScope? {
        get { self[WSSInputScopeKey.self] }
        set { self[WSSInputScopeKey.self] = newValue }
    }
}

/// Use this instead of DisclosureGroup wherever the content can hold numeric fields.
struct WSSInputDisclosureGroup<Content: View>: View {
    let title: String
    var initiallyExpanded = false
    /// The whole header row is one button, not only the small chevron.
    var fullWidthHeader = false
    @ViewBuilder let content: () -> Content
    @State private var expanded: Bool
    @State private var scope = WSSInputScope()
    init(
        title: String, initiallyExpanded: Bool = false, fullWidthHeader: Bool = false,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.initiallyExpanded = initiallyExpanded
        self.fullWidthHeader = fullWidthHeader
        self.content = content
        _expanded = State(initialValue: initiallyExpanded)
    }
    var body: some View {
        let group = DisclosureGroup(
            title,
            isExpanded: Binding(
                get: { expanded },
                set: { if $0 || scope.permitsCollapse() { expanded = $0 } })
        ) {
            content().environment(\.wssInputScope, scope)
        }
        if fullWidthHeader {
            group.disclosureGroupStyle(WSSFullWidthDisclosureStyle())
        } else {
            group
        }
    }
}

/// A disclosure group whose complete header row toggles it: chevron, title and the free
/// space up to the right edge. One click is one state change; the button keeps keyboard
/// focus and reports its expanded state to VoiceOver.
struct WSSFullWidthDisclosureStyle: DisclosureGroupStyle {
    @Environment(\.wupsyMetrics) private var metrics

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                configuration.isExpanded.toggle()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: configuration.isExpanded ? "chevron.down" : "chevron.right")
                        .frame(width: 12)
                        .accessibilityHidden(true)
                    configuration.label
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, minHeight: metrics.target(24), alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(
                Localization.string(
                    key: configuration.isExpanded
                        ? "editor.group.expanded" : "editor.group.collapsed"))
            if configuration.isExpanded { configuration.content }
        }
    }
}

/// Tells its owner when it receives the keyboard focus, by mouse or Tab key.
final class WSSFocusReportingTextField: NSTextField {
    var onFocus: (() -> Void)?

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        // Deferred: focus can move while SwiftUI is updating its views.
        if accepted { DispatchQueue.main.async { [weak self] in self?.onFocus?() } }
        return accepted
    }
}

struct WSSParameterTextField: NSViewRepresentable {
    @Environment(\.wupsyMetrics) private var metrics
    let value: Float
    let range: ClosedRange<Float>
    let title: String
    var maximumFractionDigits = 3
    var locale: Locale = .current
    var presentation: WSSParameterNumberPresentation {
        .init(maximumFractionDigits: maximumFractionDigits, locale: locale)
    }
    // Exact scalar path for trail lifetime and UInt32 seeds (never round through Float).
    var exactValue: Double? = nil
    var exactRange: ClosedRange<Double>? = nil
    var commitExact: ((Double) throws -> Void)? = nil
    /// Where set, the message about a rejected value goes to the owner, which shows it in
    /// its own wide area, instead of below the narrow field.
    var showMessage: ((String?) -> Void)? = nil
    /// The message for a value outside the range; nil uses the general one.
    var rangeMessage: String? = nil
    /// Called after the field received the keyboard focus.
    var onFocus: (() -> Void)? = nil
    var accessibilityHelp: String? = nil
    /// Called when the model refuses an in-range value. Returns true when the owner handled
    /// the refusal completely (it shows its own notice or offers an adjustment): the field
    /// then returns to the model value and may be left. Without it, or with false, the
    /// rejected draft stays. Other validation failures never reach it.
    var onRefusal: ((Error, String, Double) -> Bool)? = nil
    let commit: (Float) throws -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSStackView {
        let text = presentation.display(value)
        let field: NSTextField =
            onFocus == nil ? NSTextField(string: text) : WSSFocusReportingTextField(string: text)
        context.coordinator.show(value, in: field)
        field.delegate = context.coordinator
        field.setAccessibilityLabel(title)
        let hint = NSTextField(wrappingLabelWithString: "")
        hint.font = .systemFont(ofSize: metrics.points(10))
        hint.textColor = .systemRed
        hint.isHidden = true
        let stack = NSStackView(views: [field, hint])
        stack.orientation = .vertical
        stack.alignment = .leading
        context.coordinator.field = field
        context.coordinator.hint = hint
        return stack
    }
    func updateNSView(_ view: NSStackView, context: Context) {
        if let field = context.coordinator.field {
            (field as? WSSFocusReportingTextField)?.onFocus = onFocus
            if let accessibilityHelp { field.setAccessibilityHelp(accessibilityHelp) }
        }
        context.environment.wssInputScope?.add(context.coordinator)
        if let field = context.coordinator.field {
            context.coordinator.synchronize(self, in: field)
        }
        // Disabling ends editing without validation and would drop the draft, so a
        // later save would silently use the old value. Sheets disable some inspectors.
        if let field = context.coordinator.field,
            context.environment.isEnabled || field.currentEditor() == nil
                || !context.coordinator.hasDraft(in: field)
        {
            field.isEnabled = context.environment.isEnabled
        }
        if let field = context.coordinator.field {
            field.controlSize = metrics.nativeControlSize
            field.font = .systemFont(ofSize: metrics.points(NSFont.systemFontSize))
        }
        context.coordinator.hint?.font = .systemFont(ofSize: metrics.points(10))
        context.coordinator.follow(context.environment.wssFocusRequest)
    }
    final class Coordinator: NSObject, NSTextFieldDelegate {
        /// Return accepted the entry. Editing goes on, so AppKit reports no end.
        static let didConfirm = Notification.Name("WSSParameterTextFieldDidConfirm")
        var parent: WSSParameterTextField
        weak var field: NSTextField?
        weak var hint: NSTextField?
        // Keep the displayed baseline separate from the full-precision model.
        // Text edits are drafts until Return or a validated focus change.
        private var editing = false
        private var unchangedText: String?
        private var unchangedExact: Double?
        private var unchangedValue: Float
        /// Each refusal is audible; saving and discarding must not cause one.
        private(set) var refusedEndEditing = 0
        /// A value in range that the model refused when it was committed.
        private var rejectedText: String?
        init(_ parent: WSSParameterTextField) {
            self.parent = parent
            unchangedValue = parent.value
            unchangedExact = parent.exactValue
            if let exact = parent.exactValue {
                unchangedText = parent.presentation.display(exact)
            } else {
                unchangedText = parent.presentation.display(parent.value)
            }
        }
        /// Set by typing only. Focusing and confirming does not set it.
        private var userEdited = false
        private var followedRequest: Int?
        func follow(_ request: Int) {
            guard let followedRequest, request != followedRequest else {
                followedRequest = request
                return
            }
            self.followedRequest = request
            // After the update that removes the control which had the focus. VoiceOver
            // follows the keyboard focus.
            DispatchQueue.main.async { [weak self] in
                guard let field = self?.field, field.isEnabled else { return }
                field.window?.makeFirstResponder(field)
            }
        }
        func hasDraft(in field: NSTextField) -> Bool {
            let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if text != unchangedText?.trimmingCharacters(in: .whitespacesAndNewlines) {
                return true
            }
            // The shown text can be a rounded form of the model value. An entry typed on
            // purpose that equals the shown text still replaces the exact value.
            guard userEdited else { return false }
            let plain = text.replacingOccurrences(of: ",", with: ".")
            if let exact = unchangedExact { return Double(plain).map { $0 != exact } ?? false }
            return Float(plain).map { $0 != unchangedValue } ?? false
        }
        func synchronize(_ next: WSSParameterTextField, in field: NSTextField) {
            let changed =
                parent.value.bitPattern != next.value.bitPattern
                || parent.exactValue?.bitPattern != next.exactValue?.bitPattern
            parent = next
            if editing || field.currentEditor() != nil {
                guard changed else { return }
                if hasDraft(in: field) {
                    // Preserve an active draft, but Escape/no-change confirmation
                    // must return to the latest slider/undo value, not stale data.
                    unchangedValue = next.value
                    unchangedExact = next.exactValue
                    return
                }
            }
            show(next.value, in: field)
        }
        private func restore(in field: NSTextField) {
            if let exact = unchangedExact {
                showExact(exact, in: field)
            } else {
                show(unchangedValue, in: field)
            }
        }
        /// Returns the field to the current model value without committing.
        func discardDraft(in field: NSTextField) {
            restore(in: field)
            hideHint()
        }
        /// An update with the same text must not touch the selection of a focused field:
        /// the next entry would be added to the number instead of replacing it.
        private func write(_ text: String, in field: NSTextField) {
            let editor = field.currentEditor()
            guard field.stringValue != text || editor.map({ $0.string != text }) == true else {
                return
            }
            field.stringValue = text
            editor?.string = text
            editor?.selectAll(nil)
        }
        func showExact(_ value: Double, in field: NSTextField) {
            let text = parent.presentation.display(value)
            userEdited = false
            write(text, in: field)
            unchangedText = text
            unchangedExact = value
        }
        func show(_ value: Float, in field: NSTextField) {
            if let exact = parent.exactValue {
                showExact(exact, in: field)
                return
            }
            let text = parent.presentation.display(value)
            userEdited = false
            write(text, in: field)
            unchangedText = text
            unchangedValue = value
            unchangedExact = nil
        }
        func controlTextDidBeginEditing(_ notification: Notification) {
            editing = true
            // AppKit can deliver this after the first deletion. Never rewrite the
            // text or capture that first keystroke as an unchanged baseline.
            if let field = notification.object as? NSTextField {
                self.field = field
                (field.currentEditor() as? NSTextView)?.allowsUndo = false
            }
        }
        func controlTextDidChange(_ notification: Notification) {
            userEdited = true
            hideHint()
        }
        func controlTextDidEndEditing(_ notification: Notification) {
            editing = false
        }

        private func number(_ text: String, in range: ClosedRange<Double>) -> Double? {
            guard let value = Double(text.replacingOccurrences(of: ",", with: ".")),
                value.isFinite, range.contains(value)
            else { return nil }
            return value
        }
        // Float's roundtrip spelling preserves untouched persisted values exactly.
        private func number(_ text: String, in range: ClosedRange<Float>) -> Float? {
            guard let value = Float(text.replacingOccurrences(of: ",", with: ".")),
                value.isFinite, range.contains(value)
            else { return nil }
            return value
        }
        private func trimmed(_ field: NSTextField) -> String {
            field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        private var shownMessage: String?
        private var rangeText: String { parent.rangeMessage ?? EditorText.numberRange.text }
        private func showHint(_ message: String) {
            shownMessage = message
            if let showMessage = parent.showMessage {
                // May be reached while SwiftUI updates the view.
                DispatchQueue.main.async { showMessage(message) }
                return
            }
            hint?.stringValue = message
            hint?.isHidden = false
        }
        private func hideHint() {
            hint?.isHidden = true
            guard shownMessage != nil else { return }
            shownMessage = nil
            if let showMessage = parent.showMessage {
                DispatchQueue.main.async { showMessage(nil) }
            }
        }
        /// Whether the field holds an invalid draft. Commits nothing; an unconfirmed
        /// draft gets its hint.
        func revealsRejectedDraft(in field: NSTextField) -> Bool {
            guard hasDraft(in: field) else { return false }
            let text = trimmed(field)
            let inRange =
                if parent.commitExact != nil, let range = parent.exactRange {
                    number(text, in: range) != nil
                } else {
                    number(text, in: parent.range) != nil
                }
            guard !inRange || text == rejectedText else { return false }
            if shownMessage == nil { showHint(rangeText) }
            return true
        }

        func accept(_ field: NSTextField) -> Bool {
            let text = trimmed(field)
            if !hasDraft(in: field) {
                restore(in: field)
                hideHint()
                return true
            }
            // Cleared before committing: the commit itself must pass the document check.
            rejectedText = nil
            do {
                if let commit = parent.commitExact, let range = parent.exactRange {
                    guard let value = number(text, in: range) else {
                        showHint(rangeText)
                        return false
                    }
                    if value != unchangedExact { try commit(value) }
                    showExact(value, in: field)
                } else {
                    guard let value = number(text, in: parent.range) else {
                        showHint(rangeText)
                        return false
                    }
                    if value != unchangedValue { try parent.commit(value) }
                    show(value, in: field)
                }
                hideHint()
                return true
            } catch {
                // The entry as the user typed it, plus its parsed value.
                let typed = Double(text.replacingOccurrences(of: ",", with: ".")) ?? .nan
                if parent.onRefusal?(error, text, typed) == true {
                    rejectedText = nil
                    restore(in: field)
                    hideHint()
                    return true
                }
                rejectedText = text
                showHint(EditorErrorPresentation.message(error))
                return false
            }
        }
        func control(_ control: NSControl, textShouldEndEditing fieldEditor: NSText) -> Bool {
            guard let field = control as? NSTextField else { return true }
            let accepted = accept(field)
            if !accepted { refusedEndEditing += 1 }
            return accepted
        }
        func control(
            _ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector
        ) -> Bool {
            guard let field = control as? NSTextField else { return false }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                restore(in: field)
                hideHint()
                field.window?.makeFirstResponder(nil)
                return true
            }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                // The focus stays, so that Tab continues here. Without a focused field the
                // window had it, and VoiceOver left the inspector.
                if accept(field) {
                    field.currentEditor()?.selectAll(nil)
                    NotificationCenter.default.post(name: Self.didConfirm, object: field)
                }
                return true
            }
            return false
        }
    }
}
