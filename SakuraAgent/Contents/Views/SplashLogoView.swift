import SwiftUI

/// SakuraAgent's logo: a cherry blossom (sakura) on a soft pink gradient
/// badge, with a GenAI "sparkles" accent — the app's local-AI identity laid
/// over its namesake flower. Native emoji + SF Symbol, no extra package or
/// asset needed (same artwork decision as the rest of the app). Used on the
/// splash screen; also the shape to export as the app icon if one is added
/// later.
struct SplashLogoView: View {
    var diameter: CGFloat = 112

    @State private var isSparkling = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color.pink.opacity(0.35), Color.pink.opacity(0.12)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(Circle().strokeBorder(Color.pink.opacity(0.25), lineWidth: 1))
                .frame(width: diameter, height: diameter)

            Text("🌸")
                .font(.system(size: diameter * 0.52))
                .frame(width: diameter, height: diameter)

            sparkleBadge
                .offset(x: diameter * 0.08, y: -diameter * 0.08)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) {
                isSparkling = true
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "SakuraAgent"))
    }

    private var sparkleBadge: some View {
        Circle()
            .fill(.white)
            .frame(width: diameter * 0.34, height: diameter * 0.34)
            .overlay(
                Image(systemName: "sparkles")
                    .font(.system(size: diameter * 0.18, weight: .semibold))
                    .foregroundStyle(.yellow)
                    .scaleEffect(isSparkling ? 1.12 : 0.88)
                    .opacity(isSparkling ? 1 : 0.7)
            )
            .shadow(color: .black.opacity(0.1), radius: 2, y: 1)
    }
}

#Preview {
    SplashLogoView()
        .padding()
}
