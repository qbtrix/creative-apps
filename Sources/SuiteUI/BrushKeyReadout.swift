// BrushKeyReadout.swift: KeyReadout, the capsule a canvas shows for a moment after a key (its text after optional
// marks, with a fade in SuiteMotion.state, none under Reduce Motion; a new `serial` restarts it, nil text hides it at
// once), and BrushKeyReadout (brush-keys BK-5), the one for a brush key: "Size 25 px" or "Opacity 45%" for 0.8 s.
// Library's loupe uses KeyReadout to confirm a cull key (#3634). It starts shown, so a snapshot draws it.
import Accessibility
import SuiteKernel
import SwiftUI

public struct BrushKeyReadout: View {
    /// How long, in seconds, the readout stays after the last key.
    public nonisolated static let duration = 0.8
    private let action: BrushKeyAction?
    private let serial: Int
    @State private var shown: String?
    @Environment(\.suiteReduceMotion) private var reduceMotion

    /// The readout for `action`; a new `serial` shows it again for `duration`.
    public init(action: BrushKeyAction?, serial: Int) {
        self.action = action
        self.serial = serial
    }

    /// What the readout says for `action`.
    public nonisolated static func text(for action: BrushKeyAction) -> String {
        switch action {
        case .brush(.size(let px)): "Size \(NumericInput.text(px, decimals: 0, unit: "px"))"
        case .brush(.hardness(let p)): "Hardness \(NumericInput.text(p, decimals: 0, unit: "%"))"
        case .brush(.opacity(let p)): "Opacity \(NumericInput.text(p, decimals: 0, unit: "%"))"
        case .brush(.flow(let p)): "Flow \(NumericInput.text(p, decimals: 0, unit: "%"))"
        case .brush(.spacing(let p)): "Spacing \(NumericInput.text(p, decimals: 0, unit: "%"))"
        case .layerOpacity(let p): "Layer opacity \(NumericInput.text(p, decimals: 0, unit: "%"))"
        }
    }

    public var body: some View {
        KeyReadout(
            text: action.map(Self.text(for:)), serial: serial, duration: Self.duration,
            identifier: "suite.brush.readout") { EmptyView() }
    }
}

/// A capsule that shows `text` after `marks` for `duration` seconds once
/// `serial` changes, then fades out. Never takes a click. With `announces`,
/// VoiceOver speaks the text when it shows.
public struct KeyReadout<Marks: View>: View {
    private let text: String?
    private let serial: Int
    private let duration: Double
    private let identifier: String
    private let announces: Bool
    private let marks: Marks
    @State private var shown: String?
    @Environment(\.suiteReduceMotion) private var reduceMotion

    public init(
        text: String?, serial: Int, duration: Double, identifier: String, announces: Bool = false,
        @ViewBuilder marks: () -> Marks
    ) {
        self.text = text
        self.serial = serial
        self.duration = duration
        self.identifier = identifier
        self.announces = announces
        self.marks = marks()
        _shown = State(initialValue: text)
    }

    public var body: some View {
        ZStack {
            if let shown {
                HStack(spacing: SuiteSpacing.xs) {
                    marks
                    Text(shown)
                }
                .font(SuiteFont.pill)
                .foregroundStyle(SuiteColor.textPrimary)
                .padding(SuiteInset.pill)
                .background(SuiteColor.card, in: Capsule())
                .overlay(Capsule().strokeBorder(SuiteColor.outline, lineWidth: 1))
                .fixedSize()
                .transition(.opacity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(shown)
                .accessibilityValue(shown)
                .accessibilityIdentifier(identifier)
            }
        }
        .animation(SuiteMotion.state(reduceMotion: reduceMotion), value: shown)
        .allowsHitTesting(false)
        .task(id: serial) {
            shown = text
            guard let text else { return }
            if announces { AccessibilityNotification.Announcement(text).post() }
            try? await Task.sleep(for: .seconds(duration))
            if !Task.isCancelled { shown = nil }
        }
    }
}
