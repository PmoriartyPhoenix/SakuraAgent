import AppKit
import SwiftUI

/// Settings → About: app version plus every third-party dependency and
/// data source this app ships, each with what it's actually used for and
/// its real license text — not a paraphrase. Especially needed now that
/// Settings → Dictionaries bundles EDRDG's CC BY-SA-licensed data.
struct AboutSectionView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                if let icon = NSApplication.shared.applicationIconImage {
                    Image(nsImage: icon).resizable().frame(width: 48, height: 48)
                }
                VStack(alignment: .leading) {
                    Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "SakuraAgent")
                        .font(.headline)
                    Text(versionString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Text(String(localized: "Third-party software and data"))
                .font(.subheadline)
                .foregroundStyle(.secondary)

            ForEach(ThirdPartyAcknowledgment.all) { item in
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.copyrightLine)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(item.license.bodyText)
                            .font(.system(size: 10, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    .padding(.top, 4)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(item.name).font(.body)
                            Text(item.license.rawValue)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(item.usedFor)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.horizontal, 24)
    }

    private var versionString: String {
        let shortVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        return String(localized: "Version \(shortVersion) (\(build))")
    }
}
