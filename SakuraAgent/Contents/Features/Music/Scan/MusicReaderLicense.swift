import Foundation

/// One program the music reader downloads, with what a person needs to know before agreeing to it.
nonisolated struct MusicReaderComponent: Equatable, Sendable {
    let name: String
    let version: String
    /// The SPDX-style license name, such as "AGPL-3.0".
    let license: String
    let licenseURL: URL
    let sourceURL: URL
    let approximateDownloadMegabytes: Int
}

/// Decides which components need the license warning: anything that is not clearly permissive.
/// An unrecognized license counts as needing it.
nonisolated enum LicenseWarningPolicy {
    static let permissiveLicenses: Set<String> = ["MIT", "APACHE-2.0", "BSD", "BSD-2-CLAUSE", "BSD-3-CLAUSE", "ISC", "PSF", "PSF-2.0"]

    static func isPermissive(_ license: String) -> Bool {
        permissiveLicenses.contains(license.trimmingCharacters(in: .whitespaces).uppercased())
    }

    static func componentsNeedingWarning(_ components: [MusicReaderComponent]) -> [MusicReaderComponent] {
        components.filter { !isPermissive($0.license) }
    }
}

/// Remembers which components (and which versions and licenses) the person has accepted.
/// The warning returns when a license changes or a component is added.
nonisolated struct MusicReaderLicenseAcceptanceStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "musicReader.acceptedLicenses"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private struct Record: Codable, Equatable {
        let component: String
        let version: String
        let license: String
        let date: Date
    }

    private func records() -> [Record] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Record].self, from: data)) ?? []
    }

    /// The components that still need the person's agreement. A new version of the same program with the same license
    /// does not ask again; a different license or a new component does.
    func componentsNeedingAcceptance(_ components: [MusicReaderComponent]) -> [MusicReaderComponent] {
        let accepted = records()
        return LicenseWarningPolicy.componentsNeedingWarning(components).filter { component in
            !accepted.contains { $0.component == component.name && $0.license == component.license }
        }
    }

    func recordAcceptance(of components: [MusicReaderComponent], on date: Date = Date()) {
        var all = records().filter { record in !components.contains { $0.name == record.component } }
        all += components.map { Record(component: $0.name, version: $0.version, license: $0.license, date: date) }
        if let data = try? JSONEncoder().encode(all) { defaults.set(data, forKey: key) }
    }

    func clear() { defaults.removeObject(forKey: key) }
}
