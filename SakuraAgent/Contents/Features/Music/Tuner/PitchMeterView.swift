import SwiftUI

extension PitchMeterColorTier {
    var color: Color {
        switch self {
        case .onNote: return .green
        case .close: return .yellow
        case .off: return .orange
        case .far: return .red
        }
    }
}

/// The small window beside Play Along: the note being heard and an equalizer-style bar. The middle is
/// dead on the note; the bar grows up for sharp and down for flat, warming in color as it drifts away.
struct PitchMeterView: View {
    let display: PitchMeterDisplay
    private let segments = 10

    var body: some View {
        VStack(spacing: 8) {
            Text(display.heardNoteName ?? "–")
                .font(.system(size: 34, weight: .semibold, design: .rounded))
                .opacity(display.state == .tracking ? 1 : 0.4)
            if let sounding = display.soundingNoteName {
                Text(appString("Sounds as \(sounding)")).font(.caption).foregroundStyle(.secondary)
            }
            if let expected = display.expectedNoteName {
                Text(appString("Aim for \(expected)")).font(.caption).foregroundStyle(.secondary)
            }
            bar
            Text(caption).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(12)
        .frame(width: 130)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(appString("Pitch meter"))
        .accessibilityValue(caption)
    }

    private var caption: String {
        switch display.state {
        case .silent: return appString("Play a note")
        case .tooQuiet: return appString("A little louder")
        case .unsteady: return appString("Hold the note steady")
        case .tracking: return display.cents.map(PitchMeterModel.describe(cents:)) ?? ""
        }
    }

    /// Sharp segments rise above the middle line, flat ones fall below it.
    private var bar: some View {
        VStack(spacing: 2) {
            ForEach((-segments...segments).reversed().filter { $0 != 0 }, id: \.self) { step in
                RoundedRectangle(cornerRadius: 2)
                    .fill(isLit(step) ? PitchMeterColorTier.tier(forFraction: Double(abs(step)) / Double(segments)).color : Color.secondary.opacity(0.15))
                    .frame(height: 6)
                    .opacity(display.state == .tracking ? 1 : 0.4)
                if step == 1 { Rectangle().fill(.primary.opacity(0.7)).frame(height: 2) }
            }
        }
        .frame(width: 44)
    }

    private func isLit(_ step: Int) -> Bool {
        guard display.state != .silent else { return false }
        let lit = Int((abs(display.level) * Double(segments)).rounded(.up))
        return display.level * Double(step) > 0 && abs(step) <= lit
    }
}

#Preview("Sharp") {
    PitchMeterView(display: PitchMeterDisplay(
        state: .tracking, heardNoteName: "C5", soundingNoteName: "B♭4", expectedNoteName: nil, cents: 18,
        level: 0.36, scaleLimitCents: 50, isInTune: false, isPlayingDifferentNote: false))
}

#Preview("Idle") { PitchMeterView(display: .idle) }
