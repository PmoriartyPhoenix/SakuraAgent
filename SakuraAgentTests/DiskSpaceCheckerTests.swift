import Testing
import Foundation
@testable import SakuraAgent

struct DiskSpaceCheckerTests {
    @Test func failsOpenWhenFreeSpaceCannotBeDetermined() {
        let nonexistentURL = URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)/path")

        #expect(DiskSpaceChecker.hasSufficientSpaceForModelPull(at: nonexistentURL) == true)
    }

    @Test func reflectsRealAvailableSpaceAtAKnownGoodURL() {
        let homeDirectory = FileManager.default.homeDirectoryForCurrentUser
        let values = try? homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        let available = values?.volumeAvailableCapacityForImportantUsage

        let result = DiskSpaceChecker.hasSufficientSpaceForModelPull(at: homeDirectory)

        if let available {
            #expect(result == (available >= DiskSpaceChecker.minimumFreeBytesForModelPull))
        } else {
            #expect(result == true)
        }
    }

    @Test func minimumFreeBytesIsTenGigabytes() {
        #expect(DiskSpaceChecker.minimumFreeBytesForModelPull == 10_000_000_000)
    }
}
