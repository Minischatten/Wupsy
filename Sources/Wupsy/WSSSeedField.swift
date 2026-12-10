import SwiftUI

/// An editable seed with a dice button next to it. The button asks for a new seed; the owner
/// decides how it is stored, so the field fits every effect that keeps a UInt32 seed.
struct WSSSeedField: View {
    let seed: UInt32
    let title: String
    let rollHelp: String
    let commit: (UInt32) throws -> Void
    let roll: () throws -> Void
    let invalid: () -> Error
    /// Distinct where one inspector holds more than one seed.
    var rollIdentifier = "wss.seed.roll"

    /// The one source of random seeds, for the dice and for new layers.
    static func randomSeed(differingFrom current: UInt32? = nil) -> UInt32 {
        var next = UInt32.random(in: 0...UInt32.max)
        while next == current { next = UInt32.random(in: 0...UInt32.max) }
        return next
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title).wupsyFont(.caption)
            Spacer()
            WSSParameterTextField(
                value: Float(seed), range: 0...Float(UInt32.max), title: title,
                maximumFractionDigits: 0, exactValue: Double(seed),
                exactRange: 0...Double(UInt32.max),
                commitExact: { value in
                    guard let seed = UInt32(exactly: value) else { throw invalid() }
                    try commit(seed)
                },
                commit: { _ in throw invalid() }
            ).wupsyControlFrame(width: 110)
            Button {
                try? roll()
            } label: {
                Image(systemName: "dice")
            }
            .help(rollHelp)
            .accessibilityLabel(rollHelp)
            .accessibilityIdentifier(rollIdentifier)
        }
    }
}
